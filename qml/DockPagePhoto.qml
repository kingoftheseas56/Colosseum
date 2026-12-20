// A page photographed by grabToImage, drawn with rounded corners. It is already the right size, so it
// skips RoundedPosterImage's decode step (Qt refuses one for grabbed images and warns each time).
// A film's frame comes from the player as a file instead, and keeps its black bars.
import QtQuick

Item {
    id: photo
    property url source
    property real radius: 8
    readonly property bool ready: picture.status === Image.Ready
    readonly property bool frame: String(source).startsWith("file:")
    readonly property real pictureAspect: Math.max(1, picture.implicitWidth) / Math.max(1, picture.implicitHeight)
    readonly property real fitted: frame ? Math.min(1, width / Math.max(1, height) / pictureAspect) : 1

    Rectangle {
        anchors.fill: parent
        visible: photo.frame && photo.ready
        radius: photo.radius
        color: "black"
    }

    Image {
        id: picture
        anchors.fill: parent
        visible: photo.GraphicsInfo.api === GraphicsInfo.Software
        source: photo.source
        sourceSize: photo.frame ? Qt.size(960, 0) : undefined
        fillMode: photo.frame ? Image.PreserveAspectFit : Image.PreserveAspectCrop
        asynchronous: false
        cache: false
        mipmap: true
    }
    ShaderEffect {
        anchors.centerIn: parent
        width: photo.frame ? Math.min(parent.width, parent.height * photo.pictureAspect) : parent.width
        height: parent.height * photo.fitted
        visible: photo.ready && !picture.visible
        readonly property real textureAspect: photo.pictureAspect
        readonly property real itemAspect: Math.max(1, width) / Math.max(1, height)
        property var source: picture
        property size itemSize: Qt.size(width, height)
        property real radius: photo.fitted > 0.98 ? photo.radius : 0
        property real artMix: 1
        property point uvScale: textureAspect > itemAspect ? Qt.point(itemAspect / textureAspect, 1)
                                                           : Qt.point(1, textureAspect / itemAspect)
        property point uvOffset: Qt.point((1 - uvScale.x) / 2, (1 - uvScale.y) / 2)
        fragmentShader: "shaders/roundedposter.frag.qsb"
    }
}
