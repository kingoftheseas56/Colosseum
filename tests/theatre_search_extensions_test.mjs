// Theatre search also asks installed extensions that offer search, and merges their titles in.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const load = (file, globals) => {
    const context = vm.createContext(globals);
    vm.runInContext(fs.readFileSync(new URL(`../qml/${file}`, import.meta.url), 'utf8')
        .replace(/^\.(pragma|import).*$/gm, ''), context);
    return context;
};
const requests = [];
function XMLHttpRequest() {
    this.open = (_, url) => { this.url = url; };
    this.send = () => requests.push(this);
    this.abort = () => { this.aborted = true; };
    this.reply = (metas, status = 200) => {
        Object.assign(this, { readyState: 4, status, responseText: JSON.stringify({ metas }) });
        this.onreadystatechange();
    };
}
XMLHttpRequest.DONE = 4;
const AddonClient = load('AddonClient.js', { XMLHttpRequest });
const api = load('WorldSearch.js', { CatalogDelivery: load('CatalogDelivery.js', {}), AddonClient,
    ExplicitPolicy: load('ExplicitContentPolicy.js', {}), XMLHttpRequest, qsTr: text => ({ toString: () => text, arg: () => text }) });

const searchExtra = [{ name: 'search', isRequired: true }];
const extension = (name, catalogs, more = {}) => ({ enabled: true, core: false,
    transportUrl: `https://${name}.invalid/manifest.json`,
    manifest: { name, catalogs, resources: ['catalog', 'meta'], types: ['movie', 'series'], idPrefixes: ['tmdb:'] }, ...more });
const films = extension('films', [{ type: 'movie', id: 'find.movie', extra: searchExtra }, { type: 'movie', id: 'top' }]);
const anime = extension('anime', [{ type: 'anime', id: 'list', extra: searchExtra }]);
const ignored = [
    extension('off', films.manifest.catalogs, { enabled: false }),
    extension('core', films.manifest.catalogs, { core: true }),
    extension('picky', [{ type: 'movie', id: 'x', extra: [...searchExtra, { name: 'genre', isRequired: true }] }]),
    extension('channels', [{ type: 'tv', id: 'x', extra: searchExtra }]),
];
const house = [
    { tt: 'tt1', type: 'movie', title: 'Dune', year: 2021, rating: 8, votes: 900 },
    { tt: 'tt2', type: 'tvSeries', title: 'Naruto', year: 2002 },
    { tt: 'tt3', type: 'movie', title: 'Children of the Dune', year: 1999 },
];
function search(rows, extensions, query = 'dune', showExplicit = false) {
    requests.length = 0;
    const updates = [];
    const imdbCatalog = { available: () => true, search: () => rows, searchState: () => ({ source: 'local', status: 'success' }) };
    const cancel = api.searchFor('Theatre', query, (items, error) => updates.push({ items, error }), null, { imdbCatalog, extensions, showExplicit });
    return { updates, cancel, ids: () => Array.from(updates.at(-1).items, row => row.data.id) };
}

// No searchable extension: the house search is untouched.
let run = search(house, ignored);
assert.equal(requests.length, 0);
assert.equal(run.updates.length, 1);

// House results show immediately; new titles join by how well they match, duplicates do not.
run = search(house, [films, anime, ...ignored], 'dune & co/2');
assert.deepEqual(requests.map(r => r.url), [
    'https://films.invalid/catalog/movie/find.movie/search=dune%20%26%20co%2F2.json',
    'https://anime.invalid/catalog/anime/list/search=dune%20%26%20co%2F2.json']);
run = search(house, [films, anime]);
assert.deepEqual(run.ids(), ['tt1', 'tt2', 'tt3']);
requests[0].reply([
    { id: 'tt1', type: 'movie', name: 'Dune', year: 2021 },
    { id: 'tmdb:5', type: 'movie', name: 'Dune Drifter', year: '2020', imdbRating: '9.9', popularity: 99999 },
    { id: 'other:7', type: 'movie', name: 'Dune nobody can open' },
]);
assert.deepEqual(run.ids(), ['tt1', 'tmdb:5', 'tt2', 'tt3']);
const added = run.updates.at(-1).items[1];
assert.equal(added.rating, undefined, 'a non-IMDb score is not shown as IMDb');
assert.equal(added.cover, '', 'no Metahub art is invented for a non-IMDb id');
assert.equal(added.data.releaseInfo, '2020');
assert.equal(api.unifiedEntries('Theatre', 'dune', run.updates.at(-1).items, 0)[0].data.id, 'tt1');

// Same show under another id scheme adds nothing, so the list is not repainted.
requests[1].reply([
    { id: 'kitsu:11', type: 'series', name: 'NARUTO', releaseInfo: '2002-2007' },
    { id: 'kitsu:12', imdb_id: 'tt1', type: 'movie', name: 'Dune (dub)', year: 2022 },
]);
assert.equal(run.updates.length, 2);

// A remake with the same name and another year is a different title.
run = search(house, [films]);
requests[0].reply([{ id: 'tmdb:84', type: 'movie', name: 'Dune', year: 1984 }]);
assert.deepEqual(run.ids(), ['tt1', 'tmdb:84', 'tt2', 'tt3']);

// A well-known title further down the house list still comes before an equal match from an extension.
run = search([...house, { tt: 'tt4', type: 'movie', title: 'Dune: Part Two', year: 2024 }], [films]);
requests[0].reply([{ id: 'tmdb:5', type: 'movie', name: 'Dune Drifter', year: 2020 }]);
assert.deepEqual(run.ids(), ['tt1', 'tt2', 'tt3', 'tt4', 'tmdb:5']);

// An empty house waits for extensions, and a failed extension is not a house failure.
run = search([], [films, anime]);
assert.equal(run.updates.length, 0);
requests[0].reply([], 504);
assert.equal(run.updates.length, 0);
requests[1].reply([{ id: 'kitsu:9', type: 'anime', name: 'Dune Anime' }]);
assert.deepEqual(run.ids(), ['kitsu:9']);
assert.equal(run.updates.at(-1).items[0].data.type, 'series');
assert.equal(run.updates.at(-1).error, '');
run = search([], [films]);
requests[0].reply([], 504);
assert.equal(run.updates.length, 1);
assert.equal(run.updates[0].items.length, 0);

// Explicit titles follow the same setting as the rest of Theatre.
for (const show of [false, true]) {
    run = search(house, [films], 'dune', show);
    requests[0].reply([{ id: 'tmdb:18', type: 'movie', name: 'Dune After Dark', genres: ['Hentai'] }]);
    assert.equal(run.ids().includes('tmdb:18'), show);
}

// Cancelling stops the extensions too.
run = search(house, [films]);
run.cancel();
assert.ok(requests[0].aborted);
requests[0].reply([{ id: 'tmdb:1', type: 'movie', name: 'Dune Late' }]);
assert.equal(run.updates.length, 1);

console.log('theatre_search_extensions_test: ok');
