import QtQuick
import QtQuick.Layouts
import ".."

Column {
    id: root

    required property string displayFamily
    required property bool signingUp
    required property bool googleAvailable
    property string googleObjectName: ""
    property bool expanded: false
    signal googleRequested()

    readonly property url googleIcon: "../../assets/icons/google-sign-in.png"

    visible: googleAvailable
    spacing: 7
    onVisibleChanged: if (!visible) expanded = false

    Theme { id: theme }

    AccountButton {
        id: toggle
        objectName: "accountProviderOptions"
        width: parent.width
        text: root.signingUp ? qsTr("Sign up with") : qsTr("Sign in with")
        Accessible.name: qsTr("%1 Google").arg(text)
        Accessible.description: root.expanded ? qsTr("Hide sign-in options") : qsTr("Show sign-in options")
        displayFamily: root.displayFamily
        onClicked: root.expanded = !root.expanded

        contentItem: Item {
            implicitHeight: optionsRow.implicitHeight
            implicitWidth: optionsRow.implicitWidth + 24

            RowLayout {
                id: optionsRow
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 9

                Text {
                    Layout.fillWidth: true
                    text: toggle.text
                    font.family: toggle.labelFamily
                    font.pixelSize: toggle.labelSize
                    font.weight: Font.DemiBold
                    color: theme.ink
                    elide: Text.ElideRight
                }

                Image {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    source: root.googleIcon
                    sourceSize.width: 36
                    sourceSize.height: 36
                    fillMode: Image.PreserveAspectFit
                    Accessible.ignored: true
                }

                Image {
                    Layout.preferredWidth: 14
                    Layout.preferredHeight: 14
                    source: "../../assets/icons/lucide/chevron-right.svg"
                    sourceSize.width: 28
                    sourceSize.height: 28
                    rotation: root.expanded ? -90 : 90
                    opacity: 0.72
                    Accessible.ignored: true
                }
            }
        }
    }

    AccountChoice {
        width: parent.width
        implicitHeight: 46
        objectName: root.googleObjectName
        visible: root.expanded
        displayFamily: root.displayFamily
        iconSource: root.googleIcon
        title: qsTr("Google")
        onChosen: root.googleRequested()
    }
}
