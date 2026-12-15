import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl
import "../../qml/ScrollGlideRegistry.js" as Glides

TestCase {
    id: suite
    name: "FocusReachAudit"
    when: windowShown

    // Use the same window-level TV contract as tst_tv_dpad_navigation. Mount the
    // actual worlds, not lookalike controls. Main (including Home and dock) is
    // outside this fixture; those surfaces depend on the native app bootstrap.
    Window {
        id: tv
        width: 1280; height: 720
        visible: true
        property bool televisionMode: true
        property bool androidHost: true
        property bool desktopPresentation: true
        property bool feriaComingSoon: true
        Item { id: wallpaper; anchors.fill: parent }
    }
    QtObject { id: theme; readonly property real margin: 28 } // Theatre overlay context

    Component { id: tankoban; App.TankobanWorld {} }
    Component { id: biblio; App.BiblioWorld {} }
    Component {
        id: theatre
        App.TheatreWorld {
            // As in NavigationContinuity: no profile history services in Quick Test.
            progressRevision: 0
            _contentInitialized: true  // do not prefetch the live catalogue
            continueRows: [{ id: "tt2000", kind: "video", title: "Continue fixture", progress: 0.2 }]
        }
    }
    Component {
        id: universes
        App.UniversesWorld {
            installed: [
                { extensionId: "com.colosseum.universe.onepiece", name: "One Piece", banner: "", logo: "" },
                { extensionId: "com.colosseum.universe.cosmere", name: "Cosmere", banner: "", logo: "" },
                { extensionId: "com.colosseum.universe.dcau", name: "DC Animated Universe", banner: "", logo: "" },
                { extensionId: "com.colosseum.universe.starwars", name: "Star Wars", banner: "", logo: "" }
            ]
        }
    }
    Component {
        id: vinyl
        // VinylShellTabs' boundary: the production browse shell, no native playback runtime.
        Vinyl.VinylHouseShell {
            // Record the real tab control's route request, without tearing down
            // the Home delegates that this default-tab fixture is walking.
            property string requestedTab: ""
            function setTab(tab) { requestedTab = tab }
            worldData: QtObject {
                property var session: null
                property var personalLibrary: null
                property var recommendationService: null
                property bool canEnterVinyl: true
                property bool pickerAnswered: true
                property bool tastePickerOpen: false
                property bool usesRecommendationService: false
                property int savedArtistCount: 0
                property string homeStatus: "ready"
                property string activeTab: "home"
                property string pickerQuery: ""
                property var pickerDraft: []
                property bool artistSearchHasMore: false
                property var lens: ({ kind: "albums" })
                property var albums: [0, 1, 2].map(i => ({ id: "album-" + i,
                    kind: "albums", title: "Fixture album " + i, artist: "Fixture artist", cover: "" }))
                property var heroSlides: [{ kind: "topAlbum", item: albums[0], sideItems: [] }]
                property var v1HomeRows: [{ key: "albums-for-you", title: "Albums for you", items: albums }]
                function selectTab(tab) { activeTab = tab }
                function artwork(cover) { return "" }
                function artistOptions(query) { return [] }
                function row(key, home) { return { key: key, title: "", items: [] } }
                function listItems(key) { return [] }
                function filterOptions(key) { return [] }
                signal listRequested(string key, bool home)
            }
        }
    }

    Component {
        id: shellFixture
        Window {
            id: shellWindow
            property alias shell: host
            property alias world: dummyWorld
            readonly property alias androidHost: host.androidHost
            readonly property alias televisionMode: host.televisionMode
            property bool desktopPresentation: true
            property var worldDefinitions: []
            Item { id: dummy }
            App.WorldPage { id: dummyWorld; visible: false }
            Flickable { id: dummyPage }
            Loader { id: dummyOverlay; active: false }
            App.PhoneShellHost {
                id: host
                window: shellWindow
                worldStack: dummy; topbar: dummy; page: dummyPage; contentCol: dummy
                downloadsLayer: dummyOverlay; extensionsLayer: dummyOverlay
                historyStatsLayer: dummyOverlay; syncCenterLayer: dummyOverlay
                stremioPanel: dummy; accountFlyout: dummy; wall: dummy
                escapeCommand: QtObject {}
            }
        }
    }

    function test_tvShellSwitch() {
        if (Qt.platform.os === "android")
            skip("Desktop developer switch")
        const win = createTemporaryObject(shellFixture, suite)
        verify(win)
        win.shell.launchArguments = ["colosseum.exe"]
        compare(win.shell.televisionMode, false)
        compare(win.shell.androidHost, false)
        compare(win.shell.initializeWindow(null), false)

        win.shell.launchArguments = ["colosseum.exe", "--tv-shell"]
        compare(win.shell.televisionMode, true)
        compare(win.shell.androidHost, true)
        verify(win.shell.initializeWindow(null))
        verify(win.width > win.height)
        compare(win.shell.phonePresentation, false)
        win.shell.attachHostedItem(win.world)
        compare(win.world.androidHost, true)
        compare(win.world.televisionMode, true)

        win.shell.launchArguments = ["colosseum.exe", "qml/Main.qml", "--phone-shell=412x700"]
        compare(win.shell.televisionMode, false)
        compare(win.shell.androidHost, true)
        verify(win.shell.initializeWindow(null))
        compare(win.width, 412)
        compare(win.height, 700)
    }

    function fixtureAdapter(type) {
        // Same offline paging seam as NavigationContinuity, with one short page.
        const items = Array.from({ length: 12 }, (_, i) => ({
            id: type + "-" + (i + 1), type: type, title: "Fixture " + (i + 1), cover: "", raw: {}
        }))
        return {
            types: () => [{ key: type, label: type }],
            catalogs: () => [{ key: "fixture", title: "Fixture", sourceKind: "house" }],
            defaultCatalog: () => "fixture",
            filters: () => [{ group: "Genre", options: [{ key: "history", label: "History" }] }],
            fetchPage: (state, cursor, generation, done) => {
                done(generation, { items: items, nextCursor: null, exhausted: true })
                return null
            }
        }
    }

    function test_audit_data() {
        return [
            { tag: "Tankoban", component: tankoban, type: "manga", tab: "discover" },
            { tag: "Biblio", component: biblio, type: "book", tab: "discover" },
            { tag: "Theatre", component: theatre, type: "movie", tab: "discover" },
            { tag: "Universes", component: universes },
            { tag: "Vinyl", component: vinyl, tab: "home" }
        ]
    }

    function typeName(item) {
        // A few QML items shadow QObject's string conversion.
        try {
            return String(item).split("(")[0].replace(/_QML(TYPE)?_\d+/g, "")
        } catch (error) {
            return "Item"
        }
    }

    function label(item) {
        if (item.objectName)
            return item.objectName
        for (let ancestor = item.parent; ancestor; ancestor = ancestor.parent) {
            if (ancestor.objectName)
                return ancestor.objectName + "/" + typeName(item)
        }
        return typeName(item)
    }

    function group(item, world) {
        for (let node = item; node && node !== world; node = node.parent) {
            if (node === world.shellTopBar)
                return "TopBar"
            const type = typeName(node)
            if (/^(FeaturedCarousel|ContinueRow|WorldTabBar|TheatreTabBar|DiscoverBrowser|VinylHero|VinylShelf|VinylCrate|VinylSpin|UniversesSection)$/.test(type))
                return world.medium === "Vinyl" && type === "FeaturedCarousel" ? "VinylHero" : type
            if (node.objectName === "universesLedgerSurface")
                return "UniversesLedger"
        }
        return "WorldPage"
    }

    function snapCarouselMotion(world) {
        // SwipeView's Basic-style ListView animates to the selected slide even
        // after focus changes. Measure the settled geometry, not a frame in flight.
        const pending = [world]
        for (let i = 0; i < pending.length; ++i) {
            const node = pending[i]
            if (node.keyboardReturnOwner === true && node.contentItem?.highlightMoveDuration !== undefined)
                node.contentItem.highlightMoveDuration = 0
            for (const child of node.children || [])
                pending.push(child)
        }
    }

    function coordinate(world) {
        const c = world.keyboardSectionCoordinator
        return { owner: c.sourceOwner, index: c.sourceIndex, identity: c.sourceIdentity, offset: c.sourceOffset }
    }

    function stop(world, nav) {
        const focus = tv.activeFocusItem
        verify(focus && world._inside(focus, world), "Arrow focus must stay in the mounted world")
        const semantic = nav.activeItem()
        // List/Grid and tab owners can move the visible highlight without changing
        // Window.activeFocusItem. Expand each index once, not just the owner item.
        let indexOwner = null
        let indexProperty = ""
        for (let node = focus; node && node !== world; node = node.parent) {
            if (node.keyboardIndex !== undefined || node.currentIndex !== undefined) {
                indexOwner = node
                indexProperty = node.keyboardIndex !== undefined ? "keyboardIndex" : "currentIndex"
                break
            }
        }
        const index = indexOwner ? indexOwner[indexProperty] : -1
        const rails = []
        for (let node = semantic; node && node !== world; node = node.parent) {
            // Restore house rail offsets, not the internally animated viewport of
            // a SwipeView or Discover's bound page-flow GridView.
            if (node.keyboardReturnOwner === true && node.contentX !== undefined)
                rails.push({ item: node, x: node.contentX })
        }
        const shown = (focus instanceof GridView && focus.currentItem) || semantic || focus
        return { focus: focus, semantic: semantic, indexOwner: indexOwner, indexProperty: indexProperty, index: index,
            label: label(shown) + (indexProperty && shown === focus ? "[" + index + "]" : ""),
            group: group(shown, world), pageY: world.pageFlickable.contentY,
            rails: rails, returnPoint: coordinate(world) }
    }

    function sameStop(a, b) {
        return a.focus === b.focus && a.index === b.index
    }

    function settle() {
        // Same operation the navigator performs before the next directional key.
        // Drain already-requested keyboard glides, rather than sleeping through them.
        wait(0)
        Glides.settleKeyboardGlides()
        const focused = tv.activeFocusItem
        if (focused instanceof GridView)
            focused.forceLayout()
        wait(0)
    }

    function restore(world, from) {
        // Restore the arrival viewport first (e.g. a docked tab only exists there).
        world.pageFlickable.contentY = from.pageY
        verify(from.focus && from.focus.visible && from.focus.enabled,
               "Cannot restore " + (from.focus ? label(from.focus) : "destroyed focus item"))
        if (from.indexOwner && from.indexOwner[from.indexProperty] !== from.index)
            from.indexOwner[from.indexProperty] = from.index
        from.focus.forceActiveFocus(Qt.OtherFocusReason)
        Glides.settleKeyboardGlides()
        for (const rail of from.rails)
            rail.item.contentX = rail.x
        world.pageFlickable.contentY = from.pageY
        const c = from.returnPoint
        if (c.owner)
            world.keyboardSectionCoordinator.remember(c.owner, c.index, c.identity, c.offset)
        else
            world.keyboardSectionCoordinator.clear()
        tryCompare(tv, "activeFocusItem", from.focus)
        if (from.indexOwner)
            tryCompare(from.indexOwner, from.indexProperty, from.index)
    }

    function test_audit(data) {
        const world = createTemporaryObject(data.component, tv.contentItem, {
            width: tv.width, height: tv.height, backdrop: wallpaper, androidHost: true,
            topBarObjectName: "auditTopBar", lifecycleActive: !data.type
        })
        verify(world)
        compare(world.televisionMode, true)
        if (data.type) {
            const browser = findChild(world, data.tag.toLowerCase() + "DiscoverBrowser")
            verify(browser)
            browser.adapter = fixtureAdapter(data.type)
            world.lifecycleActive = true
            tryVerify(() => !browser.loading && browser.items.length === 12)
        }
        const nav = world.children.find(item => item.root === world && typeof item.focusableItems === "function")
        verify(nav, "Use the WorldPage's own navigator")
        snapCarouselMotion(world)
        tv.requestActivate()
        settle()
        verify(world.focusEntry())
        settle()
        const entry = stop(world, nav)
        const candidates = nav.focusableItems().map(item => ({ item: item,
            label: label(item), group: group(item, world) }))
        verify(candidates.length > 0, "Navigator focusable set must not be empty")

        const tabProperty = data.tag === "Vinyl" ? "currentTab" : "activeTab"
        if (data.tab)
            compare(world[tabProperty], data.tab)
        const reached = [entry]
        let noMove = 0
        let presses = 0
        const arrows = [[Qt.Key_Up, "Up"], [Qt.Key_Down, "Down"],
                        [Qt.Key_Left, "Left"], [Qt.Key_Right, "Right"]]
        const prefix = "FOCUS_AUDIT " + data.tag + " "
        for (let head = 0; head < reached.length; ++head) {
            const from = reached[head]
            for (const arrow of arrows) {
                verify(++presses <= 400, "BFS exceeded 400 arrow presses")
                restore(world, from)
                keyClick(arrow[0], Qt.NoModifier, 0)
                settle()
                const route = data.tag === "Vinyl" ? world.requestedTab : world[tabProperty]
                if (data.tab && route && route !== data.tab) {
                    console.log(prefix + "tab-exit " + from.group + " | " + from.label + " " + arrow[1] + " -> " + route)
                    if (data.tag === "Vinyl") {
                        world.requestedTab = ""
                        world.tabBarSource.syncKeyboardIndex()
                        world.dockedTabBar.syncKeyboardIndex()
                    } else {
                        world.activeTab = data.tab
                    }
                    settle()
                    continue
                }
                const to = stop(world, nav)
                if (sameStop(from, to)) {
                    ++noMove
                    console.log(prefix + "no-move " + from.group + " | " + from.label + " " + arrow[1])
                } else if (!reached.some(item => sameStop(item, to))) {
                    reached.push(to)
                }
            }
        }
        let reachedCandidates = 0
        for (const entry of candidates) {
            if (entry.item && reached.some(stop => entry.item === stop.focus || entry.item === stop.semantic))
                ++reachedCandidates
            else
                console.log(prefix + "unreachable " + entry.group + " | " + entry.label)
        }
        const unreachable = candidates.length - reachedCandidates
        const summary = { focusable: candidates.length, reached: reachedCandidates, unreachable: unreachable, noMove: noMove }
        compare(presses, reached.length * arrows.length, "BFS expanded every reached stop")
        compare(summary.reached + summary.unreachable, summary.focusable)
        verify(summary.unreachable >= 0 && summary.noMove >= 0 && summary.noMove <= presses)
        console.log("FOCUS_AUDIT_SUMMARY " + data.tag + " focusable=" + summary.focusable
            + " reached=" + summary.reached + " unreachable=" + summary.unreachable + " noMove=" + summary.noMove)
    }
}
