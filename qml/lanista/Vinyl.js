function commands() {
    return [
        {name:"vinyl.search", description:"Search the Vinyl music catalogue.",
            arguments:{mode:"required string: local or online", query:"required string: 2 to 160 characters",
                kind:"optional string: albums (default), artists or songs; local supports albums"},
            returns:"Request acceptance and search status. Poll vinyl.search-results."},
        {name:"vinyl.search-results", description:"Read a bounded page of current Vinyl search results.",
            arguments:{mode:"required string: local or online", query:"required string: expected search query",
                kind:"optional string: albums (default), artists or songs; local supports albums",
                offset:"optional integer: zero-based offset"},
            returns:"Status, result IDs and labels, nextOffset and providerHasMore."},
        {name:"vinyl.search-more", description:"Request the next provider page for the current online search.",
            arguments:{query:"required string: expected search query", kind:"required string: albums, artists or songs"},
            returns:"Request acceptance and status. Poll vinyl.search-results."},
        {name:"vinyl.open-album", description:"Open an album from the current Vinyl search results.",
            arguments:{mode:"required string: local or online", query:"required string: expected search query",
                albumId:"required string: album result ID"},
            returns:"Request acceptance and albumId. Poll vinyl.album for the selected edition."},
        {name:"vinyl.album", description:"Read the selected album and one disc's tracks during or after an album open.",
            arguments:{disc:"optional integer: zero-based disc index, defaults to current disc",
                offset:"optional integer: zero-based track offset"},
            returns:"Album request status, edition and disc identities, track IDs, and nextOffset."},
        {name:"vinyl.play-result", description:"Play or queue a song from the current online search.",
            arguments:{query:"required string: expected search query", trackId:"required string: song result ID",
                action:"required string: play, append or play-next"},
            returns:"Request acceptance and current Vinyl playback and queue summary."},
        {name:"vinyl.play-track", description:"Play or queue an exact track from the selected album edition.",
            arguments:{albumId:"required string: selected album ID", editionId:"required string: selected edition ID",
                disc:"required integer: zero-based disc index", index:"required integer: zero-based track index",
                trackId:"required string: expected track ID", action:"required string: play, append or play-next"},
            returns:"Request acceptance and current Vinyl playback and queue summary."},
        {name:"vinyl.queue", description:"Read Vinyl playback and a bounded queue page.",
            arguments:{offset:"optional integer: zero-based queue offset"},
            returns:"Playback state, active occurrence ID, duration, and queue occurrences with nextOffset."},
        {name:"vinyl.transport", description:"Control Vinyl playback against a current queue occurrence.",
            arguments:{action:"required string: pause, resume, seek, previous, next or play-occurrence",
                occurrenceId:"required string: active occurrence ID, or target ID for play-occurrence",
                seconds:"required finite number for seek: position in seconds"},
            returns:"Request acceptance and current Vinyl playback and queue summary."}
    ];
}

function failure(code, message) {
    return {error:code, message:message};
}

function invalid(message) {
    return failure("INVALID_ARGUMENT", message);
}

function stale(message) {
    return failure("STALE_TARGET", message);
}

function isId(value) {
    return typeof value === "string" && /^[A-Za-z0-9_:-]{1,1024}$/.test(value);
}

function label(value) {
    if (typeof value !== "string") return "";
    var trimmed = value.trim();
    if (/^(?:[A-Za-z]:[\\/]|[\\/])|(?:^|\s)(?:[A-Za-z]:[\\/]|\\\\|\w+:\/\/|file:|magnet:)/i.test(trimmed)) return "";
    return trimmed.slice(0, 160);
}

function offsetFor(args) {
    return args.offset === undefined ? 0 : args.offset;
}

function validIndex(value) {
    return Number.isInteger(value) && value >= 0 && value <= 10000;
}

function page(rows, offset, project) {
    var end = Math.min(rows.length, offset + 25);
    var items = [];
    for (var index = offset; index < end; ++index)
        items.push(project(rows[index], index));
    return {items:items, count:rows.length, nextOffset:end < rows.length ? end : null};
}

