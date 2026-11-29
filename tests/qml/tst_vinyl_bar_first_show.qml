import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

// Regression: the slim Vinyl player bar's Glass must frost whatever is behind it the first
// time it is shown, not only after a later rebind. VinylRuntime builds the bar while its world
// is parked off-screen with no height, then moves it into place and shows it on the first
// play. The Glass grab rectangle must follow the bar to where it is actually shown.
TestCase {
    id: test
    name: "VinylBarFirstShow"
    when: windowShown
    property var host

    Component {
        id: hostFactory
        Window {
            id: win
            width: 1280; height: 720; visible: true
            property alias bar: hud
            property alias pageData: playback
            property alias world: runtime
            property bool shown: false
            Vinyl.VinylPageData { id: playback; frozen: true }
            Item {
                id: backdrop
                anchors.fill: parent
                // Hard 8px vertical bars: sharp content that a blur must smear.
                Repeater {
                    model: 160
                    Rectangle {
                        x: index * 8; width: 8; height: backdrop.height
                        color: index % 2 === 0 ? "#ffffff" : "#000000"
                    }
                }
            }
            // The world is built while the shell still has it parked off-screen with no
            // height, exactly like VinylRuntime while another world is in front.
            Item {
                id: runtime
                x: 4000
                width: win.width
                height: 0
                Vinyl.VinylPlayerBar {
                    id: hud
                    x: 0
                    y: parent.height - height - 18
                    width: parent.width
                    pageData: playback
                    backdrop: backdrop
                    page: "home"
                    visible: win.shown
                }
                function layoutNow() { x = 0; height = win.height }
            }
        }
    }

    function init() {
        host = hostFactory.createObject(null)
        verify(host !== null)
        host.pageData.setFixture("thriller")
        waitForRendering(host.contentItem)
    }
    function cleanup() { if (host) { host.close(); host.destroy(); host = null } }

    // Contrast (0..255) of an empty stretch of bar surface between its transport and tools.
    // 8px black/white bars give ~255 when sharp and almost nothing once frosted.
    function contrastAt(img, x0, x1, y) {
        var k = img.width / host.contentItem.width
        var lo = 1, hi = 0
        for (var x = Math.round(x0 * k); x < x1 * k; x++) {
            var g = img.pixel(x, Math.round(y * k)).g
            lo = Math.min(lo, g); hi = Math.max(hi, g)
        }
        return Math.round((hi - lo) * 255)
    }
    function barContrast(img, bar) {
        var p = bar.mapToItem(host.contentItem, 0, 0)
        return contrastAt(img, p.x + bar.width * 0.55, p.x + bar.width * 0.70, p.y + bar.height / 2)
    }

    function test_firstShowFrostsContentBehindTheBar() {
        var win = host
        win.world.layoutNow()
        waitForRendering(win.contentItem)
        win.shown = true
        verify(win.bar.visible)
        waitForRendering(win.contentItem)
        wait(100)
        var img = grabImage(win.contentItem)
        var contrast = barContrast(img, win.bar)
        compare(contrastAt(img, 700, 900, 100) > 200, true, "test backdrop must be sharp where no bar covers it")
        verify(contrast < 80, "bar surface shows sharp content behind it on first show, contrast " + contrast)
    }
}
