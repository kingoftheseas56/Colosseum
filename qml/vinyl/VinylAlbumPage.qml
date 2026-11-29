import QtQuick
import QtQuick.Controls
import ".."
import "../collections" as CollectionsUi
import "../CollectionsReferences.js" as CollectionsReferences

Flickable {
    id: root
    objectName: "vinylAlbumPage"
    required property var pageData
    required property Item backdrop
    property bool opening: false
    property bool artistNavigationEnabled: true
    property bool shuffleEnabled: true
    property bool saveEnabled: true
    property bool scrollbarVisible: true
    readonly property int trackCount: pageData.tracks.length
    readonly property var sourceAlbum: pageData && pageData.shownEdition
        ? pageData.shownEdition.sourceAlbum : null
    readonly property bool partialPlaylist: !!sourceAlbum
        && String(sourceAlbum.type || "").toLowerCase() === "playlist"
        && sourceAlbum.complete === false
    readonly property bool playlistHasMore: !!pageData
        && typeof pageData.playlistHasMore !== "undefined" && !!pageData.playlistHasMore
    readonly property bool playlistPageLoading: !!pageData
        && typeof pageData.playlistPageLoading !== "undefined" && !!pageData.playlistPageLoading
    readonly property string playlistPageError: !!pageData
        && typeof pageData.playlistPageError !== "undefined"
        ? String(pageData.playlistPageError || "") : ""
    readonly property bool showPlaylistMore: playlistHasMore || playlistPageLoading
        || playlistPageError.length > 0
    readonly property string shownEditionId: pageData.shownEditionId
    readonly property bool discSwitchVisible: pageData.shownEdition.discs.length > 1
    readonly property string currentSectionKey: sidebar.currentIndex >= 0 ? sidebar.visibleRows[sidebar.currentIndex].key : ""
    readonly property real inset: Math.max(54, (width - 1280) / 2)
    readonly property real usable: width - 2 * inset
    readonly property real albumMetadataHeight: albumTitle.height + albumArtist.height
        + albumFacts.height + albumActionsRow.height + albumInfoColumn.spacing * 4
    // The dock and player bar float over the page bottom (contentEndPadding is their footprint),
    // so the info column measures against what stays visible above them. Agent 0 2026-11-29: nothing
    // may sit under the dock at first load, so on short windows the cover gives up scale (floor 220;
    // it stays 320-440 wherever that already fits) and the title keeps its size.
    readonly property real visibleHeight: Math.max(0, height - contentEndPadding)
    readonly property real albumTextBlockHeight: albumTitle.height + albumArtist.height + albumFacts.height
        + albumActionsRow.height + 4 * albumInfoColumn.spacing
    readonly property real coverSize: Math.min(440, albumInfoColumn.width,
        Math.max(220, visibleHeight - heroContentTop - 24 - albumTextBlockHeight))
    property real titleBarHeight: 0
    readonly property real heroContentTop: titleBarHeight + 24
    readonly property bool albumDetailsFit: albumInfoColumn.height + 48 + titleBarHeight <= visibleHeight
    readonly property bool trackSaveAvailable: !!pageData
        && typeof pageData.personalEnabled === "boolean"
        && typeof pageData.shownTrackRow === "function"
        && typeof pageData.songSaved === "function"
        && typeof pageData.toggleSongSaved === "function"
    readonly property bool trackPlaylistAvailable: !!pageData
        && typeof pageData.personalEnabled === "boolean"
        && typeof pageData.shownTrackRow === "function"
        && typeof pageData.addRowsToPlaylist === "function"
    readonly property bool albumPlaylistAvailable: !!pageData
        && typeof pageData.personalEnabled === "boolean"
        && typeof pageData.shownAlbumRows === "function"
        && typeof pageData.addRowsToPlaylist === "function"
    property bool tankorentEnabled: false
    readonly property bool tankorentAvailable: tankorentEnabled && !!sourceAlbum
        && ["song", "playlist"].indexOf(String(sourceAlbum.type || "").toLowerCase()) < 0
        && !!pageData.shownEdition.artist && !!pageData.shownEdition.name
    signal tankorentRequested(Item invoker)
    // Keys ("artist|title", lower-cased) of albums already downloaded through Tankorent. The host
    // fills it from the download ledger. A downloaded album that was imported into the library is a
    // local release, so its files (downloadedPaths, lower-case, "/") identify it as well.
    property var downloadedAlbumKeys: []
    property var downloadedPaths: []
    function downloadedPathKey(path) { return String(path || "").replace(/\\/g, "/").toLowerCase(); }
    function downloadedKey(artist, title) {
        return (String(artist || "") + "|" + String(title || "")).replace(/\s+/g, " ").trim().toLowerCase();
    }
    readonly property bool albumDownloaded: tankorentAvailable && (
        (pageData.shownEdition.origin === "local" && (pageData.shownEdition.discs || []).some(disc =>
            (disc || []).some(track => downloadedPaths.indexOf(downloadedPathKey(track.localPath)) >= 0)))
        || downloadedAlbumKeys.indexOf(downloadedKey(
               (pageData.shownEdition.artists || []).join(", ") || pageData.shownEdition.artist,
               pageData.shownEdition.name)) >= 0)
    readonly property bool personalTrackActionsVisible: trackSaveAvailable || trackPlaylistAvailable
    readonly property real personalTrackActionsWidth: personalTrackActionsVisible ? 80 : 0
    readonly property var albumActionModel: {
        var actions = ["Play", "Shuffle", "Save"];
        if (queueActionsEnabled && pageData && typeof pageData.enqueueAlbum === "function")
            actions.push("Next", "Queue");
        if (albumPlaylistAvailable) actions.push("Playlist");
        return actions;
    }
    component AlbumIconAction: KeyboardAction {
        property bool primary: false
        focusOnPointer: false
        width: albumActionsRow.buttonSize
        height: albumActionsRow.buttonSize
        focusPrimary: primary
        ToolTip.text: accessibleName
        ToolTip.visible: hovered
        ToolTip.delay: 500
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: parent.primary ? theme.gold : theme.glassTint
            border.color: theme.edge
        }
    }
    signal videoRequested(int track)
    signal songRequested(int track)
    property bool songNavigationEnabled: false
    property bool queueActionsEnabled: false
    function focusPrimaryControl() {
        var play = albumActions.itemAt(0);
        if (play) play.forceActiveFocus(Qt.TabFocusReason);
    }
    function personalRowForTrack(index) {
        if (!trackSaveAvailable && !trackPlaylistAvailable) return null;
        return pageData.shownTrackRow(index);
    }
    function hasPersonalRow(row) {
        return row !== null && row !== undefined;
    }
    function trackIsSaved(row) {
        return trackSaveAvailable && hasPersonalRow(row) ? !!pageData.songSaved(row) : false;
    }
    function albumRowsForPlaylist() {
        return albumPlaylistAvailable ? pageData.shownAlbumRows() : [];
    }
    function trackCountFact() {
        var loaded = pageData.totalTracks(pageData.shownEdition);
        if (partialPlaylist) {
            var total = sourceAlbum.totalTracks;
            var totalLabel = typeof total === "number" && total >= loaded ? String(total) : "?";
            return loaded + " / " + totalLabel + " tracks";
        }
        return loaded + (loaded === 1 ? " track" : " tracks")
            + (sourceAlbum && sourceAlbum.omittedTracks > 0 ? " · " + sourceAlbum.omittedTracks + " unavailable" : "");
    }
    clip: true
    contentWidth: width
    property real contentEndPadding: 0
    contentHeight: sections.y + sections.height + Math.max(height * 0.85, contentEndPadding)
    boundsBehavior: Flickable.StopAtBounds
    interactive: !opening
    Keys.onPressed: event => {
        if (opening) return;
        var target = contentY;
        if (event.key === Qt.Key_PageDown) target += height * 0.8;
        else if (event.key === Qt.Key_PageUp) target -= height * 0.8;
        else if (event.key === Qt.Key_Home) target = 0;
        else if (event.key === Qt.Key_End) target = contentHeight - height;
        else return;
        cancelFlick();
        contentY = Math.max(0, Math.min(Math.max(0, contentHeight - height), target));
        event.accepted = true;
    }
    Theme {
        id: theme
    }
    ScrollGlide {
        flick: root
    }
    ScrollBar.vertical: HouseScrollBar {
        visible: root.scrollbarVisible
        flick: root
    }
    Connections {
        target: root.pageData
        function onEditionSelected() {
            root.contentY = 0;
        }
    }
    BusyIndicator {
        objectName: "vinylAlbumLoadingIndicator"
        x: (root.width - width) / 2
        y: root.contentY + (root.height - height) / 2
        running: root.opening && visible
        visible: root.opening
    }
    Item {
        id: hero
        visible: !root.opening
        x: root.inset
        width: root.usable
        height: Math.max(root.height, root.titleBarHeight + Math.max(trackList.height + 30, albumInfoColumn.height + 48))
        Column {
            id: albumInfoColumn
            y: root.albumDetailsFit
                ? Math.min(Math.max(root.heroContentTop, root.contentY + root.heroContentTop),
                           Math.max(root.heroContentTop, hero.height - height - 20))
                : root.heroContentTop
            width: root.usable * 0.4
            spacing: 14
            RoundedPosterImage {
                objectName: "vinylAlbumCover"
                width: root.coverSize
                height: width
                radius: 18
                sources: root.pageData.shownEdition.cover ? [root.pageData.artwork(root.pageData.shownEdition.cover)] : []
            }
            Text {
                id: albumTitle
                objectName: "vinylAlbumTitle"
                width: parent.width
                text: root.pageData.shownEdition.name
                color: theme.ink
                font.family: theme.display
                font.pixelSize: Math.min(44, root.height * 0.067)
                wrapMode: Text.WordWrap
            }
            VinylArtistLinks {
                id: albumArtist
                objectName: "vinylAlbumArtist"
                width: parent.width
                height: implicitHeight
                navigationEnabled: root.artistNavigationEnabled
                names: root.pageData.shownEdition.artists
                    || (root.pageData.shownEdition.sourceAlbum
                        ? root.pageData.shownEdition.sourceAlbum.artists : [])
                    || []
                fallbackName: root.pageData.shownEdition.artist
                fontSize: 16
                onArtistRequested: name => root.pageData.artistRequested(name)
            }
            Text {
                id: albumFacts
                objectName: "vinylAlbumFacts"
                text: [root.pageData.shownEdition.year, root.pageData.shownEdition.origin === "local" ? "Local release" : (root.pageData.shownEdition.sourceAlbum || {}).type || "Album", root.trackCountFact(), root.pageData.shownEdition.length].filter(function(value) { return !!value; }).join(" · ")
                width: parent.width
                wrapMode: Text.WordWrap
                color: theme.inkDimmer
                font.family: theme.ui
                font.pixelSize: 12
            }
            Item {
                id: albumActionsRow
                objectName: "vinylAlbumActions"
                width: parent.width
                height: iconGrid.y + iconGrid.height
                readonly property int buttonSize: 42
                readonly property int spacing: 10
                readonly property int iconCount: root.albumActionModel.length + (root.tankorentAvailable ? 1 : 0)
                readonly property int step: buttonSize + spacing
                readonly property bool wrapped: collectionsAction.implicitWidth + iconCount * step > width
                readonly property int capacity: Math.max(1, Math.floor((width + spacing) / step))

                CollectionsUi.AddToCollectionsButton {
                    id: collectionsAction
                    objectName: "vinylAlbumAddToCollections"
                    width: Math.max(implicitWidth, albumActionsRow.wrapped ? iconGrid.width : 0)
                    height: albumActionsRow.buttonSize
                    reference: CollectionsReferences.album(root.pageData)
                }
                Grid {
                    id: iconGrid
                    // Keep the wide pill intact. When it can't sit beside the icons,
                    // let it span the grid instead of pushing a few icons onto a tail row.
                    x: albumActionsRow.wrapped ? 0 : collectionsAction.width + spacing
                    y: albumActionsRow.wrapped ? collectionsAction.height + spacing : 0
                    spacing: albumActionsRow.spacing
                    columns: Math.ceil(albumActionsRow.iconCount
                                       / Math.ceil(albumActionsRow.iconCount / albumActionsRow.capacity))
                    Repeater {
                        id: albumActions
                        model: root.albumActionModel
                        delegate: AlbumIconAction {
                            required property string modelData
                            objectName: "vinylAlbum" + modelData
                            primary: modelData === "Play"
                            accessibleName: modelData === "Save" ? (root.pageData.saved ? qsTr("Unlike album") : qsTr("Like album"))
                                : modelData === "Playlist" ? qsTr("Add album to playlist")
                                : modelData === "Next" ? qsTr("Play album next")
                                : modelData === "Queue" ? qsTr("Add album to queue")
                                : primary ? qsTr("Play album") : qsTr("Shuffle album")
                            enabled: modelData === "Play" ? root.trackCount > 0
                                : modelData === "Shuffle" ? root.shuffleEnabled
                                : (modelData === "Next" || modelData === "Queue")
                                    ? root.trackCount > 0 && typeof root.pageData.enqueueAlbum === "function"
                                : modelData === "Playlist" ? root.pageData.personalEnabled
                                    && !root.partialPlaylist && root.albumRowsForPlaylist().length > 0
                                : root.saveEnabled
                            opacity: enabled ? 1 : 0.35
                            onTriggered: {
                                if (modelData === "Play") {
                                    if (typeof root.pageData.playShownAlbum === "function")
                                        root.pageData.playShownAlbum();
                                    else
                                        root.pageData.playTrack(0);
                                } else if (modelData === "Shuffle") {
                                    root.pageData.shuffle();
                                } else if (modelData === "Next") {
                                    root.pageData.enqueueAlbum(root.pageData.shownAlbumId, true);
                                } else if (modelData === "Queue") {
                                    root.pageData.enqueueAlbum(root.pageData.shownAlbumId,false);
                                } else if (modelData === "Playlist") {
                                    root.pageData.addRowsToPlaylist(root.albumRowsForPlaylist(), true);
                                } else {
                                    root.pageData.toggleSaved();
                                }
                            }
                            VinylControlIcon {
                                objectName: parent.objectName + "Icon"
                                anchors.centerIn: parent
                                symbol: parent.modelData === "Play" ? "play"
                                    : parent.modelData === "Shuffle" ? "shuffle"
                                    : parent.modelData === "Save" ? (root.pageData.saved ? "saved" : "save")
                                    : parent.modelData === "Next" ? "playNext"
                                    : parent.modelData === "Playlist" ? "playlistAdd" : "queue"
                                color: parent.primary ? theme.biblioWashBottom
                                    : parent.modelData === "Save" && root.pageData.saved ? theme.gold
                                    : theme.inkDim
                            }
                        }
                    }
                    AlbumIconAction {
                        id: tankorentAction
                        objectName: "vinylAlbumTankorent"
                        accessibleName: root.albumDownloaded ? qsTr("Downloaded") : qsTr("Find on Tankorent")
                        visible: root.tankorentAvailable
                        // Downloaded is a state: drawn like the player bar's mark, inert when pressed.
                        onTriggered: if (!root.albumDownloaded) root.tankorentRequested(tankorentAction)
                        Image {
                            objectName: "vinylAlbumTankorentIcon"
                            anchors.centerIn: parent
                            width: 24; height: 24
                            fillMode: Image.PreserveAspectFit
                            visible: !root.albumDownloaded
                            source: "../../assets/addon-logos/tankorent.png"
                        }
                        Image {
                            objectName: "vinylAlbumDownloadedIcon"
                            anchors.centerIn: parent
                            width: 20; height: 20
                            visible: root.albumDownloaded
                            source: visible ? "data:image/svg+xml," + encodeURIComponent(
                                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20" fill="none" stroke="' + theme.gold
                                + '" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><circle cx="10" cy="10" r="7"/><path d="m6.800 10.200 2.300 2.300 4.200-4.600"/></svg>') : ""
                        }
                    }
                }
            }
        }
        Column {
            id: trackList
            x: root.usable * 0.46
            y: root.heroContentTop
            width: root.usable * 0.54
            Row {
                visible: root.discSwitchVisible
                height: visible ? 42 : 0
                spacing: 14
                Repeater {
                    model: root.pageData.shownEdition.discs.length
                    delegate: KeyboardAction {
                        focusOnPointer: false
                        required property int index
                        objectName: "vinylDisc_" + index
                        width: 75
                        height: 30
                        accessibleName: "Disc " + ((root.pageData.shownEdition.discNumbers || [])[index] || index+1)
                        onTriggered: root.pageData.selectDisc(index)
                        Text {
                            anchors.centerIn: parent
                            text: "Disc " + ((root.pageData.shownEdition.discNumbers || [])[parent.index] || parent.index+1)
                            color: root.pageData.shownDisc === parent.index ? theme.gold : theme.inkDim
                            font.family: theme.ui
                            font.pixelSize: 13
                        }
                    }
                }
            }
            Repeater {
                model: root.pageData.tracks.length
                delegate: Item {
                    required property int index
                    width: trackList.width
                    KeyboardAction {
                        id: saveTrackAction
                        focusOnPointer: false
                        objectName: "vinylTrackSave_" + parent.index
                        property var personalRow: root.personalRowForTrack(parent.index)
                        x: (parent.compactTrackActions ? parent.width - parent.trackActionWidth : trackVisual.width) + 8
                        width: 32
                        y: parent.compactTrackActions ? parent.baseTrackHeight + 4 : 0
                        height: parent.compactTrackActions ? 32 : parent.height
                        visible: root.trackSaveAvailable
                        enabled: visible && trackVisual.enabled && root.pageData.personalEnabled && root.hasPersonalRow(personalRow)
                        opacity: enabled ? 1 : 0.35
                        accessibleName: root.trackIsSaved(personalRow) ? "Unsave song" : "Save song"
                        onTriggered: root.pageData.toggleSongSaved(personalRow)
                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: parent.interactionActive ? theme.glassTint : "transparent"
                        }
                        VinylControlIcon {
                            anchors.centerIn: parent
                            symbol: root.trackIsSaved(saveTrackAction.personalRow) ? "saved" : "save"
                            color: theme.inkDim
                        }
                    }
                    KeyboardAction {
                        id: playlistTrackAction
                        focusOnPointer: false
                        objectName: "vinylTrackPlaylist_" + parent.index
                        property var personalRow: root.personalRowForTrack(parent.index)
                        x: (parent.compactTrackActions ? parent.width - parent.trackActionWidth : trackVisual.width) + 48
                        width: 32
                        y: parent.compactTrackActions ? parent.baseTrackHeight + 4 : 0
                        height: parent.compactTrackActions ? 32 : parent.height
                        visible: root.trackPlaylistAvailable
                        enabled: visible && trackVisual.enabled && root.pageData.personalEnabled && root.hasPersonalRow(personalRow)
                        opacity: enabled ? 1 : 0.35
                        accessibleName: "Add song to playlist"
                        onTriggered: root.pageData.addRowsToPlaylist([personalRow])
                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            color: parent.interactionActive ? theme.glassTint : "transparent"
                        }
                        VinylControlIcon {
                            anchors.centerIn: parent
                            symbol: "playlistAdd"
                            color: theme.inkDim
                        }
                    }
                    readonly property real baseTrackHeight: root.height < 600
                        ? (root.pageData.trackArtists(index) ? 58 : 50)
                        : (root.pageData.trackArtists(index) ? 62 : 57)
                    readonly property bool compactTrackActions: trackList.width < 400
                        && root.personalTrackActionsVisible
                    readonly property real trackActionWidth: root.personalTrackActionsWidth
                    height: baseTrackHeight + (compactTrackActions ? 40 : 0)
                    VinylTrackRow {
                        id: trackVisual
                        trackIndex: parent.index
                        pageData: root.pageData
                        width: parent.compactTrackActions ? parent.width : Math.max(0, parent.width - parent.trackActionWidth)
                        height: parent.baseTrackHeight
                    }
                }
            }
            Row {
                visible: root.showPlaylistMore
                width: trackList.width
                height: visible ? 50 : 0
                spacing: 10
                KeyboardAction {
                    id: playlistMoreAction
                    focusOnPointer: false
                    objectName: "vinylPlaylistMore"
                    width: 36
                    height: 36
                    accessibleName: "Load more tracks"
                    enabled: !root.playlistPageLoading && !!root.pageData
                        && typeof root.pageData.loadMorePlaylist === "function"
                    opacity: enabled ? 1 : 0.35
                    onTriggered: root.pageData.loadMorePlaylist()
                    Rectangle {
                        anchors.fill: parent
                        radius: 10
                        color: parent.interactionActive ? theme.glassTint : "transparent"
                        border.color: theme.edge
                    }
                    VinylControlIcon {
                        anchors.centerIn: parent
                        symbol: "arrowDown"
                        color: theme.inkDim
                        visible: !root.playlistPageLoading
                    }
                    BusyIndicator {
                        anchors.centerIn: parent
                        width: 24; height: 24
                        running: root.playlistPageLoading && visible
                        visible: root.playlistPageLoading
                    }
                }
            }
        }
    }
    VinylAlbumSections {
        id: sections
        visible: !root.opening
        x: root.inset + sidebar.contentLeft
        y: hero.height + 50
        width: root.usable - sidebar.contentLeft
        pageData: root.pageData
        onVideoRequested: track => root.videoRequested(track)
    }
    RowIndexSidebar {
        id: sidebar
        parent: root.contentItem
        x: root.inset - 5
        z: 5
        pageFlick: root
        flowHost: sections
        backdrop: root.backdrop
        worldName: "Vinyl"
        automationPrefix: "vinylRowIndex"
        rows: sections.sectionRows
        pinLine: root.titleBarHeight + 12
        currentOffset: pinLine
        onRowRequested: target => {
            root.cancelFlick();
            root.contentY = Math.max(0, target.mapToItem(root.contentItem, 0, 0).y - sidebar.pinLine);
        }
    }
}
