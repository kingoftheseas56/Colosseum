"""Real desktop Lanista checks. Each suite owns a fresh, local-only app process."""
import argparse
from contextlib import ExitStack
import os
from pathlib import Path
import sys
import time
from unittest.mock import patch
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from native.tools.lanista_playback import LanistaPlayback, LanistaError


class CheckedLaunch(LanistaPlayback):
    """Count actual replies separately from commands tested only for refusal."""

    def call(self, action, /, **args):
        try:
            result = super().call(action, **args)
        except LanistaError:
            self.refused.add(action)
            raise
        self.answered.add(action)
        return result


def rejected(app, code, action, **args):
    try:
        app.call(action, **args)
    except LanistaError as exc:
        assert exc.code == code, (action, exc)
        return
    raise AssertionError(f"{action} should have returned {code}")


def until(check):
    deadline = time.monotonic() + 15
    while not check():
        if time.monotonic() > deadline:
            raise AssertionError("Timed out waiting for the requested state")
        time.sleep(0.2)


def core(app):
    entries = app.app_commands()
    names = {entry["name"] for entry in entries}
    assert len(names) == len(entries)
    assert all(e["description"] and isinstance(e["arguments"], dict) and e["returns"] for e in entries)
    groups = {name.split(".")[0] for name in names}
    assert set("shell account personal settings downloads biblio tankoban audiobooks video vinyl vault theatre universes".split()) <= groups
    print(f"{len(names)} unique actions in {len(groups)} groups")
    rejected(app, "UNKNOWN_CMD", "app.invalid")
    assert app.call("account.status")["mode"] == "localOnly"
    assert app.call("shell.state")["homeVisible"]
    rejected(app, "INVALID_ARGUMENT", "shell.open", world="unknown")
    rejected(app, "INVALID_ARGUMENT", "shell.continueOpen", id="")
    assert isinstance(app.call("shell.continueList")["items"], list)
    assert app.call("downloads.list")["jobs"] == []
    for world in ("biblio", "theatre", "tankoban", "vinyl"):
        assert app.call("downloads.completed", world=world)["total"] == 0
    for verb in ("pause", "resume", "status"):
        rejected(app, "INVALID_ARGUMENT", "downloads." + verb, id="not-a-job")
    assert "books" in app.call("biblio.catalogue")
    for verb in ("play", "pause", "speed"):
        rejected(app, "WRONG_TARGET", "audiobooks." + verb, recordingKey="not-playing")
    for verb in ("search_results", "open_result", "series_state"):
        rejected(app, "UNAVAILABLE", "tankoban." + verb)
    rejected(app, "INVALID_ARGUMENT", "tankoban.load_chapters")
    rejected(app, "INVALID_ARGUMENT", "theatre.search", query="x")
    rejected(app, "STALE_TARGET", "theatre.sources", id="tt0773262")
    for verb in ("search", "openDetail"):
        rejected(app, "UNAVAILABLE", "vault." + verb)
    for verb in ("search-more", "open-album", "album", "play-result", "play-track", "transport"):
        rejected(app, "UNAVAILABLE", "vinyl." + verb)
    print("Isolated profile, Continue, download inventories and invalid or unopened targets passed")
    for value in (True, False):
        app.call("settings.set-reduced-motion", enabled=value)
        assert app.call("settings.state")["reducedMotion"] is value
    assert "items" in app.call("settings.extensions")
    assert "dlna" in app.call("settings.network-state")
    app.call("settings.open", page="extensions")
    until(lambda: app.call("settings.state")["extensionsOpen"])
    app.call("shell.back")
    until(lambda: not app.call("settings.state")["extensionsOpen"])
    print("Settings round trip and Back passed")
    for surface in ("history", "collections"):
        app.call("account.open-" + surface)
        until(lambda: app.call("account." + surface)["open"])
        app.call("shell.back")
        until(lambda: not app.call("account." + surface)["open"])
    until(lambda: app.call("account.open-library", world="biblio")["ready"])
    until(lambda: app.call("account.library", world="biblio")["open"])
    print("History, Collections and Library navigation passed")


def main():
    if not __debug__:
        raise RuntimeError("Run without -O to enable assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=["core", "reading", "video", "catalogues"])
    parser.add_argument("--video", type=Path, required=True)
    args = parser.parse_args()
    with ExitStack() as stack:
        if args.suite == "reading":
            import lanista_live_reading as reading
            if os.name != "nt":
                parser.error("The reading fixture requires the Windows profile layout")
            launch = uuid.uuid4()
            profile = Path(os.environ["APPDATA"]) / "Brotherhood" / ("Colosseum-dltest-playback-" + launch.hex)
            reading.seed(profile)
            stack.enter_context(patch.object(uuid, "uuid4", return_value=launch))
        app = stack.enter_context(CheckedLaunch(media_root=args.video.resolve(strict=True).parent))
        app.answered, app.refused = set(), set()
        if args.suite == "core":
            core(app)
        elif args.suite == "reading":
            print(reading.run(app))
        elif args.suite == "catalogues":
            import lanista_live_catalogues
            print(lanista_live_catalogues.run(app))
        else:
            import lanista_live_video
            print(lanista_live_video.run(app, args.video.resolve()))
    print("Answered", *sorted(app.answered))
    print("Refused", *sorted(app.refused))
    print("PASS", args.suite)


if __name__ == "__main__":
    main()
