// Additional controls are limited to jobs with an exact native owner.
function commands() {
    return [
        { name: "downloads.cancel", strict: true, description: "Cancel a cancellable Theatre job by ID.",
          arguments: { id: "job ID", confirm: "required true" }, returns: "accepted and observed job or null" },
        { name: "downloads.retry", strict: true, description: "Retry a failed Theatre job.",
          arguments: { id: "job ID" }, returns: "accepted and observed job or null" },
        { name: "downloads.dismiss-failure", strict: true, description: "Dismiss a Tankoban failure notification.",
          arguments: { id: "job ID", confirm: "required true" }, returns: "accepted and observed job or null" },
        { name: "downloads.list", description: "List current download jobs and transfer progress.",
          arguments: { offset: "optional non-negative integer, default 0" },
          returns: "{jobs, total, nextOffset}" },
        { name: "downloads.status", description: "Read the current state of an exact download job.",
          arguments: { id: "required string from downloads.list" }, returns: "{job}" },
        { name: "downloads.pause", description: "Pause an existing job that supports pausing.",
          arguments: { id: "required string from downloads.list" }, returns: "{accepted, job}" },
        { name: "downloads.resume", description: "Resume an existing paused job.",
          arguments: { id: "required string from downloads.list" }, returns: "{accepted, job}" },
        { name: "downloads.completed", description: "List completed groups or copies for one world.",
          arguments: { world: "required string: tankoban, biblio, theatre, or vinyl",
                       groupId: "optional exact group ID from downloads.completed",
                       offset: "optional non-negative integer, default 0" },
          returns: "{world, entries, total, nextOffset}" }
    ]
}

function failure(error, message) {
    return { error: error, message: message }
}

function opaqueId(type, id, scope) {
    // Native IDs can contain provider identifiers, hashes, or paths.
    return Qt.md5(JSON.stringify([type, id, scope || ""]))
}

function titleOf(row) {
    const title = row.title || ""
    if (typeof title !== "string" || /[\\/\x00-\x1f\x7f]|(?:file|magnet|data|https?|ftp):|\S+@\S+/i.test(title))
        return ""
    return title.slice(0, 160)
}

function numberOrNull(value) {
    return typeof value === "number" && isFinite(value) && value >= 0 ? value : null
}

function describeJob(row, type, world, scope) {
    const state = /^(queued|resolving|downloading|paused|failed|done|finishing|stopping)$/.test(row.state)
        ? row.state : "unknown"
    const track = type === "track"
    const received = numberOrNull(row.received)
    const total = numberOrNull(row.total)
    const ratio = numberOrNull(row.ratio)
    return {
        id: opaqueId(world + "/" + type, row.id, scope),
        world: world, kind: type, title: titleOf(row), state: state,
        ratio: ratio === null ? (total > 0 && received !== null ? Math.min(1, received / total) : null)
                              : Math.min(1, ratio),
        receivedBytes: received, totalBytes: total,
        bytesPerSecond: numberOrNull(row.speed), etaSeconds: numberOrNull(row.etaSec),
        canPause: track ? state === "queued" || state === "resolving" || state === "downloading"
                        : row.canPause === true,
        canResume: track ? state === "paused" : row.canResume === true
    }
}

function jobSnapshot() {
    const jobs = []
    const scope = typeof VinylProfileScope !== "undefined" ? VinylProfileScope : ""
    function append(rows, kind, world, owner, profile) {
        for (const row of rows) {
            if (typeof row.id !== "string" || !row.id)
                continue
            const rowScope = profile || (kind === "album-torrent" ? row.profileScope : "")
            const job = describeJob(row, kind || row.itemKind || "video", world || row.world, rowScope)
            const theatre = owner === "local" && job.world === "theatre"
            job.canCancel = theatre && (row.canCancel === true || (job.state === "failed" && row.canRetry === true)) && job.state !== "stopping"
            job.canRetry = theatre && row.canRetry === true
            job.canDismiss = owner === "local" && job.world === "tankoban" && row.canDismiss === true
            jobs.push({ job: job, nativeId: row.id, owner: owner, scope: rowScope })
        }
    }

    append(LocalDownloads.activeJobs(), "", "", "local", "")
    if (typeof Audiobooks !== "undefined" && Audiobooks)
        append(Audiobooks.activeDownloads(), "audiobook", "biblio", "", "")
    if (typeof VinylAlbumTorrents !== "undefined" && VinylAlbumTorrents)
        append(VinylAlbumTorrents.activeDownloads(), "album-torrent", "vinyl", "album", "")
    if (scope && typeof Download !== "undefined" && Download)
        append(Download.musicJobs(scope), "track", "vinyl", "track", scope)
    return jobs
}

function selectJob(id) {
    const matches = jobSnapshot().filter(entry => entry.job.id === id)
    if (matches.length > 1)
        return failure("AMBIGUOUS_TARGET", "More than one download has this identifier.")
    return matches.length === 1 ? matches[0] : failure("TARGET_NOT_FOUND", "The download is no longer in the queue.")
}

function page(rows, offset) {
    rows.sort((a, b) => a.id < b.id ? -1 : a.id === b.id ? 0 : 1)
    const end = offset + 40
    return { entries: rows.slice(offset, end), total: rows.length,
             nextOffset: end < rows.length ? end : null }
}

