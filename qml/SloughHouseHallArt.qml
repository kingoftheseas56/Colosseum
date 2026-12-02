pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "sloughHouseHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: binding.status === Image.Ready && author.status === Image.Ready
        && title.status === Image.Ready && imprint.status === Image.Ready

    component Print: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/slough-house/" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }

    Print {
        id: binding
        piece: "binding"
        anchors.fill: parent
        fillMode: Image.Stretch
    }
    Print {
        id: author
        piece: "author"
        x: art.width * (art.compact ? 0.05 : 0.06)
        width: art.width * (art.compact ? 0.53 : 0.31)
        height: art.height * (art.compact ? 0.23 : 0.50)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: art.compact ? -art.height * 0.24 : 0
        horizontalAlignment: art.compact ? Image.AlignLeft : Image.AlignHCenter
    }
    Print {
        id: title
        piece: "title"
        x: art.width * (art.compact ? 0.05 : 0.39)
        width: art.width * (art.compact ? 0.70 : 0.45)
        height: art.height * (art.compact ? 0.48 : 0.79)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: art.compact ? art.height * 0.13 : 0
        horizontalAlignment: art.compact ? Image.AlignLeft : Image.AlignHCenter
    }
    Print {
        id: imprint
        piece: "imprint"
        x: art.width * (art.compact ? 0.77 : 0.87)
        width: art.width * (art.compact ? 0.18 : 0.095)
        height: art.height * 0.68
        anchors.verticalCenter: parent.verticalCenter
    }
}
