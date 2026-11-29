import QtQuick
import QtQuick.Controls
import "ExtensionsStoreApi.js" as StoreApi

Popup {
    id: dialog
    objectName: "essentialInstallDialog"
    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    width: Math.min(420, parent ? parent.width - 32 : 420)
    padding: 20

    property var registry: typeof Extensions !== "undefined" ? Extensions : null
    property var vinylPackage: typeof VinylResolverAddon !== "undefined" ? VinylResolverAddon : null
    property var request: null
    property var installingRequest: null
    property string pendingUrl: ""
    property string pendingId: ""
    property string errorText: ""
    property Item returnFocus: null
    readonly property bool busy: pendingUrl.length > 0
    readonly property var entries: registry ? (registry.revision, registry.installed()) : []
    readonly property var existing: request ? matchingEntry(request.addon.id, entries) : null
    readonly property var roster: StoreApi.essentialsPreview([])
    readonly property string actionText: existing && existing.enabled ? qsTr("Continue")
        : existing ? qsTr("Enable") : qsTr("Install")

    function matchingEntry(id, rows) {
        var first = null
        for (const row of rows) {
            if (row.id !== id) continue
            if (row.enabled === true) return row
            if (!first) first = row
        }
        return first
    }

    function addonFor(id) {
        if (id === "colosseum.vinyl.ytdlp")
            return vinylPackage ? StoreApi.vinylResolver(vinylPackage.address) : null
        return roster.find(addon => addon.id === id)
    }

    function ask(id, owner, resume) {
        if (!registry || !owner) return false
        const addon = addonFor(id)
        if (!addon || !addon.manifestUrl) return false
        const row = matchingEntry(id, registry.installed())
        if (row && row.enabled === true) return false
        if (request) return true
        request = { addon: addon, owner: owner, resume: resume }
        errorText = ""
        returnFocus = owner.Window.window ? owner.Window.window.activeFocusItem : null
        open()
        return true
    }

    function finish(success, message) {
        const next = installingRequest
        installingRequest = null
        pendingUrl = ""
        pendingId = ""
        if (!next || next !== request) return
        if (!success) {
            errorText = String(message || qsTr("Installation failed. Try again."))
                .replace(/(?:https?|stremio):\/\/[^\s"'<>]+/gi, qsTr("[add-on address]"))
            return
        }
        close()
        Qt.callLater(function() {
            if (next.owner && next.owner.visible && next.resume) next.resume()
        })
    }

    function confirm() {
        const next = request
        if (!next || busy || !registry) return
        const row = matchingEntry(next.addon.id, registry.installed())
        installingRequest = next
        pendingId = next.addon.id
        pendingUrl = row ? row.transportUrl : registry.normalizeUrl(next.addon.manifestUrl)
        errorText = ""
        if (row) {
            if (row.enabled !== true) registry.setEnabledInstance(row.transportUrl, true)
            const updated = matchingEntry(next.addon.id, registry.installed())
            const enabled = updated && updated.enabled === true
            finish(enabled, enabled ? "" : qsTr("The add-on could not be enabled. Try again."))
        } else {
            registry.install(pendingUrl)
        }
    }

    onOpened: accept.forceActiveFocus(Qt.PopupFocusReason)
    onAboutToHide: request = null
    onClosed: {
        if (returnFocus && returnFocus.visible)
            returnFocus.forceActiveFocus(Qt.PopupFocusReason)
        returnFocus = null
    }

    Connections {
        target: dialog.request ? dialog.request.owner : null
        function onVisibleChanged() {
            if (!target.visible) dialog.close()
        }
    }

    Connections {
        target: dialog.registry
        function onInstallFinished(id, name) {
            if (!dialog.busy) return
            const installed = dialog.registry.installed().find(row => row.transportUrl === dialog.pendingUrl)
            if (installed && installed.id === id)
                dialog.finish(id === dialog.pendingId && installed.enabled === true,
                              qsTr("This address did not enable the requested add-on."))
        }
        function onInstallFailed(url, reason) {
            if (dialog.busy && dialog.registry.normalizeUrl(url) === dialog.pendingUrl)
                dialog.finish(false, reason)
        }
    }

    Theme { id: theme }
    background: Rectangle {
        radius: 16
        color: theme.vaultSurface
        border.color: theme.edge
    }
    contentItem: Column {
        spacing: 12
        Text {
            width: parent.width
            text: !dialog.request ? "" : dialog.existing && dialog.existing.enabled ? dialog.request.addon.name
                : (dialog.existing ? qsTr("Enable %1") : qsTr("Install %1")).arg(dialog.request.addon.name)
            color: theme.ink
            font.family: theme.display
            font.pixelSize: 24
            wrapMode: Text.WordWrap
        }
        Text {
            width: parent.width
            text: dialog.request ? (dialog.request.addon.id === "com.stremio.torrentio.addon"
                ? qsTr("Recommended for finding online movie, show and anime streams.")
                : dialog.request.addon.description) : ""
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }
        Text {
            width: parent.width
            visible: text.length > 0
            text: dialog.errorText
            color: "#e6a3a3"
            font.family: theme.ui
            font.pixelSize: 14
            wrapMode: Text.WordWrap
        }
        Row {
            anchors.right: parent.right
            spacing: 8
            Button {
                text: dialog.busy && dialog.request === dialog.installingRequest ? qsTr("Close") : qsTr("Cancel")
                implicitHeight: 44
                onClicked: dialog.close()
            }
            Button {
                id: accept
                objectName: "essentialInstallAccept"
                text: dialog.busy ? qsTr("Installing…") : dialog.actionText
                implicitHeight: 44
                highlighted: true
                enabled: !dialog.busy && !!dialog.request
                onClicked: dialog.confirm()
            }
        }
    }
}
