import QtQuick
import QtQuick.Controls

Column {
    id: sources
    objectName: "biblioVaultSources"
    property var copies: []
    signal copyRequested(var copy)
    visible: copies.length > 0
    topPadding: visible ? 24 : 0
    spacing: 8

    Theme { id: theme }

    Text {
        visible: sources.visible
        text: qsTr("Sources · Your copy")
        color: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: theme.fontSize(13)
        font.weight: Font.DemiBold
    }
    Repeater {
        model: sources.copies
        delegate: Button {
            id: row
            required property var modelData
            required property int index
            objectName: "biblioVaultCopy_" + index
            width: sources.width
            enabled: !!modelData.available
            onClicked: sources.copyRequested(modelData)
            Accessible.name: label.text + ", " + folder.text
            background: Rectangle {
                color: row.hovered || row.activeFocus ? "#20ffffff" : "#12ffffff"
                radius: 10
            }
            contentItem: Column {
                spacing: 4
                Text {
                    id: label
                    width: parent.width
                    textFormat: Text.PlainText
                    text: row.modelData.name || qsTr("%n audio file(s)", "", row.modelData.fileCount)
                    color: theme.ink
                    wrapMode: Text.Wrap
                    font.family: theme.ui
                    font.pixelSize: theme.fontSize(14)
                }
                Text {
                    id: folder
                    objectName: "biblioVaultCopyFolder_" + row.index
                    width: parent.width
                    textFormat: Text.PlainText
                    text: row.modelData.folder
                    color: theme.inkDim
                    wrapMode: Text.WrapAnywhere
                    font.family: theme.ui
                    font.pixelSize: theme.fontSize(12)
                }
                Text {
                    visible: !row.enabled
                    width: parent.width
                    text: row.modelData.supported === false
                        ? qsTr("Format unavailable in this reader") : qsTr("File unavailable")
                    color: theme.inkDimmer
                    wrapMode: Text.Wrap
                    font.family: theme.ui
                    font.pixelSize: theme.fontSize(12)
                }
            }
        }
    }
}
