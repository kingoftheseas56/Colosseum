// The page as it was left, raised over its title on the dock.
import QtQuick

Rectangle {
    id: preview
    objectName: "dockPagePreview"
    property string sessionId: ""
    property var info: ({})
    property url picture
    property bool shown: false
    property bool canPlay: false
    property bool playing: false
    readonly property bool hovered: hover.hovered
    signal opened()
    signal closed()
    signal playToggled()

    width: 272
    height: 24 + 8 + shot.height + 6 + 34 + 32
    radius: 18
    color: Qt.rgba(0.04, 0.04, 0.06, 0.96)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.14)
    visible: opacity > 0
    enabled: shown
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    transform: Translate {
        y: preview.shown ? 0 : 6
        Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }

    Theme { id: theme }
    // Reaches down over the gap, so the pointer can travel here from the dock.
    HoverHandler { id: hover; margin: 10 }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: preview.opened()
    }

    Text {
        objectName: "dockPreviewTitle"
        x: 16; y: 16
        width: parent.width - 32 - 28
        height: 24
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: preview.info.name || ""
        textFormat: Text.PlainText
        color: "#f7f7f5"
        font.family: theme.ui
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }
    KeyboardAction {
        objectName: "dockPreviewClose"
        anchors.right: parent.right
        anchors.rightMargin: 12
        y: 15
        width: 26; height: 26
        focusEnabled: false
        focusOnPointer: false
        accessibleName: qsTr("Close %1").arg(preview.info.name || "")
        onTriggered: preview.closed()
        Rectangle {
            anchors.fill: parent
            radius: 13
            color: parent.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
        }
        Repeater {
            model: [45, -45]
            Rectangle {
                required property int modelData
                anchors.centerIn: parent
                width: 13; height: 1.5; radius: 1
                rotation: modelData
                antialiasing: true
                color: parent.hovered ? "#efc15a" : "#9a9aa4"
            }
        }
    }
    Item {
        id: shot
        x: 16; y: 48
        width: 240; height: 135
        Rectangle {
            anchors.fill: parent
            radius: 8
            color: "#15151a"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }
        DockPagePhoto {
            id: page
            objectName: "dockPreviewPage"
            anchors.fill: parent
            source: preview.picture
        }
        RoundedPosterImage {   // no picture yet: the cover stands in
            anchors.centerIn: parent
            width: 72; height: 108
            visible: !page.ready && ready
            radius: 4
            sources: preview.info.cover ? [preview.info.cover] : []
        }
    }
    Text {
        objectName: "dockPreviewPlace"
        x: 16
        y: shot.y + shot.height + 6
        width: parent.width - 32 - (preview.canPlay ? 40 : 0)
        height: 34
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: [preview.info.mode === "audiobook" ? qsTr("Audiobook")
               : preview.info.mode === "readAlong" ? qsTr("Read Along") : "", preview.info.place]
            .filter(part => !!part).join(" · ")
        textFormat: Text.PlainText
        color: "#c9c8d0"
        font.family: theme.ui
        font.pixelSize: 12
    }
    KeyboardAction {
        objectName: "dockPreviewPlay"
        visible: preview.canPlay
        anchors.right: parent.right
        anchors.rightMargin: 16
        y: shot.y + shot.height + 8
        width: 30; height: 30
        focusEnabled: false
        focusOnPointer: false
        accessibleName: preview.playing ? qsTr("Pause") : qsTr("Play")
        onTriggered: preview.playToggled()
        Rectangle { anchors.fill: parent; radius: 15; color: theme.gold }
        Row {
            visible: preview.playing
            anchors.centerIn: parent
            spacing: 3
            Rectangle { width: 3.5; height: 12; color: "#1a1408" }
            Rectangle { width: 3.5; height: 12; color: "#1a1408" }
        }
        TabLineIcon {
            visible: !preview.playing
            anchors.centerIn: parent
            width: 15; height: 15
            source: "../assets/icons/lucide/play.svg"
            ink: "#1a1408"
        }
    }
}
