import fs from "node:fs";
import vm from "node:vm";
import assert from "node:assert/strict";
import test from "node:test";

// Execute production QML bodies, not copies of the engine algorithms. The fake
// adapter deliberately unloads timing on load, like mpv, and delivers fileLoaded
// separately so pending seeks and terminal-state reloads are observable.
const qml = fs.readFileSync(new URL("../../qml/AudiobookSession.qml", import.meta.url), "utf8");
function qmlFunction(name, indent = 4) {
    const pad = " ".repeat(indent);
    const match = qml.match(new RegExp("^" + pad + "function " + name + "\\(([^)]*)\\) \\{\\r?\\n([\\s\\S]*?)^" + pad + "\\}", "m"));
    assert.ok(match, "missing QML function: " + name);
    const args = match[1].replace(/:\s*\w+/g, ""); // QML's typed parameters
    return "(function(" + args + ") {\n" + match[2] + "})";
}
function qmlProperty(name) {
    const match = qml.match(new RegExp("^    (?:readonly )?property \\w+ " + name + ": (.*)$", "m"));
    assert.ok(match, "missing QML property: " + name);
    if (match[1].trim() === "{") {
        const block = qml.slice(match.index).match(/^[\s\S]*?\r?\n    \}/);
        assert.ok(block, name + " binding block");
        return "(function() {" + block[0].slice(block[0].indexOf("{") + 1, -1) + "})()";
    }
    return "(" + match[1].trim() + ")";
}
function harness() {
    const seeks = [], loads = [], records = [];
    const mpv = {
        position: 0, duration: 600, pause: false, speed: 1,
        seekExact(t) { seeks.push(t); this.position = t; },
        loadSource(file) { loads.push(file); this.position = 0; this.duration = 0; }
    };
    const session = {
        ready: true, fileReady: true, completed: false, activePairKey: "recording-a", book: {},
        files: ["a.mp3", "b.mp3", "c.mp3"], currentIndex: 0, chapterModel: [],
        pendingResumeSec: -1, pendingResumeFromEndSec: -1, jumpHistory: [],
        sleepMinutes: 30, sleepEndsAtMs: 0, sleepNowMs: 0,
        activityBeginIfNeeded() {}, activityDiscontinuity() {}, playbackRequested() {},
        rebuildChapters() {}, recordProgress() { records.push(mpv.position); }
    };
    Object.defineProperty(session, "multiFile", { get: () => session.files.length > 1 });
    for (const alias of ["position", "duration", "paused", "speed"])
        Object.defineProperty(session, alias, { get: () => mpv[alias === "paused" ? "pause" : alias] });
    const context = {
        session, mpv, Math, Date,
        Audiobooks: { resolveRecordingKey: k => k, localFiles: () => ["new.mp3"] }
    };
    const evaluate = code => vm.runInNewContext(code, context);
    for (const name of ["chapterIndex", "chapterStart", "chapterEnd", "chapterPosition", "chapterDuration", "bookFraction", "canGoBack", "sleepMinutesLeft", "speedLadder"])
        Object.defineProperty(session, name, { get: () => evaluate(qmlProperty(name)) });
    for (const name of ["seekInChapter", "skipBook", "markJumpOrigin", "backToPrevious", "openFor", "loadIndex", "cycleSpeed", "seekTo", "seekToFilePosition", "playIndexKeepState", "playIndex", "overallProgress", "requestAudioPlayback", "stop"])
        session[name] = (...args) => evaluate(qmlFunction(name))(...args);
    return {
        session, mpv, seeks, loads, records, evaluate,
        loaded(duration = 600) { mpv.duration = duration; evaluate(qmlFunction("onFileLoaded", 8))(); }
    };
}

test("skipBook crosses into next file", () => {
    const h = harness();
    h.mpv.position = 580;
    h.session.skipBook(60);
    assert.equal(h.session.currentIndex, 1);
    assert.deepEqual(h.loads, ["b.mp3"]);
    assert.equal(h.session.pendingResumeSec, 40);
    h.loaded();
    assert.deepEqual(h.seeks, [40]);
    assert.equal(h.session.pendingResumeSec, -1);
});

