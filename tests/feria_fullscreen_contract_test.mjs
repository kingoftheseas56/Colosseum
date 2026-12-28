// Execute the real Main.qml browser fullscreen sync and tab-switch teardown logic.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import test from 'node:test';

const mainSource = readFileSync(new URL('../qml/Main.qml', import.meta.url), 'utf8');
const feriaWorldSource = readFileSync(new URL('../qml/feria/FeriaWorld.qml', import.meta.url), 'utf8');
const hostSource = readFileSync(new URL('../qml/feria/PorticoDiscoveryHostView.qml', import.meta.url), 'utf8');

function extractFn(src, name) {
    const start = src.indexOf('function ' + name + '(');
    assert.notEqual(start, -1, 'missing function ' + name);
    const open = src.indexOf('{', start);
    let depth = 1, end = open + 1;
    for (; depth && end < src.length; ++end) {
        if (src[end] === '{') ++depth;
        if (src[end] === '}') --depth;
    }
    assert.equal(depth, 0);
    return src.slice(start, end);
}

function extractHandler(src, name) {
    const start = src.indexOf(name + ': {');
    assert.notEqual(start, -1, 'missing handler ' + name);
    const open = src.indexOf('{', start);
    let depth = 1, end = open + 1;
    for (; depth && end < src.length; ++end) {
        if (src[end] === '{') ++depth;
        if (src[end] === '}') --depth;
    }
    assert.equal(depth, 0);
    return src.slice(open + 1, end - 1);
}

function makeShell(initialWindowed) {
    const toggles = [];
    const ctx = {
        phonePreviewActive: false,
        vinylVideoFullscreen: false,
        feriaBrowserFullscreen: false,
        feriaBrowserReturnWindowed: null,
        feriaBrowserTargetWindowed: null,
        WindowMode: { shellWindowed: initialWindowed },
        fullscreenTransition: { transitioning: false },
        toggleFullscreenShell() {
            toggles.push(this.WindowMode.shellWindowed ? 'enter-fs' : 'exit-fs');
            this.fullscreenTransition.transitioning = true;
            this.WindowMode.shellWindowed = !this.WindowMode.shellWindowed;
            this.fullscreenTransition.transitioning = false;
            this.syncFeriaBrowserWindowMode();
        }
    };
    ctx.win = ctx;
    runInNewContext(extractFn(mainSource, 'syncFeriaBrowserWindowMode'), ctx);
    const onChangedBody = extractHandler(mainSource, 'onFeriaBrowserFullscreenChanged');
    ctx.setBrowser = (active) => {
        ctx.feriaBrowserFullscreen = active;
        runInNewContext(onChangedBody, ctx);
    };
    ctx.toggles = toggles;
    return ctx;
}

