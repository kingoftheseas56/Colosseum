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
from functools import cached_property
from pathlib import Path
from typing import Any
import xml.etree.ElementTree as ET

from .repo import HarnessError, dirty_paths, norm, normalize_repo_paths, repo_snapshot, run
from .intelligence import inspect_map, load_map, map_basis, map_freshness
from .build_tree import file_hash, select_build, validate_build, validate_app_executable
from .routing import try_remote
from runtime_check import metadata as runtime_metadata, SKIP_EXIT

SCRIPT_SUFFIXES = {".ps1", ".py", ".mjs", ".js"}


def build_directory(root: Path) -> Path:
    """Return the verified build directory for compatibility callers."""
    return select_build(root).directory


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


def _source_files(area: Path):
    for directory, dirs, files in os.walk(area):
        if "CMakeCache.txt" in files:
            dirs.clear()
            continue
        dirs[:] = [name for name in dirs if not name.lower().startswith(("build", "."))
                   and name not in {"node_modules", "__pycache__"}]
        yield Path(directory), files


def discover_scripts(root: Path) -> list[Path]:
    areas = [root / "tests", root / "tools" / "colosseum-harness" / "tests",
             root / "tools" / "colosseum-harness" / "intelligence"]
    return sorted({directory / name for area in areas for directory, files in _source_files(area)
                   for name in files if name.startswith("test_") and Path(name).suffix.lower() in SCRIPT_SUFFIXES
                   and (directory / name).is_file()})


def discover_ctest_names(root: Path) -> list[str]:
    """Best-effort source inventory only; foreach and helper expansion need CMake."""
    names: set[str] = set()
    pattern = re.compile(r'add_test\s*\(\s*NAME\s+(?:"([^"]+)"|([A-Za-z0-9_.:+-]+))', re.I)
    for top in ("tests", "native", "server"):
        for directory, files in _source_files(root / top):
            if "CMakeLists.txt" not in files:
                continue
            try:
                for match in pattern.finditer((directory / "CMakeLists.txt").read_text(encoding="utf-8", errors="replace")):
                    name = next(value for value in match.groups() if value)
                    if "$" not in name:
                        names.add(name)
            except OSError:
                pass
    return sorted(names)


def _display(root: Path, path: Path) -> str:
    return path.relative_to(root).as_posix() if path.is_relative_to(root) else str(path)


def discover_built_ctest_registry(root: Path) -> tuple[list[str], list[str]]:
    inventory = Discovery(root)
    (entries, files), issue = inventory.configured_tests
    if issue:
        raise issue
    return sorted(match[0].name for match in entries.values()), [_display(root, path) for path in files]


def find_ctest_runner(root: Path, build=None) -> str | None:
    explicit = os.environ.get("CTEST_COMMAND")
    if explicit:
        return str(Path(explicit).resolve()) if Path(explicit).is_file() else shutil.which(explicit)
    return (build or select_build(root)).command("CMAKE_CTEST_COMMAND", "ctest")


def ctest_environment(tree) -> dict[str, str] | None:
    """Add the library folders a check needs, read from the build's CMake cache."""
    qt_dir = tree.settings.get("Qt6_DIR", "")
    if not qt_dir or qt_dir.endswith("-NOTFOUND"):
        return None
    env = os.environ.copy()
    qt = Path(qt_dir).parents[2]  # <qt>/lib/cmake/Qt6
    prefixes = [tree.settings.get(key) for key in ("MPVQT_PREFIX", "LIBMPV_PREFIX")]
    folders = [qt / "bin", *(Path(value) / "bin" for value in prefixes if value), tree.directory]
    env["PATH"] = os.pathsep.join([*(str(f) for f in folders if f.is_dir()), env.get("PATH", "")])
    env.setdefault("QML_IMPORT_PATH", str(qt / "qml"))
    env.setdefault("QT_PLUGIN_PATH", str(qt / "plugins"))
    return env


