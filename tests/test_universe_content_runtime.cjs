const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { documents } = require('../scripts/export_universe_content.cjs');
function load(file, imports = {}) {
  const context = { console, ...imports };
  vm.createContext(context);
  vm.runInContext(fs.readFileSync(path.join(__dirname, '../qml', file), 'utf8')
    .replace(/^\.(?:pragma|import).*$/gm, ''), context, { filename: file });
  return context;
}
const bridge = load('UniverseContentApi.js');
let content = documents();
bridge.setAssetResolver(value => value.replace('../assets/', 'https://content.example/assets/'));
bridge.setReader(key => content[key] || {});
const roster = load('Universes.js', { ContentApi: bridge });
assert.deepEqual(JSON.parse(JSON.stringify(roster.rosterFacets(roster.worldRoster([])))).map(f => f.label), ['Books','Manga','Anime','Films','Series']);
const canonicalCounts = { books: 9, manga: 5, anime: 5, films: 9, series: 11 };
for (const [key, count] of Object.entries(canonicalCounts)) assert.equal(roster.filterRoster(roster.worldRoster([]), key).length, count);
for (const [key, label] of Object.entries({ books: 'Novels', manga: 'Manga', anime: 'Anime', films: 'Movies', series: 'Shows', comics: 'Graphic novels' }))
  assert.equal(roster.holds({ chips: [{ t: label }] }, key), true, 'serialized RegExp fallback for ' + key);
for (const facet of content['universes-roster'].FACETS) assert.equal(typeof facet.match.source, 'string', 'RegExp exports as a pattern');
for (const facet of content['universes-roster'].FACETS) facet.match = {};
bridge.reload();
for (const [key, label] of Object.entries({ books: 'Novels', manga: 'Manga', anime: 'Anime', films: 'Movies', series: 'Shows', comics: 'Graphic novels' }))
  assert.equal(roster.holds({ chips: [{ t: label }] }, key), true, 'legacy cached RegExp fallback for ' + key);
assert.equal(roster.configFor('One Piece').anime.id, 'tt0388629');
const east = load('OnePieceEastBlueData.js', { ContentApi: bridge });
const atlas = load('OnePieceEastBlueAtlasData.js', { ContentApi: bridge });
const paradise = load('OnePieceParadiseAdapter.js', { ContentApi: bridge });
assert.ok(atlas.badgeSource('romance').startsWith('https://content.example/'));
assert.ok(paradise.artForArc({ id: 'amazon-lily' }).badgeSource.endsWith('/impel-down.png'));
content['tribute-one-piece-east-blue'].story.arcs[0].summary = 'A refreshed API story';
content['tribute-one-piece-east-blue'].artByArc.romance.posterSource = 'https://content.example/revision-2.png';
content['universes-roster'].universes.find(u => u.name === 'One Piece').blurb = 'Refreshed roster';
bridge.reload();
assert.equal(east.arc('romance').summary, 'A refreshed API story');
assert.equal(atlas.bannerSource('romance'), 'https://content.example/revision-2.png');
assert.equal(roster.configFor('One Piece').blurb, 'Refreshed roster');
assert.equal(roster.configFor('One Piece').anime.id, 'tt0388629');
content = {};
bridge.reload();
assert.equal(east.arc('romance').summary, 'A refreshed API story', 'missing remote document preserves last known data');
const extension = load('UniverseExtApi.js', { ContentApi: bridge });
extension.setReader(() => JSON.stringify({ universe: { title: 'Starter', sections: [{ title: 'Films', kind: 'video', entries: [{ title: 'Film', id: 'tt0814243', type: 'movie' }] }] } }));
let payload;
extension.load('com.colosseum.universe.onepiece', value => payload = value);
assert.equal(payload.title, 'Starter');
content['universe-one-piece'] = { universe: { title: 'API revision', sections: [{ title: 'Films', kind: 'video', entries: [{ title: 'Film', id: 'tt0814243', type: 'movie' }] }] } };
bridge.reload();
extension.load('com.colosseum.universe.onepiece', value => payload = value);
assert.equal(payload.title, 'API revision', 'process lifetime extension cache must invalidate');

