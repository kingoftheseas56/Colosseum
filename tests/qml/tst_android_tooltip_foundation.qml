import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtTest
import "../../qml" as App

TestCase {
    id: testCase
    name: "KeyboardActionWithoutTooltips"
    when: windowShown
    Window {
        id: testWindow
        width: 1280; height: 720; visible: true
        App.KeyboardAction {
            id: action
            x: 18; y: 500
            width: 140; height: 40
            accessibleName: "Open details"
        }
        SignalSpy { id: actionTriggers; target: action; signalName: "triggered" }
    }
    function init() {
        testWindow.requestActivate()
        mouseMove(testWindow.contentItem, 5, 300)
        actionTriggers.clear()
        mouseMove(testWindow.contentItem, testWindow.width / 2, testWindow.height / 2)
    }

    function test_touch_hold_does_not_show_a_tooltip() {
        const p = action.mapToItem(testWindow.contentItem, 70, 20)
        const sequence = touchEvent(testWindow.contentItem)
        sequence.press(0, testWindow.contentItem, p.x, p.y).commit()
        wait(600)
        compare(action.ToolTip.visible, false)
        compare(actionTriggers.count, 0)
        sequence.release(0, testWindow.contentItem, p.x, p.y).commit()
        compare(action.ToolTip.visible, false)
    }

    function test_short_tap_still_activates() {
        wait(700)
        const p = action.mapToItem(testWindow.contentItem, 70, 20)
        const sequence = touchEvent(testWindow.contentItem)
        sequence.press(0, testWindow.contentItem, p.x, p.y).commit()
        wait(40)
        sequence.release(0, testWindow.contentItem, p.x, p.y).commit()
        wait(30)
        compare(actionTriggers.count, 1)
        compare(action.ToolTip.visible, false)
    }
}
