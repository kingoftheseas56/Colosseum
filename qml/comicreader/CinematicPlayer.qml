// Cinematic Reading: a chapter that plays itself, panel by panel, like a film.
//
// A plain video player over one sheet of paper. CinematicReader (C++) lays out the spreads and finds the
// panels and speech; CinematicTimeline.js turns that into timed stops; this file draws them and is
// the only thing that moves the clock. Approved mock: 2026-12-23, "Cinematic Reading v4".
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
    property var progress: null
    property string seriesTitle: ""
    property string seriesId: ""
    property string seriesCover: ""
    property string entryKind: "manga"          // "manga" chapters | "tankoban" volumes
    property var chapters: []                   // newest first, as the manga reader takes them
    property string chapterId: ""
    property string chapterLabel: ""            // as Continue shows it
    property string chapterHeading: chapterLabel   // the card: "Chapter 5"
    property string chapterTitle: ""

    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal nextRequested(string entryId)

    readonly property color ink: "#1d1811"
    readonly property color paper: "#f4efe4"

    // ---- the chapter ----
    property var pages: []
    property var analysed: ({})
    property var timeline: ({ beats: [], at: [], first: [], total: 0 })
    readonly property bool loaded: timeline.beats.length > 0
    property int index: 0
    property real elapsed: 0
    property bool playing: true
    property real rate: 1
    property real opening: 0                    // ms of title card left
    property real ending: -1                    // ms until the next chapter; -1 while reading
    property int maxSeen: 0
    readonly property var beat: timeline.beats[index] || null
    readonly property int current: beat ? beat.page : 0
    readonly property var sheet: beat && pages[current] || null
    readonly property int spread: sheet ? sheet.start : 0
    readonly property real now: beat ? timeline.at[index] + Math.min(elapsed, beat.duration) : 0
    readonly property bool ended: ending >= 0
    readonly property bool waiting: !!beat && beat.waiting === true
    readonly property var nextEntry: ComicReaderState.nextEntry(chapters, ComicReaderState.entryIndex(chapters, chapterId))
    readonly property bool nextIsHere: {
        if (!nextEntry || !store) return false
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
        opening = 2600
        playing = true
        maxSeen = 0
        const local = store && chapterId.length ? (store.localPages(chapterId) || []) : []
        // Pick up where this chapter was left in this player. A finished chapter starts over.
        const saved = progress && seriesId.length ? ((progress.get(entryKind, progressId) || {}).resume || {}) : {}
        const here = String(saved.chapterId || "") === chapterId && saved.finished !== true
        startPage = here ? Timeline.clamp((Number(saved.page) || 1) - 1, 0, Math.max(0, local.length - 1)) : 0
        if (here) maxSeen = Number(saved.maxSeen) || 0
        const entry = chapters[ComicReaderState.entryIndex(chapters, chapterId)]
        held = {
            ticket: core && local.length ? core.open(local, startPage) : -1,
            chapterId: chapterId, label: chapterLabel, kind: entryKind,
            number: entry && /^[0-9]+(?:\.[0-9]+)?$/.test(String(entry.number)) ? String(entry.number) : ""
        }
    }
    property int startPage: 0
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
        function onPageReady(page, panels) {
            const known = Object.assign({}, root.analysed)
            known[page] = panels
            root.analysed = known
            const fresh = Timeline.build(root.pages, known)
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
    Timer { id: saveSoon; interval: 600; onTriggered: root.record() }
    function record() {
        saveSoon.stop()
        if (!progress || !held || !loaded || !seriesId.length || opening > 0) return
        const entry = ComicReaderState.progressPayload({
            seriesId: progressId, kind: held.kind, seriesTitle: seriesTitle, label: held.label,
            cover: seriesCover, page: current + 1, max: pages.length, chapterId: held.chapterId,
            style: "double_page", maxSeen: Math.max(maxSeen, current + 1 < pages.length ? current + 1 : 0),
            chapterNumber: held.number
        })
        entry.resume.cinematic = true
        entry.resume.seriesId = seriesId
        progress.record(entry)
    }

    // ---- the clock ----
    readonly property bool artReady: stage.leaves.ready && (!beat || !beat.turn || stage.upcoming.ready)
    FrameAnimation {
        running: root.visible && root.Window.visibility !== Window.Minimized
        onTriggered: {
            const d = Math.min(100, frameTime * 1000)
            if (hud.awake > 0 && root.playing && !hud.held) hud.awake -= d
            if (root.opening > 0) {
                // The card covers the first page's analysis: it stays until there is something to play.
                if (root.opening > d) root.opening -= d
                else if (root.loaded && root.artReady && root.analysed[root.current] !== undefined) root.opening = 0
            } else if (root.ended) {
                if (!root.nextIsHere || root.ending === 0) return   // ask once
                root.ending = Math.max(0, root.ending - d)
                if (root.ending === 0) root.playNext()
            } else if (root.playing && root.loaded && root.artReady && !root.waiting) {
                root.elapsed += d * root.rate
                if (root.elapsed >= root.beat.duration) root.advance()
            }
        }
    }
    function advance() {
        const was = beat, last = index === timeline.beats.length - 1
        if (last || timeline.beats[index + 1].page !== was.page) seen(was.page)
        if (last) {
            elapsed = was.duration
            record()
            if (nextEntry) ending = 8000
            else playing = false
        } else {
            elapsed -= was.duration
            index++
        }
    }
    function go(at) {
        index = Timeline.clamp(at, 0, timeline.beats.length - 1)
        elapsed = 0
    }
    function toggle() {
        if (opening > 0 || !loaded) return
        if (ended) { ending = -1; playing = false; return }
        if (!playing && index === timeline.beats.length - 1 && elapsed >= beat.duration) go(0)
        playing = !playing
        hud.awake = playing ? 700 : 0
    }
    // One line of speech, or one silent panel, at a time.
    function step(by) {
        if (opening > 0 || ended || !loaded) return
        let k = by < 0 && elapsed > beat.travel + 900 ? index + 1 : index
        do k += by
        while (timeline.beats[k] && timeline.beats[k].whole && !timeline.beats[k].waiting && timeline.beats[k + by])
        go(k)
        if (!playing) elapsed = beat.travel + (beat.line && beat.line.words.length ? 200 : 0)
        hud.wake()
    }
    function seek(ms) {
        ms = Timeline.clamp(ms, 0, timeline.total - 1)
        index = Timeline.beatAt(timeline, ms)
        elapsed = ms - timeline.at[index]
    }
    function playNext() { if (nextEntry) nextRequested(String(nextEntry.id)) }
    function leave() { backRequested() }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_MediaTogglePlayPause) { if (!event.isAutoRepeat) toggle() }
        else if (event.key === Qt.Key_Right) step(1)
        else if (event.key === Qt.Key_Left) step(-1)
        else if (event.key === Qt.Key_F11 || event.key === Qt.Key_F) fullscreenRequested()
        else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) leave()
        else return
        event.accepted = true
    }

    HoverHandler {
        cursorShape: hud.shown ? undefined : Qt.BlankCursor
        onPointChanged: if (point.position !== hud.pointer) { hud.pointer = point.position; hud.wake() }
        onHoveredChanged: if (!hovered) hud.awake = 0
    }

    // ---- the picture ----
    component PageArt: Image {
        property int at: -1
        asynchronous: true
        mipmap: true
        readonly property var page: root.pages[at] || null
        width: page ? page.w : 0
        height: 900
        x: page ? Timeline.pageX(root.pages, at) : 0
        source: page ? page.src : ""
    }
    component SpreadArt: Item {
        id: art
        property int first: -1
        readonly property var lead: first >= 0 && first < root.pages.length ? root.pages[first] : null
        readonly property int last: lead ? lead.end : -1
        readonly property real sheetWidth: lead ? Timeline.sheetWidth(lead, root.pages) : 1200
        readonly property bool ready: !lead || (one.status !== Image.Loading && two.status !== Image.Loading)
        width: sheetWidth
        height: 900
        PageArt { id: one; at: art.lead ? art.first : -1 }
        PageArt { id: two; at: art.last > art.first ? art.last : -1 }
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

        readonly property var target: root.sheet ? Timeline.pose(root.pages, root.beat, width, height) : [600, 450, height / 900]
        readonly property var previous: {
            const b = root.index > 0 ? root.timeline.beats[root.index - 1] : null
            return b && root.sheet && root.pages[b.page].start === root.spread ? b : null
        }
        readonly property var from: previous ? Timeline.pose(root.pages, previous, width, height) : target
        readonly property real mix: root.beat && root.beat.travel ? Timeline.ease(Math.min(1, root.elapsed / root.beat.travel)) : 1
        property SpreadArt leaves: sheetA
        readonly property SpreadArt upcoming: leaves === sheetA ? sheetB : sheetA
        // Both at once: told of the next spread first, the waiting one would drop what it just loaded.
        readonly property var seats: {
            const s = root.sheet, next = s ? s.end + 1 : -1
            return [s ? s.start : -1, next < root.pages.length ? next : -1]
        }
        onSeatsChanged: {
            if (seats[0] >= 0 && upcoming.first === seats[0]) leaves = upcoming
            leaves.first = seats[0]
            upcoming.first = seats[1]
        }
        readonly property real sheetWidth: leaves.sheetWidth
        readonly property real fit: Math.min(width / sheetWidth, height / 900)
        // A long move dips back a little, but never far enough to uncover the paper's edge.
        readonly property real zoom: {
            const s = from[2] + (target[2] - from[2]) * mix
            const far = root.beat && !root.beat.whole && Math.abs(from[0] - target[0]) > 350
            return Math.max(fit, far ? s * (1 - .19 * Math.sin(Math.PI * mix)) : s)
        }
        readonly property real turned: root.beat && root.beat.turn
            ? .5 - .5 * Math.cos(Math.PI * Timeline.clamp((root.elapsed - root.beat.travel - 400) / 950, 0, 1)) : 0

        Rectangle { anchors.fill: parent; color: "white" }

        Item {
            id: world
            transformOrigin: Item.TopLeft
            scale: stage.zoom
            x: stage.width / 2 - scale * Timeline.inside(stage.from[0] + (stage.target[0] - stage.from[0]) * stage.mix, scale, stage.width, stage.sheetWidth)
            y: stage.height / 2 - scale * Timeline.inside(stage.from[1] + (stage.target[1] - stage.from[1]) * stage.mix, scale, stage.height, 900)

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
                    readonly property real seam: root.sheet ? Timeline.pageX(root.pages, root.spread) : 0
                    function shade(b) { return b && !b.whole && b.page !== at ? .5 : 0 }
                    x: index ? seam - 3000 : seam
                    y: -1500; width: 3000; height: 3900
                    color: "black"
                    opacity: shade(stage.previous) * (1 - stage.mix) + shade(root.beat) * stage.mix
                }
            }
            Rectangle {   // the spine
                visible: !!root.sheet && root.sheet.end > root.sheet.start
                x: (visible ? Timeline.pageX(root.pages, root.spread) : 0) - 60
                y: -1500; width: 120; height: 3900
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .3; color: "#14000000" }
                    GradientStop { position: .5; color: "#57000000" }
                    GradientStop { position: .7; color: "#14000000" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }

            // Speech bubbles rise off the page along their own drawn outline.
            readonly property var speeches: {
                const t = root.timeline, out = []
                if (!root.sheet) return out
                for (let i = t.first[root.spread]; i < t.beats.length && root.pages[t.beats[i].page].start === root.spread; ++i)
                    if (t.beats[i].line && t.beats[i].line.cut) out.push(t.beats[i])
                return out
            }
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
                    readonly property real lift: Timeline.ease(speaking ? Timeline.clamp((root.elapsed - b.travel * .55) / 260, 0, 1)
                                                               : sinking ? 1 - Math.min(1, root.elapsed / 240) : 0)
                    visible: lift > 0
                    x: b && root.sheet ? Timeline.pageX(root.pages, b.page) + cut.box[0] : 0
                    y: cut.box[1] - height * .03 * lift
                    width: cut.box[2]; height: cut.box[3]
                    scale: 1 + .08 * lift
                    Image { id: bubble; anchors.fill: parent; source: balloon.cut.paper; mipmap: true; visible: false }
                    MultiEffect {
                        anchors.fill: parent
                        source: bubble
                        shadowEnabled: true
                        shadowOpacity: .55 * balloon.lift
                        shadowBlur: .8
                        blurMax: 24
                        shadowVerticalOffset: 7 * balloon.lift
                        shadowHorizontalOffset: 3 * balloon.lift
                    }
                    Repeater {
                        model: balloon.cut.words.length
                        Item {
                            id: word
                            required property int index
                            readonly property var spot: balloon.cut.words[index] || [0, 0, 1, 1]
                            readonly property var span: balloon.b && balloon.b.line.words[index] || [0, 1]
                            readonly property real pulse: balloon.speaking
                                ? Timeline.pulse((root.elapsed - balloon.b.travel - span[0]) / Math.max(1, span[1] - span[0])) : 0
                            component Ink: Item {
                                width: word.width; height: word.height; clip: true
                                Image {
                                    source: balloon.cut.ink; mipmap: true
                                    x: -word.x; y: -word.y; width: balloon.width; height: balloon.height
                                }
                            }
                            x: spot[0]; y: spot[1]; width: spot[2]; height: spot[3]
                            Ink { visible: word.pulse > 0; y: 1; opacity: .24 }
                            Ink { y: -word.height * .18 * word.pulse; scale: 1 + .07 * word.pulse; transformOrigin: Item.Bottom }
                        }
                    }
                }
            }
        }

        // The whole leaf turns, out to the window's edge, so the paper never shows a seam.
        Loader {
            id: turner
            anchors.centerIn: parent
            active: !!root.beat && root.beat.turn === true && stage.upcoming.lead !== null
            visible: stage.turned > 0
            readonly property real leaf: Math.max(stage.width / stage.fit, stage.leaves.sheetWidth, stage.upcoming.sheetWidth) / 2
            width: 2 * leaf * stage.fit
            height: 900 * stage.fit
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
                    Rectangle { anchors.fill: parent; color: "white" }
                    ShaderEffectSource {
                        sourceItem: side.art
                        width: side.art ? side.art.width / 2 : 0; height: 900
                        x: side.second ? 0 : side.width - width
                        sourceRect: Qt.rect(side.second ? width : 0, 0, width, 900)
                        textureSize: Qt.size(Math.round(width * 4 / 3), 1200)
                        mipmap: true
                    }
                }
                Side { id: s1; art: stage.leaves }
                Side { id: s2; art: stage.leaves; second: true }
                Side { id: s3; art: stage.upcoming }
                Side { id: s4; art: stage.upcoming; second: true }
                Half { id: h1; sourceItem: s1 }
                Half { id: h2; sourceItem: s2 }
                Half { id: h3; sourceItem: s3 }
                Half { id: h4; sourceItem: s4 }
                property var aLeft: h1
                property var aRight: h2
                property var bLeft: h3
                property var bRight: h4
                property real progress: stage.turned
                property real direction: -1   // manga: the left leaf travels to the right
                property real gloss: 0
                property real aspect: 900 / turner.leaf
                property real corner: 1
                property real single: 0
                property real flip: 0
                fragmentShader: "../shaders/cinematic-turn.frag.qsb"
            }
        }
    }
    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: root.toggle()
    }

    // ---- the player's controls: symbols in ink, each on its own piece of paper ----
    Item {
        id: hud
        objectName: "cinematicControls"
        anchors.fill: parent
        property real awake: 0
        property point pointer: Qt.point(-1, -1)
        readonly property bool held: line.hovered || line.pressed || over.count > 0
        readonly property bool shown: root.opening <= 0 && root.loaded && (root.ended || !root.playing || awake > 0)
        function wake() { awake = 2500 }
        QtObject { id: over; property int count: 0 }
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 280 } }

        component Symbol: House.KeyboardAction {
            id: symbol
            property string kind: ""
            property url picture: ""
            property real glyph: 23
            focusOnPointer: false
            focusRadius: width / 2
            width: 48; height: 48
            scale: pressed ? .92 : 1
            Behavior on scale { NumberAnimation { duration: 140 } }
            onHoveredChanged: over.count += hovered ? 1 : -1
            onVisibleChanged: if (!visible && hovered) over.count = 0
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: symbol.hovered ? Qt.darker(root.paper, 1.09) : root.paper
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            Loader {
                anchors.fill: parent
                active: symbol.kind.length > 0
                sourceComponent: House.PlayerIcon { kind: symbol.kind; ink: root.ink; iconSize: symbol.glyph }
            }
            Image {
                anchors.centerIn: parent
                width: symbol.glyph; height: width
                sourceSize: Qt.size(width * 2, width * 2)
                source: symbol.picture
            }
        }

        Symbol {
            objectName: "cinematicBack"
            x: 28; y: 24; kind: "back"; accessibleName: qsTr("Back")
            onTriggered: root.leave()
        }
        Symbol {
            objectName: "cinematicMinimize"
            anchors.right: parent.right; anchors.rightMargin: 80; y: 24
            kind: "minimizeToBar"; accessibleName: qsTr("Minimize")
            onTriggered: { root.playing = false; root.record(); root.minimizeRequested() }
        }
        Symbol {
            objectName: "cinematicFullscreen"
            anchors.right: parent.right; anchors.rightMargin: 28; y: 24
            kind: (typeof WindowMode !== "undefined" && !WindowMode.shellWindowed) ? "fullscreenExit" : "fullscreen"
            accessibleName: qsTr("Full screen")
            onTriggered: root.fullscreenRequested()
        }

        Symbol {
            objectName: "cinematicPrevious"
            visible: !root.ended
            anchors.centerIn: parent; anchors.horizontalCenterOffset: -162
            width: 84; height: 84; glyph: 42; kind: "seekBack"; accessibleName: qsTr("Back one line")
            onTriggered: root.step(-1)
        }
        Symbol {
            objectName: "cinematicPlay"
            visible: !root.ended
            anchors.centerIn: parent
            width: 120; height: 120; glyph: 74
            picture: root.playing ? "../../assets/icons/cinematic-pause.svg" : "../../assets/icons/cinematic-play.svg"
            accessibleName: root.playing ? qsTr("Pause") : qsTr("Play")
            onTriggered: root.toggle()
        }
        Symbol {
            objectName: "cinematicNext"
            visible: !root.ended
            anchors.centerIn: parent; anchors.horizontalCenterOffset: 162
            width: 84; height: 84; glyph: 42; kind: "seekForward"; accessibleName: qsTr("Forward one line")
            onTriggered: root.step(1)
        }

        // The chapter is over: one symbol, and a ring that fills before the next one plays.
        Symbol {
            objectName: "cinematicNextChapter"
            visible: root.ended
            anchors.centerIn: parent
            width: 140; height: 140; glyph: 58; kind: "nextEpisode"; accessibleName: qsTr("Next chapter")
            onTriggered: root.playNext()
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
                    c.strokeStyle = root.ink
                    c.arc(width / 2, height / 2, width / 2 - 4, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * filled)
                    c.stroke()
                }
            }
        }

        Symbol {
            objectName: "cinematicSpeed"
            visible: !root.ended
            anchors.right: parent.right; anchors.rightMargin: 28
            anchors.bottom: parent.bottom; anchors.bottomMargin: 76
            kind: root.rate === 1 ? "speed" : ""
            accessibleName: qsTr("Reading speed")
            onTriggered: { const all = [1, 1.25, 1.5, 2, .75]; root.rate = all[(all.indexOf(root.rate) + 1) % all.length] }
            Text {
                anchors.centerIn: parent
                visible: root.rate !== 1
                text: root.rate + "×"
                color: root.ink; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Bold
            }
        }

        component Clock: Text {
            visible: !root.ended
            anchors.bottom: parent.bottom; anchors.bottomMargin: 38
            color: root.ink
            font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold; font.features: ({ "tnum": 1 })
            Rectangle { z: -1; anchors.centerIn: parent; width: parent.width + 18; height: 26; radius: 13; color: root.paper }
        }
        Clock { x: 32; text: Timeline.clock(root.now) }
        Clock { anchors.right: parent.right; anchors.rightMargin: 32; text: "−" + Timeline.clock(root.timeline.total - root.now) }

        Item {
            id: line
            objectName: "cinematicLine"
            visible: !root.ended
            anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 104
            anchors.bottom: parent.bottom; anchors.bottomMargin: 28
            height: 40
            readonly property bool hovered: area.containsMouse
            readonly property bool pressed: area.pressed
            readonly property real at: Timeline.clamp(area.mouseX / Math.max(1, width), 0, 1)
            readonly property int peeked: hovered && root.loaded
                ? root.pages[root.timeline.beats[Timeline.beatAt(root.timeline, at * root.timeline.total)].page].start : -1
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Position in the chapter")
            component Track: Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: line.hovered || line.pressed ? 8 : 4
                radius: height / 2
                color: root.ink
            }
            Track { x: -4; width: parent.width + 8; height: 16; color: root.paper }
            Track { width: parent.width; opacity: .24 }
            Track { width: root.timeline.total ? parent.width * root.now / root.timeline.total : 0 }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: root.seek(line.at * root.timeline.total)
                onPositionChanged: { hud.wake(); if (pressed) root.seek(line.at * root.timeline.total) }
            }
            Rectangle {
                visible: line.peeked >= 0
                width: 212; height: 158; radius: 4; clip: true
                color: root.paper
                border.width: 1; border.color: "#33000000"
                x: Timeline.clamp(line.at * line.width - width / 2, -80, line.width - width + 80)
                anchors.bottom: parent.bottom; anchors.bottomMargin: 50
                Row {
                    anchors.centerIn: parent
                    Repeater {
                        model: line.peeked < 0 ? 0 : root.pages[line.peeked].end - line.peeked + 1
                        Image {
                            required property int index
                            asynchronous: true
                            // Right to left: the page read second sits on the left.
                            source: line.peeked < 0 ? "" : root.pages[root.pages[line.peeked].end - index].src
                            sourceSize.height: 316
                            height: 156
                            fillMode: Image.PreserveAspectFit
                        }
                    }
                }
            }
        }
    }

    // ---- the opening card, on the same paper ----
    Item {
        id: card
        objectName: "cinematicTitle"
        anchors.fill: parent
        readonly property bool shown: root.opening > 0
        visible: opacity > 0
        // There at once, so the chapter never opens on blank paper; it only fades on its way out.
        states: State { when: !card.shown; PropertyChanges { card.opacity: 0 } }
        transitions: Transition { from: ""; NumberAnimation { property: "opacity"; duration: 700 } }
        layer.enabled: visible
        layer.effect: ShaderEffect {
            property size size: Qt.size(card.width, card.height)
            property vector3d camera: Qt.vector3d(0, 0, 1)
            fragmentShader: "../shaders/cinematic-paper.frag.qsb"
        }
        Rectangle { anchors.fill: parent; color: "white" }
        Column {
            anchors.centerIn: parent
            width: parent.width * .7
            Text {
                visible: root.chapterTitle.length > 0
                width: parent.width; horizontalAlignment: Text.AlignHCenter
                text: root.chapterHeading; textFormat: Text.PlainText
                color: "#2b241b"; opacity: .75
                font.family: theme.display; font.pixelSize: 19
            }
            Item {
                visible: root.chapterTitle.length > 0
                width: 240; height: 51
                anchors.horizontalCenter: parent.horizontalCenter
                Rectangle { y: 24; width: parent.width; height: 1; color: "#662b241b" }
                Rectangle { x: 117; y: 21; width: 7; height: 7; rotation: 45; color: "#2b241b" }
            }
            Text {
                width: parent.width; horizontalAlignment: Text.AlignHCenter
                text: root.chapterTitle.length ? root.chapterTitle : root.chapterHeading; textFormat: Text.PlainText
                color: "#2b241b"; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                font.family: theme.display; font.pixelSize: 50
            }
        }
    }
    House.Theme { id: theme }
}