function playback(session) {
    var row = session.activeQueueRow;
    return {
        occurrenceId:row && isId(row.queueId) ? row.queueId : "",
        trackId:row && isId(row.trackId) ? row.trackId : "",
        index:session.queueIndex,
        count:session.queue.length,
        sourceState:session.sourceState,
        loaded:session.loaded,
        paused:session.paused,
        seekPending:session.seekPending,
        queueRequestPending:session.queueRequest >= 0,
        position:session.position,
        duration:session.duration,
        shuffle:session.shuffleEnabled,
        repeat:session.repeatMode
    };
}

function acceptedPlayback(session) {
    return {accepted:true, playback:playback(session)};
}

function currentSearch(session, mode, query) {
    return mode === "online" ? session.catalogueQuery === query
        : session.searchQuery === query && session.browseOperation === "search";
}

function searchStatus(session, mode, kind) {
    if (mode === "local") {
        if (session.browseError) return "failed";
        if (session.browsing) return "pending";
        return session.searchComplete ? "ready" : "unavailable";
    }
    if (session.catalogueRequests[kind]) return "pending";
    var result = session.cataloguePages[kind] || {};
    if (result.error) return "failed";
    return result.items ? "ready" : "unavailable";
}

function searchAction(world, session, command, args) {
    var mode = command === "vinyl.search-more" ? "online" : args.mode;
    var query = typeof args.query === "string" ? args.query.trim() : "";
    var kind = command === "vinyl.open-album" || args.kind === undefined ? "albums" : args.kind;
    if ((mode !== "online" && mode !== "local") || query.length < 2 || query.length > 160
            || /[\u0000-\u001f\u007f]/.test(query))
        return invalid("Use local or online mode and a query of 2 to 160 characters.");
    if (["albums", "artists", "songs"].indexOf(kind) < 0 || (mode === "local" && kind !== "albums"))
        return invalid("Use albums, artists or songs for online results, or albums for local results.");
    if (mode === "online" && session.source.catalogueSearchVersion !== 1)
        return failure("UNAVAILABLE", "Vinyl online catalogue paging is unavailable.");

    if (command === "vinyl.search") {
        if (world.pendingAlbumRoute || (session.browsing && session.browseOperation === "album"))
            return failure("BUSY", "An album is already opening.");
        if (mode === "online") session.searchCatalogue(query, kind, false);
        else session.search(query);
        var status = searchStatus(session, mode, kind);
        if (status === "failed" || status === "unavailable")
            return failure("REQUEST_REJECTED", "Vinyl could not start the search.");
        return {accepted:true, status:status};
    }

    if (!currentSearch(session, mode, query))
        return stale("That Vinyl search is no longer current.");
    var result = mode === "online" ? session.cataloguePages[kind] || {} : {};
    var hasMore = !!result.nextCursor && Object.keys(result.nextCursor).length > 0;
    if (command === "vinyl.search-more") {
        if (args.kind === undefined) return invalid("Pass an online result kind.");
        if (session.catalogueRequests[kind]) return failure("BUSY", "That result page is already loading.");
        if (!hasMore) return failure("UNAVAILABLE", "There is no further provider page.");
        session.requestCataloguePage(kind, true);
        var statusAfter = searchStatus(session, mode, kind);
        if (statusAfter === "failed" || statusAfter === "unavailable")
            return failure("REQUEST_REJECTED", "Vinyl could not request the next result page.");
        return {accepted:true, status:statusAfter};
    }

    var items = mode === "online" ? result.items || [] : session.results;
    if (command === "vinyl.open-album") {
        if (!isId(args.albumId)) return invalid("Pass an album result ID.");
        var album = items.find(function(item) { return item.id === args.albumId; });
        if (!album) return stale("That album is absent from the current search results.");
        if (world.pendingAlbumRoute || (session.browsing && session.browseOperation === "album"))
            return failure("BUSY", "An album is already opening.");
        world.openAlbum(album.id, "", album);
        if (!world.pendingAlbumRoute && (world.page !== "album" || session.shownAlbumId !== album.id))
            return failure("REQUEST_REJECTED", "Vinyl could not open that album.");
        return {accepted:true, albumId:album.id};
    }

    var offset = offsetFor(args);
    if (!validIndex(offset)) return invalid("Pass a nonnegative integer offset up to 10000.");
    var response = page(items, offset, function(item) {
        return {id:isId(item.id) ? item.id : "", title:label(item.title),
            artist:label(item.subtitle || (Array.isArray(item.artists) ? item.artists.join(" · ") : item.artist))};
    });
    response.status = searchStatus(session, mode, kind);
    response.providerHasMore = hasMore;
    return response;
}

