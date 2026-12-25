// BiblioApi.js - tiny live catalog adapter for the Colosseum Biblio (books) world.
// Apple Books charts are the discovery/identity source: a daily-fresh Top chart gives the
// Featured carousel + the Top-10 row, with hi-res cover art on the SAME mzstatic CDN the comics
// world already uses (so the native launcher's disk cache handles it). Genres are static in
// Catalog.js (mirrors Theatre: it live-fetches rows, not the genre tiles). Delivery stays libgen
// (search/download) - separate layer, exactly like Cinemeta vs the Theatre stream addon.
//
// Two Apple gotchas this file guards against (both verified live, 2026-06-27):
//   1. The store blocks requests with no descriptive User-Agent. QML's XMLHttpRequest sends one
//      by default, so the live path is fine; curl/scripts must set -A.
//   2. The RSS `entry` field is a single OBJECT when the feed has one result, an ARRAY when many.
//      entriesOf() always normalizes to an array.
.pragma library

var REQUEST_TIMEOUT_MS = 15000;

function noopCancel() {}

// stable failure marker: an Apple/catalogue transport that never answered (HTTP/JSON
// failure) is NOT an empty result set. Transports pass it as the 2nd callback arg;
// older callers that ignore the error arg keep working unchanged.
var PROVIDER_UNAVAILABLE = "provider unavailable";

var COUNTRY = "us";
var FEED = "https://itunes.apple.com/" + COUNTRY + "/rss/topebooks";

// warm, book-ish tints (lift / shadow) used while a cover loads — same role as Theatre's palette
var palette = [
    ["#6a4a2c", "#1d1209"],
    ["#5a3a3f", "#180d10"],
    ["#3f5a4a", "#101a14"],
    ["#4a4063", "#13101f"],
    ["#6a5a2c", "#1d1809"],
    ["#3f4a63", "#0e121b"],
    ["#5a4a3a", "#181210"],
    ["#634050", "#1b0d14"],
    ["#3a5a5a", "#0e1a1a"],
    ["#5a5a3a", "#181810"]
];

function requestJson(url, done) {
    var xhr = new XMLHttpRequest();
    var settled = false;
    function finish(value, error) {
        if (settled) return;
        settled = true;
        done(value, error);
    }
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE)
            return;
        if (xhr.status < 200 || xhr.status >= 300) {
            finish(null, PROVIDER_UNAVAILABLE);
            return;
        }
        try {
            finish(JSON.parse(xhr.responseText), "");
        } catch (e) {
            finish(null, PROVIDER_UNAVAILABLE);
        }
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

// Apple RSS `entry`: single object for 1 result, array for many. Always hand back an array.
function entriesOf(json) {
    if (!json || !json.feed || !json.feed.entry)
        return [];
    var e = json.feed.entry;
    return (e instanceof Array) ? e : [e];
}

function labelOf(node) {
    return (node && node.label) ? node.label : "";
}

// im:image is [{ label, attributes:{height} }] small->large; take the largest, then ask the
// mzstatic thumb service for a clean portrait cover (preserves aspect, books are tall).
function coverOf(entry) {
    var imgs = entry["im:image"];
    if (!imgs || imgs.length === 0)
        return "";
    var url = String(imgs[imgs.length - 1].label);
    return url.replace(/\/[0-9]+x[0-9]+bb\.(png|jpg|jpeg)$/, "/400x600bb.jpg");
}

function tone(index) {
    return palette[index % palette.length];
}

function mapBook(entry, index) {
    var t = tone(index);
    var name = labelOf(entry["im:name"]) || "Untitled";
    var author = labelOf(entry["im:artist"]);
    var cover = coverOf(entry);
    return {
        id: entry.id && entry.id.attributes ? entry.id.attributes["im:id"] : "",
        caption: name,
        title: name,
        author: author,
        blurb: author ? ("By " + author + ".") : "On the Apple Books chart.",
        cover: cover,
        art: cover,
        artKind: "poster",   // books are portrait covers, not wide banners
        ghost: "B",
        c1: t[0],
        c2: t[1],
        progress: -1
    };
}

