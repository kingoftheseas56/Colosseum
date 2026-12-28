import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

// Headless CI uses embedded playback. Exercise the shell bindings for the native
// child windows too. Both mpv backends fill the host passed to enableNativeVideo.
const source = readFileSync(process.argv[2] || new URL('../qml/Main.qml', import.meta.url), 'utf8');
const container = source.match(/WindowContainer \{[^{}]*window: Window \{\s*id: playerVideoHost/)[0];
const select = source.match(/win\.nativePlayerControlsActive = item\.enableNativeVideo\((.*)\)/)[1];
const binding = name => new vm.Script(container.match(new RegExp('\\b' + name + ': (.*)'))[1]);
const playing = binding('playing');
const geometry = ['visible', 'x', 'y', 'width', 'height'].map(binding);

for (const os of ['linux', 'windows']) {
    test(os + ' native video follows the player from idle to PiP and back', () => {
        const win = {width: 1280, height: 720, nativePlayerControlsAvailable: true,
                     nativePlayerControlsActive: false, playerOpen: false, playerMini: false};
        const playerVideoHost = {};
        const context = vm.createContext({Qt: {platform: {os}}, win, playerVideoHost});
        function bounds() {
            context.playing = playing.runInContext(context);
            return geometry.map(expression => expression.runInContext(context));
        }
        assert.equal(vm.runInContext(select, context), playerVideoHost);
        assert.deepEqual(bounds(), [true, -1, -1, 1, 1]);
        win.playerOpen = true;
        // The embedded fallback must stay unobstructed when the native backend declines.
        assert.deepEqual(bounds(), [true, -1, -1, 1, 1]);
        win.nativePlayerControlsActive = true;
        assert.deepEqual(bounds(), [true, 0, 0, 1280, 720]);
        win.playerMini = true;
        win.playerMiniRect = {x: 836, y: 374, width: 420, height: 236};
        assert.deepEqual(bounds(), [true, 836, 374, 420, 236]);
        win.playerMiniRect = {x: 52, y: 22, width: 420, height: 236};
        assert.deepEqual(bounds(), [true, 52, 22, 420, 236]);
        win.playerMini = false;
        assert.deepEqual(bounds(), [true, 0, 0, 1280, 720]);
        win.playerOpen = false;
        assert.deepEqual(bounds(), [true, -1, -1, 1, 1]);
        win.nativePlayerControlsAvailable = false;
        assert.equal(bounds()[0], false);
    });
}
