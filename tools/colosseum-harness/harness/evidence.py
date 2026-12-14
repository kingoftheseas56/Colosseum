from __future__ import annotations

import argparse
import difflib
import hashlib
import json
import os
import re
import xml.etree.ElementTree as ET
import shutil
import subprocess
import sys
import uuid
from pathlib import Path
from typing import Any

from .repo import HarnessError
from .build_tree import APP_EXECUTABLE_NAMES, file_hash, validate_app_executable
from .verification import ctest_identity_is_current

def load_lanista_session_manifest(path: Path | str) -> tuple[dict[str, Any], Path]:
    manifest_path = Path(path).expanduser().resolve()
    try:
        raw = manifest_path.read_bytes()
        value = json.loads(raw.decode("utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Cannot read Lanista session manifest: {manifest_path}",
        ) from exc
    if not isinstance(value, dict) or value.get("schema") != "colosseum.session.v1":
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Not a Colosseum Lanista v1 session manifest: {manifest_path}",
        )

    required_strings = (
        "sessionId", "tag", "pipe", "exe", "exeSha256", "appDataRoot", "cacheRoot",
    )
    for key in required_strings:
        if not isinstance(value.get(key), str) or not value[key].strip():
            raise HarnessError(
                "LANISTA_SESSION_INVALID",
                f"Lanista session manifest has no valid {key}: {manifest_path}",
            )
    pid = value.get("pid")
    valid_pid = (
        isinstance(pid, int) and not isinstance(pid, bool) and pid > 0
    ) or (
        isinstance(pid, float) and pid.is_integer() and pid > 0
    )
    if not valid_pid:
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Lanista session manifest has no valid pid: {manifest_path}",
        )
    if not re.fullmatch(r"[0-9a-fA-F]{64}", value["exeSha256"]):
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Lanista session manifest has no valid exeSha256: {manifest_path}",
        )
    if value["pipe"] != f"ColosseumLanista-{value['sessionId']}":
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Lanista session pipe does not match its session id: {manifest_path}",
        )
    marker = f"Colosseum-dltest-{value['tag']}"
    if marker not in value["appDataRoot"] or marker not in value["cacheRoot"]:
        raise HarnessError(
            "LANISTA_SESSION_INVALID",
            f"Lanista session isolation roots do not match its tag: {manifest_path}",
        )
    return value, manifest_path

def _persisted_execution_result(result: dict[str, Any]) -> dict[str, Any]:
    persisted = {
        key: result[key]
        for key in (
            "selector",
            "kind",
            "name",
            "path",
            "mode",
            "selectedTests",
            "argv",
            "exitCode", "dryRun", "executed", "status", "sourceStable",
            "runId", "snapshotId", "startedAt", "durationSeconds",
            "inputSource", "evidenceFiles", "testCounts", "error", "executionArgv",
            "executionRoot", "executionEnvironment", "executionBuild",
        )
        if key in result
    }
    for stream in ("stdout", "stderr"):
        value = result.get(stream, "")
        if not isinstance(value, str):
            value = str(value)
        encoded = value.encode("utf-8", errors="replace")
        persisted[f"{stream}Bytes"] = len(encoded)
        persisted[f"{stream}Sha256"] = hashlib.sha256(encoded).hexdigest()
        persisted[f"{stream}Tail"] = value[-4000:]
    return persisted

def _completion_blocker(code: str, message: str, **details: Any) -> dict[str, Any]:
    blocker: dict[str, Any] = {"code": code, "message": message}
    if details:
        blocker["details"] = details
    return blocker



