import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as Colosseum

TestCase {
    id: testCase
    name: "TvDpadNavigation"
    when: windowShown
    property var entries: []
    property string resumed: ""
    property bool dockVisible: false
    Window {
        id: tv
        width: 1120
        height: 720
        visible: true
        property bool televisionMode: true
        property bool feriaComingSoon: true
        Item { id: wallpaper; anchors.fill: parent }
        Colosseum.WorldPage {
            id: world
            anchors.fill: parent
            backdrop: wallpaper
            medium: "Theatre"
            androidHost: true
            onDockFocusRequested: if (testCase.dockVisible) dockBar.focusPickerButton()
            Item {
                width: parent.width; height: 70
                Colosseum.KeyboardAction {
                    id: upperLeft
                    objectName: "upperLeft"
                    x: 30; width: 100; height: 60
                }
                Colosseum.KeyboardAction {
                    id: upperRight
                    objectName: "upperRight"
                    x: 470; width: 100; height: 60
                }
            }
            Item {
                width: parent.width; height: 70
                // Declaration order deliberately disagrees with screen position.
                Colosseum.KeyboardAction {
                    id: lowerRight
                    objectName: "lowerRight"
                    x: 470; width: 100; height: 60
                }
                Colosseum.KeyboardAction {
                    id: lowerLeft
                    objectName: "lowerLeft"
                    x: 30; width: 100; height: 60
                }
            }
            Colosseum.ContinueRow {
                id: rail
                items: testCase.entries
                showSeeAll: false
                onResumeRequested: item => testCase.resumed = item.id
            }
        }
        Colosseum.Taskbar {
            id: dockBar
            visible: testCase.dockVisible
            enabled: visible
            pickerScene: wallpaper
            z: 900
            onBoundaryArrowRequested: (key, fromItem) => {
                if (key === Qt.Key_Up && !dockBar.dockExpanded)
                    lowerLeft.forceActiveFocus(Qt.BacktabFocusReason)
            }
        }
    }
    SignalSpy { id: dock; target: world; signalName: "dockFocusRequested" }

    function findNamed(node, name) {
        if (!node) return null
        if (node.objectName === name) return node
        for (const child of node.children || []) {
            const found = findNamed(child, name)
            if (found) return found
        }
        return null
    }
    function init() {
        tv.requestActivate()
        tv.raise()
        world.focusEntry()
        dockVisible = false
        entries = []
        resumed = ""
        world.pageFlickable.contentY = 0
        dock.clear()
        wait(80)
    }
    function test_tv_entry_focuses_active_world_pill() {
        verify(world.focusEntry())
        const selected = findNamed(world, "modePillFocus_Theatre")
        verify(selected !== null)
        tryVerify(function() { return selected.activeFocus })
    }
    function test_vertical_uses_geometry_not_tab_order() {
        upperLeft.forceActiveFocus()
        verify(upperLeft.activeFocus)
        keyClick(Qt.Key_Down)
        tryVerify(function() { return lowerLeft.activeFocus })
        keyClick(Qt.Key_Right)
        tryVerify(function() { return lowerRight.activeFocus })
        keyClick(Qt.Key_Up)
        tryVerify(function() { return upperRight.activeFocus })
    }
    function test_bottom_boundary_requests_dock() {
        lowerLeft.forceActiveFocus()
        verify(lowerLeft.activeFocus)
        keyClick(Qt.Key_Down)
        tryCompare(dock, "count", 1)
    }
    function test_topbar_content_roundtrip() {
        verify(world.focusEntry())
        keyClick(Qt.Key_Down)
        tryVerify(function() { return upperLeft.activeFocus || upperRight.activeFocus })
        keyClick(Qt.Key_Up)
        tryVerify(function() {
            const focused = tv.activeFocusItem
            return focused && focused.objectName.indexOf("modePillFocus_") === 0
        })
    }
    function test_closed_dock_roundtrip() {
        dockVisible = true
        wait(50)
        lowerLeft.forceActiveFocus()
        keyClick(Qt.Key_Down)
        const launcher = findNamed(dockBar, "taskbarToggleAction")
        verify(launcher !== null)
        tryVerify(function() { return launcher.activeFocus })
        keyClick(Qt.Key_Up)
        tryVerify(function() { return lowerLeft.activeFocus })
    }
    function test_continue_selection_and_select_use_same_index() {
        entries = [{id:"A", kind:"book", title:"A"},
                   {id:"B", kind:"book", title:"B"},
                   {id:"C", kind:"book", title:"C"}]
        const owner = findNamed(rail, "continueRail")
        verify(owner !== null)
        tryCompare(owner, "currentIndex", 0)
        owner.forceActiveFocus()
        verify(owner.activeFocus)
        keyClick(Qt.Key_Right)
        tryCompare(owner, "currentIndex", 1)
        compare(rail.currentIndex, 1)
        keyClick(Qt.Key_Select)
        tryCompare(testCase, "resumed", "B")
        keyClick(Qt.Key_Right)
        tryCompare(owner, "currentIndex", 2)
        keyClick(Qt.Key_Return)
        tryCompare(testCase, "resumed", "C")
    }
}
