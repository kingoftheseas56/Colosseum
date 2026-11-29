// Executes actual QML route functions: no application/network or database needed.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';
import test from 'node:test';
const main = fs.readFileSync('qml/Main.qml', 'utf8');
const arc = fs.readFileSync('qml/OnePieceArcPage.qml', 'utf8');
function extract(source, name) {
    const match = source.match(new RegExp('^    function ' + name + '\\([^]*?^    }', 'm'));
    assert.ok(match, `production function ${name} exists`);
    return match[0];
}
function context() {
    const ctx = vm.createContext({seriesLayer: {active: false, malId: ''},
        VideoPresentation: {forEntry: () => ({})}, calls: []});
    ctx.win = ctx;
    for (const name of ['clearSeriesEditionProfile', 'applySeriesEditionProfile',
                        'restoreSeriesEditionProfile', 'detailContinue', 'resumeContinue',
                        'openComicSession', 'openSeriesAt', 'routeUniverseSeries',
                        'openCollectionEntry', 'reopenPinnedUniverseComic'])
        vm.runInContext(extract(main, name), ctx);
    if (main.includes('function canonicalMalId('))
        vm.runInContext(extract(main, 'canonicalMalId'), ctx);
    ctx.openSeries = (...args) => ctx.calls.push(args);
    ctx.openWeebCentralSeries = (...args) => ctx.calls.push(['weebcentral', ...args]);
    ctx.Sessions = {openOrSwitch: request => {ctx.session = request;}};
    return ctx;
}
for (const kind of ['manga', 'tankoban']) {
    test(`Continue ${kind} detail preserves explicit MAL13 without a MAL database`, () => {
        const ctx = context();
        ctx.detailContinue({kind, id: 'mal:13', title: 'One Piece'});
        assert.equal(ctx.calls[0][1], '13');
    });
    test(`Continue ${kind} resume restores explicit MAL13 from the session identity`, () => {
        const ctx = context();
        ctx.resumeContinue({kind, id: 'mal:13', title: 'One Piece', resume: {chapterId: 'volume:1'}});
        assert.equal(ctx.session.target.seriesId, 'mal:13');
        assert.equal(ctx.session.target.chapterId, 'volume:1');
        // Both actual comic-session activation branches restore this profile.
        assert.match(main, /restoreSeriesEditionProfile\(t\.seriesId\)/);
        ctx.restoreSeriesEditionProfile(ctx.session.target.seriesId);
        assert.equal(ctx.seriesLayer.malId, '13');
    });
}
test('canonical MAL identity accepts positive int32 bounds and rejects every other shape', () => {
    const ctx = context();
    for (const [id, expected] of [['mal:1', '1'], ['mal:2147483647', '2147483647'],
        ['mal:0', ''], ['mal:-1', ''], ['mal:01', ''], ['mal:1.5', ''],
        ['mal:2147483648', ''], ['mal:99999999999999999999', ''], ['mal:13:color', ''],
        ['mal:13:volume:1', ''], ['anilist:30013', ''], ['13', ''], ['One Piece', ''],
        [' mal:13', ''], ['mal:13\n', ''], ['', '']]) {
        ctx.calls = [];
        ctx.detailContinue({kind: 'manga', id, title: 'Same title'});
        assert.equal(ctx.calls[0][1] || '', expected, id);
    }
});
test('resume edition profiles keep color and unknown namespaces unchanged', () => {
    const ctx = context();
    ctx.restoreSeriesEditionProfile('mal:13:color');
    assert.equal(ctx.seriesLayer.malId, '13');
    assert.equal(ctx.seriesLayer.seriesIdOverride, 'mal:13:color');
    assert.equal(ctx.seriesLayer.sourceSearchTitle, 'One Piece Colored');
    ctx.restoreSeriesEditionProfile('anilist:30013');
    assert.equal(ctx.seriesLayer.malId, '');
    assert.equal(ctx.seriesLayer.seriesIdOverride, '');
});
function collectionContext(reused = false) {
    const ctx = context();
    // Execute the actual destination as well as the Collection router. Merely
    // checking a mocked openSeries call misses the profile reset on entry.
    ctx.Loader = { Error: 3 };
    for (const name of ['openSeries', 'prepareDockPickDetail', 'attachDockPickDetail'])
        vm.runInContext(extract(main, name), ctx);
    ctx.seriesLayer.malId = '42';
    ctx.seriesLayer.active = reused;
    if (reused) ctx.seriesLayer.item = {malId: '42'};
    return ctx;
}
test('saved manga cold detail keeps canonical identity for restored catalogue facts', () => {
    const ctx = collectionContext();
    ctx.openCollectionEntry({world: 'tankoban', type: 'manga', id: 'mal:13', title: 'One Piece'});
    assert.equal(ctx.seriesLayer.malId, '13');
    assert.equal(ctx.seriesLayer.title, 'One Piece');
    assert.equal(ctx.seriesLayer.active, true);
    assert.equal(ctx.seriesLayer.seriesIdOverride, '');
});
test('saved manga reused detail replaces both loader and item identities', () => {
    const ctx = collectionContext(true);
    ctx.openCollectionEntry({world: 'tankoban', type: 'manga', id: 'mal:13', title: 'One Piece'});
    assert.equal(ctx.seriesLayer.malId, '13');
    assert.equal(ctx.seriesLayer.item.malId, '13');
    assert.equal(ctx.seriesLayer.item.seriesTitle, 'One Piece');
    assert.equal(ctx.seriesLayer.item.openEntryKind, 'manga');
});

