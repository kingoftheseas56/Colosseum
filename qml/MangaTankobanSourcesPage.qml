// MangaTankobanSourcesPage — the full-screen "Choose source" picker, in the
// Colosseum house language (mirrors ComicTorrentSourcesPage: black base +
// wallpaper backdrop, volume key-art hero washing down, gold eyebrow + Fraunces
// title + identity line, a glass result table). Manga-specific: ranked Nyaa
// releases only (uploader trust → STRONG/POSSIBLE, evidence chips explaining
// coverage). The user always chooses; nothing auto-picks.
//
// Catalogue-independence Slice 4 (2026-08-20): the picker is NYAA-ONLY — the
// pinned-last WeebCentral "Build from chapters" row and its service kick
// (pickWeeb -> compileWeebCentral) are REMOVED from this page. The organ stays
// in-tree (MangaVolumePacker, MangaTankobanService::compileWeebCentral) but is
// unrouted: nothing in this file can reach it any more. `hasCompileFallback` is
// a positive, always-false scalar the bridge can assert (the ledger has no
// absence assertions). applySources() also filters out any weebcentral-kind
// card the native façade still emits in its sourcesReady payload (it does, by
// design — the native "unplug, not delete" side of this slice; see
// MangaTankobanService::onSourcesFound), so this is the ONE enforcement point
// for "nyaa-only" regardless of native's payload shape.
//
// This slice also adds SERIES mode: a shelf-less series' "Search nyaa" primary
// action opens this same sheet with context.seriesMode === true and no
// volumeId — a volume-agnostic query from the series title (native:
// MangaTankobanService::searchSeriesSources / MangaNyaaSource::searchSeries).
// One acquisition path only — this picker — whether per-volume or series-wide.
//
// Belongs to MangaSeries (a sibling of the reader; mutually-exclusive overlays). All
// acquisition rides the native TankobanVolumes service under the original volumeId
// (or, in series mode, a "series:"-prefixed opaque key). Arc 19 keeps reader ownership
// in MangaSeries: this page emits only semantic consume-ready/abandoned signals after
// kicking the native download; it never reaches into MangaReader itself.
import QtQuick
import QtQuick.Controls
import QtCore
import "ExtensionsCatalog.js" as ExtensionsCatalog
import "MangaSmartPick.js" as MangaSmartPick

