import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';

const sources = fs.readFileSync(new URL('../qml/SourcesSheet.qml', import.meta.url), 'utf8').replace(/\r\n/g, '\n');
const warmBody = /function warmTopRow\(\) \{([\s\S]*?)\n    \}\n    onQualityFilterChanged/.exec(sources)?.[1];
assert.ok(warmBody, 'load the actual source picker warmup function');
const warmTopRow = new Function('sheet', 'Stream', 'Qt', warmBody);
const cancelWarm = new Function('sheet', 'Stream',
    /function cancelWarm\(\) \{([\s\S]*?)\n    \}/.exec(sources)[1]);
const hasActiveVideoDownload = new Function('sheet',
    /function hasActiveVideoDownload\(\) \{([\s\S]*?)\n    \}/.exec(sources)[1]);

function streamDouble() {
    const calls = [];
    return { calls, warmSource: (...args) => calls.push(['warm', ...args]),
        prefetch: (...args) => calls.push(['download', ...args]) };
}

function sheetFor(mode = 'play') {
    return { open: true, mode, vaultLocalRows: [], extFilter: 'all', warmedKey: '', warmFetchActive: false, filteredRows: () => [
        { streamKind: 'Direct', infoHash: 'url:direct' },
        { streamKind: 'Torrent', infoHash: 'torrent-a', fileIdx: 3 },
        { streamKind: 'Torrent', infoHash: 'torrent-b', fileIdx: 4 }
    ] };
}

test('Android source browsing uses best-effort warming, not an explicit download demand', () => {
    const stream = streamDouble(), sheet = sheetFor();
    warmTopRow(sheet, stream, { platform: { os: 'android' } });
    warmTopRow(sheet, stream, { platform: { os: 'android' } });
    assert.deepEqual(stream.calls, [['warm', 'torrent-a', 3]]);
});

test('download source picker performs no warming or download until a source is selected', () => {
    const stream = streamDouble();
    warmTopRow(sheetFor('download'), stream, { platform: { os: 'android' } });
    assert.deepEqual(stream.calls, []);
});

test('Android changes files in a pack, yields to a download and releases the warm-up on close', () => {
    const stream = streamDouble(), sheet = sheetFor();
    stream.cancelWarmSource = () => stream.calls.push(['cancel']);
    sheet.cancelWarm = () => cancelWarm(sheet, stream);
    sheet.hasActiveVideoDownload = () => hasActiveVideoDownload(sheet);
    const warm = () => warmTopRow(sheet, stream, { platform: { os: 'android' } });
    warm();
    sheet.filteredRows = () => [{ streamKind: 'Torrent', infoHash: 'TORRENT-A', fileIdx: 4 }];
    warm();
    warm();
    sheet.downloadStore = { jobs: () => [{state: 'downloading'}] };
    warm();
    warm();
    sheet.downloadStore = null;
    warm();
    sheet.open = false;
    warm();
    warm();
    assert.deepEqual(stream.calls, [
        ['warm', 'torrent-a', 3], ['cancel'],
        ['warm', 'TORRENT-A', 4], ['cancel'],
        ['warm', 'TORRENT-A', 4], ['cancel']
    ]);
});

test('desktop source browsing uses warmSource with lowercase hash:fileIdx tracking', () => {
    const stream = streamDouble();
    stream.cancelWarmSource = () => stream.calls.push(['cancel']);
    const sheet = sheetFor();
    sheet.warmedKey = '';
    sheet.warmFetchActive = false;
    sheet.cancelWarm = function() {
        const had = this.warmFetchActive;
        this.warmedKey = '';
        this.warmFetchActive = false;
        if (had) stream.cancelWarmSource();
    };
    sheet.hasActiveVideoDownload = () => false;
    warmTopRow(sheet, stream, { platform: { os: 'windows' } });
    warmTopRow(sheet, stream, { platform: { os: 'windows' } });
    assert.deepEqual(stream.calls, [['warm', 'torrent-a', 3]]);

    // Same infoHash, different fileIdx (season pack episode change) cancels and re-warms.
    sheet.filteredRows = () => [{ streamKind: 'Torrent', infoHash: 'TORRENT-A', fileIdx: 4 }];
    warmTopRow(sheet, stream, { platform: { os: 'windows' } });
    assert.deepEqual(stream.calls, [
        ['warm', 'torrent-a', 3],
        ['cancel'],
        ['warm', 'TORRENT-A', 4]
    ]);
});

