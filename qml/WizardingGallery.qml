pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property var pictures
    signal pictureRequested(int index)

    readonly property int columns: width < 580 ? 2 : 4
    readonly property int gap: 10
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
                objectName: "wizardingGallery_" + photo.index
                width: root.tileWidth
                height: width * 0.5625
                title: photo.modelData.title
                artwork: photo.modelData.cover
                onTriggered: root.pictureRequested(photo.index)
            }
        }
    }
}
