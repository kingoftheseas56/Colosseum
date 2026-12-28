const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const main = fs.readFileSync(path.join(__dirname, '../qml/Main.qml'), 'utf8');
const pendingCalls = [];
const messages = [];
const shell = { vinylWorld: {}, Qt: { callLater: callback => pendingCalls.push(callback) },
  qsTr: text => text, localLaunchToast: { flash: message => messages.push(message) } };
shell.win = shell;
vm.createContext(shell);
for (const name of ['openUniverseTrailer', 'startPendingUniverseTrailer', 'failUniverseTrailer', 'closeUniverseTrailer']) {
  const start = main.indexOf('    function ' + name + '(');
  assert.ok(start >= 0, 'missing shell route ' + name);
  vm.runInContext(main.slice(start, main.indexOf('\n    }', start) + 6), shell);
}

// a trailer plays full screen over the Universe through Vinyl's video player, never in Vinyl
const played = [];
const liveSource = fs.readFileSync(path.join(__dirname, '../qml/vinyl/VinylLiveSession.qml'), 'utf8');
const durable = new Map();
const session = {
  queue: [], queueIndex: -1, profileActive: true, profileGeneration: 4, paused: true,
  resetting: false, shuttingDown: false, universeTrailerPlayback: null,
  continueCheckpointStore: null, continueCheckpointKey: '',
  position: 0, duration: 120, shuffle: false, repeat: 'off', sourceState: 'paused',
  qsTr: text => text,
  get activeQueueRow() { return this.queue[this.queueIndex] || null; },
  get ephemeralTrailer() { return this.activeQueueRow?.ephemeralTrailer === true; },
  get playingIndex() { return this.activeQueueRow ? 0 : -1; },
  get playingEdition() { return this.activeQueueRow?.edition || {}; },
  get playingEditionId() { return this.playingEdition.id; },
  get playingTrack() { return this.activeQueueRow?.track || {}; },
  progressStore: { record: save, recordSilent: save },
  albumTrackRow: album => ({ edition: { id: album.id, name: album.title }, track: album.tracks[0] }),
  manualPlaybackStarted() {}, cancelQueueRequest() {}, refreshSource() {}
};
function save(entry) { durable.set(entry.kind + '/' + entry.id, structuredClone(entry)); }
session.backend = {
  checkpoint: () => ({ backendState: 'fixture', rows: structuredClone(session.queue), index: session.queueIndex,
    position: session.position, shuffle: session.shuffle, repeat: session.repeat }),
  checkpointSummary: checkpoint => ({ valid: !!checkpoint.backendState }),
  replaceRows(rows, index) {
    if (session.rejectPlayback) return false;
    session.queue = rows.map((row, i) => ({ ...row, queueId: 'video-' + played.length + '-' + i }));
    session.queueIndex = index;
    session.position = 0;
    session.paused = false;
    if (session.ephemeralTrailer) played.push(rows[0].track);
    return true;
  },
  restoreCheckpoint(checkpoint) {
    session.queue = checkpoint.rows;
    session.queueIndex = checkpoint.index;
    session.position = checkpoint.position;
    session.shuffle = checkpoint.shuffle;
    session.repeat = checkpoint.repeat;
    session.paused = true;
    return true;
  },
  clearQueue() { assert.fail('closing a trailer must not clear the music queue'); }
};
vm.createContext(session);
for (const name of ['beginUniverseTrailer', 'endUniverseTrailer', 'playArtistVideo', 'rowsForBackend', 'snapshot']) {
  const start = liveSource.indexOf('    function ' + name + '(');
  assert.ok(start >= 0, 'missing Vinyl route ' + name);
  vm.runInContext(liveSource.slice(start, liveSource.indexOf('\n    }', start) + 6), session);
}
// Give the music session three distinct occurrences, including two of the same track.
function seedMusic(paused = true) {
  session.queue = ['album-a', 'album-b', 'album-a'].map((id, index) => ({
    queueId: 'music-' + index, edition: { id, name: id }, track: { title: id }
  }));
  session.queueIndex = 1;
  session.position = 43;
  session.paused = paused;
  session.shuffle = true;
  session.repeat = 'one';
}
const surface = { name: 'trailer-surface' };
shell.vinylEnabled = true;
shell.vinylProfileActive = true;
shell.universeLayer = { parkedForVinyl: false, item: null };
shell.vinylWorld.trailerSurface = null;
shell.vinylWorld.session = session;
shell.vinylWorld.canEnterVinyl = true;
shell.universeTrailer = { active: false, title: '', invoker: null, request: null, playbackWorld: null,
  get item() { return this.active ? { surface, takeKeyboardFocus() {} } : null } };
const playbackSignals = { win: shell, Qt: shell.Qt, qsTr: shell.qsTr, target: session, universeTrailer: shell.universeTrailer,
  get request() { return shell.universeTrailer.request; } };
