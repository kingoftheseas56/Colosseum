pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import "../account" as AccountUi
import ".." as Colosseum
import QtWebEngine

// Qt's built-in Chromium frontend attaches directly to the selected page.
// No listening socket, remote-debugging switch, page scripts or web channel.
Window {
    id: tools
    objectName: "feriaDeveloperTools"
    required property var deck
    required property var sourcePage
    required property var sourceProfile
    // Source windows only accept the exact committed page selected by the user.
    // Never add view-source to ordinary browser or popup navigation policy.
    property string sourceAddress: ""
    readonly property bool sourceMode: sourceAddress.length > 0
    readonly property alias view: inspector
    readonly property bool attached: !!sourcePage && inspector.inspectedView === sourcePage
    property bool retiring: false
    flags: Qt.Window
    // Independent keyboard scope. A transient parent would also match the
    // original page's Ctrl+F, Ctrl+W and F12 shortcuts in this window.
    transientParent: null
    property bool sourceReady: false
    property bool sourceFailed: false
    width: 1000
    height: 720
    minimumWidth: 420
    minimumHeight: 300
    color: "#16191f"
    title: (sourceMode ? "View source" : "Developer tools") + (sourcePage && sourcePage.temporarySettings ? " (private)" : "")
        + (sourcePage ? "  ·  " + sourcePage.siteOrigin : "")

    function present(element) {
        if (!sourcePage || retiring) return false
        if (sourceMode) {
            if (!inspector.url.toString()) inspector.url = "view-source:" + sourceAddress
        } else {
            if (!attached) inspector.inspectedView = sourcePage
            if (!attached) return false
            if (element) sourcePage.triggerWebAction(WebEngineView.InspectElement)
        }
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
    Colosseum.Theme { id: theme }
    // Anchor shortcuts to an item in this top-level window. Otherwise a
    // transient window can send Ctrl+F to its source page.
    Item {
        Shortcut {
            sequence: "Ctrl+F"
            enabled: tools.sourceMode
            onActivated: { search.forceActiveFocus(); search.selectAll() }
        }
        Shortcut {
            sequence: "Escape"
            enabled: tools.sourceMode
            onActivated: {
                if (search.text) { search.clear(); inspector.forceActiveFocus() }
                else tools.dismiss()
            }
        }
        Shortcut { sequence: "F12"; autoRepeat: false; onActivated: tools.dismiss() }
        Shortcut { sequence: "Ctrl+W"; onActivated: tools.dismiss() }
    }
    Connections {
        target: tools.sourcePage
        function onVisibleChanged() { if (!tools.sourcePage.visible) tools.dismiss() }
        function onUrlChanged() {
            if (tools.sourceMode && String(tools.sourcePage.url) !== tools.sourceAddress) tools.dismiss()
        }
        function onClosingSessionChanged() { if (tools.sourcePage.closingSession) tools.dismiss() }
        function onRendererLostChanged() { if (tools.sourcePage.rendererLost) tools.dismiss() }
    }

    RowLayout {
        id: bar
        visible: tools.sourceMode
        anchors { top: parent.top; left: parent.left; right: parent.right; margins: 10 }
        height: 38
        spacing: 8
        Text {
            Layout.fillWidth: true; Layout.minimumWidth: 0
            color: theme.ink; font.family: theme.ui; font.pixelSize: 14
            textFormat: Text.PlainText
            text: tools.sourceAddress
            elide: Text.ElideRight
        }
        TextField {
            id: search
            objectName: "feriaSourceFind"
            Layout.preferredWidth: Math.min(230, tools.width / 3)
            implicitHeight: 36
            placeholderText: "Find in source"
            placeholderTextColor: theme.inkDimmer
            Accessible.name: placeholderText
            font.family: theme.ui; font.pixelSize: 14
            leftPadding: 12
            verticalAlignment: TextInput.AlignVCenter
            color: theme.ink
            selectByMouse: true
            background: Rectangle { radius: 8; color: theme.glassHi; border.color: search.activeFocus ? theme.gold : theme.edge }
            onTextChanged: if (tools.sourceMode) inspector.findText(text)
            onAccepted: inspector.findText(text)
        }
        Text {
            id: result
            objectName: "feriaSourceMatches"
            font.family: theme.ui; font.pixelSize: 13
            color: theme.inkDim
            visible: search.text.length > 0
        }
        AccountUi.AccountButton {
            text: "Previous"
            implicitWidth: 84; implicitHeight: 34
            enabled: !!search.text
            onClicked: inspector.findText(search.text, WebEngineView.FindBackward)
        }
        AccountUi.AccountButton {
            text: "Next"
            implicitWidth: 64; implicitHeight: 34
            enabled: !!search.text
            onClicked: inspector.findText(search.text)
        }
    }
    WebEngineView {
        id: inspector
        objectName: "feriaInspectorView"
        anchors.fill: parent
        anchors.topMargin: tools.sourceMode ? bar.height + 20 : 0
        profile: tools.sourceProfile
        backgroundColor: tools.sourceMode ? "white" : tools.color
        settings.localContentCanAccessFileUrls: false
        settings.javascriptEnabled: !tools.sourceMode
        settings.autoLoadImages: !tools.sourceMode
        settings.focusOnNavigationEnabled: !tools.sourceMode
        onLoadingChanged: info => {
            if (!tools.sourceMode) return
            tools.sourceReady = info.status === WebEngineView.LoadSucceededStatus
            tools.sourceFailed = info.status === WebEngineView.LoadFailedStatus
                || info.status === WebEngineView.LoadStoppedStatus
        }
        settings.pluginsEnabled: false
        onFindTextFinished: match => {
            if (tools.sourceMode) result.text = match.activeMatch + " / " + match.numberOfMatches
        }
        settings.javascriptCanOpenWindows: false
        onNavigationRequested: request => {
            if (!request.isMainFrame) return
            const url = String(request.url)
            if (tools.sourceMode) {
                if (url !== "view-source:" + tools.sourceAddress
                    && !(url === tools.sourceAddress && String(inspector.url) === "view-source:" + url))
                    request.reject()
            } else if (url !== "about:blank" && !url.startsWith("devtools://devtools/")) request.reject()
        }
        onNewWindowRequested: request => {
            if (tools.retiring || !tools.attached || !request.userInitiated || !tools.sourcePage) return
            const url = String(request.requestedUrl)
            if (/^https?:\/\//i.test(url))
                tools.deck.openWebTab(tools.sourcePage.temporarySettings, true, url)
        }
        onPermissionRequested: permission => permission.deny()
        onAuthenticationDialogRequested: request => { request.accepted = true; request.dialogReject() }
        onContextMenuRequested: request => { if (tools.sourceMode) request.accepted = true }
        onWindowCloseRequested: tools.dismiss()
        onRenderProcessTerminated: (status, code) => {
            if (status !== WebEngineView.NormalTerminationStatus) tools.dismiss()
        }
        Component.onCompleted: tools.deck.policy.registerRuntimeView(inspector)
    }
    Text {
        visible: tools.sourceMode && tools.sourceFailed
        anchors.centerIn: parent
        text: "Couldn’t load this page’s source."
        color: theme.ink; font.family: theme.ui; font.pixelSize: 16
    }
}
