pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "collections"

Popup {
    id: dialog
    objectName: "tankobanChapterRemovalDialog"

    required property var downloader
    property bool comicIssue: false
    property string chapterId: ""
    property string chapterLabel: ""
    property string errorText: ""
    property Item invoker: null

    function request(id, label, action) {
        if (dialog.visible || !dialog.downloader || !id)
            return
        dialog.chapterId = id
        dialog.chapterLabel = label
        dialog.invoker = action
        dialog.open()
    }

    function removeDownload() {
        if (!dialog.visible || !dialog.downloader || !dialog.chapterId)
            return
        const result = dialog.comicIssue
            ? dialog.downloader.deleteIssue(dialog.chapterId)
            : dialog.downloader.deleteChapter(dialog.chapterId)
        if (!result || result.success !== true) {
            dialog.errorText = (result && result.message) || (dialog.comicIssue
                ? qsTr("Could not remove the issue download.")
                : qsTr("Could not remove the chapter download."))
            return
        }
        dialog.close()
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: parent ? Math.min(480, parent.width - 32) : 480
    padding: 24
    modal: true
    dim: true
    focus: true
    closePolicy: Popup.CloseOnEscape

    onDownloaderChanged: if (visible) close()
    onOpened: cancelButton.forceActiveFocus(Qt.PopupFocusReason)
    onClosed: {
        const action = dialog.invoker
        dialog.chapterId = ""
        dialog.chapterLabel = ""
        dialog.errorText = ""
        dialog.invoker = null
        if (action && action.visible && action.enabled)
            action.forceActiveFocus(Qt.PopupFocusReason)
    }

    Theme { id: theme }
    Overlay.modal: Rectangle { color: "#b4000209" }
    background: Rectangle { radius: 16; color: "#171b26"; border.width: 1; border.color: theme.edge }

    contentItem: ColumnLayout {
        spacing: 16

        Text {
            Layout.fillWidth: true
            text: qsTr("Remove download?")
            color: theme.ink
            font.family: theme.display
            font.pixelSize: 27
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            text: qsTr("Remove the local copy of %1 from this device. Your reading progress is kept.").arg(dialog.chapterLabel)
            textFormat: Text.PlainText
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 14
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            visible: dialog.errorText.length > 0
            text: dialog.errorText
            textFormat: Text.PlainText
            color: "#efb6a9"
            font.family: theme.ui
            font.pixelSize: 13
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
        }
        GridLayout {
            Layout.alignment: Qt.AlignRight
            columns: dialog.availableWidth < 280 ? 1 : 2
            columnSpacing: 8
            rowSpacing: 8
            CollectionActionButton {
                id: cancelButton
                objectName: "cancelTankobanChapterRemoval"
                Layout.fillWidth: true
                text: qsTr("Cancel")
                emphasis: "ghost"
                KeyNavigation.tab: removeButton
                KeyNavigation.backtab: removeButton
                onClicked: dialog.close()
            }
            CollectionActionButton {
                id: removeButton
                objectName: "confirmTankobanChapterRemoval"
                Layout.fillWidth: true
                text: qsTr("Remove download")
                destructive: true
                KeyNavigation.tab: cancelButton
                KeyNavigation.backtab: cancelButton
                onClicked: dialog.removeDownload()
            }
        }
    }
}
