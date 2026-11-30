pragma ComponentBehavior: Bound
import QtQuick

// The page owns all motion and input. These credits travel as one part of its scroll.
Rectangle {
    id: root
    objectName: "universeFilmCredits"
    required property string title
    property string heading: qsTr("End Credits")
    required property var people
    required property string summary
    required property string sourceTitle
    required property var catalogues
    required property string headingFamily
    required property string peopleNameFamily
    required property real viewportHeight

    readonly property int creditSize: Math.min(19, Math.max(13, Math.round(width / 42)))
    readonly property real leadIn: Math.round(viewportHeight * 0.27)
    readonly property var catalogueLabels: ({
        "Cinemeta": qsTr("Film & TV"),
        "Apple Books": qsTr("Books"),
        "AudioSilo": qsTr("Audiobooks"),
        "YouTube Music": qsTr("Soundtracks"),
        "MyAnimeList (MAL)": qsTr("Manga")
    })
    color: "#000000"
    height: implicitHeight
    implicitHeight: leadIn + reel.implicitHeight + Math.round(viewportHeight * 0.34)

    Theme { id: theme }

    Column {
        id: reel
        y: root.leadIn
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(0, Math.min(root.width - Math.min(58, root.width * 0.06), 1040))
        spacing: Math.min(92, root.viewportHeight * 0.12)

        Text {
            width: parent.width
            text: root.heading
            horizontalAlignment: Text.AlignHCenter
            font.family: root.headingFamily
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 2.8
            font.pixelSize: root.creditSize + 4
            color: "#ffffff"
            Accessible.role: Accessible.Heading
            Accessible.name: qsTr("%1 credits").arg(root.title)
        }

        Grid {
            id: banks
            width: reel.width
            columns: 2
            columnSpacing: Math.min(85, width * 0.08)
            readonly property real bankWidth: (width - columnSpacing) / 2
            readonly property real lineSpacing: Math.max(8, root.creditSize - 6)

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
                        nameFamily: root.peopleNameFamily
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
            }
        }

        Column {
            width: Math.min(parent.width, 540)
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.summary.length > 0
            spacing: 8
            Text {
                width: parent.width
                text: root.summary
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.family: theme.ui
                font.pixelSize: Math.max(12, root.creditSize - 3)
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

    component CreditPair: Item {
        id: pair
        required property string label
        required property string name
        property string nameFamily: theme.ui
        property url mark: ""
        readonly property real seam: Math.round(width * 0.47)
        readonly property real pairGap: Math.max(10, root.creditSize + 1)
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
            width: Math.max(12, root.creditSize - 2)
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
            font.family: pair.nameFamily
            font.pixelSize: root.creditSize
            color: "#dedede"
        }
    }
}
