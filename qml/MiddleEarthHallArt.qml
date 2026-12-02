import QtQuick

Item {
    id: art
    objectName: "middleEarthHallArt"

    required property bool compact
    required property var artworkUrls
    readonly property bool ready: cloth.status === BorderImage.Ready
                                  && monogram.status === Image.Ready
                                  && ring.status === Image.Ready
    readonly property real edgeInset: Math.min(32, width * 0.055)
    readonly property real titleInset: edgeInset + ring.width + 8

    Accessible.ignored: true

    FontLoader {
        id: serif
        source: "../assets/fonts/domitian/Domitian-Bold.otf"
    }

    BorderImage {
        id: cloth
        anchors.fill: parent
        source: art.artworkUrls["assets/universes/hall/middle-earth/cloth-spine.png"] || ""
        asynchronous: true
        border { left: 13; top: 13; right: 13; bottom: 13 }
        horizontalTileMode: BorderImage.Repeat
    }

    Image {
        id: monogram
        x: art.edgeInset
        anchors.verticalCenter: parent.verticalCenter
        width: art.compact ? 27 : 30
        height: width * 88 / 64
        source: art.artworkUrls["assets/universes/hall/middle-earth/tolkien-monogram.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(64, 88)
        fillMode: Image.PreserveAspectFit
    }

    Text {
        anchors.centerIn: parent
        width: Math.max(0, art.width - art.titleInset * 2)
        text: qsTr("Middle-earth")
        horizontalAlignment: Text.AlignHCenter
        color: "#cd654f"
        style: Text.Raised
        styleColor: "#100b07"
        font.family: serif.status === FontLoader.Ready ? serif.name : "serif"
        font.bold: true
        font.capitalization: Font.SmallCaps
        font.pixelSize: art.compact ? 23 : 34
        font.letterSpacing: art.compact ? 1.25 : 3
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 15
    }

    Image {
        id: ring
        anchors.right: parent.right
        anchors.rightMargin: art.edgeInset
        anchors.verticalCenter: parent.verticalCenter
        width: art.compact ? 40 : 46
        height: width * 124 / 100
        source: art.artworkUrls["assets/universes/hall/middle-earth/ring-and-eye.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(100, 124)
        fillMode: Image.PreserveAspectFit
    }
}
