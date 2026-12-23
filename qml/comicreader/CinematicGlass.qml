// Cinematic Reading's controls sit in pieces of clear glass. House.Glass frosts what is behind it; this
// bends it at the rim as well, which a blur cannot do. Place it directly in the scene it looks through.
import QtQuick
import QtQuick.Effects

Item {
    id: glass
    property Item scene                 // a ShaderEffectSource of what is behind, mipmapped
    property bool shown: true
    property real radius: 27
    property real frost: 1
    property real smoke: .26
    default property alias content: holder.data

    opacity: shown ? 1 : 0
    visible: opacity > 0
    scale: shown ? 1 : .8
    Behavior on opacity { NumberAnimation { duration: 260 } }
    Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutBack } }

    RectangularShadow {
        anchors.fill: parent
        radius: glass.radius
        offset.y: 8; blur: 28
        color: "#52000000"
    }
    ShaderEffect {
        anchors.fill: parent
        property Item scene: glass.scene
        property real radius: glass.radius
        property real frost: glass.frost
        property real smoke: glass.smoke
        property size size: Qt.size(width, height)
        property vector4d place: Qt.vector4d(glass.x / glass.parent.width, glass.y / glass.parent.height,
                                             width / glass.parent.width, height / glass.parent.height)
        fragmentShader: "../shaders/cinematic-glass.frag.qsb"
    }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: wheel => wheel.accepted = false }   // the glass itself is no way to press play
    Item { id: holder; anchors.fill: parent }
}
