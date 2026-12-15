// These operations run behind lanistaApp's isolated local-profile check.
// IDs exposed to clients must not reveal raw media IDs, paths or reopen payloads.
function commands() {
    const page = {offset: "optional nonnegative integer", limit: "optional 1-50, default 25",
                  revision: "optional store revision from previous page"}
    const write = {revision: "required current collections revision"}
    const target = {id: "collection ID from personal.collections"}
    const member = {memberId: "member ID or exact Theatre or Tankoban Library ID"}
    const metadata = {name: "collection name, 1-100 characters", description: "optional, up to 300 characters"}
    const result = "Committed collection metadata and new revision"
    return [
        {name: "personal.collections", description: "List named collections, optionally matching a name.",
         arguments: Object.assign({}, page, {query: "optional name substring"}), returns: "items, total, nextOffset, revision"},
        {name: "personal.collection", description: "Read collection details, ordered members and notes.",
         arguments: Object.assign({}, target, page, {kind: "optional group such as film, series, other or exact kind"}), returns: "collection, items, total, nextOffset, revision"},
        {name: "personal.memberships", description: "Find collections containing an exact saved member.",
         arguments: Object.assign({}, member, page), returns: "items, total, nextOffset, revision"},
        {name: "personal.create-collection", description: "Create a collection, optionally with an existing member.",
         arguments: Object.assign({}, write, metadata, {memberId: "optional member or Library ID"}), returns: result},
        {name: "personal.edit-collection", description: "Apply one atomic metadata, order, removal or note edit.",
         arguments: Object.assign({}, write, target, {name: "optional new name", description: metadata.description,
                     order: "optional permutation of all retained member IDs", remove: "optional member IDs to remove",
                     notes: "optional object mapping retained member IDs to notes up to 500 characters, empty clears"}),
         returns: result},
        {name: "personal.set-memberships", description: "Replace the editable memberships of an exact saved title.",
         arguments: Object.assign({}, write, member, {collectionIds: "array of editable collection IDs",
                     confirm: "required true to replace memberships"}), returns: "revision, collectionIds"},
        {name: "personal.delete-collection", description: "Delete an exact collection from the isolated profile.",
         arguments: Object.assign({}, write, target, {confirm: "required true"}), returns: "deletedId, revision"},
        {name: "personal.reload-collections", description: "Reload the stored collections after a conflict.",
         arguments: write, returns: "revision and collectionCount"},
        {name: "personal.library", description: "List saved titles in the selected Library.",
         arguments: Object.assign({}, page, {world: "theatre, tankoban, vinyl or biblio", query: "optional title substring",
             type: "optional media type", sort: "newest, oldest, title, year, lastRead or lastWatched", view: "true to apply controls on the open Theatre or Tankoban Library", filter: "Tankoban view filter: inProgress, downloaded or empty"}),
         returns: "items with opaque IDs, total, nextOffset, revision"},
        {name: "personal.library-entry", description: "Check a saved title by its exact Library ID.",
         arguments: {world: "theatre, tankoban, vinyl or biblio", id: "opaque ID from personal.library or use titleId", titleId: "known native title identity instead of id"},
         returns: "saved, item or null, revision"},
        {name: "personal.remove-library-entry", description: "Remove one saved Theatre or Tankoban title.",
         arguments: {world: "theatre or tankoban", id: "saved ID", revision: "Library revision", confirm: "required true"},
         returns: "deletedId, revision"},
        {name: "personal.history", description: "List local consumption records, most recent first.",
         arguments: Object.assign({}, page, {kind: "optional exact record kind"}), returns: "items, total, nextOffset, revision"},
        {name: "personal.history-entry", description: "Read activity and completion times for an exact record.",
         arguments: {id: "opaque ID from personal.history or use titleId and kind", titleId: "known native identity", kind: "required with titleId"}, returns: "item and revision"},
        {name: "personal.remove-history-entry", description: "Remove a History record only, leaving Continue unchanged.",
         arguments: {id: "history ID", revision: "History revision", confirm: "required true"}, returns: "deletedId, revision"}
    ].map(entry => Object.assign(entry, {strict: true}))
}

function failure(error, message) { return {error: error, message: message} }
function invalid(message) { return failure("INVALID_ARGUMENT", message) }
function absent() { return failure("NOT_FOUND", "The requested item is no longer available.") }
function conflict() { return failure("STALE_TARGET", "The store changed. Read the current revision and retry.") }
function validId(id) { return typeof id === "string" && /^[a-f0-9]{32}$/.test(id) }
function memberId(key) { return Qt.md5("member:" + key) }

