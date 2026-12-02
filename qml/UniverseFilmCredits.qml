pragma ComponentBehavior: Bound
import QtQuick

// The page owns all motion and input. These credits travel as one part of its scroll.
Rectangle {
    id: root
    objectName: "universeFilmCredits"
    required property string title
    property string heading: qsTr("End Credits")
    required property var people
    property string peopleHeading: ""
    required property string summary
    required property string sourceTitle
    required property var catalogues
    required property string headingFamily
    required property string peopleNameFamily
    required property real viewportHeight

    // Optional two-panel credit artwork. Other film-led profiles retain the black reel.
    property var scenic: null
    property url scenicArtwork: ""
    property url backdrop: ""
    readonly property bool scenicEnabled: !!scenic && scenicArtwork.toString().length > 0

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
    implicitHeight: scenicEnabled ? scenicLoader.item?.implicitHeight || 0
                                  : leadIn + reel.implicitHeight + Math.round(viewportHeight * 0.34)

    Theme { id: theme }

    Image {
        objectName: "filmCreditBackdrop"
        anchors.fill: parent
        visible: !root.scenicEnabled && status === Image.Ready
        source: root.backdrop
        fillMode: Image.PreserveAspectCrop
    }

    Column {
        id: reel
        visible: !root.scenicEnabled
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
                Accessible.name: root.peopleHeading || qsTr("Filmmakers and author")
                Text {
                    width: parent.width
                    visible: root.peopleHeading.length > 0
                    text: root.peopleHeading
                    color: "#ffffff"
                    font.family: root.headingFamily
                    font.pixelSize: root.creditSize
                    font.capitalization: Font.AllUppercase
                    horizontalAlignment: Text.AlignHCenter
                    Accessible.role: Accessible.Heading
                }
                Repeater {
                    model: root.people
                    delegate: CreditPair {
                        required property var modelData
                        required property int index
                        width: peopleBank.width
                        label: modelData.role || ""
                        name: modelData.name
                        nameFamily: root.peopleNameFamily
                        thanks: modelData.thanks || ""
                        objectName: thanks ? "filmCreditThanks_" + index : "filmCreditPerson_" + index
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

    Loader {
        id: scenicLoader
        width: root.width
        active: root.scenicEnabled
        sourceComponent: Column {
            width: scenicLoader.width
            ScenicPanel {
                objectName: "scenicOriginalShow"
                width: parent.width
                defaultGround: "#e0e9f2"
                frameNumber: 0
                textContent: Column {
                    spacing: Math.max(9, root.creditSize * 0.70)
                    ScenicHeading { text: qsTr("Original Series") }
                    Repeater {
                        model: root.people
                        delegate: Column {
                            id: originalCredit
                            required property var modelData
                            width: parent.width
                            spacing: 2
                            Text {
                                width: parent.width
                                text: originalCredit.modelData.role
                                textFormat: Text.PlainText
                                horizontalAlignment: Text.AlignHCenter
                                font.family: root.headingFamily
                                font.letterSpacing: 0.7
                                font.pixelSize: Math.max(12, root.creditSize - 5)
                                font.weight: Font.DemiBold
                                color: "#252e39"
                            }
                            Text {
                                width: parent.width
                                text: originalCredit.modelData.name
                                textFormat: Text.PlainText
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                font.family: root.headingFamily
                                font.weight: Font.Medium
                                font.pixelSize: root.creditSize
                                color: "#161c26"
                            }
                        }
                    }
                }
            }

            ScenicPanel {
                objectName: "scenicCatalogue"
                width: parent.width
                defaultGround: "#f5e4cd"
                frameNumber: 1
                textContent: Column {
                    spacing: Math.max(9, root.creditSize * 0.70)
                    ScenicHeading { text: qsTr("Colosseum Catalogue") }
                    Repeater {
                        model: root.catalogues
                        delegate: CreditPair {
                            required property var modelData
                            required property int index
                            width: parent.width
                            label: root.catalogueLabels[modelData.name] || qsTr("Comics")
                            name: modelData.name
                            mark: modelData.mark || ""
                            markerName: "scenicMarker_" + index
                            labelColor: "#35291c"
                            nameColor: "#231910"
                        }
                    }
                }
            }
        }
    }

    component ScenicHeading: Text {
        width: parent.width
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        font.family: root.headingFamily
        font.weight: Font.DemiBold
        font.letterSpacing: 1.4
        font.pixelSize: root.creditSize + 5
        color: "#1c2028"
        Accessible.role: Accessible.Heading
    }

    component ScenicPanel: Rectangle {
        id: panel
        required property int frameNumber
        required property color defaultGround
        required property Component textContent
        color: defaultGround
        height: Math.max(content.implicitHeight + 90, Math.min(width * 9 / 16, root.viewportHeight * 0.76))
        clip: true
        Image {
            objectName: "scenicCreditArtwork"
            anchors.fill: parent
            source: root.scenicArtwork
            sourceClipRect: root.scenicEnabled
                ? Qt.rect(0, panel.frameNumber * root.scenic.panelHeight, root.scenic.sourceWidth, root.scenic.panelHeight)
                : Qt.rect(0, 0, 0, 0)
            fillMode: Image.PreserveAspectCrop
            mipmap: true
        }
        Loader {
            id: content
            width: Math.min(panel.width - 44, 600)
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.max(16, Math.round((panel.height - height) * 0.40))
            sourceComponent: panel.textContent
        }
    }

    component CreditPair: Item {
        id: pair
        required property string label
        required property string name
        property string nameFamily: theme.ui
        property string thanks: ""
        property url mark: ""
        property string markerName: ""
        property color labelColor: "#ffffff"
        property color nameColor: "#dedede"
        readonly property real seam: Math.round(width * 0.47)
        readonly property real pairGap: Math.max(10, root.creditSize + 1)
        height: thanks.length > 0 ? note.implicitHeight
            : Math.max(labelText.implicitHeight, nameText.implicitHeight, badge.visible ? badge.height : 0)
        Accessible.role: Accessible.StaticText
        readonly property bool nameOnly: !label && !thanks && !mark.toString()
        Accessible.name: thanks ? name + ". " + thanks : label ? label + ": " + name : name

        Text {
            id: labelText
            visible: pair.thanks.length === 0
            width: Math.max(0, pair.seam)
            text: pair.label
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
            font.family: theme.ui
            font.weight: Font.DemiBold
            font.pixelSize: root.creditSize
            color: pair.labelColor
        }

        Image {
            id: badge
            objectName: pair.markerName
            x: pair.seam + pair.pairGap
            anchors.verticalCenter: nameText.verticalCenter
            source: pair.mark
            visible: pair.thanks.length === 0 && status === Image.Ready
            width: Math.max(12, root.creditSize - 2)
            height: width
            sourceSize.width: 34
            sourceSize.height: 34
            fillMode: Image.PreserveAspectFit
        }

        Text {
            id: nameText
            visible: pair.thanks.length === 0
            x: pair.nameOnly ? 0 : pair.seam + pair.pairGap + (badge.visible ? badge.width + 8 : 0)
            horizontalAlignment: pair.nameOnly ? Text.AlignHCenter : Text.AlignLeft
            width: Math.max(0, pair.width - x)
            text: pair.name
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            font.family: pair.nameFamily
            font.pixelSize: root.creditSize
            color: pair.nameColor
        }

        Column {
            id: note
            visible: pair.thanks.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, 360)
            spacing: 3
            Text {
                width: parent.width
                text: pair.name
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.family: pair.nameFamily
                font.pixelSize: root.creditSize
                color: pair.labelColor
            }
            Text {
                objectName: "filmCreditThanksCopy"
                width: parent.width
                text: pair.thanks
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.family: theme.ui
                font.pixelSize: Math.max(12, root.creditSize - 4)
                color: pair.nameColor
            }
        }
    }
}
