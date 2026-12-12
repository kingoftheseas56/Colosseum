"""Read-only capability report for a cold agent."""
from __future__ import annotations

import json
import os
import platform
import shutil
import sys
import tomllib
from pathlib import Path
from typing import Any

from .intelligence import load_map, map_entries, map_freshness
from .repo import HarnessError, repo_snapshot
from .verification import Discovery, _display, blocker_groups, error_data


def doctor(root: Path, map_path: str | None, *, snapshot=None, build_dir=None) -> dict[str, Any]:
    snapshot = snapshot or repo_snapshot(root)
    issues: list[dict[str, Any]] = []
    map_state: dict[str, Any]
    try:
        path, doc = load_map(map_path)
        map_state = {"path": str(path), "domainCount": len(list(map_entries(doc))),
                     **map_freshness(root, doc)}
        if map_state.get("state") not in {"FRESH", "SECTION_DRIFT"}:
            issues.append(error_data(HarnessError("MAP_NOT_AUTHORITATIVE",
                                                 f"Intelligence map state is {map_state.get('state')}.")))
    except (HarnessError, OSError, ValueError) as exc:
        map_state = {"state": "UNAVAILABLE", "authoritative": False}
        issues.append({"code": getattr(exc, "code", "MAP_ERROR"), "message": str(exc)})
    inventory = Discovery(root, build_dir)
    tree, _ = inventory.build
    (entries, files), issue = inventory.configured_tests
    runner = inventory.ctest_runner
    blocked = []
    available = 0
    if issue:
        issues.append(error_data(issue))
    elif not files:
        issues.append(error_data(HarnessError("TEST_REGISTRY_UNAVAILABLE", "The configured build has no CTest registry.")))
    elif not entries:
        issues.append(error_data(HarnessError("TEST_REGISTRY_EMPTY", "The generated CTest registry contains no tests for this configuration.")))
    elif not runner:
        issues.append(error_data(HarnessError("RUNNER_MISSING", "CTest is unavailable. Set CTEST_COMMAND.")))
    if tree:
        for candidates in entries.values():
            name = candidates[0].name
            if len(candidates) == 1:
                _, failure = tree.test_executable(candidates[0])
            else:
                failure = HarnessError("TEST_AMBIGUOUS", f"Multiple generated CTest entries match: {name}")
            if failure:
                blocked.append({"selector": name, "error": error_data(failure)})
            else:
                available += 1
    runtime = {"platformQualified": os.name == "nt", "buildValidated": tree is not None,
               "executable": None, "executablePresent": False, "qmlManifestPresent": False}
    if tree and os.name == "nt":
        try:
            executable = tree.executable("colosseum.exe")
            runtime.update(executable=str(executable), executablePresent=executable.is_file(),
                           qmlManifestPresent=(executable.parent / "qml-build.manifest").is_file())
            if not runtime["executablePresent"]:
                issues.append(error_data(HarnessError("RUNTIME_EXECUTABLE_MISSING", f"Built app not found: {executable}")))
            elif not runtime["qmlManifestPresent"]:
                issues.append(error_data(HarnessError("RUNTIME_MANIFEST_MISSING", f"Runtime build's QML manifest is missing: {executable.parent}")))
        except HarnessError as exc:
            issues.append(error_data(exc))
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
            "configuredTests": bool(entries) and runner is not None,
            "runtime": "requires separately bound Lanista session and matching build",
            "desktopEvidence": "requires PID-bound capture provider",
            "editGuard": "cooperative client hook; harness failure allows edits with a warning",
            "http": "loopback read-only; dependency installation and user tunnel setup required",
        },
        "build": {"directory": str(tree.directory) if tree else None,
                  "sourceDirectory": str(tree.source) if tree else None,
                  "configuration": tree.configuration if tree else None,
                  "sourceFreshness": "unverified"},
        "tests": {"sourceDeclaredCount": len(inventory.source_tests),
                  "configuredCount": len(entries), "runnableCount": available if runner else 0,
                  "registryPaths": [_display(root, path) for path in files],
                  "ctestRunner": runner, "executionObserved": False},
        "runtime": runtime,
        "blockers": blocker_groups([*blocked, *({"error": issue} for issue in issues)]),
        "clients": configurations,
        "issues": issues,
        "nextActions": [
            "Read AGENTS.md; ask context-for-task with your task and client session.",
            "Read the returned owners; consult additional --path values before expanding scope.",
            "Use verify --path FILE --dry-run to inspect the exact checks.",
            "Record a scoped run during consultation, edit its files, then verify it and inspect completion --run-id RUN_ID.",
        ],
    }
