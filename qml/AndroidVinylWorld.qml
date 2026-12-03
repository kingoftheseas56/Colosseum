import QtQuick
import "collections"
import "AndroidVinylCatalogue.js" as Catalogue
import Colosseum.Player 1.0
import "AnimeUniverseData.js" as Anime
import "WizardingWorldData.js" as Wizarding

WorldPage {
    id: world
    objectName: "androidVinylWorld"
    medium: "Vinyl"
    signal playbackRequested()
    readonly property var universeTracks: Wizarding.music.concat(Anime.profiles["Attack on Titan"].openings,
                                                          Anime.profiles["Attack on Titan"].endings)
                                              .filter(track => track && track.videoId)
    readonly property var tracks: searchField.text.trim() ? results : universeTracks
    property var results: []
    property var request: null
    property string searchStatus: ""
    property string selectedId: ""
    property string selectedTitle: ""
    function cancelSearch() {
        searchDelay.stop()
        searchTimeout.stop()
        const previous = request
        request = null
        if (previous) previous.abort()
    }
    function search() {
        cancelSearch()
        const query = searchField.text.trim()
        if (!query || !lifecycleActive) return
        searchStatus = qsTr("Searching…")
        const xhr = new XMLHttpRequest()
        request = xhr
        xhr.open("POST", "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || world.request !== xhr) return
            world.request = null
            searchTimeout.stop()
            try {
                if (xhr.status !== 200) throw new Error("Catalogue unavailable")
                world.results = Catalogue.songs(JSON.parse(xhr.responseText))
                world.searchStatus = world.results.length ? "" : qsTr("No songs found.")
            } catch (error) {
                world.searchStatus = qsTr("Could not load songs. Submit the search to retry.")
            }
        }
        searchTimeout.start()
        xhr.send(Catalogue.requestBody(query))
    }
    Timer { id: searchDelay; interval: 500; onTriggered: world.search() }
    Timer {
        id: searchTimeout
        interval: 20000
        onTriggered: {
            world.cancelSearch()
            world.searchStatus = qsTr("Search timed out. Submit the search to retry.")
        }
    }
    property int pendingRequest: 0
    property string message: ""
    readonly property real duration: player.duration
    readonly property real position: player.position

    function trackArtists(i) { return tracks[i]?.artist || (tracks[i]?.artists || []).join(", ") }
    function isPlayingTrack(i) { return tracks[i]?.videoId === selectedId && !player.pause && !pendingRequest }
    function formatTime(value) { return Math.floor(value / 60) + ":" + String(Math.floor(value % 60)).padStart(2, "0") }
    function playTrack(i) {
        if (tracks[i]?.videoId === selectedId && pendingRequest) return
        if (tracks[i]?.videoId === selectedId && player.currentUrl.toString() && !message) {
            if (player.pause) playbackRequested()
            player.pause = !player.pause
            return
        }
        player.stopPlayback()
        selectedId = tracks[i].videoId
        selectedTitle = tracks[i].title
        message = qsTr("Opening %1…").arg(tracks[i].title)
        pendingRequest = AndroidVinylResolver.resolve(tracks[i].videoId)
    }
    onLifecycleActiveChanged: if (!lifecycleActive) {
        cancelSearch()
        pendingRequest = 0
        selectedId = ""
        message = ""
        player.stopPlayback()
    } else if (searchField.text.trim()) {
        searchDelay.restart()
    }
    Connections {
        target: PlatformRuntime
        function onApplicationStateChanged() {
            player.setHostLifecycleState(PlatformRuntime.applicationState)
            if (PlatformRuntime.applicationState !== "active" && world.pendingRequest) {
                world.pendingRequest = 0
                world.message = ""
                world.selectedId = ""
            }
        }
    }
    Connections {
        target: AndroidVinylResolver
        function onResolved(request, result) {
            if (request !== world.pendingRequest || !world.lifecycleActive) return
            world.pendingRequest = 0
            if (!result.url) {
                world.message = result.error || qsTr("Could not open this track.")
                return
            }
            world.playbackRequested()
            player.loadSource(result.url, result.headers || {})
        }
    }
    PlayerItem {
        id: player
        objectName: "vinylMedia3Player"
        visible: false
        onFileLoaded: world.message = ""
        onPlaybackError: (code, detail) => { world.message = qsTr("Playback failed. Tap the track to retry.") }
    }
    Theme { id: colors }
    Column {
        width: parent.width
        spacing: 8
        CollectionSearchField {
            id: searchField
            objectName: "vinylSongSearch"
            width: parent.width
            placeholderText: qsTr("Search songs or artists")
            inputMethodHints: Qt.ImhNoPredictiveText
            onTextChanged: {
                world.cancelSearch()
                world.results = []
                world.searchStatus = ""
                if (text.trim()) searchDelay.restart()
            }
            onAccepted: { Qt.inputMethod.hide(); world.search() }
        }
        Text {
            visible: text.length > 0
            text: world.searchStatus
            color: colors.inkDim
            font.family: colors.ui
        }
        Text {
            text: searchField.text.trim() ? qsTr("Songs") : qsTr("Universe tracks")
            font.family: colors.ui
            font.pixelSize: 24
            color: colors.ink
        }
        Text {
            visible: text.length > 0
            text: world.message || (!world.selectedId ? "" : (player.pause
                ? qsTr("Paused · %1 · %2") : qsTr("Playing · %1 · %2"))
                .arg(world.selectedTitle).arg(player.formattedPosition))
            color: colors.inkDim
            font.family: colors.ui
            Accessible.name: text
        }
        Repeater {
            model: world.tracks.length
            VinylTrackRow {
                required property int index
                width: parent.width
                pageData: world
                trackIndex: index
                accessibleDescription: world.isPlayingTrack(index) ? qsTr("Pause track") : qsTr("Play track")
            }
        }
    }
}
