import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "../account" as AccountUi
import "PorticoData.js" as Data
import ".." as Colosseum

Item {
    id: root
    objectName: "feriaBrowserHost"
    required property var controller
    readonly property bool retained: controller.browserDeck && controller.managedBrowserRoute
    readonly property var browserItem: retained ? controller.browserDeck.activeBrowser : browserLoader.item
    readonly property bool embeddedTools: !!(retained && browserItem && !controller.browserDeck.activeEntry?.hostWindow)
    readonly property var pageTools: engine === "qtwebengine" && browserItem
        && browserItem.Window.window === root.Window.window ? browserItem.pageTools || null : null
    FeriaBrowserMenu {
        id: browserMenu
        parent: Overlay.overlay
        deck: root.controller.browserDeck
        accountStore: root.controller.accountStore
        providerId: root.controller.hostApp
        currentTitle: root.pageTitle
        currentUrl: root.currentUrl
        onNavigateRequested: (url) => root.navigate(url)
        onFocusAddressRequested: {
            root.revealToolbarForAction()
            navigationBar.focusAddress()
        }
        onDownloadsRequested: if (deck) deck.showDownloads()
        readerAvailable: readingPane.available
        captureAvailable: capturePane.available
        shareAvailable: sharePane.available
        onShareRequested: root.sharePage("", "")
        onCaptureRequested: root.capturePage()
        inspectorAvailable: root.canInspect
        onTasksRequested: taskPanel.open()
        onMediaRequested: root.showMedia()
        onInspectorRequested: root.inspect(false)
        onReadRequested: root.readPage()
        onPrivacyRequested: privacyDialog.showData()
        onSavePageRequested: if (root.browserItem && root.browserItem.browserRequests) root.browserItem.browserRequests.savePage()
        onOpenFileRequested: root.openLocalFile()
        onPrintRequested: if (root.browserItem && root.browserItem.browserRequests) root.browserItem.browserRequests.printPage()
        onMessage: (text) => { if (!browserMenu.visible) root.controller.setToast(text) }
    }
    function showMedia() {
        navigationBar.hideAddress()
        root.optionsOpen = false
        mediaPanel.open()
    }
    FeriaMediaControls {
        id: mediaPanel
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        presented: root.visible && root.retained && !root.fullScreenActive && !root.controller.browserSuppressed
    }
    FeriaMediaKeys {
        page: root.retained ? root.browserItem : null
        enabled: root.visible && root.retained && !root.controller.browserSuppressed
            && !root.controller.browserDeck.embeddedConsent && (root.browserShortcuts || root.fullScreenActive)
        onUnavailable: root.controller.setToast("Use the player on this page.")
    }
    Shortcut {
        sequence: "Ctrl+Alt+M"
        enabled: root.browserShortcuts
        onActivated: root.showMedia()
    }
    Shortcut {
        sequence: "Ctrl+Alt+P"
        enabled: root.browserShortcuts && !root.newWebTab && !!root.browserItem
        onActivated: root.controller.browserDeck.detachTab(root.controller.hostSessionId, true)
    }
    FeriaTaskManager {
        id: taskPanel
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        presented: root.visible && root.retained && !root.fullScreenActive && !root.controller.browserSuppressed
    }
    Shortcut {
        sequence: "Shift+Esc"
        enabled: root.browserShortcuts && !taskPanel.visible
        onActivated: { navigationBar.hideAddress(); root.optionsOpen = false; taskPanel.open() }
    }
    FeriaReader {
        id: readingPane
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        accountStore: root.controller.accountStore
        presented: root.visible && root.retained && !root.fullScreenActive && !root.controller.browserSuppressed
    }
    Binding {
        target: root.retained ? root.browserItem : null
        property: "readerAvailable"
        value: readingPane.available
        when: root.embeddedTools
    }
    Binding {
        target: root.retained ? root.browserItem : null
        property: "siteSearchAvailable"
        value: root.webTab && root.visible && !root.controller.browserSuppressed
        when: root.embeddedTools
    }
    function readPage() {
        root.optionsOpen = false
        navigationBar.hideAddress()
        if (!readingPane.read()) root.controller.setToast("Reading mode is unavailable on this page.")
    }
    FeriaLocalDocument {
        id: localPane
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        presented: root.webTab && root.visible && !root.fullScreenActive && !root.controller.browserSuppressed
        backdrop: root.controller.backdrop
    }
    function openLocalFile(file) {
        optionsOpen = false
        navigationBar.hideAddress()
        localPane.begin(file)
    }
    Connections {
        target: root.webTab ? root.controller.browserDeck : null
        function onOfflineRequested(file) { root.openLocalFile(file) }
    }
    FeriaSharePage {
        id: sharePane
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        presented: root.webTab && root.visible && !root.fullScreenActive && !root.controller.browserSuppressed
        onMessage: text => root.controller.setToast(text)
    }
    Binding {
        target: root.retained ? root.browserItem : null
        property: "shareAvailable"
        value: sharePane.available
        when: root.embeddedTools
    }
    function sharePage(target, quote) {
        optionsOpen = false
        navigationBar.hideAddress()
        if (!sharePane.begin(target, quote))
            controller.setToast(quote ? "Select a short passage in one paragraph on a shareable page."
                                      : "Sharing is unavailable for this address.")
    }
    Shortcut {
        sequence: "Ctrl+Alt+S"
        autoRepeat: false
        enabled: root.browserShortcuts && sharePane.available
        onActivated: root.sharePage("", "")
    }
    FeriaPageCapture {
        id: capturePane
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        presented: root.webTab && root.visible && !root.fullScreenActive && !root.controller.browserSuppressed
        onMessage: text => root.controller.setToast(text)
    }
    function capturePage() {
        root.optionsOpen = false
        navigationBar.hideAddress()
        if (!capturePane.begin()) controller.setToast("This page is unavailable for capture.")
    }
    Shortcut {
        sequence: "Ctrl+Shift+S"
        enabled: root.browserShortcuts && capturePane.available
        autoRepeat: false
        onActivated: root.capturePage()
    }
    readonly property bool canInspect: !!(retained && visible && browserItem && browserItem.visible
        && browserItem.siteOrigin && !browserItem.rendererLost && !browserItem.closingSession
        && !fullScreenActive && !controller.browserSuppressed)
    Binding {
        target: root.retained ? root.browserItem : null
        property: "inspectorAvailable"
        value: root.canInspect
        when: root.embeddedTools
    }
    function inspect(element, source) {
        root.optionsOpen = false
        navigationBar.hideAddress()
        if (!canInspect || !controller.browserDeck.inspectPage(browserItem, element, !!source))
            controller.setToast(source ? "Page source is unavailable." : "Developer tools are unavailable on this page.")
    }
    Shortcut {
        sequence: "F12"
        autoRepeat: false
        enabled: root.browserShortcuts && root.canInspect
        onActivated: root.inspect(false)
    }
    Shortcut {
        sequence: "Ctrl+Shift+I"
        autoRepeat: false
        enabled: root.webTab && root.browserShortcuts && root.canInspect
        onActivated: root.inspect(false)
    }
    Shortcut {
        sequence: "F9"
        enabled: root.browserShortcuts && readingPane.available
        onActivated: root.readPage()
    }
    FeriaPrivacyDialog {
        id: privacyDialog
        parent: Overlay.overlay
        deck: root.retained ? root.controller.browserDeck : null
        accountStore: root.controller.accountStore
        onReloadRequested: root.controller.browserDeck.reload(root.controller.hostSessionId)
    }
    Shortcut {
        sequence: "Ctrl+Shift+Delete"
        enabled: root.browserShortcuts
        onActivated: privacyDialog.showData()
    }
    function showBrowserTools(section) {
        root.optionsOpen = false
        browserMenu.openSection(section || "tabs")
    }
    readonly property bool webTab: retained && controller.hostApp === "browser"
    readonly property var splitView: retained ? controller.browserDeck.splitView : null
    readonly property bool paired: !!(splitView && splitView.selected)
    function toggleSplit() {
        if (!splitView || !splitView.toggle()) {
            controller.setToast("Open two web pages in the same browsing mode to split the view.")
            browserMenu.searchTabs()
        }
    }
    Shortcut { sequence: "Alt+Shift+N"; enabled: root.browserShortcuts; onActivated: root.toggleSplit() }
    Shortcut {
        sequence: "Alt+Shift+Right"
        enabled: root.browserShortcuts && root.paired
        onActivated: root.splitView.select(root.splitView.second)
    }
    Shortcut {
        sequence: "Alt+Shift+Left"
        enabled: root.browserShortcuts && root.paired
        onActivated: root.splitView.select(root.splitView.first)
    }
    readonly property bool newWebTab: webTab && !!browserItem && !!controller.browserDeck.activeEntry
        && !controller.browserDeck.activeEntry.initialWindowRequest && String(browserItem.url) === "about:blank"
    readonly property bool browserShortcuts: root.visible && root.retained && !root.fullScreenActive
        && !root.controller.browserSuppressed
        && !browserMenu.visible && !privacyDialog.visible && !readingPane.visible && !taskPanel.visible && !mediaPanel.visible
        && !capturePane.visible && !sharePane.visible && !localPane.visible
        && !tabStrip.editing && !root.browserItem?.browserRequests?.printPromptPending
        && !root.controller.browserDeck.embeddedConsent
    function focusStart() {
        if (newWebTab && root.visible && !browserMenu.visible && !navigationBar.popupOpen && !root.optionsOpen)
            startPage.focusAddress()
    }
    onNewWebTabChanged: if (newWebTab) Qt.callLater(root.focusStart)
    FeriaQuickCommands {
        id: quickCommands
        host: root
        menu: browserMenu
        tasks: taskPanel
        privacy: privacyDialog
        library: siteSidebarSlot
    }
    Shortcut {
        sequence: "F2"
        autoRepeat: false
        enabled: root.browserShortcuts && root.webTab
        onActivated: root.showAddress("commands")
    }
    function showAddress(search) {
        if (!root.visible || root.fullScreenActive) return
        root.revealToolbarForAction()
        navigationBar.focusAddress(search)
    }
    function newTab(privateMode) {
        controller.openBrowser(privateMode)
    }
    function saveBookmark() {
        const store = controller.accountStore
        if (!store || !/^https?:\/\//i.test(currentUrl)) return
        if (!store.isBrowserBookmarked(currentUrl)
                && !store.setBrowserBookmark(currentUrl, pageTitle || currentUrl, true, store.browserGeneration)) {
            controller.setToast("Could not save bookmark")
            return
        }
        showBrowserTools("bookmarks")
        browserMenu.beginEdit(store.browserBookmark(currentUrl))
    }
    function editBookmark(row) {
        if (!row || !controller.accountStore || !controller.accountStore.isBrowserBookmarked(row.url)) return
        showBrowserTools("bookmarks")
        browserMenu.beginEdit(controller.accountStore.browserBookmark(row.url))
    }
    function openAddressInTab(address, foreground) {
        if (!retained) return
        const url = controller.browserDeck.resolveAddress(address)
        if (!url.length || !controller.browserDeck.newTab(browserMenu.privateBrowsing, url, foreground)) {
            controller.setToast("Enter a web address or search")
            return
        }
        focusApp()
    }
    function selectTabByKey(id) {
        const deck = root.controller.browserDeck
        if (!root.browserShortcuts || !deck || !deck.presentTab(id)) return
        Qt.callLater(function() {
            if (root.controller.hostSessionId !== id || !root.embeddedTools || !root.browserShortcuts
                    || root.optionsOpen || navigationBar.popupOpen || root.pageTools?.findOpen) return
            if (root.newWebTab) root.focusStart()
            else root.focusApp()
        })
    }
    function cycleBrowserTab(step) {
        var deck = root.controller.browserDeck
        if (!deck) return
        var records = tabStrip.records
        if (!records.length) return
        var current = records.findIndex(function(record) { return record.id === deck.sessions.activeId })
        selectTabByKey(records[(current + step + records.length) % records.length].id)
    }
    Shortcut {
        sequence: "Ctrl+T"
        enabled: root.visible && root.retained
        onActivated: {
            root.newTab(browserMenu.privateBrowsing)
        }
    }
    Shortcut {
        sequence: "Ctrl+N"
        enabled: root.browserShortcuts
        onActivated: root.controller.browserDeck.openDesktopTab(browserMenu.privateBrowsing)
    }
    Shortcut {
        sequence: "Ctrl+Shift+N"
        enabled: root.visible && root.retained
        onActivated: {
            root.newTab(true)
        }
    }
    Repeater {
        model: 9
        delegate: Item {
            required property int index
            Shortcut {
                sequence: "Ctrl+" + (index + 1)
                enabled: root.browserShortcuts
                onActivated: {
                    const records = tabStrip.records
                    const target = records[index === 8 ? records.length - 1 : index]
                    if (target) root.selectTabByKey(target.id)
                }
            }
        }
    }
    Shortcut { sequence: "Ctrl+Shift+PgUp"; enabled: root.browserShortcuts; onActivated: root.controller.browserDeck.sessions.moveBrowser(root.controller.hostSessionId, -1) }
    Shortcut { sequence: "Ctrl+Shift+PgDown"; enabled: root.browserShortcuts; onActivated: root.controller.browserDeck.sessions.moveBrowser(root.controller.hostSessionId, 1) }
    function showWorkspaces() {
        if (!tabStrip.workspaceAvailable) return
        navigationBar.hideAddress()
        root.optionsOpen = false
        tabStrip.showWorkspaces()
    }
    Shortcut {
        sequence: "Ctrl+Alt+W"
        enabled: root.browserShortcuts && tabStrip.workspaceAvailable
        onActivated: root.showWorkspaces()
    }
    Shortcut { sequence: "Ctrl+Shift+A"; enabled: root.browserShortcuts; onActivated: browserMenu.searchTabs() }
    Shortcut {
        sequence: "Ctrl+Shift+B"
        enabled: root.browserShortcuts
        onActivated: {
            bookmarkBar.toggleBar()
            root.revealToolbarForAction()
        }
    }
    Shortcut { sequence: "Ctrl+Shift+D"; enabled: root.browserShortcuts; onActivated: browserMenu.bookmarkTabs() }
    Shortcut { sequence: "Ctrl+,"; enabled: root.browserShortcuts && root.webTab; onActivated: root.showBrowserTools("settings") }
    Shortcut { sequence: "Ctrl+Shift+O"; enabled: root.browserShortcuts; onActivated: root.showBrowserTools("bookmarks") }
    Shortcut { sequence: "Ctrl+Alt+G"; enabled: root.browserShortcuts && browserMenu.groupsAvailable; onActivated: root.showBrowserTools("groups") }
    Shortcut { sequence: "Ctrl+M"; enabled: root.browserShortcuts; onActivated: root.controller.browserDeck.toggleTabMute(root.controller.hostSessionId) }
    Shortcut { sequence: "Alt+Home"; enabled: root.browserShortcuts; onActivated: root.appHome() }
    Shortcut { sequences: ["Ctrl+K", "Ctrl+E"]; enabled: root.browserShortcuts; onActivated: root.showAddress(true) }
    Shortcut {
        sequences: ["Ctrl+Shift+R", "Ctrl+F5", "Shift+F5"]
        enabled: root.browserShortcuts && root.browserReady
        onActivated: { root.controller.browserDeck.reload(root.controller.hostSessionId, true); root.focusApp() }
    }
    Shortcut { sequences: ["Alt+F", "Alt+E"]; enabled: root.browserShortcuts; onActivated: root.showBrowserTools("tabs") }
    Shortcut { sequence: "Ctrl+U"; enabled: root.browserShortcuts && root.canInspect; onActivated: root.inspect(false, true) }
    Shortcut {
        sequences: ["Ctrl+W", "Ctrl+F4"]
        enabled: root.visible && root.retained && !tabStrip.editing
        onActivated: {
            if (tabStrip.picking) tabStrip.closePicked()
            else root.controller.browserDeck.closePage(root.controller.hostSessionId, root.serviceSidebarShown)
        }
    }
    Shortcut {
        sequence: "Escape"
        enabled: (tabStrip.picking || !!tabStrip.dragging) && root.browserShortcuts
        onActivated: { tabStrip.cancelDrag(); tabStrip.clearSelection() }
    }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: root.visible && root.retained; onActivated: root.cycleBrowserTab(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: root.visible && root.retained; onActivated: root.cycleBrowserTab(-1) }
    Shortcut { sequence: "Ctrl+Shift+T"; enabled: root.visible && root.retained; onActivated: root.controller.browserDeck.restoreClosedTab() }
    Shortcut { sequence: "Ctrl+H"; enabled: root.visible && root.retained; onActivated: root.showBrowserTools("history") }
    Shortcut { sequence: "Ctrl+D"; enabled: root.browserShortcuts; onActivated: root.saveBookmark() }
    Shortcut { sequence: "Ctrl+J"; enabled: root.visible && root.retained; onActivated: root.controller.browserDeck.showDownloads() }
    Shortcut { sequence: "Ctrl+O"; enabled: root.webTab && root.browserShortcuts; onActivated: root.openLocalFile() }
    Shortcut { sequence: "Ctrl+S"; enabled: root.browserShortcuts && root.browserReady; onActivated: root.browserItem.browserRequests.savePage() }
    Shortcut { sequence: "Ctrl+P"; enabled: root.browserShortcuts && root.browserItem; onActivated: root.browserItem.browserRequests.printPage() }
    FeriaFindBar {
        id: findPanel
        parent: root
        z: 25
        tools: root.pageTools
        backdrop: root.controller.backdrop
        width: Math.min(382, Math.max(0, root.width - 24))
        x: Math.max(12, root.width - width - Math.min(24, root.controller.marginX))
        y: (root.toolbarShown ? strip.height : 0) + 8
    }
    Connections {
        target: root.pageTools
        function onFindOpenChanged() {
            if (root.pageTools.findOpen) { navigationBar.hideAddress(); root.optionsOpen = false }
        }
    }
    property bool topEdgeRevealed: false
    readonly property bool stripHasFocus: {
        var item = root.Window.activeFocusItem
        while (item) {
            if (item === strip) return true
            item = item.parent
        }
        return false
    }
    readonly property bool serviceSidebarShown: serviceSide.visible
    readonly property bool toolbarPinned: root.webTab || root.paired || root.serviceSidebarShown || root.optionsOpen || navigationBar.popupOpen
        || browserMenu.opened || privacyDialog.opened || root.stripHasFocus || screenNotice.shown
    readonly property bool toolbarShown: !root.fullScreenActive
        && (root.topEdgeRevealed || root.toolbarPinned)
    function revealToolbarForAction() {
        if (!root.fullScreenActive) root.topEdgeRevealed = true
    }
    onFullScreenActiveChanged: {
        if (fullScreenActive) {
            topEdgeRevealed = false
            optionsOpen = false
            navigationBar.hideAddress()
        }
    }
    readonly property real chromeHeight: strip.height
    // Use one strip and keep the browser's actual viewport next to it.
    // Prefer the horizontal row when the library needs the available width.
    readonly property real leftTabWidth: tabStrip.sideWidth
    readonly property bool sideTabs: root.webTab && !root.fullScreenActive && strip.showTabStrip && tabStrip.preferSide
    Shortcut {
        sequence: "Ctrl+Alt+V"
        enabled: root.browserShortcuts && root.webTab
        onActivated: tabStrip.toggleVertical()
    }
    readonly property real chromeMargin: webTab || width < 800 ? Math.max(10, Math.min(28, Math.round(width / 50)))
        : controller.marginX
    readonly property rect viewportRect: {
        root.width; root.height; root.x; root.y
        browserSlot.x; browserSlot.y; browserSlot.width; browserSlot.height
        var origin = browserSlot.mapToItem(null, 0, 0)
        return Qt.rect(origin.x, origin.y, browserSlot.width, browserSlot.height)
    }
    function applyRetainedOptions() {
        if (!retained || !browserItem) return
        browserItem.appLayout = !webTab && appOptions.layout !== false
        browserItem.appKeyboard = !webTab && appOptions.keyboard !== false
        browserItem.appAccent = String(controller.gold)
    }
    onAppOptionsChanged: applyRetainedOptions()
    function syncRetainedState() {
        if (!retained) return
        if (!browserItem) {
            // Do not leave another tab's title, address or actions available.
            currentUrl = ""
            pageTitle = ""
            loadSucceeded = loading = false
            errorText = ""
            return
        }
        applyRetainedOptions()
        currentUrl = String(browserItem.url)
        pageTitle = browserItem.title
        loadSucceeded = browserItem.documentReady
        loading = browserItem.loadActive
        errorText = controller.browserDeck.activeError
    }
    onBrowserItemChanged: {
        navigationBar.hideAddress()
        syncRetainedState()
        if (root.newWebTab) {
            startPage.clear()
            Qt.callLater(root.focusStart)
        }
    }
    Connections {
        target: root.controller.browserDeck
        function onActiveErrorChanged() { root.syncRetainedState() }
    }
    readonly property real u: controller.unit
    property var appPreferences: ({})
    property bool optionsOpen: false
    readonly property var appOptions: appPreferences[controller.hostApp] || ({layout:true,keyboard:true})
    function setAppOption(name,value) {
        var all = JSON.parse(JSON.stringify(appPreferences))
        var option = Object.assign({layout:true, keyboard:true}, appOptions)
        option[name] = value
        all[controller.hostApp] = option
        appPreferences = all
        preferences.appsJson = JSON.stringify(all)
    }
    function focusApp() {
        optionsOpen = false
        navigationBar.hideAddress()
        if (!root.browserItem) return
        root.browserItem.forceActiveFocus()
    }
    function showOptions() {
        if (fullScreenActive) return
        revealToolbarForAction()
        navigationBar.hideAddress()
        if (root.pageTools) root.pageTools.closeFind(false)
        optionsOpen = true
        Qt.callLater(function() { appHomeButton.forceActiveFocus() })
    }
    function findFromOptions() {
        root.optionsOpen = false
        Qt.callLater(function() { if (root.pageTools && root.pageTools.active) root.pageTools.openFind() })
    }
    function navigate(address) {
        var prefs = root.controller.accountStore ? root.controller.accountStore.browserPreferences : ({})
        var url = root.retained ? controller.browserDeck.resolveAddress(address)
            : String(FeriaBrowserPolicy.omniboxUrl(address, prefs.searchEngine || "duckduckgo", prefs.siteSearches || {}))
        if (!url.length) {
            controller.setToast("Enter a web address or search")
            return
        }
        if (!root.browserItem) return
        if (retained) {
            if (!controller.browserDeck.navigateInput(controller.hostSessionId, address, prefs.searchEngine || "duckduckgo")) {
                controller.setToast("Could not open this address")
                return
            }
            focusApp()
            return
        }
        controller.hostResumePosition = 0
        controller.hostResumeLocator = null
        root.browserItem.cancelMediaResume(true)
        root.browserItem.resumePosition = 0
        root.browserItem.resumeLocator = null
        if (root.engine === "qtwebengine") root.browserItem.wakePage()
        root.browserItem.url = url
        focusApp()
    }
    function cancelAddressEditing() { return navigationBar.cancelAddressEditing() }
    function cancelServiceEditing() { return serviceSide.cancelEditing() }
    function pageBack() {
        if (retained) controller.browserDeck.back(controller.hostSessionId)
        else if (root.browserItem && engineCanGoBack) root.browserItem.pageBack()
        focusApp()
    }
    function pageForward() {
        if (retained) controller.browserDeck.forward(controller.hostSessionId)
        else if (root.browserItem && engineCanGoForward) root.browserItem.pageForward()
        focusApp()
    }
    function reloadOrStop() {
        if (!root.browserItem || !browserReady) return
        if (retained) {
            if (pageLoading) controller.browserDeck.stop(controller.hostSessionId)
            else controller.browserDeck.reload(controller.hostSessionId)
        }
        else if (pageLoading) root.browserItem.stopLoad()
        else root.browserItem.reload()
        focusApp()
    }
    function exitFullScreen() {
        if (retained && root.browserItem && !root.browserItem.fullScreenActive
            && controller.browserDeck.restoreSession(controller.hostSessionId)) return
        if (!root.browserItem) return
        var script = "if(document.fullscreenElement) document.exitFullscreen()"
        root.browserItem.runJavaScript(script)
    }
    function visitService(url) {
        if (!retained || webTab || !url || !root.browserItem) return
        const deck = controller.browserDeck
        if (!deck.currentCommandSource(deck.activeEntry) || deck.activeEntry.sessionId !== controller.hostSessionId
                || deck.activeEntry.descriptor.providerId !== controller.hostApp) return
        if (!deck.navigateSession(controller.hostSessionId, url, 0, null, {title:"", cover:""})) {
            controller.setToast("Could not open this page.")
            return
        }
        controller.hostResumePosition = 0
        controller.hostResumeLocator = null
        focusApp()
    }
    function appHome() {
        if (webTab) {
            const destination = controller.accountStore.browserPreferences.homePage
            if (destination) navigate(destination)
            else controller.browserDeck.navigateSession(controller.hostSessionId, "about:blank")
            return
        }
        if (retained) {
            visitService(controller.browserDeck.spaceHome(controller.hostSessionId))
            return
        }
        var provider = Data.P[controller.hostApp]
        if (root.browserItem && provider && provider.d) {
            controller.hostResumePosition = 0
            controller.hostResumeLocator = null
            root.browserItem.cancelMediaResume(true)
            root.browserItem.resumePosition = 0
            root.browserItem.resumeLocator = null
            root.browserItem.url = "https://" + provider.d
            focusApp()
        }
    }
    // Qt WebEngine is Feria's only engine (2026-12-06).
    readonly property string engine: "qtwebengine"
    property string currentUrl: controller.hostUrl
    property bool loading: false
    property bool loadSucceeded: false
    property string errorText: ""
    property string pageTitle: ""
    function receivePlayback(sample) {
        if (!sample || !controller.accountStore || !controller.recording) return
        pageTitle = sample.title || ""
        // Script results come from the browser's current top document, never page messages.
        if (FeriaBrowserPolicy.allowsNavigation(sample.href)) {
            currentUrl = sample.href
            if (!root.retained) controller.accountStore.observe(sample)
        }
    }
    readonly property bool browserReady: root.browserItem ? root.browserItem.ready : false
    readonly property bool creationFailed: !!(retained && !browserItem && controller.browserDeck.activeError
        && controller.browserDeck.activeEntry?.sessionId === controller.hostSessionId && controller.browserDeck.ready)
    function retryCreation() {
        if (creationFailed && browserShortcuts && controller.browserDeck.recover(controller.hostSessionId))
            Qt.callLater(root.focusApp)
    }
    readonly property bool fullScreenActive: (root.browserItem && root.browserItem.fullScreenActive === true)
        || (retained && controller.browserDeck.activeEntry && controller.browserDeck.activeEntry.immersive)
    // Engine-reported navigation state. History comes from engine APIs/events,
    // never a manually maintained URL stack. loadProgress is a real percentage
    // when the engine exposes one and -1 when it does not (indeterminate).
    readonly property bool engineCanGoBack: root.browserItem ? root.browserItem.navCanGoBack === true : false
    readonly property bool engineCanGoForward: root.browserItem ? root.browserItem.navCanGoForward === true : false
    readonly property bool pageLoading: root.browserItem
        ? (root.browserItem.loadActive === true) : root.loading
    readonly property real pageProgress: root.browserItem
        && typeof root.browserItem.loadProgress === "number"
        ? root.browserItem.loadProgress : -1
    Settings {
        id: preferences
        category: "FeriaBrowser"
        property string appsJson: "{}"
    }
    Component.onCompleted: {
        try { appPreferences = JSON.parse(preferences.appsJson) } catch (e) { appPreferences = ({}) }
    }
    onVisibleChanged: if (visible) {
        currentUrl = controller.hostUrl
        errorText = ""
        loadSucceeded = false
        optionsOpen = false
        topEdgeRevealed = false
        syncRetainedState()
    } else {
        optionsOpen = false
        topEdgeRevealed = false
    }
    component BrowserAction: AccountUi.AccountButton {
        implicitWidth: Math.max(42, contentItem.implicitWidth + 28)
        implicitHeight: 36
        Layout.minimumWidth: implicitWidth
    }
    Shortcut {
        sequence: "Escape"
        enabled: root.visible && root.retained && root.controller.browserDeck.activeEntry
            && root.controller.browserDeck.activeEntry.immersive
            && !tabStrip.picking && !tabStrip.editing && !tabStrip.dragging
            && !(root.browserItem && root.browserItem.fullScreenActive)
            && !(root.pageTools && root.pageTools.findOpen)
        onActivated: root.exitFullScreen()
    }
    Shortcut {
        sequences: ["Ctrl+L", "Alt+D", "F6"]
        enabled: root.visible && !root.fullScreenActive && !browserMenu.visible
        onActivated: root.showAddress(false)
    }
    Shortcut {
        sequence: "Alt+Left"
        enabled: root.visible && !root.fullScreenActive && root.engineCanGoBack
        onActivated: root.pageBack()
    }
    Shortcut {
        sequence: "Alt+Right"
        enabled: root.visible && !root.fullScreenActive && root.engineCanGoForward
        onActivated: root.pageForward()
    }
    Shortcut {
        sequences: ["Ctrl+R", "F5"]
        enabled: root.visible && !root.fullScreenActive && (root.browserReady || (root.creationFailed && root.browserShortcuts))
        onActivated: {
            if (root.creationFailed) { root.retryCreation(); return }
            if (root.retained) root.controller.browserDeck.reload(root.controller.hostSessionId)
            else root.browserItem.reload()
            root.focusApp()
        }
    }
    Popup {
        id: optionsPanel
        objectName: "feriaOptionsPanel"
        // A press on the opener belongs to its toggle, not to outside-click
        // dismissal. Closing on press and reopening on click made it impossible
        // to dismiss Options with the same button.
        parent: optionsButton
        width: Math.min(260, Math.max(0, root.width - 24))
        height: optionsContent.implicitHeight + 24
        padding: 12
        x: optionsButton.width - width
        y: strip.height + 8 - (52 - optionsButton.height) / 2
        margins: 12
        visible: root.optionsOpen && root.visible && !root.fullScreenActive
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onClosed: if (root.visible && !root.fullScreenActive && root.optionsOpen) root.optionsOpen = false
        property bool siteControlsView: false
        onOpened: { siteControlsView = false; appHomeButton.forceActiveFocus() }
        background: Colosseum.Glass {
            backdrop: root.controller.backdrop
            contentBackdrop: optionsPanel.visible && root.browserItem && root.engine === "qtwebengine"
                && root.browserItem.Window.window === root.Window.window ? root.browserItem : null
            contentTrack: root.browserItem && root.engine === "qtwebengine" ? root.browserItem.scrollPosition.y : 0
            track: optionsPanel.x + optionsPanel.y
            radius: 18; tint: 0.08; scrim: 0.66
        }
        Shortcut { sequence: "Ctrl+F"; enabled: optionsPanel.visible && root.pageTools !== null; onActivated: root.findFromOptions() }
        Shortcut { sequences: ["Ctrl++", "Ctrl+="]; enabled: optionsPanel.visible && root.pageTools !== null; onActivated: root.pageTools.zoomIn() }
        Shortcut { sequence: "Ctrl+-"; enabled: optionsPanel.visible && root.pageTools !== null; onActivated: root.pageTools.zoomOut() }
        Shortcut { sequence: "Ctrl+0"; enabled: optionsPanel.visible && root.pageTools !== null; onActivated: root.pageTools.resetZoom() }
        Shortcut { sequence: "F10"; enabled: optionsPanel.visible; onActivated: root.focusApp() }
        contentItem: ColumnLayout {
            id: optionsContent
            spacing: 10
            Colosseum.KeyboardSpatialNavigator { id: optionsNav; root: optionsContent }
            Keys.onPressed: function(event) { optionsNav.handle(event) }
            RowLayout {
                visible: !optionsPanel.siteControlsView
                Layout.fillWidth: true
                spacing: 8
                FeriaPageToolButton {
                    objectName: "feriaNewBrowserSession"
                    iconSource: "../../assets/icons/lucide/minus.svg"; crossBar: true
                    helpText: "New session"
                    visible: !!root.controller.browserDeck && root.engine === "qtwebengine"
                    onClicked: {
                        root.optionsOpen = false
                        if (root.webTab) root.newTab(browserMenu.privateBrowsing)
                        else root.controller.browserDeck.newSpace(root.controller.hostSessionId, browserMenu.privateBrowsing, true)
                    }
                }
                FeriaPageToolButton {
                    objectName: "feriaFindAction"
                    iconSource: "../../assets/icons/reader2/search.svg"
                    helpText: "Find in page (Ctrl+F)"
                    visible: root.pageTools !== null
                    enabled: root.pageTools && root.pageTools.active
                    onClicked: root.findFromOptions()
                }
                FeriaPageToolButton {
                    id: appHomeButton
                    objectName: "feriaAppHome"
                    iconSource: "../../assets/icons/reader2/return.svg"
                    helpText: "App home"
                    enabled: root.webTab || !!Data.P[controller.hostApp]
                    onClicked: { root.optionsOpen = false; root.appHome() }
                }
                Item { Layout.fillWidth: true }
                FeriaPageToolButton {
                    id: siteControlsButton
                    objectName: "feriaSiteControls"
                    iconSource: "../../assets/icons/lucide/sliders-horizontal.svg"
                    helpText: "Site controls"
                    onClicked: { optionsPanel.siteControlsView = true; siteBack.forceActiveFocus() }
                }
            }
            BrowserAction {
                objectName: "feriaBrowserTools"
                visible: root.retained && !optionsPanel.siteControlsView
                Layout.fillWidth: true
                text: "Tabs, bookmarks and browser settings"
                onClicked: root.showBrowserTools("tabs")
            }
            BrowserAction {
                objectName: "feriaBrowserDownloadsAction"
                visible: root.retained && !optionsPanel.siteControlsView
                Layout.fillWidth: true
                text: "Downloads"
                onClicked: { root.optionsOpen = false; root.controller.browserDeck.showDownloads() }
            }
            BrowserAction {
                objectName: "feriaToggleVideoStats"
                visible: root.browserItem && root.browserItem.videoStatsAvailable === true
                    && !optionsPanel.siteControlsView
                Layout.fillWidth: true
                text: (root.browserItem && root.browserItem.videoStatsEnabled
                       ? qsTr("Hide Stats for Nerds") : qsTr("Stats for Nerds"))
                      + (root.webTab ? "" : " (Ctrl+Shift+I)")
                onClicked: {
                    root.browserItem.videoStatsEnabled = !root.browserItem.videoStatsEnabled
                    root.focusApp()
                }
            }
            BrowserAction {
                objectName: "feriaBrowserSiteSettings"
                visible: root.retained && !optionsPanel.siteControlsView
                Layout.fillWidth: true
                enabled: !!root.browserItem && !!root.browserItem.siteOrigin
                text: "Site settings and permissions"
                onClicked: { root.optionsOpen = false; privacyDialog.showSite() }
            }
            ColumnLayout {
                visible: optionsPanel.siteControlsView
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    FeriaPageToolButton {
                        id: siteBack
                        objectName: "feriaSiteControlsBack"
                        iconSource: "../../assets/icons/lucide/arrow-left.svg"
                        helpText: "Back to options"
                        onClicked: { optionsPanel.siteControlsView = false; siteControlsButton.forceActiveFocus() }
                    }
                    Text { text: "Site controls"; color: root.controller.ink; font.family: root.controller.uiFont; font.pixelSize: 13 }
                }
                BrowserAction {
                    objectName: "feriaAppLayout"
                    visible: !root.webTab
                    Layout.fillWidth: true
                    text: "App layout: " + (root.appOptions.layout !== false ? "On" : "Off")
                    Accessible.checkable: true; Accessible.checked: root.appOptions.layout !== false
                    onClicked: root.setAppOption("layout", root.appOptions.layout === false)
                }
                BrowserAction {
                    objectName: "feriaAppKeyboard"
                    visible: !root.webTab
                    Layout.fillWidth: true
                    text: "Arrow navigation: " + (root.appOptions.keyboard !== false ? "On" : "Off")
                    Accessible.checkable: true; Accessible.checked: root.appOptions.keyboard !== false
                    onClicked: root.setAppOption("keyboard", root.appOptions.keyboard === false)
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: root.controller.ink; opacity: 0.12; visible: root.pageTools !== null && !optionsPanel.siteControlsView }
            FeriaZoomControls {
                Layout.fillWidth: true
                tools: root.pageTools
                visible: root.pageTools !== null && !optionsPanel.siteControlsView
            }
        }
    }
    Rectangle { anchors.fill: parent; color: "#08090d"; visible: !root.retained }
    function togglePanel() {
        optionsOpen = false
        navigationBar.hideAddress()
        if (!webTab) serviceSide.toggle()
        else if (siteSidebarSlot.visible) siteSidebarSlot.close()
        else siteSidebarSlot.showSection(siteSidebarSlot.section)
    }
    Shortcut {
        sequence: "Ctrl+Alt+B"
        enabled: root.browserShortcuts && (root.webTab ? siteSidebarSlot.roomy : serviceSide.available)
        onActivated: root.togglePanel()
    }
    Shortcut {
        sequence: "Ctrl+Alt+T"
        enabled: root.browserShortcuts && serviceSide.visible
        onActivated: serviceSide.addSpace(browserMenu.privateBrowsing)
    }
    FeriaServiceSidebar {
        id: serviceSide
        objectName: "feriaServiceSidebar"
        host: root
        strip: tabStrip
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        anchors.topMargin: browserSlot.y
        onVisitRequested: url => root.visitService(url)
        onToolsRequested: section => root.showBrowserTools(section)
        onFocusPage: root.focusApp()
        onMessage: text => root.controller.setToast(text)
    }
    // Reserve space in the existing viewport. Only standalone browser pages
    // use this library. Provider apps keep their own presentation and slot.
    FeriaBrowserSidePanel {
        id: siteSidebarSlot
        objectName: "feriaSiteSidebarSlot"
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        anchors.topMargin: browserSlot.y
        width: visible ? Math.min(preferredWidth, maximumWidth) : 0
        visible: root.webTab && !root.fullScreenActive && showing
        deck: root.retained ? root.controller.browserDeck : null
        accountStore: root.controller.accountStore
        privateMode: browserMenu.privateBrowsing
        onDismissRequested: {
            if (root.newWebTab) root.focusStart()
            else root.focusApp()
        }
        onOpenRequested: (url, newTab) => {
            if (newTab) root.openAddressInTab(url, false)
            else root.navigate(url)
        }
        onEditTabRequested: id => { root.showBrowserTools("tabs"); browserMenu.showTabActions(id) }
        onLibraryRequested: name => {
            if (name === "Reading") browserMenu.openReadingList()
            else root.showBrowserTools(name === "Saved" ? "bookmarks" : name.toLowerCase())
        }
        onSaveRequested: root.saveBookmark()
    }
    Item {
        id: browserSlot
        objectName: "feriaBrowserSlot"
        anchors { left: parent.left; right: siteSidebarSlot.left; top: parent.top; bottom: parent.bottom }
        anchors.leftMargin: root.sideTabs ? root.leftTabWidth : serviceSide.width
        anchors.topMargin: root.fullScreenActive ? 0 : navigationBar.addressHeight ? strip.height + navigationBar.addressHeight
            : (root.webTab || root.paired || root.serviceSidebarShown) ? strip.height : 0
    }
    Rectangle {
        anchors.fill: browserSlot
        visible: root.creationFailed
        color: root.controller.night
        onVisibleChanged: if (visible) Qt.callLater(function() {
            if (retry.visible && root.browserShortcuts) retry.forceActiveFocus()
        })
        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(420, Math.max(0, parent.width - 40))
            spacing: 18
            Text {
                Layout.fillWidth: true
                text: root.controller.browserDeck?.activeError || ""
                textFormat: Text.PlainText
                color: root.controller.ink
                font.family: root.controller.uiFont
                font.pixelSize: 16
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                Accessible.role: Accessible.AlertMessage
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 12
                BrowserAction {
                    id: retry
                    objectName: "feriaRetryCreation"
                    variant: "primary"
                    text: "Try again"
                    onClicked: root.retryCreation()
                }
                BrowserAction {
                    objectName: "feriaCloseUnavailable"
                    text: "Close"
                    onClicked: if (root.creationFailed && root.browserShortcuts)
                        root.controller.browserDeck.closePage(root.controller.hostSessionId, root.serviceSidebarShown)
                }
            }
        }
    }
    FeriaStartPage {
        id: startPage
        objectName: "feriaStartPage"
        anchors.fill: browserSlot
        visible: root.newWebTab
        color: root.controller.night
        toolbar: navigationBar
        onVisibleChanged: {
            clear()
            if (visible) Qt.callLater(root.focusStart)
        }
        onMessage: text => root.controller.setToast(text)
        onOpenRequested: (url, newTab) => {
            if (newTab) root.openAddressInTab(url, false)
            else root.navigate(url)
        }
        onEditRequested: row => root.editBookmark(row)
        onSectionRequested: name => root.showBrowserTools(name)
    }
    // Generous top-edge hover reveal matching Taskbar's instant corner behavior (no dwell delay).
    Item {
        id: topEdgeZone
        objectName: "feriaTopEdgeReveal"
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: root.toolbarShown ? strip.height : 12
        z: 19
        visible: root.visible && !root.fullScreenActive
        HoverHandler {
            id: topEdgeHover
            blocking: false
            onHoveredChanged: if (hovered && !root.fullScreenActive) root.topEdgeRevealed = true
        }
        Timer {
            id: topRetractTimer
            interval: 220
            running: root.topEdgeRevealed && !topEdgeHover.hovered && !stripHover.hovered
                && !root.toolbarPinned
            onTriggered: root.topEdgeRevealed = false
        }
    }
    Item {
        id: strip
        objectName: "feriaAppBar"
        anchors { left: parent.left; right: parent.right }
        z: 20
        readonly property bool showTabStrip: !root.serviceSidebarShown && (tabStrip.records.length > 1
            || !!tabStrip.partition.switchTo || !!tabStrip.workspace
            || (root.webTab && (tabStrip.windowCount > 0 || !!root.controller.accountStore.browserPreferences.alwaysShowTabs)))
        height: (showTabStrip && !root.sideTabs ? 94 : 52) + (bookmarkBar.shown ? 36 : 0)
            + (screenNotice.shown ? screenNotice.implicitHeight : 0)
        y: root.toolbarShown ? 0 : -height
        visible: !root.fullScreenActive && (root.toolbarShown || y > -height)
        enabled: root.toolbarShown
        Behavior on y {
            NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
        }
        HoverHandler {
            id: stripHover
            blocking: false
        }
        Rectangle {
            anchors.fill: parent
            color: controller.night
            opacity: 0.92
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: controller.ink
                opacity: 0.10
            }
        }
        Colosseum.KeyboardSpatialNavigator { id: appNav; root:strip }
        Keys.onPressed: function(event) { appNav.handle(event) }
        RowLayout {
            anchors { left:parent.left; right:parent.right; top:parent.top }
            height:52
            anchors.leftMargin: root.chromeMargin
            anchors.rightMargin: root.chromeMargin
            spacing: strip.width < 1000 ? 6 : root.webTab ? 8 : root.u
            Colosseum.BackAction {
                objectName: "feriaBrowserReturn"
                variant: "immersive"
                tip: "Back to Feria"
                idleColor: controller.mist
                hoverColor: controller.ink
                onTriggered: controller.back()
            }
            PorticoCombinedGlyph {
                visible: strip.width >= 720
                Layout.preferredWidth: 1.3 * root.u
                Layout.preferredHeight: 1.3 * root.u
                glyphKey: Data.P[controller.hostApp] ? controller.hostApp : "portico"
                tone: controller.ink
            }
            Text {
                text: controller.providerName(controller.hostApp)
                visible: strip.width >= (root.webTab ? 1040 : 720)
                Layout.maximumWidth: strip.width < 900 ? 120 : 240
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                color: controller.ink
                font.family: controller.uiFont
                font.pixelSize: 14
            }
            FeriaBrowserToolbar {
                id: navigationBar
                commands: root.webTab ? quickCommands : null
                compact: strip.width < 720
                Layout.preferredWidth: implicitWidth
                Layout.minimumWidth: implicitWidth
                Layout.preferredHeight: implicitHeight
                currentUrl: root.newWebTab ? "" : root.currentUrl
                dock: strip
                addressDock: currentAddress.visible ? currentAddress : null
                showHome: root.webTab && !root.newWebTab
                onHomeRequested: root.appHome()
                canGoBack: root.engineCanGoBack
                canGoForward: root.engineCanGoForward
                loading: root.pageLoading
                browserReady: root.browserReady
                accountStore: root.controller.accountStore
                onBackRequested: root.pageBack()
                onForwardRequested: root.pageForward()
                onReloadRequested: root.reloadOrStop()
                deck: root.retained ? root.controller.browserDeck : null
                onAddressAccepted: function(address) { root.navigate(address) }
                onNewTabRequested: (address, foreground) => root.openAddressInTab(address, foreground)
                onTabRequested: id => root.selectTabByKey(id)
                onEditingCancelled: root.focusApp()
                onAddressEditingStarted: if (root.pageTools) root.pageTools.closeFind(false)
                onFindRequested: if (root.pageTools) root.pageTools.openFind()
            }
            FeriaPageToolButton {
                objectName: "feriaSiteInformation"
                readonly property bool unencrypted: !!root.browserItem && String(root.browserItem.siteOrigin).startsWith("http://")
                iconSource: unencrypted ? "../../assets/icons/lucide/triangle-alert.svg" : "../../assets/icons/lucide/info.svg"
                visible: (root.webTab && !root.newWebTab) || (root.serviceSidebarShown && strip.width >= 660)
                enabled: !!root.browserItem && !!root.browserItem.siteOrigin
                helpText: (unencrypted ? "Unencrypted HTTP · " : "")
                    + (root.serviceSidebarShown && root.browserItem?.siteOrigin ? root.browserItem.siteOrigin + " · " : "")
                    + "Site information and permissions"
                onClicked: privacyDialog.showSite()
            }
            AccountUi.AccountButton {
                id: currentAddress
                objectName: "feriaCurrentAddress"
                implicitWidth: 160
                visible: root.webTab && !root.newWebTab
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                text: root.currentUrl
                Accessible.name: "Current address " + currentLabel.safeCaption
                ToolTip.visible: hovered
                ToolTip.delay: 550
                ToolTip.text: currentLabel.hint
                onClicked: root.showAddress(false)
                ContextMenu.onRequested: point => navigationBar.addressContext(point.x, point.y)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                        event.accepted = true
                        navigationBar.addressContext(12, height)
                    }
                }
                contentItem: FeriaAddressLabel {
                    id: currentLabel
                    objectName: "feriaCurrentAddressLabel"
                    caption: currentAddress.text
                    origin: root.browserItem?.siteOrigin || ""
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                visible: !root.webTab || root.newWebTab
                text: root.errorText || (root.pageLoading ? "Opening " + controller.providerName(controller.hostApp) + "…"
                    : root.serviceSidebarShown && (!serviceSide.compact || !controller.toast)
                      ? (strip.width >= 900 ? root.browserItem?.siteOrigin || "" : "") : controller.toast || "")
                textFormat: Text.PlainText
                color: controller.slate
                font.family: controller.uiFont
                font.pixelSize: 13
                elide: Text.ElideRight
                Accessible.role: Accessible.StatusBar
            }
            FeriaPageToolButton {
                objectName: "feriaBookmarkPage"
                visible: (root.webTab || root.serviceSidebarShown) && !root.newWebTab && root.width >= 780
                enabled: /^https?:\/\//i.test(root.currentUrl)
                readonly property bool saved: {
                    if (!visible || !root.controller.accountStore) return false
                    root.controller.accountStore.browserBookmarks
                    return root.controller.accountStore.isBrowserBookmarked(root.currentUrl)
                }
                iconSource: saved ? "../../assets/icons/lucide/bookmark-check.svg"
                                  : "../../assets/icons/lucide/bookmark-plus.svg"
                helpText: saved ? "Edit bookmark (Ctrl+D)" : "Bookmark this page (Ctrl+D)"
                variant: "tab"
                selected: saved
                onClicked: root.saveBookmark()
            }
            FeriaPageToolButton {
                objectName: "feriaMediaButton"
                visible: root.retained && root.width >= 1000 && tabStrip.records.some(row =>
                    !!root.controller.browserDeck.entries[row.id]?.browser?.recentlyAudible)
                iconSource: "../../assets/icons/lucide/audio-lines.svg"
                helpText: "Media controls (Ctrl+Alt+M)"
                onClicked: root.showMedia()
            }
            FeriaPageToolButton {
                objectName: "feriaToolbarDownloads"
                visible: root.webTab && root.width >= 1120
                iconSource: "../../assets/icons/lucide/download.svg"
                helpText: selected ? "Downloads in progress (Ctrl+J)" : "Downloads (Ctrl+J)"
                variant: "tab"
                selected: !!(root.retained && root.controller.browserDeck.downloading)
                onClicked: root.controller.browserDeck.showDownloads()
            }
            AccountUi.AccountButton {
                objectName: "feriaTabOverview"
                visible: root.retained && (!root.webTab || strip.width >= 540)
                readonly property bool tiny: strip.width < 720
                implicitWidth: tiny ? 42 : 78
                implicitHeight: 32
                text: tiny ? String(tabStrip.records.length)
                    : (browserMenu.privateBrowsing ? "Private" : "Tabs") + " " + tabStrip.records.length
                variant: "tab"
                selected: browserMenu.privateBrowsing
                Accessible.name: (browserMenu.privateBrowsing ? "Private · " : "") + "Search tabs (Ctrl+Shift+A)"
                    + (tabStrip.windowCount ? " · In separate windows: " + tabStrip.windowCount : "")
                ToolTip.visible: hovered && !down
                ToolTip.delay: 500
                ToolTip.text: Accessible.name
                onClicked: browserMenu.searchTabs()
            }
            FeriaPageToolButton {
                objectName: "feriaPanelToggle"
                iconSource: "../../assets/icons/tabs/library.svg"
                visible: root.webTab ? siteSidebarSlot.roomy : serviceSide.available
                selected: root.webTab ? siteSidebarSlot.visible : root.serviceSidebarShown
                variant: "tab"
                helpText: root.webTab ? "Tabs, bookmarks, reading list and history (Ctrl+Alt+B)"
                    : (root.serviceSidebarShown ? "Hide " : "Show ") + controller.providerName(controller.hostApp)
                      + " sidebar (Ctrl+Alt+B)"
                onClicked: root.togglePanel()
            }
            FeriaPageToolButton {
                objectName: "feriaReadPage"
                iconSource: "../../assets/icons/lucide/book-open.svg"
                visible: root.webTab && root.width >= 860 && readingPane.available
                helpText: "Reading mode (F9)"
                onClicked: root.readPage()
            }
            FeriaPageToolButton {
                objectName: "feriaSaveReadingPlace"
                iconSource: "../../assets/icons/reader2/bookmark.svg"
                helpText: "Save reading place"
                visible: controller.isReadingProvider(controller.hostApp)
                enabled: controller.recording && root.loadSucceeded
                onClicked: {
                    if (root.retained ? controller.browserDeck.savePlace()
                        : controller.accountStore.saveReadingPlace(root.currentUrl, root.pageTitle))
                        controller.setToast("Reading place saved to Continue")
                    else controller.setToast("This page cannot be saved. Open the book or chapter first.")
                }
            }
            FeriaPageToolButton {
                id: optionsButton
                objectName: "feriaAppOptions"
                iconSource: "../../assets/icons/lucide/sliders-horizontal.svg"
                helpText: root.optionsOpen ? "Close options (F10)" : "Options (F10)"
                variant: root.optionsOpen ? "secondary" : "link"
                onClicked: {
                    if (root.optionsOpen) root.focusApp()
                    else root.showOptions()
                }
            }
            Colosseum.Glass {
                objectName: "feriaSessionControlTile"
                Layout.preferredWidth: windowActions.implicitWidth + 6
                Layout.preferredHeight: 50
                backdrop: root.controller.backdrop
                radius: 11; tint: 0.04; scrim: 0.60
                FeriaWindowControls {
                    id: windowActions
                    anchors.centerIn: parent
                    controller: root.retained ? sessionActions : root.controller
                    sessionControls: root.retained
                    sessionFullscreen: root.fullScreenActive
                        || (typeof WindowMode !== "undefined" && !WindowMode.shellWindowed)
                    compactSessionTile: true
                    namePrefix: "feriaHost"
                }
            }
        }
        Rectangle {
            visible: root.sideTabs
            y: strip.height
            width: root.leftTabWidth
            height: Math.max(0, root.height - y)
            color: controller.night
            Rectangle {
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                width: 1; color: controller.ink; opacity: 0.12
            }
        }
        FeriaTabStrip {
            id: tabStrip
            deck: root.retained ? root.controller.browserDeck : null
            frameWidth: root.width
            frameHeight: root.height
            panelWidth: siteSidebarSlot.width
            visible: strip.showTabStrip
            vertical: root.sideTabs
            allowHover: root.browserShortcuts && !navigationBar.popupOpen && !root.optionsOpen
                && !root.pageTools?.findOpen && !root.browserItem?.browserRequests?.current
            x: vertical ? 8 : root.chromeMargin
            y: vertical ? strip.height + 6 : 52
            width: Math.max(0, (vertical ? root.leftTabWidth : strip.width) - 2 * x)
            height: vertical ? Math.max(0, root.height - y - 8) : 36
            onNewRequested: root.newTab(browserMenu.privateBrowsing)
            onMessage: text => root.controller.setToast(text)
            onEditRequested: function(id) {
                root.showBrowserTools("tabs")
                browserMenu.showTabActions(id)
            }
        }
        FeriaScreenNotice {
            id: screenNotice
            strip: tabStrip
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            anchors.bottomMargin: bookmarkBar.shown ? 36 : 0
        }
        FeriaBookmarksBar {
            id: bookmarkBar
            onMessage: text => root.controller.setToast(text)
            objectName: "feriaBookmarksBar"
            onEditRequested: row => root.editBookmark(row)
            accountStore: root.retained ? root.controller.accountStore : null
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                      leftMargin: root.controller.marginX; rightMargin: root.controller.marginX }
            height: 36
            visible: shown
            onOpenRequested: (url, newTab) => {
                if (newTab) root.openAddressInTab(url, false)
                else root.navigate(url)
            }
            onLibraryRequested: root.showBrowserTools("bookmarks")
            onReadingListRequested: browserMenu.openReadingList()
        }
        // Engine load feedback: a real percentage where the engine reports one,
        // an honest indeterminate sweep where it does not.
        Rectangle {
            id: loadTrack
            objectName: "feriaLoadTrack"
            anchors { left: parent.left; right: parent.right }
            y: parent.height - height
            height: 2
            color: "#141824"
            visible: root.pageLoading
            clip: true
            Rectangle {
                id: loadFill
                objectName: "feriaLoadFill"
                height: parent.height
                color: controller.gold
                width: root.pageProgress >= 0
                    ? Math.max(2, parent.width * Math.min(100, Math.max(0, root.pageProgress)) / 100)
                    : parent.width * 0.3
                x: 0
                SequentialAnimation on x {
                    running: loadTrack.visible && root.pageProgress < 0
                    loops: Animation.Infinite
                    NumberAnimation { from: -loadFill.width; to: loadTrack.width; duration: 1100; easing.type: Easing.InOutQuad }
                }
            }
        }
    }
    QtObject {
        id: sessionActions
        function minimizeClicked() { root.controller.browserParkRequested(false) }
        function powerClicked() { root.controller.browserCloseRequested(root.controller.hostSessionId) }
        function fullscreenClicked() {
            if (root.browserItem && root.browserItem.fullScreenActive === true) {
                root.exitFullScreen()
                return
            }
            if (root.retained && root.controller.browserDeck.activeEntry
                && root.controller.browserDeck.activeEntry.immersive) {
                root.controller.browserDeck.restoreSession(root.controller.hostSessionId)
                return
            }
            root.controller.fullscreenClicked()
        }
    }
    Loader {
        id: browserLoader
        objectName: "feriaBrowserLoader"
        anchors.fill: browserSlot
        active: !root.retained && root.visible && controller.lifecycleActive && controller.hostUrl.length > 0 && FeriaBrowserPolicy.storageRoot.length > 0
        onActiveChanged: if (active) loadBrowser()
        function loadBrowser() {
            controller.beginHostVisit()
            root.loading = true
            root.errorText = ""
            setSource("FeriaQtWebEngine.qml", {
                sourceUrl: root.currentUrl || controller.hostUrl,
                profilePath: FeriaBrowserPolicy.storageRoot,
                providerId:controller.hostApp,
                accountVisitToken:controller.accountStore ? controller.accountStore.visitToken() : "",
                appLayout:Qt.binding(function() { return root.appOptions.layout !== false }),
                appKeyboard:Qt.binding(function() { return root.appOptions.keyboard !== false }),
                appAccent:String(controller.gold),
                resumePosition: controller.hostResumePosition,
                resumeLocator: controller.hostResumeLocator,
                observationMode: controller.providerMode(controller.hostApp),
                observationEnabled: Qt.binding(function() { return controller.recording }),
                suppressed: Qt.binding(function() { return controller.browserSuppressed })
            })
        }
        onStatusChanged: if (status === Loader.Error) {
            root.loading = false
            root.errorText = "The browser could not start."
        }
    }
    Connections {
        target: root.browserItem
        function onReadRequested() { if (!root.retained || root.embeddedTools) root.readPage() }
        function onSiteSearchRequested(proposal) {
            if (!root.embeddedTools || !root.webTab) return
            root.optionsOpen = false
            navigationBar.hideAddress()
            browserMenu.reviewSiteSearch(proposal)
        }
        function onTranslateRequested(quote) {
            if (!root.embeddedTools || !root.webTab) return
            root.optionsOpen = false
            navigationBar.hideAddress()
            if (!sharePane.begin("", quote, true)) root.controller.setToast("Translation is unavailable for this selection.")
        }
        function onBookmarkNoteRequested(quote) {
            if (!root.embeddedTools || !root.webTab) return
            root.optionsOpen = false
            navigationBar.hideAddress()
            browserMenu.reviewNote(quote)
        }
        function onShareRequested(address, quote) { if (!root.retained || root.embeddedTools) root.sharePage(address, quote) }
        function onInspectRequested() { if (!root.retained || root.embeddedTools) root.inspect(true) }
        function onViewSourceRequested() { if (!root.retained || root.embeddedTools) root.inspect(false, true) }
        function onCaptureProtectionChanged(blocked, visitToken) {
            if (!root.retained && controller.accountStore) controller.accountStore.setMediaCaptureBlocked(blocked, visitToken)
        }
        function onPlaybackObserved(sample) { root.receivePlayback(sample) }
        // The page's own title. Playback samples carry one only while activity is
        // being recorded, so a private tab, or any tab with recording paused,
        // showed no title at all after it navigated.
        function onTitleChanged() { if (root.browserItem) root.pageTitle = root.browserItem.title }
        function onUrlChanged() { if (root.browserItem) root.currentUrl = String(root.browserItem.url) }
        function onResumeUnavailable() { controller.setToast("The saved page is open. Use the provider's controls to restore your position.") }
        function onStarted(location) {
            // The retained deck already records regular origins. Recording
            // here as well would persist origins from private tabs.
            if (!root.retained) FeriaBrowserPolicy.rememberOrigin(controller.hostApp, location)
            root.pageTitle = ""
            root.currentUrl = location
            root.loading = true
            root.loadSucceeded = false
            root.errorText = ""
            controller.providerWebViewReady = false
        }
        function onCompleted(location, success) {
            root.currentUrl = location
            const available = success || (!!root.browserItem?.documentReady
                && !root.browserItem.replacementLoadPending && !root.browserItem.loading
                && String(root.browserItem.url) === location)
            // Reload and reactivation can restore the same title. In that
            // case the view has no titleChanged signal after onStarted.
            if (available && root.browserItem) root.pageTitle = root.browserItem.title
            if (root.newWebTab) Qt.callLater(root.focusStart)
            root.loading = false
            root.loadSucceeded = available
            root.errorText = available ? "" : (root.retained && root.browserItem?.profileState?.securePages
                ? "Could not open the page. HTTPS-only browsing is on." : "Could not open the app. Try Reload.")
            controller.providerWebViewReady = available
        }
        function onFailed(reason) {
            root.loading = false
            root.errorText = "The browser could not start."
        }
        function onExitRequested() { Qt.callLater(function() { controller.back() }) }
        function onOptionsRequested() { if (!root.retained || root.embeddedTools) Qt.callLater(function() { root.showOptions() }) }
    }
}
