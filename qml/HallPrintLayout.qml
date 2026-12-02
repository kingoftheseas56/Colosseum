pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    required property bool compact
    required property var artworkUrls
    required property string franchise
    required property var marks
    readonly property bool ready: field.status === Image.Ready
        && printHost.children.length === marks.length + 1
        && Array.prototype.every.call(printHost.children, item => item === stamps || item.status === Image.Ready)
    Accessible.ignored: true
    clip: true

    function pieceUrl(piece: string): string {
        return artworkUrls["assets/universes/hall/" + franchise + "/" + piece + ".webp"] || ""
    }
    Image {
        id: field
        objectName: "hallSpineField"
        anchors.fill: parent
        source: art.pieceUrl(art.compact ? "field-compact" : "field")
        fillMode: Image.Stretch
        asynchronous: true
        mipmap: true
    }
    Item {
        id: printHost
        anchors.fill: parent
        z: 2
        Repeater {
            id: stamps
            model: art.marks
            delegate: Image {
                required property var modelData
                readonly property real center: art.compact && modelData.narrowCenter !== undefined
                    ? modelData.narrowCenter : modelData.center
                readonly property real span: art.compact && modelData.narrowSpan !== undefined
                    ? modelData.narrowSpan : modelData.span
                objectName: "hallPrint-" + modelData.piece
                x: art.width * center - width / 2
                width: art.width * span
                height: art.height * modelData.height
                anchors.verticalCenter: parent.verticalCenter
                source: art.pieceUrl(modelData.piece)
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: modelData.right ? Image.AlignRight : Image.AlignHCenter
                asynchronous: true
                mipmap: true
            }
        }
    }
}
