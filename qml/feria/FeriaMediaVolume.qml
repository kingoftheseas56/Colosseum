pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../account" as AccountUi

RowLayout {
    id: volume
    required property real level
    required property QtObject colors
    property string namePrefix: "feriaMedia"
    property string nameSuffix: ""
    signal step(int direction)
    spacing: 3

    component StepButton: AccountUi.AccountButton {
        implicitWidth: 30
        implicitHeight: 34
        variant: "tab"
    }
    StepButton {
        objectName: volume.namePrefix + "Softer" + volume.nameSuffix
        text: "−"
        Accessible.name: "Lower player volume"
        enabled: volume.level > 0
        onClicked: volume.step(-1)
    }
    Text {
        objectName: volume.namePrefix + "Volume" + volume.nameSuffix
        Layout.preferredWidth: 42
        font.family: volume.colors.ui
        font.pixelSize: 13
        color: volume.colors.inkDim
        text: Math.round(100 * volume.level) + "%"
        horizontalAlignment: Text.AlignHCenter
        Accessible.name: "Player volume " + text
    }
    StepButton {
        objectName: volume.namePrefix + "Louder" + volume.nameSuffix
        text: "+"
        Accessible.name: "Raise player volume"
        enabled: volume.level < 1
        onClicked: volume.step(1)
    }
}
