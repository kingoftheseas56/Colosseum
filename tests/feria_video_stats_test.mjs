import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const script = fs.readFileSync(new URL('../qml/feria/FeriaVideoStats.js', import.meta.url), 'utf8');
const read = vm.runInNewContext(script.replace('.pragma library', '') + '\nread');

test('measure the visible player, discard seek jumps and clear stale samples', () => {
    let now = 0;
    const video = {
        localName: 'video', videoWidth: 960, videoHeight: 540, readyState: 4,
        currentTime: 1, playbackRate: 1, webkitVideoDecodedByteCount: 0,
        checkVisibility: () => true,
        getBoundingClientRect: () => ({ left: 0, top: 0, right: 1280, bottom: 720, width: 1280, height: 720 }),
        getVideoPlaybackQuality: () => ({ totalVideoFrames: now * 0.025, droppedVideoFrames: 0 })
    };
    const document = { visibilityState: 'visible', querySelectorAll: s => s.startsWith('video') ? [video] : [] };
    const ctx = vm.createContext({ document, innerWidth: 1280, innerHeight: 720, performance: { now: () => now } });
    const sample = () => vm.runInContext(read('one'), ctx);
    assert.equal(sample().intrinsicHeight, 540);
    now += 1000;
    video.currentTime++;
    video.webkitVideoDecodedByteCount += 125000;
    const measured = sample();
    assert.equal(measured.displayHeight, 720);
    assert.equal(measured.fps, 25);
    assert.equal(measured.bitrate, 1000000);
    now += 1000;
    video.currentTime += 45;
    assert.equal(sample().fps, null);
    video.paused = true;
    assert.equal(sample(), null);
    document.visibilityState = 'hidden';
    assert.equal(sample(), null);
});
