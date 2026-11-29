import QtQuick
import "PosterSourcePolicy.js" as PosterPolicy
import "VaultLibraryData.js" as VaultData

// Shared Vault artwork: bounded existing art plus an intentional typographic fallback.
Item {
    id: art
    property var row: ({})
    property bool landscape: false
    property real radius: 10
    property bool hovered: false
    property size decodeSize: Qt.size(0, 0)
    readonly property bool ready: image.ready
    readonly property string title: String(row.title || "Untitled")
    readonly property var traceLibrary: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    readonly property bool traceEnabled: VaultData.traceEnabled(traceLibrary)

    function traceDecode(result) {
        if (!traceEnabled || !(row.id || row.seriesKey)) return
        const fields = VaultData.traceRow(row)
        fields.result = result
        fields.surface = landscape ? "continue" : decodeSize.width > 0 ? "shelf_poster" : "poster"
        const source = String(image.activeSource)
        if (source) fields.sourceKey = Qt.md5(source)
        traceLibrary.traceEvent("ui.artwork.display_decode", fields)
    }

    Theme { id: theme }
    RoundedPosterImage {
        id: image
        anchors.fill: parent
        radius: art.radius
        hovered: art.hovered
        revealDuration: art.decodeSize.width > 0 ? 0 : theme.vaultMotionDuration
        decodeSize: art.decodeSize
        sources: art.decodeSize.width > 0 ? [art.row.cover] : art.row.audiobook ? PosterPolicy.candidates(art.row.cover, art.row.coverCandidates)
            : art.landscape
            ? [art.row.backdrop || art.row.art || art.row.cover || art.row.poster || "", art.row.cover || art.row.poster || ""]
            : [art.row.cover || art.row.poster || "", art.row.backdrop || art.row.thumbnail || ""]
    }
    Connections {
        target: art.traceEnabled ? image : null
        function onReadyChanged() { if (image.ready) art.traceDecode("ready") }
        function onExhaustedChanged() { if (image.exhausted && String(image.activeSource)) art.traceDecode("error") }
    }
    Rectangle {
        anchors.fill: parent
        radius: art.radius
        visible: !image.ready
        gradient: Gradient {
            GradientStop { position: 0; color: theme.vaultSurfaceHi }
            GradientStop { position: 1; color: theme.vaultBackdrop }
        }
        border.color: theme.edge
        Rectangle { x: 16; y: 18; width: 22; height: 2; color: theme.gold }
        Text {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Math.min(16, art.width * 0.11) }
            text: art.title; color: theme.ink; font.family: theme.display
            font.pixelSize: art.landscape ? 27 : Math.max(12, Math.min(23, art.width * 0.15)); wrapMode: Text.WordWrap
            maximumLineCount: 4; elide: Text.ElideRight
        }
        Text {
            anchors { left: parent.left; bottom: parent.bottom; margins: Math.min(16, art.width * 0.11) }
            text: String(art.row.kind || "YOUR LIBRARY").toUpperCase()
            font.family: theme.ui; font.pixelSize: art.width < 100 ? 7 : 9; font.letterSpacing: art.width < 100 ? 1 : 2; color: theme.inkDimmer
        }
    }
}
