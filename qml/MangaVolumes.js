// MangaVolumes.js — volume adapter + chapter grouping for the tankoban surface.
// The native ComickCatalogClient hands us COMPLETE, gate-qualified volume ranges
// (our volume DB first, live Comick scrape on a miss) — or nothing at all. There is
// deliberately NO interpolation and NO anchor-repair here any more: a series either
// has a real, complete volume->chapter mapping or it shows the flat WeebCentral
// chapter list. Estimated boundaries are rejected doctrine (2026-07-29).
// group() (ported from Tankoban Electron's MangaSeries.jsx volumeGroups) buckets the
// flat WeebCentral chapter list into the ranged volumes; chapters past the last range
// land in the 'X' ("Latest chapters") bucket.
.pragma library

// KNOWN LIMIT (accepted, QML side only): this parses a label to a JS Number, so the
// ORDINAL sub-chapters "315.10" and "315.1" collapse to the same value — the exact
// defect that WAS fixed on the C++/Python side. It only decides which bucket a side
// chapter falls into for display; it never produces a published boundary, and the
// volume ranges themselves arrive from the engine as already-verified strings. Do not
// assume this matches the engine's precision.
function chapterNum(raw) {
    var m = /-?\d+(?:\.\d+)?/.exec(String(raw || ''))
    return m ? Number(m[0]) : null
}

// engine volumes: [{ number, cover, chapterStart, chapterEnd }] (ascending, ranges
// complete — the gate guarantees it) →
//   [{ number, cover, startNum, endNum, chapterStart, chapterEnd }] for group().
function fromEngine(volumes) {
    if (!volumes || !volumes.length) return []
    var out = []
    for (var i = 0; i < volumes.length; i++) {
        var v = volumes[i]
        var number = Number(v.number)
        var s = chapterNum(v.chapterStart)
        var e = chapterNum(v.chapterEnd)
        if (isNaN(number) || s === null || e === null) continue   // malformed: drop, never guess
        out.push({ number: number, cover: v.cover || "",
                   startNum: s, endNum: Math.max(s, e),
                   chapterStart: String(v.chapterStart), chapterEnd: String(v.chapterEnd) })
    }
    out.sort(function (a, b) { return a.number - b.number })
    // Contiguous handoff: each volume owns up to the next volume's start, so an
    // untagged sub-chapter between two reported ends (a 27.5 omake) lands in the
    // right book rather than in 'X'. Only ever EXTENDS a volume's end to just before
    // the next volume's real start — it never moves a start or invents a boundary.
    for (var j = 0; j + 1 < out.length; j++)
        if (out[j + 1].startNum > out[j].endNum)
            out[j].endNum = out[j + 1].startNum - 0.001
    return out
}

// Group the flat (ascending) chapter list into the reconstructed volumes.
// chapters: [{ number, name, ... }]  volumes: fromEngine() output — rangeless entries
// (startNum === null) are shelf-only and take no part in grouping.
//   → { options: [{ key, label }], byKey: { <volNumber>: [chapters], X: [loose tail] } }
function group(chapters, allVolumes) {
    var empty = { options: [], byKey: {} }
    if (!chapters || !chapters.length || !allVolumes || !allVolumes.length) return empty
    var volumes = allVolumes.filter(function (v) { return v.startNum !== null })
    if (!volumes.length) return empty

    var maxEnd = volumes[0].endNum
    for (var e = 0; e < volumes.length; e++) maxEnd = Math.max(maxEnd, volumes[e].endNum)

    var byKey = { X: [] }
    for (var vi = 0; vi < volumes.length; vi++) byKey[volumes[vi].number] = []

    function assign(ch) {
        var n = (ch.number !== undefined && ch.number !== null && ch.number !== 0)
                ? Number(ch.number) : chapterNum(ch.name)
        if (n === null || isNaN(n)) return 'X'
        for (var a = 0; a < volumes.length; a++)
            if (n >= volumes[a].startNum && n <= volumes[a].endNum) return volumes[a].number
        for (var f = 0; f < volumes.length; f++)
            if (Math.floor(n) >= Math.floor(volumes[f].startNum) && Math.floor(n) <= Math.floor(volumes[f].endNum))
                return volumes[f].number
        if (n > maxEnd) return 'X'
        var best = null
        for (var bb = 0; bb < volumes.length; bb++)
            if (volumes[bb].startNum <= n && (!best || volumes[bb].startNum > best.startNum)) best = volumes[bb]
        return best ? best.number : 'X'
    }

    for (var c = 0; c < chapters.length; c++) byKey[assign(chapters[c])].push(chapters[c])

    var options = []
    for (var o = 0; o < volumes.length; o++) {
        var list = byKey[volumes[o].number]
        if (!list || list.length === 0) continue
        options.push({ key: String(volumes[o].number), label: "Volume " + volumes[o].number })
    }
    if (byKey.X.length > 0) options.push({ key: 'X', label: "Latest chapters (" + byKey.X.length + ")" })
    return { options: options, byKey: byKey }
}

// ── shelf paging + batch selection (design 2026-07-30) ─────────────────────
// Both are pure: no QML types, no engine calls, no I/O. Tested headless by
// tests/manga_volume_batch_test.mjs.
//
// Row shape is whatever MangaTankobanService::volumeMap publishes, so `number`
// is a STRING ("1", "10.5", "Extra" — MangaTankobanTypes.h:18). Everything
// below reads it through Number() and refuses anything that isn't finite,
// rather than letting a named volume leak out as NaN.

// A volume's number as a display token: numeric when it parses, otherwise the
// raw source token. Never "NaN" — that string would reach the shelf header.
function volumeToken(row) {
    var n = Number(row && row.number)
    return isFinite(n) ? String(n) : String((row && row.number) || "")
}

