#!/usr/bin/env python3
"""Launch the MCP bridge without requiring uv; --install provisions local dependencies."""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import venv


def environment(root: Path, executable: Path) -> dict[str, str]:
    env = os.environ.copy()
    source = root / "tools/colosseum-harness/agent_bridge/src"
    env["PYTHONPATH"] = str(source) + (os.pathsep + env["PYTHONPATH"] if env.get("PYTHONPATH") else "")
    env["COLOSSEUM_HARNESS_COMMAND_JSON"] = json.dumps([
        str(executable), str(root / "tools/colosseum-harness/run.py"),
        "--root", str(root), "--map",
        str(root / "tools/colosseum-harness/intelligence/colosseum-map.json")])
    env.setdefault("COLOSSEUM_HARNESS_TIMEOUT_SECONDS", "120")
    return env


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true",
                        help="Install locked bridge dependencies into agent_bridge/.venv, then exit.")
    parser.add_argument("--check", action="store_true",
                        help="Report dependency/launcher readiness without starting the bridge.")
    args, bridge_args = parser.parse_known_args(argv)
    root = Path(os.environ.get("COLOSSEUM_ROOT") or Path(__file__).resolve().parents[2]).expanduser().resolve()
    project = root / "tools/colosseum-harness/agent_bridge"
    venv_root = project / ".venv"
    venv_python = venv_root / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    if args.install:
        if bridge_args:
            parser.error("--install cannot be combined with bridge server arguments")
        requirements = project / "requirements.txt"
        if not requirements.is_file():
            print("Missing agent_bridge/requirements.txt; restore the Harness package before installing.", file=sys.stderr)
            return 2
        if not venv_python.is_file():
            print("Creating the bridge's local Python environment.", file=sys.stderr)
            venv.EnvBuilder(with_pip=True).create(venv_root)
        env = os.environ.copy()
        temp = venv_root / ".tmp"
        temp.mkdir(exist_ok=True)
        for key in ("TMP", "TEMP", "TMPDIR"):
            env[key] = str(temp)
        result = subprocess.run([str(venv_python), "-m", "pip", "install",
            "--disable-pip-version-check", "--no-cache-dir", "--require-hashes", "-r", str(requirements)],
            cwd=project, env=env, stdout=sys.stderr, stderr=sys.stderr, check=False)
        if result.returncode:
            return result.returncode
        print("Bridge dependencies installed locally. Reopen the client or run this launcher.", file=sys.stderr)
        return 0
    executable = venv_python if venv_python.is_file() else Path(sys.executable)
    env = environment(root, executable)
    probe = subprocess.run([str(executable), "-c",
        "import importlib.util; raise SystemExit(0 if importlib.util.find_spec('mcp') else 1)"],
        cwd=root, env=env, capture_output=True, text=True, check=False)
    ready = probe.returncode == 0
    if args.check:
        print(json.dumps({"ready": ready, "root": str(root), "python": str(executable),
            "installCommand": f"python {str(Path(__file__).resolve())} --install"}))
        return 0 if ready else 2
    if not ready:
        print("MCP dependencies are missing. The CLI still works with Python alone. Run: "
              "python tools/colosseum-harness/start_bridge.py --install", file=sys.stderr)
        return 2
    return subprocess.call([str(executable), "-m", "colosseum_agent_bridge", *bridge_args],
                           cwd=root, env=env)


if __name__ == "__main__":
    raise SystemExit(main())
