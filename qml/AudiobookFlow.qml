import QtQuick
import QtQuick.Controls
import "audiobook" as Audiobook
import "AudiobookShelfApi.js" as ShelfApi
import "BiblioApi.js" as BiblioApi
import "AudiobookFlowData.js" as FlowData
import "AudiobookBridgeData.js" as Bridge
import "AudiobookSmartDownload.js" as SmartDownload
import "AudiobookReleases.js" as Releases
import "ExtensionsCatalog.js" as ExtensionCatalog
import "EssentialInstall.js" as EssentialInstall

FocusScope {
    id: flow

    property var world: null
    property var shellFocus: null
    readonly property bool televisionMode: flow.Window.window?.televisionMode === true
    property var catalog: (typeof AudiobookCatalog !== "undefined") ? AudiobookCatalog : null
    property var vaultLibrary: (typeof VaultLibrary !== "undefined") ? VaultLibrary : null
    property var collectionStore: (typeof Collection !== "undefined") ? Collection : null
    property var extensions: (typeof Extensions !== "undefined") ? Extensions : null
    property var downloads: (typeof Audiobooks !== "undefined") ? Audiobooks : null
    property var streams: (typeof AudiobookStreams !== "undefined") ? AudiobookStreams : null
    property var failedStreams: ({})
    property var matcher: (typeof AudiobookRecordingMatcher !== "undefined") ? AudiobookRecordingMatcher : null
    property var abb: Releases.adapter(typeof TankorentSites !== "undefined" ? TankorentSites : null)
    property var session: null
    // The host activates the window before loading media, so the outgoing
    // window releases the shared engine before the next one starts.
    property var openPlayerWindow: null
    signal parkPlayer()
    signal closePlayer()
    readonly property bool showingPlayer: currentPage?.objectName === "audiobookListenPage"
    property var ebookLibrary: []
    property string returnSessionId: ""
    property Item backdrop: null
    property bool androidHost: Qt.platform.os === "android"
    property real dockClearance: 0
    readonly property real androidDockInset: androidHost ? dockClearance : 0
    readonly property bool abbEnabled: ExtensionCatalog.abbEnabled(extensions)
    readonly property bool active: routeStack.depth > 0
    readonly property alias currentPage: routeStack.currentItem
    readonly property bool replacingDownload: !!currentPage && currentPage.replacesStalledDownload === true

    signal openExtensionsRequested()
    signal readRequested(string path, var book)
    signal readAlongRequested(var ebook, string recordingKey)
    signal returnToReaderRequested(string id)
    signal returnToVaultRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal quitRequested()

    // AudioBookBay is a Tankorent site: install Tankorent, or turn AudioBookBay back on in it.
    function requestAudioBookBay(owner, resume) {
        if (ExtensionCatalog.sourceEnabled(extensions, "colosseum.well.indexers")) {
            if (extensions?.tankorentAbbSelected === false && extensions.setTankorentAbbSelected?.(true)) {
                if (resume) resume()
                return
            }
            flow.openExtensionsRequested()
        } else if (!EssentialInstall.request(owner, flow.Window.window, "colosseum.well.indexers", resume)) {
            flow.openExtensionsRequested()
        }
    }

    property int downloadsRevision: 0
    readonly property var activeDownloads: (downloadsRevision, downloads ? downloads.activeDownloads() : [])

    visible: active
    focus: active
    signal titleMatchRequested(var book)

    function openWork(workId, recordingId, item, cataloguePin) {
        const download = item && item.recordingKey && item.downloaded !== false && !item.missing ? item : null
        const pin = cataloguePin && cataloguePin.workId === workId && cataloguePin.recordingId === recordingId
            && cataloguePin.title ? cataloguePin : null
        if (!workId && !download) return
        if (flow.televisionMode && !flow.active && flow.shellFocus)
            flow.shellFocus.remember(flow)
        routeStack.pushItem(bookPage, { workId: String(workId || ""), recordingId: String(recordingId || ""),
                            download: download, cataloguePin: pin }, StackView.Immediate)
    }

    function openVaultCopy(fileId, copy, cover, synopsis) {
        clear()
        routeStack.pushItem(bookPage, {
            workId: "", vaultFileId: fileId, vaultTitle: copy.title, vaultAuthor: copy.author,
            vaultCover: cover || "", vaultSynopsis: synopsis || ""
        }, StackView.Immediate)
    }

    function openVaultListen(item, fallbackCover) {
        const copy = vaultLibrary && item ? vaultLibrary.audiobookCopy(item.fileId) : null
        if (!copy || copy.recordingKey !== item.recordingKey) return
        const work = Bridge.findVaultWork(catalog, copy)
        playVaultCopy(item.fileId, copy, work, Bridge.vaultCoverSources(work, copy, fallbackCover)[0] || "", false)
    }

    function vaultCopiesFor(workId) {
        if (!workId || !vaultLibrary || !catalog) return []
        vaultLibrary.revision
        catalog.revision
        return Bridge.vaultCopiesForWork(catalog, vaultLibrary, catalog.work(workId) || {})
    }

    function playVaultFromHero(fileId, copy, fallbackCover) {
        const work = Bridge.findVaultWork(catalog, copy)
        const cover = Bridge.vaultCoverSources(work, copy, fallbackCover)[0] || ""
        return playVaultCopy(fileId, copy, work, cover, true)
    }

    function playVaultCopy(fileId, copy, work, cover, direct) {
        if (!session || !copy.available || !copy.recordingKey) return false
        const recording = Bridge.vaultRecordingFacts(work, copy)
        const route = Object.assign({}, copy, { vaultFileId: fileId, workId: work.id || work.workId || "",
            coverUrl: cover, narrators: recording.narrators })
        // The catalogue work supplies the book context. Its unrelated recording
        // facts must not replace the exact local source chosen by the listener.
        const context = Object.assign({}, work, { recordings: [] })
        return requestPlayer(route, FlowData.playerBook(route, context), null, direct)
    }

    function openReplacement(key, attempt) {
        if (!downloads || replacingDownload || !attempt) return false
        const row = downloads.activeDownloads().find(job => job.state === "failed"
            && job.id === key && job.attempt === attempt)
        if (!row || !row.pairKey || !row.title || (!row.author && !row.workId)) return false
        routeStack.pushItem(replacementPage, { stalled: row }, StackView.Immediate)
        return true
    }

    function playable(key) {
        return !!key && ((!!downloads && downloads.isDownloaded(key)) || (!!streams && streams.has(key)))
    }

    // Plays a release out of its torrent; nothing is downloaded to the library.
    function listenLive(request) {
        return !!streams && streams.remember(request) && openListen(request.recordingKey, request)
    }

    function openListen(recordingKey, item, jump) {
        if (!session || !downloads || !playable(recordingKey)) return false
        const owned = downloads.downloadedAudiobooks().find(row => row.recordingKey === recordingKey)
            || (streams ? streams.entry(recordingKey) : null)
        const route = Object.assign({}, item || {}, owned || {}, { recordingKey: recordingKey })
        const work = !route.bundle && route.workId && catalog ? catalog.work(route.workId) : {}
        return requestPlayer(route, FlowData.playerBook(route, work), jump, false)
    }

    function requestPlayer(route, book, jump, direct) {
        if (openPlayerWindow) return openPlayerWindow(route, book, jump, direct)
        return showPlayer(route, book, jump, direct, false)
    }

    function showPlayer(route, book, jump, direct, parked) {
        const recordingKey = route.recordingKey
        if (!route.vaultFileId && !playable(recordingKey)) return false
        if (route.vaultFileId) {
            if (!session.openFor(recordingKey, book, parked, route.files)) return false
        } else if (!session.ready || session.activePairKey !== recordingKey || session.loadError) {
            session.openFor(recordingKey, book, parked)
        }
        if (session.activePairKey !== recordingKey || (!route.vaultFileId && !session.ready)) return false
        if (direct) {
            clear()
            if (!parked) session.play()
        }
        if (currentPage && currentPage.objectName === "audiobookListenPage") {
            if (currentPage.route.recordingKey !== recordingKey) currentPage.route = route
            currentPage.listeningJump = jump || null
            return true
        }
        routeStack.pushItem(playerPage, { route: route, listeningJump: jump || null }, StackView.Immediate)
        return true
    }

    function refreshPlayerRoute() {
        if (currentPage && currentPage.objectName === "audiobookListenPage" && session && session.ready
                && currentPage.route.recordingKey !== session.activePairKey)
            openListen(session.activePairKey)
    }

    function toggleSaved(workId, recordingId, title, author, cover) {
        if (!collectionStore || !workId) return
        const id = "audiobook:" + workId
        if (collectionStore.has("biblio", id)) collectionStore.remove("biblio", id)
        else collectionStore.add("biblio", {
            id: id, type: "audiobook", title: title, cover: cover,
            payload: { kind: "audiobook", workId: workId, recordingId: recordingId || "",
                       author: author, cover: cover }
        })
    }

    function browse(method, key, title) {
        if (key)
            routeStack.pushItem(cataloguePage, { pin: { method: method, key: key, title: title } },
                                StackView.Immediate)
    }

    function back() {
        const page = currentPage
        if (page?.sourceMode && page.closeSources()) return
        if (page && page.objectName === "audiobookListenPage" && page.chaptersOpen) {
            page.chaptersOpen = false
            return
        }
        if (showingPlayer && openPlayerWindow) { closePlayer(); return }
        leavePage(true)
    }

    function leavePage(restore) {
        const page = currentPage
        if (routeStack.depth > 1) routeStack.popCurrentItem(StackView.Immediate)
        else {
            const reader = returnSessionId
            const vaultCopy = page && (page.vaultFileId || (page.route && page.route.vaultFileId))
            clearStack(restore && flow.televisionMode && !reader && !vaultCopy)
            if (!restore) return
            if (reader) returnToReaderRequested(reader)
            else if (vaultCopy) returnToVaultRequested()
        }
    }

    function clear(restoreOpener) {
        if (showingPlayer && openPlayerWindow) parkPlayer()
        clearStack(restoreOpener)
    }

    function clearStack(restoreOpener) {
        const restore = restoreOpener && flow.shellFocus && flow.shellFocus.openers.has(flow)
        if (currentPage && typeof currentPage.cancelSourceLookup === "function")
            currentPage.cancelSourceLookup()
        returnSessionId = ""
        routeStack.clear(StackView.Immediate)
        if (restore) flow.shellFocus.restore(flow)
        else if (flow.shellFocus) flow.shellFocus.discard(flow)
    }

    Connections {
        target: flow.downloads
        ignoreUnknownSignals: true
        function onActiveCountChanged() { ++flow.downloadsRevision }
        function onDownloadPathsChanged() { ++flow.downloadsRevision }
        function onFailuresChanged() { ++flow.downloadsRevision }
        function onResolving(key) { ++flow.downloadsRevision }
        function onProgress(key, received, total) { ++flow.downloadsRevision }
        function onRemoved(key) { ++flow.downloadsRevision }
        function onFinished(key, path) { ++flow.downloadsRevision }
        function onFailed(key, reason) { ++flow.downloadsRevision }
    }

    Connections {
        target: flow.streams
        ignoreUnknownSignals: true
        function onReady(key) { flow.failedStreams = Object.assign({}, flow.failedStreams, { [key]: false }) }
        function onFailed(key) { flow.failedStreams = Object.assign({}, flow.failedStreams, { [key]: true }) }
    }

    Connections {
        target: flow.world
        function onAudiobookRequested(item) {
            if (!item) return
            if ((item.downloaded || item.bundle) && flow.openListen(item.recordingKey, item)) return
            if (item.bundle) return
            const workId = item.workId || (!item.recordingId ? item.id : "")
            if (workId || item.recordingKey) flow.openWork(workId, item.recordingId, item)
            else if (!item.recordingId && item.title) flow.titleMatchRequested(item)
        }
        function onAudiobookGenreRequested(genre) { flow.browse("genre", genre, ShelfApi.genreTitle(genre)) }
        function onAudiobookShelfRequested(key) {
            const shelf = (flow.catalog ? flow.catalog.shelves() : []).find(row => row.key === key)
            if (shelf) flow.browse("shelf", key, shelf.title)
        }
    }

    MouseArea {
        anchors.fill: parent
        onWheel: (wheel) => wheel.accepted = true
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#0c0f18" }
            GradientStop { position: 1; color: "#06070b" }
        }
    }

    StackView {
        id: routeStack
        anchors.fill: parent
        // Android pages and the book page reserve the dock inside their content.
        anchors.bottomMargin: flow.androidHost || currentItem?.objectName === "biblioBookDetail"
                ? 0 : flow.dockClearance
    }

    // The same page a book opens on, fed from the audiobook catalogue.
    Component {
        id: bookPage
        BiblioBook {
            id: detail
            property string workId
            property string recordingId
            property var download: null
            property var cataloguePin: null
            property string vaultFileId
            property string vaultTitle
            property string vaultAuthor
            property string vaultCover
            property string vaultSynopsis
            readonly property var vaultCopy: vaultFileId && flow.vaultLibrary
                ? (flow.vaultLibrary.revision, flow.vaultLibrary.audiobookCopy(vaultFileId)) : ({})
            property string catalogueStatus
            androidHost: flow.androidHost
            backdrop: flow.backdrop
            contentBottomInset: flow.dockClearance
            extensionsRef: flow.extensions
            audiobooksRef: flow.downloads
            audioStreamsRef: flow.streams
            audioSessionRef: flow.session
            audiobookCatalog: flow.catalog
            vaultLibrary: flow.vaultLibrary
            collectionRef: flow.collectionStore
            failedStreams: flow.failedStreams
            audioCopies: vaultFileId ? (vaultCopy.recordingKey ? [vaultCopy] : []) : flow.vaultCopiesFor(workId)
            audiobookBridge: {
                flow.downloadsRevision
                if (flow.catalog) flow.catalog.revision
                return Bridge.describe(flow.catalog, flow.downloads, book, { recordingKey: download?.recordingKey || "" })
            }

            function refresh() {
                if (!workId && !download && !vaultFileId) return
                const catalog = flow.catalog
                let work
                if (vaultFileId) {
                    const matched = Bridge.findVaultWork(catalog, vaultCopy)
                    workId = matched.id || matched.workId || ""
                    work = workId ? matched : { title: vaultTitle, authors: vaultAuthor ? [vaultAuthor] : [],
                                                description: vaultSynopsis }
                } else {
                    const found = catalog && workId ? catalog.work(workId) || {} : {}
                    work = found.id || found.workId ? found : download || cataloguePin || {}
                }
                const editions = Array.from(work.recordings || [])
                const edition = editions.find(row => row.id === recordingId) || cataloguePin || editions[0] || download || {}
                const cover = vaultFileId ? Bridge.vaultCoverSources(work, vaultCopy, vaultCover)[0] || ""
                    : work.coverUrl || work.cover || edition.coverUrl || edition.cover || ""
                const series = work.series?.[0]
                const next = {
                    id: "audio:" + (workId || vaultFileId || download?.recordingKey || ""),
                    audiobookWorkId: workId, title: work.title || "", author: FlowData.authorFor(work),
                    pairKey: work === download && download.pairKey || FlowData.pairFor(work),
                    cover: cover, audioCover: cover, synopsis: work.description || "",
                    narrators: FlowData.names(vaultCopy.workEvidence?.narrator || edition.narrators),
                    volumeNumber: series?.numberText || "",
                    seriesContext: series?.id ? { id: series.id, name: series.name, volumes: [] } : null
                }
                if (JSON.stringify(next) !== JSON.stringify(book)) book = next
                authorPeople = Array.from(work.authors || []).filter(person => person?.name)
                const state = workId && catalog?.remoteQueryState?.("work", [workId])
                catalogueStatus = next.title ? "" : (state ? state.pending : catalog?.remotePending?.())
                    ? qsTr("Loading audiobook…") : qsTr("This audiobook is unavailable right now.")
            }

            Component.onCompleted: refresh()
            onVaultCopyChanged: if (vaultFileId) refresh()
            property bool tvEntryVisited: false
            StackView.onActivated: {
                forceActiveFocus()
                if (flow.televisionMode && flow.shellFocus && !tvEntryVisited) {
                    tvEntryVisited = true
                    flow.shellFocus.enter(detail)
                }
            }
            Connections {
                target: flow.catalog && flow.catalog.revisionChanged !== undefined ? flow.catalog : null
                ignoreUnknownSignals: true
                function onRevisionChanged() { detail.refresh() }
                function onReadyChanged() { detail.refresh() }
                function onRequestFailed() { if (detail.catalogueStatus.length) detail.refresh() }
            }
            onVolumeRequested: volume => {
                const id = volume.audiobookWorkId || ""
                if (id && id === workId) return
                if (vaultFileId && id) { flow.openWork(id); return }
                download = null
                cataloguePin = null
                recordingId = ""
                workId = id
                if (id) refresh()
                else { authorPeople = []; book = BiblioApi.bookForRoute(volume) }
            }
            onAuthorRequested: (personId, name) => flow.browse("byPerson", personId, name)
            onAudiobookBridgeRequested: bridge => flow.openListen(bridge.recordingKey, {
                workId: bridge.workId, recordingId: bridge.recordingId, pairKey: bridge.pairKey,
                title: book.title, author: book.author, coverUrl: sleeveCover
            })
            onAudiobookListenRequested: request => flow.listenLive(request)
            onAudioCopyRequested: copy => flow.openVaultListen(copy, vaultCover)
            onReadRequested: (path, book) => flow.readRequested(path, book)
            onReadAlongRequested: (ebook, key) => flow.readAlongRequested(ebook, key)
            onOpenExtensionsRequested: flow.openExtensionsRequested()
            onBackRequested: flow.back()
            onMinimizeRequested: flow.minimizeRequested()
            onFullscreenRequested: flow.fullscreenRequested()
            onCloseRequested: flow.quitRequested()

            Text {
                anchors.centerIn: parent
                visible: detail.catalogueStatus.length > 0
                text: detail.catalogueStatus
                color: "#a5a7b0"
                font.pixelSize: 15
            }
        }
    }

    Component {
        id: replacementPage
        Audiobook.AudiobookSourcesPage {
            id: replacement
            contentBottomInset: flow.androidDockInset
            required property var stalled
            readonly property bool replacesStalledDownload: true
            readonly property bool currentFailure: flow.activeDownloads.some(job => job.state === "failed"
                && job.id === stalled.id && job.attempt === stalled.attempt)
            readonly property bool canSearch: currentFailure && flow.abbEnabled
            readonly property var work: {
                if (!flow.catalog) return {}
                flow.catalog.revision
                return SmartDownload.recoveryWork(flow.catalog, stalled)
            }
            readonly property string lookupIdentity: JSON.stringify([work.id, workTitle, workAuthor, work.series])
            property string searchedIdentity: ""
            property var lookup: null
            property int generation: 0
            property var result: ({ state: "searching", rows: [] })
            workTitle: work.title || stalled.title
            workAuthor: FlowData.authorFor(work) || stalled.author
            artwork: work.coverUrl || work.cover || ""
            backTip: qsTr("Back to Downloads")
            backdrop: flow.backdrop
            providerStates: ({ abb: !currentFailure
                ? { state: "empty", message: qsTr("This stalled download is no longer in Downloads."), rows: [] }
                : flow.abbEnabled ? result : { state: "disabled", rows: [] } })
            recordingStatus: (key) => {
                flow.downloadsRevision
                const state = FlowData.status(flow.downloads, key, false).state
                return state === "done" ? "downloaded" : state === "failed" ? "none" : state
            }

            function cancelSourceLookup() {
                ++generation
                const cancel = lookup
                lookup = null
                if (cancel) cancel()
            }

            function search() {
                if (!canSearch || lookup) return
                searchedIdentity = lookupIdentity
                selectionError = ""
                if (!flow.abb) {
                    result = { state: "error", rows: [] }
                    return
                }
                if (!workAuthor) {
                    result = { state: "empty", message: qsTr("The author is needed to find another release."), rows: [] }
                    return
                }
                result = { state: "searching", rows: [] }
                const requestGeneration = ++generation
                const cancel = SmartDownload.resolve(flow.abb, flow.matcher, {
                    workId: stalled.workId || "", title: workTitle, author: workAuthor, pairKey: stalled.pairKey,
                    lookupTitle: work.title || SmartDownload.legacyTitle(stalled.title).title,
                    targetRecordingId: stalled.audiosiloRecordingId, recordings: work.recordings || [],
                    series: work.series || [], alternateTo: stalled
                }, function(response) {
                    if (requestGeneration !== replacement.generation || !replacement.canSearch) return
                    replacement.lookup = null
                    replacement.result = response.rows.length ? { state: "results", rows: response.rows }
                        : response.error ? { state: "error", error: response.error, rows: [] }
                        : { state: "empty", message: qsTr("No other releases found for this audiobook."), rows: [] }
                })
                if (requestGeneration === generation && result.state === "searching") lookup = cancel
            }

            StackView.onActivated: search()
            StackView.onDeactivating: cancelSourceLookup()
            Component.onDestruction: cancelSourceLookup()
            onCanSearchChanged: {
                if (!canSearch) cancelSourceLookup()
                else if (StackView.status === StackView.Active) search()
            }
            onLookupIdentityChanged: Qt.callLater(function() {
                if (replacement.StackView.status !== StackView.Active || !replacement.canSearch
                        || replacement.searchedIdentity === replacement.lookupIdentity) return
                replacement.cancelSourceLookup()
                replacement.search()
            })
            onBackRequested: flow.back()
            onRetryRequested: search()
            onExtensionsRequested: flow.requestAudioBookBay(replacement)
            onSourcePicked: row => {
                if (flow.currentPage !== replacement || !canSearch || !row.request) return
                if (flow.downloads.replaceStalledDownload(stalled.id, stalled.attempt, row.request)) flow.back()
                else selectionError = qsTr("This release could not be queued.")
            }
        }
    }

    Component {
        id: playerPage
        Audiobook.AudiobookListenPage {
            id: player
            required property var route
            session: flow.session
            backToVault: !!route.vaultFileId && routeStack.depth === 1
            contentTop: 75
            contentBottomInset: flow.androidDockInset
            androidHost: flow.androidHost
            readonly property var ebook: Bridge.ownedEbook(Object.assign({}, route, book), flow.ebookLibrary)
            ebookAvailable: !!ebook
            saveAvailable: !!flow.collectionStore && !!route.workId && !route.bundle
            saved: saveAvailable && (flow.collectionStore.revision,
                flow.collectionStore.has("biblio", "audiobook:" + route.workId))
            book: {
                if (route.bundle || !route.workId || !flow.catalog) return FlowData.playerBook(route, {})
                flow.catalog.revision
                return FlowData.playerBook(route, flow.catalog.work(route.workId))
            }
            StackView.onActivated: forceActiveFocus()
            onBookChanged: if (session && route && session.activePairKey === route.recordingKey) session.book = book
            onBackRequested: flow.back()
            onMinimizeRequested: flow.parkPlayer()
            onFullscreenRequested: flow.fullscreenRequested()
            onQuitRequested: flow.closePlayer()
            onReadAlongRequested: if (ebookAvailable) {
                listeningJump = null
                flow.readAlongRequested(ebook, route.recordingKey)
            }
            onSaveToggled: flow.toggleSaved(route.workId, route.audiosiloRecordingId || route.recordingId,
                                            bookTitle, book.author, book.cover)
        }
    }

    Component {
        id: cataloguePage
        TheatreSeeAllPage {
            contentBottomInset: flow.androidDockInset
            emptyMessage: qsTr("No audiobooks found.")
            fitArtwork: true
            pageLoader: (pin, page, limit, options, done) => ShelfApi.loadPage(flow.catalog, pin, page, done)
            StackView.onActivated: forceActiveFocus()
            onItemRequested: (item) => flow.openWork(item.raw.workId || item.raw.id, item.raw.recordingId)
            onBackRequested: flow.back()
        }
    }
}
