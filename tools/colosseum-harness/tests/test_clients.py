"""Contract checks for public client configs and the consultation hook adapters."""
from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import tomllib
import unittest

HARNESS = Path(__file__).resolve().parents[1]
ROOT = HARNESS.parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


HOOK = load("colosseum_agent_hook_test", HARNESS / "agent-hook.py")
LAUNCH = load("colosseum_bridge_launcher_test", HARNESS / "start_bridge.py")


class ClientHookTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=os.environ.get("COLOSSEUM_TEST_TMPDIR"))
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name).resolve()
        (self.root / "qml").mkdir()
        self.payload = {"session_id": "trial", "cwd": str(self.root),
                        "hook_event_name": "PreToolUse", "tool_name": "Edit",
                        "tool_input": {"file_path": str(self.root / "qml/Main.qml")}}

    def invoke(self, client="claude", verdict=None, payload=None):
        seen = []
        def runner(args, **kwargs):
            seen.append((args, kwargs))
            return subprocess.CompletedProcess(args, 0, json.dumps(verdict or {
                "allowed": False, "reason": "Consultation required", "failOpen": False}), "")
        result, warning = HOOK.evaluate(client, payload or self.payload, self.root, runner)
        return result, warning, seen

    def test_clients_emit_their_documented_denial_shape(self):
        for client in HOOK.CLIENTS:
            with self.subTest(client=client):
                result, warning, seen = self.invoke(client)
                if client == "cursor":
                    self.assertEqual(result["permission"], "deny")
                elif client == "gemini":
                    self.assertEqual(result["decision"], "deny")
                else:
                    self.assertEqual(result["hookSpecificOutput"]["permissionDecision"], "deny")
                self.assertFalse(warning)
                self.assertIn(client + ":trial", seen[0][0])
                self.assertIn("qml/Main.qml", seen[0][0])

    def test_normal_allow_does_not_override_native_approvals(self):
        for client in ("claude", "codex", "gemini"):
            result, warning, _ = self.invoke(client, {"allowed": True})
            self.assertEqual(result, {})
            self.assertFalse(warning)

    def test_read_remains_available_before_consultation(self):
        self.payload["tool_name"] = "Read"
        _, _, seen = self.invoke()
        self.assertEqual(seen, [])

    def test_unknown_mcp_requires_consultation(self):
        self.payload["tool_name"] = "mcp__other_server__surprise"
        _, _, seen = self.invoke()
        self.assertEqual(len(seen), 1)

    def test_other_server_cannot_inherit_harness_tool_exemption(self):
        self.payload["tool_name"] = "mcp__other_server__colosseum_context_for_task"
        _, _, seen = self.invoke()
        self.assertEqual(len(seen), 1)

    def test_harness_context_mcp_can_bootstrap(self):
        self.payload["tool_name"] = "mcp__colosseum-harness__colosseum_context_for_task"
        _, _, seen = self.invoke()
        self.assertEqual(seen, [])

    def test_startup_advice_does_not_call_gate(self):
        self.payload["hook_event_name"] = "SessionStart"
        for client in HOOK.CLIENTS:
            result, _, seen = self.invoke(client)
            message = json.dumps(result)
            self.assertIn("context-for-task", message)
            self.assertIn(client + ":trial", message)
            self.assertEqual(seen, [])

    def test_cursor_conversation_id_fallback(self):
        del self.payload["session_id"]
        self.payload["conversation_id"] = "cursor-trial"
        _, _, seen = self.invoke("cursor")
        self.assertIn("cursor:cursor-trial", seen[0][0])

    def test_missing_session_fails_open_with_warning(self):
        del self.payload["session_id"]
        result, warning, seen = self.invoke("cursor")
        self.assertEqual(result["permission"], "allow")
        self.assertIn("session ID", warning)
        self.assertEqual(seen, [])

    def test_corrupt_backend_response_fails_open(self):
        def broken(args, **kwargs):
            return subprocess.CompletedProcess(args, 1, "not JSON", "error")
        result, warning = HOOK.evaluate("cursor", self.payload, self.root, broken)
        self.assertEqual(result["permission"], "allow")
        self.assertIn("unavailable", warning)

    def test_backend_timeout_fails_open(self):
        def timeout(args, **kwargs):
            raise subprocess.TimeoutExpired(args, 10)
        result, warning = HOOK.evaluate("cursor", self.payload, self.root, timeout)
        self.assertEqual(result["permission"], "allow")
        self.assertIn("TimeoutExpired", warning)

    def test_core_failopen_warning_propagates(self):
        result, warning, _ = self.invoke("cursor", {
            "allowed": True, "failOpen": True, "reason": "MAP_STALE"})
        self.assertEqual(result["permission"], "allow")
        self.assertIn("MAP_STALE", warning)

    def test_response_envelope_is_supported(self):
        result, _, _ = self.invoke("cursor", {"data": {"allowed": True}})
        self.assertEqual(result["permission"], "allow")

    def test_patch_includes_move_destination_and_all_changed_paths(self):
        self.payload["tool_name"] = "apply_patch"
        self.payload["tool_input"] = {"command": "*** Begin Patch\n*** Update File: qml/A.qml\n"
            "*** Move to: qml/B.qml\n*** Add File: qml/C.qml\n*** End Patch"}
        _, _, seen = self.invoke("codex")
        self.assertEqual(seen[0][0][-4:], ["--files", "qml/A.qml", "qml/B.qml", "qml/C.qml"])

    def test_paths_resolve_from_nested_client_cwd(self):
        self.payload["cwd"] = str(self.root / "qml")
        self.payload["tool_input"] = {"file_path": "Main.qml"}
        self.assertEqual(HOOK.file_paths(self.payload, self.root), ["qml/Main.qml"])

    def test_inside_only_still_gates_edits_in_the_repository(self):
        seen = []
        def runner(args, **kwargs):
            seen.append(args)
            return subprocess.CompletedProcess(args, 0, json.dumps({"allowed": False, "reason": "no"}), "")
        result, _ = HOOK.evaluate("claude", self.payload, self.root, runner, inside_only=True)
        self.assertEqual(result["hookSpecificOutput"]["permissionDecision"], "deny")
        self.assertIn("qml/Main.qml", seen[0])

    def test_inside_only_leaves_work_outside_the_repository_alone(self):
        def runner(args, **kwargs):
            raise AssertionError("gate must not be asked")
        outside = str(self.root.parent / "memory/note.md")
        for tool, values in (("Edit", {"file_path": outside}), ("Write", {"file_path": outside}),
                             ("Bash", {"command": "git status"})):
            self.payload.update(tool_name=tool, tool_input=values, cwd=str(self.root.parent))
            self.assertEqual(HOOK.evaluate("claude", self.payload, self.root, runner, inside_only=True),
                             ({}, ""), tool)

    def test_direct_consultation_shell_bootstraps(self):
        self.payload["tool_name"] = "Bash"
        self.payload["tool_input"] = {"command":
            'python "' + (self.root / "harness.py").as_posix() + '" context-for-task "fix card" --session claude:trial'}
        _, _, seen = self.invoke()
        self.assertEqual(seen, [])

    def test_shell_operators_and_substitutions_cannot_bootstrap(self):
        base = 'python "' + (self.root / "harness.py").as_posix() + '" context-for-task task'
        for suffix in (" && touch bad", "; touch bad", " | more", " > bad", " $(write-file bad)",
                       "\nwrite-file bad", " %INJECT%", " `touch bad`"):
            self.assertFalse(HOOK.bootstrap_shell(base + suffix, self.root, self.root), suffix)

    def test_non_query_cli_command_does_not_bootstrap(self):
        base = 'python "' + (self.root / "harness.py").as_posix() + '"'
        for command in ("test --run", "journey --run", "verify --run", "--root elsewhere status"):
            self.assertFalse(HOOK.bootstrap_shell(base + " " + command, self.root, self.root))


