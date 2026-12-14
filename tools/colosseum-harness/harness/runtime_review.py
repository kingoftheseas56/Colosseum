"""Run change-scoped Windows journeys against a Developer Edition build."""
from __future__ import annotations

from contextlib import redirect_stdout
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from .build_tree import APP_EXECUTABLE_NAMES, file_hash, select_build
from .journeys import load_scenario
from .repo import HarnessError, git, normalize_repo_paths, repo_snapshot
from .runtime import AppRunner, LanistaError, RuntimeUnavailable, build_binding
from .verification import execute


RUNTIME_ROOTS = ("native/", "qml/", "assets/", "resources/")
ANDROID_RUNTIME_ROOTS = ("native/platform/android/", "qml/+android/")
RUNTIME_ENTRY_POINTS = {
    ".github/workflows/windows-runtime-proof.yml",
    ".github/actions/windows-desktop-kit/action.yml",
    "tools/colosseum-harness/harness/runtime.py",
    "tools/colosseum-harness/harness/runtime_process.py",
    "tools/colosseum-harness/harness/runtime_review.py",
}
OBSERVATIONS = {"qml-get", "ui-wait-for", "ui-query", "ui-snapshot", "dump-ui",
                "invoke-read", "vault-forensics"}


def review_plan(root: Path, base: str) -> dict:
    head = git(root, "rev-parse", "HEAD")
    base_commit = git(root, "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}")
    merge_base = git(root, "merge-base", base_commit, head)
    # Treat both ends of a rename as changed, including moves out of the app.
    changed = git(root, "diff", "--name-only", "--no-renames", "-z", merge_base, head, "--")
    paths = sorted(path for path in changed.split("\0") if
                   path in RUNTIME_ENTRY_POINTS or
                   (path.startswith(RUNTIME_ROOTS) and not path.startswith(ANDROID_RUNTIME_ROOTS)
                    and not path.lower().endswith(".md")))
    journeys = []
    covered = set()
    for path in sorted((root / "tests/lanista_scenarios").glob("*.json")) if paths else ():
        scenario = load_scenario(path)
        covers = scenario.get("covers", [])
        if not isinstance(covers, list):
            raise HarnessError("JOURNEY_COVERAGE_INVALID", f"Expected a list of source paths in {path.name}.")
        matched = sorted(set(paths).intersection(normalize_repo_paths(covers, "journey coverage path")))
        if not matched:
            continue
        if not any(_asserts_app_state(step) for step in scenario["steps"]):
            raise HarnessError("JOURNEY_ASSERTION_REQUIRED",
                               f"{path.name} must assert an observed application state.")
        if path.resolve() != path:
            raise HarnessError("JOURNEY_PATH_REDIRECTED", f"Use a checked-in scenario file: {path.name}.")
        shell_state = scenario.get("shellState", {})
        if not isinstance(shell_state, dict):
            raise HarnessError("JOURNEY_API_ASSERTION_INVALID", f"Expected a shellState object in {path.name}.")
        journeys.append({"path": path.relative_to(root).as_posix(), "covers": matched,
                         "sha256": file_hash(path), "steps": len(scenario["steps"]),
                         "shellState": shell_state})
        covered.update(matched)
    return {"base": merge_base, "head": head, "paths": paths, "journeys": journeys,
            "uncoveredPaths": sorted(set(paths) - covered)}


def _asserts_app_state(step):
    return (isinstance(step, dict) and step.get("cmd") in OBSERVATIONS and
            isinstance(step.get("expect"), list) and any(
                isinstance(assertion, dict) and isinstance(assertion.get("path"), str) and
                assertion["path"].split(".", 1)[0] not in {"", "type", "seq", "code", "message"}
                for assertion in step["expect"]))


def developer_tree(root, build_dir):
    tree = select_build(root, build_dir)
    if tree.app_executable().name.casefold() != APP_EXECUTABLE_NAMES[1]:
        raise HarnessError("DEVELOPER_BUILD_REQUIRED", "Select a Developer Edition build, not Consumer Edition.")
    return tree


def kit_environment(tree):
    settings = tree.settings
    qt = settings.get("Qt6_ROOT")
    if not qt and settings.get("Qt6_DIR") and len(Path(settings["Qt6_DIR"]).parents) > 2:
        qt = str(Path(settings["Qt6_DIR"]).parents[2])
    prefixes = [Path(settings[key]) for key in ("MPVQT_PREFIX", "LIBMPV_PREFIX") if settings.get(key)]
    if qt:
        prefixes.insert(0, Path(qt))
    parts = [str(p / "bin") for p in prefixes if (p / "bin").is_dir()]
    parts.extend(str(p) for p in prefixes if (p / "libmpv-2.dll").is_file())
    overrides = {"PATH": os.pathsep.join([*parts, os.environ.get("PATH", "")])}
    if qt:
        for key, folder in (("QT_PLUGIN_PATH", "plugins"), ("QML_IMPORT_PATH", "qml")):
            overrides[key] = os.pathsep.join(filter(None, (str(Path(qt) / folder), os.environ.get(key))))
    return overrides


def _require_clean(root, plan):
    snapshot = repo_snapshot(root)
    if snapshot.get("head") != plan["head"] or snapshot.get("dirtyKnown") is False or snapshot["dirty"]:
        raise HarnessError("RUNTIME_REVIEW_SOURCE_CHANGED",
                           "Use a clean checkout of the commit being reviewed.", snapshot.get("dirty"))