// Base load: ONE request. The overall Top ebooks chart feeds both the Featured carousel
// (first few) and the Top-10 row. Genres stay static (Catalog.biblioGenres).
function loadBiblio(done) {
    return requestJson(FEED + "/limit=12/json", function(json, error) {
        var mapped = entriesOf(json).map(mapBook);
        done({
            featured: mapped.slice(0, 4),
            top: mapped.slice(0, 10)
        }, error || "");
    });
}

// ───────────────────────────────────────────────────────────────────────────
// DETAIL + SEARCH — full book objects from the iTunes Search API (it carries the
// rich fields the chart RSS lacks: description, rating, genres). One mapper feeds
// both the search page and tile→detail lookups.
// ───────────────────────────────────────────────────────────────────────────

function stripHtml(s) {
    return String(s || "")
        .replace(/<[^>]+>/g, "")
        .replace(/&#xa0;|&nbsp;/gi, " ")
        .replace(/&amp;/gi, "&").replace(/&quot;/gi, '"')
        .replace(/&#x27;|&#39;|&apos;/gi, "'")
        .replace(/&#x2014;|&mdash;/gi, "—").replace(/&#x2013;|&ndash;/gi, "–")
        .replace(/&[#a-z0-9]+;/gi, " ")          // any remaining entity → space
        .replace(/([a-z”'’"])([.!?])([A-Z“"‘])/g, "$1$2 $3")   // "marriage.Hugo" → "marriage. Hugo"
        .replace(/\s+/g, " ").trim();
}

function plainBookSynopsis(value) {
    return stripHtml(String(value || "")
        .replace(/<!--[^]*?-->/g, "")
        .replace(/<(script|style)\b[^>]*>[^]*?<\/\1\s*>/gi, "")
        .replace(/<\/?(?:br|p|div|h[1-6]|li)\b[^>]*>/gi, " "));
}

function localEbookTitle(value) {
    var title = String(value || "").trim();
    var separated = /^(.+?)\s+[-–—]\s+\d{1,3}\s+[-–—]\s+(.+)$/.exec(title);
    if (separated) return separated[2];
    var numbered = /^(.+?)\s+\d{1,3}\s+[-–—]\s+(.+)$/.exec(title);
    if (numbered && numbered[2].toLowerCase().startsWith(numbered[1].toLowerCase() + " "))
        return numbered[2];
    return title;
}

// Keep cleanup at publisher paragraph boundaries. Cutting phrases out of
// the middle of prose can remove plot details or leave sentence fragments.
function cleanBlurb(s) {
    var blocks = String(s || "")
        .replace(/<!--[^]*?-->/g, "")
        .replace(/<(script|style)\b[^>]*>[^]*?<\/\1\s*>/gi, "")
        .split(/<br\s*\/?>|<\/(?:p|div|li|h[1-6])\s*>|\r?\n/i)
        .map(plainBookSynopsis).filter(Boolean);
    var kept = [];
    for (var i = 0; i < blocks.length; ++i) {
        var line = blocks[i];
        if (/^this (?:special|deluxe|anniversary|enhanced) edition\b.{0,90}\b(?:includes|features|contains)\b/i.test(line)
                && !/[.!?]\s+\w/.test(line)) continue;
        if (!kept.length) {
            // Separate badges from a hook even when they share a single line.
            var parts = line.split(/\s+[•★]\s+/);
            while (parts.length > 1 && looksMarketing(parts[0])) parts.shift();
            line = parts.join(" • ").replace(/^\*+\s*|\s*\*+$/g, "").trim();
            line = line.replace(/^(?:the book behind the .{1,70} season of |now (?:a |an )?(?:major |hit )?(?:motion picture|netflix|hbo|apple tv\+?|prime video|tv series|film)\b)[^.!?]{0,240}(?:[.!?](?:\s+|$)|$)/i, "");
            if (!line) continue;
            if (i + 1 < blocks.length && (
                    /^(?:(?:a|the|an|instant|international|national|#?\d+|new york times|usa today|sunday times|wall street journal|and)\s+)*bestsell(?:er|ing (?:series|novel|book))[!.]*$/i.test(line)
                    || /^(?:winner (?:of|for)|shortlisted for|finalist for|a (?:reese.s|oprah.s) book club|over [\d,.]+ million copies sold)\b[^.!?]{0,130}[!.]?$/i.test(line)
                    || (looksMarketing(line) && /(?:fan favorite characters|[“”] ?[—–-]|^praise for\b)/i.test(line))
                    || /^(?:this |a |an )[^.!?]{0,110}\bnovel\b[^.!?]{0,60}\bat the top of (?:her|his|their) game\b/i.test(line))) continue;
        }
        kept.push(line);
    }
    return kept.join("\n\n");
}

function looksMarketing(s) {
    return /bestsell|motion picture|book club|copies sold|award|netflix|oprah|reese.s|#\s*1\b|goodreads choice/i.test(s)
        || (/[A-Z]/.test(s) && !/[a-z]/.test(s));
}

// Never invent a tagline or repeat it in the expanded synopsis.
function splitTagline(desc) {
    var text = cleanBlurb(desc);
    var preamble = /^([^:\n]{8,170}):\s+/.exec(text);
    if (preamble && looksMarketing(preamble[1])) text = text.slice(preamble[0].length);
    var hook = /^([^\n]{12,159}?[.!?][”’"]?)(?:\s+)(?=\S)/.exec(text);
    if (hook && !looksMarketing(hook[1]) && !/(?:\b(?:Mr|Mrs|Ms|Dr|Prof|St|Jr|Sr)|\b[A-Z]|\.\.)\.$/.test(hook[1]))
        return {tagline: hook[1], body: text.slice(hook[0].length)};
    return {tagline: "", body: text};
}

// hi-res portrait cover for the detail hero
function bigCover(url) {
    if (!url) return "";
    return String(url).replace(/\/[0-9]+x[0-9]+bb\.(png|jpg|jpeg)$/, "/600x900bb.jpg");
}

function genreLine(genres, author, year) {
    var gs = (genres || []).filter(function(g) { return g !== "Books"; });
    var parts = [];
    if (gs.length) parts.push(gs[0]);
    if (author) parts.push(author);
    if (year) parts.push(year);
    return parts.join("  ·  ");
}

// Some publishers list the boxed set contents as consecutive bold lines.
// Keep only an explicit list, never infer order from publication dates or search rank.
function seriesContents(title, html) {
    var name = /^(.+?)\s+series$/i.exec(String(title || ""));
    if (!name) return null;
    var lines = String(html || "").split(/<br\s*\/?>/i);
    var titles = [];
    for (var i = 0; i < lines.length; ++i) {
        var line = /^\s*<b>([^<>]{2,100})<\/b>\s*$/i.exec(lines[i]);
        var text = line ? stripHtml(line[1]) : "";
        if (text && text === text.toUpperCase() && text !== text.toLowerCase()) {
            titles.push(text.toLowerCase());
        } else if (titles.length >= 3) break;
        else titles = [];
    }
    return titles.length >= 3 ? { name: name[1].replace(/^the (?=a |an |the )/i, ""), titles: titles } : null;
}

// one iTunes Search ebook result → the shape BiblioBook.qml renders
function fullBook(r) {
    var split = splitTagline(r.description);
    var year = String(r.releaseDate || "").substring(0, 4);
    return {
        id: r.trackId,
        title: r.trackName || r.trackCensoredName || "Untitled",
        seriesContents: seriesContents(r.trackName, r.description),
        author: r.artistName || "",
        year: year,
        genres: (r.genres || []).filter(function(g) { return g !== "Books"; }),
        genreLine: genreLine(r.genres, r.artistName, year),
        tagline: split.tagline,
        synopsis: split.body,
        cover: bigCover(r.artworkUrl100 || r.artworkUrl60 || ""),
        rating: r.averageUserRating || 0,
        ratingCount: r.userRatingCount || 0
    };
}

// live search → array of full book objects (powers the search page AND tile→detail)
function search(query, done) {
    if (!query) { done([], ""); return noopCancel; }
    var url = "https://itunes.apple.com/search?media=ebook&limit=24&term=" + encodeURIComponent(query);
    return requestJson(url, function(json, error) {
        var results = (json && json.results) ? json.results : [];
        done(results.map(fullBook), error || "");
    });
}

function bookIdentity(book) {
    return String(book && (book.id || book.canonicalId || book.appleBookId) || "").trim();
}

function bookForRoute(book, fallback) {
    var supplied = typeof book === "string" ? { title: book } : (book || {});
    var base = fallback || {};
    var out = Object.assign({}, base, supplied);
    Object.keys(base).forEach(function(key) {
        if (out[key] === undefined || out[key] === null || out[key] === "") out[key] = base[key];
    });
    out.id = bookIdentity(supplied) || bookIdentity(base);
    out.title = supplied.title || base.title || "";
    out.author = supplied.author || base.author || "";
    out.cover = supplied.cover || supplied.coverUrl || base.cover || base.coverUrl || "";
    // The house catalogue keeps {average, count}; everything that shows a book wants the number.
    if (out.rating && typeof out.rating === "object")
        out.rating = Number(out.rating.average) > 0 ? Number(out.rating.average).toFixed(1) : "";
    return out;
}

function appleBookId(book) {
    if (!book || book.isAudiobook || book.medium === "audiobook") return "";
    var id = String(book.appleBookId || bookIdentity(book));
    var prefixed = /^apple:(\d+)$/.exec(id);
    if (prefixed) return prefixed[1];
    var source = String(book.source || book.ratingSource || "");
    return /^\d+$/.test(id) && (book.appleBookId || !source || /apple books/i.test(source)) ? id : "";
}

function titleKey(value) {
    return String(value || "").normalize("NFKC").toLowerCase()
        .replace(/[’']/g, "").replace(/[\s:.,!?–—-]+/g, " ").trim();
}

// Progress returns newest first. Keep each edition's exact resume data and
// only collapse copies in the catalogue presentation, independently by mode.
function continueRows(entries) {
    var rows = { book: [], readAlong: [] };
    var groups = new Map();
    for (var entry of entries) {
        if (!entry || String(entry.id || "").startsWith("vault:")) continue;
        var resume = entry.resume || {};
        var book = resume.book || {};
        var mode = resume.readAlongKey ? "readAlong" : "book";
        var title = titleKey(book.title || entry.title);
        var author = titleKey(book.author || entry.author);
        var work = title && author ? [title, author] : [book.canonicalId || appleBookId(book) || entry.id];
        var key = JSON.stringify([mode, work]);
        var group = groups.get(key);
        if (!group) {
            group = Object.assign({}, entry, { continueCopyIds: [] });
            groups.set(key, group);
            rows[mode].push(group);
        }
        group.continueCopyIds.push(entry.id);
    }
    return rows;
}

function dismissCopies(progress, item) {
    // Each dismissal refreshes the model. Capture the IDs before the first one.
    var ids = item.continueCopyIds || [item.id];
    for (var id of ids) progress.dismissContinue("book", id);
}

function exactBookMatches(books, title, author) {
    var wantedTitle = titleKey(title);
    var wantedAuthor = titleKey(author);
    var seen = Object.create(null);
    return Array.prototype.filter.call(books || [], function(book) {
        if (!book) return false;
        var id = bookIdentity(book) || String(book.workId || "");
        if (!id || !wantedTitle || seen[id] || titleKey(book.title) !== wantedTitle
                || (wantedAuthor && titleKey(book.author) !== wantedAuthor)) return false;
        seen[id] = true;
        return true;
    });
}

function lookupBookMatches(title, author, done, query) {
    return search(query || [title, author].filter(Boolean).join(" "), function(books, error) {
        done(error ? [] : exactBookMatches(books, title, author), error || "");
    });
}

// Background metadata callers only accept an unambiguous result.
function lookupBook(title, done, author, query) {
    return lookupBookMatches(title, author, function(books, error) {
        done(books.length === 1 ? books[0] : null, error);
    }, query);
}

function lookupSeriesBooks(ids, done) {
    var url = "https://itunes.apple.com/lookup?country=" + COUNTRY + "&entity=ebook&id=" + ids.join(",");
    return requestJson(url, function(json) {
        var books = {};
        for (var row of (json && json.results) || []) {
            if (row.kind === "ebook" && ids.indexOf(row.trackId) >= 0)
                books[row.trackId] = fullBook(row);
        }
        done(books);
    });
}

function lookupBookById(id, done) {
    var identity = String(id || "");
    if (!/^\d+$/.test(identity)) { done(null, ""); return noopCancel; }
    var url = "https://itunes.apple.com/lookup?country=" + COUNTRY + "&entity=ebook&id=" + identity;
    return requestJson(url, function(json, error) {
        var results = (json && json.results) || [];
        var exact = results.find(function(row) { return String(row.trackId) === identity && row.kind === "ebook"; });
        done(exact ? fullBook(exact) : null, error || "");
    });
}

function lookupEbookEdition(edition, done) {
    if (!/^\d+$/.test(edition)) { done(null); return noopCancel; }
    return requestJson("https://itunes.apple.com/lookup?entity=ebook&country=" + COUNTRY
                       + "&id=" + edition, function(json) {
        var results = (json && json.results) || [];
        var exact = results.find(function(row) {
            return row.kind === "ebook" && String(row.trackId) === edition;
        });
        done(exact ? fullBook(exact) : null);
    });
}

// ───────────────────────────────────────────────────────────────────────────
// AUDIOBOOKS — same Apple brain, media=audiobook. A book and its audiobook are
// DIFFERENT iTunes entities (different trackId/collectionId), so pairing is by
// pairKey: normalized title+author, identical for both. Discovery only; the
// delivery layer is AudioBookBay (its Tankorent site file, via AudiobookReleases.js), exactly like ebook = Apple + LibGen.
// ───────────────────────────────────────────────────────────────────────────

// the pairing identity — stable across a title's ebook and audiobook entities.
// CRITICAL: Apple's audiobook entity carries "(Unabridged)"/"(Abridged)" and edition
// parentheticals ("Dune (Unabridged)") while the ebook is bare ("Dune"), so those must
// be stripped or the two entities produce different keys and pairing silently breaks.
// Also drops ": A Novel"-style marketing tails. lowercase, '&'→' and ', collapse.
function pairKey(title, author) {
    function norm(s) {
        return String(s || "").toLowerCase()
            .replace(/\([^)]*\)/g, " ")                              // "(unabridged)" / "(abridged)" / edition tags
            .replace(/:\s*(a|an|the)\s+(novel|memoir|story|thriller|mystery|romance|tale)\b[^:]*$/, " ")  // ": A Novel" tails
            .replace(/\bunabridged\b|\babridged\b/g, " ")           // bare (non-parenthetical) forms
            .replace(/&/g, " and ")
            .replace(/[^a-z0-9]+/g, " ")
            .replace(/\s+/g, " ").trim();
    }
    return norm(title) + "|" + norm(author);
}

// one iTunes Search audiobook result → the shape BiblioBook.qml renders.
// Audiobook entities carry collectionName/artistName (not trackName/artist of an ebook).
function fullAudiobook(r) {
    var name = r.collectionName || r.trackName || "Untitled";
    var author = r.artistName || "";
    var split = splitTagline(r.description);
    var year = String(r.releaseDate || "").substring(0, 4);
    var genres = r.primaryGenreName ? [r.primaryGenreName] : [];
    return {
        id: r.collectionId || r.trackId,
        title: name,
        author: author,
        year: year,
        genres: genres,
        genreLine: genreLine(genres, author, year),
        tagline: split.tagline,
        synopsis: split.body,
        cover: bigCover(r.artworkUrl100 || r.artworkUrl60 || ""),
        rating: r.averageUserRating || 0,
        ratingCount: r.userRatingCount || 0,
        isAudiobook: true,
        pairKey: pairKey(name, author)
    };
}

// live search → array of full audiobook objects (powers the audiobook search column)
function searchAudiobooks(query, done) {
    if (!query) { done([], ""); return noopCancel; }
    var url = "https://itunes.apple.com/search?media=audiobook&limit=24&term=" + encodeURIComponent(query);
    return requestJson(url, function(json, error) {
        var results = (json && json.results) ? json.results : [];
        done(results.map(fullAudiobook), error || "");
    });
}

// Home audiobook chart: independent of the ebook chart; keep source order.
// A failed/empty feed must never turn a search result into a claimed #1.
function loadAudiobookChart(done) {
    return requestJson("https://itunes.apple.com/" + COUNTRY + "/rss/topaudiobooks/limit=10/json", function(json, error) {
        var entry = entriesOf(json)[0];
        if (error || !entry) { done([], error || PROVIDER_UNAVAILABLE); return; }
        var id = entry.id && entry.id.attributes ? entry.id.attributes["im:id"] : "";
        var title = labelOf(entry["im:name"]);
        var author = labelOf(entry["im:artist"]);
        if (!id || !title || !author) { done([], PROVIDER_UNAVAILABLE); return; }
        var images = entry["im:image"] || [];
        var image = images.length ? String(images[images.length - 1].label || "") : "";
        var row = fullAudiobook({
            collectionId: id,
            collectionName: title,
            artistName: author,
            description: labelOf(entry.summary),
            releaseDate: labelOf(entry["im:releaseDate"]),
            primaryGenreName: entry.category && entry.category.attributes ? entry.category.attributes.label : "",
            artworkUrl100: image
        });
        row.cover = image.replace(/\/[0-9]+x[0-9]+bb\.(png|jpg|jpeg)$/, "/400x400bb.jpg");
        done([row], "");
    });
}
// ───────────────────────────────────────────────────────────────────────────
// LIBGEN — the delivery layer. Editions come from LibGen's Tankorent site file
// (searchLibgen, below); the native Books downloader fetches the chosen one.
// ───────────────────────────────────────────────────────────────────────────

// Colosseum reads EPUB and PDF. EPUB comes first: a PDF's pages are fixed and Read Along can't follow
// them. Anything else scores 0 and is hidden. LibGen shows only the best tier it has.
function libgenFormatTier(fmt) {
    return { epub: 2, pdf: 1 }[String(fmt || '').toLowerCase().trim()] || 0;
}

function readableDownloadedPath(path) {
    return /\.(epub|pdf)(?:[?#].*)?$/i.test(String(path || ""));
}

// Derived from the native inventories. Never join on a search hit, pairKey,
// folder or title. Group keys are presentation keys, never deletion handles.
function confirmedWorks(ebooks, recordings, readerBridge, progress) {
    const editions = new Map(), paths = new Map(), audio = new Map()
    const links = new Map(), groups = new Map()
    function group(key) {
        if (!groups.has(key)) groups.set(key, {key: key, editions: [], recordings: []})
        return groups.get(key)
    }
    function link(copy, work) {
        if (!links.has(copy)) links.set(copy, new Set())
        links.get(copy).add(work)
    }
    for (const row of ebooks || []) {
        if (!row || row.missing || !row.path || row.vaultFileId || (row.world && row.world !== "biblio")) continue
        const id = String(row.editionId || row.id || "").toLowerCase()
        if (!id || id.startsWith("vault:")) continue
        const transport = row.editionTransport || row.transport || (id.length === 40 ? "torrent" : "books")
        const key = transport + ":" + id
        if ((transport !== "books" && transport !== "torrent") || editions.has(key)) continue
        if (paths.has(row.path)) {
            // Multiple acquisitions of one physical file cannot prove a link.
            paths.set(row.path, null)
            continue
        }
        const copy = Object.assign({}, row, {editionId: id, editionTransport: transport})
        editions.set(key, copy)
        paths.set(row.path, copy)
    }
    for (const row of recordings || []) {
        if (!row || row.missing || row.bundle || row.local === false || row.vaultFileId || row.world === "vault") continue
        const key = row.recordingKey
        if (!key || key.startsWith("vault:") || audio.has(key)) continue
        const work = row.workId ? "audioWork:" + row.workId : "recording:" + key
        audio.set(key, work)
        group(work).recordings.push(row)
        const copy = paths.get(row.bookPath)
        if (copy && row.bookId && readerBridge && readerBridge.bookKey
                && readerBridge.bookKey(copy.path) === row.bookId) link(copy, work)
    }
    // Read Along can also be paired after download. Validate both endpoints.
    if (progress && progress.get && audio.size) {
        for (const copy of editions.values()) {
            if (!/\.epub$/i.test(copy.path) || paths.get(copy.path) !== copy) continue
            const entry = progress.get("book", "read-along:" + copy.editionId)
            const resume = entry && entry.resume
            const book = resume && resume.book
            if (book && resume.path === copy.path && book.editionId === copy.editionId
                    && book.editionTransport === copy.editionTransport && audio.has(resume.readAlongKey))
                link(copy, audio.get(resume.readAlongKey))
        }
    }
    for (const [key, copy] of editions) {
        const targets = links.get(copy)
        // Conflicting evidence must never bridge unrelated catalogue works.
        const work = targets && targets.size === 1 ? Array.from(targets)[0] : "edition:" + key
        group(work).editions.push(copy)
    }
    return Array.from(groups.values())
}

function copiesForSelection(groups, selection) {
    if (!selection) return null
    return groups.find(g => selection.recordingKey
        ? g.recordings.some(r => r.recordingKey === selection.recordingKey)
        : g.editions.some(e => e.editionId === selection.editionId
            && e.editionTransport === selection.editionTransport)) || null
}

function downloadedEditionPath(book, books, torrents) {
    if (!book || !book.editionId) return '';
    var path = book.editionTransport === 'books' && books ? books.localBook(book.editionId)
        : book.editionTransport === 'torrent' && torrents ? torrents.localFile(book.editionId) : '';
    return readableDownloadedPath(path) ? String(path) : '';
}
// Keep only the highest-preference tier present (epub → pdf), dropping the rest
// and every format Colosseum can't read. Returns [] when nothing is readable.
function cascadeEditions(editions) {
    var renderable = [];
    for (var i = 0; i < editions.length; i++)
        if (libgenFormatTier(editions[i].format) > 0) renderable.push(editions[i]);
    if (!renderable.length) return [];
    var top = 0;
    for (var j = 0; j < renderable.length; j++) {
        var t = libgenFormatTier(renderable[j].format);
        if (t > top) top = t;
    }
    return renderable.filter(function (e) { return libgenFormatTier(e.format) === top; });
}

// Whether a release clearly is this book: its name holds the title, and nothing beyond the author, the
// format and the year. "Pride and Prejudice: Jane Austen" is it, "Pride and Prejudice and Kitties" is not.
function isThisBook(name, by, title, author) {
    function words(text) {
        return titleKey(String(text || "").replace(/&/g, " and ").replace(/[;/_+|"“”()[\]]+/g, " "))
            .split(" ").filter(function(word) { return word && !/^(a|an|the)$/.test(word); });
    }
    function plain(text) { return String(text || "").replace(/[([][^)\]]*[)\]]/g, " "); }
    var have = words(plain(name)), full = words(plain(title));
    var main = words(plain(title).split(/:| - /)[0]);
    var credit = words(author + " " + (by || "")), signed = words(name + " " + (by || ""));
    var known = words(author).filter(function(word) { return word.length > 2; });
    return main.length > 0 && main.every(function(word) { return have.indexOf(word) >= 0; })
        && have.every(function(word) {
            return full.indexOf(word) >= 0 || credit.indexOf(word) >= 0
                || /^(by|epub|mobi|azw3?|pdf|fb2|ebooks?|retail|novel|audiobooks?|unabridged|m4b|mp3|(1[5-9]|20)\d\d)$/.test(word);
        })
        && (!known.length || known.some(function(word) { return signed.indexOf(word) >= 0; }));
}

// Whether a label (a title, a series, a publisher, a file's name) says that this is another text under the
// book's name: a guide to it, a summary, a shortened or a dramatised version. It proves nothing when the
// book's own title has such a word.
function isOtherText(label, title) {
    var other = /\b(spark ?notes|spark publishing|cliff'?s? ?notes|york notes|shmoop|litcharts|gradesaver|bookrags|supersummary|instaread|blinkist|study guides?|literature guides?|summar(y|ies)|abridge(d|ment)|condensed|retold|graded readers?|(penguin|macmillan) readers|oxford bookworms|abr|graphic ?audio|dramati[sz]\w*|radio (drama|play)|bbc radio)\b/i;
    function plain(text) { return String(text || "").replace(/[\s_.\u2010-\u2015-]+/g, " ").replace(/\u2019/g, "'").replace(/\bun abridged/gi, "unabridged"); }
    return other.test(plain(label)) && !other.test(plain(title));
}

// Whether a file's own language, "en-US" or "", is another one. The app looks for English editions.
function isForeign(language) { return /^(?!en|und|mul|mis|zxx)[a-z]{2,3}([-_]|$)/i.test(String(language || "").trim()); }

// Whether an upload's name says that it is a translation. A word of the book's own title or author proves nothing.
function isTranslation(label, title, author) {
    var own = " " + titleKey(title + " " + author) + " ";
    var name = String(label || "").replace(/[_.]+/g, " ");
    if (/\benglish\b/i.test(name)) return false;
    var found = name.match(/[\[(](es|esp|spa|fr|fra|de|ger|deu|ita?|pt|pt-br|por|nl|pl|rus?|cat?|sv|tr|hu)[\])]|\btrad\b|\b(spanish|espa[nñ]ol|castellano|latino|catal[aà]n?|french|fran[cç]ais|german|deutsch|h[oö]rb(uch|[uü]cher)|italiano?|portugu[eê]se?|brazilian|dutch|nederlands|luisterboek|swedish|svensk|danish|dansk|norwegian|norsk|finnish|suomi|polish|polski|czech|hungarian|magyar|romanian|turkish|russian|ukrainian|greek|hindi|tamil|arabic|chinese|japanese|korean)(?![a-zà-ÿ])/ig) || [];
    return found.some(function(word) { return own.indexOf(" " + titleKey(word) + " ") < 0; });
}

// Whether an audiobook release clearly is all of this book, so it may start by itself.
function isThisRecording(row, title, author) {
    var piece = /\b(part|disc|cd)\s*\d/i;
    return isThisBook(row.title, row.author, title, author) && !isOtherText(row.title, title)
        && (!piece.test(row.title) || piece.test(title));
}

// search libgen for a book → its available editions (one row = one downloadable file)
// columns (verified 2026-06-27): [3]=year [4]=language [6]=size [7]=extension [8]=mirrors(md5)
function libgenSizeText(bytes) {
    var n = Number(bytes) || 0;
    if (n <= 0) return "";
    var units = ["B", "KB", "MB", "GB"];
    var i = 0;
    while (n >= 1024 && i < units.length - 1) { n /= 1024; ++i; }
    return (i === 0 ? String(n) : n.toFixed(n < 10 ? 1 : 0)) + " " + units[i];
}

// LibGen editions come from its Tankorent site file (sites/libgen.json): the
// site's addresses and its results table live there, so a moved mirror is an
// add-on update. `sites` is the TankorentSites service; returns a canceller.
function searchLibgen(title, author, done, sites) {
    var term = (title || "") + (author ? " " + author : "");
    if (!term.trim() || !sites) { done([]); return { cancel: function() {} }; }
    var request = sites.search("libgen", term, "books", function(rows, error) {
        if (error) console.warn("[LibGen] search failed (" + error + ")");
        var out = [];
        rows = rows || [];
        for (var i = 0; i < rows.length && out.length < 40; i++) {
            var row = rows[i] || {};
            var md5m = String(row.detailsUrl || "").match(/md5=([a-fA-F0-9]{32})/);
            if (!md5m) continue;
            var facts = row.facts || {};
            out.push({
                md5: md5m[1].toLowerCase(),
                format: String(facts.format || "").toLowerCase(),
                size: libgenSizeText(row.sizeBytes),
                sizeBytes: Number(row.sizeBytes) || 0,
                year: facts.year || "",
                language: facts.language || "",
                detailUrl: row.detailsUrl,
                title: row.title || "",
                exact: isThisBook(row.title, facts.author, title, author)
                    && !isOtherText([row.title, facts.series, facts.publisher].join(" | "), title),
                best: false
            });
        }
        // Cascade to the best-available renderable tier, then recommend the first that is this book, in English.
        // LibGen answers with related titles too, in any order.
        var tier = cascadeEditions(out);
        var clear = tier.filter(function(e) { return e.exact && /^(en|$)/i.test(e.language); });
        var same = tier.filter(function(e) { return e.exact && clear.indexOf(e) < 0; });
        var shown = clear.concat(same, tier.filter(function(e) { return !e.exact; })).slice(0, 12);
        if (clear.length) shown[0].best = true;
        done(shown, shown.length === 0 && out.length > 0);
    });
    return { cancel: function() { sites.cancel(request); } };
}
