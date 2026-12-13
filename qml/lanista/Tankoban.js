function commands() {
    return [
        { name: "tankoban.open", description: "Open the Tankoban world.",
          arguments: {}, returns: "Acceptance of the existing world route." },
        { name: "tankoban.search", description: "Search the Tankoban manga and comics catalogues.",
          arguments: { query: "required string, 2 to 120 characters" },
          returns: "Acceptance. Poll tankoban.search_results." },
        { name: "tankoban.search_results", description: "Read the current Tankoban search and its catalogue identities.",
          arguments: { offset: "optional nonnegative integer, default 0" },
          returns: "Search status, up to 25 results and the next offset." },
        { name: "tankoban.open_result", description: "Open a title from the current completed Tankoban search.",
          arguments: { id: "required string result ID" },
          returns: "Acceptance and title identity. Poll tankoban.series_state." },
        { name: "tankoban.series_state", description: "Read the open Tankoban title and chapters or issues already loaded.",
          arguments: { offset: "optional nonnegative integer, default 0" },
          returns: "Title identity, catalogue status, entries and next offset." },
        { name: "tankoban.load_chapters", description: "Request the selected manga title's configured chapter catalogue.",
          arguments: { seriesId: "required string ID of the open manga title" },
          returns: "Acceptance. Poll tankoban.series_state." },
        { name: "tankoban.downloads", description: "List indexed chapters, manga volumes or comic issues in this profile.",
          arguments: { kind: "required string: chapter, volume or comic",
                       seriesId: "optional string series ID", offset: "optional nonnegative integer, default 0" },
          returns: "Up to 25 downloads with local availability and the next offset." },
        { name: "tankoban.open_download", description: "Open a locally available chapter, manga volume or comic issue.",
          arguments: { kind: "required string: chapter, volume or comic",
                       seriesId: "required string series ID", id: "required string download ID" },
          returns: "Acceptance and requested identity. Poll tankoban.reader_state." },
        { name: "tankoban.reader_state", description: "Read the active Tankoban reader's entry, page and layout.",
          arguments: {}, returns: "Entry identity, page count, current and presented page, readiness and layout." },
        { name: "tankoban.reader_control", description: "Navigate or change layout in the active Tankoban reader.",
          arguments: { id: "required string current reader entry ID",
                       action: "required string: next, previous, page, layout, direction, back or minimize",
                       page: "required 1-based integer for page",
                       layout: "required string for layout: single_page, paired_pages or long_strip",
                       direction: "required string for direction: ltr or rtl" },
          returns: "Acceptance. Poll tankoban.reader_state for the resulting state." }
    ]
}

function error(code, message) {
    return { error: code, message: message }
}

function identity(value) {
    var id = String(value === undefined || value === null ? "" : value)
    return /^[a-zA-Z0-9][a-zA-Z0-9:._-]{0,383}$/.test(id) ? id : ""
}

function offsetOf(args) {
    if (args.offset === undefined) return 0
    return Number.isSafeInteger(args.offset) && args.offset >= 0 ? args.offset : -1
}

function resultPage(rows, offset) {
    var end = offset + 25
    return { items: rows.slice(offset, end), total: rows.length, nextOffset: end < rows.length ? end : null }
}

function mounted(layer) {
    return layer.active && layer.status === Loader.Ready ? layer.item : null
}

function searchPage() {
    var page = mounted(worldSearchLayer)
    return page && page.searchMode === "Tankoban" ? page : null
}

function searchStatus(page) {
    if (!page.lastDispatchedQuery || page.lastDispatchedQuery !== page.query.trim()) return "idle"
    if (page.searching) return "loading"
    if (!page.searched) return "idle"
    if (page.searchError) return page.results.length ? "partial" : "failed"
    return "ready"
}

function resultIdentity(row) {
    var data = row && row.data
    if (!data || data.notice) return ""
    if (data.gcd && /^[1-9][0-9]*$/.test(String(data.gcdId))) return "gcd:" + data.gcdId
    if (/^[1-9][0-9]*$/.test(String(data.malId))) return "mal:" + data.malId
    return ""
}

