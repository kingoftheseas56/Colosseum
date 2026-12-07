// Keep native folder confirmation and identity decisions reachable after retiring the browser page.
import QtQuick
import QtQuick.Controls
Item {
    id: root
    property var library: null
    property bool reviewEnabled: true
    property bool ceremonyDismissed: false
    readonly property bool checkingDuplicates: !!(library && library.checkingImportDuplicates)
    readonly property bool cardVisible: !!(library && library.cardVisible)
    readonly property var ceremonies: library ? library.identityCeremonies || [] : []
    readonly property var selection: library ? library.folderSelection || ({}) : ({})
    readonly property bool modalOpen: !!selection.root || cardVisible || ceremony.opened || duplicateCheck.opened
    function initialize() {
        if (!library) return
        if (typeof library.offerUnconfirmedRoots === "function") library.offerUnconfirmedRoots()
        if (typeof library.rescanDegradedRoots === "function") library.rescanDegradedRoots()
    }
    function dismissIdentityReview() {
        if (library && typeof library.cancelDuplicateImport === "function")
            library.cancelDuplicateImport()
        ceremonyDismissed = true
    }
    Component.onDestruction: {
        if (reviewEnabled && library && typeof library.cancelDuplicateImport === "function")
            library.cancelDuplicateImport()
    }
    function handleBack() {
        if (selection.root) { library.cancelFolderSelection(); return true }
        if (ceremony.opened || duplicateCheck.opened) { dismissIdentityReview(); return true }
        if (cardVisible) { library.dismissCard(); return true }
        return false
    }
    VaultConfirmCard {
        objectName: "vaultCard"; anchors.fill: parent; visible: root.reviewEnabled && root.cardVisible
        offerComicKind: false
        model: root.library ? root.library.candidate || [] : []
        rootPath: root.library ? root.library.candidateRoot || "" : ""
        onShelveRequested: overrides => root.library.confirmRoot(rootPath, overrides)
        onDismissRequested: root.library.dismissCard()
    }
    VaultIdentityCeremonyDialog {
        id: ceremony; anchors.centerIn: parent
        keepOpenOnChoice: true
        visible: root.reviewEnabled && !root.selection.root && !root.checkingDuplicates
                 && root.ceremonies.length > 0 && !root.ceremonyDismissed
        ceremony: root.ceremonies.length ? root.ceremonies[0] : ({})
        onChoiceMade: (relationship, choice) => {
            if (root.library) root.library.decideIdentityCeremony(relationship, choice)
        }
        onApplyToRemainingRequested: (relationship, choice) => {
            if (root.library) root.library.decideImportDuplicates(relationship, choice)
        }
        onCancelRequested: root.dismissIdentityReview()
    }
    Popup {
        id: duplicateCheck
        objectName: "vaultCheckingDuplicates"
        anchors.centerIn: parent
        modal: true
        focus: true
        closePolicy: Popup.NoAutoClose
        visible: root.reviewEnabled && root.checkingDuplicates
        width: Math.min(360, root.width)
        padding: 22
        VaultTheme { id: theme }
        background: Rectangle {
            radius: 16; color: theme.panel; border.width: 1; border.color: theme.edge
        }
        contentItem: Column {
            spacing: 16
            Keys.onEscapePressed: event => { event.accepted = true; root.dismissIdentityReview() }
            Text {
                text: qsTr("Checking duplicate files…")
                color: theme.ink; font.family: theme.ui; font.pixelSize: 14
            }
            VaultLibraryButton {
                text: qsTr("Cancel")
                onClicked: root.dismissIdentityReview()
            }
        }
    }
    Connections { target: root.library; ignoreUnknownSignals: true; function onIdentityCeremoniesChanged() { root.ceremonyDismissed = false } }
}