def _snapshot_blockers(receipt: dict[str, Any]) -> list[dict[str, Any]]:
    snapshot = receipt.get("verificationSnapshot")
    if not isinstance(snapshot, dict):
        return [_completion_blocker("RUN_SOURCE_NOT_VERIFIED",
                                   "No post-edit verification source snapshot has been frozen.")]
    blockers: list[dict[str, Any]] = []
    root_text = receipt.get("repo", {}).get("root")
    if not isinstance(root_text, str) or not Path(root_text).is_dir():
        return [_completion_blocker("RUN_SOURCE_UNAVAILABLE", "The recorded source root is unavailable.")]
    root = Path(root_text).resolve()
    source = snapshot.get("source")
    checks = snapshot.get("checkSource")
    if (not isinstance(source, list) or [v.get("path") for v in source if isinstance(v, dict)] != receipt.get("paths")
            or not isinstance(checks, list)):
        return [_completion_blocker("RUN_SOURCE_SNAPSHOT_INVALID", "Verification source identities are incomplete.")]
    for item in source + checks:
        if not isinstance(item, dict) or not isinstance(item.get("path"), str):
            blockers.append(_completion_blocker("RUN_SOURCE_SNAPSHOT_INVALID", "Invalid source identity."))
            continue
        path = (root / item["path"]).resolve()
        if root not in path.parents:
            blockers.append(_completion_blocker("RUN_SOURCE_SNAPSHOT_INVALID", "Source identity escapes repository."))
            continue
        try:
            exists = path.is_file()
            raw = path.read_bytes() if exists else b""
            same = (exists == item.get("exists") and
                    (not exists or (hashlib.sha256(raw).hexdigest() == item.get("sha256")
                                    and len(raw) == item.get("sizeBytes"))))
        except OSError:
            same = False
        if not same:
            blockers.append(_completion_blocker("RUN_SOURCE_CHANGED",
                "Source changed after the verification snapshot; rerun verification.", path=item["path"]))
    try:
        current_map_sha = hashlib.sha256(Path(receipt["map"]["path"]).read_bytes()).hexdigest()
    except (KeyError, TypeError, OSError):
        current_map_sha = None
    if current_map_sha is None or current_map_sha != snapshot.get("mapSha256"):
        blockers.append(_completion_blocker("RUN_MAP_CHANGED", "The verification map is missing or changed."))
    frozen = receipt.get("verification", {}).get("selectedChecks", [])
    plan_sha = hashlib.sha256(json.dumps(frozen, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    if plan_sha != snapshot.get("planSha256"):
        blockers.append(_completion_blocker("RUN_VERIFY_PLAN_CHANGED", "Frozen check selection changed after the snapshot."))
    planned = receipt.get("verification", {}).get("plannedChecks")
    bindings = snapshot.get("checkBindings")
    for value, key in ((planned, "plannedChecksSha256"), (bindings, "checkBindingsSha256")):
        digest = hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        if not isinstance(value, list) or not isinstance(frozen, list) or len(value) != len(frozen) or digest != snapshot.get(key):
            blockers.append(_completion_blocker("RUN_CHECK_PLAN_UNBOUND",
                "The original command/build plan or post-edit input binding is missing or changed; consult and verify again."))
            break
    return blockers


def _execution_artifacts_valid(execution: dict[str, Any]) -> bool:
    artifacts = execution.get("evidenceFiles")
    if not isinstance(artifacts, list) or len(artifacts) < 2:
        return False
    if not {"stdout", "stderr"}.issubset({a.get("kind") for a in artifacts if isinstance(a, dict)}):
        return False
    for item in artifacts:
        try:
            raw = Path(item["path"]).read_bytes()
            if len(raw) != item["bytes"] or hashlib.sha256(raw).hexdigest() != item["sha256"]:
                return False
        except (KeyError, TypeError, OSError):
            return False
    return True


def _execution_outcome_valid(execution: dict[str, Any]) -> bool:
    """Re-read preserved outcomes; a green receipt status is not a test result."""
    kind = execution.get("kind")
    if kind not in {"ctest", "python-pytest", "python-unittest"}:
        return True
    if not _execution_artifacts_valid(execution):
        return False
    try:
        files = execution["evidenceFiles"]
        logs = {row["kind"]: Path(row["path"]) for row in files}
        if len(logs) != len(files):
            return False
        if kind in {"ctest", "python-pytest"}:
            key = "ctest-junit" if kind == "ctest" else "pytest-junit"
            cases = ET.parse(logs[key]).getroot().findall(".//testcase")
            if kind == "ctest" and (len(cases) != 1 or cases[0].get("name") != execution.get("name")):
                return False
            return bool(cases) and all(
                case.find(tag) is None for case in cases for tag in ("skipped", "failure", "error")
            )
        output = "\n".join(logs[key].read_text(encoding="utf-8", errors="replace")
                           for key in ("stdout", "stderr"))
        counts = re.findall(r"(?m)^Ran (\d+) tests?\b", output)
        return (len(counts) == 1 and int(counts[0]) > 0
                and bool(re.search(r"(?m)^OK\s*$", output))
                and not re.search(r"\b(?:skipped|failures|errors|expected failures|unexpected successes)=[1-9]\d*", output))
    except (KeyError, TypeError, ValueError, OSError, ET.ParseError):
        return False


def _execution_inputs_current(execution: dict[str, Any], receipt: dict[str, Any]) -> bool:
    sources = execution.get("inputSource")
    root = Path(receipt.get("repo", {}).get("root", ""))
    if not isinstance(sources, list) or not sources:
        return False
    for item in sources:
        try:
            path = Path(item["path"])
            path = path if path.is_absolute() else root / path
            exists = path.is_file()
            if exists != item["exists"] or path.is_dir():
                return False
            if exists and file_hash(path) != item["sha256"]:
                return False
        except (KeyError, TypeError, OSError):
            return False
    return True


def _check_binding_blockers(execution: dict[str, Any], receipt: dict[str, Any]) -> list[dict[str, Any]]:
    """Compare producer identity against the independently frozen check binding."""
    snapshot = receipt.get("verificationSnapshot") or {}
    bindings = snapshot.get("checkBindings")
    selector = execution.get("selector")
    matching = [b for b in bindings if isinstance(b, dict) and b.get("selector") == selector] if isinstance(bindings, list) else []
    if len(matching) != 1:
        return [_completion_blocker("RUN_CHECK_PLAN_UNBOUND", "No unique frozen execution binding.", selector=selector)]
    binding = matching[0]
    blockers = []
    def block(code, message):
        blockers.append(_completion_blocker(code, message, selector=selector))
    if execution.get("executionRoot") != binding.get("executionRoot"):
        block("RUN_CHECK_ROOT_MISMATCH", "Check executed in a different repository root.")
    if execution.get("inputSource") != binding.get("inputSource"):
        block("RUN_CHECK_INPUT_MISMATCH", "Execution inputs differ from the frozen scope and check inputs.")
    if binding.get("kind") == "ctest":
        build = binding.get("executionBuild")
        valid = (isinstance(build, dict) and bool(build.get("registry"))
                 and binding.get("buildDrift") is False and execution.get("executionBuild") == build)
        if valid:
            valid = ctest_identity_is_current(Path(receipt["repo"]["root"]), build)
        if not valid:
            block("RUN_CHECK_BUILD_MISMATCH", "CTest build directory, configuration or generated registry differs from the consultation.")
    if binding.get("kind") == "runtime":
        try:
            root = Path(receipt["repo"]["root"])
            inputs = execution.get("inputSource")
            if not isinstance(inputs, list):
                raise ValueError("Runtime execution inputs are missing or invalid.")
            cached = {row["path"] for row in inputs if isinstance(row, dict) and isinstance(row.get("path"), str)}
            executables = [Path(path) for path in cached if Path(path).name in APP_EXECUTABLE_NAMES]
            if len(executables) != 1:
                raise ValueError("Runtime executable is not uniquely bound to this execution.")
            tree = validate_app_executable(root, executables[0])
            if str(tree.cache) not in cached:
                raise ValueError("Runtime CMake cache is not bound to this execution.")
        except (HarnessError, KeyError, OSError, TypeError, ValueError):
            block("RUN_CHECK_BUILD_MISMATCH", "Runtime executable is not tied to the selected checkout's CMake tree.")
    try:
        argv = list(binding["argv"])
        files = execution["evidenceFiles"]
        logs = {row["kind"]: Path(row["path"]).resolve() for row in files}
        directory = logs["stdout"].parent
        root = Path(binding["executionRoot"]).resolve()
        valid_logs = (len(logs) == len(files)
                      and directory.parent == (root / "artifacts/harness-checks").resolve()
                      and re.fullmatch(r"check_[0-9a-f]{32}", directory.name) is not None
                      and all(p.parent == directory for p in logs.values())
                      and logs["stdout"].name == "stdout.txt" and logs["stderr"].name == "stderr.txt")
        for row in files:
            if row["kind"] in {"stdout", "stderr"}:
                valid_logs = valid_logs and (row["sha256"] == execution.get(row["kind"] + "Sha256")
                                             and row["bytes"] == execution.get(row["kind"] + "Bytes"))
        if binding["kind"] in {"ctest", "python-pytest"}:
            kind = binding["kind"]
            key = "ctest-junit" if kind == "ctest" else "pytest-junit"
            junit = directory / "junit.xml"
            valid_logs = valid_logs and logs.get(key) == junit
            argv.extend(["--output-junit" if kind == "ctest" else "--junitxml", str(junit)])
        valid_command = (valid_logs and execution.get("argv") == binding["argv"]
                         and execution.get("executionArgv") == argv
                         and execution.get("executionEnvironment") == binding["executionEnvironment"])
    except (KeyError, TypeError, OSError, ValueError):
        valid_command = False
    if not valid_command:
        block("RUN_CHECK_COMMAND_MISMATCH", "Executed command, arguments, environment overrides or evidence directory differ from the frozen check.")
    return blockers


def _execution_passed(execution: Any, receipt: dict[str, Any]) -> bool:
    snapshot = receipt.get("verificationSnapshot") or {}
    return (isinstance(execution, dict)
            and execution.get("runId") == receipt.get("runId")
            and execution.get("snapshotId") == snapshot.get("snapshotId")
            and execution.get("executed") is True
            and execution.get("dryRun") is False
            and execution.get("status") == "PASSED"
            and execution.get("sourceStable") is True
            and type(execution.get("exitCode")) is int
            and execution["exitCode"] == 0
            and _execution_artifacts_valid(execution)
            and _execution_inputs_current(execution, receipt)
            and (execution.get("kind") == "journey" or (
                not _check_binding_blockers(execution, receipt) and _execution_outcome_valid(execution))))


def _capture_bound(artifact: Any, receipt: dict[str, Any]) -> bool:
    if not isinstance(artifact, dict):
        return False
    binding = artifact.get("binding")
    runtime = receipt.get("runtime") or {}
    snapshot = receipt.get("verificationSnapshot") or {}
    return (isinstance(binding, dict)
            and binding.get("runId") == receipt.get("runId")
            and binding.get("snapshotId") == snapshot.get("snapshotId")
            and binding.get("sessionId") == runtime.get("sessionId")
            and binding.get("pid") == runtime.get("pid")
            and binding.get("exeSha256") == runtime.get("exeSha256"))


def _capture_file_valid(capture: Any) -> bool:
    try:
        raw = Path(capture["screenshotPath"]).read_bytes()
        return (raw.startswith(b"\x89PNG\r\n\x1a\n")
                and len(raw) == capture["screenshotBytes"]
                and hashlib.sha256(raw).hexdigest() == capture["screenshotSha256"])
    except (TypeError, KeyError, OSError):
        return False

def run_completion_blockers(receipt: dict[str, Any]) -> list[dict[str, Any]]:
    blockers: list[dict[str, Any]] = []

    task = receipt.get("task")
    paths = receipt.get("paths")
    source = receipt.get("source")
    source_valid = (
        isinstance(task, str)
        and bool(task.strip())
        and isinstance(paths, list)
        and bool(paths)
        and all(isinstance(path, str) and bool(path.strip()) for path in paths)
        and isinstance(source, list)
        and len(source) == len(paths)
    )
    if source_valid:
        for expected_path, item in zip(paths, source):
            if not isinstance(item, dict) or item.get("path") != expected_path:
                source_valid = False
                break
            exists = item.get("exists")
            if not isinstance(exists, bool):
                source_valid = False
                break
            if exists:
                sha256 = item.get("sha256")
                size = item.get("sizeBytes")
                if (
                    not isinstance(sha256, str)
                    or not re.fullmatch(r"[0-9a-f]{64}", sha256)
                    or isinstance(size, bool)
                    or not isinstance(size, int)
                    or size < 0
                ):
                    source_valid = False
                    break
            elif item.get("sha256") is not None or item.get("sizeBytes") is not None:
                source_valid = False
                break
    if not source_valid:
        blockers.append(_completion_blocker(
            "RUN_RECEIPT_INCOMPLETE",
            "Run task/source identity is incomplete or invalid.",
        ))

    evidence_level = receipt.get("evidenceLevel", "runtime")
    if evidence_level not in {"static", "runtime"}:
        blockers.append(_completion_blocker("EVIDENCE_LEVEL_INVALID", "Unknown evidence claim level."))
    blockers.extend(_snapshot_blockers(receipt))
    runtime_valid = False
    session_id = pipe = None
    if evidence_level == "runtime":
        runtime = receipt.get("runtime")
        runtime_valid = isinstance(runtime, dict)
        session_id = runtime.get("sessionId") if runtime_valid else None
        pipe = runtime.get("pipe") if runtime_valid else None
        if runtime_valid:
            required_strings = (
                "manifestPath", "sessionId", "tag", "exe", "exeSha256",
                "pipe", "appDataRoot", "cacheRoot",
            )
            runtime_valid = (
                runtime.get("source") == "lanista-session-manifest"
                and all(isinstance(runtime.get(key), str) and bool(runtime[key].strip()) for key in required_strings)
                and isinstance(runtime.get("pid"), int)
                and not isinstance(runtime.get("pid"), bool)
                and runtime["pid"] > 0
                and re.fullmatch(r"[0-9a-f]{64}", runtime["exeSha256"]) is not None
                and pipe == f"ColosseumLanista-{session_id}"
            )
        if not runtime_valid:
            blockers.append(_completion_blocker(
                "RUN_RUNTIME_NOT_BOUND",
                "Run has no complete bound Lanista runtime.",
            ))

        desktop_evidence = receipt.get("desktopEvidence")
        if not isinstance(desktop_evidence, list) or not desktop_evidence:
            blockers.append(_completion_blocker(
                "RUN_DESKTOP_EVIDENCE_MISSING",
                "Run has no desktop evidence.",
            ))
        else:
            for raw_path in desktop_evidence:
                if not isinstance(raw_path, str) or not raw_path.strip():
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_INVALID",
                        "Run contains an invalid desktop evidence path.",
                    ))
                    continue
                evidence_path = Path(raw_path)
                if not evidence_path.is_file():
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_INVALID",
                        "Desktop evidence file is missing.",
                        path=raw_path,
                    ))
                    continue
                if evidence_path.suffix.casefold() == ".png":
                    try:
                        capture = json.loads(evidence_path.with_suffix(".json").read_text(encoding="utf-8"))
                    except (OSError, json.JSONDecodeError):
                        capture = None
                    if not _capture_bound(capture, receipt) or not _capture_file_valid(capture):
                        blockers.append(_completion_blocker(
                            "RUN_DESKTOP_EVIDENCE_UNBOUND",
                            "Screenshot needs a valid sidecar bound to this run, source snapshot, PID and session.",
                            path=raw_path,
                        ))
                    continue
                if evidence_path.suffix.casefold() != ".json":
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_INVALID",
                        "Desktop evidence must be a screenshot PNG or action JSON.",
                        path=raw_path,
                    ))
                    continue
                try:
                    action = json.loads(evidence_path.read_text(encoding="utf-8"))
                except (OSError, json.JSONDecodeError):
                    action = None
                if not isinstance(action, dict):
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_INVALID",
                        "Desktop action evidence cannot be read.",
                        path=raw_path,
                    ))
                    continue
                if not _capture_bound(action, receipt):
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_UNBOUND",
                        "Action evidence belongs to no matching run/source/PID/session binding.", path=raw_path))
                state = action.get("verificationState")
                if state == "PENDING_VISUAL_REVIEW":
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_ACTION_PENDING",
                        "Desktop action still awaits visual review.",
                        path=raw_path,
                    ))
                elif state == "VISUAL_OUTCOME_UNCERTAIN":
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_ACTION_UNCERTAIN",
                        "Desktop action outcome is uncertain.",
                        path=raw_path,
                    ))
                elif state == "VISUALLY_REJECTED":
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_ACTION_REJECTED",
                        "Desktop action was visually rejected.",
                        path=raw_path,
                    ))
                elif state != "VISUALLY_CONFIRMED" or action.get("visualVerdict") != "pass":
                    blockers.append(_completion_blocker(
                        "RUN_DESKTOP_EVIDENCE_INVALID",
                        "Desktop action evidence is not visually confirmed.",
                        path=raw_path,
                    ))
                else:
                    if action.get("toolError") is not None:
                        blockers.append(_completion_blocker(
                            "RUN_DESKTOP_ACTION_FAILED",
                            "Desktop action recorded a tool failure.",
                            path=raw_path,
                        ))
                    for capture_name in ("before", "after"):
                        capture = action.get(capture_name)
                        capture_valid = isinstance(capture, dict)
                        screenshot_path = capture.get("screenshotPath") if capture_valid else None
                        screenshot_sha = capture.get("screenshotSha256") if capture_valid else None
                        screenshot_bytes = capture.get("screenshotBytes") if capture_valid else None
                        if (
                            not isinstance(screenshot_path, str)
                            or not screenshot_path.strip()
                            or not isinstance(screenshot_sha, str)
                            or re.fullmatch(r"[0-9a-fA-F]{64}", screenshot_sha) is None
                            or isinstance(screenshot_bytes, bool)
                            or not isinstance(screenshot_bytes, int)
                            or screenshot_bytes < 0
                        ):
                            capture_valid = False
                        raw_capture = b""
                        if capture_valid:
                            try:
                                raw_capture = Path(screenshot_path).read_bytes()
                            except OSError:
                                capture_valid = False
                        if capture_valid:
                            capture_valid = (
                                len(raw_capture) == screenshot_bytes
                                and hashlib.sha256(raw_capture).hexdigest().casefold() == screenshot_sha.casefold()
                            )
                        if not capture_valid:
                            blockers.append(_completion_blocker(
                                "RUN_DESKTOP_EVIDENCE_INVALID",
                                f"Desktop action {capture_name} screenshot evidence is missing or changed.",
                                path=raw_path,
                            ))
                            break


        build = receipt.get("build")
        snapshot_id = (receipt.get("verificationSnapshot") or {}).get("snapshotId")
        if (not isinstance(build, dict) or build.get("snapshotId") != snapshot_id
                or not runtime_valid or build.get("exeSha256") != runtime.get("exeSha256")):
            blockers.append(_completion_blocker("RUN_BUILD_UNBOUND",
                "Runtime build has not been bound to the verified source snapshot and executable hash."))

    verification = receipt.get("verification")
    frozen_checks = verification.get("selectedChecks") if isinstance(verification, dict) else None
    result = receipt.get("result")
    verification_result = result.get("verification") if isinstance(result, dict) else None
    verification_complete = (
        isinstance(frozen_checks, list) and bool(frozen_checks)
        and isinstance(verification_result, dict)
        and verification_result.get("ok") is True
        and verification_result.get("selectedChecks") == frozen_checks
        and verification_result.get("snapshotId") == (receipt.get("verificationSnapshot") or {}).get("snapshotId")
    )
    if verification_complete:
        recorded = verification_result.get("checks")
        verification_complete = isinstance(recorded, list) and len(recorded) == len(frozen_checks)
        if verification_complete:
            for expected, actual in zip(frozen_checks, recorded):
                if isinstance(actual, dict) and actual.get("executed") is True:
                    binding_blockers = _check_binding_blockers(actual, receipt)
                    blockers.extend(binding_blockers)
                    if binding_blockers:
                        verification_complete = False
                if isinstance(actual, dict) and not _execution_outcome_valid(actual):
                    blockers.append(_completion_blocker("RUN_CHECK_OUTCOME_UNPROVEN",
                        "Preserved test outcome does not establish a passing selected case or suite.",
                        selector=actual.get("selector")))
                    verification_complete = False
                if (not isinstance(expected, dict) or expected.get("kind") == "blocked"
                        or expected.get("canRun") is False or not _execution_passed(actual, receipt)
                        or any(key in expected and actual.get(key) != expected[key]
                               for key in ("selector", "kind", "name", "path", "selectedTests"))):
                    verification_complete = False
    if not verification_complete:
        code = ("RUN_VERIFICATION_FAILED" if isinstance(verification_result, dict)
                and verification_result.get("ok") is False else "RUN_VERIFICATION_INCOMPLETE")
        blockers.append(_completion_blocker(code,
            "All frozen checks must have matching executed, stable-source, preserved evidence; plans and skips do not pass."))

    if evidence_level == "runtime":
        frozen_journeys = verification.get("selectedJourneys") if isinstance(verification, dict) else None
        journey_result = result.get("journey") if isinstance(result, dict) else None
        journey_complete = (
            isinstance(frozen_journeys, list)
            and len(frozen_journeys) == 1
            and isinstance(frozen_journeys[0], dict)
            and isinstance(journey_result, dict)
        )
        if journey_complete:
            frozen_journey = frozen_journeys[0]
            execution = journey_result.get("execution")
            journey_complete = (
                journey_result.get("ok") is True
                and journey_result.get("selector") == frozen_journey.get("selector")
                and journey_result.get("path") == frozen_journey.get("path")
                and isinstance(execution, dict)
                and _execution_passed(execution, receipt)
                and runtime_valid
                and journey_result.get("sessionId") == session_id
                and journey_result.get("pipe") == pipe
            )
        if not journey_complete:
            code = (
                "RUN_JOURNEY_FAILED"
                if isinstance(journey_result, dict) and journey_result.get("ok") is False
                else "RUN_JOURNEY_INCOMPLETE"
            )
            blockers.append(_completion_blocker(
                code,
                "Frozen Lanista journey has not passed against the bound runtime.",
            ))

    return blockers

def apply_run_completion_gate(receipt: dict[str, Any]) -> list[dict[str, Any]]:
    blockers = run_completion_blockers(receipt)
    receipt["completionReady"] = not blockers
    receipt["completionLevel"] = receipt.get("evidenceLevel", "runtime") if not blockers else None
    receipt["completionBlockers"] = blockers
    return blockers
