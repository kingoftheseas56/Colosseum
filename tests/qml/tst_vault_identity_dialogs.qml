import QtQuick
import QtTest
import QtQuick.Window
import "../../qml" as Colosseum

TestCase {
    id: test
    name: "VaultIdentityDialogs"
    property var pendingOwner: null
    property int cancellations: 0
    when: windowShown

    width:720; height:520
    Item { id: opener; objectName:"identityOpener"; focus:true }
    property var dialog

    Component {
        id: dialogComponent
        Colosseum.VaultIdentityCeremonyDialog {
            onCancelRequested: {test.pendingOwner=null;test.cancellations++;close();}
        }
    }

    Component {
        id: admissionComponent
        Colosseum.VaultFolderAdmission {
            anchors.fill: parent
            property alias testOwner: owner
            library: QtObject {
                id: owner
                property var identityCeremonies: [{
                    relationship: "fresh-copy", type: "likely-copy", canApplyToRemaining: true
                }]
                property bool checkingImportDuplicates: false
                property string chosenRelationship
                property string batchChoice
                property int cancelled: 0

                function decideImportDuplicates(relationship, choice) {
                    chosenRelationship = relationship
                    batchChoice = choice
                    checkingImportDuplicates = true
                }
                function cancelDuplicateImport() {
                    cancelled++
                    checkingImportDuplicates = false
                }
            }
        }
    }

    SignalSpy {
        id: choiceSpy
        target: dialog
        signalName: "choiceMade"
    }

    SignalSpy {
        id: batchSpy
        target: dialog
        signalName: "applyToRemainingRequested"
    }

    function initTestCase() {
        dialog = dialogComponent.createObject(test)
        verify(dialog !== null)
    }

    function cleanup() {
        if (dialog) dialog.close()
        choiceSpy.clear();batchSpy.clear();pendingOwner=null;cancellations=0
    }

    function openPending(type) {
        pendingOwner={relationship:"pending",type:type};opener.forceActiveFocus();
        dialog.openCeremony(pendingOwner);tryCompare(dialog,"opened",true);wait(0);
    }
    function test_escape_cancels_pending_owner_and_restores_focus_data() {
        return [{tag:"changed",type:"changed-content"},{tag:"copy",type:"likely-copy"}];
    }
    function test_escape_cancels_pending_owner_and_restores_focus(data) {
        openPending(data.type);keyClick(Qt.Key_Escape);tryCompare(dialog,"visible",false);
        compare(pendingOwner,null);compare(cancellations,1);compare(choiceSpy.count,0);
        tryCompare(opener,"activeFocus",true);
        openPending(data.type);verify(dialog.visible);verify(pendingOwner!==null);
    }
    function test_pointer_cancel_clears_owner_without_decision() {
        openPending("changed-content");var button=findChild(dialog.contentItem,"vaultCancelIdentity");verify(button!==null);
        mouseClick(button,button.width/2,button.height/2);tryCompare(dialog,"visible",false);
        compare(pendingOwner,null);compare(cancellations,1);compare(choiceSpy.count,0);tryCompare(opener,"activeFocus",true);
    }
    function test_keyboard_tab_cancel_clears_owner_without_decision() {
        openPending("likely-copy");keyClick(Qt.Key_Tab);keyClick(Qt.Key_Tab);keyClick(Qt.Key_Return);
        tryCompare(dialog,"visible",false);compare(pendingOwner,null);compare(cancellations,1);compare(choiceSpy.count,0);
    }
    function test_changed_content_dialog_renders_and_emits() {
        dialog.ceremony = {
            type: "changed-content",
            relationship: "changed|old|path",
            oldPath: "D:/lib/known.cbz",
            newPath: "D:/lib/known.cbz"
        }
        dialog.open()
        verify(dialog.visible)
        verify(dialog.sameMediaButton.visible)
        verify(dialog.newMediaButton.visible)
        dialog.choose("same-media")
        compare(choiceSpy.count, 1)
        compare(choiceSpy.signalArguments[0][0], "changed|old|path")
        compare(choiceSpy.signalArguments[0][1], "same-media")
    }

    function test_folder_admission_batches_and_can_cancel() {
        const admission = createTemporaryObject(admissionComponent, test)
        verify(admission)
        const prompt = findChild(admission, "vaultIdentityCeremonyDialog")
        verify(prompt)
        tryCompare(prompt, "opened", true)
        const checkbox = findChild(prompt.contentItem, "vaultApplyToRemaining")
        verify(checkbox.visible)
        wait(0)
        mouseClick(checkbox, checkbox.width / 2, checkbox.height / 2)
        verify(checkbox.checked)
        prompt.choose("use-existing-state")
        compare(admission.testOwner.chosenRelationship, "fresh-copy")
        compare(admission.testOwner.batchChoice, "use-existing-state")
        verify(admission.testOwner.checkingImportDuplicates)
        const checking = findChild(admission, "vaultCheckingDuplicates")
        verify(checking)
        tryCompare(checking, "opened", true)
        verify(admission.handleBack())
        compare(admission.testOwner.cancelled, 1)
        tryCompare(checking, "opened", false)
        verify(!prompt.visible)
    }

    function test_apply_to_remaining_is_opt_in_and_copy_only() {
        openPending("changed-content")
        dialog.ceremony = {relationship: "changed", type: "changed-content", canApplyToRemaining: true}
        const checkbox = findChild(dialog.contentItem, "vaultApplyToRemaining")
        verify(checkbox !== null)
        verify(!checkbox.visible)

        dialog.ceremony = {relationship: "copy", type: "likely-copy", canApplyToRemaining: true}
        verify(checkbox.visible)
        verify(!checkbox.checked)
        wait(0)
        keyClick(Qt.Key_Tab)
        keyClick(Qt.Key_Tab)
        verify(checkbox.activeFocus)
        keyClick(Qt.Key_Space)
        verify(checkbox.checked)
        dialog.choose("separate-copy")
        compare(batchSpy.count, 1)
        compare(batchSpy.signalArguments[0][0], "copy")
        compare(batchSpy.signalArguments[0][1], "separate-copy")
        compare(choiceSpy.count, 0)

        dialog.openCeremony({relationship: "other", type: "likely-copy", canApplyToRemaining: true})
        tryCompare(dialog, "opened", true)
        verify(!checkbox.checked)
        dialog.choose("use-existing-state")
        compare(batchSpy.count, 1)
        compare(choiceSpy.count, 1)
    }

    function test_likely_copy_dialog_renders_and_emits() {
        dialog.ceremony = {
            type: "likely-copy",
            relationship: "copy|old|path",
            oldPath: "D:/lib/original.cbz",
            newPath: "D:/other/copy.cbz"
        }
        dialog.open()
        verify(dialog.useExistingStateButton.visible)
        verify(dialog.separateCopyButton.visible)
        dialog.choose("separate-copy")
        compare(choiceSpy.count, 1)
        compare(choiceSpy.signalArguments[0][1], "separate-copy")
    }
}
