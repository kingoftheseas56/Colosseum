"""Local playback client using Colosseum's existing Lanista executable."""

import argparse
import json
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import uuid


REPO = Path(__file__).resolve().parents[2]


class LanistaError(RuntimeError):
    def __init__(self, code, message):
        super().__init__(f"{code}: {message}")
        self.code = code


def _runtime_env(executable, qml=None):
    env = os.environ.copy()
    cache = executable.parent / "CMakeCache.txt"
    if not cache.is_file():
        if qml is not None:
            raise ValueError(f"Cannot verify source checkout without {cache}. Build both targets from this checkout.")
        return env
    entries = {}
    for line in cache.read_text(encoding="utf-8").splitlines():
        key, separator, value = line.partition("=")
        if separator and ":" in key and not key.startswith(("#", "//")):
            entries[key.split(":", 1)[0]] = value
    if qml is not None:
        expected = qml.parents[1] / "native"
        actual = entries.get("CMAKE_HOME_DIRECTORY")
        if not actual or Path(actual).resolve() != expected:
            raise ValueError(f"{cache} was configured for a different checkout than {qml}")
    if os.name == "nt":
        # Test builds can have Qt DLLs beside the executable, outside the Qt kit.
        if entries.get("Qt6_ROOT"):
            qt = Path(entries["Qt6_ROOT"])
            if (qt / "bin/QtWebEngineProcess.exe").is_file():
                env["QTWEBENGINEPROCESS_PATH"] = str(qt / "bin/QtWebEngineProcess.exe")
                env["QTWEBENGINE_RESOURCES_PATH"] = str(qt / "resources")
                env["QTWEBENGINE_LOCALES_PATH"] = str(qt / "translations/qtwebengine_locales")
            for key, folder in (("QML_IMPORT_PATH", "qml"), ("QT_PLUGIN_PATH", "plugins")):
                env[key] = os.pathsep.join(filter(None, (str(qt / folder), env.get(key))))
        bins = [Path(entries[key]) / "bin" for key in ("LIBMPV_PREFIX", "MPVQT_PREFIX", "Qt6_ROOT")
                if entries.get(key)]
        env["PATH"] = os.pathsep.join([*(str(path) for path in bins if path.is_dir()),
                                       env.get("PATH", "")])
    return env


def profile_roots(tag):
    """Return the Windows folders that hold a tagged test profile."""
    if os.name != "nt":
        return []
    if "/" in tag or "\\" in tag:
        raise ValueError(f"tag must be a plain name: {tag}")
    return [Path(os.environ[key]) / "Brotherhood" / f"Colosseum-dltest-{tag}"
            for key in ("APPDATA", "LOCALAPPDATA")]


def remove_profile(tag):
    """Delete a finished run's profile. The caller must own it and have stopped the app."""
    for root in profile_roots(tag):
        # Helper processes can hold files for a moment after the app exits.
        deadline = time.monotonic() + 8
        while root.exists():
            try:
                # The prefix allows cached paths longer than 260 characters.
                shutil.rmtree("\\\\?\\" + str(root))
            except OSError as error:
                if time.monotonic() >= deadline:
                    print(f"profile left behind: {root} ({error})", file=sys.stderr)
                    break
                time.sleep(0.2)


def _request(lanista, pipe, command, *, env, **payload):
    args = [str(lanista), "--pipe", pipe, "--timeout", "15000", command]
    args.extend(f"{key}={value}" for key, value in payload.items())
    try:
        result = subprocess.run(args, env=env, capture_output=True, encoding="utf-8",
                                errors="replace", timeout=20)
    except subprocess.TimeoutExpired as error:
        raise LanistaError("TIMEOUT", f"Lanista timed out during {command}") from error
    try:
        reply = json.loads(result.stdout)
    except ValueError as error:
        detail = result.stderr.strip() or f"invalid Lanista output (exit {result.returncode})"
        raise LanistaError("INVALID_REPLY", detail) from error
    if not isinstance(reply, dict) or reply.get("seq") != 1:
        raise LanistaError("INVALID_REPLY", f"unexpected reply to {command}")
    if reply.get("type") == "error":
        raise LanistaError(reply.get("code", "INVALID_REPLY"), f"{command}: {reply.get('message', '')}")
    if reply.get("type") != "reply" or result.returncode:
        raise LanistaError("INVALID_REPLY", f"unexpected reply to {command}")
    return {key: value for key, value in reply.items() if key not in ("type", "seq")}


