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
        id: carouselWindow

        Window {
            id: host
            required property real gutter
            required property bool androidHost
            readonly property alias narrowPortrait: layout.narrowPortrait
            property alias carousel: vinylCarousel
            property alias homeViewport: homeViewport
            property alias followingSection: followingSection

            UI.AdaptiveLayout {
                id: layout
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }

            Flickable {
                id: homeViewport
                anchors.fill: parent
                contentWidth: width
                contentHeight: height + 400
                flickableDirection: Flickable.VerticalFlick

                Column {
                    x: host.gutter
                    width: homeViewport.width - 2 * host.gutter
                    spacing: 32

                    UI.HomeWidgetCarousel {
                        id: vinylCarousel
                        width: parent.width
                        backdrop: null
                        vinylEnabled: true
                        currentIndex: 3
                        reducedMotion: true
                        inViewport: false
                    }
                    Item { id: followingSection; height: 52; width: parent.width }
                }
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
            failOnWarning(/.*(ReferenceError|TypeError|Cannot assign|Unable to assign|binding loop|anchor loop).*/i)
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

        function test_ambient_artwork_follows_widget_and_chart_changes() {
            const cover = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg"))
            const still = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg"))
            carousel.vinylEnabled = true
            carousel.mangaBooks = [{cover:cover, c1:"#532f49", c2:"#1d121b"}]
            carousel.active = true
            carousel.inViewport = true
            widget(0, "homeWidgetTankoban")
            tryCompare(carousel, "slideArtwork", cover)
            carousel.selectPage(1, false)
            const theatre = widget(1, "homeWidgetTheatre")
            theatre.stills = [{art:still, title:"Film", lane:"Movies", c1:"#33445d", c2:"#0c1118"}]
            tryCompare(carousel, "slideArtwork", still)
            carousel.selectPage(2, false)
            const desk = widget(2, "biblioHomeReadingDesk")
            desk.audioChart = [{cover:still, title:"Audio"}]
            tryCompare(carousel, "slideArtwork", still)
            desk.chart = [{cover:cover, title:"Book"}]
            tryCompare(carousel, "slideArtwork", cover)
            carousel.selectPage(3, false)
            const vinyl = widget(3, "vinylHomeWidget")
            tryVerify(() => carousel.slideArtwork.length > 0)
            compare(carousel.slideArtwork, String(vinyl.coverUrl(3)))
            carousel.inViewport = false
            compare(carousel.slideArtwork, "")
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

        function test_mouse_drag_moves_the_slide_and_never_opens_it() {
            carousel.active = true
            carousel.reducedMotion = false
            widget(0, "homeWidgetTankoban")
            const y = 170
            mousePress(carousel, 500, y)
            for (let x = 490; x >= 380; x -= 10) mouseMove(carousel, x, y, 8)
            verify(carousel.slideOffset < -60, "the slide follows the mouse: " + carousel.slideOffset)
            mouseRelease(carousel, 380, y)
            widget(1, "homeWidgetTheatre")
            tryCompare(carousel, "slideOffset", 0)
            compare(worldSpy.count, 0)

            mousePress(carousel, 300, y)
            for (let x = 310; x <= 420; x += 10) mouseMove(carousel, x, y, 8)
            mouseRelease(carousel, 420, y)
            widget(0, "homeWidgetTankoban")
            tryCompare(carousel, "slideOffset", 0)

            mousePress(carousel, 300, y)
            for (let x = 295; x >= 270; x -= 5) mouseMove(carousel, x, y, 8)
            mouseRelease(carousel, 270, y)
            tryCompare(carousel, "slideOffset", 0)
            compare(carousel.currentIndex, 0, "a small nudge springs back")
            compare(worldSpy.count, 0)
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
            const host = createTemporaryObject(carouselWindow, test, {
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

        function test_biblio_long_titles_fit_the_portrait_carousel_data() {
            return [
                {tag: "390", width: 390, height: 844},
                {tag: "413", width: 413, height: 924},
                {tag: "wide-portrait", width: 560, height: 1100}
            ]
        }

        function test_biblio_long_titles_fit_the_portrait_carousel(data) {
            let loadBook, loadAudio
            BiblioApi.loadBiblio = done => { loadBook = done }
            BiblioApi.loadAudiobookChart = done => { loadAudio = done }
            const host = createTemporaryObject(carouselWindow, test, {
                width: data.width, height: data.height, gutter: 14, androidHost: true
            })
            verify(host)
            host.show()
            host.requestActivate()
            const liveCarousel = host.carousel
            const liveScene = findChild(liveCarousel, "homeWidgetScene")
            const firstDot = findChild(liveCarousel, "homeWidgetPage_0")
            const pager = firstDot.parent
            tryCompare(liveCarousel, "width", data.width - 28)
            function comparePagerToCard() {
                tryVerify(() => pager.y === liveScene.item.height
                    && host.followingSection.y === pager.y + pager.height + 32)
                compare(firstDot.mapToItem(liveCarousel, 0, firstDot.height / 2).y, pager.y + 22)
            }
            const scenes = ["homeWidgetTankoban", "homeWidgetTheatre", "biblioHomeReadingDesk", "vinylHomeWidget"]
            const cardHeights = []
            for (const index of [0, 1, 3, 2]) {
                liveCarousel.selectPage(index, false)
                tryVerify(() => liveScene.status === Loader.Ready && liveScene.item.objectName === scenes[index])
                comparePagerToCard()
                cardHeights[index] = liveScene.item.height
            }

            const desk = liveScene.item
            compare(findChild(desk, "biblioHomeWidgetScroll"), null)
            const bookTitle = findChild(desk, "biblioHomeBookTitle")
            const audioTitle = findChild(desk, "biblioHomeAudiobookTitle")
            compare(bookTitle.text, "Loading chart…")
            verify(loadBook && loadAudio)
            const reportedBook = "Sunrise on the Reaping (The Hunger Games)"
            const reportedAudio = "The Calamity Club: A Novel"
            loadBook({top: [{title: reportedBook, author: "Suzanne Collins"}]}, false)
            loadAudio([{title: reportedAudio, author: "Kathryn Stockett", audiobookWorkId: "long-chart-book"}], false)
            tryCompare(bookTitle, "text", reportedBook)
            tryCompare(audioTitle, "text", reportedAudio)
            compare(bookTitle.font.pixelSize, 15)
            compare(audioTitle.font.pixelSize, 15)
            comparePagerToCard()
            const reportedChartHeight = desk.height

            const bookCover = findChild(desk, "biblioHomeBookCover")
            const audioCover = findChild(desk, "biblioHomeAudiobookCover")
            const browse = findChild(desk, "biblioHomeBrowseAudiobooks")
            const genres = [0, 1, 2, 3].map(index => findChild(desk, "biblioHomeGenre_" + index))
            verify(!browse || !browse.visible)
            verify(genres.every(genre => !genre || !genre.visible))
            function insideCard(item) {
                if (!item || !item.visible)
                    return false
                const rect = item.mapToItem(desk, Qt.rect(0, 0, item.width, item.height))
                return rect.x >= 0 && rect.y >= 0 && rect.x + rect.width <= desk.width
                    && rect.y + rect.height <= desk.height
            }
            const parts = [bookCover, audioCover, bookTitle, audioTitle]
            tryVerify(() => parts.every(insideCard))

            audiobookSpy.target = liveCarousel
            mouseClick(audioCover)
            tryCompare(audiobookSpy, "count", 1)
            compare(audiobookSpy.signalArguments[0][0].audiobookWorkId, "long-chart-book")

            worldSpy.target = liveCarousel
            bookCover.forceActiveFocus(Qt.TabFocusReason)
            tryCompare(bookCover, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(worldSpy, "count", 1)
            compare(Array.from(worldSpy.signalArguments[0]), ["Biblio", ""])

            const extendedTitle = reportedAudio + " (The Complete Unabridged Recording with Bonus Author Commentary)"
            desk.audioChart = [{title: extendedTitle, author: "Kathryn Stockett", audiobookWorkId: "long-chart-book"}]
            tryCompare(audioTitle, "text", extendedTitle)
            tryVerify(() => parts.every(insideCard))
            comparePagerToCard()

            const finger = touchEvent(desk)
            finger.press(0, desk, 110, 210).commit()
            finger.move(0, desk, 110, 174).commit()
            finger.move(0, desk, 110, 90).commit()
            finger.release(0, desk, 110, 84).commit()
            tryVerify(() => host.homeViewport.contentY > 24)
            compare(liveCarousel.currentIndex, 2)
            host.homeViewport.cancelFlick()
            host.homeViewport.contentY = 0

            finger.press(0, desk, 250, 120).commit()
            finger.move(0, desk, 212, 120).commit()
            finger.move(0, desk, 110, 120).commit()
            finger.release(0, desk, 90, 120).commit()
            tryCompare(liveCarousel, "currentIndex", 3)
            tryVerify(() => liveScene.status === Loader.Ready && liveScene.item.objectName === scenes[3])
            compare(host.homeViewport.contentY, 0)
            comparePagerToCard()
            compare(pager.y, cardHeights[3])

            liveCarousel.selectPage(2, false)
            tryVerify(() => liveScene.status === Loader.Ready && liveScene.item.objectName === scenes[2])
            loadBook({top: [{title: reportedBook, author: "Suzanne Collins"}]}, false)
            loadAudio([{title: reportedAudio, author: "Kathryn Stockett"}], false)
            const returnedTitle = findChild(liveScene.item, "biblioHomeAudiobookTitle")
            tryCompare(returnedTitle, "text", reportedAudio)
            tryCompare(liveScene.item, "height", reportedChartHeight)
            comparePagerToCard()
        }

        function test_live_widget_actions_are_forwarded() {
            carousel.active = true
            widget(0, "homeWidgetTankoban").bookClicked("comics", 0)
            carousel.currentIndex = 1
            widget(1, "homeWidgetTheatre").clicked()
            carousel.currentIndex = 2
            const desk = widget(2, "biblioHomeReadingDesk")
            mouseClick(findChild(desk, "biblioHomeAudiobookCover"))
            const browse = findChild(desk, "biblioHomeBrowseAudiobooks")
            verify(browse && browse.visible)
            mouseClick(browse)
            const romance = findChild(desk, "biblioHomeGenre_3")
            verify(romance && romance.visible)
            mouseClick(romance)
            compare(worldSpy.signalArguments.map(args => Array.from(args)),
                    [["Tankoban", ""], ["Theatre", ""], ["Biblio", "audiobooks"]])
            compare(audiobookSpy.signalArguments[0][0].audiobookWorkId, "book-fixture")
            compare(Array.from(genreSpy.signalArguments[0]), ["Romance"])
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
