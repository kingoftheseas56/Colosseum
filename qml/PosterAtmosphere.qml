// Three colours picked from the poster, blurred into one soft field. The colours
// animate, so a new poster takes over from wherever the glow is.
import QtQuick
import QtQuick.Effects
import "PosterPalette.js" as Palette

Item {
    id: ambient
    property string requested: ""
    // The poster whose colours are showing.
    property string shown: ""
    property bool allowed: true
    // The Home shelf's manga and comics tints are available even on a cold offline launch.
    property var colors: ["#532f49", "#162236", "#6a4a32"]
    property var known: ({})
    // On Universe pages the existing painting is the resting state.
    property bool universeLighting: false
    readonly property string lightingSource: universeLighting && visible && Window.window
        ? (Window.window.universeArtwork || "") : ""
    function updateLighting() {
        if (!universeLighting) return
        if (lightingSource) follow(lightingSource)
        else requested = ""
    }
    onLightingSourceChanged: Qt.callLater(updateLighting)
    opacity: !allowed ? 0 : !universeLighting ? 0.68 : requested && shown ? 0.40 : 0
    Behavior on opacity { NumberAnimation { duration: ambient.universeLighting ? 650 : 360 } }
    function seed(cover) {
        if (!shown && !requested) follow(cover)
    }
    function follow(cover) {
        if (!allowed || !cover) return
        const resolved = String(Qt.resolvedUrl(cover))
        if (requested === resolved) return
        requested = resolved
        if (known[resolved]) show(resolved, known[resolved])
        else if (String(photo.source) === resolved) photo.read()
        else photo.source = resolved
    }
    function show(url, picked) {
        if (picked.length !== 3) return
        known[url] = picked
        if (url !== requested) return
        colors = picked
        shown = url
    }
    Image {
        id: photo
        visible: false
        width: 32; height: 48
        // The same decode as a ContinueTile poster, so Qt hands over the picture
        // already on screen. Any other size queues a second download behind the covers.
        sourceSize.width: 296; sourceSize.height: 444
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        function read() {
            const url = String(source)
            if (url !== ambient.requested) return
            if (status === Image.Error) ambient.requested = ""
            if (status !== Image.Ready) return
            if (!grabToImage(result => {
                // The source may have moved on before this frame was drawn.
                if (url !== ambient.requested || url !== String(photo.source)) return
                reader.grab = result
                reader.poster = url
                reader.loadImage(result.url)
                // A grab is already in memory, so Qt sends no imageLoaded for it.
                reader.requestPaint()
            })) ambient.requested = ""
        }
        onStatusChanged: Qt.callLater(read)
    }
    Canvas {
        id: reader
        property var grab: null
        property string poster
        visible: false
        width: 32; height: 48
        renderStrategy: Canvas.Immediate
        onPaint: {
            if (!grab || !isImageLoaded(grab.url)) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.drawImage(grab.url, 0, 0, width, height)
            const picked = Palette.pick(ctx.getImageData(0, 0, width, height).data, width)
            unloadImage(grab.url)
            grab = null
            ambient.show(poster, picked)
        }
    }
    Item {
        id: field
        visible: false
        width: 96; height: 72
        component Tone: Rectangle {
            required property int tone
            color: ambient.colors[tone]
            Behavior on color { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
        }
        Tone { tone: 1; anchors.fill: parent }
        Tone { tone: 0; x: -20; y: -24; width: 72; height: 72; radius: 36 }
        Tone { tone: 2; x: 46; y: 24; width: 72; height: 72; radius: 36 }
    }
    MultiEffect {
        anchors.centerIn: parent
        width: 96; height: 72
        scale: Math.max(ambient.width / 64, ambient.height / 40)
        source: field
        blurEnabled: true; blur: 1; blurMax: 64
        autoPaddingEnabled: false
        layer.enabled: true
        layer.textureSize: Qt.size(96, 72)
        layer.smooth: true
    }
}
