// Keep the same opaque identity as shell.continueList. Resolve it again at dispatch.
function commands() {
    const target = {id: "opaque ID from progress.list, shell.continueList or Theatre Library progressId"}
    const write = Object.assign({}, target, {revision: "current progress revision"})
    const confirmed = Object.assign({}, write, {confirm: "required true"})
    return [
        {name: "progress.list", description: "List Continue by kind or inspect every video identity.",
         arguments: {kind: "default video, all or specific Continue kind", exact: "true for individual video episodes, hidden resumes and marks", includeDismissed: "optional boolean", offset: "optional nonnegative integer",
                     revision: "optional revision from previous page"}, returns: "items, total, nextOffset, revision"},
        {name: "progress.entry", description: "Read one Continue item by opaque ID or exact known kind and titleId.",
         arguments: {id: "opaque Continue ID", kind: "kind for titleId", titleId: "known record ID instead of id"},
         returns: "sanitized resume fields and revision"},
        {name: "progress.video", description: "Inspect the current episode, group reset scope and manual watched status.",
         arguments: target, returns: "item, scope, revision"},
        {name: "progress.set-watched", description: "Set or clear a whole title's watched override without deleting resume.",
         arguments: Object.assign({}, write, {mode: "watched, unwatched or auto"}), returns: "item, scope, revision"},
        {name: "progress.dismiss", description: "Hide a Continue group but retain its progress.",
         arguments: confirmed, returns: "item, scope, revision"},
        {name: "progress.clear-resume", description: "Clear only the selected video's resume record.",
         arguments: confirmed, returns: "clearedId, remainingInGroup, revision"},
        {name: "progress.reset-video", description: "Reset a whole video group using the native provider removal guard.",
         arguments: Object.assign({}, confirmed, {count: "exact group count from progress.video"}),
         returns: "clearedId, remainingInGroup, revision"}
    ].map(entry => Object.assign(entry, {strict: true}))
}

function idOf(row) { return Qt.md5(JSON.stringify([row.kind || "video", row.id])) }
function invalid(message) { return {error: "INVALID_ARGUMENT", message: message} }
function rejected() { return {error: "SAVE_FAILED", message: "The requested progress change did not take effect."} }

function describe(row, visible) {
    const resume = row.resume || {}
    const number = value => Number.isFinite(value) && value >= 0 ? value : null
    return {id: idOf(row), kind: row.kind || "video", title: LanistaShell.continueTitle(row),
            dismissed: row.resumeRecord === false ? false : row.dismissed === undefined ? !visible : row.dismissed,
            hidden: !!row.hidden, resumeRecord: row.resumeRecord !== false,
            updatedAt: row.updatedAt || null, position: number(resume.position),
            duration: number(resume.duration), page: number(resume.page), chapter: number(resume.chapter),
            season: number(resume.season), episode: number(resume.episode),
            pageCount: number(resume.pageCount), progress: number(row.progress),
            positionMs: number(resume.positionMs), durationMs: number(resume.durationMs),
            watched: row.watched === true}
}

function detail(row, visible) {
    const scope = Progress.videoResetScope(row.id)
    const mark = Progress.watchedMark(row.id)
    return {item: describe(row, visible), revision: Progress.revision,
            scope: {count: scope.count || 0, rootId: idOf({id: Progress.videoRootId(row.id)}),
                    type: scope.type || row.type || null,
                    mode: mark === 1 ? "watched" : mark === -1 ? "unwatched" : "auto",
                    manual: Progress.watchedMarkIsManual(row.id), actionAt: Progress.watchedMarkActionAt(row.id)}}
}

function inventory() {
    const rows = []
    const seen = new Set()
    for (const entry of Progress.videoIdentities()) {
        const row = entry.resumeRecord ? Progress.get("video", entry.id) : {}
        rows.push(Object.assign({}, row, entry, {kind: "video"}))
        seen.add(entry.id)
    }
    // The Library is authoritative for titles that have never been played.
    if (typeof Collection !== "undefined" && Collection && Collection.healthy) {
        for (const item of Collection.items("theatre")) {
            if (!item.id || seen.has(item.id)) continue
            rows.push({id: item.id, title: item.title, type: item.type, kind: "video", resumeRecord: false})
            seen.add(item.id)
        }
    }
    return rows.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0) || a.id.localeCompare(b.id))
}

