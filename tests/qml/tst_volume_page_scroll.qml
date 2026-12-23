// The volumes page while the service keeps talking: news about the shelf must never move the reader's place.
import QtQuick
import QtTest
import "../../qml"
import "../../qml/MangaVolumes.js" as Vol

TestCase {
    id: tc
    name: "VolumePageScroll"
    when: windowShown
    width: 1280; height: 720
    visible: true

    QtObject {
        id: shelf
        property string synopsis: ""
        signal volumesChanged(string seriesId)
        signal progress(string volumeId, int done, int total)
        signal finished(string volumeId)
        signal failed(string volumeId, string reason)
        signal removed(string volumeId)
        signal synopsisReady(string volumeId)
        function volumesForSeries(id) {
            return Array.from({ length: 40 }, (_, i) => ({ id: "v" + (i + 1), number: i + 1, title: "", cover: "",
                state: i === 0 ? "ready" : "none", synopsis: i === 2 ? synopsis : "" }))
        }
        function statusOf(id) { return { state: "none" } }
        function localPages(id) { return [] }
    }
    Component {
        id: page
        MangaReadingRoom { width: 1280; height: 720; seriesId: "mal:13"; seriesTitle: "One Piece"; service: shelf; cinematicAvailable: true }
    }

    function test_news_keeps_the_place() {
        const room = createTemporaryObject(page, tc)
        const list = findChild(room, "mangaReadingRoomScroll")
        tryVerify(() => list.count === 40 && list.contentHeight > 5000)
        list.contentY += 2600
        wait(50)
        const y = list.contentY
        shelf.volumesChanged("mal:13")
        wait(100)
        compare(list.contentY, y, "the same shelf again")
        shelf.synopsis = "A new line of summary"
        shelf.synopsisReady("v3")
        wait(100)
        compare(list.contentY, y, "a changed row")
    }

    SignalSpy { id: asked; signalName: "cinematicVolumeRequested" }

    function test_every_volume_offers_cinematic() {
        const room = createTemporaryObject(page, tc)
        const button = findChild(room, "tankobanVolumeCinematic_1")
        tryVerify(() => button.visible)
        asked.target = room; asked.clear()
        button.triggered()
        compare(asked.count, 1)
        compare(asked.signalArguments[0][0], "v1")
        verify(!findChild(room, "tankobanVolumeDownload_1").enabled, "already here")
        findChild(room, "mangaReadingRoomScroll").contentY += 400
        tryVerify(() => findChild(room, "tankobanVolumeDownload_2")?.enabled === true)
    }

    function test_a_chapter_never_borrows_another_volumes_cover() {
        const volumes = { "13": { start: "109", end: "117" }, "115": { start: "1167", end: "1179" } }
        const covers = { "1": "one.jpg", "13": "thirteen.jpg" }
        const pages = [{ url: "page1.jpg" }, { url: "page2.jpg" }]
        compare(Vol.chapterCover(volumes, covers, 112, pages), "thirteen.jpg")
        compare(Vol.chapterCover(volumes, covers, "1170", pages), "page1.jpg", "its volume has no cover yet")
        compare(Vol.chapterCover(volumes, covers, 1204, pages), "page1.jpg", "no volume yet")
        compare(Vol.chapterCover(undefined, covers, undefined, undefined), "")
    }
}
