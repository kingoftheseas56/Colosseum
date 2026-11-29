pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var facts

    Theme { id: theme }
    readonly property real pageMargin: width < 590 ? 18 : 36
    readonly property real pageWidth: (width - 3 * pageMargin) / 2
    height: Math.max(leftPage.implicitHeight, rightPage.implicitHeight) + 2 * pageMargin

    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: -5
        radius: 9
        color: "#362319"
        border.color: "#836242"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        radius: 7
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#aa8e62" }
            GradientStop { position: 0.035; color: "#d7bd89" }
            GradientStop { position: 0.445; color: "#e4ce9b" }
            GradientStop { position: 0.5; color: "#8e704b" }
            GradientStop { position: 0.546; color: "#e7cca0" }
            GradientStop { position: 0.97; color: "#d4b785" }
            GradientStop { position: 1; color: "#a98c5c" }
        }
    }
    Column {
        id: leftPage
        x: root.pageMargin
        y: root.pageMargin
        width: root.pageWidth
        spacing: 15
        Text {
            width: parent.width
            text: qsTr("The Wizarding World")
            wrapMode: Text.WordWrap
            color: "#322120"
            font.family: theme.display
            font.pixelSize: root.width < 650 ? 22 : 34
        }
        Text {
            width: parent.width
            text: qsTr("J.K. Rowling’s seven novels, their eight film adaptations, and the Fantastic Beasts era beyond.")
            wrapMode: Text.WordWrap
            color: "#392723"
            font.family: theme.display
            font.pixelSize: root.width < 650 ? 14 : 19
            lineHeight: 1.33
        }
    }
    Column {
        id: rightPage
        x: root.pageMargin * 2 + root.pageWidth
        y: root.pageMargin
        width: root.pageWidth
        spacing: 10
        Repeater {
            model: root.facts
            delegate: Column {
                id: fact
                required property var modelData
                width: rightPage.width
                spacing: 3
                Text {
                    width: parent.width
                    text: fact.modelData.label
                    wrapMode: Text.WordWrap
                    color: "#5b4530"
                    font.family: theme.ui
                    font.pixelSize: root.width < 650 ? 10 : 12
                }
                Text {
                    width: parent.width
                    text: fact.modelData.value
                    wrapMode: Text.WordWrap
                    color: "#322120"
                    font.family: theme.display
                    font.pixelSize: root.width < 650 ? 13 : 16
                }
            }
        }
    }
}
