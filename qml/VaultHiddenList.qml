import QtQuick
import QtQuick.Controls
ListView {
    id: root
    property var rows: []
    signal restoreRequested(var row)
    Theme { id: theme }
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    spacing: 10
    // Artwork and progress replace the rows array. Keep the visible delegates
    // and their focus instead of resetting the model for every such update.
    model: rows.length
    function hint(row) {
        if (row.subtitle) return row.subtitle
        var count = row.items ? row.items.length : 0
        if (!count) return ""
        const label = qsTr("%n file(s)", "", count)
        return row.runtimeText ? qsTr("%1 · %2").arg(label).arg(row.runtimeText) : label
    }
    delegate: Rectangle {
        required property int index
        readonly property var row: root.rows[index] || ({})
        width: root.width - 12; height: Math.max(80, copy.implicitHeight + 24); radius: 12; color: theme.glassTint
        Image {
            id: art
            x: 12; anchors.verticalCenter: parent.verticalCenter; width: 70; height: 54
            source: row.cover || row.poster || ""; fillMode: Image.PreserveAspectFit
            sourceSize.width: width * 2; sourceSize.height: height * 2
            asynchronous: true
        }
        Column {
            id: copy; anchors.left: art.right; anchors.leftMargin: 12; anchors.right: action.left; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 5
            Text { width: parent.width; text: row.title || ""; color: theme.ink; font.family: theme.ui; font.pixelSize: theme.vaultCaption; elide: Text.ElideMiddle }
            Text { width: parent.width; text: root.hint(row); color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: theme.vaultCaption; elide: Text.ElideRight }
        }
        VaultLibraryButton {
            id: action
            anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
            objectName: "vaultRestoreTitle"
            text: qsTr("Restore")
            onClicked: root.restoreRequested(row)
        }
    }
}
