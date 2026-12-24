// The manga page playing a volume it does not have: Cinematic, a picked source, and the ways out of it.
import QtQuick
import QtTest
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
        function localPages() { return [] }
    }
    QtObject {
        id: extensions
        readonly property bool tankorentMangaEnabled: true
        function installed() { return [{ id: "colosseum.well.indexers", enabled: true }] }
    }
    Component { id: series; App.MangaSeries { malCatalogRef: mal; tankobanCatalogRef: catalogue; tankobanVolumesRef: service; volumeStreamRef: river } }

    function volume(n) { return "tankoban:mal:1:volume:" + n }
    function open() {
        service.states = {}; service.downloads = []; river.log = []; river.known = {}; river.pack = []
        const page = createTemporaryObject(series, test, { width: 1280, height: 720 })
        page.sourcesPage.extensionsRef = extensions
        page.sourcesPage.service = service
        page.malId = "1"
        page.seriesTitle = "One Piece"
        tryVerify(() => page._volumeRow(volume(2)))
        return page
    }
    function pick(page, hash) { page.sourcesPage.pickNyaa({ infoHash: hash, releaseTitle: "One Piece v01-03" }) }

    function test_a_picked_source_plays_instead_of_downloading() {
        const page = open()
        page.readCinematic(volume(2))
        verify(page.sourcesPage.open && page.sourcesPage.streaming)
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
        verify(page.sourcesPage.open && !page.sourcesPage.streaming)
        pick(page, "bb")
        compare(service.downloads, [volume(2) + "<bb"])
        compare(river.log, [])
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
