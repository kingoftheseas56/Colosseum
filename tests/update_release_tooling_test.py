#!/usr/bin/env python3
from __future__ import annotations

import json
import hashlib
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
import sys
import shutil

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts" / "update"))
sys.path.insert(0, str(ROOT / "scripts"))

from generate_update_manifest import (  # noqa: E402
    DER_PREFIX, LEGACY_MANIFEST, PLATFORM_MANIFEST, cpp_header_key, manifest_bytes,
    platform_asset_names, sign_raw, write_signed_manifests,
)
from verify_update_release import verify, verify_signature  # noqa: E402
from publish_app_release import publish_draft, publish_verified_draft  # noqa: E402
from generate_installed_chronicle import generate  # noqa: E402

OPENSSL = shutil.which("openssl") or "C:/Program Files/Git/usr/bin/openssl.exe"


class FakeGitHub:
    """Models the GitHub release endpoints the publisher touches. Crucially, a
    draft is discoverable only through the /releases *list* endpoint, never through
    /releases/tags/{tag} — matching real GitHub, where drafts have no tag ref."""

    def __init__(self, published: bool = False, has_draft: bool = False,
                 tag: str = "v1.1.0", assets: list[dict] | None = None):
        self.published = published
        self.has_draft = has_draft
        self.calls = []
        self.tag = tag
        self.assets = [] if assets is None else assets

    def __call__(self, path, token, payload=None, method=None, raw_url=None,
                 content_type="application/json", data=None):
        self.calls.append((path, method, content_type, data))
        if method is None and "/releases?" in path:  # list endpoint (find_release_by_tag)
            if self.published:
                return [{"id": 7, "draft": False, "tag_name": self.tag,
                         "assets": self.assets, "html_url": "published"}]
            if self.has_draft:
                return [{"id": 7, "draft": True, "tag_name": self.tag,
                         "upload_url": "https://upload.test/assets{?name}",
                         "assets": self.assets, "html_url": "draft"}]
            return []
        if method == "POST" and path.endswith("/releases"):
            return {"id": 7, "draft": True, "tag_name": self.tag,
                    "upload_url": "https://upload.test/assets{?name}",
                    "assets": [], "html_url": "draft"}
        if method == "PATCH" and path.endswith("/releases/7"):
            return {"id": 7, "draft": False, "tag_name": "v1.1.0", "html_url": "published"}
        if method == "POST" and raw_url:
            return {"id": len(self.calls), "name": raw_url.split("name=", 1)[1]}
        if method == "DELETE":
            return {}
        raise AssertionError((path, method, raw_url))


