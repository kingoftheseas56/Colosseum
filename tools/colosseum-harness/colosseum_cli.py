from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid
from pathlib import Path
from typing import Any

from harness.repo import (
    HarnessError, dirty_paths, envelope, git, looks_like_colosseum, norm,
    normalize_repo_paths, repo_snapshot, repo_identity, resolve_root, run,
)
from harness.evidence import (
    _completion_blocker, _persisted_execution_result, apply_run_completion_gate,
    load_lanista_session_manifest, run_completion_blockers,
)
from harness.receipts import (
    _run_receipt_path, _run_source_identity, _write_run_receipt, bind_run_session,
    create_run_receipt, load_run_receipt, prepare_run_verification,
)
from harness.captures import inspect_capture
from harness.intelligence import (
    entry_aliases, entry_path_records, entry_paths, inspect_map, inspect_suggestions,
    load_map, map_basis, map_entries, map_freshness, rank_path_candidates,
    semantic_worktree_fingerprint,
)
from harness.journeys import (
    DRIVE_COMMANDS, discover_journeys, journey_argv, load_scenario, resolve_journey,
)
from harness.verification import (
    SCRIPT_SUFFIXES, discover_built_ctest_registry, discover_ctest_names,
    discover_scripts, execute, find_ctest_runner, resolve_test, script_runner, verify_plan,
    Discovery, blocked_check, blocker_groups, error_data, prepare,
)
from harness.context import (
    AUTHORITY_EXCERPT_MAX_BYTES, AUTHORITY_EXCERPT_MAX_LINES,
    _task_mentions_selector, bounded_preflight_evidence, context_for_task,
    resolve_preflight_root,
)
from harness.cli import (
    add_common, add_execution_mode, build_parser, command_text, emit, option_value,
    runner_summary_line,
)

from harness.consultations import edit_check, record_consultation
from harness.doctor import doctor
from harness.build_tree import validate_build
from harness.runtime_review import runtime_review


def execution_ok(data: dict[str, Any], dry_run: bool) -> bool:
    if dry_run:
        return data.get("canRun", True) is not False and data.get("status") != "BLOCKED"
    return (data.get("status") == "PASSED" and data.get("executed") is True
            and data.get("sourceStable") is True and type(data.get("exitCode")) is int
            and data["exitCode"] == 0)


