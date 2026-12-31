"""Inventaire-only catalogue and offline Biblio search tests."""
from contextlib import closing
import io
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'projection'))
import inventaire as inv
import inventaire_search as lookup
import packed


def entity(uri, title, claims=None):
    return dict(uri=uri, labels={'en': title}, claims=claims or {})


def api(route, **params):
    series = inv.SERIES[0]
    if route == 'entities/serie-parts':
        return {'parts': [{'type': 'work', 'uri': 'wd:Q1', 'ordinal': '2'},
                          {'type': 'work', 'uri': 'wd:Q2'}] if params['uri'] == series else []}
    if route == 'entities/images':
        return {'images': {'wd:Q1': {'en': ['/img/entities/' + 'a' * 40]}}}
    if route == 'entities/popularity':
        return {'scores': {'wd:Q1': 10, 'wd:Q2': 5}}
    if route == 'search':
        return {'results': [dict(type='work', uri='wd:Q' + str(i), _popularity=i,
                                 image='/img/entities/' + 'b' * 40) for i in (3, 4, 4, 5)]}
    if route != 'entities/by-uris':
        raise AssertionError(route)
    data = [entity('wd:Q1', 'Moon', {'wdt:P50': ['wd:Q6'], 'wdt:P179': [series]}),
            entity('wd:Q2', 'Moon', {'wdt:P50': ['wd:Q7'], 'wdt:P179': [series]}),
            entity('wd:Q3', 'Other', {'wdt:P50': ['wd:Q6']}),
            entity('wd:Q4', 'Harry Potter', {'wdt:P50': ['wd:Q6']}),
            entity('wd:Q5', 'No Author'), entity('wd:Q6', "Mick O'Neil"),
            entity('wd:Q7', 'Éric Storm'), entity(series, 'Polar Cycle')]
    data[0]['aliases'] = {'en': ['Lunar']}
    data[-1]['labels'] = {'mul': 'Polar Cycle'}
    return {'entities': {item['uri']: item for item in data}}