const audio = load('UniverseAudio.js', { ContentApi: bridge });
const biblio = load('BiblioApi.js');
let bookDetails;
biblio.requestJson = (url, done) => {
  assert.match(url, /\/lookup\?country=us&entity=ebook&id=486493534$/);
  done({results: [
    {trackId: 486493534, kind: 'audiobook', trackName: 'Wrong format'},
    {trackId: 486493535, kind: 'ebook', trackName: 'Wrong edition'},
    {trackId: 486493534, kind: 'ebook', trackName: 'Slow Horses', artistName: 'Mick Herron', description: 'Catalogue description.'}
  ]});
};
biblio.lookupBookById('486493534', value => { bookDetails = value; });
assert.equal(bookDetails.id, 486493534);
assert.equal(bookDetails.author, 'Mick Herron');
assert.equal(bookDetails.synopsis, 'Catalogue description.');

assert.equal(audio.shelvesFor('Dune').length, 0);
const source = (provider, identity) => ({ provider, identity, sourceId: identity, checkedOn: '2026-11-28' });
content['audio-dune'] = {
  audiobooks: [
    { id: 'first', englishTitle: 'Dune', language: 'en', workId: 'audio-work', recordingId: 'edition-a',
      narrators: ['Narrator A'], audioSiloUrl: 'https://meta.audiosilo.app/works/audio-work#recording-edition-a' },
    { id: 'second', englishTitle: 'Dune', language: 'English', workId: 'audio-work', recordingId: 'edition-b',
      narrators: ['Narrator B'], audioSiloUrl: 'https://meta.audiosilo.app/api/v1/works/audio-work',
      availability: { ...source('audiobookbay', 'edition-b'),
        sourceId: 'https://audiobookbay.lu/abss/dune-edition-b/' } },
    { id: 'wrong-edition', englishTitle: 'Dune', language: 'en', workId: 'audio-work', recordingId: 'edition-c',
      audioSiloUrl: 'https://meta.audiosilo.app/works/audio-work#recording-edition-a' },
    { id: 'japanese', englishTitle: 'Dune', language: 'ja', workId: 'audio-work', recordingId: 'edition-ja',
      audioSiloUrl: 'https://meta.audiosilo.app/works/audio-work#recording-edition-ja' },
    { id: 'unverified-domain', englishTitle: 'Dune', language: 'en', workId: 'audio-work', recordingId: 'edition-c',
      audioSiloUrl: 'https://meta.audiosilo.app.example/works/audio-work' },
    { id: 'posting-only', englishTitle: 'Dune', language: 'en', workId: 'audio-work', recordingId: 'edition-c',
      availability: source('audiobookbay', 'edition-c') },
    { id: 'unmatched', title: 'Dune', listenUrl: 'https://example.com/catalogue' }
  ],
  soundtrackReleases: [{
    id: 'score', englishTitle: 'Original Soundtrack', screenWorkEnglishTitle: 'Dune', screenWorkId: 'tt1160419',
    youtubeMusicBrowseId: 'MPREb_x', availability: source('youtube-music', 'MPREb_x'),
    tracks: [{ englishTitle: 'Score track', youtubeVideoId: '123456789ab', availability: source('youtube-music', '123456789ab') }]
  }, {
    id: 'playlist-only', englishTitle: 'Unmatched score', screenWorkId: 'tt1160419',
    youtubePlaylistId: 'PL123456789a', listenUrl: 'https://example.com/official'
  }, {
    id: 'restricted', englishTitle: 'Restricted soundtrack', screenWorkId: 'tt1160419',
    youtubeMusicBrowseId: 'MPREb_restricted', availability: {
      ...source('youtube-music', 'MPREb_restricted'), status: 'restricted-catalogue-metadata', region: 'IN'
    },
    tracks: [{ title: 'Official track credit', availableIn: false }]
  }],
  themes: [{
    id: 'theme', englishTitle: 'Theme song', role: 'opening', screenWorkId: 'tt1160419',
    versions: [{ edit: 'Full', youtubeVideoId: 'abcdefghijk', availability: source('youtube-music', 'abcdefghijk') },
      { edit: 'TV size', youtubeVideoId: '123456789ab', availability: source('youtube-music', '123456789ab') },
      { edit: 'Draft', youtubeVideoId: '11111111111' }]
  }]
};
const [books, music] = audio.shelvesFor('Dune');
assert.equal(books.title, 'Audiobooks');
assert.equal(books.runs[0].works[0].recordingId, 'edition-a');
assert.equal(books.runs[0].works[1].recordingId, 'edition-b');
assert.equal(books.runs[0].works.length, 2);
assert.equal(books.runs[0].works[0].listenUrl, undefined);
assert.equal(music.title, 'Music');
assert.equal(audio.shelvesFor('Dune', false).length, 1);
assert.equal(music.runs.length, 2);
const album = music.runs[0].works[0];
const [full, tv] = music.runs[1].works;
assert.equal(music.runs[0].works.length, 1);
assert.equal(music.runs[1].works.length, 2);
assert.equal(album.tracks[0].listenUrl, 'https://www.youtube.com/watch?v=123456789ab');
assert.equal(audio.vinylItem(album).destination.providerId, 'MPREb_x');
assert.equal(audio.vinylItem(full).record.tracks[0].videoId, 'abcdefghijk');
const webMusic = audio.audioShelves(content['audio-dune'], true)[1];
const restricted = webMusic.runs.find(run => run.label === 'Restricted soundtracks').works[0];
assert.equal(restricted.status, 'Playback unavailable in India');
assert.equal(restricted.listenUrl, '');
assert.equal(restricted.tracks[0].title, 'Official track credit');
assert.equal(audio.vinylItem(restricted), null);
assert.equal(tv.title, 'Theme song (TV size)');
assert.notEqual(full.key, tv.key);
assert.equal(audio.slugFor('Weekly Shōnen Jump'), 'weekly-shonen-jump');

