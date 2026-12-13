import QtQuick
import QtTest
import QtCore
import "../../qml" as App

Item {
    id: host
    width: 960
    height: 640

    readonly property url testSettingsLocation: String(StandardPaths.writableLocation(StandardPaths.TempLocation))
        + "/colosseum-feedback-validation-" + Date.now() + "-" + Math.random().toString(36).slice(2) + ".ini"

    QtObject {
        id: mockService
        signal universeResults(string query, var rows)
        signal submissionFinished(bool ok, string message)
    }

    App.FeedbackDraftStore {
        id: drafts
        settingsLocation: host.testSettingsLocation
        service: mockService
    }

    Component {
        id: formComponent
        App.RequestFormOverlay {
            anchors.fill: parent
            draftStore: drafts
        }
    }

    TestCase {
        name: "RequestFormValidation"
        when: windowShown

        function test_description_requirement_data() {
            return [
                {tag: "bug", kind: "bug", titleLabel: "Short summary (required)"},
                {tag: "feature", kind: "feature", titleLabel: "Feature name (required)"}
            ]
        }

        function test_description_requirement(data) {
            drafts.profileId = "validation-" + data.kind
            const form = createTemporaryObject(formComponent, host, {kind: data.kind})
            verify(form !== null)
            const action = findChild(form, "requestFormSend")
            const hint = findChild(form, "requestDescriptionRequirement")
            const title = findChild(form, "requestField_title")
            const description = findChild(form, "requestField_message")
            verify(action && hint && title && description)
            verify(hint.visible)
            compare(title.Accessible.name, data.titleLabel)
            compare(hint.text, "0 of 20 characters needed")
            verify(!action.enabled)

            description.forceActiveFocus()
            tryCompare(description, "activeFocus", true)
            keyClick(Qt.Key_Space)
            for (let i = 0; i < 19; ++i)
                keyClick(Qt.Key_1)
            keyClick(Qt.Key_Space)
            compare(hint.text, "19 of 20 characters needed")
            compare(description.Accessible.description, hint.text)
            verify(!action.enabled)

            keyClick(Qt.Key_Backspace)
            keyClick(Qt.Key_0)
            compare(hint.text, "20 characters")
            verify(!action.enabled)

            title.forceActiveFocus()
            tryCompare(title, "activeFocus", true)
            keyClick(Qt.Key_Space)
            verify(!action.enabled)
            keyClick(Qt.Key_T)
            verify(action.enabled)

            drafts.profileId = ""
            compare(hint.text, "0 of 20 characters needed")
            verify(!action.enabled)
        }
    }
}
