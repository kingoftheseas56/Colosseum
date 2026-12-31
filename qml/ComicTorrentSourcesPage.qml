// ComicTorrentSourcesPage — the full-screen "Find alternate sources" picker for a
// collected edition, in the Colosseum house language (the SourcesSheet visual
// stack: black base, key-art hero washing down, gold eyebrow + Fraunces title,
// a glass result table). Comics-specific: an edition identity rail (canonical
// title / ISBN / collected range) and per-row matched-clue evidence so the user
// sees WHY a result ranks where it does. The user always chooses the torrent;
// weak matches require an explicit confirmation; ambiguous packs open the
// second-stage archive picker. Nothing here auto-picks.
//
// Belongs to ComicSeriesPage (lazy in practice — ComicSeriesPage is lazy-loaded);
// never touches root startup. All acquisition rides the global Comics object
// under the original ledger chId — this page emits no reader signal.
pragma ComponentBehavior: Bound   // delegates bind outer ids (theme/sheet/row) at creation — clears qmllint unqualified-access
import QtQuick
import QtQuick.Controls
import "ComicsApi.js" as Api

Item {
    id: sheet
    objectName: "comicSourcesPicker"
    anchors.fill: parent
    focus: true
    activeFocusOnTab: true

    property var comicsApi: typeof Comics !== "undefined" ? Comics : null
    // Height budget (PF-02b, same policy as SourcesSheet): the desktop composition pins a
    // 300 banner + 56 query bar + 52 table head (results = H - 482). At Android desktop
    // presentation's launch-zoom heights (~556/533) that leaves no complete 150 result row, so
    // there the banner/chrome yield to keep one full row plus a peek. Desktop is unchanged.
    readonly property bool narrowPortrait: !!(sheet.Window.window && sheet.Window.window.narrowPortrait)
    readonly property int bannerInset: sheet.narrowPortrait ? 20 : theme.margin
    readonly property int cardInset: sheet.narrowPortrait ? 12 : theme.margin
    readonly property int headerInset: sheet.narrowPortrait ? 18 : 26
    readonly property bool androidDesktopPresentation: !!(sheet.Window.window
        && sheet.Window.window.androidHost && sheet.Window.window.desktopPresentation === true)
    readonly property real minResultBudget: 150 + 40
    readonly property bool compactHeight: sheet.androidDesktopPresentation
        && sheet.height - (176 + 20 + 56 + 16 + 52 + 12 + 26) < sheet.minResultBudget
    readonly property real bannerHeight: !sheet.compactHeight ? 176
        : Math.round(Math.max(76, Math.min(176, sheet.height - (10 + 56 + 10 + 44 + 12 + 12) - sheet.minResultBudget)))
    property Item backdrop: null
    property var context: ({})
    property var rows: []
    property var errors: []
    property var archiveFiles: []          // ambiguous: eligible candidates
    property var missingIssues: []         // incomplete: named missing issues
    property var combinedFiles: []         // combined: the whole-archive candidate
    property string queryText: ""
    property bool open: false
    property bool loading: false
    property bool complete: false
    property bool confirmingWeak: false
    property bool acquiring: false        // a torrent has been chosen and is being acquired
    property var pendingRow: null
    // The source this page started a download from stays on screen: its row
    // shows progress with Cancel, then Open and Delete once it's done.
    property string activeKey: ""
    property string issueState: ""          // resolving | queued | downloading | extracting | done | error
    property real issuePct: 0
    readonly property bool issueBusy: issueState === "resolving" || issueState === "queued"
        || issueState === "downloading" || issueState === "extracting"
    signal openRequested(string issueId, string label)
    function rowKey(row) { return !row ? "" : row.direct ? String(row.postUrl || "") : String(row.infoHash || "") }
    function rowState(row) { return activeKey.length && rowKey(row) === activeKey ? issueState : "" }
    function rowNote(row) {
        const state = rowState(row)
        return state === "done" ? qsTr("Downloaded")
            : state === "downloading" ? (issuePct > 0 ? qsTr("Downloading %1%").arg(Math.round(issuePct * 100)) : qsTr("Downloading…"))
            : state === "extracting" ? qsTr("Extracting…")
            : state === "queued" ? qsTr("Queued")
            : state === "resolving" ? qsTr("Resolving…")
            : state === "error" ? qsTr("Failed")
            : ""
    }
    function cancelActive() {
        if (comicsApi && context.issueId) comicsApi.cancelDownload(context.issueId)
        activeKey = ""; issueState = ""; issuePct = 0
    }
    function deleteActive() {
        const result = comicsApi && context.issueId ? comicsApi.deleteIssue(context.issueId) : null
        if (result && result.success === false) { errors = [String(result.message || qsTr("Couldn't delete it. Check storage."))]; return }
        activeKey = ""; issueState = ""; issuePct = 0
    }
    function openActive() {
        if (issueState !== "done") return
        const id = String(context.issueId || ""), label = String(context.editionTitle || "")
        hide()
        openRequested(id, label)
    }
    // ONE typed-state driver for everything past "a torrent was tapped":
    //   results     — browsing/query, nothing chosen yet (also the confirmingWeak gate)
    //   inspecting  — automatic pack path is resolving metadata / just resumed after a choice
    //   ambiguous   — two+ eligible files, user must pick (ComicTorrentArchivePicker)
    //   incomplete  — the pack is missing required issues; no auto-download
    //   combined    — only a combined multi-edition archive covers this edition
    property string selectionState: "results"
    property var extensionsRef: typeof Extensions !== "undefined" ? Extensions : null
    property var siteBridge: typeof TankorentSites !== "undefined" ? TankorentSites : null
    property int directRequest: 0
    property int directGeneration: 0
    property var directRows: []
    property string directError: ""
    readonly property bool directEnabled: extensionsRef?.tankorentGetComicsSelected !== false
    readonly property bool directAvailable: open && directEnabled && directRows.length > 0
    readonly property var visibleRows: directAvailable ? directRows.concat(rows) : rows
    readonly property bool searching: loading || directRequest > 0

    function stopDirectSearch() {
        ++directGeneration
        if (directRequest && siteBridge) siteBridge.cancel(directRequest)
        directRequest = 0
        directRows = []
        directError = ""
    }

    function searchDirect(query) {
        stopDirectSearch()
        if (!open || !directEnabled) return
        if (context.postUrl) {
            directRows = [{ direct: true, sourceName: "GetComics", title: context.editionTitle || context.seriesTitle,
                            confidence: "direct", sizeBytes: context.bytes || 0, postUrl: context.postUrl }]
            return
        }
        if (!siteBridge || !query) return
        const generation = directGeneration
        directRequest = siteBridge.search("getcomics", query, "tankoban", function(posts, error) {
            if (generation !== sheet.directGeneration || !sheet.open) return
            sheet.directRequest = 0
            if (error) sheet.directError = qsTr("GetComics did not answer.")
            const results = []
            const seen = new Set()
            for (const post of posts || []) {
                const url = String(post.detailsUrl || "")
                if (!/^https:\/\/getcomics\.(org|info)\/.+/i.test(url) || seen.has(url) || !post.title) continue
                seen.add(url)
                results.push({ direct: true, sourceName: "GetComics", title: Api.decodeEntities(post.title),
                               confidence: "direct", postUrl: url, sizeBytes: post.sizeBytes || 0 })
            }
            sheet.directRows = results
        })
    }
    onDirectEnabledChanged: if (open) searchDirect(queryText.trim() || Api.releaseQuery(context.seriesTitle, context.editionTitle))
    Component.onDestruction: stopDirectSearch()
    signal directStarted()
    readonly property string identityLine: buildIdentityLine()

    signal closed()
    Keys.onPressed: event => {
        if (sheet.open && (event.key === Qt.Key_Escape || event.key === Qt.Key_Back)) {
            event.accepted = true
            if (sheet.confirmingWeak) sheet.cancelWeakSelection()
            else sheet.hide()
        } else torrentSourcesKeys.handle(event)
    }
    Keys.onReleased: torrentSourcesKeys.handleRelease(event)

    visible: sheet.open || sheet.opacity > 0.01
    opacity: sheet.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 180 } }

    Theme { id: theme }

    // ── state contract ───────────────────────────────────────────────────────
    function buildIdentityLine() {
        var parts = []
        if (context.seriesTitle && context.seriesTitle !== context.editionTitle) parts.push(String(context.seriesTitle))
        if (context.isbn) parts.push("ISBN " + String(context.isbn))
        if (context.collects) parts.push(String(context.collects))
        return parts.join("      ·      ")
    }

    function show(contextObject) {
        context = contextObject
        rows = []; errors = []; archiveFiles = []; missingIssues = []; combinedFiles = []
        queryText = ""
        loading = true; complete = false
        confirmingWeak = false; selectionState = "results"; acquiring = false; pendingRow = null
        activeKey = ""; issueState = ""; issuePct = 0
        open = true
        searchDirect(Api.releaseQuery(context.seriesTitle, context.editionTitle))
        forceActiveFocus()
        if (comicsApi)
            comicsApi.searchTorrentSources(context.issueId, context.seriesTitle,
                context.editionTitle, context.isbn || "", context.collects || "",
                String(context.format || ""))
    }

    function hide() {
        stopDirectSearch()
        if (comicsApi && context.issueId) {
            comicsApi.cancelTorrentSourceSearch(context.issueId)
            // Backing out of a live acquisition (resolving/choosing/downloading/
            // assembling — anything past "results", not yet handed off to the
            // ledger) tears down the torrent + temp files too. Exactly one call:
            // any handler that closes the page on a SAFE outcome clears
            // `acquiring` itself before calling hide().
            if (acquiring) comicsApi.cancelDownload(context.issueId)
        }
        open = false; rows = []; pendingRow = null
        activeKey = ""; issueState = ""; issuePct = 0
        confirmingWeak = false; selectionState = "results"; acquiring = false
        archiveFiles = []; missingIssues = []; combinedFiles = []
        closed()
    }

    function submitManualQuery() {
        if (!queryText || !queryText.trim().length) return
        rows = []; errors = []; loading = true; complete = false
        confirmingWeak = false; pendingRow = null
        searchDirect(queryText.trim())
        if (comicsApi) comicsApi.searchTorrentSourcesQuery(context.issueId, queryText)
    }

    function applySources(issueId, newRows, isComplete) {
        if (issueId !== context.issueId) return   // stale handle from a replaced search
        rows = newRows; complete = isComplete; loading = !isComplete
    }

    function applyFailure(issueId, reason) {
        if (issueId !== context.issueId) return
        rows = []; complete = true; loading = false; errors = [String(reason)]
    }

    function selectRow(row) {
        if (activeKey.length && rowKey(row) === activeKey) {
            if (issueState === "done") openActive()
            return
        }
        if (issueBusy || issueState === "done") return    // one copy per issue: cancel or delete first
        if (row && row.direct) {
            if (!directAvailable || !comicsApi || acquiring) return
            const source = directRows.find(r => r.postUrl === row.postUrl)
            if (!source) return
            const picked = context
            activeKey = rowKey(source); issueState = "resolving"; issuePct = 0
            comicsApi.downloadIssue(picked.issueId, source.postUrl, picked.seriesId,
                picked.seriesTitle, picked.editionTitle, source.sizeBytes || 0)
            directStarted()
            return
        }
        pendingRow = row
        if (row && row.confidence === "weak") { confirmingWeak = true; return }
        confirmWeakSelection()
    }

    function confirmWeakSelection() {
        confirmingWeak = false
        if (!comicsApi || !pendingRow) return
        comicsApi.cancelTorrentSourceSearch(context.issueId)
        beginAutomaticDownload(pendingRow)
    }

    function cancelWeakSelection() { confirmingWeak = false; pendingRow = null }

    // Tap a coverage/identity-matched result -> auto isolate + download the
    // edition (the shared-infohash pack transport), NO manual file pick. The
    // CANONICAL edition title/isbn/collects are the identity the transport
    // matches against; the row's release title/magnet are display/source only.
    function beginAutomaticDownload(row) {
        activeKey = rowKey(row); issueState = "resolving"; issuePct = 0
        acquiring = true
        selectionState = "inspecting"
        comicsApi.downloadTorrentEdition(context.issueId, context.seriesId, context.seriesTitle,
            context.editionTitle, context.isbn || "", context.collects || "",
            String(context.format || ""), row.infoHash, row.magnetUri)
    }

    // ── typed outcomes from the automatic pack path ──────────────────────────

    // PF-14: in-place Cancel while inspecting. Cancels only this acquisition through the
    // canonical downloader and returns to the retained result list (no repeated search).
    function cancelInspection() {
        if (!acquiring || selectionState !== "inspecting") return
        acquiring = false; selectionState = "results"; pendingRow = null
        activeKey = ""; issueState = ""; issuePct = 0
        if (comicsApi) comicsApi.cancelDownload(context.issueId)
    }

    // Typed outcomes below belong to a live acquisition only: a late event after Cancel
    // (or after a reject) must not revive a picker state.
    function applyArchiveChoices(issueId, files) {
        if (issueId !== context.issueId || !acquiring) return
        archiveFiles = files; selectionState = "ambiguous"
    }

    function chooseArchive(index) {
        if (comicsApi) comicsApi.chooseTorrentFiles(context.issueId, [index])
        selectionState = "inspecting"   // resumes; closes on the next safe progress/finish
    }

    function applyIncomplete(issueId, missing) {
        if (issueId !== context.issueId || !acquiring) return
        missingIssues = missing || []; selectionState = "incomplete"
    }

    // "Try another source" and "Search manually" both give up on this pack —
    // there is no backend capability to hand-pick individual files out of an
    // incomplete set — and return to browsing; the manual variant also focuses
    // the query field so the user can type a more complete release right away.
    function rejectIncomplete(focusManualQuery) {
        if (comicsApi) comicsApi.cancelDownload(context.issueId)
        acquiring = false; selectionState = "results"; missingIssues = []
        activeKey = ""; issueState = ""; issuePct = 0
        if (focusManualQuery) queryInput.forceActiveFocus()
    }

    function applyCombined(issueId, files) {
        if (issueId !== context.issueId || !acquiring) return
        combinedFiles = files || []; selectionState = "combined"
    }

    function confirmCombined() {
        if (comicsApi) comicsApi.confirmCombinedArchive(context.issueId)
        selectionState = "inspecting"   // resumes; closes on the next safe progress/finish
    }

    function rejectCombined() {
        if (comicsApi) comicsApi.cancelDownload(context.issueId)
        acquiring = false; selectionState = "results"; combinedFiles = []
        activeKey = ""; issueState = ""; issuePct = 0
    }

    // A safe, unique auto-decision (or a resumed manual choice) has started
    // moving bytes — the series ledger row owns it now (Back no longer cancels),
    // and the page returns to the list where the picked row shows its progress.
    function closeOnSafeProgress(issueId) {
        if (issueId !== context.issueId) return
        if (selectionState !== "inspecting") return
        acquiring = false
        selectionState = "results"
    }

    // Any typed failure while a pack attempt is live (TargetMissing,
    // UnsupportedPayload, an assembly error after a manual choice, …) — never
    // leave the user stuck mid-state; fall back to browsing the same results.
    function applyAcquisitionFailure(issueId) {
        if (issueId !== context.issueId) return
        if (activeKey.length) issueState = "error"
        if (selectionState === "results") return
        acquiring = false; selectionState = "results"
    }

    function confidenceColor(c) {
        if (c === "direct" || c === "strong") return theme.gold
        if (c === "possible") return "#8ea3c0"   // muted blue-grey
        return "#c98a8a"                          // muted red — weak, still visible
    }
    function confidenceLabel(c) {
        if (c === "direct") return "DIRECT DOWNLOAD"
        if (c === "strong") return "STRONG MATCH"
        if (c === "possible") return "POSSIBLE MATCH"
        return "WEAK MATCH"
    }

    // ── facade signals: guarded by the live edition id (stale handles ignored) ──
    Connections {
        target: sheet.comicsApi
        ignoreUnknownSignals: true
        function onTorrentSourcesUpdated(issueId, rows, complete) { sheet.applySources(issueId, rows, complete) }
        function onTorrentSourceSearchFailed(issueId, reason) { sheet.applyFailure(issueId, reason) }
        // Reused for the pack transport's Ambiguous case too (same "pick one of
        // these files" shape — see ComicTorrentDownloader.h).
        function onTorrentArchiveSelectionRequired(issueId, files) { sheet.applyArchiveChoices(issueId, files) }
        function onTorrentCombinedArchiveConfirmationRequired(issueId, files) { sheet.applyCombined(issueId, files) }
        function onTorrentIncompleteIssueSetDetected(issueId, missingIssues) { sheet.applyIncomplete(issueId, missingIssues) }
        // A safe, unique auto-decision (or a resumed manual choice) has begun
        // moving bytes, or has already finished outright — either way the
        // ledger row owns it now; close without cancelling.
        function onProgress(issueId, done, total) {
            if (issueId === sheet.context.issueId && sheet.activeKey.length) {
                sheet.issueState = "downloading"; sheet.issuePct = total > 0 ? done / total : 0
            }
            sheet.closeOnSafeProgress(issueId)
        }
        function onFinished(issueId) {
            if (issueId === sheet.context.issueId && sheet.activeKey.length) { sheet.issueState = "done"; sheet.issuePct = 1 }
            sheet.closeOnSafeProgress(issueId)
        }
        function onRemoved(issueId) {
            if (issueId === sheet.context.issueId) { sheet.activeKey = ""; sheet.issueState = ""; sheet.issuePct = 0 }
        }
        function onFailed(issueId, reason) { sheet.applyAcquisitionFailure(issueId) }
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

    // ── key-art hero across the top, washing down ──
    Item {
        id: bannerStrip
        objectName: "comicSourcesBanner"
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        height: sheet.bannerHeight
        Image {
            anchors.fill: parent
            source: sheet.context.cover ? sheet.context.cover : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true; cache: true
            visible: source !== ""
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
        id: comicSourcesBack
        x: sheet.bannerInset; y: sheet.compactHeight ? 12 : 30; z: 20
        onTriggered: sheet.hide()
    }

    // ── title block + edition identity rail, pinned to the bottom of the banner ──
    Column {
        objectName: "comicSourcesTitleBlock"
        anchors.left: parent.left; anchors.right: parent.right
        // Short Android banners share the first line with Back instead of overlapping it.
        anchors.leftMargin: sheet.compactHeight ? comicSourcesBack.x + comicSourcesBack.width + 16 : sheet.bannerInset
        anchors.rightMargin: sheet.bannerInset
        anchors.top: parent.top
        anchors.topMargin: sheet.compactHeight ? Math.max(comicSourcesBack.y, bannerStrip.height - height - 12)
            : bannerStrip.height - height - 26
        spacing: sheet.compactHeight ? 4 : 12
        Text {
            width: parent.width
            text: "SOURCES · COMICS"
            color: theme.gold; font.family: theme.ui; font.pixelSize: 12
            font.letterSpacing: 4; elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: sheet.context.editionTitle ? String(sheet.context.editionTitle)
                  : (sheet.context.seriesTitle ? String(sheet.context.seriesTitle) : "Sources")
            color: theme.ink; font.family: theme.display
            font.pixelSize: sheet.compactHeight ? 34 : 56; font.weight: Font.DemiBold
            minimumPixelSize: 28; fontSizeMode: Text.HorizontalFit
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
    }

    // ── editable query + Search ──
    Item {
        id: queryBar
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: theme.margin; anchors.rightMargin: theme.margin
        anchors.top: bannerStrip.bottom; anchors.topMargin: sheet.compactHeight ? 10 : 20
        height: 56
        visible: sheet.selectionState === "results"

        Rectangle {
            id: queryField
            anchors.left: parent.left
            anchors.right: searchBtn.left; anchors.rightMargin: 14
            height: parent.height; radius: 14
            color: Qt.rgba(1, 1, 1, 0.06)
            border.width: 1
            border.color: queryInput.activeFocus ? Qt.rgba(0.94, 0.77, 0.29, 0.55) : theme.edge
            Behavior on border.color { ColorAnimation { duration: 140 } }
            TextInput {
                id: queryInput
                anchors.fill: parent
                anchors.leftMargin: 22; anchors.rightMargin: 22
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: theme.ink; font.family: theme.ui; font.pixelSize: 16
                selectByMouse: true
                selectionColor: Qt.rgba(0.94, 0.77, 0.29, 0.35)
                text: sheet.queryText
                onTextEdited: sheet.queryText = text
                onAccepted: sheet.submitManualQuery()
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: queryInput.text.length === 0
                    text: "Search another title or ISBN"
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 16
                }
            }
        }
        Rectangle {
            id: searchBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 120; height: 44; radius: 14
            color: sbMa.containsMouse ? theme.gold : Qt.rgba(0.94, 0.77, 0.29, 0.85)
            Behavior on color { ColorAnimation { duration: 140 } }
            Text {
                anchors.centerIn: parent; text: "Search"; color: "#1a1306"
                font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
            }
            MouseArea {
                id: sbMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor; onClicked: sheet.submitManualQuery()
            }
            KeyboardAction {
                id: searchKeyboard
                anchors.fill: parent
                pointerEnabled: false
                accessibleName: "Search alternate sources"
                onTriggered: sheet.submitManualQuery()
            }
        }
    }

    // ── the glass table: results OR the archive picker ──
    Glass {
        id: table
        backdrop: sheet.backdrop
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: sheet.cardInset; anchors.rightMargin: sheet.cardInset
        objectName: "comicSourcesTable"
        anchors.top: queryBar.bottom; anchors.topMargin: sheet.compactHeight ? 10 : 16
        anchors.bottom: parent.bottom; anchors.bottomMargin: sheet.compactHeight ? 12 : 26
        radius: 18
        track: 0

        // ---- results view ----
        Item {
            anchors.fill: parent
            visible: sheet.selectionState === "results"

            Item {
                id: tableHead
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                height: sheet.compactHeight ? 44 : 52
                visible: sheet.visibleRows.length > 0
                Text {
                    id: resultCount
                    anchors.left: parent.left; anchors.leftMargin: sheet.headerInset
                    anchors.verticalCenter: parent.verticalCenter
                    width: sheet.narrowPortrait ? Math.min(implicitWidth, parent.width * 0.4) : undefined
                    wrapMode: sheet.narrowPortrait ? Text.WordWrap : Text.NoWrap
                    text: sheet.visibleRows.length + (sheet.visibleRows.length === 1 ? " result" : " results")
                          + (sheet.searching ? "   ·   still searching…" : "")
                    color: theme.ink; font.family: theme.display; font.pixelSize: 16; font.weight: Font.DemiBold
                }
                Text {
                    anchors.right: parent.right; anchors.rightMargin: sheet.headerInset
                    anchors.left: sheet.narrowPortrait ? resultCount.right : undefined
                    anchors.leftMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    wrapMode: sheet.narrowPortrait ? Text.WordWrap : Text.NoWrap
                    text: sheet.directAvailable ? "GetComics · Portus" : "Portus"
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12; font.letterSpacing: 1
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.edge }
            }

            SourceRow {
                id: columnHead
                objectName: "comicSourcesColumns"
                headings: true
                bookSource: true
                visible: !sheet.narrowPortrait && tableHead.visible
                anchors.top: tableHead.bottom
                anchors.left: parent.left; anchors.right: parent.right
            }

            Text {
                anchors.centerIn: parent
                width: parent.width - 80
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: sheet.visibleRows.length === 0
                text: sheet.searching ? "Searching comic sources…"
                      : sheet.directError ? sheet.directError + " " + qsTr("Try another search.")
                      : (sheet.errors.length > 0
                         ? "Some sources did not answer. Showing the results that arrived."
                         : "No sources matched this query. Try another title or ISBN.")
                color: sheet.errors.length > 0 ? "#e6a3a3" : theme.inkDim
                font.family: theme.ui; font.pixelSize: 16
            }

            ListView {
                id: list
                objectName: "comicSourcesList"
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: sheet.narrowPortrait ? tableHead.bottom : columnHead.bottom
                anchors.bottom: parent.bottom
                anchors.topMargin: 4; anchors.bottomMargin: 8
                clip: true
                visible: sheet.visibleRows.length > 0
                model: sheet.visibleRows
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: HouseScrollBar { flick: list }

                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    width: ListView.view.width
                    height: sheet.narrowPortrait
                        ? Math.max(150, phoneAction.visible ? sourceText.implicitHeight + 12 : 0)
                        : wideRow.implicitHeight
                    readonly property string dlState: sheet.rowState(row.modelData)
                    property bool deleteArmed: false

                    Loader {
                        id: wideRow
                        width: parent.width
                        active: !sheet.narrowPortrait
                        sourceComponent: SourceRow {
                            objectName: "comicWideSource_" + row.index
                            bookSource: true
                            rowIndex: row.index
                            source: ({
                                release: row.modelData.title,
                                addonName: row.modelData.sourceName || (row.modelData.site ? "" : qsTr("Torrent")),
                                site: row.modelData.site,
                                format: row.modelData.format,
                                language: row.modelData.language,
                                languages: row.modelData.languages,
                                sizeText: row.modelData.sizeText,
                                sizeBytes: row.modelData.sizeBytes,
                                seeders: row.modelData.seeders
                            })
                            metaDetails: [sheet.confidenceLabel(row.modelData.confidence),
                                row.modelData.coverage ? qsTr("FORMAT RANGE") : "",
                                (row.modelData.evidence || []).indexOf("ISSUES") >= 0 ? qsTr("ISSUES") : "",
                                row.modelData.uploader && Number(row.modelData.trustTier) <= 2
                                    ? qsTr("TRUSTED · %1").arg(row.modelData.uploader) : ""].filter(Boolean)
                            keyboardSelected: sourceKeyboard.activeFocus
                            copyAvailable: false
                            note: sheet.rowNote(row.modelData)
                            primaryObjectName: "comicSourceDownload"
                            primaryIcon: row.dlState === "done" ? "play" : "arrowDown"
                            primaryLabel: row.dlState === "done" ? qsTr("Open") : qsTr("Download")
                            cancelAvailable: sheet.issueBusy && row.dlState.length > 0
                            deleteAvailable: row.dlState === "done"
                            onActivated: sheet.selectRow(row.modelData)
                            onCancelRequested: sheet.cancelActive()
                            onDeleteRequested: sheet.deleteActive()
                        }
                    }

                    // Existing phone composition.
                    Rectangle {
                        visible: sheet.narrowPortrait
                        anchors.fill: parent
                        color: rowMa.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                    }

                    Rectangle {
                        id: srcBadge
                        visible: sheet.narrowPortrait
                        anchors.left: parent.left; anchors.leftMargin: sheet.narrowPortrait ? 14 : 26
                        anchors.verticalCenter: parent.verticalCenter
                        width: 54; height: 54; radius: 12
                        color: Qt.rgba(1, 1, 1, 0.05); border.width: 1; border.color: theme.edge
                        Text {
                            anchors.centerIn: parent
                            text: String(row.modelData.sourceName || "?").charAt(0).toUpperCase()
                            color: theme.ink; font.family: theme.display; font.pixelSize: 24; font.weight: Font.DemiBold
                        }
                    }

                    Column {
                        id: sourceText
                        visible: sheet.narrowPortrait
                        anchors.left: srcBadge.right; anchors.leftMargin: sheet.narrowPortrait ? 14 : 24
                        anchors.right: phoneAction.visible ? phoneAction.left : pickBtn.left
                        anchors.rightMargin: sheet.narrowPortrait ? 12 : 20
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
                                text: row.modelData.sourceName || "Torrent"
                                color: theme.ink; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                id: confidence
                                width: phoneAction.visible ? Math.min(implicitWidth, sourceHeading.width) : implicitWidth
                                x: sourceHeading.stacked ? 0 : providerName.width + sourceHeading.gap
                                y: sourceHeading.stacked ? providerName.height + 4 : Math.max(0, (providerName.height - height) / 2)
                                text: sheet.confidenceLabel(row.modelData.confidence)
                                color: sheet.confidenceColor(row.modelData.confidence)
                                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold; font.letterSpacing: 0.5
                                elide: Text.ElideRight
                            }
                        }
                        Text {
                            width: parent.width
                            text: row.modelData.title || ""
                            color: theme.ink; font.family: theme.ui; font.pixelSize: 14; elide: Text.ElideRight
                        }
                        // Restrained evidence: a FORMAT RANGE / coverage badge, an ISSUES
                        // badge, and an uploader-trust marker — the SAME gold evidence
                        // styling as the confidence label above, no new color/emoji.
                        Flow {
                            objectName: "comicSourceEvidence"
                            width: sheet.narrowPortrait ? sourceText.width : undefined
                            spacing: 7
                            Rectangle {
                                visible: !!row.modelData.coverage
                                width: sheet.narrowPortrait ? Math.min(covText.implicitWidth + 16, sourceText.width)
                                                            : covText.implicitWidth + 16
                                height: 20; radius: 6
                                color: Qt.rgba(0.94, 0.77, 0.29, 0.12); border.width: 1
                                border.color: Qt.rgba(0.94, 0.77, 0.29, 0.4)
                                Text {
                                    id: covText; anchors.centerIn: parent; text: "FORMAT RANGE"
                                    width: sheet.narrowPortrait ? Math.max(0, parent.width - 16) : undefined
                                    elide: sheet.narrowPortrait ? Text.ElideRight : Text.ElideNone
                                    color: theme.gold; font.family: theme.ui; font.pixelSize: 10
                                    font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                }
                            }
                            Rectangle {
                                visible: (row.modelData.evidence || []).indexOf("ISSUES") >= 0
                                width: sheet.narrowPortrait ? Math.min(issText.implicitWidth + 16, sourceText.width)
                                                            : issText.implicitWidth + 16
                                height: 20; radius: 6
                                color: Qt.rgba(1, 1, 1, 0.05); border.width: 1; border.color: theme.edge
                                Text {
                                    id: issText; anchors.centerIn: parent; text: "ISSUES"
                                    width: sheet.narrowPortrait ? Math.max(0, parent.width - 16) : undefined
                                    elide: sheet.narrowPortrait ? Text.ElideRight : Text.ElideNone
                                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 10
                                    font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                }
                            }
                            Rectangle {
                                visible: !!row.modelData.uploader && Number(row.modelData.trustTier) <= 2
                                width: sheet.narrowPortrait ? Math.min(upText.implicitWidth + 16, sourceText.width)
                                                            : upText.implicitWidth + 16
                                height: 20; radius: 6
                                color: Qt.rgba(0.94, 0.77, 0.29, 0.12); border.width: 1
                                border.color: Qt.rgba(0.94, 0.77, 0.29, 0.4)
                                Text {
                                    id: upText; anchors.centerIn: parent
                                    text: "TRUSTED · " + String(row.modelData.uploader || "")
                                    width: sheet.narrowPortrait ? Math.max(0, parent.width - 16) : undefined
                                    elide: sheet.narrowPortrait ? Text.ElideRight : Text.ElideNone
                                    color: theme.gold; font.family: theme.ui; font.pixelSize: 10
                                    font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                }
                            }
                        }
                        Text {
                            objectName: "comicSourceStatus_" + row.index
                            width: phoneAction.visible ? parent.width : implicitWidth
                            wrapMode: phoneAction.visible ? Text.Wrap : Text.NoWrap
                            text: {
                                var note = sheet.rowNote(row.modelData)
                                if (note.length) return note
                                var p = []
                                if (row.modelData.sizeText) p.push(String(row.modelData.sizeText))
                                if (row.modelData.seeders !== undefined) p.push("\u{1F464} " + row.modelData.seeders)
                                return p.join("   ·   ")
                            }
                            color: row.dlState.length ? theme.gold : theme.inkDimmer
                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        id: pickBtn
                        objectName: sheet.narrowPortrait ? "comicSourceDownload" : ""
                        visible: sheet.narrowPortrait
                        anchors.right: parent.right; anchors.rightMargin: sheet.narrowPortrait ? 14 : 30
                        anchors.verticalCenter: parent.verticalCenter
                        width: sheet.narrowPortrait ? 48 : 56
                        height: width; radius: width / 2; color: theme.gold
                        scale: rowMa.containsMouse ? 1.05 : 1.0
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        Text {
                            anchors.centerIn: parent
                            text: row.dlState === "done" ? "▸" : sheet.issueBusy && row.dlState.length ? "…" : "↓"
                            color: "#1a1306"
                            font.pixelSize: 18; font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        id: rowMa; anchors.fill: parent; hoverEnabled: true
                        visible: sheet.narrowPortrait
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sheet.selectRow(row.modelData)
                    }
                    // Phone: Cancel while this source downloads, Delete (asks once) when done.
                    Rectangle {
                        id: phoneAction
                        objectName: "comicSourcePhoneAction_" + row.index
                        visible: sheet.narrowPortrait && (row.dlState === "done" || (sheet.issueBusy && row.dlState.length > 0))
                        z: 2
                        anchors.right: pickBtn.left; anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44; height: width; radius: width / 2
                        color: row.deleteArmed ? Qt.rgba(0.94, 0.77, 0.29, 0.18) : "transparent"
                        border.width: 1; border.color: row.deleteArmed ? theme.gold : theme.edge
                        MediaControlIcon {
                            anchors.centerIn: parent; width: 16; height: 16
                            symbol: row.dlState === "done" ? "trash" : "cancel"
                            color: row.deleteArmed ? theme.gold : theme.inkDim
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                if (row.dlState !== "done") { sheet.cancelActive(); return }
                                if (!row.deleteArmed) { row.deleteArmed = true; phoneDisarm.restart(); return }
                                row.deleteArmed = false
                                sheet.deleteActive()
                            }
                        }
                        Timer { id: phoneDisarm; interval: 3000; onTriggered: row.deleteArmed = false }
                        Accessible.role: Accessible.Button
                        Accessible.name: row.dlState !== "done" ? qsTr("Cancel download")
                                         : row.deleteArmed ? qsTr("Tap again to delete") : qsTr("Delete download")
                    }
                    KeyboardAction {
                        id: sourceKeyboard
                        anchors.fill: parent
                        pointerEnabled: false
                        accessibleName: "Choose " + String(row.modelData.title || row.modelData.sourceName || "source")
                        onTriggered: sheet.selectRow(row.modelData)
                    }
                }
            }
            ScrollGlide { id: torrentSourcesGlide; flick: list }
        }

        // ---- inspecting: the automatic pack path is resolving metadata ----
        Item {
            anchors.fill: parent
            visible: sheet.selectionState === "inspecting"
            Column {
                anchors.centerIn: parent
                width: parent.width - 80
                spacing: 14
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter
                    text: "Inspecting pack…"
                    color: theme.ink; font.family: theme.display; font.pixelSize: 20; font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                    visible: !!(sheet.pendingRow && sheet.pendingRow.title)
                    text: sheet.pendingRow ? String(sheet.pendingRow.title || "") : ""
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                }
                Rectangle {
                    objectName: "comicTorrentCancelInspection"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(180, parent.width); height: 48; radius: 12
                    color: cancelInspectionAction.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                    border.width: 1; border.color: theme.edge
                    Text {
                        anchors.centerIn: parent; text: "Cancel"
                        color: theme.gold; font.family: theme.ui; font.pixelSize: 14
                    }
                    KeyboardAction {
                        id: cancelInspectionAction
                        anchors.fill: parent
                        accessibleName: "Cancel comic download"
                        onTriggered: sheet.cancelInspection()
                    }
                }
            }
        }

        // ---- archive picker (ambiguous manifest — pack candidates {index,path,bytes}) ----
        ComicTorrentArchivePicker {
            anchors.fill: parent
            visible: sheet.selectionState === "ambiguous"
            files: sheet.archiveFiles
            onArchiveChosen: (fileIndex) => sheet.chooseArchive(fileIndex)
        }

        // ---- incomplete: names the missing issues, never auto-downloads ----
        Item {
            anchors.fill: parent
            visible: sheet.selectionState === "incomplete"
            Column {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 40; anchors.rightMargin: 40
                anchors.verticalCenter: parent.verticalCenter
                spacing: 18
                Text {
                    width: parent.width
                    text: "This pack is missing issues this edition needs."
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 17; wrapMode: Text.WordWrap
                }
                Text {
                    width: parent.width
                    text: (sheet.missingIssues || []).join("   ·   ")
                    color: theme.gold; font.family: theme.ui; font.pixelSize: 14; wrapMode: Text.WordWrap
                }
                Row {
                    spacing: 14
                    Rectangle {
                        width: 190; height: 44; radius: 12
                        color: anotherMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
                        border.width: 1; border.color: theme.edge
                        Text { anchors.centerIn: parent; text: "Try another source"; color: theme.ink
                            font.family: theme.ui; font.pixelSize: 14 }
                        MouseArea { id: anotherMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.rejectIncomplete(false) }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Try another source"
                            onTriggered: sheet.rejectIncomplete(false) }
                    }
                    Rectangle {
                        width: 190; height: 44; radius: 12
                        color: manualMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
                        border.width: 1; border.color: theme.edge
                        Text { anchors.centerIn: parent; text: "Search manually"; color: theme.ink
                            font.family: theme.ui; font.pixelSize: 14 }
                        MouseArea { id: manualMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.rejectIncomplete(true) }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Search manually"
                            onTriggered: sheet.rejectIncomplete(true) }
                    }
                }
            }
        }

        // ---- combined: only a whole multi-edition archive covers this edition ----
        Item {
            anchors.fill: parent
            visible: sheet.selectionState === "combined"
            Column {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: 40; anchors.rightMargin: 40
                anchors.verticalCenter: parent.verticalCenter
                spacing: 18
                Text {
                    width: parent.width
                    text: "Only a combined archive covers this edition — it likely includes other editions too."
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 17; wrapMode: Text.WordWrap
                }
                Row {
                    spacing: 14
                    Rectangle {
                        width: 150; height: 44; radius: 12
                        color: combBackMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
                        border.width: 1; border.color: theme.edge
                        Text { anchors.centerIn: parent; text: "Go back"; color: theme.ink
                            font.family: theme.ui; font.pixelSize: 15 }
                        MouseArea { id: combBackMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.rejectCombined() }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Go back"
                            onTriggered: sheet.rejectCombined() }
                    }
                    Rectangle {
                        width: 260; height: 44; radius: 12
                        color: combGoMa.containsMouse ? theme.gold : Qt.rgba(0.94, 0.77, 0.29, 0.85)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Text { anchors.centerIn: parent; text: "Download whole archive anyway"; color: "#1a1306"
                            font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold }
                        MouseArea { id: combGoMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.confirmCombined() }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Download whole archive anyway"
                            onTriggered: sheet.confirmCombined() }
                    }
                }
            }
        }
    }

    // ── weak-match confirmation ──
    Item {
        anchors.fill: parent
        visible: sheet.confirmingWeak
        z: 40
        MouseArea { anchors.fill: parent }   // swallow clicks behind the prompt
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(560, parent.width - 2 * theme.margin)
            height: promptCol.implicitHeight + 56
            radius: 18
            color: Qt.rgba(0.08, 0.08, 0.09, 0.98)
            border.width: 1; border.color: theme.edge
            Column {
                id: promptCol
                anchors.left: parent.left; anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 28; anchors.rightMargin: 28
                spacing: 18
                Text {
                    width: parent.width
                    text: "This release does not closely match the collected edition."
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 17; wrapMode: Text.WordWrap
                }
                Text {
                    width: parent.width
                    visible: !!(sheet.pendingRow && sheet.pendingRow.title)
                    text: sheet.pendingRow ? String(sheet.pendingRow.title || "") : ""
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13; wrapMode: Text.WordWrap
                }
                Row {
                    anchors.right: parent.right
                    spacing: 14
                    Rectangle {
                        width: 120; height: 44; radius: 12
                        color: backMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
                        border.width: 1; border.color: theme.edge
                        Text { anchors.centerIn: parent; text: "Go back"; color: theme.ink
                            font.family: theme.ui; font.pixelSize: 15 }
                        MouseArea { id: backMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.cancelWeakSelection() }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Go back"
                            onTriggered: sheet.cancelWeakSelection() }
                    }
                    Rectangle {
                        width: 150; height: 44; radius: 12; color: caMa.containsMouse ? theme.gold : Qt.rgba(0.94, 0.77, 0.29, 0.85)
                        Behavior on color { ColorAnimation { duration: 140 } }
                        Text { anchors.centerIn: parent; text: "Choose anyway"; color: "#1a1306"
                            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold }
                        MouseArea { id: caMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: sheet.confirmWeakSelection() }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Choose source anyway"
                            onTriggered: sheet.confirmWeakSelection() }
                    }
                }
            }
        }
    }

    KeyboardScrollController {
        id: torrentSourcesKeys
        flick: list
        glide: torrentSourcesGlide
    }
}
