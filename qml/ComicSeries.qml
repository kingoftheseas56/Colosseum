// ComicSeries — the western-comics series page (Tankoban mode). A GetComics tag IS
// the series (ratified 2026-07-04: GetComics for both catalog and download, iTunes
// posters on top, no metadata brain in v1). The shelf is the tag's release posts,
// newest-first, lightly grouped: collections (TPB/omnibus/treasury) lead, single
// issues follow. Each release = ONE volume unit (TB2-ratified: TPB is king) — a
// single archive download, ingested by `Comics` into ONE canonical CBZ the reader
// opens directly (CBZ-in-place, 2026-08-06: a readable CBZ moves in unextracted;
// anything else extracts then repacks). Legacy page dirs migrate on boot.
// Covers: each release's own og_image (exact by construction); iTunes art is the
// series-level hero only. Same glass-over-wallpaper language as MangaSeries.

import QtQuick
import QtQuick.Window
import "ComicsApi.js" as Api
import "ComicResolve.js" as Resolve
import "ExtensionsCatalog.js" as ExtensionCatalog
import "EssentialInstall.js" as EssentialInstall
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: page
    property real contentBottomInset: 0
    focus: true
    activeFocusOnTab: true
    property Item backdrop
    property string seriesTitle: ""
    property string tagSlug: ""            // GetComics tag slug — the series identity
    property int    tagId: 0               // WP tag id (0 = resolve from the slug)
    property string poster: ""             // iTunes series art (fetched here if empty)
    // ---- baked mode (availability-first catalogue, spec 2026-07-17): the run-scoped
    //      series page. Injected releases from ComicsCatalog skip live tag resolution;
    //      everything else — sections, filter/sort, downloads, reader — is inherited.
    property var bakedReleases: null       // null = live shelf; []+ = catalogue-fed
    property int gcdId: 0                  // the GCD run id (baked mode identity)
    // ---- pack mode (Slice 5, 2026-08-07): a downloads-backed multi-volume shelf. The
    //      demuxed volumes live in the downloads index (packVolumes() hands them back as
    //      {mains, extras}); we inject them as bakedReleases the same way openGcdSeries
    //      injects a catalogue run, but the identity is an explicit packSeriesId (the
    //      parent's seriesId, e.g. "gc:chew") instead of a gcdId. When non-empty, this
    //      mode wins over live (tagSlug) and catalogue (gcdId): packSeriesId is set BEFORE
    //      openChapterId so ComicReaderShell mounts with a stable progress key (df003eb).
    property string packSeriesId: ""       // pack-injection mode: the downloads-backed series identity

    // Arc 19: injectable service seams preserve production defaults while letting the
    // consume-vs-acquire contract run deterministically in an offscreen harness.
    property var comicsRef: (typeof Comics !== "undefined") ? Comics : null
    property var extensionsRef: (typeof Extensions !== "undefined") ? Extensions : null
    readonly property bool tankorentEnabled:
        ExtensionCatalog.sourceEnabled(page.extensionsRef, "colosseum.well.indexers")
    signal openExtensionsRequested()
    property var progressRef: (typeof Progress !== "undefined") ? Progress : null
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    // reader chrome verbs (Windows-window vocabulary, same as MangaSeries)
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
        titleReady: !page.loading
        titlePrimary: issueCatalogue.titlePrimary
        titleSections: issueCatalogue.titleSections
    }

    // --- resolved state ---
    property var releases: []              // [{id,url,name,cover,year,sizeMB,synopsis,collection}]
    property int totalReleases: 0          // GetComics' own count (> releases.length while loading / past cap)
    property bool loading: true
    property string errorMsg: ""
    // Progress/reader key: live shelf = "gc:<tag>" (unchanged); baked mode = "gcd:<run>"
    // ("gcd:…".indexOf("gc:") !== 0 — the continue router can't confuse the two); pack mode =
    // the explicit packSeriesId (the parent seriesId, e.g. "gc:chew" — stable from injection).
    // packSeriesId wins when set: a pack shelf is downloads-backed, not tag- or catalogue-fed.
    readonly property string seriesId: packSeriesId.length > 0 ? packSeriesId
                                     : bakedReleases !== null ? "gcd:" + gcdId
                                     : "gc:" + (tagSlug || ("title-" + encodeURIComponent(seriesTitle)))

    // Foreground consumption intent is ephemeral. Download state remains entirely
    // owned by ComicDownloader and survives navigation/cancellation independently.
    property int _readIntentGeneration: 0
    property string pendingReadReleaseId: ""
    property string pendingReadSeriesId: ""
    property var pendingReadRelease: null
    readonly property bool pendingReadActive: page.pendingReadReleaseId.length > 0
    readonly property int _progressRevision:
        page.progressRef && page.progressRef.revision !== undefined ? Number(page.progressRef.revision) : 0
    readonly property var resumeRec: {
        var revisionDependency = page._progressRevision
        return page.progressRef && page.seriesId.length
            ? page.progressRef.get("comic", page.seriesId) : ({})
    }

    // ── See downloaded ──────────────────────────────────────────────────────
    // LocalDownloads groups this series' downloaded issues under "comic:<seriesId>". The
    // rows are local records, so the filter works offline; an issue the shelf has not
    // listed (no refresh yet) still shows from its download record. LocalDownloads.revision
    // moves on every finish, removal or missing file.
    property var localDownloadsRef: (typeof LocalDownloads !== "undefined") ? LocalDownloads : null
    property bool seeDownloaded: false
    readonly property var downloadedIssueRows: {
        var ld = page.localDownloadsRef
        if (!ld || !page.seriesId.length || typeof ld.items !== "function") return []
        var revision = ld.revision // re-read on every download change
        return (ld.items("tankoban", "comic:" + page.seriesId) || [])
            .filter(function(r) { return r.itemKind === "issue" && !r.missing })
    }
    readonly property bool hasDownloaded: page.downloadedIssueRows.length > 0
    onHasDownloadedChanged: if (!page.hasDownloaded) page.seeDownloaded = false
    function _downloadedReleases() {
        var dl = page.downloadedIssueRows, wanted = ({}), seen = ({}), out = []
        for (var i = 0; i < dl.length; i++) wanted[String(dl[i].id)] = true
        for (var j = 0; j < page.releases.length; j++) {
            var id = String(page.releases[j].id)
            if (wanted[id] && !seen[id]) { out.push(page.releases[j]); seen[id] = true }
        }
        for (var k = 0; k < dl.length; k++) {
            var d = dl[k], did = String(d.id)
            if (seen[did]) continue
            var row = { id: did, url: "", name: String(d.label || d.title || ""), cover: String(d.art || ""),
                        year: 0, sizeMB: Math.round(Number(d.bytes || 0) / 1048576), synopsis: "",
                        collection: false }
            if (page.packSeriesId.length) row.packRole = "main"
            out.push(row)
        }
        return out
    }
    // natural compare: digit runs compare as numbers, so "#2" sorts before "#10"
    function natCmp(a, b) {
        var ax = String(a).toLowerCase().match(/(\d+)|(\D+)/g) || []
        var bx = String(b).toLowerCase().match(/(\d+)|(\D+)/g) || []
        for (var i = 0; i < Math.max(ax.length, bx.length); i++) {
            var av = ax[i], bv = bx[i]
            if (av === undefined) return -1
            if (bv === undefined) return 1
            if (/^\d/.test(av) && /^\d/.test(bv)) {
                var d = Number(av) - Number(bv)
                if (d) return d
            } else if (av !== bv) return av < bv ? -1 : 1
        }
        return 0
    }
    readonly property var shown: seeDownloaded ? _downloadedReleases() : releases
    readonly property var issueMatches: Resolve.matchIssues(issueCatalogue.issues, releases).byIssue
    function releaseRow(release) {
        const number = /#\s*(\d+(?:\.\d+)?)/.exec(release.name)
        return {
            id: String(release.id), name: release.name, number: number ? number[1] : undefined, release: release,
            image: release.cover || "", opening: release.synopsis || "",
            group: !page.packMode ? "" : release.packRole === "extra" ? qsTr("Extras") : qsTr("Volumes"),
            meta: [release.year, fmtMB(release.sizeMB)].filter(Boolean).join("  ·  ")
                || (release.catalogueUrl ? qsTr("Grand Comics Database") : "")
        }
    }
    // ---- pack mode (Slice 5): split the injected rows by packRole. The API (packVolumes)
    //      already separates mains from extras and orders each by packOrder ASCENDING (v1
    //      first); the filter here just re-derives the two lists from the flat releases array
    //      so the section model stays consistent with filter/sort. ----
    // A pack shelf is one whose rows carry packRole. A universe collection with no GCD id also
    // pins a packSeriesId (its "gc:posts:<id>" identity), but its rows are plain releases;
    // treating it as a pack filtered every row out and left the table empty.
    readonly property bool packMode: packSeriesId.length > 0
                                     && releases.some(function(r) { return !!r.packRole })
    readonly property var packMains: shown.filter(function(r) { return r.packRole === "main" })
    readonly property var packExtras: shown.filter(function(r) { return r.packRole === "extra" })
    // the reader's chapter list. Pack mode = MAINS ONLY, DESCENDING by packOrder (v8→v1, index 0
    // = newest/highest volume — the crossing convention: nextEntry steps index-1 toward v1, the
    // natural reading order). The API hands mains ascending; we reverse here. Extras NEVER appear
    // in the crossing chain — opening one sets page.soloChapters (a single-entry array) at click.
    // Live/catalogue mode = every release newest-first (crossing = next issue), unchanged.
    readonly property var chaptersModel: packMode
        ? packMains.slice().sort(function(a, b) { return (b.packOrder || 0) - (a.packOrder || 0) })
                    .map(function(r) { return { id: r.id, name: r.name } })
        : releases.map(function(r) {
            return { id: r.id, name: r.name, url: r.url, cover: r.cover, sizeMB: r.sizeMB }
        })

    function dismissIssueRemoval() { return issueCatalogue.dismissRemoval() }

    Theme { id: theme }

    onTagSlugChanged: resolve()
    onSeriesIdChanged: {
        if (torrentSources.open) torrentSources.hide()
        page.seeDownloaded = false
        page.dismissIssueRemoval()
        page._invalidateReadIntent()
    }
    property bool componentReady: false
    Component.onCompleted: {
        componentReady = true
        if (bakedReleases !== null) applyBakedReleases()
        else if (tagSlug.length || seriesTitle.length) resolve()
    }
    Component.onDestruction: page._invalidateReadIntent()

    onBakedReleasesChanged: if (componentReady) applyBakedReleases()
    function applyBakedReleases() {
        if (bakedReleases === null) return               // switching back to live: resolve() owns it
        const gen = ++resolveGeneration
        releases = Api.catalogueRows(bakedReleases, seriesTitle)
        if (!releases.length && gcdId > 0 && seriesTitle.length)
            releases = [{ id: "gcd:series:" + gcdId, name: seriesTitle, collection: false,
                          catalogueUrl: "https://www.comics.org/series/" + gcdId + "/" }]
        totalReleases = releases.length
        loading = false; errorMsg = ""
        if (!poster.length && seriesTitle.length)
            Api.posterFor(seriesTitle + " comic", function(art) { if (art && bakedReleases !== null && gen === page.resolveGeneration) page.poster = art })
        enrichBaked()
    }
    // one WP call (chunked) fills covers+sizes onto the baked rows; rows paint instantly
    // from the catalogue, art fades in when the response lands. Generation-guarded —
    // the page is reused across opens.
    property int _bakedGen: 0
    function enrichBaked() {
        var gen = ++_bakedGen
        var ids = []
        for (var i = 0; i < releases.length; i++)
            if (!releases[i].catalogueUrl && (!releases[i].cover || !releases[i].sizeMB)) ids.push(releases[i].id)
        if (!ids.length) return
        Api.postsById(ids, function(map) {
            if (gen !== page._bakedGen || page.bakedReleases === null) return
            var out = page.releases.slice()
            for (var j = 0; j < out.length; j++) {
                var e = map[out[j].id]
                if (e) out[j] = Object.assign({}, out[j], {
                    cover: out[j].cover || e.cover || "",
                    sizeMB: out[j].sizeMB || e.sizeMB || 0,
                    year: out[j].year || e.year || 0 })
            }
            page.releases = out
        })
    }

    function offerTitleSearch() {
        loading = false
        revealGuard.stop()
        if (!seriesTitle) return
        releases = [{ id: "series:" + seriesId, name: seriesTitle, cover: poster, collection: false }]
        totalReleases = 1
    }

    property int resolveGeneration: 0
    function resolve() {
        const gen = ++resolveGeneration
        if (bakedReleases !== null) return   // catalogue-fed: nothing to resolve
        loading = true; errorMsg = ""; releases = []
        revealGuard.restart()
        if (!poster.length && seriesTitle.length)
            Api.posterFor(seriesTitle + " comic", function(art) { if (art && gen === page.resolveGeneration) page.poster = art })
        if (tagId > 0) { loadReleases(gen); return }
        if (!tagSlug.length) {
            // title-only open (a Top-10 tile, a genre-page tile): SLUG-FIRST (2026-07-12).
            // WP's tag search is token-OR + count-ordered — popular titles get flooded out
            // of their own results ("Absolute Batman" ranks under "Batman", 1417 releases),
            // so blind tags[0] opened the WRONG franchise shelf or nothing. The exact slug
            // derived from the title has no ambiguity. If no tag matches,
            // keep the selected title available for a user-directed search.
            if (!seriesTitle.length) { errorMsg = "No series tag."; loading = false; return }
            var wantNorm = String(seriesTitle).toLowerCase()
                .replace(/\(\d{4}\)/g, "").replace(/\[[^\]]*\]/g, "")
                .replace(/[^a-z0-9]+/g, " ").replace(/\s+/g, " ").trim()
            Api.tagBySlug(wantNorm.replace(/\s+/g, "-"), function(exact) {
                if (gen !== page.resolveGeneration) return
                if (exact) {
                    page.tagId = exact.tagId
                    page.tagSlug = exact.tag    // change signal re-enters resolve() on the tagId path
                    return
                }
                Api.searchSeries(page.seriesTitle, function(tags) {
                    if (gen !== page.resolveGeneration) return
                    if (!tags || !tags.length) {
                        page.offerTitleSearch()
                        return
                    }
                    var pick = null
                    for (var i = 0; i < tags.length; i++) {
                        var tn = String(tags[i].title).toLowerCase()
                            .replace(/[^a-z0-9]+/g, " ").replace(/\s+/g, " ").trim()
                        if (tn === wantNorm) { pick = tags[i]; break }
                    }
                    if (!pick) { page.offerTitleSearch(); return }
                    page.tagId = pick.tagId
                    page.tagSlug = pick.tag
                })
            })
            return
        }
        Api.tagBySlug(tagSlug, function(t) {
            if (gen !== page.resolveGeneration) return
            if (!t) { page.offerTitleSearch(); return }
            page.tagId = t.tagId
            if (!page.seriesTitle.length) page.seriesTitle = t.title
            loadReleases(gen)
        })
    }
    function loadReleases(gen) {
        Api.releases(tagId, function(rs, total) {   // fires twice on multi-page series: page 1, then all
            if (gen !== page.resolveGeneration) return
            page.releases = rs || []
            page.totalReleases = total || page.releases.length
            page.loading = false
            revealGuard.stop()
            if (!page.releases.length) page.offerTitleSearch()
        })
    }
    Timer { id: revealGuard; interval: 12000; repeat: false; onTriggered: page.loading = false }

    function collectionEntry() {
        return { "id": page.seriesId, "type": "comic",
                 "title": page.seriesTitle, "cover": page.poster,
                 "payload": ({ "tag": page.tagSlug, "tagId": page.tagId }) }
    }

    function fmtMB(mb) {
        if (!mb) return ""
        return mb >= 1024 ? (mb / 1024).toFixed(1) + " GB" : mb + " MB"
    }

    // ===================== consumption intent (Arc 19) =====================
    function _releaseSnapshot(release) {
        if (!release) return null
        return { "id": String(release.id || ""), "name": String(release.name || ""),
                 "url": String(release.url || ""), "sizeMB": Number(release.sizeMB || 0),
                 "packRole": String(release.packRole || "") }
    }

    function _stateOf(releaseId) {
        var service = page.comicsRef
        if (!service || !service.statusOf) return "none"
        var status = service.statusOf(String(releaseId || "")) || ({})
        return String(status.state || "none")
    }

    function _inFlightState(state) {
        return state === "resolving" || state === "queued"
            || state === "downloading" || state === "extracting"
    }

    function _clearReadIntent() {
        page.pendingReadReleaseId = ""
        page.pendingReadSeriesId = ""
        page.pendingReadRelease = null
    }

    function _invalidateReadIntent() {
        page._readIntentGeneration += 1
        page._clearReadIntent()
    }

    function _beginReadIntent(release) {
        var snap = page._releaseSnapshot(release)
        if (!snap || !snap.id.length) return 0
        page._readIntentGeneration += 1
        page.pendingReadReleaseId = snap.id
        page.pendingReadSeriesId = page.seriesId
        page.pendingReadRelease = snap
        return page._readIntentGeneration
    }

    function _readIntentMatches(releaseId, generation) {
        return page.pendingReadActive
            && String(releaseId) === page.pendingReadReleaseId
            && Number(generation) === page._readIntentGeneration
            && page.pendingReadSeriesId === page.seriesId
    }

    function _openRelease(release) {
        var snap = page._releaseSnapshot(release)
        if (!snap || !snap.id.length) return false
        if (snap.packRole === "extra")
            page.soloChapters = [ { "id": snap.id, "name": snap.name } ]
        else
            page.soloChapters = null
        cinematicLayer.claim(snap.id)
        page.openChapterId = snap.id
        page.openChapterLabel = snap.name
        return true
    }

    function _completePendingRead(releaseId, generation) {
        var id = String(releaseId || "")
        if (!page._readIntentMatches(id, generation)) return false
        if (page._stateOf(id) !== "done") return false
        var service = page.comicsRef
        var pages = service && service.localPages ? (service.localPages(id) || []) : []
        if (!pages.length) return false
        var release = page.pendingReadRelease
        page._clearReadIntent()
        return page._openRelease(release)
    }

    function requestTankorent(resume) {
        const id = page.seriesId
        if (EssentialInstall.request(page, page.Window.window, "colosseum.well.indexers", function() {
                if (page.seriesId === id && resume) resume()
            })) return true
        page.openExtensionsRequested()
        return false
    }

    function _startDownload(release) {
        var snap = page._releaseSnapshot(release)
        var service = page.comicsRef
        if (!snap || !snap.id.length || !service || !service.downloadIssue) return false
        if (!page.tankorentEnabled) return false
        service.downloadIssue(snap.id, snap.url, page.seriesId, page.seriesTitle, snap.name,
                              snap.sizeMB * 1024 * 1024)
        if (typeof Collection !== "undefined")
            Collection.add("tankoban", page.collectionEntry())
        return true
    }

    function readRelease(release, stateHint) {
        var snap = page._releaseSnapshot(release)
        if (!snap || !snap.id.length) return false
        if (stateHint === "dead") return false
        var state = page._stateOf(snap.id)
        if (state === "done") {
            page._invalidateReadIntent()
            return page._openRelease(snap)
        }
        if (!page._inFlightState(state) && !page.tankorentEnabled)
            return page.requestTankorent(function() { page.readRelease(snap, stateHint) })
        if (!page._inFlightState(state) && (!snap.url || page.extensionsRef?.tankorentGetComicsSelected === false))
            return page.downloadRelease(snap, stateHint)
        var generation = page._beginReadIntent(snap)
        if (!generation) return false
        if (page._inFlightState(state)) return true
        if (page._startDownload(snap)) return true
        if (page._readIntentMatches(snap.id, generation)) page._invalidateReadIntent()
        return false
    }

    function releaseOf(row) {
        return row.release || page.issueMatches[row.issue.id] || {id: row.id, name: row.issue.title}
    }
    function readCinematic(release) {
        cinematicLayer.target = String(release.id)
        page.readRelease(release)
    }

    function downloadRelease(release, stateHint) {
        var snap = page._releaseSnapshot(release)
        if (!snap || !snap.id.length) return false
        var state = page._stateOf(snap.id)
        if (state === "done" || page._inFlightState(state)) return false
        if (!page.tankorentEnabled)
            return page.requestTankorent(function() { page.downloadRelease(snap, stateHint) })
        page._invalidateReadIntent()
        torrentSources.show({ issueId: snap.id, seriesId: page.seriesId, seriesTitle: page.seriesTitle,
            editionTitle: snap.name, postUrl: snap.url, bytes: snap.sizeMB * 1024 * 1024 })
        return true
    }

    Connections {
        target: page.comicsRef
        ignoreUnknownSignals: true
        function onFinished(releaseId) {
            if (!page.pendingReadActive || String(releaseId) !== page.pendingReadReleaseId) return
            page._completePendingRead(String(releaseId), page._readIntentGeneration)
        }
        function onFailed(releaseId, reason) {
            if (page.pendingReadActive && String(releaseId) === page.pendingReadReleaseId)
                page._invalidateReadIntent()
        }
        function onRemoved(releaseId) {
            if (page.pendingReadActive && String(releaseId) === page.pendingReadReleaseId)
                page._invalidateReadIntent()
        }
    }

    // ===================== visual tree =====================
    Rectangle { anchors.fill: parent; color: "#000000" }
    ComicIssueCatalogue {
        id: issueCatalogue
        anchors.fill: parent
        visible: !page.loading
        editionsOnly: page.packSeriesId.length > 0
        seriesKey: page.seriesId
        seriesTitle: page.seriesTitle
        lookupRun: () => page.gcdId && typeof ComicsCatalog !== "undefined" ? ComicsCatalog.series(page.gcdId) : null
        issueId: issue => String(page.issueMatches[issue.id]?.id || issue.id)
        otherIssues: page.shown.filter(release => !release.collection).sort((a, b) => page.natCmp(a.name, b.name)).map(page.releaseRow)
        editions: (page.packMode ? page.packMains.concat(page.packExtras)
            : page.shown.filter(release => release.collection || editionsOnly).sort((a, b) => page.natCmp(a.name, b.name)))
            .map(page.releaseRow)
        cover: page.poster
        library: page.comicsRef
        libraryEntry: page.collectionEntry()
        collectionReference: CollectionsReferences.comic(page)
        resumeRecord: page.resumeRec
        setupText: page.tankorentEnabled || !page.releases.length ? "" : qsTr("Set up Tankorent")
        downloadedAvailable: page.hasDownloaded
        seeDownloaded: page.seeDownloaded
        titleNavigator: titleNav
        contentBottomInset: Math.max(page.contentBottomInset, titleNav.tvDockBottomInset)
        onSeeDownloadedToggled: page.seeDownloaded = !page.seeDownloaded
        onSetupRequested: page.requestTankorent()
        onReadRequested: row => { cinematicLayer.target = ""; page.readRelease(page.releaseOf(row)) }
        onDownloadRequested: row => page.downloadRelease(page.releaseOf(row))
        cinematicAvailable: cinematicLayer.available
        onCinematicRequested: row => page.readCinematic(page.releaseOf(row))
        onResumeRequested: page._openRelease({id: page.resumeRec.resume.chapterId, name: page.resumeRec.resume.chapterLabel || ""})
        onBackRequested: { page._invalidateReadIntent(); page.backRequested() }
        onMinimizeRequested: { page._invalidateReadIntent(); page.minimizeRequested() }
        onFullscreenRequested: page.fullscreenRequested()
        onCloseRequested: { page._invalidateReadIntent(); page.closeRequested() }
    }
    BackAction {
        visible: page.loading
        x: theme.margin; y: 28; z: 20
        onTriggered: { page._invalidateReadIntent(); page.backRequested() }
    }

    // ---- clean loading state ----
    Column {
        visible: page.loading
        opacity: page.loading ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        anchors.centerIn: parent
        width: parent.width * 0.7
        spacing: 14
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: page.seriesTitle
            color: theme.ink; font.family: theme.display; font.pixelSize: 34
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
        }
        Text {
            width: parent.width; horizontalAlignment: Text.AlignHCenter
            text: page.errorMsg.length ? page.errorMsg : "Loading…"
            color: page.errorMsg.length ? "#e6a3a3" : theme.inkDim
            font.family: theme.ui; font.pixelSize: 14
        }
    }

    // ---- reader overlay: the SAME recreated reader, fed by the Comics store ----
    // Direct child (not a Loader+Component) for the same id-resolution reason as
    // MangaSeries' reader. `western: true` flips its page/download source to Comics.
    property string openChapterId: ""
    property string openChapterLabel: ""
    readonly property alias lanistaReader: readerLayer
    function requestReaderEscape() {
        if (page.cinematic) page.readerBackRequested()
        else if (readerLayer.visible) readerLayer.closeTop()
    }
    // Transient: when non-null, the reader binds THIS as its chapters array instead of
    // chaptersModel. Set by _openRelease() when an extra is clicked (single-entry — no crossing).
    // Cleared (null) when a main is clicked, restoring the full mains-descending chain.
    property var soloChapters: null
    MangaReader {
        id: readerLayer
        anchors.fill: parent; z: 60
        visible: page.openChapterId.length > 0 && !page.cinematic
        western: true
        backdrop: page.backdrop
        seriesTitle: page.seriesTitle
        seriesId: page.seriesId
        seriesCover: page.poster
        chapters: page.soloChapters || (page.openChapterId.startsWith("locg:") && issueCatalogue.hasIssues
            ? issueCatalogue.issues.slice().reverse().map(issue => ({
                id: issue.id, name: issue.title, cover: issue.cover
            })) : page.chaptersModel)
        chapterId: page.cinematic ? "" : page.openChapterId
        chapterLabel: page.openChapterLabel
        // Do NOT clear openChapterId here — Main.qml's closeComicReader() reads it (still live)
        // to pick the right teardown lane. Clearing it first would make that routing fall
        // through to the wrong branch.
        onBackRequested: page.readerBackRequested()
        onMinimizeRequested: page.readerMinimizeRequested()
        onFullscreenRequested: page.readerFullscreenRequested()
        onCloseRequested: page.readerCloseRequested()
        cinematicAvailable: cinematicLayer.available && issueCatalogue.issueRows.some(row => String(row.id) === curChapterId)
        onCinematicRequested: (id, label, at) => cinematicLayer.takeOver(id, label, at)
    }

    property alias cinematic: cinematicLayer.shown
    ComicCinematic {
        id: cinematicLayer
        anchors.fill: parent; z: 60
        owner: page
        store: page.comicsRef
        progress: page.progressRef
        seriesId: page.seriesId
        cover: page.poster
        chapters: readerLayer.chapters
        onNextRequested: id => {
            const row = issueCatalogue.issueRows.find(row => row.id === id)
            page.readCinematic(row ? page.releaseOf(row) : chapters.find(entry => String(entry.id) === id))
        }
    }

    ComicTorrentSourcesPage {
        id: torrentSources
        extensionsRef: page.extensionsRef
        z: 70
        comicsApi: page.comicsRef
        backdrop: page.backdrop
        onOpenRequested: (issueId, label) => page._openRelease({id: issueId, name: label})
        onDirectStarted: if (typeof Collection !== "undefined") Collection.add("tankoban", page.collectionEntry())
    }
}
