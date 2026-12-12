// TopBar — the shared Colosseum shell chrome: clock/date · library pills · system icons.
// ONE source for the top bar across the home AND every world page.
//   activeMedium == ""   → HOME: no pill is selected (the no-selection rule).
//   activeMedium == "X"  → WORLD: pill X carries the gold selected accent, and a "‹ Home"
//                          affordance appears at the left.
// Emits intent signals; the host (home / world) decides what navigation happens.

import QtQuick
import QtQuick.Window
import ".."

Item {
    id: bar

    // Arrow keys behave like a D-pad inside the visible chrome. At a directional
    // boundary the event stays unaccepted so the owning page can move into content.
    KeyboardSpatialNavigator {
        id: spatialNav
        root: bar
        onBoundaryRequested: (key, fromItem) => bar.boundaryArrowRequested(key, fromItem)
    }

    required property Item backdrop          // wallpaper to composite the pills' glass over
    property string activeMedium: ""         // "" = home / no selection
    property bool backOnly: false            // Extensions: only Back, no clock, pills or system icons
    // With backOnly, the page names itself beside the arrow (as Your Colosseum does).
    property string pageTitle: ""
    property string pageTitleFont: ""
    property string pageSubtitle: ""
    // Retained world pages stay instantiated for state preservation, but hidden bars must not
    // keep their live clock timer waking the GUI every second.
    property bool lifecycleActive: true
    // Android keeps the shared shell, but desktop window chrome has no meaning there.
    // This is writable so the viewport harness can exercise Android geometry on desktop CI.
    property bool androidHost: Qt.platform.os === "android"
    AdaptiveLayout { id: adaptive; androidHost: bar.androidHost; viewportWidth: bar.width }
    readonly property bool compactLayout: adaptive.compactChrome
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    readonly property bool compactPills: !televisionMode && (compactLayout || width < 1100
        || Window.window?.phonePreviewActive === true || (androidHost && Window.window?.height < 600))
    readonly property string layoutClass: adaptive.layoutClass
    readonly property bool desktopWindowControlsVisible: !bar.androidHost
    property string clock: "8:29"
    property string ampm: "PM"
    property string date: "Wednesday, June 24"
    property var accountController:
        typeof AccountController !== "undefined" ? AccountController : null
    readonly property string accountUsername: accountController && accountController.username || ""
    readonly property bool accountPresent: accountController
        && (accountController.mode === "signedIn"
            || accountController.mode === "offline")
    readonly property bool televisionMode: {
        const w = bar.Window.window
        return !!(w && w["televisionMode"] === true)
    }

    function isInside(item) {
        var p = item
        while (p) {
            if (p === bar) return true
            p = p.parent
        }
        return false
    }
    function focusFromActive(forward, stayInside) {
        const w = bar.Window.window
        const from = w ? w.activeFocusItem : null
        if (!from || !bar.isInside(from)) return false
        var target = from.nextItemInFocusChain(forward)
        var guard = 0
        while (target && target !== from && guard++ < 48) {
            if (target.visible && target.enabled && target.activeFocusOnTab) {
                if (stayInside && !bar.isInside(target)) return false
                target.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason)
                return true
            }
            target = target.nextItemInFocusChain(forward)
        }
        return false
    }
    function moveHorizontalFocus(forward) { return bar.focusFromActive(forward, true) }
    function moveVerticalFocus(forward) { return bar.focusFromActive(forward, false) }
    function focusFirst() {
        var target = bar.nextItemInFocusChain(true)
        var guard = 0
        while (target && target !== bar && guard++ < 32) {
            if (bar.isInside(target) && target.visible && target.enabled && target.activeFocusOnTab) {
                target.forceActiveFocus(Qt.TabFocusReason)
                return true
            }
            target = target.nextItemInFocusChain(true)
        }
        return false
    }

    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => {
        if (!bar.televisionMode) {
            spatialNav.handle(event)
            return
        }
        if (event.key === Qt.Key_Left) event.accepted = bar.moveHorizontalFocus(false)
        else if (event.key === Qt.Key_Right) event.accepted = bar.moveHorizontalFocus(true)
        else if (event.key === Qt.Key_Up) event.accepted = bar.moveVerticalFocus(false)
        else if (event.key === Qt.Key_Down) event.accepted = bar.moveVerticalFocus(true)
    }

    signal mediumSelected(string medium)
    signal homeRequested()
    signal searchClicked()
    signal settingsClicked()
    signal wallpaperClicked()
    signal accountClicked(real anchorRight, real anchorBottom)
    // Shared hosts wire this intent even though Android has no DLNA button.
    signal dlnaClicked(real anchorRight, real anchorBottom)
    signal fullscreenClicked()
    signal minimizeClicked()
    signal powerClicked()
    signal updateClicked()
    signal trackersClicked()
    signal boundaryArrowRequested(int key, Item fromItem)

    // Third-party trackers door (AniList, MAL, Trakt, Simkl...). Unlike Stremio it is not one
    // provider and it serves every world, so it gets a provider-neutral mark in all of them.
    // Hosts that wire trackersClicked opt in; other TopBar hosts (reader, player) stay unchanged.
    property bool utilityActionsInPicker: false
    property bool trackersEnabled: false
    property bool trackersActive: false
    // Aggregate sync state -> dot colour. No dot when nothing is connected, so the icon
    // never nags someone who doesn't use trackers.
    readonly property string trackersDotState: {
        if (typeof TrackerSyncCenter === "undefined" || !TrackerSyncCenter)
            return ""
        var state = TrackerSyncCenter.aggregateState || ({})
        var status = String(state.status || "Empty")
        if (status === "Attention" || status === "Owner unavailable")
            return "error"
        if (status === "Empty" && Number(state.connectedCount || 0) === 0)
            return ""
        if (status === "Healthy")
            return "ok"
        return "pending"
    }
    // Android has no trackers button; Sync lives on the Profile tab. Kept so shared callers stay valid.
    function focusTrackersButton() {}

    // Update availability flags (home only): drive the silver badge on the home
    // Update glyph the same way the taskbar badge pulses on updateUnseen. Bound
    // from Main.qml's Updates singleton; inert on worlds (the glyph is hidden).
    property bool updateAvailable: false
    property bool updateUnseen: false
    property bool reducedMotion: false

    // Glyph state only — the toggle ACTION stays with the host (Main.qml drives
    // WindowMode.toggleShellMode, the same authority as A5's F11 door). Reading
    // the global context property here keeps both TopBar instances honest
    // without threading state through two hosts.
    readonly property bool shellWindowed:
        typeof WindowMode !== "undefined" && WindowMode.shellWindowed

    // Narrow Android no longer needs the compact layout's second row once S1 replaces world pills.
    implicitHeight: bar.televisionMode ? 68
                    : (bar.androidHost && bar.width < 840 ? 56 : adaptive.topBarHeight)

    Theme { id: theme }

    // ---- live wall clock: the bar owns its own time, so the home page AND every
    //      world / reader / player page that reuses this chrome show the real minute
    //      instead of the build-day placeholder above. Ticks each second so the minute
    //      rolls over promptly; identical string sets are no-op notifies. ----
    function refreshClock() {
        const now = new Date()
        const h = now.getHours()
        const m = now.getMinutes()
        let h12 = h % 12; if (h12 === 0) h12 = 12
        bar.clock = h12 + ":" + (m < 10 ? "0" + m : m)
        bar.ampm = h < 12 ? "AM" : "PM"
        bar.date = Qt.formatDate(now, "dddd, MMMM d")
    }
    Timer {
        interval: 1000; running: bar.lifecycleActive; repeat: true; triggeredOnStart: true
        onTriggered: bar.refreshClock()
    }

    // ---- inline: a system icon button (Image renders the local SVG reliably; tint via opacity) ----
    component SysIcon: Item {
        id: sysRoot
        property url source
        property string accessibleName: ""
        property bool showLabel: false
        signal clicked()
        width: showLabel ? 82 : 22; height: 22
        Image {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 22
            source: sysRoot.source
            sourceSize.width: bar.televisionMode ? 30 : 22; sourceSize.height: bar.televisionMode ? 30 : 22
            fillMode: Image.PreserveAspectFit
            opacity: input.interactionActive ? 1.0 : 0.72
        }
        Text {
            visible: sysRoot.showLabel
            anchors.left: parent.left
            anchors.leftMargin: 30
            anchors.verticalCenter: parent.verticalCenter
            text: sysRoot.accessibleName
            color: input.interactionActive ? theme.ink : theme.inkDim
            font.family: theme.ui
            font.pixelSize: 14
        }
        KeyboardAction {
            id: input
            anchors.fill: parent
            accessibleName: sysRoot.accessibleName
            focusRadius: bar.televisionMode ? 9 : 6
            onTriggered: sysRoot.clicked()
        }
    }

    readonly property int pickerChromeGap: 8
    readonly property bool pickerIconsOnly: narrowPortrait || (!androidHost && !backOnly
        && pillsRow.namedWidth + 2 * pickerChromeGap > systemChrome.x - leftCluster.width)

    component Pill: NavigationPill {
        objectName: "modePill_" + label
        inputObjectName: "modePillFocus_" + label
        active: !comingSoon && bar.activeMedium === label
        iconKey: label.toLowerCase()
        readonly property int namedIconSize: bar.compactPills ? 28 : 34
        readonly property int namedPadding: bar.compactPills ? 13 : 15
        readonly property real namedWidth: widthWithLabel(namedIconSize, namedPadding, adaptive.touchTargetSize)
        iconsOnly: bar.pickerIconsOnly
        iconSize: bar.narrowPortrait ? 32 : namedIconSize
        iconSpacing: bar.compactPills ? 6 : 8
        showStatus: !bar.narrowPortrait && !bar.androidHost
        minimumWidth: iconsOnly ? Math.max(44, adaptive.touchTargetSize) : adaptive.touchTargetSize
        horizontalPadding: iconsOnly ? 6 : namedPadding
        hoverToolTip: !bar.androidHost
        minimumTouchHeight: adaptive.touchTargetSize
        implicitHeight: iconsOnly ? Math.max(44, adaptive.touchTargetSize) : faceHeight
        faceHeight: iconsOnly ? 38 : (bar.compactPills ? 34 : 40)
        labelSize: bar.compactPills ? 13 : 14
        onTriggered: bar.mediumSelected(label)
    }

    // ---- left: "‹ Home" (world only) + clock/date ----
    Row {
        id: leftCluster
        x: 0
        y: bar.compactLayout ? 7 : Math.round((bar.height - height) / 2)
        spacing: bar.compactLayout ? 10 : 18
        BackAction {
            // world-root variant: destination label, dim→bright hover (never gold up here)
            // Android has no Home to go back to; a back-only title page keeps its arrow.
            visible: bar.activeMedium !== "" && !(bar.androidHost && !bar.backOnly)
            label: bar.backOnly && bar.pageTitle.length ? "" : "Home"
            tip: bar.backOnly && bar.pageTitle.length ? qsTr("Back") : ""
            labelSize: 14
            idleColor: theme.inkDim
            hoverColor: theme.ink
            anchors.verticalCenter: parent.verticalCenter
            onTriggered: bar.homeRequested()
        }
        Column {
            visible: bar.backOnly && bar.pageTitle.length > 0
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Text {
                objectName: "topBarPageTitle"
                text: bar.pageTitle
                color: theme.ink
                font.family: bar.pageTitleFont || theme.display
                font.pixelSize: 24
                font.weight: bar.pageTitleFont ? Font.DemiBold : Font.Normal
                Accessible.role: Accessible.Heading
            }
            Text {
                visible: bar.pageSubtitle.length > 0
                text: bar.pageSubtitle; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 11
            }
        }
        Column {
            visible: !bar.backOnly
            spacing: 3
            anchors.verticalCenter: parent.verticalCenter
            Row {
                spacing: 5
                Text { text: bar.clock; color: theme.ink; font.family: theme.display; font.pixelSize: bar.televisionMode ? 36 : (bar.compactLayout ? 19 : 32) }
                Text { text: bar.ampm; color: theme.inkDim; font.family: theme.ui; font.pixelSize: bar.televisionMode ? 18 : (bar.compactLayout ? 10 : 16)
                    anchors.bottom: parent.bottom; anchors.bottomMargin: bar.televisionMode ? 4 : (bar.compactLayout ? 2 : 4) }
            }
            Text { visible: bar.televisionMode || !bar.compactLayout; text: bar.date; color: theme.inkDim; font.family: theme.ui; font.pixelSize: bar.televisionMode ? 15 : 13 }
        }
    }

    // ---- center: library pills in a glass capsule ----
    Glass {
        // Android's phone/tablet shell owns world switching; desktop keeps the existing capsule.
        visible: !bar.backOnly && !bar.androidHost
        backdrop: bar.backdrop
        x: bar.narrowPortrait ? Math.round((bar.width - width) / 2)
            : Math.max(leftCluster.width + bar.pickerChromeGap,
                Math.min((bar.width - width) / 2, systemChrome.x - width - bar.pickerChromeGap))
        y: bar.compactLayout ? bar.height - height : Math.round((bar.height - height) / 2)
        radius: 999
        width: pillsRow.implicitWidth + 8
        height: bar.narrowPortrait ? 46 : (bar.compactPills ? 42 : 48)
        Row {
            id: pillsRow
            anchors.centerIn: parent
            spacing: bar.narrowPortrait ? 2 : 4
            readonly property real namedWidth: {
                const pills = children.filter(pill => pill.visible)
                return 8 + Math.max(0, pills.length - 1) * spacing
                    + pills.reduce((total, pill) => total + pill.namedWidth, 0)
            }
            Pill { label: "Tankoban" }
            Pill { label: "Biblio" }
            Pill { label: "Theatre" }
            Pill {
                label: "Vinyl"
                comingSoon: !((typeof VinylLiveEnabled !== "undefined" && VinylLiveEnabled)
                              || typeof AndroidVinylResolver !== "undefined")
            }
            Pill {
                label: "Feria"
                comingSoon: bar.Window.window?.feriaComingSoon !== false
                visible: bar.Window.window?.phonePreviewActive !== true && (!bar.narrowPortrait || !comingSoon)
            }
        }
    }

    // ---- right: system icons ----
    // Universal search is retired on home; the slot belongs to the Update glyph
    // there (the release chronicle entry, with a silver availability badge).
    // Worlds keep search — it is wired and functional in WorldPage.qml. The two
    // are gated on activeMedium, the same home/world discriminator BackAction
    // uses above, so only one is ever present in the slot.
    Row {
        id: systemChrome
        visible: !bar.backOnly
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: 20
        // Search — worlds only.
        SysIcon {
            // Retained worlds keep their TopBars alive together. Give each
            // non-Theatre search a world-specific name so Lanista can target
            // the visible Theatre search without matching a hidden sibling.
            objectName: bar.activeMedium === "Theatre" ? "topBarSearch"
                       : bar.activeMedium === "" ? "" : "topBarSearch_" + bar.activeMedium
            source: "../../assets/icons/search.svg"
            accessibleName: "Search"
            onClicked: bar.searchClicked()
            visible: bar.activeMedium !== ""
        }
        // Update — home only. Takes search's throne; the silver badge signals an
        // available release (pulse on unseen, steady once seen).
        Item {
            width: 22; height: 22
            visible: bar.activeMedium === ""
            opacity: updateInput.interactionActive ? 1.0 : 0.92
            objectName: "colosseumTopbarUpdateButton"
            Image {
                anchors.fill: parent
                source: "../../assets/icons/update.svg"
                sourceSize.width: 22; sourceSize.height: 22
                fillMode: Image.PreserveAspectFit
            }
            Rectangle {
                objectName: "colosseumTopbarUpdateBadge"
                visible: bar.updateAvailable
                anchors.top: parent.top; anchors.right: parent.right
                anchors.topMargin: -2; anchors.rightMargin: -2
                width: 9; height: 9; radius: 4.5
                color: "#f2f2ef"; border.width: 1; border.color: "#15151a"
                SequentialAnimation on scale {
                    running: bar.updateUnseen && bar.updateAvailable && !bar.reducedMotion
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation { to: 1.22; duration: 700; easing.type: Easing.InOutQuad }
                    NumberAnimation { to: 1.0; duration: 700; easing.type: Easing.InOutQuad }
                    PauseAnimation { duration: 900 }
                }
            }
            KeyboardAction {
                id: updateInput
                anchors.fill: parent
                accessibleName: bar.updateAvailable ? "Update available" : "Updates"
                focusRadius: 6
                onTriggered: bar.updateClicked()
            }
        }
        // Account identity (Bundle 8C first-light): gold-ringed initial when
        // signed in, quiet outline when not. Sits beside Update + Wallpapers.
        Item {
            id: accountButton
            width: 22
            height: 22
            objectName: "colosseumTopbarAccountButton"
            opacity: accountInput.interactionActive ? 1.0 : 0.92
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: bar.accountPresent
                    ? Qt.rgba(0.94, 0.77, 0.29, 0.16)
                    : "transparent"
                border.width: 1.5
                border.color: bar.accountPresent
                    ? Qt.rgba(0.94, 0.77, 0.29, 0.8)
                    : Qt.rgba(1, 1, 1, 0.38)
                Item {
                    objectName: "colosseumTopbarAccountGlyph"
                    anchors.centerIn: parent
                    width: 14; height: 14
                    visible: !bar.accountPresent || bar.accountUsername.length === 0
                    opacity: 0.82
                    Rectangle {
                        width: 5; height: 5; radius: 2.5
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 1
                        color: "#ffffff"
                    }
                    Rectangle {
                        width: 10; height: 6; radius: 3
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 7
                        color: "#ffffff"
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: bar.accountPresent && bar.accountUsername.length > 0
                    text: bar.accountUsername.charAt(0).toUpperCase()
                    color: "#f0df9a"
                    font.family: "Inter"
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
            KeyboardAction {
                id: accountInput
                objectName: "colosseumTopbarAccountInput"
                anchors.fill: parent
                focusOnPointer: false
                accessibleName: !bar.accountPresent ? qsTr("Account Centre")
                    : bar.accountUsername.length > 0 ? qsTr("Account: %1").arg(bar.accountUsername)
                    : qsTr("Your account")
                focusRadius: width / 2
                onTriggered: {
                    const anchor = accountButton.mapToItem(null, accountButton.width, accountButton.height)
                    bar.accountClicked(anchor.x, anchor.y)
                }
            }
        }
        // Android top bar: Search (worlds), Update (home), Account only. Trackers/Sync and
        // Wallpaper are reached from the Profile tab rows (PhoneShellHost.profileRows).
        SysIcon { visible: bar.desktopWindowControlsVisible; source: "../../assets/icons/minimize.svg"; accessibleName: "Minimize"; onClicked: bar.minimizeClicked() }
        // Fullscreen toggle (Hemanth 2026-07-16, supersedes the old never-☐ topbar
        // rule): glyph shows the ACTION — expand while windowed, contract while
        // fullscreen. Drives the same shell flip as the F11 developer door.
        SysIcon {
            visible: bar.desktopWindowControlsVisible
            source: bar.shellWindowed ? "../../assets/icons/fullscreen.svg"
                                      : "../../assets/icons/fullscreen-exit.svg"
            accessibleName: bar.shellWindowed ? "Enter fullscreen" : "Exit fullscreen"
            onClicked: bar.fullscreenClicked()
        }
        SysIcon { visible: bar.desktopWindowControlsVisible; source: "../../assets/icons/power.svg"; accessibleName: "Quit Colosseum"; onClicked: bar.powerClicked() }
    }
}
