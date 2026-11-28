import QtQuick
import QtQuick.Controls
import ".."

Item {
    id: root
    objectName: "vinylSongPage"
    required property var pageData
    property bool artistNavigationEnabled: false
    property string backLabel: "Back"
    property bool browseMode: false
    property bool videoFullscreen: false
    property bool videoControlsVisible: true
    signal videoFullscreenRequested()
    signal videoInteraction()
    signal playRequested()
    signal artistRequested(string name)
    readonly property string songTitle: pageData.playingTrack.title
    readonly property bool lyricsShown: pageData.lyricsShown
    readonly property bool autoNotes: pageData.autoNotes
    readonly property bool videoShown: pageData.videoShown
    property alias videoSurface: videoFrame
    readonly property bool stackedReaders: width < 720
    readonly property real sideInset: Math.max(20, Math.min(54, width * 0.034))
    readonly property real sideGap: Math.max(18, Math.min(64, width * 0.034))
    property real titleBarHeight: 0
    property Item titleActionsHost: null
    property real contentBottomInset: 0
    readonly property real viewportHeight: Math.max(0, height - contentBottomInset)
    readonly property real headerBottom: titleBarHeight || backAction.y + backAction.height
    readonly property real artworkTop: stackedReaders ? headerBottom + 18 : 4
    readonly property real readerToolsTop: Math.max(0, titleBarHeight - artworkTop)
    readonly property real centerColumnWidth: Math.max(96, Math.min(540,
        stackedReaders ? width - 2 * sideInset : width * 0.36))
    // Keep the full desktop room's existing cover budget. Compact hosts without
    // track actions previously reserved 38 px less, and keep that larger cover.
    readonly property real coverReserve: titleBarHeight > 0 || browseMode || songActions.downloadSupported
        || songActions.canToggleSaved || songActions.canAddToPlaylist ? 168 : 130
    readonly property real centerWidth: Math.max(96, Math.min(centerColumnWidth,
        stackedReaders ? viewportHeight * 0.38 : viewportHeight - coverReserve))
    readonly property real cardHeight: centerWidth
    // The desktop viewport already ends 14 px above the player in its quiet state.
    // Keep the viewport's extra clearance if status controls are present.
    readonly property real actionInset: Math.max(24, Math.min(40, width * 28 / 1280)) - 14
    readonly property real stageBottom: viewportHeight - actionInset - trackActions.height
    readonly property real coverTop: stackedReaders ? artworkTop
        : (headerBottom + stageBottom - cardHeight) / 2
    readonly property real videoFrameHeight: Math.max(0, Math.min(viewportHeight - titleBarHeight, width * 9 / 16))
    readonly property real readingTop: stackedReaders
        ? room.y + room.height + 46
        : artworkTop + readerToolsTop + 42
    readonly property real readingHeight: Math.max(0, viewportHeight - readingTop - 8)
    readonly property real notesAreaX: stackedReaders ? width / 2 + sideGap / 2
        : (width + centerColumnWidth) / 2 + sideGap
    readonly property real readerWidth: stackedReaders
        ? Math.max(0, (width - 2 * sideInset - sideGap) / 2)
        : Math.max(0, Math.min(380, (width - centerColumnWidth) / 2 - sideInset - sideGap))
    readonly property var displayedGeniusNotes: {
        if (!notesColumn.visible)
            return [];
        return notesColumn.shownNotes.filter(note => note && note.source === "genius");
    }
    readonly property var annotationSources: {
        var result = [];
        for (var i = 0; i < displayedGeniusNotes.length; ++i) {
            var url = notesColumn.safeGeniusUrl(displayedGeniusNotes[i].sourceUrl);
            if (url.length && result.indexOf(url) < 0)
                result.push(url);
        }
        return result;
    }
    readonly property string annotationSourceUrl: {
        if (annotationSources.length)
            return annotationSources[0];
        if (pageData.annotationsStatus === "ready" && pageData.annotationCount > 0
                && /^[1-9][0-9]*$/.test(String(pageData.geniusSongId)))
            return "https://genius.com/songs/" + pageData.geniusSongId;
        return "";
    }
    readonly property var annotationContributors: {
        var result = [], seen = {};
        for (var i = 0; i < displayedGeniusNotes.length; ++i) {
            var authors = displayedGeniusNotes[i].authors || [];
            for (var j = 0; j < authors.length; ++j) {
                var author = authors[j];
                if (!author || typeof author.name !== "string" || !author.name.trim())
                    continue;
                var name = author.name.trim();
                var key = author.id !== undefined && author.id !== null && String(author.id).length
                    ? JSON.stringify(["id", String(author.id)]) : JSON.stringify(["name", name]);
                if (seen[key])
                    continue;
                seen[key] = true;
                result.push({ name: name, id: author.id, url: author.url || "" });
            }
        }
        return result;
    }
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
    signal backRequested
    signal albumRequested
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
        x: root.videoShown ? 12 : theme.margin
        y: root.videoShown ? root.titleBarHeight + (root.viewportHeight - root.titleBarHeight - root.videoFrameHeight) / 2 + 12 : 4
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
            visible: root.videoShown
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
        collectionHost: songCollectionHost
        playHost: browsePlayHost
        personalHost: songPersonalHost
        playlistHost: songPlaylistHost
        keepTrackActionSlots: true
        lyricsHost: lyricsHeading
        notesHost: notesHeading
        songData: root.pageData
        showPlay: root.browseMode
        showReaderTools: true
        showLyricsTools: !root.videoShown
        videoFullscreen: root.videoFullscreen
        onPlayRequested: root.playRequested()
        onVideoFullscreenRequested: { root.videoInteraction(); root.videoFullscreenRequested(); }
        onVideoRequested: { root.videoInteraction(); root.pageData.toggleVideo(); }
    }
    Item {
        id: songCollectionHost
        objectName: "vinylSongCollectionActions"
        parent: root.titleActionsHost && !root.videoShown ? root.titleActionsHost : root
        x: parent === root ? root.width - width - theme.margin : 0
        y: parent === root ? backAction.y + (backAction.height - height) / 2 : (parent.height - height) / 2
        width: songActions.collectionWidth
        height: 34
        visible: !root.videoShown
    }
    Item {
        id: room
        width: parent.width
        visible: !(root.videoFullscreen && root.videoShown)
        height: root.videoShown ? root.videoFrameHeight
            : root.stackedReaders ? trackActions.y + trackActions.height + 44 : root.viewportHeight
        y: root.videoShown ? root.titleBarHeight + (root.viewportHeight - root.titleBarHeight - height) / 2
            : 0
        Item {
            id: poster
            objectName: "vinylSongPoster"
            x: (root.width - width) / 2
            y: root.videoShown ? 0 : root.coverTop
            width: root.videoShown ? root.videoFrameHeight * 16 / 9
                : root.cardHeight * (root.pageData.playingEdition.id === "mounamela" ? 0.667 : 1)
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
                accessibleName: "Open album"
                visible: !root.videoShown
                enabled: !root.videoShown
                onTriggered: root.albumRequested()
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
                    onDoubleClicked: {
                        root.videoInteraction()
                        root.videoFullscreenRequested()
                    }
                }
            }
            Rectangle {
                objectName: "vinylSongMetadataBand"
                visible: songMetadata.visible && songMetadata.overArtwork
                anchors.bottom: parent.bottom
                width: parent.width
                height: songMetadata.height + 24
                bottomLeftRadius: 18
                bottomRightRadius: 18
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.16; color: "#b3000000" }
                    GradientStop { position: 1; color: "#cc000000" }
                }
            }
            Column {
                id: songMetadata
                readonly property bool overArtwork: !root.stackedReaders
                    && poster.y + poster.height + 10 + implicitHeight + 8 > root.stageBottom
                visible: !root.videoShown
                objectName: "vinylSongMetadata"
                x: (parent.width - width) / 2
                y: overArtwork ? parent.height - height - 6 : parent.height + 10
                width: root.stackedReaders ? root.centerColumnWidth : parent.width - 16
                spacing: 4
                Text {
                    objectName: "vinylSongTitle"
                    width: parent.width
                    text: root.songTitle
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: root.stackedReaders ? 28 : 30
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }
                TextMetrics {
                    id: artistNameMetrics
                    text: songArtists.displayedNames.join(" · ")
                    font.family: theme.ui
                    font.pixelSize: 14
                }
                Item {
                    width: parent.width
                    height: Math.max(24, songIdentity.implicitHeight)
                    Row {
                        id: songIdentity
                        anchors.horizontalCenter: parent.horizontalCenter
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
                            focusOnPointer: false
                            accessibleName: qsTr("Open album %1").arg(albumLabel.text)
                            onTriggered: root.albumRequested()
                            Text {
                                id: albumLabel
                                anchors.fill: parent
                                text: root.pageData.playingEdition.title || root.pageData.playingEdition.name || ""
                                color: theme.inkDim
                                font.family: theme.ui
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
        Row {
            id: trackActions
            objectName: "vinylSongTrackActions"
            anchors.horizontalCenter: parent.horizontalCenter
            width: implicitWidth
            height: 34
            y: root.stackedReaders ? poster.y + songMetadata.y + songMetadata.height + 4 : root.stageBottom
            visible: !root.videoShown
            spacing: songActions.spacing
            Item {
                id: songPersonalHost
                objectName: "vinylSongPersonalActions"
                width: songActions.personalWidth
                height: trackActions.height
            }
            Item {
                id: songPlaylistHost
                objectName: "vinylSongPlaylistActions"
                width: songActions.playlistWidth
                height: trackActions.height
            }
            VinylSourceAttribution {
                objectName: "vinylSongSources"
                compact: true
                popupAvoidItem: poster
                lyricsSourceUrl: root.pageData.lyricsSource === "lrclib" ? "https://lrclib.net" : ""
                annotationSourceUrl: root.annotationSourceUrl
                annotationSources: root.annotationSources
                contributors: root.annotationContributors
                contextKey: JSON.stringify([root.pageData.readingContextKey,
                    root.pageData.lyricsDocumentId, notesColumn.shownLineIndex])
            }
        }
        Item {
            id: browsePlayHost
            anchors.right: trackActions.left
            anchors.rightMargin: songActions.spacing
            y: trackActions.y
            width: trackActions.height
            height: trackActions.height
            visible: root.browseMode && !root.videoShown
        }
        Item {
            id: lyricsHeading
            objectName: "vinylSongLyricsHeading"
            x: root.stackedReaders ? root.sideInset
                : (root.width - root.centerColumnWidth) / 2 - root.sideGap - width
            y: root.stackedReaders ? root.readingTop - 42 : root.artworkTop + root.readerToolsTop
            width: songActions.lyricsWidth
            height: 34
            visible: !root.videoShown
        }
        Item {
            id: notesHeading
            objectName: "vinylSongNotesHeading"
            x: root.notesAreaX
            y: lyricsHeading.y
            width: songActions.notesWidth
            height: 34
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
        }
        VinylNotesColumn {
            id: notesColumn
            x: root.notesAreaX
            y: root.readingTop - room.y
            width: root.readerWidth
            height: root.readingHeight
            pageData: root.pageData
            inlineAttribution: false
            visible: root.lyricsShown && !root.videoShown
                && (pageData.activeNoteLine >= 0 || notesColumn.hasAutomaticNote) && width > 0
        }
    }
    states: State {
        name: "videoFullscreen"
        when: root.videoFullscreen && root.videoShown
        ParentChange {
            target: videoFrame
            parent: root
        }
        PropertyChanges {
            videoFrame.z: 10
        }
    }

}
