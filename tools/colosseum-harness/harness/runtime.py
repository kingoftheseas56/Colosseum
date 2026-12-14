"""Disposable, PID-owned Windows Lanista sessions (stdlib only)."""
from __future__ import annotations

import ctypes
from ctypes import wintypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
from .runtime_process import OwnedProcess
from .build_tree import select_build, validate_app_executable
from .repo import HarnessError
import sys
import tempfile
import time
import uuid


class RuntimeUnavailable(RuntimeError):
    """An unmet prerequisite; never an executed pass."""


ALLOWED_ENV = {"COLOSSEUM_AUTOMATION_FOCUS_SEAMS": {"0", "1"}}


def validate_env(values):
    if not isinstance(values, dict) or any(
        key not in ALLOWED_ENV or not isinstance(value, str) or value not in ALLOWED_ENV[key]
        for key, value in values.items()
    ):
        raise ValueError("ENV accepts only literal COLOSSEUM_AUTOMATION_FOCUS_SEAMS='0' or '1'")
    return dict(values)


def qml_fingerprint(qml_root):
    # Match write_qml_build_manifest.cmake (sorted relative names and raw hashes).
    paths = sorted((p.relative_to(qml_root).as_posix(), p)
                   for p in qml_root.rglob("*") if p.is_file())
    if not paths:
        raise RuntimeUnavailable(f"QML tree missing or empty: {qml_root}")
    material = hashlib.sha256()
    for relative, path in paths:
        material.update(f"{relative}\n{_digest(path)}\n".encode("utf-8"))
    return material.hexdigest()


def build_binding(root, exe):
    manifest = exe.parent / "qml-build.manifest"
    try:
        tree = validate_app_executable(root, exe)
        expected = manifest.read_text(encoding="utf-8").splitlines()
        actual = qml_fingerprint(root / "qml")
        if expected != ["schema=1", f"qmlTreeSha256={actual}"]:
            raise RuntimeUnavailable(f"build/QML mismatch: {manifest}; rebuild against this tree")
        return {"qmlTreeSha256": actual, "qmlManifestSha256": _digest(manifest),
                "exeSha256": _digest(exe), "cmakeCacheSha256": tree.cache_sha256,
                "nativeSourceProvenance": "not-established-by-qml-manifest"}
    except (HarnessError, OSError) as exc:
        raise RuntimeUnavailable(f"Cannot establish build/QML binding: {exc}") from exc


def _retry_cleanup(action, timeout=8):
    deadline = time.monotonic() + timeout
    while True:
        try:
            return action()
        except OSError:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise
            time.sleep(min(0.1, remaining))


def _remove_profile(path):
    try:
        attrs = path.lstat()
    except FileNotFoundError:
        return
    if stat.S_ISLNK(attrs.st_mode) or getattr(attrs, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400):
        raise RuntimeError(f"Refusing redirected profile: {path}")
    shutil.rmtree(path)
    if path.exists() or path.is_symlink():
        raise RuntimeError(f"Profile still exists: {path}")


class LanistaError(RuntimeError):
    def __init__(self, reply):
        self.code = reply.get("code")
        super().__init__(f"{self.code}: {reply.get('message', reply)}")


def executable(root, build_dir=None):
    try:
        return select_build(root, build_dir).app_executable()
    except HarnessError as exc:
        raise RuntimeUnavailable(f"{exc.code}: {exc.message}") from exc


def _digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def _overlapped_result(ov, err, deadline):
    import _winapi
    try:
        if err == _winapi.ERROR_IO_PENDING:
            remaining = max(0, int((deadline - time.monotonic()) * 1000))
            if _winapi.WaitForSingleObject(ov.event, remaining) != 0:
                raise TimeoutError("Lanista pipe deadline expired")
    except BaseException:
        ov.cancel()
        raise
    finally:
        size, error = ov.GetOverlappedResult(True)
    if error not in (0, _winapi.ERROR_MORE_DATA):
        raise OSError(f"Lanista pipe I/O failed: {error}")
    return size


