function commands() {
    return [
        {
            name: "theatre.search",
            description: "Search the title catalogue in the active Theatre world.",
            arguments: { query: "required string, 2 to 160 characters" },
            returns: "accepted, query; poll theatre.results with that query"
        },
        {
            name: "theatre.results",
            description: "Read Theatre results for the current exact search query.",
            arguments: { query: "required string matching theatre.search" },
            returns: "query, status, results [{id, type, title, year}]"
        },
        {
            name: "theatre.open",
            description: "Open a Theatre title by catalogue ID in the active Theatre world.",
            arguments: { id: "required string IMDb or supported anime catalogue ID", type: "required string movie or series" },
            returns: "accepted, id, type; poll theatre.detail with that ID"
        },
        {
            name: "theatre.detail",
            description: "Read metadata and episode identities for the active Theatre title.",
            arguments: { id: "required string title ID", offset: "optional nonnegative integer episode offset" },
            returns: "id, resolvedId, type, status, title, year, episodeCount, episodes, nextOffset"
        },
        {
            name: "theatre.sources",
            description: "Read discovery status and counts from the active title's Sources sheet.",
            arguments: { id: "required string title ID", mediaId: "optional string exact movie or episode ID" },
            returns: "id, open and, while open, mediaId, mode, status and source counts"
        }
    ]
}

function fail(code, message) {
    return { error: code, message: message }
}

function isTitleId(value) {
    return typeof value === "string"
        && /^(tt\d{7,12}|(?:mal|kitsu|anilist|anidb):[1-9]\d{0,9})$/.test(value)
}

function isMediaId(value) {
    return typeof value === "string"
        && /^(tt\d{7,12}|(?:mal|kitsu|anilist|anidb):[1-9]\d{0,9})(?::\d{1,6}){0,2}$/.test(value)
}

function hasLocation(value) {
    return /(?:^|\s)[/\\]|[a-z][a-z0-9+.-]*:\/\/|(?:file|magnet|data):|[a-z]:[\\/]|\\\\/i.test(value)
}

function safeTitle(value) {
    const title = String(value || "").trim()
    return hasLocation(title) ? "" : title.slice(0, 200)
}

function episodeNumber(value) {
    const number = Number(value)
    return Number.isSafeInteger(number) && number >= 0 ? number : null
}

function year(value) {
    const match = /^(\d{4})(?:\D|$)/.exec(String(value || ""))
    return match ? Number(match[1]) : null
}

function readyItem(layer) {
    return layer.active && layer.status === Loader.Ready ? layer.item : null
}

function searchPage() {
    const page = readyItem(worldSearchLayer)
    return page && worldSearchLayer.searchMode === "Theatre" && page.searchMode === "Theatre" ? page : null
}

function search(win, query) {
    if (win.immersiveSurfaceOpen || theatreSeriesLayer.active
            || (win.fullWindowPageOpen && !searchPage()))
        return fail("WRONG_TARGET", "Open Theatre's catalogue or search first.")
    if (!worldSearchLayer.active) win.openSearch()
    const page = searchPage()
    if (!page) return fail("UNAVAILABLE", "Theatre search is unavailable.")
    page.fillAndSearch(query)
    return { accepted: true, query: query }
}

function results(query) {
    const page = searchPage()
    if (!page || page.lastDispatchedQuery !== query || page.query.trim() !== query)
        return fail("STALE_TARGET", "Theatre is no longer searching for that query.")
    if (page.searching) return { query: query, status: "loading", results: [] }
    if (!page.searched) return fail("UNAVAILABLE", "Theatre search has no completed request.")

    const rows = page.results.slice(0, 40).filter(function(row) {
        return row && row.data && isTitleId(row.data.id)
            && (row.data.type === "movie" || row.data.type === "series")
    }).map(function(row) {
        return {
            id: row.data.id,
            type: row.data.type,
            title: safeTitle(row.title),
            year: year(row.data.releaseInfo || row.data.year)
        }
    })
    return {
        query: query,
        status: page.searchError ? (rows.length ? "partial" : "failed") : "ready",
        results: rows
    }
}

function openTitle(win, id, type) {
    if (win.immersiveSurfaceOpen || (win.fullWindowPageOpen && !theatreSeriesLayer.active && !searchPage()))
        return fail("WRONG_TARGET", "Open Theatre's catalogue, search or title page first.")
    if (searchPage()) win.closeWorldSearch()
    win.openTheatreSeries({ id: id, type: type })
    return { accepted: true, id: id, type: type }
}

