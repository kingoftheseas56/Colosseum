// ReaderShell.qml — the one door every EPUB opens through.
//
// Reading is Reader 4 (native/reader4), loaded by nativePaper. Read Along is the publication page
// (ReaderPaper) under ReaderChrome, painted by the narration. The shell owns what both share: the
// book's identity, its saved place, the audiobook pairing and the way out. PDFs use BiblioPdfReader.
//
// [Agent 2 (Claude), biblio]
import QtQuick
import "Reader2Logic.js" as L
import "../BiblioApi.js" as BiblioApi
import "../AudiobookBridgeData.js" as Bridge
import "../Reader2ActivityHelpers.js" as AH   // Your Colosseum reading activity (Slice D8, CPP-PORT-CONTRACT.md §9 Lane D)

FocusScope {
    id: shell
    objectName: "bookReaderShell"   // test-only seam: Lanista qml-get reads bookPath/bookReady
    readonly property bool tvReader: shell.Window.window?.televisionMode === true
    readonly property string automationFocusedObject: nativePaper.item?.activeFocus ? "nativeReader"
        : paper.automationFocused ? paper.objectName : ""
    function focusTvTitleEntry() {
        if (!tvReader) return false
        if (nativePaper.item) nativePaper.item.forceActiveFocus()
        else if (paper.visible && paper.enabled) paper.focusPaper()
        else return false
        return true
    }
    Keys.onPressed: event => {
        if (!tvReader || !paper.activeFocus || (event.modifiers & ~Qt.KeypadModifier) || chrome.anyPanelOpen) return
        switch (event.key) {
        case Qt.Key_Right:
        case Qt.Key_Down: paper.next(); break
        case Qt.Key_Left:
        case Qt.Key_Up: paper.prev(); break
        case Qt.Key_Select:
        case Qt.Key_Enter:
        case Qt.Key_Return: if (!event.isAutoRepeat) chrome.toggle(); break
        default: return
        }
        event.accepted = true
    }
    readonly property bool automationFocusedObjectFullyVisible: !!nativePaper.item?.activeFocus
        || paper.automationFocused && paper.visible && paper.enabled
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

    // ---- debug logging (Part C5) — OFF by default so the app stays
    // quiet. Gates the [shell]/[paper] event tracing (never ships spam).
    property bool readerDebug: false

    // ---- cross-book generation guard (Part B1; reworked in re-review #2) — QML ISSUES the
    // per-open `gen`: openAtResume bumps currentGen and passes it into paper.open, and the glue
    // echoes it on every book-scoped emit ('ready'/'relocated'/'error'). Gates: 'ready' is honored only on EXACT gen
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
    property string lastCfi: ""
    // Read Along's contents ({index,label,href,fraction?}) and where it is in them.
    property var bookToc: []
    property int currentTocIndex: -1
    property real lastFraction: 0
    // Test-only seams for qml/lanista/Biblio.js.
    readonly property alias lanistaPaper: paper
    readonly property alias lanistaNative: nativePaper.item

    // The reader2 appearance store holds the Read Along look (`readAlong`); its other fields are kept.
    property var appearance: L.appearanceDefaults()
    // The WHOLE appearance store (PARITY 2026-07-24): { defaults, books } — per-book sparse
    // patches over a global default. `appearance` above stays THE effective object for this
    // book (what the panel binds and the paper renders); the store is the persistence truth.
    property var appearanceStore: ({ defaults: L.appearanceDefaults(), books: {} })

    // ---- the book's audiobook ----
    // The ONE app-wide AudiobookSession is injected by Main: the reader drives it, and never owns a
    // second player.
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
    property int audiobookRevision: 0
    readonly property var audioBridge: {
        audiobookRevision
        if (audiobookCatalogue) audiobookCatalogue.revision
        const meta = bookMeta || {}
        return Bridge.describe(audiobookCatalogue, audiobookDownloads,
            Object.assign({}, meta, { title: meta.title || bookTitle, author: meta.author || bookAuthor }),
            audioPairing, audiobookStreams)
    }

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

    function selectAudioRecording(key, remember) {
        const entry = audioBridge.recordings.find(row => row.recordingKey === key)
        // A YouTube pairing is private to Read Along, outside the Listen source list.
        const youtube = !entry && audiobookStreams?.entry?.(key)?.sourceKind === "youtube"
        if ((!entry && !youtube) || !audioPairingStore || !bookId) return false
        if (remember !== false && audiobookDownloads.setDefaultRecording)
            audiobookDownloads.setDefaultRecording(audioBridge.pairKey, key)
        audioPairingStore.savePairing(bookId, {
            pairKey: audioBridge.pairKey, recordingKey: key,
            dirPath: youtube ? "" : audiobookDownloads.localAudiobook(key)
        })
        return true
    }

    property bool followOn: false

    // ---- read-along (Task 6): sentence/word alignment driven by the native engine ----
    readonly property bool canReadAndListen: audioAttached && !!audioSession && !personalStateSealed
        && /[.]epub$/i.test(bookPath) && typeof ReadAlong !== "undefined" && ReadAlong.available
    onWidthChanged: if (chrome.cinema && bookReady) resizeNarration.restart()
    Timer {
        id: resizeNarration
        interval: 120
        onTriggered: {
            if (chrome.cinema && shell.bookReady && !shell.personalStateSealed)
                paper.setAppearance(L.appearanceToPaper(shell.appearance, true, true, shell.width))
        }
    }
    property var switchReaderWindow: null
    // Reading and Read Along are two windows of the same book.
    function toggleReadAndListen() {
        if (!canReadAndListen || !switchReaderWindow) return
        flushProgressSave()
        switchReaderWindow(readAlongAvailable ? "" : audioRecordingKey)
    }
    property string syncRecording: ""
    property string syncFile: ""
    property bool firstHighlightPending: false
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
        resumeSyncPlayback = (syncFile || onlineRefreshing) ? !audioSession.paused : !bookMeta?.parked
        onlineRefreshing = false
        syncFile = file
        firstHighlightPending = true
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
            shell.exitNarration()
            shell.openNativeReader()
        }
    }
    // Controller follow state mirror ("following"|"detached"); updated by followStateChanged.
    property string readAlongFollowState: "following"
    readonly property bool readAlongFollowDetached: shell.readAlongAvailable && shell.readAlongFollowState === "detached"
    // The last playhead identity we fed the controller — skip re-feeding an unchanged one.
    property var lastPlayhead: null
    // A committed seek's follow-up navigationRequested is a hard jump (navigate); a passive
    // follow move is a comfort-zone ensureVisible. This one-shot flag distinguishes them.
    property bool pendingReadAlongJump: false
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
        if (syncFile && audioRecordingKey !== syncRecording) {
            stopSync()
            openNativeReader()
        }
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

    readonly property string audioTitle:
        (shell.audioSessionLive && shell.audioSession.book && shell.audioSession.book.title)
            ? String(shell.audioSession.book.title)
        : (shell.audioEntry && shell.audioEntry.title) ? String(shell.audioEntry.title)
        : (shell.bookTitle !== "" ? shell.bookTitle : "Audiobook")
    readonly property url audioCover:
        (shell.audioSessionLive && shell.audioSession.book && shell.audioSession.book.cover)
            ? shell.audioSession.book.cover : ""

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

    property bool audioCommitInProgress: false
    // LiveNarration.commitTime emits audioSeekRequested synchronously. If we
    // already moved the player, acknowledge the time without replaying the seek.
    function commitPlayerTime(file, ms) {
        audioCommitInProgress = true
        try { ReadAlong.commitTime(bookId, file, ms) }
        finally { audioCommitInProgress = false }
    }
    // The bar's rail: one seek, on release.
    function commitScrub(f) {
        if (!shell.audioSessionLive) return
        var session = shell.audioSession
        var fraction = Math.max(0, Math.min(1, f))
        var timeMs = L.sessionToAbsMs(session.currentIndex,
            session.position - session.chapterPosition + fraction * session.chapterDuration,
            shell.audioChapterBoundsMs)
        session.markJumpOrigin()
        session.seekInChapter(fraction)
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
                console.info("Read Along playback requested")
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
            if (shell.firstHighlightPending) {
                shell.firstHighlightPending = false
                console.info("Read Along first highlight requested")
            }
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

    function bookAppearance(store, settings) {
        const base = L.effectiveAppearance(store, shell.bookId)
        const entry = Reader2Bridge.progressGet(shell.bookId)
        return L.withBookPaper(base, entry?.reader4, settings?.reader4Defaults)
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
        shell.lastCfi = ""
        shell.bookToc = []
        shell.currentTocIndex = -1
        shell.lastFraction = 0
        shell.appearanceStore = ({ defaults: L.appearanceDefaults(), books: {} })
        shell.appearance = L.appearanceDefaults()
        shell.activitySessionId = ""
        shell.activityState = AH.freshState()
        shell.followOn = false
        shell.readAlongFollowState = "following"
        shell.lastPlayhead = null
        shell.pendingReadAlongJump = false
        shell.audioChapterBoundsMs = null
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
    // An open panel gets the first press; only a clean reader leaves.
    function requestEscape() {
        if (nativePaper.item) { nativePaper.item.handleEscape(); return }
        if (chrome.anyPanelOpen) chrome.closeAnyPanel()
        else shell.goBack()
    }
    // Minimize: flush the position, then let the embedder park the session (the resume seam
    // brings the book back to this exact page when the taskbar tile reopens it).
    function goMinimize() { shell.flushProgressSave(); shell.minimized() }
    Component.onDestruction: { shell.exitNarration(); shell.flushProgressSave() }

    // Windows loads a plugin. Android registers the same type in the application.
    readonly property var nativeModule: (Qt.platform.os === "windows" || Qt.platform.os === "android"
        || typeof BuiltinReader4 !== "undefined")
        ? Qt.createComponent("Reader4", "NativeReader", Component.PreferSynchronous, shell) : null
    readonly property bool nativeAvailable: nativeModule?.status === Component.Ready
        && (/[.]epub$/i.test(bookPath) || (Qt.platform.os === "android" && bookPath.startsWith("content://")))
        && !personalStateSealed && !readAlongAvailable
    readonly property bool nativeReaderActive: nativePaper.active && !!nativePaper.item
    function showOpenError(text) {
        openErrorText = text
        openErrorShown = true
    }
    function openNativeReader() {
        if (nativePaper.active || !bookPath || personalStateSealed) return
        if (!nativeAvailable) {
            showOpenError(nativeModule?.status === Component.Ready
                ? qsTr("Colosseum reads EPUB and PDF books. This one is in another format.")
                : qsTr("This copy of Colosseum is missing its reader. Install Colosseum again to get it back."))
            return
        }
        bookReady = false
        flushProgressSave()
        chrome.closeAnyPanel()
        nativePaper.context = L.progressSaveContext(bookId, bookPath, bookMeta)
        nativePaper.context.readAlongKey = ""
        nativePaper.context.personalStateGeneration = personalStateGeneration
        nativePaper.context.bridgeStateGeneration = Number(Reader2Bridge.personalStateGeneration)
        nativePaper.active = true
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
            const previous = shell.savedProgress(context.bookPath)
            item.initialState = previous.reader4 || {}
            // A place from before Reader 4, or from Read Along, carries over as a share of the book.
            if (!previous.reader4) item.resumeFraction = Number(previous.locator?.fraction || 0)
            item.audioIcon = Qt.resolvedUrl("../../assets/icons/reader2/headphones.svg")
            item.paired = Qt.binding(() => shell.canReadAndListen)
            if (!item.openBook()) {
                console.warn("Reader 4 could not open EPUB")
                active = false
                shell.showOpenError(qsTr("The file looks damaged. Try another edition from Sources."))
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
            function onListen() { shell.toggleReadAndListen() }
            function onUpdated(data, fraction, chapter) {
                const ctx = nativePaper.context
                if (!nativePaper.active || shell.personalStateSealed || ctx.bookPath !== shell.bookPath
                        || !L.saveContextMatches(ctx, shell.personalStateGeneration,
                                                 Number(Reader2Bridge.personalStateGeneration))) return
                shell.lastFraction = fraction
                shell.percent = Math.floor(fraction*100)
                shell.chapterLabel = chapter
                shell.pendingSaveContext = ctx
                shell.pendingSave = {reader4:Object.assign({},data,{active:true}), fraction:fraction,
                    chapterTitle:chapter, percent:Math.floor(fraction*100), updatedAt:Date.now()}
                progressSaveTimer.restart()
            }
        }
    }

    ReaderPaper {
        id: paper
        running: shell.readAlongAvailable && shell.bookPath !== "" && !shell.personalStateSealed
        visible: !nativePaper.active
        enabled: !nativePaper.active
        anchors.fill: parent
        opacity: pluto.item?.visible ? 0 : 1
        readerDebug: shell.readerDebug
        // Android: scene-based sheets need the foreign WebView hidden.
        covered: Qt.platform.os === "android" && (chrome.narrationOpen
                 || (shell.bookReady && syncBuffer.visible) || shell.openErrorShown)
        onGlueUpChanged: if (shell.readAlongAvailable && glueUp && shell.bookPath !== "" && !shell.personalStateSealed)
                              shell.openAtResume(shell.bookPath)
        onPaperEvent: (name, p) => {
            if (!shell.readAlongAvailable || shell.bookPath === "" || shell.personalStateSealed) return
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
                // PARITY: adopt the store (legacy flat reader2 migrates silently), then paint
                // THIS book's effective appearance — defaults overlaid by its own patch.
                const readerSettings = Reader2Bridge.settingsGet()
                shell.appearanceStore = L.appearanceStore(readerSettings)
                shell.appearance = shell.bookAppearance(shell.appearanceStore, readerSettings)
                paper.setAppearance(L.appearanceToPaper(shell.appearance, shell.readAlongAvailable, chrome.cinema, shell.width))           // first paint = the persisted appearance
                shell.followOn = true
                // Your Colosseum reading activity (Slice D8) — a fresh session + bookkeeping
                // per book open. The FIRST relocate after 'ready' (the resume/initial position)
                // always carries cause "programmatic" (paper_glue.js wraps view.init() in its
                // programmatic tag), so it seeds nothing here itself — activityState starting
                // fresh is enough; there is no earlier baseline for it to disturb.
                var actSink = (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
                shell.activitySessionId = (actSink && actSink.newSessionId) ? actSink.newSessionId() : ""
                shell.activityState = AH.freshState()
                shell.readAlongFollowState = "following"
                shell.lastPlayhead = null
                shell.pendingReadAlongJump = false
                shell.refreshNarrationStyle()
                Qt.callLater(shell.startSync)
                chrome.wake()                                     // orientation beat: show briefly on open, recede after 3s idle
                paper.focusPaper()                                // the web view owns keys — focus it so keys work immediately
            } else if (name === "wakeNarration" || name === "toggleNarration") {
                if (!chrome.cinema || !shell.acceptPaperBookEvent(p)) return
                if (name === "wakeNarration") chrome.wake()
                else if (!chrome.anyPanelOpen && !ReadAlong.buffering) shell.audioPlayToggle()
            } else if (name === "toggleChrome") {
                // double-click on EMPTY paper space (glue): an open overlay closes first.
                if (chrome.anyPanelOpen) chrome.closeAnyPanel()
                else chrome.toggle()
            } else if (name === "escape") {
                shell.requestEscape()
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
                    shell.showOpenError(emsg)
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
                if (Number.isFinite(p.tocIndex)) shell.currentTocIndex = p.tocIndex
                if (Number.isFinite(p.fraction)) shell.lastFraction = p.fraction
                if (Number.isFinite(p.pageInChapter)) shell.pageInChapter = p.pageInChapter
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
            } else if (name === "alignedDoubleClick") {
                if (!shell.acceptPaperBookEvent(p)) return
                shell.seekWord(p.location)
            } else if (name === "manualNavigation") {
                // A READER-initiated move (wheel/drag/page-turn/TOC/search/bookmark). Detach the
                // audio follow WITHOUT pausing — the paint freezes at the last trusted spot and
                // the "Return to narration" chip appears. Programmatic (controller) moves are
                // tagged in the glue and never emit this, so return-to-narration can't detach itself.
                if (!shell.acceptPaperBookEvent(p)) return
                ReadAlong.detachFollow()
            } else if (name === "readAlongRangeMissing") {
                // The painted cue's range isn't in the live DOM (the reader turned away). Clear
                // the stale paint; the controller re-navigates/repaints when following resumes.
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

    ReaderChrome {
        id: chrome
        visible: !nativePaper.active
        enabled: !nativePaper.active
        anchors.fill: parent
        title: shell.bookTitle
        chapterLabel: shell.chapterLabel
        shellWindowed: shell.shellWindowed

        audioSession: shell.audioSession
        audioAttached: shell.audioAttached
        audioTitle: shell.audioTitle
        readAlongAvailable: shell.readAlongAvailable
        narrationPage: L.readAlongFrom(shell.plutoAppearance)
        onReadAlongOptionPicked: (key, value) => shell.applyReadAlongPatch(key, value)
        readAlongFollowDetached: shell.readAlongFollowDetached

        onBackRequested: shell.goBack()
        onMinimizeRequested: shell.goMinimize()
        onFullscreenRequested: shell.fullscreenRequested()
        onCloseRequested: shell.goBack()   // the X = same session-aware close as Back (flush + closed)
        onPrevRequested: paper.prev()
        onNextRequested: paper.next()
        onAudioScrubCommitted: (f) => shell.commitScrub(f)
        onReturnToNarrationRequested: shell.returnToNarration()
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
            typeof BookTorrents !== "undefined" ? BookTorrents : null)
        const oldPath = L.movedEditionResumePath(book, Progress.get("book", book.editionId), path, indexedPath,
            function(previousPath) { return location.resolveLocalPath(previousPath) })
        if (!oldPath) return ({})
        const entry = Reader2Bridge.progressGet(Reader2Bridge.bookKey(oldPath))
        return entry && Object.keys(entry).length ? entry : Reader2Bridge.progressGet(oldPath)
    }

    // The place kept for this book: by its own key, by the raw path older records used, or from
    // another copy of the same edition.
    function savedProgress(path) {
        const kept = entry => entry && Object.keys(entry).length > 0
        for (const read of [() => shell.otherCopyProgress(path), () => Reader2Bridge.progressGet(shell.bookId),
                            () => Reader2Bridge.progressGet(path), () => shell.movedEditionProgress(path)]) {
            const entry = read()
            if (kept(entry)) return entry
        }
        return ({})
    }
    function openAtResume(path) {
        if (path === "" || shell.personalStateSealed) return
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
        paper.open(path, L.resumeCfiOf(shell.savedProgress(path)), shell.currentGen)
    }

    // Catalog metadata for the open book ({title, author, pairKey?…}), injected by the host
    // (Main.qml's bookReaderLayer). Only the pairing SELF-HEAL below reads it — the shell's
    // own display identity still comes from the paper's 'ready' metadata. Optional: the
    // standalone harness injects nothing and the heal simply no-ops.
    // Fetch the next group while this one is on screen. Only refresh the
    // paper near the end of the loaded spine. Earlier hrefs and CFIs are stable.
    property bool onlineRefreshing: false
    property int onlineRequest: -1
    property int onlinePages: 0
    property bool onlineMore: false
    property var onlineNext: null
    onBookPathChanged: {
        if (onlineRequest >= 0) {
            onlineRequest = -1
            VinylProvider.cancel("extend-html")
        }
        onlineNext = null
        onlineRefreshing = false
        onlinePages = 0
        onlineMore = false
    }
    Timer {
        id: onlinePrefetch
        interval: 2000
        repeat: true
        running: shell.bookReady && !!shell.bookMeta?.onlineKey && shell.readAlongAvailable
                 && !shell.personalStateSealed && (shell.onlinePages === 0 || shell.onlineMore || !!shell.onlineNext)
        onTriggered: {
            if (!shell.onlinePages) {
                shell.onlinePages = shell.bookMeta.onlinePages
                shell.onlineMore = shell.bookMeta.onlineMore
            }
            if (shell.onlineNext) {
                if (shell.lastFraction < 0.8 || shell.readAlongFollowDetached) return
                shell.onlinePages = shell.onlineNext.pages
                shell.onlineMore = shell.onlineNext.more
                shell.onlineNext = null
                shell.flushProgressSave()
                shell.onlineRefreshing = true
                shell.syncFile = ""
                shell.openAtResume(shell.bookPath)
                return
            }
            if (shell.onlineMore && shell.onlineRequest < 0 &&
                    (shell.onlinePages <= 2 || shell.currentTocIndex >= shell.onlinePages - 2 || shell.lastFraction >= 0.7))
                shell.onlineRequest = VinylProvider.request("extend-html", "extendReadAlong", shell.bookMeta.onlineKey)
        }
    }
    Connections {
        target: typeof VinylProvider !== "undefined" ? VinylProvider : null
        ignoreUnknownSignals: true
        function onCompleted(lane, id, data, error) {
            if (lane !== "extend-html" || id < 0 || id !== shell.onlineRequest) return
            shell.onlineRequest = -1
            if (error || data?.key !== shell.bookMeta.onlineKey || data.pages <= shell.onlinePages) {
                console.warn("Read Along page fetch failed", error)
                onlinePrefetch.interval = 30000
                return
            }
            console.info("Read Along pages ready", data.pages, data.more)
            onlinePrefetch.interval = 2000
            shell.onlineNext = data
        }
    }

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
        shell.exitNarration()
        const resume = shell.bookMeta?.resume
        if (!readAlongKey && resume?.readAlongKey && audioPlayable(resume.readAlongKey))
            readAlongKey = resume.readAlongKey
        if (readAlongKey && typeof ReadAlong !== "undefined" && ReadAlong.available && /[.]epub$/i.test(path))
            shell.syncRecording = readAlongKey
        shell.openErrorShown = false       // drop any prior failed-open surface
        shell.openErrorText = ""
        bookPath = path
        if (!readAlongKey || !selectAudioRecording(readAlongKey, false)) shell.healAudioPairing()
        // A missing recording must not start another narrator.
        if (resume?.readAlongKey && syncRecording && audioRecordingKey !== syncRecording)
            stopSync()
        if (!shell.readAlongAvailable) openNativeReader()
        else if (paper.glueUp) shell.openAtResume(path)
    }
}
