import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/PhonePreview.js" as PhonePreview

TestCase {
    id: suite
    name: "PhonePreview"

    Component {
        id: fixture
        Window {
            id: host
            width: 1024
            height: 768
            flags: Qt.Window | Qt.FramelessWindowHint
            property alias shell: shell
            property bool nativeLike: false
            property bool feriaComingSoon: true
            readonly property bool portraitPickerUtilities: layout.narrowPortrait
            readonly property bool portraitDockSearch: layout.narrowPortrait
            readonly property bool androidHost: nativeLike || shell.androidHost
            readonly property alias desktopPresentation: layout.desktopPresentation
            readonly property alias narrowPortrait: layout.narrowPortrait
            readonly property alias metrics: layout
            readonly property bool phonePreviewActive: shell.preview.enabled
            readonly property var worldDefinitions: []
            readonly property real windowDpr: Screen.devicePixelRatio
            property bool vinylEnabled: true
            property string openedRoute: ""
            property alias textInput: textInput
            function runtimeCaptureContext() { return { surface: "preview test" } }
            function openWorld(name) { openedRoute = name }
            function openVaultPage() { openedRoute = "vault" }
            function openDownloadsPage() { openedRoute = "downloads" }
            function openNamedCollectionsPage() { openedRoute = "collections" }
            function openExtensionsPage() { openedRoute = "extensions" }
            function openHistoryStatsPage() { openedRoute = "historyStats" }
            function openSyncCenterPage() { openedRoute = "syncCenter" }
            App.AdaptiveLayout {
                id: layout
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }
            Item { id: dummy }
            TextInput { id: textInput; width: 100; height: 30 }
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
                stremioPanel: dummy
                accountFlyout: dummy
                wall: dummy
                escapeCommand: QtObject {}
            }
        }
    }

    Component {
        id: androidReference
        App.AdaptiveLayout { androidHost: true }
    }

    Component {
        id: worldMap
        App.DockWorldMap {}
    }

    Component {
        id: homeHeader
        App.TopBar {
            backdrop: parent
            androidHost: true
            x: 12
            width: parent.width - 2 * x
            accountController: ({ mode: "signedOut", accountFeaturesAvailable: true })
        }
    }

    Component {
        id: portraitDock
        App.Taskbar {
            pickerScene: parent
            searchAvailable: true
        }
    }

    Component {
        id: tabWorld
        App.WorldPage {
            id: world
            anchors.fill: parent
            medium: "Theatre"
            androidHost: Window.window.androidHost
            backdrop: parent
            dockContentLeft: 80
            topBarObjectName: "fixtureTopBar"
            property bool theatreBar: false
            property string requestedTab: "discover"
            property var tabs: [
                {key: "discover", label: "Discover"},
                {key: "movies", label: "Movies"},
                {key: "shows", label: "Shows"},
                {key: "anime", label: "Anime"},
                {key: "library", label: "Library"}
            ]
            tabBarSource: tabLoader.item
            Rectangle { width: parent.width; height: 180; color: "#353344" }
            Loader {
                id: tabLoader
                width: parent.width
                sourceComponent: world.theatreBar ? theatreTabs : houseTabs
            }
            Component {
                id: houseTabs
                App.WorldTabBar {
                    tabPrefix: "inlineTab"
                    backdrop: world.backdrop
                    currentTab: world.requestedTab
                    tabModel: world.tabs
                    onTabRequested: tab => world.requestedTab = tab
                }
            }
            Component {
                id: theatreTabs
                App.TheatreTabBar {
                    tabPrefix: "inlineTab"
                    backdrop: world.backdrop
                    currentTab: world.requestedTab
                    tabModel: world.tabs
                    onTabRequested: tab => world.requestedTab = tab
                }
            }
            Item { height: 1200; width: 1 }
        }
    }

    Component {
        id: vaultLibrary
        App.VaultLibraryPage {
            anchors.fill: parent
            adapter: App.VaultLibraryAdapter { library: null; progressStore: null; homeServers: null }
            sidebarSettings: QtObject { property bool railExpanded: true }
            property int addFolderCalls: 0
            onAddFolderRequested: ++addFolderCalls
        }
    }

    Component {
        id: indexAction
        App.KeyboardAction {
            width: 58
            height: 44
            property int triggerCount: 0
            onTriggered: ++triggerCount
        }
    }

    Component {
        id: bootSplash
        App.BootSplash { skipWarmup: true; visible: false }
    }

    function test_androidWorldMapDoors() {
        const map = createTemporaryObject(worldMap, suite)
        verify(map)
        const vault = map.worlds.find(world => world.key === "vault")
        const feria = map.worlds.find(world => world.key === "feria")
        verify(vault && !vault.locked)
        verify(feria && feria.locked)
    }

    function test_previewBootDoesNotWaitForCatalogue() {
        const splash = createTemporaryObject(bootSplash, suite)
        verify(splash)
        tryCompare(splash, "completed", true, 500)
        verify(!splash.prefetchStarted)
    }

    function test_parse_data() {
        return [
            { tag: "none", args: [], platform: "windows", orientation: "", width: 0, height: 0 },
            { tag: "portrait", args: ["--phone-preview=portrait"], platform: "windows", orientation: "portrait", width: 390, height: 844 },
            { tag: "landscape", args: ["--phone-preview=landscape"], platform: "windows", orientation: "landscape", width: 844, height: 390 },
            { tag: "oneplus-portrait", args: ["--phone-size=413x924", "--phone-preview=portrait"], platform: "windows", orientation: "portrait", width: 413, height: 924 },
            { tag: "oneplus-landscape", args: ["qml/Main.qml", "--phone-preview=landscape", "--phone-size=924x413"], platform: "windows", orientation: "landscape", width: 924, height: 413 },
            { tag: "malformed-size", args: ["--phone-preview=portrait", "--phone-size=300x40px"], platform: "windows", orientation: "portrait", width: 390, height: 844 },
            { tag: "oversize", args: ["--phone-preview=portrait", "--phone-size=300x65536"], platform: "windows", orientation: "portrait", width: 390, height: 844 },
            { tag: "size-alone", args: ["--phone-size=413x924"], platform: "windows", orientation: "", width: 0, height: 0 },
            { tag: "unknown-orientation", args: ["--phone-preview=auto"], platform: "windows", orientation: "", width: 0, height: 0 },
            { tag: "android-ignores-preview", args: ["--phone-preview=portrait"], platform: "android", orientation: "", width: 0, height: 0 }
        ]
    }

    function test_parse(data) {
        const options = PhonePreview.parse(["colosseum.exe"].concat(data.args), data.platform)
        compare(options.enabled, data.orientation !== "")
        compare(options.orientation, data.orientation)
        compare(options.width, data.width)
        compare(options.height, data.height)
    }

    function test_startPage_data() {
        return [
            { tag: "home", route: "home", expected: "Home" },
            { tag: "tankoban", route: "tankoban", expected: "Tankoban" },
            { tag: "biblio", route: "Biblio", expected: "Biblio" },
            { tag: "theatre", route: "THEATRE", expected: "Theatre" },
            { tag: "universes", route: "universes", expected: "Universes" },
            { tag: "vinyl", route: "vinyl", expected: "Vinyl" },
            { tag: "vinyl-unavailable", route: "vinyl", vinylEnabled: false, expected: "" },
            { tag: "vault", route: "vault", expected: "vault" },
            { tag: "downloads", route: "downloads", expected: "downloads" },
            { tag: "collections", route: "collections", expected: "collections" },
            { tag: "extensions", route: "extensions", expected: "extensions" },
            { tag: "history", route: "historyStats", expected: "historyStats" },
            { tag: "sync", route: "syncCenter", expected: "syncCenter" },
            { tag: "feria-unavailable", route: "feria", expected: "" },
            { tag: "invalid", route: "typo", expected: "" },
            { tag: "empty", route: "", expected: "" }
        ]
    }

    function test_startPage(data) {
        const host = createTemporaryObject(fixture, suite, {vinylEnabled: data.vinylEnabled !== false})
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "C:/source checkout/qml/Main.qml",
                                      "--phone-preview=portrait", "--start-page=" + data.route]
        compare(host.shell.openPreviewStartPage(), data.expected !== "")
        compare(host.openedRoute, data.expected)
    }

    function test_recreatedShellUsesSameArguments() {
        const args = ["colosseum.exe", "C:/source checkout/qml/Main.qml", "--phone-preview=landscape",
                      "--phone-size=924x413", "--start-page=vault"]
        for (let generation = 0; generation < 2; ++generation) {
            const host = fixture.createObject(suite)
            verify(host)
            host.shell.launchArguments = args
            verify(host.phonePreviewActive)
            verify(host.shell.initializeWindow(null))
            compareFixedSize(host, 924, 413)
            compareToAndroid(host, 924, 413)
            verify(host.shell.openPreviewStartPage())
            compare(host.openedRoute, "vault")
            host.destroy()
            wait(0)
        }
    }

    Component {
        id: captureStub
        QtObject {
            property int screenshots: 0
            property int toggles: 0
            property bool busy: false
            property bool recording: false
            property bool showOnDock: false
            property Window capturedWindow: null
            property string capturedSurface: ""
            function capture(window, context) {
                capturedWindow = window
                capturedSurface = context.surface
                ++screenshots
            }
            function toggle(window, context) {
                if (!recording && !showOnDock) return
                capturedWindow = window
                capturedSurface = context.surface
                recording = !recording
                busy = recording
                ++toggles
            }
        }
    }

    function test_captureShortcuts() {
        const capture = createTemporaryObject(captureStub, suite)
        verify(capture)
        for (let generation = 0; generation < 2; ++generation) {
            const host = createTemporaryObject(fixture, suite)
            verify(host)
            host.shell.launchArguments = ["colosseum.exe"]
            const screenshot = findChild(host.shell, "phonePreviewScreenshotShortcut")
            const recorder = findChild(host.shell, "phonePreviewRecorderShortcut")
            verify(screenshot && recorder)
            host.shell.previewScreenshot = capture
            host.shell.previewVideoRecorder = capture
            host.show()
            host.requestActivate()
            host.textInput.forceActiveFocus()
            tryCompare(host.textInput, "activeFocus", true)
            tryCompare(host, "active", true)
            verify(!screenshot.enabled && !recorder.enabled)
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier)
            keyClick(Qt.Key_R, Qt.ControlModifier | Qt.ShiftModifier)
            compare(capture.screenshots, generation)
            compare(capture.toggles, 2 * generation)

            host.shell.launchArguments = ["colosseum.exe", "--phone-preview=portrait"]
            if (host.shell.nativeAndroid) {
                verify(!screenshot.enabled && !recorder.enabled)
                return
            }
            compare(screenshot.sequence.toString(), "Ctrl+Shift+S")
            compare(recorder.sequence.toString(), "Ctrl+Shift+R")
            for (const shortcut of [screenshot, recorder]) {
                verify(shortcut.enabled)
                compare(shortcut.context, Qt.ApplicationShortcut)
                verify(!shortcut.autoRepeat)
            }
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier)
            compare(capture.screenshots, generation + 1)
            compare(capture.capturedWindow, host)
            compare(capture.capturedSurface, "preview test")
            keyClick(Qt.Key_R, Qt.ControlModifier | Qt.ShiftModifier)
            compare(capture.toggles, 2 * generation + 1)
            verify(capture.recording)
            verify(!capture.showOnDock)
            keyClick(Qt.Key_R, Qt.ControlModifier | Qt.ShiftModifier)
            compare(capture.toggles, 2 * generation + 2)
            verify(!capture.recording)
            verify(!capture.showOnDock)
            host.destroy()
            wait(0)
        }
    }

    function compareToAndroid(host, width, height) {
        const android = createTemporaryObject(androidReference, suite, {viewportWidth: width, viewportHeight: height})
        verify(android)
        for (const key of ["desktopPresentation", "narrowPortrait", "shortAndroid", "tightAndroidChrome", "compactWelcome",
                           "phone", "compactChrome", "layoutClass", "headerMargin", "touchTargetSize", "homeHeroHeight"])
            compare(host.metrics[key], android[key], key)
    }

    function compareFixedSize(host, width, height) {
        tryCompare(host, "width", width)
        tryCompare(host, "height", height)
        compare(host.minimumWidth, width)
        compare(host.maximumWidth, width)
        compare(host.minimumHeight, height)
        compare(host.maximumHeight, height)
    }

    function test_preview_starts_windowed_at_fixed_size() {
        const host = createTemporaryObject(fixture, suite)
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "--phone-preview=portrait"]
        verify(host.shell.initializeWindow(null))
        tryCompare(host, "visibility", Window.Windowed)
        compare(host.flags & Qt.FramelessWindowHint, 0)
        compare(host.flags & Qt.WindowMaximizeButtonHint, 0)
        if (Qt.platform.os === "windows")
            verify(host.flags & Qt.MSWindowsFixedSizeDialogHint)
        compareFixedSize(host, 390, 844)
        console.info("390x844 logical, device pixel ratio:", host.windowDpr)
        verify(host.phonePreviewActive)
        verify(host.androidHost)
        verify(!host.shell.nativeAndroid)
        verify(host.desktopPresentation)
        verify(host.narrowPortrait)
        verify(!host.shell.phonePresentation)
        compareToAndroid(host, 390, 844)
    }

    function test_oneplus_startup_size() {
        const host = createTemporaryObject(fixture, suite)
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "--phone-preview=portrait", "--phone-size=413x924"]
        verify(host.shell.initializeWindow(null))
        compareFixedSize(host, 413, 924)
        console.info("413x924 logical, device pixel ratio:", host.windowDpr)
        verify(host.narrowPortrait)
        compareToAndroid(host, 413, 924)
    }

    function test_no_switch_keeps_desktop_at_phone_size() {
        const host = createTemporaryObject(fixture, suite, {width: 390, height: 844})
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "--start-page=vault"]
        verify(!host.shell.openPreviewStartPage())
        compare(host.openedRoute, "")
        verify(!host.shell.initializeWindow(null))
        verify(!host.visible)
        compare(host.flags & Qt.FramelessWindowHint, Qt.FramelessWindowHint)
        compare(host.width, 390)
        compare(host.height, 844)
        verify(host.minimumWidth < host.width && host.maximumWidth > host.width)
        verify(host.minimumHeight < host.height && host.maximumHeight > host.height)
        verify(!host.phonePreviewActive)
        verify(!host.androidHost)
        verify(host.desktopPresentation)
        verify(!host.narrowPortrait)
        verify(!host.metrics.shortAndroid)
        verify(!host.metrics.tightAndroidChrome)
        compare(host.metrics.layoutClass, "large-tablet")
        compare(host.metrics.headerMargin, 54)
        compare(host.metrics.touchTargetSize, 0)
    }

    function openDockedTabs(host, props) {
        const world = createTemporaryObject(tabWorld, host.contentItem, props || {})
        verify(world)
        dockTabs(world)
        return world
    }

    function dockTabs(world) {
        const page = world.pageFlickable
        tryVerify(() => page.contentHeight > page.height + 275)
        page.contentY = 275
        tryVerify(() => world.tabsDocked)
    }

    function verifyControlsFit(container, controls) {
        for (let i = 0; i < controls.length; ++i) {
            const control = controls[i]
            verify(control && control.visible && control.width > 0 && control.height > 0)
            const start = control.mapToItem(container, 0, 0)
            const end = control.mapToItem(container, control.width, control.height)
            verify(start.x >= -0.5 && start.y >= -0.5
                   && end.x <= container.width + 0.5 && end.y <= container.height + 0.5,
                   control.objectName + " goes outside " + container.objectName
                   + " (" + start + " to " + end + ", " + container.width + "×" + container.height + ")")
            if (i > 0) {
                const previous = controls[i - 1]
                const previousEnd = previous.mapToItem(container, previous.width, previous.height)
                verify(start.x >= previousEnd.x + 1.5 || start.y >= previousEnd.y + 1.5,
                       control.objectName + " overlaps its neighbour")
            }
        }
    }

    function test_portrait_theatre_tabs_stay_in_one_row() {
        const host = createTemporaryObject(fixture, suite, {width: 354, height: 792, nativeLike: true})
        verify(host && host.desktopPresentation && host.narrowPortrait)
        host.show()
        tryCompare(host.contentItem, "width", 354)
        const world = openDockedTabs(host, {theatreBar: true})
        const dock = world.dockedTabBar
        compare(dock.x, world.outerPageMargin)
        compare(dock.width, world.width - 2 * world.outerPageMargin)
        const pills = world.tabs.map(tab => findChild(dock, "theatreTabDock_" + tab.key))
        tryVerify(() => dock.height >= 48)
        // The tray now reserves its height before the flow positions the tiles.
        verify(waitForPolish(pills[0].parent))
        tryVerify(() => pills.every(pill => pill.y === pills[0].y))
        verifyControlsFit(dock, pills)
        for (const target of pills) {
            const pill = target.pill || target
            const label = findChild(pill, "navigationPillLabel")
            const icon = findChild(pill, "navigationPillIcon")
            verify(icon && label && !label.visible)
            compare(icon.width, 22)
            verify(pill.width >= icon.width + pill.horizontalPadding)
            verify(pill.children.some(child => child.accessibleName === pill.label))
            compare(target.y, pills[0].y)
        }
        verify(world.parkDockSpace >= dock.y + dock.height - world.pageFlickable.y)
        mouseClick(pills[pills.length - 1])
        tryCompare(world, "requestedTab", "library")
        host.requestActivate()
        dock.forceActiveFocus()
        tryCompare(dock, "activeFocus", true)
        keyClick(Qt.Key_Home)
        tryCompare(world, "requestedTab", "discover")
        keyClick(Qt.Key_End)
        tryCompare(world, "requestedTab", "library")
        world.pageFlickable.contentY = 0
        tryVerify(() => !world.tabsDocked)
        const inline = world.tabBarSource
        const inlinePills = world.tabs.map(tab => findChild(inline, "inlineTab_" + tab.key))
        tryVerify(() => inline.height >= 48)
        tryVerify(() => inlinePills.every(pill => pill.y === inlinePills[0].y))
        verifyControlsFit(inline, inlinePills)
        for (const pill of inlinePills) compare(pill.y, inlinePills[0].y)
        mouseClick(inlinePills[2])
        tryCompare(world, "requestedTab", "shows")
    }

    function test_portrait_world_navigation_data() {
        return [
            {tag:"Tankoban-390", width:390, height:844, medium:"Tankoban",
                labels:["Discover", "Manga", "Comics", "Library"]},
            {tag:"Biblio-390", width:390, height:844, medium:"Biblio",
                labels:["Discover", "Explore", "Audiobooks", "Library"]},
            {tag:"Theatre-390", width:390, height:844, medium:"Theatre",
                labels:["Discover", "Movies", "Shows", "Anime", "Library"]},
            {tag:"Vinyl-390", width:390, height:844, medium:"Vinyl",
                labels:["Home", "Discover", "Explore", "Library"]},
            {tag:"Tankoban-413", width:413, height:924, medium:"Tankoban",
                labels:["Discover", "Manga", "Comics", "Library"]},
            {tag:"Biblio-413", width:413, height:924, medium:"Biblio",
                labels:["Discover", "Explore", "Audiobooks", "Library"]},
            {tag:"Theatre-413", width:413, height:924, medium:"Theatre",
                labels:["Discover", "Movies", "Shows", "Anime", "Library"]},
            {tag:"Vinyl-413", width:413, height:924, medium:"Vinyl",
                labels:["Home", "Discover", "Explore", "Library"]}
        ]
    }

    function test_portrait_world_navigation(data) {
        const host = createTemporaryObject(fixture, suite, {
            width: data.width, height: data.height, nativeLike: true
        })
        verify(host && host.narrowPortrait)
        host.show()
        tryCompare(host.contentItem, "width", data.width)
        const tabs = data.labels.map(label => ({key: label.toLowerCase(), label: label}))
        const world = createTemporaryObject(tabWorld, host.contentItem, {
            medium: data.medium, theatreBar: data.medium === "Theatre", tabs: tabs
        })
        verify(world)
        const top = findChild(world, "fixtureTopBar")
        top.accountController = { mode: "signedOut", accountFeaturesAvailable: true }
        const picker = findChild(top, "topBarWorldPicker")
        const worlds = ["Tankoban", "Biblio", "Theatre", "Vinyl"]
        const worldPills = worlds.map(label => findChild(picker, "modePill_" + label))
        tryVerify(() => picker.height > 0)
        tryVerify(() => worldPills.every((pill, i) => !i || pill.x >= worldPills[i - 1].x + worldPills[i - 1].width))
        verifyControlsFit(top, worldPills)
        const selected = worldPills.find(pill => pill.active)
        if (selected) {
            compare(selected.faceHeight, 38)
            const icon = findChild(selected, "navigationPillIcon")
            verify(icon && icon.parent.visible)
            compare(findChild(selected, "worldAppTile").width, 32)
            verify(selected.width >= 44)
            verify(selected.height >= 44)
        }
        const chrome = [findChild(top, "topBarLeftChrome"), picker, findChild(top, "topBarSystemChrome")].filter(item => item.width > 0)
        verifyControlsFit(top, chrome)
        const account = findChild(top, "colosseumTopbarAccountButton_" + data.medium)
        compare(account.visible, !top.accountInPicker)
        if (account.visible)
            verify(account.width >= 48 && account.height >= 48)
        const search = findChild(top, data.medium === "Theatre" ? "topBarSearch" : "topBarSearch_" + data.medium)
        verify(!search.visible)
        for (const item of chrome) verify(Math.abs(item.y + item.height / 2 - top.height / 2) <= 1)
        verify(world.pageFlickable.y >= top.y + top.height)
        const inline = world.tabBarSource
        tryVerify(() => inline.height >= 48)
        const inlinePills = tabs.map(tab => findChild(inline, "inlineTab_" + tab.key))
        verify(waitForPolish(inlinePills[0].parent))
        tryVerify(() => inlinePills.every(pill => pill.y === inlinePills[0].y))
        verifyControlsFit(inline, inlinePills)
        for (const pill of inlinePills) compare(pill.y, inlinePills[0].y)
        dockTabs(world)
        const dock = world.dockedTabBar
        const dockPills = tabs.map(tab => findChild(dock, data.medium.toLowerCase() + "TabDock_" + tab.key))
        verify(waitForPolish(dockPills[0].parent))
        tryVerify(() => dockPills.every(pill => pill.y === dockPills[0].y))
        verifyControlsFit(dock, dockPills)
        for (const pill of dockPills) compare(pill.y, dockPills[0].y)
    }

    function test_portrait_home_center_and_account_data() {
        return [
            { tag: "320", width: 320, height: 720 },
            { tag: "390", width: 390, height: 844 },
            { tag: "413", width: 413, height: 924 }
        ]
    }

    function test_portrait_home_center_and_account(data) {
        const host = createTemporaryObject(fixture, suite, {
            width: data.width, height: data.height, nativeLike: true, feriaComingSoon: false
        })
        host.show()
        tryCompare(host.contentItem, "width", data.width)
        const top = createTemporaryObject(homeHeader, host.contentItem)
        const picker = findChild(top, "topBarWorldPicker")
        const clock = findChild(top, "topBarClock")
        const date = findChild(clock, "topBarDate")
        const account = findChild(top, "colosseumTopbarAccountButton")
        const worlds = ["Tankoban", "Biblio", "Theatre", "Vinyl"]
        const pills = worlds.map(label => findChild(picker, "modePill_" + label))
        tryVerify(() => pills.every((pill, i) => !i || pill.x >= pills[i - 1].x + pills[i - 1].width))
        top.lifecycleActive = false
        top.clock = "12:58"
        top.date = "Wednesday, September 30"
        top.compactDate = "Sep 30"
        const midpoint = picker.mapToItem(host.contentItem, picker.width / 2, 0).x
        fuzzyCompare(midpoint, data.width / 2, 0.5)
        verifyControlsFit(top, pills)
        compare(top.feriaInPicker, true)
        if (clock.visible)
            verify(clock.mapToItem(top, clock.width, 0).x <= picker.x)
        if (data.width >= 390) {
            verify(clock.visible)
            verify(date.visible)
            compare(date.text, "Sep 30")
            verify(date.paintedWidth <= date.width + 0.5)
            verify(account.visible)
        }
        compare(account.visible, !top.accountInPicker)
        if (account.visible) {
            const accountTop = account.mapToItem(top, 0, 0)
            verify(accountTop.x >= picker.x + picker.width)
            verify(accountTop.x + account.width <= top.width)
            verify(account.width >= 48 && account.height >= 48)
            let anchor
            top.accountClicked.connect((right, bottom) => anchor = Qt.point(right, bottom))
            mouseClick(account)
            tryVerify(() => anchor !== undefined)
            compare(anchor, account.mapToItem(null, account.width, account.height))
        }
    }

    function test_portrait_dock_search_and_active_downloads() {
        const host = createTemporaryObject(fixture, suite, {
            width: 320, height: 720, nativeLike: true
        })
        host.show()
        tryCompare(host.contentItem, "width", 320)
        const bar = createTemporaryObject(portraitDock, host.contentItem)
        const dock = findChild(bar, "taskbarDock")
        const search = findChild(bar, "taskbarSearchAction")
        const collections = findChild(bar, "taskbarCollections")
        const downloads = findChild(bar, "taskbarDownloads")
        const idleWidth = bar.closedWidth
        tryCompare(dock, "width", idleWidth)
        verify(search.visible && !collections.visible && !downloads.visible)
        tryCompare(search, "width", 48)
        let searches = 0
        bar.searchClicked.connect(() => ++searches)
        mouseClick(search)
        tryVerify(() => searches === 1)

        bar.downloadsBadge = 2
        tryCompare(downloads, "visible", true)
        tryCompare(dock, "width", bar.closedWidth)
        verify(bar.closedWidth > idleWidth)
        verify(downloads.mapToItem(dock, downloads.width, 0).x <= dock.width)
        bar.downloadsActive = true
        bar.downloadsBadge = 0
        tryCompare(downloads, "visible", false)
        tryCompare(dock, "width", idleWidth)
        verify(search.visible)
    }

    function test_narrow_hud_keeps_secondary_actions_reachable() {
        const host = createTemporaryObject(fixture, suite, {
            width: 320, height: 720, nativeLike: true, feriaComingSoon: false
        })
        host.show()
        tryCompare(host.contentItem, "width", 320)
        const world = createTemporaryObject(tabWorld, host.contentItem)
        const top = world.shellTopBar
        const index = createTemporaryObject(indexAction, top.shelfIndexHeaderHost)
        tryCompare(top, "indexInPicker", true)
        tryCompare(top, "feriaInPicker", true)
        tryCompare(top, "showSearch", false)
        compare(index.enabled, false)
        top.openShelfIndex()
        compare(index.triggerCount, 1)

        const picker = findChild(top, "topBarWorldPicker")
        verifyControlsFit(top, [findChild(top, "topBarLeftChrome"), picker])
        const worlds = ["Tankoban", "Biblio", "Theatre", "Vinyl"]
        verifyControlsFit(top, worlds.map(label => findChild(picker, "modePill_" + label)))

        host.width = 500
        tryCompare(host.contentItem, "width", 500)
        tryCompare(top, "feriaInPicker", false)
        tryCompare(top, "indexInPicker", false)
        compare(index.enabled, true)
        verify(findChild(picker, "modePill_Feria").visible)
    }

    function test_landscape_tabs_keep_sidebar_reservation() {
        const host = createTemporaryObject(fixture, suite)
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "--phone-preview=landscape"]
        verify(host.shell.initializeWindow(null))
        verify(host.desktopPresentation && !host.narrowPortrait)
        const world = openDockedTabs(host)
        const dock = world.dockedTabBar
        compare(dock.x, world.outerPageMargin + world.dockContentLeft)
        compare(dock.width, world.width - 2 * world.outerPageMargin - world.dockContentLeft)
        const first = findChild(dock, "theatreTabDock_discover")
        const last = findChild(dock, "theatreTabDock_library")
        verify(first && last)
        compare(first.width, last.width)
    }

    function test_vault_portrait_sidebar_overlays_stable_content() {
        const host = createTemporaryObject(fixture, suite)
        verify(host)
        host.shell.launchArguments = ["colosseum.exe", "--phone-preview=portrait"]
        verify(host.shell.initializeWindow(null))
        verify(host.desktopPresentation && host.narrowPortrait)
        const page = createTemporaryObject(vaultLibrary, host.contentItem)
        verify(page)
        tryCompare(page, "width", 390)
        const rail = findChild(page, "vaultLibrarySidebar")
        const pane = findChild(page, "vaultLibraryContent")
        const toggle = findChild(page, "vaultSidebarToggle")
        verify(rail && pane && toggle)
        tryCompare(rail, "width", rail.collapsedWidth)
        compare(rail.expanded, false)
        const contentX = pane.x
        const contentWidth = pane.width
        const content = pane.item
        const heading = findChild(pane, "vaultEmptyHeading")
        verify(heading)
        const actions = heading.parent.children[1]
        const add = actions.children.find(item => item.text === "Add a folder")
        const connect = actions.children.find(item => item.text === "Connect a server")
        verify(add && connect)
        tryVerify(() => connect.y >= add.y + add.height)
        verify(connect.mapToItem(pane, connect.width, 0).x <= pane.width)
        add.clicked()
        compare(page.addFolderCalls, 1)
        host.requestActivate()
        toggle.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(toggle, "activeFocus", true)
        keyClick(Qt.Key_Return)
        tryCompare(rail, "expanded", true)
        tryVerify(() => rail.x + rail.width > pane.x)
        const navLabel = findChild(rail, "vaultNav_booksLabel")
        verify(navLabel && navLabel.visible)
        compare(pane.x, contentX)
        compare(pane.width, contentWidth)
        compare(pane.item, content)
        compare(page.sidebarSettings.railExpanded, true)
        keyClick(Qt.Key_Return)
        tryCompare(rail, "expanded", false)
        tryCompare(rail, "width", rail.collapsedWidth)
        compare(pane.x, contentX)
        compare(pane.width, contentWidth)
        compare(page.sidebarSettings.railExpanded, true)
    }
}
