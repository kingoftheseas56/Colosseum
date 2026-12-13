"""Verify local Tankoban, ebook and audiobook journeys over the real Lanista API.

Call seed(profile_root) before starting LanistaPlayback with the matching tagged
Windows profile, then run(app) after the client connects. All media is synthetic
or checked in. Provider results, wall-clock playback, and user profiles are not
test dependencies.
"""

import json
import os
from pathlib import Path
import re
import shutil
import time
import wave


_TESTS = Path(__file__).resolve().parent
_PROFILE = re.compile(r"Colosseum-dltest-playback-[a-f0-9]{32}")
_MANGA_FIXTURE = _TESTS / "lanista_fixtures" / "journeys" / "open-manga-v1" / "manga"
_BOOK_FIXTURE = _TESTS / "lanista-seeds" / "biblio-long-epub-v1"
_CHAPTER_ID = "journey-manga-ch-1"
_SERIES_ID = "journey-manga-series-v1"
_BOOK_ID = "arc 19 book|test author"
_RECORDING_KEY = "lanista reading fixture|test author"


def _profile_root(path):
    root = Path(path)
    roaming = os.environ.get("APPDATA")
    if not roaming or not root.is_absolute() or not _PROFILE.fullmatch(root.name):
        raise ValueError("Expected an isolated Windows LanistaPlayback AppData root")
    parent = (Path(roaming) / "Brotherhood").resolve()
    if root.resolve() != parent / root.name:
        raise ValueError("The disposable AppData root must be under Brotherhood in Roaming AppData")
    return root


def _write_json(path, data):
    path.write_text(json.dumps(data, indent=2), encoding="utf-8")


def seed(profile_root):
    """Place startup-owned download indexes in a fresh Windows test profile."""
    root = _profile_root(profile_root)
    root.mkdir(parents=True, exist_ok=False)

    manga = root / "manga"
    shutil.copytree(_MANGA_FIXTURE, manga)
    ledger = manga / "index.json"
    index = json.loads(ledger.read_text(encoding="utf-8"))
    index["entries"][_CHAPTER_ID]["dir"] = (manga / _SERIES_ID / "ch-1").as_posix()
    _write_json(ledger, index)

    books = root / "books"
    shutil.copytree(_BOOK_FIXTURE / "books", books)
    shutil.copy2(_BOOK_FIXTURE / "collection-store.ini", root / "collection-store.ini")
    ledger = books / "index.json"
    index = json.loads(ledger.read_text(encoding="utf-8"))
    for entry in index.values():
        entry["path"] = (books / "long-book.epub").as_posix()
    _write_json(ledger, index)

    audiobook = root / "audiobooks" / "lanista-reading-fixture"
    audiobook.mkdir(parents=True)
    files = [audiobook / "01.wav", audiobook / "02.wav"]
    for path in files:
        # Two short local tracks exercise cross-file navigation and a real seek.
        with wave.open(str(path), "wb") as output:
            output.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
            output.writeframes(bytes(10 * 16000 * 2))
    _write_json(audiobook.parent / "index.json", {
        _RECORDING_KEY: {
            "dir": audiobook.as_posix(),
            "title": "Lanista Reading Fixture",
            "author": "Test Author",
            "files": [path.as_posix() for path in files],
            "bytes": sum(path.stat().st_size for path in files),
        }
    })


def _wait(app, command, predicate, *, timeout=25, retry_code=None, **args):
    deadline = time.monotonic() + timeout
    while True:
        try:
            state = app.call(command, **args)
        except RuntimeError as error:
            if retry_code is None or getattr(error, "code", None) != retry_code:
                raise
            state = {"retrying": retry_code}
        else:
            if predicate(state):
                return state
        if state.get("status") in {"failed", "error"}:
            raise AssertionError(f"{command} failed: {state}")
        if time.monotonic() >= deadline:
            raise AssertionError(f"{command} did not reach its expected state: {state}")
        time.sleep(0.15)


def _accept(app, command, **args):
    result = app.call(command, **args)
    assert result.get("accepted") is True, (command, result)
    return result


def _reject(app, command, code, **args):
    try:
        result = app.call(command, **args)
    except RuntimeError as error:
        assert getattr(error, "code", None) == code, (command, error)
        return
    raise AssertionError(f"{command} should reject with {code}, returned {result}")


def _tankoban(app):
    _accept(app, "tankoban.open")
    _reject(app, "tankoban.search", "INVALID_ARGUMENT", query="x")
    args = {"kind": "chapter", "seriesId": _SERIES_ID, "id": _CHAPTER_ID}
    downloads = app.call("tankoban.downloads", kind="chapter", seriesId=_SERIES_ID)
    assert downloads["items"] == [{
        "id": _CHAPTER_ID, "seriesId": _SERIES_ID, "kind": "chapter",
        "title": "Journey Manga Series", "label": "Chapter 1", "pageCount": 3, "available": True,
    }], downloads
    _reject(app, "tankoban.open_download", "WRONG_TARGET", **dict(args, seriesId="different-series"))
    assert not app.call("tankoban.reader_state")["active"]
    _accept(app, "tankoban.open_download", **args)
    opened = _wait(app, "tankoban.reader_state", lambda state: state.get("ready") is True)
    assert (opened["id"], opened["seriesId"], opened["pageCount"]) == (_CHAPTER_ID, _SERIES_ID, 3), opened
    _reject(app, "tankoban.reader_control", "WRONG_TARGET", id="different-entry", action="next")
    _reject(app, "tankoban.reader_control", "INVALID_ARGUMENT", id=_CHAPTER_ID, action="page", page=4)
    _accept(app, "tankoban.reader_control", id=_CHAPTER_ID, action="layout", layout="single_page")
    _wait(app, "tankoban.reader_state", lambda state: state.get("layout") == "single_page" and state.get("ready"))
    _accept(app, "tankoban.reader_control", id=_CHAPTER_ID, action="page", page=2)
    page = _wait(app, "tankoban.reader_state", lambda state: state.get("ready")
                 and state["page"] == state["presentedPage"] == 2)
    _accept(app, "tankoban.reader_control", id=_CHAPTER_ID, action="back")
    _wait(app, "tankoban.reader_state", lambda state: state.get("active") is False)
    _accept(app, "tankoban.open_download", **args)
    resumed = _wait(app, "tankoban.reader_state", lambda state: state.get("ready")
                    and state["seriesId"] == _SERIES_ID and state["presentedPage"] == 2)
    _accept(app, "tankoban.reader_control", id=_CHAPTER_ID, action="back")
    _wait(app, "tankoban.reader_state", lambda state: state.get("active") is False)
    return {"chapterId": page["id"], "presentedPage": page["presentedPage"],
            "resumedPage": resumed["presentedPage"], "closed": True}