test('cold Feria startup runs only the latest request for this visit and account', () => {
    function start() {
        const calls = [];
        const ctx = {
            calls, win: {openYourFeriaPage: tab => calls.push('account-' + tab)},
            open: true, opening: true, awaitingBrowser: false, unavailable: false, covered: false, waitingForFeria: null,
            accountCenter: {visible: false}, FeriaAccount: {browserGeneration: 42},
            item: {launchShortcuts: true, requestBrowser: action => calls.push(action)},
            feriaSessionDeck: {item: {}}
        };
        runInNewContext(['deferFeriaAction', 'finishFeriaOpening'].map(k => extractFn(mainSource, k)).join('\n'), ctx);
        return ctx;
    }
    const ctx = start();
    for (const action of ['startup', 'private', 'window', 'tab', 'restore']) {
        const browser = start();
        browser.awaitingBrowser = true;
        browser.item.launchShortcuts = false;
        browser.item.requestBrowser = which => {
            browser.calls.push(which);
            browser.awaitingBrowser = which === 'window';
            return true;
        };
        browser.deferFeriaAction('startup');
        if (action !== 'startup') browser.deferFeriaAction(action);
        browser.opening = false;
        browser.finishFeriaOpening();
        browser.finishFeriaOpening();
        assert.deepEqual(browser.calls, [action]);
        assert.equal(browser.open, action !== 'window');
    }
    const changed = start();
    changed.awaitingBrowser = true;
    changed.deferFeriaAction('startup');
    changed.FeriaAccount.browserGeneration++;
    changed.opening = false;
    changed.finishFeriaOpening();
    assert.equal(changed.open, false);
    assert.deepEqual(changed.calls, []);
    const warm = start();
    const tasks = new Set();
    warm.awaitingBrowser = true;
    warm.opening = false;
    warm.Qt = {callLater: task => tasks.add(task)};
    warm.deferFeriaAction('startup');
    warm.deferFeriaAction('private');
    warm.covered = true;
    for (const task of tasks) task();
    assert.equal(warm.open, false);
    assert.deepEqual(warm.calls, []);
    const disabled = start();
    disabled.awaitingBrowser = true;
    disabled.FeriaAccount = null;
    disabled.deferFeriaAction('startup');
    assert.equal(disabled.launchFailed, true);
    assert.equal(disabled.waitingForFeria, null);
    ctx.deferFeriaAction('tab');
    ctx.finishFeriaOpening();
    assert.deepEqual(ctx.calls, []);
    ctx.deferFeriaAction('private');
    ctx.opening = false;
    ctx.finishFeriaOpening();
    ctx.finishFeriaOpening();
    assert.deepEqual(ctx.calls, ['private']);
    for (const cancel of [
        s => { s.open = false; }, s => { s.covered = true; },
        s => { s.FeriaAccount.browserGeneration++; }, s => { s.item.launchShortcuts = false; },
        s => { s.win.applicationQuitPending = true; }, s => { s.feriaSessionDeck.item = null; }
    ]) {
        const s = start();
        s.deferFeriaAction('window');
        cancel(s);
        s.opening = false;
        s.finishFeriaOpening();
        assert.deepEqual(s.calls, []);
        assert.equal(s.waitingForFeria, null);
    }
    for (const stay of [true, false]) {
        const s = start();
        s.covered = s.accountCenter.visible = true;
        s.deferFeriaAction('account', 'history');
        s.accountCenter.visible = stay;
        s.opening = false;
        s.finishFeriaOpening();
        assert.deepEqual(s.calls, stay ? ['account-history'] : []);
    }
});

test('windowed start enters fullscreen once and restores windowed on leave', () => {
    const s = makeShell(true);
    s.setBrowser(true);
    assert.equal(s.WindowMode.shellWindowed, false);
    assert.equal(s.feriaBrowserReturnWindowed, true);
    assert.equal(s.feriaBrowserTargetWindowed, null);
    assert.deepEqual(s.toggles, ['enter-fs']);

    s.setBrowser(false);
    assert.equal(s.WindowMode.shellWindowed, true);
    assert.equal(s.feriaBrowserReturnWindowed, null);
    assert.equal(s.feriaBrowserTargetWindowed, null);
    assert.deepEqual(s.toggles, ['enter-fs', 'exit-fs']);
});

test('already-fullscreen start does not toggle on enter or leave', () => {
    const s = makeShell(false);
    s.setBrowser(true);
    assert.equal(s.WindowMode.shellWindowed, false);
    assert.equal(s.feriaBrowserReturnWindowed, false);
    assert.deepEqual(s.toggles, []);

    s.setBrowser(false);
    assert.equal(s.WindowMode.shellWindowed, false);
    assert.equal(s.feriaBrowserReturnWindowed, null);
    assert.deepEqual(s.toggles, []);
});

test('manual F11 while browsing is not fought by the sync helper', () => {
    const s = makeShell(true);
    s.setBrowser(true);
    assert.equal(s.WindowMode.shellWindowed, false);
    assert.equal(s.feriaBrowserTargetWindowed, null);

    // Simulate user pressing F11 back to windowed while browsing.
    s.WindowMode.shellWindowed = true;
    s.syncFeriaBrowserWindowMode();
    assert.equal(s.WindowMode.shellWindowed, true);
    assert.deepEqual(s.toggles, ['enter-fs']);

    // Leaving browser sees it is already back at the saved windowed state.
    s.setBrowser(false);
    assert.equal(s.WindowMode.shellWindowed, true);
    assert.equal(s.feriaBrowserReturnWindowed, null);
    assert.deepEqual(s.toggles, ['enter-fs']);
});

