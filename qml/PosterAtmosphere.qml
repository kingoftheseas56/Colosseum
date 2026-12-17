// Only the two small colour fields crossfade. The original poster is never
// blurred at window resolution. Retain the last good field during a cache miss.
import QtQuick
import QtQuick.Effects

Item {
    id: ambient
    property string requested: ""
    property int front: -1
    property bool allowed: true
    // On Universe pages the existing painting is the resting state.
    property bool universeLighting: false
    readonly property string lightingSource: universeLighting && visible && Window.window
        ? (Window.window.universeArtwork || "") : ""
    function updateLighting() {
        if (!universeLighting) return
        if (lightingSource) follow(lightingSource)
        else {
            settle.stop()
            requested = ""
        }
    }
    onLightingSourceChanged: Qt.callLater(updateLighting)
    opacity: !allowed ? 0 : !universeLighting ? 0.68 : requested && front >= 0 ? 0.40 : 0
    Behavior on opacity { NumberAnimation { duration: ambient.universeLighting ? 650 : 360 } }
    // The Home shelf's manga and comics tints are available even on a cold offline launch.
    Rectangle {
        anchors.fill: parent
        opacity: Math.max(0, 1 - first.opacity - second.opacity)
        visible: !ambient.universeLighting && opacity > 0.001
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#532f49" }
            GradientStop { position: 0.53; color: "#162236" }
            GradientStop { position: 1; color: "#6a4a32" }
        }
    }
    function seed(cover) {
        if (front < 0 && !requested) follow(cover)
    }
    function follow(cover) {
        if (!allowed || !cover) return
        const resolved = String(Qt.resolvedUrl(cover))
        if (requested === resolved) return
        requested = resolved
        settle.restart()
    }
    Timer {
        id: settle
        interval: 115
        onTriggered: {
            if (fade.running) { restart(); return }
            const layer = ambient.front === 0 ? second : first
            layer.source = ambient.requested
            layer.check()
        }
    }
    component Field: Item {
        id: field
        property alias source: photo.source
        function check() {
            if (photo.status === Image.Error && String(photo.source) === ambient.requested)
                ambient.requested = ""
            if (photo.status !== Image.Ready || String(photo.source) !== ambient.requested) return
            if (field.opacity === 1 || fade.running) return
            ambient.front = field === first ? 0 : 1
            fade.restart()
        }
        anchors.fill: parent
        opacity: 0
        Image {
            id: photo
            visible: false
            width: 96; height: 72
            sourceSize: Qt.size(144,144)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            onStatusChanged: field.check()
        }
        MultiEffect {
            anchors.centerIn: parent
            width: 96; height: 72
            scale: Math.max(field.width / 64, field.height / 40)
            source: photo
            blurEnabled: true; blur: 1; blurMax: 32
            saturation: 0.68; brightness: ambient.universeLighting ? 0.02 : -0.12
            autoPaddingEnabled: false
            layer.enabled: true
            layer.textureSize: Qt.size(96,72)
            layer.smooth: true
        }
    }
    Field { id: first }
    Field { id: second }
    ParallelAnimation {
        id: fade
        NumberAnimation { target: first; property: "opacity"; to: ambient.front === 0 ? 1 : 0; duration: 880 }
        NumberAnimation { target: second; property: "opacity"; to: ambient.front === 1 ? 1 : 0; duration: 880 }
    }
}
