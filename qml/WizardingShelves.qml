pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property string textFamily
    required property var entries
    property bool available: true
    property bool reducedMotion: false
    property Component firstTile: null
    property string dividerTitle: ""
    property int dividerAfter: 8
    property string selectedId: ""
    signal itemRequested(var entry)

    readonly property int columns: width <= 590 ? 2 : 4
    readonly property real gap: Math.min(7, Math.max(4, width * 0.0056))
    readonly property real side: Math.min(12, Math.max(8, width * 0.0093))
    readonly property real rail: Math.min(14, Math.max(9, width * 0.0105))
    readonly property real railGap: rail - Math.min(6, Math.max(4, width * 0.0045))
    readonly property real tile: (width - 2 * side - (columns - 1) * gap) / columns
    readonly property int slots: entries.length + (firstTile ? 1 : 0)
    readonly property int rows: Math.ceil(slots / columns)
    readonly property int dividerRow: dividerTitle ? Math.ceil(dividerAfter / columns) : rows + 1
    readonly property int dividerHeight: dividerTitle ? 30 : 0
    height: railGap + rows * (tile + railGap) + dividerHeight

    function rowTop(row) {
        return railGap + row * (tile + railGap) + (row >= dividerRow ? dividerHeight : 0)
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        anchors.bottomMargin: -5
        anchors.leftMargin: 2
        anchors.rightMargin: -4
        color: "#65000000"
        radius: 4
    }
    Rectangle {
        anchors.fill: parent
        radius: 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#45372e" }
            GradientStop { position: 0.01; color: "#342823" }
            GradientStop { position: 0.02; color: "#211915" }
            GradientStop { position: 0.985; color: "#171216" }
            GradientStop { position: 1; color: "#302520" }
        }
    }

    Repeater {
        model: root.slots
        delegate: Item {
            id: slot
            required property int index
            readonly property bool voice: root.firstTile !== null && index === 0
            readonly property var entry: voice ? null : root.entries[index - (root.firstTile ? 1 : 0)]
            width: root.tile
            height: width
            x: root.side + (index % root.columns) * (width + root.gap)
            y: root.rowTop(Math.floor(index / root.columns))
            z: work.highlighted ? 2 : 1

            Loader {
                anchors.fill: parent
                active: slot.voice
                sourceComponent: root.firstTile
            }
            WizardingArtwork {
                id: work
                anchors.fill: parent
                visible: !slot.voice
                objectName: slot.entry ? "wizardingWork_" + slot.entry.id : ""
                title: slot.entry?.title || ""
                artwork: slot.entry ? (slot.entry.shelfCover || slot.entry.cover) : ""
                treatment: root.firstTile ? "recording" : "album"
                available: root.available
                selected: root.selectedId.length > 0 && slot.entry?.id === root.selectedId
                reducedMotion: root.reducedMotion
                onTriggered: if (slot.entry) root.itemRequested(slot.entry)
            }
        }
    }

    Repeater {
        model: root.rows + 1
        delegate: Rectangle {
            required property int index
            z: 3
            width: root.width
            height: root.rail + (index === root.dividerRow ? root.dividerHeight : 0)
            y: index === 0 ? 0 : root.rowTop(index) - height
            radius: index === 0 || index === root.rows ? 2 : 0
            gradient: Gradient {
                GradientStop { position: 0; color: "#635043" }
                GradientStop { position: 0.12; color: "#4b3b33" }
                GradientStop { position: 0.35; color: "#352923" }
                GradientStop { position: 0.6; color: "#3b2c25" }
                GradientStop { position: 1; color: "#1a1514" }
            }
            Text {
                visible: parent.index === root.dividerRow
                x: 16
                anchors.verticalCenter: parent.verticalCenter
                text: root.dividerTitle
                color: "#f0e4d8"
                font.family: root.textFamily
                font.pixelSize: 19
            }
        }
    }
}
