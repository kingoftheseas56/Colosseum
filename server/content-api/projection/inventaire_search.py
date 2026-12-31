"""Search the pilot locally. Example: python inventaire_search.py packed.sqlite "Hary Potter".

Use --export <profile>/catalog/biblio-books-v1.sqlite for the native Home and
Search index. The packed publication stays read-only in both modes.
"""
import argparse
from contextlib import closing
import difflib
import json
from pathlib import Path
import re
import sqlite3


def index(db, *, persistent=False):
    # Materialize each JSON-backed view once. Joining grouped credits directly
    # to json_each can otherwise decode every book again for each author.
    schema = 'main' if persistent else 'temp'
    db.execute(f"""CREATE VIRTUAL TABLE {schema}.books USING fts5(
        uri UNINDEXED, title, authors, series, aliases, popularity UNINDEXED,
        cover_url UNINDEXED, first_volume UNINDEXED, year UNINDEXED, memberships UNINDEXED,
        tokenize='unicode61 remove_diacritics 2')""")
    db.execute(f"""
        INSERT INTO {schema}.books
        WITH works AS MATERIALIZED (SELECT * FROM lib_inventaire_work),
             authors AS (SELECT work_uri, group_concat(name, ', ') AS names
                         FROM lib_inventaire_credit GROUP BY work_uri),
             series AS (SELECT work_uri, group_concat(name, ' ') AS names,
                               max(ordinal='1') AS first_volume,
                               json_group_array(json_object('id',series_uri,'name',name,'numberText',ordinal))
                                   FILTER (WHERE ordinal IS NOT NULL) AS memberships
                        FROM lib_inventaire_membership GROUP BY work_uri)
        SELECT w.uri, w.title, a.names, s.names, w.aliases, w.popularity, w.cover_url,
               coalesce(s.first_volume, 0), substr(w.published,1,4), coalesce(s.memberships,'[]')
        FROM works w
        LEFT JOIN authors a ON a.work_uri=w.uri
        LEFT JOIN series s ON s.work_uri=w.uri
        ORDER BY w.popularity DESC, w.uri""")
    db.execute(f"CREATE VIRTUAL TABLE {schema}.terms USING fts5vocab(books, 'row')")


def export(catalogue, output):
    output.parent.mkdir(parents=True, exist_ok=True)
    output.touch(exist_ok=False)
    try:
        with closing(sqlite3.connect(output.resolve().as_uri(), uri=True)) as db, db:
            db.execute("ATTACH DATABASE ? AS packed", (catalogue.resolve().as_uri()+'?mode=ro',))
            index(db, persistent=True)
            total = db.execute('SELECT count(*) FROM books').fetchone()[0]
            if not total or total != db.execute('SELECT count(*) FROM packed.lib_inventaire_work').fetchone()[0]:
                raise ValueError('Incomplete Biblio index')
            db.execute("INSERT INTO books(books) VALUES('integrity-check')")
            db.execute('PRAGMA user_version=1')
            return total
    except BaseException:
        output.unlink(missing_ok=True)
        raise


def search(db, query, limit=10):
    terms = re.findall(r'[^\W_]+', query.lower())[:12]
    if not terms:
        return []

    def matches(expression, variants):
        names = set(variants)
        names.update('the ' + name for name in variants)
        return db.execute("""
            WITH names AS MATERIALIZED (SELECT value FROM json_each(?))
            SELECT uri, title, authors, series, popularity, cover_url
            FROM temp.books WHERE books MATCH ?
            ORDER BY CASE
                       WHEN lower(title) IN names THEN 0
                       WHEN EXISTS (SELECT 1 FROM json_each(books.aliases)
                                    WHERE lower(value) IN names) THEN 1
                       WHEN lower(series) IN names THEN 3 - first_volume
                       WHEN lower(authors) IN names THEN 4
                       ELSE 5 END,
                     CASE WHEN lower(authors) IN names THEN popularity END DESC,
                     bm25(books, 0, 8, 5, 3, 2), popularity DESC, uri
            LIMIT ?""", (json.dumps(sorted(names)), expression, limit)).fetchall()

    # Quote every token. Never treat user input as FTS operators.
    tokens = [f'"{word}"' for word in terms]
    results = matches(' '.join(tokens) + '*', [query.strip().lower()])
    if results:
        return results
    # Permit a single misspelt word alongside exact context, e.g. "Hary Potter".
    for i, word in enumerate(terms):
        if not 4 <= len(word) <= 40:
            continue
        nearby = [row[0] for row in db.execute(
            'SELECT term FROM temp.terms WHERE length(term) BETWEEN ? AND ? AND substr(term,1,1)=?',
            (len(word)-1, len(word)+1, word[0]))]
        options = difflib.get_close_matches(word, nearby, n=6, cutoff=0.78)
        if options:
            group = '(' + ' OR '.join(f'"{opt}"' for opt in options) + ')'
            variants = [' '.join(terms[:i] + [opt] + terms[i+1:]) for opt in options]
            results = matches(' AND '.join(tokens[:i] + [group] + tokens[i+1:]), variants)
            if results:
                return results
    return []


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('catalogue', type=Path)
    parser.add_argument('queries', nargs='*')
    parser.add_argument('--export', type=Path)
    args = parser.parse_args()
    if args.export:
        print('Indexed works:', export(args.catalogue, args.export))
    if not args.queries:
        if not args.export:
            parser.error('provide a query or --export')
        raise SystemExit(0)
    with closing(sqlite3.connect(args.catalogue.resolve().as_uri()+'?mode=ro', uri=True)) as conn:
        index(conn)
        conn.row_factory = sqlite3.Row
        for query in args.queries:
            print(json.dumps([dict(row) for row in search(conn, query)]))
