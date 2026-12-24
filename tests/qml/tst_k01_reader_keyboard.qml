import QtQuick 2.15
import QtQuick.Window 2.15
import QtTest 1.3
import "../../qml/comicreader" as ComicReader

TestCase {
    id: testCase
    name: "K01ReaderKeyboard"
    when: windowShown

    Window { id: testWindow; width: 900; height: 640; visible: true }

    Component { id: inputComp; ComicReader.ComicReaderInput {} }

    property var input: null

    function init() {
        testWindow.requestActivate()
        input = inputComp.createObject(testWindow.contentItem, { "width": 900, "height": 640 })
        wait(20)
    }

    function cleanup() {
        if (input) input.destroy()
        input = null
    }

    function test_context_menu_keyboard_sentinel() {
        var calls = []
        var record = function(x, y) { calls.push([x, y]) }
        input.openContextMenu.connect(record)
        compare(input.keyAction(Qt.Key_Menu, Qt.NoModifier), "openContextMenu")
        compare(input.keyAction(Qt.Key_F10, Qt.ShiftModifier), "openContextMenu")
        compare(calls.length, 2)
        compare(calls[0][0], -1); compare(calls[0][1], -1)
        compare(calls[1][0], -1); compare(calls[1][1], -1)
        input.openContextMenu.disconnect(record)
    }
}
