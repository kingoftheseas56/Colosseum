from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
import xml.etree.ElementTree as ET

from .repo import HarnessError, dirty_paths, norm, normalize_repo_paths, repo_snapshot, run
from .intelligence import inspect_map, load_map, map_basis, map_freshness
from .runtime import executable as runtime_executable
from runtime_check import metadata as runtime_metadata, SKIP_EXIT

SCRIPT_SUFFIXES = {".ps1", ".py", ".mjs", ".js"}


def build_directory(root: Path) -> Path:
    """Select one configured tree; a source declaration is not a built registry."""
    explicit = os.environ.get("COLOSSEUM_BUILD_DIR")
    if explicit:
        candidate = Path(explicit).expanduser()
        return (candidate if candidate.is_absolute() else root / candidate).resolve()
    candidates = [root / "native" / "build-msvc", root / "native" / "build", root / "build"]
    configured = [p for p in candidates if (p / "CTestTestfile.cmake").is_file()]
    if len(configured) > 1:
        raise HarnessError("BUILD_DIRECTORY_AMBIGUOUS",
                           "Several configured builds exist; set COLOSSEUM_BUILD_DIR.",
                           {"candidates": [str(p) for p in configured]})
    if configured:
        return configured[0].resolve()
    return candidates[0 if os.name == "nt" else 2].resolve()


def script_runner(path: Path) -> list[str]:
    suffix = path.suffix.lower()
    if suffix == ".ps1":
        runner = (shutil.which("pwsh") or shutil.which("powershell.exe")
                  or shutil.which("powershell") or ("powershell.exe" if os.name == "nt" else "pwsh"))
        return [runner, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(path)]
    if suffix == ".py":
        return [sys.executable, str(path)]
    if suffix in {".mjs", ".js"}:
        return [shutil.which("node") or "node", str(path)]
    raise HarnessError("UNSUPPORTED_TEST", f"Unsupported test script: {path}")


def _runner_available(command: str) -> bool:
    return Path(command).is_file() or shutil.which(command) is not None


def discover_scripts(root: Path) -> list[Path]:
    areas = [root / "tests", root / "tools" / "colosseum-harness" / "tests",
             root / "tools" / "colosseum-harness" / "intelligence"]
    return sorted({p for area in areas if area.is_dir() for p in area.rglob("test_*")
                   if p.is_file() and p.suffix.lower() in SCRIPT_SUFFIXES})


def discover_ctest_names(root: Path) -> list[str]:
    """Best-effort source inventory only; foreach and helper expansion need CMake."""
    names: set[str] = set()
    pattern = re.compile(r'add_test\s*\(\s*NAME\s+(?:"([^"]+)"|([A-Za-z0-9_.:+-]+))', re.I)
    candidates = [path for top in ("tests", "native", "server")
                  for path in sorted((root / top).rglob("CMakeLists.txt"))
                  if not any(part.startswith("build") or part in {"node_modules", ".git"}
                             for part in path.relative_to(root).parts)]
    for path in candidates:
        try:
            for match in pattern.finditer(path.read_text(encoding="utf-8", errors="replace")):
                name = next(value for value in match.groups() if value)
                if "$" not in name:
                    names.add(name)
        except OSError:
            pass
    return sorted(names)


def discover_built_ctest_registry(root: Path) -> tuple[list[str], list[str]]:
    build = build_directory(root)
    registry_files = sorted(build.rglob("CTestTestfile.cmake")) if build.is_dir() else []
    pattern = re.compile(
        r'add_test\s*\(\s*(?:NAME\s+)?(?:"([^"]+)"|\[=*\[([^\]]+)\]=*\]|([^\s\)]+))', re.I)
    names: set[str] = set()
    for path in registry_files:
        try:
            for match in pattern.finditer(path.read_text(encoding="utf-8", errors="replace")):
                name = next((value for value in match.groups() if value), "")
                if name and "$" not in name:
                    names.add(name)
        except OSError:
            pass
    def display(path: Path) -> str:
        try:
            return path.relative_to(root).as_posix()
        except ValueError:
            return str(path)
    return sorted(names), [display(path) for path in registry_files]


