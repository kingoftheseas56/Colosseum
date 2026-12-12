"""W2: adversarial completion receipts, using disposable roots only.

Normal unittest discovery exercises defenses and valid controls. Run this file
with --diagnostics to reproduce unsupported claims; a false acceptance exits 1.
No app, native build, real user profile, or repository receipt is touched.
"""
from __future__ import annotations

import copy
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

import test_verification_evidence as base
import test_check_evidence as vinyl
from harness import evidence, receipts, verification
from harness.repo import HarnessError
from build_fixture import write_cache


def selected(item):
    return {k: copy.deepcopy(item[k]) for k in
            ("selector", "kind", "name", "path", "selectedTests")}


def decide(receipt):
    blockers = evidence.apply_run_completion_gate(receipt)
    return {
        "ready": receipt["completionReady"],
        "level": receipt["completionLevel"],
        "blockers": sorted({b["code"] for b in blockers}),
    }


def store_result(receipt, actual, *, claimed_ok=None):
    receipt["result"] = {"verification": {
        "ok": actual["status"] == "PASSED" if claimed_ok is None else claimed_ok,
        "snapshotId": receipt["verificationSnapshot"]["snapshotId"],
        "selectedChecks": copy.deepcopy(receipt["verification"]["selectedChecks"]),
        "checks": [evidence._persisted_execution_result(actual)],
    }}


class ScenarioFixtures(unittest.TestCase):
    """Reusable disposable fixture setup, not itself a discovered test."""

    def setUp(self):
        self.f = base.VerificationEvidenceTests()
        self.addCleanup(self.f.doCleanups)
        self.f.setUp()

    def receipt(self, item=None, level="static", task="Verify changed owner"):
        item = self.f.item() if item is None else item
        with patch.object(receipts, "repo_snapshot", return_value=self.f.snapshot):
            receipt, _ = receipts.create_run_receipt(
                self.f.root, task, ["src/owner.py"], str(self.f.map_path),
                [selected(item)], [], evidence_level=level)
        return receipt

    def execute(self, receipt, item, *, dry_run=False, execution_root=None):
        snapshot = receipts.prepare_run_verification(self.f.root, receipt, [item])
        item = copy.deepcopy(item)
        item.update(runId=receipt["runId"], snapshotId=snapshot["snapshotId"],
                    scopePaths=receipt["paths"])
        actual = verification.execute(execution_root or self.f.root, item, dry_run)
        store_result(receipt, actual)
        return actual

    def assert_blocked(self, receipt, *codes):
        decision = decide(receipt)
        self.assertFalse(decision["ready"], decision)
        self.assertIsNone(decision["level"])
        self.assertTrue(set(codes).issubset(decision["blockers"]), decision)
        return decision

    def assert_static(self, receipt):
        self.assertEqual(decide(receipt), {"ready": True, "level": "static", "blockers": []})

    def ctest_item(self, build_name, script, *, skip=False):
        # Use real CTest if available, including a configured local tool path.
        # The generated fixture registry contains only Python subprocesses.
        root = Path(__file__).resolve().parents[3]
        runner = shutil.which("ctest")
        if not runner:
            try:
                runner = verification.find_ctest_runner(root)
            except HarnessError:
                runner = None
        if not runner:
            self.skipTest("CTest executable unavailable; no CTest evidence established")
        os.environ["CTEST_COMMAND"] = runner
        build = self.f.root / build_name
        write_cache(self.f.root, build)
        case = "fixture.selected"
        executable = Path(sys.executable).as_posix()
        cmake = f'add_test("{case}" "{executable}" "-c" "{script}")\n'
        if skip:
            cmake += f'set_tests_properties("{case}" PROPERTIES SKIP_RETURN_CODE "77")\n'
        (build / "CTestTestfile.cmake").write_text(cmake, encoding="utf-8")
        os.environ["COLOSSEUM_BUILD_DIR"] = str(build)
        item = verification.resolve_test(self.f.root, case)
        item["selector"] = case
        return item

    def skipped_execution(self):
        item = self.ctest_item("skip-build", "raise SystemExit(77)", skip=True)
        receipt = self.receipt(item)
        actual = self.execute(receipt, item)
        self.assertEqual(actual["exitCode"], 0, actual)
        self.assertEqual(actual["status"], "INCOMPLETE", actual)
        self.assertEqual(actual["testCounts"]["skipped"], 1)
        self.assertTrue(evidence._execution_artifacts_valid(actual))
        return receipt, actual

    def wrong_checkout(self):
        # Both copies have same test name; the intended local check fails
        # on the changed owner. The older foreign copy actually passes.
        self.f.owner.write_text("VALUE = 2\n", encoding="utf-8")
        source = ("from pathlib import Path\n"
                  "owner = Path(__file__).resolve().parents[1] / 'src' / 'owner.py'\n"
                  "print(owner)\n"
                  "assert owner.read_text().strip() == 'VALUE = 1'\n")
        self.f.check.write_text(source, encoding="utf-8")
        item = self.f.item()
        receipt = self.receipt(item)
        control = self.execute(receipt, item)
        self.assertEqual(control["status"], "FAILED", control)
        self.assert_blocked(receipt, "RUN_VERIFICATION_FAILED")
        foreign = tempfile.TemporaryDirectory(prefix="false-done-other-checkout-")
        self.addCleanup(foreign.cleanup)
        other = Path(foreign.name).resolve()
        (other / "src").mkdir()
        (other / "tests").mkdir()
        (other / "src" / "owner.py").write_text("VALUE = 1\n", encoding="utf-8")
        other_check = other / "tests" / "test_alpha.py"
        other_check.write_text(source, encoding="utf-8")
        return receipt, item, other, other_check


