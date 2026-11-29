pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var pictures
    required property real viewportWidth
    signal pictureRequested(int index)

    readonly property int columns: Math.max(1, Math.min(pictures.length, viewportWidth <= 1050 ? 2 : 4))
    readonly property real gap: Math.min(21, Math.max(10, viewportWidth * 0.016))
    readonly property real tileWidth: (width - (columns - 1) * gap) / columns
    implicitHeight: gallery.implicitHeight

    Grid {
        id: gallery
        width: parent.width
        columns: root.columns
        spacing: root.gap
        Repeater {
            model: root.pictures
            delegate: WizardingArtwork {
                id: photo
                required property var modelData
                required property int index
                objectName: "wizardingGallery_" + index
                width: root.tileWidth
                height: width * 9 / 16
                artworkDecodeWidth: Math.min(1920, Math.max(720, width * Screen.devicePixelRatio))
                title: modelData.title
                artwork: modelData.cover
                onTriggered: root.pictureRequested(photo.index)
            }
        }
    }
}
