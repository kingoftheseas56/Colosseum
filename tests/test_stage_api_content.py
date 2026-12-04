import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location("stage_api_content", Path(__file__).resolve().parents[1] / "scripts/stage_api_content.py")
staging = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(staging)


class ApiStagingTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.stage = self.root / "package"
        for name in ["qml/Main.qml", "native/build-msvc/colosseum.exe", "assets/universes/art.png", "assets/undeclared.png", "data/user.sqlite"]:
            path = self.stage / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(name.encode())
        for name in ["mal", "imdb", "comics", "tankoban"]:
            (self.stage / "data" / (name + "_catalog.db")).write_bytes(b"catalogue")
        self.bundle = {"manifest": {"documents": {str(i): {} for i in range(10)}, "assets": {
            "assets/universes/art.png": {"sha256": hashlib.sha256(b"assets/universes/art.png").hexdigest()}
        }}}
        self.save()

    def save(self):
        starter = self.stage / "assets/content-starter/bundle.json"
        starter.parent.mkdir(parents=True, exist_ok=True)
        starter.write_text(json.dumps(self.bundle), encoding="utf-8")

    def test_dry_run_preserves_every_file_then_apply_removes_only_catalogue_databases(self):
        # A new app may ship artwork that differs from the previous web publication.
        (self.stage / "assets/universes/art.png").write_bytes(b"edited local artwork")
        before = {p.relative_to(self.stage): p.read_bytes() for p in self.stage.rglob("*") if p.is_file()}
        preview = staging.stage_api_content(self.stage)
        self.assertEqual(preview["files"], 4)
        self.assertFalse(preview["applied"])
        self.assertEqual(before, {p.relative_to(self.stage): p.read_bytes() for p in self.stage.rglob("*") if p.is_file()})
        self.assertTrue(staging.stage_api_content(self.stage, apply=True)["applied"])
        for name in ["assets/universes/art.png", "assets/undeclared.png", "data/user.sqlite", "assets/content-starter/bundle.json", "qml/Main.qml", "native/build-msvc/colosseum.exe"]:
            self.assertEqual((self.stage / name).read_bytes(), before[Path(name)])
        self.assertEqual(list((self.stage / "data").glob("*_catalog.db")), [])

    def test_legacy_starter_cannot_strip_or_reject_universe_provenance(self):
        relative = "assets/universes/SOURCES.txt"
        (self.stage / relative).write_bytes(b"updated provenance")
        self.bundle["manifest"]["assets"][relative] = {"sha256": hashlib.sha256(b"old provenance").hexdigest()}
        self.save()
        self.assertEqual(staging.stage_api_content(self.stage, apply=True)["files"], 4)
        self.assertEqual((self.stage / relative).read_bytes(), b"updated provenance")

    def test_old_asset_manifest_cannot_select_files_for_removal(self):
        for relative in ["../private.png", "assets/../../private.png", "assets/content-starter/bundle.json"]:
            self.bundle["manifest"]["assets"] = {relative: {"sha256": "a" * 64}}
            self.save()
            staging.stage_api_content(self.stage, apply=True)
            self.assertTrue((self.stage / "assets/content-starter/bundle.json").is_file())
        self.assertTrue((self.stage / "assets/universes/art.png").is_file())

    def test_checkout_and_incomplete_package_are_rejected(self):
        (self.stage / ".git").write_text("gitdir: elsewhere")
        with self.assertRaisesRegex(ValueError, "Git checkout"):
            staging.stage_api_content(self.stage, apply=True)
        (self.stage / ".git").unlink()
        (self.stage / "native/build-msvc/colosseum.exe").unlink()
        with self.assertRaisesRegex(ValueError, "runtime missing"):
            staging.stage_api_content(self.stage, apply=True)

    def test_incomplete_metadata_starter_is_rejected(self):
        self.bundle["manifest"]["documents"] = {}
        self.save()
        with self.assertRaisesRegex(ValueError, "starter missing"):
            staging.stage_api_content(self.stage, apply=True)

    def test_linux_runtime_also_retains_universe_artwork(self):
        (self.stage / "native/build-msvc/colosseum.exe").unlink()
        runtime = self.stage / "usr/bin/colosseum"
        runtime.parent.mkdir(parents=True)
        runtime.write_bytes(b"\x7fELF-fixture")
        self.assertEqual(staging.stage_api_content(self.stage, apply=True)["files"], 4)
        self.assertTrue(runtime.is_file())
        self.assertTrue((self.stage / "assets/undeclared.png").is_file())
        self.assertTrue((self.stage / "assets/universes/art.png").is_file())
        self.assertEqual(list((self.stage / "data").glob("*_catalog.db")), [])


