"""One-shot Windows SSH worker. No service, checkout, or persistent task files."""
import base64
import ctypes
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import zlib


def capacity():
    kernel = ctypes.windll.kernel32

    def times():
        values = [ctypes.c_ulonglong() for _ in range(3)]
        if not kernel.GetSystemTimes(*(ctypes.byref(v) for v in values)):
            raise OSError("CPU sample unavailable")
        idle, system, user = (v.value for v in values)
        return idle, system + user

    idle, total = times()
    time.sleep(.25)
    end_idle, end_total = times()
    memory = (ctypes.c_ulonglong * 8)()
    memory[0] = ctypes.sizeof(memory)
    if not kernel.GlobalMemoryStatusEx(ctypes.byref(memory)):
        raise OSError("Memory sample unavailable")
    return {"availableMiB": memory[2] >> 20,
            "cpuPercent": round(100 * (1 - (end_idle - idle) / max(1, end_total - total)))}


def execute(job, directory):
    for name, encoded in job["files"].items():
        path = (directory / name).resolve()
        if directory not in path.parents or ":" in name:
            raise ValueError("invalid snapshot path")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(zlib.decompress(base64.b64decode(encoded)))
        if hashlib.sha256(path.read_bytes()).hexdigest() != job["hashes"][name]:
            raise ValueError("snapshot mismatch")
    script = job["script"]
    if script not in job["files"] or not script.endswith(".py"):
        raise ValueError("invalid script")
    result = subprocess.run([sys.executable, "-I", "-X", "utf8", script], cwd=directory,
                            stdin=subprocess.DEVNULL, capture_output=True, timeout=90)
    return {"exitCode": result.returncode, "stdout": result.stdout.decode("utf8", "replace"),
            "stderr": result.stderr.decode("utf8", "replace"), "python": sys.version.split()[0]}


def main():
    import msvcrt
    host = os.environ["COMPUTERNAME"].lower()
    user = os.environ["USERNAME"].lower()
    job = json.load(sys.stdin)
    if [host, user] != job["identity"]:
        return {"declined": "unexpected worker identity"}
    start = time.monotonic()
    with (Path.home() / ".portable-check.lock").open("a+b") as slot:
        slot.seek(0)
        while True:
            try:
                msvcrt.locking(slot.fileno(), msvcrt.LK_NBLCK, 1)
                break
            except OSError:
                if time.monotonic() - start > (12 if job["localBusy"] else 4):
                    return {"declined": "queue timeout"}
                time.sleep(.2)
        load = capacity()
        report = {"host": host, "capacity": load, "waitSeconds": round(time.monotonic()-start, 2)}
        if load["availableMiB"] < 1024 or load["cpuPercent"] >= (90 if job["localBusy"] else 75):
            return {**report, "declined": "worker under pressure"}
        with tempfile.TemporaryDirectory(prefix="portable-check-") as temp:
            print("START", flush=True)
            return {**report, **execute(job, Path(temp).resolve())}


if __name__ == "__main__":
    print(json.dumps(main()))
