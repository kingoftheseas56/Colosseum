import QtQuick

Item {
    id: timing
    visible: false
    required property var diary
    required property var browser
    readonly property bool capturing: !!diary && diary.performanceRecording === true
    property string sessionId: ""
    property int nextAttemptId: 0
    property var attempt: null

    function record(phase) {
        const launch = attempt
        if (!launch || !capturing) return
        diary.record("feriaSiteOpen", {
            action: phase, provider: launch.provider, attemptId: launch.id,
            startMs: launch.startMs, durationMs: Math.max(0, diary.nowMs() - launch.startMs),
            mode: launch.mode
        })
    }
    function begin(provider, startMs) {
        if (!capturing || !(startMs >= 0)) return false
        finish("superseded")
        attempt = { id: ++nextAttemptId, provider: provider, startMs: startMs, mode: "",
                    loading: false, shown: false, document: false, probe: null }
        record("site-click")
        deadline.restart()
        return true
    }
    function opened(id, retained) {
        if (!attempt) return
        if (!id) { finish("open-failed"); return }
        attempt.mode = retained ? "retained" : "new"
        record("space-opened")
        sessionId = id
        observe()
    }
    function reset() {
        attempt = null
        sessionId = ""
        deadline.stop()
        retry.stop()
    }
    function finish(phase) {
        if (!attempt) return
        record(phase)
        reset()
    }
    function observe() {
        const launch = attempt
        const view = browser
        if (!launch || !view || !capturing) return
        if (view.loadActive && !launch.loading) {
            launch.loading = true
            record("loading")
        }
        if (view.visible && !launch.shown) {
            launch.shown = true
            record("view-visible")
        }
        if (!view.documentReady || view.rendererLost) return
        if (!launch.document) {
            launch.document = true
            record("document-ready")
        }
        if (!view.visible || (launch.probe && launch.probe.generation === view.navigationGeneration)) return

        // A visible view and a responsive document provide a common readiness
        // boundary for all providers, including a resumed, already-loaded view.
        const probe = { generation: view.navigationGeneration }
        launch.probe = probe
        const accepted = view.evaluateJavaScript(
            "document.visibilityState === 'visible' && document.readyState !== 'loading' && !!document.body && document.body.childElementCount > 0",
            function(ready) {
                if (timing.attempt !== launch || launch.probe !== probe || timing.browser !== view
                        || view.navigationGeneration !== probe.generation) return
                launch.probe = null
                if (ready === true && view.visible && view.documentReady && !view.rendererLost)
                    timing.finish("browser-ready")
                else if (view.visible)
                    retry.restart()
            })
        if (!accepted) {
            launch.probe = null
            retry.restart()
        }
    }

    onCapturingChanged: if (!capturing) reset()
    onBrowserChanged: {
        if (attempt) attempt.probe = null
        observe()
    }

    Timer { id: deadline; interval: 45000; onTriggered: timing.finish("timeout") }
    Timer { id: retry; interval: 100; onTriggered: timing.observe() }

    Connections {
        target: timing.browser
        function onStarted() { timing.observe() }
        function onCompleted(location, success) {
            if (!success && !timing.browser.loadActive) timing.finish("load-failed")
            else timing.observe()
        }
        function onStopped() { timing.finish("cancelled") }
        function onRendererLostChanged() {
            if (timing.browser.rendererLost) timing.finish("renderer-lost")
        }
        function onDocumentReadyChanged() { timing.observe() }
        function onVisibleChanged() {
            if (timing.attempt && !timing.browser.visible) timing.attempt.probe = null
            timing.observe()
        }
    }
}
