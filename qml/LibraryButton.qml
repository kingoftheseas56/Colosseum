import QtQuick
import "collections" as CollectionsUi

// + Library — the Collection arc's one button. Ghost recipe (translucent white,
// theme.edge border); flips to a gold check when saved. `entry` is the world's
// reopen snapshot: { id, type, title, cover, payload } — type ALWAYS rides
// (universe-tile law). Naming Collection.revision keeps `saved` live.
Rectangle {
    id: lib
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(lib.Window.window && lib.Window.window.androidHost === true)
    }
    property bool quiet: false
    property string world: ""
    property var entry: null
    property string twinId: ""      // the same title saved under another id: shows as saved, and goes with it
    signal removeRequested(var entry)
    readonly property bool saved: (Collection.revision,
        entry && entry.id ? Collection.has(world, String(entry.id)) || twinId !== "" && Collection.has(world, twinId) : false)

    function toggleLibrary() {
        if (!lib.entry || !lib.entry.id) return
        if (lib.saved && lib.world === "theatre") lib.removeRequested(lib.entry)
        else if (lib.saved) {
            for (const id of [String(lib.entry.id), lib.twinId])
                if (id && Collection.has(lib.world, id)) Collection.remove(lib.world, id)
        }
        else Collection.add(lib.world, lib.entry)
    }

    width: libRow.implicitWidth + 36
    height: 42
    radius: 11
    color: input.interactionActive ? Qt.rgba(1, 1, 1, 0.10) : quiet ? "transparent" : Qt.rgba(1, 1, 1, 0.05)
    border.width: quiet ? 0 : 1
    border.color: theme.edge

    // Theme is not a singleton in this codebase — every reusable component instantiates
    // its own (a parent's `theme` id doesn't cross into a separately-loaded component file).
    Theme { id: theme }

    Row {
        id: libRow
        anchors.centerIn: parent
        spacing: 8
        CollectionsUi.CollectionIcon {
            visible: lib.quiet
            anchors.verticalCenter: parent.verticalCenter
            name: lib.saved ? "check" : "plus"
            strokeColor: lib.saved ? theme.gold : theme.ink
        }
        Text {
            visible: !lib.quiet
            text: lib.saved ? "✓" : "+"
            color: lib.saved ? theme.gold : theme.ink
            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: lib.saved ? "In Library" : "Library"
            color: theme.ink
            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    KeyboardAction {
        id: input
        anchors.fill: parent
        anchors.leftMargin: -touchMetrics.targetInset(parent.width)
        anchors.rightMargin: -touchMetrics.targetInset(parent.width)
        anchors.topMargin: -touchMetrics.targetInset(parent.height)
        anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
        focusEnabled: lib.visible && lib.enabled && !!(lib.entry && lib.entry.id)
        accessibleName: lib.saved ? "Remove from Library" : "Add to Library"
        focusRadius: lib.radius
        onTriggered: lib.toggleLibrary()
    }
}
