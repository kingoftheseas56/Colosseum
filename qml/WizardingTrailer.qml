pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: root

    required property string textFamily
    required property string videoId
    required property string title
    signal dismissed()

    readonly property url videoUrl: "https://www.youtube.com/watch?v=" + videoId

    Component.onCompleted: closeControl.takeKeyboardFocus()
    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape) event.accepted = true
    }
    Keys.onEscapePressed: root.dismissed()

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        color: "#d905060b"
        TapHandler { onTapped: root.dismissed() }
    }

    Rectangle {
        id: dialog
        anchors.centerIn: parent
        width: Math.max(1, Math.min(1080, parent.width - 30, (parent.height - 135) * 16 / 9 + 32))
        height: header.height + player.height + fallback.height + 40
        radius: 14
        color: "#141720"
        border.color: theme.edge
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds }

        Item {
            id: header
            x: 16; y: 12
            width: parent.width - 32
            height: Math.max(37, heading.implicitHeight + 9)
            Text {
                id: heading
                width: parent.width - 45
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                color: theme.ink
                font.family: root.textFamily
                font.pixelSize: Math.min(28, Math.max(18, root.width * 0.03))
                wrapMode: Text.WordWrap
            }
            UniverseChromeAction {
                id: closeControl
                objectName: "wizardingTrailerBack"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                source: "../assets/icons/lucide/x.svg"
                accessibleName: qsTr("Close trailer")
                onTriggered: root.dismissed()
            }
        }
        Rectangle {
            id: player
            x: 16
            anchors.top: header.bottom
            anchors.topMargin: 9
            width: parent.width - 32
            height: width * 9 / 16
            radius: 8
            clip: true
            color: "#06070b"

            Loader {
                id: embeddedPlayer
                anchors.fill: parent
                active: Qt.platform.os !== "android"
                Component.onCompleted: {
                    if (active) setSource("WizardingTrailerEmbed.qml", { videoId: root.videoId })
                }
            }
            Text {
                anchors.centerIn: parent
                text: qsTr("Official HBO trailer")
                color: theme.inkDim
                font.family: root.textFamily
                font.pixelSize: 14
                visible: embeddedPlayer.status !== Loader.Ready
            }
        }
        KeyboardAction {
            id: fallback
            x: 16
            anchors.top: player.bottom
            anchors.topMargin: 3
            width: fallbackText.implicitWidth + 8
            height: 30
            accessibleName: fallbackText.text
            onTriggered: Qt.openUrlExternally(root.videoUrl)

            Text {
                id: fallbackText
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Watch on YouTube")
                color: fallback.interactionActive ? theme.gold : theme.inkDim
                font.family: root.textFamily
                font.pixelSize: 12
                font.underline: true
            }
        }
    }
}
