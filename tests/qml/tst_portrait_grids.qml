import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/PhonePreview.js" as PhonePreview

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
            property var phoneArguments: []
            readonly property var phonePreview: PhonePreview.parse(phoneArguments, "windows")
            readonly property alias narrowPortrait: metrics.narrowPortrait
            property alias sourceComponent: surface.sourceComponent
            property alias item: surface.item

            App.AdaptiveLayout {
                id: metrics
                androidHost: host.androidHost || host.phonePreview.enabled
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
        App.Taskbar {
            pickerScene: parent
            localMediaAvailable: true
            pickerReducedMotion: true
            pickerPicks: ({
                anime: [{ id: "b", title: "Other pick" }, { id: "a", title: "Anime pick" }],
                manga: [{ id: "m", title: "Manga pick" }],
                tributes: [{ id: "t", title: "Tribute pick" }]
            })
        }
    }

    Component { id: spy; SignalSpy {} }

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

    function test_dockRetainsLabeledShortcutsAndAllThreeDecks_data() {
        return [
            { tag: "390", width: 390, height: 844 },
            { tag: "413", width: 413, height: 924 }
        ]
    }

    function test_dockRetainsLabeledShortcutsAndAllThreeDecks(data) {
        const host = createTemporaryObject(fixture, null, {
            sourceComponent: dock, width: data.width, height: data.height, androidHost: false,
            phoneArguments: ["colosseum.exe", "--phone-preview=portrait",
                             "--phone-size=" + data.width + "x" + data.height]
        })
        verify(host.phonePreview.enabled && host.narrowPortrait)
        const taskbar = host.item
        taskbar.pickerReducedMotion = data.width === 390
        const files = createTemporaryObject(spy, host.contentItem, { target: taskbar, signalName: "openMediaClicked" })
        const picked = createTemporaryObject(spy, host.contentItem, { target: taskbar, signalName: "pickerPickRequested" })
        host.requestActivate()
        taskbar.open = true
        const picker = findChild(taskbar, "dockPicker")
        const rail = findChild(picker, "dockPickerShortcutRail")
        const heading = findChild(picker, "dockPickHeading")
        const media = findChild(picker, "dockShortcut_media")
        const activity = findChild(picker, "dockShortcut_activity")
        tryVerify(() => rail.visible && !heading.visible)
        compare(rail.contentWidth, rail.width)
        compare(rail.width, picker.width - 2 * picker.inset)
        compare(activity.mapToItem(rail.contentItem, 0, 0).x, media.mapToItem(rail.contentItem, 0, 0).x)
        verify(activity.mapToItem(rail.contentItem, 0, 0).y > media.mapToItem(rail.contentItem, 0, 0).y)
        compare(media.accessibleName, "Open Media")
        compare(activity.accessibleName, "Your Colosseum")
        tryVerify(() => media.width > 0 && media.height >= 44 && rail.height > 0 && picker.height > 0, 2500, "picker/rail/row " + [picker.width,picker.height,rail.width,rail.height,media.width,media.height, media.mapToItem(host.contentItem,0,0)])
        verify(waitForRendering(media))
        mouseClick(media)
        tryCompare(files, "count", 1)
        verify(!picker.visible)

        taskbar.open = true
        compare(picker.deckPage, -1)
        mouseClick(findChild(picker, "dockDeckDot_0"))
        tryVerify(() => heading.visible && !rail.visible)
        activity.forceActiveFocus()
        verify(!activity.activeFocus)

        const page = findChild(picker, "dockPickPage_0")
        const movies = findChild(picker, "dockDeck_movies")
        const tv = findChild(picker, "dockDeck_tv")
        const anime = findChild(picker, "dockDeck_anime")
        verify(page.width > picker.width * .85)
        tryVerify(() => anime.y > movies.y)
        compare(movies.y, tv.y)
        verify(tv.x + tv.width <= page.width + 0.01)
        const stage = findChild(picker, "dockPickStage_anime")
        stage.forceActiveFocus()
        tryVerify(() => stage.activeFocus)
        keyClick(Qt.Key_Right)
        const captions = findChild(picker, "dockPickTitle_anime")
        tryCompare(captions, "text", "Anime pick")
        tryCompare(anime, "turning", false)
        keyClick(Qt.Key_Return)
        compare(picked.count, 1)
        verify(!picker.visible)
        const returnState = picked.signalArguments[0][2]
        verify(taskbar.restorePicker(returnState))
        tryCompare(captions, "text", "Anime pick")
        tryVerify(() => captions.mapToItem(page, 0, captions.height).y <= page.height + 0.01)
        tryVerify(() => stage.activeFocus)
        anime.verticalSwipeRequested(-60)
        compare(picker.deckPage, 1)
        keyClick(Qt.Key_PageDown)
        tryCompare(picker, "deckPage", 2)
        keyClick(Qt.Key_PageUp)
        tryCompare(picker, "deckPage", 1)
        mouseClick(findChild(picker, "dockDeckDot_-1"))
        tryVerify(() => rail.visible && !heading.visible)
        const finger = touchEvent(rail)
        const x = rail.width - 30
        const y = rail.height - 30
        finger.press(0, rail, x, y).commit()
        finger.move(0, rail, x, y - 25).commit()
        finger.move(0, rail, x, y - 80).commit()
        finger.release(0, rail, x, y - 110).commit()
        tryCompare(picker, "deckPage", 0)

        host.phoneArguments = []
        host.width = 1280
        host.height = 720
        tryVerify(() => !host.narrowPortrait && rail.visible && heading.visible)
        verify(heading.mapToItem(picker, 0, 0).x > rail.mapToItem(picker, rail.width, 0).x)
        tryCompare(anime, "y", movies.y)
        compare(page.height, anime.height)
        tryCompare(page, "contentY", 0)
        verify(rail.contentWidth <= rail.width)
    }

    function test_dockShortcutFocusRevealsTheBottomOfAShortPage() {
        const host = createTemporaryObject(fixture, null, { sourceComponent: dock, height: 430, androidHost: false })
        const taskbar = host.item
        const picker = findChild(taskbar, "dockPicker")
        compare(picker.deckPage, 0)
        host.androidHost = true
        compare(picker.deckPage, -1)
        taskbar.pickerUtilityShortcuts = ["Account Centre", "Updates", "DLNA"].map((title, index) => ({
            key: "extra" + index, title, icon: "extensions.svg", available: true, utility: true, run: () => {}
        }))
        host.requestActivate()
        taskbar.open = true
        const rail = findChild(picker, "dockPickerShortcutRail")
        const last = findChild(picker, "dockShortcut_extra2")
        tryVerify(() => rail.contentHeight > rail.height)
        compare(rail.contentWidth, rail.width)
        last.forceActiveFocus()
        tryVerify(() => last.activeFocus && rail.contentY > 0)
        verify(last.mapToItem(rail, 0, last.height).y <= rail.height + .01)
        taskbar.open = false
        taskbar.open = true
        compare(rail.contentY, 0)
    }
}
