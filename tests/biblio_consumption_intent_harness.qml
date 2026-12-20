// biblio_consumption_intent_harness.qml — Arc 19 deterministic Biblio consume-vs-acquire gate.
// Copy beside Colosseum/tests after adopting the candidate BiblioBook.qml.
import QtQuick
import QtQuick.Window

Window {
    id: harness
    width: 1280
    height: 820
    visible: true
    property bool phonePreviewActive: false

    component FakeBooks: QtObject {
        property var states: ({})
        property var files: ({})
        property var downloadedRows: []
        property int downloadCalls: 0
        property int deleteCalls: 0
        signal resolving(string md5)
        signal progress(string md5, real received, real total)
        signal finished(string md5, string path)
        signal failed(string md5, string reason)
        signal removed(string md5)

        function copyMap(source) {
            var out = ({})
            for (var k in source) out[k] = source[k]
            return out
        }
        function setState(id, state, path, received, total) {
            var next = copyMap(states)
            next[String(id)] = { state: String(state), received: Number(received || 0), total: Number(total || 0) }
            states = next
            var nextFiles = copyMap(files)
            nextFiles[String(id)] = path || ""
            files = nextFiles
        }
        function statusOf(id) {
            return states[String(id)] !== undefined
                ? states[String(id)] : { state: "none", received: 0, total: 0 }
        }
        function localBook(id) { return files[String(id)] || "" }
        function downloadedBooks() { return downloadedRows }
        function isDownloaded(id) { return localBook(id).length > 0 }
        function downloadBook(id, name, title, bytes, author) {
            downloadCalls += 1
            setState(String(id), "resolving", "", 0, 0)
            resolving(String(id))
        }
        function deleteBook(id) {
            deleteCalls += 1
            setState(String(id), "none", "", 0, 0)
            removed(String(id))
            return ({ success: true })
        }
        function finish(id, path) {
            setState(String(id), "done", String(path), 100, 100)
            finished(String(id), String(path))
        }
        function fail(id, reason) {
            setState(String(id), "none", "", 0, 0)
            failed(String(id), String(reason || "network failure"))
        }
    }

    component FakeBookTorrents: QtObject {
        property var states: ({})
        property var files: ({})
        property var downloadedRows: []
        property int downloadCalls: 0
        property int deleteCalls: 0
        signal resultsReady(var rows)
        signal searchFinished()
        signal resolving(string infoHash)
        signal progress(string infoHash, real received, real total)
        signal finished(string infoHash, string path)
        signal failed(string infoHash, string reason)
        signal removed(string infoHash)

        function copyMap(source) {
            var out = ({})
            for (var k in source) out[k] = source[k]
            return out
        }
        function setState(id, state, path, received, total) {
            var key = String(id).toLowerCase()
            var next = copyMap(states)
            next[key] = { state: String(state), received: Number(received || 0), total: Number(total || 0) }
            states = next
            var nextFiles = copyMap(files)
            nextFiles[key] = path || ""
            files = nextFiles
        }
        function statusOf(id) {
            var key = String(id).toLowerCase()
            return states[key] !== undefined ? states[key] : { state: "none", received: 0, total: 0 }
        }
        function localFile(id) { return files[String(id).toLowerCase()] || "" }
        function isDownloaded(id) { return localFile(id).length > 0 }
        function search(title, author) {}
        function download(id, title, author) {
            var key = String(id).toLowerCase()
            downloadCalls += 1
            setState(key, "resolving", "", 0, 0)
            resolving(key)
        }
        function deleteDownload(id) {
            var key = String(id).toLowerCase()
            deleteCalls += 1
            setState(key, "none", "", 0, 0)
            removed(key)
        }
        function finish(id, path) {
            var key = String(id).toLowerCase()
            setState(key, "done", String(path), 100, 100)
            finished(key, String(path))
        }
        function fail(id, reason) {
            var key = String(id).toLowerCase()
            setState(key, "none", "", 0, 0)
            failed(key, String(reason || "torrent failure"))
        }
    }

    component FakeCollection: QtObject {
        property int addCalls: 0
        function add(world, entry) { addCalls += 1 }
    }

    component FakeProgress: QtObject {
        property string expectedId: ""
        property real fraction: 0.48
        function get(kind, id) {
            if (kind === "book" && String(id) === expectedId)
                return { progress: fraction }
            return ({})
        }
    }

    FakeBooks { id: books }
    FakeBookTorrents { id: torrents }
    FakeCollection { id: collection }
    FakeProgress { id: progress }

    property var page: null
    property int openedCount: 0
    property string openedPath: ""
    property var openedBook: ({})

    property var ed1: ({ md5: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", format: "epub", best: true,
                         size: "3 MB", source: "libgen", language: "English" })
    property var ed2: ({ md5: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", format: "pdf", best: false,
                         size: "9 MB", source: "libgen", language: "English" })
    property var externalEd: ({ md5: "", format: "epub", best: true,
                                url: "https://example.invalid/book", source: "external" })
    property string hash1: "1111111111111111111111111111111111111111"
    property string hash2: "2222222222222222222222222222222222222222"
    property var tor1: ({ infoHash: hash1, title: "Arc 19 Book EPUB", format: "EPUB",
                          seeders: 42, size: "4 MB", pack: false })
    property var tor2: ({ infoHash: hash2, title: "Arc 19 Book PDF", format: "PDF",
                          seeders: 18, size: "9 MB", pack: false })

    function ck(value, message) {
        if (!value) throw new Error(message)
    }
    function clearOpen() {
        openedCount = 0
        openedPath = ""
        openedBook = ({})
    }
    function resetPageState() {
        page._invalidateReadIntent()
        page.readError = ""
        page.localPath = ""
        page.selectedEditionId = ""
        page.selectedEditionTransport = ""
        page.edLoading = false
        page.torLoading = false
        page.editions = []
        page.torrents = []
        page.readChoiceOpen = false
        page.readChoiceRows = []
        clearOpen()
    }
    function makePage() {
        var comp = Qt.createComponent("../qml/BiblioBook.qml")
        if (comp.status === Component.Error) throw new Error(comp.errorString())
        var p = comp.createObject(harness.contentItem, {
            width: harness.width,
            height: harness.height,
            extensionsRef: { revision: 0, installed: function() {
                return [{ id: "colosseum.well.indexers", enabled: true }]
            } },
            booksRef: books,
            bookTorrentsRef: torrents,
            collectionRef: collection,
            progressRef: progress
        })
        if (!p) throw new Error("BiblioBook candidate did not instantiate")
        p.readRequested.connect(function(path, book) {
            openedCount += 1
            openedPath = String(path || "")
            openedBook = book || ({})
        })
        return p
    }

    function runChecks() {
        try {
            page = makePage()
            ck(!page.androidHost && !page.androidBookFormats, "desktop starts with desktop presentation and formats")
            phonePreviewActive = true
            ck(page.androidHost && !page.androidBookFormats && page.supportsEdition(ed2) && page.supportsTorrent(tor2),
               "phone preview changes presentation and keeps desktop PDF support")
            ck(page.selectedEditionTransport === "", "phone preview does not set an edition transport")
            phonePreviewActive = false
            ck(!page.androidHost, "ending phone preview restores desktop presentation")

            // Acquiring another edition must preserve every completed copy in the results.
            const oldEpub = "C:/arc19/old.epub"
            const oldTorrent = "C:/arc19/other-title.epub"
            const newTorrent = "C:/arc19/new-torrent.pdf"
            page.editions = [ed1, ed2]
            page.torrents = [tor1, tor2]
            books.setState(ed1.md5, "done", oldEpub, 100, 100)
            torrents.setState(hash1, "done", oldTorrent, 100, 100)
            page.readBook()
            ck(page.readChoiceRows.length === 2 && openedCount === 0,
               "multiple available copies without a saved selection must require a choice")
            page.cancelReadChoice()
            page.activateEditionRow(ed1)
            ck(openedCount === 1 && openedPath === oldEpub, "a ready edition row opens that exact copy")
            clearOpen()

            page.activateEditionRow(ed2)
            ck(books.statusOf(ed2.md5).state === "resolving", "new direct edition must start")
            books.fail(ed2.md5, "invalid response")
            ck(books.localBook(ed1.md5) === oldEpub && torrents.localFile(hash1) === oldTorrent,
               "failed direct edition must preserve existing copies in both transports")
            page.readBook()
            ck(openedCount === 1 && openedPath === oldEpub, "Read must still open the earlier EPUB")

            clearOpen()
            page.activateTorrentRow(tor2)
            ck(torrents.statusOf(hash2).state === "resolving", "new torrent edition must start")
            torrents.fail(hash2, "cancelled by user")
            ck(books.localBook(ed1.md5) === oldEpub && torrents.localFile(hash1) === oldTorrent,
               "cancelled torrent edition must preserve existing copies in both transports")

            page.activateTorrentRow(tor2)
            torrents.finish(hash2, newTorrent)
            ck(torrents.localFile(hash2) === newTorrent && books.localBook(ed1.md5) === oldEpub
               && torrents.localFile(hash1) === oldTorrent && books.deleteCalls === 0 && torrents.deleteCalls === 0,
               "retry must acquire the new edition without deleting existing results")
            ck(openedCount === 0, "explicit edition downloads must not open Reader2")
            page.activateTorrentRow(tor2)
            ck(openedCount === 1 && openedPath === newTorrent && page.selectedEditionId === hash2,
               "a ready torrent selects and opens the exact copy")
            clearOpen()
            page.torrents = [tor2, tor1]
            page.readBook()
            ck(openedCount === 1 && openedPath === newTorrent && openedBook.editionId === hash2
                 && openedBook.editionTransport === "torrent", "Read must keep the selected torrent across a reordered inventory")
            clearOpen()
            torrents.setState(hash2, "none", "", 0, 0)
            page.readBook()
            ck(page.readChoiceOpen && openedCount === 0,
               "a missing selected edition must not silently switch to another local copy")
            page.cancelReadChoice()
            torrents.setState(hash1, "none", "", 0, 0)
            torrents.setState(hash2, "none", "", 0, 0)

            // Ready local Read uses the same reader seam immediately and starts no acquisition.
            resetPageState()
            page.editions = [ed1]
            books.setState(ed1.md5, "done", "C:/arc19/ready.epub", 100, 100)
            page.refreshLocal()
            progress.expectedId = page.localPath
            ck(page.primaryReadLabel() === "Continue", "local progress must surface Continue")
            ck(page.primaryReadStatus().indexOf("48% read") === 0,
               "reading progress must stay separate from acquisition progress")
            var bookCalls = books.downloadCalls
            page.readBook()
            ck(openedCount === 1 && openedPath === "C:/arc19/ready.epub",
               "ready Read must open the exact local path immediately")
            ck(books.downloadCalls === bookCalls, "ready Read must not start a download")
            ck(!page.pendingReadActive, "ready Read must leave no pending foreground intent")
            // Fresh Read through Books: one assertion starts exactly one tracked acquisition.
            resetPageState()
            books.setState(ed1.md5, "none", "", 0, 0)
            page.editions = [ed1]
            bookCalls = books.downloadCalls
            page.readBook()
            ck(books.downloadCalls === bookCalls + 1, "fresh Books Read must start exactly one download")
            ck(page.pendingReadTransport === "books", "fresh Books Read must bind Books transport")
            ck(page.pendingReadAcquisitionId === ed1.md5, "fresh Books Read must bind exact md5")
            ck(openedCount === 0, "fresh Read must not open before completion")

            // Wrong md5 and wrong transport completions cannot satisfy the exact pending Read.
            books.finish(ed2.md5, "C:/arc19/wrong.pdf")
            ck(openedCount === 0 && page.pendingReadAcquisitionId === ed1.md5,
               "wrong Books completion must be ignored")
            torrents.finish(hash1, "C:/arc19/wrong-torrent.epub")
            ck(openedCount === 0 && page.pendingReadTransport === "books",
               "torrent completion must not satisfy a Books Read")

            // Exact completion opens once; duplicate completion is inert.
            books.finish(ed1.md5, "C:/arc19/fresh.epub")
            ck(openedCount === 1 && openedPath === "C:/arc19/fresh.epub",
               "exact Books completion must open Reader2 through readRequested")
            ck(!page.pendingReadActive, "successful completion must consume foreground intent")
            books.finished(ed1.md5, "C:/arc19/fresh.epub")
            ck(openedCount === 1, "duplicate Books completion must not open twice")

            // Explicit edition Download is acquire-only.
            resetPageState()
            books.setState(ed2.md5, "none", "", 0, 0)
            page.editions = [ed2]
            bookCalls = books.downloadCalls
            page.downloadEdition(ed2)
            ck(books.downloadCalls === bookCalls + 1, "explicit edition Download must start acquisition")
            ck(!page.pendingReadActive, "explicit edition Download must not create Read intent")
            books.finish(ed2.md5, "C:/arc19/download-only.pdf")
            ck(openedCount === 0, "explicit edition Download completion must stay on detail page")
            // Read adopts an already-running Books job without restart.
            resetPageState()
            books.setState(ed1.md5, "downloading", "", 44, 100)
            page.editions = [ed1]
            bookCalls = books.downloadCalls
            page.readBook()
            ck(books.downloadCalls === bookCalls, "Read must adopt an existing Books job")
            ck(page.pendingReadTransport === "books" && page.pendingReadAcquisitionId === ed1.md5,
               "adopted Books Read must retain exact transport and md5")
            ck(page.primaryReadStatus().indexOf("44%") >= 0,
               "foreground acquisition progress must be visible without becoming reading progress")
            books.finish(ed1.md5, "C:/arc19/adopted.epub")
            ck(openedCount === 1 && openedPath === "C:/arc19/adopted.epub",
               "adopted Books job must open when its exact file becomes ready")

            // Read adopts an already-running torrent job without starting a LibGen replacement.
            resetPageState()
            page.editions = [ed1]
            page.torrents = [tor1]
            books.setState(ed1.md5, "none", "", 0, 0)
            torrents.setState(hash1, "downloading", "", 62, 100)
            var torrentCalls = torrents.downloadCalls
            bookCalls = books.downloadCalls
            page.readBook()
            ck(torrents.downloadCalls === torrentCalls && books.downloadCalls === bookCalls,
               "in-flight torrent adoption must not start another transport")
            ck(page.pendingReadTransport === "torrent" && page.pendingReadAcquisitionId === hash1,
               "torrent adoption must bind the exact infoHash")
            torrents.finish(hash1, "C:/arc19/adopted-torrent.epub")
            ck(openedCount === 1 && openedPath === "C:/arc19/adopted-torrent.epub",
               "adopted torrent must open on exact completion")

            // Explicit torrent Download remains acquire-only.
            resetPageState()
            page.torrents = [tor2]
            torrents.setState(hash2, "none", "", 0, 0)
            torrentCalls = torrents.downloadCalls
            page.downloadTorrent(tor2)
            ck(torrents.downloadCalls === torrentCalls + 1, "explicit torrent Download must start one job")
            ck(!page.pendingReadActive, "explicit torrent Download must not create Read intent")
            torrents.finish(hash2, "C:/arc19/download-only-torrent.pdf")
            ck(openedCount === 0, "explicit torrent completion must never auto-open Reader2")
            // Leaving the detail context cancels auto-open but not the durable acquisition.
            resetPageState()
            page.editions = [ed1]
            books.setState(ed1.md5, "none", "", 0, 0)
            page.readBook()
            ck(page.pendingReadAcquisitionId === ed1.md5, "cancellation case must start with pending Read")
            page._invalidateReadIntent()
            ck(books.statusOf(ed1.md5).state === "resolving",
               "abandoning Read must not cancel the underlying Books job")
            books.finish(ed1.md5, "C:/arc19/background-finished.epub")
            ck(openedCount === 0, "completion after navigation cancellation must not steal focus")

            // Newer Read generation wins; stale completion from the superseded edition is ignored.
            resetPageState()
            books.setState(ed1.md5, "none", "", 0, 0)
            books.setState(ed2.md5, "none", "", 0, 0)
            page.editions = [ed1]
            page.readBook()
            ck(page.pendingReadAcquisitionId === ed1.md5, "first generation must target edition one")
            page.editions = [ed2]
            page.readBook()
            ck(page.pendingReadAcquisitionId === ed2.md5, "new Read must supersede with edition two")
            books.finish(ed1.md5, "C:/arc19/stale.epub")
            ck(openedCount === 0, "stale generation completion must not open Reader2")
            books.finish(ed2.md5, "C:/arc19/current.pdf")
            ck(openedCount === 1 && openedPath === "C:/arc19/current.pdf",
               "current generation completion must open exactly once")
            // Failure clears foreground auto-open and exposes an honest retry state.
            resetPageState()
            page.editions = [ed1]
            books.setState(ed1.md5, "none", "", 0, 0)
            page.readBook()
            books.fail(ed1.md5, "temporary network failure")
            ck(!page.pendingReadActive && openedCount === 0,
               "failed foreground Read must clear intent without opening")
            ck(page.readError.indexOf("temporary network failure") >= 0,
               "failed foreground Read must retain the actual failure reason")

            // External preferred edition forces an intent-aware tracked source choice.
            resetPageState()
            page.editions = [externalEd]
            page.torrents = [tor1]
            torrents.setState(hash1, "none", "", 0, 0)
            page.readBook()
            ck(page.pendingReadTransport === "choice" && page.readChoiceOpen,
               "untracked preferred edition must ask for a tracked Read source")
            ck(page.readChoiceRows.length === 1 && page.readChoiceRows[0].id === hash1,
               "source choice must expose the ranked tracked torrent")
            torrentCalls = torrents.downloadCalls
            page.chooseReadSource(page.readChoiceRows[0])
            ck(torrents.downloadCalls === torrentCalls + 1,
               "choosing a tracked source from Read must start that exact acquisition")
            ck(page.pendingReadTransport === "torrent" && page.pendingReadAcquisitionId === hash1,
               "choice must retain the original Read intent through exact infoHash")
            torrents.finish(hash1, "C:/arc19/chosen.epub")
            ck(openedCount === 1 && openedPath === "C:/arc19/chosen.epub",
               "chosen tracked source must finish in Reader2")
            // Cancelling the source chooser cancels auto-open and starts no acquisition.
            resetPageState()
            page.editions = [externalEd]
            page.torrents = [tor2]
            torrents.setState(hash2, "none", "", 0, 0)
            page.readBook()
            torrentCalls = torrents.downloadCalls
            page.cancelReadChoice()
            ck(!page.pendingReadActive && !page.readChoiceOpen,
               "cancelling source choice must clear foreground Read")
            ck(torrents.downloadCalls === torrentCalls,
               "cancelling source choice must not start a download")

            // Do not start LibGen while the torrent inventory is still loading.
            resetPageState()
            page.editions = [ed1]
            books.setState(ed1.md5, "none", "", 0, 0)
            page.torLoading = true
            bookCalls = books.downloadCalls
            page.readBook()
            ck(page.pendingReadTransport === "lookup", "Read must wait while another source inventory is loading")
            ck(books.downloadCalls === bookCalls, "waiting for source inventory must not start LibGen early")
            page.torrents = [tor1]
            torrents.setState(hash1, "downloading", "", 37, 100)
            page.torLoading = false
            page._resolvePendingLookup(page.pendingReadGeneration)
            ck(page.pendingReadTransport === "torrent" && page.pendingReadAcquisitionId === hash1,
               "late-discovered active torrent must be adopted before starting a new LibGen copy")
            ck(books.downloadCalls === bookCalls, "active torrent adoption must still avoid a new LibGen job")
            torrents.finish(hash1, "C:/arc19/late-adopted.epub")
            ck(openedCount === 1 && openedPath === "C:/arc19/late-adopted.epub",
               "late-discovered active torrent must finish in Reader2")
            // No tracked source is honest: no download and no dangling foreground intent.
            resetPageState()
            bookCalls = books.downloadCalls
            torrentCalls = torrents.downloadCalls
            page.readBook()
            ck(!page.pendingReadActive && openedCount === 0,
               "no-source Read must not leave a fake pending intent")
            ck(books.downloadCalls === bookCalls && torrents.downloadCalls === torrentCalls,
               "no-source Read must not invent an acquisition")
            ck(page.readError.indexOf("No tracked readable source") >= 0,
               "no-source Read must expose an honest recovery state")

            // A completed EPUB remains readable from the book page even when live source lookup
            // no longer returns its old md5. Downloads is durable state; source search is not.
            resetPageState()
            books.downloadedRows = [{ id: "cccccccccccccccccccccccccccccccc", title: "Arc 19 Book",
                                      author: "Test Author", path: "C:/arc19/persisted.epub", missing: false }]
            page.book = { title: "Arc 19 Book", author: "Test Author" }
            bookCalls = books.downloadCalls
            page.readBook()
            ck(openedCount === 1 && openedPath === "C:/arc19/persisted.epub",
               "book page Read must recover the persisted EPUB even when source inventories are empty")
            ck(books.downloadCalls === bookCalls,
               "persisted EPUB recovery must not start a replacement download")
            books.downloadedRows = []
            page.book = ({})

            // Android refuses a known unsupported acquisition and checks the completion path.
            resetPageState()
            page.androidBookFormats = true
            ck(page.supportsEdition(ed2) && page.supportsTorrent(tor2), "Android admits PDF editions")
            page.torrents = [tor2]
            torrents.setState(hash2, "none", "", 0, 0)
            page.readBook()
            torrents.finish(hash2, "C:/arc19/book.pdf")
            ck(openedCount === 1, "PDF-only torrent result opens on Android")
            resetPageState()
            torrents.setState(hash2, "none", "", 0, 0)
            books.setState(ed2.md5, "none", "", 0, 0)
            const unsupportedEdition = Object.assign({}, ed2, {format:"mobi"})
            const unsupportedTorrent = Object.assign({}, tor2, {format:"mobi"})
            page.editions = [unsupportedEdition]
            page.torrents = [unsupportedTorrent]
            bookCalls = books.downloadCalls
            torrentCalls = torrents.downloadCalls
            page.downloadEdition(unsupportedEdition)
            page.downloadTorrent(unsupportedTorrent)
            page.readBook()
            ck(books.downloadCalls === bookCalls && torrents.downloadCalls === torrentCalls
                 && openedCount === 0 && page.readError.indexOf("EPUB") >= 0,
               "Android must explain the unsupported formats without starting a job")
            resetPageState()
            page.editions = [ed2, ed1]
            books.setState(ed1.md5, "none", "", 0, 0)
            page.readBook()
            ck(page.pendingReadAcquisitionId === ed1.md5, "Android must rank only readable editions")
            books.finish(ed1.md5, "C:/arc19/mislabeled.mobi")
            ck(openedCount === 0 && page.readError.indexOf("EPUB") >= 0,
               "Android must refuse to open an unsupported completion")
            page.androidBookFormats = false
            resetPageState()
            // Book-context identity is part of the completion guard, not just the acquisition id.
            resetPageState()
            page.editions = [ed1]
            books.setState(ed1.md5, "none", "", 0, 0)
            page.readBook()
            page.pendingReadBookIdentity = "superseded-book"
            books.finish(ed1.md5, "C:/arc19/wrong-book.epub")
            ck(openedCount === 0,
               "exact md5 completion with stale book identity must not hijack the reader")

            console.log("BIBLIO_CONSUMPTION_INTENT_OK")
            Qt.exit(0)
        } catch (e) {
            console.log("BIBLIO_CONSUMPTION_INTENT_FAIL: " + e.message)
            Qt.exit(1)
        }
    }

    Timer {
        interval: 120
        running: true
        repeat: false
        onTriggered: Qt.callLater(harness.runChecks)
    }
    Timer {
        interval: 10000
        running: true
        repeat: false
        onTriggered: {
            console.log("BIBLIO_CONSUMPTION_INTENT_FAIL: timeout")
            Qt.exit(1)
        }
    }
}
