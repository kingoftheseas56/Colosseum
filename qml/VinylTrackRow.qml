import QtQuick

KeyboardAction {
    focusOnPointer: false
    id: root
    required property var pageData
    required property int trackIndex
    // Album page with a chosen downloaded copy: returns true when the copy played this song.
    property var copyPlayer: null
    // ...and whether that copy has this song, so a song the catalogue cannot stream stays playable.
    property var copyHas: null
    property var downloadEntry: null
    property string downloadStatus: ""
    signal downloadActivated()
    readonly property var track: downloadEntry || (pageData && pageData.tracks ? pageData.tracks[trackIndex] : null) || ({
            title: "",
            seconds: 0
        })
    readonly property string artistLine: downloadEntry ? downloadStatus : pageData ? pageData.trackArtists(trackIndex) : ""
    readonly property bool playing: !!pageData && pageData.isPlayingTrack(trackIndex)
    readonly property real trackDuration: playing && pageData.duration > 0 ? pageData.duration : (Number(track.seconds) || 0)
    objectName: "vinylTrackRow_" + trackIndex
    accessibleName: track.title
    enabled: track.available !== false || (!!copyHas && copyHas(trackIndex))
    opacity: enabled ? 1 : 0.4
    height: artistLine ? 62 : 57
    // Match the chapter/episode lists: the row wash carries keyboard focus.
    showFocusFrame: false
    onTriggered: {
        if (downloadEntry) downloadActivated()
        else if (pageData && !(copyPlayer && copyPlayer(trackIndex))) pageData.playTrack(trackIndex)
    }
    Theme {
        id: theme
    }
    Rectangle {
        anchors.fill: parent
        color: theme.glassTint
        visible: root.interactionActive
        radius: 6
    }
    Text {
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        text: ("0" + (root.trackIndex + 1)).slice(-2)
        color: root.playing ? theme.gold : theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 12
    }
    Column {
        x: 44
        width: parent.width - 100
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Text {
            width: parent.width
            text: root.track.title
            color: root.playing ? theme.ink : theme.inkDim
            font.family: theme.ui
            font.pixelSize: 15
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            visible: root.artistLine !== ""
            text: root.artistLine
            color: theme.inkDimmer
            font.family: theme.ui
            font.pixelSize: 11
            elide: Text.ElideRight
        }
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        objectName: "vinylTrackDuration_" + root.trackIndex
        visible: !root.downloadEntry
        text: root.pageData && root.trackDuration > 0 ? root.pageData.formatTime(root.trackDuration) : "—"
        color: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 12
    }
    Rectangle {
        y: parent.height - 1
        width: parent.width
        height: 1
        color: theme.edge
        opacity: 0.5
    }
    Rectangle {
        x: 44
        y: parent.height - 2
        height: 2
        width: root.pageData && root.pageData.duration > 0 ? (parent.width - 44) * root.pageData.position / root.pageData.duration : 0
        color: theme.gold
        visible: root.playing
    }
}
