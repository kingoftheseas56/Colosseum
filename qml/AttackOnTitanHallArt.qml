pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art

    objectName: "attackOnTitanHallArt"
    required property bool compact
    required property var artworkUrls
    readonly property bool ready: board.status === BorderImage.Ready
        && publisher.status === Image.Ready && title.status === Image.Ready
        && crest.status === Image.Ready && author.status === Image.Ready

    readonly property real printScale: Math.min(height / 326, width / 1780)
    readonly property real edgeInset: Math.min(24, width * 0.025)
    readonly property real openSpace: Math.max(0, width - 2 * edgeInset
        - publisher.width - title.width - crest.width - author.width)

    Accessible.ignored: true

    BorderImage {
        id: board
        objectName: "attackOnTitanBinding"
        anchors.fill: parent
        source: art.artworkUrls["assets/universes/hall/attack-on-titan/board.webp"] || ""
        border { left: 12; right: 12; top: 4; bottom: 4 }
        asynchronous: true
    }

    component Print: Image {
        required property string piece
        required property int originalWidth
        required property int originalHeight

        anchors.verticalCenter: parent.verticalCenter
        width: originalWidth * art.printScale
        height: originalHeight * art.printScale
        source: art.artworkUrls["assets/universes/hall/attack-on-titan/" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        mipmap: true
    }

    Print {
        id: publisher
        objectName: "attackOnTitanPublisher"
        piece: "kc"
        originalWidth: 229
        originalHeight: 259
        x: art.edgeInset
    }

    Print {
        id: title
        objectName: "attackOnTitanTitle"
        piece: "title"
        originalWidth: 794
        originalHeight: 294
        x: publisher.x + publisher.width + art.openSpace * 0.29
    }

    Print {
        id: crest
        objectName: "attackOnTitanWings"
        piece: "wings"
        originalWidth: 247
        originalHeight: 282
        x: title.x + title.width + art.openSpace * 0.37
    }

    Print {
        id: author
        objectName: "attackOnTitanAuthor"
        piece: "author"
        originalWidth: 347
        originalHeight: 172
        x: art.width - art.edgeInset - width
    }
}