from __future__ import annotations

import argparse
import copy
import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from .repo import HarnessError, envelope, normalize_repo_paths, repo_snapshot
from .evidence import apply_run_completion_gate, load_lanista_session_manifest
from . import verification as checks


def _freeze_check(root: Path, spec: dict[str, Any], inventory) -> dict[str, Any] | None:
    """Resolve the selected check at consultation, before later overrides can drift."""
    if not isinstance(spec, dict) or spec.get("kind") == "blocked":
        return None
    try:
        item = checks.resolve_test(root, spec["selector"], inventory=inventory)
        if any(key in spec and item.get(key) != spec[key]
               for key in ("kind", "name", "path", "selectedTests")):
            return None
        item["selector"] = spec["selector"]
        tree = inventory.build[0] if item["kind"] == "ctest" else None
        return {"item": item, "build": checks.ctest_build_identity(root, item, tree=tree)}
    except (HarnessError, OSError, KeyError, TypeError, ValueError):
        return None


def _digest(value: Any) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def _snapshot_check_bindings(root: Path, receipt: dict[str, Any],
                             plan: list[dict[str, Any]], paths: list[str], inventory) -> list[Any]:
    """Bind current input bytes to the previously selected command and build."""
    frozen = receipt["verification"].get("plannedChecks")
    selected = receipt["verification"].get("selectedChecks", [])
    if not isinstance(frozen, list) or len(frozen) != len(selected):
        return []
    bindings = []
    for index, entry in enumerate(frozen):
        if not isinstance(entry, dict):
            bindings.append(None)
            continue
        item = copy.deepcopy(entry["item"])
        requested = plan[index] if index < len(plan) else {}
        if item["kind"] == "runtime":
            # Reconstruct the wrapper command with the verified tree and desktop flag.
            checks.configure_runtime(root, item, inventory=inventory)
        # The scope and resolved inputs are mandatory. Additional explicit
        # selection-reason paths are permitted and frozen at verification time.
        item["scopePaths"] = paths
        item["selectionReasons"] = requested.get("selectionReasons", [])
        build = None
        if item["kind"] == "ctest":
            tree, _ = inventory.build
            expected = entry.get("build") or {}
            if tree and str(tree.directory) == expected.get("buildDirectory"):
                try:
                    build = checks.ctest_build_identity(root, item, tree=tree)
                except HarnessError:
                    pass
        bindings.append({
            "selector": item["selector"],
            "kind": item["kind"],
            "argv": item["argv"],
            "executionRoot": str(root),
            "executionEnvironment": dict(item.get("environment", {})),
            "inputSource": checks._execution_sources(root, item),
            "executionBuild": entry["build"],
            "buildDrift": build != entry["build"],
        })
    return bindings


def _run_source_identity(root: Path, relative_path: str) -> dict[str, Any]:
    root = root.resolve()
    candidate = (root / relative_path).resolve()
    if candidate != root and root not in candidate.parents:
        raise HarnessError(
            "RUN_SCOPE_OUTSIDE_REPO",
            f"Run path resolves outside the repository: {relative_path}",
        )
    if candidate.exists() and candidate.is_dir():
        raise HarnessError(
            "RUN_SCOPE_NOT_FILE",
            f"Run paths must name files, not directories: {relative_path}",
        )
    if not candidate.exists():
        return {
            "path": relative_path,
            "exists": False,
            "sha256": None,
            "sizeBytes": None,
        }
    if not candidate.is_file():
        raise HarnessError(
            "RUN_SCOPE_NOT_FILE",
            f"Run path is not a regular file: {relative_path}",
        )
    raw = candidate.read_bytes()
    return {
        "path": relative_path,
        "exists": True,
        "sha256": hashlib.sha256(raw).hexdigest(),
        "sizeBytes": len(raw),
    }

