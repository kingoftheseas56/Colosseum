"""Run the installed ARM64 APK and its packaged server on a disposable emulator."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import time

from packaged_media import TESTS, open_stream, prepare, seed
from rehearse_android_upgrade import PACKAGE, adb, need, package_identity, shell


def stage_fixture(path, cache, uid):
    dest = cache + "/" + path.name
    adb("push", str(path), dest)
    shell("chown", f"{uid}:{uid}", dest)
    shell("restorecon", dest)
    return dest


def check_app(activity, command, result, stage):
    shell("am", "force-stop", PACKAGE)
    adb("logcat", "-c")
    shell(f"am start -n {activity} --es applicationArguments '{command}'")
    deadline = time.monotonic() + 210
    while time.monotonic() < deadline:
        time.sleep(2)
        log = adb("logcat", "-d", "-s", "default", "Qt", "QtCore", "AndroidRuntime", "linker").decode(errors="replace")
        status = re.search(r"main\(\) returned (-?\d+)", log)
        if status or "FATAL EXCEPTION" in log:
            break
    (stage / ("android-" + command.split()[0][2:] + ".log")).write_text(log, encoding="utf-8")
    marker = re.search(result, log)
    need(status and status[1] == "0" and marker, f"{command.split()[0]} failed: {log[-1100:]}")
    print(marker[0], flush=True)
    return marker[0]


def exercise(stage, version):
    serial = os.environ.get("ANDROID_SERIAL", "")
    need(re.fullmatch(r"emulator-\d+", serial) and shell("getprop", "ro.kernel.qemu") == "1",
         "Only run on a disposable emulator")
    adb("root")
    adb("wait-for-device")
    need(shell("id", "-u") == "0", "Private fixture setup requires a test emulator")
    identity = package_identity()
    need(identity["versionName"] == version, "Wrong installed version")
    cache = f"/data/user/0/{PACKAGE}/cache"
    uid = shell("stat", "-c", "%u", cache)
    need(uid.isdigit() and int(uid) >= 10000, "Invalid app cache owner")
    activity = shell("cmd", "package", "resolve-activity", "--brief", PACKAGE).splitlines()[-1]
    need(activity == PACKAGE + "/org.colosseum.platform.ColosseumActivity", "Wrong activity")
    prepare(stage)
    page = stage_fixture(TESTS / "cinematic-page.png", cache, uid)
    epub = stage_fixture(stage / "speech.epub", cache, uid)
    receipt = {"version": version, "device": serial, "abi": shell("getprop", "ro.product.cpu.abilist")}
    receipt["cinematic"] = check_app(activity, f"--check-cinematic {page}",
                                     r"Cinematic Reading: [1-9]\d* panels, [1-9]\d* bubbles", stage)
    apk = shell("pm", "path", PACKAGE)
    need(re.fullmatch(r"package:/data/app/[A-Za-z0-9_./=~-]+/base\.apk", apk), "Expected single installed APK")
    engine = apk.removeprefix("package:").removesuffix("base.apk") + "lib/arm64/libcolosseum_stream.so"
    # The emulator reaches the host's loopback UDP tracker through 10.0.2.2.
    # Its TCP reply names the peer on localhost, forwarded back to the test.
    peer = seed((stage / "speech.wav").read_bytes())
    tcp = f"tcp:{peer.tcp.getsockname()[1]}"
    adb("reverse", tcp, tcp)
    work = shell("mktemp", "-d", "/data/local/tmp/colosseum.XXXXXXXX")
    need(re.fullmatch(r"/data/local/tmp/colosseum\.[A-Za-z0-9]+", work), "Unexpected temp path")
    cmd = f"cd {work} && timeout 300 {engine} --port 0 --trackers /dev/null --cache cache"
    with subprocess.Popen(["adb", "-s", serial, "shell", cmd], text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as server:
        try:
            line = server.stdout.readline().strip()
            match = re.fullmatch(r"EngineFS server started at http://127\.0\.0\.1:(\d+)", line)
            need(match, f"Packaged ARM64 stream helper failed: {line}")
            port = adb("forward", "tcp:0", "tcp:" + match[1]).decode().strip()
            try:
                url = open_stream("http://127.0.0.1:" + port, peer, "10.0.2.2")
                url = url.replace(":" + port + "/", ":" + match[1] + "/")
                receipt["read_along"] = check_app(activity, f"--check-read-along {epub} {url}",
                                                   r"Read Along: [1-9]\d+ cues", stage)
                need(peer.sent > 0, "No audio fetched from the reference peer")
                receipt["peer_bytes"] = peer.sent
            finally:
                adb("forward", "--remove", "tcp:" + port)
        finally:
            server.terminate()
            adb("reverse", "--remove", tcp)
    (stage / "android-media.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stage", required=True, type=Path)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    exercise(args.stage, args.version)
