import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Column {
    id: sources
    objectName: "biblioVaultSources"
    property var copies: []
    signal copyRequested(var copy)
    visible: copies.length > 0
    topPadding: visible ? 24 : 0
    spacing: 8

    readonly property var formats: copies.map(copy => {
        const extension = /\.([^.]+)$/.exec(copy.name || "")
        return extension ? extension[1].toUpperCase() : qsTr("Ebook")
    })

    Theme { id: theme }

    RowLayout {
        width: sources.width
        Text {
            Layout.fillWidth: true
            text: qsTr("Your Copy")
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: theme.fontSize(15)
            font.weight: Font.DemiBold
        }
        Button {
            id: locations
            objectName: "biblioVaultCopyLocations"
            flat: true
            checkable: true
            text: checked ? qsTr("Hide locations") : qsTr("Show locations")
            palette.buttonText: theme.inkDim
            palette.windowText: theme.inkDim
            palette.brightText: theme.ink
            palette.dark: theme.vaultSurfaceHi
            palette.highlight: theme.gold
            font.family: theme.ui
            font.pixelSize: theme.fontSize(12)
        }
    }

    Repeater {
        model: sources.copies
        delegate: Button {
            id: row
            required property var modelData
            required property int index
            readonly property bool audiobook: !!modelData.recordingKey
            readonly property string format: sources.formats[index] || ""
            readonly property bool sharedFormat: sources.formats.some((format, i) => i !== index && format === row.format)
            readonly property bool sharedName: sources.copies.some((copy, i) => i !== index && copy.name === modelData.name)
            readonly property string copyName: audiobook
                ? (modelData.title || qsTr("Audiobook recording"))
                : format
            readonly property string secondaryText: {
                if (audiobook) {
                    const count = Number(modelData.fileCount)
                    const tracks = count === 1 ? qsTr("1 track") : qsTr("%1 tracks").arg(count)
                    const evidence = modelData.workEvidence || {}
                    const part = evidence.part > 0 && evidence.part <= evidence.partCount
                        ? qsTr("Part %1 of %2").arg(evidence.part).arg(evidence.partCount) : ""
                    return [evidence.narrator || evidence.edition || modelData.author, part, tracks]
                        .filter(Boolean).join(" · ")
                }
                if (!sharedFormat)
                    return ""
                if (!sharedName)
                    return modelData.name
                const number = sources.copies.slice(0, index + 1).filter(copy => copy.name === modelData.name).length
                return qsTr("Copy %1 · %2").arg(number).arg(modelData.name)
            }

            objectName: "biblioVaultCopy_" + index
            width: sources.width
            enabled: !!modelData.available
            padding: 12
            onClicked: sources.copyRequested(modelData)
            Accessible.name: [copyName, secondaryText, availability.text].filter(Boolean).join(", ")
            background: Rectangle {
                color: row.hovered || row.activeFocus ? "#20ffffff" : "#12ffffff"
                radius: 10
            }
            contentItem: RowLayout {
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        objectName: "biblioVaultCopyLabel_" + row.index
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: row.copyName
                        elide: Text.ElideRight
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(14)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        textFormat: Text.PlainText
                        text: row.secondaryText
                        elide: Text.ElideRight
                        color: theme.inkDim
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(12)
                    }
                    Text {
                        objectName: "biblioVaultCopyFolder_" + row.index
                        Layout.fillWidth: true
                        visible: locations.checked && text.length > 0
                        textFormat: Text.PlainText
                        text: row.modelData.path || row.modelData.folder || ""
                        color: theme.inkDim
                        wrapMode: Text.WrapAnywhere
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(12)
                    }
                    Text {
                        id: availability
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: row.enabled ? "" : row.modelData.supported === false
                            ? qsTr("Format unavailable in this reader") : qsTr("File unavailable")
                        color: theme.inkDimmer
                        wrapMode: Text.Wrap
                        font.family: theme.ui
                        font.pixelSize: theme.fontSize(12)
                    }
                }
                Text {
                    visible: row.enabled
                    text: row.audiobook ? qsTr("Listen") : qsTr("Read")
                    color: theme.gold
                    font.family: theme.ui
                    font.pixelSize: theme.fontSize(12)
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
