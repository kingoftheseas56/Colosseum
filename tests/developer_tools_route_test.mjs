import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const qml = name => readFileSync(new URL(`../qml/${name}`, import.meta.url), 'utf8')
    .replace(/\r\n/g, '\n');
const main = qml('Main.qml');
const policy = qml('ShellBackPolicy.js').replace(/^\.pragma library\s*$/m, '');

test('Developer Tools is available from the Windows app tray with the camera off, and uses shell Back', () => {
    let focusRestored = false;
    let guardCalls = 0;
    let switchCalls = 0;
    let switchedTaskbarSession = null;
    let guardedContinuation = null;
    const ctx = vm.createContext({
        taskbar: { open: true, focusPickerButton: () => { focusRestored = true; } },
        developerToolsLayer: { active: false },
        downloadsLayer: { active: true },
        vaultLayer: { active: false },
        extensionsLayer: { active: false },
        updateLayer: { active: false },
        historyStatsLayer: { active: false },
        syncCenterLayer: { active: false },
        shellInputMethod: { visible: false },
        essentialInstallDialog: { visible: false },
        dlnaSharePopup: { available: false },
        Qt: { callLater: callback => callback() },
        desktopPickerUtilities: true,
        dockScreenshot: null,
        bookRouteGeneration: 0,
        qsTr: text => text,
        cancelCatalogueRoute() {},
        guardNamedCollectionsNavigation: continuation => {
            ++guardCalls;
            guardedContinuation = continuation;
            return false;
        },
        parkFeria() {},
        shellEscapeState: () => ({
            developerToolsActive: ctx.developerToolsLayer.active,
            taskbarOpen: ctx.taskbar.open
        })
    });
    ctx.win = ctx;
    vm.runInContext(policy + '\nvar ShellBackPolicy = { actionFor };', ctx);
    for (const name of ['openDeveloperToolsPage', 'closeDeveloperToolsPage', 'handleEscape']) {
        const fn = new RegExp(`^    function ${name}\\(\\)\\s*\\{[\\s\\S]*?^    \\}`, 'm').exec(main);
        assert.ok(fn, `Missing Main route ${name}`);
        vm.runInContext(fn[0], ctx);
    }

    const trayBinding = /^        pickerUtilityShortcuts: ([\s\S]*?)^        pickerReducedMotion:/m.exec(main);
    assert.ok(trayBinding, 'Missing app tray shortcuts');
    vm.runInContext(`function shortcuts() { return (${trayBinding[1]}); }`, ctx);
    const developerShortcut = () => ctx.shortcuts().find(item => item.key === 'developerTools');

    assert.equal(developerShortcut(), undefined);
    ctx.openDeveloperToolsPage();
    assert.equal(ctx.developerToolsLayer.active, false);
    assert.equal(ctx.downloadsLayer.active, true);

    ctx.dockScreenshot = { showOnDock: false };
    const shortcut = developerShortcut();
    assert.ok(shortcut?.available && shortcut.utility);
    shortcut.run();
    assert.equal(ctx.developerToolsLayer.active, true);
    assert.equal(ctx.downloadsLayer.active, false);
    assert.equal(ctx.taskbar.open, false);
    assert.equal(ctx.dockScreenshot.showOnDock, false);

    ctx.handleEscape();
    assert.equal(ctx.developerToolsLayer.active, false);
    assert.equal(focusRestored, true);

    shortcut.run();
    assert.equal(ctx.developerToolsLayer.active, true);
    let picked = null;
    ctx.openDockPick = (medium, entry, state) => {
        assert.equal(ctx.developerToolsLayer.active, false, 'Tools has yielded before opening the detail');
        picked = [medium, entry, state];
    };
    const pickerHandler = /^        onPickerPickRequested: \(medium, entry, returnState\) => \{([\s\S]*?)^        \}/m.exec(main);
    assert.ok(pickerHandler, 'Missing Main picker handler');
    vm.runInContext(`function pick(medium, entry, returnState) { ${pickerHandler[1]} }`, ctx);
    const entry = { title: 'A film' };
    const returnState = { medium: 'movies' };
    ctx.pick('movies', entry, returnState);
    assert.deepEqual(picked, ['movies', entry, returnState]);

    shortcut.run();
    const sessionHandler = /^        onSwitchRequested: \(id\) => \{([\s\S]*?)^        \}/m.exec(main);
    assert.ok(sessionHandler, 'Missing Main session handler');
    ctx.Sessions = { switchTo: id => {
        assert.equal(ctx.developerToolsLayer.active, false, 'Tools has yielded before restoring the session');
        assert.equal(id, 'existing-session');
        ++switchCalls;
    }};
    ctx.switchTaskbarSession = id => {
        assert.equal(ctx.developerToolsLayer.active, false, 'Tools closes before the taskbar session is restored');
        switchedTaskbarSession = id;
        ctx.Sessions.switchTo(id);
    };
    vm.runInContext(`function restoreSession(id) { ${sessionHandler[1]} }`, ctx);
    const guardsBeforeRestore = guardCalls;
    ctx.restoreSession('existing-session');
    assert.equal(guardCalls, guardsBeforeRestore + 1, 'The existing collection guard runs once');
    assert.equal(switchCalls, 1);
    assert.equal(switchedTaskbarSession, 'existing-session');

    ctx.developerToolsLayer.active = true;
    ctx.guardNamedCollectionsNavigation = continuation => {
        ++guardCalls;
        guardedContinuation = continuation;
        return true;
    };
    ctx.restoreSession('cancelled-session');
    assert.equal(guardCalls, guardsBeforeRestore + 2);
    assert.equal(ctx.developerToolsLayer.active, true, 'Cancellation leaves Developer Tools open');
    assert.equal(switchCalls, 1, 'Cancellation never switches the taskbar session');
    assert.equal(switchedTaskbarSession, 'existing-session');
    assert.equal(typeof guardedContinuation, 'function');
});
