"""Exercise the desktop Theatre catalogue and Sources over real Lanista.

The catalogue and title are public. A loopback add-on supplies one direct
candidate for inspection. The test never selects the candidate.
"""
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import threading
from unittest.mock import patch
import uuid

from lanista_live import LanistaError, LanistaPlayback
from lanista_live_catalogues import _reject, _wait, _world


TITLE_ID = "tt0773262"
QUERY = "Dexter"
FIXTURE_ID = "org.colosseum.lanista-theatre-fixture"
MEDIA_ROUTE = "/fixture-only.mkv"
MANIFEST = {
    "id": FIXTURE_ID,
    "name": "Lanista Theatre Fixture",
    "version": "1.0.0",
    "types": ["series"],
    "resources": ["stream"],
    "idPrefixes": [TITLE_ID + ":"],
    "catalogs": [],
}


class FixtureHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.requests.append(self.path)
        if self.path == "/manifest.json":
            response = MANIFEST
        elif self.path.startswith(f"/stream/series/{TITLE_ID}:") and self.path.endswith(".json"):
            origin = f"http://127.0.0.1:{self.server.server_port}"
            response = {"streams": [{"name": "Lanista fixture 1080p", "url": origin + MEDIA_ROUTE}]}
        else:
            self.send_error(404)
            return
        body = json.dumps(response).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_args):
        pass


def seed(profile, port):
    installed = profile / "extensions" / "installed.json"
    installed.parent.mkdir(parents=True, exist_ok=False)
    installed.write_text(json.dumps({
        "v": 1,
        "defaultsVersion": 22,
        "extensions": [{
            "id": FIXTURE_ID,
            "enabled": True,
            "transportUrl": f"http://127.0.0.1:{port}/manifest.json",
            "manifest": MANIFEST,
        }],
    }), encoding="utf-8")


def item_matches(app, object_name, prop, value, timeout_ms=1000):
    try:
        return app._call("ui-wait-for", object=object_name, prop=prop,
                         value=value, timeout_ms=timeout_ms)["matched"]
    except LanistaError as error:
        if error.code != "WAIT_TIMEOUT":
            raise
        return False


def key(app, name):
    assert app._call("ui-keypress", key=name)["pressed"] == name


def open_source_picker(app):
    # Download mode uses the normal picker and suppresses Smart Pick and
    # prefetch. Choosing the menu entry does not enqueue any transfer.
    episodes = "theatreEpisodeVirtualSpace"
    for _ in range(26):
        if item_matches(app, episodes, "activeFocus", "true", timeout_ms=55):
            break
        key(app, "Tab")
    else:
        raise AssertionError("Tab did not reach the Theatre episode list")
    key(app, "Shift+F10")
    page = "theatreSeriesPage"
    assert item_matches(app, page, "episodeContextOpen", "true"), "Episode menu did not open"
    assert item_matches(app, page, "episodeContextChoice", "play"), "Unexpected initial menu choice"
    key(app, "Down")
    assert item_matches(app, page, "episodeContextChoice", "download"), "Download picker was not selected"
    key(app, "Return")


def run(app, provider):
    assert app.call("account.status")["mode"] == "localOnly"
    _world(app, "Theatre")
    search = app.call("theatre.search", query=QUERY)
    assert search == {"accepted": True, "query": QUERY}, search
    print("PASS theatre.search", search)
    _reject(app, "theatre.results", "STALE_TARGET", query="Unrelated title")
    results = _wait(app, "theatre.results", lambda state: state["status"] != "loading",
                    timeout=65, query=QUERY)
    matches = [row for row in results["results"] if row["id"] == TITLE_ID]
    assert results["status"] in {"ready", "partial"} and len(matches) == 1, results
    assert matches[0]["type"] == "series" and matches[0]["title"] == QUERY, matches
    assert all(row.keys() == {"id", "type", "title", "year"} for row in results["results"]), results
    print("PASS theatre.results", results["status"], len(results["results"]), matches[0])
    opened = app.call("theatre.open", id=TITLE_ID, type="series")
    assert opened == {"accepted": True, "id": TITLE_ID, "type": "series"}, opened
    detail = _wait(app, "theatre.detail", lambda state: state.get("status") in {"ready", "failed"},
                   retry=("UNAVAILABLE",), timeout=65, id=TITLE_ID)
    assert detail["status"] == "ready" and detail["id"] == detail["resolvedId"] == TITLE_ID, detail
    assert detail["title"] == QUERY and detail["type"] == "series", detail
    media_ids = {row["mediaId"] for row in detail["episodes"]}
    assert f"{TITLE_ID}:1:1" in media_ids, detail
    print("PASS theatre.open and theatre.detail", detail["title"], detail["episodeCount"])
    assert app.call("theatre.sources", id=TITLE_ID) == {"id": TITLE_ID, "open": False}
    extensions = app.call("settings.extensions")
    assert extensions["nextOffset"] is None, extensions
    enabled = {entry["id"] for entry in extensions["items"] if entry["enabled"]}
    assert FIXTURE_ID in enabled and enabled <= {FIXTURE_ID, "colosseum.catalogue.turntable"}, extensions
    assert not app.call("downloads.list")["jobs"]
    open_source_picker(app)
    source = _wait(app, "theatre.sources",
                   lambda state: state["open"] and state["status"] != "loading", timeout=30, id=TITLE_ID)
    assert source["status"] == "ready" and source["mode"] == "download", source
    assert source["rowCount"] == source["visibleCount"] == source["stremioCount"] == 1, source
    assert source["localCount"] == source["homeServerCount"] == source["nuvioCount"] == 0, source
    media_id = source["mediaId"]
    assert media_id in media_ids, source
    stream_route = f"/stream/series/{media_id}.json"
    assert provider.requests.count(stream_route) == 1, provider.requests
    assert set(provider.requests) <= {"/manifest.json", stream_route}, provider.requests
    assert app.call("theatre.sources", id=TITLE_ID, mediaId=media_id) == source
    _reject(app, "theatre.sources", "STALE_TARGET", id=TITLE_ID, mediaId=f"{TITLE_ID}:99:99")
    assert "http" not in json.dumps(source) and MEDIA_ROUTE not in json.dumps(source), source
    assert not app.call("downloads.list")["jobs"]
    assert app.call("shell.state")["backTarget"] == "theatreSeries"
    print("PASS theatre.sources", source)


def main():
    if not __debug__:
        raise RuntimeError("Run without -O to enable assertions")
    if os.name != "nt":
        raise RuntimeError("The fixture uses the Windows isolated profile layout")
    launch = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]) / "Brotherhood" / f"Colosseum-dltest-playback-{launch.hex}"
    with ThreadingHTTPServer(("127.0.0.1", 0), FixtureHandler) as provider:
        provider.requests = []
        seed(profile, provider.server_port)
        worker = threading.Thread(target=provider.serve_forever, daemon=True)
        worker.start()
        try:
            with patch.object(uuid, "uuid4", return_value=launch), LanistaPlayback(media_root=profile) as app:
                run(app, provider)
        finally:
            provider.shutdown()
            worker.join()
    print("PASS positive Theatre")


if __name__ == "__main__":
    main()
