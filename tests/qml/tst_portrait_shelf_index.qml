import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl

TestCase {
    id: suite
    name: "PortraitShelfIndex"

    Component {
        id: fixture
        Window {
            id: host
            width: 1280
            height: 720
            property alias shell: shell
            readonly property alias androidHost: shell.androidHost
            readonly property alias desktopPresentation: metrics.desktopPresentation
            readonly property alias narrowPortrait: metrics.narrowPortrait
            readonly property bool phonePreviewActive: shell.preview.enabled
            readonly property var worldDefinitions: []
            property alias world: world
            property alias index: index
            property alias shelves: shelves
            property bool oneShelf: false
            property bool shelfActive: true
            property Item requestedRow: null
            property Item activePortraitRowIndex: null
            App.AdaptiveLayout {
                id: metrics
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }
            Item { id: dummy }
            Flickable { id: dummyPage }
            Loader { id: dummyLayer; active: false }
            App.PhoneShellHost {
                id: shell
                window: host
                worldStack: dummy
                topbar: dummy
                page: dummyPage
                contentCol: dummy
                downloadsLayer: dummyLayer
                extensionsLayer: dummyLayer
                historyStatsLayer: dummyLayer
                syncCenterLayer: dummyLayer
                stremioPanel: dummyLayer
                accountFlyout: dummy
                wall: dummy
                escapeCommand: QtObject {}
            }
            App.WorldPage {
                id: world
                anchors.fill: parent
                medium: "Biblio"
                backdrop: host.contentItem
                tabBarSource: topBarBackOnly ? null : inlineTabs
                App.WorldTabBar {
                    id: inlineTabs
                    visible: !world.topBarBackOnly
                    backdrop: world.backdrop
                    tabModel: [{key: "explore", label: "Explore"}, {key: "library", label: "Library"}]
                    currentTab: "explore"
                }
                Column {
                    id: shelves
                    x: index.contentLeft
                    width: parent.width - index.contentLeft
                    visible: host.shelfActive
                    Item { id: first; height: 470; width: parent.width }
                    Item { id: second; height: 520; width: parent.width }
                    Item { id: third; height: 470; width: parent.width }
                }
                App.RowIndexSidebar {
                    id: index
                    parent: world.pageFlickable.contentItem
                    pageFlick: world.pageFlickable
                    flowHost: shelves
                    automationPrefix: "testShelfIndex"
                    rows: host.oneShelf ? [{key: "first", title: "First shelf", target: first}] : [
                        {key: "first", title: "First shelf", target: first},
                        {key: "second", title: "Second shelf", target: second},
                        {key: "third", title: "Third shelf", target: third}
                    ]
                    onRowRequested: target => {
                        host.requestedRow = target
                        const top = target.mapToItem(pageFlick.contentItem, 0, 0).y
                        pageFlick.contentY = Math.max(0, Math.min(top - currentOffset,
                            pageFlick.contentHeight - pageFlick.height))
                    }
                }
            }
        }
    }

    Component {
        id: albumDestination
        Item {
            id: destination
            anchors.fill: parent
            property alias header: header
            Vinyl.VinylAlbumPage {
                anchors.fill: parent
                backdrop: destination
                titleBarHeight: header.height
                titleActionsHost: header.pageActionsHost
                pageData: Vinyl.VinylPageData {
                    frozen: true
                    artworkRoot: Qt.resolvedUrl("../fixtures/vinyl-world")
                }
            }
            App.TitlePageBar {
                id: header
                width: parent.width
                height: 76
                z: 1
            }
        }
    }

    function openHost(orientation, width, height) {
        const host = createTemporaryObject(fixture, suite)
        verify(host)
        if (orientation) {
            host.shell.launchArguments = ["colosseum.exe", "--phone-preview=" + orientation,
                "--phone-size=" + width + "x" + height]
            verify(host.shell.initializeWindow(null))
        } else {
            host.width = width
            host.height = height
            host.show()
        }
        tryCompare(host.world, "width", width)
        tryCompare(host.world, "height", height)
        host.requestActivate()
        return host
    }

    function test_portrait_index_header_and_selection_data() {
        return [
            { tag: "390", width: 390, height: 844, backOnly: false },
            { tag: "413", width: 413, height: 924, backOnly: false },
            { tag: "extensions-390", width: 390, height: 844, backOnly: true }
        ]
    }

    function test_portrait_index_header_and_selection(data) {
        const host = openHost("portrait", data.width, data.height)
        if (data.backOnly) {
            host.world.topBarBackOnly = true
            host.world.topBarTitle = "Extensions"
        }
        const index = host.index
        const shelves = host.shelves
        verify(host.desktopPresentation && host.narrowPortrait)
        tryVerify(() => index.portraitIndexAvailable)
        compare(index.contentLeft, 0)
        compare(shelves.width, shelves.parent.width)

        const header = host.world.pageFlickable.shelfIndexHeaderHost
        const trigger = findChild(header, "testShelfIndexPortraitToggle")
        verify(trigger && trigger.visible)
        compare(trigger.height, 36)
        compare(findChild(trigger, "testShelfIndexPortraitCurrentRow").text, "First shelf")
        if (!data.backOnly) {
            compare(header.x, 0)
            compare(header.parent, host.world.tabBarSource)
            verify(header.y >= host.world.tabBarSource.stripHeight)
            verify(header.y + header.height <= host.world.tabBarSource.height)
        }
        trigger.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(trigger, "activeFocus", true)
        keyClick(Qt.Key_Return)
        tryCompare(index, "portraitIndexOpen", true)
        compare(host.world.pageFlickable.contentY, 0)
        compare(shelves.width, shelves.parent.width)
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Return)
        tryCompare(index, "portraitIndexOpen", false)
        tryCompare(trigger, "activeFocus", true)
        compare(host.requestedRow, shelves.children[1])
        verify(host.world.pageFlickable.contentY > 0)
        if (!data.backOnly) {
            tryCompare(header, "parent", host.world.dockedTabBar)
            compare(trigger.width, 52)
            compare(trigger.height, 54)
            const tray = findChild(host.world.dockedTabBar, "worldTabGlass")
            verify(header.x + trigger.width < tray.x)
            verify(header.y + header.height <= host.world.dockedTabBar.height + 0.5)
            compare(findChild(header, "testShelfIndexPortraitToggle"), trigger)
        }
        compare(shelves.width, shelves.parent.width)

        keyClick(Qt.Key_Return)
        tryCompare(index, "portraitIndexOpen", true)
        keyClick(Qt.Key_Escape)
        tryCompare(index, "portraitIndexOpen", false)

        mouseClick(trigger)
        tryCompare(index, "portraitIndexOpen", true)
        const parkedY = host.world.pageFlickable.contentY
        mouseClick(host.world, host.world.width - 12, Math.round(host.world.height / 2))
        tryCompare(index, "portraitIndexOpen", false)
        compare(host.world.pageFlickable.contentY, parkedY)

        keyClick(Qt.Key_Return)
        tryCompare(index, "portraitIndexOpen", true)
        host.oneShelf = true
        tryCompare(index, "portraitIndexAvailable", false)
        tryCompare(index, "portraitIndexOpen", false)
        verify(!trigger.visible)
        verify(trigger.parent !== header)
        compare(index.contentLeft, 0)
        compare(shelves.width, shelves.parent.width)
    }

    function test_drawer_groups_current_row_and_footer() {
        const host = openHost("portrait", 360, 800)
        const index = host.index
        const targets = host.shelves.children
        index.portraitSection = "Movies"
        host.world.tabBarSource.tabModel = [
            {key: "discover", label: "Discover"}, {key: "movies", label: "Movies"},
            {key: "shows", label: "Shows"}, {key: "anime", label: "Anime"},
            {key: "library", label: "Library"}
        ]
        index.rows = [
            { key: "popular", title: "Popular", target: targets[0], group: "Cinemeta" },
            { key: "top", title: "Top 10", target: targets[1] },
            { key: "stream", title: "Netflix", target: targets[2], group: "Streaming Catalogs" }
        ]
        let customize = 0
        let extensions = 0
        index.customizeAction = () => ++customize
        index.extensionsAction = () => ++extensions
        const trigger = findChild(host.world.pageFlickable.shelfIndexHeaderHost, "testShelfIndexPortraitToggle")
        mouseClick(trigger)
        tryCompare(index, "portraitIndexOpen", true)
        compare(host.activePortraitRowIndex, index)
        const drawer = findChild(index, "testShelfIndexPortraitDrawer")
        verify(drawer)
        compare(drawer.width, 300)
        compare(drawer.x, 12)
        compare(findChild(drawer.contentItem, "testShelfIndexPortraitHeading").text, "Index · Movies")
        const house = findChild(drawer.contentItem, "testShelfIndexRow_topAction")
        const popular = findChild(drawer.contentItem, "testShelfIndexRow_popularAction")
        const stream = findChild(drawer.contentItem, "testShelfIndexRow_streamAction")
        const divider = findChild(drawer.contentItem, "testShelfIndexGroupDivider")
        const cinemaHeading = findChild(drawer.contentItem, "testShelfIndexGroup_Cinemeta")
        const streamingHeading = findChild(drawer.contentItem, "testShelfIndexGroup_Streaming_Catalogs")
        verify(house && popular && stream && divider && cinemaHeading && streamingHeading)
        const y = (item) => item.mapToItem(drawer.contentItem, 0, 0).y
        tryVerify(() => y(house) < y(divider) && y(divider) < y(cinemaHeading) && y(cinemaHeading) < y(popular), 2000,
            `house: ${y(house)}, divider: ${y(divider)}, heading: ${y(cinemaHeading)}, popular: ${y(popular)}`)
        verify(y(popular) < y(streamingHeading) && y(streamingHeading) < y(stream))
        compare(popular.height, 38)
        verify(popular.active && !house.active)
        const clickTile = (name) => {
            const tile = findChild(drawer.contentItem, "testShelfIndex" + name + "Tile")
            verify(tile && tile.visible)
            tryVerify(() => tile.width > 0 && tile.height === 46)
            const pos = tile.mapToItem(drawer.contentItem, tile.width / 2, tile.height / 2)
            verify(pos.y > 0 && pos.y < drawer.contentItem.height, `${name} tile y=${pos.y}`)
            mouseClick(tile)
            tryCompare(index, "portraitIndexOpen", false)
        }
        clickTile("Customize")
        compare(customize, 1)
        mouseClick(trigger)
        tryCompare(index, "portraitIndexOpen", true)
        clickTile("Extensions")
        compare(extensions, 1)
        host.world.pageFlickable.contentY = 520
        tryCompare(trigger, "docked", true)
        const dock = host.world.dockedTabBar
        const tray = findChild(dock, "worldTabGlass")
        tryVerify(() => tray.x >= trigger.width + 7.5 && tray.x + tray.width <= dock.width + 0.5, 2000,
            `index ${trigger.width}, tray ${tray.x}..${tray.x + tray.width}, dock ${dock.width}`)
        mouseClick(trigger)
        tryCompare(index, "portraitIndexOpen", true)
        clickTile("Top")
        tryCompare(host.world.pageFlickable, "contentY", 0)
        mouseClick(trigger)
        tryCompare(index, "portraitIndexOpen", true)
        keyClick(Qt.Key_Back)
        tryCompare(index, "portraitIndexOpen", false)
        compare(host.activePortraitRowIndex, null)
    }

    function test_desktop_lanes_remain_data() {
        return [
            { tag: "desktop", orientation: "", width: 1280, height: 720 },
            { tag: "844", orientation: "landscape", width: 844, height: 390 },
            { tag: "924", orientation: "landscape", width: 924, height: 413 }
        ]
    }

    function test_desktop_lanes_remain(data) {
        const host = openHost(data.orientation, data.width, data.height)
        verify(!host.narrowPortrait)
        compare(host.world.pageFlickable.shelfIndexHeaderHost, null)
        compare(host.index.portraitIndexAvailable, false)
        compare(host.index.contentLeft, 80)
        compare(host.shelves.x, 80)
        host.index.collapsed = false
        tryCompare(host.index, "width", 240)
        compare(host.shelves.x, 268)
    }

    function test_album_index_uses_existing_detail_header() {
        const host = openHost("portrait", 390, 844)
        host.world.visible = false
        const album = createTemporaryObject(albumDestination, host.contentItem)
        verify(album)
        const index = findChild(album, "vinylRowIndexSidebar")
        verify(index)
        tryCompare(index, "portraitIndexAvailable", true)
        compare(index.contentLeft, 0)
        const trigger = findChild(album.header.pageActionsHost, "vinylRowIndexPortraitToggle")
        verify(trigger && trigger.visible)
        const shelvesWidth = index.flowHost.width
        trigger.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Return)
        tryCompare(index, "portraitIndexOpen", true)
        compare(index.flowHost.width, shelvesWidth)
        keyClick(Qt.Key_Escape)
        tryCompare(index, "portraitIndexOpen", false)
        compare(index.flowHost.width, shelvesWidth)
    }
}
