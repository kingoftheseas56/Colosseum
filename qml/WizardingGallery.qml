pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property string textFamily
    required property var pictures
    required property real viewportWidth
    signal pictureRequested(int index)

    readonly property int columns: viewportWidth <= 1050 ? 2 : 4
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
            delegate: Column {
                id: tile
                required property var modelData
                required property int index
                width: root.tileWidth
                spacing: 9

                WizardingArtwork {
                    id: photo
                    objectName: "wizardingGallery_" + tile.index
                    width: parent.width
                    height: width * 9 / 16
                    title: tile.modelData.title
                    artwork: tile.modelData.cover
                    onTriggered: root.pictureRequested(tile.index)
                    Rectangle {
                        anchors.fill: parent
                        visible: photo.highlighted
                        color: "#56000000"
                        Text {
                            anchors.centerIn: parent
                            text: "Metahub"
                            color: "#f7f7f5"
                            font.family: root.textFamily
                            font.pixelSize: 16
                        }
                    }
                }
                Text {
                    width: parent.width
                    text: tile.modelData.title
                    wrapMode: Text.WordWrap
                    color: "#f7f7f5"
                    font.family: root.textFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
