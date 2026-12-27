pragma ComponentBehavior: Bound
import QtQuick

// Observe the right button passively. A DragHandler here would prevent
// WebEngine from receiving ordinary clicks and would break context menus.
PointHandler {
    id: stroke
    required property var page
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    acceptedButtons: Qt.RightButton
    target: null
    enabled: page.siteStore?.browserPreferences?.mouseGestures === true
        && page.providerId === "browser" && page.pageTools.active && !page.pageTools.findOpen
        && page.documentReady && !page.suppressed && !page.activitySuspended
        && !page.replacementLoadPending && !page.loading && !page.rendererLost
        && !page.fullScreenActive && !page.clearingSession && !page.adoptingWindowRequest
        && !page.browserRequests.current && !page.browserRequests.printPromptPending
        && !page.pageMenu.visible && !!page.Window.window?.active
    property int generation: -1
    property point origin
    property string action: ""
    property real furthest: 0
    readonly property int distance: 48
    readonly property string hint: {
        if (!active || !action) return ""
        if (action === "left" && page.navCanGoBack) return "Release to go back"
        if (action === "right" && page.navCanGoForward) return "Release to go forward"
        if (action === "down") return page.temporarySettings ? "Release for a new private tab" : "Release for a new tab"
        if (action === "up" && !page.formSubmission) return "Move down to reload"
        if (action === "reload" && !page.formSubmission) return "Release to reload"
        return "No action"
    }
    function reset() {
        generation = -1
        action = ""
        furthest = 0
    }
    function cancel() {
        if (generation >= 0) action = "cancel"
    }
    onEnabledChanged: if (!enabled) reset()
    onActiveChanged: if (active) {
        context.stop()
        reset()
        if (point.modifiers === Qt.NoModifier && point.pressedButtons === Qt.RightButton) {
            generation = page.navigationGeneration
            origin = point.position
        }
    }
    onPointChanged: {
        if (!active || generation < 0) return
        if (point.modifiers !== Qt.NoModifier || (point.pressedButtons & ~Qt.RightButton)) cancel()
        else track(point.position)
    }
    function track(pos) {
        if (action === "cancel" || generation < 0) return
        if (!page.contains(pos)) { cancel(); return }
        const x = pos.x - origin.x, y = pos.y - origin.y
        const ax = Math.abs(x), ay = Math.abs(y)
        if (!action) {
            if (Math.max(ax, ay) < distance) return
            if (ax >= ay * 2) action = x < 0 ? "left" : "right"
            else if (ay >= ax * 2) action = y < 0 ? "up" : "down"
            else { cancel(); return }
        }
        const horizontal = action === "left" || action === "right"
        const length = horizontal ? (action === "left" ? -x : x) : (action === "down" ? y : -y)
        furthest = Math.max(furthest, length)
        if ((horizontal ? ay : ax) > furthest / 2) { cancel(); return }
        if (action === "up" || action === "reload") {
            action = furthest - length >= distance ? "reload" : "up"
        } else if (furthest - length > distance / 2) cancel()
    }
    onGrabChanged: (transition, sample) => {
        if (transition === PointerDevice.CancelGrabPassive) reset()
        if (transition !== PointerDevice.UngrabPassive || generation < 0) return
        const here = page.mapFromItem(null, sample.scenePosition)
        track(here)
        const direction = action
        const valid = enabled && generation === page.navigationGeneration && sample.state === EventPoint.Released
        reset()
        if (!direction || !valid) return
        context.position = here
        context.restart()
        if (direction === "left" && page.navCanGoBack) page.gestureRequested("back")
        else if (direction === "right" && page.navCanGoForward) page.gestureRequested("forward")
        else if (direction === "down") page.gestureRequested("tab")
        else if (direction === "reload" && !page.formSubmission) page.gestureRequested("reload")
    }
    // Chromium can deliver the menu after release. Ignore only the matching
    // request. A fresh right press always belongs to a new interaction.
    readonly property Timer context: Timer {
        property point position
        interval: 800
    }
    function handledMenu(pos) {
        if (!context.running || Math.abs(pos.x - context.position.x) > 2
                || Math.abs(pos.y - context.position.y) > 2) return false
        context.stop()
        return true
    }
}