vm.createContext(playbackSignals);
for (const name of ['dismissAfterPlaybackSignal', 'reportFailure', 'onSourceStateChanged']) {
  const declaration = main.slice(main.indexOf('id: universeTrailer')).match(new RegExp('^( +)function ' + name + '\\([^\\n]*\\n[\\s\\S]*?^\\1}', 'm'));
  assert.ok(declaration, 'missing trailer signal handler ' + name);
  vm.runInContext(declaration[0], playbackSignals);
}
shell.universeTrailer.dismissAfterPlaybackSignal = playbackSignals.dismissAfterPlaybackSignal;
shell.universeTrailer.reportFailure = playbackSignals.reportFailure;
shell.universeLayer = { parkedForVinyl: false, item: null };
shell.openWorld = medium => assert.fail('a trailer must not open ' + medium);
const trailer = { videoId: 'UrJmNU1GeMg', title: 'Percy Jackson trailer', cover: 'featured.jpg' };
seedMusic();
shell.openUniverseTrailer(trailer);
const firstRequest = shell.universeTrailer.request;
assert.equal(shell.universeTrailer.active, true);
assert.equal(shell.universeLayer.parkedForVinyl, false, 'the Universe page stays on screen');
assert.equal(shell.vinylWorld.trailerSurface, surface, 'Vinyl draws the video into the trailer layer');
assert.equal(played[0].videoId, trailer.videoId);
assert.equal(session.ephemeralTrailer, true);
const saved = durable.get('music-session/vinyl').resume;
assert.deepEqual(saved.rows.map(row => row.queueId), ['music-0', 'music-1', 'music-2']);
session.snapshot(true);
assert.equal(durable.get('music-session/vinyl').resume, saved, 'a trailer cannot write a music checkpoint');
shell.closeUniverseTrailer();
assert.equal(shell.universeTrailer.active, false);
assert.equal(shell.vinylWorld.trailerSurface, null);
assert.deepEqual(session.queue.map(row => row.queueId), ['music-0', 'music-1', 'music-2']);
assert.equal(session.queueIndex, 1);
assert.equal(session.position, 43);
assert.equal(session.shuffle, true);
assert.equal(session.repeat, 'one');
assert.equal(session.paused, true);
// Vinyl not built yet (it is not warmed at boot): the layer opens at once, Vinyl is built
// hidden, and the clip starts when Vinyl is ready, without ever switching to it
const world = shell.vinylWorld;
shell.vinylWorld = null;
const appended = [];
shell.openModes = { count: 0, get: () => null, append: entry => appended.push(entry.mode) };
shell.openUniverseTrailer({videoId: 'UrJmNU1GeMg', title: 'Percy Jackson trailer', cover: 'featured.jpg'});
assert.equal(shell.universeTrailer.active, true, 'the layer opens before Vinyl exists');
assert.deepEqual(appended.slice(), ['Vinyl']);
assert.equal(played.length, 1, 'nothing plays until Vinyl is ready');
shell.vinylWorld = world;
world.canEnterVinyl = false;
shell.startPendingUniverseTrailer();
assert.equal(played.length, 1, 'still waiting while Vinyl cannot play');
world.canEnterVinyl = true;
shell.startPendingUniverseTrailer();
assert.equal(played.length, 2);
assert.equal(world.trailerSurface, surface);
shell.closeUniverseTrailer(true, firstRequest);
assert.equal(shell.universeTrailer.active, true, 'a late callback must leave the current trailer open');
assert.equal(world.trailerSurface, surface);
assert.equal(session.playArtistVideo({ videoId: 'abcdefghijk', title: 'New music' }, '', ''), true);
const selected = session.activeQueueRow;
shell.closeUniverseTrailer();
assert.equal(session.activeQueueRow, selected, 'closing the trailer must respect newer playback');
assert.equal(session.playingTrack.title, 'New music');
// closing before Vinyl was ready leaves Vinyl's queue alone
shell.vinylWorld = null;
shell.openUniverseTrailer({videoId: 'UrJmNU1GeMg', title: 'again'});
shell.closeUniverseTrailer();
shell.vinylWorld = world;
shell.startPendingUniverseTrailer();
assert.equal(played.length, 2, 'a cancelled pending clip never starts');
assert.equal(session.activeQueueRow, selected, 'a clip that never started leaves the queue alone');
session.rejectPlayback = true;
shell.openUniverseTrailer(trailer);
assert.equal(shell.universeTrailer.active, false, 'a rejected handoff closes the overlay');
assert.equal(messages.at(-1), 'Trailer unavailable.');
assert.equal(session.activeQueueRow, selected);
session.rejectPlayback = false;
seedMusic(false);
shell.openUniverseTrailer(trailer);
shell.closeUniverseTrailer();
assert.equal(session.position, 43);
assert.equal(session.paused, false, 'previously playing music can continue');
seedMusic(false);
shell.openUniverseTrailer(trailer);
shell.closeUniverseTrailer(false);
assert.equal(session.position, 43);
assert.equal(session.paused, true, 'a different audio owner keeps music paused');
for (const state of ['error', 'ended']) {
  seedMusic();
  shell.openUniverseTrailer(trailer);
  session.sourceState = state;
  playbackSignals.onSourceStateChanged();
  assert.equal(pendingCalls.length, 1);
  pendingCalls.shift()();
  assert.equal(shell.universeTrailer.active, false, state + ' dismisses the trailer');
  assert.equal(session.activeQueueRow.queueId, 'music-1');
}
assert.deepEqual(messages, ['Trailer unavailable.', 'Trailer could not be played.']);
seedMusic();
shell.openUniverseTrailer(trailer);
session.sourceState = 'error';
playbackSignals.onSourceStateChanged();
shell.closeUniverseTrailer();
shell.openUniverseTrailer(trailer);
pendingCalls.shift()();
assert.equal(shell.universeTrailer.active, true, 'a deferred failure from an old clip cannot close a new clip');
assert.equal(messages.length, 2, 'an old failure cannot report against a new clip');
shell.closeUniverseTrailer();
session.queue = [];
session.queueIndex = -1;
session.position = 0;
session.paused = true;
shell.openUniverseTrailer(trailer);
shell.closeUniverseTrailer();
assert.equal(session.queue.length, 0, 'an initially empty queue stays empty');
assert.equal(durable.get('music-session/vinyl').resume.rows.length, 3,
  'closing an empty transient queue does not overwrite the durable session');
shell.openUniverseTrailer({videoId: 'bad', title: 'x'});
assert.equal(shell.universeTrailer.active, false, 'only exact YouTube ids play');
console.log('PASS: Universe trailer startup, owned teardown and music queue preservation');