class Pilot(unittest.TestCase):
    def test_multilingual_name_when_english_is_absent(self):
        self.assertEqual(inv.label({'labels': {'mul': 'Harry Potter'}}), 'Harry Potter')
        self.assertEqual(inv.label({'labels': {'en': 'English', 'mul': 'Default'}}), 'English')
        self.assertEqual(inv.label({'labels': {'de': 'Titel'}}), '')

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.src = self.root / 'inventaire_catalog.db'

    def pack(self):
        return packed.build(self.root, self.root / 'packed', datasets=['inventaire'],
                            inventaire_source=self.src)

    def test_sample_and_search_packed_sql(self):
        report = inv.build(self.src, api, 3)
        self.assertEqual(report['rows'], dict(work=3, membership=2, credit=3))
        self.assertEqual(report['covers'], 2)
        self.assertEqual(self.pack()['sources']['inventaire']['sha256'], report['sha256'])
        with closing(sqlite3.connect(':memory:')) as db:
            db.executescript((self.root / 'packed/packed.sql').read_text(encoding='utf8'))
            self.assertEqual(db.execute('SELECT work_uri,ordinal FROM lib_inventaire_membership '
                                        'ORDER BY work_uri').fetchall(), [('wd:Q1', '2'), ('wd:Q2', None)])
            lookup.index(db)
            for q, uri in [('Hary Potter', 'wd:Q4'), ('Eric Storm moon', 'wd:Q2'),
                           ("Mick O'Neil Lunar", 'wd:Q1'), ('Lun', 'wd:Q1')]:
                with self.subTest(q=q):
                    self.assertEqual(lookup.search(db, q)[0][0], uri)
            self.assertEqual(len(lookup.search(db, 'polar cycle')), 2)
            self.assertEqual(len(lookup.search(db, 'moon')), 2)
            self.assertEqual(lookup.search(db, '!!*""'), [])
            self.assertEqual(lookup.search(db, '" OR * NOT the'), [])

    def test_exact_alias_series_and_title_precede_partial_matches(self):
        with closing(sqlite3.connect(':memory:')) as db:
            db.executescript("""
                CREATE TABLE lib_inventaire_work(uri,title,aliases,popularity,cover_url,published);
                CREATE TABLE lib_inventaire_membership(work_uri,name,ordinal,series_uri);
                CREATE TABLE lib_inventaire_credit(work_uri,name);
                INSERT INTO lib_inventaire_work(uri,title,aliases,popularity,cover_url) VALUES
                    ('a','The Hobbit','[]',1,NULL), ('b','Hobbit Guide','[]',100,NULL),
                    ('c','Nineteen Eighty-Four','["1984"]',1,NULL), ('d','Year 1984','[]',99,NULL),
                    ('e','Harry Potter prequel','[]',99,NULL), ('f','The First Book','[]',1,NULL);
                INSERT INTO lib_inventaire_membership(work_uri,name,ordinal) VALUES
                    ('e','Harry Potter','0.5'), ('f','Harry Potter','1');
            """)
            lookup.index(db)
            for query, expected in [('Hobbit', 'a'), ('Hobit', 'a'), ('1984', 'c'),
                                    ('Harry Potter', 'f'), ('Hary Potter', 'f')]:
                self.assertEqual(lookup.search(db, query)[0][0], expected)

    def test_native_export(self):
        inv.build(self.src, api, 3)
        self.pack()
        path = self.root / 'catalog/biblio-books-v1.sqlite'
        self.assertEqual(lookup.export(self.root / 'packed/packed.sqlite', path), 3)
        with closing(sqlite3.connect(path.as_uri()+'?mode=ro', uri=True)) as db:
            row = db.execute("SELECT uri,memberships FROM books WHERE books MATCH 'lunar'").fetchone()
            self.assertEqual(row[0], 'wd:Q1')
            self.assertEqual(json.loads(row[1])[0]['numberText'], '2')
            self.assertEqual(db.execute("SELECT term FROM terms WHERE term='harry'").fetchone(), ('harry',))
        with self.assertRaises(FileExistsError):
            lookup.export(self.root / 'packed/packed.sqlite', path)

    def test_incomplete_import_leaves_no_catalogue(self):
        with patch.object(inv, 'TERMS', []):
            with self.assertRaisesRegex(ValueError, 'Only 4'):
                inv.build(self.src, api, 5)
        self.assertFalse(self.src.exists())
        self.assertFalse(inv.manifest_path(self.src).exists())

    def test_source_is_explicit_and_immutable(self):
        inv.build(self.src, api, 3)
        with self.assertRaises(FileExistsError):
            inv.build(self.src, api, 3)
        with self.assertRaisesRegex(ValueError, 'explicit matching'):
            packed.build(self.root, self.root / 'packed', datasets=['inventaire'])
        self.src.write_bytes(self.src.read_bytes() + b'changed')
        with self.assertRaisesRegex(ValueError, 'hash mismatch'):
            self.pack()
        self.assertFalse((self.root / 'packed').exists())

    def test_throttling_and_cache_reuse(self):
        error = HTTPError(inv.ENDPOINT, 429, 'slow down', {'Retry-After': '200'}, None)
        with patch.object(inv.time, 'sleep') as pause, patch.object(inv, 'urlopen') as request:
            request.side_effect = [error, io.BytesIO(json.dumps({'results': []}).encode())]
            for _ in range(2):
                self.assertEqual(inv.Client(self.root)('search', search='moon'), {'results': []})
            self.assertEqual(request.call_count, 2)
            pause.assert_any_call(200)

    def test_invalid_remote_response_is_not_cached(self):
        with patch.object(inv, 'urlopen', return_value=io.BytesIO(b'{"errors":["failure"]}')):
            with self.assertRaisesRegex(ValueError, 'Invalid Inventaire'):
                inv.Client(self.root)('search', search='moon')
        self.assertFalse(list(self.root.iterdir()))


if __name__ == '__main__':
    unittest.main()
