// A cover blurred into colour behind a volume's lane. The texture is tiny and scaled after the
// blur, so a wide lane never allocates a full-size effect target. Bars that share one wash each
// show their own slice of it: spanHeight is the whole wash, spanOffset where this bar starts.
import QtQuick
import QtQuick.Effects

Item {
    id: wash
    property url cover
    property size coverSize: Qt.size(206, 309)  // match a sharp cover on screen to share its download
    property real spanHeight: height
    property real spanOffset: 0
    readonly property bool softwareRendering: wash.GraphicsInfo.api === GraphicsInfo.Software
    clip: true

    Image {
        id: art
        y: -wash.spanOffset
        source: wash.cover
        sourceSize: wash.softwareRendering ? Qt.size(12, 16) : wash.coverSize
        asynchronous: true
        width: 128; height: 48
        fillMode: Image.Stretch
        visible: wash.softwareRendering
        transform: Scale { xScale: wash.width / 128; yScale: wash.spanHeight / 48 }
    }
    MultiEffect {
        y: -wash.spanOffset
        source: art
        width: 128; height: 48
        visible: !wash.softwareRendering && art.status === Image.Ready
        blurEnabled: true
        blur: 1
        blurMax: 24
        saturation: -0.10
        autoPaddingEnabled: false
        transform: Scale { xScale: wash.width / 128; yScale: wash.spanHeight / 48 }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#700b090c" }
            GradientStop { position: 0.32; color: "#d10d0b0e" }
            GradientStop { position: 1; color: "#aa100d10" }
        }
    }
}
