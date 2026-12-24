import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

// AudioBookBay buries "A Game of Thrones" under the author's other books when the
// query carries the author; the catalogue retries with the title alone.
const api = vm.createContext({});
vm.runInContext(fs.readFileSync(new URL('../qml/AudiobookReleases.js', import.meta.url), 'utf8')
    .replace(/^\.pragma library$/m, ''), api);
const author = 'George R. R. Martin';
const pages = {
    'a game of thrones george r. r. martin': [{ title: 'Juego de Tronos', author, slug: 'juego' }],
    'a game of thrones': [{ title: 'A Game of Thrones', author, slug: 'got' }]
};
const queries = [];
api.search = (term, page, cb) => { queries.push(term); cb({ rows: pages[term] || [] }); return { cancel() {} }; };
api.fetchDetail = (slug, cb) => {
    cb(slug === 'got' ? { title: 'A Game of Thrones - George R. R. Martin', author, narrator: ['Roy Dotrice'],
        language: 'English', format: 'MP3', abridgement: 'unabridged', infoHash: 'b'.repeat(40) } : null,
       slug === 'got' ? '' : 'no-match');
    return { cancel() {} };
};
let result;
api.bookCatalogue('A Game of Thrones', author, null, (items, failed, complete) => { result = { items, failed, complete }; });
assert.deepEqual(queries, ['a game of thrones george r. r. martin', 'a game of thrones']);
assert.equal(result.complete, true);
assert.equal(result.items.length, 1, 'the title-only search finds the book');

queries.length = 0;
pages['a game of thrones george r. r. martin'] = [{ title: 'A Game of Thrones', author, slug: 'got' }];
api.bookCatalogue('A Game of Thrones', author, null, () => {});
assert.deepEqual(queries, ['a game of thrones george r. r. martin'], 'no retry once the first search matches');
console.log('audiobook_releases_title_retry_test PASS');

// Every release costs a page: the ones that look right are read first.
const read = [];
api.search = (_, page, cb) => { cb({ rows: ['Dune Messiah', 'Dune (Part 1)', 'Dune'].map((title, i) => ({ title, author, slug: 'r' + i })) }); return { cancel() {} }; };
api.fetchDetail = (slug, cb) => { read.push(slug); cb(null, 'http-502'); return { cancel() {} }; };
api.bookCatalogue('Dune', author, row => row.title === 'Dune', () => {});
assert.deepEqual(read, ['r2', 'r0', 'r1']);
