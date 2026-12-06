"""Run one declarative runtime check in a fresh, owned app session."""
from __future__ import annotations

import argparse
import ast
import importlib.util
import json
from pathlib import Path
import sys
import traceback

from harness.runtime import AppRunner, RuntimeUnavailable, executable, validate_env, build_binding

SKIP_EXIT = 77


def metadata(path):
    """Read literal metadata without importing or running the check at plan time."""
    values = {}
    for node in ast.parse(path.read_text(encoding="utf-8"), filename=str(path)).body:
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name) and target.id in {"MODE", "DOMAINS", "ENV"}:
                    if target.id in values:
                        raise ValueError(f"{path}: duplicate {target.id}")
                    values[target.id] = ast.literal_eval(node.value)
    if values.get("MODE") not in ("offscreen", "desktop"):
        raise ValueError(f"{path}: declare MODE = 'offscreen' or 'desktop'")
    domains = values.get("DOMAINS")
    if not isinstance(domains, (list, tuple)) or not domains or not all(
            isinstance(x, str) and x for x in domains):
        raise ValueError(f"{path}: declare nonempty DOMAINS")
    values['ENV'] = validate_env(values.get('ENV', {}))
    return values


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--check", required=True, type=Path)
    parser.add_argument("--build-dir", type=Path)
    parser.add_argument("--desktop", action="store_true")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    path = args.check.resolve()
    try:
        if not __debug__:
            raise RuntimeError("Runtime assertions require Python without -O")
        if path.parent != (root / "tests/runtime").resolve() or not path.name.startswith("check_"):
            raise ValueError("Only repository tests/runtime/check_*.py can be launched")
        info = metadata(path)
        desktop = info["MODE"] == "desktop"
        if desktop and not args.desktop:
            raise RuntimeUnavailable("Desktop check refused without explicit --desktop")
        # In particular, --desktop on verify does NOT switch offscreen checks to the desktop.
        if not executable(root, args.build_dir).is_file():
            raise RuntimeUnavailable(f"Built app not found: {executable(root, args.build_dir)}")
        sys.path.insert(0, str(path.parent))
        spec = importlib.util.spec_from_file_location(path.stem, path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with AppRunner(root, build_dir=args.build_dir, desktop=desktop, check_env=info["ENV"]) as app:
            module.check(app)
        try:
            unchanged = build_binding(root, app.exe) == app.binding
        except RuntimeUnavailable as exc:
            raise RuntimeError("Build/QML binding lost during runtime check") from exc
        if not unchanged:
            raise RuntimeError("Executable, QML tree or manifest changed during runtime check")
        print("RUNTIME_CHECK_PASSED " + path.stem, flush=True)
        return 0
    except RuntimeUnavailable as exc:
        print("RUNTIME_CHECK_SKIPPED " + str(exc), flush=True)
        return SKIP_EXIT
    except Exception:
        traceback.print_exc()
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
