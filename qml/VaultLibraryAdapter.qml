import QtQuick
import "VaultLibraryData.js" as Data
import "CatalogDelivery.js" as CatalogDelivery
import "AudiobookBridgeData.js" as AudiobookBridge
import "PosterSourcePolicy.js" as PosterPolicy

// Read-model only. No persistence, filesystem parsing, or parallel identity store.
QtObject {
    id: adapter
    // The shell can keep the page resident without doing catalogue work while
    // hidden. The full-screen scan consumes native progress directly.
    property bool suspended: false
    property bool needsRefresh: true
    property int snapshotRevision: -1
    onSuspendedChanged: {
        if (!ready) return
        if (suspended) {
            needsRefresh = needsRefresh || localShelvesUpdating
            ++projectionGeneration
            projectionBuild = null
            metadataTimer.stop()
            catchUpTimer.stop()
            buildTimer.stop()
            scanPreviewTimer.stop()
            shelfArtworkTimer.stop()
            probeTimer.stop()
            catalogueTimer.stop()
            artworkTimer.stop()
            progressTimer.stop()
        } else {
            if (needsRefresh) metadataTimer.start()
            else {
                if (pendingProgress) progressTimer.start()
                if (Object.keys(pendingArtwork).length) artworkTimer.start()
                if (shelfArtworkChecking) shelfArtworkTimer.start()
            }
            if (serversDirty) refreshServers()
            if (catalogueQueue.length) catalogueTimer.start()
        }
    }
    property bool pendingProgress: false
    property bool serversDirty: false
    property var library: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    property var audiobookCatalog: typeof AudiobookCatalog !== "undefined" ? AudiobookCatalog : null
    property var progressStore: typeof Progress !== "undefined" ? Progress : null
    property var homeServers: typeof HomeServers !== "undefined" ? HomeServers : null
    property var movies: []
    property var shows: []
    property var books: []
    property var audio: []
    property var audiobooks: []
    property var manga: []
    property var continueItems: []
    property var heroItems: []
    property var unmatchedItems: []
    property var hiddenItems: []
    property var roots: []
    property var servers: []
    property var serverRows: ({})
    property var serverGroups: ({})
    readonly property var providers: providerProjection()
    property var allItems: []
    property var counts: ({ movies: movies.length, shows: shows.length, books: books.length,
                              audio: audio.length, audiobooks: audiobooks.length, manga: manga.length,
                              unmatched: unmatchedItems.length, hidden: hiddenItems.length })
    readonly property bool indexing: !!(library && library.scanning)
    readonly property bool firstFolderIndexing: indexing && !!library.firstFolderIndexing
    readonly property bool indexingCancellable: indexing && !!library.scanCanCancel
    readonly property bool localShelvesUpdating: (!suspended && needsRefresh) || projectionBuild !== null || !!(metadataTimer && metadataTimer.running)
    readonly property bool busy: localShelvesUpdating || indexing || shelfArtworkChecking || !!(homeServers && homeServers.busy)
    readonly property int readyShelfTitleCount: movies.length + shows.length + books.length + audiobooks.length + audio.length + manga.length
    readonly property string shelfArtworkStatus: shelfArtworkChecking ? qsTr("Preparing artwork…") : ""
    property bool shelfArtworkChecking: false
    readonly property size shelfArtworkSize: Qt.size(280, 420)
    property var shelfArtworkPlans: []
    property var shelfArtworkResults: new Map()
    property var shelfArtworkActive: new Set()
    readonly property bool empty: roots.length === 0 && servers.length === 0 && allItems.length === 0 && unmatchedItems.length === 0
    readonly property string indexingPhase: indexing ? (library.scanPhase || "discovering") : ""
    readonly property string indexingFolder: indexing ? String(library.scanFolder || library.scanningRoot || "") : ""
    readonly property int indexingDone: indexing ? Number(library.scanFolderDone || 0) : 0
    readonly property int indexingTotal: indexing ? Number(library.scanFolderTotal || 0) : 0
    readonly property string timedStage: !indexing ? "" : indexingPhase === "catalogue" ? "catalogue"
        : indexingPhase === "manga-folders" ? "manga-folders"
        : indexingTotal > 0 ? "indexing" : indexingPhase
    readonly property string timingKey: indexing ? timedStage + "|"
        + (indexingPhase === "manga-folders" ? library.scanningRoot : indexingFolder) : ""
    property double stageStarted: 0
    property int stageStartDone: 0
    property int stageSeconds: 0
    onTimingKeyChanged: {
        stageStarted = Date.now()
        stageStartDone = indexingDone
        stageSeconds = 0
    }
    readonly property string indexingEstimate: {
        const measured = indexingDone - stageStartDone
        if (indexingTotal <= indexingDone || stageSeconds < 3 || measured < 2) return ""
        const seconds = Math.ceil((indexingTotal - indexingDone) * stageSeconds / measured)
        if (seconds < 60) return qsTr("~%Ln second(s) left", "", seconds)
        return qsTr("~%Ln minute(s) left", "", Math.ceil(seconds / 60))
    }
    readonly property var mangaReview: library && library.mangaReview ? library.mangaReview : []
    readonly property string indexingStatus: {
        if (!indexing) return ""
        if (indexingPhase === "privacy") return qsTr("Applying exclusions")
        if (indexingPhase === "catalogue")
            return qsTr("Matching manga series · %L1 of %L2").arg(indexingDone).arg(indexingTotal)
        if (indexingPhase === "manga-folders")
            return indexingTotal > 0 ? qsTr("Checking chapter folders · %L1 of %L2").arg(indexingDone).arg(indexingTotal)
                : qsTr("Checking chapter folders · %Ln checked", "", indexingDone)
        if (indexingTotal > 0)
            return qsTr("Indexing current folder · %L1 of %L2 files").arg(indexingDone).arg(indexingTotal)
        if (library.scanFolder && library.scanDone > 0)
            return qsTr("Finding files · %L1 checked").arg(library.scanDone)
        const scanned = displayedScanTitleCount
        if (scanned === 0) return qsTr("Scanning folders…")
        return scanned === 1 ? qsTr("Scanning folders · 1 title ready")
            : qsTr("Scanning folders · %L1 titles ready").arg(scanned)
    }
    property int displayedScanTitleCount: 0
    property bool preserveScanOrder: false
    property bool scanPreviewPending: false
    property var projectedGroups: new Map()
    onIndexingChanged: {
        if (indexing) {
            preserveScanOrder = true
            scanPreviewPending = true
            displayedScanTitleCount = readyShelfTitleCount
            shelfArtworkResults.forEach((ready, url) => {
                if (ready) return
                shelfArtworkResults.delete(url)
                shelfArtworkTimer.start()
            })
        } else {
            if (!localShelvesUpdating) scanPreviewPending = false
            if (shelfArtworkPlans.length) shelfArtworkTimer.start()
        }
    }
    property var scanStatusTimer: Timer {
        interval: 750
        repeat: true
        running: adapter.indexing
        onTriggered: {
            adapter.displayedScanTitleCount = adapter.readyShelfTitleCount
            adapter.stageSeconds = Math.max(0, Math.floor((Date.now() - adapter.stageStarted) / 1000))
        }
    }
    readonly property string status: {
        if (indexingStatus.length) return indexingStatus
        var offline = roots.filter(function(r) { return r.available === false }).length
                    + servers.filter(function(s) { return s.offline || s.authRequired || s.disabled }).length
        var total = roots.length + servers.length
        if (!total) return "No sources connected"
        return offline ? offline + " source" + (offline === 1 ? "" : "s") + " unavailable"
                       : total + (total === 1 ? " source · " : " sources · ") + (busy ? "Updating…" : servers.length ? "Libraries loaded" : "Folders connected")
    }
    property var gaps: []
    property string actionError: ""
    property bool ready: false
    property var pendingArtwork: ({})
    property var artworkTargets: ({})
    property var admission: ({})
    property var projectionBuild: null
    property int projectionGeneration: 0
    property var audiobookArtwork: new Map()
    property var metadataTimer: Timer {
        interval: 16
        onTriggered: adapter.refreshLocal()
    }
    // Background checks can change the index faster than a full load completes.
    // Finish the current load, then catch up once instead of starting over.
    property var catchUpTimer: Timer { interval: 2000; onTriggered: adapter.refreshLocal() }
    property var buildTimer: Timer { interval: 16; onTriggered: adapter.buildNext() }
    property var scanPreviewTimer: Timer { interval: 120; onTriggered: if (!adapter.suspended) adapter.publishScanPreview() }
    property var artworkTimer: Timer { interval: 60; onTriggered: adapter.flushArtwork() }
    property var audiobookArtworkTimer: Timer {
        interval: 40
        onTriggered: if (adapter.allItems.some(row => row.audiobook)) adapter.publishLocal(adapter.allItems)
    }
    // Decode continuously with four probes. Publish many completions together
    // instead of traversing thousands of shelf rows for each set of four.
    property var shelfArtworkTimer: Timer {
        interval: adapter.shelfArtworkPlans.length > 128 ? 160 : 16
        onTriggered: adapter.publishReadyShelves()
    }
    property var probeTimer: Timer { interval: 1; onTriggered: adapter.fillProbes() }
    property var probeQueue: null
    // Small bounded batches keep full-size local files and remote cover candidates off the GUI thread.
    property var shelfArtworkProbes: Item {
        visible: false
        Repeater {
            id: artworkProbes
            model: 4
            onItemAdded: if (adapter.shelfArtworkPlans.length) adapter.shelfArtworkTimer.start()
            delegate: Image {
                id: probe
                property string requestUrl: ""
                asynchronous: true
                cache: true
                sourceSize: adapter.shelfArtworkSize
                onStatusChanged: adapter.finishShelfArtwork(probe)
                Timer {
                    interval: 12000
                    running: probe.requestUrl.length > 0
                    onTriggered: adapter.finishShelfArtwork(probe, true)
                }
            }
        }
    }
    property var progressTimer: Timer { interval: 0; onTriggered: adapter.rejoinProgress() }
    property var libraryConnection: Connections {
        target: adapter.library
        ignoreUnknownSignals: true
        function onChanged() {
            if (adapter.library.shelfRevision !== undefined && adapter.snapshotRevision === adapter.library.shelfRevision) return
            if (adapter.projectionBuild?.sliced || adapter.catchUpTimer.running) {
                adapter.needsRefresh = true
                return
            }
            adapter.invalidateProjection()
        }
        function onPersonalPathsChanged() {
            adapter.preserveScanOrder = adapter.indexing
            adapter.scanPreviewTimer.stop()
            adapter.catalogueQueue = []
            adapter.projectedGroups.clear()
            adapter.clearShelfArtwork()
            adapter.audiobookArtwork.clear()
            adapter.unmatchedItems = []
            adapter.hiddenItems = []
            adapter.admission = ({})
            adapter.roots = []
            adapter.publishLocal([])
            adapter.invalidateProjection()
        }
        function onBrowseArtworkReady(rowKey, coverUrl) {
            adapter.pendingArtwork[rowKey] = coverUrl
            if (!adapter.suspended) adapter.artworkTimer.start()
        }
    }
    property var audiobookCatalogConnection: Connections {
        target: adapter.audiobookCatalog
        ignoreUnknownSignals: true
        function onRevisionChanged() { adapter.invalidateAudiobookArtwork() }
        function onReadyChanged() { adapter.invalidateAudiobookArtwork() }
    }
    property var progressConnection: Connections {
        target: adapter.progressStore
        ignoreUnknownSignals: true
        function onChanged() { adapter.pendingProgress = true; if (!adapter.suspended) adapter.progressTimer.start() }
    }
    property var serverConnection: Connections {
        target: adapter.homeServers
        ignoreUnknownSignals: true
        function onChanged() { adapter.refreshServers() }
        function onProfileChanged() { adapter.refreshServers() }
    }
    onLibraryChanged: if (ready) {
        scanPreviewTimer.stop()
        catalogueQueue = []
        projectedGroups.clear()
        clearShelfArtwork()
        audiobookArtwork.clear()
        roots = []
        unmatchedItems = []
        hiddenItems = []
        admission = ({})
        publishLocal([])
        refreshLocal()
    }
    onAudiobookCatalogChanged: if (ready) invalidateAudiobookArtwork()
    onProgressStoreChanged: if (ready) progressTimer.start()
    onHomeServersChanged: if (ready) refreshServers()
    Component.onCompleted: { ready = true; refresh() }
    function call(name, args, fallback) {
        if (!library || typeof library[name] !== "function") return fallback
        return library[name].apply(library, args || [])
    }
    function refresh() { refreshLocal(); refreshServers() }
    function shelfRevision(source) {
        return source ? (source.shelfRevision ?? source.revision) : undefined
    }
    function invalidateProjection() {
        ++projectionGeneration
        catchUpTimer.stop(); buildTimer.stop(); artworkTimer.stop()
        projectionBuild = null; pendingArtwork = ({})
        needsRefresh = true
        if (!suspended) metadataTimer.start()
    }
    function sourceIsCurrent(source, revision, generation) {
        return library === source && projectionGeneration === generation
                && (!source || shelfRevision(source) === revision)
    }
    function buildIsCurrent(build) {
        // Sliced loads read each group live, so a newer revision only needs a catch-up pass.
        return projectionBuild === build && sourceIsCurrent(build.source,
            build.sliced ? shelfRevision(build.source) : build.revision, build.generation)
    }
    function rejectBuild(build) {
        if (projectionBuild === build) { buildTimer.stop(); projectionBuild = null }
        metadataTimer.start()
    }
    function refreshLocal() {
        if (suspended) { needsRefresh = true; return }
        needsRefresh = false
        metadataTimer.stop(); catchUpTimer.stop(); buildTimer.stop(); artworkTimer.stop()
        pendingArtwork = ({})
        const source = library, revision = shelfRevision(source), generation = ++projectionGeneration
        snapshotRevision = revision ?? -1
        var projectedRoots = call("rootsDetail", [], []).map(function(r) {
            var root = Data.copy(r)
            root.offline = r.available === false
            root.count = Number(r.itemCount) || 0
            root.watching = r.available !== false && !r.watcherDegraded
            root.state = r.accessOff ? qsTr("All files access is off") : root.offline ? qsTr("Drive not connected")
                : r.watcherDegraded ? qsTr("Rescan on open") : qsTr("Watching for changes")
            var fileCount = Number(r.fileCount) || 0
            root.subtitle = fileCount + (fileCount === 1 ? " file" : " files")
            return root
        })
        var projectedAdmission = call("admissionById", [], {})
        // Native Vault returns only sorted keys here. Metadata, covers and file
        // rows are resolved under the same frame budget as normalization.
        const sliced = !!source && typeof source.shelfKeys === "function" && typeof source.shelfGroup === "function"
        var groups = sliced ? Array.from(source.shelfKeys()) : []
        if (!sliced) {
            for (const kind of ["video", "book", "audio", "manga"])
                groups = groups.concat(call("series", [kind], []))
        }
        if (scanPreviewPending && !sliced) {
            const newGroups = [], changedArt = [], currentGroups = []
            for (const group of groups) {
                const previous = projectedGroups.get(projectionKey(group.kind, group.key))
                if (!previous) newGroups.push(group)
                else if (previous.payload.coverUrl !== group.coverUrl || previous.payload.backdropUrl !== group.backdropUrl)
                    changedArt.push(group)
                else currentGroups.push(group)
            }
            groups = changedArt.concat(newGroups, currentGroups)
        }
        var hidden = sliced ? [] : call("hiddenSeries", [], []).filter(group => group.kind !== "comic" || group.mangaChapters)
        if (!sourceIsCurrent(source, revision, generation)) { metadataTimer.start(); return }
        roots = projectedRoots; admission = projectedAdmission
        projectionBuild = {source:source, revision:revision, generation:generation,
            groups:groups, hidden:hidden, cursor:0, published:0, local:[], unmatched:[], hiddenRows:[],
            sliced:sliced, slices:0, preview:sliced && !allItems.length ? 8 : 0, catalogues:new Set()}
        buildNext()
    }
    function projectionKey(kind, key) { return kind + ":" + key }
    function publishScanPreview() {
        publishLocal(Data.deduplicate(Array.from(projectedGroups.values(), Data.copy)).map(joinProgress))
        indexArtwork()
    }
    function buildNext() {
        var build = projectionBuild
        if (!build) return
        if (!buildIsCurrent(build)) { rejectBuild(build); return }
        var total = build.groups.length + build.hidden.length
        var end = Math.min(total, build.cursor + (build.sliced ? 24 : 8))
        var useShelfItems = !!library && typeof library.shelfItems === "function"
        var deadline = Date.now() + (build.sliced ? 5 : 8)
        for (; build.cursor < end; ++build.cursor) {
            var hidden = build.cursor >= build.groups.length
            var group = hidden ? build.hidden[build.cursor - build.groups.length] : build.groups[build.cursor]
            if (build.sliced) {
                group = build.source.shelfGroup(group.kind, group.key)
                if (!group.key) {
                    if (Date.now() >= deadline) { ++build.cursor; break }
                    continue
                }
                hidden = !!group.hidden
            }
            var files = call(useShelfItems ? "shelfItems" : "items", [group.kind, group.key], [])
            if (!buildIsCurrent(build)) { rejectBuild(build); return }
            var legacyVideoIdentity = !group.identityType && !!group.identityId
            var structure = group.kind === "video" && (!useShelfItems || legacyVideoIdentity)
                ? call("seasonFactsForShow", [group.key], {}) : {}
            if (!buildIsCurrent(build)) { rejectBuild(build); return }
            var detail = group.kind === "video" && !useShelfItems ? call("presentationDetail", [group.key], {}) : {}
            if (!buildIsCurrent(build)) { rejectBuild(build); return }
            var row = Data.normalize(group, files, structure, hidden, detail, useShelfItems)
            row.awaitingTheatreCatalogue = group.awaitingTheatreCatalogue === true
            if (!hidden && row.kind === "show" && row.identified) {
                if (build.sliced) build.catalogues.add(row.identity.identityId)
                else call("requestTheatreCatalogue", [row.identity.identityId], null)
            }
            row.supplementalCount = Number(group.supplementalCount) || 0
            if (!hidden && row.audiobook && files.length) {
                const first = files[0]
                const previous = projectedGroups.get(projectionKey(group.kind, group.key))
                row.audiobookEvidenceKey = JSON.stringify([first.id, first.path, first.realName,
                    first.author, first.identitySuppressed, group.subtreePath, group.localTitle])
                row.audiobookEvidence = previous && previous.audiobookEvidence
                    && previous.audiobookEvidenceKey === row.audiobookEvidenceKey
                    ? previous.audiobookEvidence : call("audiobookCopy", [first.id], {}).workEvidence
            }
            if (hidden) build.hiddenRows.push(row)
            else {
                build.local.push(row)
                if ((!row.identified || row.awaitingTheatreCatalogue) && row.kind !== "audio" && row.kind !== "comic") build.unmatched.push(row)
            }
            if (Date.now() >= deadline) { ++build.cursor; break }
        }
        if (build.cursor < total) {
            // Each completed slice is valid for this revision. Carry it across revision bursts.
            // Only the complete projection may remove titles absent from its snapshot.
            if (build.sliced && build.preview && build.local.length >= build.preview) {
                // Widening steps keep the shelves filling without copying every row each time.
                if (!buildIsCurrent(build)) { rejectBuild(build); return }
                publishLocal(Data.deduplicate(build.local.map(Data.copy)).map(joinProgress))
                build.preview *= 8
            } else if (!build.sliced && scanPreviewPending && build.local.length > build.published) {
                if (!buildIsCurrent(build)) { rejectBuild(build); return }
                for (; build.published < build.local.length; ++build.published) {
                    const row = build.local[build.published]
                    projectedGroups.set(projectionKey(row.nativeKind, row.seriesKey), row)
                }
                if (allItems.length === 0) publishScanPreview()
                else scanPreviewTimer.start()
            }
            // Yield to input and painting, without waiting a whole display
            // interval for each batch of local database reads.
            if (build.sliced && ++build.slices % 5 !== 0) Qt.callLater(adapter.buildNext)
            else buildTimer.start()
            return
        }
        // Joining saved progress and resolving artwork candidates can itself
        // take many frames. Keep that work under the same input budget.
        if (!build.merged) {
            pendingProgress = false
            build.merged = Data.deduplicate(build.local.map(Data.copy))
            build.joined = []
            build.plans = []
        }
        for (let i = build.joined.length; i < build.merged.length; ++i) {
            const row = joinAudiobookArtwork(joinProgress(build.merged[i]))
            build.joined.push(row)
            build.plans.push(artworkPlan(row))
            if (build.sliced && Date.now() >= deadline && i + 1 < build.merged.length) {
                Qt.callLater(adapter.buildNext)
                return
            }
        }
        if (!buildIsCurrent(build)) { rejectBuild(build); return }
        scanPreviewTimer.stop()
        projectedGroups = new Map(build.local.map(row => [projectionKey(row.nativeKind, row.seriesKey), row]))
        if (!indexing) scanPreviewPending = false
        projectionBuild = null
        unmatchedItems = build.unmatched; hiddenItems = build.hiddenRows
        publishLocal(build.joined, build.plans)
        indexArtwork()
        if (needsRefresh) catchUpTimer.start()
        if (pendingProgress) progressTimer.start()
        if (Object.keys(pendingArtwork).length) artworkTimer.start()
        // A cache hit can synchronously invalidate the projection; request only
        // after this snapshot is committed so one show cannot starve the rest.
        if (build.catalogues.size) {
            catalogueQueue = Array.from(build.catalogues)
            catalogueTimer.start()
        }
    }
    property var catalogueQueue: []
    property Timer catalogueTimer: Timer {
        interval: 25
        onTriggered: {
            if (adapter.suspended || !adapter.catalogueQueue.length) return
            adapter.call("requestTheatreCatalogue", [adapter.catalogueQueue.shift()], null)
            if (adapter.catalogueQueue.length) start()
        }
    }
    function joinProgress(row) {
        var clean = Object.assign({}, row, {progress:0, progressFraction:0, progressText:"", lastReadMs:0,
            finished:false, completed:false, hasProgress:false, progressRecord:null, resumePath:"", resumeOffline:false})
        return Data.joinProgress(clean, progressStore, admission, function(file) {
            return file.seriesKey ? call("shelfEpisode", [file.seriesKey, file.id], {}) : {}
        })
    }
    // Hemanth, 30 December 2026: a loose video with no catalogue match is not a movie.
    // It stays in Unmatched and in search.
    function looseVideo(row) { return row.kind === "movie" && !row.identified }
    function artworkPlan(row) {
        const shelves = {movie: "movies", show: "shows", book: "books"}
        const shelf = row.awaitingTheatreCatalogue || looseVideo(row) ? "" : row.audiobook ? "audiobooks" : shelves[row.kind]
        const alternatives = (row.coverCandidates || []).concat((row.copies || []).map(copy => copy.coverUrl))
        return {row:row, shelf:shelf, sources:shelf ? PosterPolicy.candidates(row.cover, alternatives) : [], display:null}
    }
    function publishLocal(rows, plans) {
        if (!plans) {
            const decorated = rows.map(joinAudiobookArtwork)
            if (rows === allItems && decorated.every((row, index) => row === rows[index])) return
            rows = decorated
            const previous = new Map(shelfArtworkPlans.map(plan => [plan.row.id, plan]))
            plans = rows.map(row => {
                const existing = previous.get(row.id)
                return existing && existing.row === row ? existing : artworkPlan(row)
            })
        }
        allItems = rows
        shelfArtworkPlans = plans
        publishReadyShelves()
        updateHighlights()
    }
    function clearShelfArtwork() {
        shelfArtworkTimer.stop()
        probeTimer.stop()
        probeQueue = null
        shelfArtworkPlans = []
        shelfArtworkActive.clear()
        shelfArtworkResults.clear()
        shelfArtworkChecking = false
        for (let i = 0; i < artworkProbes.count; ++i) {
            const probe = artworkProbes.itemAt(i)
            if (!probe) continue
            probe.requestUrl = ""
            probe.source = ""
        }
    }
    function finishShelfArtwork(probe, timedOut) {
        const url = probe.requestUrl
        if (!url || (!timedOut && probe.status !== Image.Ready && probe.status !== Image.Error)) return
        shelfArtworkResults.set(url, probe.status === Image.Ready)
        shelfArtworkActive.delete(url)
        probe.requestUrl = ""
        if (timedOut) probe.source = ""
        if (!suspended) {
            shelfArtworkTimer.start()
            if (probeQueue) probeTimer.start()
        }
    }
    function publishReadyShelves() {
        if (suspended && shelfArtworkPlans.length) return
        const shelves = {movies: [], shows: [], books: [], audiobooks: [], audio: [], manga: []}
        const pending = new Set()
        const titleScans = indexing ? library?.titleScanProgress : null
        const previous = new Map(movies.concat(shows, books, audiobooks).map(row => [row.id, row]))
        for (const plan of shelfArtworkPlans) {
            if (!plan.shelf) {
                if (plan.row.kind === "audio") shelves.audio.push(plan.row)
                if (plan.row.kind === "comic") shelves.manga.push(plan.row)
                continue
            }
            let cover = ""
            for (const url of plan.sources) {
                if (!shelfArtworkResults.has(url)) {
                    pending.add(url)
                    break
                }
                if (shelfArtworkResults.get(url)) {
                    cover = url
                    break
                }
            }
            const old = previous.get(plan.row.id)
            if (!cover && plan.sources.length && old && old.seriesKey === plan.row.seriesKey
                    && shelfArtworkResults.get(old.cover))
                cover = old.cover
            if (!cover) {
                if (titleScans?.[plan.row.seriesKey])
                    shelves[plan.shelf].push(plan.row)
                continue
            }
            if (!plan.display || plan.display.cover !== cover)
                plan.display = Object.assign({}, plan.row, {cover: cover, coverUrl: cover, poster: cover,
                    coverCandidates: [], shelfArtworkSize: shelfArtworkSize,
                    identity: Object.assign({}, plan.row.identity, {coverUrl: cover})})
            shelves[plan.shelf].push(plan.display)
        }
        for (const name of Object.keys(shelves)) publishShelf(name, shelves[name])
        shelfArtworkChecking = pending.size > 0 || shelfArtworkActive.size > 0
        for (const url of shelfArtworkActive) pending.delete(url)
        probeQueue = pending.values()
        fillProbes()
    }
    function fillProbes() {
        if (suspended || !probeQueue) return
        for (let i = 0; i < artworkProbes.count; ++i) {
            const probe = artworkProbes.itemAt(i)
            if (!probe || probe.requestUrl) continue
            const request = probeQueue.next()
            if (request.done) { probeQueue = null; break }
            const url = request.value
            shelfArtworkActive.add(url)
            probe.requestUrl = url
            probe.source = url
            // A cache hit may preserve a probe's previous Ready status.
            finishShelfArtwork(probe)
        }
    }
    function invalidateAudiobookArtwork() {
        audiobookArtwork.clear()
        audiobookArtworkTimer.start()
    }
    function joinAudiobookArtwork(row) {
        if (!row.audiobook) return row
        const localCover = row.payload.coverUrl || (row.items[0] || {}).coverUrl || ""
        const evidence = row.audiobookEvidence
        let sources = AudiobookBridge.vaultCoverSources(null, null, localCover)
        if (!sources.length && audiobookCatalog && evidence) {
            const key = JSON.stringify(evidence)
            if (!audiobookArtwork.has(key)) {
                const copy = {workEvidence: evidence}
                const work = AudiobookBridge.findVaultWork(audiobookCatalog, copy)
                audiobookArtwork.set(key, AudiobookBridge.vaultCoverSources(work, copy))
            }
            sources = audiobookArtwork.get(key)
        }
        const cover = sources[0] || ""
        const candidates = sources.slice(1)
        const previous = row.coverCandidates || []
        if (row.cover === cover && candidates.length === previous.length
                && candidates.every((url, index) => url === previous[index])) return row
        return Object.assign({}, row, {cover: cover, coverUrl: cover, poster: cover,
            coverCandidates: candidates, identity: Object.assign({}, row.identity, {coverUrl: cover})})
    }
    function retainRowOrder(previous, rows) {
        const remaining = new Map(rows.map(row => [row.seriesKey || row.id, row]))
        const ordered = []
        for (const row of previous) {
            const key = row.seriesKey || row.id
            if (remaining.has(key)) {
                ordered.push(remaining.get(key))
                remaining.delete(key)
            }
        }
        return ordered.concat(Array.from(remaining.values()))
    }
    function publishShelf(name, rows) {
        const previous = adapter[name]
        if (preserveScanOrder && (name === "movies" || name === "shows" || name === "books" || name === "audiobooks"))
            rows = retainRowOrder(previous, rows)
        if (rows.length !== previous.length || rows.some((row, index) => row !== previous[index]))
            adapter[name] = rows
    }
    function rejoinProgress() {
        if (suspended || projectionBuild?.merged) { pendingProgress = true; return }
        pendingProgress = false
        var mapped = {}, grouped = {}
        Object.keys(serverRows).forEach(function(id) { mapped[id] = serverRows[id].map(joinProgress) })
        Object.keys(serverGroups).forEach(function(id) {
            grouped[id] = serverGroups[id].map(function(group) {
                return Object.assign({}, group, {items:group.items.map(joinProgress)})
            })
        })
        serverRows = mapped; serverGroups = grouped
        publishLocal(allItems.map(joinProgress))
    }
    function indexArtwork() {
        var targets = {}
        ;[allItems, unmatchedItems, hiddenItems].forEach(function(rows, bucket) {
            rows.forEach(function(row, index) {
                var keys = [row.seriesKey]
                ;(row.copies || []).forEach(function(copy) { keys.push(copy.key) })
                ;(row.items || []).forEach(function(file) { keys.push(file.id); keys.push(file.path) })
                keys.forEach(function(key) {
                    if (!key) return
                    var target = bucket + ":" + index
                    if (!targets[key]) targets[key] = {}
                    targets[key][target] = [bucket, index]
                })
            })
        })
        artworkTargets = targets
    }
    function patchArtwork(row, updates) {
        var out = Data.copy(row)
        function group(copy) { return updates[copy.key] ? Object.assign({}, copy, {coverUrl:updates[copy.key]}) : copy }
        function file(item) { var cover = updates[item.id] || updates[item.path]; return cover ? Object.assign({}, item, {coverUrl:cover}) : item }
        out.payload = group(row.payload || {})
        out.copies = (row.copies || []).map(group)
        out.items = (row.items || []).map(file)
        out.progressItems = (row.progressItems || []).map(file)
        var covered = out.copies.find(function(copy) { return !!copy.coverUrl })
        var cover = out.payload.coverUrl || (covered ? covered.coverUrl : "") || (out.items[0] || {}).coverUrl || ""
        out.cover = cover; out.poster = cover; out.coverUrl = cover
        out.identity = Object.assign({}, row.identity, {coverUrl:cover})
        return out
    }
    function flushArtwork() {
        if (suspended || projectionBuild || metadataTimer.running) return
        var updates = pendingArtwork, affected = {}
        pendingArtwork = ({})
        Object.keys(updates).forEach(function(key) {
            const source = PosterPolicy.candidates(updates[key])[0]
            if (shelfArtworkResults.get(source) === false) shelfArtworkResults.delete(source)
            var targets = artworkTargets[key] || {}
            Object.keys(targets).forEach(function(target) { affected[target] = targets[target] })
        })
        const buckets = [allItems, unmatchedItems, hiddenItems]
        const patched = []
        Object.keys(affected).forEach(function(target) {
            var location = affected[target]
            const bucket = location[0], index = location[1]
            if (!patched[bucket]) patched[bucket] = buckets[bucket].slice()
            patched[bucket][index] = patchArtwork(buckets[bucket][index], updates)
        })
        if (patched[1]) unmatchedItems = patched[1]
        if (patched[2]) hiddenItems = patched[2]
        if (patched[0]) publishLocal(patched[0])
    }
    function refreshServers() {
        serversDirty = suspended
        if (suspended) return
        var connections = homeServers ? homeServers.serverTabs || [] : [], mapped = {}, grouped = {}, remote = [], tabs = []
        for (var s = 0; s < connections.length; ++s) {
            var connection = Data.copy(connections[s])
            connection.profileGeneration = homeServers.profileGeneration
            connection.authRequired = connection.state === "needsReconnect"
            connection.disabled = connection.state === "disabled" || connection.enabled === false
            connection.offline = connection.state === "unavailable"
            connection.stateLabel = ({cached:"Cached library", pending:"Waiting to refresh", refreshing:"Refreshing",
                ready:"Library ready", unavailable:"Server unavailable", needsReconnect:"Reconnect in Sync Center", disabled:"Disabled in Sync Center"})[connection.state] || "Cached library"
            var libraries = !connection.disabled && typeof homeServers.serverLibraries === "function" ? homeServers.serverLibraries(connection.id) : []
            var projected = [], groups = [], seen = {}
            for (var l = 0; l < libraries.length; ++l) {
                var manifest = libraries[l], items = [], titles = manifest.titles || []
                for (var t = 0; t < titles.length; ++t) {
                    var title = Data.copy(titles[t])
                    title.state = manifest.state || connection.state; title.dimmed = manifest.dimmed || connection.dimmed
                    var item = Data.joinProgress(Data.serverRow(title, connection), progressStore)
                    items.push(item)
                    if (!seen[item.id]) { seen[item.id] = true; projected.push(item) }
                }
                groups.push({id:manifest.id, name:manifest.name, kind:manifest.kind, items:items,
                    state:manifest.state || connection.state, dimmed:!!manifest.dimmed || !!connection.dimmed})
            }
            connection.count = projected.length
            tabs.push(connection); mapped[connection.id] = projected; grouped[connection.id] = groups; remote = remote.concat(projected)
        }
        servers = tabs; serverRows = mapped; serverGroups = grouped
        updateHighlights()
    }
    function updateHighlights() {
        var local = allItems, remote = []
        Object.keys(serverRows).forEach(function(id) { remote = remote.concat(serverRows[id]) })
        continueItems = Data.continuing(local.concat(remote))
        const keyFor = row => row.kind + ":" + (row.seriesKey || row.id)
        const resumable = new Set(continueItems.filter(row => !row.serverId).map(keyFor))
        const recent = local.filter(row => Data.heroMedium(row) && !looseVideo(row) && !resumable.has(keyFor(row)))
        recent.sort((a, b) => b.addedAt - a.addedAt)
        heroItems = continueItems.filter(Data.heroMedium).concat(recent)
    }
    function rowsForKind(kind) {
        if (kind === "movie" || kind === "movies") return movies
        if (kind === "show" || kind === "shows" || kind === "series") return shows
        if (kind === "book" || kind === "books") return books
        if (kind === "audio") return audio
        if (kind === "audiobooks") return audiobooks
        if (kind === "manga") return manga
        if (kind === "hidden") return hiddenItems
        if (kind === "unmatched" || kind === "needs-match") return unmatchedItems
        return allItems
    }
    function providerProjection() {
        return ["jellyfin", "emby", "plex"].map(function(key) {
            var connections = adapter.servers.filter(server => server.provider === key)
            var enabled = connections.filter(server => server.enabled !== false && server.state !== "disabled")
            var rows = [], groups = [], byId = {}
            enabled.forEach(function(server) {
                ;(adapter.serverRows[server.id] || []).forEach(function(row) {
                    var existing = byId[row.id]
                    if (existing) {
                        var provenance = existing.sourceServerIds.concat([server.id])
                        if ((existing.offline && !row.offline) || (existing.dimmed && !row.dimmed)) Object.assign(existing, row)
                        existing.sourceServerIds = provenance
                    } else {
                        var projected = Object.assign({}, row, { sourceServerIds: [server.id] })
                        byId[row.id] = projected
                        rows.push(projected)
                    }
                })
                ;(adapter.serverGroups[server.id] || []).forEach(function(group) {
                    var label = (connections.length > 1 ? server.name + " · " : "") + (group.name || group.title || qsTr("Library"))
                    groups.push(Object.assign({}, group, {
                        id: server.id + ":" + group.id,
                        sourceLibraryId: group.id,
                        serverId: server.id,
                        name: label, title: label
                    }))
                })
            })
            var unavailable = enabled.filter(server => server.offline || server.state === "unavailable")
            var reconnect = enabled.filter(server => server.authRequired || server.needsReconnect || server.state === "needsReconnect")
            var state = !connections.length ? "disconnected" : !enabled.length ? "disabled"
                : enabled.some(server => server.state === "ready") ? "ready"
                : enabled.some(server => server.state === "refreshing" || server.state === "pending") ? "refreshing"
                : reconnect.length ? "needsReconnect" : unavailable.length ? "unavailable" : "cached"
            var status = []
            if (state === "disabled") status.push(qsTr("Connections disabled · Manage in Sources"))
            else {
                if (unavailable.length) status.push(unavailable.length === 1 ? qsTr("1 server unavailable") : qsTr("%1 servers unavailable").arg(unavailable.length))
                if (reconnect.length) status.push(reconnect.length === 1 ? qsTr("1 server needs sign-in") : qsTr("%1 servers need sign-in").arg(reconnect.length))
                if (!status.length && state === "cached") status.push(qsTr("Saved libraries · Refresh in Sync Center"))
                if (state === "refreshing") status.push(qsTr("Updating libraries…"))
            }
            return { id: key, provider: key, name: key === "jellyfin" ? "Jellyfin" : key === "emby" ? "Emby" : "Plex",
                connected: connections.length > 0, connectionCount: connections.length, enabled: enabled.length > 0,
                state: state, offline: enabled.length > 0 && unavailable.length === enabled.length,
                authRequired: enabled.length > 0 && reconnect.length === enabled.length,
                dimmed: enabled.length > 0 && enabled.every(server => server.dimmed || server.offline || server.authRequired),
                statusText: status.join(" · "), count: rows.length, rows: rows, groups: groups }
        })
    }
    function providerKey(id) {
        var server = servers.find(row => row.id === id)
        return server ? server.provider : id
    }
    function rowsForServer(id) {
        var provider = providers.find(row => row.id === id)
        return provider ? provider.rows : serverRows[id] || []
    }
    function groupsForServer(id) {
        var provider = providers.find(row => row.id === id)
        return provider ? provider.groups : serverGroups[id] || []
    }
    function attachExtras(row, show) {
        if (!row || !show || row.nativeKind !== "video" || show.kind !== "show") return false
        var ok = call("attachExtrasToShow", [row.seriesKey, show.seriesKey], false)
        refresh(); return ok
    }
    function extrasForShow(show) { return show ? call("extrasForShow", [show.seriesKey], []) : [] }
    function search(query, view, serverId) { return Data.search(serverId ? rowsForServer(serverId) : rowsForKind(view), query) }
    function rescan(path) {
        if (busy) return false
        var rootPath = path || (roots.length ? roots[0].path : "")
        if (!rootPath) return false
        return call("rescanRoot", [rootPath, true], false) !== false
    }
    function groupAction(method, row) {
        if (!row || row.serverId) return false
        var copies = row.copies || [row.payload || row], ok = true
        for (var i = 0; i < copies.length; ++i) if (!call(method, [copies[i].key], false)) ok = false
        refresh(); return ok
    }
    function hide(row) { return groupAction("hideGroup", row) }
    function restore(row) { return groupAction("restoreGroup", row) }
    function identify(row, result) {
        if (!row || row.serverId) return false
        var ok = result ? call("identifyGroupWith", [row.seriesKey, result], false) : call("identifyGroup", [row.seriesKey], false)
        refresh(); return ok
    }
    // Candidate UI can also use the existing VaultIdentifyDialog (including explicit network fallback).
    function matchingCandidates(query, kind) {
        var provider = null
        if (kind === "video" || kind === "movie" || kind === "show") provider = typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null
        return provider && CatalogDelivery.available(provider) ? provider.search(query, 20) : []
    }
    function addFolder(path) { call("addFolder", [path], null) }
    function forgetRoot(path) { call("forgetRoot", [path], null) }
    function reveal(path) { return call("revealInExplorer", [path], false) }
    function scanIgnore() { return call("scanIgnore", [], []) }
    function setScanIgnore(patterns) { call("setScanIgnore", [patterns], null) }
    function cancelScan() { if (indexingCancellable) call("cancelScan", [], null) }
    function refreshServer(id) { if (homeServers && typeof homeServers.refresh === "function") homeServers.refresh(id) }
}
