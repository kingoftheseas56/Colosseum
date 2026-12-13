pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root
    property bool shown: false
    property var actions: null
    property var syncState: null
    property var nuvioAccount: typeof NuvioAccounts !== "undefined" ? NuvioAccounts : null
    property var progressStore: typeof Progress !== "undefined" ? Progress : null
    property var library: typeof Collection !== "undefined" ? Collection : null
    property string profileId: typeof ProfileRuntime !== "undefined" ? ProfileRuntime.activeProfileId : ""
    property var entry: null
    property bool clearingProgress: false
    readonly property bool singleEpisode: clearingProgress && !!entry && entry.type === "episode"
    property var scope: ({})
    property string failure: ""
    property Item invoker: null
    signal closeRequested()
    signal accepted(string message)
    visible: shown
    enabled: visible

    function currentScope() {
        const id = String(entry.id)
        const reset = !clearingProgress || !progressStore ? {}
            : singleEpisode ? { count: progressStore.get("video", id).id === id ? 1 : 0 }
            : progressStore.videoResetScope(id)
        const dual = !clearingProgress && !!syncState && syncState.linkedAccount
            && (!nuvioAccount || nuvioAccount.primaryProvider !== "nuvio")
        return {
            id: id, type: String(reset.type || entry.type || "movie"), profile: profileId,
            revision: clearingProgress ? (progressStore && progressStore.revision) : (library && library.revision),
            count: reset.count || 0, watched: reset.watched || 0,
            nuvio: nuvioAccount ? nuvioAccount.removalProfileName(id, clearingProgress, singleEpisode) : "",
            providerRevision: nuvioAccount && nuvioAccount.removalRevision,
            dual: dual, stremioId: dual ? syncState.stremioUserId : ""
        }
    }
    function openFor(item, clearProgress) {
        if (!item || !item.id || shown) return
        invoker = root.Window.window ? root.Window.window.activeFocusItem : null
        entry = item
        clearingProgress = clearProgress
        scope = currentScope()
        failure = ""
        shown = true
        cancelAction.inputItem.forceActiveFocus(Qt.PopupFocusReason)
    }
    onCloseRequested: {
        shown = false
        if (invoker && invoker.visible && invoker.enabled)
            invoker.forceActiveFocus(Qt.PopupFocusReason)
        invoker = null
    }
    onShownChanged: if (!shown) { entry = null; scope = ({}); failure = "" }

    function remove(alsoStremio) {
        if (!shown || !entry || (alsoStremio && !scope.dual)) return
        if (JSON.stringify(scope) !== JSON.stringify(currentScope())) {
            failure = qsTr("The selection or account changed. Close this and try again.")
            return
        }
        const ok = clearingProgress
            ? progressStore && scope.count > 0 && (singleEpisode
                ? progressStore.clearVideoResume(scope.id) : progressStore.resetVideoProgress(scope.id))
            : actions && actions.removeTheatreItem(scope.id, scope.type, alsoStremio)
        if (!ok) {
            failure = clearingProgress ? qsTr("Couldn't clear progress. Try again.")
                                       : qsTr("Couldn't remove this title. Try again.")
            return
        }
        if (scope.nuvio) accepted(qsTr("Nuvio sync queued"))
        else if (alsoStremio) accepted(qsTr("Stremio removal requested"))
        else if (clearingProgress) accepted(qsTr("Progress cleared"))
        else accepted(qsTr("Library removal requested"))
        closeRequested()
    }
    Rectangle { anchors.fill: parent; color: Qt.rgba(0.01, 0.015, 0.025, 0.78) }
    MouseArea { anchors.fill: parent }
    Keys.onEscapePressed: root.closeRequested()
    Keys.onBackPressed: root.closeRequested()

    Theme { id: theme }
    Rectangle {
        id: card
        objectName: "theatreRemovalDialog"
        anchors.centerIn: parent
        width: Math.min(520, parent.width - 24)
        height: contents.implicitHeight + 32
        radius: 20
        color: "#171a22"
        border.width: 1
        border.color: theme.edge
        Column {
            id: contents
            anchors.centerIn: parent
            width: parent.width - 32
            spacing: 10
            Text {
                width: parent.width
                text: !root.clearingProgress ? qsTr("Remove from your library?")
                    : root.singleEpisode ? qsTr("Clear only this episode's progress?")
                    : root.scope.type === "series" ? qsTr("Clear progress for the entire series?")
                    : qsTr("Clear movie progress?")
                wrapMode: Text.WordWrap
                color: theme.ink
                font.family: theme.display
                font.pixelSize: 22
            }
            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.entry && root.entry.title ? String(root.entry.title) : qsTr("This title")
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: 14
                elide: Text.ElideRight
            }
            Text {
                objectName: "theatreRemovalScope"
                width: parent.width
                visible: text.length > 0
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.family: theme.ui
                font.pixelSize: 14
                color: theme.ink
                text: {
                    const lines = []
                    if (root.clearingProgress) {
                        lines.push(qsTr("Saved positions to clear: %1").arg(root.scope.count || 0))
                        if (root.scope.watched) lines.push(qsTr("The watched status will also be reset."))
                    }
                    if (root.scope.nuvio)
                        lines.push(qsTr("This will also sync to Nuvio profile %1 when online.").arg(root.scope.nuvio))
                    if (root.failure) lines.push(root.failure)
                    return lines.join("\n")
                }
            }
            Action {
                id: primaryAction
                objectName: "removeFromColosseumAction"
                label: root.clearingProgress ? qsTr("Clear progress")
                    : root.scope.nuvio ? qsTr("Remove from Colosseum & Nuvio") : qsTr("Remove from Colosseum")
                onTriggered: root.remove(false)
            }
            Action {
                objectName: "removeFromColosseumAndStremioAction"
                label: qsTr("Remove from Colosseum & Stremio")
                visible: !!root.scope.dual
                onTriggered: root.remove(true)
            }
            Action {
                id: cancelAction
                objectName: "cancelTheatreRemovalAction"
                label: qsTr("Cancel")
                quiet: true
                onTriggered: root.closeRequested()
            }
        }
    }

    component Action: Rectangle {
        id: action
        property alias inputItem: input
        property string label: ""
        property bool quiet: false
        signal triggered()
        width: parent ? parent.width : 0
        height: 42
        radius: 10
        color: input.interactionActive ? Qt.rgba(1, 1, 1, 0.12)
                                       : (quiet ? "transparent" : Qt.rgba(1, 1, 1, 0.06))
        border.width: quiet ? 0 : 1
        border.color: theme.edge
        Text {
            anchors.centerIn: parent
            width: parent.width - 12
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 11
            text: action.label
            color: action.quiet ? theme.inkDim : theme.ink
            font.family: theme.ui
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        KeyboardAction {
            id: input
            anchors.fill: parent
            accessibleName: action.label
            focusRadius: action.radius
            KeyNavigation.tab: action === cancelAction ? primaryAction.inputItem : null
            KeyNavigation.backtab: action === primaryAction ? cancelAction.inputItem : null
            onTriggered: action.triggered()
        }
    }
}
