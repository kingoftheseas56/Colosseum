pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtWebEngine
import ".." as Colosseum

// Browser-owned menu. A context snapshot never stores Qt's ephemeral request
// object; all contextual actions go back through the originating WebEngineView.
Menu {
    id: pageMenu
    objectName: "feriaPageMenu"
    required property var browser
    parent: browser
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    palette.window: theme.biblioWashTop
    palette.windowText: theme.ink
    palette.text: theme.ink
    palette.highlight: theme.glassHi
    palette.highlightedText: theme.ink
    // Group dividers use the app's hairline, not the style's bright default.
    palette.mid: theme.edge
    font.family: theme.ui
    Colosseum.Theme { id: theme }

    // Basic MenuItem's IconLabel reads palette.windowText, which did not
    // inherit the Menu's disabled palette group. Bind the real label instead,
    // retaining the style's original contentItem layout and plain text.
    Component.onCompleted: {
        for (const item of entries()) {
            if (!item.contentItem) continue
            const row = item
            item.contentItem.color = Qt.binding(function() {
                return row.enabled ? theme.ink : theme.inkDimmer
            })
        }
    }

    property bool contextActive: false
    property int contextSerial: 0
    property int documentGeneration: -1
    property bool hasLink: false
    property string linkAddress: ""
    property int mediaFlags: 0
    property bool hasMedia: false
    readonly property bool downloadableLink: hasLink && /^https?:\/\//i.test(linkAddress)
    function media(flag) { return (mediaFlags & flag) !== 0 }
    property bool hasImage: false
    property bool isEditable: false
    property bool hasSelection: false
    property int editFlags: 0
    property string selectedText: ""
    property var corrections: []
    property string imageAddress: ""
    property real hitX: 0
    property real hitY: 0

    onClosed: {
        // MenuItem.onTriggered runs during close; invalidate afterwards, not
        // before the selected contextual action is dispatched.
        const serial = contextSerial
        Qt.callLater(function() {
            if (pageMenu.contextSerial === serial && !pageMenu.visible) {
                pageMenu.contextActive = false
                pageMenu.corrections = []
                pageMenu.selectedText = ""
                pageMenu.linkAddress = ""
                pageMenu.imageAddress = ""
            }
        })
    }
    function live() {
        return contextActive && browser && browser.visible && !browser.suppressed
            && !browser.closingSession && !browser.clearingSession
            && !browser.adoptingWindowRequest && !browser.rendererLost
            && browser.navigationGeneration === documentGeneration
    }
    function cancel() {
        contextActive = false
        if (visible) close()
    }
    function openForRequest(request) {
        cancel()
        if (!browser || !browser.visible || browser.suppressed
            || browser.closingSession || browser.clearingSession
            || browser.adoptingWindowRequest || browser.rendererLost) return
        // QWebEngineContextMenuRequest is valid for this synchronous signal
        // only. Do not hold it in a QML property or an asynchronous closure.
        linkAddress = String(request.linkUrl)
        hasLink = linkAddress.length > 0
        mediaFlags = Number(request.mediaFlags)
        hasMedia = request.mediaType === ContextMenuRequest.MediaTypeVideo
            || request.mediaType === ContextMenuRequest.MediaTypeAudio
        imageAddress = String(request.mediaUrl)
        hasImage = request.mediaType === ContextMenuRequest.MediaTypeImage
            && imageAddress.length > 0
        isEditable = Boolean(request.isContentEditable)
        corrections = isEditable && browser.profile.spellCheckEnabled && request.misspelledWord
            ? Array.from(request.spellCheckerSuggestions || []).slice(0, 3) : []
        selectedText = isEditable ? "" : String(request.selectedText).trim()
        hasSelection = !isEditable && selectedText.length > 0
        editFlags = Number(request.editFlags)
        // ContextMenuRequest exposes a 'position' point, not x/y members.
        hitX = Math.max(0, Math.round(Number(request.position.x)))
        hitY = Math.max(0, Math.round(Number(request.position.y)))
        documentGeneration = browser.navigationGeneration
        contextActive = true
        ++contextSerial
        // popup() without coordinates uses the mouse cursor, which is wrong
        // for keyboard and programmatically requested context positions.
        const menuWidth = Math.max(pageMenu.width, pageMenu.implicitWidth)
        const menuHeight = Math.max(pageMenu.height, pageMenu.implicitHeight)
        const popupX = Math.max(0, Math.min(hitX, browser.width - menuWidth))
        const popupY = Math.max(0, Math.min(hitY, browser.height - menuHeight))
        popup(popupX, popupY)
    }
    function invoke(action) {
        if (!live()) return
        // Dispatch while QtWebEngine's native hit-test context remains current.
        // Edit commands do not run page scripts or guess an editable DOM target.
        contextActive = false
        if (action === WebEngineView.DownloadLinkToDisk || action === WebEngineView.DownloadImageToDisk
                || action === WebEngineView.DownloadMediaToDisk) browser.downloadAvailable = true
        browser.triggerWebAction(action)
        close()
    }
    function navigate(direction) {
        if (!live()) return
        contextActive = false
        close()
        if (direction === "back") browser.pageBack()
        else if (direction === "forward") browser.pageForward()
        else browser.navigation.reload()
    }
    function openImageTab() {
        if (!live() || !hasImage) return
        const url = imageAddress
        contextActive = false
        close()
        browser.imageTabRequested(url)
    }
    function entries() {
        // Also provides deterministic inspection of actual MenuItem objects
        // without relying on a private Qt overlay delegate implementation.
        return [openLink, backgroundLink, windowLink, splitLink, privateLink, saveLink, copyLink,
            openImage, saveImage, imagePixels, copyImage, playMedia, muteMedia, loopMedia,
            controlsMedia, saveMedia, copyMedia, spelling0, spelling1, spelling2,
            undoEdit, redoEdit, cutText, copyText,
            readText, searchText, share, pasteText, plainPaste, selectAll, back, forward, reload, viewSource, inspect]
    }
    function visibleEntries() {
        return entries().filter(function(item) { return item.visible })
            .map(function(item) { return String(item.objectName) })
    }
    function entry(objectName) {
        const rows = entries()
        for (let i = 0; i < rows.length; ++i)
            if (rows[i].objectName === objectName) return rows[i]
        return null
    }

    component CommandItem: MenuItem {
        required property int command
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(command)
    }
    MenuItem {
        id: openLink
        objectName: "feriaPageMenuOpenLink"
        text: "Open link in new tab"
        visible: pageMenu.hasLink
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(WebEngineView.OpenLinkInNewTab)
    }
    function openLinkTab(makePrivate) {
        if (!live() || !downloadableLink) return
        const url = linkAddress
        cancel()
        browser.linkTabRequested(url, makePrivate)
    }
    MenuItem {
        id: backgroundLink
        objectName: "feriaPageMenuBackgroundLink"
        text: "Open link in background"
        visible: pageMenu.downloadableLink
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.openLinkTab(false)
    }
    MenuItem {
        id: windowLink
        objectName: "feriaPageMenuWindowLink"
        text: "Open link in new window"
        visible: pageMenu.downloadableLink && !!pageMenu.browser?.sharedProfile
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(WebEngineView.OpenLinkInNewWindow)
    }
    MenuItem {
        id: splitLink
        objectName: "feriaPageMenuSplitLink"
        text: "Open link in split view"
        visible: pageMenu.downloadableLink && !!pageMenu.browser && pageMenu.browser.canSplitLink
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            const link = pageMenu.linkAddress
            pageMenu.cancel()
            pageMenu.browser.splitLinkRequested(link)
        }
    }
    MenuItem {
        id: privateLink
        objectName: "feriaPageMenuPrivateLink"
        text: "Open link in private tab"
        visible: pageMenu.downloadableLink && !!pageMenu.browser && !pageMenu.browser.temporarySettings
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.openLinkTab(true)
    }
    CommandItem {
        id: saveLink
        objectName: "feriaPageMenuSaveLink"
        text: "Download link"
        visible: pageMenu.downloadableLink
        command: WebEngineView.DownloadLinkToDisk
    }
    MenuItem {
        id: copyLink
        objectName: "feriaPageMenuCopyLinkAddress"
        text: "Copy link address"
        visible: pageMenu.hasLink
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(WebEngineView.CopyLinkToClipboard)
    }
    MenuSeparator {
        objectName: "feriaPageMenuLinkImageDivider"
        visible: pageMenu.hasLink && pageMenu.hasImage
        height: visible ? implicitHeight : 0
    }
    MenuItem {
        id: openImage
        objectName: "feriaPageMenuOpenImage"
        text: "Open image in new tab"
        visible: pageMenu.hasImage
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.openImageTab()
    }
    MenuItem {
        id: saveImage
        objectName: "feriaPageMenuSaveImage"
        text: "Save image"
        visible: pageMenu.hasImage
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(WebEngineView.DownloadImageToDisk)
    }
    CommandItem {
        id: imagePixels
        objectName: "feriaPageMenuCopyImage"
        text: "Copy image"
        visible: pageMenu.hasImage
        command: WebEngineView.CopyImageToClipboard
    }
    MenuItem {
        id: copyImage
        objectName: "feriaPageMenuCopyImageAddress"
        text: "Copy image address"
        visible: pageMenu.hasImage
        height: visible ? implicitHeight : 0
        onTriggered: pageMenu.invoke(WebEngineView.CopyImageUrlToClipboard)
    }
    CommandItem {
        id: playMedia
        objectName: "feriaPageMenuPlayMedia"
        text: pageMenu.media(ContextMenuRequest.MediaPaused) ? "Play" : "Pause"
        visible: pageMenu.hasMedia
        command: WebEngineView.ToggleMediaPlayPause
    }
    CommandItem {
        id: muteMedia
        objectName: "feriaPageMenuMuteMedia"
        text: pageMenu.media(ContextMenuRequest.MediaMuted) ? "Unmute" : "Mute"
        visible: pageMenu.hasMedia && pageMenu.media(ContextMenuRequest.MediaHasAudio)
        command: WebEngineView.ToggleMediaMute
    }
    CommandItem {
        id: loopMedia
        objectName: "feriaPageMenuLoopMedia"
        text: pageMenu.media(ContextMenuRequest.MediaLoop) ? "Stop looping" : "Loop"
        visible: pageMenu.hasMedia
        command: WebEngineView.ToggleMediaLoop
    }
    CommandItem {
        id: controlsMedia
        objectName: "feriaPageMenuControlsMedia"
        text: pageMenu.media(ContextMenuRequest.MediaControls) ? "Hide controls" : "Show controls"
        visible: pageMenu.hasMedia && pageMenu.media(ContextMenuRequest.MediaCanToggleControls)
        command: WebEngineView.ToggleMediaControls
    }
    CommandItem {
        id: saveMedia
        objectName: "feriaPageMenuSaveMedia"
        text: "Save media"
        visible: pageMenu.hasMedia && pageMenu.media(ContextMenuRequest.MediaCanSave)
        command: WebEngineView.DownloadMediaToDisk
    }
    CommandItem {
        id: copyMedia
        objectName: "feriaPageMenuCopyMedia"
        text: "Copy media address"
        visible: pageMenu.hasMedia && /^https?:\/\//i.test(pageMenu.imageAddress)
        command: WebEngineView.CopyMediaUrlToClipboard
    }
    MenuSeparator {
        objectName: "feriaPageMenuBeforeEditDivider"
        visible: (pageMenu.isEditable || pageMenu.hasSelection)
            && (pageMenu.hasLink || pageMenu.hasImage)
        height: visible ? implicitHeight : 0
    }
    component Correction: MenuItem {
        required property int position
        objectName: "feriaSpellSuggestion_" + position
        visible: position < pageMenu.corrections.length
        height: visible ? implicitHeight : 0
        text: pageMenu.corrections[position] || ""
        onTriggered: {
            if (!pageMenu.live() || !pageMenu.isEditable || !text) return
            const suggestion = text
            pageMenu.cancel()
            pageMenu.browser.replaceMisspelledWord(suggestion)
        }
    }
    Correction { id: spelling0; position: 0 }
    Correction { id: spelling1; position: 1 }
    Correction { id: spelling2; position: 2 }
    MenuSeparator {
        visible: pageMenu.corrections.length > 0
        height: visible ? implicitHeight : 0
    }
    CommandItem {
        id: undoEdit
        objectName: "feriaPageMenuUndo"
        text: "Undo"
        visible: pageMenu.isEditable
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanUndo) !== 0
        command: WebEngineView.Undo
    }
    CommandItem {
        id: redoEdit
        objectName: "feriaPageMenuRedo"
        text: "Redo"
        visible: pageMenu.isEditable
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanRedo) !== 0
        command: WebEngineView.Redo
    }
    MenuItem {
        id: cutText
        objectName: "feriaPageMenuCut"
        text: "Cut"
        visible: pageMenu.isEditable
        height: visible ? implicitHeight : 0
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanCut) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Cut)
    }
    MenuItem {
        id: copyText
        objectName: "feriaPageMenuCopy"
        text: "Copy"
        visible: pageMenu.isEditable || pageMenu.hasSelection
        height: visible ? implicitHeight : 0
        enabled: !pageMenu.isEditable
            || (pageMenu.editFlags & ContextMenuRequest.CanCopy) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Copy)
    }
    MenuItem {
        id: readText
        objectName: "feriaPageMenuRead"
        text: "Read selection"
        visible: pageMenu.hasSelection && pageMenu.selectedText.length > 0 && !!pageMenu.browser && pageMenu.browser.readerAvailable
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.readRequested()
        }
    }
    MenuItem {
        id: searchText
        objectName: "feriaPageMenuSearch"
        text: "Search the web for selection"
        visible: pageMenu.hasSelection && pageMenu.selectedText.length <= 1500
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live()) return
            const query = pageMenu.selectedText
            pageMenu.cancel()
            pageMenu.browser.searchSelectionRequested(query)
        }
    }
    MenuItem {
        id: share
        objectName: "feriaPageMenuShare"
        visible: !!pageMenu.browser?.shareAvailable && !pageMenu.isEditable
            && (pageMenu.hasSelection || pageMenu.downloadableLink
                || (!pageMenu.hasLink && !pageMenu.hasImage && !pageMenu.hasMedia))
        text: pageMenu.hasSelection ? "Link to highlighted text…"
            : pageMenu.hasLink ? "Share link…" : "Share page…"
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live() || !visible || pageMenu.isEditable) return
            const quote = pageMenu.hasSelection ? pageMenu.selectedText : ""
            const url = !quote && pageMenu.downloadableLink ? pageMenu.linkAddress : ""
            pageMenu.cancel()
            pageMenu.browser.shareRequested(url, quote)
        }
    }
    MenuItem {
        id: pasteText
        objectName: "feriaPageMenuPaste"
        text: "Paste"
        visible: pageMenu.isEditable
        height: visible ? implicitHeight : 0
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanPaste) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Paste)
    }
    CommandItem {
        id: plainPaste
        objectName: "feriaPageMenuPastePlain"
        text: "Paste as plain text"
        visible: pageMenu.isEditable
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanPaste) !== 0
        command: WebEngineView.PasteAndMatchStyle
    }
    MenuItem {
        id: selectAll
        objectName: "feriaPageMenuSelectAll"
        text: "Select all"
        visible: pageMenu.isEditable
        height: visible ? implicitHeight : 0
        enabled: (pageMenu.editFlags & ContextMenuRequest.CanSelectAll) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.SelectAll)
    }
    MenuSeparator {
        objectName: "feriaPageMenuBeforeNavigationDivider"
        visible: pageMenu.hasLink || pageMenu.hasImage || pageMenu.hasMedia
            || pageMenu.isEditable || pageMenu.hasSelection
        height: visible ? implicitHeight : 0
    }
    MenuItem {
        id: back
        objectName: "feriaPageMenuBack"
        text: "Back"
        enabled: pageMenu.browser ? pageMenu.browser.navCanGoBack : false
        onTriggered: pageMenu.navigate("back")
    }
    MenuItem {
        id: forward
        objectName: "feriaPageMenuForward"
        text: "Forward"
        enabled: pageMenu.browser ? pageMenu.browser.navCanGoForward : false
        onTriggered: pageMenu.navigate("forward")
    }
    MenuItem {
        id: reload
        objectName: "feriaPageMenuReload"
        text: "Reload"
        enabled: pageMenu.browser && !pageMenu.browser.closingSession
        onTriggered: pageMenu.navigate("reload")
    }
    MenuItem {
        id: viewSource
        objectName: "feriaPageMenuSource"
        text: "View page source"
        visible: !!pageMenu.browser && pageMenu.browser.inspectorAvailable && pageMenu.browser.documentReady
            && !pageMenu.browser.loading
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.viewSourceRequested()
        }
    }
    MenuItem {
        id: inspect
        objectName: "feriaPageMenuInspect"
        text: "Inspect"
        visible: !!pageMenu.browser && pageMenu.browser.inspectorAvailable
        height: visible ? implicitHeight : 0
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.inspectRequested()
        }
    }
}