def create_run_receipt(
    root: Path,
    task: str,
    paths: list[str],
    map_path: str,
    selected_checks: list[dict[str, Any]],
    warnings: list[str],
    selected_journeys: list[dict[str, Any]] | None = None,
    *,
    evidence_level: str = "runtime",
    inventory=None,
) -> tuple[dict[str, Any], Path]:
    if evidence_level not in {"static", "runtime"}:
        raise HarnessError("EVIDENCE_LEVEL_INVALID", "Evidence level must be static or runtime.")
    normalized_paths = normalize_repo_paths(paths, "run path")
    if not normalized_paths:
        raise HarnessError(
            "RUN_SCOPE_REQUIRED",
            "--record-run requires at least one explicit --path.",
        )
    resolved_map = Path(map_path).resolve()
    if not resolved_map.is_file():
        raise HarnessError("MAP_NOT_FOUND", f"Map not found: {resolved_map}")

    snapshot = repo_snapshot(root)
    run_id = f"run_{uuid.uuid4().hex}"
    inventory = inventory or checks.Discovery(root)
    receipt = {
        "schema": "colosseum.harness.run.v1",
        "runId": run_id,
        "evidenceLevel": evidence_level,
        "evidencePolicyVersion": 3,
        "createdAt": datetime.now(timezone.utc).isoformat(),
        "verificationSnapshot": None,
        "task": task.strip(),
        "repo": {
            "root": snapshot["root"],
            "head": snapshot["head"],
            "branch": snapshot["branch"],
        },
        "paths": normalized_paths,
        "source": [_run_source_identity(root, path) for path in normalized_paths],
        "map": {
            "path": str(resolved_map),
            "sha256": hashlib.sha256(resolved_map.read_bytes()).hexdigest(),
        },
        "verification": {
            "selectedChecks": selected_checks,
            "plannedChecks": [_freeze_check(root, spec, inventory) for spec in selected_checks],
            "selectedJourneys": list(selected_journeys or []),
            "warnings": list(warnings),
        },
        "build": None,
        "runtime": None,
        "desktopEvidence": [],
        "result": None,
        "completionReady": False,
    }
    apply_run_completion_gate(receipt)
    receipt_path = root / "artifacts" / "harness-runs" / run_id / "run.json"
    receipt_path.parent.mkdir(parents=True, exist_ok=False)
    with receipt_path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(receipt, stream, ensure_ascii=False, indent=2, sort_keys=True)
        stream.write("\n")
    return receipt, receipt_path

