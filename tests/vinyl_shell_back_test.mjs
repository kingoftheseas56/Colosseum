import assert from 'node:assert/strict';
import fs from 'node:fs';

// Exercise the actual shell dispatch body, not a duplicated navigation rule.
const main = fs.readFileSync(new URL('../qml/Main.qml', import.meta.url), 'utf8');
const body = main.match(/    function handleShellBack\(keyboardBack\) \{([\s\S]*?)\n    \}/);
assert.ok(body, 'Main shell escape dispatcher exists');
const dispatch = new Function('win', 'worldStack', 'ShellBackPolicy', 'essentialInstallDialog',
    'theatreRemoval', 'universeTrailer', 'keyboardBack', 'worldRepeater', 'homeUniverses', 'songVisit', body[1]);
let closed = 0;
let calls = 0;
let universeRestored = 0;
let parkedUniverse = false;
let removalClosed = 0;
let trailerClosed = 0;
const theatreRemoval = {
    shown: false,
    closeRequested() {
        this.shown = false;
        removalClosed++;
    }
};
const universeTrailer = { active: false };
const songVisit = { visible: false };
const vinyl = {
    page: 'song',
    goBack() {
        calls++;
        if (this.page === 'song') this.page = 'album';
        else if (this.page === 'album') this.page = 'library';
        else return false;
        return true;
    }
};
let pendingContinue = false;
const win = {
    vinylWorld: vinyl,
    shellEscapeState: () => ({}),
    cancelCatalogueRoute() {},
    closeUniverseTrailer() {
        universeTrailer.active = false;
        trailerClosed++;
    },
    cancelPendingVinylContinueOpen() {
        const canceled = pendingContinue;
        pendingContinue = false;
        return canceled;
    },
    restoreUniverseFromVinyl() {
        if (!parkedUniverse) return false;
        parkedUniverse = false;
        universeRestored++;
        return true;
    },
    closeWorld: () => closed++
};
const world = { current: 'Vinyl' };
const policy = { actionFor: () => 'world' };
const dispatchBack = () => dispatch(win, world, policy, { visible: false }, theatreRemoval, universeTrailer,
    true, { count: 0, itemAt: () => null }, { keyboardRouteFromTop: false, returnToKeyboardTabs: () => false }, songVisit);
theatreRemoval.shown = true;
universeTrailer.active = true;
pendingContinue = true;
dispatchBack();
assert.equal(removalClosed, 1, 'Back dismisses the open Theatre removal dialog');
assert.equal(theatreRemoval.shown, false);
assert.equal(trailerClosed, 0, 'The dialog absorbs Back before the trailer');
assert.equal(pendingContinue, true);
assert.equal(calls, 0);
assert.equal(closed, 0);
dispatchBack();
assert.equal(trailerClosed, 1, 'Back dismisses the active trailer before the Vinyl world');
assert.equal(universeTrailer.active, false);
assert.equal(pendingContinue, true);
assert.equal(calls, 0);
assert.equal(closed, 0);
dispatchBack();
assert.equal(pendingContinue, false);
assert.equal(calls, 0, 'A pending Continue absorbs its Back before the world moves');
dispatchBack();
assert.equal(vinyl.page, 'album'); assert.equal(closed, 0);
dispatchBack();
assert.equal(vinyl.page, 'library'); assert.equal(closed, 0);
parkedUniverse = true;
dispatchBack();
assert.equal(closed, 0); assert.equal(universeRestored, 1); assert.equal(calls, 3);
dispatchBack();
assert.equal(closed, 1); assert.equal(universeRestored, 1); assert.equal(calls, 4);
world.current = 'Biblio';
dispatchBack();
assert.equal(closed, 2); assert.equal(calls, 4, 'Other worlds retain shell navigation');
songVisit.visible = true;
vinyl.page = 'song';
dispatchBack();
assert.equal(vinyl.page, 'album');
assert.equal(closed, 2, 'A song opened over another world gets Back before its host');
songVisit.visible = false;
world.current = 'Vinyl'; win.vinylWorld = null;
dispatchBack();
assert.equal(closed, 3, 'Pending world creation remains safe');
console.log('PASS Vinyl shell Back: removal dialog, trailer, pending Continue, Song, Album, Library, Universe, other world and pending Loader');
