import QtQuick
import QtQuick.Window
import QtWebEngine
import "PorticoData.js" as ProviderData

// Retained browser objects live under the shared shell, outside FeriaWorld's
// visual Loader. SessionStore remains the single open-activity registry.
Item {
    id: deck
    objectName: "feriaSessionDeck"
    Accessible.role: Accessible.Pane
    Accessible.name: "Web content"
    required property var sessions
    required property var accountStore
    required property var policy
    property bool displayed: false
    property bool suppressed: false
    property var entries: ({})
    property var regularOwner: null
    property var privateOwner: null
    readonly property var sharedProfile: regularOwner?.engine || null
    readonly property var privateProfile: privateOwner?.engine || null
    readonly property FeriaServiceOptions serviceOptions: FeriaServiceOptions {}
    onPrivateProfileChanged: if (!privateProfile) serviceOptions.temporary = ({})
    readonly property bool cacheClearing: !!regularOwner?.clearingCache
    function clearWebCache() {
        if (!ready || !sharedProfile || cacheClearing) return false
        for (const id in entries) {
            const view = entries[id].browser
            if (view && view.profile === sharedProfile && view.loading) return false
        }
        const work = runtime.admitProfileWork(sharedProfile, "clearCache")
        if (!work) return false
        regularOwner.cacheTicket = work
        sharedProfile.clearHttpCache()
        return true
    }
    property bool privateProfileRetiring: false
    // Record only the last run's eligible IDs before a provider, private tab
    // or fresh Ctrl+T replaces the snapshot. Never load pages on app start.
    property int startupGeneration: -1
    property var startupIds: []
    readonly property var restoreSource: accountStore ? (accountStore.browserRestoreOffers || []) : []
    readonly property int restorableTabCount: restoreSource.length
    property string snapshotRoot: ""
    property int presentationRevision: 0
    readonly property bool desktopBrowserActive: {
        presentationRevision
        for (const id of Object.keys(entries)) {
            const host = entries[id].hostWindow
            if (host && host.sessionId === id && host.visible && host.active && !host.retiring
                    && entries[id].descriptor.providerId === "browser") return true
        }
        return false
    }
    property int hostSerial: 0
    property var embeddedTabStrip: null
    property Item fullSizeSurface: null
    property var pendingRetirements: []
    readonly property var recentlyClosed: {
        sessions.revision
        return activeEntry && !activeEntry.descriptor.privateBrowsing
            ? sessions.closedBrowserRecords(activeEntry.descriptor.providerId) : []
    }
    readonly property var closedTabs: recentlyClosed.map(row => row.descriptor)
    readonly property var embeddedConsent: {
        presentationRevision
        for (var id of Object.keys(entries)) {
            var entry = entries[id]
            if (entry.closeConsent && !entry.hostWindow) return entry.closeConsent
        }
        return null
    }
    // The caller reserves visible chrome outside the page viewport. Parenting
    // this presentation there does not expand a sidebar or reveal hidden pages.
    property var consentSurface: null
    property var consentPresentation: null
    readonly property string embeddedDiagnostic: {
        presentationRevision
        for (var id of Object.keys(entries)) {
            var entry = entries[id]
            if (!entry.hostWindow && entry.closeController.failure.length)
                return entry.closeController.failure
        }
        return ""
    }
    function attachConsentSurface(surface) {
        if (!surface || surface.Window.window !== deck.Window.window) return false
        consentSurface = surface
        if (!ready) return false
        if (consentPresentation) consentPresentation.destroy()
        consentPresentation = consentFactory.createObject(deck, {parent: surface, deckOwner: deck})
        return consentPresentation !== null
    }
    Component {
        id: consentFactory
        FeriaCloseConsent {
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            required property var deckOwner
            deck: deckOwner
            consent: deckOwner.activeEntry && deckOwner.activeEntry.hostWindow
                ? null : deckOwner.embeddedConsent
            diagnostic: deckOwner.activeEntry && deckOwner.activeEntry.hostWindow
                ? "" : deckOwner.embeddedDiagnostic
        }
    }
    readonly property var downloads: sharedProfile ? regularDownloads : null
    readonly property bool downloading: {
        if (!activeEntry) return false
        const manager = activeEntry.descriptor.privateBrowsing ? privateDownloads : regularDownloads
        return manager.items.some(transfer => !transfer.finished)
    }
    // The operation/request seam owned by SessionStore. The Qt WebEngine
    // controllers fence through this object.
    readonly property var operations: sessions ? sessions.browserOperations() : null
    // Native lifecycle owner. This deck is its engine adapter: it creates and
    // destroys the Qt Quick objects, reports what the engine did, and runs the
    // commands the runtime has already validated.
    readonly property var runtime: policy ? policy.runtime : null
    property bool shuttingDown: false
    property bool quiescing: false
    property bool applicationQuitPending: false
    property bool holdForCleanup: false
    property bool cleanupNotified: false
    property bool syncing: false
    property bool syncAgain: false
    property var activeEntry: null
    readonly property string activeWorkspace: activeEntry?.workspace || ""
    readonly property alias splitView: split
    FeriaSplitView {
        id: split
        deck: deck
        anchors.fill: parent
        z: 20
    }
    readonly property var activeBrowser: activeEntry ? activeEntry.browser : null
    property var inspector: null
    readonly property bool inspectorAttached: !!(inspector && inspector.visible && inspector.attached
        && inspector.sourcePage === activeBrowser)
    readonly property int desktopTabCount: {
        presentationRevision
        let count = 0
        for (const id in entries) {
            const entry = entries[id]
            if (entry && !entry.retiring && entry.hostWindow && entry.hostWindow.visible
                    && activeEntry && !!entry.descriptor.privateBrowsing === !!activeEntry.descriptor.privateBrowsing)
                ++count
        }
        return count
    }
    Component { id: inspectorFactory; FeriaDeveloperTools {} }
    function closeInspector() {
        if (!inspector) return
        const window = inspector
        inspector = null
        window.detach()
        window.destroy()
    }
    function inspectPage(page, element, source, window) {
        // Native windows have a separate keyboard scope. Require their
        // current host lease and view, even when the app selected another tab.
        if (window) {
            if (!window.live() || window.page !== page || window.entry?.hostWindow !== window
                    || window.dialogWindow || window.floating || !window.visible) return false
        } else if (page !== activeBrowser || activeEntry?.hostWindow) return false
        if (!page || !ready || !page.visible || page.suppressed
                || page.fullScreenActive || page.closingSession || page.rendererLost
                || !page.siteOrigin || !runtime.hasView(page)) return false
        const address = source ? String(page.url) : ""
        if (source && (!page.documentReady || page.loading || page.replacementLoadPending
                || String(page.mainFrame.url) !== address || !/^https?:\/\//i.test(address)
                || !policy.allowsNavigation(address))) return false
        if (inspector && (inspector.sourcePage !== page || inspector.sourceAddress !== address)) closeInspector()
        if (!inspector) {
            inspector = inspectorFactory.createObject(deck, {
                deck: deck, sourcePage: page, sourceProfile: page.profile, sourceAddress: address
            })
        }
        if (inspector && inspector.present(!!element)) return true
        closeInspector()
        return false
    }
    readonly property string activeError: activeEntry ? activeEntry.errorText : ""
    readonly property bool ready: !quiescing && !shuttingDown && policy !== null && accountStore !== null && policy.storageRoot.length > 0
    signal quiesced()
    signal quiescenceFailed(string reason)
    Timer {
        id: closeDeadline
        interval: 15000
        onTriggered: if (deck.quiescing && !deck.cleanupNotified)
            deck.quiescenceFailed("A browser is still closing. Sign-out has not run; retry after it closes.")
    }
    signal message(string sessionId, string text)
    signal offlineRequested(url file)

    function activeDownloadPaths() {
        return regularDownloads.activePaths().concat(privateDownloads.activePaths())
    }
    FeriaBrowserDownloads {
        id: regularDownloads
        downloadPaths: deck.activeDownloadPaths
        policy: deck.policy
        foreground: deck.displayed && !!deck.activeEntry && !deck.activeEntry.descriptor.privateBrowsing
        offlineAvailable: foreground && deck.activeEntry?.descriptor.providerId === "browser"
        onOfflineRequested: file => { if (offlineAvailable) deck.offlineRequested(file) }
        profile: deck.sharedProfile
        accountStore: deck.accountStore
        runtime: deck.runtime
        onMessage: (text) => { if (foreground) deck.message(deck.sessions.activeId, text) }
    }
    FeriaBrowserDownloads {
        id: privateDownloads
        downloadPaths: deck.activeDownloadPaths
        policy: deck.policy
        foreground: deck.displayed && !!deck.activeEntry && !!deck.activeEntry.descriptor.privateBrowsing
        offlineAvailable: foreground && deck.activeEntry?.descriptor.providerId === "browser"
        onOfflineRequested: file => { if (offlineAvailable) deck.offlineRequested(file) }
        profile: deck.privateProfile
        accountStore: deck.accountStore
        runtime: deck.runtime
        privateBrowsing: true
        onMessage: (text) => { if (foreground) deck.message(deck.sessions.activeId, text) }
    }
    function downloadsFor(window) {
        return (window ? window.privateMode : activeEntry?.descriptor.privateBrowsing)
            ? privateDownloads : regularDownloads
    }
    function showDownloads(window) {
        if (window && (!window.live() || window.entry?.hostWindow !== window || window.deck !== deck)) return
        downloadsFor(window).openPanel(window)
    }
    function tabDescriptors() {
        let recent = null, recentInWindow = false, order = -1
        const windows = new Map()
        const tabs = sessions.browsers().map(function(record) {
            var descriptor = Object.assign({}, record.target)
            // Older and as-yet unvisited offers may not have a title.
            descriptor.title = String(record.title || descriptor.url || "").slice(0, 300)
            descriptor.restoreId = descriptor.restoreId || record.id
            delete descriptor.selected
            delete descriptor.resumeOnOpen
            delete descriptor.restoreWindow
            delete descriptor.windowSelected
            delete descriptor.windowRect
            const item = entries[record.id]
            if (descriptor.providerId !== "browser" || descriptor.privateBrowsing || !item
                    || item.initialWindowRequest || item.retiring || item.closePending
                    || !policy.canReloadAutomatically(descriptor.url)) return descriptor
            const page = item.browser
            // Keep manual recovery separate from the pages that may reopen
            // by preference. Never promote a pending or form-originated visit.
            if (!item.deferred && (!page || !item.mainLoadSucceeded || !page.documentReady
                    || page.rendererLost || page.formSubmission || page.replacementLoadPending
                    || page.loading || String(page.url) !== String(descriptor.url))) return descriptor
            const host = item.hostWindow
            // Dialogs, previews, site shortcuts and floating players aren't
            // regular startup windows. Keep their manual recovery separate.
            if (host && (!host.tabbed || host.previewing || host.closingTabs)) return descriptor
            if (host) {
                if (!windows.has(host)) windows.set(host, windows.size + 1)
                descriptor.restoreWindow = windows.get(host)
                if (host.sessionId === record.id) {
                    descriptor.windowSelected = true
                    if (host.visibility === Window.Windowed)
                        descriptor.windowRect = [host.x, host.y, host.width, host.height]
                }
            }
            descriptor.resumeOnOpen = true
            // A successfully resumed visit belongs to a new session even
            // when its URL and title didn't change. Keeping the consumed
            // offer ID can make the next run look like a dismissed snapshot.
            if (!item.deferred && !item.restoreOfferId) descriptor.restoreId = record.id
            const used = record.browserUseOrder || 0
            // A selection in another window does not replace the main tab.
            if (!recent || (!host && recentInWindow) || (!!host === recentInWindow && used > order)) {
                recent = descriptor
                recentInWindow = !!host
                order = used
            }
            return descriptor
        })
        if (recent) recent.selected = true
        return tabs
    }
    function persistTabs() {
        if (ready && !quiescing && captureRestoreSource()) accountStore.saveBrowserTabs(tabDescriptors())
    }
    // AccountStore owns durable offers independently of the current snapshot.
    function captureRestoreSource() {
        if (!ready || !accountStore) return false
        var captured = accountStore.captureBrowserRestoreOffers()
        if (captured && startupGeneration !== accountStore.browserGeneration) {
            startupGeneration = accountStore.browserGeneration
            startupIds = (accountStore.browserTabs || []).filter(row => row.providerId === "browser"
                && row.resumeOnOpen === true).map(row => row.restoreId)
        }
        if (!captured)
            message("", "Could not prepare previous spaces. The saved snapshot is still available.")
        return captured
    }
    function restorableCountForProvider(provider) {
        return restoreSource.filter(function(row) { return !provider || row.providerId === provider }).length
    }
    function dismissRestoreTabs(provider) {
        var pending = restoreSource.filter(function(row) { return provider && row.providerId !== provider })
        if (!accountStore || !accountStore.saveBrowserRestoreOffers(pending)) {
            message("", "Could not dismiss previous spaces. Try again.")
            return false
        }
        for (var id of Object.keys(entries)) {
            if (!provider || entries[id].descriptor.providerId === provider) entries[id].restoreOfferId = ""
        }
        return true
    }
    function completeRestore(entry) {
        if (!entry.restoreOfferId || entry.retiring || entries[entry.sessionId] !== entry) return
        var pending = restoreSource.filter(function(row) { return row.restoreId !== entry.restoreOfferId })
        if (accountStore && accountStore.saveBrowserRestoreOffers(pending)) entry.restoreOfferId = ""
        else message(entry.sessionId, "The page opened, but its restore offer could not be saved. Try Restore again.")
    }
    Timer {
        id: snapshotTimer
        interval: 250
        onTriggered: if (deck.policy && deck.snapshotRoot === deck.policy.storageRoot) deck.persistTabs()
    }
    function scheduleSnapshot() {
        if (quiescing || !ready) return
        snapshotRoot = policy.storageRoot
        snapshotTimer.restart()
    }
    function browserForSession(id) {
        var entry = entries[id]
        return ready && !quiescing && entry && !entry.retiring ? entry.browser : null
    }
    function navigationForSession(id) {
        var browser = browserForSession(id)
        return browser ? browser.navigation : null
    }
    function dispatchNavigation(id, action) {
        var entry = entries[id], nav = navigationForSession(id)
        if (!entry || !nav) return false
        if (entry.closePending) {
            entry.pendingNavigation = {action: action}
            if (entry.closeController.cancelForNavigation()) return true
            entry.pendingNavigation = null
            return false
        }
        if (!entry.closeController.prepareNavigation()) return false
        return nav[action]()
    }
    // Every shell command enters through the native runtime, which checks the
    // lease, the instance phase and the navigation policy before this deck's
    // runBrowserCommand touches an engine object.
    function command(id, name, args) { return runtime.command(id, name, args || {}).accepted === true }
    function back(id) { return command(id, "back") }
    function forward(id) { return command(id, "forward") }
    function reload(id, bypassCache) { return command(id, "reload", { bypassCache: !!bypassCache }) }
    function activate(id) { return command(id, "activate") }
    function recover(id) { return command(id, "recover") }
    FeriaSiteOpenTiming {
        id: siteTiming
        diary: typeof RuntimeDiary !== "undefined" ? RuntimeDiary : null
        browser: deck.activeEntry && deck.activeEntry.sessionId === siteTiming.sessionId
            ? deck.activeBrowser : null
    }
    function open(descriptor, fresh, navigate, activate, siteClickMs) {
        const measuring = siteClickMs >= 0 && siteTiming.begin(descriptor.providerId, siteClickMs)
        const existingIds = measuring ? Object.keys(entries) : []
        const id = String(runtime.open(descriptor, {fresh: !!fresh, navigate: !!navigate,
            activate: activate !== false}).spaceId || "")
        if (measuring) siteTiming.opened(id, existingIds.indexOf(id) >= 0)
        return id
    }
    // Engine adapter entry point, invoked only by the runtime.
    function runBrowserCommand(request) {
        var id = request.spaceId, entry = entries[id]
        if (request.name === "navigate")
            return engineNavigate(id, request.url, request.position || 0, request.locator || null,
                                  request.context || null)
        if (request.name === "reload" && request.bypassCache)
            return dispatchNavigation(id, "hardReload")
        if (request.name === "back" || request.name === "forward" || request.name === "reload")
            return dispatchNavigation(id, request.name)
        if (request.name === "stop") { var nav = navigationForSession(id); return nav ? nav.stop() : false }
        if (request.name === "close") {
            entry?.hostWindow?.rememberNeighbor(id)
            return entry && !entry.retiring && entry.browser ? entry.closeController.begin(true, request.nextTabId) : false
        }
        if (request.name === "recover") return recoverSession(id)
        return false
    }
    function recoverSession(id) {
        var entry = entries[id]
        if (!entry || entry.retiring || !ready) return false
        // A lost renderer is replaced by loading a document again: same
        // activity, new engine generation. A view that never came up is rebuilt.
        if (entry.browser) return dispatchNavigation(id, "reload")
        return entry.recreate()
    }
    // Application exit, invoked by the runtime. Canonical activities stay as
    // they are (they are what gets restored); only engine objects go, views
    // before the profiles they use. Deferred deletions run in this order.
    function shutdownEngines() {
        if (shuttingDown) return
        closeInspector()
        snapshotTimer.stop(); closeDeadline.stop()
        persistTabs()
        shuttingDown = true
        regularDownloads.cancelActive()
        privateDownloads.cancelActive()
        var retained = entries
        entries = ({})
        activeEntry = null
        pendingRetirements = []
        for (var id of Object.keys(retained)) {
            accountStore.endSessionVisit(id)
            retained[id].shutdown()
        }
        // Entries already retiring (still draining a script) are no longer in
        // the map; they are parented here and must not outlive their profile.
        var remaining = []
        for (var i = 0; i < deck.children.length; ++i)
            if (typeof deck.children[i].shutdown === "function" && deck.children[i].sessionId !== undefined)
                remaining.push(deck.children[i])
        for (var waiting of remaining) waiting.shutdown()
        var regular = regularOwner, secret = privateOwner
        regularOwner = null; privateOwner = null
        if (regular) regular.destroy()
        if (secret) secret.destroy()
    }
    function replayLoaderNavigation(forEntry) {
        if (!forEntry) return
        Qt.callLater(function() {
            if (deck.entries[forEntry.sessionId] !== forEntry) return
            var pending = forEntry.pendingNavigation
            if (pending) deck.engineNavigate(forEntry.sessionId, pending.url,
                pending.position, pending.locator, pending.context)
        })
    }
    function resumePendingNavigation(id) {
        var entry = entries[id]
        if (!entry || entry.retiring || entry.closePending) return
        var pending = entry.pendingNavigation
        entry.pendingNavigation = null
        if (!pending) return
        if (pending.action) dispatchNavigation(id, pending.action)
        else engineNavigate(id, pending.url, pending.position, pending.locator, pending.context)
    }
    function hostLeaseCurrent(lease) {
        if (!lease || !lease.spaceId || !ready) return false
        var entry = entries[lease.spaceId], fresh = sessions.browserIdentity(lease.spaceId)
        if (!entry || entry.retiring || !entry.browser) return false
        // A host lease survives navigation; a fresh document identity is read
        // at each dispatch. No queued host event crosses a host/account/page move.
        return runtime.leaseCurrent(lease)
    }
    function hostCommand(lease, action, value) {
        // A toolbar event from the previously selected tab must not affect
        // it after another tab has taken over this window's controls.
        const window = entries[lease?.spaceId]?.hostWindow
        if (window && window.sessionId !== lease.spaceId) return false
        // Presentation moves stay with this adapter; everything else is a
        // leased native command.
        if (action === "restore") return hostLeaseCurrent(lease) && restoreSession(lease.spaceId)
        if (action === "attach") {
            if (!hostLeaseCurrent(lease) || !entries[lease.spaceId].hostWindow) return false
            const id = lease.spaceId
            if (!returnToEmbedded(id)) return false
            return activate(id)
        }
        const args = action === "navigate" ? addressArguments(value)
            : action === "reload" && value === true ? {bypassCache: true} : {}
        return runtime.execute(lease, action, args).accepted === true
    }
    function stop(id) { return command(id, "stop") }
    function historyOffset(id, offset, revision) {
        var nav = navigationForSession(id)
        return nav ? nav.goToOffset(offset, revision) : false
    }
    function addressArguments(text, searchEngine) {
        const prefs = accountStore.browserPreferences || {}
        return {text: String(text || ""), searchEngine: searchEngine || prefs.searchEngine || "duckduckgo",
                siteSearches: prefs.siteSearches || {}}
    }
    function resolveAddress(text, searchEngine) {
        const args = addressArguments(text, searchEngine)
        return String(policy.omniboxUrl(args.text, args.searchEngine, args.siteSearches))
    }
    function navigateInput(id, text, searchEngine) {
        return command(id, "navigate", addressArguments(text, searchEngine))
    }
    function duplicateTab(id) {
        const source = entries[id]
        const record = sessions.get(id)
        if (!ready || !source || source.retiring || source.closePending || !record.target) return ""
        const target = record.target
        const url = String(target.url || "")
        if (!policy.allowsNavigation(url) || !/^https?:\/\//i.test(url)) return ""
        // Duplicate the current address, never the opener, a POST body, a
        // restore offer, pending adoption, login request or playback locator.
        const host = source.hostWindow?.tabbed ? source.hostWindow : null
        const copy = open({providerId: target.providerId, providerName: target.providerName || target.providerId,
                     title: record.title || url, mode: target.mode || "watch", url: url,
                     logo: target.logo || "", privateBrowsing: !!target.privateBrowsing,
                     tabGroup: target.tabGroup || "", tabGroupColor: target.tabGroupColor || 0,
                     workspace: target.workspace || "",
                     startUrl: target.startUrl || ""},
                    true, false, !host)
        return presentNewTab(copy, host, true)
    }
    function toggleTabMute(id) {
        const entry = entries[id]
        if (!ready || !entry || !entry.browser || entry.retiring || entry.closePending) return false
        entry.browser.setTabMuted(!entry.browser.audioMuted)
        return true
    }
    function muteOtherTabs(id, expectedOwner) {
        const page = browserForSession(id)
        const entry = entries[id]
        if (!page || !page.profileState || page.closingSession || page.clearingSession
                || entry.closePending || entry.closeConsent || page.accountSessionId !== id
                || page.profileState.soundOwner !== expectedOwner) return false
        const profile = entry.descriptor.privateBrowsing ? privateOwner : regularOwner
        if (profile !== page.profileState) return false
        profile.soundOwner = expectedOwner ? "" : id
        return true
    }
    function toggleSiteMute(id, origin, generation) {
        const entry = entries[id]
        const page = entry?.browser
        if (!ready || !origin || !page || entry.retiring || entry.closePending || page.loading
                || page.replacementLoadPending || !page.documentReady || page.siteOrigin !== origin) return false
        const ok = page.changeSiteSound(origin, generation, page.siteSilent ? 1 : 2)
        if (ok) message(id, page.siteSilent ? "Muted this site" : page.tabSilent || page.mutedForOthers
            ? "Sound allowed on this site. This tab is still muted." : "Sound allowed on this site")
        else message(id, "Could not change site sound.")
        return ok
    }
    function moveToWorkspace(ids, label, generation) {
        if (!ready || generation !== accountStore.browserGeneration || !activeEntry
                || activeEntry.descriptor.privateBrowsing || embeddedConsent || closeQueue.busy
                || !ids.length || !ids.every(id => {
                    const entry = entries[id]
                    return entry && entry.workspace === activeWorkspace && !entry.closePending
                        && !entry.retiring && !entry.hostWindow && !entry.fullSizeHost
                        && !entry.browser?.adoptingWindowRequest && !entry.browser?.fullScreenActive
                })) return false
        if (!sessions.moveBrowserTabsToWorkspace(ids, label)) return false
        if (split.pair && split.first.workspace !== split.second.workspace) split.end()
        return true
    }
    function presentNewTab(id, host, foreground) {
        if (!host || !id) return id
        if (joinDesktop(id, host, foreground)) return id
        // Allocation can race a popup or a closing window. A normal tab
        // remains reachable in Feria if it couldn't be presented there.
        if (foreground) activate(id)
        message(id, "Could not add this tab to the window. Opened it in Feria.")
        return id
    }
    function openWebTab(privateBrowsing, activate, initialUrl, workspace, window) {
        if (!ready) return ""
        const url = initialUrl ? String(policy.navigationUrl(String(initialUrl))) : "about:blank"
        if (!url || (initialUrl && !/^https?:\/\//i.test(url))) return ""
        const host = window?.tabbed ? window : null
        if (host && (!host.live() || host.deck !== deck || host.closingTabs)) return ""
        if (host && host.privateMode !== !!privateBrowsing)
            return openDesktopTab(privateBrowsing, initialUrl, "")
        const id = open({providerId: "browser", providerName: "Feria Browser", mode: "browser",
                     title: initialUrl ? url : "New tab", url: url, privateBrowsing: !!privateBrowsing,
                     workspace: privateBrowsing ? "" : (host ? host.entry.workspace : (workspace ?? activeWorkspace)),
                     logo: String(Qt.resolvedUrl("../../assets/icons/feria.svg"))}, true, false, host ? false : activate)
        return presentNewTab(id, host, activate !== false)
    }
    // Loading a large saved group should cost a single renderer until the
    // user selects a second tab. The canonical records exist immediately.
    readonly property int unopenedTabCount: {
        presentationRevision
        if (!activeEntry) return 0
        return Object.keys(entries).filter(id => entries[id].deferred
            && !!entries[id].descriptor.privateBrowsing === !!activeEntry.descriptor.privateBrowsing).length
    }
    function openPageGroup(name, pages, generation, fromHome) {
        if (!ready || generation !== accountStore.browserGeneration
                || (!fromHome && (!activeEntry || activeEntry.descriptor.privateBrowsing))
                || closeQueue.busy || embeddedConsent
                || !pages.length || pages.length > 50) return false
        const group = name.trim().replace(/\s+/g, " ").slice(0, 64)
        if (!group) return false
        const workspace = fromHome ? "" : activeWorkspace
        const existing = sessions.browsers().filter(row => row.target.providerId === "browser"
            && (row.target.workspace || "") === workspace
            && !row.target.privateBrowsing && row.target.tabGroup === group
            && entries[row.id] && !entries[row.id].hostWindow && !entries[row.id].closePending)
        // A snapshot may combine tabs from several groups. Only bring
        // back a shared color, and defer to the open group's color.
        const color = existing.length ? existing[0].target.tabGroupColor || 0
            : pages.every(page => page.tabGroupColor === pages[0].tabGroupColor) ? pages[0].tabGroupColor || 0 : 0
        let first = ""
        for (const page of pages) {
            if (!ready || generation !== accountStore.browserGeneration) break
            if (page.privateBrowsing || !/^https?:\/\//i.test(page.url || "")) continue
            const url = String(policy.navigationUrl(page.url))
            if (!url) continue
            // Consume a match once, preserving intentional duplicate tabs
            // without multiplying them every time the user opens this group.
            const match = existing.findIndex(row => row.target.url === url)
            const id = match >= 0 ? existing.splice(match, 1)[0].id
                : open({providerId: "browser", providerName: "Feria Browser", mode: "browser",
                        url, title: page.title || url, tabGroup: group, tabGroupColor: color, workspace, deferUntilSelected: true,
                        logo: String(Qt.resolvedUrl("../../assets/icons/feria.svg"))}, true, false, false)
            if (!first) first = id
        }
        return !!first && activate(first)
    }
    function spaceHome(sourceId) {
        const source = entries[sourceId]
        if (!source || source.retiring || !ready) return ""
        const descriptor = source.descriptor
        const provider = ProviderData.P[descriptor.providerId]
        // The integration can supply a validated startUrl. Never turn a page
        // we happened to visit into the service's home address.
        const start = String(descriptor.startUrl || (provider?.d ? "https://" + provider.d : ""))
        return start ? String(policy.navigationUrl(start)) : ""
    }
    function newSpace(sourceId, privateBrowsing, activate) {
        var source = entries[sourceId]
        if (!source || source.retiring || !ready) return ""
        var descriptor = Object.assign({}, source.descriptor)
        if (descriptor.providerId === "browser")
            return openWebTab(privateBrowsing, activate, "", source.workspace, source.hostWindow)
        var normalizedStart = spaceHome(sourceId)
        if (!normalizedStart.length) return ""
        descriptor.url = normalizedStart
        descriptor.title = descriptor.providerName || descriptor.providerId
        delete descriptor.pinned; delete descriptor.tabGroup; delete descriptor.tabGroupColor
        descriptor.privateBrowsing = Boolean(privateBrowsing)
        delete descriptor.restoreId
        delete descriptor.position; delete descriptor.locator; delete descriptor.titleId
        return open(descriptor, true, false, activate)
    }
    // Compatibility facade; new presentation supplies an explicit source ID.
    function currentCommandSource(entry) {
        if (!ready || !entry || entries[entry.sessionId] !== entry || entry.retiring || entry.closePending
                || !entry.browser?.visible || entry.browser.suppressed || entry.browser.clearingSession
                || entry.browser.closingSession) return false
        const host = entry.hostWindow
        if (!host) return activeEntry === entry
        return host.live() && host.visible && host.page === entry.browser && entry.browser.Window.window === host
    }
    // This is an explicit link on a browser control. It carries no opener
    // or form state and must never be resolved as search text.
    function openControlLink(source, url, foreground, separate) {
        if (!currentCommandSource(source) || embeddedConsent || closeQueue.busy) return ""
        const address = String(policy.navigationUrl(url))
        if (!/^https?:\/\//i.test(address)) return ""
        const privateMode = !!source.descriptor.privateBrowsing
        if (source.descriptor.providerId === "browser") {
            if (separate) return openDesktopTab(privateMode, address, source.workspace)
            return openWebTab(privateMode, foreground, address, source.workspace, source.hostWindow)
        }
        const id = newTab(privateMode, address, foreground && !separate, source)
        if (id && separate && !moveToDesktop(id)) {
            activate(id)
            message(id, "Could not create a window. Opened a space instead.")
        }
        return id
    }
    function newTab(privateBrowsing, url, activate, from) {
        const source = from || activeEntry
        if (!source || (from && !currentCommandSource(from))) return ""
        if (!url) return newSpace(source.sessionId, privateBrowsing, activate)
        if (!ready || !policy.allowsNavigation(url)) return ""
        if (source.hostWindow?.tabbed)
            return openWebTab(privateBrowsing, activate, url, source.workspace, source.hostWindow)
        var descriptor = Object.assign({}, source.descriptor)
        descriptor.workspace = privateBrowsing ? "" : source.workspace
        descriptor.url = url
        delete descriptor.pinned; delete descriptor.tabGroup; delete descriptor.tabGroupColor
        descriptor.privateBrowsing = Boolean(privateBrowsing)
        delete descriptor.restoreId
        delete descriptor.position; delete descriptor.locator; delete descriptor.titleId
        return open(descriptor, true, false, activate)
    }
    // With a live view the engine is asked to unload; an activity whose view
    // never came up is closed by the runtime through the same close ledger.
    function closeTab(id) { return command(id, "close") }
    readonly property alias closeQueue: closeQueue
    FeriaTabCloseQueue { id: closeQueue; deck: deck }
    // Only an explicit tab close advances. The shell Close button and
    // shutdown still reveal the world behind, never a parked activity.
    function closePage(id, preferService) {
        if (entries[id]?.hostWindow) return closeTab(id)
        if (sessions.activeId !== id || !activeEntry) return closeTab(id)
        const privateMode = !!activeEntry.descriptor.privateBrowsing
        const available = sessions.browsers().filter(row => !!row.target.privateBrowsing === privateMode
            && entries[row.id] && !entries[row.id].hostWindow && !entries[row.id].closePending)
        const tabs = available.filter(row => (row.target.workspace || "") === activeWorkspace)
        const index = tabs.findIndex(row => row.id === id)
        const peer = split.other(id)
        let next = tabs.find(row => row.id === peer)
        if (!next && preferService && activeEntry.descriptor.providerId !== "browser") {
            const spaces = tabs.filter(row => row.target.providerId === activeEntry.descriptor.providerId)
            const position = spaces.findIndex(row => row.id === id)
            if (position >= 0) next = spaces[position + 1] || spaces[position - 1]
        }
        if (!next && index >= 0) next = tabs[index + 1] || tabs[index - 1]
        if (!next && activeEntry.descriptor.providerId === "browser" && !privateMode)
            next = available.filter(row => row.id !== id && row.target.providerId === "browser")
                .sort((a, b) => (b.browserUseOrder || 0) - (a.browserUseOrder || 0))[0]
        return command(id, "close", {nextTabId: next ? next.id : ""})
    }
    function selectAfterClose(id) {
        if (ready && !sessions.activeId && entries[id] && !entries[id].closePending) activate(id)
    }
    function answerClose(id, attempt, leave) {
        var entry = entries[id]
        return entry && !entry.retiring ? entry.closeController.answer(attempt, leave) : false
    }
    function savePlacement(entry) {
        if (!entry.savedPlacement) entry.savedPlacement = {parent: entry.parent,
            x: entry.x, y: entry.y, width: entry.width, height: entry.height,
            focused: entry.browser && entry.browser.activeFocus, fill: entry.anchors.fill}
    }
    function disposeHost(entry) {
        var host = entry.hostWindow, full = entry.fullSizeHost
        if (host && inspector && inspector.sourcePage === entry.browser) closeInspector()
        entry.hostWindow = null; entry.fullSizeHost = null
        entry.desktopLease = null
        if (host && !host.retiring) host.release(entry.sessionId)
        if (full) {
            full.destroy()
        }
    }
    // A site window is a presentation of a normal regular tab, with a
    // launch address from a saved bookmark. There is no second cookie jar.
    function openSiteWindow(url, generation, owner) {
        const source = owner === undefined ? activeEntry : owner
        if (!ready || generation !== accountStore.browserGeneration || !source
                || entries[source.sessionId] !== source || source.retiring || source.closePending || source.closeConsent
                || source.descriptor.privateBrowsing || source.descriptor.providerId !== "browser") return ""
        const window = source.hostWindow
        if (window ? window.entry !== source || !window.live() || window.closingTabs
                   : source !== activeEntry || closeQueue.busy || embeddedConsent) return ""
        const app = accountStore.browserSiteWindow(generation, url)
        if (!app.url || !app.origin) return ""
        for (const id of Object.keys(entries)) {
            const existing = entries[id]
            if (existing?.hostWindow?.siteApp?.url === app.url && existing.workspace === source.workspace
                    && !existing.closePending && !existing.retiring && existing.hostWindow.live()) {
                return moveToDesktop(id) ? id : ""
            }
        }
        const id = openWebTab(false, false, app.startUrl || app.url, source.workspace)
        if (!id) return ""
        if (!moveToDesktop(id, null, false, null, "", false, app)) {
            activate(id)
            message(id, "Could not create a site window. Opened a tab instead.")
        }
        return id
    }
    // An explicit link preview is a real tab. Moving it later retains its
    // document, history, profile and close checks without loading it twice.
    function previewLink(source, url) {
        if (!currentCommandSource(source) || !source.browser.canOpenTabWindow || !canMoveTab(source)
                || !url || !policy.allowsNavigation(url)) return ""
        const owner = source.hostWindow?.presentationId || "embedded"
        const id = openWebTab(!!source.descriptor.privateBrowsing, false, url, source.workspace)
        const entry = entries[id]
        if (!entry || !entry.browser) return ""
        if (!createDesktopWindow(entry, null, false, source.browser.Window.window,
                source.browser.Screen.name, false, null, owner)) {
            activate(id)
            message(id, "Could not preview the link. Opened a tab instead.")
        }
        return id
    }
    function keepPreview(lease) {
        if (!hostLeaseCurrent(lease)) return false
        const window = entries[lease.spaceId]?.hostWindow
        if (!window?.previewing || window.sessionId !== lease.spaceId || !window.canSwitch) return false
        const owner = window.previewSource
        if (owner !== "embedded") {
            const target = otherWindows(lease.spaceId).find(row => row.hostId === owner)
            if (target) return moveToWindow(lease, target)
            // An open window with a modal or close in progress is not a
            // reason to silently send the page to a different window.
            if (Object.keys(entries).some(id => entries[id].hostWindow?.presentationId === owner)) return false
        }
        return !embeddedConsent && !closeQueue.busy && returnTab(lease)
    }
    function openDesktopTab(privateMode, initialUrl, workspace) {
        const id = openWebTab(!!privateMode, false, initialUrl, workspace)
        const entry = id ? entries[id] : null
        if (!entry) return ""
        if (moveToDesktop(id)) {
            const window = entry.hostWindow
            Qt.callLater(function() {
                if (!initialUrl && window && window.live()) window.editAddress(false)
            })
        } else {
            // A host that cannot be allocated must leave a reachable tab.
            activate(id)
            message(id, "Could not create a window. Opened a tab instead.")
        }
        return id
    }
    function canMoveTab(entry) {
        if (!entry || !ready || entry.retiring || !entry.browser || entry.browser.fullScreenActive
                || !entry.closeController.canTransfer() || entry.adoptionState === "pending") return false
        const window = entry.hostWindow
        return window ? window.tabbed && window.canSwitch : !embeddedConsent && !closeQueue.busy
    }
    function otherWindows(id) {
        const source = entries[id]
        if (!canMoveTab(source) || source.descriptor.providerId !== "browser" || source.fullSizeHost) return []
        const result = []
        for (const row of sessions.browsers()) {
            const item = entries[row.id]
            const window = item?.hostWindow
            if (!window || window === source.hostWindow || window.sessionId !== row.id || !window.canSwitch
                    || !window.visible || item.workspace !== source.workspace
                    || item.browser.profile !== source.browser.profile) continue
            result.push({hostId: window.presentationId, id: row.id, title: row.title || row.target.url || "New tab"})
        }
        return result
    }
    function tabLanding(id, position) {
        const source = entries[id]
        if (!canMoveTab(source) || source.descriptor.providerId !== "browser" || source.fullSizeHost) return null
        function hit(strip) {
            if (!strip || !strip.visible || !strip.enabled || strip.editing
                    || !policy.windowAtPoint(strip.Window.window, position)) return false
            const local = strip.mapFromGlobal(position.x, position.y)
            return local.x >= 0 && local.y >= 0 && local.x < strip.width && local.y < strip.height
        }
        if (source.hostWindow && activeEntry && !activeEntry.hostWindow && !activeEntry.fullSizeHost
                && !embeddedConsent && !closeQueue.busy && displayed && !suppressed
                && activeBrowser?.visible && activeBrowser.profile === source.browser.profile
                && activeEntry.workspace === source.workspace && hit(embeddedTabStrip))
            return {hostId: "embedded", id: activeEntry.sessionId, strip: embeddedTabStrip}
        for (const candidate of otherWindows(id)) {
            const strip = entries[candidate.id].hostWindow.tabStrip
            if (hit(strip)) return Object.assign(candidate, {strip})
        }
        return null
    }
    function finishTabDrop(lease, destination, position) {
        if (!hostLeaseCurrent(lease) || !destination) return false
        // Re-hit-test after the gesture. Never redirect a drop if a window
        // moved, was covered or selected another tab before the release.
        const now = tabLanding(lease.spaceId, position)
        if (!now || now.hostId !== destination.hostId || now.id !== destination.id) return false
        return now.hostId === "embedded" ? returnTab(lease) : moveToWindow(lease, now)
    }
    function moveToWindow(lease, destination) {
        // Re-evaluate the destination when the action is triggered. A window
        // that closed or changed its selected page can't silently be replaced.
        if (!hostLeaseCurrent(lease) || !destination) return false
        const id = lease.spaceId
        if (!otherWindows(id).some(row => row.id === destination.id && row.hostId === destination.hostId))
            return false
        const entry = entries[id]
        const host = entries[destination.id].hostWindow
        if (!placeOnDesktop(entry, host)) return false
        host.selectTab(id, true)
        finishDesktopMove(entry)
        return true
    }
    function returnTab(lease) {
        if (!hostLeaseCurrent(lease)) return false
        const entry = entries[lease.spaceId]
        return !!(entry.hostWindow && canMoveTab(entry) && returnToEmbedded(entry.sessionId) && activate(entry.sessionId))
    }
    function floatTab(id, videoKey) {
        const page = entries[id]?.browser
        if (!page) return false
        const target = videoKey ? {key:videoKey, epoch:page.javascriptEpoch,
            width:page.width, height:page.height, url:String(page.url)} : null
        if (!detachTab(id, true)) return false
        if (target) entries[id]?.hostWindow?.focusVideo(target)
        return true
    }
    function detachTab(id, floating, geometry) {
        const entry = entries[id]
        if (!canMoveTab(entry)) return false
        if (entry.hostWindow && entry.hostWindow.tabCount < 2 && !floating) return false
        if (!createDesktopWindow(entry, geometry, false, null, "", !!floating)) return false
        finishDesktopMove(entry)
        return true
    }
    function finishDesktopMove(entry) {
        const id = entry.sessionId
        if (sessions.activeId === id) {
            const mode = !!entry.descriptor.privateBrowsing
            const next = sessions.browsers().find(row => row.id !== id && !!row.target.privateBrowsing === mode
                && (row.target.workspace || "") === entry.workspace
                && entries[row.id] && !entries[row.id].hostWindow && !entries[row.id].closePending)
            if (next) activate(next.id)
            else openWebTab(mode, true)
        }
        const window = entry.hostWindow
        Qt.callLater(function() {
            if (!window || !window.live() || window.sessionId !== id) return
            if (window.visibility === Window.Minimized) window.showNormal()
            window.raise()
            window.requestActivate()
        })
    }
    function presentTab(id) {
        const entry = entries[id]
        if (!entry || !entry.hostWindow) return activate(id)
        return moveToDesktop(id)
    }
    function placeOnDesktop(entry, host) {
        const previous = entry.hostWindow
        const identity = sessions.setBrowserHost(sessions.browserIdentity(entry.sessionId), host.presentationId)
        if (!identity.spaceId) return false
        entry.closeController.hostTransferred(identity)
        entry.desktopLease = Object.assign({}, identity)
        if (split.containsId(entry.sessionId)) split.end()
        if (entry.browser) entry.browser.pageTools.closeFind(false)
        savePlacement(entry)
        entry.hostWindow = host
        entry.parent = host.viewport
        entry.anchors.fill = host.viewport
        if (previous) previous.release(entry.sessionId)
        ++presentationRevision
        return true
    }
    function joinDesktop(id, host, foreground) {
        const entry = entries[id]
        if (!entry || entry.retiring || entry.hostWindow || entry.fullSizeHost
                || !entry.closeController.canTransfer() || entry.descriptor.providerId !== "browser"
                || !host?.tabbed || !host.live() || host.deck !== deck || host.closingTabs
                || entry.workspace !== host.entry.workspace
                || !!entry.descriptor.privateBrowsing !== host.privateMode
                || (foreground && !host.canSwitch)) return false
        if (entry.deferred) {
            if (foreground || host.privateMode || host.page.profile !== sharedProfile) return false
        } else if (!entry.browser || entry.browser.profile !== host.page.profile) return false
        if (!placeOnDesktop(entry, host)) return false
        return !foreground || host.selectTab(id)
    }
    function moveToDesktop(id, geometry, dialogWindow, originatingWindow, originatingScreenName, floating, siteApp) {
        var entry = entries[id]
        if (!entry || entry.retiring || !entry.closeController.canTransfer()) return false
        if (entry.hostWindow) {
            if (!entry.hostWindow.selectTab(id)) return false
            if (entry.hostWindow.visibility === Window.Minimized) entry.hostWindow.showNormal()
            else entry.hostWindow.show()
            entry.hostWindow.raise()
            entry.hostWindow.requestActivate()
            return true
        }
        return !!entry.browser && createDesktopWindow(entry, geometry, dialogWindow, originatingWindow, originatingScreenName, floating, siteApp)
    }
    function createDesktopWindow(entry, geometry, dialogWindow, originatingWindow, originatingScreenName, floating, siteApp, previewSource) {
        const id = entry.sessionId
        if (entry.fullSizeHost && !restoreSession(id)) return false
        var host = desktopHostFactory.createObject(deck, {deck: deck, sessionId: id,
            presentationId: "desktop:" + (++hostSerial),
            siteApp: siteApp || ({}),
            previewSource: previewSource || "",
            dialogWindow: !!dialogWindow, floating: !!floating && !dialogWindow})
        if (!host) return false
        var origin = originatingWindow || entry.browser.Window.window
        if (origin && origin.screen) host.screen = origin.screen
        else {
            // QQuickView/plain QQuickWindow lacks QML Window.screen. Resolve
            // its attached Screen against the public application screen list.
            var screenName = originatingScreenName || entry.browser.Screen.name
            for (var screen of Qt.application.screens) {
                if (screen.name === screenName) { host.screen = screen; break }
            }
        }
        // Copy the value type while the original stack-backed Qt request lives.
        var rect = geometry ? Qt.rect(Number(geometry.x), Number(geometry.y),
            Number(geometry.width), Number(geometry.height)) : Qt.rect(100, 100, 900, 700)
        if (host.floating) {
            const area = policy.windowWorkArea(host)
            rect = Qt.rect(area.x + area.width - 544, area.y + area.height - 364, 520, 340)
        } else if (previewSource) {
            const area = policy.windowWorkArea(host)
            const w = Math.min(820, Math.round(area.width * 0.72))
            const h = Math.min(840, Math.round(area.height * 0.8))
            rect = Qt.rect(area.x + (area.width - w) / 2, area.y + (area.height - h) / 2, w, h)
        }
        if (!host.applyGeometry(rect)) { host.destroy(); return false }
        if (!placeOnDesktop(entry, host)) { host.destroy(); return false }
        if (host.tabbed) sessions.noteDesktopTabUse(sessions.browserIdentity(id))
        host.show()
        // Frames become measurable after native exposure; apply the same clamp
        // again with actual screen/frame data, without changing page ownership.
        Qt.callLater(function() {
            if (host && deck.entries[id] === entry && entry.hostWindow === host
                && !host.retiring && deck.hostLeaseCurrent(host.lease)) host.applyGeometry(rect)
        })
        host.requestActivate()
        entry.browser.forceActiveFocus()
        return true
    }
    function maximizeSession(id, surface) {
        var entry = entries[id]
        if (!entry || !entry.browser || entry.retiring || !entry.closeController.canTransfer() || entry.hostWindow
            || !surface || surface.Window.window !== deck.Window.window) return false
        if (entry.fullSizeHost) return true
        var host = fullSizeHostFactory.createObject(deck, {parent: surface, deck: deck, sessionId: id})
        if (!host) return false
        var identity = sessions.setBrowserHost(sessions.browserIdentity(id), "app-fullsize:" + (++hostSerial))
        if (!identity.spaceId) { host.destroy(); return false }
        entry.closeController.hostTransferred(identity)
        host.lease = Object.assign({}, identity)
        savePlacement(entry)
        entry.fullSizeHost = host
        surface.visible = Qt.binding(function() {
            return deck.displayed && !deck.suppressed && !!deck.activeEntry
                && !!deck.activeEntry.fullSizeHost && deck.activeEntry.fullSizeHost.parent === surface
        })
        entry.parent = host.viewport
        entry.anchors.fill = host.viewport
        entry.browser.forceActiveFocus()
        ++presentationRevision
        return true
    }
    function returnToEmbedded(id) {
        var entry = entries[id]
        if (!entry || entry.retiring || !entry.closeController.canTransfer() || entry.restoring || !entry.savedPlacement) return false
        // Capture and guard BEFORE the synchronous native changed signal can
        // re-enter selectActive while switching from maximized A to neighbor B.
        var saved = entry.savedPlacement
        entry.restoring = true
        var identity = sessions.setBrowserHost(sessions.browserIdentity(id), "embedded")
        if (!identity.spaceId) { entry.restoring = false; return false }
        entry.closeController.hostTransferred(identity)
        entry.savedPlacement = null
        if (entry.browser) entry.browser.pageTools.closeFind(false)
        entry.anchors.fill = null
        entry.parent = saved.parent
        entry.x = saved.x; entry.y = saved.y
        entry.width = saved.width; entry.height = saved.height
        entry.anchors.fill = saved.fill
        disposeHost(entry)
        entry.restoring = false
        if (saved.focused && entry.browser && sessions.activeId === id && displayed && !suppressed)
            entry.browser.forceActiveFocus()
        ++presentationRevision
        return true
    }
    function restoreSession(id) {
        var entry = entries[id]
        return entry && entry.fullSizeHost ? returnToEmbedded(id) : false
    }
    function restoreInactiveMax(id) {
        var entry = entries[id]
        if (entry && entry.fullSizeHost && !entry.restoring && !entry.retiring
            && sessions.activeId !== id && entry.closeController.canTransfer()) restoreSession(id)
    }
    function toggleAppMax(id) {
        var entry = entries[id]
        if (!entry || entry.retiring || entry.hostWindow) return false
        return entry.fullSizeHost ? restoreSession(id) : maximizeSession(id, fullSizeSurface)
    }
    Component { id: desktopHostFactory; FeriaDesktopHost {} }
    Component { id: fullSizeHostFactory; FeriaFullSizeHost {} }
    function openWindow(sourceId, request) {
        var source = entries[sourceId]
        if (!source || source.retiring || !source.browser || !ready || !request.userInitiated) return
        if (source.hostWindow && (source.hostWindow.closingTabs || source.hostWindow.sessionId !== sourceId)) return
        var admission = source.browser.windowAdmission
        if (!admission || admission.consumed || admission.request !== request
            || admission.profile !== source.browser.profile || admission.sessionId !== sourceId
            || admission.documentGeneration !== source.browser.navigationGeneration) return
        admission.consumed = true // before any canonical allocation or host creation
        var sourceIdentity = sessions.browserIdentity(sourceId)
        var nativeDestination = request.destination === WebEngineNewWindowRequest.InNewWindow
            || request.destination === WebEngineNewWindowRequest.InNewDialog
        if (!nativeDestination && request.destination !== WebEngineNewWindowRequest.InNewTab
            && request.destination !== WebEngineNewWindowRequest.InNewBackgroundTab) return
        var originProfile = source.browser.profile
        var originRoot = policy.storageRoot
        var destination = String(request.requestedUrl || "about:blank")
        if (!policy.allowsNavigation(destination)) return
        var descriptor = Object.assign({}, source.descriptor)
        descriptor.workspace = source.workspace
        descriptor.url = "about:blank"
        delete descriptor.pinned
        descriptor.title = "New tab"
        // An empty initial URL avoids queueing script callbacks on a temporary
        // blank WebContents that openIn() will replace immediately.
        descriptor.adoptWindowRequest = true
        delete descriptor.restoreId
        delete descriptor.position; delete descriptor.locator; delete descriptor.titleId
        // A standalone window has its own keyboard focus. Keep the opener
        // available in the app while the new window adopts its WebContents.
        var foreground = request.destination !== WebEngineNewWindowRequest.InNewBackgroundTab
            && !(nativeDestination && source.descriptor.providerId === "browser")
        const sameWindow = !nativeDestination && source.hostWindow?.tabbed ? source.hostWindow : null
        var id = sessions.openBrowser(descriptor, true, false, foreground && !sameWindow)
        var entry = entries[id]
        // Adopt the original request synchronously: preserving opener/form/SSO
        // state requires openIn(), rather than reopening just its URL.
        if (ready && policy.storageRoot === originRoot && entries[sourceId] === source
            && source.closeController.identityMatches(sourceIdentity)
            && entry && entry.browser && entry.browser.profile === originProfile) {
            // Allocate the disposable native host before accepting the original
            // request; failed presentation rolls back the canonical placeholder.
            if ((nativeDestination && !moveToDesktop(id, request.requestedGeometry,
                    request.destination === WebEngineNewWindowRequest.InNewDialog, source.browser.Window.window, source.browser.Screen.name))
                    || (sameWindow && !joinDesktop(id, sameWindow, foreground))) {
                sessions.close(id)
                message(sourceId, "Could not create the requested window")
                return
            }
            // Track the actual creation-view dependency, not QObject ownership.
            // New scoped close routes block its retirement until children die.
            // No hidden opener shell/lease workaround is enabled here.
            if (!policy.independentAdoptionAvailable(entry.browser)) {
                entry.creationEntry = source
                ++source.liveAdoptedChildren
            }
            entry.beginAdoption()
            request.openIn(entry.browser)
            entry.browser.adoptingWindowRequest = false
            // openIn is void. Only subsequent real view events mark observation;
            // an unobserved placeholder is rolled back, never timed into success.
        }
        else { if (id) sessions.close(id); message(sourceId, "Could not open the new tab") }
    }
    // Recreate only the tabbed hosts in the current, eligible startup
    // snapshot. If a host can't open, keep those tabs in the main browser.
    function restoreDesktopWindows(windows, generation) {
        for (const rows of windows.values()) {
            if (!ready || generation !== accountStore.browserGeneration) return
            const front = rows.find(row => row.selected) || rows[0]
            const entry = entries[front.id]
            if (!entry || rows.some(row => entries[row.id]?.workspace !== entry.workspace)) continue
            if (entry.deferred) entry.createInitialView()
            const rect = front.rect
            const placement = rect ? Qt.rect(rect[0], rect[1], rect[2], rect[3]) : null
            if (!moveToDesktop(front.id, placement)) continue
            for (const row of rows)
                if (row !== front) joinDesktop(row.id, entry.hostWindow, false)
        }
    }
    function restoreTabs(provider, startup) {
        if (!ready || !captureRestoreSource() || closeQueue.busy || embeddedConsent) return false
        provider = provider || (activeEntry ? activeEntry.descriptor.providerId : "")
        var saved = restoreSource.filter(function(row) { return !provider || row.providerId === provider })
        const generation = accountStore.browserGeneration
        if (startup) {
            if (generation !== startupGeneration || provider !== "browser") return false
            // Offers can include older failed pages. Open only the matching
            // recent snapshot, in its own order, and consume this attempt once.
            const byId = new Map(saved.filter(row => row.resumeOnOpen === true).map(row => [row.restoreId, row]))
            saved = startupIds.map(id => byId.get(id)).filter(row => row && policy.canReloadAutomatically(row.url))
            startupIds = []
        }
        var existing = sessions.browsers().slice()
        var used = ({})
        var last = ""
        let selected = ""
        const windows = new Map()
        for (var descriptor of saved) {
            if (!ready || generation !== accountStore.browserGeneration) return false
            var candidates = existing.filter(function(record) {
                return !used[record.id] && !record.target.privateBrowsing
                    && record.target.providerId === descriptor.providerId
            })
            var match = candidates.find(function(record) { return record.target.restoreId === descriptor.restoreId })
                || candidates.find(record => !record.target.restoreId && record.target.url === descriptor.url
                                   && (record.target.workspace || "") === (descriptor.workspace || ""))
            const target = Object.assign({}, descriptor)
            delete target.resumeOnOpen
            delete target.selected
            delete target.restoreWindow
            delete target.windowSelected
            delete target.windowRect
            if (provider === "browser") target.deferUntilSelected = true
            var id = match ? match.id : sessions.openBrowser(target, true, false, false)
            var entry = entries[id]
            if (!entry || entry.closePending || entry.retiring || (!entry.browser && !entry.deferred)) continue
            last = id; used[id] = true
            if (descriptor.selected) selected = id
            if (startup && !match && descriptor.restoreWindow) {
                const group = descriptor.restoreWindow
                if (!windows.has(group)) windows.set(group, [])
                windows.get(group).push({id, selected: descriptor.windowSelected, rect: descriptor.windowRect})
            }
            entry.restoreOfferId = descriptor.restoreId
            if (entry.mainLoadSucceeded) completeRestore(entry)
            else if (match && entry.browser && !entry.browser.loading) reload(id)
        }
        if (!last) return false
        if (windows.size) {
            restoreDesktopWindows(windows, generation)
            if (!ready || generation !== accountStore.browserGeneration) return false
            const preferredWindow = entries[selected || last]?.hostWindow
            if (preferredWindow) {
                // No main-window selection survived. Prefer another available
                // embedded tab, otherwise bring its restored window forward.
                const main = Object.keys(used).find(id => entries[id] && !entries[id].hostWindow)
                if (!main) return presentTab(preferredWindow.sessionId)
                selected = main
            }
        }
        sessions.switchTo(selected || last)
        return sessions.activeId === (selected || last)
    }
    function reopenClosedSpace(provider, recordId, window) {
        const host = window?.tabbed && provider === "browser" ? window : null
        if (!ready || !provider || (host ? !host.live() || host.privateMode || host.closingTabs
                : !!activeEntry?.descriptor.privateBrowsing)) return ""
        const id = recreateClosedPage(provider, recordId, host, !host)
        return presentNewTab(id, host, true)
    }
    function recreateClosedPage(provider, recordId, host, activatePage) {
        const record = sessions.prepareBrowserReopen(provider, recordId || "")
        if (!record.recordId || !record.descriptor || !policy.allowsNavigation(record.descriptor.url)) return ""
        const descriptor = host ? Object.assign({}, record.descriptor, {workspace:host.entry.workspace}) : record.descriptor
        var id = sessions.openBrowser(descriptor, true, false, activatePage)
        var entry = entries[id]
        if (!entry || !entry.browser) {
            if (id) sessions.close(id)
            message("", "Could not create the reopened space. Its closed record is still available.")
            return ""
        }
        entry.reopenRecordId = record.recordId
        // Loader/DOM readiness is not a successful reconstruction. Only the
        // wrapper's actual main-document success event commits this record.
        return id
    }
    function closedWindowPages(group) {
        if (!ready || !group) return []
        return sessions.closedBrowserRecords("browser").filter(row =>
            row.windowGroup === group && (row.descriptor.url === "about:blank" || policy.canReloadAutomatically(row.descriptor.url))
            && !!sessions.prepareBrowserReopen("browser", row.recordId).recordId)
            .sort((a, b) => a.windowIndex - b.windowIndex)
    }
    function restoreClosedWindow(group, sourceWindow) {
        if (!ready || (sourceWindow ? !sourceWindow.tabbed || sourceWindow.privateMode
                || !sourceWindow.live() || sourceWindow.closingTabs : !activeEntry
                || activeEntry.descriptor.privateBrowsing || activeEntry.descriptor.providerId !== "browser")) return ""
        const rows = closedWindowPages(group)
        if (rows.length < 2) return ""
        let host = null
        let selected = ""
        for (const row of rows) {
            const id = recreateClosedPage("browser", row.recordId, null, false)
            if (!id) continue
            if (host ? !joinDesktop(id, host, false) : !moveToDesktop(id)) {
                // Only the new, uncommitted placeholder can be removed here.
                // A host failure must leave its original closed record intact.
                sessions.close(id)
                if (!host) break
                continue
            }
            host = entries[id].hostWindow
            if (row.windowSelected) selected = id
        }
        if (!host) return ""
        if (selected) host.selectTab(selected)
        return host.sessionId
    }
    function restoreClosedTab(window) {
        const provider = window ? "browser" : activeEntry?.descriptor.providerId
        if (!ready || !provider || (window ? window.privateMode : activeEntry.descriptor.privateBrowsing)) return ""
        const latest = sessions.prepareBrowserReopen(provider, "")
        if (latest.windowGroup && closedWindowPages(latest.windowGroup).length > 1)
            return restoreClosedWindow(latest.windowGroup, window)
        return latest.recordId ? reopenClosedSpace(provider, latest.recordId, window) : ""
    }
    function launchBrowser(fromWorld) {
        if (!ready || closeQueue.busy || embeddedConsent) return false
        const prefs = accountStore.browserPreferences || {}
        const option = prefs.browserStartup || "blank"
        if (fromWorld || option === "continue") {
            // Switching worlds parks the main browser. The startup preference
            // applies only when there is no regular tab left in that browser.
            const running = sessions.browsers().filter(row => row.target.providerId === "browser"
                && !row.target.privateBrowsing && entries[row.id] && !entries[row.id].closePending
                && !entries[row.id].retiring && (!fromWorld || !entries[row.id].hostWindow))
            if (running.length) {
                running.sort((a,b) => (b.browserUseOrder || 0) - (a.browserUseOrder || 0))
                return presentTab(running[0].id)
            }
        }
        if (option === "continue") {
            if (restoreTabs("browser", true)) return true
        } else if (option === "home" && prefs.homePage && policy.canReloadAutomatically(prefs.homePage)) {
            return !!openWebTab(false, true, prefs.homePage)
        } else if (option.startsWith("group:")) {
            const group = accountStore.savedBrowserGroups.find(row => row.id === option.slice(6))
            if (group) return openPageGroup(group.name, group.tabs, accountStore.browserGeneration, true)
        }
        return !!openWebTab(false, true)
    }

    Component { id: profileFactory; FeriaBrowserProfile {} }
    function ensureProfile(privateMode) {
        if (!ready || (privateMode && privateProfileRetiring)) return false
        if (privateMode ? privateOwner : regularOwner) return true
        const owner = profileFactory.createObject(deck, {
            deck: deck, accountRoot: policy.storageRoot, privateMode: privateMode
        })
        if (!owner) return false
        if (!owner.initialize()) {
            owner.destroy()
            return false
        }
        if (privateMode) privateOwner = owner
        else regularOwner = owner
        return true
    }
    function selectActive(activate) {
        var next = entries[sessions.activeId] || null
        if (next && next.deferred && ready) next.createInitialView()
        if (inspector && (!next || inspector.sourcePage !== next.browser)
                && !entries[inspector.sourcePage?.accountSessionId]?.hostWindow) closeInspector()
        var selectionChanged = activeEntry !== next
        if (activeEntry && activeEntry !== next && activeEntry.fullSizeHost
            && activeEntry.closeController.canTransfer() && !activeEntry.restoring)
            restoreSession(activeEntry.sessionId)
        activeEntry = next
        if (!activate && !selectionChanged) return
        if (activeEntry && activeEntry.hostWindow) {
            activeEntry.hostWindow.selectTab(activeEntry.sessionId)
            if (activeEntry.hostWindow.visibility === Window.Minimized) activeEntry.hostWindow.showNormal()
            else activeEntry.hostWindow.show()
            activeEntry.hostWindow.raise()
            activeEntry.hostWindow.requestActivate()
        } else if (activeEntry && deck.Window.window) {
            deck.Window.window.requestActivate()
        }
    }
    function releasePrivateProfile() {
        if (quiescing || !privateProfileRetiring || !privateProfile) return
        if (policy.runtimeViewsForProfile(privateProfile) > 0) return
        privateDownloads.cancelActive()
        if (!runtime.profileReleasable(privateProfile)) return
        var old = privateOwner
        privateOwner = null
        old.destroy()
    }
    function syncSessions() {
        if (syncing) { syncAgain = true; return }
        syncing = true
        var live = ({})
        var records = sessions.browsers()
        if (privateProfile && !records.some(function(r) { return r.target.privateBrowsing })) {
            privateProfileRetiring = true
            Qt.callLater(releasePrivateProfile)
        }
        for (var record of records) live[record.id] = record
        for (var id of Object.keys(entries)) {
            if (live[id] && !quiescing) continue
            var previous = entries[id]
            if (!quiescing) {
                const owner = previous.descriptor.privateBrowsing ? privateOwner : regularOwner
                if (owner?.soundOwner === id) owner.soundOwner = ""
            }
            if (split.containsId(id)) split.end()
            delete entries[id]
            if (accountStore) accountStore.endSessionVisit(id)
            if (quiescing) pendingRetirements = pendingRetirements.concat([previous])
            else previous.retire() // inherited direct-teardown input hazard is documented
        }
        if (ready) {
            // An existing failed tab retries only on explicit recovery.
            if (!sharedProfile && records.some(r => !r.target.privateBrowsing && !entries[r.id]))
                ensureProfile(false)
            if (!privateProfile && records.some(r => r.target.privateBrowsing && !entries[r.id]?.creationSuspended))
                ensureProfile(true)
            for (var current of records) {
                if (entries[current.id]) {
                    // Keep the engine's creation descriptor stable. Only the
                    // presentation label follows a move in SessionStore.
                    entries[current.id].workspace = current.target.workspace || ""
                    continue
                }
                var descriptor = Object.assign({}, current.target)
                var adopting = descriptor.adoptWindowRequest === true
                delete descriptor.adoptWindowRequest
                const deferred = !adopting && descriptor.providerId === "browser"
                    && descriptor.deferUntilSelected === true && current.id !== sessions.activeId
                delete descriptor.deferUntilSelected
                var entry = sessionFactory.createObject(deck, {
                    sessionId: current.id, descriptor: descriptor, workspace: descriptor.workspace || "",
                    initialWindowRequest: adopting, deferred: deferred
                })
                if (entry) entries[current.id] = entry
            }
        }
        ++presentationRevision
        selectActive()
        syncing = false
        if (syncAgain) { syncAgain = false; Qt.callLater(syncSessions) }
        if (quiescing) { Qt.callLater(drainRetirements); Qt.callLater(advanceQuiescence) }
    }
    function drainRetirements() {
        var waiting = []
        for (var entry of pendingRetirements) {
            if (!entry) continue
            if (entry.liveAdoptedChildren === 0) entry.retire()
            else waiting.push(entry)
        }
        pendingRetirements = waiting
    }
    function startQuiescence(forCleanup) {
        closeInspector()
        quiescing = true
        split.end()
        snapshotTimer.stop()
        regularDownloads.cancelActive()
        privateDownloads.cancelActive()
        closeDeadline.restart()
        holdForCleanup = forCleanup
        cleanupNotified = false
        sessions.closeBrowserSessions()
        syncSessions()
        advanceQuiescence()
    }
    function finishCleanup() {
        holdForCleanup = false
        advanceQuiescence()
    }
    function advanceQuiescence() {
        if (!quiescing || policy.runtimeViewCount > 0) return
        // Views are gone; a profile still goes only once nothing admitted
        // against it is outstanding.
        if ((sharedProfile && !runtime.profileReleasable(sharedProfile))
            || (privateProfile && !runtime.profileReleasable(privateProfile))) return
        if (regularOwner) {
            const regular = regularOwner
            regularOwner = null
            regular.destroy()
            return
        }
        if (privateOwner) {
            const privateContext = privateOwner
            privateOwner = null
            privateContext.destroy()
            return
        }
        if (policy.runtimeProfileCount > 0) return
        closeDeadline.stop()
        if (holdForCleanup) {
            if (!cleanupNotified) { cleanupNotified = true; quiesced() }
        } else {
            quiescing = false
            syncSessions()
        }
    }
    function navigateSession(id, url, position, locator, context) {
        return command(id, "navigate", {url: String(url), position: position || 0,
            locator: locator || null, context: context || null})
    }
    function engineNavigate(id, url, position, locator, context) {
        var entry = entries[id]
        if (!entry || !policy.allowsNavigation(url) || quiescing) return false
        if (!entry.browser) {
            entry.pendingNavigation = { url: url, position: position || 0, locator: locator || null, context: context }
            return true
        }
        if (entry.closePending) {
            entry.pendingNavigation = {url: url, position: position || 0, locator: locator || null, context: context}
            if (entry.closeController.cancelForNavigation()) return true
            entry.pendingNavigation = null
            return false
        }
        if (!entry.closeController.prepareNavigation()) return false
        entry.pendingNavigation = null
        entry.browser.wakePage()
        if (context) entry.visitContext = context
        entry.token = accountStore.beginSessionVisit(id, {
            pk: entry.descriptor.providerId, resumePending: position > 0,
            privateBrowsing: entry.descriptor.privateBrowsing === true,
            title: entry.visitContext.title || "", cover: entry.visitContext.cover || ""
        })
        entry.browser.accountVisitToken = entry.token
        entry.browser.cancelMediaResume(true)
        entry.browser.resumePosition = position || 0
        entry.browser.resumeLocator = locator || null
        // This path accepts a native navigation command. Page scripts and
        // redirects stay inside WebEngine and cannot use it to rearm.
        entry.browser.downloadAvailable = true
        entry.browser.sourceUrl = url
        entry.browser.url = url
        return true
    }
    function savePlace() {
        if (!activeEntry || !activeBrowser) return false
        return accountStore.saveSessionReadingPlace(activeEntry.sessionId, activeEntry.token,
                                                     String(activeBrowser.url), activeBrowser.title)
    }
    Connections {
        target: deck.sessions
        function onChanged() { deck.syncSessions(); deck.scheduleSnapshot(); closeQueue.schedule("") }
        function onActiveChangedProp() { deck.selectActive(true) }
    }
    Connections {
        target: deck.accountStore
        ignoreUnknownSignals: true
        function onBrowserPreferencesChanged() {
            deck.regularOwner?.configure()
            deck.privateOwner?.configure()
        }
        function onBrowserSitesChanged() { deck.regularOwner?.configureFilter() }
        function onBrowserDataRemoved() {
            if (deck.sharedProfile && deck.policy?.clearBlockedSites)
                deck.policy.clearBlockedSites(deck.sharedProfile)
        }
        function onProfileChanged() {
            deck.serviceOptions.temporary = ({})
            snapshotTimer.stop()
            deck.startupIds = []
            deck.startupGeneration = -1
            deck.captureRestoreSource()
        }
    }
    Connections {
        target: deck.policy?.reviewHostList ? deck.policy : null
        function onHostListChanged() {
            deck.regularOwner?.configureFilter()
            deck.privateOwner?.configureFilter()
        }
    }
    Connections {
        target: deck.policy
        function onStorageRootChanged() { deck.startQuiescence(false) }
        function onRuntimeViewCountChanged() {
            Qt.callLater(deck.advanceQuiescence)
            Qt.callLater(deck.releasePrivateProfile)
        }
        function onRuntimeProfileCountChanged() {
            if (deck.privateProfileRetiring && !deck.privateProfile) {
                deck.privateProfileRetiring = false
                Qt.callLater(deck.syncSessions)
            }
            Qt.callLater(deck.advanceQuiescence)
        }
    }
    function initializeRuntime() {
        if (!ready || !runtime) return
        if (!runtime.attach(deck, sessions)) {
            console.warn("Feria: another engine adapter already owns the browser runtime")
            return
        }
        if (consentSurface && !consentPresentation) attachConsentSurface(consentSurface)
        captureRestoreSource()
        syncSessions()
    }
    onReadyChanged: if (ready) initializeRuntime()
    Component.onCompleted: { initializeRuntime() }
    Component.onDestruction: {
        if (ready) persistTabs()
        if (accountStore) for (var id of Object.keys(entries)) accountStore.endSessionVisit(id)
    }

    Component {
        id: sessionFactory
        Item {
            id: entry
            required property string sessionId
            readonly property var ownerDeck: deck
            required property var descriptor
            property string workspace: ""
            property bool initialWindowRequest: false
            property bool deferred: false
            // Qt WebEngine is Feria's only engine. Spaces saved under the
            // retired "webview2" engine open here like any other space.
            property var visitContext: descriptor.visitContext || ({ title: descriptor.title || "", cover: "" })
            property string token: ""
            property bool retiring: false
            readonly property bool immersive: fullSizeHost !== null
            property var hostWindow: null
            property var desktopLease: null
            property var fullSizeHost: null
            property var savedPlacement: null
            property bool restoring: false
            property var creationEntry: null
            property int liveAdoptedChildren: 0
            onLiveAdoptedChildrenChanged: if (hostWindow) hostWindow.closeQueue.schedule("")
            property string adoptionState: "none"
            property real adoptionWork: 0
            function beginAdoption() {
                adoptionState = "pending"
                // Bound to this placeholder's page: only it can observe the adoption.
                adoptionWork = deck.runtime.admitWork(browser, "adoption")
                adoptionDeadline.restart()
            }
            function observeAdoption() {
                if (adoptionState !== "pending" || !deck.runtime.redeemWork(adoptionWork)) return
                adoptionState = "observed"
                adoptionDeadline.stop()
            }
            Timer {
                id: adoptionDeadline
                interval: 10000
                onTriggered: {
                    if (entry.adoptionState !== "pending" || deck.entries[entry.sessionId] !== entry) return
                    entry.adoptionState = "unobserved-failed"
                    deck.runtime.releaseWork(entry.adoptionWork)
                    deck.sessions.close(entry.sessionId)
                    deck.message(entry.sessionId, "The requested window did not initialize. Its placeholder was removed.")
                }
            }
            property string reopenRecordId: ""
            property string restoreOfferId: ""
            property bool mainLoadSucceeded: false
            property bool loadWasStopped: false
            function rollbackReopen(recordId) {
                if (retiring || !recordId || reopenRecordId !== recordId
                    || deck.entries[sessionId] !== entry) return
                reopenRecordId = ""
                deck.sessions.close(sessionId)
                deck.message(sessionId, "The space could not reopen. Its closed record is still available.")
            }
            function deferReopenFailure(generation, location) {
                if (!reopenRecordId || !browser) return
                var recordId = reopenRecordId
                // Older abort notifications may trail a newer provisional load.
                // Recheck this exact reconstruction after queued load signals;
                // this is rollback arbitration, never a close-consent ACK.
                Qt.callLater(function() {
                    if (!entry || entry.retiring || deck.entries[entry.sessionId] !== entry
                        || entry.reopenRecordId !== recordId || !entry.browser
                        || entry.browser.navigationGeneration !== generation
                        || entry.browser.loading || entry.browser.replacementLoadPending) return
                    if (String(location) !== String(entry.browser.url)
                        && String(location) !== String(entry.browser.sourceUrl)) return
                    entry.rollbackReopen(recordId)
                })
            }
            readonly property alias closeController: closeControllerLoader.item
            readonly property var closeConsent: closeController ? closeController.consent : null
            onCloseConsentChanged: if (closeConsent && hostWindow) hostWindow.selectTab(sessionId, true)
            readonly property bool closePending: closeController ? closeController.pending : false
            Component {
                id: qtCloseFactory
                FeriaCloseController {
                    browser: entry.browser; sessions: deck.sessions; sessionId: entry.sessionId
                    retirementAllowed: entry.liveAdoptedChildren === 0
                    windowQueue: entry.hostWindow?.closeQueue || null
                    onBlocked: (reason) => { entry.errorText = reason; deck.message(entry.sessionId, reason) }
                    onCancellationSettled: Qt.callLater(deck.resumePendingNavigation, entry.sessionId)
                    onNextTabRequested: id => Qt.callLater(deck.selectAfterClose, id)
                    onChanged: {
                        ++deck.presentationRevision
                        closeQueue.schedule(entry.sessionId)
                        Qt.callLater(deck.restoreInactiveMax, entry.sessionId)
                    }
                    onFailureChanged: {
                        entry.errorText = failure
                        ++deck.presentationRevision
                        if (failure.length) deck.message(entry.sessionId, failure)
                    }
                }
            }
            Loader {
                id: closeControllerLoader
                sourceComponent: qtCloseFactory
            }
            property string errorText: ""
            // Rebuild the engine view for the same activity after a failed
            // creation. The runtime starts a new engine generation first.
            property bool creationSuspended: false
            property bool shutdownQueued: false
            function recreate() {
                if (retiring || browser) return false
                creationSuspended = true
                if (!deck.ensureProfile(!!descriptor.privateBrowsing)) return false
                errorText = ""
                var started = deck.runtime.beginInstance(sessionId)
                creationSuspended = !started
                return started
            }
            property var pendingNavigation: null
            readonly property var browser: browserLoader.item
            readonly property bool paired: split.showing && split.containsId(sessionId)
            readonly property bool second: paired && split.second === entry
            clip: paired
            anchors.fill: parent
            anchors.topMargin: !paired ? 0 : split.header + (second && split.vertical ? split.extent + split.handle : 0)
            anchors.bottomMargin: paired && !second && split.vertical ? split.height - split.extent : 0
            anchors.leftMargin: second && !split.vertical ? split.extent + split.handle : 0
            anchors.rightMargin: paired && !second && !split.vertical ? split.width - split.extent : 0
            visible: !retiring && (hostWindow ? hostWindow.visible && hostWindow.sessionId === sessionId
                : deck.displayed && (deck.sessions.activeId === sessionId || paired) && !deck.suppressed)
            function retire() {
                if (retiring) return
                retiring = true
                deck.runtime.retireInstance(sessionId)
                adoptionDeadline.stop()
                closeController.invalidate(false)
                // Detach from a disposable host before destroying it. QObject
                // ownership remains on the deck throughout this visual move.
                anchors.fill = null
                parent = deck
                deck.disposeHost(entry)
                if (browser) browser.prepareForClose(closeController.engineClosed)
                else destroy()
            }
            // Only a whole-app quit may discard a retiring page that stopped
            // answering scripts. Keep the profile alive until the view is gone.
            Timer {
                interval: 3000
                running: deck.applicationQuitPending && deck.quiescing && entry.retiring
                    && !entry.shutdownQueued && !!entry.browser && entry.browser.closingSession
                    && !entry.browser.destructionNotified && entry.browser.pendingJavaScript > 0
                onTriggered: {
                    const view = entry.browser
                    if (!view || !deck.applicationQuitPending || !deck.quiescing
                            || !entry.retiring || !view.closingSession || view.destructionNotified
                            || view.pendingJavaScript === 0) return
                    console.info("[quit] Discarding unresponsive Feria page with outstanding scripts")
                    view.discardStalledPageForQuit()
                }
            }
            // Application exit: no drain is possible once the event loop is
            // leaving. Detach from disposable hosts, let the engine adapter
            // release its web contents while the view object is still whole,
            // and queue this view's deletion ahead of its profile's.
            function shutdown() {
                if (shutdownQueued) return
                shutdownQueued = true
                retiring = true
                adoptionDeadline.stop()
                anchors.fill = null
                parent = deck
                deck.disposeHost(entry)
                if (browser && typeof browser.discardForExit === "function"
                        && !browser.discardForExit())
                    console.warn("Feria: a browser view could not be discarded before exit")
                destroy()
            }
            Component.onDestruction: {
                if (creationEntry) --creationEntry.liveAdoptedChildren
                Qt.callLater(deck.drainRetirements)
            }
            Component.onCompleted: if (!deferred) createInitialView()
            function createInitialView() {
                if (retiring || token) return
                deferred = false
                // The instance exists (creating) before any engine object does.
                deck.runtime.beginInstance(sessionId)
                // Qt refuses an occupied storage path. Never let the view
                // silently fall back to a different profile. A private view
                // requested while its predecessor drains waits for sync.
                if (descriptor.privateBrowsing ? !deck.privateProfile && !deck.privateProfileRetiring
                                               : !deck.sharedProfile) {
                    creationSuspended = true
                    errorText = "This browser profile is unavailable. Close other windows using it and try again."
                    deck.runtime.failInstance(sessionId, "profile-unavailable")
                }
                token = deck.accountStore.beginSessionVisit(sessionId, {
                    pk: descriptor.providerId, resumePending: Number(descriptor.position || 0) > 0,
                    privateBrowsing: descriptor.privateBrowsing === true,
                    title: visitContext.title || "", cover: visitContext.cover || ""
                })
            }
            FeriaCloseConsent {
                id: consentDock
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                deck: entry.ownerDeck
                consent: entry.hostWindow || !entry.ownerDeck.consentPresentation
                    ? entry.closeConsent || (deck.sessions.activeId === entry.sessionId ? deck.embeddedConsent : null) : null
                diagnostic: entry.hostWindow
                    ? (deck.sessions.activeId === entry.sessionId ? deck.embeddedDiagnostic : "")
                    : !entry.ownerDeck.consentPresentation ? closeController.failure : ""
            }
            Component {
                id: qtViewFactory
                FeriaQtWebEngine {
                    sourceUrl: entry.initialWindowRequest ? "" : entry.descriptor.url
                    adoptingWindowRequest: entry.initialWindowRequest
                    managedBeforeUnload: true
                    profilePath: deck.policy.storageRoot
                    sessions: deck.sessions
                    profileState: entry.descriptor.privateBrowsing ? deck.privateOwner : deck.regularOwner
                    sharedProfile: profileState?.engine || null
                    siteStore: deck.accountStore
                    temporarySettings: !!entry.descriptor.privateBrowsing
                    providerId: entry.descriptor.providerId
                    requestSlot: providerId === "browser" ? null : servicePrompt
                    readonly property var options: deck.serviceOptions.options(providerId, temporarySettings)
                    appLayout: providerId !== "browser" && options.layout !== false
                    appKeyboard: providerId !== "browser" && options.keyboard !== false
                    accountVisitToken: entry.token
                    accountSessionId: entry.sessionId
                    observationMode: entry.descriptor.mode || "watch"
                    observationEnabled: deck.accountStore.recording && !entry.descriptor.privateBrowsing
                        && entry.descriptor.providerId !== "browser"
                    resumePosition: Number(entry.descriptor.position || 0)
                    resumeLocator: entry.descriptor.locator || null
                    canOpenTabWindow: providerId === "browser" && !fullScreenActive && !entry.fullSizeHost
                        && (!entry.hostWindow || entry.hostWindow.tabbed)
                    canSplitLink: deck.activeEntry === entry && split.roomy && split.eligible(entry)
                    secondaryPane: entry.paired && deck.activeEntry !== entry
                    suppressed: !entry.visible || secondaryPane
                    freezeBackground: deck.accountStore.browserPreferences.freezeBackground !== false && !siteOptions.keepAwake
                    freezeDelay: 1000 * (deck.accountStore.browserPreferences.freezeDelay || 30)
                    discardDelay: 1000 * (deck.accountStore.browserPreferences.discardDelay || 0)
                    protectContents: {
                        if (!deck.sessions || !deck.ready || deck.activeEntry === entry || entry.retiring
                                || entry.paired || entry.hostWindow || entry.fullSizeHost || entry.initialWindowRequest
                                || entry.liveAdoptedChildren || regularDownloads.items.some(row => !row.finished))
                            return true
                        deck.sessions.revision
                        const record = deck.sessions.get(entry.sessionId)
                        return !record.target || !!record.target.pinned
                    }
                    lifecycleBlocked: entry.closeController ? entry.closeController.busy : false
                    activitySuspended: !deck.displayed
                        || (deck.Window.window && deck.Window.window.visibility === Window.Minimized)
                        || (entry.hostWindow && entry.hostWindow.visibility === Window.Minimized)
                }
            }
            // Keep the actual WebEngine surface below the modal controls.
            // The slot belongs to this entry so it follows Max and detach.
            Item {
                id: servicePrompt
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: consentDock.bottom
                height: Math.max(0, Math.min(parent.height - y, entry.browser?.browserRequests?.serviceHeight || 0))
            }
            Loader {
                id: browserLoader
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.top: servicePrompt.bottom
                active: !entry.creationSuspended && entry.token.length > 0
                    && (entry.descriptor.privateBrowsing
                    ? deck.privateProfile !== null && (!deck.privateProfileRetiring || browserLoader.item !== null)
                    : deck.sharedProfile !== null)
                sourceComponent: qtViewFactory
                onStatusChanged: if (status === Loader.Error) {
                    entry.errorText = "The browser could not start."
                    deck.runtime.failInstance(entry.sessionId, "creation-failed")
                }
                onLoaded: {
                    // One live engine view per activity, bound for its lifetime.
                    deck.runtime.bindView(entry.sessionId, item)
                    // A navigation queued while the loader was creating the
                    // view is replayed once it exists.
                    deck.replayLoaderNavigation(entry)
                }
            }
            Loader {
                id: recovery
                objectName: "feriaRendererRecovery"
                anchors.fill: browserLoader
                active: deck.ready && entry.visible && !!entry.browser?.rendererLost
                    && !entry.browser.closingSession && !entry.browser.clearingSession
                    && !entry.browser.loading && !entry.browser.replacementLoadPending
                sourceComponent: FeriaRecovery {
                    objectName: "feriaCrashedPage"
                    renderer: true
                    message: "Reload the page. Unsaved changes may be lost."
                    canFocus: !!entry.browser?.activeFocus && !entry.browser.secondaryPane
                        && !!entry.Window.window?.active && !entry.closePending
                    onRetryRequested: {
                        if (!recovery.active || entry.closePending) return
                        if (deck.reload(entry.sessionId)) entry.browser?.forceActiveFocus()
                    }
                    onCloseRequested: {
                        if (recovery.active && !entry.closePending) deck.closePage(entry.sessionId, true)
                    }
                }
            }
            Connections {
                target: entry.browser
                ignoreUnknownSignals: true
                function onSafeToDestroy() {
                    if (entry.retiring) Qt.callLater(function() { entry.destroy() })
                }
                function onStarted(location) {
                    // A real engine event, not object creation, makes it ready.
                    deck.runtime.markReady(entry.browser)
                    entry.observeAdoption()
                    entry.mainLoadSucceeded = false
                    if (!entry.browser.rendererLost) entry.errorText = ""
                    if (!entry.descriptor.privateBrowsing) deck.policy.rememberOrigin(entry.descriptor.providerId, location)
                    deck.sessions.updateBrowser(entry.sessionId, location, "")
                }
                function onStopped(location) {
                    // A cancelled/stopped load leaves the previous page
                    // usable: no failure error for its terminal.
                    entry.loadWasStopped = true
                    entry.mainLoadSucceeded = !!entry.browser?.documentReady
                }
                function onCompleted(location, success) {
                    if (entry.retiring) return
                    if (success) deck.runtime.markReady(entry.browser)
                    entry.observeAdoption()
                    if (entry.browser.rendererLost) entry.errorText = "The browser page stopped responding. Reload to recover; unsaved page state may be lost."
                    else if (!success && !entry.loadWasStopped)
                        entry.errorText = closeController.failure || (entry.browser.profileState?.securePages
                            ? "Could not open the page. HTTPS-only browsing is on." : "Could not open the page. Try Reload.")
                    entry.loadWasStopped = false
                    deck.sessions.updateBrowser(entry.sessionId, location,
                                                entry.browser ? entry.browser.title : "")
                }
                function onMainDocumentLoaded(location) {
                    if (entry.retiring || deck.entries[entry.sessionId] !== entry || !entry.browser) return
                    entry.mainLoadSucceeded = true
                    entry.errorText = closeController.failure
                    deck.sessions.updateBrowser(entry.sessionId, location, entry.browser.title)
                    deck.accountStore.recordBrowserVisit(entry.sessionId, entry.token, location,
                        entry.browser.title, entry.browser.navigationGeneration)
                    deck.completeRestore(entry)
                }
                function onDocumentReplaced(generation) {
                    if (entry.retiring || !entry.reopenRecordId || !entry.browser
                        || entry.browser.navigationGeneration !== generation || entry.browser.loading) return
                    var recordId = entry.reopenRecordId
                    deck.sessions.updateBrowser(entry.sessionId, String(entry.browser.url), entry.browser.title)
                    if (deck.sessions.commitBrowserReopen(recordId, entry.sessionId)) entry.reopenRecordId = ""
                    else entry.rollbackReopen(recordId)
                }
                function onDocumentLoadUnsuccessful(generation, location) {
                    if (entry.reopenRecordId && !entry.retiring)
                        entry.deferReopenFailure(generation, location)
                }
                function onRenderProcessTerminated(status, code) {
                    entry.mainLoadSucceeded = false
                    if (status === WebEngineView.NormalTerminationStatus || entry.retiring) return
                    if (entry.reopenRecordId) entry.rollbackReopen(entry.reopenRecordId)
                }
                function onTabRequested(request) { deck.openWindow(entry.sessionId, request) }
                function onGestureRequested(action) {
                    if (!deck.currentCommandSource(entry)) return
                    if (action === "tab") deck.newTab(!!entry.descriptor.privateBrowsing, "", true, entry)
                    else if (action === "back") deck.back(entry.sessionId)
                    else if (action === "forward") deck.forward(entry.sessionId)
                    else if (action === "reload" && !entry.browser.formSubmission) deck.reload(entry.sessionId)
                }
                function onSearchSelectionRequested(query, engine, beside) {
                    if (!deck.currentCommandSource(entry) || !query.trim() || query.length > 1500) return
                    // Recheck the chosen provider. If another window removed
                    // it, never silently send the selection to the default.
                    if (engine && !Array.from(deck.accountStore.browserSearchEngines || [])
                            .some(item => item.key === engine)) return
                    const url = deck.resolveAddress("? " + query.replace(/\s+/g, " "), engine)
                    if (!url) return
                    if (beside) split.openLink(entry, url)
                    else deck.openWebTab(!!entry.descriptor.privateBrowsing, true, url, entry.workspace, entry.hostWindow)
                }
                function onPreviewLinkRequested(linkUrl) { deck.previewLink(entry, linkUrl) }
                function onFloatVideoRequested(key) {
                    if (!key || !deck.currentCommandSource(entry) || !entry.browser.canOpenTabWindow) return
                    if (!deck.floatTab(entry.sessionId, key))
                        deck.message(entry.sessionId, "This tab could not move to a floating window.")
                }
                function onSplitLinkRequested(linkUrl) { split.openLink(entry, linkUrl) }
                function onLinkTabRequested(linkUrl, makePrivate) {
                    // This is an explicit menu action on a captured HTTP link.
                    // No WebEngineNewWindowRequest exists to adopt.
                    if (!deck.currentCommandSource(entry) || !linkUrl || !deck.policy.allowsNavigation(linkUrl)) return
                    if (makePrivate) deck.openWebTab(true, true, linkUrl, "", entry.hostWindow)
                    else deck.newTab(!!entry.descriptor.privateBrowsing, linkUrl, false, entry)
                }
                function onImageTabRequested(imageUrl) {
                    // An image URL has no WebEngineNewWindowRequest to adopt. Use
                    // the existing owned tab constructor, only for the live source tab.
                    if (!deck.currentCommandSource(entry) || !deck.policy.allowsNavigation(imageUrl)) return
                    deck.newTab(!!entry.descriptor.privateBrowsing, imageUrl, true, entry)
                }
                function onGeometryChangeRequested(geometry) {
                    const window = entry.hostWindow
                    if (window && !window.floating && !window.previewing && window.sessionId === entry.sessionId && window.tabCount < 2)
                        window.applyGeometry(geometry)
                }
                function onMessage(text) { deck.message(entry.sessionId, text) }
                function onTitleChanged() {
                    if (entry.browser && entry.browser.title.length) entry.observeAdoption()
                    if (entry.browser) deck.sessions.updateBrowser(entry.sessionId,
                        String(entry.browser.url), entry.browser.title)
                    // A title that settles after the load belongs to the visit
                    // that document recorded; the store refuses any other.
                    if (entry.browser && !entry.retiring && deck.entries[entry.sessionId] === entry)
                        deck.accountStore.updateBrowserVisitTitle(entry.sessionId, entry.token,
                            entry.browser.navigationGeneration, entry.browser.title)
                }
                function onUrlChanged() {
                    if (entry.browser) deck.sessions.updateBrowser(entry.sessionId,
                        String(entry.browser.url), entry.browser.title)
                }
                function onCaptureProtectionChanged(blocked, visitToken) {
                    deck.accountStore.setMediaCaptureBlocked(blocked, visitToken)
                }
                function onPlaybackObserved(sample) {
                    deck.accountStore.observeSession(entry.sessionId, entry.token, sample)
                }
                function onResumeUnavailable() {
                    deck.message(entry.sessionId,
                        "The saved page is open. Use the provider's controls to restore your position.")
                }
            }
        }
    }
}
