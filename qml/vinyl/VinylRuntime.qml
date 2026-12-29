import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtCore
import Colosseum.Vinyl 1.0
import ".."
import "VinylCardPresentation.js" as Presentation
import "VinylLibraryProjection.js" as LibraryProjection
import "../ExtensionsCatalog.js" as ExtensionCatalog
import "../EssentialInstall.js" as EssentialInstall
import "../SystemFocusContainment.js" as FocusContainment

// One Vinyl session, detail router and player, shared by the house and legacy views.
Item {
    id: root
    objectName: "vinylRuntime"
    required property WorldPage browseShell
    property bool hostReady: true
    readonly property Item world: browseShell ? browseShell.board : null
    property string medium: "Vinyl"
    property bool lifecycleActive: true
    property bool shellOwnsBack: false
    property bool homeLanding: false
    property bool deferInitialRestore: false
    property bool resumePresentationPending: false
    property string universeMusicTitle: ""
    property int externalDetailReturnDepth: -1
    property string theatreReturnSession: ""
    signal theatreBackRequested(string sessionId)
    property var vaultMusicRoute: null
    property var vaultMusicLibrary: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    property var availableVaultTracks: ({})
    readonly property string externalDetailLabel: theatreReturnSession ? qsTr("Theatre")
        : vaultMusicRoute ? qsTr("Vault") : qsTr("Universe")
    readonly property bool externalDetailAtBoundary: externalDetailReturnDepth >= 0
        && routeStack.length === externalDetailReturnDepth
    readonly property bool externalDetailReturnOnBack: externalDetailAtBoundary
        || (externalDetailReturnDepth >= 0 && !openingAlbum && routeStack.length === externalDetailReturnDepth + 1)
    signal externalDetailBackRequested()
    signal vaultMusicCopyRequested(string groupKey, string fileId)
    onExternalDetailReturnDepthChanged: {
        if (externalDetailReturnDepth < 0) {
            theatreReturnSession = ""
            vaultMusicRoute = null
            availableVaultTracks = ({})
        }
    }
    visible: !resumePresentationPending
    property Item backdrop
    property Item blackBrowseBackdrop
    readonly property Item browseBackdrop: blackBrowseBackdrop || backdrop
    property string page: "library"
    property bool videoFullscreen: false
    property var pendingVideoOpen: null
    readonly property string videoOpenContextKey: JSON.stringify([session.profileScope,session.profileGeneration,session.activeQueueRow ? session.activeQueueRow.queueId : ""])
    onVideoOpenContextKeyChanged: root.cancelPendingVideoOpen(false)
    readonly property bool universeClipActive: page === "song" && !browsingSong && !!session.universeClipVideoId
        && !!session.activeQueueRow && session.activeQueueRow.startWithVideo === true
    readonly property bool videoDisplayed: page === "song" && !!song?.videoShown
    onVideoDisplayedChanged: {
        if(!videoDisplayed){exitVideoFullscreen();videoHudVisible=true;videoHudTimer.stop();}
        else enterVideoFullscreen();
    }
    property bool videoHudVisible: true
    property var videoReturnFocus: null
    property alias session: session
    // a Universe trailer borrows the video player: while set, video draws here, not on the Song page
    property Item trailerSurface: null
    property alias worldData: worldData
    property alias artistData: artistData
    readonly property Flickable worldScroll: browseShell ? browseShell.pageFlickable : null
    property alias worldView: root.world
    property alias personalLibrary: personalData
    readonly property var recommendationService: recommendations
    readonly property bool canEnterVinyl: componentReady && session.profileActive && !session.shuttingDown
        && session.profileScope !== "" && !!session.source
    property var albumTorrentService: typeof VinylAlbumTorrents !== "undefined" ? VinylAlbumTorrents : null
    property var pendingAlbumImports: []
    property bool downloadImportActive: false
    property var downloadedAlbums: []
    property string albumSourcesEditionId: ""
    function refreshDownloadedAlbums() {
        const service = albumTorrentService;
        downloadedAlbums = service && service.downloadedAlbums ? (service.downloadedAlbums() || []) : [];
    }
    readonly property bool albumSourcesOpen: !!albumSources.item && albumSources.item.open
    readonly property bool albumSourcesAllowed: root.lifecycleActive && root.canEnterVinyl
        && root.page === "album" && !root.openingAlbum && !root.searchOpen
    onAlbumSourcesAllowedChanged: if (!albumSourcesAllowed && albumSourcesOpen) albumSources.item.hide()
    // ── Your copies ───────────────────────────────────────────────────────────
    // A Tankorent album download is a COPY of a catalogue album, never its replacement.
    // The catalogue page keeps the original tracklist; each ready, imported download whose
    // albumEditionId (or remembered link) names that edition is listed under Your copies.
    // Copy identity = the download row's id (its info hash), so two editions of one album
    // are two rows sharing albumEditionId. Links and the chosen copy persist per device.
    Settings {
        id: albumCopySettings
        category: "vinylAlbumCopies"
        property string links: "{}"
        property string chosen: "{}"
    }
    property var copyLinks: ({})
    property var chosenCopies: ({})
    function readCopySettings() {
        try { copyLinks = JSON.parse(albumCopySettings.links || "{}") || {}; } catch (e) { copyLinks = {}; }
        try { chosenCopies = JSON.parse(albumCopySettings.chosen || "{}") || {}; } catch (e) { chosenCopies = {}; }
    }
    function linkCopy(copyId, editionId, browseId) {
        if (!copyId || !editionId) return;
        const next = Object.assign({}, copyLinks);
        next[copyId] = {editionId: String(editionId), browseId: String(browseId || "")};
        copyLinks = next;
        albumCopySettings.links = JSON.stringify(next);
    }
    function chooseCopy(editionId, copyId) {
        if (!editionId || !copyId) return;
        const next = Object.assign({}, chosenCopies);
        next[editionId] = copyId;
        chosenCopies = next;
        albumCopySettings.chosen = JSON.stringify(next);
    }
    function copyPathKey(path) { return String(path || "").replace(/\\/g, "/").toLowerCase(); }
    function copyEditionId(row) {
        return String(row && (row.albumEditionId || (copyLinks[row.id] || {}).editionId) || "");
    }
    function copiesForEdition(edition) {
        if (!edition || !edition.id || edition.origin === "local") return [];
        return downloadedAlbums.filter(row => row.availability === "ready" && row.imported !== false
            && copyEditionId(row) === edition.id && copyTracks(row).length > 0)
            .sort((a, b) => Number(b.addedAt || 0) - Number(a.addedAt || 0));
    }
    // The download's own files, as Vinyl imported them, in disc / folder / track order.
    function copyTracks(row) {
        const wanted = new Set(Array.from(row && row.paths || []).map(copyPathKey));
        if (!wanted.size) return [];
        const found = [];
        (worldData.localAlbums || []).forEach(album => (album.tracks || []).forEach(track => {
            if (wanted.has(copyPathKey(track.localPath)))
                found.push(Object.assign({}, track, {cover: track.cover || album.cover || ""}));
        }));
        const folder = path => copyPathKey(path).replace(/\/[^/]*$/, "");
        return found.sort((a, b) => (Number(a.disc) || 1) - (Number(b.disc) || 1)
            || folder(a.localPath).localeCompare(folder(b.localPath), undefined, {numeric: true})
            || (Number(a.number) || 0) - (Number(b.number) || 0)
            || copyPathKey(a.localPath).localeCompare(copyPathKey(b.localPath), undefined, {numeric: true}));
    }
    // A playable album record for one copy. The catalogue edition (when known) names it.
    function copyAlbum(row, edition) {
        const tracks = copyTracks(row);
        if (!tracks.length) return null;
        const named = edition && edition.origin !== "local" ? edition : null;
        const artists = named && named.artists && named.artists.length ? named.artists.slice()
            : [String(row.artist || "")].filter(Boolean);
        const id = "vinyl:local-copy:" + row.id;
        return {id: id, browseId: id, origin: "local", type: "Album", copyOf: copyEditionId(row),
            title: named ? named.name : String(row.title || "Album"), artists: artists, artistIds: [],
            cover: (named && named.cover) || tracks[0].cover || "", year: named ? named.year : "",
            tracks: tracks.map(track => Object.assign({}, track, {disc: Number(track.disc) || 1}))};
    }
    readonly property var shownCopies: {
        const revision = [downloadedAlbums, worldData.localAlbums, copyLinks];
        return copiesForEdition(session.shownEdition);
    }
    readonly property string shownCopyId: {
        const copies = shownCopies;
        if (!copies.length) return "";
        const choice = chosenCopies[session.shownEditionId];
        return copies.some(copy => copy.id === choice) ? choice : copies[0].id;
    }
    // Album page Play / track rows: true when the chosen copy handled it. A catalogue song
    // missing from the copy streams instead (returns false).
    function shownCopyAlbum() {
        const row = shownCopies.find(copy => copy.id === shownCopyId);
        return row ? copyAlbum(row, session.shownEdition) : null;
    }
    // Where a catalogue row of the shown disc sits in the chosen copy, or -1.
    function shownCopyIndex(album, index) {
        let flat = index;
        for (let d = 0; d < session.shownDisc; d++) flat += session.shownEdition.discs[d].length;
        const wanted = ((session.shownEdition.sourceAlbum || {}).tracks || [])[flat];
        const key = session.albumTitleKey(wanted && wanted.title);
        return album && key ? album.tracks.findIndex(track => session.albumTitleKey(track.title) === key) : -1;
    }
    // A song the catalogue cannot stream still plays when the chosen copy has it.
    function shownCopyHas(index) { return shownCopyIndex(shownCopyAlbum(), index) >= 0; }
    function playShownCopy(index) {
        const album = shownCopyAlbum();
        if (!album) return false;
        let at;
        if (index !== undefined && index >= 0) {
            at = shownCopyIndex(album, index);
            if (at < 0) return false;
        }
        session.playAlbum(album, at);
        return true;
    }
    // Downloads poster centre: play this copy in track order. Works offline.
    function playDownloadedAlbum(download) {
        if (!canEnterVinyl || !download) return false;
        const row = downloadedAlbums.find(item => item.id === download.id) || download;
        const album = copyAlbum(row, session.shownEditionId === copyEditionId(row) ? session.shownEdition : null);
        if (!album) return false;
        session.playAlbum(album);
        return true;
    }
    // Downloads poster elsewhere (and Library cards of a downloaded copy): the catalogue album
    // with this copy chosen. Offline, or with no catalogue match, the copy opens on its own.
    property var copyOpen: null
    function openDownloadedAlbum(download) {
        if (!canEnterVinyl || !download) return false;
        const row = downloadedAlbums.find(item => item.id === download.id) || download;
        const editionId = copyEditionId(row);
        const link = copyLinks[row.id] || {};
        if (editionId) chooseCopy(editionId, row.id);
        if (link.browseId) return openCopyCatalogue(row, link.browseId);
        const query = [row.artist, row.title].filter(Boolean).join(" ").trim();
        // One lookup on the album search lane (the provider admits no other for catalogue pages),
        // never while a search of the listener's own is loading there.
        if (!query || !session.source || session.catalogueRequests.albums) return openCopyLocally(row);
        cancelCopyOpen();
        const request = session.source.request("search-albums", "cataloguePage", query, {kind: "albums", cursor: {}});
        if (request < 0) return openCopyLocally(row);
        copyOpen = {row: row, request: request};
        copyOpenTimeout.restart();
        return true;
    }
    function cancelCopyOpen() {
        copyOpenTimeout.stop();
        if (copyOpen && copyOpen.request >= 0 && session.source) session.source.cancel("search-albums");
        copyOpen = null;
    }
    function acceptCopyCatalogue(data, failure) {
        const pending = copyOpen;
        cancelCopyOpen();
        if (!pending || !canEnterVinyl) return;
        const row = pending.row;
        const editionId = copyEditionId(row);
        const fold = text => String(text || "").toLowerCase().replace(/\s+/g, " ").trim();
        const plain = !failure && data ? session.plainData(data) : null;
        const records = plain && Array.isArray(plain.items) ? plain.items : [];
        // An edition id is exact. An older download without one only links to the single
        // release whose full title and artist both equal its own; anything else stays local.
        const matches = records.filter(record => record && record.browseId && (editionId ? record.id === editionId
            : fold(record.title) === fold(row.title) && fold((record.artists || []).join(", ")) === fold(row.artist)));
        console.info("[vinyl-copies] catalogue lookup:", failure ? "failed" : records.length + " albums, " + matches.length + " match");
        if (matches.length !== 1) { openCopyLocally(row); return; }
        linkCopy(row.id, matches[0].id, matches[0].browseId);
        chooseCopy(matches[0].id, row.id);
        openCopyCatalogue(row, matches[0].browseId);
    }
    function openCopyCatalogue(row, browseId) {
        copyOpen = {row: row, request: -1, browseId: browseId};
        openAlbum(browseId);   // a refused or failed open lands in failAlbumOpen: the copy alone
        return true;
    }
    function openCopyLocally(row) {
        copyOpen = null;
        const album = copyAlbum(row, null);
        if (!album) { showLibrary(); return false; }
        return openStoredAlbum(album);
    }
    function openStoredAlbum(album) {
        session.cancelBrowse();
        pendingAlbumRoute = null;
        pushRoute();
        session.shownEdition = session.normalize(album);
        session.shownDisc = 0;
        searchSnapshot = null;
        searchOriginCatalogue = null;
        searchOpen = false;
        artistSearchOpen = false;
        page = "album";
        Qt.callLater(parkFocus);
        return true;
    }
    // The copy a Library card's local album belongs to, when that copy knows its catalogue album.
    function downloadedCopyForLocalAlbum(id) {
        const album = (worldData.localAlbums || []).find(item => item.id === id);
        if (!album) return null;
        const paths = new Set((album.tracks || []).map(track => copyPathKey(track.localPath)));
        return downloadedAlbums.find(row => row.availability === "ready" && copyEditionId(row)
            && Array.from(row.paths || []).some(path => paths.has(copyPathKey(path)))) || null;
    }
    Timer {
        id: copyOpenTimeout
        // The search queues behind Vinyl's own start-up shelves on a cold provider.
        interval: 25000
        onTriggered: {
            const pending = root.copyOpen;
            console.info("[vinyl-copies] catalogue lookup timed out; opening the copy alone");
            if (pending && pending.request >= 0) { root.cancelCopyOpen(); root.openCopyLocally(pending.row); }
        }
    }
    Connections {
        target: session.source
        function onCompleted(lane, requestId, data, failure) {
            if (lane === "search-albums" && root.copyOpen && requestId === root.copyOpen.request)
                root.acceptCopyCatalogue(data, failure);
        }
        ignoreUnknownSignals: true
    }
    function openDownloadedTrack(item) {
        if (!canEnterVinyl || !item || item.kind !== "music" || !session.downloadStore) return false;
        const music = item.music || {};
        const album = music.album;
        const index = Number(music.trackIndex);
        const track = album && album.tracks && album.tracks[index];
        const selectedRecording = LibraryProjection.downloadRecordingId(track);
        if (!track || track.available === false || album.origin !== "youtube-music"
            || (track.videoId !== music.videoId && selectedRecording !== music.videoId)
            || !session.hasDownloadedRecording(music.videoId)) {
            showLibrary();
            return false;
        }
        if (item.showAlbum && session.validAlbum(album)) return openStoredAlbum(album);
        if (music.videoId === selectedRecording) {
            showBrowseSong(album, index);
        } else {
            // Older jobs may contain the video's audio instead of the paired album recording.
            const id = "ytm:video:" + music.videoId;
            const exactTrack = Object.assign({}, track, {id: id, audioVideoId: ""});
            showBrowseSong({
                id: id,
                title: track.title,
                type: "Song",
                origin: album.origin,
                cover: track.cover || album.cover,
                artists: track.artists || album.artists,
                artistIds: track.artistIds || album.artistIds,
                tracks: [exactTrack],
                legacyDownloadedRecording: true
            }, 0);
        }
        return true;
    }
    function openAlbumSources(invoker) {
        if (!albumSourcesAllowed || !albumTorrentService) return;
        const release = session.shownEdition;
        const editionId = session.shownEditionId;
        const artist = String((release.artists || []).join(" ") || release.artist || "").trim();
        const title = String(release.name || "").trim();
        if (!editionId || !artist || !title) return;
        if (!ExtensionCatalog.sourceEnabled(typeof Extensions !== "undefined" ? Extensions : null,
                                                "colosseum.well.indexers")
                && EssentialInstall.request(root, root.Window.window, "colosseum.well.indexers", function() {
                    if (root.albumSourcesAllowed && session.shownEditionId === editionId)
                        root.openAlbumSources(invoker);
                })) return;
        const base = title.replace(/\s*(?:\(([^()]*)\)|\[([^\[\]]*)\]|\s+[–—-]\s+(.+))\s*$/, function (suffix) {
            return /\b(deluxe|remaster(?:ed)?|anniversary|expanded|special edition)\b/i.test(suffix) ? "" : suffix;
        }).trim();
        albumSources.active = true;
        if (!albumSources.item) return;
        albumSourcesEditionId = editionId;
        albumSources.item.show("music", "", title, {title: title, metaLine: artist}, "download", {
            provider: "Tankorent", text: artist + " " + title,
            fallback: base && base !== title ? artist + " " + base : ""
        });
        // A touch or click returns to the album without drawing a keyboard ring.
        // Keyboard activation still returns to the same action.
        albumSources.item.focusReturnItem = invoker && invoker.activationFocusReason === Qt.MouseFocusReason
            ? detailView : invoker;
    }
    // Album sources: the row a download came from shows it in place (Cancel,
    // then Open and Delete). Downloads are keyed by the release's torrent hash.
    function albumRowDownload(row) {
        const hash = String(row && row.infoHash || "").toLowerCase();
        if (!albumTorrentService || !/^[0-9a-f]{40}$/.test(hash)) return null;
        const job = Array.from(albumTorrentService.activeDownloads() || [])
            .find(item => String(item.id || "").toLowerCase() === hash);
        if (job) return {state: job.state === "failed" ? "" : String(job.state || "queued"), ratio: Number(job.ratio || 0)};
        const done = downloadedAlbums.find(item => String(item.id || "").toLowerCase() === hash && item.availability === "ready");
        return done ? {state: "done", ratio: 1} : null;
    }
    function downloadedAlbumFor(row) {
        const hash = String(row && row.infoHash || "").toLowerCase();
        return downloadedAlbums.find(item => String(item.id || "").toLowerCase() === hash) || null;
    }
    function importNextDownloadedAlbum() {
        if (!canEnterVinyl || importing || session.pendingImportCeremony || !pendingAlbumImports.length) return;
        const paths = pendingAlbumImports[0];
        pendingAlbumImports = pendingAlbumImports.slice(1);
        // A downloaded album lands in the library by state (the Downloaded marks), never by a
        // sentence: this import reports no status text.
        downloadImportActive = true;
        if (session.importFilesAsync(paths) < 0) {
            downloadImportActive = false;
            pendingAlbumImports = [paths].concat(pendingAlbumImports);   // retried when the importer is free again
        }
    }
    // Finished album downloads whose Library import has not succeeded yet (the ledger keeps
    // imported:false). They are retried whenever Vinyl is open and the importer is free.
    function queuePendingAlbumImports() {
        const service = albumTorrentService;
        if (!canEnterVinyl || !service || typeof service.pendingImports !== "function") return;
        const rows = service.pendingImports(session.profileScope) || [];
        const keyOf = paths => paths.join("|");
        const known = new Set(pendingAlbumImports.map(keyOf));
        const fresh = [];
        rows.forEach(function (row) {
            const paths = Array.from(row.paths || []);
            if (paths.length && !known.has(keyOf(paths))) { known.add(keyOf(paths)); fresh.push(paths); }
        });
        if (fresh.length) pendingAlbumImports = pendingAlbumImports.concat(fresh);
        importNextDownloadedAlbum();
    }
    readonly property bool importing: session.importing
    onImportingChanged: if (!importing) Qt.callLater(root.importNextDownloadedAlbum)
    property var routeStack: []
    onRouteStackChanged: root.cancelPendingVideoOpen(true)
    property var feedbackRequest: null
    readonly property var recommendationPage: feedbackLayer.item
    property bool browsingSong: false
    property var browseSpinContext: null
    property bool restoringRoute: false
    property var pendingAlbumRoute: null
    property var namedCollectionPending: null
    property var namedCollectionReturn: null
    property int namedCollectionRequestId: -1
    signal namedCollectionOpened(bool success, string state)
    signal namedCollectionBackRequested()
    property real shellDockRight: 0
    property real shellDockBottomExtent: 0
    property Item shellHudButton: null
    property Item shellHudHost: null
    property bool shellHudOutsideWorld: false
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
    onNarrowPortraitChanged: {
        if (narrowPortrait) exitVideoFullscreen();
        else if (videoDisplayed) enterVideoFullscreen();
    }
    readonly property bool hudAtShell: shellHudHost !== null && shellHudOutsideWorld
    signal shellHudSongRequested()
    property bool searchOpen: false
    property bool artistSearchOpen: false
    property string homeListeningError: ""   // diagnostic only: Vinyl renders no sentence for it
    property var pendingMixPlay: null
    property var searchSnapshot: null
    property var searchOriginCatalogue: null
    readonly property var searchPage: searchLayer.item
    readonly property bool portraitSongBar: narrowPortrait && !hudAtShell && page === "song" && !!song && !song.videoShown
    readonly property bool portraitSongStage: portraitSongBar && !song.browseMode && !hudPendingSong
    readonly property bool playerAboveDock: root.narrowPortrait && bar.slim
    readonly property real footerMargin: playerAboveDock || compactPlayerLayout ? 12 : theme.margin
    readonly property real footerLeft: playerAboveDock ? footerMargin
        : Math.max(footerMargin, shellDockRight > 0 ? shellDockRight + 12 : 0)
    property bool hudOpen: false
    property string lastHudPlaybackOccurrence: ""
    readonly property var hudPendingSong: pendingDiscoverItem && pendingDiscoverItem.fromExplore
        && pendingDiscoverItem.action === "play" && pendingDiscoverItem.item.kind === "songs" ? pendingDiscoverItem.item : null
    readonly property bool hudHasMedia: canEnterVinyl && !session.ephemeralTrailer && (session.playingIndex >= 0 || !!hudPendingSong)
    readonly property bool hudHasLoadedMedia: hudHasMedia && session.loaded
    onHudHasMediaChanged: if (!hudHasMedia) hudOpen = false
    onHudOpenChanged: if (!hudOpen) hudKeyboardFocusRequested = false
    onHudAtShellChanged: {
        if (hudAtShell) hudOpen = false;
        else hudKeyboardFocusRequested = false;
    }
    property Item hudReturnFocus: null
    property bool hudKeyboardFocusRequested: false
    function toggleHud(viaPointer) {
        if (!hudHasMedia) return;
        if (hudOpen) {
            minimiseHud(viaPointer);
            return;
        }
        hudReturnFocus = Window.window ? Window.window.activeFocusItem : null;
        hudKeyboardFocusRequested = !viaPointer && hudAtShell;
        hudOpen = true;
        bar.applyKeyboardFocus();
    }
    function minimiseHud(viaPointer) {
        hudOpen = false;
        bar.cancelScrub();
        const button = shellHudButton;
        if (!viaPointer && button && button.visible && button.enabled) {
            button.forceActiveFocus(Qt.TabFocusReason);
        } else if (!hudAtShell) {
            parkFocus();
        } else if (hudReturnFocus && hudReturnFocus.visible && hudReturnFocus.enabled) {
            hudReturnFocus.forceActiveFocus(Qt.OtherFocusReason);
        }
        hudReturnFocus = null;
    }
    property real contentBottomInset: 0
    // The song/video viewport and status row still reserve space above the player.
    readonly property bool statusRowShown: cancelImport.visible
        || retry.visible || catalogueRetry.visible || radioRetry.visible
    readonly property real playerBottomMargin: compactPlayerLayout ? 8 : 18
    readonly property real playerContentGap: videoDisplayed || !statusRowShown ? (compactPlayerLayout ? 8 : 14) : 54
    readonly property real contentBottom: !hudAtShell && bar.visible
        ? bar.y - playerContentGap
        : height - Math.max(62, shellDockBottomExtent)
    readonly property bool worldVisible: canEnterVinyl
        && ["home","songs","albums","artists","discover","explore","library"].indexOf(page)>=0
    property bool fullWindowDetails: false
    // Show the album shell immediately, without committing the route until the
    // requested release arrives. Cancel/error leaves the original route intact.
    readonly property bool openingAlbum: canEnterVinyl && !!pendingAlbumRoute && !pendingAlbumRoute.homeAction
        && session.browsing && session.browseOperation === "album"
    function loadRouteDetail() {
        if (albumPage && (openingAlbum || page === "album")) albumPage.active = true;
        if (artistPage && page === "artist") artistPage.active = true;
        if (songPage && (page === "song" || session.videoBusy || session.videoShown)) songPage.active = true;
        if (mixPage && page === "mix") mixPage.active = true;
    }
    onOpeningAlbumChanged: loadRouteDetail()
    readonly property Item album: albumPage.status === Loader.Ready ? albumPage.item : null
    readonly property Item artist: artistPage.status === Loader.Ready ? artistPage.item : null
    readonly property Item song: songPage.status === Loader.Ready ? songPage.item : null
    readonly property Item homeMix: mixPage.status === Loader.Ready ? mixPage.item : null
    readonly property Item detailView: openingAlbum || page === "album" ? album
        : page === "artist" ? artist : page === "song" ? song : page === "mix" ? homeMix : null
    readonly property bool fullWindowDetail: fullWindowDetails && canEnterVinyl && !!detailView
    readonly property bool fullWindowSurface: fullWindowDetails && (fullWindowDetail || searchOpen || videoFullscreen)
    readonly property bool shortLandscape: width > height && height <= 480
    readonly property bool compactPlayerLayout: fullWindowDetail && page === "song" && shortLandscape
        && !searchOpen && !videoFullscreen
    readonly property Item detailTitleBar: detailView?.routeTitleBar ?? null
    readonly property string detailBackLabel: {
        if (songVisitLabel && page === "song" && routeStack.length === songVisitDepth) return songVisitLabel;
        if (externalDetailReturnOnBack) return externalDetailLabel;
        const previous = openingAlbum ? pendingAlbumRoute : routeStack[routeStack.length - 1];
        if (!previous) return qsTr("Library");
        if (previous.searchOpen) return qsTr("Search");
        switch (previous.page) {
        case "artist": return qsTr("Artist");
        case "album": return qsTr("Album");
        case "song": return qsTr("Now Playing");
        case "mix": return qsTr("Mix");
        case "feedback": return qsTr("Recommendations");
        default: {
            if (page !== "song") return qsTr("Vinyl");
            const tab = world?.tabModel.find(entry => entry.key === previous.worldState?.currentTab);
            return tab ? tab.label : qsTr("Vinyl");
        }
        }
    }
    readonly property bool detailPage: canEnterVinyl && !!detailView
    readonly property bool detailBackdrop: detailPage && (detailView !== artist || !blackBrowseBackdrop)
    readonly property bool browsingShell: !detailPage && page!=="feedback"
    readonly property Item shellTopBar: browsingShell ? (browseShell?.shellTopBar ?? top) : top
    readonly property Item chromeBackdrop: fullWindowDetail && detailView === artist ? artist.portraitBackdrop
        : detailBackdrop || !browseBackdrop ? vinylBackdrop : browseBackdrop
    readonly property bool discoverOnlineMode: {
        if(worldData.activeTab==="discover") return !!worldData.onlineMode;
        var states=worldData.browseStates;
        return states && states.discover ? !!states.discover.onlineMode : !!worldData.onlineMode;
    }
    signal homeRequested()
    signal dockFocusRequested()
    readonly property bool televisionMode: root.Window.window?.televisionMode === true
    readonly property bool orderedKeyboardRoute: televisionMode && !!browseShell?.orderedKeyboardRoute
    readonly property string automationFocusedObject: focusInside(bar) ? bar.automationFocusedObject
        : (searchOpen ? searchLayer.item : detailView || browseShell)?.automationFocusedObject ?? ""
    function returnToKeyboardTabs() {
        return televisionMode && worldVisible && browseShell.returnToKeyboardTabs()
    }
    // Main tests for this hook before falling back to its desktop focus chain.
    readonly property var focusEntry: televisionMode ? function() {
        return worldVisible && (browseShell?.focusEntry() ?? false)
    } : null
    signal mediumSelected(string medium)
    signal minimizeClicked()
    signal fullscreenClicked()
    signal powerClicked()
    signal playbackRequested()
    signal accountClicked(real anchorRight, real anchorBottom)
    signal dlnaClicked(real anchorRight, real anchorBottom)
    property bool componentReady: false
    property bool resettingUnavailableSession: false
    onCanEnterVinylChanged: {
        if (componentReady && !canEnterVinyl) Qt.callLater(root.resetUnavailableSession);
        else if (componentReady && canEnterVinyl) Qt.callLater(root.queuePendingAlbumImports);
    }
    onPageChanged: {
        if (componentReady && !canEnterVinyl && page !== "home") resetUnavailableSession();
        else loadRouteDetail();
    }
    function resetUnavailableSession() {
        if(!root.componentReady)return false;
        if (root.canEnterVinyl) return true;
        if(!session.paused)session.paused=true;
        if(recommendations.homeRadioActive)recommendations.stopHomeRadio();
        if (root.resettingUnavailableSession) return false;
        root.resettingUnavailableSession = true;
        try {
            root.cancelNamedCollectionOpen();
            if (session.browsing) session.cancelBrowse();
            pendingAlbumRoute = null;
            routeStack = [];
            feedbackRequest = null;
            searchOpen = false;
            artistSearchOpen = false;

            if(queuePanel)queuePanel.close();
            if(playlistPicker)playlistPicker.close();
            if(audioDialog)audioDialog.close();
            if(audioFolderDialog)audioFolderDialog.close();
            world.listKey = "";
            if (world.currentTab !== "home") world.setTab("home");
            if (worldData.activeTab !== "home")
                worldData.selectTab("home");
            page = "home";
        } finally {
            root.resettingUnavailableSession = false;
        }
        Qt.callLater(root.parkFocus);
        return false;
    }
    function captureRoute() {
        var focusItem=Window.window ? Window.window.activeFocusItem : null;
        return {page:page,feedbackRequest:feedbackRequest,searchOpen:searchOpen,searchSnapshot:searchSnapshot,searchOriginCatalogue:searchOriginCatalogue,focus:focusItem,keyboardFocus:!!focusItem && focusItem.accessibleName!==undefined,
            worldY:worldScroll.contentY,albumY:album?.contentY ?? 0,artistY:artist?.contentY ?? 0,
            browseState:typeof worldData.captureBrowseState==="function" ? worldData.captureBrowseState() : null,
            worldState:world.captureRouteState(),
            edition:session.shownEdition,disc:session.shownDisc,
            artistName:artistData.name,artistId:artistData.artistId,artistCover:artistData.openingCover,artistTab:artistData.activeTab,artistCategory:artist?.selectedCategory ?? "",artistFilter:artistData.filter,artistCategoryFilter:artistData.categoryFilter,artistNewest:artistData.newestFirst,artistAllSongs:artistData.allSongs,
            artistCategoryReturnY:artist?.sectionReturnY ?? 0,artistCategoryReturnFocus:artist?.sectionReturnFocus ?? null,
            browsingSong:browsingSong,songAlbum:browseSong.album,songIndex:browseSong.trackIndex,songEdition:browseSong.editionId,spinContext:browseSpinContext};
    }
    function pushRoute() {root.cancelPendingVideoOpen(true);routeStack=routeStack.concat([captureRoute()]);}
    function showRecommendationActions(request) {
        if(!canEnterVinyl || !request || request.generation!==worldData.recommendationProfileGeneration()) return false;
        session.cancelBrowse();pendingAlbumRoute=null;
        pushRoute();feedbackRequest=request;
        searchOpen=false;artistSearchOpen=false;page="feedback";
        Qt.callLater(root.parkFocus);
        return true;
    }
    function applyRecommendationAction(ref,action,generation) {
        if(page!=="feedback" || !feedbackRequest || generation!==feedbackRequest.generation) return false;
        // A refused save keeps the preference page open on the same choices.
        if(!worldData.setRecommendationFeedback(ref,action,generation)) return false;
        return goBack();
    }
    onLifecycleActiveChanged: {
        if (lifecycleActive) {
            hudOpen = false;
            if(videoDisplayed) enterVideoFullscreen();
            else revealVideoHud();
        }
        else {root.cancelAlbumOpen();root.cancelPendingVideoOpen(true);exitVideoFullscreen();videoHudVisible=true;videoHudTimer.stop();}
    }
    function cancelPendingVideoOpen(cancelLookup) {
        const pending=pendingVideoOpen;
        pendingVideoOpen=null;
        if(!cancelLookup || !pending || pending.context!==videoOpenContextKey
                || !session.videoBusy || session.videoShown) return;
        if(pending.startsPlayback) session.suspendPlayback();
        else if(session.videoSwitchCancellable) session.toggleVideo();
    }
    function finishPendingVideoOpen() {
        const pending=pendingVideoOpen;
        if(!pending)return;
        if(pending.context!==videoOpenContextKey){cancelPendingVideoOpen(false);return;}
        if(!canEnterVinyl || !visible || !lifecycleActive || searchOpen || artistSearchOpen){
            cancelPendingVideoOpen(true);return;
        }
        if(session.videoShown){
            pendingVideoOpen=null;
            // The current Universe song already owns its Back route.
            if(session.universeClipVideoId && page==="song" && browsingSong && browseSong.isCurrent)
                browsingSong=false;
            showSong();return;
        }
        if(!session.videoBusy)cancelPendingVideoOpen(false);
    }
    function requestHudVideo() {
        if(!canEnterVinyl || !visible || !lifecycleActive || searchOpen || artistSearchOpen)return;
        if(pendingVideoOpen){cancelPendingVideoOpen(true);return;}
        if(session.videoBusy || session.videoShown || (page==="song" && (!browsingSong || browseSong.isCurrent))){
            session.toggleVideo();return;
        }
        if(!session.hasVideo || !session.loaded || !session.activeQueueRow)return;
        pendingVideoOpen={context:videoOpenContextKey};
        session.toggleVideo();
        finishPendingVideoOpen();
    }
    function focusInside(item) {
        var focused=Window.window ? Window.window.activeFocusItem : null;
        while(focused){if(focused===item)return true;focused=focused.parent;}
        return false;
    }
    function videoShortcutAllowed() {
        var focused=Window.window ? Window.window.activeFocusItem : null;
        return (!focused || typeof focused.cursorPosition!=="number") && (!focused || focusInside(root));
    }
    function revealVideoHud() {
        videoHudVisible=true;
        if(videoFullscreen && videoDisplayed && visible && lifecycleActive && !searchOpen
                && session.loaded && !session.paused && !videoHudHover.hovered && !focusInside(bar))videoHudTimer.restart();
        else videoHudTimer.stop();
    }
    // A song's video always fills the window, like Theatre's player: no separate
    // fullscreen toggle inside a fullscreen app (Hemanth 2026-12-01). Leaving the
    // video returns to the song page with the audio still playing.
    // Upright phones keep the portrait song layout (video on top, Back and controls
    // in view); turning the phone sideways goes full screen.
    function enterVideoFullscreen() {
        if(!videoDisplayed || searchOpen || !visible || !lifecycleActive || narrowPortrait)return;
        if(!videoFullscreen){
            videoReturnFocus=Window.window ? Window.window.activeFocusItem : null;
            videoFullscreen=true;
        }
        revealVideoHud();
        Qt.callLater(function(){if(root.videoFullscreen)song?.forceActiveFocus(Qt.ShortcutFocusReason);});
    }
    function leaveVideo() {
        if(videoDisplayed && song.pageData && song.pageData.videoShown) song.pageData.toggleVideo();
        else exitVideoFullscreen();
    }
    function toggleVideoFullscreen() { leaveVideo(); }
    function exitVideoFullscreen() {
        if(!videoFullscreen)return;
        videoFullscreen=false;revealVideoHud();
        var previous=videoReturnFocus;videoReturnFocus=null;
        Qt.callLater(function(){
            if(!root || !root.visible || !root.lifecycleActive || root.page!=="song")return;
            try{if(previous && previous.visible && previous.enabled){previous.forceActiveFocus(Qt.BacktabFocusReason);return;}}catch(error){}
            if (root.fullWindowDetail && detailTitleBar.visible) detailTitleBar.backItem.focusControl(Qt.BacktabFocusReason);
            else song?.focusBackControl();
        });
    }
    Timer {
        id: videoHudTimer
        interval: 2500
        running: root.videoFullscreen && root.videoDisplayed && root.visible && root.lifecycleActive && !root.searchOpen
            && root.videoHudVisible && session.loaded && !session.paused
            && !videoHudHover.hovered && !root.focusInside(bar)
        onTriggered: if(root.videoFullscreen)root.videoHudVisible=false
    }
    Connections {
        target: root
        function onPageChanged(){root.pendingMixPlay=null;root.cancelPendingVideoOpen(true);if(root.page!=="song")root.exitVideoFullscreen();}
        function onSearchOpenChanged(){if(root.searchOpen){root.cancelPendingVideoOpen(true);root.exitVideoFullscreen();}else if(root.videoDisplayed)root.enterVideoFullscreen();}
        function onArtistSearchOpenChanged(){if(root.artistSearchOpen)root.cancelPendingVideoOpen(true);}
        function onVisibleChanged(){if(!root.visible)root.cancelPendingVideoOpen(true);}
        function onCanEnterVinylChanged(){if(!root.canEnterVinyl)root.cancelPendingVideoOpen(true);}
    }
    Connections {
        target: session
        function onVideoShownChanged(){root.loadRouteDetail();root.finishPendingVideoOpen();if(!session.videoShown)root.exitVideoFullscreen();}
        function onVideoBusyChanged(){root.loadRouteDetail();root.finishPendingVideoOpen();}
        function onErrorChanged(){
            if(session.error && root.pendingVideoOpen && root.pendingVideoOpen.startsPlayback)
                root.cancelPendingVideoOpen(false);
        }
        function onPausedChanged(){if(root.videoDisplayed)root.revealVideoHud();}
        function onLoadedChanged(){if(root.videoDisplayed)root.revealVideoHud();}
        function onProfileGenerationChanged(){root.cancelPendingVideoOpen(false);root.exitVideoFullscreen();}
    }
    function enterDiscoverSearch(online,modeToggle) {
        if(searchOpen) return;
        if(!root.canEnterVinyl){root.resetUnavailableSession();return;}
        if(page==="home" && worldData.tastePickerOpen && !theatreReturnSession) {
            Qt.callLater(function() {
                if(root.page==="home" && !root.searchOpen && worldData.tastePickerOpen)
                    world.focusArtistSearch();
            });
            return;
        }
        if(session.browsing && session.browseOperation==="album") {
            session.cancelBrowse();pendingAlbumRoute=null;
        }
        searchOriginCatalogue=session.captureCatalogue();
        searchSnapshot=null;
        artistSearchOpen=false;
        if (televisionMode) searchOpener = FocusContainment.captureOpener(root.Window.window, null)
        searchOpen=true;
    }
    function closeSearch() {
        if(!searchOpen) return;
        root.cancelDiscoverItem();
        if(searchLayer.item) searchLayer.item.commitCurrentQuery();
        if(session.browsing && session.browseOperation==="album") {
            session.cancelBrowse();pendingAlbumRoute=null;
        }
        if(!artistSearchOpen && searchOriginCatalogue) session.restoreCatalogue(searchOriginCatalogue);
        searchOpen=false;artistSearchOpen=false;searchSnapshot=null;searchOriginCatalogue=null;
        if (!televisionMode) { Qt.callLater(root.parkFocus); return; }
        const opener = searchOpener
        searchOpener = null
        Qt.callLater(function() {
            if (root.searchOpen || !root.visible || !root.lifecycleActive) return
            if (!root.televisionMode || !FocusContainment.restoreOpener(opener, true)) root.parkFocus()
        });
    }
    property var searchOpener: null
    function submitSearch() {
        if(!artistSearchOpen && !root.canEnterVinyl){root.resetUnavailableSession();return;}
        if(searchLayer.item) searchLayer.item.fillAndSearch(searchLayer.item.query);
        else worldData.submitSearch();
    }
    function setQuery(value) {
        if(!artistSearchOpen && !root.canEnterVinyl){root.resetUnavailableSession();return;}
        if(searchLayer.item) searchLayer.item.query=String(value || "");
        else worldData.setQuery(value);
    }
    function activateSearchItem(item) {
        if(artistSearchOpen) {worldData.togglePickerArtist(item);return;}
        if(!root.canEnterVinyl){root.resetUnavailableSession();return;}
        searchSnapshot=searchLayer.item.captureState(item);
        if(item.kind==="songs" && item.record)
            openSelectedSong(item.record,item.trackIndex,item.editionId);
        else activateItem(item);
    }
    // On desktop, preserve the silent focus origin and the existing Tab chain.
    function parkFocus() {
        if (televisionMode && visible && lifecycleActive) {
            if (searchOpen && !openingAlbum && searchLayer.item?.focusTvTitleEntry()) return
            if (!searchOpen || openingAlbum) {
                if (song && detailView === song && !song.browseMode && bar.focusTvTitleEntry()) return
                if (detailView?.focusTvTitleEntry?.() || focusEntry()) return
            }
        }
        if (!searchOpen || openingAlbum) (fullWindowDetail ? detailView : root).forceActiveFocus(Qt.OtherFocusReason);
    }
    property var tvPlaybackOpener: null
    function enterTvPlayback() {
        if (!televisionMode || !bar.enabled || focusInside(bar)) return false
        const opener = FocusContainment.captureOpener(root.Window.window, bar)
        if (!bar.focusTvTitleEntry()) return false
        tvPlaybackOpener = opener
        return true
    }
    function leaveTvPlayback() {
        if (!televisionMode || !focusInside(bar)) return false
        const opener = tvPlaybackOpener
        tvPlaybackOpener = null
        return FocusContainment.restoreOpener(opener, true, function() {
            if (root.hudAtShell && root.shellHudButton?.visible) {
                root.shellHudButton.forceActiveFocus(Qt.BacktabFocusReason)
                return root.shellHudButton.activeFocus
            }
            return root.detailView?.focusTvTitleEntry?.() || root.focusEntry()
        })
    }
    function focusLibrary() {Qt.callLater(root.parkFocus);}
    function showHome() {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        var alreadyOnHome=world.currentTab==="home";
        var homeWasVisible=worldData.homePageVisible;
        searchOpen=false;artistSearchOpen=false;
        session.cancelBrowse();pendingAlbumRoute=null;routeStack=[];world.listKey="";world.setTab("home");
        if(alreadyOnHome) {
            if(homeWasVisible)worldData.selectTab("home");
            worldData.refreshHome();
        }
        page="home";
        world.parkPage(0);Qt.callLater(root.parkFocus);
    }
    function openHomeDestination(tab,section,id) {
        if(tab==="discover"){root.enterDiscoverSearch(true,false);return;}
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        root.pushRoute();
        searchOpen=false;artistSearchOpen=false;
        session.cancelBrowse();pendingAlbumRoute=null;world.listKey="";world.setTab("library");page="library";
        worldData.setQuery("");personalData.setSection(section || "albums");
        if(id)personalData.openPlaylist(id);
        else if(section==="playlists")personalData.openPlaylist("");
        world.parkPage(Math.max(0,world.contentTop-world.dockedInset));Qt.callLater(root.parkFocus);
    }
    function showLibrary() {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        searchOpen=false;artistSearchOpen=false;
        session.cancelBrowse();pendingAlbumRoute=null;session.refreshLibrary();routeStack=[];world.listKey="";world.setTab("library");
        if(typeof worldData.selectTab==="function") worldData.selectTab("library");
        page="library";world.parkPage(Math.max(0,world.contentTop-world.dockedInset));focusLibrary();
    }
    function restoreAlbumOrigin(origin) {
        Qt.callLater(function() {
            if (root.openingAlbum || !origin || root.page !== origin.page || root.searchOpen !== origin.searchOpen) return;
            if (origin.focus && origin.focus.visible && origin.focus.enabled)
                origin.focus.forceActiveFocus(Qt.OtherFocusReason);
            else root.parkFocus();
        });
    }
    function cancelAlbumOpen() {
        if (!pendingAlbumRoute) return;
        pendingAlbumRoute = null;
        session.cancelBrowse();
    }

    function failAlbumOpen() {
        const origin = pendingAlbumRoute;
        const copy = copyOpen && copyOpen.browseId ? copyOpen.row : null;
        copyOpen = null;
        if (!origin) { if (copy) openCopyLocally(copy); return; }
        pendingAlbumRoute = null;
        session.markCatalogueOpenFailed(origin.openKey, true);
        if (copy) { openCopyLocally(copy); return; }
        if (!origin.homeAction) root.restoreAlbumOrigin(origin);
    }

    function openAlbum(id,action,item) {
        if (!root.canEnterVinyl) { root.resetUnavailableSession(); return; }
        if (!action && String(id || "").startsWith("vinyl:local-")) {
            // A Tankorent copy opens as its catalogue album with this copy chosen.
            const copy = root.downloadedCopyForLocalAlbum(String(id));
            if (copy) { root.openDownloadedAlbum(copy); return; }
        }
        const key = String((item ? (item.catalogueItem || item).id : "") || id || "");
        if (pendingAlbumRoute && pendingAlbumRoute.openKey === key && pendingAlbumRoute.homeAction === (action || ""))
            return;
        pendingAlbumRoute = Object.assign(captureRoute(), {homeAction:action || "", homeItem:item || {}, openKey:key});
        if (!session.openAlbum(id)) {
            root.failAlbumOpen();
            return;
        }
        if (openingAlbum) Qt.callLater(root.parkFocus);
    }

    function openVaultMusicAlbum(groupKey, album, copies) {
        if (!canEnterVinyl || !session.validAlbum(album)) return false
        session.cancelBrowse()
        pendingAlbumRoute = null
        externalDetailReturnDepth = routeStack.length
        pushRoute()
        session.shownEdition = session.normalize(album)
        session.shownDisc = 0
        searchSnapshot = null
        searchOriginCatalogue = null
        searchOpen = false
        artistSearchOpen = false
        vaultMusicRoute = {groupKey: groupKey, albumId: album.id, copies: copies}
        refreshVaultMusicCopies()
        page = "album"
        Qt.callLater(parkFocus)
        return true
    }

    function refreshVaultMusicCopies() {
        const available = {}
        if (vaultMusicRoute && vaultMusicLibrary) {
            for (const copy of vaultMusicRoute.copies) {
                if (vaultMusicLibrary.availableMusicPath(vaultMusicRoute.groupKey, copy.fileId))
                    available[copy.disc + ":" + copy.index] = copy
            }
        }
        availableVaultTracks = available
    }

    Connections {
        target: root.vaultMusicRoute ? root.vaultMusicLibrary : null
        function onChanged() { root.refreshVaultMusicCopies() }
    }
    Connections {
        target: root.vaultMusicRoute ? Qt.application : null
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationActive) root.refreshVaultMusicCopies()
        }
    }

    function vaultFileIdForTrack(index) {
        if (!vaultMusicRoute || session.shownEdition.id !== vaultMusicRoute.albumId
                || routeStack.length !== externalDetailReturnDepth + 1) return ""
        const disc = session.shownEdition.discNumbers[session.shownDisc]
        const copy = availableVaultTracks[disc + ":" + index]
        const track = session.tracks[index]
        return copy && track && copy.trackId === track.id ? copy.fileId : ""
    }
    // A separate catalogue read lane keeps collection browsing independent of
    // the player, queue, Library, and the session's ordinary browse request.
    function cancelNamedCollectionOpen() {
        collectionOpenTimeout.stop()
        namedCollectionPending = null
        namedCollectionRequestId = -1
        if (session.source && typeof session.source.cancel === "function")
            session.source.cancel("named-collections")
    }
    function finishNamedCollectionOpen(success, state) {
        collectionOpenTimeout.stop()
        namedCollectionPending = null
        namedCollectionRequestId = -1
        if (success) namedCollectionReturn = {page:page, depth:routeStack.length}
        namedCollectionOpened(success, state)
    }
    function openNamedCollectionReference(reference, retry) {
        cancelNamedCollectionOpen()
        if (!root.canEnterVinyl || !session.source) {
            namedCollectionOpened(false, "retry")
            return
        }
        const artist = reference.route === "vinyl-artist-detail"
        if (artist && reference.source === "vinyl-local") {
            const found = (artistData.localAlbums || []).some(function(record) {
                if ((record.artistIds || []).indexOf(reference.sourceId) >= 0) return true
                return (record.tracks || []).some(function(track) {
                    return (track.artistIds || []).indexOf(reference.sourceId) >= 0
                })
            })
            if (!found) {
                namedCollectionOpened(false, "unavailable")
                return
            }
            showArtist({id:reference.sourceId, name:reference.title})
            finishNamedCollectionOpen(true, "")
            return
        }
        const value = artist ? String(reference.sourceId || "").replace(/^ytm:artist:/, "")
                             : String((reference.payload || {}).browseId || "")
        if (!value || (artist && !/^UC[A-Za-z0-9_-]{22}$/.test(value))) {
            namedCollectionOpened(false, "unavailable")
            return
        }
        namedCollectionPending = reference
        const options = artist ? {overview: true} : {}
        if (retry) options.refresh = true
        namedCollectionRequestId = session.source.request("named-collections", artist ? "artist" : "album", value, options)
        if (namedCollectionRequestId < 0) {
            finishNamedCollectionOpen(false, "retry")
            return
        }
        collectionOpenTimeout.restart()
    }
    function acceptNamedCollectionResult(data, failure) {
        var reference = namedCollectionPending
        if (!reference) return
        if (!root.canEnterVinyl || failure) {
            finishNamedCollectionOpen(false, "retry")
            return
        }
        data = session.plainData(data)
        if (reference.route === "vinyl-artist-detail") {
            if (!data || !data.requestedChannelId || !data.name) {
                finishNamedCollectionOpen(false, "retry")
                return
            }
            if (data.requestedChannelId !== String(reference.sourceId).replace(/^ytm:artist:/, "")) {
                finishNamedCollectionOpen(false, "unavailable")
                return
            }
            showArtist({id:reference.sourceId, name:data.name, cover:reference.cover})
            finishNamedCollectionOpen(true, "")
            return
        }
        var p = reference.payload || {}
        if (!session.validAlbum(data)) {
            finishNamedCollectionOpen(false, "retry")
            return
        }
        if (String(data.id) !== p.albumId) {
            finishNamedCollectionOpen(false, "unavailable")
            return
        }
        var editions = session.normalizeEditions(data)
        var selected = editions.find(function(edition) { return edition.id === reference.editionId })
        if (!selected) {
            finishNamedCollectionOpen(false, "unavailable")
            return
        }
        if (reference.route === "vinyl-song-detail") {
            var raw = (data.editions || []).find(function(edition) { return edition.id === reference.editionId })
            if (!raw && String(data.id) === reference.editionId) raw = data
            var tracks = raw ? raw.tracks || [] : []
            var index = tracks.findIndex(function(track) { return String(track.id) === reference.sourceId })
            if (index < 0) {
                finishNamedCollectionOpen(false, "unavailable")
                return
            }
            showBrowseSong(data, index, reference.editionId)
        } else {
            session.cancelBrowse()
            pushRoute()
            session.shownEdition = selected
            session.shownDisc = 0
            searchOpen = false
            artistSearchOpen = false

            page = "album"
            Qt.callLater(root.parkFocus)
        }
        finishNamedCollectionOpen(true, "")
    }
    Timer {
        id: collectionOpenTimeout
        interval: 30000
        onTriggered: {
            root.cancelNamedCollectionOpen()
            root.namedCollectionOpened(false, "retry")
        }
    }
    Connections {
        target: session.source
        function onCompleted(lane, requestId, data, failure) {
            if (lane === "named-collections" && requestId === root.namedCollectionRequestId)
                root.acceptNamedCollectionResult(data, failure)
        }
    }
    property string songVisitLabel: ""
    property int songVisitDepth: -1
    signal songVisitFinished()
    function showSong(fromShell) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        if(session.playingIndex<0) return;
        pendingAlbumRoute = null;
        if(searchOpen && searchPage) searchSnapshot=searchPage.captureState();
        session.cancelBrowse();
        if(fromShell === true || page!=="song" || browsingSong || searchOpen) pushRoute();
        if(fromShell === true) songVisitDepth = routeStack.length;
        searchOpen=false;artistSearchOpen=false;
        browseSpinContext=null;browsingSong=false;page="song";
        Qt.callLater(root.parkFocus);
    }
    function showBrowseSong(record,index,editionId,spinContext) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        pendingAlbumRoute=null;session.cancelBrowse();pushRoute();searchOpen=false;artistSearchOpen=false;browseSong.album=record;browseSong.editionId=editionId || "";browseSong.trackIndex=index;
        browseSpinContext=spinContext || null;browsingSong=true;page="song";Qt.callLater(root.parkFocus);
    }
    function openSelectedSong(record,index,editionId) {
        if (!root.canEnterVinyl) return;
        showBrowseSong(record,index,editionId);
        if (!browseSong.isCurrent && browseSong.rawTrack.id && browseSong.playingTrack.available !== false)
            browseSong.play();
    }
    function showArtist(name) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        pendingAlbumRoute=null;session.cancelBrowse();pushRoute();searchOpen=false;artistSearchOpen=false;artistData.open(name);page="artist";
        if (artist) { artist.contentY=0; artist.selectedCategory=""; }
        Qt.callLater(root.parkFocus);
    }
    function showRecordArtist(name,record) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        var at=(record.artists || []).indexOf(name);
        if(at>=0 && (record.artistIds || [])[at]) {showArtist({name:name,id:record.artistIds[at]});return;}
        var tracks=record.tracks || [];
        for(var i=0;i<tracks.length;i++) {
            var index=(tracks[i].artists || []).indexOf(name);
            if(index>=0 && (tracks[i].artistIds || [])[index]) {showArtist({name:name,id:tracks[i].artistIds[index]});return;}
        }
        showArtist(name);
    }
    property var pendingDiscoverItem: null
    // Spin owns the ordered presentation snapshot, while the existing session
    // owns track normalization, source registration, queue and transport.
    property var pendingSpinRequest: null
    readonly property bool spinRequestAllowed: {
        const pending = pendingSpinRequest;
        if (!pending || !canEnterVinyl || !visible || !lifecycleActive
                || searchOpen || artistSearchOpen || pending.context.source !== session.source
                || pending.context.generation !== session.profileGeneration) return false;
        if (pending.background)
            return !session.shuffleEnabled && spinQueueKey() === pending.queueKey
                && (page === "song" || (page === "home" && world.currentTab === "home" && !world.listKey));
        return pending.fromBrowse
            ? page === "song" && browsingSong && browseSpinContext === pending.context
            : homeActivationAllowed && page === "home" && world.currentTab === "home" && !world.listKey;
    }
    onSpinRequestAllowedChanged: {
        const pending = pendingSpinRequest;
        if (!pending || spinRequestAllowed) return;
        // Invalidate synchronously, but don't write a dependency of this
        // binding while QML is still evaluating it.
        pending.cancelled = true;
        Qt.callLater(function() {
            if (root.pendingSpinRequest === pending) root.cancelSpinRequest();
        });
    }

    function cancelSpinRequest() {
        const pending = pendingSpinRequest;
        pendingSpinRequest = null;
        if (pending && pending.requestId >= 0 && pending.context.source)
            pending.context.source.cancel("catalogue-item");
    }

    // Resolve a card to the existing session's song descriptor. The browse
    // index is in the raw edition; rowsForSongs expects flattened disc order.
    function spinSongEntry(item, resolvedRecord) {
        const library = item.libraryItem || {};
        const album = session.albumData(resolvedRecord || item.record || item.album
            || library.album || worldData.findAlbum(item.albumId || item.id));
        if (!session.validAlbum(album)) return null;
        const editionId = resolvedRecord ? "" : String(item.editionId || library.editionId || "");
        const edition = session.albumEdition(album,editionId);
        if (!edition) return null;
        const tracks = edition.tracks || [];
        const destination = item.destination || {};
        const id = resolvedRecord ? "" : String(item.trackId || (item.row && item.row.track || {}).id
            || (library.row && library.row.track || {}).id || "");
        const videoId = !resolvedRecord && destination.provider === "youtube-music"
            ? String(destination.providerId || "") : "";
        const matches = track => !!track && (!id || track.id === id)
            && (!videoId || track.videoId === videoId || track.id === videoId || track.id === "ytm:track:" + videoId);
        let index = resolvedRecord ? 0 : Number.isInteger(item.trackIndex) ? item.trackIndex
            : Number.isInteger(item.index) ? item.index : Number.isInteger(library.index) ? library.index : -1;
        if (index < 0 || !matches(tracks[index])) {
            index = id || videoId ? tracks.findIndex(matches) : tracks.length === 1 ? 0 : -1;
        }
        if (index < 0 || !matches(tracks[index])) return null;
        const row = session.albumTrackRow(album,index,editionId);
        if (!row || row.track.available === false) return null;
        let flat = row.trackIndex;
        for (let d=0; d<row.discIndex; ++d) flat += row.edition.discs[d].length;
        return {album:album,index:flat,track:row.track,editionId:row.editionId,browseIndex:index};
    }

    function spinCatalogueCard(item) {
        const card = item.catalogueItem || item;
        return (item.requiresResolution || item.catalogueCard === true)
            && card.kind === "songs" && card.id ? card : null;
    }

    function startSpinSongAction(items,index,action) {
        if (!homeActivationAllowed || page !== "home" || world.currentTab !== "home"
                || world.listKey || (action !== "open" && action !== "play")) return;
        const snapshot = session.plainData(items);
        if (!Array.isArray(snapshot) || !Number.isInteger(index) || !snapshot[index]) return;
        startSpinRequest({items:snapshot,index:index,source:session.source,
            generation:session.profileGeneration,selected:null},action,false);
    }

    function startSpinRequest(context,action,fromBrowse) {
        cancelDiscoverItem();
        if (!canEnterVinyl || context.source !== session.source
                || context.generation !== session.profileGeneration) {
            session.browseError = qsTr("This Spin selection is no longer available.");
            return;
        }
        session.browseError = "";
        const pending = {context:context,action:action,fromBrowse:fromBrowse,
            requestId:-1,card:null,background:false};
        pendingSpinRequest = pending;
        if (!spinRequestAllowed || pending.cancelled) { cancelSpinRequest(); return; }
        // Resolve only the user's selection before starting playback.
        const item = context.items[context.index];
        if (!spinItemEligible(item)) { failSpinRequest(pending,true); return; }
        const entry = context.selected || spinSongEntry(item,null);
        if (entry) { finishSpinSelection(pending,entry); return; }
        const card = spinCatalogueCard(item);
        if (!card || !requestSpinMatch(pending,card)) failSpinRequest(pending,!card);
    }

    function failSpinRequest(pending,unavailable) {
        if (pendingSpinRequest !== pending) return;
        cancelSpinRequest();
        session.browseError = unavailable ? qsTr("This Spin song is unavailable.")
            : qsTr("This Spin song could not be prepared. Try again.");
    }

    function spinItemEligible(item) {
        if (!item || item.available === false || item.unavailable === true) return false;
        const card = spinCatalogueCard(item);
        return !card || session.unavailableCatalogueIds[String(card.id)] !== true;
    }

    function requestSpinMatch(pending,card) {
        const id = pending.context.source.request("catalogue-item","resolveCatalogueItem",card.id,{item:card});
        if (id < 0) { session.markCatalogueOpenFailed(card.id,true); return false; }
        pending.card = card;
        pending.requestId = id;
        return true;
    }

    function finishSpinSelection(pending,selectedEntry) {
        const context = pending.context;
        pendingSpinRequest = null;
        if (pending.action === "open") {
            showBrowseSong(selectedEntry.album,selectedEntry.browseIndex,selectedEntry.editionId,
                Object.assign({},context,{selected:selectedEntry}));
            return;
        }
        const entries = [], slots = [];
        let selected = -1, before = -1, after = -1;
        for (let i=0; i<context.items.length; ++i) {
            const item = context.items[i];
            if (!spinItemEligible(item)) continue;
            const entry = i === context.index ? selectedEntry : spinSongEntry(item,null);
            if (entry) {
                if (i === context.index) selected = entries.length;
                entries.push(entry);
                slots.push(i);
            } else if (spinCatalogueCard(item)) {
                if (i < context.index) before = i;
                else if (i > context.index && after < 0) after = i;
            }
        }
        if (selected < 0 || !session.playHomeSongs(entries,selected,false,{})) return;
        if (pending.fromBrowse) {
            // The song page now follows the playing occurrence, including Next/Previous.
            browseSpinContext = null;
            browsingSong = false;
        }
        // Normal recommendations already contain playable records. Only chart
        // cards without a recording need matching. Never wait for them before
        // installing the known queue; try one nearest unresolved row per side.
        const remaining = [before,after].filter(i=>i>=0)
            .sort((a,b)=>Math.abs(a-context.index)-Math.abs(b-context.index) || a-b);
        if (!remaining.length || !session.activeQueueRow
                || session.queue.length !== slots.length) return;
        const background = {context:context,background:true,slots:slots,remaining:remaining,
            queueKey:spinQueueKey(),requestId:-1,card:null};
        pendingSpinRequest = background;
        advanceSpinRequest(background);
    }

    function spinQueueKey() {
        return JSON.stringify([session.activeQueueRow ? session.activeQueueRow.queueId : "",
            session.queue.map(row=>row.queueId)]);
    }

    function advanceSpinRequest(pending) {
        if (pendingSpinRequest !== pending || pending.cancelled || !spinRequestAllowed) return;
        while (pending.remaining.length) {
            pending.cursor = pending.remaining.shift();
            const item = pending.context.items[pending.cursor];
            if (spinItemEligible(item) && requestSpinMatch(pending,spinCatalogueCard(item))) return;
        }
        pendingSpinRequest = null;
    }

    function insertSpinNeighbor(pending,entry) {
        // Detach the match before our own queueChanged notifications. An
        // externally changed queue or active occurrence invalidates this work.
        const ids = Array.from(session.queue,row=>row.queueId);
        const active = session.activeQueueRow.queueId;
        const at = pending.slots.filter(i=>i<pending.cursor).length;
        pendingSpinRequest = null;
        if (!session.appendHomeSongs([entry],false)) return;
        if (!session.activeQueueRow || session.activeQueueRow.queueId !== active
                || session.queue.length !== ids.length+1
                || ids.some((id,i)=>session.queue[i].queueId!==id)) return;
        const added = session.queue[ids.length].queueId;
        if (at < ids.length) session.moveQueue(ids.length,at);
        ids.splice(at,0,added);
        if (!session.activeQueueRow || session.activeQueueRow.queueId !== active
                || session.queue.length !== ids.length
                || ids.some((id,i)=>session.queue[i].queueId!==id)) return;
        pending.slots.splice(at,0,pending.cursor);
        pendingSpinRequest = Object.assign({},pending,{queueKey:spinQueueKey()});
        advanceSpinRequest(pendingSpinRequest);
    }

    function acceptSpinResolution(id,data,error) {
        const pending = pendingSpinRequest;
        if (!pending || pending.cancelled || pending.requestId !== id || !spinRequestAllowed) return;
        const card = pending.card;
        pending.requestId = -1;
        pending.card = null;
        const valid = !error && data && data.version === 1 && data.id === card.id
            && data.kind === card.kind && typeof data.matched === "boolean";
        const entry = valid && data.matched ? spinSongEntry({},session.plainData(data.record)) : null;
        const unavailable = valid && !data.matched;
        session.markCatalogueOpenFailed(card.id,!valid || (!unavailable && !entry));
        if (unavailable) session.markCatalogueUnavailable(card.id);
        if (pending.background) {
            if (entry) insertSpinNeighbor(pending,entry);
            else advanceSpinRequest(pending);
        } else if (entry) finishSpinSelection(pending,entry);
        else failSpinRequest(pending,unavailable);
    }

    function playBrowsedSong() {
        if (browseSong.playingTrack.available === false) return;
        if (browseSpinContext) startSpinRequest(browseSpinContext,"play",true);
        else browseSong.play();
    }

    readonly property bool discoverActivationAllowed: page==="discover" && canEnterVinyl
        && visible && lifecycleActive && !searchOpen && !artistSearchOpen
    readonly property bool homeActivationAllowed: worldVisible && canEnterVinyl
        && visible && lifecycleActive && !searchOpen && !artistSearchOpen
    readonly property bool exploreActivationAllowed: homeActivationAllowed && !!world && world.currentTab === "explore"
    onDiscoverActivationAllowedChanged: if(!discoverActivationAllowed && pendingDiscoverItem && !pendingDiscoverItem.fromHome) root.cancelDiscoverItem()
    onHomeActivationAllowedChanged: if(!homeActivationAllowed && pendingDiscoverItem && pendingDiscoverItem.fromHome) root.cancelDiscoverItem()
    onExploreActivationAllowedChanged: if (!exploreActivationAllowed && pendingDiscoverItem && pendingDiscoverItem.fromExplore) root.cancelDiscoverItem()
    Component.onDestruction: root.cancelDiscoverItem()

    function cancelDiscoverItem() {
        cancelSpinRequest();
        var pending=pendingDiscoverItem;
        pendingDiscoverItem=null;
        if(pending) pending.source.cancel("catalogue-item");
    }

    function resolveDiscoverItem(item,action,fromHome) {
        if(!(fromHome ? homeActivationAllowed : discoverActivationAllowed)) return;
        cancelSpinRequest();
        var fromExplore = fromHome && exploreActivationAllowed;
        var explorePlay = fromExplore && action === "play" && item.kind === "songs";
        if(pendingDiscoverItem) {
            if(!explorePlay) return;
            // Play the latest selection, not a slower match for the previous click.
            if(pendingDiscoverItem.item.id === item.id) return;
            cancelDiscoverItem();
        }
        var source=session.source;
        session.browseError="";
        var id=source ? source.request("catalogue-item","resolveCatalogueItem",item.id,{item:item}) : -1;
        if (id < 0) {
            session.markCatalogueOpenFailed(item.id, true);
            return;
        }
        pendingDiscoverItem={id:id,item:item,source:source,generation:session.profileGeneration,
            action:action || "open",fromHome:fromHome===true,fromExplore:fromExplore};
        if(explorePlay) hudOpen = true;
    }

    function acceptDiscoverItem(id,data,error) {
        var pending=pendingDiscoverItem;
        if(!pending || pending.id!==id) return;
        var item=pending.item;
        var current=(pending.fromExplore ? exploreActivationAllowed : pending.fromHome ? homeActivationAllowed : discoverActivationAllowed)
            && session.source===pending.source && session.profileGeneration===pending.generation;
        var valid=!error && data && data.version===1 && data.id===item.id && data.kind===item.kind
            && typeof data.matched==="boolean";
        const track = data && data.record && (data.record.tracks || [])[0];
        const playable = track && track.id && track.available !== false;
        // Keep the pending song in the bar until playback takes over its busy state.
        if (current && valid && data.matched && hudPendingSong && playable) {
            session.markCatalogueOpenFailed(item.id, false);
            session.playAlbum(data.record, 0);
            if (pendingDiscoverItem === pending) pendingDiscoverItem = null;
            return;
        }
        pendingDiscoverItem = null;
        if (!current) return;
        if (!valid) {
            session.markCatalogueOpenFailed(item.id, true);
            return;
        }
        if (!data.matched) {
            session.markCatalogueOpenFailed(item.id, false);
            session.markCatalogueUnavailable(item.id);
            return;
        }
        if (item.kind === "albums" && data.albumId
                && (pending.action === "open" || pending.action === "save")) {
            root.openAlbum(data.albumId, pending.action === "save" ? "save" : "", item);
            return;
        }
        if (item.kind === "artists" && data.artistId) {
            session.markCatalogueOpenFailed(item.id, false);
            if (pending.action === "radio")
                recommendations.startHomeRadio({provider:"youtube-music",providerId:String(data.artistId).replace(/^ytm:artist:/,""),name:item.title});
            else showArtist({id:data.artistId,name:item.title,cover:data.cover || ""});
            return;
        }
        if (playable && !(pending.fromExplore && pending.action === "play")) {
            session.markCatalogueOpenFailed(item.id, false);
            if (pending.action === "inspect") showBrowseSong(data.record,0);
            else if (pending.fromHome && pending.action !== "open") performHomeRecordAction(data.record,{},pending.action);
            else {
                session.playAlbum(data.record,0);
                root.showSong();
            }
            return;
        }
        session.markCatalogueOpenFailed(item.id, true);
    }

    Connections {
        target: session.source
        ignoreUnknownSignals: true
        function onCompleted(lane,id,data,error) {
            if(lane==="catalogue-item") {
                if (root.pendingSpinRequest) root.acceptSpinResolution(id,data,error);
                else root.acceptDiscoverItem(id,data,error);
            }
        }
        function onProfileLeaving() {root.cancelDiscoverItem();}
        function onShuttingDown() {root.cancelDiscoverItem();}
    }

    Connections {
        target: session
        function onProfileGenerationChanged() {root.cancelDiscoverItem();root.cancelAlbumOpen();}
        function onSourceChanged() {root.cancelDiscoverItem();root.cancelAlbumOpen();}
    }

    function activateItem(item, inspectSong) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        if (item.libraryItem) { root.activateHomeItem(item,"activate"); return; }
        if(item.catalogueCard===true || (item.requiresResolution && item.catalogueItem)) {
            var catalogueItem = item.catalogueItem || item;
            var action = "open";
            if (catalogueItem.kind === "songs") {
                if (inspectSong) action = "inspect";
                else if (exploreActivationAllowed) action = "play";
            }
            root.resolveDiscoverItem(catalogueItem,action,page!=="discover");
            return;
        }
        if(item.kind==="mixes") {
            root.pushRoute();searchOpen=false;artistSearchOpen=false;
            session.browseError="";homeListeningError="";
            recommendations.openHomeMix(String(item.mixId || "personal"));
            page="mix";
            if (homeMix) { homeMix.savedPlaylistId=""; homeMix.contentY=0; }
            root.parkFocus();return;
        }
        if(Presentation.kind(item)==="radio") {
            homeListeningError="";
            recommendations.startHomeRadio(item.seedArtist || item);return;
        }
        if(item.kind==="resume") {
            if(item.unavailable){session.browseError="This song is no longer available.";return;}
            if(item.resumeCurrent){if(session.playingIndex<0)return;if (session.paused) session.togglePause();root.showSong();}
            else if(session.resumeSavedCheckpoint(item.resumeEntry))root.showSong();
            return;
        }
        var destination=item.destination || {};
        if(destination.kind==="video") {
            root.cancelDiscoverItem();
            searchOpen=false;artistSearchOpen=false;
            session.playArtistVideo({videoId:destination.providerId,title:item.title,cover:item.cover},"","");
            return;
        }
        if(destination.kind==="album") {
            // The existing catalogue owns stable album UUIDs; its browse route
            // accepts the provider browse ID before that record is registered.
            var destinationAlbumId=String(destination.provider==="youtube-music"
                ? destination.providerId || "" : destination.id || destination.providerId || "");
            if(destinationAlbumId) openAlbum(destinationAlbumId,"",item);
            return;
        }
        if(destination.kind==="artist") {
            showArtist({id:String(destination.id || destination.providerId || ""),
                name:String(item.name || item.artist || item.title || "")});
            return;
        }
        if(destination.kind==="song") {
            var record=item.record || null, tracks=record && Array.isArray(record.tracks) ? record.tracks : [];
            var trackIndex=Number(item.trackIndex);
            if(!Number.isInteger(trackIndex) || trackIndex<0 || trackIndex>=tracks.length) {
                var trackIds=[String(item.trackId || ""),String(destination.id || ""),String(destination.providerId || "")];
                trackIndex=tracks.findIndex(function(track){return track && trackIds.indexOf(String(track.id || ""))>=0;});
            }
            if(record && trackIndex>=0 && trackIndex<tracks.length) {
                const editionId = String(item.editionId || "");
                showBrowseSong(record, trackIndex, editionId);
                if (!inspectSong && browseSong.playingTrack.available !== false) {
                    if (item.startWithVideo === true) {
                        browsingSong = false;
                        session.playAlbum(record, trackIndex, editionId, true);
                    } else browseSong.play();
                }
            }
            else session.browseError="Song details are not available.";
            return;
        }
        if(item.kind==="playlists"){root.openHomeDestination("library","playlists",item.id);return;}
        if(item.kind==="saved-song") {
            var saved=personalData.homeCollections.songs.find(song=>song.id===item.id);
            if(saved)personalData.openSong(saved,!inspectSong);
            return;
        }
        if(item.kind==="artists") {showArtist({id:item.artistId || "",name:item.artist || item.title});return;}
        var albumId=item.albumId || item.id;
        var record=typeof worldData.findAlbum==="function" ? worldData.findAlbum(albumId)
            : worldData.catalogue.albums.find(function(a){return a.id===albumId});
        if(item.kind==="songs" && record) {
            if (inspectSong) showBrowseSong(record,item.trackIndex,item.editionId);
            else openSelectedSong(record,item.trackIndex,item.editionId);
        } else openAlbum(albumId,"",item);
    }
    function performHomeRecordAction(record,item,action) {
        if(!record || !session.profileActive || session.shuttingDown)return;
        if(action==="radio") {
            var ids=record.artistIds || ((record.tracks || [])[0] || {}).artistIds || [];
            var id=ids.find(function(value){return String(value).indexOf("ytm:artist:")===0;});
            if(id)recommendations.startHomeRadio({provider:"youtube-music",providerId:id.slice(11),name:(record.artists || [])[0] || ""});
            else session.browseError=qsTr("Artist radio is unavailable for this pick.");
            return;
        }
        var index=Number.isInteger(item.resumeTrack) ? item.resumeTrack-1 : Number(item.trackIndex) || 0;
        if(index>=0 && index<(record.tracks || []).length)session.playAlbum(record,index);
    }
    function activateHomeItem(item,action) {
        if(!item || !homeActivationAllowed || item.available===false || item.unavailable===true)return;
        if(["open","play","save","radio","activate"].indexOf(action)<0)return;
        cancelSpinRequest();
        if(action==="play" && Presentation.kind(item)==="artists")action="open";
        if(item.libraryItem && (action==="open" || action==="activate")) {
            const song = item.libraryItem;
            if(item.libraryAction==="openPlaylist")root.openHomeDestination("library","playlists",song.id);
            else if(item.libraryAction==="openDownloadedSong") {
                if (action==="activate") openSelectedSong(song.album,song.index,song.editionId);
                else showBrowseSong(song.album,song.index,song.editionId);
            }
            else if(item.libraryAction==="openSong") personalData.openSong(song,action==="activate");
            else if(["activateAlbum","activateArtist"].includes(item.libraryAction)) personalData[item.libraryAction](song);
            return;
        }
        if(item.requiresResolution && item.catalogueItem || item.catalogueCard===true) {
            const card = item.catalogueItem || item;
            resolveDiscoverItem(card,action==="open" && card.kind==="songs" ? "inspect" : action,true);
            return;
        }
        var kind=String(item.kind || "");
        if(action==="open" || action==="activate"){activateItem(item,action==="open");return;}
        if(action==="play" && kind==="albums" && item.resumeEntry){session.resumeSavedCheckpoint(item.resumeEntry);return;}
        if(action==="play" && item.row && item.album){
            session.playSongs([{album:item.album,track:item.row.track,index:item.index,editionId:item.editionId}],false);return;
        }
        if(action==="radio" || Presentation.kind(item)==="radio") {
            if(kind==="songs"){performHomeRecordAction(item.record || {},item,"radio");return;}
            var seed=item.seedArtist || item;
            if(seed.provider==="local"){
                var localSongs=personalData.availableSongs.filter(function(song){
                    var row=song.row || {};
                    var ids=(row.track || {}).artistIds || (row.edition || {}).artistIds || (song.album || {}).artistIds || [];
                    return ids.indexOf(seed.providerId || seed.id || seed.artistId)>=0;
                });
                if(localSongs.length)session.playSongs(localSongs,true);
                else session.browseError=qsTr("No local songs are available for this artist.");
                return;
            }
            recommendations.startHomeRadio(item.seedArtist || item);return;
        }
        if(kind==="mixes") {
            pendingMixPlay={id:item.mixId || "personal",generation:session.profileGeneration};
            recommendations.openHomeMix(pendingMixPlay.id);return;
        }
        var record=item.record || item.album || (item.libraryItem || {}).album || worldData.findAlbum(item.albumId || item.id);
        if(action==="save") {openAlbum((item.destination || {}).providerId || item.albumId || item.id,"save",item);return;}
        if(record){performHomeRecordAction(record,item,action);return;}
        if(kind==="albums")openAlbum((item.destination || {}).providerId || item.albumId || item.id,"play",item);
    }
    function queuedAudioIds() {
        return session.queue.map(row=>String((row.track || {}).videoId || row.trackId || (row.track || {}).id || "")).filter(id=>!!id);
    }
    function restoreHomeRadio() {
        if(!root.canEnterVinyl || !session.radioContext || session.radioContext.kind!=="artist-radio")return;
        if(!recommendations.homeRadioActive)recommendations.restoreHomeRadio(session.radioContext,root.queuedAudioIds());
    }
    function refillHomeRadio() {
        if(!root.canEnterVinyl || session.paused || !recommendations.homeRadioActive)return;
        if(session.queue.length-session.queueIndex<=3 && recommendations.homeRadioState==="ready")
            recommendations.refillHomeRadio(root.queuedAudioIds());
    }
    function requestOverlayBack() {
        if (worldVisible && world && typeof world.dismissPlaylistDialog === "function"
                && world.dismissPlaylistDialog()) return true;
        if (playlistPicker.visible) {
            playlistPicker.close();
            return true;
        }
        if (queuePanel.visible) {
            queuePanel.close();
            return true;
        }
        if (albumSourcesOpen) return albumSources.item.requestEscape();
        return bar.requestOverlayBack();
    }
    function goBack() {
        if (root.requestOverlayBack()) return true;
        if (tvPlaybackOpener && root.leaveTvPlayback()) return true;
        tvPlaybackOpener = null;
        if (pendingSpinRequest && pendingSpinRequest.background) cancelSpinRequest();
        if ((pendingDiscoverItem || pendingSpinRequest) && !searchOpen) {
            root.cancelDiscoverItem();
            return true;
        }
        root.cancelPendingVideoOpen(true);
        if (videoFullscreen && !(universeClipActive && externalDetailReturnOnBack)) {leaveVideo();return true;}
        if (openingAlbum) {
            const origin = pendingAlbumRoute;
            pendingAlbumRoute = null;
            session.cancelBrowse();
            if (finishExternalDetailReturn()) return true;
            restoreAlbumOrigin(origin);
            return true;
        }
        if(searchOpen) {
            closeSearch()
            if (theatreReturnSession) finishExternalDetailReturn()
            return true
        }
        if(!root.canEnterVinyl) {
            if(artistSearchOpen) {artistSearchOpen=false;searchOpen=false;return true;}
            if (finishExternalDetailReturn()) return true
            root.resetUnavailableSession();return true;
        }
        if (page === "artist" && artist?.requestInnerBack()) return true;
        if (namedCollectionReturn && page === namedCollectionReturn.page
                && routeStack.length === namedCollectionReturn.depth) {
            namedCollectionReturn = null
            root.goBack()
            namedCollectionBackRequested()
            return true
        }
        // A pending detail request has not pushed its route yet, so Back first
        // cancels only that request. Other browse work must not mask a saved
        // route return (for example, a catalogue search during a detour).
        if(session.browsing && session.browseOperation==="album") {
            session.cancelBrowse();pendingAlbumRoute=null;
            finishExternalDetailReturn();
            return true;
        }
        if (finishExternalDetailReturn()) return true
        if(routeStack.length) {
            if(session.browsing) session.cancelBrowse();
            if(root.worldVisible) world.rememberCurrentTab();
            var next=routeStack.slice(),state=next.pop();routeStack=next;restoringRoute=true;
            if(state.browseState && typeof worldData.restoreBrowseState==="function")
                worldData.restoreBrowseState(state.browseState);
            world.restoreRouteState(state.worldState || {});
            searchSnapshot=state.searchSnapshot || null;
            searchOriginCatalogue=state.searchOriginCatalogue || null;
            artistSearchOpen=false;
            searchOpen=state.searchOpen===true;
            session.shownEdition=state.edition;session.shownDisc=state.disc;session.refreshLibrary();
            if(artistData.name!==state.artistName || artistData.artistId!==state.artistId) artistData.open({name:state.artistName,id:state.artistId,cover:state.artistCover});
            artistData.activeTab=state.artistTab;artistData.filter=state.artistFilter;artistData.categoryFilter=state.artistCategoryFilter;artistData.newestFirst=state.artistNewest;artistData.allSongs=state.artistAllSongs;
            browsingSong=state.browsingSong;browseSong.album=state.songAlbum;browseSong.editionId=state.songEdition;browseSong.trackIndex=state.songIndex;browseSpinContext=state.spinContext || null;
            feedbackRequest=state.feedbackRequest || null;
            page=state.page;
            if (artist) {
                artist.selectedCategory=state.artistCategory;
                artist.sectionReturnY=state.artistCategoryReturnY;
                artist.sectionReturnFocus=state.artistCategoryReturnFocus;
            }
            restoringRoute=false;
            if (songVisitLabel && routeStack.length < songVisitDepth) {
                songVisitDepth = -1;
                songVisitFinished();
                return true;
            }
            if (finishExternalDetailReturn()) return true
            const restoredStack = routeStack;
            Qt.callLater(function(){
                if(!root || root.routeStack !== restoredStack || root.page !== state.page) return;
                // Finish the now-visible browse layout before restoring its offset.
                // Home's layout anchoring would otherwise rebase against positions
                // left over from when the browse shell was hidden.
                if (root.worldVisible && typeof world.restorePageOffset === "function")
                    world.restorePageOffset(state.worldY);
                else worldScroll.contentY=state.worldY;
                if (album) album.contentY=state.albumY;
                if (artist) artist.contentY=state.artistY;
                // Page visibility and delegated list items settle after the route
                // mutation; focus can only be restored once the destination is visible.
                Qt.callLater(function(){
                    if(!root || root.routeStack !== restoredStack || root.page !== state.page || root.searchOpen) return;
                    if(state.focus && state.focus.visible && state.focus.enabled && state.focus.accessibleName!==undefined)
                        state.focus.forceActiveFocus(Qt.TabFocusReason);
                    else if(root.worldVisible && state.keyboardFocus) world.focusCurrent();
                    else root.parkFocus();
                });
            });
            return true;
        }
        if(session.browsing) {session.cancelBrowse();pendingAlbumRoute=null;if(worldVisible && searchOpen){searchOpen=false;artistSearchOpen=false;}return true;}
        if(worldVisible && searchOpen) {searchOpen=false;artistSearchOpen=false;return true;}
        if(worldVisible && world.listKey) {world.backFromList();return true;}
        if(worldVisible && page==="library" && world.backFromLibrary())return true;
        if(!worldVisible) {showLibrary();return true;}
        return false;
    }
    function finishExternalDetailReturn() {
        if (!externalDetailAtBoundary || (theatreReturnSession && searchOpen)) return false
        const movie = theatreReturnSession
        externalDetailReturnDepth = -1
        if (movie) theatreBackRequested(movie)
        else externalDetailBackRequested()
        return true
    }
    // An import reports by state alone: the Library rows, the progress bar and the identity chooser.
    // A downloaded album whose import succeeds is marked filed in the download ledger; one that does
    // not stays Downloaded, is retried the next time Vinyl opens, and its row on the Downloads page
    // shows the house Retry control.
    function finishImport(outcome) {
        downloadImportActive = false;
        const service = albumTorrentService;
        if (!outcome || !service || typeof service.markImported !== "function") return;
        const clean = (outcome.errors || []).length === 0 && outcome.pendingIdentity !== true
            && ((Number(outcome.albums) || 0) > 0 || (Number(outcome.imported) || 0) > 0);
        if (clean && (outcome.paths || []).length) service.markImported(Array.from(outcome.paths));
    }
    function importLocalFiles(paths) {
        if(!root.canEnterVinyl) {root.resetUnavailableSession();return;}
        if (!paths || !paths.length || session.importing) return;
        downloadImportActive = false;
        showLibrary();
        try { session.importFilesAsync(paths); } catch (error) {}
    }
    Keys.onTabPressed: event => {
        event.accepted = root.fullWindowDetail && root.detailView.activeFocus && root.detailTitleBar.visible;
        if (event.accepted) root.detailTitleBar.backItem.focusControl(Qt.TabFocusReason);
    }
    // Player keys (Hemanth 2026-12-02), matched to Theatre's player where Vinyl's pages
    // allow it. Anywhere in Vinyl: Space play/pause, M mute, Shift+Left/Right seek 10 s,
    // Ctrl+Left/Right previous/next song, Ctrl+Up/Down volume, and the media keys. In the
    // full-window video, plain Left/Right seek and Up/Down change volume, exactly like
    // Theatre (on the pages, plain arrows keep moving between cards). Focused buttons and
    // text fields keep their own keys: this only sees what they leave unhandled.
    function handlePlayerKey(event) {
        if(!visible || !lifecycleActive || searchOpen || artistSearchOpen || !videoShortcutAllowed()
                || session.playingIndex<0) return false;
        var mods=event.modifiers & (Qt.ControlModifier|Qt.ShiftModifier|Qt.AltModifier|Qt.MetaModifier);
        var plain=mods===0, ctrl=mods===Qt.ControlModifier, shift=mods===Qt.ShiftModifier;
        var video=videoFullscreen && videoDisplayed;
        switch(event.key) {
        case Qt.Key_MediaTogglePlayPause: case Qt.Key_MediaPlay: case Qt.Key_MediaPause:
            session.togglePause(); return true;
        case Qt.Key_Space:
            if(!plain) return false;
            session.togglePause(); return true;
        case Qt.Key_MediaNext: session.next(1); return true;
        case Qt.Key_MediaPrevious: session.next(-1); return true;
        case Qt.Key_M:
            if(!plain) return false;
            session.mute=!session.mute; return true;
        case Qt.Key_Left: case Qt.Key_Right:
            var direction=event.key===Qt.Key_Right ? 1 : -1;
            if(ctrl) {session.next(direction); return true;}
            if(shift || (plain && video)) {
                var target=Number(session.position)+10*direction;
                if(Number(session.duration)>0) target=Math.min(target,Number(session.duration)-1);
                session.seek(Math.max(0,target)); return true;
            }
            return false;
        case Qt.Key_Up: case Qt.Key_Down:
            if(!(ctrl || (plain && video))) return false;
            session.mute=false;
            session.volume=Math.max(0,Math.min(100,Number(session.volume)+(event.key===Qt.Key_Up ? 5 : -5)));
            return true;
        }
        return false;
    }
    Keys.onPressed: event => {
        if (!root.shellOwnsBack && (event.key === Qt.Key_Escape || event.key === Qt.Key_Back)) {
            event.accepted = event.isAutoRepeat || root.goBack();
            return;
        }
        if(root.videoDisplayed)root.revealVideoHud();
        if(root.handlePlayerKey(event)) {event.accepted=true;return;}
        if (televisionMode && browseShell) {
            const focusItem = root.Window.window?.activeFocusItem
            if ((focusItem === root || focusItem === detailView)
                    && [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].includes(event.key)) {
                root.parkFocus()
                event.accepted = true
            }
            return;
        }
        if (!world || !(root.activeFocus || world.activeFocus || (root.fullWindowDetail && root.detailView.activeFocus))
                || [Qt.Key_Up,Qt.Key_Down,Qt.Key_Left,Qt.Key_Right].indexOf(event.key)<0) return;
        if (root.openingAlbum) return;
        if (root.worldVisible) world.focusCurrent();
        else if (root.page==="album") album?.focusPrimaryControl();
        else if (root.page==="song") {
            if (root.fullWindowDetail && detailTitleBar.visible) detailTitleBar.backItem.focusControl(Qt.TabFocusReason);
            else song?.focusBackControl();
        }
        else if (root.page==="artist") artist?.forceActiveFocus(Qt.TabFocusReason);
        event.accepted=true;
    }
    Theme {id:theme}
    VinylLiveSession {
        id:session
        deferInitialRestore: root.deferInitialRestore
        videoSurface: root.trailerSurface || song?.videoSurface || null
        onImportFinished: outcome => root.finishImport(outcome)
        onBrowseErrorChanged: {
            if (root.pendingAlbumRoute && browseError && browseOperation === "album" && session.browseRequest < 0)
                root.failAlbumOpen();
        }
        onAlbumOpened: {
            if(!root.canEnterVinyl){session.cancelBrowse();root.pendingAlbumRoute=null;root.resetUnavailableSession();return;}
            var pending=root.pendingAlbumRoute;
            root.copyOpen=null;
            if (pending) session.markCatalogueOpenFailed(pending.openKey, false);
            if(pending && pending.homeAction) {
                root.pendingAlbumRoute=null;
                if(pending.homeAction==="save"){if(!session.saved)session.toggleSaved();}
                else root.performHomeRecordAction(session.shownEdition.sourceAlbum,pending.homeItem,pending.homeAction);
                return;
            }
            if(!root.restoringRoute)root.routeStack=root.routeStack.concat([root.pendingAlbumRoute || root.captureRoute()]);
            root.pendingAlbumRoute=null;root.searchSnapshot=null;root.searchOriginCatalogue=null;root.searchOpen=false;root.artistSearchOpen=false;root.page="album";Qt.callLater(root.parkFocus);
        }
        onPlaybackRequested: {
            const occurrence = session.activeQueueRow ? session.activeQueueRow.queueId : "";
            if (occurrence && occurrence !== root.lastHudPlaybackOccurrence) {
                root.lastHudPlaybackOccurrence = occurrence;
                if (root.hudHasMedia && root.lifecycleActive && root.page !== "song") root.hudOpen = true;
            }
            if(root.canEnterVinyl && root.visible && root.lifecycleActive && !root.searchOpen
                    && !root.artistSearchOpen && !session.ephemeralTrailer && !root.universeClipActive
                    && session.activeQueueRow && session.activeQueueRow.startWithVideo === true)
                root.pendingVideoOpen={context:root.videoOpenContextKey, startsPlayback:true};
            root.playbackRequested();
        }
        onArtistRequested: name => root.showRecordArtist(name,session.shownEdition.sourceAlbum || {})
        onQueueRequested: if(root.canEnterVinyl)queuePanel.open()
        onProfileGenerationChanged: {
            root.lastHudPlaybackOccurrence = "";
            if (root.vaultMusicRoute || root.theatreReturnSession) root.externalDetailReturnDepth = -1;
            root.browseSpinContext=null;
            root.cancelNamedCollectionOpen();root.namedCollectionReturn=null;
            root.feedbackRequest=null;
            root.pendingMixPlay=null;
            pendingAlbumRoute=null;root.searchSnapshot=null;root.searchOriginCatalogue=null;root.searchOpen=false;root.artistSearchOpen=false;
            artistData.open({id:"",name:""});root.routeStack=[];root.page="home";
            if(world)world.resetRouteState("home");
            Qt.callLater(function(){
                if(!root)return;
                if(root.deferInitialRestore || root.universeMusicTitle.length || root.pendingAlbumRoute || root.page!=="home")return;
                if(root.canEnterVinyl){if(root.homeLanding)root.showHome();else root.showLibrary();}
                else root.resetUnavailableSession();
            });
        }
    }
    VinylLiveWorldData {id:worldData;session:session;personalLibrary:personalData;recommendationService:recommendations;
        canEnterVinyl: root.canEnterVinyl
        legacyCarouselEnabled: false
        homePageVisible: root.componentReady && root.visible && root.lifecycleActive && root.canEnterVinyl
            && root.page === "home" && root.world && root.world.currentTab === "home" && !root.world.listKey
            && !root.searchOpen && !root.artistSearchOpen && !worldData.tastePickerOpen
        onItemRequested: item => root.activateItem(item);onResumeRequested:root.activateItem({kind:"resume",resumeCurrent:true});onHomeDestinationRequested:(tab,section,id)=>root.openHomeDestination(tab,section,id);onRecommendationActionsRequested:request=>root.showRecommendationActions(request)}
    Connections {
        target:recommendations
        function onHomeChanged() {Qt.callLater(root.restoreHomeRadio);}
        function onHomeRadioBatchReady(songs,append) {
            if(!root.canEnterVinyl || !recommendations.homeRadioActive)return;
            var values=session.plainData(songs);
            var accepted=append ? session.appendHomeSongs(values,true)
                :session.playHomeSongs(values,0,false,session.plainData(recommendations.homeRadioContext));
            if(!accepted){
                root.homeListeningError=session.browseError;
                recommendations.stopHomeRadio();session.setRadioContext({});return;
            }
            if (!append && root.page === "song") root.showSong();
        }
        function onListeningChanged() {
            var pending=root.pendingMixPlay,view=session.plainData(recommendations.homeMixView);
            if(pending && pending.generation===session.profileGeneration && view.id===pending.id && view.songs && view.songs.length) {
                root.pendingMixPlay=null;session.playHomeSongs(view.songs,0,false,{});
            }
            Qt.callLater(root.refillHomeRadio);
        }
        ignoreUnknownSignals:true
    }
    Connections {
        target:session
        function onManualPlaybackStarted() {root.cancelSpinRequest();root.pendingMixPlay=null;root.homeListeningError="";recommendations.stopHomeRadio();}
        function onRadioContextChanged() {Qt.callLater(root.restoreHomeRadio);}
        function onQueueIndexChanged() {Qt.callLater(root.refillHomeRadio);}
        function onPausedChanged() {Qt.callLater(root.refillHomeRadio);}
    }
    VinylRecommendationService {
        id:recommendations
        source:session.source
        preferences:worldData.preferencesStore
        activityStore:session.profileActive ? session.activitySink : null
        historyStore:session.profileActive && typeof ProfileHistory!=="undefined" ? ProfileHistory : null
        keepHistory:!session.activityPreferences || session.activityPreferences.keepActivityHistory!==false
        homeCollections: {
            var boundProfileScope=recommendations.profileScope;
            var boundProfileGeneration=recommendations.profileGeneration;
            return recommendations.profileActive
                && boundProfileScope===session.profileScope
                && boundProfileGeneration===session.profileGeneration
                ? Object.assign({},personalData.homeCollections,{catalogueAlbums:worldData.libraryAlbums,catalogueSongs:personalData.availableSongs}) : ({});
        }
        suggestions:worldData.project(worldData.libraryAlbums,"artists")
            .concat((personalData.homeCollections && personalData.homeCollections.artists) || [])
            .concat(recommendations.selectedArtists || [])
        profileScope:session.profileScope
        profileGeneration:session.profileGeneration
        profileActive:session.profileActive && !session.shuttingDown
    }
    Connections {
        target:worldData
        function onHomeActionRequested(item,action){root.activateHomeItem(item,action);}
        function onSpinSongActionRequested(items,index,action){root.startSpinSongAction(items,index,action);}
        function onActiveTabChanged() {
            if(!root.canEnterVinyl && worldData.activeTab!=="home")root.resetUnavailableSession();
        }
        function onDiscoverContextChanged() {
            if (root.pendingDiscoverItem && !root.pendingDiscoverItem.fromHome)
                root.cancelDiscoverItem();
            if (root.pendingAlbumRoute && root.pendingAlbumRoute.page === "discover" && !root.pendingAlbumRoute.searchOpen)
                root.cancelAlbumOpen();
        }
    }
    VinylPersonalLibraryData {
        id:personalData;session:session
        query:worldData.browseStates.library.query;sortOrder:worldData.browseStates.library.sortOrder
        onAlbumRequested:id=>root.openAlbum(id)
        onArtistRequested:item=>root.activateItem(item)
        onSongRequested: value => {
            if (value.play) root.openSelectedSong(value.album,value.index,value.editionId);
            else root.showBrowseSong(value.album,value.index,value.editionId);
        }
        onImportFolderRequested: if(root.canEnterVinyl)audioFolderDialog.open()
    }
    Connections {
        target:session
        function onPlaylistAddRequested(rows){if(root.canEnterVinyl)personalData.openAddPicker(rows);}
        function onProfileActiveChanged(){if(!root.canEnterVinyl)Qt.callLater(root.resetUnavailableSession);}
        function onPendingImportCeremonyChanged() { Qt.callLater(root.importNextDownloadedAlbum); }
        function onProfileGenerationChanged() {
            root.pendingAlbumImports = [];
            session.unavailableCatalogueIds = ({});
            session.failedCatalogueOpenIds = ({});
            if (root.albumSourcesOpen) albumSources.item.hide();
            Qt.callLater(root.queuePendingAlbumImports);
        }
        function onShownEditionIdChanged() {
            if (root.albumSourcesOpen && session.shownEditionId !== root.albumSourcesEditionId)
                albumSources.item.hide();
        }
    }
    readonly property alias artistDetailData: artistData
    VinylLiveArtistData {id:artistData;session:session}
    VinylBrowseSongData {id:browseSong;session:session}
    FileDialog {
        id:audioDialog;objectName:"vinylOpenFilesDialog";title:"Open local music";fileMode:FileDialog.OpenFiles
        nameFilters:["Local music (*.vinyl.json *.flac *.mp3 *.m4a *.m4b *.aac *.ogg *.opus *.wav *.aiff *.aif *.wma *.ape *.alac)","All files (*)"]
        onAccepted: root.importLocalFiles(selectedFiles.map(function(file){return String(file)}))
        onRejected: root.parkFocus()
    }
    FolderDialog {
        id:audioFolderDialog;objectName:"vinylOpenFolderDialog";title:"Open a local music folder"
        onAccepted: root.importLocalFiles([String(selectedFolder)])
        onRejected: root.parkFocus()
    }
    VinylBackdrop {id:vinylBackdrop;anchors.fill:parent;visible:root.detailBackdrop || !root.browseBackdrop;source:root.openingAlbum ? "" : root.page==="song" ? song?.pageData.playingEdition.cover || "" : root.page==="album" ? session.shownEdition.cover : ""}
    TopBar {
        id:top;objectName:root.browsingShell ? "" : "vinylTopBar"
        visible: !root.browsingShell && !root.fullWindowDetail && !root.videoFullscreen && !root.searchOpen
        anchors {left:parent.left;right:parent.right;top:parent.top;margins:theme.margin}
        backdrop:root.chromeBackdrop;activeMedium:"Vinyl";lifecycleActive:root.lifecycleActive
        androidHost: Qt.platform.os === "android" || root.Window.window?.narrowPortrait === true
        onAccountClicked:(anchorRight,anchorBottom)=>root.accountClicked(anchorRight,anchorBottom)
        onDlnaClicked:(anchorRight,anchorBottom)=>root.dlnaClicked(anchorRight,anchorBottom)
        onHomeRequested:root.homeRequested()
        onMediumSelected:medium=>root.mediumSelected(medium)
        onSearchClicked:root.enterDiscoverSearch(true,false)
        onMinimizeClicked:root.minimizeClicked();onFullscreenClicked:root.fullscreenClicked();onPowerClicked:root.powerClicked()
    }
    // Keep the supplied view at the original browse layer. Derived QML children
    // otherwise stack after the player and intercept its pointer controls.
    Item { id: browseLayer; anchors.fill: parent }
    Binding { target: root.browseShell; property: "parent"; value: browseLayer; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "visible"; value: root.browsingShell && !root.searchOpen; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "lifecycleActive"; value: root.lifecycleActive && root.browsingShell && !root.searchOpen; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "medium"; value: root.medium; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "backdrop"; value: root.chromeBackdrop; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "topBarObjectName"; value: root.browsingShell ? "vinylTopBar" : ""; when: root.browseShell !== null }
    VinylScrollInsets {
        id: scrollInsets
        viewportHeight: root.height
        hostBottomInset: root.contentBottomInset
        dockBottomExtent: root.shellDockBottomExtent
        playerBar: bar
        browseShell: root.browseShell
    }
    Binding { target: root.browseShell; property: "topBarTrackersEnabled"; value: false; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "navigationEnabled"; value: root.canEnterVinyl; when: root.browseShell !== null }
    Binding { target: root.browseShell; property: "contentVisible"; value: root.worldVisible; when: root.browseShell !== null }
    Connections {
        target: root.browseShell
        function onAccountClicked(anchorRight, anchorBottom) { root.accountClicked(anchorRight, anchorBottom); }
        function onDlnaClicked(anchorRight, anchorBottom) { root.dlnaClicked(anchorRight, anchorBottom); }
        function onHomeRequested() { root.homeRequested(); }
        function onDockFocusRequested() { root.dockFocusRequested(); }
        function onMediumSelected(medium) { root.mediumSelected(medium); }
        function onSearchClicked() { root.enterDiscoverSearch(true, false); }
        function onMinimizeClicked() { root.minimizeClicked(); }
        function onFullscreenClicked() { root.fullscreenClicked(); }
        function onPowerClicked() { root.powerClicked(); }
    }
    Connections {
        target: root.world
        function onCurrentTabChanged() {
            if (!root.componentReady || !root.world) return;
            if (!root.canEnterVinyl && root.world.currentTab !== "home") { root.resetUnavailableSession(); return; }
            if (root.worldVisible) {
                root.cancelDiscoverItem();
                root.cancelAlbumOpen();
                root.page = root.world.currentTab;
                root.searchOpen = false;
                root.artistSearchOpen = false;
            }
        }
        function onListKeyChanged() {
            root.cancelDiscoverItem();
            root.cancelAlbumOpen();
        }
    }
    Loader {
        id:searchLayer
        anchors.fill:parent;z:30
        active:root.searchOpen
        visible:active && root.lifecycleActive && !root.openingAlbum
        sourceComponent: VinylSearchPage {
            session:root.session;worldData:root.worldData;backdrop:root.browseBackdrop
            artistPicker:root.artistSearchOpen;initialState:root.searchSnapshot
            onBackRequested:root.goBack()
            onItemRequested:item=>root.activateSearchItem(item)
            onMinimizeRequested:root.minimizeClicked()
            onFullscreenRequested:root.fullscreenClicked()
            onCloseRequested:root.powerClicked()
        }
    }
    Loader {
        id:feedbackLayer
        x:0;y:top.y+top.height+24;width:parent.width;height:Math.max(0,scrollInsets.viewportBottom-y)
        active:root.canEnterVinyl && root.page==="feedback" && !!root.feedbackRequest
        visible:active && !root.openingAlbum
        sourceComponent: VinylRecommendationPage {
            request:root.feedbackRequest;worldData:root.worldData;backdrop:root.chromeBackdrop
            contentEndPadding:scrollInsets.endPadding
            onBackRequested:root.goBack()
            onActionRequested:(ref,action,generation)=>root.applyRecommendationAction(ref,action,generation)
        }
    }
    // The runtime already fills Main's world loader, so the same page instances can
    // take over its canvas without moving the session, history, dock or player HUD.
    component DetailBar: TitlePageBar {
        objectName: visible ? "titlePageBar" : ""
        width: root.width
        height: root.shortLandscape ? 56 : 76
        z: 40
        inlineWindowControls: true
        visible: root.fullWindowDetail && !root.videoFullscreen && (!root.searchOpen || root.openingAlbum)
        backLabel: root.detailBackLabel
        world: "Vinyl"
        onBackRequested: root.goBack()
        onSearchRequested: {
            if (root.openingAlbum) root.goBack();
            root.enterDiscoverSearch(true, false);
        }
        onMinimizeRequested: root.minimizeClicked()
        onFullscreenRequested: root.fullscreenClicked()
        onQuitRequested: root.powerClicked()
    }
    BackAction {
        focusOnPointer: false
        id:albumBack;objectName:root.fullWindowDetails ? "" : "vinylAlbumBack";x:theme.margin;y:top.y+top.height+24;height:44;label:root.externalDetailReturnOnBack ? root.externalDetailLabel : qsTr("Back");visible:!root.fullWindowDetails && root.canEnterVinyl && !!album && root.detailView===album;onTriggered:root.goBack();Keys.onReturnPressed:root.goBack();Keys.onEnterPressed:root.goBack()}
    Loader {
        id: albumPage
        active: false
        sourceComponent: VinylAlbumPage {
            id: view
            property alias routeTitleBar: albumTitle
            x:0;y:root.fullWindowDetails ? 0 : albumBack.y+albumBack.height+8;width:root.width;height:Math.max(0,scrollInsets.viewportBottom-y)
            titleBarHeight: root.fullWindowDetails ? albumTitle.height : 0
            titleActionsHost: root.fullWindowDetails ? albumTitle.pageActionsHost : null
            contentEndPadding:scrollInsets.endPadding
            opening: root.openingAlbum
            enabled: !root.albumSourcesOpen
            tankorentEnabled: !!root.albumTorrentService
            downloadedAlbums: root.downloadedAlbums
            copies: root.shownCopies
            chosenCopyId: root.shownCopyId
            copyPlayer: root.playShownCopy
            copyHas: root.shownCopyHas
            onCopyChosen: copyId => root.chooseCopy(session.shownEditionId, copyId)
            vaultFileIdForTrack: root.vaultFileIdForTrack
            onVaultCopyRequested: fileId => {
                if (!root.vaultMusicRoute) return
                root.vaultMusicCopyRequested(root.vaultMusicRoute.groupKey, fileId)
                root.refreshVaultMusicCopies()
            }
            onTankorentRequested: invoker => root.openAlbumSources(invoker)
            visible:root.canEnterVinyl && root.detailView===view;pageData:session;backdrop:root.chromeBackdrop;artistNavigationEnabled:true;shuffleEnabled:true;saveEnabled:true;scrollbarVisible:false;songNavigationEnabled:true;queueActionsEnabled:true
            onSongRequested: index => {var record=session.shownEdition.sourceAlbum;var flat=index;for(var d=0;d<session.shownDisc;d++)flat+=session.shownEdition.discs[d].length;if(flat>=0)root.showBrowseSong(record,flat,session.shownEditionId);}
            DetailBar {
                id: albumTitle
                y: view.contentY
                backObjectName: root.fullWindowDetails ? "vinylAlbumBack" : ""
                solid: view.contentY > 40 || view.opening
            }
        }
    }
    Loader {
        id: artistPage
        active: false
        sourceComponent: VinylArtistPage {
            id: view
            property alias routeTitleBar: artistTitle
            x:0;y:root.fullWindowDetails ? 0 : top.y+top.height+24;width:root.width;height:Math.max(0,scrollInsets.viewportBottom-y)
            standalone: false
            shellOwnsBack: root.shellOwnsBack
            sharedTitleBar: root.fullWindowDetails ? artistTitle : null
            contentEndPadding:scrollInsets.endPadding
            visible:root.canEnterVinyl && root.detailView===view;artistData:root.artistDetailData;worldData:root.worldData;backdrop:root.chromeBackdrop
            onBackRequested:root.goBack();onArtistRequested:name=>root.showArtist(name)
            onAlbumRequested:record=>root.openAlbum(record.id)
            onSongRequested: value => root.openSelectedSong(value.album,value.index,value.editionId)
            onPlaySongRequested:value=>session.playSongs([value],false)
            onPlayVideoRequested: record => {
                root.cancelDiscoverItem();
                session.playArtistVideo(record,artistData.name,artistData.canonicalArtistId);
            }
            DetailBar {
                id: artistTitle
                y: view.contentY
                backObjectName: root.fullWindowDetails ? "vinylArtistHeaderBack" : ""
                backLabel: view.selectedCategory.length > 0 ? qsTr("Artist") : root.detailBackLabel
                solid: view.contentY > 40 || root.artistDetailData.loading
            }
        }
    }
    Loader {
        id: songPage
        active: false
        sourceComponent: VinylSongPage {
            id: view
            property alias routeTitleBar: songTitle
            x:0;y:root.fullWindowDetails || root.videoFullscreen ? 0 : top.y+top.height+24;width:root.width
            // Keep the reader above the tall song HUD even while another route compacts it.
            readonly property real playerInset: root.videoFullscreen ? 0 : root.playerBottomMargin + (root.portraitSongStage ? 0 : bar.songHeight + root.playerContentGap)
            portraitPlayerHeight: root.portraitSongStage ? bar.songHeight : 0
            height: root.fullWindowDetails ? root.height : Math.max(0, root.height - playerInset - y)
            contentBottomInset: root.fullWindowDetails ? playerInset : 0
            externalPlayerInset: root.fullWindowDetails ? 0 : playerInset
            titleBarHeight: root.fullWindowDetails && !root.videoFullscreen ? songTitle.height : 0
            titleActionsHost: titleBarHeight > 0 ? songTitle.pageActionsHost : null
            visible:root.canEnterVinyl && root.detailView===view;pageData:root.browsingSong && !browseSong.isCurrent ? browseSong : session;browseMode:root.browsingSong && !browseSong.isCurrent;artistNavigationEnabled:true
            directVideoLoading: root.universeClipActive && session.videoBusy && !session.loaded
            videoFullscreen: root.videoFullscreen
            videoControlsVisible: !root.videoFullscreen || root.videoHudVisible
            onVideoFullscreenRequested: root.toggleVideoFullscreen()
            onVideoInteraction: if(root.videoDisplayed)root.revealVideoHud()
            backLabel: root.detailBackLabel
            albumOpenFailed: {
                const key = albumRef.external ? albumRef.browseId : root.browsingSong ? browseSong.album.id : "";
                return session.failedCatalogueOpenIds[key] === true;
            }
            onBackRequested:root.goBack();onArtistRequested:name=>root.showRecordArtist(name,root.browsingSong ? browseSong.album : session.playingEdition.sourceAlbum || {})
            onPlayRequested:root.playBrowsedSong()
            onTvPlaybackFocusRequested: root.enterTvPlayback()
            onAlbumRequested:{if(!root.canEnterVinyl){root.resetUnavailableSession();return;}if(view.albumRef.external){if(view.albumRef.browseId.length)root.openAlbum(view.albumRef.browseId);return;}if(root.browsingSong)root.openAlbum(browseSong.album.id);else {root.pushRoute();session.showPlayingAlbum();root.page="album";root.parkFocus();}}
            DetailBar {
                id: songTitle
                backObjectName: view.titleBarHeight > 0 ? "vinylSongBack" : ""
            }
        }
    }
    Loader {
        id: mixPage
        active: false
        sourceComponent: VinylHomeMixPage {
            id: view
            property alias routeTitleBar: mixTitle
            x:0;y:root.fullWindowDetails ? 0 : top.y+top.height+24;width:root.width;height:Math.max(0,scrollInsets.viewportBottom-y)
            titleBarHeight: root.fullWindowDetails ? mixTitle.height : 0
            contentEndPadding:scrollInsets.endPadding
            visible:root.canEnterVinyl && root.detailView===view;session:root.session;backdrop:root.chromeBackdrop
            mixView:root.session.plainData(recommendations.homeMixView)
            onBackRequested:root.goBack()
            onPlayRequested:(index,shuffle)=>session.playHomeSongs(view.songs,index,shuffle,{})
            onQueueRequested:session.appendHomeSongs(view.songs,false)
            onSaveRequested:view.savedPlaylistId=personalData.createPlaylist(view.mixView.title,session.rowsForSongs(view.songs))
            onRetryRequested:recommendations.openHomeMix(String(view.mixView.id || "personal"))
            DetailBar {
                id: mixTitle
                y: view.contentY
                backObjectName: root.fullWindowDetails ? "vinylHomeMixBack" : ""
                solid: view.contentY > 40 || view.mixView.status === "loading"
            }
        }
    }
    BusyIndicator {
        objectName: "vinylLookupIndicator"
        x: root.footerLeft
        y: root.contentBottom - height
        width: 24; height: 24
        running: visible
        visible: (!!root.pendingSpinRequest && !root.pendingSpinRequest.background) || (!!root.pendingDiscoverItem && !root.hudPendingSong) || (!!root.pendingAlbumRoute && !!root.pendingAlbumRoute.homeAction
            && session.browsing && session.browseOperation === "album")
    }
    Row {
        z: root.searchOpen && session.browseError ? searchLayer.z + 1 : 0
        objectName:"vinylStatusRow";x:root.footerLeft;y:root.contentBottom+8;width:parent.width-x-theme.margin;spacing:12
        ProgressBar {
            id: importProgress
            objectName: "vinylImportProgress"
            visible: root.importing
            width: 100
            anchors.verticalCenter: cancelImport.verticalCenter
            indeterminate: session.importTotal <= 0
            // One fraction: separate to/value bindings clamp value against a stale `to`.
            value: session.importTotal > 0 ? Math.min(1, session.importProcessed / session.importTotal) : 0
        }
        VinylWorldButton {id:cancelImport;objectName:"vinylCancelImport";label:"Cancel import";symbol:"cancel";backdrop:root.chromeBackdrop;visible:root.importing;onTriggered:session.cancelImport()}
        VinylWorldButton {id:catalogueRetry;objectName:"vinylCatalogueRetry";label:"Retry catalogue";symbol:"retry";backdrop:root.chromeBackdrop;visible:root.page==="artist" && artistData.online && !artistData.loading && !!artistData.catalogueError;onTriggered:if(artistData.catalogueService)artistData.catalogueService.retryArtist()}
        VinylWorldButton {id:retry;objectName:"vinylRetryTrack";label:"Retry track";symbol:"retry";backdrop:root.chromeBackdrop;visible:session.error!=="";onTriggered:session.retry()}
        VinylWorldButton {id:radioRetry;objectName:"vinylRadioRetry";label:"Retry radio";symbol:"retry";backdrop:root.chromeBackdrop;visible:root.canEnterVinyl && recommendations.homeRadioActive && recommendations.homeRadioState==="error";onTriggered:{session.browseError="";recommendations.refillHomeRadio(root.queuedAudioIds());}}
    }
    Loader {
        id: albumSources
        anchors.fill: parent
        z: 60
        active: false
        sourceComponent: SourcesSheet {
            anchors.bottomMargin: 0
            showDownloadError: false
            backdrop: root.chromeBackdrop
            querySource: root.albumTorrentService
            stayOpenOnDownload: true
            rowDownloadState: row => root.albumRowDownload(row)
            onRowCancelRequested: row => {
                const hash = String(row.infoHash || "").toLowerCase();
                if (root.albumTorrentService) root.albumTorrentService.cancelDownload(hash, session.profileScope);
            }
            onRowDeleteRequested: row => {
                const album = root.downloadedAlbumFor(row);
                if (!album || !root.albumTorrentService) return;
                const result = root.albumTorrentService.deleteAlbum(album.id, session.profileScope, album.path, album.addedAt);
                if (result && result.success === false) downloadError = "refused";
                root.refreshDownloadedAlbums();
            }
            onRowOpenRequested: row => {
                const album = root.downloadedAlbumFor(row);
                if (!album) return;
                root.chooseCopy(root.albumSourcesEditionId, String(album.id));
                hide();
                root.playDownloadedAlbum(album);
            }
            onDownloadRequested: row => {
                const release = session.shownEdition;
                const named = Object.assign({}, row, {
                    albumEditionId: root.albumSourcesEditionId,
                    albumTitle: String(release.name || "").trim(),
                    albumArtist: String((release.artists || []).join(", ") || release.artist || "").trim()
                });
                // A refused start leaves the Sources sheet open on the same rows, with no sentence
                // (downloadError only keeps the sheet open; showDownloadError hides its text).
                const started = root.albumSourcesAllowed && root.albumSourcesEditionId === session.shownEditionId
                    && querySource.downloadAlbum(named, session.profileScope);
                if (!started) downloadError = "refused";
                else {
                    // Remember where this copy belongs so Downloads can reopen the catalogue page directly.
                    const hash = String(row.infoHash || "").toLowerCase();
                    if (/^[0-9a-f]{40}$/.test(hash)) root.linkCopy(hash, root.albumSourcesEditionId, release.browseId);
                    root.chooseCopy(root.albumSourcesEditionId, hash);
                }
                // Success says nothing: the sheet stays on its rows, the picked row shows its progress
                // with Cancel, and the dock pops with the gold Downloads chip (win.totalActiveDownloads).
            }
        }
    }
    Connections {
        target: root.albumTorrentService
        function onAlbumReady(profileScope, paths) {
            if (!root.canEnterVinyl || profileScope !== session.profileScope) return;
            root.pendingAlbumImports = root.pendingAlbumImports.concat([Array.from(paths)]);
            root.importNextDownloadedAlbum();
        }
        function onDownloadedChanged() {
            root.refreshDownloadedAlbums();
            if (albumSources.item) albumSources.item.rowDownloadRevision++;
        }
        function onChanged() { if (albumSources.item) albumSources.item.rowDownloadRevision++; }
        ignoreUnknownSignals: true
        // A failed album download is shown where it lives: its failed row on the Downloads page.
    }
    VinylPlaylistPicker {id:playlistPicker;libraryData:personalData;backdrop:root.chromeBackdrop}
    Connections {target:session;function onProfileGenerationChanged(){playlistPicker.close();}}
    VinylQueuePanel {id:queuePanel;pageData:session;actionData:root.page==="song" && song ? song.pageData : session;backdrop:root.chromeBackdrop;onSongRequested:root.showSong()}
    VinylPlayerBar {
        id: bar
        onTvExitRequested: root.leaveTvPlayback()
        parent: root.hudAtShell ? root.shellHudHost : root
        x: root.portraitSongBar ? song.sideInset : root.footerLeft
        y: root.portraitSongStage ? song.y + song.portraitPlayerTop
            : parent.height - height - root.playerBottomMargin
              - (page === "song" && root.song ? root.song.playerScrollOffset : 0)
              - (root.playerAboveDock ? Math.max(root.shellDockBottomExtent, root.contentBottomInset) : 0)
        width: Math.max(0, parent.width - x - (root.portraitSongBar ? song.sideInset : root.footerMargin))
        portraitLayout: root.portraitSongBar
        identityInStage: root.portraitSongStage
        readonly property int transitionDuration: 140
        property real dockProgress: root.hudOpen ? 0 : 1
        property point dockTarget: Qt.point(0, 0)
        // Snapshot the current icon center once per transition instead of tying
        // the scroll inset or hit geometry to every animation frame.
        function snapshotDockTarget() {
            if (!parent) return;
            const button = root.shellHudButton;
            dockTarget = button && button.visible
                ? parent.mapFromItem(button, button.width / 2, button.height / 2)
                : Qt.point(Math.max(0, x - 12), parent.height - root.playerBottomMargin);
        }
        function applyKeyboardFocus() {
            if (!enabled || !root.hudKeyboardFocusRequested) return;
            root.hudKeyboardFocusRequested = false;
            focusPlayback();
        }
        onParentChanged: snapshotDockTarget()
        onEnabledChanged: applyKeyboardFocus()
        Connections {
            target: root
            function onHudOpenChanged() { bar.snapshotDockTarget(); }
        }
        Behavior on dockProgress {
            enabled: bar.slim && root.hudHasMedia && (root.lifecycleActive || root.hudAtShell)
            NumberAnimation { duration: bar.transitionDuration; easing.type: Easing.OutCubic }
        }
        transform: Scale {
            origin.x: bar.dockTarget.x - bar.x
            origin.y: bar.dockTarget.y - bar.y
            xScale: bar.slim ? 1 - bar.dockProgress * (1 - Math.min(1, 46 / Math.max(1, bar.width))) : 1
            yScale: xScale
        }
        visible: root.canEnterVinyl && !session.ephemeralTrailer && (!slim || (root.hudAtShell ? root.hudHasLoadedMedia : root.hudHasMedia))
            && opacity > 0.01
        opacity: slim ? 1 - dockProgress : root.videoFullscreen && root.videoDisplayed && !root.videoHudVisible ? 0 : 1
        enabled: visible && (!slim || root.hudOpen)
        Behavior on opacity {
            enabled: !bar.slim
            NumberAnimation { duration: bar.transitionDuration }
        }
        pageData: session
        backdrop: root.hudAtShell ? root.backdrop : root.chromeBackdrop
        page: !root.hudAtShell && root.page === "song" ? "song" : "album"
        shellControls: root.hudAtShell
        pendingSong: root.hudAtShell ? null : root.hudPendingSong
        videoFullscreen: !root.hudAtShell && root.videoFullscreen
        shellOwnsBack: root.shellOwnsBack && !root.hudAtShell
        onMinimiseRequested: viaPointer => root.minimiseHud(viaPointer)
        onVideoRequested: {root.requestHudVideo();}
        onVideoFullscreenRequested: root.toggleVideoFullscreen()
        HoverHandler {
            id: videoHudHover
            onHoveredChanged: if(hovered && root.videoDisplayed)root.revealVideoHud()
        }
        songPageData:root.page==="song" && song ? song.pageData : session
        showSongPlay:root.page==="song" && root.browsingSong && !browseSong.isCurrent
        onSelectedSongPlayRequested:root.playBrowsedSong()
        onSongRequested: {
            if (root.hudAtShell) root.shellHudSongRequested();
            else root.showSong();
        }
    }
    Component.onCompleted:{root.readCopySettings();root.loadRouteDetail();root.componentReady=true;root.refreshDownloadedAlbums();Qt.callLater(root.queuePendingAlbumImports);session.refreshLibrary();if(root.canEnterVinyl)root.focusLibrary();else root.resetUnavailableSession();}
}
