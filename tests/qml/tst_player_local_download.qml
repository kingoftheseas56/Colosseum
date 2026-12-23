import QtQuick
import QtQuick.Window
import QtTest

// A file on disk offers no Download; a stream (including one served from localhost) does.
// PlayerPage needs native player types, so its production declarations are compiled into a
// small host.
TestCase {
    id: testCase
    name: "PlayerLocalDownload"
    when: windowShown
    visible: true
    width: 1280
    height: 720

    property string playerSource: ""
    property var host: null

    function blockAt(source, start) {
        verify(start >= 0, "Required production source block exists")
        const opening = source.indexOf("{", start)
        let depth = 1
        for (let end = opening + 1; end < source.length; ++end) {
            if (source[end] === "{") ++depth
            else if (source[end] === "}" && --depth === 0) return source.slice(start, end + 1)
        }
        fail("Unterminated production source block")
        return ""
    }

    function initTestCase() {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/PlayerPage.qml"), false)
        request.send()
        playerSource = request.responseText.replace(/\r\n/g, "\n")
        verify(playerSource.length > 0, "Read production PlayerPage; enable QML_XHR_ALLOW_FILE_READ")
    }

    function init() {
        const start = playerSource.indexOf("readonly property bool playingLocalFile:")
        verify(start >= 0)
        const predicate = playerSource.slice(start, playerSource.indexOf("\n\n", start))
        const icon = playerSource.indexOf("icon: root.downloadIcon()")
        const button = blockAt(playerSource, playerSource.lastIndexOf("RoundButton {", icon))
        const row = playerSource.match(/\{ "label": "Download", "kind": "download", "when": (.*) \},/)
        verify(row !== null)
        host = Qt.createQmlObject([
            'import QtQuick',
            'Item { id: root; width: 600; height: 100; focus: true',
            'property string currentPlaybackUrl: ""; property string mediaLocalPath: ""',
            'property string arrivingStreamUrl: ""; property string mediaResumeHash: ""',
            'property bool barSnug: false',
            'property bool menuOffersDownload: ' + row[1],
            'property alias dockRow: utilityRow; property alias after: nextItem',
            predicate,
            blockAt(playerSource, playerSource.indexOf("function currentCastUrl(")),
            'function downloadIcon() { return "download" }',
            'function downloadActionLabel() { return "Download video" }',
            'function handleDownloadAction() {}',
            'component RoundButton: Item { property int size; property string icon; property string label',
            '  property string actionLabel; property bool active; property alias keyboardFace: face',
            '  signal clicked(); width: size; height: size; Item { id: face } }',
            'Row { id: utilityRow', button, 'Item { id: nextItem; width: 10; height: 10 } }',
            '}'
        ].join('\n'), testCase, "PlayerDownloadExtract.qml")
    }

    function cleanup() {
        if (host) host.destroy()
        host = null
    }

    function downloadButton() { return host.dockRow.children[0] }

    function play(url, localPath, arrivingUrl) {
        host.mediaLocalPath = localPath || ""
        host.arrivingStreamUrl = arrivingUrl || ""
        host.currentPlaybackUrl = url
    }

    function test_sources_data() {
        return [
            { tag: "drive path", url: "C:/Films/a.mkv", localPath: "C:/Films/a.mkv", shown: false },
            { tag: "network share", url: "\\\\nas\\films\\a.mkv", localPath: "\\\\nas\\films\\a.mkv", shown: false },
            { tag: "file url", url: "file:///C:/Films/a.mkv", shown: false },
            { tag: "remote stream", url: "https://example.invalid/a.mkv", shown: true },
            { tag: "127.0.0.1 stream", url: "http://127.0.0.1:11470/hash/0", shown: true },
            { tag: "localhost stream", url: "http://localhost:11470/hash/0", shown: true },
            { tag: "home server", url: "home-server:abc", shown: true },
            { tag: "arriving part file", url: "C:/Films/a.mkv.part", localPath: "C:/Films/a.mkv.part",
              arrivingUrl: "https://example.invalid/a.mkv", shown: true }
        ]
    }

    function test_sources(data) {
        play(data.url, data.localPath, data.arrivingUrl)
        compare(downloadButton().visible, data.shown)
        host.barSnug = true
        compare(host.menuOffersDownload, data.shown)
    }

    function test_switching_source_updates_button_space_and_focus() {
        play("https://example.invalid/a.mkv")
        tryCompare(downloadButton(), "visible", true)
        tryCompare(host.after, "x", 48)
        downloadButton().keyboardFace.forceActiveFocus()

        play("C:/Films/a.mkv", "C:/Films/a.mkv")
        compare(downloadButton().visible, false)
        tryCompare(host.after, "x", 0)
        verify(!downloadButton().keyboardFace.activeFocus)
        verify(host.activeFocus)

        // A source picked from inside the player leaves mediaLocalPath behind.
        host.currentPlaybackUrl = "http://127.0.0.1:11470/hash/0"
        compare(downloadButton().visible, true)
        tryCompare(host.after, "x", 48)

        play("C:/Films/a.mkv", "C:/Films/a.mkv")
        compare(downloadButton().visible, false)
    }

    // Player2Shell imports native modules, so only its production gate is compiled.
    function test_player2_follows_the_playing_url() {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/player2/Player2Shell.qml"), false)
        request.send()
        const gate = request.responseText.replace(/\r\n/g, "\n")
            .match(/canDownload: (shell\.hostServices\n(?:\s*&&.*\n)+)/)
        verify(gate !== null)
        const shell = createTemporaryQmlObject([
            'import QtQuick',
            'Item { id: shell',
            'property QtObject hostServices: QtObject { property string currentPlaybackUrl: ""',
            '  property string mediaLocalPath: "" }',
            'property bool canDownload: ' + gate[1],
            '}'
        ].join('\n'), testCase)
        const host = shell.hostServices

        host.mediaLocalPath = "C:/Films/a.mkv"
        host.currentPlaybackUrl = "file:///C:/Films/a.mkv"
        compare(shell.canDownload, false)
        // Switching source inside the player leaves mediaLocalPath behind.
        host.currentPlaybackUrl = "http://localhost:11470/hash/0"
        compare(shell.canDownload, true)
        host.currentPlaybackUrl = "https://example.invalid/a.mkv"
        compare(shell.canDownload, true)
        host.mediaLocalPath = ""
        host.currentPlaybackUrl = "file:///C:/Films/b.mkv"
        compare(shell.canDownload, false)
    }
}
