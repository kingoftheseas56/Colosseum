pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum

// Keep selected website content plain, including text pasted into a draft.
ScrollView {
    id: box
    required property string fieldName
    required property string label
    property alias text: input.text
    property alias placeholderText: input.placeholderText
    property bool acceptControlEnter: false
    signal accepted()
    function edit(end) {
        input.forceActiveFocus()
        input.cursorPosition = end ? input.length : 0
    }
    Layout.fillWidth: true
    Layout.minimumHeight: 42
    Layout.preferredHeight: 120
    contentWidth: availableWidth
    clip: true
    ScrollBar.vertical: Colosseum.HouseScrollBar { flick: box.contentItem }
    Colosseum.Theme { id: theme }
    TextArea {
        id: input
        objectName: box.fieldName
        Accessible.name: box.label
        textFormat: TextEdit.PlainText
        selectByMouse: true
        wrapMode: TextEdit.Wrap
        font.family: theme.ui
        font.pixelSize: 15
        padding: 14
        rightPadding: 23
        color: theme.ink
        placeholderTextColor: theme.inkDimmer
        selectionColor: theme.gold
        selectedTextColor: "#141207"
        background: Rectangle {
            radius: 8
            color: "#101116"
            border.color: input.activeFocus ? theme.gold : theme.edge
        }
        Keys.onPressed: event => {
            if (box.acceptControlEnter && event.modifiers === Qt.ControlModifier
                    && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                event.accepted = true
                if (!event.isAutoRepeat) box.accepted()
            }
        }
    }
}
