import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const books = [
    {id: 10, title: 'The Gift', author: 'First Author', year: '1999', cover: 'first.jpg'},
    {id: 20, title: 'The Gift', author: 'Second Author', year: '2022', cover: 'second.jpg'},
    {id: 30, title: 'The Gift Shop', author: 'Third Author'}
];
const BiblioApi = vm.createContext({});
vm.runInContext(fs.readFileSync('qml/BiblioApi.js', 'utf8').replace(/^\.pragma library/m, ''), BiblioApi);
BiblioApi.search = (query, done) => { done(books, ''); };
const main = fs.readFileSync('qml/Main.qml', 'utf8');

test('background lookups never select the first of two exact titles', () => {
    let book;
    BiblioApi.lookupBook('The Gift', result => { book = result; });
    assert.equal(book, null);
    BiblioApi.lookupBook('The Gift', result => { book = result; }, 'Second Author');
    assert.equal(book.id, 20);
    BiblioApi.lookupBook('Gift', result => { book = result; });
    assert.equal(book, null);
});

test('exact Apple hydration preserves an existing ID and fills missing metadata', () => {
    const pin = {id: 'apple:20', title: 'The Gift', author: '', cover: ''};
    assert.equal(BiblioApi.appleBookId(pin), '20');
    const merged = BiblioApi.bookForRoute(pin, books[1]);
    assert.equal(merged.id, 'apple:20');
    assert.equal(merged.author, 'Second Author');
    assert.equal(merged.cover, 'second.jpg');
    assert.equal(BiblioApi.appleBookId({id: '20', isAudiobook: true}), '');
    assert.equal(BiblioApi.bookForRoute({title: 'The Gift'}, {id: 'saved-book'}).id, 'saved-book');
});

function routes() {
    const ctx = vm.createContext({
        BiblioApi, qsTr: t => t, _catalogueRouteGeneration: 0, bookRouteGeneration: 0,
        biblioMatchPicker: {open() {}}, bookLayer: {active: false},
        audiobookFlow: {openWork(...args) { ctx.openedAudio = args; }},
        AudiobookShelfApi: {search(catalog, title, done) {
            done(books.map(({id, ...book}) => ({...book, workId: 'audio-' + id})), '');
        }},
        cancelCatalogueRoute() { ++ctx._catalogueRouteGeneration; },
        prepareDockPickDetail() {}, _captureBookReturn() {}, attachDockPickDetail() {}
    });
    ctx.win = ctx;
    for (const name of ['openBook', 'resolveBiblioTitle', 'openBiblioMatch']) {
        vm.runInContext(main.match(new RegExp('^    function ' + name + '\\([^]*?^    }', 'm'))[0], ctx);
    }
    return ctx;
}

test('a sparse ID opens directly, while a title-only route waits for the selected author', () => {
    const ctx = routes();
    ctx.openBook({id: 20, title: 'The Gift'});
    assert.equal(ctx.bookLayer.book.id, '20');
    ctx.bookLayer.active = false;
    ctx.openBook({title: 'The Gift'});
    assert.equal(ctx.bookLayer.active, false);
    const options = ctx.biblioMatchPicker.matches;
    assert.deepEqual(Array.from(options, row => [row.author, row.cover, row.year]), [
        ['First Author', 'first.jpg', '1999'], ['Second Author', 'second.jpg', '2022']
    ]);
    ctx.openBiblioMatch(options[1], false);
    assert.equal(ctx.bookLayer.book.id, '20');
});

test('the audiobook picker opens the chosen work ID instead of an ebook or the first hit', () => {
    const ctx = routes();
    ctx.resolveBiblioTitle({title: 'The Gift'}, true);
    assert.equal(ctx.openedAudio, undefined);
    const options = ctx.biblioMatchPicker.matches;
    assert.equal(options.length, 2);
    ctx.openBiblioMatch(options[1], true);
    assert.equal(ctx.openedAudio[0], 'audio-20');
    assert.equal(ctx.bookLayer.active, false);
});
