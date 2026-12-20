// Taskbar.qml - the OS-shell's auto-hiding switcher bar.
// The closed Colosseum button and the open taskbar are the same object, so the bar
// grows out of the button instead of swapping between two separate pieces.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import "collections" as Collections
import "TabIcons.js" as TabIcons
import "DockOpenTitles.js" as OpenTitles

Item {
    id: bar
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(bar.Window.window && bar.Window.window.androidHost === true)
    }
    objectName: "colosseumTaskbar"
    anchors.fill: parent

    // The expanded dock/fan is visual chrome, so arrows follow its geometry instead
    // of the incidental QML child order. Boundary keys remain available to the host.
    KeyboardSpatialNavigator {
        id: spatialNav
        root: bar
        onBoundaryRequested: (key, fromItem) => bar.boundaryArrowRequested(key, fromItem)
    }

    Theme { id: theme }

    // Everything open, in the order it was opened. Loaded music already has its button on this dock.
    property var sessions: (typeof Sessions !== "undefined") ? (Sessions.revision, Sessions.list()) : []
    readonly property var openTitles: Array.prototype.slice.call(sessions || [])
        .filter(record => record.contentKind !== "music" || !vinylHudAvailable)
    property var describeSession: record => OpenTitles.describe(record,
        typeof Progress !== "undefined" ? Progress : null)
    property var pagePicture: id => ""      // the page as it was left
    property string landingId: ""           // a page is still folding into this title
    property string playableId: ""          // the audiobook that can play from here
    property bool playableSounding: false
    signal playToggleRequested(string id)
    property string activeId: (typeof Sessions !== "undefined") ? Sessions.activeId : ""
    property bool open: false
    property Item pickerScene
    property var pickerPicks: ({})
    property var pickerUtilityShortcuts: []
    property Component pickerMapSlide
    property bool pickerReducedMotion: false
    readonly property bool pickerShown: visible && open && !autoRevealed && !!pickerScene
    readonly property int pickerCataloguePage: pickerShown && !picker.showingMap ? picker.deckPage : -1
    readonly property bool legacyExpanded: open && !pickerScene
    readonly property bool dockExpanded: pickerShown || legacyExpanded
    readonly property real pickerWidth: Math.max(0, width - leftEdge * 2)
    property bool localMediaAvailable: typeof LocalLaunch !== "undefined" && LocalLaunch !== null
    readonly property string localMediaUnavailableReason: qsTr("Local file import is unavailable. Open downloaded media from Downloads.")
    readonly property int leftEdge: Math.max(18, Math.min(80, parent.width * 0.045))
    readonly property int bottomGap: 16
    readonly property int closedSize: 64
    readonly property real contentBottomInset: visible ? Math.max(0, height - dock.y) : 0
    readonly property Item dockFace: dock
    readonly property bool tvMode: bar.Window.window?.televisionMode === true
    readonly property bool portraitDock: Window.window?.narrowPortrait === true
    readonly property bool showDownloads: portraitDock || open || !!pickerScene
    // Phones carry the desktop four: launcher, Vault, Collections, Downloads.
    readonly property int portraitButtonCount: 4
        + Number(extensionsActive) + Number(historyStatsActive) + Number(vinylHudAvailable)
        + Number(screenshotAvailable) + Number(recorderAvailable)
    readonly property real portraitButtonWidths: (portraitButtonCount + Math.min(1, openTitles.length)) * 48
    readonly property real portraitButtonSpacing: Math.max(0, Math.min(14,
        (pickerWidth - 22 - portraitButtonWidths - titlesGap) / (portraitButtonCount - 1 + Math.min(1, openTitles.length))))
    readonly property int closedWidth: appsWidth + (titlesShown ? dockRow.spacing + titlesGap + sessionTiles.implicitWidth : 0)
    readonly property int appsWidth: portraitDock && pickerScene
        ? Math.min(pickerWidth, Math.ceil(22 + portraitButtonCount * 48 + (portraitButtonCount - 1) * portraitButtonSpacing))
        : (pickerScene
        ? 242 + (extensionsActive ? 54 : 0) + (historyStatsActive ? 54 : 0) : 188)
        + (vinylHudAvailable ? 54 : 0)
        + (screenshotAvailable ? 54 : 0)
        + (recorderAvailable ? 54 : 0)
    readonly property bool titlesShown: openTitles.length > 0 && (!!pickerScene || open)
    readonly property int titlesGap: openTitles.length > 0 ? 10 : 0     // room for the second gold divider
    property bool screenshotAvailable: false
    property bool recorderAvailable: false
    property bool recorderRecording: false
    property bool recorderBusy: false
    signal screenshotRequested()
    signal recorderRequested()
    Keys.onPressed: (event) => spatialNav.handle(event)
    Keys.onReleased: (event) => spatialNav.handleRelease(event)
    signal boundaryArrowRequested(int key, Item fromItem)

    signal switchRequested(string id)
    signal closeRequested(string id)
    signal startClicked()
    signal pickerPickRequested(string medium, var entry, var returnState)
    signal pickerWallpaperRequested()
    signal openMediaClicked()             // Open Media… — hand the app a local file (Slice 8)
    signal watchPartyJoinClicked()        // Accountless/signed-in Room ID entry outside Player 1
    // Slice 6 Lanista scalars: bound by Main.qml to the outside-player Join sheet.
    // Categories only; no Room ID, guest name, chat, or credentials enter diagnostics.
    property bool watchPartyJoinOpen: false
    property string watchPartyJoinPhase: "idle"
    property string watchPartyJoinErrorCategory: ""
    signal openRecentRequested()          // Open Recent disclosure — the remembered files (Slice 9)
    signal vaultClicked()                 // Vault folder door — opens the "On this machine" page (Slice 10)
    property bool vaultActive: false      // the Vault page is the front surface
    signal collectionsClicked(bool viaPointer)
    property bool collectionsActive: false
    signal searchClicked()
    property bool searchAvailable: false
    signal downloadsClicked()
    property int downloadsBadge: 0        // live download jobs (gold count chip)
    property bool downloadsActive: false  // the Downloads page is the front surface
    signal vinylHudClicked(bool viaPointer)
    property bool vinylHudAvailable: false
    property bool vinylHudOpen: false
    readonly property Item vinylHudButton: vinylHudInput
    signal closeVinylRequested()
    property string vinylTitle: ""
    property string vinylCover: ""
    property bool vinylPlaying: false
    property bool vinylHasMedia: false
    signal extensionsClicked()
    property bool extensionsActive: false // the Extensions page is the front surface
    signal feedbackClicked()
    signal historyStatsClicked()
    property bool historyStatsActive: false // Your Colosseum (history / highlights / stats) is the front surface
    property bool feriaContext: false
    property bool feriaBrowserActive: false
    readonly property bool retractDock: feriaBrowserActive && !dockExpanded && !edgeZone.revealed
    // Enter over the launcher buttons, then follow the full dock to any open window.
    Item {
        id: edgeZone
        visible: bar.feriaBrowserActive
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: revealed ? dock.x + dock.width : Math.min(bar.width / 3, bar.leftEdge + bar.appsWidth)
        height: bar.closedSize + bar.bottomGap
        property bool revealed: false
        onVisibleChanged: if (!visible) revealed = false
        HoverHandler {
            id: edgeHover
            blocking: false
            onHoveredChanged: if (hovered && !bar.dockExpanded) edgeZone.revealed = true
        }
        Timer {
            interval: 220
            running: edgeZone.revealed && !edgeHover.hovered && !dockHover.hovered
                && !preview.hovered && !fan.visible && !collectionsDeck.fanned
            onTriggered: edgeZone.revealed = false
        }
    }
    Shortcut {
        sequence: "Ctrl+Shift+Space"
        enabled: bar.visible && bar.feriaBrowserActive
        onActivated: startInput.triggered()
    }
    readonly property string activityLabel: feriaContext ? "Your Feria" : "Your Colosseum"

    property bool openingMedia: false
    function requestOpenMedia() {
        if (openingMedia) return
        openingMedia = true
        open = false
        autoRevealed = false
        idleTimer.stop()
        Qt.callLater(function() {
            bar.openingMedia = false
            if (bar.visible && !bar.open) bar.openMediaClicked()
        })
    }

    onOpenChanged: if (!open) fan.visible = false
    onVinylHasMediaChanged: if (!vinylHasMedia && preview.music) preview.sessionId = ""
    onOpenTitlesChanged: if (!preview.music && !openTitles.some(record => record.id === preview.sessionId)) preview.sessionId = ""
    onPickerShownChanged: if (pickerShown) {
        picker.focusEntry()
        if (bar.tvMode) Qt.callLater(picker.focusTvEntry)
    }
    function restorePicker(state) {
        if (!visible || !pickerScene || !state)
            return false
        open = false
        autoRevealed = false
        idleTimer.stop()
        if (!picker.restorePick(state))
            return false
        open = true
        Qt.callLater(picker.restorePageFocus)
        return true
    }
    property bool pendingAutoReveal: false
    onVisibleChanged: {
        if (!visible) open = false
        else if (pendingAutoReveal) reveal()
        preview.sessionId = ""
    }

    // ---- auto-reveal (2026-07-04): a minimize extends the bar out of the icon so you SEE the
    //      session arrive, then it pulls back after 15s without taskbar interaction. A bar the
    //      user opened by clicking the icon is sticky — only auto-revealed bars pull back. ----
    property bool autoRevealed: false
    function reveal() {
        if (!bar.visible) {
            pendingAutoReveal = true
            return
        }
        pendingAutoReveal = false
        if (pickerShown) return
        open = true
        autoRevealed = true
        idleTimer.restart()
    }
    function focusHistoryStatsAction() {
        if (!bar.visible) return
        if (bar.pickerScene && !bar.open) {
            startInput.forceActiveFocus(Qt.TabFocusReason)
            return
        }
        bar.autoRevealed = false
        idleTimer.stop()
        if (!bar.open)
            bar.open = true
        Qt.callLater(function() {
            if (bar.pickerShown)
                picker.focusActivity()
            else if (historyStatsInput.visible && historyStatsInput.enabled)
                historyStatsInput.forceActiveFocus(Qt.TabFocusReason)
        })
    }
    function focusPickerButton() {
        if (!bar.visible || !bar.enabled || !startInput.visible || !startInput.enabled)
            return false
        startInput.forceActiveFocus(Qt.TabFocusReason)
        return startInput.activeFocus === true
    }
    function focusCollectionsAction() {
        Qt.callLater(function() {
            if (collectionsInput.visible && collectionsInput.enabled)
                collectionsInput.forceActiveFocus(Qt.TabFocusReason)
            else if (bar.portraitDock)
                bar.focusPickerButton()
        })
    }
    Timer {
        id: idleTimer
        interval: 15000
        onTriggered: {
            if (dockHover.hovered || fanHover.hovered) { restart(); return }   // still engaged
            if (bar.autoRevealed) { bar.open = false; bar.autoRevealed = false }
        }
    }

    // while the fan is up, a click anywhere that isn't the fan collapses it (Windows popup rule);
    // sits UNDER the dock and fan, so their own controls keep first claim on the click.
    MouseArea {
        anchors.fill: parent
        visible: fan.visible
        onClicked: fan.visible = false
    }

    function openTitle(id) {
        preview.sessionId = ""
        bar.switchRequested(id)
        fan.visible = false
        bar.open = false
        Qt.callLater(function() { startInput.forceActiveFocus(Qt.TabFocusReason) })
    }
    // Where a minimized page lands: its cover, or the pile that holds it.
    function titleArt(id) {
        for (let i = 0; i < titleRepeater.count; i++) {
            const item = titleRepeater.itemAt(i)
            if (item && item.record.id === id) return item.artItem
        }
        return pile.visible ? pileFace : null
    }

    Loader {
        anchors.fill: parent
        active: bar.pickerShown
        sourceComponent: Component {
            DockBackdrop {
                scene: bar.pickerScene
                onDismissed: {
                    if (fan.visible) fan.visible = false
                    else bar.open = false
                }
            }
        }
    }

    DockPicker {
        id: picker
        z: 1
        visible: bar.pickerShown
        enabled: visible
        x: bar.leftEdge
        y: dock.y - height - 12
        width: bar.pickerWidth
        height: Math.max(0, dock.y - 12 - 20)
        picks: bar.pickerPicks
        utilityShortcuts: bar.pickerUtilityShortcuts
        mapSlide: bar.pickerMapSlide
        reducedMotion: bar.pickerReducedMotion
        mediaAvailable: bar.localMediaAvailable
        activityLabel: bar.activityLabel
        onPickRequested: (medium, entry, returnState) => {
            bar.open = false
            bar.pickerPickRequested(medium, entry, returnState)
        }
        onWallpaperRequested: {
            bar.open = false
            bar.pickerWallpaperRequested()
        }
        onUtilityRequested: (shortcut, invoker) => {
            bar.open = false
            bar.focusPickerButton()
            shortcut.run(invoker)
        }
        onChooseFilesRequested: bar.requestOpenMedia()
        onRecentRequested: {
            if (bar.tvMode) bar.openRecentRequested()
            else { bar.open = false; bar.openRecentRequested() }
        }
        onJoinRequested: { bar.open = false; bar.watchPartyJoinClicked() }
        onExtensionsRequested: {
            // Let Main capture the still-visible shortcut before it closes the picker.
            if (bar.tvMode) bar.extensionsClicked()
            else { bar.open = false; bar.extensionsClicked() }
        }
        onActivityRequested: { bar.open = false; bar.historyStatsClicked() }
    }

    // Collections deck: four world cards resting in the Collections slot; on hover they fan up
    // above the dock like a hand of cards. Drawn here, outside the dock, because the dock clips.
    Item {
        id: collectionsDeck
        objectName: "taskbarCollectionsDeck"
        z: 3
        visible: collectionsSlot.visible && dock.visible
        x: dock.x + dockRow.x + collectionsSlot.x
        y: dock.y + dockRow.y + collectionsSlot.y
        width: collectionsSlot.width
        height: collectionsSlot.height
        property int cardsHovered: 0
        readonly property bool fanned: (collectionsInput.hovered || cardsHovered > 0) && !bar.portraitDock
        readonly property bool lit: fanned || collectionsInput.interactionActive || bar.collectionsActive

        Repeater {
            // back to front: Vinyl, Theatre, Biblio, Tankoban
            model: [
                { key: "vinyl", rest: [4, -3], fan: 22 },
                { key: "theatre", rest: [2, -1], fan: 7 },
                { key: "biblio", rest: [0, 1], fan: -7 },
                { key: "tankoban", rest: [-2, 3], fan: -22 }
            ]
            delegate: AppTile {
                required property var modelData
                readonly property var colors: TabIcons.worldTileColors(modelData.key, theme)
                x: 13; y: 10
                width: 22; height: 29
                radius: 6
                iconScale: 0.68
                face: colors[0]
                deep: colors[1]
                iconSource: TabIcons.worldSource(modelData.key)
                lit: collectionsDeck.lit
                transform: [
                    Rotation {
                        origin.x: 11; origin.y: 64
                        angle: collectionsDeck.fanned ? modelData.fan : 0
                        Behavior on angle { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                    },
                    Translate {
                        x: collectionsDeck.fanned ? 0 : modelData.rest[0]
                        y: collectionsDeck.fanned ? -32 : modelData.rest[1]
                        Behavior on x { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                        Behavior on y { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.2 } }
                    }
                ]
                // A fanned card keeps the fan open and opens Collections like the slot does.
                MouseArea {
                    anchors.fill: parent
                    enabled: collectionsDeck.fanned || containsMouse
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: collectionsDeck.cardsHovered += containsMouse ? 1 : -1
                    onClicked: bar.collectionsClicked(true)
                }
            }
        }
    }

    Rectangle {
        id: dock
        z: 2
        objectName: "taskbarDock"
        x: bar.leftEdge
        property real slideOffset: bar.retractDock ? height + bar.bottomGap : 0
        y: parent.height - height - bar.bottomGap + slideOffset
        Behavior on slideOffset {
            enabled: bar.visible && !bar.pickerReducedMotion
            NumberAnimation { duration: 100; easing.type: Easing.OutCubic }
        }
        width: bar.pickerShown ? bar.pickerWidth
             : bar.legacyExpanded ? Math.min(bar.pickerWidth, 1720)
             : Math.min(bar.pickerWidth, bar.closedWidth)
        height: bar.closedSize
        radius: bar.dockExpanded ? 18 : bar.closedSize / 2
        clip: true
        color: bar.pickerShown ? "#7210141c"
             : startInput.interactionActive || bar.dockExpanded ? Qt.rgba(0.02, 0.02, 0.04, 0.94)
                                                 : Qt.rgba(0.02, 0.02, 0.03, 0.72)
        border.width: 1
        border.color: startInput.interactionActive ? Qt.rgba(0.94, 0.76, 0.35, 0.56)
                                            : Qt.rgba(1, 1, 1, 0.16)

        Behavior on width {
            enabled: !bar.openingMedia
            NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
        }
        Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 140 } }
        Behavior on border.color { ColorAnimation { duration: 140 } }

        // Keep presses and scrolling on the dock, even in the gaps between controls.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            hoverEnabled: true
            preventStealing: true
            onWheel: wheel => { wheel.accepted = true }
        }

        // any engagement with the bar holds the auto-pullback clock
        HoverHandler {
            id: dockHover
            onHoveredChanged: if (hovered && bar.autoRevealed) idleTimer.restart()
        }

        RowLayout {
            id: dockRow
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 14
            spacing: bar.portraitDock ? bar.portraitButtonSpacing : 6

            Item {
                id: homeAction
                objectName: "colosseumTaskbarHomeButton"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.rightMargin: bar.portraitDock ? 0 : 10   // room for the gold divider
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.fill: parent
                    radius: bar.dockExpanded ? 14 : 24
                    color: startInput.interactionActive ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                    border.width: bar.dockExpanded || startInput.activeFocus ? 1 : 0
                    border.color: startInput.activeFocus ? theme.gold : Qt.rgba(1, 1, 1, 0.13)

                    Behavior on radius { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                Image {
                    anchors.centerIn: parent
                    width: 28; height: 28
                    source: "../assets/icons/colosseum.svg"
                    fillMode: Image.PreserveAspectFit
                }

                // The launcher stands apart from the apps: a gold hairline centred in the next gap.
                Rectangle {
                    objectName: "taskbarLauncherDivider"
                    visible: !bar.portraitDock || dockRow.spacing >= 8
                    x: parent.width + Math.round((parent.Layout.rightMargin + dockRow.spacing) / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 30
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.42)
                }

                KeyboardAction {
                    id: startInput
                    objectName: "taskbarToggleAction"
                    spaceActivates: true
                    // Pointer toggles should not leave the keyboard-focus glow behind.
                    focusOnPointer: false
                    anchors.fill: parent
                    anchors.leftMargin: -touchMetrics.targetInset(parent.width)
                    anchors.rightMargin: -touchMetrics.targetInset(parent.width)
                    anchors.topMargin: -touchMetrics.targetInset(parent.height)
                    anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
                    accessibleName: bar.dockExpanded
                        ? "Close Colosseum taskbar" : "Open Colosseum taskbar"
                    focusRadius: bar.dockExpanded ? 14 : 24
                    onTriggered: {
                        bar.open = !bar.dockExpanded
                        bar.autoRevealed = false
                        idleTimer.stop()
                    }
                }
            }

            // ---- Vault: the permanent folder door — opens the "On this machine" full page (Slice 10).
            //      ALWAYS visible (unlike the open-only page controls), so it rides in the closed
            //      capsule beside the arch; the dock widens to closedWidth to hold both. The door's
            //      alive state (Slice 15): quiet gold dot while a scan runs, ≥2s glow on a live-shelf
            //      landing — painted from VaultLibrary.scanning + the arrivalTick clock, no counts
            //      (spec §3). The component owns the doorState machine (tested by tst_vault_door). ----
            VaultDoor {
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                active: bar.vaultActive
                scanning: (typeof VaultLibrary !== "undefined") ? VaultLibrary.scanning : false
                arrivalTick: (typeof VaultLibrary !== "undefined")
                             ? (VaultLibrary.liveArrival, VaultLibrary.arrivalTick) : 0
                onClicked: bar.vaultClicked()
            }

            Item {
                id: collectionsSlot
                objectName: "taskbarCollections"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: collectionsDeck.lit ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                }
                Rectangle {   // active-page underline, same gold language as session tiles
                    visible: bar.collectionsActive
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: 20; height: 3; radius: 2
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
                }
                KeyboardAction {
                    id: collectionsInput
                    objectName: "taskbarCollectionsAction"
                    anchors.fill: parent
                    focusOnPointer: false
                    anchors.leftMargin: -touchMetrics.targetInset(parent.width)
                    anchors.rightMargin: -touchMetrics.targetInset(parent.width)
                    anchors.topMargin: -touchMetrics.targetInset(parent.height)
                    anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
                    accessibleName: "Your Collections"
                    accessibleDescription: "Open your named collections"
                    focusRadius: 24
                    onTriggered: {
                        const viaPointer = activationFocusReason === Qt.MouseFocusReason
                        if (viaPointer && bar.collectionsActive && activeFocus) focus = false
                        bar.collectionsClicked(viaPointer)
                    }
                }
            }

            // ---- Open Media: hand the app a local file (Open Media…, Vault Slice 8) ----
            // An ACTION, not a page: no active-underline, no badge — just icon + hover.
            Item {
                objectName: "taskbarOpenMedia"
                opacity: bar.localMediaAvailable ? 1 : 0.45
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.legacyExpanded
                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: openMediaInput.interactionActive ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                }
                Image {
                    anchors.centerIn: parent
                    width: 21; height: 21
                    source: "../assets/icons/open-media.svg"
                    fillMode: Image.PreserveAspectFit
                    opacity: openMediaInput.interactionActive ? 1 : 0.75
                }
                KeyboardAction {
                    id: openMediaInput
                    objectName: "taskbarOpenMediaAction"
                    enabled: bar.localMediaAvailable
                    anchors.fill: parent
                    accessibleName: bar.localMediaAvailable ? qsTr("Open media") : qsTr("Open media unavailable")
                    accessibleDescription: bar.localMediaAvailable ? "" : bar.localMediaUnavailableReason
                    focusRadius: 24
                    onTriggered: bar.requestOpenMedia()
                }
                // Recent disclosure (Slice 9): the corner caret opens the remembered-files list;
                // the icon itself still opens the picker (Slice 8 preserved). Declared after omMa
                // so its click wins in the corner it occupies.
                Rectangle {
                    objectName: "openRecentDisclosure"
                    width: 15; height: 15; radius: 4
                    anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.rightMargin: -1; anchors.bottomMargin: -1
                    color: recentInput.interactionActive ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0.10, 0.10, 0.13, 0.95)
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.22)
                    Canvas {
                        anchors.centerIn: parent; width: 9; height: 6
                        onPaint: {
                            var ctx = getContext("2d"); ctx.reset()
                            ctx.strokeStyle = "#cfcfd6"; ctx.lineWidth = 1.4; ctx.lineCap = "round"
                            ctx.beginPath(); ctx.moveTo(1, 1); ctx.lineTo(4.5, 4.5); ctx.lineTo(8, 1); ctx.stroke()
                        }
                    }
                    KeyboardAction {
                        id: recentInput
                        objectName: "taskbarOpenRecentAction"
                        enabled: bar.localMediaAvailable
                        anchors.fill: parent
                        accessibleName: bar.localMediaAvailable ? qsTr("Open recent media") : qsTr("Recent media unavailable")
                        accessibleDescription: bar.localMediaAvailable ? "" : bar.localMediaUnavailableReason
                        focusRadius: 4
                        focusInset: -2
                        onTriggered: bar.openRecentRequested()
                    }
                }
                HoverHandler { id: localMediaHover; enabled: !bar.localMediaAvailable; cursorShape: Qt.ArrowCursor }
            }

            // ---- Watch Party: Room ID join lives outside immersive Player 1 so
            // accountless users always have a route into a private room. This is an
            // action, not a page; the join sheet owns its temporary input state.
            Item {
                id: watchPartyJoinAction
                objectName: "taskbarWatchPartyJoin"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.legacyExpanded
                readonly property bool atlasActive: bar.watchPartyJoinOpen

                Rectangle {
                    objectName: "taskbarWatchPartyJoinSurface"
                    property bool activeState: watchPartyJoinAction.atlasActive
                    anchors.fill: parent
                    radius: 24
                    color: watchPartyJoinAction.atlasActive || watchPartyInput.interactionActive || watchPartyJoinAction.activeFocus
                           ? Qt.rgba(1, 1, 1, 0.15)
                           : Qt.rgba(1, 1, 1, 0.055)
                    border.width: watchPartyJoinAction.atlasActive || watchPartyJoinAction.activeFocus ? 1 : 0
                    border.color: theme.gold
                }

                Item {
                    objectName: "taskbarWatchPartyJoinGlyph"
                    property bool activeState: watchPartyJoinAction.atlasActive
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    opacity: watchPartyJoinAction.atlasActive || watchPartyInput.interactionActive ? 1 : 0.75
                    // Two seats facing one screen.
                    Image {
                        anchors.fill: parent
                        sourceSize.width: 44; sourceSize.height: 44
                        source: "../assets/icons/watch-party.svg"
                        fillMode: Image.PreserveAspectFit
                    }
                }

                KeyboardAction {
                    id: watchPartyInput
                    anchors.fill: parent
                    accessibleName: "Join Watch Party"
                    focusRadius: 24
                    onTriggered: bar.watchPartyJoinClicked()
                }
            }

            // ---- Downloads: lives beside the Colosseum icon (ratified 2026-07-04) ----
            Item {
                id: downloadsAction
                // Visibility phase 2, Slice J1-Manga: the taskbar dock had no stable name for
                // this control (ledger 2026-08-13: "Main.qml Automation Surface... TankobanWorld
                // and WorldPage Have Zero" — the same gap reaches this button). Named so an
                // isolated journey can reach the Downloads page the same way taskbarOpenMedia
                // already reaches the Open Media control (vault_launch_smoke.json precedent).
                objectName: "taskbarDownloads"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.showDownloads
                activeFocusOnTab: visible
                Accessible.role: Accessible.Button
                Accessible.name: "Downloads"
                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: downloadsInput.interactionActive || bar.downloadsActive ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                }
                AppTile {
                    anchors.fill: parent
                    anchors.margins: 9      // 30 px tile inside the launcher's bubble
                    face: theme.dockDownloadsTile
                    deep: theme.dockDownloadsTileDeep
                    iconSource: "../assets/icons/lucide/download.svg"
                    lit: downloadsInput.interactionActive || bar.downloadsActive
                }
                Rectangle {   // active-page underline, same gold language as session tiles
                    visible: bar.downloadsActive
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: 20; height: 3; radius: 2
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
                }
                Rectangle {   // live-jobs badge
                    visible: bar.downloadsBadge > 0
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.topMargin: 2; anchors.rightMargin: 2
                    width: Math.max(17, badgeT.implicitWidth + 8); height: 17; radius: 9
                    color: "#f0c44a"
                    Text { id: badgeT; anchors.centerIn: parent
                           text: bar.downloadsBadge
                           color: "#141207"; font.pixelSize: 11; font.weight: Font.Bold }
                }
                KeyboardAction {
                    id: downloadsInput
                    objectName: "taskbarDownloadsAction"
                    anchors.fill: parent
                    focusOnPointer: false
                    accessibleName: "Downloads"
                    focusRadius: 24
                    onTriggered: {
                        if (activationFocusReason === Qt.MouseFocusReason && bar.downloadsActive && activeFocus)
                            focus = false
                        bar.downloadsClicked()
                    }
                }
                Keys.onReturnPressed: bar.downloadsClicked()
                Keys.onEnterPressed: bar.downloadsClicked()
                Keys.onSpacePressed: bar.downloadsClicked()
            }

            Item {
                objectName: bar.vinylHudAvailable ? "taskbarVinylHud" : ""
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.vinylHudAvailable
                enabled: bar.vinylHasMedia
                opacity: enabled ? 1 : 0.4
                Accessible.role: Accessible.Button
                Accessible.name: vinylHudInput.accessibleName
                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: vinylHudInput.interactionActive || bar.vinylHudOpen ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                    border.width: vinylHudInput.activeFocus ? 1 : 0
                    border.color: theme.gold
                }
                Image {
                    anchors.centerIn: parent
                    width: 21; height: 21
                    visible: !songCover.ready
                    source: "../assets/icons/music.svg"
                    fillMode: Image.PreserveAspectFit
                    opacity: bar.vinylHudOpen ? 1 : 0.75
                }
                RoundedPosterImage {
                    id: songCover
                    objectName: "dockSongCover"
                    anchors.centerIn: parent
                    width: 30; height: 30; radius: 8
                    visible: ready
                    sources: bar.vinylCover ? [bar.vinylCover] : []
                }
                Rectangle {
                    objectName: "taskbarVinylHudUnderline"
                    visible: bar.vinylHudOpen
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: 20; height: 3; radius: 2
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
                }
                Rectangle {
                    objectName: "taskbarVinylHudPlayingDot"
                    visible: bar.vinylHasMedia && bar.vinylPlaying && !bar.vinylHudOpen
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.topMargin: 5; anchors.rightMargin: 5
                    width: 6; height: 6; radius: 3
                    color: "#f0c44a"
                }
                KeyboardAction {
                    id: vinylHudInput
                    readonly property var record: ({ id: "vinyl-hud" })
                    onHoveredChanged: {
                        if (touchMetrics.androidHost || bar.portraitDock) return
                        if (hovered) preview.aim(vinylHudInput)
                        else previewLeave.restart()
                    }
                    longPressEnabled: touchMetrics.androidHost || bar.portraitDock
                    onLongPressed: { preview.aim(vinylHudInput); preview.sessionId = record.id }
                    Keys.onDeletePressed: bar.closeVinylRequested()
                    objectName: "taskbarVinylHudAction"
                    anchors.fill: parent
                    focusOnPointer: !bar.pickerScene
                    accessibleName: !bar.vinylHasMedia ? qsTr("Player, nothing playing")
                        : bar.vinylPlaying ? qsTr("Player, playing") : qsTr("Player")
                    focusRadius: 24
                    spaceActivates: true
                    onTriggered: bar.vinylHudClicked(activationFocusReason === Qt.MouseFocusReason)
                }
            }

            // ---- Extensions: the store, beside Downloads (ratified 2026-07-05) ----
            Item {
                id: extensionsAction
                objectName: "taskbarExtensions"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.legacyExpanded || (!!bar.pickerScene && bar.extensionsActive)
                activeFocusOnTab: visible
                Accessible.role: Accessible.Button
                Accessible.name: "Extensions"
                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: extensionsInput.interactionActive || bar.extensionsActive ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                    border.width: extensionsInput.activeFocus ? 1 : 0
                    border.color: theme.gold
                }
                Image {
                    anchors.centerIn: parent
                    width: 21; height: 21
                    source: "../assets/icons/extensions.svg"
                    fillMode: Image.PreserveAspectFit
                    opacity: bar.extensionsActive ? 1 : 0.75
                }
                Rectangle {   // active-page underline, same gold language as session tiles
                    visible: bar.extensionsActive
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: 20; height: 3; radius: 2
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
                }
                KeyboardAction {
                    id: extensionsInput
                    anchors.fill: parent
                    focusOnPointer: !bar.pickerScene
                    accessibleName: "Extensions"
                    focusRadius: 24
                    onTriggered: bar.extensionsClicked()
                }
                Keys.onReturnPressed: bar.extensionsClicked()
                Keys.onEnterPressed: bar.extensionsClicked()
                Keys.onSpacePressed: bar.extensionsClicked()
            }

            // ---- Your Colosseum: activity timeline, monthly highlights, and lifetime stats.
            //      The laurel: your record in the arena. ----
            Item {
                id: historyStatsAction
                objectName: "taskbarHistoryStats"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.legacyExpanded || (!!bar.pickerScene && bar.historyStatsActive)
                Rectangle {
                    objectName: "taskbarHistoryStatsSurface"
                    anchors.fill: parent
                    radius: 24
                    color: historyStatsInput.interactionActive || bar.historyStatsActive
                           ? Qt.rgba(1, 1, 1, 0.15)
                           : Qt.rgba(1, 1, 1, 0.055)
                    border.width: historyStatsInput.activeFocus ? 1 : 0
                    border.color: theme.gold
                }
                Image {
                    objectName: "taskbarHistoryStatsIcon"
                    anchors.centerIn: parent
                    width: 21
                    height: 21
                    sourceSize.width: 42; sourceSize.height: 42
                    source: "../assets/icons/your-colosseum-laurel.svg"
                    fillMode: Image.PreserveAspectFit
                    opacity: bar.historyStatsActive ? 1 : 0.75
                }
                Rectangle {
                    visible: bar.historyStatsActive
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 4
                    width: 20
                    height: 3
                    radius: 2
                    color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
                }
                KeyboardAction {
                    id: historyStatsInput
                    objectName: "taskbarHistoryStatsInput"
                    anchors.fill: parent
                    focusOnPointer: !bar.pickerScene
                    accessibleName: bar.activityLabel
                    spaceActivates: true
                    focusRadius: 24
                    onTriggered: bar.historyStatsClicked()
                }
            }

            KeyboardAction {
                id: screenshotInput
                objectName: "taskbarScreenshotAction"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.screenshotAvailable
                focusOnPointer: false
                focusRadius: 24
                spaceActivates: true
                accessibleName: qsTr("Take screenshot")
                onTriggered: bar.screenshotRequested()

                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: screenshotInput.interactionActive ? Qt.rgba(1, 1, 1, 0.15)
                                                             : Qt.rgba(1, 1, 1, 0.055)
                }
                Image {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    source: screenshotInput.visible ? "../assets/icons/lucide/camera.svg" : ""
                    fillMode: Image.PreserveAspectFit
                }
            }

            KeyboardAction {
                id: recorderInput
                objectName: "taskbarRecorderAction"
                Layout.preferredWidth: 48
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                visible: bar.recorderAvailable
                enabled: !bar.recorderBusy || bar.recorderRecording
                focusOnPointer: false
                focusRadius: 24
                spaceActivates: true
                accessibleName: bar.recorderRecording ? qsTr("Stop video recording") : qsTr("Record video")
                onTriggered: bar.recorderRequested()

                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: recorderInput.interactionActive ? Qt.rgba(1, 1, 1, 0.15)
                                                           : Qt.rgba(1, 1, 1, 0.055)
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: bar.recorderRecording ? 14 : 18
                    height: width
                    radius: bar.recorderRecording ? 2 : width / 2
                    color: bar.recorderRecording ? "#ff535e" : "transparent"
                    border.width: bar.recorderRecording ? 0 : 2
                    border.color: "#f2f4f8"

                    // Keep presenting frames for window capture when Vinyl is visually still.
                    SequentialAnimation on opacity {
                        running: bar.recorderBusy
                        loops: Animation.Infinite
                        OpacityAnimator { from: 1; to: 0.65; duration: 500 }
                        OpacityAnimator { from: 0.65; to: 1; duration: 500 }
                    }
                }
            }

            // Open titles: cover and name, right of a second gold divider until they are closed.
            Row {
                id: sessionTiles
                objectName: "taskbarSessionTiles"
                Layout.fillWidth: true
                Layout.preferredHeight: 48
                Layout.alignment: Qt.AlignVCenter
                Layout.leftMargin: bar.titlesShown ? bar.titlesGap : 0
                spacing: 6
                opacity: bar.titlesShown ? 1 : 0
                enabled: bar.titlesShown

                readonly property bool compact: bar.portraitDock
                readonly property real budget: Math.max(48,
                    bar.pickerWidth - bar.appsWidth - dockRow.spacing - bar.titlesGap)
                readonly property int places: Math.max(1, Math.min(99,
                    Math.floor((budget + spacing) / (48 + spacing))))
                readonly property int piled: bar.openTitles.length > places
                    ? bar.openTitles.length - places + 1 : 0
                readonly property var shown: bar.openTitles.slice(piled)
                property var widths: []
                function fit() {
                    const natural = []
                    for (let i = 0; i < titleRepeater.count; i++)
                        natural.push(titleRepeater.itemAt(i)?.naturalWidth || 48)
                    const room = budget - (piled ? 54 : 0) - spacing * Math.max(0, natural.length - 1)
                    widths = OpenTitles.fitWidths(natural, room, 48)
                }
                onBudgetChanged: Qt.callLater(fit)
                onShownChanged: Qt.callLater(fit)

                Item {   // more titles than the dock has room for: the oldest share one place
                    id: pile
                    objectName: "taskbarTitlePile"
                    visible: sessionTiles.piled > 0
                    width: 48; height: 48
                    Rectangle {
                        anchors.fill: parent
                        radius: 24
                        color: pileInput.interactionActive ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
                    }
                    Item {
                        id: pileFace
                        x: 9; y: 9
                        width: 30; height: 30
                        Repeater {
                            model: pile.visible ? bar.openTitles.slice(0, sessionTiles.piled).slice(-3) : []
                            RoundedPosterImage {
                                required property var modelData
                                required property int index
                                x: 8 - index * 4; y: 3
                                width: 24; height: 24
                                radius: 7
                                sources: [bar.describeSession(modelData).cover].filter(url => !!url)
                            }
                        }
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 2
                        width: Math.max(16, pileCount.implicitWidth + 8); height: 16; radius: 8
                        color: Qt.rgba(0.10, 0.10, 0.13, 0.95)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.22)
                        Text {
                            id: pileCount
                            anchors.centerIn: parent
                            text: sessionTiles.piled
                            color: "#f1f1f4"
                            font.pixelSize: 9
                            font.weight: Font.DemiBold
                        }
                    }
                    KeyboardAction {
                        id: pileInput
                        anchors.fill: parent
                        focusRadius: 24
                        accessibleName: qsTr("%n more open", "", sessionTiles.piled)
                        onTriggered: fan.openFor(pile, bar.openTitles.slice(0, sessionTiles.piled), pileInput)
                    }
                }

                Repeater {
                    id: titleRepeater
                    model: sessionTiles.shown
                    delegate: DockOpenTitle {
                        id: title
                        required property var modelData
                        required property int index
                        objectName: "taskbarTitle_" + modelData.id
                        record: modelData
                        info: bar.describeSession(modelData)
                        compact: sessionTiles.compact
                        current: modelData.id === bar.activeId
                        playing: modelData.id === bar.playableId && bar.playableSounding
                        landing: modelData.id === bar.landingId
                        touchHost: touchMetrics.androidHost || bar.portraitDock
                        width: sessionTiles.widths[index] || 48
                        onNaturalWidthChanged: Qt.callLater(sessionTiles.fit)
                        onOpened: bar.openTitle(modelData.id)
                        onClosed: bar.closeRequested(modelData.id)
                        onHeld: fan.openFor(title, [modelData], title)
                        onHoveredChanged: {
                            if (touchHost) return
                            if (hovered) preview.aim(title)
                            else previewLeave.restart()
                        }
                    }
                }
            }

        }

        Rectangle {
            objectName: "taskbarTitlesDivider"
            visible: bar.titlesShown
            x: dockRow.x + sessionTiles.x - Math.round((bar.titlesGap + dockRow.spacing) / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: 1; height: 30
            color: Qt.rgba(0.94, 0.77, 0.29, 0.42)
        }
    }

    DockPagePreview {
        id: preview
        z: 4
        property Item title: null
        readonly property var record: bar.openTitles.find(each => each.id === sessionId) || null
        function aim(item) {
            previewLeave.stop()
            title = item
            if (shown) sessionId = item.record.id
            else previewArrive.restart()
        }
        y: dock.y - height - 8
        readonly property bool music: sessionId === vinylHudInput.record.id
        info: music ? { name: bar.vinylTitle || qsTr("Music"), cover: bar.vinylCover }
                    : record ? bar.describeSession(record) : ({})
        picture: record ? bar.pagePicture(record.id) : ""
        shown: (music ? bar.vinylHasMedia : !!record) && !fan.visible && bar.visible
        canPlay: !!record && sessionId === bar.playableId
        playing: canPlay && bar.playableSounding
        onSessionIdChanged: if (title && sessionId.length) {
            const middle = title.mapToItem(bar, title.width / 2, 0).x
            x = Math.round(Math.max(bar.leftEdge, Math.min(bar.width - bar.leftEdge - width, middle - width / 2)))
        }
        onHoveredChanged: hovered ? previewLeave.stop() : previewLeave.restart()
        onOpened: {
            if (music) { sessionId = ""; bar.vinylHudClicked(true) }
            else bar.openTitle(sessionId)
        }
        onClosed: {
            if (music) { sessionId = ""; bar.closeVinylRequested() }
            else bar.closeRequested(sessionId)
        }
        onPlayToggled: bar.playToggleRequested(sessionId)
    }
    Timer {
        id: previewArrive
        interval: 200
        onTriggered: if (preview.title && preview.title.hovered) preview.sessionId = preview.title.record.id
    }
    Timer {
        id: previewLeave
        interval: 180
        onTriggered: if (!preview.hovered && !(preview.title && preview.title.hovered)) preview.sessionId = ""
    }

    Rectangle {
        id: fan
        z: 3
        property var sessions: []
        width: 292
        visible: false
        property Item invoker: null
        height: fanCol.implicitHeight + 16
        radius: 18
        color: Qt.rgba(0.04, 0.04, 0.06, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)

        HoverHandler {
            id: fanHover
            onHoveredChanged: if (hovered && bar.autoRevealed) idleTimer.restart()
        }

        function openFor(tile, nextSessions, invoker) {
            fan.sessions = nextSessions
            fan.invoker = invoker
            var point = tile.mapToItem(bar, 0, 0)
            fan.x = Math.min(Math.max(bar.leftEdge, point.x), bar.width - fan.width - bar.leftEdge)
            fan.y = dock.y - fan.height - 8
            fan.visible = true
            Qt.callLater(function() {
                var first = fanRepeater.itemAt(0)
                if (first) first.forceActiveFocus(Qt.TabFocusReason)
            })
        }
        function closeAndRestore() {
            fan.visible = false
            var target = fan.invoker
            fan.invoker = null
            if (target && target.visible && target.enabled)
                Qt.callLater(function() { target.forceActiveFocus(Qt.BacktabFocusReason) })
        }
        Keys.onEscapePressed: fan.closeAndRestore()

        Column {
            id: fanCol
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4

            Repeater {
                id: fanRepeater
                model: fan.sessions
                delegate: Rectangle {
                    id: fanRow
                    required property var modelData
                    width: parent.width
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: bar.describeSession(modelData).name || "Session"
                    Accessible.description: "Enter opens this session. Delete closes it."
                    height: touchMetrics.androidHost ? 52 : 40
                    radius: 10
                    color: rowMa.containsMouse || fanRow.activeFocus ? Qt.rgba(1, 1, 1, 0.12) : "transparent"

                    Keys.onReturnPressed: fanRow.activateSession()
                    Keys.onEnterPressed: fanRow.activateSession()
                    Keys.onSpacePressed: fanRow.activateSession()
                    Keys.onDeletePressed: {
                        bar.closeRequested(fanRow.modelData.id)
                        fan.closeAndRestore()
                    }
                    function activateSession() {
                        bar.openTitle(fanRow.modelData.id)
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 60
                        elide: Text.ElideRight
                        text: bar.describeSession(modelData).name
                        color: "#eaeaef"
                        font.pixelSize: 13
                    }

                    Item {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        z: 1   // close outranks rowMa (declared later, fills the whole row)
                        width: touchMetrics.androidHost ? 44 : 24
                        height: touchMetrics.androidHost ? 44 : 24

                        Rectangle {
                            width: 11; height: 1.4; radius: 1
                            color: closeMa.containsMouse ? "#efc15a" : "#9a9aa4"
                            anchors.centerIn: parent
                            rotation: 45
                        }

                        Rectangle {
                            width: 11; height: 1.4; radius: 1
                            color: closeMa.containsMouse ? "#efc15a" : "#9a9aa4"
                            anchors.centerIn: parent
                            rotation: -45
                        }

                        MouseArea {
                            id: closeMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                bar.closeRequested(modelData.id)
                                fan.closeAndRestore()
                            }
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            fanRow.activateSession()
                        }
                    }
                }
            }
        }
    }
}
