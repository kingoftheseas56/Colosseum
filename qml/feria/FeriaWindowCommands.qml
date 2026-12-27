pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

// Each window routes document actions to its leased view. The session deck
// remains the only owner of the page, profile, tab list and downloads.
Item {
    id: tools
    objectName: "feriaWindowCommands"
    required property var host
    readonly property var deck: host.deck
    readonly property var store: deck.accountStore
    readonly property var page: host.page
    readonly property var entry: host.entry
    readonly property var requests: page?.browserRequests || null
    readonly property bool presented: !!(host.visible && host.live() && !host.fullscreenPage && !host.closingTabs
        && !entry.closeConsent && !entry.closePending && !page.clearingSession && !page.closingSession
        && page.Window.window === host)
    readonly property var downloads: deck.downloadsFor(host)
    readonly property bool inDownloads: downloads.panelOpen && downloads.expanded && downloads.windowHost === host
    readonly property FeriaBrowserMenu library: menuSlot.item as FeriaBrowserMenu
    readonly property bool inLibrary: !!library?.visible
    readonly property bool blocked: !!(inLibrary || inDownloads || privacy.showing || reader.showing
        || share.showing || capture.showing || offline.showing || tasks.showing || media.showing
        || requests?.current || requests?.fileTicket || requests?.printTicket || requests?.archiveTicket)
    readonly property bool available: presented && !blocked
    readonly property bool canInspect: !!(presented && page.siteOrigin && !page.rendererLost && !page.suppressed)
    readonly property bool readerAvailable: !!(presented && page?.canReadPage && !deck.quiescing)
    readonly property bool shareAvailable: !!(presented && page?.canSharePage && !deck.quiescing)
    readonly property bool captureAvailable: !!(presented && page?.canCapturePage && !deck.quiescing)
    readonly property FeriaQuickCommands commands: FeriaQuickCommands {
        host: tools.host
        desktop: tools
    }

    function prepare() {
        if (!available) return false
        host.finishEditing()
        page.pageTools.closeFind(false)
        return true
    }
    function showSection(section, proposal) {
        if (!prepare()) return
        // A site can request a very small initial window. Keep the shared
        // dialogs usable when the user asks for a full library in it.
        if (host.width < 600 || host.height < 520)
            host.applyGeometry(Qt.rect(host.x, host.y, Math.max(host.width, 600), Math.max(host.height, 520)))
        menuSlot.active = true
        const menu = library
        if (!menu) return
        if (section === "search") menu.searchTabs()
        else if (section === "site-search") menu.reviewSiteSearch(proposal)
        else if (section === "note") menu.reviewNote(proposal)
        else if (section === "reading") menu.openReadingList()
        else if (section === "all") menu.bookmarkTabs()
        else if (section === "bookmark") {
            const url = menu.currentUrl
            if (!/^https?:\/\//i.test(url)) return
            if (!store.isBrowserBookmarked(url)
                    && !store.setBrowserBookmark(url, menu.currentTitle || url, true, store.browserGeneration)) {
                host.alert("Could not save this bookmark.")
                return
            }
            menu.openSection("bookmarks")
            menu.beginEdit(store.browserBookmark(url))
        } else menu.openSection(section)
    }
    function editBookmark(row) {
        if (!available || !row || !store.isBrowserBookmarked(row.url)) return
        showSection("bookmarks")
        if (inLibrary) library.beginEdit(store.browserBookmark(row.url))
    }
    function showSite() { if (prepare()) privacy.panel()?.showSite() }
    function showData() { if (prepare()) privacy.panel()?.showData() }
    function showDownloads() { if (prepare()) deck.showDownloads(host) }
    function openFile(path) { if (prepare()) offline.panel()?.begin(path) }
    function showTasks() { if (prepare()) tasks.panel()?.open() }
    function showMedia() { if (prepare()) media.panel()?.open() }
    function read() {
        if (prepare() && !reader.panel()?.read()) host.alert("Reading mode is unavailable on this page.")
    }
    function sharePage(target, quote) {
        if (prepare() && !share.panel()?.begin(target || "", quote || "")) host.alert("Could not share this address.")
    }
    function capturePage() {
        if (prepare() && !capture.panel()?.begin()) host.alert("This page is unavailable for capture.")
    }
    function inspect(element, source) {
        if (prepare() && canInspect && !deck.inspectPage(page, !!element, !!source, host))
            host.alert(source ? "Page source is unavailable." : "Developer tools are unavailable on this page.")
    }

    // The complete library is built only when requested. In particular,
    // opening a link in a desktop window does not construct the settings UI.
    Loader {
        id: menuSlot
        active: false
        sourceComponent: FeriaBrowserMenu {
            parent: tools.Overlay.overlay
            deck: tools.deck
            accountStore: tools.store
            windowEntry: tools.entry
            providerId: "browser"
            currentTitle: tools.page?.title || ""
            currentUrl: tools.page && !tools.host.blank ? String(tools.page.url) : ""
            onNavigateRequested: url => tools.host.navigate(url)
            onFocusAddressRequested: tools.host.editAddress(false)
            readerAvailable: tools.readerAvailable
            captureAvailable: tools.captureAvailable
            shareAvailable: tools.shareAvailable
            inspectorAvailable: tools.canInspect
            onShareRequested: tools.sharePage()
            onCaptureRequested: tools.capturePage()
            onDownloadsRequested: tools.showDownloads()
            onTasksRequested: tools.showTasks()
            onMediaRequested: tools.showMedia()
            onInspectorRequested: tools.inspect()
            onReadRequested: tools.read()
            onPrivacyRequested: tools.showData()
            onSavePageRequested: if (tools.prepare()) tools.requests.savePage()
            onOpenFileRequested: tools.openFile()
            onPrintRequested: if (tools.prepare()) tools.requests.printPage()
            onMessage: text => { if (!visible) tools.host.alert(text) }
        }
    }
    // Instantiate each dialog on its first use in this window. Keep it until
    // the window retires so callbacks and in-flight jobs retain their owner.
    component WindowPanel: Loader {
        active: false
        readonly property bool showing: !!item?.visible
        function panel() {
            active = true
            return item
        }
    }
    WindowPanel {
        id: privacy
        sourceComponent: FeriaPrivacyDialog {
            parent: tools.Overlay.overlay
            deck: tools.deck
            accountStore: tools.store
            browser: tools.presented ? tools.page : null
            sourceId: tools.host.sessionId
            onReloadRequested: tools.host.command("reload")
        }
    }
    WindowPanel {
        id: reader
        sourceComponent: FeriaReader {
            parent: tools.Overlay.overlay
            deck: tools.deck
            accountStore: tools.store
            page: tools.page
            presented: tools.presented
        }
    }
    WindowPanel {
        id: share
        sourceComponent: FeriaSharePage {
            parent: tools.Overlay.overlay
            deck: tools.deck
            page: tools.page
            presented: tools.presented
            onMessage: text => tools.host.alert(text)
        }
    }
    WindowPanel {
        id: capture
        sourceComponent: FeriaPageCapture {
            parent: tools.Overlay.overlay
            deck: tools.deck
            page: tools.page
            presented: tools.presented
            onMessage: text => tools.host.alert(text)
        }
    }
    WindowPanel {
        id: offline
        sourceComponent: FeriaLocalDocument {
            parent: tools.Overlay.overlay
            deck: tools.deck
            pageOwner: tools.page
            presented: tools.presented
            backdrop: null
        }
    }
    WindowPanel {
        id: tasks
        sourceComponent: FeriaTaskManager {
            parent: tools.Overlay.overlay
            deck: tools.deck
            sourceEntry: tools.entry
            presented: tools.presented
        }
    }
    WindowPanel {
        id: media
        sourceComponent: FeriaMediaControls {
            parent: tools.Overlay.overlay
            deck: tools.deck
            sourceEntry: tools.entry
            presented: tools.presented
        }
    }
    Binding {
        target: tools.page?.pageTools || null
        property: "suspended"
        value: true
        when: !!tools.page && (tools.inLibrary || tools.inDownloads || privacy.showing || media.showing || tasks.showing)
    }
    Binding { target: tools.page; property: "readerAvailable"; value: tools.readerAvailable; when: !!tools.page }
    Binding { target: tools.page; property: "siteSearchAvailable"; value: tools.available; when: !!tools.page }
    Binding { target: tools.page; property: "shareAvailable"; value: tools.shareAvailable; when: !!tools.page }
    Binding { target: tools.page; property: "inspectorAvailable"; value: tools.canInspect; when: !!tools.page }
    Connections {
        target: tools.page
        function onOptionsRequested() { tools.showSection("tabs") }
        function onReadRequested() { tools.read() }
        function onSiteSearchRequested(proposal) { tools.showSection("site-search", proposal) }
        function onTranslateRequested(quote) {
            if (tools.prepare() && !share.panel()?.begin("", quote, true))
                tools.host.alert("Translation is unavailable for this selection.")
        }
        function onBookmarkNoteRequested(quote) { tools.showSection("note", quote) }
        function onShareRequested(address, quote) { tools.sharePage(address, quote) }
        function onInspectRequested() { tools.inspect(true) }
        function onViewSourceRequested() { tools.inspect(false, true) }
    }

    component WindowKey: Shortcut { enabled: tools.available; autoRepeat: false }
    WindowKey { sequence: "F2"; enabled: tools.available && tools.host.canSwitch; onActivated: tools.host.editAddress("commands") }
    WindowKey { sequences: ["Alt+F", "Alt+E"]; onActivated: tools.showSection("tabs") }
    WindowKey { sequence: "Ctrl+Shift+A"; onActivated: tools.showSection("search") }
    WindowKey { sequence: "Ctrl+Shift+O"; onActivated: tools.showSection("bookmarks") }
    WindowKey { sequence: "Ctrl+Shift+D"; onActivated: tools.showSection("all") }
    WindowKey { sequence: "Ctrl+D"; onActivated: tools.showSection("bookmark") }
    WindowKey { sequence: "Ctrl+H"; onActivated: tools.showSection("history") }
    WindowKey { sequence: "Ctrl+,"; onActivated: tools.showSection("settings") }
    WindowKey { sequence: "Ctrl+J"; onActivated: tools.showDownloads() }
    WindowKey { sequence: "Ctrl+Shift+Delete"; onActivated: tools.showData() }
    WindowKey { sequence: "Ctrl+O"; onActivated: tools.openFile() }
    WindowKey { sequence: "Ctrl+Alt+M"; onActivated: tools.showMedia() }
    WindowKey { sequence: "Shift+Esc"; onActivated: tools.showTasks() }
    WindowKey { sequence: "Ctrl+Alt+S"; onActivated: tools.sharePage() }
    WindowKey { sequence: "Ctrl+Shift+S"; onActivated: tools.capturePage() }
    WindowKey { sequence: "F9"; onActivated: tools.read() }
    WindowKey { sequences: ["F12", "Ctrl+Shift+I"]; onActivated: tools.inspect() }
    WindowKey { sequence: "Ctrl+U"; onActivated: tools.inspect(false, true) }
    WindowKey {
        sequences: ["Ctrl+Shift+R", "Ctrl+F5", "Shift+F5"]
        onActivated: if (tools.prepare()) tools.host.command("reload", true)
    }
}
