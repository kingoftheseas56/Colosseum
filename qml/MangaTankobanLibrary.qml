// Tankoban series volumes: shared glass-table flow, with existing reader and batch actions.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import "MangaVolumes.js" as Vol

Item {
    id: root
    property var vaultVolumeSources: ({})
    property bool vaultFilesAvailable: false
    signal vaultFilesRequested()
    objectName: "volumeShelf"
    // The reading room may host these same actions outside its scrolling body.
    property Item actionBarHost: null
    AdaptiveLayout {
        id: adaptive
        objectName: "mangaShelfLayout"
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
    }
    property bool touchInput: Qt.platform.os === "android"

    property string seriesId: ""
    property string seriesTitle: ""
    property var service: null
    readonly property var serviceObject: root.service
        ? root.service
        : ((typeof TankobanVolumes !== "undefined") ? TankobanVolumes : null)
    property var progress: null
    readonly property var progressObject: root.progress
        ? root.progress
        : ((typeof Progress !== "undefined") ? Progress : null)
    property var downloader: null
    readonly property var downloaderObject: root.downloader
        ? root.downloader
        : ((typeof Downloads !== "undefined") ? Downloads : null)
    // Vestigial (Slice 3, 2026-08-20): the WC thumb-scrape ladder this once gated is gone;
    // no live caller flips it false anymore. Kept only so a stale caller binding does not
    // hard-error; not read anywhere in this file.
    property bool coverFetchingEnabled: true

    readonly property bool showVolumes: root.volumeRows.length > 0
    property var _resume: null
    property var volumeRows: []           // what the shelf shows (the See downloaded filter applies)
    property var catalogueRows: []        // the series' whole volume catalogue
    // See downloaded: show only volumes downloaded in Tankoban volume mode. downloadedVolumeRows
    // are LocalDownloads rows ({id,label,art}); a downloaded volume the catalogue does not list
    // yet (offline, no refresh) still shows, built from its download record.
    property bool downloadedOnly: false
    property var downloadedVolumeRows: []
    onDownloadedOnlyChanged: root.volumeRows = root._shownRows()
    onDownloadedVolumeRowsChanged: if (root.downloadedOnly) root.volumeRows = root._shownRows()
    property var progressByVolume: ({})

    // Kept for the service and batch contracts. The flow owns the full canonical model;
    // legacy page groups are batch vocabulary only.
    readonly property int pageSize: 10
    readonly property var pagedRows: Vol.pageGroups(root.volumeRows, root.pageSize)
    property int activePage: 0
    readonly property var visibleRows: root.rowsOnPage(root.activePage)
    readonly property var activePageInfo:
        root.activePage >= 0 && root.activePage < root.pagedRows.length
            ? root.pagedRows[root.activePage] : null

    // Select-mode batch-download state (TB-002, 2026-07-30; header toggle greenlit
    // 2026-08-14). Untouched by the v2.3 pass — see the file header note.
    property bool selecting: false
    property bool _dragSelecting: false
    property var selectedNumbers: []

    // The flow's centring cursor (see file header note - upgraded from inert to live-visual
    // by the v2.3 pass).
    property var focusNumber: 1
    property string focusToken: "1"
    readonly property int visibleContinuumCount: root.width > 1500 ? 11 : (root.width > 1180 ? 9 : 7)
    readonly property int focusIndex: root.indexOfNumber(root.focusToken)
    property int _landedIndex: -1
    readonly property int autoLandIndex: root._landedIndex
    readonly property int autoLandNumber: root.currentNumber

    // `renderedCount` remains the canonical-model count for the established batch harness.
    // `liveVolumeTiles` is the real delegate count and proves the flow is virtualized.
    // `flowCurrentIndex` mirrors the ListView's own currentIndex.
    readonly property int renderedCount: root.volumeRows.length
    readonly property int liveVolumeTiles: volumeFlow.shortSeries ? volumeFlow.count : volumeFlow.liveCount
    readonly property int flowCurrentIndex: volumeFlow ? volumeFlow.currentIndex : -1

    // Arc 19: foreground Read intent is owned one level up by MangaSeries.
    // The library only mirrors the exact pending volume so the action bar can
    // tell a Read-adopted in-flight job from an ordinary background download.
    property string pendingReadVolumeId: ""

    implicitWidth: 640
    implicitHeight: 480

    signal batchRequested(var numbers, string label)
    signal readVolumeRequested(string volumeId)
    signal sourcesRequested(var context)

    Theme { id: theme }

    // ------------------------------------------------------------------
    // Native seams and canonical state (unchanged from the pre-arc baseline)
    // ------------------------------------------------------------------

    function refresh() {
        var s = root.serviceObject
        root.catalogueRows = s && s.volumesForSeries ? s.volumesForSeries(root.seriesId) : []
        root.volumeRows = root._shownRows()
    }

    function _shownRows() {
        var all = root.catalogueRows || []
        if (!root.downloadedOnly) return all
        var wanted = ({}), out = [], seen = ({})
        var dl = root.downloadedVolumeRows || []
        for (var i = 0; i < dl.length; i++) wanted[String(dl[i].id)] = dl[i]
        for (var j = 0; j < all.length; j++) {
            var id = String(all[j].id)
            if (wanted[id] !== undefined) { out.push(all[j]); seen[id] = true }
        }
        for (var k = 0; k < dl.length; k++) {
            var d = dl[k], did = String(d.id)
            if (seen[did]) continue
            var m = /(\d+(?:\.\d+)?)/.exec(String(d.label || ""))
            out.push({ id: did, seriesId: root.seriesId, number: m ? Number(m[1]) : 0,
                       title: String(d.label || ""), cover: String(d.art || ""),
                       chapterCount: 0, state: "ready" })
        }
        out.sort(function(a, b) { return Number(a.number) - Number(b.number) })
        return out
    }

    function refreshResume() {
        var p = root.progressObject
        var saved = p && root.seriesId.length ? (p.get("tankoban", root.seriesId) || ({})) : ({})
        // ProgressStore records the entry with a nested resume payload. Keep
        // legacy flattened records readable, but never invent a volume from a
        // mismatched or absent saved identity.
        if (saved.id && String(saved.id) !== root.seriesId) {
            root._resume = null
            return
        }
        var state = saved.resume || saved
        root._resume = String((state || ({})).chapterId || "").length ? state : null
    }

    readonly property string continueVolumeId:
        (root._resume && root._resume.chapterId) ? String(root._resume.chapterId) : ""
    readonly property int continuePage:
        (root._resume && root._resume.page) ? Number(root._resume.page) : 0
    readonly property int continueMax:
        (root._resume && root._resume.max) ? Number(root._resume.max) : 0
    readonly property real continueFraction:
        root.continueMax > 0 ? Math.max(0, Math.min(1, root.continuePage / root.continueMax)) : 0

    readonly property int ownedCount: {
        var total = 0
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].state) === "ready" || root.localSourceFor(rows[i])) total++
        return total
    }

    readonly property int currentNumber: {
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].id) === root.continueVolumeId)
                return Number(rows[i].number) || 0
        return 0
    }

    readonly property var unavailableNumbers: {
        var out = {}
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++) {
            var n = Number(rows[i].number)
            if (!isFinite(n)) continue
            var live = root.progressByVolume[String(rows[i].id)]
            var state = live ? String(live.state || "downloading") : String(rows[i].state || "none")
            if (state === "ready" || root._inFlight(state) || root.localSourceFor(rows[i])) out[n] = true
        }
        return out
    }

    readonly property var nextBatch: Vol.nextBatch(root.volumeRows,
                                                    root.unavailableNumbers,
                                                    root.currentNumber,
                                                    root.pageSize)
    readonly property var activePageUnowned:
        root.activePageInfo ? root.unownedIn(root.activePageInfo.volumes) : []

    function rowsOnPage(index) {
        var pages = root.pagedRows || []
        return index >= 0 && index < pages.length ? pages[index].volumes : []
    }

    function pageIndexOf(number) {
        var n = Number(number)
        for (var i = 0; i < root.pagedRows.length; i++) {
            var rows = root.pagedRows[i].volumes
            for (var j = 0; j < rows.length; j++)
                if (Number(rows[j].number) === n) return i
        }
        return -1
    }

    // Compatibility page state remains available to batch logic and old callers, but never
    // controls the flow's visual layout.
    property bool _pageHomed: false
    function _homeActivePage() {
        if (root._pageHomed) return
        var index = root.pageIndexOf(root.currentNumber)
        root.activePage = index >= 0 ? index : 0
        root._pageHomed = true
    }

    function _inFlight(state) {
        return state === "resolving" || state === "choosing" || state === "ingesting" || state === "packing"
            || state === "downloading"
    }

    function _reassign(map, key, value) {
        var out = {}
        for (var k in map) out[k] = map[k]
        out[key] = value
        return out
    }

    function _ownsVolume(volumeId) {
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].id) === String(volumeId)) return true
        return false
    }

    function clearProgress(volumeId) {
        if (root.progressByVolume[volumeId] === undefined) return
        var out = {}
        for (var k in root.progressByVolume)
            if (k !== volumeId) out[k] = root.progressByVolume[k]
        root.progressByVolume = out
    }

    function effectiveState(row) {
        var live = root.progressByVolume[String(row && row.id)]
        return live ? String(live.state || "downloading") : String((row && row.state) || "none")
    }

    function progressFraction(row) {
        var live = root.progressByVolume[String(row && row.id)]
        if (!live) return -1
        var total = Number(live.total) || 0
        return total > 0 ? Math.max(0, Math.min(1, (Number(live.done) || 0) / total)) : -1
    }

    // ------------------------------------------------------------------
    // Caption vocabulary (v2.3): real catalogue name, never a range. A redundant "Volume N"
    // name (the common case until BookWalker display names enrich the catalogue further)
    // collapses to nothing rather than restating the number already printed above it.
    // ------------------------------------------------------------------

    function _escapeRegExp(s) { return String(s).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }

    // Defensive on the row shape: the baked catalogue feeds `.name`; TankobanVolumes rows
    // still carry the legacy `.title` field. Neither is invented here - an empty/missing
    // field on both simply means no name shows.
    function volumeNameFor(row) {
        var raw = ""
        if (row && row.name && String(row.name).length) raw = String(row.name)
        else if (row && row.title && String(row.title).length) raw = String(row.title)
        if (!raw.length) return ""
        var trimmed = raw.trim()
        var tok = Vol.volumeToken(row)
        var redundant = new RegExp("^vol(ume)?\\.?\\s*0*" + root._escapeRegExp(tok) + "$", "i")
        return redundant.test(trimmed) ? "" : trimmed
    }

    // The caption's third line: acquisition state, never a chapter word. Empty when the
    // volume is simply available (Get) or already owned (Read) - those two live on the
    // action bar/owned mark, not the caption.
    function stateLineFor(row) {
        if (root.localSourceFor(row)) return qsTr("My Source")
        var state = root.effectiveState(row)
        if (state === "failed") return "failed"
        if (state === "choosing") return qsTr("pick a file")
        if (root._inFlight(state)) {
            var f = root.progressFraction(row)
            return (f >= 0 ? (Math.round(f * 100) + "% | ") : "") + "downloading"
        }
        return ""
    }

    function localSourceFor(row) {
        return row ? root.vaultVolumeSources[Number(row.number)] || "" : ""
    }

    // ------------------------------------------------------------------
    // Covers (catalogue-independence Slice 3, 2026-08-20): no live thumb scraping, no
    // bounded prefetch window - a row's cover is either already baked into it
    // (TankobanCatalog, via MangaSeries.qml's _prepareTankoban) or, once the volume is on
    // disk, its own first extracted page. Ladder: catalogue cover -> localPages() first
    // page when ready (app-owned bytes) -> NO COVER glass (the delegate's own
    // coverImage.status !== Ready branch).
    // ------------------------------------------------------------------

    function coverFor(row) {
        var catalogueCover = (row && row.cover && String(row.cover).length) ? String(row.cover) : ""
        if (catalogueCover.length) return catalogueCover
        if (root.effectiveState(row) === "ready") {
            var vid = String(row && row.id || "")
            var s = root.serviceObject
            if (s && s.localPages) {
                var pages = s.localPages(vid)
                if (pages && pages.length && pages[0].url) return String(pages[0].url)
            }
        }
        return ""
    }

    // ------------------------------------------------------------------
    // Prefetch cursor + selection + actions (unchanged from the pre-arc baseline)
    // ------------------------------------------------------------------

    function initialFocusNumber() {
        var rows = root.volumeRows || []
        if (!rows.length) return 1
        var current = root.currentNumber
        if (current > 0) return String(current)
        return String(rows[0].number !== undefined ? rows[0].number : 1)
    }

    function indexOfNumber(number) {
        var n = String(number)
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++)
            if (String(rows[i].number) === n) return i
        return -1
    }

    function focusAtNumber(number, keepVisible) {
        var rows = root.volumeRows || []
        if (!rows.length) return
        var idx = root.indexOfNumber(number)
        if (idx < 0) idx = 0
        root.focusToken = String(rows[idx].number !== undefined ? rows[idx].number : (idx + 1))
        root.focusNumber = rows[idx].number !== undefined ? rows[idx].number : (idx + 1)
        root._landedIndex = idx
        Qt.callLater(root.centreFlow, keepVisible === true)
    }

    function focusAtIndex(index, keepVisible) {
        var rows = root.volumeRows || []
        if (!rows.length) return
        var idx = Math.max(0, Math.min(rows.length - 1, Math.round(Number(index) || 0)))
        root.focusAtNumber(String(rows[idx].number !== undefined ? rows[idx].number : (idx + 1)), keepVisible)
    }

    // Headless activation by index - a real pointer tap always goes straight to
    // primaryAction (per the approved mock's "click a neighbour to centre it, click the
    // centred book to act" rule), but this is kept for the Select-mode batch contract and
    // for programmatic/keyboard callers.
    function pressVolume(index) {
        var rows = root.volumeRows || []
        var target = Math.max(0, Math.min(rows.length - 1, Math.round(index)))
        if (target < 0 || target >= rows.length) return false
        if (root.selecting) root.selectNumber(rows[target].number)
        else if (target !== root.focusIndex) root.focusAtIndex(target)
        else root.primaryAction(rows[target])
        return true
    }

    function sourceContext(volumeId, intent) {
        var rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++) {
            if (String(rows[i].id) === String(volumeId))
                return { "volumeId": String(volumeId), "number": rows[i].number,
                         "title": rows[i].title || "", "cover": rows[i].cover || "",
                         "intent": String(intent || "acquire") }
        }
        return { "volumeId": String(volumeId), "number": "", "title": "", "cover": "",
                 "intent": String(intent || "acquire") }
    }

    function chooseSource(volumeId, intent) {
        root.sourcesRequested(root.sourceContext(volumeId, intent || "acquire"))
    }

    function primaryAction(row) {
        if (!row) return
        root.readVolumeRequested(String(row.id))
    }

    function downloadAction(row) {
        if (!row) return
        var state = root.effectiveState(row)
        if (state === "ready" || (state !== "choosing" && root._inFlight(state))) return
        root.chooseSource(String(row.id), "acquire")
    }

    function unownedIn(rows) {
        var out = []
        for (var i = 0; i < (rows || []).length; i++) {
            var n = Number(rows[i].number)
            if (isFinite(n) && !root.unavailableNumbers[n]) out.push(n)
        }
        return out
    }

    function requestNextMissing() {
        if (root.nextBatch.numbers.length) root.batchRequested(root.nextBatch.numbers, "Download next 10")
    }

    function selectionToken(number) { return String(number === undefined || number === null ? "" : number) }

    function selectNumber(number) {
        var n = root.selectionToken(number)
        if (typeof n === "string" && !n.length) return
        var out = root.selectedNumbers.slice(); var at = out.indexOf(n)
        if (at >= 0) out.splice(at, 1); else out.push(n)
        out.sort(function(a, b) {
            var na = Number(a), nb = Number(b), fa = isFinite(na), fb = isFinite(nb)
            if (fa && fb) return na - nb
            if (fa) return -1
            if (fb) return 1
            return String(a).localeCompare(String(b))
        })
        root.selectedNumbers = out
    }

    function ensureSelectedNumber(number) {
        var n = root.selectionToken(number)
        if (typeof n === "string" && !n.length) return
        if (root.selectedNumbers.indexOf(n) >= 0) return
        var out = root.selectedNumbers.slice(); out.push(n)
        out.sort(function(a, b) {
            var na = Number(a), nb = Number(b), fa = isFinite(na), fb = isFinite(nb)
            if (fa && fb) return na - nb
            if (fa) return -1
            if (fb) return 1
            return String(a).localeCompare(String(b))
        })
        root.selectedNumbers = out
    }

    function clearSelection() { root.selectedNumbers = []; root.selecting = false }
    function downloadSelected() {
        if (root.selectedNumbers.length) root.batchRequested(root.selectedNumbers.slice(), "Download selected")
    }

    // Compatibility jump API: still the semantic target the centring cursor reads, without
    // any second visual index surface.
    readonly property string currentJumpNumber: root.focusToken
    function jumpToNumber(number) { root.focusAtNumber(number) }

    readonly property var inFlightIds: {
        var out = [], rows = root.volumeRows || []
        for (var i = 0; i < rows.length; i++) if (root._inFlight(root.effectiveState(rows[i]))) out.push(String(rows[i].id))
        return out
    }
    function cancelRemaining() {
        var s = root.serviceObject, ids = root.inFlightIds
        for (var i = 0; i < ids.length; i++) if (s && s.cancel) s.cancel(ids[i])
    }
    function cancelVolume(volumeId) { var s = root.serviceObject; if (s && s.cancel) s.cancel(String(volumeId)) }

    function _autoLand() {
        var rows = root.volumeRows || []
        if (!rows.length) return
        var n = root.initialFocusNumber(), idx = root.indexOfNumber(n)
        root.focusAtNumber(n)
        root._landedIndex = idx >= 0 ? idx : 0
    }

    Component.onCompleted: {
        root.refresh(); root.refreshResume(); root._autoLand()
    }
    onSeriesIdChanged: {
        root._resume = null
        root.selectedNumbers = []; root._landedIndex = -1; root._pageHomed = false
        root.refresh(); root.refreshResume(); root._autoLand()
    }
    onVolumeRowsChanged: {
        // Metadata enrichment republishes the model while the user browses.
        // Keep the selected volume identity; only a new/empty shelf or a removed
        // selection needs the initial/resume landing policy again.
        var rows = root.volumeRows || []
        if (!rows.length) {
            root._landedIndex = -1
            return
        }
        var selected = root.indexOfNumber(root.focusToken)
        if (root._landedIndex < 0 || selected < 0) {
            root._autoLand()
            return
        }
        root.focusNumber = rows[selected].number
        root._landedIndex = selected
        // Resolve the latest selection when the model has settled, rather than
        // capturing an index that could belong to an older model or series.
        Qt.callLater(root.centreFlow)
    }

    Connections {
        target: root.progressObject
        ignoreUnknownSignals: true
        function onChanged() { root.refreshResume() }
    }
    onProgressObjectChanged: root.refreshResume()

    Connections {
        target: root.serviceObject
        ignoreUnknownSignals: true
        function onVolumesChanged(seriesId) { if (String(seriesId) === root.seriesId) root.refresh() }
        function onProgress(volumeId, done, total) {
            if (!root._ownsVolume(volumeId)) return
            var s = root.serviceObject
            var state = s && s.statusOf ? String(s.statusOf(volumeId).state || "downloading") : "downloading"
            if (state === "none" || state === "ready") state = "downloading"
            root.progressByVolume = root._reassign(root.progressByVolume, String(volumeId),
                ({ "done": done, "total": total, "state": state }))
        }
        function onFinished(volumeId) { root.clearProgress(String(volumeId)); root.refresh() }
        function onFailed(volumeId, reason) { root.clearProgress(String(volumeId)); root.refresh() }
        function onRemoved(volumeId) { root.clearProgress(String(volumeId)); root.refresh() }
        function onSynopsisReady(volumeId) { root.refresh() }
    }

    // Bridge automation surface (world-namespaced per the naming law). Plain scalars only,
    // per the Lanista ledger's qml-get vocabulary — catalogue-independence Slice 3,
    // 2026-08-20; preserved unchanged by the v2.3 flow adoption.
    Item {
        id: tankobanShelfState
        objectName: "tankobanShelfState"
        visible: false
        property int rowCount: root.volumeRows.length
        property int coveredCount: {
            var n = 0, rows = root.volumeRows || []
            for (var i = 0; i < rows.length; i++)
                if (root.coverFor(rows[i]).length > 0) n++
            return n
        }
    }

    // ------------------------------------------------------------------
    // Pages/Flow-derived Tankoban surface (v2.3). One continuous surface, no lanes, no
    // dividers: a whisper "VOLUMES N" label, the horizontal flow, and a shallow action bar.
    // The selected volume plus its caption always fits between them - never cropped, because
    // bookHeight is derived from the measured space actually left over (POLISH-DELTA #10).
    // ------------------------------------------------------------------

    readonly property int laneHeaderHeight: 44
    readonly property int actionBarHeight: root.showVolumes ? adaptive.mangaFooterHeight : 0
    readonly property int captionHeight: 54
    // The Cover-Flow current-item scale. Named so bookHeight's own budget and
    // scaleForIndex's centre case read from one source instead of restating 1.10 twice.
    readonly property real currentItemScale: 1.10
    // v2.3's own rule (POLISH-DELTA #10): cover height is measured space, not a formula
    // fudge. flowViewport.height already excludes the lane header and the action bar (it is
    // anchored between them), so the only things this budget has to subtract are the
    // caption block and a small breathing margin; the current-item scale divides the whole
    // budget so the DRAWN size (height * currentItemScale) - not the base height - is what
    // actually has to fit.
    readonly property int bookHeight: root.actionBarHost
        ? adaptive.mangaCoverHeight(flowViewport.height, root.captionHeight, root.currentItemScale)
        : Math.max(190, Math.min(276,
            Math.floor((flowViewport.height - root.captionHeight - 16) / root.currentItemScale)))
    readonly property int bookWidth: Math.round(root.bookHeight * 2 / 3)
    readonly property var currentRow:
        root.focusIndex >= 0 && root.focusIndex < root.volumeRows.length ? root.volumeRows[root.focusIndex] : null
    readonly property bool currentReadIntentActive:
        root.currentRow && String(root.currentRow.id) === root.pendingReadVolumeId
    readonly property string currentActionLabel: {
        var row = root.currentRow
        if (!row) return ""
        if (root.localSourceFor(row)) return qsTr("My Source")
        var state = root.effectiveState(row)
        if (root.currentReadIntentActive && root._inFlight(state)) return "Reading when ready"
        if (state === "failed") return "Retry Read"
        if (state === "ready" && String(row.id) === root.continueVolumeId)
            return "Continue Vol. " + Vol.volumeToken(row)
        return "Read Vol. " + Vol.volumeToken(row)
    }
    readonly property string currentIntentProgressLabel: {
        if (!root.currentReadIntentActive || !root.currentRow) return ""
        var f = root.progressFraction(root.currentRow)
        return f >= 0 ? Math.round(f * 100) + "%" : ""
    }
    readonly property bool currentDownloadEnabled: {
        if (!root.currentRow) return false
        var state = root.effectiveState(root.currentRow)
        return state !== "ready" && (state === "choosing" || !root._inFlight(state))
    }
    readonly property real flowViewportHeight: flowViewport.height
    readonly property real maxScaledVolumeHeight: (root.bookHeight + root.captionHeight) * root.currentItemScale

    function centreFlow(keepVisible) {
        if (root.focusIndex >= 0 && volumeFlow.currentIndex !== root.focusIndex)
            volumeFlow.selectIndex(root.focusIndex, true)
    }

    readonly property alias keyboardPrimary: actionReadKeyboard
    readonly property var titleKeyboardSections: [actionBar, flowHead, volumeFlow]

    function activateCurrent() {
        if (!root.currentRow) return
        root.primaryAction(root.currentRow)
    }

    // Long-series navigation (POLISH-DELTA #7): a 10-volume jump, clamped to the rails.
    function jumpBy(step) { root.focusAtIndex(root.focusIndex + step) }

    Item {
        id: flowHead
        objectName: "volumeFlowHead"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: visible ? root.laneHeaderHeight : 0
        visible: root.showVolumes || root.vaultFilesAvailable

        Row {
            visible: root.showVolumes
            anchors.left: parent.left
            anchors.leftMargin: theme.margin
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            spacing: 12
            Text {
                text: "VOLUMES"
                color: theme.inkDimmer
                font.family: theme.ui; font.pixelSize: 11; font.letterSpacing: 2.4
            }
            Text {
                text: String(root.volumeRows.length)
                color: theme.ink
                font.family: theme.display; font.pixelSize: 15
            }
        }

        // Select-mode entry point (Hemanth greenlit KEEP-IT, 2026-08-14 handoff), transplanted
        // onto the v2.3 flow's lane header — still-live, separately-approved work the arc's
        // own candidate never saw. Every batch function it drives (`selecting`,
        // `selectedNumbers`, `downloadSelected`, `requestNextMissing`, the floating
        // "N selected" bar) is unchanged.
        Row {
            id: selectRow
            anchors.right: parent.right
            anchors.rightMargin: theme.margin
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 13
            visible: root.volumeRows.length > 0 || root.vaultFilesAvailable
            spacing: 16
            VaultLibraryButton {
                objectName: "tankobanBrowseVaultVolumes"
                visible: root.vaultFilesAvailable
                text: qsTr("Browse Vault files")
                quiet: true
                onClicked: root.vaultFilesRequested()
            }
            Text {
                objectName: "volumeDownloadNextAction"
                visible: root.selecting
                text: "Download next 10"
                color: nextMa.containsMouse ? theme.ink : theme.inkDim
                font.family: theme.ui; font.pixelSize: 11; font.letterSpacing: 0.6
                MouseArea {
                    id: nextMa
                    anchors.fill: parent; anchors.margins: -6
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: root.requestNextMissing()
                }
                KeyboardAction {
                    anchors.fill: parent; anchors.margins: -6; pointerEnabled: false
                    accessibleName: "Download next 10"; onTriggered: root.requestNextMissing()
                }
            }
            Text {
                objectName: "volumeSelectToggle"
                visible: root.showVolumes
                text: root.selecting ? "Done" : "Select"
                color: selectMa.containsMouse ? theme.ink : theme.inkDim
                font.family: theme.ui; font.pixelSize: 11; font.letterSpacing: 0.6
                MouseArea {
                    id: selectMa
                    anchors.fill: parent; anchors.margins: -6
                    hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.selecting) root.clearSelection()
                        else root.selecting = true
                    }
                }
                KeyboardAction {
                    id: selectToggleKeyboard; anchors.fill: parent; anchors.margins: -6; pointerEnabled: false
                    accessibleName: root.selecting ? "Done selecting volumes" : "Select volumes"
                    onTriggered: { if (root.selecting) root.clearSelection(); else root.selecting = true }
                }
            }
        }
    }

    Item {
        id: flowViewport
        anchors.top: flowHead.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: root.actionBarHost ? parent.bottom : actionBar.top
        visible: root.showVolumes
        clip: true

        MangaCoverFlow {
            id: volumeFlow
            objectName: "volumeFlow"
            anchors.centerIn: parent
            width: parent.width
            height: Math.min(implicitHeight, parent.height)
            volumes: root.volumeRows
            gold: theme.gold
            allowCoverEdgeSpine: /(^|:)(23390|53390)$/.test(root.seriesId)
            coverFor: row => root.coverFor(row)
            tokenFor: row => Vol.volumeToken(row)
            stateFor: row => root.effectiveState(row)
            inFlight: row => root._inFlight(root.effectiveState(row))
            downloadFor: row => root.progressFraction(row)
            progressFor: row => {
                if (String(row.id) !== root.continueVolumeId || root.continueMax <= 0) return -1
                return root.continuePage / root.continueMax
            }
            selectedFor: row => root.selecting && root.selectedNumbers.indexOf(String(row.number)) !== -1
            selecting: root.selecting
            reducedMotion: !!(root.Window.window && root.Window.window.reducedMotion)
            onCentered: index => { if (index >= 0 && index !== root.focusIndex) root.focusAtIndex(index) }
            onOpened: index => root.pressVolume(index)
            pressHandler: (index, touch) => {
                if (touch && root.touchInput && !root.selecting && !volumeFlow.shortSeries) {
                    // Preserve the existing Android one-tap reader route without shifting
                    // the books underneath a finger on press or on a drag.
                    root.primaryAction(root.volumeRows[index])
                } else if (root.selecting) {
                    root.pressVolume(index)
                } else {
                    volumeFlow.defaultPress(index)
                }
            }
        }
    }

    Rectangle {
        id: actionBar
        parent: root.actionBarHost ? root.actionBarHost : root
        Keys.forwardTo: root.actionBarHost ? [root] : []
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: root.actionBarHeight
        visible: height > 0
        color: "transparent"
        border.width: 0

        Row {
            anchors.left: parent.left; anchors.leftMargin: theme.margin
            anchors.verticalCenter: parent.verticalCenter; spacing: 12
            Text {
                text: root.currentRow ? ("Vol. " + Vol.volumeToken(root.currentRow)) : ""
                color: theme.ink; font.family: theme.display; font.pixelSize: 18
            }
            Text {
                text: root.currentRow ? root.volumeNameFor(root.currentRow) : ""
                visible: text.length > 0
                color: theme.inkDim; font.family: theme.ui; font.pixelSize: 11
            }
        }

        Row {
            anchors.right: parent.right; anchors.rightMargin: theme.margin
            anchors.verticalCenter: parent.verticalCenter
            spacing: 9

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.currentIntentProgressLabel.length > 0
                text: root.currentIntentProgressLabel
                color: theme.gold
                font.family: theme.ui; font.pixelSize: 10; font.weight: Font.DemiBold
            }

            Rectangle {
                width: downloadLabel.implicitWidth + 42; height: 34; radius: 9
                color: theme.glassTint
                border.width: 1; border.color: theme.edge
                opacity: root.currentDownloadEnabled ? 1.0 : 0.45
                Row {
                    anchors.centerIn: parent; spacing: 7
                    Image {
                        width: 13; height: 13; anchors.verticalCenter: parent.verticalCenter
                        source: "../assets/icons/download.svg"
                        sourceSize.width: 13; sourceSize.height: 13; fillMode: Image.PreserveAspectFit
                        opacity: 0.86
                    }
                    Text {
                        id: downloadLabel
                        text: "Download"
                        color: theme.inkDim
                        font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.currentDownloadEnabled
                    anchors.topMargin: -adaptive.targetInset(parent.height)
                    anchors.bottomMargin: -adaptive.targetInset(parent.height)
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.downloadAction(root.currentRow)
                }
                KeyboardAction {
                    id: actionDownloadKeyboard; anchors.fill: parent; pointerEnabled: false
                    anchors.topMargin: televisionMode ? 0 : -adaptive.targetInset(parent.height)
                    anchors.bottomMargin: televisionMode ? 0 : -adaptive.targetInset(parent.height)
                    focusEnabled: root.currentDownloadEnabled; accessibleName: "Download current volume"
                    focusRadius: parent.radius; onTriggered: root.downloadAction(root.currentRow)
                }
            }

            Rectangle {
                width: actionBarText.implicitWidth + 36; height: 34; radius: 9
                color: root.currentReadIntentActive ? theme.glassTint : theme.gold
                border.width: root.currentReadIntentActive ? 1 : 0
                border.color: root.currentReadIntentActive ? Qt.rgba(0.94, 0.77, 0.29, 0.5) : theme.gold
                Text {
                    id: actionBarText; anchors.centerIn: parent
                    text: root.currentActionLabel
                    color: root.currentReadIntentActive ? theme.gold : "#171205"
                    font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.currentRow !== null
                    anchors.topMargin: -adaptive.targetInset(parent.height)
                    anchors.bottomMargin: -adaptive.targetInset(parent.height)
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.activateCurrent()
                }
                KeyboardAction {
                    id: actionReadKeyboard; anchors.fill: parent; pointerEnabled: false
                    objectName: "tankobanVolumePrimary"
                    anchors.topMargin: televisionMode ? 0 : -adaptive.targetInset(parent.height)
                    anchors.bottomMargin: televisionMode ? 0 : -adaptive.targetInset(parent.height)
                    focusEnabled: root.currentRow !== null; accessibleName: root.currentActionLabel
                    focusRadius: parent.radius; onTriggered: root.activateCurrent()
                }
            }
        }
    }

    // Select-mode floating action bar. Reachable via the lane header's Select toggle above;
    // kept exactly as the pre-arc baseline had it.
    Rectangle {
        visible: root.selecting && root.selectedNumbers.length > 0
        z: 20; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 14
        height: 42; width: selectedText.implicitWidth + downloadSelectedText.implicitWidth + 58; radius: 10
        color: Qt.rgba(0.03, 0.035, 0.045, 0.96); border.width: 1; border.color: theme.edge
        Text { id: selectedText; anchors.left: parent.left; anchors.leftMargin: 16; anchors.verticalCenter: parent.verticalCenter; text: root.selectedNumbers.length + " selected"; color: theme.ink; font.family: theme.ui; font.pixelSize: 11 }
        Rectangle { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; width: downloadSelectedText.implicitWidth + 20; height: 30; radius: 7; color: theme.gold
            Text { id: downloadSelectedText; anchors.centerIn: parent; text: "Download selected"; color: "#171205"; font.family: theme.ui; font.pixelSize: 10; font.weight: Font.DemiBold }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.downloadSelected() }
            KeyboardAction {
                anchors.fill: parent; pointerEnabled: false; accessibleName: "Download selected volumes"
                focusRadius: parent.radius; onTriggered: root.downloadSelected()
            }
        }
    }
}