test("a manual sync jump waits for the target file and preserves pause", () => {
    const h = harness();
    h.mpv.pause = true;
    assert.equal(h.session.seekToFilePosition(1, 83.5), true);
    assert.deepEqual(h.loads, ["b.mp3"]);
    assert.deepEqual(h.seeks, []);
    assert.equal(h.mpv.pause, true);
    h.loaded();
    assert.deepEqual(h.seeks, [83.5]);
    assert.equal(h.session.seekToFilePosition(1, 0), true);
    assert.deepEqual(h.seeks, [83.5, 0]);
    assert.equal(h.session.seekToFilePosition(99, 1), false);
    assert.deepEqual(h.loads, ["b.mp3"]);
});

test("a manual sync jump queues a zero timestamp while the selected file loads", () => {
    const h = harness();
    h.session.fileReady = false;
    h.mpv.duration = 0;
    assert.equal(h.session.seekToFilePosition(0, 0), true);
    assert.deepEqual(h.seeks, []);
    h.loaded();
    assert.deepEqual(h.seeks, [0]);
});

test("chapter bounds from m4b chapters", () => {
    const { session: s, mpv } = harness();
    s.files = ["book.m4b"];
    s.chapterModel = [0, 600, 1500].map(time => ({ time }));
    mpv.duration = 3000; mpv.position = 700;
    assert.equal(s.chapterIndex, 1);
    assert.equal(s.chapterStart, 600);
    assert.equal(s.chapterEnd, 1500);
    assert.equal(s.chapterPosition, 100);
    assert.equal(s.chapterDuration, 900);
    mpv.position = 1500;
    assert.equal(s.chapterIndex, 2);
    assert.equal(s.chapterEnd, 3000);
});

test("chapter bounds fall back to whole file when no chapters", () => {
    const { session: s, mpv, seeks } = harness();
    s.files = ["book.m4b"]; s.chapterModel = []; mpv.duration = 3000;
    assert.equal(s.chapterIndex, 0);
    assert.equal(s.chapterStart, 0);
    assert.equal(s.chapterEnd, 3000);
    assert.equal(s.chapterDuration, 3000);
    s.seekInChapter(0.5);
    assert.deepEqual(seeks, [1500]);
    s.seekInChapter(-1); s.seekInChapter(2);
    assert.deepEqual(seeks, [1500, 0, 3000]);
    mpv.duration = 0;
    assert.equal(s.chapterDuration, 0);
    assert.equal(s.bookFraction, 0);
});

test("multi-file chapter timing is file-relative and bookFraction is book-wide", () => {
    const { session: s, mpv } = harness();
    s.currentIndex = 1; mpv.position = 300;
    assert.equal(s.chapterIndex, 1);
    assert.equal(s.chapterStart, 0);
    assert.equal(s.chapterEnd, 600);
    assert.equal(s.chapterPosition, 300);
    assert.equal(s.chapterDuration, 600);
    assert.equal(s.bookFraction, 0.5);
    s.files = ["book.m4b"];
    assert.equal(s.bookFraction, 0.5);
});

test("skipBook crosses into previous file using from-end pending seek", () => {
    const h = harness();
    h.session.currentIndex = 1; h.mpv.position = 20; h.mpv.pause = true;
    h.session.skipBook(-60);
    assert.equal(h.session.currentIndex, 0);
    assert.deepEqual(h.loads, ["a.mp3"]);
    assert.equal(h.session.pendingResumeFromEndSec, 40);
    assert.equal(h.mpv.pause, true);
    h.loaded(600);
    assert.deepEqual(h.seeks, [560]);
    assert.equal(h.session.pendingResumeFromEndSec, -1);
    assert.deepEqual(h.records, [20], "the outgoing file saves, and the loading file never saves pre-seek zero");
});

test("skipBook clamps at recording start", () => {
    const { session: s, mpv, seeks, loads } = harness();
    mpv.position = 20;
    s.skipBook(-60);
    assert.deepEqual(seeks, [0]);
    assert.deepEqual(loads, []);
});

test("skipBook clamps at recording end and within a single file", () => {
    const { session: s, mpv, seeks, loads } = harness();
    s.currentIndex = 2; mpv.position = 580;
    s.skipBook(60);
    assert.deepEqual(seeks, [600]);
    s.files = ["book.m4b"]; s.currentIndex = 0; mpv.position = 20;
    s.skipBook(-60);
    assert.deepEqual(seeks, [600, 0]);
    assert.deepEqual(loads, []);
    assert.equal(s.jumpHistory.length, 0, "shared seek methods never mark origins");
});

