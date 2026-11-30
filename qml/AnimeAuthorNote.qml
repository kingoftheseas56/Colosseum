pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// The manga/anime Information section, styled as a volume's author's-note page: the series
// emblem in the corner, a framed portrait, one quote with its signature, and the catalogue
// marks as the page's ornament and focus.
Item {
    id: root

    required property string textFamily    // body face (Switzer)
    required property url emblem
    required property url portrait
    required property string quote
    required property string signature
    required property var catalogues       // [{ name, mark }]  mark "" = name stands alone

    readonly property real s: Math.min(width, 760) / 760
    implicitHeight: page.height

    Item {
        id: page
        objectName: "universeAuthorNote"
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.width, 760)
        height: noteColumn.implicitHeight + 64

        Rectangle { x: 4; y: 7; width: parent.width; height: parent.height; radius: 3; color: "#80000000" }
        Rectangle {
            anchors.fill: parent; radius: 2
            gradient: Gradient {
                GradientStop { position: 0; color: "#fbfaf6" }
                GradientStop { position: 1; color: "#f1eee6" }
            }
        }
        // the emblem sits where the author's emblem sits on a real note page, flattened to ink
        Image {
            x: 24 * root.s; y: 20 * root.s
            width: 96 * root.s; height: 44 * root.s
            source: root.emblem
            sourceSize.width: 300
            fillMode: Image.PreserveAspectFit
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect { colorization: 1; colorizationColor: "#151515"; brightness: -1 }
        }
        Column {
            id: noteColumn
            y: 36 * root.s
            width: parent.width
            spacing: 22 * root.s
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                objectName: "universeAuthorPortrait"
                visible: String(root.portrait).length > 0
                width: 206 * root.s; height: width
                color: "#ffffff"; border.color: "#1a1a1a"; border.width: 1.5
                Image {
                    anchors.fill: parent; anchors.margins: 5 * root.s
                    source: root.portrait
                    fillMode: Image.PreserveAspectCrop
                }
            }
            Text {
                objectName: "universeAuthorQuote"
                visible: root.quote.length > 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(page.width - 80, 470 * root.s)
                text: root.quote
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: "#141414"
                font.family: root.textFamily
                font.pixelSize: Math.max(13, 16 * root.s)
                lineHeight: 1.15
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.quote.length > 0 && root.signature.length > 0
                text: root.signature
                color: "#141414"
                font.family: root.textFamily
                font.italic: true
                font.pixelSize: Math.max(13, 16 * root.s)
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 44 * root.s
                topPadding: 8 * root.s
                Repeater {
                    model: root.catalogues
                    delegate: Column {
                        id: credit
                        required property var modelData
                        objectName: "universeAuthorCatalogue_" + modelData.name
                        spacing: 8
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: credit.modelData.mark !== "" ? 120 * root.s : markName.implicitWidth
                            height: 40 * root.s
                            Image {
                                anchors.fill: parent
                                visible: credit.modelData.mark !== ""
                                source: credit.modelData.mark
                                sourceSize.height: 120
                                fillMode: Image.PreserveAspectFit
                            }
                            Text {
                                id: markName
                                anchors.centerIn: parent
                                visible: credit.modelData.mark === ""
                                text: credit.modelData.name
                                color: "#151515"
                                font.family: root.textFamily
                                font.weight: Font.Bold
                                font.pixelSize: Math.max(14, 19 * root.s)
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: credit.modelData.mark !== ""
                            text: credit.modelData.name
                            color: "#4a4a4a"
                            font.family: root.textFamily
                            font.pixelSize: Math.max(10, 11 * root.s)
                        }
                    }
                }
            }
        }
    }
}
