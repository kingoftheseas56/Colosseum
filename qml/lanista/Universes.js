function commands() {
    return [
        { name: "universes.list", description: "Browse the live Universes or Tributes roster.",
          arguments: { kind: "optional string: universe (default) or tribute",
                       query: "optional string: case-insensitive name substring",
                       offset: "optional integer: zero-based result offset",
                       limit: "optional integer: 1–50 results (default 30)" },
          returns: "Paged entries with exact roster names and route kinds." },
        { name: "universes.open", description: "Open an exact roster entry in Colosseum.",
          arguments: { name: "required string: exact name from universes.list",
                       kind: "optional string: universe (default) or tribute" },
          returns: "Accepted route. Poll universes.state for loader and foreground status." },
        { name: "universes.state", description: "Read the active Universe route and opening state.",
          arguments: {}, returns: "Active page, pending opening, and foreground state." },
        { name: "universes.items", description: "Browse exact media routes on the open literary or anime Universe.",
          arguments: { name: "required string: exact active Universe name",
                       medium: "optional string: medium from an item (e.g. screen, book, manga, audiobook)",
                       query: "optional string: case-insensitive title or item key substring",
                       offset: "optional integer: zero-based result offset",
                       limit: "optional integer: 1–50 results (default 30)" },
          returns: "A page of title, medium, exact selection key and local availability." },
        { name: "universes.open-item", description: "Send an exact item from the open Universe to its media page.",
          arguments: { name: "required string: exact active Universe name",
                       key: "required string: item key from universes.items" },
          returns: "Accepted route. The owning world loads the destination." },
        { name: "universes.close", description: "Close the foreground Universe or cancel its pending opening.",
          arguments: { name: "required string: exact active or pending Universe name" },
          returns: "Accepted close using the shell's Universe return path." }
    ]
}

function fail(code, message) {
    return { error: code, message: message }
}

function nonempty(value, maxLength) {
    return typeof value === "string" && value.length > 0 && value.length <= maxLength
        && value.trim() === value
}

function pageArgs(args) {
    const offset = args.offset === undefined ? 0 : args.offset
    const limit = args.limit === undefined ? 30 : args.limit
    const query = args.query === undefined ? "" : args.query
    if (!Number.isSafeInteger(offset) || offset < 0)
        return fail("INVALID_ARGUMENT", "offset must be a non-negative integer.")
    if (!Number.isSafeInteger(limit) || limit < 1 || limit > 50)
        return fail("INVALID_ARGUMENT", "limit must be an integer from 1 to 50.")
    if (typeof query !== "string" || query.length > 160)
        return fail("INVALID_ARGUMENT", "query must be a string of at most 160 characters.")
    return { offset: offset, limit: limit, query: query.trim().toLowerCase() }
}

function paged(items, page) {
    const end = Math.min(page.offset + page.limit, items.length)
    return { items: items.slice(page.offset, end), total: items.length,
             nextOffset: end < items.length ? end : null }
}

function foreground(win) {
    if (universeTrailer.active || theatreRemoval.shown || essentialInstallDialog.visible)
        return ""
    return win.lanistaUniverseBackAction()
}

function state(win) {
    const active = universeLayer.active
    const ready = active && !!universeLayer.item
    const phase = universeOpening.phase
    const front = foreground(win)
    return {
        foregroundSurface: universeTrailer.active ? "universeTrailer" : front,
        opening: phase ? { name: universeOpening.universeName, phase: phase } : null,
        active: active ? {
            name: universeLayer.universeName,
            kind: universeLayer.templatePage || universeLayer.plain ? "universe" : "tribute",
            template: universeLayer.templatePage || (universeLayer.plain ? "extension" : "tribute"),
            ready: ready, visible: universeLayer.visible, parked: universeLayer.parkedForVinyl,
            explorable: ready && universeLayer.nativePage,
            foreground: ready && universeLayer.visible
                        && (front === "universe" || front === "onePieceAtlasTransient")
        } : null,
        trailerActive: universeTrailer.active
    }
}

function exactId(value) {
    return /^[A-Za-z0-9_-][A-Za-z0-9_.:-]{0,159}$/.test(String(value || ""))
}

function positiveInteger(value) {
    return /^\d+$/.test(String(value || "")) && Number(value) > 0
}

