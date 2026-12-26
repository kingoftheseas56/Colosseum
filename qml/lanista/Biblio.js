function commands() {
    return [
        { name: "biblio.catalogue", description: "Read a page of the built-in ebook catalogue.",
          arguments: { catalogue: "optional string: popular, top-rated, new-releases, trending, most-read or classics",
                       offset: "optional integer, 0 to 10000", limit: "optional integer, 1 to 50" },
          returns: "Catalogue revision, freshness, books and next offset." },
        { name: "biblio.library", description: "Read saved ebooks from this profile.",
          arguments: { offset: "optional integer, 0 to 10000", limit: "optional integer, 1 to 50" },
          returns: "Library entry IDs, exact book IDs when known, titles, authors and next offset." },
        { name: "biblio.open_detail", description: "Open the detail page for an exact catalogue or Library entry.",
          arguments: { source: "required string: catalogue or library", id: "required string: exact returned entry ID",
                       catalogue: "optional string: catalogue key used for listing", offset: "optional integer: page offset used for listing" },
          returns: "Accepted request and book ID." },
        { name: "biblio.copies", description: "List the active book detail's local copies by exact edition ID.",
          arguments: { bookId: "required string: book ID from open_detail",
                       offset: "optional integer, 0 to 10000", limit: "optional integer, 1 to 50" },
          returns: "Copy IDs, source, format, availability and next offset." },
        { name: "biblio.open_copy", description: "Open an exact local ebook copy and resume its saved position.",
          arguments: { source: "required string: vault, books or torrent", id: "required string: exact local copy ID",
                       bookId: "required detail book ID, optional for an independently indexed Vault ebook" },
          returns: "Accepted request and ebook session ID. Poll reader_state for the first position." },
        { name: "biblio.reader_state", description: "Read the foreground ebook session, live reading position and contents.",
          arguments: { offset: "optional integer: contents offset, 0 to 10000", limit: "optional integer: contents limit, 1 to 50" },
          returns: "Reader status, session ID, book identity, position, contents labels and next offset." },
        { name: "biblio.navigate", description: "Turn a page or jump within the active ebook.",
          arguments: { sessionId: "required string: active ebook session ID",
                       action: "required string: next, previous, chapter or fraction",
                       chapter: "integer chapter index from reader_state, required for chapter",
                       fraction: "number, 0 to 1, required for fraction" },
          returns: "Accepted navigation request and session ID. Confirm position through reader_state." },
        { name: "biblio.close_reader", description: "Close the exact foreground ebook session and flush pending progress.",
          arguments: { sessionId: "required string: active ebook session ID" },
          returns: "Accepted close request and session ID." }
    ]
}

function run(win, command, args) {
    args = args || {}
    switch (command) {
    case "biblio.catalogue": return listCatalogue(args)
    case "biblio.library": return listLibrary(args)
    case "biblio.open_detail": return openDetail(win, args)
    case "biblio.copies": return listCopies(win, args)
    case "biblio.open_copy": return openCopy(win, args)
    case "biblio.reader_state": return readerState(win, args)
    case "biblio.navigate": return navigate(win, args)
    case "biblio.close_reader": return closeReader(win, args)
    default: return fail("UNKNOWN_COMMAND", "Unknown Biblio command.")
    }
}

function fail(code, message) {
    return { error: code, message: message }
}

function pageRange(args) {
    const offset = args.offset === undefined ? 0 : args.offset
    const limit = args.limit === undefined ? 24 : args.limit
    return Number.isInteger(offset) && offset >= 0 && offset <= 10000
        && Number.isInteger(limit) && limit >= 1 && limit <= 50 ? { offset, limit } : null
}

function pageEnd(length, range) {
    const end = range.offset + range.limit
    return end < length && end <= 10000 ? end : null
}