const main = fs.readFileSync(path.join(__dirname, '../qml/Main.qml'), 'utf8');
const queuedCalls = [];
const activated = [];
const shell = {
  UniverseAudio: audio,
  Qt: { callLater: fn => queuedCalls.push(fn) },
  vinylEnabled: true,
  vinylProfileActive: true,
  vinylShellGeneration: 4,
  pendingUniverseVinyl: null,
  pendingVinylResume: null,
  vinylWorld: null,
  worldStack: { current: 'Universes' },
  guardNamedCollectionsNavigation: () => false,
  closeUniverse() {},
  openAudiobookBridge() {}
};
shell.win = shell;
vm.createContext(shell);
for (const name of ['openUniverseAudio', 'openUniverseTrailer', 'startPendingUniverseTrailer', 'closeUniverseTrailer', 'openUniverseVinyl', 'hasPendingUniverseVinyl', 'applyUniverseVinyl', 'restoreUniverseFromVinyl']) {
  const declaration = main.match(new RegExp('^    function ' + name + '\\([^\\n]*\\n[\\s\\S]*?^    }', 'm'));
  assert.ok(declaration, 'missing Main route ' + name);
  vm.runInContext(declaration[0], shell);
}
shell.openWorld = medium => {
  assert.equal(shell.hasPendingUniverseVinyl(), true, 'cold loader sees the destination before Home initialization');
  shell.worldStack.current = medium;
};
shell.openUniverseAudio(full);
queuedCalls.shift()();
assert.equal(activated.length, 0, 'pending route survives the asynchronous loader');
shell.vinylWorld = {
  hostReady: true, canEnterVinyl: false, resumeRequiresArtistSelection: true,
  enforceTasteGate() {},
  activateItem: item => activated.push(item)
};
shell.applyUniverseVinyl();
assert.equal(shell.hasPendingUniverseVinyl(), true, 'onboarding preserves the selected song');
shell.vinylWorld.canEnterVinyl = true;
shell.applyUniverseVinyl();
shell.applyUniverseVinyl();
assert.equal(activated.length, 1, 'readiness only opens the exact destination once');
assert.equal(activated[0].destination.providerId, 'abcdefghijk');
assert.equal(activated[0].playOnOpen, true, 'deferred route retains explicit playback intent');
assert.equal(shell.hasPendingUniverseVinyl(), false);

