import assert from 'node:assert/strict';
import fs from 'node:fs';

// Exercise the actual shell dispatch body, not a duplicated navigation rule.
const main = fs.readFileSync(new URL('../qml/Main.qml', import.meta.url), 'utf8');
const body = main.match(/    function handleEscape\(\) \{([\s\S]*?)\n    \}/);
assert.ok(body, 'Main shell escape dispatcher exists');
const dispatch = new Function('win', 'worldStack', 'ShellBackPolicy', 'essentialInstallDialog', body[1]);
let closed = 0;
let calls = 0;
let universeRestored = 0;
let parkedUniverse = false;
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
const dispatchBack = () => dispatch(win, world, policy, {visible:false});
pendingContinue = true;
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
world.current = 'Vinyl'; win.vinylWorld = null;
dispatchBack();
assert.equal(closed, 3, 'Pending world creation remains safe');
console.log('PASS Vinyl shell Back: pending Continue, Song, Album, Library, Universe, other world and pending Loader');
