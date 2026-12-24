// MangaSeries — the manga detail page. Colosseum series-view design (mock:
// agents/colosseum-series-mock.html, approved 2026-06-27). Floats over the wallpaper; metadata is
// inline (no glass pills); gold stays a sparing accent.
//
// Catalogue-independence Slice 2 (amended 2026-08-20): identity + masthead are now SYNCHRONOUS
// and provider-free — malId (Discover) or a single exact matchByTitle() candidate resolves via
// MalCatalog, and mangaById() supplies title/score/synopsis/poster/authors/genres straight from
// the baked db. No WeebCentral/Comick/AniList call remains on this page's browse path (purity
// law, spec §2.1). seriesId is "mal:"+malId on every resolved page, "" when identity never
// resolves (ambiguous/unknown title) — see resolve()/_applyCatalogRow() below.
//
// Catalogue-independence Slice 3 (2026-08-20): the volume shelf is now seeded straight from
// TankobanCatalog.volumes(resolvedMalId) — a count-only shelf with baked covers, no Comick/
// WeebCentral volume-db ladder feeding it at all (purity law). See _prepareTankoban() below.
// Opened from a Top-10 manga tile.

import QtQuick
import "comicreader"
import "MangaVolumes.js" as Vol
import QtQuick.Window
Item {
    id: page
    objectName: "mangaSeriesPage"
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    readonly property string automationFocusedObject: titleNav.automationActiveFocusIdentity
    Keys.onPressed: (event) => {
        if (!page.openChapterId.length && !sourcesPage.open && titleNav.handleTitleArrow(event))
            event.accepted = true
    }
    Keys.onReleased: (event) => titleNav.handleRelease(event)
    KeyboardSpatialNavigator {
        id: titleNav
        root: page
        editableVerticalExit: true
        titleReady: !page.loading && (page.chapterMode || readingRoom.opacity > 0.01)
        titlePrimary: page.chapterMode ? chapterSeriesView.keyboardContinue : (readingRoom.keyboardHeader?.keyboardPrimary ?? readingRoom.library.keyboardPrimary)
        titleSections: page.chapterMode ? chapterSeriesView.titleKeyboardSections
            : [readingRoom.keyboardHeader, ...readingRoom.library.titleKeyboardSections]
    }
    property Item backdrop
    property string seriesTitle: ""
    property string vaultMangaGroupKey: ""
    property var vaultLibraryRef: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    readonly property bool fromVault: vaultMangaGroupKey.length > 0
    readonly property bool fromVaultVolumes: vaultMangaGroupKey.startsWith("manga::volumes::")
    readonly property var chapterRows: fromVault ? vaultSources.chapters : chaptersModel
    // The readers take the newest first, and sources list either way. Turned round whole, never sorted:
    // chapter numbers start over with each season.
    readonly property var readerChapters: {
        const rows = page.chapterRows || []
        let up = 0
        for (let i = 1; i < rows.length; ++i) up += Math.sign(Number(rows[i].number) - Number(rows[i - 1].number)) || 0
        return up > 0 ? rows.slice().reverse() : rows
    }
    signal vaultChapterRequested(string path)
    signal vaultFilesRequested()
    onVaultMangaGroupKeyChanged: if (fromVault) chapterMode = !fromVaultVolumes

    VaultMangaSources {
        id: vaultSources
        anchors.fill: parent
        groupKey: page.vaultMangaGroupKey
        seriesId: page.fromVault && page.malId.length ? "mal:" + page.malId : ""
        seriesTitle: page.seriesTitle
        aliases: page.sourceSearchAliases
        library: page.vaultLibraryRef
        manga: page.mangaEngineRef
        downloader: page.downloadsRef
        tankoyomiEnabled: page.tankoyomiEnabled
        chapterCatalogueEnabled: !page.fromVaultVolumes || page.chapterMode
        onLocalChapterRequested: path => page.vaultChapterRequested(path)
        onOnlineChapterRequested: (id, label) => page._readChapter(id, label)
        onSetupRequested: page.openExtensionsRequested()
    }
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    // R1 (2026-08-21): the sources picker's honest empty-state route, forwarded
    // straight through to the host (Main.qml -> win.openExtensionsPage()) — this
    // page never opens Extensions itself.
    signal openExtensionsRequested()
    // the READER's own chrome, distinct from this page's topbar: minimize = the comic session
    // drops to the Colosseum taskbar; close = the session is closed (Windows-window vocabulary).
    signal readerMinimizeRequested()
    signal readerFullscreenRequested()
    signal readerCloseRequested()
    // Back used to be swallowed locally (clearing openChapterId just revealed this page
    // underneath); it now raises upward like the other three verbs, so Main.qml can route it
    // through the same teardown authority Close already uses and land on the Tankoban library.
    signal readerBackRequested()

    // --- catalogue-independence identity seams (Slice 2, amended 2026-08-20) ---
    // Injectable properties defaulting to the context objects (the TankobanDiscoverPage
    // pattern) so this page constructs bare in a harness. Production never overrides these.
    property var malCatalogRef: (typeof MalCatalog !== "undefined") ? MalCatalog : null
    property var tankobanCatalogRef: (typeof TankobanCatalog !== "undefined") ? TankobanCatalog : null
    property var tankobanVolumesRef: (typeof TankobanVolumes !== "undefined") ? TankobanVolumes : null
    property var mangaEngineRef: (typeof Manga !== "undefined") ? Manga : null
    property var downloadsRef: (typeof Downloads !== "undefined") ? Downloads : null
    property var progressRef: (typeof Progress !== "undefined") ? Progress : null
    property int _downloadAvailabilityRevision: 0

    // ── See downloaded ──────────────────────────────────────────────────────
    // LocalDownloads groups this series' downloads under "manga:<seriesId>": whole volumes
    // (Tankoban volume mode) and individually downloaded chapters, kept apart — a downloaded
    // volume never counts as its chapters. The rows are local records, so the filter works
    // offline; LocalDownloads.revision moves on every finish, removal or missing file.
    property var localDownloadsRef: (typeof LocalDownloads !== "undefined") ? LocalDownloads : null
    property bool seeDownloaded: false
    readonly property var _seriesDownloads: {
        var ld = page.localDownloadsRef
        if (!ld || !page.seriesId.length || typeof ld.items !== "function") return []
        var revision = ld.revision // re-read on every download change
        return (ld.items("tankoban", "manga:" + page.seriesId) || []).filter(function(r) { return !r.missing })
    }
    readonly property var downloadedVolumeRows: page._seriesDownloads.filter(function(r) { return r.itemKind === "volume" })
    readonly property var downloadedChapterRows: page._seriesDownloads.filter(function(r) { return r.itemKind === "chapter" })
    readonly property bool hasDownloaded: page.downloadedVolumeRows.length + page.downloadedChapterRows.length > 0
    onHasDownloadedChanged: if (!page.hasDownloaded) page.seeDownloaded = false
    // Chapter Mode under the filter: the catalogue's own rows for downloaded chapters, plus a
    // row from the download record for any the catalogue has not listed (offline, no refresh).
    readonly property var shownChapterRows: {
        var all = page.chapterRows || []
        if (!page.seeDownloaded) return all
        var wanted = ({}), seen = ({}), out = []
        var dl = page.downloadedChapterRows
        for (var i = 0; i < dl.length; i++) wanted[String(dl[i].id)] = dl[i]
        for (var j = 0; j < all.length; j++) {
            var id = String(all[j].id || "")
            if (wanted[id] !== undefined && !seen[id]) { out.push(all[j]); seen[id] = true }
        }
        for (var k = 0; k < dl.length; k++) {
            var d = dl[k], did = String(d.id)
            if (!seen[did]) out.push({ id: did, label: String(d.label || ""), name: String(d.label || "") })
        }
        return out
    }
    function _countText(n, one, many) { return n + " " + (n === 1 ? one : many) }
    readonly property string downloadedVolumesEmptyText: page.seeDownloaded && !page.downloadedVolumeRows.length
        ? qsTr("No whole volumes downloaded for this series.") : ""
    readonly property string downloadedVolumesSwitchText: page.downloadedVolumesEmptyText.length && page.downloadedChapterRows.length
        ? qsTr("See %1 in Chapter Mode").arg(page._countText(page.downloadedChapterRows.length, "downloaded chapter", "downloaded chapters")) : ""
    readonly property string downloadedChaptersEmptyText: page.seeDownloaded && !page.downloadedChapterRows.length
        ? qsTr("No chapters downloaded individually for this series.") : ""
    readonly property string downloadedChaptersSwitchText: page.downloadedChaptersEmptyText.length && page.downloadedVolumeRows.length && !page.isManhwa
        ? qsTr("See %1 in Tankoban Mode").arg(page._countText(page.downloadedVolumeRows.length, "downloaded volume", "downloaded volumes")) : ""
    signal resumeSavedRequested(var entry)
    signal languageSettingsRequested()

    // Chapter-mode CTA uses the existing ProgressStore record, never a discovery guess.
    // A completed download is required before presenting a one-click Continue action.
    readonly property var savedChapterEntry: {
        var progress = page.progressRef
        var revision = progress && progress.revision !== undefined ? progress.revision : 0
        if (!progress || !page.seriesId.length || typeof progress.get !== "function") return ({})
        var saved = progress.get("manga", page.seriesId) || ({})
        if (saved.id && String(saved.id) !== page.seriesId) return ({})
        var resume = saved.resume || ({})
        return String(resume.chapterId || "").trim().length ? saved : ({})
    }
    readonly property string savedChapterId: String((savedChapterEntry.resume || ({})).chapterId || "")
    readonly property bool savedChapterReady: {
        var revision = page._downloadAvailabilityRevision
        if (!page.savedChapterId.length || !page.downloadsRef
                || typeof page.downloadsRef.statusOf !== "function") return false
        var state = page.downloadsRef.statusOf(page.savedChapterId) || ({})
        return String(state.state || "") === "done" || (page.liveReadingEnabled && page.tankoyomiEnabled)
    }
    readonly property string savedChapterCtaLabel: {
        if (!page.savedChapterId.length) return ""
        var label = String(page.savedChapterEntry.sub || "saved chapter").trim()
        var number = String((page.savedChapterEntry.resume || ({})).chapterNumber || "")
        if (number.length && (label.toLowerCase() === "saved chapter" || label.toLowerCase() === "chapter"))
            label = qsTr("Chapter %1").arg(number)
        var position = Number((page.savedChapterEntry.resume || ({})).page || 0)
        return "Continue " + label + (isFinite(position) && position > 0
            ? " · p. " + Math.floor(position) : "")
    }
    function resumeSavedChapter() {
        if (!page.savedChapterReady || !page.progressRef) return false
        var fresh = page.progressRef.get("manga", page.seriesId) || ({})
        if (String((fresh.resume || ({})).chapterId || "") !== page.savedChapterId) return false
        var state = page.downloadsRef.statusOf(page.savedChapterId) || ({})
        if (String(state.state || "") !== "done") {
            if (!page.liveReadingEnabled || !page.tankoyomiEnabled) return false
            page._readChapter(page.savedChapterId, String(fresh.sub || "Chapter"), false, true)
            return true
        }
        page.resumeSavedRequested(fresh)
        return true
    }
    property var extensionsRef: (typeof Extensions !== "undefined") ? Extensions : null
    // Active-profile preference owner; injected in isolated QML harnesses.
    property var preferencesRef: (typeof ProfilePreferences !== "undefined") ? ProfilePreferences : null
    property bool _writingLanguagePreference: false
    readonly property bool hasSeriesLanguageOverride: {
        var revision = page.preferencesRef && page.preferencesRef.mangaLanguageRevision !== undefined
            ? page.preferencesRef.mangaLanguageRevision : 0
        return (page._seriesPreferredChapterLanguage().length > 0)
            || (!page.preferencesRef && page._chapterLanguageExplicit)
    }
    onPreferencesRefChanged: {
        page._chapterLanguageExplicit = false
        page._refreshChapterLanguages()
        if (page.chapterMode) page._loadChapterCatalogue(true)
    }
    property bool _lastTankoyomiEnabled: false
    readonly property var tankoyomiEntry: {
        var ext = page.extensionsRef
        if (!ext) return null
        var revision = ext.revision
        var rows = ext.installed() || []
        for (var i = 0; i < rows.length; ++i)
            if (rows[i] && String(rows[i].id || "") === "colosseum.well.tankoyomi")
                return rows[i]
        return null
    }
    readonly property bool tankoyomiEnabled: page.tankoyomiEntry?.enabled === true

    // Chapter mode is the Manhwa default and a sibling choice for other publications.
    // Enabled sources supply readable chapters. Weeb Central supplies the English catalogue before setup.
    property bool chapterMode: false
    property bool chapterCatalogueOnly: false
    property var chapterLanguages: []
    property string selectedChapterLanguage: "en"
    // A configured default owns the initial selection. Once the user chooses a
    // language on this page, live configuration changes may refresh its route but
    // must not silently replace that explicit choice.
    property bool _chapterLanguageExplicit: false
    property string chapterSourceSeriesId: ""
    property var chaptersModel: []
    property bool chaptersLoading: false
    property string chaptersError: ""
    property int _chapterRequestGeneration: 0
    property string _chapterRequestId: ""
    property string pendingReadChapterId: ""
    property string pendingReadChapterLabel: ""
    property string pendingReadChapterError: ""
    property bool _usingLiveReader: false
    property bool chapterReadLive: false
    readonly property bool chapterCanReadLive: !!page.downloadsRef
        && (page.fromVault ? vaultSources.onlineEnabled : page.tankoyomiEnabled && !page.chapterCatalogueOnly)
        && typeof page.downloadsRef.startLive === "function"
    onChapterModeChanged: {
        page.chapterReadLive = false
        if (titleNav.titleTvMode && !page.loading && !page.openChapterId.length && titleNav.activeItem())
            Qt.callLater(page.focusTvTitleEntry)
    }
    property bool _readerAtLast: false
    property bool _pendingReadAtLast: false
    readonly property bool liveReadingEnabled: !!(page.mangaEngineRef
        && page.mangaEngineRef.liveReadingEnabled === true)

    // Arc 19: a Read that needs transport stays a foreground consumption intent until
    // this exact series/volume becomes readable, the user leaves, or a newer Read wins.
    property int _readIntentGeneration: 0
    property string pendingReadVolumeId: ""
    property string pendingReadSeriesId: ""
    property bool _pendingReadViaSources: false
    readonly property bool pendingReadActive: page.pendingReadVolumeId.length > 0

    // --- resolved state ---
    property string malId: ""    // Slice C: Discover card's MAL id, when the series was opened from one
    property var malMatches: []
    signal malMatchSelected(string malId)
    property string seriesIdOverride: ""
    property string sourceSearchTitle: ""
    property var sourceSearchAliases: []
    property var sourceRequiredMarkers: []
    property string requestedVolumeNumber: "" // temporary universe volume landing
    onRequestedVolumeNumberChanged: Qt.callLater(page.openRequestedVolume)
    // The catalogue-resolved numeric identity (0 = unresolved). seriesId below is derived
    // from this ("mal:"+resolvedMalId) the moment a single row is found; a title that never
    // resolves to exactly one candidate leaves both at their unresolved value — the honest
    // shelf-less page, never a guess (identity-key vocabulary, plan Standing constraints).
    property int resolvedMalId: 0
    property var catalogRow: ({})   // the mangaById() row backing the masthead facts
    readonly property bool isManhwa: String(page.catalogRow.type || "").toLowerCase() === "manhwa"
    Timer { id: malSemanticRetry; interval: 75; onTriggered: page.resolve() }
    Connections {
        target: page.malCatalogRef
        ignoreUnknownSignals: true
        function onRevisionChanged() { if (Object.keys(page.catalogRow).length === 0) malSemanticRetry.restart() }
    }
    property string seriesId: ""
    property string seriesUrl: ""
    property string banner: ""
    property string cover: ""
    property string author: ""
    property string status: ""
    property int    year: 0
    property string synopsis: ""
    property var genres: []
    // real, not int: MAL scores are one-decimal (9.1) — an int property silently truncated
    // the masthead's ★ score (found live wiring this slice's harness). MangaReadingRoom's
    // own `score` property was already `real`; this was the mismatch.
    property real score: 0
    property bool loading: true
    property string errorMsg: ""
    // What the USER is shown. A source failing must not read as the page failing: once the
    // volumes are in, the shelf below is complete and unaffected, so a raw transfer error
    // (WeebCentral rate-limits with a 429) is both alarming and untrue. Derived, not baked
    // at error time, because the failure can land BEFORE the volumes do.
    readonly property string errorText: !errorMsg.length ? ""
        : (volumes.length
           ? "Couldn't reach WeebCentral just now, so the newest chapters aren't listed. The volumes below are unaffected."
           : errorMsg)

    // --- Tankoban mode ---
    // Manhwa uses chapters; other publications retain the existing volume gate.
    property bool tankobanMode: !page.isManhwa && volumes.length > 0
    property bool _tankobanPrepared: false
    // A per-series remote cache never makes the entire local catalogue ready.
    onResolvedMalIdChanged: page._requestCatalogueSeries()
    property int _catalogRevision: 0
    function _requestCatalogueSeries() {
        var tc = page.tankobanCatalogRef
        if (page.resolvedMalId > 0 && tc && typeof tc.requestSeries === "function")
            tc.requestSeries(page.resolvedMalId)
    }
    Connections {
        target: page.tankobanCatalogRef
        ignoreUnknownSignals: true
        function onSeriesChanged(malId) {
            if (malId !== page.resolvedMalId) return
            page._catalogRevision++
            page._tankobanPrepared = false
            page._prepareTankoban()
        }
    }

    // --- the truthful primary button (Slice 2, amended) ---
    // hasShelf reads the baked, provider-free catalogue count (Slice 1's TankobanCatalog) —
    // the honest "does this series have a known shelf at all" fact, independent of whether
    // any volume has been downloaded yet. Slice 3 owns actually SEEDING the shelf from this
    // source; here it only backs the button truth-table + the masthead scalar.
    readonly property var _tcInfo: (page._catalogRevision >= 0 && page.resolvedMalId > 0 && page.tankobanCatalogRef
                                     && (page.tankobanCatalogRef.ready() || (typeof page.tankobanCatalogRef.hasSeries === "function" && page.tankobanCatalogRef.hasSeries(page.resolvedMalId))))
        ? (page.tankobanCatalogRef.seriesInfo(page.resolvedMalId) || {}) : ({})
    readonly property var mangaMetadata: page.resolvedMalId > 0 && page.tankobanCatalogRef
        && typeof page.tankobanCatalogRef.mangaMetadata === "function"
        ? page.tankobanCatalogRef.mangaMetadata(page.resolvedMalId) : ({})
    readonly property bool hasShelf: (_tcInfo.volumeCount || 0) > 0
    readonly property var volumeCovers: {
        const out = ({})
        for (const row of page.hasShelf ? page.tankobanCatalogRef.volumes(page.resolvedMalId) || [] : [])
            if (row.cover) out[Vol.volumeToken(row)] = String(row.cover)
        return out
    }
    // vol1Ready reads TankobanVolumes directly (no new wiring — the existing seriesId-keyed
    // read every other TankobanVolumes consumer in this file already performs).
    readonly property bool _vol1Ready: {
        var svc = page.tankobanVolumesRef
        if (!svc || !page.seriesId.length) return false
        var rows = svc.volumesForSeries(page.seriesId) || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].number) === "1" && String(rows[i].state) === "ready") return true
        return false
    }
    readonly property string primaryAction: page._vol1Ready ? "open" : (page.hasShelf ? "get" : "search")
    // A REUSED page item (openSeries/openSeriesAt switching series) must re-prepare
    // for the new series, or it would keep the old series' volumes. Reset the prepare
    // latch + the reader's volume model whenever the id changes.
    onSeriesIdChanged: {
        page.seeDownloaded = false
        page.chapterReadLive = false
        page._invalidateReadIntent()
        page._invalidateChapterRequest()
        page._clearPendingChapterRead()
        page.chapterMode = false
        page.chapterSourceSeriesId = ""
        page._chapterLanguageExplicit = false
        page._refreshChapterLanguages()
        page.chaptersModel = []
        page.chaptersError = ""
        page._tankobanPrepared = false
        page.tankobanReaderEntries = []
    }

    // Reading history owns the reopen mode; live progress never changes this visit's selection.
    function _restoreReadingMode() {
        if (page.fromVault) {
            page.chapterMode = !page.fromVaultVolumes
            return
        }
        if (!page.seriesId.length || !page.progressRef || typeof page.progressRef.get !== "function") return
        var chapter = page.progressRef.get("manga", page.seriesId) || ({})
        var volume = page.progressRef.get("tankoban", page.seriesId) || ({})
        var chapterTime = Number(chapter.updatedAt || 0)
        var volumeTime = Number(volume.updatedAt || 0)
        if (chapterTime > 0 && chapterTime >= volumeTime) {
            if (!page.chapterMode) page._enterChapterMode()
        } else if (volumeTime > 0 && !page.isManhwa && page.chapterMode) {
            page._enterTankobanMode()
        }
    }

    function _invalidateChapterRequest() {
        page._chapterRequestGeneration += 1
        page._chapterRequestId = ""
        page.chaptersLoading = false
    }

    function _clearPendingChapterRead() {
        if (page._usingLiveReader) {
            readerLayer.recordProgress()
            if (livePageStoreLoader.item) livePageStoreLoader.item.stop()
            page._usingLiveReader = false
            page.openChapterId = ""
        }
        page.pendingReadChapterId = ""
        page.pendingReadChapterLabel = ""
        page.pendingReadChapterError = ""
    }

    function _chapterLabelById(chapterId) {
        var id = String(chapterId || "")
        for (var i = 0; i < page.chapterRows.length; ++i) {
            var row = page.chapterRows[i] || ({})
            if (String(row.id || "") !== id) continue
            return String(row.name || row.label || ("Chapter " + (row.number || "")))
        }
        // The online list may not be here yet; a download knows its own name.
        const downloads = page.downloadsRef
        const kept = downloads && typeof downloads.downloadedChapters === "function"
            ? (downloads.downloadedChapters() || []).find(row => String(row.id) === id) : null
        return String((kept || ({})).label || "Chapter")
    }

    function _chapterLanguageAvailable(code) {
        var wanted = String(code || "").trim().toLowerCase()
        if (!wanted.length) return false
        for (var i = 0; i < page.chapterLanguages.length; ++i) {
            if (String(page.chapterLanguages[i].code || "").trim().toLowerCase() === wanted)
                return true
        }
        return false
    }

    function _configuredChapterLanguage() {
        var bridge = page.mangaEngineRef
        if (!bridge) return ""
        var member = bridge.chapterDefaultLanguage
        if (typeof member === "function") member = member()
        return String(member || "").trim().toLowerCase()
    }

    function _seriesPreferredChapterLanguage() {
        var prefs = page.preferencesRef
        if (!prefs || !page.seriesId.length || typeof prefs.mangaLanguageForSeries !== "function")
            return ""
        return String(prefs.mangaLanguageForSeries(page.seriesId) || "").trim().toLowerCase()
    }

    function _refreshChapterLanguages() {
        var rows = (page.mangaEngineRef && page.mangaEngineRef.chapterLanguages)
            ? (page.mangaEngineRef.chapterLanguages() || []) : []
        page.chapterLanguages = rows.some(row => row.code === "en") ? rows
            : [{ "code": "en", "label": "English", "providerCount": 0 }].concat(rows)
        if (page._chapterLanguageExplicit && page._chapterLanguageAvailable(page.selectedChapterLanguage))
            return
        page._chapterLanguageExplicit = false

        // Never silently replace an unavailable saved language with English.
        // The catalogue view will display its existing unavailable-language state.
        var perSeries = page._seriesPreferredChapterLanguage()
        if (perSeries.length) {
            page.selectedChapterLanguage = perSeries
            return
        }
        var defaultMember = page.mangaEngineRef
            ? page.mangaEngineRef.chapterDefaultLanguage : undefined
        if (defaultMember !== undefined && defaultMember !== null) {
            var configured = page._configuredChapterLanguage()
            page.selectedChapterLanguage = page._chapterLanguageAvailable(configured)
                ? configured : (!configured.length ? "en" : "")
            return
        }
        // Bare QML harnesses without a Manga bridge retain their English default.
        if (!page._chapterLanguageAvailable(page.selectedChapterLanguage))
            page.selectedChapterLanguage = page._chapterLanguageAvailable("en") ? "en" : ""
    }

    function _selectChapterLanguage(code) {
        var next = String(code || "").trim().toLowerCase()
        if (!page._chapterLanguageAvailable(next)) return
        var prefs = page.preferencesRef
        if (prefs && typeof prefs.setMangaLanguageForSeries === "function") {
            if (!page.seriesId.length) {
                page.chaptersError = "Manga identity unavailable. Language was not saved."
                return
            }
            page._writingLanguagePreference = true
            var saved = false
            try { saved = prefs.setMangaLanguageForSeries(page.seriesId, next) }
            finally { page._writingLanguagePreference = false }
            if (!saved) {
                page.chaptersError = "Unable to save manga language. Try again."
                return
            }
        }
        page._chapterLanguageExplicit = true
        if (next === page.selectedChapterLanguage) return
        page.selectedChapterLanguage = next
        page._clearPendingChapterRead()
        if (page.chapterMode) page._loadChapterCatalogue(true)
    }

    function _useDefaultChapterLanguage() {
        var prefs = page.preferencesRef
        if (prefs && page.seriesId.length && typeof prefs.clearMangaLanguageForSeries === "function") {
            page._writingLanguagePreference = true
            var cleared = false
            try { cleared = prefs.clearMangaLanguageForSeries(page.seriesId) }
            finally { page._writingLanguagePreference = false }
            if (!cleared) {
                page.chaptersError = "Unable to reset manga language. Try again."
                return
            }
        }
        page._chapterLanguageExplicit = false
        page._refreshChapterLanguages()
        page._clearPendingChapterRead()
        if (page.chapterMode) page._loadChapterCatalogue(true)
    }

    function _loadChapterCatalogue(force) {
        if (!page.chapterMode || page.fromVault) return
        const bridge = page.mangaEngineRef
        const providers = bridge && typeof bridge.chapterProviders === "function"
            ? (bridge.chapterProviders(page.selectedChapterLanguage) || []) : null
        const metadataOnly = page.selectedChapterLanguage === "en"
            && (!page.tankoyomiEnabled || (providers && !providers.some(row => row.enabled === true)))
        page.chapterCatalogueOnly = metadataOnly
        if (!metadataOnly && !page.tankoyomiEnabled) {
            page._invalidateChapterRequest()
            page.chapterSourceSeriesId = ""
            page.chaptersModel = []
            page.chaptersLoading = false
            page.chaptersError = qsTr("Set up Tankoyomi for chapters in this language.")
            return
        }
        if (!page._chapterLanguageAvailable(page.selectedChapterLanguage)) {
            page._chapterRequestGeneration += 1
            page._chapterRequestId = ""
            page.chapterSourceSeriesId = ""
            page.chaptersModel = []
            page.chaptersLoading = false
            page.chaptersError = "Chapter language unavailable."
            return
        }
        if (!force && page.chaptersModel.length && page.chapterSourceSeriesId.length) return
        if (!bridge || (metadataOnly ? !bridge.weebChapterCatalogue : !bridge.chapterCatalogueForProfile)) {
            page.chaptersError = "Chapter source is unavailable."
            page.chaptersLoading = false
            return
        }
        page._chapterRequestGeneration += 1
        page._chapterRequestId = page.seriesId + "|" + page._chapterRequestGeneration
        page.chaptersModel = []
        page.chapterSourceSeriesId = ""
        page.chaptersError = ""
        page.chaptersLoading = true
        var profile = {
            title: page.seriesTitle,
            discoveryTitle: page.sourceSearchTitle,
            aliases: page.sourceSearchAliases,
            requiredTitleMarkers: page.sourceRequiredMarkers
        }
        if (metadataOnly)
            bridge.weebChapterCatalogue(page._chapterRequestId, profile)
        else
            bridge.chapterCatalogueForProfile(page._chapterRequestId, profile, page.selectedChapterLanguage)
    }

    function _handleTankoyomiEnabledChanged() {
        var enabled = page.tankoyomiEnabled
        if (enabled === page._lastTankoyomiEnabled) return
        page._lastTankoyomiEnabled = enabled
        if (!page.chapterMode) return

        page._invalidateChapterRequest()
        page._clearPendingChapterRead()
        page.chapterSourceSeriesId = ""
        page.chaptersModel = []
        page.chaptersError = ""
        page._loadChapterCatalogue(true)
    }

    function _enterChapterMode() {
        page._invalidateReadIntent()
        page.openChapterId = ""
        page.openChapterLabel = ""
        page.openEntryKind = "manga"
        page._refreshChapterLanguages()
        page.chapterMode = true
        page._loadChapterCatalogue(false)
    }

    function requestChapterMode() {
        page._enterChapterMode()
    }

    function _enterTankobanMode() {
        if (page.isManhwa) return
        page._clearPendingChapterRead()
        page._invalidateChapterRequest()
        page.openChapterId = ""
        page.openChapterLabel = ""
        page.openEntryKind = "manga"
        page.chapterMode = false
    }

    function _openChapter(chapterId, label, atLast) {
        var id = String(chapterId || "")
        if (!id.length) return
        page.chapterMode = true
        page.openChapterId = ""
        page.openChapterLabel = ""
        page.openEntryKind = "manga"
        page._chooseReader(id)
        // Older Continue entries may have been saved as a bare "Chapter".
        page.openChapterLabel = label && label !== "Chapter" ? String(label) : page._chapterLabelById(id)
        page._readerAtLast = atLast === true
        page.openChapterId = id
    }

    function openSavedChapter(chapterId) {
        var id = String(chapterId || "")
        page._claimCinematic(id)
        page._clearPendingChapterRead()
        const state = id.length && page.downloadsRef
            ? String((page.downloadsRef.statusOf(id) || ({})).state || "none") : "none"
        if (state === "done") {
            page._openChapter(id, page._chapterLabelById(id), false)
        } else if (id.length && (page.liveReadingEnabled || page._cinematicTarget === id) && page.tankoyomiEnabled) {
            page.cinematicNext = page._cinematicTarget === id   // asked for once more in there
            page._readChapter(id, page._chapterLabelById(id), false, true)
        } else if (id.length) {
            page._enterChapterMode()
        } else {
            page.openChapterId = ""
        }
    }

    // ---- Cinematic Reading: the same chapters and volumes in a player of their own ----
    // openChapterId names what is open either way, so Back, Escape, minimize and close work as they
    // do for the manga reader; `cinematic` says which of the two is showing it.
    property bool cinematic: false
    onCinematicChanged: if (!cinematic) _cinematicFrom = null
    property var _cinematicFrom: null           // the reader's place, when it handed the chapter over
    property bool cinematicNext: false          // the next read asked for belongs to the player
    property string _cinematicTarget: ""        // held while that read downloads
    readonly property bool cinematicAvailable: typeof CinematicReader !== "undefined" && CinematicReader.available
        && !page.isManhwa && !page.fromVault && page.malMatches.length < 2
        && (page.chapterMode ? page.selectedChapterLanguage === "en" : page.primaryAction !== "search")
    function _claimCinematic(id) {
        page._cinematicTarget = page.cinematicNext ? id : ""
        page.cinematicNext = false
    }
    function _chooseReader(id) {
        page.cinematic = page._cinematicTarget === id
        page._cinematicTarget = ""
        // The hidden reader may still hold an older chapter; it must not save over this one.
        if (page.cinematic) readerLayer._suspendRecord = true
    }
    function readCinematic(chapterId, label) {
        page.cinematicNext = true
        if (page.chapterMode) page._readFromList(chapterId, label || String(page.savedChapterEntry.sub || ""))
        else if (chapterId) page._readVolume(chapterId)
        else page.readPrimary()
        page.cinematicNext = false
    }
    // A volume that is not on this device plays out of its torrent, its pages arriving behind the player.
    // One that cannot be read that way is downloaded whole, as before.
    property var volumeStreamRef: (typeof VolumeStream !== "undefined") ? VolumeStream : null
    property string streamedVolumeId: ""
    property string _streamHash: ""
    property string _streamRefused: ""          // the volume that has to be downloaded
    function _volumeNumber(id) {
        const row = page._volumeRow(id)
        return row ? String(row.number) : (/:volume:([^:]+)$/.exec(id) || ["", ""])[1]
    }
    // Smart Pick's releases still to try, the one playing first. A release has this long to show a page.
    property var _tries: []
    property var _sinceColour: null                 // releases opened since colour was switched on or off
    property alias smartPatience: tryTimer.interval
    Timer {
        id: tryTimer
        interval: 20000
        onTriggered: page._tryNext(qsTr("No source answered. Choose one."))
    }
    function _tryNext(whyNot) {
        const id = page.streamedVolumeId, left = page._tries.slice(1)
        if (!id.length || page.openChapterId !== id || !page._tries.length) return
        page.openChapterId = ""
        if (left.length) {
            page._streamVolume(id, String(left[0].row.infoHash), String(left[0].row.releaseTitle || ""), left)
            return
        }
        page._streamRefused = id
        page._askSource = whyNot.length > 0         // nothing said: download the best one instead
        page.cinematicNext = true
        page._readVolume(id)
        page.cinematicNext = false
        page._askSource = false
        if (whyNot.length) sourcesPage.toast(whyNot, true)
    }
    property bool _askSource: false
    function _streamVolume(id, hash, release, tries) {
        page._invalidateReadIntent()
        page._tries = tries || []
        if (page._tries.length) tryTimer.restart(); else tryTimer.stop()
        if (page._sinceColour) page._sinceColour[hash] = true
        page._streamRefused = ""
        page.streamedVolumeId = id
        page._streamHash = hash
        page._cinematicTarget = id
        page.volumeStreamRef.open(id, page._volumeNumber(id), hash, release || "")
        page._openVolume(id)
        if (typeof Collection !== "undefined") Collection.add("tankoban", page.collectionEntry())
    }
    // Where this volume can be streamed from without asking: the torrent it was last read from, or the
    // pack being read now.
    function _knownStream(id) {
        if (!page.volumeStreamRef || page._streamRefused === id || page._inFlightVolumeState(page._volumeState(id))) return ""
        const hash = page.volumeStreamRef.source(id)
            || (page._streamHash.length && page.volumeStreamRef.holds(page._volumeNumber(id)) ? page._streamHash : "")
        if (sourcesPage.misnumbered.indexOf(hash.toLowerCase()) >= 0) return ""
        return page._sinceColour && !page._sinceColour[hash] ? "" : hash
    }
    Connections {
        target: page.volumeStreamRef
        ignoreUnknownSignals: true
        function onArrived(volumeId) { if (String(volumeId) === page.streamedVolumeId) tryTimer.stop() }
        function onListed(volumeId) {
            // Twice the pages of a normal volume: an omnibus that did not say so, numbered its own way.
            if (String(volumeId) === page.streamedVolumeId && page._tries.length && page._tries[0].thick
                    && page.volumeStreamRef.localPages(String(volumeId)).length >= 330) {
                sourcesPage.setMisnumbered(page._streamHash.toLowerCase(), true)
                Qt.callLater(page._tryNext, qsTr("Only omnibus editions found. Their volume numbers differ."))
            }
        }
        function onFailed(volumeId, reason) {
            const id = String(volumeId)
            if (id !== page.streamedVolumeId || page.openChapterId !== id) return
            if (page._tries.length) { page._tryNext(""); return }
            const hash = page._streamHash
            page.openChapterId = ""
            page._streamRefused = id
            page._cinematicTarget = id
            page._beginReadIntent(id, false)
            page.tankobanVolumesRef.downloadNyaa(id, hash)
            if (page._inFlightVolumeState(page._volumeState(id))) return
            page.cinematicNext = true           // a source remembered from another day: pick one again
            page._readVolume(id)
            page.cinematicNext = false
        }
    }
    Component.onDestruction: if (page.volumeStreamRef && page.streamedVolumeId.length) page.volumeStreamRef.close(page.streamedVolumeId)

    function _cinematicCross(id) {
        const here = page.openEntryKind === "tankoban" ? page._volumeState(id) === "ready" || !!page._knownStream(id)
            : String((page.downloadsRef.statusOf(id) || ({})).state || "") === "done"
        if (!here) page.openChapterId = ""      // back to the list while it downloads
        page.cinematicNext = true
        if (page.openEntryKind === "tankoban") page._readVolume(id)
        else page._readFromList(id, page._chapterLabelById(id))
        page.cinematicNext = false
    }

    // Read plays a downloaded chapter from this device and streams any other; Download has its own
    // button. Without a live source, Read falls back to downloading first.
    function _readFromList(chapterId, label) {
        const here = String((page.downloadsRef?.statusOf(String(chapterId)) || ({})).state || "") === "done"
        page._selectChapterReadMode(!here && page.chapterCanReadLive)
        page._readChapter(chapterId, label)
    }

    function _selectChapterReadMode(live) {
        if (live && !page.chapterCanReadLive) return
        page.chapterReadLive = live
        // Remember a deliberate opt-in for Continue. The list itself starts
        // without one when entering Chapter Mode or a new title.
        if (live && page.mangaEngineRef && typeof page.mangaEngineRef.setLiveReadingEnabled === "function")
            page.mangaEngineRef.setLiveReadingEnabled(true)
    }

    function _readChapter(chapterId, label, atLast, readLive) {
        var id = String(chapterId || "")
        if (!id.length || !page.downloadsRef) return
        page._claimCinematic(id)
        var st = page.downloadsRef.statusOf(id) || ({})
        page._clearPendingChapterRead()
        if (String(st.state || "none") === "done") {
            page._openChapter(id, label, atLast)
            return
        }
        if (!page.fromVault && (!page.tankoyomiEnabled || page.chapterCatalogueOnly)) {
            chapterSeriesView.requestExtensions()
            return
        }
        page.pendingReadChapterId = id
        page.pendingReadChapterLabel = String(label || page._chapterLabelById(id))
        page._pendingReadAtLast = atLast === true
        if ((readLive === undefined ? page.chapterReadLive : readLive) && page.chapterCanReadLive) {
            if (!page.chapterMode) page._enterChapterMode()
            page._usingLiveReader = true
            if (!livePageStoreLoader.item || !livePageStoreLoader.item.open(id, page.seriesId))
                page.pendingReadChapterError = "Live reading is unavailable. Try Download instead."
            else if (page._cinematicTarget === id) {            // its loading screen does the waiting
                const name = page.pendingReadChapterLabel
                page.pendingReadChapterId = ""
                page.pendingReadChapterLabel = ""
                page._openChapter(id, name, false)
            }
        } else {
            page.downloadsRef.downloadChapter(id, page.seriesId, page.seriesTitle, page.pendingReadChapterLabel)
        }
        if (typeof Collection !== "undefined") Collection.add("tankoban", page.collectionEntry())
    }

    Loader {
        id: livePageStoreLoader
        active: page._usingLiveReader
        asynchronous: false
        sourceComponent: MangaLivePageStore {
            downloader: page.downloadsRef
            onReadyToRead: (chapterId) => {
                if (!page.chapterMode || !page._usingLiveReader
                        || String(chapterId) !== page.pendingReadChapterId) return
                var label = page.pendingReadChapterLabel
                var atLast = page._pendingReadAtLast
                page.pendingReadChapterId = ""
                page.pendingReadChapterLabel = ""
                page.pendingReadChapterError = ""
                page._openChapter(String(chapterId), label, atLast)
            }
            onPageUnavailable: (chapterId, index, reason) => {
                if (String(chapterId) === page.pendingReadChapterId)
                    page.pendingReadChapterError = reason
            }
        }
    }

    // TB-002 legacy re-file guard. A page instance attempts the re-file for a given
    // seriesId at most once; a fresh page open re-checks and self-heals. Instance-local
    // is correct — Collection state can change between page opens, so a stale "already
    // done" across opens would miss a save that landed in between.
    property string _refiledFor: ""
    function _refileLegacyCollectionEntryIfNeeded() {
        var sid = page.seriesId
        if (!sid || !sid.length) return
        if (page._refiledFor === sid) return        // one-shot per seriesId on this page
        page._refiledFor = sid

        if (typeof Collection === "undefined") return
        var items = Collection.items("tankoban")
        var legacy = null
        for (var i = 0; i < items.length; i++) {
            var e = items[i]
            if (!e) continue
            if (e.type !== "manga") continue
            // A legacy entry for THIS series: its id is the title AND the title matches,
            // AND it is NOT already the canonical id (id !== seriesId).
            if (String(e.id) === page.seriesTitle && String(e.id) !== sid) { legacy = e; break }
        }
        if (!legacy) return

        // Re-file in add-verify-remove order. An interruption must NEVER leave the user's
        // save deleted: the canonical entry lands and is confirmed before the legacy one
        // is touched.
        var canonicalAddedAt = Number(legacy.addedAt) || 0
        // If a canonical entry already coexists (both present during the re-file window),
        // keep the OLDER valid addedAt on it so the save's "date added" position is kept.
        for (var j = 0; j < items.length; j++) {
            var ce = items[j]
            if (!ce) continue
            if (ce.type === "manga" && String(ce.id) === sid) {
                var existingAt = Number(ce.addedAt) || 0
                if (!canonicalAddedAt || (existingAt && existingAt < canonicalAddedAt))
                    canonicalAddedAt = existingAt
            }
        }
        var canonical = { "id": sid, "type": "manga",
                          "title": page.seriesTitle, "cover": page.cover,
                          "payload": ({}), "addedAt": canonicalAddedAt }
        Collection.add("tankoban", canonical)        // upsert; preserves our non-zero addedAt
        // Verify the canonical entry landed before removing the legacy one.
        if (Collection.has("tankoban", sid))
            Collection.remove("tankoban", String(legacy.id))
    }

    // Hand the catalogue's baked volume list to the native volume service (catalogue-
    // independence Slice 3, 2026-08-20). The Comick/WeebCentral volume-db ladder no
    // longer feeds the shelf (purity law, spec §2.1) — this is the SOLE seed path now.
    // TankobanCatalog.volumes(malId) already returns numeric-ordered rows with STRING
    // numbers ("1".."N", synthesized from the baked count, baked cover/name overlaid
    // where the harvest has landed) — exactly the VolumeRecord shape prepareSeries
    // wants, modulo the name->title rename. Chapter rows are always [] on this path:
    // MangaTankobanLogic already assembles a chapterless VolumeRecord per row (proven
    // by the "WHOLE SHELF with no chapters" case in manga_tankoban_logic_harness.cpp);
    // no C++ change was needed for this slice. One-shot per seriesId — onSeriesIdChanged
    // resets the latch for a reused page instance.
    function _prepareTankoban() {
        if (page.isManhwa) return
        if (!page.hasShelf) return                 // no known catalogue count: never seed
        if (!page.tankobanVolumesRef || !page.seriesId.length) return
        if (page._tankobanPrepared) return
        page._tankobanPrepared = true
        var tc = page.tankobanCatalogRef
        var rows = tc ? (tc.volumes(page.resolvedMalId) || []) : []
        var vols = []
        for (var i = 0; i < rows.length; i++)
            vols.push({ number: rows[i].number, cover: rows[i].cover || "",
                        title: rows[i].name || "" })
        page.tankobanVolumesRef.prepareSeries({
            seriesId: page.seriesId, title: page.seriesTitle,
            author: page.author, aliases: page.nyaaCatalogueAliases,
            discoveryTitle: page.sourceSearchTitle,
            discoveryAliases: page.sourceSearchAliases,
            requiredTitleMarkers: page.sourceRequiredMarkers
        }, vols, [])
        page._rebuildTankobanEntries()
        Qt.callLater(page.openRequestedVolume)
    }

    function openRequestedVolume() {
        var want = String(page.requestedVolumeNumber || "")
        var svc = page.tankobanVolumesRef
        if (!want.length || !svc || !page.seriesId.length) return
        var rows = svc.volumesForSeries(page.seriesId) || []
        for (var i = 0; i < rows.length; i++) {
            if (String(rows[i].number) === want) {
                page.requestedVolumeNumber = ""
                page._readVolume(String(rows[i].id))
                return
            }
        }
    }

    // --- reader entry kind: "manga" (chapters) or "tankoban" (volumes). The one
    //     MangaReader below reads BOTH; this picks its store + model per open. ---
    property string openEntryKind: "manga"
    // The reader's DESCENDING volume model (highest volume first). The library shelf
    // stays ascending; this separate copy preserves MangaReader's newest-first
    // crossing law so curIndex-1 is the next HIGHER volume. Rebuilt whenever the
    // service's canonical volumes change (covers/synopsis/ready-state lands).
    property var tankobanReaderEntries: []
    function _rebuildTankobanEntries() {
        var s = (typeof TankobanVolumes !== "undefined") ? TankobanVolumes : null
        if (!s || !page.seriesId.length) { page.tankobanReaderEntries = []; return }
        var vols = s.volumesForSeries(page.seriesId) || []
        var out = []
        for (var i = 0; i < vols.length; i++)
            out.push({ id: String(vols[i].id),
                       number: vols[i].number,
                       name: (vols[i].title && String(vols[i].title).length) ? String(vols[i].title) : "" })
        out.sort(function (a, b) {
            var an = Number(a.number), bn = Number(b.number)
            if (!isNaN(an) && !isNaN(bn)) return bn - an     // DESCENDING by volume number
            return String(b.number) < String(a.number) ? -1 : (String(b.number) > String(a.number) ? 1 : 0)
        })
        page.tankobanReaderEntries = out
    }
    // Shelf-less series' "Search nyaa" primary action (catalogue-independence
    // Slice 4, 2026-08-20): the SAME picker chrome as _openSources() below, but
    // in series mode — a volume-agnostic query from the series title, since a
    // shelf-less series has no volume 1 to target. One acquisition path only.
    readonly property var nyaaCatalogueAliases: [
        String(catalogRow.title || ""), String(catalogRow.title_english || "")
    ].filter(function(name) { return name.length && name !== page.seriesTitle })
    function _openSeriesSearch() {
        sourcesPage.show({
            seriesMode: true,
            seriesId: page.seriesId,
            seriesTitle: page.seriesTitle,
            seriesAliases: page.nyaaCatalogueAliases,
            volumeId: "series:" + (page.seriesId.length ? page.seriesId : page.seriesTitle),
            volumeNumber: "", volumeTitle: "", cover: page.cover, synopsis: page.synopsis
        })
    }

    // The ONE path that raises the source picker — a single tile and a batch both
    // come through here, so the series identity is merged in exactly one place.
    function _openSources(ctx) {
        ctx.intent = String(ctx.intent || "acquire")
        if (ctx.intent !== "consume" && page.pendingReadActive
                && String(ctx.volumeId || "") !== page.pendingReadVolumeId)
            page._invalidateReadIntent()
        ctx.seriesId = page.seriesId
        ctx.seriesTitle = page.seriesTitle
        ctx.volumeNumber = ctx.number
        ctx.volumeTitle = ctx.title
        // Slice D: the sheet hero shows THIS volume's own synopsis when the enricher has
        // accepted one (see MangaTankobanService::volumeMap — mostly absent, so the mock's
        // italic empty state is the common case), else falls back to the series synopsis
        // so the hero is never blank when the series itself has one.
        ctx.synopsis = page._volumeSynopsis(ctx.volumeId) || page.synopsis
        sourcesPage.show(ctx)
    }

    function _volumeRow(volumeId) {
        var rows = readingRoom.library.volumeRows || []
        var id = String(volumeId)
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].id) === id) return rows[i]
        return null
    }

    function _volumeState(volumeId) {
        var id = String(volumeId)
        var service = page.tankobanVolumesRef
        if (service && service.statusOf) {
            var status = service.statusOf(id) || ({})
            var state = String(status.state || "none")
            if (state !== "none") return state
        }
        var row = page._volumeRow(id)
        return row ? readingRoom.library.effectiveState(row) : "none"
    }

    function _inFlightVolumeState(state) {
        return state === "resolving" || state === "downloading"
            || state === "choosing" || state === "ingesting" || state === "packing"
    }

    function _clearReadIntent() {
        page.pendingReadVolumeId = ""
        page.pendingReadSeriesId = ""
        page._pendingReadViaSources = false
    }

    function _invalidateReadIntent() {
        page._readIntentGeneration += 1
        page._clearReadIntent()
    }

    function _beginReadIntent(volumeId, viaSources) {
        page._readIntentGeneration += 1
        page.pendingReadVolumeId = String(volumeId)
        page.pendingReadSeriesId = page.seriesId
        page._pendingReadViaSources = viaSources === true
        return page._readIntentGeneration
    }

    function _readIntentMatches(volumeId, generation) {
        return page.pendingReadActive
            && String(volumeId) === page.pendingReadVolumeId
            && Number(generation) === page._readIntentGeneration
            && page.pendingReadSeriesId === page.seriesId
    }

    function _completePendingRead(volumeId, generation) {
        var id = String(volumeId)
        if (!page._readIntentMatches(id, generation)) return false
        if (page._volumeState(id) !== "ready") return false
        var service = page.tankobanVolumesRef
        var pages = service && service.localPages ? (service.localPages(id) || []) : []
        if (!pages.length) return false
        page._clearReadIntent()
        page._openVolume(id)
        return true
    }

    function _readVolume(volumeId) {
        var id = String(volumeId || "")
        if (!id.length) return
        page._claimCinematic(id)
        const local = readingRoom.library.localSourceFor(page._volumeRow(id))
        if (local) {
            page._invalidateReadIntent()
            page.vaultChapterRequested(local)
            return
        }
        var state = page._volumeState(id)
        if (state === "ready") {
            page._invalidateReadIntent()
            page._openVolume(id)
            return
        }

        const stream = page._cinematicTarget === id ? page._knownStream(id) : ""
        if (stream) { page._streamVolume(id, stream, ""); return }

        var generation = page._beginReadIntent(id, false)
        // A volume waiting for its file to be picked opens its sources to ask.
        if (state !== "choosing" && page._inFlightVolumeState(state)) return

        var row = page._volumeRow(id)
        if (!row) { page._invalidateReadIntent(); return }
        page._pendingReadViaSources = true
        var ctx = readingRoom.library.sourceContext(id, "consume")
        ctx.intentGeneration = generation
        ctx.smart = !page._askSource
        page._openSources(ctx)
    }

    // Looks up a volume's accepted per-volume synopsis off the live canonical model
    // (the same rows the shelf renders from) — chooseSource()/_requestBatch() build ctx
    // from a lighter row projection that does not carry synopsis, so this reads the
    // library's own volumeRows directly rather than widening that shape.
    function _volumeSynopsis(volumeId) {
        var rows = readingRoom.library.volumeRows || []
        var id = String(volumeId)
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].id) === id && rows[i].synopsis && String(rows[i].synopsis).length)
                return String(rows[i].synopsis)
        return ""
    }

    // A batch button was pressed: turn volume NUMBERS into volume ids and raise the
    // picker over all of them. Ownership is re-checked HERE, at the moment of the
    // press — the shelf may have finished a volume since the button was drawn, and
    // an owned volume must never be re-downloaded (design 2026-07-30, constraint 2).
    // The picker searches ids[0]: the engine has no range search.
    function _requestBatch(numbers, label) {
        var want = {}
        for (var i = 0; i < numbers.length; i++) want[String(numbers[i])] = true
        var ids = [], nums = [], rows = readingRoom.library.catalogueRows || []
        for (var r = 0; r < rows.length; r++)
            if (want[String(rows[r].number)] && String(rows[r].state) !== "ready") {
                ids.push(String(rows[r].id))
                nums.push(String(rows[r].number))
            }
        if (!ids.length) return
        // volumeNumbers rides along so the picker can offer only the releases that
        // actually contain every volume asked for, without parsing volume ids.
        page._openSources({ "volumeId": ids[0], "volumeIds": ids, "volumeNumbers": nums,
                            "number": "", "title": String(label), "cover": "" })
    }

    // Open a downloaded volume in the reader (the library's Downloaded->Open action).
    function _openVolume(volumeId) {
        var id = String(volumeId)
        if (!id.length) return
        page._rebuildTankobanEntries()
        var lbl = ""
        var ents = page.tankobanReaderEntries
        for (var i = 0; i < ents.length; i++)
            if (String(ents[i].id) === id) { lbl = ents[i].name; break }
        page.openEntryKind = "tankoban"                       // set BEFORE the id (store/model bind on it)
        page.openChapterLabel = lbl.length ? lbl : ("Vol. " + (page._volumeNumber(id) || id))
        page._chooseReader(id)
        page.openChapterId = id
    }
    // The reader hit a NOT-ready volume (crossed off the end, or the download button):
    // leave the reader and open THAT volume's full-screen source picker via the library
    // (chooseSource emits sourcesRequested, which opens MangaTankobanSourcesPage).
    function _handleVolumeSource(entryId) {
        page.openChapterId = ""
        page.openChapterLabel = ""
        page.openEntryKind = "manga"
        page._readVolume(String(entryId))
    }
    // Continue/session resume of a saved tankoban record: open the saved volume through
    // the shared reader. Mode is DERIVED now — a resumable tankoban record implies a
    // qualified series, and if the series ever loses qualification the reader still
    // opens the downloaded volume by id.
    function resumeTankobanVolume(volumeId) {
        const id = String(volumeId || "")
        if (!id.length) return
        page._enterTankobanMode()
        page._claimCinematic(id)
        const state = page._volumeState(id)
        if (state === "ready") {
            page._invalidateReadIntent()
            page._openVolume(id)
        } else if (page._volumeRow(id) || page._inFlightVolumeState(state)) {
            page.cinematicNext = page._cinematicTarget === id   // asked for once more in there
            page._readVolume(id)
        } else {
            const match = /^tankoban:.+:volume:([^:]+)$/.exec(id)
            if (!match) return
            const stream = page._cinematicTarget === id ? page._knownStream(id) : ""
            if (stream) { page._streamVolume(id, stream, ""); return }
            page._invalidateReadIntent()
            page._openSources({ volumeId: id, number: match[1], title: "", cover: page.cover })
        }
    }

    // Keep the reader's descending volume model current as the service learns more.
    Connections {
        target: page.tankobanVolumesRef
        ignoreUnknownSignals: true
        function onVolumesChanged(sid) {
            if (sid !== page.seriesId) return
            page._rebuildTankobanEntries()
            Qt.callLater(page.openRequestedVolume)
        }
        function onFinished(volumeId) {
            if (!page.pendingReadActive || page._pendingReadViaSources) return
            if (String(volumeId) !== page.pendingReadVolumeId) return
            page._completePendingRead(String(volumeId), page._readIntentGeneration)
        }
        function onFailed(volumeId, reason) {
            if (!page.pendingReadActive || page._pendingReadViaSources) return
            if (String(volumeId) === page.pendingReadVolumeId) page._invalidateReadIntent()
        }
        function onRemoved(volumeId) {
            if (page.pendingReadActive && String(volumeId) === page.pendingReadVolumeId)
                page._invalidateReadIntent()
        }
    }

    // --- volumes (Comick volume DB via MangaVolumes.js; complete ranges or none — gated) ---
    Connections {
        target: page.mangaEngineRef
        ignoreUnknownSignals: true
        function onChapterConfigurationChanged() {
            // Also sent when the source list is merely refreshed: a chapter already open stays open.
            if (!page.openChapterId.length) page._clearPendingChapterRead()
            page._refreshChapterLanguages()
            if (page.chapterMode) page._loadChapterCatalogue(true)
        }
        function onChapterCatalogueResults(requestId, sourceSeriesId, rows) {
            if (String(requestId) !== page._chapterRequestId || !page.chapterMode) return
            page.chapterSourceSeriesId = String(sourceSeriesId || "")
            page.chaptersModel = rows || []
            page.chaptersLoading = false
            page.chaptersError = ""
            // Continue can open a chapter before the list that names it is here.
            if (page.openChapterLabel === "Chapter") page.openChapterLabel = page._chapterLabelById(page.openChapterId)
        }
        function onWeebChapterCatalogueResults(requestId, sourceSeriesId, rows) {
            if (!page.chapterCatalogueOnly) return
            onChapterCatalogueResults(requestId, sourceSeriesId, rows)
        }
        function onWeebChapterCatalogueFailed(requestId, message) {
            if (!page.chapterCatalogueOnly) return
            onChapterCatalogueFailed(requestId, message)
        }
        function onChapterCatalogueFailed(requestId, message) {
            if (String(requestId) !== page._chapterRequestId || !page.chapterMode) return
            page.chapterSourceSeriesId = ""
            page.chaptersModel = []
            page.chaptersLoading = false
            page.chaptersError = String(message || "Unable to load chapters from Tankoyomi.")
        }
    }

    Connections {
        target: page.preferencesRef
        ignoreUnknownSignals: true
        function onMangaLanguagesChanged() {
            if (page._writingLanguagePreference) return
            var before = page.selectedChapterLanguage
            page._chapterLanguageExplicit = false
            page._refreshChapterLanguages()
            if (page.chapterMode && before !== page.selectedChapterLanguage)
                page._loadChapterCatalogue(true)
        }
    }

    Connections {
        target: page.extensionsRef
        ignoreUnknownSignals: true
        function onChanged() { page._handleTankoyomiEnabledChanged() }
    }

    Connections {
        target: page.downloadsRef
        ignoreUnknownSignals: true
        function onFinished(chapterId) {
            page._downloadAvailabilityRevision++
            if (page._usingLiveReader || !page.chapterMode || String(chapterId) !== page.pendingReadChapterId) return
            var id = page.pendingReadChapterId
            var label = page.pendingReadChapterLabel
            var atLast = page._pendingReadAtLast
            page._clearPendingChapterRead()
            page._openChapter(id, label, atLast)
        }
        function onFailed(chapterId, reason) {
            page._downloadAvailabilityRevision++
            if (!page._usingLiveReader && String(chapterId) === page.pendingReadChapterId)
                page.pendingReadChapterError = String(reason || qsTr("Download failed. Try again."))
        }
        function onRemoved(chapterId) {
            page._downloadAvailabilityRevision++
            if (!page._usingLiveReader && String(chapterId) === page.pendingReadChapterId)
                page._clearPendingChapterRead()
        }
    }

    property var volumes: []                                  // [{number,cover,startNum,endNum,chapterStart,chapterEnd}]

    // ── the facts column beside the synopsis (Theatre's key/value stack) ─────
    // Only facts we actually hold. Nothing is padded to fill the column: a row
    // that has no answer simply is not there.
    readonly property var factRows: {
        var out = []
        if (page.author.length) out.push({ "k": "Author", "v": page.author })
        if (page.status.length) out.push({ "k": "Status", "v": page.status })
        if (page.tankobanMode && readingRoom.library.catalogueRows.length) {
            var rows = readingRoom.library.catalogueRows, owned = readingRoom.library.ownedCount
            out.push({ "k": "Volumes", "v": String(rows.length) })
            out.push({ "k": "On this device", "v": owned
                       ? (owned + (owned === 1 ? " volume" : " volumes")) : "None yet" })
        }
        return out
    }

    // ── the hero's Read promise ──────────────────────────────────────────────
    // Theatre's button names the episode it will play. Ours names the volume: the
    // one you were part-way through, else the first you own, else the first book.
    // Nothing here invents a target — if there is no volume at all the button
    // falls back to the chapter list, which is what an unqualified series shows.
    readonly property string readCtaLabel: {
        if (!readingRoom.library.continueVolumeId.length) return "Read"
        var rows = readingRoom.library.catalogueRows || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].id) === readingRoom.library.continueVolumeId)
                return "Continue Vol. " + rows[i].number
        return "Read"
    }
    function readPrimary() {
        if (page.malMatches.length > 1) return
        if (page.isManhwa) { page.requestChapterMode(); return }
        // resume beats everything — it is the only target the user already chose
        if (readingRoom.library.continueVolumeId.length) { page._readVolume(readingRoom.library.continueVolumeId); return }
        var rows = readingRoom.library.catalogueRows || []
        for (var i = 0; i < rows.length; i++)                    // first book on disk
            if (String(rows[i].state) === "ready") { page._readVolume(String(rows[i].id)); return }
        if (rows.length) { page._readVolume(String(rows[0].id)); return }
        // No known shelf at all (catalogue-independence Slice 4, 2026-08-20):
        // primaryAction === "search" — open the series-level nyaa picker. Chapters are
        // gone entirely (catalogue-independence Slice 5, 2026-08-20, purity law) so
        // there is no other fallback left — a shelf-less series always lands here.
        if (!page.hasShelf) { page._openSeriesSearch(); return }
    }

    function collectionEntry() {
        // Key by seriesId (TB-002), NOT seriesTitle. A saved manga's Collection id now
        // matches the id on its own Progress records, so the Library can tell it has been
        // read. seriesId is empty until the search resolves; LibraryButton already no-ops
        // on an empty entry.id, so that naturally gates saving until identity is ready.
        return { "id": page.seriesId, "type": "manga",
                 "title": page.seriesTitle, "cover": page.cover,
                 "payload": ({sourceSearchTitle:page.sourceSearchTitle, sourceSearchAliases:page.sourceSearchAliases,
                              sourceRequiredMarkers:page.sourceRequiredMarkers}) }
    }

    Theme { id: theme }

    onSeriesTitleChanged: resolve()
    onMangaEngineRefChanged: page._refreshChapterLanguages()
    onExtensionsRefChanged: page._lastTankoyomiEnabled = page.tankoyomiEnabled
    Component.onCompleted: {
        page._lastTankoyomiEnabled = page.tankoyomiEnabled   // else the first signal of any kind reads as a switch
        page._refreshChapterLanguages()
        if (seriesTitle.length) resolve()
    }

    // Data-vault Slice 3 (2026-08-22): wake-on-ready. A fresh install can open this page
    // before MalCatalog's download lands (id>0/title given but the db not open yet), leaving
    // the honest shelf-less page (resolvedMalId stays 0). The moment malCatalogRef flips
    // ready, re-run resolve() so the page catches up without the user backing out and
    // reopening it. Targets the REF (not the bare MalCatalog context property) so a harness
    // driving a fake catalog through malCatalogRef exercises the same path production does.
    // A remote ID can resolve before its MAL row exists. Retry that case too, so the
    // publication type can select the series surface; a complete row needs no retry.
    Connections {
        target: page.malCatalogRef
        function onReadyChanged() {
            if ((page.resolvedMalId === 0 || Object.keys(page.catalogRow).length === 0)
                    && page.seriesTitle.length) page.resolve()
        }
    }

    // Applies a mangaById()-shaped Jikan row to the masthead facts. The SOLE source of
    // masthead data now (Slice 2, amended) — both the malId-primary path and the
    // title-resolved-to-a-single-candidate path call this after finding the row, so the
    // masthead always renders the same catalogue shape regardless of how identity resolved.
    function _applyCatalogRow(row) {
        page.catalogRow = row
        var authors = row.authors || []
        page.author = authors.map(function(a) { return a.name }).join(", ")
        page.status = row.status || ""
        page.year = row.year || 0
        page.synopsis = row.synopsis || ""
        var genreList = row.genres || []
        page.genres = genreList.map(function(g) { return g.name })
        page.score = row.score || 0
        var poster = (row.images && row.images.jpg) ? (row.images.jpg.large_image_url || "") : ""
        page.cover = poster
        page.banner = page.mangaMetadata.banner || poster
    }

    // The catalogue-fed identity + masthead resolve (Slice 2, amended 2026-08-20). Fully
    // SYNCHRONOUS — MalCatalog's accessors are bound C++ calls, not network — so the page
    // never needs a reveal timer. No WeebCentral/Comick/AniList call remains on this path
    // (purity law, spec §2.1): the browse-path identity is malId-first (offline) or, when
    // opened by title only, a single exact-normalized matchByTitle() candidate. Ambiguous
    // or unmatched titles get the honest shelf-less page — never a guess.
    function resolve() {
        loading = true; errorMsg = ""
        // A saved series key anchors the local reader while catalogue facts resolve.
        seriesId = seriesIdOverride; resolvedMalId = 0; catalogRow = ({})
        banner = ""; cover = ""; author = ""; status = ""; year = 0
        synopsis = ""; genres = []; score = 0
        volumes = []
        _tankobanPrepared = false

        var mc = page.malCatalogRef
        var id = 0
        var candidates = []
        if (malId) {
            id = Number(malId) || 0
        } else if (seriesTitle.length && mc) {
            candidates = mc.matchByTitle(seriesTitle, 0, "manga") || []
            if (candidates.length === 1) id = Number(candidates[0].mal_id) || 0
        }
        page.malMatches = candidates.length > 1 ? candidates : []

        if (id > 0 && mc) {
            var row = mc.mangaById(id) || {}
            if (Object.keys(row).length > 0) {
                // A download record can hand over its own label as the series name.
                const name = String(row.title_english || row.title || "")
                if (name.length && /^(?:vol(?:ume)?|ch(?:apter)?)\.?\s*\d+(?:\.\d+)?$/i.test(seriesTitle)) {
                    seriesTitle = name      // resolves again, whole, under the real name
                    return
                }
                page.resolvedMalId = id
                page._applyCatalogRow(row)
                page.seriesId = page.seriesIdOverride.length ? page.seriesIdOverride : ("mal:" + id)
                // TB-002: silently re-file a legacy title-keyed Collection save under seriesId.
                page._refileLegacyCollectionEntryIfNeeded()
                // Catalogue-fed shelf seed (Slice 3) — the sole feed now (purity law).
                page._prepareTankoban()
            }
            else if (Number(page.malId) === id && Number.isInteger(id) && id > 0
                     && page.tankobanCatalogRef && page.tankobanCatalogRef.remoteEnabled === true) {
                // Only an explicitly supplied MAL ID may ask for volume facts without
                // a local MAL row. Title matching and all other namespaces stay unchanged.
                page.resolvedMalId = id
                page.seriesId = page.seriesIdOverride.length ? page.seriesIdOverride : ("mal:" + id)
                page._prepareTankoban()
            }
            // No row was found. The catalogue identity remains unresolved unless the
            // explicit MAL fallback above supplied it.
        }
        // Bridge automation surface (closing-sweep fix, 2026-08-21): displayTitle is
        // committed here, in resolve()'s own synchronous call, rather than left as a
        // live `displayTitle: page.seriesTitle` binding. seriesTitle changing is what
        // TRIGGERS resolve() via onSeriesTitleChanged in the first place, so that binding
        // shared the SAME seriesTitleChanged signal's slot queue as this handler — Qt
        // dispatches connected slots in connection order, and onSeriesTitleChanged
        // (declared earlier in this file, so connected first during construction) always
        // runs to completion before a sibling binding declared later gets its turn. Every
        // OTHER masthead scalar (resolvedMalId, hasShelf, primaryAction) is bound to a
        // page property that changes INSIDE this function, so each fires its own
        // dedicated notify chain synchronously nested right here — but displayTitle's old
        // binding only caught up once resolve() returned and the outer signal moved on to
        // its next slot. That left a real window, on the GUI thread, where `ready` had
        // already flipped true (loading's own dedicated notify, below) while
        // `displayTitle` still held the PREVIOUS series' title — the exact stale-read
        // race the closing sweep (2026-08-21) caught on 3 of 4 replays, specifically on a
        // late re-navigation once enough prior work was queued for an external poll to
        // land inside that window. Assigning it explicitly here folds it into the same
        // synchronous batch as everything else, so by the time `ready` flips true below,
        // every masthead scalar an external reader can observe is already final.
        tankobanSeriesMasthead.displayTitle = seriesTitle
        if (page.isManhwa) {
            // Select the series surface without closing an existing Library reader.
            page._refreshChapterLanguages()
            page.chapterMode = true
            page._loadChapterCatalogue(false)
        }
        page._restoreReadingMode()
        loading = false
    }

    function fmtDate(ms) {
        var n = Number(ms)
        if (!n || n <= 0) return ""
        return new Date(n).toLocaleDateString(Qt.locale(), Locale.ShortFormat)
    }

    // Bridge automation surface (world-namespaced per the naming law — never a bare shared
    // stem). Plain scalars only, per the Lanista ledger's qml-get vocabulary.
    Item {
        id: tankobanSeriesMasthead
        objectName: "tankobanSeriesMasthead"
        visible: false
        property bool ready: !page.loading
        property string resolvedMalId: page.resolvedMalId > 0 ? String(page.resolvedMalId) : ""
        // Assigned explicitly at the end of resolve() (see the comment there) instead of
        // a live `page.seriesTitle` binding — closes the ready/displayTitle stale-read
        // race the closing sweep (2026-08-21) ground-truthed on late re-navigation.
        property string displayTitle: ""
        property bool hasShelf: page.hasShelf
        property string primaryAction: page.primaryAction
    }

    // ===================== visual tree =====================
    MouseArea { anchors.fill: parent }                          // absorb clicks from the world page below

    // Match Theatre's pitch-black series surface while retaining a faint wallpaper relationship.
    Rectangle { anchors.fill: parent; color: "#000000" }
    ShaderEffectSource {
        anchors.fill: parent
        sourceItem: page.backdrop
        live: true; hideSource: false
        visible: page.backdrop !== null
        opacity: 0.5
    }
    // adaptive scrim — keeps text + chrome legible over any wallpaper, darker toward the chapter list
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.5) }
            GradientStop { position: 0.42; color: Qt.rgba(0, 0, 0, 0.78) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.95) }
        }
    }

    // ---- top scrim so the back/window controls read against ANY background (bright banner or dark) ----
    ChromeScrim { z: 16 }

    // ---- ‹ Back (pinned, floats over the banner) ----
    BackAction {
        id: backBtn
        x: theme.margin; y: 28; z: 20
        onTriggered: page.backRequested()
    }

    // ---- window controls (minimize / power) — the SAME icons as the home/world top bar ----
    Row {
        z: 30
        visible: Qt.platform.os !== "android" && Window.window?.androidHost !== true
        anchors.right: parent.right; anchors.rightMargin: theme.margin; y: 34
        spacing: 20
        Item {
            width: 22; height: 22
            Image { anchors.fill: parent; source: "../assets/icons/minimize.svg"
                sourceSize.width: 22; sourceSize.height: 22; fillMode: Image.PreserveAspectFit
                opacity: minMa.containsMouse ? 1.0 : 0.72 }
            MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: page.minimizeRequested() }
            KeyboardAction { id: mangaSeriesMinKeyboard; anchors.fill: parent; pointerEnabled: false
                accessibleName: "Minimize"; focusRadius: 6; onTriggered: page.minimizeRequested() }
        }
        Item {
            width: 22
            height: 22
            Image {
                anchors.fill: parent
                source: (typeof WindowMode !== "undefined" && WindowMode.shellWindowed)
                        ? "../assets/icons/fullscreen.svg"
                        : "../assets/icons/fullscreen-exit.svg"
                sourceSize.width: 22
                sourceSize.height: 22
                fillMode: Image.PreserveAspectFit
                opacity: fsMa.containsMouse ? 1.0 : 0.72
            }
            MouseArea {
                id: fsMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: page.fullscreenRequested()
            }
            KeyboardAction { id: mangaSeriesFsKeyboard; anchors.fill: parent; pointerEnabled: false
                accessibleName: "Toggle fullscreen"; focusRadius: 6; onTriggered: page.fullscreenRequested() }
        }
        Item {
            width: 22; height: 22
            Image { anchors.fill: parent; source: "../assets/icons/power.svg"
                sourceSize.width: 22; sourceSize.height: 22; fillMode: Image.PreserveAspectFit
                opacity: clMa.containsMouse ? 1.0 : 0.72 }
            MouseArea { id: clMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: page.closeRequested() }
            KeyboardAction { id: mangaSeriesCloseKeyboard; anchors.fill: parent; pointerEnabled: false
                accessibleName: "Close"; focusRadius: 6; onTriggered: page.closeRequested() }
        }
    }

    // The approved Reading Room is the page's whole reading surface. The old
    // uninstantiated "legacy corridor" Component (chapter table + duplicate volume
    // shelf, never wired to a Loader) was deleted outright in catalogue-independence
    // Slice 5, 2026-08-20 — it held the "Latest chapters" tail and per-chapter Get
    // rows Hemanth's lock removes completely, and it had no live callers to migrate.
    MangaReadingRoom {
        id: readingRoom
        chapterCount: page.chapterRows.length
        volumeMetadata: page.mangaMetadata.volumes || ({})
        anchors.fill: parent
        z: 40
        visible: !page.loading && !page.chapterMode && page.malMatches.length === 0
        opacity: (page.loading || page.chapterMode) ? 0.0 : 1.0
        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        backdrop: page.backdrop
        sourcePicker: page.volumeStreamRef ? sourcesPage : null
        seriesId: page.seriesId
        seriesTitle: page.seriesTitle
        malId: page.resolvedMalId > 0 ? String(page.resolvedMalId) : ""
        primaryAction: page.primaryAction
        banner: page.banner
        cover: page.cover
        author: page.author
        status: page.status
        year: page.year
        synopsis: page.synopsis
        errorText: page.errorText
        genres: page.genres
        score: page.score
        service: page.tankobanVolumesRef
        progress: page.progressRef
        pendingReadVolumeId: page.pendingReadVolumeId
        vaultVolumeSources: vaultSources.volumes
        vaultFilesAvailable: page.fromVaultVolumes
        onVaultFilesRequested: page.vaultFilesRequested()
        collectionEntry: page.collectionEntry()
        chapterLanguages: page.chapterLanguages
        onBackRequested: { page._invalidateReadIntent(); page.backRequested() }
        onMinimizeRequested: { page._invalidateReadIntent(); page.minimizeRequested() }
        onFullscreenRequested: page.fullscreenRequested()
        onCloseRequested: { page._invalidateReadIntent(); page.closeRequested() }
        onPrimaryRequested: page.readPrimary()
        cinematicAvailable: page.cinematicAvailable
        onCinematicRequested: page.readCinematic("", "")
        onCinematicVolumeRequested: (volumeId) => page.readCinematic(volumeId, "")
        onReadVolumeRequested: (volumeId) => page._readVolume(volumeId)
        onSourcesRequested: (ctx) => page._openSources(ctx)
        onBatchRequested: (numbers, label) => page._requestBatch(numbers, label)
        onChapterModeRequested: page.requestChapterMode()
        downloadedAvailable: page.hasDownloaded
        seeDownloaded: page.seeDownloaded
        downloadedVolumeRows: page.downloadedVolumeRows
        downloadedEmptyText: page.downloadedVolumesEmptyText
        downloadedSwitchText: page.downloadedVolumesSwitchText
        onSeeDownloadedToggled: page.seeDownloaded = !page.seeDownloaded
    }

    MangaChapterSeriesView {
        id: chapterSeriesView
        volumeCount: Number(page._tcInfo.volumeCount || 0)
        chapterTitles: page.mangaMetadata.chapters || ({})
        chapterFacts: page.mangaMetadata.chapterFacts || ({})
        volumeMetadata: page.mangaMetadata.volumes || ({})
        volumeCovers: page.volumeCovers
        savedProgress: Number(page.savedChapterEntry.progress || 0)
        savedPage: Number(page.savedChapterEntry.resume?.page || 0)
        titleNavigator: titleNav
        anchors.fill: parent
        z: 45
        visible: !page.loading && page.chapterMode && page.malMatches.length === 0
        allowTankobanMode: !page.isManhwa
        publicationLabel: page.isManhwa ? "Manhwa" : "Manga"
        backdrop: page.backdrop
        seriesId: page.seriesId
        sourceSeriesId: page.fromVault ? vaultSources.providerSeriesId : page.chapterSourceSeriesId
        seriesTitle: page.seriesTitle
        banner: page.banner
        cover: page.cover
        author: page.author
        status: page.status
        year: page.year
        synopsis: page.synopsis
        genres: page.genres
        score: page.score
        chapters: page.shownChapterRows
        downloadedAvailable: page.hasDownloaded
        seeDownloaded: page.seeDownloaded
        downloadedEmptyText: page.downloadedChaptersEmptyText
        downloadedSwitchText: page.downloadedChaptersSwitchText
        onSeeDownloadedToggled: page.seeDownloaded = !page.seeDownloaded
        vaultFilesAvailable: page.fromVault
        onVaultFilesRequested: page.vaultFilesRequested()
        downloader: page.downloadsRef
        pendingReadChapterId: page.pendingReadChapterId
        pendingReadChapterError: page.pendingReadChapterError
        readLiveAvailable: page.chapterCanReadLive
        collectionEntry: page.collectionEntry()
        chapterLanguages: page.fromVault ? [] : page.chapterLanguages
        selectedChapterLanguage: page.selectedChapterLanguage
        hasSeriesLanguageOverride: page.hasSeriesLanguageOverride
        continueChapterId: page.savedChapterId
        continueChapterLabel: page.savedChapterCtaLabel
        continueChapterReady: page.savedChapterReady
        loading: page.seeDownloaded ? false : page.fromVault ? vaultSources.loading : page.chaptersLoading
        errorText: page.seeDownloaded ? "" : page.fromVault ? vaultSources.error : page.chaptersError
        sourceEnabled: page.fromVault ? vaultSources.onlineEnabled : page.tankoyomiEnabled && !page.chapterCatalogueOnly
        tankoyomiEntry: page.tankoyomiEntry
        onBackRequested: { page._clearPendingChapterRead(); page.backRequested() }
        onMinimizeRequested: page.minimizeRequested()
        onFullscreenRequested: page.fullscreenRequested()
        onCloseRequested: { page._clearPendingChapterRead(); page.closeRequested() }
        onTankobanRequested: page._enterTankobanMode()
        onChapterLanguageRequested: (code) => page._selectChapterLanguage(code)
        onChapterDefaultLanguageRequested: page._useDefaultChapterLanguage()
        onLanguageSettingsRequested: page.languageSettingsRequested()
        onContinueChapterRequested: page.resumeSavedChapter()
        cinematicAvailable: page.cinematicAvailable
        onCinematicRequested: (chapterId, chapterLabel) => page.readCinematic(chapterId, chapterLabel)
        onReadChapterRequested: (chapterId, chapterLabel) => {
            if (page.fromVault) vaultSources.selectChapter(chapterId, chapterLabel)
            else page._readFromList(chapterId, chapterLabel)
        }
        onOpenExtensionsRequested: page.openExtensionsRequested()
    }

    MangaSeriesMatchPicker {
        anchors.centerIn: parent
        z: 46
        width: Math.max(0, Math.min(parent.width - 32, 480))
        visible: !page.loading && page.malMatches.length > 1
        seriesTitle: page.seriesTitle
        matches: page.malMatches
        onPicked: (malId) => {
            page.malId = malId
            page.resolve()
            page.malMatchSelected(malId)
        }
    }

    // ---- clean loading state ----
    // Shown while the page assembles; it fades out as the finished page fades in (see Flickable opacity),
    // so the user sees one calm transition — never the flat list or low-q art being built in front of them.
    Column {
        id: loadingState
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
            text: page.errorText.length ? page.errorText : "Loading…"
            color: page.errorMsg.length ? "#e6a3a3" : theme.inkDim
            font.family: theme.ui; font.pixelSize: 14
        }
    }

    // ---- reader overlay: opened from a chapter row (the recreated Tankoban reader) ----
    // Direct child (NOT a Loader+inline-Component): inside a nested Component the outer
    // `page` id does not resolve, so every page.* binding was undefined and onBackRequested
    // silently threw — the reader could never close. As a direct child, `page` resolves
    // like everywhere else. Idle cost is nil: with no chapterId it fetches nothing and
    // visible:false removes it from input.
    property string openChapterId: ""
    property string openChapterLabel: ""
    onOpenChapterIdChanged: {
        if (!page.openChapterId.length) page.cinematic = false
        if (page.streamedVolumeId.length && page.openChapterId !== page.streamedVolumeId) {
            page.volumeStreamRef.close(page.streamedVolumeId)
            page.streamedVolumeId = ""
        }
        if (!page.openChapterId.length && page._usingLiveReader && !page.pendingReadChapterId.length)
            page._clearPendingChapterRead()
    }
    // Shell Escape is not reader Back. ComicReaderShell owns Escape as a local
    // overlay/chrome close, while the visible Back control keeps raising readerBackRequested.
    readonly property alias lanistaReader: readerLayer
    function requestReaderEscape() {
        if (page.cinematic) page.readerBackRequested()
        else if (readerLayer.visible) readerLayer.closeTop()
    }
    MangaReader {
        id: readerLayer
        anchors.fill: parent; z: 60
        visible: page.openChapterId.length > 0 && !page.cinematic
        backdrop: page.backdrop
        seriesTitle: page.seriesTitle
        seriesId: page.seriesId
        seriesCover: page.cover
        // chapter mode: default store (Downloads) + the flat chapter list.
        // tankoban mode: the native volume service + the DESCENDING volume model.
        entryKind: page.openEntryKind
        entryLabelPrefix: page.openEntryKind === "tankoban" ? "Vol. " : ""
        pageStore: page.openEntryKind === "tankoban"
                   ? ((typeof TankobanVolumes !== "undefined") ? TankobanVolumes : null)
                   : (page._usingLiveReader ? livePageStoreLoader.item : null)
        // chapters are gone entirely (catalogue-independence Slice 5, 2026-08-20) —
        // openEntryKind is never "manga" from a live route any more, so the reader's
        // chapters prop only ever needs the tankoban entries; [] covers the defensive
        // "manga" branch without an undefined chaptersModel reference.
        chapters: page.openEntryKind === "tankoban" ? page.tankobanReaderEntries : page.readerChapters
        chapterId: page.cinematic ? "" : page.openChapterId
        chapterLabel: page.openChapterLabel
        openAtLast: page._readerAtLast
        liveReadingEnabled: page.chapterMode && (page.chapterReadLive || page._usingLiveReader)
        onChapterReadRequested: (id, atLast) => page._readChapter(id, page._chapterLabelById(id), atLast)
        // Do NOT clear openChapterId here — Main.qml's closeComicReader() reads it (still live)
        // to pick the right teardown lane. Clearing it first would make that routing fall
        // through to the wrong branch.
        onBackRequested: page.readerBackRequested()
        onSourceRequested: (entryId) => {
            if (page.openEntryKind === "tankoban") {
                page._handleVolumeSource(entryId)
                return
            }
            page.openChapterId = ""
            page.openChapterLabel = ""
            page._readChapter(String(entryId), page._chapterLabelById(entryId))
        }
        onMinimizeRequested: page.readerMinimizeRequested()
        onFullscreenRequested: page.readerFullscreenRequested()
        onCloseRequested: page.readerCloseRequested()
        cinematicAvailable: page.cinematicAvailable
        onCinematicRequested: (id, label, at) => {
            page._cinematicFrom = { id: id, page: at }
            if (page.openChapterId !== id) page.openChapterLabel = label
            page.openChapterId = id
            page.cinematic = true
            readerLayer._suspendRecord = true
        }
    }
    Loader {
        anchors.fill: parent; z: 60
        active: page.cinematic && page.openChapterId.length > 0
        visible: active                       // even empty, it would cover the page for the remote
        focus: active
        sourceComponent: CinematicPlayer {
            readonly property var entry: {
                const rows = chapters || []
                return rows.find(row => String(row.id) === page.openChapterId) || ({})
            }
            readonly property var number: entry.number ?? (/^(?:chapter|ch\.?)\s*(\d+(?:\.\d+)?)/i.exec(page.openChapterLabel) || [])[1]
            // "Chapter 5: Name" splits into its two lines; otherwise the catalogue may know the name.
            readonly property var named: /^(.*?\d[\d.]*)\s*[:\u2013\u2014-]\s*(.+)$/.exec(page.openChapterLabel)
            focus: true
            stream: page.streamedVolumeId.length && page.streamedVolumeId === page.openChapterId ? page.volumeStreamRef
                : page._usingLiveReader ? livePageStoreLoader.item : null
            nextStreams: page.openEntryKind === "manga" && page.chapterCanReadLive
            store: stream || (page.openEntryKind === "tankoban" ? page.tankobanVolumesRef : page.downloadsRef)
            progress: page.progressRef
            seriesTitle: page.seriesTitle
            seriesId: page.seriesId
            seriesCover: page.cover
            volumeCover: (page.openEntryKind === "tankoban"
                ? readingRoom.library.coverFor(page._volumeRow(page.openChapterId))
                : Vol.chapterCover(page.mangaMetadata.volumes, page.volumeCovers, number, store.localPages(page.openChapterId))) || page.cover
            entryKind: page.openEntryKind
            chapters: page.openEntryKind === "tankoban" ? page.tankobanReaderEntries : page.readerChapters
            chapterLabel: page.openChapterLabel
            chapterHeading: named ? named[1] : page.openChapterLabel
            chapterTitle: named ? named[2]
                : page.openEntryKind === "manga" ? String((page.mangaMetadata.chapters || ({}))[String(number)] || "") : ""
            chapterId: page.openChapterId
            from: page._cinematicFrom
            onBackRequested: page.readerBackRequested()
            onMinimizeRequested: page.readerMinimizeRequested()
            onFullscreenRequested: page.readerFullscreenRequested()
            onNextRequested: (id) => page._cinematicCross(id)
            onStreamFailed: (reason) => {
                const id = page.openChapterId, name = page.openChapterLabel
                if (!page._usingLiveReader || !id.length) return
                page._clearPendingChapterRead()
                page.pendingReadChapterId = id              // its row says what happened
                page.pendingReadChapterLabel = name
                page.pendingReadChapterError = reason
            }
        }
    }

    // ---- full-screen "Choose source" picker: opened from a volume row (or the reader
    //      escape) via the library's sourcesRequested. A sibling of the reader (they're
    //      mutually-exclusive overlays); acquisition rides the native TankobanVolumes
    //      service under the original volumeId. ----
    // Harness reach (R1, 2026-08-21): a bare-page test (manga_series_catalogue_harness.qml)
    // has no Lanista bridge and no real Extensions context property; exposing the child by
    // alias lets it inject a fake via sourcesPage.extensionsRef and call sourcesPage.show()
    // directly, the same seam shape as malCatalogRef/tankobanCatalogRef/tankobanVolumesRef.
    readonly property alias sourcesPage: sourcesPage

    MangaTankobanSourcesPage {
        id: sourcesPage
        anchors.fill: parent
        z: 70
        backdrop: page.backdrop
        seriesVolumes: (readingRoom.library.volumeRows || []).length
        onColourChanged: page._sinceColour = ({})
        liveAvailable: !!page.volumeStreamRef && String(context?.intent || "") === "consume"
            && page._cinematicTarget === String(context?.volumeId || "") && page._streamRefused !== page._cinematicTarget
        onStreamRequested: (volumeId, infoHash, release, tries) => page._streamVolume(volumeId, infoHash, release, tries)
        onConsumeReady: (volumeId, generation) => page._completePendingRead(volumeId, generation)
        onOpenRequested: volumeId => page._readVolume(volumeId)
        onConsumeAbandoned: (volumeId, generation) => {
            if (page._readIntentMatches(volumeId, generation)) page._invalidateReadIntent()
        }
    }
}
