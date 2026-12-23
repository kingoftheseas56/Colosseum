// One passive observer per window. Inspect only the artwork under a settled
// pointer or keyboard focus. The original controls keep every input event.
import QtQuick

Item {
    id: tracker
    required property Item scene
    required property Item surface
    required property var shell
    anchors.fill: parent
    property point location
    property Item watchedImage
    property Flickable scrollOwner
    property bool keyboard: false
    property bool havePointer: false

    function pointAt(p) {
        if (!enabled) return
        touchReturn.stop()
        keyboard = false
        havePointer = true
        location = p
        // Keep up with a moving pointer instead of waiting for it to stop.
        if (!settle.running) settle.start()
    }
    HoverHandler {
        parent: tracker.scene
        enabled: tracker.enabled
        blocking: false
        readonly property point position: point.position
        onPositionChanged: {
            if (hovered && (!tracker.havePointer || position.x !== tracker.location.x || position.y !== tracker.location.y))
                tracker.pointAt(position)
        }
        onHoveredChanged: {
            if (hovered) tracker.pointAt(position)
            else {
                tracker.havePointer = false
                if (!tracker.keyboard) tracker.watchedImage = null
            }
        }
    }
    PointHandler {
        parent: tracker.scene
        enabled: tracker.enabled
        acceptedDevices: PointerDevice.TouchScreen
        onActiveChanged: {
            if (active) tracker.pointAt(point.position)
            else if (!tracker.keyboard) touchReturn.restart()
        }
    }
    Timer {
        id: touchReturn
        interval: 1700
        onTriggered: if (!tracker.keyboard) {
            tracker.havePointer = false
            tracker.watchedImage = null
        }
    }
    Connections {
        target: tracker.shell
        function onActiveFocusItemChanged() {
            if (!tracker.enabled) return
            if (!tracker.shell.activeFocusItem) {
                if (tracker.keyboard) tracker.watchedImage = null
                return
            }
            tracker.keyboard = true
            settle.restart()
        }
    }
    Connections {
        target: tracker.scrollOwner
        function onContentXChanged() { settle.restart() }
        function onContentYChanged() { settle.restart() }
    }
    onSurfaceChanged: {
        watchedImage = null
        scrollOwner = null
        settle.stop()
    }
    onEnabledChanged: if (!enabled) {
        watchedImage = null
        scrollOwner = null
        settle.stop()
    }

    // Check the actual viewport, including nested clipping shelves.
    function presented(item) {
        if (!enabled || !item || !item.visible || !surface || !surface.enabled) return false
        for (let node = item; node; node = node.parent) {
            if (node.opacity <= 0) return false
            if (node.clip || node === surface) {
                // A single keyboard focus item can span an entire scrolling shelf.
                if (keyboard && item.keyboardArtwork) {
                    const rect = item.mapToItem(node, 0, 0, item.width, item.height)
                    if (rect.x >= node.width || rect.y >= node.height ||
                            rect.x + rect.width <= 0 || rect.y + rect.height <= 0) return false
                } else {
                    const p = item.mapToItem(node, item.width / 2, item.height / 2)
                    if (p.x < 0 || p.x > node.width || p.y < 0 || p.y > node.height) return false
                }
            }
            if (node === surface) return true
        }
        return false
    }

    // Explicit artwork wins over logos, masks and decorative layers. For
    // ordinary pictures use the already resolved source, never an icon.
    function at(node, point) {
        if (!node.visible || node.opacity <= 0 || node.ambientDecoration) return null
        const inside = point.x >= 0 && point.y >= 0 && point.x < node.width && point.y < node.height
        if (!inside && (node.clip || (node.width > 0 && node.height > 0))) return null
        if (inside && node.ambientArtwork) return node
        if (inside && node instanceof Image && node.width >= 42 && node.height >= 42
            && (node.width < surface.width * 0.94 || node.height < surface.height * 0.85)
            && node.source && !/(\/icons\/|\/wallpaper\/|\.svg($|\?))/i.test(String(node.source))) return node
        const children = node.children
        let best = null, top = -Infinity
        for (let i = children.length - 1; i >= 0; --i) {
            const child = children[i]
            if (!child.visible || child.z <= top || child === tracker) continue
            const hit = at(child, child.mapFromItem(node, point.x, point.y))
            if (hit) { best = hit; top = child.z }
        }
        return best
    }
    readonly property string currentArt: {
        if (!watchedImage) return ""
        const url = (keyboard && watchedImage.keyboardArtwork) || watchedImage.ambientArtwork || (watchedImage instanceof Image
            && watchedImage.status === Image.Ready ? String(watchedImage.source) : "")
        return url ? String(Qt.resolvedUrl(url, watchedImage)) : ""
    }
    onCurrentArtChanged: {
        if (currentArt && (keyboard || havePointer) && presented(watchedImage))
            shell.followPoster(currentArt, watchedImage)
    }
    Timer {
        id: settle
        interval: 60
        onTriggered: {
            const root = tracker.surface
            if (!tracker.enabled || !root?.visible || !root.enabled) return
            let p = tracker.location
            if (tracker.keyboard) {
                const focus = tracker.shell.activeFocusItem
                if (tracker.presented(focus) && focus.keyboardArtwork) {
                    tracker.scrollOwner = null
                    tracker.watchedImage = focus
                    return
                }
                if (!tracker.presented(focus) || focus.width >= root.width * 0.95) {
                    tracker.watchedImage = null
                    return
                }
                p = focus.mapToItem(tracker.scene, focus.width / 2, focus.height / 2)
            } else if (!tracker.havePointer) return
            const found = tracker.at(root, root.mapFromItem(tracker.scene, p.x, p.y))
            let scroll = found
            while (scroll && !(scroll instanceof Flickable)) scroll = scroll.parent
            tracker.scrollOwner = scroll
            if (tracker.watchedImage === found && tracker.currentArt && tracker.presented(found)) tracker.shell.followPoster(tracker.currentArt, found)
            else tracker.watchedImage = found
        }
    }
}