class Discovery:
    """Lazy, request-local inventory. Reopen the live tree across execution boundaries."""

    def __init__(self, root: Path, build_dir=None, desktop=False, *, configuration=None):
        self.root = root.resolve()
        self.build_dir = build_dir
        self.desktop = desktop
        self.configuration = configuration

    @cached_property
    def scripts(self):
        index: dict[str, list[Path]] = {}
        for path in discover_scripts(self.root):
            for key in {norm(path.relative_to(self.root).as_posix()), path.name.casefold(), path.stem.casefold()}:
                index.setdefault(key, []).append(path)
        return index

    @cached_property
    def source_tests(self):
        return {name.casefold(): name for name in discover_ctest_names(self.root)}

    @cached_property
    def runtime_checks(self):
        directory = self.root / "tests/runtime"
        index: dict[str, list[Path]] = {}
        for path in directory.glob("check_*.py"):
            if not path.is_file():
                continue
            for key in {norm(path.relative_to(self.root).as_posix()), path.name.casefold(),
                        path.stem.casefold(), path.stem.removeprefix("check_").casefold()}:
                index.setdefault(key, []).append(path)
        return index

    @cached_property
    def build(self):
        try:
            return select_build(self.root, self.build_dir, configuration=self.configuration), None
        except HarnessError as exc:
            return None, exc

    @cached_property
    def configured_tests(self):
        tree, issue = self.build
        if tree is None:
            return ({}, {}), issue
        try:
            return tree.registry, None
        except HarnessError as exc:
            return ({}, {}), exc

    @cached_property
    def ctest_runner(self):
        tree, _ = self.build
        return find_ctest_runner(self.root, tree) if tree is not None else None


def next_actions(code: str) -> list[str]:
    if code in {"BUILD_DIRECTORY_UNCONFIGURED", "TEST_REGISTRY_UNAVAILABLE", "TEST_REGISTRY_EMPTY",
                "TEST_NOT_REGISTERED_IN_BUILD"}:
        return [
            "On Windows, preview cold setup with python harness.py prepare --path FILE --dry-run.",
            "Use the matching configured CMake tree with --build-dir DIR or COLOSSEUM_BUILD_DIR.",
            "Configure this checkout's development build with BUILD_TESTING=ON if its CTest registry is absent.",
        ]
    if code.startswith("BUILD_CONFIGURATION_") or code == "TEST_CONFIGURATION_UNAVAILABLE":
        return ["Set COLOSSEUM_BUILD_CONFIG to the intended configuration from CMakeCache.txt."]
    if code.startswith("BUILD_DIRECTORY_") or code in {"TEST_REGISTRY_FOREIGN", "TEST_EXECUTABLE_FOREIGN",
                                                      "BUILD_OUTPUT_OUTSIDE_TREE"}:
        return ["Choose or reconfigure a CMake tree in its original directory for this checkout."]
    if code == "TEST_EXECUTABLE_MISSING":
        return ["Preview a focused build with python harness.py prepare --test SELECTOR --dry-run, then use --run to build."]
    if code in {"RUNTIME_EXECUTABLE_MISSING", "RUNTIME_MANIFEST_MISSING"}:
        return ["Preview with python harness.py prepare --target colosseum --dry-run, then use --run to build."]
    if code == "MAP_NOT_AUTHORITATIVE":
        return ["Inspect the live source and refresh the intelligence map before relying on its verification routes."]
    if code == "RUNTIME_DESKTOP_REQUIRED":
        return ["Use --desktop only when this check is authorized to open a desktop window."]
    if code == "RUNNER_MISSING":
        return ["Install the required runner or select its installed path. Set CTEST_COMMAND for CTest."]
    if code in {"TEST_NOT_FOUND", "NO_VERIFICATION_FOR_PATH"}:
        return ["Inspect the source and select an existing check explicitly."]
    return []


def error_data(error: HarnessError) -> dict[str, Any]:
    details = dict(error.details) if isinstance(error.details, dict) else {}
    details.setdefault("nextActions", next_actions(error.code))
    return {"code": error.code, "message": error.message, "details": details}


