import QtQuick
import ".."

Column {
    id: root

    required property string displayFamily
    required property bool signingUp
    required property bool googleAvailable
    property bool busy: false
    property string googleObjectName: ""
    signal googleRequested()

    readonly property url googleIcon: "../../assets/icons/google-sign-in.png"

    visible: googleAvailable

    AccountChoice {
        width: parent.width
        implicitHeight: 46
        objectName: root.googleObjectName
        enabled: !root.busy
        displayFamily: root.displayFamily
        displayWeight: Font.Medium
        iconSource: root.googleIcon
        title: root.signingUp ? qsTr("Sign up with Google") : qsTr("Sign in with Google")
        onChosen: root.googleRequested()
    }
}
