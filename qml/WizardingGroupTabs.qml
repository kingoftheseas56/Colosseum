pragma ComponentBehavior: Bound
import QtQuick

Flow {
    id: root
    required property var titles
    required property string textFamily
    required property int currentIndex
    required property string automationPrefix
    property bool singleRow: false
    readonly property real fullRowWidth: titles.reduce((sum, title) => sum + Math.ceil(tabMetrics.advanceWidth(title)) + 32,
        Math.max(0, titles.length - 1) * spacing)
    readonly property bool needsPicker: singleRow && titles.length > 1 && fullRowWidth > width
    signal groupRequested(int index)

    FontMetrics {
        id: tabMetrics
        font.family: root.textFamily
        font.weight: Font.DemiBold
        font.pixelSize: 14
    }

    visible: titles.length > 1 && !needsPicker
    Theme { id: theme }
    spacing: 4
    Repeater {
        model: root.titles
        delegate: KeyboardAction {
            id: seriesButton
            required property string modelData
            required property int index
            width: Math.min(root.width, seriesText.implicitWidth + 32)
            height: 40
            accessibleName: seriesButton.modelData
            objectName: root.automationPrefix + seriesButton.index
            onTriggered: root.groupRequested(seriesButton.index)

            Rectangle {
                anchors.fill: parent
                radius: 18
                color: root.currentIndex === seriesButton.index ? "#15f0c44a"
                     : seriesButton.interactionActive ? "#0cffffff" : "transparent"
                border.color: root.currentIndex === seriesButton.index ? "#b3f0c44a" : "transparent"
            }
            Text {
                id: seriesText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 24)
                elide: Text.ElideRight
                text: seriesButton.modelData
                color: root.currentIndex === seriesButton.index ? theme.ink : theme.inkDim
                font.family: root.textFamily
                font.weight: Font.DemiBold
                font.pixelSize: 14
            }
        }
    }
}