function completed(world, groupId, offset) {
    const entries = []
    const scope = typeof VinylProfileScope !== "undefined" ? VinylProfileScope : ""
    function append(rows, kind) {
        for (const row of rows) {
            const id = kind === "group" ? row.key : row.id
            if (typeof id !== "string" || !id)
                continue
            const availability = /^(ready|partial|offline|missing)$/.test(row.availability)
                ? row.availability : row.missing === true ? "missing"
                : row.available === true || row.missing === false ? "ready" : null
            const entryKind = kind || row.itemKind
            const ownerScope = world === "vinyl" ? row.profileScope || scope : ""
            entries.push({ id: opaqueId(world + "/" + entryKind, id, ownerScope),
                           kind: entryKind, title: titleOf(row), bytes: numberOrNull(row.bytes),
                           count: kind === "group" ? row.itemCount : 1, availability: availability })
        }
    }

    if (groupId !== undefined) {
        if (world === "vinyl" || typeof groupId !== "string" || !/^[0-9a-f]{32}$/.test(groupId))
            return failure("INVALID_ARGUMENT", "Use an exact completed group ID for the requested world.")
        const groups = LocalDownloads.series(world).filter(row => opaqueId(world + "/group", row.key) === groupId)
        if (groups.length > 1)
            return failure("AMBIGUOUS_TARGET", "More than one download group has this identifier.")
        if (groups.length === 0)
            return failure("TARGET_NOT_FOUND", "The completed group is no longer available.")
        append(LocalDownloads.items(world, groups[0].key), "")
    } else if (world === "vinyl") {
        if (typeof VinylAlbumTorrents !== "undefined" && VinylAlbumTorrents)
            append(VinylAlbumTorrents.downloadedAlbums(), "album-torrent")
        if (scope && typeof Download !== "undefined" && Download)
            append(Download.downloadedMusic(scope), "track")
    } else {
        append(LocalDownloads.series(world), "group")
        if (world === "biblio" && typeof Audiobooks !== "undefined" && Audiobooks)
            append(Audiobooks.downloadedAudiobooks(), "audiobook")
    }

    const result = page(entries, offset)
    result.world = world
    return result
}

function run(win, command, args) {
    args = args || {}
    if (!commands().some(entry => entry.name === command))
        return failure("UNKNOWN_COMMAND", "Unknown Downloads command.")
    if (typeof LocalDownloads === "undefined" || !LocalDownloads)
        return failure("UNAVAILABLE", "The Downloads controller is unavailable.")

    if (command === "downloads.list" || command === "downloads.completed") {
        const offset = args.offset === undefined ? 0 : args.offset
        if (!Number.isSafeInteger(offset) || offset < 0)
            return failure("INVALID_ARGUMENT", "offset must be a non-negative integer.")
        if (command === "downloads.completed") {
            if (["tankoban", "biblio", "theatre", "vinyl"].indexOf(args.world) < 0)
                return failure("INVALID_ARGUMENT", "A valid download world is required.")
            return completed(args.world, args.groupId, offset)
        }
        const result = page(jobSnapshot().map(entry => entry.job), offset)
        return { jobs: result.entries, total: result.total, nextOffset: result.nextOffset }
    }

    if (typeof args.id !== "string" || !/^[0-9a-f]{32}$/.test(args.id))
        return failure("INVALID_ARGUMENT", "Use an exact job ID from downloads.list.")
    const target = selectJob(args.id)
    if (target.error)
        return target
    if (command === "downloads.status")
        return { job: target.job }

    if (command === "downloads.cancel" || command === "downloads.retry" || command === "downloads.dismiss-failure") {
        if (command !== "downloads.retry" && args.confirm !== true)
            return failure("INVALID_ARGUMENT", "Explicit confirmation is required.")
        if (command === "downloads.cancel" && target.job.canCancel) {
            if (!LocalDownloads.cancel(target.job.world, target.nativeId))
                return failure("SAVE_FAILED", "The cancellation request was rejected.")
        } else if (command === "downloads.retry" && target.job.canRetry) {
            LocalDownloads.retry(target.job.world, target.nativeId)
        } else if (command === "downloads.dismiss-failure" && target.job.canDismiss) {
            LocalDownloads.dismissFailure(target.job.world, target.nativeId)
        } else {
            return failure("WRONG_STATE", "The job does not support this action.")
        }
        const observed = selectJob(args.id)
        if (observed.error && observed.error !== "TARGET_NOT_FOUND") return observed
        if (observed.job && (command !== "downloads.retry" || observed.job.state === "failed"))
            return failure("WRONG_STATE", "The job did not change as requested. Refresh downloads.list.")
        return { accepted: true, job: observed.job || null }
    }

    const pause = command === "downloads.pause"
    if (!(pause ? target.job.canPause : target.job.canResume))
        return failure("WRONG_STATE", "The job does not support this action in its current state.")

    if (target.owner === "album" && target.scope) {
        if (pause)
            VinylAlbumTorrents.pauseDownload(target.nativeId, target.scope)
        else
            VinylAlbumTorrents.resumeDownload(target.nativeId, target.scope)
    } else if (target.owner === "track" && target.scope) {
        if (pause)
            Download.pauseJob(target.nativeId)
        else
            Download.resumeJob(target.nativeId)
    } else if (target.owner === "local" && target.job.world === "theatre") {
        if (pause)
            LocalDownloads.pause("theatre", target.nativeId)
        else
            LocalDownloads.resume("theatre", target.nativeId)
    } else {
        return failure("UNAVAILABLE", "This job has no supported Downloads control.")
    }

    const observed = selectJob(args.id)
    return { accepted: true, job: observed.job || null }
}
