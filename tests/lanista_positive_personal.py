"""Exercise personal commands through a tagged Developer Edition launch."""
import json
import os
from pathlib import Path
from unittest.mock import patch
import uuid

from lanista_live import LanistaPlayback, rejected, until


def reference(index):
    return dict(key=f"private-key-{index}", world="theatre", kind="movie", mediaId="",
                source="fixture", sourceId=str(index), editionId="", title=f"Movie {index}",
                cover="", creator="", year="", route="", payload={"private": "secret"})


def seed(profile):
    import winreg
    profile.mkdir(parents=True)
    assert profile.name.startswith("Colosseum-dltest-playback-")
    history = {"video\x1fprivate": dict(kind="video", id="private", firstActivityAt=1000, lastActivityAt=2000)}
    library = {"theatre\x1f" + title: dict(world="theatre", id=title, title=title, type="movie", addedAt=index)
               for index, title in enumerate(("Zulu", "Alpha"), start=1)}
    library["theatre\x1ftt9991234"] = dict(world="theatre", id="tt9991234", title="AC/DC", type="movie",
                                          addedAt=3, payload=dict(libYear=2025))
    # Legacy local launches store history in tagged QSettings and Library in a tagged INI.
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, rf"Software\Brotherhood\{profile.name}\history") as key:
        winreg.SetValueEx(key, "records", 0, winreg.REG_SZ, json.dumps(history))
    payload = json.dumps(library, separators=(",", ":")).replace("\\", "\\\\").replace('"', '\\"')
    (profile / "collection-store.ini").write_text(f'[collection]\nentries="@ByteArray({payload})"\n', encoding="utf-8")
    progress = {}
    for index, identity in enumerate(["tt1234567:1:1", "tt1234567:1:2", "tt7654321:1:1", "tt7654321:1:2"], 1):
        progress["video\x1f" + identity] = dict(kind="video", id=identity, updatedAt=index * 1000,
            resume=dict(position=index * 10, localPath="private-path"))
    progress["video\x1ftt6543210"] = dict(kind="video", id="tt6543210", updatedAt=10,
                                             _homeServerHidden=True, resume=dict(position=55))
    progress["manga\x1fmal:100"] = dict(kind="manga", id="mal:100", updatedAt=12, title="Chapter",
                                       resume=dict(page=4))
    payload = json.dumps(progress, separators=(",", ":")).replace("\\", "\\\\").replace('"', '\\"')
    (profile / "progress-store.ini").write_text(f'[continue]\nentries="@ByteArray({payload})"\n', encoding="utf-8")


