pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property string textFamily
    required property var entries
    property bool available: true
    property bool reducedMotion: false
    property Component firstTile: null
    property bool recordingStyle: firstTile !== null
    property string dividerTitle: ""
    property int dividerAfter: 8
    property string selectedId: ""
    property bool deferArtwork: false
    property real viewportTop: 0
    property real viewportHeight: 0
    property int mountedSlots: 0
    signal itemRequested(var entry)

    // wider walls take more covers per row at about the same size, not bigger covers
    readonly property int columns: width <= 590 ? 2 : Math.max(4, Math.floor(width / 250))
    readonly property real gap: Math.min(7, Math.max(4, width * 0.0056))
    readonly property real side: Math.min(12, Math.max(8, width * 0.0093))
    readonly property real rail: Math.min(14, Math.max(9, width * 0.0105))
    readonly property real railGap: rail - Math.min(6, Math.max(4, width * 0.0045))
    readonly property real tile: Math.max(0, (width - 2 * side - (columns - 1) * gap) / columns)
    readonly property int slots: entries.length + (firstTile ? 1 : 0)
    // a divider always opens a fresh row, so the second group never shares a row with the first
    readonly property bool divided: dividerTitle.length > 0 && slots > dividerAfter
    readonly property int dividerRow: divided ? Math.ceil(dividerAfter / columns) : Math.ceil(slots / columns) + 1
    readonly property int rows: divided ? dividerRow + Math.ceil((slots - dividerAfter) / columns)
                                        : Math.ceil(slots / columns)
    readonly property int dividerHeight: divided ? 30 : 0
    height: railGap + rows * (tile + railGap) + dividerHeight

    readonly property bool presentationRowReady: {
        if (slots === 0) return true
        const rowStride = Math.max(1, tile + railGap)
        const dividerOffset = divided && viewportTop >= rowTop(dividerRow) ? dividerHeight : 0
        const row = Math.max(0, Math.min(rows - 1, Math.floor((viewportTop - dividerOffset) / rowStride)))
        const start = row < dividerRow ? row * columns : dividerAfter + (row - dividerRow) * columns
        const limit = divided && row < dividerRow ? dividerAfter : slots
        const end = Math.min(start + columns, limit)
        if (mountedSlots < end) return false
        for (let index = start; index < end; ++index)
            if (!works.itemAt(index)?.artworkSettled) return false
        return true
    }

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
        id: works
        model: root.slots
        onItemAdded: root.mountedSlots++
        onItemRemoved: root.mountedSlots--
        delegate: Item {
            id: slot
            required property int index
            readonly property bool voice: root.firstTile !== null && index === 0
            readonly property var entry: voice ? null : root.entries[index - (root.firstTile ? 1 : 0)]
            width: root.tile
            height: width
            readonly property int place: root.divided && index >= root.dividerAfter
                ? root.dividerRow * root.columns + index - root.dividerAfter : index
            x: root.side + (place % root.columns) * (width + root.gap)
            y: root.rowTop(Math.floor(place / root.columns))
            z: work.highlighted ? 2 : 1
            readonly property bool nearViewport: root.deferArtwork && root.viewportHeight > 0
                && y + height + root.tile > root.viewportTop
                && y - root.tile < root.viewportTop + root.viewportHeight
            property bool artworkRequested: false
            onNearViewportChanged: if (nearViewport) artworkRequested = true
            Component.onCompleted: if (nearViewport) artworkRequested = true
            readonly property bool artworkSettled: slot.voice ? voiceTile.status === Loader.Ready
                && voiceTile.item.artworkSettled !== false
                : (!root.deferArtwork || artworkRequested) && work.artworkSettled

            Loader {
                id: voiceTile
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
                artwork: slot.entry && (!root.deferArtwork || slot.artworkRequested)
                    ? (slot.entry.shelfCover || slot.entry.cover || "") : ""
                decodeAsynchronously: root.deferArtwork
                treatment: root.recordingStyle ? "recording" : "album"
                available: root.available
                selected: root.selectedId.length > 0 && slot.entry?.id === root.selectedId
                reducedMotion: root.reducedMotion
                onTriggered: if (slot.entry) root.itemRequested(slot.entry)
            }
            Rectangle {
                objectName: slot.entry?.partLabel ? "wizardingPartLabel_" + slot.entry.id : ""
                visible: !slot.voice && !!slot.entry?.partLabel
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 6
                anchors.bottomMargin: root.rail
                height: partText.implicitHeight + 8
                radius: 4
                color: "#ec1a1514"
                Text {
                    id: partText
                    anchors.centerIn: parent
                    width: parent.width - 10
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: slot.entry?.partLabel || ""
                    color: "#f5ead6"
                    font.family: root.textFamily
                    font.pixelSize: 12
                }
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
                width: root.width - 32
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 11
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                text: root.dividerTitle
                color: "#f0e4d8"
                font.family: root.textFamily
                font.pixelSize: 19
            }
        }
    }
}
