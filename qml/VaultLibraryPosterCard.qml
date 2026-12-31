import QtQuick
import QtQuick.Controls
import "VaultLibraryData.js" as VaultData

// Compose the catalogue's title/activation grammar with Vault-owned state and cover treatment.
FocusScope {
    id: card
    property var titleScans: ({})
    readonly property string scanLabel: VaultData.scanLabel(row, titleScans)
    property var row: ({})
    property bool keyboardFocused: activeFocus
    property bool hideAllowed: true
    readonly property bool requireArtwork: !!row.shelfArtworkSize
    visible: scanLabel.length > 0 || !requireArtwork || artwork.ready
    property bool dimmed: row.dimmed === true || row.offline === true
    readonly property bool reading: row.kind === "book" || row.kind === "comic"
    readonly property real progress: Math.max(0, Math.min(1, Number(row.progressFraction || 0)))
    signal activated(var row)
    signal hideRequested(var row)
    // Which title this delegate shows: its key, so a refreshed row still matches, else the row
    // object itself. Display titles are not identity.
    readonly property var _identity: row.seriesKey || row.id || row.fileId || row
    property var _menuIdentity: null
    // A recycled delegate must not leave a menu open over another title.
    on_IdentityChanged: if (card._identity !== card._menuIdentity) menu.close()
    width: theme.vaultPosterWidth
    implicitHeight: width * 1.5 + 64
    height: implicitHeight
    opacity: dimmed ? 0.48 : 1
    Theme { id: theme }
    CataloguePosterCard {
        id: catalogue
        anchors.fill: parent
        item: card.row
        visualProfile: "classic"
        artworkEnabled: !card.requireArtwork
        showRating: VaultData.imdbRating(card.row) > 0
        keyboardFocused: card.keyboardFocused
        onActivated: card.activated(card.row)
    }
    Item {
        width: parent.width; height: width * 1.5
        y: hover.hovered || card.keyboardFocused ? -4 : 0
        scale: action.pressed ? 0.98 : 1
        Behavior on y { NumberAnimation { duration: theme.vaultMotionDuration; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: theme.vaultMotionDuration; easing.type: Easing.OutCubic } }
        VaultArt {
            id: artwork
            anchors.fill: parent
            row: card.row
            radius: card.reading ? 5 : 10
            hovered: hover.hovered
            decodeSize: card.requireArtwork ? card.row.shelfArtworkSize : Qt.size(0, 0)
        }
        Rectangle {
            visible: card.reading; x: 4; width: 4; height: parent.height - 4; y: 2
            color: theme.vaultScrim; opacity: 0.65
        }
        Rectangle {
            visible: card.scanLabel.length > 0 || card.row.isNew === true; x: 8; y: 8; width: badge.implicitWidth + 12; height: 19; radius: 4; color: theme.gold
            Text { id: badge; anchors.centerIn: parent; text: card.scanLabel || "NEW"; color: theme.vaultBackdrop; font.family: theme.ui; font.pixelSize: 9; font.bold: true }
        }
        Rectangle {
            visible: card.row.completed === true; anchors { right: parent.right; top: parent.top; margins: 8 }
            width: 22; height: 22; radius: 11; color: theme.vaultScrim
            Text { anchors.centerIn: parent; text: "✓"; color: theme.ink; font.pixelSize: 13 }
        }
        Rectangle {
            visible: card.progress > 0 && !card.row.completed
            x: 8; y: parent.height - 11; width: parent.width - 16; height: 3; radius: 2; color: theme.vaultScrim
            Rectangle { width: parent.width * card.progress; height: parent.height; radius: 2; color: theme.gold }
        }
        FocusRing { anchors.fill: parent; shown: card.keyboardFocused; radius: card.reading ? 5 : 10 }
    }
    Text {
        objectName: "vaultPosterSubtitle"
        x: 0; y: card.width * 1.5 + 28; width: parent.width
        text: card.row.offline ? (card.row.serverId ? "Server unavailable" : "Drive not connected") : String(card.row.subtitle || card.row.author || card.row.year || "")
        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11; elide: Text.ElideRight
    }
    HoverHandler { id: hover }
    KeyboardAction {
        id: action; objectName: "vaultPosterAction"; anchors.fill: parent; showFocusFrame: false
        accessibleName: [card.row.title || "Open title", card.scanLabel].filter(Boolean).join(", ")
        contextEnabled: card.hideAllowed
        onTriggered: card.activated(card.row)
        onContextRequested: if (card.hideAllowed) menu.popup()
    }
    Menu { id: menu; objectName: "vaultPosterMenu"; onAboutToShow: card._menuIdentity = card._identity; MenuItem { visible: card.hideAllowed; enabled: card.hideAllowed; text: "Hide from Vault"; onTriggered: if (card._identity === card._menuIdentity) card.hideRequested(card.row) } }
}
