import QtQuick
import QtQuick.Controls
import ".."

Item {
    id: root
    objectName: "vinylSongPage"
    required property var pageData
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
    property bool artistNavigationEnabled: false
    property string backLabel: "Back"
    property bool browseMode: false
    property bool videoFullscreen: false
    property bool directVideoLoading: false
    property bool videoControlsVisible: true
    signal videoFullscreenRequested()
    signal videoInteraction()
    signal playRequested()
    signal artistRequested(string name)
    readonly property string songTitle: pageData.playingTrack.title
    readonly property bool lyricsShown: pageData.lyricsShown
    readonly property bool autoNotes: pageData.autoNotes
    readonly property bool videoShown: pageData.videoShown || directVideoLoading
    readonly property bool videoLoading: directVideoLoading || (pageData.videoBusy === true && !pageData.videoShown)
    readonly property bool portraitVideo: narrowPortrait && videoShown
    property alias videoSurface: videoFrame
    readonly property bool compactLandscape: titleBarHeight > 0 && width > height && height <= 480
    readonly property bool stackedReaders: width < 720 && !compactLandscape
    readonly property real sideInset: Math.max(20, Math.min(54, width * 0.034))
    readonly property real sideGap: Math.max(18, Math.min(64, width * 0.034))
    property real titleBarHeight: 0
    property Item titleActionsHost: null
    property real contentBottomInset: 0
    // Some hosts size the page to the artwork stage and keep the player outside it.
    property real externalPlayerInset: 0
    readonly property real playerScrollOffset: songScroll.interactive ? songScroll.contentY : 0
    property real portraitPlayerHeight: 0
    readonly property bool portraitStage: portraitPlayerHeight > 0
    readonly property real portraitPlayerOffset: metadataGap + songMetadata.implicitHeight + 16
    readonly property real portraitToolsOffset: portraitPlayerOffset + portraitPlayerHeight + 12
    readonly property real portraitPlayerTop: coverTop + cardHeight + portraitPlayerOffset - playerScrollOffset
    readonly property real portraitToolsTop: coverTop + cardHeight + portraitToolsOffset
    property bool portraitAnnotationsSelected: false
    readonly property bool portraitNotesVisible: portraitStage && portraitAnnotationsSelected && annotationsShown
    onSongTitleChanged: portraitAnnotationsSelected = false
    onPageDataChanged: portraitAnnotationsSelected = false
    readonly property real viewportHeight: Math.max(0, height - contentBottomInset)
    readonly property real headerBottom: titleBarHeight || backAction.y + backAction.height
    readonly property real stageHeight: Math.max(0, viewportHeight - headerBottom)
    readonly property bool artworkBesideMetadata: compactLandscape && (width < 720 || stageHeight < 140)
    readonly property real artworkTop: stackedReaders ? headerBottom + 18 : 4
    readonly property real readerToolsTop: Math.max(0, titleBarHeight - artworkTop)
    readonly property real centerColumnWidth: Math.max(96, Math.min(540,
        stackedReaders ? width - 2 * sideInset : width * (artworkBesideMetadata ? 0.45 : 0.36)))
    // Keep the full desktop room's existing cover budget. Compact hosts without
    // track actions previously reserved 38 px less, and keep that larger cover.
    readonly property real coverReserve: titleBarHeight > 0 || browseMode || songActions.downloadSupported
        || songActions.canToggleSaved || songActions.canAddToPlaylist ? 168 : 130
    // The title block under the cover must also fit between the header and the player.
    readonly property real metadataLineHeight: titleMetrics.height + songMetadata.spacing + songByline.height
    readonly property real fitReserve: headerBottom + metadataGap + metadataLineHeight
    readonly property real portraitArtSpace: stageHeight - 18 - metadataGap
        - songMetadata.implicitHeight - portraitPlayerHeight - 80
    readonly property real portraitArtBudget: Math.max(0, portraitArtSpace - (lyricsShown ? 158 : 0))
    readonly property bool balancedPortrait: narrowPortrait && portraitStage && !videoShown
    readonly property real artworkAspect: pageData.playingEdition.id === "mounamela" ? 0.667 : 1
    readonly property real portraitStackChrome: portraitToolsOffset + lyricsHeading.height
    readonly property real closedPortraitArtHeight: Math.max(0, Math.min(
        (width - 2 * sideInset) / artworkAspect, stageHeight - portraitStackChrome))
    readonly property real openPortraitArtHeight: Math.max(0, Math.min(centerColumnWidth, portraitArtSpace - 158, 216))
    readonly property real closedPortraitTop: headerBottom + Math.max(0,
        (stageHeight - closedPortraitArtHeight - portraitStackChrome) / 2)
    // Drive the cover and its offset together; the HUD, pills and reader follow them.
    property real portraitLyricsProgress: lyricsShown ? 1 : 0
    Behavior on portraitLyricsProgress {
        enabled: root.balancedPortrait && root.visible
        NumberAnimation { duration: 220; easing.type: Easing.InOutCubic }
    }
    readonly property real centerWidth: balancedPortrait ? closedPortraitArtHeight
            + (openPortraitArtHeight - closedPortraitArtHeight) * portraitLyricsProgress
        : portraitStage ? Math.min(centerColumnWidth, portraitArtBudget, lyricsShown ? 216 : 324)
        : artworkBesideMetadata ? Math.max(0, Math.min(84, stageHeight - 12))
        : compactLandscape ? Math.max(0, Math.min(centerColumnWidth, viewportHeight - fitReserve))
        : Math.max(96, Math.min(centerColumnWidth,
            stackedReaders ? viewportHeight * 0.38 : viewportHeight - Math.max(coverReserve, fitReserve)))
    readonly property real cardHeight: centerWidth
    // The cover and the title block under it are centred together between the top
    // bar and the player; the viewport already ends above the player's gap.
    readonly property real stageBottom: viewportHeight
    readonly property real metadataGap: 10
    readonly property real coverTop: balancedPortrait ? closedPortraitTop
            + (artworkTop - closedPortraitTop) * portraitLyricsProgress
        : stackedReaders ? artworkTop
        : headerBottom + Math.max(0, (stageHeight - cardHeight
            - (artworkBesideMetadata ? 0 : metadataGap + songMetadata.implicitHeight)) / 2)
    // Match the shared TitlePageBar even when immersive video hides it.
    readonly property real portraitHeaderHeight: 76
    readonly property real videoTopLimit: portraitVideo
        ? Math.max(titleBarHeight, (portraitHeaderHeight + backAction.height) / 2)
        : titleBarHeight
    readonly property real videoFrameHeight: Math.max(0, Math.min(viewportHeight - videoTopLimit, width * 9 / 16))
    readonly property real centeredVideoTop: titleBarHeight + (viewportHeight - titleBarHeight - videoFrameHeight) / 2
    readonly property real readingTop: portraitStage ? portraitToolsTop + 52
        : stackedReaders ? room.y + room.height + 46
        : artworkTop + readerToolsTop + 42
    readonly property real readingHeight: Math.max(0, viewportHeight - readingTop - 8)
    readonly property real notesAreaX: stackedReaders ? width / 2 + sideGap / 2
        : (width + centerColumnWidth) / 2 + sideGap
    readonly property real readerWidth: root.narrowPortrait ? Math.max(0, width - 2 * sideInset) : stackedReaders
        ? Math.max(0, (width - 2 * sideInset - sideGap) / 2)
        : Math.max(0, Math.min(380, (width - centerColumnWidth) / 2 - sideInset - sideGap))
    readonly property bool canSavePlayingSong: !!pageData
        && typeof pageData.personalEnabled === "boolean"
        && typeof pageData.songIsSaved === "boolean"
        && typeof pageData.togglePlayingSongSaved === "function"
    readonly property bool canAddPlayingSongToPlaylist: !!pageData
        && typeof pageData.personalEnabled === "boolean"
        && typeof pageData.addPlayingSongToPlaylist === "function"
    readonly property bool canEnqueuePlayingSong: !!pageData
        && typeof pageData.enqueuePlayingSong === "function"
        && !!pageData.playingTrack && pageData.playingTrack.available !== false
    readonly property bool annotationsShown: lyricsShown && !videoShown
        && (pageData.activeNoteLine >= 0 || notesColumn.hasAutomaticNote)
    Connections {
        target: root.pageData
        ignoreUnknownSignals: true
        function onManualNoteLineChanged() {
            if (root.portraitStage && root.pageData.manualNoteLine >= 0)
                root.portraitAnnotationsSelected = true
        }
    }
    function activatePortraitLyrics() {
        if (root.portraitNotesVisible)
            root.portraitAnnotationsSelected = false
        else
            songActions.invokeCurrentSong("toggleLyrics")
    }
    function activatePortraitAnnotations(method) {
        if (method === "toggleNotes" && !root.portraitNotesVisible && root.annotationsShown) {
            root.portraitAnnotationsSelected = true
            return
        }
        root.portraitAnnotationsSelected = !root.portraitNotesVisible || root.pageData.manualNoteLine >= 0
        songActions.invokeCurrentSong(method)
    }
    signal backRequested
    signal albumRequested
    // The album under the song: the edition itself, or the real album when the
    // song was filed under a single or has none of its own.
    property bool albumOpenFailed: false
    readonly property var albumRef: root.pageData.playingAlbum || ({
        name: root.pageData.playingEdition.title || root.pageData.playingEdition.name || "",
        browseId: "", external: false})
    readonly property string recordingLabel: (pageData.playingEdition.sourceAlbum || {}).legacyDownloadedRecording
        ? qsTr("Downloaded music video audio") : ""
    readonly property alias automationFocusedObject: titleNav.automationActiveFocusIdentity
    signal tvPlaybackFocusRequested()
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: titleNav
        root: parent
        titleReady: true
        titlePrimary: songActions.playAction
    }
    Keys.onReleased: event => { if (titleNav.titleTvMode) titleNav.handleRelease(event) }
    Keys.onPressed: event => {
        if (root.videoFullscreen) return
        const from = titleNav.activeItem()
        event.accepted = titleNav.handleTitleArrow(event)
        if (event.accepted && event.key === Qt.Key_Down && from === titleNav.activeItem())
            root.tvPlaybackFocusRequested()
    }
    function focusBackControl() { backAction.focusControl(Qt.TabFocusReason); }
    Theme {
        id: theme
    }
    Rectangle {
        objectName: "vinylSongVideoStage"
        width: parent.width
        height: root.viewportHeight
        visible: root.videoShown
        color: "#000000"
    }
    BackAction {
        focusOnPointer: false
        visible: root.titleBarHeight === 0 && opacity > 0.01
        enabled: visible
        opacity: root.videoFullscreen && root.videoShown && !root.videoControlsVisible ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 140 } }
        id: backAction
        objectName: root.titleBarHeight === 0 ? "vinylSongBack" : ""
        x: root.videoShown && !root.portraitVideo ? 12 : theme.margin
        y: root.portraitVideo ? (root.portraitHeaderHeight - height) / 2 : root.videoShown ? root.centeredVideoTop + 12 : 4
        z: root.videoShown ? 20 : 0
        label: root.backLabel
        width: Math.max(92, implicitWidth)
        height: 44
        Keys.onReturnPressed: root.backRequested()
        Keys.onEnterPressed: root.backRequested()
        onTriggered: root.backRequested()
        Rectangle {
            objectName: "vinylSongBackScrim"
            anchors.fill: parent
            visible: root.videoShown && !root.portraitVideo
            z: -1
            radius: 10
            color: "#b3000000"
        }
    }
    VinylSongActionMenu {
        id: songActions
        objectName: "vinylSongPageActions"
        x: root.width - width - (root.videoShown ? 12 : theme.margin)
        y: root.videoShown ? backAction.y : root.titleBarHeight + (root.width < 560 ? 56 : 9)
        z: 20
        opacity: root.videoFullscreen && root.videoShown && !root.videoControlsVisible ? 0 : 1
        visible: opacity > 0.01
        enabled: visible
        Behavior on opacity { NumberAnimation { duration: 140 } }
        playHost: browsePlayHost
        playlistHost: songPlaylistHost
        // Download and Like live on the full player bar.
        showTrackActions: false
        showCollections: false
        keepTrackActionSlots: true
        lyricsHost: lyricsHeading
        notesHost: notesHeading
        songData: root.pageData
        showPlay: root.browseMode
        showReaderTools: true
        showLyricsTools: !root.videoShown
        portraitReaderTools: root.portraitStage
        lyricsSelected: root.lyricsShown && !root.portraitNotesVisible
        annotationsSelected: root.portraitStage ? root.portraitNotesVisible
            : !!root.pageData.autoNotes && root.pageData.manualNoteLine < 0 && root.lyricsShown
        lyricsAction: root.portraitStage ? root.activatePortraitLyrics : null
        annotationsAction: root.portraitStage ? root.activatePortraitAnnotations : null
        videoFullscreen: root.videoFullscreen
        onPlayRequested: root.playRequested()
        onVideoFullscreenRequested: { root.videoInteraction(); root.videoFullscreenRequested(); }
        onVideoRequested: { root.videoInteraction(); root.pageData.toggleVideo(); }
    }
    Row {
        id: songCollectionHost
        objectName: "vinylSongHeaderActions"
        parent: root.titleActionsHost && !root.videoShown ? root.titleActionsHost : root
        x: parent === root ? root.width - width - theme.margin : 0
        y: parent === root ? backAction.y + (backAction.height - height) / 2 : (parent.height - height) / 2
        height: 34
        spacing: songActions.spacing
        visible: !root.videoShown
        Item {
            id: browsePlayHost
            width: visible ? 34 : 0
            height: 34
            visible: root.browseMode && !root.videoShown
        }
        Item {
            id: songPlaylistHost
            objectName: "vinylSongPlaylistActions"
            width: songActions.playlistWidth
            height: 34
        }
    }
    Flickable {
        id: songScroll
        objectName: "vinylSongDetailsScroll"
        width: root.width
        height: root.height + root.externalPlayerInset
        contentWidth: width
        contentHeight: recordingCredits.populated ? recordingCredits.y + recordingCredits.height + 44 : height
        interactive: recordingCredits.populated && !root.videoShown
        boundsBehavior: Flickable.StopAtBounds
        clip: interactive
        ScrollGlide { flick: songScroll }
        ScrollBar.vertical: HouseScrollBar { flick: songScroll; visible: songScroll.interactive }

        VinylLinerNotes {
            id: recordingCredits
            objectName: "vinylRecordingCredits"
            x: (parent.width - width) / 2
            y: songScroll.height + 12
            width: Math.max(0, Math.min(880, root.width - 2 * root.sideInset))
            active: root.visible && !root.videoShown
            kind: "song"
            query: {
                const e = root.pageData.playingEdition;
                const t = root.pageData.playingTrack;
                const artist = t.artists?.[0] || e.artists?.[0];
                if (e.origin !== "youtube-music" || !artist || !t.title || !t.seconds) return null;
                const sourceTrack = t.id && e.sourceAlbum?.tracks?.find(row => row.id === t.id);
                return {artist: artist, title: t.title, seconds: t.seconds,
                        explicit: t.explicit === true || sourceTrack?.explicit === true,
                        album: t.albumName || root.pageData.playingAlbum?.name || ""};
            }
            onKeyChanged: songScroll.contentY = 0
            onActiveChanged: if (!active) songScroll.contentY = 0
        }
    }
    Item {
        id: room
        parent: songScroll.contentItem
        width: parent.width
        visible: !(root.videoFullscreen && root.videoShown && !root.portraitVideo)
        height: root.videoShown ? root.videoFrameHeight
            : root.portraitStage ? root.viewportHeight
            : root.stackedReaders ? poster.y + poster.height + root.metadataGap + songMetadata.height + 8
            : root.viewportHeight
        y: root.portraitVideo ? Math.max(root.videoTopLimit, root.centeredVideoTop)
            : root.videoShown ? root.centeredVideoTop : 0
        Item {
            id: poster
            objectName: "vinylSongPoster"
            x: root.artworkBesideMetadata && !root.videoShown ? (root.width - root.centerColumnWidth) / 2
                : (root.width - width) / 2
            y: root.videoShown ? 0 : root.coverTop
            width: root.videoShown ? root.videoFrameHeight * 16 / 9
                : root.cardHeight * root.artworkAspect
            height: root.videoShown ? root.videoFrameHeight : root.cardHeight
            Rectangle {
                anchors.fill: parent
                radius: 18
                color: theme.glassTint
                visible: !root.videoShown
            }
            Text {
                anchors.centerIn: parent
                text: "♪"
                font.pixelSize: parent.height * 0.24
                color: theme.inkDimmer
                visible: !root.videoShown && !root.pageData.playingEdition.cover
            }
            RoundedPosterImage {
                objectName: "vinylSongArtwork"
                anchors.fill: parent
                radius: 18
                sources: root.pageData.playingEdition.cover
                    ? [root.pageData.artwork(root.pageData.playingEdition.cover)] : []
                visible: !root.videoShown
            }
            KeyboardAction {
                objectName: "vinylSongOpenAlbumFromCover"
                focusOnPointer: false
                anchors.fill: parent
                accessibleName: root.albumOpenFailed ? qsTr("Retry opening album") : qsTr("Open album")
                visible: !root.videoShown
                enabled: !root.videoShown
                onTriggered: root.albumRequested()
                Loader {
                    active: root.albumOpenFailed && parent.visible
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 8
                    width: 25
                    height: width
                    sourceComponent: VinylFeedbackBadge {
                        revealed: true
                        symbol: "retry"
                        focusEnabled: false
                        pointerEnabled: false
                        Accessible.ignored: true
                    }
                }
            }
            Rectangle {
                objectName: "vinylSongVideoLoading"
                parent: root.directVideoLoading ? videoFrame : poster
                anchors.centerIn: parent
                width: 56; height: 56; radius: 28
                color: Qt.rgba(0, 0, 0, 0.45)
                visible: root.videoLoading
                z: 5
                BusyIndicator {
                    anchors.centerIn: parent
                    width: 32; height: 32
                    running: parent.visible
                    palette.dark: "#ffffff"
                }
            }
            Item {
                id: videoFrame
                objectName: "vinylSongVideoFrame"
                anchors.fill: parent
                visible: root.videoShown
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                }
                MouseArea {
                    objectName: "vinylSongVideoPointer"
                    anchors.fill: parent
                    z: 1000
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onEntered: root.videoInteraction()
                    onPositionChanged: root.videoInteraction()
                    onClicked: root.videoInteraction()
                }
            }
            Column {
                id: songMetadata
                visible: !root.videoShown
                objectName: "vinylSongMetadata"
                x: root.artworkBesideMetadata ? parent.width + root.metadataGap : (parent.width - width) / 2
                y: root.artworkBesideMetadata
                    ? root.headerBottom - poster.y + Math.max(0, (root.stageHeight - implicitHeight) / 2)
                    : parent.height + root.metadataGap
                width: root.artworkBesideMetadata
                    ? Math.max(0, root.centerColumnWidth - parent.width - root.metadataGap) : root.centerColumnWidth
                spacing: 4
                Text {
                    id: songTitleText
                    objectName: "vinylSongTitle"
                    width: parent.width
                    text: root.songTitle
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: root.compactLandscape ? 24 : root.stackedReaders ? 28 : 30
                    maximumLineCount: root.narrowPortrait ? 2147483647
                        : (root.stackedReaders || root.stageHeight >= root.metadataLineHeight
                           + titleMetrics.height + (root.artworkBesideMetadata ? 0 : root.cardHeight + root.metadataGap) ? 2 : 1)
                    elide: root.narrowPortrait ? Text.ElideNone : Text.ElideRight
                    wrapMode: Text.Wrap
                    horizontalAlignment: root.artworkBesideMetadata ? Text.AlignLeft : Text.AlignHCenter
                }
                FontMetrics {
                    id: titleMetrics
                    font: songTitleText.font
                }
                TextMetrics {
                    id: artistNameMetrics
                    text: songArtists.displayedNames.join(" · ")
                    font.family: theme.ui
                    font.pixelSize: 14
                }
                Item {
                    id: songByline
                    width: parent.width
                    height: Math.max(24, songIdentity.implicitHeight)
                    Row {
                        id: songIdentity
                        anchors.horizontalCenter: root.artworkBesideMetadata ? undefined : parent.horizontalCenter
                        spacing: 6
                        VinylArtistLinks {
                            id: songArtists
                            objectName: "vinylSongArtist"
                            width: Math.min(songMetadata.width * 0.55, artistNameMetrics.advanceWidth)
                            visible: width > 0
                            names: root.pageData.playingTrack.artists || root.pageData.playingEdition.artists || (root.pageData.playingEdition.sourceAlbum && root.pageData.playingEdition.sourceAlbum.artists) || []
                            fallbackName: root.pageData.playingEdition.artist
                            navigationEnabled: root.artistNavigationEnabled
                            fontSize: 14
                            onArtistRequested: name => root.artistRequested(name)
                        }
                        Text {
                            visible: songArtists.visible && songAlbum.visible
                            text: "\u00b7"
                            color: theme.inkDimmer
                            font.family: theme.ui
                            font.pixelSize: 13
                        }
                        KeyboardAction {
                            id: songAlbum
                            objectName: "vinylSongAlbum"
                            width: Math.min(albumLabel.implicitWidth,
                                Math.max(0, songMetadata.width - songArtists.width - (songArtists.visible ? 20 : 0)))
                            height: 24
                            visible: width > 0
                            enabled: !root.recordingLabel && (!root.albumRef.external || root.albumRef.browseId.length > 0)
                            focusOnPointer: false
                            accessibleName: root.recordingLabel || (root.albumOpenFailed ? qsTr("Retry opening album %1").arg(albumLabel.text)
                                : qsTr("Open album %1").arg(albumLabel.text))
                            onTriggered: root.albumRequested()
                            Text {
                                id: albumLabel
                                anchors.fill: parent
                                text: root.recordingLabel || root.albumRef.name
                                color: songAlbum.hovered ? theme.ink : theme.inkDim
                                font.family: theme.ui
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
        Item {
            id: lyricsHeading
            objectName: "vinylSongLyricsHeading"
            x: root.portraitStage ? (root.width - width - notesHeading.width - songActions.spacing) / 2
                : root.stackedReaders ? root.sideInset
                : (root.width - root.centerColumnWidth) / 2 - root.sideGap - width
            y: root.portraitStage ? root.portraitToolsTop
                : root.stackedReaders ? root.readingTop - 42 : root.artworkTop + root.readerToolsTop
            width: songActions.lyricsWidth
            height: root.portraitStage ? 44 : 34
            visible: !root.videoShown
        }
        Item {
            id: notesHeading
            objectName: "vinylSongNotesHeading"
            x: root.portraitStage ? lyricsHeading.x + lyricsHeading.width + songActions.spacing : root.notesAreaX
            y: lyricsHeading.y
            width: songActions.notesWidth
            height: lyricsHeading.height
            visible: !root.videoShown
        }
        VinylLyricsColumn {
            x: root.sideInset
            y: root.readingTop - room.y
            width: root.readerWidth
            height: root.readingHeight
            pageData: root.pageData
            showSourceCredit: false
            visible: root.lyricsShown && pageData.hasLyrics && !root.videoShown && width > 0
                && (root.portraitStage ? !root.portraitNotesVisible : !root.narrowPortrait || !root.annotationsShown)
        }
        VinylNotesColumn {
            id: notesColumn
            x: root.narrowPortrait ? root.sideInset : root.notesAreaX
            y: root.readingTop - room.y
            width: root.readerWidth
            height: root.readingHeight
            pageData: root.pageData
            inlineAttribution: false
            visible: root.annotationsShown && width > 0 && (!root.portraitStage || root.portraitNotesVisible)
        }
    }
    states: State {
        name: "videoFullscreen"
        // The runtime enters this mode on phones too, but portrait keeps its fitted picture.
        when: root.videoFullscreen && root.videoShown && !root.portraitVideo
        ParentChange {
            target: videoFrame
            parent: root
        }
        PropertyChanges {
            videoFrame.z: 10
        }
    }

}