def find_ctest_runner(root: Path) -> str | None:
    explicit = os.environ.get("CTEST_COMMAND")
    if explicit:
        found = str(Path(explicit).resolve()) if Path(explicit).is_file() else shutil.which(explicit)
        return found
    on_path = shutil.which("ctest")
    if on_path:
        return on_path
    cache = build_directory(root) / "CMakeCache.txt"
    if cache.is_file():
        try:
            text = cache.read_text(encoding="utf-8", errors="replace")
        except OSError:
            text = ""
        match = re.search(r"^CMAKE_CTEST_COMMAND:INTERNAL=(.+)$", text, re.M)
        if match and Path(match.group(1).strip()).is_file():
            return str(Path(match.group(1).strip()).resolve())
    return None


def is_runtime_check(path: str | Path) -> bool:
    p = Path(str(path).replace("\\", "/"))
    return p.parent.as_posix() == "tests/runtime" and p.name.startswith("check_") and p.suffix == ".py"


def configure_runtime(root: Path, item: dict[str, Any], *, build_dir=None, desktop=False):
    if item.get("kind") != "runtime":
        return item
    exe = runtime_executable(root, build_dir)
    # Rebuild the argv from the immutable base; never inherit desktop permission.
    item["argv"] = list(item["runtimeArgv"])
    if build_dir is not None:
        item["argv"] += ["--build-dir", str(build_dir)]
    if desktop:
        item["argv"].append("--desktop")
    item["registration"]["exe"] = str(exe)
    reason = None
    if item["registration"]["mode"] == "desktop" and not desktop:
        reason = "Desktop runtime check requires explicit --desktop"
    elif not item["runnerAvailable"]:
        reason = "Runtime check wrapper is missing"
    elif os.name != "nt":
        reason = "Windows named-pipe runtime is not qualified on this platform"
    elif not exe.is_file():
        reason = f"Built app not found: {exe}; use --build-dir or COLOSSEUM_BUILD_DIR"
    item["canRun"] = not reason
    if reason:
        item["error"] = {"code": "RUNTIME_UNAVAILABLE", "message": reason}
    else:
        item.pop("error", None)
    return item


def resolve_runtime(root: Path, selector: str, reasons=None):
    query = norm(selector)
    directory = root / "tests/runtime"
    matches = [p for p in directory.glob("check_*.py") if p.is_file()
               and query in {norm(p.relative_to(root).as_posix()), p.name.casefold(),
                             p.stem.casefold(), p.stem.removeprefix("check_").casefold()}]
    if not matches:
        return None
    if len(matches) != 1:
        raise HarnessError("TEST_AMBIGUOUS", f"Multiple runtime checks match: {selector}")
    path = matches[0]
    if path.resolve().parent != directory.resolve() or root not in path.resolve().parents:
        raise HarnessError("TEST_OUTSIDE_REPO", f"Runtime check escapes repository: {path}")
    try:
        info = runtime_metadata(path)
    except (OSError, ValueError, SyntaxError) as exc:
        raise HarnessError("RUNTIME_CHECK_INVALID", f"Invalid runtime check: {path}", str(exc)) from exc
    rel = path.relative_to(root).as_posix()
    runner = root / "tools/colosseum-harness/runtime_check.py"
    argv = [sys.executable, str(runner), "--root", str(root), "--check", str(path)]
    inputs = ["tools/colosseum-harness/runtime_check.py",
              "tools/colosseum-harness/harness/runtime.py",
              "tools/colosseum-harness/harness/runtime_process.py"]
    inputs += sorted(p.relative_to(root).as_posix() for p in directory.glob("*.py")
                     if p.is_file() and not p.name.startswith("check_"))
    item = {
        "kind": "runtime", "name": path.stem, "path": rel, "argv": argv,
        "runtimeArgv": argv, "runtimeInputs": inputs, "selectedTests": [rel],
        "registration": {"kind": "runtime-check", "exists": True, "mode": info["MODE"],
                         "domains": list(info["DOMAINS"]), "env": info["ENV"]},
        "runnerAvailable": runner.is_file(), "canRun": runner.is_file(),
        "selectionReasons": reasons or [{"kind": "direct-selector", "selector": selector}],
    }
    return configure_runtime(root, item)


