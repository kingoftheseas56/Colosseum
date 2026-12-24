import QtQuick
import QtQuick.Controls.Basic

Item {
    id: control
    required property var sourcePicker
    property bool fitContent: false
    property real touchTargetSize: 44
    readonly property bool checked: sourcePicker.smartPlayQuality !== "off"
    property string explanationText: qsTr("Smart Pick starts a streaming source automatically at your preferred quality. Turn it off to choose a source yourself.")
    readonly property real actionSize: Math.max(44, touchTargetSize)
    readonly property real qualityWidth: Math.ceil(Math.max(qualityMetrics.advanceWidth(qsTr("1080p")),
        qualityMetrics.advanceWidth(qsTr("4K")), qualityMetrics.advanceWidth(qsTr("Off"))))
    implicitWidth: fitContent ? Math.ceil(nameLabel.implicitWidth) + qualityWidth + switchGraphic.width
                                + 2 * labels.spacing + 24 + actionSize : 208 + actionSize
    implicitHeight: actionSize
    width: implicitWidth
    height: implicitHeight

    Theme { id: theme }

    Rectangle {
        width: parent.width - control.actionSize
        height: 44
        anchors.verticalCenter: parent.verticalCenter
        radius: 11
        color: toggleAction.interactionActive ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
        border.width: 1
        border.color: control.checked ? Qt.rgba(0.94, 0.77, 0.29, 0.45) : theme.edge
        Row {
            id: labels
            anchors.centerIn: parent
            spacing: 8
            Text {
                id: nameLabel
                text: qsTr("Smart Pick")
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 12
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: qualityLabel
                text: !control.checked ? qsTr("Off") : control.sourcePicker.smartPlayQuality === "4k" ? qsTr("4K")
                    : control.sourcePicker.smartPlayQuality === "on" ? qsTr("On") : qsTr("1080p")
                horizontalAlignment: Text.AlignHCenter
                Binding on width {
                    when: control.fitContent
                    value: control.qualityWidth
                }
                color: control.checked ? theme.gold : theme.inkDim
                font.family: theme.ui
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
            }
            FontMetrics { id: qualityMetrics; font: qualityLabel.font }
            Rectangle {
                id: switchGraphic
                width: 30; height: 18; radius: 9
                color: control.checked ? theme.gold : Qt.rgba(1, 1, 1, 0.18)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    x: control.checked ? 14 : 3; y: 3
                    width: 12; height: 12; radius: 6
                    color: control.checked ? "#1a1306" : theme.inkDim
                }
            }
        }
        KeyboardAction {
            id: toggleAction
            objectName: "smartPickSwitch"
            width: parent.width
            height: control.height
            anchors.verticalCenter: parent.verticalCenter
            spaceActivates: true
            accessibleName: qsTr("Smart Pick")
            accessibleDescription: control.explanationText
            Accessible.role: Accessible.CheckBox
            Accessible.checkable: true
            Accessible.checked: control.checked
            Accessible.onToggleAction: activate(Qt.OtherFocusReason)
            onTriggered: control.sourcePicker.setSmartPickEnabled(!control.checked)
        }
    }
    KeyboardAction {
        id: infoAction
        objectName: "smartPickInfo"
        anchors.right: parent.right
        width: control.actionSize; height: control.actionSize
        spaceActivates: true
        accessibleName: qsTr("About Smart Pick")
        accessibleDescription: control.explanationText
        Keys.onEscapePressed: explanation.close()
        onTriggered: {
            explanation.open()
            explanationTimer.restart()
        }
        Text {
            anchors.centerIn: parent
            text: qsTr("ⓘ")
            font.family: theme.ui
            font.pixelSize: 19
            color: infoAction.interactionActive ? theme.gold : theme.inkDim
        }
    }
    Timer {
        id: explanationTimer
        interval: 12000
        onTriggered: explanation.close()
    }
    Popup {
        id: explanation
        objectName: "smartPickExplanation"
        parent: Overlay.overlay
        width: Math.min(340, Math.max(0, parent ? parent.width - 24 : 340))
        x: Math.max(12, Math.min(parent ? parent.width - width - 12 : 12,
                               infoAction.mapToItem(parent, 0, 0).x + infoAction.width - width))
        y: Math.max(12, Math.min(parent ? parent.height - height - 12 : 12,
                               infoAction.mapToItem(parent, 0, infoAction.height).y + 8))
        padding: 14
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: explanationTimer.stop()
        background: Rectangle {
            radius: 11
            color: "#171a22"
            border.width: 1
            border.color: theme.edge
        }
        contentItem: Text {
            text: control.explanationText
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 13
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
    }
}
