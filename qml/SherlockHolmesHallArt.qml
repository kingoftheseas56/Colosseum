pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "sherlockHolmesHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: leather.status === Image.Ready && glass.status === Image.Ready
        && hat.status === Image.Ready && pipe.status === Image.Ready

    component Stamp: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/sherlock-holmes/" + piece + ".webp"] || ""
        anchors.verticalCenter: parent.verticalCenter
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }
    Stamp {
        id: leather
        piece: "leather"
        width: art.width
        height: art.height
        fillMode: Image.Stretch
    }
    component Rules: Item {
        width: 4
        height: art.height * 0.66
        anchors.verticalCenter: parent.verticalCenter
        Rectangle { width: 1; height: parent.height; color: "#b8894b" }
        Rectangle { x: 3; width: 1; height: parent.height; color: "#876130" }
    }
    Rules { x: art.width * (art.compact ? 0.113 : 0.143) }
    Rules { x: art.width * (art.compact ? 0.764 : 0.794) }
    Stamp {
        id: glass
        piece: "glass"
        x: art.width * 0.031
        width: art.width * (art.compact ? 0.082 : 0.11)
        height: art.height * 0.52
    }
    Text {
        id: title
        x: art.width * (art.compact ? 0.124 : 0.15)
        width: art.width * (art.compact ? 0.637 : 0.47)
        height: art.height * (art.compact ? 0.48 : 0.7)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: art.compact ? -art.height * 0.1 : 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: "SHERLOCK HOLMES"
        color: "#edc184"
        font.family: "Georgia"
        font.pixelSize: 38
        fontSizeMode: Text.Fit
        minimumPixelSize: 8
    }
    Text {
        x: art.compact ? title.x : art.width * 0.63
        width: art.compact ? title.width : art.width * 0.16
        height: art.height * 0.27
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: art.compact ? art.height * 0.21 : 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: "A. CONAN DOYLE"
        color: "#dbb57c"
        font.family: "Georgia"
        font.pixelSize: 16
        fontSizeMode: Text.Fit
        minimumPixelSize: 7
    }
    Stamp {
        id: hat
        piece: "hat"
        x: art.width * (art.compact ? 0.777 : 0.805)
        width: art.width * 0.087
        height: art.height * 0.50
    }
    Stamp {
        id: pipe
        piece: "pipe"
        x: art.width * (art.compact ? 0.886 : 0.899)
        width: art.width * 0.079
        height: art.height * 0.48
    }
}
