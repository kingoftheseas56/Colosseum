import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as UI
import "../../qml/BiblioApi.js" as BiblioApi
import "../../qml/TheatreApi.js" as TheatreApi

Item {
    width: 1180
    height: 860

    Flickable {
        id: viewport
        anchors.fill: parent
        contentHeight: height + 400
        flickableDirection: Flickable.VerticalFlick
    }

    Component {
        id: carouselComponent

        UI.HomeWidgetCarousel {
            width: 1180
            backdrop: null
            active: false
            reducedMotion: true
            inViewport: false
        }
    }

    Component {
        id: splashComponent

        UI.BootSplashPresentation {
            width: 1180
            height: 860
            reducedMotion: true
        }
    }

    Component {
        id: vinylCarouselWindow

        Window {
            id: host
            required property real gutter
            required property bool androidHost
            readonly property alias narrowPortrait: layout.narrowPortrait
            property alias carousel: vinylCarousel

            UI.AdaptiveLayout {
                id: layout
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }

            UI.HomeWidgetCarousel {
                id: vinylCarousel
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - 2 * host.gutter
                backdrop: null
                vinylEnabled: true
                currentIndex: 3
                reducedMotion: true
                inViewport: false
            }
        }
    }

    TestCase {
        id: test
        name: "HomeWidgetCarousel"
        when: windowShown

        property var carousel
        property var scene
        property var rotation
        property var originalBookDispatcher
        property var originalAudioDispatcher
        property int theatreRequests: 0
        property int theatreCancellations: 0
        property bool holdTheatreRequests: false

        SignalSpy { id: worldSpy; signalName: "worldRequested" }
        SignalSpy { id: audiobookSpy; signalName: "audiobookPicked" }
        SignalSpy { id: genreSpy; signalName: "genrePicked" }

        function init() {
            failOnWarning(/.*(ReferenceError|TypeError|Cannot assign|Unable to assign|binding loop).*/i)
            theatreRequests = 0
            theatreCancellations = 0
            holdTheatreRequests = false
            TheatreApi.setRequestAdapter(function(url, done) {
                test.theatreRequests++
                if (!test.holdTheatreRequests) {
                    if (url.indexOf("/top/anime") >= 0)
                        done({ data: [{ mal_id: 1, title: "Fixture anime" }] })
                    else
                        done({ metas: [{ id: "tt-fixture", name: "Fixture movie or show" }] })
                }
                return function() { test.theatreCancellations++ }
            })
            originalBookDispatcher = BiblioApi.loadBiblio
            originalAudioDispatcher = BiblioApi.loadAudiobookChart
            BiblioApi.loadBiblio = function(done) {
                done({ top: [{ title: "Fixture ebook" }] }, false)
            }
            BiblioApi.loadAudiobookChart = function(done) {
                done([{ title: "Fixture audio", audiobookWorkId: "book-fixture" }], false)
            }
            viewport.contentY = 0
            carousel = createTemporaryObject(carouselComponent, viewport.contentItem)
            verify(carousel !== null)
            scene = findChild(carousel, "homeWidgetScene")
            rotation = findChild(carousel, "homeWidgetAutoAdvance")
            worldSpy.target = carousel
            audiobookSpy.target = carousel
            genreSpy.target = carousel
            worldSpy.clear()
            audiobookSpy.clear()
            genreSpy.clear()
        }

        function cleanup() {
            carousel.active = false
            TheatreApi.resetRequestAdapter()
            TheatreApi.resetLiveCaches()
            BiblioApi.loadBiblio = originalBookDispatcher
            BiblioApi.loadAudiobookChart = originalAudioDispatcher
        }

        function widget(index, name) {
            tryCompare(carousel, "currentIndex", index)
            tryVerify(() => scene.status === Loader.Ready && scene.item.objectName === name)
            return scene.item
        }

        function pageControl(index) {
            return findChild(carousel, "homeWidgetPage_" + index)
        }

        function test_auto_advance_cycles_without_taking_pager_focus() {
            carousel.vinylEnabled = true
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            mouseMove(viewport, 10, 750)
            const initialPager = pageControl(0)
            initialPager.forceActiveFocus(Qt.TabFocusReason)
            verify(initialPager.activeFocus)
            rotation.interval = 240
            carousel.inViewport = true
            carousel.reducedMotion = false

            widget(1, "homeWidgetTheatre")
            widget(2, "biblioHomeReadingDesk")
            widget(3, "vinylHomeWidget")
            widget(0, "homeWidgetTankoban")
            verify(initialPager.activeFocus)
        }

        function test_auto_advance_respects_visibility_and_motion_settings() {
            mouseMove(viewport, 10, 750)
            rotation.interval = 180
            carousel.inViewport = true
            carousel.reducedMotion = false
            compare(rotation.running, false)
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            tryCompare(rotation, "running", true)

            carousel.reducedMotion = true
            compare(rotation.running, false)
            carousel.inViewport = false
            carousel.reducedMotion = false
            compare(rotation.running, false)
            wait(240)
            compare(carousel.currentIndex, 0)

            carousel.visible = false
            carousel.inViewport = true
            compare(rotation.running, false)
            carousel.visible = true
            widget(1, "homeWidgetTheatre")
            carousel.active = false
            compare(rotation.running, false)
            tryCompare(scene, "item", null)
        }

        function test_auto_advance_pauses_for_focused_widget_and_hover() {
            carousel.active = true
            carousel.currentIndex = 2
            const desk = widget(2, "biblioHomeReadingDesk")
            const action = findChild(desk, "biblioHomeBrowseAudiobooks")
            mouseMove(viewport, 10, 750)
            action.forceActiveFocus(Qt.TabFocusReason)
            verify(action.activeFocus)
            rotation.interval = 220
            carousel.inViewport = true
            carousel.reducedMotion = false
            compare(rotation.running, false)
            wait(270)
            compare(scene.item, desk)

            mouseMove(scene, 8, 150)
            viewport.forceActiveFocus(Qt.TabFocusReason)
            compare(rotation.running, false)
            wait(270)
            compare(scene.item, desk)
            mouseMove(viewport, 10, 750)
            widget(0, "homeWidgetTankoban")
            verify(viewport.activeFocus)
        }

        function test_auto_advance_waits_for_touch_and_restarts_after_manual_selection() {
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            mouseMove(viewport, 10, 750)
            rotation.interval = 420
            carousel.inViewport = true
            carousel.reducedMotion = false
            tryCompare(rotation, "running", true)

            const finger = touchEvent(scene)
            finger.press(0, scene, 8, 150).commit()
            tryCompare(rotation, "running", false)
            wait(480)
            compare(carousel.currentIndex, 0)
            finger.release(0, scene, 8, 150).commit()
            tryCompare(rotation, "running", true)

            pageControl(0).forceActiveFocus()
            wait(260)
            keyClick(Qt.Key_Right)
            widget(1, "homeWidgetTheatre")
            wait(260)
            compare(carousel.currentIndex, 1)
            widget(2, "biblioHomeReadingDesk")
        }

        function test_only_selected_widget_loads() {
            holdTheatreRequests = true
            compare(scene.item, null)
            compare(theatreRequests, 0)
            const reservedHeight = carousel.height
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            compare(carousel.height, reservedHeight)
            compare(theatreRequests, 0)
            compare(findChild(carousel, "biblioHomeReadingDesk"), null)
            compare(findChild(carousel, "vinylHomeWidget"), null)

            mouseClick(pageControl(1))
            widget(1, "homeWidgetTheatre")
            compare(findChild(carousel, "homeWidgetTankoban"), null)
            compare(theatreRequests, 3)
            mouseClick(pageControl(2))
            widget(2, "biblioHomeReadingDesk")
            compare(findChild(carousel, "homeWidgetTheatre"), null)
            tryCompare(test, "theatreCancellations", 3)
            carousel.active = false
            tryCompare(scene, "item", null)
        }

        function test_touch_selection_and_horizontal_swipe() {
            carousel.width = 320
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            verify(carousel.height < 320)
            const dots = pageControl(1)
            touchEvent(dots).press(0, dots, 22, 22).commit()
            touchEvent(dots).release(0, dots, 22, 22).commit()
            widget(1, "homeWidgetTheatre")

            const finger = touchEvent(scene)
            finger.press(0, scene, 240, 170).commit()
            wait(20)
            finger.move(0, scene, 208, 170).commit()
            wait(20)
            finger.move(0, scene, 120, 170).commit()
            wait(20)
            finger.release(0, scene, 100, 170).commit()
            widget(2, "biblioHomeReadingDesk")
            verify(carousel.height < 560)
            compare(worldSpy.count, 0)

            finger.press(0, scene, 150, 200).commit()
            wait(20)
            finger.move(0, scene, 150, 160).commit()
            wait(20)
            finger.move(0, scene, 150, 80).commit()
            wait(20)
            finger.release(0, scene, 150, 60).commit()
            tryVerify(() => viewport.contentY > 30)
            compare(carousel.currentIndex, 2)
        }

        function test_tankoban_covers_fit_the_compact_widget() {
            carousel.mangaBooks = Array(5).fill({ title: "Fixture manga", cover: "",
                                                c1: "#634965", c2: "#251c40" })
            carousel.active = true
            const shelf = widget(0, "homeWidgetTankoban")
            for (const width of [320, 599, 1180]) {
                carousel.width = width
                const outerCover = findChild(shelf, "coverFanCard_0")
                const coverBounds = outerCover.mapToItem(shelf, Qt.rect(0, 0, outerCover.width, outerCover.height))
                verify(shelf.coverH < shelf.coverW * 1.6)
                verify(coverBounds.y + coverBounds.height <= shelf.height)
            }
        }

        function test_keyboard_pager_and_optional_vinyl() {
            carousel.active = true
            widget(0, "homeWidgetTankoban")
            compare(carousel.widgetCount, 3)
            compare(pageControl(3), null)
            verify(pageControl(0).activeFocusOnTab)
            verify(!pageControl(1).activeFocusOnTab)
            pageControl(0).forceActiveFocus()
            keyClick(Qt.Key_Left)
            widget(2, "biblioHomeReadingDesk")
            verify(pageControl(2).activeFocus)

            carousel.vinylEnabled = true
            compare(carousel.widgetCount, 4)
            pageControl(2).forceActiveFocus()
            keyClick(Qt.Key_Right)
            widget(3, "vinylHomeWidget")
            verify(pageControl(3).activeFocus)
            const action = findChild(scene.item, "vinylHomeOpenAction")
            action.forceActiveFocus()
            keyClick(Qt.Key_Select)
            compare(Array.from(worldSpy.signalArguments[0]), ["Vinyl", ""])

            carousel.vinylEnabled = false
            widget(0, "homeWidgetTankoban")
            compare(pageControl(3), null)
        }

        function test_vinyl_caption_has_room_in_portrait_data() {
            return [
                {tag: "390", width: 390, height: 844, gutter: 14, phone: true, portrait: true},
                {tag: "413", width: 413, height: 924, gutter: 14, phone: true, portrait: true},
                {tag: "landscape", width: 844, height: 390, gutter: 54, phone: true, portrait: false},
                {tag: "desktop", width: 1280, height: 720, gutter: 54, phone: false, portrait: false}
            ]
        }

        function test_vinyl_caption_has_room_in_portrait(data) {
            const host = createTemporaryObject(vinylCarouselWindow, test, {
                width: data.width, height: data.height, gutter: data.gutter, androidHost: data.phone
            })
            verify(host)
            host.show()
            const vinylScene = findChild(host.carousel, "homeWidgetScene")
            tryCompare(vinylScene, "status", Loader.Ready)
            const vinyl = vinylScene.item
            const deck = findChild(vinyl, "vinylHomeDeck")
            const caption = findChild(vinyl, "vinylHomeAlbumCaption")
            const lip = findChild(vinyl, "vinylHomeDeckFrontLip")
            verify(deck && caption && lip)
            compare(vinyl.width, data.width - 2 * data.gutter)
            compare(vinyl.portraitHome, data.portrait)
            if (!data.portrait) {
                compare(vinyl.height, vinyl.dimension(305, 350))
                compare(deck.height, vinyl.dimension(187, 244))
                return
            }
            compare(caption.children[0].font.pixelSize, 13)
            compare(caption.children[1].font.pixelSize, 11)
            verify(caption.y + caption.height + 4 <= lip.y + 0.5)
            verify(deck.y + deck.height <= vinyl.height)
            const action = findChild(vinyl, "vinylHomeOpenAction")
            worldSpy.target = host.carousel
            worldSpy.clear()
            mouseClick(action)
            tryCompare(worldSpy, "count", 1)
            compare(Array.from(worldSpy.signalArguments[0]), ["Vinyl", ""])
        }

        function test_live_widget_actions_are_forwarded() {
            carousel.active = true
            widget(0, "homeWidgetTankoban").bookClicked("comics", 0)
            carousel.currentIndex = 1
            widget(1, "homeWidgetTheatre").clicked()
            carousel.currentIndex = 2
            const desk = widget(2, "biblioHomeReadingDesk")
            mouseClick(findChild(desk, "biblioHomeAudiobookCover"))
            mouseClick(findChild(desk, "biblioHomeBrowseAudiobooks"))
            desk.genrePicked("Fantasy")
            compare(worldSpy.signalArguments.map(args => Array.from(args)),
                    [["Tankoban", ""], ["Theatre", ""], ["Biblio", "audiobooks"]])
            compare(audiobookSpy.signalArguments[0][0].audiobookWorkId, "book-fixture")
            compare(Array.from(genreSpy.signalArguments[0]), ["Fantasy"])
        }

        function test_splash_retains_its_scene_order() {
            const splash = createTemporaryObject(splashComponent, test.parent)
            verify(splash !== null)
            compare(splash.sceneIndex, 1)
            splash.sceneOffset = 1
            compare(splash.sceneIndex, 2)
            splash.sceneOffset = 2
            compare(splash.sceneIndex, 3)
            splash.sceneOffset = 3
            compare(splash.sceneIndex, 1)
            splash.sceneOffset = 0
            splash.includeVinyl = true
            compare(splash.sceneIndex, 0)
            tryVerify(() => findChild(splash, "vinylHomeWidget") !== null)
            const vinyl = findChild(splash, "vinylHomeWidget")
            compare(vinyl.loadingPresentation, true)
            compare(vinyl.compactPresentation, false)
        }
    }
}