test('leaving browser into Vinyl video fullscreen yields ownership without exit flicker', () => {
    const s = makeShell(true);
    s.setBrowser(true);
    assert.equal(s.WindowMode.shellWindowed, false);
    s.vinylVideoFullscreen = true;
    s.setBrowser(false);
    assert.equal(s.WindowMode.shellWindowed, false);
    assert.equal(s.feriaBrowserReturnWindowed, null);
    assert.equal(s.feriaBrowserTargetWindowed, null);
    assert.deepEqual(s.toggles, ['enter-fs']);
});

test('tab switch between two browser sessions keeps feriaLayer open', () => {
    const teardown = extractFn(mainSource, 'teardownSession');
    const makeTeardown = (incomingKind) => {
        const ctx = {
            feriaLayer: { open: true },
            feriaSessionDeck: { entries: { a: {} }, restoreSession() {} },
            Sessions: {
                activeId: incomingKind ? 'b' : '',
                get(id) { return id === 'b' ? { id: 'b', contentKind: incomingKind } : {}; }
            }
        };
        runInNewContext(teardown, ctx);
        ctx.teardownSession({ id: 'a', contentKind: 'browser' });
        return ctx.feriaLayer.open;
    };
    assert.equal(makeTeardown('browser'), true, 'browser -> browser keeps feriaLayer open');
    assert.equal(makeTeardown('movie'), false, 'browser -> player closes feriaLayer');
    assert.equal(makeTeardown('book'), false, 'browser -> reader closes feriaLayer');
    assert.equal(makeTeardown(''), false, 'browser -> minimize/close-last closes feriaLayer');
});

test('Ctrl+O remains Open Media outside the focused general browser', () => {
    const enabled = mainSource.match(/sequences: openMediaCommand\.sequences\s+enabled: ([^\n]+)/)[1];
    const run = (owns, page, local = true, desktop = false) => runInNewContext(enabled, {
        win: {localMediaAvailable: local, feriaBrowserOwnsShortcuts: owns, feriaDesktopOwnsShortcuts: desktop},
        feriaLayer: {item: page ? {hostApp: page} : null}
    });
    assert.equal(run(false, null), true);
    assert.equal(run(false, 'browser'), true);
    assert.equal(run(true, 'youtube'), true);
    assert.equal(run(true, 'browser'), false);
    assert.equal(run(false, null, false), false);
    assert.equal(run(false, null, true, true), false);
    assert.equal(run(false, 'youtube', true, true), false);
    for (const command of ['openVaultCommand', 'openDownloadsCommand', 'fullscreenCommand']) {
        const gate = mainSource.split('sequences: ' + command + '.sequences')[1].match(/^\s+enabled: ([^\n]+)/)[1];
        const active = desktop => runInNewContext(gate, {
            win: {feriaDesktopOwnsShortcuts: desktop, feriaBrowserOwnsShortcuts: false}
        });
        assert.equal(active(true), false, command);
        assert.equal(active(false), true, command);
    }
    assert.match(hostSource, /sequence: "Ctrl\+O"; enabled: root\.webTab && root\.browserShortcuts; onActivated: root\.openLocalFile\(\)/);
});