function removeEntry(args, revision, row, remove, store) {
    if (!Number.isSafeInteger(args.revision) || args.confirm !== true)
        return invalid("Supply the revision and confirm removal.")
    if (args.revision !== revision) return conflict()
    if (!row) return absent()
    if (!remove(row)) return failure("SAVE_FAILED", "The entry could not be removed.")
    return {deletedId: args.id, revision: store.revision}
}

function page(rows, args, revision, project) {
    const offset = args.offset === undefined ? 0 : args.offset
    const limit = args.limit === undefined ? 25 : args.limit
    if (!Number.isSafeInteger(offset) || offset < 0 || !Number.isInteger(limit) || limit < 1 || limit > 50)
        return invalid("Use a nonnegative offset and a limit from 1 to 50.")
    if (args.revision !== undefined && args.revision !== revision) return conflict()
    const end = Math.min(offset + limit, rows.length)
    return {items: rows.slice(offset, end).map(project), total: rows.length,
            nextOffset: end < rows.length ? end : null, revision: revision}
}

function safeTitle(value) {
    if (typeof value !== "string" || /[\\\x00-\x1f]|(?:^|[\s"'=])\/|(?:file|magnet|data|ftp|https?):|\S+@\S+|[A-Za-z]:\/|\/\/|(?:^|\/)\.\.\//i.test(value))
        return ""
    return value.slice(0, 1024)
}

function libraryId(world, row) { return Qt.md5(JSON.stringify(["library", world, row.id])) }

function savedReference(world, row) {
    if (typeof CollectionsIdentity === "undefined" || !CollectionsIdentity) return null
    const payload = row.payload || {}
    let candidate
    if (world === "theatre") {
        candidate = CollectionsReferences.base(world, row.type, "theatre", row.id, "theatre-detail",
            row.title, row.cover, "", payload.libYear || payload.year)
        candidate.payload = {canonicalSourceId: payload.canonicalSourceId || "", art: payload.art || ""}
    } else if (world === "tankoban") {
        if (row.type === "comic" && /^locg:/.test(row.id)) candidate = CollectionsReferences.locg(row)
        else if (/^mal:/.test(row.id)) candidate = CollectionsReferences.manga(row, payload.author, payload.year)
    }
    if (!candidate) return null
    const resolved = CollectionsIdentity.collectionReference(candidate)
    return resolved.ok ? resolved.reference : null
}

function selector(args) {
    return args.id === undefined && typeof args.titleId === "string" && args.titleId.trim().length > 0
        && args.titleId.length <= 2048
}

function history(command, args) {
    if (typeof ProfileHistory === "undefined" || !ProfileHistory)
        return failure("UNAVAILABLE", "History is unavailable.")
    const revision = ProfileHistory.revision
    const rows = ProfileHistory.records()
    function id(row) { return Qt.md5(JSON.stringify(["history", row.kind, row.id])) }
    function project(row) {
        return {id: id(row), kind: row.kind, title: safeTitle(row.displayTitle || row.title),
                source: safeTitle(row.source), latestKnownAt: row.latestKnownAt || null,
                displayKey: row.displayId ? Qt.md5(JSON.stringify([row.kind, row.displayId])) : null,
                progressId: Qt.md5(JSON.stringify([row.kind, row.id])), firstActivityAt: row.firstActivityAt,
                lastActivityAt: row.lastActivityAt, completedAt: row.completedAt || null}
    }
    if (command === "personal.history-entry" || command === "personal.remove-history-entry") {
        if (command === "personal.history-entry" && args.titleId !== undefined) {
            if (!selector(args) || typeof args.kind !== "string" || !args.kind) return invalid("Supply kind and titleId only.")
            const found = rows.filter(item => item.kind === args.kind && item.id === args.titleId)
            return found.length === 1 ? {item: project(found[0]), revision: revision} : absent()
        }
        if (!validId(args.id)) return invalid("Use a history ID.")
        const row = rows.find(item => id(item) === args.id)
        if (command === "personal.remove-history-entry")
            return removeEntry(args, revision, row, item => ProfileHistory.remove(item.kind, item.id), ProfileHistory)
        return row ? {item: project(row), revision: revision} : absent()
    }
    if (args.kind !== undefined && (typeof args.kind !== "string" || !args.kind))
        return invalid("Specify a record kind.")
    return page(args.kind ? rows.filter(row => row.kind === args.kind) : rows, args, revision, project)
}

function libraryView(win, args, revision) {
    const theatre = args.world === "theatre"
    const medium = theatre ? "Theatre" : "Tankoban"
    if (!theatre && args.world !== "tankoban") return invalid("Choose Theatre or Tankoban for a Library view.")
    const sorts = theatre ? ["lastWatched", "added", "az", "year"] : ["lastRead", "added", "az"]
    const sort = args.sort === "title" ? "az" : args.sort === "newest" ? "added" : args.sort
    if ((sort !== undefined && !sorts.includes(sort))
            || (args.type !== undefined && (!theatre || !["", "series", "movie"].includes(args.type)))
            || (args.filter !== undefined && (theatre || !["", "inProgress", "downloaded"].includes(args.filter))))
        return invalid("Use the active Library's supported sort and filters.")
    if (args.offset !== undefined || args.limit !== undefined) return invalid("The view returns controls and count only.")
    if (args.revision !== undefined && args.revision !== revision) return conflict()
    if (!LanistaAccount.libraryView(win, medium, args.world).open)
        return failure("WRONG_STATE", "Open this Library first with account.open-library.")
    const page = LanistaAccount.worldLoader(medium).item.libraryControls
    if (!page) return failure("UNAVAILABLE", "The Library controls are not ready.")
    if (args.query !== undefined) page.setLibraryQuery(args.query)
    if (sort !== undefined) page.sortMode = sort
    if (args.type !== undefined) page.typeFilter = args.type
    if (args.filter !== undefined) page.filter = args.filter
    return {query: page.query, sort: page.sortMode, type: theatre ? page.typeFilter : null,
            filter: theatre ? null : page.filter, total: page.visibleRows.length, revision: revision}
}

function library(win, command, args) {
    const world = args.world
    if (!["theatre", "tankoban", "vinyl", "biblio"].includes(world))
        return invalid("Choose theatre, tankoban, vinyl or biblio.")
    if (args.view !== undefined && typeof args.view !== "boolean") return invalid("view must be boolean.")
    if (command === "personal.remove-library-entry" && !["theatre", "tankoban"].includes(world))
        return invalid("Choose theatre or tankoban.")
    const vinyl = world === "vinyl"
    const music = vinyl && win.vinylWorld && win.vinylWorld.personalLibrary
    if (vinyl && (!music || !win.vinylProfileActive || !music.session || !music.session.profileActive))
        return failure("UNAVAILABLE", "Open Vinyl and wait for the active profile.")
    if (!vinyl && (typeof Collection === "undefined" || !Collection || !Collection.healthy))
        return failure("UNAVAILABLE", "Library is unavailable.")
    const revision = vinyl ? music.collectionRevision : Collection.revision
    if (args.view) return libraryView(win, args, revision)
    if (args.filter !== undefined) return invalid("Use view:true for the displayed filter.")
    let rows = []
    if (vinyl) {
        const saved = music.homeCollections
        for (const kind of ["albums", "artists", "songs", "playlists"]) {
            for (const item of saved[kind]) {
                if (!item.id) continue
                rows.push({id: kind + ":" + item.id, type: kind.slice(0, -1),
                           title: item.title || item.name || item.artist, addedAt: item.addedAt || 0})
            }
        }
    } else rows = Collection.items(world)
    function id(row) { return libraryId(world, row) }
    function year(row) { const p = row.payload || {}; return Number(p.libYear || p.year || row.year) || 0 }
    function project(row) {
        const item = {id: id(row), title: safeTitle(row.title), type: safeTitle(row.type),
                      year: year(row), addedAt: row.addedAt}
        if (world === "theatre") item.progressId = Qt.md5(JSON.stringify(["video", row.id]))
        return item
    }
    if (command === "personal.library-entry" || command === "personal.remove-library-entry") {
        const direct = args.titleId !== undefined
        if (direct ? !selector(args) : !validId(args.id)) return invalid("Use one Library ID or titleId.")
        const matches = rows.filter(item => direct ? item.id === args.titleId : id(item) === args.id)
        if (matches.length > 1) return failure("AMBIGUOUS_TARGET", "More than one saved title matches.")
        const row = matches[0]
        if (command === "personal.remove-library-entry")
            return removeEntry(args, revision, row, item => Collection.remove(world, item.id), Collection)
        return {revision: revision, saved: !!row, item: row ? project(row) : null}
    }
    const query = (args.query || "").trim().toLowerCase()
    if (args.type !== undefined && typeof args.type !== "string") return invalid("Specify a type.")
    if (args.sort !== undefined && !["newest", "oldest", "title", "year", "lastWatched", "lastRead"].includes(args.sort))
        return invalid("Unknown sort.")
    const filtered = rows.filter(row => (!args.type || (world === "theatre" && args.type === "movie"
        ? row.type !== "series" : row.type === args.type)) && (!query || String(row.title || "").toLowerCase().includes(query)))
    if (vinyl) filtered.sort((a, b) => b.addedAt - a.addedAt)
    if (args.sort === "oldest") filtered.reverse()
    if (args.sort === "title") filtered.sort((a, b) => String(a.title || "").localeCompare(String(b.title || "")))
    if (args.sort === "year") filtered.sort((a, b) => year(b) - year(a))
    if (args.sort === "lastRead" || args.sort === "lastWatched") {
        const video = args.sort === "lastWatched"
        if (world !== (video ? "theatre" : "tankoban")) return invalid("Choose the appropriate world for this sort.")
        const latest = new Map()
        for (const rec of Progress.recent("", 0, true)) {
            if (video ? rec.kind !== "video" : !["manga", "comic"].includes(rec.kind)) continue
            const key = video ? Progress.videoRootId(rec.id) : rec.id
            if (!latest.has(key)) latest.set(key, rec.updatedAt)
        }
        const stamp = row => latest.get(row.id) || row.addedAt || 0
        filtered.sort((a, b) => stamp(b) - stamp(a))
    }
    return page(filtered, args, revision, project)
}

function describe(row) {
    return {id: row.id, name: row.name, description: row.description, count: row.count,
            keptGift: row.keptGift, createdAt: row.createdAt, updatedAt: row.updatedAt,
            presentation: row.presentation && row.presentation.preset ? {preset: row.presentation.preset,
                dedication: row.presentation.dedication, signature: row.presentation.signature,
                hasCover: !!row.presentation.cover_data} : null}
}

function member(row) {
    return {id: memberId(row.key), title: safeTitle(row.title), kind: row.kind, world: row.world, note: row.note || ""}
}

function edit(row, args) {
    const keys = row.members.map(item => item.key)
    const byId = Object.create(null)
    for (const key of keys) byId[memberId(key)] = key
    const removed = args.remove === undefined ? [] : args.remove
    if (!Array.isArray(removed) || removed.some((id, i) => removed.indexOf(id) !== i) || removed.some(id => !validId(id) || byId[id] === undefined))
        return invalid("Remove only distinct current members.")
    for (const id of removed) delete byId[id]
    const order = args.order === undefined ? Object.keys(byId) : args.order
    if (!Array.isArray(order) || order.length !== Object.keys(byId).length || order.some((id, i) => order.indexOf(id) !== i)
            || order.some(id => !validId(id) || byId[id] === undefined))
        return invalid("The order must contain every retained member exactly once.")
    const notes = args.notes === undefined ? {} : args.notes
    if (!notes || typeof notes !== "object" || Array.isArray(notes)
            || Object.keys(notes).some(id => !validId(id) || byId[id] === undefined || typeof notes[id] !== "string" || notes[id].length > 500))
        return invalid("Notes require retained member IDs and text up to 500 characters.")
    const updated = Object.create(null)
    for (const id of order) {
        const key = byId[id]
        const previous = Object.prototype.hasOwnProperty.call(row.notes, key) ? row.notes[key] : ""
        const note = notes[id] === undefined ? previous : notes[id]
        if (note) updated[key] = note
    }
    const draft = NamedCollections.beginEdit(row.id)
    if (!draft.token) return failure("WRONG_STATE", "This collection cannot be edited.")
    const saved = NamedCollections.saveEdit(draft.token, args.name === undefined ? row.name : args.name,
        args.description === undefined ? row.description : args.description, order.map(id => byId[id]), updated)
    if (!saved) NamedCollections.cancelEdit(draft.token)
    return saved ? committed(row.id) : failure("SAVE_FAILED", "Collection edit rejected. Refresh before retrying.")
}

function committed(id) {
    if (!id) return failure("SAVE_FAILED", "The collection could not be saved. Check the name and refresh.")
    return {collection: describe(NamedCollections.collection(id)), revision: NamedCollections.revision}
}

function findMember(id) {
    if (!validId(id)) return invalid("Use an existing member ID.")
    for (const row of NamedCollections.collections()) {
        const found = row.members.find(item => memberId(item.key) === id)
        if (found) return found
    }
    if (typeof Collection !== "undefined" && Collection && Collection.healthy) {
        for (const world of ["theatre", "tankoban"]) {
            const rows = Collection.items(world).filter(row => libraryId(world, row) === id)
            if (rows.length > 1) return failure("AMBIGUOUS_TARGET", "Duplicate Library ID.")
            if (rows.length) return savedReference(world, rows[0])
                || failure("UNAVAILABLE", "No exact collection identity for this Library entry.")
        }
    }
    return absent()
}

function run(win, command, args) {
    if (args.query !== undefined && (typeof args.query !== "string" || args.query.length > 160))
        return invalid("Use a query of up to 160 characters.")
    if (command === "personal.history" || command.endsWith("history-entry")) return history(command, args)
    if (command === "personal.library" || command.endsWith("library-entry")) return library(win, command, args)
    if (typeof NamedCollections === "undefined" || !NamedCollections)
        return failure("UNAVAILABLE", "Collections are unavailable.")
    const store = NamedCollections
    const revision = store.revision
    if (!store.healthy && command !== "personal.reload-collections")
        return failure("UNAVAILABLE", "Collections need to be reloaded.")
    if (command === "personal.collections") {
        const query = (args.query || "").trim().toLowerCase()
        const rows = store.collections().filter(row => row.name.toLowerCase().includes(query))
        return page(rows, args, revision, describe)
    }
    if (command === "personal.memberships") {
        const item = findMember(args.memberId)
        if (item.error) return item
        return page(store.memberships(item.key), args, revision, id => describe(store.collection(id)))
    }
    if (command === "personal.collection") {
        if (typeof args.id !== "string" || !args.id) return invalid("Use a collection ID.")
        const row = store.collection(args.id)
        if (!row.id) return absent()
        if (args.kind !== undefined && (typeof args.kind !== "string" || !args.kind)) return invalid("Specify a kind.")
        const rows = store.items(row.id)
        const groups = ["film", "series", "manga", "comic", "book", "album", "song", "artist"]
        const group = kind => kind === "movie" ? "film" : groups.includes(kind) ? kind : "other"
        const result = page(args.kind ? rows.filter(item => item.kind === args.kind || group(item.kind) === args.kind)
                                      : rows, args, revision, member)
        if (!result.error) result.collection = describe(row)
        return result
    }
    if (!store.healthy && args.revision === undefined) args.revision = revision
    if (!Number.isSafeInteger(args.revision)) return invalid("Supply the current collections revision.")
    if (args.revision !== revision) return conflict()
    if (collectionsPanel.pendingChanges || win.shellEscapeState().collectionsModalOpen)
        return failure("BUSY", "Finish the open collection edit first.")
    if (command === "personal.reload-collections") {
        if (!store.reload()) return failure("LOAD_FAILED", "The collection store could not be reloaded.")
        return {revision: store.revision, collectionCount: store.collections().length}
    }
    if (args.name !== undefined && (typeof args.name !== "string" || !args.name.trim() || args.name.trim().length > 100))
        return invalid("Use a collection name of 1 to 100 characters.")
    if (args.description !== undefined && (typeof args.description !== "string" || args.description.length > 300))
        return invalid("Use a description of up to 300 characters.")
    if (command === "personal.create-collection") {
        if (!args.name) return invalid("Supply a name.")
        const initial = args.memberId === undefined ? {} : findMember(args.memberId)
        if (initial.error) return initial
        return committed(store.createCollection(args.name, initial, args.description || ""))
    }
    if (command === "personal.set-memberships") {
        if (args.confirm !== true || !Array.isArray(args.collectionIds)
                || args.collectionIds.some(id => typeof id !== "string" || !id)
                || args.collectionIds.some((id, i) => args.collectionIds.indexOf(id) !== i))
            return invalid("Confirm replacement and supply distinct collection IDs.")
        const item = findMember(args.memberId)
        if (item.error) return item
        const saved = store.saveMemberships(item, args.collectionIds, "")
        if (!saved.ok) return failure("SAVE_FAILED", "The selected memberships could not be saved.")
        return {revision: store.revision, collectionIds: store.memberships(item.key)}
    }
    if (typeof args.id !== "string" || !args.id) return invalid("Use a collection ID.")
    const row = store.collection(args.id)
    if (!row.id) return absent()
    if (command === "personal.edit-collection") return edit(row, args)
    if (command !== "personal.delete-collection") return failure("UNKNOWN_COMMAND", "Unknown personal command.")
    if (args.confirm !== true) return invalid("Confirm collection deletion explicitly.")
    if (!store.deleteCollection(row.id)) return failure("SAVE_FAILED", "The collection could not be deleted.")
    return {deletedId: row.id, revision: store.revision}
}
