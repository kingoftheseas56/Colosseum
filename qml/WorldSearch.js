// WorldSearch.js — live search adapters for the non-Biblio worlds. Each returns a uniform result
// shape the generic SearchSurface renders: { cover, title, subtitle, data }. `data` is what the host
// routes to the world's detail (manga → a title string for MangaSeries; theatre → the Cinemeta meta).
//   • Theatre → the IMDb catalogue or Cinemeta, plus every installed extension that offers search
//   • Tankoban → AniList GraphQL (manga) + the local SQLite catalogue (comics)
.pragma library
.import "CatalogDelivery.js" as CatalogDelivery
.import "AddonClient.js" as AddonClient
.import "ExplicitContentPolicy.js" as ExplicitPolicy

var REQUEST_TIMEOUT_MS = 15000;

// stable failure marker: a provider that never answered (HTTP/JSON failure) is NOT an
// empty result set. Transports pass it as the 2nd callback arg; older callers that
// ignore the error arg keep working unchanged.
var PROVIDER_UNAVAILABLE = "provider unavailable";

function noopCancel() {}

function reqJson(url, done) {
    var xhr = new XMLHttpRequest();
    var settled = false;
    function finish(value, error) {
        if (settled) return;
        settled = true;
        done(value, error);
    }
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        if (xhr.status < 200 || xhr.status >= 300) { finish(null, PROVIDER_UNAVAILABLE); return; }
        try { finish(JSON.parse(xhr.responseText), ""); } catch (e) { finish(null, PROVIDER_UNAVAILABLE); }
    };
    xhr.onerror = function() { finish(null, PROVIDER_UNAVAILABLE); };
    xhr.ontimeout = function() { finish(null, PROVIDER_UNAVAILABLE); };
    xhr.open("GET", url);
    xhr.timeout = REQUEST_TIMEOUT_MS;
    xhr.send();
    return function() {
        if (settled) return;
        settled = true;
        try { xhr.abort(); } catch (e) {}
    };
}

// ── Theatre: Cinemeta movie + series search ──
var CINEMETA = "https://v3-cinemeta.strem.io";

function metahubPoster(meta) {
    if (meta.poster) return String(meta.poster).replace("/poster/small/", "/poster/medium/");
    if (meta.id) return "https://live.metahub.space/poster/medium/" + meta.id + "/img";
    return "";
}
function metahubBackdrop(meta) {
    if (meta.background) return meta.background;
    if (meta.id) return "https://live.metahub.space/background/medium/" + meta.id + "/img";
    return "";
}

// one Cinemeta meta → the rich result shape (Harbor-style: kind · year · ★rating, backdrop, synopsis)
function mapTheatre(meta) {
    var kind = meta.type === "series" ? "Series" : "Movie";
    var bits = [kind];
    if (meta.releaseInfo) bits.push(String(meta.releaseInfo));
    if (meta.imdbRating) bits.push("★ " + meta.imdbRating);
    return {
        cover: metahubPoster(meta),
        title: meta.name || meta.title || "Untitled",
        subtitle: kind + (meta.releaseInfo ? "  ·  " + meta.releaseInfo : ""),
        meta: bits.join("   ·   "),
        synopsis: meta.description || "",
        backdrop: metahubBackdrop(meta),
        group: meta.type === "series" ? "Series" : "Movies",
        runtime: meta.runtime,
        votes: meta.votes ?? meta.popularity,
        rating: meta.imdbRating,
        data: meta
    };
}

// ── Top-match scoring, shared by every lane (Theatre AND Tankoban) ──
// Normalizes case / punctuation / leading articles, then tiers: exact > starts-with >
// whole-word inside > substring. Ties break on the source's OWN relevance rank (each lane's
// index), so a series Cinemeta ranked #1 no longer loses to movie #9 just because the movie
// lane was concatenated first. All-zero scores keep the original order (no fake hero shuffle).
function normTitle(s) {
    s = String(s || "").toLowerCase();
    s = s.replace(/[^a-z0-9 ]+/g, " ").replace(/\s+/g, " ").trim();
    return s.replace(/^(the|a|an) /, "");
}
function scoreTitle(query, title) {
    var q = normTitle(query), t = normTitle(title);
    if (!q.length || !t.length) return 0;
    if (t === q) return 400;
    if (t.indexOf(q) === 0) return 300;
    if ((" " + t + " ").indexOf(" " + q + " ") >= 0) return 200;
    if (t.indexOf(q) >= 0) return 100;
    return 0;
}
function pickTopMatch(query, all) {
    var bestIdx = -1, best = 0;
    for (var i = 0; i < all.length; i++) {
        var sc = scoreTitle(query, all[i].title);
        if (sc <= 0) continue;
        // same-tier ties (e.g. "dune" = the 2021 film AND the 2000 miniseries, both exact)
        // break on IMDb rating first — the popular one is what the user meant — then on the
        // source's own lane rank.
        var rating = parseFloat(all[i].data && all[i].data.imdbRating) || 0;
        var s = sc * 1000 + rating * 10 - (all[i].rank !== undefined ? all[i].rank : i);
        if (s > best) { best = s; bestIdx = i; }
    }
    if (bestIdx > 0) all.unshift(all.splice(bestIdx, 1)[0]);
    return all;
}

