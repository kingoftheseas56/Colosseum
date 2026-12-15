"""Local automation for the installed Colosseum Developer Edition."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
BIN = ROOT / "native/build-msvc"
APP = BIN / "colosseum-developer.exe"
LANISTA = BIN / "lanista.exe"
CLIENT = HERE / "lanista_playback.py"
RUNTIME = BIN / "scripts/vinyl/runtime/python.exe"


def emit(**fields):
    print(json.dumps(fields, allow_nan=False, separators=(",", ":")), flush=True)


class TestProfile:
    """Only remove a fresh, identity-verified launch after its process stops."""

    def prepare(self, tag):
        import winreg

        self.verified = False
        marker = "Colosseum-dltest-" + tag
        self.roots = []
        for key in ("APPDATA", "LOCALAPPDATA"):
            parent = (Path(os.environ[key]) / "Brotherhood").resolve()
            root = parent / marker
            try:
                root.lstat()
            except FileNotFoundError:
                self.roots.append(root)
            else:
                raise RuntimeError(f"Refusing existing profile: {root}")
        self.registry = "Software\\Brotherhood\\" + marker
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, self.registry):
                raise RuntimeError(f"Refusing existing profile: {self.registry}")
        except FileNotFoundError:
            pass

    def verify(self, storage):
        for key, root in zip(("appDataRoot", "cacheRoot"), self.roots):
            if not Path(storage[key]).resolve().is_relative_to(root):
                raise RuntimeError(f"Unexpected profile location for {key}")
        self.verified = True

    def cleanup(self):
        if self.verified:
            from harness.runtime import _delete_registry_tree, _remove_profile, _retry_cleanup

            self.verified = False
            for root in self.roots:
                _retry_cleanup(lambda: _remove_profile(root))
            _retry_cleanup(lambda: _delete_registry_tree(self.registry))


def agent_reply(full, **reply):
    text = json.dumps(reply, allow_nan=False, separators=(",", ":"))
    if full or len(text) <= 4096:
        print(text, flush=True)
        return
    # Never repeat a mutation just to retrieve a larger response.
    try:
        with tempfile.NamedTemporaryFile(mode="w", prefix="ColosseumDev-reply-",
                                         suffix=".json", delete=False, encoding="utf-8") as f:
            f.write(text)
        emit(ok=reply["ok"], external=True, chars=len(text), file=f.name,
             **{k: reply[k] for k in ("error", "matched") if k in reply})
    except OSError:
        print(text, flush=True)  # preserve the actual outcome if storage fails


def agent(app, commands, error_type, *, full=False):
    names = sorted(entry["name"] for entry in commands)
    if full:
        emit(ready=True, commands=commands)
    else:
        emit(ready=True, commands=names, describe="exact name or namespace",
             options=["fields", "expect"])
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if not isinstance(request, dict):
                raise ValueError("Expected a JSON object")
            if request.keys() == {"describe"}:
                key = request["describe"]
                if not isinstance(key, str) or not key:
                    raise ValueError("Expected a command name or namespace")
                matches = [c for c in commands if c["name"] == key or c["name"].startswith(key + ".")]
                if not matches:
                    raise ValueError("Unknown command or namespace")
                agent_reply(full, ok=True, commands=matches)
                continue
            if request.keys() - {"action", "args", "fields", "expect"}:
                raise ValueError("Expected action with optional args, fields and expect")
            action = request.get("action")
            args = request.get("args", {})
            fields = request.get("fields", [])
            expect = request.get("expect", {})
            if not isinstance(action, str) or action not in names:
                raise ValueError("Use a name from the discovered commands")
            if not isinstance(args, dict):
                raise ValueError("args must be an object")
            if not isinstance(fields, list) or not all(isinstance(k, str) for k in fields):
                raise ValueError("fields must be an array of names")
            if not isinstance(expect, dict) or ("expect" in request and not expect):
                raise ValueError("expect must be a nonempty object")
            result = app.call(action, **args)
            if not fields and not expect:
                agent_reply(full, ok=True, result=result)
                continue
            data = result if isinstance(result, dict) else {}
            keys = dict.fromkeys([*fields, *expect])
            for key in ("accepted", "error"):
                if key in data:
                    keys[key] = None
            missing = [k for k in keys if k not in data]
            observed = {k: data[k] for k in keys if k in data}
            # Compare JSON types too. True and 1 are equal in Python.
            matched = not missing and all(
                json.dumps(data[k], sort_keys=True) == json.dumps(v, sort_keys=True)
                for k, v in expect.items())
            check = {"ok": matched, "result": observed}
            if expect:
                check["matched"] = matched
            if not matched:
                check.update(error="MISSING_FIELD" if missing else "EXPECTATION_FAILED",
                             missing=missing, actionReturned=True)
            agent_reply(full, **check)
        except (ValueError, error_type) as error:
            agent_reply(full, ok=False, error=getattr(error, "code", "INVALID_REQUEST"), message=str(error))


def main():
    parser = argparse.ArgumentParser(prog="ColosseumDev", description=__doc__,
        epilog="Each live session uses a fresh profile. App actions can access providers.")
    modes = parser.add_subparsers(dest="mode", required=True)
    modes.add_parser("inspect", help="read the running daily Developer window without taking control")
    modes.add_parser("verify", help="check installed hashes and isolated startup with the Harness")
    modes.add_parser("doctor", help="check installed paths without opening the app")
    modes.add_parser("commands", help="discover app and playback commands in a test launch")
    smoke = modes.add_parser("smoke", help="check shell state or test local playback")
    smoke.add_argument("video", nargs="?", type=Path, help="local test clip at least 15 seconds long")
    session = modes.add_parser("agent", help="send one JSON request per line until EOF",
        description='Read the ready line, then send e.g. {"action":"shell.state","args":{}}. '
                    'Each reply has ok and result or error. EOF stops this test launch.')
    session.add_argument("--full", action="store_true", help="emit full schemas and unbounded responses")
    session.add_argument("--media-root", type=Path, help="dedicated test directory (default empty)")
    args = parser.parse_args()

    files = [APP, LANISTA, RUNTIME, CLIENT, HERE / "colosseum_dev.py", ROOT / "ColosseumDev.cmd"]
    missing = [str(path) for path in files if not path.is_file()]
    if missing:
        emit(ok=False, error="INCOMPLETE_INSTALL", root=str(ROOT), missing=missing)
        return 1

    # Embedded Python's isolated search path excludes the script directory.
    sys.path.insert(0, str(HERE))
    import lanista_playback as client

    if args.mode == "doctor":
        emit(ok=True, root=str(ROOT), app=str(APP), lanista=str(LANISTA),
             python=str(RUNTIME), client=str(CLIENT), dailyPipe="ColosseumDeveloperLanista", commands=list(modes.choices))
        return 0

    # Do not inherit developer overrides pointing into another checkout or profile.
    for key in list(os.environ):
        if key.startswith(("COLOSSEUM_", "QML_", "QML2_", "QT_PLUGIN_", "QTWEBENGINE")):
            del os.environ[key]

    try:
        if args.mode == "inspect":
            pipe = "ColosseumDeveloperLanista"
            ping = client._request(LANISTA, pipe, "ping", env=os.environ)
            if ping["pipe"] != pipe or ping["gates"]["drive"] or ping["gates"]["write"]:
                raise RuntimeError("Expected a read-only Developer Edition session")
            state = client._request(LANISTA, pipe, "get-state", env=os.environ, expectedPid=ping["pid"],
                                    expectedSessionId=ping["sessionId"])
            if Path(state["appDataRoot"]).name != "Colosseum Developer":
                raise RuntimeError("Unexpected profile on developer pipe")
            emit(ok=True, pid=ping["pid"], windows=state["windows"], build=ping["build"])
            return 0
        if args.mode == "verify":
            from harness.installed import verify
            emit(ok=True, **verify(ROOT))
            return 0
        if args.mode == "smoke" and args.video:
            options = argparse.Namespace(exe=APP, lanista=LANISTA, qml=None, media_root=None, path=args.video)
            emit(**client._smoke(options, profile=TestProfile()))
            return 0

        with tempfile.TemporaryDirectory(prefix="ColosseumDev-") as empty:
            media_root = args.media_root if args.mode == "agent" and args.media_root else empty
            with client.LanistaPlayback(exe=APP, lanista=LANISTA, media_root=media_root, profile=TestProfile()) as app:
                commands = app.app_commands()
                if not commands:
                    raise ValueError("No app commands available")
                if args.mode == "agent":
                    agent(app, commands, client.LanistaError, full=args.full)
                elif args.mode == "commands":
                    emit(ok=True, commands=commands, playback=app.commands())
                else:
                    state = app.call("shell.state")
                    if not isinstance(state, dict) or not state:
                        raise ValueError("Expected shell state")
                    emit(ok=True, commandCount=len(commands), state=state)
    except (RuntimeError, OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        emit(ok=False, error=getattr(error, "code", "CLIENT_ERROR"), message=str(error))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
