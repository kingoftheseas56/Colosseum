pragma ComponentBehavior: Bound
import QtQuick

// Both Theatre title layouts use the provider's stream id, even in absolute order.
Rectangle {
    id: filter
    required property var host
    property var store: typeof Download !== "undefined" ? Download : null
    property bool selected: false
    readonly property var available: {
        const ids = new Set()
        if (!store || !store.downloadedVideos || !host.animeOrder?.episodes?.length) return ids
        const revision = store.queueRevision
        for (const row of store.downloadedVideos())
            if (!row.missing && row.kind === "episode") ids.add(row.id)
        return ids
    }
    readonly property var localRows: (host.animeOrder?.episodes || []).filter(
        e => available.has(host.episodeStreamId(e))
            && (host.effectiveEpisodeOrder !== "absolute" || (e.kind === "episode" && e.mapped)))
    readonly property var localSeasons: Array.from(new Set(localRows.map(e => host.episodeSeason(e)))).sort((a,b) => a-b)
    readonly property bool filtering: selected && localRows.length > 0
    function reconcile() {
        if (!selected) return
        if (!localRows.length) { selected = false; return }
        if (host.effectiveEpisodeOrder !== "absolute" && !localSeasons.includes(host.activeSeason))
            host.activeSeason = localSeasons[0]
    }
    onLocalRowsChanged: Qt.callLater(reconcile)
    Theme { id: theme }
    visible: localRows.length > 0
    height: 36
    width: label.implicitWidth + 30
    radius: 18
    color: filtering ? theme.gold : Qt.rgba(1,1,1,input.interactionActive ? 0.16 : 0.08)
    border.color: theme.edge
    Text {
        id: label
        anchors.centerIn: parent
        text: filter.filtering ? qsTr("Show all") : qsTr("See downloaded")
        color: filter.filtering ? "#151515" : theme.ink
        font.family: theme.ui
        font.pixelSize: 13
    }
    KeyboardAction {
        id: input
        anchors.fill: parent
        objectName: "theatreSeeDownloaded"
        accessibleName: label.text
        onTriggered: {
            filter.selected = !filter.selected
            filter.reconcile()
            filter.host.episodeKeyboardIndex = 0
            Qt.callLater(filter.host.scrollToEpisodesTop)
        }
    }
}
