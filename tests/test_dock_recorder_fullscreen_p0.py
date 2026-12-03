#!/usr/bin/env python3
"""P0 runtime check: the dock recorder must start while Colosseum fills the screen.

Regression for 2026-12-03: a window that exactly covers its monitor is presented by Windows
without desktop composition, Windows Graphics Capture delivered no frames, the recorder sat in
"starting" until its 15 s timeout, and the pointer stopped being drawn. Before the fix this
failed 7 of 8 times on a 1280x720 laptop.

What it does (takes over the screen for about 20 seconds):
  1. launches the built colosseum.exe full screen on a throwaway profile with a private
     Lanista pipe and the drive gate on;
  2. starts the dock recorder through Lanista (capture-video-start);
  3. requires state "recording" within 10 seconds (it never started before the fix);
  4. stops it and requires a published MP4 with a video and an audio stream;
  5. deletes the clip it made and closes the app it launched.

Needs Windows, a built app and FFmpeg with gfxcapture + h264_qsv. Extra DLL folders for the
app (Qt, mpv, OpenSSL, ...) can be supplied in COLOSSEUM_RUNTIME_PATH (os.pathsep-separated).
Usage: python tests/test_dock_recorder_fullscreen_p0.py [--exe PATH]
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
START_LIMIT_S = 10.0  # first start after launch can spend ~3 s connecting app audio; the bug never started at all


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--exe", default=str(ROOT / "native" / "build-msvc" / "colosseum.exe"))
    args = parser.parse_args()
    if os.name != "nt":
        print("DOCK_RECORDER_FULLSCREEN_P0_SKIPPED: Windows-only recorder")
        return 0
    exe = Path(args.exe)
    if not exe.is_file():
        print(f"DOCK_RECORDER_FULLSCREEN_P0_SKIPPED: no built app at {exe}")
        return 0

    stamp = time.strftime("%Y%m%d-%H%M%S")
    pipe_name = f"ColosseumLanista-{stamp}-{uuid.uuid4().hex[:8]}"
    pipe_path = "\\\\.\\pipe\\" + pipe_name
    env = dict(os.environ)
    extra = env.get("COLOSSEUM_RUNTIME_PATH", "")
    env["PATH"] = os.pathsep.join(p for p in [str(exe.parent), extra, env.get("PATH", "")] if p)
    env.update({
        "QT_QPA_PLATFORM": "windows",
        "COLOSSEUM_APPDATA_TAG": f"p0-recorder-fullscreen-{stamp}",
        "COLOSSEUM_LANISTA_DRIVE": "1",
        "COLOSSEUM_LANISTA_PIPE": pipe_name,
        # Drive mode also turns on keyboard focus seams that re-walk the whole item tree on every
        # change; with them, boot can stall before Lanista opens (runner review F1, 2026-12-03).
        "COLOSSEUM_AUTOMATION_FOCUS_SEAMS": "0",
    })
    proc = subprocess.Popen([str(exe), str(ROOT / "qml" / "Main.qml")], cwd=str(ROOT), env=env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    seq = [0]

    def ask(cmd: str, payload: dict | None = None) -> dict:
        seq[0] += 1
        body = dict(payload or {}, expectedPid=proc.pid)
        with open(pipe_path, "r+b", buffering=0) as pipe:
            pipe.write((json.dumps({"cmd": cmd, "seq": seq[0], "payload": body}) + "\n").encode())
            data = b""
            while not data.endswith(b"\n"):
                chunk = pipe.read(65536)
                if not chunk:
                    break
                data += chunk
        return json.loads(data.decode("utf-8"))

    clip: Path | None = None
    try:
        deadline = time.time() + 150
        while True:
            try:
                ask("ping")
                break
            except (OSError, ValueError):  # not listening yet, or busy right after load
                if time.time() > deadline or proc.poll() is not None:
                    print("DOCK_RECORDER_FULLSCREEN_P0_FAIL: app never answered on its Lanista pipe")
                    return 1
                time.sleep(0.5)
        time.sleep(5)  # boot reveal settles; not used as a completion signal

        start = ask("capture-video-start", {"mode": "bug"})
        if start.get("type") == "error" and start.get("code") == "UNKNOWN_CMD":
            print("DOCK_RECORDER_FULLSCREEN_P0_SKIPPED: this build has no capture-video-start "
                  "Lanista command yet (arrives with the runtime evidence layer)")
            return 0
        if start.get("type") == "error":
            print("DOCK_RECORDER_FULLSCREEN_P0_FAIL: start refused:", start.get("code"), start.get("message"))
            return 1
        began = time.time()
        recording_id = None
        state = None
        while time.time() - began < START_LIMIT_S:
            video = ask("capture-status").get("video") or {}
            state = video.get("state")
            recording_id = video.get("recordingId") or recording_id
            if state == "recording":
                break
            time.sleep(0.25)
        if state != "recording":
            print(f"DOCK_RECORDER_FULLSCREEN_P0_FAIL: still '{state}' after {START_LIMIT_S:.0f} s "
                  "(full-screen window capture delivered no frames)")
            return 1
        started_after = time.time() - began
        time.sleep(3)
        ask("capture-video-stop", {"recordingId": recording_id})
        saved = time.time() + 30
        while time.time() < saved:
            video = ask("capture-status").get("video") or {}
            path = video.get("capturePath") or ""
            if video.get("state") == "idle" and path:
                clip = Path(path[: -len(".capture.json")] if path.endswith(".capture.json") else path)
                break
            time.sleep(0.5)
        if not clip or not clip.is_file():
            print("DOCK_RECORDER_FULLSCREEN_P0_FAIL: no published clip after stopping")
            return 1
        probe = shutil.which("ffprobe") or str(Path(shutil.which("ffmpeg") or "ffmpeg").with_name("ffprobe.exe"))
        streams = subprocess.run([probe, "-v", "error", "-show_entries", "stream=codec_type",
                                  "-of", "csv=p=0", str(clip)], capture_output=True, text=True).stdout.split()
        if "video" not in streams or "audio" not in streams:
            print("DOCK_RECORDER_FULLSCREEN_P0_FAIL: clip streams", streams)
            return 1
        print(f"DOCK_RECORDER_FULLSCREEN_P0_OK recording after {started_after:.1f} s, streams {sorted(set(streams))}")
        return 0
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc.kill()
        if clip:
            for leftover in clip.parent.glob(clip.name + "*"):
                leftover.unlink(missing_ok=True)


if __name__ == "__main__":
    sys.exit(main())