def load_run_receipt(path: Path | str) -> dict[str, Any]:
    try:
        value = json.loads(Path(path).read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise HarnessError("RUN_RECEIPT_INVALID", f"Cannot read run receipt: {path}") from exc
    if not isinstance(value, dict) or value.get("schema") != "colosseum.harness.run.v1":
        raise HarnessError("RUN_RECEIPT_INVALID", f"Invalid run receipt: {path}")
    return value

def _run_receipt_path(root: Path, run_id: str) -> Path:
    if not re.fullmatch(r"run_[0-9a-f]{32}", run_id):
        raise HarnessError("RUN_ID_INVALID", f"Invalid run id: {run_id}")
    return root / "artifacts" / "harness-runs" / run_id / "run.json"

def _write_run_receipt(path: Path, receipt: dict[str, Any]) -> None:
    temp = path.with_name(f".run.{uuid.uuid4().hex}.tmp")
    try:
        with temp.open("x", encoding="utf-8", newline="\n") as stream:
            json.dump(receipt, stream, ensure_ascii=False, indent=2, sort_keys=True)
            stream.write("\n")
        os.replace(temp, path)
    finally:
        try:
            temp.unlink()
        except FileNotFoundError:
            pass

def bind_run_session(root: Path, run_id: str, session_path: Path | str) -> tuple[dict[str, Any], Path]:
    receipt_path = _run_receipt_path(root, run_id)
    receipt = load_run_receipt(receipt_path)
    if receipt.get("runId") != run_id or receipt.get("repo", {}).get("root") != str(root.resolve()):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt identity mismatch: {receipt_path}")
    if receipt.get("runtime") is not None:
        raise HarnessError(
            "RUN_RUNTIME_ALREADY_BOUND",
            f"Run already has runtime identity: {run_id}",
        )

    manifest, resolved_session_path = load_lanista_session_manifest(session_path)
    receipt["runtime"] = {
        "source": "lanista-session-manifest",
        "manifestPath": str(resolved_session_path),
        "sessionId": manifest["sessionId"],
        "tag": manifest["tag"],
        "exe": manifest["exe"],
        "exeSha256": manifest["exeSha256"].lower(),
        "pid": int(manifest["pid"]),
        "pipe": manifest["pipe"],
        "appDataRoot": manifest["appDataRoot"],
        "cacheRoot": manifest["cacheRoot"],
    }
    apply_run_completion_gate(receipt)
    _write_run_receipt(receipt_path, receipt)
    return receipt, receipt_path


def prepare_run_verification(
    root: Path,
    receipt: dict[str, Any],
    plan: list[dict[str, Any]],
    *,
    inventory=None,
) -> dict[str, Any]:
    """Freeze the edited source immediately before checks, never at consultation."""
    root = root.resolve()
    if receipt.get("repo", {}).get("root") != str(root):
        raise HarnessError("RUN_RECEIPT_INVALID", "Receipt belongs to another repository.")
    paths = normalize_repo_paths(receipt.get("paths"), "run path")
    if not paths:
        raise HarnessError("RUN_SCOPE_REQUIRED", "A verification snapshot needs explicit file scope.")
    map_info = receipt.get("map", {})
    map_path = Path(str(map_info.get("path", "")))
    if not map_path.is_file():
        raise HarnessError("MAP_NOT_FOUND", "The receipt map is unavailable.")
    map_sha = hashlib.sha256(map_path.read_bytes()).hexdigest()
    if map_sha != map_info.get("sha256"):
        raise HarnessError("RUN_MAP_CHANGED", "Map changed since consultation; consult again before verifying.")
    check_paths: set[str] = set()
    for item in plan:
        if item.get("kind") in {"script", "python-unittest", "python-pytest", "runtime"}:
            for path in item.get("selectedTests", []):
                if isinstance(path, str):
                    check_paths.add(path)
        if item.get("kind") == "runtime":
            check_paths.update(item.get("runtimeInputs", []))
        path = item.get("path")
        if isinstance(path, str) and path and (root / path).is_file():
            check_paths.add(path)
    if receipt.get("evidenceLevel", "runtime") == "runtime":
        for journey in receipt.get("verification", {}).get("selectedJourneys", []):
            if isinstance(journey, dict) and isinstance(journey.get("path"), str):
                check_paths.add(journey["path"])
    frozen = receipt.get("verification", {}).get("selectedChecks", [])
    plan_sha = hashlib.sha256(json.dumps(frozen, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    snapshot = {
        "snapshotId": f"snapshot_{uuid.uuid4().hex}",
        "createdAt": datetime.now(timezone.utc).isoformat(),
        "source": [_run_source_identity(root, path) for path in paths],
        "checkSource": [_run_source_identity(root, path) for path in sorted(check_paths)],
        "mapSha256": map_sha,
        "planSha256": plan_sha,
        "plannedChecksSha256": _digest(receipt["verification"].get("plannedChecks")),
        "checkBindings": _snapshot_check_bindings(root, receipt, plan, paths, inventory or checks.Discovery(root)),
    }
    snapshot["checkBindingsSha256"] = _digest(snapshot["checkBindings"])
    snapshot["sourceSha256"] = hashlib.sha256(
        json.dumps(snapshot["source"], sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()
    receipt["verificationSnapshot"] = snapshot
    # A repeat verification invalidates earlier journey/build/capture proof. Each
    # result must name this snapshot before it can contribute to completion.
    receipt["result"] = None
    receipt["completionReady"] = False
    return snapshot
