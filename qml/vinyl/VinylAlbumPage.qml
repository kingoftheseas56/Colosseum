import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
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
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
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
    readonly property real inset: root.narrowPortrait ? 18 : Math.max(54, (width - 1280) / 2)
    readonly property real usable: width - 2 * inset
    readonly property real albumMetadataHeight: albumTitle.height + albumArtist.height
        + albumFacts.height + albumActionsRow.height + albumInfoColumn.spacing * 4
        + (tankorentAction.visible ? tankorentAction.height + albumInfoColumn.spacing : 0)
    // The dock and player bar float over the page bottom (contentEndPadding is their footprint),
    // so the info column measures against what stays visible above them. Agent 0 2026-11-29: nothing
    // may sit under the dock at first load, so on short windows the cover gives up scale (floor 220;
    // it stays 320-440 wherever that already fits) and the title keeps its size.
    readonly property real visibleHeight: Math.max(0, height - contentEndPadding)
    readonly property real coverSize: Math.min(440, albumInfoColumn.width,
        Math.max(220, visibleHeight - heroContentTop - 24 - albumMetadataHeight))
    property real titleBarHeight: 0
    property Item titleActionsHost: null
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
    property var downloadedAlbums: []
    // Your copies: Tankorent downloads of this catalogue album. The catalogue tracklist always
    // stays; choosing a copy only changes what Play and the track rows play.
    property var copies: []
    property string chosenCopyId: ""
    property var copyPlayer: null
    property var copyHas: null
    signal copyChosen(string copyId)
    function copyFormat(copy) {
        const kinds = [];
        Array.from(copy.paths || []).forEach(path => {
            const kind = String(path).split(".").pop().toUpperCase();
            if (kind && kind.length <= 4 && kinds.indexOf(kind) < 0) kinds.push(kind);
        });
        return kinds.join(" / ");
    }
    function copyName(copy) {
        // The release folder inside the download says which edition this is.
        const folder = String(copy.path || "").replace(/\\/g, "/");
        const first = String((copy.paths || [])[0] || "").replace(/\\/g, "/");
        const inner = first.startsWith(folder + "/") ? first.slice(folder.length + 1).split("/") : [];
        return inner.length > 1 ? inner[0] : String(copy.title || qsTr("Downloaded album"));
    }
    function copyFacts(copy, index) {
        const count = Number(copy.trackCount) || 0;
        const size = Number(copy.bytes) > 0 ? (Number(copy.bytes) / 1048576).toFixed(0) + " MB" : "";
        return [qsTr("Copy %1").arg(index + 1), count + (count === 1 ? " track" : " tracks"), size, copyName(copy)]
            .filter(Boolean).join("  ·  ");
    }
    readonly property var albumDownloadRecord: pageData && pageData.shownEdition ? pageData.shownEdition.sourceAlbum : null
    readonly property bool albumDownloadAvailable: !!albumDownloadRecord && !!pageData
        && typeof pageData.albumDownloadIndexes === "function"
        && pageData.albumDownloadIndexes(albumDownloadRecord).length > 0
    readonly property string albumDownloadState: albumDownloadAvailable
        ? pageData.albumDownloadState(albumDownloadRecord) : ""
    readonly property var albumDownloadCount: albumDownloadAvailable && typeof pageData.albumDownloadCount === "function"
        ? pageData.albumDownloadCount(albumDownloadRecord) : ({done: 0, total: 0})
    property var vaultFileIdForTrack: null
    signal vaultCopyRequested(string fileId)
    function downloadedPathKey(path) {
        const key = String(path || "").replace(/\\/g, "/");
        return Qt.platform.os === "windows" ? key.toLowerCase() : key;
    }
    readonly property bool albumDownloaded: {
        if (!tankorentAvailable || !shownEditionId) return false;
        const edition = pageData.shownEdition;
        const complete = downloadedAlbums.filter(row => row.availability === "ready");
        if (edition.origin !== "local")
            return complete.some(row => row.albumEditionId === shownEditionId);
        const tracks = (edition.discs || []).reduce((all, disc) => all.concat(disc), []);
        const paths = new Set(tracks.map(track => downloadedPathKey(track.localPath)));
        if (!paths.size || paths.has("")) return false;
        return complete.some(row => {
            const copyPaths = new Set(Array.from(row.paths || []).map(downloadedPathKey));
            return copyPaths.size === paths.size && Array.from(paths).every(path => copyPaths.has(path));
        });
    }
    readonly property bool personalTrackActionsVisible: trackSaveAvailable || trackPlaylistAvailable
    readonly property real personalTrackActionsWidth: personalTrackActionsVisible ? 80 : 0
    readonly property bool canQueueAlbum: queueActionsEnabled
        && typeof pageData.enqueueAlbum === "function"
    // Another edition can always be added: Your copies shows what is already here.
    readonly property string tankorentLabel: qsTr("Find lossless releases on Tankorent")
    component AlbumButton: KeyboardAction {
        property bool primary: false
        height: 42
        pointerFocusTarget: root
        focusPrimary: primary
        opacity: enabled ? 1 : 0.35
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: parent.primary ? theme.gold : parent.interactionActive ? theme.glassHi : theme.glassTint
            border.color: theme.edge
        }
    }
    component AlbumMenuItem: Basic.MenuItem {
        id: entry
        implicitHeight: 40
        leftPadding: 12
        rightPadding: 12
        font.family: theme.ui
        font.pixelSize: 14
        opacity: enabled ? 1 : 0.35
        contentItem: Text {
            text: entry.text
            font: entry.font
            color: theme.ink
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 8
            color: entry.highlighted || entry.activeFocus ? theme.glassHi : "transparent"
        }
        HoverHandler { cursorShape: entry.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }
    signal videoRequested(int track)
    signal songRequested(int track)
    property bool songNavigationEnabled: false
    property bool queueActionsEnabled: false
    function focusPrimaryControl() {
        playAlbum.forceActiveFocus(Qt.TabFocusReason);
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
    readonly property alias automationFocusedObject: titleNav.automationActiveFocusIdentity
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: titleNav
        parent: root
        root: parent
        titleReady: !root.opening
        titlePrimary: playAlbum
        titleSections: [root.titleActionsHost?.parent, albumInfoColumn, trackList, sections, sidebar]
    }
    Keys.onReleased: event => { if (titleNav.titleTvMode) titleNav.handleRelease(event) }
    Keys.onPressed: event => {
        if (opening) return;
        if (titleNav.titleTvMode && event.key === Qt.Key_Down && playAlbum.activeFocus
                && titleNav.focusInSection(trackList, event.key, Qt.TabFocusReason)) {
            event.accepted = true;
            return;
        }
        if (titleNav.handleTitleArrow(event)) { event.accepted = true; return; }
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
        height: Math.max(root.height, root.narrowPortrait ? trackList.y + trackList.height + 6
            : root.titleBarHeight + Math.max(trackList.height + 30, albumInfoColumn.height + 48))
        Column {
            id: albumInfoColumn
            y: !root.narrowPortrait && root.albumDetailsFit
                ? Math.min(Math.max(root.heroContentTop, root.contentY + root.heroContentTop),
                           Math.max(root.heroContentTop, hero.height - height - 20))
                : root.heroContentTop
            width: root.narrowPortrait ? root.usable : root.usable * 0.4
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
            KeyboardAction {
                id: tankorentAction
                objectName: "vinylAlbumTankorent"
                visible: root.tankorentAvailable
                accessibleName: root.tankorentLabel
                pointerFocusTarget: root
                width: Math.min(parent.width, 28 + sourceLabel.implicitWidth)
                height: Math.max(36, sourceLabel.implicitHeight + 8)
                onTriggered: root.tankorentRequested(tankorentAction)
                Image {
                    objectName: "vinylAlbumTankorentIcon"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20; height: 20
                    fillMode: Image.PreserveAspectFit
                    source: "../../assets/addon-logos/tankorent.png"
                }
                Text {
                    id: sourceLabel
                    objectName: "vinylAlbumTankorentLabel"
                    x: 28
                    width: Math.max(0, parent.width - x)
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.tankorentLabel
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: tankorentAction.interactionActive ? theme.gold : theme.ink
                    font.family: theme.display
                    font.pixelSize: 17
                }
            }
            Flow {
                id: albumActionsRow
                objectName: "vinylAlbumActions"
                width: root.narrowPortrait ? parent.width : undefined
                spacing: 8
                readonly property bool condensedPlay: !root.narrowPortrait && albumInfoColumn.width
                    < playIcon.implicitWidth + playContent.spacing + playCaption.implicitWidth + 24
                    + collectionsAction.labeledWidth + moreActions.width + 2 * spacing

                AlbumButton {
                    id: playAlbum
                    objectName: "vinylAlbumPlay"
                    primary: true
                    accessibleName: qsTr("Play album")
                    width: albumActionsRow.condensedPlay ? 42 : playContent.implicitWidth + 24
                    enabled: root.trackCount > 0
                    onTriggered: {
                        if (root.chosenCopyId && root.copyPlayer && root.copyPlayer(-1))
                            return;
                        if (typeof root.pageData.playShownAlbum === "function")
                            root.pageData.playShownAlbum();
                        else
                            root.pageData.playTrack(0);
                    }
                    Row {
                        id: playContent
                        anchors.centerIn: parent
                        spacing: 6
                        VinylControlIcon {
                            id: playIcon
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: "play"
                            color: theme.biblioWashBottom
                        }
                        Text {
                            id: playCaption
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !albumActionsRow.condensedPlay
                            text: qsTr("Play")
                            font.family: theme.ui
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            color: theme.biblioWashBottom
                        }
                    }
                }
                CollectionsUi.AddToCollectionsButton {
                    id: collectionsAction
                    objectName: "vinylAlbumAddToCollections"
                    width: implicitWidth
                    height: playAlbum.height
                    iconOnly: !root.narrowPortrait && albumInfoColumn.width < 42 + collectionsAction.labeledWidth
                        + moreActions.width + 2 * albumActionsRow.spacing
                    reference: CollectionsReferences.album(root.pageData)
                    pointerFocusReturnItem: root
                }
                AlbumButton {
                    id: moreActions
                    objectName: "vinylAlbumMore"
                    width: height
                    accessibleName: qsTr("More album actions")
                    onTriggered: albumMenu.popup(moreActions, 0, moreActions.height + 6)
                    Row {
                        anchors.centerIn: parent
                        spacing: 3
                        Repeater {
                            model: 3
                            Rectangle { width: 3; height: 3; radius: 2; color: theme.ink }
                        }
                    }
                }
                Basic.Menu {
                    id: albumMenu
                    objectName: "vinylAlbumMenu"
                    popupType: Popup.Item
                    width: Math.min(244, root.width - 16)
                    padding: 7
                    margins: 8
                    background: Rectangle {
                        radius: 14
                        color: "#f5161a22"
                        border.color: theme.edge
                    }
                    AlbumMenuItem {
                        objectName: "vinylAlbumShuffle"
                        text: qsTr("Shuffle album")
                        enabled: root.shuffleEnabled
                        onTriggered: root.pageData.shuffle()
                    }
                    AlbumMenuItem {
                        objectName: "vinylAlbumSave"
                        text: root.pageData.saved ? qsTr("Unlike album") : qsTr("Like album")
                        enabled: root.saveEnabled
                        onTriggered: root.pageData.toggleSaved()
                    }
                    AlbumMenuItem {
                        objectName: "vinylAlbumNext"
                        text: qsTr("Play album next")
                        visible: root.canQueueAlbum
                        height: visible ? implicitHeight : 0
                        enabled: root.canQueueAlbum && root.trackCount > 0
                        onTriggered: root.pageData.enqueueAlbum(root.pageData.shownAlbumId, true)
                    }
                    AlbumMenuItem {
                        objectName: "vinylAlbumQueue"
                        text: qsTr("Add album to queue")
                        visible: root.canQueueAlbum
                        height: visible ? implicitHeight : 0
                        enabled: root.canQueueAlbum && root.trackCount > 0
                        onTriggered: root.pageData.enqueueAlbum(root.pageData.shownAlbumId, false)
                    }
                    AlbumMenuItem {
                        objectName: "vinylAlbumPlaylist"
                        text: qsTr("Add album to playlist")
                        visible: root.albumPlaylistAvailable
                        height: visible ? implicitHeight : 0
                        enabled: root.albumPlaylistAvailable && root.pageData.personalEnabled
                            && !root.partialPlaylist && root.albumRowsForPlaylist().length > 0
                        onTriggered: root.pageData.addRowsToPlaylist(root.albumRowsForPlaylist(), true)
                    }
                }
            }
            // Download switch (yt-dlp): the catalogue tracklist itself, kept for offline play.
            KeyboardAction {
                id: albumDownloadSwitch
                objectName: "vinylAlbumDownloadSwitch"
                visible: root.albumDownloadAvailable
                // On while any of the album is downloaded or on its way; off removes it.
                readonly property bool on: root.albumDownloadState !== ""
                width: parent.width
                height: visible ? 40 : 0
                pointerFocusTarget: root
                accessibleName: qsTr("Download album")
                accessibleDescription: root.albumDownloadState === "downloading" ? qsTr("Downloading")
                    : on ? qsTr("On") : qsTr("Off")
                onTriggered: root.pageData.setAlbumDownloaded(root.albumDownloadRecord, !on)
                Text {
                    anchors.left: parent.left
                    anchors.right: switchTrack.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.albumDownloadState === "downloading" ? qsTr("Downloading album")
                        : root.albumDownloadState === "downloaded" ? qsTr("Downloaded")
                        : root.albumDownloadState === "partial"
                            ? qsTr("Downloaded %1 of %2 songs").arg(root.albumDownloadCount.done).arg(root.albumDownloadCount.total)
                        : qsTr("Download album")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: albumDownloadSwitch.interactionActive ? theme.gold : theme.ink
                    font.family: theme.display
                    font.pixelSize: 17
                }
                Rectangle {
                    id: switchTrack
                    objectName: "vinylAlbumDownloadSwitchTrack"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 42; height: 24; radius: 12
                    color: albumDownloadSwitch.on ? theme.gold : theme.glassTint
                    border.color: albumDownloadSwitch.on ? theme.gold : theme.edge
                    Rectangle {
                        width: 18; height: 18; radius: 9
                        anchors.verticalCenter: parent.verticalCenter
                        x: albumDownloadSwitch.on ? parent.width - width - 3 : 3
                        color: albumDownloadSwitch.on ? theme.biblioWashBottom : theme.inkDim
                        Behavior on x { NumberAnimation { duration: 120 } }
                    }
                }
            }
            Column {
                id: copiesSection
                objectName: "vinylAlbumCopies"
                // As in Biblio: one copy simply plays; a choice appears once there are two.
                visible: root.copies.length > 1
                width: parent.width
                spacing: 6
                Text {
                    objectName: "vinylYourCopies"
                    text: qsTr("Your copies")
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: 22
                    topPadding: 6
                }
                Repeater {
                    model: copiesSection.visible ? root.copies : []
                    delegate: KeyboardAction {
                        id: copyChoice
                        required property var modelData
                        required property int index
                        readonly property var copy: modelData
                        readonly property bool chosen: root.chosenCopyId === copy.id
                        objectName: "vinylAlbumCopy_" + index
                        width: copiesSection.width
                        height: 58
                        pointerFocusTarget: root
                        accessibleName: copyTitle.text + ", " + copyInfo.text
                        accessibleDescription: chosen ? qsTr("Chosen") : ""
                        onTriggered: root.copyChosen(copy.id)
                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: copyChoice.interactionActive ? theme.glassHi : copyChoice.chosen ? "#14edc462" : theme.glassTint
                            border.color: copyChoice.visualFocus ? theme.gold : copyChoice.chosen ? "#66edc462" : theme.edge
                        }
                        Column {
                            x: 14
                            width: parent.width - x - 14
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                id: copyTitle
                                width: parent.width
                                text: qsTr("%1 edition").arg(root.copyFormat(copyChoice.copy) || qsTr("Local"))
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: theme.ink
                                font.family: theme.display
                                font.pixelSize: 16
                            }
                            Text {
                                id: copyInfo
                                width: parent.width
                                text: root.copyFacts(copyChoice.copy, copyChoice.index)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: theme.inkDim
                                font.family: theme.ui
                                font.pixelSize: 12
                            }
                        }
                    }
                }
            }
        }
        Column {
            id: trackList
            x: root.narrowPortrait ? 0 : root.usable * 0.46
            y: root.narrowPortrait ? albumInfoColumn.y + albumInfoColumn.height + 22 : root.heroContentTop
            width: root.narrowPortrait ? root.usable : root.usable * 0.54
            Flow {
                width: root.narrowPortrait ? trackList.width : undefined
                visible: root.discSwitchVisible
                height: visible ? (root.narrowPortrait ? implicitHeight + 12 : 42) : 0
                spacing: 14
                Repeater {
                    model: root.pageData.shownEdition.discs.length
                    delegate: KeyboardAction {
                        pointerFocusTarget: root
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
                    readonly property string vaultFileId: root.vaultFileIdForTrack
                        ? root.vaultFileIdForTrack(index) : ""
                    readonly property real trackActionsX: compactTrackActions ? width - trackActionWidth : trackVisual.width
                    KeyboardAction {
                        id: saveTrackAction
                        pointerFocusTarget: root
                        objectName: "vinylTrackSave_" + parent.index
                        property var personalRow: root.personalRowForTrack(parent.index)
                        x: parent.trackActionsX + 8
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
                        pointerFocusTarget: root
                        objectName: "vinylTrackPlaylist_" + parent.index
                        property var personalRow: root.personalRowForTrack(parent.index)
                        x: parent.trackActionsX + 48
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
                    KeyboardAction {
                        id: vaultTrackAction
                        pointerFocusTarget: root
                        objectName: "vinylMySource_" + parent.index
                        visible: parent.vaultFileId.length > 0
                        enabled: visible
                        accessibleName: vaultTrackLabel.text
                        x: parent.trackActionsX + root.personalTrackActionsWidth + 8
                        y: parent.compactTrackActions ? parent.baseTrackHeight + 4 : (parent.height - height) / 2
                        width: vaultTrackLabel.implicitWidth + 20
                        height: 32
                        onTriggered: root.vaultCopyRequested(parent.vaultFileId)
                        Rectangle {
                            anchors.fill: parent
                            radius: 6
                            border.color: theme.edge
                            color: parent.interactionActive ? theme.glassTint : "transparent"
                        }
                        Text {
                            id: vaultTrackLabel
                            anchors.centerIn: parent
                            text: qsTr("My Source")
                            color: theme.gold
                            font.family: theme.ui
                            font.pixelSize: 12
                        }
                    }
                    readonly property real baseTrackHeight: root.height < 600
                        ? (root.pageData.trackArtists(index) ? 58 : 50)
                        : (root.pageData.trackArtists(index) ? 62 : 57)
                    // Phones keep the buttons on the title line; only very narrow rows stack them.
                    readonly property bool compactTrackActions: trackActionWidth > 0 && trackList.width < 240 + trackActionWidth
                    readonly property real trackActionWidth: root.personalTrackActionsWidth
                        + (vaultFileId ? vaultTrackAction.width + 8 : 0)
                    height: baseTrackHeight + (compactTrackActions ? 40 : 0)
                    VinylTrackRow {
                        id: trackVisual
                        trackIndex: parent.index
                        pageData: root.pageData
                        copyPlayer: root.chosenCopyId ? root.copyPlayer : null
                        copyHas: root.chosenCopyId ? root.copyHas : null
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
                    pointerFocusTarget: root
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
        portraitHeaderHost: root.titleActionsHost
        flowHost: sections
        backdrop: root.backdrop
        worldName: "Vinyl"
        portraitSection: qsTr("Album")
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
