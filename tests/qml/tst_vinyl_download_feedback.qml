import QtQuick
import QtTest

// Vinyl album downloads give the same feedback as every other Colosseum download:
// the dock pops when the live-job count GROWS and the gold Downloads chip counts the job.
// Both ride ONE number, win.totalActiveDownloads (qml/Main.qml). Main.qml is far too large to
// instantiate here, so this test lifts the REAL aggregate expression and the REAL growth
// handler out of its source text and runs them against fakes. Dropping the Vinyl term from
// Main.qml makes this suite fail (negative control).
Item {
    id: host
    width: 200
    height: 100

    QtObject { id: fakeLocal; property int revision: 0; property var totals: ({ active: 0 }) }
    QtObject { id: fakeAudio; property int activeCount: 0 }
    QtObject { id: fakeVinyl; property int activeCount: 0 }
    QtObject { id: fakeMusic; property int musicActiveCount: 0 }
    QtObject {
        id: fakeTaskbar
        property int reveals: 0
        function reveal() { reveals++ }
    }

    function read(relative) {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl(relative), false)
        request.send()
        return String(request.responseText).replace(/\r\n/g, "\n")
    }

    TestCase {
        name: "VinylDownloadFeedback"
        when: windowShown

        property string mainSource: ""
        property var gate: null

        function initTestCase() {
            mainSource = host.read("../../qml/Main.qml")
            verify(mainSource.length > 1000, "Main.qml readable")
            const aggregate = /readonly property int totalActiveDownloads:([\s\S]*?)\n    onImmersiveSurfaceOpenChanged/.exec(mainSource)
            verify(aggregate, "totalActiveDownloads aggregate found in Main.qml")
            const handler = /onTotalActiveDownloadsChanged: \{[\s\S]*?\n    \}/.exec(mainSource)
            verify(handler, "growth handler found in Main.qml")
            const swap = text => text.replace(/\bLocalDownloads\b/g, "fakeLocal")
                .replace(/\bAudiobooks\b/g, "fakeAudio")
                .replace(/\bVinylAlbumTorrents\b/g, "fakeVinyl")
                .replace(/\bDownload\b/g, "fakeMusic")
                .replace(/\btaskbar\b/g, "fakeTaskbar")
            const source = 'import QtQuick\nItem {\n'
                + '  property bool immersiveSurfaceOpen: false\n  property int lastActiveDownloads: 0\n'
                + '  property bool pendingDownloadReveal: false\n'
                + '  readonly property int totalActiveDownloads:' + swap(aggregate[1]) + '\n'
                + '  ' + swap(handler[0]).replace(/\n    /g, "\n  ") + '\n}\n'
            gate = Qt.createQmlObject(source, host, "MainDownloadFeedbackGate")
            verify(gate, "gate built from Main.qml's own text")
        }

        function init() {
            fakeVinyl.activeCount = 0
            fakeMusic.musicActiveCount = 0
            fakeAudio.activeCount = 0
            fakeTaskbar.reveals = 0
            gate.immersiveSurfaceOpen = false
            gate.pendingDownloadReveal = false
        }

        function test_vinylJobsAreInTheOneAggregateNumber() {
            compare(gate.totalActiveDownloads, 0)
            fakeVinyl.activeCount = 2
            compare(gate.totalActiveDownloads, 2, "Vinyl album jobs feed the badge number")
            fakeAudio.activeCount = 1
            compare(gate.totalActiveDownloads, 3, "alongside audiobooks, like any other download")
            fakeMusic.musicActiveCount = 1
            compare(gate.totalActiveDownloads, 4, "one profile track job contributes exactly once")
        }

        function test_startingAVinylAlbumPopsTheDockAndFinishOrCancelDoNot() {
            fakeVinyl.activeCount = 1                 // download started
            compare(fakeTaskbar.reveals, 1, "dock pops when the album job starts")
            fakeVinyl.activeCount = 2                 // second album queued
            compare(fakeTaskbar.reveals, 2)
            fakeVinyl.activeCount = 1                 // one finished
            compare(fakeTaskbar.reveals, 2, "a finish never pops the dock")
            fakeVinyl.activeCount = 0                 // the other cancelled
            compare(fakeTaskbar.reveals, 2, "a cancel never pops the dock")
        }

        function test_popIsDeferredWhileAReaderOrPlayerOwnsTheScreen() {
            gate.immersiveSurfaceOpen = true
            fakeVinyl.activeCount = 1
            compare(fakeTaskbar.reveals, 0)
            verify(gate.pendingDownloadReveal)
        }

        function test_badgeAndSourceContracts() {
            verify(/downloadsBadge:\s*win\.totalActiveDownloads/.test(mainSource),
                   "the gold chip reads the same aggregate")
            verify(/VinylAlbumTorrents\.activeCount/.test(mainSource))
            const header = host.read("../../native/vinyl/VinylAlbumTorrents.h")
            verify(/Q_PROPERTY\(int activeCount READ activeCount NOTIFY activeCountChanged\)/.test(header),
                   "VinylAlbumTorrents exposes activeCount with NOTIFY, like the audiobook engine")
        }
    }
}
