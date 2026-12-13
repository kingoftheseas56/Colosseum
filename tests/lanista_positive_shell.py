"""Prove shell.continueOpen resumes the exact saved local video in Player 1."""
import argparse
import json
import os
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
import time
from urllib.parse import urlsplit
from urllib.request import url2pathname

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from native.tools.lanista_playback import LanistaError, LanistaPlayback


def player_state(app):
    # qml-get expects a JSON array, while the Lanista CLI's key=value path sends text.
    # Inspect only this launched app's Player 1 via the existing structured read command.
    request = {
        "seq": 1, "cmd": "qml-get",
        "payload": {"object": "player", "props": [
            "sourceIdentity", "mediaLocalPath", "visible", "playerReady", "playbackStarted",
            "playbackPaused", "playbackPosition", "playbackDuration", "resumeChoiceOpen",
        ]},
    }
    with open(rf"\\.\pipe\{app.pipe}", "r+b", buffering=0) as channel:
        channel.write(json.dumps(request).encode() + b"\n")
        reply = json.loads(channel.readline(32768))
    assert reply["seq"] == 1, reply
    if reply["type"] == "error":
        raise LanistaError(reply["code"], reply["message"])
    assert reply["type"] == "reply", reply
    return reply["props"]


def local_path(value):
    if value.startswith("file:"):
        url = urlsplit(value)
        assert not url.netloc, url
        value = url2pathname(url.path)
    return Path(value).resolve(strict=True)


def wait_for_player(app, target, before_deadline):
    deadline = time.monotonic() + 12
    latest = None
    while time.monotonic() < deadline:
        try:
            latest = player_state(app)
        except LanistaError as error:
            if error.code != "NO_SUCH_ITEM":
                raise
        else:
            if latest["sourceIdentity"] == target and before_deadline(latest):
                return latest
        time.sleep(0.15)
    raise AssertionError(f"Saved target did not resume: {latest}")


def verify(app, fixture, replacement):
    assert app.call("account.status")["mode"] == "localOnly"
    assert app.call("shell.continueList")["items"] == []
    session = app.open(fixture)["sessionId"]
    started = app.wait_for_state(session, lambda state: state["status"] == "playing"
                                 and state["positionSeconds"] > 0.25)
    assert started["durationSeconds"] > 23, started
    before = player_state(app)
    assert local_path(before["mediaLocalPath"]) == fixture, before

    assert app.pause(session)["accepted"] is True
    app.wait_for_state(session, lambda state: state["status"] == "paused")
    # Player 1 only saves Continue after 10s; keep the fixture below its 30s resume prompt.
    assert app.seek(session, 17)["accepted"] is True
    saved = app.wait_for_state(session, lambda state: state["status"] == "paused"
                               and abs(state["positionSeconds"] - 17) < 0.5)["positionSeconds"]

    # Replacing the session calls Player 1's real stop/recordProgress path, so the
    # subsequent Continue cannot simply unpark the original warm player session.
    other_session = app.open(replacement)["sessionId"]
    assert other_session != session
    app.wait_for_state(other_session, lambda state: state["status"] == "playing")
    other = player_state(app)
    assert other["sourceIdentity"] != before["sourceIdentity"], other
    assert local_path(other["mediaLocalPath"]) == replacement, other

    assert app.call("shell.back")["accepted"] is True
    # Parking the replacement can reveal the dock. Back first closes that dock
    # if present, leaving a Home surface where Continue accepts opens.
    dock_closed = False
    end = time.monotonic() + 10
    while (shell := app.call("shell.state"))["backTarget"] != "homeTop":
        if shell["backTarget"] == "taskbar" and not dock_closed:
            assert app.call("shell.back")["accepted"] is True
            dock_closed = True
        if time.monotonic() >= end:
            raise AssertionError(f"Back did not expose Home: {shell}")
        time.sleep(0.15)
    assert shell["homeVisible"], shell

    entries = app.call("shell.continueList")["items"]
    matches = [entry for entry in entries if entry["kind"] == "video" and entry["title"] == fixture.stem]
    assert len(matches) == 1, entries
    entry_id = matches[0]["id"]
    assert entry_id != before["sourceIdentity"] and len(entry_id) == 32, matches
    reply = app.call("shell.continueOpen", id=entry_id)
    assert reply["accepted"] is True and reply["id"] == entry_id and reply["kind"] == "video", reply

    def at_saved_position(state):
        return (state["visible"] and state["playerReady"] and state["playbackStarted"]
                and not state["playbackPaused"] and not state["resumeChoiceOpen"]
                and saved - 0.75 <= state["playbackPosition"] <= saved + 2.5)

    resumed = wait_for_player(app, before["sourceIdentity"], at_saved_position)
    assert local_path(resumed["mediaLocalPath"]) == fixture, resumed
    assert abs(resumed["playbackDuration"] - started["durationSeconds"]) < 0.1, resumed
    assert app.call("shell.state")["backTarget"] == "player"
    advancing = wait_for_player(
        app, before["sourceIdentity"], lambda state: state["playbackPosition"] > resumed["playbackPosition"] + 0.15)
    return {
        "command": "shell.continueOpen", "continueId": entry_id,
        "target": fixture.name, "replacement": replacement.name,
        "identityMatched": True, "savedSeconds": saved,
        "resumedSeconds": resumed["playbackPosition"], "advancingSeconds": advancing["playbackPosition"],
    }


def main():
    if not __debug__:
        raise RuntimeError("Run without -O to enable assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--video", type=Path, required=True)
    if os.name != "nt":
        parser.error("This fixture uses the Windows Lanista named pipe")
    clip = parser.parse_args().video.resolve(strict=True)
    with TemporaryDirectory(prefix="lanista-positive-shell-") as folder:
        media_root = Path(folder).resolve()
        fixture = Path(shutil.copyfile(clip, media_root / ("Continue original" + clip.suffix)))
        replacement = Path(shutil.copyfile(clip, media_root / ("Unrelated video" + clip.suffix)))
        with LanistaPlayback(media_root=media_root) as app:
            print(json.dumps(verify(app, fixture, replacement), indent=2))
    print("PASS shell")


if __name__ == "__main__":
    main()
