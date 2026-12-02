pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "narutoHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: binding.status === Image.Ready && jump.status === Image.Ready
        && title.status === Image.Ready && leaf.status === Image.Ready && author.status === Image.Ready
        && portrait.status === Image.Ready && viz.status === Image.Ready

    component Print: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/naruto/" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        anchors.verticalCenter: parent.verticalCenter
    }

    Print {
        id: binding
        piece: "binding"
        width: art.width
        height: art.height
        fillMode: Image.Stretch
    }
    Print {
        id: jump
        piece: "jump"
        x: art.width * 0.022
        width: art.width * 0.055
        height: art.height * 0.55
    }
    Print {
        id: title
        piece: "wordmark"
        x: art.width * 0.087
        width: art.width * (art.compact ? 0.38 : 0.30)
        height: art.height * (art.compact ? 0.54 : 0.83)
        anchors.verticalCenterOffset: art.compact ? -art.height * 0.18 : 0
    }
    Print {
        id: leaf
        piece: "leaf"
        x: art.width * (art.compact ? 0.47 : 0.39)
        width: art.width * (art.compact ? 0.066 : 0.075)
        height: art.height * 0.56
    }
    Print {
        id: author
        piece: "author"
        x: art.compact ? title.x : art.width * 0.48
        width: art.compact ? title.width : art.width * 0.162
        height: art.height * (art.compact ? 0.35 : 0.53)
        anchors.verticalCenterOffset: art.compact ? art.height * 0.24 : 0
    }
    Print {
        id: portrait
        piece: "naruto"
        x: art.width * (art.compact ? 0.55 : 0.655)
        width: art.width * (art.compact ? 0.36 : 0.258)
        height: art.height * 0.91
        fillMode: art.compact ? Image.PreserveAspectCrop : Image.PreserveAspectFit
    }
    Print {
        id: viz
        piece: "viz"
        x: art.width * 0.924
        width: art.width * 0.058
        height: art.height * 0.47
    }
}
