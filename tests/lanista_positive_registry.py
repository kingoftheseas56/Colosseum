"""Check exact-target registry changes and cancellation in a disposable profile."""
from contextlib import ExitStack
import json
import os
from pathlib import Path
from unittest.mock import patch
import uuid

from lanista_live import LanistaPlayback, rejected, until
from lanista_positive_downloads import Function0008Fixture, seed


def verify(app, fixture):
    call = app.call
    assert call("account.status")["mode"] == "localOnly"
    jobs = call("downloads.list")["jobs"]
    assert len(jobs) == 2 and all(row["canRetry"] and row["canCancel"] for row in jobs), jobs
    assert call("downloads.cancel", id=jobs[1]["id"], confirm=True)["accepted"]
    assert [job["id"] for job in call("downloads.list")["jobs"]] == [jobs[0]["id"]]
    job_id = jobs[0]["id"]
    assert call("downloads.retry", id=job_id)["accepted"]
    assert fixture.download_prefix_sent.wait(timeout=15)
    until(lambda: call("downloads.status", id=job_id)["job"]["canCancel"])
    print("PASS downloads.retry")
    rejected(app, "WRONG_STATE", "downloads.retry", id=job_id)
    rejected(app, "WRONG_STATE", "downloads.dismiss-failure", id=job_id, confirm=True)
    rejected(app, "INVALID_ARGUMENT", "downloads.cancel", id=job_id)
    assert call("downloads.cancel", id=job_id, confirm=True)["accepted"]
    until(lambda: not call("downloads.list")["jobs"])
    print("PASS downloads.cancel")

    def registry():
        state = call("settings.extensions")
        assert fixture.base_url not in str(state)
        return state, [x for x in state["items"] if x["id"] == fixture.manifest()["id"]]

    state, rows = registry()
    assert len(rows) == 2 and rows[0]["instance"] != rows[1]["instance"], state
    a, b = rows
    target = dict(instance=b["instance"], revision=state["revision"])
    rejected(app, "INVALID_ARGUMENT", "settings.remove-extension", **target)
    rejected(app, "INVALID_ARGUMENT", "settings.set-extension-enabled", **target, enabled=1)
    changed = call("settings.set-extension-enabled", **target, enabled=False)
    assert not changed["enabled"]
    rejected(app, "STALE_TARGET", "settings.remove-extension", **target, confirm=True)
    target["revision"] = changed["revision"]
    rejected(app, "INVALID_ARGUMENT", "settings.move-extension", **target, world="unknown", direction="up")
    moved = call("settings.move-extension", **target, world="theatre", direction="up")
    assert moved["index"] == a["index"]
    state, rows = registry()
    assert [x["enabled"] for x in rows] == [False, True]
    target["revision"] = moved["revision"]
    assert call("settings.remove-extension", **target, confirm=True)["removed"]
    state, rows = registry()
    assert len(rows) == 1 and rows[0]["instance"] == a["instance"] and rows[0]["enabled"]
    print("PASS registry exact-instance controls")


if __name__ == "__main__":
    if not __debug__ or os.name != "nt":
        raise RuntimeError("Requires Windows with assertions enabled")
    launch = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]).resolve() / "Brotherhood" / ("Colosseum-dltest-playback-" + launch.hex)
    assert not profile.exists()
    with Function0008Fixture(hold_download=True) as fixture, ExitStack() as stack:
        seed(profile, fixture)
        queue = profile / "videos" / "queue.json"
        jobs = json.loads(queue.read_text(encoding="utf-8"))
        jobs[0]["state"] = "failed"
        jobs.append(dict(jobs[0], request=dict(jobs[0]["request"], id="tt9917733", title="Other"),
                         outputPath=(queue.parent / "other.mp4").as_posix()))
        queue.write_text(json.dumps(jobs), encoding="utf-8")
        path = profile / "extensions" / "installed.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        data["extensions"].append(dict(data["extensions"][0], transportUrl=fixture.base_url + "/other/manifest.json"))
        path.write_text(json.dumps(data), encoding="utf-8")
        with patch.object(uuid, "uuid4", return_value=launch):
            app = stack.enter_context(LanistaPlayback(media_root=profile))
        assert Path(app._call("get-state")["appDataRoot"]).resolve() == profile
        verify(app, fixture)
