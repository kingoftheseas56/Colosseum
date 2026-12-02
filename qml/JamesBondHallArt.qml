pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "jamesBondHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    clip: true
    readonly property bool ready: shell.status === Image.Ready && badge.status === Image.Ready
        && spiral.status === Image.Ready

    component Print: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/james-bond/" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }
    Print {
        id: shell
        piece: "case"
        anchors.fill: parent
        fillMode: Image.Stretch
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#a05c5b59" }
            GradientStop { position: 0.045; color: "#b0100f0e" }
            GradientStop { position: 0.18; color: "#30272828" }
            GradientStop { position: 0.71; color: "#4d08080a" }
            GradientStop { position: 0.96; color: "#b00a0a0b" }
            GradientStop { position: 1; color: "#806c6761" }
        }
    }
    Print {
        id: badge
        piece: "007"
        x: art.width * (art.compact ? 0.038 : 0.045)
        width: Math.min(art.width * (art.compact ? 0.17 : 0.15), art.height * 1.82)
        height: art.height * 0.6
        anchors.verticalCenter: parent.verticalCenter
    }
    Print {
        id: spiral
        piece: "spiral"
        anchors.right: parent.right
        anchors.rightMargin: art.width * (art.compact ? 0.022 : 0.045)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(art.width * 0.20, art.height * 2.32)
        height: width * 408 / 336
        fillMode: Image.Stretch
    }
    Text {
        anchors.centerIn: parent
        width: art.width * (art.compact ? 0.54 : 0.55)
        height: art.height * 0.72
        text: "JAMES BOND"
        color: "#d3d3cf"
        font.family: "Arial"
        font.weight: Font.DemiBold
        font.pixelSize: art.height * (art.compact ? 0.43 : 0.56)
        font.letterSpacing: art.compact ? 1.2 : 3.8
        fontSizeMode: Text.Fit
        minimumPixelSize: 9
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        Accessible.ignored: true
    }
}
