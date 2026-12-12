import QtQuick
import QtTest
import QtCore
import "../../qml" as App

Item {
    id: parentItem
    // The OnePlus reports 2772×1240 physical pixels at about 2.9 pixels per Qt unit.
    width: 956
    height: 428

    readonly property url testSettingsLocation: String(StandardPaths.writableLocation(StandardPaths.TempLocation))
        + "/colosseum-feedback-test-" + Date.now() + "-" + Math.random().toString(36).slice(2) + ".ini"

    QtObject {
        id: simulatedIme
        property bool visible: false
        property rect keyboardRectangle: Qt.rect(0, 0, 0, 0)
        function hide() { visible = false }
    }

    QtObject {
        id: fakeService
        property var lastSubmission
        property string lastSearch
        signal submissionFinished(bool ok, string message)
        signal universeResults(string query, var rows)
        function submit(kind, fields) { lastSubmission = {kind: kind, fields: fields} }
        function searchUniverses(query) { lastSearch = query }
        function newReference() { return "test-reference" }
    }

    QtObject {
        id: fakePlatform
        property real dockedKeyboardTop: -1
        function sampleDockedKeyboard() { }
    }

    App.FeedbackDraftStore {
        id: drafts
        settingsLocation: parentItem.testSettingsLocation
        service: fakeService
    }

    Settings {
        id: legacySettings
        category: "FeedbackRequests"
        location: parentItem.testSettingsLocation
    }

    Component {
        id: reopenedDrafts
        App.FeedbackDraftStore { settingsLocation: parentItem.testSettingsLocation }
    }

    App.RequestFormOverlay {
        id: overlay
        anchors.fill: parent
        draftStore: drafts
        inputMethod: simulatedIme
        keyboardPlatform: fakePlatform
        touchInput: true
    }

    SignalSpy { id: closeSpy; target: overlay; signalName: "closeRequested" }

    TestCase {
        name: "RequestFormOverlay"
        when: windowShown
        property int testProfile: 0

        function init() {
            simulatedIme.hide()
            fakePlatform.dockedKeyboardTop = -1
            overlay.touchInput = true
            overlay.kind = "bug"
            drafts.profileId = "test-profile-" + ++testProfile
            fakeService.lastSearch = ""
            closeSpy.clear()
            tryVerify(function() { return !!findChild(overlay, "requestField_message") })
        }

        function test_desktopFooterLeavesRoomForFields() {
            overlay.touchInput = false
            const scroll = findChild(overlay, "requestFormScroll")
            const cancel = findChild(overlay, "requestFormCancel")
            const send = findChild(overlay, "requestFormSend")
            tryVerify(function() {
                return cancel.visible && cancel.height === send.height && scroll.height >= 140
            })
            compare(cancel.background.color, "#0affffff")
        }

        function test_dockedKeyboardKeepsFieldAndSendVisible_data() {
            return [
                {tag: "bug", kind: "bug", field: "message"},
                {tag: "feature", kind: "feature", field: "benefit"},
                {tag: "universe", kind: "universe", field: "title"}
            ]
        }

        function test_dockedKeyboardKeepsFieldAndSendVisible(row) {
            overlay.kind = row.kind
            tryVerify(function() { return !!findChild(overlay, "requestField_" + row.field) })
            const editor = findChild(overlay, "requestField_" + row.field)
            const send = findChild(overlay, "requestFormSend")
            const scroll = findChild(overlay, "requestFormScroll")
            editor.forceActiveFocus()
            fakePlatform.dockedKeyboardTop = 167
            // Reproduce the stale Qt geometry observed after changing fields.
            simulatedIme.keyboardRectangle = Qt.rect(0, 428, 956, 1)
            simulatedIme.visible = true
            tryVerify(function() {
                const editorTop = editor.mapToItem(overlay, 0, 0).y
                const editorBottom = editor.mapToItem(overlay, 0, editor.height).y
                return editorTop >= scroll.mapToItem(overlay, 0, 0).y - 1
                    && editorBottom <= scroll.mapToItem(overlay, 0, scroll.height).y + 1
                    && send.mapToItem(overlay, 0, send.height).y <= fakePlatform.dockedKeyboardTop
            })
        }

        function typeText(text) {
            for (let i = 0; i < text.length; ++i)
                keyClick(text.charAt(i))
        }

        function test_focusedMultilineAndSendStayAboveLandscapeKeyboard() {
            const panel = findChild(overlay, "requestFormPanel")
            const description = findChild(overlay, "requestField_message")
            const send = findChild(overlay, "requestFormSend")
            const close = findChild(overlay, "requestFormClose")
            const scroll = findChild(overlay, "requestFormScroll")
            verify(panel && description && send && close && scroll)
            const normalHeight = panel.height
            const normalHeaderHeight = close.height
            description.forceActiveFocus()
            tryCompare(description, "activeFocus", true)
            simulatedIme.keyboardRectangle = Qt.rect(0, 152, 900, 288)
            simulatedIme.visible = true
            tryVerify(function() { return panel.height < normalHeight && close.height < normalHeaderHeight })
            const viewport = findChild(overlay, "requestViewport_message")
            tryVerify(function() {
                return Math.abs(viewport.mapToItem(overlay, 0, viewport.height).y
                    - scroll.mapToItem(overlay, 0, scroll.height).y) <= 1
            })
            const firstTop = viewport.mapToItem(overlay, 0, 0).y
            const firstHeight = viewport.height
            typeText("A useful description")
            keyClick(Qt.Key_Return)
            typeText("Second line")
            tryVerify(function() { return viewport.height > firstHeight })
            tryVerify(function() {
                const top = viewport.mapToItem(overlay, 0, 0).y
                const scrollTop = scroll.mapToItem(overlay, 0, 0).y
                const sendBottom = send.mapToItem(overlay, 0, send.height).y
                return top < firstTop
                    && top >= scrollTop - 1
                    && top + viewport.height <= scrollTop + scroll.height + 1
                    && sendBottom <= simulatedIme.keyboardRectangle.y
            })
            simulatedIme.hide()
            tryCompare(panel, "height", normalHeight)
            tryCompare(close, "height", normalHeaderHeight)
            compare(description.text, "A useful description\nSecond line")
        }

        function test_existingUniverseSuggestionsAreFilteredAndManualNameCanSend() {
            overlay.kind = "universe"
            overlay.availableUniverses = ["Pokémon"]
            tryVerify(function() { return findChild(overlay, "requestField_title") !== null })
            const search = findChild(overlay, "requestField_title")
            search.forceActiveFocus()
            typeText("Godzilla")
            compare(overlay.query, "Godzilla")
            tryCompare(fakeService, "lastSearch", "Godzilla")
            fakeService.universeResults("Godzilla", [
                {title: "Pokémon (franchise)", pageid: 1},
                {title: "Godzilla (franchise)", pageid: 2}
            ])
            compare(overlay.suggestions.length, 1)
            compare(overlay.suggestions[0].pageid, 2)
            verify(!overlay.canSend)
            overlay.manualName = true
            verify(overlay.canSend)
            overlay.send()
            compare(fakeService.lastSubmission.kind, "universe")
            compare(fakeService.lastSubmission.fields.title, "Godzilla")
            compare(fakeService.lastSubmission.fields.message, "Godzilla")
            compare(fakeService.lastSubmission.fields.reference, "test-reference")
            fakeService.submissionFinished(false, "Try again.")
            overlay.send()
            compare(fakeService.lastSubmission.fields.reference, "test-reference")
            fakeService.submissionFinished(true, "Sent.")
            verify(overlay.sent)
        }

        function enterReport(title, email) {
            overlay.updateValue("title", title)
            overlay.updateValue("message", "A detailed synthetic bug report.")
            overlay.updateValue("email", email)
        }

        function test_draftsAreScopedAndUnownedDraftIsNeverRestored() {
            const profileA = drafts.profileId
            const profileB = profileA + "-other"
            const guest = "test-guest"
            legacySettings.setValue("draftsJson", JSON.stringify({bug: {
                values: {title: "unowned title", email: "legacy@example.com"},
                reference: "unowned-reference"
            }}))
            overlay.restoreDraft()
            compare(overlay.query, "")
            compare(overlay.reference, "")
            enterReport("profile A", "a@example.com")
            overlay.send()
            fakeService.submissionFinished(false, "Try again later.")
            compare(overlay.statusText, "Try again later.")

            drafts.profileId = ""
            compare(overlay.query, "")
            compare(overlay.values.email, undefined)
            compare(overlay.reference, "")
            verify(!overlay.canSend)
            drafts.profileId = profileB
            compare(overlay.query, "")
            compare(overlay.values.email, undefined)
            enterReport("profile B", "b@example.com")
            drafts.profileId = guest
            compare(overlay.query, "")
            enterReport("guest report", "guest@example.com")
            drafts.profileId = profileA
            compare(overlay.query, "profile A")
            compare(overlay.values.email, "a@example.com")
            compare(overlay.reference, "test-reference")
            compare(overlay.statusText, "")

            drafts.storage.sync()
            const reloaded = createTemporaryObject(reopenedDrafts, parentItem, {profileId: profileB})
            verify(reloaded)
            compare(reloaded.readDraft("bug").values.email, "b@example.com")
            reloaded.profileId = guest
            compare(reloaded.readDraft("bug").values.email, "guest@example.com")

            const discard = findChild(overlay, "requestFormDiscard")
            verify(discard && discard.visible && discard.enabled)
            mouseClick(discard)
            compare(closeSpy.count, 1)
            compare(drafts.readDraft("bug"), null)
            compare(overlay.reference, "")
            drafts.profileId = profileB
            compare(overlay.values.email, "b@example.com")
            verify(legacySettings.value("draftsJson").includes("legacy@example.com"))
        }

        function test_lateSuccessOnlyClearsItsOwnDraft() {
            const profileA = drafts.profileId
            const profileB = profileA + "-other"
            enterReport("profile A", "a@example.com")
            overlay.send()
            verify(drafts.busy)

            drafts.profileId = profileB
            enterReport("profile B", "b@example.com")
            verify(!overlay.canSend)
            fakeService.submissionFinished(true, "Profile A sent")
            verify(overlay.canSend)
            verify(!overlay.sent)
            compare(overlay.statusText, "")
            compare(drafts.readDraft("bug").values.email, "b@example.com")
            drafts.profileId = profileA
            compare(drafts.readDraft("bug"), null)
        }

        function test_lateSuccessPreservesEditsMadeAfterReopeningSameProfile() {
            const profileA = drafts.profileId
            enterReport("original report", "a@example.com")
            overlay.send()
            drafts.profileId = "test-other-profile"
            drafts.profileId = profileA
            enterReport("revised report", "new-a@example.com")
            fakeService.submissionFinished(true, "Original report sent")
            verify(!overlay.sent)
            compare(drafts.readDraft("bug").values.email, "new-a@example.com")
            overlay.send()
            fakeService.submissionFinished(true, "Revised report sent")
            verify(overlay.sent)
            compare(drafts.readDraft("bug"), null)
        }
    }
}
