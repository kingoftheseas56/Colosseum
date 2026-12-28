import QtQuick
import Colosseum.Player
import Colosseum.Activity
import Colosseum.Vinyl 1.0
import "VinylLibraryProjection.js" as LibraryProjection

// UI adapter over the existing mpv and profile Progress/Collection owners.
// Fixture presentation data never enters this path.
Item {
    id: root
    objectName: "vinylLiveSession"
    property bool deferInitialRestore: false
    signal playbackDiscontinuity(real seconds)
    signal resolverInstallationRequired()
    property var emptyEdition: ({id:"", name:"", title:"", artist:"", artists:[], artistIds:[], year:"", cover:"", about:"", discs:[[]], credits:[]})
    property var shownEdition: emptyEdition
    readonly property var activeQueueRow: queueIndex>=0 && queueIndex<queue.length ? queue[queueIndex] : null
    // A Universe overlay borrows the video player, not Vinyl listening state.
    readonly property bool ephemeralTrailer: !!activeQueueRow && activeQueueRow.ephemeralTrailer === true
    readonly property bool musicPlaying: !ephemeralTrailer && !paused && sourceState === "playing"
    readonly property var playingEdition: activeQueueRow ? activeQueueRow.edition : emptyEdition
    readonly property string shownEditionId: shownEdition.id
    readonly property string shownAlbumId: shownEdition.albumId || shownEdition.id
    readonly property string playingEditionId: playingEdition.id
    readonly property var editions: {
        if(!shownEdition.sourceAlbum) return [];
        var result=normalizeEditions(shownEdition.sourceAlbum);
        (shownEdition.sourceAlbum.providerEditions || []).forEach(function(e){if(e.browseId!==shownEdition.browseId)result.push({id:e.browseId,browseId:e.browseId,title:e.title});});
        return result;
    }
    property int shownDisc: 0
    readonly property int playingDisc: activeQueueRow ? activeQueueRow.discIndex : 0
    readonly property int playingIndex: activeQueueRow ? activeQueueRow.trackIndex : -1
    readonly property var tracks: shownEdition.discs[shownDisc] || []
    readonly property var playingTrack: (playingEdition.discs[playingDisc] || [])[playingIndex] || ({title:"", seconds:0})
    // The album under the playing song. Catalogue rows are often filed under a
    // single or have no album, so YouTube Music's own answer for the recording
    // replaces a single-like name once it arrives; playback never waits for it.
    property var songAlbums: ({})
    property int songAlbumRevision: 0
    property int songAlbumRequest: -1
    property string songAlbumVideo: ""
    readonly property var playingAlbum: { songAlbumRevision; return albumFor(playingEdition, playingTrack); }
    function albumTitleKey(text) {
        return String(text || "").toLowerCase().replace(/[(\[][^)\]]*[)\]]/g," ")
            .replace(/\s+(?:feat|ft|featuring)\.?\s+.*$/,"").replace(/\s+-\s+.*$/,"").replace(/[^a-z0-9]+/g," ").trim();
    }
    function albumNeedsLookup(edition, track) {
        if(!edition || !track || edition.origin!=="youtube-music" || !/^[A-Za-z0-9_-]{11}$/.test(String(track.videoId || ""))) return false;
        if(edition.sourceAlbum && edition.sourceAlbum.legacyDownloadedRecording) return false;
        var type=String(edition.sourceAlbum && edition.sourceAlbum.type || "");
        return type==="Song" || type==="Playlist" || type==="Single" || type==="EP"
            || albumTitleKey(edition.name)===albumTitleKey(track.title);
    }
    function albumFor(edition, track) {
        var own={name:String(edition && edition.name || ""),browseId:String(edition && edition.browseId || ""),external:false};
        if(!albumNeedsLookup(edition,track)) return own;
        var found=songAlbums[track.videoId];
        if(found && found.name) return {name:found.name,browseId:found.browseId || "",external:true};
        var type=String(edition.sourceAlbum && edition.sourceAlbum.type || "");
        if(type==="Song" || type==="Playlist")
            return {name:String(track.albumName || ""),browseId:String(track.albumBrowseId || ""),external:true};
        return own;
    }
    function requestPlayingAlbum() {
        var track=playingTrack, video=String(track && track.videoId || "");
        if(shuttingDown || !profileActive || !source || typeof source.request!=="function" || !albumNeedsLookup(playingEdition,track)) return;
        if(songAlbums[video] !== undefined) {applyAlbumCorrection(video);return;}
        if(songAlbumRequest>=0 && songAlbumVideo===video) return;
        songAlbumVideo=video;
        songAlbumRequest=source.request("song-album","songAlbum",video);
    }
    function applyAlbumCorrection(video) {
        var found=songAlbums[video];
        if(found && found.name && typeof backend.setAlbumCorrection==="function") backend.setAlbumCorrection(video,found.name);
    }
    function acceptSongAlbum(id, data, failure) {
        if(id<0 || id!==songAlbumRequest) return;
        songAlbumRequest=-1;
        if(failure || !data || data.videoId!==songAlbumVideo) return;
        var next=Object.assign({},songAlbums);
        var album=data.album;
        next[data.videoId]=album && typeof album.name==="string" && album.name.length ? {name:album.name,browseId:String(album.browseId || "")} : {};
        songAlbums=next;songAlbumRevision++;applyAlbumCorrection(data.videoId);
    }
    readonly property var queue: {
        const batch=backend.queueProjection;
        const editions=Array.from(batch.editionTable);
        return batch.rows.map(row=>{
            const full=Object.assign({},row,{edition:editions[row.editionKey]});
            delete full.editionKey;
            return full;
        });
    }
    readonly property int queueIndex: backend.activeIndex
    readonly property bool canPrevious: queueIndex>0 || (queueIndex>=0 && repeatMode==="all")
    readonly property bool canNext: (queueIndex>=0 && queueIndex+1<queue.length) || (queueIndex>=0 && repeatMode==="all")
    property int queueSerial: 0
    readonly property bool shuffleEnabled: backend.shuffled
    readonly property string repeatMode: backend.repeatMode
    property var unshuffledIds: []
    property int queueRequest: -1
    property var pendingCataloguePlay: null
    property string queueAlbumId: ""
    property bool queueInsertNext: false
    property var pendingEnqueues: []
    readonly property var player: backend.player
    readonly property bool loaded: backend.loaded
    readonly property real resumeSeconds: backend.position
    readonly property bool seekPending: backend.seekPending
    readonly property real position: backend.position
    readonly property real measuredDuration: backend.duration
    readonly property real duration: backend.duration
    property alias paused: backend.paused
    property alias volume: backend.volume       // 0..100 linear, like the other house players
    property alias mute: backend.mute
    readonly property string sourceState: backend.sourceState
    function tracePlaybackPhase(phase) {
        if(typeof CatalogueTraceEnabled==="undefined" || !CatalogueTraceEnabled)return;
        var track=String(root.playingTrack && root.playingTrack.id || "");
        if(!/^[a-zA-Z0-9:_-]{1,200}$/.test(track))track="unavailable";
        console.info("[vinyl-opening] phase="+phase+" track="+track+" sourceState="+root.sourceState
            +" loaded="+root.loaded+" paused="+root.paused+" atMs="+Date.now());
    }
    onSourceStateChanged: root.tracePlaybackPhase("source-state")
    onPlayingTrackChanged: {
        root.tracePlaybackPhase("active-song");
        // Native queue/state notifications settle before capturing the new occurrence.
        Qt.callLater(root.snapshot);
        Qt.callLater(root.requestPlayingAlbum);
    }
    readonly property real lastPlaybackAtMs: Number(backend.lastPlaybackAtMs)||0
    readonly property var radioContext: plainData(backend.radioContext) || ({})
    signal manualPlaybackStarted()
    function setRadioContext(context) { backend.radioContext=context || {};snapshot(); }
    readonly property string qualityLabel: playingEdition.origin==="youtube-music"
        ? (sourceState==="resolving" ? "Resolving audio…" : backend.qualityLabel==="Local audio" ? "Audio source" : backend.qualityLabel)
        : backend.qualityLabel
    readonly property string error: backend.error
    // Vinyl never shows a text notice: a skipped track, a video that would not play and a failed
    // download all show as state on the thing that changed (an unavailable row, the video control
    // back in its audio state, the Download button).
    // Diagnostic only: nothing in Vinyl renders browseError as a sentence.
    property string browseError: ""
    // Catalogue picks whose every resolver tier came back empty. Their cards show the existing
    // (non-gold) unavailable state; it lasts for the profile session.
    property var unavailableCatalogueIds: ({})
    property var failedCatalogueOpenIds: ({})

    function markCatalogueOpenFailed(id, failed) {
        const key = String(id || "");
        if (!key || (failedCatalogueOpenIds[key] === true) === failed) return;
        const next = Object.assign({}, failedCatalogueOpenIds);
        if (failed) next[key] = true;
        else delete next[key];
        failedCatalogueOpenIds = next;
    }
    function markCatalogueUnavailable(id) {
        const key=String(id || "");
        if(!key || unavailableCatalogueIds[key]===true) return;
        const next=Object.assign({},unavailableCatalogueIds);
        next[key]=true;
        unavailableCatalogueIds=next;
    }
    property bool browsing: false
    property var results: []
    readonly property bool pagedSearchSupported: !!source && source.cataloguePageVersion === 1
    property string searchQuery: ""
    property bool searchComplete: false
    property int searchGeneration: 0
    property string searchRevision: ""
    property int searchOffset: 0
    property var searchBuffer: []
    property int browseRequest: -1
    property string browseOperation: ""
    property string browseValue: ""
    property int playRequest: -1
    property var source: typeof VinylCatalogueSource !== "undefined" ? VinylCatalogueSource : (typeof VinylLocalSource !== "undefined" ? VinylLocalSource : null)
    property var contentProvider: typeof VinylProvider !== "undefined" ? VinylProvider : null
    property var onlineArtists: []
    property var onlineAlbums: []
    property bool searchingOnline: false
    property string catalogueNotice: ""
    readonly property var catalogueKinds: ["albums","artists","songs","playlists"]
    property string catalogueQuery: ""
    property var cataloguePages: ({})
    property var catalogueRequests: ({})
    property var catalogueOwner: null
    property int playlistPageRequest: -1
    property string playlistPageError: ""
    property var playlistPageCursor: ({})
    readonly property bool playlistPageLoading: playlistPageRequest>=0
    readonly property bool playlistHasMore: !!shownEdition.sourceAlbum && Object.keys(shownEdition.sourceAlbum.nextCursor || {}).length>0
    function cancelCatalogueRequests() {
        var owner=catalogueOwner;catalogueRequests={};catalogueOwner=null;
        if(owner)(catalogueKinds || []).forEach(kind=>owner.cancel("search-"+kind));
    }
    function clearCatalogue() {cancelCatalogueRequests();cataloguePages={};catalogueQuery="";}
    function captureCatalogue() {return plainData({query:catalogueQuery,pages:cataloguePages});}
    function restoreCatalogue(state) {
        cancelCatalogueRequests();catalogueQuery=state && state.query || "";
        cataloguePages=plainData(state && state.pages || {});syncCatalogueAliases();
    }
    function syncCatalogueAliases() {
        onlineAlbums=(cataloguePages.albums || {}).records || [];
        onlineArtists=((cataloguePages.artists || {}).items || []).map(item=>({id:item.id,name:item.title,cover:item.cover,origin:"youtube-music"}));
    }
    function requestCataloguePage(kind,more) {
        if(!profileActive || shuttingDown || !source || catalogueKinds.indexOf(kind)<0 || !catalogueQuery || catalogueRequests[kind])return;
        var page=cataloguePages[kind] || {},cursor=more ? page.nextCursor || {} : {};
        if(more && !Object.keys(cursor).length)return;
        var pages=Object.assign({},cataloguePages);pages[kind]=Object.assign({},page,{error:""});cataloguePages=pages;
        catalogueOwner=source;
        var id=source.request("search-"+kind,"cataloguePage",catalogueQuery,{kind:kind,cursor:cursor});
        if(id<0){pages=Object.assign({},cataloguePages);pages[kind]=Object.assign({},page,{error:"Catalogue search is unavailable. Retry."});cataloguePages=pages;return;}
        var requests=Object.assign({},catalogueRequests);requests[kind]={id:id,cursor:cursor};catalogueRequests=requests;
        browseOperation="catalogueSearch";browsing=true;
    }
    function acceptCataloguePage(lane,id,data,failure) {
        var kind=lane.slice(7),pending=catalogueRequests[kind];
        if(!pending || pending.id!==id)return;
        var requests=Object.assign({},catalogueRequests);delete requests[kind];catalogueRequests=requests;
        if(browseOperation==="catalogueSearch")browsing=Object.keys(requests).length>0;
        var prior=cataloguePages[kind] || {},offset=pending.cursor.offset || 0;
        if(!failure && (!data || data.version!==1 || data.query!==catalogueQuery || data.kind!==kind || data.source!=="youtube-music"
            || !Array.isArray(data.items) || !Array.isArray(data.records) || data.items.length>200 || data.records.length>200
            || data.offset!==offset || !Number.isInteger(data.nextOffset) || data.nextOffset<offset || data.nextOffset>10000
            || typeof data.complete!=="boolean" || !data.nextCursor || typeof data.nextCursor!=="object" || Array.isArray(data.nextCursor)
            || (data.complete!==!Object.keys(data.nextCursor).length)
            || (Object.keys(data.nextCursor).length && (data.nextCursor.token===pending.cursor.token || data.complete!==false || data.nextCursor.offset!==data.nextOffset))))
            failure="The catalogue page is invalid. Retry the search.";
        var pages=Object.assign({},cataloguePages);
        if(failure)pages[kind]=Object.assign({},prior,{error:failure});
        else {
            var seen=new Set(),items=[],records=[],known=new Set();
            (offset ? (prior.items || []).concat(data.items) : data.items).forEach(item=>{if(item && typeof item.id==="string" && !seen.has(item.id)){seen.add(item.id);items.push(item);}});
            (offset ? (prior.records || []).concat(data.records) : data.records).forEach(record=>{if(record && typeof record.id==="string" && !known.has(record.id)){known.add(record.id);records.push(record);}});
            pages[kind]=Object.assign({},data,{items:items,records:records,error:"",cached:!!data._cached});
        }
        cataloguePages=pages;syncCatalogueAliases();catalogueNotice="";
    }
    function cancelPlaylistPage() {playlistPageRequest=-1;playlistPageCursor={};if(source)source.cancel("playlist-page");}
    function loadMorePlaylist() {
        if(!profileActive || shuttingDown || !source || playlistPageLoading || !playlistHasMore)return;
        var album=shownEdition.sourceAlbum;playlistPageError="";playlistPageCursor=plainData(album.nextCursor);
        playlistPageRequest=source.request("playlist-page","playlistPage",album.playlistId,{cursor:playlistPageCursor});
        if(playlistPageRequest<0)playlistPageError="The playlist page could not be loaded. Retry.";
    }
    function acceptPlaylistPage(id,data,failure) {
        if(id!==playlistPageRequest)return;
        playlistPageRequest=-1;var album=shownEdition.sourceAlbum,offset=(album.tracks || []).length;
        if(!failure && (!data || data.id!==album.id || data.offset!==offset || !Array.isArray(data.tracks)
            || data.tracks.length>200 || data.nextOffset!==offset+data.tracks.length || data.nextOffset>10000 || !validAlbum(data)
            || typeof data.complete!=="boolean" || !data.nextCursor || typeof data.nextCursor!=="object" || Array.isArray(data.nextCursor)
            || (data.complete!==!Object.keys(data.nextCursor).length)
            || (Object.keys(data.nextCursor).length && (data.nextCursor.token===playlistPageCursor.token || data.nextCursor.offset!==data.nextOffset))))
            failure="The playlist changed or its page is invalid. Open it again.";
        if(failure){playlistPageError=failure;return;}
        var merged=Object.assign({},album,{tracks:album.tracks.concat(data.tracks),nextCursor:data.nextCursor,complete:data.complete,totalTracks:data.totalTracks,omittedTracks:data.omittedTracks || 0});
        shownEdition=normalize(merged);refreshSource();playlistPageError="";
    }
    readonly property var discoveryKeys: ["new-releases","trending","artists","charts"]
    property var discoverySections: ({})
    property var discoveryRequests: ({})
    property var discoveryOwner: null
    property bool discoveryStarted: false
    property real discoveryRequestedAt: 0
    readonly property bool discoveryLoading: Object.keys(discoveryRequests).length>0
    function cancelDiscovery() {
        var owner=discoveryOwner;
        discoveryRequests={};discoveryOwner=null;
        if(owner)discoveryKeys.forEach(key=>owner.cancel("discover-"+key));
    }
    function clearDiscovery() {cancelDiscovery();discoverySections={};discoveryStarted=false;discoveryRequestedAt=0;}
    function requestDiscovery(refresh) {
        if(shuttingDown || !profileActive || !source || (discoveryStarted && !refresh && Date.now()-discoveryRequestedAt<900000))return;
        if(source.discoveryVersion!==1)return;
        cancelDiscovery();discoveryOwner=source;discoveryStarted=true;discoveryRequestedAt=Date.now();
        discoveryKeys.forEach(function(key){
            var sections=Object.assign({},discoverySections),prior=sections[key] || {};
            sections[key]=Object.assign({},prior,{error:""});discoverySections=sections;
            var request=source.request("discover-"+key,"discover",key,{refresh:!!refresh});
            if(request>=0){var requests=Object.assign({},discoveryRequests);requests[key]=request;discoveryRequests=requests;}
            else {sections=Object.assign({},discoverySections);sections[key]=Object.assign({},prior,{error:"Music discovery is unavailable. Retry the catalogue."});discoverySections=sections;}
        });
    }
    function acceptDiscovery(lane,id,data,failure) {
        var key=lane.slice(9);
        if(discoveryKeys.indexOf(key)<0 || discoveryRequests[key]!==id)return;
        var requests=Object.assign({},discoveryRequests);delete requests[key];discoveryRequests=requests;
        var sections=Object.assign({},discoverySections),prior=sections[key] || {};
        if(!failure && (!data || data.version!==1 || data.key!==key || data.source!=="youtube-music"
            || !Array.isArray(data.items) || !Array.isArray(data.records) || data.items.length>40 || data.records.length>40))
            failure="The discovery shelf is invalid. Retry the catalogue.";
        sections[key]=failure ? Object.assign({},prior,{error:failure})
            : Object.assign({},data,{error:data._cacheError || "",cached:!!data._cached});
        discoverySections=sections;
    }
    function searchCatalogue(query,kind,refresh) {
        if(shuttingDown || !profileActive || !source) return;
        if(source.catalogueSearchVersion===1) {
            query=String(query || "").trim();kind=kind || "albums";
            if(!query){cancelBrowse();clearCatalogue();return;}
            if(query!==catalogueQuery || refresh) {
                cancelBrowse();catalogueQuery=query;cataloguePages={};syncCatalogueAliases();browseError="";searchingOnline=true;
                catalogueKinds.forEach(k=>requestCataloguePage(k,false));
            }else if(!cataloguePages[kind] || cataloguePages[kind].error)requestCataloguePage(kind,false);
            return;
        }
        cancelBrowse();browseError="";searchingOnline=true;browsing=true;browseOperation="catalogueSearch";
        browseRequest=source.request("browse","catalogueSearch",String(query || "").trim());
        if(browseRequest<0) {browsing=false;browseError="Catalogue search is unavailable.";}
    }
    property var collectionStore: typeof Collection !== "undefined" ? Collection : null
    property var progressStore: typeof Progress !== "undefined" ? Progress : null
    property var activitySink: typeof ProfileActivity !== "undefined" ? ProfileActivity : null
    property var activityPreferences: typeof ProfilePreferences !== "undefined" ? ProfilePreferences : null
    property string personalError: ""
    readonly property bool personalEnabled: profileActive && !shuttingDown && !!collectionStore && collectionStore.healthy!==false
    readonly property var personalRecords: {
        var revision=collectionStore ? collectionStore.revision : 0;
        var generation=profileGeneration;
        var scope=backend.profileScope;
        var owner=backend.collectionStore;
        if(!profileActive || shuttingDown)return {songs:[],playlists:[]};
        return typeof backend.personalRecords==="function" ? plainData(backend.personalRecords()) : {songs:[],playlists:[]};
    }
    readonly property var playingPersonalRow: activeQueueRow || ({})
    readonly property bool songIsSaved: songSaved(playingPersonalRow)
    signal playlistAddRequested(var rows)
    function personalCommand(operation,args) {
        var result=personalEnabled && typeof backend.mutatePersonal==="function"
            ? plainData(backend.mutatePersonal(operation,args || {})) : {ok:false,error:"Your music library is unavailable."};
        personalError=result.ok ? "" : result.error || "The music library could not be updated.";
        if(result.ok) refreshLibrary();
        return result;
    }
    function songSaved(row) {
        var revision=collectionStore ? collectionStore.revision : 0;
        var id=typeof backend.personalSongId==="function" ? backend.personalSongId(row || {}) : "";
        return !!id && !!collectionStore && collectionStore.has("Vinyl",id);
    }
    function toggleSongSaved(row) {return personalCommand("saveSong",{row:row,saved:!songSaved(row)}).ok;}
    function togglePlayingSongSaved() {return toggleSongSaved(playingPersonalRow);}
    function addPlayingSongToPlaylist() {addRowsToPlaylist([playingPersonalRow]);}
    function addRowsToPlaylist(rows, allowUnavailable) {
        if (!personalEnabled || !rows || !rows.length) return;
        const available = rows.filter(row => personalRowAvailable(row));
        if (!available.length || (!allowUnavailable && available.length !== rows.length)) {
            personalError = qsTr("The selected songs are unavailable.");
            return;
        }
        personalError = available.length === rows.length ? "" : qsTr("Unavailable tracks were left out of the playlist selection.");
        playlistAddRequested(available);
    }
    function shownTrackRow(index) {return index>=0 && index<tracks.length ? rowFor(shownEdition,shownDisc,index) : null;}
    function shownAlbumRows() {return editionRows(shownEdition);}
    function personalRowAvailable(row) {return !!row && typeof backend.personalRowAvailable==="function" && backend.personalRowAvailable(row);}
    function playPersonalRows(rows,shuffleOrder,index) {
        if(!personalEnabled || !rows || !rows.length)return false;
        manualPlaybackStarted();
        snapshot();cancelQueueRequest();refreshSource();
        var ok=backend.replaceRows(rowsForBackend(rows),index===undefined ? 0 : index,!!shuffleOrder);snapshot();return ok;
    }
    function createPlaylistFromSongs(title,songs,artistId) {
        var rows=[];
        songs.forEach(function(song){
            var album=albumData(song.album);
            if(!validAlbum(album))return;
            var edition=normalizeEditions(album).find(function(e){return e.id===song.editionId;}) || normalize(album);
            var flat=editionRows(edition),row=Number.isInteger(song.index) ? flat[song.index] : null;
            if(row && song.track && row.trackId===song.track.id)rows.push(row);
        });
        if(rows.length!==songs.length){personalError="Some tracks are unavailable. Open their release and try again.";return "";}
        var result=personalCommand("createPlaylist",{name:title,rows:rows,artistId:artistId || ""});return result.ok ? result.id : "";
    }
    VinylBackendSession {
        id: backend
        objectName: "vinylBackendSession"
        // The next song is fetched from a torrent while this one plays; if it is not ready, YouTube plays it.
        nextPreparationEnabled: true
        nextFromTorrents: true
        source: root.source
        surface: root
        videoSurface: root.videoSurface
        collectionStore: root.collectionStore
        preferences: root.activityPreferences
        profileScope: typeof VinylProfileScope !== "undefined" ? VinylProfileScope : "local-test"
        onPlaybackRequested: root.playbackRequested()
        onResolverInstallationRequired: root.resolverInstallationRequired()
        onPlaybackEnding: natural => root.activityEnd(natural)
        onDiscontinuity: seconds => {
            root.activityDiscontinuity(seconds);
            root.playbackDiscontinuity(seconds);
        }
    }
    onLoadedChanged: { root.tracePlaybackPhase("loaded");if(loaded) activityBegin(); }
    readonly property bool activityEnabled: profileActive && !shuttingDown && activitySink!==null
        && (!activityPreferences || activityPreferences.keepActivityHistory!==false)
    property bool activityActive: false
    property string activitySessionId: ""
    property var activityMusicIdentity: ({})
    property string activityMusicOrigin: "manual"
    property var activityRecorder: activityTracker
    ActivityPlaybackTracker {
        id: activityTracker
        objectName: "vinylActivityTracker"
        sink: root.activityEnabled ? root.activitySink : null
    }
    function activityBegin() {
        if(ephemeralTrailer || activityActive || !activityEnabled || !loaded || !player || playingIndex<0) return;
        try {
            if(!activitySink.newSessionId) return;
            var row=queue[queueIndex];if(!row) return;
            activitySessionId=activitySink.newSessionId();
            activityMusicIdentity=backend.listeningIdentity();activityMusicOrigin=backend.listeningOrigin;
            var album=playingEdition.sourceAlbum || {}, track=playingTrack;
            var rawEdition=albumEdition(album,playingEdition.id);
            var rawTrack=rawEdition && (rawEdition.tracks || []).find(t=>t.id===row.trackId) || {};
            // This compact, local-only payload travels with the qualified delta,
            // not with a click or a song that merely started loading.
            var videoIdPattern=/^[A-Za-z0-9_-]{11}$/;
            var localPath=String(track.localPath || ""), browseId=String(album.browseId || ""), cover=String(playingEdition.cover || "");
            var musicTrack={origin:playingEdition.origin === "youtube-music" ? "youtube-music" : "local",
                artist:String(track.artist || (track.artists || []).join(" · ")).slice(0,1024),
                browseId:browseId.length<=512 ? browseId : "",
                videoId:videoIdPattern.test(track.videoId || "") ? track.videoId : "",
                audioVideoId:videoIdPattern.test(rawTrack.audioVideoId || "") ? rawTrack.audioVideoId : "",
                localPath:localPath.length<=4096 ? localPath : "", seconds:Math.max(0,Number(track.seconds) || 0)};
            activityRecorder.begin({world:"vinyl",kind:"music",titleKey:row.albumId,
                itemKey:JSON.stringify([row.albumId,row.editionId,row.discIndex,row.trackIndex,row.trackId]),
                title:track.title,itemLabel:playingEdition.name,cover:cover.length<=4096 ? cover : "",
                musicTrack:musicTrack,syncable:false,source:"vinyl_session"},activitySessionId);
            backend.beginListeningFacts();activityActive=true;activityDiscontinuity(position);
            recordMusicAction("start");
            activityRecorder.playbackStateChanged(!paused,Math.round(position*1000),Math.round(duration*1000));
        } catch(failure) {console.warn("Vinyl Activity begin",failure);activityActive=false;}
    }
    function activitySample(consuming) {
        if(ephemeralTrailer || !profileActive || shuttingDown || !player || !loaded) return;
        var advancing=!seekPending && sourceState==="playing" && (consuming===undefined ? !paused : consuming);
        try {
            var qualified=backend.qualifyListeningSample(advancing);
            if(!activityActive || !activityEnabled)return;
            activityRecorder.sample(Math.round(position*1000),Math.round(duration*1000),1000,qualified);
        } catch(failure) {console.warn("Vinyl Activity sample",failure);}
    }
    function activityDiscontinuity(seconds) {
        if(!activityActive) return;
        try {activityRecorder.discontinuity(Math.round(seconds*1000),Math.round(duration*1000),1000);} catch(failure) {}
    }
    function activityEnd(natural) {
        if(!activityActive) return;
        activitySample();
        try {
            if(natural) activityRecorder.naturalEof(Math.round(position*1000),Math.round(duration*1000));
            activityRecorder.endSession(Math.round(position*1000),Math.round(duration*1000));
        } catch(failure) {}
        recordMusicAction(natural ? "natural-eof" : backend.playbackEndingReason || "stop");
        backend.endListeningFacts(natural);
        activityActive=false;
    }
    function recordMusicAction(action) {
        if(!activityEnabled || !activityActive || !activitySessionId || !activitySink
            || typeof activitySink.recordMusicAction!=="function" || !activityMusicIdentity.entityRef)return;
        var row=queue[queueIndex];if(!row)return;
        var fact=Object.assign({},activityMusicIdentity,{sessionId:activitySessionId,world:"vinyl",kind:"music",
            titleKey:row.albumId,itemKey:JSON.stringify([row.albumId,row.editionId,row.discIndex,row.trackIndex,row.trackId]),
            title:playingTrack.title,itemLabel:playingEdition.name,cover:"",syncable:false,source:"vinyl_session",
            utcOffsetMinutes:-new Date().getTimezoneOffset(),atMs:Date.now(),action:action,origin:activityMusicOrigin,
            positionMs:Math.max(0,Math.round(position*1000)),durationMs:Math.max(0,Math.round(duration*1000))});
        activitySink.recordMusicAction(fact);
    }
    function scheduleActivityBegin() {
        var sink=activitySink, scope=profileGeneration, generation=epoch;
        Qt.callLater(function() {
            if(root.activitySink===sink && root.profileGeneration===scope && root.epoch===generation)
                root.activityBegin();
        });
    }
    onActivityEnabledChanged: {if(!activityEnabled) activityEnd(false);else scheduleActivityBegin();}
    // The native tracker discards the old sink's buffered identity on rebinding.
    // Never flush an old logical session through a newly bound profile sink.
    onActivitySinkChanged: {activityActive=false;scheduleActivityBegin();}
    Connections {
        target: root.activitySink
        ignoreUnknownSignals: true
        function onRetentionEnabledChanged(enabled) {root.activityActive=false;if(enabled) root.scheduleActivityBegin();}
        function onResetCommitted(generation,atMs) {root.activityActive=false;root.scheduleActivityBegin();}
        function onResetApplied(generation,atMs) {root.activityActive=false;root.scheduleActivityBegin();}
    }
    readonly property string sourceKind: backend.sourceKind
    readonly property string fallbackReason: backend.fallbackReason
    property bool audioAdvanced: false
    property int epoch: 0
    // Import callbacks use this profile-only generation; track changes must not invalidate imports.
    property int profileGeneration: 0
    readonly property string profileScope: backend.profileScope
    property bool resetting: false
    property bool shuttingDown: false
    property bool profileActive: true
    readonly property string persistenceError: progressStore && progressStore.healthy === false
        ? (progressStore.persistenceError || "Music progress could not be saved.") : ""
    property bool saved: false
    property var library: []
    property var collectionEntries: []
    property bool libraryDirty: true
    onCollectionStoreChanged: { libraryDirty=true;refreshLibrary(); }
    onProfileActiveChanged: libraryDirty=true
    onShownAlbumIdChanged: updateShownSaved()
    Connections {
        target: root.collectionStore
        ignoreUnknownSignals: true
        function onChanged() { root.libraryDirty=true;root.refreshLibrary(); }
    }
    readonly property bool hasLyrics: lyrics.length > 0
    readonly property bool hasNotes: Object.keys(notes).length > 0
    // The related-video lookup can finish before the audio opens. The HUD
    // must not offer a switch until the backend can preserve the current audio.
    // Curated Universe clips already identify the footage, even when catalogue
    // video matching cannot classify an anime opening as a music video.
    readonly property string universeClipVideoId: {
        const record=playingEdition.sourceAlbum || {};
        const id=String(record.universeClipVideoId || "");
        return playingEdition.origin==="youtube-music" && /^[A-Za-z0-9_-]{11}$/.test(id)
            && playingTrack.videoId===id && playingTrack.id==="ytm:song:"+id ? id : "";
    }
    readonly property bool hasVideo: backend.loaded && (backend.hasVideo || universeClipVideoId!=="")
    readonly property bool torrentAvailable: backend.torrentAvailable
    readonly property bool torrentBusy: backend.torrentBusy
    readonly property string torrentError: backend.torrentError
    readonly property bool videoBusy: backend.videoBusy
    readonly property bool videoSwitchCancellable: backend.videoSwitchCancellable
    readonly property string videoError: backend.videoError
    property Item videoSurface: null
    readonly property var credits: shownEdition.credits || []
    readonly property var playingCredits: creditGroups(playingTrack.credits || playingEdition.credits || [])
    VinylLyricsService {
        id: lyricService
        objectName: "vinylLyricsService"
        provider: root.contentProvider
        context: root.profileActive && !root.shuttingDown ? backend.lyricsContext : ({})
        recordingTimeOffsetMs: backend.recordingTimeOffsetMs
        position: backend.position
    }
    readonly property var lyrics: plainData(lyricService.lines) || []
    readonly property string lyricsDocumentId: lyricService.documentId
    readonly property string lyricsStatus: lyricService.status
    readonly property string lyricsError: lyricService.error
    readonly property string lyricsSource: lyricService.sourceName
    readonly property string readingContextKey: JSON.stringify([profileScope,activeQueueRow ? activeQueueRow.queueId : ""])
    readonly property var suppliedNotes: playingEdition.origin==="local" && playingTrack.lyrics
        ? noteGroups(playingTrack.notes || playingEdition.notes) : ({})
    VinylGeniusService {
        id: geniusService
        objectName: "vinylGeniusService"
        provider: root.contentProvider
        context: root.profileActive && !root.shuttingDown && root.contentProvider
            && root.contentProvider.annotationsVersion===1 && Object.keys(root.suppliedNotes).length===0
            ? backend.lyricsContext : ({})
        documentId: lyricService.documentId
        lyrics: lyricService.lines
    }
    readonly property bool usingGeniusNotes: Object.keys(suppliedNotes).length===0
    readonly property var notes: usingGeniusNotes ? plainData(geniusService.notes) || ({}) : suppliedNotes
    readonly property string annotationsStatus: geniusService.status
    readonly property string annotationsError: geniusService.error
    readonly property string geniusSongId: geniusService.geniusSongId
    readonly property int annotationCount: geniusService.annotationCount
    readonly property var videos: []
    readonly property var moreAlbums: []
    readonly property var information: shownEdition.id ? [["source","Source",shownEdition.origin==="local" ? "Local library" : "Music catalogue"],["tracks","Tracks",totalTracks(shownEdition)],["length","Length",shownEdition.length || "Unknown"]] : []
    readonly property bool timedLyrics: lyricService.timed
    readonly property int currentLineIndex: lyricService.currentLineIndex
    VinylReadingState {
        id: reading
        songKey: root.readingContextKey
        documentId: root.lyricsDocumentId
    }
    property alias manualNoteLine: reading.manualNoteLine
    property alias lyricsFollowing: reading.lyricsFollowing
    property alias lyricsScrollY: reading.lyricsScrollY
    property alias notesScrollY: reading.notesScrollY
    readonly property int activeNoteLine: {
        if(manualNoteLine>=0) return notes[manualNoteLine] ? manualNoteLine : -1;
        if(!autoNotes || !hasNotes) return -1;
        if(usingGeniusNotes) {
            if(!timedLyrics)return -1;
            var anchors=geniusService.anchors || {};
            return typeof anchors[currentLineIndex]==="number" ? anchors[currentLineIndex] : -1;
        }
        var keys=Object.keys(notes).map(Number).sort((a,b)=>a-b);
        if(!timedLyrics) return -1;
        var found=-1;keys.forEach(index=>{if(index<=currentLineIndex) found=index;});return found;
    }
    onActiveNoteLineChanged: notesScrollY=0
    property alias lyricsShown: reading.lyricsShown
    property alias autoNotes: reading.autoNotes
    readonly property bool videoShown: backend.videoActive
    signal editionSelected()
    signal albumOpened()
    signal artistRequested(string name)
    signal queueRequested()
    signal playbackRequested()
    signal audioResumeRequested()
    function artwork(url) { return url || ""; }
    function formatTime(seconds) {
        seconds = Math.max(0, Math.floor(seconds || 0));
        return Math.floor(seconds / 60) + ":" + ("0" + seconds % 60).slice(-2);
    }
    function totalTracks(e) { return (e.discs || []).reduce((n,d) => n+d.length,0); }
    function sectionVisible(key) {
        return key === "about" ? !!shownEdition.about : key === "credits" ? credits.length>0 :
            key === "editions" ? editions.length>1 : key === "information" ? information.length>0 : false;
    }
    function selectDisc(index) { if (Number.isInteger(index) && index>=0 && index<shownEdition.discs.length) shownDisc=index; }
    function selectEdition(id) {
        var e=editions.find(e => e.id===id); if(!e) return;
        if(!e.discs && e.browseId) {openAlbum(e.browseId);return;}
        shownEdition=e;shownDisc=0;editionSelected();
    }
    function trackArtists(index) { var t=tracks[index];return t && t.artist !== shownEdition.artist ? t.artist : ""; }
    function isPlayingTrack(index) { return shownEditionId===playingEditionId && shownDisc===playingDisc && playingIndex===index; }
    function creditGroups(value) {
        if (!Array.isArray(value)) return value ? [{role:"Credits",names:[String(value)]}] : [];
        return value.filter(v=>v && (typeof v==="string" || typeof v==="object")).map(v => typeof v === "string" ? {role:"Credits",names:[v]} : {role:v.role || "Credits",names:v.names || [v.name || ""]});
    }
    function lyricLines(value) {
        if (typeof value === "string") return value.split("\n").filter(l => l.trim()).map(l => ({text:l}));
        return Array.isArray(value) ? value.filter(l=>l && typeof l.text==="string").map(l=>{var line={text:l.text};var time=typeof l.time==="number" ? l.time : l.at;if(typeof time==="number" && isFinite(time) && time>=0) line.time=time;return line;}) : [];
    }
    function noteGroups(value) {
        // Native queue rows expose QVariant containers, including sequence wrappers.
        // Normalize only this small notes payload before testing JS object/array shape.
        value=plainData(value);
        var input=typeof value==="string" ? {0:value} : value, result={};
        if(!input || typeof input!=="object" || Array.isArray(input)) return result;
        Object.keys(input).forEach(key=>{
            if(!/^\d+$/.test(key)) return;
            var values=Array.isArray(input[key]) ? input[key] : [input[key]];
            var notes=values.map(n=>typeof n==="string" ? {text:n} : n).filter(n=>n && typeof n.text==="string" && n.text.length);
            if(notes.length) result[key]=notes;
        });return result;
    }
    function toggleLyrics() { if(!hasLyrics && lyricsError)lyricService.retry();else reading.toggleLyrics(hasLyrics); }
    function toggleNotes() { reading.toggleNotes(hasNotes); }
    function pauseLyrics(y) { reading.pauseLyrics(y); }
    function resumeLyrics() { reading.resumeLyrics(); }
    function retryLyrics() { lyricService.retry(); }
    function toggleVideo() {
        if(loaded && !torrentBusy && !videoShown && !videoBusy && universeClipVideoId
                && activeQueueRow && activeQueueRow.startWithVideo!==true) {
            playArtistVideo({videoId:universeClipVideoId}, "", "", false, true);
            return;
        }
        backend.toggleVideo();
    }
    // Not reachable from the player bar any more (Tankorent is per album); kept for the explicit-torrent tests.
    function findTorrent() { backend.findTorrent(); }
    function cancelTorrent() { backend.cancelTorrent(); }
    function selectYouTube() { backend.selectYouTube(); }
    function showNotes(index) { if(notes[index]) reading.showNotes(index); }
    function retryAnnotations() { geniusService.retry(); }
    function selectNoteLine(index) { if(Number.isInteger(index) && index>=0 && index<lyrics.length) reading.showNotes(index); }
    function seekToLine(index) { var time=lyricService.seekTime(index);if(typeof time==="number" && isFinite(time))seek(time); }
    function noteWindow(index) {
        if(!timedLyrics || !lyrics[index]) return 0;
        if(usingGeniusNotes) {
            var ends=geniusService.groupEndLines || {};
            var last=ends[index];
            if(typeof last!=="number")return 0;
            var end=last+1<lyrics.length ? lyrics[last+1].time : duration;
            return typeof end==="number" ? Math.max(0,(end-lyrics[index].time)*1000) : 0;
        }
        for(var i=index+1;i<lyrics.length;++i) if(notes[i]) return Math.max(0,(lyrics[i].time-lyrics[index].time)*1000);
        return Math.max(0,(duration-lyrics[index].time)*1000);
    }
    function plainData(value) {
        // QVariantList/QStringList arrive as Qt sequence wrappers, not JS Arrays.
        // Materialize their JSON data shape only at an ingress that needs real
        // JS arrays, not when passing QVariant data back to a native method. Ordinary
        // malformed {0:...,length:...} objects remain objects and fail validation.
        try {return JSON.parse(JSON.stringify(value));} catch(error) {return null;}
    }
    // Records read from the native artist/Home models still have Qt sequences.
    // Materialize a selected record only; source responses and Collection records
    // were already converted at ingress. Do not coerce array-like objects.
    function albumData(album) {
        if(!album || (Array.isArray(album.tracks)
            && (album.artists===undefined || Array.isArray(album.artists))
            && (album.editions===undefined || Array.isArray(album.editions)))) return album;
        return plainData(album);
    }
    function validAlbum(album) {
        if(!album || typeof album.id!=="string" || !album.id.length || !Array.isArray(album.tracks)) return false;
        if(album.artists!==undefined && !Array.isArray(album.artists)) return false;
        var es=album.editions===undefined ? [album] : album.editions;
        if(!Array.isArray(es) || !es.length) es=[album];
        return es.every(e=>e && Array.isArray(e.tracks) && e.tracks.every(t=>t && typeof t.id==="string" && t.id.length && (t.artists===undefined || (Array.isArray(t.artists) && t.artists.every(a=>typeof a==="string"))) && (t.disc===undefined || (Number.isInteger(t.disc) && t.disc>0 && t.disc<=1000)) && (t.seconds===undefined || (typeof t.seconds==="number" && isFinite(t.seconds) && t.seconds>=0))));
    }
    function normalizeEditions(album) {
        album=albumData(album);
        if (!album || !album.id) return [];
        var es=Array.isArray(album.editions) && album.editions.length ? album.editions : [{id:album.id,title:album.title,tracks:album.tracks || []}];
        return es.map(e => normalize(album,e));
    }
    function normalize(album,edition) {
        album=albumData(album);
        if(edition && !Array.isArray(edition.tracks))edition=plainData(edition);
        edition=edition || (Array.isArray(album.editions) && album.editions.length ? album.editions[0] : album);
        var artists=album.artists || [], ts=Array.isArray(edition.tracks) ? edition.tracks : [];
        var discNumbers=[];
        ts.forEach(t => {var d=Math.max(1,Number(t.disc)||1);if(discNumbers.indexOf(d)<0) discNumbers.push(d);});
        discNumbers.sort((a,b)=>a-b);if(!discNumbers.length) discNumbers=[1];
        var discs=discNumbers.map(d => ts.filter(t => Math.max(1,Number(t.disc)||1)===d).map(t => ({
            id:t.id,title:t.title || "Untitled track",artist:(t.artists || artists).join(" · "),seconds:Number(t.seconds)||0,
            videoId:typeof t.videoId==="string" ? t.videoId : "",
            artists:(t.artists || artists).slice(),artistIds:(t.artistIds || []).slice(),
            available:t.available!==false,localPath:t.localPath || "",externalIds:t.externalIds || {},
            albumName:typeof t.albumName==="string" ? t.albumName : "",albumBrowseId:typeof t.albumBrowseId==="string" ? t.albumBrowseId : "",
            disc:d,number:t.number || 0,lyrics:t.lyrics,notes:t.notes,credits:t.credits})));
        var seconds=ts.reduce((n,t)=>n+(Number(t.seconds)||0),0);
        return {id:edition.id || album.id,albumId:album.id,browseId:album.browseId || album.id,origin:album.origin || "local",
            sourceAlbum:album,name:album.title || "Untitled audio",title:edition.title || album.title || "Untitled audio",subtitle:edition.title || album.title || "Untitled audio",
            artist:artists.join(" · "),year:album.year || "",cover:album.cover || "",about:typeof album.about==="string" ? album.about : (typeof album.notes==="string" ? album.notes : ""),
            artists:artists.slice(),artistIds:(album.artistIds || []).slice(),
            notes:album.notes || "",credits:creditGroups(edition.credits || album.credits || []),discNumbers:discNumbers,
            length:seconds>0 ? formatTime(seconds) : "",discs:discs};
    }
    property int importIdentityGeneration: 0
    property var pendingIdentityPaths: []
    property var pendingImportCeremony: null
    property var pendingIdentitySource: null
    signal identityDecisionRequested(var ceremony)
    signal importFinished(var outcome)
    property bool importing: false
    property int importProcessed: 0
    property int importTotal: 0
    property int importRequest: -1
    property int importProfileGeneration: -1
    property var importPaths: []
    property var importSource: null
    onSourceChanged: {
        if(importSource && importSource!==source) cancelImport();
        clearDiscovery();clearCatalogue();
        // Collection may have initialized before this source was assigned. A clean
        // library snapshot still needs registering with a new source owner.
        Qt.callLater(root.refreshSource);
    }
    function cancelImport() {
        var owner=importSource;
        importRequest=-1;importing=false;importPaths=[];importSource=null;
        if(owner && owner.cancelImport) owner.cancelImport();
    }
    function importFilesAsync(paths) {
        if(shuttingDown || !profileActive) return -1;
        cancelImport();cancelImportIdentity();browseError="";
        if(!source || !source.startImport) {importFiles(paths);return 1;}
        importSource=source;importPaths=Array.prototype.slice.call(paths);
        importProfileGeneration=profileGeneration;importProcessed=0;importTotal=0;importing=true;
        importRequest=source.startImport(paths);
        if(importRequest<0) {cancelImport();browseError="The local import could not start.";}
        return importRequest;
    }
    function cancelImportIdentity(userCancelled) {
        if(userCancelled && pendingImportCeremony)
            browseError="Import cancelled. Open local music and choose these files again when you are ready to decide their identity.";
        importIdentityGeneration++;pendingIdentityPaths=[];pendingImportCeremony=null;pendingIdentitySource=null;
    }
    function decideImportIdentity(relationship, choice) {
        if(shuttingDown || !profileActive || !pendingImportCeremony
                || pendingImportCeremony.relationship!==relationship) return false;
        if(source!==pendingIdentitySource) {
            browseError="The audio source changed. Open the files again to retry.";cancelImportIdentity();return false;
        }
        if(!source || !source.decideImportIdentity || !source.decideImportIdentity(relationship,choice)) {
            browseError="The identity decision could not be saved. Import the audio again to retry.";
            cancelImportIdentity();return false;
        }
        var paths=pendingIdentityPaths.slice();cancelImportIdentity();
        // The shared dialog closes after emitting its choice. Retry on the next turn
        // so another file's ceremony cannot be hidden by that close.
        var generation=profileGeneration, importGeneration=importIdentityGeneration, importSource=source;
        Qt.callLater(function() {
            if(!root.shuttingDown && root.profileActive && generation===root.profileGeneration
                    && importGeneration===root.importIdentityGeneration && importSource===root.source) root.importFilesAsync(paths);
        });
        return true;
    }
    function importFiles(paths) {
        if(shuttingDown || !profileActive) return {imported:0,errors:[]};
        cancelImport();
        cancelImportIdentity();
        if (!source || !source.importFiles) {
            browseError="Local audio import is unavailable.";
            return {imported:0,errors:[browseError]};
        }
        return applyImportResult(plainData(source.importFiles(paths)),paths);
    }
    function applyImportResult(result,paths) {
        if(!result) {browseError="The local import returned invalid data.";return {imported:0,errors:[browseError]};}
        var errors=(result.errors || []).slice();
        var albums=result.albums || [];
        var count=0, replaced=result.replacedManifestPaths || [], removeIds=(result.replacedAlbumIds || []).slice();
        var entries=albums.map(album=>{
            var prior=library.find(entry=>entry.id===album.id);
            if(!prior) prior=library.find(entry=>removeIds.indexOf(entry.id)>=0
                && (entry.payload && entry.payload.album && entry.payload.album.tracks || []).some(track=>
                    (album.tracks || []).some(next=>next.id===track.id)));
            return {id:album.id,type:"album",title:album.title,cover:album.cover || "",
                artist:(album.artists || []).join(" · "),browseId:album.id,
                payload:{version:1,album:album,saved:!prior || !prior.payload || prior.payload.saved!==false}};
        });
        library.forEach(entry=>{var old=entry.payload && entry.payload.album;
            if(old && replaced.indexOf(old.manifestPath)>=0 && !albums.some(a=>a.id===old.id)) removeIds.push(entry.id);});
        if(entries.length || removeIds.length) {
            if(collectionStore && typeof collectionStore.replaceItems==="function") {
                if(collectionStore.replaceItems("Vinyl",removeIds,entries)) count=entries.length;
                else errors.push("The local import could not be saved. Your previous library was kept.");
            } else if(replaced.length) errors.push("This import requires atomic library updates, which are unavailable.");
            else entries.forEach(entry=>{
                if(collectionStore && collectionStore.add("Vinyl",entry)) count++;
                else errors.push("The local album could not be saved to your library.");
            });
        }
        refreshLibrary();
        browseError=errors.join("\n");
        var ceremonies=result.identityCeremonies || [];
        if(ceremonies.length) {
            pendingIdentityPaths=Array.prototype.slice.call(paths);
            pendingImportCeremony=ceremonies[0];pendingIdentitySource=source;
            identityDecisionRequested(pendingImportCeremony);
        }
        var outcome={imported:count>0 ? (result.importedTracks===undefined ? count : result.importedTracks) : 0,albums:count,errors:errors,pendingIdentity:ceremonies.length>0,paths:Array.prototype.slice.call(paths || [])};
        importFinished(outcome);
        return outcome;
    }
    function refreshSource(pendingRows) {
        if(source && source.setCollectionStore) source.setCollectionStore(collectionStore);
        if (!source || !source.setAlbums) return;
        // Native setAlbums accumulates track sources across entries, while the last
        // album/track with a canonical ID wins. Retain distinct session snapshots
        // FIRST, then current Collection records LAST: omitted queued recordings
        // remain resolvable without replacing fresh browse metadata or paths.
        var records=[], references=new Set(), byId=new Map();
        function retain(album) {
            if(!album || references.has(album))return;
            references.add(album);
            var prior=byId.get(album.id);
            if(!prior)byId.set(album.id,{first:album});
            else {
                // QVariant rows can wrap equal snapshots independently. Only
                // compare content when IDs collide, preserving distinct old records.
                if(!prior.keys)prior.keys=new Set([JSON.stringify(prior.first)]);
                var key=JSON.stringify(album);
                if(prior.keys.has(key))return;
                prior.keys.add(key);
            }
            records.push(album);
        }
        retain(shownEdition.sourceAlbum);retain(playingEdition.sourceAlbum);
        queue.forEach(r=>retain(r.edition.sourceAlbum));
        // Cached recommendation cards can reach the queue before their
        // background provider callbacks. Register the selected records first.
        (pendingRows || []).forEach(row=>retain(row.edition.sourceAlbum));
        records=records.concat(library);
        source.setAlbums(records);
    }
    function cancelBrowse() {
        // Invalidate first: a replaceable adapter may complete synchronously during cancellation.
        browseRequest=-1;browsing=false;browseOperation="";cancelCatalogueRequests();cancelPlaylistPage();
        searchGeneration++;searchComplete=false;searchBuffer=[];searchRevision="";searchOffset=0;
        if (source) source.cancel("browse");
    }
    function search(query) {
        if(shuttingDown || !profileActive) return;
        cancelBrowse();searchQuery=String(query || "").trim();results=[];
        if (!source) {browseError="Local audio is unavailable.";return;}
        refreshSource();browseError="";browsing=true;browseOperation="search";
        requestSearchPage();
    }
    function requestSearchPage() {
        if(pagedSearchSupported)
            browseRequest=source.request("browse","search",searchQuery,
                {pageSize:64,offset:searchOffset,revision:searchRevision});
        else browseRequest=source.request("browse","search",searchQuery);
        if(browseRequest<0) {browsing=false;browseError="The local search could not be requested.";}
    }
    function acceptSearchPage(data) {
        var valid=data && Array.isArray(data.items) && data.items.length<=64
            && typeof data.revision==="string" && data.revision.length>0
            && (!searchRevision || searchRevision===data.revision)
            && typeof data.complete==="boolean" && Number.isInteger(data.nextOffset)
            && (data.complete ? data.nextOffset===-1 : data.items.length>0 && data.nextOffset===searchOffset+data.items.length);
        var seen=new Set(searchBuffer.map(a=>a.id));
        if(valid) for(var i=0;i<data.items.length;i++) {
            var a=data.items[i];
            if(!validAlbum(a) || seen.has(a.id)) {valid=false;break;}
            seen.add(a.id);
        }
        if(!valid) {browsing=false;searchBuffer=[];browseError="The local catalogue page is invalid or changed. Retry the search.";return;}
        searchRevision=data.revision;searchBuffer=searchBuffer.concat(data.items);
        if(data.complete) {results=searchBuffer;searchBuffer=[];searchComplete=true;browsing=false;return;}
        searchOffset=data.nextOffset;
        var generation=searchGeneration, owner=source;
        Qt.callLater(function() {
            if(root.searchGeneration===generation && root.source===owner && root.profileActive
                && !root.shuttingDown && root.browseOperation==="search") root.requestSearchPage();
        });
    }
    function openAlbum(browseId) {
        if (shuttingDown || !profileActive) return false;
        cancelBrowse();
        playlistPageError = "";
        browseError = "";
        browseOperation = "album";
        browseValue = String(browseId || "");
        if (!source || !browseValue) {
            browseError = qsTr("This album could not be requested. Select it again to retry.");
            return false;
        }
        refreshSource();
        browsing = true;
        browseRequest = source.request("browse","album",browseValue);
        if (browseRequest >= 0) return true;
        browsing = false;
        browseError = qsTr("This album could not be requested. Select it again to retry.");
        return false;
    }
    function updateShownSaved() {
        var selected=library.find(entry=>entry.id===shownAlbumId);
        saved=!!selected && selected.payload.saved!==false;
    }
    function refreshLibrary(forceSourceRefresh) {
        if (!libraryDirty) {
            // Checkpoint restore can replace the queue while the collection stays clean.
            if (forceSourceRefresh) refreshSource();
            updateShownSaved();
            return;
        }
        libraryDirty=false;
        collectionEntries=collectionStore && profileActive && !shuttingDown
            ? plainData(collectionStore.items("Vinyl")) || [] : [];
        library=collectionEntries.filter(e => e.payload && e.payload.album);
        refreshSource();
        updateShownSaved();
    }
    function toggleSaved() {
        if (!shownEditionId || !collectionStore || shuttingDown || !profileActive) return;
        var prior=library.find(entry=>entry.id===shownAlbumId);
        var entry=prior ? Object.assign({},prior) : {
            id:shownAlbumId,type:"album",title:shownEdition.name,cover:shownEdition.cover,
            browseId:shownEdition.browseId,artist:shownEdition.artist,
            payload:{version:1,album:shownEdition.sourceAlbum}};
        // Imported metadata remains the local catalogue; saving is membership,
        // not deletion of the only owned browse/source record.
        var ok=backend.setSavedAlbum(entry,!saved);
        if (!ok) browseError="The album could not be saved. Try again.";
        refreshLibrary();
    }
    function cacheCrateRecord(item) {
        if(shuttingDown || !profileActive)return false;
        var record=item && (item.record || item.album || (item.libraryItem || {}).album);
        if(!record || record.origin!=="youtube-music")return true;
        record=albumData(record);
        if(!validAlbum(record) || !collectionStore)return false;
        if(library.some(function(entry){return entry.id===record.id;}))return true;
        var ok=backend.setSavedAlbum({id:record.id,type:"album",title:record.title,cover:record.cover || "",
            browseId:record.browseId || "",artist:(record.artists || []).join(" · "),payload:{version:1,album:record}},false);
        if(!ok)browseError="This pick could not be kept. Try again.";
        refreshLibrary();return ok;
    }
    function showPlayingAlbum() { shownEdition=playingEdition;shownDisc=playingDisc;refreshLibrary();editionSelected(); }
    function rowFor(e,d,i) {
        // Queue occurrence IDs are assigned by the native queue on insertion.
        // This projection is also read from bindings and must have no mutation.
        var t=e.discs[d][i];return {albumId:e.albumId || e.id,editionId:e.id,
            discNumber:(e.discNumbers || [])[d] || d+1,discIndex:d,trackIndex:i,trackId:t.id,
            title:t.title,artist:t.artist,seconds:t.seconds,cover:e.cover,track:t,edition:e};
    }
    function editionRows(e) {var rows=[];e.discs.forEach((d,di)=>d.forEach((t,i)=>rows.push(rowFor(e,di,i))));return rows;}
    // QVariantList converts each JS object independently. A large album would cross
    // the boundary in full once per song. Only share the very same edition object,
    // since a queued copy and a newer release can have the same ID.
    function rowsForBackend(rows) {
        if(rows.length < 2) return rows;
        const first=new Map();
        return rows.map((row,index)=>{
            if(!row || !row.edition) return row;
            if(!first.has(row.edition)) {
                first.set(row.edition,index);
                return row;
            }
            const compact=Object.assign({},row);
            compact.editionRow=first.get(row.edition);
            delete compact.edition;
            return compact;
        });
    }
    function playableRows(rows) {return rows.filter(r=>r && r.track && r.track.available!==false);}
    function albumTrackRow(album,index,editionId) {
        album=albumData(album);
        if(!validAlbum(album))return null;
        var raw=albumEdition(album,editionId);
        return raw ? trackRow(normalize(album,raw),raw,index) : null;
    }
    function albumEdition(album,editionId) {
        var editions=Array.isArray(album.editions) && album.editions.length ? album.editions : [album];
        return editionId ? editions.find(e=>(e.id || album.id)===editionId) : editions[0];
    }
    function trackRow(edition,raw,index) {
        if(!Number.isInteger(index) || index<0)return null;
        var track=(raw.tracks || [])[index];if(!track)return null;
        var disc=Math.max(1,Number(track.disc)||1),di=edition.discNumbers.indexOf(disc),ti=0;
        for(var i=0;i<index;++i)if(Math.max(1,Number(raw.tracks[i].disc)||1)===disc)++ti;
        return di>=0 ? rowFor(edition,di,ti) : null;
    }
    function playShownAlbum() {playAlbum(shownEdition.sourceAlbum,undefined,shownEditionId);}
    function enqueueSong(album,index,editionId,playNext) {
        var row=albumTrackRow(album,index,editionId);
        if(!row || row.track.available===false){browseError="This song is unavailable.";return false;}
        return appendRows([row],!!playNext);
    }
    function enqueuePlayingSong(playNext) {
        restoreMusicBeforeQueueEdit();
        if(!activeQueueRow){browseError="No song is selected.";return false;}
        return appendRows([activeQueueRow],!!playNext);
    }
    property var downloadStore: typeof Download!=="undefined" ? Download : null
    readonly property int downloadRevision: downloadStore ? Number(downloadStore.queueRevision) || 0 : 0
    property var rejectedMusicDownloads: ({})
    function canDownloadSong(album,index) {
        var track=(album && album.tracks || [])[index];
        return profileActive && !shuttingDown && !!profileScope && !!downloadStore
            && typeof downloadStore.enqueueMusic==="function" && album.origin==="youtube-music"
            && !!track && track.available!==false && !!LibraryProjection.downloadRecordingId(track);
    }
    function hasDownloadedRecording(recordingId) {
        return profileActive && !shuttingDown && !!profileScope && !!downloadStore
            && typeof downloadStore.musicResource==="function"
            && !!downloadStore.musicResource(profileScope,recordingId).url;
    }
    function isSongDownloaded(album,index) {
        var revision=downloadRevision;
        // A track that already plays from a local file (downloaded or imported album) is on this device.
        if(album && album.origin==="local") {
            var local=(album.tracks||[])[index];
            return profileActive && !shuttingDown && !!local && local.available!==false;
        }
        return canDownloadSong(album,index)
            && hasDownloadedRecording(LibraryProjection.downloadRecordingId(album.tracks[index]));
    }
    function songDownloadState(album,index) {
        const revision=downloadRevision;
        if(!canDownloadSong(album,index))return "";
        const videoId=LibraryProjection.downloadRecordingId(album.tracks[index]);
        const state=typeof downloadStore.musicJobState==="function"
            ? downloadStore.musicJobState(profileScope,videoId) : "";
        return state || (rejectedMusicDownloads[videoId] ? "failed" : "");
    }
    function downloadSong(album,index) {
        if(!canDownloadSong(album,index))return false;
        const videoId=LibraryProjection.downloadRecordingId(album.tracks[index]);
        const scope=profileScope;
        const generation=profileGeneration;
        const id=downloadStore.enqueueMusic(album,index,scope);
        if(profileGeneration===generation && profileScope===scope) {
            const failures=Object.assign({},rejectedMusicDownloads);
            if(id) delete failures[videoId];
            else failures[videoId]=true;
            rejectedMusicDownloads=failures;
        }
        return !!id;
    }
    readonly property var playingDownloadAlbum: playingEdition.sourceAlbum || ({})
    readonly property int playingDownloadIndex: (playingDownloadAlbum.tracks || []).findIndex(function(track){return track.id===playingTrack.id;})
    readonly property bool canDownloadPlayingSong: canDownloadSong(playingDownloadAlbum,playingDownloadIndex)
    readonly property bool downloadedPlayingSong: isSongDownloaded(playingDownloadAlbum,playingDownloadIndex)
    readonly property string playingSongDownloadState: songDownloadState(playingDownloadAlbum,playingDownloadIndex)
    function downloadPlayingSong(){return downloadSong(playingDownloadAlbum,playingDownloadIndex);}
    // Album download switch (yt-dlp). The catalogue tracklist is the copy: each available
    // song goes through the same per-song download as the song page, so the album keeps its
    // original order and every song plays offline from the catalogue page.
    function albumDownloadIndexes(album) {
        album=albumData(album);
        var type=String(album && album.type || "").toLowerCase();
        if(!album || type==="playlist" || type==="song") return [];
        return (album.tracks || []).map((t,i)=>i).filter(i=>canDownloadSong(album,i));
    }
    function albumDownloadState(album) {
        var revision=downloadRevision;
        var indexes=albumDownloadIndexes(album);
        if(!indexes.length) return "";
        var done=0, busy=0;
        indexes.forEach(i=>{
            if(isSongDownloaded(album,i)) done++;
            else {var state=songDownloadState(album,i);if(state && state!=="failed") busy++;}
        });
        return done===indexes.length ? "downloaded" : done+busy===indexes.length ? "downloading"
            : done+busy>0 ? "partial" : "";
    }
    // Songs of this album on the device, out of those YouTube can supply.
    function albumDownloadCount(album) {
        var revision=downloadRevision;
        var indexes=albumDownloadIndexes(album);
        return {done:indexes.filter(i=>isSongDownloaded(album,i)).length, total:indexes.length};
    }
    function setAlbumDownloaded(album,enabled) {
        album=albumData(album);
        var indexes=albumDownloadIndexes(album);
        if(!indexes.length) return false;
        if(enabled) {
            var started=0;
            indexes.forEach(i=>{
                var state=songDownloadState(album,i);
                if(isSongDownloaded(album,i) || (state && state!=="failed")) return;
                if(downloadSong(album,i)) started++;
            });
            return started>0 || albumDownloadState(album)!=="";
        }
        var scope=profileScope;
        var videos=new Set(indexes.map(i=>LibraryProjection.downloadRecordingId(album.tracks[i])));
        var titles=new Set(indexes.map(i=>String(album.tracks[i].title || "")));
        // Unfinished jobs carry the song title and album art; finished ones their recording.
        (downloadStore.musicJobs(scope) || []).forEach(job=>{
            if(job.art===album.cover && titles.has(String(job.title || ""))) downloadStore.cancelJob(job.id);
        });
        (downloadStore.downloadedMusic(scope) || []).forEach(row=>{
            if(row.music && videos.has(row.music.videoId)) downloadStore.removeMusic(row.id,scope);
        });
        return true;
    }
    function cancelQueueRequest() {queueRequest=-1;pendingCataloguePlay=null;pendingEnqueues=[];if(source) source.cancel("queue");}
    function playCatalogueAlbum(id,shuffleOrder,index,trackId) {
        if(shuttingDown || !profileActive || !source) return;
        manualPlaybackStarted();
        cancelQueueRequest();browseError="";refreshSource();queueAlbumId=id;
        pendingCataloguePlay={shuffle:!!shuffleOrder,index:index===undefined ? -1 : index,trackId:trackId || ""};queueRequest=source.request("queue","album",id);
        if(queueRequest<0){pendingCataloguePlay=null;browseError="This catalogue release could not be loaded.";}
    }
    function playTrack(index) { startQueue(index,false); }
    function playAlbum(album,index,editionId,startWithVideo) {
        if(shuttingDown || !profileActive) return;
        album=albumData(album);
        if(!validAlbum(album)) return;
        if(album.type==="Playlist" && album.complete!==true) {
            playCatalogueAlbum(album.id,false,index,index===undefined ? "" : (album.tracks[index] || {}).id);return;
        }
        var raw=albumEdition(album,editionId);
        if(!raw) return;
        var edition=normalize(album,raw);
        var rows=playableRows(editionRows(edition)),selected=index===undefined ? rows[0] : trackRow(edition,raw,index);
        var at=selected ? rows.findIndex(r=>r.discIndex===selected.discIndex && r.trackIndex===selected.trackIndex) : -1;
        if(at<0){browseError="This song is unavailable.";return;}
        if(rows.length>10000){browseError="This collection exceeds the queue limit.";return;}
        if(startWithVideo === true) rows[at].startWithVideo = true;
        manualPlaybackStarted();snapshot();cancelQueueRequest();refreshSource(rows);browseError="";backend.replaceRows(rowsForBackend(rows),at,false);snapshot();
    }
    function shuffleAlbum(album) {album=albumData(album);if(!validAlbum(album)) return;if(album.type==="Playlist"&&album.complete!==true){playCatalogueAlbum(album.id,true);return;}playSongs(editionRows(normalize(album)).map(r=>({album:album,track:r.track})),true);}
    function playSongs(songs,shuffleOrder) {
        if(shuttingDown || !profileActive) return;
        if(!Array.isArray(songs)) return;
        if(songs.length>10000){browseError="This collection exceeds the queue limit.";return;}
        var rows=rowsForSongs(songs);
        if(!rows.length){browseError="No available songs could be played.";return;}
        manualPlaybackStarted();snapshot();cancelQueueRequest();refreshSource(rows);browseError="";backend.replaceRows(rowsForBackend(rows),0,!!shuffleOrder);snapshot();
    }
    // Keep ownership and the original checkpoint together until this trailer ends
    // or a new playback choice replaces it.
    property var universeTrailerPlayback: null
    function beginUniverseTrailer(request) {
        if(shuttingDown || !profileActive || universeTrailerPlayback) return false;
        const checkpoint=backend.checkpoint();
        if(!backend.checkpointSummary(checkpoint).valid) return false;
        snapshot();
        manualPlaybackStarted();
        universeTrailerPlayback={request:request, generation:profileGeneration, checkpoint:checkpoint,
            resume:playingIndex>=0 && !paused};
        if(playArtistVideo(request,"","",true)) return true;
        universeTrailerPlayback=null;
        return false;
    }
    function endUniverseTrailer(request, resumePlayback) {
        const previous=universeTrailerPlayback;
        if(!previous || previous.request!==request) return false;
        universeTrailerPlayback=null;
        if(shuttingDown || !profileActive || previous.generation!==profileGeneration || !ephemeralTrailer) return false;
        if(!backend.restoreCheckpoint(previous.checkpoint)) {
            // Retire the clip. The pre-trailer durable checkpoint is still available.
            backend.clearQueue();
            return false;
        }
        refreshSource();
        if(resumePlayback && previous.resume) paused=false;
        return true;
    }
    function restoreMusicBeforeQueueEdit() {
        if(universeTrailerPlayback && ephemeralTrailer)
            endUniverseTrailer(universeTrailerPlayback.request,true);
    }
    function playArtistVideo(record, artistName, artistId, ephemeralTrailer, reuseUniverseSong) {
        if(shuttingDown || !profileActive) return false;
        const videoId=String(record.videoId || "");
        const unavailable=qsTr("This video could not be played.");
        if(!/^[A-Za-z0-9_-]{11}$/.test(videoId)) {browseError=unavailable;return false;}
        // Keep the exact clip as a distinct queue recording. Register its audio
        // identity too, so the existing player toggle can switch to audio only.
        const id="ytm:video:"+videoId;
        const title=record.title || qsTr("Untitled video");
        const artists=artistName ? [artistName] : [];
        const artistIds=artistId ? [artistId] : [];
        const track={id:id, videoId:videoId, title:title, artists:artists, artistIds:artistIds,
            seconds:Math.max(0,Number(record.seconds) || 0)};
        const album={id:id, title:title, origin:"youtube-music", cover:record.cover || "",
            artists:artists, artistIds:artistIds, tracks:[track]};
        // An explicit video choice for a curated song uses the same recording
        // and queue contents rather than introducing a second video identity.
        const reuse=reuseUniverseSong===true && universeClipVideoId===videoId && activeQueueRow;
        const row=reuse ? Object.assign({},activeQueueRow) : albumTrackRow(album,0);
        if(!row) {browseError=unavailable;return false;}
        row.startWithVideo=true;
        if(ephemeralTrailer===true)row.ephemeralTrailer=true;
        const at=reuse ? queueIndex : 0;
        const rows=reuse ? queue.map((entry,index)=>index===at ? row : entry) : [row];
        if(ephemeralTrailer!==true) {
            manualPlaybackStarted();snapshot();cancelQueueRequest();
        }
        refreshSource(rows);browseError="";
        if(backend.replaceRows(rowsForBackend(rows),at,false)) {
            snapshot();
            return true;
        }
        browseError=unavailable;
        return false;
    }
    function rowsForSongs(songs) {
        if(!Array.isArray(songs))return [];
        var rows=[], cache=new Map();
        songs.forEach(song=>{
            if(!song || !song.album || !song.album.id) return;
            var cacheKey=JSON.stringify([song.album.id,song.editionId || ""]), prepared=cache.get(cacheKey);
            if(!prepared) {
                var album=albumData(song.album);
                if(!validAlbum(album)) return;
                var raw=albumEdition(album,song.editionId);
                if(!raw) return;
                var edition=normalize(album,raw);
                var flat=[], byId=new Map();
                edition.discs.forEach((disc,d)=>disc.forEach((track,i)=>{var ref={d:d,i:i};flat.push(ref);if(!byId.has(track.id)) byId.set(track.id,ref);}));
                prepared={edition:edition,flat:flat,byId:byId};cache.set(cacheKey,prepared);
            }
            var ref=Number.isInteger(song.index) ? prepared.flat[song.index] : (song.track && song.track.id ? prepared.byId.get(song.track.id) : null);
            if(ref && song.track && song.track.id && prepared.edition.discs[ref.d][ref.i].id!==song.track.id) return;
            if(ref && prepared.edition.discs[ref.d][ref.i].available!==false) rows.push(rowFor(prepared.edition,ref.d,ref.i));
        });
        return rows;
    }
    function playHomeSongs(songs,index,shuffleOrder,context) {
        if(shuttingDown || !profileActive)return false;
        var rows=rowsForSongs(songs);
        if(rows.length!==songs.length){browseError="Some songs are no longer available. Refresh the mix.";return false;}
        if(!rows.length || !Number.isInteger(index) || index<0 || index>=rows.length)return false;
        if(!context || context.kind!=="artist-radio")manualPlaybackStarted();
        snapshot();cancelQueueRequest();refreshSource(rows);browseError="";
        if(!backend.replaceRows(rowsForBackend(rows),index,!!shuffleOrder))return false;
        backend.radioContext=context || {};snapshot();return true;
    }
    function appendHomeSongs(songs,radio) {
        if(shuttingDown || !profileActive)return false;
        var rows=rowsForSongs(songs),waiting=radio===true && sourceState==="ended";
        if(rows.length!==songs.length){browseError="Some songs are no longer available.";return false;}
        if(!rows.length || !appendRows(rows,false))return false;
        if(waiting){backend.continueRadio();snapshot();}
        return true;
    }
    function togglePause() {
        if (playingIndex < 0 || !profileActive || shuttingDown) return;
        if (paused && loaded) audioResumeRequested();
        paused = !paused;
    }
    function shuffle() { startQueue(0,true); }
    function startQueue(index,shuffleOrder) {
        if(shuttingDown || !profileActive) return;
        if(!Number.isInteger(index) || index<0 || index>=tracks.length) return;
        var allRows=editionRows(shownEdition),chosen=allRows.find(r=>r.discIndex===shownDisc && r.trackIndex===index);
        var rows=playableRows(allRows),selected=shuffleOrder ? 0 : rows.indexOf(chosen);
        if(selected<0 || !rows.length){browseError="This song is unavailable.";return;}
        if(rows.length>10000) {browseError="This collection exceeds the queue limit.";return;}
        var album=shownEdition.sourceAlbum || {};
        if(album.type==="Playlist" && album.complete!==true) {
            playCatalogueAlbum(album.id,shuffleOrder,shuffleOrder ? undefined : allRows.indexOf(chosen),shuffleOrder ? "" : chosen.trackId);return;
        }
        snapshot();cancelQueueRequest();refreshSource();
        manualPlaybackStarted();browseError="";backend.replaceRows(rowsForBackend(rows),selected,!!shuffleOrder);snapshot();
    }
    function enqueueTrack(index,playNext) {
        if(shuttingDown || !profileActive) return;
        if(!Number.isInteger(index) || index<0 || index>=tracks.length) return;
        if(tracks[index].available===false){browseError="This song is unavailable.";return;}
        appendRows([rowFor(shownEdition,shownDisc,index)],playNext);
    }
    function enqueueAlbum(albumId,playNext) {
        if(shuttingDown || !profileActive) return;
        if(typeof albumId!=="string" || !albumId.length) return;
        if(pendingEnqueues.length>=128) {browseError="Please wait for the queued releases to finish loading.";return;}
        var edition=albumId===shownAlbumId ? shownEdition : null;
        if(edition && edition.sourceAlbum.type==="Playlist" && edition.sourceAlbum.complete!==true)edition=null;
        pendingEnqueues=pendingEnqueues.concat([{albumId:albumId,playNext:!!playNext,edition:edition}]);
        dispatchNextEnqueue();
    }
    function dispatchNextEnqueue() {
        if(shuttingDown || !profileActive) return;
        if(queueRequest>=0) return;
        while(pendingEnqueues.length) {
            var job=pendingEnqueues[0];pendingEnqueues=pendingEnqueues.slice(1);
            if(job.edition) {appendRows(playableRows(editionRows(job.edition)),job.playNext);continue;}
            if(!source) {browseError="Local audio is unavailable.";continue;}
            queueInsertNext=job.playNext;queueAlbumId=job.albumId;queueRequest=source.request("queue","album",job.albumId);
            if(queueRequest>=0) return;
            browseError="The album could not be queued.";
        }
    }
    function appendRows(rows,playNext) {
        restoreMusicBeforeQueueEdit();
        if(rows.length>Math.max(0,10000-queue.length)){browseError="The queue is full. Remove some tracks and try again.";return false;}
        if(!backend.appendRows(rowsForBackend(rows),playNext)){browseError="The tracks could not be queued.";return false;}
        browseError="";refreshSource();snapshot();return true;
    }
    function playQueue(index,skipSnapshot) {
        restoreMusicBeforeQueueEdit();
        if(!skipSnapshot) snapshot();
        backend.playQueue(index);snapshot();
    }
    function removeQueue(index) {
        restoreMusicBeforeQueueEdit();
        if(!Number.isInteger(index) || index<0 || index>=queue.length) return;
        snapshot();backend.removeQueue(index);snapshot(queue.length===0);
    }
    function moveQueue(from,to) {restoreMusicBeforeQueueEdit();backend.moveQueue(from,to);snapshot();}
    function clearQueue() {manualPlaybackStarted();snapshot();cancelQueueRequest();backend.clearQueue();snapshot(true);}
    function setShuffle(enabled) {restoreMusicBeforeQueueEdit();backend.setShuffle(enabled);snapshot();}
    function cycleRepeat() {restoreMusicBeforeQueueEdit();backend.cycleRepeat();snapshot();}
    function checkpointSummary(checkpoint) {
        // Both sides of this call accept/read QVariant maps. Do not expand a
        // compact queue checkpoint and its edition table into JS just to validate it.
        return profileActive && !shuttingDown ? backend.checkpointSummary(checkpoint || {}) : {};
    }
    function resumeSavedCheckpoint(entry) {
        if(!profileActive || shuttingDown)return false;
        var checkpoint=entry && entry.resume;
        if(!checkpointSummary(checkpoint).row){browseError="This listening session is no longer available.";return false;}
        snapshot();
        var resume=Object.assign({},checkpoint);
        if(resume.completed || (resume.duration>0 && resume.position>=resume.duration)) resume.position=0;
        if(!backend.restoreCheckpoint(resume)){browseError="This listening session could not be restored.";return false;}
        refreshSource();browseError="";paused=false;snapshot();return true;
    }
    function next(delta) {restoreMusicBeforeQueueEdit();snapshot();backend.next(delta);snapshot();}
    function retry() {refreshSource();backend.retry();}
    function seek(seconds) {activitySample();backend.seek(seconds);}
    onPausedChanged: {
        root.tracePlaybackPhase("paused");
        if(resetting || shuttingDown || !profileActive) return;
        if(activityActive) {
            if(paused) activitySample(true);
            activityDiscontinuity(position);
            try {activityRecorder.playbackStateChanged(!paused,Math.round(position*1000),Math.round(duration*1000));} catch(failure) {}
        }
        snapshot();
    }
    property var continueCheckpointStore: null
    property string continueCheckpointKey: ""
    function snapshot(allowEmpty) {
        if(resetting || shuttingDown || !profileActive || !progressStore) return;
        // Never persist a borrowed trailer, including in a full-queue checkpoint.
        if(queue.some(row=>row.ephemeralTrailer===true)) return;
        // Startup, deferred/failed restore and lifecycle callbacks do not own an empty
        // checkpoint. Only explicit queue removal may replace the durable session with one.
        if(!queue.length && allowEmpty!==true) return;
        var resume=backend.checkpoint();
        if(!resume.backendState) return;
        if(sourceState==="ended") {resume.completed=true;resume.position=0;}
        if(playingEditionId && playingIndex>=0) {
            // Leave room BEFORE adding another full-queue checkpoint to the shared store.
            // recent(kind, 0) is the store's uncapped, newest-first listing.
            if(typeof progressStore.forget==="function" && typeof progressStore.recent==="function") {
                var albums=progressStore.recent("music",0) || [], retained=0;
                for(var i=0;i<albums.length;++i) {
                    var old=albums[i];
                    if(old.kind==="music" && old.id!==playingEditionId && ++retained>19)
                        progressStore.forget("music",old.id);
                }
            }
            var entry={kind:"music",id:playingEditionId,title:playingTrack.title,
                caption:playingEdition.name,sub:playingTrack.artist,cover:playingEdition.cover,
                progress:duration>0 ? position/duration : 0,resume:resume};
            var key=JSON.stringify([activeQueueRow.queueId,paused,sourceState==="ended"]);
            // Publish only meaningful transitions; the five-second clock remains silent.
            if((continueCheckpointStore!==progressStore || continueCheckpointKey!==key)
                    && typeof progressStore.record==="function")
                progressStore.record(entry);
            else progressStore.recordSilent(entry);
            continueCheckpointStore=progressStore;continueCheckpointKey=key;
        } else continueCheckpointKey="";
        progressStore.recordSilent({kind:"music-session",id:"vinyl",resume:resume});
    }
    function restore(entry, outcome) {
        if(shuttingDown || !profileActive) return false;
        function rejected(state) {
            if (outcome) outcome.failure = state || "unavailable";
            else if(entry) browseError=qsTr("This listening session could not be restored. Open the song again to retry.");
            return false;
        }
        if (!progressStore) return rejected("retry");
        var stored=!entry && progressStore.get ? progressStore.get("music-session","vinyl") : null;
        var singleton=stored && stored.kind==="music-session" && stored.id==="vinyl";
        var recent=entry || (singleton ? stored : (progressStore.recent("music",1) || [])[0]);
        if(!recent)return rejected();
        var r=recent.resume;
        if(r && r.version===3) {
            if (entry) {
                const row = backend.checkpointSummary(r).row;
                if (!row || (outcome && (!row.edition || row.edition.id !== entry.id))) return rejected();
            }
            // Finished video/audiobook resume restarts at zero. Also repair older v3
            // EOF checkpoints, which saved duration as position without a completed flag.
            var checkpoint=Object.assign({},r);
            if(checkpoint.completed || (checkpoint.duration>0 && checkpoint.position>=checkpoint.duration)) checkpoint.position=0;
            if(backend.restoreCheckpoint(checkpoint)) {
                if(queueIndex>=0) {shownEdition=playingEdition;shownDisc=playingDisc;}
                else if(queue.length) shownEdition=queue[0].edition;
                refreshLibrary(true);editionSelected();
                browseError="";
                return true;
            }
            return rejected("retry");
        }
        // Only legacy checkpoints are decoded and validated in JavaScript.
        r=plainData(r);
        if (!r || [1,2].indexOf(r.version)<0 || !Array.isArray(r.queue) || r.queue.length>10000) return rejected();
        var qi=r.queueIndex, rows=r.queue;
        if(!Number.isInteger(qi)||qi< -1||qi>=rows.length||!Number.isFinite(r.position)) return rejected();
        if(!rows.length) {
            if(!singleton || qi!==-1) return rejected();
            var emptyRestored=backend.restoreLegacy([],-1,false,[],["off","all","one"].indexOf(r.repeatMode)>=0 ? r.repeatMode : "off",0,0);
            return emptyRestored ? true : rejected();
        }
        if(qi===-1 && !singleton) return rejected();
        if(r.version===2 && Array.isArray(r.editionTable)) {
            if(rows.some(row=>!row || !Number.isInteger(row.editionKey) || row.editionKey<0 || row.editionKey>=r.editionTable.length || !Number.isInteger(row.discIndex) || !Number.isInteger(row.trackIndex) || !r.editionTable[row.editionKey] || !Array.isArray(r.editionTable[row.editionKey].discs) || !Array.isArray(r.editionTable[row.editionKey].discs[row.discIndex]) || !r.editionTable[row.editionKey].discs[row.discIndex][row.trackIndex])) return rejected();
            rows=rows.map(row=>{var full=rowFor(r.editionTable[row.editionKey],row.discIndex,row.trackIndex);full.queueId=row.queueId;return full;});
        }
        if(r.version===1) {
            if(!r.edition) return rejected();
            var ts=(r.edition.discs || [])[0];
            if(!ts || rows.some(i=>!Number.isInteger(i)||i<0||i>=ts.length)) return rejected();
            rows=rows.map(i=>rowFor(r.edition,0,i));
        }
        if(rows.some(row=>!row || !row.edition || !row.edition.discs || !Number.isInteger(row.discIndex) || !Number.isInteger(row.trackIndex) || !(row.edition.discs[row.discIndex] || [])[row.trackIndex] || row.trackId!==row.edition.discs[row.discIndex][row.trackIndex].id) || (qi>=0 && rows[qi].trackId!==r.trackId)) return rejected();
        if (outcome && (qi < 0 || rows[qi].edition.id !== entry.id)) return rejected();
        var remapped=Object.create(null);
        var migrated=rows.map(row=>{var copy=Object.assign({},row);copy.queueId="queue:"+(++queueSerial);remapped[row.queueId]=copy.queueId;return copy;});
        var order=Array.isArray(r.unshuffledIds) ? r.unshuffledIds.map(id=>remapped[id]).filter(id=>!!id) : migrated.map(row=>row.queueId);
        if(order.length!==migrated.length) order=migrated.map(row=>row.queueId);
        if(backend.restoreLegacy(migrated,qi,!!r.shuffleEnabled,order,
            ["off","all","one"].indexOf(r.repeatMode)>=0 ? r.repeatMode : "off",
            r.completed ? 0 : Math.max(0,r.position),Math.max(0,Number(r.duration)||0))) {
            shownEdition=qi>=0 ? playingEdition : rows[0].edition;shownDisc=playingDisc;
            refreshLibrary(true);editionSelected();snapshot();browseError="";
            return true;
        }
        return rejected();
    }

    function clearProfile() {
        if(shuttingDown) return;
        universeTrailerPlayback=null;
        profileGeneration++;rejectedMusicDownloads=({});cancelImport();cancelImportIdentity();snapshot();activityEnd(false);
        resetting=true;profileActive=false;libraryDirty=true;collectionEntries=[];backend.clearProfile();cancelBrowse();cancelQueueRequest();clearDiscovery();clearCatalogue();
        shownDisc=0;manualNoteLine=-1;lyricsShown=false;autoNotes=false;
        shownEdition=emptyEdition;results=[];onlineArtists=[];onlineAlbums=[];searchingOnline=false;catalogueNotice="";library=[];saved=false;browsing=false;browseError="";personalError="";
        resetting=false;
        if(source && source.setAlbums) source.setAlbums([]);
    }
    function pauseForAudioHandoff() {
        if (shuttingDown || !profileActive) return;
        cancelQueueRequest();
        paused = true;
    }
    function suspendPlayback(reason) {if(shuttingDown || !profileActive) return;snapshot();backend.suspend();cancelQueueRequest();}
    function shutdown() {
        if(shuttingDown) return;
        universeTrailerPlayback=null;
        cancelImport();snapshot();activityEnd(false);shuttingDown=true;resetting=true;
        browseRequest=-1;queueRequest=-1;pendingEnqueues=[];backend.shutdown();cancelBrowse();cancelQueueRequest();clearDiscovery();clearCatalogue();
    }
    Connections {
        target: root.source
        ignoreUnknownSignals: true
        function onImportProgress(id,processed,total,fileName) {
            if(id===root.importRequest && root.importSource===root.source && root.importProfileGeneration===root.profileGeneration) {
                root.importProcessed=processed;root.importTotal=total;
            }
        }
        function onImportCompleted(id,result) {
            if(root.shuttingDown || !root.profileActive || id!==root.importRequest
                || root.importSource!==root.source || root.importProfileGeneration!==root.profileGeneration) return;
            var paths=root.importPaths.slice();root.importRequest=-1;root.importing=false;root.importPaths=[];root.importSource=null;
            root.applyImportResult(root.plainData(result),paths);
        }
        function onCompleted(lane,id,data,failure) {
            if(root.shuttingDown || root.resetting || !root.profileActive) return;
            data=root.plainData(data);
            if(lane.indexOf("search-")===0){root.acceptCataloguePage(lane,id,data,failure);return;}
            if(lane==="playlist-page"){root.acceptPlaylistPage(id,data,failure);return;}
            if(lane==="song-album"){root.acceptSongAlbum(id,data,failure);return;}
            if(lane.indexOf("discover-")===0){root.acceptDiscovery(lane,id,data,failure);return;}
            if (lane==="browse" && id>=0 && id===root.browseRequest) {
                root.browseRequest=-1;root.browseError=failure;
                if (failure) {root.browsing=false;root.searchBuffer=[];return;}
                if(root.browseOperation==="catalogueSearch") {
                    root.browsing=false;root.onlineArtists=data.artists || [];root.onlineAlbums=data.albums || [];
                    root.catalogueNotice="";   // diagnostic slot only: Vinyl renders no catalogue sentence
                    return;
                }
                if (root.browseOperation==="search") {
                    if(root.pagedSearchSupported) root.acceptSearchPage(data);
                    else {root.results=Array.isArray(data) ? data : [];root.searchComplete=true;root.browsing=false;}
                    return;
                }
                root.browsing=false;
                if(root.validAlbum(data) && (data.id===root.browseValue || data.browseId===root.browseValue)) {root.shownEdition=root.normalize(data);root.shownDisc=0;root.refreshLibrary();root.editionSelected();root.albumOpened();}
                else root.browseError="The local album record is invalid.";
            } else if(lane==="queue" && id>=0 && id===root.queueRequest) {
                root.queueRequest=-1;
                var play=root.pendingCataloguePlay;root.pendingCataloguePlay=null;
                if(failure || !root.validAlbum(data) || (data.id!==root.queueAlbumId && data.browseId!==root.queueAlbumId)) root.browseError=failure || "The queued album is invalid.";
                else if(data.type==="Playlist"&&data.complete!==true)root.browseError="The full playlist could not be loaded.";
                else if(play) {
                    if(play.trackId && (!data.tracks[play.index] || data.tracks[play.index].id!==play.trackId))root.browseError="The playlist order changed. Open it again before playing.";
                    else if(play.shuffle)root.shuffleAlbum(data);else root.playAlbum(data,play.index<0 ? undefined : play.index);
                }
                else root.appendRows(root.playableRows(root.editionRows(root.normalize(data))),root.queueInsertNext);
                if(!play)root.dispatchNextEnqueue();

            }
        }
        function onProfileLeaving() { root.clearProfile(); }
        function onProfileEntered() { backend.profileScope=typeof VinylProfileScope!=="undefined" ? VinylProfileScope : "local-test";root.profileActive=true;if(!root.deferInitialRestore)root.restore();root.refreshLibrary(); }
        function onCheckpointRequested() { root.snapshot(); }
        function onShuttingDown() { root.shutdown(); }
    }
    Timer {
        objectName:"vinylProgressTimer"
        interval:5000;repeat:true
        running:!root.shuttingDown && !root.resetting && root.loaded && !root.paused
        onTriggered: {
            if(root.paused)return;
            root.activitySample();root.snapshot();
        }
    }
    Component.onCompleted: {if(!deferInitialRestore)restore();refreshLibrary();}
    Component.onDestruction: { cancelImport();cancelDiscovery();cancelCatalogueRequests();cancelPlaylistPage();if(source) source.cancel("browse");backend.shutdown(); }
}
