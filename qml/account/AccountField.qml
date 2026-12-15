// PRE-FLIGHT DRAFT STATUS: uncompiled / untested / unexecuted / unadopted / unverified.

import QtQuick
import QtQuick.Controls.Basic
import ".."

Item {
    id: root

    property string label: ""
    property string hint: ""
    property string placeholderText: ""
    property bool password: false
    property bool reveal: false
    property string uiFamily: theme.ui
    property alias text: field.text
    property alias inputMethodHints: field.inputMethodHints
    property alias maximumLength: field.maximumLength
    property string controlObjectName: ""

    signal accepted()

    implicitHeight: labelText.implicitHeight
        + (root.hint.length > 0 ? hintText.implicitHeight + 4 : 0)
        + 10
        + field.height
    implicitWidth: 400

    Theme { id: theme }

    Text {
        id: labelText
        objectName: root.controlObjectName.length > 0
            ? root.controlObjectName + "Label" : ""
        anchors.left: parent.left
        anchors.top: parent.top
        text: root.label
        color: theme.inkDim
        font.family: root.uiFamily
        font.pixelSize: theme.fontSize(12)
        font.weight: Font.DemiBold
    }

    Text {
        id: hintText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: labelText.bottom
        anchors.topMargin: 4
        visible: root.hint.length > 0
        text: root.hint
        color: theme.inkDimmer
        font.family: root.uiFamily
        font.pixelSize: theme.fontSize(11)
        wrapMode: Text.WordWrap
    }

    TextField {
        id: field
        objectName: root.controlObjectName
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: root.hint.length > 0 ? hintText.bottom : labelText.bottom
        anchors.topMargin: 10
        // Content-driven on Android large text; 46 at the default scale (desktop unchanged).
        height: Math.max(46, Math.ceil(theme.fontSize(13) * 1.5) + 22)
        leftPadding: 14
        rightPadding: root.password ? 60 : 14
        color: theme.ink
        placeholderTextColor: theme.inkDimmer
        placeholderText: root.placeholderText
        font.family: root.uiFamily
        font.pixelSize: theme.fontSize(13)
        echoMode: root.password && !root.reveal
            ? TextInput.Password
            : TextInput.Normal
        selectByMouse: true

        background: Rectangle {
            radius: 12
            color: Qt.rgba(0.015, 0.018, 0.03, 0.68)
            border.width: field.activeFocus ? 2 : 1
            border.color: field.activeFocus ? theme.gold : theme.edge
        }

        onAccepted: root.accepted()
        // A remote's OK is not a tap: open the on-screen keyboard first, then submit as usual.
        Keys.onPressed: function(event) {
            if (field.Window.window?.televisionMode === true && !Qt.inputMethod.visible
                    && (event.key === Qt.Key_Select || event.key === Qt.Key_Enter
                        || event.key === Qt.Key_Return)) {
                Qt.inputMethod.show()
                event.accepted = true
            }
        }
    }

    Button {
        id: revealButton
        objectName: root.controlObjectName.length > 0
            ? root.controlObjectName + "Reveal"
            : ""
        visible: root.password
        anchors.right: field.right
        anchors.rightMargin: 8
        anchors.verticalCenter: field.verticalCenter
        width: 44
        height: 44
        flat: true
        focusPolicy: Qt.StrongFocus
        Accessible.name: root.reveal ? qsTr("Hide password") : qsTr("Show password")

        contentItem: Item {
            Image {
                anchors.centerIn: parent
                width: 17
                height: width
                source: root.reveal ? "../../assets/icons/lucide/eye-off.svg" : "../../assets/icons/lucide/eye.svg"
                sourceSize.width: 34
                sourceSize.height: 34
                opacity: revealButton.hovered ? 1 : 0.72
                Accessible.ignored: true
            }
        }

        background: Rectangle {
            radius: 7
            border.width: revealButton.activeFocus ? 1 : 0
            border.color: theme.gold
            color: revealButton.hovered
                ? Qt.rgba(1, 1, 1, 0.07)
                : "transparent"
        }

        onClicked: root.reveal = !root.reveal
    }

    function clear() {
        field.text = ""
        root.reveal = false
    }

    function forceInputFocus() {
        field.forceActiveFocus()
    }
}
