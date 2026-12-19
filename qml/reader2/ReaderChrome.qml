// ReaderChrome.qml — the native glass chrome that floats OVER the paper (the web
// view). It owns the reveal (comic-reader doctrine, MangaReader.qml): the chrome stays
// hidden while you read and returns ONLY when you deliberately reach for it — the
// cursor enters the top/bottom edge band — or on the book-open beat / a double-click.
// A ~300ms Timer ticks it toward sleep after 3s idle; `awake` (= revealState.shown)
// fades the top scrim + TopBar and the bottom scrim + BottomRail in/out. Body movement,
// scroll, and reading keys NEVER wake it — there is NO "move" path into the reducer (that was
// the bug this doctrine fixes). Left/right edge zones turn pages. Keys are handled by
// ReaderShell and never routed here. Pixel contract: the chrome mock
// (.scrim/.topbar/.bottombar/.turn).
//
// This overlay is BRIDGE-FREE: it only emits signals up to ReaderShell, which owns
// the paper + the native stores. That keeps it instantiable headless (chrome smoke).
//
// [Agent 2 (Claude), biblio]
import QtQuick
import QtQuick.Window
import "Reader2Logic.js" as L
import "../audiobook"
import "../" as App

Item {
    id: chrome
    objectName: "readerChrome"

    // ---- inputs from the shell (book metadata + the paper's relocated position) ----
    property bool nativeReaderAvailable: false
    signal nativeReaderRequested()
    property string title: ""
    property string author: ""
    property string chapterLabel: ""
    property int percent: 0
    property int pageInChapter: 0
    property int pagesInChapter: 0
    property var ticks: []
    property bool shellWindowed: false
    property bool returnVisible: false
    property string returnPageLabel: ""

    // ---- left-panel data (Task 8), bound through from ReaderShell ----
    property var tocModel: []
    property int currentTocIndex: -1
    property var bookmarks: []
    property var highlights: []

    // ---- Audio pane data (Task 13), bound through from ReaderShell ----
    property Item paperBackdrop: null
    property var audioSession: null
    property bool audioAttached: false
    property bool ordinaryEpub: false
    property bool audiobookAvailable: false
    property bool audiobookDiscoverable: false
    property bool audioFollowAllowed: true
    property bool audioDetached: false
    property var audioRecordings: []
    property string audioRecordingKey: ""
    property string readAlongJumpOffer: ""
    property string manualSyncPointLabel: ""
    property bool canSaveManualSyncPoint: false
    property bool canJumpToManualSyncPoint: false
    signal audiobookRequested()
    signal findAudiobookRequested()
    signal openAudiobookPlayerRequested()
    property bool canReadAndListen: false
    signal readAndListenToggled()
    signal detachAudioRecordingRequested()
    signal audioRecordingPicked(string key)
    signal readAlongJumpAccepted()
    signal readAlongJumpDismissed()
    signal saveManualSyncPointRequested()
    signal jumpToManualSyncPointRequested()
    property string audioTitle: ""
    property url audioCover: ""
    property string audioMetaLine: ""
    property bool followOn: false
    property bool audioPlaying: false
    property string audioTimeLine: ""
    property real audioProgress: 0
    property real audioDurationSec: 0         // numeric total (s) — for the scrub tooltip's time
    property string audioSpeedLabel: "1.0×"
    property var audioPlaylist: []            // chapter/file labels for the Audio tab's playlist
    property int audioCurrentIndex: -1        // playing row (-1 = not live)
    property string audioPosLabel: ""         // scrub-rail flanks: elapsed / total
    property string audioDurLabel: ""
    property real audioVolume: 1.0            // 0..1 fraction of the mpv 0..100 (shell converts)
    property bool audioMuted: false

    // ---- read-along (Task 6), bound through from ReaderShell ---- DORMANT by default: when
    // readAlongAvailable is false (native engine absent) the scrub preview label + the Return-
    // to-narration chip stay hidden, so the chrome reads byte-for-byte as today.
    property bool readAlongAvailable: false
    readonly property bool desktopReader: Qt.platform.os !== "android" && Qt.platform.os !== "ios"
    readonly property bool cinema: readAlongAvailable && (desktopReader || Qt.platform.os === "android")
    property var narrationPage: ({})
    readonly property var stock: L.narrationStock(narrationPage.paper)
    property string seekNotice: ""
    Timer { id: noticeTimer; interval: 2400; onTriggered: chrome.seekNotice = "" }
    function showSeekNotice(message) {
        seekNotice = message
        noticeTimer.restart()
        wake()
    }
    property string readAlongMode: "sentenceWord"
    property string readAlongEffect: "enlarge"
    property string readAlongColour: "grey"
    property real readAlongWordScale: 1.35
    property bool readAlongPreviewActive: false   // dragging the aligned rail (show the preview)
    property string readAlongPreviewLabel: ""     // "12:34 · Ch 3" (from the controller preview)
    property bool readAlongFollowDetached: false  // user navigated away → offer Return to narration

    // ---- Text Sync status service (Task 7), threaded down to the LeftPanel ---- The native
    // AudioTextAlignmentService is a context property registered in Task 12; today it is
    // absent, so this SELF-RESOLVES to null (the typeof guard never throws) and the LeftPanel
    // Text Sync block stays dormant. A harness overrides `textSync` with a fake; ReaderShell
    // will bind the real one + `bookId` in Task 12. Presentation only — the chrome never
    // calls it. Live narration settings are separate from this legacy job status.
    property var textSync: (typeof AudioTextAlignment !== "undefined") ? AudioTextAlignment : null
    property string bookId: ""

    // ---- left-panel state (owned here; the panel is a pure view over these) ----
    property bool panelOpen: false
    property string activeTab: "contents"

    // ---- appearance panel (Task 10) state + current settings (bound from ReaderShell) ----
    property bool appearanceOpen: false
    property var appearance: ({})

    // ---- search sheet (Task 11) state + data (bound from ReaderShell) ----
    property bool searchOpen: false
    property var searchResults: []
    property int searchCount: 0
    property bool searchCapped: false
    property string searchLastQuery: ""

    // Any of the three overlays open pins the chrome shown; Esc closes whichever is open
    // (ReaderShell's cascade). Search counts too, so Esc dismisses it via closeAnyPanel.
    readonly property bool narrationOpen: narration.visible
    property bool touchStyleOpen: false
    property string touchStyleSection: "all"
    readonly property bool inlineReadAlong: cinema && !!audioLoader.item?.inlineActive
    readonly property bool anyPanelOpen: inlineReadAlong || panelOpen || appearanceOpen || searchOpen || narration.visible || touchStyleOpen
    onTouchStyleOpenChanged: updatePin()
    onCinemaChanged: if (!cinema) touchStyleOpen = false
    // Android: the bars are native windows above the scene; a full-screen sheet lives in the
    // scene, so the bars step aside while one is open. Always false elsewhere.
    readonly property bool sheetCoversBars: Qt.platform.os === "android" && (panelOpen || appearanceOpen || searchOpen || narration.visible)
    // A sheet hides the page on Android, so picking a destination must return to it. The jump
    // runs while the sheet still covers the page; the sheet closes when the reader reports the
    // new location (or after a short fallback). Revealing the WebView in the same beat as the
    // jump loses the jump.
    property bool leavingSheet: false
    function leaveSheetOnPick() {
        if (Qt.platform.os !== "android" || !anyPanelOpen) return
        leavingSheet = true
        leaveSheetTimer.restart()
    }
    function finishLeaveSheet() {
        if (!leavingSheet) return
        leavingSheet = false
        leaveSheetTimer.stop()
        closeAnyPanel()
    }
    Timer { id: leaveSheetTimer; interval: 4000; onTriggered: chrome.finishLeaveSheet() }
    Connections {
        target: chrome
        enabled: chrome.leavingSheet
        function onPercentChanged() { chrome.finishLeaveSheet() }
        function onPageInChapterChanged() { chrome.finishLeaveSheet() }
        function onChapterLabelChanged() { chrome.finishLeaveSheet() }
        function onCurrentTocIndexChanged() { chrome.finishLeaveSheet() }
    }
    // The tap that opens a sheet lands in a bar's native window, which then hides; give the
    // main window focus so the sheet's fields receive keys and the soft keyboard.
    onSheetCoversBarsChanged: if (sheetCoversBars && chrome.Window.window) chrome.Window.window.requestActivate()

    // ---- signals up ----
    signal backRequested()
    signal minimizeRequested()   // window verb: park the book in the taskbar (2026-07-18)
    signal fullscreenRequested()
    signal closeRequested()      // window verb: the X — end the session (player-parity)
    signal searchRequested()
    signal bookmarkRequested()
    signal prevRequested()
    signal nextRequested()
    signal scrubbed(real fraction)
    signal returnRequested()
    // left-panel actions forwarded to ReaderShell (which owns the paper + stores)
    signal tocActivated(string href)
    signal bookmarkActivated(string cfi)
    signal bookmarkDeleted(string id)
    signal highlightActivated(string cfi)
    signal tabSelected(string tab)
    // Audio pane actions (Task 13) forwarded to ReaderShell (which owns the AudiobookSession)
    signal followToggled(bool on)
    signal audioPlayToggled()
    signal audioSpeedCycled()
    signal audioSeekRequested(real fraction)
    signal audioSkipRequested(real seconds)   // HUD transport pill: relative ±seek
    signal audioPrevChapterRequested()        // pill ⏮ / ⏭ — chapter transport
    signal audioNextChapterRequested()
    signal audioChapterPicked(int index)      // Audio-tab playlist row → play that chapter/file
    signal audioVolumeRequested(real fraction) // pill volume rail: 0..1
    signal audioMuteToggled()
    // read-along (Task 6): the gold scrub rail is an aligned timeline now — hover/drag PREVIEWS
    // (no seek), release COMMITS exactly once. ReaderShell routes both (controller when
    // available, a plain seek when dormant). Plus the mode picks + Return to narration.
    signal audioScrubPreviewed(real fraction)  // hover/drag → preview only
    signal audioScrubCommitted(real fraction)  // release → one committed seek
    signal returnToNarrationRequested()        // the chip after a manual navigation detach
    signal readAlongOptionPicked(string key, var value)
    signal readAlongModePicked(string mode)    // forwarded from NarrationSettings
    signal readAlongScaleChanged(real scale)
    // appearance edits forwarded to ReaderShell (which merges + persists + live-applies)
    signal appearanceEdited(string key, var value)
    signal appearanceDefaultRequested()
    signal appearanceResetRequested()
    // search actions forwarded to ReaderShell (which owns paper.search / goTo / clearSearch)
    signal searchSubmitted(string query)
    signal searchResultActivated(string cfi)

    // ---- reveal state (pure reducer in Reader2Logic; `awake` mirrors revealState.shown) ----
    readonly property bool tvReader: chrome.Window.window?.televisionMode === true
    property bool tvControlsEngaged: false
    signal tvBackRequested()
    function focusTvControls() {
        tvControlsEngaged = true
        wake()
        updatePin()
        Qt.callLater(function() { if (chrome.tvControlsEngaged && chrome.awake) topBar.focusBack() })
    }
    function hideTvControls() {
        tvControlsEngaged = false
        setPanelOpen(false)
        toggle()
    }
    function handleTvControls(event, nav, other, direction) {
        if (!tvReader || (event.modifiers & ~Qt.KeypadModifier)) return false
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            if (!event.isAutoRepeat) tvBackRequested()
            return true
        }
        if (!nav.isDirectionalKey(event.key)) return nav.handleTitleArrow(event)
        if (!nav.handle(event) && other && event.key === direction)
            other.focusInSection(other.root, direction, Qt.TabFocusReason)
        return true
    }
    App.KeyboardSpatialNavigator {
        id: topNav
        root: chrome.tvReader ? topBar.surface : null
        televisionModeHost: chrome
        adjacentInRow: true
    }
    App.KeyboardSpatialNavigator {
        id: railNav
        root: chrome.tvReader ? bottomRail.surface : null
        televisionModeHost: chrome
    }
    App.KeyboardSpatialNavigator {
        id: panelNav
        root: !chrome.tvReader ? null : chrome.panelOpen ? leftPanel.surface
            : chrome.appearanceOpen ? appearancePanel.surface : chrome.searchOpen ? searchSheet.surface : null
        televisionModeHost: chrome
        editableVerticalExit: true
    }
    function handleTvPanel(event) {
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            if (!event.isAutoRepeat) tvBackRequested()
            return true
        }
        return panelNav.handleTitleArrow(event)
    }
    property bool awake: false
    property var revealState: ({ shown: false, lastActive: 0, pinned: false, frozen: false })

    // Keyboard navigation deliberately reaches for chrome too. The two entry stops
    // exist only while asleep; entering one reveals the real controls immediately.
    // Closed panels are disabled separately, not merely translated offscreen.
    function ownsFocus(item) {
        for (var p = item; p; p = p.parent)
            if (p === chrome) return true
        return false
    }
    // A mouse or touch press also focuses a chrome control; that must not pin it awake.
    readonly property bool keyboardFocusWithin: {
        var w = chrome.Window.window
        var item = w ? w.activeFocusItem : null
        return ownsFocus(item) && item.pointerFocused !== true
    }
    onKeyboardFocusWithinChanged: updatePin()

    Item {
        activeFocusOnTab: !chrome.awake || activeFocus
        onActiveFocusChanged: if (activeFocus) {
            chrome.wake()
            topBar.focusBack()
        }
    }

    // book-open orientation beat / toggle-from-hidden — show, then let idle reclaim it.
    function wake() { revealState = L.revealReducer(revealState, "wake", Date.now()); awake = revealState.shown }
    // cursor reached the top/bottom edge band → reveal AND freeze while it stays inside.
    function enterBar() { revealState = L.revealReducer(revealState, "enterBar", Date.now()); awake = revealState.shown }
    // cursor left the band → drop the freeze and restart the 3s idle countdown.
    function exitBar() { revealState = L.revealReducer(revealState, "exitBar", Date.now()); awake = revealState.shown }
    function tick() { revealState = L.revealReducer(revealState, "tick", Date.now()); awake = revealState.shown }
    // future panels (Task 8+) pin the chrome shown while open.
    function setPanelOpen(open) {
        revealState = L.revealReducer(revealState, open ? "panelOpen" : "panelClose", Date.now())
        awake = revealState.shown
    }
    // double-click in the reading body toggles the chrome (hide if shown, else show).
    function toggle() { revealState = L.revealReducer(revealState, "toggle", Date.now()); awake = revealState.shown }

    // ---- left panel (Task 8) open/close, and the Contents-icon toggle ----
    // The left (Contents), right (Appearance), and search overlays are MUTUALLY EXCLUSIVE —
    // opening one closes the others (keep it simple, per the task).
    property string panelInvoker: ""
    function openPanelTo(tab, invoker) {
        touchStyleOpen = false
        narration.close()
        appearanceOpen = false; searchOpen = false
        if (invoker) panelInvoker = String(invoker)
        activeTab = tab; panelOpen = true
    }
    function restorePanelFocus() {
        if (panelInvoker === "search") { topBar.focusSearch(); return true }
        if (panelInvoker === "contents") { topBar.focusContents(); return true }
        if (panelInvoker === "appearance") { topBar.focusAppearance(); return true }
        if (panelInvoker === "audioChapter" || panelInvoker === "audioPlaylist") { topBar.focusContents(); return true }
        if (panelInvoker === "audioButton") { topBar.focusAudiobook(); return true }
        topBar.focusContents()
        return true
    }
    function audioKeyboardSeekStep() {
        return audioDurationSec > 0 ? Math.min(0.1, Math.max(0.002, 5.0 / audioDurationSec)) : 0.02
    }
    function keyboardAudioSeek(fraction) {
        var f = Math.max(0, Math.min(1, Number(fraction)))
        audioScrubPreviewed(f)
        if (readAlongAvailable) audioScrubCommitted(f)
    }
    function closePanel(restoreFocus) {
        var wasOpen = panelOpen
        panelOpen = false
        if (wasOpen && restoreFocus !== false) Qt.callLater(chrome.restorePanelFocus)
    }
    // Contents icon: open to Contents; if already open ON Contents, close; if open on
    // another tab, switch to Contents (don't close).
    function handleContents() {
        if (panelOpen && activeTab === "contents") closePanel()
        else openPanelTo("contents", "contents")
    }

    // ---- appearance panel (Task 10) open/close, and the Appearance-icon toggle ----
    function closeAppearance(restoreFocus) {
        var wasOpen = appearanceOpen
        appearanceOpen = false
        if (wasOpen && restoreFocus !== false) Qt.callLater(chrome.restorePanelFocus)
    }
    // Appearance icon: toggle the right panel; opening it closes the left panel + search.
    function handleAppearance() {
        if (appearanceOpen) closeAppearance()
        else { panelInvoker = "appearance"; panelOpen = false; searchOpen = false; appearanceOpen = true }
    }

    // ---- search sheet (Task 11) open/close, and the search-icon toggle ----
    function openSearch() { panelOpen = false; appearanceOpen = false; searchOpen = true }
    function closeSearch(restoreFocus) {
        var wasOpen = searchOpen
        searchOpen = false
        if (wasOpen && restoreFocus !== false) Qt.callLater(chrome.restorePanelFocus)
    }
    // Search icon: toggle the sheet; opening it closes both panels. searchRequested() lets
    // ReaderShell reset the model (and clear any prior search) as the sheet opens.
    function handleSearch() {
        searchRequested()
        if (searchOpen) closeSearch()
        else { panelInvoker = "search"; openSearch() }
    }

    // Esc / a shared close: drop whichever overlay is open.
    function closeAnyPanel() {
        if (inlineReadAlong) { audioLoader.item.closeInline(); return }
        if (touchStyleOpen) { touchStyleOpen = false; return }
        if (narration.visible) { narration.close(); return }
        var hadOpen = panelOpen || appearanceOpen || searchOpen
        panelOpen = false; appearanceOpen = false; searchOpen = false
        if (hadOpen) Qt.callLater(chrome.restorePanelFocus)
    }

    // While EITHER panel is open the chrome is PINNED shown (can't idle-hide); closing the
    // last one unpins and restarts the idle countdown. Both open-state changes route here.
    // Read the RAW open flags (not the derived anyPanelOpen binding, which can lag one beat
    // behind a change signal) so the pin reflects the just-applied state.
    function updatePin() { setPanelOpen(tvControlsEngaged || panelOpen || appearanceOpen || searchOpen || narration.visible || touchStyleOpen || (audioLoader.item && audioLoader.item.interacting) || chrome.keyboardFocusWithin) }
    onPanelOpenChanged: updatePin()
    onAppearanceOpenChanged: updatePin()
    onSearchOpenChanged: updatePin()

    Timer { interval: 300; running: true; repeat: true; onTriggered: chrome.tick() }

    // ---------- 1. center body: NO QML overlay — the paper owns pointer input ----------
    // THE POINTER REWORK (Task 9): there is deliberately NO full-fill MouseArea over the
    // center anymore. The old center-tap `onDoubleClicked: chrome.toggle()` sat OVER the
    // WebEngineView and ate every press/drag, so in-page text selection could never fire.
    // Removing it lets drags reach the paper (the glue's `selection` event flows). The
    // double-click-to-toggle affordance now lives in the glue (paper_glue.js `dblclick`):
    // a double-click on EMPTY space emits `toggleChrome` → ReaderShell → chrome.toggle();
    // a double-click on a word selects it (and opens the menu). The edge page-turn zones
    // (§2, outer ~11%) and the reveal bands (§5, hover-only, no MouseArea) stay — neither
    // covers the central text column where selection happens.

    // ---------- 2. edge page-turn zones (~11% each side) ----------
    // On Android the WebView handles taps itself (paper_glue touchTaps: outer quarters turn
    // the page), so these zones get no native window there and swipes from the edge still
    // reach the book.
    ReaderOverlay {
        overlayActive: Qt.platform.os !== "android"
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * 0.11
        ReaderKeyboardArea {
        id: leftEdge
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        keyboardTabStop: false
        onClicked: chrome.prevRequested()
        Image {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 22
            source: Qt.resolvedUrl("../../assets/icons/reader2/chevron-left.svg")
            width: 26; height: 26; sourceSize.width: 52; sourceSize.height: 52
            fillMode: Image.PreserveAspectFit; smooth: true
            opacity: chrome.awake ? 0.26 : 0
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
        }
    }
    }
    ReaderOverlay {
        overlayActive: Qt.platform.os !== "android"
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * 0.11
        ReaderKeyboardArea {
        id: rightEdge
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        keyboardTabStop: false
        onClicked: chrome.nextRequested()
        Image {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 22
            source: Qt.resolvedUrl("../../assets/icons/reader2/chevron-right.svg")
            width: 26; height: 26; sourceSize.width: 52; sourceSize.height: 52
            fillMode: Image.PreserveAspectFit; smooth: true
            opacity: chrome.awake ? 0.26 : 0
            Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
        }
    }
    }

    // ---------- 3. reveal scrims (paint-only, never block input) ----------
    // The near-black RGB comes from Theme.scrim (the shared token); each gradient stop just
    // varies its alpha. (Qt.rgba wants 0..1 channels — Theme.scrim.r/g/b already are.)
    Rectangle {
        visible: !chrome.cinema
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: 130
        opacity: chrome.awake ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.72) }
            GradientStop { position: 1.0; color: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.0) }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: 130
        opacity: chrome.awake ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.78) }
        }
    }

    // ---------- 4. the bars ----------
    Item {
        id: topRevealBand
        visible: !chrome.cinema
        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
        height: chrome.revealBandPx
        HoverHandler { onHoveredChanged: hovered ? chrome.enterBar() : chrome.exitBar() }
        TopBar {
            id: topBar
            nativeReaderAvailable: chrome.nativeReaderAvailable
            onNativeReaderRequested: chrome.nativeReaderRequested()
            remoteKeyHandler: event => chrome.handleTvControls(event, topNav, railNav, Qt.Key_Down)
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            shown: chrome.awake && !chrome.cinema
            overlayActive: shown && !chrome.sheetCoversBars
            title: chrome.title
            author: chrome.author
            chapterLabel: chrome.chapterLabel
            shellWindowed: chrome.shellWindowed
            audiobookAvailable: chrome.audiobookAvailable
            onBackRequested: chrome.backRequested()
            onMinimizeRequested: chrome.minimizeRequested()
            onFullscreenRequested: chrome.fullscreenRequested()
            onCloseRequested: chrome.closeRequested()
            onSearchRequested: chrome.handleSearch()          // toggles the search sheet (Task 11)
            onContentsRequested: chrome.handleContents()      // toggles the left panel (Task 8)
            onAppearanceRequested: chrome.handleAppearance()  // toggles the right panel (Task 10)
            onBookmarkRequested: chrome.bookmarkRequested()
            onAudiobookRequested: chrome.audiobookRequested()
        }
    }

    BottomRail {
        id: bottomRail
        remoteKeyHandler: event => chrome.handleTvControls(event, railNav, topNav, Qt.Key_Up)
        objectName: "readerBottomRail"
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        shown: chrome.awake && !chrome.cinema
        overlayActive: shown && !chrome.sheetCoversBars
        fraction: chrome.percent / 100
        pageInChapter: chrome.pageInChapter
        pagesInChapter: chrome.pagesInChapter
        percentOfBook: chrome.percent
        ticks: chrome.ticks
        returnVisible: chrome.returnVisible
        returnPageLabel: chrome.returnPageLabel
        onScrubbed: (f) => chrome.scrubbed(f)
        onReturnRequested: chrome.returnRequested()
    }

    ReaderOverlay {
        id: audioHud
        visible: !chrome.ordinaryEpub && chrome.audioAttached && !!chrome.audioSession && !chrome.sheetCoversBars
        overlayActive: visible && chrome.awake
        anchors.horizontalCenter: parent.horizontalCenter
        y: chrome.cinema ? parent.height - height : bottomRail.y - height - 10
        width: chrome.cinema ? parent.width : Math.min(1060, parent.width - (parent.width < 600 ? 16 : 72))
        readonly property real barHeight: audioLoader.item ? audioLoader.item.implicitHeight : 0
        height: barHeight + touchPanel.height
        // Keep settings in the same native window as the Android transport.
        // A scene popup would require hiding the WebView during every edit.
        Loader {
            id: touchPanel
            y: chrome.cinema ? 0 : audioHud.barHeight
            active: chrome.touchStyleOpen
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(448, parent.width - 16)
            height: active && item ? Math.min(item.implicitHeight, Math.max(0, chrome.height - audioHud.barHeight - 12)) : 0
            sourceComponent: Rectangle {
                implicitHeight: touchOptions.implicitHeight + 28
                radius: 4
                color: chrome.stock.bg
                border.color: touchOptions.light ? "#40000000" : "#45ffffff"
                Flickable {
                    anchors.fill: parent
                    anchors.margins: 14
                    clip: true
                    contentWidth: width
                    contentHeight: touchOptions.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ReadAlongPanel {
                        id: touchOptions
                        host: chrome
                        section: chrome.touchStyleSection
                        width: parent.width
                    }
                }
            }
        }
        Loader {
            id: audioLoader
            y: chrome.cinema ? touchPanel.height : 0
            width: parent.width
            height: audioHud.barHeight
            active: !chrome.ordinaryEpub && chrome.audioAttached && !!chrome.audioSession
            sourceComponent: chrome.cinema ? playerControls : audioControls
        }
        Component {
            id: playerControls
            ReadAlongHud {
                host: chrome
                onInteractingChanged: chrome.updatePin()
                onSettingsRequested: (section, button) => {
                    if (singleRow) audioLoader.item.section = section
                    else if (!chrome.desktopReader) {
                        chrome.touchStyleOpen = !(chrome.touchStyleOpen && chrome.touchStyleSection === section)
                        chrome.touchStyleSection = section
                    } else narration.openSection(section, button)
                }
            }
        }
        Component {
            id: audioControls
            AudiobookControlBar {
                id: bar
                objectName: "readerAudiobookBar"
                wide: true
                readerMode: true
                readerBackdrop: audioHud.nativeOverlay ? null : chrome.paperBackdrop
                settingsOpen: narration.visible || chrome.touchStyleOpen
                session: chrome.audioSession
                bookTitle: chrome.audioTitle
                coverSource: chrome.audioCover
                awake: chrome.awake && chrome.audioAttached
                enabled: awake
                onScrubPreviewed: f => chrome.audioScrubPreviewed(f)
                onScrubCommitted: f => chrome.audioScrubCommitted(f)
                onChaptersRequested: chrome.openPanelTo("audio", "audioChapter")
                onSettingsRequested: narration.visible ? narration.close() : narration.open()
                onInteractingChanged: chrome.updatePin()
                HoverHandler {
                    onHoveredChanged: hovered ? chrome.enterBar() : chrome.exitBar()
                }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    enabled: chrome.audiobookAvailable
                    onLongPressed: chrome.openAudiobookPlayerRequested()
                }
            }
        }
    }

    NarrationSettings {
        id: narration
        host: chrome
        dock: audioHud
        onVisibleChanged: chrome.updatePin()
    }
    onAudioAttachedChanged: if (!audioAttached) narration.close()
    onOrdinaryEpubChanged: if (ordinaryEpub) narration.close()
    onVisibleChanged: if (!visible) { touchStyleOpen = false; narration.close() }

    ReaderOverlay {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 76
        width: Math.min(parent.width - 32, readingJump.implicitWidth)
        height: readingJump.implicitHeight
        visible: chrome.readAlongJumpOffer.length > 0 && !chrome.sheetCoversBars
        overlayActive: visible
        z: 3
        AudiobookJumpOffer {
            id: readingJump
            objectName: "readerListeningJumpOffer"
            anchors.fill: parent
            label: chrome.readAlongJumpOffer
            onAccepted: chrome.readAlongJumpAccepted()
            onDismissed: chrome.readAlongJumpDismissed()
        }
    }

    // ---------- read-along "Return to narration" chip (Task 6) ----------
    // After a manual navigation detaches follow, this gold chip offers a one-tap return to
    // the live narration cue. Rides the chrome reveal, sits above the audio HUD, and is
    // completely absent when dormant (readAlongAvailable false) — no footprint on today's UI.
    ReaderOverlay {
        id: returnChip
        overlayActive: visible && !chrome.sheetCoversBars
        visible: opacity > 0.01 && chrome.readAlongAvailable && chrome.readAlongFollowDetached
        opacity: (chrome.awake && chrome.readAlongAvailable && chrome.readAlongFollowDetached) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: audioHud.visible ? audioHud.top : bottomRail.top
        anchors.bottomMargin: 10
        width: returnRow.implicitWidth + 30
        height: 34
        Rectangle {
            anchors.fill: parent
            radius: 17
            color: Theme.bar
            border.color: Theme.gold
            border.width: 1
            Row {
                id: returnRow
                anchors.centerIn: parent
                spacing: 7
                Rectangle {
                    width: 6; height: 6; radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.gold
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Return to narration"
                    color: returnMa.containsMouse ? Theme.ink : Theme.inkDim
                    font.family: Theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                }
            }
            ReaderKeyboardArea {
                id: returnMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                keyboardLabel: "Return to narration"
                onClicked: chrome.returnToNarrationRequested()
            }
        }
    }

    // ---------- 5. BOTTOM REVEAL BAND ----------
    // The top reveal band wraps TopBar in section 4, making the reveal HoverHandler an
    // ancestor of its icon controls. Both bands wake the chrome and keep it frozen while
    // the cursor stays in the 96px edge region; moving back into the reading body resumes
    // the 3s idle countdown. HoverHandler (not a hover-enabled MouseArea) keeps the reveal
    // geometry-based and passive, so it never consumes clicks or shadows a lower cursor.
    // The bottom band stays last in the scene so its HoverHandler remains above the rail.
    readonly property int revealBandPx: 96
    Item {
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: chrome.revealBandPx
        HoverHandler { onHoveredChanged: hovered ? chrome.enterBar() : chrome.exitBar() }
    }

    // ---------- 6. LEFT PANEL (Task 8) — top-most so it overlays the bars (mock z8 > z5) ----------
    // Off-screen (x = -width) while closed, so it intercepts nothing and the reveal bands
    // above keep working; it fully owns its column + the click-outside catcher when open.
    LeftPanel {
        id: leftPanel
        remoteKeyHandler: chrome.handleTvPanel
        anchors.fill: parent
        open: chrome.panelOpen
        activeTab: chrome.activeTab
        tocModel: chrome.tocModel
        currentTocIndex: chrome.currentTocIndex
        bookmarks: chrome.bookmarks
        highlights: chrome.highlights

        // Audio pane (Task 13) — data down, intent up.
        audioAttached: chrome.audioAttached
        canReadAndListen: chrome.canReadAndListen
        onReadAndListenToggled: {
            chrome.closePanel(false)
            chrome.readAndListenToggled()
        }
        audiobookDiscoverable: chrome.audiobookDiscoverable
        audioDetached: chrome.audioDetached
        audioRecordings: chrome.audioRecordings
        audioRecordingKey: chrome.audioRecordingKey
        onFindAudiobookRequested: chrome.findAudiobookRequested()
        onOpenAudiobookPlayerRequested: chrome.openAudiobookPlayerRequested()
        onDetachAudioRecordingRequested: chrome.detachAudioRecordingRequested()
        onAudioRecordingPicked: (key) => chrome.audioRecordingPicked(key)
        audioTitle: chrome.audioTitle
        audioCover: chrome.audioCover
        audioMetaLine: chrome.audioMetaLine
        audioPlaying: chrome.audioPlaying
        audioPlaylist: chrome.audioPlaylist
        audioCurrentIndex: chrome.audioCurrentIndex
        onAudioChapterPicked: (i) => chrome.audioChapterPicked(i)

        // read-along Text Sync (Task 6) — data down, intent up.
        readAlongAvailable: chrome.readAlongAvailable

        // read-along Text Sync STATUS (Task 7) — the service + book id down; the panel calls
        // the service directly for pause/resume/retry/restart and reads status off it.
        textSync: chrome.textSync
        bookId: chrome.bookId

        onCloseRequested: chrome.closePanel()
        onTabSelected: (tab) => { chrome.activeTab = tab; chrome.tabSelected(tab) }
        onTocActivated: (href) => { chrome.tocActivated(href); chrome.leaveSheetOnPick() }
        onBookmarkActivated: (cfi) => { chrome.bookmarkActivated(cfi); chrome.leaveSheetOnPick() }
        onBookmarkDeleted: (id) => chrome.bookmarkDeleted(id)
        onHighlightActivated: (cfi) => { chrome.highlightActivated(cfi); chrome.leaveSheetOnPick() }
    }

    // ---------- 7. RIGHT PANEL (Task 10) — Appearance; same z as the left panel ----------
    // Off-screen (x = +width) while closed, so it intercepts nothing; owns its column + the
    // click-outside catcher when open. Bridge-free: it emits appearanceEdited up to ReaderShell.
    AppearancePanel {
        id: appearancePanel
        remoteKeyHandler: chrome.handleTvPanel
        anchors.fill: parent
        open: chrome.appearanceOpen
        appearance: chrome.appearance
        onCloseRequested: chrome.closeAppearance()
        onChanged: (key, value) => chrome.appearanceEdited(key, value)
        onUseAsDefault: chrome.appearanceDefaultRequested()
        onResetBook: chrome.appearanceResetRequested()
    }

    // ---------- 8. SEARCH SHEET (Task 11) — top-most so it floats above the bars/panels ----------
    // A small centered card under the top bar (mock z9 > panels z8). Bridge-free: it emits
    // submit/activate/close up to ReaderShell, which owns paper.search / goTo / clearSearch.
    SearchSheet {
        id: searchSheet
        remoteKeyHandler: chrome.handleTvPanel
        anchors.fill: parent
        open: chrome.searchOpen
        results: chrome.searchResults
        resultCount: chrome.searchCount
        capped: chrome.searchCapped
        lastQuery: chrome.searchLastQuery
        onSubmitted: (q) => chrome.searchSubmitted(q)
        onResultActivated: (cfi) => { chrome.searchResultActivated(cfi); chrome.leaveSheetOnPick() }
        onCloseRequested: chrome.closeSearch()
    }
    Item {
        activeFocusOnTab: !chrome.awake || activeFocus
        onActiveFocusChanged: if (activeFocus) {
            chrome.wake()
            bottomRail.focusLast()
        }
    }

}
