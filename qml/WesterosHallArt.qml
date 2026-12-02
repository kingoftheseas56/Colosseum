import QtQuick

Item {
    id: art

    objectName: "westerosHallArt"
    required property bool compact
    required property var artworkUrls
    readonly property bool ready: paper.status === BorderImage.Ready
                                  && author.status === Image.Ready
                                  && dragon.status === Image.Ready
                                  && wordmark.status === Image.Ready
                                  && publisher.status === Image.Ready
    readonly property real edgeInset: Math.min(34, width * 0.045)
    readonly property real textSpace: Math.max(0, width - 2 * edgeInset - dragon.width - publisher.width)
    readonly property real authorSpace: textSpace / 2.24

    Accessible.ignored: true

    BorderImage {
        id: paper
        anchors.fill: parent
        source: art.artworkUrls["assets/universes/hall/westeros/paper.webp"] || ""
        asynchronous: true
        border { left: 12; right: 12; top: 10; bottom: 10 }
    }

    Image {
        id: author
        anchors.verticalCenter: parent.verticalCenter
        x: art.edgeInset + (art.authorSpace - width) / 2
        width: Math.min(art.authorSpace, wordmark.width * (art.compact ? 0.52 : 0.47))
        height: width * 305 / 773
        source: art.artworkUrls["assets/universes/hall/westeros/author.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(230, 91)
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: dragon
        anchors.verticalCenter: parent.verticalCenter
        x: art.edgeInset + art.authorSpace
        width: Math.min(art.compact ? 42 : 46, art.width * 0.135, art.height * 371 / 422)
        height: width * 422 / 371
        source: art.artworkUrls["assets/universes/hall/westeros/dragon.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(116, 132)
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: wordmark
        anchors.verticalCenter: parent.verticalCenter
        x: dragon.x + dragon.width + (art.textSpace - art.authorSpace - width) / 2
        width: Math.min(art.compact ? 171 : 213, (art.textSpace - art.authorSpace) * 0.93)
        height: width * 152 / 842
        source: art.artworkUrls["assets/universes/hall/westeros/wordmark.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(450, 81)
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: publisher
        anchors.verticalCenter: parent.verticalCenter
        x: art.width - art.edgeInset - width
        width: Math.min(art.compact ? 24 : 31, art.width * 0.052)
        height: width * 102 / 163
        source: art.artworkUrls["assets/universes/hall/westeros/publisher.png"] || ""
        asynchronous: true
        sourceSize: Qt.size(78, 49)
        fillMode: Image.PreserveAspectFit
    }
}
