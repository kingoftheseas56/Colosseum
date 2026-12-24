// ReaderShell.qml — the reader component Biblio embeds on swap day (Task 16).
//
// Composition: the web Paper on the bottom, the native ReaderChrome (glass over
// paper — TASK 7) on top. The chrome stays hidden while you read and returns only when
// you reach for the top/bottom edge (or double-click / the book-open orientation beat),
// turns pages at the edges, and scrubs the gold rail; ReaderShell owns the wiring to
// the paper + the native stores. Keyboard turns (Right/Space/PageDown → next,
// Left/PageUp → prev, Esc → back) are handled IN-PAGE by the glue — the web view owns
// focus + keyboard (old-reader model) — and arrive here as semantic paper events
// ('escape', 'selectionCleared'); they NEVER wake the chrome (the naked surface's point).
//
// The RESUME SEAM (Task 6) is unchanged: every 'relocated' persists position to the
// SAME progress.json the old reader uses, and reopening returns to where you left off.
//
// [Agent 2 (Claude), biblio]
import QtQuick
import "Reader2Logic.js" as L
import "../BiblioApi.js" as BiblioApi
import "../AudiobookBridgeData.js" as Bridge
import "../audiobook/ChapterMatch.js" as ChapterMatch
import "../audiobook/AudiobookChapterLabels.js" as ChapterLabels
import "../Reader2ActivityHelpers.js" as AH   // Your Colosseum reading activity (Slice D8, CPP-PORT-CONTRACT.md §9 Lane D)

