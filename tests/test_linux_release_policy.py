import importlib.util
import json
import os
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("linux_assemble", ROOT / "tools/linux-release/assemble.py")
assembly = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(assembly)
DEB_SPEC = importlib.util.spec_from_file_location("linux_deb", ROOT / "tools/linux-release/package_deb.py")
deb = importlib.util.module_from_spec(DEB_SPEC)
DEB_SPEC.loader.exec_module(deb)
SMOKE_SPEC = importlib.util.spec_from_file_location("linux_smoke", ROOT / "tools/linux-release/smoke_installed.py")
smoke = importlib.util.module_from_spec(SMOKE_SPEC)
SMOKE_SPEC.loader.exec_module(smoke)
VINYL_SPEC = importlib.util.spec_from_file_location("vinyl_unix", ROOT / "scripts/vinyl/unix-runtime.py")
vinyl = importlib.util.module_from_spec(VINYL_SPEC)
VINYL_SPEC.loader.exec_module(vinyl)


class LinuxReleasePolicyTests(unittest.TestCase):
    def test_offline_playback_runs_even_if_the_live_catalogue_fails(self):
        workflow = (ROOT / ".github/workflows/release-linux-deb.yml").read_text()
        playback = workflow.split("- name: Play a checked-in local fixture", 1)[1].split("- name:", 1)[0]
        self.assertIn("!cancelled() && steps.install.outcome == 'success'", playback)

    def test_live_catalogue_retries_only_transient_failures_and_still_requires_cards(self):
        search = {"ok": True, "data": {"source": "youtube-music", "artists": [1], "albums": [1]}}
        chart = {"ok": True, "data": {"source": "vinyl", "items": [1]}}
        mood = {"ok": True, "data": {"source": "listenbrainz", "items": [1]}}
        timeout = {"ok": False, "errorCode": "timeout"}
        offline = {"ok": False, "errorCode": "unavailable"}
        invalid = {"ok": False, "errorCode": "invalid_response"}
        empty = {"ok": True, "data": {"source": "listenbrainz", "items": []}}
        for responses, success in (([timeout, mood], True), ([offline, timeout, timeout], False),
                                   ([invalid], False), ([timeout, empty], False)):
            with self.subTest(responses=responses), patch.object(vinyl, "verify_runtime"), \
                    patch.object(vinyl.time, "sleep"), patch.object(vinyl.subprocess, "run") as run:
                batches = [[search, chart, chart, responses[0]]] + [[reply] for reply in responses[1:]]
                run.side_effect = [vinyl.subprocess.CompletedProcess([], 0, stdout="\n".join(map(json.dumps, batch)))
                                   for batch in batches]
                if success:
                    vinyl.verify_package(ROOT / "scripts/vinyl", True)
                else:
                    with self.assertRaisesRegex(ValueError, "chill"):
                        vinyl.verify_package(ROOT / "scripts/vinyl", True)
                self.assertEqual(run.call_count, len(responses))
                for retry in run.call_args_list[1:]:
                    self.assertEqual(json.loads(retry.kwargs["input"])["list"], "chill")

    def test_deb_command_uses_uniform_xz_level_six(self):
        self.assertEqual(deb.deb_build_command(Path("payload"), Path("candidate.deb")),
                         ["dpkg-deb", "--root-owner-group", "-Zxz", "-z6",
                          "--uniform-compression", "--build", "payload", "candidate.deb"])

    def test_deb_deduplicates_only_matching_notice_and_python_aliases(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            notices = root / 'licenses/dependency-0-notices/host-copyrights/usr/share/doc'
            python = root / 'usr/bin/scripts/vinyl/runtime/lib'
            first = notices / 'first/copyright'
            second = notices / 'second/copyright'
            altered = notices / 'altered/copyright'
            different_time = notices / 'older/copyright'
            other = root / 'assets/copyright'
            alias = python / 'libpython3.14.so'
            library = python / 'libpython3.14.so.1.0'
            unrelated = python / 'libpython3.13.so'
            for path in (first, second, altered, different_time, other, alias, library, unrelated):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b'actual file' if path != altered else b'other bytes')
                timestamp = 1_000_000_000_000_000_000
                if path == different_time:
                    timestamp += 1_000_000_000
                elif path == library:
                    timestamp += 500_000_000
                os.utime(path, ns=(timestamp, timestamp))

            before = deb.installed_bytes(root)
            self.assertEqual(deb.deduplicate_payload(root), (2, 2 * len(b'actual file')))
            self.assertTrue(first.samefile(second))
            self.assertTrue(alias.samefile(library))
            for path in (altered, different_time, other, alias):
                self.assertFalse(first.samefile(path))
            self.assertFalse(library.samefile(unrelated))
            self.assertEqual(second.read_bytes(), b'actual file')
            self.assertEqual(library.read_bytes(), b'actual file')
            self.assertEqual(deb.installed_bytes(root), before - 2 * len(b'actual file'))
            self.assertEqual(deb.deduplicate_payload(root), (0, 0))

    def test_linux_release_entrypoints_enable_vinyl_with_its_catalogue_runtime(self):
        for path in (".github/workflows/release-linux-deb.yml", "tools/linux-release/build_release.sh"):
            source = (ROOT / path).read_text()
            with self.subTest(path=path):
                self.assertIn("unix-runtime.py", source)
                self.assertIn("-DCOLOSSEUM_VINYL_IN_APP=ON", source)
                self.assertIn("-DCOLOSSEUM_VINYL_RUNTIME_DIR=", source)
                for flag in ("COLOSSEUM_FERIA_IN_APP",
                             "COLOSSEUM_NO_ACCOUNT_EDITION", "COLOSSEUM_UPDATE_TESTING",
                             "COLOSSEUM_ENABLE_VINYL_QUALIFICATION", "COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES"):
                    self.assertIn("-D" + flag + "=OFF", source)
                self.assertIn("-DCOLOSSEUM_CONTENT_API_URL=https://colosseum-content-api.colosseum-watchparty-relay.workers.dev", source)

    def test_linux_candidate_artifact_names_use_the_expected_version(self):
        workflow = (ROOT / ".github/workflows/release-linux-deb.yml").read_text()
        self.assertIn("default: '1.4.0'", workflow)
        self.assertIn("Colosseum-$VERSION-linux-amd64.deb", workflow)
        self.assertIn("Colosseum-${{ env.VERSION }}-linux-deb-candidate", workflow)
        self.assertIn("Colosseum-${{ env.VERSION }}-linux-installed-smoke", workflow)
        self.assertIn('"Colosseum $VERSION"', workflow)
        self.assertNotIn("Colosseum-1.1.10-", workflow)
        self.assertIn('ar t "release-output/$deb" > release-output/deb-archive-members.txt', workflow)
        self.assertIn("control.tar.xz\\ndata.tar.xz", workflow)

    def test_shipping_cache_requires_both_worlds_explicitly_off(self):
        cache = ("CMAKE_BUILD_TYPE:STRING=Release\n"
                 "COLOSSEUM_NO_ACCOUNT_EDITION:BOOL=OFF\n"
                 "COLOSSEUM_FERIA_IN_APP:BOOL=OFF\n"
                 "COLOSSEUM_VINYL_IN_APP:BOOL=OFF\n"
                 "COLOSSEUM_CONTENT_API_URL:STRING=https://colosseum-content-api.colosseum-watchparty-relay.workers.dev\n")
        for version in ("1.4.0", "1.5.0", "1.5.1"):
            assembly.validate_shipping_cache(cache, version)
            for flag in ("COLOSSEUM_FERIA_IN_APP", "COLOSSEUM_VINYL_IN_APP"):
                for replacement in (flag + ":BOOL=ON\n", "", flag + ":BOOL=FALSE\n"):
                    with self.subTest(version=version, flag=flag, replacement=replacement):
                        with self.assertRaisesRegex(ValueError, "explicitly disabled"):
                            assembly.validate_shipping_cache(cache.replace(flag + ":BOOL=OFF\n", replacement), version)

    def test_positioning_keeps_its_matching_serialport_sdk_dependency(self):
        workflow = (ROOT / ".github/workflows/release-linux-deb.yml").read_text()
        modules = next(line for line in workflow.splitlines() if "modules:" in line)
        self.assertIn("qtpositioning", modules.split())
        self.assertIn("qtserialport", modules.split())
        self.assertNotIn("--exclude-plugin position/", workflow)

    def test_package_declares_the_system_ca_trust_dependency(self):
        packaging = (ROOT / "tools/linux-release/package_deb.py").read_text()
        # The Depends statement is a multi-line concatenated literal in the
        # source; join its fragments before reading the declared entries.
        literal = re.search(r"'Depends:(.*?)\\n'", packaging, re.S).group(1)
        depends = re.sub(r"'\s*'", "", literal)
        self.assertIn("ca-certificates", [entry.strip() for entry in depends.split(",")])

    def test_clean_install_proves_the_trust_dependency(self):
        workflow = (ROOT / ".github/workflows/release-linux-deb.yml").read_text()
        install = next(line for line in workflow.splitlines() if '"./$deb"' in line)
        # A recommendation or a preinstalled store would mask a missing Depends
        # entry, so the clean container must install with recommendations off.
        self.assertIn("--no-install-recommends", install)
        self.assertIn("ca-certificates-before.txt", workflow)
        self.assertIn("ca-certificates-after.txt", workflow)
        self.assertIn("'ii '", workflow)

    def test_installed_smoke_requires_online_tls_content(self):
        source = (ROOT / "tools/linux-release/smoke_installed.py").read_text()
        self.assertIn("SSL handshake failed", source)
        self.assertIn("'outcome') == 'prepared'", source)
        self.assertIn("networkBytes", source)
        self.assertIn("homeUniverseBannerArt", source)
        self.assertIn("readySource", source)

    def test_native_universe_art_needs_a_ready_provider_image(self):
        source = "image://universe-art/example/revision"
        self.assertEqual(smoke.loaded_universe_art({"status": 1, "source": source}, True), source)
        self.assertEqual(smoke.loaded_universe_art({"status": "Ready", "source": source}, True), source)
        self.assertFalse(smoke.loaded_universe_art({"status": "Loading", "source": source}, True))
        self.assertFalse(smoke.loaded_universe_art({"status": 2, "source": source}, True))
        self.assertFalse(smoke.loaded_universe_art({"status": 1, "source": "file:///bundled/board.webp"}, True))

    def test_native_universe_packages_can_prove_the_live_comics_catalogue(self):
        legacy = {"dataset": "content", "method": "bundle", "outcome": "prepared", "networkBytes": 100}
        disk = {"dataset": "comics", "method": "discoverFilters", "outcome": "prepared", "networkBytes": 0}
        network = dict(disk, networkBytes=200)
        records = [legacy, disk, network]
        self.assertEqual(smoke.startup_catalogue_records(records, True), [disk, network])
        self.assertEqual(smoke.startup_catalogue_records(records, False), [legacy])
        self.assertEqual(smoke.latest_live_catalogue([legacy, network, disk], True), network)
        self.assertIsNone(smoke.latest_live_catalogue([legacy, disk, dict(network, outcome='failure')], True))

    def test_installed_player_restores_export_ignored_fixture_before_use(self):
        workflow = (ROOT / ".github/workflows/release-linux-deb.yml").read_text()
        player_step = workflow.split("- name: Play a checked-in local fixture through installed Player 1", 1)[1]
        player_step = player_step.split("- name:", 1)[0]
        restore = "python3 scripts/restore_source_archive_media.py --scope capture"
        self.assertIn(restore, player_step)
        self.assertLess(player_step.index(restore), player_step.index("python3 tools/linux-release/smoke_installed_player.py"))
        self.assertIn('--fixture "$GITHUB_WORKSPACE/tests/lanista_capture/assets/Colosseum.mp4"', player_step)

    def test_catalogue_log_parsing_reads_real_records(self):
        broken_bundle = ('colosseum.catalogue.static: {"bucketAdmissions":0,"dataset":"content",'
                         '"method":"bundle","networkBytes":0,"networkFiles":1,"outcome":"failure"}\n'
                         'file:///opt/colosseum/qml/Main.qml:3906:33: QML QQuickImage*: SSL handshake failed: '
                         'The issuer certificate of a locally looked up certificate could not be found\n')
        records = smoke.parse_catalogue_records(broken_bundle)
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0]["dataset"], "content")
        self.assertEqual(smoke.content_bundle_records(records)[0]["outcome"], "failure")
        self.assertEqual(smoke.count_ssl_handshake_failures(broken_bundle), 1)
        prepared = ('colosseum.catalogue.static: {"dataset":"content","method":"bundle",'
                    '"networkBytes":4096,"networkFiles":2,"outcome":"prepared"}\n')
        records = smoke.parse_catalogue_records(prepared)
        bundle = smoke.content_bundle_records(records)[-1]
        self.assertEqual(bundle["outcome"], "prepared")
        self.assertEqual(smoke.count_ssl_handshake_failures(prepared), 0)
        self.assertEqual(smoke.parse_catalogue_records("not a catalogue line\n"), [])

    def test_version_comes_from_the_compiled_project(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory)
            (source / "native").mkdir()
            (source / "native/CMakeLists.txt").write_text("project(colosseum VERSION 1.1.9 LANGUAGES C CXX)\n")
            self.assertEqual(assembly.release_version(source), "1.1.9")

    def test_shipping_configuration_rejects_fixtures_and_wrong_catalogue_origin(self):
        cache = ("CMAKE_BUILD_TYPE:STRING=Release\n"
                 "COLOSSEUM_NO_ACCOUNT_EDITION:BOOL=OFF\n"
                 "COLOSSEUM_VINYL_IN_APP:BOOL=OFF\n"
                 "COLOSSEUM_CONTENT_API_URL:STRING=https://colosseum-content-api.colosseum-watchparty-relay.workers.dev\n")
        assembly.validate_shipping_cache(cache, "1.1.10")
        for flag in ("COLOSSEUM_UPDATE_TESTING", "COLOSSEUM_ENABLE_VINYL_QUALIFICATION",
                     "COLOSSEUM_ENABLE_VINYL_TEST_FIXTURES", "COLOSSEUM_NO_ACCOUNT_EDITION"):
            altered = cache.replace(flag + ":BOOL=OFF", flag + ":BOOL=ON")
            if altered == cache:
                altered += flag + ":BOOL=ON\n"
            with self.assertRaises(ValueError):
                assembly.validate_shipping_cache(altered)
        with self.assertRaises(ValueError):
            assembly.validate_shipping_cache(cache.replace("https://colosseum-content-api.", "https://staging."))
        with self.assertRaisesRegex(ValueError, "Vinyl must be explicitly disabled"):
            assembly.validate_shipping_cache(cache.replace("COLOSSEUM_VINYL_IN_APP:BOOL=OFF",
                                                             "COLOSSEUM_VINYL_IN_APP:BOOL=ON"), "1.1.10")
        with self.assertRaisesRegex(ValueError, "Vinyl must be explicitly disabled"):
            assembly.validate_shipping_cache(cache.replace("COLOSSEUM_VINYL_IN_APP:BOOL=OFF\n", ""), "1.1.10")
        # The shipping-only gate must not silently remove Vinyl from older package policies.
        assembly.validate_shipping_cache(cache.replace("COLOSSEUM_VINYL_IN_APP:BOOL=OFF",
                                                        "COLOSSEUM_VINYL_IN_APP:BOOL=ON"), "1.1.9")

    def test_160_shipping_configuration_requires_vinyl(self):
        cache = ("CMAKE_BUILD_TYPE:STRING=Release\n"
                 "COLOSSEUM_NO_ACCOUNT_EDITION:BOOL=OFF\n"
                 "COLOSSEUM_CONTENT_API_URL:STRING=https://colosseum-content-api.colosseum-watchparty-relay.workers.dev\n")
        for setting in ("", "COLOSSEUM_VINYL_IN_APP:BOOL=OFF\n"):
            with self.subTest(setting=setting), self.assertRaisesRegex(ValueError, "Vinyl must be enabled"):
                assembly.validate_shipping_cache(cache + setting, "1.6.0")
        assembly.validate_shipping_cache(cache + "COLOSSEUM_VINYL_IN_APP:BOOL=ON\n", "1.6.0")
        current = cache + "COLOSSEUM_VINYL_IN_APP:BOOL=ON\n"
        for version in ("1.9.0", "1.9.1"):
            assembly.validate_shipping_cache(current + "COLOSSEUM_FERIA_IN_APP:BOOL=OFF\n", version)
            for setting in ("", "COLOSSEUM_FERIA_IN_APP:BOOL=ON\n"):
                with self.subTest(version=version, setting=setting), self.assertRaisesRegex(ValueError, "Feria must be explicitly disabled"):
                    assembly.validate_shipping_cache(current + setting, version)


if __name__ == "__main__":
    unittest.main()