def _seek_seconds(value):
    seconds = float(value)
    if not math.isfinite(seconds) or seconds < 0:
        raise ValueError("seek seconds must be finite and nonnegative")
    return seconds


class LanistaPlayback:
    """Launch and control one isolated desktop Colosseum process in a with block."""

    def __init__(self, *, media_root, exe=None, lanista=None, qml=None, profile=None,
                 keep_profile=False):
        self._profile = profile
        self._keep_profile = keep_profile
        self._tag = None
        if exe is None:
            exe = _default_build() / ("colosseum-developer.exe" if os.name == "nt" else "colosseum")
            qml = qml or REPO / "qml" / "Main.qml"
        lanista = lanista or Path(exe).parent / _exe_name("lanista")
        self.exe = Path(exe).resolve(strict=True)
        self.lanista = Path(lanista).resolve(strict=True)
        self.media_root = Path(media_root).resolve(strict=True)
        if not self.media_root.is_dir():
            raise ValueError("media_root must be a directory")
        self.qml = Path(qml).resolve(strict=True) if qml else None
        self._process = None
        self._identity = {}
        self._lanista_env = _runtime_env(self.lanista)
        self.pipe = None

    def __enter__(self):
        if self._process is not None:
            raise RuntimeError("the playback context is already active")
        tag = f"playback-{uuid.uuid4().hex}"
        if self._profile is not None:
            self._profile.prepare(tag)
        self._tag = tag
        self.pipe = f"ColosseumLanista-{tag}"
        env = _runtime_env(self.exe, self.qml)
        for key in ("COLOSSEUM_LANISTA_WRITE", "COLOSSEUM_LANISTA_SELFTEST", "COLOSSEUM_LIVEPP_RUNTIME"):
            env.pop(key, None)
        env.update(COLOSSEUM_APPDATA_TAG=tag, COLOSSEUM_LANISTA_PIPE=self.pipe,
                   COLOSSEUM_LANISTA_DRIVE="1", COLOSSEUM_PLAYER1="1",
                   COLOSSEUM_PLAYBACK_MEDIA_ROOT=str(self.media_root),
                   QT_FORCE_STDERR_LOGGING="1", QML_DISABLE_DISK_CACHE="1")
        args = [str(self.exe)]
        if self.qml:
            args.append(str(self.qml))
        self._process = subprocess.Popen(args, env=env, stdout=subprocess.DEVNULL)
        try:
            ping = self._wait_for_ping()
            if (ping.get("pid") != self._process.pid or ping.get("pipe") != self.pipe
                    or not isinstance(ping.get("sessionId"), str) or not ping["sessionId"]):
                raise LanistaError("IDENTITY_MISMATCH", "pipe did not identify the launched app")
            self._identity = {"expectedPid": ping["pid"], "expectedSessionId": ping["sessionId"]}
            storage = self._call("get-state")
            marker = f"Colosseum-dltest-{tag}"
            if any(marker not in Path(storage.get(key, "")).parts for key in ("appDataRoot", "cacheRoot")):
                raise LanistaError("ISOLATION_FAILED", "app did not report isolated data and cache roots")
            if self._profile is not None:
                self._profile.verify(storage)
            deadline = time.monotonic() + 15
            while True:
                discovery = self.commands()
                if discovery.get("enabled") is True:
                    break
                reason = discovery.get("reason", "PLAYBACK_DISABLED")
                if reason != "APP_NOT_READY" or time.monotonic() >= deadline:
                    raise LanistaError(reason, discovery.get("message", "playback is disabled"))
                time.sleep(0.2)
        except BaseException:
            self.__exit__(None, None, None)
            raise
        return self

    def __exit__(self, *_exception):
        process = self._process
        self._process = None
        self._identity = {}
        if process is not None and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)

        if process is not None and self._profile is not None:
            self._profile.cleanup()
        elif process is not None and not self._keep_profile:
            remove_profile(self._tag)

    def _wait_for_ping(self):
        # A cold disk can take more than two 15-second pings. Retry only
        # this process's read-only ping, never the launch or a mutation.
        deadline = time.monotonic() + 60
        while self._process.poll() is None:
            try:
                return _request(self.lanista, self.pipe, "ping", env=self._lanista_env)
            except LanistaError as error:
                if error.code not in ("NO_PIPE", "TIMEOUT") or time.monotonic() >= deadline:
                    raise
                time.sleep(0.2)
        raise LanistaError("APP_EXITED", f"app exited during startup (code {self._process.returncode})")

    def _call(self, command, **payload):
        if self._process is None or not self._identity:
            raise RuntimeError("use LanistaPlayback in a with block")
        return _request(self.lanista, self.pipe, command, env=self._lanista_env,
                        **self._identity, **payload)

    def commands(self):
        return self._call("playback.commands")

    def app_commands(self):
        """List the actions provided by this build's World modules."""
        return self._call("app.commands")["commands"]

    def call(self, action, /, **args):
        """Invoke a named World command in this isolated launch."""
        encoded = json.dumps(args, allow_nan=False, separators=(",", ":"))
        deadline = time.monotonic() + 20
        while True:
            try:
                return self._call("app.call", action=action, args=encoded)["result"]
            except LanistaError as error:
                if error.code != "APP_NOT_READY" or time.monotonic() >= deadline:
                    raise
                time.sleep(0.2)

    def open(self, path):
        path = Path(path).resolve(strict=True)
        if not path.is_file() or self.media_root not in path.parents:
            raise ValueError("open requires a file inside media_root")
        deadline = time.monotonic() + 15
        while True:
            try:
                return self._call("playback.open", path=path)
            except LanistaError as error:
                if error.code != "APP_NOT_READY" or time.monotonic() >= deadline:
                    raise
                time.sleep(0.2)

    def state(self, session_id=None):
        payload = {} if session_id is None else {"sessionId": session_id}
        return self._call("playback.state", **payload)

    def pause(self, session_id):
        return self._call("playback.pause", sessionId=session_id)

    def resume(self, session_id):
        return self._call("playback.resume", sessionId=session_id)

    def seek(self, session_id, seconds):
        return self._call("playback.seek", sessionId=session_id, seconds=_seek_seconds(seconds))

    def wait_for_state(self, session_id, condition):
        deadline = time.monotonic() + 15
        while True:
            state = self.state(session_id)
            if state.get("sessionId") != session_id or state["status"] in ("error", "ended"):
                raise LanistaError("PLAYBACK_FAILED", f"unexpected playback state {state}")
            if condition(state):
                return state
            if time.monotonic() >= deadline:
                raise LanistaError("PLAYBACK_TIMEOUT", f"last playback state {state}")
            time.sleep(0.2)


