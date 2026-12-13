"""Verify populated Vault search and exact ebook detail navigation in Windows."""
from contextlib import closing
import json
import os
from pathlib import Path
import re
import sqlite3
import tempfile
from unittest.mock import patch
import uuid
from zipfile import ZIP_STORED, ZipFile

from lanista_live import LanistaPlayback
from lanista_live_reading import _accept, _wait


TARGET = "Lanista Vault Quartz Atlas"
NEIGHBOR = "Lanista Vault Amber Almanac"


def write_epub(path, title):
    with ZipFile(path, "w") as book:
        book.writestr("mimetype", "application/epub+zip", ZIP_STORED)
        book.writestr("META-INF/container.xml", """<?xml version="1.0"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
  <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>""")
        book.writestr("book.opf", f"""<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="fixture">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="fixture">urn:lanista:{path.stem}</dc:identifier>
    <dc:title>{title}</dc:title><dc:creator>Lanista Fixture</dc:creator><dc:language>en</dc:language>
  </metadata>
  <manifest><item id="page" href="page.xhtml" media-type="application/xhtml+xml"/></manifest>
  <spine><itemref idref="page"/></spine>
</package>""")
        book.writestr("page.xhtml", "<html xmlns='http://www.w3.org/1999/xhtml'>"
                      f"<head><title>{title}</title></head><body><p>Synthetic EPUB.</p></body></html>")


def indexed_book(profile, name):
    # Read the identity established by the real scanner, before asking the shell to open it.
    index = (profile / "vault" / "index-v1.sqlite").as_uri() + "?mode=ro"
    with closing(sqlite3.connect(index, uri=True)) as db:
        rows = db.execute(
            "SELECT id, identityId, identityTitle FROM files WHERE kind='book' AND realName=?", (name,)
        ).fetchall()
    assert len(rows) == 1 and rows[0][2] == TARGET, rows
    file_id, book_id, _ = rows[0]
    assert book_id == "epub:" + file_id, (book_id, file_id)
    return file_id, book_id


def run(app, profile, target):
    state = app._call("get-state")
    assert Path(state["appDataRoot"]).resolve() == profile.resolve(), state["appDataRoot"]
    assert app.call("account.status")["mode"] == "localOnly"
    _accept(app, "vault.open")
    _wait(app, "vault.status", lambda state: state["page"] == "visible"
          and state["catalogue"]["ready"] and state["catalogue"]["titles"] == 2
          and not state["scan"]["active"], timeout=50)

    # The complete catalogue includes indexed books without artwork.
    browse = app.call("vault.browse")
    assert browse["total"] == 2 and browse["nextOffset"] is None, browse
    by_title = {row["title"]: row for row in browse["items"]}
    assert set(by_title) == {TARGET, NEIGHBOR}, browse
    title_id = by_title[TARGET]["id"]
    assert re.fullmatch(r"[0-9a-f]{32}", title_id) and by_title[NEIGHBOR]["id"] != title_id
    # Index rows become searchable before asynchronous EPUB identification finishes.
    result = _wait(app, "vault.search", lambda state: state["total"] == 1
                   and state["items"][0]["identified"], query="quartz atlas", timeout=40)
    assert result == {"ready": True, "total": 1, "nextOffset": None, "items": [{
        "id": title_id, "kind": "book", "title": TARGET, "identified": True, "offline": False,
    }]}, result
    print("PASS vault.search", json.dumps(result))

    file_id, book_id = indexed_book(profile, target.name)
    opened = _accept(app, "vault.openDetail", id=title_id)
    assert opened["id"] == title_id, opened
    shell = _wait(app, "shell.state", lambda state: state["backTarget"] == "book")
    assert shell["world"] == "Biblio", shell
    vault = app.call("vault.status")
    assert (vault["page"], vault["destination"]) == ("parked", "book"), vault
    detail = _wait(app, "biblio.copies", lambda state: state["copies"], bookId=book_id,
                   retry_code="UNAVAILABLE")
    assert detail == {"bookId": book_id, "copies": [{
        "id": file_id, "source": "vault", "format": "epub", "available": True,
    }], "nextOffset": None}, detail
    print("PASS vault.openDetail", json.dumps({"vaultId": title_id, "backTarget": shell["backTarget"],
                                               "world": shell["world"], "book": detail}))


def main():
    if os.name != "nt" or not __debug__:
        raise RuntimeError("Use Windows and run with assertions enabled.")
    launch_id = uuid.uuid4()
    profile = Path(os.environ["APPDATA"]) / "Brotherhood" / ("Colosseum-dltest-playback-" + launch_id.hex)
    with tempfile.TemporaryDirectory(prefix="lanista-positive-vault-", ignore_cleanup_errors=True) as temporary:
        media = Path(temporary)
        target = media / (TARGET + ".epub")
        write_epub(target, TARGET)
        write_epub(media / (NEIGHBOR + ".epub"), NEIGHBOR)
        config = profile / "vault" / "config.json"
        config.parent.mkdir(parents=True, exist_ok=False)
        config.write_text(json.dumps({
            "version": 1, "roots": [{"path": media.as_posix(), "confirmed": True, "addedAtMs": 1}],
            "scanIgnore": [], "hidden": [], "kinds": {},
        }), encoding="utf-8")
        with patch.object(uuid, "uuid4", return_value=launch_id), LanistaPlayback(media_root=media) as app:
            run(app, profile, target)


if __name__ == "__main__":
    main()
