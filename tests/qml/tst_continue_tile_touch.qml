import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: test
    name: "ContinueTileTouch"
    when: windowShown

    Window {
        id: fixture
        property bool androidHost: true
        property bool televisionMode: false
        width: 320
        height: 480
        visible: true

        Flickable {
            id: rail
            x: 16
            width: parent.width - 32
            height: firstTile.height
            contentWidth: firstTile.width * 2 + 18
            contentHeight: height
            clip: true
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds

            App.ContinueTile {
                id: firstTile
                property real fixtureWidth: 340
                property real fixtureHeight: 148
                width: fixtureWidth
                height: fixtureHeight
                variant: "home"
                entry: ({ id: "fixture", kind: "music", title: "Fixture track" })
            }

            App.ContinueTile {
                x: firstTile.width + 18
                width: firstTile.width
                height: firstTile.height
                variant: firstTile.variant
                downloadTile: firstTile.downloadTile
                entry: ({ id: "next", kind: "video", title: "Next title" })
            }
        }
    }

    SignalSpy { id: removeSpy; target: firstTile; signalName: "removeRequested" }
    SignalSpy { id: resumeSpy; target: firstTile; signalName: "resumeRequested" }
    SignalSpy { id: detailSpy; target: firstTile; signalName: "detailRequested" }

    function init() {
        fixture.androidHost = true
        fixture.televisionMode = false
        fixture.width = 320
        firstTile.variant = "home"
        firstTile.downloadTile = false
        firstTile.fixtureWidth = 340
        firstTile.fixtureHeight = 148
        rail.cancelFlick()
        rail.contentX = 0
        removeSpy.clear()
        resumeSpy.clear()
        detailSpy.clear()
    }

    function tap(x, y) {
        touchEvent(firstTile).press(0, firstTile, x, y).commit()
        touchEvent(firstTile).release(0, firstTile, x, y).commit()
    }

    function removeVisual() {
        const action = findChild(firstTile, "continueRemove_fixture")
        verify(action)
        return action.parent
    }

    function test_corner_and_center_data() {
        // DownloadMediaView has 16-unit side margins, a 14-unit gap and a 148-unit minimum poster.
        // Music in the download wall uses squares, giving the tightest vertical clearance.
        return [
            { tag: "home_320", viewport: 320, tileWidth: 340, tileHeight: 148, download: false },
            { tag: "home_360", viewport: 360, tileWidth: 340, tileHeight: 148, download: false },
            { tag: "downloads_320", viewport: 320, tileWidth: 288, tileHeight: 288, download: true },
            { tag: "downloads_minimum_two_columns", viewport: 342, tileWidth: 148, tileHeight: 148, download: true },
            { tag: "downloads_360", viewport: 360, tileWidth: 157, tileHeight: 157, download: true }
        ]
    }

    function test_corner_and_center(data) {
        fixture.width = data.viewport
        firstTile.variant = data.download ? "world" : "home"
        firstTile.downloadTile = data.download
        firstTile.fixtureWidth = data.tileWidth
        firstTile.fixtureHeight = data.tileHeight

        const visual = removeVisual()
        tryCompare(visual, "opacity", 1)
        compare(visual.width, 24)
        compare(visual.height, 24)
        const right = data.download ? data.tileWidth - 8 : 104
        compare(visual.x + visual.width, right)
        verify(right <= rail.width)

        // Each corner falls inside the 44-square input region and outside the visual glyph.
        tap(right - 43, 1)
        tap(right - 1, 1)
        tap(right - 43, 43)
        tap(right - 1, 43)
        tryCompare(removeSpy, "count", 4)
        compare(resumeSpy.count, 0)
        compare(detailSpy.count, 0)

        // Check the adjacent artwork and the top edge of Resume in addition to its center.
        const centerX = data.download ? firstTile.width / 2 : 56
        const centerY = firstTile.height / 2
        tap(right - 1, 44)
        tap(centerX, centerY - 22)
        tap(centerX, centerY)
        tryCompare(detailSpy, "count", 1)
        compare(resumeSpy.count, 2)
        compare(removeSpy.count, 4)
    }

    function test_horizontal_flick_from_dismissal() {
        const gesture = touchEvent(firstTile)
        gesture.press(0, firstTile, 92, 14).commit()
        gesture.move(0, firstTile, 62, 15).commit()
        gesture.move(0, firstTile, 24, 15).commit()
        gesture.release(0, firstTile, 22, 15).commit()
        tryVerify(function() { return rail.contentX > 0 })
        compare(removeSpy.count, 0)
        compare(resumeSpy.count, 0)
        compare(detailSpy.count, 0)
    }

    function test_desktop_and_tv_placement() {
        fixture.width = 420
        fixture.androidHost = false
        const visual = removeVisual()
        compare(visual.x, firstTile.width - 32)
        mouseClick(firstTile, visual.x - 2, 12, Qt.LeftButton)
        compare(detailSpy.count, 1)
        mouseClick(firstTile, visual.x + 12, 20, Qt.LeftButton)
        compare(removeSpy.count, 1)

        fixture.androidHost = true
        fixture.televisionMode = true
        compare(visual.x, firstTile.width - 32)
    }
}
