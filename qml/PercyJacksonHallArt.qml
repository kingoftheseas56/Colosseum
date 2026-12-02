pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "percyJacksonHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: binding.status === Image.Ready && trident.status === Image.Ready
        && author.status === Image.Ready && title.status === Image.Ready && publisher.status === Image.Ready
        && leftRule.status === Image.Ready && rightRule.status === Image.Ready

    component Print: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/percy-jackson/" + piece + ".webp"] || ""
        anchors.verticalCenter: parent.verticalCenter
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }

    Print {
        id: binding
        piece: "binding"
        width: art.width
        height: art.height
        fillMode: Image.Stretch
    }
    Print {
        id: trident
        piece: "trident"
        x: art.width * 0.024
        width: art.width * (art.compact ? 0.074 : 0.10)
        height: art.height * 0.70
    }
    Print {
        id: author
        piece: "riordan"
        x: art.width * (art.compact ? 0.112 : 0.145)
        width: art.width * (art.compact ? 0.169 : 0.19)
        height: art.height * 0.24
    }
    Print {
        id: leftRule
        piece: "divider"
        x: art.width * (art.compact ? 0.293 : 0.358)
        width: art.compact ? 2 : 4
        height: art.height * (art.compact ? 0.47 : 0.64)
        fillMode: Image.Stretch
    }
    Print {
        id: title
        piece: "wordmark"
        x: art.width * (art.compact ? 0.311 : 0.379)
        width: art.width * (art.compact ? 0.495 : 0.437)
        height: art.height * 0.75
    }
    Print {
        id: rightRule
        piece: "divider"
        x: art.width * (art.compact ? 0.819 : 0.837)
        width: leftRule.width
        height: leftRule.height
        fillMode: Image.Stretch
    }
    Print {
        id: publisher
        piece: "hyperion"
        x: art.width * (art.compact ? 0.833 : 0.856)
        width: art.width * (art.compact ? 0.143 : 0.12)
        height: art.height * 0.50
    }
}
