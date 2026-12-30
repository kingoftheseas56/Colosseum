"""Exercise Vinyl's desktop Lanista commands with isolated, synthetic catalogue and audio."""
from array import array
import hashlib
import json
import math
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch
import uuid
import wave

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from native.tools.lanista_playback import LanistaPlayback
from lanista_live_catalogues import _reject, _wait, _world


LOCAL_QUERY = "Lanista Vinyl Local"
ALBUM_ID = "vinyl:local-album:lanista-positive"
EDITION_ID = "vinyl:local-edition:lanista-positive"
ONLINE_QUERY = "Lanista Vinyl Cached Songs"
FIRST_VIDEO, SECOND_VIDEO = "Lanista0001", "Lanista0002"


def write_audio(path, hz, seconds):
    rate = 16000
    tone = array("h", (int(4000 * math.sin(2 * math.pi * hz * index / rate))
                       for index in range(rate)))
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        out.writeframes(tone.tobytes() * seconds)
    stat = path.stat()
    # Mirrors the Vault identity of a locally indexed Windows track.
    basis = f"{path.resolve().as_posix().lower()}::{stat.st_size}::{stat.st_mtime_ns // 1_000_000}"
    return "vault:" + hashlib.sha1(basis.encode()).hexdigest()


def seed_profile(profile, media):
    profile.mkdir(parents=True, exist_ok=False)
    tracks = []
    for disc, (hz, seconds) in enumerate(((220, 24), (330, 30)), start=1):
        path = media / f"disc-{disc}.wav"
        track_id = write_audio(path, hz, seconds)
        tracks.append({"id": track_id, "title": f"Fixture disc {disc}",
                       "disc": disc, "number": 1, "seconds": seconds,
                       "available": True, "localPath": path.as_posix()})
    album = {"id": ALBUM_ID, "browseId": ALBUM_ID, "title": LOCAL_QUERY,
             "origin": "local", "type": "Album", "artists": ["Fixture Artist"],
             "tracks": tracks, "editions": [{"id": EDITION_ID, "title": LOCAL_QUERY, "tracks": tracks}]}
    entry = {"id": ALBUM_ID, "world": "Vinyl", "type": "album", "title": LOCAL_QUERY,
             "addedAt": 1756314000000, "cover": "", "payload": {"version": 1, "album": album}}
    entries = json.dumps({"Vinyl\x1f" + ALBUM_ID: entry}, separators=(",", ":"))
    # QSettings INI stores the Collection JSON as a quoted ByteArray.
    ini = entries.replace("\\", "\\\\").replace('"', '\\"')
    (profile / "collection-store.ini").write_text(
        f'[collection]\nentries="@ByteArray({ini})"\n', encoding="utf-8")
    return [track["id"] for track in tracks]


def fixture_song(video, title):
    track = {"id": f"ytm:track:{video}", "title": title, "videoId": video, "seconds": 30}
    record = {"id": f"ytm:album:track:{video}", "browseId": f"ytm:track:{video}",
              "title": title, "type": "Song", "origin": "youtube-music",
              "artists": ["Fixture Artist"], "tracks": [track]}
    item = {"id": track["id"], "trackId": track["id"], "title": title, "kind": "songs",
            "trackIndex": 0, "albumId": record["id"]}
    return item, record


def seed_catalogue_cache(root):
    """Seed the real VinylProvider cache format for this one query and page cursor."""
    root = root / "vinyl" / "catalogue"
    root.mkdir(parents=True, exist_ok=True)
    cursor = {"version": 1, "operation": "cataloguePage", "kind": "songs",
              "value": ONLINE_QUERY, "offset": 1, "token": "LanistaNextPage", "region": "US"}

    def write_page(kind, request_cursor, next_cursor, songs=()):
        request = {"cursor": request_cursor, "kind": kind, "operation": "cataloguePage", "value": ONLINE_QUERY}
        digest = hashlib.sha256(json.dumps(request, separators=(",", ":"), sort_keys=True).encode()).hexdigest()
        items, records = zip(*songs) if songs else ((), ())
        offset = request_cursor.get("offset", 0)
        page = {"version": 1, "query": ONLINE_QUERY, "kind": kind, "source": "youtube-music",
                "items": items, "records": records, "offset": offset, "nextOffset": offset + len(items),
                "nextCursor": next_cursor, "complete": not next_cursor}
        (root / f"{digest}.json").write_text(json.dumps(page), encoding="utf-8")

    # Search submits all four kinds, so populate the empty kinds too.
    for kind in ("albums", "artists", "playlists"):
        write_page(kind, {}, {})
    write_page("songs", {}, cursor, (fixture_song(FIRST_VIDEO, "Cached song one"),))
    write_page("songs", cursor, {}, (fixture_song(SECOND_VIDEO, "Cached song two"),))