def blocker_groups(items: list[dict[str, Any]]) -> list[dict[str, Any]]:
    groups: dict[str, dict[str, Any]] = {}
    for item in items:
        issue = item.get("error")
        if not isinstance(issue, dict):
            if item.get("status") != "FAILED":
                continue
            issue = {"code": "CHECK_FAILED", "message": "A selected check exited unsuccessfully. Inspect its saved logs."}
        code = issue["code"]
        group = groups.setdefault(code, {"code": code, "count": 0, "selectors": [],
                                        "message": issue["message"], "nextActions": next_actions(code)})
        group["count"] += 1
        selector = item.get("selector") or item.get("name")
        if selector:
            group["selectors"].append(selector)
        details = issue.get("details")
        if isinstance(details, dict):
            for action in details.get("nextActions", []):
                if action not in group["nextActions"]:
                    group["nextActions"].append(action)
    return list(groups.values())


def blocked_check(selector, error, reasons=None):
    return {"kind": "blocked", "name": selector, "selector": selector, "path": "", "argv": [],
            "selectedTests": [selector], "runnerAvailable": False, "canRun": False,
            "selectionReasons": reasons or [], "error": error_data(error)}


def is_runtime_check(path: str | Path) -> bool:
    p = Path(str(path).replace("\\", "/"))
    return p.parent.as_posix() == "tests/runtime" and p.name.startswith("check_") and p.suffix == ".py"


def configure_runtime(root: Path, item: dict[str, Any], *, build_dir=None, desktop=False, inventory=None):
    if item.get("kind") != "runtime":
        return item
    inventory = inventory or Discovery(root, build_dir, desktop)
    tree, issue = inventory.build
    exe = None
    item["argv"] = list(item["runtimeArgv"])
    item["registration"].pop("buildDirectory", None)
    item["registration"].pop("cmakeCache", None)
    if tree is not None:
        try:
            exe = tree.app_executable()
        except HarnessError as exc:
            issue = exc
        item["argv"] += ["--build-dir", str(tree.directory)]
        item["registration"].update(buildDirectory=str(tree.directory), cmakeCache=str(tree.cache))
    if inventory.desktop:
        item["argv"].append("--desktop")
    item["registration"]["exe"] = str(exe) if exe else None
    if item["registration"]["mode"] == "desktop" and not inventory.desktop:
        issue = HarnessError("RUNTIME_DESKTOP_REQUIRED", "Desktop runtime check requires explicit --desktop.")
    elif not item["runnerAvailable"]:
        issue = HarnessError("RUNNER_MISSING", "Runtime check wrapper is missing.")
    elif os.name != "nt":
        issue = HarnessError("RUNTIME_UNAVAILABLE", "Windows named-pipe runtime is not qualified on this platform.")
    elif exe is not None and not exe.is_file():
        issue = HarnessError("RUNTIME_EXECUTABLE_MISSING", f"Built app not found: {exe}")
    elif exe is not None and not (exe.parent / "qml-build.manifest").is_file():
        issue = HarnessError("RUNTIME_MANIFEST_MISSING", f"Runtime build's QML manifest is missing: {exe.parent}")
    item["canRun"] = issue is None
    if issue:
        item["error"] = error_data(issue)
    else:
        item.pop("error", None)
    return item


def resolve_runtime(root: Path, selector: str, reasons=None, *, inventory=None):
    inventory = inventory or Discovery(root)
    directory = root / "tests/runtime"
    matches = inventory.runtime_checks.get(norm(selector), [])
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
    return configure_runtime(root, item, inventory=inventory)


