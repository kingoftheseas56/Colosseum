import QtQuick
import QtQuick.Controls
import ".." as App
import "Reader2Logic.js" as Logic

// section: "font" (typeface + size), "motion" (spoken-word animations) or "all"
// (touch: one sheet with everything, paper included).
Column {
    id: panel
    required property Item host
    property string section: "all"
    readonly property var prefs: host.narrationPage
    readonly property bool light: prefs.paper === "white"
    readonly property color ink: light ? "#121212" : "#fafafa"
    readonly property color muted: light ? "#565656" : "#bcbcbc"
    readonly property color edge: light ? "#25000000" : "#31ffffff"
    readonly property bool compact: width < 370
    readonly property bool list: section === "motion"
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
        property string glyph: ""
        property bool leading: false
        readonly property color tint: choice.selected ? (panel.light ? "white" : "black") : panel.ink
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
        contentItem: Item {
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: choice.leading ? 8 : Math.max(0, (parent.width - width) / 2)
                spacing: 9
                App.PlayerIcon {
                    visible: choice.glyph !== ""
                    width: 18; height: 18
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 16
                    kind: choice.glyph || "play"
                    ink: choice.tint
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    color: choice.tint
                    text: choice.text
                    font.family: choice.face
                    font.pixelSize: choice.typeSize
                }
            }
        }
        opacity: enabled ? 1 : .4
    }

    Row {
        visible: panel.section !== "motion"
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
        visible: panel.section === "all"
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
                    glyph: modelData === "black" ? "moon" : "sun"
                    objectName: "readAlongPaper_" + modelData
                    selected: panel.prefs.paper === modelData
                    onClicked: panel.host.readAlongOptionPicked("paper", modelData)
                }
            }
        }
    }
    Rectangle { visible: panel.section === "all"; width: parent.width; height: 1; color: panel.edge }
    LabelText { visible: panel.section === "all"; text: qsTr("Spoken word") }
    Flow {
        visible: panel.section !== "font"
        width: panel.width
        spacing: panel.list ? 4 : 7
        Repeater {
            model: Logic.motionEffects
            Choice {
                required property string modelData
                required property int index
                readonly property int columns: panel.list ? 1 : panel.compact ? (index < 3 ? 3 : 2) : (index < 4 ? 4 : 3)
                width: Math.floor((panel.width - (columns - 1) * 7) / columns)
                height: panel.list ? 36 : 38
                text: modelData
                glyph: modelData
                leading: panel.list
                objectName: "readAlongStyle_" + modelData
                selected: panel.prefs.motion === modelData
                onClicked: panel.host.readAlongOptionPicked("motion", modelData)
            }
        }
    }
}
