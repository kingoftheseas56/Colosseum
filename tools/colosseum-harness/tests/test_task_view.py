"""Presentation contracts; synthetic evidence is explicitly not runtime proof."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
from copy import deepcopy
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness.task_view import compact_cli, compact_task_context, project_task_context


def context_fixture():
    freshness = {"state": "SECTION_DRIFT", "authoritative": False,
                 "basisHead": "old", "currentHead": "new",
                 "changedSinceBasis": ["qml/Panel.qml", "tests/panel.qml"],
                 "expectedFingerprint": "old-digest", "actualFingerprint": "new-digest"}
    return {
        "ok": True, "command": "context-for-task",
        "repo": {"root": "/fixture", "head": "new", "branch": "feature",
                 "dirty": [" M qml/Panel.qml"], "dirtyKnown": True},
        "data": {
            "task": "Open or inspect a panel", "freshness": freshness,
            "domains": [{"id": "panel", "displayName": "Panel",
                         "host": {"path": "qml/Shell.qml"},
                         "changedSinceMap": ["qml/Panel.qml"],
                         "matchReasons": [{"kind": "task-text"}],
                         "owners": [{"path": "qml/Panel.qml"}]}],
            "ambiguous": True, "routingResolved": True, "readOnly": False,
            "knownConstraints": ["Two platform-specific implementations."],
            "verification": [{"kind": "ctest", "selector": "panel"}],
            "degradations": [{"code": "SECTION_CHANGED_SINCE_MAP",
                              "paths": ["qml/Panel.qml"]}],
            "unresolvedPaths": ["qml/Unknown.qml"], "map": "/fixture/map.json",
        },
        "evidence": [{"kind": "map-context", "freshness": deepcopy(freshness)}],
        "warnings": ["Registration unavailable."],
    }


class TaskViewTests(unittest.TestCase):
    def test_retains_identity_ambiguity_assertions_and_failure_boundaries(self):
        payload = context_fixture()
        original = deepcopy(payload)
        source = {"anchors": [{"path": "qml/Panel.qml", "line": 9}],
                  "ambiguities": [{"symbols": ["open", "inspect"]}], "gaps": ["platform"]}
        checks = {"candidates": [{"assertion": "compare(opened.count, 1)",
                                 "registration": "unavailable", "executed": False}],
                  "gaps": ["No real provider or playback proof."]}
        compact = compact_task_context(payload, source_evidence=source, check_evidence=checks)
        self.assertEqual(payload, original)
        self.assertEqual(compact["repo"]["root"], "/fixture")
        self.assertEqual(compact["repo"]["head"], "new")
        self.assertEqual(compact["repo"]["dirtyPathCount"], 1)
        self.assertEqual(compact["data"]["sourceEvidence"], source)
        self.assertEqual(compact["data"]["checkEvidence"], checks)
        self.assertTrue(compact["data"]["ambiguous"])
        self.assertEqual(compact["data"]["knownConstraints"], original["data"]["knownConstraints"])
        self.assertEqual(compact["data"]["unresolvedPaths"], ["qml/Unknown.qml"])
        self.assertEqual(compact["data"]["freshness"]["changedPathCount"], 2)
        self.assertIn("inspect current source", compact["warnings"][-1])
        self.assertIn("compact=false", compact["data"]["fullDiagnostics"]["mcp"])
        self.assertNotIn("changedSinceBasis", compact["evidence"][0]["freshness"])

    def test_retains_all_warnings_and_material_ambiguities_without_truncation(self):
        payload = context_fixture()
        payload["warnings"] = ["warning-" + str(i) for i in range(80)]
        ambiguities = [{"candidate": str(i)} for i in range(30)]
        result = compact_task_context(payload, source_evidence=ambiguities, check_evidence={})
        self.assertEqual(result["warnings"][:80], payload["warnings"])
        self.assertEqual(result["data"]["sourceEvidence"], ambiguities)

    def test_preserves_consultation_and_run_scope_exactly(self):
        payload = context_fixture()
        for key, value in {
            "consultation": {"session": "manual:fixture", "paths": ["qml/Panel.qml"]},
            "runId": "fixture-run", "receiptPath": "/fixture/receipt.json",
            "frozenJourneys": [{"path": "journey.json"}],
            "completionReady": False, "completionBlockers": [{"code": "BUILD_UNPROVED"}],
        }.items():
            payload["data"][key] = value
        result = compact_task_context(payload, source_evidence={}, check_evidence={})
        for key in ("consultation", "runId", "receiptPath", "frozenJourneys",
                    "completionReady", "completionBlockers"):
            self.assertEqual(result["data"][key], payload["data"][key])

    def test_failed_envelope_is_untouched(self):
        payload = context_fixture()
        payload.update(ok=False, error={"code": "MAP_STALE", "details": "x" * 12000})
        self.assertEqual(compact_task_context(payload, source_evidence={}, check_evidence={}), payload)

    def test_only_identical_producer_freshness_is_summarized(self):
        payload = context_fixture()
        source = {"freshness": deepcopy(payload["data"]["freshness"]),
                  "gaps": ["Unresolved platform"], "warnings": ["Inspect source"]}
        original = deepcopy(source)
        result = compact_task_context(payload, source_evidence=source, check_evidence={})
        evidence = result["data"]["sourceEvidence"]
        self.assertEqual(source, original)
        self.assertEqual(evidence["freshness"]["changedPathCount"], 2)
        self.assertNotIn("changedSinceBasis", evidence["freshness"])
        self.assertEqual(evidence["gaps"], source["gaps"])
        self.assertEqual(evidence["warnings"], source["warnings"])
        source["freshness"]["state"] = "DIFFERENT_SNAPSHOT"
        result = compact_task_context(payload, source_evidence=source, check_evidence={})
        self.assertEqual(result["data"]["sourceEvidence"], source)

    def test_real_producers_compose_without_changing_check_selection(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "qml").mkdir()
            (root / "tests").mkdir()
            (root / "qml/Panel.qml").write_text(
                "import QtQuick 2.15\nItem {\n"
                "    function openPanel() { opened = true }\n}\n",
                encoding="utf-8")
            (root / "tests/tst_panel.qml").write_text(
                "import QtTest 1.3\nTestCase {\n"
                "    function test_openPanel() { compare(opened.count, 1) }\n}\n",
                encoding="utf-8")
            payload = context_fixture()
            payload["repo"]["root"] = str(root)
            payload["data"]["task"] = "Open panel"
            payload["data"]["domains"][0]["qmlFiles"] = ["qml/Panel.qml"]
            checks = [{"path": "tests/tst_panel.qml", "testCase": "test_openPanel"}]
            payload["data"]["verification"] = checks
            original = deepcopy(payload)
            result = project_task_context(payload)
            self.assertEqual(payload, original)
            self.assertEqual(result["data"]["verification"], checks)
            anchors = result["data"]["sourceEvidence"]["anchors"]
            self.assertTrue(any(a["symbol"] == "openPanel" for a in anchors))
            evidence = result["data"]["checkEvidence"]
            self.assertFalse(evidence["executed"])
            candidate, = evidence["candidates"]
            self.assertEqual(candidate["selector"], "tests/tst_panel.qml")
            self.assertEqual(candidate["status"], "CANDIDATE")
            self.assertFalse(candidate["executed"])
            self.assertEqual(candidate["assertions"][0]["expression"],
                             "compare(opened.count, 1)")

    def invoke(self, args, payload=None, exit_code=0, projector=None):
        calls = []
        def delegate(arguments):
            calls.append(arguments)
            print(json.dumps(payload or context_fixture()))
            return exit_code
        output, errors = StringIO(), StringIO()
        project = projector or (lambda value: compact_task_context(
            value, source_evidence={"fixture": True}, check_evidence={"executed": False}))
        with redirect_stdout(output), redirect_stderr(errors):
            code = compact_cli(delegate, project, args)
        return code, output.getvalue(), errors.getvalue(), calls

    def test_detailed_mode_is_exact_delegation(self):
        args = ["context-for-task", "Panel", "--session", "manual:x", "--json"]
        code, output, errors, calls = self.invoke(args)
        self.assertEqual(code, 0)
        self.assertEqual(calls, [args])
        self.assertEqual(json.loads(output), context_fixture())

    def test_compact_delegates_once_and_preserves_session_scope(self):
        args = ["context-for-task", "Panel", "--path", "qml/Panel.qml",
                "--session", "manual:x", "--record-run", "--compact"]
        code, output, errors, calls = self.invoke(args)
        self.assertEqual(code, 0)
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0], args[:-1] + ["--json"])
        self.assertEqual(json.loads(output)["data"]["view"], "compact")

    def test_other_operation_is_rejected_before_any_effect(self):
        code, output, errors, calls = self.invoke(["test", "dangerous", "--run", "--compact"])
        self.assertEqual(code, 2)
        self.assertEqual(calls, [])
        self.assertIn("only available for context-for-task", errors)

    def test_delegate_error_is_returned_whole_and_projector_is_not_called(self):
        payload = context_fixture()
        payload.update(ok=False, error={"code": "MAP_STALE", "details": "y" * 12000})
        def forbidden(_):
            self.fail("A failed CLI result must not reach the projector.")
        code, output, _, calls = self.invoke(
            ["context-for-task", "Panel", "--compact"], payload, 2, forbidden)
        self.assertEqual(code, 2)
        self.assertEqual(json.loads(output), payload)

    def test_missing_producer_is_explicit_failure_with_original_receipt(self):
        payload = context_fixture()
        payload["data"]["consultation"] = {"session": "manual:x"}
        def unavailable(_):
            raise ImportError("Source/check producer adapter unavailable.")
        code, output, _, calls = self.invoke(
            ["context-for-task", "Panel", "--compact"], payload, projector=unavailable)
        result = json.loads(output)
        self.assertEqual(code, 2)
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"]["code"], "COMPACT_VIEW_UNAVAILABLE")
        self.assertEqual(result["data"]["consultation"], {"session": "manual:x"})


if __name__ == "__main__":
    unittest.main()
