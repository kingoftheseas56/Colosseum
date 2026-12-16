import QtQuick
import QtQuick.Controls
import "Reader2Logic.js" as Logic

Column {
    id: panel
    required property Item host
    readonly property var prefs: host.narrationPage
    readonly property bool light: prefs.paper === "white"
    readonly property color ink: light ? "#121212" : "#fafafa"
    readonly property color muted: light ? "#565656" : "#bcbcbc"
    readonly property color edge: light ? "#25000000" : "#31ffffff"
    readonly property bool compact: width < 370
    spacing: 12

    component LabelText: Text {
        color: panel.muted
        font.family: Theme.ui
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
    }

    component Choice: Button {
        id: choice
        property bool selected: false
        property string face: Theme.ui
        property int typeSize: 13
        height: 38
        padding: 4
        hoverEnabled: true
        Accessible.checkable: true
        Accessible.checked: selected
        Accessible.name: text
        background: Rectangle {
            radius: 9
            color: choice.selected ? panel.ink
                 : choice.down || choice.hovered ? panel.edge
                 : panel.light ? "#f1f1f1" : "#242424"
            border.color: choice.visualFocus ? panel.ink : panel.edge
            border.width: choice.visualFocus ? 2 : 1
            Behavior on color { ColorAnimation { duration: 100 } }
        }
        contentItem: Text {
            color: choice.selected ? (panel.light ? "white" : "black") : panel.ink
            text: choice.text
            font.family: choice.face
            font.pixelSize: choice.typeSize
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        opacity: enabled ? 1 : .4
    }

    Row {
        width: parent.width
        spacing: 8
        Repeater {
            model: ["Georgia", "Literata"]
            Choice {
                required property string modelData
                width: (panel.width - 16 - stepper.width) / 2
                text: modelData
                face: modelData
                typeSize: 17
                objectName: "readAlongFont_" + modelData
                selected: panel.prefs.typeface === modelData
                onClicked: panel.host.readAlongOptionPicked("typeface", modelData)
            }
        }
        Row {
            id: stepper
            Choice {
                width: panel.compact ? 32 : 40
                text: "A−"
                objectName: text
                enabled: panel.prefs.size > 16
                onClicked: panel.host.readAlongOptionPicked("size", panel.prefs.size - 2)
            }
            LabelText {
                width: 36
                height: 38
                text: Logic.readAlongSize(panel.prefs.size, panel.host.width)
                color: panel.ink
                horizontalAlignment: Text.AlignHCenter
            }
            Choice {
                width: panel.compact ? 32 : 40
                text: "A+"
                objectName: text
                enabled: panel.prefs.size < 42
                onClicked: panel.host.readAlongOptionPicked("size", panel.prefs.size + 2)
            }
        }
    }
    Row {
        width: parent.width
        spacing: 8
        LabelText { text: qsTr("Paper"); height: 38; width: panel.width - swatches.width - 8 }
        Row {
            id: swatches
            spacing: 8
            Repeater {
                model: ["black", "white"]
                Choice {
                    required property string modelData
                    width: panel.compact ? 82 : 96
                    text: modelData === "black" ? qsTr("Night") : qsTr("Day")
                    objectName: "readAlongPaper_" + modelData
                    selected: panel.prefs.paper === modelData
                    onClicked: panel.host.readAlongOptionPicked("paper", modelData)
                }
            }
        }
    }
    Rectangle { width: parent.width; height: 1; color: panel.edge }
    LabelText { text: qsTr("Spoken word") }
    Flow {
        width: panel.width
        spacing: 7
        Repeater {
            model: Logic.motionEffects
            Choice {
                required property string modelData
                required property int index
                readonly property int columns: panel.compact ? (index < 3 ? 3 : 2) : (index < 4 ? 4 : 3)
                width: Math.floor((panel.width - (columns - 1) * 7) / columns)
                text: modelData
                objectName: "readAlongStyle_" + modelData
                selected: panel.prefs.motion === modelData
                onClicked: panel.host.readAlongOptionPicked("motion", modelData)
            }
        }
    }
}
