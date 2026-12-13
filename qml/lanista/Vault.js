function commands() {
    return [
        {name: "vault.open", description: "Open the Vault library.", arguments: {},
         returns: "Accepted request and observed Vault state."},
        {name: "vault.status", description: "Read Vault navigation, catalogue and scan status.", arguments: {},
         returns: "Page visibility, catalogue readiness and native scan progress."},
        {name: "vault.browse", description: "List a page of local Vault titles.", arguments: {
            shelf: "optional string: all, movies, shows, books, audiobooks, audio, manga or unmatched",
            offset: "optional integer: zero-based row offset, default 0",
            limit: "optional integer: 1 to 50, default 20"
         }, returns: "Bounded title rows with opaque IDs, total, next offset and catalogue readiness."},
        {name: "vault.search", description: "Search the local Vault catalogue.", arguments: {
            query: "required string: search text, 1 to 160 characters",
            shelf: "optional string: all, movies, shows, books, audiobooks, audio, manga or unmatched",
            offset: "optional integer: zero-based row offset, default 0",
            limit: "optional integer: 1 to 50, default 20"
         }, returns: "Bounded matching title rows with opaque IDs, total, next offset and catalogue readiness."},
        {name: "vault.openDetail", description: "Open a catalogue title's detail page.", arguments: {
            id: "required string: opaque title ID from vault.browse or vault.search"
         }, returns: "Accepted navigation request and observed Vault state."}
    ]
}

function error(code, message) {
    return {error: code, message: message}
}

function status(library) {
    const page = vaultLayer.item
    const folderScan = library.folderScan || {}
    const scanning = library.scanning
    const scanPhase = scanning ? library.scanPhase || "discovering" : ""
    const detail = page && (page.currentView === "mangaChapters" ? page.currentManga
        : page.currentView === "musicTracks" ? page.currentMusic : null)
    let pageState = "closed"
    if (vaultLayer.returnContext) pageState = "parked"
    else if (vaultLayer.visible) pageState = "visible"
    else if (vaultLayer.open) pageState = page ? "obscured" : "loading"

    return {
        page: pageState,
        view: page ? page.currentView : "",
        detailId: detail ? rowId(detail) : "",
        destination: vaultLayer.returnContext ? vaultLayer.returnContext.destination : "",
        catalogue: {
            ready: !!page && !page.adapter.localShelvesUpdating,
            titles: page ? page.adapter.allItems.length : null,
            revision: library.revision
        },
        scan: {
            active: scanning || !!folderScan.root,
            scanning: scanning,
            phase: folderScan.showPhase || (folderScan.catalogue ? "catalogue" : scanPhase),
            done: scanning ? library.scanDone : 0,
            total: scanning ? library.scanTotal : 0,
            folderDone: folderScan.fileDone ?? (scanning ? library.scanFolderDone : 0),
            folderTotal: folderScan.fileTotal ?? (scanning ? library.scanFolderTotal : 0),
            firstImport: library.firstFolderIndexing,
            indexedItems: library.itemCount
        }
    }
}

function rowId(row) {
    // Vault group keys can include absolute paths. Keep them inside the application.
    return row.seriesKey ? Qt.md5(row.nativeKind + ":" + row.seriesKey) : ""
}

function isPathOrUrl(text) {
    return /^(?:[\\/]|~[\\/])|[a-z]:[\\/]|[a-z][a-z0-9+.-]*:\/\//i.test(text)
}

function titleLabel(value) {
    const label = String(value || "").trim()
    return isPathOrUrl(label) ? "" : label.slice(0, 180)
}

