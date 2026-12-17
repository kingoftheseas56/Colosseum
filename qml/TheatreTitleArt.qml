// Shared title artwork, contrast wash and bottom fade.
import QtQuick

Item {
    required property string artSource
    signal loadFailed(string failedSource)
    property real artHeight: height
    property int alignment: Image.AlignTop
    Image {
        id: heroArt
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: parent.artHeight
        source: parent.artSource
        onStatusChanged: if (status === Image.Error) parent.loadFailed(parent.artSource)
        sourceSize.width: 1920
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: parent.alignment
        asynchronous: true
        cache: true
        opacity: status === Image.Ready ? 0.9 : 0.0
        Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    }
    Rectangle {     // left-to-right: keeps the copy legible over any art
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.92) }
            GradientStop { position: 0.55; color: Qt.rgba(0.024, 0.027, 0.043, 0.45) }
            GradientStop { position: 1.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.15) }
        }
    }
    Rectangle {     // bottom fade into the page ground
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.0) }
            GradientStop { position: 0.62; color: Qt.rgba(0.024, 0.027, 0.043, 0.25) }
            GradientStop { position: 1.0; color: "#06070b" }
        }
    }
}