// Release years qualify Theatre results; they are not words in a title (WT-07).
// "Title 2020" / "Title (2020)" ranks exact-year rows first, adjacent years second, the rest
// last, with the existing title scoring leading each group. Numeric titles stay literal when
// the complete query already matches one ("Blade Runner 2049", "1917"). Every input row is
// kept; only order changes.
function pickTheatreTopMatch(query, all) {
    var match = String(query || "").trim().match(/^(.*?)\s*(?:\((19\d{2}|20\d{2})\)|\s+(19\d{2}|20\d{2}))$/);
    if (!match || !normTitle(match[1]).length
            || all.some(function(row) { return normTitle(row.title) === normTitle(query); }))
        return pickTopMatch(query, all);
    var year = Number(match[2] || match[3]);
    var exactYear = [], adjacentYear = [], otherYears = [];
    all.forEach(function(row) {
        var rowYear = parseInt(row.data && row.data.releaseInfo, 10);
        if (rowYear === year) exactYear.push(row);
        else if (Math.abs(rowYear - year) === 1) adjacentYear.push(row);
        else otherYears.push(row);
    });
    return pickTopMatch(match[1], exactYear)
            .concat(pickTopMatch(match[1], adjacentYear))
            .concat(pickTopMatch(match[1], otherYears));
}

function searchTheatre(query, done) {
    if (!query || query.trim().length < 2) { done([], ""); return noopCancel; }
    var q = encodeURIComponent(query.trim());
    var out = { movie: [], series: [] }, pending = 2, failures = 0;
    var cancelled = false, handles = [];
    function cancel() {
        if (cancelled) return;
        cancelled = true;
        handles.forEach(function(h) { if (h) h(); });
        handles = [];
    }
    function finish() {
        if (cancelled) return;
        pending -= 1;
        if (pending > 0) return;
        var mapLane = function(lane) {
            return lane.map(function(m, i) { var r = mapTheatre(m); r.rank = i; return r; });
        };
        var all = pickTheatreTopMatch(query, mapLane(out.movie).concat(mapLane(out.series)));
        // Show the list IMMEDIATELY — the old code held every result hostage behind a third,
        // serial /meta/ call for the hero's synopsis. Now the grid paints as soon as both
        // catalogs answer, and the hero enriches in a second done() pass when it lands.
        // One failed lane is a PARTIAL result: healthy rows + failure state, not zero results.
        if (cancelled) return;
        done(all, failures > 0 ? PROVIDER_UNAVAILABLE : "");
        if (all.length === 0) return;
        var top = all[0], m = top.data;
        handles.push(reqJson(CINEMETA + "/meta/" + (m.type || "movie") + "/" + m.id + ".json", function(mj) {
            if (cancelled || !mj || !mj.meta) return;
            var f = mj.meta, kind = (m.type === "series" ? "Series" : "Movie");
            var enriched = {};
            for (var k in top) enriched[k] = top[k];
            if (f.description) enriched.synopsis = f.description;
            var bits = [kind];
            if (f.releaseInfo || m.releaseInfo) bits.push(String(f.releaseInfo || m.releaseInfo));
            if (f.imdbRating) bits.push("★ " + f.imdbRating);
            enriched.meta = bits.join("   ·   ");
            enriched.runtime = f.runtime || top.runtime;
            enriched.rating = f.imdbRating || top.rating;
            if (f.background && !enriched.backdrop) enriched.backdrop = f.background;
            var all2 = all.slice();
            all2[0] = enriched;
            // the enrichment pass must carry the SAME failure truth as the first pass —
            // a lane that failed earlier stays failed; success here must not clear it.
            done(all2, failures > 0 ? PROVIDER_UNAVAILABLE : "");
        }));
    }
    handles.push(reqJson(CINEMETA + "/catalog/movie/top/search=" + q + ".json", function(j, error) {
        if (cancelled) return;
        if (error) failures += 1;
        out.movie = (j && j.metas ? j.metas : []).slice(0, 16).map(function(m) { m.type = "movie"; return m; });
        finish();
    }));
    handles.push(reqJson(CINEMETA + "/catalog/series/top/search=" + q + ".json", function(j, error) {
        if (cancelled) return;
        if (error) failures += 1;
        out.series = (j && j.metas ? j.metas : []).slice(0, 16).map(function(m) { m.type = "series"; return m; });
        finish();
    }));
    return cancel;
}

