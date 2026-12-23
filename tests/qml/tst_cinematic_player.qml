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
        property int ticket: 0
        property var closed: []
        property int focus: -1
        signal opened(var pages)
        signal pageReady(int page, var panels)
        function open(pages, at) { focus = at; return ++ticket }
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
        function record(entry) { last = entry }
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
    readonly property var spreads: [{ src: "", w: 600, start: 0, end: 0, x: 0 }, { src: "", w: 600, start: 1, end: 1, x: 0 },
        { src: "", w: 600, start: 2, end: 3, x: 600 }, { src: "", w: 600, start: 2, end: 3, x: 0 }]
    readonly property var panels: [{ box: [0, 0, 600, 450], lines: [{ words: [[0, 300]], trails: false }] }, { box: [0, 450, 600, 450], lines: [] }]

    // Settings needs a name to save under.
    function initTestCase() { Qt.application.organization = "ColosseumTests"; Qt.application.name = "tst_cinematic_player" }
    function init() { history.last = null; history.kept = ({}); engine.closed = [] }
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
        if (item.source !== undefined && String(item.source).startsWith("data:image") && item.status === Image.Ready) found.push(String(item.source))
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
        p.step(-1); compare(p.beat.key, "0:1:0")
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
        p.seek(p.timeline.total - 1)
        p.advance()
        verify(p.ended)
        verify(history.last.resume.finished)
        p.ending = 20
        tryCompare(next, "count", 1)
        compare(next.signalArguments[0][0], "c2")
    }
    function test_word_motion_steps_through_all_and_is_kept() {
        const p = start(), button = findChild(p, "cinematicMotion"), seen = []
        for (const motion of p.motions) { p.motion = motion; verify(findChild(p, "cinematicMotion").kind.length > 0) }
        compare(p.motion, "")
        for (let i = 0; i < 8; ++i) { button.triggered(); seen.push(p.motion) }
        compare(seen, ["Ink", "Breathe", "Ripple", "Typewriter", "Underline", "Focus", "Magnetic", ""])
        p.motion = "Focus"
        wait(700)   // Settings writes on a short delay
        compare(start().motion, "Focus")
        p.motion = "Magnetic"
        wait(700)
    }
    function test_keyboard() {
        const p = start()
        p.forceActiveFocus()
        keyClick(Qt.Key_Space); verify(p.playing)
        keyClick(Qt.Key_Space); verify(!p.playing)
    }
}
