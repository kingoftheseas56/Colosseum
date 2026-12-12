import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/vinyl" as Vinyl

TestCase {
    id: suite
    name: "VinylHomeShelfPortrait"

    FontLoader { source: "../../assets/fonts/selawik/Selawik-Regular.ttf" }
    FontLoader { source: "../../assets/fonts/selawik/Selawik-Bold.ttf" }
    FontLoader { source: "../../assets/fonts/Fraunces-Regular.ttf" }

    function entries(kind, count) {
        return Array.from({length: count}, (_, index) => ({
            id: kind + index, kind: kind, artist: "An Artist", rank: index + 2,
            title: "A Full Record Title With More Words " + index
        }))
    }

    QtObject {
        id: worldStub
        function artwork(value) { return "" }
        function activate(item) {}
    }

    Component {
        id: shelfFixture
        Window {
            id: phone
            width: 390; height: 800; visible: true
            property bool narrowPortrait: true
            property alias shelf: shelf
            property var shelfRow
            Vinyl.VinylShelf {
                id: shelf
                x: 14; width: phone.width - 2 * x; height: implicitHeight
                home: true; worldData: worldStub; row: phone.shelfRow
                portraitSizingWidth: phone.width
                squareSpacing: 22
                cardSize: Math.floor((width - 6 * 22) / 7)
            }
        }
    }

    function test_cardWidths_data() {
        return [
            {tag: "continue", key: "continue-listening", kind: "songs", six: true},
            {tag: "mixes-radio", key: "mixes-radio", kind: "mixes-radio", six: false},
            {tag: "new-releases", key: "new-from-your-artists", kind: "albums", six: true},
            {tag: "albums", key: "albums-for-you", kind: "albums", six: true},
            {tag: "artists", key: "artists", kind: "artists", six: true}
        ]
    }

    function test_cardWidths(rowData) {
        const phone = createTemporaryObject(shelfFixture, suite, {
            shelfRow: {key: rowData.key, kind: rowData.kind, title: rowData.key,
                items: rowData.six ? entries(rowData.kind, 10) : entries("mixes", 2).concat(entries("radio", 8))}
        })
        verify(phone)
        const shelf = phone.shelf
        const prefix = "vinylCard_" + rowData.key + "_"
        const card = findChild(shelf, prefix + "0")
        verify(card)
        fuzzyCompare(card.width, (390 - 32) / 2.5, 0.1)
        const art = findChild(card, prefix + "0_cover")
        compare(art.width, card.width)
        const title = findChild(card, prefix + "0_captionTitle")
        compare(title.maximumLineCount, 2)
        tryCompare(title, "lineCount", 2)
        verify(!title.truncated, `${title.text}: ${title.width} wide, height ${title.height}/${title.contentHeight}`)
        const rail = card.exposureRail
        const third = findChild(shelf, prefix + "2")
        tryVerify(() => third.mapToItem(rail, 0, 0).x + third.width > rail.width)
        verify(third.mapToItem(rail, 0, 0).x < rail.width)
        verify(findChild(shelf, prefix + "9"), "the portrait rail reaches the rest of the row")
        mouseDrag(rail, rail.width - 30, 80, -150, 0, Qt.LeftButton)
        tryVerify(() => rail.contentX > 0)

        phone.narrowPortrait = false
        phone.width = 1280
        tryCompare(shelf, "width", 1252)
        const desktopWidth = rowData.six ? Math.floor((1252 - 6 - 5 * 25) / 6)
            : Math.floor((1252 - 6 * 22) / 7)
        const desktopCard = findChild(shelf, prefix + "0")
        verify(desktopCard)
        compare(desktopCard.width, desktopWidth)
        compare(findChild(desktopCard, prefix + "0_captionTitle").maximumLineCount, rowData.six ? 2 : 1)
        compare(shelf.effectiveSquareSpacing, rowData.six ? 25 : 22)
    }

    Component {
        id: boardFixture
        Window {
            id: phone
            width: 390; height: 844; visible: true
            property bool narrowPortrait: true
            property alias board: board
            property alias hero: hero
            property alias crate: crate
            House.WorldPage {
                id: board
                anchors.fill: parent
                medium: "Vinyl"
                tabBarSource: tabs
                insetDockedPortraitViewport: true
                Vinyl.VinylHero {
                    id: hero
                    width: parent.width; height: implicitHeight
                    slides: [
                        {kind: "topSong", item: {kind: "songs", title: "All I Want for Christmas Is You", artist: "Mariah Carey"},
                            sideItems: suite.entries("songs", 4)},
                        {kind: "topAlbum", item: {kind: "albums", title: "New Album"}, sideItems: []}
                    ]
                }
                House.WorldTabBar {
                    id: tabs
                    backdrop: board.backdrop
                    width: parent.width; height: implicitHeight
                    currentTab: "home"
                    tabModel: [{key: "home", label: "Home"}, {key: "discover", label: "Discover"},
                        {key: "explore", label: "Explore"}, {key: "library", label: "Library"}]
                }
                Vinyl.VinylCrate {
                    id: crate
                    width: parent.width; height: implicitHeight
                    portraitSizingWidth: phone.width
                    items: suite.entries("albums", 10)
                }
                Item { width: 1; height: 900 }
            }
        }
    }

    function test_stackedHeroAndPinnedViewport() {
        const phone = createTemporaryObject(boardFixture, suite)
        verify(phone)
        const hero = phone.hero
        const board = phone.board
        const crate = phone.crate
        const flick = board.pageFlickable
        tryCompare(hero, "slideIndex", 0)
        const row = findChild(hero, "vinylHeroSideRow_0")
        const last = findChild(hero, "vinylHeroSideRow_3")
        const title = findChild(hero, "vinylHeroOpenTitle")
        const play = findChild(hero, "vinylHeroPlay")
        const dot = findChild(hero, "vinylHeroDot_0")
        verify(row && last && title && play && dot)
        const leadTitle = title.children.find(child => child.maximumLineCount === 2)
        verify(leadTitle)
        tryVerify(() => leadTitle.width > 0)
        verify(!leadTitle.truncated, `${leadTitle.text}: ${leadTitle.width} wide`)
        function leadGap() { return row.mapToItem(hero, 0, 0).y - play.mapToItem(hero, 0, play.height).y }
        tryVerify(() => leadGap() >= 0 && leadGap() < 38, 1000, "side list starts just below the lead")
        verify(row.width >= hero.width - 54)
        compare(row.height, 45)
        verify(last.mapToItem(hero, 0, last.height).y < dot.mapToItem(hero, 0, 0).y)
        const fullHeight = hero.height
        hero.slideIndex = 1
        tryVerify(() => hero.height < fullHeight - 4 * row.height)
        hero.slideIndex = 0
        tryCompare(hero, "height", fullHeight)

        const pinPoint = board.tabBarSource.mapToItem(flick.contentItem, 0, 0).y
        const undockedY = flick.y
        flick.contentY = pinPoint - 1
        compare(board.tabsDocked, false)
        const before = crate.mapToItem(board, 0, 0).y
        flick.contentY = pinPoint + 1
        tryCompare(board, "tabsDocked", true)
        compare(flick.y, board.dockedTabBar.y + board.dockedTabBar.height)
        compare(flick.y, undockedY + board.dockedViewportInset)
        fuzzyCompare(crate.mapToItem(board, 0, 0).y, before - 2, 0.1)
        flick.contentY = board.parkY(crate)
        verify(crate.mapToItem(board, 0, 0).y > flick.y)
        flick.contentY += 60
        verify(flick.clip && crate.mapToItem(flick, 0, 0).y < 0)
        flick.contentY = 0
        tryCompare(flick, "y", undockedY)
    }

    function test_crateSwipesAndPages() {
        const phone = createTemporaryObject(boardFixture, suite)
        verify(phone)
        const crate = phone.crate
        const rail = findChild(crate, "vinylCrateRail")
        const next = findChild(crate, "vinylCrateNext")
        const previous = findChild(crate, "vinylCratePrevious")
        const card = findChild(crate, "vinylCrateTile_0_card")
        verify(card)
        fuzzyCompare(card.width, (390 - 32) / 2.5, 0.1)
        const third = findChild(crate, "vinylCrateTile_2")
        tryVerify(() => third.x < rail.width && third.x + third.width > rail.width)
        phone.board.pageFlickable.contentY = phone.board.parkY(crate)
        verify(!previous.enabled && next.enabled)
        mouseClick(next)
        tryVerify(() => rail.contentX > 0 && previous.enabled)
        mouseClick(previous)
        tryCompare(rail, "contentX", 0)
        mouseDrag(rail, rail.width - 30, 80, -150, 0, Qt.LeftButton)
        tryVerify(() => rail.contentX > 0)
    }
}
