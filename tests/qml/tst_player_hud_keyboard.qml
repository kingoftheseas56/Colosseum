import QtQuick
import QtTest

// PlayerPage itself needs native player types. Mount its actual key handlers,
// control faces and timers around a recording backend, in Main's focus seam.
TestCase {
    id: testCase
    name: "PlayerHudKeyboard"
    when: windowShown
    property string hostSource: ""
    property string reachSource: ""
    property var host: null

    function sourceFor(name) {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/" + name), false)
        request.send()
        verify(request.responseText.length > 0, "Read " + name + " with QML_XHR_ALLOW_FILE_READ=1")
        return request.responseText.replace(/\r\n/g, "\n")
    }
    function section(source, first, last) {
        const start = source.indexOf(first)
        const end = source.indexOf(last, start + first.length)
        verify(start >= 0 && end > start, "Production seam: " + first)
        return source.slice(start, end)
    }
    function block(source, marker, from) {
        const start = source.indexOf(marker, from || 0)
        verify(start >= 0, "Production block: " + marker)
        const opening = source.indexOf("{", start)
        let depth = 1
        for (let i = opening + 1; i < source.length; ++i) {
            if (source[i] === "{") ++depth
            else if (source[i] === "}" && --depth === 0) return source.slice(start, i + 1)
        }
        fail("Unterminated production block: " + marker)
        return ""
    }
    function initTestCase() {
        const main = sourceFor("Main.qml")
        const player = sourceFor("PlayerPage.qml")
        const sources = sourceFor("SourcesSheet.qml")
        hostSource = [
            'pragma ComponentBehavior: Bound',
            'import QtQuick', 'import QtQuick.Window', 'import QtQuick.Controls.Basic', 'import "../../qml"',
            'import "../../qml/PlayerHotkeys.js" as PlayerHotkeys',
            'import "../../qml/SmartPlayPreferences.js" as SmartPlayPreferences',
            'import "../../qml/SystemFocusContainment.js" as FocusContainment',
            'Window { id: win; width: 1280; height: 720',
            'property bool televisionMode: false; property bool playerOpen: false; property bool playerMini: false; property var pendingPlayerOpen: null',
            'property Item shellActivationItem: null',
            'property bool namedCollectionsRouteBypass: false; property var namedCollectionsReturn: null',
            'property alias playerItem: root; property alias hudButton: playPauseButton.keyboardFace',
            'property alias seekButton: seekKeyboard; property alias forwardButton: forwardButton.keyboardFace',
            'property alias opener: opener; property alias sourcePicker: sheet',
            'property alias audioMenu: audioMenu; property alias speedMenu: speedMenu; property alias subtitleMenu: subMenu',
            'property alias fillMenu: fillMenu',
            'property alias shellFocus: keyboardIgnition; property alias otherControl: otherControl',
            'function focusReopenedSurface(reason) { keyboardIgnition.forceActiveFocus(reason) }',
            'Item { id: keyboardIgnition; objectName: "shellKeyboard"; focus: true }',
            'Item { id: otherControl }',
            'KeyboardAction { id: opener; width: 90; height: 40; visible: !win.playerOpen; onTriggered: win.showPlayer() }',
            'KeyboardAction { id: sheet; width: 90; height: 40; property Item focusReturnItem: opener',
            block(sources, 'function startPlayback('),
            'onTriggered: sheet.startPlayback(() => win.showPlayer()) }',
            'QtObject { id: vaultLayer; property bool open: false; property Item item: null }',
            section(main, 'QtObject {\n        id: shellLayerFocus', '    function focusReopenedSurface(reason)'),
            section(main, '    function showPlayer()', '    function closePlayer()'),
            section(main, 'readonly property bool keyboardFocusDead:', '// The secret developer door:'),
            'Item { id: playerLayer; anchors.fill: parent; visible: win.playerOpen; property Item item: root',
            'onVisibleChanged: if (visible) root.forceActiveFocus()',
            'Item { id: root; objectName: "player"; anchors.fill: parent',
            'property bool controlsShown: true; property bool starting: false; property bool errored: false',
            'property bool seeking: false; property bool pipMode: false; property bool touchLocked: false',
            'property bool fileReady: true; property bool recoveryResumePending: false',
            'property bool videoTransformAvailable: true; property bool nativeVideoPresenting: false; property int fillModeIndex: 0',
            'property bool streamRouteRestorePending: false; property bool streamRouteRestoreLoadPending: false',
            'property bool smartPickLoading: false; property bool resumeChoiceOpen: false; property bool shortcutsOpen: false',
            'property bool closeConfirmOpen: false; property bool liveGuideOpen: false; property bool dvrPanelOpen: false',
            'property bool overflowOpen: false; property bool browserOpen: false; property bool touchOptionsOpen: false',
            'property bool spaceHoldFired: false; property real spaceBaseSpeed: 1',
            'property real seekTargetSec: -1; property real recoveryPositionSec: -1',
            'property real lastSeek: -1; property int seekCount: 0; property alias paused: mpv.pause',
            'property alias volume: mpv.volume; property alias seekSeconds: playerSettings.seekStepSeconds',
            'property alias speed: mpv.speed; property int lastSeekDelta: 0; property int exitCount: 0',
            'property bool sleepTimerActive: false; property string sleepTimerMode: ""; property string smartPlayQuality: "1080p"',
            section(player, 'readonly property var speedChoices:', '    signal backRequested()'),
            'property string mediaLocalPath: ""',
            'readonly property real chromeVisibleWidth: width; readonly property real chromeVisibleHeight: height',
            'readonly property int seekForwardSeconds: seekSeconds; readonly property int seekBackSeconds: seekSeconds',
            'signal backRequested(); onBackRequested: { exitCount++; win.playerOpen = false }',
            'QtObject { id: mpv; property bool pause: false; property real position: 120; property real duration: 600;',
            'property real volume: 50; property real speed: 1; property bool mute: false;',
            'property real panscan: 0; property real videoZoom: 0; property string videoAspect: "";',
            'function seekExact(sec) { root.lastSeek = sec; root.seekCount++ }',
            'function seekStep(delta) { root.lastSeekDelta = delta; root.seekCount++ } }',
            'QtObject { id: playerSettings; property int seekStepSeconds: 30 }',
            'QtObject { id: watchPartyMenu; property bool panelOpen: false }',
            'QtObject { id: subStyleBar; property bool open: false }',
            'Theme { id: theme }',
            'function activityDiscontinuity(target) {}',
            'function displayPosition() { return mpv.position }',
            'function replayEndedPlayback() { return false }',
            'function requestAudioPlayback() {}',
            'function refreshSmartPlayQuality() {}',
            'function sleepTimerLabel() { return "" }',
            'function sleepPresetSelected(preset) { return false }',
            'function setSleepTimer(preset) { sleepTimerActive = true }',
            'function cancelSleepTimer() { sleepTimerActive = false }',
            section(player, 'readonly property bool tvPlayer:', '    // ── lanista test bridge'),
            player.split('\n').find(line => line.includes('readonly property bool anyMenuOpen:')),
            ...['currentKeyboardFocusItem', 'restoreKeyboardFocus', 'clamp', 'seekTo', 'seekStep',
                'requestUserSeekTo', 'requestUserSeekStep', 'togglePlayPause', 'adjustVolume', 'adjustVolumeTo',
                'closeMenus', 'requestEscape', 'wakeChrome', 'focusTvPlayPause', 'seekTvStep', 'handleTvKey',
                'handlePlayerHotkey', 'runHotkeyAction', 'applyFill'].map(name => block(player, 'function ' + name + '(')),
            section(player, 'Timer {\n        id: seekSettleGuard', '    Timer {\n        id: upNextTimer'),
            section(player, 'Keys.onPressed: function(event) {\n        if (root.handleTvKey', '    // Branded buffering face'),
            section(player, 'Rectangle {\n        id: chrome', '        // Harbor-parity top overlay'),
            block(player, 'KeyboardSpatialNavigator { id: hudSpatial'),
            block(player, 'KeyboardSpatialNavigator { id: topSpatial'),
            'Item { id: playerTopScrim; width: parent.width; height: 80 }',
            'Item { id: bottomDock; anchors.bottom: parent.bottom; width: parent.width; height: 118',
            'Item { x: 100; y: 8; width: parent.width - 200; height: 24',
            block(player, 'Item {\n                        id: seekKeyboard'),
            '}',
            'Row { x: parent.width / 2 - 80; y: 60; height: 48; spacing: 8',
            'RoundButton { icon: "seekBack"; onClicked: root.requestUserSeekStep(-root.seekBackSeconds) }',
            'RoundButton { id: playPauseButton; icon: mpv.pause ? "play" : "pause"; onClicked: root.togglePlayPause() }',
            'RoundButton { id: forwardButton; icon: "seekForward"; onClicked: root.requestUserSeekStep(root.seekForwardSeconds) }',
            'AudioMenu { id: audioMenu; anchors.verticalCenter: parent.verticalCenter; overlayParent: chrome; delegateModel: [{ id: "one" }, { id: "two" }];',
            'onTrackPicked: trackId => selectedId = trackId',
            'onToggleRequested: (wasOpen) => { root.closeMenus(); panelOpen = !wasOpen; root.wakeChrome() } }',
            'SubtitleMenu { id: subMenu; anchors.verticalCenter: parent.verticalCenter; overlayParent: chrome; panelWidth: 760; panelHeight: 520;',
            'touchInput: win.televisionMode; delegateModel: Array.from({length: 10}, (_, i) => ({id: "sub" + i, lang: "en"}));',
            'onTrackPicked: trackId => selectedId = trackId',
            'onToggleRequested: (wasOpen) => { root.closeMenus(); panelOpen = !wasOpen; root.wakeChrome() } }',
            'SpeedMenuButton { id: speedMenu; anchors.verticalCenter: parent.verticalCenter }',
            'FillMenuButton { id: fillMenu }',
            '} } }',
            block(player, 'component RoundButton:'),
            block(player, 'component SpeedMenuButton:'),
            block(player, 'component FillMenuButton:'),
            '} } }'
        ].join('\n')
        const top = block(player, 'Item {\n            id: playerTopScrim')
        const dock = block(player, 'Rectangle {\n            id: bottomDockLayer')
            .replace('icon: "seekForward"', 'id: forwardButton; icon: "seekForward"')
        const backend = [
            'property bool desktopWindowControls: false; property bool shellWindowed: true',
            'property bool tight: false; property bool barTiny: false; property bool barSnug: false',
            'property string mediaTitle: "Fixture"; property string mediaSubtitle: "Episode"; property string mediaId: "tt01"',
            'property string nowClock: ""; property string stateLineText: ""; property string endsAtClock: ""',
            'property bool hasEpisodeList: true; property bool subsFailed: false; function playingReleaseName() { return "" }',
            'property bool touchPlayback: true; property bool showRemaining: false; property bool seekSettling: false',
            'property string hoverThumbUrl: ""; property real seekPreview: 0; property var skipSegments: []',
            'property var streamCandidates: [1, 2]; property var audioRows: [{id: "one"}, {id: "two"}]',
            'property var subRows: [{id: "sub0"}, {id: "sub1"}]; property var subtitleSearchMeta: ({type: "movie", imdbId: ""})',
            'property string audioChipValue: ""; property string subsChipValue: ""; property bool subsLoading: false',
            'property bool subtitleDelayAvailable: true; property var nativeVideoHost: null; property var watchPartySource: ({})',
            'function currentStreamCandidate() { return null } function hasAdjacentEpisode(d) { return true }',
            'function currentCastUrl() { return "fixture" } function downloadIcon() { return "download" }',
            'function downloadActionLabel() { return "Download" } function subtitleAutoStatusText() { return "" }',
            'function seekFraction() { return 0.2 } function fmtTime(s) { return String(s) }',
            'function chapterHoverLabel(s) { return "" } function volumeFraction() { return mpv.volume / 100 }',
            'property string subStreamId: ""; property bool watchPartySourceMatchesRoom: false',
        ].join('\n')
        reachSource = hostSource.replace(section(hostSource, 'Item { id: playerTopScrim;', 'component RoundButton:'), [
            'property alias topItems: topSpatial; property alias dockItems: hudSpatial',
            top.replace(/\btight\b/g, 'root.tight'), dock.replace(/\btight\b/g, 'root.tight'),
            '}', block(player, 'component VolumeControl:'), '\n'
        ].join('\n')).replace('QtObject { id: watchPartyMenu; property bool panelOpen: false }', backend)
            .replace('property real panscan: 0;', 'property var audioTracks: [1, 2]; property string audioTrack: "one"; property string subtitleTrack: ""; property real audioDelay: 0; property real subDelay: 0; property real panscan: 0;')
    }
    function init() {
        host = Qt.createQmlObject(hostSource, testCase, Qt.resolvedUrl("PlayerHudProductionExtract.qml"))
        host.showFullScreen()
        host.requestActivate()
        tryCompare(host, "active", true)
        wait(0)
    }
    function cleanup() {
        if (!host) return
        host.close()
        host.destroy()
        host = null
    }
    function openPlayer(tv) {
        host.televisionMode = tv
        host.opener.forceActiveFocus(Qt.TabFocusReason)
        tryVerify(() => host.activeFocusItem === host.opener)
        keyClick(Qt.Key_Return)
        tryCompare(host, "playerOpen", true)
        tryCompare(host, "activeFocusItem", host.playerItem)
    }
    function hideHud() {
        host.playerItem.controlsShown = false
        tryCompare(host, "activeFocusItem", host.playerItem)
    }
    function test_hiddenHudReturnsFocusToPlayer() {
        openPlayer(false)
        tryVerify(() => host.hudButton.visible)
        host.hudButton.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(host, "activeFocusItem", host.hudButton)
        hideHud()
        keyClick(Qt.Key_Space)
        compare(host.playerItem.paused, true)
    }
    function test_closingPlayerReturnsFocusToShell() {
        openPlayer(false)
        host.playerOpen = false
        tryCompare(host, "activeFocusItem", host.shellFocus)
    }
    function test_deferredRecoveryPreservesNewFocus() {
        openPlayer(false)
        tryVerify(() => host.hudButton.visible)
        host.hudButton.forceActiveFocus(Qt.TabFocusReason)
        host.playerItem.controlsShown = false
        host.otherControl.forceActiveFocus(Qt.PopupFocusReason)
        wait(0)
        compare(host.activeFocusItem, host.otherControl)
    }
    function test_desktop_shortcuts() {
        openPlayer(false)
        const p = host.playerItem
        hideHud()
        keyClick(Qt.Key_F) // Bare F is unbound; the desktop HUD still wakes on key input.
        compare(p.controlsShown, true)
        compare(p.paused, false)
        compare(p.seekCount, 0)
        keyClick(Qt.Key_Space)
        compare(p.paused, true)
        keyClick(Qt.Key_Left)
        compare(p.lastSeekDelta, -30)
        keyClick(Qt.Key_Right, Qt.ShiftModifier)
        compare(p.lastSeekDelta, 30)
        keyClick(Qt.Key_Up)
        compare(p.volume, 55)
        keyClick(Qt.Key_Down, Qt.ShiftModifier)
        compare(p.volume, 54)
        keyClick(Qt.Key_Up, Qt.ShiftModifier)
        compare(p.volume, 55)
        keyClick(Qt.Key_Down)
        compare(p.volume, 50)
        keyClick(Qt.Key_Escape)
        compare(p.exitCount, 1, "Desktop Escape still exits directly from the visible HUD")
    }
    function test_tv_hidden_arrows_seek_by_setting_and_repeat() {
        openPlayer(true)
        hideHud()
        const p = host.playerItem
        keyClick(Qt.Key_Left)
        compare(p.lastSeek, 90)
        p.seekSeconds = 5
        keyClick(Qt.Key_Right)
        compare(p.lastSeek, 95)
        // Qt Quick Test cannot set QKeyEvent::isAutoRepeat; feed repeats into the same press handler.
        const repeat = { key: Qt.Key_Right, modifiers: Qt.NoModifier, isAutoRepeat: true }
        verify(p.handleTvKey(repeat))
        verify(p.handleTvKey(repeat))
        compare(p.lastSeek, 105, "Each repeat advances even when the backend position hasn't updated")
        compare(p.seekCount, 4)
        compare(p.controlsShown, false)
        compare(host.activeFocusItem, p)
    }
    function test_tv_hidden_ok_data() {
        return [ {tag: "select", key: Qt.Key_Select}, {tag: "enter", key: Qt.Key_Enter}, {tag: "return", key: Qt.Key_Return} ]
    }
    function test_tv_hidden_ok(data) {
        openPlayer(true)
        hideHud()
        keyClick(data.key)
        compare(host.playerItem.paused, true)
        compare(host.playerItem.controlsShown, true)
        tryCompare(host, "activeFocusItem", host.hudButton)
        keyClick(data.key)
        compare(host.playerItem.paused, false, "Visible OK presses the focused play/pause face")
    }
    function test_tv_visible_arrows_and_seek_bar_data() {
        return [ {tag: "up", key: Qt.Key_Up}, {tag: "down", key: Qt.Key_Down} ]
    }
    function test_tv_visible_arrows_and_seek_bar(data) {
        openPlayer(true)
        hideHud()
        keyClick(data.key)
        tryCompare(host, "activeFocusItem", host.hudButton)
        compare(host.playerItem.volume, 50)
        keyClick(Qt.Key_Right)
        focusIs(host.forwardButton)
        compare(host.playerItem.seekCount, 0)
        keyClick(Qt.Key_Left)
        focusIs(host.hudButton)
        keyClick(Qt.Key_Up)
        focusIs(host.seekButton)
        keyClick(Qt.Key_Select)
        keyClick(Qt.Key_Right)
        compare(host.playerItem.lastSeek, 150)
        focusIs(host.seekButton)
        keyClick(Qt.Key_Down)
        focusIs(host.hudButton)
    }
    function focusIs(item) {
        verify(host.activeFocusItem === item, "Focus is " + host.activeFocusItem + " " + host.activeFocusItem?.accessibleName + "; wanted " + item)
    }
    function test_tv_panel_back_returns_to_button() {
        openPlayer(true)
        hideHud()
        keyClick(Qt.Key_Up)
        tryCompare(host, "activeFocusItem", host.hudButton)
        for (let i = 0; i < 4; ++i) keyClick(Qt.Key_Right)
        const button = host.activeFocusItem
        compare(button.accessibleName, "Speed & sleep")
        keyClick(Qt.Key_Select)
        compare(host.speedMenu.panelOpen, true)
        tryVerify(() => host.activeFocusItem !== button && host.activeFocusItem !== host.playerItem)
        compare(host.activeFocusItem.accessibleName, "Normal")
        keyClick(Qt.Key_Down)
        verify(host.activeFocusItem.accessibleName !== "Normal")
        keyClick(Qt.Key_Select)
        verify(host.playerItem.speed !== 1)
        tryCompare(host, "activeFocusItem", button)
        host.playerItem.speed = 1 // Start the sleep leg across from a minute preset.
        keyClick(Qt.Key_Select)
        tryVerify(() => host.activeFocusItem !== button)
        keyClick(Qt.Key_Right)
        verify(host.activeFocusItem.accessibleName.endsWith("min"), "Right moves into the sleep choices")
        keyClick(Qt.Key_Select)
        compare(host.playerItem.sleepTimerActive, true)
        tryCompare(host, "activeFocusItem", button)
        keyClick(Qt.Key_Select)
        tryVerify(() => host.activeFocusItem !== button)
        keyClick(Qt.Key_Right)
        let step = 0
        for (let i = 0; i < 12 && !step; ++i) {
            keyClick(Qt.Key_Down)
            const label = host.activeFocusItem?.accessibleName || ""
            if (/^\d+s$/.test(label)) step = parseInt(label)
        }
        verify(step > 0, "Skip step settings are reachable from sleep choices")
        host.playerItem.seekSeconds = step === 5 ? 30 : 5
        keyClick(Qt.Key_Select)
        compare(host.playerItem.seekSeconds, step)
        keyClick(Qt.Key_Back)
        compare(host.speedMenu.panelOpen, false)
        tryCompare(host, "activeFocusItem", button)
        compare(host.playerItem.controlsShown, true)
        compare(host.playerItem.exitCount, 0)
    }
    function test_tv_track_and_fill_panels_data() {
        return [ {tag: "audio", arrows: 2, menu: "audioMenu"},
                 {tag: "subtitles", arrows: 3, menu: "subtitleMenu"},
                 {tag: "fill", arrows: 5, menu: "fillMenu"} ]
    }
    function test_tv_track_and_fill_panels(data) {
        openPlayer(true)
        hideHud()
        keyClick(Qt.Key_Down)
        tryCompare(host, "activeFocusItem", host.hudButton)
        for (let i = 0; i < data.arrows; ++i) keyClick(Qt.Key_Right)
        const button = host.activeFocusItem
        keyClick(Qt.Key_Select)
        const menu = host[data.menu]
        compare(menu.panelOpen, true)
        if (data.tag === "audio") tryVerify(() => host.activeFocusItem?.index === 0)
        else tryVerify(() => host.activeFocusItem && host.activeFocusItem !== button && host.activeFocusItem !== host.playerItem)
        const first = host.activeFocusItem
        if (data.tag === "fill") {
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Select)
            compare(host.playerItem.fillModeIndex, 1)
        } else {
            keyClick(data.tag === "subtitles" ? Qt.Key_Right : Qt.Key_Down)
            if (data.tag === "audio") {
                tryVerify(() => host.activeFocusItem?.index === 1)
                keyClick(Qt.Key_Select)
                compare(menu.selectedId, "two")
            } else {
                verify(host.activeFocusItem !== first, "Right navigates the subtitle panel header")
                function list() {
                    for (let item = host.activeFocusItem; item; item = item.parent)
                        if (item instanceof ListView && item.count === 10) return item
                    return null
                }
                for (let i = 0; i < 8 && !list(); ++i) keyClick(Qt.Key_Down)
                verify(list(), "Arrows enter the populated subtitle list")
                compare(list().currentIndex, 0)
                for (let i = 1; i < 10; ++i) {
                    keyClick(Qt.Key_Down)
                    compare(list()?.currentIndex, i)
                    verify(list().currentItem.keyboardCurrent, "The TV highlights the current row")
                }
                keyClick(Qt.Key_Select)
                compare(menu.selectedId, "sub9")
            }
            tryCompare(menu, "panelOpen", false)
            tryCompare(host, "activeFocusItem", button)
            keyClick(Qt.Key_Select)
            tryCompare(menu, "panelOpen", true)
            keyClick(Qt.Key_Back)
        }
        compare(menu.panelOpen, false)
        tryCompare(host, "activeFocusItem", button)
        compare(host.playerItem.controlsShown, true)
    }
    function test_tv_hudReach() {
        cleanup()
        host = Qt.createQmlObject(reachSource, testCase, Qt.resolvedUrl("PlayerHudReachFixture.qml"))
        host.show()
        host.requestActivate()
        tryCompare(host, "active", true)
        openPlayer(true)
        hideHud()
        keyClick(Qt.Key_Down)
        tryCompare(host, "activeFocusItem", host.hudButton)
        const p = host.playerItem
        const chrome = p.children.find(item => item.topItems !== undefined)
        verify(chrome)
        const top = chrome.topItems
        const dock = chrome.dockItems
        const candidates = () => [...top.focusableItems(), ...dock.focusableItems()]
        tryCompare(chrome, "opacity", 1)
        tryVerify(() => top.focusableItems().length > 0 && candidates().includes(host.seekButton)
                  && candidates().length >= 17, 5000, "Use the production scrim and both dock rows")
        const stops = candidates()
        const reached = [host.hudButton]
        const arrows = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down]
        for (let i = 0; i < reached.length; ++i) {
            for (const key of arrows) {
                reached[i].forceActiveFocus(Qt.TabFocusReason)
                keyClick(key, Qt.NoModifier, 0)
                const next = host.activeFocusItem
                verify(stops.includes(next), "HUD focus stays on its visible controls")
                if (!reached.includes(next)) reached.push(next)
            }
        }
        const label = i => i.accessibleName || i.Accessible.name || i.objectName || String(i)
        const missed = stops.filter(i => !reached.includes(i)).map(label)
        console.log("HUD_REACH visible=" + stops.length + " reached=" + reached.length + " missed=" + missed.join(", "))
        compare(missed, [])
        keyClick(Qt.Key_Back)
        tryCompare(p, "controlsShown", false)
        keyClick(Qt.Key_Down)
        tryCompare(host, "activeFocusItem", host.hudButton)
        keyClick(Qt.Key_Up)
        tryCompare(host, "activeFocusItem", host.seekButton)
        keyClick(Qt.Key_Right)
        compare(label(host.activeFocusItem), "Show remaining duration")
        keyClick(Qt.Key_Select)
        compare(p.showRemaining, true)
    }
    function test_tv_back_hides_controls_first_then_leaves() {
        openPlayer(true)
        hideHud()
        keyClick(Qt.Key_Down)
        tryCompare(host, "activeFocusItem", host.hudButton)
        keyClick(Qt.Key_Back)
        compare(host.playerOpen, true, "First Back hides controls, not the player")
        compare(host.playerItem.exitCount, 0)
        compare(host.playerItem.controlsShown, false)
        compare(host.activeFocusItem, host.playerItem)
        host.playerItem.requestEscape() // Main's system Back entry point.
        compare(host.playerItem.exitCount, 1)
        tryCompare(host, "activeFocusItem", host.opener)
    }
    function test_tv_source_picker_returns_to_its_opener() {
        host.televisionMode = true
        host.sourcePicker.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Select)
        tryCompare(host, "playerOpen", true)
        hideHud()
        keyClick(Qt.Key_Back)
        tryCompare(host, "playerOpen", false)
        tryCompare(host, "activeFocusItem", host.opener)
    }
    function test_tv_idle_hide_returns_to_video_data() {
        return [{tag: "playing", paused: false, timeout: 3000}, {tag: "paused", paused: true, timeout: 6000}]
    }
    function test_tv_idle_hide_returns_to_video(data) {
        openPlayer(true)
        hideHud()
        host.playerItem.paused = data.paused
        keyClick(Qt.Key_Up)
        tryCompare(host, "activeFocusItem", host.hudButton)
        tryCompare(host.playerItem, "controlsShown", false, data.timeout)
        compare(host.activeFocusItem, host.playerItem)
        keyClick(Qt.Key_Right)
        compare(host.playerItem.lastSeek, 150)
    }
}
