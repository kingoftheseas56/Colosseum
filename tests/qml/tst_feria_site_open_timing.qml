import QtQuick
import QtTest
import "../../qml/feria" as Feria

TestCase {
    id: tests
    name: "FeriaSiteOpenTiming"

    QtObject {
        id: testDiary
        property bool performanceRecording: true
        property real clockMs: 0
        property var events: []
        function nowMs() { return clockMs }
        function record(kind, fields) { events.push({kind: kind, fields: fields}) }
    }

    QtObject {
        id: page
        property bool visible: false
        property bool documentReady: false
        property bool loadActive: false
        property bool rendererLost: false
        property int navigationGeneration: 0
        property var replies: []
        signal started(string url)
        signal completed(string url, bool success)
        signal stopped(string url)
        function evaluateJavaScript(script, callback) {
            replies.push(callback)
            return true
        }
    }

    Feria.FeriaSiteOpenTiming {
        id: timing
        diary: testDiary
        browser: page
    }

    function init() {
        testDiary.performanceRecording = false
        testDiary.events = []
        testDiary.clockMs = 1000
        page.visible = false
        page.documentReady = false
        page.loadActive = false
        page.rendererLost = false
        page.navigationGeneration = 0
        page.replies = []
        testDiary.performanceRecording = true
    }

    function test_records_click_to_ready_for_fresh_page() {
        verify(timing.begin("youtube", 995))
        timing.opened("space-a", false)
        testDiary.clockMs = 1100
        page.loadActive = true
        page.started("")
        page.visible = true
        testDiary.clockMs = 1500
        page.documentReady = true
        tryVerify(() => page.replies.length === 1)
        testDiary.clockMs = 1530
        page.replies.shift()(true)

        const stages = testDiary.events.map(event => event.fields.action)
        compare(stages, ["site-click", "space-opened", "loading", "view-visible", "document-ready", "browser-ready"])
        const terminal = testDiary.events[testDiary.events.length - 1]
        compare(terminal.kind, "feriaSiteOpen")
        compare(terminal.fields.provider, "youtube")
        compare(terminal.fields.mode, "new")
        compare(terminal.fields.durationMs, 535)
        compare(terminal.fields.attemptId, testDiary.events[0].fields.attemptId)
    }

    function test_ignores_reply_from_superseded_site_and_distinguishes_reuse() {
        page.visible = true
        page.documentReady = true
        verify(timing.begin("youtube", 990))
        timing.opened("space-a", true)
        tryVerify(() => page.replies.length === 1)
        const obsoleteReply = page.replies.shift()

        verify(timing.begin("mangaplus", 999))
        timing.opened("space-b", true)
        obsoleteReply(true)
        verify(!testDiary.events.some(event => event.fields.action === "browser-ready"))

        tryVerify(() => page.replies.length === 1)
        testDiary.clockMs = 1024
        page.replies.shift()(true)
        const terminal = testDiary.events[testDiary.events.length - 1].fields
        compare(terminal.action, "browser-ready")
        compare(terminal.provider, "mangaplus")
        compare(terminal.mode, "retained")
        compare(terminal.durationMs, 25)
    }

    function test_old_document_response_cannot_complete_a_new_generation() {
        page.visible = true
        page.documentReady = true
        verify(timing.begin("youtube", 1000))
        timing.opened("space-a", true)
        tryVerify(() => page.replies.length === 1)
        const oldDocumentReply = page.replies.shift()

        page.documentReady = false
        page.navigationGeneration = 1
        oldDocumentReply(true)
        verify(!testDiary.events.some(event => event.fields.action === "browser-ready"))
        page.documentReady = true
        tryVerify(() => page.replies.length === 1)
        page.replies.shift()(true)
        compare(testDiary.events[testDiary.events.length - 1].fields.action, "browser-ready")
    }

    function test_failure_and_capture_gate() {
        testDiary.performanceRecording = false
        verify(!timing.begin("youtube", 1000))
        compare(testDiary.events.length, 0)
        testDiary.performanceRecording = true
        verify(timing.begin("youtube", 1000))
        timing.opened("space-a", false)
        page.completed("", false)
        const terminal = testDiary.events[testDiary.events.length - 1].fields
        compare(terminal.action, "load-failed")
        verify(!testDiary.events.some(event => event.fields.action === "browser-ready"))
    }
}
