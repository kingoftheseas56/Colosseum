// Derived views only. Preserve original owner IDs for playback and deletion.
.import "BiblioApi.js" as Biblio
.import "ContinueVideoPresentation.js" as Video

function artwork(row) {
    return row.cover || row.art || row.coverUrl || row.poster || row.thumbnail || ""
}
function titleKey(row) {
    const id = String(row.id || "")
    if (row.world === "audio")
        return row.workId ? "book:audioWork:" + row.workId : "book:recording:" + (row.recordingKey || id)
    if (row.world === "biblio") {
        const edition = String(row.editionId || id).toLowerCase()
        const transport = row.editionTransport || row.transport ||
            (/^[a-f0-9]{40}$/.test(edition) ? "torrent" : /^[a-f0-9]{32}$/.test(edition) ? "books" : "")
        return transport && edition ? "book:edition:" + transport + ":" + edition : "biblio:" + id
    }
    if (row.world === "vinyl") return "vinyl:" + (row.albumId || row.albumEditionId || row.music?.album?.id || id)
    if (row.world === "theatre" && (row.kind === "episode" || row.itemKind === "episode")) {
        const base = id.replace(/:\d+:\d+$/, "")
        if (base !== id) return "show:" + base
    }
    if (row.world === "tankoban" && row.itemKind === "volume") {
        const match = /^tankoban:([^:]+):volume:/.exec(id)
        if (match) {
            try { return "manga:" + decodeURIComponent(match[1]) } catch (_) {}
        }
    }
    if (row.world === "tankoban" && row.seriesId)
        return (row.kind === "comic" ? "comic:" : "manga:") + row.seriesId
    return row.world + ":" + (row.groupKey || id)
}

function vinylRow(row) {
    const album = row.music?.album
    return Object.assign({},row,{world:"vinyl", albumTitle:row.albumTitle || album?.title || "",
        trackIndex:row.trackIndex ?? row.music?.trackIndex, itemKind:row.kind === "music" ? "track" : "album"})
}
function vinylStatus(rows) {
    const failed = rows.filter(r=>r.state === "failed").length
    const queued = rows.filter(r=>r.state === "queued").length
    return [summary(rows), failed ? failed + " failed" : "", queued ? queued + " queued" : ""].filter(Boolean).join(" · ")
}
function count(n, unit) { return n + " " + unit + (n === 1 ? "" : "s") }
function summary(rows) {
    const counts = new Map()
    for (const r of rows) {
        const unit = r.recordingKey ? "audiobook" : r.itemKind || r.kind
        counts.set(unit, (counts.get(unit) || 0) + 1)
    }
    if (counts.has("episode")) {
        const seasons = new Set(rows.map(r => r.season))
        return (seasons.size > 1 ? count(seasons.size, "season") + " · " : "") + count(counts.get("episode"), "episode")
    }
    if (rows[0].world === "vinyl") {
        const albums = rows.filter(r=>r.kind !== "music")
        const songs = rows.length - albums.length
        if (!albums.length) return count(songs, "track")
        if (albums.length === 1 && !songs && albums[0].trackCount) return count(albums[0].trackCount,"track")
        return count(albums.length,"album") + (songs ? " · " + count(songs,"track") : "")
    }
    if (counts.has("film")) return "Film"
    return ["volume", "chapter", "issue", "edition", "audiobook"].filter(k => counts.has(k))
            .map(k => count(counts.get(k), k)).join(" · ")
}

function compare(a,b) {
    if (a.world === "vinyl" && b.world === "vinyl")
        return (a.trackIndex ?? -1) - (b.trackIndex ?? -1) || String(a.title).localeCompare(String(b.title))
    return (a.season || 0) - (b.season || 0) || (a.episode || 0) - (b.episode || 0)
        || Number(a.volumeNumber || a.number || 0) - Number(b.volumeNumber || b.number || 0)
        || String(a.label || a.title || "").localeCompare(String(b.label || b.title || ""))
}

// A confirmed ebook/audio pair may live under the recording work key.
// Keep transfer controls with the original owner even when artwork is shared.
function savedGroup(library, group) {
    if (!group) return null
    const direct = library.find(g => g.key === group.key)
    if (direct || group.world !== "biblio" || !group.key.startsWith("book:edition:")) return direct
    return library.find(g => g.world === "biblio" && g.rows.some(r =>
        r.itemKind === "edition" && titleKey(r) === group.key))
}

