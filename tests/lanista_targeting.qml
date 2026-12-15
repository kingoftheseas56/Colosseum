import QtQuick

Window {
    id: win
    width: 340
    height: 240
    visible: true
    function lanistaPlayback(request) { return {} }

    Text { id: result; objectName: "result"; y: 180; text: "idle" }
    Rectangle {
        x: 20; y: 20; width: 100; height: 80
        objectName: "under"
        MouseArea { anchors.fill: parent; onClicked: result.text = "under" }
    }
    Rectangle {
        x: 20; y: 20; width: 100; height: 80
        objectName: "cover"
        TapHandler { onTapped: result.text = "cover" }
    }
    Repeater {
        model: 2
        Rectangle {
            required property int index
            x: 160; y: 20 + index * 80; width: 100; height: 60
            objectName: "duplicate"
            TapHandler { onTapped: result.text = "picked" }
        }
    }
}