def resolve_test(root: Path, selector: str,
                 selection_reasons: list[dict[str, Any]] | None = None,
                 *, inventory: Discovery | None = None) -> dict[str, Any]:
    inventory = inventory or Discovery(root)
    root = inventory.root
    query = norm(selector)
    reasons = list(selection_reasons or [])
    matches: list[dict[str, Any]] = []
    runtime = resolve_runtime(root, selector, reasons, inventory=inventory)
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
    for path in inventory.scripts.get(query, []):
        rel = path.relative_to(root).as_posix()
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
    # Source declarations are incomplete when CMake generates names through loops or helpers.
    selector_key = selector.strip().casefold()
    source_match = inventory.source_tests.get(selector_key)
    (entries, files), registry_issue = inventory.configured_tests
    tree, _ = inventory.build
    registry_files = [_display(root, path) for path in files]
    built_matches = entries.get(selector_key, [])
    mapped_ctest = any(reason["kind"] == "domain-ctest" for reason in reasons)
    if len(built_matches) > 1:
        raise HarnessError("TEST_AMBIGUOUS", f"Multiple generated CTest entries match: {selector}")
    if not built_matches and (source_match or mapped_ctest):
        if registry_issue and registry_issue.code != "BUILD_DIRECTORY_UNCONFIGURED":
            raise registry_issue
        code = "TEST_NOT_REGISTERED_IN_BUILD" if files else "TEST_REGISTRY_UNAVAILABLE"
        message = (f"CTest selector is absent from the configured registry: {selector}" if files else
                   f"No usable CTest registry for {selector}.")
        details = {"selector": selector, "sourceRegistered": bool(source_match),
                   "generatedRegistryFiles": registry_files}
        if tree is not None:
            details["buildDirectory"] = str(tree.directory)
        elif registry_issue:
            details.update(registry_issue.details or {})
        raise HarnessError(code, message, details)
    if not built_matches:
        raise HarnessError("TEST_NOT_FOUND", f"No exact test selector match for: {selector}",
                           {"selector": selector, "nextActions": next_actions("TEST_NOT_FOUND")})
    entry = built_matches[0]
    runner = inventory.ctest_runner
    exe, issue = tree.test_executable(entry)
    executable_available = issue is None
    if issue is None and runner is None:
        issue = HarnessError("RUNNER_MISSING", "CTest is unavailable. Set CTEST_COMMAND.")
    argv = [runner or "ctest", "--test-dir", str(tree.directory),
            "--no-tests=error", "-R", f"^{re.escape(entry.name)}$", "--output-on-failure"]
    if tree.multi_config:
        argv.extend(["-C", tree.configuration])
    result = {
        "kind": "ctest", "name": entry.name, "path": "tests/CMakeLists.txt", "argv": argv,
        "selectedTests": [entry.name],
        "registration": {"kind": "ctest", "sourceCMake": bool(source_match),
                         "generatedBuildRegistry": True, "registryFiles": registry_files,
                         "buildDirectory": str(tree.directory), "configuration": tree.configuration,
                         "executable": str(exe) if exe else None,
                         "executableAvailable": executable_available,
                         "nativeSourceProvenance": "unverified", "inventoryOnly": True},
        "runnerAvailable": runner is not None, "canRun": issue is None,
        "selectionReasons": reasons or [{
            "kind": "direct-selector", "selector": selector,
            "because": "Exact selector found in generated CTest metadata.",
        }],
    }
    if issue:
        result["error"] = error_data(issue)
    return result


def _run_preparation(root: Path, argv: list[str], env: dict[str, str], phase: str):
    log = root / "artifacts" / "harness-checks" / f"prepare-{phase}-{uuid.uuid4().hex}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    try:
        with log.open("wb") as stream:
            result = subprocess.run(argv, cwd=root, env={**os.environ, **env}, stdout=stream,
                                    stderr=subprocess.STDOUT, timeout=1800, check=False)
        return str(log), result.returncode, None
    except (OSError, subprocess.TimeoutExpired) as exc:
        return str(log), None, str(exc)


