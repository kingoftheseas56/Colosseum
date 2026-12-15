"""Regression tests for the agent and session snapshot protocols."""
import contextlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/developer-edition"))
sys.path.insert(0, str(ROOT / "native/tools/lanista-mcp"))
import colosseum_dev as dev
import server


class AgentTests(unittest.TestCase):
    def setUp(self):
        self.commands = [{"name": n} for n in ("shell.state", "shell.open", "settings.open")]
        self.app = Mock()
        self.app.call.return_value = {"world": "Home", "busy": True, "extra": "other"}

    def send(self, *requests, full=False):
        stream = io.StringIO("\n".join(map(json.dumps, requests)))
        out = io.StringIO()
        with patch.object(sys, "stdin", stream), contextlib.redirect_stdout(out):
            dev.agent(self.app, self.commands, RuntimeError, full=full)
        return [json.loads(s) for s in out.getvalue().splitlines()]

    def test_discovery_and_validation_never_dispatch(self):
        ready, group, exact, bad, invalid = self.send(
            {"describe": "shell"}, {"describe": "shell.open"},
            {"action": "shell.open", "describe": "shell"},
            {"action": "shell.open", "expect": {}})
        self.assertTrue(all(isinstance(x, str) for x in ready["commands"]))
        self.assertEqual(group["commands"], self.commands[:2])
        self.assertEqual(exact["commands"], [self.commands[1]])
        self.assertFalse(bad["ok"] or invalid["ok"])
        self.app.call.assert_not_called()

    def test_app_is_default_and_legacy_tools_require_opt_in(self):
        with patch.dict(os.environ, {"COLOSSEUM_LANISTA_LEGACY": "0"}):
            tools = server.handle("tools/list", {}, 1)["tools"]
            self.assertEqual(tools[0]["name"], "app")
            self.assertTrue(server.LEGACY.isdisjoint(t["name"] for t in tools))
            with self.assertRaises(server.RpcError):
                server.handle("tools/call", {"name": "lanista_call"}, 2)
        with patch.dict(os.environ, {"COLOSSEUM_LANISTA_LEGACY": "1"}):
            self.assertTrue(server.LEGACY.issubset(t["name"] for t in server.available_tools()))

    def test_check_returns_evidence_even_on_mismatch(self):
        _, ok, wrong, missing = self.send(
            {"action": "shell.state", "fields": ["busy"], "expect": {"world": "Home"}},
            {"action": "shell.state", "expect": {"busy": 1}},
            {"action": "shell.state", "expect": {"absent": None}})
        self.assertEqual(ok, dict(ok=True, matched=True, result={"busy": True, "world": "Home"}))
        self.assertEqual(wrong["result"], {"busy": True})
        self.assertFalse(wrong["matched"])
        self.assertEqual(missing["error"], "MISSING_FIELD")
        self.assertTrue(missing["actionReturned"])

    def test_large_reply_is_recoverable_without_replay(self):
        self.app.call.return_value = {"rows": ["x" * 5000]}
        _, ref = self.send({"action": "shell.open"})
        self.app.call.assert_called_once_with("shell.open")
        path = Path(ref["file"])
        try:
            ready, inline = self.send({"action": "shell.open"}, full=True)
            self.assertEqual(ready["commands"], self.commands)
            self.assertEqual(json.loads(path.read_text()), inline)
        finally:
            path.unlink()


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        session = patch.object(server, "SESSION", {"active": True, "dir": tmp.name, "pipe": "private"})
        session.start()
        self.addCleanup(session.stop)
        self.rows = [dict(handle=f"s1h{i}", objectName=f"Item{i}", source="x" * 100,
                          enabled=True) for i in range(22)]
        self.reply = dict(type="reply", count=22, elements=self.rows)
        transport = patch.object(server, "run_lanista", return_value=(0, self.reply, "", ""))
        self.run = transport.start()
        self.addCleanup(transport.stop)

    def page(self, **args):
        res = server.tool_snapshot(args)
        self.assertFalse(res.get("isError"), res)
        text = res["content"][0]["text"]
        if not args.get("full"):
            self.assertLessEqual(len(text), args.get("maxChars", 4096))
        return json.loads(text)

    def test_app_calls_require_live_bound_identity(self):
        with patch.object(server.playback, "_request", return_value={"result": {"world": "Home"}}) as request:
            self.assertTrue(server.tool_app({"action": "shell.state"})["isError"])
            request.assert_not_called()
            server.SESSION.update(pid=123, drive=True, apiIdentity="bound")
            result = server.tool_app({"action": "shell.state"})
            self.assertFalse(result["isError"])
            self.assertEqual(request.call_args.kwargs["expectedSessionId"], "bound")
            self.assertEqual(request.call_args.kwargs["expectedPid"], 123)

    def test_pages_preserve_handles_and_full_evidence(self):
        page = self.page(maxChars=512)
        self.assertEqual(json.loads(Path(page["file"]).read_text())["reply"], self.reply)
        handles = []
        while True:
            self.assertEqual(page["count"], len(page["elements"]))
            handles.extend(r["handle"] for r in page["elements"])
            if not page["next"]:
                break
            page = self.page(cursor=page["next"], maxChars=512)
        self.assertEqual(handles, [r["handle"] for r in self.rows])
        self.run.assert_called_once()

    def test_large_error_keeps_status_and_local_evidence(self):
        reply = dict(type="error", code="REFUSED", message="x" * 5000)
        out = server._session_result(reply, True, server.SESSION)
        self.assertTrue(out["isError"])
        ref = json.loads(out["content"][0]["text"])
        self.assertEqual(ref["code"], "REFUSED")
        self.assertEqual(json.loads(Path(ref["file"]).read_text()), reply)

    def test_filter_expiry_and_full(self):
        page = self.page(query="iTeM1", limit=2)
        self.assertEqual(page["total"], 11)
        self.assertEqual(self.page(cursor=page["next"])["total"], 11)
        self.assertEqual(self.page(full=True), self.reply)
        for args in ({"cursor": page["next"]}, {"cursor": "../../file"}, {"limit": 0}):
            self.assertTrue(server.tool_snapshot(args)["isError"])
        self.assertEqual(self.run.call_count, 2)


if __name__ == "__main__":
    unittest.main()
