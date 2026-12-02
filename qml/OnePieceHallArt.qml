pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "onePieceHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: binding.status === Image.Ready && logo.status === Image.Ready
        && subtitle.status === Image.Ready && luffy.status === Image.Ready
        && author.status === Image.Ready && jump.status === Image.Ready && viz.status === Image.Ready

    function urlFor(name: string): string {
        return artworkUrls["assets/universes/hall/one-piece/" + name + ".webp"] || ""
    }

    component Print: Image {
        required property string piece
        source: art.urlFor(piece)
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }

    Image {
        id: binding
        anchors.fill: parent
        source: art.urlFor("binding")
        asynchronous: true
    }
    Print {
        id: jump
        piece: "jump"
        x: art.width * 0.015
        width: art.width * (art.compact ? 0.062 : 0.055)
        height: art.height * 0.65
        anchors.verticalCenter: parent.verticalCenter
    }
    Print {
        id: logo
        piece: "wordmark"
        x: art.width * 0.08
        width: art.width * (art.compact ? 0.48 : 0.34)
        height: art.height * (art.compact ? 0.69 : 0.97)
        y: art.compact ? art.height * 0.02 : (art.height - height) / 2
    }
    Print {
        id: subtitle
        piece: "odyssey"
        x: art.compact ? logo.x : art.width * 0.42
        width: art.compact ? logo.width : art.width * 0.16
        height: art.height * (art.compact ? 0.25 : 0.50)
        y: art.compact ? art.height * 0.69 : (art.height - height) / 2
    }
    Print {
        id: author
        piece: "oda"
        x: art.width * (art.compact ? 0.565 : 0.59)
        width: art.width * (art.compact ? 0.093 : 0.105)
        height: art.height * 0.64
        anchors.verticalCenter: parent.verticalCenter
    }
    Print {
        id: luffy
        piece: "luffy"
        x: art.width * (art.compact ? 0.67 : 0.70)
        width: art.width * (art.compact ? 0.25 : 0.225)
        height: art.height * 0.94
        anchors.verticalCenter: parent.verticalCenter
    }
    Print {
        id: viz
        piece: "viz"
        x: art.width * 0.929
        width: art.width * 0.058
        height: art.height * 0.51
        anchors.verticalCenter: parent.verticalCenter
    }
}
