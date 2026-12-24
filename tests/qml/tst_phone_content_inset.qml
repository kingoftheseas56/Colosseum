import QtQuick
import QtQuick.Window
import QtTest 1.3
import "../../qml" as App

TestCase {
    id: testCase
    name: "PhoneContentInset"
    when: windowShown

    Window {
        id: testWindow
        width: 412
        height: 915
        visible: true
    }

    Component {
        id: worldComponent
        App.WorldPage {
            width: 412
            height: 915
            medium: "Theatre"
            androidHost: true
            contentBottomInset: 120
        }
    }

    Component {
        id: downloadsComponent
        App.DownloadsPage {
            width: 412
            height: 915
            contentBottomInset: 120
            downloadsApi: null
            audiobooksApi: null
        }
    }

    Component {
        id: ebookDownloadsWindow

        Window {
            width: 390
            height: 780
            readonly property bool narrowPortrait: true
            readonly property bool androidHost: true
            property alias downloads: ebookDownloads

            App.DownloadsPage {
                id: ebookDownloads
                anchors.fill: parent
                contentBottomInset: 80
                audiobooksApi: null
                downloadsApi: QtObject {
                    property var totals: ({ items: 1, biblio: 1, bytes: 1543 })
                    function activeJobs() { return [] }
                    function series(world) {
                        return world === "biblio" ? [{ key: "author:fixture", title: "Fixture author", itemCount: 1 }] : []
                    }
                    function items(world, key) {
                        return [{ id: "fixture-epub", world: world, title: "Fixture book", path: "fixture.epub",
                                  bytes: 1543, missing: false }]
                    }
                }
            }
        }
    }

    function findChild(root, name) {
        if (!root)
            return null
        if (root.objectName === name)
            return root
        var children = root.children || []
        for (var i = 0; i < children.length; ++i) {
            var found = findChild(children[i], name)
            if (found)
                return found
        }
        return null
    }

    function test_world_viewport_extends_behind_bar_on_android() {
        var worlds = ["Theatre", "Tankoban", "Biblio"]
        for (var i = 0; i < worlds.length; ++i) {
            var medium = worlds[i]
            var world = worldComponent.createObject(testWindow.contentItem, { medium: medium })
            verify(world !== null)
            var scroll = findChild(world, medium.toLowerCase() + "WorldScroll")
            verify(scroll !== null)
            compare(scroll.y + scroll.height, world.height)
            world.androidHost = false
            // desktop runs behind the dock too (no band beside it, Hemanth 2026-11-30)
            compare(scroll.y + scroll.height, world.height)
            world.destroy()
        }
    }

    function test_downloads_viewport_ends_above_bar() {
        var downloads = downloadsComponent.createObject(testWindow.contentItem)
        verify(downloads !== null)
        var scroll = findChild(downloads, "downloadsPageScroll")
        verify(scroll !== null)
        compare(scroll.height, downloads.height - downloads.contentBottomInset)
        downloads.destroy()
    }

    function test_expanding_ebook_download_reveals_its_read_action() {
        const host = createTemporaryObject(ebookDownloadsWindow, testCase)
        verify(host)
        host.show()
        host.requestActivate()
        const downloads = host.downloads
        const scroll = findChild(downloads, "downloadsPageScroll")
        const shelf = findChild(downloads, "downloadsShelfCard_biblio_author:fixture")
        verify(scroll && shelf)
        tryCompare(scroll, "height", 700)
        tryVerify(() => shelf.mapToItem(scroll.contentItem, 0, 0).y > 100)
        let requestedPath = ""
        downloads.openRequested.connect(item => requestedPath = item.path)
        const beforeExpand = scroll.contentY
        downloads.toggleLedger("biblio", "author:fixture")
        tryCompare(downloads, "openLedgerKey", "author:fixture")
        tryVerify(() => findChild(downloads, "downloadsReadAction_fixture-epub") !== null)
        const read = findChild(downloads, "downloadsReadAction_fixture-epub")
        tryVerify(() => scroll.contentY > beforeExpand)
        tryVerify(() => {
            const y = read.mapToItem(scroll, 0, 0).y
            return y >= 0 && y + read.height <= scroll.height
        })
        verify(read.children[0].activate())
        compare(requestedPath, "fixture.epub")
    }

    function test_loaded_browse_pages_clear_the_dock_data() {
        return [
            { tag: "genre-index", page: "TheatreGenreIndex" },
            { tag: "continue", page: "ContinueSeeAllPage" },
            { tag: "ebook", page: "BiblioBook" },
            { tag: "comic", page: "ComicSeries" }
        ]
    }

    function test_loaded_browse_pages_clear_the_dock(data) {
        const component = Qt.createComponent(Qt.resolvedUrl("../../qml/" + data.page + ".qml"))
        compare(component.status, Component.Ready, component.errorString())
        const page = createTemporaryObject(component, testWindow.contentItem, {
            width: testWindow.width, height: testWindow.height
        })
        verify(page)
        const scroll = page.children.find(child => child.flickableDirection !== undefined)
            || findChild(page, "mangaChapterScroll")
        verify(scroll)
        const unpaddedHeight = scroll.contentHeight
        const viewportBottom = scroll.mapToItem(page, 0, scroll.height).y
        compare(viewportBottom, testWindow.height)

        page.contentBottomInset = 120
        compare(scroll.mapToItem(page, 0, scroll.height).y, viewportBottom)
        compare(scroll.contentHeight, unpaddedHeight + 120)
    }

    function test_universe_detail_dock_clearance_data() {
        return [
            { tag: "shelves", page: "ShelvesUniversePage", scroll: "shelvesScroll" },
            { tag: "saga", page: "SagaUniversePage", scroll: "sagaScroll" },
            { tag: "extension", page: "UniverseExtensionPage", scroll: "universeExtensionScroll" }
        ]
    }

    function test_universe_detail_dock_clearance(data) {
        const component = Qt.createComponent(Qt.resolvedUrl("../../qml/" + data.page + ".qml"))
        compare(component.status, Component.Ready, component.errorString())
        const page = createTemporaryObject(component, testWindow.contentItem)
        verify(page)
        const scroll = findChild(page, data.scroll)
        verify(scroll)
        const unpaddedHeight = scroll.contentHeight

        page.contentBottomInset = 120
        compare(scroll.height, testWindow.height)
        compare(scroll.contentHeight, unpaddedHeight + page.contentBottomInset)
    }
}
