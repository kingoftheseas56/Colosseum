.pragma library
// Cinematic Reading's timeline: what the camera visits, for how long, in reading order.
// Lengths are milliseconds; pages are 900 units tall.
//
// A beat is one stop. `whole` beats show the full spread; the others frame `panel`.
//   { key, page, panel, whole, line, travel, duration, turn, waiting, dwelt, hit }
// `hit` is how hard a drawn sound shakes the camera, 0 to 1.

var GUESS = 14000   // a page nobody has analysed yet

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
function ease(x) { return x * x * (3 - 2 * x) }
// How a camera arrives: it gathers speed early, then takes most of the move to come to rest.
function settle(x) { x = 1 - Math.pow(1 - x, 1.5); return x * x * x * (10 + x * (6 * x - 15)) }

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

// The one panel of a page whose drawn sound shakes the camera, or -1. In the detector's exam no quiet page
// covered 2% of a page with sounds; the strongest ones start around 8%.
function loudest(panels) {
    var best = -1
    panels.forEach(function(p, i) { if (p.loud >= 2 && (best < 0 || p.loud > panels[best].loud)) best = i })
    return best
}

// The panel of page `n` that shakes the camera, or -1. An open spread shakes once, on its loudest sound.
function boomOn(pages, analysed, n, cards) {
    var best = -1, most = 0
    for (var q = pages[n].start; q <= pages[n].end; ++q) {
        var own = analysed[q] && !cards[q] ? loudest(analysed[q]) : -1
        if (own >= 0 && analysed[q][own].loud > most) { most = analysed[q][own].loud; best = q === n ? own : -1 }
    }
    return best
}

// How long a panel without words is held. A bigger picture earns a longer look; so does a still one, a face or
// an empty field, while speed lines and crowds fly past and a plain strip is a glance. Quiet panels in a row
// keep moving and rest on the last. Fitted by eye on three manga and a comic; a chapter runs within about 6% of what it did.
function silence(panel, more) {
    var busy = panel.busy === undefined ? .7 : panel.busy
    var look = busy < .15 ? .6 : clamp(1.4 - (busy - .45) * .7 / .45, .7, 1.4)
    var size = Math.sqrt(panel.box[2] * panel.box[3] / (600 * 900))
    return Math.round(clamp((900 + 2600 * size) * look * (more ? .9 : 1.1), 700, 4500))
}

// What the camera frames: the panel, with any words of it that hang over its top or bottom edge.
function framed(panel) {
    var b = panel.box, top = b[1], bottom = b[1] + b[3]
    panel.lines.forEach(function(l) { if (l.cut) l.cut.words.forEach(function(w) {
        top = Math.min(top, l.cut.box[1] + w[1]); bottom = Math.max(bottom, l.cut.box[1] + w[1] + w[3]) }) })
    if (top === b[1] && bottom === b[1] + b[3]) return b
    top = Math.max(0, top, b[1] - b[3] / 4)
    return [b[0], top, b[2], Math.min(900, bottom, b[1] + 1.25 * b[3]) - top]
}

