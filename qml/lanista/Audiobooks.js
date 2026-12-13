function commands() {
    const key = "required string recordingKey from audiobooks.list or audiobooks.state"
    const page = { offset: "optional nonnegative integer, default 0",
                   limit: "optional integer from 1 to 50, default 25" }
    const accepted = "accepted and recordingKey. Poll audiobooks.state for the result."
    return [
        { name: "audiobooks.list", description: "Find completed downloads by title or author.",
          arguments: Object.assign({ query: "optional string, up to 120 characters" }, page),
          returns: "recordings with exact key, metadata and playability, plus nextOffset" },
        { name: "audiobooks.open", description: "Open one exact downloaded recording at its saved position.",
          arguments: { recordingKey: key, startPaused: "optional boolean for a new load, default false" },
          returns: accepted },
        { name: "audiobooks.state", description: "Read the current audiobook session and its saved resume point.",
          arguments: {}, returns: "status, recordingKey, zero-based file and chapter, transport and saved progress" },
        { name: "audiobooks.chapters", description: "List chapters of the active recording.",
          arguments: Object.assign({ recordingKey: key }, page),
          returns: "chapter indices, labels, file indices and start seconds, plus nextOffset" },
        { name: "audiobooks.chapter", description: "Jump to a chapter and preserve play or pause.",
          arguments: { recordingKey: key, chapterIndex: "required nonnegative integer from audiobooks.chapters" },
          returns: accepted },
        { name: "audiobooks.seek", description: "Seek within the current file and preserve play or pause.",
          arguments: { recordingKey: key, fileIndex: "required current zero-based file index",
                       seconds: "required nonnegative number within the current file" },
          returns: accepted },
        { name: "audiobooks.play", description: "Play, retry a failed file load, or replay a finished recording.",
          arguments: { recordingKey: key }, returns: accepted },
        { name: "audiobooks.pause", description: "Pause the active recording.",
          arguments: { recordingKey: key }, returns: accepted },
        { name: "audiobooks.speed", description: "Set one of the audiobook player's supported playback speeds.",
          arguments: { recordingKey: key, rate: "required number from 0.75, 1, 1.25, 1.5, 1.75, 2" },
          returns: accepted },
        { name: "audiobooks.stop", description: "Stop the active recording after saving available progress.",
          arguments: { recordingKey: key }, returns: accepted }
    ]
}

function fail(code, message) {
    return { error: code, message: message }
}

function validKey(key) {
    return typeof key === "string" && key.length > 0 && key.length <= 1024
        && !/[\/\\\x00-\x1f\x7f]/.test(key)
}

function label(value) {
    const text = String(value || "")
    if (/(?:[a-z][a-z\d+.-]*:\/\/|[a-z]:[\/\\]|\\\\|(?:^|\s)\/[^\s])/i.test(text))
        return ""
    return text.replace(/[\x00-\x1f\x7f]/g, " ").slice(0, 240)
}

function pageBounds(args) {
    const offset = args.offset === undefined ? 0 : args.offset
    const limit = args.limit === undefined ? 25 : args.limit
    if (!Number.isSafeInteger(offset) || offset < 0
            || !Number.isInteger(limit) || limit < 1 || limit > 50)
        return null
    return { offset: offset, end: offset + limit }
}

function nextOffset(bounds, length) {
    return bounds.end < length ? bounds.end : null
}

function listRecordings(downloads, args) {
    const page = pageBounds(args)
    const query = args.query === undefined ? "" : args.query
    if (!page || typeof query !== "string" || query.length > 120)
        return fail("INVALID_ARGUMENT", "Supply a valid query, offset and limit.")
    const term = query.trim().toLowerCase()
    const rows = downloads.downloadedAudiobooks().filter(row => validKey(row.recordingKey)
        && (!term || label(row.title).toLowerCase().includes(term)
                  || label(row.author).toLowerCase().includes(term)))
    rows.sort((left, right) => left.recordingKey.localeCompare(right.recordingKey))
    const recordings = rows.slice(page.offset, page.end).map(row => ({
        recordingKey: row.recordingKey, title: label(row.title), author: label(row.author),
        narrators: Array.prototype.slice.call(row.narrators || [], 0, 8).map(label),
        fileCount: Number(row.fileCount) || 0, available: !row.missing,
        playable: !row.missing && downloads.resolveRecordingKey(row.recordingKey) === row.recordingKey
    }))
    return { recordings: recordings, nextOffset: nextOffset(page, rows.length) }
}

function openRecording(session, downloads, key, args) {
    if (args.startPaused !== undefined && typeof args.startPaused !== "boolean")
        return fail("INVALID_ARGUMENT", "startPaused must be a boolean.")
    const row = downloads.downloadedAudiobooks().find(item => item.recordingKey === key)
    if (!row || row.missing || downloads.resolveRecordingKey(key) !== key)
        return fail("RECORDING_UNAVAILABLE", "The exact downloaded recording cannot be opened.")
    if (session.ready && session.vaultSource && session.activePairKey === key)
        return fail("WRONG_TARGET", "The active recording is a Vault copy.")
    const book = { id: row.workId || key, pairKey: row.bundle ? "" : row.pairKey,
                   title: row.title, author: row.author, narrators: row.narrators,
                   cover: row.coverUrl || "", bundle: !!row.bundle }
    if (!session.openFor(key, book, args.startPaused === true))
        return fail("OPEN_NOT_ACCEPTED", "The recording or its saved file position could not be loaded.")
    return { accepted: true, recordingKey: key }
}

