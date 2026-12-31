"""Build a frozen Inventaire work catalogue for ColosseumDB.

python inventaire.py --cache ./pilot --output ./inventaire_catalog.db
python packed.py --datasets inventaire --inventaire-source ./inventaire_catalog.db --source-dir . --output-dir ./packed

The API ranks search results, not the entire catalogue. Sample common title
words alongside Biblio's series, then rank distinct works by popularity.
A cache directory represents one resumable sample. Use a new one to refresh.
"""
import argparse
from contextlib import closing
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from prepare import file_hash

ENDPOINT = 'https://inventaire.io/api/'
VERSION = 'colosseum-inventaire-v1'
SERIES = ('wd:Q7766706', 'wd:Q6095696', 'wd:Q8337', 'wd:Q45875', 'wd:Q11679')
TERMS = """the of a and in to for on is with it at by an as us he from all one out
about or who my her his that you was me we if this when how your two no only
what up are our be there they book world new time life last night man war love
day king dark death girl black secret story city house red lost good white dream
dragon light sea way first children people tales adventures little history magic
fire earth shadow land water island long eye heart woman door star prince great
gods winter song dance moon child garden summer space science street lord sword
ring wind blue end dead sun game stone blood queen god river storm road tower sky
tree wild truth mind ghost fear power home family women never name years old big
small things men boy cold down best rise age future ancient modern american
murder mystery case stories notes art year town empire born young school
daughter friend silver gold free hard fall lady dog strange three four five
through between under after before around their days own most everything every
once just where gone here over back which know should can want could do been
will right more next other another place part room past beyond north south east
west mother father tale journey human final assassin remember castle broken
beautiful flower kingdoms kings crow throne ashes sand blade court burning
monster stranger made stars planet universe letters sleep perfect silent doctor
body green happy friends language short roots wisdom""".split()


class Client:
    def __init__(self, cache):
        self.cache = Path(cache)
        self.cache.mkdir(parents=True, exist_ok=True)
        self.next_call = 0

    def __call__(self, route, **params):
        url = ENDPOINT + route + '?' + urlencode(params)
        path = self.cache / (hashlib.sha256(url.encode()).hexdigest() + '.json')
        if path.exists():
            return json.loads(path.read_text(encoding='utf8'))
        for attempt in range(4):
            time.sleep(max(0, self.next_call - time.monotonic()))
            self.next_call = time.monotonic() + 5.0
            request = Request(url, headers={'User-Agent': 'Colosseum-Biblio/1.0 (https://getcolosseum.world/)'})
            try:
                with urlopen(request, timeout=60) as response:
                    data = json.load(response)
                if not isinstance(data, dict) or data.get('error') or data.get('errors'):
                    raise ValueError('Invalid Inventaire response')
                tmp = path.with_suffix('.tmp')
                tmp.write_text(json.dumps(data), encoding='utf8')
                tmp.replace(path)
                return data
            except HTTPError as exc:
                if exc.code == 429 and attempt == 0:
                    wait = exc.headers.get('Retry-After', '')
                    if wait and not wait.isdigit():
                        raise
                    delay = max(180, int(wait or 0))
                    print(f'Inventaire rate limit. Cooling down for {delay}s.', flush=True)
                    time.sleep(delay)
                    continue
                if exc.code < 500 or attempt == 3:
                    raise
            except (URLError, TimeoutError):
                if attempt == 3:
                    raise
            time.sleep(3 * 2**attempt)


def batches(values):
    for i in range(0, len(values), 100):
        yield values[i:i+100]


def collect(client, count):
    # Retain ordinal-free companion works without inventing a reading order.
    parts = {}
    for series in SERIES:
        for item in client('entities/serie-parts', uri=series)['parts']:
            if item.get('type') == 'work':
                parts.setdefault(item['uri'], {})[series] = item.get('ordinal')
    candidates = {}
    milestone = 1000
    for batch in batches(list(parts)):
        uris = '|'.join(batch)
        images = client('entities/images', uris=uris)['images']
        scores = client('entities/popularity', uris=uris)['scores']
        for uri in batch:
            image = (images.get(uri, {}).get('en') or [None])[0]
            candidates[uri] = (scores.get(uri, 0), image)

    for term in ['project hail mary', 'slow horses', 'dune', 'hobbit', '1984'] + TERMS:
        if len(candidates) >= count:
            break
        page = client('search', types='work', lang='en', limit=100, search=term, offset=0)
        for row in page['results']:
            uri = row['uri']
            score = row.get('_popularity', 0)
            image = row.get('image') or ''
            if (row['type'] == 'work' and uri not in candidates and score > 0
                    and re.fullmatch('/img/entities/[0-9a-f]{40}', image)):
                candidates.setdefault(uri, (score, image))
        if len(candidates) >= milestone:
            print('Candidates:', len(candidates), flush=True)
            milestone += 1000
    return candidates, parts


def details(client, uris):
    data = client('entities/by-uris', uris='|'.join(uris), attributes='labels|claims|aliases',
                  lang='en', relatives='wdt:P50|wdt:P179')
    return data['entities']

