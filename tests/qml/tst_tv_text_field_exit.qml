import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Window
import QtTest
import "../../qml" as Colosseum
import "../../qml/account" as Account

// Sign-in on a TV: a remote has no Tab, so Up/Down must leave a single-line
// field while Left/Right keep moving the text cursor. Desktop keeps its arrows.
TestCase {
    id: testCase
    name: "TvTextFieldExit"
    when: windowShown

    Window {
        id: tv
        width: 600
        height: 400
        visible: true

        FocusScope {
            id: form
            anchors.fill: parent
            focus: true
            property bool tvMode: true

            Colosseum.KeyboardSpatialNavigator {
                id: nav
                root: form
                editableVerticalExit: form.tvMode
            }
            Keys.priority: Keys.AfterItem
            Keys.onPressed: function(event) { nav.handle(event) }

            Column {
                x: 40; y: 40
                spacing: 20
                TextField { id: username; objectName: "username"; width: 300; height: 46; text: "hemanth" }
                TextField { id: password; objectName: "password"; width: 300; height: 46; echoMode: TextInput.Password }
                Button { id: signIn; objectName: "signIn"; width: 300; height: 46; text: "Sign in"; focusPolicy: Qt.StrongFocus }
                Account.AccountButton {
                    id: continueLocal
                    width: 300
                    text: "Continue without an account"
                    property int clicks: 0
                    onClicked: clicks += 1
                }
            }
        }
    }

    function init() {
        form.tvMode = true
        tv.requestActivate()
        tryCompare(tv, "active", true)
        username.forceActiveFocus(Qt.TabFocusReason)
        username.cursorPosition = 3
        tryCompare(username, "activeFocus", true)
    }

    function test_down_walks_fields_then_button_on_tv() {
        keyClick(Qt.Key_Down)
        tryCompare(password, "activeFocus", true)
        keyClick(Qt.Key_Down)
        tryCompare(signIn, "activeFocus", true)
        keyClick(Qt.Key_Up)
        tryCompare(password, "activeFocus", true)
        keyClick(Qt.Key_Up)
        tryCompare(username, "activeFocus", true)
    }

    function test_left_right_keep_the_cursor_on_tv() {
        keyClick(Qt.Key_Right)
        compare(username.activeFocus, true)
        compare(username.cursorPosition, 4)
        keyClick(Qt.Key_Left)
        keyClick(Qt.Key_Left)
        compare(username.activeFocus, true)
        compare(username.cursorPosition, 2)
    }

    function test_desktop_keeps_arrows_in_the_field() {
        form.tvMode = false
        keyClick(Qt.Key_Down)
        wait(50)
        compare(username.activeFocus, true)
    }

    function test_remote_ok_clicks_account_buttons() {
        continueLocal.clicks = 0
        continueLocal.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(continueLocal, "activeFocus", true)
        keyClick(Qt.Key_Select)
        compare(continueLocal.clicks, 1)
        keyClick(Qt.Key_Return)
        compare(continueLocal.clicks, 2)
        continueLocal.enabled = false
        keyClick(Qt.Key_Select)
        compare(continueLocal.clicks, 2)
        continueLocal.enabled = true
    }
}
