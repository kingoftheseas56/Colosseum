import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const source = fs.readFileSync(new URL('../../qml/BiblioBook.qml', import.meta.url), 'utf8');
function method(name) {
  const match = source.match(new RegExp(String.raw`^([ \t]*)function ${name}\(([^)]*)\) \{\r?\n([\s\S]*?)^\1\}`, 'm'));
  assert.ok(match, name);
  return '(function(' + match[2] + '){' + match[3] + '\n})';
}

const unexpected = () => assert.fail('browsing a book must not start an audio transfer');
const calls = [];
const abCol = { abState: 'idle', abActiveSlug: '', syncStatus() {} };
const detail = {
  book: { title: 'Book', author: 'Author', pairKey: 'book' },
  pairKey: 'book', audiobookGeneration: 0, audiobookBayEnabled: true,
  audiobooksRef: { isDownloaded: () => false, downloadRecording: unexpected },
  audioStreamsRef: { find: unexpected, open: unexpected },
  streamRef: { prefetch: unexpected },
  loadLibgenEditions: () => calls.push('LibGen editions'),
  loadTorrents: () => calls.push('ebook torrents'),
  refreshLocal: () => calls.push('local ebook')
};
const context = {
  detail, abCol, Qt: { platform: { os: 'windows' } },
  book: detail.book, audiobookBridge: null, audioLocal: false, tankorentEnabled: true,
  audioTorrentsRef: { searchBook: () => calls.push('Tankorent metadata') },
  Releases: { bookCatalogue: (_title, _author, _accept, done) => {
    calls.push('AudioBookBay metadata');
    done([{ slug: 'top', infoHash: 'a'.repeat(40) }], false, true);
  } }
};
for (const name of ['audiobookBusy', 'cancelAudioTorrents', 'loadAudioTorrents', 'loadAudiobookSources'])
  context[name] = detail[name] = vm.runInNewContext(method(name), context);
const openEbook = vm.runInNewContext(method('loadEditions'), context);

for (const platform of ['windows', 'android']) {
  context.Qt.platform.os = platform;
  context.audioTorKey = context.audioTorToken = detail.abLookupKey = '';
  calls.length = 0;
  openEbook();
  assert.deepEqual(calls, ['Tankorent metadata', 'AudioBookBay metadata', 'LibGen editions',
                           'ebook torrents', 'local ebook'], platform);
}
console.log('PASS: the actual ebook page-open function still loads ebook editions and local copies without starting an audiobook torrent.');