shell.universeLayer = { parkedForVinyl: false };
shell.worldStack.current = 'Universes';
shell.closeUniverse = () => assert.fail('Wizarding World must stay loaded for Back');
shell.vinylWorld.routeStack = [{ page: 'home' }];
shell.vinylWorld.externalDetailReturnDepth = -1;
shell.vinylWorld.canEnterVinyl = false;
shell.openUniverseAudio(album, true);
assert.equal(shell.universeLayer.vinylOrigin, 'Universes');
assert.equal(shell.universeLayer.parkedForVinyl, true);
shell.applyUniverseVinyl();
assert.equal(shell.vinylWorld.externalDetailReturnDepth, 1, 'Back works even before artist selection');
shell.vinylWorld.canEnterVinyl = true;
shell.applyUniverseVinyl();
assert.equal(activated[1].destination.providerId, 'MPREb_x');
assert.equal(activated[1].playOnOpen, undefined, 'soundtrack album remains browse-only');
assert.equal(shell.hasPendingUniverseVinyl(), false);
// The parked song route returns to its original world, not a new detail page.
shell.worldStack.current = 'Universes';
shell.universeLayer = { active: true, parkedForVinyl: false };
shell.vinylWorld.externalDetailReturnDepth = -1;
shell.openUniverseAudio(full, true);
shell.applyUniverseVinyl();
assert.equal(activated[2].destination.providerId, 'abcdefghijk');
assert.equal(activated[2].playOnOpen, true);
assert.equal(shell.vinylWorld.externalDetailReturnDepth, 1);
assert.equal(shell.universeLayer.parkedForVinyl, true);
let restoredWorld = '';
let focusRestored = 0;
shell.universeLayer.item = { takeKeyboardFocus: () => focusRestored++ };
shell.openWorld = medium => { restoredWorld = medium; shell.worldStack.current = medium; };
queuedCalls.length = 0;
assert.equal(shell.restoreUniverseFromVinyl(), true);
assert.equal(restoredWorld, 'Universes');
queuedCalls.shift()();
assert.equal(focusRestored, 1);
// a trailer plays full screen over the Universe through Vinyl's video player, never in Vinyl
const played = [];
const ephemeralFlags = [];
let cleared = 0;
const surface = { name: 'trailer-surface' };
shell.vinylEnabled = true;
shell.vinylProfileActive = true;
shell.universeLayer = { parkedForVinyl: false, item: null };
shell.vinylWorld.trailerSurface = null;
shell.vinylWorld.session = { playArtistVideo: (record, artist, id, ephemeral) => { played.push(record); ephemeralFlags.push(ephemeral); }, clearQueue: () => cleared++ };
shell.vinylWorld.canEnterVinyl = true;
shell.universeTrailer = { active: false, title: '', invoker: null, pending: null,
  get item() { return this.active ? { surface, takeKeyboardFocus() {} } : null } };
// Exercise the actual anime page activation against the shell's real routing functions.
const anime = load('AnimeUniverseData.js');
const aot = anime.profiles['Attack on Titan'];
const animePageSource = fs.readFileSync(path.join(__dirname, '../qml/AnimeUniversePage.qml'), 'utf8');
const animeActivate = animePageSource.match(/^    function activate\(entry\) \{[\s\S]*?^    }/m);
assert.ok(animeActivate, 'missing anime activation');
const animePage = { musicAvailable: true,
  audioRequested: entry => shell.openUniverseAudio(entry, true),
  trailerRequested: video => shell.openUniverseTrailer(video) };
