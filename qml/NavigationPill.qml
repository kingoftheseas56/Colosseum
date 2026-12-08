import QtQuick

Item {
    id: pill

    property string label: ""
    property bool active: false
    readonly property bool activeState: active
    property bool comingSoon: false
    property bool showStatus: true
    property bool shellStyle: true
    property bool managedFocus: false
    property bool keyboardFocused: false
    property string inputObjectName: ""
    property real minimumWidth: 0
    property real horizontalPadding: 0
    property real minimumTouchHeight: 0
    property real faceHeight: height
    property real faceRadius: shellStyle ? height / 2 : 14
    property bool roundLabelWidth: false
    property int labelSize: 14
    property int statusSize: 8
    property int statusSpacing: 6

    readonly property bool hot: !comingSoon && (input.interactionActive || keyboardFocused)
    readonly property real labelWidth: comingSoon && showStatus ? content.implicitWidth : labelText.implicitWidth
    implicitWidth: Math.max(minimumWidth, (roundLabelWidth ? Math.ceil(labelWidth) : labelWidth) + horizontalPadding)
    signal triggered()

    Theme { id: theme }

    Rectangle {
        anchors.centerIn: parent
        width: pill.width
        height: pill.faceHeight
        radius: Math.min(pill.faceRadius, height / 2)
        color: pill.active ? theme.gold : pill.shellStyle
            ? (pill.hot ? theme.glassHi : "transparent")
            : (pill.hot ? theme.edgeSubtle : theme.glassSubtle)
        border.width: pill.active && !pill.shellStyle ? 0 : 1
        border.color: pill.shellStyle ? (!pill.active && pill.hot ? theme.edge : "transparent") : theme.edgeSubtle

        Behavior on color {
            enabled: !pill.shellStyle
            ColorAnimation { duration: 140 }
        }

        FocusRing { anchors.fill: parent; radius: parent.radius; shown: pill.keyboardFocused }
    }

    Row {
        id: content
        anchors.centerIn: parent
        spacing: pill.statusSpacing
        Text {
            id: labelText
            text: pill.label
            color: pill.active ? (pill.shellStyle ? "#1a1408" : "#17120a")
                : (!pill.shellStyle || pill.hot ? theme.ink : theme.inkDim)
            opacity: pill.comingSoon ? 0.6 : 1
            font.family: theme.ui
            font.pixelSize: pill.labelSize
            font.weight: pill.active || !pill.shellStyle ? Font.DemiBold : Font.Medium
            anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle {
            visible: pill.comingSoon && pill.showStatus
            anchors.verticalCenter: parent.verticalCenter
            radius: 4
            height: 15
            width: soon.implicitWidth + 10
            color: Qt.rgba(1, 1, 1, 0.1)
            Text {
                id: soon
                anchors.centerIn: parent
                text: "SOON"
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: pill.statusSize
                font.letterSpacing: 0.8
            }
        }
    }

    KeyboardAction {
        id: input
        objectName: pill.inputObjectName
        anchors.fill: parent
        anchors.topMargin: -Math.max(0, (pill.minimumTouchHeight - pill.height) / 2)
        anchors.bottomMargin: anchors.topMargin
        enabled: !pill.comingSoon
        focusEnabled: !pill.managedFocus && visible && enabled
        focusOnPointer: !pill.managedFocus
        showFocusFrame: !pill.managedFocus
        accessibleName: pill.label + (pill.comingSoon ? ", Coming Soon" : "")
        focusRadius: pill.faceHeight / 2
        onTriggered: pill.triggered()
    }
}
