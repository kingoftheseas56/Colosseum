import QtQuick
import ".."

AccountPageFrame {
    id: root
    objectName: "accountTheatreSync"

    required property var nuvioAccount
    required property var stremioActions
    required property bool stremioAvailable
    property bool postSignup: false
    property string provider: ""
    property string cancelDetail: qsTr("Return to the welcome screen.")
    signal completed()
    signal cancelRequested()
    signal providerRequested(string provider)

    centeredCredentials: postSignup
    panelWidth: postSignup ? 388 : 560
    eyebrow: qsTr("COLOSSEUM · WELCOME")
    headline: qsTr("Sync your Theatre.")
    detail: qsTr("Bring your library, watched items, playback progress and addons into Colosseum. You'll review a preview before anything is imported.")

    function requestNuvioSignInBack() {
        return root.visible && root.provider === "nuvio" && providerLoader.status === Loader.Ready
            && providerLoader.item.visible && providerLoader.item.backFromSignInStep()
    }

    function clearSecrets() {
        if (providerLoader.status === Loader.Ready && typeof providerLoader.item.clearSecrets === "function")
            providerLoader.item.clearSecrets()
    }

    Column {
        width: parent.width
        visible: root.provider === ""
        spacing: 10

        AccountPanelHeader {
            visible: !root.postSignup
            kicker: qsTr("THEATRE SYNC")
            title: qsTr("Which service do you use?")
            copy: qsTr("This service will become your primary Theatre sync connection.")
        }

        Text {
            width: parent.width
            visible: root.postSignup
            text: qsTr("Sync Theatre")
            horizontalAlignment: Text.AlignHCenter
            color: postSignupTheme.ink
            font.family: root.credentialFont
            font.pixelSize: postSignupTheme.fontSize(26)
            font.weight: Font.Medium
            Theme { id: postSignupTheme }
        }

        Item { width: 1; height: 12 }

        AccountChoice {
            objectName: "accountTheatreChooseStremio"
            width: parent.width
            visible: root.stremioAvailable
            iconSource: "../../assets/icons/stremio-official.svg"
            title: qsTr("Stremio")
            detail: root.postSignup ? "" : qsTr("Sign in through your browser.")
            displayFamily: root.postSignup ? root.credentialFont : ""
            displayWeight: root.postSignup ? Font.Medium : Font.DemiBold
            onChosen: {
                if (root.postSignup)
                    root.providerRequested("stremio")
                else
                    root.provider = "stremio"
            }
        }

        AccountChoice {
            objectName: "accountTheatreChooseNuvio"
            width: parent.width
            visible: root.nuvioAccount && root.nuvioAccount.available
            iconSource: "../../assets/icons/nuvio-official.png"
            title: qsTr("Nuvio")
            detail: root.postSignup ? "" : qsTr("Sign in and choose the Nuvio profile to import.")
            displayFamily: root.postSignup ? root.credentialFont : ""
            displayWeight: root.postSignup ? Font.Medium : Font.DemiBold
            onChosen: {
                if (root.postSignup)
                    root.providerRequested("nuvio")
                else
                    root.provider = "nuvio"
            }
        }

        AccountChoice {
            objectName: "accountTheatrePickerCancel"
            width: parent.width
            visible: !root.postSignup
            title: qsTr("Cancel")
            detail: root.cancelDetail
            onChosen: root.cancelRequested()
        }

        AccountButton {
            objectName: "accountTheatreSkip"
            width: parent.width
            visible: root.postSignup
            text: qsTr("Skip for now")
            variant: "link"
            displayFamily: root.credentialFont
            displayWeight: Font.Medium
            onClicked: root.cancelRequested()
        }
    }

    Loader {
        id: providerLoader
        width: parent.width
        active: root.provider !== ""
        visible: active
        sourceComponent: root.provider === "nuvio" ? nuvioComponent : stremioComponent
        onLoaded: item.takeKeyboardFocus()
    }

    Component {
        id: stremioComponent
        StremioSyncPanel {
            shown: true
            firstRun: true
            actions: root.stremioActions
            onCompleted: root.completed()
            onCloseRequested: root.cancelRequested()
        }
    }

    Component {
        id: nuvioComponent
        NuvioAccountFlow {
            account: root.nuvioAccount
            firstRun: true
            onCompleted: root.completed()
            onCancelRequested: root.cancelRequested()
        }
    }
}