// Page the shelf into fixed-size groups. rows: ascending volume rows with a
// .number. → [{ key, label, first, last, volumes:[rows] }]
function pageGroups(rows, size) {
    var n = Number(size) || 10
    var out = []
    if (!rows || !rows.length) return out
    for (var i = 0; i < rows.length; i += n) {
        var slice = rows.slice(i, i + n)
        var loTok = volumeToken(slice[0])
        var hiTok = volumeToken(slice[slice.length - 1])
        out.push({ key: loTok + "-" + hiTok,
                   label: "Volumes " + loTok + "–" + hiTok,
                   first: Number(slice[0].number),
                   last: Number(slice[slice.length - 1].number),
                   volumes: slice })
    }
    return out
}

// The next `size` volumes the reader does NOT own, walking FORWARD from the
// volume he is reading. Holes BEHIND the reading position are deliberately
// left alone — filling those is what the per-page buttons are for (Hemanth,
// 2026-07-30: "continue forward"). An un-owned volume he is currently reading
// counts as part of the batch.
// rows: ascending rows with .number   owned: { <number>: true }
// currentNumber: the volume being read, or 0 when the series was never opened.
// → { numbers:[..], first, last, kind, label }
//   kind: "next" | "remaining" | "all" | "complete"
function nextBatch(rows, owned, currentNumber, size) {
    var n = Number(size) || 10
    var have = owned || {}
    var from = Number(currentNumber) || 0
    var picked = []
    if (rows && rows.length)
        for (var i = 0; i < rows.length && picked.length < n; i++) {
            var num = Number(rows[i].number)
            if (!isFinite(num)) continue    // named volume: nothing to acquire by
            if (num < from) continue        // behind the reader: leave it alone
            if (have[num]) continue         // already here: never re-fetch
            picked.push(num)
        }

    if (!picked.length)
        return { numbers: [], first: 0, last: 0, kind: "complete",
                 label: "All volumes on this device" }

    var kind = (rows && picked.length === rows.length) ? "all"
             : (picked.length < n) ? "remaining"
             : "next"
    var label = kind === "all"       ? "Download all " + picked.length
              : kind === "remaining" ? "Download remaining " + picked.length
              :                        "Download next " + picked.length
    return { numbers: picked, first: picked[0], last: picked[picked.length - 1],
             kind: kind, label: label }
}

// ---- chapters under their volumes ----
// metadata: token -> { title, start, end }; covers: token -> url. Volumes whose chapter range is
// unknown are left out: a chapter is only ever placed by a range somebody published.
function chapterRanges(metadata, covers) {
    var out = [], tokens = Object.keys(metadata || {})
    for (var i = 0; i < tokens.length; i++) {
        var fact = metadata[tokens[i]] || ({})
        if (!String(fact.start || "").length || !String(fact.end || "").length) continue
        var first = Number(fact.start), last = Number(fact.end)
        if (!isFinite(first) || !isFinite(last) || last < first) continue
        out.push({ key: "volume-" + tokens[i], token: tokens[i], first: first, last: last,
                   start: String(fact.start), end: String(fact.end),
                   title: String(fact.title || ""), cover: String((covers || {})[tokens[i]] || "") })
    }
    return out.sort(function(a, b) { return a.first - b.first || Number(a.token) - Number(b.token) })
}

// The range holding a chapter, or null. 120.5 belongs with 120 even when the volume ends there.
function rangeForChapter(ranges, number) {
    var n = Number(number)
    if (number === null || number === undefined || String(number) === "" || !isFinite(n)) return null
    for (var i = 0; i < ranges.length; i++) {
        var next = ranges[i + 1]
        if (n >= ranges[i].first && (n <= ranges[i].last
                || (n < Math.floor(ranges[i].last) + 1 && !(next && n >= next.first)))) return ranges[i]
    }
    return null
}

// The picture that stands for one downloaded chapter: its volume's cover, or its own first page while
// that volume has none (new volumes often don't).
function chapterCover(metadata, covers, number, pages) {
    var range = rangeForChapter(chapterRanges(metadata, covers), number)
    return String((range && range.cover) || ((pages || [])[0] || {}).url || "")
}

// One flat list for one long scroll: a heading row, then its chapters. `chapters` keeps its order.
// Rows name their group by index. A ListView copies every row it is given, whole, so a row that
// carried its group would copy a long series once per chapter.
// newestVolume: the highest volume the catalogue knows, so a chapter past the last known range is
// only called new when no later volume could be holding it.
function chapterRows(chapters, ranges, newestVolume) {
    var rows = [], groups = [], group = null
    var last = ranges.length ? ranges[ranges.length - 1] : null
    for (var i = 0; i < chapters.length; i++) {
        var range = last ? rangeForChapter(ranges, chapters[i].number) : null
        var fresh = !range && !!last && Number(chapters[i].number) > last.last
            && !(Number(newestVolume) > Number(last.token))
        var named = chapters[i].group || ""   // a comic edition brings its own shelf, such as Omnibus
        var key = named ? named : range ? range.key : fresh ? "new" : last ? "unplaced" : "all"
        if (!group || group.key !== key) {
            group = { key: key, name: named, range: range, fresh: fresh, items: [] }
            groups.push(group)
            if (last || named) rows.push({ heading: true, group: groups.length - 1, chapter: null, position: -1 })
        }
        rows.push({ heading: false, group: groups.length - 1, chapter: chapters[i], position: group.items.length })
        group.items.push(chapters[i])
    }
    return { rows: rows, groups: groups }
}
