import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: suite
    name: "VinylSpinPortrait"

    function entries(kind) {
        return Array.from({length: 14}, (_, index) => ({
            title: "A Full Title With Enough Words to Wrap on a Phone " + index,
            artist: "First Artist", kind: kind
        }))
    }

    Component {
        id: fixture
        Window {
            id: phone
            width: 390; height: 800; visible: true
            property bool narrowPortrait: true
            property alias spin: spin
            Vinyl.VinylSpin {
                id: spin
                x: 14; width: phone.width - 2 * x
                height: implicitHeight
                songs: suite.entries("songs")
                albums: suite.entries("albums")
                artists: suite.entries("artists")
            }
        }
    }

    function test_pages_data() {
        return ["songs", "albums", "artists"].map(view => ({tag: view, view: view}))
    }

    function test_pages(data) {
        const phone = createTemporaryObject(fixture, suite)
        verify(phone)
        const spin = phone.spin
        spin.view = data.view
        const prefix = data.view === "songs" ? "vinylSpinSong_" : "vinylSpinTile_"
        const rail = findChild(spin, "vinylSpinRail")
        const next = findChild(spin, "vinylSpinNext")
        const previous = findChild(spin, "vinylSpinPrevious")
        const pager = findChild(spin, "vinylSpinPager")
        const chips = findChild(spin, "vinylSpinSwitch")
        tryCompare(spin, "columns", 1)
        compare(spin.pageSize, 4)
        compare(spin.pageCount, 4)
        tryVerify(() => findChild(spin, prefix + "3") !== null)
        verify(!findChild(spin, prefix + "4"))
        verify(pager.visible && pager.y >= rail.y + rail.height)
        verify(chips.x + chips.width <= spin.width)
        if (chips.y < 38) verify(chips.x + chips.width <= previous.mapToItem(spin, 0, 0).x)
        const first = findChild(spin, prefix + "0")
        const cover = findChild(first, first.objectName + "_cover")
        const title = findChild(first, first.objectName + "_captionTitle")
        const detail = findChild(first, first.objectName + "_captionDetail")
        compare(cover.width, 48)
        compare(cover.height, 48)
        compare(cover.radius, data.view === "artists" ? 24 : 8)
        compare(title.maximumLineCount, 2)
        tryCompare(title, "lineCount", 2)
        verify(title.mapToItem(first, 0, 0).x > cover.x + cover.width)
        compare(detail.text, data.view === "artists" ? "Artist" : "First Artist")
        verify(detail.y >= title.y + title.height)
        for (let i = 1; i < 4; ++i) {
            const previousRow = findChild(spin, prefix + (i - 1)).parent
            const row = findChild(spin, prefix + i).parent
            compare(row.x, first.parent.x)
            verify(row.y >= previousRow.y + previousRow.height)
        }
        verify(!previous.enabled)
        mouseClick(next)
        compare(spin.page, 1)
        verify(findChild(spin, prefix + "4"))
        mouseDrag(rail, rail.width - 30, 32, -120, 0, Qt.LeftButton)
        tryCompare(spin, "page", 2)
        mouseClick(next)
        compare(spin.pageItems.length, 2)
        verify(!next.enabled)
        const touch = touchEvent(rail)
        touch.press(0, rail, 30, 32).commit()
        touch.move(0, rail, 85, 32).commit()
        touch.move(0, rail, 150, 32).commit()
        touch.release(0, rail, 150, 32).commit()
        tryCompare(spin, "page", 2)
        mouseClick(previous)
        compare(spin.page, 1)
        spin.view = data.view === "songs" ? "albums" : "songs"
        compare(spin.page, 0)
        spin.view = data.view

        phone.narrowPortrait = false
        phone.width = 860
        tryCompare(spin, "columns", 3)
        compare(spin.pageSize, 12)
        compare(spin.pageCount, 2)
        verify(!pager.visible)
        const desktopFirst = findChild(spin, prefix + "0")
        compare(findChild(desktopFirst, desktopFirst.objectName + "_cover").width, 60)
        compare(findChild(desktopFirst, desktopFirst.objectName + "_captionTitle").maximumLineCount, 1)
        compare(desktopFirst.parent.y, findChild(spin, prefix + "2").parent.y)
        verify(desktopFirst.parent.x < findChild(spin, prefix + "2").parent.x)
    }
}
