"""Read-only capability report for a cold agent."""
from __future__ import annotations

import json
import platform
import shutil
import sys
import tomllib
from pathlib import Path
from typing import Any

from .intelligence import load_map, map_entries, map_freshness
from .repo import HarnessError, repo_snapshot
from .verification import discover_built_ctest_registry, discover_ctest_names, find_ctest_runner


def doctor(root: Path, map_path: str | None) -> dict[str, Any]:
    snapshot = repo_snapshot(root)
    issues: list[dict[str, str]] = []
    map_state: dict[str, Any]
    try:
        path, doc = load_map(map_path)
        map_state = {"path": str(path), "domainCount": len(list(map_entries(doc))),
                     **map_freshness(root, doc)}
    except (HarnessError, OSError, ValueError) as exc:
        map_state = {"state": "UNAVAILABLE", "authoritative": False}
        issues.append({"code": getattr(exc, "code", "MAP_ERROR"), "message": str(exc)})
    try:
        built_names, registries = discover_built_ctest_registry(root)
        runner = find_ctest_runner(root)
    except HarnessError as exc:
        built_names, registries, runner = [], [], None
        issues.append({"code": exc.code, "message": exc.message})
    configurations: list[dict[str, Any]] = []
    for client, relative in [("Claude Code", ".mcp.json"), ("Claude hooks", ".claude/settings.json"),
                             ("Codex", ".codex/config.toml"), ("Codex hooks", ".codex/hooks.json"),
                             ("Cursor", ".cursor/mcp.json"), ("Cursor hooks", ".cursor/hooks.json"),
                             ("Gemini CLI", ".gemini/settings.json")]:
        path = root / relative
        row: dict[str, Any] = {"client": client, "path": relative, "present": path.is_file(),
                               "loaded": "not-observed", "trust": "client-managed"}
        if path.is_file():
            try:
                text = path.read_text(encoding="utf-8")
                tomllib.loads(text) if path.suffix == ".toml" else json.loads(text)
                row["syntaxValid"] = True
            except (OSError, ValueError) as exc:
                row["syntaxValid"] = False
                issues.append({"code": "CLIENT_CONFIG_INVALID", "message": relative + ": " + str(exc)})
        configurations.append(row)
    return {
        "python": {"version": platform.python_version(), "executable": sys.executable,
                   "supported": sys.version_info >= (3, 11)},
        "platform": platform.system(),
        "source": {"kind": snapshot.get("kind", "git-checkout"), "head": snapshot.get("head"),
                   "branch": snapshot.get("branch")},
        "map": map_state,
        "capabilities": {
            "staticInspection": True,
            "authoritativeContext": map_state.get("state") in ("FRESH", "SECTION_DRIFT"),
            "configuredTests": bool(built_names) and runner is not None,
            "runtime": "requires separately bound Lanista session and matching build",
            "desktopEvidence": "requires PID-bound capture provider",
            "editGuard": "cooperative client hook; harness failure allows edits with a warning",
            "http": "loopback read-only; dependency installation and user tunnel setup required",
        },
        "tests": {"sourceDeclaredCount": len(discover_ctest_names(root)),
                  "configuredCount": len(built_names), "registryPaths": registries,
                  "ctestRunner": runner, "executionObserved": False},
        "clients": configurations,
        "issues": issues,
        "nextActions": [
            "Read AGENTS.md; ask context-for-task with your task and client session.",
            "Read the returned owners; consult additional --path values before expanding scope.",
            "Use verify --path FILE --dry-run to inspect the exact checks.",
            "Record a scoped run during consultation, edit its files, then verify it and inspect completion --run-id RUN_ID.",
        ],
    }