SCHEMA = """
CREATE TABLE work(uri TEXT PRIMARY KEY, title TEXT NOT NULL, published TEXT,
    popularity INTEGER NOT NULL CHECK(popularity>=0), cover_url TEXT, aliases TEXT NOT NULL);
CREATE TABLE credit(work_uri TEXT NOT NULL REFERENCES work, author_uri TEXT NOT NULL,
    name TEXT NOT NULL, PRIMARY KEY(work_uri, author_uri));
CREATE TABLE membership(work_uri TEXT NOT NULL REFERENCES work, series_uri TEXT NOT NULL,
    name TEXT NOT NULL, ordinal TEXT, PRIMARY KEY(work_uri, series_uri));
CREATE INDEX popularity ON work(popularity DESC, uri);
CREATE INDEX series ON membership(series_uri);
"""
TABLES = ('work', 'credit', 'membership')


def label(entity):
    # Inventaire can return just the shared multilingual label even for lang=en.
    labels = entity.get('labels', {})
    return (labels.get('en') or labels.get('mul') or '').strip()


def populate(db, client, limit):
    candidates, parts = collect(client, (limit * 135 + 99) // 100)
    keys = sorted(candidates, key=lambda k: (k not in parts, -candidates[k][0], k))
    count = 0
    for batch in batches(keys):
        entities = details(client, batch)
        for uri in batch:
            work = entities.get(uri, {})
            claims = work.get('claims', {})
            authors = {key: label(entities.get(key, {})) for key in claims.get('wdt:P50', [])}
            if not label(work) or not any(authors.values()):
                continue
            if work['uri'] != uri:
                raise ValueError('Inconsistent Inventaire identity')
            score, image = candidates[uri]
            cover = None
            if image and re.fullmatch('/img/entities/[0-9a-f]{40}', image):
                cover = 'https://inventaire.io' + image
            dates = claims.get('wdt:P577') or [None]
            aliases = work.get('aliases', {}).get('en', [])
            db.execute('INSERT INTO work VALUES(?,?,?,?,?,?)',
                       (uri, label(work), dates[0], score, cover, json.dumps(aliases, ensure_ascii=False)))
            db.executemany('INSERT INTO credit VALUES(?,?,?)',
                           [(uri, key, name) for key, name in authors.items() if name])
            # P179 alone carries no reliable reading position.
            known = parts.get(uri, {})
            for series in sorted(set(claims.get('wdt:P179', [])) | set(known)):
                name = label(entities.get(series, {}))
                if name:
                    db.execute('INSERT INTO membership VALUES(?,?,?,?)',
                               (uri, series, name, known.get(series)))
            count += 1
            if count == limit:
                return len(candidates)
    raise ValueError(f'Only {count} usable Inventaire works for requested {limit}')


def manifest_path(path):
    return path.with_name(path.name + '.manifest.json')


def verified_source(path):
    info = json.loads(manifest_path(path).read_text(encoding='utf8'))
    if info['format'] != VERSION or info['source'] != ENDPOINT:
        raise ValueError('Unexpected Inventaire source')
    if info['bytes'] != path.stat().st_size or info['sha256'] != file_hash(path):
        raise ValueError('Inventaire source hash mismatch')
    with closing(sqlite3.connect(path.resolve().as_uri() + '?mode=ro', uri=True)) as db:
        tables = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        if tables != set(TABLES) or counts(db) != info['rows'] or not info['rows']['work']:
            raise ValueError('Invalid Inventaire catalogue')
    return {k: info[k] for k in ('sha256', 'bytes')}


def counts(db):
    return {name: db.execute('SELECT count(*) FROM ' + name).fetchone()[0] for name in TABLES}


def build(output, client, limit=10000):
    if limit <= 0:
        raise ValueError('A positive work count is required')
    output = Path(output)
    report = manifest_path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    if report.exists():
        raise FileExistsError(report)
    output.touch(exist_ok=False)
    try:
        with closing(sqlite3.connect(output)) as db:
            db.execute('PRAGMA foreign_keys=ON')
            db.executescript(SCHEMA)
            with db:
                candidates = populate(db, client, limit)
            if (db.execute('PRAGMA integrity_check').fetchone() != ('ok',) or
                    db.execute('PRAGMA foreign_key_check').fetchone()):
                raise ValueError('Inventaire catalogue integrity failure')
            result = dict(format=VERSION, source=ENDPOINT, rows=counts(db), candidates=candidates,
                          covers=db.execute('SELECT COUNT(cover_url) FROM work').fetchone()[0],
                          selection='Biblio series and popular matches from English title queries')
        result.update(bytes=output.stat().st_size, sha256=file_hash(output))
        with report.open('x', encoding='utf8') as stream:
            json.dump(result, stream, indent=2, sort_keys=True)
        return result
    except BaseException:
        output.unlink(missing_ok=True)
        raise

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--limit', type=int, default=10000)
    args = parser.parse_args()
    print(json.dumps(build(args.output, Client(args.cache), args.limit)))
