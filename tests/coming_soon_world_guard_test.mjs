import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const main = fs.readFileSync(new URL('../qml/Main.qml', import.meta.url), 'utf8');
const body = main.match(/function openWorld\(medium, biblioTab\) \{([\s\S]*?)\n    \}/)[1];
const context = { openModes: { count: 0, append() { throw Error('Unexpected loader creation'); } },
    win: { cancelPendingVinylContinueOpen() {}, guardNamedCollectionsNavigation() { return false; }, cancelCatalogueRoute() {}, feriaComingSoon: true, vinylEnabled: false, ensureFeriaRuntime() { return false; }, openFeriaPage() { throw Error('Unexpected Feria open'); }, parkFeria() {} },
    worldStack: { current: '' }, currentSurface: 'Home',
    setGuiStallContext() { throw Error('Unexpected navigation'); },
    refreshWallpaper() { throw Error('Unexpected wallpaper change'); } };
vm.createContext(context);
vm.runInContext(`function openWorld(medium, biblioTab) { ${body} }`, context);
for (const name of ['Feria', 'Vinyl', 'feria', 'VINYL', ' Feria ', ' vinyl ']) {
    context.openWorld(name);
    assert.equal(context.worldStack.current, '');
    assert.equal(context.currentSurface, 'Home');
}
assert.match(main, /readonly property bool feriaComingSoon: !win\.feriaAvailable .*\|\| !FeriaLiveEnabled/);
assert.match(main, /function ensureFeriaRuntime\(\)/);
assert.match(main, /function openFeriaPage\(\) \{[^}]*\}.*\n\s*if \(!win\.ensureFeriaRuntime\(\)\) return/);
assert.doesNotMatch(main, /ComingNextPreview|ComingNextSection|comingNextLayer|openComingNextPreview/);
assert.doesNotMatch(main, /text: "Coming Next"/);
const topbar = fs.readFileSync(new URL('../qml/TopBar.qml', import.meta.url), 'utf8');
assert.match(topbar, /label: "Feria"\s+visible: !bar\.androidHost && !!bar\.Window\.window\s+&& bar\.Window\.window\.feriaComingSoon === false/);
assert.match(topbar, /readonly property bool qualificationEnabled: \(typeof VinylLiveEnabled !== "undefined" && VinylLiveEnabled/);
assert.match(topbar, /comingSoon: !qualificationEnabled/);
const pill = fs.readFileSync(new URL('../qml/NavigationPill.qml', import.meta.url), 'utf8');
assert.match(pill, /text: "SOON"/);
assert.match(pill, /enabled: !pill.comingSoon/);
console.log('Coming Soon world guard and disabled top tabs PASS');
