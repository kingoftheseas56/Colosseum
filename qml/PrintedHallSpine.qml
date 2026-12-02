import QtQuick

Rectangle {
    id: art

    required property bool compact
    required property var artworkUrls
    required property string assetKey
    required property int sourcePixelWidth
    readonly property bool ready: spine.status === Image.Ready

    Accessible.ignored: true
    radius: 5

    Image {
        id: spine
        objectName: "printedSpineImage"
        anchors.fill: parent
        source: art.artworkUrls[art.assetKey] || ""
        sourceSize.width: art.sourcePixelWidth
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        mipmap: true
    }
}