// ── Theatre: installed extensions' own search, merged into the house results ──
function mapExtensionResult(meta, catalogType) {
    var copy = {};
    for (var k in meta) copy[k] = meta[k];
    copy.id = String(meta.id || meta.imdb_id || "");
    copy.type = /movie/i.test(meta.type || catalogType) ? "movie" : "series";
    if (!copy.releaseInfo && copy.year) copy.releaseInfo = String(copy.year);
    // Anime extensions put their own score in imdbRating; only an IMDb title may be labelled IMDb.
    if (!/^tt\d/.test(copy.id) || !(Number(copy.imdbRating) > 0)) delete copy.imdbRating;
    var row = mapTheatre(copy);
    row.votes = undefined;   // an extension's popularity is not on the house's vote scale
    if (!/^tt\d/.test(copy.id)) {   // Metahub only has art for IMDb ids
        row.cover = meta.poster || "";
        row.backdrop = meta.background || "";
    }
    return row;
}
function sameTheatreTitle(a, b) {
    if (a.data.id === b.data.id) return true;
    var imdbA = /^tt\d/.test(a.data.id) ? a.data.id : a.data.imdb_id;
    var imdbB = /^tt\d/.test(b.data.id) ? b.data.id : b.data.imdb_id;
    if (imdbA && imdbB) return imdbA === imdbB;
    var year = parseInt(a.data.releaseInfo, 10);
    return a.group === b.group && year > 0 && year === parseInt(b.data.releaseInfo, 10)
        && normTitle(a.title).length > 0 && normTitle(a.title) === normTitle(b.title);
}
// House rows keep their order. A new title goes below the last row that matches the query as well
// as it does, so an obscure special never lands above a well-known film.
function mergeExtensionRows(query, houseRows, extensionRows) {
    var merged = houseRows.slice();
    extensionRows.forEach(function(row) {
        if (merged.some(function(other) { return sameTheatreTitle(other, row); })) return;
        var score = scoreTitle(query, row.title);
        var at = merged.length;
        while (at > 0 && scoreTitle(query, merged[at - 1].title) < score) at--;
        merged.splice(at, 0, row);
    });
    return merged;
}
// startHouse(done) begins the house search and returns its cancel. House results show at once;
// an extension's answer repaints only when it adds a title. While the house has nothing, an
// empty answer waits for the extensions so "No matches" never flashes first.
function searchWithExtensions(query, extensions, showExplicit, startHouse, done) {
    var q = String(query || "").trim();
    var specs = q.length < 2 || !extensions || !extensions.length ? [] : AddonClient.searchCatalogSpecs(extensions);
    if (!specs.length) return startHouse(done);
    var house = null, houseError = "", lanes = [], pending = specs.length;
    var shown = -1, cancelled = false, cancels = [];
    function publish(force) {
        if (cancelled || !house) return;
        var rows = mergeExtensionRows(q, house, [].concat.apply([], lanes));
        if (!rows.length && pending > 0) return;
        if (!force && rows.length === shown) return;
        shown = rows.length;
        done(rows, houseError);
    }
    cancels.push(startHouse(function(rows, error) {
        house = rows || [];
        houseError = error || "";
        publish(true);
    }));
    specs.forEach(function(spec, index) {
        lanes.push([]);
        var url = AddonClient.catalogUrl(spec.transportUrl, spec.type, spec.catalogId, [["search", q]], 0);
        cancels.push(AddonClient.fetchCatalogUrl(url, function(metas) {
            if (cancelled) return;
            pending--;
            lanes[index] = metas.filter(function(meta) {
                return meta && (meta.name || meta.title) && ExplicitPolicy.visible("theatre", meta, showExplicit);
            })
                .slice(0, 20).map(function(meta) { return mapExtensionResult(meta, spec.type); })
                .filter(function(row) {
                    return AddonClient.canOpenTitle(extensions, row.data.type, row.data.id);
                });
            publish(false);
        }));
    });
    return function() { cancelled = true; cancels.forEach(function(cancel) { if (cancel) cancel(); }); };
}

