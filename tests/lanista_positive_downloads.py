"""Verify the real Downloads LANISTA controls with one bounded loopback HTTP job."""

from contextlib import ExitStack
import json
import os
from pathlib import Path
import sys
import time
from unittest.mock import patch
import uuid

from function0008_loopback_fixture import FAST_PREFIX_BYTES, VIDEO_ID, Function0008Fixture

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from native.tools.lanista_playback import LanistaError, LanistaPlayback


TITLE = "Lanista Downloads Loopback"


def seed(profile, fixture):
    extensions = profile / "extensions"
    extensions.mkdir(parents=True)
    manifest = fixture.manifest()
    (extensions / "installed.json").write_text(json.dumps({
        "v": 1,
        "defaultsVersion": 22,
        "extensions": [{
            "id": manifest["id"], "transportUrl": fixture.base_url + "/manifest.json",
            "installedAt": 1, "enabled": True, "core": False, "manifest": manifest,
        }],
    }), encoding="utf-8")
    videos = profile / "videos"
    videos.mkdir()
    output = videos / "loopback.mp4"
    (videos / "queue.json").write_text(json.dumps([{
        "request": {"id": VIDEO_ID, "kind": "movie", "title": TITLE},
        "state": "paused",
        "outputPath": output.as_posix(),
    }]), encoding="utf-8")
    return output


def wait_for(check, description, timeout=20):
    deadline = time.monotonic() + timeout
    while True:
        result = check()
        if result:
            return result
        if time.monotonic() >= deadline:
            raise AssertionError(f"Timed out waiting for {description}")
        time.sleep(0.15)


def rejected(app, action, code, **args):
    try:
        result = app.call(action, **args)
    except LanistaError as error:
        assert error.code == code, error
    else:
        raise AssertionError(f"{action} unexpectedly returned {result}")


def verify(app, fixture, output):
    assert app.call("account.status")["mode"] == "localOnly"
    jobs = app.call("downloads.list")["jobs"]
    assert len(jobs) == 1 and jobs[0]["title"] == TITLE, jobs
    job_id = jobs[0]["id"]

    def status():
        job = app.call("downloads.status", id=job_id)["job"]
        assert job["id"] == job_id and job["world"] == "theatre", job
        assert job["state"] != "failed", (job, fixture.records())
        return job

    initial = status()
    assert initial["state"] == "paused" and initial["canResume"], initial
    assert app.call("downloads.resume", id=job_id)["accepted"]
    assert fixture.download_prefix_sent.wait(timeout=15), (status(), fixture.records())

    def at_prefix():
        job = status()
        if job["state"] == "downloading" and job["receivedBytes"] == FAST_PREFIX_BYTES:
            return job

    in_flight = wait_for(at_prefix, "the first HTTP response's partial bytes")
    assert in_flight["totalBytes"] == len(fixture.media) and in_flight["canPause"], in_flight
    assert 0 < in_flight["ratio"] < 1, in_flight
    print("PASS downloads.status", in_flight)

    paused = app.call("downloads.pause", id=job_id)
    assert paused["accepted"] and paused["job"]["state"] == "paused", paused
    partial = output.with_suffix(".mp4.part")
    held = status()
    assert held["state"] == "paused" and held["receivedBytes"] == FAST_PREFIX_BYTES, held
    assert partial.stat().st_size == FAST_PREFIX_BYTES and not output.exists()
    rejected(app, "downloads.pause", "WRONG_STATE", id=job_id)
    assert len([row for row in fixture.records() if row["path"] == "/video.mp4"]) == 1
    print("PASS downloads.pause", held)

    resumed = app.call("downloads.resume", id=job_id)
    assert resumed["accepted"], resumed
    wait_for(output.is_file, "the completed local fixture")
    assert output.read_bytes() == fixture.media and not partial.exists()
    media = [row for row in fixture.records() if row["path"] == "/video.mp4"]
    assert media[-1]["headers"]["If-Range"] == fixture.etag, media
    assert [(row["status"], row["headers"]["Range"]) for row in media] == [
        (200, ""), (206, f"bytes={FAST_PREFIX_BYTES}-"),
    ], media
    rejected(app, "downloads.status", "TARGET_NOT_FOUND", id=job_id)
    entries = app.call("downloads.completed", world="theatre")["entries"]
    assert len(entries) == 1 and entries[0]["count"] == 1 and entries[0]["bytes"] == len(fixture.media), entries
    print("PASS downloads.resume", f"HTTP 206 at byte {FAST_PREFIX_BYTES}, verified {output.stat().st_size} bytes")


def main():
    if not __debug__ or os.name != "nt":
        raise RuntimeError("Run with assertions on Windows to use the tagged download profile")
    launch = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]).resolve() / "Brotherhood" / ("Colosseum-dltest-playback-" + launch.hex)
    if profile.drive.lower() != "c:" or profile.exists():
        raise RuntimeError("Expected a fresh tagged C: AppData directory")
    with Function0008Fixture(hold_download=True, etag='"fixture-video-v1"') as fixture, ExitStack() as stack:
        output = seed(profile, fixture)
        with patch.object(uuid, "uuid4", return_value=launch):
            app = stack.enter_context(LanistaPlayback(media_root=profile))
        assert Path(app._call("get-state")["appDataRoot"]).resolve() == profile
        verify(app, fixture, output)


if __name__ == "__main__":
    main()