FocusScope {
    id: shell
    objectName: "bookReaderShell"   // test-only seam: Lanista qml-get reads bookPath/bookReady
    readonly property bool tvReader: shell.Window.window?.televisionMode === true
    readonly property string automationFocusedObject: paper.automationFocused ? paper.objectName : ""
    function focusTvTitleEntry() {
        if (!tvReader || !paper.visible || !paper.enabled) return false
        paper.focusPaper()
        return true
    }
    Keys.onPressed: event => {
        if (!tvReader || !paper.activeFocus || (event.modifiers & ~Qt.KeypadModifier)
                || chrome.anyPanelOpen || shell.dictShown || shell.footnoteShown || shell.selMenuShown) return
        switch (event.key) {
        case Qt.Key_Right: paper.next(); break
        case Qt.Key_Left: paper.prev(); break
        case Qt.Key_Down: if (appearance.flow === "scrolled") paper.next(); break
        case Qt.Key_Up: if (appearance.flow === "scrolled") paper.prev(); break
        case Qt.Key_Select:
        case Qt.Key_Enter:
        case Qt.Key_Return: if (!event.isAutoRepeat) chrome.focusTvControls(); break
        default: return
        }
        event.accepted = true
    }
    readonly property bool automationFocusedObjectFullyVisible:
        paper.automationFocused && paper.visible && paper.enabled
        && paper.width > 0 && paper.height > 0
    property string bookPath: ""
    readonly property bool shellWindowed:
        typeof WindowMode !== "undefined" && !!WindowMode.shellWindowed
    // Store key = the SHA1[:20] fingerprint of the path, NOT the raw path. The old
    // reader keyed progress/bookmarks/annotations by this (BookBridge::progressKey);
    // deriving it here is what makes positions/marks survive the swap (zero migration).
    // Reader2Bridge.bookKey mirrors that derivation byte-for-byte (both delegate to
    // BookStores::keyFor, the single shared formula).
    property string bookId: bookPath === "" ? ""
        : L.durableBookKey(Reader2Bridge.bookKey(bookPath), bookMeta, Qt.platform.os)
    signal closed()
    // Minimize (2026-07-18, Hemanth: "books should minimize too"): the embedder parks the
    // book as a taskbar session instead of closing it. Same flush-first discipline as goBack.
    signal minimized()
    signal fullscreenRequested()
    focus: true

    // ---- debug logging (Part C5) — OFF by default so a shipped embedding stays quiet; the
    // standalone harness flips it on. Gates the [shell]/[paper] event tracing (never ships spam).
    property bool readerDebug: false

    // ---- cross-book generation guard (Part B1; reworked in re-review #2) — QML ISSUES the
    // per-open `gen`: openAtResume bumps currentGen and passes it into paper.open, and the glue
    // echoes it on every book-scoped emit ('ready'/'relocated'/'error'/'searchResults'/
    // 'footnote'/'selection'/'highlightTapped'). Gates: 'ready' is honored only on EXACT gen
    // match (L.acceptReady — the old adopt-a-newer-ready rule let a queued superseded 'ready'
    // re-arm bookReady mid-switch); display/save events need bookReady AND a non-stale gen
    // (L.acceptBookEvent); 'error' routes through L.errorDisposition. A late event from book A
    // in flight over QWebChannel can't land in ANY window after we switched to B.
    property int currentGen: -1
    // ProfileStoreRuntime has its own lifecycle generation. Reader2 increments this
    // at the about-to-change boundary so a debounced save cannot cross profiles;
    // production paper events are required to carry the existing per-open `gen`.
    property int personalStateGeneration: 0
    readonly property bool personalStateSealed: !!Reader2Bridge.personalStateSealed
    readonly property bool requireStampedPaperEvents:
        Number(Reader2Bridge.personalStateGeneration) > 0
    // Has the CURRENT open reached 'ready'? Gates the failed-open surface (Part B3): an
    // 'error' BEFORE ready = the book won't open (show the surface); after ready it's an
    // operational error (a failed search/highlight) that just traces.
    property bool bookReady: false
    property bool openErrorShown: false
    property string openErrorText: ""

    // ---- progress-save debounce (Part B4) — coalesce rapid page turns into ONE store write
    // (~60ms after the last turn) instead of a JSON read+write per turn. The pending relocated
    // + one immutable ownership context are stashed; the timer (or an explicit flush on close /
    // book switch) writes them. Identity/path/metadata are captured together at relocation time.
    property var pendingSave: null
    property var pendingSaveContext: null

    // ---- Your Colosseum reading activity (Slice D8) ----
    // sessionId is a FRESH ProfileActivity.newSessionId() per book open (reset in the 'ready'
    // handler below, alongside every other per-book reset). activityState is the pure
    // baseline/completed bookkeeping AH.activityDecision() reads and returns a new copy of —
    // see qml/Reader2ActivityHelpers.js. Both are meaningless (and never read) until the first
    // accepted 'relocated' after 'ready', so no separate "book not open yet" guard is needed.
    property string activitySessionId: ""
    property var activityState: AH.freshState()

    // ---- chrome view-model (fed by paper 'ready' + 'relocated' events) ----
    property string bookTitle: ""
    property string bookAuthor: ""
    property string chapterLabel: ""
    property int percent: 0
    property int pageInChapter: 0
    property int pagesInChapter: 0
    property var chapterTicks: []
    // remembered position for the "Return to page N" ghost chip after a scrub/jump.
    property string lastCfi: ""
    property int lastPageInChapter: 0
    property string rememberedCfi: ""
    property bool returnVisible: false
    property string returnPageLabel: ""

    // ---- left-panel view-model (Task 8) ----
    // The raw toc array from 'ready' (each entry {index,label,href,fraction?}); the panel
    // renders it and the rail derives ticks from it. currentTocIndex tracks relocated so
    // the Contents pane can dim read rows + gold the current one. bookmarks/highlights are
    // loaded from the SHARED stores through Reader2Bridge (zero migration).
    property var bookToc: []
    property int currentTocIndex: -1
    property real lastFraction: 0
    readonly property alias lanistaPaper: paper
    // Is the current page real prose (vs a cover / full-image page)? From relocated.textPage.
    // The reading ruler only shows on text pages — a focus band over a cover image is a bug.
    property bool currentPageIsText: true
    property var bookmarks: []
    property var highlights: []

    // ---- selection / highlight view-model (Task 9, the pen) ----
    // Stashed from the paper's 'selection' / 'highlightTapped' event; drive the native
    // SelectionMenu popover. selMenuMode = "select" (a fresh selection: color/note/define/copy)
    // or "existing" (a tapped highlight: delete + re-color); existingHlId is the tapped
    // highlight's id in "existing" mode.
    property var selRect: ({ x: 0, y: 0, w: 0, h: 0 })
    property string selText: ""
    property string selCfi: ""
    property bool selMenuShown: false
    property string selMenuMode: "select"
    property string existingHlId: ""

    // ---- Define (dictionary) card view-model (Round 2) ----
    property bool dictShown: false
    property var dictRect: ({ x: 0, y: 0, w: 0, h: 0 })
    property string dictWord: ""
    property var dictEntries: []
    property string dictState: "loading"   // "loading" | "ok" | "empty"

    // ---- footnote card view-model (Round 2) ----
    property bool footnoteShown: false
    property var footnoteRect: ({ x: 0, y: 0, w: 0, h: 0 })
    property string footnoteText: ""
    // Keep the web view focused while the popover is up. QtWebEngine only DRAWS the selection
    // while the view has focus — on blur it hides the visual selection but keeps the DOM
    // selection (so no selectionchange fires, and the menu would float over an invisible
    // selection: the exact "selection gone but pop-up isn't" bug). Re-assert focus when the
    // menu opens; callLater beats any async focus-steal from the overlay arming.
    // Arc 41: once the native selection menu is shown it owns keyboard focus. ReaderShell
    // restores the paper only when that popover is dismissed.

    // Reload marks from the shared stores (on ready, on panel open, and after any change).
    function refreshMarks() {
        if (shell.bookPath === "" || shell.personalStateSealed) return
        var id = shell.bookId
        shell.bookmarks = Reader2Bridge.bookmarksGet(id)
        shell.highlights = Reader2Bridge.annotationsGet(id)
    }

    // Re-paint every stored highlight onto the paper (called after 'ready', once the
    // shared annotations are loaded). The glue's addHighlight is idempotent by id, so a
    // section reload / a repeat call never doubles a highlight. L.highlightRow normalizes
    // both reader2's write shape and the old annotations.json into { id, cfi, color }.
    function reapplyHighlights() {
        var list = shell.highlights || []
        for (var i = 0; i < list.length; i++) {
            var r = L.highlightRow(list[i])
            if (r.id !== "" && r.cfi !== "")
                paper.addHighlight({ id: r.id, cfi: r.cfi, color: r.color })
        }
    }

    // Dismiss the selection popover and drop the paper's live selection. Always hand
    // keyboard focus BACK to the web view: the Note editor grabs Qt focus (a TextEdit),
    // and hiding it doesn't return focus on its own — so without this, page-turn keys +
    // Esc silently die after using Note until you click the text. (The color/Copy/Delete
    // paths use MouseAreas, which never take focus, so there this is a harmless no-op.)
    function dismissSelectionMenu(restoreFocus) {
        shell.selMenuShown = false
        shell.selMenuMode = "select"
        shell.existingHlId = ""
        paper.clearSelection()
        if (restoreFocus !== false) Qt.callLater(function () { paper.focusPaper() })
    }

    // Persist a highlight for the CURRENT selection in `color`, with an optional `note`, and
    // paint it on the paper. The record shape satisfies BOTH readers: LeftPanel.highlightRow
    // reads cfi from value|cfi|locator.cfi, plus color/text/note/chapterLabel; the glue's
    // addHighlight needs { id, cfi, color }. annotationsSave (→ BookStores::listSave) STAMPS a
    // fresh id when absent AND returns the stored record, so we don't double-stamp — we read
    // the id back and hand that SAME id to the paper so re-apply/remove stay consistent across
    // a reopen. The Highlights pane renders `note` indented under the quote.
    function saveSelectionAnnotation(color, note) {
        if (shell.bookPath === "" || shell.selCfi === "") { shell.dismissSelectionMenu(); return }
        var rec = {
            cfi: shell.selCfi,          // read by highlightRow (and by us for addHighlight)
            value: shell.selCfi,        // the glue's annotation identity field (belt + suspenders)
            color: color,
            text: shell.selText,
            note: note,
            chapterLabel: shell.chapterLabel
        }
        var saved = Reader2Bridge.annotationsSaveForGeneration(
            shell.bookId, rec, Number(Reader2Bridge.personalStateGeneration))
        var id = (saved && saved.id !== undefined && saved.id !== null) ? String(saved.id) : ""
        if (id !== "") paper.addHighlight({ id: id, cfi: shell.selCfi, color: color })
        shell.refreshMarks()                                          // Highlights pane picks it up
        shell.dismissSelectionMenu()
    }
    // A color dot on a fresh selection → highlight in that color (no note).
    function applyHighlight(color) { shell.saveSelectionAnnotation(color, "") }
    // The Note editor's Save → a gold highlight carrying the note. (Picking a color closes the
    // menu, so Note always defaults to gold; the note is what the user came for.)
    function applyNote(note) { shell.saveSelectionAnnotation("#F0C24A", note) }

    // ---- existing-highlight actions (SelectionMenu mode "existing") ----
    // Re-color a tapped highlight: update its stored color in place (listSave replaces by id),
    // then repaint (remove + re-add so the overlayer re-draws in the new color).
    function recolorHighlight(color) {
        if (shell.existingHlId === "") { shell.dismissSelectionMenu(); return }
        var list = shell.highlights || []
        var rec = null
        for (var i = 0; i < list.length; i++) {
            if (String(L.highlightRow(list[i]).id) === shell.existingHlId) { rec = list[i]; break }
        }
        if (!rec) { shell.dismissSelectionMenu(); return }
        var cfi = L.highlightRow(rec).cfi
        var updated = {}
        for (var k in rec) updated[k] = rec[k]     // preserve every field
        updated.color = color
        Reader2Bridge.annotationsSaveForGeneration(
            shell.bookId, updated, Number(Reader2Bridge.personalStateGeneration))
        if (cfi !== "") {
            paper.removeHighlight(shell.existingHlId)
            paper.addHighlight({ id: shell.existingHlId, cfi: cfi, color: color })
        }
        shell.refreshMarks()
        shell.dismissSelectionMenu()
    }
    // Delete a tapped highlight from the store AND the paper. The empty-id guard matters:
    // BookStores::listDelete treats an empty id as "clear ALL for this book", so we only ever
    // call it with a real id.
    function deleteHighlight() {
        if (shell.existingHlId !== "") {
            Reader2Bridge.annotationsDeleteForGeneration(
                shell.bookId, shell.existingHlId, Number(Reader2Bridge.personalStateGeneration))
            paper.removeHighlight(shell.existingHlId)
            shell.refreshMarks()
        }
        shell.dismissSelectionMenu()
    }

    // ---- Define (dictionary) ----
    // Extract the first word of the selection and look it up (Wiktionary REST, C++ side). The
    // card opens in the loading state anchored at the selection; dictResult (below) fills it.
    function openDict() {
        var word = L.firstWord(shell.selText)
        if (word === "") { shell.dismissSelectionMenu(); return }
        shell.dictWord = word
        shell.dictEntries = []
        shell.dictState = "loading"
        shell.dictRect = shell.selRect
        shell.dictShown = true
        shell.dismissSelectionMenu(false)     // dictionary now owns focus; do not race it back to paper
        Reader2Bridge.dictLookup(word)
    }
    function dismissDict() {
        shell.dictShown = false
        Qt.callLater(function () { paper.focusPaper() })
    }
    function dismissFootnote() {
        shell.footnoteShown = false
        Qt.callLater(function () { paper.focusPaper() })
    }

    // ---- appearance (Task 10) ----
    // The CURRENT reader2 appearance (theme/font/size/lineHeight/margins/justify + the ruler
    // CONTROLS). Loaded from the SHARED settings.json `reader2` sub-object on 'ready' (courtesy-
    // seeded from the old reader's flat `theme` on first run), pushed to the paper as the first
    // paint, and re-pushed LIVE on every panel edit. Seeded to the ratified defaults until 'ready'.
    property var appearance: L.appearanceDefaults()
    // The WHOLE appearance store (PARITY 2026-07-24): { defaults, books } — per-book sparse
    // patches over a global default. `appearance` above stays THE effective object for this
    // book (what the panel binds and the paper renders); the store is the persistence truth.
    property var appearanceStore: ({ defaults: L.appearanceDefaults(), books: {} })

    // ---- search view-model (Task 11) ----
    // Fed by the paper's 'searchResults' event and handed to the SearchSheet through the
    // chrome. searchLastQuery is set only when results ARRIVE (not at submit), so the sheet's
    // empty state reads "Type to search" until a search returns, then "No results" if empty.
    property var searchResults: []
    property int searchCount: 0
    property bool searchCapped: false
    property string searchLastQuery: ""

    // Reset the search view-model (used when the sheet opens and when it closes).
    function resetSearch() {
        shell.searchResults = []
        shell.searchCount = 0
        shell.searchCapped = false
        shell.searchLastQuery = ""
    }

    // ---- read-along (Task 13) — the Audio tab + page/chapter sync ----
    // The ONE app-wide AudiobookSession is INJECTED by the embedder (Harness.qml here,
    // Main.qml on swap day): "one engine, many faces" (Hemanth 2026-07-13) — the reader is
    // a REMOTE that drives the shared session, never a second player. Null in a bare
    // instance; every read/drive below is guarded.
    property var audioSession: null
    property var audiobookCatalogue: typeof AudiobookCatalog !== "undefined" ? AudiobookCatalog : null
    property var audiobookDownloads: typeof Audiobooks !== "undefined" ? Audiobooks : null
    property var audiobookStreams: typeof AudiobookStreams !== "undefined" ? AudiobookStreams : null
    property var bookStreams: typeof BookStreams !== "undefined" ? BookStreams : null
    // On disk, or known to play from its torrent.
    function audioPlayable(key) {
        return !!key && ((!!audiobookDownloads && audiobookDownloads.isDownloaded(key))
            || (!!audiobookStreams && audiobookStreams.has(key)))
    }
    property var audioPairingStore: typeof AudioPairing !== "undefined" ? AudioPairing : null
    signal findAudiobookRequested(var bridge)
    signal openAudiobookPlayerRequested(string key, var bridge, var jump)
    property int audiobookRevision: 0
    readonly property var audioBridge: {
        audiobookRevision
        if (audiobookCatalogue) audiobookCatalogue.revision
        const meta = bookMeta || {}
        return Bridge.describe(audiobookCatalogue, audiobookDownloads,
            Object.assign({}, meta, { title: meta.title || bookTitle, author: meta.author || bookAuthor }),
            audioPairing, audiobookStreams)
    }
    readonly property bool readerAudioAvailable: audioAttached || !!audioBridge.workId || audioBridge.recordings.length > 0
    readonly property bool chapterBridgeEnabled: !!audiobookCatalogue
    readonly property var chapterAlignment: audioSessionLive && chapterBridgeEnabled
        ? ChapterMatch.match(audioSession.chapterModel, bookToc) : { aligned: false }
    readonly property bool audioFollowAllowed: readAlongAvailable || !chapterBridgeEnabled || chapterAlignment.aligned
    property string readAlongArrivalKey: ""
    property var readAlongJump: null
    readonly property string readAlongJumpOffer: readAlongJump
        ? qsTr("Jump to %1, where you're listening?").arg(readAlongJump.label) : ""
    readonly property var manualSyncPoint: {
        const points = audioPairing.manualSyncPoints || {}
        const point = points[audioRecordingKey]
        return point && typeof point.cfi === "string" && point.cfi.length > 0
            && Number.isInteger(point.fileIndex) && point.fileIndex >= 0
            && Number.isFinite(point.position) && point.position >= 0 ? point : null
    }
    readonly property bool canSaveManualSyncPoint: !personalStateSealed && bookReady && lastCfi !== ""
        && !!audioPairingStore && audioSessionLive && !!audioSession.syncPositionReady
    readonly property bool canJumpToManualSyncPoint: !personalStateSealed && bookReady && audioSessionLive
        && !!manualSyncPoint && manualSyncPoint.fileIndex < audioSession.files.length
    onChapterAlignmentChanged: applyReadAlongArrival()
    onCurrentTocIndexChanged: applyReadAlongArrival()
    onAudioFollowAllowedChanged: if (!audioFollowAllowed && followOn) setFollow(false)

    Connections {
        target: shell.audiobookDownloads && shell.audiobookDownloads.finished !== undefined
            ? shell.audiobookDownloads : null
        ignoreUnknownSignals: true
        function onFinished(key, path) { ++shell.audiobookRevision }
        function onRemoved(key) { ++shell.audiobookRevision }
    }
    Connections {
        target: shell.audiobookCatalogue
        ignoreUnknownSignals: true
        function onReadyChanged() { ++shell.audiobookRevision }
    }
    Connections {
        target: shell.audiobookStreams
        ignoreUnknownSignals: true
        function onChanged() { ++shell.audiobookRevision }
    }

    function applyReadAlongArrival() {
        if (!readAlongArrivalKey || !bookReady || currentTocIndex < 0 || !audioSessionLive
                || readAlongArrivalKey !== audioRecordingKey || !chapterAlignment.aligned) return
        readAlongArrivalKey = ""
        followOn = true
        const index = chapterAlignment.audioToEbook[audioSession.chapterIndex]
        const row = index !== currentTocIndex && bookToc[index]
        if (row && row.href) readAlongJump = { href: row.href, label: row.label, audioIndex: audioSession.chapterIndex }
    }

    function acceptReadAlongJump() {
        const jump = readAlongJump
        readAlongJump = null
        if (jump && audioFollowAllowed) {
            lastSyncedAudioChapter = jump.audioIndex
            paper.goTo(jump.href)
        }
    }

    function saveManualSyncPoint() {
        if (!canSaveManualSyncPoint) return
        const state = audioSession.captureState()
        if (!Number.isInteger(state.fileIndex) || state.fileIndex < 0 || state.fileIndex >= audioSession.files.length
                || !Number.isFinite(state.position) || state.position < 0) return
        const points = Object.assign({}, audioPairing.manualSyncPoints)
        points[audioRecordingKey] = { cfi: lastCfi, fileIndex: state.fileIndex, position: state.position }
        audioPairingStore.savePairing(bookId, Object.assign({}, audioPairing, { manualSyncPoints: points }))
    }

    function jumpToManualSyncPoint() {
        if (!canJumpToManualSyncPoint) return
        const point = manualSyncPoint
        // A chapter-follow seek would replace the manual timestamp after the page jump.
        followSyncTimer.stop()
        readAlongArrivalKey = ""
        setFollow(false)
        audioSession.markJumpOrigin()
        if (audioSession.seekToFilePosition(point.fileIndex, point.position))
            paper.goTo(point.cfi)
    }

    function primaryAudiobookAction() {
        if (audioAttached || audioBridge.recordings.length) chrome.openPanelTo("audio", "audioButton")
        else if (audioBridge.workId) findAudiobookRequested(audioBridge)
    }

    function openAudiobookPlayer() {
        if (!audioAttached) return
        let jump = null
        if (chapterAlignment.aligned) {
            const index = chapterAlignment.ebookToAudio[currentTocIndex]
            if (index !== undefined && index !== audioSession.chapterIndex)
                jump = { index: index, label: ChapterLabels.display(audioSession.chapterModel[index],
                                                                    index, qsTr("Chapter %1")) }
        }
        openAudiobookPlayerRequested(audioRecordingKey, audioBridge, jump)
    }

    function selectAudioRecording(key, remember) {
        const entry = audioBridge.recordings.find(row => row.recordingKey === key)
        if (!entry || !audioPairingStore || !bookId) return false
        if (remember !== false && audiobookDownloads.setDefaultRecording)
            audiobookDownloads.setDefaultRecording(audioBridge.pairKey, key)
        audioPairingStore.savePairing(bookId, {
            pairKey: audioBridge.pairKey, recordingKey: key,
            dirPath: audiobookDownloads.localAudiobook(key)
        })
        return true
    }

    function detachAudioRecording() {
        if (!audioAttached || !audioPairingStore || !bookId) return
        setFollow(false)
        readAlongArrivalKey = ""
        readAlongJump = null
        audioPairingStore.savePairing(bookId, { pairKey: audioPairKey, detached: true })
    }
    // "Follow my reading" — OFF by default; each book open resets it (set on 'ready').
    property bool followOn: false
    // Remember the last audiobook chapter we synced to, so a debounced page turn that maps
    // to the SAME chapter is a no-op (an m4b's currentIndex stays 0, so we can't rely on it).
    property int lastSyncedAudioChapter: -1

    // ---- read-along (Task 6): sentence/word alignment driven by the native engine ----
    readonly property bool canReadAndListen: audioAttached && !!audioSession && !personalStateSealed
        && /[.]epub$/i.test(bookPath) && typeof ReadAlong !== "undefined" && ReadAlong.available
    // A recording that was heard and is not this text, or that does not play, gives way to the next
    // one the host has. Kept timing means it matched before: that narrator stays.
    property var anotherRecording: null
    readonly property bool pairRefused: readAlongAvailable && audioSession?.activePairKey === syncRecording
        && (!!audioSession.loadError || (ReadAlong.error !== "" && ReadAlong.scanned > 0 && ReadAlong.buffered === 0))
    onPairRefusedChanged: if (pairRefused) Qt.callLater(function() {
        if (pairRefused && anotherRecording && !ReadAlong.hasSavedTiming(bookPath, syncFile)) anotherRecording(syncRecording)
    })
    function rememberNarration(enabled) {
        if (!audioPairingStore || !bookId || personalStateSealed || !audioRecordingKey) return
        const key = enabled ? audioRecordingKey : ""
        if (audioPairing.resumeNarration === key) return
        audioPairingStore.savePairing(bookId, Object.assign({}, audioPairing, {
            pairKey: audioPairKey, recordingKey: audioRecordingKey, resumeNarration: key
        }))
    }
    function shouldResumeNarration() {
        if (!canReadAndListen || audioPairing.recordingKey !== audioRecordingKey) return false
        if (audioPairing.resumeNarration !== undefined)
            return audioPairing.resumeNarration === audioRecordingKey
        // Legacy pairing alone only proves the recording was downloaded.
        if (typeof ReadAlong.hasSavedTiming !== "function" || typeof Progress === "undefined") return false
        const progress = Progress.get("audiobook", audioRecordingKey)
        const index = Number(progress?.resume?.fileIndex)
        if (!Number.isInteger(index) || index < 0 || progress.finished || progress.progress >= 1) return false
        const file = audiobookDownloads.localFiles(audioRecordingKey)[index]
        return !!file && ReadAlong.hasSavedTiming(bookPath, file)
    }
    onWidthChanged: if (chrome.cinema && bookReady) resizeNarration.restart()
    Timer {
        id: resizeNarration
        interval: 120
        onTriggered: {
            if (chrome.cinema && shell.bookReady && !shell.personalStateSealed)
                paper.setAppearance(L.appearanceToPaper(shell.appearance, true, true, shell.width))
        }
    }
    onReadAlongAvailableChanged: {
        if (bookReady && !personalStateSealed && bookPath)
            paper.setAppearance(L.appearanceToPaper(appearance, readAlongAvailable, chrome.cinema, shell.width))
    }
    property var switchReaderWindow: null
    function toggleReadAndListen() {
        if (!canReadAndListen) return
        if (switchReaderWindow) {
            switchReaderWindow(readAlongAvailable ? "" : audioRecordingKey)
            return
        }
        if (readAlongAvailable) {
            rememberNarration(false)
            stopSync()
            if (audioSessionLive && !audioSession.paused && !audioSession.loadError)
                audioSession.togglePlay()
        } else {
            syncRecording = audioRecordingKey
            if (!audioSessionLive) ensureAudioLoaded(true)
            else if (audioSession.loadError) audioSession.retryPlayback(true)
            Qt.callLater(startSync)
        }
        paper.focusPaper()
    }
    property string syncRecording: ""
    property string syncFile: ""
    property bool resumeSyncPlayback: true
    property bool syncPausePending: false
    property bool syncSeekHeld: false
    // A successful Play request only clears mpv's pause flag. Verify movement
    // separately, reopen once at the target, then leave control with the listener.
    Timer {
        id: seekProgress
        interval: 2000
        property real origin: 0
        property string file: ""
        property bool retried: false
        function arm(seconds) {
            file = shell.syncFile
            origin = seconds
            retried = false
            restart()
        }
        onTriggered: {
            const session = shell.audioSession
            if (session.streamed) return      // it is waiting for the torrent, not stuck
            if (!shell.canStartSync || ReadAlong.buffering || session.paused
                    || session.files[session.currentIndex] !== file || session.loadError
                    || session.duration - session.position < 0.5) return
            const delta = session.position - origin
            if (delta >= 0.15 || delta < -0.5) return
            if (retried) {
                console.warn("Read Along: playback still stationary after seek retry")
                return
            }
            retried = true
            console.warn("Read Along: reopening after stationary seek")
            session.loadIndex(session.currentIndex, false, origin, -1)
            restart()
        }
    }
    function pauseForSync() {
        if (audioSession.paused || syncPausePending) return
        // mpv acknowledges pause asynchronously. A cached match can arrive
        // before that acknowledgement, when play() would still be a no-op.
        syncPausePending = true
        audioSession.togglePlay()
    }
    property string syncSpine: ""
    readonly property bool readAlongAvailable: syncRecording !== "" && typeof ReadAlong !== "undefined"
    readonly property bool canStartSync: readAlongAvailable && bookReady && audioSessionLive
        && audioRecordingKey === syncRecording && audioSession.syncPositionReady && !personalStateSealed
    onCanStartSyncChanged: if (canStartSync) Qt.callLater(startSync)
    function startSync() {
        if (!canStartSync) return
        const file = audioSession.files[audioSession.currentIndex]
        if (!file || file === syncFile) return
        seekProgress.stop()
        syncSeekHeld = false
        syncPausePending = false
        resumeSyncPlayback = syncFile ? !audioSession.paused : !bookMeta?.parked
        syncFile = file
        rememberNarration(true)
        syncSpine = ""
        followOn = true
        lastPlayhead = null
        shell.refreshNarrationStyle()
        // Media3 can still report zero when the saved-position seek is in flight.
        const start = audioSession.resumeSeekTarget >= 0 ? audioSession.resumeSeekTarget
                    : audioSession.pendingResumeSec >= 0 ? audioSession.pendingResumeSec : audioSession.position
        ReadAlong.begin(bookId, bookPath, file, audioSession.currentIndex, Math.round(start*1000))
        // A prepared file can signal readyAt synchronously. Sending pause
        // then play in that same turn races the player's pause acknowledgement.
        if (ReadAlong.buffering) pauseForSync()
        const next = audioSession.files[audioSession.currentIndex + 1]
        if (next) ReadAlong.prepareNext(next)
    }
    function stopSync() {
        if (!readAlongAvailable) return
        seekProgress.stop()
        syncSeekHeld = false
        syncPausePending = false
        syncRecording = ""
        syncFile = ""
        readAlongFollowState = "following"
        pendingReadAlongJump = false
        chrome.seekNotice = ""
        followOn = false
        ReadAlong.stop()
        paper.clearReadAlong()
    }
    NarrationBuffer {
        id: syncBuffer
        anchors.fill: parent
        z: 2000
        visible: shell.readAlongAvailable && (shell.syncFile === "" || ReadAlong.buffering
                 || (pluto.item?.waitingForPage ?? false))
        title: shell.bookTitle || shell.bookMeta?.title || ""
        author: shell.bookAuthor || shell.bookMeta?.author || ""
        cover: shell.bookMeta?.cover || shell.audioCover
        scanned: shell.readAlongAvailable ? ReadAlong.scanned : 0
        buffered: shell.readAlongAvailable ? ReadAlong.buffered : 0
        error: shell.readAlongAvailable ? ReadAlong.error || shell.audioSession?.loadError || "" : ""
        onCancel: {
            shell.rememberNarration(false)
            shell.exitNarration()
            paper.focusPaper()
        }
    }
    // The persisted mode/enlargement ride in the SAME reader2 appearance store (appearance.readAlong).
    readonly property string readAlongMode: L.readAlongFrom(shell.appearance).mode
    readonly property real readAlongWordScale: L.readAlongFrom(shell.appearance).wordScale
    // Controller follow state mirror ("following"|"detached"); updated by followStateChanged.
    property string readAlongFollowState: "following"
    readonly property bool readAlongFollowDetached: shell.readAlongAvailable && shell.readAlongFollowState === "detached"
    // The last playhead identity we fed the controller — skip re-feeding an unchanged one.
    property var lastPlayhead: null
    // A committed seek's follow-up navigationRequested is a hard jump (navigate); a passive
    // follow move is a comfort-zone ensureVisible. This one-shot flag distinguishes them.
    property bool pendingReadAlongJump: false
    // Scrub-preview read-out (the aligned rail): active while dragging + the controller's label.
    property bool readAlongPreviewActive: false
    property string readAlongPreviewLabel: ""
    // Real audiobook chapter start offsets (ms) arrive in Task 12; null → nominal (position-as-
    // absolute, correct for the single-file m4b read-along case). Pure conversions consume it.
    property var audioChapterBoundsMs: null

    // The pairing Task 12 wrote for THIS book (keyed by shell.bookId). Reactive: it
    // re-evaluates when the book changes AND when the store bumps (an audiobook that
    // finishes downloading while the book is open auto-attaches → revision changes).
    property int audioPairingRev: audioPairingStore ? audioPairingStore.revision : 0
    property var audioPairing: shell.lookupPairing(shell.bookId, shell.audioPairingRev)
    function lookupPairing(id, rev) {
        if (id === "" || !audioPairingStore) return ({})
        return audioPairingStore.getPairing(id) || ({})
    }

    // The glue's QML-issued open generation is the primary stale-event fence. A
    // production bridge also has a non-zero profile generation, so an unstamped
    // paper callback is rejected there instead of being allowed to cross a profile
    // switch; standalone pre-generation harnesses keep their defensive legacy path.
    function acceptPaperBookEvent(p) {
        if (shell.bookPath === "" || shell.personalStateSealed) return false
        if (shell.requireStampedPaperEvents && !Number.isFinite(p && p.gen)) return false
        return L.acceptBookEvent(p ? p.gen : undefined, shell.currentGen, shell.bookReady)
    }
    function acceptPaperReady(p) {
        if (shell.bookPath === "" || shell.personalStateSealed) return false
        if (shell.requireStampedPaperEvents && !Number.isFinite(p && p.gen)) return false
        return L.acceptReady(p ? p.gen : undefined, shell.currentGen)
    }
    function paperErrorDisposition(p) {
        if (shell.bookPath === "" || shell.personalStateSealed) return "drop"
        if (shell.requireStampedPaperEvents && !Number.isFinite(p && p.gen)) return "drop"
        return L.errorDisposition(p ? p.gen : undefined, shell.currentGen, shell.bookReady)
    }
    readonly property string audioPairKey: audioBridge.pairKey
    readonly property string audioRecordingKey: audioPairing.detached ? ""
        : audioPlayable(audioPairing.recordingKey)
          ? String(audioPairing.recordingKey)
          : audioBridge.recordingKey
    // Attached = a pairing exists AND its audiobook can actually be played (a stale pairing
    // whose files were deleted must fall back to the unattached state, never a dead card).
    readonly property bool audioAttached: (audiobookRevision, shell.audioPlayable(shell.audioRecordingKey))
    // The bar talks directly to the session, unlike the old HUD's load-on-play signal.
    // Prepare this recording paused so it cannot control a different book's live session.
    onAudioAttachedChanged: prepareAudioTimer.restart()
    onAudioRecordingKeyChanged: {
        if (syncFile && audioRecordingKey !== syncRecording) stopSync()
        prepareAudioTimer.restart()
    }
    onAudioSessionChanged: prepareAudioTimer.restart()
    Timer {
        id: prepareAudioTimer
        interval: 0
        onTriggered: if (shell.audioAttached && !shell.audioSessionLive) shell.ensureAudioLoaded(true)
    }

    // The downloaded-audiobook index entry (title/author/fileCount) for the card BEFORE
    // the session loads. Recomputed on the same triggers as the pairing.
    property var audioEntry: shell.findAudioEntry(shell.audioRecordingKey, shell.audioPairingRev, shell.audiobookRevision)
    function findAudioEntry(pk, rev) {
        if (pk === "" || !audiobookDownloads) return ({})
        var list = audiobookDownloads.downloadedAudiobooks() || []
        for (var i = 0; i < list.length; i++)
            if (String(list[i].recordingKey || list[i].id) === pk) return list[i]
        return audiobookStreams ? audiobookStreams.entry(pk) : ({})
    }

    // The session is LIVE for THIS book when it's loaded and streaming our pairKey (it may
    // be streaming a DIFFERENT book — another reader/full player — in which case our
    // transport shows the idle state, never the other book's position).
    readonly property bool audioSessionLive: !!(shell.audioSession && shell.audioSession.ready
                                                && shell.audioSession.activePairKey === shell.audioRecordingKey
                                                && shell.audioPairKey !== "")

    // ---- card + transport props (fed to the chrome → LeftPanel Audio pane) ----
    readonly property string audioTitle:
        (shell.audioSessionLive && shell.audioSession.book && shell.audioSession.book.title)
            ? String(shell.audioSession.book.title)
        : (shell.audioEntry && shell.audioEntry.title) ? String(shell.audioEntry.title)
        : (shell.bookTitle !== "" ? shell.bookTitle : "Audiobook")
    readonly property url audioCover:
        (shell.audioSessionLive && shell.audioSession.book && shell.audioSession.book.cover)
            ? shell.audioSession.book.cover : ""
    readonly property int audioChapterCount:
        (shell.audioSessionLive && shell.audioSession.chapterModel)
            ? shell.audioSession.chapterModel.length
        : (shell.audioEntry && Number.isFinite(shell.audioEntry.fileCount)) ? shell.audioEntry.fileCount : 0
    // A total duration is only trustworthy for a single-file m4b (mpv knows the whole
    // book); a multi-file set would need every file probed, so we omit hours there.
    readonly property real audioTotalSec:
        (shell.audioSessionLive && !shell.audioSession.multiFile && shell.audioSession.duration > 0)
            ? shell.audioSession.duration : 0
    readonly property string audioMetaLine: L.audiobookMetaLine(shell.audioChapterCount, shell.audioTotalSec)

    readonly property string currentAudioChapterLabel:
        (shell.audioSessionLive && shell.audioSession.chapterModel
         && shell.audioSession.chapterIndex >= 0
         && shell.audioSession.chapterIndex < shell.audioSession.chapterModel.length)
            ? ChapterLabels.display(shell.audioSession.chapterModel[shell.audioSession.chapterIndex],
                                     shell.audioSession.chapterIndex, qsTr("Chapter %1"))
            : ""
    readonly property bool audioPlaying: shell.audioSessionLive && !shell.audioSession.paused
    readonly property string audioTimeLine: shell.audioSessionLive
        ? L.audiobookTimeLine(shell.currentAudioChapterLabel, shell.audioSession.position, shell.audioSession.duration)
        : "Press play to listen along"
    readonly property real audioProgress: (shell.audioSessionLive && shell.audioSession.duration > 0)
        ? shell.audioSession.position / shell.audioSession.duration : 0
    // The pill's scrub-rail flanks (TB2 parity): elapsed / total of the CURRENT stream.
    readonly property string audioPosLabel: shell.audioSessionLive ? L.fmtClock_(shell.audioSession.position) : ""
    readonly property string audioDurLabel: (shell.audioSessionLive && shell.audioSession.duration > 0)
        ? L.fmtClock_(shell.audioSession.duration) : ""
    // Numeric total (seconds) for the HUD scrub-tooltip's time readout (same source as audioDurLabel).
    readonly property real audioDurationSec: (shell.audioSessionLive && shell.audioSession.duration > 0)
        ? shell.audioSession.duration : 0
    // The shared session is the only speed owner, including before playback starts.
    readonly property real audioChosenSpeed: shell.audioSession ? shell.audioSession.speed : 1.0
    readonly property string audioSpeedLabel: L.speedLabel(shell.audioChosenSpeed)

    // ---- driving the shared session ----
    // A light book object for the session's Continue record (title/author).
    function audioSessionBook() {
        var e = shell.audioEntry || ({})
        return {
            title: (e.title ? String(e.title) : (shell.bookTitle !== "" ? shell.bookTitle : "Audiobook")),
            author: (e.author ? String(e.author) : shell.bookAuthor),
            cover: "",
            pairKey: shell.audioPairKey
        }
    }
    // Load the paired audiobook into the shared session if it isn't already streaming for
    // this book. openFor is IDEMPOTENT (same pairKey already live → no-op, stream untouched).
    // startPaused=true lands at the last spot paused (the Follow-on summon); false plays.
    function ensureAudioLoaded(startPaused) {
        if (!shell.audioSession || shell.audioRecordingKey === "") return false
        if (!audioPlayable(shell.audioRecordingKey)) return false
        shell.audioSession.openFor(shell.audioRecordingKey, shell.audioSessionBook(), startPaused === true)
        return !!shell.audioSession.ready
    }


    // Legacy ladder declaration retained for the engine's exact-order regression contract.
    // Runtime speed reads/cycling are owned exclusively by audioSession.
    readonly property var audioSpeeds: [1.0, 1.25, 1.5, 1.75, 2.0, 0.75]

    // Debounced read-along sync: a page turn restarts this; on fire it snaps the audiobook
    // to the chapter matching the current page (once, not per intermediate flip).
    Timer {
        id: followSyncTimer
        interval: 400
        onTriggered: shell.syncAudioToPage(false)
    }
    // Snap the audiobook to the chapter matching the current book page. Guards: Follow must
    // be on and the session live for this book; an unknown/degenerate match (-1) is skipped;
    // a match equal to the last-synced chapter is a no-op (no redundant seek). Preserves the
    // play/pause state (goToChapterKeepState) so following never force-plays a paused stream.
    function syncAudioToPage(immediate) {
        if (!shell.followOn || !shell.audioSessionLive) return
        if (chapterBridgeEnabled) {
            if (readAlongJump || !chapterAlignment.aligned) return
            const target = chapterAlignment.ebookToAudio[currentTocIndex]
            if (target === undefined || target === lastSyncedAudioChapter) return
            lastSyncedAudioChapter = target
            if (target !== audioSession.chapterIndex) audioSession.goToChapterKeepState(target)
            return
        }
        var chapters = shell.audioSession.chapterModel || []
        var ch = L.chapterFor(shell.currentTocIndex, shell.bookToc, chapters)
        if (ch < 0) return
        if (ch === shell.lastSyncedAudioChapter && !immediate) return
        shell.lastSyncedAudioChapter = ch
        shell.audioSession.goToChapterKeepState(ch)
    }
    // Follow switch → set state; turning ON loads (paused at last spot). When read-along is
    // AVAILABLE the direction inverts (Task 6): the PAGE follows the AUDIO via the controller
    // (feedPlayhead → paint), so we attach the controller instead of the old chapter-sync.
    // DORMANT keeps today's behavior exactly (audio follows the page: syncAudioToPage).
    function setFollow(on) {
        if (readAlongAvailable && !on) return
        if (chapterBridgeEnabled && !readAlongAvailable) {
            followOn = on && audioFollowAllowed
            if (!followOn) readAlongJump = null
            return
        }
        shell.followOn = on
        if (on) {
            shell.lastSyncedAudioChapter = -1        // force the first sync through (dormant path)
            shell.ensureAudioLoaded(true)
            if (shell.readAlongAvailable) {
                ReadAlong.returnToNarration()        // attach the controller to the live narration
                shell.readAlongFollowState = "following"
                shell.lastPlayhead = null
                shell.feedPlayhead()                 // seed it with the current audio position
            } else {
                shell.syncAudioToPage(true)          // dormant: audio follows the page (today)
            }
        }
    }

    // ---- read-along wiring (Task 6) — all gated on readAlongAvailable (dormant = untouched) ----
    // feedPlayhead: playback → controller. Only while following AND the controller is attached
    // ("following", not "detached" after a manual navigation). Converts (currentIndex, position)
    // to an absolute-ish audiobook ms and skips an unchanged playhead (pure decisions in L.*).
    function feedPlayhead() {
        if (!shell.readAlongAvailable || !shell.followOn) return
        // Manual browsing detaches page turns only. Keep matching the live
        // audio so Return to narration can immediately find the current word.
        if (!shell.audioSessionLive) return
        // Reloading a stalled recording briefly reports zero. Only feed confirmed
        // positions so this transient value cannot start a seek to the opening.
        if (!shell.audioSession.syncPositionReady || shell.audioSession.pendingResumeSec >= 0
                || shell.audioSession.resumeSeekTarget >= 0) return
        var idx = shell.audioSession.currentIndex
        var absMs = L.sessionToAbsMs(idx, shell.audioSession.position, shell.audioChapterBoundsMs)
        var next = { chapter: idx, absMs: absMs }
        if (!L.shouldEmitSetPlayhead(shell.lastPlayhead, next)) return
        shell.lastPlayhead = next
        ReadAlong.setPlayhead(shell.bookId, idx, absMs)
    }

    // The Audio-tab rail previews without seeking. Release owns the single seek;
    // preserve alignment/navigation hooks without reapplying the controller's echo.
    property bool audioCommitInProgress: false
    // LiveNarration.commitTime emits audioSeekRequested synchronously. If we
    // already moved the player, acknowledge the time without replaying the seek.
    function commitPlayerTime(file, ms) {
        audioCommitInProgress = true
        try { ReadAlong.commitTime(bookId, file, ms) }
        finally { audioCommitInProgress = false }
    }
    function dispatchScrub(phase, f) {
        if (!shell.audioSessionLive) return
        var session = shell.audioSession
        var fraction = Math.max(0, Math.min(1, f))
        var timeMs = L.sessionToAbsMs(session.currentIndex,
            session.position - session.chapterPosition + fraction * session.chapterDuration,
            shell.audioChapterBoundsMs)
        if (phase === "preview") {
            if (shell.readAlongAvailable) {
                ReadAlong.previewTime(shell.bookId, session.currentIndex, timeMs)
                shell.readAlongPreviewActive = true
            }
            return
        }
        session.markJumpOrigin()
        session.seekInChapter(fraction)
        shell.readAlongPreviewActive = false
        if (shell.readAlongAvailable) {
            shell.pendingReadAlongJump = true
            shell.commitPlayerTime(session.currentIndex, timeMs)
            if (shell.canStartSync && !ReadAlong.buffering && !session.paused)
                seekProgress.arm(timeMs / 1000)
        }
    }

    // LiveNarration resolves a location synchronously against the current audio file.
    // A miss must leave both the playhead and a detached reader untouched.
    property bool wordResolved: false
    function seekWord(location) {
        if (!audioSessionLive || !readAlongAvailable) return
        wordResolved = false
        ReadAlong.commitLocation(bookId, location)
        if (!wordResolved && chrome.cinema)
            chrome.showSeekNotice(qsTr("No timing for this word yet"))
    }
    function performControllerSeek(file, timeMs, play) {
        if (!audioSessionLive || file !== audioSession.currentIndex) return
        wordResolved = true
        chrome.seekNotice = ""
        audioSession.markJumpOrigin()
        audioSession.seekTo(timeMs / 1000)
        lastPlayhead = null
        followOn = true
        pendingReadAlongJump = true
        // A word click (commitLocation) only resolves a time. A skip is
        // already inside commitTime and will advance the controller on return.
        if (play) commitPlayerTime(file, timeMs)
        if (readAlongFollowDetached) ReadAlong.returnToNarration()
        if (play && !ReadAlong.buffering) audioSession.play()
        if (canStartSync && !ReadAlong.buffering && (play || !audioSession.paused))
            seekProgress.arm(timeMs / 1000)
    }

    // A single read-along mode/enlargement edit from the panel: merge into appearance.readAlong,
    // PERSIST under the same namespaced settings.reader2 (read-modify-write, never clobbering the
    // old reader's flat keys or the appearance fields), and LIVE-STYLE the paper.
    function refreshNarrationStyle() {
        const style = L.readAlongStyle(appearance)
        style.paused = !!audioSession?.paused
        paper.setReadAlongStyle(style)
    }
    // The experimental motion choice is session-only. Opening ordinary reading
    // or running without the switch must leave the saved shared reader style intact.
    property string plutoMotion: "Magnetic"
    readonly property var plutoAppearance: pluto.active
        ? L.mergeReadAlong(appearance, { motion: plutoMotion }) : appearance
    function applyReadAlongPatch(key, value) {
        if (pluto.active && key === "motion" && L.motionEffects.includes(value)) {
            plutoMotion = value
            return
        }
        if (shell.bookPath === "" || shell.personalStateSealed) return
        var patch = {}
        patch[key] = value
        if (key === "paper") patch.paperChosen = true
        if (key === "effect")
            patch.mode = ["highlight", "spotlight", "flow"].includes(value) ? "sentenceWord" : "word"
        shell.appearance = L.mergeReadAlong(shell.appearance, patch)
        shell.appearanceStore = L.applyStorePatch(shell.appearanceStore, shell.bookId,
                                                  "readAlong", L.readAlongFrom(shell.appearance))
        persistAppearanceStore()
        if (chrome.cinema && ["typeface", "paper", "size"].includes(key))
            paper.setAppearance(L.appearanceToPaper(shell.appearance, true, true, shell.width))
        if (shell.readAlongAvailable)
            shell.refreshNarrationStyle()
    }
    // Return to narration: re-attach the controller and re-seed it with the current playhead.
    function returnToNarration() {
        if (!shell.readAlongAvailable || !shell.canReadAndListen) return
        shell.followOn = true
        shell.resumeSyncPlayback = true
        shell.pendingReadAlongJump = true
        if (!shell.audioSessionLive) {
            shell.syncFile = ""
            shell.ensureAudioLoaded(true)
            Qt.callLater(shell.startSync)
            return
        }
        ReadAlong.returnToNarration()
        shell.readAlongFollowState = "following"
        shell.lastPlayhead = null
        shell.feedPlayhead()
        if (!ReadAlong.buffering && !shell.syncPausePending) {
            shell.audioSession.play()
            if (shell.canStartSync) seekProgress.arm(shell.audioSession.position)
        }
    }

    // Controller → shell: paint/navigate the paper, drive the session seek, mirror follow state.
    // The target guard (readAlongAvailable ? ReadAlong : null) means the ReadAlong id is NEVER
    // referenced when the prop is absent — dormant instances bind to a null target (inert).
    Connections {
        target: shell.readAlongAvailable ? ReadAlong : null
        function onHoldForSeek() {
            if (!shell.canStartSync) return
            seekProgress.stop()
            shell.syncSeekHeld = true
            shell.resumeSyncPlayback = !shell.audioSession.paused
            if (shell.resumeSyncPlayback) shell.pauseForSync()
            shell.pendingReadAlongJump = true
        }
        function onReadyAt(ms) {
            if (!shell.canStartSync) return
            shell.pendingReadAlongJump = true
            if (Math.abs(shell.audioSession.position * 1000 - ms) > 100)
                shell.audioSession.seekTo(ms/1000)
            if (shell.resumeSyncPlayback) {
                shell.audioSession.play()
                if (shell.syncSeekHeld) seekProgress.arm(ms / 1000)
            }
            shell.syncSeekHeld = false
            paper.focusPaper()
        }
        function onClearRequested() {
            paper.clearReadAlong()
            if (pluto.item) pluto.item.resting = true
        }
        function onPaintRequested(cue) {
            const speed = shell.audioSession?.speed || 1
            const timed = Object.assign({}, cue, { durationMs: cue.durationMs / speed || 0 })
            if (pluto.item) pluto.item.paint(timed)
            // The publication view owns CFI relocation. Only animate the visible renderer.
            if (!pluto.item?.visible && !pluto.item?.waitingForPage)
                paper.paintReadAlong(timed)
        }
        function onNavigationRequested(location) {
            if (shell.pendingReadAlongJump || shell.syncSpine !== location.spineHref) {
                shell.syncSpine = location.spineHref
                shell.pendingReadAlongJump = false
                paper.navigateReadAlong(location)
            }
            else paper.ensureReadAlongVisible(location)          // comfort-zone follow
        }
        function onAudioSeekRequested(chapter, timeMs, play) {
            if (!shell.audioCommitInProgress) shell.performControllerSeek(chapter, timeMs, play)
        }
        function onFollowStateChanged() { shell.readAlongFollowState = ReadAlong.followState }
        function onPreviewChanged() { shell.readAlongPreviewLabel = L.previewLabelFrom(ReadAlong.preview).line }
    }
    // Playback → controller: feed the playhead as the audio position/chapter/pause changes.
    Connections {
        target: shell.audioSession
        enabled: shell.readAlongAvailable
        function onPositionChanged() { shell.feedPlayhead() }
        function onCurrentIndexChanged() { Qt.callLater(shell.startSync); shell.feedPlayhead() }
        function onPausedChanged() {
            if (chrome.cinema) shell.refreshNarrationStyle()
            if (shell.audioSession.paused && !shell.syncPausePending) seekProgress.stop()
            if (shell.syncPausePending && shell.audioSession.paused) {
                shell.syncPausePending = false
                if (shell.canStartSync && !ReadAlong.buffering && shell.resumeSyncPlayback)
                    shell.audioSession.play()
            }
            shell.feedPlayhead()
        }
    }
    // Play/pause from the transport: toggle a live stream, else load-and-play this book's audiobook.
    function audioPlayToggle() {
        if (!shell.audioSession) return
        if (shell.audioSessionLive) shell.audioSession.togglePlay()
        else shell.ensureAudioLoaded(false)          // load + play
    }
    // Cycle the playback speed — works BEFORE play too (the choice persists shell-side
    // and is applied when the stream loads; live streams re-rate immediately).
    function audioCycleSpeed() {
        if (shell.audioSession) shell.audioSession.cycleSpeed()
    }
    // Chapter transport (the pill's ⏮ ⏭): live → clamped jump keeping play/pause state;
    // not live yet → load the stream (the jump lands via the pending-index seam below).
    function audioPrevChapter() {
        if (!shell.audioSessionLive) { shell.ensureAudioLoaded(false); return }
        var i = shell.audioSession.chapterIndex
        if (i <= 0) return
        shell.audioSession.markJumpOrigin()
        // While SYNCING (read-along on + following), a chapter skip converges on a controller
        // commit — one seek, and the page jumps to the new chapter's narration. Else: today.
        shell.audioSession.goToChapterKeepState(i - 1)
    }
    function audioNextChapter() {
        if (!shell.audioSessionLive) { shell.ensureAudioLoaded(false); return }
        var i = shell.audioSession.chapterIndex
        var n = (shell.audioSession.chapterModel || []).length
        if (i >= n - 1) return
        shell.audioSession.markJumpOrigin()
        shell.audioSession.goToChapterKeepState(i + 1)
    }
    // ---- the playlist (Audio tab lists every chapter/file like Contents lists chapters) ----
    // Live session → its chapterModel labels (m4b embedded chapters or the file set).
    // Not live → the downloaded set's FILENAMES (Hemanth: "with the filenames"), so the
    // list is there before the first play. audioPairingRev keeps it fresh across heals.
    readonly property var audioPlaylist: (shell.audioPairingRev, shell.audiobookRevision, (function() {
        if (shell.audioSessionLive) {
            var ch = shell.audioSession.chapterModel || []
            return ch.map(function(c, index) { return ChapterLabels.display(c, index, qsTr("Chapter %1")) })
        }
        if (!shell.audioAttached || !audiobookDownloads) return []
        const local = audiobookDownloads.localFiles(shell.audioRecordingKey)
        const names = local.length || !audiobookStreams ? local : audiobookStreams.names(shell.audioRecordingKey)
        return names.map(function(p, index) {
            return ChapterLabels.display({ kind: "file", label: p }, index, qsTr("Chapter %1"))
        })
    })())
    readonly property int audioCurrentIndex: shell.audioSessionLive ? shell.audioSession.chapterIndex : -1
    // Tap a playlist row: live → jump-and-play; cold → load, then the pending index lands
    // once the session reports ready (openFor is async — a blind jump would race it).
    property int audioPendingJump: -1
    function audioPlayAt(i) {
        if (shell.audioSessionLive) {
            if (i < 0 || i >= shell.audioSession.chapterModel.length) return
            shell.audioSession.markJumpOrigin()
            shell.audioSession.goToChapter(i)
            return
        }
        shell.audioPendingJump = i
        shell.ensureAudioLoaded(false)
    }
    Connections {
        target: shell.audioSession
        function onReadyChanged() {
            if (shell.audioPendingJump >= 0 && shell.audioSessionLive) {
                var i = shell.audioPendingJump
                shell.audioPendingJump = -1
                shell.audioSession.markJumpOrigin()
                if (i > 0) shell.audioSession.goToChapter(i)   // 0 = where openFor already landed
            }
        }
    }
    // Scrub the mini rail (fraction 0..1 → absolute seek).
    function audioSeekFraction(f) {
        if (shell.audioSessionLive && shell.audioSession.duration > 0)
            shell.audioSession.seekTo(shell.audioSession.duration * Math.max(0, Math.min(1, f)))
    }
    // volume rides the session's mpv (0..100 linear, player-house rule); the chrome speaks 0..1.
    // Dragging the rail above zero also unmutes — the player's "volume > 0 clears mute" manner.
    readonly property real audioVolume: shell.audioSessionLive
        ? Math.max(0, Math.min(1, shell.audioSession.volume / 100)) : 1
    readonly property bool audioMuted: shell.audioSessionLive ? !!shell.audioSession.mute : false
    function audioSetVolume(f) {
        if (!shell.audioSessionLive) return
        shell.audioSession.volume = Math.round(Math.max(0, Math.min(1, f)) * 100)
        if (shell.audioSession.volume > 0) shell.audioSession.mute = false
    }
    function audioToggleMute() {
        if (shell.audioSessionLive) shell.audioSession.mute = !shell.audioSession.mute
    }
    // Relative skip (±seconds) from the HUD transport pill. While syncing it converges on a
    // controller commit (the paint follows); dormant / not-following keeps today's direct seek.
    function audioSkip(sec) {
        if (!shell.audioSessionLive) return
        if (shell.readAlongAvailable && shell.followOn) {
            var absMs = L.sessionToAbsMs(shell.audioSession.currentIndex,
                                         Math.max(0, shell.audioSession.position + sec),
                                         shell.audioChapterBoundsMs)
            ReadAlong.commitTime(shell.bookId, shell.audioSession.currentIndex, absMs)
        } else {
            shell.audioSession.seekTo(Math.max(0, shell.audioSession.position + sec))
        }
    }

    // Commit a new store: recompute this book's effective appearance, persist, and paint.
    // The single sync point for the three appearance actions (patch / use-as-default / reset).
    function bookAppearance(store, settings) {
        const base = L.effectiveAppearance(store, shell.bookId)
        const entry = Reader2Bridge.progressGet(shell.bookId)
        return L.withBookPaper(base, entry?.reader4, settings?.reader4Defaults)
    }
    function commitAppearanceStore(newStore) {
        if (shell.bookPath === "" || shell.personalStateSealed) return
        shell.appearanceStore = newStore
        shell.appearance = bookAppearance(newStore, Reader2Bridge.settingsGet())
        persistAppearanceStore()
        paper.setAppearance(L.appearanceToPaper(shell.appearance, shell.readAlongAvailable, chrome.cinema, shell.width))
    }

    // A single appearance edit from the panel: route it through the STORE (applyStorePatch
    // tiers GLOBAL keys → defaults, others → this book's sparse patch), then commit. The ruler
    // fields ride along in the store but are ignored by appearanceToPaper — their overlay is Task 11.
    function applyAppearancePatch(key, value) {
        commitAppearanceStore(L.applyStorePatch(shell.appearanceStore, shell.bookId, key, value))
    }

    // "Use as default for all books": this book's look becomes the global default; books
    // Hemanth personally tuned keep their own patches.
    function applyUseAsDefault() {
        commitAppearanceStore(L.useAsDefaultStore(shell.appearanceStore, shell.bookId))
    }

    // "Reset appearance": drop this book's patch — it falls back to the default look.
    function applyResetBook() {
        commitAppearanceStore(L.resetBookStore(shell.appearanceStore, shell.bookId))
    }

    // Persist the whole store under settings.reader2 (READ-MODIFY-WRITE — the OLD reader's
    // flat keys elsewhere in settings.json are never clobbered).
    function persistAppearanceStore() {
        if (shell.bookPath === "" || shell.personalStateSealed) return
        var all = Reader2Bridge.settingsGet() || ({})
        all.reader2 = shell.appearanceStore
        Reader2Bridge.settingsSaveForGeneration(
            all, Number(Reader2Bridge.personalStateGeneration))
    }

    // Keyboard now lives IN-PAGE (paper_glue.js): the web view owns focus + keys, so a key
    // turns the page from inside the paper and never fights QML focus. Page-turn keys arrive
    // as nothing to route here (the glue calls the renderer directly); Esc and an
    // arrow-key-cleared selection arrive as the 'escape' / 'selectionCleared' paper events
    // handled in onPaperEvent below. (The old QML Keys.onPressed page-turn + selection-guard
    // handler was removed with this move.)

    // Refresh marks whenever the panel opens, so a change made elsewhere shows up.
    Connections {
        target: chrome
        function onPanelOpenChanged() { if (chrome.panelOpen) shell.refreshMarks() }
        // When the search sheet closes (Esc, toggle, tap a panel), drop the paper's search
        // highlight, reset the view-model, and hand keyboard focus BACK to the web view — the
        // sheet's TextInput held Qt focus (like the Note editor), so without this, page-turn
        // keys + Esc would silently die until you click the page.
        function onSearchOpenChanged() {
            if (!chrome.searchOpen) {
                paper.clearSearch()
                shell.resetSearch()
                Qt.callLater(function () { if (!chrome.restorePanelFocus()) paper.focusPaper() })
            }
        }
    }

    // Debounce that coalesces rapid page-turn saves (Part B4): restarted on each relocated,
    // fires ~60ms after the LAST turn to write the final position once.
    Timer {
        id: progressSaveTimer
        interval: 60
        onTriggered: shell.flushProgressSave()
    }
    // Your Colosseum reading activity (Slice D8, CPP-PORT-CONTRACT.md §9 Lane D) — called from
    // the 'relocated' handler for every ACCEPTED (current-generation, book-ready) relocation,
    // BEFORE the 60ms persistence debounce below. The decision itself is pure (AH.
    // activityDecision, in qml/Reader2ActivityHelpers.js); this only derives identity, shapes
    // the two possible facts, and sends them. sink/idf guards mean a missing ActivityStore or
    // an unidentifiable book (no metadata id AND no bookId) silently records nothing — §25:
    // activity is observational and must never affect reading itself.
    // Cover is intentionally left "" here (never bookMeta.cover): §15 bars local file/qrc/
    // absolute paths from an activity event's cover field, and Biblio's book covers are not
    // reliably a portable remote URL — omitting is the fail-closed choice, not a placeholder.
    function recordReadingActivity(p) {
        var sink = (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
        var idf = AH.biblioIdentityFor(shell.bookMeta, shell.bookId)
        if (!sink || !idf) return

        var relocation = {
            "cause": p.cause,
            "fraction": p.fraction,
            "percent": p.percent,
            "isFixedLayout": !!p.isFixedLayout,
            "pageInChapter": p.pageInChapter
        }
        var decision = AH.activityDecision(shell.activityState, relocation)
        shell.activityState = decision.newState

        var base = {
            "sessionId": shell.activitySessionId,
            "world": "biblio",
            "kind": idf.kind,
            "titleKey": idf.titleKey,
            "itemKey": idf.itemKey,
            "title": (shell.bookMeta && shell.bookMeta.title) ? String(shell.bookMeta.title) : shell.bookTitle,
            "itemLabel": shell.chapterLabel || "",
            "cover": "",
            "utcOffsetMinutes": -(new Date()).getTimezoneOffset(),
            "syncable": idf.syncable,
            "source": "reader2"
        }

        if (decision.emitReading) {
            var readingFact = {}
            for (var rk in base) readingFact[rk] = base[rk]
            readingFact.atMs = Date.now()
            readingFact.readingForm = decision.readingForm
            readingFact.pageKeys = decision.pageKeys
            readingFact.progressMicros = decision.progressMicros
            sink.recordReadingDelta(readingFact)
        }
        if (decision.emitCompletion) {
            var completionFact = {}
            for (var ck in base) completionFact[ck] = base[ck]
            completionFact.atMs = Date.now()
            completionFact.reason = "sequential_book_end"
            sink.recordCompletion(completionFact)
        }
    }

    // Write the pending progress NOW (timer fire, or an explicit flush on close / book switch).
    // No-op when nothing is pending. Same read-prev + L.progressRecord path as before; only the
    // TIMING moved off the per-event hot path.
    function flushProgressSave() {
        progressSaveTimer.stop()
        var pend = shell.pendingSave
        var ctx = shell.pendingSaveContext
        if (!pend || !ctx || ctx.bookId === "") {
            shell.pendingSave = null
            shell.pendingSaveContext = null
            return
        }
        // The about-to-change handler flushes while the old route is still active,
        // then advances personalStateGeneration. Any queued/late callback after
        // that boundary loses ownership and must not write into the new profile.
        if (!L.saveContextMatches(ctx, shell.personalStateGeneration,
                                  Number(Reader2Bridge.personalStateGeneration))) {
            shell.pendingSave = null
            shell.pendingSaveContext = null
            return
        }
        var prev = Reader2Bridge.progressGet(ctx.bookId)
        const record = L.progressRecord(prev, pend, ctx.bookPath)
        if (pend.reader4) {
            // A native word offset is not an EPUB CFI. Retain its entire locator.
            record.locator = prev?.locator || {}
            record.reader4 = pend.reader4
        }
        Reader2Bridge.progressSaveForGeneration(ctx.bookId, record, ctx.bridgeStateGeneration)
        // Feed the unified home Continue/resume row (old-reader parity — the swap dropped this
        // wire, so Continue went stale and never learned about fresh-reader sessions). Same
        // record shape the old reader wrote; resume carries {path, book} for openBookSession.
        // bookMeta is host-injected; the standalone harness has none and this quietly skips.
        // The metadata comes from the SAME relocation snapshot as id/path; never read live
        // shell.bookMeta here because Main may already have replaced it for the next book.
        if (typeof Progress !== "undefined" && ctx.bookPath !== "") {
            var m = ctx.bookMeta || ({})
            var fraction = Number.isFinite(pend.fraction) ? Math.min(1, Math.max(0, pend.fraction)) : 0
            const progressId = L.continueBookId(ctx)
            const previousCover = !m.cover && Progress.get ? Progress.get("book", progressId)?.cover : ""
            Progress.record({
                "id": progressId,
                "kind": "book",
                "caption": m.title || "Book",
                "title": m.title || "Book",
                "sub": (fraction > 0 ? Math.round(fraction * 100) + "%" : "Reading"),
                "cover": m.cover || previousCover || "",
                "c1": m.c1 !== undefined ? m.c1 : "#2a2440",
                "c2": m.c2 !== undefined ? m.c2 : "#15111f",
                "progress": fraction,
                "resume": L.progressResume(ctx, pend)
            })
        }
        shell.pendingSave = null
        shell.pendingSaveContext = null
    }

    // ProfileStoreRuntime calls this while the old Reader2 route still exists.
    // Flush that route first, then invalidate every QML/paper generation and scrub
    // all private reader state before the bridge seals the route. The shell stays
    // mounted for the host Loader but is hidden until Main opens a new book.
    function scrubForPersonalStateChange() {
        nativePaper.active = false
        shell.stopSync()
        shell.flushProgressSave()
        shell.personalStateGeneration += 1
        shell.currentGen = Math.max(1, shell.currentGen + 1)
        shell.bookReady = false
        shell.bookPath = ""
        shell.bookMeta = ({})
        shell.openErrorShown = false
        shell.openErrorText = ""
        shell.bookTitle = ""
        shell.bookAuthor = ""
        shell.chapterLabel = ""
        shell.percent = 0
        shell.pageInChapter = 0
        shell.pagesInChapter = 0
        shell.chapterTicks = []
        shell.lastCfi = ""
        shell.lastPageInChapter = 0
        shell.rememberedCfi = ""
        shell.returnVisible = false
        shell.returnPageLabel = ""
        shell.bookToc = []
        shell.currentTocIndex = -1
        shell.lastFraction = 0
        shell.currentPageIsText = true
        shell.bookmarks = []
        shell.highlights = []
        shell.selRect = ({ x: 0, y: 0, w: 0, h: 0 })
        shell.selText = ""
        shell.selCfi = ""
        shell.selMenuShown = false
        shell.selMenuMode = "select"
        shell.existingHlId = ""
        shell.dictShown = false
        shell.dictRect = ({ x: 0, y: 0, w: 0, h: 0 })
        shell.dictWord = ""
        shell.dictEntries = []
        shell.dictState = "loading"
        shell.footnoteShown = false
        shell.footnoteRect = ({ x: 0, y: 0, w: 0, h: 0 })
        shell.footnoteText = ""
        shell.appearanceStore = ({ defaults: L.appearanceDefaults(), books: {} })
        shell.appearance = L.appearanceDefaults()
        shell.resetSearch()
        shell.activitySessionId = ""
        shell.activityState = AH.freshState()
        shell.followOn = false
        shell.lastSyncedAudioChapter = -1
        shell.readAlongFollowState = "following"
        shell.lastPlayhead = null
        shell.readAlongPreviewActive = false
        shell.readAlongPreviewLabel = ""
        shell.pendingReadAlongJump = false
        shell.readAlongArrivalKey = ""
        shell.readAlongJump = null
        shell.audioChapterBoundsMs = null
        shell.audioPendingJump = -1
        if (chrome.anyPanelOpen) chrome.closeAnyPanel()
        paper.scrub()
        shell.visible = false
    }

    Connections {
        target: Reader2Bridge
        function onPersonalStateAboutToChange() {
            shell.scrubForPersonalStateChange()
        }
        function onPersonalStateChanged() {
            // A profile change never reopens the previous book. Main's next
            // openBook call makes the shell visible after a fresh authorization.
            if (shell.bookPath === "") shell.visible = false
        }
    }

    // Leave the reader: FLUSH any pending save first (so a page turn within the debounce window
    // isn't lost when the book closes), then tell the embedder. Used everywhere we'd emit closed().
    function exitNarration() {
        const owned = syncRecording && audioSession && audioSession.activePairKey === syncRecording
        stopSync()
        if (owned) audioSession.stop()
    }
    function goBack() { shell.exitNarration(); shell.flushProgressSave(); shell.closed() }
    // One Escape cascade shared by the web paper and the application-level shell shortcut.
    // Reader-local cards/panels always get the first press; only a clean reader leaves,
    // through goBack(), so the pending progress write is flushed before the session closes.
    function requestEscape() {
        if (nativePaper.item) { nativePaper.item.handleEscape(); return }
        if (shell.dictShown) shell.dismissDict()
        else if (shell.footnoteShown) shell.dismissFootnote()
        else if (shell.selMenuShown) shell.dismissSelectionMenu()
        else if (chrome.anyPanelOpen) chrome.closeAnyPanel()
        else if (shell.tvReader && chrome.awake) {
            chrome.hideTvControls()
            paper.focusPaper()
        } else shell.goBack()
    }
    // Minimize: flush the position, then let the embedder park the session (the resume seam
    // brings the book back to this exact page when the taskbar tile reopens it).
    function goMinimize() { shell.flushProgressSave(); shell.minimized() }
    Component.onDestruction: { shell.exitNarration(); shell.flushProgressSave() }

    // Windows loads a plugin. Android registers the same type in the application.
    readonly property var nativeModule: (Qt.platform.os === "windows" || Qt.platform.os === "android"
        || typeof BuiltinReader4 !== "undefined") && !tvReader
        ? Qt.createComponent("Reader4", "NativeReader", Component.PreferSynchronous, shell) : null
    readonly property bool nativeAvailable: nativeModule?.status === Component.Ready
        && (/[.]epub$/i.test(bookPath) || (Qt.platform.os === "android" && bookPath.startsWith("content://")))
        && !personalStateSealed && !readAlongAvailable
    readonly property bool nativeReaderActive: nativePaper.active && !!nativePaper.item
    function openNativeReader() {
        if (!nativeAvailable || nativePaper.active) return
        flushProgressSave()
        chrome.closeAnyPanel()
        nativePaper.context = L.progressSaveContext(bookId, bookPath, bookMeta)
        nativePaper.context.readAlongKey = ""
        nativePaper.context.personalStateGeneration = personalStateGeneration
        nativePaper.context.bridgeStateGeneration = Number(Reader2Bridge.personalStateGeneration)
        nativePaper.active = true
    }
    function startNativeReadAlong() {
        if (!nativePaper.active || !canReadAndListen) return
        if (switchReaderWindow) { flushProgressSave(); switchReaderWindow(audioRecordingKey); return }
        flushProgressSave()
        bookReady = false
        nativePaper.active = false
        toggleReadAndListen()
        if (paper.glueUp) openAtResume(bookPath)
    }
    Component { id: nativeRuler; RulerOverlay {} }
    Loader {
        id: nativePaper
        anchors.fill: parent
        z: 1000
        active: false
        property var context: null
        sourceComponent: active ? shell.nativeModule : null
        onLoaded: {
            if (Qt.platform.os === "android") item.assets = Qt.resolvedUrl("../../assets/")
            item.rulerComponent = nativeRuler
            item.bookDefaults = Reader2Bridge.settingsGet()?.reader4Defaults || {}
            item.bookPath = context.bookPath
            const previous = Reader2Bridge.progressGet(context.bookId)
            item.initialState = previous?.reader4 || {}
            if (Qt.platform.os === "android" && !previous?.reader4) {
                const old = previous?.locator || Reader2Bridge.progressGet(context.bookPath)?.locator
                item.resumeFraction = Number(old?.fraction || 0)
            }
            item.audioIcon = Qt.resolvedUrl("../../assets/icons/reader2/headphones.svg")
            item.paired = Qt.binding(() => shell.canReadAndListen)
            if (!item.openBook()) {
                console.warn("Reader 4 could not open EPUB. Trying the shared publication view.")
                active = false
                return
            }
            shell.bookReady = true
            shell.bookTitle = item.bookTitle
            console.info("Reader 4 native EPUB ready")
        }
        Connections {
            target: nativePaper.item
            function onLeave() { shell.goBack() }
            function onMinimize() { shell.goMinimize() }
            function onFullScreen() { shell.fullscreenRequested() }
            function onSaveDefaults(values) {
                const ctx = nativePaper.context
                if (!nativePaper.active || shell.personalStateSealed ||
                        !L.saveContextMatches(ctx, shell.personalStateGeneration,
                                              Number(Reader2Bridge.personalStateGeneration))) return
                const settings = Reader2Bridge.settingsGet() || {}
                settings.reader4Defaults = values
                Reader2Bridge.settingsSaveForGeneration(settings, ctx.bridgeStateGeneration)
            }
            function onListen() { shell.startNativeReadAlong() }
            function onUpdated(data, fraction, chapter) {
                const ctx = nativePaper.context
                if (!nativePaper.active || shell.personalStateSealed || ctx.bookPath !== shell.bookPath
                        || !L.saveContextMatches(ctx, shell.personalStateGeneration,
                                                 Number(Reader2Bridge.personalStateGeneration))) return
                shell.pendingSaveContext = ctx
                shell.pendingSave = {reader4:Object.assign({},data,{active:true}), fraction:fraction,
                    chapterTitle:chapter, percent:Math.floor(fraction*100), updatedAt:Date.now()}
                progressSaveTimer.restart()
            }
        }
    }

    ReaderPaper {
        id: paper
        running: shell.bookPath !== "" && !nativePaper.active && !shell.personalStateSealed
        visible: !nativePaper.active
        enabled: !nativePaper.active
        anchors.fill: parent
        opacity: pluto.item?.visible ? 0 : 1
        readerDebug: shell.readerDebug
        // Android: scene-based sheets need the foreign WebView hidden. Appearance uses
        // its own native overlay so the live page stays visible while settings change.
        covered: Qt.platform.os === "android" && (chrome.panelOpen || chrome.searchOpen
                 || chrome.narrationOpen || (shell.bookReady && syncBuffer.visible) || shell.openErrorShown)
        onGlueUpChanged: if (!nativePaper.active && glueUp && shell.bookPath !== "" && !shell.personalStateSealed)
                              shell.openAtResume(shell.bookPath)
        onPaperEvent: (name, p) => {
            if (nativePaper.active) return
            if (shell.bookPath === "" || shell.personalStateSealed) return
            if (shell.readerDebug) console.log("[shell]", name, JSON.stringify(p).slice(0, 160))

            if (name === "ready") {
                // Cross-book guard (re-review #2 rework): the only 'ready' honored is the one
                // stamped with the gen THIS shell issued in openAtResume (exact match — see
                // L.acceptReady). The old adopt-a-newer-ready rule is dead: a queued 'ready'
                // from a superseded slow open could carry a newer-than-adopted gen, get adopted,
                // and re-arm bookReady mid-switch. No adoption happens here anymore — currentGen
                // was set at issue time.
                if (!shell.acceptPaperReady(p)) return
                shell.bookReady = true                            // opened OK → later 'error' is operational, not a failed open
                shell.openErrorShown = false                      // clear any failed-open surface from a prior attempt
                // book identity + toc arrive here (before the first relocate).
                shell.bookTitle = (p.metadata && p.metadata.title) ? String(p.metadata.title) : ""
                shell.bookAuthor = L.authorText(p.metadata)
                shell.bookToc = (p.toc && Array.isArray(p.toc)) ? p.toc : []
                shell.currentTocIndex = -1                        // unknown until the first relocate
                shell.chapterTicks = L.railTicks(p.toc, (p.toc && p.toc.length) ? p.toc.length : 0)
                shell.refreshMarks()                              // load bookmarks/highlights from the shared stores
                shell.reapplyHighlights()                         // re-paint stored highlights onto the fresh paper
                // PARITY: adopt the store (legacy flat reader2 migrates silently), then paint
                // THIS book's effective appearance — defaults overlaid by its own patch.
                const readerSettings = Reader2Bridge.settingsGet()
                shell.appearanceStore = L.appearanceStore(readerSettings)
                shell.appearance = shell.bookAppearance(shell.appearanceStore, readerSettings)
                paper.setAppearance(L.appearanceToPaper(shell.appearance, shell.readAlongAvailable, chrome.cinema, shell.width))           // first paint = the persisted appearance
                shell.followOn = shell.readAlongAvailable
                shell.lastSyncedAudioChapter = -1                 // fresh book → no prior audio-chapter sync
                // Your Colosseum reading activity (Slice D8) — a fresh session + bookkeeping
                // per book open. The FIRST relocate after 'ready' (the resume/initial position)
                // always carries cause "programmatic" (paper_glue.js wraps view.init() in its
                // programmatic tag), so it seeds nothing here itself — activityState starting
                // fresh is enough; there is no earlier baseline for it to disturb.
                var actSink = (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
                shell.activitySessionId = (actSink && actSink.newSessionId) ? actSink.newSessionId() : ""
                shell.activityState = AH.freshState()
                // read-along per-book reset (Task 6) — all no-ops when dormant.
                shell.readAlongFollowState = "following"
                shell.lastPlayhead = null
                shell.readAlongPreviewActive = false
                shell.pendingReadAlongJump = false
                if (shell.readAlongAvailable) {
                    shell.refreshNarrationStyle()
                    Qt.callLater(shell.startSync)
                }
                chrome.wake()                                     // orientation beat: show briefly on open, recede after 3s idle
                paper.focusPaper()                                // the web view owns keys — focus it so keys work immediately
            } else if (name === "wakeNarration" || name === "toggleNarration") {
                if (!chrome.cinema || !shell.acceptPaperBookEvent(p)) return
                if (name === "wakeNarration") chrome.wake()
                else if (!chrome.anyPanelOpen && !ReadAlong.buffering) shell.audioPlayToggle()
            } else if (name === "toggleChrome") {
                // double-click on EMPTY paper space (glue). If an overlay is open, dismiss it
                // first (same cascade as Esc: pen cards → selection popover → panel/search),
                // so a double-click also hides the search sheet / a panel. Otherwise toggle
                // the chrome reveal.
                if (shell.dictShown) shell.dismissDict()
                else if (shell.footnoteShown) shell.dismissFootnote()
                else if (shell.selMenuShown) shell.dismissSelectionMenu()
                else if (chrome.anyPanelOpen) chrome.closeAnyPanel()
                else chrome.toggle()
            } else if (name === "escape") {
                shell.requestEscape()
            } else if (name === "footnote") {
                // Superseded open OR the pre-ready window (openBook fired, new 'ready' not yet
                // adopted — currentGen still the OLD book's, so the gen check alone can't tell)
                // → drop. (Codex re-review fix; see L.acceptBookEvent.)
                if (!shell.acceptPaperBookEvent(p)) return
                // A footnote/endnote link was tapped (the glue extracted its text). Show the
                // FootnoteCard near the anchor; the page does NOT navigate to the note.
                shell.footnoteText = (p.html !== undefined && p.html !== null) ? String(p.html) : ""
                shell.footnoteRect = (p.rect && typeof p.rect === "object") ? p.rect : ({ x: 0, y: 0, w: 0, h: 0 })
                if (shell.footnoteText !== "") shell.footnoteShown = true
                else if (shell.readerDebug) console.log("[shell] footnote had no extractable text — skipping card")
            } else if (name === "highlightTapped") {
                if (!shell.acceptPaperBookEvent(p)) return  // pre-ready / stale — no popover over the wrong book
                // An existing highlight was tapped (the glue guards against a selection-ending
                // click also firing this). Open the SelectionMenu in "existing" mode at its
                // rect: Delete (+ re-color dots). p.id is the annotation id; p.rect the anchor.
                var hid = (p.id !== undefined && p.id !== null) ? String(p.id) : ""
                if (hid !== "") {
                    shell.existingHlId = hid
                    shell.selText = ""
                    shell.selCfi = ""
                    shell.selRect = (p.rect && typeof p.rect === "object") ? p.rect : ({ x: 0, y: 0, w: 0, h: 0 })
                    shell.selMenuMode = "existing"
                    shell.selMenuShown = true
                }
            } else if (name === "selectionCleared") {
                // The underlying selection went away (clicked elsewhere, an arrow key turned
                // the page out from under the menu). Dismiss the popover so it never floats
                // over a stale/empty selection. Gen-gated too (re-review #3): a queued clear
                // from the PREVIOUS book must not dismiss a menu the current book just opened.
                if (!shell.acceptPaperBookEvent(p)) return
                // Android clears the DOM selection when the native note editor takes focus.
                // Keep its stashed text/CFI until Save or Cancel owns the draft's outcome.
                if (shell.selMenuShown && !(selectionMenu.nativeOverlay && selectionMenu.noteEditing))
                    shell.dismissSelectionMenu()
            } else if (name === "selection") {
                if (!shell.acceptPaperBookEvent(p)) return  // pre-ready / stale — no popover over the wrong book
                // text selected in the paper → stash it + open the SelectionMenu at its rect.
                // A new selection while the menu is up simply re-stashes (the menu repositions).
                shell.selText = (p.text !== undefined && p.text !== null) ? String(p.text) : ""
                shell.selCfi = (p.cfi !== undefined && p.cfi !== null) ? String(p.cfi) : ""
                shell.selRect = (p.rect && typeof p.rect === "object") ? p.rect : ({ x: 0, y: 0, w: 0, h: 0 })
                shell.selMenuMode = "select"
                shell.existingHlId = ""
                shell.selMenuShown = (shell.selText !== "")
            } else if (name === "searchResults") {
                if (!shell.acceptPaperBookEvent(p)) return  // superseded open or pre-ready window — drop
                // Hits from paper.search (the glue caps the payload at 300 + flags `capped`).
                // Stash them for the SearchSheet; set searchLastQuery HERE (on arrival) so the
                // sheet only shows "No results" once a search actually came back empty.
                shell.searchResults = (p.results && Array.isArray(p.results)) ? p.results : []
                shell.searchCount = Number.isFinite(p.count) ? p.count : shell.searchResults.length
                shell.searchCapped = !!p.capped
                shell.searchLastQuery = (p.query !== undefined && p.query !== null) ? String(p.query) : ""
            } else if (name === "error") {
                if (p.code === "renderer_lost" && Number(p.gen) === shell.currentGen)
                    shell.bookReady = false
                // Part B3 through L.errorDisposition (v2, QML-issued gens): only the error of
                // the open we ISSUED may act — pre-ready it's a failed open (surface), post-
                // ready it's operational (trace). Any other stamped gen is a superseded open's
                // error and drops; no adoption is needed since currentGen was set at issue time.
                var emsg = (p.message !== undefined && p.message !== null) ? String(p.message) : ""
                var disp = shell.paperErrorDisposition(p)
                if (disp === "open-fail") {
                    shell.openErrorText = emsg
                    shell.openErrorShown = true
                } else if (disp === "operational" && shell.readerDebug) {
                    console.log("[shell] operational error:", emsg)
                }   // 'drop' → the superseded book's error; ignore
            } else if (name === "relocated" && shell.bookPath !== "") {
                // Superseded open OR pre-ready window → ignore. The pre-ready half is the save
                // that mattered most (Codex re-review): bookPath is already the NEW book's when
                // openBook ran, so an old book's in-flight relocated accepted here would record
                // ITS position under the new book's progress entry.
                if (!shell.acceptPaperBookEvent(p)) return
                // --- chrome view-model (rail + top bar + Contents current row) ---
                if (p.cfi !== undefined && p.cfi !== null) shell.lastCfi = String(p.cfi)
                if (p.chapterTitle !== undefined) shell.chapterLabel = String(p.chapterTitle)
                if (Number.isFinite(p.percent)) shell.percent = p.percent
                var previousToc = shell.currentTocIndex
                if (Number.isFinite(p.tocIndex)) shell.currentTocIndex = p.tocIndex
                if (Number.isFinite(p.fraction)) shell.lastFraction = p.fraction
                if (typeof p.textPage === "boolean") shell.currentPageIsText = p.textPage
                if (Number.isFinite(p.pageInChapter)) { shell.pageInChapter = p.pageInChapter; shell.lastPageInChapter = p.pageInChapter }
                if (Number.isFinite(p.pagesInChapter)) shell.pagesInChapter = p.pagesInChapter

                // --- Your Colosseum reading activity (Slice D8) — BEFORE the persistence
                // debounce below, per CPP-PORT-CONTRACT.md §9 Lane D. Resume/persistence
                // semantics, the debounce, and the generation gate above are all untouched.
                shell.recordReadingActivity(p)

                // --- RESUME SEAM save (Task 6) — now DEBOUNCED (Part B4) ---
                // Stash the position + THIS book's identity and restart the 60ms timer, so a
                // burst of page turns writes the store once (a JSON read+write per turn was the
                // cost). Capturing id/path here (not at flush time) keeps a flush correct even if
                // the book switches before it fires. The .pragma logic can't touch Date, so we
                // stamp updatedAt now. flushProgressSave() (close / book switch) never loses the
                // final position.
                p.updatedAt = Date.now()
                shell.pendingSave = p
                shell.pendingSaveContext = L.progressSaveContext(shell.bookId, shell.bookPath, shell.bookMeta)
                // Capture the mode before exitNarration clears the live recording.
                shell.pendingSaveContext.readAlongKey = shell.syncRecording || ""
                shell.pendingSaveContext.personalStateGeneration = shell.personalStateGeneration
                shell.pendingSaveContext.bridgeStateGeneration = Number(Reader2Bridge.personalStateGeneration)
                progressSaveTimer.restart()

                // --- chapter-level follow (Task 13) — DORMANT-ONLY now (Task 6) ---
                // When read-along is available the direction inverts: the PAGE follows the
                // AUDIO via the controller (feedPlayhead), and USER page turns emit the paper's
                // 'manualNavigation' event → detachFollow. So the old "audio follows the page"
                // chapter-snap runs ONLY when read-along is absent — today's behavior, untouched.
                if (shell.chapterBridgeEnabled && !shell.readAlongAvailable) {
                    if (shell.followOn && previousToc >= 0 && previousToc !== shell.currentTocIndex
                            && (p.cause === "sequential" || p.cause === "jump")) {
                        if (shell.readAlongJump) shell.readAlongJump = null
                        else followSyncTimer.restart()
                    }
                } else if (!shell.readAlongAvailable && shell.followOn && shell.audioSessionLive) {
                    followSyncTimer.restart()
                }
            } else if (name === "alignedDoubleClick") {
                if (!shell.readAlongAvailable || !shell.acceptPaperBookEvent(p)) return
                shell.seekWord(p.location)
            } else if (name === "manualNavigation") {
                // A READER-initiated move (wheel/drag/page-turn/TOC/search/bookmark). Detach the
                // audio follow WITHOUT pausing — the paint freezes at the last trusted spot and
                // the "Return to narration" chip appears. Programmatic (controller) moves are
                // tagged in the glue and never emit this, so return-to-narration can't detach itself.
                if (!shell.readAlongAvailable) return
                if (!shell.acceptPaperBookEvent(p)) return
                ReadAlong.detachFollow()
            } else if (name === "readAlongRangeMissing") {
                // The painted cue's range isn't in the live DOM (the reader turned away). Clear
                // the stale paint; the controller re-navigates/repaints when following resumes.
                if (!shell.readAlongAvailable) return
                paper.clearReadAlong()
            }
        }
    }

    Loader {
        id: pluto
        anchors.fill: parent
        active: chrome.cinema && !shell.personalStateSealed && typeof PlutoReadAlong !== "undefined"
        sourceComponent: PlutoSurface {
            prefs: L.readAlongFrom(shell.plutoAppearance)
            pixels: L.readAlongSize(prefs.size, shell.width)
            matching: !shell.syncFile || ReadAlong.buffering
            paused: !!shell.audioSession?.paused || matching
            detached: shell.readAlongFollowDetached
            onVisibleChanged: if (visible) paper.clearReadAlong()
            onSeek: location => shell.seekWord(location)
            onWake: chrome.wake()
            onToggle: if (!chrome.anyPanelOpen && !ReadAlong.buffering) shell.audioPlayToggle()
            onDetach: ReadAlong.detachFollow()
        }
    }

    // The reading-ruler overlay (Task 11) sits BETWEEN the paper and the chrome: over the
    // page (dims it), under the interactive chrome. PURE PAINT — no MouseArea — so it can
    // never block text selection; its props come straight from shell.appearance's ruler
    // controls, and it repositions via the Appearance panel's "Band position" slider (yPct).
    RulerOverlay {
        id: rulerOverlay
        anchors.fill: parent
        // On only when the setting is enabled, the current page is real TEXT (not a cover /
        // full-image page — a focus band over a cover is a bug), AND no overlay is up (the
        // ruler recedes behind an open search sheet / panel / selection popover / pen card).
        on: !chrome.cinema && (shell.appearance ? !!shell.appearance.rulerOn : false)
            && shell.currentPageIsText
            && !chrome.anyPanelOpen && !shell.selMenuShown && !shell.dictShown && !shell.footnoteShown
        heightPx: (shell.appearance && Number.isFinite(shell.appearance.rulerHeightPx)) ? shell.appearance.rulerHeightPx : 92
        dimPct: (shell.appearance && Number.isFinite(shell.appearance.rulerDimPct)) ? shell.appearance.rulerDimPct : 42
        yPct: (shell.appearance && Number.isFinite(shell.appearance.rulerYPct)) ? shell.appearance.rulerYPct : 40
    }

    ReaderChrome {
        id: chrome
        visible: !nativePaper.active
        enabled: !nativePaper.active
        nativeReaderAvailable: shell.nativeAvailable && shell.bookReady
        onNativeReaderRequested: shell.openNativeReader()
        onTvBackRequested: shell.requestEscape()
        paperBackdrop: pluto.item?.visible ? pluto.item : paper
        anchors.fill: parent
        title: shell.bookTitle
        author: shell.bookAuthor
        chapterLabel: shell.chapterLabel
        percent: shell.percent
        pageInChapter: shell.pageInChapter
        pagesInChapter: shell.pagesInChapter
        ticks: shell.chapterTicks
        returnVisible: shell.returnVisible
        returnPageLabel: shell.returnPageLabel
        shellWindowed: shell.shellWindowed

        // left-panel data (Task 8)
        tocModel: shell.bookToc
        currentTocIndex: shell.currentTocIndex
        bookmarks: shell.bookmarks
        highlights: shell.highlights

        // Audio pane data (Task 13)
        audioSession: shell.audioSession
        audioAttached: shell.audioAttached
        ordinaryEpub: /[.]epub($|[?#])/i.test(shell.bookPath) && !shell.readAlongAvailable
        canReadAndListen: shell.canReadAndListen
        onReadAndListenToggled: shell.toggleReadAndListen()
        audiobookAvailable: shell.readerAudioAvailable
        audiobookDiscoverable: !!shell.audioBridge.workId
        audioFollowAllowed: shell.audioFollowAllowed
        audioDetached: !!shell.audioPairing.detached
        audioRecordings: shell.audioBridge.recordings
        audioRecordingKey: shell.audioRecordingKey
        readAlongJumpOffer: shell.readAlongJumpOffer
        manualSyncPointLabel: shell.manualSyncPoint
            ? qsTr("Jump to sync point (%1)").arg(L.fmtClock_(shell.manualSyncPoint.position)) : ""
        canSaveManualSyncPoint: shell.canSaveManualSyncPoint
        canJumpToManualSyncPoint: shell.canJumpToManualSyncPoint
        audioTitle: shell.audioTitle
        audioCover: shell.bookMeta?.cover || shell.audioCover
        audioMetaLine: shell.audioMetaLine
        followOn: shell.followOn
        audioPlaying: shell.audioPlaying
        audioTimeLine: shell.audioTimeLine
        audioProgress: shell.audioProgress
        audioSpeedLabel: shell.audioSpeedLabel
        audioPlaylist: shell.audioPlaylist
        audioCurrentIndex: shell.audioCurrentIndex
        audioPosLabel: shell.audioPosLabel
        audioDurLabel: shell.audioDurLabel
        audioDurationSec: shell.audioDurationSec
        audioVolume: shell.audioVolume
        audioMuted: shell.audioMuted

        // read-along Text Sync data (Task 6) — all inert while dormant (readAlongAvailable false)
        readAlongAvailable: shell.readAlongAvailable
        bookId: shell.bookId                       // resolves the Sync-status card to this book (Task 7)
        narrationPage: L.readAlongFrom(shell.plutoAppearance)
        readAlongMode: shell.readAlongMode
        readAlongWordScale: shell.readAlongWordScale
        readAlongEffect: L.readAlongFrom(shell.appearance).effect
        readAlongColour: L.readAlongFrom(shell.appearance).colour
        onReadAlongOptionPicked: (key, value) => shell.applyReadAlongPatch(key, value)
        readAlongPreviewActive: shell.readAlongPreviewActive
        readAlongPreviewLabel: shell.readAlongPreviewLabel
        readAlongFollowDetached: shell.readAlongFollowDetached

        // appearance panel data (Task 10)
        appearance: shell.plutoAppearance

        // search sheet data (Task 11)
        searchResults: shell.searchResults
        searchCount: shell.searchCount
        searchCapped: shell.searchCapped
        searchLastQuery: shell.searchLastQuery

        onBackRequested: shell.goBack()
        onMinimizeRequested: shell.goMinimize()
        onFullscreenRequested: shell.fullscreenRequested()
        onCloseRequested: shell.goBack()   // the X = same session-aware close as Back (flush + closed)
        onPrevRequested: paper.prev()
        onNextRequested: paper.next()
        onScrubbed: (f) => {
            // remember where we jumped FROM so the ghost chip can bring us back.
            shell.rememberedCfi = shell.lastCfi
            shell.returnPageLabel = String(shell.lastPageInChapter)
            shell.returnVisible = true
            paper.goTo(f)                                 // number → goToFraction
        }
        onReturnRequested: {
            if (shell.rememberedCfi !== "") paper.goTo(shell.rememberedCfi)   // cfi → goTo
            shell.returnVisible = false
        }
        // --- left panel (Task 8) ---
        // TOC / bookmark / highlight jumps go straight to the paper; the panel STAYS open.
        onTocActivated: (href) => paper.goTo(href)
        onBookmarkActivated: (cfi) => { if (cfi !== "") paper.goTo(cfi) }
        onHighlightActivated: (cfi) => { if (cfi !== "") paper.goTo(cfi) }
        onBookmarkDeleted: (id) => {
            // GUARD: an empty itemId means "CLEAR ALL bookmarks for this book" to
            // BookStores::listDelete — a malformed id-less record must never wipe the whole
            // set. Only delete a real id (siblings guard cfi !== "" the same way).
            if (id !== "") {
                Reader2Bridge.bookmarksDeleteForGeneration(
                    shell.bookId, id, Number(Reader2Bridge.personalStateGeneration))
                shell.refreshMarks()
            }
        }
        onTabSelected: (tab) => shell.refreshMarks()

        // --- Audio pane (Task 13): the reader drives the shared AudiobookSession ---
        onFollowToggled: (on) => shell.setFollow(on)
        onAudiobookRequested: shell.primaryAudiobookAction()
        onFindAudiobookRequested: if (shell.audioBridge.workId) shell.findAudiobookRequested(shell.audioBridge)
        onOpenAudiobookPlayerRequested: shell.openAudiobookPlayer()
        onDetachAudioRecordingRequested: shell.detachAudioRecording()
        onAudioRecordingPicked: (key) => shell.selectAudioRecording(key)
        onReadAlongJumpAccepted: shell.acceptReadAlongJump()
        onReadAlongJumpDismissed: shell.readAlongJump = null
        onSaveManualSyncPointRequested: shell.saveManualSyncPoint()
        onJumpToManualSyncPointRequested: shell.jumpToManualSyncPoint()
        onAudioPlayToggled: shell.audioPlayToggle()
        onAudioSpeedCycled: shell.audioCycleSpeed()
        onAudioSeekRequested: (f) => shell.audioSeekFraction(f)
        onAudioSkipRequested: (s) => shell.audioSkip(s)
        onAudioPrevChapterRequested: shell.audioPrevChapter()
        onAudioNextChapterRequested: shell.audioNextChapter()
        onAudioChapterPicked: (i) => shell.audioPlayAt(i)
        onAudioVolumeRequested: (f) => shell.audioSetVolume(f)
        onAudioMuteToggled: shell.audioToggleMute()

        // --- read-along (Task 6): the aligned scrub rail + Text Sync + Return to narration ---
        // The rail is split: hover/drag PREVIEWS (no seek), release COMMITS once. dispatchScrub
        // routes to the controller when available, a plain seek when dormant.
        onAudioScrubPreviewed: (f) => shell.dispatchScrub("preview", f)
        onAudioScrubCommitted: (f) => shell.dispatchScrub("commit", f)
        onReturnToNarrationRequested: shell.returnToNarration()
        onReadAlongModePicked: (m) => shell.applyReadAlongPatch("mode", m)
        onReadAlongScaleChanged: (s) => shell.applyReadAlongPatch("wordScale", s)

        // The bookmark icon = "bookmark THIS page" (per the mock). Write the SAME shape the
        // old reader's reader_bookmarks.js uses (locator{cfi,href,fraction} + label + snippet)
        // so marks survive the swap. No text snippet yet — that needs a paper round-trip to
        // pull the page's opening words; we use a "Page N of M" detail line for now (Task 9
        // area can enrich it). href comes from the current toc entry when known.
        onBookmarkRequested: {
            if (shell.bookPath === "" || shell.lastCfi === "") return
            var href = (shell.bookToc && shell.currentTocIndex >= 0 && shell.bookToc[shell.currentTocIndex])
                       ? String(shell.bookToc[shell.currentTocIndex].href || "") : ""
            var detail = shell.pagesInChapter > 0
                       ? ("Page " + shell.pageInChapter + " of " + shell.pagesInChapter) : ""
            var rec = {
                locator: { cfi: shell.lastCfi, href: href, fraction: shell.lastFraction },
                label: shell.chapterLabel,
                snippet: detail,
                page: shell.pageInChapter
            }
            Reader2Bridge.bookmarksSaveForGeneration(
                shell.bookId, rec, Number(Reader2Bridge.personalStateGeneration))
            shell.refreshMarks()
        }

        // Search sheet (Task 11). The icon click opens/toggles it; searchRequested fires as it
        // opens, so we reset the view-model + drop any prior search-highlight for a fresh sheet.
        onSearchRequested: { shell.resetSearch(); paper.clearSearch() }
        // Enter in the sheet → search the book; the glue caps the payload + flags `capped`,
        // and the hits arrive as the 'searchResults' paper event handled above.
        onSearchSubmitted: (q) => { if (q !== "") paper.search(q); else { shell.resetSearch(); paper.clearSearch() } }
        // A hit was clicked → jump there; the sheet STAYS OPEN so you can click through hits.
        onSearchResultActivated: (cfi) => { if (cfi !== "") paper.goTo(cfi) }
        // Appearance panel (Task 10): the chrome owns the right panel; each control edit lands
        // here → merge + persist (reader2 sub-object) + live-apply to the paper.
        onAppearanceEdited: (key, value) => shell.applyAppearancePatch(key, value)
        onAppearanceDefaultRequested: shell.applyUseAsDefault()
        onAppearanceResetRequested: shell.applyResetBook()
    }

    // The selection popover (Task 9, the pen). Declared near-LAST so it floats above the
    // chrome; bridge-free, driven by shell.sel* and reporting back via signals. Its own
    // backdrop dismisses on tap-outside; ReaderShell does the save/paint/copy/delete.
    SelectionMenu {
        id: selectionMenu
        anchors.fill: parent
        shown: shell.selMenuShown
        sel: shell.selRect
        mode: shell.selMenuMode
        // a color dot: highlight-in-color on a fresh selection, or re-color an existing one.
        onColorPicked: (color) => shell.selMenuMode === "existing"
                       ? shell.recolorHighlight(color) : shell.applyHighlight(color)
        onNoteSaved: (note) => shell.applyNote(note)
        onDefineRequested: shell.openDict()
        onDeleteRequested: shell.deleteHighlight()
        onCopyRequested: {
            if (shell.selText !== "") Clipboard.copy(shell.selText)   // exposed by main.cpp + the harness
            shell.dismissSelectionMenu()
        }
        onDismissed: shell.dismissSelectionMenu()
    }

    // The Define (dictionary) card. dictLookup is C++-side; dictResult (below) parses the
    // Wiktionary JSON into entries and flips the card to "ok"/"empty".
    DictCard {
        id: dictCard
        anchors.fill: parent
        shown: shell.dictShown
        anchorRect: shell.dictRect
        word: shell.dictWord
        entries: shell.dictEntries
        dictState: shell.dictState
        onDismissed: shell.dismissDict()
        onOpenExternal: {
            Qt.openUrlExternally("https://en.wiktionary.org/wiki/" + encodeURIComponent(shell.dictWord))
            shell.dismissDict()
        }
    }

    // The footnote/endnote peek card — text extracted by the glue, shown near the tap.
    FootnoteCard {
        id: footnoteCard
        anchors.fill: parent
        shown: shell.footnoteShown
        anchorRect: shell.footnoteRect
        text: shell.footnoteText
        onDismissed: shell.dismissFootnote()
    }

    // Failed-open surface (Part B3). A quiet centered message over the dead (black) paper when
    // the glue emits 'error' before the book became 'ready'. Declared top-most (last visible
    // item) so it covers the page; "Go back" (or Esc, when it holds focus) returns to the shelf.
    ReaderOverlay {
        anchors.fill: parent
        overlayActive: shell.openErrorShown
        nativeWindow: false
    Rectangle {
        id: openErrorView
        anchors.fill: parent
        visible: shell.openErrorShown
        color: Qt.rgba(Theme.scrim.r, Theme.scrim.g, Theme.scrim.b, 0.97)
        focus: shell.openErrorShown
        onVisibleChanged: if (visible) forceActiveFocus()
        Keys.onEscapePressed: shell.requestEscape()
        // swallow clicks + wheel so nothing reaches the dead paper beneath (declared FIRST → the
        // Column below sits on top and still gets its button clicks).
        ReaderKeyboardArea { anchors.fill: parent; onWheel: (w) => { w.accepted = true } }

        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 96, 440)
            spacing: 14

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Couldn't open this book"
                color: Theme.ink
                font.family: Theme.display
                font.pixelSize: 22
            }
            Text {
                width: parent.width
                visible: shell.openErrorText !== ""
                text: shell.openErrorText
                color: Theme.inkFaint
                font.family: Theme.ui
                font.pixelSize: 13
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: backLabel.width + 34
                height: 38
                radius: 19
                color: Theme.bar
                border.color: Theme.barBorder
                border.width: 1
                Text {
                    id: backLabel
                    anchors.centerIn: parent
                    text: "Go back"
                    color: backMa.containsMouse ? Theme.ink : Theme.inkDim
                    font.family: Theme.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: 14
                }
                ReaderKeyboardArea {
                    id: backMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: shell.goBack()
                }
            }
        }
    }

    }

    // Dictionary result from the native seam (Wiktionary REST). Parse the JSON to entries;
    // empty / not-ok → the card's quiet "no definition" state (with Open-in-Wiktionary).
    Connections {
        target: Reader2Bridge
        function onDictResult(word, json, ok) {
            if (word !== shell.dictWord) return          // ignore a stale/late reply
            var entries = ok ? L.dictParse(json) : []
            shell.dictEntries = entries
            shell.dictState = (entries && entries.length > 0) ? "ok" : "empty"
        }
    }

    // Streamed, then downloaded, or the other way round: the same edition is the same book, and its
    // place is where it was read last.
    function otherCopyProgress(path) {
        const book = shell.bookMeta
        if (!book?.editionId || typeof Progress === "undefined") return ({})
        const last = [Progress.get("book", book.editionId), Progress.get("book", "read-along:" + book.editionId)]
            .filter(row => row?.resume?.path).sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))[0]?.resume
        const streams = shell.bookStreams
        // One torrent can hold several titles.
        const sameTitle = book.editionTransport === "books" || BiblioApi.titleKey(last?.book?.title) === BiblioApi.titleKey(book.title)
        if (streams && sameTitle && last?.path && last.path !== path && last.book?.editionId === book.editionId
                && (streams.owns(book.editionId, last.path) || streams.owns(book.editionId, path))
                && last.path.split(".").pop() === path.split(".").pop())
            return Reader2Bridge.progressGet(Reader2Bridge.bookKey(last.path)) || ({})
        return ({})
    }
    function movedEditionProgress(path) {
        const book = shell.bookMeta
        if (!book || !book.editionId || typeof Progress === "undefined" || typeof LocalDownloads === "undefined")
            return ({})
        const location = LocalDownloads && LocalDownloads.location
        if (!location) return ({})
        const indexedPath = BiblioApi.downloadedEditionPath(book, typeof Books !== "undefined" ? Books : null,
            typeof BookTorrents !== "undefined" ? BookTorrents : null, Qt.platform.os === "android")
        const oldPath = L.movedEditionResumePath(book, Progress.get("book", book.editionId), path, indexedPath,
            function(previousPath) { return location.resolveLocalPath(previousPath) })
        if (!oldPath) return ({})
        const entry = Reader2Bridge.progressGet(Reader2Bridge.bookKey(oldPath))
        return entry && Object.keys(entry).length ? entry : Reader2Bridge.progressGet(oldPath)
    }

    // Resolve the saved resume position and open the book there. Read by the derived
    // key first; if that's empty, fall back to the RAW PATH key — the old reader wrote
    // some legacy entries under the literal path (get(book.id) then get(book.path)), so
    // mirroring that fallback lets those still resume. "" cfi = open at the start.
    function openAtResume(path) {
        if (path === "" || shell.personalStateSealed) return
        var entry = shell.otherCopyProgress(path)
        if (Object.keys(entry).length === 0)
            entry = Reader2Bridge.progressGet(shell.bookId)
        if (!entry || Object.keys(entry).length === 0)
            entry = Reader2Bridge.progressGet(path)       // raw-path fallback (old-reader parity)
        if (!entry || Object.keys(entry).length === 0)
            entry = shell.movedEditionProgress(path)
        // ISSUE this open's generation (re-review #2 rework): QML owns the counter and hands it
        // to the glue, which echoes it on every book-scoped emit. From this line on, the only
        // 'ready' this shell will honor is one stamped with exactly this gen — a queued 'ready'
        // from a superseded slow open can never be adopted again. bookReady drops here too (not
        // only in openBook) so the glue-reload path is equally gated.
        shell.currentGen = Math.max(1, shell.currentGen + 1)
        shell.bookReady = false
        // Authorize the paper to read ONLY this book (hardening) BEFORE handing it the path —
        // the untrusted paper can then pull this book's bytes and nothing else off disk.
        Reader2Bridge.setAuthorizedBook(path)
        const resume = shell.bookMeta?.resume
        const readingCfi = !shell.readAlongAvailable && resume?.readOnly && resume.path === path
                ? resume.readingCfi : ""
        paper.open(path, readingCfi || L.resumeCfiOf(entry), shell.currentGen)
    }

    // Catalog metadata for the open book ({title, author, pairKey?…}), injected by the host
    // (Main.qml's bookReaderLayer). Only the pairing SELF-HEAL below reads it — the shell's
    // own display identity still comes from the paper's 'ready' metadata. Optional: the
    // standalone harness injects nothing and the heal simply no-ops.
    property var bookMeta: ({})

    // PAIRING SELF-HEAL (2026-07-18): the book page's auto-attach passes the reader's bookId
    // at DOWNLOAD time — if the epub's local path wasn't resolved at that exact moment, the
    // attach silently never happened, and the Audio tab stayed dead even with the audiobook
    // fully on disk (the reported miss). The reader knows its own bookId and can derive the
    // SAME title|author pairKey Biblio keys audiobooks by — so on every open: pairing absent
    // + a downloaded audiobook matching this book's pairKey → write the missing pairing right
    // here. Timing-proof; revision-driven bindings light the Audio tab immediately.
    function healAudioPairing() {
        if (!audioPairing.pairKey && audioBridge.recordingKey)
            selectAudioRecording(audioBridge.recordingKey, false)
    }

    function openBook(path, readAlongKey) {
        nativePaper.active = false
        shell.flushProgressSave()          // don't lose the previous book's last position (Part B4)
        if (shell.personalStateSealed) {
            shell.scrubForPersonalStateChange()
            return
        }
        shell.visible = true
        shell.bookReady = false            // the new book hasn't reached 'ready' yet (Part B3 gate)
        shell.lastCfi = ""
        shell.currentTocIndex = -1
        shell.followOn = false
        shell.readAlongJump = null
        shell.exitNarration()
        const resume = shell.bookMeta?.resume
        if (!readAlongKey && resume?.readAlongKey && audioPlayable(resume.readAlongKey))
            readAlongKey = resume.readAlongKey
        if (readAlongKey && typeof ReadAlong !== "undefined" && ReadAlong.available && /[.]epub$/i.test(path))
            shell.syncRecording = readAlongKey
        shell.readAlongArrivalKey = shell.readAlongAvailable ? "" : readAlongKey || ""
        followSyncTimer.stop()
        shell.openErrorShown = false       // drop any prior failed-open surface
        shell.openErrorText = ""
        bookPath = path
        if (!readAlongKey || !selectAudioRecording(readAlongKey, false)) shell.healAudioPairing()
        // A missing recording must not start another narrator. Legacy opens
        // without an explicit mode keep the remembered pairing behavior.
        if (resume?.readAlongKey && syncRecording && audioRecordingKey !== syncRecording)
            stopSync()
        if (!switchReaderWindow && !readAlongKey && !resume?.readOnly && !resume?.readAlongKey && shouldResumeNarration())
            syncRecording = audioRecordingKey
        if (!readAlongKey && !shell.readAlongAvailable && !bookMeta?.openAudio
                && nativeAvailable) {
            // Android transfers legacy reading progress by fraction. Windows
            // retains the exact CFI on its existing surface until an explicit switch.
            const entry = Reader2Bridge.progressGet(shell.bookId)
            if (Qt.platform.os === "android" || entry?.reader4 || !(resume?.readingCfi || L.resumeCfiOf(entry)
                    || L.resumeCfiOf(shell.otherCopyProgress(path)) || L.resumeCfiOf(Reader2Bridge.progressGet(path)) || L.resumeCfiOf(shell.movedEditionProgress(path))))
                openNativeReader()
            if (nativePaper.active) return
        }
        if (paper.glueUp) shell.openAtResume(path)
    }

    function openAudioPanel() {
        chrome.openPanelTo("audio")
    }
}
