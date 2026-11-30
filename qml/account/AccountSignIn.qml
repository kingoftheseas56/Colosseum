// PRE-FLIGHT DRAFT STATUS: uncompiled / untested / unexecuted / unadopted / unverified.

import QtQuick
import ".."

AccountPageFrame {
    id: root
    objectName: "accountSignIn"

    property var controller: null
    property string validationMessage: ""

    Component.onCompleted: {
        if (controller && typeof controller.refreshGoogleAvailability === "function")
            controller.refreshGoogleAvailability()
    }
    property bool stremioAvailable: false
    property bool nuvioAvailable: false
    readonly property string theatreSyncProviders: stremioAvailable && nuvioAvailable
        ? qsTr("Stremio or Nuvio") : nuvioAvailable ? qsTr("Nuvio") : qsTr("Stremio")

    eyebrow: "COLOSSEUM · ACCOUNT"
    headline: "Welcome back."
    detail: qsTr("Use your Colosseum account to restore your Collection, activity and preferences on this device.")
    panelWidth: 560

    signal forgotPasswordRequested()
    signal createAccountRequested()
    signal theatreSyncRequested()

    function clearSecrets() {
        passwordField.clear()
    }

    function submit() {
        validationMessage = ""
        const username = usernameField.text.trim()
        if (username.length === 0 || passwordField.text.length === 0) {
            validationMessage = "Enter your username and password."
            return
        }
        if (controller)
            controller.signIn(username, passwordField.text)
    }

    AccountPanelHeader {
        kicker: qsTr("ACCOUNT")
        title: qsTr("Sign in to Colosseum")
    }

    Item { width: 1; height: 18 }

    AccountField {
        id: usernameField
        width: parent.width
        label: "Username"
        placeholderText: "Your username"
        controlObjectName: "accountSignInUsername"
        maximumLength: 24
        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhPreferLowercase
        onAccepted: passwordField.forceInputFocus()
    }

    Item { width: 1; height: 16 }

    AccountField {
        id: passwordField
        width: parent.width
        label: "Password"
        placeholderText: "Your password"
        controlObjectName: "accountSignInPassword"
        password: true
        maximumLength: 512
        onAccepted: root.submit()
    }

    Item { width: 1; height: 10 }

    AccountButton {
        objectName: "accountSignInForgot"
        text: "Forgot password?"
        variant: "link"
        implicitWidth: contentItem.implicitWidth + 16
        onClicked: {
            root.clearSecrets()
            root.forgotPasswordRequested()
        }
    }

    Text {
        objectName: "accountSignInError"
        width: parent.width
        visible: root.validationMessage.length > 0
            || (root.controller
                && root.controller.lastErrorMessage
                && root.controller.lastErrorMessage.length > 0)
        text: root.validationMessage.length > 0
            ? root.validationMessage
            : root.controller ? root.controller.lastErrorMessage || "" : ""
        color: "#f0a3a3"
        font.family: errorTheme.ui
        font.pixelSize: 12
        wrapMode: Text.WordWrap

        Theme { id: errorTheme }
    }

    Item { width: 1; height: 12 }

    AccountButton {
        objectName: "accountSignInSubmit"
        width: parent.width
        text: root.controller && root.controller.busy ? "Signing in…" : "Sign in"
        variant: "primary"
        enabled: !root.controller || !root.controller.busy
        onClicked: root.submit()
    }

    Item { width: 1; height: 12; visible: googleSignIn.visible }

    AccountButton {
        id: googleSignIn
        objectName: "accountSignInGoogle"
        width: parent.width
        visible: root.controller && root.controller.googleAvailable === true
        enabled: visible && !root.controller.busy
        text: qsTr("Sign in with Google")
        onClicked: {
            root.validationMessage = ""
            root.clearSecrets()
            root.controller.signInWithGoogle()
        }
    }

    Item { width: 1; height: 12 }

    AccountButton {
        objectName: "accountSignInCreate"
        width: parent.width
        text: "Create account"
        onClicked: {
            root.clearSecrets()
            root.createAccountRequested()
        }
    }

    Item { width: 1; height: 10 }

    AccountButton {
        objectName: "accountSignInContinueLocal"
        width: parent.width
        text: "Continue without account"
        variant: "link"
        onClicked: {
            root.clearSecrets()
            if (root.controller)
                root.controller.continueWithoutAccount()
        }
    }

    Item { width: 1; height: 12; visible: theatreChoice.visible }

    AccountChoice {
        id: theatreChoice
        objectName: "accountSignInTheatreSync"
        width: parent.width
        visible: root.stremioAvailable || root.nuvioAvailable
        iconSource: root.stremioAvailable ? "../../assets/icons/stremio-official.svg"
            : root.nuvioAvailable ? "../../assets/icons/nuvio-official.png" : ""
        secondIconSource: root.stremioAvailable && root.nuvioAvailable ? "../../assets/icons/nuvio-official.png" : ""
        title: qsTr("Sync your Theatre")
        detail: qsTr("Connect %1 without a Colosseum account.").arg(root.theatreSyncProviders)
        onChosen: {
            root.clearSecrets()
            root.theatreSyncRequested()
        }
    }
}
