pragma ComponentBehavior: Bound
import QtQuick

// An in-flow end-credit roll. The parent owns motion, scroll, focus and reduced motion.
Rectangle {
    id: root
    objectName: "universeFilmCredits"
    required property string title
    required property string textFamily
    required property string creator
    required property string summary
    required property string sourceTitle
    required property var catalogues
    required property real viewportHeight

    color: "#000000"
    height: implicitHeight
    implicitHeight: Math.round(root.viewportHeight * 0.34) + reel.implicitHeight
                    + Math.round(root.viewportHeight * 0.34)

    Theme { id: theme }

    Column {
        id: reel
        y: Math.round(root.viewportHeight * 0.34)
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.width - 32, 560)
        spacing: 30

        Text {
            width: parent.width
            text: root.title
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font.family: root.textFamily
            font.pixelSize: Math.min(52, Math.max(32, root.width * 0.065))
            color: "#ffffff"
            Accessible.role: Accessible.Heading
        }
        Column {
            width: parent.width
            spacing: 7
            visible: root.creator.length > 0
            CreditLabel { width: parent.width; text: qsTr("Created by") }
            CreditName { width: parent.width; text: root.creator; font.pixelSize: 26 }
        }
        Column {
            width: parent.width
            spacing: 10
            visible: root.summary.length > 0
            CreditName { width: parent.width; text: root.summary; font.pixelSize: 18; lineHeight: 1.35 }
            CreditName {
                width: parent.width
                visible: root.sourceTitle.length > 0
                text: root.sourceTitle
                color: "#aaa8a5"
                font.pixelSize: 12
            }
        }
        Column {
            width: parent.width
            spacing: 12
            visible: root.catalogues.length > 0
            CreditLabel { width: parent.width; text: qsTr("Catalogue credits") }
            Repeater {
                model: root.catalogues
                delegate: Item {
                    id: credit
                    required property var modelData
                    width: reel.width
                    height: Math.max(24, creditLine.implicitHeight)
                    Row {
                        id: creditLine
                        anchors.centerIn: parent
                        spacing: 10
                        Image {
                            source: credit.modelData.mark
                            visible: status === Image.Ready
                            width: 19
                            height: 19
                            sourceSize.width: 38
                            sourceSize.height: 38
                            fillMode: Image.PreserveAspectFit
                        }
                        Text {
                            color: "#eeedeb"
                            text: credit.modelData.name
                            textFormat: Text.PlainText
                            font.family: theme.ui
                            font.pixelSize: 16
                        }
                    }
                }
            }
        }
    }

    component CreditName: Text {
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        font.family: theme.ui
        color: "#eeedeb"
    }
    component CreditLabel: CreditName {
        font.family: root.textFamily
        font.pixelSize: 13
        font.letterSpacing: 2
        font.capitalization: Font.AllUppercase
        color: "#c9c8c5"
    }
}