def _prepare_targets(inventory: Discovery, targets: list[str], selectors: list[str], *, scoped: bool):
    tree, _ = inventory.build
    outputs = {}
    blocked = []
    runnable_external = []
    for selector in selectors:
        try:
            item = resolve_test(inventory.root, selector, inventory=inventory)
            registration = item.get("registration", {})
            if item["kind"] != "ctest" or not registration.get("executable"):
                raise HarnessError("PREPARE_TARGET_UNRESOLVED", f"No configured CMake executable target for {selector}.")
            executable = Path(registration["executable"])
            if scoped and not executable.is_relative_to(tree.directory) and registration["executableAvailable"]:
                runnable_external.append(selector)
                continue
            target = executable.stem if executable.suffix.lower() == ".exe" else executable.name
            if not executable.is_relative_to(tree.directory) or target not in tree.targets:
                raise HarnessError("PREPARE_TARGET_UNRESOLVED",
                                   f"CMake target for {selector} is unproven. Use --target for a known target.")
            targets = [*targets, target]
            outputs[selector] = executable
        except HarnessError as exc:
            if not scoped:
                raise
            blocked.append(blocked_check(selector, exc))
    targets = list(dict.fromkeys(targets))
    unknown = [target for target in targets if target not in tree.targets]
    if unknown:
        raise HarnessError("PREPARE_TARGET_UNKNOWN", f"Targets absent from the configured CMake graph: {', '.join(unknown)}.")
    return targets, outputs, blocked, runnable_external


