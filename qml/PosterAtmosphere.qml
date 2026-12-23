// The whole poster, extremely blurred: a few averaged cells stretched across the
// window and softened. The cells animate, so a new poster takes over from wherever the glow is.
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
    property var colors: resting
    readonly property var resting: Array.from({ length: Palette.columns * Palette.rows },
        (_, i) => ["#532f49", "#3a2a42", "#162236", "#33304a", "#5a3a46"][Math.floor(i % Palette.columns * 5 / Palette.columns)])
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
    opacity: !allowed ? 0 : !universeLighting ? 1 : requested && shown ? 0.40 : 0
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
        if (picked.length !== resting.length) return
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
        // MultiEffect below shows the middle 64 by 40, so the poster fills that and
        // the outer cells run on to the edge.
        Repeater {
            model: ambient.resting.length
            Rectangle {
                required property int index
                readonly property int column: index % Palette.columns
                readonly property int row: Math.floor(index / Palette.columns)
                x: column === 0 ? 0 : 16 + column * 64 / Palette.columns
                y: row === 0 ? 0 : 16 + row * 40 / Palette.rows
                width: (column === Palette.columns - 1 ? 96 : 16 + (column + 1) * 64 / Palette.columns) - x
                height: (row === Palette.rows - 1 ? 72 : 16 + (row + 1) * 40 / Palette.rows) - y
                color: ambient.colors[index]
                Behavior on color { ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
            }
        }
    }
    MultiEffect {
        anchors.centerIn: parent
        width: 96; height: 72
        scale: Math.max(ambient.width / 64, ambient.height / 40)
        source: field
        blurEnabled: true; blur: 1; blurMax: 32
        autoPaddingEnabled: false
        layer.enabled: true
        layer.textureSize: Qt.size(96, 72)
        layer.smooth: true
    }
}
