import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/TheatreApi.js" as TheatreApi

Item {
    id: root
    width: 900
    height: 680

    Component {
        id: splashComponent
        App.BootSplash {
            id: splashItem
            anchors.fill: parent
            reducedMotion: true
            onFinished: splashItem.visible = false
        }
    }

    Component {
        id: carouselComponent
        App.HomeWidgetCarousel {
            width: 900
            height: implicitHeight
            backdrop: null
            inViewport: false
            reducedMotion: true
        }
    }

    TestCase {
        id: test
        name: "UsefulLaunch"
        when: windowShown

        SignalSpy { id: finishSpy; signalName: "finished" }
        SignalSpy { id: worldSpy; signalName: "worldRequested" }
        SignalSpy { id: goHomeSpy; signalName: "homeRequested" }

        Component {
            id: localWorld
            Item {
                property Item shellTopBar: bar
                Item {
                    id: bar
                    width: 400
                    height: 0
                }
            }
        }

        Component {
            id: localWorldLoader
            Loader {
                width: 800
                height: 680
                active: false
                asynchronous: true
                sourceComponent: localWorld
            }
        }

        Component {
            id: continueProfile
            QtObject {
                property int revision: 0
                property int homeContinueSnapshotRevision: -1
                property var homeContinueRows: []
                property int requests: 0
                signal changed()
                signal homeContinueChanged()
                onHomeContinueRowsChanged: homeContinueChanged()
                function requestHomeContinue() { requests++ }
            }
        }

        function newSplash() {
            const splash = createTemporaryObject(splashComponent, root)
            verify(splash !== null)
            finishSpy.target = splash
            finishSpy.clear()
            return splash
        }

        function newCarousel(properties) {
            const carousel = createTemporaryObject(carouselComponent, root, properties || {})
            verify(carousel !== null)
            worldSpy.target = carousel
            worldSpy.clear()
            return carousel
        }

        function followHome(splash, carousel) {
            verify("destinationReady" in splash, "Splash must follow the current destination")
            splash.destinationReady = Qt.binding(() => carousel.launchReady)
        }

        function init() {
            TheatreApi.setRequestAdapter(function(url, done) { return function() {} })
        }

        function cleanup() {
            TheatreApi.resetRequestAdapter()
            TheatreApi.resetLiveCaches()
        }

        function clickWidgetTitle(carousel) {
            const shelf = findChild(carousel, "homeWidgetTankoban")
            verify(shelf !== null)
            mouseClick(shelf, shelf.width / 2, 46)
            compare(worldSpy.count, 1)
            compare(worldSpy.signalArguments[0][0], "Tankoban")
        }

        function test_earlyLocalReadinessRevealsAWorkingControlWithNoArtwork() {
            const carousel = newCarousel({ mangaBooks: [], comicsBooks: [] })
            const splash = newSplash()
            followHome(splash, carousel)
            tryCompare(finishSpy, "count", 1, 600)
            clickWidgetTitle(carousel)
        }

        function test_sceneNeedsNonzeroGeometry() {
            const carousel = newCarousel({ width: 0 })
            const splash = newSplash()
            followHome(splash, carousel)
            const scene = findChild(carousel, "homeWidgetScene")
            tryCompare(scene, "status", Loader.Ready)
            compare(carousel.launchReady, false)
            compare(finishSpy.count, 0)
            carousel.width = 900
            tryCompare(finishSpy, "count", 1, 600)
        }

        function test_failedSceneExposesAnActionableFallback() {
            const carousel = newCarousel()
            const scene = findChild(carousel, "homeWidgetScene")
            ignoreWarning(/.*missing-useful-launch-scene.qml: (File not found|No such file or directory).*/)
            scene.source = Qt.resolvedUrl("fixtures/missing-useful-launch-scene.qml")
            tryCompare(scene, "status", Loader.Error)
            const splash = newSplash()
            followHome(splash, carousel)
            tryCompare(finishSpy, "count", 1, 600)
            const action = findChild(carousel, "homeWidgetFallbackOpen")
            verify(action !== null && action.visible && action.enabled)
            mouseClick(action)
            compare(worldSpy.signalArguments[0][0], "Tankoban")
        }

        function test_missingSceneWaitIsBoundedAndKeepsItsSlot() {
            const carousel = newCarousel()
            const scene = findChild(carousel, "homeWidgetScene")
            scene.active = false
            const splash = newSplash()
            followHome(splash, carousel)
            verify("awaitingLaunch" in carousel, "Home must bound the local scene wait")
            carousel.awaitingLaunch = true
            const reservedHeight = carousel.height
            compare(finishSpy.count, 0)
            tryCompare(finishSpy, "count", 1, 1800)
            const action = findChild(carousel, "homeWidgetFallbackOpen")
            verify(action !== null && action.visible)
            compare(carousel.height, reservedHeight)
            carousel.awaitingLaunch = false
            verify(action.visible)
            scene.active = true
            tryCompare(scene, "status", Loader.Ready)
            tryCompare(action, "visible", false)
            compare(carousel.height, reservedHeight)
        }

        function test_destinationCanSupersedeHomeWhileItIsLoading() {
            const carousel = newCarousel({ active: false })
            const splash = newSplash()
            verify("destinationReady" in splash, "Splash must support a direct destination")
            splash.destinationReady = true
            tryCompare(finishSpy, "count", 1, 600)
            compare(findChild(carousel, "homeWidgetScene").status, Loader.Null)
            carousel.active = true
            tryCompare(carousel, "launchReady", true, 600)
            compare(finishSpy.count, 1)
        }

        function newDestination(splash, properties) {
            const component = Qt.createComponent("../../qml/LaunchDestination.qml")
            compare(component.status, Component.Ready, component.errorString())
            const destination = createTemporaryObject(component, root, Object.assign({
                width: root.width,
                height: root.height,
                windowReady: true,
                routesResolved: true,
                awaitingReveal: true
            }, properties))
            verify(destination !== null)
            splash.destinationReady = Qt.binding(() => destination.ready)
            goHomeSpy.target = destination
            goHomeSpy.clear()
            return destination
        }

        function test_directWorldWaitsForItsControls_data() {
            return [{ tag: "World", pageLoaderRoute: false },
                    { tag: "Feria", pageLoaderRoute: true }]
        }

        function test_directWorldWaitsForItsControls(data) {
            const splash = newSplash()
            const world = createTemporaryObject(localWorldLoader, root)
            newDestination(splash, { directRoute: data.pageLoaderRoute ? world : "Theatre", routeLoader: world })
            compare(finishSpy.count, 0)
            world.active = true
            tryCompare(world, "status", Loader.Ready)
            wait(30)
            compare(finishSpy.count, 0)
            world.item.shellTopBar.height = 64
            tryCompare(finishSpy, "count", 1, 500)
        }

        function test_failedDirectWorldCanReturnHome_data() {
            return [{ tag: "World", pageLoaderRoute: false },
                    { tag: "Feria", pageLoaderRoute: true }]
        }

        function test_failedDirectWorldCanReturnHome(data) {
            const splash = newSplash()
            const world = createTemporaryObject(localWorldLoader, root)
            const destination = newDestination(splash, { directRoute: data.pageLoaderRoute ? world : "Theatre", routeLoader: world })
            ignoreWarning(/.*missing-useful-launch-world.qml: (File not found|No such file or directory).*/)
            world.source = Qt.resolvedUrl("fixtures/missing-useful-launch-world.qml")
            world.active = true
            tryCompare(world, "status", Loader.Error)
            tryCompare(finishSpy, "count", 1, 500)
            const action = findChild(destination, "startupOpenHome")
            verify(action && action.visible)
            mouseClick(action)
            compare(goHomeSpy.count, 1)
        }

        function test_pendingDirectWorldHasABoundedWait() {
            const splash = newSplash()
            const destination = newDestination(splash, { directRoute: "Theatre" })
            compare(finishSpy.count, 0)
            tryCompare(finishSpy, "count", 1, 1800)
            verify(destination.focusFallback())
            keyClick(Qt.Key_Return)
            compare(goHomeSpy.count, 1)
        }

        function test_accountSurfaceCanSupersedePendingWorld() {
            const splash = newSplash()
            const account = newCarousel({ width: 0, active: false })
            const destination = newDestination(splash, {
                directRoute: "Theatre",
                accountSurface: account,
                routesResolved: false
            })
            wait(30)
            compare(finishSpy.count, 0)
            account.width = 700
            tryCompare(finishSpy, "count", 1, 500)
            verify(!findChild(destination, "startupOpenHome").visible)
        }

        function test_abandonedWorldCannotRevealNextRoute() {
            const splash = newSplash()
            const world = createTemporaryObject(localWorldLoader, root)
            const destination = newDestination(splash, { directRoute: "Theatre", routeLoader: world })
            world.active = true
            tryCompare(world, "status", Loader.Ready)
            destination.directRoute = ""
            destination.routeLoader = null
            world.item.shellTopBar.height = 64
            wait(30)
            compare(finishSpy.count, 0)
            destination.homeReady = true
            tryCompare(finishSpy, "count", 1, 500)
        }

        function earlyMediaHarness(splash, account) {
            const request = new XMLHttpRequest()
            request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
            request.send()
            const source = request.responseText.replace(/\r\n/g, "\n")
            const mediaState = source.match(/^    readonly property bool localMediaAvailable:[\s\S]+?(?=^    property var dockPickAudiobookReturn:)/m)
            const localMedia = source.match(/^    function openDroppedMedia\([\s\S]+?(?=^    function openNextToOpen\()/m)
            const abba = source.match(/^    Timer \{\n        id: abbaTimer\n[\s\S]+?^    \}/m)
            verify(mediaState && localMedia && abba, "Read the Main media entry points with QML_XHR_ALLOW_FILE_READ=1")

            // Execute Main's actual startup media wiring with transport and session substitutes.
            const body = [
                "import QtQuick",
                "Item { property Component shellComponent: Component { Item { id: win",
                "  required property Item boot; required property Item accountHost; property bool startupRoutesResolved: false",
                "  property var received: []; property bool immersiveOpen: received.length > 0",
                "  property alias abba: abbaTimer",
                "  function openLocalVideoSession(request) { received = received.concat(request.path) }",
                "  QtObject { id: localLaunch",
                "    function isDir(path) { return false }",
                "    function openAsync(paths) { win.received = win.received.concat(paths[0]) }",
                "  }",
                mediaState[0].replace(/\bLocalLaunch\b/g, "localLaunch"),
                localMedia[0].replace(/\bLocalLaunch\b/g, "localLaunch"),
                abba[0],
                "} } }"
            ].join("\n")
            const component = createTemporaryQmlObject(body, root, String(Qt.resolvedUrl("UsefulLaunchMediaExtract.qml")))
            return createTemporaryObject(component.shellComponent, root, { boot: splash, accountHost: account })
        }

        function test_earlyMediaWaitsForRevealAndAccount_data() {
            return [{ tag: "dropOverAccount", entry: "drop", first: "file:///early-drop.mkv" },
                    { tag: "dropOverHome", entry: "drop", first: "file:///early-drop.mkv", home: true },
                    { tag: "picker", entry: "picker", first: "file:///early-pick.epub" },
                    { tag: "abba", entry: "abba", first: "file:///early-abba.mkv" }]
        }

        function test_earlyMediaWaitsForRevealAndAccount(data) {
            const splash = newSplash()
            const account = newCarousel({ width: 0, active: false })
            const shell = earlyMediaHarness(splash, account)
            const destination = newDestination(splash, { accountSurface: account, routesResolved: false })
            shell.startupRoutesResolved = true
            account.visible = !data.home
            destination.homeReady = Qt.binding(() => !shell.immersiveOpen)
            if (data.entry === "drop")
                verify(shell.openDroppedMedia([data.first]))
            else if (data.entry === "picker")
                shell.openLocalMedia([data.first])
            else {
                shell.abba.path = data.first
                shell.abba.interval = 1
                shell.abba.start()
                tryCompare(shell.abba, "running", false)
            }
            compare(shell.received.length, 0, "An early media request would hide the destination under the splash")
            if (!data.home) {
                account.width = 700
                tryCompare(finishSpy, "count", 1, 500)
                compare(shell.received.length, 0, "Media waits while the account surface owns startup")
                shell.startupRoutesResolved = false
                account.visible = false
                compare(shell.received.length, 0, "Media waits until the startup route resolves")
                shell.startupRoutesResolved = true
            }
            destination.routesResolved = true
            tryCompare(finishSpy, "count", 1, 500)
            tryCompare(shell, "immersiveOpen", true)
            compare(shell.received, [data.first])
            compare(finishSpy.count, 1)
        }

        function makeContinueBoard() {
            const fixture = createTemporaryQmlObject(
                'import QtQuick; import "../../qml" as App; Column {' +
                '  width: 900; spacing: 32; property alias rail: rail; property alias hall: hall;' +
                '  Item { width: parent.width; height: 100 }' +
                '  App.HomeContinueRail { id: rail; width: parent.width; foreground: true;' +
                '    contents: Component { Item {' +
                '      Repeater { objectName: "continueDelegates"; model: rail.rows; delegate: Item {} }' +
                '    } } }' +
                '  Item { id: hall; width: parent.width; height: 96 }' +
                '}', root, String(Qt.resolvedUrl("useful-launch-continue-board.qml")))
            verify(fixture !== null)
            return fixture
        }

        function test_continueGeometryDoesNotShiftAfterReveal_data() {
            return [{ tag: "empty", rows: [], height: 0 },
                    { tag: "populated", rows: [{ id: "book-a" }], height: 266 }]
        }

        function test_continueGeometryDoesNotShiftAfterReveal(data) {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root)
            board.rail.progressOwner = profile
            compare(board.rail.layoutReady, false)
            profile.homeContinueRows = data.rows
            profile.homeContinueSnapshotRevision = profile.revision
            tryCompare(board.rail, "layoutReady", true)
            compare(board.rail.height, data.height)
            tryCompare(board.hall, "y", data.height ? 430 : 132)
            const revealedHallY = board.hall.y
            board.rail.revealed = true
            if (data.height)
                tryVerify(() => !!board.rail.item, 900)
            else
                compare(board.rail.item, null)
            compare(board.hall.y, revealedHallY)
        }

        function test_lateContinueUsesReservedGeometry_data() {
            return [{ tag: "empty", rows: [] },
                    { tag: "populated", rows: [{ id: "book-a" }] }]
        }

        function test_lateContinueUsesReservedGeometry(data) {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root)
            board.rail.progressOwner = profile
            tryCompare(board.rail, "layoutReady", true, 1100)
            tryCompare(board.hall, "y", 430)
            board.rail.revealed = true
            profile.homeContinueRows = data.rows
            profile.homeContinueSnapshotRevision = profile.revision
            if (data.rows.length)
                tryVerify(() => !!board.rail.item, 900)
            else
                compare(board.rail.item, null)
            compare(board.hall.y, 430)
        }

        function test_continueWaitsForForegroundAndReservesOnALateHomeEntry() {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root)
            board.rail.foreground = false
            board.rail.revealed = true
            board.rail.progressOwner = profile
            compare(profile.requests, 0)
            board.rail.foreground = true
            compare(profile.requests, 1)
            tryCompare(board.hall, "y", 430)
            profile.homeContinueSnapshotRevision = profile.revision
            compare(board.hall.y, 430)

            board.rail.foreground = false
            board.rail.foreground = true
            tryCompare(board.hall, "y", 132)
        }

        function test_returnWithStaleContinueKeepsHallGeometry_data() {
            return [{ tag: "emptyToPopulated", initial: [], refreshed: [{ id: "first-title" }] },
                    { tag: "populatedToEmpty", initial: [{ id: "finished-title" }], refreshed: [] }]
        }

        function test_returnWithStaleContinueKeepsHallGeometry(data) {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root,
                { homeContinueSnapshotRevision: 0, homeContinueRows: data.initial })
            board.rail.progressOwner = profile
            board.rail.revealed = true
            tryCompare(board.hall, "y", data.initial.length ? 430 : 132)

            board.rail.foreground = false
            const previousRequests = profile.requests
            profile.revision++
            profile.changed()
            compare(profile.requests, previousRequests)
            board.rail.foreground = true
            compare(profile.requests, previousRequests + 1)
            compare(board.rail.rows.length, data.initial.length)
            tryCompare(board.hall, "y", 430)

            profile.homeContinueRows = data.refreshed
            profile.homeContinueSnapshotRevision = profile.revision
            board.forceLayout()
            compare(board.hall.y, data.refreshed.length ? 430 : 132)   // an empty result collapses at once
            compare(board.rail.rows.length, data.refreshed.length)

            board.rail.foreground = false
            board.rail.foreground = true
            tryCompare(board.hall, "y", data.refreshed.length ? 430 : 132)
        }

        function test_continueIgnoresResultsUntilHomeReturns_data() {
            return [{ tag: "replacement", refreshed: [{ id: "new-title" }] },
                    { tag: "empty", refreshed: [] }]
        }

        function test_continueIgnoresResultsUntilHomeReturns(data) {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root,
                { homeContinueSnapshotRevision: 0, homeContinueRows: [{ id: "retained-title" }] })
            board.rail.progressOwner = profile
            board.rail.revealed = true
            tryVerify(() => !!board.rail.item, 900)
            const retainedRail = board.rail.item
            const delegates = findChild(retainedRail, "continueDelegates")
            tryVerify(() => !!delegates.itemAt(0))
            const retainedDelegate = delegates.itemAt(0)
            profile.revision++
            profile.changed()

            board.rail.foreground = false
            profile.homeContinueRows = data.refreshed
            profile.homeContinueSnapshotRevision = profile.revision
            compare(board.rail.item, retainedRail)
            compare(delegates.itemAt(0), retainedDelegate)
            compare(board.rail.rows.length, 1)
            compare(board.rail.rows[0].id, "retained-title")

            board.rail.foreground = true
            compare(board.rail.rows.length, data.refreshed.length)
            if (data.refreshed.length)
                compare(board.rail.rows[0].id, "new-title")
            board.forceLayout()
            compare(board.hall.y, data.refreshed.length ? 430 : 132)
        }

        function test_activeContinueChangesUpdateTheRail() {
            const board = makeContinueBoard()
            const profile = createTemporaryObject(continueProfile, root, { homeContinueSnapshotRevision: 0 })
            board.rail.progressOwner = profile
            board.rail.revealed = true
            tryCompare(board.hall, "y", 132)

            profile.revision++
            profile.changed()
            compare(board.hall.y, 132)
            profile.homeContinueRows = [{ id: "new-title" }]
            profile.homeContinueSnapshotRevision = profile.revision
            tryCompare(board.hall, "y", 430)

            profile.revision++
            profile.changed()
            profile.homeContinueRows = []
            profile.homeContinueSnapshotRevision = profile.revision
            tryCompare(board.hall, "y", 132)
        }

        function test_continueOwnerChangeClearsThePreviousRail_data() {
            return [{ tag: "foreground", foreground: true }, { tag: "hidden", foreground: false }]
        }

        function test_continueOwnerChangeClearsThePreviousRail(data) {
            const board = makeContinueBoard()
            const populated = createTemporaryObject(continueProfile, root,
                { homeContinueSnapshotRevision: 0, homeContinueRows: [{ id: "previous-profile" }] })
            const empty = createTemporaryObject(continueProfile, root, { homeContinueSnapshotRevision: 0 })
            board.rail.progressOwner = populated
            board.rail.revealed = true
            tryVerify(() => !!board.rail.item, 900)
            board.rail.foreground = data.foreground
            board.rail.progressOwner = empty
            compare(board.rail.rows.length, 0)
            tryCompare(board.rail, "item", null)
            tryCompare(board.hall, "y", 132)
        }

        function test_readinessIsRecheckedAndFinishIsEmittedOnce() {
            const splash = newSplash()
            verify("destinationReady" in splash, "Splash must follow the current destination")
            splash.destinationReady = true
            splash.destinationReady = false
            wait(30)
            compare(finishSpy.count, 0)
            splash.destinationReady = true
            tryCompare(finishSpy, "count", 1, 600)
            splash.destinationReady = false
            splash.destinationReady = true
            splash.complete()
            wait(30)
            compare(finishSpy.count, 1)
        }
    }
}
