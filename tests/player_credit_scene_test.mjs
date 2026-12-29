import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const source = readFileSync(new URL('../qml/PlayerPage.qml', import.meta.url), 'utf8');
const skip = readFileSync(new URL('../qml/SkipSegments.js', import.meta.url), 'utf8');
const SkipSegments = vm.createContext({});
vm.runInContext(skip.replace('.pragma library', ''), SkipSegments);

function session(label) {
  const chapters = [{ title: 'Movie', startSec: 0 }, { title: 'Credits', startSec: 900 },
    { title: label, startSec: 960 }];
  const mpv = { chapters, duration: 1000, position: 901 };
  const root = { lastChapterIdx: 0, showSkipButton: true, skipSafetyOffsetSec: 0.75,
    autoSkipCredits: true, skipSegments: SkipSegments.mergeSegments([
      [{kind: 'outro', startSec: 900, endSec: 998, source: 'aniskip'}],
      SkipSegments.chaptersToSegments(chapters, 1000)], 1000),
    wakeChrome() { this.controlsShown = true; },
    seekTo(t) { mpv.position = t; } };
  const context = vm.createContext({root, mpv, chapterTransientClear: {restart() {}}, SkipSegments, qsTr: s => s});
  for (const name of ['chapterAtFraction', 'chapterCrossWatch', 'currentSkipSegment', 'performSegmentSkip', 'maybeAutoSkipSegment']) {
    const start = source.indexOf('    function ' + name + '(');
    const end = source.indexOf('\n    }', start);
    root[name] = vm.runInContext('(' + source.slice(start, end + 6) + ')', context);
  }
  return {root, mpv};
}

test('marked scenes are announced at credits and protected from auto and manual skipping', () => {
  for (const label of ['Post-credits scene', 'Mid Credits Scene', 'After Credits Scene', 'Stinger']) {
    const {root, mpv} = session(label);
    assert.equal(SkipSegments.classifyChapter(label), '');
    root.chapterCrossWatch();
    assert.match(root.chapterTransient, /Scene ahead/);
    assert.equal(root.controlsShown, true);
    root.maybeAutoSkipSegment();
    assert.equal(mpv.position, 960);
    assert.equal(root.currentSkipSegment(), null);
    root.performSegmentSkip(root.skipSegments[0]);
    assert.equal(mpv.position, 960);
  }
});

test('a provider range beginning inside a marked scene cannot skip it', () => {
  const {root, mpv} = session('Post-credits scene');
  mpv.position = 970;
  root.skipSegments = [{kind: 'outro', startSec: 965, endSec: 998, key: 'late'}];
  assert.equal(root.currentSkipSegment(), null);
  root.maybeAutoSkipSegment();
  assert.equal(mpv.position, 970);
});

test('credits or an unnamed trailing chapter alone make no scene promise', () => {
  for (const label of ['', 'Credits', 'No post-credits scene', 'Chapter 15']) {
    const {root, mpv} = session(label);
    root.chapterCrossWatch();
    assert.doesNotMatch(root.chapterTransient, /Scene ahead/);
    assert.ok(!root.controlsShown);
    root.performSegmentSkip();
    assert.equal(mpv.position, 998.75);
  }
});