def seed_downloads(profile, media):
    """Seed two finished downloads in the real ledger format, each owning its folder."""
    done = []
    for number, title in enumerate(("Lanista Copy Kept", "Lanista Copy Deleted"), start=1):
        folder = media.resolve() / "Music" / f"Album-lanista-{number}"
        folder.mkdir(parents=True)
        track = folder / "01.wav"
        write_audio(track, 440, 1)
        done.append({"id": f"{number:040x}", "folder": folder.as_posix(), "scope": "legacy", "title": title,
                     "artist": "Fixture Artist", "albumEditionId": "", "bytes": track.stat().st_size,
                     "addedAt": 1756314000000 + number, "imported": True, "paths": [track.as_posix()]})
    ledger = profile / "vinyl" / "album-downloads.json"
    ledger.parent.mkdir(parents=True, exist_ok=True)
    ledger.write_text(json.dumps({"active": [], "done": done}), encoding="utf-8")
    return ledger, done


def delete_download(app, ledger, done):
    kept, doomed = done
    listed = app.call("vinyl.downloads")["items"]
    assert {(row["id"], row["availability"]) for row in listed} == {
        (row["id"], "ready") for row in done}, listed
    _reject(app, "vinyl.delete-download", "INVALID_ARGUMENT", downloadId=doomed["id"])
    _reject(app, "vinyl.delete-download", "STALE_TARGET", downloadId="f" * 40, confirm=True)
    assert Path(doomed["folder"]).is_dir()
    assert app.call("vinyl.delete-download", downloadId=doomed["id"], confirm=True) == {"deleted": True}
    assert not Path(doomed["folder"]).exists()
    assert Path(kept["paths"][0]).is_file()
    left = _wait(app, "vinyl.downloads", lambda state: len(state["items"]) == 1)["items"]
    assert [row["id"] for row in left] == [kept["id"]], left
    assert [row["id"] for row in json.loads(ledger.read_text(encoding="utf-8"))["done"]] == [kept["id"]]
    _reject(app, "vinyl.delete-download", "STALE_TARGET", downloadId=doomed["id"], confirm=True)
    print("PASS vinyl.delete-download")


def accepted(app, command, **args):
    result = app.call(command, **args)
    assert result["accepted"] is True, (command, result)
    return result


def search_results(app, mode, query, kind, count):
    state = _wait(app, "vinyl.search-results", lambda page: page["status"] != "pending",
                  mode=mode, query=query, kind=kind)
    assert (state["status"], state["count"]) == ("ready", count), state
    return state


def playback(app, predicate):
    return _wait(app, "vinyl.queue", lambda result: predicate(result["playback"]))["playback"]