test('desktop season mode, negative fileIdx, playback, and active downloads fall back to prefetch', () => {
    function makeDesktopSheet(mode = 'play', rows = null, opts = {}) {
        const stream = streamDouble();
        stream.cancelWarmSource = () => stream.calls.push(['cancel']);
        const jobs = opts.jobs || [];
        const sheet = sheetFor(mode);
        sheet.warmedKey = '';
        sheet.warmFetchActive = false;
        sheet.Window = { window: { playerOpen: !!opts.playerOpen } };
        sheet.downloadStore = { jobs: () => jobs };
        sheet.cancelWarm = function() {
            const had = this.warmFetchActive;
            this.warmedKey = '';
            this.warmFetchActive = false;
            if (had) stream.cancelWarmSource();
        };
        sheet.hasActiveVideoDownload = function() {
            const list = this.downloadStore.jobs() || [];
            return list.some(j => j.state === 'resolving' || j.state === 'downloading');
        };
        if (rows) sheet.filteredRows = () => rows;
        return { sheet, stream };
    }

    // Season mode keeps prefetch().
    const season = makeDesktopSheet('season');
    warmTopRow(season.sheet, season.stream, { platform: { os: 'windows' } });
    assert.deepEqual(season.stream.calls, [['download', 'torrent-a', 3]]);

    // Missing fileIdx becomes 0 (matching Play).
    const missingIdx = makeDesktopSheet('play', [{ streamKind: 'Torrent', infoHash: 'torrent-z' }]);
    warmTopRow(missingIdx.sheet, missingIdx.stream, { platform: { os: 'windows' } });
    assert.deepEqual(missingIdx.stream.calls, [['warm', 'torrent-z', 0]]);

    // Negative fileIdx keeps prefetch().
    const negIdx = makeDesktopSheet('play', [{ streamKind: 'Torrent', infoHash: 'torrent-neg', fileIdx: -1 }]);
    warmTopRow(negIdx.sheet, negIdx.stream, { platform: { os: 'windows' } });
    assert.deepEqual(negIdx.stream.calls, [['download', 'torrent-neg', -1]]);

    // playerOpen keeps prefetch().
    const playing = makeDesktopSheet('play', null, { playerOpen: true });
    warmTopRow(playing.sheet, playing.stream, { platform: { os: 'windows' } });
    assert.deepEqual(playing.stream.calls, [['download', 'torrent-a', 3]]);

    // resolving and downloading keep prefetch(); queued/paused/done/failed still warm.
    for (const state of ['resolving', 'downloading']) {
        const busy = makeDesktopSheet('play', null, { jobs: [{ state }] });
        warmTopRow(busy.sheet, busy.stream, { platform: { os: 'windows' } });
        assert.deepEqual(busy.stream.calls, [['download', 'torrent-a', 3]], `state=${state}`);
    }
    for (const state of ['queued', 'paused', 'done', 'failed']) {
        const idle = makeDesktopSheet('play', null, { jobs: [{ state }] });
        warmTopRow(idle.sheet, idle.stream, { platform: { os: 'windows' } });
        assert.deepEqual(idle.stream.calls, [['warm', 'torrent-a', 3]], `state=${state}`);
    }

    // Switching top row to Direct-only cancels an active warm-up.
    const directSwitch = makeDesktopSheet('play');
    warmTopRow(directSwitch.sheet, directSwitch.stream, { platform: { os: 'windows' } });
    directSwitch.sheet.filteredRows = () => [{ streamKind: 'Direct', infoHash: 'url:direct' }];
    warmTopRow(directSwitch.sheet, directSwitch.stream, { platform: { os: 'windows' } });
    assert.deepEqual(directSwitch.stream.calls, [['warm', 'torrent-a', 3], ['cancel']]);
});
