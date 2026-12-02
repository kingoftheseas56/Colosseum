pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var titles
    required property string textFamily
    required property int currentIndex
    required property string automationPrefix
    property string pickerName: automationPrefix + "Picker"
    property string pickerLabel: qsTr("Category")
    property string pickerDescription: qsTr("Choose a category")
    readonly property var tabWidths: {
        tabMetrics.font
        return titles.map(title => Math.ceil(tabMetrics.advanceWidth(title)) + 32)
    }
    readonly property real fullRowWidth: tabWidths.reduce((sum, tabWidth) => sum + tabWidth,
        Math.max(0, titles.length - 1) * tabs.spacing)
    readonly property bool needsPicker: titles.length > 1 && fullRowWidth > width
    signal groupRequested(int index)

    visible: titles.length > 1
    implicitHeight: !visible ? 0 : needsPicker ? picker.implicitHeight : tabs.implicitHeight

    function focusTab(index) {
        const tab = tabRepeater.itemAt(Math.max(0, Math.min(titles.length - 1, index)))
        if (tab && tab.visible) tab.forceActiveFocus(Qt.TabFocusReason)
    }

    FontMetrics {
        id: tabMetrics
        font.family: root.textFamily
        font.weight: Font.DemiBold
        font.pixelSize: 14
    }

    Theme { id: theme }
    Row {
        id: tabs
        visible: !root.needsPicker
        spacing: 4

        Repeater {
            id: tabRepeater
            model: root.titles
            delegate: KeyboardAction {
                id: seriesButton
                required property string modelData
                required property int index
                width: root.tabWidths[index] ?? 0
                height: 40
                accessibleName: seriesButton.modelData
                Accessible.role: Accessible.PageTab
                Accessible.selected: root.currentIndex === seriesButton.index
                objectName: root.automationPrefix + seriesButton.index
                onTriggered: root.groupRequested(seriesButton.index)
                Keys.onLeftPressed: root.focusTab(seriesButton.index - 1)
                Keys.onRightPressed: root.focusTab(seriesButton.index + 1)

                Rectangle {
                    anchors.fill: parent
                    radius: 18
                    color: root.currentIndex === seriesButton.index ? "#15f0c44a"
                         : seriesButton.interactionActive ? "#0cffffff" : "transparent"
                    border.color: root.currentIndex === seriesButton.index ? "#b3f0c44a" : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: seriesButton.modelData
                    color: root.currentIndex === seriesButton.index ? theme.ink : theme.inkDim
                    font.family: root.textFamily
                    font.weight: Font.DemiBold
                    font.pixelSize: 14
                }
            }
        }
    }

    DiscoverPicker {
        id: picker
        objectName: root.pickerName
        automationName: root.pickerName
        visible: root.needsPicker
        width: Math.min(root.width, 520)
        height: implicitHeight
        options: visible ? root.titles.map((title, index) => ({ key: String(index), text: title })) : []
        currentKey: String(root.currentIndex)
        label: root.pickerLabel
        actionAccessibleName: current ? qsTr("%1: %2").arg(label).arg(current.text) : label
        actionAccessibleDescription: root.pickerDescription
        clearable: false
        openOnDown: true
        wrapLongLabels: true
        onPicked: key => root.groupRequested(Number(key))
    }
}
