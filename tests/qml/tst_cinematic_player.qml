import QtQuick
import QtTest
import "../../qml/comicreader"

// The player against a stand-in engine: resuming, saving and handing over to the next chapter.
TestCase {
    id: test
    name: "CinematicPlayer"
    when: windowShown
    width: 1280; height: 720; visible: true

    QtObject {
        id: engine
        readonly property bool available: true
        property int ticket: 0
        property var closed: []
        property int focus: -1
        signal opened(var pages)
        signal pageReady(int page, var panels)
        signal laidOut(var pages)
        property var came: []
        function arrived(page) { came = came.concat([page]) }
        property bool leftToRight: false
        function open(pages, at, western) { focus = at; leftToRight = western; return ++ticket }
        function setFocus(page) { focus = page }
        function close(which) { closed = closed.concat([which]) }
    }
    QtObject { id: files; function localPages(id) { return id === "gone" ? [] : [{}, {}, {}, {}] } }
    QtObject {
        id: history
        property var last: null
        property var kept: ({})
        property string asked: ""
        function get(kind, id) { asked = id; return kept }
        property int told: 0
        function record(entry) { last = entry; ++told }
        function recordSilent(entry) { last = entry }
    }
    Component {
        id: player
        CinematicPlayer {
            anchors.fill: parent
            core: engine; store: files; progress: history
            seriesTitle: "Demon Slayer"; seriesId: "mal:1"; chapterLabel: "Chapter 1"; chapterId: "c1"
            chapters: [{ id: "c2", number: 2 }, { id: "c1", number: 1 }]
        }
    }
    SignalSpy { id: next; signalName: "nextRequested" }
    // A volume whose pages are still arriving.
    QtObject {
        id: river
        property bool known: false
        property int focus: -1
        signal listed(string id)
        signal arrived(string id, int page)
        function localPages(id) { return known ? [{ pending: true }, { pending: true }, { pending: true }, { pending: true }, { pending: true }] : [] }
        function setFocus(page) { focus = page }
        function holds(number) { return number === "2" }
    }
    // Five single pages, those in `here` with a picture; `wide` is a double page.
    function flow(here, wide) {
        const ink = "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='600' height='900'/>"
        const units = wide === 1 ? [[0, 0], [1, 1], [2, 3], [4, 4]] : [[0, 0], [1, 2], [3, 4]], out = []
        for (const [a, b] of units) for (let n = a; n <= b; ++n)
            out.push({ src: here.includes(n) ? ink : "", w: n === wide ? 1200 : 600, start: a, end: b, x: b > a && n === a ? 600 : 0, pending: !here.includes(n) })
        return out
    }
    function streamed() {
        river.known = false; river.focus = -1; engine.came = []
        const p = createTemporaryObject(player, test, { stream: river, store: river })
        verify(p.opening > 0 && !p.loaded, "the loading screen is up before anything is here")
        wait(60)
        river.known = true
        river.listed("another")
        verify(!p.loaded, "another volume's list is not this one's")
        river.listed("c1")
        engine.opened(flow([]))
        return p
    }
    function test_a_streamed_volume_waits_for_its_pages() {
        const p = streamed()
        const starved = findChild(p, "cinematicStarved")
        compare(p.pages.length, 5)
        p.opening = 20
        wait(150)
        verify(p.opening > 0, "nothing plays while the first page is on its way")
        compare(starved.opacity, 0)                 // the loading screen says it already
        river.arrived("c1", 0)
        compare(engine.came, [0])
        engine.laidOut(flow([0])); engine.pageReady(0, panels)
        tryCompare(p, "opening", 0)
        p.go(p.timeline.first[1] - 1)               // the first page is done and the leaf wants to turn
        p.elapsed = p.beat.travel + 380
        tryCompare(p, "starved", true)
        tryVerify(() => starved.opacity === 1, 3000, "it says it is waiting")
        compare(p.current, 0)
        engine.laidOut(flow([0, 1])); engine.pageReady(1, panels)
        compare(p.current, 0)
        engine.laidOut(flow([0, 1, 2])); engine.pageReady(2, panels)
        tryCompare(p, "current", 1, 8000)
        tryCompare(p, "starved", false)
        compare(river.focus, 1)
    }
    QtObject {
        id: web
        readonly property bool liveReading: true
        property var bad: ({})
        property var asked: []
        property int focus: -1
        signal listed(string id)
        signal pageAvailable(string id, int index, string url)
        signal pageUnavailable(string id, int index, string reason)
        function localPages(id) { return id !== "c1" ? [] : [0, 1, 2, 3, 4].map(n => ({ url: "file:///" + n, pending: true, error: bad[n] })) }
        function setFocus(id, page) { if (id === "c1") focus = page }
        function retryPage(id, page) { asked = asked.concat([page]) }
        function lose(page) { bad = { [page]: "download_failed" }; pageUnavailable("c1", page, "gone") }
    }
    Component { id: spyMaker; SignalSpy { signalName: "streamFailed" } }
    function fromTheWeb() {
        engine.came = []; web.bad = {}; web.asked = []; web.focus = -1
        const p = createTemporaryObject(player, test, { stream: web, store: web, nextStreams: true })
        web.listed("c1")
        engine.opened(flow([]))
        return p
    }
    function test_a_chapter_from_the_web_asks_again_for_a_lost_page() {
        const p = fromTheWeb(), failed = createTemporaryObject(spyMaker, test, { target: p })
        compare(web.focus, 0)
        verify(p.nextIsHere, "the next one needs no download either")
        web.pageAvailable("c1", 0, "file:///0")
        compare(engine.came, [0])
        engine.laidOut(flow([0])); engine.pageReady(0, panels)
        p.opening = 20
        tryCompare(p, "opening", 0)
        p.playing = false
        for (let n = 1; n <= 3; ++n) {              // it keeps failing, but nobody is waiting for it yet
            web.lose(4)
            tryCompare(web, "asked", Array(n).fill(4), 5000)
        }
        compare(failed.count, 0)
        compare(web.focus, p.wanted, "and the pages being read still come first")
        web.pageAvailable("c1", 4, "file:///4")
        compare(p.misses, 0)
    }
    function test_a_chapter_from_the_web_ends_when_its_pages_never_come() {
        let p = fromTheWeb(), failed = createTemporaryObject(spyMaker, test, { target: p })
        web.lose(0)                                 // not one page: say so at once
        tryCompare(failed, "count", 1)
        compare(failed.signalArguments[0][0], "gone")
        p = fromTheWeb(); failed = createTemporaryObject(spyMaker, test, { target: p })
        web.pageAvailable("c1", 1, "file:///1")
        web.lose(0); web.lose(0)
        wait(50)
        compare(failed.count, 0)
        web.lose(0)
        tryCompare(failed, "count", 1)
    }
    function test_a_jump_fetches_from_there() {
        const p = streamed()
        engine.laidOut(flow([0])); engine.pageReady(0, panels)
        p.opening = 0
        p.playing = false
        tryCompare(p, "pull", 1)
        p.seek(3)
        compare(river.focus, 3)                     // asked for at once, though the leaf cannot turn yet
        wait(300)
        compare(p.current, 0)
        verify(p.starved)
        engine.laidOut(flow([0, 3, 4]))
        tryCompare(p, "current", 3, 4000)
        compare(p.starved, false)
    }
    function test_a_double_page_that_arrives_moves_the_pairs() {
        const p = streamed()
        engine.laidOut(flow([0, 1, 2])); for (const n of [0, 1, 2]) engine.pageReady(n, panels)
        p.opening = 0
        p.playing = false
        tryCompare(p, "pull", 1)
        p.go(p.timeline.first[2])
        compare(p.spread, 1)
        engine.laidOut(flow([0, 1, 2], 1))
        compare(p.current, 2)
        compare(p.spread, 2)
        compare(p.timeline.beats.length, p.timeline.at.length)
        verify(p.nextIsHere, "the pack holds the next volume")
    }
    readonly property var spreads: [{ src: "", w: 600, start: 0, end: 0, x: 0 }, { src: "", w: 600, start: 1, end: 1, x: 0 },
        { src: "", w: 600, start: 2, end: 3, x: 600 }, { src: "", w: 600, start: 2, end: 3, x: 0 }]
    readonly property var panels: [{ box: [0, 0, 600, 450], lines: [{ words: [[0, 300]], trails: false }] }, { box: [0, 450, 600, 450], lines: [] }]

    // Settings needs a name to save under.
    function initTestCase() { Qt.application.organization = "ColosseumTests"; Qt.application.name = "tst_cinematic_player" }
    function init() { history.last = null; history.kept = ({}); engine.closed = [] }
    function test_vault_handoff_and_resume_keep_the_archive_identity() {
        const host = Qt.createComponent("../../qml/comicreader/VaultComicReader.qml")
        compare(host.status, Component.Ready, host.errorString())
        const props = {archivePath: "loose.cbz", vaultId: "vault:fixture", title: "Loose",
                       pages: files, progress: history, cinematicCore: engine,
                       cinematic: true, leftToRight: false, width: width, height: height}
        history.kept = {resume: {chapterId: props.archivePath, page: 2}}
        const vault = createTemporaryObject(host, test, Object.assign({}, props, {
            from: {id: props.archivePath, page: 3}
        }))
        verify(vault)
        const p = findChild(vault, "vaultCinematicPlayer")
        verify(p)
        compare(engine.focus, 2)
        verify(!engine.leftToRight)
        compare(history.asked, "cinematic:vault:fixture")
        engine.opened(spreads)
        for (let i = 0; i < 4; ++i) engine.pageReady(i, panels)
        p.opening = 0
        p.playing = false
        p.record()
        compare(history.last.kind, "comic")
        compare(history.last.id, "cinematic:vault:fixture")
        compare(history.last.resume.chapterId, "loose.cbz")
        compare(history.last.resume.seriesId, "vault:fixture")
        compare(history.last.resume.leftToRight, false)
        verify(history.last.resume.cinematic)
        p.choosing = true
        vault.requestEscape()
        verify(!p.choosing)
        vault.destroy()
        wait(0)
        verify(createTemporaryObject(host, test, props))
        compare(engine.focus, 1)
    }
    Component {
        id: rendererWindow
        Window { width: 524; height: 930; property bool androidEmulatorGles: false }
    }
    function test_page_filtering_follows_the_active_renderer() {
        const host = createTemporaryObject(rendererWindow, test)
        const p = createTemporaryObject(player, host.contentItem)
        const page = findChild(p, "cinematicPageArt")
        verify(page)
        verify(page.mipmap)
        host.androidEmulatorGles = true
        tryCompare(page, "mipmap", false)
        host.androidEmulatorGles = false
        tryCompare(page, "mipmap", true)
    }
    function start() {
        const p = createTemporaryObject(player, test)
        engine.opened(spreads)
        for (let i = 0; i < 4; ++i) engine.pageReady(i, panels)
        p.opening = 0
        p.playing = false
        return p
    }
    // Pictures on screen: every visible page drawing that has finished loading.
    function drawn(item, found) {
        if (!item.visible) return found
        if (item.source !== undefined && String(item.source).startsWith("data:image") && item.status === Image.Ready
                && !found.includes(String(item.source))) found.push(String(item.source))   // a lit panel shows its page twice
        for (let i = 0; i < item.children.length; ++i) drawn(item.children[i], found)
        return found
    }
    function test_a_turned_page_is_already_drawn() {
        const ink = n => "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='" + (600 + n) + "' height='900'><rect width='600' height='900'/></svg>"
        const p = createTemporaryObject(player, test)
        engine.opened(spreads.map((s, n) => Object.assign({}, s, { src: ink(n) })))
        p.opening = 0
        p.playing = false
        for (const page of [0, 1, 2]) {
            p.go(p.timeline.first[page] )
            tryVerify(() => p.artReady && drawn(p, []).length === (page === 2 ? 2 : 1))
            const last = p.timeline.beats.findIndex(b => b.page === p.sheet.end && b.turn)
            if (last < 0) break
            p.go(last)
            tryVerify(() => p.artReady)
            p.go(last + 1)   // no time to load anything
            compare(drawn(p, []).length, page === 1 ? 2 : 1, "after page " + page)
        }
    }
    function test_a_page_is_not_turned_to_before_it_is_read() {
        const p = createTemporaryObject(player, test)
        engine.opened(spreads)
        for (const i of [0, 1, 2]) engine.pageReady(i, panels)
        p.opening = 0
        p.go(p.timeline.beats.findIndex(b => b.page === 1 && b.turn))
        verify(!p.nextRead, "half of the next spread is still unread")
        wait(1600)
        compare(p.current, 1)
        engine.pageReady(3, panels)
        verify(p.nextRead)
        tryVerify(() => p.current > 1, 3000)
    }

    function test_loading_screen_is_there_from_the_start() {
        const p = createTemporaryObject(player, test), title = findChild(p, "cinematicLoading")
        compare(title.opacity, 1)
        engine.opened(spreads)
        compare(title.opacity, 1)
        p.opening = 0
        tryCompare(title, "visible", false)
    }
    function test_opens_where_the_chapter_was_left() {
        history.kept = { resume: { chapterId: "c1", page: 4, maxSeen: 4 } }
        const p = start()
        compare(p.spread, 2)
        history.kept = { resume: { chapterId: "c1", page: 4, finished: true } }
        compare(start().spread, 0)
        history.kept = { resume: { chapterId: "c2", page: 4 } }
        compare(start().spread, 0)
    }
    // Its own Continue entry: the manga reader's saved place for the series stays as it was.
    function test_keeps_its_own_place() {
        const p = start()
        compare(history.asked, "cinematic:mal:1")
        p.record()
        compare(history.last.id, "cinematic:mal:1")
        compare(history.last.title, "Demon Slayer")
        verify(history.last.resume.cinematic)
        compare(history.last.resume.seriesId, "mal:1")
    }
    function test_steps_by_line() {
        const p = start()
        p.go(0)
        p.step(1); compare(p.beat.key, "0:0:0")
        p.step(1); compare(p.beat.key, "0:1:0")
        p.step(1); compare(p.beat.key, "1:0:0")
        p.step(-1); tryVerify(() => p.beat.key === "0:1:0")
    }
    function test_stepping_back_never_shows_an_empty_page() {
        const ink = n => "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='" + (600 + n) + "' height='900'><rect width='600' height='900'/></svg>"
        const p = createTemporaryObject(player, test)
        engine.opened(spreads.map((s, n) => Object.assign({}, s, { src: ink(n) })))
        for (let i = 0; i < 4; ++i) engine.pageReady(i, panels)
        p.opening = 0
        p.go(p.timeline.beats.findIndex(b => b.key === "2:0:0"))
        tryVerify(() => p.artReady && drawn(p, []).length === 2)
        p.step(-1)
        compare(p.beat.key, "2:0:0")       // stays until the page before is drawn
        p.step(-1)                          // asked twice: two stops back
        for (let i = 0; i < 40 && p.current === 2; ++i) { verify(drawn(p, []).length > 0); wait(16) }
        compare(p.beat.key, "1:0:0")
        verify(drawn(p, []).length > 0)
    }
    function test_stepping_back_does_not_bounce() {
        const p = start(), world = findChild(p, "cinematicWorld")
        p.go(p.timeline.beats.findIndex(b => b.key === "0:1:0"))
        p.elapsed = p.beat.travel + 500
        const low = world.y
        p.step(-1)
        compare(p.beat.key, "0:0:0")
        fuzzyCompare(world.y, low, 1)       // from where it was
        let last = low
        for (let k = 0; k <= 20; ++k) { p.elapsed = p.beat.travel * k / 20; verify(world.y >= last - 1, "only ever towards it"); last = world.y }
        verify(last > low + 100)
        // Hearing the same line again leaves the camera on its panel.
        p.rewound = ""; p.elapsed = p.beat.travel + 1000
        const there = world.y
        p.step(-1)
        compare(p.beat.key, "0:0:0")
        fuzzyCompare(world.y, there, 12)
    }
    function test_stepping_back_slowly_keeps_going_back() {
        const p = start(), last = p.timeline.beats.findIndex(b => b.key === "0:1:0")
        p.go(last)
        const seen = []
        for (let i = 0; i < 3; ++i) { p.elapsed = p.beat.travel + 1500; p.step(-1); seen.push(p.index) }
        compare(seen[0], last)              // first the line again
        verify(seen[1] < last)
        verify(seen[2] < seen[1] || seen[2] === 0)
    }
    function test_the_line_jumps_anywhere() {
        const p = start(), line = findChild(p, "cinematicLine"), peek = findChild(p, "cinematicPeek")
        tryCompare(p, "pull", 1, 3000)
        verify(p.spreads.length > 1)
        const to = p.spreads[p.spreads.length - 1]
        mouseMove(line, line.width / 2, 27)
        mouseMove(line, line.width - 1, 27)
        tryVerify(() => peek.shown)
        compare(findChild(peek, "cinematicPeekNumber").text, String(to + 1))
        mouseClick(line, line.width - 1, 27)
        tryCompare(p, "spread", to, 4000)
        verify(p.paused)
        mouseClick(line, 1, 27)
        tryCompare(p, "spread", 0, 4000)
    }
    function test_the_navigation_buttons() {
        const p = start()
        p.go(p.timeline.beats.findIndex(b => b.key === "0:1:0"))
        tryCompare(p, "pull", 1, 3000)
        const back = findChild(p, "cinematicRewind")
        mouseClick(back, 27, 27)
        compare(p.beat.key, "0:0:0")
        verify(p.playing)
        p.playing = false
        tryCompare(p, "pull", 1, 3000)
        next.target = p; next.clear()
        mouseClick(findChild(p, "cinematicNext"), 27, 27)
        compare(next.count, 1)
        compare(next.signalArguments[0][0], "c2")
    }
    function test_the_mouse_shows_when_moved() {
        const p = start(), pointer = findChild(p, "cinematicPointer")
        p.playing = true
        tryVerify(() => !p.paused, 3000)
        mouseMove(p, 300, 300)
        mouseMove(p, 340, 320)
        compare(pointer.cursorShape, Qt.ArrowCursor)
        tryVerify(() => pointer.cursorShape === Qt.BlankCursor, 4000)
        mouseMove(p, 400, 340)
        compare(pointer.cursorShape, Qt.ArrowCursor)
    }
    function test_next_chapter_saves_the_old_one_under_its_own_name() {
        const p = start(), ticket = engine.ticket
        p.go(p.timeline.first[1])
        p.chapterLabel = "Chapter 2"
        p.chapterId = "c2"
        compare(history.last.resume.chapterId, "c1")
        compare(history.last.sub, "Chapter 1")
        compare(history.last.resume.page, 2)
        compare(engine.closed, [ticket])
        compare(engine.ticket, ticket + 1)
        verify(!p.loaded)
    }
    function test_end_rolls_into_the_next_chapter() {
        const p = start()
        next.target = p; next.clear()
        p.go(p.timeline.beats.length - 1)
        p.advance()
        verify(p.ended)
        verify(history.last.resume.finished)
        p.ending = 20
        tryCompare(next, "count", 1)
        compare(next.signalArguments[0][0], "c2")
    }
    function choice(p, name) { const b = findChild(p, "cinematic" + name); verify(b, name); return b }
    function test_effects_are_picked_and_kept() {
        const p = start()
        compare(p.motions.length, 6)
        compare(p.motion, "Blank", "the default")
        for (const motion of p.motions) { choice(p, "Motion" + motion).triggered(); compare(p.motion, motion) }
        for (const [name, key] of [["Bubbles", "bubbles"], ["Drift", "drift"], ["PageTurn", "pageTurn"], ["Shake", "shake"]]) {
            verify(p[key])
            choice(p, name).triggered()
            verify(!p[key])
        }
        p.motion = "Voice"
        wait(700)   // Settings writes on a short delay
        const again = start()
        compare(again.motion, "Voice")
        verify(!again.bubbles && !again.drift && !again.pageTurn && !again.shake)
        again.motion = "Blank"; again.bubbles = again.drift = again.pageTurn = again.shake = true
        wait(700)
    }
    function settled(p) { tryVerify(() => p.pull === 1, 3000) }
    function test_nothing_on_screen_while_playing() {
        const p = start(), back = findChild(p, "cinematicBack")
        settled(p)
        tryVerify(() => back.visible)
        p.playing = true
        tryVerify(() => !back.visible)
        tryVerify(() => !findChild(p, "cinematicBook").parent.visible)
        mouseClick(p, 640, 360)
        verify(!p.playing)
        tryVerify(() => back.visible)
    }
    function test_a_clicked_panel_plays_from_there() {
        const p = start()
        settled(p)
        const book = findChild(p, "cinematicBook")
        mouseMove(book, 300, 700)
        compare(p.resting, -1)
        mouseClick(book, 300, 700)
        verify(p.playing)
        compare(p.beat.key, "0:1:0")
        const at = p.elapsed
        wait(200)
        compare(p.elapsed, at, "the clock waits for the camera")
        tryVerify(() => p.elapsed > at, 3000)
    }
    function test_glass_does_not_press_play() {
        const p = start()
        p.rate = 1                          // remembered from one player to the next
        settled(p)
        wait(500)
        mouseClick(findChild(p, "cinematicSpeed"))
        compare(p.rate, 1.25)
        verify(!p.playing)
        mouseClick(findChild(p, "cinematicEffects"))
        verify(p.choosing && !p.playing)
        wait(500)
        mouseClick(findChild(p, "cinematicEffectsPanel"), 93, 4)   // its bare rim
        verify(p.choosing && !p.playing)
        mouseClick(p, 20, 400)   // beside the book: only puts the effects away
        verify(!p.choosing && !p.playing)
        mouseClick(p, 20, 400)
        verify(p.playing)
    }
    function test_symbols_say_their_name() {
        const p = start(), tip = findChild(p, "cinematicTip")
        settled(p)
        p.choosing = true
        wait(500)
        for (const [name, says] of [["MotionMagnetic", "Magnetic"], ["Motion", "Still"], ["PageTurn", "Turning pages"], ["Speed", "Reading speed"], ["Back", "Back"]]) {
            const b = findChild(p, "cinematic" + name)
            mouseMove(b, 27, 27)
            tryCompare(tip, "opacity", 1, 2000)
            compare(tip.last.tip, says)
            const at = tip.mapToItem(p, 0, 0), spot = b.mapToItem(p, 0, 0)
            verify(at.x >= 0 && at.y >= 0 && at.x + tip.width <= p.width && at.y + tip.height <= p.height, name)
            verify(at.x + tip.width <= spot.x || at.y >= spot.y + b.height, name + " is not covered")
        }
        mouseMove(p, 640, 360)
        tryCompare(tip, "visible", false)
    }
    function test_pages_turn_while_paused() {
        const p = start(), book = findChild(p, "cinematicBook")
        settled(p)
        p.turn(-1)
        compare(p.flipTo, -1, "nothing before the first page")
        mouseClick(book, 10, 400)
        tryCompare(p, "spread", 1, 3000)
        compare(p.beat.key, "1:0:0")
        verify(!p.playing)
        p.forceActiveFocus()
        keyClick(Qt.Key_Left)
        tryCompare(p, "spread", 2, 3000)
        verify(!p.turnable(1))
        mouseClick(book, book.width - 10, 400)
        tryCompare(p, "spread", 1, 3000)
        p.pageTurn = false
        mouseWheel(p, 640, 360, 0, 120)
        tryCompare(p, "spread", 0, 3000)
        p.pageTurn = true
    }
    function test_comics_read_left_to_right() {
        const p = createTemporaryObject(player, test, { entryKind: "comic" })
        verify(engine.leftToRight, "the engine is told")
        engine.opened(spreads.map((s, n) => Object.assign({}, s, { x: n === 3 ? 600 : 0 })))
        for (let i = 0; i < 4; ++i) engine.pageReady(i, panels)
        p.opening = 0
        p.playing = false
        const book = findChild(p, "cinematicBook")
        settled(p)
        mouseClick(book, book.width - 10, 400)
        tryCompare(p, "spread", 1, 3000)
        p.forceActiveFocus()
        keyClick(Qt.Key_Right)
        tryCompare(p, "spread", 2, 3000)
        verify(p.spots[0].page === 2 && p.spots[0].x < p.spots[p.spots.length - 1].x, "the first page is on the left")
        mouseClick(book, 10, 400)
        tryCompare(p, "spread", 1, 3000)
        keyClick(Qt.Key_Left)
        tryCompare(p, "spread", 0, 3000)
        start()
        verify(!engine.leftToRight, "manga is not")
    }
    function test_pausing_mid_turn_lets_the_leaf_land() {
        const p = start()
        const at = p.timeline.beats.findIndex(b => b.turn)
        p.go(at)
        p.playing = true
        tryCompare(p, "pull", 0, 3000)
        p.elapsed = p.beat.travel + 800
        p.toggle()
        verify(p.playing && p.halting)
        tryVerify(() => !p.playing, 3000)
        compare(p.index, at + 1)
    }
    function test_effects_play_on_the_nearest_speech() {
        const p = createTemporaryObject(player, test)
        const cut = y => ({ box: [100, y, 200, 100], words: [[20, 20, 60, 20]], paper: "", ink: "" })
        const talk = [0, 450].map(y => ({ box: [0, y, 600, 450], lines: [{ words: [[0, 300]], trails: false, cut: cut(y + 100) }] }))
        engine.opened(spreads)
        engine.pageReady(0, talk)
        p.opening = 0; p.playing = false
        p.go(p.timeline.beats.findIndex(b => b.key === "0:1:0"))
        settled(p)
        compare(p.sample, null)
        p.choosing = true
        compare(p.sample.key, "0:1:0")
        tryVerify(() => p.sampled > 0)
        compare(p.elapsed, 0, "the story itself stays put")
        p.playing = true
        verify(!p.choosing && p.sample === null)
    }
    // Turning pages keeps the place without waking the rest of the app; leaving tells it once.
    function test_saves_quietly_while_reading() {
        const p = start()
        const before = history.told
        p.go(p.timeline.first[1])
        tryVerify(() => history.last && history.last.resume.page === 2, 3000)
        compare(history.told, before)
        p.destroy()
        tryCompare(history, "told", before + 1)
    }
    function test_bubbles_wait_empty() {
        const p = createTemporaryObject(player, test)
        const cut = y => ({ box: [100, y, 200, 100], words: [[20, 20, 60, 20]], paper: "", ink: "", bubble: true })
        engine.opened(spreads)
        engine.pageReady(0, [{ box: [0, 0, 600, 900], lines: [100, 300, 500].map(y => ({ words: [[0, 300]], trails: false, cut: cut(y) })) }])
        p.opening = 0; p.playing = true
        const empty = () => { let n = 0; const look = i => { if (!i.visible) return; if (i.objectName === "cinematicHush") ++n; for (const c of i.children) look(c) }; look(p); return n }
        p.go(0); tryCompare(p, "pull", 0, 3000)
        const at = p.timeline.beats.findIndex(b => b.key === "0:0:0")
        p.go(at); compare(empty(), 3)
        p.go(at + 1); compare(empty(), 2)
        p.go(at + 2); compare(empty(), 1)
        p.go(at); compare(empty(), 3, "going back empties them again")
        p.playing = false
        tryVerify(() => empty() === 0, 3000, "a paused page can be read")
    }
    function test_keyboard() {
        const p = start()
        p.forceActiveFocus()
        keyClick(Qt.Key_Space); verify(p.playing)
        keyClick(Qt.Key_Space); verify(!p.playing)
    }
}
