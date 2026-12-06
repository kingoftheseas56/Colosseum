// Desktop Vault library. Native services own scanning, identity and durable progress.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "VaultLibraryData.js" as Data
import "LocalLibrarySources.js" as LocalSources

FocusScope {
    id: root
    objectName: "vaultPage"
    property Item backdrop: null
    property real desktopDockInset: 0
    property var adapter: ownedAdapter
    property var sidebarSettings: ownedSidebarSettings
    property string currentView: "home"
    property string currentServer: ""
    property string currentMangaKey: ""
    property string currentMusicKey: ""
    property var musicCatalogueSource: null
    readonly property var currentMusic: (adapter.audio || []).find(row => row.seriesKey === currentMusicKey) || null
    property string mangaCatalogueRequest: ""
    property var mangaCatalogueRows: []
    readonly property var currentManga: (adapter.manga || []).find(row => row.seriesKey === currentMangaKey) || null
    readonly property string mangaCatalogueTitle: currentView === "mangaChapters" && currentManga
        && currentManga.identity && String(currentManga.identity.identityId || "").startsWith("mal:")
        ? String(currentManga.identity.title || currentManga.title || "") : ""
    readonly property string mangaCatalogueKey: currentView === "mangaChapters" && currentManga
        ? currentMangaKey + "|" + mangaCatalogueTitle : ""
    onMangaCatalogueKeyChanged: refreshMangaCatalogue()
    readonly property bool mangaReviewReady: (adapter.mangaReview || []).length > 0
        && !adapter.indexing && !folderPicker.active
    onMangaReviewReadyChanged: {
        if (mangaReviewReady) Qt.callLater(root.openMangaReview)
        else if (mangaReview.opened) mangaReview.close()
    }
    property bool providerConnectionOpen: false
    property string connectionProvider: "jellyfin"
    property Item connectionInvoker: null
    property string notice: ""
    property var viewHistory: []
    property var searchOrigin: null
    property string searchQuery: ""
    property bool restoringView: false
    property int viewGeneration: 0
    property Item navigationFocus: null
    readonly property int itemCount: adapter.allItems.length
    readonly property string vaultState: adapter.indexing ? "scanning" : adapter.empty ? "empty" : "populated"
    readonly property bool cardVisible: admission.modalOpen
    readonly property bool sourcesOpen: sources.open
    readonly property bool searchViewActive: searchQuery.trim().length > 0
    readonly property bool hasHomeShelves: (adapter.readyShelfTitleCount ?? itemCount) > 0
        || adapter.heroItems.length > 0 || adapter.continueItems.length > 0
    readonly property var allShows: adapter.allItems.filter(row => row.kind === "show")
    readonly property bool updatingEmptyShelves: !hasHomeShelves
        && adapter.roots.length > 0 && adapter.localShelvesUpdating
    readonly property string libraryStatus: adapter.indexingStatus || adapter.shelfArtworkStatus
        || (updatingEmptyShelves ? qsTr("Loading Vault library…") : "")
    readonly property bool scanStripVisible: libraryStatus.length > 0 && !folderPicker.active
    readonly property var searchRows: adapter.search(searchQuery, "all", currentView === "server" ? currentServer : "")
    readonly property var selectedServer: adapter.providers.find(s => s.id === currentServer) || ({})
    signal backRequested()
    signal addFolderRequested()
    signal openMediaRequested(string path)
    signal viewWorldRequested(var identity)
    signal connectServerRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    Theme { id: theme }
    Settings {
        id: ownedSidebarSettings
        category: "vaultBrowseV1"
        property bool railExpanded: true
    }
    VaultLibraryAdapter { id: ownedAdapter }
    VaultMusicSources {
        id: musicSources
        source: root.musicCatalogueSource
        onMatched: (groupKey, album, copies) => {
            if (root.visible && root.currentView === "musicTracks" && !root.searchViewActive
                    && root.currentMusic && root.currentMusicKey === groupKey)
                root.viewWorldRequested({world: "Vinyl", groupKey: groupKey, album: album, copies: copies})
        }
    }
    function showView(view, serverId) {
        const nextView = ({ movie: "movies", show: "shows", book: "books" })[view] || view
        if (nextView === "comic" || nextView === "comics") return
        const nextServer = view === "server" ? adapter.providerKey(serverId || "") : ""
        const nextManga = view === "mangaChapters" ? String(serverId || "") : ""
        const nextMusic = view === "musicTracks" ? String(serverId || "") : ""
        if (nextView === currentView && nextServer === currentServer && nextManga === currentMangaKey
                && nextMusic === currentMusicKey && !searchViewActive) return
        viewHistory.push({view: currentView, server: currentServer, mangaKey: currentMangaKey, query: searchQuery,
                          musicKey: currentMusicKey, state: captureViewState(), searchOrigin: searchOrigin})
        restoreView({view: nextView, server: nextServer, mangaKey: nextManga, musicKey: nextMusic})
    }
    function captureViewState() {
        if (content.status !== Loader.Ready) return null
        const item = content.item
        if (item.captureNavigation) return item.captureNavigation()
        return (item as Flickable) ? {y: item.contentY - item.originY, index: item.currentIndex} : null
    }
    function focusView(state, takeFocus = true) {
        const generation = ++viewGeneration
        Qt.callLater(function() {
            if (generation !== viewGeneration || content.status !== Loader.Ready) return
            const item = content.item
            if (item.restoreNavigation) item.restoreNavigation(state, takeFocus)
            else if (item as Flickable) {
                if (state && state.index !== undefined) item.currentIndex = state.index
                item.contentY = item.originY + (state ? state.y : 0)
                item.returnToBounds()
            }
            if (takeFocus && !item.activeFocus) item.forceActiveFocus(Qt.OtherFocusReason)
        })
    }
    function restoreView(entry) {
        musicSources.cancel()
        restoringView = true
        currentMangaKey = entry.mangaKey || ""
        currentMusicKey = entry.musicKey || ""
        currentView = entry.view
        currentServer = entry.server || ""
        searchOrigin = entry.searchOrigin || null
        searchQuery = bar.query = entry.query || ""
        restoringView = false
        viewReveal.restart()
        focusView(entry.state)
    }
    function updateSearch(query) {
        if (restoringView) return
        const wasSearching = searchViewActive
        if (!wasSearching && query.trim().length) {
            searchOrigin = captureViewState()
            musicSources.cancel()
        }
        searchQuery = query
        if (wasSearching && !searchViewActive) {
            focusView(searchOrigin, false)
            searchOrigin = null
        }
    }
    function rememberNavigationFocus() {
        navigationFocus = Window.window ? Window.window.activeFocusItem : null
    }
    function restoreNavigationFocus() {
        Qt.callLater(function() {
            if (!root.visible) return
            if (navigationFocus && navigationFocus.visible && navigationFocus.enabled)
                navigationFocus.forceActiveFocus(Qt.BacktabFocusReason)
            else if (content.status === Loader.Ready && !content.item.activeFocus)
                content.item.forceActiveFocus(Qt.BacktabFocusReason)
            navigationFocus = null
        })
    }
    function selectProvider(provider) {
        const entry = root.adapter.providers.find(row => row.id === provider)
        if (!entry) return
        if (entry.connected) root.showView("server", provider)
        else root.openProviderConnection(provider)
    }
    function openProviderConnection(provider) {
        if (["jellyfin", "emby", "plex"].indexOf(provider) < 0) return
        root.connectionInvoker = root.Window.window ? root.Window.window.activeFocusItem : null
        root.connectionProvider = provider
        root.providerConnectionOpen = true
    }
    function providerConnected(id) {
        const service = root.adapter.homeServers
        const connection = service ? (service.connections || []).find(row => row.id === id) : null
        if (!connection) return
        root.adapter.refresh()
        root.showView("server", connection.provider)
    }
    Connections {
        target: root.adapter
        function onProvidersChanged() {
            if (root.currentView === "server" && !root.selectedServer.connected) root.backToPreviousView()
        }
    }
    function openSearch() { bar.focusSearch() }
    function leaveSearchView() { bar.query = "" }
    // ── Android: All files access card, folder chooser, away and recovery ──
    // androidAddStep is "" | "access" | "chooser". Everything below is a no-op on desktop.
    property string androidAddStep: ""
    readonly property bool androidHost: typeof PlatformRuntime !== "undefined" && !!PlatformRuntime.android
    function androidAccessGranted() {
        return !androidHost || PlatformRuntime.allFilesAccessGranted()
    }
    // Tell the engine whether access is on, so an unreadable folder keeps its titles (away)
    // instead of reading as an empty, deleted one.
    function syncStorageAccess() {
        const lib = root.adapter.library
        if (androidHost && lib && typeof lib.setStorageAccessGranted === "function")
            lib.setStorageAccessGranted(androidAccessGranted())
    }
    function beginAndroidAddFolder() {
        syncStorageAccess()
        androidAddStep = androidAccessGranted() ? "chooser" : "access"
    }
    function requestAndroidAccess() {
        if (androidHost) PlatformRuntime.requestAllFilesAccess()
    }
    function addAndroidFolder(path) {
        androidAddStep = ""
        if (root.adapter.library && path) root.adapter.library.addFolder(path)
    }
    // Rescan on open and on return to the foreground: Android's file watching is not relied on.
    // Skipped while a player/reader is open, while a scan or a card is up, and while access is off.
    function rescanOnReturn() {
        const lib = root.adapter.library
        if (!androidHost || !lib || lib.immersive || lib.scanning || admission.modalOpen
                || root.androidAddStep !== "" || !androidAccessGranted()
                || typeof lib.rootsDetail !== "function") return
        const roots = lib.rootsDetail()
        if (roots.length) lib.rescanRoot(roots[0].path)
    }
    function onAppForeground() {
        if (!androidHost) return
        syncStorageAccess()
        if (androidAddStep === "access" && androidAccessGranted()) androidAddStep = "chooser"
        rescanOnReturn()
    }
    function openRoutine() {
        syncStorageAccess()
        admission.initialize()
        rescanOnReturn()
    }
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) root.onAppForeground() }
    }
    function handleBack() {
        if (root.androidAddStep !== "") {
            if (!(root.androidAddStep === "chooser" && androidChooser.item && androidChooser.item.handleBack()))
                root.androidAddStep = ""
            return
        }
        if (root.providerConnectionOpen && providerConnection.item) { providerConnection.item.close(); return }
        if (extrasDialog.opened) { extrasDialog.close(); return }
        if (admission.handleBack()) return
        if (identifyDialog.opened) { identifyDialog.close(); return }
        if (sources.open) { sources.close(); return }
        if (bar.query.length) {
            const origin = searchOrigin
            bar.query = ""
            focusView(origin)
            return
        }
        if (viewHistory.length) { backToPreviousView(); return }
        backRequested()
    }
    function backToPreviousView() {
        let entry = viewHistory.pop()
        while (entry && entry.view === "server"
               && !adapter.providers.some(provider => provider.id === entry.server && provider.connected))
            entry = viewHistory.pop()
        restoreView(entry || {view: "home", server: ""})
    }
    function refreshMangaCatalogue() {
        mangaCatalogueRequest = ""
        mangaCatalogueRows = currentManga && adapter.call
            ? adapter.call("importedMangaCatalogue", [currentMangaKey], []) : []
        if (mangaCatalogueRows.length) return
        if (!mangaCatalogueTitle.length || typeof Manga === "undefined" || !Manga.weebChapterCatalogue)
            return
        const id = "vault-chapters|" + Date.now() + "|" + Math.random()
        mangaCatalogueRequest = id
        Manga.weebChapterCatalogue(id, {title: mangaCatalogueTitle})
    }
    function openMangaReview() {
        if (mangaReviewReady && !mangaReview.opened) {
            mangaReview.selected = []
            mangaReview.open()
        }
    }
    Connections {
        target: typeof Manga !== "undefined" ? Manga : null
        ignoreUnknownSignals: true
        function onWeebChapterCatalogueResults(id, sourceSeriesId, chapters) {
            if (id === root.mangaCatalogueRequest) root.mangaCatalogueRows = chapters
        }
    }
    function mangaChapterRows(series, catalogue) {
        if (!series) return []
        const indexed = new Map()
        let repeats = false
        for (const chapter of catalogue) {
            const number = Number(chapter.number)
            if (!Number.isFinite(number)) continue
            if (indexed.has(number)) {
                repeats = true
                indexed.set(number, "")
            } else {
                indexed.set(number, String(chapter.name || ""))
            }
        }
        // A continuous local archive sequence cannot safely use labels from
        // a provider that restarted numbering between arcs.
        if (repeats && String(series.seriesKey || "").startsWith("manga::")) indexed.clear()
        return (series.items || []).filter(file => !!file.chapterNumber || !!file.volumeNumber).map(file => {
            const number = Number(file.chapterNumber)
            const chapter = !file.chapterEnd && indexed.get(number)
            const label = file.volumeNumber ? qsTr("Volume %1").arg(file.volumeNumber) : file.chapterEnd
                ? qsTr("Chapters %1–%2").arg(file.chapterNumber).arg(file.chapterEnd)
                : qsTr("Chapter %1").arg(file.chapterNumber)
            return Object.assign({}, file, {title: chapter || label, kind: "comic",
                cover: file.coverUrl || series.cover, poster: file.coverUrl || series.cover,
                offline: !!file.away})
        })
    }
    function openRow(row, listen = false) {
        if (!row) return
        if (row.nativeKind === "comic") {
            const identity = row.identity || ({})
            if (/^mal:[1-9][0-9]*$/.test(String(identity.identityId || ""))) {
                viewWorldRequested(Object.assign({}, identity, {
                    world: "Tankoban", vaultMangaGroupKey: row.seriesKey, vaultMangaTitle: row.title
                }))
            } else {
                showView("mangaChapters", row.seriesKey)
            }
            return
        }
        const items = row.items || []
        const firstFile = items[0]
        if (!row.serverId && firstFile && row.nativeKind === "audio" && !row.audiobook) {
            if (!String(row.seriesKey).startsWith("audio::") && items.length === 1) {
                openLocalCopy(row)
                return
            }
            showView("musicTracks", row.seriesKey)
            if (musicCatalogueSource)
                musicSources.findAlbum(row.seriesKey, row.matchTitle || row.title, row.author,
                    adapter.call("musicAlbumEvidence", [row.seriesKey], []))
            return
        }
        if (!row.serverId && firstFile && (row.nativeKind === "book" || row.nativeKind === "audio")) {
            const identityId = row.identified && row.identity ? row.identity.identityId : ""
            const book = row.nativeKind === "book"
            const selectedFile = book && identityId
                ? items.find(file => file.identityId === identityId && !file.identitySuppressed) || firstFile
                : firstFile
            viewWorldRequested({
                world: "Biblio", medium: row.nativeKind, fileId: selectedFile.id,
                fileIds: book && items.length > 1 ? items.map(file => file.id).filter(Boolean) : [],
                audiobook: row.audiobook, listen: listen,
                path: selectedFile.path, offline: row.offline, title: row.title, author: row.author,
                coverUrl: row.coverUrl, synopsis: row.synopsis, identityId: identityId
            })
            return
        }
        if (!row.serverId && row.nativeKind === "video" && row.identity && row.identity.identityId) {
            viewWorldRequested(row.identity)
            return
        }
        if (row.offline) { flash(row.serverId ? "Reconnect this server in the Sync Center." : "Drive not connected. Reconnect it to open this title."); return }
        if (row.serverId) {
            if (!adapter.homeServers || row.profileGeneration !== adapter.homeServers.profileGeneration) { flash("The server connection changed. Choose the title again."); adapter.refresh(); return }
            if (row.identity && row.identity.identityId) viewWorldRequested(row.identity)
            return
        }
        openLocalCopy(row)
    }
    function openLocalCopy(row) {
        const items = row.items || []
        const files = items.filter(file => file.path && !file.away && !file.extra)
        if (files.length === 1) {
            openMediaRequested(files[0].path)
        } else if (!items.length && row.path) {
            openMediaRequested(row.path)
        } else if (files.length > 1 && row.nativeKind === "book") {
            openRow(row)
        } else if (files.length > 1) {
            showView("match", "")
            flash(qsTr("Match this title to open its copies."))
        } else {
            flash(qsTr("No local copy is available. Reconnect its source."))
        }
    }
    function firstLocalEpisode(row) {
        const files = new Set((row.items || []).filter(file => !file.away && !file.identitySuppressed
            && root.adapter.admission[file.id] === "Admitted").map(file => file.path))
        let first = null
        for (const group of row.copies || []) {
            const facts = root.adapter.call("seasonFactsForShow", [group.key], {})
            for (const season of facts.seasons || []) {
                if (season.supplemental) continue
                for (const episode of season.episodes || []) {
                    const s = Number(episode.season)
                    const e = Number(episode.episode)
                    if (!files.has(episode.path) || !(s >= 0 && e > 0)) continue
                    if (!first || (s > 0 && (first.season === 0 || s < first.season))
                            || (s === first.season && e < first.episode))
                        first = { season: s, episode: e }
                }
            }
        }
        return first
    }
    function playRow(row) {
        if (!row) return
        if (row.nativeKind === "comic") {
            if (row.resumePath && !row.resumeOffline) openMediaRequested(row.resumePath)
            else openRow(row)
            return
        }
        const resuming = Data.canResume(row)
        if (row.serverId) {
            if (resuming) resumeRow(row)
            else openRow(row)
            return
        }
        if (row.offline || (resuming && row.resumeOffline)) {
            flash(qsTr("Drive not connected. Reconnect it to open this title."))
            return
        }
        if (row.nativeKind === "audio" && row.audiobook) {
            openRow(row, true)
            return
        }
        if (resuming && row.resumePath) {
            openMediaRequested(row.resumePath)
            return
        }
        const identity = row.identity || {}
        if (row.nativeKind === "video" && identity.identityId) {
            const show = row.kind === "show"
            const episode = show ? firstLocalEpisode(row) : {}
            const id = LocalSources.canonical(identity.identityId)
            const type = show ? "series" : "movie"
            const local = episode ? LocalSources.sources(root.adapter.library, type, id, episode) : []
            if (local.length === 1) {
                openMediaRequested(local[0].localPath)
                return
            }
            if (local.length > 1) {
                const playbackId = show ? id + ":" + episode.season + ":" + episode.episode : id
                viewWorldRequested(Object.assign({}, identity, { resumeSources: {
                    id: playbackId, type: type, title: row.title,
                    context: Object.assign(Data.canonicalContext(playbackId), episode,
                        { title: row.title, backdrop: row.backdrop || row.coverUrl || "" })
                } }))
                return
            }
            flash(qsTr("No local copy is available. Reconnect its source."))
            return
        }
        openLocalCopy(row)
    }
    function resumeRow(row) {
        if (!row || row.offline) { openRow(row); return }
        if (row.nativeKind === "comic") { playRow(row); return }
        if (!row.serverId && row.nativeKind === "audio") {
            if (row.audiobook) playRow(row)
            else openRow(row)
            return
        }
        if (!row.serverId && row.resumeOffline) {
            flash("Drive not connected. Reconnect it to open this title."); return
        }
        if (row.serverId && (!adapter.homeServers || row.profileGeneration !== adapter.homeServers.profileGeneration)) {
            flash("The server connection changed. Choose the title again."); adapter.refresh(); return
        }
        if (!row.serverId && (row.resumePath || row.path)) {
            openMediaRequested(row.resumePath || row.path)
            return
        }
        if (row.serverId && row.progressRecord) {
            var identity = Object.assign({}, row.identity)
            var progress = row.progressRecord
            identity.resumeSources = { id: progress.id, title: row.title,
                type: row.kind === "show" ? "series" : "movie",
                context: Object.assign(Data.canonicalContext(progress.id), { title: row.title,
                    backdrop: row.backdrop || row.cover || "",
                    resumePosition: Number((progress.resume || {}).position) || 0 }) }
            viewWorldRequested(identity)
        } else openRow(row)
    }
    // Collections still address an exact Vault group, but the destination is now Theatre.
    function openDetailSheet(request) {
        var row = adapter.allItems.find(r => r.seriesKey === request.key || (r.copies || []).some(c => c.key === request.key))
        if (row) openRow(row)
        else { showView("match", ""); flash("This title needs a match before it can open in Theatre.") }
    }
    function matchRow(row) {
        if (row.nativeKind === "comic" || row.kind === "comic") return
        identifyDialog.groupKey = row.seriesKey || row.key || ""
        var raw = row.payload || ({})
        var filePath = String(row.path || "")
        if (!filePath && row.items) {
            for (var i = 0; i < row.items.length; ++i) {
                if (row.items[i].path) { filePath = String(row.items[i].path); break }
            }
        }
        var fileName = filePath.split(/[\\/]/).pop() || ""
        var fileStem = fileName.replace(/\.[^.]+$/, "")
        identifyDialog.titleText = fileStem || raw.title || raw.displayTitle || row.matchTitle
            || String(row.seriesKey || "").split(/[\\/]/).pop()
        identifyDialog.kind = row.kind === "book" ? "book" : "video"
        identifyDialog.embeddedIdentity = row.kind === "book" && row.items && row.items.length ? row.items[0] : ({})
        identifyDialog.feedback = ""
        identifyDialog.open()
    }
    function flash(text) { notice = text; noticeTimer.restart() }
    function fileExtras(row) { extrasDialog.sourceRow = row; extrasDialog.show = null; extrasDialog.open() }
    function showExtras(show) { extrasDialog.sourceRow = null; extrasDialog.show = show; extrasDialog.open() }
    function showsWithSupplementalFiles() {
        const result = []
        const shows = root.allShows
        for (let i = 0; i < shows.length; ++i) {
            const show = shows[i]
            const count = Number(show.supplementalCount) || 0
            if (count > 0) result.push({ show: show, count: count })
        }
        return result
    }
    function activateExtras(item) {
        if (extrasDialog.sourceRow) {
            if (root.adapter.attachExtras(extrasDialog.sourceRow, item)) {
                extrasDialog.sourceRow = null
                extrasDialog.show = item
            } else root.flash("These files could not be filed as extras.")
        } else if (item.path) {
            root.openMediaRequested(item.path)
        }
    }
    Keys.onEscapePressed: event => { handleBack(); event.accepted = true }
    Component.onCompleted: { forceActiveFocus(); Qt.callLater(root.openRoutine); Qt.callLater(root.openMangaReview) }
    Item {
    anchors.fill: parent
    Rectangle { anchors.fill: parent; color: theme.vaultBackdrop }
    ShaderEffectSource { anchors.fill: parent; sourceItem: root.backdrop; live: true; hideSource: false }
    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: theme.vaultVeilTop } GradientStop { position: 1; color: theme.vaultVeilBottom } } }
    MouseArea { anchors.fill: parent }
    Rectangle {
        id: scanStrip
        objectName: "vaultScanStrip"
        x: content.x
        y: Math.max(content.y, root.height - height - Math.max(24, root.desktopDockInset + 8))
        width: content.width
        height: Math.max(scanStopSlot.implicitHeight,
            scanStripStatus.reservedHeight + scanStripProgress.implicitHeight + scanStripStatusColumn.spacing
            + (scanStripDetail.visible ? scanStripDetail.implicitHeight + scanStripStatusColumn.spacing : 0)) + 16
        visible: root.scanStripVisible
        color: theme.vaultSurface
        border.color: theme.edge
        radius: theme.vaultRadius
        PlayerIcon {
            id: libraryOpeningIndicator
            objectName: "vaultLibraryLoadingIndicator"
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 30; height: 30
            visible: !root.adapter.indexing
            readonly property bool running: visible
            iconSize: 18
            kind: "retry"
            ink: theme.inkDim
            accessibleName: root.libraryStatus
            Accessible.role: Accessible.Indicator
            RotationAnimator on rotation {
                running: libraryOpeningIndicator.running && !(root.Window.window && root.Window.window.reducedMotion)
                from: 0; to: 360
                duration: 1400
                loops: Animation.Infinite
            }
        }
        RowLayout {
            id: scanStripRow
            anchors.fill: parent
            anchors.leftMargin: root.adapter.indexing ? 16 : 50
            anchors.rightMargin: 16
            anchors.topMargin: 8
            anchors.bottomMargin: 8
            spacing: 16
            ColumnLayout {
                id: scanStripStatusColumn
                Layout.fillWidth: true
                spacing: 7
                ScanStatusText {
                    id: scanStripStatus
                    readonly property real availableWidth: scanStrip.width - 32 - scanStopSlot.implicitWidth - scanStripRow.spacing
                    maximumLineCount: availableWidth < 180 ? 3 : availableWidth < 360 ? 2 : 1
                }
                Text {
                    id: scanStripDetail
                    Layout.fillWidth: true
                    visible: root.adapter.indexing && !!root.adapter.library?.scanFolder && text.length > 0
                    text: {
                        const folder = root.adapter.indexingFolder || ""
                        const estimate = root.adapter.indexingEstimate || ""
                        return estimate ? qsTr("%1 · %2").arg(folder).arg(estimate) : folder
                    }
                    color: theme.inkDimmer
                    font.family: theme.ui
                    font.pixelSize: theme.vaultSmall
                    elide: Text.ElideMiddle
                }
                VaultScanProgress {
                    id: scanStripProgress
                    objectName: "vaultScanStripProgress"
                    visible: root.adapter.indexing
                    Layout.fillWidth: true
                    Layout.maximumWidth: 360
                    indeterminate: !(root.adapter.indexingTotal > 0)
                    to: indeterminate ? 1 : root.adapter.indexingTotal
                    value: indeterminate ? 0 : root.adapter.indexingDone
                    Accessible.name: root.libraryStatus
                }
            }
            ScanStopSlot {
                id: scanStopSlot
                visible: root.adapter.indexing
                buttonName: "vaultScanStripStop"
            }
        }
    }
    Loader {
        id: content
        objectName: "vaultLibraryContent"
        x: sidebar.x + sidebar.width + (theme.vaultContentLeft - theme.vaultSidebarInset - theme.vaultSidebarWidth)
        y: theme.vaultSidebarTop
        width: Math.max(240, root.width - x - theme.vaultContentRight)
        height: Math.max(0, (root.scanStripVisible ? scanStrip.y - 8 : root.height) - y)
        visible: !folderPicker.active
        sourceComponent: {
            if (root.searchViewActive) return searchComponent
            if (root.currentView === "home")
                return root.adapter.empty && !root.libraryStatus.length ? emptyComponent : homeComponent
            if (root.currentView === "server") return serverComponent
            if (root.currentView === "mangaChapters") return mangaChaptersComponent
            if (root.currentView === "musicTracks") return musicTracksComponent
            if (root.currentView === "match" || root.currentView === "hidden") return listComponent
            return kindComponent
        }
        NumberAnimation { id: viewReveal; target: content; property: "opacity"; from: 0; to: 1; duration: theme.vaultMotionDuration; easing.type: Easing.OutCubic }
    }
    Loader {
        id: folderPicker
        active: !!admission.selection.root
        z: 26
        x: content.x
        // As with the Android folder chooser: on a short landscape phone it may cover the Vault header.
        y: root.height < 520 ? bar.y : Math.max(theme.vaultSidebarTop, bar.y + bar.height) + 14
        width: content.width
        height: Math.max(0, root.height - y - Math.max(24, root.desktopDockInset + 8))
        sourceComponent: VaultFolderSelection {
            backdrop: root.backdrop
            selection: admission.selection
            library: admission.library
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
        onActiveChanged: {
            if (!active)
                Qt.callLater(function() {
                    if (!folderPicker.active && content.item) content.item.forceActiveFocus(Qt.OtherFocusReason)
                })
        }
    }
    VaultLibrarySidebar {
        id: sidebar
        x: theme.vaultSidebarInset; y: bar.y + bar.height
        height: Math.max(0, root.height - y - (root.desktopDockInset > 0 ? root.desktopDockInset + 8 : 4))
        expanded: root.sidebarSettings.railExpanded
        enabled: !folderPicker.active
        backdrop: root.backdrop; counts: root.adapter.counts; servers: root.adapter.providers; currentView: root.currentView; currentServer: root.currentServer
        unmatchedCount: root.adapter.unmatchedItems.length; status: root.libraryStatus || root.adapter.status; busy: root.adapter.busy
        showingScanProgress: root.scanStripVisible
        onSelected: (view, serverId) => view === "server" ? root.selectProvider(serverId) : root.showView(view, serverId)
        onSourcesRequested: sources.show(sidebar)
        onAddFolderRequested: root.addFolderRequested()
        onToggleRequested: root.sidebarSettings.railExpanded = !root.sidebarSettings.railExpanded
        onRescanRequested: { if (!root.adapter.rescan()) sources.show(sidebar) }
    }
    VaultLibraryBar {
        id: bar; objectName: "vaultHeader"
        x: 16; y: 12; width: parent.width - 32; z: 10
        backdrop: root.backdrop; contentBackdrop: content
        searchEnabled: !folderPicker.active
        scrollOffset: content.status === Loader.Ready && (content.item as Flickable) ? (content.item as Flickable).contentY : 0
        onBackRequested: root.handleBack()
        onQueryChanged: root.updateSearch(query)
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onCloseRequested: root.closeRequested()
        onAccepted: if (root.searchRows.length) root.openRow(root.searchRows[0])
    }
    }
    VaultStorageSheet {
        id: sources; anchors.fill: parent; z: 20; adapter: root.adapter
        onAddFolderRequested: { sources.close(); root.addFolderRequested() }
        onAllowAccessRequested: { sources.close(); root.requestAndroidAccess() }
        onConnectServerRequested: root.connectServerRequested()
        onEditFolderRequested: path => {
            sources.close()
            root.adapter.library.openFolderSelection(path)
        }
    }
    Loader {
        id: providerConnection
        objectName: "vaultProviderConnectionLoader"
        active: root.providerConnectionOpen
        sourceComponent: HomeServerConnectPanel {
            service: root.adapter.homeServers
            initialProvider: root.connectionProvider
            invoker: root.connectionInvoker
            onConnected: id => root.providerConnected(id)
            onDismissed: root.providerConnectionOpen = false
            Component.onCompleted: open()
        }
    }
    Connections {
        target: root.adapter.library
        ignoreUnknownSignals: true
        function onIndexingFailed() { root.flash(qsTr("Vault could not finish scanning. Select Rescan in Sources to try again.")) }
        function onIndexingCancelled() { root.flash(qsTr("Scan stopped. Select Rescan in Sources to try again.")) }
        function onPersonalPathsChanged() {
            extrasDialog.close()
            extrasDialog.show = null
            extrasDialog.sourceRow = null
        }
    }
    VaultFolderAdmission { id: admission; anchors.fill: parent; z: 25; library: root.adapter.library || null }
    // Android only: the two pieces that replace the desktop file dialog. Hosted like the
    // other overlays, so Back and Escape close them through handleBack().
    Loader {
        id: androidChooser
        objectName: "vaultAndroidChooserLoader"
        active: root.androidAddStep === "chooser"
        z: 26
        x: content.x
        // On a short landscape phone the chooser may cover the Vault header (it is modal) to give the list room.
        y: root.height < 520 ? bar.y : Math.max(theme.vaultSidebarTop, bar.y + bar.height) + 14
        width: content.width
        height: Math.max(0, root.height - y - Math.max(24, root.desktopDockInset + 8))
        sourceComponent: VaultFolderChooser {
            backdrop: root.backdrop
            volumes: PlatformRuntime.storageVolumes()
            onAddRequested: path => root.addAndroidFolder(path)
            onCancelRequested: root.androidAddStep = ""
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
    }
    Loader {
        id: androidAccess
        objectName: "vaultAndroidAccessLoader"
        active: root.androidAddStep === "access"
        z: 27
        anchors.fill: parent
        sourceComponent: VaultAccessCard {
            backdrop: root.backdrop
            onOpenSettingsRequested: root.requestAndroidAccess()
            onCancelRequested: root.androidAddStep = ""
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
    }
    VaultIdentifyDialog {
        id: identifyDialog; anchors.centerIn: parent; z: 30
        onIdentityChosen: (key, identity) => {
            if (root.adapter.identify({ seriesKey: key }, identity)) close()
            else feedback = "That match could not be applied. Your files have not moved."
        }
    }
    Popup {
        id: mangaReview
        objectName: "vaultMangaImportReview"
        anchors.centerIn: parent
        width: Math.min(600, root.width - 32)
        height: Math.min(480, root.height - 32)
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.NoAutoClose
        property var selected: []
        background: Rectangle { radius: theme.vaultRadius; color: theme.vaultSurface; border.color: theme.edge }
        contentItem: ColumnLayout {
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: qsTr("Review manga series")
                font.family: theme.display
                font.pixelSize: 24
                color: theme.ink
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Select the series you want Vault to treat as manga.")
                wrapMode: Text.Wrap
                color: theme.inkDimmer
            }
            ListView {
                id: mangaReviewList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                model: root.adapter.mangaReview || []
                delegate: CheckDelegate {
                    id: seriesChoice
                    objectName: "vaultMangaReviewSeries"
                    required property var modelData
                    width: mangaReviewList.width
                    text: qsTr("%1 · %Ln archive(s)", "", modelData.count).arg(modelData.title)
                    Accessible.description: modelData.folder + "\n" + modelData.example
                    checked: mangaReview.selected.includes(modelData.key)
                    nextCheckState: function() { return checkState }
                    onClicked: {
                        const key = modelData.key
                        mangaReview.selected = checked ? mangaReview.selected.filter(value => value !== key)
                            : mangaReview.selected.concat(key)
                    }
                    background: Rectangle {
                        radius: theme.vaultRadius
                        color: seriesChoice.highlighted || seriesChoice.hovered ? theme.glassHi : theme.glassTint
                        border.color: seriesChoice.visualFocus ? theme.gold : "transparent"
                    }
                    contentItem: Column {
                        rightPadding: seriesChoice.indicator ? seriesChoice.indicator.width + 12 : 0
                        Text { width: parent.width - parent.rightPadding; text: seriesChoice.text; color: theme.ink; elide: Text.ElideRight }
                        Text { width: parent.width - parent.rightPadding; text: seriesChoice.modelData.folder; color: theme.inkDimmer; elide: Text.ElideMiddle }
                        Text { width: parent.width - parent.rightPadding; text: seriesChoice.modelData.example; color: theme.inkDimmer; elide: Text.ElideRight }
                    }
                }
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                VaultLibraryButton {
                    objectName: "vaultSkipMangaReview"
                    text: qsTr("Skip review")
                    onClicked: root.adapter.call("confirmMangaReview", [[]], null)
                }
                VaultLibraryButton {
                    objectName: "vaultConfirmMangaReview"
                    text: qsTr("Import selected as manga")
                    enabled: mangaReview.selected.length > 0
                    onClicked: root.adapter.call("confirmMangaReview", [mangaReview.selected], null)
                }
            }
        }
    }
    Dialog {
        id: extrasDialog; objectName: "vaultExtrasDialog"
        property var sourceRow: null
        property var show: null
        readonly property var listRows: sourceRow ? root.allShows : show ? root.adapter.extrasForShow(show) : []
        anchors.centerIn: parent; width: Math.min(560, root.width - 48); height: Math.min(440, root.height - 48)
        modal: true
        title: sourceRow ? qsTr("File as extras under a show") : qsTr("Supplemental files · %1").arg(show ? show.title : "")
        standardButtons: Dialog.Close
        ScrollView {
            anchors.fill: parent; contentWidth: availableWidth
            Column {
                width: parent.width; spacing: 10
                Text { width: parent.width; visible: extrasDialog.sourceRow && !root.allShows.length; text: "Match a show first to file extras under it."; wrapMode: Text.Wrap; color: theme.ink }
                Repeater {
                    model: extrasDialog.listRows
                    delegate: VaultLibraryButton {
                        required property var modelData
                        width: parent.width
                        text: extrasDialog.sourceRow ? modelData.title
                            : (modelData.title || modelData.path)
                            + (modelData.away ? qsTr(" · Drive not connected") : "")
                        enabled: !!extrasDialog.sourceRow || !modelData.away
                        onClicked: root.activateExtras(modelData)
                    }
                }
                Text { visible: !!extrasDialog.show && !extrasDialog.listRows.length; text: "No supplemental files filed here."; color: theme.inkDim }
            }
        }
    }
    Rectangle {
        visible: root.notice.length > 0; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; z: 40
        width: Math.min(parent.width - 48, noticeText.implicitWidth + 32); height: noticeText.implicitHeight + 24; radius: 12; color: theme.vaultSurface; border.color: theme.edge
        Text { id: noticeText; anchors.fill: parent; anchors.margins: 12; text: root.notice; color: theme.ink; font.family: theme.ui; font.pixelSize: theme.vaultBody; wrapMode: Text.Wrap }
    }
    Timer { id: noticeTimer; interval: 5000; onTriggered: root.notice = "" }
    component ScanStatusText: Text {
        id: status
        readonly property real reservedHeight: Math.ceil(metrics.height + (maximumLineCount - 1) * metrics.lineSpacing)
        Layout.fillWidth: true
        Layout.preferredHeight: reservedHeight
        text: root.libraryStatus
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: theme.vaultBody
        wrapMode: Text.Wrap
        elide: Text.ElideRight
        Accessible.ignored: true
        FontMetrics { id: metrics; font: status.font }
    }
    component ScanStopSlot: Item {
        property alias buttonName: button.objectName
        implicitWidth: button.implicitWidth
        implicitHeight: button.implicitHeight
        VaultLibraryButton {
            id: button
            anchors.fill: parent
            text: qsTr("Stop scan")
            visible: root.adapter.indexingCancellable
            enabled: visible
            onClicked: root.adapter.cancelScan()
        }
    }
    Component {
        id: homeComponent
        VaultHomeView {
            scanActive: root.adapter.indexing
            heroRows: root.adapter.heroItems; continueRows: root.adapter.continueItems
            kindRows: ({ movie: root.adapter.movies, show: root.adapter.shows, book: root.adapter.books,
                audiobooks: root.adapter.audiobooks, audio: root.adapter.audio })
            onArtworkDemand: keys => root.adapter.call("prioritizeShelfArtwork", [keys], null)
            onActivated: row => root.openRow(row)
            onPlayRequested: row => root.playRow(row)
            onDetailsRequested: row => root.openRow(row)
            onResumeRequested: row => root.resumeRow(row)
            onShowKind: kind => root.showView(kind, "")
            onHideRequested: row => root.adapter.hide(row)
            footer: Component {
                Column {
                    visible: root.adapter.unmatchedItems.length > 0; spacing: 12
                    Text { text: "Unmatched"; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultSectionTitle }
                    Text { width: parent.width; text: qsTr("Add a catalogue match to a local title."); color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13; wrapMode: Text.Wrap }
                    VaultMatchList { width: parent.width; rows: root.adapter.unmatchedItems; compact: true; onMatchRequested: row => root.matchRow(row); onExtrasRequested: row => root.fileExtras(row) }
                    VaultLibraryButton { visible: root.adapter.unmatchedItems.length > 3; text: "See all unmatched files ›"; quiet: true; onClicked: root.showView("match", "") }
                }
            }
        }
    }
    Component {
        id: kindComponent
        VaultKindView {
            kind: ({ movies: "movie", shows: "show", books: "book", manga: "manga", audiobooks: "audiobooks", audio: "audio" })[root.currentView] || "movie"
            title: ({ movies: "Movies", shows: "Shows", books: "Books", manga: qsTr("Manga"), audiobooks: qsTr("Audiobooks"), audio: qsTr("Audio") })[root.currentView] || "Library"
            rows: root.adapter.rowsForKind(kind)
            onActivated: row => root.openRow(row)
            onHideRequested: row => root.adapter.hide(row)
        }
    }
    Component {
        id: mangaChaptersComponent
        VaultKindView {
            kind: "comic"
            title: root.currentManga ? root.currentManga.title : qsTr("Manga")
            subtitle: root.currentMangaKey.startsWith("manga::volumes::") ? qsTr("Local volumes") : qsTr("Local chapters")
            preserveInputOrder: true
            hideAllowed: false
            rows: root.mangaChapterRows(root.currentManga, root.mangaCatalogueRows)
            onActivated: chapter => {
                if (chapter.offline) root.flash(qsTr("Reconnect the drive to open this chapter."))
                else if (chapter.path) root.openMediaRequested(chapter.path)
            }
        }
    }
    Component {
        id: musicTracksComponent
        VaultKindView {
            kind: "audio"
            title: root.currentMusic ? root.currentMusic.title : qsTr("Audio")
            subtitle: musicSources.busy ? qsTr("Looking up album · Local tracks") : qsTr("Local tracks")
            preserveInputOrder: true
            hideAllowed: false
            rows: (root.currentMusic ? root.currentMusic.items : []).map(file =>
                Object.assign({}, file, {title: file.displayTitle || file.realName, offline: !!file.away}))
            onActivated: track => {
                musicSources.cancel()
                if (track.offline) root.flash(qsTr("Reconnect the drive to open this track."))
                else if (track.path) root.openMediaRequested(track.path)
            }
        }
    }
    Component {
        id: searchComponent
        VaultKindView { title: "Search"; subtitle: root.searchRows.length + " titles · “" + bar.query + "”"; rows: root.searchRows; onActivated: row => root.openRow(row); onHideRequested: row => root.adapter.hide(row) }
    }
    Component {
        id: serverComponent
        VaultServerView {
            server: root.selectedServer; rows: root.adapter.rowsForServer(root.currentServer); groups: root.adapter.groupsForServer(root.currentServer)
            onActivated: row => root.openRow(row)
            onReconnectRequested: {
                if (root.selectedServer.state === "disabled") sources.show(sidebar)
                else root.openProviderConnection(root.currentServer)
            }
        }
    }
    Component {
        id: listComponent
        VaultMatchList {
            id: listScroll
            hiddenMode: root.currentView === "hidden"
            rows: hiddenMode ? root.adapter.hiddenItems : root.adapter.unmatchedItems
            bottomMargin: theme.vaultDockClearance
            onMatchRequested: row => root.matchRow(row)
            onRestoreRequested: row => root.adapter.restore(row)
            onExtrasRequested: row => root.fileExtras(row)
            ScrollBar.vertical: HouseScrollBar { flick: listScroll }
            header: Column {
                width: listScroll.width - 12; spacing: 18; bottomPadding: 18
                Text { text: listScroll.hiddenMode ? "Hidden" : "Unmatched"; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultPageTitle }
                Text { width: parent.width; text: listScroll.hiddenMode ? "Titles you have hidden. Restore one to return it to your library." : qsTr("Choose a catalogue match for these local titles."); wrapMode: Text.Wrap; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: theme.vaultBody }
                Text {
                    visible: listScroll.count === 0; width: parent.width
                    text: listScroll.hiddenMode ? "Nothing hidden. Restored titles return to their shelves." : "Everything has a match."
                    color: theme.inkDimmer; wrapMode: Text.Wrap; font.family: theme.ui; font.pixelSize: theme.vaultBody
                }
            }
            footer: Column {
                width: listScroll.width - 12; spacing: 18
                topPadding: extrasEntries.count > 0 && listScroll.count > 0 ? 18 : 0
                Repeater {
                    id: extrasEntries
                    model: listScroll.hiddenMode ? [] : root.showsWithSupplementalFiles()
                    delegate: VaultLibraryButton {
                        required property var modelData
                        objectName: "vaultShowExtras_" + (modelData.show.id || modelData.show.seriesKey)
                        text: qsTr("Supplemental files · %1").arg(modelData.show.title)
                        accessibleName: qsTr("%1 supplemental file%2 for %3").arg(modelData.count)
                            .arg(modelData.count === 1 ? "" : "s").arg(modelData.show.title)
                        onClicked: root.showExtras(modelData.show)
                    }
                }
            }
        }
    }
    Component {
        id: emptyComponent
        Item {
            Glass {
                anchors.left: parent.left; anchors.right: parent.right; y: 28; height: Math.min(360, parent.height - 32); backdrop: root.backdrop; radius: theme.vaultRadius
                Column {
                    anchors.centerIn: parent; width: parent.width - 80; spacing: 18
                    Text { objectName: "vaultEmptyHeading"; text: qsTr("A place for your stories"); width: parent.width; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultPageTitle; wrapMode: Text.Wrap }
                    Row { spacing: 10; VaultLibraryButton { text: "Add a folder"; primary: true; onClicked: root.addFolderRequested() } VaultLibraryButton { text: "Connect a server"; onClicked: root.connectServerRequested() } }
                }
                DropArea { anchors.fill: parent; onDropped: drop => { if (drop.hasUrls) { root.addFolderRequested(); drop.acceptProposedAction() } } }
            }
        }
    }
}
