.pragma library

// Ephemeral presentation projection. VaultLibrary and Progress remain the owners.
function copy(value) { var out = {}; for (var k in value) out[k] = value[k]; return out }
// Match Theatre's Cinemeta spelling, including common provider aliases.
function videoGenres(value) {
    var values = Array.isArray(value) ? value : String(value || "").split(/[·,|]/)
    var aliases = {"science fiction":"Sci-Fi", "sci fi":"Sci-Fi", "sci-fi":"Sci-Fi",
        "reality tv":"Reality-TV", "reality-tv":"Reality-TV", "reality":"Reality-TV",
        "talk show":"Talk-Show", "talk-show":"Talk-Show", "game show":"Game-Show", "game-show":"Game-Show"}
    var out = []
    values.forEach(function(v) {
        var text = String(v).trim(), lower = text.toLowerCase()
        var genres = lower === "sci-fi & fantasy" || lower === "science fiction & fantasy" ? ["Sci-Fi", "Fantasy"]
            : lower === "action & adventure" ? ["Action", "Adventure"] : [aliases[lower] || text]
        genres.forEach(function(genre) { if (genre && out.indexOf(genre) < 0) out.push(genre) })
    })
    return out
}
function fraction(value) { return Math.max(0, Math.min(1, Number(value) || 0)) }
function imdbRating(row) {
    if (!row || (row.kind !== "movie" && row.kind !== "show")) return 0
    var rating = Number(row.imdbRating)
    return rating > 0 && rating <= 10 ? rating : 0
}
function canResume(row) {
    return !!row && !row.finished && row.progressFraction > 0 && row.progressFraction < 1
}