function savedProgress(progress, key) {
    const saved = progress ? progress.get("audiobook", key) : null
    const resume = saved && saved.resume
    if (!resume)
        return null
    return { fraction: Number(saved.progress) || 0, fileIndex: Number(resume.fileIndex) || 0,
             positionSeconds: Number(resume.position) || 0 }
}

function playbackState(session, progress) {
    const key = session.activePairKey
    if (!session.ready || !validKey(key))
        return { status: "idle", recordingKey: null }
    const loaded = session.syncPositionReady
    const seeking = session.pendingResumeSec >= 0 || session.pendingResumeFromEndSec >= 0
        || session.resumeSeekTarget >= 0
    let status = "loading"
    if (session.loadError)
        status = "error"
    else if (session.completed)
        status = "completed"
    else if (loaded)
        status = seeking ? "seeking" : session.paused ? "paused" : "playing"
    return {
        status: status, recordingKey: key, title: label(session.book.title), paused: session.paused,
        fileIndex: session.currentIndex, fileCount: session.files.length,
        chapterIndex: loaded && session.chapterModel.length ? session.chapterIndex : null,
        chapterCount: loaded ? session.chapterModel.length : null,
        positionSeconds: loaded ? session.position : null, durationSeconds: loaded ? session.duration : null,
        confirmedPositionSeconds: loaded && session.confirmedPosition >= 0 ? session.confirmedPosition : null,
        fraction: session.completed ? 1 : loaded ? session.bookFraction : null,
        rate: session.speed, saved: savedProgress(progress, key)
    }
}

function listChapters(session, key, args) {
    const page = pageBounds(args)
    if (!page)
        return fail("INVALID_ARGUMENT", "Supply a valid offset and limit.")
    const rows = session.chapterModel
    const chapters = rows.slice(page.offset, page.end).map((row, index) => ({
        chapterIndex: page.offset + index, title: label(row.label),
        fileIndex: row.kind === "file" ? row.index : 0, startSeconds: row.time
    }))
    return { recordingKey: key, chapters: chapters, nextOffset: nextOffset(page, rows.length) }
}

function run(win, command, args) {
    args = args || {}
    const session = audioSession
    if (command === "audiobooks.state")
        return playbackState(session, typeof Progress !== "undefined" ? Progress : null)
    if (command === "audiobooks.list" || command === "audiobooks.open") {
        if (typeof Audiobooks === "undefined" || !Audiobooks)
            return fail("UNAVAILABLE", "The audiobook downloads index is unavailable.")
        if (command === "audiobooks.list")
            return listRecordings(Audiobooks, args)
    }
    if (!["audiobooks.open", "audiobooks.chapters", "audiobooks.chapter", "audiobooks.seek",
          "audiobooks.play", "audiobooks.pause", "audiobooks.speed", "audiobooks.stop"].includes(command))
        return fail("UNKNOWN_COMMAND", "Unknown audiobook command.")

    const key = args.recordingKey
    if (!validKey(key))
        return fail("INVALID_ARGUMENT", "Supply an exact recordingKey.")
    if (command === "audiobooks.open")
        return openRecording(session, Audiobooks, key, args)
    if (!session.ready || session.activePairKey !== key)
        return fail("WRONG_TARGET", "That recording is not the active audiobook.")

    if (command === "audiobooks.stop") {
        session.stop()
        return { accepted: true, recordingKey: key }
    }
    if (command === "audiobooks.play" && session.loadError) {
        if (!session.retryPlayback(false))
            return fail("OPEN_NOT_ACCEPTED", "The failed file could not be reopened.")
        return { accepted: true, recordingKey: key }
    }
    if (command === "audiobooks.play" && session.completed) {
        session.play()
        return { accepted: true, recordingKey: key }
    }
    if (!session.syncPositionReady)
        return fail("RECORDING_NOT_READY", "The active recording has no loaded file.")

    switch (command) {
    case "audiobooks.chapters":
        return listChapters(session, key, args)
    case "audiobooks.chapter": {
        const index = args.chapterIndex
        if (!Number.isInteger(index) || index < 0 || index >= session.chapterModel.length)
            return fail("INVALID_ARGUMENT", "Supply a chapterIndex from audiobooks.chapters.")
        const chapter = session.chapterModel[index]
        const atTarget = chapter.kind === "file" ? chapter.index === session.currentIndex
            : chapter.time === session.position && session.resumeSeekTarget < 0
        if (!atTarget) {
            session.markJumpOrigin()
            session.goToChapterKeepState(index)
        }
        break
    }
    case "audiobooks.seek":
        if (!Number.isInteger(args.fileIndex) || !Number.isFinite(args.seconds)
                || args.seconds < 0 || args.seconds > session.duration)
            return fail("INVALID_ARGUMENT", "Supply a fileIndex and seconds within the loaded file.")
        if (args.fileIndex !== session.currentIndex)
            return fail("WRONG_TARGET", "That file is not active. Read audiobook state again.")
        if (args.seconds !== session.position || session.resumeSeekTarget >= 0) {
            session.markJumpOrigin()
            session.seekTo(args.seconds)
        }
        break
    case "audiobooks.play":
        session.play()
        break
    case "audiobooks.pause":
        if (!session.paused) {
            session.paused = true
            session.recordProgress()
        }
        break
    case "audiobooks.speed":
        if (!session.speedLadder.includes(args.rate))
            return fail("INVALID_ARGUMENT", "Choose a rate from the audiobook speed presets.")
        session.setRate(args.rate)
        break
    }
    return { accepted: true, recordingKey: key }
}