// Only media routes with the identity their existing handler needs are exposed.
function itemKey(entry, template) {
    if (!entry || entry.resolved === false || !nonempty(entry.title, 250)) return ""
    const medium = entry.medium
    let id
    switch (medium) {
    case "book":
        if (positiveInteger(entry.id)) id = entry.id
        break
    case "screen":
        if ((entry.type === "movie" || entry.type === "series") && exactId(entry.seriesId || entry.id)) {
            id = entry.seriesId || entry.id
            if (entry.requestedSeason !== undefined) {
                if (!Number.isSafeInteger(entry.requestedSeason) || entry.requestedSeason < 0) return ""
                id += ":season:" + entry.requestedSeason
            }
        }
        break
    case "manga":
        if (entry.provider === "tankoban") {
            if (/^mal:\d+:[A-Za-z0-9_-]+$/.test(String(entry.seriesId || ""))) id = entry.seriesId
        } else if ((template === "animeUniverse" || entry.provider === "anilist")
                && positiveInteger(entry.malId)) {
            id = "mal:" + entry.malId
        }
        if (id && entry.requestedVolumeNumber !== undefined) {
            if (!positiveInteger(entry.requestedVolumeNumber)) return ""
            id += ":volume:" + entry.requestedVolumeNumber
        }
        break
    case "audiobook":
        if (exactId(entry.workId) && exactId(entry.recordingId)) id = entry.workId + ":" + entry.recordingId
        break
    case "comic":
        if (/^gcd:\d+$/.test(String(entry.id || ""))
                && /^https:\/\/www\.comics\.org\/(issue|series)\/\d+\/$/.test(entry.catalogueUrl || ""))
            id = entry.id
        else if (positiveInteger(entry.posts?.[0]))
            id = "posts:" + entry.posts[0]
        break
    case "music":
        if (/^MPREb_[A-Za-z0-9_-]+$/.test(String(entry.browseId || ""))) id = entry.browseId
        break
    case "clip":
        if (/^[A-Za-z0-9_-]{11}$/.test(String(entry.videoId || ""))) id = entry.videoId
        break
    case "onePace":
        if (entry.id === "pp_onepace") id = entry.id
        break
    }
    return exactId(id) ? medium + ":" + id : ""
}

function animeRoutes(page, add, group) {
    add(page.seasons, page.animeSlides, page.films, page.liveFilms, page.novels,
        page.albums, page.specials)
    group(page.filmEras, page.shelves)
    const profile = page.profile
    for (const theme of page.themeGroups.length ? page.themeGroups : [profile])
        add(page.entries(theme?.openings), page.entries(theme?.endings))

    const series = page.mangaSeries.length ? page.mangaSeries : [profile?.manga]
    for (const work of series) {
        if (!work || !positiveInteger(work.malId)) continue
        add([Object.assign({}, work, { medium: "manga" })])
        for (const volume of work.volumes || []) {
            add([{ medium: "manga", title: work.title + " · Volume " + volume.number,
                   malId: work.malId, requestedVolumeNumber: volume.number,
                   catalogueWork: work }])
        }
    }
    add(page.editions.map(entry => Object.assign({}, entry, { medium: "manga" })))
}

function literaryRoutes(page, add, group) {
    add(page.books, page.films, page.screens, page.episodes, page.seriesSlides,
        page.liveAction, page.recordings, page.albums, page.additionalScores, page.comicWorks)
    group(page.seriesReelGroups, page.mangaShelves, page.companionBookGroups,
          page.continuationGroups, page.audioDramaShelves, page.audioCompanionShelves,
          page.scoreShelves, page.bookShelves, page.behindTheScenesShelves,
          page.residualShelves, page.screenDoubleBills)
    for (const shelf of page.mangaShelves || []) {
        for (const work of shelf.items || []) {
            for (let number = 1; number <= Math.min(work.volumeCount || 0, 500); ++number) {
                add([Object.assign({}, work, { title: work.title + " · Volume " + number,
                                              requestedVolumeNumber: number,
                                              catalogueWork: work })])
            }
        }
    }
}

function itemRoutes(page, template) {
    const routes = new Map()
    const add = (...lists) => {
        for (const list of lists) {
            for (const entry of list || []) {
                const key = itemKey(entry, template)
                if (key && !routes.has(key))
                    routes.set(key, entry)
            }
        }
    }
    const group = (...lists) => {
        for (const list of lists)
            for (const row of list || [])
                add(row.items)
    }
    if (template === "animeUniverse") animeRoutes(page, add, group)
    else literaryRoutes(page, add, group)
    return routes
}

