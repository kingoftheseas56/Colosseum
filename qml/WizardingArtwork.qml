import QtQuick
import QtQuick.Controls

Item {
    id: root

    required property string title
    required property url artwork
    property string treatment: "flat"
    property bool reducedMotion: false
    property bool available: true
    signal triggered()

    readonly property bool hinged: treatment === "book"
    readonly property bool framed: treatment === "frame"
    readonly property real frameWidth: framed ? Math.max(4, width * 0.044) : 0

    Theme { id: theme }

    Rectangle {
        anchors.fill: front
        anchors.leftMargin: root.hinged ? 3 : 0
        anchors.topMargin: root.hinged ? 3 : 0
        anchors.rightMargin: root.hinged ? -3 : 0
        radius: 2
        color: root.hinged ? "#d6c7a2" : "#100e12"
        border.color: root.hinged ? "#a38f67" : "#191318"
        visible: root.hinged || root.framed
    }

    Item {
        id: front
        anchors.fill: parent
        transform: Rotation {
            origin.x: 0
            origin.y: front.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.hinged && action.interactionActive ? -22 : 0
            Behavior on angle { NumberAnimation { duration: root.reducedMotion ? 0 : 220; easing.type: Easing.OutCubic } }
        }

        Rectangle {
            anchors.fill: parent
            visible: root.framed
            radius: 2
            border.color: "#9d7e58"
            gradient: Gradient {
                GradientStop { position: 0; color: "#a78c65" }
                GradientStop { position: 0.13; color: "#4b3525" }
                GradientStop { position: 0.58; color: "#211818" }
                GradientStop { position: 1; color: "#785b3e" }
            }
        }

        Image {
            id: picture
            objectName: root.objectName ? root.objectName + "_art" : ""
            anchors.fill: parent
            anchors.margins: root.frameWidth
            source: root.artwork
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 520
        }

        Rectangle {
            anchors.left: picture.left
            anchors.top: picture.top
            anchors.bottom: picture.bottom
            width: root.hinged ? Math.max(4, root.width * 0.06) : 0
            visible: root.hinged
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#a5000000" }
                GradientStop { position: 0.48; color: "#2affffff" }
                GradientStop { position: 1; color: "transparent" }
            }
        }

        Text {
            anchors.centerIn: picture
            width: picture.width - 12
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            visible: picture.status === Image.Error || picture.status === Image.Null
            text: root.title
            textFormat: Text.PlainText
            font.family: theme.display
            font.pixelSize: 16
            color: theme.ink
        }
    }

    KeyboardAction {
        id: action
        anchors.fill: parent
        accessibleName: root.title
        focusEnabled: root.available && visible && enabled
        focusRadius: 2
        onTriggered: if (root.available) root.triggered()
    }

    ToolTip.visible: action.hovered
    ToolTip.delay: 500
    ToolTip.text: root.available ? root.title : qsTr("%1 · Vinyl is unavailable").arg(root.title)
}
