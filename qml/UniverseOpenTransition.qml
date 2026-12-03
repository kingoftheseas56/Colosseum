import QtQuick

Item {
    id: transition

    property string universeName: ""
    property string routeKey: ""
    property Item spine: null
    property Item origin: null
    property int ticket: 0
    property string phase: ""
    property var dispatch: null
    property var pickerReturn: null
    property int frameSwaps: 0
    readonly property Window renderWindow: transition.Window.window
    readonly property bool needsFrame: !!renderWindow && renderWindow.visible
        && renderWindow.visibility !== Window.Minimized
    readonly property bool active: phase !== ""
    readonly property bool failed: phase === "failed"
    readonly property bool inline: !!spine && spine.visible && spine.openingArtworkInView === true

    function begin(name, key, row, returnFocus, load, pick) {
        if (active && !failed && routeKey === key) return
        ticket++
        universeName = name
        routeKey = key
        spine = row
        origin = returnFocus
        dispatch = load
        pickerReturn = pick || null
        frameSwaps = 0
        phase = "waiting"
        requestFrame()
    }

    function requestFrame() {
        if (phase !== "waiting") return
        if (needsFrame)
            renderWindow.update()
        else
            Qt.callLater(start, ticket)
    }

    function start(expected) {
        if (ticket !== expected || phase !== "waiting") return
        const load = dispatch
        phase = "loading"
        dispatch = null
        load(expected)
    }

    function finish(expected) {
        if (ticket === expected && phase === "loading") cancel()
    }

    function fail(expected) {
        if (ticket === expected && phase === "loading") phase = "failed"
    }

    function cancel(expected) {
        if (expected !== undefined && expected !== ticket) return
        ticket++
        phase = ""
        spine = null
        origin = null
        universeName = ""
        routeKey = ""
        dispatch = null
        pickerReturn = null
    }

    onNeedsFrameChanged: requestFrame()

    Connections {
        target: transition.renderWindow
        enabled: transition.phase === "waiting"
        function onFrameSwapped() {
            // The first queued swap can belong to the frame already rendering
            // when activation arrived. Queue the route after the following swap.
            if (++transition.frameSwaps >= 2)
                Qt.callLater(transition.start, transition.ticket)
            else
                transition.requestFrame()
        }
    }
}
