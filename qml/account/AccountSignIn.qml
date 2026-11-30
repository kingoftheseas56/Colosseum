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
        if (controller && typeof controller.refreshMicrosoftAvailability === "function")
            controller.refreshMicrosoftAvailability()
    }
    centeredCredentials: true
    panelWidth: 388

    signal forgotPasswordRequested()
    signal createAccountRequested()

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

    AccountCredentialHeader {
        width: parent.width
        displayFamily: root.credentialFont
        signingUp: false
        signUpObjectName: "accountSignInCreate"
        onSignUpRequested: {
            root.clearSecrets()
            root.createAccountRequested()
        }
    }

    Item { width: 1; height: 18 }

    AccountField {
        id: usernameField
        uiFamily: root.credentialUiFont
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
        uiFamily: root.credentialUiFont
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
        text: qsTr("Forgot password?")
        variant: "link"
        displayFamily: root.credentialUiFont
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
        text: root.controller && root.controller.busy ? qsTr("Signing in…") : qsTr("Sign in")
        variant: "primary"
        displayFamily: root.credentialFont
        enabled: !root.controller || !root.controller.busy
        onClicked: root.submit()
    }

    Item { width: 1; height: 12; visible: googleContinue.visible }

    AccountProviderChoices {
        id: googleContinue
        width: parent.width
        displayFamily: root.credentialFont
        signingUp: false
        googleAvailable: !!root.controller && root.controller.googleContinueAvailable === true
        microsoftAvailable: !!root.controller && root.controller.microsoftAvailable === true
        microsoftPending: !!root.controller && root.controller.microsoftBrowserPending === true
        googleObjectName: "accountSignInGoogle"
        microsoftObjectName: "accountSignInMicrosoft"
        busy: !!root.controller && root.controller.busy === true
        onGoogleRequested: {
            root.validationMessage = ""
            root.clearSecrets()
            root.controller.continueWithGoogle()
        }
        onMicrosoftRequested: {
            root.validationMessage = ""
            root.clearSecrets()
            root.controller.continueWithMicrosoft()
        }
        onMicrosoftCancelRequested: root.controller.cancelMicrosoftSignIn()
    }

    Item { width: 1; height: 10 }

    AccountButton {
        objectName: "accountSignInContinueLocal"
        width: parent.width
        text: qsTr("Continue without an account")
        variant: "guest"
        displayFamily: root.credentialFont
        onClicked: {
            root.clearSecrets()
            if (root.controller)
                root.controller.continueWithoutAccount()
        }
    }

}
