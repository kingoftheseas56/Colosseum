import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Effects
import QtQuick.Shapes
import "TabIcons.js" as TabIcons

Item {
    id: pill

    property string label: ""
    property bool active: false
    readonly property bool activeState: active
    property bool comingSoon: false
    property bool showStatus: true
    property bool shellStyle: true
    property bool managedFocus: false
    property bool keyboardFocused: false
    property string inputObjectName: ""
    property real minimumWidth: 0
    property real horizontalPadding: 0
    property real minimumTouchHeight: 0
    property real faceHeight: height
    property real faceRadius: shellStyle ? height / 2 : 14
    property string iconKey: ""
    property int iconSize: 18 // App tile size for shell pills; glyph size for section tabs.
    property bool iconsOnly: false
    property int iconSpacing: 8
    property int labelSize: 14
    property int statusSize: 8
    property int statusSpacing: 6

    readonly property url iconSource: shellStyle ? TabIcons.worldSource(iconKey) : TabIcons.sectionSource(iconKey)
    readonly property bool hasIcon: iconSource.toString().length > 0
    readonly property bool showLabel: !iconsOnly || !hasIcon
    readonly property bool hasStatus: comingSoon && showStatus && showLabel
    readonly property bool hot: input.interactionActive || keyboardFocused || lockedHover.hovered
    readonly property color labelColor: shellStyle ? (active ? theme.ink : theme.inkDim)
        : (active ? "#17120a" : theme.ink)
    readonly property real iconWidth: hasIcon ? iconSize + (showLabel ? iconSpacing : 0) : 0
    readonly property real statusWidth: hasStatus ? statusChip.width + statusSpacing : 0
    readonly property real naturalLabelWidth: Math.ceil(labelMeasure.implicitWidth)
    implicitWidth: showLabel ? widthWithLabel(iconSize, horizontalPadding, minimumWidth)
        : Math.max(minimumWidth, iconWidth + horizontalPadding)
    property bool hoverToolTip: Qt.platform.os !== "android" && Window.window?.androidHost !== true
    signal triggered()

    // Keep the labeled width measurable even while the label is hidden.
    function widthWithLabel(tileSize, padding, minWidth) {
        const icon = hasIcon ? tileSize + iconSpacing : 0
        const status = comingSoon && showStatus ? statusChip.width + statusSpacing : 0
        return Math.max(minWidth, icon + naturalLabelWidth + status + padding)
    }

    Theme { id: theme }
    // The bundled metric-compatible face also covers hosts where Segoe UI is absent.
    FontLoader {
        id: fallbackFont
        source: Qt.fontFamilies().includes(theme.ui) ? "" : "../assets/fonts/selawik/Selawik-Semibold.ttf"
    }

    Rectangle {
        anchors.centerIn: parent
        width: pill.shellStyle && !pill.showLabel ? pill.faceHeight : pill.width
        height: pill.faceHeight
        radius: Math.min(pill.faceRadius, height / 2)
        color: pill.shellStyle ? (pill.active || pill.hot ? theme.glassHi : "transparent")
            : (pill.active ? theme.gold : (pill.hot ? theme.edgeSubtle : theme.glassSubtle))
        border.width: pill.active && !pill.shellStyle ? 0 : 1
        border.color: pill.shellStyle ? (pill.active ? theme.edgeHi : pill.hot ? theme.edge : "transparent")
            : theme.edgeSubtle

        Behavior on color {
            enabled: !pill.shellStyle
            ColorAnimation { duration: 140 }
        }

        FocusRing { anchors.fill: parent; radius: parent.radius; shown: pill.keyboardFocused }
    }

    Row {
        anchors.centerIn: parent
        // World faces leave 3 px beside the leading tile and the rest after the name.
        anchors.horizontalCenterOffset: pill.shellStyle && pill.showLabel ? 3 - pill.horizontalPadding / 2 : 0
        spacing: pill.iconSpacing

        Loader {
            active: pill.hasIcon
            visible: active
            width: pill.iconSize
            height: width
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: pill.shellStyle ? worldTile : lineGlyph
        }

        Row {
            visible: pill.showLabel
            anchors.verticalCenter: parent.verticalCenter
            spacing: pill.statusSpacing

            Text {
                id: labelText
                objectName: "navigationPillLabel"
                text: pill.showLabel ? pill.label : ""
                width: pill.showLabel ? Math.min(pill.naturalLabelWidth, Math.max(0,
                    pill.width - pill.iconWidth - pill.statusWidth - pill.horizontalPadding)) : 0
                elide: Text.ElideRight
                color: pill.labelColor
                opacity: pill.comingSoon ? 0.6 : 1
                font.family: fallbackFont.status === FontLoader.Ready ? fallbackFont.name : theme.ui
                font.pixelSize: pill.labelSize
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
            Rectangle {
                id: statusChip
                objectName: "navigationPillStatus"
                visible: pill.hasStatus
                anchors.verticalCenter: parent.verticalCenter
                radius: 4
                height: 15
                width: soon.implicitWidth + 10
                color: Qt.rgba(1, 1, 1, 0.1)
                Text {
                    id: soon
                    anchors.centerIn: parent
                    text: "SOON"
                    color: theme.inkDim
                    font.family: labelText.font.family
                    font.pixelSize: pill.statusSize
                    font.letterSpacing: 0.8
                }
            }
        }
    }

    Component {
        id: worldTile
        Item {
            id: tile
            objectName: "worldAppTile"
            readonly property int radius: Math.round(width * 0.28)
            readonly property var colors: TabIcons.worldTileColors(pill.iconKey, theme)

            Item {
                objectName: "worldAppTileFace"
                anchors.fill: parent
                opacity: pill.comingSoon ? 0.5 : pill.active || input.hovered ? 1 : 0.72
                layer.enabled: true // Fade the face, dark glyph and shadow together.
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    shadowColor: Qt.rgba(0, 0, 0, pill.active ? 0.50 : 0.45)
                    shadowVerticalOffset: 2
                    blurMax: pill.active ? 8 : 6
                    shadowBlur: 1
                }

                Shape {
                    id: tileShape
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    // CSS 150° points down and right. The projected length of the square
                    // is size * (sin(150°) - cos(150°)); extend it to 170% for the deep stop.
                    readonly property real alongX: width * (1 + Math.sqrt(3)) / 4
                    readonly property real alongY: alongX * Math.sqrt(3)
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: LinearGradient {
                            objectName: "worldAppTileGradient"
                            x1: tile.width / 2 - tileShape.alongX / 2
                            y1: tile.height / 2 - tileShape.alongY / 2
                            x2: x1 + tileShape.alongX * 1.7
                            y2: y1 + tileShape.alongY * 1.7
                            GradientStop { position: 0; color: tile.colors[0] }
                            GradientStop { position: 0.30 / 1.70; color: tile.colors[0] }
                            GradientStop { position: 1; color: tile.colors[1] }
                        }
                        PathRectangle { width: tile.width; height: tile.height; radius: tile.radius }
                    }
                    ShapePath {
                        strokeWidth: -1
                        fillRule: ShapePath.OddEvenFill
                        fillGradient: LinearGradient {
                            y2: tile.height
                            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.22) }
                            GradientStop { position: 0.3; color: Qt.rgba(1, 1, 1, 0.22) }
                            GradientStop { position: 0.5; color: "transparent" }
                        }
                        // Subtract a copy shifted down 1 px to leave the inset top edge.
                        PathRectangle { width: tile.width; height: tile.height; radius: tile.radius }
                        PathRectangle { y: 1; width: tile.width; height: tile.height; radius: tile.radius }
                    }
                }

                TabLineIcon {
                    anchors.centerIn: parent
                    width: Math.round(tile.width * 0.62)
                    height: width
                    source: pill.iconSource
                    ink: theme.worldTileInk
                }
            }

            Rectangle {
                objectName: "worldAppTileActiveRing"
                anchors.fill: parent
                anchors.margins: -2
                radius: tile.radius + 2
                color: "transparent"
                border.width: 2
                border.color: Qt.rgba(0.94, 0.77, 0.29, 0.85)
                visible: pill.active
            }
        }
    }

    Component {
        id: lineGlyph
        TabLineIcon { source: pill.iconSource; ink: pill.labelColor }
    }

    KeyboardAction {
        id: input
        objectName: pill.inputObjectName
        anchors.fill: parent
        anchors.topMargin: -Math.max(0, (pill.minimumTouchHeight - pill.height) / 2)
        anchors.bottomMargin: anchors.topMargin
        enabled: !pill.comingSoon
        focusEnabled: !pill.managedFocus && visible && enabled
        focusOnPointer: !pill.managedFocus
        showFocusFrame: !pill.managedFocus
        accessibleName: pill.label
        accessibleDescription: pill.comingSoon ? qsTr("Coming Soon") : ""
        focusRadius: pill.faceHeight / 2
        longPressEnabled: !pill.showLabel
        property bool held: false
        onLongPressed: held = true
        onPressedChanged: if (!pressed) held = false
        onTriggered: pill.triggered()
    }

    // Locked worlds still expose their names without becoming keyboard or tap targets.
    HoverHandler { id: lockedHover; enabled: pill.comingSoon }
    TapHandler {
        id: lockedHold
        enabled: pill.comingSoon && !pill.showLabel
        gesturePolicy: TapHandler.ReleaseWithinBounds
        property bool held: false
        onLongPressed: held = true
        onPressedChanged: if (!pressed) held = false
    }

    HoverHandler {
        id: tooltipHover
        enabled: pill.hoverToolTip && !pill.showLabel
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }

    // Measure with the same Qt Quick text layout as the visible label (including font fallback).
    Text {
        id: labelMeasure
        visible: false
        font: labelText.font
        text: pill.label
    }

    Controls.ToolTip.text: pill.label
    Controls.ToolTip.visible: pill.visible && !pill.showLabel && (input.held || lockedHold.held
        || (tooltipHover.hovered && !input.pressed && !lockedHold.pressed))
}