function isId(value) {
    // Library uses normalized title|author keys. File paths and raw URLs are never IDs here.
    return typeof value === "string" && value.length <= 500 && value.trim().length > 0
        && !/[\u0000-\u001f\u007f/\\?#]/.test(value)
}

function label(value) {
    return String(value || "").slice(0, 250)
}

function readCatalogue(args, range) {
    if (typeof BiblioCatalog === "undefined" || !BiblioCatalog)
        return fail("UNAVAILABLE", "The Biblio catalogue is unavailable.")
    const key = args.catalogue === undefined ? "popular" : args.catalogue
    if (!["popular", "top-rated", "new-releases", "trending", "most-read", "classics"].includes(key))
        return fail("INVALID_ARGUMENT", "Choose a built-in Biblio catalogue.")
    const page = BiblioCatalog.discoverPage(key, "", "", !!contentPreferences.showExplicit,
                                           range.offset, range.limit)
    return { key, page }
}

function listCatalogue(args) {
    const range = pageRange(args)
    if (!range) return fail("INVALID_ARGUMENT", "Invalid catalogue page bounds.")
    const result = readCatalogue(args, range)
    if (result.error) return result
    const page = result.page
    const books = Array.from(page.items || []).filter(row => isId(row.canonicalId)).map(row => ({
        id: row.canonicalId, title: label(row.title), author: label(row.author)
    }))
    return { catalogue: result.key, revision: BiblioCatalog.revision, ready: !!BiblioCatalog.ready,
             refreshing: !!BiblioCatalog.refreshing, offline: !!BiblioCatalog.offline,
             stale: !!BiblioCatalog.stale, freshness: String(page.freshness || ""),
             books, nextOffset: page.exhausted || page.nextOffset > 10000 ? null : page.nextOffset }
}

function savedBooks() {
    if (typeof Collection === "undefined" || !Collection)
        return null
    return Array.from(Collection.items("biblio") || [])
        .filter(entry => isId(entry.id) && !(entry.payload && entry.payload.kind === "audiobook"))
}

function libraryBook(entry) {
    return BiblioApi.bookForRoute(entry.payload && entry.payload.book, entry)
}

function listLibrary(args) {
    const range = pageRange(args)
    if (!range) return fail("INVALID_ARGUMENT", "Invalid Library page bounds.")
    const entries = savedBooks()
    if (!entries) return fail("UNAVAILABLE", "This profile's Library is unavailable.")
    const books = entries.slice(range.offset, range.offset + range.limit).map(entry => {
        const book = libraryBook(entry)
        return { id: entry.id, bookId: isId(book.id) ? book.id : null,
                 title: label(book.title), author: label(book.author) }
    })
    return { books, nextOffset: pageEnd(entries.length, range) }
}

function openDetail(win, args) {
    if (!isId(args.id)) return fail("INVALID_ARGUMENT", "An exact ebook entry ID is required.")
    if (win.bookReaderLayerRef.active)
        return fail("WRONG_TARGET", "Close the foreground ebook reader before opening a detail page.")
    let book
    if (args.source === "library") {
        const entries = savedBooks()
        if (!entries) return fail("UNAVAILABLE", "This profile's Library is unavailable.")
        const entry = entries.find(row => row.id === args.id)
        const candidate = entry ? libraryBook(entry) : null
        if (candidate && isId(candidate.id)) book = candidate
    } else if (args.source === "catalogue") {
        const range = pageRange({ offset: args.offset, limit: 50 })
        if (!range) return fail("INVALID_ARGUMENT", "Invalid catalogue offset.")
        const result = readCatalogue(args, range)
        if (result.error) return result
        const row = Array.from(result.page.items || []).find(item => item.canonicalId === args.id)
        if (row) book = BiblioApi.bookForRoute(row)
    } else {
        return fail("INVALID_ARGUMENT", "Choose catalogue or library as the ebook entry source.")
    }
    if (!book) return fail("NOT_FOUND", "The exact ebook entry is unavailable in that source.")
    win.openBook(book)
    return { accepted: true, bookId: book.id }
}

function bookDetail(win, bookId) {
    if (!isId(bookId)) return fail("INVALID_ARGUMENT", "The active detail book ID is required.")
    const layer = win.bookLayerRef
    if (!layer.active || BiblioApi.bookIdentity(layer.book) !== bookId)
        return fail("WRONG_TARGET", "The requested book detail is not active.")
    if (layer.status !== Loader.Ready || !layer.item)
        return fail("UNAVAILABLE", "The book detail is not ready.")
    return { detail: layer.item }
}

function listCopies(win, args) {
    const range = pageRange(args)
    if (!range) return fail("INVALID_ARGUMENT", "Invalid copy page bounds.")
    const target = bookDetail(win, args.bookId)
    if (target.error) return target
    const copies = Array.from(target.detail.currentVaultCopies()).map(copy => ({
        id: copy.id, source: "vault", path: copy.path, available: !!copy.available
    })).concat(Array.from(target.detail.localReadCopies || []).map(copy => ({
        id: copy.id, source: copy.transport, path: copy.path, available: true
    }))).filter(copy => isId(copy.id))
    const items = copies.slice(range.offset, range.offset + range.limit).map(copy => {
        const format = /\.([a-z0-9]{1,8})(?:[?#][^\\/]*)?$/i.exec(String(copy.path || ""))
        return { id: copy.id, source: copy.source, available: copy.available,
                 format: format ? format[1].toLowerCase() : "" }
    })
    return { bookId: args.bookId, copies: items, nextOffset: pageEnd(copies.length, range) }
}

function openCopy(win, args) {
    if (!isId(args.id) || !["vault", "books", "torrent"].includes(args.source))
        return fail("INVALID_ARGUMENT", "An exact copy ID and supported source are required.")
    let path
    if (args.source === "vault" && args.bookId === undefined) {
        if (typeof VaultLibrary === "undefined" || !VaultLibrary)
            return fail("UNAVAILABLE", "Vault is unavailable.")
        const copy = Array.from(VaultLibrary.ebookCopies("", args.id))
            .find(row => row.id === args.id && row.available && row.path)
        if (!copy) return fail("NOT_FOUND", "The exact Vault ebook copy is unavailable.")
        path = copy.path
        win.openBookSession(path, { id: copy.id })
    } else {
        const target = bookDetail(win, args.bookId)
        if (target.error) return target
        const detail = target.detail
        if (args.source === "vault") {
            const copy = Array.from(detail.currentVaultCopies())
                .find(row => row.id === args.id && row.available && row.path)
            if (!copy) return fail("NOT_FOUND", "The exact Vault ebook copy is unavailable for this book.")
            path = copy.path
            detail.readVaultCopy(copy)
        } else {
            // Rebuild the edition membership before opening. The card may still show a copy that left the index.
            detail.refreshLocal()
            const copy = Array.from(detail.localReadCopies || [])
                .find(row => row.id === args.id && row.transport === args.source && row.path)
            if (!copy) return fail("NOT_FOUND", "The exact downloaded copy is unavailable for this book.")
            path = copy.path
            detail.openDownloadedCopy(copy)
        }
    }
    const session = activeEbook(win)
    if (!session || session.path !== win.resolvedDownloadPath(path))
        return fail("UNAVAILABLE", "The requested ebook session did not activate.")
    return { accepted: true, sessionId: session.id }
}

function activeEbook(win) {
    const id = String(Sessions.activeId || "")
    const layer = win.bookReaderLayerRef
    if (!id || !layer.active || Sessions.get(id).contentKind !== "book") return null
    return { id, path: layer.bookPath, failed: layer.status === Loader.Error,
             reader: layer.status === Loader.Ready ? layer.item : null }
}

// Reader 4 reads; Read Along keeps its own page. Both answer the same questions here.
function hasPlace(reader) {
    return reader.bookReady && (reader.lanistaNative ? reader.lanistaNative.indexed : reader.currentTocIndex >= 0)
}
function contentsOf(reader) {
    const native = reader.lanistaNative
    return native ? Array.from(native.engine.toc).map((row, index) => Object.assign({ index: index }, row))
                  : Array.from(reader.bookToc || [])
}

function readerState(win, args) {
    const range = pageRange(args)
    if (!range) return fail("INVALID_ARGUMENT", "Invalid contents page bounds.")
    const session = activeEbook(win)
    if (!session) return { status: "inactive" }
    const reader = session.reader
    if (reader && reader.personalStateSealed) return { status: "inactive" }
    if (session.failed || (reader && reader.openErrorShown))
        return { status: "failed", sessionId: session.id }
    if (!reader || !hasPlace(reader))
        return { status: "opening", sessionId: session.id }

    const toc = contentsOf(reader), native = reader.lanistaNative
    return { status: "ready", sessionId: session.id, bookId: reader.bookId,
             title: label(reader.bookTitle), author: label(reader.bookAuthor),
             position: { fraction: reader.lastFraction, percent: reader.percent,
                         chapterIndex: native ? toc.reduce((at, row, i) => row.chapter >= 0 && row.chapter <= native.chapterIndex ? i : at, -1)
                                              : reader.currentTocIndex,
                         chapterTitle: label(reader.chapterLabel),
                         pageInChapter: reader.pageInChapter, pagesInChapter: reader.pagesInChapter },
             contents: toc.slice(range.offset, range.offset + range.limit).map(row => ({
                 index: row.index, title: label(row.label)
             })),
             nextOffset: pageEnd(toc.length, range) }
}

function readerTarget(win, sessionId) {
    if (!isId(sessionId)) return fail("INVALID_ARGUMENT", "An ebook session ID is required.")
    const session = activeEbook(win)
    if (!session || session.id !== sessionId)
        return fail("WRONG_TARGET", "The requested ebook session is not in the foreground.")
    if (session.reader && session.reader.personalStateSealed)
        return fail("UNAVAILABLE", "The requested ebook reader is unavailable.")
    return session
}

function navigate(win, args) {
    const session = readerTarget(win, args.sessionId)
    if (session.error) return session
    const reader = session.reader
    const player = reader ? reader.lanistaReadAlong : null
    const native = reader ? reader.lanistaNative : null
    if (!reader || !hasPlace(reader) || (!native && !player))
        return fail("UNAVAILABLE", "The reader has not reported its first position.")
    switch (args.action) {
    case "next":
        if (native) native.step(1)
        else player.step(1)
        break
    case "previous":
        if (native) native.step(-1)
        else player.step(-1)
        break
    case "chapter": {
        if (!Number.isInteger(args.chapter) || args.chapter < 0)
            return fail("INVALID_ARGUMENT", "A contents chapter index is required.")
        const row = contentsOf(reader).find(entry => entry.index === args.chapter)
        const href = String(row && row.href || "")
        if (!href || /^[a-z][a-z0-9+.-]*:|^[\\/]/i.test(href))
            return fail("NOT_FOUND", "The ebook has no navigable internal target at that chapter index.")
        if (native) native.jumpTo(row, false)
        else reader.navigateReadAlong(href)
        break
    }
    case "fraction":
        if (!Number.isFinite(args.fraction) || args.fraction < 0 || args.fraction > 1)
            return fail("INVALID_ARGUMENT", "A reading fraction from 0 to 1 is required.")
        if (native) native.jumpTo(native.engine.destination(args.fraction), false)
        else reader.navigateReadAlong(args.fraction)
        break
    default:
        return fail("INVALID_ARGUMENT", "Choose next, previous, chapter or fraction.")
    }
    return { accepted: true, sessionId: session.id }
}

function closeReader(win, args) {
    const session = readerTarget(win, args.sessionId)
    if (session.error) return session
    if (session.reader) session.reader.goBack()
    else win.closeBookReaderSession()
    return { accepted: true, sessionId: session.id }
}
