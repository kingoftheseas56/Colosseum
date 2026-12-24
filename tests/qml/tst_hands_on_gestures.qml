import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

// Poster walls follow a mouse or finger; the four One Piece charts zoom by pinch and wheel.
Item {
Window {
    id: win
    width: 1280
    height: 720
    visible: true
    property bool narrowPortrait: false

    Component {
        id: wallComponent
        Flickable {
            anchors.fill: parent
            contentHeight: 2000
            property alias cinema: wall
            App.WizardingCinema {
                id: wall
                width: parent.width
                textFamily: "Georgia"
                reducedMotion: true
                films: []
                filmGroups: [{ title: "Dexter", items: Array.from({ length: 8 }, (_, i) =>
                    ({ id: "s" + i, title: "Season " + (i + 1), cover: "" })) }]
                wall: ""
                compactWall: ""
                viewportHeight: 720
            }
        }
    }
    Component { id: eastBlue; App.OnePieceEastBlueAtlas { anchors.fill: parent; reducedMotion: true } }
    Component { id: paradise; App.OnePieceParadiseAtlas { anchors.fill: parent; reducedMotion: true } }
    Component { id: newWorld; App.OnePieceNewWorldAtlas { anchors.fill: parent; reducedMotion: true } }
    Component { id: finalSea; App.OnePieceFinalSeaAtlas { anchors.fill: parent; reducedMotion: true } }
    SignalSpy { id: opened; signalName: "filmRequested" }

    TestCase {
        id: test
        name: "HandsOnGestures"
        when: win.visible

        function init() { win.narrowPortrait = false; win.width = 1280; win.height = 720 }

        function makeWall() {
            const page = createTemporaryObject(wallComponent, win.contentItem)
            verify(page)
            waitForRendering(page)
            opened.target = page.cinema
            opened.clear()
            return page
        }
        function test_wall_follows_mouse_and_settles() {
            const page = makeWall()
            const stage = findChild(page, "wizardingCinemaStage")
            const y = stage.height / 2
            verify(stage.stride > 100, "stride " + stage.stride)
            mousePress(stage, 900, y)
            for (let x = 890; x >= 900 - stage.stride * 0.6; x -= 10) { mouseMove(stage, x, y, 8); }
            verify(stage.held)
            verify(stage.track > 0.4 && stage.track < 0.7, "track " + stage.track)
            wait(150)
            mouseRelease(stage, 900 - stage.stride * 0.6, y)
            compare(stage.held, false)
            compare(page.cinema.position, 1)
            compare(stage.track, 1)
            compare(opened.count, 0, "A drag never opens a film")
            compare(page.contentY, 0)
            mouseClick(stage, stage.width * 0.2, y)
            compare(opened.count, 1, "A click still does")
        }
        function test_wall_long_mouse_drag_passes_several() {
            const page = makeWall()
            const stage = findChild(page, "wizardingCinemaStage")
            const y = stage.height / 2
            mousePress(stage, 1200, y)
            for (let x = 1190; x > 40; x -= 25) mouseMove(stage, x, y, 4)
            wait(150)
            mouseRelease(stage, 40, y)
            verify(page.cinema.position >= 2, "position " + page.cinema.position)
        }
        function test_wall_finger_swipes_both_ways_and_page_still_scrolls() {
            win.width = 412; win.height = 900
            const page = makeWall()
            const stage = findChild(page, "wizardingCinemaStage")
            const finger = touchEvent(stage)
            const y = stage.height / 2
            function swipe(from, to) {
                finger.press(0, stage, from, y).commit()
                for (let i = 1; i <= 6; ++i) { wait(10); finger.move(0, stage, from + (to - from) * i / 6, y + i).commit() }
                finger.release(0, stage, to, y + 6).commit()
            }
            swipe(320, 230)
            verify(page.cinema.position >= 1)
            compare(page.contentY, 0)
            swipe(60, 400)
            swipe(60, 400)
            compare(page.cinema.position, 0)
            finger.press(0, stage, 200, 300).commit()
            for (let i = 1; i <= 6; ++i) { wait(10); finger.move(0, stage, 200, 300 - i * 30).commit() }
            finger.release(0, stage, 200, 120).commit()
            tryVerify(() => page.contentY > 30)
            compare(page.cinema.position, 0)
        }

        function seas() { return [
            { tag: "East Blue", sea: eastBlue, viewport: "eastBlueMapViewport" },
            { tag: "Paradise", sea: paradise, viewport: "paradiseMapViewport" },
            { tag: "New World", sea: newWorld, viewport: "newWorldMapViewport" },
            { tag: "Final Sea", sea: finalSea, viewport: "finalSeaMapViewport" }] }
        function makeSea(data) {
            const atlas = createTemporaryObject(data.sea, win.contentItem)
            verify(atlas)
            tryCompare(atlas, "captureReady", true, 15000)
            const viewport = findChild(atlas, data.viewport)
            tryVerify(() => viewport.contentWidth > 0)
            return { atlas: atlas, viewport: viewport, stage: viewport.contentItem.children[0] }
        }
        function fraction(s, x) { return (s.viewport.contentX + x - s.stage.x) / s.stage.width }

        function test_wheel_zooms_at_cursor_and_drag_pans_data() { return seas() }
        function test_wheel_zooms_at_cursor_and_drag_pans(data) {
            const s = makeSea(data)
            const x = s.viewport.width * 0.6, y = s.viewport.height * 0.55
            const before = fraction(s, x)
            for (let i = 0; i < 3; ++i) mouseWheel(s.viewport, x, y, 0, 120)
            verify(s.atlas.zoom > 1.4 && s.atlas.zoom < 1.7, "zoom " + s.atlas.zoom)
            wait(30)
            fuzzyCompare(fraction(s, x), before, 0.01)
            for (let i = 0; i < 6; ++i) mouseWheel(s.viewport, x, y, 0, 120)
            compare(s.atlas.zoom, 2)
            const left = s.viewport.contentX
            mousePress(s.viewport, x, y)
            for (let i = 1; i <= 8; ++i) mouseMove(s.viewport, x - i * 12, y, 10)
            mouseRelease(s.viewport, x - 96, y)
            verify(s.viewport.contentX > left + 30, "pan " + left + " to " + s.viewport.contentX)
            tryCompare(s.viewport, "moving", false)
            for (let i = 0; i < 12; ++i) mouseWheel(s.viewport, x, y, 0, -120)
            compare(s.atlas.zoom, 1)
            compare(s.viewport.contentX, 0)
        }
        function test_phone_pinch_data() { return seas() }
        function test_phone_pinch(data) {
            win.width = 412; win.height = 900; win.narrowPortrait = true
            const s = makeSea(data)
            const v = s.viewport, cy = v.height / 2
            const touch = touchEvent(v)
            touch.press(0, v, 170, cy).press(1, v, 230, cy).commit()
            for (let i = 1; i <= 12; ++i) { wait(10); touch.move(0, v, 170 - i * 9, cy).move(1, v, 230 + i * 9, cy).commit() }
            touch.release(0, v, 62, cy).release(1, v, 338, cy).commit()
            verify(s.atlas.zoom > 2, "A phone goes deeper than 200%: " + s.atlas.zoom)
            wait(50)

            // Pan with one finger, then add the second: the pinch takes over.
            const left = v.contentX, zoomed = s.atlas.zoom
            touch.press(0, v, 260, cy).commit()
            for (let i = 1; i <= 6; ++i) { wait(10); touch.move(0, v, 260 - i * 12, cy).commit() }
            verify(v.contentX > left + 10, "one finger pans")
            touch.stationary(0).press(1, v, 350, cy).commit()
            for (let i = 1; i <= 12; ++i) { wait(10); touch.move(0, v, 188 + i * 5, cy).move(1, v, 350 - i * 4, cy).commit() }
            touch.release(0, v, 248, cy).release(1, v, 302, cy).commit()
            verify(s.atlas.zoom < zoomed * 0.8, "pinch in after a pan: " + zoomed + " to " + s.atlas.zoom)
            verify(v.interactive || s.atlas.zoom === 1)
        }
    }
}
}
