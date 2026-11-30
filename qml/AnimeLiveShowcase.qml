pragma ComponentBehavior: Bound
import QtQuick

// One live-action series as a wide billboard: its art, the network line and the title
// (One Piece on Netflix). A franchise with a film pair uses AnimeDoubleFeature instead.
KeyboardAction {
    id: root

    required property string textFamily
    required property var series           // { title, sign, cover }
    readonly property bool compact: width < 590

    height: Math.round(Math.min(compact ? 224 : 420, width * 9 / 16))
    focusRadius: 8
    accessibleName: series?.title || ""

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: "#2b2226"
        clip: true
        Image {
            anchors.fill: parent
            source: root.series?.cover || ""
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 1280
            asynchronous: true
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.30; color: "#00101116" }
                GradientStop { position: 1; color: "#ee131017" }
            }
        }
        Column {
            anchors.left: parent.left; anchors.leftMargin: root.compact ? 16 : 28
            anchors.right: parent.right; anchors.rightMargin: root.compact ? 16 : 28
            anchors.bottom: parent.bottom; anchors.bottomMargin: root.compact ? 14 : 24
            spacing: 6
            Text {
                width: parent.width
                text: root.series?.sign || ""
                color: "#e6b7a6"
                font.family: theme.ui
                font.pixelSize: root.compact ? 11 : 13
                font.letterSpacing: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: root.series?.title || ""
                color: theme.ink
                font.family: root.textFamily
                font.pixelSize: root.compact ? 28 : 52
                elide: Text.ElideRight
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: 8
        color: "transparent"
        border.width: root.interactionActive ? 2 : 1
        border.color: root.interactionActive ? theme.gold : "#44ffffff"
    }
}
