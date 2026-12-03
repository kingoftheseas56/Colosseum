pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art

    objectName: "witcherHallArt"
    required property bool compact
    required property var artworkUrls

    readonly property bool ready: board.status === BorderImage.Ready
        && leftMark.status === Image.Ready && title.status === Image.Ready
        && emblem.status === Image.Ready
    readonly property real edgeInset: Math.min(29, width * 0.025)
    // Reserve the wider left print on both sides so the title stays centered.
    readonly property real printScale: Math.min(height / 224,
        Math.max(0, width - 2 * edgeInset - 4) / 1634)

    Accessible.ignored: true

    BorderImage {
        id: board
        objectName: "witcherSagaBinding"
        anchors.fill: parent
        source: art.artworkUrls["assets/universes/hall/the-witcher/saga-board.webp"] || ""
        border { left: 12; right: 16; top: 4; bottom: 5 }
        asynchronous: true
    }

    component Print: Image {
        required property string piece
        required property int originalWidth
        required property int originalHeight

        anchors.verticalCenter: parent.verticalCenter
        width: originalWidth * art.printScale
        height: originalHeight * art.printScale
        source: art.artworkUrls["assets/universes/hall/the-witcher/saga-" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        mipmap: true
    }

    Print {
        id: leftMark
        objectName: "witcherSagaLeft"
        piece: "left"
        originalWidth: 275
        originalHeight: 193
        x: art.edgeInset
    }

    Print {
        id: title
        objectName: "witcherSagaTitle"
        piece: "title"
        originalWidth: 1084
        originalHeight: 180
        anchors.horizontalCenter: parent.horizontalCenter
    }

    Print {
        id: emblem
        objectName: "witcherSagaEmblem"
        piece: "emblem"
        originalWidth: 196
        originalHeight: 173
        x: art.width - art.edgeInset - width
    }
}