def _smoke(args, *, profile=None):
    video = Path(args.path).resolve(strict=True)
    with LanistaPlayback(exe=args.exe, lanista=args.lanista, qml=args.qml,
                         media_root=args.media_root or video.parent, profile=profile) as player:
        opened = player.open(video)
        session = opened["sessionId"]
        playing = player.wait_for_state(
            session, lambda state: state["status"] == "playing"
            and state["positionSeconds"] > 0 and state["durationSeconds"] > 0)
        if playing["durationSeconds"] < 15:
            raise ValueError("smoke requires a playable video at least 15 seconds long")
        player.wait_for_state(session, lambda state: state["status"] == "playing"
                              and state["positionSeconds"] > playing["positionSeconds"])
        player.pause(session)
        paused = player.wait_for_state(session, lambda state: state["status"] == "paused")
        time.sleep(0.4)
        held = player.state(session)
        if held["status"] != "paused" or abs(held["positionSeconds"] - paused["positionSeconds"]) > 0.15:
            raise LanistaError("PLAYBACK_FAILED", f"pause did not hold at {paused}: {held}")
        target = 8.0
        player.seek(session, target)
        sought = player.wait_for_state(session, lambda state: state["status"] == "paused"
                                      and abs(state["positionSeconds"] - target) < 0.75)
        player.resume(session)
        resumed = player.wait_for_state(session, lambda state: state["status"] == "playing"
                                      and state["positionSeconds"] > sought["positionSeconds"] + 0.25)
        replacement = player.open(video)
        if not replacement.get("sessionId") or replacement["sessionId"] == session:
            raise LanistaError("PLAYBACK_FAILED", "reopening the video did not issue a new session ID")
        try:
            player.pause(session)
        except LanistaError as error:
            if error.code != "SESSION_MISMATCH":
                raise
        else:
            raise LanistaError("PLAYBACK_FAILED", "a replaced session could still pause playback")
        return {"opened": opened, "playing": playing, "paused": paused,
                "sought": sought, "resumed": resumed, "replacement": replacement,
                "staleSessionRejected": True}


