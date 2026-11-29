import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: test
    name: "MangaCoverFlow"
    when: windowShown
    width: 1280
    height: 720
    property int lastOpened: -1

    function rows(n) {
        return Array.from({length: n}, (_, i) => ({id: "v" + (i + 1), number: i + 1, cover: ""}))
    }
    Window {
        id: testWindow
        visible: true
        width: 1280
        height: 720
        color: "#121417"
        Flickable {
            id: page
            anchors.fill: parent
            contentHeight: 1600
            flickableDirection: Flickable.VerticalFlick
            App.MangaCoverFlow {
                id: flow
                x: 0; y: 50
                width: 1280
                height: implicitHeight
                reducedMotion: true
                onOpened: index => test.lastOpened = index
            }
        }
    }
    Component { id: shelfComponent; App.MangaTankobanLibrary { width: 1000; height: 510 } }
    function init() {
        testWindow.requestActivate()
        flow.width = 1280
        flow.volumes = rows(34)
        flow.selectIndex(0, true)
        flow.forceActiveFocus()
        page.contentY = 0
        lastOpened = -1
        wait(65)
    }
    function book(n) { return findChild(flow, "tankobanVolumeCard_" + n) }

    function test_ring_seam_and_bound() {
        const left = book(34)
        const center = book(1)
        const right = book(2)
        verify(left && center && right)
        function x(item) { return item.mapToItem(flow, item.width / 2, 0).x }
        compare(flow.currentIndex, 0)
        verify(Math.abs(x(center) - flow.width / 2) < 1)
        verify(x(left) < x(center) && x(center) < x(right))
        verify(x(center) - x(left) > x(right) - x(center) + flow.unit * 0.2)
        const live = flow.liveCount
        compare(live, 17)
        flow.volumes = rows(114)
        tryCompare(flow, "liveCount", live)
        keyClick(Qt.Key_Left)
        compare(flow.currentIndex, 113)
        keyClick(Qt.Key_Right)
        compare(flow.currentIndex, 0)
        keyClick(Qt.Key_PageDown)
        compare(flow.currentIndex, 5)
        keyClick(Qt.Key_PageUp)
        compare(flow.currentIndex, 0)
        keyClick(Qt.Key_End)
        compare(flow.currentIndex, 113)
        keyClick(Qt.Key_Home)
        compare(flow.currentIndex, 0)
        flow.step(114, false)
        compare(flow.currentIndex, 0)
        flow.step(-114, false)
        compare(flow.currentIndex, 0)
    }

    function test_mouse_centres_then_opens() {
        mouseClick(book(2))
        tryCompare(flow, "currentIndex", 1)
        compare(lastOpened, -1)
        mouseClick(book(2))
        tryCompare(test, "lastOpened", 1)
        keyClick(Qt.Key_End)
        keyClick(Qt.Key_Return)
        compare(lastOpened, 33)
    }

    function test_wheels_and_drag() {
        mouseWheel(flow, flow.width / 2, 180, 0, -120)
        tryVerify(() => page.contentY > 0)
        compare(flow.currentIndex, 0)
        page.contentY = 0
        mouseWheel(flow, flow.width / 2, 180, -120, 0)
        tryCompare(flow, "currentIndex", 1)
        compare(page.contentY, 0)
        const x = flow.width / 2, y = 200
        mousePress(flow, x, y)
        mouseMove(flow, x - 20, y, 20, Qt.LeftButton)
        mouseMove(flow, x - Math.round(flow.stepPx * 1.2), y, 20, Qt.LeftButton)
        tryVerify(() => flow.position > 1.5)
        mouseRelease(flow, x - Math.round(flow.stepPx * 1.2), y)
        tryCompare(flow, "currentIndex", 2)
        compare(lastOpened, -1)
        // Predominantly vertical touch continues the parent scroll, not the ring.
        const g = touchEvent(flow)
        g.press(0, flow, x, y).commit()
        g.move(0, flow, x + 2, y - 150).commit()
        g.move(0, flow, x + 4, y - 175).commit()
        g.release(0, flow, x + 4, y - 175).commit()
        tryVerify(() => page.contentY > 0)
        compare(flow.currentIndex, 2)
    }

    function test_phone_and_short_fan() {
        flow.width = 420
        tryVerify(() => book(1) !== null)
        const center = book(1)
        const y = center.mapToItem(flow, 0, 0).y
        verify(y >= 0 && y + center.height + center.drawnHeight / 2 <= flow.height)
        flow.volumes = rows(5)
        tryCompare(flow, "shortSeries", true)
        tryCompare(flow, "liveCount", 0)
        verify(book(1) && book(5))
    }

    function test_native_volume_states() {
        const shelf = createTemporaryObject(shelfComponent, testWindow.contentItem, { y: 5, z: 3 })
        verify(shelf !== null)
        const items = rows(10)
        items[0].state = "ready"
        shelf.volumeRows = items
        shelf.progressByVolume = {v2: { state: "downloading", done: 25, total: 100 }}
        shelf._resume = {chapterId: "v1", page: 5, max: 10}
        tryVerify(() => findChild(shelf, "tankobanVolumeCard_1") !== null)
        const one = findChild(shelf, "tankobanVolumeCard_1")
        const two = findChild(shelf, "tankobanVolumeCard_2")
        verify(one.owned)
        compare(one.reading, .5)
        verify(two.downloading)
        compare(two.download, .25)
        shelf.selecting = true
        mouseClick(two)
        tryCompare(two, "selected", true)
        compare(shelf.selectedNumbers[0], "2")
        mouseClick(two)
        tryCompare(two, "selected", false)
    }
}
