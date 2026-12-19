// TankobanSeriesView — the rebuilt Tankoban title page (manga), built to replace
// MangaSeries.qml (with MangaReadingRoom / MangaSeriesSharedHeader / MangaChapterSeriesView).
// World feel design, 2026-09-24 (docs/superpowers/specs/2026-09-24-colosseum-world-feel-design.md).
//
// What is new: the shared TitlePageBar (Back pill, the Tankoban · Biblio · Theatre pills,
// search, one system menu), a masthead with the cover, facts, genres and a synopsis you can
// expand, the mode switch and Ratings & Reviews laid out so nothing overlaps, the language
// picker only where it works (Chapter Mode), and TankobanChapterList for Chapter Mode.
// What is deliberately untouched: the volume flow (MangaTankobanLibrary) — Hemanth's
// signature Tankoban Mode surface — the reader, and the full-screen source picker.
//
// The data/behaviour half below is carried over from MangaSeries.qml unchanged, so the two
// pages can never disagree about identity, the shelf, reading intent, chapters or sources.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences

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
        titleReady: !page.loading
        titlePrimary: page.chapterMode ? chapterContinue.keyboardAction
            : (primaryAction.visible ? primaryAction : tankLib.keyboardPrimary)
        titleSections: [titleBar, masthead, ...(page.chapterMode ? chapterList.titleKeyboardSections : tankLib.titleKeyboardSections)]
    }
    property Item backdrop
    property string seriesTitle: ""
    property string vaultMangaGroupKey: ""
    property var vaultLibraryRef: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    readonly property bool fromVault: vaultMangaGroupKey.length > 0
    readonly property bool fromVaultVolumes: vaultMangaGroupKey.startsWith("manga::volumes::")
    readonly property var chapterRows: fromVault ? vaultSources.chapters : chaptersModel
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
    signal worldRequested(string world)
    signal searchRequested()
    // Where Back goes, named in the Back pill ("Tankoban", "Search", a title). Main sets it.
    property string backLabel: "Tankoban"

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
        var position = Number((page.savedChapterEntry.resume || ({})).page || 0)
        return "Continue " + label + (isFinite(position) && position > 0
            ? " · p. " + Math.floor(position) : "")
    }
    readonly property string savedChapterCtaMetadata: {
        var entry = page.savedChapterEntry || ({})
        var resume = entry.resume || ({})
        var chapter = String(entry.sub || "").trim()
        if (!chapter.length || chapter.toLowerCase() === "chapter"
                || chapter.toLowerCase() === "saved chapter") {
            var chapterNumber = resume.chapterNumber !== undefined && resume.chapterNumber !== null
                ? String(resume.chapterNumber).trim() : ""
            var numericChapterNumber = Number(chapterNumber)
            if (chapterNumber.length && isFinite(numericChapterNumber))
                chapterNumber = String(numericChapterNumber)
            chapter = chapterNumber.length ? qsTr("Chapter %1").arg(chapterNumber) : ""
        }
        var position = Number(resume.page || 0)
        var details = []
        if (chapter.length) details.push(chapter)
        if (isFinite(position) && position > 0) details.push(qsTr("Page %1").arg(Math.floor(position)))
        return details.join(" · ") || qsTr("Saved position")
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
    readonly property bool tankoyomiEnabled: {
        var ext = page.extensionsRef
        if (!ext) return false
        var revision = ext.revision
        var rows = ext.installed() || []
        for (var i = 0; i < rows.length; ++i)
            if (rows[i] && String(rows[i].id || "") === "colosseum.well.tankoyomi")
                return rows[i].enabled === true
        return false
    }

    // Chapter mode is the Manhwa default and a sibling choice for other publications.
    // It uses the enabled Tankoyomi provider chain.
    property bool chapterMode: false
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
        && (page.fromVault ? vaultSources.onlineEnabled : page.tankoyomiEnabled)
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
    readonly property bool hasShelf: (_tcInfo.volumeCount || 0) > 0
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
        page._chapterForced = false
        Qt.callLater(page._applyChapterOnly)
    }

    // Manhwa always uses chapters. Other series without volume data also open in
    // Chapter Mode with the switch hidden. If their shelf turns up late, a forced
    // Chapter Mode hands back to Tankoban Mode.
    readonly property bool chapterOnly: !page.loading && (page.isManhwa || !page.hasShelf)
    property bool _chapterForced: false
    onChapterOnlyChanged: Qt.callLater(page._applyChapterOnly)
    function _applyChapterOnly() {
        if (page.fromVault) return
        if (page.chapterOnly && !page.chapterMode) {
            page._chapterForced = true
            page._enterChapterMode()
        } else if (!page.chapterOnly && page._chapterForced && page.chapterMode) {
            page._chapterForced = false
            page._enterTankobanMode()
        }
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
            page._chapterForced = false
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
        return "Chapter"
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
        page.chapterLanguages = rows.length ? rows : [{ "code": "en", "label": "English", "providerCount": 1 }]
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
                ? configured : ""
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
        if (!page.tankoyomiEnabled) {
            page._chapterRequestGeneration += 1
            page._chapterRequestId = ""
            page.chapterSourceSeriesId = ""
            page.chaptersModel = []
            page.chaptersLoading = false
            page.chaptersError = qsTr("Tankoyomi is needed to load online chapters.")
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
        if (!page.mangaEngineRef || !page.mangaEngineRef.chapterCatalogueForProfile) {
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
        page.mangaEngineRef.chapterCatalogueForProfile(page._chapterRequestId, profile, page.selectedChapterLanguage)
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
        if (enabled) {
            page._loadChapterCatalogue(true)
        } else {
            page.chaptersLoading = false
            page.chaptersError = qsTr("Tankoyomi is needed to load online chapters.")
        }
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
        if (!page.fromVault && !page.tankoyomiEnabled && !page.chaptersModel.length) chapterList.requestExtensions()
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
        page._chapterForced = false
        page.openChapterId = ""
        page.openChapterLabel = ""
        page.openEntryKind = "manga"
        page.openChapterLabel = String(label || page._chapterLabelById(id))
        page._readerAtLast = atLast === true
        page.openChapterId = id
    }

    function openSavedChapter(chapterId) {
        var id = String(chapterId || "")
        page._clearPendingChapterRead()
        const state = id.length && page.downloadsRef
            ? String((page.downloadsRef.statusOf(id) || ({})).state || "none") : "none"
        if (state === "done") {
            page._openChapter(id, page._chapterLabelById(id), false)
        } else if (id.length && page.liveReadingEnabled && page.tankoyomiEnabled) {
            page._readChapter(id, page._chapterLabelById(id), false, true)
        } else if (id.length) {
            page._enterChapterMode()
        } else {
            page.openChapterId = ""
        }
    }

    function _selectChapterReadMode(live) {
        if (live && !page.chapterCanReadLive) return
        page.chapterReadLive = live
        // Remember a deliberate opt-in for Continue. The list itself always
        // starts in Download mode when entering Chapter Mode or a new title.
        if (live && page.mangaEngineRef && typeof page.mangaEngineRef.setLiveReadingEnabled === "function")
            page.mangaEngineRef.setLiveReadingEnabled(true)
    }

    function _readChapter(chapterId, label, atLast, readLive) {
        var id = String(chapterId || "")
        if (!id.length || !page.downloadsRef) return
        var st = page.downloadsRef.statusOf(id) || ({})
        page._clearPendingChapterRead()
        if (String(st.state || "none") === "done") {
            page._openChapter(id, label, atLast)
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
        if (page._streamingVolumeId.length && page.openChapterId !== page._streamingVolumeId)
            page._stopVolumeStream()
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

    // ---- Reading a volume while it downloads ----
    // Read on a volume that isn't here yet opens the reader as soon as its first page has arrived;
    // the rest fills in behind. When the file can't be read early, the pending read simply waits for
    // the finished download, as before.
    property string _streamingVolumeId: ""
    function _startVolumeStream(volumeId) {
        var id = String(volumeId)
        if (page._streamingVolumeId === id) return
        page._stopVolumeStream()
        page._streamingVolumeId = id
        if (!volumeStreamLoader.item || !volumeStreamLoader.item.open(id, page.seriesId))
            page._streamingVolumeId = ""
    }
    function _stopVolumeStream() {
        if (volumeStreamLoader.item) volumeStreamLoader.item.stop()
        page._streamingVolumeId = ""
    }
    Loader {
        id: volumeStreamLoader
        active: page._streamingVolumeId.length > 0
        asynchronous: false
        sourceComponent: MangaLivePageStore {
            downloader: page.tankobanVolumesRef
            onReadyToRead: (volumeId) => {
                if (!page.pendingReadActive || String(volumeId) !== page.pendingReadVolumeId) return
                page._clearReadIntent()
                if (sourcesPage.open) sourcesPage.hide(false)
                page._openVolume(volumeId)
            }
        }
    }

    function _completePendingRead(volumeId, generation) {
        var id = String(volumeId)
        if (!page._readIntentMatches(id, generation)) return false
        if (page._volumeState(id) !== "ready") return false
        var service = page.tankobanVolumesRef
        var pages = service && service.localPages ? (service.localPages(id) || []) : []
        if (!pages.length) return false
        page._clearReadIntent()
        page._stopVolumeStream()   // the finished volume is here first
        page._openVolume(id)
        return true
    }

    function _readVolume(volumeId) {
        var id = String(volumeId || "")
        if (!id.length) return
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

        var generation = page._beginReadIntent(id, false)
        // A volume waiting for its file to be picked opens its sources to ask.
        if (state !== "choosing" && page._inFlightVolumeState(state)) {
            page._startVolumeStream(id)
            return
        }

        var row = page._volumeRow(id)
        if (!row) { page._invalidateReadIntent(); return }
        page._pendingReadViaSources = true
        var ctx = readingRoom.library.sourceContext(id, "consume")
        ctx.intentGeneration = generation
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
        var ids = [], nums = [], rows = readingRoom.library.volumeRows || []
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
        page.openChapterLabel = lbl.length ? lbl : ("Vol. " + id)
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
        const state = page._volumeState(id)
        if (state === "ready") {
            page._invalidateReadIntent()
            page._openVolume(id)
        } else if (page._volumeRow(id) || page._inFlightVolumeState(state)) {
            page._readVolume(id)
        } else {
            const match = /^tankoban:.+:volume:([^:]+)$/.exec(id)
            if (!match) return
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
        function onProgress(volumeId) {
            // A source was picked for a volume someone asked to read.
            if (page.pendingReadActive && String(volumeId) === page.pendingReadVolumeId)
                page._startVolumeStream(volumeId)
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
            page._clearPendingChapterRead()
            page._refreshChapterLanguages()
            if (page.chapterMode) page._loadChapterCatalogue(true)
        }
        function onChapterCatalogueResults(requestId, sourceSeriesId, rows) {
            if (String(requestId) !== page._chapterRequestId || !page.chapterMode) return
            page.chapterSourceSeriesId = String(sourceSeriesId || "")
            page.chaptersModel = rows || []
            page.chaptersLoading = false
            page.chaptersError = ""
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
        if (page.tankobanMode && readingRoom.library.volumeRows.length) {
            var rows = readingRoom.library.volumeRows, owned = readingRoom.library.ownedCount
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
        var rows = readingRoom.library.volumeRows || []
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
        var rows = readingRoom.library.volumeRows || []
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
        page.banner = poster    // the catalogue has no separate banner asset; reuse the poster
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

    // =====================================================================================
    // Visual half (new). Everything below is the rebuilt page; the logic above is unchanged.
    // =====================================================================================

    readonly property color focusGold: Qt.rgba(0.94, 0.77, 0.29, 1.0)
    property bool synopsisExpanded: false
    readonly property bool libraryAvailable: typeof Collection !== "undefined" && page.seriesId.length > 0
    readonly property bool librarySaved: page.libraryAvailable
        ? (Collection.revision, Collection.has("tankoban", page.seriesId)) : false
    function toggleLibrary() {
        if (!page.libraryAvailable) return
        if (page.librarySaved) Collection.remove("tankoban", page.seriesId)
        else Collection.add("tankoban", page.collectionEntry())
    }
    function languageIndex(code) {
        var wanted = String(code || "en")
        for (var i = 0; i < page.chapterLanguages.length; ++i)
            if (String(page.chapterLanguages[i].code || "") === wanted) return i
        return -1
    }
    function leave(kind) {
        page._invalidateReadIntent()
        page._clearPendingChapterRead()
        if (kind === "back") page.backRequested()
        else if (kind === "minimize") page.minimizeRequested()
        else if (kind === "close") page.closeRequested()
    }
    onResolvedMalIdChanged: { page.synopsisExpanded = false; page._requestCatalogueSeries() }

    MouseArea { anchors.fill: parent }                          // absorb clicks from the world below
    Rectangle { anchors.fill: parent; color: "#06070b" }
    ShaderEffectSource {
        anchors.fill: parent
        sourceItem: page.backdrop
        live: true; hideSource: false
        visible: page.backdrop !== null
        opacity: 0.3
    }
    Rectangle { anchors.fill: parent; color: Qt.rgba(0.024, 0.027, 0.043, 0.74) }

    // The logic half reads the volume shelf through `readingRoom.library`; this keeps that
    // one seam while the flow itself lives directly in the new body below.
    Item {
        id: readingRoom
        visible: false
        property alias library: tankLib
        readonly property string continueText: {
            if (tankLib.continueVolumeId.length) {
                var n = tankLib.currentNumber
                if (tankLib.continueMax > 0) return "Continue · Vol. " + n + " · p. " + tankLib.continuePage
                return "Continue · Vol. " + n
            }
            if (page.primaryAction === "get") return "Read volume 1"
            if (page.primaryAction === "search") return "Search nyaa"
            return "Open volume 1"
        }
    }

    // ---- masthead: art wash, cover, the promise, and the controls ----
    Item {
        id: masthead
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: titleBar.height + Math.max(posterFrame.height, mastCopy.implicitHeight) + 26
        visible: !page.loading && page.malMatches.length === 0
        clip: true

        Image {
            anchors.fill: parent
            source: page.banner.length ? page.banner : page.cover
            sourceSize.width: 1280
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            opacity: status === Image.Ready ? 0.34 : 0.0
            Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.88) }
                GradientStop { position: 0.6; color: Qt.rgba(0.024, 0.027, 0.043, 0.55) }
                GradientStop { position: 1.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.35) }
            }
        }
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 60
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.0) }
                GradientStop { position: 1.0; color: "#06070b" }
            }
        }

        Rectangle {
            id: posterFrame
            x: theme.margin
            y: titleBar.height + 6
            width: 124
            height: 186
            radius: 10
            color: "#15171f"
            clip: true
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
            Image {
                anchors.fill: parent
                anchors.margins: 1
                source: page.cover
                sourceSize.width: 248
                fillMode: Image.PreserveAspectCrop
                asynchronous: true; cache: true
                visible: status === Image.Ready
            }
            Text {
                anchors.fill: parent
                anchors.margins: 10
                visible: !page.cover.length
                text: page.seriesTitle
                color: theme.inkDim
                font.family: theme.display; font.pixelSize: 17
                wrapMode: Text.WordWrap
                verticalAlignment: Text.AlignBottom
            }
        }

        Column {
            id: mastCopy
            anchors.left: posterFrame.right
            anchors.leftMargin: 28
            anchors.right: mastControls.left
            anchors.rightMargin: 36
            y: titleBar.height + 4
            spacing: 9

            Text {
                objectName: "mangaPublicationLabel"
                text: (page.isManhwa ? "Manhwa" : "Manga") + "  ·  Tankoban"
                color: theme.gold
                font.family: theme.ui; font.pixelSize: 11
                font.letterSpacing: 3; font.capitalization: Font.AllUppercase
            }
            Row {
                spacing: 12
                width: parent.width
                Text {
                    id: titleText
                    width: Math.min(implicitWidth, parent.width - libraryButton.width - 12)
                    text: page.seriesTitle
                    color: theme.ink
                    font.family: theme.display; font.pixelSize: 40; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Item {
                    id: libraryButton
                    objectName: "mangaSeriesLibraryButton"
                    visible: page.libraryAvailable
                    width: 40; height: 40
                    anchors.verticalCenter: titleText.verticalCenter
                    Rectangle {
                        anchors.fill: parent; radius: 10
                        color: libraryAction.interactionActive ? Qt.rgba(1, 1, 1, 0.12)
                             : (page.librarySaved ? Qt.rgba(0.94, 0.77, 0.29, 0.12) : Qt.rgba(1, 1, 1, 0.05))
                        border.width: 1
                        border.color: page.librarySaved ? Qt.rgba(0.94, 0.77, 0.29, 0.45) : theme.edge
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 20; height: 20
                        source: page.librarySaved ? "../assets/icons/lucide/bookmark-check.svg" : "../assets/icons/lucide/bookmark-plus.svg"
                        sourceSize.width: 40; sourceSize.height: 40
                        opacity: 0.92
                    }
                    KeyboardAction {
                        id: libraryAction
                        anchors.fill: parent
                        accessibleName: page.librarySaved ? "Remove from Library" : "Add to Library"
                        focusRadius: 10
                        focusColor: page.focusGold
                        onTriggered: page.toggleLibrary()
                    }
                }
            }
            CollectionsUi.AddToCollectionsButton {
                objectName: "mangaAddToCollections"
                reference: CollectionsReferences.manga(page.collectionEntry(), page.author, page.year)
            }
            Flow {
                width: parent.width
                spacing: 12
                Text { visible: page.author.length > 0; text: page.author; color: theme.ink
                       font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold }
                Text { visible: page.status.length > 0; text: page.status; color: theme.inkDim
                       font.family: theme.ui; font.pixelSize: 14 }
                Text { visible: page.year > 0; text: String(page.year); color: theme.inkDim
                       font.family: theme.ui; font.pixelSize: 14 }
                Text { visible: page.score > 0; text: "★ " + page.score.toFixed(2); color: theme.inkDim
                       font.family: theme.ui; font.pixelSize: 14 }
                Text {
                    visible: page.tankobanMode && tankLib.volumeRows.length > 0
                    text: tankLib.volumeRows.length + " volumes" + (tankLib.ownedCount > 0 ? "  ·  " + tankLib.ownedCount + " on this device" : "")
                    color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 14
                }
            }
            Flow {
                visible: page.genres.length > 0
                width: parent.width
                spacing: 6
                Repeater {
                    model: page.genres.slice(0, 5)
                    delegate: Rectangle {
                        id: genreChip
                        required property var modelData
                        height: 24
                        width: genreText.implicitWidth + 18
                        radius: 12
                        color: Qt.rgba(1, 1, 1, 0.06)
                        border.width: 1; border.color: theme.edge
                        Text { id: genreText; anchors.centerIn: parent; text: String(genreChip.modelData)
                               color: theme.inkDim; font.family: theme.ui; font.pixelSize: 11 }
                    }
                }
            }
            Row {
                width: parent.width
                spacing: 10
                visible: page.synopsis.length > 0
                Text {
                    id: synopsisText
                    width: Math.min(parent.width - (moreLink.visible ? moreLink.width + 10 : 0), 760)
                    text: page.synopsis
                    color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 13; lineHeight: 1.45
                    wrapMode: Text.WordWrap
                    maximumLineCount: page.synopsisExpanded ? 9 : 2
                    elide: Text.ElideRight
                }
                Item {
                    id: moreLink
                    visible: synopsisText.truncated || page.synopsisExpanded
                    anchors.bottom: synopsisText.bottom
                    width: moreText.implicitWidth + 8
                    height: 22
                    Text {
                        id: moreText
                        anchors.centerIn: parent
                        text: page.synopsisExpanded ? "Less" : "More"
                        color: moreAction.interactionActive ? theme.gold : theme.ink
                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    KeyboardAction {
                        id: moreAction
                        objectName: "tankobanSynopsisMore"
                        anchors.fill: parent
                        accessibleName: page.synopsisExpanded ? "Show less" : "Read the full synopsis"
                        focusRadius: 6
                        focusColor: page.focusGold
                        onTriggered: page.synopsisExpanded = !page.synopsisExpanded
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: 10
                // Chapter Mode gets a direct saved-chapter action when its exact
                // downloaded ID is still present. No new chapter/source is guessed.
                MangaContinueButton {
                    id: chapterContinue
                    objectName: "tankobanChapterContinueAction"
                    visible: page.chapterMode && page.savedChapterReady
                    height: 60
                    width: Math.min(parent.width, 258)
                    metadata: page.savedChapterCtaMetadata
                    keyboardObjectName: "tankobanChapterContinueKeyboardAction"
                    onTriggered: page.resumeSavedChapter()
                }
                Text {
                    objectName: "tankobanSavedChapterUnavailable"
                    visible: page.chapterMode && page.savedChapterId.length > 0
                             && !page.savedChapterReady
                    text: "Saved chapter unavailable on this device · choose a source below"
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                    wrapMode: Text.WordWrap; width: Math.min(parent.width, 420)
                }
                // A shelf-less series has no volume flow, so its one honest action lives here.
                Rectangle {
                    objectName: "tankobanSeriesPrimaryAction"
                    visible: page.primaryAction === "search" && !page.chapterMode
                    height: 40
                    width: primaryText.implicitWidth + 36
                    radius: 11
                    color: theme.gold
                    Rectangle {
                        anchors.fill: parent; anchors.margins: -6
                        radius: parent.radius + 6
                        color: "transparent"
                        border.width: 3; border.color: theme.gold
                        visible: primaryAction.activeFocus
                    }
                    Text {
                        id: primaryText
                        anchors.centerIn: parent
                        text: readingRoom.continueText
                        color: "#1a1408"
                        font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    KeyboardAction {
                        id: primaryAction
                        objectName: "tankobanSearchAction"
                        anchors.fill: parent
                        accessibleName: readingRoom.continueText
                        focusRadius: parent.radius
                        showFocusFrame: false
                        onTriggered: page.readPrimary()
                    }
                }
            }
        }

        // ---- right column: the mode switch, and the language picker where it works ----
        Column {
            id: mastControls
            anchors.right: parent.right
            anchors.rightMargin: theme.margin
            y: titleBar.height + 8
            spacing: 10
            width: 272

            Rectangle {
                id: modeSwitch
                objectName: "mangaSeriesModeSwitch"
                visible: !page.chapterOnly           // no volume data: Chapter Mode is the only mode
                width: parent.width
                height: 42
                radius: 21
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: 1; border.color: theme.edge
                Row {
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [ { key: "tankoban", label: "Tankoban Mode" }, { key: "chapter", label: "Chapter Mode" } ]
                        delegate: Item {
                            id: modeBtn
                            required property var modelData
                            readonly property bool on: modeBtn.modelData.key === "chapter" ? page.chapterMode : !page.chapterMode
                            objectName: modeBtn.modelData.key === "chapter" ? "mangaModeChapter" : "mangaModeTankoban"
                            width: 132
                            height: 34
                            Rectangle { anchors.fill: parent; radius: 17
                                        color: modeBtn.on ? theme.gold : (modeAction.interactionActive ? Qt.rgba(1, 1, 1, 0.10) : "transparent") }
                            Text {
                                anchors.centerIn: parent
                                text: modeBtn.modelData.label
                                color: modeBtn.on ? "#1a1408" : theme.inkDim
                                font.family: theme.ui; font.pixelSize: 13
                                font.weight: modeBtn.on ? Font.DemiBold : Font.Normal
                            }
                            KeyboardAction {
                                id: modeAction
                                anchors.fill: parent
                                accessibleName: modeBtn.modelData.label
                                focusRadius: 17
                                focusColor: page.focusGold
                                onTriggered: {
                                    if (modeBtn.modelData.key === "chapter") {
                                        if (page.chapterMode) return
                                        page.requestChapterMode()
                                    } else if (page.chapterMode) page._enterTankobanMode()
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: languageSelector
                objectName: "mangaLanguageSelector"
                visible: page.chapterMode && !page.fromVault
                width: parent.width
                height: 40
                radius: 20
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: 1; border.color: languageCombo.activeFocus ? theme.gold : theme.edge
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Language"
                    color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 12
                }
                ComboBox {
                    id: languageCombo
                    objectName: "mangaLanguageCombo"
                    anchors.right: parent.right; anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 170; height: 30
                    model: [{ "code": "", "label": "Use preferred language" }].concat(page.chapterLanguages)
                    textRole: "label"
                    currentIndex: page.hasSeriesLanguageOverride
                        ? page.languageIndex(page.selectedChapterLanguage) + 1 : 0
                    displayText: {
                        var languageIndex = page.languageIndex(page.selectedChapterLanguage)
                        var name = languageIndex >= 0 && page.chapterLanguages[languageIndex]
                            ? String(page.chapterLanguages[languageIndex].label || "English") : "Unavailable"
                        return page.hasSeriesLanguageOverride ? name : "Default · " + name
                    }
                    Keys.onPressed: (event) => {
                        if (titleNav.handleTitleChoice(event, languageCombo)) event.accepted = true
                    }
                    onActivated: function(index) {
                        if (index === 0) page._useDefaultChapterLanguage()
                        else if (index > 0 && page.chapterLanguages[index - 1])
                            page._selectChapterLanguage(String(page.chapterLanguages[index - 1].code || ""))
                    }
                    contentItem: Text {
                        leftPadding: 10; rightPadding: 22; verticalAlignment: Text.AlignVCenter
                        text: languageCombo.displayText
                        color: theme.ink
                        font.family: theme.ui; font.pixelSize: 13; elide: Text.ElideRight
                    }
                    indicator: Text {
                        x: languageCombo.width - width - 10; anchors.verticalCenter: parent.verticalCenter
                        text: "▾"; color: theme.inkDim
                        font.family: theme.ui; font.pixelSize: 12
                    }
                    background: Rectangle { radius: 15; color: Qt.rgba(1, 1, 1, 0.05) }
                }
            }
            Button {
                id: languageSettingsShortcut
                objectName: "mangaLanguageSettingsShortcut"
                visible: page.chapterMode && !page.fromVault
                enabled: visible
                width: parent.width; height: 32
                hoverEnabled: true
                text: qsTr("Language settings")
                font.family: theme.ui; font.pixelSize: 12
                palette.buttonText: theme.gold
                icon.source: "../assets/icons/settings.svg"
                icon.width: 14; icon.height: 14; icon.color: theme.gold
                background: Rectangle {
                    radius: 7
                    color: languageSettingsShortcut.down ? Qt.rgba(1,1,1,.12)
                         : languageSettingsShortcut.hovered ? Qt.rgba(1,1,1,.08) : Qt.rgba(1,1,1,.045)
                    border.width: 1
                    border.color: languageSettingsShortcut.visualFocus ? theme.gold : Qt.rgba(1,1,1,.2)
                }
                onClicked: page.languageSettingsRequested()
            }
        }
    }

    // ---- body: the volume flow (untouched) or the chapter list ----
    Item {
        id: body
        anchors.top: masthead.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: !page.loading && page.malMatches.length === 0

        MangaTankobanLibrary {
            id: tankLib
            objectName: "readingRoomLibrary"
            anchors.fill: parent
            visible: !page.chapterMode
            seriesId: page.seriesId
            seriesTitle: page.seriesTitle
            service: page.tankobanVolumesRef
            progress: page.progressRef
            pendingReadVolumeId: page.pendingReadVolumeId
            vaultVolumeSources: vaultSources.volumes
            vaultFilesAvailable: page.fromVaultVolumes
            onVaultFilesRequested: page.vaultFilesRequested()
            onReadVolumeRequested: (volumeId) => page._readVolume(volumeId)
            onSourcesRequested: (ctx) => page._openSources(ctx)
            onBatchRequested: (numbers, label) => page._requestBatch(numbers, label)
        }
        Rectangle {
            visible: !page.chapterMode && page.errorText.length > 0
            z: 30
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: 34
            color: Qt.rgba(0.08, 0.04, 0.05, 0.92)
            Text { anchors.fill: parent; anchors.leftMargin: theme.margin; anchors.rightMargin: theme.margin
                   verticalAlignment: Text.AlignVCenter
                   text: page.errorText; color: "#e6a3a3"; font.family: theme.ui; font.pixelSize: 12
                   elide: Text.ElideRight; maximumLineCount: 1 }
        }

        TankobanChapterList {
            id: chapterList
            anchors.fill: parent
            visible: page.chapterMode
            seriesId: page.seriesId
            sourceSeriesId: page.fromVault ? vaultSources.providerSeriesId : page.chapterSourceSeriesId
            seriesTitle: page.seriesTitle
            chapters: page.chapterRows
            vaultFilesAvailable: page.fromVault
            onVaultFilesRequested: page.vaultFilesRequested()
            downloader: page.downloadsRef
            pendingReadChapterId: page.pendingReadChapterId
            pendingReadChapterError: page.pendingReadChapterError
            readModeAvailable: page.chapterCanReadLive
            readLive: page.chapterReadLive
            onReadModeRequested: (live) => page._selectChapterReadMode(live)
            loading: page.fromVault ? vaultSources.loading : page.chaptersLoading
            errorText: page.fromVault ? vaultSources.error : page.chaptersError
            sourceEnabled: page.fromVault ? vaultSources.onlineEnabled : page.tankoyomiEnabled
            onReadChapterRequested: (chapterId, chapterLabel) => {
                if (page.fromVault) vaultSources.selectChapter(chapterId, chapterLabel)
                else page._readChapter(chapterId, chapterLabel)
            }
            onOpenExtensionsRequested: page.openExtensionsRequested()
        }
    }

    // ---- the title bar: Back pill, world pills, search, system menu ----
    TitlePageBar {
        id: titleBar
        z: 50
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        world: "Tankoban"
        backLabel: page.backLabel
        backObjectName: page.chapterMode ? "mangaChapterSeriesBack" : "tankobanReadingRoomBack"
        solid: page.loading
        onBackRequested: page.leave("back")
        onWorldRequested: (w) => page.worldRequested(w)
        onSearchRequested: page.searchRequested()
        onMinimizeRequested: page.leave("minimize")
        onFullscreenRequested: page.fullscreenRequested()
        onQuitRequested: page.leave("close")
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

    // ---- reader overlay (unchanged from MangaSeries.qml) ----
    property string openChapterId: ""
    property string openChapterLabel: ""
    onOpenChapterIdChanged: {
        if (page._streamingVolumeId.length && page.openChapterId !== page._streamingVolumeId
                && !page.pendingReadActive)
            page._stopVolumeStream()
        if (!page.openChapterId.length && page._usingLiveReader && !page.pendingReadChapterId.length)
            page._clearPendingChapterRead()
    }
    readonly property alias lanistaReader: readerLayer
    function requestReaderEscape() {
        if (readerLayer.visible) readerLayer.closeTop()
    }
    MangaReader {
        id: readerLayer
        anchors.fill: parent; z: 60
        visible: page.openChapterId.length > 0
        backdrop: page.backdrop
        seriesTitle: page.seriesTitle
        seriesId: page.seriesId
        seriesCover: page.cover
        entryKind: page.openEntryKind
        entryLabelPrefix: page.openEntryKind === "tankoban" ? "Vol. " : ""
        pageStore: page.openEntryKind === "tankoban"
                   // Follows the stream, not openChapterId: the store must already be in place
                   // when the id changes, because the reader loads its pages at that moment.
                   ? (volumeStreamLoader.item && volumeStreamLoader.item.ready
                      ? volumeStreamLoader.item
                      : page.tankobanVolumesRef)
                   : (page._usingLiveReader ? livePageStoreLoader.item : null)
        chapters: page.openEntryKind === "tankoban" ? page.tankobanReaderEntries : page.chapterRows
        chapterId: page.openChapterId
        chapterLabel: page.openChapterLabel
        openAtLast: page._readerAtLast
        liveReadingEnabled: page.chapterMode && (page.chapterReadLive || page._usingLiveReader)
        onChapterReadRequested: (id, atLast) => page._readChapter(id, page._chapterLabelById(id), atLast)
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
    }

    // ---- full-screen "Choose source" picker (unchanged from MangaSeries.qml) ----
    readonly property alias sourcesPage: sourcesPage
    MangaTankobanSourcesPage {
        id: sourcesPage
        anchors.fill: parent
        z: 70
        backdrop: page.backdrop
        onConsumeReady: (volumeId, generation) => page._completePendingRead(volumeId, generation)
        onOpenRequested: volumeId => page._readVolume(volumeId)
        onConsumeAbandoned: (volumeId, generation) => {
            if (page._readIntentMatches(volumeId, generation)) page._invalidateReadIntent()
        }
    }
}
