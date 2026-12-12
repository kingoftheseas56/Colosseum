"""Read-only, opt-in reporting of run-bound check evidence.

The completion gate owns its verdict. This module deliberately makes narrower
claims than the gate when test semantics or individual case execution are unknown.
It never accepts an external list of passed checks and never runs a check.
"""
from __future__ import annotations

from datetime import datetime
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

from . import evidence, verification
from .check_evidence import explain_checks
from .repo import HarnessError

_IDENTITY = ("selector", "kind", "name", "path", "selectedTests")
_NOT_RUN = {"CANDIDATE", "PLANNED", "BLOCKED", "SKIPPED", "INCOMPLETE"}
_VINYL_CASE = "test_onlinePlayUsesOnlyAdmittedExactSongsAndPreservesAlbumFallback"


def _object(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _path(root: Path, value: str) -> Path:
    return (root / value).resolve()


def _inputs(root: Path, actual: dict[str, Any]) -> dict[Path, dict[str, Any]]:
    return {_path(root, row["path"]): row for row in actual["inputSource"]}


def _logs(root: Path, actual: dict[str, Any]) -> dict[str, Path]:
    """Accept only the producer's preserved check artifact directory."""
    files = actual.get("evidenceFiles", [])
    if not evidence._execution_artifacts_valid(actual):
        raise ValueError("Preserved execution files are missing or changed.")
    paths = {row["kind"]: Path(row["path"]).resolve() for row in files}
    if len(paths) != len(files):
        raise ValueError("Duplicate evidence stream.")
    directory = paths["stdout"].parent
    if (directory.parent != (root / "artifacts/harness-checks").resolve()
            or not re.fullmatch(r"check_[0-9a-f]{32}", directory.name)
            or any(path.parent != directory for path in paths.values())
            or paths["stdout"].name != "stdout.txt"
            or paths["stderr"].name != "stderr.txt"):
        raise ValueError("Evidence is not from this checkout's check directory.")
    for row in files:
        kind = row["kind"]
        if kind in ("stdout", "stderr") and (
                actual.get(f"{kind}Sha256") != row["sha256"]
                or actual.get(f"{kind}Bytes") != row["bytes"]):
            raise ValueError("Persisted stream identity does not match its artifact.")
    return paths


def _resolved_item(root: Path, selector: str, actual: dict[str, Any]) -> dict[str, Any]:
    argv = actual["argv"]
    configuration = None
    if actual.get("kind") == "runtime":
        build_dir = argv[argv.index("--build-dir") + 1] if "--build-dir" in argv else None
    elif actual.get("kind") == "ctest":
        build = actual.get("executionBuild") or {}
        build_dir = build.get("buildDirectory")
        configuration = build.get("configuration")
        if not verification.ctest_identity_is_current(root, build):
            raise ValueError("Recorded CTest build no longer belongs to this checkout or has changed.")
    else:
        build_dir = None
    inventory = verification.Discovery(root, build_dir=build_dir, desktop="--desktop" in argv,
                                       configuration=configuration)
    return verification.resolve_test(root, selector, inventory=inventory)


def _bound(root: Path, receipt: dict[str, Any], expected: dict[str, Any],
           actual: dict[str, Any]) -> tuple[dict[Path, dict[str, Any]], dict[str, Path]]:
    """Require the existing evidence checks plus the available producer identities."""
    started = datetime.fromisoformat(actual["startedAt"])
    frozen_at = datetime.fromisoformat(receipt["verificationSnapshot"]["createdAt"])
    if started < frozen_at:
        raise ValueError("Recorded execution predates the verification snapshot.")
    if not evidence._execution_inputs_current(actual, receipt):
        raise ValueError("Recorded execution inputs are missing or changed.")
    inputs = _inputs(root, actual)
    selector = expected["selector"]
    item = _resolved_item(root, selector, actual)
    if any(key in expected and item.get(key) != expected[key]
           for key in _IDENTITY if key != "selector"):
        raise ValueError("Frozen selector no longer resolves to the same check.")
    if actual.get("argv") != item.get("argv"):
        raise ValueError("Recorded command differs from the currently resolved runner or build.")
    required = list(receipt["paths"])
    if item["kind"] in {"script", "python-unittest", "python-pytest", "runtime"}:
        required.extend(item.get("selectedTests", []))
    if item["kind"] == "ctest":
        required.extend(item["registration"]["registryFiles"])
        required.append(item["registration"]["executable"])
    if item["kind"] == "runtime":
        required.extend(item.get("runtimeInputs", []))
        exe = item["registration"]["exe"]
        required.extend([exe, str(Path(exe).parent / "qml-build.manifest"), item["registration"]["cmakeCache"]])
        bound_build = _object(receipt.get("build"))
        if bound_build.get("exeSha256") and (
                inputs.get(_path(root, exe), {}).get("sha256") != bound_build["exeSha256"]):
            raise ValueError("Execution used a different executable than the bound build.")
    if any(_path(root, value) not in inputs for value in required):
        raise ValueError("Execution input record does not cover the frozen scope or resolved check.")
    logs = _logs(root, actual)
    argv = list(item["argv"])
    if item["kind"] in {"ctest", "python-pytest"}:
        argv += ["--output-junit" if item["kind"] == "ctest" else "--junitxml",
                 str(logs["stdout"].parent / "junit.xml")]
    if actual.get("executionArgv") != argv:
        raise ValueError("Preserved execution command does not match the resolved check.")
    return inputs, logs


def _test_outcome(actual: dict[str, Any], logs: dict[str, Path]) -> tuple[str | None, str]:
    """Recheck skip/selection evidence; return a conservative status and case log."""
    kind = actual["kind"]
    counts = _object(actual.get("testCounts"))
    if counts.get("skipped", 0):
        return "NOT RUN", ""
    if kind in {"ctest", "python-pytest"}:
        key = "ctest-junit" if kind == "ctest" else "pytest-junit"
        junit = logs.get(key)
        if junit is None or junit.name != "junit.xml":
            return "NOT RUN", ""
        try:
            cases = ET.parse(junit).getroot().findall(".//testcase")
        except (ET.ParseError, OSError):
            return "NOT RUN", ""
        if kind == "ctest" and (len(cases) != 1 or cases[0].get("name") != actual["name"]):
            return "NOT RUN", ""
        if not cases or any(case.find("skipped") is not None for case in cases):
            return "NOT RUN", ""
        if any(case.find("failure") is not None or case.find("error") is not None for case in cases):
            return "FAILED", ""
        return None, "\n".join(case.findtext("system-out", "") for case in cases)
    if kind == "python-unittest":
        output = "\n".join(logs[key].read_text(encoding="utf-8", errors="replace")
                           for key in ("stdout", "stderr"))
        match = re.search(r"Ran (\d+) tests?", output)
        if not match or int(match.group(1)) == 0 or re.search(r"skipped=[1-9]\d*", output):
            return "NOT RUN", ""
    return None, ""


def _check_only(task: str, selector: str) -> bool:
    """Only an explicit exact-check request has no inferred behavioral claim."""
    return any(task.strip().rstrip(".").casefold() == f"{verb} {selector}".casefold()
               for verb in ("run", "verify", "execute", "run check", "verify check"))


def _coverage(root: Path, task: str, expected: dict[str, Any],
              actual: dict[str, Any], inputs: dict[Path, dict[str, Any]],
              case_log: str) -> tuple[list[str], list[str], dict[str, Any]]:
    selector = expected["selector"]
    proven = [f"{selector} ran and passed on the recorded current snapshot"]
    try:
        candidate = explain_checks(root, task, [expected], max_candidates=1)["candidates"][0]
    except (HarnessError, OSError, ValueError, TypeError, IndexError, KeyError):
        candidate = {}
    unknowns = ["Whether the requested production behavior works beyond this check."]
    # The existing explainer has only one specialized semantic profile. Its source
    # and registration must actually be among the executed inputs, and the case
    # must have its own PASS marker in the selected CTest's preserved output.
    if candidate.get("evidenceType") == "qml-signal-assertions":
        unknowns = [
            "Whether the quoted QML assertions were reached and passed.",
            "Real provider retrieval and other catalogue rows.",
            "Media resolution, decoding, audio-device output and audible playback.",
            "Current application build provenance and the full production journey.",
        ]
        anchor = _object(candidate.get("registrationAnchor"))
        source = candidate.get("testPath")
        registry = anchor.get("path")
        if (actual["kind"] == "ctest" and candidate.get("sourceBinding") == "configured-ctest-input"
                and candidate.get("testCase") == _VINYL_CASE
                and isinstance(source, str) and isinstance(registry, str)
                and candidate.get("sourceSha256")
                and inputs.get(_path(root, source), {}).get("sha256") == candidate["sourceSha256"]
                and anchor.get("sha256")
                and inputs.get(_path(root, registry), {}).get("sha256") == anchor["sha256"]
                and re.search(r"(?m)^PASS\s*:\s*[^\r\n]*::" + re.escape(_VINYL_CASE) + r"\(\)\s*$", case_log)
                and not re.search(r"(?m)^(?:SKIP|FAIL!?)\s*:\s*[^\r\n]*::" +
                                  re.escape(_VINYL_CASE) + r"\(\)", case_log)):
            proven.append("The Vinyl fixture row emits one play request with the expected video ID")
            unknowns.pop(0)
    elif candidate.get("assertions"):
        unknowns.insert(0, "Whether the quoted assertions establish the requested behavior or ran individually.")
    else:
        unknowns.insert(0, "The source explainer cannot establish assertion coverage for this check.")
    explanation = {key: candidate[key] for key in (
        "testPath", "testCase", "sourceBinding", "assertions", "explanation", "strongerClaimsOpen"
    ) if key in candidate}
    return proven, unknowns, explanation


def build_proof_report(root: Path, receipt: dict[str, Any]) -> dict[str, Any]:
    """Describe each frozen check without modifying receipt, gate or source."""
    root = root.resolve()
    frozen = _object(receipt.get("verification")).get("selectedChecks")
    frozen = frozen if isinstance(frozen, list) else []
    snapshot = _object(receipt.get("verificationSnapshot"))
    result = _object(_object(receipt.get("result")).get("verification"))
    recorded = result.get("checks")
    recorded = recorded if isinstance(recorded, list) else []
    task = receipt.get("task") if isinstance(receipt.get("task"), str) else ""
    run_id = receipt.get("runId")
    snapshot_id = snapshot.get("snapshotId")
    try:
        snapshot_current = bool(
            re.fullmatch(r"run_[0-9a-f]{32}", run_id or "")
            and re.fullmatch(r"snapshot_[0-9a-f]{32}", snapshot_id or "")
            and _object(receipt.get("repo")).get("root") == str(root)
            and not evidence._snapshot_blockers(receipt))
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        snapshot_current = False
    aligned = (result.get("selectedChecks") == frozen and len(recorded) == len(frozen)
               and result.get("snapshotId") == snapshot_id)
    rows = []
    for index, spec in enumerate(frozen):
        expected = _object(spec)
        selector = expected.get("selector") or expected.get("name") or f"check {index + 1}"
        row = {"selector": selector, "status": "NOT RUN", "proven": [],
               "notProven": [f"{selector}: no validated passing execution."],
               "reason": "No recorded real execution for this frozen check."}
        rows.append(row)
        actual = _object(recorded[index]) if index < len(recorded) else {}
        status = actual.get("status")
        if (expected.get("kind") == "blocked" or expected.get("canRun") is False
                or not actual or actual.get("executed") is not True
                or actual.get("dryRun") is not False
                or status in _NOT_RUN):
            if status in _NOT_RUN:
                row["reason"] = f"Recorded status {status} does not prove a passing execution."
            continue
        if (not snapshot_current or not aligned or actual.get("runId") != run_id
                or actual.get("snapshotId") != snapshot_id or status == "INVALIDATED"
                or actual.get("sourceStable") is not True
                or any(key in expected and actual.get(key) != expected[key] for key in _IDENTITY)):
            row.update(status="STALE", reason="Execution is not bound to this current frozen run/check snapshot.")
            continue
        try:
            inputs, logs = _bound(root, receipt, expected, actual)
            if status in {"FAILED", "ERROR"} or (type(actual.get("exitCode")) is int and actual["exitCode"] != 0):
                row.update(status="FAILED", reason="The bound execution failed; inspect its preserved logs.")
                continue
            outcome, case_log = _test_outcome(actual, logs)
            if outcome:
                row.update(status=outcome, reason="The preserved test results do not establish a selected, unskipped pass.")
                continue
            if not evidence._execution_passed(actual, receipt):
                row.update(status="STALE", reason="Existing execution evidence validation did not establish a pass.")
                continue
            proven, unknowns, explanation = _coverage(root, task, expected, actual, inputs, case_log)
        except (HarnessError, OSError, ValueError, TypeError, KeyError, IndexError, AttributeError) as exc:
            row.update(status="STALE", reason=f"Cannot validate execution binding: {exc}")
            continue
        check_only = _check_only(task, selector)
        row.update(status="PROVEN" if check_only else "PARTIAL",
                   proven=proven, notProven=[] if check_only else unknowns,
                   reason="Validated execution of the exact requested check." if check_only else
                          "The check passed; broader requested behavior has not been fully established.",
                   sourceExplanation=explanation)
    proven = [claim for row in rows for claim in row["proven"]]
    not_proven = list(dict.fromkeys(claim for row in rows for claim in row["notProven"]))
    if not rows:
        not_proven = ["No frozen checks were selected."]
    summary = ("Proven: " + ("; ".join(proven) if proven else "no passing run-bound checks") +
               ". Not proven: " + ("; ".join(not_proven) if not_proven else
                                   "behavior outside the exact requested checks") + ".")
    return {"schemaVersion": 1, "runId": run_id, "snapshotId": snapshot_id,
            "checks": rows, "summary": summary,
            "limitations": ["Read-only report of the frozen checks; does not change completion readiness.",
                            "No independent proof of native build provenance or production behavior is inferred."]}