function selectedAlbum(world, session, args) {
    var pending = world.pendingAlbumRoute;
    if (pending) return {status:"pending", albumId:isId(pending.openKey) ? pending.openKey : ""};
    if (session.browseOperation === "album" && session.browseError)
        return {status:"failed", albumId:isId(session.browseValue) ? session.browseValue : ""};
    var selected = session.shownEdition;
    if (world.page !== "album" || !isId(session.shownAlbumId) || !isId(selected.id))
        return {status:"unavailable"};
    var disc = args.disc === undefined ? session.shownDisc : args.disc;
    var offset = offsetFor(args);
    if (!validIndex(disc) || disc >= selected.discs.length || !validIndex(offset))
        return invalid("Pass an existing zero-based disc index and an offset up to 10000.");
    var response = page(selected.discs[disc], offset, function(track, index) {
        return {index:index, trackId:isId(track.id) ? track.id : "", title:label(track.title),
            seconds:track.seconds, available:track.available !== false};
    });
    response.status = "ready";
    response.albumId = session.shownAlbumId;
    response.editionId = selected.id;
    response.title = label(selected.title);
    response.artist = label(selected.artist);
    response.disc = disc;
    response.discCount = selected.discs.length;
    return response;
}

function playTrack(world, session, command, args) {
    if (!isId(args.trackId) || ["play", "append", "play-next"].indexOf(args.action) < 0)
        return invalid("Pass a track ID and choose play, append or play-next.");
    if (session.ephemeralTrailer || world.pendingAlbumRoute)
        return failure("BUSY", "Vinyl playback is currently reserved for another operation.");

    var row;
    var album;
    var trackIndex;
    if (command === "vinyl.play-result") {
        var query = typeof args.query === "string" ? args.query.trim() : "";
        if (query.length < 2 || query.length > 160)
            return invalid("Pass the expected online search query.");
        if (!currentSearch(session, "online", query))
            return stale("That Vinyl search is no longer current.");
        var results = session.cataloguePages.songs || {};
        var song = (results.items || []).find(function(item) { return item.id === args.trackId; });
        if (!song) return stale("That song is absent from the current search results.");
        album = (results.records || []).find(function(record) { return record.id === song.albumId; });
        if (album) {
            trackIndex = song.trackIndex;
            row = session.albumTrackRow(album, trackIndex);
        }
    } else {
        if (!isId(args.albumId) || !isId(args.editionId) || !validIndex(args.disc) || !validIndex(args.index))
            return invalid("Pass the selected album, edition, disc and track index.");
        if (world.page !== "album" || session.shownAlbumId !== args.albumId || session.shownEditionId !== args.editionId)
            return stale("The selected album edition has changed.");
        var disc = session.shownEdition.discs[args.disc];
        if (disc && disc[args.index]) row = session.rowFor(session.shownEdition, args.disc, args.index);
    }
    if (!row || row.trackId !== args.trackId || row.track.available === false)
        return stale("The exact track is no longer available.");
    if (args.action !== "play") {
        if (!session.appendRows([row], args.action === "play-next"))
            return failure("REQUEST_REJECTED", "Vinyl could not queue the track.");
    } else {
        var previous = session.activeQueueRow;
        if (command === "vinyl.play-result") {
            session.playAlbum(album, trackIndex);
        } else {
            session.selectDisc(args.disc);
            session.startQueue(args.index, false);
        }
        var current = session.activeQueueRow;
        var pending = session.queueRequest >= 0 && session.pendingCataloguePlay && session.queueAlbumId === row.albumId;
        if (!pending && (!current || current.trackId !== row.trackId
                || current.queueId === (previous && previous.queueId)))
            return failure("REQUEST_REJECTED", "Vinyl could not start that track.");
    }
    return acceptedPlayback(session);
}

