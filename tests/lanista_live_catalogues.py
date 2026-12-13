"""Catalogue smoke checks for an already running, isolated LanistaPlayback app."""

import re
import time

from native.tools.lanista_playback import LanistaError


def _wait(app, command, ready, *, retry=(), timeout=15, **args):
    deadline = time.monotonic() + timeout
    while True:
        try:
            observed = app.call(command, **args)
        except LanistaError as error:
            if error.code not in retry:
                raise
            observed = {"error": error.code}
        if ready(observed):
            return observed
        if time.monotonic() >= deadline:
            raise AssertionError(f"{command} did not reach the expected state: {observed}")
        time.sleep(0.2)


def _reject(app, command, code, **args):
    try:
        reply = app.call(command, **args)
    except LanistaError as error:
        assert error.code == code, f"{command} expected {code}, got {error}"
        return
    raise AssertionError(f"{command} expected {code}, got {reply}")


def _world(app, name):
    assert app.call("shell.open", world=name)["accepted"]
    return _wait(app, "shell.state", lambda state: state["world"] == name
                 and state["worldLoad"] == "ready", timeout=60)


def _home(app):
    return _wait(app, "shell.state", lambda state: state["world"] == "Home"
                 and state["homeVisible"] and state["backTarget"] == "homeTop")


def run(app):
    """Exercise bundled and local routes without requiring provider results."""
    _home(app)
    _reject(app, "theatre.results", "WRONG_TARGET", query="Dexter")

    name = "Dexter"
    roster = app.call("universes.list", query=name)
    assert any(row["name"] == name and row["kind"] == "universe" for row in roster["items"])
    assert app.call("universes.open", name=name)["accepted"]

    def dexter_foreground(state):
        active = state.get("active") or {}
        return not state.get("opening") and active.get("name") == name and active.get("foreground")

    _wait(app, "universes.state", dexter_foreground)
    first = app.call("universes.items", name=name, medium="screen", limit=2)
    assert len(first["items"]) == 2 and first["nextOffset"] == 2, first
    rows = app.call("universes.items", name=name, medium="screen", query="season 4")["items"]
    title_id = "tt0773262"
    item_key = f"screen:{title_id}:season:4"
    assert any(row["key"] == item_key and row["available"] for row in rows), rows
    _reject(app, "universes.open-item", "NOT_FOUND", name=name, key="screen:tt0773262:season:999")
    assert app.call("universes.open-item", name=name, key=item_key)["accepted"]
    detail = _wait(app, "theatre.detail", lambda result: result.get("id") == title_id,
                   retry=("UNAVAILABLE",), id=title_id)
    assert detail["type"] == "series", detail
    assert app.call("shell.back")["accepted"]
    _wait(app, "universes.state", dexter_foreground)
    assert app.call("universes.close", name=name)["accepted"]
    _wait(app, "universes.state", lambda state: state["active"] is None and state["opening"] is None)

    theatre = _world(app, "Theatre")
    _reject(app, "theatre.results", "STALE_TARGET", query=name)
    _reject(app, "theatre.open", "INVALID_ARGUMENT", id="file:///outside.mp4", type="movie")

    if theatre["vinylEnabled"]:
        _world(app, "Vinyl")
        _wait(app, "vinyl.queue", lambda result: "playback" in result, retry=("UNAVAILABLE",))
        _reject(app, "vinyl.search", "INVALID_ARGUMENT", mode="local", kind="songs", query=name)
        query = "lanista-catalogue-smoke-no-match"
        assert app.call("vinyl.search", mode="local", query=query)["accepted"]
        result = _wait(app, "vinyl.search-results", lambda state: state.get("status") != "pending",
                       mode="local", query=query)
        assert result["status"] == "ready" and result["items"] == [], result
        vinyl = "local search ready"
    else:
        _reject(app, "shell.open", "UNAVAILABLE", world="Vinyl")
        vinyl = "disabled in this build"

    assert app.call("shell.open", world="Home")["accepted"]
    _home(app)
    assert app.call("vault.open")["accepted"]
    _wait(app, "vault.status", lambda state: state["page"] == "visible"
          and state["catalogue"]["ready"])
    vault = app.call("vault.browse", limit=2)
    assert vault["ready"] and len(vault["items"]) <= 2, vault
    assert all(re.fullmatch(r"[0-9a-f]{32}", row["id"]) for row in vault["items"]), vault
    _reject(app, "vault.browse", "BAD_ARGUMENT", limit=51)
    assert app.call("shell.back")["accepted"]
    _home(app)
    return {"universes": item_key, "theatre": detail["id"], "vinyl": vinyl,
            "vault": {"ready": vault["ready"], "total": vault["total"]}}