def verify_run_receipt(
    root: Path,
    run_id: str,
    *,
    dry_run: bool,
    build_dir=None,
    desktop=False,
) -> dict[str, Any]:
    receipt_path = _run_receipt_path(root, run_id)
    receipt = load_run_receipt(receipt_path)
    if receipt.get("runId") != run_id or receipt.get("repo", {}).get("root") != str(root.resolve()):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt identity mismatch: {receipt_path}")

    paths = receipt.get("paths")
    if not isinstance(paths, list):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt has no valid paths: {receipt_path}")
    scope = {
        "kind": "run-receipt",
        "paths": normalize_repo_paths(paths, "run path"),
    }

    verification = receipt.get("verification")
    if not isinstance(verification, dict):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt has no verification block: {receipt_path}")
    frozen = verification.get("selectedChecks")
    if not isinstance(frozen, list) or not frozen:
        raise HarnessError(
            "RUN_VERIFICATION_NOT_SELECTED",
            f"Run has no frozen verification checks: {run_id}",
        )
    warnings = verification.get("warnings", [])
    if not isinstance(warnings, list) or any(not isinstance(item, str) for item in warnings):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt warnings are invalid: {receipt_path}")

    inventory = Discovery(root, build_dir, desktop)
    plan: list[dict[str, Any]] = []
    selected: list[dict[str, Any]] = []
    for spec in frozen:
        if not isinstance(spec, dict) or not isinstance(spec.get("selector"), str):
            raise HarnessError("RUN_RECEIPT_INVALID", f"Run has an invalid frozen check: {receipt_path}")
        selector = spec["selector"]
        try:
            item = resolve_test(root, selector, inventory=inventory)
        except HarnessError as exc:
            plan.append(blocked_check(selector, exc))
            selected.append(dict(spec))
            continue
        expected_kind = spec.get("kind")
        expected_name = spec.get("name")
        expected_tests = spec.get("selectedTests")
        drift = (
            (expected_kind is not None and expected_kind != item.get("kind"))
            or (expected_name is not None and expected_name != item.get("name"))
            or (
                isinstance(expected_tests, list)
                and expected_tests != item.get("selectedTests", [])
            )
        )
        if drift:
            raise HarnessError(
                "RUN_VERIFY_CHECK_DRIFT",
                f"Frozen verification check no longer resolves to the same test: {selector}",
                {
                    "frozen": spec,
                    "current": {
                        "kind": item.get("kind"),
                        "name": item.get("name"),
                        "selectedTests": item.get("selectedTests", []),
                    },
                },
            )
        item["selector"] = selector
        plan.append(item)
        selected.append(dict(spec))

    snapshot = None
    if not dry_run:
        snapshot = prepare_run_verification(root, receipt, plan, inventory=inventory)
        for item in plan:
            item["runId"] = run_id
            item["snapshotId"] = snapshot["snapshotId"]
            item["scopePaths"] = scope["paths"]
    results: list[dict[str, Any]] = []
    ok = True
    for item in plan:
        data = execute(root, item, dry_run)
        results.append(data)
        ok = ok and execution_ok(data, dry_run)

    verification_result = {
        "ok": ok,
        "snapshotId": snapshot["snapshotId"] if snapshot else None,
        "scope": scope,
        "selectedChecks": selected,
        "checks": [_persisted_execution_result(item) for item in results],
        "warnings": list(warnings),
    }
    blockers = run_completion_blockers(receipt)
    completion_ready = False
    if not dry_run:
        result = receipt.get("result")
        if result is None:
            result = {}
        if not isinstance(result, dict):
            raise HarnessError("RUN_RECEIPT_INVALID", f"Run result slot is invalid: {receipt_path}")
        result["verification"] = verification_result
        receipt["result"] = result
        blockers = apply_run_completion_gate(receipt)
        completion_ready = receipt["completionReady"]
        _write_run_receipt(receipt_path, receipt)

    return envelope(
        "verify",
        root,
        ok=ok,
        data={
            "dryRun": dry_run,
            "scope": scope,
            "completionReady": completion_ready,
            "completionBlockers": blockers,
            "selectedChecks": selected,
            "checks": results,
            "blockers": blocker_groups(results),
        },
        warnings=list(warnings),
        evidence=[{"kind": "verification-scope", **scope}],
    )