def _run_journey(root, tree, journey, desktop):
    exe = tree.app_executable()
    lanista = tree.executable("lanista.exe")
    scenario = root / journey["path"]
    if file_hash(scenario) != journey["sha256"]:
        raise HarnessError("RUNTIME_REVIEW_SOURCE_CHANGED", f"Scenario changed: {scenario}.")
    with TemporaryDirectory(prefix="colosseum-review-media-") as media, redirect_stdout(sys.stderr):
        # AppRunner owns the job, pipe and profile. The CLI attaches only to that pipe.
        with AppRunner(root, build_dir=tree.directory, desktop=desktop, media_root=media,
                       runtime_env=kit_environment(tree)) as app:
            result = execute(root, {
                "kind": "journey", "path": journey["path"],
                "argv": [str(lanista), "--pipe", app.pipe, "run", str(scenario)],
                "scopePaths": journey["covers"],
                "journeyInputs": [str(exe), str(lanista), str(tree.cache)],
                "environment": {key: app.env[key] for key in
                                ("PATH", "QT_PLUGIN_PATH", "QML_IMPORT_PATH") if key in app.env},
            }, dry_run=False)
            summary = f"{journey['steps']} steps, 0 failed"
            if (result["status"] != "PASSED" or not result.get("sourceStable") or
                    summary not in result.get("stdout", "").splitlines()):
                raise HarnessError("RUNTIME_JOURNEY_UNPROVEN", f"Lanista did not pass {journey['path']}.",
                                   {"evidenceFiles": result.get("evidenceFiles", []),
                                    "outputTail": result.get("stdout", "")[-1600:],
                                    "error": result.get("error")})
            commands = app.app_commands()
            if not any(isinstance(command, dict) and command.get("name") == "shell.state"
                       for command in commands):
                raise HarnessError("APPLICATION_API_UNPROVEN", "Lanista did not advertise its shell API.")
            api_evidence = {"availableCommands": len(commands)}
            if journey["shellState"]:
                api_evidence["shellState"] = app.wait_until(
                    lambda: _observe_shell(app, journey["shellState"]),
                    description="expected state from the application API",
                )
            return {"scenario": journey, "session": app.identity,
                    "api": api_evidence, "execution": {key: result[key] for key in
                        ("startedAt", "durationSeconds", "status", "sourceStable", "evidenceFiles")}}


def _observe_shell(app, expected):
    try:
        shell = app.app_call("shell.state")
    except LanistaError as exc:
        if exc.code == "APP_NOT_READY":
            return None
        raise
    if isinstance(shell, dict) and all(key in shell and shell[key] == value
                                       for key, value in expected.items()):
        return shell
    return None


def verify_review(root, plan, *, build_dir=None, desktop=False):
    if os.name != "nt":
        raise HarnessError("RUNTIME_REVIEW_WINDOWS_REQUIRED", "Run this proof on Windows.")
    _require_clean(root, plan)
    tree = developer_tree(root, build_dir)
    cmake = tree.command("CMAKE_COMMAND", "cmake")
    if not cmake:
        raise HarnessError("RUNNER_MISSING", "CMake is required to build the reviewed source.")
    argv = [cmake, "--build", str(tree.directory), "--target", "colosseum_runtime_ready", "lanista"]
    if tree.multi_config:
        argv.extend(["--config", tree.configuration])
    if subprocess.run(argv, cwd=root, stdout=sys.stderr, stderr=sys.stderr, timeout=7200).returncode:
        raise HarnessError("RUNTIME_REVIEW_BUILD_FAILED", "The Developer Edition build failed.")
    _require_clean(root, plan)
    tree = developer_tree(root, tree.directory)
    exe = tree.app_executable()
    binding = build_binding(root, exe)
    # A just-executed build and a matching QML manifest are different evidence.
    binding.pop("nativeSourceProvenance")
    binding["buildCommand"] = argv
    binding["lanistaSha256"] = file_hash(tree.executable("lanista.exe"))
    results = [_run_journey(root, tree, journey, desktop) for journey in plan["journeys"]]
    _require_clean(root, plan)
    after = build_binding(root, exe)
    if (any(after[key] != binding[key] for key in after if key != "nativeSourceProvenance") or
            file_hash(tree.executable("lanista.exe")) != binding["lanistaSha256"]):
        raise HarnessError("RUNTIME_REVIEW_BUILD_CHANGED", "Build outputs changed during verification.")
    return {**plan, "status": "PASSED", "build": binding, "results": results}


def runtime_review(root, base, *, dry_run, build_dir=None, desktop=False):
    plan = review_plan(root, base)
    if plan["uncoveredPaths"]:
        raise HarnessError("RUNTIME_JOURNEY_REQUIRED",
                           "Add or extend a Lanista scenario with assertions and exact covers paths.",
                           {"uncoveredPaths": plan["uncoveredPaths"]})
    if not plan["paths"]:
        return {**plan, "status": "NO_WINDOWS_RUNTIME_CHANGES"}
    if dry_run:
        return {**plan, "status": "PLANNED"}
    try:
        return verify_review(root, plan, build_dir=build_dir, desktop=desktop)
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        if isinstance(exc, HarnessError):
            raise
        code = "RUNTIME_REVIEW_UNAVAILABLE" if isinstance(exc, RuntimeUnavailable) else "RUNTIME_REVIEW_FAILED"
        raise HarnessError(code, str(exc)) from exc
