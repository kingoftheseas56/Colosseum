import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    name: "PortraitGrids"

    Component {
        id: fixture
        Window {
            id: host
            visible: true
            width: 390
            height: 844
            property bool androidHost: true
            readonly property alias narrowPortrait: metrics.narrowPortrait
            property alias sourceComponent: surface.sourceComponent
            property alias item: surface.item

            App.AdaptiveLayout {
                id: metrics
                androidHost: host.androidHost
                desktopPresentation: true
                viewportWidth: host.width
                viewportHeight: host.height
            }

            Loader { id: surface; anchors.fill: parent }
        }
    }

    Component {
        id: discover
        App.DiscoverBrowser {
            automationPrefix: "gridTest"
            active: false
            posterVisualProfile: "gallery"
            fixedGalleryWidth: true
        }
    }

    Component {
        id: genres
        App.GenreMosaic {
            genres: [{ name: "Action" }, { name: "Adventure" }, { name: "Comedy" },
                     { name: "Drama" }, { name: "Fantasy" }]
        }
    }

    Component {
        id: wallpapers
        App.WallpaperSearch {
            results: [{ source_id: "one", source: "Wallhaven", thumb_url: "" },
                      { source_id: "two", source: "Wallhaven", thumb_url: "" },
                      { source_id: "three", source: "Wallhaven", thumb_url: "" }]
        }
    }

    Component {
        id: dock
        App.DockPicker {
            reducedMotion: true
            picks: ({ anime: [{ id: "a", title: "Anime pick" }] })
        }
    }

    function test_discoverFitsTwoFixedGalleryColumns() {
        const host = createTemporaryObject(fixture, null, { sourceComponent: discover, width: 260 })
        verify(host.narrowPortrait)
        const browser = host.item
        tryCompare(browser, "width", host.width)
        compare(browser._galleryColumnCountForTest, 2)
        const wall = findChild(browser, "gridTestDiscoverWall")
        verify(2 * wall.cellWidth <= wall.width, "discover: " + [wall.cellWidth, wall.width, browser.contentLeft, browser.width])
        verify(browser._galleryDelegateWidthForTest > browser.wallPosterWidth / 2, "discover: " + [wall.cellWidth, wall.width, browser.contentLeft, browser.width])
        host.androidHost = false
        verify(!host.narrowPortrait)
        compare(browser._galleryColumnCountForTest, 3)
        compare(browser._galleryDelegateWidthForTest, browser.wallPosterWidth)
    }

    function test_genresUseTheSameColumnsForLayoutAndKeys() {
        const host = createTemporaryObject(fixture, null, { sourceComponent: genres })
        const mosaic = host.item
        const grid = mosaic.children.find(child => typeof child.forceLayout === "function")
        compare(grid.columns, 2)
        tryVerify(() => grid.children[2].y > grid.children[0].y)
        const nav = mosaic.children.find(child => child.orientation === "grid")
        nav.handle({ key: Qt.Key_Down, modifiers: Qt.NoModifier })
        compare(mosaic.currentIndex, 2)

        host.androidHost = false
        compare(grid.columns, 5)
        tryCompare(grid.children[2], "y", grid.children[0].y)
    }

    function test_wallpaperGridFitsTwoTiles() {
        const host = createTemporaryObject(fixture, null, { sourceComponent: wallpapers })
        const grid = findChild(host.item, "wallpaperWallhavenResults")
        tryVerify(() => grid.itemAtIndex(2) !== null)
        const first = grid.itemAtIndex(0)
        const second = grid.itemAtIndex(1)
        const third = grid.itemAtIndex(2)
        compare(first.y, second.y)
        verify(second.x + second.width <= grid.width)
        verify(third.y > first.y)

        host.androidHost = false
        tryCompare(grid, "cellWidth", 154)
        host.width = 1280
        tryVerify(() => grid.itemAtIndex(2).y === grid.itemAtIndex(0).y)
    }

    function test_dockRetainsLabeledShortcutsAndAllThreeDecks() {
        const host = createTemporaryObject(fixture, null, { sourceComponent: dock, height: 510 })
        const picker = host.item
        tryCompare(picker, "width", host.width)
        const rail = findChild(picker, "dockPickerShortcutRail")
        const heading = findChild(picker, "dockPickHeading")
        const media = findChild(picker, "dockShortcut_media")
        const activity = findChild(picker, "dockShortcut_activity")
        verify(rail)
        verify(heading.mapToItem(picker, 0, 0).y >= rail.mapToItem(picker, 0, rail.height).y)
        verify(rail.contentWidth > rail.width)
        verify(activity.mapToItem(rail.contentItem, 0, 0).x > media.mapToItem(rail.contentItem, 0, 0).x)
        host.requestActivate()
        activity.forceActiveFocus()
        tryVerify(() => activity.activeFocus)
        const activityLeft = activity.mapToItem(rail, 0, 0).x
        verify(activityLeft >= -0.01 && activityLeft + activity.width <= rail.width + 0.01, "rail: " + [activityLeft, activity.width, rail.width, rail.contentX, rail.contentWidth])

        const page = findChild(picker, "dockPickPage_0")
        const movies = findChild(picker, "dockDeck_movies")
        const tv = findChild(picker, "dockDeck_tv")
        const anime = findChild(picker, "dockDeck_anime")
        tryVerify(() => anime.y > movies.y)
        compare(movies.y, tv.y)
        verify(tv.x + tv.width <= page.width + 0.01)
        verify(page.contentHeight > page.height)
        picker.visible = false
        verify(picker.restorePick({ slide: 0, column: 2, key: "a", medium: "anime", keyboard: false }))
        picker.visible = true
        const captions = findChild(picker, "dockPickTitle_anime")
        tryVerify(() => captions.mapToItem(page, 0, captions.height).y <= page.height + 0.01)
        anime.verticalSwipeRequested(-60)
        compare(picker.deckPage, 1)
        picker.selectDeckPage(0)

        host.androidHost = false
        tryCompare(anime, "y", movies.y)
        compare(page.height, anime.height)
        tryCompare(page, "contentY", 0)
        verify(rail.contentWidth <= rail.width)
    }
}
