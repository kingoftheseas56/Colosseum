import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: host
    width: 960
    height: 640

    QtObject {
        id: mockService
        signal universeResults(string query, var rows)
        signal submissionFinished(bool ok, string message)
    }

    Component {
        id: formComponent
        App.RequestFormOverlay {
            anchors.fill: parent
            service: mockService
        }
    }

    TestCase {
        name: "RequestFormValidation"
        when: windowShown

        function test_description_requirement_data() {
            return [{tag: "bug", kind: "bug"}, {tag: "feature", kind: "feature"}]
        }

        function test_description_requirement(data) {
            const form = createTemporaryObject(formComponent, host, {kind: data.kind})
            verify(form !== null)
            const action = findChild(form, "requestFormSend")
            const hint = findChild(form, "requestDescriptionRequirement")
            verify(hint.visible)
            compare(hint.text, "0 of 20 characters needed")
            verify(!action.enabled)

            const title = findChild(form, "requestField_title")
            title.forceActiveFocus()
            tryCompare(title, "activeFocus", true)
            keyClick(Qt.Key_T)
            const description = findChild(form, "requestField_message")
            description.forceActiveFocus()
            tryCompare(description, "activeFocus", true)
            for (let i = 0; i < 19; ++i)
                keyClick(Qt.Key_1)
            keyClick(Qt.Key_Space)
            compare(hint.text, "19 of 20 characters needed")
            verify(!action.enabled)
            keyClick(Qt.Key_Backspace)
            keyClick(Qt.Key_0)
            compare(hint.text, "20 characters")
            verify(action.enabled)
        }
    }
}