// ── Tankoban: AniList manga search ──
function searchManga(query, done) {
    if (!query || query.trim().length < 2) { done([], ""); return noopCancel; }
    var xhr = new XMLHttpRequest();
    var settled = false;
    function finish(value, error) {
        if (settled) return;
        settled = true;
        done(value, error);
    }
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        if (xhr.status < 200 || xhr.status >= 300) { finish([], PROVIDER_UNAVAILABLE); return; }
        try {
            var d = JSON.parse(xhr.responseText);
            var media = d.data.Page.media;
            finish(media.map(function(m) {
                var t = m.title.english || m.title.romaji || "Untitled";
                var fmt = m.format ? String(m.format).replace(/_/g, " ") : "Manga";
                return {
                    cover: m.coverImage ? m.coverImage.large : "",
                    title: t,
                    subtitle: fmt,
                    meta: fmt,
                    synopsis: "",
                    backdrop: "",
                    group: "Manga",
                    data: { title: t, malId: m.idMal }
                };
            }), "");
        } catch (e) { finish([], PROVIDER_UNAVAILABLE); }
    };
    xhr.onerror = function() { finish([], PROVIDER_UNAVAILABLE); };
    xhr.ontimeout = function() { finish([], PROVIDER_UNAVAILABLE); };
    xhr.open("POST", "https://graphql.anilist.co");
    xhr.timeout = REQUEST_TIMEOUT_MS;
    xhr.setRequestHeader("Content-Type", "application/json");
    xhr.setRequestHeader("Accept", "application/json");
    var gql = "query($s:String){Page(perPage:24){media(search:$s,type:MANGA,sort:SEARCH_MATCH){idMal title{romaji english} coverImage{large} format}}}";
    xhr.send(JSON.stringify({ query: gql, variables: { s: query.trim() } }));
    return function() {
        if (settled) return;
        settled = true;
        try { xhr.abort(); } catch (e) {}
    };
}

// The comics lane (spec 2026-07-18): the availability-first SQLite catalogue is the
// ONLY comics source in search. C++ owns matching + ranking (word-based, phrase
// tiers, downloads DESC); this mapping just dresses rows for the surface.
// `engine` is the ComicsCatalog context property, passed in from QML — a .pragma
// library can't see context properties itself.
function searchCatalogDb(query, engine) {
    if (!CatalogDelivery.available(engine)) return [];
    var q = String(query || "").trim();
    if (q.length < 2) return [];
    var hits = engine.search(q, 30), out = [];
    for (var i = 0; i < hits.length; i++) {
        var h = hits[i];
        out.push({ cover: h.cover || "",
                   // CARD title wears the run year — the catalogue legitimately holds
                   // several runs of one name (Justice League 2011/2016/2018) and bare
                   // titles rendered identical cards (screenshot bug 2026-07-16).
                   // data.title below stays PURE for routing.
                   title: h.year ? h.title + " (" + h.year + ")" : h.title,
                   subtitle: h.publisher || "",
                   credit: h.publisher || "", year: h.year,
                   meta: (h.year ? String(h.year) : "")
                         + (h.downloads ? "   ·   " + h.downloads + " downloads" : ""),
                   synopsis: "", backdrop: "", group: "Comics",
                   data: { gcd: true, gcdId: h.gcdId, title: h.title, cover: h.cover || "" } });
    }
    return out;
}

// Rank each lane by its own order, concat, promote the best title match to Top
// Match (same normalized scorer as Theatre). No dedup: manga and comics never
// carry the same identity, and same-name catalogue runs are distinct on purpose.
function mergeSearchLanes(query, manga, catalogDb) {
    var rank = function(lane) {
        lane.forEach(function(row, index) {
            if (row.rank === undefined) row.rank = index;
        });
        return lane;
    };
    return pickTopMatch(query, rank(manga || []).concat(rank(catalogDb || [])));
}

