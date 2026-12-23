import QtQuick
import ".."

Column {
    id: root

    required property string displayFamily
    required property bool signingUp
    required property var controller
    readonly property bool googleAvailable: controller?.googleContinueAvailable === true
    readonly property string availability: controller?.googleAvailabilityState
        || (googleAvailable ? "ready" : "idle")
    property int retryDelay: 3000
    property bool busy: false
    property string googleObjectName: ""
    signal googleRequested()

    readonly property url googleIcon: "../../assets/icons/google-sign-in.png"

    visible: !!controller && controller.accountFeaturesAvailable !== false && availability !== "unsupported"

    function checkAvailability() {
        if (visible && !busy && !googleAvailable && availability !== "checking"
                && typeof controller?.refreshGoogleAvailability === "function")
            controller.refreshGoogleAvailability()
    }

    onVisibleChanged: {
        retryDelay = 3000
        if (visible) Qt.callLater(checkAvailability)
    }
    Component.onCompleted: Qt.callLater(checkAvailability)
    onBusyChanged: if (!busy && availability === "idle") Qt.callLater(checkAvailability)
    onGoogleAvailableChanged: if (googleAvailable) retryDelay = 3000

    Timer {
        interval: root.retryDelay
        running: root.visible && !root.busy && !root.googleAvailable && root.availability === "retry"
        onTriggered: {
            root.retryDelay = Math.min(30000, root.retryDelay * 2)
            root.checkAvailability()
        }
    }

    AccountChoice {
        width: parent.width
        implicitHeight: detail ? 64 : 46
        objectName: root.googleObjectName
        enabled: !root.busy && (root.googleAvailable || root.availability === "retry")
        displayFamily: root.displayFamily
        displayWeight: Font.Medium
        iconSource: root.googleIcon
        title: root.signingUp ? qsTr("Sign up with Google") : qsTr("Sign in with Google")
        detail: root.googleAvailable ? ""
            : root.availability === "disabled" ? qsTr("Google sign-in is unavailable.")
            : root.availability === "retry" ? qsTr("Retrying automatically. Tap to retry now.")
            : qsTr("Checking availability…")
        onChosen: {
            if (!enabled) return
            if (root.googleAvailable) root.googleRequested()
            else root.checkAvailability()
        }
    }
}
