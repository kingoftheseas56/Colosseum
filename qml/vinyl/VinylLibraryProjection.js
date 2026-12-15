.pragma library

function values(source) {
    var result=[];
    for(var i=0;source && i<source.length;++i) result.push(source[i]);
    return result;
}
function occurrence(item) {
    var row=item && (item.row || item.ref);
    return row && row.albumId && row.editionId && row.trackId
        ? JSON.stringify([row.albumId,row.editionId,row.discIndex,row.trackIndex,row.trackId]) : "";
}
function providerRecording(item) {
    var row=item && item.row, track=row && row.track;
    if(!track) return "";
    var youtube=(row.edition || {}).origin==="youtube-music";
    var id=youtube ? track.videoId : row.trackId;
    return id ? JSON.stringify([youtube ? "youtube-music" : "local",id]) : "";
}
function positiveRecordings(state) {
    if(!state || state.ok!==true) return [];
    var snapshot;
    try { snapshot=JSON.parse(state.snapshot || "{}"); } catch(error) { return []; }
    return values(snapshot.entities).filter(function(entity) {
        return entity.kind==="recording" && entity.explicit && entity.explicit.feedback==="positive";
    }).map(function(entity) {
        var provider=entity.identity==="provider" ? entity : entity.explicit.providerFeedbackRef;
        return provider && provider.providerId && provider.itemId ? JSON.stringify([provider.providerId,provider.itemId]) : "";
    }).filter(function(key) { return !!key; });
}
function card(item,kind,action,extra) {
    return Object.assign({},item,{kind:kind,libraryItem:item,libraryAction:action},extra || {});
}

function downloadRecordingId(track) {
    const video = track && track.videoId;
    const audio = track && track.audioVideoId;
    const validId = /^[A-Za-z0-9_-]{11}$/;
    if (typeof video !== "string" || !validId.test(video)) return "";
    if (typeof audio === "string" && validId.test(audio)
        && !String(track.id || "").startsWith("ytm:video:")) return audio;
    return video;
}

function downloadCards(downloadedMusic) {
    var entries=[];
    values(downloadedMusic).forEach(function(entry,order) {
        if(!entry || entry.kind!=="music" || entry.available!==true
            || typeof entry.path!=="string" || !entry.path.trim()
            || typeof entry.addedAt!=="number" || !isFinite(entry.addedAt) || entry.addedAt<0) return;
        var music=entry.music || {}, album=music.album, index=music.trackIndex;
        if(!album || album.origin!=="youtube-music" || typeof album.id!=="string" || !album.id
            || typeof index!=="number" || !isFinite(index) || Math.floor(index)!==index
            || index<0 || !album.tracks || index>=album.tracks.length
            || typeof music.videoId!=="string" || !/^[A-Za-z0-9_-]{11}$/.test(music.videoId)) return;
        var track=album.tracks[index];
        if(!track || typeof track.id!=="string" || !track.id || track.available===false
            || downloadRecordingId(track)!==music.videoId) return;
        var owner={album:album,index:index};
        entries.push({at:entry.addedAt,order:order,item:{id:track.id,kind:"songs",title:track.title || "",
            artist:track.artist || values(track.artists || album.artists).join(", "),
            seconds:track.seconds,cover:album.cover || "",record:album,trackIndex:index,
            albumId:album.id,trackId:track.id,videoId:track.videoId,
            libraryAction:"openDownloadedSong",libraryItem:owner}});
    });
    entries.sort(function(a,b){return b.at-a.at || a.order-b.order;});
    return entries.map(function(entry){return entry.item;});
}

function historyCards(snapshot,songsByOccurrence) {
    if(!snapshot || snapshot.ok!==true || snapshot.enabled!==true)return [];
    var seen=new Set(), recent=[];
    // The native snapshot orders qualified deltas newest first, even after a
    // shorter unqualified replay. Same recording on multiple releases is one card.
    values(snapshot.chronology).forEach(function(entry) {
        if(!entry || entry.kind!=="music")return;
        var key;
        try { key=JSON.parse(entry.id); } catch(error) { return; }
        if(!Array.isArray(key) || key.length!==5 || !key[0] || !key[1] || !key[4])return;
        var song=songsByOccurrence.get(entry.id);
        var video=/^[A-Za-z0-9_-]{11}$/.test(entry.videoId || "") ? entry.videoId : "";
        var identity=video ? JSON.stringify(["youtube-music",video])
            : (providerRecording(song) || JSON.stringify(["local",key[4]]));
        if(seen.has(identity))return;
        seen.add(identity);
        if(song && !song.unavailable) {
            recent.push(card(song,"songs","openSong",{recentlyPlayed:true}));
            return;
        }
        var online=entry.origin==="youtube-music" || !!video;
        var artist=entry.artist || "", artists=artist ? [artist] : [];
        var title=entry.title || qsTr("Untitled track"), cover=entry.cover || "";
        var track={id:key[4],title:title,artist:artist,artists:artists,videoId:video,
            audioVideoId:entry.audioVideoId || "",localPath:entry.localPath || "",seconds:Number(entry.seconds) || 0};
        var record={id:key[0],origin:online ? "youtube-music" : "local",browseId:entry.browseId || "",
            title:entry.albumTitle || title,artists:artists,cover:cover,tracks:[track],historyPreview:true};
        if(key[1]!==key[0])record.editions=[{id:key[1],tracks:[track]}];
        recent.push({id:entry.id,kind:"songs",title:title,artist:artist,cover:cover,record:record,
            trackIndex:0,albumId:key[0],editionId:key[1],trackId:key[4],recentlyPlayed:true,
            unavailable:online ? !video && !track.localPath : !track.localPath,
            destination:{kind:"song"}});
    });
    return recent;
}