function searchTankoban(query, done, catalogEngine) {
    if (!query || query.trim().length < 2) { done([], ""); return noopCancel; }
    var cancelled = false, remaining = 2, mangaRows = [], comicRows = [], mangaError = "";
    function finish() {
        remaining--;
        if (!cancelled && remaining === 0) done(mergeSearchLanes(query, mangaRows, comicRows), mangaError);
    }
    var cancelCatalog = CatalogDelivery.wait(catalogEngine, function() {
        return searchCatalogDb(query, catalogEngine);
    }, function(rows) { comicRows = rows; finish(); });
    var cancelManga = searchManga(query, function(rows, error) {
        mangaRows = rows || []; mangaError = error || ""; finish();
    });
    return function() { cancelled = true; cancelCatalog(); if (typeof cancelManga === "function") cancelManga(); };
}

// Catalogue builds use the existing native owners. The legacy provider adapters
// remain available to builds without a configured/local catalogue.
function nativeDelivery(engine, read, inspect, map, done) {
    return CatalogDelivery.waitQuery(engine, read, inspect, function(result) {
        done(result.hasData ? map(result.value || []) : [], result.ok ? "" : PROVIDER_UNAVAILABLE);
    });
}
function mapNativeManga(rows) {
    return rows.map(function(h) {
        var title = h.title_english || h.title || "Untitled";
        return {cover:h.coverUrl || "", title:title, subtitle:h.type || "Manga",
            meta:h.type || "Manga", synopsis:h.synopsis || "", backdrop:"", group:"Manga",
            credit:(h.credits || h.authors || []).map(function(person) { return person.name; }).filter(Boolean).join(", "),
            year:h.year, data:{title:title, malId:h.mal_id}};
    });
}
function mapNativeTheatre(rows) {
    return rows.map(function(h) {
        var type = h.type === "movie" || h.type === "tvMovie" || h.type === "short" ? "movie" : "series";
        var row = mapTheatre({id:h.tt || h.id, name:h.title, type:type,
            releaseInfo:h.year ? String(h.year) : "", imdbRating:h.rating,
            description:h.synopsis || "", poster:h.cover || ""});
        row.votes = h.votes;
        row.runtime = h.runtimeMin;
        return row;
    });
}
// Presentation for the unified screen. The grouped hosts keep their existing
// metadata and ranking, and both layouts pass through the original route data.
function unifiedFilters(mode) {
    return mode === "Theatre" ? [qsTr("All formats"), qsTr("Movies"), qsTr("Series")]
         : mode === "Tankoban" ? [qsTr("All formats"), qsTr("Manga"), qsTr("Comics")] : [];
}

function runtimeLabel(runtime) {
    var text = String(runtime || "");
    var match = text.match(/^(\d+)\s*(?:min)?$/i);
    if (!match) return text;
    var minutes = Number(match[1]);
    var hours = Math.floor(minutes / 60);
    return [hours ? qsTr("%1h").arg(hours) : "",
            minutes % 60 ? qsTr("%1m").arg(minutes % 60) : ""].filter(Boolean).join(" ");
}

function unifiedEntry(mode, row) {
    var theatre = mode === "Theatre";
    var series = theatre && row.group === "Series";
    var comic = row.group === "Comics";
    var kind = theatre ? (series ? qsTr("Series") : qsTr("Movie")) : (comic ? qsTr("Comic") : qsTr("Manga"));
    var rating = Number(row.rating);
    return {
        // Comics rows carry "Title (Year)" for the grouped layout; the year sits in the subtitle here.
        title: comic && row.data && row.data.title ? row.data.title : row.title,
        subtitle: (theatre ? [kind, row.data.releaseInfo, !series && runtimeLabel(row.runtime)]
                           : [row.credit, row.year]).filter(Boolean).join("   ·   "),
        description: theatre ? (rating > 0 ? qsTr("IMDb %1").arg(rating.toFixed(1)) : "") : kind,
        cover: row.cover || "", aspect: 0.66, local: false, round: false, series: series,
        actionLabel: theatre ? (series ? qsTr("Open series") : qsTr("Open movie"))
                             : (comic ? qsTr("Open comic") : qsTr("Open manga")),
        data: row.data
    };
}