function list(page, args, search) {
    const shelf = args.shelf === undefined ? "all" : args.shelf
    if (["all", "movies", "shows", "books", "audiobooks", "audio", "manga", "unmatched"].indexOf(shelf) < 0)
        return error("BAD_ARGUMENT", "Choose a Vault catalogue shelf listed by this command.")

    const limit = args.limit === undefined ? 20 : args.limit
    const offset = args.offset === undefined ? 0 : args.offset
    if (!Number.isSafeInteger(limit) || limit < 1 || limit > 50
            || !Number.isSafeInteger(offset) || offset < 0)
        return error("BAD_ARGUMENT", "Use an integer limit from 1 to 50 and a non-negative integer offset.")

    let query = ""
    if (search) {
        if (typeof args.query !== "string" || args.query.length > 160 || !args.query.trim())
            return error("BAD_ARGUMENT", "Provide search text of 1 to 160 characters.")
        query = args.query.trim()
        if (isPathOrUrl(query)) return error("BAD_ARGUMENT", "Search by title or a term from the catalogue.")
    }

    const adapter = page.adapter
    const rows = search ? adapter.search(query, shelf, "") : adapter.rowsForKind(shelf)
    const end = Math.min(offset + limit, rows.length)
    return {
        ready: !adapter.localShelvesUpdating,
        total: rows.length,
        nextOffset: end < rows.length ? end : null,
        items: rows.slice(offset, end).map(row => ({
            id: rowId(row),
            kind: row.audiobook ? "audiobook" : row.kind,
            title: titleLabel(row.title),
            identified: !!row.identified,
            offline: !!row.offline
        }))
    }
}

function hasDetail(row, library) {
    const items = row.items || []
    if (row.nativeKind === "comic") return true
    if (row.nativeKind === "video")
        return !!row.identity && row.identity.world === "Theatre" && !!row.identity.identityId
    if (!items.length) return false
    if (row.nativeKind === "book") return !!items[0].id
    if (row.nativeKind === "audio") {
        if (row.audiobook)
            return !!items[0].id && !!library.audiobookCopy(items[0].id).recordingKey
        return String(row.seriesKey).startsWith("audio::") || items.length > 1
    }
    return false
}

function openDetail(page, library, args) {
    if (typeof args.id !== "string" || !/^[a-f0-9]{32}$/.test(args.id))
        return error("BAD_ARGUMENT", "Use a Vault title ID from browse or search.")
    if (!vaultLayer.visible || page.scanScreenActive || page.matteImport || page.cardVisible
            || page.providerConnectionOpen)
        return error("UNAVAILABLE", "Vault's catalogue must be visible to open a title.")

    const row = page.adapter.allItems.find(item => !item.serverId && rowId(item) === args.id)
    if (!row)
        return error("WRONG_TARGET", "The title is no longer in the visible local catalogue.")
    if (!hasDetail(row, library))
        return error("UNAVAILABLE", "This title has no available detail route.")
    if (!page.canOpenTitle(row))
        return error("BUSY", "Vault is still indexing this title.")

    page.openRow(row, false)
    return {accepted: true, id: args.id, state: status(library)}
}

function run(win, command, args) {
    if (command !== "vault.open" && command !== "vault.status" && command !== "vault.browse"
            && command !== "vault.search" && command !== "vault.openDetail")
        return error("UNKNOWN_COMMAND", "Unknown Vault command.")
    if (typeof VaultLibrary === "undefined" || !VaultLibrary)
        return error("UNAVAILABLE", "The Vault library is unavailable.")

    args = args || {}
    if (command === "vault.status") return status(VaultLibrary)
    if (command === "vault.open") {
        if (win.immersiveSurfaceOpen)
            return error("UNAVAILABLE", "Close the active player or reader to open Vault.")
        if (!vaultLayer.open) win.openVaultPage()
        return {accepted: true, state: status(VaultLibrary)}
    }

    const page = vaultLayer.item
    if (!page || !page.adapter)
        return error("UNAVAILABLE", "Open Vault and wait for its catalogue to load.")
    if (command === "vault.openDetail") return openDetail(page, VaultLibrary, args)
    return list(page, args, command === "vault.search")
}
