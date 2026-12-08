import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    name: "DiscoverPortraitSources"

    Component {
        id: fixture
        Window {
            id: host
            visible: true
            width: 390
            height: 844
            property bool phonePreviewActive: true
            readonly property bool desktopPresentation: true
            readonly property alias narrowPortrait: metrics.narrowPortrait
            property bool multipleSources: true
            property bool showAuthors: false
            readonly property alias browser: browser
            readonly property alias board: world

            App.AdaptiveLayout {
                id: metrics
                androidHost: host.phonePreviewActive
                desktopPresentation: host.desktopPresentation
                viewportWidth: host.width
                viewportHeight: host.height
            }

            App.WorldPage {
                id: world
                anchors.fill: parent
                medium: host.multipleSources ? "Theatre" : "Tankoban"

                App.DiscoverBrowser {
                    id: browser
                    width: parent.width
                    height: flowHeight
                    pageFlick: world.pageFlickable
                    automationPrefix: "test"
                    posterVisualProfile: "gallery"
                    showAuthorAtRest: host.showAuthors
                    adapter: ({
                        types: () => [{ key: "show", label: "Series" }],
                        catalogs: () => {
                            const source = host.multipleSources ? "Cinemeta" : "Jikan"
                            const choices = [
                                { key: "popular", title: "Popular", sourceName: source },
                                { key: "top", title: "Top", sourceName: source }
                            ]
                            if (host.multipleSources)
                                choices.push({ key: "addon", title: "Show picks", sourceName: "Screen Addon",
                                               sourceKind: "extension", addonId: "sample.addon" })
                            return choices
                        },
                        defaultCatalog: () => "popular",
                        filters: () => [{ group: "Genre", options: [{ key: "drama", label: "Drama" }] }],
                        fetchPage: (state, cursor, generation, done) => {
                            const items = []
                            const titles = [
                                "Spider-Man: Brand New Day",
                                "Guarding Stars: The Bodyguard",
                                "The Hunger Games: The Ballad of Songbirds & Snakes",
                                "Home Alone", "Whalefall"
                            ]
                            for (let i = 0; i < 16; ++i)
                                items.push({ id: state.catalogKey + i, type: "series",
                                             title: titles[i] || "Catalogue title " + i, author: "Example author" })
                            done(generation, { items: items, exhausted: true })
                        }
                    })
                }
            }
        }
    }

    function openHost(options) {
        const host = createTemporaryObject(fixture, null, options)
        verify(host)
        tryCompare(host.board, "width", host.width)
        tryCompare(host.browser, "automationItemCount", 16)
        return host
    }

    function test_singleSourceLeavesNoRailAndKeepsCategoriesAndFilters() {
        const host = openHost({ multipleSources: false })
        const browser = host.browser
        const rail = findChild(host.board, "testDiscoverSidebar")
        const toggle = findChild(browser, "testDiscoverSourceToggle")
        const wall = findChild(browser, "testDiscoverWall")
        compare(browser.currentSource, "Jikan")
        verify(rail && !rail.visible)
        verify(toggle && !toggle.visible)
        compare(browser.contentLeft, 0)
        compare(wall.mapToItem(host.board, 0, 0).x, browser.mapToItem(host.board, 0, 0).x)
        verify(findChild(browser, "testDiscoverCategoryPicker").enabled)
        verify(findChild(browser, "discoverFilterPicker").visible)
    }

    function test_multipleSourcesOverlayAtUnchangedBoardWidth() {
        const host = openHost({ multipleSources: true })
        const browser = host.browser
        const wall = findChild(browser, "testDiscoverWall")
        const viewport = host.board.pageFlickable
        const toggle = findChild(browser, "testDiscoverSourceToggle")
        const rail = findChild(host.board, "testDiscoverSidebar")
        const scrim = findChild(host.board, "testDiscoverSourceScrim")
        verify(toggle.visible && !rail.visible && !scrim.visible)
        const closedX = wall.mapToItem(host.board, 0, 0).x
        const closedWidth = wall.width
        const closedColumns = browser._galleryColumnCountForTest
        const closedCard = browser._galleryDelegateWidthForTest
        compare(browser.contentLeft, 0)
        compare(closedX, browser.mapToItem(host.board, 0, 0).x)

        toggle.activate(Qt.MouseFocusReason)
        tryVerify(() => rail.visible)
        compare(rail.mapToItem(host.board, 0, 0).y, viewport.y)
        compare(scrim.width, viewport.width)
        verify(rail.width < viewport.width)
        compare(browser.contentLeft, 0)
        compare(wall.mapToItem(host.board, 0, 0).x, closedX)
        compare(wall.width, closedWidth)
        compare(browser._galleryColumnCountForTest, closedColumns)
        compare(browser._galleryDelegateWidthForTest, closedCard)

        const addon = findChild(rail, "testDiscoverSource_Screen_Addon")
        verify(addon)
        const action = addon.children.find(item => typeof item.activate === "function")
        verify(action.activate(Qt.MouseFocusReason))
        tryCompare(browser, "currentCatalogKey", "addon")
        compare(browser.currentSource, "Screen Addon")
        tryVerify(() => !rail.visible)
        compare(wall.width, closedWidth)
        compare(browser.items[0].id, "addon0")

        toggle.activate(Qt.MouseFocusReason)
        tryVerify(() => scrim.visible)
        mouseClick(scrim, scrim.width - 8, 30)
        tryVerify(() => !scrim.visible)
        compare(browser.currentSource, "Screen Addon")

        toggle.activate(Qt.MouseFocusReason)
        tryVerify(() => rail.visible)
        browser.active = false
        verify(!rail.visible)
        verify(!browser.portraitSourcesOpen)
        console.info("390px portrait: content x =", closedX, "grid width =", closedWidth,
                     "columns =", closedColumns, "poster width =", closedCard)
    }

    function test_portraitPosterDensity_data() {
        return [
            { tag: "regular phone", width: 390, columns: 3 },
            { tag: "OnePlus phone", width: 413, columns: 3 },
            { tag: "book author byline", width: 390, columns: 3, showAuthors: true },
            { tag: "narrow phone", width: 330, columns: 2 }
        ]
    }

    function test_portraitPosterDensity(data) {
        const host = openHost({ width: data.width, showAuthors: !!data.showAuthors })
        const browser = host.browser
        const wall = findChild(browser, "testDiscoverWall")
        compare(browser._galleryColumnCountForTest, data.columns)
        tryVerify(() => wall.itemAtIndex(data.columns) !== null)
        const first = wall.itemAtIndex(0)
        const last = wall.itemAtIndex(data.columns - 1)
        compare(last.y, first.y)
        verify(wall.itemAtIndex(data.columns).y > first.y)
        verify(last.x + last.width <= browser.width + 0.01)
        verify(browser.width - last.x - last.width < data.columns)
        for (let i = 0; i < data.columns; ++i) {
            const card = wall.itemAtIndex(i)
            const title = card.children.find(child => child.text === card.item.title)
            verify(title && !title.truncated, card.item.title)
            compare(title.font.pixelSize, 13)
            compare(title.y - 10, Math.floor(card.width * 1.5))
            verify(title.y + title.contentHeight <= card.height)
            if (data.showAuthors) {
                const author = card.children.find(child => child.text === card.item.author)
                verify(author.visible && author.y + author.height <= card.height)
            }
        }
        console.info(data.width + "px portrait: " + data.columns + " posters at "
                     + first.width + "px with a " + (wall.cellWidth - first.width) + "px gap")
    }

    function test_landscapeKeepsRegularGalleryCaptions() {
        const host = openHost({ width: 844, height: 390 })
        verify(!host.narrowPortrait)
        const wall = findChild(host.browser, "testDiscoverWall")
        tryVerify(() => wall.itemAtIndex(0) !== null)
        compare(wall.itemAtIndex(0).titleLineCount, 2)
        compare(wall.cellWidth - wall.itemAtIndex(0).width, 20)
    }

    function test_desktopStillReservesTheExistingRail() {
        const host = openHost({ phonePreviewActive: false, width: 1280, height: 720 })
        const browser = host.browser
        const rail = findChild(browser, "testDiscoverSidebar")
        verify(rail.visible && rail.collapsed)
        verify(!findChild(browser, "testDiscoverSourceToggle").visible)
        compare(browser.contentLeft, 80)
        rail.collapsed = false
        tryCompare(browser, "contentLeft", 268)
        verify(!browser.portraitSourcesOpen)
    }
}
