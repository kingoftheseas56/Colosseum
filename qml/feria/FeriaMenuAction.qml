pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

// The Basic style uses palette.light for highlighted rows. Keep both text
// and fill together so keyboard selection and disabled actions stay legible.
MenuItem {
    id: action
    required property var colors
    implicitHeight: 32
    height: visible ? implicitHeight : 0
    leftPadding: 12
    rightPadding: 12
    contentItem: Text {
        text: action.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: action.enabled ? action.colors.ink : action.colors.inkDimmer
        font.family: action.colors.ui
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        radius: 6
        color: action.highlighted || action.down ? action.colors.glassHi : "transparent"
    }
}
