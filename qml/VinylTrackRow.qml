import QtQuick

KeyboardAction {
    focusOnPointer: false
    id: root
    required property var pageData
    required property int trackIndex
    // Album page with a chosen downloaded copy: returns true when the copy played this song.
    property var chapter: null
    property real numberWidth: chapter ? Math.max(44, numberText.implicitWidth + 20) : 44
    signal chapterActivated()
    property var copyPlayer: null
    // ...and whether that copy has this song, so a song the catalogue cannot stream stays playable.
    property var copyHas: null
    property var downloadEntry: null
    property string downloadStatus: ""
    signal downloadActivated()
    readonly property var track: chapter || downloadEntry || (pageData && pageData.tracks ? pageData.tracks[trackIndex] : null) || ({
            title: "",
            seconds: 0
        })
    readonly property string artistLine: chapter ? chapter.detail : downloadEntry ? downloadStatus : pageData ? pageData.trackArtists(trackIndex) : ""
    readonly property bool playing: chapter ? chapter.current : !!pageData && pageData.isPlayingTrack(trackIndex)
    readonly property real trackDuration: chapter ? 0 : playing && pageData.duration > 0 ? pageData.duration : (Number(track.seconds) || 0)
    objectName: chapter ? "mangaChapterRow_" + chapter.id : "vinylTrackRow_" + trackIndex
    accessibleName: chapter ? chapter.label : track.title
    enabled: track.available !== false || (!!copyHas && copyHas(trackIndex))
    opacity: enabled ? 1 : 0.4
    height: chapter ? Math.max(57, trackText.height + 18) : artistLine ? 62 : 57
    // Match the chapter/episode lists: the row wash carries keyboard focus.
    showFocusFrame: false
    onTriggered: {
        if (chapter) chapterActivated()
        else if (downloadEntry) downloadActivated()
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
        id: numberText
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        text: root.chapter ? root.chapter.number : ("0" + (root.trackIndex + 1)).slice(-2)
        color: root.playing ? theme.gold : theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 12
    }
    Column {
        x: root.numberWidth
        id: trackText
        width: Math.max(0, parent.width - root.numberWidth - (root.chapter ? 8 : 56))
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Text {
            width: parent.width
            textFormat: root.chapter ? Text.PlainText : Text.AutoText
            wrapMode: root.chapter ? Text.Wrap : Text.NoWrap
            maximumLineCount: root.chapter ? 3 : 1
            text: root.track.title
            color: root.chapter ? (root.playing ? theme.inkDim : "#b0afb9")
                                : (root.playing ? theme.ink : theme.inkDim)
            font.family: theme.ui
            font.weight: root.chapter ? Font.Medium : Font.Normal
            font.pixelSize: 15
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            visible: root.artistLine !== ""
            objectName: root.chapter ? "mangaChapterStatus_" + root.chapter.id : ""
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
        visible: !root.downloadEntry && !root.chapter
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
        x: root.numberWidth
        y: parent.height - 2
        height: 2
        width: root.chapter ? (parent.width - root.numberWidth) * root.chapter.fraction
            : root.pageData && root.pageData.duration > 0 ? (parent.width - 44) * root.pageData.position / root.pageData.duration : 0
        color: theme.gold
        visible: root.playing
    }
}
