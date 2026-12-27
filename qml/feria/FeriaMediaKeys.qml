pragma ComponentBehavior: Bound
import QtQuick
import QtWebEngine
import "FeriaMediaControls.js" as Transport

// The focused window owns its own media keys. Never fan out to hidden
// pages or send keys to the regular profile from a private tab.
Item {
    id: keys
    objectName: "feriaMediaKeys"
    required property var page
    property var floatingPlayer: null
    readonly property bool available: !!(enabled && visible && page && page.visible
        && page.Window.window === keys.Window.window && page.siteOrigin
        && page.documentReady && !page.loading && !page.replacementLoadPending
        && !page.rendererLost && !page.activitySuspended && !page.lifecycleBlocked
        && !page.clearingSession && !page.closingSession && !page.suppressed
        && page.lifecycleState === WebEngineView.LifecycleState.Active
        && page.settings.javascriptEnabled && !page.browserRequests?.current
        && !page.browserRequests?.printTicket && !page.browserRequests?.fileTicket
        && !page.browserRequests?.archiveTicket && (!floatingPlayer?.active || floatingPlayer.ready))
    signal unavailable()

    function control(action, offset) {
        if (!available) return
        if (floatingPlayer?.active) {
            if (action === "skip" && !floatingPlayer.frame.seekable) return
            floatingPlayer.send("key-" + action, offset || 0)
            return
        }
        const owner = page
        const document = page.javascriptEpoch
        const script = Transport.request("key-" + action, 0, offset || 0)
        const sent = owner.evaluateJavaScript(script, function(sample) {
            if (!keys || !keys.available || keys.page !== owner || !owner || owner.javascriptEpoch !== document) return
            if (!sample || sample.denied) keys.unavailable()
        }, WebEngineScript.ApplicationWorld)
        if (!sent) unavailable()
    }

    component MediaShortcut: Shortcut {
        context: Qt.WindowShortcut
        enabled: keys.available
        autoRepeat: false
    }
    MediaShortcut { sequence: "Media Play"; onActivated: keys.control("play") }
    MediaShortcut { sequence: "Media Pause"; onActivated: keys.control("pause") }
    MediaShortcut { sequence: "Toggle Media Play/Pause"; onActivated: keys.control("toggle") }
    MediaShortcut { sequence: "Media Stop"; onActivated: keys.control("stop") }
    MediaShortcut { sequence: "Media Rewind"; autoRepeat: true; onActivated: keys.control("skip", -10) }
    MediaShortcut { sequence: "Media Fast Forward"; autoRepeat: true; onActivated: keys.control("skip", 10) }
}
