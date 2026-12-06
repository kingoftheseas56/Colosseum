// Shared identity ceremony surface for launch sessions and Vault rows. It is seedable so
// store decisions stay testable without booting the whole shell; the owning facade supplies
// the ceremony and records the choice in VaultIdentity.
import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

Popup {
    id: dialog
    objectName: "vaultIdentityCeremonyDialog"
    modal: true
    focus: true
    // The owning shell/page must clear its pending identity state when this closes.
    // Escape therefore routes through the owner instead of Popup auto-close silently
    // leaving pendingIdentityRoute / identityCeremonyDismissed out of sync.
    closePolicy: Popup.NoAutoClose
    width: Math.min(520, parent ? parent.width : 520)
    height: batchAvailable ? 294 : 250

    property var ceremony: ({})
    property bool keepOpenOnChoice: false
    readonly property string relationship: String(ceremony.relationship || "")
    readonly property bool batchAvailable: copyCeremony && !!ceremony.canApplyToRemaining
    readonly property bool copyCeremony: String(ceremony.type || "") === "likely-copy"
    property alias sameMediaButton: sameMediaButtonRect
    property alias newMediaButton: newMediaButtonRect
    property alias useExistingStateButton: useExistingStateRect
    property alias separateCopyButton: separateCopyRect
    signal choiceMade(string relationship, string choice)
    signal applyToRemainingRequested(string relationship, string choice)
    signal cancelRequested()

    onRelationshipChanged: {
        if (!applyToRemaining) return
        applyToRemaining.checked = false
        if (opened) Qt.callLater(focusFirstChoice)
    }

    function openCeremony(value) {
        if (value !== undefined) dialog.ceremony = value || ({})
        dialog.open()
    }
    function choose(choice) {
        if (batchAvailable && applyToRemaining.checked)
            dialog.applyToRemainingRequested(relationship, choice)
        else
            dialog.choiceMade(relationship, choice)
        if (!keepOpenOnChoice)
            dialog.close()
    }
    function focusFirstChoice() {
        if (!opened) return
        const first = copyCeremony ? existingKey : sameKey
        first.forceActiveFocus(Qt.TabFocusReason)
    }
    onOpened: {
        applyToRemaining.checked = false
        Qt.callLater(focusFirstChoice)
    }

    background: Rectangle {
        radius: 16
        color: theme.panel
        border.width: 1
        border.color: theme.edge
    }
    VaultTheme { id: theme }

    contentItem: Column {
        Keys.onEscapePressed: event => {event.accepted=true;dialog.cancelRequested();}
        anchors.fill: parent
        anchors.margins: 24
        spacing: 10
        Text {
            text: dialog.copyCeremony ? "This looks like a copy" : "The media at this path changed"
            color: theme.ink
            font.family: theme.display
            font.pixelSize: 23
        }
        Text {
            width: parent.width
            text: dialog.copyCeremony
                  ? (dialog.ceremony.bulkNeedsReview
                     ? qsTr("Choose how to handle this copy individually.")
                     : qsTr("Choose whether the copy shares the existing progress state."))
                  : "Is this still the same media, or should it start with new state?"
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        Text {
            width: parent.width
            text: (dialog.ceremony.oldPath || "") + (dialog.ceremony.newPath && dialog.ceremony.newPath !== dialog.ceremony.oldPath
                  ? "  →  " + dialog.ceremony.newPath : "")
            color: theme.gold
            font.family: theme.ui
            font.pixelSize: 11
            elide: Text.ElideMiddle
        }
        CheckBox {
            id: applyToRemaining
            objectName: "vaultApplyToRemaining"
            visible: dialog.batchAvailable
            width: parent.width
            implicitHeight: 34
            leftPadding: 0
            spacing: 10
            text: qsTr("Apply to all remaining duplicates")
            KeyNavigation.tab: cancelKey
            KeyNavigation.backtab: separateKey
            indicator: Rectangle {
                width: 17; height: 17
                anchors.verticalCenter: parent.verticalCenter
                radius: 4
                color: applyToRemaining.checked ? theme.gold : "transparent"
                border.color: applyToRemaining.checked || applyToRemaining.visualFocus
                              ? theme.gold : theme.inkDimmer
                Shape {
                    anchors.centerIn: parent
                    width: 12; height: 12
                    visible: applyToRemaining.checked
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: theme.vaultGoldInk
                        strokeWidth: 1.7
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: 2; startY: 6
                        PathLine { x: 5; y: 9 }
                        PathLine { x: 10; y: 3 }
                    }
                }
            }
            contentItem: Text {
                leftPadding: applyToRemaining.indicator.width + applyToRemaining.spacing
                text: applyToRemaining.text
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
            }
        }
        Item { width: 1; height: 10 }
        Row {
            spacing: 10
            anchors.right: parent.right
            Rectangle {
                id: sameMediaButtonRect
                objectName: "vaultSameMedia"
                visible: !dialog.copyCeremony
                width: sameMediaText.implicitWidth + 24; height: 38; radius: 9
                color: theme.gold
                Text { id: sameMediaText; anchors.centerIn: parent; text: "Same Media"; color: "#151310"; font.pixelSize: 12; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; onClicked: dialog.choose("same-media") }
                KeyboardAction {
                    id: sameKey
                    anchors.fill: parent
                    pointerEnabled: false
                    enabled: sameMediaButtonRect.visible
                    accessibleName: "Use the same media state"
                    KeyNavigation.tab: newKey
                    KeyNavigation.backtab: cancelKey
                    onTriggered: dialog.choose("same-media")
                }
            }
            Rectangle {
                id: newMediaButtonRect
                objectName: "vaultNewMedia"
                visible: !dialog.copyCeremony
                width: newMediaText.implicitWidth + 24; height: 38; radius: 9
                color: Qt.rgba(1, 1, 1, 0.08); border.width: 1; border.color: theme.edge
                Text { id: newMediaText; anchors.centerIn: parent; text: "New Media"; color: theme.ink; font.pixelSize: 12 }
                MouseArea { anchors.fill: parent; onClicked: dialog.choose("new-media") }
                KeyboardAction {
                    id: newKey
                    anchors.fill: parent
                    pointerEnabled: false
                    enabled: newMediaButtonRect.visible
                    accessibleName: "Start new media state"
                    KeyNavigation.tab: cancelKey
                    KeyNavigation.backtab: sameKey
                    onTriggered: dialog.choose("new-media")
                }
            }
            Rectangle {
                id: useExistingStateRect
                objectName: "vaultUseExistingState"
                visible: dialog.copyCeremony
                width: existingText.implicitWidth + 24; height: 38; radius: 9
                color: theme.gold
                Text { id: existingText; anchors.centerIn: parent; text: "Use Existing State"; color: "#151310"; font.pixelSize: 12; font.weight: Font.DemiBold }
                MouseArea { anchors.fill: parent; onClicked: dialog.choose("use-existing-state") }
                KeyboardAction {
                    id: existingKey
                    anchors.fill: parent
                    pointerEnabled: false
                    enabled: useExistingStateRect.visible
                    accessibleName: "Use existing progress state"
                    KeyNavigation.tab: separateKey
                    KeyNavigation.backtab: cancelKey
                    onTriggered: dialog.choose("use-existing-state")
                }
            }
            Rectangle {
                id: separateCopyRect
                objectName: "vaultSeparateCopy"
                visible: dialog.copyCeremony
                width: separateText.implicitWidth + 24; height: 38; radius: 9
                color: Qt.rgba(1, 1, 1, 0.08); border.width: 1; border.color: theme.edge
                Text { id: separateText; anchors.centerIn: parent; text: "Separate Copy"; color: theme.ink; font.pixelSize: 12 }
                MouseArea { anchors.fill: parent; onClicked: dialog.choose("separate-copy") }
                KeyboardAction {
                    id: separateKey
                    anchors.fill: parent
                    pointerEnabled: false
                    enabled: separateCopyRect.visible
                    accessibleName: "Use separate copy state"
                    KeyNavigation.tab: dialog.batchAvailable ? applyToRemaining : cancelKey
                    KeyNavigation.backtab: existingKey
                    onTriggered: dialog.choose("separate-copy")
                }
            }
            Rectangle {
                id: cancelButtonRect
                objectName: "vaultCancelIdentity"
                width: cancelText.implicitWidth + 24; height: 38; radius: 9
                color: Qt.rgba(1, 1, 1, 0.08); border.width: 1; border.color: theme.edge
                Text { id: cancelText; anchors.centerIn: parent; text: "Cancel"; color: theme.ink; font.pixelSize: 12 }
                KeyboardAction {
                    id: cancelKey
                    anchors.fill: parent
                    accessibleName: "Cancel identity decision"
                    KeyNavigation.tab: dialog.copyCeremony ? existingKey : sameKey
                    KeyNavigation.backtab: dialog.batchAvailable ? applyToRemaining
                                           : dialog.copyCeremony ? separateKey : newKey
                    onTriggered: dialog.cancelRequested()
                }
            }
        }
    }
}
