import QtQuick

Item {
    id: indicator

    required property string universeName
    property bool failed: false
    property bool reducedMotion: false
    property bool onSpine: false
    property bool captionBelowSpine: false
    property color bindingTint: "#45404b"

    Theme { id: theme }

    // In the Hall the artwork is already on the shelf. For other entry points,
    // draw a small cloth binding from the franchise colour without fetching art.
    Rectangle {
        anchors.fill: parent
        visible: !indicator.onSpine
        radius: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.lighter(indicator.bindingTint, 1.7) }
            GradientStop { position: 0.16; color: indicator.bindingTint }
            GradientStop { position: 0.82; color: Qt.darker(indicator.bindingTint, 1.25) }
            GradientStop { position: 1.0; color: "#141214" }
        }
        border.color: "#547f7361"
        Repeater {
            model: [8, 11, indicator.width - 12, indicator.width - 9]
            delegate: Rectangle {
                required property real modelData
                x: modelData
                y: 4
                width: 1
                height: parent.height - 8
                color: "#aaa99572"
            }
        }
    }

    Item {
        anchors.fill: parent
        anchors.margins: 2
        clip: true

        Rectangle {
            id: highlight
            objectName: "universeOpeningHighlight"
            readonly property bool moving: indicator.visible && !indicator.reducedMotion && !indicator.failed
            visible: moving
            width: Math.min(parent.width * 0.24, 200)
            height: parent.height * 2
            anchors.verticalCenter: parent.verticalCenter
            rotation: -16
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.43; color: "#12fff4dc" }
                GradientStop { position: 0.50; color: "#37fff5de" }
                GradientStop { position: 0.56; color: "#19fff5de" }
                GradientStop { position: 1; color: "transparent" }
            }
            XAnimator on x {
                from: -highlight.width - indicator.height
                to: indicator.width + indicator.height
                duration: 2900
                loops: Animation.Infinite
                running: highlight.moving
            }
        }
    }

    Text {
        id: statusText
        objectName: "universeOpeningStatus"
        anchors.horizontalCenter: indicator.onSpine ? undefined : parent.horizontalCenter
        anchors.right: indicator.onSpine ? parent.right : undefined
        anchors.rightMargin: 12
        y: !indicator.onSpine ? (parent.height - height) / 2
            : indicator.captionBelowSpine ? parent.height + 1 : parent.height - height - 3
        width: Math.min(implicitWidth, parent.width - 34)
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
        text: indicator.failed ? qsTr("Couldn’t open %1").arg(indicator.universeName)
            : qsTr("Opening %1…").arg(indicator.universeName)
        color: "#f4ead5"
        style: Text.Outline
        styleColor: "#be171516"
        font.family: indicator.onSpine ? theme.ui : theme.display
        font.pixelSize: indicator.onSpine ? 13 : 16
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
}
