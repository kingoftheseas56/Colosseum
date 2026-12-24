// ReaderChrome.qml — what floats over the page in Read Along: its bar, its settings, the page-turn
// edges and the "Return to narration" chip. It hides while you follow the text and returns when the
// cursor reaches the bottom edge, or on a double-click. Reading without narration is Reader 4's.
//
// This overlay is BRIDGE-FREE: it only emits signals up to ReaderShell, which owns the paper and
// the native stores. Keys are handled by ReaderShell.
//
// [Agent 2 (Claude), biblio]
import QtQuick
import QtQuick.Window
import "Reader2Logic.js" as L

Item {
    id: chrome
    objectName: "readerChrome"

    // ---- inputs from the shell (book metadata + the paper's relocated position) ----
    property string title: ""
    property string chapterLabel: ""
    property bool shellWindowed: false
    property var audioSession: null
    property bool audioAttached: false
    property string audioTitle: ""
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
    property bool readAlongFollowDetached: false  // user navigated away → offer Return to narration

    readonly property bool narrationOpen: narration.visible
    property bool touchStyleOpen: false
    property string touchStyleSection: "all"
    readonly property bool inlineReadAlong: cinema && !!audioLoader.item?.inlineActive
    readonly property bool anyPanelOpen: inlineReadAlong || narration.visible || touchStyleOpen
    onTouchStyleOpenChanged: updatePin()
    onCinemaChanged: if (!cinema) touchStyleOpen = false
    // Android: the bars are native windows above the scene; a full-screen sheet lives in the
    // scene, so the bars step aside while one is open. Always false elsewhere.
    readonly property bool sheetCoversBars: Qt.platform.os === "android" && narration.visible
    // The tap that opens a sheet lands in a bar's native window, which then hides; give the
    // main window focus so the sheet's fields receive keys and the soft keyboard.
    onSheetCoversBarsChanged: if (sheetCoversBars && chrome.Window.window) chrome.Window.window.requestActivate()

    // ---- signals up ----
    signal backRequested()
    signal minimizeRequested()   // window verb: park the book in the taskbar (2026-07-18)
    signal fullscreenRequested()
    signal closeRequested()      // window verb: the X — end the session (player-parity)
    signal prevRequested()
    signal nextRequested()
    signal audioScrubCommitted(real fraction)  // release → one committed seek
    signal returnToNarrationRequested()        // the chip after a manual navigation detach
    signal readAlongOptionPicked(string key, var value)

    // ---- reveal state (pure reducer in Reader2Logic; `awake` mirrors revealState.shown) ----
    property bool awake: false
    property var revealState: ({ shown: false, lastActive: 0, pinned: false, frozen: false })

    // Keyboard navigation deliberately reaches for chrome too. The entry stop exists only while
    // asleep; entering it reveals the real controls immediately.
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
        onActiveFocusChanged: if (activeFocus) chrome.wake()
    }

    // book-open orientation beat / toggle-from-hidden — show, then let idle reclaim it.
    function wake() { revealState = L.revealReducer(revealState, "wake", Date.now()); awake = revealState.shown }
    // cursor reached the bottom edge band → reveal AND freeze while it stays inside.
    function enterBar() { revealState = L.revealReducer(revealState, "enterBar", Date.now()); awake = revealState.shown }
    // cursor left the band → drop the freeze and restart the 3s idle countdown.
    function exitBar() { revealState = L.revealReducer(revealState, "exitBar", Date.now()); awake = revealState.shown }
    function tick() { revealState = L.revealReducer(revealState, "tick", Date.now()); awake = revealState.shown }
    function setPanelOpen(open) {
        revealState = L.revealReducer(revealState, open ? "panelOpen" : "panelClose", Date.now())
        awake = revealState.shown
    }
    // double-click in the reading body toggles the chrome (hide if shown, else show).
    function toggle() { revealState = L.revealReducer(revealState, "toggle", Date.now()); awake = revealState.shown }

    // Esc / a shared close: drop whichever overlay is open.
    function closeAnyPanel() {
        if (inlineReadAlong) { audioLoader.item.closeInline(); return }
        if (touchStyleOpen) { touchStyleOpen = false; return }
        if (narration.visible) { narration.close(); return }
    }

    // While any overlay is open the bar is pinned; closing it restarts the idle countdown.
    function updatePin() { setPanelOpen(narration.visible || touchStyleOpen || (audioLoader.item && audioLoader.item.interacting) || chrome.keyboardFocusWithin) }

    Timer { interval: 300; running: true; repeat: true; onTriggered: chrome.tick() }

    // There is deliberately no overlay over the center: the paper owns its pointer input, and the
    // glue reports a double-click on empty space as `toggleChrome`.

    // ---------- edge page-turn zones (~11% each side) ----------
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

    // ---------- reveal scrim (paint-only, never blocks input) ----------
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

    ReaderOverlay {
        id: audioHud
        visible: chrome.audioAttached && !!chrome.audioSession && !chrome.sheetCoversBars
        overlayActive: visible && chrome.awake
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height
        width: parent.width
        readonly property real barHeight: audioLoader.item ? audioLoader.item.implicitHeight : 0
        height: barHeight + touchPanel.height
        // Keep settings in the same native window as the Android transport.
        // A scene popup would require hiding the WebView during every edit.
        Loader {
            id: touchPanel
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
            y: touchPanel.height
            width: parent.width
            height: audioHud.barHeight
            active: chrome.cinema && chrome.audioAttached && !!chrome.audioSession
            sourceComponent: playerControls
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
    }

    NarrationSettings {
        id: narration
        host: chrome
        dock: audioHud
        onVisibleChanged: chrome.updatePin()
    }
    onAudioAttachedChanged: if (!audioAttached) narration.close()
    onVisibleChanged: if (!visible) { touchStyleOpen = false; narration.close() }

    // ---------- read-along "Return to narration" chip (Task 6) ----------
    // After a manual navigation detaches follow, this gold chip offers a one-tap return to
    // the live narration cue. Rides the chrome reveal and sits above the bar.
    ReaderOverlay {
        id: returnChip
        overlayActive: visible && !chrome.sheetCoversBars
        visible: opacity > 0.01 && chrome.readAlongAvailable && chrome.readAlongFollowDetached
        opacity: (chrome.awake && chrome.readAlongAvailable && chrome.readAlongFollowDetached) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: audioHud.top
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

    // ---------- bottom reveal band ----------
    // Wakes the bar and keeps it up while the cursor stays in the bottom 96px. A HoverHandler never
    // consumes clicks or shadows a lower cursor.
    readonly property int revealBandPx: 96
    Item {
        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
        height: chrome.revealBandPx
        HoverHandler { onHoveredChanged: hovered ? chrome.enterBar() : chrome.exitBar() }
    }
}
