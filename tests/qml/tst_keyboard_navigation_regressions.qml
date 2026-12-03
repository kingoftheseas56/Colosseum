import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtTest
import "../../qml" as C

TestCase {
    id: testCase
    name: "KeyboardNavigationRegressions"
    when: windowShown

    Window {
        id: win
        width: 1100; height: 800; visible: true
        property bool televisionMode: false
        C.KeyboardAction { id: before; x: 40; y: 10; width: 100; height: 40 }
        C.KeyboardAction { id: excluded; x: 160; y: 10; width: 100; height: 40; focusEnabled: false }
        C.KeyboardAction { id: after; x: 40; y: 460; width: 100; height: 40 }
        C.Taskbar { id: taskbar; visible: false; localMediaAvailable: true }
    }

    function descendants(root, predicate) {
        let result = []
        function visit(item) {
            if (predicate(item)) result.push(item)
            for (let child of (item.children || [])) visit(child)
        }
        visit(root)
        return result
    }
    function init() {
        win.requestActivate()
        taskbar.visible = false
        before.forceActiveFocus(Qt.TabFocusReason)
    }
    function test_focus_disabled_action_is_not_a_tab_stop() {
        before.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Tab)
        verify(!excluded.activeFocus, "focusEnabled=false must remove an action from Tab order")
    }
    function test_focus_exclusion_takes_effect_after_active_item_loses_focus() {
        excluded.focusEnabled = true
        excluded.forceActiveFocus(Qt.TabFocusReason)
        excluded.focusEnabled = false
        before.forceActiveFocus(Qt.TabFocusReason)
        verify(!excluded.activeFocusOnTab, "Qt must not retain a rejected NoFocus policy")
        keyClick(Qt.Key_Tab)
        verify(!excluded.activeFocus)
    }
    function test_taskbar_toggle_has_one_semantic_focus_stop() {
        taskbar.visible = true
        const home = findChild(taskbar, "colosseumTaskbarHomeButton")
        verify(home !== null)
        const stops = descendants(home, item => item.activeFocusOnTab === true)
        compare(stops.length, 1, "Dock toggle must have one focusable action")
        stops[0].forceActiveFocus(Qt.TabFocusReason)
        taskbar.open = false
        keyClick(Qt.Key_Return)
        compare(taskbar.open, true)
        keyClick(Qt.Key_Space)
        compare(taskbar.open, false)
    }
}
