import QtQuick
import QtTest
import "../../qml/comicreader/CinematicTimeline.js" as T

TestCase {
    name: "CinematicTimeline"
    // Cover alone, a facing pair, then a drawn double page.
    readonly property var pages: [
        { w: 600, start: 0, end: 0, x: 0 }, { w: 600, start: 1, end: 2, x: 600 },
        { w: 600, start: 1, end: 2, x: 0 }, { w: 1200, start: 3, end: 3, x: 0 }]
    function speech(y) { return { words: [[0, 200], [300, 700]], trails: false, cut: { box: [100, y, 80, 60], words: [] } } }
    readonly property var panels: [{ box: [0, 0, 600, 300], lines: [speech(20), speech(200)] }, { box: [0, 300, 600, 600], lines: [] }]
    function keys(t) { return t.beats.map(b => b.key).join(" ") }

    function test_a_new_page_leaves_the_rest_as_it_was() {
        const pages = [], panel = n => [{ box: [20, 20, 300 + n, 300], lines: [{ words: [[0, 200], [220, 400]] }], loud: n === 3 ? 5 : 0, busy: .5 },
                                        { box: [20, 400, 500, 400], lines: [], loud: 0, busy: .3 }]
        for (let n = 0; n < 9; ++n) { const s = n % 2 ? n : Math.max(0, n - 1); pages.push({ w: 600, start: s, end: n ? s + 1 : 0, x: n % 2 ? 600 : 0 }) }
        let known = {}, t = T.build(pages, known)
        for (const n of [4, 3, 0, 8, 1, 2, 7, 5, 6]) {
            const was = t
            known = Object.assign({}, known); known[n] = panel(n)
            t = T.build(pages, known, was)
            const all = T.build(pages, known)
            compare(JSON.stringify([t.beats, t.at, t.first, t.total]), JSON.stringify([all.beats, all.at, all.first, all.total]))
            if (n === 0) verify(t.beats[t.first[3]] === was.beats[was.first[3]], "a finished spread is kept, not redone")
        }
    }
    function test_order_and_pace() {
        const t = T.build(pages, { 1: panels })
        compare(keys(t), "0:open 0:wait 0:close 1:open 1:0:0 1:0:1 1:1:0 2:wait 2:close 3:open 3:wait 3:close")
        const b = t.beats[4]
        compare(b.duration, b.travel + 700 + 320)
        compare(t.beats[5].travel, 200)
        verify(t.beats[2].turn && t.beats[8].turn && !t.beats[11].turn)
    }
    // A bubble is empty until its own turn has passed; lettering over the art never is.
    function test_unsaid() {
        const loose = speech(200); loose.cut.bubble = false
        const t = T.build(pages, { 1: [{ box: [0, 0, 600, 300], lines: [speech(20), loose, speech(260)] }] })
        const at = t.beats.findIndex(b => b.key === "1:0:0"), left = i => T.unsaid(t, pages, 1, i).map(b => b ? b.key : "-").join(" ")
        compare(T.speeches(t, pages, 1).length, 3)
        compare(left(0), "1:0:0 - 1:0:2", "a page not reached yet")
        compare(left(at), "1:0:0 - 1:0:2", "the one being said rises over its empty self")
        compare(left(at + 1), "- - 1:0:2")
        compare(left(at + 3), "- - -")
    }
    // The camera behaves like one: no jumps, longer moves take longer, and it never stops dead on a panel.
    function test_camera_moves() {
        const six = [0, 1, 2, 3, 4, 5].map(i => ({ box: [i % 2 ? 0 : 300, 300 * (i >> 1), 300, 300], lines: [speech(300 * (i >> 1) + 20), speech(300 * (i >> 1) + 200)] }))
        const t = T.build(pages, { 1: six })
        const at = i => t.beats[i]
        const from = t.first[1] + 1, near = at(from + 2), far = at(from + 4)
        verify(near.key === "1:1:0" && far.key === "1:2:0")
        verify(far.travel > near.travel && near.travel >= 480 && far.travel <= 1150, near.travel + " " + far.travel)
        for (let i = from; i < from + 12; ++i) {
            const a = T.camera(pages, at(i - 1), at(i - 1).duration, 1280, 720), b = T.camera(pages, at(i), at(i).travel, 1280, 720)
            const way = T.path(a, b), s = way.at(0), e = way.at(1)
            for (let k = 0; k < 3; ++k) { fuzzyCompare(s[k], a[k], 1e-6); fuzzyCompare(e[k], b[k], 1e-6) }
            if (at(i).key.endsWith(":1")) fuzzyCompare(a[2], T.camera(pages, at(i), 0, 1280, 720)[2], 1e-6)
            const late = T.camera(pages, at(i), at(i).duration, 1280, 720)
            verify(late[2] > b[2] && late[2] < b[2] * 1.051, "it keeps closing in")
        }
        compare(T.settle(0), 0); compare(T.settle(1), 1)
        verify(T.settle(.5) > .7)
    }
    function test_analysis_arrives_while_reading() {
        const before = T.build(pages, { 1: panels })
        const after = T.build(pages, { 0: panels, 1: panels, 2: panels })
        compare(after.beats[T.relocate(after, before.beats[5])].key, "1:0:1")
        compare(after.beats[T.relocate(after, before.beats[1])].key, "0:0:0")
        compare(after.beats[T.relocate(after, before.beats[7])].key, "2:0:0")
    }
    // A cover and contents at the front, credits at the back, like title cards.
    function test_title_cards() {
        const book = [0, 1, 2, 3, 4, 5].map(n => ({ w: 600, start: n, end: n, x: 0 }))
        const look = (front, back) => [Object.assign({ front: front, back: back }, panels[0]), panels[1]]
        const cover = look(true, true), story = look(false, false)
        const t = T.build(book, { 0: cover, 1: cover, 2: story, 3: cover, 4: story, 5: cover })
        const on = n => t.beats.filter(b => b.page === n)
        compare(on(0).map(b => b.key).join(" "), "0:open 0:card 0:close")
        compare(on(5).map(b => b.key).join(" "), "5:open 5:card 5:close")
        verify(on(1).every(b => b.whole) && on(2).some(b => b.line))
        verify(on(3).some(b => b.line), "a quiet page inside the story is still read")
        verify(on(0)[0].duration + on(0)[1].duration + 1100 < 2600, "it turns after about two seconds")
        // Until the first page is analysed nothing is known about the run.
        verify(T.build(book, { 1: cover }).beats.some(b => b.page === 1 && b.line))
        // A book that looks like covers throughout is read as usual.
        const odd = T.build(book, { 0: cover, 1: cover, 2: cover, 3: cover, 4: story, 5: story })
        verify(odd.beats.some(b => b.page === 0 && b.line))
        // The wait on a page gives way to its card.
        const before = T.build(book, {}), after = T.build(book, { 0: cover })
        compare(after.beats[T.relocate(after, before.beats[1])].key, "0:card")
    }
    function test_a_caption_over_the_edge_is_framed() {
        const line = y => ({ words: [[0, 200]], trails: false, cut: { box: [100, y, 80, 60], words: [[5, 10, 60, 14], [5, 30, 60, 14]] } })
        compare(T.framed({ box: [0, 300, 600, 300], lines: [line(320)] }), [0, 300, 600, 300])
        compare(T.framed({ box: [0, 300, 600, 300], lines: [line(270)] }), [0, 280, 600, 320])
        compare(T.framed({ box: [0, 300, 600, 300], lines: [line(570)] }), [0, 300, 600, 314])
        compare(T.framed({ box: [0, 300, 600, 300], lines: [line(20)] })[1], 225, "words from far away do not drag it off")
        const t = T.build(pages, { 1: [{ box: [0, 300, 600, 300], lines: [line(270), line(400)] }] }), held = t.beats.filter(b => b.panel)
        verify(held[0].panel === held[1].panel, "still one stop of the camera")
    }

    // Silence: still art lingers, busy art flies past, a run of quiet panels rests on its last.
    function test_silence() {
        const quiet = (busy, box) => ({ box: box || [0, 0, 600, 300], lines: [], loud: 0, busy: busy })
        verify(T.silence(quiet(.5), false) > 1.6 * T.silence(quiet(.9), false), "a still face against speed lines")
        verify(T.silence(quiet(.05), false) < T.silence(quiet(.9), false), "a plain strip is a glance")
        verify(T.silence(quiet(.5, [0, 0, 600, 900]), false) > T.silence(quiet(.5), false), "a bigger picture still earns more")
        verify(T.silence(quiet(.5), true) < T.silence(quiet(.5), false))
        verify(T.silence(quiet(.3, [0, 0, 1200, 900]), false) <= 4500, "nothing holds forever")
        verify(T.silence({ box: [0, 0, 600, 300], lines: [] }, false) > 0, "a panel analysed before this still has a length")
        const pages = [1, 2, 3].map((w, i) => ({ w: 600, x: 0, start: i, end: i }))
        const talk = { box: [0, 600, 600, 300], loud: 0, busy: .5, lines: [{ words: [[0, 400]], trails: false }] }
        const held = T.build(pages, { 1: [quiet(.5), quiet(.5), talk] }).beats.filter(b => b.panel).map(b => b.duration - b.travel)
        verify(held[1] > held[0], "it rests on the last before somebody speaks")
    }

    // One big sound a spread may shake it: the loudest, seen before anyone speaks over it.
    function test_big_sounds_hit() {
        const loud = (...v) => panels.map((p, i) => Object.assign({}, p, { loud: v[i] || 0 }))
        const hits = l => T.build(pages, { 1: l }).beats.filter(b => b.hit)
        compare(hits(loud(1.9, 1.5)).length, 0, "small sounds leave it still")
        compare(hits(panels).length, 0, "pages analysed without the detector too")
        const one = hits(loud(3, 9))
        compare(one.length, 1); verify(one[0].key.startsWith("1:1:")); compare(one[0].hit, 1)
        const t = T.build(pages, { 1: loud(3) }), at = t.beats.findIndex(b => b.hit)
        compare(t.beats[at].key, "1:0:hit"); verify(!t.beats[at].line && t.beats[at + 1].line)
        fuzzyCompare(t.beats[at].hit, .3 + .7 / 6, 1e-6)
        const spread = T.build(pages, { 1: loud(3), 2: loud(0, 7) }).beats.filter(b => b.hit)
        compare(spread.length, 1, "facing pages share one shake"); compare(spread[0].page, 2)
        const b = t.beats[at], moved = T.blow(b, b.travel * .9 + 50)
        verify(moved.scale > 1.01 && Math.abs(moved.y) > .001)
        for (const quiet of [T.blow(b, 0), T.blow(null, 500), T.blow(t.beats[at + 1], 500)]) compare([quiet.scale, quiet.x, quiet.y], [1, 0, 0])
        verify(T.blow(b, b.travel * .9 + 1200).scale < 1.0001, "it is over quickly")
        fuzzyCompare(T.loudness([[0, 0, 9, 10]], 10, true), .6, 1e-6)
    }
    function test_failed_page_is_shown_whole() {
        compare(keys(T.build(pages, { 0: [] })).slice(0, 21), "0:open 0:page 0:close")
    }
    function test_paper_always_fills_the_view() {
        const views = [[1280, 720], [1920, 1080], [2560, 1080], [1024, 768], [900, 1200]]
        const t = T.build(pages, { 0: panels, 1: panels, 2: panels, 3: [{ box: [0, 0, 1200, 900], lines: [speech(800)] }] })
        for (const [w, h] of views) for (const b of t.beats) {
            const [x, y, s] = T.pose(pages, b, w, h), sheet = T.sheetWidth(pages[b.page], pages)
            verify(w / s >= sheet - .01 ? Math.abs(x - sheet / 2) < .01 : x - w / 2 / s > -.01 && x + w / 2 / s < sheet + .01)
            verify(h / s >= 899.99 ? Math.abs(y - 450) < .01 : y - h / 2 / s > -.01 && y + h / 2 / s < 900.01)
        }
    }
    function test_tall_panel_follows_speech() {
        const tall = y => ({ page: 1, panel: [0, 0, 600, 900], whole: false, line: speech(y) })
        const top = T.pose(pages, tall(40), 1280, 720), low = T.pose(pages, tall(800), 1280, 720)
        verify(top[2] > .8 * 1.4)
        verify(low[1] > top[1] + 100)
    }
    function test_places_to_play_from() {
        const t = T.build(pages, { 1: panels }), s = T.spots(t, pages, 1)
        compare(s.map(q => t.beats[q.at].key).join(" "), "1:0:0 1:1:0 2:wait")
        compare(s[2].box, [0, 0, 600, 900], "a page without panels is one place")
        compare(T.spotAt(s, 700, 100), 0)     // page 1 is the right-hand one
        compare(T.spotAt(s, 700, 700), 1)
        compare(T.spotAt(s, 100, 700), 2)
        const gap = [{ x: 0, box: [0, 0, 100, 100] }, { x: 0, box: [0, 140, 100, 100] }]
        compare(T.spotAt(gap, 50, 130), 1, "a gutter belongs to the nearer panel")
        compare(T.spotAt([{ x: 0, box: [0, 0, 600, 900] }, { x: 0, box: [100, 100, 50, 50] }], 120, 120), 1, "an inset wins")
        compare(T.spotAt([], 1, 1), -1)
    }
    function test_the_camera_can_hold_still() {
        const t = T.build(pages, { 1: panels }), b = t.beats[4]
        compare(T.camera(pages, b, b.duration, 1280, 720, true), T.pose(pages, b, 1280, 720))
    }

    function test_the_seam_is_between_the_pages_either_way() {
        const facing = (w1, w2, x1, x2) => [{ w: w1, start: 0, end: 1, x: x1 }, { w: w2, start: 0, end: 1, x: x2 }]
        compare(T.seam(facing(600, 640, 640, 0), 0), 640, "manga")
        compare(T.seam(facing(600, 640, 0, 600), 0), 600, "a comic")
        compare(T.seam([], 0), 0)
    }
    function test_word_motions_follow_the_word_being_read() {
        const spans = [[0, 300], [300, 700], [1200, 1500]]
        compare(T.wordAt(spans, -1000), -1)
        compare(T.wordAt(spans, 0), 0)
        compare(T.wordAt(spans, 900), 1, "stays through the pause")
        compare(T.wordAt([], 10), -1)
        for (const style of ["Blank", "Voice", "Brush", "Breath", "Magnetic", ""]) {
            const done = T.lettering(style, spans, 0, 9000, 1)
            compare([done.shown, done.scale, done.x, done.y, done.turn, done.heavy, done.flow], [1, 1, 0, 0, 0, 0, 1], style + " ends as drawn")
        }
        compare(T.lettering("Blank", spans, 2, -500, 0).shown, 0, "not said yet")
        compare(T.lettering("Breath", spans, 2, -500, 0).shown, 1)
        verify(T.lettering("Voice", spans, 0, spans[0][0] + 20, 1).scale > 1.3, "a shout lands")
        verify(T.lettering("Voice", spans, 0, spans[0][0] + 20, 0).scale < 1.05, "talk does not")
        compare(T.jolt("Blank", spans, 0, spans[0][0] + 60, 0).scale, 0, "talk leaves the bubble still")
        verify(T.jolt("Blank", spans, 0, spans[0][0] + 60, 1).scale > 0)
        compare(T.jolt("Blank", spans, 1, spans[1][0] + 60, 1).scale, 0, "a shout knocks its bubble once")
        compare(T.loudness([[0, 0, 9, 10]], 10), 0)
        fuzzyCompare(T.loudness([[0, 0, 9, 15]], 10), 1, .001)
        compare(T.loudness([[0, 0, 9, 90]], 10), 1.6)
        compare(T.loudness([], 0), 0)
    }
}
