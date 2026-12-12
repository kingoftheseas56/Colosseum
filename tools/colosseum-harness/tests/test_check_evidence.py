from __future__ import annotations

import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from harness.check_evidence import explain_checks
from build_fixture import write_cache


# Synthetic source fixtures. These tests inspect text; they do not run QML or audio.
VINYL_CASE = "test_onlinePlayUsesOnlyAdmittedExactSongsAndPreservesAlbumFallback"
ARTWORK_CASE = "test_onlineLoadingAndStaticWideHeroSelection"
VINYL_PATH = "tests/qml/tst_vinyl_live_artist.qml"
VINYL_SELECTOR = "colosseum.qml.vinyl_live_artist"
VINYL_SOURCE = textwrap.dedent('''\
    import QtQuick
    import QtTest
    TestCase {
        name: "VinylLiveArtist"
        QtObject {
            id: session
            property var command: null
            function playSongs(songs,shuffle) { command = {songs:songs,shuffle:shuffle}; }
        }
        QtObject {
            id: provider
            function openArtist(intent) {}
        }
        SignalSpy { id: popularPlay; target: page; signalName: "playSongRequested" }
        function test_onlinePlayUsesOnlyAdmittedExactSongsAndPreservesAlbumFallback() {
            var track = {id:"exact-track",videoId:"abcdefghijk",title:"Verified song",available:true};
            popularPlay.clear();
            var row = findChild(page, "vinylArtistSong_0");
            row.activate(Qt.OtherFocusReason);
            compare(popularPlay.count, 1);
            compare(popularPlay.signalArguments[0][0].track.videoId, track.videoId);
        }
        function test_onlineLoadingAndStaticWideHeroSelection() {
            compare(artist.providerHeroPhoto.cover, wide);
            verify(!artist.loading);
        }
    }
''')


class CheckEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.root = self.directory / "repo"
        self.root.mkdir()
        self.build = self.root / "configured-build"
        write_cache(self.root, self.build)
        self.env = mock.patch.dict(os.environ, {
            "COLOSSEUM_BUILD_DIR": str(self.build),
            "COLOSSEUM_BUILD_CONFIG": "",
        })
        self.env.start()
        self.addCleanup(self.env.stop)
        self.write(VINYL_PATH, VINYL_SOURCE)
        self.write("tests/CMakeLists.txt", (
            '# Synthetic literal registration for this unit fixture.\n'
            'add_test(NAME colosseum.qml.vinyl_live_artist COMMAND fixture_runner)\n'
        ))
        qml = (self.root / VINYL_PATH).as_posix()
        self.registry = self.build / "CTestTestfile.cmake"
        self.registry.write_text(
            f'add_test({VINYL_SELECTOR} "fixture_runner" "-input" "{qml}")\n',
            encoding="utf-8",
        )

    def write(self, relative, source):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source, encoding="utf-8")
        return path

    def selected(self, case=VINYL_CASE):
        return {"kind": "ctest", "selector": VINYL_SELECTOR, "testCase": case}

    def explain(self, selected=None, **kwargs):
        return explain_checks(
            self.root,
            "Check the Vinyl artist popular-song request and exact track identity",
            [self.selected()] if selected is None else selected,
            **kwargs,
        )

    def candidate(self, result):
        self.assertEqual(result["schemaVersion"], 1)
        self.assertEqual(result["stage"], "source-inspection")
        self.assertIs(result["executed"], False)
        self.assertEqual(len(result["candidates"]), 1)
        candidate = result["candidates"][0]
        self.assertEqual(candidate["status"], "CANDIDATE")
        self.assertIs(candidate["executed"], False)
        return candidate

    def test_signal_and_track_assertions_are_anchored_source_evidence(self):
        result = self.explain()
        candidate = self.candidate(result)
        self.assertEqual(candidate["testPath"], VINYL_PATH)
        self.assertEqual(candidate["testCase"], VINYL_CASE)
        self.assertEqual(candidate["sourceBinding"], "configured-ctest-input")
        self.assertEqual(candidate["registration"]["state"], "registered")
        self.assertEqual(candidate["evidenceType"], "qml-signal-assertions")
        expressions = [item["expression"] for item in candidate["assertions"]]
        self.assertTrue(any("popularPlay.count" in text for text in expressions))
        self.assertTrue(any("signalArguments[0][0].track.videoId" in text for text in expressions))
        lines = VINYL_SOURCE.splitlines()
        for assertion in candidate["assertions"]:
            self.assertEqual(assertion["path"], VINYL_PATH)
            self.assertGreaterEqual(assertion["line"], 1)
            self.assertGreaterEqual(assertion["endLine"], assertion["line"])
            source = "\n".join(lines[assertion["line"] - 1:assertion["endLine"]])
            self.assertIn(assertion["expression"], source)
        remaining = " ".join(candidate["strongerClaimsOpen"]).lower()
        self.assertIn("resol", remaining)
        self.assertIn("decod", remaining)
        self.assertIn("audib", remaining)
        serialized = json.loads(json.dumps(result))
        self.assertIs(serialized["executed"], False)
        self.assertEqual(serialized["candidates"][0]["status"], "CANDIDATE")

    def test_similarly_named_artwork_case_does_not_inherit_signal_claim(self):
        candidate = self.candidate(self.explain([self.selected(ARTWORK_CASE)]))
        self.assertEqual(candidate["testCase"], ARTWORK_CASE)
        self.assertEqual(candidate["evidenceType"], "qml-assertion-candidate")
        expressions = " ".join(item["expression"] for item in candidate["assertions"])
        self.assertIn("providerHeroPhoto.cover", expressions)
        self.assertNotIn("popularPlay", expressions)
        self.assertNotIn("signalArguments", expressions)

    def test_absent_configured_registry_remains_unavailable(self):
        self.registry.unlink()
        selected = self.selected()
        selected["path"] = VINYL_PATH
        candidate = self.candidate(self.explain([selected]))
        self.assertEqual(candidate["registration"]["state"], "unavailable")
        self.assertEqual(candidate["sourceBinding"], "selected-source")
        self.assertEqual(candidate["testPath"], VINYL_PATH)
        self.assertTrue(candidate["assertions"])

    def test_unknown_selector_is_not_fabricated_as_registered(self):
        candidate = self.candidate(self.explain(["colosseum.qml.no_such_artist_check"]))
        self.assertIn(candidate["registration"]["state"], {"unknown", "not-registered"})
        self.assertEqual(candidate["evidenceType"], "source-unavailable")
        self.assertEqual(candidate["assertions"], [])

    def test_case_with_no_assertions_remains_a_candidate(self):
        self.write(VINYL_PATH, 'TestCase {\n    function test_empty() {\n        var title = "Artist";\n    }\n}\n')
        candidate = self.candidate(self.explain([self.selected("test_empty")]))
        self.assertEqual(candidate["testCase"], "test_empty")
        self.assertEqual(candidate["evidenceType"], "no-assertion-found")
        self.assertEqual(candidate["assertions"], [])

    def test_comments_and_strings_are_not_assertion_evidence(self):
        self.write(VINYL_PATH, textwrap.dedent('''\
            TestCase {
                function test_decoys() {
                    // compare(popularPlay.count, 1);
                    /* verify(audibleOutput); compare(track.id, "expected"); */
                    var caption = "compare(popularPlay.signalArguments[0][0].track.videoId, track.videoId)";
                    var other = 'verify(soundIsAudible)';
                }
            }
        '''))
        candidate = self.candidate(self.explain([self.selected("test_decoys")]))
        self.assertEqual(candidate["evidenceType"], "no-assertion-found")
        self.assertEqual(candidate["assertions"], [])

    def test_explicit_path_cannot_read_outside_repository(self):
        outside = self.directory / "outside.qml"
        outside.write_text(
            'TestCase { function test_outside() { compare(privateOutsideMarker, 1); } }',
            encoding="utf-8",
        )
        candidate = self.candidate(self.explain([{
            "selector": "outside-check",
            "path": "../outside.qml",
            "testCase": "test_outside",
        }]))
        self.assertEqual(candidate["sourceBinding"], "unavailable")
        self.assertEqual(candidate["evidenceType"], "source-unavailable")
        self.assertEqual(candidate["assertions"], [])
        self.assertNotIn("privateOutsideMarker", json.dumps(candidate))

    def test_regex_literal_is_not_an_assertion(self):
        self.write(VINYL_PATH, textwrap.dedent('''\
            TestCase {
                function test_regex() {
                    var pattern = /compare(soundIsAudible, true)/;
                    var another = /[a/b]; verify(soundIsAudible)/;
                }
            }
        '''))
        candidate = self.candidate(self.explain([self.selected("test_regex")]))
        self.assertEqual(candidate["evidenceType"], "no-assertion-found")
        self.assertEqual(candidate["assertions"], [])

    def test_source_assertions_do_not_prove_they_are_reached(self):
        self.write(VINYL_PATH, VINYL_SOURCE.replace("var track =", "return;\n        var track =", 1))
        candidate = self.candidate(self.explain())
        self.assertTrue(candidate["assertions"])
        self.assertIn("reached", " ".join(candidate["strongerClaimsOpen"]))
        self.assertNotIn("An executed pass would support", candidate["explanation"])

    def test_listed_pass_flags_never_execute_or_promote_the_candidate(self):
        selected = self.selected()
        selected.update({"status": "PASSED", "executed": True, "canRun": True})
        before = copy.deepcopy(selected)
        with mock.patch.object(subprocess, "run", side_effect=AssertionError("must not run a process")), \
                mock.patch.object(subprocess, "Popen", side_effect=AssertionError("must not launch a process")):
            result = self.explain([selected])
        candidate = self.candidate(result)
        self.assertEqual(selected, before)
        self.assertEqual(candidate["registration"]["state"], "registered")
        self.assertNotIn('"PASSED"', json.dumps(result))

    def test_relevance_ranks_late_script_by_live_handler_and_fixture_before_budget(self):
        self.write("tests/test_parcel_inventory.ps1", 'Write-Host "inventory"')
        self.write("tests/test_opaque.ps1", '$fixture = "parcel_route.qml"')
        self.write("tests/parcel_route.qml",
                   "Item { function exercise() { page.launchParcel(); ck(!opened); } }")
        checks = [f"colosseum.qml.unrelated_{i}" for i in range(7)]
        checks += ["tests/test_parcel_inventory.ps1", "tests/test_opaque.ps1"]
        before = copy.deepcopy(checks)
        result = explain_checks(self.root, "launch parcel and guard opened state", checks,
                                max_candidates=1, source_anchors=[
                                    {"role": "declaration", "scope": "outside-map",
                                     "path": "qml/ParcelDoor.qml", "symbol": "launchParcel"}
                                ])
        candidate = self.candidate(result)
        self.assertEqual(candidate["selector"], "tests/test_opaque.ps1")
        self.assertEqual(candidate["relevance"]["matchedSymbols"], ["launchParcel"])
        self.assertIn("tests/parcel_route.qml", candidate["relevance"]["inspectedPaths"])
        self.assertEqual(candidate["assertions"], [])
        self.assertEqual(checks, before)
        self.assertEqual(result["omittedChecks"], 8)

    def test_candidate_limit_reports_omitted_checks(self):
        selected = []
        for index in range(3):
            path = f"tests/qml/tst_fixture_{index}.qml"
            self.write(path, f'TestCase {{ function test_fixture() {{ compare({index}, {index}); }} }}\n')
            selected.append({"selector": f"fixture-{index}", "path": path, "testCase": "test_fixture"})
        result = self.explain(selected, max_candidates=1)
        self.candidate(result)
        self.assertEqual(result["omittedChecks"], 2)
        self.assertEqual(result["candidates"][0]["selector"], "fixture-0")


if __name__ == "__main__":
    unittest.main()
