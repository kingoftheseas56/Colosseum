import QtQuick
import QtQuick.Layouts
import ".."

Column {
    id: root

    required property string displayFamily
    required property bool signingUp
    required property bool googleAvailable
    property bool microsoftAvailable: false
    property bool busy: false
    property bool microsoftPending: false
    property string googleObjectName: ""
    property string microsoftObjectName: ""
    property bool expanded: false
    signal googleRequested()
    signal microsoftRequested()
    signal microsoftCancelRequested()

    readonly property url googleIcon: "../../assets/icons/google-sign-in.png"
    readonly property url microsoftIcon: "../../assets/icons/microsoft-sign-in.png"

    visible: googleAvailable || microsoftAvailable || microsoftPending
    spacing: 7
    onVisibleChanged: if (!visible) expanded = false

    Theme { id: theme }

    AccountButton {
        id: toggle
        objectName: "accountProviderOptions"
        width: parent.width
        text: root.signingUp ? qsTr("Sign up with") : qsTr("Sign in with")
        Accessible.description: root.expanded ? qsTr("Hide sign-in options") : qsTr("Show sign-in options")
        displayFamily: root.displayFamily
        enabled: !root.busy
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
                    visible: root.googleAvailable
                    sourceSize.width: 36
                    sourceSize.height: 36
                    fillMode: Image.PreserveAspectFit
                    Accessible.ignored: true
                }

                Image {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    source: root.microsoftIcon
                    visible: root.microsoftAvailable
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
        visible: root.expanded && root.googleAvailable
        enabled: !root.busy
        displayFamily: root.displayFamily
        iconSource: root.googleIcon
        title: qsTr("Google")
        onChosen: root.googleRequested()
    }

    AccountChoice {
        width: parent.width
        implicitHeight: 46
        objectName: root.microsoftObjectName
        visible: root.expanded && root.microsoftAvailable
        enabled: !root.busy
        displayFamily: root.displayFamily
        iconSource: root.microsoftIcon
        title: qsTr("Microsoft")
        onChosen: root.microsoftRequested()
    }

    Text {
        width: parent.width
        visible: root.microsoftPending
        text: qsTr("Finish signing in to Microsoft in your browser.")
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: theme.fontSize(12)
        wrapMode: Text.WordWrap
    }

    AccountButton {
        width: parent.width
        visible: root.microsoftPending
        text: qsTr("Cancel Microsoft sign-in")
        variant: "link"
        displayFamily: root.displayFamily
        onClicked: root.microsoftCancelRequested()
    }
}
