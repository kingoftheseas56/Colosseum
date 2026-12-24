.pragma library
.import "BiblioApi.js" as Biblio
.import "AudiobookFlowData.js" as FlowData

function pairFor(book) {
    var key = book.pairKey || Biblio.pairKey(book.title, FlowData.authorFor(book));
    return /^[^|]+\|[^|]+$/.test(key) ? key : "";
}

function findWork(catalogue, book, pairKey) {
    if (!catalogue) return {};
    if (book.audiobookWorkId) return catalogue.work(book.audiobookWorkId) || {};
    if (!pairKey || !book.title) return {};
    var candidates = catalogue.search(book.title, 12) || [];
    var exact = [];
    for (var i = 0; i < candidates.length; ++i) {
        var candidate = candidates[i];
        if (Biblio.pairKey(candidate.title, "") !== Biblio.pairKey(book.title, "")) continue;
        var work = catalogue.work(candidate.id || candidate.workId) || {};
        if (FlowData.pairFor(work) === pairKey) exact.push(work);
    }
    return exact.length === 1 ? exact[0] : {};
}

function vaultSeriesKey(name) {
    return String(name || "").trim().toLowerCase().replace(/^the\s+/, "").replace(/\s+/g, " ");
}

function vaultPersonKey(name) {
    return Biblio.pairKey("", name).slice(1).replace(/(?:\b[a-z] ){1,}(?=[a-z]\b)/g, function(initials) {
        return initials.replace(/ /g, "");
    });
}

function findVaultWork(catalogue, copy) {
    var evidence = copy && copy.workEvidence;
    if (!catalogue || !evidence || evidence.suppressed || !evidence.title
            || !evidence.author && !(evidence.series && evidence.number)) return {};
    var titleKey = Biblio.pairKey(evidence.title, "");
    if (titleKey === "|") return {};
    var authorKey = vaultPersonKey(evidence.author);
    var seriesKey = vaultSeriesKey(evidence.series);
    var candidates = catalogue.search(evidence.title, 24) || [];
    var seen = new Set();
    var matches = [];
    for (var i = 0; i < candidates.length; ++i) {
        var candidate = candidates[i];
        var id = candidate.id || candidate.workId;
        if (!id || seen.has(id) || Biblio.pairKey(candidate.title, "") !== titleKey) continue;
        seen.add(id);
        var work = catalogue.work(id) || {};
        // Wait for every exact-title contender before adopting a unique work.
        if ((!work.id && !work.workId) && typeof catalogue.remoteQueryState === "function") {
            var state = catalogue.remoteQueryState("work", [id]);
            if (state && !state.cached) return {};
        }
        if (Biblio.pairKey(work.title, "") !== titleKey) continue;
        var authors = FlowData.names(work.authors);
        var authorMatches = authorKey && authors.some(function(author) { return vaultPersonKey(author) === authorKey; });
        if (authorKey && authors.length && !authorMatches) continue;
        var series = work.series || [];
        var membership = seriesKey && Number(evidence.number) > 0 && Array.prototype.find.call(series, function(item) {
            return vaultSeriesKey(item.name) === seriesKey
                && Number(item.numberText || item.number_text) === Number(evidence.number);
        });
        if (!authorMatches && !membership) continue;
        matches.push(membership ? Object.assign({}, work, {
            series: [membership].concat(Array.prototype.filter.call(series, function(item) {
                return item.id !== membership.id;
            }))
        }) : work);
    }
    return matches.length === 1 ? matches[0] : {};
}

function vaultCopiesForWork(catalogue, library, work) {
    var workId = work.id || work.workId;
    if (!workId || !library || typeof library.audiobookCopiesForTitle !== "function") return [];
    return Array.prototype.slice.call(library.audiobookCopiesForTitle(work.title) || []).filter(function(copy) {
        var matched = findVaultWork(catalogue, copy);
        return (matched.id || matched.workId) === workId;
    }).sort(function(a, b) {
        return Number(!!b.available) - Number(!!a.available)
            || Number(!!a.workEvidence.part) - Number(!!b.workEvidence.part);
    });
}