function detail(page, id, offset) {
    const status = page.loading ? "loading" : page.errorMsg ? "failed" : "ready"
    const resolvedId = page.currentId()
    const videos = status === "ready" ? page.videos : []
    const end = Math.min(offset + 50, videos.length)
    const episodes = []
    for (let i = offset; i < end; ++i) {
        const video = videos[i]
        if (!video) continue
        const mediaId = page.episodeStreamId(video)
        if (!isMediaId(mediaId)) continue
        episodes.push({
            mediaId: mediaId,
            season: episodeNumber(page.episodeSeason(video)),
            episode: episodeNumber(page.episodeNumber(video)),
            title: safeTitle(video.title || video.name)
        })
    }
    return {
        id: id,
        resolvedId: isTitleId(resolvedId) ? resolvedId : "",
        type: page.mediaType === "series" ? "series" : "movie",
        status: status,
        title: safeTitle(page.title),
        year: year(page.year),
        episodeCount: videos.length,
        episodes: episodes,
        nextOffset: end < videos.length ? end : null
    }
}

function sources(page, id, expectedMediaId) {
    // Both Theatre title layouts own one direct SourcesSheet child.
    const sheet = Array.from(page.children).find(child => child.objectName === "sourcesSheet")
    if (!sheet) return fail("UNAVAILABLE", "Theatre Sources sheet is unavailable.")
    if (expectedMediaId !== undefined && (!sheet.open || sheet.subId !== expectedMediaId))
        return fail("STALE_TARGET", "Theatre Sources is no longer open for that media ID.")
    if (!sheet.open) return { id: id, open: false }

    const status = sheet.loading || sheet.nuvioPending ? "loading" : sheet.timedOut ? "timed_out" : "ready"
    return {
        id: id,
        open: true,
        mediaId: isMediaId(sheet.subId) ? sheet.subId : "",
        mode: sheet.mode,
        status: status,
        rowCount: sheet.baseRows().length,
        visibleCount: sheet.rowCount,
        localCount: sheet.vaultLocalRows.length,
        homeServerCount: sheet.homeServerRows.length,
        stremioCount: sheet.rows.length,
        nuvioCount: sheet.nuvioRows.length
    }
}

function run(win, command, args) {
    const input = args || {}
    if (command === "theatre.search" || command === "theatre.results") {
        const query = typeof input.query === "string" ? input.query.trim() : ""
        if (query.length < 2 || query.length > 160)
            return fail("INVALID_ARGUMENT", "Query must contain 2 to 160 characters.")
        if (hasLocation(query)) return fail("INVALID_ARGUMENT", "Search by title text.")
        if (worldStack.current !== "Theatre")
            return fail("WRONG_TARGET", "Theatre is not the active world.")
        return command === "theatre.search" ? search(win, query) : results(query)
    }
    if (command !== "theatre.open" && command !== "theatre.detail" && command !== "theatre.sources")
        return fail("UNKNOWN_COMMAND", "Unknown Theatre command.")
    if (!isTitleId(input.id)) return fail("INVALID_ARGUMENT", "Use a supported Theatre title ID.")
    if (command === "theatre.open") {
        if (input.type !== "movie" && input.type !== "series")
            return fail("INVALID_ARGUMENT", "Type must be movie or series.")
        if (worldStack.current !== "Theatre")
            return fail("WRONG_TARGET", "Theatre is not the active world.")
        return openTitle(win, input.id, input.type)
    }

    if (!theatreSeriesLayer.active || !theatreSeriesLayer.pendingItem
            || theatreSeriesLayer.pendingItem.id !== input.id)
        return fail("STALE_TARGET", "That Theatre title is no longer open.")
    const page = readyItem(theatreSeriesLayer)
    if (!page) return fail("UNAVAILABLE", "Theatre title page is unavailable.")
    if (command === "theatre.sources") {
        if (input.mediaId !== undefined && !isMediaId(input.mediaId))
            return fail("INVALID_ARGUMENT", "Use a supported Theatre movie or episode ID.")
        return sources(page, input.id, input.mediaId)
    }

    const offset = input.offset === undefined ? 0 : input.offset
    if (!Number.isSafeInteger(offset) || offset < 0)
        return fail("INVALID_ARGUMENT", "Offset must be a nonnegative integer.")
    return detail(page, input.id, offset)
}
