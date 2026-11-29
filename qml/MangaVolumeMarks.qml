import QtQuick

Item {
    id: marks
    property bool owned: false
    property bool downloading: false
    property bool selected: false
    property bool focused: false
    property real download: -1
    property real reading: -1
    property color gold: "#f0c44a"

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: marks.owned && !marks.focused
        height: 2
        color: marks.gold
    }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: marks.reading >= 0 && !marks.downloading
        height: 3
        color: "#6625262c"
        Rectangle {
            width: parent.width * Math.max(0, Math.min(marks.reading, 1))
            height: parent.height
            color: marks.gold
        }
    }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        visible: marks.downloading
        height: 3
        color: "#6625262c"
        Rectangle {
            width: parent.width * (marks.download < 0 ? .15 : Math.min(1, marks.download))
            height: parent.height
            color: marks.gold
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: marks.selected || marks.focused
        color: "transparent"
        border.width: 2
        border.color: marks.gold
    }
    Rectangle {
        anchors { top: parent.top; right: parent.right; margins: 5 }
        visible: marks.selected
        width: 20
        height: width
        radius: width / 2
        color: marks.gold
        Image {
            anchors.centerIn: parent
            width: 13; height: 13
            source: "../assets/icons/lucide/circle-check.svg"
        }
    }
}