function unifiedEntries(mode, query, rows, filter) {
    var groups = mode === "Theatre" ? ["", "Movies", "Series"] : ["", "Manga", "Comics"];
    var ordered = rows.filter(function(row) { return !filter || row.group === groups[filter]; });
    if (mode === "Theatre") {
        var prefix = query.trim().toLowerCase();
        var leader = -1, mostVotes = 0;
        ordered.forEach(function(row, index) {
            var votes = Number(row.votes);
            if (prefix && row.title.toLowerCase().indexOf(prefix) === 0 && votes > mostVotes) {
                leader = index;
                mostVotes = votes;
            }
        });
        if (leader > 0) ordered.unshift(ordered.splice(leader, 1)[0]);
    }
    return ordered.map(function(row) { return unifiedEntry(mode, row); });
}

function searchNativeTankoban(query, done, comics, mal) {
    var q = String(query || "").trim();
    if (q.length < 2) { done([], ""); return noopCancel; }
    var stopped = false, remaining = 2, mangaRows = [], comicRows = [], errors = 0, cancels = [];
    function finish() {
        remaining--;
        if (!stopped && remaining === 0)
            done(mergeSearchLanes(q, mangaRows, comicRows), errors ? PROVIDER_UNAVAILABLE : "");
    }
    cancels.push(nativeDelivery(mal, function() { return mal.search(q, 24, "manga"); },
        function() { return mal.searchState(q, 24, "manga"); }, mapNativeManga,
        function(rows,error) { mangaRows=rows; if(error) errors++; finish(); }));
    if (CatalogDelivery.available(comics) && typeof comics.searchState === "function") {
        cancels.push(nativeDelivery(comics, function() { return searchCatalogDb(q, comics); },
            function() { return comics.searchState(q, 30); }, function(rows) { return rows; },
            function(rows,error) { comicRows=rows; if(error) errors++; finish(); }));
    } else { comicRows=searchCatalogDb(q, comics); finish(); }
    return function() { stopped=true; cancels.forEach(function(cancel) { if(cancel) cancel(); }); };
}
function searchFor(mode, query, done, catalogEngine, owners) {
    owners = owners || {};
    if (mode === "Theatre")
        return searchWithExtensions(query, owners.extensions, owners.showExplicit === true, function(houseDone) {
            return searchTheatreHouse(query, houseDone, owners);
        }, done);
    if (mode === "Tankoban" && CatalogDelivery.available(owners.malCatalog)
            && typeof owners.malCatalog.searchState === "function")
        return searchNativeTankoban(query, done, catalogEngine, owners.malCatalog);
    if (mode === "Tankoban") return searchTankoban(query, done, catalogEngine);
    done([], "");
    return noopCancel;
}
function searchTheatreHouse(query, done, owners) {
    if (CatalogDelivery.available(owners.imdbCatalog)
            && typeof owners.imdbCatalog.searchState === "function") {
        var q = String(query || "").trim();
        if (q.length < 2) { done([], ""); return noopCancel; }
        var imdb = owners.imdbCatalog;
        return nativeDelivery(imdb, function() { return imdb.search(q, 40); },
            function() { return imdb.searchState(q, 40); },
            function(rows) { return pickTheatreTopMatch(q, mapNativeTheatre(rows)); }, done);
    }
    return searchTheatre(query, done);
}

// ── Browse-a-genre (Harbor's empty-state "Try a genre" → inline grid) ──
// AniList + Cinemeta both filter by genre directly, so a chip opens a real popularity-ranked grid.
var MANGA_GENRES = ["Action", "Adventure", "Comedy", "Drama", "Fantasy", "Horror", "Mahou Shoujo",
    "Mecha", "Mystery", "Psychological", "Romance", "Sci-Fi", "Slice of Life", "Sports", "Supernatural", "Thriller"];
var THEATRE_GENRES = ["Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama",
    "Family", "Fantasy", "Horror", "Mystery", "Romance", "Sci-Fi", "Thriller"];

function genresFor(mode) { return mode === "Theatre" ? THEATRE_GENRES : MANGA_GENRES; }

// Cinemeta's genre catalog lives on the catalogs host (v3-cinemeta 307-redirects there).
var CINEMETA_CAT = "https://cinemeta-catalogs.strem.io/top";

