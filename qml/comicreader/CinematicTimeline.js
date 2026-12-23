.pragma library
// Cinematic Reading's timeline: what the camera visits, for how long, in reading order.
// Lengths are milliseconds; pages are 900 units tall.
//
// A beat is one stop. `whole` beats show the full spread; the others frame `panel`.
//   { key, page, panel, whole, line, travel, duration, turn, waiting }

var GUESS = 14000   // a page nobody has analysed yet

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
function ease(x) { return x * x * (3 - 2 * x) }

function whole(n, name, travel, duration) {
    return { key: n + ":" + name, page: n, panel: null, whole: true, line: null, travel: travel, duration: duration }
}

// Covers, contents and credits are shown whole for a moment, like title cards, and never read out.
// They are the unbroken run of such pages at either end; each page's first panel carries the page's look.
function titleCards(pages, analysed) {
    var cards = {}, count = pages.length
    function run(side, from, step) {
        var found = []
        for (var n = from; n >= 0 && n < count && analysed[n] && analysed[n].length && analysed[n][0][side] === true; n += step) found.push(n)
        // Half a book of title cards is a story this rule cannot see.
        if (2 * found.length <= count) found.forEach(function(n) { cards[n] = true })
    }
    run("front", 0, 1)
    run("back", count - 1, -1)
    return cards
}

// `panels` is undefined until the page is analysed, and empty when that failed.
function pageBeats(pages, n, panels, guess, card) {
    var page = pages[n], out = []
    if (n === page.start) out.push(whole(n, "open", 0, page.w > 900 ? 1300 : 1000))
    if (!panels) {
        var wait = whole(n, "wait", 0, guess || GUESS)
        wait.waiting = true
        out.push(wait)
    } else if (card) {
        out.push(whole(n, "card", 0, 300))
    } else if (!panels.length) {
        out.push(whole(n, "page", 540, 5000))
    } else for (var p = 0; p < panels.length; ++p) {
        var box = panels[p].box, lines = panels[p].lines
        for (var l = 0; l < Math.max(1, lines.length); ++l) {
            var line = lines[l] || null, hold
            // Speech says nothing about wordless art: a bigger picture earns a longer look.
            if (!line) hold = Math.round(900 + 2600 * Math.sqrt(box[2] * box[3] / (600 * 900)))
            else if (!line.words.length) hold = 900
            else hold = line.words[line.words.length - 1][1] + 320 + (line.trails ? 200 : 0)
            var travel = l ? 200 : 540
            out.push({ key: n + ":" + p + ":" + l, page: n, panel: box, whole: false, line: line,
                       travel: travel, duration: travel + hold })
        }
    }
    if (n === page.end) {
        // The spread is read: pull back, rest, then turn the leaf.
        var last = n === pages.length - 1, close = whole(n, "close", 700, 700 + (last ? 1200 : 1350))
        close.turn = !last
        out.push(close)
    }
    return out
}

// { beats, at (when each starts), first (each page's first beat), total }
function build(pages, analysed) {
    var known = 0, spent = 0, n, b, cards = titleCards(pages, analysed)
    for (n = 0; n < pages.length; ++n) if (analysed[n] && !cards[n]) {
        ++known
        pageBeats(pages, n, analysed[n]).forEach(function(b) { spent += b.duration })
    }
    var t = { beats: [], at: [], first: [], total: 0 }
    for (n = 0; n < pages.length; ++n) {
        t.first.push(t.beats.length)
        var beats = pageBeats(pages, n, analysed[n], known ? spent / known : GUESS, cards[n])
        for (b = 0; b < beats.length; ++b) {
            t.beats.push(beats[b])
            t.at.push(t.total)
            t.total += beats[b].duration
        }
    }
    return t
}

function beatAt(t, ms) {
    var lo = 0, hi = t.at.length - 1
    while (lo < hi) {
        var mid = (lo + hi + 1) >> 1
        if (t.at[mid] <= ms) lo = mid
        else hi = mid - 1
    }
    return lo
}

// Where a beat went after the timeline was rebuilt. A finished wait hands over to its page's first stop.
function relocate(t, beat) {
    for (var i = t.first[beat.page]; i < t.beats.length && t.beats[i].page === beat.page; ++i)
        if (t.beats[i].key === beat.key) return i
    i = t.first[beat.page]
    return t.beats[i].key === beat.page + ":open" ? i + 1 : i
}

// ---- camera. A pose is [centre x, centre y, scale] on a sheet `sheet` wide and 900 tall.

function spreadWidth(page, pages) { return page.end > page.start ? pages[page.start].w + pages[page.end].w : page.w }
function sheetWidth(page, pages) { return Math.max(1200, spreadWidth(page, pages)) }
function pageX(pages, n) {
    var page = pages[n]
    return (sheetWidth(page, pages) - spreadWidth(page, pages)) / 2 + page.x
}
function inside(centre, scale, view, length) {
    var half = view / (2 * scale)
    return 2 * half >= length ? length / 2 : clamp(centre, half, length - half)
}
function pose(pages, beat, width, height) {
    var page = pages[beat.page], sheet = sheetWidth(page, pages)
    var fit = Math.min(width / sheet, height / 900)
    if (beat.whole) return [sheet / 2, 450, fit]
    var p = beat.panel, across = width / (p[2] + 44), down = height / (p[3] + 42)
    var scale = Math.min(across, down, fit * 2.65), focus = p[1] + p[3] / 2
    // A panel as tall as the page would leave its lettering tiny: come closer and follow the speech down.
    var close = Math.min(across, fit * 1.5)
    if (beat.line && beat.line.cut && down < close) {
        var c = beat.line.cut.box, half = height / (2 * close)
        scale = close
        focus = clamp(c[1] + c[3] / 2, Math.min(focus, p[1] - 21 + half), Math.max(focus, p[1] + p[3] + 21 - half))
    }
    var left = pageX(pages, beat.page), reach = width / (2 * scale)
    // Stay on this page when it fills the view; otherwise centre it and let its neighbour show.
    var x = 2 * reach <= page.w ? left + clamp(p[0] + p[2] / 2, reach, page.w - reach) : left + page.w / 2
    return [inside(x, scale, width, sheet), inside(focus, scale, height, 900), scale]
}

// How far a word is off the paper, 0 to 1. Read Along's Magnetic pulse: quick up, soft landing.
function pulse(p) {
    if (p <= 0 || p >= 1) return 0
    if (p < .32) return 1 - Math.pow(1 - p / .32, 3)
    var q = (p - .32) / .68
    return q < .5 ? 1 - 2 * q * q : 2 * (1 - q) * (1 - q)
}

function clock(ms) {
    var s = Math.max(0, Math.floor(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
    var two = function(v) { return String(v).padStart(2, "0") }
    return (h ? h + ":" + two(m) : m) + ":" + two(s % 60)
}
