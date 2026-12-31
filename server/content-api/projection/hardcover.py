"""Prepare a frozen Hardcover input for ColosseumDB's existing packed catalogue.

Set HARDCOVER_API_TOKEN (read:catalog). Request a bounded set of popular books
with --limit, or repeat --slug for exact titles. Pass the resulting database
to packed.py --hardcover-source when building a new catalogue revision.
"""
import argparse
from contextlib import closing
import json
import math
import os
from pathlib import Path
import sqlite3
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, HTTPRedirectHandler, build_opener

from prepare import file_hash

ENDPOINT = "https://api.hardcover.app/v1/graphql"
VERSION = "colosseum-hardcover-v1"
# Explicitly select bibliographic facts and attributed aggregates only. Never
# import libraries, reviews, lists, descriptions or image content.
BOOKS = """
query CatalogueBooks($where: books_bool_exp!, $limit: Int!, $offset: Int!) {
  books(where: $where, limit: $limit, offset: $offset,
        order_by: [{users_count: desc}, {id: asc}]) {
    id title slug release_year image { url } users_count rating ratings_count
    contributions(order_by: {id: asc}) {
      author { id name } contribution contributor_role { slug }
    }
    book_series(order_by: {id: asc}) {
      series { id name } position featured
    }
  }
}
"""
EDITIONS = """
query CatalogueEditions($ids: [Int!]!, $after: Int!, $limit: Int!) {
  editions(where: {book_id: {_in: $ids}, id: {_gt: $after}, canonical_id: {_is_null:true}},
           limit: $limit, order_by: {id: asc}) {
    id book_id title reading_format { format } language { code2 }
    isbn_10 isbn_13 asin release_year
  }
}
"""

# Keep source identities separate. Neither identical titles nor an ISBN shared
# by multiple editions is reliable evidence for merging library entries.
SCHEMA = """
CREATE TABLE book(id INTEGER PRIMARY KEY, title TEXT NOT NULL, slug TEXT NOT NULL UNIQUE,
    year INTEGER, cover_url TEXT, hardcover_readers INTEGER, hardcover_rating REAL,
    hardcover_ratings_count INTEGER);
CREATE TABLE credit(book_id INTEGER NOT NULL REFERENCES book, ordinal INTEGER NOT NULL,
    person_id INTEGER NOT NULL, name TEXT NOT NULL, role TEXT, PRIMARY KEY(book_id,ordinal));
CREATE TABLE book_series(book_id INTEGER NOT NULL REFERENCES book, series_id INTEGER NOT NULL,
    name TEXT NOT NULL, position REAL, featured INTEGER NOT NULL, PRIMARY KEY(book_id,series_id));
CREATE TABLE edition(id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL REFERENCES book,
    title TEXT, format TEXT, language TEXT, isbn10 TEXT, isbn13 TEXT, asin TEXT, year INTEGER);
"""
TABLES = ("book", "credit", "book_series", "edition")


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None  # Never forward the catalogue token to another host.


def client():
    token = os.environ.get("HARDCOVER_API_TOKEN", "").strip()
    if token.lower().startswith("bearer "):
        token = token[7:].strip()
    if not token or any(c.isspace() for c in token):
        raise ValueError("Set HARDCOVER_API_TOKEN with read:catalog access")
    opener = build_opener(_NoRedirect())
    next_call = 0.0

    def send(query, variables):
        nonlocal next_call
        payload = json.dumps({"query": query, "variables": variables}).encode()
        request = Request(ENDPOINT, data=payload, headers={
            "Content-Type": "application/json",
            "User-Agent": "Colosseum-Biblio/1.0 (catalogue import)",
            "Authorization": "Bearer " + token,
        })
        time.sleep(max(0, next_call - time.monotonic()))
        next_call = time.monotonic() + 1.05
        try:
            with opener.open(request, timeout=35) as response:
                result = json.load(response)
        except HTTPError as error:
            raise ValueError(f"Hardcover HTTP {error.code}. Import stopped.") from None
        except (URLError, TimeoutError, json.JSONDecodeError):
            raise ValueError("Hardcover request failed or returned invalid JSON") from None
        if not isinstance(result, dict) or result.get("errors") or not isinstance(result.get("data"), dict):
            raise ValueError("Hardcover rejected the query or returned partial data")
        return result["data"]

    return send


def required(value):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Missing Hardcover title, name or slug")
    return value.strip()


def identifier(value):
    if type(value) is not int or value <= 0:
        raise ValueError("Invalid Hardcover identifier")
    return value