function run(win, command, args) {
    if (typeof Progress === "undefined" || !Progress || !Progress.healthy)
        return {error: "UNAVAILABLE", message: "Progress is unavailable."}
    if (command === "progress.entry") {
        const direct = args.titleId !== undefined
        const kinds = ["video", "manga", "comic", "tankoban", "music", "book", "audiobook"]
        if (direct ? args.id !== undefined || !kinds.includes(args.kind)
                || typeof args.titleId !== "string" || !args.titleId || args.titleId.length > 4096
                : args.kind !== undefined || typeof args.id !== "string" || !/^[a-f0-9]{32}$/.test(args.id))
            return invalid("Supply id or a kind and titleId.")
        const current = Progress.recent("", 0, false)
        let rows
        if (direct) {
            const row = Progress.get(args.kind, args.titleId)
            rows = row.kind === args.kind && row.id === args.titleId ? [row] : []
        } else {
            rows = Progress.recent("", 0, true).filter(row => row.kind !== "video" && idOf(row) === args.id)
        }
        if (!direct || args.kind === "video") {
            const videos = inventory().filter(row => row.resumeRecord && (direct ? row.id === args.titleId : idOf(row) === args.id))
            rows = direct ? videos : rows.concat(videos)
        }
        if (!rows.length) return {error: "NOT_FOUND", message: "Resume record not found."}
        if (rows.length !== 1) return {error: "AMBIGUOUS_TARGET", message: "Use an exact record."}
        const row = rows[0]
        return {item: describe(row, current.some(item => idOf(item) === idOf(row))), revision: Progress.revision}
    }
    const list = command === "progress.list"
    const read = command === "progress.video"
    if ((!list && !read || args.revision !== undefined) && !Number.isSafeInteger(args.revision))
        return invalid("Supply the current progress revision.")
    if (args.revision !== undefined && args.revision !== Progress.revision)
        return {error: "STALE_TARGET", message: "Refresh progress.list before trying again."}
    const kind = args.kind === undefined ? "video" : args.kind
    if (typeof kind !== "string" || !kind || kind === "music-session"
            || (args.exact !== undefined && (typeof args.exact !== "boolean" || kind !== "video")))
        return invalid("Choose a public Continue kind. Exact inventory requires video.")
    const filter = kind === "all" || command === "progress.dismiss" ? "" : kind
    const visible = Progress.recent(filter, 0, false)
    const ids = new Set()
    for (const row of visible) ids.add(idOf(row))
    if (list) {
        const offset = args.offset === undefined ? 0 : args.offset
        if (!Number.isSafeInteger(offset) || offset < 0
                || (args.includeDismissed !== undefined && typeof args.includeDismissed !== "boolean"))
            return invalid("Use a nonnegative offset and a boolean includeDismissed.")
        const rows = args.exact ? inventory() : args.includeDismissed ? Progress.recent(filter, 0, true) : visible
        const end = Math.min(offset + 25, rows.length)
        return {items: rows.slice(offset, end).map(row => describe(row, ids.has(idOf(row)))),
                total: rows.length, nextOffset: end < rows.length ? end : null, revision: Progress.revision}
    }
    if (typeof args.id !== "string" || !/^[a-f0-9]{32}$/.test(args.id)) return invalid("Use an exact progress ID.")
    const rows = command === "progress.dismiss" ? Progress.recent("", 0, true) : inventory()
    const matches = rows.filter(row => idOf(row) === args.id)
    if (!matches.length) return {error: "NOT_FOUND", message: "Progress identity no longer available."}
    if (matches.length !== 1) return {error: "AMBIGUOUS_TARGET", message: "Progress identity is ambiguous."}
    const row = matches[0]
    if (read) return detail(row, ids.has(args.id))
    if (command === "progress.set-watched") {
        if (!["watched", "unwatched", "auto"].includes(args.mode)) return invalid("Choose watched, unwatched or auto.")
        if (args.mode === "auto") Progress.clearWatchedMark(row.id)
        else Progress.setWatchedMark(row.id, args.mode === "watched")
        const result = detail(row, ids.has(args.id))
        return result.scope.mode === args.mode && result.scope.manual === (args.mode !== "auto") ? result : rejected()
    }
    if (args.confirm !== true) return invalid("Confirm the requested change.")
    if (command === "progress.dismiss") {
        if (!Progress.dismissContinue(row.kind, row.id)
                || Progress.recent(row.kind, 0, false).some(item => item.id === row.id)) return rejected()
        return row.kind === "video" ? detail(row, false) : {item: describe(row, false), revision: Progress.revision}
    }
    const count = Progress.videoResetScope(row.id).count
    if (command === "progress.reset-video") {
        if (!Number.isInteger(args.count) || args.count < 1 || args.count !== count)
            return invalid("Confirm the exact scope count from progress.video.")
        if (!Progress.resetVideoProgress(row.id)) return rejected()
    } else if (command === "progress.clear-resume") {
        if (!row.resumeRecord || !Progress.clearVideoResume(row.id)) return rejected()
    } else return {error: "UNKNOWN_COMMAND", message: "Unknown progress action."}
    const remaining = Progress.videoResetScope(row.id).count || 0
    if (remaining !== (command === "progress.reset-video" ? 0 : count - 1)) return rejected()
    return {clearedId: args.id, remainingInGroup: remaining, revision: Progress.revision}
}
