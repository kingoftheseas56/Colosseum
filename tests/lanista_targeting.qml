import QtQuick

Window {
    id: win
    width: 340
    height: 240
    visible: true
    function lanistaPlayback(request) { return {} }

    Rectangle {
        objectName: "launchChild"
        x: 282; y: 20; width: 40; height: 40
        TapHandler {
            onTapped: {
                child.show()
                child.requestActivate()
                childResult.forceActiveFocus()
            }
        }
    }
    Window {
        id: child
        objectName: "targetingChild"
        width: 180; height: 100
        Text {
            id: childResult
            // Same name as in the primary scene. The override has to
            // scope both the key event and the following observation.
            objectName: "result"
            text: "waiting"
            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_X) {
                    text = "received"
                    event.accepted = true
                }
            }
            Keys.onEscapePressed: {
                child.hide()
                result.text = "returned"
            }
        }
    }

    Text { id: result; objectName: "result"; y: 180; text: "idle" }
    Text { id: hoverState; objectName: "hoverState"; y: 205; text: "idle" }
    Rectangle {
        x: 20; y: 20; width: 100; height: 80
        objectName: "under"
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: mouse => result.text = mouse.button === Qt.MiddleButton ? "middle" : "under"
        }
    }
    Rectangle {
        x: 20; y: 20; width: 100; height: 80
        objectName: "cover"
        // Keep the cover a plain rectangle so the middle button can
        // pass through. A custom property would create a QML subclass.
        HoverHandler { onHoveredChanged: hoverState.text = hovered ? "inside" : "outside" }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onTapped: (point, button) => result.text = button === Qt.RightButton ? "context" : "cover"
        }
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
    // Like the full-window mouse Back gesture in Main.qml, this layer lets
    // normal clicks through. The left-button cover above still intercepts.
    Item {
        anchors.fill: parent
        z: 100000
        TapHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.BackButton
            onTapped: result.text = "back"
        }
    }
}
