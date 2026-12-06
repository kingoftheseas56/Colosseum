"""Synthetic source fixtures; these checks do not launch or prove the application."""
from __future__ import annotations

from copy import deepcopy
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness.source_anchors import locate_source_anchors
from harness.repo import HarnessError


class SourceAnchorTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.write("qml/Shell.qml", 'Item {\n function chooseWorld() { return "Nebula.qml"; }\n}\n')
        self.write("qml/Nebula.qml", """Item {
    function activateParcel(parcel, inspectParcel) {
        if (inspectParcel) previewParcel(parcel);
        else deliverParcel(parcel);
    }
    function homeParcel(parcel, action) {
        if (action === "open") previewParcel(parcel);
        else activateParcel(parcel, false);
    }
    onQuasarRequested: activateParcel(parcel, false)
}
""")
        self.context = {
            "freshness": {"state": "SECTION_DRIFT", "authoritative": True,
                          "changedSinceBasis": ["qml/Nebula.qml"], "basisHead": "before",
                          "currentHead": "after"},
            "degradations": [{"code": "SECTION_CHANGED_SINCE_MAP", "paths": ["qml/Nebula.qml"]}],
            "warnings": ["Retain this caller warning."],
            "domains": [{
                "id": "parcel", "displayName": "Parcel",
                "host": {"path": "qml/Shell.qml", "anchor": 'return "Nebula.qml"'},
                "entryPoints": ["qml/Nebula.qml"], "sourceRoots": ["qml/Nebula.qml"],
                "qmlFiles": ["qml/Nebula.qml"],
                "owners": [{"path": "qml/Nebula.qml", "provenance": [
                    {"path": "qml/Nebula.qml", "contains": "onQuasarRequested:"}]}],
                "changedSinceMap": ["qml/Nebula.qml"],
            }],
        }

    def write(self, path, text):
        target = self.root / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")

    def locate(self, task="parcel primary activation versus inspect", **kwargs):
        return locate_source_anchors(self.root, task, self.context, **kwargs)

    def named(self, result, name):
        return [item for item in result["anchors"] if item["symbol"] == name]

    def test_realistic_actions_and_host_are_separate_source_evidence(self):
        result = self.locate()
        self.assertEqual(self.named(result, "chooseWorld")[0]["line"], 2)
        self.assertTrue(self.named(result, "activateParcel"))
        self.assertTrue(self.named(result, "homeParcel"))
        self.assertFalse(result["runtimeVerified"])
        self.assertEqual(result["evidenceKind"], "source-declaration")
        self.assertLessEqual(result["selection"]["anchorCount"], 5)
        self.assertEqual(json.loads(json.dumps(result)), result)

    def test_move_unchanged_handler_updates_current_line_and_hash(self):
        before = self.named(self.locate("Find `onQuasarRequested`"), "onQuasarRequested")[0]
        path = self.root / "qml/Nebula.qml"
        path.write_text("\n" * 17 + path.read_text(encoding="utf-8"), encoding="utf-8")
        after = self.named(self.locate("Find `onQuasarRequested`"), "onQuasarRequested")[0]
        self.assertEqual(after["line"], before["line"] + 17)
        self.assertNotEqual(after["sha256"], before["sha256"])

    def test_removed_handler_is_not_replaced_by_a_call_or_stale_line(self):
        self.write("qml/Nebula.qml", "Item { function anotherRoute() { onQuasarRequested(); } }\n")
        result = self.locate("Find `onQuasarRequested`")
        self.assertFalse(self.named(result, "onQuasarRequested"))
        self.assertIn("MAPPED_ANCHOR_MISSING", {item["code"] for item in result["gaps"]})
        self.assertIn("SYMBOL_NOT_LOCATED", {item["code"] for item in result["gaps"]})

    def test_duplicate_handlers_keep_every_location_beyond_budget(self):
        self.write("qml/Nebula.qml", "Item {\n" + "\n".join(
            f" Item {{ onQuasarRequested: deliverParcel({index}) }}" for index in range(7)) + "\n}\n")
        result = self.locate("Find `onQuasarRequested`", max_anchors=1)
        handlers = self.named(result, "onQuasarRequested")
        self.assertEqual(len(handlers), 7)
        ambiguity = next(item for item in result["ambiguities"] if item["code"] == "SYMBOL_SCOPE_AMBIGUOUS")
        self.assertEqual(len(ambiguity["locations"]), 7)
        self.assertEqual({item["line"] for item in handlers}, set(range(2, 9)))
        self.assertGreater(result["selection"]["anchorCount"], 5)

    def test_comments_strings_and_inner_braces_cannot_manufacture_symbols(self):
        self.write("qml/Nebula.qml", """Item {
 // function fakeInspect() { }
 property string sample: "onQuasarRequested: fakeInspect()"
 /* onQuasarRequested: fakeInspect() */
 onQuasarRequested: function(event) {
     var literal = "}";
     function innerParcel() { return "{"; }
     deliverParcel(event);
 }
}
""")
        result = self.locate("Find `onQuasarRequested` and `fakeInspect`")
        handler = self.named(result, "onQuasarRequested")
        self.assertEqual(len(handler), 1)
        self.assertEqual((handler[0]["line"], handler[0]["endLine"]), (5, 9))
        self.assertFalse(self.named(result, "fakeInspect"))
        self.assertIn("fakeInspect", {item.get("symbol") for item in result["gaps"]})

    def test_host_literal_only_inside_comment_or_string_is_missing(self):
        self.write("qml/Shell.qml", """Item {
 // return "Nebula.qml"
 property string docs: 'return "Nebula.qml"'
}
""")
        result = self.locate()
        self.assertFalse([item for item in result["anchors"] if item["role"] == "host"])
        self.assertTrue(any(item["code"] == "MAPPED_ANCHOR_MISSING" and item["role"] == "host"
                            for item in result["gaps"]))

    def test_unfamiliar_component_dependency_is_found_without_a_directory_index(self):
        self.write("qml/Nebula.qml", "Item { CopperEngine { } }\n")
        self.write("qml/CopperEngine.qml", "Item {\n function frobnicateZircon() { polishCrystal(); }\n}\n")
        self.write("qml/Unrelated.qml", "Item { function frobnicateZircon() { wrong(); } }\n")
        result = self.locate("Locate `frobnicateZircon`")
        self.assertEqual([item["path"] for item in self.named(result, "frobnicateZircon")],
                         ["qml/CopperEngine.qml"])
        self.assertNotIn("qml/Unrelated.qml", result["scope"]["paths"])
        self.assertEqual(result["scope"]["componentHops"], 1)

    def test_caller_root_is_used_even_when_environment_points_elsewhere(self):
        with tempfile.TemporaryDirectory() as other:
            with patch.dict(os.environ, {"COLOSSEUM_ROOT": other}):
                result = self.locate("Find `onQuasarRequested`")
        self.assertEqual(result["root"], str(self.root.resolve()))
        self.assertTrue(self.named(result, "onQuasarRequested"))

    def test_freshness_and_degradations_survive_without_mutating_context(self):
        original = deepcopy(self.context)
        result = self.locate()
        self.assertEqual(self.context, original)
        self.assertEqual(result["freshness"], original["freshness"])
        self.assertEqual(result["degradations"], original["degradations"])
        self.assertEqual(result["domains"][0]["changedSinceMap"], ["qml/Nebula.qml"])
        self.assertEqual(result["warnings"], original["warnings"])
        result["freshness"]["state"] = "mutated"
        self.assertEqual(self.context, original)
        envelope = {"ok": True, "data": self.context, "warnings": ["Outer warning"]}
        self.assertEqual(locate_source_anchors(self.root, "parcel", envelope)["warnings"], ["Outer warning", "Retain this caller warning."])

    def test_missing_file_and_escaping_paths_are_explicit_gaps(self):
        self.context["domains"][0]["entryPoints"] += [
            "qml/Missing.qml", "../outside.qml", "C:/outside.qml"]
        result = self.locate()
        codes = {item["code"] for item in result["gaps"]}
        self.assertIn("SOURCE_UNAVAILABLE", codes)
        self.assertIn("SOURCE_PATH_REJECTED", codes)
        self.assertNotIn("../outside.qml", result["scope"]["paths"])
        self.assertEqual(result["freshness"], self.context["freshness"])

    def test_file_limits_are_unresolved_scope_not_global_symbol_absence(self):
        with patch("harness.source_anchors.MAX_FILES", 1):
            result = self.locate("Find `onQuasarRequested`")
        self.assertEqual(result["scope"]["filesRead"], 1)
        self.assertIn("FILE_LIMIT", {item["code"] for item in result["gaps"]})
        gap = next(item for item in result["gaps"] if item["code"] == "SYMBOL_NOT_LOCATED")
        self.assertIn("inspected scope", gap["reason"])

    def test_file_size_and_directory_limits_do_not_trigger_recursive_search(self):
        self.context["domains"][0]["sourceRoots"] += ["qml"]
        with patch("harness.source_anchors.MAX_FILE_BYTES", 50):
            result = self.locate()
        codes = {item["code"] for item in result["gaps"]}
        self.assertIn("FILE_TOO_LARGE", codes)
        self.assertIn("DIRECTORY_NOT_EXPANDED", codes)

    def test_platform_variants_are_not_collapsed(self):
        self.write("qml/phone/Parcel.qml", "Item { function activateParcel(item) { inspectParcel(item); } }\n")
        self.context["domains"][0]["entryPoints"].append("qml/phone/Parcel.qml")
        result = self.locate("Find `activateParcel`", max_anchors=1)
        self.assertEqual({item["path"] for item in self.named(result, "activateParcel")},
                         {"qml/Nebula.qml", "qml/phone/Parcel.qml"})
        self.assertTrue(any(item.get("symbol") == "activateParcel" for item in result["ambiguities"]))

    def test_ranked_budget_explicitly_leaves_other_surface_routes_unresolved(self):
        result = self.locate(max_anchors=2)
        self.assertEqual(len(result["anchors"]), 2)
        gap = next(item for item in result["gaps"] if item["code"] == "RANKED_SELECTION")
        self.assertGreater(gap["omittedCandidates"], 0)
        self.assertIn("surface/platform", gap["reason"])

    def test_rare_keyword_distractor_cannot_replace_multi_term_action_branch(self):
        path = self.root / "qml/Nebula.qml"
        path.write_text(path.read_text(encoding="utf-8") +
                        "\nfunction focusPrimaryControl() { unrelatedFocus(); }\n", encoding="utf-8")
        result = self.locate(max_anchors=2)
        self.assertTrue(self.named(result, "activateParcel"))
        self.assertFalse(self.named(result, "focusPrimaryControl"))

    def test_handler_blocks_may_start_on_the_following_line(self):
        for header in ("onQuasarRequested:", "onQuasarRequested: function(parcel)",
                       "onQuasarRequested: parcel =>"):
            with self.subTest(header=header):
                self.write("qml/Nebula.qml", "Item {\n " + header +
                           "\n {\n  inspectParcel(parcel);\n }\n}\n")
                found = self.named(self.locate("Find `onQuasarRequested`"), "onQuasarRequested")
                self.assertEqual((found[0]["line"], found[0]["endLine"]), (2, 5))
                self.assertIn("inspectParcel", json.dumps(found[0]["excerpt"]))

    def test_regular_expressions_cannot_end_or_fabricate_declarations(self):
        self.write("qml/Nebula.qml", """Item {
 function activateParcel(parcel) {
  var pattern = /}/;
  return /[{}\\/]/.test(parcel);
 }
 property var decoy: /onImaginary: {} /
 function ratio(width, height) { return width / height / 2; }
}
""")
        result = self.locate("Find `activateParcel`, `onImaginary`, and `ratio`")
        self.assertEqual(self.named(result, "activateParcel")[0]["endLine"], 5)
        self.assertFalse(self.named(result, "onImaginary"))
        self.assertTrue(self.named(result, "ratio"))

    def test_uncertain_slash_syntax_is_a_gap_not_a_fabricated_handler(self):
        self.write("qml/Nebula.qml", "Item { function boundary() { call() /onImaginary: {}/; } }\n")
        result = self.locate("Find `onImaginary`")
        self.assertFalse(self.named(result, "onImaginary"))
        self.assertIn("LEXICAL_SCOPE_UNCERTAIN", {item["code"] for item in result["gaps"]})

    def test_exhausted_anchor_budget_does_not_claim_no_matching_source(self):
        result = self.locate(max_anchors=1)
        self.assertGreater(result["selection"]["matchingCandidates"], 0)
        self.assertIn("RANKED_SELECTION", {item["code"] for item in result["gaps"]})
        self.assertNotIn("NO_RELEVANT_DECLARATION", {item["code"] for item in result["gaps"]})

    def test_oversized_files_still_consume_the_read_budget(self):
        self.context["domains"] = [{"id": "large", "entryPoints": [
            "qml/Large1.qml", "qml/Large2.qml", "qml/Large3.qml"]}]
        for number in range(1, 4):
            self.write(f"qml/Large{number}.qml", " " * 60)
        with patch("harness.source_anchors.MAX_FILES", 2), patch("harness.source_anchors.MAX_FILE_BYTES", 50):
            result = self.locate()
        self.assertEqual(result["scope"]["filesRead"], 2)
        self.assertEqual(result["scope"]["readAttempts"], 2)
        self.assertEqual(result["scope"]["filesParsed"], 0)
        self.assertIn({"code": "FILE_LIMIT", "path": "qml/Large3.qml"}, result["gaps"])

    def test_same_line_handlers_keep_distinct_columns_and_scopes(self):
        self.write("qml/Nebula.qml",
                   "Item { onQuasarRequested: deliverParcel(1) } Item { onQuasarRequested: deliverParcel(2) }\n")
        result = self.locate("Find `onQuasarRequested`", max_anchors=1)
        handlers = self.named(result, "onQuasarRequested")
        self.assertEqual(len(handlers), 2)
        self.assertEqual({item["line"] for item in handlers}, {1})
        self.assertEqual(len({item["column"] for item in handlers}), 2)
        ambiguity = next(item for item in result["ambiguities"] if item["code"] == "SYMBOL_SCOPE_AMBIGUOUS")
        self.assertEqual(len({item["column"] for item in ambiguity["locations"]}), 2)

    def test_routing_ambiguity_and_platform_constraints_survive(self):
        self.context["ambiguous"] = True
        self.context["knownConstraints"] = ["The phone uses a different input route."]
        result = self.locate()
        self.assertTrue(result["routingAmbiguous"])
        self.assertEqual(result["knownConstraints"], self.context["knownConstraints"])

    def test_outside_map_handler_beats_weak_world_name_and_keeps_map_unchanged(self):
        self.write("qml/Nebula.qml", "Item { function listParcels() { inspectParcel(); } }")
        self.write("qml/ParcelDoor.qml", "Item { function launchParcel() { deliverParcel(); } }")
        self.write("vendor/ParcelDoor.qml", "Item { function launchParcel() { wrong(); } }")
        self.write("native/build-debug/ParcelDoor.qml", "Item { function launchParcel() { wrong(); } }")
        self.write("third_party/ParcelDoor.qml", "Item { function launchParcel() { wrong(); } }")
        before = deepcopy(self.context)
        result = self.locate("How does launch parcel work?")
        found = self.named(result, "launchParcel")
        self.assertEqual([a["path"] for a in found], ["qml/ParcelDoor.qml"])
        self.assertEqual(found[0]["scope"], "outside-map")
        self.assertEqual(self.context, before)
        self.assertTrue(result["scope"]["fallback"]["triggered"])
        self.assertIn("OUTSIDE_MAP_ANCHOR", {gap["code"] for gap in result["gaps"]})

    def test_fallback_finds_cpp_and_js_definitions_not_calls(self):
        self.write("native/ParcelDoor.cpp",
                   "void Door::launchParcel(int id) { deliverParcel(id); }\n"
                   "void Door::launchParcel(int id);\n")
        self.write("qml/ParcelRoute.js", "const sendParcel = (id) => { deliverParcel(id); };")
        self.write("qml/Decoy.qml", "Item { function helper() { launchParcel(4); } }")
        result = self.locate("Find \`launchParcel\` and \`sendParcel\`")
        self.assertEqual(self.named(result, "Door::launchParcel")[0]["path"], "native/ParcelDoor.cpp")
        self.assertEqual(self.named(result, "sendParcel")[0]["path"], "qml/ParcelRoute.js")
        self.assertFalse(self.named(result, "launchParcel"))
        self.assertNotIn("SYMBOL_NOT_LOCATED", {gap["code"] for gap in result["gaps"]})

    def test_fallback_obeys_independent_file_and_byte_budgets(self):
        for index in range(8):
            self.write(f"qml/Launch{index}.qml", "Item { function launchParcel() { } }")
        with patch("harness.source_anchors.FALLBACK_MAX_FILES", 2), \
             patch("harness.source_anchors.FALLBACK_MAX_BYTES", 90):
            result = self.locate("Find \`launchParcel\`")
        scope = result["scope"]["fallback"]
        self.assertLessEqual(scope["filesRead"], 2)
        self.assertLessEqual(scope["bytesRead"], 90)
        self.assertTrue(scope["budgetExhausted"])
        self.assertIn("FALLBACK_BUDGET_EXHAUSTED", {gap["code"] for gap in result["gaps"]})

    def test_strong_mapped_declaration_does_not_scan_outside_map(self):
        self.write("qml/ParcelDoor.qml", "Item { function activateParcel() { } }")
        result = self.locate("activate parcel")
        self.assertFalse(result["scope"]["fallback"]["triggered"])
        self.assertNotIn("qml/ParcelDoor.qml", [a["path"] for a in result["anchors"]])

    def test_no_implicit_root_or_invalid_input_fallback(self):
        with self.assertRaises(HarnessError):
            self.locate("")
        with self.assertRaises(HarnessError):
            self.locate(max_anchors=0)
        with self.assertRaises(HarnessError):
            locate_source_anchors(self.root, "parcel", {"domains": "invalid"})
        with self.assertRaises(HarnessError):
            locate_source_anchors(self.root / "absent", "parcel", self.context)


if __name__ == "__main__":
    unittest.main()
