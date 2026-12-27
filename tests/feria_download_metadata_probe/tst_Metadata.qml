import QtQuick
import "../../qml/feria/FeriaDownloadKind.js" as DownloadKind
import QtTest
import QtWebEngine
import "../../qml/feria" as Feria

Item {
    id: scene
    width: 800; height: 600
    QtObject {
        id: profile
        property bool offTheRecord: false
        signal downloadRequested(var request)
    }
    // Boundary double: Qt owns native download objects. Mirror every consumed
    // property and accept/cancel side effect; exercise the actual QML owner.
    component Request: QtObject {
        property var view: ({accountSessionId: "space-a", accountVisitToken: "visit-a"})
        property string downloadFileName: "fixture.txt"
        property string downloadDirectory: "/fixture"
        property string url: "https://example.com/file"
        property string mimeType: "text/plain"
        property real receivedBytes: 10
        property real totalBytes: 10
        property int state: WebEngineDownloadRequest.DownloadRequested
        property bool isSavePageDownload: false
        property bool isPaused: false
        property bool isFinished: false
        property int resumes: 0
        property string interruptReasonString: "Interrupted by the test"
        function accept() { state = WebEngineDownloadRequest.DownloadInProgress }
        function cancel() { state = WebEngineDownloadRequest.DownloadCancelled; isFinished = true }
        function pause() { isPaused = true }
        function resume() { ++resumes; isPaused = false }
    }
    Request { id: request }
    Component { id: anotherTransfer; Request {} }
    QtObject {
        id: metadata
        property var browserDownloadHistory: [{fileName: "ordinary.txt", path: "/fixture/ordinary.txt"}]
        property int browserGeneration: 1
        property var browserPreferences: ({})
        property bool failSave: true
        property int attempts: 0
        property int releases: 0
        property var saved: null
        function authorizeBrowserDownload(id, token) { return id === "space-a" && token === "visit-a" ? "grant-a" : "" }
        function cancelBrowserDownload(token) { if (token === "grant-a") releases++; return true }
        function recordBrowserDownload(row) {
            attempts++
            if (failSave) return false
            saved = row; return true
        }
    }
    QtObject {
        id: decisions
        property var response: ({})
        property bool switchAccount: false
        property int calls: 0
        function chooseDownloadTarget(view, directory, name, source) {
            ++calls
            if (switchAccount) ++metadata.browserGeneration
            return response
        }
        function canOpenDownload(path) { return false }
    }
    QtObject {
        id: work
        property int returned: 0
        function hasProfile(candidate) { return candidate === profile }
        function admitProfileWork(candidate, kind) { return candidate === profile && kind === "download" ? 73 : 0 }
        function workValid(ticket) { return ticket === 73 && returned === 0 }
        function releaseWork(ticket) { if (ticket === 73) ++returned }
    }
    Feria.FeriaBrowserDownloads { id: downloads; profile: profile; accountStore: metadata; policy: decisions }
    Feria.FeriaBrowserDownloads { id: privateDownloads; profile: profile; accountStore: metadata; privateBrowsing: true }
    TestCase {
        name: "FeriaDownloadMetadata"
        when: windowShown
        function test_categoriesUseFinalExtensionThenMime() {
            compare(DownloadKind.category("Story.CBZ"), "Comics")
            compare(DownloadKind.category("Stream.WebM"), "Video")
            compare(DownloadKind.category("Cover.AVIF"), "Images")
            compare(DownloadKind.category("track", "audio/ogg"), "Audio")
            compare(DownloadKind.category("Chapters.m4b", "audio/mp4"), "Books")
            compare(DownloadKind.category("book", "application/pdf"), "Books")
            compare(DownloadKind.category("poster.png.exe", "application/octet-stream"), "Other")
        }
        function init() {
            downloads.retire(); privateDownloads.retire()
            downloads.runtime = null
            request.resumes = 0
            request.isPaused = false
            request.totalBytes = request.receivedBytes = 10
            work.returned = 0
            request.state = WebEngineDownloadRequest.DownloadRequested
            request.isFinished = false
            request.downloadDirectory = "/fixture"
            request.downloadFileName = "fixture.txt"
            request.isSavePageDownload = false
            metadata.browserPreferences = ({})
            decisions.response = ({})
            decisions.calls = 0
            decisions.switchAccount = false
            metadata.failSave = true; metadata.attempts = 0; metadata.releases = 0; metadata.saved = null
        }
        function cleanup() { downloads.retire(); privateDownloads.retire() }
        function test_cancelDestinationNeverAcceptsOrRecords() {
            if (Qt.platform.os !== "windows") skip("Windows destination picker")
            metadata.browserPreferences = { askDownloadLocation: true }
            downloads.receive(request)
            compare(decisions.calls, 1)
            compare(request.state, WebEngineDownloadRequest.DownloadCancelled)
            compare(downloads.items.length, 0)
            compare(metadata.attempts, 0)
        }
        function test_staleDestinationCannotCrossAccount() {
            if (Qt.platform.os !== "windows") skip("Windows destination picker")
            metadata.browserPreferences = { askDownloadLocation: true }
            decisions.switchAccount = true
            decisions.response = {directory:"/new", name:"new.txt"}
            downloads.receive(request)
            compare(decisions.calls, 1)
            compare(request.state, WebEngineDownloadRequest.DownloadCancelled)
            compare(downloads.items.length, 0)
            compare(request.downloadDirectory, "/fixture")
        }
        function test_pageAlreadyHasDestination() {
            metadata.browserPreferences = { askDownloadLocation: true }
            request.isSavePageDownload = true
            downloads.receive(request)
            compare(decisions.calls, 0)
            compare(request.state, WebEngineDownloadRequest.DownloadInProgress)
            compare(request.downloadFileName, "fixture.txt")
        }
        function test_privateProjectionExcludesOrdinaryHistory() {
            compare(privateDownloads.history.length, 0)
            compare(downloads.history[0].fileName, "ordinary.txt")
        }
        function test_failedCommitKeepsGrantForExplicitRetry() {
            downloads.receive(request)
            var entry = downloads.items[0]
            request.state = WebEngineDownloadRequest.DownloadCompleted
            request.isFinished = true
            compare(entry.recorded, false, "Failed save must remain retryable")
            compare(entry.downloadToken, "grant-a", "Do not cancel a retryable native grant")
            compare(metadata.releases, 0)
            metadata.failSave = false
            entry.update()
            compare(entry.recorded, true)
            compare(metadata.saved.downloadToken, "grant-a")
            var count = metadata.attempts
            entry.update()
            compare(metadata.attempts, count, "A completed commit must not replay")
        }
        function test_rateEstimates() {
            request.receivedBytes = 0
            request.totalBytes = 105000
            downloads.receive(request)
            const item = downloads.items[0]
            verify(item.sampling)
            item.resetSamples(100000)
            request.receivedBytes = 5000
            item.sample(101000)
            compare(item.speed, 5000)
            compare(item.estimate, "5.0 KB/s  ·  ~20 s left")
            request.totalBytes = -1
            compare(item.estimate, "5.0 KB/s")
            item.sample(102000)
            verify(item.speed > 0 && item.speed < 5000)
            item.sample(105000)
            compare(item.estimate, "Waiting for data")
            request.receivedBytes = 14000
            item.sample(106000)
            compare(item.estimate, "9.0 KB/s")
            item.sample(1000)
            compare(item.estimate, "")
            request.receivedBytes = 4000
            item.sample(2000)
            compare(item.speed, 0)
            request.receivedBytes = 83000
            item.sample(11000)
            compare(item.speed, 0)
            item.togglePause()
            verify(!item.sampling)
            item.togglePause()
            verify(item.sampling)
            compare(item.estimate, "")
            downloads.panelOpen = false
            verify(!item.sampling)
            compare(downloads.timeLeft(61), "~1 min left")
            compare(downloads.timeLeft(5400), "~1.5 h left")
            compare(downloads.timeLeft(345600), "~4 d left")
        }
        function test_matchingTransfers() {
            downloads.receive(request)
            function add(name) {
                const file = createTemporaryObject(anotherTransfer, scene, {downloadFileName:name})
                downloads.receive(file)
                return file
            }
            const second = add("fixture 2.txt")
            const other = add("library.zip")
            const interrupted = add("fixture 3.txt")
            interrupted.state = WebEngineDownloadRequest.DownloadInterrupted
            interrupted.isPaused = true
            const panel = findChild(downloads, "feriaBrowserDownloadsPanel")
            tryCompare(panel, "opened", true)
            downloads.query = "fixture"
            compare(downloads.transfers.length, 2)
            const pause = findChild(panel.contentItem, "feriaPauseDownloads")
            const resume = findChild(panel.contentItem, "feriaResumeDownloads")
            verify(pause.visible && pause.enabled && !resume.enabled)
            tryVerify(() => pause.width > 0)
            mouseClick(pause)
            tryCompare(downloads, "pausedCount", 2)
            verify(request.isPaused && second.isPaused && !other.isPaused)
            verify(!pause.enabled && resume.enabled)
            mouseClick(resume)
            tryCompare(downloads, "pausedCount", 0)
            compare(request.resumes, 1)
            compare(second.resumes, 1)
            compare(other.resumes, 0)
            compare(interrupted.resumes, 0)
            second.cancel()
            tryCompare(pause, "visible", false)
            downloads.query = ""
            tryCompare(pause, "visible", true)
            ++metadata.browserGeneration
            downloads.pauseMatching(true)
            verify(!request.isPaused && !other.isPaused)
        }
        function test_interruptedDownload_data() {
            return [{tag:"state first", finalFirst:false}, {tag:"finished first", finalFirst:true}]
        }
        function test_interruptedDownload(data) {
            downloads.runtime = work
            downloads.receive(request)
            const item = downloads.items[0]
            compare(item.work, 73)
            const panel = findChild(downloads, "feriaBrowserDownloadsPanel")
            tryCompare(panel, "opened", true)
            tryVerify(() => !!findChild(panel.contentItem, "feriaToggleDownload_0"))
            const pause = findChild(panel.contentItem, "feriaToggleDownload_0")
            if (data.finalFirst) request.isFinished = true
            request.state = WebEngineDownloadRequest.DownloadInterrupted
            if (!data.finalFirst) {
                compare(work.returned, 0)
                compare(metadata.releases, 0)
                tryCompare(pause, "text", "Resume")
                verify(pause.visible)
                mouseClick(pause)
                compare(request.resumes, 1)
                request.isFinished = true
            }
            tryCompare(pause, "visible", false)
            compare(work.returned, 1)
            compare(metadata.releases, 1)
            compare(metadata.attempts, 0)
            item.togglePause()
            item.update()
            compare(request.resumes, data.finalFirst ? 0 : 1)
            downloads.retire()
            compare(work.returned, 1)
            compare(metadata.releases, 1)
        }
        function test_retirementReleasesFailedCommitGrant() {
            downloads.receive(request)
            request.state = WebEngineDownloadRequest.DownloadCompleted
            request.isFinished = true
            compare(downloads.items[0].recorded, false)
            downloads.retire()
            compare(metadata.releases, 1)
            compare(downloads.items.length, 0)
        }
    }
}
