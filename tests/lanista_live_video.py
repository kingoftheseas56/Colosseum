"""Live Player 1 checks for the generated multi-track Lanista fixture."""

import time

from native.tools.lanista_playback import LanistaError


def run(app, video):
    opened = app.open(video)
    assert opened["accepted"] is True, opened
    session = opened["sessionId"]

    def video_command(command, **args):
        return app.call(f"video.{command}", sessionId=session, **args)

    def change(command, **args):
        reply = video_command(command, **args)
        assert reply["accepted"] is True and reply["sessionId"] == session, reply

    def wait_video(description, condition):
        deadline = time.monotonic() + 15
        while True:
            state = video_command("state")
            assert state["sessionId"] == session and state["status"] not in ("error", "ended"), state
            if state["controls"] is not None and condition(state):
                return state
            if time.monotonic() >= deadline:
                raise AssertionError(f"{description}: last video state {state}")
            time.sleep(0.15)

    playing = app.wait_for_state(session, lambda s: s["status"] == "playing"
                                 and s["positionSeconds"] > 0.25 and s["durationSeconds"] >= 39)
    reply = app.pause(session)
    assert reply["accepted"] is True, reply
    paused = app.wait_for_state(session, lambda s: s["status"] == "paused")
    time.sleep(0.4)
    held = app.state(session)
    assert held["status"] == "paused" and abs(held["positionSeconds"] - paused["positionSeconds"]) < 0.15, held

    reply = app.seek(session, 8)
    assert reply["accepted"] is True, reply
    sought = app.wait_for_state(session, lambda s: s["status"] == "paused"
                                and abs(s["positionSeconds"] - 8) < 0.5)
    track_state = wait_video("two audio tracks and one subtitle track",
                             lambda s: s["controls"]["audioTracks"]["count"] == 2
                             and s["controls"]["subtitleTracks"]["count"] == 1)
    controls = track_state["controls"]
    assert controls["frameStepping"] is True, controls

    audio_id = next(track["id"] for track in controls["audioTracks"]["items"]
                    if track["id"] != controls["audioTrackId"])
    change("select-audio-track", trackId=audio_id)
    wait_video("audio track selection", lambda s: s["controls"]["audioTrackId"] == audio_id)

    subtitle_id = controls["subtitleTracks"]["items"][0]["id"]
    if controls["subtitleTrackId"] is not None:
        change("select-subtitle-track", trackId="off")
        wait_video("clear automatic subtitle selection", lambda s: s["controls"]["subtitleTrackId"] is None)
    change("select-subtitle-track", trackId=subtitle_id)
    wait_video("subtitle selection", lambda s: s["controls"]["subtitleTrackId"] == subtitle_id)
    change("select-subtitle-track", trackId="off")
    wait_video("subtitles off", lambda s: s["controls"]["subtitleTrackId"] is None)

    speed = 1.5 if controls["speed"] != 1.5 else 1.25
    change("set-speed", speed=speed)
    wait_video("playback speed", lambda s: abs(s["controls"]["speed"] - speed) < 0.01)
    volume = 35 if controls["volume"] != 35 else 45
    change("set-volume", volume=volume)
    wait_video("volume", lambda s: s["controls"]["volume"] == volume)
    for muted in (True, False):
        change("set-muted", muted=muted)
        wait_video("mute state", lambda s: s["controls"]["muted"] is muted)

    before_step = video_command("state")["positionSeconds"]
    change("step-frame", direction="forward")
    forward = wait_video("step forward", lambda s: s["status"] == "paused"
                         and 0.005 < s["positionSeconds"] - before_step < 1)
    change("step-frame", direction="backward")
    backward = wait_video("step backward", lambda s: s["status"] == "paused"
                          and 0.005 < forward["positionSeconds"] - s["positionSeconds"] < 1)

    reply = app.resume(session)
    assert reply["accepted"] is True, reply
    resumed = app.wait_for_state(session, lambda s: s["status"] == "playing"
                                 and s["positionSeconds"] > backward["positionSeconds"] + 0.25)
    replacement = app.open(video)
    assert replacement["accepted"] is True and replacement["sessionId"] != session, replacement

    def expect_stale(call, *args, **kwargs):
        try:
            call(*args, **kwargs)
        except LanistaError as error:
            assert error.code == "SESSION_MISMATCH", error
        else:
            raise AssertionError(f"{call.__name__} {args} accepted the replaced playback session")

    expect_stale(app.pause, session)
    expect_stale(app.seek, session, 4)
    expect_stale(app.resume, session)
    stale_video_calls = (
        ("state", {}), ("set-speed", {"speed": 1}),
        ("select-audio-track", {"trackId": audio_id}),
        ("select-subtitle-track", {"trackId": subtitle_id}),
        ("set-volume", {"volume": 80}), ("set-muted", {"muted": True}),
        ("step-frame", {"direction": "forward"}),
    )
    for command, args in stale_video_calls:
        expect_stale(video_command, command, **args)

    return {
        "sessionId": session,
        "replacementSessionId": replacement["sessionId"],
        "positions": {
            "playing": playing["positionSeconds"], "paused": paused["positionSeconds"],
            "sought": sought["positionSeconds"], "frameForward": forward["positionSeconds"],
            "frameBackward": backward["positionSeconds"], "resumed": resumed["positionSeconds"],
        },
        "controls": backward["controls"],
        "staleControlsRejected": True,
    }
