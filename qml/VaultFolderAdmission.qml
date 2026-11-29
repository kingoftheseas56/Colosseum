// Keep native folder confirmation and identity decisions reachable after retiring the browser page.
import QtQuick
import "VaultLibraryData.js" as VaultData
Item {
    id: root
    property var library: null
    property bool ceremonyDismissed: false
    readonly property bool cardVisible: !!(library && library.cardVisible)
    readonly property var ceremonies: library ? library.identityCeremonies || [] : []
    readonly property var selection: library ? library.folderSelection || ({}) : ({})
    readonly property bool modalOpen: !!selection.root || cardVisible || ceremony.opened
    readonly property bool traceEnabled: VaultData.traceEnabled(library)

    onCardVisibleChanged: if (traceEnabled) library.traceEvent("ui.folder.confirmation", { visible: cardVisible })
    function initialize() {
        if (!library) return
        if (typeof library.offerUnconfirmedRoots === "function") library.offerUnconfirmedRoots()
        if (typeof library.rescanDegradedRoots === "function") library.rescanDegradedRoots()
    }
    function handleBack() {
        if (selection.root) { library.cancelFolderSelection(); return true }
        if (ceremony.opened) { dismissCeremony(); return true }
        if (cardVisible) { library.dismissCard(); return true }
        return false
    }
    function dismissCeremony() {
        if (traceEnabled) library.traceEvent("ui.identity.dismissed", { surface: "vault" })
        ceremonyDismissed = true
        ceremony.close()
    }
    VaultConfirmCard {
        objectName: "vaultCard"; anchors.fill: parent; visible: root.cardVisible
        offerComicKind: false
        model: root.library ? root.library.candidate || [] : []
        rootPath: root.library ? root.library.candidateRoot || "" : ""
        onShelveRequested: overrides => root.library.confirmRoot(rootPath, overrides)
        onDismissRequested: root.library.dismissCard()
    }
    VaultIdentityCeremonyDialog {
        id: ceremony; anchors.centerIn: parent
        visible: !root.selection.root && root.ceremonies.length > 0 && !root.ceremonyDismissed
        ceremony: root.ceremonies.length ? root.ceremonies[0] : ({})
        onChoiceMade: (relationship, choice) => {
            const accepted = !!root.library && root.library.decideIdentityCeremony(relationship, choice)
            if (root.traceEnabled) root.library.traceEvent("ui.identity.decision", {
                surface: "vault", choice: choice, accepted: !!accepted
            })
            if (accepted) {
                root.ceremonyDismissed = true
                close()
            }
        }
        onCancelRequested: root.dismissCeremony()
    }
    Connections { target: root.library; ignoreUnknownSignals: true; function onIdentityCeremoniesChanged() { root.ceremonyDismissed = false } }
}
