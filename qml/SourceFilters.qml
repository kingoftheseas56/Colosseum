import QtQuick

Flow {
    id: pills
    property int currentIndex: 0
    property bool phoneLayout: false
    property real minimumChipTarget: 0
    property string namePrefix: "sourceQuality_"
    property bool outlined: false   // the chosen pill gets a gold ring instead of a gold fill
    required property var options
    required property string selected
    required property var countFor
    required property var labelFor
    signal picked(string value)
    Theme { id: theme }
    spacing: pills.phoneLayout ? 8 : 10
    focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
    Keys.onPressed: (event) => qualityKeys.handle(event)
    KeyboardCollectionController {
        id: qualityKeys; view: pills; orientation: "horizontal"; count: pills.options.length
        onActivated: (index) => pills.picked(pills.options[index])
    }
    Repeater {
        model: pills.options
        delegate: Rectangle {
            id: pill
            required property string modelData
            required property int index
            objectName: pills.namePrefix + pill.modelData
            property bool on: pills.selected === pill.modelData
            property int n: pills.countFor(pill.modelData)
            visible: n > 0 || pill.modelData === "all"
            width: Math.max(pills.minimumChipTarget, pillRow.implicitWidth + (pills.phoneLayout ? 24 : 36))
            height: Math.max(pills.minimumChipTarget, pills.phoneLayout ? 40 : 38)
            radius: height / 2
            color: pill.on && !pills.outlined ? theme.gold : (pMa.containsMouse ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05))
            border.width: pills.activeFocus && pills.currentIndex === index ? 2 : (pill.on && !pills.outlined ? 0 : 1)
            border.color: pills.activeFocus && pills.currentIndex === index || pill.on && pills.outlined ? theme.gold : theme.edge
            Row {
                id: pillRow; anchors.centerIn: parent; spacing: 8
                Text {
                    text: pills.labelFor(pill.modelData)
                    color: !pill.on ? theme.inkDim : pills.outlined ? theme.ink : "#1a1306"
                    font.family: theme.ui; font.pixelSize: 15; font.weight: pill.on && !pills.outlined ? Font.Bold : Font.Normal
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: pill.n
                    color: pill.on && !pills.outlined ? Qt.rgba(0.10, 0.075, 0.02, 0.7) : theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 12
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            MouseArea { id: pMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor; onClicked: {
                    pills.currentIndex = pill.index
                    pills.forceActiveFocus(Qt.MouseFocusReason)
                    pills.picked(pill.modelData)
                } }
        }
    }
}
