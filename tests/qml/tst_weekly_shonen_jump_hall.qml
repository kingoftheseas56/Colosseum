import QtQuick
import QtTest

TestCase {
    id: test
    name: "WeeklyShonenJumpHall"
    width: 1160; height: 860
    when: windowShown
    Component {
        id: catalogueFixture
        QtObject {
            property var rows: ({})
            property var requests: []
            signal seriesChanged(int malId)
            signal seriesFailed(int malId, string reason)
            function volumes(malId) { return rows[malId] || [] }
            function requestSeries(malId) { requests = requests.concat([malId]) }
        }
    }
    function fixture(catalogue) {
        const hall = createTemporaryQmlObject(
            'import QtQuick; import "../../qml" as App; App.JumpMangaHall { width: 1060; reducedMotion: true; works: [{title:"One Piece",mal:13}, {title:"Naruto",mal:11}, {title:"Bleach",mal:12}, {title:"Death Note",mal:21}] }',
            test.parent, String(Qt.resolvedUrl("fixture.qml")))
        verify(hall)
        if (catalogue) hall.catalogue = catalogue
        return hall
    }
    function test_banners_expand_in_place_and_swap_without_mixing() {
        const hall = fixture()
        const one = findChild(hall, "jumpMangaBanner_13")
        const naruto = findChild(hall, "jumpMangaBanner_11")
        const bleach = findChild(hall, "jumpMangaBanner_12")
        verify(one && naruto && bleach)
        wait(50)
        const rest = naruto.y
        verify(!findChild(hall, "jumpMangaVolumeFlow"))
        mouseClick(one, 150, 30)
        compare(hall.expandedMal, 13)
        tryVerify(() => naruto.y > rest)
        let flow = findChild(hall, "jumpMangaVolumeFlow")
        verify(flow)
        compare(flow.seriesTitle, "One Piece")
        compare(flow.volumes[0].number, 1)
        verify(flow.count > 100)
        verify(!flow.volumeWheel)
        const signal = signalSpy.createObject(test, { target: hall, signalName: "volumeRequested" })
        flow.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Right)
        compare(flow.currentIndex, 1)
        keyClick(Qt.Key_Return)
        compare(signal.count, 1)
        compare(signal.signalArguments[0][0].malId, 13)
        compare(signal.signalArguments[0][0].requestedVolumeNumber, 2)
        mouseClick(naruto, 150, 30)
        tryCompare(hall, "expandedMal", 11)
        flow = findChild(hall, "jumpMangaVolumeFlow")
        compare(flow.seriesTitle, "Naruto")
        compare(flow.currentIndex, 0)
        flow.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Escape)
        tryCompare(hall, "expandedMal", 0)
        compare(naruto.y, rest)
        const fallback = signalSpy.createObject(test, { target: hall, signalName: "seriesRequested" })
        mouseClick(bleach, 150, 30)
        compare(hall.expandedMal, 12)
        const series = findChild(hall, "jumpMangaOpenSeries")
        verify(series)
        wait(50)
        mouseClick(series, 20, 16)
        compare(fallback.count, 1)
        compare(fallback.signalArguments[0][0].mal, 12)
        compare(hall.expandedMal, 12)
        compare(hall.profilesByMal[42], null)
        signal.destroy()
        fallback.destroy()
    }
    function test_horizontal_drag_and_vertical_wheel() {
        const hall = fixture()
        const banner = findChild(hall, "jumpMangaBanner_13")
        wait(50)
        mouseClick(banner, 150, 30)
        const flow = findChild(hall, "jumpMangaVolumeFlow")
        verify(flow)
        mouseWheel(flow, 530, 210, 0, -120)
        wait(100)
        compare(flow.currentIndex, 0)
        mouseDrag(flow, 530, 210, -270, 0, Qt.LeftButton, Qt.NoModifier, 15)
        tryVerify(() => flow.currentIndex !== 0)
        compare(flow.seriesTitle, "One Piece")
    }
    function test_curated_app_page_uses_original_now_and_classics_shelves() {
        const page = createTemporaryQmlObject(
            'import QtQuick; import "../../qml" as App; App.ShelvesUniversePage { universeName: "Weekly Shonen Jump" }',
            test.parent, String(Qt.resolvedUrl("pageFixture.qml")))
        verify(page)
        tryVerify(() => !!findChild(page, "jumpMangaBanner_13") && !!findChild(page, "jumpMangaBanner_11"))
        compare(page.tableShelves.length, 2)
        compare(page.shelfCount(page.tableShelves[0]), 20)
        compare(page.shelfCount(page.tableShelves[1]), 20)
        verify(!findChild(page, "shelvesTableRow_in-the-magazine-now_0"))
        for (const shelf of page.tableShelves)
            for (const run of shelf.runs)
                for (const entry of page.runWorks(run)) {
                    const row = findChild(page, "jumpMangaBanner_" + entry.mal)
                    verify(row && row.expandable, entry.title)
                }
        const banner = findChild(page, "jumpMangaBanner_13")
        const scroll = findChild(page, "shelvesScroll")
        scroll.contentY = Math.max(0, banner.mapToItem(scroll.contentItem, 0, 0).y - 230)
        wait(50)
        mouseClick(banner, 150, 32)
        const flow = findChild(page, "jumpMangaVolumeFlow")
        verify(flow)
        const signal = signalSpy.createObject(test, { target: page, signalName: "seriesEntryRequested" })
        flow.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Return)
        compare(signal.count, 1)
        compare(signal.signalArguments[0][0].provider, "anilist")
        compare(signal.signalArguments[0][0].malId, 13)
        compare(signal.signalArguments[0][0].requestedVolumeNumber, 1)
        const classics = findChild(page, "jumpMangaBanner_11")
        classics.focusHeader()
        keyClick(Qt.Key_Return)
        tryVerify(() => findChild(page, "jumpMangaVolumeFlow")?.seriesTitle === "Naruto")
        compare(banner.open, false)
        compare(classics.open, true)
        signal.destroy()
    }
    function test_exact_catalogue_loading_rejects_stale_replies_and_count_only_rows() {
        const catalog = createTemporaryObject(catalogueFixture, test)
        const hall = fixture(catalog)
        const bleach = findChild(hall, "jumpMangaBanner_12")
        wait(50)
        compare(catalog.requests.length, 0)
        mouseClick(bleach, 150, 30)
        compare(hall.expandedMal, 12)
        compare(catalog.requests, [12])
        verify(!findChild(hall, "jumpMangaVolumeFlow"))
        catalog.rows = ({21: [{number:"1", cover:"https://example.invalid/death-note.jpg"}]})
        catalog.seriesChanged(21)
        verify(!findChild(hall, "jumpMangaVolumeFlow"))
        const cover = String(Qt.resolvedUrl("../../assets/universes/anime/one-piece/vol-001.jpg"))
        catalog.rows[12] = [{number:"1", cover:""}, {number:"2", cover:cover},
                            {number:"2", cover:cover}, {number:"bad", cover:cover}]
        catalog.seriesChanged(12)
        const flow = findChild(hall, "jumpMangaVolumeFlow")
        verify(flow)
        compare(flow.seriesTitle, "Bleach")
        compare(flow.count, 1)
        const signal = signalSpy.createObject(test, { target: hall, signalName: "volumeRequested" })
        flow.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Return)
        compare(signal.count, 1)
        compare(signal.signalArguments[0][0].malId, 12)
        compare(String(signal.signalArguments[0][0].requestedVolumeNumber), "2")
        signal.destroy()
    }
    Component { id: signalSpy; SignalSpy {} }
}
