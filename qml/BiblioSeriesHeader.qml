import QtQuick
import QtQuick.Window
import QtQuick.Controls

Column {
    id: shelf
    property string heading
    property string author
    property string currentId
    property var volumes: []
    signal chosen(var volume)
    spacing: 10
    Theme {
        id: theme
    }
    Text {
        text: qsTr("SERIES   /   %1 TITLES").arg(shelf.volumes.length)
        font.family: theme.ui
        font.pixelSize: 12
        font.letterSpacing: 1.7
        color: theme.gold
    }
    Text {
        width: parent.width
        text: shelf.heading
        textFormat: Text.PlainText
        font.family: theme.display
        font.pixelSize: width < 700 ? 38 : 65
        color: theme.ink
        wrapMode: Text.Wrap
    }
    Text {
        width: parent.width
        text: shelf.author
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 19
        color: theme.inkDim
        elide: Text.ElideRight
    }
    ListView {
        id: rail
        width: parent.width
        height: width < 700 ? 224 : 283
        orientation: ListView.Horizontal
        clip: true
        // On TV the title navigator lands each volume face. Do not let the
        // ListView redirect focus to its model-selected current delegate.
        keyNavigationEnabled: shelf.Window.window?.televisionMode !== true
        spacing: width < 700 ? 14 : 26
        model: shelf.volumes
        currentIndex: shelf.volumes.findIndex(v => String(v.id) === shelf.currentId)
        ScrollBar.horizontal: ScrollBar {}
        delegate: Column {
            id: slot
            required property var modelData
            required property int index
            width: rail.width < 700 ? 121 : 159
            spacing: 8
            Rectangle {
                width: slot.width
                height: width * 1.43
                radius: 5
                color: "#243243"
                border.width: 2
                border.color: String(slot.modelData.id) === shelf.currentId ? theme.gold : "transparent"
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 20
                    text: slot.modelData.title || ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 5
                    elide: Text.ElideRight
                    font.family: theme.display
                    font.pixelSize: 18
                    color: theme.ink
                    visible: jacket.status !== Image.Ready
                }
                Image {
                    id: jacket
                    anchors.fill: parent
                    anchors.margins: 5
                    source: slot.modelData.cover || ""
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                }
                KeyboardAction {
                    objectName: "seriesVolume_" + slot.index
                    anchors.fill: parent
                    accessibleName: slot.modelData.title || ""
                    onActiveFocusChanged: if (activeFocus)
                        rail.positionViewAtIndex(slot.index, ListView.Contain)
                    onTriggered: shelf.chosen(slot.modelData)
                }
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: slot.modelData.volumeNumber ? qsTr("Book %1").arg(slot.modelData.volumeNumber) : slot.modelData.title
                color: String(slot.modelData.id) === shelf.currentId ? theme.gold : theme.inkDim
                font.family: theme.ui
                font.pixelSize: 14
            }
        }
    }
}
