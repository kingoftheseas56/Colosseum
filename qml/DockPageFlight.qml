// A minimized page folds into its title on the dock, and grows back out of it.
// Also keeps the picture of each page as it was left, for the dock's previews.
import QtQuick

Item {
    id: flight
    objectName: "dockPageFlight"
    property Item page                        // what gets photographed
    property var landingItem: id => null      // the cover on the dock a session lands on
    property var coverFor: id => ""
    property bool available: true             // false where pages do not fly: phones and TVs
    visible: busy                             // never lies over the window while nothing is moving
    property bool reducedMotion: false
    property bool surfaceReady: true          // the reopened page has something to show
    property var pictures: ({})               // session id -> grab result; holding it keeps its url alive
    property int revision: 0
    property string sessionId: ""
    property string landingId: ""             // hide this cover while its page is on the way
    readonly property bool busy: phase !== ""
    property string phase: ""                 // "", photographing, landing, rising, holding
    property real fold: 0                     // 0 fills the window, 1 sits on the dock
    property var leave: null
    property int ticket: 0

    function pictureUrl(id) {
        return revision >= 0 && pictures[id] ? pictures[id].url : ""
    }
    function keepOnly(ids) {
        const kept = {}
        let dropped = false
        for (const id in pictures) {
            if (ids.indexOf(id) >= 0) kept[id] = pictures[id]
            else dropped = true
        }
        if (!dropped) return
        pictures = kept
        revision++
    }

    // Photograph the page, then call `done` to take it down, then fold the photo into the dock.
    // False means nothing was started and the caller should minimize plainly.
    // `frame` is a picture the caller already has: a film drawn outside this scene.
    function park(id, done, frame) {
        if (phase === "photographing") return sessionId === id
        if (busy) finish()
        if (!id || !page || !available) return false
        const turn = ++ticket
        const others = Object.assign({}, pictures)
        delete others[id]          // last time's photo must not land in place of this one
        pictures = others
        sessionId = id
        leave = done
        phase = "photographing"
        const keep = picture => {
            const next = Object.assign({}, flight.pictures)
            next[id] = picture
            flight.pictures = next
            flight.revision++
            flight.fold = 0
        }
        if (frame) {
            keep({ url: frame })
            patience.restart()
            if (reducedMotion || photo.ready) land()
            return true
        }
        const size = Qt.size(960, Math.max(1, Math.round(960 * page.height / Math.max(1, page.width))))
        const started = page.grabToImage(result => {
            if (turn !== flight.ticket || flight.phase !== "photographing") return
            keep(result)
            if (flight.reducedMotion || photo.ready) flight.land()
        }, size)
        if (!started) { phase = ""; leave = null; return false }
        patience.restart()
        return true
    }
    function land() {
        if (phase !== "photographing") return
        patience.stop()
        const go = leave
        leave = null
        const folds = !reducedMotion && photo.ready
        phase = folds ? "landing" : ""
        landingId = folds ? sessionId : ""
        if (go) go()
        if (folds) { breath.frames = 0; breath.start() }
    }

    // Grow the page out of the dock; `open` runs once it fills the window.
    function raise(id, open) {
        if (busy) finish()
        if (reducedMotion || !available || !pictures[id] || !landingItem(id)) return false
        ++ticket
        sessionId = id
        leave = open
        fold = 1
        landingId = id
        phase = "rising"
        rising.restart()
        return true
    }
    function finish() {
        const go = leave
        ++ticket
        leave = null
        patience.stop(); settle.stop(); breath.stop(); folding.stop(); rising.stop(); fade.stop()
        phase = ""
        landingId = ""
        shell.opacity = 1
        if (go) go()
    }

    // A window that stops drawing never delivers the photo. Minimize anyway.
    Timer { id: patience; interval: 250; onTriggered: flight.land() }
    // Taking a page down can hold the window for a second. Fold once it draws again, or the pause
    // swallows the motion.
    FrameAnimation {
        id: breath
        property int frames: 0
        onTriggered: if (++frames > 2) { stop(); folding.restart() }
    }
    NumberAnimation {
        id: folding
        target: flight; property: "fold"; from: 0; to: 1
        duration: 340; easing.type: Easing.InOutCubic
        onFinished: flight.finish()
    }
    NumberAnimation {
        id: rising
        target: flight; property: "fold"; from: 1; to: 0
        duration: 260; easing.type: Easing.OutCubic
        onFinished: {
            const go = flight.leave
            flight.leave = null
            flight.phase = "holding"
            flight.landingId = ""
            settle.beats = 0
            settle.restart()
            if (go) go()
        }
    }
    // Keep the photo up until the real page has drawn, so reopening never flashes a loading screen.
    Timer {
        id: settle
        property int beats: 0
        interval: 60
        repeat: true
        onTriggered: {
            beats++
            if (beats < 2 || (!flight.surfaceReady && beats < 20)) return
            stop()
            fade.restart()
        }
    }
    NumberAnimation {
        id: fade
        target: shell; property: "opacity"; from: 1; to: 0; duration: 140
        onFinished: flight.finish()
    }

    MouseArea {   // the page is on its way; a stray click must not hit what is underneath
        anchors.fill: parent
        enabled: flight.phase === "rising" || flight.phase === "landing"
        visible: enabled
        hoverEnabled: true
    }
    Item {
        id: shell
        objectName: "dockFlightPage"
        visible: flight.phase === "landing" || flight.phase === "rising" || flight.phase === "holding"
        readonly property rect dock: {
            flight.fold        // the dock may still be widening: aim at where the cover is now
            const item = flight.busy ? flight.landingItem(flight.sessionId) : null
            return item ? item.mapToItem(flight, 0, 0, item.width, item.height)
                        : Qt.rect(flight.width / 2, flight.height, 30, 30)
        }
        x: dock.x * flight.fold
        y: dock.y * flight.fold
        width: flight.width + (dock.width - flight.width) * flight.fold
        height: flight.height + (dock.height - flight.height) * flight.fold

        DockPagePhoto {
            id: photo
            anchors.fill: parent
            radius: 8 * Math.min(1, flight.fold * 4)
            source: flight.busy ? flight.pictureUrl(flight.sessionId) : ""
            onReadyChanged: if (ready && flight.phase === "photographing") Qt.callLater(flight.land)
        }
        RoundedPosterImage {
            id: cover
            anchors.fill: parent
            radius: photo.radius
            revealDuration: 0
            decodeSize: Qt.size(240, 360)
            opacity: ready ? Math.max(0, Math.min(1, (flight.fold - 0.6) / 0.35)) : 0
            visible: opacity > 0
            sources: flight.busy && flight.coverFor(flight.sessionId) ? [flight.coverFor(flight.sessionId)] : []
        }
    }
}
