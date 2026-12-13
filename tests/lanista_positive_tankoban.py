"""Live Tankoban search and chapter catalogue check in a disposable Windows profile."""

from pathlib import Path
import os
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from native.tools.lanista_playback import LanistaError, LanistaPlayback


def wait_for(app, command, complete, *, transient=(), timeout=40, **args):
    deadline = time.monotonic() + timeout
    while True:
        try:
            result = app.call(command, **args)
        except LanistaError as error:
            if error.code not in transient:
                raise
            result = {"error": error.code}
        if complete(result):
            return result
        if time.monotonic() >= deadline:
            raise AssertionError(f"{command} did not settle: {result}")
        time.sleep(0.25)


def run(app):
    query = "One Piece"
    series_id = "mal:13"
    search_request = app.call("tankoban.search", query=query)
    assert search_request["accepted"] is True, search_request
    print("tankoban.search accepted:", query)
    search = wait_for(app, "tankoban.search_results",
                      lambda state: state.get("status") in {"ready", "partial", "failed"})
    assert search["status"] in {"ready", "partial"}, search
    exact = next((item for item in search["items"] if item["id"] == series_id), None)
    assert exact and exact["kind"] == "manga" and "one piece" in exact["title"].lower(), search
    print("tankoban.search_results resolved:", exact)

    opened = app.call("tankoban.open_result", id=exact["id"])
    assert opened == {"accepted": True, "id": series_id}, opened
    print("tankoban.open_result accepted:", series_id)
    series = wait_for(app, "tankoban.series_state",
                      lambda state: state.get("seriesId") == series_id and state.get("status") != "loading",
                      transient=("UNAVAILABLE",))
    assert series["kind"] == "manga" and series["title"] == exact["title"], series
    assert series["status"] == "not_requested" and series["total"] == 0, series
    print("tankoban.series_state resolved:", series["title"], series["seriesId"])

    request = app.call("tankoban.load_chapters", seriesId=series_id)
    assert request == {"accepted": True, "seriesId": series_id}, request
    print("tankoban.load_chapters accepted:", series_id)
    catalogue = wait_for(app, "tankoban.series_state",
                         lambda state: state.get("status") in {"ready", "unavailable"})
    assert catalogue["seriesId"] == series_id and catalogue["status"] == "ready", catalogue
    assert catalogue["total"] > 25 and len(catalogue["items"]) == 25, catalogue
    assert catalogue["nextOffset"] == 25, catalogue
    assert all(item["id"] and item["label"] for item in catalogue["items"]), catalogue
    next_page = app.call("tankoban.series_state", offset=catalogue["nextOffset"])
    assert next_page["total"] == catalogue["total"], next_page
    assert not {item["id"] for item in catalogue["items"]} & {item["id"] for item in next_page["items"]}
    print("tankoban.load_chapters read back:", catalogue["total"], "chapters across bounded pages")


if __name__ == "__main__":
    from tempfile import TemporaryDirectory
    if not __debug__:
        raise RuntimeError("Run without -O")
    with TemporaryDirectory(prefix="lanista-tankoban-") as media, LanistaPlayback(media_root=media) as app:
        run(app)
    print("PASS tankoban positive catalogue journey")
