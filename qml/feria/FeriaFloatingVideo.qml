pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtWebEngine
import "FeriaMediaControls.js" as Transport

// A floating window can frame a visible video on the original, unmodified
// browser page. Keep the renderer at its previous layout size. Page input
// stays disabled in this mode. All actions address the selected element.
Item {
    id: surface
    required property var hostWindow
    objectName: "feriaFloatingVideo"
    readonly property alias viewport: canvas
    readonly property var page: active ? hostWindow.page : null
    property var target: null
    property var frame: null
    property bool reading: false
    property bool acting: false
    property bool seekFocused: false
    property int failures: 0
    readonly property bool active: !!target
    readonly property bool ready: !!frame && valid
    readonly property bool playing: ready && !!frame.playing
    readonly property bool valid: !!(page && hostWindow.floating && !hostWindow.retiring && page.providerId === "browser"
        && !page.fullScreenActive && page.documentReady && !page.replacementLoadPending
        && !page.loading && !page.rendererLost && !page.closingSession && !page.clearingSession
        && page.javascriptEpoch === target?.epoch && String(page.url) === target?.url
        && page.settings.javascriptEnabled && !page.browserRequests?.current
        && !page.browserRequests?.printTicket && !page.browserRequests?.fileTicket
        && !page.browserRequests?.archiveTicket && !page.pageTools?.findOpen
        && hostWindow.entry && !hostWindow.entry.closePending && !hostWindow.entry.closeConsent)
    readonly property string fallback: "Video unavailable in this view. Showing the whole tab."
    onValidChanged: if (!valid && active) {
        // Hide the crop now. Clear its target outside the binding that
        // observes the document and prompt state, even on same-URL reload.
        const previous = target
        Qt.callLater(function() {
            if (surface && surface.target === previous) surface.stop()
        })
    }
    function begin(selection) {
        if (!hostWindow.live() || !hostWindow.floating || active || !selection?.key
                || selection.width < 96 || selection.height < 54) return false
        failures = 0
        target = selection
        if (!valid) { stop(); return false }
        forceActiveFocus()
        Qt.callLater(refresh)
        return true
    }
    function stop(reason) {
        if (!active) return
        watchdog.stop()
        target = null
        frame = null
        reading = acting = false
        if (reason && !hostWindow.retiring) hostWindow.notice = reason
        if (!hostWindow.retiring && hostWindow.live() && !hostWindow.page?.browserRequests?.current
                && !hostWindow.entry?.closePending && !hostWindow.page?.pageTools?.findOpen)
            hostWindow.page.forceActiveFocus()
    }
    function refresh() {
        if (!valid || !hostWindow.live() || !hostWindow.visible || hostWindow.visibility === Window.Minimized) return
        if (reading || acting || page.pendingJavaScript) return
        const selected = target
        reading = page.evaluateJavaScript(Transport.request("frame", selected.key, 0), function(data) {
            if (!surface || !surface.valid || surface.target !== selected) return
            surface.reading = false
            if (!data || data.key !== selected.key || !(data.width > 0 && data.height > 0)) {
                surface.frame = null
                if (++surface.failures >= 3) surface.stop(surface.fallback)
                return
            }
            surface.failures = 0
            surface.frame = data
            if (data.denied) surface.stop(surface.fallback)
            else if (surface.monitoring) watchdog.restart()
        }, WebEngineScript.ApplicationWorld)
        if (!reading) stop(fallback)
    }
    function send(action, value) {
        if (!ready || acting || !hostWindow.live()) return
        const selected = target
        acting = page.evaluateJavaScript(Transport.request(action, selected.key, value, true), function(sample) {
            if (!surface || !surface.valid || surface.target !== selected) return
            surface.acting = false
            if (!sample || sample.key !== selected.key || sample.denied) {
                surface.stop(surface.fallback)
                return
            }
            surface.frame = sample
            if (surface.monitoring) watchdog.restart()
        }, WebEngineScript.ApplicationWorld)
        if (!acting) stop(fallback)
    }
    function toggle() { send(playing ? "pause" : "play", 0) }
    function skip(delta) {
        if (ready && frame.seekable) send("skip", delta)
    }
    readonly property bool monitoring: active && hostWindow.visible && hostWindow.visibility !== Window.Minimized
    onMonitoringChanged: {
        if (monitoring) watchdog.restart()
        else watchdog.stop()
    }
    Timer {
        interval: 400
        running: surface.monitoring
        repeat: true
        onTriggered: surface.refresh()
    }
    Timer {
        id: watchdog
        interval: 4500
        onTriggered: surface.stop(surface.fallback)
    }
    Shortcut { sequence: "Space"; enabled: surface.ready; onActivated: surface.toggle() }
    Shortcut { sequence: "Esc"; enabled: surface.active; onActivated: surface.stop() }
    component Arrow: Shortcut { enabled: surface.ready && !surface.seekFocused }
    Arrow { sequence: "Left"; onActivated: surface.skip(-10) }
    Arrow { sequence: "Right"; onActivated: surface.skip(10) }
    Arrow { sequence: "Down"; onActivated: surface.send("volumeStep", -1) }
    Arrow { sequence: "Up"; onActivated: surface.send("volumeStep", 1) }
    Rectangle { anchors.fill: parent; visible: surface.active; color: "black" }
    Item {
        id: crop
        readonly property real fit: surface.ready ? Math.min(
            surface.width / (surface.target.width * surface.frame.width),
            surface.height / (surface.target.height * surface.frame.height)) : 1
        width: surface.ready ? surface.target.width * surface.frame.width * fit : surface.width
        height: surface.ready ? surface.target.height * surface.frame.height * fit : surface.height
        anchors.centerIn: parent
        clip: surface.active
        Item {
            id: canvas
            width: surface.active ? surface.target.width : surface.width
            height: surface.active ? surface.target.height : surface.height
            x: surface.ready ? -surface.frame.x * width * scale : 0
            y: surface.ready ? -surface.frame.y * height * scale : 0
            scale: crop.fit
            transformOrigin: Item.TopLeft
            enabled: !surface.active
            opacity: !surface.active || surface.ready ? 1 : 0
        }
        MouseArea {
            anchors.fill: parent
            visible: surface.active
            acceptedButtons: Qt.AllButtons
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => { if (mouse.button === Qt.LeftButton) surface.toggle() }
            onWheel: event => event.accepted = true
        }
    }
}
