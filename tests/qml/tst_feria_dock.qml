import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: scene
    width: 1280; height: 720
    App.Taskbar { id: bar; sessions: []; feriaContext: true }
    SignalSpy { id: switches; target: bar; signalName: "switchRequested" }
    TestCase {
        name: "FeriaDock"
        when: windowShown
        function init() {
            bar.feriaBrowserActive = false
            bar.visible = true
            bar.open = false
            bar.pickerReducedMotion = false
            mouseMove(scene, 400, 200)
            tryCompare(bar, "contentBottomInset", bar.closedSize + bar.bottomGap)
        }
        function test_browser_and_corner() {
            bar.feriaBrowserActive = true
            tryCompare(bar.dockFace, "y", scene.height)
            mouseMove(scene, 640, 719)
            wait(350)
            compare(bar.contentBottomInset, 0)
            mouseMove(scene, 4, 718)
            verify(!bar.retractDock)
            tryCompare(bar, "contentBottomInset", 80, 200)
            mouseMove(scene, bar.leftEdge + 30, 680)
            wait(520)
            compare(bar.contentBottomInset, 80)
            mouseMove(scene, 400, 200)
            tryCompare(bar, "contentBottomInset", 0)
            bar.feriaBrowserActive = false
            tryCompare(bar, "contentBottomInset", 80)
        }
        function test_enter_launcher_area_without_touching_edge() {
            bar.pickerScene = scene
            bar.feriaBrowserActive = true
            tryCompare(bar, "contentBottomInset", 0)
            // The pointer crossed here repeatedly in the Netflix recording.
            mouseMove(scene, 220, scene.height - 50)
            verify(!bar.retractDock)
            tryCompare(bar, "contentBottomInset", 80, 200)
            mouseMove(scene, 640, scene.height - 50)
            tryCompare(bar, "contentBottomInset", 0)
            mouseMove(scene, 12, scene.height - 70)
            verify(!bar.retractDock)
            bar.pickerScene = null
        }
        function test_switch_window_from_corner() {
            bar.pickerScene = scene
            bar.sessions = [{id: "first", contentKind: "browser", title: "YouTube"},
                            {id: "second", contentKind: "browser", title: "Music"}]
            bar.activeId = "first"
            bar.feriaBrowserActive = true
            tryCompare(bar, "contentBottomInset", 0)
            mouseMove(scene, 6, 718)
            tryCompare(bar, "contentBottomInset", 80)
            const target = findChild(bar, "taskbarTitle_second")
            verify(target !== null && target.visible)
            mouseMove(target, 20, 24)
            mouseClick(target, 20, 24)
            compare(switches.count, 1)
            compare(switches.signalArguments[0][0], "second")
            mouseMove(scene, 400, 200)
            tryCompare(bar, "contentBottomInset", 0)
            bar.sessions = []
            bar.pickerScene = null
        }
        function test_shortcut_and_fullscreen() {
            bar.pickerReducedMotion = true
            bar.feriaBrowserActive = true
            compare(bar.contentBottomInset, 0)
            keyClick(Qt.Key_Space, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(bar, "open", true)
            compare(bar.contentBottomInset, 80)
            keyClick(Qt.Key_Space, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(bar, "open", false)
            compare(bar.contentBottomInset, 0)
            bar.visible = false
            mouseMove(scene, 4, 718)
            wait(350)
            compare(bar.contentBottomInset, 0)
        }
    }
}
