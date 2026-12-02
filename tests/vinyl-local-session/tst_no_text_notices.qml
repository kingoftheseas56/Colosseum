import QtQuick
import QtQuick.Controls
import QtTest

// THE RULE (Hemanth): Vinyl never shows a text notification - not success, not failure, not
// transient, not sticky. An outcome is state on the thing that changed (a row, a mark, a button
// state, an unavailable card), never a sentence.
//
// This guard drives every failure path that used to speak (unmatched discover item, invalid
// lookup, failed song download, import outcomes, album download failure, artist opened by name),
// and then injects the old sentences into every diagnostic channel the runtime keeps. After each
// step it walks the whole Vinyl world - every visible Text/Label on every route, plus the overlay
// layer - and fails on any inventoried sentence. It also asserts the old notice surfaces no longer
// exist. Negative control: put one notice Text back and this file fails.
TestCase {
    id: test
    name: "VinylNoTextNotices"
    when: windowShown
    property var host: null
    property var runtime: null

    // Every notice/status sentence Vinyl could render (agents/vinyl-home-overhaul inventory), as
    // fragments. Loading labels, plain empty-list labels and control labels ("Retry", "Unavailable")
    // are deliberately not here.
    readonly property var inventory: [
        "Couldn't look up", "Couldn't find", "Couldn't play", "Couldn't open", "This pick is unavailable",
        "Select it again", "Try another one", "Imported ", "Updated ", "Choose an identity option",
        "No tracks were added", "Could not start the local import", "Could not open local music",
        "Import cancelled", "Your library was kept", "could not be saved", "could not be downloaded",
        "This song could not", "Skipped ", "not available.", "The video is unavailable", "Audio is still playing",
        "Audio could not be restored", "This source cannot play the video", "The source did not respond",
        "Returning to audio", "Try again", "Couldn't reach the catalogue", "As of ", "(cached)",
        "Genre results may be incomplete", "Collections could not load", "Music could not load",
        "different selection", "Could not start the album download", "will play next", "added to the queue",
        "could not be added", "Could not update recommendations", "Could not save feedback", "Saved to Library",
        "Radio could not", "Radio finished", "Catalogue unavailable", "Some recommendations could not",
        "Could not load your music", "Could not refresh this shelf", "Could not load this shelf",
        "Choose an artist from catalogue search", "disambiguate", "Showing cached artist", "Showing catalogue search matches",
        "Offline \u00b7", "search is limited", "queue is full", "could not be restored", "could not be requested",
        "Music is unavailable for this profile", "The saved item has been kept", "Unavailable tracks were left out",
        "selected songs are unavailable", "releases could not be loaded", "No longer available", "no longer available",
        "Artist radio is unavailable", "No local songs are available", "Local audio is unavailable",
        "The local import could not", "The album download failed", "Synthetic", "Lookup failed", "Album request failed",
        "Artist request failed", "Disk unavailable"
    ]
    // Any sentence about something that happened or went wrong, whatever its exact wording.
    readonly property var eventPatterns: [
        /could(n't| not)|couldn.t|can.t be|cannot be/i,
        /(select|open|try|choose)\b.*\bagain/i,
        /\bfail(ed|ure)\b/i,
        /\b(no longer|is not|are not|isn.t)\b.*\bavailable\b/i,
        /\b(was|were|been) (added|saved|imported|skipped|removed|restored)\b/i
    ]

    Component { id: windowFactory; Window { width: 1280; height: 700; visible: true } }
    Component {
        id: sourceFactory
        QtObject {
            property int serial: 0
            property var artist: ({})
            property var artistAlbums: []
            property var artistSingles: []
            property var artistMedia: ({})
            property var artistIdentity: ({})
            property var artistArtwork: ({})
            property bool artistBusy: false
            property bool artistCatalogueBusy: false
            property string artistError: ""
            property bool cached: false
            property bool refuse: false
            property var calls: ({})
            property var canceled: []
            signal completed(string lane, int requestId, var data, string error)
            function request(lane: string, operation: string, id: string): int {
                if (refuse) return -1;
                calls[lane] = {operation: operation, value: id, id: ++serial};
                return serial;
            }
            function cancel(lane: string) { canceled.push(lane); }
            function setAlbums(albums) {}
            function openArtist(ref) { artist = ref; artistCatalogueBusy = true; artistBusy = true; }
            function leaveArtist() { artist = {}; artistCatalogueBusy = false; artistBusy = false; }
            function retryArtist() { artistCatalogueBusy = true; artistBusy = true; artistError = ""; }
        }
    }
    Component {
        id: preferencesFactory
        QtObject {
            property bool vinylTasteAnswered: true
            property var vinylTasteArtists: ["a", "b", "c", "d", "e"].map(letter => ({
                id: "ytm:artist:UC" + letter.repeat(22), title: letter
            }))
            signal vinylTasteChanged()
            function setVinylTasteSelections(answered, artists) {
                vinylTasteAnswered = answered; vinylTasteArtists = artists; vinylTasteChanged(); return true;
            }
        }
    }
    Component {
        id: downloadsFactory
        QtObject {
            property int queueRevision: 0
            property int enqueues: 0
            function enqueueMusic(album, index, scope) { enqueues++; return ""; }   // the download is refused
            function musicResource(scope, videoId) { return {url: ""}; }
        }
    }
    Component {
        id: albumTorrentsFactory
        QtObject {
            property var marked: []
            property var pending: []
            signal rowsReady(string handle, var rows)
            signal searchFinished(string handle, string error)
            signal albumReady(string profileScope, var paths)
            signal albumFailed(string profileScope, string error)
            signal albumDeleted(string folder)
            signal downloadedChanged()
            property string lastError: "The torrent engine refused this album."
            function downloadedAlbums() { return []; }
            function startSearch(category, query) { return "search"; }
            function cancelSearch(handle) {}
            function downloadAlbum(row, scope) { return false; }
            function markImported(paths) { marked = marked.concat([Array.from(paths)]); }
            function pendingImports(scope) { return pending; }
        }
    }

    function cleanup() {
        if (runtime) { runtime.destroy(); wait(0); runtime = null; }
        if (host) { host.close(); host.destroy(); wait(0); host = null; }
    }
    function prepare() {
        host = windowFactory.createObject(test);
        const component = Qt.createComponent("../../qml/vinyl/VinylAppWorld.qml");
        compare(component.status, Component.Ready, component.errorString());
        runtime = component.createObject(host.contentItem, {width: 1280, height: 700, hostReady: false, deferInitialRestore: true});
        verify(runtime !== null, component.errorString());
        tryCompare(runtime, "componentReady", true);
        runtime.worldData.preferencesStore = createTemporaryObject(preferencesFactory, test);
        const source = createTemporaryObject(sourceFactory, test);
        runtime.session.source = source;
        runtime.hostReady = true;
        tryCompare(runtime, "canEnterVinyl", true);
        tryCompare(runtime, "ready", true);
        runtime.showLibrary();
        host.requestActivate();
        tryCompare(host, "active", true);
        return source;
    }

    // ---- the walker ----
    function collect(object, out) {
        if (!object || !object.visible) return;
        if (typeof object.text === "string" && object.text.length > 0 && object.width > 0 && object.height > 0
                && object.opacity > 0.01 && object.font !== undefined)
            out.push({name: object.objectName || "(unnamed)", text: object.text});
        for (const child of object.children || []) collect(child, out);
        // Popup/Dialog content lives in the overlay, not under its parent item.
        if (object.contentItem && object.contentItem !== object) collect(object.contentItem, out);
    }
    function visibleTexts() {
        const out = [];
        collect(runtime, out);
        collect(Overlay.overlay, out);
        return out;
    }
    function assertNoNotice(context) {
        for (const entry of visibleTexts()) {
            for (const fragment of inventory)
                verify(entry.text.indexOf(fragment) < 0,
                       context + ": visible text \"" + entry.text + "\" (" + entry.name + ") contains inventoried notice \"" + fragment + "\"");
            if (entry.text === "Unavailable" || entry.text === "Retry") continue;   // state / control labels
            for (const pattern of eventPatterns)
                verify(!pattern.test(entry.text),
                       context + ": visible text \"" + entry.text + "\" (" + entry.name + ") reads as a notice (" + pattern + ")");
        }
    }
    // Put every old sentence into every diagnostic channel the runtime still keeps, on every route.
    function injectEverySentence() {
        const lines = inventory.join(" / ");
        runtime.session.browseError = lines;
        runtime.session.catalogueNotice = lines;
        runtime.session.personalError = lines;
        runtime.homeListeningError = lines;
        runtime.worldData.personalError = lines;
        runtime.personalLibrary.personalError = lines;
        runtime.artistData.personalError = lines;
    }

    function test_noticeSurfacesNoLongerExist() {
        prepare();
        compare(findChild(runtime, "vinylStatus"), null, "the footer status text is gone");
        compare(findChild(runtime, "vinylBarNotice"), null, "the player bar notice slot is gone");
        compare(findChild(runtime, "vinylQueueActionFeedback"), null, "the queue panel feedback line is gone");
        compare(findChild(runtime, "vinylNoticeTimer"), null, "the notice timer is gone");
        verify(runtime.session.notice === undefined && runtime.session.showNotice === undefined
               && runtime.session.downloadNotice === undefined, "the session has no notice state");
        verify(runtime.importStatus === undefined && runtime.discoverStatus === undefined && runtime.homeRadioStatus === undefined);
        // Real controls survive: only the sentence went, not the Retry buttons.
        verify(findChild(runtime, "vinylRetryTrack") !== null);
        verify(findChild(runtime, "vinylCatalogueRetry") !== null);
        assertNoNotice("idle library");
    }

    function test_unmatchedDiscoverItemMarksTheCardUnavailable() {
        const source = prepare();
        const pick = {id: "olimpo-fixture", kind: "songs", title: "Olimpo", artist: "Neton Vega", catalogueCard: true};
        runtime.resolveDiscoverItem(pick, "open", true);
        verify(runtime.pendingDiscoverItem);
        assertNoNotice("lookup pending");
        source.completed("catalogue-item", runtime.pendingDiscoverItem.id,
                         {version: 1, id: pick.id, kind: "songs", matched: false}, "");
        compare(runtime.pendingDiscoverItem, null);
        compare(runtime.session.unavailableCatalogueIds[pick.id], true, "the pick itself is marked unavailable");
        verify(!runtime.session.failedCatalogueOpenIds[pick.id], "A terminal miss is distinct from a retryable failure.");
        compare(runtime.page, "library", "the route is unchanged");
        assertNoNotice("unmatched pick");
        // The existing (non-gold) unavailable state on the card, never a sentence.
        const component = Qt.createComponent("../../qml/vinyl/VinylItemCard.qml");
        compare(component.status, Component.Ready, component.errorString());
        const card = component.createObject(runtime, {worldData: runtime.worldData, item: pick, x: 0, y: 0, width: 196});
        verify(card !== null);
        compare(card.itemUnavailable, true);
        compare(card.primaryAvailable, false, "an unavailable pick cannot be opened or played");
        compare(card.captionDetail, "Unavailable");
        const other = component.createObject(runtime, {worldData: runtime.worldData,
            item: {id: "another", kind: "songs", title: "Another", artist: "A", catalogueCard: true}, width: 196});
        compare(other.itemUnavailable, false, "only the missed pick is marked");
        card.destroy(); other.destroy();
    }

    function test_invalidLookupMarksRetryWithoutChangingPlayback() {
        const source = prepare();
        const pick = {id: "invalid-fixture", kind: "songs", title: "Invalid", artist: "A", catalogueCard: true};
        for (const reply of [{data: {}, error: "Lookup failed."},
                             {data: {version: 2, id: pick.id, kind: "songs", matched: true}, error: ""},
                             {data: {version: 1, id: "someone-else", kind: "songs", matched: true}, error: ""}]) {
            runtime.resolveDiscoverItem(pick, "open", true);
            verify(runtime.pendingDiscoverItem);
            source.completed("catalogue-item", runtime.pendingDiscoverItem.id, reply.data, reply.error);
            compare(runtime.pendingDiscoverItem, null, "the pending lookup clears");
            compare(runtime.page, "library", "same route");
            verify(runtime.session.unavailableCatalogueIds[pick.id] !== true, "an invalid reply is not a miss");
            compare(runtime.session.failedCatalogueOpenIds[pick.id],true);
            compare(runtime.session.queue.length, 0, "previous playback untouched");
            assertNoNotice("invalid lookup");
        }
        // A request that cannot even start.
        runtime.session.markCatalogueOpenFailed(pick.id,false);
        source.refuse = true;
        runtime.resolveDiscoverItem(pick, "open", true);
        compare(runtime.pendingDiscoverItem, null);
        compare(runtime.session.failedCatalogueOpenIds[pick.id],true);
        const component = Qt.createComponent("../../qml/vinyl/VinylItemCard.qml");
        compare(component.status, Component.Ready, component.errorString());
        const card = component.createObject(runtime, {worldData:runtime.worldData,item:pick,width:196});
        verify(card);
        verify(card.catalogueOpenFailed);
        verify(card.primaryAvailable, "The failed card remains actionable for retry.");
        compare(card.accessibleName,"Retry Invalid");
        assertNoNotice("lookup that could not start");
        card.destroy();
    }

    function test_resolutionFailureDuringAlbumOpenMarksOriginalCard() {
        const source = prepare();
        const pick = {id:"chart-album-id",kind:"albums",title:"Album from chart",catalogueCard:true};
        runtime.resolveDiscoverItem(pick,"open",true);
        source.completed("catalogue-item",runtime.pendingDiscoverItem.id,
                         {version:1,id:pick.id,kind:pick.kind,matched:true,albumId:"provider-album-id"},"");
        verify(runtime.pendingAlbumRoute);
        compare(runtime.pendingAlbumRoute.openKey,pick.id);
        source.completed("browse",runtime.session.browseRequest,{},"Could not load album");
        compare(runtime.pendingAlbumRoute,null);
        compare(runtime.session.failedCatalogueOpenIds[pick.id],true);
        verify(!runtime.session.failedCatalogueOpenIds["provider-album-id"]);
        compare(runtime.page,"library");
        assertNoNotice("provider album failed after chart resolution");
    }

    function test_failedSongDownloadReturnsTheButtonToDownload() {
        prepare();
        const downloads = createTemporaryObject(downloadsFactory, test);
        runtime.session.downloadStore = downloads;
        const album = {id: "dl-album", origin: "youtube-music", title: "Album", artists: ["Artist"],
            tracks: [{id: "dl-track", videoId: "abcdefghijk", title: "Song", available: true}]};
        verify(runtime.session.canDownloadSong(album, 0));
        verify(!runtime.session.downloadSong(album, 0), "the refused download reports false");
        compare(downloads.enqueues, 1);
        verify(!runtime.session.isSongDownloaded(album, 0), "the song is still not Downloaded: its button is Download");
        verify(runtime.session.canDownloadSong(album, 0), "so the Download action is offered again");
        assertNoNotice("failed song download");
    }

    function test_importOutcomesAreStateAndTheDownloadStaysDownloaded() {
        prepare();
        const torrents = createTemporaryObject(albumTorrentsFactory, test);
        runtime.albumTorrentService = torrents;
        const paths = ["D:/Music/Album-ABC/01.flac"];
        // A clean import files the album in the ledger.
        runtime.finishImport({imported: 3, albums: 1, errors: [], pendingIdentity: false, paths: paths});
        compare(torrents.marked.length, 1);
        compare(torrents.marked[0], paths);
        assertNoNotice("clean import");
        // R1: a failed Library import never marks the download filed (it stays Downloaded, with
        // imported:false in the ledger) and says nothing.
        runtime.finishImport({imported: 0, albums: 0, errors: ["The local import could not be saved. Your previous library was kept."],
                              pendingIdentity: false, paths: ["D:/Music/Album-DEF/01.flac"]});
        compare(torrents.marked.length, 1, "a failed import is not marked filed");
        assertNoNotice("failed import");
        // An identity question is the chooser's own state, and not yet a success either.
        runtime.finishImport({imported: 0, albums: 0, errors: [], pendingIdentity: true, paths: ["D:/Music/Album-GHI/01.flac"]});
        compare(torrents.marked.length, 1);
        assertNoNotice("identity chooser pending");
        // Next time Vinyl opens, the ledger's pending album is queued for the importer again.
        torrents.pending = [{id: "p".repeat(40), paths: ["D:/Music/Album-DEF/01.flac"]}];
        runtime.queuePendingAlbumImports();
        tryVerify(() => runtime.pendingAlbumImports.length === 0 && !runtime.importing, 3000,
                  "the durable retry hands the album to the importer");
        assertNoNotice("retried import");
        // Cancelling an import reports nothing in words either.
        runtime.session.cancelImport();
        assertNoNotice("cancelled import");
    }

    function test_albumDownloadFailureIsNotAVinylSentence() {
        prepare();
        const torrents = createTemporaryObject(albumTorrentsFactory, test);
        runtime.albumTorrentService = torrents;
        torrents.albumFailed(runtime.session.profileScope, "The album download failed.");
        wait(30);
        assertNoNotice("album download failed");
        // A start that is refused leaves no sentence and no notice state.
        verify(!torrents.downloadAlbum({}, runtime.session.profileScope));
        wait(30);
        assertNoNotice("album download refused");
    }

    function test_artistOpenedByNameNeverAsksOrExplains() {
        const source = prepare();
        runtime.showArtist({name: "Nick Cave & The Bad Seeds"});
        verify(runtime.artistData.loading);
        assertNoNotice("artist loading");
        // Whatever the catalogue says about this name (including the old disambiguation text),
        // the page shows its cards or its empty state, never a sentence.
        source.artistError = "Choose an artist from catalogue search to disambiguate this name.";
        source.artistCatalogueBusy = false;
        source.artistBusy = false;
        const retry = findChild(runtime, "vinylCatalogueRetry");
        tryVerify(() => retry.visible && retry.enabled, 3000, "Retry is the whole failure state");
        assertNoNotice("artist by name, ambiguous");
        const empty = findChild(runtime, "vinylArtistEmptyReleases");
        verify(!empty || !empty.visible || empty.text.indexOf("could not") < 0);
    }

    function test_noDiagnosticChannelRendersOnAnyRoute() {
        const source = prepare();
        const record = {id: "detail-album", title: "Fixture album", origin: "local", artists: ["Fixture artist"],
            tracks: [{id: "detail-track", title: "Fixture song", seconds: 20, available: true}]};
        injectEverySentence();
        assertNoNotice("library with every channel loaded");
        runtime.showHome();
        injectEverySentence();
        tryCompare(runtime, "page", "home");
        wait(30);
        assertNoNotice("home with every channel loaded");
        runtime.openAlbum(record.id);
        source.completed("browse", runtime.session.browseRequest, record, "");
        tryCompare(runtime, "page", "album");
        injectEverySentence();
        wait(30);
        assertNoNotice("album with every channel loaded");
        runtime.showBrowseSong(record, 0);
        tryCompare(runtime, "page", "song");
        injectEverySentence();
        wait(30);
        assertNoNotice("song with every channel loaded");
        runtime.showArtist({name: "Fixture artist", id: "fixture-artist"});
        tryCompare(runtime, "page", "artist");
        source.artistError = "Artist request failed.";
        source.artistCatalogueBusy = false;
        source.artistBusy = false;
        injectEverySentence();
        wait(30);
        assertNoNotice("artist with every channel loaded");
        runtime.page = "mix";
        injectEverySentence();
        wait(30);
        assertNoNotice("mix with every channel loaded");
        runtime.showLibrary();
        injectEverySentence();
        wait(30);
        assertNoNotice("back on the library");
    }
}
