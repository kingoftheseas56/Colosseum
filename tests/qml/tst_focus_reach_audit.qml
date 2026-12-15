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

    // Use the same window-level TV contract as tst_tv_dpad_navigation.
    // Mount production world components and Main's inline Home content.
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
    readonly property var installedUniverses: [
        { extensionId: "com.colosseum.universe.onepiece", name: "One Piece", banner: "", logo: "" },
        { extensionId: "com.colosseum.universe.cosmere", name: "Cosmere", banner: "", logo: "" },
        { extensionId: "com.colosseum.universe.dcau", name: "DC Animated Universe", banner: "", logo: "" },
        { extensionId: "com.colosseum.universe.starwars", name: "Star Wars", banner: "", logo: "" }
    ]
    QtObject {
        id: fixtureProgress // Same offline HomeContinueRail projection as UsefulLaunch.
        property int revision: 0
        property int homeContinueSnapshotRevision: 0
        property var homeContinueRows: [{ id: "home-a", kind: "book", title: "Home Continue fixture" },
                                        { id: "home-b", kind: "video", title: "Home Continue fixture 2" }]
        signal changed()
        signal homeContinueChanged()
        function requestHomeContinue() {}
    }

    function mountHome() {
        // Like the dock-boundary TV case, take the QML straight from Main so the
        // fixture cannot silently diverge from the real Home layout and key handlers.
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        request.send()
        if (!request.responseText && /qmltestrunner(?:\.exe)?$/i.test(Qt.application.arguments[0]))
            skip("Home source seam needs QML_XHR_ALLOW_FILE_READ=1 with stock qmltestrunner")
        const source = request.responseText
        function extract(pattern) {
            const block = source.match(pattern)
            verify(block, "Cannot extract Main Home block: " + pattern)
            return block[0]
        }
        const top = extract(/^    TopBar \{\r?\n        onAccountClicked:[\s\S]*?^    \}/m)
        const topNav = extract(/^    KeyboardSpatialNavigator \{\r?\n        id: homeTopSpatialNav\b[\s\S]*?^    \}/m)
        const continueRail = extract(/^    Component \{\r?\n        id: homeContinueRailComponent\b[\s\S]*?^    \}/m)
        const page = extract(/^    Flickable \{\r?\n        id: page\b[\s\S]*?^    \}/m)
            .replace("progressOwner: typeof Progress !== \"undefined\" ? Progress : null", "progressOwner: fixtureProgress")
            .replace("mangaBooks: Catalog.topManga", "mangaBooks: []")
            .replace("comicsBooks: Catalog.topComics", "comicsBooks: []")
            .replace('visible: typeof FeedbackRequests !== "undefined"', 'visible: true')
        return Qt.createQmlObject([
            'import QtQuick', 'import QtQuick.Controls', 'import "../../qml"',
            'Item { id: win; anchors.fill: parent',
            'readonly property Item dockScene: win; readonly property Item wall: wallpaper',
            'readonly property alias pageFlickable: page; readonly property alias shellTopBar: topbar',
            'readonly property alias pageGlide: homeGlide',
            'readonly property alias pageNav: homePageSpatialNav; readonly property alias topNav: homeTopSpatialNav',
            'readonly property alias widgets: homeWidgetCarousel; readonly property alias hall: homeUniverses',
            'readonly property alias continueLoader: homeContinueRailLoader',
            'readonly property bool televisionMode: true; readonly property bool androidHost: true',
            'readonly property bool reducedMotion: true; readonly property alias narrowPortrait: presentationPolicy.narrowPortrait',
            'readonly property bool immersiveSurfaceOpen: false; readonly property bool androidUniverseDetailReady: false',
            'readonly property bool desktopPickerUtilities: false; readonly property bool pickerDlnaAvailable: false',
            'readonly property bool startupRoutesResolved: true; readonly property bool homeWidgetForeground: true',
            'readonly property bool vinylEnabled: false; readonly property bool active: true',
            'property bool homeWidgetsRetained: false; property int homeTopCalls: 0',
            'readonly property real layoutWidth: width; readonly property real layoutHeight: height',
            'readonly property real wideWorldNavigationLeftInset: 0; readonly property real browseBottomInset: 56',
            'readonly property real headerOuterMargin: presentationPolicy.headerMargin; readonly property real outerPageMargin: theme.margin',
            'readonly property var installedUniverses: suite.installedUniverses',
            'AdaptiveLayout { id: presentationPolicy; viewportWidth: win.width; viewportHeight: win.height;',
            '    androidHost: win.androidHost; bottomInset: win.browseBottomInset }',
            'readonly property var worldStack: ({current: ""}); readonly property var boot: ({visible: false})',
            'readonly property var universeLayer: ({active: false}); readonly property var universeOpening: ({active: false, failed: false})',
            'readonly property var feriaLayer: ({open: false}); readonly property var collectionsPanel: ({showing: false})',
            'readonly property var syncCenterLayer: ({active: false})',
            'function _inside(item, boundary) { return page.isInsidePage(item, boundary) }',
            'function focusTvDock() { return false }', // the native shell/dock is outside the audit surface
            'function vinylContinueOpenState(entry, resume) { return "" }',
            'function guardNamedCollectionsNavigation(callback) { ++homeTopCalls; return false }',
            extract(/^    function goHomeTop\(\) \{[\s\S]*?^    \}/m),
            extract(/^    function focusHomePrimary\(\) \{[\s\S]*?^    \}/m),
            top, topNav, continueRail, page, '}'
        ].join('\n'), tv.contentItem, Qt.resolvedUrl("HomeAuditFixture.qml"))
    }

    Component { id: tankoban; App.TankobanWorld {} }
    // This audit has always measured Discover, even when Biblio opens Books by default.
    Component { id: biblio; App.BiblioWorld { activeTab: "discover" } }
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
        App.UniversesWorld { installed: suite.installedUniverses }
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

    function test_universesEmbeddedRoute() {
        const home = mountHome()
        verify(home)
        try {
            tv.requestActivate()
            settle()
            const hall = home.hall
            hall.showUniverses() // Main.openWorld("Universes") enters the Hall embedded in Home.
            const tabs = hall.keyboardTabs
            tryVerify(() => tabs.activeFocus)
            function press(key) {
                keyClick(key, Qt.NoModifier, 0)
                settle()
            }
            press(Qt.Key_Up)
            compare(tv.activeFocusItem.objectName, "modePillFocus_Tankoban") // Home has no Universes pill
            press(Qt.Key_Down)
            verify(tabs.activeFocus)
            compare(tabs.keyboardIndex, 0)
            press(Qt.Key_Down)
            compare(tv.activeFocusItem.objectName, "universesSearch")
            press(Qt.Key_Up)
            verify(tabs.activeFocus, "Up from the Hall's first section returns to the Universes tab")
            press(Qt.Key_Down)
            press(Qt.Key_Down)
            const ledger = findChild(hall, "universesLedger")
            verify(ledger.activeFocus)
            press(Qt.Key_Down)
            const name = ledger.keyboardIdentityForIndex(ledger.currentIndex)
            verify(ledger.currentIndex > 0 && name.length > 0)
            press(Qt.Key_Back)
            verify(tabs.activeFocus)
            compare(home.homeTopCalls, 0)
            press(Qt.Key_Right)
            compare(hall.currentTab, "tributes")
            verify(tabs.activeFocus)
            press(Qt.Key_Down)
            const carousel = findChild(hall, "universesTributeCarousel")
            verify(carousel.activeFocus)
            press(Qt.Key_Up)
            verify(tabs.activeFocus, "Up from the first Tribute section returns to the tab strip")
            press(Qt.Key_Left)
            compare(hall.currentTab, "universes")
            verify(tabs.activeFocus)
            ledger.currentIndex = 0
            press(Qt.Key_Down)
            verify(ledger.activeFocus)
            compare(ledger.keyboardIdentityForIndex(ledger.currentIndex), name)
            press(Qt.Key_Back)
            verify(tabs.activeFocus)
            press(Qt.Key_Back)
            compare(home.homeTopCalls, 1)
            compare(tv.activeFocusItem.objectName, "modePillFocus_Tankoban")
        } finally {
            home.pageGlide.flick = null
            home.destroy()
        }
    }

    function test_audit_data() {
        return [
            { tag: "Home" },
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
            if (/^(FeaturedCarousel|ContinueRow|WorldTabBar|TheatreTabBar|DiscoverBrowser|VinylHero|VinylShelf|VinylCrate|VinylSpin|UniversesSection|HomeWidgetCarousel|HomeContinueRail|HomeFeedbackActions)$/.test(type))
                return world.medium === "Vinyl" && type === "FeaturedCarousel" ? "VinylHero" : type
            if (node.objectName === "universesLedgerSurface")
                return "UniversesLedger"
        }
        return world.pageNav ? "Home" : "WorldPage"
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
        return c ? { owner: c.sourceOwner, index: c.sourceIndex, identity: c.sourceIdentity, offset: c.sourceOffset } : null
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
        const shown = (focus instanceof GridView && focus.currentItem)
            || (focus.focusEnabled === true ? focus : (semantic || focus))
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
        if (c) {
            if (c.owner)
                world.keyboardSectionCoordinator.remember(c.owner, c.index, c.identity, c.offset)
            else
                world.keyboardSectionCoordinator.clear()
        }
        tryCompare(tv, "activeFocusItem", from.focus)
        if (from.indexOwner)
            tryCompare(from.indexOwner, from.indexProperty, from.index)
    }

    function candidateStop(item) {
        // Spatial navigation uses the non-focusable faces of managed Continue
        // tiles for geometry. They land on one selected tile, not separate stops.
        if (item.focusEnabled === false) {
            for (let node = item.parent; node; node = node.parent) {
                if (node.effectiveCollectionManaged === true)
                    return node
            }
        }
        return item
    }

    function test_audit(data) {
        const isHome = data.tag === "Home"
        const world = isHome ? mountHome() : createTemporaryObject(data.component, tv.contentItem, {
            width: tv.width, height: tv.height, backdrop: wallpaper, androidHost: true,
            topBarObjectName: "auditTopBar", lifecycleActive: !data.type
        })
        verify(world)
        try {
            audit(data, world, isHome)
        } finally {
            if (isHome) {
                // Detach while the dynamic source context is still alive; the
                // shared glide registry also serves the following world cases.
                world.pageGlide.flick = null
                world.destroy()
            }
        }
    }

    function audit(data, world, isHome) {
        compare(world.televisionMode, true)
        if (isHome) {
            tryCompare(world.widgets, "sceneReady", true)
            tryVerify(() => world.continueLoader.item !== null)
        }
        if (data.tag === "Tankoban") {
            // A tab-exit still exercises the actual tab bar and route, but the
            // offline Discover walk does not mount the deferred Manga/Comics pages.
            const browseLoader = findChild(world, "tankobanBrowseLoader")
            verify(browseLoader)
            browseLoader.active = false
        }
        if (data.type) {
            const browser = findChild(world, data.tag.toLowerCase() + "DiscoverBrowser")
            verify(browser)
            browser.adapter = fixtureAdapter(data.type)
            world.lifecycleActive = true
            tryVerify(() => !browser.loading && browser.items.length === 12)
        }
        const nav = isHome ? world.pageNav
            : world.children.find(item => item.root === world && typeof item.focusableItems === "function")
        verify(nav, "Use the WorldPage's own navigator")
        snapCarouselMotion(world)
        tv.requestActivate()
        settle()
        verify(isHome ? world.focusHomePrimary() : world.focusEntry())
        settle()
        const activeNav = () => isHome && world._inside(tv.activeFocusItem, world.shellTopBar) ? world.topNav : nav
        const entry = stop(world, activeNav())
        const snapshot = isHome ? nav.focusableItems().concat(world.topNav.focusableItems()) : nav.focusableItems()
        const items = [...new Set(snapshot.map(candidateStop))]
        const candidates = items.map(item => ({ item: item, label: label(item), group: group(item, world) }))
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
                // Record synchronous exits before yielding to a different tab's
                // deferred loaders; their content is not part of this snapshot.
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
                if (isHome && world.hall.currentTab !== "universes") {
                    console.log(prefix + "tab-exit " + from.group + " | " + from.label + " " + arrow[1]
                        + " -> " + world.hall.currentTab)
                    world.hall.currentTab = "universes"
                    settle()
                    continue
                }
                if (isHome && world.widgets.currentIndex !== 0) {
                    console.log(prefix + "widget-exit " + from.group + " | " + from.label + " " + arrow[1]
                        + " -> " + world.widgets.currentIndex)
                    world.widgets.currentIndex = 0
                    tryCompare(world.widgets, "sceneReady", true)
                    continue
                }
                settle()
                const to = stop(world, activeNav())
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
        console.log("FOCUS_AUDIT_SUMMARY " + data.tag + " focusable=" + summary.focusable
            + " reached=" + summary.reached + " unreachable=" + summary.unreachable + " noMove=" + summary.noMove)
        compare(summary.unreachable, 0, data.tag + ": all snapshot stops must be reachable")
        if (isHome) {
            for (const section of ["TopBar", "HomeWidgetCarousel", "HomeContinueRail", "UniversesLedger", "HomeFeedbackActions"])
                verify(reached.some(stop => stop.group === section), "Home walk must enter " + section)
        }
    }
}
