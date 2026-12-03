import QtQuick

Item {
    id: indicator

    required property string universeName
    property bool failed: false
    property bool reducedMotion: false
    property bool onSpine: false

    Theme { id: theme }

    Rectangle {
        id: backing
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: indicator.onSpine ? 10 : 0
        anchors.bottomMargin: indicator.onSpine ? 5 : 0
        width: indicator.onSpine ? Math.min(parent.width - 20, statusText.implicitWidth + 18) : parent.width
        height: indicator.onSpine ? 20 : parent.height
        radius: indicator.onSpine ? 5 : 8
        color: "#ed16151a"

        Text {
            id: statusText
            objectName: "universeOpeningStatus"
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: indicator.failed ? qsTr("Couldn’t open %1").arg(indicator.universeName)
                : qsTr("Opening %1…").arg(indicator.universeName)
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 13
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
    }

    Rectangle {
        id: edge
        objectName: "universeOpeningEdge"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: indicator.onSpine ? 12 : 10
        anchors.rightMargin: anchors.leftMargin
        height: 2
        radius: 1
        color: Qt.rgba(theme.gold.r, theme.gold.g, theme.gold.b, indicator.failed ? 0.24 : 0.32)
        clip: true

        Rectangle {
            id: highlight
            readonly property bool moving: indicator.visible && !indicator.reducedMotion && !indicator.failed
            visible: !indicator.failed
            x: moving ? 0 : (edge.width - width) / 2
            width: Math.min(150, edge.width * 0.24)
            height: edge.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.48; color: theme.gold }
                GradientStop { position: 1; color: "transparent" }
            }
            XAnimator on x {
                from: 0
                to: edge.width
                duration: 2100
                loops: Animation.Infinite
                running: highlight.moving
            }
        }
    }
}
