"""Optional per-user, checkout-bound routing of reviewed portable scripts."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zlib

from .portable_worker import capacity

CONFIG = Path.home() / ".config/colosseum/worker.json"


def pack(raw):
    return base64.b64encode(zlib.compress(raw)).decode("ascii")


def snapshot(root, script, rule):
    files, hashes = {}, {}
    size = 0
    for name in [script, *rule["inputs"]]:
        path = root / name
        if root not in path.resolve().parents or path.resolve() != path or ":" in name:
            raise ValueError("unsafe input")
        size += path.stat().st_size
        if size > 8 * 1024 * 1024:
            raise ValueError("snapshot too large")
        raw = path.read_bytes()
        hashes[name] = hashlib.sha256(raw).hexdigest()
        files[name] = pack(raw)
    if hashes[script] != rule["sha256"]:
        raise ValueError("script changed since review")
    return {"script": script, "files": files, "hashes": hashes}


def dispatch(alias, job, argv, route):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]*", alias):
        raise ValueError("invalid SSH alias")
    worker = pack(Path(__file__).with_name("portable_worker.py").read_bytes())
    command = f"""python -I -c "import base64,zlib;exec(zlib.decompress(base64.b64decode('{worker}')))" """
    ssh = ["ssh", "-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
           "-oConnectTimeout=5", "-oForwardAgent=no", "-oClearAllForwardings=yes", alias, command]
    try:
        proc = subprocess.run(ssh, input=json.dumps(job).encode(), capture_output=True, timeout=125)
        output = proc.stdout
    except subprocess.TimeoutExpired as exc:
        raise OSError("Worker timed out, execution state unknown") from exc
    started = output.startswith(b"START")
    if proc.returncode or not output:
        if started:
            raise OSError("Lost worker result after start")
        if proc.returncode == 255 and not any(reason in proc.stderr.lower() for reason in
                (b"connect to host", b"resolve hostname", b"permission denied", b"host key verification failed")):
            raise OSError("SSH connection lost, execution state unknown")
        route["reason"] = "SSH or worker unavailable"
        return None
    try:
        report = json.loads(output.split(b"\n", 1)[1] if started else output)
        if not started:
            route["reason"] = report["declined"]
            route["worker"] = report
            return None
        if report["host"] != job["identity"][0]:
            raise ValueError("unexpected worker")
        result = subprocess.CompletedProcess(argv, report.pop("exitCode"),
                                             report.pop("stdout"), report.pop("stderr"))
    except (ValueError, KeyError, IndexError, TypeError) as exc:
        raise OSError("Invalid worker receipt") from exc
    route.update(destination=alias, worker=report, inputs=job["hashes"])
    return result


def try_remote(root, item, argv, data):
    if (item.get("kind") != "script" or item.get("environment") or
            os.environ.get("COLOSSEUM_LOCAL_ONLY") == "1" or not CONFIG.is_file()):
        return None
    script = item["path"]
    if argv != [sys.executable, str(root / script)]:
        return None
    route = {"destination": "local"}
    try:
        config = json.loads(CONFIG.read_text(encoding="utf8"))
        if root != Path(config["root"]) or script not in config["scripts"]:
            return None
        data["routing"] = route
        job = snapshot(root, script, config["scripts"][script])
        route["local"] = capacity()
        job["localBusy"] = route["local"]["cpuPercent"] >= 70 or route["local"]["availableMiB"] < 1536
        job["identity"] = config["identity"]
        alias = config["alias"]
    except (OSError, ValueError, AttributeError, KeyError, TypeError) as exc:
        route["reason"] = str(exc)
        return None
    try:
        result = dispatch(alias, job, argv, route)
    except (FileNotFoundError, ValueError) as exc:
        route["reason"] = str(exc)
        return None
    if result is not None:
        for name, digest in job["hashes"].items():
            if hashlib.sha256((root / name).read_bytes()).hexdigest() != digest:
                raise OSError(f"Worker input changed during execution: {name}")
    return result
