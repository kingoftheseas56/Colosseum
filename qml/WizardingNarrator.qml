pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root

    required property string textFamily
    required property var edition
    required property url portrait
    property bool canStep: true
    readonly property bool artworkSettled: picture.status === Image.Ready
        || picture.status === Image.Error || root.portrait.toString() === ""
    signal stepRequested(int direction)

    color: "#292119"
    clip: true

    Theme { id: theme }

    Image {
        id: picture
        anchors.fill: parent
        source: root.portrait
        asynchronous: true
        sourceSize.width: 440
        fillMode: root.edition.key === "full-cast" ? Image.PreserveAspectFit : Image.PreserveAspectCrop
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
            font.family: root.textFamily
            font.pixelSize: Math.min(30, Math.max(14, root.width * 0.105))
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.edition.label
            color: "#eee3cc"
            font.family: root.textFamily
            font.pixelSize: Math.min(13, Math.max(10, root.width * 0.047))
            font.weight: Font.DemiBold
        }
    }

    component NarratorArrow: KeyboardAction {
        id: arrow
        required property int direction
        visible: root.canStep
        width: Math.min(44, root.width * 0.29)
        height: width
        y: root.height * 0.42 - height / 2
        focusRadius: width / 2
        accessibleName: direction < 0 ? qsTr("Previous narrator or edition") : qsTr("Next narrator or edition")
        onTriggered: root.stepRequested(direction)
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: arrow.interactionActive ? "#2b242a" : "#e80c0a10"
            border.color: "#77ffffff"
        }
        Image {
            anchors.centerIn: parent
            width: 22; height: 22
            source: arrow.direction < 0 ? "../assets/icons/lucide/chevron-left.svg"
                                        : "../assets/icons/lucide/chevron-right.svg"
        }
    }

    NarratorArrow {
        objectName: "wizardingPreviousNarrator"
        direction: -1
        x: Math.max(5, Math.min(12, root.width * 0.043))
    }
    NarratorArrow {
        objectName: "wizardingNextNarrator"
        direction: 1
        anchors.right: parent.right
        anchors.rightMargin: Math.max(5, Math.min(12, root.width * 0.043))
    }
}
