pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtWebEngine
import "FeriaSiteSearch.js" as SiteSearch
import "FeriaMediaControls.js" as Media

// Browser-owned menu. A context snapshot never stores Qt's ephemeral request
// object; all contextual actions go back through the originating WebEngineView.
FeriaMenu {
    id: pageMenu
    objectName: "feriaPageMenu"
    required property var browser
    parent: browser
    // Even a tall linked-image menu belongs to the supplying view. The
    // stock list scrolls while the header and adjacent panes stay clear.
    height: Math.min(implicitHeight, Math.max(80, (browser?.height || 0) - 2 * margins))
    width: Math.min(250, Math.max(100, (browser?.width || 0) - 2 * margins))
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    // Qt's menu skips disabled rows on arrow navigation but can still
    // highlight and trigger an invisible, enabled MenuItem.
    component PageAction: FeriaMenuAction {
        colors: pageMenu.menuColors
        property bool permitted: true
        enabled: visible && permitted
    }

    property bool contextActive: false
    property int contextSerial: 0
    property int documentGeneration: -1
    property bool hasLink: false
    property string linkAddress: ""
    property int mediaFlags: 0
    property bool hasMedia: false
    property int videoKey: 0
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
    property var searchProposal: null
    readonly property bool canSearch: hasSelection && selectedText.length > 0 && selectedText.length <= 1500
    readonly property var engines: canSearch ? Array.from(browser?.siteStore?.browserSearchEngines || []) : []
    readonly property var primaryEngine: engines.find(row => row.key === browser?.siteStore?.browserPreferences?.searchEngine)
        || engines[0] || null
    property Item engineItem: null

    onClosed: {
        // MenuItem.onTriggered runs during close; invalidate afterwards, not
        // before the selected contextual action is dispatched.
        const serial = contextSerial
        Qt.callLater(function() {
            if (pageMenu.contextSerial === serial && !pageMenu.visible) {
                pageMenu.contextActive = false
                pageMenu.videoKey = 0
                pageMenu.corrections = []
                pageMenu.selectedText = ""
                pageMenu.searchProposal = null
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
        ++contextSerial
        contextActive = false
        videoKey = 0
        searchProposal = null
        if (visible) close()
    }
    function canAddSearch() {
        return live() && isEditable && browser.siteSearchAvailable && browser.providerId === "browser"
            && !browser.temporarySettings && !browser.fullScreenActive && !browser.secondaryPane
            && !!browser.siteOrigin && browser.documentReady && !browser.loading
            && browser.settings.javascriptEnabled && !browser.replacementLoadPending
    }
    function offerSiteSearch() {
        if (!canAddSearch()) return
        const serial = contextSerial
        const zoom = browser.zoomFactor
        const script = SiteSearch.probe(hitX / zoom, hitY / zoom)
        browser.evaluateJavaScript(script, function(result) {
            if (!result || serial !== pageMenu.contextSerial || !pageMenu.visible
                    || !pageMenu.canAddSearch() || pageMenu.browser.siteOrigin !== result.source) return
            pageMenu.searchProposal = result
        }, WebEngineScript.ApplicationWorld)
    }
    function checkVideo(selectedKey) {
        const page = browser
        if (!live() || !page.canOpenTabWindow || !page.documentReady || page.loading
                || !page.settings.javascriptEnabled || !page.siteOrigin || page.replacementLoadPending) return
        const serial = contextSerial
        const epoch = page.javascriptEpoch
        const zoom = page.zoomFactor
        page.evaluateJavaScript(Media.videoAt(hitX / zoom, hitY / zoom), function(result) {
            if (!pageMenu || !page || serial !== pageMenu.contextSerial || epoch !== page.javascriptEpoch
                    || page.zoomFactor !== zoom || !page.canOpenTabWindow || page.replacementLoadPending) return
            if (selectedKey) {
                // Activation can finish after the menu closes. Confirm the
                // player at the original hit before detaching the live tab.
                if (result?.key === selectedKey) page.floatVideoRequested(selectedKey)
                else page.message("The video changed. Right-click the video again.")
            } else if (pageMenu.visible && pageMenu.live() && result?.key) {
                pageMenu.videoKey = result.key
            }
        }, WebEngineScript.ApplicationWorld)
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
        videoKey = 0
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
        popup(hitX, hitY)
        offerSiteSearch()
        if (request.mediaType === ContextMenuRequest.MediaTypeVideo) checkVideo(0)
    }
    // Page-dependent actions may take a layout pass to become visible. Qt
    // clamps to the window by default, which could cover an adjacent pane.
    function placeInView() {
        if (!visible || !browser) return
        x = Math.max(margins, Math.min(hitX, browser.width - width - margins))
        y = Math.max(margins, Math.min(hitY, browser.height - height - margins))
    }
    onOpened: {
        if (contentItem && contentItem.forceLayout) contentItem.forceLayout()
        placeInView()
    }
    onHeightChanged: placeInView()
    onWidthChanged: placeInView()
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
    function searchSelection(engine, beside) {
        if (!live() || !canSearch || (beside && !browser.canSplitLink)) return
        const query = selectedText
        cancel()
        browser.searchSelectionRequested(query, engine, beside)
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
        return [openLink, backgroundLink, windowLink, previewLink, splitLink, privateLink, saveLink, copyLink,
            openImage, saveImage, imagePixels, copyImage, playMedia, floatVideo, muteMedia, loopMedia,
            controlsMedia, saveMedia, copyMedia, spelling0, spelling1, spelling2,
            undoEdit, redoEdit, cutText, copyText,
            readText, searchText, engineItem, searchBeside, share, translate, note, pasteText, plainPaste, selectAll,
            back, forward, reload, viewSource, inspect, addSearch].filter(item => !!item)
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

    component CommandItem: PageAction {
        required property int command
        onTriggered: pageMenu.invoke(command)
    }
    PageAction {
        id: openLink
        objectName: "feriaPageMenuOpenLink"
        text: "Open link in new tab"
        visible: pageMenu.hasLink
        onTriggered: pageMenu.invoke(WebEngineView.OpenLinkInNewTab)
    }
    function openLinkTab(makePrivate) {
        if (!live() || !downloadableLink) return
        const url = linkAddress
        cancel()
        browser.linkTabRequested(url, makePrivate)
    }
    PageAction {
        id: backgroundLink
        objectName: "feriaPageMenuBackgroundLink"
        text: "Open link in background"
        visible: pageMenu.downloadableLink
        onTriggered: pageMenu.openLinkTab(false)
    }
    PageAction {
        id: windowLink
        objectName: "feriaPageMenuWindowLink"
        text: "Open link in new window"
        visible: pageMenu.downloadableLink && !!pageMenu.browser?.sharedProfile
        onTriggered: pageMenu.invoke(WebEngineView.OpenLinkInNewWindow)
    }
    PageAction {
        id: previewLink
        objectName: "feriaPageMenuPreviewLink"
        text: "Preview link"
        visible: pageMenu.downloadableLink && !!pageMenu.browser?.canOpenTabWindow
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            const link = pageMenu.linkAddress
            pageMenu.cancel()
            pageMenu.browser.previewLinkRequested(link)
        }
    }
    PageAction {
        id: splitLink
        objectName: "feriaPageMenuSplitLink"
        text: "Open link in split view"
        visible: pageMenu.downloadableLink && !!pageMenu.browser && pageMenu.browser.canSplitLink
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            const link = pageMenu.linkAddress
            pageMenu.cancel()
            pageMenu.browser.splitLinkRequested(link)
        }
    }
    PageAction {
        id: privateLink
        objectName: "feriaPageMenuPrivateLink"
        text: "Open link in private tab"
        visible: pageMenu.downloadableLink && !!pageMenu.browser && !pageMenu.browser.temporarySettings
        onTriggered: pageMenu.openLinkTab(true)
    }
    CommandItem {
        id: saveLink
        objectName: "feriaPageMenuSaveLink"
        text: "Download link"
        visible: pageMenu.downloadableLink
        command: WebEngineView.DownloadLinkToDisk
    }
    PageAction {
        id: copyLink
        objectName: "feriaPageMenuCopyLinkAddress"
        text: "Copy link address"
        visible: pageMenu.hasLink
        onTriggered: pageMenu.invoke(WebEngineView.CopyLinkToClipboard)
    }
    MenuSeparator {
        objectName: "feriaPageMenuLinkImageDivider"
        visible: pageMenu.hasLink && pageMenu.hasImage
        height: visible ? implicitHeight : 0
    }
    PageAction {
        id: openImage
        objectName: "feriaPageMenuOpenImage"
        text: "Open image in new tab"
        visible: pageMenu.hasImage
        onTriggered: pageMenu.openImageTab()
    }
    PageAction {
        id: saveImage
        objectName: "feriaPageMenuSaveImage"
        text: "Save image"
        visible: pageMenu.hasImage
        onTriggered: pageMenu.invoke(WebEngineView.DownloadImageToDisk)
    }
    CommandItem {
        id: imagePixels
        objectName: "feriaPageMenuCopyImage"
        text: "Copy image"
        visible: pageMenu.hasImage
        command: WebEngineView.CopyImageToClipboard
    }
    PageAction {
        id: copyImage
        objectName: "feriaPageMenuCopyImageAddress"
        text: "Copy image address"
        visible: pageMenu.hasImage
        onTriggered: pageMenu.invoke(WebEngineView.CopyImageUrlToClipboard)
    }
    CommandItem {
        id: playMedia
        objectName: "feriaPageMenuPlayMedia"
        text: pageMenu.media(ContextMenuRequest.MediaPaused) ? "Play" : "Pause"
        visible: pageMenu.hasMedia
        command: WebEngineView.ToggleMediaPlayPause
    }
    PageAction {
        id: floatVideo
        objectName: "feriaPageMenuFloatVideo"
        text: "Float this video"
        visible: pageMenu.hasMedia && pageMenu.videoKey > 0
        onTriggered: pageMenu.checkVideo(pageMenu.videoKey)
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
    component Correction: PageAction {
        required property int position
        objectName: "feriaSpellSuggestion_" + position
        visible: position < pageMenu.corrections.length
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
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanUndo) !== 0
        command: WebEngineView.Undo
    }
    CommandItem {
        id: redoEdit
        objectName: "feriaPageMenuRedo"
        text: "Redo"
        visible: pageMenu.isEditable
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanRedo) !== 0
        command: WebEngineView.Redo
    }
    PageAction {
        id: cutText
        objectName: "feriaPageMenuCut"
        text: "Cut"
        visible: pageMenu.isEditable
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanCut) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Cut)
    }
    PageAction {
        id: copyText
        objectName: "feriaPageMenuCopy"
        text: "Copy"
        visible: pageMenu.isEditable || pageMenu.hasSelection
        permitted: !pageMenu.isEditable
            || (pageMenu.editFlags & ContextMenuRequest.CanCopy) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Copy)
    }
    PageAction {
        id: readText
        objectName: "feriaPageMenuRead"
        text: "Read selection"
        visible: pageMenu.hasSelection && pageMenu.selectedText.length > 0 && !!pageMenu.browser && pageMenu.browser.readerAvailable
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.readRequested()
        }
    }
    PageAction {
        id: searchText
        objectName: "feriaPageMenuSearch"
        text: pageMenu.primaryEngine ? "Search " + pageMenu.primaryEngine.label : "Search the web for selection"
        visible: pageMenu.canSearch
        onTriggered: pageMenu.searchSelection(pageMenu.primaryEngine?.key || "", false)
    }
    // Qt owns opening, cascading and keyboard traversal of this submenu.
    delegate: FeriaMenuAction {
        objectName: "feriaPageMenuSearchWith"
        colors: pageMenu.menuColors
        visible: pageMenu.canSearch && pageMenu.engines.length > 1
        enabled: visible
        Component.onCompleted: pageMenu.engineItem = this
    }
    FeriaMenu {
        id: engineMenu
        title: "Search with"
        height: Math.min(implicitHeight, Math.max(80, (pageMenu.browser?.height || 0) - 2 * margins), 430)
        Instantiator {
            model: pageMenu.engines
            delegate: FeriaMenuAction {
                required property var modelData
                objectName: "feriaSearchWith_" + modelData.key
                colors: engineMenu.menuColors
                text: modelData.label
                onTriggered: pageMenu.searchSelection(modelData.key, false)
            }
            onObjectAdded: (index, item) => engineMenu.insertItem(index, item)
            onObjectRemoved: (index, item) => engineMenu.removeItem(item)
        }
    }
    PageAction {
        id: searchBeside
        objectName: "feriaPageMenuSearchBeside"
        text: "Search in split view"
        visible: pageMenu.canSearch && !!pageMenu.browser?.canSplitLink
        onTriggered: pageMenu.searchSelection(pageMenu.primaryEngine?.key || "", true)
    }
    PageAction {
        id: share
        objectName: "feriaPageMenuShare"
        visible: !!pageMenu.browser?.shareAvailable && !pageMenu.isEditable
            && (pageMenu.hasSelection || pageMenu.downloadableLink
                || (!pageMenu.hasLink && !pageMenu.hasImage && !pageMenu.hasMedia))
        text: pageMenu.hasSelection ? "Link to highlighted text…"
            : pageMenu.hasLink ? "Share link…" : "Share page…"
        onTriggered: {
            if (!pageMenu.live() || !visible || pageMenu.isEditable) return
            const quote = pageMenu.hasSelection ? pageMenu.selectedText : ""
            const url = !quote && pageMenu.downloadableLink ? pageMenu.linkAddress : ""
            pageMenu.cancel()
            pageMenu.browser.shareRequested(url, quote)
        }
    }
    PageAction {
        id: translate
        objectName: "feriaPageMenuTranslate"
        visible: pageMenu.hasSelection && !pageMenu.isEditable && pageMenu.selectedText.length <= 800
            && !!pageMenu.browser?.shareAvailable && pageMenu.browser.providerId === "browser"
        text: "Translate selection…"
        onTriggered: {
            if (!pageMenu.live() || !visible || !pageMenu.selectedText.length) return
            const quote = pageMenu.selectedText
            pageMenu.cancel()
            pageMenu.browser.translateRequested(quote)
        }
    }
    PageAction {
        id: note
        objectName: "feriaPageMenuNote"
        visible: pageMenu.hasSelection && !pageMenu.isEditable && pageMenu.selectedText.length <= 4000
            && pageMenu.browser?.providerId === "browser" && !pageMenu.browser.temporarySettings
            && !!pageMenu.browser.siteOrigin && !pageMenu.browser.fullScreenActive && !pageMenu.browser.secondaryPane
        text: "Save to bookmark note…"
        onTriggered: {
            if (!pageMenu.live() || !visible || !pageMenu.selectedText.length) return
            const quote = pageMenu.selectedText
            pageMenu.cancel()
            pageMenu.browser.bookmarkNoteRequested(quote)
        }
    }
    PageAction {
        id: pasteText
        objectName: "feriaPageMenuPaste"
        text: "Paste"
        visible: pageMenu.isEditable
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanPaste) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.Paste)
    }
    CommandItem {
        id: plainPaste
        objectName: "feriaPageMenuPastePlain"
        text: "Paste as plain text"
        visible: pageMenu.isEditable
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanPaste) !== 0
        command: WebEngineView.PasteAndMatchStyle
    }
    PageAction {
        id: selectAll
        objectName: "feriaPageMenuSelectAll"
        text: "Select all"
        visible: pageMenu.isEditable
        permitted: (pageMenu.editFlags & ContextMenuRequest.CanSelectAll) !== 0
        onTriggered: pageMenu.invoke(WebEngineView.SelectAll)
    }
    MenuSeparator {
        objectName: "feriaPageMenuBeforeNavigationDivider"
        visible: pageMenu.hasLink || pageMenu.hasImage || pageMenu.hasMedia
            || pageMenu.isEditable || pageMenu.hasSelection
        height: visible ? implicitHeight : 0
    }
    PageAction {
        id: back
        objectName: "feriaPageMenuBack"
        text: "Back"
        permitted: pageMenu.browser ? pageMenu.browser.navCanGoBack : false
        onTriggered: pageMenu.navigate("back")
    }
    PageAction {
        id: forward
        objectName: "feriaPageMenuForward"
        text: "Forward"
        permitted: pageMenu.browser ? pageMenu.browser.navCanGoForward : false
        onTriggered: pageMenu.navigate("forward")
    }
    PageAction {
        id: reload
        objectName: "feriaPageMenuReload"
        text: "Reload"
        permitted: pageMenu.browser && !pageMenu.browser.closingSession
        onTriggered: pageMenu.navigate("reload")
    }
    PageAction {
        id: viewSource
        objectName: "feriaPageMenuSource"
        text: "View page source"
        visible: !!pageMenu.browser && pageMenu.browser.inspectorAvailable && pageMenu.browser.documentReady
            && !pageMenu.browser.loading
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.viewSourceRequested()
        }
    }
    PageAction {
        id: inspect
        objectName: "feriaPageMenuInspect"
        text: "Inspect"
        visible: !!pageMenu.browser && pageMenu.browser.inspectorAvailable
        onTriggered: {
            if (!pageMenu.live() || !visible) return
            pageMenu.cancel()
            pageMenu.browser.inspectRequested()
        }
    }
    PageAction {
        id: addSearch
        objectName: "feriaPageMenuAddSearch"
        text: "Add site search…"
        visible: !!pageMenu.searchProposal && pageMenu.canAddSearch()
        onTriggered: {
            const proposal = pageMenu.searchProposal
            if (!proposal || !pageMenu.canAddSearch() || proposal.source !== pageMenu.browser.siteOrigin) return
            pageMenu.cancel()
            pageMenu.browser.siteSearchRequested(proposal)
        }
    }
}
