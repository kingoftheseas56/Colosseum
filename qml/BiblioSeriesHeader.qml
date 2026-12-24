import QtQuick
import QtQuick.Window
import QtQuick.Controls

Column {
    id: shelf
    property string heading
    property string currentId
    property string currentWorkId
    readonly property int currentIndex: volumes.findIndex(v => String(v.id) === currentId
        || currentWorkId !== "" && v.audiobookWorkId === currentWorkId)
    property var volumes: []
    // Audiobook covers are square; one book jacket makes the whole row tall.
    readonly property real coverRatio: volumes.every(v => String(v.id).startsWith("audio:")) ? 1 : 1.5
    readonly property int coverWidth: width < 700 ? 121 : 148
    signal chosen(var volume)
    spacing: 16
    Theme {
        id: theme
    }
    Text {
        width: parent.width
        text: /^the\s|\bseries$/i.test(shelf.heading) ? shelf.heading : qsTr("The %1 series").arg(shelf.heading)
        textFormat: Text.PlainText
        font.family: theme.display
        font.pixelSize: 30
        color: theme.ink
        wrapMode: Text.Wrap
    }
    ListView {
        id: rail
        width: parent.width
        height: Math.ceil(shelf.coverWidth * shelf.coverRatio) + 34
        orientation: ListView.Horizontal
        clip: true
        // On TV the title navigator lands each volume face. Do not let the
        // ListView redirect focus to its model-selected current delegate.
        keyNavigationEnabled: shelf.Window.window?.televisionMode !== true
        spacing: width < 700 ? 14 : 26
        model: shelf.volumes
        currentIndex: shelf.currentIndex
        ScrollBar.horizontal: ScrollBar {}
        delegate: Column {
            id: slot
            required property var modelData
            required property int index
            width: shelf.coverWidth
            spacing: 8
            Rectangle {
                width: slot.width
                height: width * shelf.coverRatio
                radius: 5
                color: "#243243"
                border.width: 2
                border.color: slot.index === shelf.currentIndex ? theme.gold : "transparent"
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
                    anchors.margins: 2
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
                color: slot.index === shelf.currentIndex ? theme.gold : theme.inkDim
                font.family: theme.ui
                font.pixelSize: 14
            }
        }
    }
}
