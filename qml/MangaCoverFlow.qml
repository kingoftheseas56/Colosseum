// Shared glass-table volume display. Consumers own acquisition and route state.
pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: flow
    property var volumes: []
    property string seriesTitle: ""
    property bool reducedMotion: false
    property bool allowCoverEdgeSpine: false
    property bool selecting: false
    property color gold: "#f0c44a"
    property color pageColor: "transparent"
    property var coverFor: row => row.cover || ""
    property var tokenFor: row => String(row.number)
    property var stateFor: row => ""
    property var inFlight: row => false
    property var downloadFor: row => -1
    property var progressFor: row => -1
    property var selectedFor: row => false
    readonly property int count: volumes.length
    readonly property bool compact: width < 600
    readonly property bool maskSupported: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property bool shortSeries: count > 0 && count <= 5
    readonly property int radius: compact ? 3 : 6
    readonly property int slots: Math.min(count, 17)
    readonly property real tableY: height * 0.70
    readonly property real centerHeight: Math.max(1, Math.min(tableY * 0.66, width / (compact ? 3.05 : 4.2)))
    readonly property real unit: centerHeight * 0.69
    readonly property real stepPx: Math.max(1, slotX(1))
    readonly property real contentX: position * stepPx
    property real position: 0
    property int currentIndex: count ? 0 : -1
    property int liveCount: 0
    property bool moving: drag.active || glide.running
    property bool keyboardFocus: false
    property real dragOrigin: 0
    property real pendingWheel: 0
    signal centered(int index)
    property var pressHandler: null
    signal opened(int index)
    implicitHeight: compact ? Math.max(300, width * 0.8) : Math.min(600, Math.max(340, width * 0.5))
    focusPolicy: count ? Qt.TabFocus : Qt.NoFocus
    Accessible.role: Accessible.List
    Accessible.name: seriesTitle.length ? seriesTitle + " volumes" : "Volumes"
    Accessible.description: currentIndex >= 0 && currentIndex < count
                            ? "Volume " + tokenFor(volumes[currentIndex]) + " centered" : ""

    function wrap(i) { return count ? ((i % count) + count) % count : 0 }
    function sample(values, d) {
        const a = Math.min(values.length - 1, Math.abs(d))
        const i = Math.floor(a)
        return values[i] + (values[Math.min(i + 1, values.length - 1)] - values[i]) * (a - i)
    }
    function distance(index) {
        return wrap(index - position + count / 2) - count / 2
    }
    function slotX(d) {
        return Math.sign(d) * unit * sample([0, .91, 1.61, 2.23, 2.80, 3.31, 3.77, 4.21, 4.65, 5.09], d)
    }
    function seamCycles(p) {
        const last = Math.floor(p)
        // The gap lives only between the last book and volume 1, including during a drag.
        return Math.floor(last / count) + (wrap(last) === count - 1 ? p - last : 0)
    }
    function bookX(d) {
        return width / 2 + slotX(d) + unit * 0.78 * 0.35 * (seamCycles(position + d) - seamCycles(position))
    }
    function commit(value) {
        const next = count ? wrap(Math.round(value)) : -1
        if (next !== currentIndex) {
            currentIndex = next
            centered(next)
            if (activeFocus && next >= 0 && Accessible.announce)
                Accessible.announce("Volume " + tokenFor(volumes[next]), Accessible.Polite)
        }
    }
    function move(value, quick) {
        if (!count) return
        glide.stop()
        if (reducedMotion || shortSeries || Math.abs(position - value) < 0.001) position = value
        else {
            glide.to = value
            glide.duration = quick ? 160 : 340
            glide.start()
        }
        commit(value)
    }
    function selectIndex(index, immediate) {
        if (index < 0 || index >= count) return
        const value = shortSeries ? index : position + distance(index)
        if (immediate) {
            glide.stop()
            position = Math.round(value)
            commit(position)
        } else move(Math.round(value), false)
    }
    function step(delta, quick) {
        if (shortSeries) {
            keys.moveTo(currentIndex + delta, Qt.TabFocusReason)
            return
        }
        const from = glide.running ? glide.to : Math.round(position)
        move(from + delta, quick)
    }
    function activate(index, touch) {
        if (index < 0 || index >= count) return
        keyboardFocus = false
        forceActiveFocus(Qt.MouseFocusReason)
        // An app adapter may consume the press (selection, or a legacy touch action).
        invokePress(index, touch)
    }
    function defaultPress(index) {
        if (index === currentIndex) opened(index)
        else selectIndex(index, false)
    }
    onVolumesChanged: {
        if (!count) { glide.stop(); position = 0; currentIndex = -1 }
        else if (currentIndex < 0 || currentIndex >= count) selectIndex(0, true)
    }
    function invokePress(index, touch) {
        if (pressHandler) pressHandler(index, touch)
        else defaultPress(index)
    }
    Keys.onPressed: event => {
        if (!count) return
        keyboardFocus = true
        switch (event.key) {
        case Qt.Key_Left: step(-1, event.isAutoRepeat); break
        case Qt.Key_Right: step(1, event.isAutoRepeat); break
        case Qt.Key_PageUp: step(-5, event.isAutoRepeat); break
        case Qt.Key_PageDown: step(5, event.isAutoRepeat); break
        case Qt.Key_Home: selectIndex(0, false); break
        case Qt.Key_End: selectIndex(count - 1, false); break
        case Qt.Key_Return:
        case Qt.Key_Enter:
            keys.activated(currentIndex)
            break
        default: keys.handle(event); return
        }
        event.accepted = true
    }
    KeyboardCollectionController {
        id: keys
        view: flow
        orientation: "horizontal"
        pageStep: 5
        positionIndexFn: index => { flow.position = index; flow.centered(index) }
        onActivated: index => {
            if (index >= 0) {
                if (flow.selecting) flow.invokePress(index, false)
                else flow.opened(index)
            }
        }
    }
    NumberAnimation { id: glide; target: flow; property: "position"; easing.type: Easing.OutCubic }

    CoverFan {
        id: fan
        visible: flow.shortSeries
        anchors.centerIn: parent
        width: flow.width
        coverH: Math.round(flow.centerHeight)
        coverW: Math.round(coverH * 0.69)
        compactLayout: flow.compact
        reducedMotion: flow.reducedMotion
        currentIndex: flow.currentIndex
        automationNameFor: index => "tankobanVolumeCard_" + flow.tokenFor(flow.volumes[index])
        decoration: fanMarks
        books: visible ? flow.volumes.map(row => ({cover: flow.coverFor(row),
                                title: "Volume " + flow.tokenFor(row), c1: "#282a30", c2: "#121318"})) : []
        onActivated: index => flow.activate(index, false)
    }

    Component {
        id: fanMarks
        MangaVolumeMarks {
            property int index: -1
            readonly property var row: flow.volumes[index] || ({})
            owned: flow.stateFor(row) === "ready"
            downloading: flow.inFlight(row)
            selected: flow.selectedFor(row)
            download: flow.downloadFor(row)
            reading: flow.progressFor(row)
            focused: flow.activeFocus && flow.keyboardFocus && index === flow.currentIndex
            gold: flow.gold
        }
    }

    Item {
        id: stage
        anchors.fill: parent
        visible: flow.count > 5
        clip: true
        layer.enabled: flow.maskSupported
        layer.effect: ShaderEffect {
            property var source
            property vector4d fadeEdges: Qt.vector4d(.08, .08, .10, 0)
            fragmentShader: "shaders/glass-fade.frag.qsb"
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#000000" }
                GradientStop { position: 0.56; color: "#050608" }
                GradientStop { position: 1; color: "#000000" }
            }
        }
        Rectangle {
            y: flow.tableY
            width: parent.width
            height: parent.height - y
            gradient: Gradient {
                GradientStop { position: 0; color: "#0b0c10" }
                GradientStop { position: 1; color: "#000000" }
            }
        }
        Rectangle { y: flow.tableY; width: parent.width; height: 1; color: "#18191c" }

        PathView {
            id: ring
            anchors.fill: parent
            interactive: false // Keep the vertical gesture available to the outer Flickable.
            model: stage.visible ? flow.volumes : []
            pathItemCount: Math.max(1, flow.slots)
            cacheItemCount: 0
            offset: flow.wrap(Math.floor(flow.slots / 2) - flow.position)
            highlightRangeMode: PathView.NoHighlightRange
            path: Path {
                startX: 0; startY: 0
                PathLine { x: ring.width; y: 0 }
            }
            delegate: Item {
                id: cell
                required property int index
                required property var modelData
                readonly property real d: flow.distance(index)
                readonly property real depth: Math.abs(d)
                readonly property real turn: Math.sign(d) * flow.sample([0,35,40,42,44,45,45], d)
                readonly property real h: flow.centerHeight * flow.sample([1,.78,.66,.58,.52,.47,.43,.37,.30], d)
                readonly property real dark: flow.sample([0,0,0,.10,.30,.55,.80,.95], d)
                readonly property real blur: flow.sample([0,0,0,0,2,4,7,7], d)
                width: 0
                height: 0
                z: 40 - depth
                Component.onCompleted: flow.liveCount++
                Component.onDestruction: flow.liveCount--

                MangaGlassTableBook {
                    id: book
                    objectName: "tankobanVolumeCard_" + flow.tokenFor(cell.modelData)
                    x: flow.bookX(cell.d) - width / 2 - cell.x
                    y: flow.tableY - flow.centerHeight * flow.sample([0,.03,.06,.09,.12,.14,.16,.18], cell.d)
                       - height - cell.y - (hovered && cell.index === flow.currentIndex && cell.depth < .05 ? 4 : 0)
                    height: Math.max(1, cell.h)
                    maxCoverWidth: flow.unit * (cell.h / flow.centerHeight) * 1.13
                    decodeHeight: flow.centerHeight * 2
                    opacity: Math.min(1, Math.max(0, flow.radius + .95 - cell.depth))
                    visible: cell.depth < flow.radius + .95
                    enabled: visible && opacity > .15
                    cover: flow.coverFor(cell.modelData)
                    spine: cell.modelData.spine || ""
                    allowCoverEdgeSpine: flow.allowCoverEdgeSpine
                    rightBound: cell.modelData.binding === "right"
                                || (flow.allowCoverEdgeSpine && cell.modelData.binding !== "left")
                    label: flow.tokenFor(cell.modelData)
                    accessibleLabel: "Volume " + label + (flow.seriesTitle ? ", " + flow.seriesTitle : "")
                    turn: cell.turn
                    darkness: Math.max(0, cell.dark - (hovered ? .13 : 0))
                    blurRadius: cell.blur
                    gold: flow.gold
                    focused: flow.activeFocus && flow.keyboardFocus && cell.index === flow.currentIndex
                    owned: flow.stateFor(cell.modelData) === "ready"
                    downloading: flow.inFlight(cell.modelData)
                    download: flow.downloadFor(cell.modelData)
                    reading: flow.progressFor(cell.modelData)
                    selected: flow.selectedFor(cell.modelData)
                    onActivated: touch => flow.activate(cell.index, touch)
                }
            }
        }

        DragHandler {
            id: drag
            target: null
            yAxis.enabled: false
            onActiveChanged: {
                if (active) {
                    glide.stop()
                    flow.dragOrigin = flow.position + activeTranslation.x / flow.stepPx
                } else if (flow.count) {
                    const speed = flow.reducedMotion ? 0 : Math.max(-3, Math.min(3, centroid.velocity.x * .16 / flow.stepPx))
                    flow.move(Math.round(flow.position - speed), false)
                }
            }
            onActiveTranslationChanged: if (active) flow.position = flow.dragOrigin - activeTranslation.x / flow.stepPx
        }
        WheelHandler {
            orientation: Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            target: null
            onWheel: event => {
                const dx = event.pixelDelta.x || event.angleDelta.x
                if (!dx || Math.abs(event.angleDelta.y) > Math.abs(event.angleDelta.x) && !event.pixelDelta.x) {
                    event.accepted = false
                    return
                }
                if (!event.pixelDelta.x) {
                    flow.step(dx < 0 ? 1 : -1, true)
                    return
                }
                glide.stop()
                flow.position -= dx / flow.stepPx
                wheelSettle.restart()
            }
        }
        Timer { id: wheelSettle; interval: 90; onTriggered: flow.move(Math.round(flow.position), true) }

        Rectangle {
            visible: !flow.maskSupported
            anchors.left: parent.left; height: parent.height; width: parent.width * .08
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: flow.pageColor }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Rectangle {
            visible: !flow.maskSupported
            anchors.right: parent.right; height: parent.height; width: parent.width * .08
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 1; color: flow.pageColor }
            }
        }
        Rectangle {
            visible: !flow.maskSupported
            width: parent.width; height: parent.height * .10
            gradient: Gradient {
                GradientStop { position: 0; color: flow.pageColor }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
}
