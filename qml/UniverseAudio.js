.pragma library
.import "UniverseContentApi.js" as ContentApi

function slugFor(name) {
    return String(name || "").normalize("NFD").toLowerCase().replace(/[\u0300-\u036f]/g, "")
        .replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
}

function list(value) { return Array.isArray(value) ? value : []; }
function names(value) { return list(value).filter(function(name) { return typeof name === "string" && name.trim(); }); }
function httpsUrl(value) {
    return /^https:\/\/[a-z0-9][a-z0-9.-]*(?::[0-9]+)?(?:[/?#][^\s\\]*)?$/i.test(value || "") ? value : "";
}
function validId(value, pattern) {
    return typeof value === "string" && pattern.test(value) ? value : "";
}

function englishTitle(row) {
    return typeof row.englishTitle === "string" ? row.englishTitle.trim() : "";
}

function musicSourceConfirmed(row, id) {
    const check = row.availability;
    return !!id && !!check && check.provider === "youtube-music"
        && check.identity === id && check.sourceId === id
        && /^\d{4}-\d{2}-\d{2}$/.test(check.checkedOn || "");
}

function isEnglishRecording(row) {
    if (!row || !englishTitle(row) || !/^(?:en(?:[-_][a-z]{2})?|english)$/i.test(row.language || "")) return false;
    const workId = validId(row.workId, /^[a-zA-Z0-9:_-]{1,200}$/);
    const recordingId = validId(row.recordingId, /^[a-zA-Z0-9:_-]{1,200}$/);
    const url = /^https:\/\/meta\.audiosilo\.app\/(?:api\/v1\/)?works\/([a-zA-Z0-9:_-]+)\/?(?:#recording-([a-zA-Z0-9:_-]+))?$/
        .exec(row.audioSiloUrl || "");
    return !!workId && !!recordingId && !!url && url[1] === workId && (!url[2] || url[2] === recordingId);
}

function isScreenRecording(row) {
    return !!englishTitle(row) && /^tt\d{7,}$/.test(row.screenWorkId || "");
}

function hasAlbumIdentity(row) {
    return musicSourceConfirmed(row, validId(row.youtubeMusicBrowseId, /^MPREb_[a-zA-Z0-9_-]+$/));
}

function isUnavailable(row) {
    return row.availableIn === false
        || /^(?:unavailable|restricted)(?:$|-)/.test(row.availability?.status || row.availabilityStatus || "");
}

function hasAlbum(row) {
    return hasAlbumIdentity(row) && !isUnavailable(row);
}

function hasVideo(row) {
    return !isUnavailable(row)
        && musicSourceConfirmed(row, validId(row.youtubeVideoId, /^[a-zA-Z0-9_-]{11}$/));
}

function song(row, parent, id, title, subtitle) {
    if (!title || !hasVideo(row)) return null;
    const videoId = row.youtubeVideoId;
    return {
        key: "music:" + id, medium: "music", title: title, subtitle: subtitle,
        artists: names(row.artists || parent.artists || parent.composers),
        cover: httpsUrl(row.coverUrl || parent.coverUrl),
        videoId: videoId, listenUrl: "https://www.youtube.com/watch?v=" + videoId
    };
}

function audioShelves(document, includeUnavailable) {
    const books = [], albums = [], unavailable = [], tracks = [], openings = [], endings = [];
    for (const row of list(document.audiobooks)) {
        if (!row || !row.id || !isEnglishRecording(row)) continue;
        const narrators = names(row.narrators);
        books.push({
            key: "audiobook:" + row.id, medium: "audiobook", title: englishTitle(row),
            subtitle: narrators.length ? narrators.join(", ") : names(row.authors).join(", "),
            cover: httpsUrl(row.coverUrl), workId: row.workId, recordingId: row.recordingId
        });
    }
    for (const row of list(document.soundtrackReleases)) {
        if (!row || !row.id || !isScreenRecording(row)) continue;
        const albumIdentified = hasAlbumIdentity(row);
        const albumAvailable = hasAlbum(row);
        const browseId = row.youtubeMusicBrowseId;
        const albumTracks = list(row.tracks).filter(Boolean)
            .map(function(track, index) {
                const item = song(track, { artists: row.artists || row.composers, coverUrl: row.coverUrl },
                    "score:" + row.id + ":" + index, englishTitle(track), englishTitle(row));
                if (item) return item;
                if (includeUnavailable && albumIdentified)
                    return { title: englishTitle(track) || track.title, unavailable: isUnavailable(track) };
                return null;
            }).filter(Boolean);
        if (albumAvailable || (includeUnavailable && albumIdentified)) {
            const status = albumAvailable
                ? (row.availability.status === "partially-restricted" ? "Some tracks restricted" : "")
                : (row.availability.region === "IN" ? "Playback unavailable in India" : "Playback restricted");
            const destination = albumAvailable ? albums : unavailable;
            destination.push({
                key: "music:album:" + row.id, medium: "music", title: englishTitle(row),
                subtitle: [row.screenWorkEnglishTitle, names(row.artists || row.composers).join(", ")].filter(Boolean).join(" · "),
                cover: httpsUrl(row.coverUrl), browseId: albumAvailable ? browseId : "",
                listenUrl: albumAvailable ? "https://music.youtube.com/browse/" + browseId : "",
                tracks: albumTracks, status: status, resolved: albumAvailable
            });
        } else if (!albumIdentified) {
            const individual = song(row, row, "score:" + row.id, englishTitle(row), row.screenWorkEnglishTitle);
            if (individual) tracks.push(individual);
            tracks.push.apply(tracks, albumTracks);
        }
    }
    for (const row of list(document.themes)) {
        if (!row || !row.id || !isScreenRecording(row)
                || (row.role !== "opening" && row.role !== "ending")) continue;
        const versions = list(row.versions).filter(Boolean);
        const destination = row.role === "opening" ? openings : endings;
        const subtitle = [row.screenWorkEnglishTitle, names(row.artists).join(", ")].filter(Boolean).join(" · ");
        for (const [index, version] of (versions.length ? versions : [row]).entries()) {
            const title = version.edit ? englishTitle(row) + " (" + version.edit + ")" : englishTitle(row);
            const item = song(version, row, row.role + ":" + row.id + ":" + index, title, subtitle);
            if (item) destination.push(Object.assign(item, { startWithVideo: true }));
        }
    }
    return [
        { key: "audiobooks", kind: "audiobook", title: "Audiobooks", runs: [{ label: "", works: books }] },
        { key: "music", kind: "music", title: "Music", runs: [
            { label: "Soundtracks", works: albums }, { label: "Soundtrack tracks", works: tracks },
            { label: "Openings", works: openings }, { label: "Endings", works: endings },
            { label: "Restricted soundtracks", works: unavailable }
        ] }
    ].map(function(shelf) {
        shelf.runs = shelf.runs.filter(function(run) { return run.works.length > 0; });
        return shelf;
    }).filter(function(shelf) { return shelf.runs.length > 0; });
}

function shelvesFor(name, musicAvailable) {
    const slug = slugFor(name);
    const shelves = slug ? audioShelves(ContentApi.document("audio-" + slug)) : [];
    return musicAvailable === false ? shelves.filter(shelf => shelf.kind !== "music") : shelves;
}

function vinylItem(item) {
    if (!item || (item.medium !== "music" && item.medium !== "clip") || item.resolved === false) return null;
    const clip = item.medium === "clip" || item.startWithVideo === true;
    if (!clip && item.browseId)
        return { destination: { kind: "album", provider: "youtube-music", providerId: item.browseId } };
    const videoId = clip ? validId(item.videoId, /^[a-zA-Z0-9_-]{11}$/) : item.videoId;
    if (!videoId) return null;
    const artists = names(item.artists || [item.artist]);
    const id = "ytm:song:" + videoId;
    return {
        destination: { kind: "song", provider: "youtube-music", providerId: videoId },
        trackIndex: 0,
        playOnOpen: true,
        startWithVideo: clip,
        record: {
            id: id, type: "Song", origin: "youtube-music", title: item.title, artists: artists,
            universeClipVideoId: clip ? videoId : "",
            cover: item.cover,
            tracks: [{ id: id, videoId: videoId, title: item.title, artists: artists, available: true }]
        }
    };
}
