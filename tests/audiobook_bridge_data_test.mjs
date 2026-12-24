import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const load = (file, scope = {}) => {
    if (fs.existsSync(file)) {
        vm.runInNewContext(fs.readFileSync(file, 'utf8').replace(/^\.(pragma|import)\b.*$/gm, ''), scope);
    }
    return scope;
};
const Biblio = load('qml/BiblioApi.js');
const FlowData = load('qml/AudiobookFlowData.js', { Biblio });
const bridge = load('qml/AudiobookBridgeData.js', { Biblio, FlowData });
const ebook = { title: 'The Way of Kings', author: 'Brandon Sanderson' };
const catalogueWork = { id: 'the-way-of-kings', title: ebook.title, authors: [{ name: ebook.author }],
    recordings: [{ id: 'kramer', narrators: [{ name: 'Michael Kramer' }] }] };
const pairKey = Biblio.pairKey(ebook.title, ebook.author);
const record = { recordingKey: pairKey + '#as:kramer', pairKey, workId: catalogueWork.id };
const catalog = {
    search: () => [{ id: 'different', title: ebook.title }, { id: catalogueWork.id, title: ebook.title }],
    work: id => id === catalogueWork.id ? catalogueWork : { ...catalogueWork, id, authors: ['Other Author'] }
};
const downloader = (rows, key = '') => ({
    recordingsForWork: pair => pair === pairKey ? rows : [],
    resolveRecordingKey: () => key,
    isDownloaded: value => rows.some(row => row.recordingKey === value && !row.missing)
});

test('catalogue lookup matches the author, and surfaces the chosen catalogue credits', () => {
    const result = bridge.describe(catalog, downloader([]), ebook);
    assert.equal(result.workId, catalogueWork.id);
    assert.equal(result.narrators, 'Michael Kramer');
    assert.equal(result.recordingKey, '');
});

test('ambiguous title and authors never choose an unrelated audiobook', () => {
    const ambiguous = { ...catalog, work: id => ({ ...catalogueWork, id }) };
    assert.equal(bridge.describe(ambiguous, downloader([]), ebook).workId, '');
    assert.equal(bridge.describe(catalog, downloader([]), { title: ebook.title }).workId, '');
});

test('Vault matches exact series and number, and finds the same local edition from its catalogue work', () => {
    const title = 'A Story';
    const correct = { id: 'book-two', title, authors: ['A. B. Writer'],
        series: [{ id: 'extended', name: 'Stories (Extended)', numberText: '2' },
            { id: 'stories', name: 'The Stories', numberText: '2' }] };
    const other = { id: 'another-story', title, authors: ['Another Writer'],
        series: [{ id: 'different', name: 'Stories', numberText: '3' }] };
    const fixture = { search: () => [other, correct], work: id => id === correct.id ? correct : other };
    const local = { recordingKey: 'vault:local', available: true,
        workEvidence: { title, series: 'Stories', number: 2, narrator: 'A Reader' } };
    const second = { ...local, recordingKey: 'vault:dramatization',
        workEvidence: { ...local.workEvidence, narrator: '', edition: 'GraphicAudio', part: 1, partCount: 5 } };
    const library = { audiobookCopiesForTitle: () => [second, local] };
    const linked = bridge.findVaultWork(fixture, local);
    assert.equal(linked.id, correct.id);
    assert.equal(linked.series[0].id, 'stories');
    assert.deepEqual(Array.from(bridge.vaultCopiesForWork(fixture, library, correct), row => row.recordingKey),
        ['vault:local', 'vault:dramatization']);
    assert.equal(bridge.vaultCopiesForWork(fixture, library, other).length, 0);
    assert.equal(bridge.findVaultWork(fixture, { workEvidence: { title } }).id, undefined);
    assert.equal(bridge.findVaultWork(fixture, { workEvidence: { title, author: 'AB Writer' } }).id, correct.id);
    assert.equal(bridge.findVaultWork(fixture, {
        workEvidence: { ...local.workEvidence, author: 'Different Author' }
    }).id, undefined);
    assert.equal(bridge.findVaultWork(fixture, {
        workEvidence: { ...local.workEvidence, suppressed: true }
    }).id, undefined);
    const ambiguous = { ...fixture, work: id => ({ ...correct, id }) };
    assert.equal(bridge.findVaultWork(ambiguous, local).id, undefined);
    const pending = { ...fixture, work: id => id === other.id ? {} : correct,
        remoteQueryState: () => ({ cached: false, pending: true }) };
    assert.equal(bridge.findVaultWork(pending, local).id, undefined);
});

