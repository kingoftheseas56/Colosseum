// PRE-FLIGHT DRAFT STATUS: uncompiled / untested / unexecuted / unadopted / unverified.

import QtQuick
import ".."

AccountPageFrame {
    id: root
    objectName: "accountCreate"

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

    signal signInRequested()

    function passwordCodePoints(value) {
        let count = 0
        for (let i = 0; i < value.length; ++i) {
            const first = value.charCodeAt(i)
            if (first >= 0xD800 && first <= 0xDBFF
                && i + 1 < value.length) {
                const second = value.charCodeAt(i + 1)
                if (second >= 0xDC00 && second <= 0xDFFF)
                    ++i
            }
            ++count
        }
        return count
    }

    function usernameValid(value) {
        return /^[A-Za-z0-9](?:[A-Za-z0-9_]{1,22}[A-Za-z0-9])$/.test(value)
    }

    function clearSecrets() {
        passwordField.clear()
        confirmField.clear()
    }

    function submit() {
        validationMessage = ""
        const username = usernameField.text.trim()

        if (!usernameValid(username)) {
            validationMessage = "Use 3–24 letters, numbers, or underscores, with a letter or number at both ends."
            return
        }

        const count = passwordCodePoints(passwordField.text)
        if (count < 8 || count > 128) {
            validationMessage = "Use a password of 8–128 characters."
            return
        }

        if (passwordField.text !== confirmField.text) {
            validationMessage = "Those passwords do not match."
            return
        }

        if (controller)
            controller.createAccount(username, passwordField.text)
    }

    AccountCredentialHeader {
        width: parent.width
        displayFamily: root.credentialFont
        signingUp: true
        signInObjectName: "accountCreateSignIn"
        onSignInRequested: {
            root.clearSecrets()
            root.signInRequested()
        }
    }

    Item { width: 1; height: 18 }

    AccountField {
        id: usernameField
        uiFamily: root.credentialUiFont
        width: parent.width
        label: "Username"
        placeholderText: "Choose a username"
        controlObjectName: "accountCreateUsername"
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
        placeholderText: "Create a password"
        controlObjectName: "accountCreatePassword"
        password: true
        maximumLength: 512
        onAccepted: confirmField.forceInputFocus()
    }

    Item { width: 1; height: 16 }

    AccountField {
        id: confirmField
        uiFamily: root.credentialUiFont
        width: parent.width
        label: "Confirm password"
        placeholderText: "Enter it again"
        controlObjectName: "accountCreateConfirmPassword"
        password: true
        maximumLength: 512
        onAccepted: root.submit()
    }

    Text {
        width: parent.width
        visible: root.validationMessage.length > 0
            || (root.controller
                && root.controller.lastErrorMessage
                && root.controller.lastErrorMessage.length > 0)
        text: root.validationMessage.length > 0
            ? root.validationMessage
            : root.controller ? root.controller.lastErrorMessage || "" : ""
        color: "#f0a3a3"
        font.family: validationTheme.ui
        font.pixelSize: 12
        wrapMode: Text.WordWrap
        Theme { id: validationTheme }
    }

    Item { width: 1; height: 16 }

    AccountButton {
        objectName: "accountCreateSubmit"
        width: parent.width
        text: root.controller && root.controller.busy ? qsTr("Signing up…") : qsTr("Sign up")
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
        signingUp: true
        googleAvailable: !!root.controller && root.controller.googleContinueAvailable === true
        microsoftAvailable: !!root.controller && root.controller.microsoftAvailable === true
        microsoftPending: !!root.controller && root.controller.microsoftBrowserPending === true
        googleObjectName: "accountCreateGoogle"
        microsoftObjectName: "accountCreateMicrosoft"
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
        objectName: "accountCreateContinueLocal"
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
