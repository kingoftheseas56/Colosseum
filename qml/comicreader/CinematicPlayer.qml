// Cinematic Reading: a chapter that plays itself, panel by panel, like a film.
//
// While it plays there is nothing on screen but the art. Pausing pulls back to the whole spread: click a
// panel to play from it, an outer edge to turn the page; the few controls are glass, beside the paper.
// CinematicReader (C++) lays out the spreads and finds the panels and speech; CinematicTimeline.js turns
// that into timed stops; this file draws them and is the only thing that moves the clock.
// Approved mock: 2026-12-24, "Cinematic Reading, glass pause".
import QtCore
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import ".." as House
import "CinematicTimeline.js" as Timeline
import "ComicReaderState.js" as ComicReaderState

FocusScope {
    id: root
    objectName: "cinematicPlayer"

    property var core: (typeof CinematicReader !== "undefined") ? CinematicReader : null
    property var store: null                    // hands back a chapter's local pages
    property var stream: null                   // the store too, when its pages are still arriving
    property bool nextStreams: false            // the next entry can start without being on this device
    property var progress: null
    property string seriesTitle: ""
    property string seriesId: ""
    property string seriesPage: ""              // the page that can stream it, when seriesId does not name it
    property string seriesCover: ""
    property url volumeCover: seriesCover        // the volume being read, on the loading screen
    property string entryKind: "manga"          // "manga" chapters | "tankoban" volumes | "comic" issues
    property bool leftToRight: entryKind === "comic"
    readonly property int onward: leftToRight ? 1 : -1   // the way the pages run on: 1 is to the right
    property var chapters: []                   // newest first, as the manga reader takes them
    property string chapterId: ""
    property var from: null                     // { id, page }: the reader's place, when it sent us here
    property string chapterLabel: ""            // as Continue shows it
    property string chapterHeading: chapterLabel   // the loading screen: "Chapter 5"
    property string chapterTitle: ""

    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal nextRequested(string entryId)
    signal streamFailed(string reason)

    // ---- the chapter ----
    property var pages: []
    property var analysed: ({})
    property var timeline: ({ beats: [], at: [], first: [], total: 0 })
    readonly property bool loaded: timeline.beats.length > 0
    property int index: 0
    property real elapsed: 0
    property bool playing: true
    property real rate: 1
    // How a line is performed as it is read, or "" to leave the lettering still.
    readonly property var motions: ["Blank", "Voice", "Brush", "Breath", "Magnetic", ""]
    property string motion: "Blank"
    property bool bubbles: true                 // speech rises off the page
    property bool drift: true                   // the camera keeps closing in on a held panel
    property bool pageTurn: true                // the leaf turns between spreads
    property bool shake: true                   // a big drawn sound shakes the camera
    Settings {
        category: "cinematicReading"
        property alias lettering: root.motion
        property alias bubbles: root.bubbles
        property alias drift: root.drift
        property alias pageTurn: root.pageTurn
        property alias shake: root.shake
        property alias speed: root.rate
    }
    property real opening: 1800                 // ms of loading screen left
    property real ending: -1                    // ms until the next chapter; -1 while reading
    property int maxSeen: 0
    readonly property var beat: timeline.beats[index] || null
    readonly property int current: beat ? beat.page : 0
    readonly property var sheet: beat && pages[current] || null
    readonly property int spread: sheet ? sheet.start : 0
    readonly property bool ended: ending >= 0
    // ---- paused: the whole spread, and the glass ----
    readonly property bool paused: opening <= 0 && loaded && (!playing || ended)
    property real pull: paused ? 1 : 0          // how far the camera has pulled back
    Behavior on pull { NumberAnimation { duration: 680; easing.type: Easing.InOutCubic } }
    property bool choosing: false               // the effects are open
    onPausedChanged: if (!paused) choosing = false
    property bool halting: false                // paused while a leaf was in the air: it lands first
    // Everything glass is drawn once behind the loading screen: preparing it at the first pause drops frames.
    readonly property bool warming: opening > 900
    readonly property var spots: paused && sheet ? Timeline.spots(timeline, pages, spread) : []
    readonly property int resting: {            // the panel it was left on
        let at = -1
        for (let i = 0; i < spots.length && spots[i].at <= index; ++i) at = i
        return at
    }
    readonly property bool waiting: !!beat && beat.waiting === true
    readonly property var nextEntry: ComicReaderState.nextEntry(chapters, ComicReaderState.entryIndex(chapters, chapterId))
    readonly property bool nextIsHere: {
        if (!nextEntry || !store) return false
        if (nextStreams) return true
        if (stream) return stream.holds(String(nextEntry.number))
        const local = store.localPages(String(nextEntry.id))
        return !!local && local.length > 0
    }

    Component.onCompleted: { load(); forceActiveFocus() }
    Component.onDestruction: { record(); if (core && held) core.close(held.ticket) }
    onChapterIdChanged: if (held) { record(); load() }
    // What is being read, kept here because the page may already name the next chapter as this one leaves.
    property var held: null

    function load() {
        if (core && held) core.close(held.ticket)
        // Order matters: stops point at pages, so they go first here and arrive last in onOpened.
        timeline = Timeline.build([], {})
        index = 0
        pages = []
        analysed = ({})
        elapsed = 0
        ending = -1
        opening = 1800
        playing = true
        halting = false
        flight.stop()
        flipTo = -1
        maxSeen = 0
        const local = store && chapterId.length ? (store.localPages(chapterId) || []) : []
        // Pick up where this chapter was left in this player. A finished chapter starts over.
        const saved = progress && seriesId.length ? ((progress.get(entryKind, progressId) || {}).resume || {}) : {}
        const here = String(saved.chapterId || "") === chapterId && saved.finished !== true
        const page = from?.id === chapterId ? from.page : here ? Number(saved.page) || 1 : 1
        startPage = Timeline.clamp(page - 1, 0, Math.max(0, local.length - 1))
        if (here) maxSeen = Number(saved.maxSeen) || 0
        const entry = chapters[ComicReaderState.entryIndex(chapters, chapterId)]
        held = {
            ticket: core && local.length ? core.open(local, startPage, leftToRight) : -1,
            chapterId: chapterId, label: chapterLabel, kind: entryKind,
            number: entry && /^[0-9]+(?:\.[0-9]+)?$/.test(String(entry.number)) ? String(entry.number) : ""
        }
        misses = 0
        fed = false
        fetchFrom(startPage)
    }
    // A volume's torrent plays one book at a time; the web store wants to hear which chapter.
    function fetchFrom(page) {
        if (stream?.liveReading) stream.setFocus(chapterId, page)
        else if (stream) stream.setFocus(page)
    }
    property int startPage: 0
    // Pages still on their way are fetched from the one asked for on.
    readonly property int wanted: flipTo >= 0 ? flipTo : awaited ? awaited.page : current
    onWantedChanged: if (loaded) fetchFrom(wanted)
    // The web store stops at a page it could not get. It is asked again while there is still something to
    // watch; the show ends only when it is waiting for pages that keep failing.
    property bool fed: false
    property int misses: 0                      // in a row
    Timer {
        id: askAgain
        property int page: -1
        interval: 3000
        onTriggered: {
            if (!root.stream?.localPages(root.chapterId)[page]?.error) return
            root.stream.retryPage(root.chapterId, page)
            root.fetchFrom(root.loaded ? root.wanted : root.startPage)
        }
    }
    Connections {
        target: root.stream
        ignoreUnknownSignals: true
        function onListed(id) { if (id === root.chapterId) root.load() }
        function onArrived(id, page) { if (id === root.chapterId && root.core) root.core.arrived(page) }
        function onPageAvailable(id, page) {
            root.fed = true
            root.misses = 0
            onArrived(id, page)
        }
        function onPageUnavailable(id, page, reason) {
            if (id !== root.chapterId) return
            if (page < 0 || !root.fed || (++root.misses > 2 && (root.starved || root.opening > 0))) {
                Qt.callLater(root.streamFailed, reason)
                return
            }
            askAgain.page = page
            askAgain.restart()
        }
    }
    // Its own Continue entry beside the manga reader's, as Read Along keeps one beside the book's.
    readonly property string progressId: "cinematic:" + seriesId

    Connections {
        target: root.core
        function onOpened(pages) {
            root.pages = pages
            root.timeline = Timeline.build(pages, root.analysed)
            root.index = root.timeline.first[pages[root.startPage].start]
            root.core.setFocus(root.current)
        }
        // A page arrived. The pairs around a double page move, and what is on screen with them.
        function onLaidOut(pages) {
            const held = root.beat, was = root.spread
            root.pages = pages
            const fresh = Timeline.build(pages, root.analysed, root.timeline), at = Timeline.relocate(fresh, held)
            if (fresh.beats[at].key !== held.key) root.elapsed = 0
            root.timeline = fresh
            root.index = at
            if (root.spread !== was) root.leap = null
            if (root.flipTo >= 0 && !root.flipping) root.flipTo = pages[root.flipTo].start === root.spread ? -1 : pages[root.flipTo].start
        }
        function onPageReady(page, panels) {
            const known = Object.assign({}, root.analysed)
            known[page] = panels
            root.analysed = known
            const fresh = Timeline.build(root.pages, known, root.timeline)
            const held = root.beat, at = Timeline.relocate(fresh, held)
            if (fresh.beats[at].key !== held.key) root.elapsed = 0
            root.timeline = fresh
            root.index = at
        }
    }

    onCurrentChanged: {
        if (!loaded) return
        if (core) core.setFocus(current)
        saveSoon.restart()
    }
    // A page counts as read once its last stop has been left behind.
    function seen(page) { maxSeen = Math.max(maxSeen, page + 1) }
    // While it plays the place is kept quietly: telling the app rebuilds every Continue tile, which
    // stopped the camera for a fifth of a second on each page. Leaving tells it.
    Timer { id: saveSoon; interval: 600; onTriggered: root.record(true) }
    function record(quietly) {
        saveSoon.stop()
        if (!progress || !held || !loaded || !seriesId.length || opening > 0) return
        const entry = ComicReaderState.progressPayload({
            seriesId: progressId, kind: held.kind, seriesTitle: seriesTitle,
            // A chapter opened before its list arrived learns its name later.
            label: held.chapterId === chapterId ? chapterLabel : held.label,
            cover: seriesCover, page: current + 1, max: pages.length, chapterId: held.chapterId,
            style: "double_page", maxSeen: Math.max(maxSeen, current + 1 < pages.length ? current + 1 : 0),
            chapterNumber: held.number
        })
        entry.resume.cinematic = true
        entry.resume.seriesId = seriesId
        entry.resume.leftToRight = leftToRight
        if (seriesPage.length) entry.resume.seriesPage = seriesPage
        if (quietly) progress.recordSilent(entry)
        else progress.record(entry)
    }

    // ---- the clock ----
    readonly property bool artReady: stage.leaves.ready && (!beat || !beat.turn || stage.upcoming.ready)
    // A page nobody has read yet would show every word before it is spoken, so it is not turned to.
    readonly property bool nextRead: {
        if (!beat || !beat.turn) return true
        const first = sheet.end + 1
        return analysed[first] !== undefined && analysed[pages[first].end] !== undefined
    }
    FrameAnimation {
        running: root.visible && root.Window.visibility !== Window.Minimized
        onTriggered: {
            const d = Math.min(100, frameTime * 1000)
            if (root.sample) {
                const words = root.sample.line.words
                root.sampled = (root.sampled + d * root.rate) % (words[words.length - 1][1] + 1200)
            }
            if (root.opening > 0) {
                // The loading screen covers the first page's analysis: it stays until there is something to play.
                if (root.opening > d) root.opening -= d
                else if (root.loaded && root.artReady && root.analysed[root.current] !== undefined) root.opening = 0
            } else if (root.ended) {
                if (!root.nextIsHere || root.ending === 0) return   // ask once
                root.ending = Math.max(0, root.ending - d)
                if (root.ending === 0) root.playNext()
            } else if (root.playing && root.loaded && root.artReady && !root.waiting && !root.awaited && root.pull === 0) {
                const on = root.elapsed + d * root.rate
                root.elapsed = root.nextRead ? on : Math.min(on, root.beat.travel + 400)   // just before the leaf lifts
                // Without the turning leaf there is nothing to wait for: rest on the spread, then cut.
                if (root.elapsed >= (root.beat.turn && !root.pageTurn ? root.beat.travel + 700 : root.beat.duration)) root.advance()
            }
        }
    }
    function advance() {
        leap = null
        const was = beat, last = index === timeline.beats.length - 1
        if (last || timeline.beats[index + 1].page !== was.page) seen(was.page)
        if (last) {
            elapsed = was.duration
            record()
            if (nextEntry) ending = 8000
            else playing = false
        } else {
            elapsed = Math.max(0, elapsed - was.duration)
            index++
        }
        if (halting) { halting = false; playing = false }
    }
    function go(at) {
        leap = null
        index = Timeline.clamp(at, 0, timeline.beats.length - 1)
        awaited = null                          // only now: until it is turned to, this keeps its page drawn
        elapsed = 0
    }
    function toggle() {
        if (opening > 0 || !loaded) return
        if (flipTo >= 0) land()
        if (ended) { ending = -1; playing = false; return }
        if (playing && beat.turn && stage.turned > 0) { halting = !halting; return }
        if (!playing && index === timeline.beats.length - 1 && elapsed >= beat.duration) go(0)
        playing = !playing
    }
    // One line of speech, or one silent panel, at a time.
    // The stop last gone back to: asking again there goes further back, however long after.
    property string rewound: ""
    function step(by) {
        if (opening > 0 || ended || !loaded) return
        // Asked again while a page is still being fetched: from there.
        let k = awaited ? Timeline.relocate(timeline, awaited) : by < 0 && rewound !== beat.key && elapsed > beat.travel + 900 ? index + 1 : index
        do k += by
        while (timeline.beats[k] && timeline.beats[k].whole && !timeline.beats[k].waiting && timeline.beats[k + by])
        awaited = timeline.beats[Timeline.clamp(k, 0, timeline.beats.length - 1)]
        rewound = by < 0 ? awaited.key : ""
        if (reachable) jump()
    }
    // A step moves the camera from wherever it is, or from the whole of a spread it had to open.
    property var leap: null                     // { beat, view } the camera left, until it has arrived
    property var awaited: null                  // the stop asked for, while its page is fetched
    readonly property bool reachable: {
        if (!awaited) return false
        const to = pages[awaited.page].start
        return to === spread || (flipTo < 0 && stage.upcoming.first === to && stage.upcoming.ready)
    }
    onReachableChanged: if (reachable) Qt.callLater(jump)
    function jump() {
        if (!reachable) return
        const at = Timeline.relocate(timeline, awaited), to = pages[awaited.page].start, left = beat, view = stage.framed
        const open = timeline.beats[timeline.first[to]], stay = to === spread
        go(at)
        leap = stay ? { beat: left, view: view } : { beat: open, view: Timeline.camera(pages, open, 0, stage.width, stage.height, !drift) }
        if (stay && left.panel === beat.panel) elapsed = beat.travel   // already there
    }
    // Settled on its panel with the speech about to start, so the pull-in lands where the reading begins.
    function rest(at) { go(at); elapsed = beat.travel; ending = -1 }
    function playFrom(spot) {
        if (!paused || flipTo >= 0 || !spot) return
        rest(spot.at)
        playing = true
    }

    // ---- turning pages while paused, as in a book ----
    property int flipTo: -1                     // the spread being turned to
    property real flown: 0
    readonly property bool flipping: flipTo >= 0 && pull === 1 && stage.upcoming.first === flipTo && stage.upcoming.ready
    onFlippingChanged: if (flipping) { if (pageTurn) flight.start(); else Qt.callLater(land) }
    NumberAnimation {
        id: flight
        target: root; property: "flown"
        from: 0; to: 1; duration: 850; easing.type: Easing.InOutSine
        onFinished: root.land()
    }
    function turnable(by) { return !!sheet && (by > 0 ? sheet.end + 1 < pages.length : sheet.start > 0) }
    function turn(by) {
        if (!paused || flipTo >= 0 || !turnable(by)) return
        if (ended) { ending = -1; playing = false }
        flown = 0
        flipTo = by > 0 ? sheet.end + 1 : pages[spread - 1].start
    }
    // The first page of every spread, along which the navigation line runs.
    readonly property var spreads: pages.map((p, n) => p.start === n ? n : -1).filter(n => n >= 0)
    function seek(first) {
        if (!paused || flipTo >= 0 || first === spread || !pages[first]) return
        if (ended) { ending = -1; playing = false }
        flown = 0
        flipTo = first
    }
    function rewind() {
        if (!paused || flipTo >= 0) return
        step(-1)
        playing = true
    }
    function land() {
        const to = flipTo
        if (to < 0) return
        flight.stop()
        flipTo = -1
        flown = 0
        rest(Timeline.spots(timeline, pages, to)[0].at)
    }

    // ---- the effects, shown on the page itself: the nearest speech plays over and over ----
    readonly property var sample: {
        let best = null, far = Infinity
        if (choosing && pull === 1 && flipTo < 0) for (const b of world.speeches) {
            const away = Math.abs(timeline.beats.indexOf(b) - index)
            if (b.line.words.length && away < far) { far = away; best = b }
        }
        return best
    }
    property real sampled: 0
    onSampleChanged: sampled = 0
    onMotionChanged: sampled = 0
    function playNext() { if (nextEntry) nextRequested(String(nextEntry.id)) }
    function leave() { backRequested() }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_MediaTogglePlayPause) { if (!event.isAutoRepeat) toggle() }
        // Paused, the arrows turn the leaf the way it lies: manga reads to the left.
        else if (event.key === Qt.Key_Right) { if (paused) turn(onward); else step(1) }
        else if (event.key === Qt.Key_Left) { if (paused) turn(-onward); else step(-1) }
        else if (event.key === Qt.Key_F11 || event.key === Qt.Key_F) fullscreenRequested()
        else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) { if (choosing) choosing = false; else leave() }
        else return
        event.accepted = true
    }

    // Moving the mouse shows it; left alone while the show plays, it goes.
    HoverHandler {
        id: pointer
        objectName: "cinematicPointer"
        property point at
        cursorShape: root.paused || root.opening > 0 || mouseRest.running ? Qt.ArrowCursor : Qt.BlankCursor
        // The scene moving under a still mouse also reports a point.
        onPointChanged: if (point.position !== at) { at = point.position; mouseRest.restart() }
    }
    Timer { id: mouseRest; interval: 2000; running: true }
    WheelHandler {
        enabled: root.paused
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.turn(event.angleDelta.y < 0 ? 1 : -1)
    }

    // ---- the picture ----
    component PageArt: Image {
        objectName: "cinematicPageArt"
        property int at: -1
        asynchronous: true
        // The Android emulator's GLES translator can return blank mip levels
        // when pulling back from a panel. Keep normal filtering on devices.
        mipmap: root.Window.window?.androidEmulatorGles !== true
        readonly property var page: root.pages[at] || null
        width: page ? page.w : 0
        height: 900
        x: page ? Timeline.pageX(root.pages, at) : 0
        source: page ? page.src : ""
        readonly property bool here: !page || (page.pending !== true && (String(page.src) === "" || status === Image.Ready || status === Image.Error))
    }
    component SpreadArt: Item {
        id: art
        property int first: -1
        readonly property var lead: first >= 0 && first < root.pages.length ? root.pages[first] : null
        readonly property int last: lead ? lead.end : -1
        readonly property real sheetWidth: lead ? Timeline.sheetWidth(lead, root.pages) : 1200
        readonly property real bookWidth: lead ? Timeline.spreadWidth(lead, root.pages) : 1200
        readonly property bool ready: !lead || (one.here && two.here)
        width: sheetWidth
        height: 900
        PageArt { id: one; at: art.lead ? art.first : -1 }
        PageArt { id: two; at: art.last > art.first ? art.last : -1 }
        // A bubble is empty until somebody speaks it, on the leaf still turning in as well. A paused page
        // is there to be read, so it shows everything.
        readonly property var lines: lead ? Timeline.speeches(root.timeline, root.pages, first) : []
        readonly property var unsaid: lead && !root.sample ? Timeline.unsaid(root.timeline, root.pages, first, root.index) : []
        Repeater {
            model: art.lines.length
            Image {
                objectName: "cinematicHush"
                required property int index
                readonly property var b: art.lines[index] || null
                readonly property var cut: b ? b.line.cut : null
                asynchronous: true
                mipmap: true
                source: cut ? cut.paper : ""
                x: cut ? Timeline.pageX(root.pages, b.page) + cut.box[0] : 0
                y: cut ? cut.box[1] : 0
                width: cut ? cut.box[2] : 0; height: cut ? cut.box[3] : 0
                opacity: 1 - root.pull
                visible: !!art.unsaid[index] && opacity > 0
            }
        }
    }

    // The glass looks through to all of this, so it is one item.
    Item {
    id: scene
    anchors.fill: parent

    // A paused spread lies on its own colours.
    Item {
        anchors.fill: parent
        visible: root.pull > 0 || root.warming
        layer.enabled: visible
        layer.textureSize: Qt.size(160, 90)
        layer.smooth: true
        Image { id: jacket; source: root.volumeCover; sourceSize: Qt.size(16, 24); asynchronous: true; visible: false }
        ShaderEffectSource {
            id: colours
            visible: false
            sourceItem: stage.leaves
            sourceRect: Qt.rect((stage.leaves.sheetWidth - stage.leaves.bookWidth) / 2, 0, stage.leaves.bookWidth, 900)
            textureSize: Qt.size(16, 12)
        }
        ShaderEffect {
            anchors.fill: parent
            property var art: colours
            property var cover: jacket
            property real covered: jacket.status === Image.Ready ? 1 : 0
            fragmentShader: "../shaders/cinematic-wash.frag.qsb"
        }
    }

    Item {
        id: stage
        anchors.fill: parent
        layer.enabled: true
        layer.effect: ShaderEffect {
            property size size: Qt.size(stage.width, stage.height)
            property vector3d camera: Qt.vector3d(world.x, world.y, world.scale)
            fragmentShader: "../shaders/cinematic-paper.frag.qsb"
        }

        readonly property var target: root.sheet ? Timeline.camera(root.pages, root.beat, root.elapsed, width, height, !root.drift) : [600, 450, height / 900]
        readonly property var previous: {
            if (root.leap) return root.leap.beat
            const b = root.index > 0 ? root.timeline.beats[root.index - 1] : null
            return b && root.sheet && root.pages[b.page].start === root.spread ? b : null
        }
        readonly property var from: root.leap ? root.leap.view : previous ? Timeline.camera(root.pages, previous, previous.duration, width, height, !root.drift) : null
        readonly property real mix: root.beat && root.beat.travel ? Timeline.settle(Math.min(1, root.elapsed / root.beat.travel)) : 1
        readonly property var framed: {
            const v = from && mix < 1 ? Timeline.path(from, target).at(mix) : target
            return [v[0], v[1], Math.max(fit, v[2])]   // never far enough back to uncover the paper's edge
        }
        // Paused, the book lies on the wash with room beside it for the glass.
        readonly property var laid: [sheetWidth / 2, 450, Math.min(.8 * height / 900, (width - 212) / leaves.bookWidth)]
        readonly property real hoist: -.036 * height * root.pull      // and a little up, off the navigation
        readonly property var view: root.pull > 0 ? Timeline.path(framed, laid).at(root.pull) : framed
        property SpreadArt leaves: sheetA
        readonly property SpreadArt upcoming: leaves === sheetA ? sheetB : sheetA
        // Both at once: told of the next spread first, the waiting one would drop what it just loaded.
        readonly property var seats: {
            const s = root.sheet, next = !s ? -1 : root.flipTo >= 0 ? root.flipTo
                : root.awaited && root.pages[root.awaited.page].start !== s.start ? root.pages[root.awaited.page].start : s.end + 1
            return [s ? s.start : -1, next < root.pages.length ? next : -1]
        }
        onSeatsChanged: {
            if (seats[0] >= 0 && upcoming.first === seats[0]) leaves = upcoming
            leaves.first = seats[0]
            upcoming.first = seats[1]
        }
        readonly property real sheetWidth: leaves.sheetWidth
        readonly property real fit: Math.min(width / sheetWidth, height / 900)
        readonly property var blow: Timeline.blow(root.shake && root.pull === 0 ? root.beat : null, root.elapsed)
        readonly property real zoom: view[2] * blow.scale
        readonly property bool backwards: root.flipTo >= 0 && root.flipTo < root.spread   // the same turn, undone
        readonly property real turned: root.flipTo >= 0 ? (!root.flipping ? 0 : backwards ? 1 - root.flown : root.flown)
            : root.beat && root.beat.turn && root.pageTurn && root.pull === 0
            ? .5 - .5 * Math.cos(Math.PI * Timeline.clamp((root.elapsed - root.beat.travel - 400) / 950, 0, 1)) : 0

        Rectangle { anchors.fill: parent; color: "white"; opacity: 1 - root.pull }
        RectangularShadow {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: stage.hoist
            visible: root.pull > 0 || root.warming
            width: stage.leaves.bookWidth * stage.zoom; height: 900 * stage.zoom
            offset.y: 18; blur: 56
            color: Qt.rgba(0, 0, 0, .55 * root.pull)
        }

        Item {
            id: world
            objectName: "cinematicWorld"
            visible: !(root.flipping && root.pageTurn)   // the turning leaf draws the whole book itself
            transformOrigin: Item.TopLeft
            scale: stage.zoom
            x: stage.width / 2 - scale * Timeline.inside(stage.view[0], scale, stage.width, stage.sheetWidth) + stage.height * stage.blow.x
            y: stage.height / 2 - scale * Timeline.inside(stage.view[1], scale, stage.height, 900) + stage.height * stage.blow.y + stage.hoist

            Rectangle {
                x: (stage.sheetWidth - width) / 2
                width: stage.leaves.bookWidth; height: 900
                color: "white"
            }
            // Two spreads trade places: the one that turns in is already drawn, so it stays and the
            // other fetches what comes after it. Loading it again would leave the paper blank.
            SpreadArt { id: sheetA; visible: stage.leaves === sheetA }
            SpreadArt { id: sheetB; visible: stage.leaves === sheetB }

            // The page not being read rests in shade, out past the paper's edge.
            Repeater {
                model: root.sheet && root.sheet.end > root.sheet.start ? 2 : 0
                Rectangle {
                    required property int index
                    readonly property int at: root.spread + index
                    readonly property real seam: Timeline.seam(root.pages, root.spread)
                    function shade(b) { return b && !b.whole && b.page !== at ? .5 : 0 }
                    x: Timeline.pageX(root.pages, at) < seam ? seam - 3000 : seam
                    y: -1500; width: 3000; height: 3900
                    color: "black"
                    opacity: (shade(stage.previous) * (1 - stage.mix) + shade(root.beat) * stage.mix) * (1 - root.pull)
                    visible: opacity > 0
                }
            }
            Rectangle {   // the spine
                visible: !!root.sheet && root.sheet.end > root.sheet.start
                x: (visible ? Timeline.seam(root.pages, root.spread) : 0) - 60
                y: -1500 * (1 - root.pull); width: 120; height: 900 - 2 * y
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .3; color: "#14000000" }
                    GradientStop { position: .5; color: "#57000000" }
                    GradientStop { position: .7; color: "#14000000" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }

            // Paused: the page rests in shade, but for the panel it was left on and the one pointed at.
            Item {
                id: book
                visible: root.pull > 0
                x: (stage.sheetWidth - width) / 2
                width: stage.leaves.bookWidth; height: 900
                Rectangle { anchors.fill: parent; color: "#06070b"; opacity: .35 * root.pull }
                Repeater {
                    model: book.visible ? root.spots.length : 0
                    Item {
                        id: spot
                        objectName: "cinematicSpot"
                        required property int index
                        readonly property var s: root.spots[index] || ({ page: -1, x: 0, box: [0, 0, 0, 0] })
                        x: s.x + s.box[0] - book.x; y: s.box[1]
                        width: s.box[2]; height: s.box[3]
                        clip: true
                        opacity: (hand.over === index || (hand.over < 0 && root.resting === index)) && !hand.edge ? root.pull : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 180 } }
                        PageArt { at: spot.s.page; x: -spot.s.box[0]; y: -spot.s.box[1] }
                    }
                }
                component Lip: Rectangle {   // the edge a page is turned by
                    property int side: -1        // -1 the left edge, 1 the right
                    width: hand.lip; height: 900
                    x: side < 0 ? 0 : book.width - width
                    opacity: hand.edge === side ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: side < 0 ? "#80ffffff" : "transparent" }
                        GradientStop { position: 1; color: side < 0 ? "transparent" : "#80ffffff" }
                    }
                }
                Lip { side: -1 }
                Lip { side: 1 }
                MouseArea {
                    id: hand
                    objectName: "cinematicBook"
                    anchors.fill: parent
                    enabled: root.paused && root.flipTo < 0
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    readonly property real lip: 46
                    readonly property int edge: !containsMouse ? 0 : mouseX < lip && root.turnable(-root.onward) ? -1
                        : mouseX > width - lip && root.turnable(root.onward) ? 1 : 0
                    readonly property int over: containsMouse ? Timeline.spotAt(root.spots, book.x + mouseX, mouseY) : -1
                    onClicked: { if (edge) root.turn(edge * root.onward); else root.playFrom(root.spots[over]) }
                }
            }

            // Speech bubbles rise off the page along their own drawn outline.
            readonly property var speeches: root.sheet ? Timeline.speeches(root.timeline, root.pages, root.spread) : []
            Repeater {
                model: world.speeches.length
                Item {
                    id: balloon
                    required property int index
                    readonly property var b: world.speeches[index]
                    readonly property var cut: b ? b.line.cut : ({ box: [0, 0, 1, 1], words: [], paper: "", ink: "" })
                    readonly property bool speaking: !!b && !!root.beat && b.key === root.beat.key
                    readonly property bool sinking: !!b && !!stage.previous && b.key === stage.previous.key
                    // Rise as the camera settles, sink back as the next stop begins.
                    readonly property bool shown: !!b && root.sample === b      // playing over and over, for the effects
                    property real swell: shown ? 1 : 0
                    Behavior on swell { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                    readonly property real lift: Math.max(swell, root.sample ? 0 : Timeline.ease(speaking ? Timeline.clamp((root.elapsed - b.travel * .55) / 260, 0, 1)
                                                               : sinking ? 1 - Math.min(1, root.elapsed / 240) : 0))
                    readonly property real raised: root.bubbles ? lift : 0
                    visible: lift > 0
                    x: b && root.sheet ? Timeline.pageX(root.pages, b.page) + cut.box[0] + jolt.x * height : 0
                    y: cut.box[1] - height * .03 * raised + jolt.y * height
                    width: cut.box[2]; height: cut.box[3]
                    transform: Scale {
                        origin.x: balloon.width / 2
                        // A bubble near the top or bottom grows into the page, not off it.
                        origin.y: balloon.height * Timeline.clamp((balloon.cut.box[1] + balloon.height / 2) / 900, 0, 1)
                        xScale: (1 + balloon.jolt.scale) * (1 + balloon.raised * (.08 + balloon.swell * (Timeline.clamp(420 / balloon.height, 1.1, 1.75) - 1.08)))
                        yScale: xScale
                    }
                    Image { id: bubble; anchors.fill: parent; source: balloon.cut.paper; asynchronous: true; mipmap: true; visible: false }
                    MultiEffect {
                        anchors.fill: parent
                        source: bubble
                        shadowEnabled: true
                        shadowOpacity: .55 * balloon.raised
                        shadowBlur: .8
                        blurMax: 24
                        shadowVerticalOffset: 7 * balloon.raised
                        shadowHorizontalOffset: 3 * balloon.raised
                    }
                    // Where the reading is: the word, how far through it, and how far into the line.
                    readonly property var spans: b ? b.line.words : []
                    readonly property real spoken: shown ? root.sampled - 300 : speaking && !root.sample ? root.elapsed - b.travel : -1000
                    readonly property int word: Timeline.wordAt(spans, spoken)
                    readonly property real loud: b ? Timeline.loudness(cut.words, Timeline.usual(root.analysed[b.page]), cut.ragged === true) : 0
                    // Lettering over the art has nothing to be emptied, so its words are never hidden.
                    readonly property string motion: cut.bubble === false && /^(Blank|Voice|Brush)$/.test(root.motion) ? "Breath" : root.motion
                    // Words not said yet: Blank leaves them out, Voice and Brush only pencil them in, the others show
                    // them. A bubble rises empty, and only then gets them; a paused page shows the whole line.
                    readonly property bool said: !shown && !(speaking && !root.sample)
                    readonly property real whole: said ? 1 : shown ? 0 : cut.bubble === false ? 1 : root.pull
                    readonly property real faint: Math.max(whole, motion === "Blank" ? 0 : .17 * filled)
                    readonly property real filled: said || shown ? 1 : Timeline.clamp(spoken / 120 + 1, 0, 1)
                    readonly property var jolt: root.bubbles && root.shake && !said ? Timeline.jolt(motion, spans, word, spoken, loud) : ({ scale: 0, x: 0, y: 0 })
                    Image { id: lettering; source: balloon.cut.ink; asynchronous: true; mipmap: true; visible: false }
                    Repeater {
                        model: lettering.status === Image.Ready ? balloon.cut.words.length : 0
                        ShaderEffect {
                            objectName: "cinematicWord"
                            required property int index
                            readonly property var spot: balloon.cut.words[index] || [0, 0, 1, 1]
                            readonly property real pad: spot[3] * .1
                            readonly property var act: Timeline.lettering(balloon.said ? "" : balloon.motion, balloon.spans, index, balloon.spoken, balloon.loud)
                            property var source: lettering
                            property real heavy: act.heavy
                            property real flow: act.flow
                            property real faint: balloon.faint
                            property vector4d place: Qt.vector4d((spot[0] - pad) / balloon.width, (spot[1] - pad) / balloon.height, width / balloon.width, height / balloon.height)
                            property vector4d word: Qt.vector4d((spot[0] - pad * .4) / balloon.width, (spot[1] - pad * .4) / balloon.height, (spot[2] + pad * .8) / balloon.width, (spot[3] + pad * .8) / balloon.height)
                            property size press: Qt.size(spot[3] * .022 / balloon.width, spot[3] * .022 / balloon.height)
                            fragmentShader: "../shaders/cinematic-ink.frag.qsb"
                            width: spot[2] + 2 * pad; height: spot[3] + 2 * pad
                            x: spot[0] - pad + act.x * spot[3]
                            y: spot[1] - pad + act.y * spot[3]
                            scale: act.scale
                            rotation: act.turn
                            opacity: Math.max(balloon.faint, act.shown * balloon.filled)
                            visible: opacity > 0
                        }
                    }
                }
            }
        }

        // The whole leaf turns, out to the window's edge, so the paper never shows a seam.
        Loader {
            id: turner
            anchors.centerIn: parent
            anchors.verticalCenterOffset: stage.hoist
            active: stage.upcoming.lead !== null   // built ahead: doing it at the turn drops frames
            visible: stage.turned > 0 || root.opening > 0   // drawn once behind the loading screen, so the first turn is smooth
            // Paused it is the book alone, on the wash; playing, its paper reaches the window's edge.
            readonly property real leaf: Math.max(root.pull > 0 ? 0 : stage.width / stage.fit, stage.leaves.sheetWidth, stage.upcoming.sheetWidth) / 2
            readonly property SpreadArt before: stage.backwards ? stage.upcoming : stage.leaves
            readonly property SpreadArt after: stage.backwards ? stage.leaves : stage.upcoming
            width: 2 * leaf * stage.zoom
            height: 900 * stage.zoom
            sourceComponent: ShaderEffect {
                component Half: ShaderEffectSource {
                    property bool second: false
                    visible: false
                    textureSize: Qt.size(Math.round(turner.leaf * 4 / 3), 1200)
                    mipmap: true
                }
                component Side: Item {   // a page and the blank paper beyond it
                    id: side
                    property Item art
                    property bool second: false
                    visible: false
                    width: turner.leaf; height: 900
                    Rectangle { anchors.fill: parent; color: "white"; visible: root.pull === 0 }
                    ShaderEffectSource {
                        sourceItem: side.art
                        width: side.art ? side.art.width / 2 : 0; height: 900
                        x: side.second ? 0 : side.width - width
                        sourceRect: Qt.rect(side.second ? width : 0, 0, width, 900)
                        textureSize: Qt.size(Math.round(width * 4 / 3), 1200)
                        mipmap: true
                    }
                }
                Side { id: s1; art: turner.before }
                Side { id: s2; art: turner.before; second: true }
                Side { id: s3; art: turner.after }
                Side { id: s4; art: turner.after; second: true }
                Half { id: h1; sourceItem: s1 }
                Half { id: h2; sourceItem: s2 }
                Half { id: h3; sourceItem: s3 }
                Half { id: h4; sourceItem: s4 }
                property var aLeft: h1
                property var aRight: h2
                property var bLeft: h3
                property var bRight: h4
                property real progress: stage.turned
                property real direction: root.onward   // manga: the left leaf travels to the right
                property real gloss: 0
                property real aspect: 900 / turner.leaf
                property real corner: 1
                property real single: 0
                property real flip: 0
                property real shade: .35 * root.pull
                fragmentShader: "../shaders/cinematic-turn.frag.qsb"
            }
        }
    }
    }
    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: { if (root.choosing) root.choosing = false; else root.toggle() }
    }

    // ---- the glass ----
    ShaderEffectSource {
        id: behind
        visible: false
        sourceItem: root.pull > 0 || root.warming ? scene : null
        textureSize: Qt.size(Math.max(1, root.width / 2), Math.max(1, root.height / 2))
        mipmap: true
    }
    Item {
        id: hud
        objectName: "cinematicControls"
        anchors.fill: parent

        component Pane: CinematicGlass { scene: behind; shown: root.paused || root.warming }
        component Symbol: House.KeyboardAction {
            id: symbol
            property string kind: ""
            property real glyph: 22
            property color fill: "transparent"      // lit, when it says something is on
            readonly property bool lit: fill.a > 0
            property string tip: accessibleName
            onHoveredChanged: if (hovered) label.over = symbol; else if (label.over === symbol) label.over = null
            focusOnPointer: false
            focusRadius: width / 2
            width: 54; height: 54
            scale: pressed ? .9 : 1
            Behavior on scale { NumberAnimation { duration: 140 } }
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: symbol.lit ? symbol.fill : symbol.hovered ? "#2effffff" : "#00ffffff"
                Behavior on color { ColorAnimation { duration: 160 } }
            }
            House.PlayerIcon {
                anchors.fill: parent
                visible: symbol.kind.length > 0
                kind: symbol.kind || "speed"; iconSize: symbol.glyph
                ink: symbol.lit ? "#1a1408" : theme.ink
            }
        }

        Pane {
            x: 26; y: 24; width: 54; height: 54
            Symbol { objectName: "cinematicBack"; kind: "back"; accessibleName: qsTr("Back"); onTriggered: root.leave() }
        }
        Pane {
            x: hud.width - width - 26; y: 24; width: 108; height: 54
            Row {
                Symbol {
                    objectName: "cinematicMinimize"
                    kind: "minimizeToBar"; accessibleName: qsTr("Minimize")
                    onTriggered: { root.playing = false; root.record(); root.minimizeRequested() }
                }
                Symbol {
                    objectName: "cinematicFullscreen"
                    kind: (typeof WindowMode !== "undefined" && !WindowMode.shellWindowed) ? "fullscreenExit" : "fullscreen"
                    accessibleName: qsTr("Full screen")
                    onTriggered: root.fullscreenRequested()
                }
            }
        }
        Pane {
            shown: root.paused && !root.ended
            x: hud.width - width - 26; y: hud.height - height - 40; width: 54; height: 108
            Column {
                Symbol {
                    objectName: "cinematicEffects"
                    kind: "effects"; accessibleName: qsTr("Effects")
                    fill: root.choosing ? "#d9ffffff" : "transparent"
                    onTriggered: root.choosing = !root.choosing
                }
                Symbol {
                    objectName: "cinematicSpeed"
                    kind: root.rate === 1 ? "speed" : ""
                    accessibleName: qsTr("Reading speed")
                    onTriggered: { const all = [1, 1.25, 1.5, 2, .75]; root.rate = all[(all.indexOf(root.rate) + 1) % all.length] }
                    Text {
                        anchors.centerIn: parent
                        visible: root.rate !== 1
                        text: root.rate + "×"
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Bold
                    }
                }
            }
        }
        // Along the foot: a line back, the whole chapter as one line, and the next chapter.
        Pane {
            id: navigation
            objectName: "cinematicNavigation"
            shown: root.paused && !root.ended
            x: (hud.width - width) / 2; y: hud.height - height - 20
            width: Math.min(580, hud.width - 212); height: 54
            Symbol {
                objectName: "cinematicRewind"
                kind: "seekBack"; accessibleName: qsTr("Back a line")
                onTriggered: root.rewind()
            }
            Symbol {
                objectName: "cinematicNext"
                x: parent.width - width
                enabled: !!root.nextEntry; opacity: enabled ? 1 : .35
                kind: "nextEpisode"; accessibleName: root.entryKind === "comic" ? qsTr("Next issue") : root.entryKind === "tankoban" ? qsTr("Next volume") : qsTr("Next chapter")
                onTriggered: root.playNext()
            }
            Item {
                id: rail
                x: 66; width: parent.width - 132; height: parent.height
                readonly property int last: Math.max(1, root.spreads.length - 1)
                readonly property int here: root.spreads.indexOf(root.flipTo >= 0 ? root.flipTo : root.spread)
                readonly property int over: Timeline.clamp(Math.round(finger.mouseX / width * last), 0, root.spreads.length - 1)
                readonly property real done: (finger.pressed ? over : Math.max(0, here)) / last
                readonly property bool lively: finger.containsMouse || finger.pressed
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width; height: rail.lively ? 8 : 4; radius: height / 2
                    color: "#47ffffff"
                    Behavior on height { NumberAnimation { duration: 160 } }
                    Rectangle { width: parent.width * rail.done; height: parent.height; radius: height / 2; color: theme.ink }
                }
                Rectangle {
                    x: parent.width * rail.done - 8; anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16; radius: 8
                    color: theme.ink
                    opacity: rail.lively ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                }
                MouseArea {
                    id: finger
                    objectName: "cinematicLine"
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onReleased: root.seek(root.spreads[rail.over])
                }
            }
        }
        // The pages under the mouse on that line, each with its number.
        Pane {
            id: peek
            objectName: "cinematicPeek"
            readonly property int first: root.spreads[rail.over] ?? -1
            readonly property var lead: root.pages[first] || null
            readonly property real reach: lead ? Timeline.spreadWidth(lead, root.pages) : 1200
            shown: root.paused && !root.ended && rail.lively && !!lead
            frost: 3; smoke: .46
            radius: 22
            width: 170 / 900 * reach + 20; height: 222
            x: Timeline.clamp(navigation.x + rail.x + rail.width * rail.over / rail.last - width / 2, 26, hud.width - width - 26)
            y: navigation.y - height - 10
            Repeater {
                model: !peek.shown || !peek.lead ? 0 : peek.lead.end - peek.first + 1
                Item {
                    id: leaflet
                    required property int index
                    readonly property int at: peek.first + index
                    readonly property var page: root.pages[at] || null
                    x: 10 + (page ? page.x : 0) * 170 / 900; y: 10
                    width: (page ? page.w : 0) * 170 / 900; height: 202
                    Rectangle { width: parent.width; height: 170; color: "#26ffffff" }
                    Image {
                        width: parent.width; height: 170
                        asynchronous: true
                        source: leaflet.page ? leaflet.page.src : ""
                        sourceSize.height: 340
                    }
                    Text {
                        objectName: "cinematicPeekNumber"
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: -4 }
                        text: leaflet.at + 1
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 24; font.weight: Font.Bold
                    }
                }
            }
        }
        // How lettering is performed, on the left: one is picked. What else moves, on the right: each on or off.
        Pane {
            objectName: "cinematicEffectsPanel"
            shown: root.paused && root.choosing
            frost: 3; smoke: .46
            x: hud.width - width - 26; y: hud.height - height - 166; width: 186; height: 240
            Grid {
                x: 9; y: 12; columns: 2
                Repeater {
                    model: root.motions
                    Symbol {
                        required property string modelData
                        objectName: "cinematicMotion" + modelData
                        kind: modelData || "type"
                        accessibleName: qsTr("Lettering: %1").arg(tip)
                        tip: ({ Blank: qsTr("Blank page"), Voice: qsTr("Voice"), Brush: qsTr("Brush"), Breath: qsTr("Breath"), Magnetic: qsTr("Magnetic") })[modelData] || qsTr("Still")
                        fill: root.motion === modelData ? theme.gold : "transparent"
                        onTriggered: root.motion = modelData
                    }
                }
            }
            Rectangle { x: 119; y: 22; width: 1; height: parent.height - 44; color: "#2effffff" }
            Column {
                x: 122; y: 12
                component Switch: Symbol {
                    property bool on: false
                    fill: on ? theme.ink : "transparent"
                }
                Switch {
                    objectName: "cinematicBubbles"
                    kind: "bubbles"; on: root.bubbles; accessibleName: qsTr("Raised speech bubbles")
                    onTriggered: root.bubbles = !root.bubbles
                }
                Switch {
                    objectName: "cinematicDrift"
                    kind: "drift"; on: root.drift; accessibleName: qsTr("Drifting camera")
                    onTriggered: root.drift = !root.drift
                }
                Switch {
                    objectName: "cinematicPageTurn"
                    kind: "pageTurn"; on: root.pageTurn; accessibleName: qsTr("Turning pages")
                    onTriggered: root.pageTurn = !root.pageTurn
                }
                Switch {
                    objectName: "cinematicShake"
                    kind: "shake"; on: root.shake; accessibleName: qsTr("Shaking on big sounds")
                    onTriggered: root.shake = !root.shake
                }
            }
        }

        // What the symbol under the mouse is called: below the top row, above the foot, otherwise beside its glass.
        Rectangle {
            id: label
            objectName: "cinematicTip"
            property Item over: null
            property Item last: null
            onOverChanged: if (over) { last = over; if (!opacity) wake.restart() } else wake.stop()
            readonly property Item pane: { let i = last; while (i && !(i instanceof CinematicGlass)) i = i.parent; return i }
            readonly property bool under: !!pane && pane.y < hud.height / 3 && last.height < 100
            readonly property point at: last && pane ? last.mapToItem(hud, 0, 0) : Qt.point(0, 0)
            property bool awake: false
            Timer { id: wake; interval: 450; onTriggered: label.awake = true }
            opacity: over && awake && root.paused ? 1 : 0
            onOpacityChanged: if (!opacity) awake = false
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
            width: name.implicitWidth + 26; height: 34; radius: 17
            x: !pane ? 0 : under || pane === navigation ? Timeline.clamp(at.x + last.width / 2 - width / 2, 26, hud.width - width - 26) : pane.x - width - 10
            y: !pane ? 0 : under ? pane.y + pane.height + 10 : pane === navigation ? pane.y - height - 10 : at.y + (last.height - height) / 2
            color: "#e614151a"
            border { width: 1; color: "#30ffffff" }
            Text {
                id: name
                anchors.centerIn: parent
                text: label.last ? label.last.tip : ""
                color: theme.ink; font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
            }
        }

        // The chapter is over: one symbol, and a ring that fills before the next one plays.
        Pane {
            shown: root.ended
            radius: 70
            x: (hud.width - width) / 2; y: (hud.height - height) / 2; width: 140; height: 140
            Symbol {
                objectName: "cinematicNextChapter"
                anchors.fill: parent
                glyph: 56; kind: "nextEpisode"; accessibleName: qsTr("Next chapter")
                onTriggered: root.playNext()
            }
            Canvas {
                id: ring
                anchors.fill: parent
                visible: root.nextIsHere
                property real filled: root.ended ? 1 - root.ending / 8000 : 0
                onFilledChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d")
                    c.reset()
                    c.lineWidth = 4
                    c.strokeStyle = theme.gold
                    c.arc(width / 2, height / 2, width / 2 - 6, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * filled)
                    c.stroke()
                }
            }
        }
    }

    // The show, or a leaf being turned, has caught up with the download.
    readonly property bool starved: !!stream && opening <= 0 && loaded && !ended
        && !!(paused ? flipTo >= 0 && !flipping : !stage.leaves.ready || !!awaited || waiting
            || (!nextRead && elapsed >= beat.travel + 400) || (beat.turn && !stage.upcoming.ready))
    Rectangle {
        objectName: "cinematicStarved"
        anchors.centerIn: parent
        width: 72; height: 72; radius: 36
        color: "#b814151a"
        opacity: root.starved && !hungry.running ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        Timer { id: hungry; interval: 900 }
        Connections { target: root; function onStarvedChanged() { if (root.starved) hungry.restart() } }
        Canvas {
            anchors.centerIn: parent
            width: 40; height: 40
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.lineWidth = 3; c.lineCap = "round"; c.strokeStyle = "white"
                c.arc(20, 20, 17, 0, 1.5 * Math.PI)
                c.stroke()
            }
            RotationAnimator on rotation { running: root.starved; from: 0; to: 360; duration: 1100; loops: Animation.Infinite }
        }
    }

    // ---- Theatre's own loading screen, until there is something to play ----
    House.PlayerLoadingScreen {
        objectName: "cinematicLoading"
        anchors.fill: parent
        active: root.opening > 0
        title: root.seriesTitle
        episodeLine: root.chapterHeading + (root.chapterTitle.length ? "  ·  " + root.chapterTitle : "")
        coverUrl: root.volumeCover
        hudFamily: theme.hud
        onCancelRequested: root.leave()
    }
    House.Theme { id: theme }
}
