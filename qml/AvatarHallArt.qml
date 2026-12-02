import QtQuick

Item {
    id: art
    objectName: "avatarHallArt"
    required property bool compact
    required property var artworkUrls
    readonly property bool ready: caseSpine.status === BorderImage.Ready && nickelodeon.status === Image.Ready
                                  && wordmark.status === Image.Ready && emblems.status === Image.Ready
    readonly property real edgeInset: Math.min(32, width * 0.06)
    Accessible.ignored: true

    BorderImage {
        id: caseSpine
        anchors.fill: parent
        source: (art.compact ? art.artworkUrls["assets/universes/hall/avatar/case-compact.webp"]
                             : art.artworkUrls["assets/universes/hall/avatar/case.webp"]) || ""
        asynchronous: true
        border { left: 18; right: 18; top: 4; bottom: 6 }
    }

    Image {
        id: nickelodeon
        x: art.edgeInset
        y: wordmark.y + (wordmark.height - height) / 2
        width: art.compact ? 53 : 86
        height: width * 50 / 188
        source: art.artworkUrls["assets/universes/hall/avatar/nickelodeon.webp"] || ""
        asynchronous: true
        sourceSize: Qt.size(188, 50)
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: wordmark
        anchors.horizontalCenter: parent.horizontalCenter
        y: art.compact ? 2 : (art.height - height) / 2
        width: art.compact ? 109 : 166
        height: width * 108 / 384
        source: art.artworkUrls["assets/universes/hall/avatar/wordmark.webp"] || ""
        asynchronous: true
        sourceSize: Qt.size(384, 108)
        fillMode: Image.PreserveAspectFit
    }

    Image {
        id: emblems
        x: art.compact ? (art.width - width) / 2 : art.width - art.edgeInset - width
        y: art.compact ? art.height - height - 3 : (art.height - height) / 2
        width: art.compact ? Math.min(150, art.width * 0.63) : Math.min(225, art.width * 0.28)
        height: width * 128 / 696
        source: art.artworkUrls["assets/universes/hall/avatar/elements-and-lotus.webp"] || ""
        asynchronous: true
        sourceSize: Qt.size(696, 128)
        fillMode: Image.PreserveAspectFit
    }
}
