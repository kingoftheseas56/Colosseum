.pragma library

// Tankoban Library projection. Collection owns the saved cards, Progress owns the
// resume position, and the tab supplies local readiness for each reading lane.
function normalizedTitle(title) {
    return String(title || "").toLowerCase().replace(/\s+/g, " ").trim();
}

function _isTitleKey(id, title) {
    return !id || (!/^[a-z][a-z0-9_-]*:/i.test(id) && normalizedTitle(id) === title);
}

// Pick the newest lane; chapter wins a timestamp tie, as on MangaSeries.
function _newerOf(chapter, volume) {
    if (!chapter) return volume || null;
    if (!volume) return chapter;
    return (Number(volume.updatedAt) || 0) > (Number(chapter.updatedAt) || 0) ? volume : chapter;
}

function buildRows(collectionEntries, mangaProgress, volumeProgress, comicProgress, isReady, comicAliases) {
    var entries = collectionEntries || [];
    var aliases = comicAliases || {};
    var idsByTitle = Object.create(null);
    var savedIds = Object.create(null);

    function mediaTypeFor(entry) { return entry.type === "comic" ? "comic" : "manga"; }
    function canonicalId(media, id) {
        return media === "comic" && Object.prototype.hasOwnProperty.call(aliases, id) ? aliases[id] : id;
    }

    // Count distinct edition IDs across saved cards and both reading lanes before a
    // legacy title key can resolve. A conflicting ID makes the title ambiguous.
    function rememberEdition(media, id, title) {
        if (!title || _isTitleKey(id, title)) return;
        var key = media + ":" + title;
        id = canonicalId(media, id);
        var previous = idsByTitle[key];
        idsByTitle[key] = previous === undefined || previous === id ? id : "";
    }

    for (var i = 0; i < entries.length; i++) {
        var saved = entries[i];
        if (!saved) continue;
        var savedMedia = mediaTypeFor(saved);
        var savedId = String(saved.id || "");
        var savedTitle = normalizedTitle(saved.title);
        rememberEdition(savedMedia, savedId, savedTitle);
        if (!_isTitleKey(savedId, savedTitle))
            savedIds[savedMedia + ":" + canonicalId(savedMedia, savedId)] = true;
    }

    function indexProgress(list, kind, media) {
        var index = Object.create(null);
        list = list || [];
        for (var j = 0; j < list.length; j++) {
            var record = list[j];
            if (!record || record.kind !== kind) continue;
            var id = String(record.id || "");
            rememberEdition(media, id, normalizedTitle(record.title));
            if (!id || !record.resume || !String(record.resume.chapterId || "").trim()) continue;
            var previous = index[id];
            if (!previous || (Number(record.updatedAt) || 0) > (Number(previous.updatedAt) || 0))
                index[id] = record;
        }
        return index;
    }

    var chapters = indexProgress(mangaProgress, "manga", "manga");
    var volumes = indexProgress(volumeProgress, "tankoban", "manga");
    var issues = indexProgress(comicProgress, "comic", "comic");
    var rows = [];
    for (var k = 0; k < entries.length; k++) {
        var entry = entries[k];
        if (!entry) continue;
        var mediaType = mediaTypeFor(entry);
        var id = String(entry.id || "");
        var title = normalizedTitle(entry.title);
        var legacy = _isTitleKey(id, title);
        var editionId = legacy ? idsByTitle[mediaType + ":" + title] : canonicalId(mediaType, id);

        // A legacy duplicate can be hidden when its canonical saved card exists.
        // Distinct stable saved IDs always keep their own cards.
        var record = null;
        if (editionId !== "") {
            var matchId = editionId || id;
            record = mediaType === "comic"
                ? (issues[id] || issues[matchId])
                : _newerOf(chapters[matchId], volumes[matchId]);
            // A title-keyed progress record still belongs to the title-keyed card.
            if (legacy && !record && matchId !== id)
                record = mediaType === "comic" ? issues[id] : _newerOf(chapters[id], volumes[id]);
        }

        if (legacy && editionId && record && String(record.id) === editionId
                && savedIds[mediaType + ":" + editionId]) continue;

        var lane = record ? record.kind : "";
        var unitId = record ? String(record.resume.chapterId).trim() : "";
        var downloaded = !!(unitId && typeof isReady === "function" && isReady(lane, unitId));
        rows.push({
            entry: entry,
            mediaType: mediaType,
            state: !record ? "notStarted" : record.resume.finished === true ? "completed" : "inProgress",
            progress: record ? Number(record.progress) || 0 : 0,
            resumeTarget: record || null,
            resumeLane: lane,
            lastActivityAt: record ? Number(record.updatedAt) || 0 : 0,
            addedAt: Number(entry.addedAt) || 0,
            downloaded: downloaded,
            downloadSeriesKey: downloaded ? unitId : ""
        });
    }

    // Deterministic Added ordering (TB-001's only ordering rule): addedAt desc, then
    // normalized title asc, then Collection id asc — same tie-break chain the plan
    // specifies for the "Added" sort mode, applied here as buildRows' own default order
    // since sortRows doesn't exist until TB-005.
    rows.sort(function (a, b) {
        if (a.addedAt !== b.addedAt) return b.addedAt - a.addedAt;
        var ta = normalizedTitle(a.entry.title), tb = normalizedTitle(b.entry.title);
        if (ta !== tb) return ta < tb ? -1 : 1;
        var ia = String(a.entry.id || ""), ib = String(b.entry.id || "");
        if (ia === ib) return 0;
        return ia < ib ? -1 : 1;
    });

    return rows;
}