test("skipBook ignores presses while a file is still loading", () => {
    const { session: s, mpv, seeks, loads } = harness();
    s.currentIndex = 1; mpv.position = 0; mpv.duration = 0;
    s.skipBook(10);
    s.skipBook(60);
    assert.deepEqual(seeks, []);
    assert.deepEqual(loads, [], "an unknown length must never read as past the end");
    mpv.duration = 600; s.pendingResumeSec = 30;
    s.skipBook(60);
    assert.deepEqual(loads, [], "a parked resume seek is still in flight");
});

test("markJumpOrigin keeps 10 and skips duplicates", () => {
    const { session: s, mpv } = harness();
    assert.equal(s.canGoBack, false);
    for (let i = 0; i < 12; ++i) { mpv.position = i * 10; s.markJumpOrigin(); }
    assert.equal(s.jumpHistory.length, 10);
    assert.equal(s.jumpHistory[0].position, 20);
    assert.equal(s.jumpHistory.at(-1).fileIndex, 0);
    assert.equal(s.jumpHistory.at(-1).position, 110);
    s.markJumpOrigin();
    assert.equal(s.jumpHistory.length, 10);
    assert.equal(s.canGoBack, true);
});

test("backToPrevious same file", () => {
    const { session: s, mpv, seeks, loads } = harness();
    s.jumpHistory = [{ fileIndex: 0, position: 120 }]; mpv.pause = true;
    s.backToPrevious();
    assert.deepEqual(seeks, [120]);
    assert.deepEqual(loads, []);
    assert.equal(s.jumpHistory.length, 0);
    assert.equal(s.canGoBack, false);
    assert.equal(mpv.pause, true);
    s.backToPrevious();
    assert.deepEqual(seeks, [120], "empty history is a no-op");
});

test("backToPrevious after completion reloads the file and parks the position", () => {
    const h = harness();
    h.session.currentIndex = 2; h.session.completed = true; h.mpv.pause = true;
    h.mpv.position = 0; h.mpv.duration = 0;
    h.session.jumpHistory = [{ fileIndex: 2, position: 300 }];
    h.session.backToPrevious();
    assert.deepEqual(h.loads, ["c.mp3"]);
    assert.equal(h.session.pendingResumeSec, 300);
    assert.equal(h.session.completed, false);
    h.loaded();
    assert.deepEqual(h.seeks, [300]);
    assert.equal(h.mpv.pause, true);
});

test("backToPrevious while a resume is pending replaces its target", () => {
    const h = harness();
    h.session.pendingResumeSec = 45;
    h.session.jumpHistory = [{ fileIndex: 0, position: 120 }];
    h.session.backToPrevious();
    assert.equal(h.session.pendingResumeSec, 120);
    assert.deepEqual(h.seeks, []);
    h.loaded();
    assert.deepEqual(h.seeks, [120]);
});

test("backToPrevious other file keeps playback state and parks even zero", () => {
    const h = harness();
    h.session.currentIndex = 2;
    h.session.jumpHistory = [{ fileIndex: 0, position: 0 }];
    h.session.backToPrevious();
    assert.deepEqual(h.loads, ["a.mp3"]);
    assert.equal(h.session.pendingResumeSec, 0);
    assert.equal(h.mpv.pause, false);
    h.loaded();
    assert.deepEqual(h.seeks, [0]);
});

test("openFor different key clears history", () => {
    const { session: s } = harness();
    s.jumpHistory = [{ fileIndex: 0, position: 12 }];
    s.openFor("recording-a", {}, true);
    assert.equal(s.jumpHistory.length, 1, "same recording keeps history");
    s.openFor("recording-b", {}, true);
    assert.equal(s.jumpHistory.length, 0);
});

test("cycleSpeed walks the ladder and wraps", () => {
    const { session: s, mpv } = harness();
    const reader = fs.readFileSync(new URL("../../qml/reader2/ReaderShell.qml", import.meta.url), "utf8");
    const expected = JSON.parse(reader.match(/audioSpeeds: (\[[^\]]+\])/)[1]);
    assert.deepEqual(Array.from(s.speedLadder), expected, "preserve ReaderShell's exact list and order");
    mpv.speed = expected[0];
    for (let i = 1; i <= expected.length; ++i) {
        s.cycleSpeed();
        assert.equal(mpv.speed, expected[i % expected.length]);
    }
    mpv.speed = 1.1; s.cycleSpeed();
    assert.equal(mpv.speed, expected[0]);
});

