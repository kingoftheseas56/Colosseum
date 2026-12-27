pragma ComponentBehavior: Bound
import QtQuick

// Child of the rendered page. Positions and pointer arguments stay in
// document points, even when the sheet is turned or zoomed.
Item {
    id: marks
    required property var document
    required property real scaleFactor
    property var links: []
    property var selection: null
    readonly property bool selected: !!selection?.text
    signal follow(var target)
    signal pressedPage()
    signal reveal(Item link)

    function clear() {
        delay.stop()
        selection = null
        if (document) document.clearSelection()
    }
    function point(x, y) {
        return Qt.point(Math.max(0, Math.min(width, x)) / scaleFactor,
                        Math.max(0, Math.min(height, y)) / scaleFactor)
    }
    function selectAll() {
        if (visible && document)
            selection = document.selectText(Qt.point(0, 0), Qt.point(0, 0), true)
    }
    function updateSelection() {
        if (!visible || !document) return
        selection = document.selectText(pointer.start, point(pointer.mouseX, pointer.mouseY), false)
    }
    Timer {
        id: delay
        interval: 36
        onTriggered: marks.updateSelection()
    }
    Repeater {
        model: marks.selection?.boxes || []
        delegate: Rectangle {
            required property var modelData
            x: modelData.x * marks.scaleFactor
            y: modelData.y * marks.scaleFactor
            width: modelData.width * marks.scaleFactor
            height: modelData.height * marks.scaleFactor
            color: "#57438bea"
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        property point start
        property bool dragged: false
        preventStealing: true
        cursorShape: Qt.IBeamCursor
        onPressed: mouse => {
            marks.pressedPage()
            marks.clear()
            start = marks.point(mouse.x, mouse.y)
            dragged = false
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (Math.hypot(mouse.x - start.x * marks.scaleFactor,
                           mouse.y - start.y * marks.scaleFactor) >= 3) dragged = true
            if (dragged && !delay.running) delay.start()
        }
        onReleased: {
            delay.stop()
            if (dragged) marks.updateSelection()
        }
        onCanceled: delay.stop()
    }
    Repeater {
        model: marks.links
        delegate: Rectangle {
            id: annotation
            required property var modelData
            required property int index
            objectName: "feriaPdfLink_" + index
            x: modelData.box.x * marks.scaleFactor
            y: modelData.box.y * marks.scaleFactor
            width: modelData.box.width * marks.scaleFactor
            height: modelData.box.height * marks.scaleFactor
            activeFocusOnTab: true
            color: hover.hovered || activeFocus ? "#34428dcb" : "transparent"
            border.color: activeFocus ? "#216bab" : "transparent"
            radius: 2
            Accessible.role: Accessible.Link
            Accessible.name: modelData.url ? "Review web link" : "Page " + (modelData.page + 1)
            Accessible.onPressAction: activate()
            function activate() {
                if (!visible) return
                marks.clear()
                marks.follow(modelData)
            }
            onActiveFocusChanged: if (activeFocus) marks.reveal(this)
            Keys.onReturnPressed: activate()
            Keys.onEnterPressed: activate()
            Keys.onSpacePressed: activate()
            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: if (!pointer.dragged || !marks.selected) annotation.activate()
            }
        }
    }
}