def run(app, tracks):
    _world(app, "Vinyl")
    _wait(app, "vinyl.queue", lambda result: "playback" in result, retry=("UNAVAILABLE",))
    saved = _wait(app, "personal.library", lambda result: result.get("total", 0) > 0,
                  retry=("UNAVAILABLE",), world="vinyl", type="album", query=LOCAL_QUERY)
    assert saved["items"][0]["title"] == LOCAL_QUERY, saved
    print("PASS Vinyl Library")
    accepted(app, "vinyl.search", mode="local", query=LOCAL_QUERY)
    albums = search_results(app, "local", LOCAL_QUERY, "albums", 1)
    assert albums["items"][0]["id"] == ALBUM_ID, albums

    accepted(app, "vinyl.open-album", mode="local", query=LOCAL_QUERY, albumId=ALBUM_ID)
    album = _wait(app, "vinyl.album", lambda state: state["status"] != "pending", disc=1)
    assert (album["status"], album["albumId"], album["editionId"], album["discCount"], album["disc"]) == (
        "ready", ALBUM_ID, EDITION_ID, 2, 1), album
    assert album["items"] == [{"index": 0, "trackId": tracks[1], "title": "Fixture disc 2",
                               "seconds": 30, "available": True}], album
    print("vinyl.open-album vinyl.album", album)

    selection = dict(albumId=ALBUM_ID, editionId=EDITION_ID, disc=1, index=0,
                     trackId=tracks[1], action="play")
    _reject(app, "vinyl.play-track", "STALE_TARGET", **dict(selection, trackId=tracks[0]))
    started = accepted(app, "vinyl.play-track", **selection)["playback"]
    occurrence = started["occurrenceId"]
    assert occurrence and started["trackId"] == tracks[1], started
    loaded = playback(app, lambda state: state["loaded"] and state["duration"] > 29
                      and state["occurrenceId"] == occurrence and state["position"] > 0.15)
    assert loaded["count"] == 2, loaded
    print("vinyl.play-track", loaded)

    target = {"occurrenceId": occurrence}
    _reject(app, "vinyl.transport", "STALE_TARGET", occurrenceId="queue:stale", action="pause")
    accepted(app, "vinyl.transport", **target, action="pause")
    hold = playback(app, lambda state: state["paused"] and state["occurrenceId"] == occurrence)
    accepted(app, "vinyl.transport", **target, action="seek", seconds=8.0)
    sought = playback(app, lambda state: state["paused"] and not state["seekPending"]
                      and state["occurrenceId"] == occurrence and abs(state["position"] - 8.0) < 0.3)
    accepted(app, "vinyl.transport", **target, action="resume")
    resumed = playback(app, lambda state: not state["paused"] and state["position"] > 8.3
                       and state["occurrenceId"] == occurrence)
    accepted(app, "vinyl.transport", **target, action="pause")
    playback(app, lambda state: state["paused"] and state["occurrenceId"] == occurrence)
    print("vinyl.transport", {"occurrenceId": occurrence, "held": hold["position"],
                              "seek": sought["position"], "resumed": resumed["position"]})

    accepted(app, "vinyl.search", mode="online", query=ONLINE_QUERY, kind="songs")
    first = search_results(app, "online", ONLINE_QUERY, "songs", 1)
    first_id = fixture_song(FIRST_VIDEO, "")[0]["id"]
    second_id = fixture_song(SECOND_VIDEO, "")[0]["id"]
    assert first["providerHasMore"] and [item["id"] for item in first["items"]] == [first_id], first
    accepted(app, "vinyl.search-more", query=ONLINE_QUERY, kind="songs")
    second = search_results(app, "online", ONLINE_QUERY, "songs", 2)
    assert not second["providerHasMore"] and [item["id"] for item in second["items"]] == [first_id, second_id], second
    print("vinyl.search-more", second)

    accepted(app, "vinyl.play-result", query=ONLINE_QUERY, trackId=second_id, action="append")
    queue = app.call("vinyl.queue")
    assert queue["playback"]["occurrenceId"] == occurrence and queue["playback"]["paused"], queue
    assert [item["trackId"] for item in queue["items"]] == [*tracks, second_id], queue
    assert len(set(item["occurrenceId"] for item in queue["items"])) == 3, queue
    print("vinyl.play-result append", queue["items"][-1])


def main():
    if os.name != "nt" or not __debug__:
        raise RuntimeError("Run this fixture on Windows without -O")
    with tempfile.TemporaryDirectory(prefix="lanista-positive-vinyl-") as temp:
        media = Path(temp)
        launch = uuid.uuid4()
        tag = "Colosseum-dltest-playback-" + launch.hex
        profile = Path(os.environ["APPDATA"]) / "Brotherhood" / tag
        tracks = seed_profile(profile, media)
        downloads = seed_downloads(profile, media)
        with patch.object(uuid, "uuid4", return_value=launch):
            with LanistaPlayback(media_root=media) as app:
                state = app._call("get-state")
                assert Path(state["appDataRoot"]).resolve() == profile.resolve(), state["appDataRoot"]
                cache = Path(state["cacheRoot"]).resolve()
                assert tag in cache.parts, "Lanista cache is outside the disposable profile"
                seed_catalogue_cache(cache)
                run(app, tracks)
                delete_download(app, *downloads)
    print("PASS Vinyl positive Lanista commands. Online paging and append use cached fixture metadata.")


if __name__ == "__main__":
    main()
