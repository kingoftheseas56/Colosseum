import QtQuick
import ".."

// The same search surface as Tankoban and Theatre, fed by the existing Vinyl
// session. This adapter owns presentation only; provider IDs and cursors stay
// with the catalogue, and taste choices stay with the recommendation service.
SearchSurface {
    id: page
    required property var session
    required property var worldData
    property bool artistPicker: false
    property var initialState: null
    readonly property int selectedArtistCount: worldData.usesRecommendationService
        ? Number(worldData.recommendationService.draftArtistCount) || 0 : worldData.pickerDraft.length
    searchMode: "Vinyl"
    placeholder: artistPicker ? "Search artists…" : "Search artists, albums, songs & playlists…"
    coverAspect: 1
    // The taste picker is an artist selection flow, not the world search.
    unifiedLayout: !artistPicker
    activateTopOnEnter: unifiedLayout
    resultFilters: [qsTr("Everything"), qsTr("Artists"), qsTr("Albums"), qsTr("Songs")]
    readonly property string filteredKind: ["", "artists", "albums", "songs"][resultFilter] || ""
    unifiedResults: {
        const rows = filteredKind ? results.filter(row => row.data.kind === filteredKind) : results;
        const lead = (rows.includes(provider.matchedSong) ? provider.matchedSong : null)
            || rows.find(row => searchKey(row.title) === searchKey(query)) || rows[0];
        return lead ? [lead, ...rows.filter(row => row !== lead)].map(row => unifiedEntry(row)) : [];
    }
    unifiedPageGroups: provider.groups.filter(group => (!filteredKind || group.key === filteredKind)
        && (group.hasMore || group.error))
    // The legacy layout still shows failures through its group retry control.
    showSearchErrorSummary: false
    showGroupErrorText: false
    resultPresentation: artistPicker || unifiedLayout ? null : vinylResult
    resultOpenFailure: artistPicker ? null : page.failedAlbumOpen

    function unifiedEntry(row) {
        const item = row.data;
        const record = item.record || {};
        const artist = item.kind === "artists";
        const song = item.kind === "songs";
        const playlist = item.kind === "catalogue-playlists";
        const single = String(record.type || item.type || "").toLowerCase() === "single";
        const credits = item.artists?.length ? item.artists : record.artists;
        const credit = credits?.length ? credits.join(", ") : item.artist || row.subtitle;
        const action = artist ? qsTr("Open artist") : song ? qsTr("Play")
            : playlist ? qsTr("Open playlist") : qsTr("Open album");
        return {
            title: row.title,
            subtitle: artist ? qsTr("Artist") : [credit, item.year || record.year].filter(Boolean).join("   ·   "),
            description: artist ? "" : song ? qsTr("Song") : playlist ? qsTr("Playlist")
                : single ? qsTr("Single") : qsTr("Album"),
            actionLabel: failedAlbumOpen(item) ? qsTr("Retry %1").arg(row.title) : action,
            cover: row.cover, aspect: 1, local: false, round: artist, data: item
        };
    }

    function failedAlbumOpen(item) {
        if (!item.id || (item.kind !== "albums" && item.kind !== "catalogue-playlists"))
            return false;
        const failures = page.session.failedCatalogueOpenIds;
        return !!failures && failures[String(item.id)] === true;
    }
    resultLoadingPresentation: artistPicker || unifiedLayout ? null : vinylLoading
    Component {
        id: vinylLoading
        Item {
            id: placeholder
            readonly property var loadingHost: parent
            readonly property string kind: loadingHost ? loadingHost.loadingKind : ""
            readonly property bool artist: kind === "artists"
            readonly property bool song: kind === "songs"
            readonly property real artworkHeight: artist ? width * 1.084 : width
            readonly property real songPaperHeight: width * 0.3
            implicitHeight: artworkHeight + (song ? 0 : artist ? 8 : 53)
            Accessible.ignored: true
            Rectangle {
                width: parent.width; height: placeholder.artworkHeight
                radius: placeholder.artist ? width * 0.1 : 7
                color: "#202126"; border.width: 1; border.color: "#393a40"
                Rectangle {
                    visible: placeholder.artist
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.width * 0.065
                    width: parent.width * 0.758; height: width; radius: width / 2
                    color: "#101115"; border.width: 1; border.color: "#34353b"
                    Rectangle { anchors.centerIn: parent; width: parent.width * 0.6; height: width
                        radius: width / 2; color: "#2d2e34" }
                }
                Rectangle {
                    visible: !placeholder.artist
                    x: 6; y: 6; width: parent.width - 12; height: width
                    color: "#2c2d33"
                }
                Rectangle {
                    visible: placeholder.kind === "albums"
                    x: 7; y: 6; width: 7; height: parent.width - 12
                    color: "#44454b"
                }
                Rectangle {
                    visible: placeholder.song
                    x: 6; y: parent.height - height - 6; width: parent.width - 12
                    height: placeholder.songPaperHeight
                    color: "#45454a"
                }
                Column {
                    visible: placeholder.artist || placeholder.song
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: placeholder.artist ? parent.height * 0.85
                        : parent.height - 6 - (placeholder.songPaperHeight + height) / 2
                    width: parent.width * 0.56; spacing: 7
                    Rectangle { width: parent.width; height: 7; radius: 3; color: "#62636a" }
                    Rectangle { visible: placeholder.song; anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width * 0.65; height: 5; radius: 2; color: "#62636a" }
                }
            }
            Column {
                visible: !placeholder.artist && !placeholder.song
                y: placeholder.artworkHeight + 14
                width: parent.width; spacing: 7
                Rectangle { width: parent.width * 0.72; height: 8; radius: 3; color: "#3b3c43" }
                Rectangle { width: parent.width * 0.48; height: 6; radius: 3; color: "#303137" }
            }
        }
    }
    Component {
        id: vinylResult
        VinylItemCard {
            // The shared search surface owns mouse, keyboard, and accessible actions.
            readonly property var presentationHost: parent
            readonly property var entry: presentationHost ? presentationHost.entry : null
            item: entry && entry.data ? entry.data : ({id:"",title:"",kind:""})
            worldData: page.worldData
            catalogueOpenFailed: page.resultRequiresRetry(entry)
            showArtistKindLabel: true
            pointerEnabled: false
            focusEnabled: false
            showFocusFrame: false
            Accessible.ignored: true
        }
    }
    primaryIcon: Qt.resolvedUrl(artistPicker ? "../../assets/icons/lucide/bookmark-plus.svg" : "../../assets/icons/lucide/chevron-right.svg")
    keepOpenOnActivation: artistPicker
    // Profile teardown may already have rebound the global history owner.
    // Commit on explicit submit/open/back, never while this page is destroyed.
    commitOnDestruction: false
    historyStore: worldData.searchHistoryStore
    searchProvider: provider
    topResult: unifiedLayout ? unifiedResults[0] || null
        : provider.matchedSong || results.find(row => searchKey(row.title) === searchKey(query)) || results[0] || null
    bottomInset: 88

    Theme { id: footerTheme }
    Glass {
        objectName: "vinylArtistSelectionFooter"
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: 88; z: 10; visible: page.artistPicker
        backdrop: page.backdrop; radius: 0; tint: 0.12; scrim: 0.90
        Column {
            anchors.left: parent.left; anchors.leftMargin: page.phoneNarrow ? 16 : footerTheme.margin
            anchors.right: selectionActions.left; anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                width: parent.width; text: qsTr("Pick a few artists you love")
                color: footerTheme.ink; font.family: footerTheme.display
                font.pixelSize: page.phoneNarrow ? 18 : 22; elide: Text.ElideRight
            }
            Text {
                width: parent.width; text: page.selectedArtistCount+" selected"
                color: footerTheme.inkDim; font.family: footerTheme.ui; font.pixelSize: 12
            }
        }
        Row {
            id: selectionActions
            anchors.right: parent.right; anchors.rightMargin: page.phoneNarrow ? 16 : footerTheme.margin
            anchors.verticalCenter: parent.verticalCenter; spacing: 12
            VinylWorldButton {
                objectName: "vinylSearchPickerCancel"
                label: "Cancel artist selection"; symbol: "cancel"; backdrop: page.backdrop
                onTriggered: page.worldData.cancelTasteEdit()
            }
            VinylWorldButton {
                objectName: "vinylSearchPickerDone"
                enabled: page.selectedArtistCount > 0
                label: "Continue"; symbol: "check"; selected: true; backdrop: page.backdrop
                onTriggered: page.worldData.answerPicker()
            }
        }
    }

    function captureState(item) {
        return {query: query, catalogue: session.captureCatalogue(),
            expanded: expandedGroups.slice(), filter: resultFilter, y: resultScroller?.contentY || 0,
            resultId: String(item && item.id || ""), resultKind: String(item && item.kind || "")};
    }

    function searchKey(text) {
        return String(text || "").normalize("NFKC").toLowerCase().replace(/’/g, "'").trim().replace(/\s+/g, " ");
    }

    // "Starboy (feat. Daft Punk)" is the song people mean by "starboy".
    function songKey(title) {
        return searchKey(String(title || "").replace(/\s*[(\[](feat\.?|ft\.?|featuring|with)\s[^)\]]*[)\]]/gi, ""));
    }

    function creditedArtists(song, artistRows) {
        const record = song.data.record || {};
        const names = record.artists || [];
        const ids = record.artistIds || [];
        const credits = [];
        const seen = new Set();
        for (let index = 0; index < names.length; index++) {
            const id = ids[index];
            if (!names[index] || !/^ytm:artist:UC[A-Za-z0-9_-]{22}$/.test(id || "") || seen.has(id))
                continue;
            const existing = artistRows.find(row => row.data.artistId === id || row.data.id === id);
            credits.push(existing || {title: names[index], cover: "", subtitle: qsTr("Artist"), round: true,
                data: {id: id, artistId: id, kind: "artists", title: names[index], artist: names[index]}});
            seen.add(id);
        }
        return credits;
    }

    QtObject {
        id: provider
        property string currentQuery: ""
        readonly property bool showSuggestions: page.artistPicker
        readonly property bool loading: page.artistPicker ? page.worldData.artistSearchLoading
            : page.session.catalogueQuery === currentQuery && Object.keys(page.session.catalogueRequests).length > 0
        readonly property string error: page.artistPicker ? page.worldData.artistSearchError
            : !page.session.source || page.session.source.catalogueSearchVersion !== 1 ? "unavailable" : ""
        readonly property var catalogueGroups: {
            if (currentQuery !== page.query.trim()) return [];
            if (page.artistPicker) {
                var selected = page.worldData.pickerDraft;
                var artists = page.worldData.artistOptions(currentQuery).map(function(item) {
                    return {title: item.title, cover: item.cover, round: true,
                        selected: selected.indexOf(item.key) >= 0, subtitle: "Artist", data: item};
                });
                return [{key: "artists", group: "Artists", items: artists,
                    loading: page.worldData.artistSearchLoading, error: page.worldData.artistSearchError,
                    hasMore: page.worldData.artistSearchHasMore}];
            }
            if (!currentQuery || page.session.catalogueQuery !== currentQuery) return [];
            return ["artists", "songs", "albums", "playlists"].map(function(kind) {
                var result = page.session.cataloguePages[kind] || {};
                var rows = (result.items || []).map(function(item) {
                    var record = (result.records || []).find(function(album) { return album.id === (item.albumId || item.id); });
                    return {title: item.title, cover: item.cover || "", round: kind === "artists",
                        subtitle: item.subtitle || (kind === "artists" ? "Artist" : ""),
                        data: Object.assign({}, item, {kind:item.kind || kind, record: record || null})};
                });
                return {key: kind, group: kind.charAt(0).toUpperCase() + kind.slice(1), items: rows,
                    loading: !!page.session.catalogueRequests[kind], error: result.error || "",
                    hasMore: Object.keys(result.nextCursor || {}).length > 0};
            });
        }
        readonly property var matchedSong: {
            if (page.artistPicker) return null;
            const needle = page.searchKey(currentQuery);
            const songs = catalogueGroups.find(group => group.key === "songs");
            if (!songs || !needle) return null;
            // A name can be both an artist and a song. The first page of songs tells which one
            // was meant: "eminem" is mostly songs by Eminem, "rabbit run" is songs called that.
            const firstSongs = songs.items.slice(0, 20);
            const titled = firstSongs.filter(row => page.songKey(row.title) === needle);
            const artists = catalogueGroups.find(group => group.key === "artists").items
                .filter(row => page.searchKey(row.title) === needle).map(row => row.data.artistId || row.data.id);
            const credited = firstSongs.filter(row => (row.data.record?.artistIds || []).some(id => artists.includes(id)));
            return credited.length > titled.length ? null : titled[0] || null;
        }
        readonly property var groups: catalogueGroups.map(function(group) {
            if (group.key !== "artists" || !matchedSong) return group;
            const credits = page.creditedArtists(matchedSong, group.items);
            return credits.length ? Object.assign({}, group, {items: credits, loading: false, error: "", hasMore: false})
                                  : group;
        })
        readonly property var results: groups.reduce(function(all, group) { return all.concat(group.items); }, [])
        function cancel() {
            if (page.artistPicker) return;
            page.session.cancelCatalogueRequests();
            if (page.session.browseOperation === "catalogueSearch") page.session.browsing = false;
        }
        function search(value) {
            currentQuery = value;
            if (page.artistPicker) { page.worldData.setArtistSearchQuery(value); return; }
            if (error) return;
            if (value.length < 2) { page.session.clearCatalogue(); return; }
            if (page.session.catalogueQuery !== value) page.session.searchCatalogue(value, "albums", false);
            page.session.catalogueKinds.forEach(function(kind) {
                var result = page.session.cataloguePages[kind] || {};
                if (!Array.isArray(result.items) || result.error) page.session.requestCataloguePage(kind, false);
            });
        }
        function loadMore(kind) {
            if (page.artistPicker) {
                if (page.worldData.artistSearchError) page.worldData.retryArtistSearch();
                else page.worldData.loadMoreArtistSearch();
                return;
            }
            var result = page.session.cataloguePages[kind] || {};
            page.session.requestCataloguePage(kind, Object.keys(result.nextCursor || {}).length > 0);
        }
    }
    Component.onCompleted: {
        if (initialState && !artistPicker) {
            session.restoreCatalogue(initialState.catalogue);
            provider.currentQuery = initialState.query || "";
            restoreQuery(provider.currentQuery);
            searched = query.length >= 2;
            expandedGroups = initialState.expanded || [];
            resultFilter = initialState.filter || 0;
            const state = initialState;
            Qt.callLater(function() {
                if (page.resultScroller) page.resultScroller.contentY = state.y || 0;
                if (!page.focusResult(state.resultId, state.resultKind))
                    page.focusQuery();
            });
        } else if (artistPicker) {
            provider.currentQuery = worldData.artistSearchText;
            restoreQuery(provider.currentQuery);
        }
    }
}
