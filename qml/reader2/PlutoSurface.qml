import QtQuick

// Only instantiated by the development Read Along switch. Foliate continues to
// own location/CFI events while this view follows the same canonical offsets.
Rectangle {
    id: root
    objectName: "plutoReadAlongSurface"
    property var prefs
    property int pixels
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
    readonly property bool dark: prefs?.paper !== "white"
    readonly property color gold: dark ? "#ebbf78" : "#995800"
    readonly property int pageWidth: Math.max(160, Math.min(Math.floor(width * .88), pixels * 36))
    readonly property int active: current && !resting ? current.id : -1
    readonly property int effect: ["Underline","Ink","Focus","Breathe","Magnetic","Ripple","Typewriter"].indexOf(prefs?.motion || "Magnetic")
    readonly property real p: Math.min(1, elapsed / Math.max(1, cue?.durationMs || 1))
    readonly property real light: Math.min(1, Math.max(0, ((cue?.durationMs || 0) + 430 - elapsed)/150))
    readonly property real q: Math.max(0,(p-.32)/.68)
    readonly property real pulse: p<.32 ? 1-Math.pow(1-p/.32,3) : q<.5 ? 1-2*q*q : 2*(1-q)*(1-q)

    color: dark ? "#161719" : "#ffffff"
    visible: pages.length > 0 && current !== null
    clip: true
    function paint(value) {
        cue = value
        sentence = value.sentence
        resting = false
        elapsed = 0
        if (href !== value.spineHref) {
            href = value.spineHref
            pages = []
            current = null
            reflow.stop()
            // The QML handler and native chapter capture share paintRequested.
            // Wait until both have returned before requesting the new layout.
            Qt.callLater(root.render)
        } else if (pages.length) {
            follow(false)
        }
    }
    function render() {
        if (href && prefs)
            PlutoReadAlong.layout(href, pageWidth, pixels, prefs.typeface, dark)
    }
    function follow(force) {
        if (!cue) return
        previous = force ? null : current
        const next = PlutoReadAlong.locate(cue.word.start)
        current = next.id === undefined ? null : next
        if (!current || detached) return
        const offset = current.y - list.contentY
        if (force || offset < height*.24 || offset > height*.64) {
            const target = Math.max(-list.headerItem.height,
                          Math.min(current.y-height*.42, pages.length*640+list.footerItem.height-height))
            scroll.stop()
            if (force || Math.abs(target-list.contentY)>height) list.contentY = target
            else {
                scroll.to = target
                scroll.start()
            }
        }
    }
    function jump(row) {
        seek({spineHref:href, canonicalStart:row.start, canonicalEnd:row.end})
    }
    Component.onDestruction: PlutoReadAlong.reset()
    Connections {
        target: PlutoReadAlong
        function onReady(rows) {
            root.pages = rows
            if (rows.length) root.follow(true)
        }
    }
    Timer { id: reflow; interval: 180; onTriggered: root.render() }
    onPageWidthChanged: reflow.restart()
    onPixelsChanged: reflow.restart()
    onDarkChanged: reflow.restart()
    readonly property string family: prefs?.typeface || "Georgia"
    onFamilyChanged: reflow.restart()
    onHeightChanged: if (current) follow(true)
    FrameAnimation {
        running: root.visible && !root.paused && !root.detached && !root.resting
        onTriggered: {
            root.elapsed += frameTime * 1000
            if (root.elapsed > root.cue.durationMs + 430) root.resting = true
        }
    }
    NumberAnimation { id: scroll; target: list; property: "contentY"; duration: 330; easing.type: Easing.OutCubic }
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
        delegate: Item {
            id: sheet
            required property var modelData
            width: list.width
            readonly property int margin: Math.round((width-root.pageWidth)/2)
            height: 640
            Repeater {
                model: sheet.modelData
                delegate: Item {
                    id: word
                    required property var modelData
                    readonly property int k: modelData.id
                    readonly property string texture: modelData.rev+"/"+k
                    readonly property real grow: live ? .16*(.18+.82*pulse) : 0
                    readonly property int growX: Math.round(Math.min(4,Math.round(width)*grow))
                    readonly property int growY: Math.round(Math.round(height)*(1+grow))-Math.round(height)
                    readonly property bool live: k===root.active
                    readonly property bool ripple: effect===5 && root.active>=0 && Math.abs(k-root.active)<=2
                    readonly property real wave: ripple ? Math.pow(Math.max(0,1-Math.abs(k-root.active-p)/1.85),2) : 0
                    readonly property int letter: Math.min(modelData.cuts.length-2,Math.floor((live ? p : 0)*(modelData.cuts.length-1)))
                    readonly property real a: modelData.cuts[letter]
                    readonly property real b: modelData.cuts[letter+1]
                    x:sheet.margin+modelData.x; y:modelData.y; width:modelData.w; height:modelData.h
                    opacity: effect===2 && root.sentence && !root.paused && (modelData.end<=root.sentence.start || modelData.start>=root.sentence.end) ? .4 : 1
                    Behavior on opacity { NumberAnimation { duration:180; easing.type:Easing.OutCubic } }
                    z: live ? 1 : 0
                    Image {
                        visible: word.live && (effect===2 || effect===4)
                        source: visible ? "image://plutoink/glow/"+word.texture : ""
                        width: word.width+10; height:word.height+10; x:-5; y:effect===4 ? -2 : -5
                        opacity: (.4+.6*pulse)*(effect===2?root.light:1)
                    }
                    Rectangle {
                        visible: word.live && effect===1
                        x:-1; y:-1; width:word.width+2; height:word.height+2
                        radius:4; color:"#554531"
                    }
                    Image {
                        anchors.fill:parent
                        cache: false
                        source: (word.ripple && word.wave>=.04 ? "image://plutoink/warm/" : "image://plutoink/white/")+word.texture
                        visible: !word.live || effect===0 || effect===1 || effect===6 || (effect===2 && root.light<1)
                        opacity: word.live && effect===6 ? .28 : word.live && effect===2 ? 1-root.light : 1
                        transform: Translate { y:-Math.round(5*word.wave) }
                    }
                    Image {
                        visible: word.live && effect>=2 && effect<=5
                        source: visible ? "image://plutoink/gold/"+word.texture : ""
                        width:word.width+(effect===3 ? word.growX : 0)
                        height:word.height+(effect===3 ? word.growY : 0)
                        x: effect===3 ? -Math.floor(word.growX/2) : 0
                        y: effect===4 ? -Math.round(3+3*pulse) : effect===3 ? -Math.round(word.growY*.62) : -Math.round(5*word.wave)
                        opacity: effect===2 ? root.light : 1
                    }
                    Image {
                        visible: word.live && effect===2
                        anchors.fill: parent
                        source: visible ? "image://plutoink/bold/"+word.texture : ""
                        opacity: .28*pulse*root.light
                    }
                    Item {
                        visible: word.live && (effect===1 || effect===6)
                        clip:true
                        x:effect===1?-1:0
                        width:effect===1 ? (word.width+2)*p : word.a
                        height:word.height+2
                        Rectangle {
                            visible:effect===1; width:word.width+2; height:word.height+2
                            y:-1; radius:4; color:gold
                        }
                        Image {
                            width:word.width;height:word.height;x:effect===1?1:0
                            source: parent.visible ? "image://plutoink/"+(effect===1?"dark/":"white/")+word.texture : ""
                        }
                    }
                    Item {
                        visible: word.live && effect===6
                        x:word.a; width:Math.max(0,word.b-word.a);height:word.height+3;clip:true
                        Image { x:-word.a;width:word.width;height:word.height;source:parent.visible?"image://plutoink/gold/"+word.texture:"" }
                        Rectangle { width:parent.width; height:2; color:gold; y:word.height }
                    }
                    MouseArea { anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:root.jump(word.modelData) }
                }
            }
        }
        Rectangle {
            parent: list.contentItem
            visible: root.effect===0 && root.active>=0
            readonly property var a: root.previous
            readonly property var b: root.current
            readonly property real t: a && b && a.id===b.id-1 && Math.abs(a.y-b.y)<3
                                      ? Math.min(1,1.24*(1-Math.pow(1-root.p,3))) : 1
            radius: 1
            x: Math.round((list.width-root.pageWidth)/2)+(a?.x || 0)*(1-t)+(b?.x || 0)*t
            y: (b?.y || 0)+(b?.h || 0)+1
            width: (a?.w || 0)*(1-t)+(b?.w || 0)*t
            height: 2
            color: root.gold
        }
    }
}
