import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/ScrollGlideRegistry.js" as Glides
import "../../qml/SystemFocusContainment.js" as FocusContainment
import "../../qml/ExtensionsStoreApi.js" as StoreApi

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
        property var tvReaderLayerFocus: null
        property Item tvDockOccluder: null
        property real tvDockBottomInset: tvDockOccluder ? 84 : 0
        Item { id: wallpaper; anchors.fill: parent }
    }
    readonly property var win: tv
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
            'readonly property alias widgets: homeWidgetCarousel; readonly property alias map: homeWorldMap; readonly property alias hall: homeUniverses',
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

    Component {
        id: dockFootprint
        Item { y: parent.height - 80; width: parent.width / 2; height: 64 }
    }

    function test_homeSearchClearsDock() {
        const home = mountHome()
        verify(home)
        try {
            tv.tvDockOccluder = createTemporaryObject(dockFootprint, tv.contentItem)
            tv.requestActivate()
            tryCompare(home.widgets, "sceneReady", true)
            home.hall.showUniverses()
            settle()
            const flick = home.pageFlickable
            const field = findChild(home.hall, "universesSearch")
            const dock = tv.tvDockOccluder
            const row = field.mapToItem(flick.contentItem, 0, 0)
            const dockTop = dock.mapToItem(flick, 0, 0).y
            flick.contentY = row.y + field.height / 2 - dockTop
            verify(field.mapToItem(dock, 0, field.height).y > 0, "Start under the dock")
            verify(field.mapToItem(dock, 0, 0).x < dock.width)
            field.forceActiveFocus(Qt.TabFocusReason)
            tryVerify(() => field.mapToItem(dock, 0, field.height).y <= 0)
        } finally {
            tv.tvDockOccluder = null
            home.pageGlide.flick = null
            home.destroy()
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
            const firstRoom = findChild(hall, "tributeRoom_0")
            verify(firstRoom.activeFocus)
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
            { tag: "Vinyl", component: vinylVault.worldComponent, tab: "home" }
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
        if (!item) return "<no focus>"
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
            if (/^(FeaturedCarousel|ContinueRow|WorldTabBar|TheatreTabBar|DiscoverBrowser|VinylHero|VinylShelf|VinylCrate|VinylSpin|UniversesSection|DockWorldMap|HomeWidgetCarousel|HomeContinueRail|HomeFeedbackActions)$/.test(type))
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
        verify(focus && FocusContainment.isWithin(focus, world), "Arrow focus must stay in the mounted surface")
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
            else if (!world.pageFlickable && node instanceof Flickable)
                rails.push({ item: node, x: node.contentX, y: node.contentY })
        }
        const shown = (focus instanceof GridView && focus.currentItem)
            || (focus.focusEnabled === true ? focus : (semantic || focus))
        return { focus: focus, semantic: semantic, indexOwner: indexOwner, indexProperty: indexProperty, index: index,
            label: label(shown) + (indexProperty && shown === focus ? "[" + index + "]" : ""),
            group: group(shown, world), pageY: world.pageFlickable?.contentY,
            rails: rails, returnPoint: coordinate(world) }
    }

    function sameStop(a, b) {
        return a.focus === b.focus && a.index === b.index
    }

    property var parkOwner: null
    function settle() {
        // Same operation the navigator performs before the next directional key.
        // Drain already-requested keyboard glides, rather than sleeping through them.
        wait(0)
        Glides.settleKeyboardGlides()
        const focused = tv.activeFocusItem
        if (focused instanceof GridView)
            focused.forceLayout()
        settleKeyboardPark()
        wait(0)
    }

    function settleKeyboardPark() {
        if (!parkOwner) return
        // Like the shared glide registry, complete an already-requested motion
        // before recording/restoring its viewport. Do not sample a mid-frame map.
        parkOwner.settleKeyboardPark()
        tryCompare(parkOwner, "keyboardParkActive", false)
    }

    function restore(world, from) {
        // Restore the arrival viewport first (e.g. a docked tab only exists there).
        if (world.pageFlickable) world.pageFlickable.contentY = from.pageY
        else for (const rail of from.rails) { rail.item.contentX = rail.x; rail.item.contentY = rail.y }
        verify(from.focus && from.focus.visible && from.focus.enabled,
               "Cannot restore " + (from.focus ? label(from.focus) : "destroyed focus item"))
        if (from.indexOwner && from.indexOwner[from.indexProperty] !== from.index)
            from.indexOwner[from.indexProperty] = from.index
        from.focus.forceActiveFocus(Qt.OtherFocusReason)
        Glides.settleKeyboardGlides()
        settleKeyboardPark()
        for (const rail of from.rails) {
            rail.item.contentX = rail.x
            if (rail.y !== undefined) rail.item.contentY = rail.y
        }
        if (world.pageFlickable) world.pageFlickable.contentY = from.pageY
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

    function test_titleJourney_data() {
        return [
            { tag: "MangaSeries", action: "series", entry: "mangaChapterContinueKeyboardAction", list: "mangaChapterRow_" },
            { tag: "TankobanSeriesView", action: "series", entry: "tankobanChapterContinueKeyboardAction", list: "mangaChapterRow_" },
            { tag: "MangaSeries-volumes", file: "MangaSeries", action: "series", volumeMode: true,
                entry: "tankobanVolumePrimary", list: "volumeFlow" },
            { tag: "TankobanSeriesView-volumes", file: "TankobanSeriesView", action: "series", volumeMode: true,
                entry: "tankobanVolumePrimary", list: "volumeFlow" },
            { tag: "ComicSeriesPage", action: "comicSeries", entry: "mangaChapterContinueKeyboardAction", list: "mangaChapterRow_" },
            { tag: "ComicSeries", action: "western", entry: "mangaChapterContinueKeyboardAction", list: "mangaChapterRow_" },
            { tag: "BiblioBook", action: "book", entry: "biblioPrimaryRead", list: "seriesVolume_" },
            { tag: "AudiobookBookPage", file: "audiobook/AudiobookBookPage", action: "audiobook",
                entry: "audiobookPrimaryAction", list: "audiobookSeries_" },
            { tag: "TheatreSeries", action: "theatreSeries", entry: "theatreWatchAction", list: "theatreEpisodeVirtualSpace" },
            { tag: "TheatreSeriesView", action: "theatreSeries", entry: "theatreWatchAction", list: "theatreEpisodeVirtualSpace" },
            { tag: "TheatreSeries-movie", file: "TheatreSeries", action: "theatreSeries", movie: true,
                entry: "theatreWatchAction" },
            { tag: "TheatreSeriesView-movie", file: "TheatreSeriesView", action: "theatreSeries", movie: true,
                entry: "theatreWatchAction" }
        ]
    }

    function mountTitleRoute(data) {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        request.send()
        const helper = request.responseText.match(/^    QtObject \{\r?\n        id: shellLayerFocus\b[\s\S]*?^    \}/m)
        verify(helper, "Read Main's exact title entry and opener-restore helper")
        return Qt.createQmlObject([
            'import QtQuick', 'import "../../qml"',
            'import "../../qml/SystemFocusContainment.js" as FocusContainment',
            'import "../../qml/ShellBackPolicy.js" as ShellBackPolicy',
            'Item { id: win; anchors.fill: parent',
            'property bool televisionMode: tv.televisionMode; property Item shellActivationItem: null',
            'property Item activeFocusItem: tv.activeFocusItem; property Item contentItem: tv.contentItem',
            'property bool namedCollectionsRouteBypass: false',
            'property alias card: card; property alias titleLayer: layer; property Item titlePage: null; property string openedAction: "' + data.action + '"',
            'function focusReopenedSurface(reason) {}',
            helper[0],
            'CataloguePosterGrid { id: card; width: 620; height: 400; items: [{title: "First"}, {title: "Title fixture"}];',
            data.action === 'audiobook'
                ? '    onItemRequested: audioWorld.audiobookRequested({workId: "a1"}) }'
                : '    onItemRequested: { shellLayerFocus.remember(layer); suite.openTitleFixture(win) } }',
            'Item { id: layer; anchors.fill: parent }',
            data.action === 'audiobook' ? [
                'QtObject { id: audioWorld; signal audiobookRequested(var item);',
                '    signal audiobookGenreRequested(string genre); signal audiobookShelfRequested(string key) }',
                'AudiobookFlow { id: flow; anchors.fill: parent; shellFocus: shellLayerFocus;',
                '    world: audioWorld; catalog: suite.audioCatalogue;',
                '    onCurrentPageChanged: win.titlePage = currentPage }'
            ].join('\n') : '',
            'function enter() { shellLayerFocus.enter(titlePage) }',
            'Shortcut { sequence: "Back"; enabled: !!win.titlePage; onActivated: {',
            '    const state = {}; state[win.openedAction + "Active"] = true;',
            '    if (ShellBackPolicy.actionFor(state) !== win.openedAction) return;',
            data.action === 'audiobook' ? '    flow.back(); } }'
                : '    win.titlePage.visible = false; shellLayerFocus.restore(layer); } }',
            '}'
        ].join('\n'), tv.contentItem, Qt.resolvedUrl('TitleRouteFixture.qml'))
    }

    property var titleFixtureData
    property var titleComponent
    property alias audioCatalogue: audioCatalogue
    QtObject {
        id: audioCatalogue
        property int revision: 0
        function work(id) {
            return { id: id, title: "Audiobook " + id, series: [{ id: "fixture", name: "Audiobook series" }] }
        }
        function series(id) {
            return { works: [1, 2, 3].map(i => ({ id: "a" + i, title: "Audiobook " + i, number: i })) }
        }
    }
    property var titles: ["Volume one", "Volume two", "Volume three"].map((title, i) => ({id: "book-" + i, title: title}))
    QtObject {
        id: mangaProgress
        property int revision: 0
        function get(kind, id) { return kind === "manga" ? { resume: { chapterId: "fixture-1" } } : {} }
    }
    QtObject {
        id: mangaDownloads
        function statusOf(id) { return { state: "done" } }
        function localPages(id) { return [] }
        function fetchThumb(series, id) {}
    }
    QtObject {
        id: mangaVolumeCatalog
        function ready() { return true }
        function seriesInfo(id) { return { volumeCount: 3 } }
    }
    QtObject {
        id: mangaVolumes
        function volumesForSeries(id) {
            return [1, 2, 3].map(i => ({ id: "volume-" + i, number: i, title: "Volume " + i, state: "ready" }))
        }
    }
    function openTitleFixture(route) {
        const data = titleFixtureData
        const props = { width: tv.width, height: tv.height, backdrop: wallpaper }
        if (data.action !== "book") props.loading = true
        const page = titleComponent.createObject(route.titleLayer, props)
        verify(page, titleComponent.errorString())
        route.titlePage = page
        route.enter()
        // Deliver offline payloads after opening so the asynchronous entry is exercised.
        Qt.callLater(() => seedTitleFixture(page, data))
    }

    function seedTitleFixture(page, data) {
        if (data.action === "series") {
            if (data.volumeMode) page.tankobanVolumesRef = mangaVolumes
            page.seriesId = "mal:42"
            page.chapterMode = !data.volumeMode
            if (data.volumeMode) {
                page.tankobanCatalogRef = mangaVolumeCatalog
                page.resolvedMalId = 42
            } else {
                page.progressRef = mangaProgress
                page.downloadsRef = mangaDownloads
                page.chaptersModel = [1, 2, 3].map(i => ({id: "fixture-" + i, name: "Chapter " + i, number: i}))
            }
        } else if (data.action === "book") {
            page.book = { id: titles[0].id, title: titles[0].title, seriesContext: { name: "Fixture series", volumes: titles } }
            page.localPath = "/fixture/book.epub"
        } else if (data.action === "theatreSeries") {
            page.title = data.movie ? "Fixture movie" : "Fixture show"
            page.mediaType = data.movie ? "movie" : "series"
            if (!data.movie) {
                const episodes = []
                for (const season of [1, 2]) for (const i of [1, 2, 3])
                    episodes.push({id: "tt5000:" + season + ":" + i, title: "Episode " + i,
                        sourceSeason: season, sourceEpisode: i, season: season, episode: i})
                page.animeOrder = { defaultOrder: "seasons", episodes: episodes }
                page.seasons = [1, 2]
                page.activeSeason = 1
            }
        } else if (data.action === "comicSeries") {
            page.gcTag = "fixture"
            const catalogue = findChild(page, "comicIssueCatalogue")
            page.locgId = "fixture"
            catalogue.stateText = "fixture"
            catalogue.issues = [{id: "a", title: "Issue #1"}, {id: "b", title: "Issue #2"}]
        } else {
            page.bakedReleases = [{id: "a", name: "Issue 1"}, {id: "b", name: "Issue 2"}]
        }
        if (data.action !== "book") page.loading = false
    }

    function test_titleJourney(data) {
        titleFixtureData = data
        titleComponent = Qt.createComponent(Qt.resolvedUrl("../../qml/" + (data.file || data.tag) + ".qml"))
        compare(titleComponent.status, Component.Ready, titleComponent.errorString())
        const route = mountTitleRoute(data)
        try {
            tv.requestActivate()
            settle()
            route.card.currentIndex = 1
            route.card.forceActiveFocus()
            tryCompare(tv, "activeFocusItem", route.card.currentItem)
            const opener = tv.activeFocusItem
            keyClick(Qt.Key_Select)
            tryVerify(() => route.titlePage)
            const world = route.titlePage
            const nav = world.children.find(item => item.root === world && typeof item.focusableItems === "function")
            verify(nav)
            tryVerify(() => tv.activeFocusItem?.visible && (tv.activeFocusItem.objectName === data.entry
                      || (data.entry === "backAction" && tv.activeFocusItem.accessibleName === "Back")),
                      1300, "Title entry: expected " + data.entry + ", got " + label(tv.activeFocusItem))
            const episodes = findChild(world, "theatreEpisodeVirtualSpace")
            const initialEpisode = episodes?.currentIndex
            auditTitle(data, world, nav)
            if (episodes) episodes.currentIndex = initialEpisode
            if (data.movie) {
                keyClick(Qt.Key_Select)
                verify(world.requestEscape(), "movie Watch opens nested Sources")
                keyClick(Qt.Key_Back)
                tryCompare(tv, "activeFocusItem", opener)
                compare(route.card.currentIndex, 1)
                compare(world.visible, false)
                return
            }
            let focused = tv.activeFocusItem
            const volumeFlow = data.volumeMode ? findChild(world, data.list) : null
            const inList = () => volumeFlow ? volumeFlow.activeFocus : focused.objectName.startsWith(data.list)
            for (let i = 0; i < 8 && !inList(); ++i) {
                keyClick(Qt.Key_Down)
                settle()
                focused = tv.activeFocusItem
                if (data.tag === "TankobanSeriesView" && focused.objectName.startsWith("mangaChapterDownload_fixture-")) {
                    keyClick(Qt.Key_Left)
                    settle()
                    focused = tv.activeFocusItem
                }
            }
            verify(inList(), "Down must reach " + data.list + ", got " + label(focused))
            if (data.action === "audiobook" || data.action === "book") {
                keyClick(Qt.Key_Right)
                settle()
                verify(tv.activeFocusItem !== focused)
                focused = tv.activeFocusItem
                verify(inList(), "Right must stay in the series shelf")
            }
            if (volumeFlow) {
                const before = volumeFlow.currentIndex
                const step = before + 1 < volumeFlow.count ? 1 : -1
                keyClick(step > 0 ? Qt.Key_Right : Qt.Key_Left)
                tryCompare(volumeFlow, "currentIndex", before + step)
            }
            if (data.action === "theatreSeries") {
                keyClick(Qt.Key_Down)
                compare(focused.currentIndex, 1)
                const episodeId = world.episodes[1].id
                keyClick(Qt.Key_Select)
                tryVerify(() => world.sheetEpisode?.id === episodeId)
                verify(world.requestEscape(), "close nested Sources before returning to the card")
            } else {
                const signal = createTemporaryObject(titleActivationSpy, suite, {
                    target: data.action === "book" || data.action === "audiobook" ? world
                        : data.volumeMode ? findChild(world, "readingRoomLibrary") : focused,
                    signalName: { book: "volumeRequested", audiobook: "seriesBookRequested" }[data.action]
                        || (data.volumeMode ? "readVolumeRequested" : "triggered")
                })
                verify(signal.valid)
                const selected = focused.objectName.slice(data.list.length)
                keyClick(Qt.Key_Select)
                tryCompare(signal, "count", 1)
                if (data.action === "audiobook") compare(world.workId, selected)
                if (data.action === "book") compare(signal.signalArguments[0][0].id, titles[Number(selected)].id)
                if (data.action === "series") {
                    if (volumeFlow) compare(world.openChapterId, "volume-" + (volumeFlow.currentIndex + 1))
                    else verify(world.openChapterId.startsWith("fixture-"))
                    // The native-reader lifecycle is a separate suite. Return to
                    // the visible title before exercising its shell Back here.
                    world.openChapterId = ""
                    focused.forceActiveFocus()
                }
            }
            keyClick(Qt.Key_Back)
            tryCompare(tv, "activeFocusItem", opener)
            compare(route.card.currentIndex, 1)
            if (data.action === "audiobook") compare(route.titlePage, null)
            else compare(world.visible, false)
        } finally { route.destroy() }
    }

    Component { id: titleActivationSpy; SignalSpy {} }
    Component { id: tvScreens; TvScreensFixture { window: tv } }

    function test_auditTvScreen_data() {
        return [{tag: "Search-Theatre", medium: "Theatre"}, {tag: "Search-Biblio", medium: "Biblio"},
            {tag: "Settings"}, {tag: "ComicReader"}, {tag: "BookReader"}]
    }

    function test_auditTvScreen(data) {
        const fixture = createTemporaryObject(tvScreens, tv.contentItem)
        verify(fixture)
        fixture.init()
        tv.requestActivate()
        tryCompare(tv, "active", true)
        if (data.medium) {
            fixture.medium = data.medium
            fixture.routes.openSearch()
            tryVerify(() => fixture.opened)
            fixture.opened.fillAndSearch(data.medium === "Theatre" ? "Needle" : "Dune")
            tryVerify(() => fixture.opened.resultCount > 1)
        } else if (data.tag === "Settings") {
            fixture.settings.open("privacy")
            tryCompare(fixture.settings, "opacity", 1)
        }
        else {
            fixture.title.visible = true
            fixture.chapter.forceActiveFocus()
            fixture.openBookFromChapter = data.tag === "BookReader"
            keyClick(Qt.Key_Select)
        }
        tryVerify(() => fixture.opened)
        const surface = fixture.opened
        settle()
        if (data.tag.endsWith("Reader")) {
            // Reading mode is one directional focus stop. Its arrows operate the
            // viewport; the journey separately checks OK and both layers of Back.
            const expected = data.tag === "BookReader" ? "reader2Paper" : "comicReaderShell"
            tryCompare(surface, "automationFocusedObject", expected)
            for (const key of [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down]) {
                keyClick(key)
                compare(surface.automationFocusedObject, expected)
            }
            console.log("FOCUS_AUDIT_SUMMARY " + data.tag + " focusable=1 unreachable=0")
        } else {
            const nav = surface.children.find(item => item.root === surface && typeof item.focusableItems === "function")
            verify(nav)
            const expected = data.medium ? surface.searchInputObjectName : "privacySearchHistorySwitch"
            tryCompare(surface, "automationFocusedObject", expected)
            verify(nav.focusableItems().length > 0, "Audit must enumerate actual stops")
            auditTitle(data, surface, nav)
        }
        tv.tvReaderLayerFocus = null
    }

    TvVinylVaultFixtures { id: vinylVault; parent: tv.contentItem }

    function test_auditVinylVault_data() {
        return [{tag: "Vault", component: vinylVault.vaultComponent, entry: "vaultNav_home"},
            {tag: "VinylAlbum", component: vinylVault.albumComponent, entry: "vinylAlbumPlay"},
            {tag: "VinylSong", component: vinylVault.songComponent, entry: "vinylSongPlay"},
            {tag: "VinylSearch", component: vinylVault.searchComponent},
            {tag: "VinylBar", component: vinylVault.playerComponent, entry: "vinylBarPlay"},
            {tag: "VinylArtist", component: vinylVault.artistComponent, entry: "vinylArtistPlay"}]
    }

    function test_auditVinylVault(data) {
        const page = createTemporaryObject(data.component, vinylVault)
        verify(page)
        tv.requestActivate()
        settle()
        const nav = page.children.find(item => item.root === page && typeof item.focusableItems === "function")
        verify(nav)
        verify(page.focusTvTitleEntry())
        settle()
        if (data.entry) tryCompare(page, "automationFocusedObject", data.entry)
        if (data.tag === "VinylSearch") {
            tryCompare(page, "automationFocusedObject", page.searchInputObjectName)
            page.fillAndSearch("Needle")
            tryCompare(page, "resultCount", 2)
            settle()
        }
        waitForStops(page, nav)
        auditTitle(data, page, nav)
    }

    Component { id: extensionStore; App.ExtensionsStorePage { reducedMotion: true } }
    Component { id: extensionHouse; App.ExtensionsHousePage { prototypeMode: true } }
    Component { id: extensionSetup; App.ExtensionsSetupSheet {} }
    Component { id: extensionSetupAndroid; App.ExtensionsSetupSheetAndroid {} }
    Component { id: extensionInstalled; App.ExtensionsInstalledPage {
        entries: [{id: "fixture", enabled: true, manifest: {name: "Fixture"}}]
        capabilitiesFor: () => "Playback sources"
        instanceLabelFor: () => ""
        configurableFor: () => true
    } }
    Component { id: extensionConfiguration; App.TankoyomiConfigurationPage {} }
    Component { id: essentialCard; App.EssentialInstallCard { addonName: "Fixture"; primaryText: "Install" } }
    Component { id: recentFiles; App.OpenRecentPanel {
        model: [{title: "One", available: true}, {title: "Missing", available: false}, {title: "Two", available: true}]
    } }
    QtObject {
        id: auditRepoStore
        property var repositories: []
        property bool busy: false
        property string error: ""
        signal changed()
    }

    QtObject {
        id: auditIndexers
        property bool tankorentNyaaSelected: false
        property bool tankorentAbbSelected: false
        signal changed()
        signal installFinished(string id, string name)
        signal installFailed(string url, string reason)
        signal previewReady(string url, var manifest)
        signal previewFailed(string url, string reason)
        function installed() { return [{id: "colosseum.well.indexers", enabled: true}] }
        function isInstalled(id) { return id === "colosseum.well.indexers" }
    }

    function test_auditExtensions_data() {
        return [{tag: "ExtensionsStore", component: extensionStore, entry: "extensionsInstallUrlButton"},
                {tag: "ExtensionsHouse", component: extensionHouse, entry: "extensionsHouseTab"},
                {tag: "ExtensionsSetup", component: extensionSetup, entry: "extensionsSetupClose"},
                {tag: "ExtensionsSetupAndroid", component: extensionSetupAndroid, entry: "extensionsSetupClose"},
                {tag: "ExtensionsSearch", component: extensionStore, entry: "extensionsSearchField", child: "extensionsSeeAllPage"},
                {tag: "ExtensionsCategory", component: extensionStore, entry: "backAction", child: "extensionsCategoryPage"},
                {tag: "ExtensionsUrlPreview", component: extensionStore, entry: "extensionsInstallUrlField", child: "extensionsInstallUrlOverlay"},
                {tag: "ExtensionsInstalled", component: extensionInstalled, entry: "backAction"},
                {tag: "ExtensionsRemoval", component: extensionInstalled, entry: "extensionsCancelRemoval", popup: "extensionsRemoveDialog"},
                {tag: "TankoyomiConfiguration", component: extensionConfiguration, entry: "backAction"},
                {tag: "ExtensionsNuvio", component: extensionStore, entry: "nuvioRepositoryAddress", popup: "extensionsNuvioRepositoryDrawer"},
                {tag: "TankorentConfiguration", component: extensionStore, entry: "tankorentNyaaSwitch", popup: "tankorentConfiguration", popupFrame: true},
                {tag: "EssentialInstall", component: essentialCard, entry: "essentialInstallAccept"},
                {tag: "OpenRecent", component: recentFiles, entry: "Reopen One"}]
    }
    function waitForStops(scope, nav) {
        tryVerify(() => tv.active && scope.visible && scope.width > 0 && scope.height > 0
            && FocusContainment.isWithin(tv.activeFocusItem, scope)
            && nav.focusableItems().length > 0, 5000, "Active fixture, laid-out controls and entry focus")
    }

    function test_auditExtensions(data) {
        const fetch = StoreApi.fetchAll
        StoreApi.fetchAll = callback => callback(StoreApi.withTorrentio([]), "")
        let surface
        try {
            surface = data.component.createObject(tv.contentItem, {width: tv.width, height: tv.height})
            verify(surface)
            tv.requestActivate()
            tryCompare(tv, "active", true)
            settle()
            if (data.tag === "ExtensionsSearch") {
                surface.openBrowse(null, true)
                findChild(surface, "extensionsSearchField").text = "Torrentio"
            }
            if (data.tag === "ExtensionsCategory") surface.categoryName = "movies"
            if (data.tag === "ExtensionsUrlPreview") {
                surface.openUrlInstaller()
                findChild(surface, "extensionsInstallUrlField").text = "https://example.test/manifest.json"
                surface.installUrlNormalized = "https://example.test/manifest.json"
                surface.installUrlManifest = {id: "fixture", name: "Preview fixture", resources: ["stream"]}
                tryCompare(surface, "installUrlPreviewReady", true)
            }
            if (data.tag === "ExtensionsRemoval") surface.requestRemoval([0])
            if (data.tag === "ExtensionsNuvio") {
                surface.nuvioRepositoryStore = auditRepoStore
                findChild(surface, data.popup).open()
            }
            if (data.tag === "TankorentConfiguration") {
                surface.registry = auditIndexers
                surface.openConfiguration("colosseum.well.indexers")
            }
            if (data.popup) tryCompare(findChild(surface, data.popup), "opened", true)
            if (data.tag === "ExtensionsHouse") {
                for (const tile of ["universes", "database", "tankoyomi", "tankorent"])
                    tryVerify(() => {
                        const item = findChild(surface, "extensionsHouse_" + tile)
                        return item?.visible && item.width > 0 && item.height > 0
                    }, 5000, "House tile ready: " + tile)
            }
            const content = data.popup ? findChild(surface, data.popup).contentItem : null
            const scope = data.popupFrame ? content.parent : content || (data.child ? findChild(surface, data.child) : surface)
            verify(scope)
            if (data.tag.startsWith("ExtensionsSetup")) {
                surface.addon = {name: "Fixture", configureUrl: "about:blank", setupRequired: true}
                findChild(surface, "extensionsSetupLink").text = "https://example.test/manifest.json"
            } else if (data.tag === "EssentialInstall") surface.focusTvTitleEntry()
            else if (data.tag === "OpenRecent") surface.focusableActions()[0].forceActiveFocus()
            else if (!data.popup && data.tag !== "ExtensionsUrlPreview") surface.takeKeyboardFocus()
            settle()
            const isEntry = item => data.entry === "backAction"
                ? /^(Extensions|Back|Back to Extensions)$/.test(item?.accessibleName || "")
                : item?.objectName === data.entry || item?.accessibleName === data.entry
            tryVerify(() => isEntry(tv.activeFocusItem), 1300,
                      "Extensions entry: expected " + data.entry + ", got " + label(tv.activeFocusItem))
            const nav = scope.children.find(item => item.root === scope && typeof item.focusableItems === "function")
            verify(nav)
            waitForStops(scope, nav)
            auditTitle(data, scope, nav)
        } finally {
            surface?.destroy()
            StoreApi.fetchAll = fetch
        }
    }

    function auditTitle(data, world, nav) {
        const entry = stop(world, nav)
        const candidates = [...new Set(nav.focusableItems().map(candidateStop))]
        const reached = [entry]
        let presses = 0
        for (let head = 0; head < reached.length; ++head) {
            for (const key of [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right]) {
                verify(++presses <= 400, "Title reach audit exceeded 400 keys")
                restore(world, reached[head])
                keyClick(key, Qt.NoModifier, 0)
                settle()
                const to = stop(world, nav)
                if (!reached.some(previous => sameStop(previous, to))) reached.push(to)
            }
        }
        const missed = candidates.filter(item => !reached.some(to => item === to.focus || item === to.semantic))
        console.log("FOCUS_AUDIT_SUMMARY " + data.tag + " focusable=" + candidates.length
                    + " unreachable=" + missed.length + (missed.length ? " " + missed.map(label).join(", ")
                                                        + " reached=" + reached.map(to => to.label).join(", ") : ""))
        compare(missed.length, 0)
        restore(world, entry)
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
            parkOwner = null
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
            verify(world.map.visible)
            tryVerify(() => world.continueLoader.item !== null)
        }
        if (data.tag === "Tankoban") {
            // A tab-exit still exercises the actual tab bar and route, but the
            // offline Discover walk does not mount the deferred Manga/Comics pages.
            const browseLoader = findChild(world, "tankobanBrowseLoader")
            verify(browseLoader)
            browseLoader.active = false
        }
        let wall = null
        const waitForWall = () => {
            if (!wall) return
            wall.forceLayout()
            tryVerify(() => wall.visible && wall.count === 12 && wall.currentItem?.width > 0
                && wall.currentItem?.height > 0 && wall.contentHeight > 0, 5000, "Discover grid laid out its loaded page")
        }
        if (data.type) {
            const prefix = data.tag.toLowerCase()
            const browser = findChild(world, prefix + "DiscoverBrowser")
            verify(browser)
            parkOwner = browser
            browser.adapter = fixtureAdapter(data.type)
            world.lifecycleActive = true
            tryVerify(() => !browser.loading && browser.items.length === 12)
            wall = findChild(browser, prefix + "DiscoverWall")
            verify(wall)
            waitForWall()
        }
        const nav = isHome ? world.pageNav
            : world.children.find(item => item.root === world && typeof item.focusableItems === "function")
        verify(nav, "Use the WorldPage's own navigator")
        snapCarouselMotion(world)
        tv.requestActivate()
        tryCompare(tv, "active", true)
        tryVerify(() => isHome ? world.focusHomePrimary() : world.focusEntry(), 5000,
                  "World entry gets active focus after mounting")
        waitForStops(world, isHome ? world.topNav : nav)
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
                        waitForWall()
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
            for (const section of ["TopBar", "HomeWidgetCarousel", "HomeContinueRail", "DockWorldMap", "UniversesLedger", "HomeFeedbackActions"])
                verify(reached.some(stop => stop.group === section), "Home walk must enter " + section)
        }
    }
}
