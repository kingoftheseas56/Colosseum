// What the dock says about one open session: its name, cover, place and world.
.pragma library

// store: { get(kind, id), recent(kind) }, the Progress store or a stand-in.
function describe(record, store) {
    const rec = record || {}
    const target = rec.target || {}
    const book = target.book || {}
    const kind = String(rec.contentKind || "")
    const saved = progressFor(rec, target, kind, store) || {}
    const info = {
        // Biblio session titles carry their mode ("Read Along · Dune"); the badge says that here.
        name: String((rec.appType === "biblio" && book.title) || target.title || rec.title || ""),
        cover: String(book.cover || book.art || target.art || saved.cover || target.backdrop || ""),
        place: String(saved.sub || ""),
        progress: Math.max(0, Math.min(1, Number(saved.progress) || 0)),
        world: kind === "browser" ? "feria" : String(rec.appType || ""),
        mode: kind === "audiobook" || kind === "readAlong" ? kind : "",
        cinematic: kind === "comic" && target.cinematic === true,
        icon: String(rec.groupIcon || "")
    }
    if (info.mode) {
        info.cover = String(book.cover || book.coverUrl || book.art || saved.cover || "")
        info.place = info.progress > 0 ? Math.round(info.progress * 100) + "%" : ""
    }
    return info
}

function progressFor(rec, target, kind, store) {
    if (!store) return null
    if (kind === "movie") return store.get("video", String(target.subId || target.id || ""))
    if (kind === "comic") {
        // Cinematic Reading keeps its own place in the book.
        const id = (target.cinematic === true ? "cinematic:" : "") + String(target.seriesId || target.id || "")
        for (const each of ["manga", "comic"]) {
            const found = store.get(each, id)
            if (found && found.id) return found
        }
        return null
    }
    if (kind === "audiobook") return store.get("audiobook", String(target.recordingKey || ""))
    if (kind === "book" || kind === "readAlong")
        return Array.prototype.slice.call(store.recent("book") || [])
            .find(entry => entry.resume && entry.resume.path === target.path) || null
    return null
}

// Widths for the titles, shrunk like browser tabs: long names give way first, short ones keep theirs.
function fitWidths(natural, budget, floor) {
    let total = natural.reduce((sum, width) => sum + width, 0)
    if (total <= budget) return natural.slice()
    const order = natural.slice().sort((a, b) => a - b)
    let left = budget, cap = floor
    for (let i = 0; i < order.length; i++) {
        cap = left / (order.length - i)
        if (order[i] > cap) break
        left -= order[i]
    }
    return natural.map(width => Math.max(floor, Math.floor(Math.min(width, cap))))
}
