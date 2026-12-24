"""Focused harness verification contracts; no Git mutations and no application launch."""
from __future__ import annotations

import copy
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import colosseum_cli as cli
from harness import evidence, receipts, runtime, verification
from harness.repo import HarnessError
from build_fixture import write_cache


class VerificationEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="harness-proof-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        for name in ("native", "qml", "tests", "src"):
            (self.root / name).mkdir()
        self.owner = self.root / "src" / "owner.py"
        self.owner.write_text("VALUE = 1\n", encoding="utf-8")
        self.check = self.root / "tests" / "test_alpha.py"
        self.check.write_text("print('actual check executed')\n", encoding="utf-8")
        self.map_path = self.root / "map.json"
        self.map_path.write_text("{}\n", encoding="utf-8")
        self.env = patch.dict(os.environ, {}, clear=False)
        self.env.start()
        self.addCleanup(self.env.stop)
        for key in ("COLOSSEUM_BUILD_DIR", "COLOSSEUM_BUILD_CONFIG", "CTEST_COMMAND", "COLOSSEUM_MAP", "COLOSSEUM_BRIDGE_PYTHON"):
            os.environ.pop(key, None)
        self.snapshot = {"root": str(self.root), "head": "a" * 40, "branch": "feature/proof", "dirty": []}

    def item(self):
        value = verification.resolve_test(self.root, "tests/test_alpha.py")
        value["selector"] = "tests/test_alpha.py"
        return value

    def make_receipt(self, level="static"):
        item = self.item()
        selected = [{k: item[k] for k in ("selector", "kind", "name", "path", "selectedTests")}]
        with patch.object(receipts, "repo_snapshot", return_value=self.snapshot):
            receipt, path = receipts.create_run_receipt(
                self.root, "Verify alpha", ["src/owner.py"], str(self.map_path),
                selected, [], evidence_level=level)
        return receipt, path, item

    def prove(self, receipt, item):
        snap = receipts.prepare_run_verification(self.root, receipt, [item])
        item.update({"runId": receipt["runId"], "snapshotId": snap["snapshotId"],
                     "scopePaths": receipt["paths"]})
        actual = verification.execute(self.root, item, False)
        receipt["result"] = {"verification": {
            "ok": actual["status"] == "PASSED", "snapshotId": snap["snapshotId"],
            "selectedChecks": copy.deepcopy(receipt["verification"]["selectedChecks"]),
            "checks": [evidence._persisted_execution_result(actual)],
        }}
        return actual

    def codes(self, receipt):
        return {b["code"] for b in evidence.run_completion_blockers(receipt)}

    def test_real_python_check_executes_and_keeps_hashed_logs(self):
        actual = verification.execute(self.root, self.item(), False)
        self.assertEqual(actual["status"], "PASSED")
        self.assertTrue(actual["executed"])
        self.assertTrue(actual["sourceStable"])
        self.assertIn("actual check executed", actual["stdout"])
        self.assertTrue(evidence._execution_artifacts_valid(actual))
        self.assertGreaterEqual(actual["durationSeconds"], 0)

    def test_dry_run_never_executes_or_creates_artifacts(self):
        actual = verification.execute(self.root, self.item(), True)
        self.assertEqual(actual["status"], "PLANNED")
        self.assertFalse(actual["executed"])
        self.assertNotIn("exitCode", actual)
        self.assertFalse((self.root / "artifacts").exists())

    def test_missing_runner_is_not_success(self):
        item = self.item()
        item["argv"] = ["definitely-missing-colosseum-runner", "x"]
        actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "BLOCKED")
        self.assertIsNone(actual["exitCode"])
        self.assertEqual(actual["error"]["code"], "RUNNER_MISSING")

    def test_missing_node_is_reported_at_resolution(self):
        path = self.root / "tests" / "test_node.mjs"
        path.write_text("console.log('ok')", encoding="utf-8")
        with patch.object(verification.shutil, "which", return_value=None):
            item = verification.resolve_test(self.root, "tests/test_node.mjs")
        self.assertFalse(item["runnerAvailable"])
        self.assertFalse(item["canRun"])

    def test_lanista_modules_share_one_contract_check(self):
        path = self.root / "tests" / "test_lanista_app_contract.mjs"
        path.write_text("console.log('ok')", encoding="utf-8")
        modules = ["qml/lanista/Personal.js", "qml/lanista/Settings.js"]
        with patch.object(verification, "repo_snapshot", return_value=self.snapshot):
            plan, _ = verification.verify_plan(self.root, None, modules)
        self.assertEqual([item["selector"] for item in plan], [path.stem])
        self.assertEqual([reason["path"] for reason in plan[0]["selectionReasons"]], modules)

    def test_unresolved_mapped_check_is_retained_as_blocked(self):
        domain = {"id": "alpha", "ctests": [], "checks": ["tests/test_alpha.py", "tests/test_missing.py"]}
        with patch.object(verification, "repo_snapshot", return_value=self.snapshot), \
             patch.object(verification, "load_map", return_value=(self.map_path, {})), \
             patch.object(verification, "map_basis", return_value=("a" * 40, "master")), \
             patch.object(verification, "map_freshness", return_value={"state": "FRESH"}), \
             patch.object(verification, "inspect_map", return_value={"domain": domain}):
            plan, warnings = verification.verify_plan(self.root, str(self.map_path), ["src/owner.py"])
        self.assertEqual(len(plan), 2)
        self.assertEqual(plan[1]["kind"], "blocked")
        self.assertEqual(plan[1]["error"]["code"], "TEST_NOT_FOUND")
        self.assertTrue(warnings)

    def test_unmapped_changed_file_is_blocked(self):
        with patch.object(verification, "repo_snapshot", return_value=self.snapshot):
            plan, _ = verification.verify_plan(self.root, None, ["src/owner.py"])
        self.assertEqual(plan[0]["error"]["code"], "NO_VERIFICATION_FOR_PATH")

    def test_generated_registry_can_resolve_cmake_expanded_name(self):
        build = self.root / "custom-build"
        write_cache(self.root, build)
        (build / "CTestTestfile.cmake").write_text('add_test("expanded.case" "python" "-c" "pass")\n', encoding="utf-8")
        os.environ["COLOSSEUM_BUILD_DIR"] = str(build)
        with patch.object(verification, "find_ctest_runner", return_value=sys.executable):
            item = verification.resolve_test(self.root, "expanded.case")
        self.assertEqual(item["name"], "expanded.case")
        self.assertFalse(item["registration"]["sourceCMake"])
        self.assertEqual(item["registration"]["buildDirectory"], str(build))
        self.assertIn("--no-tests=error", item["argv"])

    def test_configured_build_override_is_portable(self):
        build = self.root / "output" / "linux-debug"
        write_cache(self.root, build)
        (build / "CTestTestfile.cmake").write_text('add_test("portable.test" "runner")\n', encoding="utf-8")
        os.environ["COLOSSEUM_BUILD_DIR"] = "output/linux-debug"
        names, files = verification.discover_built_ctest_registry(self.root)
        self.assertEqual(names, ["portable.test"])
        self.assertEqual(files, ["output/linux-debug/CTestTestfile.cmake"])

    def test_multiple_builds_require_an_explicit_choice(self):
        for rel in ("native/build", "build"):
            build = self.root / rel
            build.mkdir()
            (build / "CTestTestfile.cmake").write_text("", encoding="utf-8")
        with self.assertRaises(HarnessError) as err:
            verification.build_directory(self.root)
        self.assertEqual(err.exception.code, "BUILD_DIRECTORY_AMBIGUOUS")

    def test_script_does_not_require_resolving_ambiguous_builds(self):
        for rel in ("native/build", "build"):
            build = self.root / rel
            build.mkdir()
            (build / "CTestTestfile.cmake").write_text("", encoding="utf-8")
        self.assertEqual(self.item()["kind"], "script")

    def test_source_declaration_is_not_a_configured_registry(self):
        (self.root / "tests" / "CMakeLists.txt").write_text("add_test(NAME source.only COMMAND x)\n", encoding="utf-8")
        with self.assertRaises(HarnessError) as err:
            verification.resolve_test(self.root, "source.only")
        self.assertEqual(err.exception.code, "TEST_REGISTRY_UNAVAILABLE")

    def test_ctest_skip_cannot_pass_even_with_exit_zero(self):
        item = {"kind": "ctest", "name": "skip.me", "argv": [sys.executable],
                "canRun": True, "selectedTests": ["skip.me"]}
        def fake_run(argv, root, timeout):
            junit = Path(argv[argv.index("--output-junit") + 1])
            junit.write_text('<testsuite><testcase name="skip.me"><skipped/></testcase></testsuite>', encoding="utf-8")
            return subprocess.CompletedProcess(argv, 0, "", "")
        with patch.object(verification, "run", side_effect=fake_run):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["exitCode"], 0)
        self.assertEqual(actual["status"], "INCOMPLETE")
        self.assertEqual(actual["error"]["code"], "TEST_EXECUTION_UNPROVEN")

    def test_ctest_zero_exit_without_junit_is_unproven(self):
        item = {"kind": "ctest", "name": "missing.xml", "argv": [sys.executable], "canRun": True}
        with patch.object(verification, "run", return_value=subprocess.CompletedProcess([], 0, "", "")):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "INCOMPLETE")

    def test_real_ctest_fixture_runs_selected_test(self):
        runner = shutil.which("ctest")
        if not runner:
            self.skipTest("CTest is absent on this host; no configured application test run is implied.")
        build = self.root / "build"
        write_cache(self.root, build)
        executable = str(Path(sys.executable)).replace("\\", "/")
        (build / "CTestTestfile.cmake").write_text(
            f'add_test([=[fixture.selected]=] "{executable}" "-c" "print(123)")\n', encoding="utf-8")
        os.environ["COLOSSEUM_BUILD_DIR"] = str(build)
        os.environ["CTEST_COMMAND"] = runner
        item = verification.resolve_test(self.root, "fixture.selected")
        actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "PASSED", actual)
        self.assertEqual(actual["testCounts"]["selected"], 1)

    def test_ctest_run_gets_qt_paths_from_the_build_cache(self):
        runner = shutil.which("ctest")
        if not runner:
            self.skipTest("CTest is absent on this host.")
        build = self.root / "build"
        cache = write_cache(self.root, build)
        qt = self.root / "fakeqt"
        (qt / "bin").mkdir(parents=True)
        with cache.open("a", encoding="utf-8") as stream:
            stream.write(f"Qt6_DIR:PATH={(qt / 'lib' / 'cmake' / 'Qt6').as_posix()}\n")
        script = build / "needs_qt.py"
        script.write_text(
            "import os\n"
            "assert 'fakeqt' in os.environ['PATH']\n"
            "assert os.environ['QML_IMPORT_PATH'].endswith('qml')\n"
            "assert os.environ['QT_PLUGIN_PATH'].endswith('plugins')\n", encoding="utf-8")
        executable = Path(sys.executable).as_posix()
        (build / "CTestTestfile.cmake").write_text(
            f'add_test([=[fixture.qt]=] "{executable}" "{script.as_posix()}")\n', encoding="utf-8")
        os.environ["COLOSSEUM_BUILD_DIR"] = str(build)
        os.environ["CTEST_COMMAND"] = runner
        os.environ.pop("QML_IMPORT_PATH", None)
        os.environ.pop("QT_PLUGIN_PATH", None)
        actual = verification.execute(self.root, verification.resolve_test(self.root, "fixture.qt"), False)
        self.assertEqual(actual["status"], "PASSED", actual)

    def test_no_verification_snapshot_is_incomplete(self):
        receipt, _, _ = self.make_receipt()
        self.assertIn("RUN_SOURCE_NOT_VERIFIED", self.codes(receipt))
        self.assertFalse(receipt["completionReady"])

    def test_snapshot_is_created_after_intended_edits(self):
        receipt, _, item = self.make_receipt()
        self.owner.write_text("VALUE = 2\n", encoding="utf-8")
        actual = self.prove(receipt, item)
        self.assertEqual(actual["status"], "PASSED")
        self.assertNotEqual(receipt["source"], receipt["verificationSnapshot"]["source"])
        self.assertEqual(self.codes(receipt), set())

    def test_static_proof_can_complete_without_runtime(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        self.assertEqual(evidence.apply_run_completion_gate(receipt), [])
        self.assertTrue(receipt["completionReady"])
        self.assertEqual(receipt["completionLevel"], "static")
        self.assertIsNone(receipt["runtime"])

    def test_source_changed_after_checks_invalidates_completion(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        self.owner.write_text("VALUE = 3\n", encoding="utf-8")
        self.assertIn("RUN_SOURCE_CHANGED", self.codes(receipt))

    def test_check_changed_after_checks_invalidates_completion(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        self.check.write_text("print('different check')\n", encoding="utf-8")
        self.assertIn("RUN_SOURCE_CHANGED", self.codes(receipt))

    def test_changed_map_requires_new_consultation(self):
        receipt, _, item = self.make_receipt()
        self.map_path.write_text('{"changed":true}', encoding="utf-8")
        with self.assertRaises(HarnessError) as err:
            receipts.prepare_run_verification(self.root, receipt, [item])
        self.assertEqual(err.exception.code, "RUN_MAP_CHANGED")

    def test_map_changed_after_checks_invalidates_completion(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        self.map_path.write_text('{"changed":true}', encoding="utf-8")
        self.assertIn("RUN_MAP_CHANGED", self.codes(receipt))

    def test_log_tampering_invalidates_evidence(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        logs = receipt["result"]["verification"]["checks"][0]["evidenceFiles"]
        Path(logs[0]["path"]).write_text("replacement", encoding="utf-8")
        self.assertIn("RUN_VERIFICATION_INCOMPLETE", self.codes(receipt))

    def test_dry_run_cannot_be_forged_as_a_pass(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        receipt["result"]["verification"]["checks"][0]["dryRun"] = True
        self.assertIn("RUN_VERIFICATION_INCOMPLETE", self.codes(receipt))

    def test_substituted_check_cannot_satisfy_frozen_selection(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        receipt["result"]["verification"]["checks"][0]["selector"] = "some.other.test"
        self.assertIn("RUN_VERIFICATION_INCOMPLETE", self.codes(receipt))

    def test_new_snapshot_invalidates_prior_result(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        old_id = receipt["verificationSnapshot"]["snapshotId"]
        new = receipts.prepare_run_verification(self.root, receipt, [item])
        self.assertNotEqual(new["snapshotId"], old_id)
        self.assertIsNone(receipt["result"])
        self.assertIn("RUN_VERIFICATION_INCOMPLETE", self.codes(receipt))

    def test_runtime_proof_requires_runtime_build_capture_and_journey(self):
        receipt, _, item = self.make_receipt("runtime")
        self.prove(receipt, item)
        self.assertTrue({"RUN_RUNTIME_NOT_BOUND", "RUN_DESKTOP_EVIDENCE_MISSING",
                         "RUN_BUILD_UNBOUND", "RUN_JOURNEY_INCOMPLETE"}.issubset(self.codes(receipt)))

    def test_unsupported_claim_level_is_rejected(self):
        with self.assertRaises(HarnessError) as err:
            self.make_receipt("magical")
        self.assertEqual(err.exception.code, "EVIDENCE_LEVEL_INVALID")

    def test_source_changed_during_check_is_invalidated(self):
        self.check.write_text("from pathlib import Path\nPath('src/owner.py').write_text('VALUE = 9')\n", encoding="utf-8")
        item = self.item()
        item["scopePaths"] = ["src/owner.py"]
        actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["exitCode"], 0)
        self.assertFalse(actual["sourceStable"])
        self.assertEqual(actual["status"], "INVALIDATED")

    def test_zero_unittest_cases_is_not_a_pass(self):
        item = {"kind": "python-unittest", "name": "empty", "argv": [sys.executable],
                "selectedTests": [], "canRun": True}
        with patch.object(verification, "run",
                          return_value=subprocess.CompletedProcess([], 0, "", "Ran 0 tests\nOK\n")):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "INCOMPLETE")

    def test_all_unittest_cases_skipped_is_not_a_pass(self):
        item = {"kind": "python-unittest", "name": "skip", "argv": [sys.executable],
                "selectedTests": [], "canRun": True}
        with patch.object(verification, "run",
                          return_value=subprocess.CompletedProcess([], 0, "", "Ran 3 tests\nOK (skipped=3)\n")):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "INCOMPLETE")

    def test_png_without_run_binding_does_not_count_as_runtime_evidence(self):
        receipt, _, item = self.make_receipt("runtime")
        self.prove(receipt, item)
        png = self.root / "unbound.png"
        png.write_bytes(b"\\x89PNG\\r\\n\\x1a\\nfixture")
        receipt["desktopEvidence"] = [str(png)]
        self.assertIn("RUN_DESKTOP_EVIDENCE_UNBOUND", self.codes(receipt))

    def test_capture_binding_requires_same_run_snapshot_session_and_pid(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        receipt["runtime"] = {"sessionId": "session1", "pid": 4242, "exeSha256": "b" * 64}
        binding = {"runId": receipt["runId"], "snapshotId": receipt["verificationSnapshot"]["snapshotId"],
                   "sessionId": "session1", "pid": 4242, "exeSha256": "b" * 64}
        self.assertTrue(evidence._capture_bound({"binding": binding}, receipt))
        for key, value in {"runId": "other", "snapshotId": "old", "sessionId": "old",
                           "pid": 4243, "exeSha256": "c" * 64}.items():
            with self.subTest(key=key):
                changed = dict(binding)
                changed[key] = value
                self.assertFalse(evidence._capture_bound({"binding": changed}, receipt))

    def test_changed_frozen_plan_invalidates_completion(self):
        receipt, _, item = self.make_receipt()
        self.prove(receipt, item)
        receipt["verification"]["selectedChecks"][0]["selector"] = "new.check"
        self.assertIn("RUN_VERIFY_PLAN_CHANGED", self.codes(receipt))

    def test_verification_input_changed_after_checks_invalidates_completion(self):
        receipt, _, item = self.make_receipt()
        registry = self.root / "registry.cmake"
        registry.write_text("initial test registration", encoding="utf-8")
        item["selectionReasons"] = [{"kind": "configured-registry", "path": "registry.cmake"}]
        self.prove(receipt, item)
        self.assertEqual(self.codes(receipt), set())
        registry.write_text("changed registered executable", encoding="utf-8")
        self.assertIn("RUN_VERIFICATION_INCOMPLETE", self.codes(receipt))

    def bridge_fixture(self):
        bridge = self.root / "tools" / "colosseum-harness" / "agent_bridge"
        (bridge / "tests").mkdir(parents=True)
        (bridge / "src").mkdir()
        (bridge / "tests" / "test_bridge.py").write_text("def test_bridge(): assert True", encoding="utf-8")
        (bridge / "src" / "bridge.py").write_text("VALUE = 1", encoding="utf-8")
        return bridge

    def test_bridge_changes_route_to_bridge_suite_only(self):
        self.bridge_fixture()
        with patch.object(verification, "repo_snapshot", return_value=self.snapshot), \
             patch.object(verification.importlib.util, "find_spec", return_value=None):
            plan, _ = verification.verify_plan(self.root, None,
                ["tools/colosseum-harness/agent_bridge/src/bridge.py"])
        self.assertEqual([item["selector"] for item in plan], ["bridge-unit-suite"])
        self.assertEqual(plan[0]["kind"], "python-pytest")

    def test_bridge_missing_environment_is_blocked(self):
        self.bridge_fixture()
        with patch.object(verification.importlib.util, "find_spec", return_value=None):
            item = verification.resolve_test(self.root, "bridge-unit-suite")
        self.assertFalse(item["runnerAvailable"])
        self.assertFalse(item["canRun"])

    def test_bridge_python_override_preserves_source_import_path(self):
        bridge = self.bridge_fixture()
        os.environ["COLOSSEUM_BRIDGE_PYTHON"] = sys.executable
        item = verification.resolve_test(self.root, "bridge-unit-suite")
        self.assertEqual(item["argv"][0], sys.executable)
        self.assertEqual(item["argv"][1:3], ["-m", "pytest"])
        self.assertEqual(item["environment"]["PYTHONPATH"], str(bridge / "src"))
        self.assertTrue(item["canRun"])

    def test_electron_changes_do_not_receive_unrelated_core_test_claim(self):
        with patch.object(verification, "repo_snapshot", return_value=self.snapshot):
            plan, _ = verification.verify_plan(self.root, None,
                ["tools/colosseum-harness/desktop/src/App.tsx"])
        self.assertEqual(plan[0]["error"]["code"], "NO_VERIFICATION_FOR_PATH")

    def test_pytest_skipped_case_makes_suite_incomplete(self):
        item = {"kind": "python-pytest", "name": "bridge-unit-suite", "argv": [sys.executable],
                "canRun": True, "selectedTests": ["one", "two"]}
        def fake_run(argv, root, timeout):
            junit = Path(argv[argv.index("--junitxml") + 1])
            junit.write_text('<testsuites><testsuite><testcase name="one"/><testcase name="two"><skipped/></testcase></testsuite></testsuites>', encoding="utf-8")
            return subprocess.CompletedProcess(argv, 0, "", "")
        with patch.object(verification, "run", side_effect=fake_run):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "INCOMPLETE")
        self.assertEqual(actual["testCounts"]["skipped"], 1)

    def test_unittest_partial_skip_is_not_full_suite_pass(self):
        item = {"kind": "python-unittest", "name": "partial", "argv": [sys.executable],
                "selectedTests": [], "canRun": True}
        with patch.object(verification, "run",
                          return_value=subprocess.CompletedProcess([], 0, "", "Ran 3 tests\\nOK (skipped=1)\\n")):
            actual = verification.execute(self.root, item, False)
        self.assertEqual(actual["status"], "INCOMPLETE")

    def test_journey_dry_run_reports_missing_runner(self):
        item = {"kind": "journey", "name": "missing", "argv": ["missing-lanista-runner"]}
        actual = verification.execute(self.root, item, True)
        self.assertFalse(actual["canRun"])
        self.assertEqual(actual["status"], "BLOCKED")
        self.assertFalse((self.root / "artifacts").exists())

    def test_runtime_snapshot_freezes_journey_scenario_bytes(self):
        receipt, _, item = self.make_receipt("runtime")
        scenario = self.root / "tests" / "scenario.json"
        scenario.write_text('{"assert":"real"}', encoding="utf-8")
        receipt["verification"]["selectedJourneys"] = [{"selector": "scenario", "path": "tests/scenario.json"}]
        self.prove(receipt, item)
        self.assertIn("tests/scenario.json", [x["path"] for x in receipt["verificationSnapshot"]["checkSource"]])
        scenario.write_text('{"assert":"removed"}', encoding="utf-8")
        self.assertIn("RUN_SOURCE_CHANGED", self.codes(receipt))


class BuildReadinessTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = (Path(temp.name) / "source").resolve()
        for name in ("native", "qml", "tests"):
            (self.root / name).mkdir(parents=True)
        self.build = self.root / "out"
        self.cache = write_cache(self.root, self.build)
        self.target = self.build / "fixture_runner.exe"
        self.registry = self.build / "CTestTestfile.cmake"
        self.registry.write_text(f'add_test("fixture.case" "{self.target.as_posix()}")\n', encoding="utf-8")
        (self.root / "tests" / "CMakeLists.txt").write_text(
            "add_test(NAME fixture.case COMMAND fixture_runner)\n"
            "add_test(NAME fixture.other COMMAND other_runner)\n", encoding="utf-8")
        (self.build / "CMakeFiles").mkdir()
        (self.build / "CMakeFiles/TargetDirectories.txt").write_text(
            f"{self.build.as_posix()}/tests/CMakeFiles/fixture_runner.dir\n"
            f"{self.build.as_posix()}/CMakeFiles/test.dir\n", encoding="utf-8")
        env = patch.dict(os.environ, {"COLOSSEUM_BUILD_DIR": str(self.build),
                                      "CTEST_COMMAND": sys.executable, "COLOSSEUM_BUILD_CONFIG": "",
                                      "COLOSSEUM_HARNESS_READ_ONLY": ""})
        env.start()
        self.addCleanup(env.stop)

    def dispatch(self, *args):
        parsed = cli.build_parser().parse_args([*args, "--root", str(self.root)])
        return cli.dispatch(parsed)

    def test_archive_retains_registered_but_missing_binary_as_blocked(self):
        planned = self.dispatch("test", "fixture.case", "--dry-run")
        self.assertEqual(planned["repo"]["kind"], "source-archive")
        self.assertFalse(planned["ok"])
        data = planned["data"]
        self.assertTrue(data["registration"]["generatedBuildRegistry"])
        self.assertFalse(data["registration"]["executableAvailable"])
        self.assertTrue(data["runnerAvailable"])
        self.assertEqual(data["error"]["code"], "TEST_EXECUTABLE_MISSING")
        self.assertFalse(data["executed"])
        self.assertFalse((self.root / "artifacts").exists())
        self.target.touch()
        self.assertTrue(self.dispatch("test", "fixture.case")["ok"])

    def test_foreign_override_is_rejected_and_explicit_local_build_has_priority(self):
        foreign = self.root.parent / "foreign"
        output = foreign / "build"
        write_cache(foreign, output)
        os.environ["COLOSSEUM_BUILD_DIR"] = str(output)
        blocked = self.dispatch("test", "fixture.case")["data"]
        self.assertEqual(blocked["error"]["code"], "BUILD_DIRECTORY_FOREIGN")
        doctor = self.dispatch("doctor")["data"]
        self.assertIn("BUILD_DIRECTORY_FOREIGN", {row["code"] for row in doctor["blockers"]})
        with self.assertRaisesRegex(runtime.RuntimeUnavailable, "BUILD_DIRECTORY_FOREIGN"):
            runtime.executable(self.root)
        local = self.dispatch("test", "fixture.case", "--build-dir", str(self.build))["data"]
        self.assertEqual(local["registration"]["buildDirectory"], str(self.build))

    def test_copied_cache_and_unproven_tree_are_refused(self):
        copy = self.root / "copy"
        copy.mkdir()
        copied_cache = copy / self.cache.name
        copied_cache.write_bytes(self.cache.read_bytes())
        for expected in ("BUILD_DIRECTORY_RELOCATED", "BUILD_DIRECTORY_UNPROVEN", "BUILD_DIRECTORY_UNCONFIGURED"):
            with self.subTest(expected=expected):
                with self.assertRaises(HarnessError) as failure:
                    verification.select_build(self.root, copy)
                self.assertEqual(failure.exception.code, expected)
                if expected == "BUILD_DIRECTORY_RELOCATED":
                    copied_cache.write_text("CMAKE_CACHEFILE_DIR:INTERNAL=relative\n", encoding="utf-8")
                elif expected == "BUILD_DIRECTORY_UNPROVEN":
                    copied_cache.unlink()

    def test_foreign_generated_registry_is_refused_even_with_local_cache(self):
        self.registry.write_text(
            f"# Source directory: {self.root.as_posix()}/native\n"
            f"# Build directory: {self.root.parent.as_posix()}/elsewhere\n"
            f'add_test("fixture.case" "{self.target.as_posix()}")\n', encoding="utf-8")
        blocked = self.dispatch("test", "fixture.case")["data"]
        self.assertEqual(blocked["error"]["code"], "TEST_REGISTRY_FOREIGN")
        with patch.object(verification.subprocess, "run") as run:
            with self.assertRaisesRegex(HarnessError, "different build"):
                self.dispatch("prepare", "--target", "fixture_runner", "--run")
        run.assert_not_called()

    def test_foreign_generated_executable_is_refused_even_with_local_cache(self):
        other = self.root.parent / "elsewhere"
        write_cache(self.root, other)
        target = other / self.target.name
        target.touch()
        self.registry.write_text(f'add_test("fixture.case" "{target.as_posix()}")\n', encoding="utf-8")
        res = self.dispatch("test", "fixture.case")["data"]
        self.assertTrue(res["registration"]["generatedBuildRegistry"])
        self.assertFalse(res["canRun"])
        self.assertEqual(res["error"]["code"], "TEST_EXECUTABLE_FOREIGN")

    def test_compiled_configuration_is_selected_explicitly(self):
        write_cache(self.root, self.build, configurations=("Debug", "Release"))
        debug_target = self.build / "Debug" / self.target.name
        release_target = self.build / "Release" / self.target.name
        debug_target.parent.mkdir()
        debug_target.touch()
        self.registry.write_text(
            'if(CTEST_CONFIGURATION_TYPE MATCHES "^([Dd][Ee][Bb][Uu][Gg])$")\n'
            f'  add_test("fixture.case" "{debug_target.as_posix()}")\n'
            'elseif(CTEST_CONFIGURATION_TYPE MATCHES "^([Rr][Ee][Ll][Ee][Aa][Ss][Ee])$")\n'
            f'  add_test("fixture.case" "{release_target.as_posix()}")\n'
            'else()\n  add_test("fixture.case" NOT_AVAILABLE)\nendif()\n', encoding="utf-8")
        self.assertEqual(self.dispatch("test", "fixture.case")["data"]["error"]["code"],
                         "BUILD_CONFIGURATION_REQUIRED")
        os.environ["COLOSSEUM_BUILD_CONFIG"] = "unlisted"
        self.assertEqual(self.dispatch("test", "fixture.case")["data"]["error"]["code"],
                         "BUILD_CONFIGURATION_INVALID")
        os.environ["COLOSSEUM_BUILD_CONFIG"] = "debug"
        result = self.dispatch("test", "fixture.case")
        self.assertTrue(result["ok"])
        self.assertEqual(result["data"]["registration"]["executable"], str(debug_target))
        self.assertEqual(result["data"]["argv"][-2:], ["-C", "Debug"])
        os.environ["COLOSSEUM_BUILD_CONFIG"] = "Release"
        self.assertEqual(self.dispatch("test", "fixture.case")["data"]["error"]["code"],
                         "TEST_EXECUTABLE_MISSING")

    def test_frozen_plan_refuses_cache_changed_after_resolution(self):
        self.target.touch()
        item = verification.resolve_test(self.root, "fixture.case")
        self.cache.write_text(self.cache.read_text(encoding="utf-8").replace(
            self.root.as_posix() + "/native", self.root.parent.as_posix() + "/other/native"), encoding="utf-8")
        with patch.object(verification, "run") as invoked:
            outcome = verification.execute(self.root, item, False)
        invoked.assert_not_called()
        self.assertEqual(outcome["error"]["code"], "BUILD_DIRECTORY_FOREIGN")
        self.assertFalse(outcome["executed"])
        self.assertFalse((self.root / "artifacts").exists())

    def test_mixed_plan_keeps_static_check_and_shares_discovery(self):
        script = self.root / "tests/test_preview.py"
        script.write_text("raise AssertionError('dry run must not execute')\n", encoding="utf-8")
        map_path = self.root / "map.json"
        map_path.write_text("{}", encoding="utf-8")
        domain = {"id": "fixture", "ctests": [{"name": "fixture.case"}, {"name": "fixture.other"}],
                  "checks": ["tests/test_preview.py"]}
        with patch.object(verification, "load_map", return_value=(map_path, {})), \
             patch.object(verification, "map_freshness", return_value={"state": "FRESH"}) as freshness, \
             patch.object(verification, "inspect_map", return_value={"domain": domain}), \
             patch.object(verification, "discover_scripts", wraps=verification.discover_scripts) as scripts, \
             patch.object(verification, "discover_ctest_names", wraps=verification.discover_ctest_names) as tests, \
             patch.object(verification, "select_build", wraps=verification.select_build) as build:
            result = self.dispatch("verify", "--path", "qml/Main.qml", "--map", str(map_path))
        self.assertFalse(result["ok"])
        self.assertEqual([row["status"] for row in result["data"]["checks"]], ["BLOCKED", "BLOCKED", "PLANNED"])
        self.assertEqual({row["code"] for row in result["data"]["blockers"]},
                         {"TEST_EXECUTABLE_MISSING", "TEST_NOT_REGISTERED_IN_BUILD"})
        for mock in (freshness, scripts, tests, build):
            mock.assert_called_once()
        self.assertFalse((self.root / "artifacts").exists())

    def test_prepare_only_runs_explicit_configured_target(self):
        plan = self.dispatch("prepare", "--test", "fixture.case")["data"]
        self.assertEqual(plan["targets"], ["fixture_runner"])
        self.assertFalse(plan["executed"] or plan["prepared"])
        self.assertFalse((self.root / "artifacts").exists())

        def build(argv, **kw):
            self.assertEqual(argv, plan["command"])
            self.target.touch()
            kw["stdout"].write(b"fixture build completed\n")
            return subprocess.CompletedProcess(argv, 0)

        with patch.object(verification.subprocess, "run", side_effect=build) as run:
            prepared = self.dispatch("prepare", "--test", "fixture.case", "--run")["data"]
        run.assert_called_once()
        self.assertTrue(prepared["executed"] and prepared["prepared"])
        self.assertFalse(prepared["verificationPerformed"])
        self.assertTrue(Path(prepared["log"]).is_file())
        self.assertTrue(self.dispatch("test", "fixture.case")["ok"])
        with self.assertRaises(HarnessError):
            self.dispatch("prepare", "--target", "test")

    def scoped_preparation(self):
        domain = {"id": "fixture", "ctests": [{"name": "fixture.case"}],
                  "checks": ["tests/test_preview.py"]}
        (self.root / "tests/test_preview.py").write_text("raise AssertionError('prepare must not execute tests')\n", encoding="utf-8")
        patches = (
            patch.object(verification, "load_map", return_value=(self.root / "map.json", {})),
            patch.object(verification, "map_freshness", return_value={"state": "FRESH"}),
            patch.object(verification, "inspect_map", return_value={"domain": domain}),
        )
        for setup in patches:
            setup.start()
            self.addCleanup(setup.stop)
        return ("prepare", "--path", "qml/Main.qml", "--path", "native/owner.cpp")

    def test_prepare_paths_preserve_scope_and_dedupe_targets(self):
        data = self.dispatch(*self.scoped_preparation())["data"]
        self.assertEqual(data["paths"], ["qml/Main.qml", "native/owner.cpp"])
        self.assertEqual(data["tests"], ["fixture.case"])
        self.assertEqual(data["targets"], ["fixture_runner"])
        self.assertEqual(data["targetResolution"], "resolved")
        self.assertFalse((self.root / "artifacts").exists())

    @unittest.skipUnless(os.name == "nt", "Windows cold setup fixture")
    def test_cold_prepare_resolves_native_paths_after_explicit_test_enabled_configuration(self):
        (self.root / "dev.bat").touch()
        cold = self.root / "native/build-msvc"
        args = (*self.scoped_preparation(), "--build-dir", str(cold))
        with patch.object(verification.subprocess, "run") as run:
            plan = self.dispatch(*args)["data"]
        run.assert_not_called()
        self.assertTrue(plan["configureRequired"] and plan["buildTestingRequested"])
        self.assertEqual(plan["targetResolution"], "after-configure")
        self.assertEqual(plan["command"][-1], "--configure-only")
        self.assertEqual(plan["tests"], ["fixture.case"])
        self.assertFalse(cold.exists() or (self.root / "artifacts").exists())

        commands = []
        target = cold / self.target.name

        def invoke(argv, **kwargs):
            commands.append(argv)
            # Claude Code sets NoDefaultCurrentDirectoryInExePath, so a bare name is not found.
            self.assertEqual(argv[3], ".\\dev.bat")
            if argv[-1] == "--configure-only":
                self.assertEqual(kwargs["env"]["COLOSSEUM_DEV_BUILD_DIR"], str(cold))
                cache = write_cache(self.root, cold)
                with cache.open("a", encoding="utf-8") as stream:
                    stream.write("CMAKE_GENERATOR:INTERNAL=Ninja\nCMAKE_CXX_COMPILER:FILEPATH=C:/fixture/cl.exe\n")
                (cold / "CMakeFiles").mkdir()
                (cold / "CMakeFiles/TargetDirectories.txt").write_text(
                    f"{cold.as_posix()}/CMakeFiles/fixture_runner.dir\n", encoding="utf-8")
                (cold / "CTestTestfile.cmake").write_text(
                    f'add_test(fixture.case "{target.as_posix()}")\n', encoding="utf-8")
            else:
                self.assertEqual(argv[-1], "--harness-build-targets")
                self.assertEqual(kwargs["env"]["COLOSSEUM_DEV_HARNESS_TARGETS"], "fixture_runner")
                target.touch()
            return subprocess.CompletedProcess(argv, 0)

        with patch.object(verification.subprocess, "run", side_effect=invoke):
            output = self.dispatch(*args, "--run")
        self.assertEqual(len(commands), 2)
        self.assertTrue(output["ok"], output)
        data = output["data"]
        self.assertTrue(data["configured"] and data["prepared"])
        self.assertEqual(data["targets"], ["fixture_runner"])
        self.assertTrue(Path(data["configureLog"]).is_file() and Path(data["log"]).is_file())
        self.assertFalse(data["verificationPerformed"])

    @unittest.skipUnless(os.name == "nt", "Windows cold setup fixture")
    def test_prepare_does_not_modify_an_unproven_or_ambiguous_tree(self):
        (self.root / "dev.bat").touch()
        dirty = self.root / "native/unknown"
        dirty.mkdir()
        marker = dirty / "keep.txt"
        marker.write_text("owner unknown", encoding="utf-8")
        with patch.object(verification.subprocess, "run") as run:
            with self.assertRaisesRegex(HarnessError, "requires an empty or new directory"):
                self.dispatch("prepare", "--target", "colosseum", "--build-dir", str(dirty), "--run")
        run.assert_not_called()
        self.assertEqual(marker.read_text(encoding="utf-8"), "owner unknown")

        os.environ.pop("COLOSSEUM_BUILD_DIR")
        write_cache(self.root, self.root / "native/build")
        write_cache(self.root, self.root / "build")
        with patch.object(verification.subprocess, "run") as run:
            with self.assertRaisesRegex(HarnessError, "Multiple CMake trees"):
                self.dispatch("prepare", "--target", "colosseum", "--run")
        run.assert_not_called()

    def test_prepare_fails_if_build_reports_success_without_the_requested_output(self):
        with patch.object(verification.subprocess, "run", return_value=subprocess.CompletedProcess([], 0)):
            result = self.dispatch("prepare", "--test", "fixture.case", "--run")
        self.assertFalse(result["ok"])
        self.assertTrue(result["data"]["executed"])
        self.assertEqual(result["data"]["error"]["code"], "PREPARE_OUTPUT_MISSING")


if __name__ == "__main__":
    unittest.main()
