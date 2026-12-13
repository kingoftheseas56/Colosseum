"""Verify live audiobook transport against the disposable Windows reading fixture."""

import json
import os
from pathlib import Path
import tempfile
import time
from unittest.mock import patch
import uuid

from lanista_live import LanistaPlayback
from lanista_live_reading import _accept, _wait, seed


def verify_transport(app):
    recordings = app.call("audiobooks.list", query="Lanista Reading Fixture")["recordings"]
    assert len(recordings) == 1 and recordings[0]["playable"], recordings
    key = recordings[0]["recordingKey"]
    target = {"recordingKey": key}

    def wait_state(condition):
        return _wait(app, "audiobooks.state", lambda state: state.get("recordingKey") == key
                     and state["fileIndex"] == 0 and condition(state), timeout=10)

    _accept(app, "audiobooks.open", startPaused=True, **target)
    opened = wait_state(lambda state: state["status"] == "paused")
    assert opened["durationSeconds"] >= 9 and opened["rate"] == 1, opened

    _accept(app, "audiobooks.play", **target)
    playing = wait_state(lambda state: state["status"] == "playing"
                         and state["positionSeconds"] >= opened["positionSeconds"] + 0.4)

    _accept(app, "audiobooks.pause", **target)
    paused = wait_state(lambda state: state["status"] == "paused")
    time.sleep(0.85)
    held = app.call("audiobooks.state")
    assert held["recordingKey"] == key and held["fileIndex"] == paused["fileIndex"], held
    assert held["status"] == "paused" and held["paused"], held
    drift = abs(held["positionSeconds"] - paused["positionSeconds"])
    assert drift <= 0.12, (paused, held)

    _accept(app, "audiobooks.speed", rate=2, **target)
    changed = wait_state(lambda state: state["status"] == "paused" and state["rate"] == 2)
    _accept(app, "audiobooks.play", **target)
    start = wait_state(lambda state: state["status"] == "playing" and state["rate"] == 2
                       and state["positionSeconds"] >= changed["positionSeconds"] + 0.4)
    start_time = time.monotonic()
    end = wait_state(lambda state: state["status"] == "playing" and state["rate"] == 2
                     and state["positionSeconds"] >= start["positionSeconds"] + 2.2)
    measured_rate = (end["positionSeconds"] - start["positionSeconds"]) / (time.monotonic() - start_time)
    assert 1.5 <= measured_rate <= 2.5, (measured_rate, start, end)

    _accept(app, "audiobooks.stop", **target)
    _wait(app, "audiobooks.state", lambda state: state["status"] == "idle")
    return {
        "audiobooks.play": {"openedSeconds": opened["positionSeconds"],
                           "playingSeconds": playing["positionSeconds"]},
        "audiobooks.pause": {"pausedSeconds": paused["positionSeconds"],
                            "heldSeconds": held["positionSeconds"]},
        "audiobooks.speed": {"reportedRate": changed["rate"], "measuredRate": round(measured_rate, 3)},
    }


def main():
    if not __debug__ or os.name != "nt":
        raise RuntimeError("Run this check on Windows with Python assertions enabled")
    launch = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]) / "Brotherhood" / ("Colosseum-dltest-playback-" + launch.hex)
    seed(profile)
    with tempfile.TemporaryDirectory(prefix="lanista-audiobooks-") as media_root:
        with patch.object(uuid, "uuid4", return_value=launch), LanistaPlayback(media_root=media_root) as app:
            assert Path(app._call("get-state")["appDataRoot"]).resolve() == profile.resolve()
            assert app.call("account.status")["mode"] == "localOnly"
            print(json.dumps(verify_transport(app), indent=2))


if __name__ == "__main__":
    main()