def journey_run_receipt(
    root: Path,
    run_id: str,
    *,
    dry_run: bool,
) -> dict[str, Any]:
    receipt_path = _run_receipt_path(root, run_id)
    receipt = load_run_receipt(receipt_path)
    if receipt.get("runId") != run_id or receipt.get("repo", {}).get("root") != str(root.resolve()):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt identity mismatch: {receipt_path}")

    verification = receipt.get("verification")
    if not isinstance(verification, dict):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run receipt has no verification block: {receipt_path}")
    frozen = verification.get("selectedJourneys")
    if not isinstance(frozen, list) or not frozen:
        raise HarnessError(
            "RUN_JOURNEY_NOT_SELECTED",
            f"Run has no frozen Lanista journey: {run_id}",
        )
    if len(frozen) != 1:
        raise HarnessError(
            "RUN_JOURNEY_AMBIGUOUS",
            f"Run has {len(frozen)} frozen Lanista journeys; choose exactly one before execution.",
            frozen,
        )
    spec = frozen[0]
    if not isinstance(spec, dict) or not isinstance(spec.get("selector"), str):
        raise HarnessError("RUN_RECEIPT_INVALID", f"Run has an invalid frozen journey: {receipt_path}")

    selector = spec["selector"]
    journey = resolve_journey(root, selector)
    if (
        (spec.get("name") is not None and spec.get("name") != journey.get("name"))
        or (spec.get("path") is not None and spec.get("path") != journey.get("path"))
    ):
        raise HarnessError(
            "RUN_JOURNEY_DRIFT",
            f"Frozen Lanista journey no longer resolves to the same scenario: {selector}",
            {
                "frozen": spec,
                "current": {
                    "name": journey.get("name"),
                    "path": journey.get("path"),
                },
            },
        )

    runtime = receipt.get("runtime")
    if not isinstance(runtime, dict):
        raise HarnessError("RUN_RUNTIME_NOT_BOUND", f"Run has no bound Lanista runtime: {run_id}")
    session_id = runtime.get("sessionId")
    pipe = runtime.get("pipe")
    if (
        runtime.get("source") != "lanista-session-manifest"
        or not isinstance(session_id, str)
        or not session_id.strip()
        or not isinstance(pipe, str)
        or pipe != f"ColosseumLanista-{session_id}"
    ):
        raise HarnessError(
            "RUN_RUNTIME_NOT_BOUND",
            f"Run has no valid bound Lanista session/pipe: {run_id}",
        )

    argv = journey_argv(
        root,
        journey,
        mode="attached",
        drive=False,
        seed=None,
        ready_ms=None,
        pipe=pipe,
    )
    item = {
        "kind": "journey",
        **journey,
        "selector": selector,
        "mode": "attached",
        "argv": argv,
    }
    snapshot = receipt.get("verificationSnapshot") or {}
    item["runId"] = run_id
    item["snapshotId"] = snapshot.get("snapshotId")
    item["scopePaths"] = receipt.get("paths", [])
    data = execute(root, item, dry_run)
    ok = execution_ok(data, dry_run)
    blockers = run_completion_blockers(receipt)
    completion_ready = False
    if not dry_run:
        result = receipt.get("result")
        if result is None:
            result = {}
        if not isinstance(result, dict):
            raise HarnessError("RUN_RECEIPT_INVALID", f"Run result slot is invalid: {receipt_path}")
        result["journey"] = {
            "ok": ok,
            "snapshotId": snapshot.get("snapshotId"),
            "sessionId": session_id,
            "pipe": pipe,
            "selector": selector,
            "path": journey["path"],
            "execution": _persisted_execution_result(data),
        }
        receipt["result"] = result
        blockers = apply_run_completion_gate(receipt)
        completion_ready = receipt["completionReady"]
        _write_run_receipt(receipt_path, receipt)

    data = dict(data)
    data["runId"] = run_id
    data["sessionId"] = session_id
    data["pipe"] = pipe
    data["completionReady"] = completion_ready
    data["completionBlockers"] = blockers
    return envelope(
        "journey",
        root,
        ok=ok,
        data=data,
        evidence=[{"kind": "lanista-scenario", "path": journey["path"]}],
    )