function browseTheatreGenre(genre, done) {
    var g = encodeURIComponent(genre);
    var out = { movie: [], series: [] }, pending = 2, failures = 0;
    var cancelled = false, handles = [];
    function cancel() {
        if (cancelled) return;
        cancelled = true;
        handles.forEach(function(h) { if (h) h(); });
        handles = [];
    }
    function finish() {
        if (cancelled) return;
        pending -= 1;
        if (pending > 0) return;
        var all = [], mx = Math.max(out.movie.length, out.series.length);
        for (var i = 0; i < mx; i++) {                     // interleave movies + series
            if (out.movie[i]) all.push(out.movie[i]);
            if (out.series[i]) all.push(out.series[i]);
        }
        if (!cancelled) done(all, failures > 0 ? PROVIDER_UNAVAILABLE : "");
    }
    handles.push(reqJson(CINEMETA_CAT + "/catalog/movie/top/genre=" + g + ".json", function(j, error) {
        if (cancelled) return;
        if (error) failures += 1;
        out.movie = (j && j.metas ? j.metas : []).slice(0, 30).map(function(m) { m.type = "movie"; return mapTheatre(m); });
        finish();
    }));
    handles.push(reqJson(CINEMETA_CAT + "/catalog/series/top/genre=" + g + ".json", function(j, error) {
        if (cancelled) return;
        if (error) failures += 1;
        out.series = (j && j.metas ? j.metas : []).slice(0, 30).map(function(m) { m.type = "series"; return mapTheatre(m); });
        finish();
    }));
    return cancel;
}

function browseMangaGenre(genre, done) {
    var xhr = new XMLHttpRequest();
    var settled = false;
    function finish(value, error) {
        if (settled) return;
        settled = true;
        done(value, error);
    }
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        if (xhr.status < 200 || xhr.status >= 300) { finish([], PROVIDER_UNAVAILABLE); return; }
        try {
            var media = JSON.parse(xhr.responseText).data.Page.media;
            finish(media.map(function(m) {
                var t = m.title.english || m.title.romaji || "Untitled";
                var fmt = m.format ? String(m.format).replace(/_/g, " ") : "Manga";
                return { cover: m.coverImage ? m.coverImage.large : "", title: t, subtitle: fmt,
                    meta: fmt, synopsis: "", backdrop: "", group: "Manga", data: { title: t } };
            }), "");
        } catch (e) { finish([], PROVIDER_UNAVAILABLE); }
    };
    xhr.onerror = function() { finish([], PROVIDER_UNAVAILABLE); };
    xhr.ontimeout = function() { finish([], PROVIDER_UNAVAILABLE); };
    xhr.open("POST", "https://graphql.anilist.co");
    xhr.timeout = REQUEST_TIMEOUT_MS;
    xhr.setRequestHeader("Content-Type", "application/json");
    xhr.setRequestHeader("Accept", "application/json");
    var gql = "query($g:String){Page(perPage:30){media(genre:$g,type:MANGA,sort:POPULARITY_DESC){title{romaji english} coverImage{large} format}}}";
    xhr.send(JSON.stringify({ query: gql, variables: { g: genre } }));
    return function() {
        if (settled) return;
        settled = true;
        try { xhr.abort(); } catch (e) {}
    };
}

function browseGenre(mode, genre, done, owners) {
    owners = owners || {};
    var mal = owners.malCatalog, imdb = owners.imdbCatalog;
    if (mode === "Tankoban" && CatalogDelivery.available(mal) && typeof mal.genreEntriesState === "function")
        return nativeDelivery(mal, function() { return mal.genreEntries("manga", genre, "members", 30); },
            function() { return mal.genreEntriesState("manga", genre, "members", 30); }, mapNativeManga, done);
    if (mode === "Theatre" && CatalogDelivery.available(imdb) && typeof imdb.titleCatalogState === "function") {
        var query = {genre:genre};
        return nativeDelivery(imdb, function() { return imdb.titleCatalog(query, 0, 30); },
            function() { return imdb.titleCatalogState(query, 0, 30); }, mapNativeTheatre, done);
    }
    if (mode === "Theatre") return browseTheatreGenre(genre, done);
    if (mode === "Tankoban") return browseMangaGenre(genre, done);
    done([], "");
    return noopCancel;
}

// Surprise me — a random genre, then a random title from its top results → opens that detail.
function surprise(mode, done, owners) {
    var gs = genresFor(mode);
    var g = gs[Math.floor(Math.random() * gs.length)];
    return browseGenre(mode, g, function(items, error) {
        if (error) { done(null, error); return; }
        if (!items || items.length === 0) { done(null, ""); return; }
        done(items[Math.floor(Math.random() * Math.min(items.length, 20))], "");
    }, owners);
}