vm.createContext(animePage);
vm.runInContext(animeActivate[0], animePage);
shell.openWorld = medium => { shell.worldStack.current = medium; };
for (const entry of [aot.openings[0], aot.endings[0]]) {
  shell.worldStack.current = 'Universes';
  shell.universeLayer = { active: true, parkedForVinyl: false };
  shell.vinylWorld.externalDetailReturnDepth = -1;
  animePage.activate(entry);
  assert.equal(shell.universeTrailer.active, false, 'OP/ED must not open trailer layer');
  assert.equal(shell.worldStack.current, 'Vinyl');
  shell.applyUniverseVinyl();
  const target = activated.at(-1);
  assert.equal(target.destination.kind, 'song');
  assert.equal(target.destination.providerId, entry.videoId);
  assert.equal(target.playOnOpen, true);
  assert.equal(target.trackIndex, 0);
  assert.equal(target.record.artists[0], entry.artist);
  assert.equal(target.record.cover, entry.cover);
  assert.equal(shell.universeLayer.parkedForVinyl, true);
  assert.equal(shell.restoreUniverseFromVinyl(), true);
  assert.equal(shell.worldStack.current, 'Universes');
}
assert.equal(played.length, 0, 'OP/ED never use the trailer player');
assert.equal(cleared, 0, 'OP/ED never clear the queue through the trailer');
assert.equal(audio.vinylItem({medium:'clip', videoId:'bad'}), null);
animePage.musicAvailable = false;
const routeCount = activated.length;
animePage.activate(aot.openings[0]);
assert.equal(activated.length, routeCount);
assert.equal(shell.hasPendingUniverseVinyl(), false);
assert.equal(shell.universeTrailer.active, false);
shell.universeLayer = { parkedForVinyl: false, item: null };
shell.openWorld = medium => assert.fail('a trailer must not open ' + medium);
shell.openUniverseTrailer({videoId: 'UrJmNU1GeMg', title: 'Percy Jackson trailer', cover: 'featured.jpg'});
assert.equal(shell.universeTrailer.active, true);
assert.equal(shell.universeLayer.parkedForVinyl, false, 'the Universe page stays on screen');
assert.equal(shell.vinylWorld.trailerSurface, surface, 'Vinyl draws the video into the trailer layer');
assert.equal(JSON.stringify(played), JSON.stringify([{ videoId: 'UrJmNU1GeMg', title: 'Percy Jackson trailer', cover: 'featured.jpg' }]));
shell.closeUniverseTrailer();
assert.equal(shell.universeTrailer.active, false);
assert.equal(shell.vinylWorld.trailerSurface, null);
assert.equal(cleared, 1, 'the clip leaves nothing queued in Vinyl');
assert.deepEqual(ephemeralFlags, [true], 'the overlay explicitly borrows ephemeral playback');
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
shell.closeUniverseTrailer();
assert.equal(cleared, 2);
assert.deepEqual(ephemeralFlags, [true, true]);
// closing before Vinyl was ready leaves Vinyl's queue alone
shell.vinylWorld = null;
shell.openUniverseTrailer({videoId: 'UrJmNU1GeMg', title: 'again'});
shell.closeUniverseTrailer();
shell.vinylWorld = world;
shell.startPendingUniverseTrailer();
assert.equal(played.length, 2, 'a cancelled pending clip never starts');
assert.equal(cleared, 2, 'a clip that never started clears nothing');
shell.openUniverseTrailer({videoId: 'bad', title: 'x'});
assert.equal(shell.universeTrailer.active, false, 'only exact YouTube ids play');
console.log('PASS: in-process roster/story/art refresh, exact identity, offline retained values and extension cache invalidation');