function searchResults(page, args) {
    var offset = offsetOf(args)
    if (offset < 0) return error("INVALID_ARGUMENT", "offset must be a nonnegative integer.")
    var status = searchStatus(page)
    var rows = status === "ready" || status === "partial" ? page.results : []
    var results = []
    for (var i = 0; i < rows.length; ++i) {
        var id = resultIdentity(rows[i])
        if (!id) continue
        results.push({ id: id, title: String(rows[i].title || ""),
                       kind: id.startsWith("gcd:") ? "comic" : "manga" })
    }
    var result = resultPage(results, offset)
    result.status = status
    return result
}

function openResult(win, page, args) {
    if (typeof args.id !== "string" || !identity(args.id))
        return error("INVALID_ARGUMENT", "Specify a Tankoban search result id.")
    var status = searchStatus(page)
    if (status !== "ready" && status !== "partial")
        return error("UNAVAILABLE", "The current Tankoban search has no completed results.")
    for (var i = 0; i < page.results.length; ++i) {
        var row = page.results[i]
        if (resultIdentity(row) !== args.id) continue
        if (args.id.startsWith("mal:")) {
            // The search owner already resolved this ID. Keep it stable while title facts load.
            win.closeWorldSearch()
            win.openSeries(row.data.title, row.data.malId, { seriesId: args.id })
        } else {
            page.openItem(row.data)
        }
        return { accepted: true, id: args.id }
    }
    return error("WRONG_TARGET", "This title is absent from the current Tankoban search results.")
}

function currentManga() {
    return seriesLayer.legacyWeebCentral ? null : mounted(seriesLayer)
}

function titleState(args) {
    var offset = offsetOf(args)
    if (offset < 0) return error("INVALID_ARGUMENT", "offset must be a nonnegative integer.")
    var western = mounted(westernLayer)
    var locg = mounted(comicSeriesLayer)
    var page = western || locg || currentManga()
    if (!page) return error("UNAVAILABLE", "Open a Tankoban title first.")
    var manga = !western && !locg
    var rows = manga ? page.chapterRows : (page.releases || page.chaptersModel)
    var entries = []
    for (var i = 0; i < rows.length; ++i) {
        var entry = rows[i]
        var id = identity(entry.id)
        if (id) entries.push({ id: id, label: String(entry.name || entry.label || ""),
                               number: String(entry.number === undefined ? "" : entry.number) })
    }
    var result = resultPage(entries, offset)
    result.seriesId = identity(locg === page ? page.locgId : page.seriesId)
    result.title = String(page.seriesTitle || "")
    result.kind = manga ? "manga" : "comic"
    if (page.loading || (manga && page.chaptersLoading)) result.status = "loading"
    else if (!result.seriesId) result.status = "unresolved"
    else if ((manga && page.chaptersError) || (!manga && (page.errorMsg || page.notAvailable)))
        result.status = "unavailable"
    else if (manga && !page.chapterMode && !page.fromVault) result.status = "not_requested"
    else result.status = "ready"
    return result
}

function loadChapters(args) {
    if (typeof args.seriesId !== "string" || !identity(args.seriesId))
        return error("INVALID_ARGUMENT", "Specify the open manga seriesId.")
    var page = currentManga()
    if (!page || page.loading || mounted(westernLayer) || mounted(comicSeriesLayer)
            || page.seriesId !== args.seriesId)
        return error("WRONG_TARGET", "The requested manga title is not the open title.")
    if (page.fromVault || page.openChapterId || searchPage())
        return error("UNAVAILABLE", "Open the manga title's own catalogue first.")
    // The standard title page can load English metadata without the acquisition addon.
    var metadataOnlyAvailable = page.chapterCatalogueOnly !== undefined
        && page.selectedChapterLanguage === "en" && page.mangaEngineRef
        && typeof page.mangaEngineRef.weebChapterCatalogue === "function"
    if (!page.tankoyomiEnabled && !metadataOnlyAvailable)
        return error("UNAVAILABLE", "Tankoyomi is required to request this chapter catalogue.")
    if (!page.chaptersLoading) page.requestChapterMode()
    return { accepted: true, seriesId: args.seriesId }
}

