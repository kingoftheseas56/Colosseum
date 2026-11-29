pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root

    required property var edition
    required property url portrait
    signal stepRequested(int direction)

    color: "#292119"
    clip: true

    Theme { id: theme }

    Image {
        anchors.fill: parent
        source: root.portrait
        sourceSize.width: 440
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.32; color: "transparent" }
            GradientStop { position: 0.71; color: "#6016090b" }
            GradientStop { position: 1; color: "#f1171112" }
        }
    }

    Column {
        width: parent.width - 10
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.min(11, parent.height * 0.065)
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 2
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.edition.name
            color: theme.ink
            font.family: theme.display
            font.pixelSize: Math.min(21, Math.max(13, root.width * 0.1))
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.edition.label
            color: "#eee3cc"
            font.family: theme.ui
            font.pixelSize: Math.min(12, Math.max(9, root.width * 0.077))
        }
    }

    component NarratorArrow: UniverseChromeAction {
        required property int direction
        iconSize: Math.min(28, root.width * 0.22)
        anchors.verticalCenter: parent.verticalCenter
        source: direction < 0 ? "../assets/icons/lucide/chevron-left.svg"
                              : "../assets/icons/lucide/chevron-right.svg"
        accessibleName: direction < 0 ? qsTr("Previous narrator or edition") : qsTr("Next narrator or edition")
        onTriggered: root.stepRequested(direction)
        Rectangle {
            anchors.fill: parent
            z: -1
            radius: width / 2
            color: "#ab151018"
        }
    }

    NarratorArrow {
        objectName: "wizardingPreviousNarrator"
        direction: -1
        x: 3
    }
    NarratorArrow {
        objectName: "wizardingNextNarrator"
        direction: 1
        anchors.right: parent.right
        anchors.rightMargin: 3
    }
}