test('Tankoban search forwards a selected manga result and its MAL ID', () => {
    const ctx = context();
    ctx.worldSearchLayer = {searchMode: 'Tankoban'};
    ctx.closeWorldSearch = () => {};
    vm.runInContext(extract(main, 'routeWorldSearchItem'), ctx);
    ctx.routeWorldSearchItem({title: 'Naruto', malId: 11});
    ctx.routeWorldSearchItem({title: 'Naruto', malId: 6444});
    assert.deepEqual(ctx.calls, [['Naruto', 11], ['Naruto', 6444]]);
});

test('reopening the same displayed manga title resolves its newly selected MAL ID', () => {
    const ctx = collectionContext(true);
    const page = ctx.seriesLayer.item;
    page.seriesTitle = 'Naruto';
    const resolved = [];
    page.resolve = () => resolved.push(page.malId);
    ctx.openSeries('Naruto', 6444);
    ctx.openSeries('Naruto', 11);
    assert.deepEqual(resolved, ['6444', '11']);
});
test('saved manga does not reinterpret unknown, suffixed or out-of-range identities', () => {
    for (const id of ['anilist:30013', 'mal:13:color', 'mal:13:volume:1', 'mal:2147483648', 'mal:13\n', 'One Piece', '']) {
        const ctx = collectionContext(true);
        ctx.openCollectionEntry({world: 'tankoban', type: 'manga', id, title: 'One Piece'});
        assert.equal(ctx.seriesLayer.malId, '', id);
        assert.equal(ctx.seriesLayer.item.malId, '', id);
        assert.equal(ctx.seriesLayer.seriesIdOverride, '', id);
    }
});
function arcContext(color) {
    const ctx = context();
    const ordinary = {id: '30013', provider: 'anilist', title: 'One Piece'};
    const colored = {id: 'color-provider-id', provider: 'weebcentral', title: 'One Piece Colored'};
    ctx.root = {arc: {id: 'romance'}, entry: () => ordinary,
        colorMangaEntry: () => colored, seriesRequested: entry => ctx.routeUniverseSeries(entry)};
    vm.runInContext(extract(arc, 'openCatalogueVolume'), ctx);
    ctx.openCatalogueVolume('1', color);
    return {ctx, ordinary, colored};
}
test('ordinary One Piece arc volume routes known MAL13, never AniList30013', () => {
    const {ctx, ordinary} = arcContext(false);
    assert.equal(ctx.calls[0][1], '13');
    assert.equal(ctx.calls[0][2].seriesId, 'mal:13');
    assert.equal(ctx.calls[0][3], '1');
    assert.equal(ordinary.provider, 'anilist', 'original payload is not mutated');
    assert.equal(ordinary.id, '30013');
});
test('colored arc volume keeps its direct WeebCentral path', () => {
    const {ctx} = arcContext(true);
    assert.deepEqual(ctx.calls[0], ['weebcentral', 'One Piece Colored', '1']);
});
test('unrelated universe entries remain title-only, without namespace conversion', () => {
    const ctx = context();
    ctx.routeUniverseSeries({provider: 'anilist', id: '30013', title: 'Unrelated', requestedVolumeNumber: '2'});
    assert.equal(ctx.calls[0][1], '');
    assert.equal(ctx.calls[0][3], '2');
});
