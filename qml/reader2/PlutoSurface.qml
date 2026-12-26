import QtQuick
import "Reader2Logic.js" as Logic

// The cinematic page is driven by the same canonical text as narration.
Rectangle {
    id: root
    objectName: "plutoReadAlongSurface"
    property var prefs
    property int pixels
    property bool waitingForPage: true
    property int anchor: 0
    property var section: ({})
    property string cause: "programmatic"
    signal relocated(int offset, int page, int pageCount, string cause)
    signal layoutFailed()
    signal chapterStep(int direction)
    property bool paused
    property bool detached
    signal seek(var location)
    signal wake()
    signal toggle()
    signal detach()

    property string href: ""
    property var pages: []
    property var cue: null
    property var sentence: null
    property var current: null
    property var previous: null
    property real elapsed: 0
    property bool resting: false
    readonly property var stock: Logic.narrationStock(prefs?.paper)
    readonly property bool dark: stock.dark
    readonly property color wash: dark ? "#22ffffff" : "#22000000"
    readonly property string dim: dark ? "#858585" : "#777777"
    function texture(color, row, mask = "plain", radius = 0) {
        if (!row) return ""
        return "image://plutoink/" + color.slice(1) + "/" + mask + "/" +
            Math.round(radius * 100) + "/" + row.rev + "/" + row.id
    }
    readonly property int pageWidth: Math.max(160, Math.min(Math.floor(width * .88), Math.min(2000, pixels * 36)))
    readonly property int active: current && !resting && !detached ? current.id : -1
    readonly property int effect: ["Underline","Ink","Focus","Breathe","Magnetic","Ripple","Typewriter"].indexOf(prefs?.motion || "Magnetic")
    readonly property real duration: Math.max(60, cue?.durationMs || 250)
    readonly property real p: Math.min(.999, elapsed / duration)
    readonly property var activeRow: active >= 0
        ? pages[Math.floor(current.y / 640)]?.find(row => row.id === active) : null
    readonly property real q: Math.max(0,(p-.32)/.68)
    readonly property real pulse: p<.32 ? 1-Math.pow(1-p/.32,3) : q<.5 ? 1-2*q*q : 2*(1-q)*(1-q)
    onEffectChanged: {
        previous = null
        elapsed = paused ? duration * .4 : 0
    }

    color: stock.bg
    Image {
        anchors.fill: parent
        fillMode: Image.Tile
        source: {
            const paper = root.prefs?.paper
            const folder = Qt.platform.os === "android" ? "assets:/reader2/"
                : Qt.resolvedUrl("../../resources/reader2/").toString()
            if (paper === "parchment") return folder + "parchment.jpg"
            if (paper !== "glossy" && Logic.readAlongPapers.includes(paper))
                return folder + "papers/" + paper + ".jpg"
            return ""
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: root.prefs?.paper === "glossy"
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#248392ae" }
            GradientStop { position: .31; color: "#b0ffffff" }
            GradientStop { position: 1; color: "#228392ae" }
        }
    }
    clip: true
    function reset() {
        reflow.stop()
        scroll.stop()
        href = ""
        section = ({})
        pages = []
        current = null
        previous = null
        cue = null
        sentence = null
        resting = true
        waitingForPage = true
        PlutoReadAlong.reset()
    }
    function openChapter(path, offset, reason) {
        cue = null
        sentence = null
        resting = true
        anchor = offset
        cause = reason
        if (contains(path, offset) && pages.length) {
            goTo(anchor, cause)
            return
        }
        href = path
        section = PlutoReadAlong.section(path, offset)
        waitingForPage = true
        current = null
        previous = null
        pages = []
        scroll.stop()
        reflow.restart()
    }
    function contains(path, offset) {
        return href === path && offset >= section.start && offset < section.end
    }
    function paint(value, force) {
        if (detached) return
        if (!contains(value.spineHref, value.word.start))
            openChapter(value.spineHref, value.word.start, "narration")
        anchor = value.word.start
        cause = "narration"
        cue = value
        sentence = value.sentence
        resting = false
        elapsed = paused ? duration * .4 : 0
        if (!waitingForPage && pages.length) follow(force)
    }
    function render() {
        if (href && prefs) {
            waitingForPage = true
            PlutoReadAlong.layout(href, anchor, pageWidth, pixels, prefs.typeface)
        }
    }
    function report(offset, y, reason) {
        relocated(offset, Math.floor(Math.max(0, y) / 640), pages.length, reason)
    }
    function scrollToWord(word, force) {
        const offset = word.y - list.contentY
        if (force || offset < height*.24 || offset > height*.64) {
            const target = Math.max(-list.headerItem.height,
                Math.min(word.y-height*.42, pages.length*640+list.footerItem.height-height))
            scroll.stop()
            if (force || Math.abs(target-list.contentY)>height) list.contentY = target
            else {
                scroll.to = target
                scroll.start()
            }
        }
    }
    function goTo(offset, reason) {
        const word = PlutoReadAlong.locate(offset)
        if (word.id === undefined) return
        if (offset <= section.start)
            list.contentY = -list.headerItem.height
        else
            scrollToWord(word, true)
        report(offset, word.y, reason)
    }
    function follow(force) {
        if (!cue || detached) return
        previous = force ? null : current
        const next = PlutoReadAlong.locate(cue.word.start)
        if (next.id === undefined) {
            resting = true
            return
        }
        current = next
        scrollToWord(current, force)
        report(cue.word.start, next.y, "narration")
    }
    function reportScroll() {
        if (waitingForPage || !pages.length) return
        const y = Math.max(0, list.contentY + height * .24)
        const page = Math.min(pages.length - 1, Math.floor(y / 640))
        const rows = pages[page]
        if (!rows?.length) return
        const row = rows.find(word => word.y + word.h >= y - page * 640) || rows[rows.length - 1]
        anchor = row.start
        cause = "manual"
        report(anchor, y, cause)
    }
    function step(direction) {
        if (waitingForPage || !pages.length) return
        if ((direction < 0 && list.atYBeginning) || (direction > 0 && list.atYEnd)) {
            const next = direction > 0 ? section.end : section.start - 1
            if (next >= 0 && next < section.length) {
                detach()
                openChapter(href, next, "manual")
            } else {
                chapterStep(direction)
            }
            return
        }
        detach()
        scroll.stop()
        list.contentY = Math.max(-list.headerItem.height,
            Math.min(list.contentY + direction * height * .8, pages.length * 640 + list.footerItem.height - height))
        reportScroll()
    }
    function jump(row) {
        seek({spineHref:href, canonicalStart:row.start, canonicalEnd:row.end})
    }
    Component.onDestruction: PlutoReadAlong.reset()
    Connections {
        target: PlutoReadAlong
        function onReady(href, start, rows) {
            if (href !== root.href || (start >= 0 && start !== root.section.start)) return
            root.pages = rows
            root.current = null
            root.waitingForPage = false
            if (!rows.length) {
                root.layoutFailed()
                return
            }
            if (root.cue && !root.detached) root.follow(true)
            else root.goTo(root.anchor, root.cause)
        }
    }
    Timer { id: reflow; interval: 180; onTriggered: root.render() }
    onPageWidthChanged: reflow.restart()
    onPixelsChanged: reflow.restart()
    readonly property string family: prefs?.typeface || "Georgia"
    onFamilyChanged: reflow.restart()
    onHeightChanged: if (current && !detached) follow(true)
    FrameAnimation {
        running: root.active >= 0 && !!root.cue && !root.paused && root.elapsed < root.duration
        onTriggered: root.elapsed = Math.min(root.duration, root.elapsed + frameTime * 1000)
    }
    NumberAnimation { id: scroll; target: list; property: "contentY"; duration: 330; easing.type: Easing.OutCubic }
    activeFocusOnTab: true
    HoverHandler { onPointChanged: root.wake() }
    TapHandler { onDoubleTapped: root.toggle() }
    ListView {
        id: list
        anchors.fill: parent
        boundsBehavior: Flickable.StopAtBounds
        model: root.pages
        header: Item { height: root.height*.20 }
        footer: Item { height: root.height*.58 }
        onMovementStarted: {
            scroll.stop()
            root.detach()
        }
        onMovementEnded: root.reportScroll()
        delegate: Item {
            id: sheet
            required property var modelData
            width: list.width
            readonly property int margin: Math.round((width-root.pageWidth)/2)
            height: 640
            Repeater {
                model: sheet.modelData
                delegate: Item {
                    id: base
                    required property var modelData
                    readonly property bool live: modelData.id === root.active
                    readonly property bool ripple: root.effect === 5 && root.activeRow != null
                        && modelData.paragraph === root.activeRow.paragraph
                        && Math.abs(modelData.id - root.active) <= 2
                    readonly property real wave: ripple
                        ? Math.max(0, 1 - Math.abs(modelData.id - root.active - root.p) / 1.85) : 0
                    readonly property bool dimmed: root.effect === 2 && root.active >= 0 && !live
                        && (!root.sentence || modelData.end <= root.sentence.start
                            || modelData.start >= root.sentence.end)
                    x: sheet.margin + modelData.x
                    y: modelData.y
                    width: modelData.w
                    height: modelData.h
                    Image {
                        anchors.fill: parent
                        cache: false
                        source: root.texture(base.dimmed ? root.dim : root.stock.fg, base.modelData)
                        visible: !base.live || root.effect === 0 || root.effect === 5
                        opacity: base.ripple ? .7 + .3 * base.wave : 1
                        transform: Translate { y: -.19 * root.pixels * base.wave * base.wave }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.jump(base.modelData)
                    }
                }
            }
        }
        Item {
            id: word
            parent: list.contentItem
            z: 2
            visible: !!root.activeRow && root.effect !== 0 && root.effect !== 5
            x: Math.round((list.width - root.pageWidth) / 2) + (root.current?.x || 0)
            y: root.current?.y || 0
            width: root.current?.w || 0
            height: root.current?.h || 0

            readonly property bool ink: root.effect === 1
            readonly property bool spotlight: root.effect === 2
            readonly property bool magnetic: root.effect === 4
            readonly property bool typing: root.effect === 6
            readonly property real padding: ink ? .09 * root.pixels : 0
            readonly property real growth: root.effect === 3
                ? Math.min(.21, 12 / Math.max(width, 1)) * (.32 + .68 * root.pulse) : 0
            readonly property real blur: spotlight ? Math.round(100 + 500 * root.pulse) / 100 : .28 * root.pixels
            readonly property real shadowPad: Math.ceil(3 * blur) / 2
            readonly property var cuts: root.activeRow?.cuts || [0, 0]
            readonly property int letter: Math.floor(root.p * (cuts.length - 1))
            readonly property real revealed: cuts[letter + 1]
            transform: [
                Scale {
                    origin.x: word.width * .5
                    origin.y: word.height * .62
                    xScale: 1 + word.growth
                    yScale: xScale
                },
                Translate { y: word.magnetic ? -(.19 + .12 * root.pulse) * root.pixels : 0 }
            ]

            Image {
                visible: word.magnetic || word.spotlight
                source: visible ? root.texture(root.dark ? "#ffffff" : "#000000",
                                               root.activeRow, "shadow", word.blur) : ""
                cache: false
                x: -word.shadowPad
                y: -word.shadowPad + (word.magnetic ? .22 * root.pixels : 0)
                width: word.width + 2 * word.shadowPad
                height: word.height + 2 * word.shadowPad
                opacity: root.dark ? 8 / 15 : 4 / 15
            }
            Rectangle {
                visible: word.ink
                x: -word.padding
                width: word.width + 2 * word.padding
                height: word.height
                radius: .12 * root.pixels
                color: root.wash
            }
            Image {
                anchors.fill: parent
                visible: !word.typing
                source: visible ? root.texture(root.stock.fg, root.activeRow,
                    word.spotlight ? "stroke" : "plain", word.spotlight ? .025 * root.pixels : 0) : ""
            }
            Item {
                visible: word.ink || word.typing
                clip: true
                x: -word.padding
                width: word.ink ? (word.width + 2 * word.padding) * root.p : word.revealed
                height: word.height
                Rectangle {
                    visible: word.ink
                    width: word.width + 2 * word.padding
                    height: word.height
                    radius: .12 * root.pixels
                    color: root.stock.fg
                }
                Image {
                    x: word.padding
                    width: word.width
                    height: word.height
                    source: parent.visible ? root.texture(word.ink ? root.stock.bg : root.stock.fg, root.activeRow) : ""
                }
            }
            Item {
                visible: word.typing
                x: word.revealed
                width: word.width - x
                height: word.height
                clip: true
                Image {
                    x: -parent.x
                    width: word.width
                    height: word.height
                    opacity: .28
                    source: parent.visible ? root.texture(root.stock.fg, root.activeRow) : ""
                }
            }
            Rectangle {
                visible: word.typing
                x: word.cuts[word.letter]
                width: word.revealed - x
                height: Math.max(1, Math.round(root.pixels / 16))
                y: word.height - height
                color: root.stock.fg
            }
        }
        Rectangle {
            parent: list.contentItem
            visible: root.effect===0 && root.active>=0
            readonly property var a: root.previous
            readonly property var b: root.current
            readonly property real t: a && b && Math.abs(a.y+a.h-b.y-b.h)<4
                                      ? Math.min(1,1.24*(1-Math.pow(1-root.p,3))) : 1
            radius: 1
            x: Math.round((list.width-root.pageWidth)/2)+(a?.x || 0)*(1-t)+(b?.x || 0)*t
            y: (b?.y || 0)+(b?.h || 0)+2
            width: (a?.w || 0)*(1-t)+(b?.w || 0)*t
            height: 2
            color: root.stock.fg
        }
    }
}