// `panels` is undefined until the page is analysed, and empty when that failed.
function pageBeats(pages, n, panels, guess, card, boom) {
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
        var box = framed(panels[p]), lines = panels[p].lines
        var hit = p === boom ? .3 + .7 * clamp((panels[p].loud - 2) / 6, 0, 1) : 0
        // The sound is drawn into the art, so the art is seen before anybody speaks over it.
        if (hit && lines.length) out.push({ key: n + ":" + p + ":hit", page: n, panel: box, whole: false, line: null,
                                            travel: 540, duration: 540 + 850, hit: hit })
        for (var l = 0; l < Math.max(1, lines.length); ++l) {
            var line = lines[l] || null, hold
            if (!line) hold = silence(panels[p], !!panels[p + 1] && !panels[p + 1].lines.length)
            else if (!line.words.length) hold = 900
            else hold = line.words[line.words.length - 1][1] + 320 + (line.trails ? 200 : 0)
            var travel = l || hit ? 200 : 540
            out.push({ key: n + ":" + p + ":" + l, page: n, panel: box, whole: false, line: line,
                       travel: travel, duration: travel + hold, hit: lines.length ? 0 : hit })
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

// A move takes as long as it is far, and a camera already on the panel keeps the drift it has.
function pacing(pages, before, beat) {
    beat.dwelt = 0
    if (!before || !beat.travel || pages[before.page].start !== pages[beat.page].start) return
    if (before.whole && beat.whole) return      // both show all of the spread
    if (before.panel && before.panel === beat.panel) beat.dwelt = before.dwelt + before.duration - (before.dwelt ? 0 : before.travel)
    var far = path(pose(pages, before, 1280, 720), pose(pages, beat, 1280, 720)).length
    if (far < .02) return
    var travel = Math.round(clamp(420 + 340 * far, 480, 1150))
    beat.duration += travel - beat.travel
    beat.travel = travel
}

// { beats, at (when each starts), first (each page's first beat), total }
// `was` is the timeline before the latest page was analysed. No stop reaches past its own spread, so every
// spread that has not changed keeps the stops it had: a long book is not worked out again for each page.
function build(pages, analysed, was) {
    var known = 0, spent = 0, n, b, cards = titleCards(pages, analysed), fresh = []
    var t = { beats: [], at: [], first: [], total: 0, pages: pages, analysed: analysed, cards: cards, spent: [] }
    function kept(n) {
        if (!was || was.pages.length !== pages.length) return false
        for (var q = pages[n].start; q <= pages[n].end; ++q)
            if (was.pages[q].start !== pages[q].start || was.pages[q].end !== pages[q].end || was.pages[q].w !== pages[q].w || !analysed[q] || was.analysed[q] !== analysed[q] || was.cards[q] !== cards[q]) return false
        return true
    }
    for (n = 0; n < pages.length; ++n) {
        if (kept(n)) t.spent[n] = was.spent[n]
        else if (analysed[n]) {
            fresh[n] = pageBeats(pages, n, analysed[n], 0, cards[n], boomOn(pages, analysed, n, cards))
            t.spent[n] = fresh[n].reduce(function(sum, b) { return sum + b.duration }, 0)
        }
        if (analysed[n] && !cards[n]) { ++known; spent += t.spent[n] }
    }
    for (n = 0; n < pages.length; ++n) {
        t.first.push(t.beats.length)
        var old = kept(n), beats = old ? was.beats.slice(was.first[n], was.first[n + 1])
            : fresh[n] || pageBeats(pages, n, undefined, known ? spent / known : GUESS)
        for (b = 0; b < beats.length; ++b) {
            if (!old) pacing(pages, t.beats[t.beats.length - 1], beats[b])
            t.beats.push(beats[b])
            t.at.push(t.total)
            t.total += beats[b].duration
        }
    }
    return t
}

// The places a paused spread can be played from: { at (its first beat), page, x (the page's), box (on it) }.
// One per panel; a page without panels is one place.
function spots(t, pages, spread) {
    var out = []
    for (var i = t.first[spread]; i < t.beats.length && pages[t.beats[i].page].start === spread; ++i) {
        var b = t.beats[i], last = out[out.length - 1]
        if (b.whole && /:(open|close)$/.test(b.key)) continue
        if (b.panel && last && last.box === b.panel) continue
        out.push({ at: i, page: b.page, x: pageX(pages, b.page), box: b.panel || [0, 0, pages[b.page].w, 900] })
    }
    return out
}

// Every line of a spread that can rise off the page, in reading order; and, in the same places, only those
// still to be said when beat `index` begins. The one being said counts: its bubble rises over the empty one.
function speeches(t, pages, spread) {
    var out = []
    for (var i = t.first[spread]; i < t.beats.length && pages[t.beats[i].page].start === spread; ++i)
        if (t.beats[i].line && t.beats[i].line.cut) out.push(t.beats[i])
    return out
}
function unsaid(t, pages, spread, index) {
    var out = []
    for (var i = t.first[spread]; i < t.beats.length && pages[t.beats[i].page].start === spread; ++i) {
        var line = t.beats[i].line
        if (line && line.cut) out.push(i >= index && line.cut.bubble !== false ? t.beats[i] : null)
    }
    return out
}

// The place under a point on the sheet, or the nearest one; the smaller where two overlap.
function spotAt(spots, x, y) {
    var best = -1, near = Infinity, small = Infinity
    spots.forEach(function(s, i) {
        var dx = Math.max(s.x + s.box[0] - x, 0, x - s.x - s.box[0] - s.box[2])
        var dy = Math.max(s.box[1] - y, 0, y - s.box[1] - s.box[3])
        var d = dx * dx + dy * dy, area = s.box[2] * s.box[3]
        if (d < near || (d === near && area < small)) { best = i; near = d; small = area }
    })
    return best
}

// Where a beat went after the timeline was rebuilt. A finished wait hands over to its page's first stop.
function relocate(t, beat) {
    for (var i = t.first[beat.page]; i < t.beats.length && t.beats[i].page === beat.page; ++i)
        if (t.beats[i].key === beat.key) return i
    i = t.first[beat.page]
    return t.beats[i].key === beat.page + ":open" ? i + 1 : i
}

// The blow of a drawn sound: it lands just as the camera arrives, then dies away in about half a second.
// { scale, x, y } with x and y in view heights.
function blow(beat, elapsed) {
    var e = beat && beat.hit ? elapsed - beat.travel * .9 : -1
    if (e < 0) return { scale: 1, x: 0, y: 0 }
    var b = beat.hit * Math.min(1, e / 40) * Math.exp(-e / 150)
    return { scale: 1 + .035 * b, x: .009 * b * Math.sin(e * .071), y: .019 * b * Math.cos(e * .058) }
}

// ---- camera. A pose is [centre x, centre y, scale] on a sheet `sheet` wide and 900 tall.

function spreadWidth(page, pages) { return page.end > page.start ? pages[page.start].w + pages[page.end].w : page.w }
function sheetWidth(page, pages) { return Math.max(1200, spreadWidth(page, pages)) }
function pageX(pages, n) {
    var page = pages[n]
    return (sheetWidth(page, pages) - spreadWidth(page, pages)) / 2 + page.x
}
// Where the two pages of a spread meet.
function seam(pages, spread) {
    return pages[spread] ? Math.max(pageX(pages, spread), pageX(pages, pages[spread].end)) : 0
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

// Between two poses, van Wijk and Nuij's path ("Smooth and efficient zooming and panning", 2003): zoom and
// slide are one movement of steady apparent speed, rising a little to cross a long way. `length` is how
// far that feels; at(0..1) is the pose on the way.
function path(a, b) {
    var r = 1.15, w0 = 1280 / a[2], w1 = 1280 / b[2], dx = b[0] - a[0], dy = b[1] - a[1], d2 = dx * dx + dy * dy, d = Math.sqrt(d2)
    if (d < .5) {
        var s = Math.log(w1 / w0) / r
        return { length: Math.abs(s), at: function(m) { return [a[0] + m * dx, a[1] + m * dy, a[2] * Math.exp(-r * m * s)] } }
    }
    function start(w, sign) {
        var q = (w1 * w1 - w0 * w0 + sign * r * r * r * r * d2) / (2 * w * r * r * d)
        return Math.log(Math.sqrt(q * q + 1) - q)
    }
    var r0 = start(w0, 1), length = (start(w1, -1) - r0) / r
    return { length: length, at: function(m) {
        var c = Math.cosh(r0), at = r * m * length + r0
        var u = w0 / (r * r * d) * (c * Math.tanh(at) - Math.sinh(r0))
        return [a[0] + u * dx, a[1] + u * dy, a[2] * Math.cosh(at) / c]
    } }
}

// The pose `ms` into a beat. While a panel is held the camera keeps closing in, barely: never quite still,
// unless `still` asks for it.
function camera(pages, beat, ms, width, height, still) {
    var p = pose(pages, beat, width, height)
    if (beat.whole || still) return p
    var held = beat.dwelt ? beat.dwelt + ms : Math.max(0, ms - beat.travel)
    var scale = p[2] * (1 + .05 * (1 - Math.exp(-held * held / (held + 900) / 6000)))
    return [inside(p[0], scale, width, sheetWidth(pages[beat.page], pages)), inside(p[1], scale, height, 900), scale]
}

// How far a word is off the paper, 0 to 1. Read Along's Magnetic pulse: quick up, soft landing.
function pulse(p) {
    if (p <= 0 || p >= 1) return 0
    if (p < .32) return 1 - Math.pow(1 - p / .32, 3)
    var q = (p - .32) / .68
    return q < .5 ? 1 - 2 * q * q : 2 * (1 - q) * (1 - q)
}

// The word being read `ms` into a line; it stays the word through the pause after it. -1 before the first.
function wordAt(spans, ms) {
    var at = -1
    for (var i = 0; i < spans.length && spans[i][0] <= ms; ++i) at = i
    return at
}

// ---- lettering. The letterer already drew how loud a line is; these perform it.

// The usual height of a word on a page.
function usual(panels) {
    var all = []
    ;(panels || []).forEach(function(p) { p.lines.forEach(function(l) { if (l.cut) l.cut.words.forEach(function(w) { all.push(w[3]) }) }) })
    all.sort(function(a, b) { return a - b })
    return all.length ? all[all.length >> 1] : 0
}
// 0 for ordinary talk, 1 when the lettering is drawn half as big again, at most 1.6. A spiked bubble is a
// shout however small its lettering.
function loudness(words, usual, ragged) {
    if (!words.length || !usual) return 0
    var own = words.map(function(w) { return w[3] }).sort(function(a, b) { return a - b })
    return Math.max(ragged ? .6 : 0, clamp((own[own.length >> 1] / usual - 1.05) / .45, 0, 1.6))
}

// How word `i` looks `ms` into its line: shown (0 hidden, 1 inked), scale, x, y (in word heights), turn
// (degrees), heavy (0 to 1), flow (how much of it is inked). `height` is only used to keep long words calm.
function lettering(style, spans, i, ms, loud) {
    var o = { shown: 1, scale: 1, x: 0, y: 0, turn: 0, heavy: 0, flow: 1 }
    if (!style || !spans[i]) return o
    var from = spans[i][0], long = Math.max(120, spans[i][1] - from), next = spans[i + 1] ? spans[i + 1][0] : spans[i][1] + 180
    var e = ms - from, live = e >= 0 && ms < next, after = clamp((ms - next) / 220, 0, 1)
    if (style === "Magnetic") {
        var lift = live ? pulse(e / long) : 0
        o.scale = 1 + .07 * lift
        o.y = -.18 * lift
    } else if (style === "Breath") {
        o.heavy = live ? Math.min(1, e / 90) : e > 0 ? 1 - after : 0
        o.scale = 1 + (.05 + .1 * loud) * o.heavy
    } else if (e < 0) {
        o.shown = 0
    } else if (style === "Brush") {
        o.flow = clamp(e / (long * .92), 0, 1)
        o.heavy = (1 - ease(clamp((e - long) / 420, 0, 1))) * Math.min(1, .55 + .45 * loud)
    } else {   // Voice and Blank: talk surfaces, a shout lands and shakes for as long as it is said
        var hard = Math.min(1, loud), soft = ease(clamp(e / 190, 0, 1))
        var landed = 1 - Math.pow(1 - clamp(e / (110 + 40 * (1 - hard)), 0, 1), 3)
        var shake = e < Math.min(long + 120, next - from) ? loud * .035 : 0
        o.shown = hard > 0 ? clamp(e / 45, 0, 1) : soft
        o.scale = 1 + (hard > 0 ? (.16 + .62 * loud) * (1 - landed) : 0) + (.02 + .05 * loud) * Math.sin(Math.min(1, e / 220) * Math.PI)
        o.x = shake * Math.sin(e * .083 + i)
        o.y = hard > 0 ? shake * Math.cos(e * .097) : .14 * (1 - soft)
        o.turn = shake ? loud * .7 * Math.sin(e * .06) : 0
        o.heavy = (live ? 1 : 1 - after) * soft * (.45 + .55 * hard)
    }
    return o
}

// What the word being said does to its bubble: { scale, x, y } with x and y in bubble heights. A shout knocks
// its bubble once, as it lands, never on every word.
function jolt(style, spans, i, ms, loud) {
    var o = { scale: 0, x: 0, y: 0 }
    if (i < 0 || !spans[i]) return o
    var e = ms - spans[i][0]
    if (style === "Breath") o.scale = (.022 + .05 * loud) * Math.min(1, e / 90) * Math.exp(-Math.max(0, e - 90) / 260)
    else if (i === 0 && (style === "Voice" || style === "Blank")) {
        var hit = loud * Math.exp(-e / 130) * Math.min(1, e / 30)
        o.scale = .035 * hit
        o.x = .018 * hit * Math.sin(e * .09)
        o.y = .02 * hit * Math.cos(e * .075)
    }
    return o
}
