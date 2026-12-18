pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root

    required property string textFamily
    required property var facts
    readonly property string defaultSummary: qsTr("<span style='color:#622f34;font-size:1.4em'>T</span>he Wizarding World — Rowling’s seven novels, the eight films, and the Fantastic Beasts era beyond.")
    property string summary: defaultSummary
    property int summaryFormat: Text.RichText
    required property bool compact
    required property real viewportWidth
    required property url appleBooksMark
    required property url cinemetaMark
    property bool folioMode: false
    property bool centeredQuote: false
    property string creator: ""
    property string sourceTitle: ""
    property string sourceUrl: ""
    property string licenseName: ""
    property string licenseUrl: ""
    property var catalogues: []

    readonly property real leafWidth: (width - 14) / (compact ? 1 : 2)
    readonly property real inset: Math.min(50, Math.max(20, Math.min(viewportWidth * 0.04, leafWidth * 0.14)))
    readonly property real legacyLeavesHeight: Math.max(373, Math.max(leftCopy.implicitHeight, rightCopy.implicitHeight) + 2 * inset)
    readonly property real creditGap: synopsisCopy.implicitHeight > 0 ? synopsisCopy.spacing : 0
    readonly property real synopsisHeight: synopsisCopy.implicitHeight
        + (centeredQuote ? quote.implicitHeight + creditGap : 0)
    readonly property real folioLeavesHeight: Math.max(373, Math.max(synopsisHeight, catalogueCopy.implicitHeight) + 2 * inset)
    readonly property real leavesHeight: folioMode ? folioLeavesHeight : legacyLeavesHeight
    height: leaves.implicitHeight + 10
    radius: 12
    border.color: "#8a6e5e"
    color: "#5c4136"
    objectName: "wizardingInformationFolio"

    FontLoader {
        id: quoteFont
        source: Qt.resolvedUrl("../assets/fonts/Literata-Italic.ttf")
    }

    function htmlEscape(value) {
        return String(value || "").replace(/&/g, "&amp;").replace(/</g, "&lt;")
                .replace(/>/g, "&gt;").replace(/\"/g, "&quot;").replace(/'/g, "&#39;")
    }

    function attributionLink(label, url) {
        const safeLabel = htmlEscape(label)
        const href = String(url || "")
        return /^https:\/\//i.test(href)
                ? "<a href=\"" + htmlEscape(href) + "\" style=\"color:#594332\">" + safeLabel + "</a>"
                : safeLabel
    }

    readonly property string attributionText: {
        const lines = []
        if (sourceTitle || sourceUrl) {
            const article = attributionLink(sourceTitle || sourceUrl, sourceUrl)
            lines.push(qsTr("Source: %1").arg(article))
        }
        if (licenseName || licenseUrl) {
            const license = attributionLink(licenseName || licenseUrl, licenseUrl)
            lines.push(qsTr("License: %1").arg(license))
        }
        return lines.join("<br/>")
    }

    Repeater {
        model: 3
        delegate: Rectangle {
            required property int index
            x: 8 + index
            y: root.height - 8 + index * 2
            width: root.width - 2 * x
            height: 4
            radius: 2
            color: index % 2 === 0 ? "#dfcbaa" : "#c3ab8d"
        }
    }
    Grid {
        id: leaves
        columns: root.compact ? 1 : 2
        spacing: root.folioMode && root.compact ? 12 : 0
        x: 7; y: 1

        Rectangle {
            objectName: "wizardingSynopsisLeaf"
            width: root.leafWidth
            height: root.folioMode
                ? (root.compact ? Math.max(240, root.synopsisHeight + 2 * root.inset) : root.leavesHeight)
                : (root.compact ? leftCopy.implicitHeight + 2 * root.inset : root.leavesHeight)
            radius: 15
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#d9cab3" }
                GradientStop { position: 0.09; color: "#f3e6ce" }
                GradientStop { position: 0.78; color: "#f3e6ce" }
                GradientStop { position: 1; color: root.compact ? "#ded0b8" : "#b4a088" }
            }
            Text {
                id: leftCopy
                objectName: "wizardingLegacySummary"
                visible: !root.folioMode
                x: root.inset; y: root.inset
                width: parent.width - 2 * x
                text: root.summary
                textFormat: root.summaryFormat
                color: "#2b2625"
                font.family: root.textFamily
                font.pixelSize: Math.min(30, Math.max(20, root.viewportWidth * 0.026))
                lineHeight: 1.18
                wrapMode: Text.WordWrap
            }
            Text {
                id: quote
                objectName: "wizardingFolioQuote"
                visible: root.folioMode && root.centeredQuote
                // Keep short quotes centered and leave the credit block its own space.
                x: root.inset
                y: Math.min((parent.height - height) / 2, synopsisCopy.y - root.creditGap - height)
                width: parent.width - 2 * root.inset
                horizontalAlignment: Text.AlignHCenter
                text: root.summary
                textFormat: Text.PlainText
                color: "#35241e"
                font.family: quoteFont.status === FontLoader.Ready ? quoteFont.name : "Georgia"
                font.italic: true
                font.pixelSize: root.compact ? 29 : 35
                lineHeight: 1.12
                wrapMode: Text.WordWrap
            }
            Column {
                id: synopsisCopy
                visible: root.folioMode
                x: root.inset
                y: root.centeredQuote ? parent.height - root.inset - height : root.inset
                width: parent.width - 2 * x
                spacing: root.compact ? 14 : 16

                Text {
                    id: synopsisText
                    objectName: "wizardingSynopsisText"
                    visible: !root.centeredQuote
                    width: parent.width
                    text: root.summary
                    textFormat: Text.PlainText
                    color: "#2b2625"
                    font.family: "Switzer"
                    font.pixelSize: root.compact ? 16 : 18
                    lineHeight: 1.34
                    lineHeightMode: Text.ProportionalHeight
                    wrapMode: Text.WordWrap
                }
                Text {
                    objectName: "wizardingCreatorCredit"
                    visible: root.creator.length > 0
                    width: parent.width
                    text: qsTr("Created by %1").arg(root.creator)
                    color: "#2f241e"
                    font.family: "Switzer"
                    font.pixelSize: root.compact ? 14 : 15
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    id: attribution
                    objectName: "wizardingSynopsisAttribution"
                    visible: root.attributionText.length > 0
                    width: parent.width
                    text: root.attributionText
                    textFormat: Text.RichText
                    color: "#69584a"
                    linkColor: "#594332"
                    font.family: "Switzer"
                    font.pixelSize: 11
                    lineHeight: 1.25
                    lineHeightMode: Text.ProportionalHeight
                    wrapMode: Text.WordWrap
                    onLinkActivated: function(link) { Qt.openUrlExternally(link) }
                }
            }
        }
        Rectangle {
            objectName: "wizardingCatalogueLeaf"
            width: root.leafWidth
            height: root.folioMode
                ? (root.compact ? Math.max(240, catalogueCopy.implicitHeight + 2 * root.inset) : root.leavesHeight)
                : (root.compact ? rightCopy.implicitHeight + 2 * root.inset : root.leavesHeight)
            radius: 15
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: root.compact ? "#d9cab3" : "#a89378" }
                GradientStop { position: 0.24; color: "#f5e9d1" }
                GradientStop { position: 0.9; color: "#f5e9d1" }
                GradientStop { position: 1; color: "#d3c1a7" }
            }
            Column {
                id: rightCopy
                visible: !root.folioMode
                x: root.inset; y: root.inset
                width: parent.width - 2 * x
                readonly property real labelWidth: width * 0.39

                Repeater {
                    model: root.facts
                    delegate: Item {
                        id: row
                        required property var modelData
                        width: rightCopy.width
                        height: Math.max(label.implicitHeight, value.implicitHeight) + 20
                        Text {
                            id: label
                            objectName: "wizardingLegacyFactLabel"
                            width: rightCopy.labelWidth - 7
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.label
                            color: "#674839"
                            font.family: root.textFamily
                            font.pixelSize: 11
                            font.capitalization: Font.AllUppercase
                            font.letterSpacing: 1.35
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            id: value
                            objectName: "wizardingLegacyFactValue"
                            x: rightCopy.labelWidth
                            width: parent.width - x
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.value
                            color: "#2f241e"
                            font.family: root.textFamily
                            font.pixelSize: root.compact ? 15 : 18
                            wrapMode: Text.WordWrap
                        }
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: 1
                            color: "#2a6a4d3d"
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: providers.implicitHeight + 14
                    Text {
                        width: rightCopy.labelWidth
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Catalogue")
                        color: "#674839"
                        font.family: root.textFamily
                        font.pixelSize: 11
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 1.35
                        wrapMode: Text.WordWrap
                    }
                    Column {
                        id: providers
                        x: rightCopy.labelWidth
                        width: parent.width - x
                        y: 12
                        spacing: 6
                        Repeater {
                            model: [
                                { name: "Apple Books", mark: root.appleBooksMark },
                                { name: "Cinemeta", mark: root.cinemetaMark }
                            ]
                            delegate: Item {
                                id: provider
                                required property var modelData
                                width: providers.width
                                height: Math.max(28, providerName.implicitHeight)
                                Image {
                                    width: 25; height: 25
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: provider.modelData.mark
                                    fillMode: Image.PreserveAspectFit
                                    opacity: 0.86
                                }
                                Text {
                                    id: providerName
                                    objectName: "wizardingLegacyCatalogueName"
                                    x: 33
                                    width: Math.max(0, parent.width - x)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: provider.modelData.name
                                    color: "#2f241e"
                                    font.family: root.textFamily
                                    font.pixelSize: root.compact ? 13 : 17
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }
            Column {
                id: catalogueCopy
                visible: root.folioMode
                x: root.inset; y: root.inset
                width: parent.width - 2 * x
                spacing: root.compact ? 9 : 11

                Text {
                    objectName: "wizardingCatalogueHeading"
                    text: qsTr("Catalogue credits")
                    color: "#674839"
                    font.family: root.textFamily
                    font.pixelSize: 11
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1.35
                }
                Repeater {
                    model: root.catalogues
                    delegate: Row {
                        id: catalogueRow
                        required property var modelData
                        width: catalogueCopy.width
                        height: Math.max(32, catalogueName.implicitHeight)
                        spacing: 10
                        Item {
                            id: markBox
                            width: 30
                            height: 32
                            Accessible.ignored: true
                            Image {
                                width: 28; height: 28
                                anchors.centerIn: parent
                                source: catalogueRow.modelData.mark
                                sourceSize: Qt.size(56, 56)
                                fillMode: Image.PreserveAspectFit
                                Accessible.ignored: true
                            }
                        }
                        Text {
                            id: catalogueName
                            objectName: "wizardingCatalogueName"
                            width: catalogueRow.width - markBox.width - catalogueRow.spacing
                            anchors.verticalCenter: parent.verticalCenter
                            text: catalogueRow.modelData.name
                            color: "#2f241e"
                            font.family: "Switzer"
                            font.pixelSize: root.compact ? 16 : 17
                            lineHeight: 1.2
                            lineHeightMode: Text.ProportionalHeight
                            wrapMode: Text.WordWrap
                        }
                    }
                }
            }
        }
    }
}