Item {
    id: sheet
    // Automation surface (2026-08-12). This page had NO objectName anywhere, so the entire
    // acquisition step — the release list, each release, the download button, the
    // build-from-chapters fallback — was unreachable by the Lanista bridge: an agent could
    // walk into manga and then had nothing to press, which is why the "download fails" report
    // could not be reproduced mechanically. Naming the ROOT is the load-bearing part: it puts
    // `failureText` / `loading` / `complete` / `rows` behind qml-get, so the reason a download
    // was refused is readable directly instead of being inferred from pixels (whole-window
    // grabs are blank on this D3D backend — see the Lanista ledger).
    //
    // Names are WORLD-NAMESPACED (`tankoban*`) per the binding convention in
    // docs/colosseum-lanista-verification.md: a bare shared stem resolves DFS-first and can
    // silently match an occluded item in another world, so a click "lands" green while the
    // visible page never moves.
    objectName: "tankobanSourcesSheet"
    anchors.fill: parent

    // Height budget (PF-02b, same policy as SourcesSheet): desktop pins a 300 banner and a 52
    // table head (results = H - 410). At Android desktop presentation's launch-zoom heights
    // (~556/533) no complete 150 volume row fits, so there the banner/chrome yield to keep one
    // full row plus a peek. Desktop is unchanged.
    readonly property bool tvMode: sheet.Window.window?.televisionMode === true
    KeyboardSpatialNavigator { id: sourcesNav; root: sheet.tvMode ? parent : null }
    Keys.onPressed: event => {
        if (!sheet.tvMode || !sheet.open) return
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            if (!event.isAutoRepeat) sheet.hide(true)
            event.accepted = true
        } else event.accepted = sourcesNav.handleTitleArrow(event)
    }
    readonly property bool narrowPortrait: !!(sheet.Window.window && sheet.Window.window.narrowPortrait)
    readonly property int bannerInset: sheet.narrowPortrait ? 20 : theme.margin
    readonly property int cardInset: sheet.narrowPortrait ? 12 : theme.margin
    readonly property int headerInset: sheet.narrowPortrait ? 18 : 26
    readonly property int downloadSize: sheet.narrowPortrait ? 48 : 56
    readonly property bool androidDesktopPresentation: !!(sheet.Window.window
        && sheet.Window.window.androidHost && sheet.Window.window.desktopPresentation === true)
    readonly property real minResultBudget: 150 + 40
    readonly property bool compactHeight: sheet.androidDesktopPresentation
        && sheet.height - (176 + 20 + 52 + 12 + 26) < sheet.minResultBudget
    readonly property real bannerHeight: !sheet.compactHeight ? 176
        : Math.round(Math.max(76, Math.min(176, sheet.height - (10 + 44 + 12 + 12) - sheet.minResultBudget)))

    // Injection seam (same as MangaTankobanLibrary): the harness assigns a fake; the
    // app leaves this null and the calls fall through to the TankobanVolumes context
    // property. All service access resolves through serviceObject.
    property var service: null
    readonly property var serviceObject: sheet.service
        ? sheet.service
        : ((typeof TankobanVolumes !== "undefined") ? TankobanVolumes : null)
    // Same injection seam, for the extension gate (R1, 2026-08-21): a headless harness
    // assigns a fake so the dark/enabled paths are testable without the real Extensions
    // singleton; the app leaves this null and falls through to the context property.
    property var extensionsRef: null
    readonly property var extensionsObject: sheet.extensionsRef
        ? sheet.extensionsRef
        : ((typeof Extensions !== "undefined") ? Extensions : null)

    property Item backdrop: null
    property var context: ({})
    property var rows: []
    property bool open: false
    property bool loading: false
    property bool complete: false
    property string failureText: ""
    // Catalogue-independence Slice 4: a POSITIVE, always-false scalar proving the
    // WeebCentral compile-from-chapters row/kick is gone from this page — the
    // Lanista bridge has no absence assertions, so a fact like "this route does
    // not exist" has to be asserted as a property, not inferred from a missing row.
    readonly property bool hasCompileFallback: false

    // Live consent follows the shared extension and its native manga setting.
    readonly property bool sourcesEnabled: sheet.extensionsObject
        ? sheet.extensionsObject.tankorentMangaEnabled === true : false
    readonly property string tankorentId: "colosseum.well.indexers"
    readonly property string tankorentUrl: ExtensionsCatalog.houseInstallUrl(tankorentId)
    readonly property var tankorentEntry: {
        if (!sheet.extensionsObject) return null
        const rows = (sheet.extensionsObject.revision, sheet.extensionsObject.installed())
                .filter(function(row) { return row.id === sheet.tankorentId })
        return rows.find(function(row) { return row.enabled }) || rows[0] || null
    }
    property bool installingTankorent: false
    property int contextGeneration: 0
    property int installGeneration: -1
    property bool waitingForExplicitSearch: false
    onSourcesEnabledChanged: if (sheet.open && !sheet.installingTankorent)
        sheet.requestSources()
    property Item focusReturnItem: null

    // ── live-pick state (approved mock: colosseum-tankoban-sources-live-download-mock.html,
    // 2026-08-16). A pick no longer hides the sheet: the picked row's gold button becomes
    // a status disc (resolving sweep → live % → ✓), the other rows recede, a toast points
    // at the volume shelf, and once every volume started HERE has landed the sheet closes
    // itself. Backing out mid-download is always allowed — the acquisition keeps running
    // service-side and the shelf tile carries it from there. ──
    property var liveIds: []          // volumeIds started from THIS sheet, still interesting
    property var liveProgress: ({})   // volumeId -> { done, total } from `progress` ticks
    property string livePhase: ""     // "" | "live" | "done" | "failed"
    property real liveFraction: -1    // aggregated done/total; -1 = indeterminate (resolving)
    property string liveActivity: ""
    property int stallInterval: 60000
    property bool liveStalled: false
    // A volume whose torrent doesn't say which file it is: the user picks it here.
    property string choosingId: ""
    property var choosingFiles: []
    readonly property bool choosing: choosingId.length > 0
    property bool _startingPick: false
    property string _startFailure: ""
    property string pickedHash: ""    // the Nyaa release that was picked (row match key)
    property bool toastVisible: false
    property bool toastError: false

    readonly property string identityLine: buildIdentityLine()

    // ── batch mode (design 2026-07-30) ───────────────────────────────────────
    // A batch context carries volumeIds[]; a single tile carries only volumeId.
    // The context ALSO sets volumeId to the batch's FIRST volume, so show()'s
    // search and the applySources/applyFailure stale-handle guards keep working
    // byte-for-byte — the engine has no range search, every search is per volume.
    // One volume in a batch is just a single pick, so isBatch needs > 1.
    readonly property var batchIds: (context && context.volumeIds) ? context.volumeIds : []
    readonly property var batchNumbers: (context && context.volumeNumbers) ? context.volumeNumbers : []
    readonly property bool isBatch: batchIds.length > 1

    // Does this release actually contain EVERY volume of the batch? The engine
    // already parses a release title's volume span into coverageLo/coverageHi
    // (MangaNyaaSource.cpp:71-95) and publishes it on the row, so this is a read,
    // not a re-parse. A row that cannot cover the whole ask is not offered —
    // picking it would leave tiles stuck with nothing behind them.
    function coversBatch(row) {
        if (row.indexed !== undefined) {
            var ids = row.verifiedVolumeIds || []
            return sheet.batchIds.every(function(id) { return ids.indexOf(id) >= 0 })
        }
        var lo = Number(row.coverageLo), hi = Number(row.coverageHi)
        if (!isFinite(lo) || !isFinite(hi)) return false
        var ns = sheet.batchNumbers
        if (!ns.length) return false
        for (var i = 0; i < ns.length; i++) {
            var n = Number(ns[i])
            if (!isFinite(n) || n < lo || n > hi) return false
        }
        return true
    }

    // Batch view of the service's rows: only nyaa releases covering the whole
    // batch, TIGHTEST COVERAGE FIRST (design §2 step 3 — a v01–v105 58 GB row
    // must be visible and labelled, not the default). Nyaa-only (Slice 4):
    // applySources() has already dropped any non-nyaa card before this runs, so
    // `all` is nyaa rows only; this stays a filter+sort, nothing else to bucket.
    function rowsForBatch(all) {
        var nyaa = []
        for (var i = 0; i < all.length; i++) {
            var r = all[i]
            if (String(r.kind) === "nyaa" && sheet.coversBatch(r)) nyaa.push(r)
        }
        nyaa.sort(function (a, b) {
            var sa = a.indexed ? a.verifiedVolumeIds.length : Number(a.coverageHi) - Number(a.coverageLo)
            var sb = b.indexed ? b.verifiedVolumeIds.length : Number(b.coverageHi) - Number(b.coverageLo)
            if (sa !== sb) return sa - sb                              // tightest first
            return (Number(b.seeders) || 0) - (Number(a.seeders) || 0) // then best seeded
        })
        return nyaa
    }

    signal closed()
    // Arc 19: a consume-originated pick hands its exact identity back to MangaSeries;
    // user dismissal cancels only the auto-open intent, never the native acquisition.
    signal consumeReady(string volumeId, int intentGeneration)
    // Set while the page wants to play a volume straight out of its torrent: every release that allows it
    // gets a play button beside the download arrow, gold when it has the seeders to keep up.
    // `tries` is Smart Pick's list, this release first; empty when the reader chose it.
    property bool liveAvailable: false
    property int liveSeeders: 5
    signal streamRequested(string volumeId, string infoHash, string release, var tries)

    // Smart Pick: asked to read a volume, open the best release without asking, and the next best when
    // that one fails. A press on any row takes over.
    property int seriesVolumes: 0
    property url settingsLocation: Qt.resolvedUrl("../player.ini")
    property bool smartPick: true
    property bool colour: false
    property bool smartArmed: false
    property var smartQueue: []
    readonly property string smartPlayQuality: smartPick ? "on" : "off"      // SmartPickToggle's contract
    Settings { id: pickSettings; location: sheet.settingsLocation; category: "tankoban" }
    Component.onCompleted: {
        smartPick = String(pickSettings.value("smartPick", "true")) !== "false"
        colour = String(pickSettings.value("colour", "false")) === "true"
        misnumbered = String(pickSettings.value("misnumbered", "")).split(" ").filter(h => h.length)
    }
    function setSmartPickEnabled(enabled) { smartPick = enabled; pickSettings.setValue("smartPick", enabled) }
    function setColour(enabled) { colour = enabled; pickSettings.setValue("colour", enabled) }
    // Packs caught numbering their volumes another way. Kept, or the same one would be back tomorrow;
    // the reader choosing one by hand clears it.
    property var misnumbered: []
    function setMisnumbered(hash, wrong) {
        const rest = misnumbered.filter(h => h !== hash)
        if (!wrong && rest.length === misnumbered.length) return
        misnumbered = wrong ? rest.concat([hash]).slice(-60) : rest
        pickSettings.setValue("misnumbered", misnumbered.join(" "))
    }
    function _smartStart() {
        if (!smartArmed || livePhase.length || choosing) return
        const wish = { colour: colour, seriesVolumes: seriesVolumes, streaming: liveAvailable }
        const fit = rows.filter(row => misnumbered.indexOf(String(row.infoHash).toLowerCase()) < 0)
        let picks = MangaSmartPick.pick(fit, wish)
        const live = liveAvailable && picks.length > 0
        if (!live && liveAvailable) picks = MangaSmartPick.pick(fit, Object.assign(wish, { streaming: false }))
        if (!picks.length) return
        smartArmed = false
        if (live) { playLive(picks[0].row, picks); return }
        smartQueue = picks.slice(1)
        pickNyaa(picks[0].row, true)
    }
    function _smartNext() {
        if (!smartQueue.length) return false
        const next = smartQueue[0].row
        smartQueue = smartQueue.slice(1)
        pickNyaa(next, true)
        return true
    }
    function canPlayLive(release) {
        if (!sheet.liveAvailable || sheet.isBatch || context.seriesMode || sheet.narrowPortrait || !release || release.enabled === false) return false
        return MangaSmartPick.streams(release)
    }
    function playsLiveFirst(release) {
        return sheet.canPlayLive(release) && Number(release.seeders || 0) >= sheet.liveSeeders
    }
    function playLive(release, tries) {
        const hash = String((release && release.infoHash) || "")
        if (!sheet.sourcesEnabled || !hash || !sheet.canPlayLive(release)) return
        const volumeId = String(context.volumeId)
        if (livePhase === "live") cancelPick()
        if (!tries) setMisnumbered(hash.toLowerCase(), false)
        hide(false)
        streamRequested(volumeId, hash, String(release.releaseTitle || ""), tries || [])
    }
    // A finished pick opens from its row (the series page opens the volume).
    signal openRequested(string volumeId)
    signal consumeAbandoned(string volumeId, int intentGeneration)


    visible: sheet.open || sheet.opacity > 0.01
    opacity: sheet.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 180 } }

    Theme { id: theme }

    // ── state contract ───────────────────────────────────────────────────────
    function buildIdentityLine() {
        var parts = []
        if (context.seriesTitle) parts.push(String(context.seriesTitle))
        if (context.volumeNumber !== undefined && String(context.volumeNumber).length)
            parts.push("Vol. " + context.volumeNumber)
        if (context.coverage) parts.push(String(context.coverage))
        return parts.join("      ·      ")
    }
    function titleText() {
        // A batch names the COUNT, never a span — the volumes it covers can be
        // non-contiguous (owned ones are skipped), so "Volumes 35–44" would be a
        // lie the moment he already owns 38. Each row's own coverage chips say
        // what that source contains.
        if (sheet.isBatch) return sheet.batchIds.length + " volumes"
        if (context.volumeTitle && String(context.volumeTitle).length) return String(context.volumeTitle)
        if (context.volumeNumber !== undefined && String(context.volumeNumber).length)
            return "Vol. " + context.volumeNumber
        return "Sources"
    }

    function show(contextObject) {
        contextGeneration++
        var w = sheet.Window.window
        sheet.focusReturnItem = w ? w.activeFocusItem : null
        context = contextObject
        open = true
        smartQueue = []
        smartArmed = smartPick && String(context.intent || "") === "consume" && !isBatch
            && context.seriesMode !== true && context.smart !== false
        Qt.callLater(function() {
            if (!sheet.open) return
            if (sheet.tvMode) sourcesBack.focusControl(Qt.PopupFocusReason)
            else sourcesBack.forceActiveFocus(Qt.PopupFocusReason)
        })
        requestSources()
        // Left earlier with the question still open: ask it again.
        var waiting = (sheet.isBatch ? sheet.batchIds.map(String) : [String(context.volumeId || "")])
            .filter(function(id) { return id.length && sheet._status(id).state === "choosing" })
        if (waiting.length) {
            smartArmed = false
            pickedHash = String(_status(waiting[0]).infoHash || "")
            liveIds = waiting
            livePhase = "live"
            _refreshLive()
        }
    }

    function requestSources() {
        waitingForExplicitSearch = false
        rows = []
        loading = true; complete = false; failureText = ""
        if (!sourcesEnabled) {
            loading = false; complete = true
            return
        }
        var s = sheet.serviceObject
        if (!s) return
        // Series mode (Slice 4): no volumeId — a volume-agnostic search keyed by
        // the caller's own opaque id (context.volumeId doubles as that key so the
        // stale-handle guards in applySources/applyFailure need no new branch).
        if (context.seriesMode === true) {
            if (context.volumeId && context.seriesTitle)
                s.searchSeriesSources(context.volumeId, context.seriesTitle, context.seriesAliases || [])
        } else if (context.volumeId) {
            s.searchSources(context.volumeId)
        }
    }

    function activateTankorent() {
        const store = sheet.extensionsObject
        if (!store || sheet.installingTankorent) return
        failureText = ""
        if (sheet.sourcesEnabled) {
            requestSources()
        } else if (!sheet.tankorentEntry) {
            installGeneration = contextGeneration
            installingTankorent = true
            store.install(tankorentUrl)
        } else if (!sheet.tankorentEntry.enabled) {
            store.setEnabled(tankorentId, true)
            if (!sheet.tankorentEntry.enabled)
                failureText = qsTr("Portus could not be enabled.")
        } else if (!store.setTankorentNyaaSelected(true)) {
            failureText = qsTr("Nyaa could not be enabled.")
        }
    }

    Connections {
        target: sheet.extensionsObject
        ignoreUnknownSignals: true
        function onInstallFinished(id, name) {
            if (id !== sheet.tankorentId || !sheet.installingTankorent) return
            sheet.installingTankorent = false
            if (!sheet.open || !sheet.sourcesEnabled) return
            if (sheet.installGeneration === sheet.contextGeneration)
                sheet.requestSources()
            else
                sheet.waitingForExplicitSearch = true
        }
        function onInstallFailed(url, reason) {
            if (url !== sheet.tankorentUrl || !sheet.installingTankorent) return
            sheet.installingTankorent = false
            if (sheet.open && sheet.installGeneration === sheet.contextGeneration)
                sheet.failureText = reason
        }
    }
    function hide(userInitiated) {
        var abandonConsume = userInitiated === true && String(context.intent || "") === "consume"
        var volumeId = String(context.volumeId || "")
        var generation = Number(context.intentGeneration || 0)
        open = false
        smartArmed = false; smartQueue = []
        rows = []
        loading = false; complete = false; failureText = ""
        _resetLive()
        closed()
        var target = sheet.focusReturnItem
        sheet.focusReturnItem = null
        if (target) Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
        if (abandonConsume && volumeId.length) consumeAbandoned(volumeId, generation)
    }

    function _resetLive() {
        liveIds = []; liveProgress = ({})
        livePhase = ""; liveFraction = -1; liveActivity = ""; liveStalled = false
        pickedHash = ""
        choosingId = ""; choosingFiles = []
        _liveCloseTimer.stop()
        _liveFailTimer.stop()
        _liveStallTimer.stop()
    }

    function _status(vid) {
        var s = sheet.serviceObject
        return (s && s.statusOf && s.statusOf(vid)) || { state: "none" }
    }

    function _stillRunning(vid) {
        var state = _status(vid).state
        return state === "resolving" || state === "choosing" || state === "downloading"
            || state === "ingesting" || state === "packing"
    }

    function _failLive(reason) {
        if (livePhase === "failed") return // Later batch ticks must not postpone the unlock.
        if (_smartNext()) return
        livePhase = "failed"
        choosingId = ""; choosingFiles = []
        _liveCloseTimer.stop()
        _liveStallTimer.stop()
        var detail = String(reason || "").trim().replace(/[.!?]+$/, "") || qsTr("The download failed")
        toast(qsTr("Couldn't get it from that source - %1. Pick another one.").arg(detail), true)
        _liveFailTimer.restart()
    }

    // The service owns the phase; progress ticks supply the aggregate byte count.
    function _refreshLive(progressChanged) {
        if (livePhase !== "live" && livePhase !== "done") return
        var done = 0, total = 0, allReady = true
        var waitingId = "", waitingFiles = []
        var resolving = false, downloading = false, packing = false, ingesting = false
        for (var i = 0; i < liveIds.length; i++) {
            var vid = liveIds[i]
            var status = _status(vid)
            var st = status.state
            if (st === "failed" || !st || st === "none") {
                _failLive(status.reason || (st !== "failed" ? qsTr("The download stopped") : ""))
                return
            }
            allReady = allReady && st === "ready"
            if (st === "choosing" && !waitingId.length) {
                waitingId = vid
                waitingFiles = status.files || []
            }
            resolving = resolving || st === "resolving"
            downloading = downloading || st === "downloading"
            packing = packing || st === "packing"
            ingesting = ingesting || st === "ingesting"
            var p = liveProgress[vid]
            if (p && Number(p.total) > 0) {
                done += Number(p.done) || 0
                total += Number(p.total)
            }
        }
        // Keep the same list while one question is open, so it doesn't lose its place.
        if (waitingId !== choosingId) {
            choosingFiles = waitingFiles
            choosingId = waitingId
            if (waitingId.length) Qt.callLater(function() {
                if (sheet.open && sheet.choosing) filePicker.forceActiveFocus(Qt.PopupFocusReason)
            })
        }
        if (allReady) {
            if (livePhase !== "done") {
                livePhase = "done"
                _liveStallTimer.stop()
                // Reading intent: the ✓ beat, then the reader. A plain download
                // stays here so the row can Open or Delete it.
                if (String(context.intent || "") === "consume") _liveCloseTimer.restart()
            }
            return
        }
        if (livePhase === "done") {
            _liveCloseTimer.stop()
            livePhase = "live"
        }
        liveActivity = waitingId.length ? "choosing" : packing ? "packing" : resolving ? "resolving" : ingesting ? "ingesting" : "downloading"
        liveFraction = total > 0 ? Math.max(0, Math.min(1, done / total)) : -1
        if (!resolving && !downloading) {
            _liveStallTimer.stop()
            liveStalled = false
        } else if (progressChanged || (!_liveStallTimer.running && !liveStalled)) {
            liveStalled = false
            _liveStallTimer.restart()
        }
    }

    // The status line under the picked release: phase word first, % once bytes move.
    function statusText() {
        if (livePhase === "done")
            return String(context.intent || "") === "consume"
                ? "Ready — opening reader" : "Done — added to your shelf"
        if (livePhase === "failed") return "Failed — pick another source"
        if (liveStalled) return qsTr("No peers yet - try another source")
        if (liveActivity === "choosing") return qsTr("Pick the file for this volume")
        if (liveActivity === "packing") return "Building from chapters…"
        if (liveActivity === "resolving") return "Resolving torrent…"
        if (liveActivity === "ingesting") return "Adding to library…"
        return liveFraction >= 0 ? ("Downloading · " + Math.round(liveFraction * 100) + "%")
                                 : "Downloading…"
    }

    function toast(message, isError) {
        toastText.text = message
        toastError = isError === true
        toastVisible = true
        _toastTimer.restart()
    }

    function startLive(switchedTitle) {
        if (_startFailure || !liveIds.length) {
            _failLive(_startFailure || qsTr("The download could not be started"))
            return
        }
        livePhase = "live"
        _refreshLive()
        if (livePhase === "failed") return
        if (switchedTitle) {
            toast(qsTr("Switched to %1").arg(switchedTitle), false)
        } else if (liveIds.length === 1) {
            var n = (context.volumeNumber !== undefined && String(context.volumeNumber).length)
                    ? String(context.volumeNumber) : ""
            var consuming = String(context.intent || "") === "consume"
            toast(n.length
                  ? ("Vol. " + n + (consuming ? " is downloading — it will open when ready"
                                                   : " is downloading — follow it on the volume shelf"))
                  : (consuming ? "Downloading — it will open when ready"
                               : "Downloading — follow it on the volume shelf"), false)
        } else {
            toast(liveIds.length + " volumes are downloading — follow the shelf", false)
        }
    }

    // Row actions on the picked release. Detach before acting: native cancel and
    // remove emit `removed` synchronously, which must not start a failure beat.
    function cancelPick() {
        var s = sheet.serviceObject
        var ids = liveIds.slice()
        _resetLive()
        for (var i = 0; s && i < ids.length; i++) s.cancel(ids[i])
    }
    function deletePick() {
        var s = sheet.serviceObject
        var ids = liveIds.slice()
        _resetLive()
        var failed = 0
        for (var i = 0; s && i < ids.length; i++) {
            var result = s.remove(ids[i])
            if (result && result.success === false) failed++
        }
        if (failed) toast(qsTr("Couldn't delete it. Check storage."), true)
    }
    function choosingTitle() {
        var at = sheet.isBatch ? sheet.batchIds.map(String).indexOf(sheet.choosingId) : -1
        var number = at >= 0 ? sheet.batchNumbers[at] : context.volumeNumber
        return number !== undefined && String(number).length
            ? qsTr("Which file is Vol. %1?").arg(number) : qsTr("Which file is this volume?")
    }
    function chooseVolumeFile(fileIndex) {
        var s = sheet.serviceObject
        if (s && sheet.choosing) s.chooseVolumeFile(sheet.choosingId, fileIndex)
    }
    // None of them is it: drop this volume only, and bring the releases back.
    function declineFiles() {
        var s = sheet.serviceObject
        var id = sheet.choosingId
        var rest = liveIds.filter(function(other) { return String(other) !== id })
        if (rest.length) {
            liveIds = rest
            if (s) s.cancel(id)
            _refreshLive()
        } else cancelPick()
    }
    function openPick() {
        if (livePhase !== "done" || !liveIds.length) return
        var id = String(liveIds[0])
        hide(false)
        openRequested(id)
    }

    function applySources(vid, results) {
        if (!sheet.open || !sheet.sourcesEnabled || String(vid) !== String(context.volumeId)) return
        // Nyaa-only (Slice 4): drop any weebcentral-kind card BEFORE it ever
        // reaches `rows` — the one enforcement point for "the picker is
        // nyaa-only", independent of what the native façade still emits.
        var nyaaOnly = []
        var all = results || []
        for (var i = 0; i < all.length; i++)
            if (String(all[i].kind) !== "weebcentral") nyaaOnly.push(all[i])
        // Filter HERE, so the count line, the empty state and the list all agree
        // — a single-volume pick is untouched and still sees the service's order.
        rows = sheet.isBatch ? sheet.rowsForBatch(nyaaOnly) : nyaaOnly
        loading = false; complete = true
        _smartStart()
    }
    function applyFailure(vid, reason) {
        if (String(vid) !== String(context.volumeId)) return
        loading = false; complete = true; failureText = String(reason)
    }

    // A chosen Nyaa release → native download, then the sheet goes LIVE on that
    // row (status disc + recede + toast) instead of vanishing. A pick that can't
    // isolate the volume reports why through the service's own `failed` reason —
    // no auto-fallback here.
    function pickNyaa(modelData, smart) {
        if (smart !== true) { smartArmed = false; smartQueue = [] }
        if (!sheet.sourcesEnabled || !modelData || modelData.enabled === false) return
        var hash = String(modelData.infoHash || "")
        if (!hash || hash === pickedHash) return
        var s = sheet.serviceObject
        // Detach before cancelling: native cancel emits removed synchronously. That
        // signal must not start a failure beat for the pick we're replacing.
        var previousIds = livePhase ? liveIds : liveIds.filter(_stillRunning)
        _resetLive()
        pickedHash = hash
        if (!s) { _failLive(qsTr("The download service is unavailable")); return }
        for (var i = 0; i < previousIds.length; i++) s.cancel(previousIds[i])
        liveIds = sheet.isBatch ? sheet.batchIds.map(String) : [String(context.volumeId)]
        _startFailure = ""
        _startingPick = true
        if (sheet.isBatch) {
            // A batch acquires every volume from the ONE chosen torrent. The
            // transport is already multi-intent (one Job per infoHash holding an
            // Intent per volume, file priorities unioned), so this is N intents on
            // one download, not N downloads.
            s.downloadNyaaBatch(sheet.batchIds, hash)
        } else {
            s.downloadNyaa(context.volumeId, hash)
        }
        _startingPick = false
        startLive(previousIds.length > 0 ? String(modelData.releaseTitle || hash) : "")
    }
    // pickWeeb() (the WeebCentral compile-from-chapters kick) was REMOVED in
    // catalogue-independence Slice 4, 2026-08-20 — the picker is nyaa-only.
    // MangaTankobanService::compileWeebCentral stays in-tree, unreferenced by
    // any QML/route (unplug, not delete).

    // ── display helpers ──────────────────────────────────────────────────────
    function fmtSize(bytes) {
        var n = Number(bytes) || 0
        if (n <= 0) return ""
        var mb = n / 1048576
        if (mb >= 1024) return (mb / 1024).toFixed(1) + " GB"
        return (mb >= 100 ? mb.toFixed(0) : mb.toFixed(1)) + " MB"
    }
    // MATCH confidence, NOT uploader identity. Everything reaching this sheet already passed
    // the native strong-series + volume-coverage match (genuine non-matches are dropped
    // upstream, MangaNyaaSource.cpp:306), so nothing shown here is a "weak match". A
    // single-volume release is the tightest possible fit; a trusted uploader confirms it;
    // anything else is a batch that still COVERS the target volume -- a solid POSSIBLE, never
    // WEAK. Uploader trust is a bonus (the TRUSTED evidence chip), never a demotion.
    function isTightMatch(row) {
        return row && (row.indexed === true || row.standalone === true || Number(row.tier) === 1)
    }
    function confidenceColor(row) {
        return sheet.isTightMatch(row) ? theme.gold : "#8ea3c0"   // gold = tight match; blue-grey = covering batch
    }
    function confidenceLabel(row) {
        return sheet.isTightMatch(row) ? "STRONG" : "POSSIBLE"
    }
    // Evidence chips EXPLAIN coverage; they never claim the spreads inside are intact.
    function evidenceChips(modelData, packVolumeRange) {
        var out = []
        if (!modelData) return out
        if (modelData.digital) out.push("DIGITAL")
        if (modelData.indexed) {
            var count = (modelData.verifiedVolumeIds || []).length
            out.push(count > 1 ? qsTr("%1 VERIFIED VOLUMES").arg(count) : qsTr("VERIFIED VOLUME"))
        } else if (modelData.standalone) {
            out.push("SINGLE VOLUME")
        } else if (modelData.coverageLo && modelData.coverageHi && !(packVolumeRange
                   && Number(modelData.coverageLo) === packVolumeRange[0]
                   && Number(modelData.coverageHi) === packVolumeRange[1])) {
            out.push("VOLS " + modelData.coverageLo + "–" + modelData.coverageHi)
        }
        if (Number(modelData.tier) < 99) out.push("TRUSTED")
        return out
    }

    // ── facade signals: guarded by the live volume id (stale handles ignored) ──
    Connections {
        target: sheet.serviceObject
        ignoreUnknownSignals: true
        function onSourcesReady(vid, results) { sheet.applySources(vid, results) }
        function onSourcesFailed(vid, reason) {
            if (sheet.open && sheet.sourcesEnabled) sheet.applyFailure(vid, reason)
        }
        function onFailed(vid, reason) {
            if (sheet.liveIds.indexOf(String(vid)) < 0) return
            if (sheet._startingPick) {
                // A synchronous refusal can mean the volume was already running
                // elsewhere. Do not adopt that job or cancel it on the next pick.
                sheet.liveIds = sheet.liveIds.filter(function(id) { return id !== String(vid) })
                if (!sheet._startFailure) sheet._startFailure = reason || qsTr("The download could not be started")
            } else if (sheet.livePhase === "live" || sheet.livePhase === "done") {
                sheet._failLive(reason)
            }
        }
        function onProgress(vid, done, total) {
            if (sheet.liveIds.indexOf(String(vid)) < 0 || (!sheet._startingPick && sheet.livePhase !== "live")) return
            var old = sheet.liveProgress[vid]
            var changed = old ? old.done !== done || old.total !== total : done !== 0 || total !== 0
            if (changed) {
                var out = {}
                for (var k in sheet.liveProgress) out[k] = sheet.liveProgress[k]
                out[String(vid)] = { "done": done, "total": total }
                sheet.liveProgress = out
            }
            sheet._refreshLive(changed)
        }
        function onFinished(vid) { if (sheet.liveIds.indexOf(String(vid)) >= 0) sheet._refreshLive() }
        function onRemoved(vid) { if (sheet.liveIds.indexOf(String(vid)) >= 0) sheet._refreshLive() }
    }

    // The ✓ beat before the sheet closes itself on a completed pick.
    Timer {
        id: _liveCloseTimer
        interval: 1400
        onTriggered: {
            if (sheet.livePhase !== "done") return
            var consume = String(sheet.context.intent || "") === "consume"
            var volumeId = String(sheet.context.volumeId || "")
            var generation = Number(sheet.context.intentGeneration || 0)
            sheet.hide(false)
            if (consume && volumeId.length) sheet.consumeReady(volumeId, generation)
        }
    }
    // The "!" beat before the rows come back for another pick.
    Timer {
        id: _liveFailTimer
        interval: 1600
        onTriggered: {
            // Native batches aren't transactions. Keep track of surviving jobs
            // so another pick can replace them even after the failure beat ends.
            var remaining = sheet.liveIds.filter(sheet._stillRunning)
            sheet._resetLive()
            sheet.liveIds = remaining
        }
    }
    Timer {
        id: _liveStallTimer
        interval: sheet.stallInterval
        onTriggered: {
            if (sheet.liveFraction <= 0 && sheet._smartNext()) return
            sheet.liveStalled = true
            sheet._refreshLive() // Recheck the service in case it has moved on to ingestion.
        }
    }
    Timer {
        id: _toastTimer
        interval: 3800
        onTriggered: sheet.toastVisible = false
    }

    // ── base: float over the wallpaper, not a flat void ──
    Rectangle { anchors.fill: parent; color: "#000000" }
    ShaderEffectSource {
        anchors.fill: parent
        sourceItem: sheet.backdrop
        live: true; hideSource: false
        visible: sheet.backdrop !== null
        opacity: 0.5
    }
    MouseArea { anchors.fill: parent }   // absorb clicks from below

    // ── the status disc that replaces a picked row's gold ↓ (approved mock). It
    // rides the sheet's aggregated live state: spinner while resolving, gold %
    // once bytes move, gold ✓ when every volume has landed, "!" on failure. ──
    component StatusDisc: Rectangle {
        width: sheet.downloadSize; height: width; radius: width / 2
        color: sheet.livePhase === "done" ? theme.gold : Qt.rgba(0.04, 0.045, 0.06, 0.92)
        border.width: sheet.livePhase === "done" ? 0 : 1
        border.color: Qt.rgba(0.94, 0.77, 0.29, 0.6)
        Canvas {
            id: discSpin
            anchors.centerIn: parent
            width: 26; height: 26
            visible: sheet.livePhase === "live" && sheet.liveFraction < 0
            rotation: 0
            RotationAnimation on rotation {
                from: 0; to: 360; duration: 1150
                loops: Animation.Infinite; running: discSpin.visible
            }
            onVisibleChanged: requestPaint()
            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                ctx.lineWidth = 2.4
                ctx.strokeStyle = "#f0c44a"
                ctx.beginPath()
                ctx.arc(13, 13, 10, 0, Math.PI * 0.75)
                ctx.stroke()
            }
        }
        Text {
            anchors.centerIn: parent
            visible: sheet.livePhase === "live" && sheet.liveFraction >= 0
            text: Math.round(sheet.liveFraction * 100) + "%"
            color: theme.gold; font.family: theme.ui; font.pixelSize: 13
            font.weight: Font.DemiBold
        }
        Text {
            anchors.centerIn: parent
            visible: sheet.livePhase === "done"
            text: "✓"; color: "#1a1306"
            font.family: theme.ui; font.pixelSize: 20; font.weight: Font.DemiBold
        }
        Text {
            anchors.centerIn: parent
            visible: sheet.livePhase === "failed"
            text: "!"; color: "#e6a3a3"
            font.family: theme.ui; font.pixelSize: 20; font.weight: Font.DemiBold
        }
    }

    // ── the toast: a brief confirmation that can wrap on narrow screens ──
    Rectangle {
        visible: sheet.toastVisible && sheet.open
        z: 40
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 34
        width: Math.min(parent.width - 24, toastText.implicitWidth + 44)
        height: Math.max(46, toastText.height + 20); radius: 12
        color: Qt.rgba(0.04, 0.045, 0.06, 0.95)
        border.width: 1
        border.color: sheet.toastError ? Qt.rgba(0.9, 0.4, 0.4, 0.55)
                                       : Qt.rgba(0.94, 0.77, 0.29, 0.55)
        Text {
            id: toastText
            objectName: "tankobanSourceToastText"
            anchors.centerIn: parent
            width: parent.width - 44
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            color: sheet.toastError ? "#e6a3a3" : theme.ink
            font.family: theme.ui; font.pixelSize: 13
        }
    }

    // ── volume key-art hero across the top, washing down ──
    Item {
        id: bannerStrip
        objectName: "tankobanSourcesBanner"
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        height: sheet.bannerHeight
        Image {
            anchors.fill: parent
            source: sheet.context.cover ? sheet.context.cover : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            visible: source != ""
            opacity: status === Image.Ready ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.25) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.5) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.92) }
            }
        }
    }
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: bannerStrip.bottom; anchors.bottom: parent.bottom
        color: Qt.rgba(0, 0, 0, 0.9)
    }

    BackAction {
        id: sourcesBack
        // World-namespaced automation reach (catalogue-independence Slice 4,
        // 2026-08-20): the Lanista smoke scenario needs to dismiss the picker
        // without knowing pixel coordinates. Mirrors tankobanReadingRoomBack.
        objectName: "tankobanSourcesBack"
        x: sheet.bannerInset; y: sheet.compactHeight ? 12 : 30; z: 20
        onTriggered: sheet.hide(true)
    }

    // ── title block + volume identity rail, pinned to the bottom of the banner ──
    Column {
        objectName: "tankobanSourcesTitleBlock"
        anchors.left: parent.left; anchors.right: parent.right
        // Keep the full-size TV title in its own lane, clear of the Back focus ring.
        anchors.leftMargin: sheet.compactHeight || sheet.tvMode
            ? sourcesBack.x + sourcesBack.width + 16 : sheet.bannerInset
        anchors.rightMargin: sheet.bannerInset
        anchors.top: parent.top
        anchors.topMargin: sheet.compactHeight ? Math.max(sourcesBack.y, bannerStrip.height - height - 12)
            : bannerStrip.height - height - 26
        spacing: sheet.compactHeight ? 4 : 12
        Text {
            width: parent.width
            text: "SOURCES · TANKOBAN VOLUME"
            color: theme.gold; font.family: theme.ui; font.pixelSize: 12
            font.letterSpacing: 4; elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: sheet.titleText()
            color: theme.ink; font.family: theme.display
            font.pixelSize: sheet.compactHeight ? 34 : 56; font.weight: Font.DemiBold
            maximumLineCount: 1; elide: Text.ElideRight
            style: Text.Raised; styleColor: Qt.rgba(0, 0, 0, 0.35)
        }
        Text {
            width: parent.width
            visible: sheet.identityLine.length > 0
            text: sheet.identityLine
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
            font.letterSpacing: 1; elide: Text.ElideRight
        }
        // Slice D (mock .hsyn): this volume's own synopsis when the enricher accepted one,
        // else the honest italic empty state — a per-volume synopsis is mostly absent today,
        // so the empty state is the common case, matching the mock.
        Text {
            id: heroSynopsis
            objectName: "tankobanSourcesSynopsis"
            width: parent.width
            readonly property bool hasSynopsis: String(sheet.context.synopsis || "").length > 0
            text: heroSynopsis.hasSynopsis
                ? String(sheet.context.synopsis)
                : "No synopsis for this volume yet."
            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
            font.italic: !heroSynopsis.hasSynopsis
            wrapMode: Text.WordWrap; maximumLineCount: sheet.compactHeight ? 1 : 4; elide: Text.ElideRight
        }
    }

    // ── the glass table: ranked Nyaa rows, nyaa-only (Slice 4) ──
    Glass {
        id: table
        backdrop: sheet.backdrop
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: sheet.cardInset; anchors.rightMargin: sheet.cardInset
        anchors.top: bannerStrip.bottom; anchors.topMargin: sheet.compactHeight ? 10 : 20
        anchors.bottom: parent.bottom; anchors.bottomMargin: sheet.compactHeight ? 12 : 26
        radius: 18
        track: 0

        Item {
            id: tableHead
            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
            height: sheet.compactHeight ? 44 : 52
            visible: sheet.rows.length > 0 && !sheet.choosing
            Text {
                anchors.left: parent.left; anchors.leftMargin: sheet.headerInset
                anchors.verticalCenter: parent.verticalCenter
                text: sheet.rows.length + (sheet.rows.length === 1 ? " source" : " sources")
                      + (sheet.loading ? "   ·   still searching…" : "")
                color: theme.ink; font.family: theme.display; font.pixelSize: 16; font.weight: Font.DemiBold
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: sheet.headerInset
                anchors.verticalCenter: parent.verticalCenter
                text: "Nyaa"
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12; font.letterSpacing: 1
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.edge }
        }

        SourceRow {
            id: columnHead
            objectName: "tankobanSourcesColumns"
            headings: true
            bookSource: true
            visible: !sheet.narrowPortrait && tableHead.visible
            anchors.top: tableHead.bottom
            anchors.left: parent.left; anchors.right: parent.right
        }

        Loader {
            readonly property bool setupRequired: !sheet.sourcesEnabled || sheet.installingTankorent
            visible: !sheet.choosing
            anchors.centerIn: parent
            width: setupRequired ? Math.min(452, Math.max(0, parent.width - 24))
                                 : Math.max(0, parent.width - 80)
            active: sheet.rows.length === 0
            sourceComponent: setupRequired ? setupOffer : searchStatus
        }

        Component {
            id: setupOffer
            EssentialInstallCard {
                objectName: "tankobanSourcesInstallCard"
                showSurface: false
                addonId: sheet.tankorentId
                addonName: "Portus"
                description: qsTr("Find manga volumes from Nyaa.")
                errorText: sheet.failureText
                primaryText: sheet.installingTankorent ? qsTr("Installing…")
                           : !sheet.tankorentEntry ? qsTr("Install")
                           : !sheet.tankorentEntry.enabled ? qsTr("Enable")
                           : qsTr("Enable Nyaa")
                primaryEnabled: !sheet.installingTankorent
                primaryObjectName: "tankobanSourcesExtensionsAction"
                primaryLabelObjectName: "tankobanSourcesExtensionsLabel"
                secondaryObjectName: "tankobanSourcesCancel"
                onAccepted: sheet.activateTankorent()
                onDismissed: sheet.hide(true)
            }
        }

        Component {
            id: searchStatus
            SourceExtensionPrompt {
                namePrefix: "tankobanSources"
                message: sheet.failureText.length ? sheet.failureText
                       : sheet.waitingForExplicitSearch ? qsTr("Portus is ready.")
                       : sheet.loading ? qsTr("Searching Nyaa releases…")
                       : qsTr("No releases matched this volume yet.")
                messageColor: sheet.failureText.length > 0 ? "#e6a3a3" : theme.inkDim
                actionVisible: sheet.waitingForExplicitSearch
                actionLabel: qsTr("Search Nyaa")
                onOpenExtensionsRequested: sheet.activateTankorent()
            }
        }

        // The torrent doesn't say which file is this volume, so ask (comics' own picker).
        ComicTorrentArchivePicker {
            id: filePicker
            objectName: "tankobanVolumeFilePicker"
            anchors.fill: parent
            visible: sheet.choosing
            enabled: visible
            files: sheet.choosingFiles
            title: sheet.choosingTitle()
            declineAvailable: true
            onArchiveChosen: (fileIndex) => sheet.chooseVolumeFile(fileIndex)
            onDeclined: sheet.declineFiles()
        }

        ListView {
            id: list
            // `count` behind qml-get answers "did the search return anything" without pixels.
            objectName: "tankobanSourcesList"
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: sheet.narrowPortrait ? tableHead.bottom : columnHead.bottom
            anchors.bottom: parent.bottom
            anchors.topMargin: 4; anchors.bottomMargin: 8
            clip: true
            visible: sheet.rows.length > 0 && !sheet.choosing
            model: sheet.rows
            boundsBehavior: Flickable.StopAtBounds
            focusPolicy: sheet.rows.length > 0 ? Qt.TabFocus : Qt.NoFocus
            keyNavigationEnabled: !sheet.tvMode && interactive
            Keys.onPressed: (event) => sourceKeys.handle(event)
            KeyboardCollectionController {
                id: sourceKeys; view: list; orientation: "vertical"; count: sheet.rows.length
                onActivated: (index) => {
                    const release = sheet.rows[index]
                    if (sheet.playsLiveFirst(release)) sheet.playLive(release)
                    else sheet.pickNyaa(release)
                }
            }
            ScrollBar.vertical: HouseScrollBar { flick: list }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                // Index-keyed so a driver can press a specific release ("the first one") without
                // knowing its hash; the row's own modelData (infoHash, releaseTitle, enabled,
                // seeders, coverage) is then readable off this same name via qml-get.
                objectName: "tankobanSourceRow_" + row.index
                width: ListView.view.width
                readonly property bool rowEnabled: row.modelData ? (row.modelData.enabled !== false) : false
                // The row THIS sheet started a download from. While a pick is live
                // the chosen row carries the status disc and the others recede.
                readonly property bool isPickRow: sheet.pickedHash.length > 0 && row.modelData
                    && String(row.modelData.infoHash || "") === sheet.pickedHash
                readonly property bool carriesDisc: row.isPickRow && sheet.livePhase.length > 0
                readonly property bool dimmed: sheet.livePhase.length > 0 && !row.carriesDisc
                height: sheet.narrowPortrait
                    ? Math.max(150, phoneAction.visible ? sourceText.implicitHeight + 12 : 0)
                    : wideRow.implicitHeight
                opacity: row.dimmed ? 0.7 : 1
                Behavior on opacity { NumberAnimation { duration: 180 } }

                readonly property bool pickDone: row.isPickRow && sheet.livePhase === "done"
                readonly property bool pickRunning: row.isPickRow && sheet.livePhase === "live"
                property bool deleteArmed: false
                function pick() {
                    if (row.pickDone) { sheet.openPick(); return }
                    if (!row.rowEnabled || row.isPickRow) return
                    list.currentIndex = row.index
                    list.forceActiveFocus(Qt.MouseFocusReason)
                    sheet.pickNyaa(row.modelData)
                }

                Loader {
                    id: wideRow
                    width: parent.width
                    active: !sheet.narrowPortrait
                    sourceComponent: SourceRow {
                        objectName: "tankobanWideSource_" + row.index
                        bookSource: true
                        rowIndex: row.index
                        source: ({
                            release: row.modelData.releaseTitle,
                            addonName: row.modelData.uploader || row.modelData.sourceName,
                            site: "Nyaa",
                            format: row.modelData.format,
                            filePath: row.modelData.filePath,
                            language: row.modelData.language,
                            languages: row.modelData.languages,
                            // Native Nyaa manga lookup: English-translated literature (3_1).
                            languageFallback: "en",
                            coverageLo: row.modelData.coverageLo,
                            coverageHi: row.modelData.coverageHi,
                            sizeText: sheet.fmtSize(row.modelData.sizeBytes),
                            seeders: Number(row.modelData.seeders || 0)
                        })
                        metaDetails: [sheet.confidenceLabel(row.modelData)].concat(
                            sheet.evidenceChips(row.modelData, bookVolumeRange))
                        note: row.carriesDisc ? sheet.statusText() : ""
                        keyboardSelected: list.activeFocus && list.currentIndex === row.index
                        activationEnabled: row.rowEnabled && (!row.isPickRow || row.pickDone)
                        copyAvailable: false
                        primaryObjectName: "tankobanSourceDownload_" + row.index
                        primaryIcon: row.pickDone ? "play" : "arrowDown"
                        primaryLabel: row.pickDone ? qsTr("Open") : qsTr("Download")
                        primaryReplacement: row.carriesDisc && !row.pickDone ? wideStatusDisc : null
                        cancelAvailable: row.pickRunning
                        deleteAvailable: row.pickDone
                        liveAvailable: !row.isPickRow && sheet.canPlayLive(row.modelData)
                        liveFirst: sheet.playsLiveFirst(row.modelData)
                        liveLabel: qsTr("Cinematic Reading")
                        onLiveRequested: sheet.playLive(row.modelData)
                        onActivated: row.pick()
                        onCancelRequested: sheet.cancelPick()
                        onDeleteRequested: sheet.deletePick()
                    }
                }
                Component {
                    id: wideStatusDisc
                    StatusDisc { width: 40 }
                }

                Rectangle {
                    visible: sheet.narrowPortrait
                    anchors.fill: parent
                    color: list.activeFocus && list.currentIndex === row.index
                        ? Qt.rgba(0.94, 0.77, 0.29, 0.08)
                        : ((rowMa.containsMouse && row.rowEnabled) ? Qt.rgba(1, 1, 1, 0.05) : "transparent")
                }

                // Existing phone composition.
                Item {
                    visible: sheet.narrowPortrait
                    anchors.fill: parent

                    Rectangle {
                        id: srcBadge
                        anchors.left: parent.left; anchors.leftMargin: sheet.narrowPortrait ? 14 : 26
                        anchors.verticalCenter: parent.verticalCenter
                        width: 54; height: 54; radius: 12
                        color: Qt.rgba(1, 1, 1, 0.05); border.width: 1; border.color: theme.edge
                        Text {
                            anchors.centerIn: parent
                            text: String((row.modelData && row.modelData.uploader) || "?").charAt(0).toUpperCase()
                            color: theme.ink; font.family: theme.display; font.pixelSize: 24; font.weight: Font.DemiBold
                        }
                    }

                    Column {
                        id: sourceText
                        anchors.left: srcBadge.right; anchors.leftMargin: sheet.narrowPortrait ? 14 : 24
                        anchors.right: pickBtn.left
                        // Make room for Cancel / Delete, which sits outside this item.
                        anchors.rightMargin: phoneAction.visible ? 10 + phoneAction.width + 12 : 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 7

                        Item {
                            id: sourceHeading
                            readonly property int gap: 12
                            readonly property bool stacked: phoneAction.visible
                                && providerName.width + gap + confidence.width > width
                            width: sourceText.width
                            height: Math.max(providerName.y + providerName.height, confidence.y + confidence.height)
                            Text {
                                id: providerName
                                width: phoneAction.visible ? Math.min(implicitWidth, sourceHeading.width) : implicitWidth
                                y: sourceHeading.stacked ? 0 : Math.max(0, (confidence.height - height) / 2)
                                text: (row.modelData && row.modelData.uploader) ? row.modelData.uploader : "Nyaa"
                                color: theme.ink; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                id: confidence
                                width: phoneAction.visible ? Math.min(implicitWidth, sourceHeading.width) : implicitWidth
                                x: sourceHeading.stacked ? 0 : providerName.width + sourceHeading.gap
                                y: sourceHeading.stacked ? providerName.height + 4 : Math.max(0, (providerName.height - height) / 2)
                                text: sheet.confidenceLabel(row.modelData || null)
                                color: sheet.confidenceColor(row.modelData || null)
                                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold; font.letterSpacing: 0.5
                                elide: Text.ElideRight
                            }
                        }
                        Text {
                            width: parent.width
                            text: (row.modelData && row.modelData.releaseTitle) ? row.modelData.releaseTitle : ""
                            color: theme.ink; font.family: theme.ui; font.pixelSize: 14; elide: Text.ElideRight
                        }
                        Flow {
                            objectName: "tankobanSourceEvidence"
                            width: sheet.narrowPortrait ? sourceText.width : undefined
                            spacing: 7
                            Repeater {
                                model: sheet.evidenceChips(row.modelData)
                                delegate: Rectangle {
                                    required property string modelData
                                    width: sheet.narrowPortrait ? Math.min(ev.implicitWidth + 16, sourceText.width)
                                                                : ev.implicitWidth + 16
                                    height: 20; radius: 6
                                    color: Qt.rgba(1, 1, 1, 0.05); border.width: 1; border.color: theme.edge
                                    Text {
                                        id: ev; anchors.centerIn: parent; text: parent.modelData
                                        width: sheet.narrowPortrait ? Math.max(0, parent.width - 16) : undefined
                                        elide: sheet.narrowPortrait ? Text.ElideRight : Text.ElideNone
                                        color: theme.inkDim; font.family: theme.ui; font.pixelSize: 10
                                        font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                    }
                                }
                            }
                        }
                        Text {
                            objectName: "tankobanSourceStatus"
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: {
                                if (row.carriesDisc) return sheet.statusText()
                                var p = []
                                var sz = sheet.fmtSize(row.modelData ? row.modelData.sizeBytes : 0)
                                if (sz.length) p.push(sz)
                                p.push("\u{1F464} " + (row.modelData ? Number(row.modelData.seeders || 0) : 0))
                                return p.join("   ·   ")
                            }
                            color: row.carriesDisc ? theme.gold : theme.inkDimmer
                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        id: pickBtn
                        // THE download button for a Nyaa release. Note the whole row is the
                        // click target (the MouseArea fills it); this name exists so a driver
                        // can assert the button is actually drawn and hit it precisely.
                        objectName: sheet.narrowPortrait ? "tankobanSourceDownload_" + row.index : ""
                        anchors.right: parent.right; anchors.rightMargin: sheet.narrowPortrait ? 14 : 30
                        anchors.verticalCenter: parent.verticalCenter
                        width: sheet.downloadSize; height: width; radius: width / 2; color: theme.gold
                        visible: !row.carriesDisc || row.pickDone
                        scale: rowMa.containsMouse ? 1.05 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Text {
                            anchors.centerIn: parent; text: row.pickDone ? "▸" : "↓"; color: "#1a1306"
                            font.pixelSize: 18; font.weight: Font.DemiBold
                        }
                    }
                    StatusDisc {
                        visible: row.carriesDisc && !row.pickDone
                        anchors.right: pickBtn.right
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                // The WeebCentral "Build from chapters" fallback row was REMOVED here
                // in catalogue-independence Slice 4, 2026-08-20 — the picker is
                // nyaa-only (applySources() also drops any weebcentral-kind card
                // before it ever reaches `rows`, so this delegate never sees one).

                MouseArea {
                    id: rowMa; anchors.fill: parent; hoverEnabled: true
                    visible: sheet.narrowPortrait
                    cursorShape: row.rowEnabled && (!row.isPickRow || row.pickDone) ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: row.pick()
                }
                // Phone: Cancel while the pick runs, Delete (asks once) when it's done.
                Rectangle {
                    id: phoneAction
                    objectName: "tankobanSourcePhoneAction_" + row.index
                    visible: sheet.narrowPortrait && (row.pickRunning || row.pickDone)
                    z: 2
                    anchors.right: parent.right; anchors.rightMargin: 14 + sheet.downloadSize + 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44; height: width; radius: width / 2
                    color: row.deleteArmed ? Qt.rgba(0.94, 0.77, 0.29, 0.18) : "transparent"
                    border.width: 1; border.color: row.deleteArmed ? theme.gold : theme.edge
                    MediaControlIcon {
                        anchors.centerIn: parent; width: 16; height: 16
                        symbol: row.pickDone ? "trash" : "cancel"
                        color: row.deleteArmed ? theme.gold : theme.inkDim
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (row.pickRunning) { sheet.cancelPick(); return }
                            if (!row.deleteArmed) { row.deleteArmed = true; phoneDisarm.restart(); return }
                            row.deleteArmed = false
                            sheet.deletePick()
                        }
                    }
                    Timer { id: phoneDisarm; interval: 3000; onTriggered: row.deleteArmed = false }
                    Accessible.role: Accessible.Button
                    Accessible.name: row.pickRunning ? qsTr("Cancel download")
                                     : row.deleteArmed ? qsTr("Tap again to delete") : qsTr("Delete download")
                }
            }
        }
        ScrollGlide { flick: list }
    }
}