class UpdateReleaseToolingTests(unittest.TestCase):
    def test_windows_delta_preserves_current_manifest_and_includes_only_changed_files(self):
        from zipfile import ZipFile
        from generate_windows_delta import DESCRIPTOR, INVENTORY, build_delta, inventory

        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            base = root / "base"
            target = root / "target"
            for stage in (base, target):
                (stage / "native/build-msvc").mkdir(parents=True)
                (stage / "qml").mkdir()
                (stage / "native/build-msvc/colosseum.exe").write_bytes(b"common")
                (stage / "qml/Main.qml").write_text("Item {}", encoding="utf-8")
                runtime = stage / "native/build-msvc"
                (runtime / "resources").mkdir()
                (runtime / "resources/model.obj").write_bytes(b"v 0 0 0\n")
                (runtime / "resources/LICENSE.txt").write_bytes(b"runtime notice")
                lexbor = runtime / "_deps/colosseum_lexbor_src-src"
                (lexbor / "test").mkdir(parents=True)
                (lexbor / "test/unicode.h").write_bytes(b"generated fixture")
                (lexbor / "LICENSE").write_bytes(b"parser license")
                (lexbor / "NOTICE").write_bytes(b"parser notice")
                archive = runtime / "_deps/colosseum_lexbor_src-subbuild/source.tar.gz"
                archive.parent.mkdir()
                archive.write_bytes(b"source archive")
                (runtime / "_deps/other.dll").write_bytes(b"other dependency")
                (runtime / "feria/CMakeFiles/feria.dir").mkdir(parents=True)
                (runtime / "feria/CMakeFiles/feria.dir/source.cpp.obj").write_bytes(b"compiled")
                (runtime / "feria/feria_discovery_autogen").mkdir()
                (runtime / "feria/feria_discovery_autogen/mocs_compilation.cpp").write_bytes(b"generated")
                (runtime / "feria/feria_discovery.lib").write_bytes(b"static library")
                (runtime / "feria/cmake_install.cmake").write_bytes(b"installation recipe")
                (runtime / ".ninja_deps").write_bytes(b"dependency graph")
            (base / "old.txt").write_bytes(b"retired")
            (target / "new.txt").write_bytes(b"added")
            (base / INVENTORY).write_bytes(inventory(base, "1.7.0"))

            prune = ROOT / "scripts/installer/prune_windows_build.py"
            runtime = target / "native/build-msvc"
            check_args = [sys.executable, prune, "--check", runtime]
            before = subprocess.run(check_args, capture_output=True, text=True)
            self.assertEqual(before.returncode, 1, before.stderr)
            self.assertIn("feria/feria_discovery.lib", before.stderr)
            self.assertIn(".ninja_deps", before.stderr)
            subprocess.run([sys.executable, prune, runtime], check=True, capture_output=True)
            subprocess.run(check_args, check=True, capture_output=True)
            (target / INVENTORY).write_bytes(inventory(target, "1.7.1"))
            base_files = {entry["path"] for entry in json.loads((base / INVENTORY).read_bytes())["files"]}
            target_files = {entry["path"] for entry in json.loads((target / INVENTORY).read_bytes())["files"]}
            self.assertEqual(base_files - target_files, {
                "old.txt",
                "native/build-msvc/feria/CMakeFiles/feria.dir/source.cpp.obj",
                "native/build-msvc/feria/feria_discovery_autogen/mocs_compilation.cpp",
                "native/build-msvc/feria/feria_discovery.lib",
                "native/build-msvc/feria/cmake_install.cmake",
                "native/build-msvc/.ninja_deps",
                "native/build-msvc/_deps/colosseum_lexbor_src-src/test/unicode.h",
                "native/build-msvc/_deps/colosseum_lexbor_src-subbuild/source.tar.gz",
            })
            self.assertEqual((lexbor / "LICENSE").read_bytes(), b"parser license")
            self.assertEqual((lexbor / "NOTICE").read_bytes(), b"parser notice")
            self.assertEqual((runtime / "_deps/other.dll").read_bytes(), b"other dependency")
            self.assertEqual((runtime / "resources/model.obj").read_bytes(), b"v 0 0 0\n")
            self.assertEqual((runtime / "resources/LICENSE.txt").read_bytes(), b"runtime notice")
            manifest = root / LEGACY_MANIFEST
            metadata = b'{"schemaVersion":1,"version":"1.7.1","installer":{"size":1000000}}\n'
            manifest.write_bytes(metadata)
            signer = root / "fixture.key"
            public = root / "fixture.der"
            subprocess.run([OPENSSL, "genpkey", "-algorithm", "ed25519", "-out", signer],
                           check=True, capture_output=True)
            subprocess.run([OPENSSL, "pkey", "-in", signer, "-pubout", "-outform", "DER", "-out", public],
                           check=True, capture_output=True)
            output = root / "output"
            build_delta(base / INVENTORY, target, manifest, signer, output)
            descriptor = output / DESCRIPTOR
            verify_signature(descriptor, output / (DESCRIPTOR + ".sig"), public)
            signed = json.loads(descriptor.read_bytes())
            self.assertEqual(manifest.read_bytes(), metadata)
            self.assertEqual(signed["releaseManifestSha256"], hashlib.sha256(metadata).hexdigest())
            self.assertEqual(signed["baseInventorySha256"], hashlib.sha256((base / INVENTORY).read_bytes()).hexdigest())
            self.assertEqual(signed["targetInventorySha256"], hashlib.sha256((target / INVENTORY).read_bytes()).hexdigest())
            asset = output / signed["asset"]["name"]
            self.assertEqual(signed["asset"]["sha256"], hashlib.sha256(asset.read_bytes()).hexdigest())
            with ZipFile(asset) as zipped:
                self.assertEqual(set(zipped.namelist()), {INVENTORY, "new.txt"})
            (target / "new.txt").write_bytes(b"stage drift")
            with self.assertRaisesRegex(ValueError, "differs from the actual packaged stage"):
                build_delta(base / INVENTORY, target, manifest, signer, root / "other")

    def test_production_chronicle_matches_embedded_key_and_1_3_0(self):
        manifest = ROOT / "resources/installed-chronicle/installed-manifest.json"
        signature = ROOT / "resources/installed-chronicle/installed-manifest.json.sig"
        with tempfile.TemporaryDirectory() as temp:
            public_der = Path(temp) / "production.der"
            public_der.write_bytes(
                DER_PREFIX + cpp_header_key(ROOT / "native/update/UpdatePublicKey.h"))
            verify_signature(manifest, signature, public_der)
            data = json.loads(manifest.read_text(encoding="utf-8"))
            self.assertEqual(data["version"], "1.3.0")
            self.assertEqual(data["tag"], "v1.3.0")
            self.assertEqual(len(data["highlights"]), 6)
            mutated = Path(temp) / "mutated.json"
            marker = b'"version":"1.3.0"'
            self.assertEqual(manifest.read_bytes().count(marker), 1)
            mutated.write_bytes(manifest.read_bytes().replace(marker, b'"version":"1.3.1"', 1))
            with self.assertRaises(subprocess.CalledProcessError):
                verify_signature(mutated, signature, public_der)

    def test_signed_chronicle_checkout_preserves_bytes_with_autocrlf(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)

            def git(*args):
                return subprocess.run(["git", "-C", str(root), *args], check=True,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE)

            git("init", "--quiet")
            git("config", "core.autocrlf", "true")
            git("config", "core.safecrlf", "false")
            attributes = ROOT / ".gitattributes"
            (root / ".gitattributes").write_bytes(attributes.read_bytes())
            empty_attributes = root / "empty-attributes"
            empty_attributes.write_bytes(b"")
            git("config", "core.attributesFile", str(empty_attributes))
            # Controlled payloads test Git's byte transport, not signature validity.
            payloads = {
                "resources/installed-chronicle/installed-manifest.json":
                    b'{"schemaVersion":1,"version":"1.1.6"}\n',
                "resources/installed-chronicle/installed-manifest.json.sig":
                    b"s" * 63 + b"\n",
            }
            for relative, payload in payloads.items():
                target = root / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(payload)
            git("add", "--", ".gitattributes", *payloads)
            for relative in payloads:
                (root / relative).unlink()
            git("checkout-index", "--force", "--all")
            attrs = subprocess.check_output(
                ["git", "-C", str(root), "check-attr", "diff", "--",
                 "resources/installed-chronicle/installed-manifest.json.sig"],
                text=True)
            self.assertIn("diff: unset", attrs, "raw signature must be marked binary")
            for relative, payload in payloads.items():
                with self.subTest(path=relative):
                    self.assertEqual((root / relative).read_bytes(), payload,
                                     "checkout must not alter signed bytes")

    def test_deterministic_sign_verify_and_mutation_rejection(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            installer = root / "Colosseum-1.1.0-setup.exe"
            installer.write_bytes(b"tiny installer payload")
            presentation = root / "presentation.json"
            presentation.write_text(json.dumps({
                "eyebrow": "A NEW CHAPTER IS READY",
                "title": "Colosseum 1.1",
                "summary": "Signed update.",
                "notes_url": "https://github.com/kingoftheseas56/Colosseum/releases/tag/v1.1.0",
                "highlights": [{"kind": "feature", "section": "COLOSSEUM",
                                "title": "Current", "body": "Verified."}],
                "artwork": [],
            }), encoding="utf-8")
            key = root / "signing.pem"
            public = root / "public.der"
            subprocess.run([OPENSSL, "genpkey", "-algorithm", "ED25519", "-out", str(key)], check=True)
            subprocess.run([OPENSSL, "pkey", "-in", str(key), "-pubout", "-outform", "DER",
                            "-out", str(public)], check=True)
            first = manifest_bytes("1.1.0", installer, presentation)
            self.assertEqual(first, manifest_bytes("1.1.0", installer, presentation))
            signature = sign_raw(first, key)
            manifest_path = root / "colosseum-update-v1.json"
            signature_path = root / "colosseum-update-v1.json.sig"
            manifest_path.write_bytes(first)
            signature_path.write_bytes(signature)
            result = verify(manifest_path, signature_path, installer, public)
            self.assertEqual(result["version"], "1.1.0")
            mutated = bytearray(signature)
            mutated[0] ^= 1
            signature_path.write_bytes(mutated)
            with self.assertRaises(Exception):
                verify(manifest_path, signature_path, installer, public)

    def test_publisher_creates_draft_with_exact_mime_and_refuses_published(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            installer = root / "Colosseum-1.1.0-setup.exe"
            installer.write_bytes(b"installer")
            manifest = root / "colosseum-update-v1.json"
            manifest.write_text(json.dumps({"artwork": []}), encoding="utf-8")
            (root / "colosseum-update-v1.json.sig").write_bytes(b"sig")
            fake = FakeGitHub()
            publish_draft("v1.1.0", installer, root, "token", fake)
            uploads = [call for call in fake.calls if call[1] == "POST" and call[3] is not None]
            self.assertEqual([call[2] for call in uploads], [
                "application/vnd.microsoft.portable-executable", "application/json", "application/octet-stream"
            ])
            with self.assertRaises(SystemExit):
                publish_draft("v1.1.0", installer, root, "token", FakeGitHub(published=True))

    def test_publish_verified_draft_finds_draft_via_list_not_tag(self):
        # Regression: the publish step must locate the draft through the list
        # endpoint. GitHub 404s /releases/tags/{tag} for a draft, so the earlier
        # by-tag lookup could never flip a draft to published without a manual
        # by-ID workaround. A found draft is flipped via PATCH on its id.
        fake = FakeGitHub(has_draft=True)
        self.assertEqual(publish_verified_draft("v1.1.0", "token", fake), 0)
        patches = [call for call in fake.calls if call[1] == "PATCH"]
        self.assertEqual([call[0] for call in patches],
                         ["/repos/kingoftheseas56/Colosseum/releases/7"])
        self.assertFalse(any("/releases/tags/" in call[0] for call in fake.calls),
                         "must not depend on the tag endpoint that cannot see drafts")
        # No draft to publish, and refusing to publish an already-published release.
        with self.assertRaises(SystemExit):
            publish_verified_draft("v1.1.0", "token", FakeGitHub())
        with self.assertRaises(SystemExit):
            publish_verified_draft("v1.1.0", "token", FakeGitHub(published=True))

    def test_current_release_requires_both_signed_manifests_and_all_packages(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            version = "1.5.1"
            tag = f"v{version}"
            installer = root / f"Colosseum-{version}-setup.exe"
            installer.write_bytes(b"Windows fixture")
            platform_dir = root / "packages"
            platform_dir.mkdir()
            packages = [platform_dir / name for name in platform_asset_names(version).values()]
            for path in packages:
                path.write_bytes(path.name.encode("ascii"))
            presentation = root / "presentation.json"
            presentation.write_text(json.dumps({
                "eyebrow": "Update", "title": "Colosseum 1.5.1", "summary": "Signed test update.",
                "notes_url": f"https://github.com/kingoftheseas56/Colosseum/releases/tag/{tag}",
                "highlights": [{"kind": "feature", "section": "Updates",
                                "title": "Update discovery", "body": "New package."}],
            }), encoding="utf-8")
            private_key, public = root / "test.pem", root / "test.der"
            subprocess.run([OPENSSL, "genpkey", "-algorithm", "ED25519",
                            "-out", str(private_key)], check=True)
            subprocess.run([OPENSSL, "pkey", "-in", str(private_key), "-pubout",
                            "-outform", "DER", "-out", str(public)], check=True)

            manifests = root / "manifests"
            with self.assertRaisesRegex(ValueError, "--platform-dir"):
                write_signed_manifests(version, installer, presentation, private_key, manifests)
            self.assertFalse(manifests.exists())
            write_signed_manifests(version, installer, presentation, private_key, manifests, platform_dir)
            legacy = manifests / LEGACY_MANIFEST
            platform = manifests / PLATFORM_MANIFEST
            platform_sig = manifests / (PLATFORM_MANIFEST + ".sig")
            self.assertEqual(legacy.read_bytes(), manifest_bytes(version, installer, presentation))
            self.assertEqual(
                verify(platform, platform_sig, installer, public, platform_dir=platform_dir)["version"],
                version,
            )

            before = packages[0].read_bytes()
            packages[0].write_bytes(b"changed")
            fake = FakeGitHub(tag=tag)
            with self.assertRaisesRegex(ValueError, "platform package metadata mismatch"):
                publish_draft(tag, installer, manifests, "token", fake, public, platform_dir)
            self.assertEqual(fake.calls, [])
            packages[0].write_bytes(before)
            publish_draft(tag, installer, manifests, "token", fake, public, platform_dir)
            self.assertEqual(len([call for call in fake.calls if call[3] is not None]), 9)

            release_assets = [installer, legacy, manifests / (LEGACY_MANIFEST + ".sig"),
                              platform, platform_sig, *packages]
            remote = [{"name": path.name, "size": path.stat().st_size,
                       "digest": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()}
                      for path in release_assets]
            publish_options = dict(installer=installer, manifest_dir=manifests,
                                   public_der=public, platform_dir=platform_dir)
            incomplete = FakeGitHub(has_draft=True, tag=tag, assets=remote[:-1])
            with self.assertRaisesRegex(SystemExit, "draft asset missing"):
                publish_verified_draft(tag, "token", incomplete, **publish_options)
            self.assertFalse(any(call[1] == "PATCH" for call in incomplete.calls))
            complete = FakeGitHub(has_draft=True, tag=tag, assets=remote)
            self.assertEqual(publish_verified_draft(tag, "token", complete, **publish_options), 0)
            self.assertEqual(sum(call[1] == "PATCH" for call in complete.calls), 1)

    def test_schema_and_bootstrap_presentation_are_present(self):
        schema = json.loads((ROOT / "scripts/update/update-manifest-v1.schema.json").read_text(encoding="utf-8"))
        presentation = json.loads((ROOT / "release/presentation/1.1.0.json").read_text(encoding="utf-8"))
        self.assertEqual(schema["$id"].split("/")[-1], "update-manifest-v1.schema.json")
        self.assertEqual(presentation["notes_url"], "https://github.com/kingoftheseas56/Colosseum/releases/tag/v1.1.0")

    def test_real_presentation_hashes_all_five_artwork_and_rejects_missing_reference(self):
        presentation_path = ROOT / "release/presentation/1.1.0.json"
        presentation = json.loads(presentation_path.read_text(encoding="utf-8"))
        expected_assets = [
            "colosseum-reader.png",
            "colosseum-tankoban-discover.png",
            "colosseum-biblio.png",
            "colosseum-theatre.png",
            "colosseum-house.png",
        ]
        previous_cwd = Path.cwd()
        os.chdir(ROOT)
        try:
            with tempfile.TemporaryDirectory() as temp:
                installer = Path(temp) / "Colosseum-1.1.0-setup.exe"
                installer.write_bytes(b"slice-4 dummy installer")
                manifest = json.loads(manifest_bytes("1.1.0", installer, presentation_path))

                self.assertEqual([item["asset"] for item in manifest["artwork"]], expected_assets)
                self.assertEqual({tuple(item.keys()) for item in manifest["artwork"]},
                                 {("asset", "sha256")})
                self.assertEqual(
                    {asset for highlight in manifest["highlights"]
                     for asset in highlight.get("artworkAssets", [])},
                    set(expected_assets),
                )
                for item in manifest["artwork"]:
                    artwork = ROOT / "release/presentation/artwork" / item["asset"]
                    self.assertTrue(artwork.is_file())
                    self.assertEqual(item["sha256"], hashlib.sha256(artwork.read_bytes()).hexdigest())

                forbidden = {"path", "command", "qml", "html", "executable"}
                def assert_safe(value):
                    if isinstance(value, dict):
                        self.assertTrue(forbidden.isdisjoint(value), value)
                        for child in value.values():
                            assert_safe(child)
                    elif isinstance(value, list):
                        for child in value:
                            assert_safe(child)
                assert_safe(manifest)

                broken = dict(presentation)
                broken["artwork"] = presentation["artwork"][1:]
                broken_path = Path(temp) / "broken-presentation.json"
                broken_path.write_text(json.dumps(broken), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "highlight references missing artwork"):
                    manifest_bytes("1.1.0", installer, broken_path)
        finally:
            os.chdir(previous_cwd)

    def test_presentation_sequence_orders_editions_in_signed_manifest(self):
        """The optional presentation 'sequence' lands in the signed manifest;
        invalid values fail generation so a release cannot mis-order editions."""
        presentation_path = ROOT / "release/presentation/1.1.0.json"
        presentation = json.loads(presentation_path.read_text(encoding="utf-8"))
        previous_cwd = Path.cwd()
        os.chdir(ROOT)
        try:
            with tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                installer = root / "Colosseum-1.1.0-setup.exe"
                installer.write_bytes(b"edition-ordering dummy installer")

                legacy = json.loads(manifest_bytes("1.1.0", installer, presentation_path))
                self.assertNotIn("sequence", legacy,
                                 "legacy presentations stay version-ordered")

                sequenced = dict(presentation)
                sequenced["sequence"] = 2
                sequenced_path = root / "sequenced-presentation.json"
                sequenced_path.write_text(json.dumps(sequenced), encoding="utf-8")
                manifest = json.loads(manifest_bytes("1.1.0", installer, sequenced_path))
                self.assertEqual(manifest["sequence"], 2)

                for index, bad in enumerate((0, -1, 2.5, "3", True)):
                    broken = dict(presentation)
                    broken["sequence"] = bad
                    broken_path = root / f"broken-sequence-{index}.json"
                    broken_path.write_text(json.dumps(broken), encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, "sequence"):
                        manifest_bytes("1.1.0", installer, broken_path)
        finally:
            os.chdir(previous_cwd)

    def test_nsis_uses_product_branding_and_official_icon(self):
        script = (ROOT / "scripts/installer/colosseum.nsi").read_text(encoding="utf-8")
        self.assertIn('Name "Colosseum"', script)
        self.assertIn('Caption "Colosseum"', script)
        self.assertIn('UninstallCaption "Colosseum"', script)
        self.assertIn('!define MUI_WELCOMEPAGE_TITLE "Colosseum"', script)
        self.assertIn('!define MUI_ICON "${STAGE}\\assets\\icons\\colosseum.ico"', script)
        self.assertIn('!define MUI_UNICON "${STAGE}\\assets\\icons\\colosseum.ico"', script)
        self.assertTrue((ROOT / "assets/icons/colosseum.ico").is_file())



class InstalledChronicleGeneratorTests(unittest.TestCase):
    """Slice 1: the bundled installed-chronicle generator reuses the exact manifest +
    signing trust path, copies all five verified screenshots, and rejects missing
    artwork references. Uses a throwaway test key — the production-signed artifacts
    are produced by a maintainer run, not by this test."""

    PRESENTATION = ROOT / "release/presentation/1.1.0.json"
    EXPECTED_ASSETS = [
        "colosseum-reader.png",
        "colosseum-tankoban-discover.png",
        "colosseum-biblio.png",
        "colosseum-theatre.png",
        "colosseum-house.png",
    ]

    def _make_keypair(self, temp: Path) -> tuple[Path, Path]:
        key = temp / "signing.pem"
        public = temp / "public.der"
        subprocess.run([OPENSSL, "genpkey", "-algorithm", "ED25519", "-out", str(key)], check=True)
        subprocess.run([OPENSSL, "pkey", "-in", str(key), "-pubout", "-outform", "DER",
                        "-out", str(public)], check=True)
        return key, public

    def test_generates_signed_bundle_with_five_verified_artwork(self):
        previous_cwd = Path.cwd()
        os.chdir(ROOT)
        try:
            with tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                key, public = self._make_keypair(root)
                out = root / "installed-chronicle"
                result = generate(
                    presentation=self.PRESENTATION,
                    version="1.1.0",
                    private_key=key,
                    output_dir=out,
                )
                # Outputs present.
                manifest_path = Path(result["MANIFEST_PATH"])
                sig_path = Path(result["SIGNATURE_PATH"])
                self.assertTrue(manifest_path.is_file())
                self.assertTrue(sig_path.is_file())
                # Artwork copied and hash-matches the manifest digest.
                manifest = json.loads(manifest_path.read_bytes())
                artwork_dir = out / "artwork"
                self.assertEqual([item["asset"] for item in manifest["artwork"]],
                                 self.EXPECTED_ASSETS)
                for item in manifest["artwork"]:
                    copied = artwork_dir / item["asset"]
                    self.assertTrue(copied.is_file(), f"missing copied artwork: {item['asset']}")
                    self.assertEqual(hashlib.sha256(copied.read_bytes()).hexdigest(),
                                     item["sha256"])
                # Every highlight artwork reference resolves.
                declared = {item["asset"] for item in manifest["artwork"]}
                for highlight in manifest["highlights"]:
                    for ref in highlight.get("artworkAssets", []):
                        self.assertIn(ref, declared, "highlight references missing artwork")
                # Signature verifies against the keypair's public key.
                verify_signature(manifest_path, sig_path, public)
                # No forbidden key reaches the manifest (installer block is inert text
                # the gallery ignores; it must not carry a path/command/executable).
                forbidden = {"path", "command", "qml", "html", "executable"}
                stack = [manifest]
                while stack:
                    node = stack.pop()
                    if isinstance(node, dict):
                        self.assertTrue(forbidden.isdisjoint(node), node)
                        stack.extend(node.values())
                    elif isinstance(node, list):
                        stack.extend(node)
                # Inert installer block present (schema-required, gallery-ignored).
                self.assertEqual(set(manifest["installer"]), {"asset", "size", "sha256"})
        finally:
            os.chdir(previous_cwd)

    def test_rejects_highlight_referencing_missing_artwork(self):
        """Negative control: a chapter that still names a removed artwork declaration
        must fail generation (the missing-reference check fires in manifest_bytes)."""
        previous_cwd = Path.cwd()
        os.chdir(ROOT)
        try:
            with tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                key, public = self._make_keypair(root)
                broken = json.loads(self.PRESENTATION.read_text(encoding="utf-8"))
                # Drop the reader artwork declaration while the Reader chapter still refs it.
                broken["artwork"] = [item for item in broken["artwork"]
                                     if item["asset"] != "colosseum-reader.png"]
                broken_path = root / "broken-presentation.json"
                broken_path.write_text(json.dumps(broken), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "highlight references missing artwork"):
                    generate(
                        presentation=broken_path,
                        version="1.1.0",
                        private_key=key,
                        output_dir=root / "out",
                    )
        finally:
            os.chdir(previous_cwd)


if __name__ == "__main__":
    unittest.main()
