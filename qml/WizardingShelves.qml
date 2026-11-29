pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root

    required property var entries
    property int columns: width < 470 ? 3 : 4
    property string treatment: "flat"
    property bool available: true
    property bool reducedMotion: false
    property Component firstTile: null
    signal itemRequested(var entry)

    readonly property real cellGap: treatment === "book" ? 16 : 8
    readonly property real side: treatment === "book" ? 19 : 10
    readonly property real cellWidth: Math.max(20, (width - 2 * side - (columns - 1) * cellGap) / columns)
    readonly property real cellHeight: treatment === "book" ? cellWidth * 1.36 : cellWidth
    readonly property int slotCount: entries.length + (firstTile ? 1 : 0)
    readonly property int shelfCount: Math.ceil(slotCount / columns)

    spacing: 0

    Rectangle {
        width: root.width
        height: root.treatment === "book" ? 14 : 7
        radius: 2
        gradient: shelfFinish
    }

    Repeater {
        model: root.shelfCount
        delegate: Rectangle {
            id: shelf
            required property int index
            width: root.width
            height: root.cellHeight + 24
            gradient: Gradient {
                GradientStop { position: 0; color: "#21160f" }
                GradientStop { position: 0.2; color: "#503624" }
                GradientStop { position: 0.82; color: "#352519" }
                GradientStop { position: 1; color: "#281b12" }
            }

            Row {
                spacing: root.cellGap
                anchors.horizontalCenter: shelf.horizontalCenter
                anchors.bottom: board.top
                anchors.bottomMargin: 3

                Repeater {
                    model: Math.min(root.columns, root.slotCount - shelf.index * root.columns)
                    delegate: Item {
                        id: cell
                        required property int index
                        readonly property int slotIndex: shelf.index * root.columns + cell.index
                        readonly property bool isFirst: root.firstTile !== null && slotIndex === 0
                        readonly property var entry: isFirst ? null : root.entries[slotIndex - (root.firstTile ? 1 : 0)]
                        width: root.cellWidth
                        height: root.cellHeight

                        Loader {
                            anchors.fill: parent
                            active: cell.isFirst
                            sourceComponent: root.firstTile
                        }
                        WizardingArtwork {
                            anchors.fill: parent
                            visible: !cell.isFirst
                            objectName: cell.entry ? "wizardingWork_" + cell.entry.id : ""
                            title: cell.entry?.title || ""
                            artwork: cell.entry ? (cell.entry.shelfCover || cell.entry.cover) : ""
                            treatment: root.treatment
                            available: root.available
                            reducedMotion: root.reducedMotion
                            onTriggered: if (cell.entry) root.itemRequested(cell.entry)
                        }
                    }
                }
            }

            Rectangle {
                width: root.side - 2
                height: parent.height
                anchors.left: parent.left
                gradient: uprightFinish
            }
            Rectangle {
                width: root.side - 2
                height: parent.height
                anchors.right: parent.right
                gradient: uprightFinish
            }
            Rectangle {
                id: board
                width: parent.width
                height: root.treatment === "book" ? 13 : 9
                anchors.bottom: parent.bottom
                border.color: "#533d2c"
                gradient: shelfFinish
            }
        }
    }

    Gradient {
        id: shelfFinish
        GradientStop { position: 0; color: "#aa764a" }
        GradientStop { position: 0.14; color: "#805733" }
        GradientStop { position: 0.50; color: "#503626" }
        GradientStop { position: 1; color: "#332217" }
    }
    Gradient {
        id: uprightFinish
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "#332217" }
        GradientStop { position: 0.36; color: "#785233" }
        GradientStop { position: 1; color: "#4c3223" }
    }
}