function heroMedium(row) {
    if (row.kind === "audio" && row.audiobook) return "audiobook"
    return ["movie", "show", "book"].includes(row.kind) ? row.kind : ""
}
function heroSources(row) {
    var medium = heroMedium(row)
    if (!medium || row.offline || row.hidden) return []
    if (medium === "movie" || medium === "show") return row.backdrop ? [String(row.backdrop)] : []
    var files = row.items || []
    var canonicalId = (row.identity || {}).identityId
    var cataloguedFile = canonicalId && files.find(file => !file.identitySuppressed
        && file.identityId === canonicalId && file.identityCoverUrl)
    var catalogueCover = row.catalogueCover || (cataloguedFile || {}).identityCoverUrl
    return [...new Set([catalogueCover, row.cover, row.poster, ...(row.coverCandidates || []),
        ...files.filter(file => !file.away).map(file => file.coverUrl)]
        .filter(Boolean).map(String))]
}
function heroArtKind(medium, size) {
    var ratio = size.width / size.height
    if (medium === "movie" || medium === "show")
        return size.width >= 960 && size.height >= 480 && ratio >= 1.55 && ratio <= 3 ? "backdrop" : ""
    if (ratio >= 0.88 && ratio <= 1.12)
        return Math.min(size.width, size.height) >= 384 ? "square" : ""
    return size.width >= 320 && size.height >= 440 && ratio >= 0.52 && ratio < 0.88 ? "poster" : ""
}
function heroTextKey(value) {
    // Preserve letters from every script. Punctuation and diacritics vary across editions.
    return String(value || "").normalize("NFKD").toLowerCase()
        .replace(/[\u0300-\u036f'’]/g, "")
        .replace(/[\s!"#$%&()*+,./:;<=>?@[\]\\^_`{|}~\u2000-\u206f\u3000-\u303f-]+/g, " ").trim()
}
function heroAuthorKey(value) {
    var name = String(value || "").trim()
    var reversed = /^([^,]+),\s*([^,]+)$/.exec(name)
    if (reversed) name = reversed[2] + " " + reversed[1]
    return heroTextKey(name).replace(/\b(?:[a-z] )+(?=[a-z]\b)/g, part => part.replace(/ /g, ""))
}
function heroBookIdentity(row) {
    var evidence = row.audiobookEvidence || {}
    var title = String(evidence.title || row.title || "").trim()
        .replace(/\s*\((?:unabridged|abridged|audiobook)\)\s*$/i, "")
    var author = heroAuthorKey(evidence.author || row.author)
    var suffix = /^(.+?)(?:\s+[-–—]\s+|\s+[Bb][Yy]\s+)(.+)$/.exec(title)
    if (suffix && author && author === heroAuthorKey(suffix[2])) title = suffix[1].trim()
    return {title: title, key: heroTextKey(title.replace(/:\s*(?:a|an|the)\s+(?:novel|memoir|story|thriller|mystery|romance|tale)\s*$/i, "")), author: author}
}
function heroEntry(row) {
    var medium = heroMedium(row)
    var written = medium === "book" || medium === "audiobook"
    var work = written ? heroBookIdentity(row) : {title: row.title, key: heroTextKey(row.title)}
    var identity = row.identity || {}
    var id = String(identity.identityId || "").trim().toLowerCase().replace(/^(tmdb|tvdb):(movie|tv)\//, "$1:$2:")
    var imdb = /^(?:imdb:)?(tt\d+)$/.exec(id)
    // EPUB identities identify individual files. Other IDs keep their provider namespace.
    var canonical = ""
    if (imdb) canonical = "imdb:" + imdb[1]
    else if (id && String(identity.source).toLowerCase() !== "epub")
        canonical = id.includes(":") ? id : String(identity.source || "").toLowerCase() + ":" + id
    return {row: row, medium: medium, written: written, work: work,
        canonical: canonical, rowKey: String(row.seriesKey || row.id || "")}
}
function sameHeroWork(a, b) {
    if (!a || !b || a.written !== b.written) return false
    if (a.written) {
        if (a.work.author && b.work.author && a.work.author !== b.work.author) return false
        if (a.work.key && a.work.key === b.work.key && a.work.author && a.work.author === b.work.author) return true
    } else if (a.medium !== b.medium) return false
    if (a.canonical && b.canonical) return a.canonical === b.canonical
    if (a.rowKey && a.rowKey === b.rowKey) return true
    return !a.written && a.work.key && a.work.key === b.work.key && Number(a.row.year) > 0
        && Number(a.row.year) === Number(b.row.year)
}

function chooseHeroes(ready, previous, active) {
    var selected = []
    function add(entry) {
        if (entry && selected.length < 5 && !selected.some(other => sameHeroWork(entry, other))) selected.push(entry)
    }
    function retained(old, entries) {
        return entries.find(entry => entry.rowKey === old.rowKey && sameHeroWork(entry, old))
            || entries.find(entry => sameHeroWork(entry, old))
    }
    if (active) add(retained(active, ready))
    var pools = ["movie", "show", "book", "audiobook"].map(medium => {
        var entries = ready.filter(entry => entry.medium === medium)
        var unique = entries.filter((entry, index) => entries.findIndex(other => sameHeroWork(entry, other)) === index)
        return {medium: medium, entries: entries, works: unique.length}
    })
    // The medium with fewer choices gets first pick if an ebook and audiobook share a work.
    pools.sort((a, b) => a.works - b.works)
    for (var pool of pools) {
        if (!pool.works || selected.some(entry => entry.medium === pool.medium)) continue
        var choices = pool.entries.filter(entry => !selected.some(other => sameHeroWork(entry, other)))
        add(previous.map(old => retained(old, choices)).filter(Boolean)[0] || choices[0])
    }
    previous.forEach(old => add(retained(old, ready)))
    ready.forEach(add)
    // Hold the visual sequence through candidate updates wherever the chosen works survive.
    var ordered = previous.map(old => retained(old, selected)).filter(Boolean)
    return [...new Set(ordered.concat(selected))]
}

function normalize(group, items, structure, hidden, detail, shelf) {
    detail = detail || {}
    items = items || []
    var first = items[0] || {}, identityId = String(group.identityId || "")
    var adoptedTitle = String(group.identityTitle || "").trim()
    for (var a = 0; a < items.length; ++a) {
        var candidate = items[a]
        if (candidate.identitySuppressed || !String(candidate.identityTitle || "").trim()) continue
        if (identityId && candidate.identityId && candidate.identityId !== identityId) continue
        if (!identityId) identityId = String(candidate.identityId || "")
        if (identityId) { first = candidate; adoptedTitle = String(candidate.identityTitle).trim(); break }
    }
    // Native series.title and item.title both fall back to filenames. EPUB metadataSource
    // is set even when the embedded title is empty, so it is not proof of a curated title.
    var autoEpub = group.kind === "book" && String(first.identitySource || group.identSource || "") === "EPUB" && first.identityState !== "manual"
    if (autoEpub) adoptedTitle = first.metadataSource === "EPUB" ? String(first.embeddedTitle || "").trim() : ""
    var identified = !!identityId && !!adoptedTitle
    // EPUB source IDs identify physical files; these embedded facts only join their display copies.
    var epubCopyKey = autoEpub && identified && first.metadataSource === "EPUB" && String(first.author || "").trim()
        ? JSON.stringify([String(first.embeddedTitle).trim().replace(/\s+/g, " ").toLowerCase(), String(first.author).trim().replace(/\s+/g, " ").toLowerCase()]) : ""
    var addedAt = 0
    for (var m = 0; m < items.length; ++m) addedAt = Math.max(addedAt, Number(items[m].mtimeMs) || 0)
    var seasons = (structure || {}).seasons || [], show = group.localVideoSeries === true
    for (var s = 0; s < seasons.length; ++s)
        if (seasons[s].key && !seasons[s].supplemental) show = true
    var identityType = String(group.identityType || "")
    if (identityType) show = identityType === "series" || identityType === "mini"
    var localTitle = String(group.localTitle || group.title || first.displayTitle || first.realName || "").trim()
    var kind = group.kind === "video" ? (show ? "show" : identityType === "movie" || first.path ? "movie" : "unknown") : group.kind
    var mangaSeries = group.mangaChapters === true
    var title = identified && (kind !== "comic" || mangaSeries) ? adoptedTitle : localTitle || adoptedTitle
    var cover = group.coverUrl || (mangaSeries ? "" : first.coverUrl) || ""
    var path = first.path || "", key = String(group.key || group.subtreePath || first.id || "")
    var offline = items.length > 0
    for (var i = 0; i < items.length; ++i) if (!items[i].away) offline = false
    if (!items.length) offline = Number(group.awayCount) > 0
    var progressItems = items
    if (kind === "movie" && detail.copies) {
        var mainPaths = {}
        for (var cp = 0; cp < detail.copies.length; ++cp) mainPaths[detail.copies[cp].path] = true
        progressItems = items.filter(function(file) { return !!mainPaths[file.path] })
    } else if (kind === "movie" && shelf) {
        var mainFiles = items.filter(function(file) { return !file.extra })
        if (mainFiles.length) progressItems = mainFiles
    }
    var identity = { world: group.identityWorld || (group.kind === "video" ? "Theatre" : group.kind === "book" ? "Biblio" : group.kind === "comic" ? "Tankoban" : ""),
        identityId: identityId, source: group.identSource || first.identitySource || "", title: adoptedTitle || title,
        coverUrl: cover, type: show ? "series" : "movie", synopsis: group.synopsis || first.synopsis || "" }
    return { id: kind === "comic" || kind === "audio" ? key : identityId || first.id || key, seriesKey: key, key: key, kind: kind, nativeKind: group.kind,
        audiobook: group.audiobook === true,
        title: title || "Unmatched", matchTitle: localTitle, author: first.author || "", epubCopyKey: epubCopyKey,
        year: group.identityYear || first.identityYear || detail.year || 0, subtitle: first.author || "",
        poster: cover, cover: cover, coverUrl: cover, backdrop: group.backdropUrl || "", logo: group.logoUrl || "", synopsis: identity.synopsis,
        blurb: identity.synopsis, runtimeText: detail.runtimeText || runtime(first.durationSec),
        genres: detail.genresLine || first.identityGenres || group.identityGenres || "",
        imdbRating: /^IMDb ([0-9]+(?:\.[0-9]+)?)$/.test(detail.ratingText || "") ? Number(String(detail.ratingText).slice(5))
            : identity.source === "IMDB" ? Number(first.identityRating) || 0 : 0,
        progress: 0, progressFraction: 0, progressText: "", addedAt: addedAt, isNew: addedAt > 0 && Date.now() - addedAt >= 0 && Date.now() - addedAt < 7 * 86400000, completed: false, lastReadMs: 0, finished: false, hidden: !!hidden,
        offline: offline, identified: identified, payload: group, items: items, progressItems: progressItems, copies: [group],
        identity: identity, path: path, route: group.kind === "video" ? "theatre" : group.kind,
        seasons: seasons, seasonCount: seasons.filter(function(s) { return !!s.key && !s.supplemental }).length,
        count: Number(group.count) || items.length, serverId: "" }
}
function runtime(seconds) {
    var minutes = Math.floor(Number(seconds) / 60)
    if (!isFinite(minutes) || minutes < 1) return ""
    return minutes >= 60 ? Math.floor(minutes / 60) + "h" + (minutes % 60 ? " " + (minutes % 60) + "m" : "") : minutes + "m"
}
function episodeFor(row, file, record) {
    var seasons = row.seasons || []
    for (var s = 0; s < seasons.length; ++s) {
        if (seasons[s].supplemental) continue
        var episodes = seasons[s].episodes || []
        for (var e = 0; e < episodes.length; ++e)
            if (episodes[e].id === file.id && Number(episodes[e].episode) > 0)
                return {season: Number(episodes[e].season), episode: Number(episodes[e].episode)}
    }
    var context = canonicalContext(record.id)
    if (row.serverId && context.episode !== undefined) return {season:context.season, episode:context.episode}
    return null
}
function progressLabel(row, file, record, episodeLookup) {
    var resume = record.resume || {}, parts = [], percent = Math.round(fraction(record.progress) * 100) + "%"
    if (row.nativeKind === "video") {
        var ep = episodeFor(row, file, record)
        if (!ep && row.kind === "show" && episodeLookup) ep = episodeLookup(file)
        if (ep && ep.episode > 0) parts.push("S" + ep.season + " E" + ep.episode)
        var duration = Number(record.duration) || Number(file.durationSec)
        var position = Number(resume.position)
        if (duration > 0 && isFinite(position) && position >= 0 && position < duration)
            parts.push(Math.ceil((duration - position) / 60) + " min left")
        else parts.push(percent)
    } else if (row.nativeKind === "comic" && Number(resume.page) > 0) {
        // ComicReaderShell uses one-based page numbers.
        parts.push("Page " + Number(resume.page))
        if (Number(file.pages) > 0) parts[0] += " of " + Number(file.pages)
    } else {
        if (String(resume.chapterTitle || "").trim()) parts.push(String(resume.chapterTitle).trim())
        parts.push(percent)
    }
    return parts.join(" · ")
}
function deduplicate(rows) {
    var out = [], byId = {}, byEpub = {}
    for (var i = 0; i < rows.length; ++i) {
        var r = rows[i]
        const matchedManga = r.kind === "comic" && r.seriesKey.startsWith("manga::")
            && /^mal:[1-9][0-9]*$/.test(r.identity.identityId)
        const key = matchedManga ? [r.kind, r.identity.identityId,
            r.seriesKey.startsWith("manga::volumes::") ? "volumes" : "chapters"].join(":")
            : r.kind + ":" + (r.kind === "comic" || r.kind === "audio" ? r.seriesKey : r.identity.identityId || r.seriesKey)
        var previous = byId[key] || (r.epubCopyKey ? byEpub[r.epubCopyKey] : null)
        byId[key] = previous || r
        if (r.epubCopyKey) byEpub[r.epubCopyKey] = previous || r
        if (!previous) { out.push(r); continue }
        previous.copies = previous.copies.concat(r.copies)
        previous.items = previous.items.concat(r.items)
        previous.progressItems = previous.progressItems.concat(r.progressItems)
        previous.seasons = previous.seasons.concat(r.seasons)
        var seasonNumbers = {}
        previous.seasons.forEach(function(season) {
            if (season.key && !season.supplemental) seasonNumbers[season.season !== undefined ? season.season : season.key] = true
        })
        previous.seasonCount = Object.keys(seasonNumbers).length
        previous.addedAt = Math.max(previous.addedAt, r.addedAt)
        previous.isNew = previous.isNew || r.isNew
        if (!previous.blurb) { previous.blurb = r.blurb; previous.synopsis = r.synopsis }
        if (!previous.runtimeText) previous.runtimeText = r.runtimeText
        if (!previous.genres) previous.genres = r.genres
        if (!previous.imdbRating) previous.imdbRating = r.imdbRating
        if (previous.offline && !r.offline) previous.path = r.path
        previous.offline = previous.offline && r.offline
        if (!previous.cover) { previous.cover = r.cover; previous.poster = r.poster; previous.coverUrl = r.coverUrl }
    }
    return out
}
function joinProgress(row, progress, admission, episodeLookup) {
    var out = copy(row), best = null, target = null, completed = {}, completionKeys = {}, completionUpdated = {}
    if (progress && typeof progress.get === "function") {
        var candidates = row.serverId ? [{id: row.id, kind: "video"}] : row.progressItems || row.items
        for (var i = 0; i < candidates.length; ++i) {
            var file = candidates[i]
            if (row.kind === "show" && !row.serverId && !episodeFor(row, file, {})) continue
            var pg = progress.get(file.kind || row.nativeKind, file.id)
            var mark = row.nativeKind === "video" && typeof progress.watchedMark === "function" ? progress.watchedMark(file.id) : 0
            var done = mark === 1 || (mark !== -1 && !!(pg && (pg.finished || pg.watched || fraction(pg.progress) === 1 || (pg.resume && pg.resume.finished))))
            var ep = episodeFor(row, file, pg || {})
            var completionKey = ep ? ep.season + ":" + ep.episode : file.id
            if (row.kind !== "show" || ep) { completionKeys[completionKey] = true; if (done) completed[completionKey] = true }
            completionUpdated[completionKey] = pg && pg.id ? Number(pg.updatedAt) || 0 : -1
            if (!row.serverId && row.nativeKind === "video" && (!admission || admission[file.id] !== "Admitted")) continue
            if (pg && pg._homeServerHidden) continue
            if (row.serverId && String(((pg || {}).resume || {}).infoHash || "").indexOf("home-server:" + row.serverId + ":") !== 0) continue
            if (pg && pg.id && (!best || Number(pg.updatedAt) > Number(best.updatedAt))) { best = pg; target = file; out.finished = done }
        }
    }
    if (!row.serverId && (row.kind === "book" || row.kind === "comic") && progress && typeof progress.recent === "function") {
        var readerRecent = progress.recent(row.nativeKind, 0, true) || []
        for (var r = 0; r < readerRecent.length; ++r) {
            var record = readerRecent[r], saved = record.resume || {}, exact = null
            for (var f = 0; f < row.items.length; ++f) {
                var candidate = row.items[f]
                var hasLocation = !!saved.path || !!saved.chapterId
                if (hasLocation ? candidate.path && (saved.path === candidate.path || saved.chapterId === candidate.path) : record.id === candidate.id) { exact = candidate; break }
            }
            if (!exact || !record.id) continue
            var recordTime = Number(record.updatedAt) || 0
            var readerDone = !!(record.finished || record.watched || fraction(record.progress) === 1 || saved.finished)
            // A reader's canonical ID may differ from Vault's ID; completion still belongs to this exact file.
            if (completionUpdated[exact.id] === undefined || recordTime > completionUpdated[exact.id]) {
                completionKeys[exact.id] = true
                completionUpdated[exact.id] = recordTime
                if (readerDone) completed[exact.id] = true
                else delete completed[exact.id]
            }
            if (!best || recordTime > (Number(best.updatedAt) || 0)) {
                best = record; target = exact
                out.finished = readerDone
            }
        }
    }
    // Server episode records use canonical title:season:episode ids and are already
    // persisted by HomeServerProgressBridge into the same Progress owner.
    if (row.serverId && progress && typeof progress.recent === "function") {
        var recent = progress.recent("video", 0, true)
        for (var j = 0; j < recent.length; ++j) {
            var entry = recent[j], resume = entry.resume || {}
            if (entry._homeServerHidden) continue
            if (String(resume.infoHash || "").indexOf("home-server:" + row.serverId + ":") !== 0) continue
            if (entry.id !== row.id && !(row.kind === "show" && String(entry.id).indexOf(row.id + ":") === 0)) continue
            if (!best || Number(entry.updatedAt) > Number(best.updatedAt)) { best = entry; target = {}; out.finished = !!(entry.finished || entry.watched || fraction(entry.progress) === 1 || resume.finished) }
        }
    }
    if (best) {
        out.progress = fraction(best.progress); out.progressFraction = out.progress
        out.lastReadMs = Number(best.updatedAt) || 0
        out.progressText = progressLabel(row, target, best, episodeLookup)
        out.progressRecord = best
        out.resumePath = target.path || ""
        out.resumeOffline = !!target.away
        out.hasProgress = true
    }
    var keys = Object.keys(completionKeys), doneKeys = Object.keys(completed)
    out.completed = row.kind === "show" || row.kind === "comic" ? keys.length > 0 && keys.length === doneKeys.length : doneKeys.length > 0
    if (row.serverId && row.kind === "movie") out.completed = out.finished
    return out
}
function continuing(rows) {
    return rows.filter(function(r) { return r.identified && !r.hidden && !r.continueBlocked && r.kind !== "unknown" && r.hasProgress && r.progress > 0 && r.progress < 1 && !r.finished })
        .sort(function(a,b) { return b.lastReadMs - a.lastReadMs })
}
function search(rows, query) {
    var q = String(query || "").trim().toLowerCase()
    return rows.filter(function(r) {
        var text = [r.title, r.author, r.year, r.matchTitle]
        for (var i = 0; i < r.items.length; ++i) text.push(r.items[i].realName || r.items[i].path || "")
        return !q || text.join(" ").toLowerCase().indexOf(q) >= 0
    })
}
function serverRow(row, server) {
    var out = normalize({key: row.id, kind: "video", identityId: row.id, identityTitle: row.title, title: row.title,
        coverUrl: row.coverUrl, identityYear: row.year, identityWorld: "Theatre"}, [], {}, false)
    out.kind = row.kind === "series" ? "show" : "movie"
    out.identity = row.identity || out.identity
    out.payload = row; out.serverId = server.id; out.offline = !!server.offline || !!server.needsReconnect || server.enabled === false
    out.state = row.state || server.state || "cached"
    out.dimmed = !!row.dimmed || !!server.dimmed
    out.offline = out.offline || out.state === "unavailable" || out.state === "needsReconnect" || out.state === "disabled"
    out.continueBlocked = out.state === "disabled" || out.state === "needsReconnect" || server.enabled === false || !!server.needsReconnect || !!server.authRequired
    out.profileGeneration = server.profileGeneration
    return out
}
// Match HomeServerCatalog's supported canonical IDs without conflicting context.
function canonicalContext(id) {
    var match = /^(tt[0-9]+)(?::([0-9]+):([0-9]+))?$/.exec(String(id || "")), out = {}
    if (match) {
        out.imdbId = match[1]
        if (match[2] !== undefined) { out.season = Number(match[2]); out.episode = Number(match[3]) }
        return out
    }
    match = /^(tmdb|tvdb):(movie|tv)[:/]([0-9]+)(?::([0-9]+):([0-9]+))?$/.exec(String(id || ""))
    if (match) {
        out[match[1] + "Id"] = Number(match[3])
        if (match[4] !== undefined) { out.season = Number(match[4]); out.episode = Number(match[5]) }
    }
    return out
}

function titleScanEntries(row, scans) {
    if (row.serverId) return []
    const keys = new Set([row.seriesKey, ...(row.copies || []).map(group => group.key)])
    return Array.from(keys, key => key ? scans[key] : null).filter(Boolean)
}

function scanLabel(row, scans) {
    const entries = titleScanEntries(row, scans)
    if (!entries.length) return ""
    if (entries.some(scan => scan.matching)) return qsTr("Matching series…")
    if (entries.some(scan => scan.finishing)) return qsTr("Finishing indexing…")
    const done = entries.reduce((sum, scan) => sum + scan.done, 0)
    const total = entries.every(scan => scan.total > 0) ? entries.reduce((sum, scan) => sum + scan.total, 0) : 0
    if (!total) return done > 0 ? qsTr("%Ln indexed", "", done) : qsTr("Finding files…")
    if (done >= total) return qsTr("Finishing indexing…")
    const label = qsTr("Indexing %1%").arg(Math.floor(100 * done / total))
    const seconds = entries.length === 1 ? entries[0].seconds : 0
    if (!(seconds > 0)) return label
    return seconds < 60 ? qsTr("%1 · ~%2s left").arg(label).arg(seconds)
                        : qsTr("%1 · ~%2m left").arg(label).arg(Math.ceil(seconds / 60))
}
