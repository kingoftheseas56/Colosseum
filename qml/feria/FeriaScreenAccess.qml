// Per-document opt-in. No captured surface, title or permission is saved.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtWebEngine

Item {
    id: access
    required property var browser
    required property bool foreground
    // Only an ordinary, fully loaded browser document can ask. A detached
    // WebEngine popup without Feria's Site information cannot turn this on.
    readonly property string origin: browser?.providerId === "browser" ? browser.siteOrigin || "" : ""
    readonly property bool secure: /^https:\/\/[^@/?#\s]+$/i.test(origin)
        || /^http:\/\/(?:127\.0\.0\.1|\[::1\]|localhost)(?::\d+)?$/i.test(origin)
    readonly property bool available: !!(secure && foreground && browser.Window.window?.active
        && !browser.temporarySettings && !browser.clearingSession && !browser.rendererLost
        && !browser.fullScreenActive && !browser.loading && browser.documentReady
        && !browser.replacementLoadPending && browser.settings?.javascriptEnabled !== false)
    property string allowedOrigin: ""
    property string armedLocation: ""
    property var selection: null
    readonly property bool armed: !!(available && !allowedOrigin && armedLocation
        && armedLocation === String(browser.url))
    signal withdrawn()
    function enableOnce() {
        if (!available || allowedOrigin || armed || !browser.url) return false
        armedLocation = String(browser.url)
        timeout.restart()
        return armed
    }
    function withdraw() {
        const wasArmed = !!armedLocation
        armedLocation = ""
        selection = null
        timeout.stop()
        if (wasArmed) withdrawn()
    }
    onAvailableChanged: if (!available && armedLocation) withdraw()
    Timer {
        id: timeout
        interval: 120000
        onTriggered: access.withdraw()
    }
    // A cancelled navigation, a download, a history API update and loss of
    // focus do not establish that a previously granted stream has ended.
    function replaced() {
        withdraw()
        allowedOrigin = ""
    }
    function isDisplay(type) {
        return type === WebEnginePermission.PermissionType.DesktopVideoCapture
            || type === WebEnginePermission.PermissionType.DesktopAudioVideoCapture
    }
    function current(entry) {
        if (!armed || entry.location !== armedLocation || entry.origin !== origin) return false
        if (entry.kind === "desktop") return !selection
        return !!(selection && entry.request.isValid && isDisplay(entry.request.permissionType)
            && selection === entry.source)
    }
    function select(entry, choice) {
        // The picker verifies the model again just before passing the index.
        // Save the choice first. Qt can deliver permissionRequested inline.
        selection = { name: choice.name, screen: choice.screen }
        timeout.restart()
        if (choice.screen) entry.request.selectScreen(choice.index)
        else entry.request.selectWindow(choice.index)
    }
    function allow(entry) {
        const permission = entry.request
        const site = entry.origin
        permission.grant()
        // Qt can retain a transient decision on the requesting frame. Keep
        // this one-use even if another request follows on that frame.
        if (permission.isValid) permission.reset()
        allowedOrigin = site
        withdraw()
    }
}
