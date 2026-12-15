// Keep the same opaque identity as shell.continueList. Resolve it again at dispatch.
function commands() {
    const target = {id: "opaque ID from progress.list or shell.continueList"}
    const write = Object.assign({}, target, {revision: "current progress revision"})
    const confirmed = Object.assign({}, write, {confirm: "required true"})
    return [
        {name: "progress.list", description: "List grouped video Continue rows, newest first.",
         arguments: {includeDismissed: "optional boolean", offset: "optional nonnegative integer",
                     revision: "optional revision from previous page"}, returns: "items, total, nextOffset, revision"},
        {name: "progress.video", description: "Inspect the current episode, group reset scope and manual watched status.",
         arguments: target, returns: "item, scope, revision"},
        {name: "progress.set-watched", description: "Set or clear a whole title's watched override without deleting resume.",
         arguments: Object.assign({}, write, {mode: "watched, unwatched or auto"}), returns: "item, scope, revision"},
        {name: "progress.dismiss", description: "Hide a video Continue group but retain its progress.",
         arguments: confirmed, returns: "item, scope, revision"},
        {name: "progress.clear-resume", description: "Clear only the selected video's resume record.",
         arguments: confirmed, returns: "clearedId, remainingInGroup, revision"},
        {name: "progress.reset-video", description: "Reset a whole video group using the native provider removal guard.",
         arguments: Object.assign({}, confirmed, {count: "exact group count from progress.video"}),
         returns: "clearedId, remainingInGroup, revision"}
    ].map(entry => Object.assign(entry, {strict: true}))
}

function idOf(row) { return Qt.md5(JSON.stringify(["video", row.id])) }
function invalid(message) { return {error: "INVALID_ARGUMENT", message: message} }
function rejected() { return {error: "SAVE_FAILED", message: "The requested progress change did not take effect."} }

function describe(row, visible) {
    const position = row.resume && row.resume.position
    return {id: idOf(row), dismissed: !visible, updatedAt: row.updatedAt,
            position: Number.isFinite(position) && position >= 0 ? position : null,
            watched: row.watched === true}
}

function detail(row, visible) {
    const scope = Progress.videoResetScope(row.id)
    const mark = Progress.watchedMark(row.id)
    return {item: describe(row, visible), revision: Progress.revision,
            scope: {count: scope.count, mode: mark === 1 ? "watched" : mark === -1 ? "unwatched" : "auto",
                    manual: Progress.watchedMarkIsManual(row.id), actionAt: Progress.watchedMarkActionAt(row.id)}}
}

function run(win, command, args) {
    if (typeof Progress === "undefined" || !Progress || !Progress.healthy)
        return {error: "UNAVAILABLE", message: "Progress is unavailable."}
    const list = command === "progress.list"
    const read = command === "progress.video"
    if ((!list && !read || args.revision !== undefined) && !Number.isSafeInteger(args.revision))
        return invalid("Supply the current progress revision.")
    if (args.revision !== undefined && args.revision !== Progress.revision)
        return {error: "STALE_TARGET", message: "Refresh progress.list before trying again."}
    const visible = Progress.recent("video", 0, false)
    const ids = new Set()
    for (const row of visible) ids.add(row.id)
    if (list) {
        const offset = args.offset === undefined ? 0 : args.offset
        if (!Number.isSafeInteger(offset) || offset < 0
                || (args.includeDismissed !== undefined && typeof args.includeDismissed !== "boolean"))
            return invalid("Use a nonnegative offset and a boolean includeDismissed.")
        const rows = args.includeDismissed ? Progress.recent("video", 0, true) : visible
        const end = Math.min(offset + 25, rows.length)
        return {items: rows.slice(offset, end).map(row => describe(row, ids.has(row.id))),
                total: rows.length, nextOffset: end < rows.length ? end : null, revision: Progress.revision}
    }
    if (typeof args.id !== "string" || !/^[a-f0-9]{32}$/.test(args.id)) return invalid("Use a video ID.")
    const matches = Progress.recent("video", 0, true).filter(row => idOf(row) === args.id)
    if (!matches.length) return {error: "NOT_FOUND", message: "Video no longer represents a Continue group."}
    if (matches.length !== 1) return {error: "AMBIGUOUS_TARGET", message: "Video identity is ambiguous."}
    const row = matches[0]
    if (read) return detail(row, ids.has(row.id))
    if (command === "progress.set-watched") {
        if (!["watched", "unwatched", "auto"].includes(args.mode)) return invalid("Choose watched, unwatched or auto.")
        if (args.mode === "auto") Progress.clearWatchedMark(row.id)
        else Progress.setWatchedMark(row.id, args.mode === "watched")
        const result = detail(row, ids.has(row.id))
        return result.scope.mode === args.mode && result.scope.manual === (args.mode !== "auto") ? result : rejected()
    }
    if (args.confirm !== true) return invalid("Confirm the requested change.")
    if (command === "progress.dismiss") {
        if (!Progress.dismissContinue("video", row.id)
                || Progress.recent("video", 0, false).some(item => item.id === row.id)) return rejected()
        return detail(row, false)
    }
    const count = Progress.videoResetScope(row.id).count
    if (command === "progress.reset-video") {
        if (!Number.isInteger(args.count) || args.count < 1 || args.count !== count)
            return invalid("Confirm the exact scope count from progress.video.")
        if (!Progress.resetVideoProgress(row.id)) return rejected()
    } else if (command === "progress.clear-resume") {
        if (!Progress.clearVideoResume(row.id)) return rejected()
    } else return {error: "UNKNOWN_COMMAND", message: "Unknown progress action."}
    const remaining = Progress.videoResetScope(row.id).count || 0
    if (remaining !== (command === "progress.reset-video" ? 0 : count - 1)) return rejected()
    return {clearedId: args.id, remainingInGroup: remaining, revision: Progress.revision}
}
