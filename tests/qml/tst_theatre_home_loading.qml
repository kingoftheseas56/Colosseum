import QtQuick
import QtTest
import "../../qml" as UI
import "../../qml/TheatreApi.js" as TheatreApi

Item {
    width: 1180
    height: 860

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

    TestCase {
        id: test
        name: "TheatreHomeLoading"
        when: windowShown
        property var carousel
        property var scene
        property var rotation
        property var requests: []
        readonly property string art: String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-tide.jpg"))

        function init() {
            failOnWarning(/.*(ReferenceError|TypeError|Cannot assign|Unable to assign|binding loop).*/i)
            TheatreApi.resetLiveCaches()
            requests = []
            TheatreApi.setRequestAdapter(function(url, done) {
                const request = { url: url, done: done, cancelled: false }
                test.requests.push(request)
                return function() { request.cancelled = true }
            })
            carousel = createTemporaryObject(carouselComponent, test.parent)
            verify(carousel !== null)
            scene = findChild(carousel, "homeWidgetScene")
            rotation = findChild(carousel, "homeWidgetAutoAdvance")
            carousel.currentIndex = 1
            carousel.active = true
            tryVerify(() => scene.status === Loader.Ready && scene.item.objectName === "homeWidgetTheatre")
            compare(requests.length, 3)
        }

        function cleanup() {
            carousel.active = false
            tryCompare(scene, "item", null)
            TheatreApi.resetRequestAdapter()
            TheatreApi.resetLiveCaches()
        }

        function replyMovie() {
            const movie = requests.find(request => request.url.indexOf("/catalog/movie/") >= 0)
            verify(movie !== undefined)
            movie.done({ metas: [{ id: "tt-fixture", name: "Movie fixture", type: "movie",
                                  poster: art, background: art }] })
        }

        function findArtwork(item) {
            if (String(item.source) === art && item.status !== undefined)
                return item
            for (const child of item.children || []) {
                const image = findArtwork(child)
                if (image) return image
            }
            return null
        }

        function test_successful_lane_renders_before_other_sources_data() {
            return [{ tag: "desktop", width: 1180 }, { tag: "phone", width: 360 }]
        }

        function test_successful_lane_renders_before_other_sources(data) {
            carousel.width = data.width
            replyMovie()
            compare(scene.item.stills.length, 1, "A waiting anime source must not hide a completed movie")
            compare(scene.item.stills[0].title, "Movie fixture")
            tryVerify(() => findArtwork(scene.item) !== null)
            const image = findArtwork(scene.item)
            tryCompare(image, "status", Image.Ready)
            verify(image.width > 0 && image.height > 0)
        }

        function test_rotation_waits_for_first_lane() {
            rotation.interval = 100
            mouseMove(test.parent, 1100, 800)
            carousel.inViewport = true
            carousel.reducedMotion = false
            wait(250)
            compare(carousel.currentIndex, 1, "Rotation must not cancel the reel before its first response")
            replyMovie()
            tryCompare(carousel, "currentIndex", 2)
        }

        function test_failed_sources_release_rotation() {
            TheatreApi.setRequestAdapter(function(url, done) { done(null) })
            // Complete the three in-flight requests; their fallback requests now fail too.
            for (const request of requests.slice()) request.done(null)
            rotation.interval = 100
            mouseMove(test.parent, 1100, 800)
            carousel.inViewport = true
            carousel.reducedMotion = false
            tryCompare(carousel, "currentIndex", 2)
        }
    }
}
