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

from harness.captures import print_capture
from harness.proven import print_proven

def add_common(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--root", default=argparse.SUPPRESS)
    parser.add_argument("--map", default=argparse.SUPPRESS)
    parser.add_argument("--preflight-root", dest="preflight_root", default=argparse.SUPPRESS)
    parser.add_argument("--json", action="store_true", default=argparse.SUPPRESS)

def add_execution_mode(parser: argparse.ArgumentParser) -> None:
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--dry-run", dest="dry_run", action="store_true")
    group.add_argument("--run", dest="dry_run", action="store_false")
    parser.set_defaults(dry_run=True)

def build_parser() -> argparse.ArgumentParser:
    common = argparse.ArgumentParser(add_help=False, argument_default=argparse.SUPPRESS)
    add_common(common)
    parser = argparse.ArgumentParser(prog="colosseum-harness", parents=[common])
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("status", parents=[common], add_help=True)
    doctor = sub.add_parser("doctor", parents=[common], add_help=True)
    doctor.add_argument("--build-dir")
    build = sub.add_parser("build", parents=[common], help="Build the Windows desktop app through dev.bat.")
    add_execution_mode(build)
    prepare = sub.add_parser("prepare", parents=[common], help="Build only explicitly selected targets in a configured tree.")
    preparation_scope = prepare.add_mutually_exclusive_group(required=True)
    preparation_scope.add_argument("--path", action="append", default=[], help="Select native targets from a repo-relative verification path. Repeat as needed.")
    preparation_scope.add_argument("--test", action="append", default=[], help="Exact CTest selector. Repeat as needed.")
    preparation_scope.add_argument("--target", action="append", default=[], help="Exact configured CMake target. Repeat as needed.")
    prepare.add_argument("--build-dir")
    add_execution_mode(prepare)
    guard = sub.add_parser("edit-check", parents=[common], add_help=True)
    guard.add_argument("--session", required=True)
    guard.add_argument("--files", nargs="*", default=[])
    complete = sub.add_parser("completion", parents=[common], add_help=True)
    complete.add_argument("--run-id", required=True)
    complete.add_argument("--proof", action="store_true", help="Include a run-bound check proof report.")
    inspect_p = sub.add_parser("inspect", parents=[common], add_help=True)
    inspect_p.add_argument("target")

    context_p = sub.add_parser("context-for-task", parents=[common], add_help=True)
    context_p.add_argument("task")
    context_p.add_argument("--path", dest="paths", action="append")
    context_p.add_argument("--domain")
    context_p.add_argument("--record-run", action="store_true")
    context_p.add_argument("--session")
    context_p.add_argument("--read-only", action="store_true")
    context_p.add_argument("--evidence-level", choices=("static", "runtime"), default="runtime")
    context_p.add_argument(
        "--journey",
        dest="journey",
        help=(
            "Freeze exactly this Lanista journey when --record-run finds several "
            "candidates; must match one candidate's name or scenario path."
        ),
    )

    bind_p = sub.add_parser("bind-session", parents=[common], add_help=True)
    bind_p.add_argument("--run-id", required=True)
    bind_p.add_argument("--session", required=True)

    test_p = sub.add_parser("test", parents=[common], add_help=True)
    test_p.add_argument("selector")
    add_execution_mode(test_p)
    test_p.add_argument("--build-dir")
    test_p.add_argument("--desktop", action="store_true")
    check_p = sub.add_parser("check", parents=[common], add_help=True)
    check_p.add_argument("selector")
    add_execution_mode(check_p)
    check_p.set_defaults(dry_run=False)
    check_p.add_argument("--build-dir")
    check_p.add_argument("--desktop", action="store_true")

    sub.add_parser("journeys", parents=[common], add_help=True)
    capture_p = sub.add_parser("capture", parents=[common], help="Look up a saved Developer Tools capture by ID.")
    capture_p.add_argument("capture", help="Capture ID or part of it, a path to any of its files, or 'latest'.")
    capture_p.add_argument("--at", metavar="X,Y", help="Elements under this screenshot pixel, smallest first.")
    capture_p.add_argument("--find", metavar="TEXT", help="Elements whose component, name or source file contains TEXT.")
    capture_p.add_argument("--source", metavar="PATH", help="Whether a source file changed since the capture.")
    journey_p = sub.add_parser("journey", parents=[common], add_help=True)
    journey_p.add_argument("selector", nargs="?")
    journey_p.add_argument("--run-id")
    journey_p.add_argument("--mode", choices=("session", "attached"), default="session")
    journey_p.add_argument("--drive", action="store_true")
    journey_p.add_argument("--seed")
    journey_p.add_argument("--ready-ms", type=int)
    journey_p.add_argument("--pipe")
    add_execution_mode(journey_p)

    verify_p = sub.add_parser("verify", parents=[common], add_help=True)
    verify_p.add_argument("--path", dest="paths", action="append")
    verify_p.add_argument("--run-id")
    add_execution_mode(verify_p)
    verify_p.add_argument("--build-dir")
    verify_p.add_argument("--desktop", action="store_true")
    review = sub.add_parser("verify-runtime", parents=[common],
                            help="Prove committed Windows application changes through Developer Edition and Lanista.")
    review.add_argument("--base", required=True, help="Base ref or commit for the changed source paths.")
    review.add_argument("--build-dir")
    review.add_argument("--desktop", action="store_true")
    add_execution_mode(review)
    return parser

def command_text(argv: Any) -> str:
    if not isinstance(argv, list):
        return ""
    return subprocess.list2cmdline([str(value) for value in argv])

def runner_summary_line(stdout: str) -> str:
    """Last self-reported pass/fail summary line from a test runner (CTest-style)."""
    summary = ""
    for line in stdout.splitlines():
        stripped = line.strip()
        if "% tests passed" in stripped or stripped.startswith("The following tests FAILED"):
            summary = stripped
    return summary[:200]

def emit_proof_report(report: dict[str, Any], *, stream: Any) -> None:
    for check in report["checks"]:
        print(f"{check['status']}: {check['selector']} - {check['reason']}", file=stream)
    print(report["summary"], file=stream)


def emit_blockers(blockers: list[dict[str, Any]], *, stream: Any) -> None:
    for row in blockers:
        count = row["count"]
        suffix = f" ({count} checks)" if count > 1 else ""
        print(f"blocker {row['code']}{suffix}: {row['message']}", file=stream)
        selectors = row.get("selectors", [])
        if len(selectors) > 1:
            sample = ", ".join(selectors[:3])
            extra = f" and {len(selectors) - 3} more" if len(selectors) > 3 else ""
            print(f"  {sample}{extra}", file=stream)
        for action in row.get("nextActions", []):
            print(f"  next: {action}", file=stream)


def emit_verify(payload: dict[str, Any], data: dict[str, Any]) -> None:
    results = data["checks"]
    plan = data.get("dryRun") is True
    ready = [item for item in results if item.get("status") == ("PLANNED" if plan else "PASSED")]
    noun = "runnable" if plan else "passed"
    state = "PLAN" if plan else "RESULT"
    print(f"verify: {state} ({len(results)} checks, {len(ready)} {noun}, {len(results) - len(ready)} incomplete)")
    if not results and "error" in payload:
        print(payload["error"]["message"], file=sys.stderr)
        for action in payload["error"].get("details", {}).get("nextActions", []):
            print(f"next: {action}", file=sys.stderr)
    for item in ready:
        print(f"  {item.get('selector') or item.get('name')} [{item.get('kind')}]")
    for item in results:
        if route := item.get("routing"):
            print(f"  {item.get('name')} ran on {route['destination']} {route.get('reason', '')}".rstrip())
    emit_blockers(data.get("blockers", []), stream=sys.stderr)
    for warning in payload.get("warnings", []):
        print(f"warning: {warning}", file=sys.stderr)


def emit(payload: dict[str, Any], json_mode: bool) -> None:
    if json_mode:
        # Machine mode stays ASCII-safe so Windows pipes cannot turn valid UTF-8
        # words into replacement characters such as "facade".
        print(json.dumps(payload, indent=2, ensure_ascii=True))
        return

    command = str(payload.get("command", "unknown"))
    repo = payload.get("repo", {}) if isinstance(payload.get("repo"), dict) else {}
    data = payload.get("data", {}) if isinstance(payload.get("data"), dict) else {}

    if command in {"build", "prepare"} and "command" in data:
        print(command_text(data["command"]))
        if "configureLog" in data:
            print(f"Configure log at {data['configureLog']}")
        if "log" in data:
            print(f"Build log at {data['log']}")
        if command == "build":
            if "exitCode" in data:
                print(f"Windows build exit code {data['exitCode']}.")
            return
        if payload.get("ok"):
            print("prepare: PLAN" if data["dryRun"] else "prepare: BUILT (verification pending)")
            if data.get("targetResolution") == "after-configure":
                print(f"Build directory {data['buildDirectory']}. Configure with BUILD_TESTING=ON before resolving {len(data['tests'])} CTest selectors.")
            emit_blockers(data.get("blockers", []), stream=sys.stdout)
            return

    if command in {"test", "check"} and (route := data.get("routing")):
        print(f"route: {route['destination']} {route.get('reason', '')}".rstrip())
    if command == "verify" and "checks" in data:
        emit_verify(payload, data)
        return

    if not payload.get("ok"):
        error = payload.get("error", {}) if isinstance(payload.get("error"), dict) else {}
        if command in {"test", "check", "prepare"} and isinstance(data.get("error"), dict):
            error = data["error"]
        if command in {"test", "check"} and data.get("status"):
            print(f"status: {data['status']}", file=sys.stderr)
        print(
            f"{command}: {error.get('code', 'ERROR')}: {error.get('message', '')}",
            file=sys.stderr,
        )
        details = error.get("details")
        if isinstance(details, dict):
            for path in details.get("uncoveredPaths", []):
                print(f"  no runtime journey: {path}", file=sys.stderr)
            suggestions = details.get("suggestions", [])
            if suggestions:
                print("suggestions:", file=sys.stderr)
                for item in suggestions:
                    if isinstance(item, dict):
                        print(f"  {item.get('target')} [{item.get('domain')}]", file=sys.stderr)
            next_actions = details.get("nextActions", [])
            if next_actions:
                print("next:", file=sys.stderr)
                for action in next_actions:
                    print(f"  {action}", file=sys.stderr)
        if command == "completion" and "proofReport" in data:
            print(f"completionReady: {data.get('completionReady')}", file=sys.stderr)
            print(f"level: {data.get('completionLevel')}", file=sys.stderr)
            for blocker in data.get("completionBlockers", []):
                print(f"blocker: {blocker.get('code')}", file=sys.stderr)
            emit_proof_report(data["proofReport"], stream=sys.stderr)
        return

    state = "PREREQUISITES MISSING" if command == "doctor" and data.get("blockers") else "OK"
    print(f"{command}: {state}")
    if command == "verify-runtime":
        print(f"{data['status']}: {len(data['paths'])} changed runtime paths, {len(data['journeys'])} Lanista journeys")
        for journey in data["journeys"]:
            print(f"  {journey['path']}")
    elif command == "edit-check":
        print(f"{data.get('status')}: {data.get('reason')}")
        print(f"allowed: {data.get('allowed')} (fail-open: {data.get('failOpen')})")
    elif command == "doctor":
        print(f"map: {data.get('map', {}).get('state')}")
        tests = data.get("tests", {})
        print(f"configured tests: {tests.get('configuredCount', 0)} ({tests.get('runnableCount', 0)} runnable)")
        print(f"repo: {repo.get('root')} ({repo.get('branch')} {repo.get('head')})")
        if directory := data.get("build", {}).get("directory"):
            print(f"build: {directory}")
        emit_blockers(data.get("blockers", []), stream=sys.stdout)
        if actions := data.get("nextActions"):
            print(f"next: {actions[0]}")
    elif command == "completion":
        print(f"completionReady: {data.get('completionReady')}")
        print(f"level: {data.get('completionLevel')}")
        for blocker in data.get("completionBlockers", []):
            print(f"blocker: {blocker.get('code')}")
        if "proofReport" in data:
            emit_proof_report(data["proofReport"], stream=sys.stdout)
    elif command == "status":
        print(f"repo: {repo.get('root')}")
        print(f"branch: {repo.get('branch')}")
        print(f"head: {repo.get('head')}")
        dirty = repo.get("dirty", [])
        print(f"dirty: {len(dirty)}" if repo.get("dirtyKnown", True) else "dirty: unknown (source archive; use explicit paths)")
        for row in dirty:
            print(f"  {row}")
    elif command == "inspect":
        match = data.get("match", {}) if isinstance(data.get("match"), dict) else {}
        candidates = data.get("candidates", [])
        if candidates:
            print(f"target: {data.get('target')} ({match.get('kind')})")
            for item in candidates:
                if not isinstance(item, dict):
                    continue
                domain = item.get("domain", {}) if isinstance(item.get("domain"), dict) else {}
                evidence = item.get("evidence", [])
                evidence_text = ", ".join(
                    f"{ev.get('kind')}:{ev.get('path', ev.get('value', ''))}"
                    for ev in evidence if isinstance(ev, dict)
                )
                print(
                    f"  {item.get('rank')}. {domain.get('id')} "
                    f"score={item.get('score')} [{evidence_text}]"
                )
        else:
            domain = data.get("domain", {}) if isinstance(data.get("domain"), dict) else {}
            print(f"domain: {domain.get('id')} - {domain.get('display_name')}")
            if domain.get("feature_status"):
                print(f"status: {domain.get('feature_status')}")
            owners = domain.get("owners", [])
            if owners:
                print("owners:")
                for owner in owners:
                    if isinstance(owner, dict):
                        print(
                            f"  {owner.get('name')}: {owner.get('path')} "
                            f"({owner.get('confidence')})"
                        )
            surfaces = [
                item.get("name")
                for item in domain.get("ctests", [])
                if isinstance(item, dict) and item.get("name")
            ]
            surfaces.extend(
                item for item in domain.get("checks", [])
                if isinstance(item, str)
            )
            if surfaces:
                print("verify:")
                for surface in surfaces:
                    print(f"  {surface}")
    elif command == "context-for-task":
        freshness = data.get("freshness", {}) if isinstance(data.get("freshness"), dict) else {}
        print(f"freshness: {freshness.get('state')}")
        for domain in data.get("domains", []):
            if isinstance(domain, dict):
                print(f"domain: {domain.get('id')} - {domain.get('displayName')}")
        for arc in data.get("activeArcs", []):
            if isinstance(arc, dict):
                print(f"arc: {arc.get('id')} -> {arc.get('path')}")
        print(f"verification: {len(data.get('verification', []))}")
        for journey in data.get("frozenJourneys", []):
            if isinstance(journey, dict):
                print(f"frozen journey: {journey.get('name')} ({journey.get('path')})")
        print_proven(data.get("provenResults", []))
        for item in data.get("degradations", []):
            if item.get("code") == "PROVEN_RESULTS_INVALID":
                print(f"warning: {item.get('note')}", file=sys.stderr)
    elif command in {"test", "check"}:
        print(f"selected: {', '.join(data.get('selectedTests', []))}")
        print(f"kind: {data.get('kind')}")
        print(f"dry-run: {data.get('dryRun')}")
        print(f"runnable: {data.get('canRun', True)}")
        for reason in data.get("selectionReasons", []):
            if isinstance(reason, dict):
                print(f"why: {reason.get('because')}")
        print(f"command: {command_text(data.get('argv'))}")
        if data.get("dryRun") is False and "exitCode" in data:
            exit_code = data.get("exitCode")
            outcome = data.get("status") or ("passed" if exit_code == 0 else "failed")
            print(f"result: exit={exit_code} ({outcome})")
            summary = runner_summary_line(str(data.get("stdout") or ""))
            if summary:
                print(f"summary: {summary}")
    elif command == "capture":
        print_capture(data)
    elif command == "journeys":
        print(
            f"journeys: {data.get('count')} "
            f"(valid={data.get('validCount')}, invalid={data.get('invalidCount')})"
        )
        for item in data.get("journeys", []):
            if not isinstance(item, dict):
                continue
            if item.get("valid", True):
                print(f"  {item.get('name')}")
            else:
                error = item.get("error", {}) if isinstance(item.get("error"), dict) else {}
                print(f"  {item.get('name')} [invalid: {error.get('code', 'SCENARIO_INVALID')}]")
    elif command == "journey":
        print(f"journey: {data.get('name')}")
        print(f"dry-run: {data.get('dryRun')}")
        print(f"command: {command_text(data.get('argv'))}")

    for warning in payload.get("warnings", []):
        print(f"warning: {warning}", file=sys.stderr)

def option_value(argv: list[str], flag: str) -> str | None:
    for index, value in enumerate(argv):
        if value == flag and index + 1 < len(argv):
            return argv[index + 1]
    return None