def _biblio(app):
    library = _wait(app, "biblio.library",
                    lambda state: any(book["id"] == _BOOK_ID for book in state["books"]))
    book = next(item for item in library["books"] if item["id"] == _BOOK_ID)
    assert (book["bookId"], book["title"]) == (_BOOK_ID, "Arc 19 Book"), book
    detail = _accept(app, "biblio.open_detail", source="library", id=book["id"])
    book_id = detail["bookId"]
    copies = _wait(app, "biblio.copies", lambda state: any(
        copy["source"] == "books" and copy["available"] and copy["format"] == "epub"
        for copy in state["copies"]), retry_code="UNAVAILABLE", bookId=book_id)
    copy = next(item for item in copies["copies"] if item["source"] == "books" and item["available"])
    assert copy["format"] == "epub" and set(copy) == {"id", "source", "available", "format"}, copy
    _reject(app, "biblio.open_copy", "NOT_FOUND", source="books", id="missing-copy", bookId=book_id)
    session = _accept(app, "biblio.open_copy", source="books", id=copy["id"], bookId=book_id)["sessionId"]
    opened = _wait(app, "biblio.reader_state", lambda state: state["status"] == "ready")
    assert opened["sessionId"] == session and opened["position"]["fraction"] < 0.5, opened
    _reject(app, "biblio.navigate", "WRONG_TARGET", sessionId="different-session", action="next")
    _reject(app, "biblio.navigate", "INVALID_ARGUMENT", sessionId=session, action="fraction", fraction=2)
    _accept(app, "biblio.navigate", sessionId=session, action="fraction", fraction=0.75)
    arrived = _wait(app, "biblio.reader_state", lambda state: state["status"] == "ready"
                    and state["sessionId"] == session and state["position"]["fraction"] > 0.5)
    _accept(app, "biblio.close_reader", sessionId=session)
    _wait(app, "biblio.reader_state", lambda state: state["status"] == "inactive")
    return {"bookId": book_id, "fraction": arrived["position"]["fraction"], "closed": True}


def _audiobook(app):
    recordings = app.call("audiobooks.list", query="Lanista Reading Fixture", limit=1)["recordings"]
    assert len(recordings) == 1, recordings
    recording = recordings[0]
    assert recording["recordingKey"] == _RECORDING_KEY and recording["fileCount"] == 2 and recording["playable"], recording
    _reject(app, "audiobooks.open", "RECORDING_UNAVAILABLE", recordingKey="missing-recording")
    _accept(app, "audiobooks.open", recordingKey=_RECORDING_KEY, startPaused=True)
    opened = _wait(app, "audiobooks.state", lambda state: state["status"] == "paused")
    assert opened["fileIndex"] == 0 and opened["durationSeconds"] >= 9, opened
    chapters = app.call("audiobooks.chapters", recordingKey=_RECORDING_KEY, limit=1)
    assert chapters["nextOffset"] == 1 and chapters["chapters"][0]["fileIndex"] == 0, chapters
    second = app.call("audiobooks.chapters", recordingKey=_RECORDING_KEY, offset=1)["chapters"]
    assert len(second) == 1 and second[0]["fileIndex"] == 1, second
    _accept(app, "audiobooks.chapter", recordingKey=_RECORDING_KEY, chapterIndex=second[0]["chapterIndex"])
    _wait(app, "audiobooks.state", lambda state: state["status"] == "paused" and state["fileIndex"] == 1)
    _reject(app, "audiobooks.seek", "WRONG_TARGET", recordingKey=_RECORDING_KEY, fileIndex=0, seconds=3)
    _accept(app, "audiobooks.seek", recordingKey=_RECORDING_KEY, fileIndex=1, seconds=3)
    landed = _wait(app, "audiobooks.state", lambda state: state["status"] == "paused"
                   and abs(state["positionSeconds"] - 3) < 0.35)
    _accept(app, "audiobooks.stop", recordingKey=_RECORDING_KEY)
    _wait(app, "audiobooks.state", lambda state: state["status"] == "idle")
    return {"recordingKey": landed["recordingKey"], "fileIndex": landed["fileIndex"],
            "positionSeconds": landed["positionSeconds"], "stopped": True}


def run(app):
    """Exercise the three readers on a running, seeded Windows LanistaPlayback instance."""
    root = _profile_root(app._call("get-state")["appDataRoot"])
    assert (root / "manga" / _SERIES_ID / "ch-1" / "page_001.png").is_file(), "Call seed() before launch"
    return {"tankoban": _tankoban(app), "biblio": _biblio(app), "audiobooks": _audiobook(app)}