def dispatch(ns: argparse.Namespace) -> dict[str, Any]:
    root = resolve_root(getattr(ns, "root", None))
    command = ns.command
    if not getattr(ns, "map", None) and not os.environ.get("COLOSSEUM_MAP"):
        ns.map = str(root / "tools" / "colosseum-harness" / "intelligence" / "colosseum-map.json")
    if command == "doctor":
        snapshot = repo_snapshot(root)
        data = doctor(root, getattr(ns, "map", None), snapshot=snapshot, build_dir=getattr(ns, "build_dir", None))
        return envelope(command, root, data=data, snapshot=snapshot)
    if command == "prepare":
        data = prepare(root, targets=ns.target, selectors=ns.test, paths=ns.path,
                       map_path=getattr(ns, "map", None), build_dir=getattr(ns, "build_dir", None), dry_run=ns.dry_run)
        return envelope(command, root, ok=ns.dry_run or data["prepared"], data=data)
    if command == "build":
        argv = ["cmd.exe", "/d", "/c", "dev.bat", "--build-only"]
        directory = (root / os.environ.get("COLOSSEUM_DEV_BUILD_DIR", "native/build-msvc")).resolve()
        data = {"command": argv, "dryRun": ns.dry_run, "buildDirectory": str(directory)}
        if (directory / "CMakeCache.txt").is_file() or (directory / "CTestTestfile.cmake").is_file():
            validate_build(root, directory)
        if ns.dry_run:
            return envelope(command, root, data=data)
        if os.name != "nt":
            raise HarnessError("WINDOWS_REQUIRED", "This command builds the Windows desktop app. Run it on the Windows host.")
        log = root / "artifacts" / "harness-checks" / f"windows-dev-build-{uuid.uuid4().hex}.log"
        log.parent.mkdir(parents=True, exist_ok=True)
        with log.open("wb") as stream:
            result = subprocess.run(argv, cwd=root, stdout=stream, stderr=subprocess.STDOUT, check=False)
        data.update(log=str(log), exitCode=result.returncode)
        return envelope(command, root, ok=result.returncode == 0, data=data)
    if command == "edit-check":
        data = edit_check(root, getattr(ns, "map", None), ns.session, ns.files)
        return envelope(command, root, ok=True, data=data,
                        warnings=[data["reason"]] if data["failOpen"] else [], snapshot=repo_identity(root))
    if command == "completion":
        receipt = load_run_receipt(_run_receipt_path(root, ns.run_id))
        if receipt.get("runId") != ns.run_id or receipt.get("repo", {}).get("root") != str(root.resolve()):
            raise HarnessError("RUN_RECEIPT_INVALID", "Run identity mismatch.")
        blockers = run_completion_blockers(receipt)
        data = {"runId": ns.run_id, "completionReady": not blockers,
                "completionBlockers": blockers,
                "completionLevel": receipt.get("evidenceLevel", "runtime") if not blockers else None}
        if getattr(ns, "proof", False):
            from harness.proof_report import build_proof_report
            data["proofReport"] = build_proof_report(root, receipt)
        return envelope(command, root, data=data, ok=not blockers)
    if command == "status":
        snapshot = repo_snapshot(root)
        tracked = [row for row in snapshot["dirty"] if not row.startswith("??")]
        untracked = [row for row in snapshot["dirty"] if row.startswith("??")]
        freshness = None
        warnings: list[str] = []
        evidence: list[dict[str, Any]] = [{"kind": "git", "source": "live checkout"}]
        if getattr(ns, "map", None) or os.environ.get("COLOSSEUM_MAP"):
            map_path, doc = load_map(getattr(ns, "map", None))
            freshness = map_freshness(root, doc)
            evidence.append({
                "kind": "map",
                "path": str(map_path),
                "freshness": freshness,
            })
            if freshness.get("state") not in ("FRESH", "SECTION_DRIFT"):
                warnings.append(
                    "Intelligence map is non-authoritative: "
                    f"freshness={freshness.get('state')}."
                )
        return envelope(
            command, root,
            data={
                "state": "observed",
                "dirtyKnown": snapshot.get("dirtyKnown", True),
                "dirtyCount": len(snapshot["dirty"]) if snapshot.get("dirtyKnown", True) else None,
                "trackedChangeCount": len(tracked) if snapshot.get("dirtyKnown", True) else None,
                "untrackedChangeCount": len(untracked) if snapshot.get("dirtyKnown", True) else None,
                "mapFreshness": freshness,
            },
            warnings=warnings,
            evidence=evidence,
        )
    if command == "inspect":
        map_path, doc = load_map(getattr(ns, "map", None))
        current_head = repo_snapshot(root)["head"]
        freshness = map_freshness(root, doc)
        match = inspect_map(
            doc,
            ns.target,
            current_head=current_head,
            freshness_state=str(freshness.get("state")),
        )
        warnings = []
        if freshness.get("state") not in ("FRESH", "SECTION_DRIFT"):
            warnings.append(
                "Intelligence map is non-authoritative: "
                f"freshness={freshness.get('state')}; returned mappings are historical context."
            )
        return envelope(
            command, root,
            data={
                "target": ns.target,
                "map": str(map_path),
                "freshness": freshness,
                **match,
            },
            warnings=warnings,
            evidence=[{
                "kind": "map",
                "path": str(map_path),
                "basisHead": match.get("basis_head"),
                "currentHead": current_head,
                "freshness": freshness,
            }],
        )
    if command == "context-for-task":
        read_only = getattr(ns, "read_only", False)
        if read_only and getattr(ns, "record_run", False):
            raise HarnessError("READ_ONLY_OPERATION", "--read-only cannot create a run receipt.")
        try:
            data = context_for_task(
                root, getattr(ns, "map", None), ns.task,
                paths=getattr(ns, "paths", None), domain=getattr(ns, "domain", None),
                preflight_root=getattr(ns, "preflight_root", None),
            )
            data["routingResolved"] = True
        except HarnessError as exc:
            # Asking about a new, explicit file satisfies consultation, without
            # pretending the map knows its owner or its required verification.
            if (exc.code != "DOMAIN_UNRESOLVED" or read_only
                    or not getattr(ns, "session", None) or not getattr(ns, "paths", None)):
                raise
            selected_map, document = load_map(getattr(ns, "map", None))
            data = {
                "task": ns.task, "map": str(selected_map),
                "freshness": map_freshness(root, document), "domains": [],
                "routingResolved": False, "authoritative": False, "verification": [],
                "unresolvedPaths": list(ns.paths), "activeArcs": [],
                "knownConstraints": ["Unmapped explicit scope: inspect source directly and add appropriate checks."],
                "degradations": [{"code": exc.code, "message": exc.message}],
            }
        if getattr(ns, "record_run", False):
            requested_paths = getattr(ns, "paths", None)
            if not requested_paths:
                raise HarnessError(
                    "RUN_SCOPE_REQUIRED",
                    "--record-run requires at least one explicit --path.",
                )
            inventory = Discovery(root)
            plan, run_warnings = verify_plan(
                root,
                getattr(ns, "map", None),
                paths=requested_paths,
                inventory=inventory,
            )
            selected_checks = [
                {
                    "selector": item.get("selector"),
                    "kind": item.get("kind"),
                    "name": item.get("name"),
                    "selectedTests": item.get("selectedTests", []),
                }
                for item in plan
            ]
            selected_journeys: list[dict[str, Any]] = []
            seen_journeys: set[str] = set()
            for verification_item in (data.get("verification", []) if getattr(ns, "evidence_level", "runtime") == "runtime" else []):
                if not isinstance(verification_item, dict) or verification_item.get("kind") != "journey":
                    continue
                selector = verification_item.get("selector")
                if not isinstance(selector, str) or selector.casefold() in seen_journeys:
                    continue
                resolved_journey = resolve_journey(root, selector)
                seen_journeys.add(selector.casefold())
                selected_journeys.append({
                    "selector": selector,
                    "name": resolved_journey["name"],
                    "path": resolved_journey["path"],
                })
            journey_choice = getattr(ns, "journey", None)
            if journey_choice:
                needle = journey_choice.strip().lower().replace("\\", "/")
                matches = [
                    item for item in selected_journeys
                    if needle in {
                        str(item.get("name", "")).lower(),
                        str(item.get("path", "")).lower(),
                    }
                ]
                if len(matches) != 1:
                    raise HarnessError(
                        "JOURNEY_SELECTION_INVALID",
                        "--journey must name one of the candidate journeys for this scope.",
                        {
                            "journey": journey_choice,
                            "candidates": [
                                {"name": item.get("name"), "path": item.get("path")}
                                for item in selected_journeys
                            ],
                            "nextActions": [
                                "Re-run --record-run with --journey <name> from the candidates.",
                            ],
                        },
                    )
                selected_journeys = [matches[0]]
            elif len(selected_journeys) > 1:
                raise HarnessError(
                    "JOURNEY_SELECTION_REQUIRED",
                    "--record-run found multiple candidate journeys; choose one explicitly.",
                    {
                        "candidates": [
                            {"name": item.get("name"), "path": item.get("path")}
                            for item in selected_journeys
                        ],
                        "nextActions": [
                            "Re-run --record-run with --journey <name> from the candidates.",
                            "Exactly one candidate is frozen per receipt by design.",
                        ],
                    },
                )
            receipt, receipt_path = create_run_receipt(
                root,
                ns.task,
                requested_paths,
                data["map"],
                selected_checks,
                run_warnings,
                selected_journeys=selected_journeys,
                evidence_level=getattr(ns, "evidence_level", "runtime"),
                inventory=inventory,
            )
            data["runId"] = receipt["runId"]
            data["receiptPath"] = str(receipt_path)
            data["frozenJourneys"] = selected_journeys
        data["readOnly"] = read_only
        if getattr(ns, "session", None) and not read_only:
            data["consultation"] = record_consultation(root, data, ns.session, getattr(ns, "paths", None))
        return envelope(
            command,
            root,
            data=data,
            evidence=[{
                "kind": "map-context",
                "path": data.get("map"),
                "freshness": data.get("freshness"),
                "domains": [item.get("id") for item in data.get("domains", [])],
            }],
        )
    if command == "bind-session":
        receipt, receipt_path = bind_run_session(root, ns.run_id, ns.session)
        return envelope(
            command,
            root,
            data={
                "runId": receipt["runId"],
                "receiptPath": str(receipt_path),
                "runtime": receipt["runtime"],
                "completionReady": receipt["completionReady"],
            },
            evidence=[{
                "kind": "lanista-session-manifest",
                "path": receipt["runtime"]["manifestPath"],
            }],
        )
    if command in {"test", "check"}:
        inventory = Discovery(root, getattr(ns, "build_dir", None), getattr(ns, "desktop", False))
        try:
            item = resolve_test(root, ns.selector, inventory=inventory)
        except HarnessError as exc:
            if command != "test" or not exc.code.startswith(("TEST_REGISTRY_", "BUILD_", "TEST_NOT_REGISTERED_")):
                raise
            item = blocked_check(ns.selector, exc)
        if command == "check" and item.get("kind") != "runtime":
            raise HarnessError("RUNTIME_CHECK_REQUIRED", "check selects only tests/runtime/check_*.py")
        data = execute(root, item, ns.dry_run)
        ok = execution_ok(data, ns.dry_run)
        return envelope(
            command, root, ok=ok, data=data,
            evidence=[{
                "kind": "test-resolution",
                "path": item["path"],
                "registration": item.get("registration"),
                "selectedTests": item.get("selectedTests", []),
            }],
        )
    if command == "capture":
        return envelope(command, root, data=inspect_capture(root, ns.capture, at=ns.at, find=ns.find, source=ns.source))
    if command == "journeys":
        journeys = discover_journeys(root)
        invalid = [item for item in journeys if not item.get("valid", True)]
        warnings = []
        if invalid:
            warnings.append(
                f"{len(invalid)} scenario file(s) are invalid; valid scenarios remain discoverable."
            )
        return envelope(
            command, root,
            data={
                "count": len(journeys),
                "validCount": len(journeys) - len(invalid),
                "invalidCount": len(invalid),
                "journeys": journeys,
            },
            warnings=warnings,
            evidence=[{
                "kind": "lanista-scenarios",
                "path": "tests/lanista_scenarios",
            }],
        )
    if command == "journey":
        run_id = getattr(ns, "run_id", None)
        if run_id is not None:
            if ns.selector is not None or ns.pipe is not None or ns.seed is not None or ns.ready_ms is not None or ns.drive:
                raise HarnessError(
                    "RUN_JOURNEY_SCOPE_FIXED",
                    "--run-id uses the frozen journey and bound pipe in run.json; do not pass selector/session overrides.",
                )
            return journey_run_receipt(root, run_id, dry_run=ns.dry_run)
        if ns.selector is None:
            raise HarnessError(
                "JOURNEY_SELECTOR_REQUIRED",
                "journey requires a selector unless --run-id supplies a frozen journey.",
            )
        journey = resolve_journey(root, ns.selector)
        argv = journey_argv(
            root, journey, mode=ns.mode, drive=ns.drive,
            seed=ns.seed, ready_ms=ns.ready_ms, pipe=ns.pipe,
        )
        item = {
            "kind": "journey",
            **journey,
            "mode": ns.mode,
            "argv": argv,
        }
        data = execute(root, item, ns.dry_run)
        warnings = []
        if journey["usesDriveCommands"] and ns.mode == "session" and not ns.drive:
            warnings.append(
                "Scenario contains Drive-gated commands; --drive may be "
                "required or deliberately omitted by the scenario."
            )
        ok = execution_ok(data, ns.dry_run)
        return envelope(
            command, root, ok=ok, data=data, warnings=warnings,
            evidence=[{"kind": "lanista-scenario", "path": journey["path"]}],
        )
    if command == "verify-runtime":
        data = runtime_review(root, ns.base, dry_run=ns.dry_run,
                              build_dir=ns.build_dir, desktop=ns.desktop)
        return envelope(command, root, data=data)
    if command == "verify":
        run_id = getattr(ns, "run_id", None)
        requested_paths = getattr(ns, "paths", None)
        if run_id is not None:
            if requested_paths is not None:
                raise HarnessError(
                    "RUN_VERIFY_SCOPE_FIXED",
                    "--run-id uses the verification scope frozen in run.json; do not pass --path.",
                )
            return verify_run_receipt(root, run_id, dry_run=ns.dry_run,
                                      build_dir=getattr(ns, "build_dir", None), desktop=getattr(ns, "desktop", False))
        snapshot = repo_snapshot(root)
        if requested_paths is None and snapshot.get("dirtyKnown") is False:
            raise HarnessError("SOURCE_DIFF_UNAVAILABLE", "Source archives require explicit --path values for verification.")
        inventory = Discovery(root, getattr(ns, "build_dir", None), getattr(ns, "desktop", False))
        metadata = {}
        plan, warnings = verify_plan(root, getattr(ns, "map", None), paths=requested_paths,
                                     inventory=inventory, snapshot=snapshot, metadata=metadata)
        changed_paths = (normalize_repo_paths(requested_paths, "verification path")
                         if requested_paths is not None else dirty_paths(snapshot))
        map_freshness_data = metadata.get("mapFreshness")
        scope = {
            "kind": "explicit-paths" if requested_paths is not None else "dirty-tree",
            "paths": changed_paths,
        }
        if not plan:
            return envelope(
                command,
                root,
                ok=False,
                data={
                    "dryRun": ns.dry_run,
                    "scope": scope,
                    "mapFreshness": map_freshness_data,
                    "completionReady": False,
                    "selectedChecks": [],
                    "checks": [],
                },
                warnings=warnings,
                evidence=[{"kind": "verification-scope", **scope}],
                snapshot=snapshot,
                error={
                    "code": "NO_VERIFICATION_SURFACE",
                    "message": "No executable verification surface could be inferred safely.",
                    "details": {
                        "changedPaths": changed_paths,
                        "nextActions": [
                            "Inspect the changed area and choose an existing test explicitly.",
                            "Add a focused verification surface before claiming verification.",
                            "Refresh the intelligence map if the changed owner is missing.",
                        ],
                    },
                },
            )
        selected = [
            {
                "selector": item.get("selector"),
                "kind": item.get("kind"),
                "name": item.get("name"),
                "selectedTests": item.get("selectedTests", []),
                "selectionReasons": item.get("selectionReasons", []),
                "argv": item.get("argv", []),
            }
            for item in plan
        ]
        results = []
        ok = True
        for item in plan:
            item["scopePaths"] = changed_paths
            data = execute(root, item, ns.dry_run)
            results.append(data)
            ok = ok and execution_ok(data, ns.dry_run)

        # Only a run receipt binds the whole verification batch to one source snapshot.
        completion_ready = False
        return envelope(
            command, root, ok=ok,
            data={
                "dryRun": ns.dry_run,
                "scope": scope,
                "mapFreshness": map_freshness_data,
                "completionReady": completion_ready,
                "completionLevel": None,
                "completionBlockers": [{"code": "RUN_RECEIPT_REQUIRED", "message": "Record and verify a scoped run before claiming completion."}],
                "selectedChecks": selected,
                "checks": results,
                "blockers": blocker_groups(results),
            },
            warnings=warnings,
            evidence=[{"kind": "verification-scope", **scope}],
            snapshot=snapshot,
        )
    raise HarnessError("UNKNOWN_COMMAND", f"Unknown command: {command}")

def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    json_requested = "--json" in argv
    root_hint = option_value(argv, "--root")
    commands = {"status", "doctor", "build", "prepare", "check", "edit-check", "completion", "bind-session", "inspect", "context-for-task", "test", "journeys", "journey", "verify", "verify-runtime"}
    command = next((arg for arg in argv if arg in commands), "unknown")
    try:
        ns = build_parser().parse_args(argv)
        payload = dispatch(ns)
    except HarnessError as exc:
        try:
            root = resolve_root(root_hint)
            repo = repo_snapshot(root)
        except Exception:
            repo = {"root": root_hint, "head": None, "branch": None, "dirty": []}
        payload = {
            "ok": False,
            "command": command,
            "repo": repo,
            "data": {},
            "evidence": [],
            "warnings": [],
            "error": error_data(exc) if isinstance(exc.details, (dict, type(None))) else {
                "code": exc.code, "message": exc.message, "details": exc.details,
            },
        }
    emit(payload, json_requested)
    return 0 if payload["ok"] else 2

if __name__ == "__main__":
    raise SystemExit(main())
