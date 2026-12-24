import QtQuick

// Hands-on zoom shared by the four One Piece sea charts: pinch on touch, wheel or
// trackpad on a computer. The chart point under the fingers or cursor stays there.
// Sits above the map viewport and below its buttons; dragging still pans the viewport.
Item {
    id: gestures

    required property Item host        // the atlas; owns `zoom`
    required property Flickable viewport
    required property Item stage
    // A phone fits the whole chart into its width, so it needs a deeper zoom.
    property real maximumZoom: 2
    // Two fingers belong to the pinch. The viewport must give up a pan already under way.
    // Both trackers can hold the same finger, so compare which finger each one has.
    readonly property bool pinching: pinch.active || (firstFinger.active && secondFinger.active
                                                      && firstFinger.point.id !== secondFinger.point.id)

    anchors.fill: viewport

    function zoomAt(value: real, from: point, to: point): void {
        if (!stage.width || !stage.height) return
        const nx = (viewport.contentX + from.x - stage.x) / stage.width
        const ny = (viewport.contentY + from.y - stage.y) / stage.height
        viewport.cancelFlick()
        host.zoom = Math.max(1, Math.min(maximumZoom, value))
        viewport.contentX = Math.max(0, Math.min(viewport.contentWidth - viewport.width,
                                               nx * stage.width + stage.x - to.x))
        viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height,
                                               ny * stage.height + stage.y - to.y))
    }

    PointHandler { id: firstFinger; acceptedDevices: PointerDevice.TouchScreen }
    PointHandler { id: secondFinger; acceptedDevices: PointerDevice.TouchScreen }

    PinchHandler {
        id: pinch
        objectName: "onePieceMapPinch"
        target: null
        property real startZoom: 1
        property point last
        function follow(): void {
            if (!active) return
            const now = Qt.point(centroid.position.x, centroid.position.y)
            gestures.zoomAt(startZoom * activeScale, last, now)
            last = now
        }
        onActiveChanged: if (active) {
            startZoom = gestures.host.zoom
            last = Qt.point(centroid.position.x, centroid.position.y)
        }
        onActiveScaleChanged: follow()
        onCentroidChanged: follow()
    }

    WheelHandler {
        objectName: "onePieceMapWheel"
        // Windows reports a trackpad pinch as Ctrl + wheel, so both arrive here.
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        acceptedModifiers: Qt.KeyboardModifierMask
        target: null
        onWheel: event => {
            const dy = event.angleDelta.y || event.pixelDelta.y
            if (!dy || Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y)) {
                event.accepted = false
                return
            }
            const at = Qt.point(event.x, event.y)
            gestures.zoomAt(gestures.host.zoom * Math.pow(2, dy / 480), at, at)
            event.accepted = true
        }
    }
}
