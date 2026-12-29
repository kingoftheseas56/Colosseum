pragma ComponentBehavior: Bound

import QtQuick
import "PlayerFocusContainment.js" as FocusContainment

// Arc 41: semantic keyboard actions come from the shared root QML module.

Item {
    id: menu
    width: faceChip.width
    height: faceChip.height

    property bool panelOpen: false
    property var outputPlayer: null
    property var outputSettings: null
    readonly property bool hasOutput: !!outputSettings && !!outputPlayer && typeof outputPlayer.configureOutput === "function"
    property bool showOutput: false
    property bool compactPanel: false
    property var tracks: []
    property alias delegateModel: menu.tracks
    property string selectedId: ""
    property real delay: 0
    property alias syncValue: menu.delay
    property string icon: ""
    property string title: ""
    property string chipValue: ""      // native chrome: live value shown on the chip face
    property int count: (tracks || []).length
    property int panelWidth: 360
    property int panelHeight: 280
    property string emptyText: ""
    // Click-through fix (2026-07-15): host the popover on the full-screen chrome layer, like the
    // subtitle/speed/fill popovers, so rows above the short bottom dock stay clickable. Falls back
    // to the in-menu parent when no overlay is wired.
    property Item overlayParent: null
    property real popupTop: 0  // Desktop top HUD. Zero keeps the original bottom launcher.
    readonly property Item popup: audioPopover

    signal toggleRequested(bool wasOpen)
    signal trackPicked(string trackId)
    signal delaySet(real value)
    signal delayStep(real delta)
    signal resetDelay()

    readonly property bool tvPlayer: menu.Window.window?.televisionMode === true
    readonly property bool many: (tracks || []).length > 1
    property var focusReturnItem: null
    function restoreFocus() {
        var target = menu.focusReturnItem; menu.focusReturnItem = null
        Qt.callLater(function() { if (target && target.visible && target.enabled && target.forceActiveFocus) target.forceActiveFocus(Qt.TabFocusReason) })
    }

    function selectedRowIndex() {
        for (var i = 0; i < (menu.tracks || []).length; ++i)
            if (String(menu.tracks[i].id) === menu.selectedId || menu.tracks[i].selected === true) return i
        return (menu.tracks || []).length ? 0 : -1
    }
    function chooseTrack(index) {
        if (index < 0 || index >= (menu.tracks || []).length) return
        menu.trackPicked(String(menu.tracks[index].id))
        menu.panelOpen = false
    }
    onPanelOpenChanged: {
        menu.showOutput = false
        if (panelOpen) {
            if (menu.hasOutput) output.ensureStarted()
            var w = menu.Window.window; menu.focusReturnItem = w ? w.activeFocusItem : null
            Qt.callLater(function() {
                if (menu.tvPlayer && !menu.panelOpen) return
                audioList.currentIndex = menu.selectedRowIndex()
                if (menu.many) audioList.forceActiveFocus(Qt.PopupFocusReason)
                else if (menu.tvPlayer) audioSpatial.focusInSection(audioPopover, Qt.Key_Down, Qt.PopupFocusReason)
                else audioPopover.forceActiveFocus(Qt.PopupFocusReason)
            })
        } else if (menu.focusReturnItem) menu.restoreFocus()
    }

    function fmtSigned(value) {
        return (value >= 0 ? "+" : "") + Number(value).toFixed(2) + "s";
    }

    function rowLabel(track) {
        return track.label || track.title || track.lang || track.id || "Audio track";
    }

    function rowMeta(track) {
        // Tier 2 rich rows (2026-07-20): the builder pre-computes `tech` (codec · channels ·
        // bitrate for audio; codec · embedded/external for subs) reading mpv's dashed keys.
        // Fall back to the old inline derivation for any row without it.
        if (track.tech && String(track.tech).length)
            return String(track.tech);
        var parts = [];
        if (track.codec && String(track.codec).trim() !== "")
            parts.push(String(track.codec).toUpperCase());
        if (track.channels && String(track.channels).trim() !== "")
            parts.push(String(track.channels));
        if (track.default)
            parts.push("Default");
        return parts.join(" · ");
    }

    function clampX(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
    // Rise on the overlay centered-right on the chip, clamped to the window; falls back to the
    // in-menu placement when no overlay is wired (standalone/tests).
    function positionPanel(panel) {
        if (overlayParent) {
            var p = menu.mapToItem(overlayParent, 0, 0);
            if (menu.popupTop > 0) {
                panel.x = clampX(p.x + (menu.width - panel.width) / 2, 12, overlayParent.width - panel.width - 12)
                panel.y = menu.popupTop
                return
            }
            panel.x = clampX(p.x + menu.width - panel.width, 10, overlayParent.width - panel.width - 10);
            panel.y = menu.compactPanel
                ? clampX(p.y - panel.height - 10, 10, overlayParent.height - panel.height - 10)
                : p.y - panel.height - 10;
        } else {
            panel.x = menu.width - panel.width;
            panel.y = -panel.height - 10;
        }
    }

    function repositionPanel() {
        if (menu.panelOpen) menu.positionPanel(audioPopover)
    }
    Connections {
        target: menu.overlayParent
        function onWidthChanged() { Qt.callLater(menu.repositionPanel) }
        function onHeightChanged() { Qt.callLater(menu.repositionPanel) }
    }

    Theme { id: theme }

    // Icon face (semantic audit 2026-07-19): the audio-track control is the Lucide `languages`
    // glyph — no text pill, no live value on the face. Gold when the panel is open.
    Item {
        id: faceChip
        width: menu.compactPanel && menu.popupTop === 0 ? 48 : 40
        height: width
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: menu.panelOpen ? Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.16)
                 : (launchMouse.containsMouse && launchMouse.enabled) ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
            border.width: menu.panelOpen ? 1 : 0
            border.color: Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.55)
        }
        PlayerIcon {
            anchors.fill: parent
            kind: menu.icon || "audio"
            ink: menu.popupTop > 0 ? theme.ink : menu.panelOpen ? theme.gold : (menu.compactPanel || menu.many || menu.hasOutput ? theme.ink : Qt.rgba(1, 1, 1, 0.35))
            accessibleName: menu.title
        }
        MouseArea {
            id: launchMouse
            anchors.fill: parent
            enabled: menu.compactPanel || menu.many || menu.hasOutput
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: menu.toggleRequested(menu.panelOpen)
        }
        KeyboardAction {
            anchors.fill: parent
            pointerEnabled: false
            focusEnabled: menu.compactPanel || menu.many || menu.hasOutput
            accessibleName: menu.title.length ? menu.title : "Audio tracks"
            onTriggered: menu.toggleRequested(menu.panelOpen)
        }
    }

    Rectangle {
        // appletTail — pointer at the chip. Sibling of the popover (in the chip's frame)
        // so the popover can keep clip:true without cutting the tail.
        visible: menu.panelOpen && !menu.compactPanel && menu.popupTop === 0
        z: 31
        width: 8; height: 8
        rotation: 45
        x: menu.width / 2 - width / 2
        y: -14
        color: Qt.rgba(0.04, 0.05, 0.07, 0.94)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
    }

    Rectangle {
        id: audioPopover
        parent: menu.overlayParent ? menu.overlayParent : menu
        visible: menu.panelOpen
        z: menu.overlayParent ? 40 : 30
        width: menu.compactPanel && menu.overlayParent ? Math.min(360, Math.max(1, menu.overlayParent.width - 20)) : 360
        height: Math.min(menu.popupTop > 0 ? menu.panelHeight
                         : menu.compactPanel && menu.overlayParent ? Math.max(1, menu.overlayParent.height - 20) : 360,
                         menu.showOutput ? output.implicitHeight : 94 + Math.max(1, (menu.tracks || []).length) * 54 + 44)
        onWidthChanged: menu.repositionPanel()
        onHeightChanged: menu.repositionPanel()
        onVisibleChanged: menu.repositionPanel()
        radius: 14
        color: menu.popupTop > 0 ? "#97081019" : Qt.rgba(0.04, 0.05, 0.07, 0.94)
        border.width: 1
        border.color: menu.popupTop > 0 ? "#12ffffff" : Qt.rgba(1, 1, 1, 0.14)
        clip: true
        focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
        KeyboardSpatialNavigator { id: audioSpatial; root: menu.tvPlayer ? parent : null }
        Keys.onPressed: function(event) {
            if (!menu.tvPlayer) return
            if (event.key === Qt.Key_Back) {
                if (!event.isAutoRepeat) menu.panelOpen = false
                event.accepted = true
            } else event.accepted = audioSpatial.handleTitleArrow(event)
        }
        Keys.onEscapePressed: { menu.panelOpen = false; event.accepted = true }
        Keys.onTabPressed: function(event) { event.accepted = FocusContainment.move(menu.Window.window, audioPopover, true) }
        Keys.onBacktabPressed: function(event) { event.accepted = FocusContainment.move(menu.Window.window, audioPopover, false) }

        // Absorb background clicks: the panel body must never fall through to the player's
        // fullscreen catcher (which would dismiss the menu). Parity spec 2026-07-06 F2.
        MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: {} }

        Row {
            id: head
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 50
            leftPadding: 16
            rightPadding: 8
            spacing: 8

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: menu.showOutput ? qsTr("Output") : qsTr("Audio")
                color: theme.ink
                font.family: theme.hud
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !menu.showOutput && (menu.popupTop === 0 || menu.many)
                text: (menu.tracks || []).length
                color: theme.inkDimmer
                font.family: theme.hud; font.features: ({ "tnum": 1 })
                font.pixelSize: 12
            }
            Item { width: 1; height: 1; LayoutMirroring.enabled: false }
        }

        KeyboardAction {
            objectName: "playerOutputToggle"
            anchors.right: parent.right
            anchors.rightMargin: 52
            y: 5
            width: Math.min(120, parent.width * 0.42)
            height: 40
            visible: menu.hasOutput
            accessibleName: menu.showOutput ? qsTr("Audio tracks") : qsTr("Audio & video")
            onTriggered: {
                menu.showOutput = !menu.showOutput
                output.page = ""
            }
            Text {
                anchors.centerIn: parent
                text: parent.accessibleName
                color: parent.interactionActive ? theme.ink : theme.gold
                font.family: theme.hud
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }

        CloseButton {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.top: parent.top
            anchors.topMargin: 7
            onClicked: menu.panelOpen = false
        }

        Rectangle {
            x: 0
            y: 50
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, 0.08)
        }

        PlayerOutputPanel {
            id: output
            visible: menu.showOutput
            anchors.fill: parent
            anchors.topMargin: 52
            anchors.margins: 8
            player: menu.hasOutput ? menu.outputPlayer : null
            settings: menu.outputSettings
        }

        ListView {
            id: audioList
            visible: menu.many && !menu.showOutput
            x: 8
            y: 58
            width: parent.width - 16
            height: parent.height - y - 44
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: menu.tracks
            focusPolicy: visible && menu.many ? Qt.TabFocus : Qt.NoFocus
            keyNavigationEnabled: !menu.tvPlayer && interactive
            Keys.onPressed: function(event) { audioKeyboard.handle(event) }

            delegate: Rectangle {
                id: row
                required property int index
                required property var modelData
                width: ListView.view.width
                height: 50
                radius: 10
                property bool selected: String(modelData.id) === menu.selectedId || modelData.selected === true
                color: selected ? Qt.rgba(1, 1, 1, 0.10)
                                : rowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.055) : "transparent"
                border.width: selected ? 1 : 0
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Rectangle {
                    x: 12
                    y: 17
                    width: 16
                    height: 16
                    radius: 8
                    color: row.selected ? theme.gold : Qt.rgba(1, 1, 1, 0.12)
                    Text {
                        anchors.centerIn: parent
                        text: row.selected ? "✓" : ""
                        color: "#111111"
                        font.family: theme.hud
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
                Rectangle {
                    x: 38
                    y: 18
                    width: 18
                    height: 13
                    radius: 2
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#bbbbbb" }
                        GradientStop { position: 1; color: "#777777" }
                    }
                }
                Text {
                    x: 68
                    y: 8
                    width: parent.width - 82 - (rowTag.visible ? rowTag.width + 10 : 0)
                    text: menu.rowLabel(row.modelData)
                    color: theme.ink
                    font.family: theme.hud
                    font.pixelSize: 14
                    font.weight: row.selected ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                }
                // Tier 2: one salient tag (Default / Original omitted / SDH / Forced),
                // right-aligned, letterspaced dimmer — lettering, not a chip.
                Text {
                    id: rowTag
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    y: 10
                    visible: !!(row.modelData.tag && String(row.modelData.tag).length)
                    text: String(row.modelData.tag || "").toUpperCase()
                    color: theme.inkDimmer
                    font.family: theme.hud
                    font.pixelSize: 10
                    font.letterSpacing: 1.5
                }
                Text {
                    x: 68
                    y: 28
                    width: parent.width - 82
                    text: menu.rowMeta(row.modelData)
                    color: theme.inkDimmer
                    font.family: theme.hud
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
                MouseArea {
                    id: rowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: menu.chooseTrack(row.index)
                }
            }
        }

        KeyboardCollectionController {
            id: audioKeyboard
            view: audioList
            orientation: "vertical"
            count: audioList.count
            onActivated: function(index) { menu.chooseTrack(index) }
        }

        Text {
            visible: !menu.many && !menu.showOutput
            x: 24
            y: 86
            width: parent.width - 48
            text: menu.popupTop > 0 && !menu.count ? qsTr("No audio tracks available.") : "This file has one audio track."
            color: theme.inkDimmer
            font.family: theme.hud
            font.pixelSize: 13
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }

        DelayRow {
            visible: !menu.showOutput
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            value: menu.delay
            label: "SYNC"
            onStep: function(delta) {
                menu.delaySet(Math.round((menu.delay + delta) * 100) / 100);
                menu.delayStep(delta);
            }
            onReset: {
                menu.delaySet(0);
                menu.resetDelay();
            }
        }
    }

    component CloseButton: Item {
        id: closeButton
        signal clicked()
        width: 36
        height: 36
        Rectangle {
            anchors.fill: parent
            radius: 18
            color: closeMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
        }
        Text {
            anchors.centerIn: parent
            text: "x"
            color: closeMouse.containsMouse ? theme.ink : theme.inkDim
            font.family: theme.hud
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: closeMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: closeButton.clicked()
        }
        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Close audio menu"; onTriggered: closeButton.clicked() }
    }

    component DelayRow: Rectangle {
        id: delayRow
        property real value: 0
        property string label: ""
        signal step(real delta)
        signal reset()
        height: 44
        color: "transparent"
        Rectangle {
            anchors.top: parent.top
            width: parent.width
            height: 1
            color: Qt.rgba(1, 1, 1, 0.08)
        }
        Row {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 12
            spacing: 6
            Text {
                width: 128
                anchors.verticalCenter: parent.verticalCenter
                text: delayRow.label
                color: theme.inkDimmer
                font.family: theme.hud
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.4
            }
            StepButton { text: "-0.1"; actionLabel: qsTr("Move audio earlier by 0.1 seconds"); onClicked: delayRow.step(-0.1) }
            Text {
                width: 58
                anchors.verticalCenter: parent.verticalCenter
                text: menu.fmtSigned(delayRow.value)
                color: theme.ink
                font.family: theme.hud; font.features: ({ "tnum": 1 })
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
            }
            StepButton { text: "+0.1"; actionLabel: qsTr("Move audio later by 0.1 seconds"); onClicked: delayRow.step(0.1) }
            StepButton {
                visible: Math.abs(delayRow.value) > 0.0001
                width: 32
                text: "0"
                onClicked: delayRow.reset()
                actionLabel: qsTr("Reset audio sync")
            }
        }
    }

    component StepButton: Item {
        id: stepButton
        property string text: ""
        property string actionLabel: ""
        signal clicked()
        width: 44
        height: 24
        Rectangle {
            anchors.fill: parent
            radius: 6
            color: stepMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }
        Text {
            anchors.centerIn: parent
            text: stepButton.text
            color: theme.inkDim
            font.family: theme.hud; font.features: ({ "tnum": 1 })
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: stepMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: stepButton.clicked()
        }
        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: stepButton.actionLabel; onTriggered: stepButton.clicked() }
    }

    component IconGlyph: Canvas {
        id: glyph
        property string kind: ""
        property color ink: theme.ink
        antialiasing: true
        onKindChanged: requestPaint()
        onInkChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            var w = width;
            var h = height;
            var s = Math.min(w, h);
            var cx = w / 2;
            var cy = h / 2;
            ctx.clearRect(0, 0, w, h);
            ctx.strokeStyle = ink;
            ctx.fillStyle = ink;
            ctx.lineWidth = Math.max(1.6, s / 13);
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            function line(x1, y1, x2, y2) {
                ctx.beginPath();
                ctx.moveTo(cx + x1 * s, cy + y1 * s);
                ctx.lineTo(cx + x2 * s, cy + y2 * s);
                ctx.stroke();
            }
            ctx.beginPath();
            ctx.arc(cx, cy, 0.21 * s, 0, Math.PI * 2);
            ctx.stroke();
            line(-0.20, -0.02, -0.38, -0.17);
            line(0.20, -0.02, 0.38, -0.17);
            line(-0.12, 0.18, -0.24, 0.35);
            line(0.12, 0.18, 0.24, 0.35);
        }
    }
}
