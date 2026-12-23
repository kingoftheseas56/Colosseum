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
    // The glow belongs to the poster in hand. Five seconds after letting go of the
    // last one, the wallpaper underneath comes back.
    property bool held: false
    property bool lit: false
    property int linger: 5000
    Timer {
        id: letGo
        interval: ambient.linger
        running: ambient.lit && !ambient.held
        onTriggered: ambient.lit = false
    }
    function light() {
        lit = true
        if (letGo.running) letGo.restart()
    }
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
        if (lightingSource) follow(lightingSource, Window.window.universeArtworkItem)
        else requested = ""
    }
    onLightingSourceChanged: Qt.callLater(updateLighting)
    opacity: !allowed ? 0 : !universeLighting ? (lit ? 1 : 0) : requested && shown ? 0.40 : 0
    Behavior on opacity {
        id: fade
        NumberAnimation { duration: ambient.universeLighting ? 650 : fade.targetValue > 0 ? 360 : 1200 }
    }
    // The picture inside a tile that is drawing this artwork, loaded or on its way.
    function drawing(node, url) {
        if (node instanceof Image && String(node.source) === url
                && (node.status === Image.Ready || node.status === Image.Loading)) return node
        for (const child of node.children) {
            const hit = drawing(child, url)
            if (hit) return hit
        }
        return null
    }
    // item is whatever shows the artwork on screen. Every page decodes covers at its
    // own size, so the glow photographs that picture instead of queueing for a copy.
    function follow(cover, item) {
        if (!allowed || !cover) return
        const resolved = String(Qt.resolvedUrl(cover))
        if (requested === resolved && shown === resolved) { light(); return }
        if (requested === resolved && (waiting || photo.status === Image.Loading)) return
        requested = resolved
        waiting = null
        if (known[resolved]) { show(resolved, known[resolved]); return }
        const picture = item ? drawing(item, resolved) : null
        if (!picture) load(resolved)
        else if (picture.status === Image.Loading) waiting = picture
        else if (!read(picture, resolved)) load(resolved)
    }
    property Image waiting: null
    Connections {
        target: ambient.waiting
        function onStatusChanged() {
            const picture = ambient.waiting, url = ambient.requested
            if (picture.status === Image.Loading) return
            ambient.waiting = null
            if (picture.status !== Image.Ready || String(picture.source) !== url || !ambient.read(picture, url))
                ambient.load(url)
        }
    }
    function load(url) {
        if (String(photo.source) === url) photo.ready()
        else photo.source = url
    }
    function read(picture, url) {
        return picture.grabToImage(result => {
            if (url !== requested) return
            // A recycled tile may have moved on before this frame was drawn.
            if (!picture || String(picture.source) !== url) { load(url); return }
            reader.grab = result
            reader.poster = url
            reader.loadImage(result.url)
            // A grab is already in memory, so Qt sends no imageLoaded for it.
            reader.requestPaint()
        }, Qt.size(32, 48))
    }
    function show(url, picked) {
        if (picked.length !== resting.length) return
        if (Object.keys(known).length >= 300) known = ({})
        known[url] = picked
        if (url !== requested) return
        colors = picked
        shown = url
        light()
    }
    Image {
        id: photo
        visible: false
        width: 32; height: 48
        // For artwork nothing on screen is drawing. Same decode as a ContinueTile poster.
        sourceSize.width: 296; sourceSize.height: 444
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        function ready() {
            const url = String(source)
            if (url !== ambient.requested || status === Image.Loading) return
            if (status !== Image.Ready || !ambient.read(photo, url)) ambient.requested = ""
        }
        onStatusChanged: Qt.callLater(ready)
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
                // Coming back from the wallpaper, start on this poster, not the last one.
                Behavior on color { enabled: ambient.opacity > 0.02; ColorAnimation { duration: 420; easing.type: Easing.OutCubic } }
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
