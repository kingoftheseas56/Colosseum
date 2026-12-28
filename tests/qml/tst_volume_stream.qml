// The manga page playing a volume it does not have: Cinematic, a picked source, and the ways out of it.
import QtQuick
import QtTest
import QtCore
import "../../qml" as App

TestCase {
    id: test
    name: "VolumeStream"
    when: windowShown
    width: 1280; height: 720; visible: true

    QtObject {
        id: mal
        signal readyChanged()
        function ready() { return true }
        function matchByTitle() { return [{ mal_id: 1 }] }
        function mangaById() { return { mal_id: 1, title: "One Piece", status: "Publishing", images: { jpg: {} }, authors: [], genres: [] } }
    }
    QtObject {
        id: catalogue
        function ready() { return true }
        function volumes() { return [1, 2, 3].map(n => ({ number: String(n) })) }
        function seriesInfo() { return { volumeCount: 3, countBasis: "fixture" } }
    }
    QtObject {
        id: service
        property var states: ({})
        property var downloads: []
        signal volumesChanged(string seriesId)
        signal sourcesReady(string volumeId, var results)
        signal progress(string volumeId, real done, real total)
        signal finished(string volumeId)
        signal failed(string volumeId, string reason)
        signal removed(string volumeId)
        signal synopsisReady(string volumeId)
        function prepareSeries() {}
        function volumesForSeries(id) {
            return id !== "mal:1" ? [] : [1, 2, 3].map(n => ({ id: test.volume(n), seriesId: id, number: String(n), title: "", cover: "", state: states[test.volume(n)] || "none" }))
        }
        function statusOf(id) { return { state: states[id] || "none", done: 0, total: 0 } }
        function localPages(id) { return states[id] === "ready" ? [{ url: "file:///p.jpg" }] : [] }
        function searchSources() {}
        function searchSeriesSources() {}
        function downloadNyaa(id, hash) { downloads = downloads.concat([id + "<" + hash]); states = Object.assign({}, states, { [id]: "downloading" }) }
        function downloadNyaaBatch() {}
        function cancel() {}
    }
    QtObject {
        id: river
        property var log: []
        property var known: ({})
        property var pack: []
        signal listed(string volumeId)
        signal arrived(string volumeId, int page)
        signal failed(string volumeId, string reason)
        function open(id, number, hash, release) { known[id] = hash; log = log.concat(["open " + number + " " + hash]) }
        function close(id) { log = log.concat(["close " + id.split(":").pop()]) }
        function source(id) { return known[id] || "" }
        function holds(number) { return pack.includes(number) }
        function setFocus() {}
        property int pages: 200
        function localPages() { return new Array(pages).fill({}) }
    }
    QtObject {
        id: extensions
        readonly property bool tankorentMangaEnabled: true
        function installed() { return [{ id: "colosseum.well.indexers", enabled: true }] }
    }
    Settings {
        id: choices
        location: Qt.resolvedUrl("../../native/build-msvc/tst_volume_stream.ini")
        category: "tankoban"
    }
    Component {
        id: series
        App.MangaSeries {
            malCatalogRef: mal
            tankobanCatalogRef: catalogue
            tankobanVolumesRef: service
            volumeStreamRef: river
            sourcesPage.settingsLocation: choices.location
        }
    }

    function volume(n) { return "tankoban:mal:1:volume:" + n }
    function open() {
        service.states = {}; service.downloads = []; river.log = []; river.known = {}; river.pack = []; river.pages = 200
        // A colour change invalidates previously selected releases. Set the
        // starting preferences before the page reads them, away from player.ini.
        choices.setValue("smartPick", false)
        choices.setValue("colour", false)
        choices.setValue("misnumbered", "")
        const page = createTemporaryObject(series, test, { width: 1280, height: 720 })
        page.sourcesPage.extensionsRef = extensions
        page.sourcesPage.service = service
        page.sourcesPage.seriesVolumes = 100
        page.malId = "1"
        page.seriesTitle = "One Piece"
        tryVerify(() => page._volumeRow(volume(2)))
        return page
    }
    function bolt(page, row) {     // the column heads are a row 0 as well
        const line = findChild(page, "tankobanSourceRow_" + row)
        return line ? findChild(line, "sourceLive_" + row) : null
    }
    function offer(page, rows) {
        give(page, rows)
        tryVerify(() => bolt(page, rows.length - 1) !== null)
        tryCompare(page.sourcesPage, "opacity", 1)
    }
    function give(page, rows) {
        page.sourcesPage.applySources(page.sourcesPage.context.volumeId, rows.map(r => Object.assign({
            kind: "nyaa", releaseTitle: "One Piece v01-03 (Digital)", uploader: "1r0n", coverageLo: 1, coverageHi: 3, sizeBytes: 9e8, seeders: 60 }, r)))
    }
    function pick(page, hash) {
        offer(page, [{ infoHash: hash }])
        verify(bolt(page, 0).visible)
        mouseClick(bolt(page, 0))
    }

    function test_a_picked_source_plays_instead_of_downloading() {
        const page = open()
        page.readCinematic(volume(2))
        verify(page.sourcesPage.open && page.sourcesPage.liveAvailable)
        pick(page, "aa")
        compare(river.log, ["open 2 aa"])
        compare(service.downloads, [])
        verify(!page.sourcesPage.open)
        compare(page.openChapterId, volume(2))
        verify(page.cinematic)
        verify(!page.pendingReadActive)
        page.openChapterId = ""
        compare(river.log, ["open 2 aa", "close 2"])
        page.readCinematic(volume(2))                 // and the next time it does not ask
        verify(!page.sourcesPage.open)
        compare(river.log.pop(), "open 2 aa")
    }
    function test_plain_reading_and_download_still_download() {
        const page = open()
        page._readVolume(volume(2))
        verify(page.sourcesPage.open && !page.sourcesPage.liveAvailable)
        offer(page, [{ infoHash: "bb" }])
        verify(!bolt(page, 0).visible)
        mouseClick(findChild(page, "tankobanSourceDownload_0"))
        compare(service.downloads, [volume(2) + "<bb"])
        compare(river.log, [])
    }
    function smart() { const page = open(); page.sourcesPage.smartPick = true; return page }
    function test_smart_pick_plays_the_best_without_asking() {
        const page = smart()
        page.readCinematic(volume(2))
        give(page, [{ infoHash: "dead", seeders: 0 }, { infoHash: "weak", seeders: 1 }, { infoHash: "good" }])
        compare(river.log, ["open 2 good"])
        verify(!page.sourcesPage.open)
        verify(page.cinematic)
    }
    function test_a_silent_or_broken_source_gives_way() {
        const page = smart()
        page.smartPatience = 60
        page.readCinematic(volume(2))
        give(page, [{ infoHash: "a", seeders: 90 }, { infoHash: "b", seeders: 40 }, { infoHash: "c", seeders: 20 }])
        tryVerify(() => river.log.includes("open 2 b"))             // a never showed a page
        river.failed(volume(2), "not a zip")
        verify(river.log.includes("open 2 c"))
        verify(page.cinematic)
        river.arrived(volume(2), 0)
        wait(150)
        compare(page.openChapterId, volume(2))                      // c answered: nobody touches it
        compare(river.log.filter(l => l.startsWith("open")).length, 3)
    }
    function test_nothing_answers_and_the_list_is_shown() {
        const page = smart()
        page.smartPatience = 40
        page.readCinematic(volume(2))
        give(page, [{ infoHash: "a" }])
        tryVerify(() => page.sourcesPage.open)
        give(page, [{ infoHash: "a" }])
        wait(80)
        verify(page.sourcesPage.open)                               // and it stays: the reader chooses
        compare(service.downloads, [])
    }
    function test_a_source_that_cannot_stream_downloads_by_itself() {
        const page = smart()
        page.readCinematic(volume(2))
        give(page, [{ infoHash: "a" }])
        river.failed(volume(2), "solid archive")
        give(page, [{ infoHash: "a" }])
        compare(service.downloads, [volume(2) + "<a"])
    }
    function test_an_unsaid_omnibus_is_caught_by_its_pages() {
        const page = smart()
        page.readCinematic(volume(2))
        river.pages = 420
        give(page, [{ infoHash: "a", releaseTitle: "One Piece v01-03 (2013) (Digital)", seeders: 200 },
                    { infoHash: "x", releaseTitle: "One Piece Omnibus v01-03 (Digital)", seeders: 300 }])
        compare(river.log, ["open 2 a"])
        river.listed(volume(2))
        tryVerify(() => page.sourcesPage.open)
        verify(!river.log.includes("open 2 x"))
        page.sourcesPage.hide(true)
        page._streamRefused = ""                                    // another day
        page.readCinematic(volume(2))
        verify(page.sourcesPage.open)                               // it does not come back by itself
        offer(page, [{ infoHash: "a", seeders: 0 }])
        mouseClick(bolt(page, 0))                                   // but the reader may still want it
        compare(river.log[river.log.length - 1], "open 2 a")
        compare(page.sourcesPage.misnumbered, [])
    }
    function test_colour_is_asked_for_and_changes_the_source() {
        const page = smart()
        const both = [{ infoHash: "ink", seeders: 200 }, { infoHash: "paint", releaseTitle: "One Piece - Digital Colored Comics v01-03", seeders: 30 }]
        page.readCinematic(volume(2)); give(page, both)
        page.openChapterId = ""
        page.sourcesPage.setColour(true)
        page.readCinematic(volume(2)); give(page, both)
        page.openChapterId = ""
        compare(river.log, ["open 2 ink", "close 2", "open 2 paint", "close 2"])
        page.readCinematic(volume(2))
        compare(river.log.pop(), "open 2 paint")                    // and now it is remembered
    }
    function test_plain_reading_downloads_the_best_by_itself() {
        const page = smart()
        page._readVolume(volume(2))
        give(page, [{ infoHash: "weak", seeders: 1 }, { infoHash: "good" }])
        compare(service.downloads, [volume(2) + "<good"])
        service.states = { [volume(2)]: "failed" }
        service.failed(volume(2), "gone")
        compare(service.downloads.pop(), volume(2) + "<weak")
    }
    function test_download_always_asks() {
        const page = smart()
        page._openSources({ volumeId: volume(2), number: "2", title: "" })
        give(page, [{ infoHash: "a" }])
        verify(page.sourcesPage.open)
        compare(service.downloads, [])
    }
    function test_the_two_switches_sit_on_the_volumes_page() {
        const page = open()
        tryVerify(() => findChild(page, "volumeSmartPick") && findChild(page, "smartPickSwitch"))
        const view = findChild(page, "mangaReadingRoomScroll")
        wait(700)                                                   // the header settles first
        view.contentY += findChild(page, "volumeSmartPick").mapToItem(page, 0, 0).y - 400
        waitForRendering(page)
        mouseClick(findChild(page, "smartPickSwitch"))
        verify(page.sourcesPage.smartPick)
        const colour = findChild(page, "volumeColour")
        tryVerify(() => colour.visible)
        wait(500)                                                   // and the row makes room for it
        mouseClick(colour)
        verify(page.sourcesPage.colour)
    }
    function test_the_arrow_downloads_even_from_cinematic() {
        const page = open()
        page.readCinematic(volume(2))
        offer(page, [{ infoHash: "aa" }])
        mouseClick(findChild(page, "tankobanSourceDownload_0"))
        compare(service.downloads, [volume(2) + "<aa"])
        compare(river.log, [])
        tryVerify(() => !bolt(page, 0).visible)          // that row now shows its download
    }
    function test_seeders_choose_the_gold_one() {
        const page = open()
        page.readCinematic(volume(2))
        offer(page, [{ infoHash: "a", seeders: 60 }, { infoHash: "b", seeders: 2 }, { infoHash: "c", releaseTitle: "One Piece v02 (CBR)" }])
        verify(bolt(page, 0).marked)
        verify(bolt(page, 1).visible && !bolt(page, 1).marked)
        verify(!bolt(page, 2).visible, "a CBR is read whole")
        const list = findChild(page, "tankobanSourcesList")
        list.forceActiveFocus(Qt.TabFocusReason)
        list.currentIndex = 1
        keyClick(Qt.Key_Return)                     // Enter takes the gold one
        compare(service.downloads, [volume(2) + "<b"])
    }
    function test_both_are_reachable_by_keyboard() {
        const page = open()
        page.readCinematic(volume(2))
        offer(page, [{ infoHash: "a" }, { infoHash: "b" }])
        const list = findChild(page, "tankobanSourcesList")
        list.forceActiveFocus(Qt.TabFocusReason)
        list.currentIndex = 0
        keyClick(Qt.Key_Tab)
        verify(bolt(page, 0).activeFocus)
        keyClick(Qt.Key_Tab)
        verify(findChild(page, "tankobanSourceDownload_0").activeFocus)
        keyClick(Qt.Key_Return)
        compare(service.downloads, [volume(2) + "<a"])
    }
    function test_a_source_that_cannot_stream_is_downloaded() {
        const page = open()
        page.readCinematic(volume(1))
        pick(page, "cc")
        river.failed(volume(1), "a CBR")
        compare(service.downloads, [volume(1) + "<cc"])
        compare(page.openChapterId, "")
        verify(page.pendingReadActive, "it opens when the download is done")
        compare(page.pendingReadVolumeId, volume(1))
        service.states = { [volume(1)]: "ready" }
        service.finished(volume(1))
        compare(page.openChapterId, volume(1))
        verify(page.cinematic, "still in Cinematic")
        compare(page.streamedVolumeId, "")
    }
    function test_the_next_volume_comes_from_the_same_pack() {
        const page = open()
        page.readCinematic(volume(1))
        pick(page, "dd")
        river.pack = ["1", "2"]
        page._cinematicCross(volume(2))
        compare(page.openChapterId, volume(2))
        compare(page.streamedVolumeId, volume(2))
        verify(river.log.includes("open 2 dd"))
        verify(page.cinematic)
        compare(river.log.filter(l => l === "close 2").length, 0)
    }
    function test_continue_plays_from_the_remembered_torrent() {
        const page = open()
        river.known = { [volume(3)]: "ee" }
        page.cinematicNext = true
        page.resumeTankobanVolume(volume(3))
        compare(river.log, ["open 3 ee"])
        compare(page.openChapterId, volume(3))
        verify(page.cinematic)
    }
}
