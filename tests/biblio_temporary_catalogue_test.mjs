import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const load = path => fs.readFileSync(new URL(path, import.meta.url), 'utf8');
const api = vm.createContext({});
vm.runInContext(load('../qml/AudiobookReleases.js').replace(/^\.pragma library$/m, ''), api);
const author = 'Colleen Hoover';
const row = (title, slug) => ({ title, author, slug });
const facts = { title: 'Verity - Colleen Hoover', author, narrator: ['Vanessa Johansson', 'Amy Landon'],
    language: 'English', format: 'M4B', abridgement: 'unabridged', infoHash: 'a'.repeat(40) };
const rows = ['Confess', 'Ugly Love', 'Too Late: Definitive Edition', 'Heart Bones', 'Heart Bones', 'Verity'].map(row);
const calls = [];
let receive;
let result;
api.search = (_, page, cb) => {
    cb({ rows: [row('Verity', 'stale')], stale: true });
    cb({ rows });
    return { cancel() {} };
};
api.fetchDetail = (slug, cb) => {
    calls.push(slug);
    receive = cb;
    return { cancel() { calls.push('cancelled'); } };
};
const lookup = () => api.bookCatalogue('Verity', author, null, (items, failed, complete) => {
    result = { items, failed, complete };
});
lookup();
assert.deepEqual(calls, [5]);
receive(facts);
assert.equal(result.items.length, 1);
assert.equal(result.items[0].narrators[1], 'Amy Landon');
assert.equal(result.items[0].abridgement, 'unabridged');
assert.equal(rows[5].infoHash, undefined, 'raw provider cache unchanged');
const edition = result.items[0];
lookup();
receive({...facts, title: 'Confess - Colleen Hoover'});
assert.equal(result.items.length, 1, 'the user picks the edition: differing page facts still list');
lookup();
receive({...facts, author: 'Other Writer'});
assert.equal(result.items.length, 1);
lookup();
receive(null, 'http-502');
assert.equal(result.failed, true);
const old = result;
lookup().cancel();
receive(facts);
assert.equal(result, old);
assert.equal(calls.at(-1), 'cancelled');
rows.push(row('Verity', 'second'), row('Verity', 'duplicate'));
lookup();
receive(facts);
assert.equal(result.complete, false);
receive({...facts, infoHash: 'b'.repeat(40)});
receive(facts);
assert.equal(result.complete, true);
assert.equal(result.items.length, 2);
const page = load('../qml/BiblioBook.qml');
function invoke(name, detail, ...args) {
    const fn = page.match(new RegExp('^    function ' + name + '\\([^)]*\\) \\{[\\s\\S]*?^    \\}', 'm'))[0];
    return vm.runInNewContext('(' + fn + ')', {detail, abCol: {syncStatus() {}}})(...args);
}
let request, opened;
const detail = {
    abRows: [edition], audioResults: [edition], localRecordings: [], pairKey: 'work', audiobookBayEnabled: true, book: {title: 'Verity', author},
    audiobookBridge: {workId: 'silo'}, audiobookBusy: () => false, localPath: 'book.epub',
    audiobooksRef: {downloadRecording(r) {request = r; return true;}, isDownloaded: () => true},
    audiobookRequest: row => invoke('audiobookRequest', detail, row),
    refreshLocal() {}, _invalidateReadIntent() {}, loadAudiobookSources() {},
    readAlongRequested(book, recording) {opened = [book.path, recording];}
};
invoke('activateAudiobookRow', detail, rows[0]);
assert.equal(request, undefined);
invoke('activateAudiobookRow', detail, edition);
assert.equal(request.workId, 'silo');
assert.equal(request.narrators[0], facts.narrator[0]);
assert.equal(request.recordingKey, 'work#src:' + facts.infoHash);
detail.selectedRecording = request.recordingKey;
detail.canReadAndListen = true;
detail.audiobooksRef.isDownloaded = () => false;
invoke('readAndListen', detail);
assert.equal(opened, undefined);
detail.audiobooksRef.isDownloaded = () => true;
invoke('readAndListen', detail);
assert.deepEqual(opened, ['book.epub', request.recordingKey]);
console.log('PASS: Verity, conflicting metadata, stale/cancelled lookups, retry, editions, recording intake and paired opening');
