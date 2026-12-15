// PRE-FLIGHT DRAFT STATUS: uncompiled / untested / unexecuted / unadopted / unverified.

import QtQuick
import QtQuick.Controls.Basic
import ".."

Button {
    id: control

    property string variant: "secondary"
    property color primaryInk: "#141207"
    property string displayFamily: ""
    property int displayWeight: Font.DemiBold
    property bool selected: false
    readonly property string labelFamily: displayFamily.length > 0 ? displayFamily : theme.ui
    readonly property int labelSize: theme.fontSize(13)

    implicitHeight: Math.max(46, Math.ceil(theme.fontSize(13) * 1.5) + 22)
    implicitWidth: Math.max(160, contentItem.implicitWidth + 34)
    padding: 0
    hoverEnabled: true

    Theme { id: theme }

    // A TV remote's OK arrives as Select (keyboards' Enter/Return as well); a Basic
    // Button only clicks on Space, so account screens were dead under a remote.
    Keys.onPressed: function(event) {
        if (control.enabled && !event.isAutoRepeat
                && (event.key === Qt.Key_Select || event.key === Qt.Key_Enter
                    || event.key === Qt.Key_Return)) {
            control.click()
            event.accepted = true
        }
    }

    contentItem: Text {
        text: control.text
        color: control.variant === "primary"
            ? control.primaryInk
            : (control.enabled ? theme.ink : theme.inkDimmer)
        opacity: control.enabled ? 1.0 : 0.58
        font.family: control.labelFamily
        font.pixelSize: control.labelSize
        font.weight: control.displayWeight
        font.letterSpacing: 0
        leftPadding: actionIcon.visible ? 21 : 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    Image {
        id: actionIcon
        width: 15
        height: width
        x: Math.max(8, (control.width - control.contentItem.implicitWidth) / 2)
        anchors.verticalCenter: parent.verticalCenter
        source: control.icon.source
        sourceSize.width: 30
        sourceSize.height: 30
        visible: status === Image.Ready
        opacity: control.selected ? 0.95 : 0.72
        Accessible.ignored: true
    }

    background: Rectangle {
        radius: control.variant === "link" || control.variant === "tab" ? 6 : 12
        color: {
            if (control.variant === "primary")
                return control.down ? Qt.darker(theme.gold, 1.12) : theme.gold
            if (control.variant === "link")
                return control.hovered ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
            if (control.variant === "tab")
                return control.selected ? Qt.rgba(0.93, 0.71, 0.31, 0.20)
                    : control.hovered ? theme.glassHi : "transparent"
            if (control.variant === "guest")
                return Qt.rgba(0.56, 0.40, 0.19, control.down ? 0.32 : control.hovered ? 0.27 : 0.18)
            return control.down
                ? Qt.rgba(1, 1, 1, 0.16)
                : (control.hovered ? theme.glassHi : theme.glassTint)
        }
        border.width: control.variant === "link" || (control.variant === "tab" && !control.selected) ? 0 : 1
        border.color: control.variant === "primary" || control.variant === "tab" || control.variant === "guest"
            ? Qt.rgba(0.94, 0.77, 0.29, 0.50)
            : theme.edge
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -3
        visible: control.activeFocus
        radius: 14
        color: "transparent"
        border.width: 2
        border.color: theme.gold
    }
}