def _default_build():
    return REPO / os.environ.get("COLOSSEUM_DEV_BUILD_DIR", "native/build-msvc")


def _exe_name(name):
    return name + ".exe" if os.name == "nt" else name


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__,
                                     epilog="Pass a video path by itself to smoke-check the default build.")
    parser.add_argument("--lanista", help="path to the built Lanista executable")
    parser.add_argument("--pipe", help="local Lanista pipe for individual requests")
    parser.add_argument("--pid", type=int, help="expected app PID from Lanista ping")
    parser.add_argument("--process-session", help="expected app launch sessionId from Lanista ping")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("commands", help="discover playback commands")
    commands.add_parser("open").add_argument("path")
    commands.add_parser("state").add_argument("session_id", nargs="?")
    for name in ("pause", "resume", "seek"):
        command = commands.add_parser(name)
        command.add_argument("session_id")
        if name == "seek":
            command.add_argument("seconds", type=float)
    smoke = commands.add_parser("smoke", help="check playback in a disposable app process")
    smoke.add_argument("--exe", help="path to the built Colosseum executable")
    smoke.add_argument("--qml", help="path to source Main.qml when using a source-tree build")
    smoke.add_argument("--media-root", help="allowed media directory (defaults to video parent)")
    smoke.add_argument("path", help="local video at least 15 seconds long")
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) == 1 and not argv[0].startswith("-") and argv[0] not in commands.choices:
        argv = ["smoke", *argv]
    args = parser.parse_args(argv)

    try:
        if args.command == "smoke":
            result = _smoke(args)
        else:
            if not args.pipe:
                parser.error("individual commands require --pipe")
            payload = {}
            if args.command != "commands":
                if not args.pid or args.pid < 0 or not args.process_session:
                    parser.error("playback requests require --pid and --process-session")
                payload.update(expectedPid=args.pid, expectedSessionId=args.process_session)
            if args.command == "open":
                payload["path"] = Path(args.path).absolute()
            if getattr(args, "session_id", None) is not None:
                payload["sessionId"] = args.session_id
            if args.command == "seek":
                payload["seconds"] = _seek_seconds(args.seconds)
            lanista = Path(args.lanista or _default_build() / _exe_name("lanista")).resolve(strict=True)
            result = _request(lanista, args.pipe, f"playback.{args.command}",
                              env=_runtime_env(lanista), **payload)
    except (LanistaError, OSError, ValueError) as error:
        print(json.dumps({"error": getattr(error, "code", "CLIENT_ERROR"),
                          "message": str(error)}), file=sys.stderr)
        return 1
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
