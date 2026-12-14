"""Installed Windows diagnostics. Never attest to a source checkout or a release."""
from contextlib import redirect_stdout
import json
import sys
import time

from .runtime import AppRunner, RuntimeUnavailable, _digest, qml_fingerprint


def installed_binding(root):
    native = root / "native/build-msvc"
    expected = json.loads((root / "developer/build.json").read_text(encoding="utf-8"))
    actual = {"qml": qml_fingerprint(root / "qml")}
    for name in ("colosseum-developer.exe", "lanista.exe"):
        actual[name] = _digest(native / name)
    if actual != expected:
        raise RuntimeUnavailable("Installed files changed. Restage this Developer Edition.")
    return actual


class InstalledRunner(AppRunner):
    def resolve_build(self):
        self.exe = self.root / "native/build-msvc/colosseum-developer.exe"
        return installed_binding(self.root)


def verify(root):
    # Keep stdout a single JSON document for automation, including on teardown.
    with redirect_stdout(sys.stderr), InstalledRunner(root) as app:
        ping = app.ping()
        if (ping["pid"] != app.proc.pid or ping["pipe"] != app.pipe
                or ping["gates"]["write"] or not ping["sessionId"]):
            raise RuntimeError("Unexpected Lanista identity or write permissions")
        deadline = time.monotonic() + 30
        while True:
            windows = app.ask("get-state")["windows"]
            if any(w["title"] == "Colosseum Developer" and w["width"] > 0
                   and w["height"] > 0 for w in windows):
                break
            if time.monotonic() >= deadline:
                raise RuntimeError("Developer window never became ready")
            time.sleep(0.25)
        result = dict(scope="installed-windows-startup", pid=ping["pid"],
                      session=ping["sessionId"], hashes=app.binding)
    return result
