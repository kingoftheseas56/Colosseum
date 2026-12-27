pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// Used in the browser slot when no profile could be created and inside
// an existing tab whose renderer has exited. Site responses stay in Chromium.
Rectangle {
    id: recovery
    required property string message
    required property bool renderer
    required property bool canFocus
    signal retryRequested()
    signal closeRequested()
    color: theme.biblioWashTop
    Colosseum.Theme { id: theme }
    function focusRetry() {
        if (visible && canFocus && retry.visible && retry.enabled) retry.forceActiveFocus()
    }
    onVisibleChanged: if (visible) Qt.callLater(focusRetry)
    Component.onCompleted: if (visible) Qt.callLater(focusRetry)
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(64, contentItem.implicitWidth + 28)
        implicitHeight: 36
        Accessible.name: text
    }
    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(420, Math.max(0, parent.width - 36))
        spacing: 16
        Text {
            Layout.fillWidth: true
            visible: recovery.renderer && recovery.height >= 206
            text: "This page stopped working"
            font.family: theme.display
            font.pixelSize: 24
            horizontalAlignment: Text.AlignHCenter
            color: theme.ink
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            text: recovery.message
            textFormat: Text.PlainText
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 16
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            Accessible.role: Accessible.AlertMessage
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 12
            Action {
                id: retry
                objectName: recovery.renderer ? "feriaReloadCrashedPage" : "feriaRetryCreation"
                variant: "primary"
                text: recovery.renderer ? "Reload" : "Try again"
                onClicked: recovery.retryRequested()
            }
            Action {
                objectName: recovery.renderer ? "feriaCloseCrashedPage" : "feriaCloseUnavailable"
                text: "Close"
                onClicked: recovery.closeRequested()
            }
        }
    }
}
