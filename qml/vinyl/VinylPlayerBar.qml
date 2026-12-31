import QtQuick
import QtQuick.Controls
import ".."

Item {
    id: root
    objectName: "vinylPlayerBar"
    required property var pageData
    required property Item backdrop
    property var songPageData: null
    readonly property var songData: songPageData || pageData
    property bool videoFullscreen: false
    property bool showSongPlay: false
    readonly property int playingTrackIndex: pageData.playingIndex === undefined ? -1 : pageData.playingIndex
    property var pendingSong: null
    readonly property bool hasPlayingSong: !pendingSong && (pageData.playingIndex === undefined || pageData.playingIndex >= 0)
    readonly property var displayedSong: pageData
    readonly property string displayedTitle: pendingSong ? pendingSong.title : displayedSong.playingTrack.title
    readonly property string displayedArtist: pendingSong ? String(pendingSong.artist || "") : displayedSong.playingEdition.artist
    property string page: "album"
    property bool queueEnabled: true
    property bool trackNavigationEnabled: true
    property bool shellControls: false
    // The same transport surface can serve an ephemeral Universe trailer without
    // exposing any music identity, queue or library actions.
    property bool trailerControls: false
    property bool portraitLayout: false
    property bool identityInStage: false
    readonly property bool showIdentity: !trailerControls && !identityInStage
    readonly property real portraitIdentityInset: portraitLayout && showIdentity ? 56 : 0
    readonly property real portraitSliderWidth: Math.max(0, Math.min(108, width - 5 * toolWidth - 28))
    readonly property real portraitToolsLeft: (width - 5 * toolWidth - portraitSliderWidth - 8) / 2
    readonly property bool slim: page !== "song"
    readonly property bool portraitSlimHud: slim && root.Window.window?.narrowPortrait === true
    readonly property int touchTargetSize: 44
    readonly property bool portraitVideoHud: !slim && !shellControls && !trailerControls && videoShown
        && root.Window.window?.narrowPortrait === true
    // The host positions the HUD; override only its horizontal geometry for portrait video.
    Binding {
        when: root.portraitVideoHud && root.parent !== null
        root.x: 0
        root.width: root.parent ? root.parent.width : 0
    }
    readonly property bool narrow: width < 700
    readonly property bool slimTight: slim && width < 440
    readonly property real songHeight: portraitLayout ? 152 + portraitIdentityInset : narrow ? 164 : 104
    readonly property real identityLeft: slimTight ? 10 : 18
    readonly property real identityTop: portraitSlimHud ? 8 : slim ? (height - identitySize) / 2 : 13
    readonly property real identitySize: 44
    readonly property real toolsStep: portraitLayout ? toolWidth : slimTight ? 34 : 45
    readonly property real toolWidth: portraitLayout ? 44 : slimTight ? 32 : 40
    readonly property bool showVideoTool: !trailerControls && !shellControls && (!slim || pageData.hasVideo === true || videoShown || videoBusy)
    readonly property real slimIdentityWidth: Math.max(0,
        Math.min(260, volumeLeft - (portraitSlimHud ? 0 : transport.width) - nowPlaying.x - (slimTight ? 8 : 24)))
    readonly property real transportCenter: trailerControls || portraitLayout ? width / 2 : slim
        ? (portraitSlimHud ? width - identityLeft - transport.width / 2
            : nowPlaying.x + slimIdentityWidth + (slimTight ? 4 : 12) + transport.width / 2)
        : narrow ? width - 18 - transport.width / 2
        : Math.min(width / 2, songToolsLeft - transport.width / 2 - 5)
    readonly property bool busy: !!pendingSong || pageData.sourceState === "finding" || pageData.sourceState === "retrying"
        || pageData.sourceState === "resolving" || (slim && pageData.sourceState === "buffering")
    readonly property bool videoBusy: !pendingSong && pageData.videoBusy === true
    readonly property bool videoShown: pageData.videoShown === true
    readonly property real minimiseLeft: width - identityLeft - toolWidth
    readonly property real inlineVolumeGap: 5
    readonly property real songVolumeOffset: 95
    // Keep both sides padded when the tool row needs to borrow space from the slider.
    readonly property real inlineVolumeWidth: portraitLayout ? portraitSliderWidth : portraitVideoHud
        ? Math.max(0, Math.min(123, width - 2 * identityLeft - 2 * toolsStep
            - songVolumeOffset - toolWidth - inlineVolumeGap))
        : 123
    readonly property real toolsLeft: portraitLayout ? portraitToolsLeft + 2 * toolsStep
        : slim ? minimiseLeft - toolsStep * (shellControls ? 0 : showVideoTool ? 2 : 1)
        : portraitVideoHud ? width - identityLeft - inlineVolumeWidth - toolWidth - inlineVolumeGap - songVolumeOffset
        : width - 281
    // A phone-narrow slim bar has no room for it (phones have hardware volume keys).
    readonly property bool showVolumeTool: !slim || width >= 340
    // Download and Like sit just left of the video tool on the full song bar only.
    readonly property real songToolsLeft: slim ? toolsLeft : toolsLeft - 2 * toolsStep
    readonly property bool downloadSupported: !!songData && songData.canDownloadPlayingSong === true
        && typeof songData.downloadPlayingSong === "function"
        && !!songData.playingTrack && songData.playingTrack.available !== false
    readonly property bool songDownloaded: !!songData && songData.downloadedPlayingSong === true
    readonly property string songDownloadState: songData ? String(songData.playingSongDownloadState || "") : ""
    readonly property bool canToggleSaved: !!songData && songData.personalEnabled === true
        && typeof songData.togglePlayingSongSaved === "function"
    readonly property bool songSaved: {
        if (!songData) return false
        var state = songData.songIsSaved
        return typeof state === "function" ? !!state.call(songData) : state === true
    }
    readonly property real volumeLeft: portraitLayout ? portraitToolsLeft + 4 * toolsStep
        : slim ? toolsLeft - (showVolumeTool ? toolsStep : 0) : toolsLeft + songVolumeOffset
    readonly property bool volumeMuted: pageData.mute === true || Number(pageData.volume) <= 0
    readonly property real toolsTop: portraitLayout ? portraitIdentityInset + 100
        : portraitSlimHud ? identityTop + (identitySize - 40) / 2
        : slim ? (height - 40) / 2 : narrow ? 74 : 14
    property bool scrubbing: false
    property real previewPosition: 0
    property string scrubTrackKey: ""
    readonly property string currentSeekTrackKey: {
        var active = pageData.activeQueueRow || ({})
        var edition = pageData.playingEdition || ({})
        var track = pageData.playingTrack || ({})
        var occurrence = active.queueId !== undefined ? active.queueId
            : (pageData.queueIndex !== undefined ? pageData.queueIndex : "")
        var editionKey = edition.id !== undefined ? edition.id : pageData.playingEditionId
        var trackKey = track.id !== undefined ? track.id : pageData.playingIndex
        return [String(occurrence), String(editionKey || ""), String(trackKey || "")].join("\u001f")
    }
    readonly property real displayedPosition: scrubbing ? clampSeek(previewPosition) : clampSeek(pageData.position)
    readonly property real seekFraction: !pendingSong && pageData.duration > 0 ? displayedPosition / pageData.duration : 0
    signal minimiseRequested(bool viaPointer)
    signal songRequested
    signal videoRequested()
    signal videoFullscreenRequested()
    signal selectedSongPlayRequested()
    Theme {
        id: theme
    }
    height: slim ? (portraitSlimHud ? identitySize + touchTargetSize + 16 : 72) : songHeight
    Glass {
        anchors.fill: parent
        backdrop: root.backdrop
        radius: root.narrow ? 18 : 21
        tint: 0.10
        scrim: root.trailerControls ? 0.78 : 0.08
    }
    // The whole glass card (including padding) owns input; controls above get first pick.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        preventStealing: true
        onWheel: wheel => { wheel.accepted = true }
    }
    readonly property alias automationFocusedObject: tvNav.automationActiveFocusIdentity
    signal tvExitRequested()
    function focusTvTitleEntry() { return enabled && tvNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: tvNav
        root: parent
        titleReady: true
        titlePrimary: play
    }
    Keys.onReleased: event => { if (tvNav.titleTvMode) tvNav.handleRelease(event) }
    Keys.onPressed: event => {
        if (!tvNav.titleTvMode) return
        const from = tvNav.activeItem()
        event.accepted = tvNav.handleTitleArrow(event)
        if (event.accepted && event.key === Qt.Key_Up && from === tvNav.activeItem()) root.tvExitRequested()
    }
    function focusPlayback() {
        if (play.enabled) play.forceActiveFocus(Qt.TabFocusReason);
    }
    function iconSvg(key, selected) {
        var paths = {
            "♩": "<rect x=\"7.2\" y=\"2.4\" width=\"5.6\" height=\"9.2\" rx=\"2.8\"/><path d=\"M4.4 9.4a5.6 5.6 0 0 0 11.2 0M10 15v2.8M7.2 17.8h5.6\"/>",
            "▹": "<rect x=\"2.4\" y=\"4.2\" width=\"15.2\" height=\"11.6\" rx=\"2.4\"/><path d=\"M8.4 7.6v4.8l4-2.4z\"/>",
            "≡": "<path d=\"M3 4.6h14v9H9.4L6 16.8v-3.2H3z\"/><path d=\"M6.4 7.8h7.2M6.4 10.4h4.6\"/>",
            "♙": "<circle cx=\"10\" cy=\"7\" r=\"3.2\"/><path d=\"M3.8 17c.6-3.2 3-4.8 6.2-4.8s5.600 1.600 6.200 4.800\"/>",
            "☷": "<path d=\"M3.400 5.400h9.200M3.400 10h9.200M3.400 14.600h5.600M13.600 12v5.200l3.800-2.600z\"/>",
            "torrent": "<path d=\"M4 3v7a6 6 0 0 0 12 0V3h-4v7a2 2 0 0 1-4 0V3z\"/><path d=\"M4 6h4M12 6h4\"/>",
            "youtube": "<rect x=\"2\" y=\"4\" width=\"16\" height=\"12\" rx=\"3\"/><path d=\"m8 7 5 3-5 3z\"/>",
            "down": "<path d=\"m5 8 5 5 5-5\"/>",
            "local": "<circle cx=\"10\" cy=\"10\" r=\"7\"/><circle cx=\"10\" cy=\"10\" r=\"1.7\"/><path d=\"M5 10a5 5 0 0 1 5-5\"/>",
            "download": "<path d=\"M10 3.500v9M6.200 9l3.800 3.800L13.800 9M4 16.200h12\"/>",
            "downloaded": "<circle cx=\"10\" cy=\"10\" r=\"7\"/><path d=\"m6.800 10.200 2.300 2.300 4.200-4.600\"/>",
            "unknown": "<path d=\"M8 14V4l8-1v9M8 7l8-1\"/><ellipse cx=\"5.5\" cy=\"14\" rx=\"2.5\" ry=\"2\"/><ellipse cx=\"13.5\" cy=\"12\" rx=\"2.5\" ry=\"2\"/>"
        };
        return "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" fill="none" stroke="' + (selected ? theme.gold : theme.inkDim) + '" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' + paths[key] + '</svg>');
    }
    function clampSeek(seconds) {
        var duration = Number(pageData.duration)
        var target = Number(seconds)
        if (!isFinite(duration) || duration <= 0) return 0
        if (!isFinite(target)) target = 0
        return Math.max(0, Math.min(duration, target))
    }
    function positionAt(x) {
        var duration = Number(pageData.duration)
        return seek.width > 0 && isFinite(duration) && duration > 0
            ? clampSeek(Number(x) / seek.width * duration) : 0
    }
    function beginScrub(x) {
        if (!seek.enabled) return
        scrubTrackKey = currentSeekTrackKey
        previewPosition = positionAt(x)
        scrubbing = true
    }
    function moveScrub(x) {
        if (!scrubbing) return
        if (!seek.enabled || scrubTrackKey !== currentSeekTrackKey) {
            cancelScrub()
            return
        }
        previewPosition = positionAt(x)
    }
    function cancelScrub() {
        scrubbing = false
        scrubTrackKey = ""
    }
    function commitScrub(x) {
        if (!scrubbing) return
        moveScrub(x)
        if (!scrubbing) return
        var target = clampSeek(previewPosition)
        var accepted = seek.enabled && scrubTrackKey === currentSeekTrackKey
        cancelScrub()
        if (accepted) pageData.seek(target)
    }
    onCurrentSeekTrackKeyChanged: if (scrubbing && scrubTrackKey !== currentSeekTrackKey) cancelScrub()
    property bool shellOwnsBack: false
    function requestOverlayBack() {
        if (volumePopup.visible) {
            volumePopup.close();
            return true;
        }
        if (!scrubbing) return false;
        cancelScrub();
        return true;
    }

    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: root.scrubbing && !root.shellOwnsBack
        onActivated: root.cancelScrub()
    }
    component Tool: KeyboardAction {
        id: control
        property string glyph
        property string symbol: ""
        property bool loading: false
        property bool selected: false
        focusOnPointer: false
        width: root.toolWidth
        height: root.portraitLayout ? 44 : 40
        opacity: enabled ? 1 : 0.34
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: control.interactionActive || control.selected ? theme.glassHi : "transparent"
            border.color: "transparent"
        }
        Image {
            anchors.centerIn: parent
            width: 17
            height: 17
            visible: !control.symbol.length && !control.loading
            source: visible ? root.iconSvg(control.glyph, control.selected) : ""
        }
        VinylControlIcon {
            objectName: control.objectName + "Glyph"
            anchors.centerIn: parent
            width: 18; height: 18
            visible: control.symbol.length > 0 && !control.loading
            symbol: control.symbol
            color: control.selected ? theme.gold : theme.inkDim
        }
    }
    KeyboardAction {
        objectName: "vinylBarOpenSong"
        visible: root.showIdentity
        focusOnPointer: false
        x: root.identityLeft
        y: root.identityTop
        width: root.identitySize
        height: width
        focusRadius: 6
        enabled: root.hasPlayingSong
        accessibleName: "Open playing song"
        onTriggered: root.songRequested()
        RoundedPosterImage {
            anchors.fill: parent
            radius: 7
            sources: [root.displayedSong.artwork(root.pendingSong ? root.pendingSong.cover : root.displayedSong.playingEdition.cover)]
        }
    }
    Item {
        id: nowPlaying
        objectName: "vinylBarNowPlaying"
        visible: root.showIdentity
        readonly property string accessibleName: root.pendingSong ? qsTr("Waiting to play: %1").arg(root.displayedTitle)
            : qsTr("Now playing: %1").arg(root.displayedTitle)
        Accessible.role: Accessible.StaticText
        Accessible.name: accessibleName
        x: root.identityLeft + root.identitySize + (root.slimTight ? 8 : 12)
        y: root.identityTop
        width: root.portraitLayout ? Math.max(0, root.width - x - 18)
            : root.slim ? root.slimIdentityWidth
            : Math.max(0, root.transportCenter - transport.width / 2 - 16 - x)
        height: root.identitySize
        TapHandler {
            enabled: root.shellControls && root.hasPlayingSong
            onTapped: root.songRequested()
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            spacing: 3
            Text {
                objectName: "vinylBarTitle"
                width: parent.width
                text: root.displayedTitle
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 12
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                objectName: "vinylBarArtist"
                width: parent.width
                text: root.displayedArtist + (root.slim && !root.portraitSlimHud && !root.pendingSong
                    ? " · " + elapsedLabel.text + " / " + totalTimeLabel.text : "")
                color: theme.inkDimmer
                font.family: theme.ui
                font.pixelSize: 10
                elide: Text.ElideRight
            }
        }
    }
    Row {
        id: transport
        objectName: "vinylBarTransport"
        x: root.transportCenter - width / 2
        y: root.portraitLayout ? root.portraitIdentityInset + root.touchTargetSize + 2
            : root.portraitSlimHud ? root.identityTop + root.identitySize
            : root.identityTop + (root.identitySize - height) / 2
        spacing: root.portraitLayout ? 26 : root.slimTight ? 3 : 12
        KeyboardAction {
            objectName: "vinylBarPrev"
            visible: !root.trailerControls
            focusOnPointer: false
            enabled: !root.pendingSong && root.trackNavigationEnabled && (root.pageData.canPrevious === undefined || root.pageData.canPrevious)
            opacity: enabled ? 1 : 0.35
            width: root.portraitLayout ? 48 : root.portraitSlimHud ? root.touchTargetSize : root.slimTight ? 26 : 32
            height: root.portraitLayout ? 52 : root.portraitSlimHud ? root.touchTargetSize : 39
            accessibleName: "Previous track"
            onTriggered: root.pageData.next(-1)
            VinylControlIcon { anchors.centerIn: parent; width: 21; height: 21; symbol: "previous"; color: theme.ink }
        }
        KeyboardAction {
            id: play
            objectName: "vinylBarPlay"
            focusOnPointer: false
            focusRadius: 18
            focusPrimary: true
            readonly property int faceSize: root.portraitLayout ? 52 : root.slimTight ? 36 : 39
            width: root.portraitSlimHud ? root.touchTargetSize : faceSize
            height: width
            y: (transport.height - height) / 2
            accessibleName: root.busy ? "Waiting for source" : "Play or pause"
            enabled: !root.busy && root.hasPlayingSong
            onTriggered: {
                if (typeof root.pageData.togglePause === "function") root.pageData.togglePause();
                else root.pageData.paused = !root.pageData.paused;
            }
            Rectangle {
                anchors.centerIn: parent
                width: play.faceSize
                height: width
                radius: width / 2
                color: theme.gold
            }
            VinylControlIcon {
                anchors.centerIn: parent
                width: 18; height: 18
                symbol: root.pageData.paused ? "play" : "pause"
                visible: !root.busy
                color: theme.biblioWashBottom
            }
            BusyIndicator {
                objectName: "vinylBarLoading"
                anchors.centerIn: parent
                width: play.faceSize
                height: width
                running: root.busy
                visible: running
                palette.dark: "#000000"
            }
        }
        KeyboardAction {
            objectName: "vinylBarNext"
            visible: !root.trailerControls
            focusOnPointer: false
            enabled: !root.pendingSong && root.trackNavigationEnabled && (root.pageData.canNext === undefined || root.pageData.canNext)
            opacity: enabled ? 1 : 0.35
            width: root.portraitLayout ? 48 : root.portraitSlimHud ? root.touchTargetSize : root.slimTight ? 26 : 32
            height: root.portraitLayout ? 52 : root.portraitSlimHud ? root.touchTargetSize : 39
            accessibleName: "Next track"
            onTriggered: root.pageData.next(1)
            VinylControlIcon { anchors.centerIn: parent; width: 21; height: 21; symbol: "playNext"; color: theme.ink }
        }
    }
    Item {
        id: seek
        objectName: "vinylBarSeek"
        activeFocusOnTab: true
        enabled: !root.busy && root.pageData.duration > 0 && root.pageData.sourceState === "playing"
        onEnabledChanged: if (!enabled) root.cancelScrub()
        Accessible.role: Accessible.Slider
        Accessible.name: "Playback position"
        Accessible.description: "Left and right seek five seconds; Home and End seek to the beginning or end."
        Accessible.focusable: enabled
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape && root.scrubbing) {
                root.cancelScrub()
                event.accepted = true
                return
            }
            var target = root.pageData.position;
            if (event.key === Qt.Key_Left) target -= 5;
            else if (event.key === Qt.Key_Right) target += 5;
            else if (event.key === Qt.Key_Home) target = 0;
            else if (event.key === Qt.Key_End) target = root.pageData.duration;
            else return;
            root.pageData.seek(Math.max(0, Math.min(root.pageData.duration, target)));
            event.accepted = true;
        }
        FocusRing { anchors.fill: parent; shown: seek.activeFocus; radius: 5 }
        x: root.portraitSlimHud ? root.identityLeft
            : root.slim ? (root.narrow ? 18 : 21) : 18 + Math.max(26, elapsedLabel.implicitWidth) + 11
        y: root.portraitLayout ? root.portraitIdentityInset
            : root.portraitSlimHud ? transport.y
            : root.portraitVideoHud ? root.toolsTop + 43
            : root.slim ? 0 : root.narrow ? 128 : 69
        width: Math.max(0, root.portraitSlimHud ? transport.x - x - 8
            : root.slim ? root.width - 2 * x
            : root.width - 18 - x - Math.max(26, totalTimeLabel.implicitWidth) - 11)
        height: root.portraitLayout || root.portraitSlimHud || root.portraitVideoHud
            ? root.touchTargetSize : root.slim ? 14 : 22
        Rectangle {
            objectName: "vinylBarProgressTrack"
            y: root.portraitSlimHud ? 28 : root.slim ? 0 : (parent.height - height) / 2
            width: parent.width
            height: root.slim && !root.portraitSlimHud && (seekPointer.containsMouse || root.scrubbing) ? 6 : 3
            radius: height / 2
            color: theme.edge
            Rectangle {
                width: parent.width * root.seekFraction
                height: parent.height
                radius: parent.radius
                color: theme.gold
            }
        }
        Rectangle {
            visible: !root.slim
            x: parent.width * root.seekFraction - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: root.portraitLayout ? 12 : 8; height: width
            radius: width / 2
            color: theme.gold
            Accessible.ignored: true
        }
        MouseArea {
            id: seekPointer
            objectName: "vinylBarSeekPointer"
            anchors.fill: parent
            hoverEnabled: root.slim
            cursorShape: Qt.PointingHandCursor
            onEnabledChanged: if (!enabled) root.cancelScrub()
            onPressed: mouse => root.beginScrub(mouse.x)
            onPositionChanged: mouse => root.moveScrub(mouse.x)
            onReleased: mouse => root.commitScrub(mouse.x)
            onCanceled: root.cancelScrub()
        }
        Text {
            id: elapsedLabel
            objectName: "vinylBarElapsed"
            visible: !root.slim || (root.portraitSlimHud && !root.pendingSong)
            x: root.portraitSlimHud ? 0 : -width - 11
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.portraitSlimHud ? -9 : 0
            text: root.pageData.formatTime(root.displayedPosition)
            font.family: theme.ui
            font.pixelSize: root.portraitLayout ? 12 : 10
            color: theme.inkDimmer
        }
        Text {
            id: totalTimeLabel
            objectName: "vinylBarDuration"
            visible: !root.slim || (root.portraitSlimHud && !root.pendingSong)
            x: root.portraitSlimHud ? parent.width - width : parent.width + 11
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.portraitSlimHud ? -9 : 0
            text: root.pageData.formatTime(root.pageData.duration)
            font.family: theme.ui
            font.pixelSize: root.portraitLayout ? 12 : 10
            color: theme.inkDimmer
        }
    }
    Tool {
        objectName: "vinylBarDownload"
        visible: !root.slim && !root.trailerControls
        x: root.songToolsLeft
        y: root.toolsTop
        enabled: root.songDownloaded || (root.downloadSupported && !root.pendingSong
                 && (root.songDownloadState === "" || root.songDownloadState === "failed"))
        glyph: root.songDownloaded ? "downloaded" : "download"
        loading: !root.songDownloaded && root.songDownloadState !== ""
                 && root.songDownloadState !== "paused" && root.songDownloadState !== "failed"
        symbol: root.songDownloaded ? "" : root.songDownloadState === "failed" ? "retry"
              : root.songDownloadState === "paused" ? "pause" : ""
        selected: root.songDownloaded
        accessibleName: root.songDownloaded ? qsTr("Downloaded")
                      : root.songDownloadState === "failed" ? qsTr("Retry download")
                      : root.songDownloadState === "paused" ? qsTr("Download paused")
                      : root.songDownloadState !== "" ? qsTr("Download in progress") : qsTr("Download")
        ToolTip.text: accessibleName
        ToolTip.visible: hovered
        ToolTip.delay: 500
        onTriggered: if (!root.songDownloaded && typeof root.songData.downloadPlayingSong === "function") root.songData.downloadPlayingSong()
        BusyIndicator {
            anchors.centerIn: parent
            width: 22; height: 22
            running: parent.loading && parent.visible
            visible: running
        }
    }
    Tool {
        objectName: "vinylBarLike"
        visible: !root.slim && !root.trailerControls
        x: root.songToolsLeft + root.toolsStep
        y: root.toolsTop
        enabled: root.canToggleSaved && !root.pendingSong
        symbol: root.songSaved ? "saved" : "save"
        selected: root.songSaved
        accessibleName: root.songSaved ? qsTr("Unsave") : qsTr("Save")
        ToolTip.text: accessibleName
        ToolTip.visible: hovered
        ToolTip.delay: 500
        onTriggered: if (typeof root.songData.togglePlayingSongSaved === "function") root.songData.togglePlayingSongSaved()
    }
    Tool {
        objectName: "vinylBarVideo"
        visible: root.showVideoTool
        x: root.toolsLeft
        y: root.toolsTop
        enabled: !root.pendingSong && (root.videoBusy ? root.pageData.videoSwitchCancellable === true
            : root.pageData.hasVideo === true || root.videoShown)
        selected: root.videoShown
        // The spinner shows for the whole load so the click visibly did something;
        // while it can be cancelled, hovering swaps it for the cancel cross.
        readonly property bool cancelOffered: root.videoBusy && root.pageData.videoSwitchCancellable === true && (hovered || activeFocus)
        loading: root.videoBusy && !cancelOffered
        symbol: cancelOffered ? "cancel" : "video"
        accessibleName: root.videoBusy
            ? (root.pageData.videoSwitchCancellable === true ? qsTr("Loading video... click to cancel") : qsTr("Switching playback mode"))
            : root.videoShown ? qsTr("Turn video off and return to original song audio") : qsTr("Switch to video")
        ToolTip.text: accessibleName
        ToolTip.visible: hovered && root.videoBusy
        ToolTip.delay: 300
        onTriggered: root.videoRequested()
        BusyIndicator {
            objectName: "vinylBarVideoLoading"
            palette.dark: "#f7f7f5"
            anchors.centerIn: parent
            width: 22; height: 22
            running: root.videoBusy && !parent.cancelOffered
            visible: running
        }
    }
    Tool {
        objectName: "vinylBarQueue"
        visible: !root.shellControls && !root.trailerControls
        x: root.slim ? root.minimiseLeft - root.toolsStep : root.toolsLeft + root.toolsStep
        y: root.toolsTop
        enabled: !root.pendingSong && root.queueEnabled
        symbol: "queueOpen"
        accessibleName: qsTr("Open queue")
        onTriggered: root.pageData.queueRequested()
    }
    component VolumeSlider: Slider {
        id: volumeSlider
        objectName: "vinylBarVolumeSlider"
        Accessible.name: qsTr("Volume")
        from: 0; to: 100; stepSize: 5
        value: Number(root.pageData.volume)
        onMoved: { root.pageData.volume = value; root.pageData.mute = false }
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                root.pageData.volume = event.key === Qt.Key_Home ? 0 : 100
                root.pageData.mute = false
                event.accepted = true
            }
        }
        background: Rectangle {
            y: (volumeSlider.height - height) / 2
            x: 4
            width: volumeSlider.width - 8
            height: 3
            radius: 2
            color: theme.edge
            Rectangle { width: parent.width * volumeSlider.position; height: 3; radius: 2; color: theme.gold }
        }
        handle: Rectangle {
            x: volumeSlider.visualPosition * (volumeSlider.width - width)
            y: (volumeSlider.height - height) / 2
            width: 9; height: 9; radius: 4.5
            color: theme.gold
            border.width: volumeSlider.activeFocus ? 2 : 0
            border.color: theme.ink
        }
    }
    Tool {
        id: muteTool
        objectName: "vinylBarMute"
        visible: root.showVolumeTool
        x: root.volumeLeft
        y: root.toolsTop
        enabled: !root.pendingSong
        symbol: root.volumeMuted ? "mute" : "volume"
        accessibleName: root.pageData.mute === true ? qsTr("Unmute") : qsTr("Mute")
        onTriggered: root.pageData.mute = !(root.pageData.mute === true)
        Keys.onUpPressed: if (root.slim) { volumePopup.open(); slimVolume.forceActiveFocus(Qt.TabFocusReason) }
        onActiveFocusChanged: if (root.slim) { if (activeFocus) { volumeClose.stop(); volumePopup.open() } else volumeClose.restart() }
        HoverHandler {
            id: muteHover
            enabled: root.slim
            onHoveredChanged: { if (hovered) { volumeClose.stop(); volumePopup.open() } else volumeClose.restart() }
        }
    }
    VolumeSlider {
        objectName: "vinylBarVolumeInline"
        // Left/Right adjust the slider; Up leaves it for the adjacent tool row.
        Keys.onUpPressed: event => {
            event.accepted = tvNav.titleTvMode && tvNav.focusInSection(muteTool, event.key, Qt.BacktabFocusReason)
        }
        visible: !root.slim
        x: root.volumeLeft + root.toolWidth + root.inlineVolumeGap
        y: root.toolsTop + (root.portraitLayout ? 5 : 3)
        width: root.inlineVolumeWidth
        height: 34
        enabled: !root.pendingSong
    }
    Popup {
        id: volumePopup
        objectName: "vinylBarVolumePopup"
        parent: muteTool
        x: muteTool.width - width + 4
        y: -height - 4
        width: 117; height: 34
        padding: 8
        closePolicy: Popup.CloseOnEscape
        background: Rectangle { radius: 12; color: "#f011151e"; border.width: 1; border.color: "#33ffffff" }
        HoverHandler { id: popupHover; onHoveredChanged: { if (hovered) volumeClose.stop(); else volumeClose.restart() } }
        VolumeSlider { id: slimVolume; objectName: "vinylBarVolumeSlider"; anchors.fill: parent }
    }
    Timer {
        id: volumeClose
        interval: 180
        onTriggered: if (!muteHover.hovered && !popupHover.hovered && !slimVolume.activeFocus && !muteTool.activeFocus) volumePopup.close()
    }
    Loader {
        x: root.minimiseLeft
        y: root.toolsTop
        active: root.slim
        sourceComponent: Component {
            Tool {
                objectName: "vinylBarMinimise"
                glyph: "down"
                accessibleName: qsTr("Minimise")
                ToolTip.text: accessibleName
                ToolTip.visible: hovered
                ToolTip.delay: 500
                onTriggered: root.minimiseRequested(activationFocusReason === Qt.MouseFocusReason)
            }
        }
    }
}
