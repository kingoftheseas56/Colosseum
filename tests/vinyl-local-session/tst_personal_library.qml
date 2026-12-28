import QtQuick
import QtTest
import "../../qml/vinyl/VinylLibraryProjection.js" as LibraryProjection

TestCase {
    id: test
    name: "VinylPersonalLibraryNativeBridge"
    width: 960
    height: 720
    when: windowShown

    property var host: null
    property var world: null
    property var collection: null
    property var rawAlbum: null
    property string audioPath: ""

    Component {
        id: windowFactory
        Window { width: 960; height: 720; visible: true }
    }

    Component {
        id: collectionFactory
        QtObject {
            property var entries: []
            property int revision: 0
            property bool healthy: true
            property string persistenceError: ""
            property bool failWrites: false
            signal changed()

            function items(worldName) { return entries; }
            function has(worldName, id) {
                return entries.some(function(entry) { return entry.id === id; });
            }
            function replaceItems(worldName, removeIds, replacements) {
                if (failWrites || !healthy) {
                    persistenceError = "Synthetic Collection write failure.";
                    return false;
                }
                var removed = removeIds || [];
                var writes = replacements || [];
                var next = entries.filter(function(entry) {
                    return removed.indexOf(entry.id) < 0
                        && !writes.some(function(write) { return write.id === entry.id; });
                });
                writes.forEach(function(write) { next.push(write); });
                entries = next;
                persistenceError = "";
                revision++;
                changed();
                return true;
            }
            function add(worldName, entry) {
                return replaceItems(worldName, [], [entry]);
            }
            function seed(values) {
                entries = values.slice();
                revision++;
                changed();
            }
        }
    }

    Component {
        id: preferencesFactory
        QtObject {
            property bool vinylTasteAnswered: true
            property var vinylTasteArtists: ["a","b","c","d","e"].map(letter => ({id:"ytm:artist:UC"+letter.repeat(22),title:letter}))
            signal vinylTasteChanged()
            function setVinylTasteSelections(answered, artists) {
                vinylTasteAnswered=answered;vinylTasteArtists=artists;vinylTasteChanged();return true;
            }
        }
    }

    function albumFor(path) {
        return {
            id: "personal-test-album",
            title: "Personal Test Album",
            origin: "local",
            artists: ["Personal Test Artist"],
            artistIds: ["personal-test-artist"],
            cover: "",
            tracks: [
                {id:"personal-test-track-one", title:"Track One", artists:["Personal Test Artist"],
                    seconds:41, disc:1, number:1, available:true, localPath:path},
                {id:"personal-test-track-two", title:"Track Two", artists:["Personal Test Artist"],
                    seconds:53, disc:1, number:2, available:true, localPath:path}
            ]
        };
    }

    function albumEntry(album) {
        return {id:album.id, type:"album", title:album.title, cover:album.cover,
            artist:album.artists.join(" · "), browseId:album.id,
            payload:{version:1, album:album, saved:true}};
    }

    function rowAt(index) {
        var edition = world.session.normalize(rawAlbum);
        return world.session.rowFor(edition, 0, index);
    }

    function init() {
        if (typeof BridgeFixtures === "undefined" || typeof NativeSource === "undefined") {
            skip("Requires the vinyl_native_session_bridge runner.");
            return;
        }
        host = windowFactory.createObject(test);
        collection = collectionFactory.createObject(test);
        audioPath = BridgeFixtures.createIdentityAudio();
        rawAlbum = albumFor(audioPath);
        collection.seed([albumEntry(rawAlbum)]);

        var component = Qt.createComponent("../../qml/vinyl/VinylLiveWorld.qml");
        compare(component.status, Component.Ready, component.errorString());
        world = component.createObject(host.contentItem, {width:960, height:720});
        verify(world !== null);
        world.worldData.preferencesStore = createTemporaryObject(preferencesFactory,test);
        world.session.source = NativeSource;
        tryCompare(world,"canEnterVinyl",true);
        world.showLibrary();
        world.session.collectionStore = collection;
        world.session.refreshLibrary();
        world.personalLibrary.refreshModels();
        wait(0);
        verify(world.session.personalEnabled, "The real native session must bind to the fake Collection.");
    }

    function cleanup() {
        if (world) {
            world.destroy();
            wait(0);
            world = null;
        }
        if (host) {
            host.close();
            host.destroy();
            wait(0);
            host = null;
        }
        if (collection) {
            collection.destroy();
            wait(0);
            collection = null;
        }
        rawAlbum = null;
    }

    function openAlbumFixture(album) {
        world.session.shownEdition = world.session.normalize(album);
        world.page = "album";
        const page = findChild(host.contentItem, "vinylAlbumPage");
        tryCompare(page, "visible", true);
        return page;
    }

    function clickAlbumAction(page, name) {
        const action = findChild(page, name);
        verify(action && action.visible && action.enabled, name);
        verify(waitForRendering(page));
        const bottom = action.mapToItem(page.contentItem, 0, action.height).y;
        page.contentY = Math.max(0, Math.min(page.contentHeight - page.height, bottom - page.height + 36));
        verify(waitForRendering(action));
        const at = action.mapToItem(page, action.width / 2, action.height / 2);
        verify(at.y >= 0 && at.y < page.height,
               name + " must be reachable: y=" + at.y + " height=" + page.height + " scroll=" + page.contentY + " bottom=" + bottom);
        mouseClick(page, Math.round(at.x), Math.round(at.y));
    }

    function test_albumPlaylistMenuAndPicker_data() {
        return [{tag: "first-playlist", existing: false, partial: false},
                {tag: "existing-playlist-with-unavailable-track", existing: true, partial: true}];
    }

    function test_albumPlaylistMenuAndPicker(data) {
        if (data.existing) verify(world.personalLibrary.createPlaylist("Existing", []) !== "");
        if (data.partial) rawAlbum.tracks[1].available = false;
        const page = openAlbumFixture(rawAlbum);
        clickAlbumAction(page, "vinylAlbumMore");
        const menu = findChild(page, "vinylAlbumMenu");
        tryCompare(menu, "opened", true);
        const playlist = findChild(menu, "vinylAlbumPlaylist");
        const queue = findChild(menu, "vinylAlbumQueue");
        verify(playlist && playlist.visible && playlist.enabled && queue);
        verify(playlist.text !== queue.text, "Playlist and queue actions must differ");
        playlist.click();
        tryCompare(menu, "opened", false);
        verify(world.personalLibrary.pendingRows.length > 0, world.session.personalError || world.personalLibrary.personalError);
        const picker = findChild(world, "vinylPlaylistPicker");
        tryCompare(picker, "opened", true);
        compare(picker.pendingRows.length, data.partial ? 1 : 2);
        compare(picker.playlists.length, data.existing ? 1 : 0);
        if (data.existing) {
            const target = findChild(host.contentItem, "vinylPlaylistPickerPlaylist_0");
            verify(target);
            verify(target.activate(Qt.TabFocusReason));
        } else {
            const input = findChild(host.contentItem, "vinylPlaylistPickerName");
            tryCompare(input, "activeFocus", true);
            compare(input.placeholderText, "New playlist");
            input.text = "First album playlist";
            input.accepted();
        }
        tryCompare(picker, "opened", false);
        const records = world.session.personalRecords.playlists;
        compare(records.length, 1);
        compare(records[0].payload.occurrences.length, data.partial ? 1 : 2);
    }

    Component {
        id: albumTorrentsFixture
        QtObject {
            property var requests: []
            property var picks: []
            property var cancelled: []
            property bool allowDownload: true
            property string lastError: ""
            signal rowsReady(string handle, var rows)
            signal searchFinished(string handle, string error)
            signal albumReady(string profileScope, var paths)
            signal albumFailed(string profileScope, string error)
            signal changed()
            signal downloadedChanged()
            property var activeRows: []
            property var downloadedRows: []
            property var marked: []          // markImported(paths) calls: the ledger's imported:true
            property var pending: []         // pendingImports(scope): ledger rows still imported:false
            function activeDownloads() { return activeRows; }
            function downloadedAlbums() { return downloadedRows; }
            function markImported(paths) { marked = marked.concat([Array.from(paths)]); }
            function pendingImports(scope) { return pending; }
            function startSearch(category, query) {
                requests = requests.concat([[category, query]]);
                return "search-" + requests.length;
            }
            function cancelSearch(handle) { cancelled = cancelled.concat([handle]); }
            function downloadAlbum(row, scope) {
                picks = picks.concat([[row, scope]]);
                if (!allowDownload) lastError = "Fixture refused the album.";
                else {
                    activeRows = [{id: row.infoHash, state: "downloading", ratio: 0.5}];
                    changed();
                }
                return allowDownload;
            }
        }
    }

    function test_albumSourceStatePrefersTheActiveJob() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        const hash = "abcd".repeat(10);
        const row = {infoHash: hash.toUpperCase()};
        compare(world.albumRowDownload(row), null);
        service.downloadedRows = [{id: hash, availability: "ready"}];
        service.downloadedChanged();
        tryVerify(() => world.albumRowDownload(row)?.state === "done");
        service.activeRows = [{id: hash, state: "downloading", ratio: 0.5}];
        compare(world.albumRowDownload(row).state, "downloading");
        compare(world.albumRowDownload(row).ratio, 0.5);
    }

    function test_albumTankorentOpensSourcesAndDownloadsPickedRow() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        rawAlbum.title = "Personal Test Album (Deluxe Edition)";
        const page = openAlbumFixture(rawAlbum);
        clickAlbumAction(page, "vinylAlbumTankorent");
        tryCompare(world, "albumSourcesOpen", true);
        const sheet = findChild(world, "sourcesSheet");
        verify(sheet && sheet.visible);
        compare(sheet.subType, "music");
        compare(sheet.mode, "download");
        compare(service.requests, [["music", "Personal Test Artist Personal Test Album (Deluxe Edition)"]]);
        compare(service.picks.length, 0);
        service.searchFinished("search-1", "");
        compare(service.requests[1], ["music", "Personal Test Artist Personal Test Album"]);
        const result = { infoHash: "a".repeat(40), addonName: "Fixture", release: "Test album torrent",
                         seeders: 17, size: "200 MB", quality: "", streamKind: "Torrent" };
        service.rowsReady("search-1", [result]);
        compare(sheet.rowCount, 0, "Ignore stale results from the original query");
        service.rowsReady("search-2", [result]);
        tryCompare(sheet, "rowCount", 1);
        const row = findChild(sheet, "sourceRow_0");
        verify(row && waitForRendering(row));
        mouseClick(row);
        tryVerify(() => row.download.state === "downloading");
        verify(world.albumSourcesOpen, "Keep the row available to check progress or cancel.");
        mouseClick(row);
        compare(service.picks.length, 1);
        compare(service.picks[0][0].infoHash, result.infoHash);
        compare(service.picks[0][1], world.session.profileScope);
        compare(service.picks[0][0].albumTitle, "Personal Test Album (Deluxe Edition)",
                "the Downloads row is named after the album, not the torrent release");
        compare(service.picks[0][0].albumArtist, "Personal Test Artist");
        sheet.hide();
        tryCompare(world, "albumSourcesOpen", false);
        compare(service.cancelled, ["search-2"]);
        compare(world.page, "album");
        verify(world.session.notice === undefined, "Vinyl has no notice state: the dock pop and chip are the feedback");
        verify(world.importStatus === undefined);
        service.albumReady(world.session.profileScope, [audioPath]);
        tryVerify(() => world.session.library.some(entry => entry.id !== rawAlbum.id), 5000,
                  "A completed album is imported via Vinyl's existing local library path");
        compare(world.page, "album", "A background import must not replace the album route");
        tryCompare(world.session, "importing", false);
        wait(50);
        // R1: the import's success is a durable ledger fact (the album stays "Downloaded" either way).
        tryCompare(service.marked, "length", 1);
        compare(service.marked[0], [audioPath]);
        verify(!world.session.browseError.length, "and nothing leaked into the error line: " + world.session.browseError);
    }

    function test_failedLibraryImportKeepsTheDownloadAndIsRetriedWhenVinylOpens() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        // The download finished, but its files cannot be filed in the Library.
        const missingPath = "Z:/nowhere/never-existed.flac";
        service.albumReady(world.session.profileScope, [missingPath]);
        tryCompare(world.session, "importing", false);
        wait(50);
        compare(service.marked.length, 0, "a failed import is not marked filed: the ledger keeps imported:false");
        compare(world.pendingAlbumImports.length, 0, "nothing loops in this session");
        verify(world.importStatus === undefined, "and says nothing in words");
        // Next time Vinyl opens, the ledger's pending rows are queued and imported again.
        service.pending = [{id: "p".repeat(40), paths: [audioPath]}];
        world.queuePendingAlbumImports();
        tryVerify(() => service.marked.length === 1, 5000, "the durable retry files the album");
        compare(service.marked[0], [audioPath]);
    }

    function test_failedAlbumDownloadAddsNoPlayerBarNotice() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        service.albumFailed(world.session.profileScope, "The album download failed.");
        wait(20);
        verify(world.session.notice === undefined, "a failed album shows on its Downloads row, not in the bar");
    }

    function test_localTracksPlayAsDownloaded() {
        verify(world.session.isSongDownloaded(rawAlbum, 0), "a local-file track is on this device");
        verify(!world.session.isSongDownloaded(rawAlbum, 9), "no such track");
        verify(!world.session.isSongDownloaded({origin: "youtube-music", tracks: [{videoId: "abcdefghijk"}]}, 0),
               "a streamed catalogue track is not");
        const gone = Object.assign({}, rawAlbum, {tracks: [Object.assign({}, rawAlbum.tracks[0], {available: false})]});
        verify(!world.session.isSongDownloaded(gone, 0), "an unavailable local track is not");
    }

    function test_libraryRefreshesAfterNativeDownloadReconciliation() {
        const keeper = {id: "elsewhere-album", title: "Elsewhere", origin: "local", artists: ["Else"], artistIds: ["else"], cover: "",
            tracks: [{id: "elsewhere-track", title: "E1", artists: ["Else"], seconds: 10, disc: 1, number: 1, available: true,
                      localPath: "D:/Music/Elsewhere/e1.flac"},
                     {id: "mixed-track", title: "E2", artists: ["Else"], seconds: 10, disc: 1, number: 2, available: true,
                      localPath: audioPath}]};
        collection.seed([albumEntry(rawAlbum), albumEntry(keeper)]);
        world.session.libraryDirty = true;
        world.session.refreshLibrary();
        compare(world.session.library.length, 2);
        verify(collection.replaceItems("Vinyl", [rawAlbum.id], []));
        tryCompare(world.session.library, "length", 1);
        compare(world.session.library[0].id, "elsewhere-album");
    }

    function test_openInVinylOpensTheLibraryAlbumOfTheDownload() {
        verify(!world.openDownloadedAlbum({paths: ["Z:/nowhere/x.flac"]}), "unknown download falls back to the library shelf");
        verify(world.openDownloadedAlbum({paths: [audioPath.replace(/\//g, "\\")]}), "matches by file path, any separator");
        tryCompare(world, "page", "album");
        compare(world.session.shownAlbumId, rawAlbum.id);
    }

    function test_importedDownloadIsRecognisedByItsFiles() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        const page = openAlbumFixture(rawAlbum);
        compare(page.albumDownloaded, false, "an own-folder local album stays a normal album");
        service.downloadedRows = [{id: "b".repeat(40), title: "Different Name", artist: "Other", availability: "ready", paths: [audioPath]}];
        service.downloadedChanged();
        tryCompare(page, "albumDownloaded", true);
    }

    function test_albumPageShowsDownloadedOnceTheLedgerHasTheAlbum() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        world.albumTorrentService = service;
        rawAlbum.title = "Personal Test Album";
        const page = openAlbumFixture(Object.assign({}, rawAlbum, {origin: "youtube-music", id: "MPREb_dl", browseId: "MPREb_dl"}));
        compare(page.albumDownloaded, false);
        const row = {id: "a".repeat(40), title: rawAlbum.title, artist: rawAlbum.artists[0], availability: "ready"};
        service.downloadedRows = [row];
        service.downloadedChanged();
        compare(page.albumDownloaded, false, "artist and title alone cannot identify an edition");
        service.downloadedRows = [Object.assign({}, row, {albumEditionId: "another-edition"})];
        service.downloadedChanged();
        compare(page.albumDownloaded, false, "another release of the same title is separate");
        const exact = Object.assign({}, row, {albumEditionId: page.shownEditionId});
        service.downloadedRows = [exact];
        service.downloadedChanged();
        tryCompare(page, "albumDownloaded", true);
        service.downloadedRows = [Object.assign({}, exact, {availability: "missing"})];
        service.downloadedChanged();
        tryCompare(page, "albumDownloaded", false, 2000, "a vanished download no longer counts");
    }

    function test_albumDownloadFailureKeepsSheetOpenWithoutASentence() {
        const service = createTemporaryObject(albumTorrentsFixture, test);
        service.allowDownload = false;
        world.albumTorrentService = service;
        const page = openAlbumFixture(rawAlbum);
        clickAlbumAction(page, "vinylAlbumTankorent");
        tryCompare(world, "albumSourcesOpen", true);
        const sheet = findChild(world, "sourcesSheet");
        service.rowsReady("search-1", [{ infoHash: "c".repeat(40), addonName: "Fixture", release: "Bad torrent",
                                         seeders: 1, size: "1 MB", quality: "", streamKind: "Torrent" }]);
        tryCompare(sheet, "rowCount", 1);
        const row = findChild(sheet, "sourceRow_0");
        verify(row && waitForRendering(row));
        mouseClick(row);
        compare(service.picks.length, 1);
        wait(50);
        verify(world.albumSourcesOpen, "a failed start must not close the sheet");
        const message = findChild(sheet, "sourcesDownloadErrorText");
        verify(!message || !message.visible, "Vinyl feeds the sheet no reason sentence");
        service.allowDownload = true;
        mouseClick(row);
        tryVerify(() => row.download.state === "downloading");
        verify(world.albumSourcesOpen);
        compare(service.picks.length, 2);
    }

    function test_savedSongCanBeSavedAndUnsavedThroughLibraryAdapter() {
        var row = rowAt(0);
        verify(world.personalLibrary.toggleSong({row:row}));
        tryVerify(()=>world.personalLibrary.savedSongs.length===1);
        verify(world.session.songSaved(row));

        var saved = world.personalLibrary.savedSongs[0];
        compare(saved.ref.trackId, row.trackId);
        compare(saved.ref.albumId, row.albumId);
        compare(saved.ref.editionId, row.editionId);
        compare(saved.ref.discIndex, row.discIndex);
        compare(saved.ref.trackIndex, row.trackIndex);
        verify(world.personalLibrary.toggleSong(saved));
        tryVerify(()=>world.personalLibrary.savedSongs.length===0);
        verify(!world.session.songSaved(row));
        compare(collection.entries.filter(function(entry) { return entry.type === "song"; }).length, 0);
    }

    function test_duplicatePlaylistOccurrencesMoveAndRemoveIndependently() {
        var first = rowAt(0), second = rowAt(1);
        var playlistId = world.personalLibrary.createPlaylist("Repeated tracks", [first, second, first]);
        verify(playlistId.length > 0);
        wait(0);
        verify(world.personalLibrary.openPlaylist(playlistId));
        var items = world.personalLibrary.selectedPlaylist.items;
        compare(items.length, 3);
        compare(items[0].ref.trackId, first.trackId);
        compare(items[1].ref.trackId, second.trackId);
        compare(items[2].ref.trackId, first.trackId);
        verify(items[0].itemId.length > 0 && items[1].itemId.length > 0 && items[2].itemId.length > 0);
        verify(items[0].itemId !== items[1].itemId && items[0].itemId !== items[2].itemId
            && items[1].itemId !== items[2].itemId, "Duplicate tracks need independent occurrence IDs.");

        var originalIds = items.map(function(item) { return item.itemId; });
        var movedId = items[0].itemId;
        verify(world.personalLibrary.movePlaylistItem(playlistId, movedId, 2));
        wait(0);
        items = world.personalLibrary.selectedPlaylist.items;
        compare(JSON.stringify(items.map(function(item) { return item.ref.trackId; })),
            JSON.stringify([second.trackId, first.trackId, first.trackId]));
        verify(world.personalLibrary.removePlaylistItem(playlistId, movedId));
        wait(0);
        items = world.personalLibrary.selectedPlaylist.items;
        compare(JSON.stringify(items.map(function(item) { return item.ref.trackId; })),
            JSON.stringify([second.trackId, first.trackId]));
        compare(JSON.stringify(items.map(function(item) { return item.itemId; })),
            JSON.stringify([originalIds[1], originalIds[2]]));
        verify(items.every(function(item) { return item.itemId !== movedId; }));

        verify(world.personalLibrary.openPlaylist(""));
        compare(world.personalLibrary.section, "playlists");
        compare(world.personalLibrary.selectedPlaylistId, "");
        compare(world.personalLibrary.selectedPlaylist.id, "");
        verify(world.personalLibrary.openPlaylist(playlistId));
        world.personalLibrary.restoreViewState({section:"playlists", selectedPlaylistId:""});
        compare(world.personalLibrary.selectedPlaylistId, "");
        compare(world.personalLibrary.selectedPlaylist.items.length, 0);
    }

    function test_unavailableSavedSongCanBeRemovedWhileAlbumMetadataRemains() {
        var row = rowAt(1);
        verify(world.personalLibrary.toggleSong({row:row}));
        tryVerify(()=>world.personalLibrary.savedSongs.length===1);

        var retained = JSON.parse(JSON.stringify(collection.entries.find(function(entry) {
            return entry.id === rawAlbum.id;
        })));
        retained.payload.album.tracks[1].localPath = audioPath + ".missing";
        verify(collection.replaceItems("Vinyl", [], [retained]));
        wait(0);

        var unavailable = world.personalLibrary.savedSongs[0];
        compare(unavailable.id.length > 0, true);
        compare(unavailable.unavailable, true);
        compare(unavailable.row, null);
        verify(world.personalLibrary.toggleSong(unavailable), "Unavailable saved songs must still be removable.");
        tryVerify(()=>world.personalLibrary.savedSongs.length===0);
        verify(collection.entries.some(function(entry) { return entry.id === rawAlbum.id && entry.type === "album"; }),
            "Removing a saved song must retain its source album record.");
    }

    function test_profileClearHidesPreviousPersonalRecords() {
        var row = rowAt(0);
        verify(world.personalLibrary.toggleSong({row:row}));
        var playlistId = world.personalLibrary.createPlaylist("Profile-only playlist", [row]);
        verify(playlistId.length > 0);
        wait(0);
        compare(world.personalLibrary.savedSongs.length, 1);
        compare(world.personalLibrary.playlists.length, 1);

        world.session.clearProfile();
        wait(0);
        verify(!world.session.personalEnabled);
        compare(world.personalLibrary.savedSongs.length, 0);
        compare(world.personalLibrary.playlists.length, 0);
        compare(world.personalLibrary.albums.length, 0);
        verify(collection.entries.some(function(entry) { return entry.type === "song"; }),
            "Profile clearing should hide the old Collection view, not mutate its records.");
        verify(collection.entries.some(function(entry) { return entry.id === playlistId; }));
    }

    function test_failedPersonalWriteLeavesCollectionUnchanged() {
        var before = JSON.stringify(collection.entries);
        collection.failWrites = true;
        var result = world.personalLibrary.createPlaylist("Must not persist", [rowAt(0)]);
        compare(result, "");
        compare(JSON.stringify(collection.entries), before);
        verify(world.personalLibrary.error.length > 0);
        compare(collection.entries.some(function(entry) { return entry.type === "playlist"; }), false);
    }

    function test_backRestoresSelectedPlaylistAfterOpeningSavedSong() {
        var row = rowAt(0);
        verify(world.personalLibrary.toggleSong({row:row}));
        var playlistId = world.personalLibrary.createPlaylist("Back target", [row]);
        verify(playlistId.length > 0);
        wait(0);
        verify(world.personalLibrary.openPlaylist(playlistId));
        compare(world.personalLibrary.captureViewState().selectedPlaylistId, playlistId);

        verify(world.personalLibrary.openSong(world.personalLibrary.savedSongs[0]));
        compare(world.page, "song");
        verify(world.goBack());
        wait(0);
        compare(world.page, "library");
        compare(world.personalLibrary.section, "playlists");
        compare(world.personalLibrary.selectedPlaylistId, playlistId);
        compare(world.personalLibrary.selectedPlaylist.items.length, 1);
    }

    function test_savedSongNavigationKeepsDiscMajorCoordinateExact() {
        var interleaved = albumFor(audioPath);
        interleaved.id = "personal-interleaved-album";
        interleaved.title = "Interleaved Album";
        interleaved.tracks = [
            {id:"disc-two-track", title:"Disc Two Track", artists:["Personal Test Artist"],
                seconds:53, disc:2, number:1, available:true, localPath:audioPath},
            {id:"disc-one-track", title:"Disc One Track", artists:["Personal Test Artist"],
                seconds:41, disc:1, number:1, available:true, localPath:audioPath}
        ];
        interleaved.editions = [{id:"interleaved-edition", title:"Interleaved Edition",
            tracks:interleaved.tracks}];
        verify(collection.replaceItems("Vinyl", [], [albumEntry(interleaved)]));
        world.session.refreshLibrary();
        world.personalLibrary.refreshModels();
        var edition = world.session.normalizeEditions(interleaved)[0];
        var exact = world.session.rowFor(edition, 0, 0);
        compare(exact.trackId, "disc-one-track");
        verify(world.personalLibrary.toggleSong({row:exact}));
        wait(0);
        var saved = world.personalLibrary.savedSongs.find(function(song) {
            return song.ref.albumId === interleaved.id;
        });
        verify(saved !== undefined);
        verify(world.personalLibrary.openSong(saved));

        var songPage = findChild(world, "vinylSongPage");
        verify(songPage !== null);
        compare(songPage.pageData.rawTrack.id, exact.trackId);
        compare(songPage.pageData.personalRow.trackId, exact.trackId);
        compare(songPage.pageData.personalRow.discIndex, exact.discIndex);
        compare(songPage.pageData.personalRow.trackIndex, exact.trackIndex);
    }

    function test_recentLocalSongOpensAndUsesItsOriginalFile() {
        var row=rowAt(1);
        var id=JSON.stringify([row.albumId,row.editionId,row.discIndex,row.trackIndex,row.trackId]);
        var rows=LibraryProjection.project(world.personalLibrary,{ok:false},{ok:true,enabled:true,
            chronology:[{kind:"music",id:id,lastActivityAt:100}]});
        var recent=rows.find(r=>r.key==="recently-played");
        verify(recent);compare(recent.items.length,1);
        world.worldData.openHomeItem(recent.items[0]);
        tryCompare(world,"page","song");
        var song=findChild(world,"vinylSongPage");
        compare(song.pageData.rawTrack.id,row.trackId);
        compare(song.pageData.rawTrack.localPath,audioPath);
        song.pageData.play();
        tryCompare(world.session,"queueIndex",1);
        compare(world.session.queue[1].trackId,row.trackId);
    }

    function test_appendRowsRejectsRowsBeyondRemainingQueueCapacity() {
        var row = rowAt(0);
        verify(world.session.appendRows([row], false));
        compare(world.session.queue.length, 1);
        var tooMany = [];
        for (var i = 0; i < 10000; ++i) tooMany.push(row);
        verify(!world.session.appendRows(tooMany, false));
        compare(world.session.queue.length, 1);
        compare(world.session.browseError, "The queue is full. Remove some tracks and try again.");
    }

    function test_rowForProjectionDoesNotAllocateQueueSerial() {
        var before = world.session.queueSerial;
        var row = rowAt(0);
        compare(world.session.queueSerial, before);
        verify(row.trackId === rawAlbum.tracks[0].id);
        verify(row.queueId === undefined, "Only native queue insertion should allocate occurrence IDs.");
    }
    function test_savedSongTitlePlaysInPlaceAndCoverOpensSong() {
        verify(world.personalLibrary.toggleSong({row:rowAt(0)}));
        verify(world.personalLibrary.toggleSong({row:rowAt(1)}));
        world.personalLibrary.setSection("songs");wait(0);
        world.forceActiveFocus(Qt.OtherFocusReason);
        var play=findChild(world,"vinylLibrarySavedSongPlay_1");verify(play!==null);
        play.activate(Qt.MouseFocusReason);
        compare(world.page,"library");compare(world.session.queue.length,2);
        compare(world.session.playingTrack.id,world.personalLibrary.savedSongs[1].row.trackId);
        findChild(world,"vinylLibrarySavedSongCover_1").activate(Qt.MouseFocusReason);
        compare(world.page,"song");verify(world.goBack());wait(0);
        compare(world.page,"library");compare(world.personalLibrary.section,"songs");
        verify(!findChild(world,"vinylLibrarySavedSongPlay_1").activeFocus,"Pointer Back must not create keyboard highlighting.");
    }
    function test_reenteringSameProfileRehydratesPersonalRecords() {
        verify(world.personalLibrary.toggleSong({row:rowAt(0)}));
        verify(world.personalLibrary.createPlaylist("Return profile",[rowAt(0)]));
        world.session.clearProfile();wait(0);
        compare(world.personalLibrary.savedSongs.length,0);compare(world.personalLibrary.playlists.length,0);
        NativeSource.profileEntered();wait(0);
        verify(world.session.profileActive);
        compare(world.personalLibrary.savedSongs.length,1);compare(world.personalLibrary.playlists.length,1);
    }
}