class ClientConfigurationTests(unittest.TestCase):
    def test_json_files_parse_and_keep_lanista(self):
        root_mcp = json.loads((ROOT / ".mcp.json").read_text(encoding="utf-8"))
        self.assertEqual(root_mcp["mcpServers"]["lanista"], {
            "command": "python", "args": ["native/tools/lanista-mcp/server.py"]})
        for path in (".mcp.json", ".cursor/mcp.json", ".cursor/hooks.json",
                     ".claude/settings.json", ".codex/hooks.json", ".gemini/settings.json"):
            self.assertIsInstance(json.loads((ROOT / path).read_text(encoding="utf-8")), dict)

    def test_codex_uses_documented_project_toml_and_separate_hook_file(self):
        data = tomllib.loads((ROOT / ".codex/config.toml").read_text(encoding="utf-8"))
        server = data["mcp_servers"]["colosseum-harness"]
        self.assertEqual(server["command"], "python")
        self.assertEqual(server["args"][0], "-c")
        self.assertNotIn("hooks", data)
        hooks = json.loads((ROOT / ".codex/hooks.json").read_text(encoding="utf-8"))
        self.assertIn("PreToolUse", hooks["hooks"])

    def test_cursor_schema_uses_camelcase_and_failopen(self):
        data = json.loads((ROOT / ".cursor/hooks.json").read_text(encoding="utf-8"))
        self.assertEqual(data["version"], 1)
        self.assertFalse(data["hooks"]["preToolUse"][0]["failClosed"])
        mcp = json.loads((ROOT / ".cursor/mcp.json").read_text(encoding="utf-8"))
        self.assertIn("${workspaceFolder}", mcp["mcpServers"]["colosseum-harness"]["args"][0])

    def test_gemini_uses_beforetool_and_millisecond_timeout(self):
        data = json.loads((ROOT / ".gemini/settings.json").read_text(encoding="utf-8"))
        self.assertEqual(data["hooks"]["BeforeTool"][0]["hooks"][0]["timeout"], 15000)
        self.assertFalse(data["mcpServers"]["colosseum-harness"]["trust"])

    def test_bootstrap_python_is_valid_without_executing_bridge(self):
        for path in (".mcp.json", ".gemini/settings.json"):
            code = json.loads((ROOT / path).read_text(encoding="utf-8"))["mcpServers"]["colosseum-harness"]["args"][1]
            compile(code, path, "exec")

    def test_launcher_environment_binds_source_without_uv(self):
        env = LAUNCH.environment(ROOT, Path("chosen-python"))
        args = json.loads(env["COLOSSEUM_HARNESS_COMMAND_JSON"])
        self.assertEqual(args[0], "chosen-python")
        self.assertIn(str(ROOT), args)
        self.assertIn(str(HARNESS / "agent_bridge/src"), env["PYTHONPATH"])
        self.assertNotIn("uv", args)


if __name__ == "__main__":
    unittest.main()
