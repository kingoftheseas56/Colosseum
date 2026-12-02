import QtQuick
import Colosseum.Player 1.0
import "AnimeUniverseData.js" as Anime
import "WizardingWorldData.js" as Wizarding

WorldPage {
    id: world
    objectName: "androidVinylWorld"
    medium: "Vinyl"
    signal playbackRequested()
    readonly property var tracks: Wizarding.music.concat(Anime.profiles["Attack on Titan"].openings,
                                                          Anime.profiles["Attack on Titan"].endings)
                                              .filter(track => track && track.videoId)
    property int selected: -1
    property int pendingRequest: 0
    property string message: ""
    readonly property real duration: player.duration
    readonly property real position: player.position

    function trackArtists(i) { return tracks[i].artist || (tracks[i].artists || []).join(", ") }
    function isPlayingTrack(i) { return i === selected && !player.pause && !pendingRequest }
    function formatTime(value) { return Math.floor(value / 60) + ":" + String(Math.floor(value % 60)).padStart(2, "0") }
    function playTrack(i) {
        if (i === selected && pendingRequest) return
        if (i === selected && player.currentUrl.toString() && !message) {
            if (player.pause) playbackRequested()
            player.pause = !player.pause
            return
        }
        player.stopPlayback()
        selected = i
        message = qsTr("Opening %1…").arg(tracks[i].title)
        pendingRequest = AndroidVinylResolver.resolve(tracks[i].videoId)
    }
    onLifecycleActiveChanged: if (!lifecycleActive) {
        pendingRequest = 0
        selected = -1
        message = ""
        player.stopPlayback()
    }
    Connections {
        target: PlatformRuntime
        function onApplicationStateChanged() {
            player.setHostLifecycleState(PlatformRuntime.applicationState)
            if (PlatformRuntime.applicationState !== "active" && world.pendingRequest) {
                world.pendingRequest = 0
                world.message = ""
                world.selected = -1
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
        Text {
            text: qsTr("Universe tracks")
            font.family: colors.ui
            font.pixelSize: 24
            color: colors.ink
        }
        Text {
            visible: text.length > 0
            text: world.message || (world.selected < 0 ? "" : (player.pause
                ? qsTr("Paused · %1 · %2") : qsTr("Playing · %1 · %2"))
                .arg(world.tracks[world.selected].title).arg(player.formattedPosition))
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