def resolve_test(root: Path, selector: str,
                 selection_reasons: list[dict[str, Any]] | None = None) -> dict[str, Any]:
    root = root.resolve()
    query = norm(selector)
    reasons = list(selection_reasons or [])
    matches: list[dict[str, Any]] = []
    runtime = resolve_runtime(root, selector, reasons)
    if runtime is not None:
        return runtime
    if query == "harness-unit-suite":
        tests = root / "tools" / "colosseum-harness" / "tests"
        members = sorted(p.relative_to(root).as_posix() for p in tests.glob("test_*.py"))
        if members:
            return {
                "kind": "python-unittest", "name": "harness-unit-suite",
                "path": tests.relative_to(root).as_posix(),
                "argv": [sys.executable, "-m", "unittest", "discover", "-s", str(tests), "-p", "test_*.py"],
                "selectedTests": members, "registration": {"kind": "unittest-discovery", "exists": True},
                "runnerAvailable": True, "canRun": True,
                "selectionReasons": reasons or [{"kind": "direct-selector", "selector": selector}],
            }
    if query == "bridge-unit-suite":
        bridge = root / "tools" / "colosseum-harness" / "agent_bridge"
        tests = bridge / "tests"
        members = sorted(p.relative_to(root).as_posix() for p in tests.glob("test_*.py"))
        candidates = [bridge / ".venv" / "Scripts" / "python.exe", bridge / ".venv" / "bin" / "python"]
        explicit = os.environ.get("COLOSSEUM_BRIDGE_PYTHON")
        interpreter = Path(explicit).expanduser() if explicit else next((p for p in candidates if p.is_file()), None)
        if interpreter is None and all(importlib.util.find_spec(name) is not None for name in ("mcp", "pytest")):
            interpreter = Path(sys.executable)
        available = interpreter is not None and interpreter.is_file() and bool(members)
        return {
            "kind": "python-pytest", "name": "bridge-unit-suite", "path": tests.relative_to(root).as_posix(),
            "argv": [str(interpreter or candidates[0 if os.name == "nt" else 1]), "-m", "pytest", str(tests), "-q"],
            "environment": {"PYTHONPATH": str(bridge / "src")},
            "selectedTests": members, "registration": {"kind": "pytest-discovery",
                "exists": bool(members), "dependencies": ["mcp==2.2.0", "pytest"],
                "dependencyVerification": "execution-required"},
            "runnerAvailable": available, "canRun": available,
            "selectionReasons": reasons or [{"kind": "direct-selector", "selector": selector}],
        }
    for path in discover_scripts(root):
        rel = path.relative_to(root).as_posix()
        if query not in {norm(rel), path.name.lower(), path.stem.lower()}:
            continue
        resolved = path.resolve()
        if root not in resolved.parents:
            raise HarnessError("TEST_OUTSIDE_REPO", f"Test resolves outside the repository: {rel}")
        argv = script_runner(resolved)
        available = _runner_available(argv[0])
        matches.append({
            "kind": "script", "name": path.stem, "path": rel, "argv": argv,
            "selectedTests": [rel], "registration": {"kind": "script-file", "exists": True},
            "runnerAvailable": available, "canRun": available,
            "selectionReasons": reasons or [{
                "kind": "direct-selector", "selector": selector,
                "because": "Exact existing test script selector matched.",
            }],
        })
    if matches:
        if len(matches) != 1:
            raise HarnessError("TEST_AMBIGUOUS", f"Multiple exact scripts match: {selector}", matches)
        return matches[0]
    # Static source expansion is incomplete. A configured generated registry can
    # prove a selector exists even if its CMake spelling came from a loop/helper.
    source_names = discover_ctest_names(root)
    source_match = next((n for n in source_names if selector.strip().casefold() == n.casefold()), None)
    built_names, registry_files = discover_built_ctest_registry(root)
    built_match = next((n for n in built_names if selector.strip().casefold() == n.casefold()), None)
    if source_match and not registry_files:
        raise HarnessError("TEST_REGISTRY_UNAVAILABLE",
            f"CTest source declaration exists, but no configured registry is available for: {selector}",
            {"selector": selector, "sourceRegistered": True, "buildDirectory": str(build_directory(root)),
             "nextActions": ["Configure the intended build or set COLOSSEUM_BUILD_DIR; source inventory is not execution proof."]})
    if source_match and not built_match:
        raise HarnessError("TEST_NOT_REGISTERED_IN_BUILD",
            f"CTest selector is declared in source but absent from this build: {selector}",
            {"selector": selector, "sourceRegistered": True, "generatedRegistryFiles": registry_files})
    if built_match:
        runner = find_ctest_runner(root)
        argv = [runner or "ctest", "--test-dir", str(build_directory(root)),
                "--no-tests=error", "-R", f"^{re.escape(built_match)}$", "--output-on-failure"]
        configuration = os.environ.get("COLOSSEUM_BUILD_CONFIG")
        if configuration:
            argv.extend(["-C", configuration])
        matches.append({
            "kind": "ctest", "name": built_match, "path": "tests/CMakeLists.txt", "argv": argv,
            "selectedTests": [built_match],
            "registration": {"kind": "ctest", "sourceCMake": bool(source_match),
                             "generatedBuildRegistry": True, "registryFiles": registry_files,
                             "buildDirectory": str(build_directory(root)), "inventoryOnly": True},
            "runnerAvailable": runner is not None, "canRun": runner is not None,
            "selectionReasons": reasons or [{
                "kind": "direct-selector", "selector": selector,
                "because": "Exact selector found in generated CTest metadata; execution must still prove it ran.",
            }],
        })
    matches = list({(x["kind"], x["name"], x["path"]): x for x in matches}.values())
    if not matches:
        raise HarnessError("TEST_NOT_FOUND", f"No exact test selector match for: {selector}",
                           {"selector": selector, "nextActions": ["Register an actual check; do not count an unknown selector as passed."]})
    if len(matches) != 1:
        raise HarnessError("TEST_AMBIGUOUS", f"Multiple exact tests match: {selector}", matches)
    return matches[0]


