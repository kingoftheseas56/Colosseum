"""Proof reporting tests use isolated receipts, real scripts and synthetic CTest logs."""
from __future__ import annotations

import asyncio
import copy
import importlib.util
import io
from contextlib import redirect_stdout
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness import evidence, receipts, verification
from harness.proof_report import build_proof_report
from build_fixture import write_cache
from test_check_evidence import VINYL_SOURCE, VINYL_CASE, VINYL_PATH, VINYL_SELECTOR


class ProofReportTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="harness-proof-report-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        for name in ("native", "qml", "tests", "src"):
            (self.root / name).mkdir()
        self.owner = self.root / "src/owner.py"
        self.owner.write_text("VALUE = 1\n", encoding="utf-8")
        self.check = self.root / "tests/test_alpha.py"
        self.check.write_text("print('actual check executed')\n", encoding="utf-8")
        self.map_path = self.root / "map.json"
        self.map_path.write_text("{}\n", encoding="utf-8")
        env = mock.patch.dict(os.environ, {"PYTHONDONTWRITEBYTECODE": "1"}, clear=False)
        env.start()
        self.addCleanup(env.stop)
        for key in ("COLOSSEUM_BUILD_DIR", "COLOSSEUM_BUILD_CONFIG", "CTEST_COMMAND",
                    "COLOSSEUM_MAP", "COLOSSEUM_BRIDGE_PYTHON"):
            os.environ.pop(key, None)
        self.repo = {"root": str(self.root), "head": "a" * 40, "branch": "fixture", "dirty": []}

    def make(self, task="Verify tests/test_alpha.py", selector="tests/test_alpha.py",
             scope=None):
        item = verification.resolve_test(self.root, selector)
        item["selector"] = selector
        frozen = [{key: item[key] for key in ("selector", "kind", "name", "path", "selectedTests")}]
        with mock.patch.object(receipts, "repo_snapshot", return_value=self.repo):
            receipt, path = receipts.create_run_receipt(
                self.root, task, scope or ["src/owner.py"], str(self.map_path),
                frozen, [], evidence_level="static")
        return receipt, path, item

    def execute(self, receipt, item, dry_run=False):
        snapshot = receipts.prepare_run_verification(self.root, receipt, [item])
        item.update(runId=receipt["runId"], snapshotId=snapshot["snapshotId"],
                    scopePaths=receipt["paths"])
        actual = verification.execute(self.root, item, dry_run)
        receipt["result"] = {"verification": {
            "ok": actual["status"] == "PASSED", "snapshotId": snapshot["snapshotId"],
            "selectedChecks": copy.deepcopy(receipt["verification"]["selectedChecks"]),
            "checks": [evidence._persisted_execution_result(actual)],
        }}
        return actual

    def row(self, receipt):
        return build_proof_report(self.root, receipt)["checks"][0]

    def test_candidate_and_supplied_pass_flags_never_promote(self):
        receipt, _, item = self.make()
        self.assertEqual(self.row(receipt)["status"], "NOT RUN")
        receipt["verification"]["selectedChecks"][0].update(
            status="PASSED", executed=True, dryRun=False)
        self.assertEqual(self.row(receipt)["status"], "NOT RUN")
        self.execute(receipt, item, dry_run=True)
        recorded = receipt["result"]["verification"]["checks"][0]
        recorded.update(status="PASSED", executed=True, dryRun=False,
                        sourceStable=True, exitCode=0)
        self.assertNotIn(self.row(receipt)["status"], {"PROVEN", "PARTIAL"})

    def test_real_current_check_proven_and_receipt_unchanged(self):
        receipt, _, item = self.make()
        actual = self.execute(receipt, item)
        self.assertEqual(actual["status"], "PASSED")
        before = copy.deepcopy(receipt)
        report = build_proof_report(self.root, receipt)
        self.assertEqual(report["checks"][0]["status"], "PROVEN")
        self.assertIn("ran and passed", report["summary"])
        self.assertEqual(receipt, before)
        self.assertEqual(evidence.run_completion_blockers(receipt), [])

    def test_pass_is_partial_for_uncovered_behavior(self):
        receipt, _, item = self.make("Verify actual audible playback")
        self.execute(receipt, item)
        row = self.row(receipt)
        self.assertEqual(row["status"], "PARTIAL")
        self.assertTrue(row["proven"])
        self.assertTrue(row["notProven"])
        self.assertEqual(evidence.run_completion_blockers(receipt), [])

    def test_dry_run_is_not_run(self):
        receipt, _, item = self.make()
        actual = self.execute(receipt, item, dry_run=True)
        self.assertEqual(actual["status"], "PLANNED")
        self.assertEqual(self.row(receipt)["status"], "NOT RUN")

    def test_genuine_older_snapshot_is_stale(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        first = copy.deepcopy(receipt["result"]["verification"]["checks"][0])
        self.execute(receipt, item)
        receipt["result"]["verification"]["checks"][0] = first
        self.assertEqual(self.row(receipt)["status"], "STALE")

    def test_relabelled_old_snapshot_is_stale_even_with_new_ids(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        first = copy.deepcopy(receipt["result"]["verification"]["checks"][0])
        self.execute(receipt, item)
        first["snapshotId"] = receipt["verificationSnapshot"]["snapshotId"]
        receipt["result"]["verification"]["checks"][0] = first
        self.assertEqual(self.row(receipt)["status"], "STALE")

    def test_changed_source_or_log_is_stale(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        self.owner.write_text("VALUE = 2\n", encoding="utf-8")
        self.assertEqual(self.row(receipt)["status"], "STALE")
        self.owner.write_text("VALUE = 1\n", encoding="utf-8")
        self.assertEqual(self.row(receipt)["status"], "PROVEN")
        log = receipt["result"]["verification"]["checks"][0]["evidenceFiles"][0]["path"]
        Path(log).write_text("changed\n", encoding="utf-8")
        self.assertEqual(self.row(receipt)["status"], "STALE")

    def test_foreign_checkout_or_check_is_stale(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        other = self.root / "another-checkout"
        other.mkdir()
        self.assertEqual(build_proof_report(other, receipt)["checks"][0]["status"], "STALE")
        actual = receipt["result"]["verification"]["checks"][0]
        actual["selector"] = "unrelated"
        self.assertEqual(self.row(receipt)["status"], "STALE")

    def test_relabelled_unrelated_runner_is_stale(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        actual = receipt["result"]["verification"]["checks"][0]
        actual["argv"] = actual["executionArgv"] = [sys.executable, "-c", "pass"]
        self.assertEqual(self.row(receipt)["status"], "STALE")

    def test_bound_failed_execution(self):
        self.check.write_text("raise SystemExit(3)\n", encoding="utf-8")
        receipt, _, item = self.make()
        actual = self.execute(receipt, item)
        self.assertEqual(actual["exitCode"], 3)
        self.assertEqual(self.row(receipt)["status"], "FAILED")

    def test_gate_remains_false_for_runtime_without_build(self):
        receipt, _, item = self.make()
        self.execute(receipt, item)
        receipt["evidenceLevel"] = "runtime"
        before = evidence.run_completion_blockers(receipt)
        self.assertIn("RUN_BUILD_UNBOUND", {blocker["code"] for blocker in before})
        self.assertEqual(self.row(receipt)["status"], "PROVEN")
        self.assertEqual(evidence.run_completion_blockers(receipt), before)

    def vinyl_fixture(self, *, bind_source=True, skipped=False, log_case=True):
        build = self.root / "configured-build"
        write_cache(self.root, build)
        (build / "fixture_runner").touch()
        os.environ["COLOSSEUM_BUILD_DIR"] = str(build)
        source = self.root / VINYL_PATH
        source.parent.mkdir()
        source.write_text(VINYL_SOURCE, encoding="utf-8")
        (self.root / "tests/CMakeLists.txt").write_text(
            f"add_test(NAME {VINYL_SELECTOR} COMMAND fixture_runner)\n", encoding="utf-8")
        (build / "CTestTestfile.cmake").write_text(
            f'add_test({VINYL_SELECTOR} "fixture_runner" "-input" "{source.as_posix()}")\n',
            encoding="utf-8")
        patch = mock.patch.object(verification, "find_ctest_runner", return_value=sys.executable)
        patch.start()
        self.addCleanup(patch.stop)
        receipt, _, item = self.make("Check Vinyl artist popular-song row request and audible playback",
                                     VINYL_SELECTOR,
                                     ["src/owner.py", VINYL_PATH] if bind_source else ["src/owner.py"])
        def fake_run(argv, root, timeout):
            # Synthetic producer fixture; no Qt process or product test is run.
            junit = Path(argv[argv.index("--output-junit") + 1])
            suite = ET.Element("testsuite")
            case = ET.SubElement(suite, "testcase", name=VINYL_SELECTOR)
            if skipped:
                ET.SubElement(case, "skipped")
            if log_case:
                ET.SubElement(case, "system-out").text = f"PASS   : VinylLiveArtist::{VINYL_CASE}()\n"
            ET.ElementTree(suite).write(junit, encoding="utf-8")
            return subprocess.CompletedProcess(argv, 0, "", "")
        with mock.patch.object(verification, "run", side_effect=fake_run):
            actual = self.execute(receipt, item)
        return receipt, actual

    def test_skipped_ctest_even_with_zero_exit(self):
        receipt, actual = self.vinyl_fixture(skipped=True)
        self.assertEqual(actual["exitCode"], 0)
        self.assertEqual(actual["status"], "INCOMPLETE")
        self.assertEqual(self.row(receipt)["status"], "NOT RUN")
        recorded = receipt["result"]["verification"]["checks"][0]
        recorded["status"] = "PASSED"
        recorded.pop("testCounts", None)
        self.assertEqual(self.row(receipt)["status"], "NOT RUN")

    def test_vinyl_partial_with_bound_fixture_case(self):
        receipt, actual = self.vinyl_fixture()
        self.assertEqual(actual["status"], "PASSED")
        row = self.row(receipt)
        self.assertEqual(row["status"], "PARTIAL")
        self.assertTrue(any("expected video ID" in claim for claim in row["proven"]))
        self.assertTrue(any("audible playback" in claim for claim in row["notProven"]))

    def test_vinyl_source_only_cannot_prove_case(self):
        receipt, _ = self.vinyl_fixture(bind_source=False)
        row = self.row(receipt)
        self.assertEqual(row["status"], "PARTIAL")
        self.assertFalse(any("expected video ID" in claim for claim in row["proven"]))
        self.assertTrue(any("quoted QML assertions" in claim for claim in row["notProven"]))

    def test_vinyl_without_case_log_cannot_prove_case(self):
        receipt, _ = self.vinyl_fixture(log_case=False)
        self.assertEqual(self.row(receipt)["status"], "PARTIAL")
        self.assertFalse(any("expected video ID" in claim for claim in self.row(receipt)["proven"]))

    def test_cli_default_data_unchanged(self):
        import colosseum_cli
        receipt, path, item = self.make()
        self.execute(receipt, item)
        receipts._write_run_receipt(path, receipt)
        parser = colosseum_cli.build_parser()
        with mock.patch.object(colosseum_cli, "resolve_root", return_value=self.root), \
                mock.patch("harness.repo.repo_snapshot", return_value=self.repo):
            ns = parser.parse_args(["completion", "--run-id", receipt["runId"], "--json"])
            baseline = colosseum_cli.dispatch(ns)
            self.assertTrue(baseline["ok"])
            self.assertEqual(set(baseline["data"]),
                             {"runId", "completionReady", "completionBlockers", "completionLevel"})
            with redirect_stdout(io.StringIO()) as output:
                colosseum_cli.emit(baseline, False)
            self.assertNotIn("Proven:", output.getvalue())
            self.assertIn("--proof", parser._subparsers._group_actions[0].choices["completion"].format_help())
            proof = colosseum_cli.dispatch(parser.parse_args(
                ["completion", "--run-id", receipt["runId"], "--proof", "--json"]))
            self.assertEqual(proof["data"]["proofReport"]["checks"][0]["status"], "PROVEN")
            self.assertEqual({k: v for k, v in proof["data"].items() if k != "proofReport"},
                             baseline["data"])
            with redirect_stdout(io.StringIO()) as output:
                colosseum_cli.emit(proof, False)
            self.assertIn("Proven:", output.getvalue())
            receipt["evidenceLevel"] = "runtime"
            receipts._write_run_receipt(path, receipt)
            blocked = colosseum_cli.dispatch(parser.parse_args(
                ["completion", "--run-id", receipt["runId"], "--proof", "--json"]))
            self.assertFalse(blocked["ok"])
            self.assertFalse(blocked["data"]["completionReady"])
            self.assertTrue(blocked["data"]["completionBlockers"])
            self.assertEqual(blocked["data"]["proofReport"]["checks"][0]["status"], "PROVEN")
        self.assertEqual(receipts.load_run_receipt(path), receipt)


    def public_cli_prefix(self):
        return (sys.executable, "-B", str(Path(__file__).resolve().parents[3] / "harness.py"),
                "--root", str(self.root))

    def test_public_cli_completion_fixture(self):
        from harness.repo import repo_snapshot
        receipt, path, item = self.make()
        self.assertEqual(self.execute(receipt, item)["status"], "PASSED")
        for level in ("static", "runtime"):
            with self.subTest(level=level):
                receipt["evidenceLevel"] = level
                receipts._write_run_receipt(path, receipt)
                before = path.read_bytes()
                blockers = evidence.run_completion_blockers(receipt)
                ready = not blockers
                self.assertEqual(ready, level == "static")
                args = (*self.public_cli_prefix(), "completion", "--run-id", receipt["runId"])
                def invoke(*flags):
                    result = subprocess.run((*args, *flags), capture_output=True, timeout=30)
                    self.assertEqual(result.returncode, 0 if ready else 2, result.stderr)
                    return result
                default = invoke("--json")
                expected = {"ok": ready, "command": "completion", "repo": repo_snapshot(self.root),
                            "data": {"runId": receipt["runId"], "completionReady": ready,
                                     "completionBlockers": blockers,
                                     "completionLevel": level if ready else None},
                            "evidence": [], "warnings": []}
                self.assertEqual(default.stdout, (json.dumps(expected, indent=2, ensure_ascii=True)
                                                  + "\n").replace("\n", os.linesep).encode())
                self.assertEqual(default.stderr, b"")
                plain = invoke()
                if ready:
                    self.assertEqual(plain.stdout, ("completion: OK\ncompletionReady: True\nlevel: static\n"
                                                   ).replace("\n", os.linesep).encode())
                    self.assertEqual(plain.stderr, b"")
                else:
                    self.assertEqual(plain.stdout, b"")
                    self.assertEqual(plain.stderr, ("completion: ERROR: \n"
                                                   ).replace("\n", os.linesep).encode())
                proof = json.loads(invoke("--proof", "--json").stdout)
                report = proof["data"].pop("proofReport")
                self.assertEqual(proof, expected)
                self.assertEqual(report["runId"], receipt["runId"])
                self.assertEqual(report["checks"][0]["status"], "PROVEN")
                proof_text = invoke("--proof")
                displayed = proof_text.stdout if ready else proof_text.stderr
                self.assertIn(b"PROVEN: tests/test_alpha.py", displayed)
                self.assertIn(b"Proven:", displayed)
                if not ready:
                    self.assertIn(b"completionReady: False", displayed)
                    self.assertIn(b"blocker: RUN_BUILD_UNBOUND", displayed)
                self.assertEqual(path.read_bytes(), before)

    @unittest.skipUnless(importlib.util.find_spec("mcp"), "MCP SDK not installed in this interpreter")
    def test_public_mcp_stdio_completion_fixture(self):
        from mcp import Client, StdioServerParameters
        receipt, path, item = self.make()
        self.assertEqual(self.execute(receipt, item)["status"], "PASSED")
        bridge = Path(__file__).resolve().parents[1] / "agent_bridge"
        params = StdioServerParameters(
            command=sys.executable, args=["-B", "-m", "colosseum_agent_bridge"],
            env={"PYTHONPATH": str(bridge / "src"), "PYTHONDONTWRITEBYTECODE": "1",
                 "COLOSSEUM_HARNESS_COMMAND_JSON": json.dumps(self.public_cli_prefix()),
                 "COLOSSEUM_HARNESS_TIMEOUT_SECONDS": "30"},
            cwd=str(bridge),
        )
        async def exercise():
            async with Client(params) as client:
                tools = {tool.name: tool for tool in (await client.list_tools()).tools}
                self.assertEqual(len(tools), 9)
                self.assertTrue(tools["colosseum_completion"].annotations.read_only_hint)
                for level in ("static", "runtime"):
                    receipt["evidenceLevel"] = level
                    receipts._write_run_receipt(path, receipt)
                    before = path.read_bytes()
                    cli = subprocess.run((*self.public_cli_prefix(), "completion", "--run-id",
                                          receipt["runId"], "--proof", "--json"),
                                         capture_output=True, timeout=30)
                    self.assertEqual(cli.returncode, 0 if level == "static" else 2)
                    expected = json.loads(cli.stdout)
                    self.assertNotIn("_bridge", expected)
                    expected["_bridge"] = {
                        "server": "colosseum-agent-bridge", "transport": "stdio",
                        "readOnly": False, "executionAllowed": True,
                    }
                    default = await client.call_tool("colosseum_completion", {"run_id": receipt["runId"]})
                    result = await client.call_tool("colosseum_completion",
                                                    {"run_id": receipt["runId"], "proof": True})
                    self.assertFalse(default.is_error)
                    self.assertFalse(result.is_error)
                    self.assertEqual(result.structured_content, expected)
                    self.assertEqual(expected["ok"], level == "static")
                    self.assertEqual(expected["data"]["proofReport"]["checks"][0]["status"], "PROVEN")
                    expected["data"].pop("proofReport")
                    self.assertEqual(default.structured_content, expected)
                    self.assertEqual(path.read_bytes(), before)
                missing = await client.call_tool("colosseum_completion",
                                                 {"run_id": "run_" + "0" * 32, "proof": True})
                self.assertTrue(missing.is_error)
        asyncio.run(exercise())


if __name__ == "__main__":
    unittest.main()