def _exchange(pipe, pid, request, timeout):
    """One request per connection. Check the actual OS pipe owner before writing."""
    import _winapi
    deadline = time.monotonic() + timeout
    handle = _winapi.CreateFile(
        "\\\\.\\pipe\\" + pipe, 0xC0000000, 0, 0, 3, 0x40000000, 0)
    try:
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        owner = wintypes.ULONG()
        get_pid = kernel.GetNamedPipeServerProcessId
        get_pid.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.ULONG)]
        get_pid.restype = wintypes.BOOL
        if not get_pid(handle, ctypes.byref(owner)):
            raise ctypes.WinError(ctypes.get_last_error())
        if owner.value != pid:
            raise RuntimeError(f"Refusing foreign pipe owner {owner.value}; expected {pid}")
        ov, err = _winapi.WriteFile(handle, request, overlapped=True)
        if _overlapped_result(ov, err, deadline) != len(request):
            raise RuntimeError("Incomplete Lanista request")
        data = bytearray()
        while not data.endswith(b"\n"):
            if time.monotonic() >= deadline:
                raise TimeoutError("Lanista reply deadline expired")
            ov, err = _winapi.ReadFile(handle, 65536, overlapped=True)
            n = _overlapped_result(ov, err, deadline)
            if not n:
                raise EOFError("Lanista closed without a complete reply")
            data.extend(ov.getbuffer()[:n])
            if len(data) > 32 * 1024 * 1024:
                raise RuntimeError("Lanista reply exceeds 32 MiB")
        return json.loads(data)
    finally:
        _winapi.CloseHandle(handle)


def _delete_registry_tree(path):
    import winreg
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, path, 0, winreg.KEY_READ | winreg.KEY_WRITE) as key:
            while True:
                try:
                    child = winreg.EnumKey(key, 0)
                except OSError as e:
                    if e.winerror != 259:
                        raise
                    break
                _delete_registry_tree(path + "\\" + child)
        winreg.DeleteKey(winreg.HKEY_CURRENT_USER, path)
    except FileNotFoundError:
        pass


