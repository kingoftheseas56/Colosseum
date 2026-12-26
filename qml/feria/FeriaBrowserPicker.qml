pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum

ComboBox {
    id: picker
    required property string label
    Layout.fillWidth: true
    Layout.minimumWidth: 72
    implicitHeight: 36
    Accessible.name: label
    Colosseum.Theme { id: theme }
    component LabelText: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    contentItem: LabelText {
        text: picker.displayText
        leftPadding: 10
        rightPadding: 32
        verticalAlignment: Text.AlignVCenter
    }
    indicator: Text {
        x: picker.width - width - 12; y: (picker.height - height) / 2
        text: "⌄"
        color: theme.inkDim
        font.pixelSize: 18
    }
    background: Rectangle { radius: 8; color: theme.glassTint; border.color: picker.activeFocus ? theme.gold : theme.edge }
    delegate: ItemDelegate {
        id: option
        required property var modelData
        required property int index
        width: picker.width
        text: modelData
        highlighted: picker.highlightedIndex === index
        contentItem: LabelText { text: option.text }
        background: Rectangle { color: option.highlighted ? theme.glassHi : theme.biblioWashTop }
    }
    popup.background: Rectangle { color: theme.biblioWashTop; radius: 8; border.color: theme.edge }
}