test('Vault uses compatible art and credits without assigning a catalogue recording identity', () => {
    const work = { recordings: [
        { id: 'cast', narrators: ['A Reader', 'Another Reader'], coverUrl: 'wrong-cast.jpg' },
        { id: 'reader', narrators: [{ name: 'A Reader' }], coverUrl: 'read.jpg' },
        { id: 'reader-reissue', narrators: ['A Reader'], coverUrl: 'reissue.jpg' },
        { id: 'reader-duplicate-art', narrators: ['A Reader'], coverUrl: 'read.jpg' },
        { id: 'ensemble', publisher: 'GraphicAudio', dramatized: true, coverUrl: 'cast.jpg' }
    ] };
    const copy = { available: true, recordingKey: 'vault:local' };
    const narratedCopy = { ...copy, workEvidence: { narrator: 'A Reader' } };
    const narrated = bridge.vaultRecordingFacts(work, narratedCopy);
    assert.equal(narrated.coverUrl, 'read.jpg');
    assert.deepEqual(Array.from(narrated.narrators), ['A Reader']);
    assert.equal(narrated.id, undefined);
    assert.deepEqual(Array.from(bridge.vaultCoverSources(work, narratedCopy, 'https://wrong.invalid/cast.jpg')),
        ['read.jpg', 'reissue.jpg']);
    assert.deepEqual(Array.from(bridge.vaultCoverSources(work, narratedCopy, 'file:///embedded.jpg')),
        ['file:///embedded.jpg', 'read.jpg', 'reissue.jpg']);
    const dramatized = bridge.vaultRecordingFacts(work,
        { ...copy, workEvidence: { edition: 'GraphicAudio', narrator: 'A Reader' } });
    assert.equal(dramatized.coverUrl, 'cast.jpg');
    assert.equal(bridge.vaultRecordingFacts(work, copy).coverUrl, '');
    assert.equal(FlowData.playerBook({ vaultFileId: 'local', coverUrl: '' },
        { coverUrl: 'wrong-cast.jpg', recordings: work.recordings }).cover, '');
});

test('local legacy playback remains available, ambiguous downloads wait for a choice', () => {
    const legacy = { recordingKey: pairKey, pairKey };
    assert.equal(bridge.describe(null, downloader([legacy], pairKey), ebook).recordingKey, pairKey);
    const other = { ...record, recordingKey: pairKey + '#as:other' };
    const result = bridge.describe(catalog, downloader([record, other]), ebook);
    assert.equal(result.recordings.length, 2);
    assert.equal(result.recordingKey, '');
});

test('the choice list surfaces explicit part numbers from saved source metadata only', () => {
    const part = { ...record, recordingKey: pairKey + '#src:part', sourceRef: 'way-of-kings-part-2' };
    const unlabeled = { ...record, sourceRef: 'way-of-kings-17' };
    const result = bridge.describe(catalog, downloader([unlabeled, part]), ebook);
    assert.equal(result.recordings[0].partNumber, '');
    assert.equal(result.recordings[1].partNumber, '2');
});

test('work or edition identity never admits a bundle, missing file, or conflicting work', () => {
    const key = record.recordingKey;
    for (const row of [{ ...record, bundle: true }, { ...record, missing: true },
                       { ...record, workId: 'another-work' }]) {
        const result = bridge.describe(catalog, downloader([row], key), ebook);
        assert.equal(result.recordingKey, '');
        assert.equal(result.recordings.length, 0);
    }
});

test('read-along requires an owned matching ebook and keeps its original path', () => {
    const local = { ...ebook, id: 'download', path: 'books/Way of Kings.epub' };
    const audio = { ...ebook, pairKey, workId: catalogueWork.id };
    assert.equal(bridge.ownedEbook(audio, [{ ...local, author: 'Other' }, { ...local, missing: true }]), null);
    assert.equal(bridge.ownedEbook(audio, [local]).path, local.path);
    assert.equal(bridge.ownedEbook({ ...audio, bundle: true }, [local]), null);
});

test('recording metadata never overrides a conflicting work ID', () => {
    const otherWork = {...record, workId: 'unrelated-work', audiosiloRecordingId: 'kramer',
        recordingKey: pairKey + '#download:unrelated'};
    const rows = FlowData.recordingsFor(catalogueWork, '', null, [otherWork], false);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].recordingKey, pairKey + '#as:kramer');
});

test('embedded chapter rows keep the positions exposed by the native player', () => {
    const source = fs.readFileSync('qml/AudiobookSession.qml', 'utf8');
    const [method] = source.match(/function rebuildChapters\(\) \{[\s\S]+?\n    \}/);
    const session = { files: ['recording.m4b'] };
    const mpv = { chapters: [{ title: 'Prologue', startSec: 0 },
        { title: 'Stormblessed', startSec: 40 }, { title: 'Honor', startSec: 80 }] };
    vm.runInNewContext(method + '\nrebuildChapters()', { session, mpv });
    assert.deepEqual(Array.from(session.chapterModel, row => row.time), [0, 40, 80]);
});

test('a streamed recording is offered, but only an explicit pairing attaches it', () => {
    const streams = { recordingsForWork: pair => pair === pairKey ? [{ ...record, recordingKey: 'streamed' }] : [] };
    const offered = bridge.describe(catalog, downloader([]), ebook, {}, streams);
    assert.equal(offered.recordingKey, '');
    assert.equal(offered.needsChoice, true);
    assert.deepEqual(Array.from(offered.recordings, row => row.recordingKey), ['streamed']);
    assert.equal(bridge.describe(catalog, downloader([]), ebook, { recordingKey: 'streamed' }, streams).recordingKey, 'streamed');
    const owned = bridge.describe(catalog, downloader([record], record.recordingKey), ebook, {}, streams);
    assert.equal(owned.recordingKey, record.recordingKey);
    assert.equal(owned.needsChoice, false);
});