function downloadStore(kind) {
    if (kind === "chapter") return typeof Downloads !== "undefined" ? Downloads : null
    if (kind === "volume") return typeof TankobanVolumes !== "undefined" ? TankobanVolumes : null
    return typeof Comics !== "undefined" ? Comics : null
}

function downloadRows(kind, store) {
    if (kind === "chapter") return store.downloadedChapters()
    if (kind === "volume") return store.downloadedVolumes()
    return store.downloadedIssues()
}

function canRouteDownload(kind, row) {
    return identity(row.id).length && identity(row.seriesId).length
        && (kind !== "comic" || row.packRole || /^(gc:.+|gcd:[1-9][0-9]*)$/.test(row.seriesId))
}

function locallyAvailable(kind, row) {
    return canRouteDownload(kind, row) && !row.missing && Number(row.pages) > 0
}

function downloads(win, args, open) {
    var kind = args.kind
    if (kind !== "chapter" && kind !== "volume" && kind !== "comic")
        return error("INVALID_ARGUMENT", "kind must be chapter, volume or comic.")
    if ((open || args.seriesId !== undefined) && (typeof args.seriesId !== "string" || !identity(args.seriesId)))
        return error("INVALID_ARGUMENT", "Specify a download seriesId.")
    var store = downloadStore(kind)
    if (!store) return error("UNAVAILABLE", "This download store is unavailable.")
    var rows = downloadRows(kind, store)
    if (!open) {
        var offset = offsetOf(args)
        if (offset < 0) return error("INVALID_ARGUMENT", "offset must be a nonnegative integer.")
        var items = []
        for (var i = 0; i < rows.length; ++i) {
            var row = rows[i]
            if (!identity(row.id) || !identity(row.seriesId) || (args.seriesId !== undefined && row.seriesId !== args.seriesId))
                continue
            items.push({ id: row.id, seriesId: row.seriesId, kind: kind, title: String(row.seriesTitle || ""),
                         label: String(row.label || ""), pageCount: Number(row.pages) || 0,
                         available: Boolean(locallyAvailable(kind, row)) })
        }
        items.sort(function(a, b) { return a.seriesId.localeCompare(b.seriesId) || a.id.localeCompare(b.id) })
        return resultPage(items, offset)
    }

    if (typeof args.id !== "string" || !identity(args.id))
        return error("INVALID_ARGUMENT", "Specify an indexed download id.")
    if (activeReader()) return error("UNAVAILABLE", "Leave the active Tankoban reader before opening a download.")
    for (var j = 0; j < rows.length; ++j) {
        var entry = rows[j]
        if (entry.id !== args.id || entry.seriesId !== args.seriesId) continue
        var state = (store.statusOf(entry.id) || {}).state
        var readyState = kind === "volume" ? "ready" : "done"
        if (!locallyAvailable(kind, entry) || state !== readyState || !store.localPages(entry.id).length)
            return error("UNAVAILABLE", "This download has no readable local pages.")
        if (searchPage()) win.closeWorldSearch()
        win.routeDownloadItem({ world: "tankoban", kind: kind, itemKind: kind, id: entry.id,
                                seriesId: entry.seriesId, seriesTitle: entry.seriesTitle, packRole: entry.packRole })
        return { accepted: true, id: entry.id, seriesId: entry.seriesId, kind: kind }
    }
    return error("WRONG_TARGET", "This download is absent from the selected series and store.")
}

function activeReader() {
    var pages = [mounted(comicSeriesLayer), mounted(westernLayer), currentManga()]
    for (var i = 0; i < pages.length; ++i) {
        var page = pages[i]
        if (page && page.openChapterId && page.lanistaReader && page.lanistaReader.visible)
            return page.lanistaReader
    }
    return null
}