function vaultCoverSources(work, copy, localCover) {
    var evidence = (copy || {}).workEvidence || {};
    var art = new Set();
    // A shelf route can also carry catalogue art. Only the original local asset
    // may bypass the current recording compatibility check.
    if (/^(file:|image:\/\/|qrc:)/i.test(localCover || "")) art.add(localCover);
    if (evidence.suppressed) return Array.from(art);
    var narrator = vaultPersonKey(evidence.narrator);
    var graphicAudio = evidence.edition === "GraphicAudio";
    Array.prototype.forEach.call((work || {}).recordings || [], function(recording) {
        var names = FlowData.names(recording.narrators);
        var sameNarrator = !graphicAudio && narrator && !recording.dramatized && names.length === 1
            && vaultPersonKey(names[0]) === narrator;
        var samePublisher = graphicAudio && recording.dramatized && /graphic[\s_-]*audio/i.test(recording.publisher || "");
        if ((sameNarrator || samePublisher) && recording.coverUrl) art.add(recording.coverUrl);
    });
    return Array.from(art);
}

function vaultRecordingFacts(work, copy) {
    var evidence = copy.workEvidence || {};
    return {
        recordingKey: copy.recordingKey, local: !!copy.available,
        narrators: evidence.narrator ? [evidence.narrator] : [],
        coverUrl: vaultCoverSources(work, copy)[0] || ""
    };
}

function withPartNumber(recording) {
    var pattern = /(?:^|[^a-z0-9])part[\s_-]+([1-9]\d?)(?=$|[^a-z0-9])/i;
    var part = pattern.exec(recording.title || "") || pattern.exec(recording.sourceRef || "");
    return Object.assign({}, recording, { partNumber: part ? part[1] : "" });
}

// `streams` (optional) adds recordings that play from their torrent; those are never chosen on their own.
function describe(catalogue, downloads, book, pairing, streams) {
    book = book || {};
    pairing = pairing || {};
    var suppliedPair = pairFor(book);
    var work = findWork(catalogue, book, suppliedPair);
    var pairKey = pairing.pairKey || suppliedPair || FlowData.pairFor(work);
    var workId = work.id || book.audiobookWorkId || "";
    var recordings = (pairKey && downloads && downloads.recordingsForWork
        ? Array.prototype.slice.call(downloads.recordingsForWork(pairKey) || []) : []).filter(function(row) {
        return !row.bundle && !row.missing && (!row.workId || !workId || row.workId === workId)
            && downloads.isDownloaded(row.recordingKey);
    }).map(withPartNumber);
    var streamed = (pairKey && streams ? Array.prototype.slice.call(streams.recordingsForWork(pairKey) || []) : [])
        .filter(function(row) {
            return (!row.workId || !workId || row.workId === workId)
                && !recordings.some(function(own) { return own.recordingKey === row.recordingKey; });
        }).map(withPartNumber);
    var owned = recordings.length;
    recordings = recordings.concat(streamed);
    var local = recordings.find(function(row) { return row.recordingKey === pairing.recordingKey; });
    if (!local && pairKey && downloads && downloads.resolveRecordingKey) {
        var preferred = downloads.resolveRecordingKey(pairKey);
        local = recordings.find(function(row) { return row.recordingKey === preferred; });
    }
    var editions = work.recordings || [];
    var edition = local && editions.find(function(row) { return row.id === local.audiosiloRecordingId; });
    edition = edition || editions[0] || {};
    return {
        workId: workId, pairKey: pairKey,
        recordingKey: local ? local.recordingKey : "",
        recordingId: edition.id || "",
        coverUrl: work.coverUrl || edition.coverUrl || "",
        runtimeMin: edition.runtimeMin || 0,
        narrators: FlowData.names(edition.narrators || (local && local.narrators)).join(" & "),
        recordings: recordings,
        needsChoice: !local && (streamed.length > 0 || owned > 1)
    };
}

function ownedEbook(audio, rows) {
    if (!audio || audio.bundle) return null;
    var pairKey = pairFor(audio);
    if (!pairKey) return null;
    return Array.prototype.slice.call(rows || []).find(function(row) {
        return row.path && !row.missing && pairFor(row) === pairKey
            && (!row.audiobookWorkId || !audio.workId || row.audiobookWorkId === audio.workId);
    }) || null;
}