test('layer z-order, topbar hiding, full viewport, and sidebar slot contracts hold', () => {
    const feriaZ = Number(mainSource.match(/id:\s*feriaLayer[\s\S]*?z:\s*([\d.]+)/)[1]);
    const deckZ = Number(mainSource.match(/id:\s*feriaSessionDeck[\s\S]*?z:\s*([\d.]+)/)[1]);
    assert.ok(deckZ < feriaZ, `feriaSessionDeck z (${deckZ}) must sit below feriaLayer z (${feriaZ})`);
    assert.match(mainSource, /win\.syncFeriaBrowserWindowMode\(\)/);

    assert.match(feriaWorldSource, /readonly property bool hostFullScreenActive:\s*viewState === "host" && hostView\.fullScreenActive/);
    assert.match(feriaWorldSource, /objectName:\s*"feriaWorldTopBar"[\s\S]*?visible:\s*shell\.sharedAccount && shell\.viewState !== "account" && shell\.viewState !== "host"/);
    assert.doesNotMatch(feriaWorldSource, /id:\s*hostView[\s\S]*?anchors\.topMargin:/);

    const sidebar = hostSource.split('objectName: "feriaSiteSidebarSlot"')[1];
    const panelWidth = sidebar.match(/\n        width:\s*([^\r\n]+)/)[1];
    const panelVisible = sidebar.match(/\n        visible:\s*([^\r\n]+)/)[1];
    function width(webTab, fullScreenActive, showing, maximumWidth = 400) {
        const ctx = { root: { webTab, fullScreenActive }, showing, preferredWidth: 360, maximumWidth };
        ctx.visible = runInNewContext(panelVisible, ctx);
        return runInNewContext(panelWidth, ctx);
    }
    assert.equal(width(false, false, true), 0, 'A provider app keeps the full viewport');
    assert.equal(width(true, true, true), 0, 'Fullscreen playback hides even an open library');
    assert.equal(width(true, false, false), 0, 'A closed library takes no space');
    assert.equal(width(true, false, true), 360);
    assert.equal(width(true, false, true, 260), 260);
    assert.match(hostSource, /objectName:\s*"feriaTopEdgeReveal"[\s\S]*?blocking:\s*false/);
    assert.match(hostSource, /id:\s*browserLoader[\s\S]*?anchors\.fill:\s*browserSlot/);
    const pinned = hostSource.match(/readonly property bool toolbarPinned:\s*([\s\S]*?)\s+readonly property bool toolbarShown/)[1];
    function pins(flags = {}, popupOpen = false, sharing = false) {
        return runInNewContext('Boolean(' + pinned + ')', {
            root: flags, navigationBar: { popupOpen }, browserMenu: {}, privacyDialog: {},
            screenNotice: { shown: sharing }
        });
    }
    assert.equal(pins(), false, 'Provider toolbar may hide');
    assert.equal(pins({ webTab: true }), true);
    assert.equal(pins({ optionsOpen: true }), true);
    assert.equal(pins({}, true), true, 'The address or history popup keeps the toolbar open');
    assert.equal(pins({}, false, true), true, 'Keep the toolbar available for the screen access notice');
    const toolbarSource = readFileSync(new URL('../qml/feria/FeriaBrowserToolbar.qml', import.meta.url), 'utf8');
    assert.match(toolbarSource, /readonly property bool popupOpen:\s*addressOpen \|\| historyPopup\.visible/);
});
test('Feria hides the entire dock in browser fullscreen and restores it on Home', () => {
    const taskbar = mainSource.split(/    Taskbar \{\r?\n        id: taskbar/)[1];
    const expr = taskbar.match(/\n        visible: ([\s\S]*?)\r?\n        enabled: visible/)[1];
    const ctx = { win: {}, universeLayer: {}, feriaLayer: { open: true, item: {} } };
    const visible = () => runInNewContext('Boolean(' + expr + ')', ctx);
    assert.equal(visible(), true);
    ctx.win.feriaBrowserFullscreen = true;
    assert.equal(visible(), false, 'corner hover must never reveal the dock');
    ctx.feriaLayer.item.hostFullScreenActive = true;
    assert.equal(visible(), false);
    ctx.feriaLayer.item.hostFullScreenActive = false;
    assert.equal(visible(), false, 'leaving video fullscreen stays in the browser');
    ctx.win.feriaBrowserFullscreen = false;
    assert.equal(visible(), true);
});
