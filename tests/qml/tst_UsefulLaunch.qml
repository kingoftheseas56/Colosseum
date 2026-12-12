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

        function test_directWorldWaitsForItsControls() {
            const splash = newSplash()
            const world = createTemporaryObject(localWorldLoader, root)
            newDestination(splash, { directRoute: "Theatre", routeLoader: world })
            compare(finishSpy.count, 0)
            world.active = true
            tryCompare(world, "status", Loader.Ready)
            wait(30)
            compare(finishSpy.count, 0)
            world.item.shellTopBar.height = 64
            tryCompare(finishSpy, "count", 1, 500)
        }

        function test_failedDirectWorldCanReturnHome() {
            const splash = newSplash()
            const world = createTemporaryObject(localWorldLoader, root)
            const destination = newDestination(splash, { directRoute: "Theatre", routeLoader: world })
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