function transport(session, args) {
    if (!isId(args.occurrenceId) || ["pause", "resume", "seek", "previous", "next", "play-occurrence"].indexOf(args.action) < 0)
        return invalid("Pass a supported transport action and occurrence ID.");
    if (args.action === "play-occurrence") {
        var index = session.queue.findIndex(function(row) { return row.queueId === args.occurrenceId; });
        if (index < 0) return stale("That queue occurrence is gone.");
        session.playQueue(index);
        if (!session.activeQueueRow || session.activeQueueRow.queueId !== args.occurrenceId)
            return failure("REQUEST_REJECTED", "Vinyl could not activate that queue occurrence.");
        return acceptedPlayback(session);
    }
    var current = session.activeQueueRow;
    if (!current || current.queueId !== args.occurrenceId)
        return stale("The active Vinyl queue occurrence has changed.");
    if (args.action === "seek") {
        if (typeof args.seconds !== "number" || !Number.isFinite(args.seconds) || args.seconds < 0)
            return invalid("Pass a finite nonnegative seek position in seconds.");
        if (!session.loaded || session.sourceState !== "playing" || session.duration <= 0)
            return failure("UNAVAILABLE", "The track is not ready to seek.");
        if (args.seconds > session.duration) return invalid("The seek position exceeds the track duration.");
        if (session.seekPending) return failure("BUSY", "An earlier seek is still pending.");
        session.seek(args.seconds);
    } else if (args.action === "previous" || args.action === "next") {
        var previous = args.action === "previous";
        if (previous ? !session.canPrevious : !session.canNext)
            return failure("UNAVAILABLE", "There is no track in that direction.");
        session.next(previous ? -1 : 1);
    } else {
        var pause = args.action === "pause";
        if (session.paused !== pause) session.togglePause();
    }
    return acceptedPlayback(session);
}

function run(win, command, args) {
    var world = win.vinylWorld;
    var session = world && world.session;
    if (!session || !win.vinylProfileActive || !world.canEnterVinyl)
        return failure("UNAVAILABLE", "Open Vinyl and wait for its active profile and session.");
    args = args || {};
    switch (command) {
    case "vinyl.search":
    case "vinyl.search-results":
    case "vinyl.search-more":
    case "vinyl.open-album":
        if (!session.source) return failure("UNAVAILABLE", "The Vinyl catalogue source is unavailable.");
        return searchAction(world, session, command, args);
    case "vinyl.album":
        return selectedAlbum(world, session, args);
    case "vinyl.play-result":
    case "vinyl.play-track":
        return playTrack(world, session, command, args);
    case "vinyl.queue":
        if (session.ephemeralTrailer) return failure("BUSY", "A Universe trailer is using the Vinyl player.");
        var offset = offsetFor(args);
        if (!validIndex(offset)) return invalid("Pass a nonnegative integer offset up to 10000.");
        var response = page(session.queue, offset, function(row, index) {
            return {index:index, occurrenceId:isId(row.queueId) ? row.queueId : "",
                trackId:isId(row.trackId) ? row.trackId : "", title:label(row.title),
                artist:label(row.artist), seconds:row.seconds};
        });
        response.playback = playback(session);
        return response;
    case "vinyl.transport":
        if (session.ephemeralTrailer) return failure("BUSY", "A Universe trailer is using the Vinyl player.");
        return transport(session, args);
    default:
        return failure("UNKNOWN_COMMAND", "Unknown Vinyl command.");
    }
}