def insert_book(db, book):
    key = identifier(book["id"])
    cover = (book.get("image") or {}).get("url")
    db.execute("INSERT INTO book VALUES(?,?,?,?,?,?,?,?)", (
        key, required(book["title"]), required(book["slug"]), book.get("release_year"),
        cover if cover and cover.startswith("https://") else None,
        book.get("users_count"), book.get("rating"), book.get("ratings_count")))
    for ordinal, entry in enumerate(book["contributions"]):
        person = entry["author"]
        role = (entry.get("contributor_role") or {}).get("slug") or entry.get("contribution")
        db.execute("INSERT INTO credit VALUES(?,?,?,?,?)", (
            key, ordinal, identifier(person["id"]), required(person["name"]), role))
    for membership in book["book_series"]:
        series = membership["series"]
        position = membership["position"]
        if position is not None and not math.isfinite(float(position)):
            raise ValueError("Invalid series position")
        db.execute("INSERT INTO book_series VALUES(?,?,?,?,?)", (
            key, identifier(series["id"]), required(series["name"]), position, membership["featured"]))


def insert_editions(db, send, ids):
    after = 0
    while True:
        rows = send(EDITIONS, {"ids": ids, "after": after, "limit": 250})["editions"]
        if not isinstance(rows, list):
            raise ValueError("Missing Hardcover edition page")
        for edition in rows:
            key = identifier(edition["id"])
            owner = identifier(edition["book_id"])
            if key <= after or owner not in ids:
                raise ValueError("Invalid edition order or book ownership")
            after = key
            db.execute("INSERT INTO edition VALUES(?,?,?,?,?,?,?,?,?)", (
                key, owner, edition.get("title"), (edition.get("reading_format") or {}).get("format"),
                (edition.get("language") or {}).get("code2"), edition.get("isbn_10"),
                edition.get("isbn_13"), edition.get("asin"), edition.get("release_year")))
        if len(rows) < 250:
            break


def populate(db, send, limit, slugs):
    where = {"canonical_id": {"_is_null": True}, "title": {"_is_null": False},
             "slug": {"_is_null": False}}
    if slugs:
        where["slug"] = {"_in": slugs}
    seen = set()
    while len(seen) < limit:
        size = min(50, limit - len(seen))
        rows = send(BOOKS, {"where": where, "limit": size, "offset": len(seen)})["books"]
        if not isinstance(rows, list) or len(rows) != size:
            raise ValueError("Incomplete Hardcover book selection")
        for book in rows:
            insert_book(db, book)
            seen.add(book["slug"])
        insert_editions(db, send, [book["id"] for book in rows])
    if slugs and seen != set(slugs):
        raise ValueError("Returned Hardcover slugs differ from request")


def manifest_path(path):
    return path.with_name(path.name + ".manifest.json")


def verified_source(path):
    manifest = json.loads(manifest_path(path).read_text(encoding="utf-8"))
    if manifest["format"] != VERSION or manifest["source"] != ENDPOINT:
        raise ValueError("Unknown Hardcover source")
    if manifest["sha256"] != file_hash(path) or manifest["bytes"] != path.stat().st_size:
        raise ValueError("Hardcover source hash mismatch")
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if tables != set(TABLES) or not manifest["rows"]["book"]:
            raise ValueError("Unexpected or empty Hardcover catalogue")
    return {key: manifest[key] for key in ("sha256", "bytes")}


def build(output, send, *, limit=None, slugs=()):
    slugs = list(dict.fromkeys(required(s) for s in slugs))
    if slugs and limit is not None:
        raise ValueError("Choose either exact slugs or a book count")
    count = len(slugs) or limit
    if not count or count < 1:
        raise ValueError("Choose at least one book")
    output = Path(output)
    report = manifest_path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    if report.exists():
        raise FileExistsError(report)
    output.touch(exist_ok=False)
    try:
        with closing(sqlite3.connect(output)) as db:
            db.execute("PRAGMA foreign_keys=ON")
            db.executescript(SCHEMA)
            with db:
                populate(db, send, count, slugs)
            if db.execute("PRAGMA integrity_check").fetchone() != ("ok",) or db.execute(
                    "PRAGMA foreign_key_check").fetchone():
                raise ValueError("Hardcover integrity check failed")
            rows = {table: db.execute("SELECT count(*) FROM " + table).fetchone()[0] for table in TABLES}
        result = {
            "format": VERSION, "source": ENDPOINT, "rows": rows,
            "selection": {"slugs": slugs} if slugs else {"top_by_hardcover_readers": count},
            "attribution": "Hardcover (hardcover.app) for readership and rating aggregates",
            "sha256": file_hash(output), "bytes": output.stat().st_size,
        }
        with report.open("x", encoding="utf-8") as f:
            json.dump(result, f, indent=2, sort_keys=True)
        return result
    except BaseException:
        output.unlink(missing_ok=True)
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--slug", dest="slugs", action="append", default=[])
    group.add_argument("--limit", type=int)
    args = parser.parse_args()
    try:
        print(json.dumps(build(args.output, client(), limit=args.limit, slugs=args.slugs)))
    except (OSError, ValueError, sqlite3.Error, KeyError, TypeError) as error:
        parser.exit(1, f"Hardcover import failed: {error}\n")