// ─────────────────────────────────────────────────────────────────────────────
// TB-005 slice: search + 3 filters + 3 sorts. Two pure functions over the row
// contract buildRows returns, mirroring LibraryApi's applyFilters/sortRows shape but
// against Tankoban's own row fields (state "inProgress", downloaded bool, mediaType
// "manga"/"comic", lastActivityAt, addedAt, entry.title). They never touch a singleton.
// Filter modes: "" (All) | "inProgress" | "downloaded". Sort modes: "lastRead" |
// "added" | "az". Both return a NEW array; neither mutates its input. applyFilters
// AND-composes the active filter with the search needle (case-insensitive substring on
// entry.title). sortRows is stable per Array.prototype.sort's native contract; the
// "added" and "az" modes reuse buildRows' own ordering rationale (addedAt desc; title
// asc) so toggling sort never silently reorders equal-key rows.
// ─────────────────────────────────────────────────────────────────────────────

// applyFilters — AND-compose the active filter chip with the search needle. `state` is
// the page's filter/query snapshot. "" (or "all") = no filter; "inProgress" = only rows
// with state==="inProgress"; "downloaded" = only rows with downloaded===true. The query
// is a case-insensitive substring match on entry.title (trimmed). Returns a new array.
function applyFilters(rows, state) {
    state = state || {};
    var sf = String(state.filter || "").toLowerCase();
    if (sf === "all") sf = "";
    var q = String(state.query || "").trim().toLowerCase();
    var out = [];
    for (var i = 0; i < (rows || []).length; i++) {
        var r = rows[i];
        if (!r) continue;
        if (sf === "inprogress" && r.state !== "inProgress") continue;
        if (sf === "downloaded" && !r.downloaded) continue;
        if (q) {
            var title = String((r.entry && r.entry.title) || "").toLowerCase();
            if (title.indexOf(q) === -1) continue;
        }
        out.push(r);
    }
    return out;
}

// sortRows — returns a NEW ordered array; never mutates the input. Modes: "lastRead"
// (lastActivityAt desc, the default — the series you touched most recently first),
// "added" (addedAt desc — most-recently saved first), "az" (entry.title asc,
// case-insensitive). Unknown modes fall back to "lastRead". Ties in "lastRead"/"added"
// are left to the input order (buildRows' deterministic Added order), so equal-key rows
// keep a stable position across re-sorts instead of shuffling.
function sortRows(rows, mode) {
    var out = (rows || []).slice();
    function num(x) { return (typeof x === "number" && !isNaN(x)) ? x : 0; }
    if (mode === "added") {
        out.sort(function (a, b) { return num(b.addedAt) - num(a.addedAt); });
    } else if (mode === "az") {
        out.sort(function (a, b) {
            var ta = String((a.entry && a.entry.title) || "").toLowerCase();
            var tb = String((b.entry && b.entry.title) || "").toLowerCase();
            return ta < tb ? -1 : (ta > tb ? 1 : 0);
        });
    } else { // "lastRead" (default)
        out.sort(function (a, b) { return num(b.lastActivityAt) - num(a.lastActivityAt); });
    }
    return out;
}
