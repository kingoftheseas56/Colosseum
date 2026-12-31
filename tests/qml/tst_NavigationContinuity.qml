import QtQuick
import QtTest
import "../../qml" as UI

Item {
    id: shell
    width: 1280
    height: 760
    property string currentWorld: ""
    property string readingRoomTitleId: ""
    property Item readingRoomReturnFocus: null
    readonly property bool immersive: readingRoomTitleId !== ""

    // Theatre's inactive See All overlay normally inherits the shell's theme.
    QtObject { id: theme; readonly property real margin: 28 }

    Component {
        id: theatreComponent
        Item {
            anchors.fill: parent
            visible: shell.currentWorld === "Theatre" && !shell.immersive
            UI.TheatreWorld {
                anchors.fill: parent
                lifecycleActive: shell.currentWorld === "Theatre" && !shell.immersive
                // The stock Qt runner has no profile history services.
                progressRevision: 0
                continueRows: lifecycleActive ? [{
                    id: "tt2000", kind: "video", title: "Continue fixture", progress: 0.2,
                    cover: Qt.resolvedUrl("../lanista_capture/assets/theatre-posters/batman.jpg")
                }] : []
            }
        }
    }

    Component {
        id: tankobanComponent
        Item {
            anchors.fill: parent
            visible: shell.currentWorld === "Tankoban" && !shell.immersive
            UI.TankobanWorld {
                anchors.fill: parent
                lifecycleActive: shell.currentWorld === "Tankoban" && !shell.immersive
                onMangaOpenById: (title, malId) => shell.readingRoomTitleId = malId
            }
        }
    }

    UI.KeyboardAction {
        id: roomBack
        visible: shell.immersive
        width: 100
        height: 40
        accessibleName: "Back"
        onVisibleChanged: if (visible) forceActiveFocus(Qt.OtherFocusReason)
        onTriggered: {
            shell.readingRoomTitleId = ""
            shell.readingRoomReturnFocus?.forceActiveFocus(Qt.OtherFocusReason)
        }
    }

    TestCase {
        id: test
        name: "NavigationContinuity"
        when: windowShown

        function init() {
            shell.currentWorld = ""
            shell.readingRoomTitleId = ""
            shell.readingRoomReturnFocus = null
            failOnWarning(/.*WorldPage\.qml:.*(ReferenceError|TypeError|Cannot assign|binding loop).*/i)
        }

        function fixtureItems(type) {
            return Array.from({ length: 60 }, (_, i) => ({
                id: type === "manga" ? String(i + 1) : "tt" + (i + 1000),
                type: type,
                title: "Fixture " + (i + 1),
                cover: "",
                raw: {}
            }))
        }

        function mount(component, prefix, type) {
            const host = createTemporaryObject(component, shell)
            verify(host)
            const world = findChild(host, prefix + "World")
            const browser = findChild(world, prefix + "DiscoverBrowser")
            const wall = findChild(browser, prefix + "DiscoverWall")
            verify(world && browser && wall)
            const items = fixtureItems(type)
            const requests = []
            // Keep the production paging/selection logic, with a deterministic offline source.
            browser.adapter = {
                types: () => [{ key: type, label: type }],
                catalogs: () => [{ key: "fixture", title: "Fixture", sourceKind: "house" }],
                defaultCatalog: () => "fixture",
                filters: () => [{ group: "Genre", options: [{ key: "history", label: "History" }] }],
                fetchPage: (state, cursor, generation, done) => {
                    if (!cursor) {
                        done(generation, { items: items, nextCursor: "next", exhausted: false })
                        return null
                    }
                    const pending = { generation: generation, done: done, cancelled: false }
                    requests.push(pending)
                    return () => { pending.cancelled = true }
                }
            }
            return { world: world, browser: browser, wall: wall, requests: requests }
        }

        function ready(view, worldName) {
            shell.currentWorld = worldName
            tryCompare(view.browser, "active", true)
            tryVerify(() => view.browser.items.length === 60)
            tryVerify(() => view.world.pageFlickable.contentHeight
                            > view.world.pageFlickable.height + 1200)
        }

        function test_theatre_switch_keeps_discover_position_and_focus() {
            const theatre = mount(theatreComponent, "theatre", "movie")
            const tankoban = mount(tankobanComponent, "tankoban", "manga")
            ready(theatre, "Theatre")
            theatre.browser.setFilter("Genre", "history")
            const flick = theatre.world.pageFlickable
            flick.contentY = 920
            const tabBar = theatre.world.dockedTabBar
            tryCompare(tabBar, "visible", true)
            tabBar.forceActiveFocus(Qt.TabFocusReason)
            tryCompare(tabBar, "activeFocus", true)
            theatre.browser.requestPage()

            for (const offset of [920, 1040]) {
                const requestCount = theatre.requests.length
                verify(requestCount > 0 && theatre.browser.loading)
                const pending = theatre.requests[requestCount - 1]
                flick.contentY = offset
                ready(tankoban, "Tankoban")
                tryCompare(theatre.browser, "active", false)
                verify(pending.cancelled, "The hidden browser cancels its outstanding fetch")
                theatre.browser.requestPage()
                compare(theatre.requests.length, requestCount, "A hidden browser cannot request the next page")
                pending.done(pending.generation, { items: [fixtureItems("movie")[0]], exhausted: true })
                compare(theatre.browser.items.length, 60, "A retired result cannot change the hidden wall")
                verify(flick.contentHeight - flick.height >= offset,
                       "A hidden Discover wall still provides valid bounds for the current position")
                compare(flick.contentY, offset)

                ready(theatre, "Theatre")
                compare(theatre.requests.length, requestCount + 1, "Resume the interrupted request once")
                compare(theatre.world.activeTab, "discover")
                compare(theatre.browser.currentCatalogKey, "fixture")
                compare(theatre.browser.automationFilterSummary, "Genre=history")
                compare(flick.contentY, offset, "Return to the same Discover position")
                tryCompare(tabBar, "activeFocus", true)
            }
        }

        function test_scroll_after_show_wins_over_parked_position() {
            const theatre = mount(theatreComponent, "theatre", "movie")
            const tankoban = mount(tankobanComponent, "tankoban", "manga")
            ready(theatre, "Theatre")
            const flick = theatre.world.pageFlickable
            flick.contentY = 920
            ready(tankoban, "Tankoban")
            shell.currentWorld = "Theatre"
            flick.contentY = 1250
            wait(50)
            compare(flick.contentY, 1250)
        }

        function test_theatre_switch_keeps_last_discover_row_with_continue_present() {
            const theatre = mount(theatreComponent, "theatre", "movie")
            const tankoban = mount(tankobanComponent, "tankoban", "manga")
            ready(theatre, "Theatre")
            theatre.browser.exhausted = true
            const flick = theatre.world.pageFlickable
            const end = flick.contentHeight - flick.height
            flick.contentY = end
            ready(tankoban, "Tankoban")
            ready(theatre, "Theatre")
            tryCompare(flick, "contentY", end, 2000,
                       "A suspended Continue row must not lose the current Discover row")
        }

        function test_tankoban_reading_room_back_keeps_discover_position_and_focus_data() {
            return [
                { tag: "visible-poster", offset: 970, clipped: false, focusTabs: false },
                { tag: "clipped-poster", offset: 1600, clipped: true, focusTabs: false },
                { tag: "new-tab-focus", offset: 1600, clipped: true, focusTabs: true }
            ]
        }

        function test_tankoban_reading_room_back_keeps_discover_position_and_focus(data) {
            const tankoban = mount(tankobanComponent, "tankoban", "manga")
            ready(tankoban, "Tankoban")
            const flick = tankoban.world.pageFlickable
            tankoban.wall.currentIndex = 20
            tankoban.wall.forceActiveFocus(Qt.TabFocusReason)
            tryCompare(tankoban.wall, "activeFocus", true)
            flick.contentY = data.offset
            if (data.clipped) {
                tryVerify(() => {
                    const card = tankoban.wall.currentItem
                    if (!card) return false
                    const center = card.mapToItem(tankoban.wall, card.width / 2, card.height / 2)
                    return center.y < 0 || center.y >= tankoban.wall.height
                }, 2000, "The saved poster's center is outside the retained wall viewport")
            }

            keyClick(Qt.Key_Return)
            tryCompare(shell, "readingRoomTitleId", "21")
            tryCompare(roomBack, "activeFocus", true)
            tryCompare(tankoban.browser, "active", false)
            verify(!tankoban.world.visible)
            if (data.focusTabs)
                shell.readingRoomReturnFocus = tankoban.world.dockedTabBar
            keyClick(Qt.Key_Return)
            tryCompare(shell, "readingRoomTitleId", "")
            tryCompare(tankoban.browser, "active", true)
            tryCompare(tankoban.world, "_discoverReturning", false)
            const expectedFocus = data.focusTabs ? tankoban.world.dockedTabBar : tankoban.wall
            tryCompare(expectedFocus, "activeFocus", true)
            compare(flick.contentY, data.offset, "Reading Room Back returns to the same part of Discover")
            compare(tankoban.wall.currentIndex, 20)
        }

        function test_explicit_tab_change_does_not_restore_old_discover_offset() {
            const theatre = mount(theatreComponent, "theatre", "movie")
            ready(theatre, "Theatre")
            const flick = theatre.world.pageFlickable
            flick.contentY = 920
            theatre.world.dockedTabBar.tabRequested("library")
            tryCompare(theatre.world, "activeTab", "library")
            tryCompare(theatre.browser, "active", false)
            tryVerify(() => flick.contentY < 920, 2000, "The shorter Library has its own valid bounds")
            theatre.world.tabBarSource.tabRequested("discover")
            tryCompare(theatre.browser, "active", true)
            verify(flick.contentY < 920, "Explicit tab changes do not recall a departed scroll position")
        }
    }
}
