// AudiobookSession — the ONE audiobook playback engine, app-wide. Owner: A2.
// Lives at the window root in Main.qml (never inside a Loader), so the stream survives
// every surface change: the full player page (AudiobookPlayer.qml) and the reader's
// listening strip are both REMOTES that bind to this session — one engine, many faces
// (Hemanth's ruling 2026-07-13: the strip is a remote, not a second player).
//
// The brain is lifted from the shipped AudiobookPlayer.qml: a multi-file mp3 set makes
// each FILE a chapter (advance on endFile); a single .m4b uses mpv's embedded `chapters`.
// openFor() is IDEMPOTENT — re-opening the live recording keeps its stream and position
// untouched (start listening in the reader, close the book, open the full player: same
// stream, nothing restarts). A different pairKey loads fresh and resumes from the
// Continue-saved spot (Progress.get("audiobook", pk).resume — the 10s heartbeat below
// keeps that spot current, so it is always a good resume point).

import QtQuick
import Colosseum.Player
import Colosseum.Activity
import "ActivityLaneHelpers.js" as ActivityLaneHelpers

Item {
    id: session
    visible: false
    width: 0; height: 0

    property string activePairKey: ""
    property var book: ({})
    property var files: []                 // ordered local audio file paths
    property int currentIndex: 0
    property bool audioHandoffPaused: false
    signal playbackRequested()
    property bool ready: false
    property bool fileReady: false
    property string loadError: ""
    property bool vaultSource: false
    // Playing out of a torrent (AudiobookStreams): `files` are addresses, or just the names while connecting.
    property bool streamed: false
    property bool connecting: false
    readonly property bool waiting: session.streamed && !session.loadError && !session.completed
        && (session.connecting || !session.fileReady || (!mpv.pause && mpv.cacheBufferingState < 100))
    // Metadata has its own deadline in AudiobookStream. After that, bound a
    // silent open or a stalled playhead, even when mpv keeps reconnecting.
    Timer {
        id: streamDeadline
        interval: 5000
        repeat: true
        property int quietMs: 0
        property int waitingMs: 0
        function reset() { quietMs = 0; waitingMs = 0 }
        onRunningChanged: reset()
        running: session.streamed && session.ready && !session.connecting && !session.completed
            && !session.loadError && (!session.syncPositionReady || !mpv.pause || session.resumeSeekTarget >= 0)
        onTriggered: {
            quietMs += interval
            waitingMs += interval
            if (quietMs < 25000 && waitingMs < 60000) return
            session.loadError = qsTr("The audiobook stopped responding. Try again or choose another source.")
            session.recordProgress()
            session.fileReady = false
            mpv.pause = true
            mpv.stopPlayback()
            AudiobookStreams.close(session.activePairKey)
        }
    }
    onCurrentIndexChanged: streamDeadline.reset()
    onConfirmedPositionChanged: streamDeadline.reset()
    Connections {
        target: typeof Stream !== "undefined" ? Stream : null
        function onAudiobookProgress(url) {
            if (streamDeadline.running && url === session.files[session.currentIndex])
                streamDeadline.quietMs = 0
        }
    }
    // ready keeps the selected book available to reader controls; completed means
    // its final file has unloaded and Play must explicitly load a fresh session.
    property bool completed: false
    readonly property bool multiFile: session.files.length > 1
    property var chapterModel: []
    readonly property int chapterIndex: {
        if (session.multiFile) return session.currentIndex
        var index = 0
        for (var i = 0; i < session.chapterModel.length; i++) {
            if (Number(session.chapterModel[i].time) <= mpv.position) index = i
        }
        return index
    }
    readonly property real chapterStart: (!session.multiFile && session.chapterModel.length > 0) ? (Number(session.chapterModel[session.chapterIndex].time) || 0) : 0
    readonly property real chapterEnd: (!session.multiFile && session.chapterIndex + 1 < session.chapterModel.length) ? (Number(session.chapterModel[session.chapterIndex + 1].time) || 0) : mpv.duration
    readonly property real chapterPosition: Math.max(0, session.position - session.chapterStart)
    readonly property real chapterDuration: Math.max(0, session.chapterEnd - session.chapterStart)
    readonly property real bookFraction: session.multiFile ? session.overallProgress() : (session.duration > 0 ? session.position / session.duration : 0)

    // Explicit user entry points mark origins; shared seeks and Follow never do.
    property var jumpHistory: []
    readonly property bool canGoBack: session.jumpHistory.length > 0
    // Keep ReaderShell's shipped ladder and order; speed itself lives only in mpv.
    property var speedLadder: [1.0, 1.25, 1.5, 1.75, 2.0, 0.75]

    // transport surface for the remotes (aliases ride mpv's own notify signals)
    property alias position: mpv.position
    property alias duration: mpv.duration
    property alias paused: mpv.pause
    property alias speed: mpv.speed
    property alias volume: mpv.volume      // 0..100 linear (player-house rule, Hemanth 2026-07-09)
    property alias mute: mpv.mute

    // resume precision rides the load: a seek issued before the file is open NO-OPS
    // (PlayerPage's pendingSeekSec lesson) — park it here, apply in onFileLoaded.
    property real pendingResumeSec: -1
    property real pendingResumeFromEndSec: -1
    property real resumeSeekTarget: -1
    property real confirmedPosition: -1
    property real confirmedDuration: 0
    readonly property bool syncPositionReady: session.ready && session.fileReady
        && !session.completed && session.duration > 0

    // ── the engine (audio only; the mpv surface is never shown — cover art is the remotes' job) ──
    PlayerItem { id: mpv; objectName: "vinylHandoffAudiobookPlayer"; width: 1; height: 1; visible: false }

    // --- Your Colosseum activity (Lane E, CPP-PORT-CONTRACT.md §9): mirrors PlayerPage.qml's
    // Lane A pattern beside this app-wide session. activePairKey is BiblioApi.pairKey(title,
    // author) — a normalized text key (see BiblioApi.js), not a canonical cross-service book
    // ID, so it is a trustworthy LOCAL item identity but not verified portable proof of "the
    // same edition" across devices. Marked syncable:false and namespaced per §7 Audiobook /
    // §25 fail-closed ("unsafe/path identity -> local-only event"), same conservative
    // treatment Lane D already gives the identical pairKey concept for Biblio ebooks.
    property string activityActiveKey: ""
    ActivityPlaybackTracker {
        id: activityTracker
        // sink NEVER breaks playback if ProfileActivity is absent/unbound (§25) — this session
        // outlives every UI surface, so the guard must hold across profile switches too.
        sink: (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
    }
    // Begin session: called when a genuinely new pairKey becomes active (openFor's own
    // same-pairKey no-op guard already means this only runs for a real item change). Identity
    // derivation and the begin/no-op/end state-transition rule live in the shared
    // ActivityLaneHelpers.js module (also used by PlayerPage.qml's Lane A) and are covered
    // directly by tests/qml/tst_audiobook_activity.qml.
    function activityBeginIfNeeded() {
        var idf = ActivityLaneHelpers.audiobookIdentityFor(session.activePairKey)
        var action = ActivityLaneHelpers.decideTransition(session.activityActiveKey, idf)
        if (action === "noop")
            return
        session.activityEndSession()
        if (action === "end")
            return
        session.activityActiveKey = ActivityLaneHelpers.keyFor(idf)
        var sink = (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
        var sessionId = (sink && sink.newSessionId) ? sink.newSessionId() : ""
        activityTracker.begin({
            "world": "biblio",
            "kind": "audiobook",
            "titleKey": idf.titleKey,
            "itemKey": idf.itemKey,
            "title": (session.book && session.book.title) ? session.book.title : "",
            "itemLabel": "",
            "cover": "",   // book.cover may be a local/relative asset locator — never portable (§15)
            "syncable": false,
            "source": "audiobook_session"
        }, sessionId)
    }
    // Sampling: the existing 10s Progress heartbeat Timer below also drives this — independent
    // cadence is fine (the tracker measures wall/media deltas, not ticks, §9 Lane E). consuming
    // is ready && !paused; the heartbeat's own `running: session.ready` condition (NOT gated on
    // paused — see AUDIT.md Lane 5) stays byte-identical, so a paused sample still arrives but
    // the tracker itself discards it via consuming:false.
    function activitySample() {
        if (!session.activityActiveKey.length) return
        var rateMilli = (mpv.speed && mpv.speed > 0) ? Math.round(mpv.speed * 1000) : 1000
        var consuming = session.syncPositionReady && !mpv.pause
        activityTracker.sample(Math.round(mpv.position * 1000), Math.round(mpv.duration * 1000),
                                rateMilli, consuming)
    }
    // Discontinuity: explicit seek, saved-resume seek, file/chapter source switch, pause/sleep-
    // timer pause, speed change, abnormal load/recovery (§9 Lane E). `atSec`, when given, is the
    // authoritative post-jump position (e.g. a resume seek mpv.position has not caught up to
    // yet); otherwise the current mpv.position is used.
    function activityDiscontinuity(atSec) {
        if (!session.activityActiveKey.length) return
        var posSec = (atSec !== undefined) ? atSec : mpv.position
        var rateMilli = (mpv.speed && mpv.speed > 0) ? Math.round(mpv.speed * 1000) : 1000
        activityTracker.discontinuity(Math.round(posSec * 1000), Math.round(mpv.duration * 1000), rateMilli)
    }
    // Final-file EOF only (§9 Lane E: "intermediate multi-file EOF does not complete" — that
    // case is a plain activityDiscontinuity() from the file-switch, never this). Ends the
    // session too, so a later replay begins a fresh one rather than reusing this one.
    function activityNaturalEof() {
        if (!session.activityActiveKey.length) return
        activityTracker.naturalEof()
        activityTracker.endSession()
        session.activityActiveKey = ""
    }
    function activityEndSession() {
        if (!session.activityActiveKey.length) return
        activityTracker.endSession()
        session.activityActiveKey = ""
    }

    // chapter model: mp3 set → files; single m4b → mpv chapters
    function rebuildChapters() {
        var out = []
        if (session.multiFile) {
            var names = session.streamed ? AudiobookStreams.names(session.activePairKey) : session.files
            for (var i = 0; i < session.files.length; i++) {
                var base = String(names[i]).split(/[\\/]/).pop().replace(/\.[^.]+$/, "")
                out.push({ label: base, kind: "file", index: i, time: 0 })
            }
        } else {
            var ch = mpv.chapters || []
            for (var j = 0; j < ch.length; j++)
                out.push({ label: ch[j].title === "Chapter" ? "" : (ch[j].title || ""), kind: "seek", index: j,
                           time: Number(ch[j].startSec) || 0 })
            if (out.length === 0 && session.files.length === 1)
                out.push({ label: "", kind: "seek", index: 0, time: 0, synthetic: true })
        }
        session.chapterModel = out
    }
    Connections { target: mpv; function onChaptersChanged() { if (!session.multiFile) session.rebuildChapters() } }

    // ── open / load — THE HEART ──
    // Same pairKey + ready → NO-OP (the stream keeps playing exactly where it is).
    // Different pairKey → save the outgoing book's spot, load fresh, resume from Continue.
    // startPaused (optional): true → load at the resumed spot but DON'T play. The reader's
    // read-along summon uses this — opening a paired book restores the exact last listening
    // spot, paused, waiting for you to press play (Hemanth 2026-07-15). Default false keeps
    // the full player + fresh opens playing, as before.
    function requestAudioPlayback() {
        session.audioHandoffPaused = false
        session.playbackRequested()
    }
    function suspendForAudioHandoff() {
        session.audioHandoffPaused = true
        mpv.pause = true
        session.recordProgress()
    }
    function openFor(pk, b, startPaused, filesFromVault) {
        if (!pk) return
        // Bare pairKey remains the work-facing API. Resolve it to one selected
        // recording before touching the current session or its saved progress.
        var key = (!filesFromVault && typeof Audiobooks !== 'undefined' && Audiobooks.resolveRecordingKey)
            ? Audiobooks.resolveRecordingKey(pk) : pk
        if (!key && typeof AudiobookStreams !== 'undefined' && AudiobookStreams.has(pk)) key = pk
        if (!key) return                  // ambiguous work: never resume an arbitrary narration
        if (session.ready && session.activePairKey === key
                && (!filesFromVault || JSON.stringify(session.files) === JSON.stringify(filesFromVault)))
            return session.loadError ? session.retryPlayback(startPaused) : true
        var nextFiles = filesFromVault || ((typeof Audiobooks !== 'undefined') ? Audiobooks.localFiles(key) : [])
        // A downloaded copy always wins over its stream.
        var stream = !filesFromVault && (!nextFiles || nextFiles.length === 0)
            && typeof AudiobookStreams !== 'undefined' && AudiobookStreams.has(key)
        if (stream) nextFiles = AudiobookStreams.names(key)
        if (!stream && (!nextFiles || nextFiles.length === 0)) return false
        session.recordProgress()
        // The stored index refers to the original ordered manifest. Refuse an invalid
        // slot before making any changes to the selected recording or reusing its offset.
        var idx = 0, pos = 0
        if (typeof Progress !== 'undefined') {
            var pg = Progress.get("audiobook", key)
            if (pg && pg.resume) {
                idx = Number(pg.resume.fileIndex ?? 0)
                pos = Number(pg.resume.position) || 0
            }
        }
        if (!Number.isInteger(idx) || idx < 0 || (nextFiles.length > 0 && idx >= nextFiles.length)) return false
        if (session.streamed) AudiobookStreams.close(session.activePairKey)
        if (session.activePairKey !== key) session.jumpHistory = []
        session.fileReady = false
        session.activePairKey = key
        session.book = b || ({})
        session.files = nextFiles
        session.vaultSource = !!filesFromVault
        session.streamed = stream
        session.connecting = stream
        session.ready = true
        session.rebuildChapters()
        if (!filesFromVault && typeof Audiobooks !== 'undefined' && Audiobooks.markRecordingPlayed)
            Audiobooks.markRecordingPlayed(key)
        session.activityBeginIfNeeded()
        if (startPaused !== true) session.requestAudioPlayback()
        session.loadIndex(idx, startPaused === true, pos > 0 ? pos : -1, -1)
        if (stream) AudiobookStreams.open(key)
        return true
    }
    Connections {
        target: typeof AudiobookStreams !== 'undefined' ? AudiobookStreams : null
        function onReady(key) {
            if (!session.connecting || key !== session.activePairKey) return
            const files = AudiobookStreams.files(key)
            if (files.length === 0) { onFailed(key, qsTr("Couldn’t play this audiobook.")); return }
            session.connecting = false
            session.files = files
            session.rebuildChapters()
            // Whatever was chosen or pressed while it connected still holds.
            const known = session.currentIndex < files.length
            session.loadIndex(known ? session.currentIndex : 0, mpv.pause, known ? session.pendingResumeSec : -1,
                              known ? session.pendingResumeFromEndSec : -1)
        }
        function onFailed(key, reason) {
            if (!session.connecting || key !== session.activePairKey) return
            session.connecting = false
            session.loadError = reason
            mpv.pause = true
        }
    }
    function loadIndex(index, paused, resumeSec, resumeFromEndSec) {
        session.fileReady = false
        session.completed = false
        session.loadError = ""
        session.confirmedPosition = -1
        session.confirmedDuration = 0
        session.resumeSeekTarget = -1
        session.pendingResumeSec = resumeSec
        session.pendingResumeFromEndSec = resumeFromEndSec
        session.currentIndex = index
        session.activityDiscontinuity(0)
        if (session.connecting) {         // onReady loads it
            mpv.stopPlayback()
            mpv.pause = paused
            return
        }
        if (session.streamed) AudiobookStreams.playing(session.activePairKey, index)
        // Media3 normally autoplays on load. Prepare silently in one operation
        // so a delayed pause cannot let narration escape before alignment.
        if (paused && typeof mpv.preparePaused === "function")
            mpv.preparePaused(session.files[index])
        else
            mpv.loadSource(session.files[index])
        mpv.pause = paused || !!session.loadError
    }
    function retryPlayback(startPaused) {
        if (!session.ready || !session.loadError) return false
        if (session.streamed) {
            const local = Audiobooks.localFiles(session.activePairKey)     // downloaded meanwhile?
            if (local.length > session.currentIndex) {
                AudiobookStreams.close(session.activePairKey)
                session.streamed = false
                session.files = local
                session.rebuildChapters()
            } else session.connecting = true
        } else if (!session.vaultSource && typeof Audiobooks !== 'undefined') {
            const nextFiles = Audiobooks.localFiles(session.activePairKey)
            if (nextFiles.length !== session.files.length
                    || nextFiles[session.currentIndex] !== session.files[session.currentIndex]) {
                session.loadError = qsTr("Audiobook files are missing. Restore them and try again.")
                return false
            }
        }
        const resumeSec = session.pendingResumeSec >= 0 ? session.pendingResumeSec
            : session.resumeSeekTarget >= 0 ? session.resumeSeekTarget : session.confirmedPosition
        if (startPaused !== true) session.requestAudioPlayback()
        session.loadIndex(session.currentIndex, startPaused === true, resumeSec, session.pendingResumeFromEndSec)
        if (session.connecting) AudiobookStreams.open(session.activePairKey)
        return true
    }
    function playIndex(i, automatic) {
        if (i < 0 || i >= session.files.length) return
        if (automatic === true && session.audioHandoffPaused) return
        session.recordProgress()
        if (automatic !== true) session.requestAudioPlayback()
        session.activityBeginIfNeeded()
        session.loadIndex(i, false, -1, -1)
    }
    function togglePlay() {
        if (session.loadError) { session.retryPlayback(); return }
        if (session.completed) { session.playIndex(0); return }
        if (mpv.pause) session.requestAudioPlayback()
        mpv.pause = !mpv.pause
        session.recordProgress()
    }
    // Deterministic play (read-along, Task 6): the ReadAlongController's audioSeekRequested
    // carries a `play` flag — a double-click-to-seek wants the narration PLAYING, not toggled
    // (togglePlay would pause an already-playing stream). Idempotent: a no-op if already playing.
    function play() {
        if (session.loadError) { session.retryPlayback(); return }
        if (session.completed) { session.playIndex(0); return }
        if (mpv.pause) {
            session.requestAudioPlayback()
            mpv.pause = false
            session.recordProgress()
        }
    }
    function seekRel(delta) {
        var target = Math.max(0, Math.min(mpv.duration, mpv.position + delta))
        session.activityDiscontinuity(target)   // Activity (Lane E): explicit seek
        mpv.seekExact(target)
    }
    function seekInChapter(fraction: real) {
        session.seekTo(session.chapterStart + Math.max(0, Math.min(1, fraction)) * session.chapterDuration)
    }
    function skipBook(deltaSec: real) {
        // While a file is still loading mpv reports duration 0; a skip then must not read as
        // "past the end" and jump a whole file. Ignore it until the length is known.
        if (!session.fileReady || !(mpv.duration > 0) || session.pendingResumeSec >= 0 || session.pendingResumeFromEndSec >= 0) return
        var target = mpv.position + deltaSec
        if (session.multiFile && target < 0 && session.currentIndex > 0) {
            session.playIndexKeepState(session.currentIndex - 1)
            // The previous file's duration is unknown until it has loaded.
            session.pendingResumeFromEndSec = -target
        } else if (session.multiFile && target > mpv.duration && session.currentIndex + 1 < session.files.length) {
            var overflow = target - mpv.duration
            session.playIndexKeepState(session.currentIndex + 1)
            session.pendingResumeSec = overflow
        } else {
            session.seekTo(Math.max(0, Math.min(mpv.duration, target)))
        }
    }
    function markJumpOrigin() {
        var history = session.jumpHistory.slice()
        var last = history.length > 0 ? history[history.length - 1] : null
        if (last && last.fileIndex === session.currentIndex && last.position === session.position) return
        history.push({ fileIndex: session.currentIndex, position: session.position })
        if (history.length > 10) history.shift()
        session.jumpHistory = history
    }
    function backToPrevious() {
        if (!session.canGoBack) return
        var history = session.jumpHistory.slice()
        var entry = history.pop()
        session.jumpHistory = history
        session.seekToFilePosition(entry.fileIndex, entry.position)
    }
    function seekToFilePosition(fileIndex, seconds) {
        if (!session.ready || !Number.isInteger(fileIndex) || fileIndex < 0
                || fileIndex >= session.files.length || !Number.isFinite(seconds) || seconds < 0)
            return false
        if (fileIndex !== session.currentIndex)
            session.playIndexKeepState(fileIndex)
        if (!session.fileReady && !session.completed) {
            session.pendingResumeFromEndSec = -1
            session.pendingResumeSec = seconds
        } else {
            session.seekTo(seconds)
        }
        return true
    }
    function seekTo(t) {
        var target = Math.max(0, t)
        if ((!session.fileReady && !session.completed)
                || session.pendingResumeSec >= 0 || session.pendingResumeFromEndSec >= 0) {
            session.pendingResumeFromEndSec = -1
            // ReaderShell selects a chapter then seeks to a passage before load
            // completes. The latest request owns the eventual native seek.
            session.pendingResumeSec = target
            return
        }
        if (session.completed) {
            // Read-along may seek and then play after EOF. Reload the selected file
            // paused and park the requested target; only Play alone restarts the book.
            session.playIndexKeepState(session.currentIndex)
            session.pendingResumeSec = target
            return
        }
        session.resumeSeekTarget = mpv.duration > 0 ? Math.min(target, mpv.duration) : target
        session.activityDiscontinuity(target)   // Activity (Lane E): explicit seek
        mpv.seekExact(target)
    }
    // Read-along: jump to a chapter by its index in chapterModel — a file load for an mp3
    // set, an mpv-chapter seek for a single m4b. No-op if we're already on it.
    function goToChapter(index) {
        if (!session.ready || index < 0 || index >= session.chapterModel.length) return
        var ch = session.chapterModel[index]
        if (ch.kind === "file") {
            if (session.completed || ch.index !== session.currentIndex) session.playIndex(ch.index)
        } else {
            session.seekTo(Number(ch.time) || 0)
        }
    }
    // Read-along follow: same as goToChapter, but PRESERVE the current play/pause state so
    // turning a page repositions the companion audiobook without force-playing a paused
    // stream (or pausing a playing one). Used by the reader's page-turn sync.
    function playIndexKeepState(i) {
        if (i < 0 || i >= session.files.length) return
        session.recordProgress()
        session.activityBeginIfNeeded()
        session.loadIndex(i, mpv.pause, -1, -1)
    }
    function goToChapterKeepState(index) {
        if (!session.ready || index < 0 || index >= session.chapterModel.length) return
        var ch = session.chapterModel[index]
        if (ch.kind === "file") {
            if (session.completed || ch.index !== session.currentIndex) session.playIndexKeepState(ch.index)
        } else {
            session.seekTo(Number(ch.time) || 0)   // a seek already preserves play state
        }
    }
    function cycleSpeed() {
        var ladder = session.speedLadder
        if (ladder.length === 0) return
        var next = ladder[0]
        for (var i = 0; i < ladder.length; i++) {
            if (Math.abs(ladder[i] - mpv.speed) < 0.01) {
                next = ladder[(i + 1) % ladder.length]
                break
            }
        }
        mpv.speed = next
    }
    function setRate(r) { mpv.speed = r }
    // a real close ends the stream for good (minimize never calls this — remotes just drop away)
    function stop() {
        session.audioHandoffPaused = true
        mpv.pause = true
        if (session.ready) session.recordProgress()          // save the spot before the stream dies
        session.activityEndSession()   // Activity (Lane E): real close ends the session
        mpv.stopPlayback()
        if (session.streamed) AudiobookStreams.close(session.activePairKey)
        session.streamed = false
        session.connecting = false
        session.pendingResumeSec = -1
        session.pendingResumeFromEndSec = -1
        session.resumeSeekTarget = -1
        session.jumpHistory = []
        session.fileReady = false
        session.confirmedPosition = -1
        session.confirmedDuration = 0
        session.loadError = ""
        session.ready = false
        session.completed = false
        session.activePairKey = ""
        session.book = ({})
        session.files = []
        session.currentIndex = 0
        session.chapterModel = []
        session.sleepMinutes = 0
    }
    // a file ended → advance to the next in a multi-file set
    Connections {
        target: mpv
        function onEndFile(reason) {
            if (!session.ready || session.completed || session.loadError) return
            if (reason === "error") {
                session.recordProgress()
                session.fileReady = false
                session.loadError = session.multiFile ? qsTr("Couldn’t play chapter %1.").arg(session.currentIndex + 1)
                    : qsTr("Couldn’t play this audiobook.")
                mpv.pause = true
                return
            }
            if (reason !== "eof" || !session.fileReady || session.audioHandoffPaused) return
            if (session.multiFile && session.currentIndex + 1 < session.files.length)
                session.playIndex(session.currentIndex + 1, true)   // intermediate EOF: discontinuity, same session
            else {
                session.fileReady = false
                session.activityNaturalEof()   // Activity (Lane E): final-file EOF completes once
                session.completed = true
                session.pendingResumeSec = -1
                session.pendingResumeFromEndSec = -1
                session.resumeSeekTarget = -1
                session.sleepMinutes = 0
                mpv.pause = true
                session.recordProgress()       // preserve completion after mpv unloads duration/position
            }
        }
        function onFileLoaded() {
            if (!session.ready || session.completed || session.loadError) return
            session.fileReady = true
            if (session.audioHandoffPaused) mpv.pause = true
            if (session.pendingResumeFromEndSec >= 0) {
                session.pendingResumeSec = Math.max(0, mpv.duration - session.pendingResumeFromEndSec)
                session.pendingResumeFromEndSec = -1
            }
            if (session.pendingResumeSec >= 0) {
                const target = session.pendingResumeSec
                session.pendingResumeSec = -1
                session.seekTo(mpv.duration > 0 ? Math.min(target, mpv.duration) : target)
            } else {
                session.activityDiscontinuity()   // Activity (Lane E): ordinary (re)load / abnormal-recovery reset
            }
        }
        function onPositionChanged() {
            if (!session.fileReady || !(mpv.duration > 0) || !Number.isFinite(mpv.position) || mpv.position < 0) return
            // The backend can report zero while loading or tearing down. Accept zero
            // only when it confirms an explicit seek to the start of a loaded file.
            if (mpv.position === 0 && session.resumeSeekTarget !== 0) return
            if (session.resumeSeekTarget >= 0) {
                if (Math.abs(mpv.position - session.resumeSeekTarget) > 1) return
                session.resumeSeekTarget = -1
            }
            session.confirmedPosition = mpv.position
            session.confirmedDuration = mpv.duration
        }
        function onPauseChanged() {
            if ((session.audioHandoffPaused || session.completed || session.loadError) && !mpv.pause) { mpv.pause = true; return }
            session.activityDiscontinuity()
        }   // Activity: pause/sleep-timer pause
        function onSpeedChanged() { session.activityDiscontinuity() }   // Activity: speed change
    }

    // ── session state (kept for the Sessions record contract; {fileIndex, position}) ──
    function captureState() {
        return { "fileIndex": session.currentIndex, "position": mpv.position }
    }
    function restoreState(st) {
        if (!st) return
        var idx = Number(st.fileIndex) || 0
        var pos = Number(st.position) || 0
        if (idx !== session.currentIndex && idx >= 0 && idx < session.files.length) {
            session.playIndexKeepState(idx)                  // restore keeps the paused/playing owner state
            if (pos > 0) session.pendingResumeSec = pos      // …so the seek rides its onFileLoaded
        } else if (pos > 0) {
            session.activityDiscontinuity(pos)   // Activity (Lane E): saved-resume seek
            mpv.seekExact(pos)   // same file, already open — a live seek works (acceptResumeChoice precedent)
        }
    }

    // ── Continue/resume: record listening position (never a movie-style 90% auto-drop) ──
    function overallProgress() {
        // coarse: (completed files + current fraction) / file count — good enough for the row bar
        if (session.files.length === 0) return 0
        if (session.completed) return 1
        var frac = (mpv.duration > 0) ? (mpv.position / mpv.duration) : 0
        return (session.currentIndex + frac) / session.files.length
    }
    function recordProgress() {
        if (!session.ready || typeof Progress === 'undefined' || !session.activePairKey) return
        if (!session.completed && (!session.fileReady || session.confirmedPosition < 0)) return
        const progress = session.completed ? 1
            : (session.currentIndex + Math.min(1, session.confirmedPosition / session.confirmedDuration)) / session.files.length
        Progress.record({
            "kind": "audiobook", "id": session.activePairKey,
            "caption": (session.book && session.book.title) ? session.book.title : "Audiobook",
            "title": (session.book && session.book.title) ? session.book.title : "Audiobook",
            "sub": (session.book && session.book.author) ? session.book.author : "",
            "cover": (session.book && session.book.cover) ? session.book.cover : "",
            "progress": progress,
            "resume": { "pairKey": (session.book && session.book.pairKey) ? session.book.pairKey : session.activePairKey,
                        "recordingKey": session.activePairKey,
                        "fileIndex": session.completed ? 0 : session.currentIndex,
                        "position": session.completed ? 0 : session.confirmedPosition, "book": session.book }
        })
    }
    Timer {
        interval: 10000; running: session.ready; repeat: true
        onTriggered: {
            session.recordProgress()
            session.activitySample()   // Activity (Lane E): independent cadence is fine (§9)
        }
    }
    Component.onDestruction: {
        session.recordProgress()
        session.activityEndSession()   // Activity (Lane E): the app itself is closing — end cleanly
    }

    // ── sleep timer (lives here so it survives the page being minimized) ──
    property int sleepMinutes: 0            // 0 = off
    property real sleepEndsAtMs: 0
    property real sleepNowMs: Date.now()
    readonly property int sleepMinutesLeft: session.sleepMinutes > 0 ? Math.max(0, Math.ceil((session.sleepEndsAtMs - session.sleepNowMs) / 60000)) : 0
    onSleepMinutesChanged: {
        session.sleepNowMs = Date.now()
        session.sleepEndsAtMs = session.sleepMinutes > 0 ? session.sleepNowMs + session.sleepMinutes * 60000 : 0
    }
    Timer {
        interval: session.sleepMinutes * 60000
        running: session.sleepMinutes > 0
        onTriggered: { mpv.pause = true; session.recordProgress(); session.sleepMinutes = 0 }
    }
    Timer {
        interval: 15000
        running: session.sleepMinutes > 0
        repeat: true
        onTriggered: session.sleepNowMs = Date.now()
    }
}
