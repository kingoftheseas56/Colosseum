pragma ComponentBehavior: Bound
import QtQuick

// The page owns all motion and input. These credits travel as one part of its scroll.
Rectangle {
    id: root
    objectName: "universeFilmCredits"
    required property string title
    required property var people
    required property string summary
    required property string sourceTitle
    required property var catalogues
    required property real viewportHeight

    readonly property bool compact: width < 700
    readonly property int creditSize: compact ? 15 : 19
    readonly property real leadIn: Math.round(viewportHeight * (compact ? 0.22 : 0.27))
    readonly property var catalogueLabels: ({
        "Cinemeta": qsTr("Film & TV"),
        "Apple Books": qsTr("Books"),
        "AudioSilo": qsTr("Audiobooks"),
        "YouTube Music": qsTr("Soundtracks")
    })
    color: "#000000"
    height: implicitHeight
    implicitHeight: leadIn + reel.implicitHeight + Math.round(viewportHeight * 0.34)

    Theme { id: theme }

    Column {
        id: reel
        y: root.leadIn
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(0, Math.min(root.width - (root.compact ? 24 : 58), 1040))
        spacing: root.compact ? 42 : Math.min(92, root.viewportHeight * 0.12)

        Text {
            width: parent.width
            text: qsTr("Credits")
            horizontalAlignment: Text.AlignHCenter
            font.family: theme.ui
            font.weight: Font.DemiBold
            font.pixelSize: root.compact ? 22 : 28
            color: "#ffffff"
            Accessible.role: Accessible.Heading
            Accessible.name: qsTr("%1 credits").arg(root.title)
        }

        Grid {
            id: banks
            width: reel.width
            columns: root.compact ? 1 : 2
            columnSpacing: Math.min(85, width * 0.08)
            rowSpacing: 36
            readonly property real bankWidth: columns === 1 ? width : (width - columnSpacing) / 2
            readonly property real lineSpacing: root.compact ? 10 : 13

            Column {
                id: peopleBank
                objectName: "filmCreditPeople"
                width: banks.bankWidth
                spacing: banks.lineSpacing
                Accessible.name: qsTr("Filmmakers and author")
                Repeater {
                    model: root.people
                    delegate: CreditPair {
                        required property var modelData
                        width: peopleBank.width
                        label: modelData.role
                        name: modelData.name
                    }
                }
            }

            Column {
                id: metadataBank
                objectName: "filmCreditMetadata"
                width: banks.bankWidth
                spacing: banks.lineSpacing
                Accessible.name: qsTr("Colosseum catalogue metadata")
                Repeater {
                    model: root.catalogues
                    delegate: CreditPair {
                        required property var modelData
                        width: metadataBank.width
                        label: root.catalogueLabels[modelData.name] || qsTr("Catalogue")
                        name: modelData.name
                        mark: modelData.mark || ""
                    }
                }

                Column {
                    width: parent.width
                    visible: root.summary.length > 0
                    topPadding: 14
                    spacing: 8
                    Text {
                        width: parent.width
                        text: root.summary
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        font.family: theme.ui
                        font.pixelSize: root.compact ? 14 : 16
                        lineHeight: 1.28
                        color: "#dadada"
                    }
                    Text {
                        width: parent.width
                        visible: root.sourceTitle.length > 0
                        text: root.sourceTitle
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        font.family: theme.ui
                        font.pixelSize: 12
                        color: "#aaa8a5"
                    }
                }
            }
        }
    }

    component CreditPair: Item {
        id: pair
        required property string label
        required property string name
        property url mark: ""
        readonly property real seam: Math.round(width * 0.47)
        readonly property real pairGap: root.compact ? 13 : 20
        height: Math.max(labelText.implicitHeight, nameText.implicitHeight, badge.visible ? badge.height : 0)
        Accessible.role: Accessible.StaticText
        Accessible.name: label + ": " + name

        Text {
            id: labelText
            width: Math.max(0, pair.seam)
            text: pair.label
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
            font.family: theme.ui
            font.weight: Font.DemiBold
            font.pixelSize: root.creditSize
            color: "#ffffff"
        }

        Image {
            id: badge
            x: pair.seam + pair.pairGap
            anchors.verticalCenter: nameText.verticalCenter
            source: pair.mark
            visible: status === Image.Ready
            width: root.compact ? 14 : 17
            height: width
            sourceSize.width: 34
            sourceSize.height: 34
            fillMode: Image.PreserveAspectFit
        }

        Text {
            id: nameText
            x: pair.seam + pair.pairGap + (badge.visible ? badge.width + 8 : 0)
            width: Math.max(0, pair.width - x)
            text: pair.name
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            font.family: theme.ui
            font.pixelSize: root.creditSize
            color: "#dedede"
        }
    }
}
