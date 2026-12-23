#!/usr/bin/env python3
"""Client-specific adapters for the local Harness consultation gate.

This is a cooperative agent guardrail, not an operating-system write boundary.
It never changes a file and never reads client credentials or transcripts.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys

CLIENTS = ("claude", "codex", "cursor", "gemini")
READ_TOOLS = frozenset({
    "Read", "ReadFile", "Glob", "Grep", "LS", "LSP", "WebSearch", "WebFetch",
    "read_file", "read_many_files", "list_directory", "glob", "grep_search",
    "search_file_content", "get_directory_structure", "update_plan", "TodoWrite",
    "AskUserQuestion", "request_user_input", "ask_user", "TaskList", "TaskGet",
})
HARNESS_READ_TOOLS = frozenset({
    "colosseum_status", "colosseum_inspect", "colosseum_context_for_task",
    "colosseum_journeys", "colosseum_doctor",
})
SHELL_TOOLS = frozenset({
    "Bash", "Shell", "PowerShell", "run_shell_command", "exec_command",
    "execute_command", "shell_command", "run_terminal_cmd",
})
PATH_KEYS = ("file_path", "path", "absolute_path", "notebook_path", "target_file")
PATCH_PATH = re.compile(r"^\*\*\* (?:Update File|Add File|Delete File|Move to): (.+)$", re.M)
DIRECT_DESKTOP_BUILD = re.compile(
    r'^\s*(?:&\s*)?(?:"[^"]*[\\/]cmake(?:\.exe)?"|cmake(?:\.exe)?)'
    r'\s+--build\s+[^\r\n;&|]+?\s+--target\s+"?colosseum(?:_runtime_ready)?"?(?=\s|$)',
    re.I,
)
LEGACY_DESKTOP_BUILD = re.compile(
    r'^\s*(?:(?:&|call)\s+)?(?:"[^"]*[\\/]build-msvc\.bat"|(?:[.\w:/\\-]*[\\/])?build-msvc\.bat)(?=\s|$)',
    re.I,
)


def session_name(client: str, payload: dict) -> str:
    value = payload.get("session_id")
    if client == "cursor":
        value = value or payload.get("conversation_id")
    if not isinstance(value, str) or not value.strip():
        raise ValueError("client did not supply a session ID")
    return f"{client}:{value}"


def tool_input(payload: dict) -> dict:
    value = payload.get("tool_input", {})
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
            return parsed if isinstance(parsed, dict) else {"command": value}
        except ValueError:
            return {"command": value}
    return value if isinstance(value, dict) else {}


def file_paths(payload: dict, root: Path) -> list[str]:
    values = tool_input(payload)
    candidates = [values[k] for k in PATH_KEYS if isinstance(values.get(k), str)]
    command = values.get("command", values.get("patch", ""))
    if isinstance(command, str):
        candidates.extend(PATCH_PATH.findall(command))
    cwd = Path(payload.get("cwd") or root)
    if not cwd.is_absolute():
        cwd = root / cwd
    result = []
    for value in candidates:
        path = Path(value)
        if not path.is_absolute():
            path = cwd / path
        try:
            relative = path.resolve().relative_to(root.resolve()).as_posix()
        except (ValueError, OSError):
            continue
        if relative not in result:
            result.append(relative)
    return result


def bootstrap_shell(command: object, root: Path, cwd: Path) -> bool:
    """Allow one exact Harness query; never try to classify arbitrary shell code."""
    if not isinstance(command, str) or re.search(r"[;&|<>\x60$%\r\n]", command):
        return False
    try:
        words = shlex.split(command)
    except ValueError:
        return False
    if len(words) < 3:
        return False
    interpreter = Path(words.pop(0)).name.lower()
    if interpreter not in {"python", "python3", "python.exe", "python3.exe", "py", "py.exe"}:
        return False
    if interpreter in {"py", "py.exe"} and words and words[0] == "-3":
        words.pop(0)
    if len(words) < 2:
        return False
    script = Path(words.pop(0))
    if not script.is_absolute():
        script = cwd / script
    permitted = {(root / "harness.py").resolve(),
                 (root / "tools/colosseum-harness/run.py").resolve()}
    if script.resolve() not in permitted:
        return False
    # Global --root/--map overrides are deliberately excluded from the escape hatch.
    return words[0] in {"context-for-task", "status", "doctor", "inspect", "journeys", "--help"}


def safe_tool(payload: dict, root: Path) -> bool:
    name = str(payload.get("tool_name", ""))
    if name in READ_TOOLS:
        return True
    spellings = set(HARNESS_READ_TOOLS)
    for tool in HARNESS_READ_TOOLS:
        spellings.update({f"mcp__colosseum-harness__{tool}",
            f"mcp__colosseum_harness__{tool}", f"mcp_colosseum_harness_{tool}",
            f"mcp_colosseum-harness_{tool}", f"MCP:{tool}"})
    if name in spellings:
        return True
    if name in SHELL_TOOLS:
        values = tool_input(payload)
        command = values.get("command", values.get("cmd"))
        return bootstrap_shell(command, root, Path(payload.get("cwd") or root))
    # Unknown tools, including generic MCP tools, require consultation.
    return False


def recovery(root: Path, session: str, paths: list[str]) -> str:
    words = ["python", (root / "harness.py").as_posix(), "context-for-task",
             "describe the change", "--session", session]
    for path in paths:
        words.extend(["--path", path])
    return subprocess.list2cmdline(words) if os.name == "nt" else shlex.join(words)


def decision(client: str, allowed: bool, message: str = "") -> dict:
    if client == "cursor":
        result = {"permission": "allow" if allowed else "deny"}
        if message:
            result.update(user_message=message, agent_message=message)
        return result
    if client == "gemini":
        if allowed:
            return {"systemMessage": message} if message else {}
        return {"decision": "deny", "reason": message}
    if allowed:
        # No permissionDecision=allow: retain the client's normal approval rules.
        return ({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                "additionalContext": message}} if message else {})
    return {"hookSpecificOutput": {"hookEventName": "PreToolUse",
            "permissionDecision": "deny", "permissionDecisionReason": message}}


def startup(client: str, message: str) -> dict:
    if client == "cursor":
        return {"additional_context": message}
    return {"hookSpecificOutput": {"hookEventName": "SessionStart",
                                  "additionalContext": message}}


def evaluate(client: str, payload: dict, root: Path, runner=subprocess.run,
             inside_only: bool = False) -> tuple[dict, str]:
    event = str(payload.get("hook_event_name", ""))
    is_start = event.lower() == "sessionstart"
    try:
        # A session rooted above this repository must not gate its other work.
        if inside_only and not is_start and not file_paths(payload, root):
            return decision(client, True), ""
        if not is_start and os.name == "nt" and payload.get("tool_name") in SHELL_TOOLS:
            values = tool_input(payload)
            command = values.get("command", values.get("cmd"))
            cwd = Path(values.get("workdir") or payload.get("cwd") or root)
            if not cwd.is_absolute():
                cwd = root / cwd
            if (isinstance(command, str) and cwd.resolve().is_relative_to(root.resolve())
                    and (DIRECT_DESKTOP_BUILD.match(command) or LEGACY_DESKTOP_BUILD.match(command))):
                return decision(client, False,
                                "Use python harness.py build --run for the Windows desktop app build."), ""
        if not is_start and safe_tool(payload, root):
            return decision(client, True), ""
        session = session_name(client, payload)
        paths = file_paths(payload, root)
        command = recovery(root, session, paths)
        if is_start:
            return startup(client,
                "Start Colosseum engineering with its Harness. Read AGENTS.md, then run: "
                + command + ". Replace the task description and add known --path values. "
                "This reads routing and records consultation; it does not run application tests. "
                "For Windows desktop app builds, use python harness.py build --run."), ""
        args = [sys.executable, str(root / "tools/colosseum-harness/run.py"),
                "--root", str(root), "--json", "edit-check", "--session", session]
        if paths:
            args.extend(["--files", *paths])
        result = runner(args, cwd=root, capture_output=True, text=True,
                        encoding="utf-8", timeout=10, check=False)
        if len(result.stdout) > 1024 * 1024:
            raise ValueError("oversized gate response")
        verdict = json.loads(result.stdout)
        # Harness CLI envelopes and direct core responses are both accepted.
        if isinstance(verdict, dict) and "allowed" not in verdict and isinstance(verdict.get("data"), dict):
            verdict = verdict["data"]
        if not isinstance(verdict, dict) or type(verdict.get("allowed")) is not bool:
            raise ValueError("gate response has no boolean allowed field")
        reason = str(verdict.get("reason") or "")
        if not verdict["allowed"]:
            return decision(client, False, reason + " Consult first: " + command), ""
        warning = ("Harness guard failed open: " + reason) if verdict.get("failOpen") else ""
        return decision(client, True, warning), warning
    except (OSError, ValueError, TypeError, subprocess.SubprocessError) as exc:
        warning = f"Harness guard unavailable ({type(exc).__name__}: {exc}); continuing without edit enforcement."
        return (startup(client, warning) if is_start else decision(client, True, warning)), warning


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", required=True, choices=CLIENTS)
    parser.add_argument("--edits-inside-only", action="store_true",
                        help="Gate only file edits inside this repository; for a parent folder's hooks.")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    try:
        raw = sys.stdin.read(1024 * 1024 + 1)
        if len(raw) > 1024 * 1024:
            raise ValueError("hook input exceeds one MiB")
        payload = json.loads(raw)
        if not isinstance(payload, dict):
            raise ValueError("hook input is not an object")
        result, warning = evaluate(args.client, payload, root, inside_only=args.edits_inside_only)
    except (ValueError, OSError) as exc:
        warning = f"Harness guard input unavailable ({type(exc).__name__}); continuing without edit enforcement."
        result = decision(args.client, True, warning)
    if warning:
        print(warning, file=sys.stderr)
    print(json.dumps(result, ensure_ascii=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