// Inputs are existing owner projections, already bound to the current profile:
// personalLibrary.homeCollections/availableSongs, session.feedbackState(), and
// recommendationService.libraryHistorySnapshot (newest-first qualified plays),
// and DownloadStore.downloadedMusic(currentProfileScope).
// Dispatch stays with the caller: openPlaylist takes libraryItem.id; the other
// named PersonalLibraryData methods take libraryItem itself.
function project(personalLibrary,feedbackState,historySnapshot,downloadedMusic) {
    var personalEnabled=personalLibrary && personalLibrary.personalEnabled!==false;
    var owned=personalEnabled && personalLibrary.homeCollections || {};
    var songs=personalEnabled ? values(personalLibrary.availableSongs).concat(values(owned.songs)) : [];
    var positive=new Set(personalEnabled ? positiveRecordings(feedbackState) : []), seen={}, liked=[];
    var songsByOccurrence=new Map();
    songs.forEach(function(song) {
        var id=occurrence(song);
        // Match Array.find's first occurrence when saved/available rows overlap.
        if(!songsByOccurrence.has(id))songsByOccurrence.set(id,song);
        var key=providerRecording(song);
        if(key && positive.has(key) && !seen[key]) {
            seen[key]=true;liked.push(card(song,"songs","openSong"));
        }
    });
    var rows=[
        {key:"playlists",title:qsTr("Playlists"),items:values(owned.playlists).map(function(item){return card(item,"playlists","openPlaylist");})},
        {key:"recently-played",title:qsTr("Recently played"),items:historyCards(historySnapshot,songsByOccurrence)},
        {key:"saved-albums",title:qsTr("Saved albums"),items:values(owned.albums).map(function(item){return card(item,"albums","activateAlbum");})},
        {key:"saved-songs",title:qsTr("Saved songs"),items:values(owned.songs).map(function(item){return card(item,"songs","openSong");})},
        {key:"liked-songs",title:qsTr("Liked songs"),items:liked},
        {key:"followed-artists",title:qsTr("Followed artists"),items:values(owned.artists).map(function(item){return card(item,"artists","activateArtist");})},
        {key:"downloads",title:qsTr("Downloads"),items:personalEnabled ? downloadCards(downloadedMusic) : []}
    ];
    return rows.filter(function(row){return row.items.length>0;});
}

// Keep each owner's action payload. A song can be both saved and downloaded,
// and the Downloads filter must still dispatch the local copy.
function libraryGrid(rows) {
    const unique = new Map(), totals = {};
    const order = ["recently-played", "playlists", "saved-albums", "saved-songs",
                   "liked-songs", "followed-artists", "downloads"];
    for (const key of order) {
        const row = rows.find(r => r.key === key);
        if (!row) continue;
        const state = key === "saved-albums" || key === "saved-songs" ? "saved" : key;
        for (let i = 0; i < row.items.length; ++i) {
            const item = row.items[i];
            const track = (item.row || {}).track || ((item.record || {}).tracks || [])[item.trackIndex] || {};
            const video = item.videoId || track.videoId;
            const id = item.kind === "songs" && video ? "ytm:" + video
                     : item.kind === "songs" ? occurrence(item) || item.id : item.id;
            const identity = JSON.stringify([item.kind, id || [key,i]]);
            const variant = {identity, entry:item, row, position:i};
            if (!unique.has(identity)) unique.set(identity, {first:variant, states:{}});
            const record = unique.get(identity);
            if (!record.states[state]) {
                record.states[state] = variant;
                totals[state] = (totals[state] || 0) + 1;
            }
        }
    }
    totals[""] = unique.size;
    return {entries:Array.from(unique.values()), totals};
}

function filterGrid(entries, state, kind, query, sort) {
    const needle = query.trim().toLowerCase();
    const result = [];
    for (const record of entries) {
        const variant = state ? record.states[state] : record.first;
        if (!variant) continue;
        const item = variant.entry;
        if (kind && item.kind !== kind) continue;
        if (needle && ![item.title, item.name, item.artist, item.subtitle, item.albumTitle,
                        (item.record || {}).title, (item.album || {}).title, item.artists]
                       .join(" ").toLowerCase().includes(needle)) continue;
        result.push(variant);
    }
    if (sort === "recent" && state) result.sort((a,b) => a.row === b.row ? a.position-b.position
                                                      : a.row.key.localeCompare(b.row.key));
    if (sort === "az" || sort === "artist") {
        const title = item => String(item.title || item.name || "");
        const artist = item => String(item.artist || (item.kind === "artists" ? title(item) : item.subtitle) || "");
        result.sort((a,b) => (sort === "artist" ? artist(a.entry).localeCompare(artist(b.entry)) : 0)
                              || title(a.entry).localeCompare(title(b.entry)));
    }
    return result;
}
