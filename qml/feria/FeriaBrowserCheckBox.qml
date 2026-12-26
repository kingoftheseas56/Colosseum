import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum

CheckBox {
    id: choice
    Colosseum.Theme { id: theme }
    Layout.fillWidth: true
    implicitHeight: 37
    hoverEnabled: true
    indicator: Rectangle {
        x: 2; y: Math.round((choice.height - height) / 2)
        width: 20; height: 20; radius: 6
        color: theme.glassTint
        border.color: choice.activeFocus || choice.hovered || choice.checked ? theme.gold : theme.edge
        Rectangle {
            anchors.centerIn: parent
            width: 10; height: 10; radius: 3
            visible: choice.checked
            color: theme.gold
        }
    }
    contentItem: Text {
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        leftPadding: 32
        verticalAlignment: Text.AlignVCenter
        text: choice.text
    }
}
