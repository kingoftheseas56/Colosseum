import QtQuick
import QtQuick.Effects

Item {
    id: icon

    required property url source
    required property color ink

    Image {
        id: glyph
        objectName: "navigationPillIcon"
        anchors.fill: parent
        source: icon.source
        sourceSize.width: Math.round(width * 2)
        sourceSize.height: Math.round(height * 2)
        fillMode: Image.PreserveAspectFit
        visible: false
    }

    // Same white-SVG colorization as ComicReaderIcon and PlayerIcon.
    MultiEffect {
        anchors.fill: glyph
        source: glyph
        colorization: 1.0
        colorizationColor: icon.ink
    }
}
