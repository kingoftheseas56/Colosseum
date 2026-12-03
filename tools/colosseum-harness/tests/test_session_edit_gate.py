"""Behavior tests use source archives, never Git mutations or a running application."""
from __future__ import annotations
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import colosseum_cli as cli
from harness.consultations import edit_check, record_consultation, _receipt_path
from harness.repo import archive_snapshot, normalize_repo_paths

class ConsultationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in ("native", "qml", "tests"):
            (self.root / name).mkdir()
        (self.root / "qml/Demo.qml").write_text("Item {}\n", encoding="utf-8")
        (self.root / "qml/Other.qml").write_text("Item {}\n", encoding="utf-8")
        (self.root / "tests/check_demo.py").write_text("print('checked')\n", encoding="utf-8")
        self.map_path = self.root / "map.json"
        self.doc = {
            "map_id": "consultation-fixture",
            "repo_basis": {"head": "a"*40, "branch": "master", "semantic_worktree": {
                "algorithm": "sha256-git-semantic-v2", "watch_scopes": ["qml"],
                "fingerprint": cli.semantic_worktree_fingerprint(self.root, ["qml"])}},
            "domains": [{"id": "demo", "display_name": "Demo", "aliases": ["demo"],
                         "source_roots": ["qml"], "entry_points": ["qml/Demo.qml"],
                         "owners": [{"path": "qml/Demo.qml"}],
                         "checks": ["tests/check_demo.py"], "ctests": [],
                         "lanista_scenarios": [], "context": []}],
        }
        self.map_path.write_text(json.dumps(self.doc), encoding="utf-8")

    def context(self, session="test:one", read_only=False):
        argv = ["--root", str(self.root), "--map", str(self.map_path),
                "context-for-task", "Fix demo", "--path", "qml/Demo.qml", "--session", session]
        if read_only:
            argv.append("--read-only")
        return cli.dispatch(cli.build_parser().parse_args(argv))

    def guard(self, session="test:one", files=None):
        return edit_check(self.root, str(self.map_path), session, files or ["qml/Demo.qml"])

    def test_fresh_unconsulted_session_is_denied(self):
        outcome = self.guard()
        self.assertFalse(outcome["allowed"])
        self.assertFalse(outcome["failOpen"])
        self.assertEqual(outcome["status"], "CONSULTATION_REQUIRED")

    def test_consultation_allows_only_scoped_file(self):
        self.context()
        self.assertTrue(self.guard()["allowed"])
        outside = self.guard(files=["qml/Other.qml"])
        self.assertFalse(outside["allowed"])
        self.assertEqual(outside["status"], "SCOPE_NOT_CONSULTED")

    def test_read_only_context_cannot_unlock_edits(self):
        result = self.context(read_only=True)
        self.assertTrue(result["data"]["readOnly"])
        self.assertFalse(_receipt_path(self.root, "test:one").exists())
        self.assertFalse(self.guard()["allowed"])

    def test_read_only_record_run_is_rejected_without_writes(self):
        args = cli.build_parser().parse_args(["--root", str(self.root), "--map", str(self.map_path),
                 "context-for-task", "demo", "--read-only", "--record-run", "--path", "qml/Demo.qml"])
        with self.assertRaises(cli.HarnessError) as raised:
            cli.dispatch(args)
        self.assertEqual(raised.exception.code, "READ_ONLY_OPERATION")
        self.assertFalse((self.root / "artifacts").exists())

    def test_sessions_do_not_share_consultation(self):
        self.context("claude:one")
        self.assertTrue(self.guard("claude:one")["allowed"])
        self.assertFalse(self.guard("codex:one")["allowed"])

    def test_own_source_edit_does_not_cancel_scoped_consultation(self):
        self.context()
        (self.root / "qml/Demo.qml").write_text("Item { width: 10 }\n", encoding="utf-8")
        result = self.guard()
        self.assertTrue(result["allowed"])
        self.assertFalse(result["failOpen"])
        self.assertFalse(self.guard(files=["qml/Other.qml"])["allowed"])

    def test_stale_map_fails_open_with_explicit_reason(self):
        (self.root / "qml/Demo.qml").write_text("Item { width: 11 }\n", encoding="utf-8")
        outcome = self.guard()
        self.assertTrue(outcome["allowed"])
        self.assertTrue(outcome["failOpen"])
        self.assertEqual(outcome["status"], "HARNESS_DEGRADED")

    def test_missing_map_fails_open(self):
        self.map_path.unlink()
        outcome = self.guard()
        self.assertTrue(outcome["allowed"])
        self.assertTrue(outcome["failOpen"])

    def test_expired_consultation_cannot_be_reused(self):
        self.context()
        path = _receipt_path(self.root, "test:one")
        record = json.loads(path.read_text())
        record["expiresAt"] = time.time() - 1
        path.write_text(json.dumps(record))
        self.assertFalse(self.guard()["allowed"])

    def test_changed_map_digest_requires_new_consultation(self):
        self.context()
        self.map_path.write_text(json.dumps(self.doc, indent=2))
        self.assertFalse(self.guard()["allowed"])

    def test_different_head_requires_new_consultation(self):
        self.context()
        with patch("harness.consultations.repo_identity", return_value={"head":"b"*40}):
            self.assertFalse(self.guard()["allowed"])

    def test_branch_name_does_not_change_semantic_freshness(self):
        with patch("harness.intelligence.repo_identity",
                   return_value={"head":"a"*40, "branch":"feature/fork", "dirty":[]}):
            self.assertEqual(cli.map_freshness(self.root,self.doc)["state"],"FRESH")
        with patch("harness.intelligence.repo_identity",
                   return_value={"head":"a"*40, "branch":"(detached)", "dirty":[]}):
            self.assertEqual(cli.map_freshness(self.root,self.doc)["state"],"FRESH")

    def test_alias_recognizes_hyphenated_prose(self):
        self.assertTrue(cli._task_mentions_selector("Fix comic-reader resume", "comic reader"))
        self.assertTrue(cli._task_mentions_selector("Fix comic reader resume", "comic-reader"))
        self.assertFalse(cli._task_mentions_selector("Fix comic readers", "comic reader"))

    def test_unmapped_explicit_scope_records_a_gap_without_inventing_routing(self):
        args = cli.build_parser().parse_args(["--root", str(self.root), "--map", str(self.map_path),
               "context-for-task", "Add a new area", "--path", "docs/new.md", "--session", "test:new"])
        result = cli.dispatch(args)
        self.assertFalse(result["data"]["routingResolved"])
        self.assertFalse(result["data"]["authoritative"])
        self.assertEqual(result["data"]["domains"], [])
        self.assertTrue(self.guard("test:new", ["docs/new.md"])["allowed"])
        self.assertFalse(self.guard("test:new", ["qml/Demo.qml"])["allowed"])

    def test_archive_context_does_not_invoke_git(self):
        with patch("harness.repo.subprocess.run", side_effect=AssertionError("Git was invoked")):
            self.assertTrue(self.context(read_only=True)["ok"])

    def test_paths_reject_both_platform_traversals(self):
        for value in ("../outside", "qml/../../outside", "qml\\..\\..\\outside",
                      "C:\\outside", "C:outside", "/outside", "\\\\server\\share", "."):
            with self.subTest(value=value), self.assertRaises(cli.HarnessError):
                normalize_repo_paths([value])

    def test_guard_refuses_path_escape_even_when_map_broken(self):
        self.map_path.unlink()
        outcome = self.guard(files=["../outside"])
        self.assertFalse(outcome["allowed"])
        self.assertFalse(outcome["failOpen"])

    def test_scope_is_derived_from_map_when_path_not_provided(self):
        context = cli.context_for_task(self.root, str(self.map_path), "demo")
        record_consultation(self.root,context,"test:whole")
        self.assertTrue(self.guard("test:whole",["qml/Other.qml"])["allowed"])

    def test_archive_provenance_reports_changed_bytes(self):
        source = self.root/"qml/Demo.qml"
        manifest = {"schema":"colosseum.source-archive.v1","commit":"a"*40,
                    "files":{"qml/Demo.qml":hashlib.sha256(source.read_bytes()).hexdigest()}}
        (self.root/".colosseum-harness-source.json").write_text(json.dumps(manifest))
        self.assertNotIn(" M qml/Demo.qml", archive_snapshot(self.root)["dirty"])
        source.write_text("Item { width: 12 }\n")
        self.assertIn(" M qml/Demo.qml", archive_snapshot(self.root)["dirty"])

    def test_explicit_wrong_root_never_falls_back_to_another_checkout(self):
        with self.assertRaises(cli.HarnessError):
            cli.resolve_root(str(self.root/"missing"))

    def test_cli_context_from_unrelated_working_directory(self):
        runner=Path(cli.__file__).resolve().parent/"run.py"
        command=[sys.executable,"-B",str(runner),"--root",str(self.root),"--map",str(self.map_path),
                 "context-for-task","demo","--read-only","--json"]
        result=subprocess.run(command,cwd=str(Path(self.temp.name).parent),
                              capture_output=True,text=True,encoding="utf-8",timeout=30)
        self.assertEqual(result.returncode,0,result.stderr)
        payload=json.loads(result.stdout)
        self.assertEqual(payload["data"]["domains"][0]["id"],"demo")
        self.assertFalse((self.root/"artifacts").exists())

if __name__ == "__main__":
    unittest.main()
