.pragma library

// Which torrent to open for one manga volume, best first. The rows are the sources page's own: the
// service already dropped other works, chapter packs, raws and releases without this volume. This decides
// among what is left, on what a reader would check by eye: is it alive, is it the same numbering, the
// colour asked for, a real scan, and pages rather than a novel or an audiobook.

var MAX_TRIES = 4

function words(row) { return [row.releaseTitle, row.format, row.filePath].join(" ") }

// "official": the publisher's own colouring (Shueisha's Digital Colored Comics). "fan": anyone else's.
function colour(row) {
    var t = String(row.releaseTitle || "")
    if (!/colou?red|full[ -]?colou?r|in colou?r|colou?r edition/i.test(t)) return ""
    if (/colou?red ?manga|digitally colou?red/i.test(t)) return "fan"
    return /digital colou?red comics|\(colou?red\) \(digital\)/i.test(t) ? "official" : "fan"
}

// Editions that count their volumes differently: their volume 3 is not volume 3.
function renumbered(row) {
    return /omnibus|viz ?big|\d ?-?in-?1\b|kanzenban|perfect edition|deluxe|collector'?s|fullmetal edition|master edition/i.test(row.releaseTitle || "")
        || (!String(row.coverageLo || "").length && !row.indexed && /\barc\b|\bparts? \d/i.test(row.releaseTitle || ""))
}
function notAVolume(row) {
    return /audiobook|light novel|\bnovels?\b|art ?book|\[(yen press|seven seas|j-novel club|viz media)\]|\bselection\b|best of|guide ?book/i.test(row.releaseTitle || "")
}
// Read whole or not at all, so it can be downloaded but not streamed.
function streams(row) {
    var w = words(row)
    return /\bcbz\b/i.test(w) || !/\b(cbr|rar|7z|cb7|pdf|epub|mobi)\b/i.test(w)
}
function opens(row) { return !/\b(epub|mobi|png)\b/i.test(words(row)) }

function volumesIn(row) {
    if (row.verifiedVolumeIds && row.verifiedVolumeIds.length) return row.verifiedVolumeIds.length
    var lo = parseFloat(row.coverageLo), hi = parseFloat(row.coverageHi)
    return isFinite(lo) && isFinite(hi) && hi >= lo ? Math.floor(hi - lo) + 1 : 0
}

function score(row, known) {
    var t = String(row.releaseTitle || ""), seeders = Number(row.seeders) || 0
    var points = 1.5 * Math.min(6, Math.log(seeders + 1) / Math.LN2)
    if (seeders < 3) points -= 5
    if (/digital|official/i.test(t)) points += 3
    if (/1r0n|lucaz|danke-empire|\bhox\b|viz digital|rillant/i.test(t + " " + (row.uploader || ""))) points += 3
    if (/repack|pocket|\d{3,4}px/i.test(t)) points -= 3
    if (/fan-?scans?|scanlation|\bscans?\b|c2c/i.test(t)) points -= 2
    var volumes = volumesIn(row), each = volumes ? Number(row.sizeBytes || 0) / volumes / 1048576 : 0
    if (each > 0 && each < 35) points -= 4                  // too small to read well
    else if (each > 0 && each < 75) points -= 2
    else if (each > 600) points -= 1.5                      // slow to stream for what it adds
    if ((t.match(/\bv(?:ol(?:ume)?s?)?\.? ?\d+ ?- ?v?\d+/gi) || []).length > 1) points -= 5   // two series, two "volume 4"s
    if (!known) points -= 2                                 // which file it is comes out on opening
    return points
}

// options: { colour: bool, seriesVolumes: how many volumes the series has here, streaming: bool }
// Each answer is { row, thick }: `thick` when this one may turn out to be a renumbered edition that does
// not say so, which its page count gives away.
function pick(rows, options) {
    var want = options || {}, top = 0
    for (var i = 0; i < rows.length; i++)
        if (renumbered(rows[i])) top = Math.max(top, parseFloat(rows[i].coverageHi) || volumesIn(rows[i]))
    // Renumbered editions exist for this series. They are right only when the series is counted their way.
    var total = Number(want.seriesVolumes) || 0
    var theirWay = top > 0 && total > 0 && total <= top + 1
    var found = []
    for (i = 0; i < rows.length; i++) {
        var row = rows[i], known = row.indexed === true || String(row.coverageLo || "").length > 0
        if (row.enabled === false || !row.infoHash || !(Number(row.seeders) > 0)) continue
        if (notAVolume(row) || !opens(row) || (want.streaming && !streams(row))) continue
        if (renumbered(row) && !theirWay) continue
        var reach = row.indexed === true ? volumesIn(row) : parseFloat(row.coverageHi) || 0
        var thick = top > 0 && !theirWay && !renumbered(row) && reach <= top + 1
        if (thick && !want.streaming) continue              // its pages are only counted while streaming
        // A whole-series pack that stops where the renumbered edition does is that edition, unsaid.
        var last = row.indexed === true ? volumesIn(row) : 0
        if (thick && last > 1 && total > last + 2 && Math.abs(last - top) <= 1) continue
        var ink = colour(row)
        var rank = want.colour ? (ink === "official" ? 2 : ink === "fan" ? 1 : 0) : (ink === "" ? 2 : ink === "official" ? 1 : 0)
        found.push({ row: row, thick: thick, rank: rank, points: score(row, known) - (thick && !known ? 3 : 0), at: i })
    }
    found.sort(function(a, b) { return b.rank - a.rank || b.points - a.points || a.at - b.at })
    return found.slice(0, MAX_TRIES)
}

function hasColour(rows) {
    for (var i = 0; i < rows.length; i++) if (colour(rows[i]).length) return true
    return false
}