class UniverseArtworkStagingTests(unittest.TestCase):
    origin = "https://universe-art.example.com"
    cover = "assets/universes/books/cover.png"
    variant = "assets/universes/one-piece/map.png"

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.stage = root / "stage"
        self.manifest = root / "inventory.json"
        self.write_file("qml/Main.qml", b"qml")
        self.write_file(self.cover, b"original-cover")
        self.write_file(self.variant, b"android-webp")
        self.inventory = {"schemaVersion": 1, "origin": self.origin,
                          "assets": {self.cover: self.mapping(b"original-cover")}}

    def write_file(self, relative, data):
        path = self.stage / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    @staticmethod
    def mapping(source):
        served = hashlib.sha256(b"encoded-webp").hexdigest()
        return {"path": f"/assets/content/{served}.webp", "sha256": served,
                "sourceSha256": hashlib.sha256(source).hexdigest()}

    def prune(self, origin=origin, **options):
        self.manifest.write_text(json.dumps(self.inventory), encoding="utf-8")
        return staging.prune_universe_art(self.stage, self.manifest, origin, **options)

    def test_only_audited_images_are_removed(self):
        retained = ("assets/universes/books/art-sources.json", "assets/universes/books/SOURCES.txt",
                    "assets/universes/library/walnut_diff.jpg", "assets/universes/hall/books.png",
                    "data/title-identities-v1.json")
        for path in retained:
            self.write_file(path, path.encode())
        svg = "assets/universes/books/emblem.svg"
        self.write_file(svg, b"svg")
        self.inventory["assets"][svg] = self.mapping(b"svg")
        self.assertEqual(self.prune()["files"], 2)
        self.assertTrue((self.stage / self.cover).is_file())
        self.assertEqual(self.prune(apply=True)["bytes"], len(b"original-coversvg"))
        for path in retained:
            self.assertEqual((self.stage / path).read_bytes(), path.encode())
        self.assertFalse((self.stage / self.cover).exists())
        self.assertFalse((self.stage / svg).exists())

    def test_origin_and_served_hash_must_match(self):
        for origin in ("", "https://other.example.com", "https://user@universe-art.example.com"):
            with self.subTest(origin=origin), self.assertRaisesRegex(ValueError, "origin"):
                self.prune(origin=origin, apply=True)
        self.inventory["assets"][self.cover]["path"] = f"/assets/content/{'0' * 64}.webp"
        with self.assertRaisesRegex(ValueError, "Invalid Universe artwork mapping"):
            self.prune(apply=True)
        self.assertTrue((self.stage / self.cover).is_file())

    def test_shipped_index_drops_only_matching_hall_and_catalogue_art(self):
        hall = "assets/universes/hall/books/spine.webp"
        self.write_file(hall, b"approved-hall-art")
        self.inventory["assets"][hall] = self.mapping(b"approved-hall-art")
        self.inventory["origin"] = "https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev"
        index = "assets/content-starter/universe-art.json"
        self.write_file(index, json.dumps(self.inventory).encode())
        result = staging.stage_packaged_universe_art(self.stage, apply=True, android=True)
        self.assertEqual(result["files"], 2)
        self.assertFalse((self.stage / hall).exists())
        self.assertFalse((self.stage / self.cover).exists())
        self.assertTrue((self.stage / self.variant).is_file())
        self.assertTrue((self.stage / index).is_file())

    def test_non_interior_paths_cannot_be_pruned(self):
        for path in ("assets/universes/dir/../../../private.png", "assets/universes/art-sources.json",
                     "assets/universes/SOURCES.txt", "assets/universes/hall/spine.webp", "assets/icons/app.svg"):
            with self.subTest(path=path):
                self.inventory["assets"][path] = self.mapping(b"unused")
                with self.assertRaisesRegex(ValueError, "outside interior Universe artwork"):
                    self.prune(apply=True)
                self.inventory["assets"].pop(path)
        self.assertTrue((self.stage / self.cover).is_file())

    def test_mismatched_android_variant_is_retained(self):
        self.inventory["assets"][self.variant] = self.mapping(b"desktop-original")
        with self.assertRaisesRegex(ValueError, "differs"):
            self.prune(apply=True)
        self.assertTrue((self.stage / self.cover).is_file())
        result = self.prune(apply=True, retain_variants=True)
        self.assertEqual(result["retainedVariants"], [self.variant])
        self.assertEqual((self.stage / self.variant).read_bytes(), b"android-webp")
        self.assertFalse((self.stage / self.cover).exists())

    def test_only_android_accepts_an_explicit_matching_override_checksum(self):
        variant = self.mapping(b"desktop-original")
        variant["androidSourceSha256"] = hashlib.sha256(b"android-webp").hexdigest()
        self.inventory["assets"][self.variant] = variant
        with self.assertRaisesRegex(ValueError, "differs"):
            self.prune(apply=True)
        self.assertTrue((self.stage / self.cover).is_file())
        self.assertTrue((self.stage / self.variant).is_file())

        self.write_file(self.variant, b"unqualified-override")
        result = self.prune(retain_variants=True)
        self.assertEqual(result["retainedVariants"], [self.variant])
        self.assertEqual(result["files"], 1)

        self.write_file(self.variant, b"android-webp")
        result = self.prune(apply=True, retain_variants=True)
        self.assertEqual(result["retainedVariants"], [])
        self.assertEqual(result["files"], 2)
        self.assertFalse((self.stage / self.variant).exists())

    def test_invalid_android_checksum_is_rejected_before_pruning(self):
        variant = self.mapping(b"desktop-original")
        self.inventory["assets"][self.variant] = variant
        for invalid in ("bad-digest", "A" * 64, None):
            with self.subTest(invalid=invalid):
                variant["androidSourceSha256"] = invalid
                with self.assertRaisesRegex(ValueError, "Invalid Android artwork source checksum"):
                    self.prune(apply=True, retain_variants=True)
                self.assertTrue((self.stage / self.cover).is_file())
                self.assertTrue((self.stage / self.variant).is_file())

    def test_archived_svg_requires_its_own_verified_source_checksum(self):
        svg = "assets/universes/books/emblem.svg"
        archive = b"<svg>\n</svg>\n"
        self.write_file(svg, archive)
        row = self.mapping(b"<svg>\r\n</svg>\r\n")
        self.inventory["assets"][svg] = row
        with self.assertRaisesRegex(ValueError, "differs"):
            self.prune(apply=True)

        row["archiveSourceSha256"] = "bad-digest"
        with self.assertRaisesRegex(ValueError, "Invalid archive"):
            self.prune(apply=True)
        self.assertTrue((self.stage / svg).is_file())

        row["archiveSourceSha256"] = hashlib.sha256(archive).hexdigest()
        self.assertEqual(self.prune(apply=True)["files"], 2)
        self.assertFalse((self.stage / svg).exists())


if __name__ == "__main__":
    unittest.main()
