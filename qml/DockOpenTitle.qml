// One open title on the dock: its cover at the main icons' size, and its name beside it.
import QtQuick
import QtQuick.Effects
import "TabIcons.js" as TabIcons

Item {
    id: tile
    property var record: ({})
    property var info: ({})
    property bool compact: false          // cover only: phones, and beside the Vinyl player
    property bool current: false
    property bool playing: false
    property bool landing: false          // its page is still flying here
    property bool touchHost: false
    readonly property Item artItem: art
    readonly property bool hovered: input.hovered
    readonly property real naturalWidth: compact ? 48
        : Math.min(200, 48 + Math.ceil(label.implicitWidth) + 16 + (playing ? 20 : 0))
    signal opened()
    signal closed()
    signal held()

    height: 48
    Accessible.role: Accessible.Button
    Accessible.name: input.accessibleName

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        radius: 24
        color: input.interactionActive || tile.current ? Qt.rgba(1, 1, 1, 0.15) : Qt.rgba(1, 1, 1, 0.055)
        Behavior on color { ColorAnimation { duration: 140 } }
    }

    Item {
        id: art
        x: 9; y: 9
        width: 30; height: 30
        opacity: tile.landing ? 0 : 1
        readonly property var colors: TabIcons.worldTileColors(tile.info.world, theme)

        AppTile {
            anchors.fill: parent
            visible: !cover.ready
            face: art.colors[0]
            deep: art.colors[1]
            iconSource: tile.info.icon ? "" : TabIcons.worldSource(tile.info.world)
            lit: true
        }
        Image {
            anchors.fill: parent
            anchors.margins: 4
            visible: !cover.ready && !!tile.info.icon
            source: tile.info.icon || ""
            fillMode: Image.PreserveAspectFit
        }
        RoundedPosterImage {
            id: cover
            objectName: "dockTitleCover"
            anchors.fill: parent
            visible: ready
            radius: 8
            sources: tile.info.cover ? [tile.info.cover] : []
        }
        // The same book can be open to read, read along and listen: the badge tells them apart.
        // So can the same comic, read or played: Cinematic Reading wears its own, a size up to stay legible.
        AppTile {
            objectName: "dockTitleMode"
            visible: !!tile.info.mode || !!tile.info.cinematic
            x: tile.info.cinematic ? 17 : 19; y: x
            width: tile.info.cinematic ? 19 : 15; height: width
            radius: tile.info.cinematic ? 6 : 5
            iconScale: tile.info.cinematic ? 0.76 : 0.74
            readonly property var colors: tile.info.cinematic ? ["#f9b51e", "#b87a10"]
                : TabIcons.worldTileColors("biblio", theme)
            face: colors[0]
            deep: colors[1]
            lit: true
            iconSource: tile.info.cinematic ? Qt.resolvedUrl("../assets/icons/cinematic-dock.svg")
                : tile.info.mode === "audiobook" ? Qt.resolvedUrl("../assets/icons/tabs/audiobooks.svg")
                : tile.info.mode === "readAlong" ? Qt.resolvedUrl("../assets/icons/read-along.svg") : ""
        }
    }

    Item {
        id: nameBox
        x: 48
        width: Math.max(0, tile.width - x - 16 - (tile.playing ? 20 : 0))
        height: parent.height
        visible: !tile.compact && width > 12
        clip: true
        readonly property bool cut: label.implicitWidth > width + 0.5
        layer.enabled: cut
        layer.effect: MultiEffect { maskEnabled: true; maskSource: fadeMask }
        Text {
            id: label
            objectName: "dockTitleName"
            anchors.verticalCenter: parent.verticalCenter
            text: tile.info.name || ""
            textFormat: Text.PlainText
            color: "#f7f7f5"
            font.family: theme.ui
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }
    Rectangle {
        id: fadeMask
        x: nameBox.x
        width: nameBox.width
        height: nameBox.height
        visible: false
        layer.enabled: nameBox.cut
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "white" }
            GradientStop { position: Math.max(0, 1 - 18 / Math.max(18, nameBox.width)); color: "white" }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Row {   // sounding now
        objectName: "dockTitlePlaying"
        visible: tile.playing && !tile.compact
        anchors.right: parent.right
        anchors.rightMargin: 13
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        Repeater {
            model: [5, 11, 7]
            Rectangle {
                required property int modelData
                anchors.verticalCenter: parent.verticalCenter
                width: 2; height: modelData; radius: 1
                color: theme.gold
            }
        }
    }
    Rectangle {
        visible: tile.playing && tile.compact
        x: 35; y: 5
        width: 6; height: 6; radius: 3
        color: theme.gold
    }
    Rectangle {   // the dock's active-page underline
        visible: tile.current
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        width: 20; height: 3; radius: 2
        color: Qt.rgba(0.94, 0.77, 0.29, 0.95)
    }

    KeyboardAction {
        id: input
        anchors.fill: parent
        focusOnPointer: false
        focusRadius: 24
        accessibleName: tile.info.name || qsTr("Open session")
        accessibleDescription: qsTr("Enter opens it. Delete closes it.")
        longPressEnabled: tile.touchHost
        onLongPressed: tile.held()
        onTriggered: tile.opened()
        Keys.onDeletePressed: tile.closed()
    }
}
