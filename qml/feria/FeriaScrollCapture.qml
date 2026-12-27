pragma ComponentBehavior: Bound
import QtQuick
import QtWebEngine

// The only page operations are measuring and scrolling the top-level viewport.
// The renderer runs in the isolated application world. Image bytes stay native.
QtObject {
    id: capture
    required property var panel
    required property Item surface
    readonly property var job: panel.job
    property int epoch: 0
    property bool running: false
    property var initial: null
    property var columns: []
    property var rows: []
    property int index: 0
    property int attempts: 0
    readonly property int count: columns.length * rows.length
    readonly property string progress: count ? "Capturing " + (index + 1) + " of " + count + "…" : "Measuring page…"
    readonly property string changedPage: "The page moved or changed size. The visible area is still available."
    readonly property string tooLarge: "This page is too large. Capture the visible area or use Print."
    readonly property string measure: `const root = document.scrollingElement
        if (!root) return null
        return {x: scrollX, y: scrollY, width: root.scrollWidth, height: root.scrollHeight,
            visibleWidth: root.clientWidth, visibleHeight: root.clientHeight,
            viewportWidth: innerWidth, viewportHeight: innerHeight, scale: devicePixelRatio,
            rtl: getComputedStyle(root).direction === 'rtl'}`

    function execute(script, callback) {
        const step = epoch
        if (!running || !panel.current || !job) return
        if (!panel.owner.evaluateJavaScript(script, function(result) {
            if (!capture || !capture.running || capture.epoch !== step || !capture.panel.current) return
            callback(result)
        }, WebEngineScript.ApplicationWorld)) abort("Couldn’t measure this page.")
    }
    function start() {
        if (!panel.ready || !panel.visible || !panel.owner.settings.javascriptEnabled || running || job.fullPage) return
        panel.resetSelection()
        ++epoch
        index = 0
        running = true
        execute("(() => {" + measure + "})()", prepare)
    }

    // Overlap neighboring views and join them in the overlap's middle. This
    // keeps smaller sticky headers and edges out of the interior of the image.
    function slices(length, visible, limit) {
        const scale = initial.scale
        const span = Math.min(limit, Math.round(visible * scale))
        const max = Math.max(0, length - visible)
        const steps = Math.ceil(max / Math.max(1, Math.floor(visible * 0.68)))
        if (!span || steps >= 48) return []
        let result = []
        let left = 0
        for (let n = 0; n <= steps; ++n) {
            const at = steps ? Math.round(max * n / steps) : 0
            const next = n === steps ? at : Math.round(max * (n + 1) / steps)
            // Round each edge once in document pixels. Adding the rounded
            // viewport to a rounded offset creates a seam at fractional zoom.
            const edge = !steps ? span : n === steps ? Math.round(length * scale)
                : Math.round((at + next + visible) * scale / 2)
            result.push({scroll: at, start: left, end: edge, length: edge - left})
            left = edge
        }
        return result
    }
    function prepare(g) {
        if (!g || ![g.width, g.height, g.visibleWidth, g.visibleHeight, g.viewportWidth, g.viewportHeight, g.scale]
            .every(value => Number.isFinite(value) && value > 0)) return abort("Couldn’t measure this page.")
        const tolerance = Math.max(2, g.scale)
        if (Math.abs(g.viewportWidth * g.scale - job.pixels.width) > tolerance
            || Math.abs(g.viewportHeight * g.scale - job.pixels.height) > tolerance) return abort(changedPage)
        if (g.width <= g.visibleWidth && g.height <= g.visibleHeight)
            return abort("The entire page is already visible.")
        initial = g
        columns = slices(g.width, g.visibleWidth, job.pixels.width)
        rows = slices(g.height, g.visibleHeight, job.pixels.height)
        if (!count || count > 48 || !job.beginDocument(columns[columns.length - 1].end,
                rows[rows.length - 1].end)) return abort(tooLarge)
        move()
    }
    function column() { return columns[index % columns.length] }
    function row() { return rows[Math.floor(index / columns.length)] }
    function move() {
        attempts = 0
        const left = column().scroll - (initial.rtl ? initial.width - initial.visibleWidth : 0)
        const top = row().scroll
        // Double animation frame allows Chromium to commit the newly visible
        // content. The marker belongs to this document only.
        execute(`(() => {
            document.__feriaGrab = {id: ${epoch}, painted: false}
            const visit = document.__feriaGrab
            window.scrollTo({left: ${left}, top: ${top}, behavior: 'instant'})
            requestAnimationFrame(() => requestAnimationFrame(() => { visit.painted = true }))
            return true
        })()`, ok => { if (ok === true) settle.restart(); else abort(changedPage) })
    }
    function check() {
        execute(`(() => {
            if (document.__feriaGrab?.id !== ${epoch}) return null
            if (!document.__feriaGrab.painted) return false
            ${measure}
        })()`, g => {
            if (g === false && ++attempts < 40) { settle.restart(); return }
            if (!stable(g)) return abort(changedPage)
            const col = column()
            const line = row()
            const x = g.x + (initial.rtl ? g.width - g.visibleWidth : 0)
            const source = Qt.rect(Math.min(job.pixels.width - col.length, Math.max(0, col.start - Math.round(x * g.scale))),
                                   Math.min(job.pixels.height - line.length, Math.max(0, line.start - Math.round(g.y * g.scale))),
                                   col.length, line.length)
            if (!job.grabTile(source, Qt.point(col.start, line.start))) abort(changedPage)
        })
    }
    function stable(g) {
        return g && ["width", "height", "visibleWidth", "visibleHeight", "scale", "rtl"]
            .every(key => initial[key] === g[key])
            && Math.abs(g.x + (g.rtl ? g.width - g.visibleWidth : 0) - column().scroll) <= 1
            && Math.abs(g.y - row().scroll) <= 1
    }
    function completeTile(ok) {
        if (!running || !panel.current) return
        if (!ok) return abort(changedPage)
        execute("(() => {" + measure + "})()", g => {
            if (!stable(g)) return abort(changedPage)
            if (index + 1 < count) { ++index; move(); return }
            if (!job.showDocument(surface)) return abort("Couldn’t preview the full page.")
            finish()
        })
    }
    function finish() {
        settle.stop()
        const source = panel.owner
        if (initial && source && !source.loading && !source.closingSession && !source.rendererLost
                && source.navigationGeneration === panel.documentId && String(source.url) === panel.address) {
            source.evaluateJavaScript(`(() => {
                if (document.__feriaGrab?.id !== ${epoch}) return
                delete document.__feriaGrab
                window.scrollTo({left: ${initial.x}, top: ${initial.y}, behavior: 'instant'})
            })()`, null, WebEngineScript.ApplicationWorld)
        }
        ++epoch
        initial = null
        columns = []
        rows = []
        running = false
    }
    function abort(reason) {
        if (!running) return
        if (job) job.cancelDocument()
        finish()
        panel.problem = reason || ""
    }
    property Connections response: Connections {
        target: capture.running ? capture.job : null
        function onTileReady(ok) { capture.completeTile(ok) }
    }
    property Timer settle: Timer { interval: 64; onTriggered: capture.check() }
    property Timer timeout: Timer {
        interval: 30000
        running: capture.running
        onTriggered: capture.abort("The page took too long. Try capturing the visible area.")
    }
}
