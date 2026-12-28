// Lifecycle handling adapted from Qt Lifecycle Browser; see NanoBrowser-LICENSE.txt.
// Copyright (C) 2026 The Qt Company Ltd.
import QtQuick
import QtQuick.Window
import QtWebEngine
import "FeriaPlayback.js" as Playback
import "FeriaSession.js" as Session
import "FeriaAppMode.js" as AppMode
import "FeriaJavaScript.js" as JavaScript
import "FeriaHistoryCache.js" as HistoryCache
import "FeriaSiteOptions.js" as SiteOptions

WebEngineView {
    id: browser
    objectName: "feriaQtWebEngine"
    required property url sourceUrl
    required property string profilePath
    property var sharedProfile: null
    property var profileState: null
    // Native lifecycle owner: admits and redeems this view's asynchronous
    // work, and decides when the view has drained and may be destroyed.
    readonly property var runtime: FeriaBrowserPolicy.runtime
    // Canonical ownership for shared navigation fencing; optional so
    // standalone harnesses keep driving the raw wrapper.
    property var sessions: null
    property var pendingNavOps: ({})
    property var navOpAdmittedAt: ({})
    property int navigationDeadlineMs: 45000
    function operations() { return sessions ? sessions.browserOperations() : null }
    function admitNavigation(kind) {
        var ops = operations()
        if (!ops || !accountSessionId.length) return null
        var identity = sessions.browserIdentity(accountSessionId)
        if (!identity.spaceId) return null
        var admitted = ops.beginOperation(identity, "qtwebengine", kind)
        if (!admitted.admitted) return null
        // Dispatching a new navigation supersedes earlier in-flight attempts
        // on this engine; their admitted operations settle once now rather
        // than waiting for trailing abort callbacks.
        var ids = Object.keys(pendingNavOps)
        for (var i = 0; i < ids.length; ++i)
            settleNavOperation(ids[i], "cancelled", "superseded-load",
                "superseded-by-navigation", {})
        var updated = Object.assign({}, pendingNavOps)
        updated[admitted.operationId] = {operationId: admitted.operationId,
            kind: kind, identity: identity}
        pendingNavOps = updated
        var times = Object.assign({}, navOpAdmittedAt)
        times[admitted.operationId] = Date.now()
        navOpAdmittedAt = times
        navDeadline.restart()
        return admitted.operationId
    }
    function settleNavOperation(operationId, outcome, reason, evidence, extra) {
        if (!operationId || !pendingNavOps[operationId]) return null
        var record = pendingNavOps[operationId]
        var ops = Object.assign({}, pendingNavOps)
        delete ops[operationId]
        pendingNavOps = ops
        var times = Object.assign({}, navOpAdmittedAt)
        delete times[operationId]
        navOpAdmittedAt = times
        var result = operations().settleOperation(record.identity, operationId,
            outcome, reason, evidence, extra || {})
        if (Object.keys(pendingNavOps).length === 0) navDeadline.stop()
        return result
    }
    function settleNewestNavigation(outcome, reason, evidence) {
        var ids = Object.keys(pendingNavOps)
        if (ids.length === 0) return null
        return settleNavOperation(ids[ids.length - 1], outcome, reason, evidence, {})
    }
    Timer {
        id: navDeadline
        interval: 1000; repeat: true
        onTriggered: {
            var now = Date.now()
            var ids = Object.keys(browser.pendingNavOps)
            for (var i = 0; i < ids.length; ++i)
                if (now - browser.navOpAdmittedAt[ids[i]] > browser.navigationDeadlineMs)
                    browser.settleNavOperation(ids[i], "blocked",
                        "navigation-terminal-not-observed", "deadline-elapsed-no-terminal", {})
        }
    }
    onUrlChanged: {
        contextMenuController.cancel()
        if (!closingSession && !adoptingWindowRequest && !clearingSession)
            admitNavigation("navigate")
    }
    readonly property alias pageTools: pageToolsController
    FeriaPageTools { id: pageToolsController; browser: browser }
    FeriaLinkStatus { page: browser; gesture: gestures.hint }
    readonly property alias pageMenu: contextMenuController
    FeriaContextMenu { id: contextMenuController; browser: browser }
    readonly property alias browserRequests: requestsController
    property alias requestSlot: requestsController.serviceSlot
    readonly property string screenAccessOrigin: requestsController.screenAccess.allowedOrigin
    readonly property bool screenRequestOpen: requestsController.screenAccess.armed
    signal message(string text)
    signal tabRequested(var request)
    signal gestureRequested(string action)
    signal imageTabRequested(string imageUrl)
    signal searchSelectionRequested(string query, string engine, bool beside)
    property bool siteSearchAvailable: false
    signal siteSearchRequested(var proposal)
    // Menus need the same eligibility as the dialogs, even before a window
    // has created them. Each host still decides whether it presents this page.
    readonly property bool liveDocument: visible && documentReady && !!siteOrigin && !rendererLost && !closingSession
    readonly property bool canReadPage: liveDocument && !fullScreenActive && settings?.javascriptEnabled !== false
    readonly property bool settledDocument: liveDocument && !secondaryPane && !loading && !replacementLoadPending
    readonly property bool canSharePage: settledDocument && !browserRequests?.current
        && !browserRequests?.printPromptPending
    readonly property bool canCapturePage: settledDocument && !fullScreenActive && !!browserRequests
        && !browserRequests.current && !browserRequests.fileTicket && !browserRequests.printTicket
        && !browserRequests.archiveTicket
    property bool readerAvailable: false
    property bool shareAvailable: false
    signal shareRequested(string address, string quote)
    signal translateRequested(string quote)
    signal bookmarkNoteRequested(string quote)
    signal readRequested()
    property bool inspectorAvailable: false
    signal inspectRequested()
    signal viewSourceRequested()
    signal linkTabRequested(string linkUrl, bool makePrivate)
    property bool canOpenTabWindow: false
    signal floatVideoRequested(int key)
    signal previewLinkRequested(string linkUrl)
    property bool canSplitLink: false
    signal splitLinkRequested(string linkUrl)
    property bool managedBeforeUnload: false
    property var windowAdmission: null
    property int windowAdmissionSerial: 0
    signal closeRejected()
    // QtWebEngine 6.11.1 qquickwebengineview.cpp::windowCloseRejected invokes
    // this method dynamically. This is an UNDOCUMENTED PRIVATE compatibility
    // dependency, not a public Qt signal. Replace with a public acknowledgement
    // once available; the controller fails safely if this hook is not delivered.
    function windowCloseRejected() { closeRejected() }
    FeriaBrowserRequests {
        id: requestsController
        browser: browser
        onMessage: (text) => browser.message(text)
    }
    // Adapted from Qt's BSD-licensed Lifecycle Browser. Only freeze when the
    // engine says it is safe; audible pages and pending callbacks stay active.
    property bool freezeBackground: true
    property int freezeDelay: 30000
    property int discardDelay: 0
    property bool protectContents: true
    readonly property bool discarded: lifecycleState === WebEngineView.LifecycleState.Discarded
    property bool formSubmission: false
    readonly property bool thumbnailAllowed: !!(siteStore?.browserPreferences?.tabImages === true
        && providerId === "browser" && !temporarySettings && !adoptingWindowRequest && !formSubmission
        && documentReady && settings.javascriptEnabled && !loading && !closingSession && !clearingSession && !rendererLost
        && !replacementLoadPending && !discarded && !fullScreenActive && !recentlyAudible
        && !screenAccessOrigin && !screenRequestOpen
        && !mediaGate.state.blocked && !requestsController.current && !requestsController.printTicket
        && !requestsController.archiveTicket && !requestsController.fileTicket
        && FeriaBrowserPolicy.canReloadAutomatically(url))
    property bool unloadDeclined: false
    property int discardCheck: -1
    readonly property bool checkingForDiscard: discardCheck >= 0
    property bool lifecycleBlocked: false
    property bool activitySuspended: false
    property int presentationSerial: 0
    function applyPresentationActivity() {
        if (closingSession || rendererLost || replacementLoadPending || !documentReady || discarded) return
        wakePage()
        sendPageCommand(Playback.presentationMedia(activitySuspended, navigationGeneration, presentationSerial))
    }
    onActivitySuspendedChanged: {
        var serial = ++presentationSerial
        // Coalesce rapid world/minimize changes before dispatching page commands.
        Qt.callLater(function() {
            if (browser && serial === browser.presentationSerial) browser.applyPresentationActivity()
        })
    }
    onLifecycleBlockedChanged: if (lifecycleBlocked && !discarded) wakePage()
    function wakePage() {
        // Eligibility owns the timer. Stopping it here while already Active
        // leaves an eligible hidden view stopped until a dependency changes.
        if (lifecycleState !== WebEngineView.LifecycleState.Active)
            lifecycleState = WebEngineView.LifecycleState.Active
    }
    onVisibleChanged: {
        if (visible) {
            wakePage()
            // A suspended service can inherit changed options from another window.
            applyAppMode()
        }
        else contextMenuController.cancel()
    }
    onFreezeBackgroundChanged: if (!freezeBackground && !discarded) wakePage()
    readonly property bool freezeEligible: !visible && !closingSession && !clearingSession
        && !screenAccessOrigin
        && !lifecycleBlocked && !rendererLost && !adoptingWindowRequest && !recentlyAudible
        && !siteOptions.keepAwake && !devToolsView
        && recommendedState !== WebEngineView.LifecycleState.Active
        && lifecycleState === WebEngineView.LifecycleState.Active
    readonly property bool canFreezeNow: freezeEligible && !loading && pendingJavaScript === 0
        && !requestsController.current && !requestsController.printTicket && !requestsController.archiveTicket
    readonly property bool canUnload: !protectContents && providerId === "browser" && !temporarySettings
        && !screenAccessOrigin
        && !visible && !closingSession && !clearingSession && !lifecycleBlocked && !rendererLost
        && !loading && documentReady && !replacementLoadPending && !recentlyAudible && !siteOptions.keepAwake
        && !adoptingWindowRequest && !devToolsView && !requestsController.current
        && !requestsController.printTicket && !requestsController.archiveTicket && !requestsController.fileTicket
        && !pendingJavaScript && !discarded && !checkingForDiscard && settings.javascriptEnabled
        && !formSubmission && recommendedState !== WebEngineView.LifecycleState.Active
        && FeriaBrowserPolicy.canReloadAutomatically(url)
    // The check returns one boolean in the isolated world. No form values or
    // page content cross into Feria. Leave editors, forms with drafts, frames
    // and media in progress in memory even when Qt recommends discarding.
    function unloadIdle() {
        if (!canUnload) return false
        const wasFrozen = lifecycleState === WebEngineView.LifecycleState.Frozen
        const generation = navigationGeneration
        unloadDeclined = false
        discardCheck = generation
        if (wasFrozen) wakePage()
        const sent = evaluateJavaScript(`(() => {
            if (document.visibilityState !== 'hidden' || document.querySelector(
                'iframe, frame, [contenteditable]:not([contenteditable="false"]), [role="textbox"]')) return false
            for (const field of document.querySelectorAll('input, textarea, select')) {
                if (field.type === 'hidden') continue
                if (field.options) {
                    if (Array.from(field.options).some(option => option.defaultSelected !== option.selected)) return false
                } else if (field.value !== field.defaultValue || field.checked !== field.defaultChecked
                        || field.type === 'file' || field.type === 'password') return false
            }
            return !Array.from(document.querySelectorAll('video, audio')).some(media =>
                !media.paused || (!media.ended && media.currentTime > 0))
        })()`, function(safe) {
            // Leave Qt's JS delivery stack before changing the renderer.
            Qt.callLater(function() {
                if (!browser || browser.discardCheck !== generation) return
                browser.discardCheck = -1
                if (browser.navigationGeneration !== generation || browser.visible) return
                if (safe !== true || !browser.canUnload || !browser.freezeNow()) {
                    browser.unloadDeclined = true
                    if (wasFrozen) browser.freezeNow()
                    return
                }
                // Qt can recommend discard only once the tab is frozen.
                if (!browser.canUnload || browser.recommendedState !== WebEngineView.LifecycleState.Discarded) {
                    browser.unloadDeclined = true
                    if (!wasFrozen) browser.wakePage()
                    return
                }
                browser.lifecycleState = WebEngineView.LifecycleState.Discarded
                if (browser.discarded) {
                    browser.documentReady = false
                    ++browser.javascriptEpoch
                } else {
                    browser.unloadDeclined = true
                    if (!wasFrozen) browser.wakePage()
                }
            })
        }, WebEngineScript.ApplicationWorld)
        if (!sent) {
            discardCheck = -1
            if (wasFrozen) freezeNow()
        }
        return sent
    }
    function freezeNow() {
        if (!canFreezeNow) return false
        lifecycleState = WebEngineView.LifecycleState.Frozen
        return lifecycleState === WebEngineView.LifecycleState.Frozen
    }
    Timer {
        id: freezeTimer
        interval: browser.freezeDelay
        running: browser.freezeBackground && browser.freezeEligible
        onTriggered: if (!browser.freezeNow() && browser.freezeEligible) restart()
    }
    Timer {
        interval: Math.max(1000, browser.discardDelay)
        running: browser.discardDelay > 0 && browser.freezeBackground && browser.canUnload
            && browser.lifecycleState === WebEngineView.LifecycleState.Frozen
            && browser.recommendedState === WebEngineView.LifecycleState.Discarded
        onTriggered: browser.unloadIdle()
    }
    // Drain callbacks before the owner destroys this view. In Qt 6.11.1 a
    // pending JavaScript callback can reach a torn-down QML context on close.
    property bool closingSession: false
    onClosingSessionChanged: if (closingSession) contextMenuController.cancel()
    property bool adoptingWindowRequest: false
    property var javascriptTickets: ({})
    property int javascriptTicketSerial: 0
    readonly property int pendingJavaScript: Object.keys(javascriptTickets).length
    property int javascriptEpoch: 0
    // Every document boundary this adapter observes moves the native epoch
    // that script and prompt tickets are bound to.
    onJavascriptEpochChanged: {
        discardCheck = -1
        unloadDeclined = false
        runtime.documentChanged(browser)
    }
    property bool destructionNotified: false
    signal safeToDestroy()
    function notifySafeToDestroy() {
        if (!closingSession || pendingJavaScript !== 0 || destructionNotified
            || !runtime.drained(browser)) return
        destructionNotified = true
        if (!discarded) stop()
        safeToDestroy()
    }
    function invalidateJavaScriptTickets() {
        for (var id of Object.keys(javascriptTickets)) JavaScript.invalidate(javascriptTickets[id])
        javascriptTickets = ({})
        // The engine will never answer these; the native ledger drops them too.
        if (runtime) runtime.retireWork(browser)
    }
    function finishJavaScript(ticket, result, callback) {
        if (javascriptTickets[ticket.id] !== ticket) return
        var remaining = Object.assign({}, javascriptTickets)
        delete remaining[ticket.id]
        javascriptTickets = remaining
        // The native ticket is redeemed exactly once. It is refused when the
        // document, engine generation, page or account it was admitted for
        // is no longer current, so a late result cannot act on a replacement.
        var live = runtime.redeemWork(ticket.work)
        try {
            if (live && !closingSession && !rendererLost
                    && typeof callback === "function") callback(result)
        } finally {
            notifySafeToDestroy()
        }
    }
    function admitScriptWork() {
        if (closingSession || adoptingWindowRequest || rendererLost
                || lifecycleState !== WebEngineView.LifecycleState.Active) return 0
        return runtime.admitWork(browser, "script")
    }
    // A command such as cancelling a previous media seek can target a
    // renderer that navigation is replacing. Use Qt's no-callback overload:
    // no result is consumed and no QML callback can outlive that document.
    function sendPageCommand(script) {
        const admission = admitScriptWork()
        if (!admission) return false
        try {
            browser.runJavaScript(script)
            return true
        } catch (error) {
            return false
        } finally {
            runtime.releaseWork(admission)
        }
    }
    // Both runJavaScript and printToPdf deliver a JavaScript value through
    // Qt WebEngine. Destroying the view while Qt still owes either callback
    // can crash in QJSEngine during adapter destruction on Qt 6.11.1.
    function startEngineCallback(callback, start) {
        var work = admitScriptWork()
        if (!work) return false
        var ticket = JavaScript.ticket(browser, ++javascriptTicketSerial, work, callback)
        var pending = Object.assign({}, javascriptTickets)
        pending[ticket.id] = ticket
        javascriptTickets = pending
        var deliver = JavaScript.resultCallback(ticket)
        try {
            start(deliver)
        } catch (error) {
            JavaScript.invalidate(ticket)
            finishJavaScript(ticket, undefined, null)
            return false
        }
        return true
    }
    function evaluateJavaScript(script, callback, worldId) {
        return startEngineCallback(callback, function(deliver) {
            if (worldId === undefined) browser.runJavaScript(script, deliver)
            else browser.runJavaScript(script, worldId, deliver)
        })
    }
    function renderPdf(callback, size, orientation) {
        return startEngineCallback(callback, function(deliver) {
            browser.printToPdf(deliver, size, orientation)
        })
    }
    function prepareForClose(engineTerminal) {
        if (closingSession) return
        if (!discarded) wakePage()
        // Pause without depending on a provider-specific connector, then drain
        // callbacks before stopping the engine or destroying its QML context.
        // No fresh IPC after an observed engine close terminal: its document
        // has unloaded and may never answer a newly dispatched script.
        if (!engineTerminal && !discarded)
            evaluateJavaScript("document.querySelectorAll('video,audio').forEach(function(m){m.pause()})")
        closingSession = true
        runtime.beginRetirement(browser)
        // Release focus while the retained owner's scope is still alive,
        // before deferred parent/Loader destruction reaches the native view.
        focus = false
        documentCheck.stop(); cleanupPoll.stop()
        notifySafeToDestroy()
    }
    function discardStalledPageForQuit() {
        if (!closingSession || visible || destructionNotified || !pendingJavaScript) return
        freezeTimer.stop()
        lifecycleState = WebEngineView.LifecycleState.Discarded
        // If Qt refuses, keep the callbacks intact for ordinary retirement.
        if (lifecycleState !== WebEngineView.LifecycleState.Discarded) return
        invalidateJavaScriptTickets()
        notifySafeToDestroy()
    }
    // Application exit only: there is no event loop left to drain into. With
    // Qt 6.11.1, deleting a view that still owed script callbacks faulted
    // intermittently (access violation in Qt6Qml, called from
    // Qt6WebEngineQuick while Qt6WebEngineCore tore the web contents down
    // inside the view's destructor). Discarding destroys the web contents
    // now, while this object is intact, so whatever the engine delivers on
    // teardown arrives before the destructor. Measured, not proven: see
    // docs/feria-browser-foundation-set-1.md.
    function discardForExit() {
        invalidateJavaScriptTickets()
        closingSession = true
        documentCheck.stop(); cleanupPoll.stop(); freezeTimer.stop()
        focus = false
        visible = false
        lifecycleState = WebEngineView.LifecycleState.Discarded
        return lifecycleState === WebEngineView.LifecycleState.Discarded
    }
    property string providerId: ""
    property string accountVisitToken: ""
    property string accountSessionId: ""
    property bool fullScreenActive: false
    property bool videoStatsEnabled: false
    readonly property bool videoStatsAvailable: visible && !suppressed && !activitySuspended
        && !closingSession && !adoptingWindowRequest && !rendererLost && !clearingSession
        && !!browser.Window.window && browser.Window.window.visibility !== Window.Minimized
        && browser.Window.window.visibility !== Window.Hidden
    function sampleVideoStats(script, run) {
        const sent = Date.now()
        return evaluateJavaScript(script, function(result) {
            if (statsLoader.status === Loader.Ready)
                statsLoader.item.receive(run, Date.now() - sent < 1500 ? result : null)
        }, WebEngineScript.ApplicationWorld)
    }
    Shortcut {
        sequence: "Ctrl+Shift+I"
        autoRepeat: false
        enabled: browser.videoStatsAvailable && browser.providerId !== "browser" && !pageToolsController.suspended
        onActivated: browser.videoStatsEnabled = !browser.videoStatsEnabled
    }
    Loader {
        id: statsLoader
        anchors.fill: browser
        z: 1
        active: browser.videoStatsEnabled && browser.videoStatsAvailable && browser.documentReady
            && !browser.loading && !browser.replacementLoadPending && !browser.lifecycleBlocked
            && browser.lifecycleState === WebEngineView.LifecycleState.Active
        sourceComponent: FeriaVideoStats { view: browser }
    }
    function exitPageFullscreen() {
        if (fullScreenActive && !closingSession && !clearingSession)
            triggerWebAction(WebEngineView.ExitFullScreen)
    }
    Shortcut {
        sequence:"Escape"
        context:Qt.WindowShortcut
        enabled:browser.visible && browser.fullScreenActive && !pageToolsController.findOpen
        onActivated:browser.exitPageFullscreen()
    }
    property bool appLayout: true
    property bool appKeyboard: true
    property string appAccent: "#f2c94c"
    function applyAppMode() {
        if (providerId.length > 0 && providerId !== "browser" && documentReady && !clearingSession)
            // Navigation can replace the document after this IPC is queued.
            // Guard DOM availability at execution, not only at QML dispatch.
            evaluateJavaScript("(()=>{if(!document.documentElement||!document.head)return;"
                + AppMode.script(providerId,appLayout,appKeyboard,appAccent) + "})()", null,
                WebEngineScript.ApplicationWorld)
    }
    onAppLayoutChanged: applyAppMode()
    onAppKeyboardChanged: applyAppMode()
    onAppAccentChanged: applyAppMode()
    onProviderIdChanged: applyAppMode()
    Timer {
        interval:1500; repeat:true; running:browser.visible && !browser.closingSession && browser.documentReady && !browser.clearingSession
            && browser.providerId.length > 0 && browser.providerId !== "browser" && browser.lifecycleState === WebEngineView.LifecycleState.Active
        onTriggered: if (!browser.pendingJavaScript && (browser.appLayout || browser.appKeyboard))
            browser.evaluateJavaScript(AppMode.refreshSource, null, WebEngineScript.ApplicationWorld)
    }
    signal playbackObserved(var observation)
    signal resumeUnavailable()
    property real resumePosition: 0
    property var resumeLocator: null
    property string observationMode: "watch"
    property bool observationEnabled: true
    property int readingResumeAttempts: 0
    signal captureProtectionChanged(bool blocked, string visitToken)
    function cancelMediaResume(freshStart) { mediaGate.cancelResume(freshStart) }
    function samplePlayback() { mediaGate.poll() }
    function receiveMediaResult(label, frame) { mediaGate.acceptResult(label, frame) }
    FeriaMediaSession {
        id: mediaGate
        providerId: browser.providerId; sourceUrl: String(browser.sourceUrl)
        mode: browser.observationMode; initialPosition: browser.resumePosition
        onCommandRequested: script => browser.sendPageCommand(script)
        onScriptRequested: (label, script) => browser.evaluateJavaScript(script, function(result) {
            browser.receiveMediaResult(label, result)
        })
        onProtectionChanged: (blocked) => browser.captureProtectionChanged(blocked, browser.accountVisitToken)
        onUnavailable: browser.resumeUnavailable()
        onConnectorFailed: (reason) => console.warn("Feria connector:", reason)
        onRestored: browser.resumePosition = 0
        onObservation: (sample) => {
            if (browser.resumeLocator && browser.resumeLocator.type === "url") browser.resumeLocator = null
            if (browser.resumeLocator && sample.kind === "book"
                    && Playback.sameDestination(sample.href, browser.sourceUrl)) {
                ++browser.readingResumeAttempts
                var generation = browser.navigationGeneration
                browser.evaluateJavaScript(Playback.restoreReading(browser.resumeLocator), function(ok) {
                    if (generation !== browser.navigationGeneration) return
                    if (ok) browser.resumeLocator = null
                    else if (browser.readingResumeAttempts >=
                             (browser.resumeLocator && browser.resumeLocator.type === "mangaplus-page" ? 60 : 10)) {
                        browser.resumeLocator = null; browser.resumeUnavailable()
                    }
                })
                return
            }
            if (browser.observationEnabled) {
                if (browser.accountVisitToken) sample.visitToken = browser.accountVisitToken
                browser.playbackObserved(sample)
            }
        }
    }
    onNavigationGenerationChanged: if (mediaGate && mediaGate.initialized) mediaGate.navigationChanged()
    Timer {
        interval: 2000; repeat: true
        running: !browser.closingSession && !browser.rendererLost && browser.lifecycleState === WebEngineView.LifecycleState.Active
            && (browser.observationEnabled || browser.resumePosition > 0 || browser.resumeLocator !== null)
        onTriggered: if (browser.documentReady && !browser.pendingJavaScript) browser.samplePlayback()
    }
    signal localSessionCleared(bool success)
    property bool clearingSession: false
    property var clearOrigins: []
    property var clearDomains: []
    property bool cleanupNavigationPending: false
    property bool cleanupComplete: true
    function clearLocalSession(domains, origins) {
        cleanupComplete = true
        clearingSession = true; clearDomains = domains; clearOrigins = origins.slice(); clearNextOrigin()
    }
    function clearNextOrigin() {
        if (clearOrigins.length === 0) {
            clearingSession = false; localSessionCleared(cleanupComplete)
            return
        }
        var origin = clearOrigins[0]; clearOrigins = clearOrigins.slice(1)
        // This blank page has the site's origin but executes no provider scripts
        // and makes no network request. It can clear origin storage offline.
        cleanupNavigationPending = true
        loadHtml("<!doctype html><title>Feria session cleanup</title>", origin + "/")
    }
    function acceptCleanupResult(result) {
        if (result === "done" || result === "partial") {
            cleanupPoll.stop()
            if (result === "partial") cleanupComplete = false
            clearNextOrigin()
        } else if (result === "failed") {
            cleanupPoll.stop(); clearingSession = false; localSessionCleared(false)
        }
    }
    Timer {
        id: cleanupPoll; interval: 100; repeat: true
        onTriggered: if (!browser.pendingJavaScript)
            browser.evaluateJavaScript("window.__feriaStorageCleared || ''", browser.acceptCleanupResult)
    }
    property bool suppressed: false
    property bool secondaryPane: false
    readonly property bool ready: true
    onRendererLostChanged: if (rendererLost) contextMenuController.cancel()
    property var popups: []
    property bool documentReady: false
    property var documentResponse: ({})
    property var downloadSource: null
    property bool fromHistoryCache: false
    property bool loadedFromForm: false
    onDocumentReadyChanged: if (!documentReady) documentResponse = ({})
    property int navigationGeneration: 0
    property bool replacementLoadPending: false
    property bool rendererLost: false
    signal documentReplaced(int generation)
    signal mainDocumentLoaded(string location)
    signal documentLoadUnsuccessful(int generation, string location)
    // Engine load state for the shell; WebEngineView reports real loadProgress.
    readonly property bool loadActive: loading
    property bool stopRequested: false
    function stopLoad() {
        if (!loading) return
        admitNavigation("stop")
        stopRequested = true
        stop()
    }
    readonly property alias navigation: navigationController
    FeriaNavigation { id: navigationController; browser: browser }
    readonly property bool navCanGoBack: navigationController.canGoBack
    readonly property bool navCanGoForward: navigationController.canGoForward
    function pageBack() { return navigationController.back() }
    function pageForward() { return navigationController.forward() }
    signal started(string location)
    // Emitted before a stopped load's completed(location,false): the page
    // remains usable, so the shell must not raise a load-failure error.
    signal stopped(string location)
    signal completed(string location, bool success)
    signal failed(string reason)
    signal exitRequested()
    signal optionsRequested()
    Shortcut {
        // The Menu key belongs to the focused control. Tabs, bookmarks,
        // the address field and service spaces all have their own actions.
        sequences: browser.activeFocus ? ["F10", "Menu"] : ["F10"]
        context:Qt.WindowShortcut
        enabled:browser.visible && !browser.secondaryPane && !browser.fullScreenActive
        onActivated:browser.optionsRequested()
    }
    url: sourceUrl
    // A document without a CSS background relies on the browser's default
    // canvas. Black text disappears against the provider player backdrop.
    backgroundColor: (documentReady || providerId === "browser") && !settings.forceDarkMode ? "white" : "#08090d"
    // Follow the actual origin, never the service the tab started under.
    // A private profile's overrides die with that profile.
    property var siteStore: null
    property bool temporarySettings: false
    readonly property string siteOrigin: siteStore && !closingSession && !clearingSession
        ? siteStore.browserOrigin(String(url)) : ""
    function optionsFor(origin) {
        if (!origin || !siteStore || !sharedProfile) return ({})
        const sites = temporarySettings ? profileState?.privateSites : siteStore.browserSites
        return sites && sites[origin] ? sites[origin] : ({})
    }
    readonly property var siteOptions: optionsFor(siteOrigin)
    // A server redirect or a link can reach the renderer before urlChanged.
    // Apply the target's view preferences at navigationRequested, while the
    // site panel, download decisions and origin grants follow the real URL.
    property string requestedOrigin: ""
    readonly property var loadingOptions: requestedOrigin && requestedOrigin !== siteOrigin
        ? optionsFor(requestedOrigin) : siteOptions
    function siteDefault(key) {
        return SiteOptions.defaultValue(key, siteStore?.browserPreferences)
    }
    function siteFlag(key, options) {
        const value = (options || siteOptions)[key]
        return typeof value === "boolean" ? value : siteDefault(key)
    }
    function changeSite(origin, generation, options) {
        if (!siteStore || !sharedProfile || !origin || origin !== siteOrigin || closingSession
                || generation !== siteStore.browserGeneration) return false
        if (!temporarySettings) return siteStore.setBrowserSite(generation, origin, options)
        if (!profileState || sharedProfile !== profileState.engine) return false
        const sites = Object.assign({}, profileState.privateSites)
        if (Object.keys(options).length) sites[origin] = options
        else delete sites[origin]
        profileState.privateSites = sites
        return true
    }
    // Qt must accept or decline a download before downloadRequested returns.
    // Allow one per tab, then rearm on native page input. A DOM click, a
    // script-driven navigation or an automatic reload cannot grant another.
    property bool downloadAvailable: true
    property bool downloadNoticeSent: false
    function allowNextDownload() {
        if (closingSession || clearingSession || rendererLost) return false
        if (!downloadAvailable && !siteOptions.allowMultipleDownloads) return false
        downloadAvailable = false
        downloadNoticeSent = false
        return true
    }
    Item {
        // Observe the native press without competing with the web view's
        // own renderer child for a click, drag, selection or touch gesture.
        anchors.fill: parent
        z: 2
        FeriaMouseGestures { id: gestures; page: browser }
        PointHandler {
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onActiveChanged: if (active && !browser.suppressed) browser.downloadAvailable = true
        }
    }
    Keys.onShortcutOverride: event => {
        if (gestures.active && event.key === Qt.Key_Escape) {
            gestures.cancel()
            event.accepted = true
            return
        }
        if (!event.isAutoRepeat && !browser.suppressed && (event.key === Qt.Key_Return
                || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) downloadAvailable = true
    }
    // An explicit tab mute follows the tab. An exception to a muted site
    // lasts only at this origin, until the user changes the applicable rule.
    property bool tabSilent: false
    property bool tabAllowed: false
    readonly property bool muteByDefault: siteStore?.browserPreferences?.muteSites === true
    readonly property int siteSound: siteOptions.muteSite === true ? 2 : siteOptions.muteSite === false ? 1 : 0
    readonly property bool siteSilent: siteSound === 2 || (siteSound === 0 && muteByDefault)
    readonly property string soundOwner: profileState?.soundOwner || ""
    property bool allowDuringFocus: false
    readonly property bool mutedForOthers: !!soundOwner && soundOwner !== accountSessionId && !allowDuringFocus
    onSoundOwnerChanged: allowDuringFocus = false
    audioMuted: mutedForOthers || tabSilent || (siteSilent && !tabAllowed)
    onSiteSoundChanged: tabAllowed = false
    onMuteByDefaultChanged: if (siteSound === 0) tabAllowed = false
    function setTabMuted(value) {
        if (closingSession || clearingSession) return
        tabAllowed = !value && siteSilent && !!siteOrigin
        allowDuringFocus = !value && !!soundOwner && soundOwner !== accountSessionId
        tabSilent = !!value
    }
    function changeSiteSound(origin, generation, setting) {
        if (![0, 1, 2].includes(setting)) return false
        const options = Object.assign({}, siteOptions)
        if (setting === 0) delete options.muteSite
        else options.muteSite = setting === 2
        if (!changeSite(origin, generation, options)) return false
        tabAllowed = false
        return true
    }
    readonly property real savedZoom: siteOptions.zoom || (siteStore && siteStore.browserPreferences
        ? siteStore.browserPreferences.defaultZoom || 1 : 1)
    onSavedZoomChanged: if (!closingSession && siteOrigin) zoomFactor = savedZoom
    onSiteOriginChanged: {
        tabAllowed = false
        allowDuringFocus = false
        const origin = siteOrigin
        if (!origin) return
        Qt.callLater(function() {
            if (!browser.closingSession && browser.siteOrigin === origin) browser.zoomFactor = browser.savedZoom
        })
    }
    settings.scrollAnimatorEnabled: !!(siteStore && siteStore.browserPreferences && siteStore.browserPreferences.smoothScroll)
    settings.spatialNavigationEnabled: !!(siteStore?.browserPreferences?.arrowNavigation)
    settings.readingFromCanvasEnabled: !siteFlag("noCanvasRead", loadingOptions)
    settings.javascriptCanOpenWindows: !siteFlag("blockPopups", loadingOptions)
    settings.javascriptEnabled: !siteFlag("noScripts", loadingOptions)
    settings.autoLoadImages: !siteFlag("noImages", loadingOptions)
    settings.forceDarkMode: siteFlag("dark", loadingOptions)
    settings.imageAnimationPolicy: siteFlag("noAnimation", loadingOptions)
        ? WebEngineSettings.ImageAnimationPolicy.Disallow : WebEngineSettings.ImageAnimationPolicy.Allow
    settings.webRTCPublicInterfacesOnly: siteFlag("hideLocalIPs", loadingOptions)
    settings.playbackRequiresUserGesture: siteFlag("pauseAutoplay", loadingOptions)
    settings.fullScreenSupportEnabled: true
    settings.screenCaptureEnabled: screenRequestOpen
    readonly property bool historyCache: providerId === "browser" && !temporarySettings
        && !screenAccessOrigin && !screenRequestOpen
        && !!siteStore?.browserPreferences?.historyCache
    settings.backForwardCacheEnabled: historyCache
    onHistoryCacheChanged: if (historyCache && documentReady && !replacementLoadPending && !loading) rememberPage()
    // QtWebEngine's built-in PDF viewer requires plug-ins for inline navigation.
    settings.pdfViewerEnabled: !siteFlag("noPdf", loadingOptions)
    settings.pluginsEnabled: true
    // A prototype reserves its directory at component completion, even if
    // instance() is never called. Only construct one for standalone views.
    profile: sharedProfile || standaloneProfile.createObject(browser).instance()
    Component {
        id: standaloneProfile
        WebEngineProfilePrototype {
            storageName: "feria"
            persistentStoragePath: browser.profilePath + "/qtwebengine"
            cachePath: browser.profilePath + "/qtwebengine-cache"
            persistentCookiesPolicy: WebEngineProfile.ForcePersistentCookies
        }
    }
    onContextMenuRequested: function(request) {
        // Claim the request synchronously; Qt must never instantiate its stock menu.
        request.accepted = true
        if (!gestures.handledMenu(request.position)) contextMenuController.openForRequest(request)
    }
    onNavigationRequested: function(request) {
        if (request.isMainFrame) {
            contextMenuController.cancel()
            // Preserve form-originated documents including their redirect chain.
            if (request.hasFormData || request.navigationType === WebEngineNavigationRequest.FormSubmittedNavigation)
                formSubmission = true
            else if (request.navigationType === WebEngineNavigationRequest.TypedNavigation
                     || request.navigationType === WebEngineNavigationRequest.LinkClickedNavigation)
                formSubmission = false
        }
        // loadHtml creates a data URL internally. Permit just the next blank
        // document initiated by cleanup; normal pages retain the URL policy.
        if (clearingSession && cleanupNavigationPending && String(request.url).indexOf("data:text/html") === 0) {
            cleanupNavigationPending = false
            return
        }
        if (profileState?.clearingCache || !FeriaBrowserPolicy.allowsNavigation(request.url))
            request.reject()
        else if (request.isMainFrame && siteStore && !clearingSession && !closingSession)
            requestedOrigin = siteStore.browserOrigin(String(request.url))
    }
    // A cached document keeps its own isolated script state and form flag.
    // Register after a real success. Never trust content supplied by a page
    // or turn a bare error code into a navigation success.
    // Already cached pages may return even after the preference changes.
    property bool watchedHistory: false
    function rememberPage() {
        if (clearingSession || closingSession || !/^https?:\/\//i.test(String(url))) return
        if (evaluateJavaScript(HistoryCache.watch(loadedFromForm, documentResponse), null,
                               WebEngineScript.ApplicationWorld)) watchedHistory = true
    }
    Timer {
        id: historyDeadline
        property int generation: -1
        property string location: ""
        interval: 2000
        onTriggered: {
            if (generation === browser.navigationGeneration && browser.replacementLoadPending
                    && !browser.closingSession) browser.loadFailed(location, 0)
        }
    }
    function checkHistoryReturn(info) {
        if (!watchedHistory || info.errorCode !== 0 || info.errorDomain !== 0 || info.isErrorPage
                || info.isDownload || loading || !replacementLoadPending || stopRequested || rendererLost
                || clearingSession || closingSession || discarded || String(info.url) !== String(url)) return false
        const target = String(url)
        const generation = navigationGeneration
        documentCheck.stop()
        historyDeadline.generation = generation
        historyDeadline.location = target
        historyDeadline.restart()
        if (evaluateJavaScript(HistoryCache.consume, function(result) {
            if (generation !== browser.navigationGeneration || !browser.replacementLoadPending
                    || !historyDeadline.running || browser.closingSession) return
            historyDeadline.stop()
            if (!browser.loading && !browser.clearingSession && !browser.stopRequested
                    && target === String(browser.url) && typeof result?.form === "boolean"
                    && (result.url === target || String(FeriaBrowserPolicy.navigationUrl(result.url)) === target))
                browser.loadedDocument(target, null, result)
            else browser.loadFailed(target, 0)
        }, WebEngineScript.ApplicationWorld)) return true
        historyDeadline.stop()
        return false
    }
    function loadedDocument(location, response, restored) {
        if (!replacementLoadPending || loading || location !== String(url)) return
        requestsController.screenAccess.replaced()
        stopRequested = false
        historyDeadline.stop()
        documentCheck.stop()
        rendererLost = false
        downloadSource = null
        if (restored) formSubmission = restored.form
        loadedFromForm = formSubmission
        documentResponse = restored ? restored.response : response
        fromHistoryCache = !!restored
        documentReady = true
        if (historyCache && !restored) rememberPage()
        applyAppMode()
        if (clearingSession) {
            evaluateJavaScript(Session.clearStorage)
            cleanupPoll.start()
        }
        // Qt's DidStartNavigation excludes same-document navigation. Only
        // its successful main-document completion releases old barriers.
        replacementLoadPending = false
        settleNewestNavigation("succeeded", "native-history", "navigation-completed")
        documentReplaced(navigationGeneration)
        mainDocumentLoaded(location)
        applyPresentationActivity()
        // A completed listener may begin cleanup synchronously. Inspect the
        // current load before notifying it, so about:blank is never cleaned.
        completed(location, true)
    }
    function loadFailed(location, code) {
        historyDeadline.stop()
        downloadSource = null
        // An older aborted request can trail a newer main-frame start.
        // Preserve that newer load's gate, without treating the abort as success.
        if (!loading || (code !== 3 && code !== -3))
            replacementLoadPending = false
        ++navigationGeneration
        ++javascriptEpoch
        documentCheck.stop()
        documentReady = false
        if (clearingSession) { cleanupPoll.stop(); clearingSession = false; localSessionCleared(false) }
        documentLoadUnsuccessful(navigationGeneration, location)
        settleNewestNavigation(code === 3 || code === -3
            ? "cancelled" : "failed", "load-unsuccessful",
            code === 3 || code === -3
                ? "superseded-by-navigation" : "navigation-failed")
        if (code === 3 || code === -3) {
            // ERR_ABORTED: a superseded navigation or a deliberate stop.
            // A superseded load must not overwrite the state of the load
            // that replaced it, and a stop leaves the previous page usable
            // — neither is an open failure.
            if (stopRequested) { stopRequested = false; completed(location, true) }
            return
        }
        completed(location, false)
    }
    onLoadingChanged: function(info) {
        if (closingSession) return
        if (!loading && info.status !== WebEngineView.LoadStartedStatus) requestedOrigin = ""
        if (adoptingWindowRequest) {
            // Qt initialization reports the original adopted content, including
            // a silent about:blank popup. Preserve its adoption observation;
            // this is not a reconstructed main-document load or recovery.
            if (!rendererLost && info.status === WebEngineView.LoadSucceededStatus)
                completed(String(info.url), true)
            return
        }
        if (info.status === WebEngineView.LoadStartedStatus) {
            historyDeadline.stop()
            fromHistoryCache = false
            contextMenuController.cancel()
            fullScreenActive = false
            stopRequested = false
            ++navigationGeneration
            ++javascriptEpoch
            downloadSource = documentReady && !replacementLoadPending && !clearingSession && !rendererLost
                ? documentResponse : null
            replacementLoadPending = true
            documentReady = false
            if (!rendererLost) documentCheck.restart()
            started(String(info.url))
        }
        else if (info.status === WebEngineView.LoadSucceededStatus) {
            loadedDocument(String(info.url), FeriaBrowserPolicy.documentResponse(info), null)
        } else if (info.status === WebEngineView.LoadStoppedStatus) {
            // stop() ends the load as "stopped" (errorCode -3 observed), not as
            // a failure: the previous page — or the initial blank document —
            // remains usable, which is not an open failure. A stopped callback
            // that trails a newer load is superseded and must not overwrite the
            // replacing load's state.
            if (!stopRequested && loading) return
            // A Content-Disposition response stops the requested navigation,
            // leaving the original document in place. Keep the generation
            // barrier for callbacks and don't record a visit to the file.
            const retained = info.isDownload === true && !stopRequested && !loading && !rendererLost
                && !discarded && !clearingSession && !!downloadSource
            // A typed URL may already be visible at LoadStarted. After
            // conversion to a download the view reports the live URL again.
            const location = info.isDownload ? String(url) : String(info.url)
            replacementLoadPending = false
            settleNewestNavigation("cancelled", "load-stopped",
                info.isDownload ? "download-requested" : "user-stop-requested")
            stopRequested = false
            ++navigationGeneration
            ++javascriptEpoch
            documentCheck.stop()
            if (retained) {
                documentResponse = downloadSource
                formSubmission = loadedFromForm
            }
            downloadSource = null
            documentReady = retained
            if (clearingSession) { cleanupPoll.stop(); clearingSession = false; localSessionCleared(false) }
            documentLoadUnsuccessful(navigationGeneration, String(info.url))
            // A stopped load is a cancellation, never a successful
            // intended-document load: report false with a distinct stopped
            // signal so the shell keeps the usable-page UX.
            stopped(location)
            completed(location, false)
        } else if (info.status === WebEngineView.LoadFailedStatus) {
            // A replacement renderer may commit an HTTP error document
            // or Chromium's own error page. Show it while keeping this
            // navigation unsuccessful. An abort has no such document.
            if (rendererLost && !loading && replacementLoadPending && renderProcessPid > 0
                    && String(info.url) === String(url) && !info.isDownload
                    && (info.isErrorPage || (info.errorDomain === WebEngineLoadingInfo.HttpStatusCodeDomain
                        && info.errorCode >= 400 && info.errorCode < 600)))
                rendererLost = false
            if (!checkHistoryReturn(info)) loadFailed(String(info.url), info.errorCode)
        }
    }
    Timer {
        id: documentCheck
        interval: 500
        repeat: true
        onTriggered: {
            // A background renderer may not answer until its navigation
            // commits. Queue at most one poll, even during a long restore.
            // User commands, cancellation and real load signals stay live.
            if (browser.pendingJavaScript || browser.clearingSession || !browser.settings.javascriptEnabled) return
            // A provisional address can still have the old main frame. Its
            // reply is unusable and may be lost when the renderer changes.
            if (!browser.mainFrame.isValid || String(browser.mainFrame.url) !== String(browser.url)) return
            var generation = browser.navigationGeneration
            browser.evaluateJavaScript("({ready:document.readyState !== 'loading' && !!document.body && document.body.childElementCount > 0,url:location.href})", function(result) {
                if (browser.rendererLost || browser.closingSession || generation !== browser.navigationGeneration || !result || result.ready !== true
                        || String(result.url) !== String(browser.url)) return
                documentCheck.stop()
                browser.documentReady = true
                browser.applyAppMode()
            })
        }
    }
    onRenderProcessTerminated: function(status, exitCode) {
        requestedOrigin = ""
        requestsController.screenAccess.replaced()
        // A terminal can arrive while live-close callbacks are still draining.
        // Those requests can no longer answer; retire them and release once.
        if (closingSession) {
            invalidateJavaScriptTickets()
            ++javascriptEpoch
            documentCheck.stop(); cleanupPoll.stop(); freezeTimer.stop()
            notifySafeToDestroy()
            return
        }
        // Routine renderer retirement stays quiet. The close controller still
        // receives the original engine signal independently.
        if (status === WebEngineView.NormalTerminationStatus) return
        // Generation changes synchronously request media invalidation scripts.
        // Latch first so none can be admitted to a renderer that has terminated.
        rendererLost = true
        fullScreenActive = false
        // Qt Quick can retain unanswered native callbacks until adapter disposal.
        // Retire this terminal's tickets, never live-close or new-renderer work.
        invalidateJavaScriptTickets()
        // Same activity, new engine generation: nothing admitted for the dead
        // renderer can be redeemed against the one that replaces it.
        runtime.rendererLost(browser)
        ++navigationGeneration
        ++javascriptEpoch
        ++presentationSerial
        documentCheck.stop()
        cleanupPoll.stop()
        freezeTimer.stop()
        replacementLoadPending = false
        documentReady = false
        if (clearingSession) { clearingSession = false; localSessionCleared(false) }
        message("The page renderer is unavailable. Reload to open a new document; unsaved page state may be lost.")
        completed(String(url), false)
    }
    onFullScreenRequested: function(request) {
        if ((secondaryPane || screenRequestOpen || screenAccessOrigin) && request.toggleOn) {
            request.reject()
            return
        }
        request.accept()
        fullScreenActive = request.toggleOn
    }
    onNewWindowRequested: function(request) {
        if (secondaryPane) return
        if (!request.userInitiated) { message("Popup blocked"); return }
        // Retained spaces use the deck's canonical same-profile destination and
        // disposable native host, including dialogs. Legacy cleaner views keep
        // their separate compatibility popup path.
        if (sharedProfile) {
            // Synchronous one-shot capability: no Qt request object survives
            // dispatch, and observers cannot replay a handled request afterward.
            windowAdmission = {request: request, profile: profile, sessionId: accountSessionId,
                documentGeneration: navigationGeneration, serial: ++windowAdmissionSerial, consumed: false}
            try { tabRequested(request) }
            finally { windowAdmission = null }
        } else openPopup(request)
    }
    function openPopup(request) {
        if (!FeriaBrowserPolicy.allowsNavigation(String(request.requestedUrl || "about:blank"))) return
        var popup = popupComponent.createObject(browser, { "sharedProfile": browser.profile })
        if (!popup) return
        popups = popups.concat([popup])
        request.openIn(popup.view)
        if (request.requestedGeometry.width > 0 && request.requestedGeometry.height > 0) {
            popup.width = Math.max(320, Math.min(1600, request.requestedGeometry.width))
            popup.height = Math.max(240, Math.min(1000, request.requestedGeometry.height))
        }
        popup.show()
    }
    onSuppressedChanged: {
        if (suppressed) {
            contextMenuController.cancel()
            var windows = popups.slice()
            for (var i = 0; i < windows.length; ++i) windows[i].close()
        }
    }
    Component.onCompleted: {
        FeriaBrowserPolicy.registerRuntimeView(browser)
        FeriaBrowserPolicy.registerRuntimeProfile(profile)
        requestsController.blockStoredNotifications()
    }
    Component.onDestruction: {
        contextMenuController.cancel()
        invalidateJavaScriptTickets()
        var ids = Object.keys(pendingNavOps)
        for (var i = 0; i < ids.length; ++i)
            settleNavOperation(ids[i], "invalidated", "teardown", "", {})
        var windows = popups.slice()
        for (var j = 0; j < windows.length; ++j) windows[j].destroy()
    }
    Component {
        id: popupComponent
        Window {
            id: popup
            title: popupView.title || "Feria"
            width: 900
            height: 700
            required property var sharedProfile
            readonly property alias view: popupView
            onClosing: {
                browser.popups = browser.popups.filter(function(item) { return item !== popup })
                destroy()
            }
            WebEngineView {
                id: popupView
                anchors.fill: parent
                profile: popup.sharedProfile
                readonly property string accountSessionId: browser.accountSessionId
                readonly property string accountVisitToken: browser.accountVisitToken
                Component.onCompleted: FeriaBrowserPolicy.registerRuntimeView(popupView)
                settings.javascriptCanOpenWindows: true
                onNavigationRequested: function(request) {
                    if (!FeriaBrowserPolicy.allowsNavigation(request.url)) request.reject()
                }
                onNewWindowRequested: function(request) {
                    if (request.userInitiated) browser.openPopup(request)
                }
                FeriaBrowserRequests {
                    browser: popupView
                    permissionGroup: requestsController.permissionGroup
                    onMessage: (text) => browser.message(text)
                }
                onWindowCloseRequested: popup.close()
            }
        }
    }
}