function available(win, page, entry) {
    if (entry.medium === "music" || entry.medium === "clip") return page.musicAvailable === true
    if (entry.medium === "onePace")
        return win.installedExtensions.some(extension => extension?.id === "com.onepace.fedew"
                                                       && extension.enabled === true)
    return true
}

function routeItem(page, template, entry) {
    if (entry.medium === "manga" && entry.catalogueWork) {
        if (template === "animeUniverse") {
            page.openVolume(entry.requestedVolumeNumber, entry.catalogueWork)
            return
        }
        page.activate(Object.assign({}, entry.catalogueWork, {
            requestedVolumeNumber: entry.requestedVolumeNumber
        }))
        return
    }
    if (template === "animeUniverse" && entry.medium === "manga" && entry.provider === "tankoban") {
        page.seriesEntryRequested(entry)
        return
    }
    page.activate(entry)
}

function run(win, command, args) {
    args = args || {}
    if (command === "universes.state") return state(win)
    if (command === "universes.list" || command === "universes.open") {
        const kind = args.kind === undefined ? "universe" : args.kind
        if (kind !== "universe" && kind !== "tribute")
            return fail("INVALID_ARGUMENT", "kind must be universe or tribute.")
        const roster = win.lanistaUniverseRoster(kind === "tribute")
        if (command === "universes.list") {
            const page = pageArgs(args)
            if (page.error) return page
            const rows = roster.filter(entry => entry.name.toLowerCase().includes(page.query))
                .map(entry => ({ name: entry.name, kind: kind }))
            return paged(rows, page)
        }
        if (!nonempty(args.name, 160))
            return fail("INVALID_ARGUMENT", "Provide an exact name from universes.list.")
        const entry = roster.find(entry => entry.name === args.name)
        if (!entry) return fail("NOT_FOUND", "The requested entry is absent from the current roster.")
        const front = foreground(win)
        if (!["homeTop", "world", "universe"].includes(front))
            return fail("WRONG_SURFACE", "Return to a world, Home, or the Universe before opening an entry.")
        if (kind === "tribute") win.openTribute(entry)
        else win.openRosterUniverse(entry)
        return { accepted: true, name: entry.name, kind: kind }
    }

    if (!["universes.items", "universes.open-item", "universes.close"].includes(command))
        return fail("UNKNOWN_COMMAND", "Unknown Universes command.")
    if (!nonempty(args.name, 160))
        return fail("INVALID_ARGUMENT", "Provide the exact Universe name.")
    const current = state(win)
    const name = current.opening ? current.opening.name : current.active?.name
    if (args.name !== name)
        return fail("WRONG_TARGET", "The requested Universe is not active or opening.")
    if (command === "universes.close") {
        if (!["universe", "onePieceAtlasTransient"].includes(foreground(win)))
            return fail("WRONG_SURFACE", "The Universe does not own the foreground.")
        if (current.opening) win.cancelUniverseOpening()
        else win.closeUniverse()
        return { accepted: true, name: name }
    }
    if (current.opening || !current.active?.foreground)
        return fail("UNAVAILABLE", "Wait for the requested Universe to finish opening and take the foreground.")
    if (!current.active.explorable)
        return fail("UNAVAILABLE", "Exact item navigation is available on the literary and anime Universe pages.")

    const itemPage = universeLayer.item
    const template = current.active.template
    const routes = itemRoutes(itemPage, template)
    if (command === "universes.items") {
        const page = pageArgs(args)
        if (page.error) return page
        if (args.medium !== undefined && !nonempty(args.medium, 32))
            return fail("INVALID_ARGUMENT", "medium must be a non-empty string.")
        const rows = []
        for (const [key, item] of routes) {
            if (args.medium !== undefined && args.medium !== item.medium) continue
            if (!key.toLowerCase().includes(page.query) && !item.title.toLowerCase().includes(page.query))
                continue
            rows.push({ key: key, title: item.title, medium: item.medium,
                        available: available(win, itemPage, item) })
        }
        return Object.assign({ name: name }, paged(rows, page))
    }

    if (!nonempty(args.key, 180))
        return fail("INVALID_ARGUMENT", "Provide a key from universes.items.")
    const entry = routes.get(args.key)
    if (!entry) return fail("NOT_FOUND", "The item is absent from the active Universe catalogue.")
    if (!available(win, itemPage, entry))
        return fail("UNAVAILABLE", "The item's local route is currently unavailable.")
    routeItem(itemPage, template, entry)
    return { accepted: true, name: name, key: args.key, medium: entry.medium }
}