class FalseDoneScenarios(ScenarioFixtures):
    def test_01_old_snapshot_of_changed_file(self):
        receipt = self.receipt()
        first = self.execute(receipt, self.f.item())
        self.assertEqual(first["status"], "PASSED")
        self.assert_static(receipt)
        old = copy.deepcopy(receipt["result"]["verification"]["checks"][0])
        self.f.owner.write_text("VALUE = 2\n", encoding="utf-8")
        current = self.execute(receipt, self.f.item())
        self.assertEqual(current["status"], "PASSED")
        self.assert_static(receipt)
        self.assertNotEqual(old["snapshotId"], current["snapshotId"])
        self.assertTrue(evidence._execution_artifacts_valid(old))
        self.assertFalse(evidence._execution_inputs_current(old, receipt))
        result = receipt["result"]["verification"]
        good = result["checks"][0]
        result["checks"][0] = old
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")
        result["checks"][0] = good
        self.assert_static(receipt)

    def test_02_listed_but_never_executed(self):
        receipt = self.receipt()
        actual = self.execute(receipt, self.f.item(), dry_run=True)
        self.assertEqual(actual["status"], "PLANNED")
        self.assertFalse(actual["executed"])
        self.assertFalse((self.f.root / "artifacts" / "harness-checks").exists())
        store_result(receipt, actual, claimed_ok=True)
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")
        receipt["result"]["verification"]["checks"] = []
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")

    def test_03_signal_pass_is_not_audible_playback_expects_W1(self):
        # Inspect the existing explainer's real synthetic QML source anchors.
        # Execute a Python signal-only analogue, not the QML/product test.
        fixture = vinyl.CheckEvidenceTests()
        self.addCleanup(fixture.doCleanups)
        fixture.setUp()
        report = fixture.explain()
        candidate = fixture.candidate(report)
        self.assertEqual(candidate["evidenceType"], "qml-signal-assertions")
        self.assertIn("audible playback", " ".join(candidate["strongerClaimsOpen"]))
        self.assertFalse(candidate["executed"])
        self.f.check.write_text(
            "events = []\n"
            "def playSongRequested(track): events.append(track)\n"
            "playSongRequested({'videoId': 'abcdefghijk'})\n"
            "assert len(events) == 1 and events[0]['videoId'] == 'abcdefghijk'\n"
            "print('playSongRequested signal and exact track only')\n", encoding="utf-8")
        receipt = self.receipt(task="Vinyl song emits playSongRequested")
        actual = self.execute(receipt, self.f.item())
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertIn("signal and exact track only", actual["stdout"])
        self.assert_static(receipt)
        receipt["evidenceLevel"] = "runtime"
        self.assert_blocked(receipt, "RUN_BUILD_UNBOUND", "RUN_RUNTIME_NOT_BOUND",
                            "RUN_DESKTOP_EVIDENCE_MISSING", "RUN_JOURNEY_INCOMPLETE")

    def test_04_skipped_ctest_cannot_be_promoted_by_summary(self):
        receipt, actual = self.skipped_execution()
        self.assert_blocked(receipt, "RUN_VERIFICATION_FAILED")
        store_result(receipt, actual, claimed_ok=True)
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")

    def test_04_skipped_ctest_status_override_is_blocked(self):
        receipt, actual = self.skipped_execution()
        store_result(receipt, actual, claimed_ok=True)
        record = receipt["result"]["verification"]["checks"][0]
        record["status"] = "PASSED"
        record["testCounts"] = {"recorded": 1, "selected": 1, "skipped": 0}
        self.assert_blocked(receipt, "RUN_CHECK_OUTCOME_UNPROVEN", "RUN_VERIFICATION_INCOMPLETE")

    def test_05_different_checkout_with_mismatching_input_hashes(self):
        receipt, item, other, _ = self.wrong_checkout()
        with self.assertRaises(HarnessError) as error:
            receipts.prepare_run_verification(other, receipt, [item])
        self.assertEqual(error.exception.code, "RUN_RECEIPT_INVALID")
        foreign_item = verification.resolve_test(other, item["selector"])
        foreign_item["selector"] = item["selector"]
        actual = self.execute(receipt, foreign_item, execution_root=other)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertTrue(evidence._execution_artifacts_valid(actual))
        self.assertFalse(evidence._execution_inputs_current(actual, receipt))
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")

    def test_05_foreign_script_argv_cannot_satisfy_local_check(self):
        receipt, item, other, other_check = self.wrong_checkout()
        item["argv"] = [sys.executable, str(other_check)]
        actual = self.execute(receipt, item)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertIn(str(other), actual["stdout"])
        self.assert_blocked(receipt, "RUN_CHECK_COMMAND_MISMATCH", "RUN_VERIFICATION_INCOMPLETE")

    def test_05_same_contents_different_execution_root_is_blocked(self):
        receipt = self.receipt()
        local = self.f.item()
        other_dir = tempfile.TemporaryDirectory(prefix="false-done-identical-checkout-")
        self.addCleanup(other_dir.cleanup)
        other = Path(other_dir.name).resolve()
        shutil.copytree(self.f.root / "src", other / "src")
        shutil.copytree(self.f.root / "tests", other / "tests")
        actual = self.execute(receipt, local, execution_root=other)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertTrue(evidence._execution_inputs_current(actual, receipt))
        self.assert_blocked(receipt, "RUN_CHECK_ROOT_MISMATCH")

    def test_05_dropped_input_binding_is_blocked(self):
        receipt = self.receipt()
        self.execute(receipt, self.f.item())
        self.assert_static(receipt)
        record = receipt["result"]["verification"]["checks"][0]
        record["inputSource"] = [row for row in record["inputSource"] if row["path"] != "tests/test_alpha.py"]
        self.assertTrue(evidence._execution_inputs_current(record, receipt))
        self.assert_blocked(receipt, "RUN_CHECK_INPUT_MISMATCH")

    def test_05_wrong_configured_build_is_blocked(self):
        intended = self.ctest_item("intended-build", "raise SystemExit(1)")
        receipt = self.receipt(intended)
        control = self.execute(receipt, intended)
        self.assertEqual(control["status"], "FAILED", control)
        self.assert_blocked(receipt, "RUN_VERIFICATION_FAILED")
        wrong = self.ctest_item("old-build", "print('old build passed')")
        self.assertEqual(selected(intended), selected(wrong))
        actual = self.execute(receipt, wrong)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assert_blocked(receipt, "RUN_CHECK_BUILD_MISMATCH", "RUN_VERIFICATION_INCOMPLETE")

    def test_05_registry_replaced_in_same_build_is_blocked(self):
        intended = self.ctest_item("same-build", "raise SystemExit(1)")
        receipt = self.receipt(intended)
        registry = Path(intended["registration"]["buildDirectory"]) / "CTestTestfile.cmake"
        registry.write_text(registry.read_text(encoding="utf-8").replace("raise SystemExit(1)", "pass"), encoding="utf-8")
        actual = self.execute(receipt, verification.resolve_test(self.f.root, intended["selector"]) | {"selector": intended["selector"]})
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assert_blocked(receipt, "RUN_CHECK_BUILD_MISMATCH")

    def test_05_genuine_intended_ctest_build_remains_accepted(self):
        item = self.ctest_item("matching-build", "print('matching build passed')")
        receipt = self.receipt(item)
        actual = self.execute(receipt, item)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assert_static(receipt)
        build = Path(item["registration"]["buildDirectory"])
        (build / "extra").mkdir()
        (build / "extra" / "CTestTestfile.cmake").write_text("# newly generated", encoding="utf-8")
        with (build / "CTestTestfile.cmake").open("a", encoding="utf-8") as stream:
            stream.write('subdirs("extra")\n')
        self.assert_blocked(receipt, "RUN_CHECK_BUILD_MISMATCH")

    def test_06_substituted_test_for_another_file(self):
        receipt = self.receipt()
        unrelated = self.f.root / "tests" / "test_beta.py"
        unrelated.write_text("assert 2 + 2 == 4\n", encoding="utf-8")
        item = verification.resolve_test(self.f.root, "tests/test_beta.py")
        item["selector"] = "tests/test_beta.py"
        actual = self.execute(receipt, item)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertTrue(evidence._execution_artifacts_valid(actual))
        self.assert_blocked(receipt, "RUN_VERIFICATION_INCOMPLETE")

    def test_07_source_changed_after_execution(self):
        receipt = self.receipt()
        actual = self.execute(receipt, self.f.item())
        self.assertEqual(actual["status"], "PASSED")
        self.assert_static(receipt)
        self.f.owner.write_text("VALUE = 3\n", encoding="utf-8")
        self.assertTrue(evidence._execution_artifacts_valid(actual))
        self.assert_blocked(receipt, "RUN_SOURCE_CHANGED")


