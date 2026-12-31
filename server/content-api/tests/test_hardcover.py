"""Contract tests for Hardcover catalogue ingestion and the ColosseumDB packer."""
from contextlib import closing
from copy import deepcopy
import io
import json
import os
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "projection"))
import hardcover as hc
import packed


def book(key, name="The Same Title"):
    return {
        "id": key, "title": name, "slug": f"example-{key}", "release_year": 2020,
        "rating": 4.25, "ratings_count": 20, "users_count": 201,
        "image": {"url": "https://example.org/image.png"},
        "contributions": [{"author": {"id": key, "name": "O'Neil " + str(key)},
                           "contribution": None, "contributor_role": {"slug": "author"}}],
        "book_series": [{"series": {"id": 8, "name": "A Series"}, "position": 2.5, "featured": True},
                        {"series": {"id": 9, "name": "Collection"}, "position": None, "featured": False}],
        "user_books": ["must not escape"], "description": "sensitive non-catalogue field",
    }


def edition(key, owner):
    return {"id": key, "book_id": owner, "title": "An edition",
            "isbn_10": "012345678X", "reading_format": {"format": "E-Book"},
            "language": {"code2": "en"}, "asin": None}


class HardcoverTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.db = self.root / "hardcover_catalog.db"

    @staticmethod
    def page(query, args):
        if query == hc.BOOKS:
            return {"books": [book(i + 1) for i in range(args["offset"], args["offset"] + args["limit"])]}
        return {"editions": [edition(k, k) for k in args["ids"]]}

    def pack(self):
        return packed.build(self.root, self.root / "packed", datasets=["hardcover"], hardcover_source=self.db)

    def test_source_and_packed_sql_roundtrip(self):
        result = hc.build(self.db, self.page, slugs=["example-1", "example-2"])
        self.assertEqual(result["rows"], {"book": 2, "credit": 2, "edition": 2, "book_series": 4})
        self.assertNotIn(b"must not escape", self.db.read_bytes())
        self.assertNotIn(b"sensitive non-catalogue field", self.db.read_bytes())
        meta = self.pack()
        self.assertEqual(meta["sources"]["hardcover"]["sha256"], result["sha256"])
        self.assertEqual(meta["integrityCheck"], "ok")
        with closing(sqlite3.connect(":memory:")) as out, closing(sqlite3.connect(self.db)) as original:
            out.executescript((self.root / "packed/packed.sql").read_text(encoding="utf8"))
            for table in hc.TABLES:
                self.assertEqual(out.execute("SELECT * FROM lib_hardcover_" + table).fetchall(),
                                 original.execute("SELECT * FROM " + table + " ORDER BY rowid").fetchall())
            self.assertEqual(out.execute("SELECT b.id,c.name,s.position,e.isbn10 FROM lib_hardcover_book b "
                             "JOIN lib_hardcover_credit c ON c.book_id=b.id "
                             "JOIN lib_hardcover_book_series s ON s.book_id=b.id "
                             "JOIN lib_hardcover_edition e ON e.book_id=b.id "
                             "WHERE s.featured=1 ORDER BY b.id").fetchall(),
                             [(1, "O'Neil 1", 2.5, "012345678X"), (2, "O'Neil 2", 2.5, "012345678X")])

    def test_both_pagers(self):
        calls = []
        def send(query, args):
            calls.append((query, deepcopy(args)))
            if query == hc.EDITIONS and args["ids"][0] == 1:
                first = args["after"] + 1
                return {"editions": [edition(k + 1000, 1) for k in range(1, 251)]
                        if first == 1 else [edition(1251, 1)]}
            return self.page(query, args)
        result = hc.build(self.db, send, limit=51)
        self.assertEqual(result["rows"]["edition"], 252)
        self.assertEqual([a["offset"] for q, a in calls if q == hc.BOOKS], [0, 50])
        self.assertEqual([a["after"] for q, a in calls if q == hc.EDITIONS], [0, 1250, 0])

    def test_bad_pages_never_publish(self):
        for bad in ({"books": []}, {"books": [book(1), book(1)]},
                    {"editions": [edition(9, 999)]}, {"editions": [edition(2, 1), edition(1, 1)]}):
            def send(query, args):
                if (query == hc.BOOKS) == ("books" in bad):
                    return bad
                return self.page(query, args)
            with self.assertRaises((ValueError, sqlite3.IntegrityError)):
                hc.build(self.db, send, limit=2)
            self.assertFalse(self.db.exists())
            self.assertFalse(hc.manifest_path(self.db).exists())

    def test_exact_selection_refuses_wrong_result(self):
        with self.assertRaisesRegex(ValueError, "slugs"):
            hc.build(self.db, self.page, slugs=["missing"])
        self.assertFalse(self.db.exists())

    def test_frozen_source(self):
        hc.build(self.db, self.page, limit=1)
        before = self.db.read_bytes()
        with self.assertRaises(FileExistsError):
            hc.build(self.db, self.page, limit=2)
        self.assertEqual(self.db.read_bytes(), before)
        self.db.write_bytes(before + b"changed")
        with self.assertRaisesRegex(ValueError, "hash mismatch"):
            self.pack()
        self.assertFalse((self.root / "packed").exists())

    def test_key_and_graphql_errors_are_private(self):
        with patch.dict(os.environ, {"HARDCOVER_API_TOKEN": ""}):
            with self.assertRaisesRegex(ValueError, "read:catalog"):
                hc.client()
        with patch.dict(os.environ, {"HARDCOVER_API_TOKEN": "Bearer private-test-token"}), \
                patch.object(hc, "build_opener") as opener:
            opener.return_value.open.return_value = io.BytesIO(json.dumps(
                {"errors": [{"message": "private-test-token"}], "data": {"books": [book(1)]}}).encode())
            with self.assertRaisesRegex(ValueError, "partial data") as raised:
                hc.build(self.db, hc.client(), limit=1)
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.get_header("Authorization"), "Bearer private-test-token")
            self.assertNotIn("private-test-token", str(raised.exception))
            self.assertFalse(self.db.exists())


if __name__ == "__main__":
    unittest.main()
