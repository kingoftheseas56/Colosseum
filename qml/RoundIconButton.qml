// A round house button that speaks through its symbol; the name shows on hover.
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Controls.impl

KeyboardAction {
    id: root
    property string label: ""
    property string symbol: ""              // drawn by MediaControlIcon…
    property url iconSource                 // …or an icon file, tinted the same way
    property string caption: ""             // a short count beside the symbol
    property bool marked: false             // gold
    property color ink: theme.ink
    property color rest: Qt.rgba(1, 1, 1, 0.10)
    property real symbolRotation: 0
    property int iconSize: Math.round(height * 0.45)
    property bool tipAllowed: true

    implicitHeight: 38
    implicitWidth: caption.length ? mark.width + 28 : implicitHeight
    focusOnPointer: false
    focusRadius: height / 2
    focusPrimary: marked
    accessibleName: label

    Theme { id: theme }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.marked ? theme.gold : root.interactionActive ? Qt.rgba(1, 1, 1, 0.24) : root.rest
        border.width: root.marked ? 0 : 1
        border.color: theme.edge
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    Row {
        id: mark
        readonly property color tint: root.marked ? "#241703" : root.ink
        anchors.centerIn: parent
        spacing: 8
        MediaControlIcon {
            visible: root.symbol.length > 0
            width: root.iconSize; height: width
            symbol: root.symbol; color: mark.tint
            rotation: root.symbolRotation
            Behavior on rotation { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
        }
        IconImage {
            visible: root.symbol.length === 0
            width: root.iconSize; height: width
            sourceSize: Qt.size(48, 48)
            source: root.iconSource; color: mark.tint
        }
        Text {
            visible: root.caption.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.caption; color: mark.tint
            font.family: theme.ui; font.pixelSize: 13; font.weight: Font.Bold
        }
    }
    ToolTip.text: label
    ToolTip.visible: hovered && !pressed && tipAllowed
    ToolTip.delay: 450
}