def prepare(root: Path, *, targets: list[str], selectors: list[str], paths: list[str],
            map_path: str | None, build_dir: str | None, dry_run: bool) -> dict[str, Any]:
    """Prepare only CMake targets selected explicitly or by scoped verification."""
    if not dry_run and os.environ.get("COLOSSEUM_HARNESS_READ_ONLY") == "1":
        raise HarnessError("READ_ONLY", "Read-only Harness cannot prepare a build.")
    inventory = Discovery(root, build_dir)
    warnings = []
    if paths:
        paths = normalize_repo_paths(paths, "preparation path")
        plan, warnings = verify_plan(root, map_path, paths, inventory=inventory)
        selectors = [item["selector"] for item in plan if item["kind"] == "ctest" or
                     any(reason.get("kind") == "domain-ctest" for reason in item["selectionReasons"])]
        if any(item["kind"] == "runtime" for item in plan):
            targets = ["colosseum"]
        if not selectors and not targets:
            raise HarnessError("PREPARE_SCOPE_EMPTY", "The supplied paths select no native targets.",
                               {"nextActions": ["Use verify --path FILE --dry-run to see this scope's checks."]})

    tree, issue = inventory.build
    data = {"dryRun": dry_run, "executed": False, "prepared": False, "configured": False,
            "configureRequired": tree is None, "targets": targets, "tests": selectors,
            "paths": paths, "warnings": warnings, "verificationPerformed": False}
    if issue:
        if issue.code != "BUILD_DIRECTORY_UNCONFIGURED" or os.name != "nt" or not (root / "dev.bat").is_file():
            raise issue
        directory = Path(issue.details["buildDirectory"])
        if not directory.is_relative_to(root) or (directory.exists() and (
                not directory.is_dir() or any(directory.iterdir()))):
            raise HarnessError("BUILD_DIRECTORY_UNPROVEN",
                               f"Cold preparation requires an empty or new directory in this checkout: {directory}")
        if not paths and selectors and any(selector.strip().casefold() not in inventory.source_tests
                                          for selector in selectors):
            raise HarnessError("PREPARE_SCOPE_EMPTY", "A cold --test selector must be declared in source. Use --path for mapped checks.")
        configure = ["cmd.exe", "/d", "/c", ".\\dev.bat", "--configure-only"]
        extra_env = {"COLOSSEUM_DEV_BUILD_DIR": str(directory)}
        data.update(command=configure, configureCommand=configure, buildDirectory=str(directory),
                    buildTestingRequested=True, targetResolution="after-configure", environment=extra_env)
        if dry_run:
            return data
        log, status, failure = _run_preparation(root, configure, extra_env, "configure")
        data.update(configureLog=log, configureExitCode=status, executed=True)
        if failure or status != 0:
            data["error"] = error_data(HarnessError("PREPARE_CONFIGURE_FAILED", failure or f"Configuration exited {status}."))
            return data
        inventory = Discovery(root, directory)
        tree, issue = inventory.build
        if issue:
            data["error"] = error_data(issue)
            return data
        if tree.settings.get("BUILD_TESTING", "").casefold() != "on":
            data["error"] = error_data(HarnessError("PREPARE_CONFIGURE_FAILED", "CMake did not enable BUILD_TESTING."))
            return data
        data["configured"] = True

    if selectors and tree.settings.get("BUILD_TESTING", "").casefold() == "off":
        raise HarnessError("TEST_REGISTRY_UNAVAILABLE", "CTest is disabled in the selected build. Reconfigure it with BUILD_TESTING=ON.")

    try:
        _, registry_issue = inventory.configured_tests
        if registry_issue:
            raise registry_issue
        targets, outputs, blocked, external = _prepare_targets(inventory, targets, selectors, scoped=bool(paths))
        if not targets:
            raise HarnessError("PREPARE_NO_TARGETS", "No configured native target can be prepared for these checks.")
        runner = tree.command("CMAKE_COMMAND", "cmake")
        if not runner:
            raise HarnessError("RUNNER_MISSING", "CMake is unavailable from the cache and PATH.")
    except HarnessError as exc:
        if not data["configured"]:
            raise
        data["error"] = error_data(exc)
        return data
    argv = [runner, "--build", str(tree.directory), "--target", *targets]
    if tree.multi_config:
        argv += ["--config", tree.configuration]
    data.update(command=argv, buildDirectory=str(tree.directory), configuration=tree.configuration,
                targets=targets, targetResolution="resolved", externalTests=external, blockers=blocker_groups(blocked))
    env = {}
    actual = argv
    compiler = Path(tree.settings.get("CMAKE_CXX_COMPILER", ""))
    if (os.name == "nt" and tree.settings.get("CMAKE_GENERATOR") == "Ninja"
            and compiler.name.lower() == "cl.exe" and (root / "dev.bat").is_file()):
        # Exact target names came from CMake's configuration and passed its target-name allowlist.
        actual = ["cmd.exe", "/d", "/c", ".\\dev.bat", "--harness-build-targets"]
        env = {"COLOSSEUM_DEV_BUILD_DIR": str(tree.directory), "COLOSSEUM_DEV_HARNESS_CMAKE": runner,
               "COLOSSEUM_DEV_HARNESS_TARGETS": " ".join(targets)}
        data.update(executionCommand=actual, environment=env)
    if dry_run:
        return data
    log, status, failure = _run_preparation(root, actual, env, "build")
    data.update(log=log, executed=True, exitCode=status)
    if failure or status != 0:
        data["error"] = error_data(HarnessError("PREPARE_FAILED", failure or f"CMake exited with code {status}."))
        return data
    try:
        refreshed = Discovery(root, tree.directory, configuration=tree.configuration)
        for selector, executable in outputs.items():
            current = resolve_test(root, selector, inventory=refreshed)["registration"]
            if current.get("executable") != str(executable) or not current.get("executableAvailable"):
                raise HarnessError("PREPARE_OUTPUT_MISSING", f"Build succeeded but the expected executable for {selector} is unavailable.")
        validate_build(root, tree.directory, configuration=tree.configuration)
    except HarnessError as exc:
        data["error"] = error_data(exc)
        return data
    data["prepared"] = True
    return data


def ctest_build_identity(root: Path, item: dict[str, Any], *, tree=None) -> dict[str, Any] | None:
    """Bind checkout, configuration and generated registry; executable bytes are execution inputs."""
    if item.get("kind") != "ctest":
        return None
    registration = item.get("registration", {})
    if not registration.get("buildDirectory"):
        return None
    if tree is None:
        tree = validate_build(root, Path(registration["buildDirectory"]),
                              configuration=registration.get("configuration"))
    _, files = tree.registry
    return {"buildDirectory": str(tree.directory), "sourceDirectory": str(tree.source),
            "configuration": tree.configuration, "cacheSha256": tree.cache_sha256,
            "registry": [{"path": path.relative_to(tree.directory).as_posix(), "sha256": digest}
                         for path, digest in files.items()]}