def ctest_build_identity(item: dict[str, Any]) -> dict[str, Any] | None:
    """Identify the configured tree, configuration and complete generated registry."""
    if item.get("kind") != "ctest":
        return None
    registration = item.get("registration", {})
    if not registration.get("buildDirectory"):
        # Low-level producers may be used to inspect an outcome without a
        # configured registry; such evidence cannot satisfy the run gate.
        return None
    build = Path(registration["buildDirectory"]).resolve()
    registry = []
    for path in sorted(build.rglob("CTestTestfile.cmake")):
        if path.is_file():
            registry.append({"path": path.relative_to(build).as_posix(),
                             "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
    argv = item["argv"]
    return {"buildDirectory": str(build),
            "configuration": argv[argv.index("-C") + 1] if "-C" in argv else None,
            "registry": registry}


def _execution_sources(root: Path, item: dict[str, Any]) -> list[dict[str, Any]]:
    paths = {str(r["path"]) for r in item.get("selectionReasons", []) if isinstance(r, dict) and r.get("path")}
    paths.update(path for path in item.get("scopePaths", []) if isinstance(path, str))
    if item.get("kind") in {"script", "python-unittest", "python-pytest", "runtime"}:
        paths.update(item.get("selectedTests", []))
    if item.get("kind") == "runtime":
        paths.update(item.get("runtimeInputs", []))
        paths.add(item["registration"]["exe"])
        paths.add(str(Path(item["registration"]["exe"]).parent / "qml-build.manifest"))
    if item.get("kind") == "journey" and isinstance(item.get("path"), str):
        paths.add(item["path"])
    if item.get("kind") == "ctest":
        paths.update(item.get("registration", {}).get("registryFiles", []))
    result = []
    for raw in sorted(paths):
        path = Path(raw)
        path = path if path.is_absolute() else root / path
        exists = path.is_file()
        result.append({"path": raw, "exists": exists,
                       "sha256": hashlib.sha256(path.read_bytes()).hexdigest() if exists else None})
    return result


def execute(root: Path, item: dict[str, Any], dry_run: bool) -> dict[str, Any]:
    root = root.resolve()
    data = dict(item)
    data.update({"dryRun": dry_run, "executed": False, "status": "PLANNED" if dry_run else "BLOCKED"})
    if dry_run:
        argv = item.get("argv", [])
        available = item.get("canRun", bool(argv) and _runner_available(argv[0]))
        data["canRun"] = available
        data["runnerAvailable"] = item.get("runnerAvailable", bool(argv) and _runner_available(argv[0]))
        if not available or item.get("kind") == "blocked":
            data["status"] = "BLOCKED"
        return data
    if item.get("kind") == "blocked" or item.get("canRun") is False:
        data.update({"exitCode": None, "error": item.get("error") or {
            "code": "RUNNER_MISSING", "message": "The selected check cannot execute in this environment."}})
        return data
    argv = list(item["argv"])
    if not argv or not _runner_available(argv[0]):
        data.update({"exitCode": None, "error": {"code": "RUNNER_MISSING", "message": f"Runner unavailable: {argv[0] if argv else ''}"}})
        return data
    evidence_dir = root / "artifacts" / "harness-checks" / f"check_{uuid.uuid4().hex}"
    evidence_dir.mkdir(parents=True, exist_ok=False)
    junit = evidence_dir / "junit.xml"
    if item.get("kind") == "ctest":
        argv.extend(["--output-junit", str(junit)])
    elif item.get("kind") == "python-pytest":
        argv.extend(["--junitxml", str(junit)])
    before = _execution_sources(root, item)
    build_before = ctest_build_identity(item)
    started = time.monotonic()
    data.update({"startedAt": datetime.now(timezone.utc).isoformat(), "inputSource": before,
                 "executionRoot": str(root), "executionEnvironment": dict(item.get("environment", {})),
                 "executionBuild": build_before,
                 "executed": True, "executionArgv": argv})
    try:
        if item.get("environment"):
            env = os.environ.copy()
            env.update(item["environment"])
            proc = subprocess.run(argv, cwd=root, env=env, text=True, encoding="utf-8",
                                  errors="replace", capture_output=True, timeout=1800)
        else:
            proc = run(argv, root, 1800)
        data.update({"exitCode": proc.returncode, "stdout": proc.stdout, "stderr": proc.stderr,
                     "status": "PASSED" if proc.returncode == 0 else "FAILED"})
    except (HarnessError, OSError, subprocess.TimeoutExpired) as exc:
        data.update({"exitCode": None, "status": "ERROR", "error": {
            "code": getattr(exc, "code", "CHECK_EXECUTION_ERROR"), "message": str(exc)},
            "stdout": "", "stderr": ""})
    data["durationSeconds"] = round(time.monotonic() - started, 6)
    data["sourceStable"] = (before == _execution_sources(root, item)
                            and build_before == ctest_build_identity(item))
    if item.get("kind") == "runtime" and data.get("status") == "PASSED":
        output = data.get("stdout", "")
        marker = "RUNTIME_CHECK_PASSED " + item["name"]
        lines = output.splitlines()
        sessions = [line.removeprefix("RUNTIME_SESSION ") for line in lines
                    if line.startswith("RUNTIME_SESSION ")]
        try:
            identity = json.loads(sessions[0]) if len(sessions) == 1 else {}
            pid = identity.get("pid")
            by_path = {row["path"]: row["sha256"] for row in before}
            exe = item["registration"]["exe"]
            manifest = Path(exe).parent / "qml-build.manifest"
            session_valid = (type(pid) is int and pid > 0 and
                identity.get("exe") == exe and
                bool(re.fullmatch(r"[a-f0-9]{64}", identity.get("exeSha256", ""))) and
                identity["exeSha256"] == by_path.get(exe) and
                bool(re.fullmatch(r"[a-f0-9]{64}", identity.get("qmlManifestSha256", ""))) and
                identity["qmlManifestSha256"] == by_path.get(str(manifest)) and
                bool(re.fullmatch(r"[a-f0-9]{64}", identity.get("qmlTreeSha256", ""))) and
                manifest.read_text(encoding="utf-8").splitlines() ==
                    ["schema=1", f"qmlTreeSha256={identity['qmlTreeSha256']}"] and
                identity.get("mode") == item["registration"]["mode"] and
                bool(re.fullmatch(r"harness-[a-f0-9]{32}", identity.get("tag", ""))) and
                identity.get("pipe") == "ColosseumLanista-" + identity["tag"] and
                identity.get("focusSeams") == item["registration"].get("env", {}).get("COLOSSEUM_AUTOMATION_FOCUS_SEAMS", "0") and
                bool(identity.get("appDataRoot")) and bool(identity.get("cacheRoot")))
        except (OSError, ValueError, TypeError, AttributeError, KeyError):
            session_valid = False
            pid = None
        if (not session_valid or marker not in lines or
                f"RUNTIME_TEARDOWN pid={pid} exited=true profiles_removed=true" not in lines or
                "RUNTIME_TEARDOWN_INCOMPLETE " in data.get("stderr", "")):
            data.update({"status": "INCOMPLETE", "error": {"code": "RUNTIME_EXECUTION_UNPROVEN",
                         "message": "Runtime check did not report a completed owned session."}})
    if item.get("kind") == "runtime" and data.get("exitCode") == SKIP_EXIT:
        data.update({"status": "SKIPPED", "error": {"code": "RUNTIME_SKIPPED",
                     "message": next((line for line in data.get("stdout", "").splitlines()
                                      if line.startswith("RUNTIME_CHECK_SKIPPED")), "Runtime prerequisite missing.")}})
    if item.get("kind") == "runtime" and data.get("status") == "FAILED":
        data["error"] = {"code": "RUNTIME_CHECK_FAILED", "message": data.get("stderr", "").strip().splitlines()[-1] if data.get("stderr", "").strip() else "Runtime check failed; inspect saved logs."}
    if not data["sourceStable"]:
        data.update({"status": "INVALIDATED", "error": {"code": "SOURCE_CHANGED_DURING_CHECK",
                    "message": "A selected source or check file changed while verification ran."}})
    if item.get("kind") == "ctest" and data.get("exitCode") == 0:
        try:
            cases = ET.parse(junit).getroot().findall(".//testcase")
            chosen = [case for case in cases if case.get("name") == item["name"]]
            passed = bool(chosen) and all(case.find("skipped") is None and case.find("failure") is None
                                          and case.find("error") is None for case in chosen)
            data["testCounts"] = {"recorded": len(cases), "selected": len(chosen),
                                  "skipped": sum(case.find("skipped") is not None for case in cases)}
        except (OSError, ET.ParseError):
            passed = False
        if not passed:
            data.update({"status": "INCOMPLETE", "error": {"code": "TEST_EXECUTION_UNPROVEN",
                        "message": "CTest exited zero but JUnit does not prove the selected test executed and passed."}})
    if item.get("kind") == "python-pytest" and data.get("exitCode") == 0:
        try:
            cases = ET.parse(junit).getroot().findall(".//testcase")
            skipped = sum(case.find("skipped") is not None for case in cases)
            failed = sum(case.find("failure") is not None or case.find("error") is not None for case in cases)
            data["testCounts"] = {"recorded": len(cases), "skipped": skipped, "failed": failed}
            passed = bool(cases) and skipped == 0 and failed == 0
        except (OSError, ET.ParseError):
            passed = False
        if not passed:
            data.update({"status": "INCOMPLETE", "error": {"code": "TEST_EXECUTION_UNPROVEN",
                        "message": "Pytest JUnit does not prove every selected test executed and passed."}})
    if item.get("kind") == "python-unittest" and data.get("exitCode") == 0:
        output = data.get("stdout", "") + data.get("stderr", "")
        match = re.search(r"Ran (\d+) tests?", output)
        skipped = re.search(r"OK \(skipped=(\d+)\)", output)
        if not match or int(match.group(1)) == 0 or (skipped and int(skipped.group(1)) > 0):
            data.update({"status": "INCOMPLETE", "error": {"code": "NO_TESTS_EXECUTED",
                        "message": "unittest reported no executed cases or one or more skipped cases."}})
    artifacts = []
    for stream in ("stdout", "stderr"):
        path = evidence_dir / f"{stream}.txt"
        raw = str(data.get(stream, "")).encode("utf-8")
        path.write_bytes(raw)
        artifacts.append({"kind": stream, "path": str(path.resolve()), "bytes": len(raw),
                          "sha256": hashlib.sha256(raw).hexdigest()})
    if junit.is_file():
        raw = junit.read_bytes()
        artifacts.append({"kind": "pytest-junit" if item.get("kind") == "python-pytest" else "ctest-junit", "path": str(junit.resolve()), "bytes": len(raw),
                          "sha256": hashlib.sha256(raw).hexdigest()})
    data["evidenceFiles"] = artifacts
    return data

def verify_plan(
    root: Path,
    map_path: str | None,
    paths: list[str] | None = None,
) -> tuple[list[dict[str, Any]], list[str]]:
    snapshot = repo_snapshot(root)
    explicit_scope = paths is not None
    paths = normalize_repo_paths(paths, "verification path") if explicit_scope else dirty_paths(snapshot)
    selector_order: list[str] = []
    reasons_by_selector: dict[str, list[dict[str, Any]]] = {}
    warnings: list[str] = []

    def choose(selector: str, reason: dict[str, Any]) -> None:
        key = selector.casefold()
        if key not in reasons_by_selector:
            selector_order.append(selector)
            reasons_by_selector[key] = []
        reasons_by_selector[key].append(reason)

    for path in paths:
        p = Path(path)
        if path.startswith("tools/colosseum-harness/agent_bridge/"):
            choose("bridge-unit-suite", {
                "kind": "bridge-contract", "path": path,
                "because": "Bridge changes require the MCP/HTTP/contract pytest suite.",
            })
        elif (path.startswith("tools/colosseum-harness/")
                and not path.startswith("tools/colosseum-harness/desktop/")
                or path in {"AGENTS.md", "CLAUDE.md", "GEMINI.md", ".mcp.json", "harness", "harness.cmd", "harness.py"}
                or path.startswith((".claude/", ".codex/", ".cursor/", ".gemini/"))):
            choose("harness-unit-suite", {
                "kind": "harness-contract", "path": path,
                "because": "Harness and agent-front-door changes run the Harness unit suite.",
            })
        if is_runtime_check(path) or (p.name.startswith("test_") and p.suffix.lower() in SCRIPT_SUFFIXES):
            choose(
                p.stem,
                {
                    "kind": "changed-test-script",
                    "path": path,
                    "because": "The changed file is itself an executable test script.",
                },
            )
        if path.startswith("tests/lanista_scenarios/") or path.startswith("native/devtools/Lanista"):
            choose(
                "test_lanista",
                {
                    "kind": "lanista-contract",
                    "path": path,
                    "because": "Lanista scenario/bridge changes require the existing Lanista contract gate.",
                },
            )

    if map_path or os.environ.get("COLOSSEUM_MAP"):
        try:
            _, doc = load_map(map_path)
            basis_head, _basis_branch = map_basis(doc)
            basis = doc.get("repo_basis")
            semantic = basis.get("semantic_worktree") if isinstance(basis, dict) else None
            freshness = (
                map_freshness(root, doc)
                if explicit_scope or isinstance(semantic, dict)
                else None
            )
            if freshness is not None and freshness.get("state") not in ("FRESH", "SECTION_DRIFT"):
                scope_label = "scoped " if explicit_scope else ""
                warnings.append(
                    f"Map ignored for {scope_label}verify: freshness is "
                    f"{freshness.get('state')} rather than FRESH."
                )
            elif (
                not explicit_scope
                and freshness is None
                and basis_head is not None
                and basis_head != snapshot["head"]
            ):
                warnings.append(
                    f"Map ignored for verify: stale basis {basis_head} != live HEAD {snapshot['head']}."
                )
            else:
                for path in paths:
                    try:
                        resolved = inspect_map(
                            doc,
                            path,
                            current_head=snapshot["head"],
                            freshness_state=(
                                freshness.get("state")
                                if isinstance(freshness, dict)
                                else None
                            ),
                        )
                    except HarnessError as exc:
                        warnings.append(f"No mapped verification for {path!r}: {exc.message}")
                        continue
                    entry = resolved.get("domain")
                    if not isinstance(entry, dict):
                        candidates = [
                            item for item in resolved.get("candidates", [])
                            if isinstance(item, dict) and isinstance(item.get("domain"), dict)
                        ]
                        if explicit_scope and candidates:
                            candidate_ids: list[str] = []
                            for candidate in candidates:
                                candidate_entry = candidate["domain"]
                                candidate_id = str(candidate_entry.get("id", "unknown"))
                                candidate_ids.append(candidate_id)
                                for ctest in candidate_entry.get("ctests", []):
                                    if isinstance(ctest, dict) and isinstance(ctest.get("name"), str):
                                        choose(
                                            ctest["name"],
                                            {
                                                "kind": "domain-ctest",
                                                "domain": candidate_id,
                                                "path": path,
                                                "because": (
                                                    f"{path} maps to shared domain {candidate_id}; "
                                                    "scoped verification unions all legitimate domains."
                                                ),
                                            },
                                        )
                                for check in candidate_entry.get("checks", []):
                                    if not isinstance(check, str):
                                        continue
                                    check_path = Path(check)
                                    if (
                                        is_runtime_check(check) or (check_path.name.startswith("test_")
                                        and check_path.suffix.lower() in SCRIPT_SUFFIXES)
                                    ):
                                        choose(
                                            check,
                                            {
                                                "kind": "domain-check",
                                                "domain": candidate_id,
                                                "path": path,
                                                "because": (
                                                    f"{path} maps to shared domain {candidate_id}; "
                                                    "scoped verification unions all legitimate domains."
                                                ),
                                            },
                                        )
                                for key in ("tests", "verification"):
                                    values = candidate_entry.get(key, [])
                                    if isinstance(values, list):
                                        for value in values:
                                            selector = None
                                            if isinstance(value, str):
                                                selector = value
                                            elif isinstance(value, dict):
                                                selector = value.get("selector") or value.get("test")
                                            if isinstance(selector, str):
                                                choose(
                                                    selector,
                                                    {
                                                        "kind": f"domain-{key}",
                                                        "domain": candidate_id,
                                                        "path": path,
                                                        "because": (
                                                            f"{path} maps to shared domain {candidate_id}; "
                                                            "scoped verification unions all legitimate domains."
                                                        ),
                                                    },
                                                )
                            warnings.append(
                                f"Map route for {path!r} is shared across {candidate_ids}; "
                                "scoped verification unioned every mapped domain."
                            )
                            continue

                        clear_winner = None
                        if candidates:
                            top = candidates[0]
                            second_score = int(candidates[1].get("score", 0)) if len(candidates) > 1 else 0
                            top_score = int(top.get("score", 0))
                            exact_evidence = any(
                                isinstance(ev, dict)
                                and ev.get("relation") == "exact"
                                and ev.get("kind") in {"owner", "entry_point", "source_root"}
                                for ev in top.get("evidence", [])
                            )
                            if exact_evidence and top_score >= second_score + 100:
                                clear_winner = top
                        if clear_winner is None:
                            candidate_ids = [
                                str(item.get("domain", {}).get("id"))
                                for item in candidates
                            ]
                            warnings.append(
                                f"Map route for {path!r} is shared across {candidate_ids}; no checks were guessed."
                            )
                            continue
                        entry = clear_winner["domain"]
                        warnings.append(
                            f"Map route for {path!r} is shared, but {entry.get('id')} "
                            f"is the clear exact-match winner "
                            f"(score {clear_winner.get('score')}); its checks were selected."
                        )

                    domain_id = str(entry.get("id", "unknown"))
                    for ctest in entry.get("ctests", []):
                        if isinstance(ctest, dict) and isinstance(ctest.get("name"), str):
                            choose(
                                ctest["name"],
                                {
                                    "kind": "domain-ctest",
                                    "domain": domain_id,
                                    "path": path,
                                    "because": f"{path} maps to {domain_id}, which declares this CTest surface.",
                                },
                            )
                    for check in entry.get("checks", []):
                        if not isinstance(check, str):
                            continue
                        check_path = Path(check)
                        if (
                            is_runtime_check(check) or (check_path.name.startswith("test_")
                            and check_path.suffix.lower() in SCRIPT_SUFFIXES)
                        ):
                            choose(
                                check,
                                {
                                    "kind": "domain-check",
                                    "domain": domain_id,
                                    "path": path,
                                    "because": f"{path} maps to {domain_id}, which declares this executable check.",
                                },
                            )
                    for key in ("tests", "verification"):
                        values = entry.get(key, [])
                        if isinstance(values, list):
                            for value in values:
                                selector = None
                                if isinstance(value, str):
                                    selector = value
                                elif isinstance(value, dict):
                                    selector = value.get("selector") or value.get("test")
                                if isinstance(selector, str):
                                    choose(
                                        selector,
                                        {
                                            "kind": f"domain-{key}",
                                            "domain": domain_id,
                                            "path": path,
                                            "because": f"{path} maps to {domain_id}, which declares this {key} selector.",
                                        },
                                    )
        except HarnessError as exc:
            warnings.append(f"Map ignored for verify: {exc.message}")

    plan = []
    for selector in selector_order:
        try:
            item = resolve_test(
                root,
                selector,
                reasons_by_selector.get(selector.casefold(), []),
            )
            item["selector"] = selector
            plan.append(item)
        except HarnessError as exc:
            warnings.append(f"Unresolved selector {selector!r}: {exc.message}")
            plan.append({
                "kind": "blocked", "name": selector, "selector": selector,
                "path": "", "argv": [], "selectedTests": [selector],
                "runnerAvailable": False, "canRun": False,
                "selectionReasons": reasons_by_selector.get(selector.casefold(), []),
                "error": {"code": exc.code, "message": exc.message, "details": exc.details},
            })
    covered = {reason.get("path") for item in plan for reason in item.get("selectionReasons", [])
               if isinstance(reason, dict)}
    for path in paths:
        if path not in covered:
            plan.append({
                "kind": "blocked", "name": path, "selector": f"unmapped:{path}", "path": path,
                "argv": [], "selectedTests": [], "canRun": False, "runnerAvailable": False,
                "selectionReasons": [{"kind": "unmapped-path", "path": path}],
                "error": {"code": "NO_VERIFICATION_FOR_PATH",
                          "message": f"No verification check covers changed path: {path}"},
            })
    if not plan:
        warnings.append("No executable verification surface was inferred; nothing was guessed.")
    return plan, warnings
