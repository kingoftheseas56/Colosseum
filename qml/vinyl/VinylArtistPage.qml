import QtQuick
import QtQuick.Controls
import ".."
import "../collections" as CollectionsUi
import "../CollectionsReferences.js" as CollectionsReferences

Flickable {
    id: root
    objectName: "vinylArtistPage"
    required property var artistData
    required property var worldData
    required property Item backdrop

    signal albumRequested(var album)
    signal songRequested(var song)
    signal playSongRequested(var song)
    signal playVideoRequested(var record)
    signal artistRequested(var artist)
    signal backRequested()

    property real gutter: width < 720 ? 24 : width < 1100 ? 36 : 54
    readonly property real bodyWidth: width - 2 * gutter
    property string selectedCategory: ""
    property real sectionReturnY: 0
    property Item sectionReturnFocus: null
    property bool shellOwnsBack: false

    property Item dialogReturnItem: null
    property bool standalone: true
    property TitlePageBar sharedTitleBar: null
    readonly property real titleBarHeight: sharedTitleBar ? sharedTitleBar.height : artistTitleBar.height
    readonly property alias portraitBackdrop: internalArtistSkin

    readonly property alias heroItem: hero
    readonly property int albumGridColumns: bodyWidth >= 1340 ? 6 : bodyWidth >= 980 ? 5 : bodyWidth >= 620 ? 4 : 2
    readonly property real albumTileWidth: (bodyWidth - (albumGridColumns - 1) * 21) / albumGridColumns
    readonly property int mediaGridColumns: bodyWidth >= 980 ? 3 : bodyWidth >= 620 ? 2 : 1
    readonly property real mediaCardWidth: (bodyWidth - (mediaGridColumns - 1) * 23) / mediaGridColumns

    contentWidth: width
    property real contentEndPadding: 0
    contentHeight: (selectedCategory === "" ? mainFlow.height : (body.y + fullCategory.height))
        + Math.max(120, contentEndPadding)
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Theme { id: theme }
    ScrollGlide { flick: root }
    // Scrolling is keyboard/wheel driven; the artist destination has no visible bars.
    onContentYChanged: if (sysPopup.visible) sysPopup.close()
    onVisibleChanged: if (!visible) {
        applyReleaseCategory.stop();
        if (sysPopup.visible) sysPopup.close();
    }

    // Give the shared picker a frame to close before instantiating release cards.
    Timer {
        id: applyReleaseCategory
        interval: 32
        property string category: ""
        onTriggered: root.artistData.selectReleaseCategory(category)
    }
    onSelectedCategoryChanged: if (sysPopup.visible) sysPopup.close()

    function switchTab(tabKey, focusTabButton) {
        var valid = ["albums", "singles", "videos", "live"];
        if (valid.indexOf(tabKey) < 0)
            return;
        releasePicker.closePopup(false);
        applyReleaseCategory.stop();
        artistData.activeTab = tabKey;
        Qt.callLater(function() {
            root.contentY = Math.max(0, Math.min(root.contentHeight - root.height, tabBarSlot.y - root.titleBarHeight));
        });
        if (focusTabButton) artistTabs.forceActiveFocus(Qt.TabFocusReason);
    }

    function focusAlbumTileAt(targetIndex) {
        if (targetIndex < 0 || targetIndex >= discographyRepeater.count)
            return false;
        var tile = discographyRepeater.itemAt(targetIndex);
        if (tile) {
            tile.forceActiveFocus(Qt.TabFocusReason);
            reveal(tile);
            return true;
        }
        return false;
    }

    function activateDiscographyCard(card, originItem) {
        if (!card)
            return;
        if (card.browsable || (card.playable && card.album && card.album.tracks && card.album.tracks.length > 0)) {
            root.albumRequested(card.album);
            return;
        }
        dialogReturnItem = originItem && originItem.activeFocus ? originItem : null;
        releaseDetailDialog.selection = card;
        releaseDetailDialog.open();
    }

    function openSearchDialog(originItem) {
        releasePicker.closePopup(false);
        var origin = originItem || searchButton;
        dialogReturnItem = origin.activeFocus ? origin : null;
        searchDialog.query = "";
        searchDialog.open();
    }

    function restoreDialogFocus() {
        if (dialogReturnItem) {
            var target = dialogReturnItem;
            dialogReturnItem = null;
            Qt.callLater(function() {
                if (target)
                    target.forceActiveFocus(Qt.PopupFocusReason);
            });
        } else root.forceActiveFocus(Qt.OtherFocusReason);
    }

    function categoryAvailable(category) {
        switch (category) {
        case "songs": return artistData.songOrder.length > 0;
        case "albums": return artistData.albumCards.length > 0;
        case "singles": return artistData.singleCards.length > 0;
        case "videos": return artistData.media.videos.length > 0;
        case "related": return artistData.media.relatedArtists.length > 0;
        }
        return false;
    }

    function openCategory(category) {
        if (!categoryAvailable(category)) return;
        releasePicker.closePopup(false);
        sectionReturnY = contentY;
        sectionReturnFocus = Window.window ? Window.window.activeFocusItem : null;
        selectedCategory = category;
        contentY = 0;
        root.forceActiveFocus(Qt.OtherFocusReason);
    }

    function closeCategory() {
        const previousFocus = sectionReturnFocus;
        sectionReturnFocus = null;
        selectedCategory = "";
        Qt.callLater(function() {
            if (!root.visible || root.selectedCategory) return;
            root.contentY = Math.min(root.sectionReturnY, Math.max(0, root.contentHeight - root.height));
            if (previousFocus && previousFocus.visible && previousFocus.enabled)
                previousFocus.forceActiveFocus(Qt.TabFocusReason);
            else root.forceActiveFocus(Qt.OtherFocusReason);
        });
    }

    function requestInnerBack() {
        const dialog = [playlistDialog, savedPlaylistsDialog, createDialog, mediaDialog,
            releaseDetailDialog, searchDialog, sysPopup].find(popup => popup.visible);
        if (dialog) {
            if (typeof dialog.reject === "function") dialog.reject();
            else dialog.close();
            return true;
        }
        if (releasePicker.open) {
            releasePicker.closePopup(true);
            return true;
        }
        if (!selectedCategory) return false;
        closeCategory();
        return true;
    }

    function requestBack() {
        if (!requestInnerBack()) backRequested();
    }

    function reveal(item) {
        if (!item) return;
        var y = item.mapToItem(root.contentItem, 0, 0).y;
        var topInset = titleBarHeight + (selectedCategory === "" ? stickyTabBar.height : 0) + 12;
        var bottomInset = Math.max(contentEndPadding, hudPlayer.visible ? hudPlayer.height + 30 : 12);
        if (y < contentY + topInset) contentY = Math.max(0, y - topInset);
        else if (y + item.height > contentY + height - bottomInset)
            contentY = Math.min(Math.max(0, contentHeight - height), y + item.height - height + bottomInset);
    }

    function showMedia(record, originItem) {
        if (!record) return;
        if (artistData.liveMode) {
            if (record.playable && record.album)
                root.albumRequested(record.album);
            else
                root.playVideoRequested(record);
            return;
        }
        dialogReturnItem = originItem && originItem.activeFocus ? originItem : null;
        mediaDialog.selection = record;
        mediaDialog.open();
    }

    function sidebarIcon(key) {
        var paths = {
            songs: '<path d="M8 17V6l12-3v11"/><ellipse cx="5" cy="18" rx="3" ry="2"/><ellipse cx="17" cy="15" rx="3" ry="2"/>',
            albums: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3"/><path d="M12 3v3"/>',
            singles: '<rect x="4" y="5" width="16" height="14" rx="2"/><path d="M8 10h8M8 14h5"/>',
            videos: '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="m10 9 5 3-5 3z"/>',
            related: '<circle cx="9" cy="8" r="3"/><path d="M3 20v-2a6 6 0 0 1 12 0v2M16 5a3 3 0 0 1 0 6M18 14a5 5 0 0 1 3 4v2"/>'
        };
        return "data:image/svg+xml," + encodeURIComponent(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="'
            + theme.inkDim + '" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">'
            + (paths[key] || paths.songs) + '</svg>');
    }

    readonly property alias automationFocusedObject: titleNav.automationActiveFocusIdentity
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: titleNav
        parent: root
        // Do not attach the TV navigator's focus observers to the desktop page.
        root: parent.Window.window?.televisionMode === true ? parent : null
        titleReady: titleTvMode && !parent.artistData.loading
        titlePrimary: !titleTvMode ? null : hero.primaryPlayAction.enabled ? hero.primaryPlayAction
            : popularSongs.firstPlayAction || songsSection.firstPlayAction
        titleEntrySection: unrankedSongsSection
        titleSections: [root.sharedTitleBar || artistTitleBar, hero, artistCollectionHost,
            popularSongs, stickyTabBar, tabPanelsContainer, songsSection, unrankedSongsSection,
            albumsSection, singlesSection, videosSection, relatedSection, fullCategory, sidebar]
    }
    Keys.onReleased: event => { if (titleNav.titleTvMode) titleNav.handleRelease(event) }
    Keys.onDownPressed: event => {
        if (titleNav.titleTvMode) {
            event.accepted = (hero.primaryPlayAction.activeFocus
                && (titleNav.focusInSection(popularSongs, event.key, Qt.TabFocusReason)
                    || titleNav.focusInSection(unrankedSongsSection, event.key, Qt.TabFocusReason)))
                || titleNav.handleTitleArrow(event)
        } else contentY = Math.min(Math.max(0, contentHeight - height), contentY + 72)
    }
    Keys.onUpPressed: event => {
        if (titleNav.titleTvMode) event.accepted = titleNav.handleTitleArrow(event)
        else contentY = Math.max(0, contentY - 72)
    }
    Keys.onPressed: event => {
        if (titleNav.handleTitleArrow(event)) { event.accepted = true; return; }
        if (!root.shellOwnsBack && (event.key === Qt.Key_Escape || event.key === Qt.Key_Back)) {
            if (!event.isAutoRepeat) root.requestBack();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Slash && root.standalone) {
            root.openSearchDialog(searchButton);
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Home) {
            contentY = 0;
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_End) {
            contentY = Math.max(0, contentHeight - height);
            event.accepted = true;
            return;
        }
        if (event.key !== Qt.Key_PageDown && event.key !== Qt.Key_PageUp) return;
        var delta = height * (event.key === Qt.Key_PageDown ? 0.85 : -0.85);
        contentY = Math.max(0, Math.min(Math.max(0, contentHeight - height), contentY + delta));
        event.accepted = true;
    }

    Connections {
        target: root.artistData
        function onNameChanged() {
            root.selectedCategory = "";
            root.sectionReturnY = 0;
            root.sectionReturnFocus = null;
            root.contentY = 0;
            applyReleaseCategory.stop();
            releasePicker.closePopup(false);
            sysPopup.close();
            mediaDialog.close();
            savedPlaylistsDialog.close();
            playlistDialog.close();
            createDialog.close();
            searchDialog.close();
            releaseDetailDialog.close();
        }
    }

    // Viewport-locked synchronized full-page blurred wallpaper skin (.page-skin parity).
    // Stays fixed to the viewport while content scrolls above it and crossfades in lockstep
    // with the sharp hero layers.
    VinylBackdrop {
        id: internalArtistSkin
        objectName: "vinylArtistWallpaper"
        x: 0
        y: root.contentY
        width: root.width
        height: root.height
        z: -2
        artistSkinActive: true
        artistLayerASource: hero.layerASource
        artistLayerBSource: hero.layerBSource
        artistActiveLayer: hero.activeVisualLayer
        artistLayerAFocalX: hero.layerAFocalX
        artistLayerAFocalY: hero.layerAFocalY
        artistLayerBFocalX: hero.layerBFocalX
        artistLayerBFocalY: hero.layerBFocalY
        reducedMotion: root.artistData.reducedMotion
    }

    // Main scrollable artist room flow (Hero -> Sticky Tab Bar spacer -> Tab Panels -> Overview shelves)
    Column {
        id: mainFlow
        width: root.width
        visible: root.selectedCategory === ""
        spacing: 0

        VinylArtistHero {
            id: hero
            objectName: "vinylArtistHero"
            width: root.width
            viewportHeight: root.height
            horizontalGutter: root.gutter
            contentTopInset: root.titleBarHeight
            fullBleed: true
            skinLayerAReady: internalArtistSkin.artistLayerAReady
            skinLayerBReady: internalArtistSkin.artistLayerBReady
            artistData: root.artistData
            onCreatePlaylistRequested: { playlistName.text = ""; createDialog.open(); }
            onItemFocused: item => root.reveal(item)
        }

        Item {
            id: artistCollectionHost
            width: root.width
            height: 58
            CollectionsUi.AddToCollectionsButton {
                objectName: "vinylArtistAddToCollections"
                x: root.gutter
                anchors.verticalCenter: parent.verticalCenter
                reference: CollectionsReferences.artist(root.artistData)
            }
        }

        VinylArtistSongs {
            id: popularSongs
            objectName: "vinylArtistPopularSongs"
            x: root.gutter
            width: root.bodyWidth
            artistData: root.artistData
            inlinePopular: true
            onSongRequested: song => root.playSongRequested(song)
            onSeeAllRequested: root.artistData.allSongs = !root.artistData.allSongs
            onItemFocused: item => root.reveal(item)
        }

        // Flow spacer for the sticky tab bar.
        Item {
            id: tabBarSlot
            width: root.width
            height: artistTabs.narrowPortrait ? artistTabs.stripHeight + stickyTabBar.indexSpace : stickyTabBar.height
        }

        // Active Tab Panel container (.content parity)
        Column {
            id: tabPanelsContainer
            objectName: "vinylArtistTabPanels"
            x: root.gutter
            width: root.bodyWidth
            topPadding: 48
            bottomPadding: 44
            spacing: 32

            // TAB 1: ALBUMS (27-release discography grid + shared All releases picker + Sort toggle)
            Column {
                id: albumsPanel
                objectName: "vinylArtistPanel_albums"
                width: parent.width
                visible: root.artistData.activeTab === "albums"
                spacing: 24

                // Section header + Controls bar (.section-head + .controls parity)
                Item {
                    width: parent.width
                    height: 156

                    Column {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        spacing: 4
                        Text {
                            text: "THE COLLECTION / 01"
                            color: theme.gold
                            font.family: theme.ui
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 2.2
                        }
                        Row {
                            spacing: 14
                            Text {
                                text: "Discography"
                                color: theme.ink
                                font.family: theme.display
                                font.pixelSize: Math.max(38, Math.min(55, root.width * 0.0315))
                                font.weight: Font.Normal
                            }
                            Text {
                                objectName: "vinylArtistDiscographyCount"
                                visible: !!root.artistData.liveMode && text.length > 0
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 5
                                readonly property string count: releasePicker.current ? releasePicker.current.sub : ""
                                text: count === "" ? "" : count === "1" ? qsTr("1 release") : qsTr("%1 releases").arg(count)
                                color: theme.inkDim
                                font.family: theme.ui
                                font.pixelSize: 13
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        y: parent.height - 63
                        color: theme.edge
                    }

                    // Shared All releases picker
                    Row {
                        id: discographyControls
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        spacing: 10
                        z: 40

                        DiscoverPicker {
                            id: releasePicker
                            objectName: "vinylArtistReleasePicker"
                            automationName: "vinylArtistReleasePicker"
                            width: implicitWidth
                            height: 39
                            label: "All releases"
                            clearable: false
                            modalPopup: false
                            wrapNavigation: true
                            openOnDown: true
                            options: {
                                var categories = root.artistData.releaseCategories;
                                var rows = [];
                                for (var i = 0; i < categories.length; ++i) {
                                    var category = categories[i];
                                    rows.push({key: category.id, text: category.label,
                                        sub: category.count !== undefined ? String(category.count) : ""});
                                }
                                return rows;
                            }
                            currentKey: root.artistData.categoryFilter
                            onPicked: key => {
                                if (!root.artistData.liveMode) {
                                    root.artistData.selectReleaseCategory(key);
                                    return;
                                }
                                applyReleaseCategory.category = key;
                                applyReleaseCategory.restart();
                            }
                        }


                    }
                }

                BusyIndicator {
                    objectName: "vinylArtistLoadingIndicator"
                    width: 24; height: 24
                    running: root.artistData.loading && visible
                    visible: root.artistData.loading && root.artistData.discographyCards.length === 0
                }
                Text {
                    objectName: "vinylArtistEmptyReleases"
                    // A failed catalogue read shows no sentence: the Retry catalogue control is its state.
                    visible: root.artistData.liveMode && !root.artistData.loading && root.artistData.discographyCards.length === 0
                        && !(root.artistData.online && root.artistData.catalogueError)
                    text: !root.artistData.online ? qsTr("No local releases match this artist and filter.")
                        : qsTr("No catalogue releases match this artist and filter.")
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                    width: parent.width; wrapMode: Text.WordWrap
                }

                // Dense 6/5/4/2-column responsive album tile grid (.album-grid parity)
                Grid {
                    id: discographyGrid
                    objectName: "vinylArtistDiscographyGrid"
                    width: parent.width
                    columns: root.albumGridColumns
                    columnSpacing: 21
                    rowSpacing: 34

                    Repeater {
                        id: discographyRepeater
                        model: root.artistData.discographyCards.length
                        delegate: VinylArtistCard {
                            id: discogTile
                            readonly property var modelData: root.artistData.discographyCards[index]
                            required property int index

                            objectName: "vinylArtistDiscographyCard_" + index
                            artObjectName: "vinylArtistDiscographyArt_" + index
                            width: root.albumTileWidth
                            height: implicitHeight
                            record: modelData
                            artistData: root.artistData
                            shape: "square"
                            onCardRequested: record => root.activateDiscographyCard(record, discogTile)
                            onActiveFocusChanged: if (activeFocus) root.reveal(discogTile)

                            Keys.onLeftPressed: event => {
                                if (root.focusAlbumTileAt(discogTile.index - 1))
                                    event.accepted = true;
                            }
                            Keys.onRightPressed: event => {
                                if (root.focusAlbumTileAt(discogTile.index + 1))
                                    event.accepted = true;
                            }
                            Keys.onUpPressed: event => {
                                if (root.focusAlbumTileAt(discogTile.index - root.albumGridColumns))
                                    event.accepted = true;
                            }
                            Keys.onDownPressed: event => {
                                if (root.focusAlbumTileAt(discogTile.index + root.albumGridColumns))
                                    event.accepted = true;
                            }
                        }
                    }
                }
            }

            // TAB 2: SINGLES (Compact 1-column 62px numbered, cover-backed vertical track list)
            Column {
                id: singlesPanel
                objectName: "vinylArtistPanel_singles"
                width: parent.width
                visible: root.artistData.activeTab === "singles"
                spacing: 22

                Column {
                    width: parent.width
                    spacing: 4
                    Text {
                        text: "THE SONGBOOK / 02"
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 2.2
                    }
                    Text {
                        text: "Singles & Tracks"
                        color: theme.ink
                        font.family: theme.display
                        font.pixelSize: Math.max(38, Math.min(55, root.width * 0.0315))
                        font.weight: Font.Normal
                    }
                }

                VinylArtistSongs {
                    id: compactSinglesList
                    objectName: "vinylArtistCompactSingles"
                    width: parent.width
                    compactListMode: true
                    artistData: root.artistData
                    onSongRequested: song => root.songRequested(song)
                    onAlbumRequested: album => root.albumRequested(album)
                    onItemFocused: item => root.reveal(item)
                }
            }

            // TAB 3: VIDEOS (Stationary 16:9 widescreen 3/2/1-column grid)
            Column {
                id: videosPanel
                objectName: "vinylArtistPanel_videos"
                width: parent.width
                visible: root.artistData.activeTab === "videos"
                spacing: 22

                Column {
                    width: parent.width
                    spacing: 4
                    Text {
                        text: "MOVING PICTURE / 03"
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 2.2
                    }
                    Text {
                        text: root.artistData.liveMode ? "Music Videos" : "Official Videos"
                        color: theme.ink
                        font.family: theme.display
                        font.pixelSize: Math.max(38, Math.min(55, root.width * 0.0315))
                        font.weight: Font.Normal
                    }
                }

                Grid {
                    id: videoTabGrid
                    objectName: "vinylArtistVideosGrid"
                    width: parent.width
                    visible: root.artistData.media.videos.length > 0
                    columns: root.mediaGridColumns
                    columnSpacing: 23
                    rowSpacing: 32

                    Repeater {
                        model: root.artistData.media.videos.length
                        delegate: VinylArtistCard {
                            id: videoTabCard
                            readonly property var modelData: root.artistData.media.videos[index]
                            required property int index
                            objectName: "vinylArtistVideoCard_" + index
                            width: root.mediaCardWidth
                            height: implicitHeight
                            record: modelData
                            artistData: root.artistData
                            shape: "wide"
                            badge: "VIDEO"
                            onCardRequested: record => root.showMedia(record, videoTabCard)
                            onActiveFocusChanged: if (activeFocus) root.reveal(videoTabCard)
                        }
                    }
                }

                Text {
                    visible: root.artistData.media.videos.length === 0
                    text: root.artistData.liveMode ? "No local music videos for this artist." : "No provider-qualified music videos in this artist snapshot."
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 14
                }
            }

            // TAB 4: LIVE (Stationary 16:9 widescreen 3/2/1-column grid)
            Column {
                id: livePanel
                objectName: "vinylArtistPanel_live"
                width: parent.width
                visible: root.artistData.activeTab === "live"
                spacing: 22

                Column {
                    width: parent.width
                    spacing: 4
                    Text {
                        text: "STAGE ARCHIVE / 04"
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 2.2
                    }
                    Text {
                        text: "Live Performances"
                        color: theme.ink
                        font.family: theme.display
                        font.pixelSize: Math.max(38, Math.min(55, root.width * 0.0315))
                        font.weight: Font.Normal
                    }
                }

                Grid {
                    id: liveTabGrid
                    objectName: "vinylArtistLiveGrid"
                    width: parent.width
                    visible: root.artistData.liveCards.length > 0
                    columns: root.mediaGridColumns
                    columnSpacing: 23
                    rowSpacing: 32

                    Repeater {
                        model: root.artistData.liveCards.length
                        delegate: VinylArtistCard {
                            id: liveTabCard
                            readonly property var modelData: root.artistData.liveCards[index]
                            required property int index
                            objectName: "vinylArtistLiveCard_" + index
                            width: root.mediaCardWidth
                            height: implicitHeight
                            record: modelData
                            artistData: root.artistData
                            shape: "wide"
                            badge: "LIVE" + (modelData.year ? " · " + String(modelData.year) : "")
                            onCardRequested: record => root.showMedia(record, liveTabCard)
                            onActiveFocusChanged: if (activeFocus) root.reveal(liveTabCard)
                        }
                    }
                }

                Text {
                    visible: root.artistData.liveCards.length === 0
                    text: root.artistData.liveMode ? "No local live recordings for this artist." : "No live performance recordings in this artist snapshot."
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 14
                }
            }
        }

        VinylLinerNotes {
            objectName: "vinylArtistLinerNotes"
            x: root.gutter
            width: Math.min(root.bodyWidth, 880)
            kind: "artist"
            query: root.artistData.onlineIdentity?.mbid && root.artistData.name
                ? {mbid: root.artistData.onlineIdentity.mbid, artist: root.artistData.name} : null
        }

        // Native Colosseum shelf/sidebar overview & See-all compatibility surface
        Column {
            id: body
            visible: false // Superseded by the single tabbed catalogue; keep detail-route data intact.
            x: root.gutter
            width: root.bodyWidth
            spacing: 56

            Column {
                id: sections
                objectName: "vinylArtistSections"
                visible: root.selectedCategory === ""
                x: sidebar.contentLeft
                width: Math.max(0, parent.width - x)
                spacing: 50

                VinylArtistSongs {
                    id: songsSection
                    objectName: "vinylArtistSongsSection"
                    width: parent.width
                    visible: root.artistData.popularSongs.length > 0
                    artistData: root.artistData
                    onSongRequested: song => root.songRequested(song)
                    onAlbumRequested: album => root.albumRequested(album)
                    onSeeAllRequested: root.openCategory("songs")
                    onItemFocused: item => root.reveal(item)
                }
                VinylArtistShelf {
                    id: unrankedSongsSection
                    objectName: "vinylArtistUnrankedSongsSection"
                    width: parent.width
                    visible: root.artistData.popularSongs.length === 0 && records.length > 0
                    title: "Songs"
                    category: "songs"
                    records: root.artistData.songCards
                    artistData: root.artistData
                    prefix: "vinylArtistUnrankedSong"
                    onActivated: record => root.songRequested(record.song)
                    onSeeAllRequested: root.openCategory("songs")
                    onItemFocused: item => root.reveal(item)
                }
                VinylArtistShelf {
                    id: albumsSection
                    objectName: "vinylArtistAlbumsSection"
                    width: parent.width
                    title: "Albums"
                    category: "albums"
                    records: root.artistData.albumCards
                    artistData: root.artistData
                    prefix: "vinylArtistAlbum"
                    onActivated: record => root.albumRequested(record.album)
                    onSeeAllRequested: root.openCategory("albums")
                    onItemFocused: item => root.reveal(item)
                    toolbar: Component {
                        Flow {
                            width: parent ? parent.width : 0
                            spacing: 6
                            Repeater {
                                model: root.artistData.filters.length
                                delegate: KeyboardAction {
                                    focusOnPointer: false
                                    readonly property var modelData: root.artistData.filters[index]
                                    objectName: "vinylArtistFilter_" + modelData.key
                                    width: filterText.implicitWidth + 24; height: 34
                                    accessibleName: modelData.label
                                    onTriggered: root.artistData.filter = modelData.key
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 17
                                        color: root.artistData.filter === modelData.key ? theme.glassHi : "transparent"
                                        border.color: root.artistData.filter === modelData.key ? theme.edge : "transparent"
                                    }
                                    Text {
                                        id: filterText; anchors.centerIn: parent
                                        text: modelData.label
                                        color: root.artistData.filter === modelData.key ? theme.gold : theme.inkDim
                                        font.family: theme.ui; font.pixelSize: 12
                                    }
                                }
                            }
                        }
                    }
                }
                VinylArtistShelf {
                    id: singlesSection
                    objectName: "vinylArtistSinglesSection"
                    width: parent.width; title: "Singles & EPs"
                    category: "singles"
                    records: root.artistData.singleCards
                    artistData: root.artistData
                    prefix: "vinylArtistSingle"
                    onActivated: record => root.albumRequested(record.album)
                    onSeeAllRequested: root.openCategory("singles")
                    onItemFocused: item => root.reveal(item)
                }
                VinylArtistShelf {
                    id: videosSection
                    objectName: "vinylArtistVideosSection"
                    width: parent.width; title: "Videos"
                    category: "videos"
                    records: root.artistData.media.videos
                    artistData: root.artistData
                    prefix: "vinylArtistVideo"
                    shape: "wide"; badge: "VIDEO"
                    onActivated: record => root.showMedia(record, null)
                    onSeeAllRequested: root.openCategory("videos")
                    onItemFocused: item => root.reveal(item)
                }
                VinylArtistShelf {
                    id: relatedSection
                    objectName: "vinylArtistRelatedSection"
                    width: parent.width; title: "Related artists"
                    category: "related"
                    records: root.artistData.media.relatedArtists
                    artistData: root.artistData
                    prefix: "vinylArtistRelated"
                    shape: "round"
                    onActivated: record => root.artistRequested(record.artistRef || record.title)
                    onSeeAllRequested: root.openCategory("related")
                    onItemFocused: item => root.reveal(item)
                }
            }
        }
    }

    // Dedicated See-all full category view
    VinylArtistFullCategory {
        id: fullCategory
        objectName: "vinylArtistFullCategory"
        x: root.gutter
        y: 88
        width: root.bodyWidth
        category: root.selectedCategory
        artistData: root.artistData
        onBackRequested: root.requestBack()
        onAlbumRequested: album => root.albumRequested(album)
        onSongRequested: song => root.songRequested(song)
        onArtistRequested: name => root.artistRequested(name)
        onMediaRequested: record => root.showMedia(record, null)
        onItemFocused: item => root.reveal(item)
    }

    // The Artist tabs stick below the title bar.
    Item {
        id: stickyTabBar
        objectName: "vinylArtistTabBar"
        visible: root.selectedCategory === ""
        x: 0
        y: Math.max(tabBarSlot.y, root.contentY + root.titleBarHeight)
        width: root.width
        readonly property real indexSpace: artistIndexLine.width > 0 ? 50 : 0
        height: artistTabs.narrowPortrait ? Math.max(58, artistTabs.implicitHeight) : 58
        z: 30
        WorldTabBar {
            id: artistTabs
            objectName: "vinylArtistSharedTabs"
            anchors.left: parent.left; anchors.leftMargin: root.gutter
            anchors.right: root.standalone ? searchButton.left : parent.right
            anchors.rightMargin: root.standalone ? 20 : root.gutter
            height: parent.height
            backdrop: root.backdrop
            track: root.contentY
            compact: true
            indexSpace: artistIndexLine.indexDocked ? 0 : stickyTabBar.indexSpace
            leadingSpace: artistIndexLine.indexDocked && artistIndexLine.width > 0 ? artistIndexLine.width + 8 : 0
            focusOnPointer: false
            tabPrefix: "vinylArtistTab"
            tabModel: [
                {key:"albums",label:"Albums"}, {key:"singles",label:"Singles"},
                {key:"videos",label:"Videos"}, {key:"live",label:"Live"}
            ]
            currentTab: root.artistData.activeTab
            onTabRequested: tab => root.switchTab(tab, false)
        }

        Row {
            id: artistIndexLine
            readonly property bool indexDocked: root.contentY + root.titleBarHeight > tabBarSlot.y
            readonly property real indexMaxWidth: artistTabs.width
            x: artistTabs.x
            y: indexDocked ? (stickyTabBar.height - height) / 2 : artistTabs.stripHeight + 10
        }

        // Standalone Artist Room has no global search. The hosted room uses its title bar.
        KeyboardAction {
            focusOnPointer: false
            id: searchButton
            objectName: "vinylArtistSearchButton"
            visible: root.standalone
            anchors.right: parent.right
            anchors.rightMargin: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 40
            focusRadius: 20
            spaceActivates: true
            accessibleName: "Search " + root.artistData.record.name + " catalogue"
            onTriggered: root.openSearchDialog(searchButton)

            Rectangle {
                anchors.fill: parent
                radius: 20
                color: searchButton.interactionActive
                    ? Qt.rgba(1, 1, 1, 0.12)
                    : Qt.rgba(0.063, 0.067, 0.09, 0.68)
                border.width: 1
                border.color: searchButton.interactionActive ? theme.inkDimmer : theme.edge
            }

            VinylControlIcon {
                anchors.centerIn: parent
                width: 20
                height: 20
                symbol: "search"
                color: theme.gold
            }
        }
    }

    // Second-layer Destination Header (.titlebar / TitlePageBar parity: 76px height, no world pills)
    Item {
        id: artistTitleBar
        objectName: "vinylArtistTitleBar"
        visible: !root.sharedTitleBar
        x: 0
        y: root.contentY
        width: root.width
        height: 76
        z: 35

        readonly property bool solid: root.contentY > 70

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.024, 0.027, 0.043, 0.985)
            opacity: artistTitleBar.solid ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: theme.edge
            }
        }
        Rectangle {
            anchors.fill: parent
            opacity: artistTitleBar.solid ? 0.0 : 1.0
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.0) }
            }
        }

        // Match TitlePageBar's destination chrome and protect covered page controls.
        MouseArea { anchors.fill: parent }

        Row {
            x: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            BackAction {
                focusOnPointer: false
                id: headerBackButton
                objectName: root.sharedTitleBar ? "" : "vinylArtistHeaderBack"
                label: "Vinyl"
                labelSize: 15
                tip: "Back to Vinyl"
                idleColor: theme.ink
                hoverColor: theme.gold
                onTriggered: {
                    if (root.selectedCategory.length > 0) {
                        root.closeCategory();
                        return;
                    }
                    root.requestBack();
                }
            }

            Text {
                visible: root.width >= 600
                text: "/  ARTIST"
                color: theme.inkDimmer
                font.family: theme.ui
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 2.2
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // Hosted title pages expose their page actions directly, without a second menu.
        Row {
            parent: root.sharedTitleBar ? root.sharedTitleBar.pageActionsHost : artistTitleBar
            visible: !root.standalone
            anchors.right: root.sharedTitleBar ? undefined : parent.right
            anchors.rightMargin: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Item {
                width: createPlaylist.implicitWidth
                height: createPlaylist.implicitHeight
                VinylWorldButton {
                    id: createPlaylist
                    objectName: "vinylArtistCreatePlaylistAction"
                    visible: root.artistData.songs.length > 0
                    enabled: root.artistData.playlistEnabled !== false
                    label: qsTr("Create playlist")
                    symbol: "playlistAdd"
                    backdrop: root.backdrop
                    onTriggered: {
                        root.dialogReturnItem = createPlaylist.activeFocus ? createPlaylist : null;
                        playlistName.text = "";
                        createDialog.open();
                    }
                }
            }
            Item {
                width: showPlaylists.implicitWidth
                height: showPlaylists.implicitHeight
                VinylWorldButton {
                    id: showPlaylists
                    objectName: "vinylArtistShowPlaylists"
                    visible: !!root.artistData.liveMode && root.artistData.playlists.length > 0
                    label: qsTr("Your playlists")
                    symbol: "queue"
                    backdrop: root.backdrop
                    onTriggered: { root.dialogReturnItem = showPlaylists; savedPlaylistsDialog.open(); }
                }
            }
            Item {
                width: scrollToTop.implicitWidth
                height: scrollToTop.implicitHeight
                VinylWorldButton {
                    id: scrollToTop
                    objectName: "vinylArtistScrollToTop"
                    visible: !root.atYBeginning
                    label: qsTr("Top of page")
                    symbol: "arrowUp"
                    backdrop: root.backdrop
                    onTriggered: { root.cancelFlick(); root.contentY = root.originY; }
                }
            }
        }

        Row {
            visible: root.standalone
            anchors.right: parent.right
            anchors.rightMargin: root.gutter
            anchors.verticalCenter: parent.verticalCenter

            KeyboardAction {
                focusOnPointer: false
                id: moreButton
                objectName: "vinylArtistMoreButton"
                width: 40
                height: 40
                focusRadius: 20
                spaceActivates: true
                accessibleName: "Page options"
                onTriggered: sysPopup.visible ? sysPopup.close() : sysPopup.open()

                Rectangle {
                    anchors.fill: parent
                    radius: 20
                    color: (moreButton.interactionActive || sysPopup.visible)
                        ? Qt.rgba(1, 1, 1, 0.12)
                        : Qt.rgba(0.063, 0.067, 0.09, 0.56)
                    border.width: 1
                    border.color: sysPopup.visible ? theme.gold : theme.edge
                }

                Text {
                    anchors.centerIn: parent
                    text: "⋯"
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }
            }
        }

        // Standalone preview options, not part of the hosted title bar.
        Popup {
            id: sysPopup
            parent: moreButton
            objectName: "vinylArtistSystemMenu"
            x: moreButton.width - width
            y: moreButton.height + (artistTitleBar.height - moreButton.height) / 2 + 6
            width: 210
            height: sysColumn.implicitHeight + 12
            padding: 6
            modal: false
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
            background: Rectangle {
                radius: 13
                color: Qt.rgba(0.039, 0.047, 0.071, 0.98)
                border.width: 1
                border.color: theme.edge
            }

            contentItem: Column {
                id: sysColumn
                spacing: 2

                KeyboardAction {
                    focusOnPointer: false
                    id: createPlaylistMenuAction
                    enabled: root.artistData.playlistEnabled !== false
                    opacity: enabled ? 1 : 0.4
                    objectName: "vinylArtistCreatePlaylistMenu"
                    width: parent.width
                    height: 36
                    visible: root.artistData.songs.length > 0
                    focusRadius: 8
                    spaceActivates: true
                    accessibleName: "Create playlist"
                    onTriggered: {
                        sysPopup.close();
                        root.dialogReturnItem = moreButton.activeFocus ? moreButton : null;
                        playlistName.text = "";
                        createDialog.open();
                    }
                    Text {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Create playlist"
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: 13
                    }
                }

                KeyboardAction {
                    focusOnPointer: false
                    objectName: "vinylArtistSavedPlaylistsMenu"
                    spaceActivates: true
                    focusRadius: 8
                    visible: !!root.artistData.liveMode
                    enabled: root.artistData.playlists.length > 0
                    width: parent.width; height: visible ? 36 : 0
                    accessibleName: "Your playlists"
                    onTriggered: { sysPopup.close(); root.dialogReturnItem=moreButton; savedPlaylistsDialog.open(); }
                    Text { x:12; anchors.verticalCenter:parent.verticalCenter; text:"Your playlists"; color:theme.ink; font.family:theme.ui; font.pixelSize:13 }
                }

                KeyboardAction {
                    focusOnPointer: false
                    id: topOfPageAction
                    objectName: "vinylArtistTopOfPageAction"
                    width: parent.width
                    height: 36
                    focusRadius: 8
                    spaceActivates: true
                    accessibleName: "Top of page"
                    onTriggered: {
                        sysPopup.close();
                        root.contentY = 0;
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: topOfPageAction.interactionActive ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                    }
                    Text {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Top of page"
                        color: theme.ink
                        font.family: theme.ui
                        font.pixelSize: 13
                    }
                }
            }
        }
    }

    // Floating 72px HUD preview bar when a demo track is queued (.hud parity)
    Rectangle {
        id: hudPlayer
        objectName: "vinylArtistHudPlayer"
        visible: !root.artistData.liveMode && root.artistData.queuedSongIndex >= 0 && root.artistData.queuedSong !== null
        x: root.gutter
        y: root.contentY + root.height - height - 18
        width: root.bodyWidth
        height: 72
        radius: 18
        color: Qt.rgba(0.047, 0.055, 0.082, 0.92)
        border.width: 1
        border.color: theme.edge
        z: 32

        Row {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12
            width: parent.width * 0.36

            Rectangle {
                width: 48
                height: 48
                radius: 8
                color: "#1a1d28"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)
                Text {
                    anchors.centerIn: parent
                    text: "♫"
                    color: theme.gold
                    font.family: theme.ui
                    font.pixelSize: 16
                }
                RoundedPosterImage {
                    anchors.fill: parent
                    radius: 8
                    sources: root.artistData.queuedSong && root.artistData.artwork(root.artistData.queuedSong.cover)
                        ? [root.artistData.artwork(root.artistData.queuedSong.cover)] : []
                }
            }

            Column {
                width: Math.max(80, parent.width - 66)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    objectName: "vinylArtistHudTitle"
                    width: parent.width
                    text: root.artistData.queuedSong ? root.artistData.queuedSong.title : ""
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }
                Text {
                    objectName: "vinylArtistHudSubtitle"
                    width: parent.width
                    text: root.artistData.queuedSong
                        ? (root.artistData.record.name + " · " + root.artistData.queuedSong.albumTitle) : ""
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }

        Column {
            anchors.centerIn: parent
            width: Math.min(320, parent.width * 0.32)
            spacing: 6
            visible: root.width >= 760
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.artistData.demoPlaying ? "PLAYING / VISUAL DEMO" : "PAUSED / VISUAL DEMO"
                color: theme.inkDimmer
                font.family: theme.ui
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.6
            }
            Rectangle {
                width: parent.width
                height: 4
                radius: 2
                color: Qt.rgba(1, 1, 1, 0.14)
                Rectangle {
                    width: root.artistData.demoPlaying ? parent.width * 0.26 : 0
                    height: parent.height
                    radius: 2
                    color: theme.gold
                }
            }
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            KeyboardAction {
                focusOnPointer: false
                objectName: "vinylArtistHudPrev"
                width: 38; height: 38; focusRadius: 19; spaceActivates: true
                accessibleName: "Previous track"
                onTriggered: root.artistData.stepDemoSong(-1)
                Rectangle {
                    anchors.fill: parent; radius: 19
                    color: parent.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                }
                Image { anchors.centerIn: parent; width: 16; height: 16; source: "../../assets/icons/lucide/skip-back.svg" }
            }
            KeyboardAction {
                focusOnPointer: false
                objectName: "vinylArtistHudPlay"
                width: 42; height: 42; focusRadius: 21; focusPrimary: true; spaceActivates: true
                accessibleName: root.artistData.demoPlaying ? "Pause visual demo" : "Play visual demo"
                onTriggered: root.artistData.toggleDemoPlayback()
                Rectangle {
                    anchors.fill: parent; radius: 21
                    color: theme.gold
                }
                Image {
                    anchors.centerIn: parent
                    width: 16; height: 16
                    source: "data:image/svg+xml," + encodeURIComponent(
                        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#17181c">'
                        + (root.artistData.demoPlaying ? '<path d="M6 4h4v16H6zM14 4h4v16h-4z"/>' : '<path d="M7 4l14 8-14 8z"/>') + '</svg>')
                }
            }
            KeyboardAction {
                focusOnPointer: false
                objectName: "vinylArtistHudNext"
                width: 38; height: 38; focusRadius: 19; spaceActivates: true
                accessibleName: "Next track"
                onTriggered: root.artistData.stepDemoSong(1)
                Rectangle {
                    anchors.fill: parent; radius: 19
                    color: parent.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                }
                Image { anchors.centerIn: parent; width: 16; height: 16; source: "../../assets/icons/lucide/skip-forward.svg" }
            }
        }
    }

    // The production Colosseum row index: pinned after the hero, collapsible,
    // and driven by the actual visible category sections.
    RowIndexSidebar {
        id: sidebar
        visible: portraitMode && root.selectedCategory === "" // Desktop keeps its single sticky media tab bar.
        parent: root.contentItem
        x: root.gutter - 5
        z: 5
        pageFlick: root
        portraitHeaderHost: artistIndexLine
        portraitSection: qsTr("Artist")
        flowHost: sections
        backdrop: root.backdrop
        worldName: "Vinyl"
        contextLabel: "ARTIST"
        automationPrefix: "vinylArtistRowIndex"
        currentOffset: portraitMode ? root.titleBarHeight + 72 : 20
        rows: portraitMode ? [
            {key: "artist", title: root.artistData.record.name || qsTr("Artist"), target: hero},
            {key: "songs", title: qsTr("Popular songs"), target: popularSongs},
            {key: "albums", title: qsTr("Albums"), target: albumsPanel},
            {key: "singles", title: qsTr("Singles & EPs"), target: singlesPanel},
            {key: "videos", title: qsTr("Videos"), target: videosPanel},
            {key: "live", title: qsTr("Live"), target: livePanel}
        ] : [
            {key:"songs",title:root.artistData.popularSongs.length ? "Popular songs" : "Songs",
                target:root.artistData.popularSongs.length ? songsSection : unrankedSongsSection,
                iconSource:root.sidebarIcon("songs")},
            {key:"albums",title:"Albums",target:albumsSection,iconSource:root.sidebarIcon("albums")},
            {key:"singles",title:"Singles & EPs",target:singlesSection,iconSource:root.sidebarIcon("singles")},
            {key:"videos",title:"Videos",target:videosSection,iconSource:root.sidebarIcon("videos")},
            {key:"related",title:"Related artists",target:relatedSection,iconSource:root.sidebarIcon("related")}
        ]
        onRowRequested: target => {
            root.cancelFlick();
            root.contentY = Math.max(0, Math.min(root.contentHeight - root.height,
                target.mapToItem(root.contentItem, 0, 0).y - (sidebar.portraitMode ? sidebar.currentOffset : sidebar.pinLine)));
        }
    }

    VinylArtistSearchPopup {
        id: searchDialog
        artistData: root.artistData
        backdrop: root.backdrop
        onClosed: root.restoreDialogFocus()
        onMatchRequested: item => {
            root.switchTab(item.tab, false);
            if (item.type === "Album" || item.type === "Single") root.activateDiscographyCard(item.record, null);
            else if (item.type === "Track") {
                if (item.record && item.record.song) root.songRequested(item.record.song);
                else if (item.record && item.record.album) root.albumRequested(item.record.album);
            } else if (item.type === "Video" || item.type === "Live") root.showMedia(item.record, null);
        }
    }

    // Release Detail Dialog for reference-only discography entries without local tracklists (openAlbum parity)
    Dialog {
        id: releaseDetailDialog
        objectName: "vinylArtistReleaseDetailDialog"
        property var selection: ({title:"", year:"", category:"", sourceUrl:"", cover:""})
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(540, parent.width - 48)
        title: selection.title
        modal: true
        focus: true
        palette.window: "#17181d"
        palette.windowText: theme.ink
        palette.text: theme.ink
        palette.button: "#292a30"
        palette.buttonText: theme.ink
        standardButtons: Dialog.Close

        onClosed: root.restoreDialogFocus()

        contentItem: Column {
            spacing: 14
            Text {
                text: String(releaseDetailDialog.selection.category || "Album").toUpperCase()
                    + (releaseDetailDialog.selection.year ? " / " + String(releaseDetailDialog.selection.year) : "")
                color: theme.gold
                font.family: theme.ui
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1.8
            }
            Label {
                width: parent.width
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: theme.inkDim
                text: root.artistData.liveMode ? "No playable local tracks are available for this release." : "This is a release in the artist collection. The album and song detail players belong to their own Vinyl rooms; this prototype does not invent an album track list."
            }
            KeyboardAction {
                focusOnPointer: false
                objectName: "vinylArtistReleaseReferenceLink"
                visible: !!(releaseDetailDialog.selection.sourceUrl && String(releaseDetailDialog.selection.sourceUrl).length > 0)
                width: parent.width
                height: 40
                accessibleName: "Open release reference"
                accessibleDescription: String(releaseDetailDialog.selection.sourceUrl || "")
                onTriggered: Qt.openUrlExternally(releaseDetailDialog.selection.sourceUrl)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Open release reference ↗"
                    color: theme.gold
                    font.family: theme.ui
                    font.pixelSize: 14
                }
            }
        }
    }

    // Catalogue preview only; live media uses the player or status line.
    Dialog {
        id: mediaDialog
        objectName: "vinylArtistMediaDialog"
        property var selection: ({title:"",cover:"",provider:"",sourceUrl:"",kind:"",snapshotAt:""})
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(560, parent.width - 48)
        title: selection.title
        modal: true; focus: true
        palette.window: "#17181d"; palette.windowText: theme.ink
        palette.text: theme.ink; palette.button: "#292a30"
        palette.buttonText: theme.ink
        standardButtons: Dialog.Close
        onClosed: root.restoreDialogFocus()
        contentItem: Column {
            spacing: 16
            RoundedPosterImage {
                width: parent.width
                height: Math.min(220, width * 9 / 16)
                radius: 8
                visible: mediaDialog.selection.cover.length > 0
                sources: [root.artistData.artwork(mediaDialog.selection.cover)]
            }
            Label {
                width: parent.width; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                text: mediaDialog.selection.provider + (mediaDialog.selection.snapshotAt
                    ? " · Snapshot " + mediaDialog.selection.snapshotAt : "")
            }
            Label {
                width: parent.width; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                color: theme.inkDim
                text: "Catalogue reference. Playback for this media is not connected in the artist preview. Opening the source leaves Colosseum."
            }
            KeyboardAction {
                focusOnPointer: false
                objectName: "vinylArtistMediaSource"
                visible: !root.artistData.liveMode && !!mediaDialog.selection.sourceUrl
                width: parent.width; height: 40
                accessibleName: "Open catalogue source in browser"
                accessibleDescription: mediaDialog.selection.sourceUrl
                onTriggered: Qt.openUrlExternally(mediaDialog.selection.sourceUrl)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Open catalogue source ↗"
                    color: theme.gold; font.family: theme.ui; font.pixelSize: 14
                }
            }
        }
    }

    Dialog {
        id: createDialog
        objectName: "vinylArtistCreatePlaylistDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 48)
        title: "Create playlist"
        modal: true
        palette.window: "#17181d"; palette.windowText: theme.ink
        palette.text: theme.ink; palette.base: "#22232a"
        palette.button: "#292a30"; palette.buttonText: theme.ink
        palette.highlight: theme.gold; palette.highlightedText: "#06070b"
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: {
            if (root.artistData.createPlaylist(playlistName.text)) {
                var list = root.artistData.liveMode ? root.artistData.playlists.find(function(p){return p.id === root.artistData.lastCreatedPlaylistId;}) : root.artistData.playlists[root.artistData.playlists.length - 1];
                Qt.callLater(function() { playlistDialog.selection = list; playlistDialog.open(); });
            } else if (root.artistData.liveMode) {
                Qt.callLater(function() { createDialog.open(); });
            }
        }
        Column {
            width: parent.width; spacing: 14
            Label {
                width: parent.width
                text: root.artistData.liveMode ? "Start with the displayed songs. Playlists are saved to this profile." : "Start with the displayed songs. This prototype keeps playlists for this session."
                wrapMode: Text.WordWrap
            }
            TextField {
                id: playlistName
                objectName: "vinylArtistPlaylistName"
                width: parent.width
                placeholderText: "Playlist name"; maximumLength: 80
            }
        }
        onOpened: {
            footer.standardButton(DialogButtonBox.Ok).objectName = "vinylArtistPlaylistConfirm";
            footer.standardButton(DialogButtonBox.Cancel).objectName = "vinylArtistPlaylistCancel";
            playlistName.forceActiveFocus();
        }
        onRejected: root.restoreDialogFocus()
    }

    Dialog {
        id: savedPlaylistsDialog
        objectName: "vinylArtistSavedPlaylistsDialog"
        parent: Overlay.overlay; anchors.centerIn: parent
        width: Math.min(520,parent.width-48); height: Math.min(500,parent.height-80)
        title: "Your playlists"; modal:true; standardButtons:Dialog.Close
        onRejected: root.restoreDialogFocus()
        palette.window:"#17181d"; palette.windowText:theme.ink; palette.text:theme.ink
        contentItem: ListView {
            objectName:"vinylArtistSavedPlaylistsList"
            clip:true; model:root.artistData.playlists
            delegate: ItemDelegate {
                required property var modelData
                required property int index
                objectName:"vinylArtistSavedPlaylist_"+index
                width:ListView.view.width; text:modelData.name
                onClicked:{savedPlaylistsDialog.close();playlistDialog.selection=modelData;playlistDialog.open();}
            }
        }
    }

    Dialog {
        id: playlistDialog
        objectName: "vinylArtistPlaylistDialog"
        property var selection: ({name:"",songs:[]})
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(520, parent.width - 48)
        height: Math.min(500, parent.height - 80)
        title: selection.name
        onRejected: root.restoreDialogFocus()
        modal: true
        palette.window: "#17181d"; palette.windowText: theme.ink
        palette.text: theme.ink; palette.base: "#22232a"
        palette.button: "#292a30"; palette.buttonText: theme.ink
        palette.highlight: theme.gold; palette.highlightedText: "#06070b"
        standardButtons: Dialog.Close
        contentItem: ListView {
            objectName:"vinylArtistPlaylistSongsList"
            clip: true; model: playlistDialog.selection.songs.length; spacing: 4
            delegate: ItemDelegate {
                readonly property var modelData: playlistDialog.selection.songs[index]
                required property int index
                objectName: "vinylArtistPlaylistSong_" + index
                width: ListView.view.width
                text: modelData.track.title + (modelData.unavailable ? " · Unavailable" : "")
                enabled: !modelData.unavailable
                onClicked: { root.songRequested(modelData); playlistDialog.close(); }
            }
        }
    }
}
