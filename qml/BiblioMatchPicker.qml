import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: picker
    objectName: "biblioTitleMatchPicker"
    property string title: ""
    property string message: ""
    property bool loading: false
    property bool audio: false
    property var matches: []
    property int generation: 0
    signal picked(var book)

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: parent ? Math.min(720, parent.width - 24) : 720
    height: Math.min(parent ? parent.height - 24 : 540,
                     loading || !matches.length ? 160 : 540)
    modal: true
    focus: true
    padding: 16
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    exit: Transition {}
    onOpened: if (matches.length) results.forceActiveFocus()

    Theme { id: theme }
    background: Rectangle {
        color: "#17191f"
        radius: 14
        border.color: theme.edge
    }
    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: picker.matches.length > 1 ? qsTr("Choose a match for “%1”").arg(picker.title) : picker.title
                color: theme.ink
                font.family: theme.display
                font.pixelSize: 22
                wrapMode: Text.Wrap
            }
            BackAction { onTriggered: picker.close() }
        }
        CataloguePosterGrid {
            id: results
            objectName: "biblioTitleMatchResults"
            Layout.fillWidth: true
            Layout.fillHeight: true
            items: picker.matches
            emptyMessage: picker.loading ? qsTr("Looking up this title…") : picker.message
            metadataExtraHeight: 42
            showBookIdentity: true
            squareArtwork: picker.audio
            fitArtwork: true
            onItemRequested: (item) => picker.picked(item)
            onItemsChanged: if (picker.opened && items.length) {
                currentIndex = 0
                forceActiveFocus()
            }
        }
    }
}