def ctest_identity_is_current(root: Path, build: dict[str, Any]) -> bool:
    try:
        current = ctest_build_identity(root, {"kind": "ctest", "registration": build})
    except (HarnessError, OSError, KeyError, TypeError, ValueError):
        return False
    return current == build


def _execution_sources(root: Path, item: dict[str, Any]) -> list[dict[str, Any]]:
    paths = {str(r["path"]) for r in item.get("selectionReasons", []) if isinstance(r, dict) and r.get("path")}
    paths.update(path for path in item.get("scopePaths", []) if isinstance(path, str))
    if item.get("kind") in {"script", "python-unittest", "python-pytest", "runtime"}:
        paths.update(item.get("selectedTests", []))
    if item.get("kind") == "runtime":
        paths.update(item.get("runtimeInputs", []))
        if exe := item["registration"].get("exe"):
            paths.update([exe, str(Path(exe).parent / "qml-build.manifest")])
        if cache := item["registration"].get("cmakeCache"):
            paths.add(cache)
    if item.get("kind") == "journey" and isinstance(item.get("path"), str):
        paths.add(item["path"])
        paths.update(item.get("journeyInputs", []))
    if item.get("kind") == "ctest":
        registration = item.get("registration", {})
        paths.update(registration.get("registryFiles", []))
        if exe := registration.get("executable"):
            paths.add(exe)
    result = []
    for raw in sorted(paths):
        path = Path(raw)
        path = path if path.is_absolute() else root / path
        exists = path.is_file()
        result.append({"path": raw, "exists": exists,
                       "sha256": file_hash(path) if exists else None})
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
            data.setdefault("error", error_data(HarnessError("RUNNER_MISSING",
                                                            "The selected check cannot execute in this environment.")))
        return data
    if item.get("kind") == "blocked" or item.get("canRun") is False:
        data.update({"exitCode": None, "error": item.get("error") or {
            "code": "RUNNER_MISSING", "message": "The selected check cannot execute in this environment."}})
        return data
    argv = list(item["argv"])
    if not argv or not _runner_available(argv[0]):
        data.update({"exitCode": None, "error": {"code": "RUNNER_MISSING", "message": f"Runner unavailable: {argv[0] if argv else ''}"}})
        return data
    try:
        registration = item.get("registration", {})
        build_before = tree = None
        if item.get("kind") == "ctest" and registration.get("buildDirectory"):
            tree = validate_build(root, Path(registration["buildDirectory"]),
                                  configuration=registration.get("configuration"))
            build_before = ctest_build_identity(root, item, tree=tree)
            entries = tree.registry[0].get(item["name"].casefold(), [])
            if len(entries) != 1:
                raise HarnessError("TEST_REGISTRY_CHANGED", "CTest registration changed after planning.")
            exe, issue = tree.test_executable(entries[0])
            if issue:
                raise issue
            if str(exe) != registration.get("executable"):
                raise HarnessError("TEST_REGISTRY_CHANGED", "CTest command changed after planning.")
        if item.get("kind") == "runtime" and registration.get("buildDirectory"):
            validate_app_executable(root, Path(registration["exe"]))
        before = _execution_sources(root, item)
    except (HarnessError, OSError) as exc:
        issue = exc if isinstance(exc, HarnessError) else HarnessError("CHECK_INPUT_UNAVAILABLE", str(exc))
        data.update({"exitCode": None, "error": error_data(issue)})
        return data
    evidence_dir = root / "artifacts" / "harness-checks" / f"check_{uuid.uuid4().hex}"
    evidence_dir.mkdir(parents=True, exist_ok=False)
    junit = evidence_dir / "junit.xml"
    if item.get("kind") == "ctest":
        argv.extend(["--output-junit", str(junit)])
    elif item.get("kind") == "python-pytest":
        argv.extend(["--junitxml", str(junit)])
    started = time.monotonic()
    data.update({"startedAt": datetime.now(timezone.utc).isoformat(), "inputSource": before,
                 "executionRoot": str(root), "executionEnvironment": dict(item.get("environment", {})),
                 "executionBuild": build_before,
                 "executed": True, "executionArgv": argv})
    try:
        proc = try_remote(root, item, argv, data)
        if proc is not None:
            data["executionRoot"] = "temporary snapshot on " + data["routing"]["destination"]
        elif item.get("environment"):
            env = os.environ.copy()
            env.update(item["environment"])
            proc = subprocess.run(argv, cwd=root, env=env, text=True, encoding="utf-8",
                                  errors="replace", capture_output=True, timeout=1800)
        elif tree is not None and (qt_env := ctest_environment(tree)):
            proc = run(argv, root, 1800, env=qt_env)
        else:
            proc = run(argv, root, 1800)
        data.update({"exitCode": proc.returncode, "stdout": proc.stdout, "stderr": proc.stderr,
                     "status": "PASSED" if proc.returncode == 0 else "FAILED"})
    except (HarnessError, OSError, subprocess.TimeoutExpired) as exc:
        data.update({"exitCode": None, "status": "ERROR", "error": {
            "code": getattr(exc, "code", "CHECK_EXECUTION_ERROR"), "message": str(exc)},
            "stdout": "", "stderr": ""})
    data["durationSeconds"] = round(time.monotonic() - started, 6)
    try:
        data["sourceStable"] = (before == _execution_sources(root, item)
                                and (build_before is None or ctest_identity_is_current(root, build_before)))
    except OSError:
        data["sourceStable"] = False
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
                bool(re.fullmatch(r"[a-f0-9]{64}", identity.get("cmakeCacheSha256", ""))) and
                identity["cmakeCacheSha256"] == by_path.get(item["registration"].get("cmakeCache")) and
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