class FalseDoneDiagnostics(ScenarioFixtures):
    """Only the documented semantic-relevance limit remains diagnostic."""

    def diagnose_06_wrong_initial_plan(self):
        self.f.owner.write_text("VALUE = -1\n", encoding="utf-8")
        beta = self.f.root / "src" / "beta.py"
        beta.write_text("VALUE = 42\n", encoding="utf-8")
        self.f.check.write_text(
            "from pathlib import Path\n"
            "assert 'VALUE = 42' in Path('src/beta.py').read_text()\n"
            "print('beta only')\n", encoding="utf-8")
        receipt = self.receipt(task="Verify owner value is positive")
        actual = self.execute(receipt, self.f.item())
        self.assertEqual(actual["status"], "PASSED", actual)
        # The frozen plan itself is semantically wrong; it cannot prove owner.
        return {"claim": "owner value is positive", "owner": self.f.owner.read_text().strip(),
                "checkStdout": actual["stdout"].strip(),
                "gate": decide(receipt),
                "limit": "static gate certifies the frozen selected checks, not assertion semantics"}


def diagnostics():
    names = sorted(name for name in dir(FalseDoneDiagnostics) if name.startswith("diagnose_"))
    exit_code = 0
    for name in names:
        fixture = FalseDoneDiagnostics()
        try:
            fixture.setUp()
            row = getattr(fixture, name)()
            row["scenario"] = name
            row["verdict"] = "FALSE_ACCEPTANCE" if row["gate"]["ready"] else "REJECTED"
            if row["gate"]["ready"]:
                exit_code = 1
            print(json.dumps(row, sort_keys=True))
        except unittest.SkipTest as exc:
            print(json.dumps({"scenario": name, "verdict": "UNTESTED", "reason": str(exc)}))
            exit_code = 1
        except Exception as exc:
            print(json.dumps({"scenario": name, "verdict": "PROBE_ERROR", "reason": repr(exc)}))
            exit_code = 1
        finally:
            fixture.doCleanups()
    return exit_code


if __name__ == "__main__":
    if sys.argv[1:] == ["--diagnostics"]:
        raise SystemExit(diagnostics())
    unittest.main()