def verify_progress(app):
    call = app.call
    listed = call("progress.list")
    assert listed["total"] == 2 and "tt7654321" not in str(listed) and "private-path" not in str(listed), listed
    first, second = listed["items"]
    assert first["position"] == 40
    assert first["id"] in [row["id"] for row in call("shell.continueList")["items"]]
    inventory = call("progress.list", exact=True)["items"]
    sibling = next(item for item in inventory if item["position"] == 30)
    hidden = next(item for item in inventory if item["position"] == 55)
    assert hidden["hidden"] and not hidden["dismissed"]
    info = call("progress.video", id=sibling["id"])
    assert info["scope"]["count"] == 2 and info["item"]["position"] == 30
    assert info["scope"]["rootId"] == call("progress.video", id=first["id"])["scope"]["rootId"]
    hidden_info = call("progress.video", id=hidden["id"])
    call("progress.reset-video", id=hidden["id"], count=1, confirm=True, revision=hidden_info["revision"])
    rejected(app, "NOT_FOUND", "progress.video", id=hidden["id"])
    manga = call("progress.list", kind="manga")
    assert call("progress.entry", kind="manga", titleId="mal:100")["item"]["id"] == manga["items"][0]["id"]
    assert call("progress.entry", id=sibling["id"])["item"]["position"] == 30
    assert manga["total"] == 1 and manga["items"][0]["page"] == 4
    call("progress.dismiss", id=manga["items"][0]["id"], revision=manga["revision"], confirm=True)
    assert call("progress.list", kind="manga")["total"] == 0
    detail = call("progress.video", id=first["id"])
    assert detail["scope"]["count"] == 2
    target = dict(id=first["id"], revision=detail["revision"])
    rejected(app, "INVALID_ARGUMENT", "progress.reset-video", **target, count=1, confirm=True)
    rejected(app, "INVALID_ARGUMENT", "progress.clear-resume", **target)
    for mode in ["watched", "unwatched", "auto"]:
        result = call("progress.set-watched", **target, mode=mode)
        assert result["scope"]["mode"] == mode and result["scope"]["manual"] == (mode != "auto")
        assert result["item"]["position"] == 40
        rejected(app, "STALE_TARGET", "progress.dismiss", **target, confirm=True)
        target["revision"] = result["revision"]
    hidden = call("progress.dismiss", **target, confirm=True)
    assert hidden["item"]["dismissed"] and call("progress.list")["total"] == 1
    assert call("progress.list", includeDismissed=True)["total"] == 2
    target["revision"] = hidden["revision"]
    cleared = call("progress.clear-resume", **target, confirm=True)
    assert cleared["remainingInGroup"] == 1
    rejected(app, "NOT_FOUND", "progress.video", id=first["id"])
    older = next(item for item in inventory if item["position"] == 10)
    partial = call("progress.clear-resume", id=older["id"], revision=cleared["revision"], confirm=True)
    assert partial["remainingInGroup"] == 1 and call("progress.video", id=second["id"])["item"]["position"] == 20
    reset = call("progress.reset-video", id=second["id"], revision=partial["revision"], count=1, confirm=True)
    assert reset["remainingInGroup"] == 0
    remaining = call("progress.list", includeDismissed=True)
    assert remaining["total"] == 1 and remaining["items"][0]["position"] == 30
    print("PASS progress")


