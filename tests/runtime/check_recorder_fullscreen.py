"""P0: fullscreen dock recording starts in ten seconds and publishes A/V."""
import json
from pathlib import Path
import shutil
import subprocess
import time

from harness.runtime import RuntimeUnavailable
from home_common import home_ready

MODE = "desktop"
DOMAINS = ("devtools",)
REQUIRED = {"capture-status", "capture-video-start", "capture-video-stop"}


def check(app):
    if not REQUIRED.issubset(app.ping()["commands"]):
        raise RuntimeUnavailable("Recorder capture commands are not in this build yet")
    probe = shutil.which("ffprobe", path=app.env["PATH"])
    if not probe:
        raise RuntimeUnavailable("ffprobe is unavailable in the runtime PATH")
    home_ready(app)
    windows = app.ask("get-state")["windows"]
    assert any(w["visible"] and w["state"] == "fullscreen" for w in windows), windows
    recording_id = None
    session_id = None

    def video():
        reply = app.ask("capture-status")
        assert reply["pid"] == app.proc.pid, reply
        return reply["video"]

    def cleanup_bundle(sidecar):
        # Delete only a bundle explicitly owned by this process and recording.
        # Never glob the shared Videos directory.
        if not sidecar.name.endswith(".mp4.capture.json"):
            raise RuntimeError(f"Unexpected recorder manifest: {sidecar}")
        manifest = json.loads(sidecar.read_text(encoding="utf-8"))
        if (manifest.get("pid") != app.proc.pid or manifest.get("recordingId") != recording_id
                or manifest.get("sessionId") != session_id):
            raise RuntimeError("Recorder manifest ownership mismatch; bundle retained")
        clip = Path(str(sidecar).removesuffix(".capture.json"))
        diary = Path(str(clip) + ".diary.txt")
        try:
            streams = subprocess.run(
                [probe, "-v", "error", "-show_entries", "stream=codec_type", "-of", "csv=p=0", str(clip)],
                capture_output=True, text=True, timeout=15, check=True).stdout.split()
            assert {"video", "audio"}.issubset(streams), streams
            print(f"Recorder streams: {streams}")
        finally:
            for path in (clip, diary, sidecar):
                path.unlink(missing_ok=True)

    started = time.monotonic()
    try:
        reply = app.ask("capture-video-start", {"mode": "bug"})
        assert reply["accepted"] and reply["pid"] == app.proc.pid, reply
        recording_id = reply["video"]["recordingId"]
        session_id = reply["sessionId"]
        assert recording_id and session_id, reply
        app.wait_until(lambda: video()["state"] == "recording",
                       timeout=max(0.01, 10 - (time.monotonic() - started)),
                       description="recorder reaches recording in 10 seconds")
        elapsed = time.monotonic() - started
        assert elapsed <= 10, elapsed
        print(f"Recorder ready after {elapsed:.2f}s")
    finally:
        if recording_id:
            status = video()
            if status["state"] in {"starting", "recording"}:
                app.ask("capture-video-stop", {"recordingId": recording_id})
            def idle():
                current = video()
                return current if current["state"] == "idle" else None
            status = app.wait_until(idle, timeout=30, description="recorder idle after stop")
            if status.get("capturePath"):
                cleanup_bundle(Path(status["capturePath"]))
            else:
                raise RuntimeError(f"Recorder published no clip: {status}")
