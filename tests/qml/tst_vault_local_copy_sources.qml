import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: fixture
    width: 1280
    height: 900

    readonly property string libraryPath: "D:/Media/Library/Owned and backed-up files/Media editions/"
    readonly property var movies: [
        { id: "movie-hd", path: libraryPath + "Movies/HD/Film.mkv", size: 4000 },
        { id: "movie-uhd", path: libraryPath + "Movies/UHD/Film.mkv", size: 9000 }
    ]
    readonly property var episodes: [
        { id: "episode-4", path: libraryPath + "Series/Season 1/E04.mkv", season: 1, episode: 4 },
        { id: "episode-5", path: libraryPath + "Series/Season 1/E05.mkv", season: 1, episode: 5 },
        { id: "episode-5-backup", path: libraryPath + "Backup/Season 1/E05.mkv", season: 1, episode: 5 }
    ]

    QtObject {
        id: vault
        signal changed()
        function series(kind) {
            return [{ key: "movie", identityId: "imdb:tt1234567" },
                    { key: "show", identityId: "imdb:tt7654321" }]
        }
        function items(kind, key) { return key === "movie" ? fixture.movies : fixture.episodes }
        function admissionById() {
            return { "movie-hd": "Admitted", "movie-uhd": "Admitted",
                     "episode-4": "Admitted", "episode-5": "Admitted", "episode-5-backup": "Admitted" }
        }
        function browseDetail(key) {
            return { copies: [
                { path: fixture.movies[0].path, quality: "1080p BluRay", sizeText: "4 GB" },
                { path: fixture.movies[1].path, quality: "2160p WebRip", sizeText: "9 GB" }
            ] }
        }
        function seasonFactsForShow(key) { return { seasons: [{ episodes: fixture.episodes }] } }
    }
    QtObject {
        id: extensions
        property bool enabled: false
        property var requests: []
        function installed() {
            return [{ enabled: enabled, id: "provider.test", transportUrl: "https://example.org",
                      manifest: { name: "Streaming addon", resources: ["stream"], types: ["movie", "series"] } }]
        }
        function load(exts, type, mediaId, partial, done) {
            requests = requests.concat([{ type, mediaId, done }])
        }
    }

    Window {
        id: host
        width: 1280
        height: 900
        visible: true
        color: "#0c0f18"
        property bool androidHost: false
        property bool desktopPresentation: false
        property int theatreSourcesDockInset: 0

        App.BiblioLocalCopies {
            id: books
            width: Math.min(host.width - 32, 640)
            x: 16
        }
        App.SourcesSheet {
            id: sheet
            vaultLibraryService: vault
            homeServerSourceService: null
            nuvioSourceService: null
            extensionsService: extensions
            loadStremioStreams: extensions.load
        }
    }
    SignalSpy { id: read; target: books; signalName: "copyRequested" }
    SignalSpy { id: play; target: sheet; signalName: "localMediaRequested" }
    SignalSpy { id: remotePlay; target: sheet; signalName: "playRequested" }

    TestCase {
        name: "VaultLocalCopySources"
        when: windowShown

        function cleanup() {
            books.copies = []
            sheet.hide()
            extensions.enabled = false
            extensions.requests = []
            host.width = 1280
            host.androidHost = false
            read.clear()
            play.clear()
            remotePlay.clear()
        }

        function test_ebookFormatsAndRecordingRow() {
            host.width = 360
            const folder = fixture.libraryPath + "Ebooks/"
            books.copies = [
                { name: "Book.epub", path: folder + "First/Book.epub", available: true },
                { name: "Book.mobi", path: folder + "Book.mobi", available: true },
                { name: "Book.pdf", path: folder + "Book.pdf", available: true },
                { name: "Book.epub", path: folder + "Second/Book.epub", available: true }
            ]
            const labels = ["EPUB", "MOBI", "PDF", "EPUB"]
            tryVerify(() => findChild(books, "biblioVaultCopy_3").y > findChild(books, "biblioVaultCopy_0").y)
            for (let index = 0; index < labels.length; ++index) {
                const row = findChild(books, "biblioVaultCopy_" + index)
                const label = findChild(row, "biblioVaultCopyLabel_" + index)
                compare(label.text, labels[index])
                verify(row.x + row.width <= books.width)
                verify(!findChild(row, "biblioVaultCopyFolder_" + index).visible)
                mouseClick(row)
                compare(read.signalArguments[index][0].path, books.copies[index].path)
            }
            const locations = findChild(books, "biblioVaultCopyLocations")
            mouseClick(locations)
            const first = findChild(books, "biblioVaultCopyFolder_0")
            const last = findChild(books, "biblioVaultCopyFolder_3")
            verify(first.visible && last.visible)
            verify(first.text !== last.text)
            mouseClick(locations)

            const recording = { recordingKey: "recording:a", title: "Recorded Book", author: "Reader A",
                                fileCount: 12, folder: fixture.libraryPath + "Audiobooks", available: true }
            books.copies = [recording]
            const recordingRow = findChild(books, "biblioVaultCopy_0")
            compare(findChild(recordingRow, "biblioVaultCopyLabel_0").text, recording.title)
            verify(recordingRow.secondaryText.includes("12"))
            tryVerify(() => recordingRow.y > 0)
            mouseClick(recordingRow)
            compare(read.signalArguments[4][0].recordingKey, recording.recordingKey)
        }

        function test_moviesAndEpisode_data() {
            return [{ tag: "desktop", width: 1280, phone: false },
                    { tag: "phone", width: 390, phone: true }]
        }

        function test_moviesAndEpisode(data) {
            host.width = data.width
            host.androidHost = data.phone
            sheet.show("movie", "tt1234567", "Film")
            tryCompare(sheet, "phoneLayout", data.phone)
            sheet.rows = [{ addonName: "Streaming addon", release: "A remote source",
                            quality: "720p", infoHash: "fixture-remote", seeders: 2 }]
            compare(sheet.providerOptions.map(option => option.label), ["All", "Your Copy", "Streaming addon"])
            compare(sheet.visibleRows.map(row => row.quality), ["1080p", "4K", "720p"])
            const list = findChild(sheet, "sourcesSheetList")
            verify(list.headerItem.visible)
            const locations = findChild(list.headerItem, "theatreVaultCopyLocations")
            tryVerify(() => list.itemAtIndex(0) !== null && list.itemAtIndex(1) !== null)
            const first = list.itemAtIndex(0)
            compare(findChild(first, "theatreVaultCopyLabel_0").text, "1080p BluRay · MKV")
            const path = findChild(first, "theatreVaultCopyPath_0")
            verify(!path.visible)
            mouseClick(locations)
            verify(path.visible)
            compare(path.text, fixture.movies[0].path)
            mouseClick(locations)
            verify(!path.visible)
            mouseClick(findChild(list.itemAtIndex(1), "sourcePlay_1"))
            compare(play.count, 1)
            compare(play.signalArguments[0][0], fixture.movies[1].path)

            sheet.show("movie", "tt1234567", "Film")
            tryVerify(() => list.itemAtIndex(0) !== null)
            mouseClick(findChild(list.itemAtIndex(0), "sourcePlay_0"))
            compare(play.count, 2)
            compare(play.signalArguments[1][0], fixture.movies[0].path)

            sheet.show("series", "tt7654321:1:5", "Show", { metaLine: "S1 E5 · Episode five", season: 1, episode: 5 })
            compare(sheet.metaLine, "S1 E5 · Episode five")
            compare(sheet.visibleRows.length, 2)
            tryVerify(() => list.itemAtIndex(0) !== null)
            mouseClick(findChild(list.itemAtIndex(0), "sourcePlay_0"))
            compare(play.count, 3)
            compare(play.signalArguments[2][0], fixture.episodes[1].path)
        }

        function test_movieWatchStartsPreferredCopyWithoutOpeningSources() {
            const previous = play.count
            verify(!sheet.open)
            verify(sheet.playVaultMovie("tt1234567"))
            compare(play.count, previous + 1)
            compare(play.signalArguments[previous][0], fixture.movies[1].path)
            verify(!sheet.open)
            verify(!sheet.playVaultMovie("tt0000000"))
            compare(play.count, previous + 1)
        }
        function test_otherSourcesRevealProviderStateAndPreserveEpisode() {
            extensions.enabled = true
            const withCopies = "tt7654321:1:5"
            const withoutCopies = "tt7654321:1:6"
            const action = findChild(sheet, "theatreOtherSources")
            const count = findChild(sheet, "sourcesSheetCount")
            const empty = findChild(sheet, "sourcesSheetEmptyText")
            const list = findChild(sheet, "sourcesSheetList")
            sheet.show("series", withCopies, "Show", { season: 1, episode: 5, metaLine: "S1 E5" })
            compare(sheet.visibleRows.map(row => row.localPath), fixture.episodes.slice(1).map(row => row.path))
            compare(count.text, "2 local copies")
            compare(extensions.requests[0].mediaId, withCopies)
            mouseClick(action)
            compare(sheet.visibleRows.length, 0)
            verify(empty.visible)
            compare(empty.text, "Finding sources…")
            compare(action.text, "Your Copy")

            function remoteRow(id) {
                return { addonName: "Streaming addon", streamKind: "Direct", release: "Provider stream",
                         infoHash: id, fileIdx: 0, quality: "1080p", seeders: -1 }
            }
            extensions.requests[0].done([remoteRow("url:https://example.org/episode-5")])
            compare(sheet.visibleRows.map(row => row.addonName), ["Streaming addon"])
            compare(count.text, "1 source")
            compare(extensions.requests.length, 1)
            tryVerify(() => list.itemAtIndex(0) !== null)
            mouseClick(list.itemAtIndex(0))
            compare(remotePlay.count, 1)
            compare(remotePlay.signalArguments[0][5], withCopies)
            compare(remotePlay.signalArguments[0][7].episode, 5)

            sheet.show("series", withoutCopies, "Show", { season: 1, episode: 6, metaLine: "S1 E6" })
            sheet.chooseSourceManually()
            verify(!action.visible)
            compare(sheet.vaultLocalRows.length, 0)
            compare(extensions.requests[1].mediaId, withoutCopies)
            extensions.requests[1].done([remoteRow("url:https://example.org/episode-6")])
            tryVerify(() => list.itemAtIndex(0) !== null)
            mouseClick(list.itemAtIndex(0))
            compare(remotePlay.count, 2)
            compare(remotePlay.signalArguments[1][5], withoutCopies)
            compare(remotePlay.signalArguments[1][7].episode, 6)
            compare(play.count, 0)
        }

        function test_otherSourcesCanReturnToCopiesOrBackWhenNoProvider() {
            sheet.show("movie", "tt1234567", "Film")
            const action = findChild(sheet, "theatreOtherSources")
            const route = findChild(sheet, "sourcesSheetExtensionsRoute")
            mouseClick(action)
            compare(sheet.visibleRows.length, 0)
            verify(route.visible)
            mouseClick(action)
            compare(sheet.visibleRows.length, 2)
            mouseClick(action)
            mouseClick(findChild(sheet, "sourcesSheetBack"))
            verify(!sheet.open)
        }
    }
}
