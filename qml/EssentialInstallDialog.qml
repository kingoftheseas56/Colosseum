import QtQuick
import QtQuick.Controls.Basic
import "ExtensionsStoreApi.js" as StoreApi

Popup {
    id: dialog
    objectName: "essentialInstallDialog"
    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    width: Math.min(card.implicitWidth, parent ? Math.max(0, parent.width - 32) : card.implicitWidth)
    padding: 0
    background: null
    Overlay.modal: Rectangle { color: "#32090d16" }

    property Item backdrop: null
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

    function purposeFor(id) {
        switch (id) {
        case "com.stremio.torrentio.addon": return qsTr("Recommended for movie, show and anime streams.")
        case "org.stremio.opensubtitlesv3": return qsTr("Find online subtitles for this video.")
        case "colosseum.well.tankoyomi": return qsTr("Find manga chapters to read online.")
        case "colosseum.well.getcomics.issues": return qsTr("Download this comic issue or edition.")
        case "colosseum.well.indexers": return qsTr("Find torrents for this title.")
        case "colosseum.well.libgen": return qsTr("Find downloadable editions of this book.")
        case "colosseum.well.audiobookbay": return qsTr("Find audiobook downloads for this title.")
        case "colosseum.vinyl.ytdlp": return qsTr("Play YouTube audio and video in Vinyl.")
        default: return ""
        }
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

    onOpened: card.primaryButton.forceActiveFocus(Qt.PopupFocusReason)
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

    contentItem: EssentialInstallCard {
        id: card
        backdrop: dialog.backdrop
        addonId: dialog.request ? dialog.request.addon.id : ""
        addonName: dialog.request ? dialog.request.addon.name : ""
        description: dialog.purposeFor(addonId)
        errorText: dialog.errorText
        primaryText: dialog.busy ? qsTr("Installing…") : dialog.actionText
        primaryEnabled: !dialog.busy && !!dialog.request
        secondaryText: dialog.busy && dialog.request === dialog.installingRequest ? qsTr("Close") : qsTr("Cancel")
        onAccepted: dialog.confirm()
        onDismissed: dialog.close()
    }
}