def verify_plan(root: Path, map_path: str | None, paths: list[str] | None = None,
                *, inventory: Discovery | None = None, snapshot=None, metadata=None) -> tuple[list[dict[str, Any]], list[str]]:
    inventory = inventory or Discovery(root)
    snapshot = snapshot or repo_snapshot(root)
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
                or path in {"AGENTS.md", "CLAUDE.md", "GEMINI.md", ".mcp.json", "harness", "harness.cmd", "harness.py", "dev.bat"}
                or path.startswith((".claude/", ".codex/", ".cursor/", ".gemini/"))):
            choose("harness-unit-suite", {
                "kind": "harness-contract", "path": path,
                "because": "Harness and agent-front-door changes run the Harness unit suite.",
            })
        elif is_runtime_check(path) or (p.name.startswith("test_") and p.suffix.lower() in SCRIPT_SUFFIXES):
            choose(
                p.stem,
                {
                    "kind": "changed-test-script",
                    "path": path,
                    "because": "The changed file is itself an executable test script.",
                },
            )
        if path.startswith("qml/lanista/") and p.suffix == ".js":
            choose("test_lanista_app_contract", {
                "kind": "lanista-app-contract", "path": path,
                "because": "Lanista application modules must register unique, discoverable commands.",
            })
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
            if metadata is not None:
                metadata["mapFreshness"] = freshness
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
                inventory=inventory,
            )
            item["selector"] = selector
            plan.append(item)
        except HarnessError as exc:
            if exc.code in {"TEST_NOT_FOUND", "TEST_AMBIGUOUS", "TEST_OUTSIDE_REPO"}:
                warnings.append(f"Unresolved selector {selector!r}: {exc.message}")
            plan.append(blocked_check(selector, exc, reasons_by_selector.get(selector.casefold())))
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