def exercise(app, profile):
    assert Path(app._call("get-state")["appDataRoot"]).resolve() == profile
    call = app.call
    assert call("account.status")["mode"] == "localOnly"
    history = call("personal.history", kind="video")
    assert history["total"] == 1 and "private" not in str(history), history
    hid = history["items"][0]["id"]
    assert call("personal.history-entry", kind="video", titleId="private")["item"]["id"] == hid
    assert call("personal.history-entry", id=hid)["item"]["lastActivityAt"] == 2000
    rejected(app, "INVALID_ARGUMENT", "personal.remove-history-entry", id=hid, revision=history["revision"])
    call("personal.remove-history-entry", id=hid, revision=history["revision"], confirm=True)
    assert not call("personal.history")["items"]
    verify_progress(app)
    rejected(app, "NOT_FOUND", "personal.history-entry", id="0"*32)
    library = call("personal.library", world="theatre", type="movie", sort="title")
    assert [row["title"] for row in library["items"]] == ["AC/DC", "Alpha", "Zulu"], library
    assert call("personal.library", world="theatre", query="zul")["total"] == 1
    fresh = library["items"][0]
    assert call("personal.library-entry", world="theatre", titleId="tt9991234")["item"] == fresh
    assert call("personal.library", world="theatre", sort="year")["items"][0]["year"] == 2025
    progress = call("progress.video", id=fresh["progressId"])
    assert not progress["item"]["resumeRecord"]
    for mode in ("watched", "unwatched", "auto"):
        progress = call("progress.set-watched", id=fresh["progressId"], mode=mode, revision=progress["revision"])
        assert progress["scope"]["mode"] == mode
    memberships = call("personal.memberships", memberId=fresh["id"])
    assert memberships["total"] == 0
    added = call("personal.create-collection", name="With title", memberId=fresh["id"], revision=memberships["revision"])
    created = added["collection"]
    assert created["createdAt"] and created["count"] == 1
    assert call("personal.collection", id=created["id"], kind="film")["items"][0]["title"] == "AC/DC"
    updated = call("personal.set-memberships", memberId=fresh["id"], revision=added["revision"],
                   collectionIds=[], confirm=True)
    assert not updated["collectionIds"]
    restored = call("personal.set-memberships", memberId=fresh["id"], revision=updated["revision"],
                    collectionIds=[created["id"]], confirm=True)
    assert restored["collectionIds"] == [created["id"]]
    call("personal.delete-collection", id=created["id"], revision=restored["revision"], confirm=True)
    lid = library["items"][1]["id"]
    assert call("personal.library-entry", world="theatre", id=lid)["saved"]
    call("personal.remove-library-entry", world="theatre", id=lid, revision=library["revision"], confirm=True)
    assert not call("personal.library-entry", world="theatre", id=lid)["saved"]
    assert not call("personal.library-entry", world="theatre", id="0"*32)["saved"]
    rejected(app, "INVALID_ARGUMENT", "personal.collections", limit=0)
    rejected(app, "INVALID_ARGUMENT", "personal.collections", unexpected=True)
    revision = call("personal.collections")["revision"]
    first = call("personal.create-collection", name="Original", revision=revision)
    cid = first["collection"]["id"]
    rejected(app, "STALE_TARGET", "personal.create-collection", revision=revision, name="Stale")
    path, = profile.rglob("named-collections-v2.json")
    saved = json.loads(path.read_text(encoding="utf-8"))
    saved["collections"][0]["items"] = [dict(reference=reference(i), note="initial") for i in range(2)]
    path.write_text(json.dumps(saved), encoding="utf-8")
    call("personal.reload-collections", revision=first["revision"])
    detail = call("personal.collection", id=cid)
    assert call("personal.collection", id=cid, kind="other")["total"] == 0
    assert "private-key" not in str(detail) and "secret" not in str(detail)
    a, b = [item["id"] for item in detail["items"]]
    args = dict(id=cid, revision=detail["revision"])
    rejected(app, "INVALID_ARGUMENT", "personal.edit-collection", **args, order=[a, a])
    assert call("personal.collection", id=cid) == detail
    changed = call("personal.edit-collection", **args, name="Edited", description="New",
                   order=[b, a], notes={a: "updated"})
    page = call("personal.collection", id=cid, limit=1)
    assert page["items"][0]["id"] == b and page["items"][0]["note"] == "initial"
    assert page["nextOffset"] == 1 and page["collection"]["description"] == "New"
    assert call("personal.collection", id=cid, offset=1)["items"][0]["note"] == "updated"
    second = call("personal.create-collection", name="Copy", revision=changed["revision"], memberId=a)
    assert call("personal.memberships", memberId=a)["total"] == 2
    rejected(app, "STALE_TARGET", "personal.collection", id=cid, revision=page["revision"])
    updated = call("personal.set-memberships", memberId=a, revision=second["revision"],
                   collectionIds=[cid], confirm=True)
    assert updated["collectionIds"] == [cid]
    removed = call("personal.edit-collection", id=cid, revision=updated["revision"], remove=[b])
    assert removed["collection"]["count"] == 1
    args = dict(id=cid, revision=removed["revision"])
    rejected(app, "INVALID_ARGUMENT", "personal.delete-collection", **args)
    call("personal.delete-collection", **args, confirm=True)
    rejected(app, "NOT_FOUND", "personal.collection", id=cid)
    assert call("personal.collections", query="copy")["total"] == 1
    for world, sort in [("theatre", "lastWatched"), ("tankoban", "lastRead")]:
        until(lambda: call("account.open-library", world=world)["open"])
        state = call("personal.library", world=world, view=True, query="AC/DC", sort=sort)
        assert state["sort"] == sort and state["query"] == "AC/DC", state
        if world == "theatre":
            assert call("personal.library", world=world, view=True, type="series")["total"] == 0
            movies = call("personal.library", world=world, view=True, type="movie", sort="year")
            assert movies["type"] == "movie" and movies["total"] == 1, movies
        assert not call("personal.library", world=world, view=True, query="")["query"]
        print("PASS Library controls", world)


if __name__ == "__main__":
    if not __debug__ or os.name != "nt":
        raise RuntimeError("Requires Windows with assertions enabled")
    launch = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]).resolve() / "Brotherhood" / ("Colosseum-dltest-playback-" + launch.hex)
    assert not profile.exists()
    seed(profile)
    with patch.object(uuid, "uuid4", return_value=launch), LanistaPlayback(media_root=profile) as app:
        exercise(app, profile)
    print("PASS personal")
