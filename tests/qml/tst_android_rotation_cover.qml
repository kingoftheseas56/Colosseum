import QtQuick
import QtTest

TestCase {
    id: suite
    name: "AndroidRotationCover"
    when: windowShown
    property string production: ""
    property var testWindow: null

    // Run the actual Main.qml cover and dock viewport in a small Window: stock
    // qmltestrunner cannot load Main's native player/activity modules.
    function initTestCase() {
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        request.send()
        production = request.responseText.replace(/\r\n/g, "\n")
        verify(production.length > 0, "Read production Main.qml with QML_XHR_ALLOW_FILE_READ=1")
    }

    function openWindow(androidHost) {
        const layout = production.match(/^    readonly property real layoutWidth:.*\n    readonly property real layoutHeight:.*/m)
        const scene = production.match(/^    Item \{\s+id: dockScene\b[\s\S]*?^    \}/m)
        const components = production.match(/^    component ShellWallpaper:[\s\S]*?^    component WallpaperVeil:[\s\S]*?^    \}/m)
        verify(layout && scene && components, "Find Main's rotation and viewport seams")
        const source = [
            'import QtQuick',
            'import QtQuick.Window',
            'Window { id: win; width: 427; height: 954; visible: true',
            'property alias cover: rotationCover; property alias viewport: dockScene',
            layout[0], scene[0], components[0],
            'AndroidRotationCover { id: rotationCover; host: win; androidHost: ' + androidHost + '; color: win.color }',
            '}'
        ].join('\n')
        testWindow = Qt.createQmlObject(source, suite, Qt.resolvedUrl("../../qml/RotationCoverFixture.qml"))
        verify(testWindow !== null)
        verify(waitForRendering(testWindow.viewport))
        compare(sizeOf(testWindow.viewport), Qt.size(427, 954))
        verify(!testWindow.cover.visible)
        return testWindow
    }

    function cleanup() {
        if (testWindow) testWindow.destroy()
        testWindow = null
    }

    function sizeOf(item) {
        return Qt.size(item.width, item.height)
    }

    function snapshot(host) {
        return { visible: host.cover.visible, opacity: host.cover.opacity,
            cover: sizeOf(host.cover), content: sizeOf(host.viewport) }
    }

    // Offscreen QWindow delivers geometry notifications asynchronously. Observe
    // the same tick as the notification, not the tick that requests the resize.
    function recordResize(host, signal, width, height, then) {
        let state = null
        const take = () => {
            if (host.width !== width || host.height !== height) return
            signal.disconnect(take)
            state = snapshot(host)
            if (then) then()
        }
        signal.connect(take)
        return () => state
    }

    function landscape(host) {
        host.height = 427
        host.width = 954
    }

    function portrait(host, height) {
        host.width = 427
        host.height = height
    }

    function test_androidPresentsCoverBeforeLayout() {
        const host = openWindow(true)
        let coveredSwap = false
        let laidOutSwap = false
        let atLayout = null
        host.frameSwapped.connect(() => {
            if (!host.cover.visible || host.cover.opacity !== 1) return
            if (host.viewport.width === 427) coveredSwap = true
            if (host.viewport.width === 954) laidOutSwap = true
        })
        host.cover.layoutSizeChanged.connect(() => {
            if (host.cover.layoutSize.width === 954) atLayout = snapshot(host)
        })
        const resized = recordResize(host, host.widthChanged, 954, 427)
        landscape(host)
        tryVerify(() => resized() !== null)
        verify(resized().visible)
        compare(resized().cover, Qt.size(954, 427))
        compare(resized().content, Qt.size(427, 954), "Content must still be at the old size in the resize tick")

        tryVerify(() => atLayout !== null)
        verify(coveredSwap, "A covered frame swapped before relayout")
        verify(atLayout.visible, "The relayout starts behind the cover")
        compare(atLayout.opacity, 1)
        compare(atLayout.content, Qt.size(954, 427))
        tryVerify(() => host.cover.opacity < 1 && host.cover.visible, 1000, "Cover fades instead of disappearing")
        verify(laidOutSwap, "A laid-out frame swapped while the cover was still opaque")
        tryCompare(host.cover, "visible", false)
    }

    function test_secondFlipBeforeLayoutUsesLatestSize() {
        const host = openWindow(true)
        const second = recordResize(host, host.heightChanged, 427, 932)
        const first = recordResize(host, host.widthChanged, 954, 427, () => portrait(host, 932))
        landscape(host)
        tryVerify(() => second() !== null)
        verify(first().visible && second().visible)
        compare(second().cover, Qt.size(427, 932))
        compare(second().content, Qt.size(427, 954))
        tryCompare(host.viewport, "height", 932)
        tryCompare(host.cover, "visible", false)
    }

    function test_flipDuringFadeRestoresOpaqueCover() {
        const host = openWindow(true)
        landscape(host)
        tryVerify(() => host.cover.opacity < 1 && host.cover.visible)
        const resized = recordResize(host, host.widthChanged, 427, 954)
        portrait(host, 954)
        tryVerify(() => resized() !== null)
        verify(resized().visible)
        compare(resized().opacity, 1)
        compare(resized().content, Qt.size(954, 427))
        tryCompare(host.viewport, "height", 954)
        tryCompare(host.cover, "visible", false)
    }

    function test_sameOrientationResizesImmediately() {
        const host = openWindow(true)
        const resized = recordResize(host, host.heightChanged, 427, 900)
        host.height = 900
        tryVerify(() => resized() !== null)
        compare(resized().content, Qt.size(427, 900))
        verify(!resized().visible)
    }

    function test_desktopResizesImmediately() {
        const host = openWindow(false)
        const resized = recordResize(host, host.widthChanged, 954, 427)
        landscape(host)
        tryVerify(() => resized() !== null)
        compare(resized().content, Qt.size(954, 427))
        verify(!resized().visible)
    }
}
