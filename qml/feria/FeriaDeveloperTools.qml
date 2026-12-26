pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtWebEngine

// Qt's built-in Chromium frontend attaches directly to the selected page.
// No listening socket, remote-debugging switch, page scripts or web channel.
Window {
    id: tools
    objectName: "feriaDeveloperTools"
    required property var deck
    required property var sourcePage
    required property var sourceProfile
    readonly property alias view: inspector
    readonly property bool attached: !!sourcePage && inspector.inspectedView === sourcePage
    property bool retiring: false
    flags: Qt.Window
    transientParent: sourcePage ? sourcePage.Window.window : null
    width: 1000
    height: 720
    minimumWidth: 420
    minimumHeight: 300
    color: "#16191f"
    title: "Developer tools" + (sourcePage && sourcePage.temporarySettings ? " (private)" : "")
        + (sourcePage ? "  ·  " + sourcePage.siteOrigin : "")

    function present(element) {
        if (!sourcePage || retiring) return false
        if (!attached) inspector.inspectedView = sourcePage
        if (!attached) return false
        if (element) sourcePage.triggerWebAction(WebEngineView.InspectElement)
        if (visibility === Window.Minimized) showNormal()
        else show()
        raise()
        requestActivate()
        inspector.forceActiveFocus()
        return true
    }
    function detach() {
        retiring = true
        inspector.inspectedView = null
        hide()
    }
    function dismiss() {
        if (!retiring && deck && deck.inspector === tools) deck.closeInspector()
    }
    onClosing: close => { close.accepted = false; dismiss() }
    Shortcut { sequence: "F12"; autoRepeat: false; onActivated: tools.dismiss() }
    Shortcut { sequence: "Ctrl+W"; onActivated: tools.dismiss() }
    Connections {
        target: tools.sourcePage
        function onVisibleChanged() { if (!tools.sourcePage.visible) tools.dismiss() }
        function onClosingSessionChanged() { if (tools.sourcePage.closingSession) tools.dismiss() }
        function onRendererLostChanged() { if (tools.sourcePage.rendererLost) tools.dismiss() }
    }

    WebEngineView {
        id: inspector
        objectName: "feriaInspectorView"
        anchors.fill: parent
        profile: tools.sourceProfile
        backgroundColor: tools.color
        settings.localContentCanAccessFileUrls: false
        settings.javascriptCanOpenWindows: false
        onNavigationRequested: request => {
            if (!request.isMainFrame) return
            const url = String(request.url)
            if (url !== "about:blank" && !url.startsWith("devtools://devtools/")) request.reject()
        }
        onNewWindowRequested: request => {
            if (tools.retiring || !tools.attached || !request.userInitiated || !tools.sourcePage) return
            const url = String(request.requestedUrl)
            if (/^https?:\/\//i.test(url))
                tools.deck.openWebTab(tools.sourcePage.temporarySettings, true, url)
        }
        onPermissionRequested: permission => permission.deny()
        onWindowCloseRequested: tools.dismiss()
        onRenderProcessTerminated: (status, code) => {
            if (status !== WebEngineView.NormalTerminationStatus) tools.dismiss()
        }
        Component.onCompleted: tools.deck.policy.registerRuntimeView(inspector)
    }
}
