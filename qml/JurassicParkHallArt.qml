import QtQuick

Item {
    id: art
    objectName: "jurassicParkHallArt"

    required property bool compact
    required property var artworkUrls
    readonly property bool ready: paper.status === BorderImage.Ready
                                  && skull.status === Image.Ready
                                  && publisher.status === Image.Ready
    readonly property real leadingInset: Math.min(52, width * 0.048)
    readonly property real trailingInset: Math.min(38, width * 0.041)
    readonly property real letteringWidth: Math.max(0, skull.x - leadingInset - 8)
    readonly property real letteringScale: 0.77

    Accessible.ignored: true

    FontLoader {
        id: letteringFont
        source: "../assets/fonts/Inter-Bold.otf"
    }

    BorderImage {
        id: paper
        anchors.fill: parent
        source: art.artworkUrls["assets/universes/hall/jurassic-park/paper.webp"] || ""
        asynchronous: true
        border { left: 14; right: 14; top: 13; bottom: 13 }
    }

    Column {
        anchors.left: parent.left
        anchors.leftMargin: art.leadingInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: art.compact ? -1 : -3

        Text {
            width: art.letteringWidth / art.letteringScale
            text: qsTr("JURASSIC PARK")
            color: "#24304a"
            font.family: letteringFont.status === FontLoader.Ready ? letteringFont.name : "sans-serif"
            font.bold: true
            font.pixelSize: art.compact ? 23 : 32
            font.letterSpacing: 0.4
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            transform: Scale { xScale: art.letteringScale }
        }

        Text {
            width: art.letteringWidth / art.letteringScale
            text: qsTr("MICHAEL CRICHTON")
            color: "#ae352a"
            font.family: letteringFont.status === FontLoader.Ready ? letteringFont.name : "sans-serif"
            font.bold: true
            font.pixelSize: art.compact ? 16 : 22
            font.letterSpacing: 0.8
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            transform: Scale { xScale: art.letteringScale }
        }
    }

    Image {
        id: skull
        anchors.right: publisher.left
        anchors.rightMargin: art.compact ? 8 : art.width * 0.11
        anchors.verticalCenter: parent.verticalCenter
        width: height * 1.5
        height: Math.min(art.height - 5, art.width * 0.24)
        source: art.artworkUrls["assets/universes/hall/jurassic-park/skull.webp"] || ""
        sourceSize: Qt.size(360, 240)
        asynchronous: true
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: publisher
        anchors.right: parent.right
        anchors.rightMargin: art.trailingInset
        anchors.verticalCenter: parent.verticalCenter
        width: art.compact ? 16 : 23
        height: width * 62 / 102
        source: art.artworkUrls["assets/universes/hall/jurassic-park/publisher.webp"] || ""
        sourceSize: Qt.size(102, 62)
        asynchronous: true
        fillMode: Image.PreserveAspectFit
    }
}