test("sleep expiry pauses and records once", () => {
    const h = harness();
    h.mpv.position = 328;
    const section = qml.slice(qml.indexOf("// ── sleep timer"));
    const handler = section.match(/onTriggered: \{([^}]+)\}/);
    assert.ok(handler, "engine-owned sleep expiry handler");
    h.evaluate("(function() {" + handler[1] + "})")();
    assert.equal(h.mpv.pause, true);
    assert.deepEqual(h.records, [328]);
    assert.equal(h.session.sleepMinutes, 0);
});

function streaming(names = ["1.mp3", "2.mp3", "3.mp3"]) {
    const h = harness();
    const calls = [];
    const run = (code, more) => vm.runInNewContext(code, Object.assign({}, {
        session: h.session, mpv: h.mpv, Math, Date, Number, JSON, String, qsTr: t => t,
        Audiobooks: { resolveRecordingKey: () => "", localFiles: () => h.local || [] },
        AudiobookStreams: {
            has: k => k === "s", names: () => names, files: () => h.addresses,
            open: k => calls.push("open " + k), close: k => calls.push("close " + k),
            playing: (k, i) => calls.push("playing " + i)
        },
        Progress: { get: () => h.saved }
    }, more));
    h.addresses = ["http://a/0", "http://a/1", "http://a/2"];
    h.mpv.stopPlayback = () => calls.push("silence");
    for (const name of ["openFor", "loadIndex", "retryPlayback", "rebuildChapters", "playIndex"])
        h.session[name] = (...args) => run(qmlFunction(name))(...args);
    h.connected = key => run(qmlFunction("onReady", 8))(key);
    h.refused = key => run(qmlFunction("onFailed", 8))(key, "Nobody");
    return Object.assign(h, { calls });
}

test("a streamed book connects, then resumes at its saved place", () => {
    const h = streaming();
    h.saved = { resume: { fileIndex: 1, position: 42 } };
    assert.equal(h.session.openFor("s", {}, true), true);
    assert.deepEqual([h.loads, h.calls], [[], ["silence", "open s"]]);
    assert.equal(h.session.chapterModel.map(c => c.label).join(), "1,2,3");
    h.connected("other");
    assert.deepEqual(h.loads, []);
    h.connected("s");
    assert.deepEqual(h.loads, ["http://a/1"]);
    assert.equal(h.mpv.pause, true);
    h.loaded();
    assert.deepEqual(h.seeks, [42]);
    assert.equal(h.calls.at(-1), "playing 1");
});

test("a chapter picked while connecting is the one that plays", () => {
    const h = streaming();
    h.session.openFor("s", {});
    h.session.playIndex(2);
    assert.deepEqual(h.loads, []);
    h.connected("s");
    assert.deepEqual(h.loads, ["http://a/2"]);
    assert.equal(h.mpv.pause, false);
});

test("a stream nobody shares says so, and Retry asks again from the same place", () => {
    const h = streaming([]);                 // its files are not known yet
    h.saved = { resume: { fileIndex: 2, position: 9 } };
    h.session.openFor("s", {});
    h.refused("s");
    assert.equal(h.session.loadError, "Nobody");
    assert.equal(h.session.retryPlayback(), true);
    assert.equal(h.calls.at(-1), "open s");
    h.addresses = h.addresses.map(a => a.replace("/a/", "/b/"));     // the engine came back elsewhere
    h.connected("s");
    assert.deepEqual(h.loads, ["http://b/2"]);
    h.loaded();
    assert.deepEqual(h.seeks, [9]);
});

test("a downloaded copy wins over the stream", () => {
    const h = streaming();
    h.local = ["C:/1.mp3", "C:/2.mp3", "C:/3.mp3"];
    h.session.openFor("s", {});
    assert.deepEqual(h.loads, ["C:/1.mp3"]);
    assert.ok(!h.calls.includes("open s"));
    const later = streaming();
    later.session.openFor("s", {});
    later.connected("s");
    later.session.loadError = "x";
    later.local = h.local;
    later.session.retryPlayback();
    assert.equal(later.loads.at(-1), "C:/1.mp3");
    assert.equal(later.session.streamed, false);
});