function readerState(reader) {
    if (!reader) return { active: false }
    return { active: true, id: identity(reader.readerSourceId || reader.chapterId),
             seriesId: identity(reader.seriesId),
             kind: reader.western ? "comic" : reader.entryKind === "tankoban" ? "volume" : "chapter",
             ready: reader.readerReady, page: reader.currentPage, pageCount: reader.readerPageCount,
             presentedPage: reader.presentedPage, layout: reader.layout, direction: reader.order }
}

function controlReader(reader, args) {
    if (typeof args.id !== "string" || !identity(args.id))
        return error("INVALID_ARGUMENT", "Specify the active reader entry id.")
    if (!reader || args.id !== String(reader.readerSourceId || reader.chapterId))
        return error("WRONG_TARGET", "The requested entry is not active in the Tankoban reader.")
    if (args.action === "back") reader.backRequested()
    else if (args.action === "minimize") reader.goMinimize()
    else {
        if (!reader.readerPageCount || reader.modalOpen)
            return error("UNAVAILABLE", "Reader page controls are unavailable while opening or in a modal.")
        switch (args.action) {
        case "next": reader.pageNext(); break
        case "previous": reader.pagePrev(); break
        case "page":
            if (!Number.isSafeInteger(args.page) || args.page < 1 || args.page > reader.readerPageCount)
                return error("INVALID_ARGUMENT", "page must be within the active entry's 1-based page range.")
            reader.goToPageIndex(args.page)
            break
        case "layout":
            if (args.layout !== "single_page" && args.layout !== "paired_pages" && args.layout !== "long_strip")
                return error("INVALID_ARGUMENT", "Unknown reader layout.")
            reader.setLayout(args.layout)
            break
        case "direction":
            if (args.direction !== "ltr" && args.direction !== "rtl")
                return error("INVALID_ARGUMENT", "direction must be ltr or rtl.")
            reader.setOrder(args.direction)
            break
        default: return error("INVALID_ARGUMENT", "Unknown reader action.")
        }
    }
    return { accepted: true, id: args.id }
}

function run(win, command, args) {
    args = args || {}
    switch (command) {
    case "tankoban.open":
        win.openWorld("Tankoban")
        if (worldStack.current !== "Tankoban") return error("UNAVAILABLE", "Tankoban is unavailable.")
        return { accepted: true, world: "Tankoban" }
    case "tankoban.search":
        var query = typeof args.query === "string" ? args.query.trim() : ""
        if (query.length < 2 || query.length > 120)
            return error("INVALID_ARGUMENT", "Search query must contain 2 to 120 characters.")
        if (activeReader()) return error("UNAVAILABLE", "Leave the active Tankoban reader before searching.")
        if (worldStack.current !== "Tankoban") win.openWorld("Tankoban")
        if (worldStack.current !== "Tankoban") return error("UNAVAILABLE", "Tankoban is unavailable.")
        if (!searchPage()) {
            if (worldSearchLayer.active) win.closeWorldSearch()
            win.openSearch()
        }
        var page = searchPage()
        if (!page) return error("UNAVAILABLE", "Tankoban search is unavailable.")
        page.fillAndSearch(query)
        return { accepted: true }
    case "tankoban.search_results":
    case "tankoban.open_result":
        var search = searchPage()
        if (!search) return error("UNAVAILABLE", "Tankoban search is not open.")
        return command === "tankoban.search_results" ? searchResults(search, args) : openResult(win, search, args)
    case "tankoban.series_state": return titleState(args)
    case "tankoban.load_chapters": return loadChapters(args)
    case "tankoban.downloads": return downloads(win, args, false)
    case "tankoban.open_download": return downloads(win, args, true)
    case "tankoban.reader_state": return readerState(activeReader())
    case "tankoban.reader_control": return controlReader(activeReader(), args)
    default: return error("UNKNOWN_COMMAND", "Unknown Tankoban command.")
    }
}
