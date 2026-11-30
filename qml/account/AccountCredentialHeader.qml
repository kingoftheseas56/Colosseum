import QtQuick
import QtQuick.Layouts
import ".."

Column {
    id: root

    required property string displayFamily
    required property bool signingUp
    property string signInObjectName: ""
    property string signUpObjectName: ""

    signal signInRequested()
    signal signUpRequested()

    spacing: 12

    Theme { id: theme }

    Image {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 58
        height: width
        source: "../../assets/icons/colosseum.svg"
        sourceSize.width: 116
        sourceSize.height: 116
        fillMode: Image.PreserveAspectFit
        Accessible.ignored: true
    }

    Text {
        width: parent.width
        text: qsTr("Colosseum")
        color: theme.ink
        horizontalAlignment: Text.AlignHCenter
        font.family: root.displayFamily
        font.pixelSize: theme.fontSize(32)
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }

    Rectangle {
        width: parent.width
        height: tabs.implicitHeight + 8
        radius: 10
        color: Qt.rgba(0.06, 0.07, 0.11, 0.85)
        border.width: 1
        border.color: theme.edge

        RowLayout {
            id: tabs
            anchors.fill: parent
            anchors.margins: 4
            spacing: 4

            AccountButton {
                objectName: root.signInObjectName
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                text: qsTr("Sign in")
                icon.source: "../../assets/icons/lucide/log-in.svg"
                variant: "tab"
                selected: !root.signingUp
                displayFamily: root.displayFamily
                onClicked: if (root.signingUp) root.signInRequested()
            }

            AccountButton {
                objectName: root.signUpObjectName
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                text: qsTr("Sign up")
                icon.source: "../../assets/icons/lucide/user-plus.svg"
                variant: "tab"
                selected: root.signingUp
                displayFamily: root.displayFamily
                onClicked: if (!root.signingUp) root.signUpRequested()
            }
        }
    }
}