function inventory(owner, reader, progress, catalog) {
    const groups = new Map(), books = []
    function add(key, item, shelf) {
        if (!item.id || item.missing || item.availability === "offline" || item.availability === "partial" || item.vaultFileId || item.bundle) return
        if (!groups.has(key)) groups.set(key, {key:key, rows:[], added:0, cover:"", world:item.world})
        const g = groups.get(key)
        if (g.rows.some(r => r.id === item.id && r.world === item.world)) return
        g.rows.push(item)
        g.added = Math.max(g.added, Number(item.addedAt || 0))
        // Biblio shelves can contain unrelated books by one author.
        const image = artwork(item) || (item.world !== "biblio" && shelf && shelf.art) || ""
        if (!g.cover || (g.cover === g.localArt && image && image !== item.localArt))
            g.cover = image || item.localArt || ""
        g.localArt = g.localArt || item.localArt || ""
        g.title = item.albumTitle || g.title || (item.world === "biblio" ? item.title : item.seriesTitle) || item.title || (shelf && shelf.title) || "Download"
    }
    for (const world of ["theatre","tankoban","biblio"]) {
        for (const shelf of (owner.downloadsApi ? owner.laneSeries[world] || [] : [])) {
            for (const raw of owner.downloadsApi.items(world, shelf.key) || []) {
                const r = Object.assign({world:world}, raw)
                if (world === "biblio") books.push(r)
                else add(titleKey(r),r,shelf)
            }
        }
    }
    // Without a confirmed link, keep ebooks separate from recordings.
    const works = typeof Biblio.confirmedWorks === "function"
        ? Biblio.confirmedWorks(books,owner.abDone,reader,progress)
        : null
    if (!works) {
        for (const e of books) add(titleKey(e), Object.assign({},e,{itemKind:"edition"}))
        for (const a of owner.abDone) add(titleKey(Object.assign({},a,{world:"audio"})),
            Object.assign({},a,{world:"biblio",itemKind:"audiobook"}))
    }
    for (const work of works || []) {
        for (const e of work.editions) add("book:"+work.key, Object.assign({},e,{itemKind:"edition"}))
        for (const a of work.recordings) add("book:"+work.key, Object.assign({},a,{world:"biblio",itemKind:"audiobook"}))
    }
    for (const v of owner.vnDone) {
        const item = vinylRow(v)
        add(titleKey(item), item)
    }
    const list = Array.from(groups.values())
    for (const g of list) {
        g.rows.sort(compare)
        const r = g.rows[0]
        g.kind = g.world === "theatre" ? "video" : g.world === "biblio" ? "book"
            : g.world === "vinyl" ? "music" : r.kind
        g.id = r.seriesId || r.id
        g.type = r.itemKind === "episode" ? "series" : "movie"
        if (g.kind === "video") {
            g.id = r.id
            g.libraryId = r.libraryId || r.seriesId || (g.type === "series" ? g.key.slice(5) : r.id)
            const presentation = Video.forEntry(g,catalog)
            g.cover = g.cover || presentation.cover || ""
        }
        g.sub = summary(g.rows)
    }
    return list.sort((a,b) => b.added-a.added || a.key.localeCompare(b.key))
}

function transfers(owner) {
    const rows = owner.jobs.filter(r => r.state !== "done")
    for (const key of Object.keys(owner.abActive)) {
        const a = owner.abActive[key]
        rows.push(Object.assign({},a,{world:"audio", id:key, title:a.title || owner.abTitleOf(key),
                    canCancel:a.state !== "failed" && a.state !== "done",canDismiss:a.state === "failed"}))
    }
    for (const v of owner.vnActive) {
        if (v.state === "done") continue
        rows.push(Object.assign(vinylRow(v),{canCancel:v.canCancel !== false && v.state !== "failed" && v.state !== "done",canDismiss:v.state === "failed"}))
    }
    const map = new Map()
    const tickets = owner.downloadsApi?.transferQueue ? owner.downloadsApi.transferQueue() : []
    const order = new Map(tickets.map((r,i) => [r.key,i]))
    for (const r of rows) {
        const key = titleKey(r)
        if (!map.has(key)) map.set(key,{key:key,rows:[],title:r.albumTitle || r.seriesTitle || r.title || "Download",
            world:r.world,cover:"",position:2147483647,ordinal:map.size})
        const g = map.get(key)
        if (r.albumTitle) g.title = r.albumTitle
        g.cover = g.cover || artwork(r)
        g.localArt = g.localArt || r.localArt || ""
        g.rows.push(r)
        if (order.has(r.transferKey)) g.position = Math.min(g.position,order.get(r.transferKey))
    }
    for (const g of map.values()) {
        g.rows.sort(compare)
        g.queued = g.rows.every(r => r.state === "queued")
        const total = g.rows.reduce((n,r)=>n+Number(r.total||0),0)
        g.ratio = total && g.rows.every(r=>r.total>0)
            ? g.rows.reduce((a,r)=>a+fraction(r)*r.total,0)/total
            : g.rows.reduce((a,r) => a + fraction(r),0)/g.rows.length
        g.sub = g.world === "vinyl" && g.rows.some(r=>r.kind === "music") ? vinylStatus(g.rows)
            : g.rows.length > 1 ? summary(g.rows) || count(g.rows.length,"item") : status(g.rows[0],owner)
    }
    return Array.from(map.values()).sort((a,b) => Number(a.queued)-Number(b.queued) || a.position-b.position || a.ordinal-b.ordinal)
}
function fraction(r) {
    return Math.min(1,Math.max(0,Number(r.total > 0 ? (r.received||0)/r.total : r.ratio || r.pct || 0) || 0))
}
function status(r,owner) {
    if (r.state === "failed") return r.error || "Download failed"
    if (r.state === "paused") return "Paused"
    if (r.state === "queued") return "Queued"
    return [r.label || r.subtitle, r.detail || (r.total > 0 ? owner.fmtBytes(r.received) + " of " + owner.fmtBytes(r.total) : r.state),
        r.speed > 0 ? owner.fmtSpeed(r.speed) : "", r.etaSec > 0 ? owner.fmtEta(r.etaSec) : ""].filter(Boolean).join(" · ")
}
function identity(r) {
    return JSON.stringify([r.world,r.id,r.path,r.dir,r.addedAt,r.profileScope,r.editionTransport])
}
function days(list, now) {
    const today = new Date(now)
    today.setHours(0,0,0,0)
    const yesterday = new Date(today)
    yesterday.setDate(today.getDate()-1)
    const groups = [[],[],[]]
    for (const g of list) {
        const ms = g.added > 1e12 ? g.added : g.added*1000
        groups[ms >= today.getTime() ? 0 : ms >= yesterday.getTime() ? 1 : 2].push(g)
    }
    return groups.map((items,i)=>({title:["Today","Yesterday","Earlier"][i],items:items})).filter(g=>g.items.length)
}