class AppRunner:
    """Own exactly one child, private pipe, and fresh tagged profile.

    Use as a context manager. No attach mode, no daily pipe, no write gate.
    Checks must assert observed state, not just successful command replies.
    """
    def __init__(self, root: Path, *, build_dir=None, desktop=False, ready_timeout=90, check_env=None,
                 media_root=None, runtime_env=None):
        self.root = Path(root).resolve()
        self.build_dir = build_dir
        self.exe = None
        self.desktop = desktop
        self.ready_timeout = ready_timeout
        self.check_env = validate_env({} if check_env is None else check_env)
        self.media_root = media_root
        self.runtime_env = dict(runtime_env or {})
        # The native API accepts playback tags; ordinary Harness UI checks retain
        # their existing tag and do not get a media root.
        self.tag = ("playback-" if media_root is not None else "harness-") + uuid.uuid4().hex
        self.pipe = "ColosseumLanista-" + self.tag
        self.proc = None
        self.seq = 0
        self.profile_roots = []
        self.registry = None
        self.log = None
        self.identity = {}
        self._ready = False
        self._closed = False
        self.binding = {}

    def resolve_build(self):
        self.exe = executable(self.root, self.build_dir)
        if not self.exe.is_file():
            raise RuntimeUnavailable(f"Built app not found: {self.exe}; set --build-dir")
        main = self.root / "qml" / "Main.qml"
        if not main.is_file():
            raise RuntimeUnavailable(f"Missing source QML: {main}")
        return build_binding(self.root, self.exe)

    def __enter__(self):
        if os.name != "nt":
            raise RuntimeUnavailable("Windows named-pipe runner is not qualified on this platform")
        self.binding = self.resolve_build()
        main = self.root / "qml" / "Main.qml"
        import winreg
        marker = "Colosseum-dltest-" + self.tag
        roots = []
        for variable in ("APPDATA", "LOCALAPPDATA"):
            if not os.environ.get(variable):
                raise RuntimeUnavailable(f"{variable} is unavailable")
            path = Path(os.environ[variable]) / "Brotherhood" / marker
            if path.exists() or path.is_symlink():
                raise RuntimeError(f"Refusing existing profile: {path}")
            roots.append(path.resolve())
        registry = r"Software\Brotherhood" + "\\" + marker
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, registry):
                raise RuntimeError(f"Refusing existing registry profile: {registry}")
        except FileNotFoundError:
            pass
        self.registry = registry
        self.profile_roots = list(dict.fromkeys(roots))
        env = os.environ.copy()
        env.update(self.runtime_env)
        # Do not inherit an existing automation or fixture's application settings.
        for key in list(env):
            if key.startswith("COLOSSEUM_") and key not in {"COLOSSEUM_RUNTIME_PATH", "COLOSSEUM_BUILD_DIR"}:
                del env[key]
        env.update(
            COLOSSEUM_APPDATA_TAG=self.tag, COLOSSEUM_LANISTA_PIPE=self.pipe,
            COLOSSEUM_LANISTA_DRIVE="1", COLOSSEUM_LANISTA_WRITE="0",
            QT_QPA_PLATFORM="windows" if self.desktop else "offscreen",
            QT_FORCE_STDERR_LOGGING="1", COLOSSEUM_AUTOMATION_FOCUS_SEAMS="0",
        )
        env.update(self.check_env)
        if self.media_root is not None:
            env["COLOSSEUM_PLAYBACK_MEDIA_ROOT"] = str(self.media_root)
        if not self.desktop:
            env["QT_QUICK_BACKEND"] = "software"
        env["PATH"] = os.pathsep.join(filter(None, [
            str(self.exe.parent), env.get("COLOSSEUM_RUNTIME_PATH"), env.get("PATH")]))
        self.env = env
        self.log = tempfile.TemporaryFile()
        try:
            self.proc = OwnedProcess([self.exe, main], cwd=self.root, env=env, log=self.log)
            deadline = time.monotonic() + self.ready_timeout
            ping = self._await_ping(deadline)
            if (ping.get("pid") != self.proc.pid or ping.get("pipe") != self.pipe
                    or ping.get("gates", {}).get("drive") is not True
                    or ping.get("gates", {}).get("write") is not False):
                raise RuntimeError(f"Lanista identity/gates mismatch: {ping}")
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("Lanista readiness deadline expired before isolation proof")
            state = self.ask("get-state", timeout=remaining)
            for key, expected in zip(("appDataRoot", "cacheRoot"), roots):
                reported = Path(state.get(key) or ".").resolve()
                # Qt cache location may append a cache directory inside the tag.
                if reported != expected and expected not in reported.parents:
                    raise RuntimeError(f"Isolation mismatch: {key}={reported}, expected {expected}")
            self._ready = True
            self.identity = {"pid": self.proc.pid, "pipe": self.pipe, "tag": self.tag,
                             "sessionId": ping.get("sessionId"),
                             "exe": str(self.exe), **self.binding,
                             "mode": "desktop" if self.desktop else "offscreen",
                             "focusSeams": env["COLOSSEUM_AUTOMATION_FOCUS_SEAMS"],
                             "appDataRoot": state["appDataRoot"], "cacheRoot": state["cacheRoot"]}
            print("RUNTIME_SESSION " + json.dumps(self.identity), flush=True)
            return self
        except BaseException as exc:
            self.close(primary=exc)
            raise

    def _await_ping(self, deadline):
        while True:
            if self.proc.poll() is not None:
                raise RuntimeError(f"App exited before Lanista readiness: {self.proc.returncode}")
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("Private Lanista pipe did not become ready")
            try:
                return self.ping(timeout=min(3, remaining))
            except OSError as exc:
                if not isinstance(exc, TimeoutError) and getattr(exc, "winerror", None) not in (2, 231):
                    raise
                time.sleep(min(0.1, max(0, deadline - time.monotonic())))

    def ask(self, cmd, payload=None, *, timeout=10):
        if self.proc is None or self.proc.poll() is not None:
            raise RuntimeError("Owned app is not running")
        if not self._ready and cmd not in {"ping", "get-state"}:
            raise RuntimeError("Drive before isolation proof refused")
        self.seq += 1
        body = dict(payload or {}, expectedPid=self.proc.pid)
        request = json.dumps({"cmd": cmd, "seq": self.seq, "payload": body}).encode() + b"\n"
        reply = _exchange(self.pipe, self.proc.pid, request, timeout)
        if not isinstance(reply, dict) or reply.get("seq") != self.seq:
            raise RuntimeError("Invalid or mismatched Lanista reply")
        if reply.get("type") != "reply":
            raise LanistaError(reply)
        return reply

    def ping(self, *, timeout=10):
        return self.ask("ping", timeout=timeout)

    def _app_request(self, command, **payload):
        session = self.identity.get("sessionId")
        if not session or self.media_root is None:
            raise RuntimeError("The application API requires a verified isolated session and media root")
        return self.ask(command, {**payload, "expectedSessionId": session})

    def app_commands(self):
        return self._app_request("app.commands")["commands"]

    def app_call(self, action, **args):
        return self._app_request("app.call", action=action, args=args)["result"]

    def wait_for(self, target, prop, value, *, timeout=30):
        reply = self.ask("ui-wait-for", {"object": target, "prop": prop, "value": value,
                                       "timeout_ms": int(timeout * 1000)}, timeout=timeout + 3)
        if reply.get("matched") is not True or reply.get("value") != value:
            raise RuntimeError(f"Unmatched wait: {target}.{prop}: {reply}")
        return reply

    def click(self, target):
        return self.ask("ui-click", {"target": target})

    def scroll(self, target, dy=-120, **fractions):
        return self.ask("ui-scroll", {"target": target, "dy": dy, **fractions})

    def snapshot(self):
        return self.ask("ui-snapshot")

    def wait_until(self, observe, *, timeout=30, description="condition"):
        deadline = time.monotonic() + timeout
        while True:
            result = observe()
            if result:
                return result
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(f"Timed out waiting for {description}")
            time.sleep(min(0.1, remaining))

    def close(self, primary=None):
        if self._closed:
            return
        self._closed = True
        self._ready = False
        failures = []
        stopped = self.proc is None
        if self.proc is not None:
            try:
                self.proc.stop()
                stopped = True
            except Exception as exc:
                failures.append(f"process tree: {exc}")
        if stopped:
            for path in self.profile_roots:
                try:
                    _retry_cleanup(lambda: _remove_profile(path))
                except Exception as exc:
                    failures.append(f"profile retained={path}: {exc}")
            if self.registry:
                try:
                    _retry_cleanup(lambda: _delete_registry_tree(self.registry))
                except Exception as exc:
                    failures.append(f"registry retained={self.registry}: {exc}")
        else:
            failures.append(f"profiles retained={self.profile_roots}; registry retained={self.registry}")
        if self.log is not None:
            try:
                self.log.seek(0, os.SEEK_END)
                self.log.seek(max(0, self.log.tell() - 12000))
                tail = self.log.read().decode("utf-8", errors="replace")
                if tail:
                    print("APP_LOG_TAIL\n" + tail, file=sys.stderr)
            except Exception as exc:
                failures.append(f"log read: {exc}")
            finally:
                try:
                    self.log.close()
                except Exception as exc:
                    failures.append(f"log close: {exc}")
                self.log = None
        if failures:
            message = "; ".join(failures)
            print("RUNTIME_TEARDOWN_INCOMPLETE " + message, file=sys.stderr, flush=True)
            if primary is None or isinstance(primary, RuntimeUnavailable):
                raise RuntimeError("Incomplete runtime teardown: " + message) from primary
            if hasattr(primary, "add_note"):
                primary.add_note("Incomplete runtime teardown: " + message)
        elif self.proc is not None:
            print(f"RUNTIME_TEARDOWN pid={self.proc.pid} exited=true profiles_removed=true", flush=True)

    def __exit__(self, exc_type, exc, tb):
        self.close(primary=exc)
