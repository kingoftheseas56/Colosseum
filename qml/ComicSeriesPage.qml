// Comic series detail: editions, League issue catalogue, and the offline reader.
// ORDER: the DISPLAY table is ascending (#1 first — Hemanth's reading-order redline), but
// the READER's chapter model stays newest-first (LOCG's native date-desc), because its
// crossing advances toward index 0 (so finishing #1 goes to #2).

import QtQuick
import QtQuick.Window
import "ExtensionsCatalog.js" as ExtensionCatalog
import "EssentialInstall.js" as EssentialInstall
import "ComicResolve.js" as Resolve
import "LocgApi.js" as Locg
import "ComicsApi.js" as GcApi
import "ComicsDb.js" as ComicsDb
import "ComicEditions.js" as Editions
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: page
    readonly property bool chapterMode: issueCatalogue.chapterMode
    property real contentBottomInset: 0
    focus: true
    activeFocusOnTab: true
    property Item backdrop
    property string seriesTitle: ""
    property string cover: ""

    signal backRequested()
    signal openExtensionsRequested()
    property var extensionsRef: typeof Extensions !== "undefined" ? Extensions : null
    readonly property bool tankorentEnabled:
        ExtensionCatalog.sourceEnabled(page.extensionsRef, "colosseum.well.indexers")
    readonly property string tcId: "colosseum.well.tankoyomi-comics"
    property var issueDownloader: typeof Downloads !== "undefined" ? Downloads : null
    property var issueLibrary: typeof Comics !== "undefined" ? Comics : null
    property var pendingIssue: null
    property bool usingLiveIssue: false
    property bool issueAtLast: false
    property string issueMessage: ""
    property string messageId: ""          // the row the message belongs to
    property int libraryRevision: 0
    function issueInfo(issue) {
        const match = /#\s*(\d+(?:\.\d+)?)\s*$/.exec(issue.title)
        const date = String(issue.date || "").match(/\b(\d{4})\b/)
        return { id: String(issue.id), label: issue.title, title: page.seriesTitle, provider: "auto",
                 number: match ? match[1] : "", year: date ? Number(date[1]) : 0,
                 startYear: issueCatalogue.startYear, seriesId: "gc:" + (page.gcTag || page.locgId.replace(/^locg:/, "")) }
    }
    function savedIssueId(issue) {
        if (!issueLibrary) return ""
        if (issueLibrary.statusOf(issue.id)?.state === "done") return String(issue.id)
        const old = gcMatch?.byIssue?.[issue.id]?.id
        return old && issueLibrary.statusOf(String(old))?.state === "done" ? String(old) : ""
    }
    function findIssue(id) {
        return issueCatalogue.issues.find(iss => iss.id === id || gcMatch?.byIssue?.[iss.id]?.id === id)
    }
    function openSaved(id, label, atLast) {
        pendingIssue = null
        usingLiveIssue = false
        issueLive.stop()
        issueAtLast = !!atLast
        cinematicLayer.claim(id)
        openChapterLabel = label
        openChapterId = id
    }
    // Cinematic Reading plays an issue that is not here from the web, its pages arriving behind the player.
    function readCinematic(issue) {
        cinematicLayer.target = savedIssueId(issue) || String(issue.id)
        requestIssue(issue, true, false)
    }
    function requestIssue(issue, live, atLast, remainingSources) {
        const info = issueInfo(issue)
        const sources = remainingSources || (live ? ["readcomicsonline", "readfreecomicsonline", "xoxocomic"] : [])
        if (sources.length) info.provider = sources[0]
        const local = savedIssueId(issue)
        issueMessage = ""
        messageId = issueCatalogue.issueId(issue)
        if (local) { openSaved(local, info.label, atLast); return }
        if (!info.number) {                   // a one-shot: search for it by name
            showEditionSources({id: messageId, name: info.label, edition: {cover: issue.cover || ""}})
            return
        }
        const generation = attachGen
        if (!ExtensionCatalog.sourceEnabled(extensionsRef, tcId)) {
            if (!EssentialInstall.request(page, page.Window.window, tcId, function() {
                if (generation === page.attachGen && ExtensionCatalog.sourceEnabled(page.extensionsRef, page.tcId))
                    page.requestIssue(issue, live, atLast)
            })) page.openExtensionsRequested()
            return
        }
        if (!issueDownloader || typeof issueDownloader.startComicIssue !== "function") {
            issueMessage = qsTr("Tankoyomi Comics is unavailable in this build.")
            return
        }
        if (live) {
            pendingIssue = {info: info, issue: issue, atLast: !!atLast, remaining: sources.slice(1)}
            if (!issueLive.open(info.id, info.seriesId, info)) {
                pendingIssue = null
                issueMessage = issueLive.error
            } else if (cinematicLayer.target === info.id) {     // its loading screen does the waiting
                usingLiveIssue = true
                cinematicLayer.claim(info.id)
                openChapterLabel = info.label
                openChapterId = info.id
            }
        } else if (!issueDownloader.startComicIssue(info, false)) {
            issueMessage = qsTr("Could not start this download. Check the download drive.")
        }
    }
    // Asked for by Continue: it starts once the issue is listed. The reader's saved place goes by gcTag.
    property string continueIssueId: ""
    property bool continueCinematic: false
    readonly property var continueIssue: continueIssueId.length && (continueCinematic || gcTag.length)
        ? findIssue(continueIssueId) : null
    onContinueIssueChanged: if (continueIssue) Qt.callLater(() => {
        const issue = page.continueIssue
        page.continueIssueId = ""
        if (issue && page.continueCinematic) page.readCinematic(issue)
        else if (issue) page.requestIssue(issue, true, false)
    })
    MangaLivePageStore {
        id: issueLive
        downloader: page.issueDownloader
        function downloadIssue(id) {
            const issue = page.findIssue(id)
            if (issue) page.requestIssue(issue, false, false)
        }
        onReadyToRead: id => {
            const pending = page.pendingIssue
            if (!pending || id !== pending.info.id) return
            page.issueMessage = ""
            page.pendingIssue = null
            page.usingLiveIssue = true
            page.issueAtLast = pending.atLast
            page.openChapterLabel = pending.info.label
            page.openChapterId = id
        }
        // Cinematic starts from the page it was left on, which need not be the first.
        onPageAvailable: id => { if (page.cinematic && page.pendingIssue?.info.id === id) page.pendingIssue = null }
        onPageUnavailable: (id, index, reason) => {
            if (page.pendingIssue?.info.id !== id) return
            if (index > 0 && !page.cinematic) return
            const pending = page.pendingIssue
            page.pendingIssue = null
            issueLive.stop()
            if (pending.remaining.length) {
                page.requestIssue(pending.issue, true, pending.atLast, pending.remaining)
                return
            }
            if (page.cinematic) page.openChapterId = ""
            page.issueMessage = index === 0
                ? qsTr("The first page would not load.")
                : reason
        }
    }
    Connections {
        target: page.issueLibrary
        ignoreUnknownSignals: true
        function onFinished(id) {
            if (id === cinematicLayer.target && !page.openChapterId.length)
                page.openSaved(id, page.findIssue(id)?.title || "", false)
            if (page.findIssue(id) && typeof Collection !== "undefined") Collection.add("tankoban", page.collectionEntry())
        }
        // An old download carries its old name. Once it is gone the row goes back to the League issue.
        function onRemoved(id) { if (!issueCatalogue.issues.some(issue => issue.id === id)) ++page.libraryRevision }
    }
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal readerMinimizeRequested()
    signal readerFullscreenRequested()
    signal readerCloseRequested()
    // Back used to be swallowed locally (clearing openChapterId just revealed this page
    // underneath); it now raises upward like the other three verbs, so Main.qml can route it
    // through the same teardown authority Close already uses and land on the Tankoban library.
    signal readerBackRequested()
    Keys.onPressed: (event) => {
        if (!page.openChapterId.length && !torrentSources.open && titleNav.handleTitleArrow(event)) event.accepted = true
    }
    Keys.onReleased: (event) => titleNav.handleRelease(event)
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    readonly property string automationFocusedObject: titleNav.automationActiveFocusIdentity
    KeyboardSpatialNavigator {
        id: titleNav
        root: page
        editableVerticalExit: true
        titleReady: page.locgId.length > 0 && !issueCatalogue.loading
        titlePrimary: issueCatalogue.titlePrimary
        titleSections: issueCatalogue.titleSections
    }

    // --- resolved state ---
    property bool loading: true
    property string errorMsg: ""

    // Keep existing local GetComics IDs readable. New issues use the League ID.
    readonly property var gcIssueRows: (issueCatalogue.hasIssues ? issueCatalogue.issues : locgIssuesRaw.slice().reverse()).map(function(iss) {
        var post = (gcMatch && gcMatch.byIssue) ? gcMatch.byIssue[iss.id] : null
        const revision = page.libraryRevision
        return { issueId: page.savedIssueId(iss) || iss.id, label: iss.title, date: iss.date || "",
                 cover: iss.cover || post?.cover || page.cover || "",
                 postUrl: post ? post.url : "", sizeMB: post ? (post.sizeMB || 0) : 0,
                 matched: !!post }
    })

    // reader order = NEWEST-first (MangaReader contract: index-1 = newer, next-issue
    // walks toward 0). Keep issue navigation separate from collected editions.
    readonly property var chaptersModel: page.findIssue(page.openChapterId) ? gcIssueRows.slice().reverse().map(iss => ({
                  id: iss.issueId, name: iss.label, url: iss.postUrl, cover: iss.cover, sizeMB: iss.sizeMB,
                  number: parseInt(String(iss.label || "").replace(/[^0-9]/g, ""), 10) || 0
              }))
              : ((gcMatch && gcMatch.collections) || []).map(function(p) {
                  return { id: p.id, name: p.name, url: p.url, cover: p.cover || "",
                           sizeMB: p.sizeMB || 0, number: 0 } })

    // resume affordance (Progress records comic issues under kind "comic", id "gc:"+gcTag)
    readonly property var resumeRec: (typeof Progress !== "undefined")
        ? (gcTag.length ? Progress.get("comic", "gc:" + gcTag) : null)
        : null

    Theme { id: theme }

    // --- LOCG catalogue entry: the catalogue is the brain. Rows are LOCG's own issue
    //     list (never dark); GetComics attaches ONTO them via Resolve.matchIssues. ---
    property string locgId: ""              // "locg:<id>" — the ONLY entry
    property var locgMeta: ({})             // {publisher, rating, startYear…} from LOCG
    property bool notAvailable: false       // No matching GetComics tag. Individual issues remain searchable.

    // GC mode: LOCG issue rows + GetComics content verbs. gcMode flips true once a series
    // resolves to a GetComics tag (false while resolving or when nothing carries it).
    readonly property bool gcMode: gcTag.length > 0
    property string gcTag: ""               // GC tag slug — "gc:"+gcTag is the reader/progress seriesId
    property string gcTagId: ""             // numeric tag id — feeds GcApi.releases()
    property var locgIssuesRaw: []          // LOCG issue list, date-desc as served
    property var gcMatch: ({ byIssue: {}, collections: [] })

    // DB-first (comics-brain step 3): if the weekly comics_db.json carries this series, render the
    // editions straight from it — no live LOCG/GetComics resolution. Otherwise fall through to
    // the old live attach() flow below. ComicsDb.ready() falls back gracefully when the sidecar
    // isn't loaded.
    readonly property var dbSeries: (page.locgId.length && ComicsDb.ready())
                                    ? ComicsDb.series(page.locgId) : null

    // Generation guard: this page is REUSED across series opens (Main.openComicSeries reassigns
    // locgId without unloading), and the live attach() path fires async callbacks. Every attach
    // bumps attachGen; each async callback below bails unless its captured gen is still current —
    // otherwise a slow no-match callback for a PREVIOUS series clobbers page state (notAvailable,
    // rows) on the series now on screen. Bumped on EVERY attach, incl. the DB path, so a pending
    // live callback for a prior series can't paint over a DB-backed series' ledger.
    property int attachGen: 0
    onLocgIdChanged: {
        pendingIssue = null
        if (issueLive) issueLive.stop()
        usingLiveIssue = false
        cinematicLayer.target = ""
        issueMessage = ""
        if (torrentSources.open) torrentSources.hide()
        attach()
    }
    function attach() {
        var gen = ++page.attachGen
        if (!locgId.length) return
        // Read ComicsDb FRESH for the branch decision — do NOT trust the page.dbSeries binding
        // here. Inside onLocgIdChanged, that binding (which also depends on locgId) may not have
        // re-evaluated yet, so it can return the PREVIOUS series' cached value: a DB-backed series
        // would then wrongly take the live path, fire Resolve.resolve, and its own no-match set
        // notAvailable=true over a fully-catalogued series. The binding stays for rendering.
        var dbHit = (ComicsDb.ready() && locgId.length) ? ComicsDb.series(locgId) : null
        page.gcMatch = ({ byIssue: {}, collections: [] })
        page.locgIssuesRaw = []
        page.gcTagId = ""
        if (dbHit) {                         // DB has it → the ledger renders; skip live resolution
            page.gcTag = String(locgId).replace(/^locg:/, "")   // download/reader namespace
            page.loading = false
            page.notAvailable = false
            return
        }
        notAvailable = false
        loading = true
        // clear any prior series' attach so a no-match (or a reused layer) can't leave
        // stale gcMode rows behind the "not available" overlay
        page.gcTag = ""
        page.errorMsg = ""
        Resolve.resolve({ id: locgId, title: seriesTitle, startYear: (locgMeta.startYear || 0) },
            function(res) {
                if (gen !== page.attachGen) return           // stale: we've navigated on
                if (!res.attached) {
                    page.gcTag = page.locgId.replace(/^locg:/, "")
                    page.notAvailable = true
                    page.loadGc(gen)
                    return
                }
                var parts = String(res.sourceId).split("|")
                page.gcTag = parts[0]
                page.gcTagId = parts.length > 1 ? parts[1] : ""
                page.loadGc(gen)
            })
    }
    function loadGc(gen) {
        // rows are LOCG's issue list (catalogue-first); GC attaches onto them
        Locg.seriesFirstBatch(locgId, function(det, meta) {
            if (gen !== page.attachGen) return               // stale: a newer series is on screen
            page.locgIssuesRaw = (det && det.issues) ? det.issues : []
            if (!page.locgIssuesRaw.length && page.seriesTitle) {
                // A series can still be searched when neither catalogue has an issue list.
                page.locgIssuesRaw = [{ id: "series:" + page.locgId, title: page.seriesTitle, cover: page.cover }]
            }
            if (!page.locgIssuesRaw.length || !page.gcTagId) {
                page.loading = false
                return
            }
            GcApi.releases(Number(page.gcTagId), function(posts) {
                if (gen !== page.attachGen) return           // stale: drop late release data
                // fires twice on big archives (page 1, then full) — reassignment is the refresh
                page.gcMatch = Resolve.matchIssues(page.locgIssuesRaw, posts || [])
                page.loading = false
            })
        })
    }

    function requestTankorent(owner, resume) {
        if (!EssentialInstall.request(owner, page.Window.window, "colosseum.well.indexers", resume))
            page.openExtensionsRequested()
    }

    function showTorrentSources(context) {
        const series = page.locgId
        if (!page.tankorentEnabled) {
            page.requestTankorent(page, function() {
                if (page.locgId === series && page.tankorentEnabled) torrentSources.show(context)
            })
            return
        }
        torrentSources.show(context)
    }

    function readRow(row) {
        if (page.issueLibrary?.statusOf(row.id)?.state === "done") page.openSaved(row.id, row.name, false)
        else page.showEditionSources(row)
    }

    function showEditionSources(row) {
        const edition = row.edition
        showTorrentSources({
            issueId: row.id, seriesId: "gc:" + gcTag, seriesTitle: seriesTitle,
            editionTitle: String(edition.display_title || edition.title || row.name),
            postUrl: edition.url || Editions.postUrl(edition), bytes: (edition.sizeMB || 0) * 1024 * 1024,
            isbn: String(edition.isbn || ""), collects: String(edition.collects || ""),
            format: String(edition.format || ""), year: String(edition.published || ""),   // the format keeps a wrong printing out
            cover: String(edition.cover || cover || "")
        })
    }

    function collectionEntry() {
        return { "id": page.locgId, "type": "comic",
                 "title": page.seriesTitle, "cover": page.cover,
                 "payload": ({ "locgMeta": page.locgMeta }) }
    }

    ComicIssueCatalogue {
        id: issueCatalogue
        anchors.fill: parent
        seriesKey: page.locgId
        leagueId: page.locgId
        seriesTitle: page.seriesTitle
        lookupRun: () => page.dbSeries || page.locgMeta
        issueId: issue => {
            const revision = page.libraryRevision
            return page.savedIssueId(issue) || String(issue.id)
        }
        // Nobody lists its issues: the series itself is the one thing to look for.
        otherIssues: loading ? [] : page.gcIssueRows.map(row => ({
            id: row.issueId, name: row.label, image: row.cover, edition: {url: row.postUrl, sizeMB: row.sizeMB}
        }))
        editions: page.dbSeries ? Editions.rows(page.dbSeries)
            : (page.gcMatch?.collections || []).map(post => ({
                id: String(post.id), name: post.name, image: post.cover || "", edition: post,
                meta: [post.year, post.sizeMB ? qsTr("%1 MB").arg(post.sizeMB) : ""].filter(Boolean).join("  ·  ")
            }))
        cover: page.cover || page.dbSeries?.cover || ""
        creators: Editions.creators(page.dbSeries)
        synopsis: Editions.synopsis(page.dbSeries)
        publisher: page.dbSeries?.publisher || page.locgMeta?.publisher || ""
        startYear: Number(page.dbSeries?.year || page.locgMeta?.startYear || 0)
        library: page.issueLibrary
        issueDownloader: page.issueDownloader
        batchAvailable: chapterMode
        libraryEntry: page.collectionEntry()
        collectionReference: CollectionsReferences.locg(libraryEntry)
        resumeRecord: page.resumeRec
        pendingId: page.pendingIssue || page.issueMessage ? page.messageId : ""
        pendingError: page.issueMessage
        setupText: !chapterMode && !page.tankorentEnabled ? qsTr("Set up Tankorent") : ""
        titleNavigator: titleNav
        contentBottomInset: Math.max(page.contentBottomInset, titleNav.tvDockBottomInset)
        onSetupRequested: page.requestTankorent(page)
        cinematicAvailable: cinematicLayer.available
        onCinematicRequested: row => {
            if (row.issue) { page.readCinematic(row.issue); return }
            cinematicLayer.target = row.id
            page.readRow(row)
        }
        onReadRequested: row => {
            cinematicLayer.target = ""
            if (row.issue) page.requestIssue(row.issue, true, false)
            else page.readRow(row)
        }
        onDownloadRequested: row => row.issue ? page.requestIssue(row.issue, false, false) : page.showEditionSources(row)
        onResumeRequested: {
            const resume = page.resumeRec.resume, issue = page.findIssue(resume.chapterId)
            if (issue) page.requestIssue(issue, true, false)
            else page.openSaved(resume.chapterId, resume.chapterLabel || "", false)
        }
        onBackRequested: page.backRequested()
        onMinimizeRequested: page.minimizeRequested()
        onFullscreenRequested: page.fullscreenRequested()
        onCloseRequested: page.closeRequested()
    }

    // ---- reader overlay: Comics store + comic progress; chapters = newest-first ----
    property string openChapterId: ""
    onOpenChapterIdChanged: if (!openChapterId && issueLive) {
        pendingIssue = null
        usingLiveIssue = false
        issueLive.stop()
    }
    property string openChapterLabel: ""
    readonly property alias lanistaReader: readerLayer
    function requestReaderEscape() {
        if (page.cinematic) page.readerBackRequested()
        else if (readerLayer.visible) readerLayer.closeTop()
    }
    MangaReader {
        id: readerLayer
        anchors.fill: parent; z: 60
        visible: page.openChapterId.length > 0 && !page.cinematic
        western: true                           // GetComics content: page/download store is Comics
        pageStore: page.usingLiveIssue ? issueLive : page.issueLibrary
        liveReadingEnabled: !!page.findIssue(page.openChapterId)
        openAtLast: page.issueAtLast
        onChapterReadRequested: (id, atLast) => {
            const issue = page.findIssue(id)
            if (issue) page.requestIssue(issue, true, atLast)
        }
        backdrop: page.backdrop
        seriesTitle: page.seriesTitle
        seriesId: "gc:" + page.gcTag
        seriesPage: page.locgId
        seriesCover: page.cover
        chapters: page.chaptersModel
        chapterId: page.cinematic ? "" : page.openChapterId
        chapterLabel: page.openChapterLabel
        // Do NOT clear openChapterId here — Main.qml's closeComicReader() reads it (still live)
        // to pick the right teardown lane. Clearing it first would make that routing fall
        // through to the wrong branch.
        onBackRequested: page.readerBackRequested()
        onMinimizeRequested: page.readerMinimizeRequested()
        onFullscreenRequested: page.readerFullscreenRequested()
        onCloseRequested: page.readerCloseRequested()
        cinematicAvailable: cinematicLayer.available && !!page.findIssue(curChapterId)
        onCinematicRequested: (id, label, at) => cinematicLayer.takeOver(id, label, at)
    }

    property alias cinematic: cinematicLayer.shown
    ComicCinematic {
        id: cinematicLayer
        anchors.fill: parent; z: 60
        owner: page
        store: page.usingLiveIssue ? issueLive : page.issueLibrary
        stream: page.usingLiveIssue ? issueLive : null
        nextStreams: ExtensionCatalog.sourceEnabled(page.extensionsRef, page.tcId)
        seriesPage: page.locgId
        onStreamFailed: reason => {
            if (!page.cinematic || page.pendingIssue) return        // another site is being tried
            page.openChapterId = ""
            page.issueMessage = reason
        }
        progress: typeof Progress !== "undefined" ? Progress : null
        // Not gcTag: that is the number or GetComics' name, whichever answers, and a saved place needs one name.
        seriesId: "gc:" + page.locgId.replace(/^locg:/, "")
        cover: page.cover
        chapters: page.chaptersModel
        onNextRequested: id => page.readCinematic(page.findIssue(id))
    }

    // ---- alternate torrent sources: full-screen picker opened from a ledger row.
    //      A sibling of the reader (they're mutually-exclusive overlays); acquisition
    //      rides the global Comics object under the same edition chId. ----
    ComicTorrentSourcesPage {
        id: torrentSources
        extensionsRef: page.extensionsRef
        onDirectStarted: Collection.add("tankoban", page.collectionEntry())
        onOpenRequested: (issueId, label) => page.openSaved(issueId, label, false)
        anchors.fill: parent
        z: 70
        backdrop: page.backdrop
    }
}
