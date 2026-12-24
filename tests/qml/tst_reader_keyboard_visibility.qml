import QtQuick
import QtQuick.Window
import QtTest
import "../../qml/reader2" as R

TestCase {
    id: testCase
    name: "ReaderKeyboardVisibility"
    when: windowShown
    Window {
        id: win
        width: 1100; height: 760; visible: true
        Item { id: paper; activeFocusOnTab: true; width: 100; height: 100 }
        R.ReaderChrome {
            id: chrome
            anchors.fill: parent
            readAlongAvailable: true; audioAttached: true
            audioSession: QtObject {
                property bool ready: true; property bool paused: true; property bool mute: false
                property var chapterModel: [{label: "One"}, {label: "Two"}]
                property int currentIndex: 0; property int chapterIndex: 0
                property real position: 60; property real duration: 600
                property real chapterPosition: 60; property real chapterDuration: 600
                property real speed: 1; property real volume: 60; property bool canGoBack: false
                function togglePlay() { paused = !paused }
            }
        }
        Item { id: after; activeFocusOnTab: true; width: 100; height: 100 }
    }
    function effectivelyEnabled(item) {
        for (var p = item; p; p = p.parent) if (!p.enabled) return false
        return true
    }
    function visiblyOnscreen(item) {
        for (var p = item; p; p = p.parent)
            if (!p.visible || p.opacity < 0.99) return false
        var pos = item.mapToItem(win.contentItem, 0, 0)
        return pos.x >= 0 && pos.y >= 0 && pos.x + item.width <= win.width
            && pos.y + item.height <= win.height
    }
    function asleep() {
        chrome.closeAnyPanel()
        paper.forceActiveFocus()
        chrome.revealState = ({shown: false, lastActive: 0, pinned: false, frozen: false})
        chrome.awake = false
        wait(350)
    }
    function init() { win.requestActivate(); asleep() }
    function test_tab_reveals_and_pins_toolbar() {
        keyClick(Qt.Key_Tab)
        tryCompare(chrome, "awake", true)
        const first = win.activeFocusItem
        verify(chrome.ownsFocus(first))
        wait(3500)
        compare(chrome.awake, true)
        compare(chrome.revealState.pinned, true)
        compare(win.activeFocusItem, first)
        // Leaving the reader's controls releases the pin and restores idle hiding.
        paper.forceActiveFocus()
        tryCompare(chrome, "awake", false, 4200)
    }
    function test_mouse_focus_does_not_pin_toolbar() {
        chrome.wake()
        tryCompare(chrome, "awake", true)
        wait(350)
        const play = findChild(chrome, "readAlongPlay")
        verify(play !== null)
        const holdsFocus = () => { for (let i = win.activeFocusItem; i; i = i.parent) if (i === play) return true; return false }
        mouseClick(play)
        verify(holdsFocus())
        compare(chrome.revealState.pinned, false, "A click must not pin the toolbar")
        tryCompare(chrome, "awake", false, 4200)
        // Keyboard travel from that clicked control takes the pin back.
        chrome.wake()
        tryCompare(chrome, "awake", true)
        keyClick(Qt.Key_Tab)
        verify(!holdsFocus())
        tryVerify(function() { return chrome.revealState.pinned === true })
        wait(3500)
        compare(chrome.awake, true)
    }
    function test_tab_can_exit_both_directions() {
        keyClick(Qt.Key_Tab)
        tryCompare(chrome, "awake", true)
        var reachedAfter = false
        for (var i = 0; i < 30; ++i) {
            keyClick(Qt.Key_Tab)
            if (after.activeFocus) { reachedAfter = true; break }
            wait(350)
            verify(effectivelyEnabled(win.activeFocusItem))
            verify(visiblyOnscreen(win.activeFocusItem), "Every focused control must be visible onscreen")
        }
        verify(reachedAfter, "Tab must leave the reader toolbar")
        keyClick(Qt.Key_Backtab)
        var reachedPaper = false
        for (var j = 0; j < 30; ++j) {
            keyClick(Qt.Key_Backtab)
            if (paper.activeFocus) { reachedPaper = true; break }
        }
        verify(reachedPaper, "Shift+Tab must leave the reader toolbar")
    }
    function test_reverse_tab_reveals_last_control() {
        after.forceActiveFocus()
        keyClick(Qt.Key_Backtab)
        tryCompare(chrome, "awake", true)
        verify(chrome.ownsFocus(win.activeFocusItem))
    }
}
