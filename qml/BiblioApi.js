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

function cap(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : s; }

// Publisher blurbs lead with marketing noise (bestseller badges, film tie-ins, copy counts,
// asterisks). Scrub it so neither the tagline nor the drop-capped synopsis opens on a shout.
function cleanBlurb(s) {
    var d = plainBookSynopsis(s).replace(/\*+/g, " ");
    var noise = [
        /^(?:a series\s*)?the book behind the [^.]{0,200}season of [^.]{0,200}\.\s*/i,
        /(the\s+)?(instant\s+)?#?\s*1?\s*(international|new york times|usa today|sunday times|national|wall street journal)\s+bestsell\w*/ig,
        /(instant\s+)?#?\s*1\s+bestsell\w*/ig,
        /now a (major )?(motion picture|netflix|hbo|apple tv\+?|prime video|major series|tv series|film)[^.!?]*/ig,
        /soon to be[^.!?]*/ig,
        /over [\d,.]+\s*(million|thousand)?\s*copies sold[^.!?]*/ig,
        /translated into[^.!?]*/ig,
        /(a|an)?\s*(reese'?s|oprah'?s|today show|good morning america|gma|jenna'?s)\s*book club( pick)?/ig,
        /(winner|finalist)\s+(of|for)\b[^.!?]*/ig,
        /\b\d+\s+best books?\b[^.!?]*/ig,
        /\bhugo award[^.!?]*/ig,
        /\b(reader'?s?|readers?')\s+(pick|favorite)\b[^.!?]*/ig,
        /\bworldwide phenomenon\b[^.!?]*/ig,
        /\bnational book award[^.!?]*/ig,
        /named (a|one of)[^.!?]*best book[^.!?]*/ig
    ];
    for (var i = 0; i < noise.length; i++) d = d.replace(noise[i], " ");
    return d.replace(/^[\s•\-–—:#"'.,!]+/, "").replace(/\s{2,}/g, " ").trim();
}

// a candidate tagline that still smells of marketing (or SHOUTS in caps) isn't a hook — drop it
function looksMarketing(s) {
    if (/bestsell|motion picture|book club|copies sold|award|netflix|oprah|reese|#\s*1\b/i.test(s)) return true;
    var caps = (s.match(/[A-Z]/g) || []).length, letters = (s.match(/[a-zA-Z]/g) || []).length;
    return letters > 0 && caps / letters > 0.5;
}

// Lift the hero tagline out of the (cleaned) blurb. HIGH PRECISION ONLY: a clean hook clause that
// follows a colon — "…award-winning author X: the girl who wouldn't die…. Story…" — which also strips
// the marketing preamble so the synopsis opens at the story. Any other shape → no tagline (the layout
// omits it gracefully). Better an honest title-page with no tagline than a garbage one.
// Keep the synopsis to a readable paragraph — publisher blurbs run to half a page. Cut at a sentence
// boundary near the cap, else a word boundary, and add an ellipsis.
function clampSynopsis(s, max) {
    s = String(s || "").trim();
    if (s.length <= max) return s;
    var cut = s.substring(0, max);
    var end = Math.max(cut.lastIndexOf(". "), cut.lastIndexOf("! "), cut.lastIndexOf("? "));
    if (end > max * 0.55) return cut.substring(0, end + 1).trim();
    var sp = cut.lastIndexOf(" ");
    return cut.substring(0, sp > 0 ? sp : max).trim() + "…";
}

function splitTagline(desc) {
    var d = cleanBlurb(desc);
    if (!d) return { tagline: "", body: "" };
    var colon = d.match(/^[^.!?:]{8,170}:\s+([A-Za-z“"'][^:;]{14,130}?[.!?])\s+(.+)$/);
    if (colon) {
        var hook = colon[1].trim();
        if (!looksMarketing(hook) && !/\.\.\.$/.test(hook))
            return { tagline: cap(hook), body: colon[2].trim() };
    }
    return { tagline: "", body: d };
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
        synopsis: clampSynopsis(split.body || stripHtml(r.description), 400),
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
// delivery layer is AudioBookBay (AbbApi.js), exactly like ebook = Apple + LibGen.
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
        synopsis: clampSynopsis(split.body || stripHtml(r.description), 400),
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
// LIBGEN — the delivery layer. Recreates TB2's LibGenScraper (C++) in QML JS:
// search libgen.li by title+author, scrape the result table, list the available
// editions (format · size · year · language + md5). Opening an edition links to its
// libgen page to download (full in-app streaming download needs the native engine —
// a follow-up). libgen.li verified reachable 2026-06-27 (.is/.rs are not, here).
// ───────────────────────────────────────────────────────────────────────────

var LIBGEN = "https://libgen.li";
var LIBGEN_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

// libgen.li is flaky — a slow reply used to hang forever or land a partial page (few/no
// editions for a book that actually has dozens). So: a 25s timeout + ONE retry, and a settled
// guard so timeout + late-DONE can't both fire. The caller adds a cache-buster (below) so the
// image disk-cache never serves a stale/partial scrape.
function requestText(url, done, attempt) {
    attempt = attempt || 0;
    var xhr = new XMLHttpRequest();
    var settled = false;
    function retryOrFail(v) {
        if (settled) return; settled = true;
        if (attempt < 1) { requestText(url, done, attempt + 1); return; }   // one fresh retry
        done(v);
    }
    function ok(v) { if (settled) return; settled = true; done(v); }
    xhr.timeout = 25000;
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        if (xhr.status < 200 || xhr.status >= 300) { retryOrFail(null); return; }
        ok(xhr.responseText);
    };
    xhr.ontimeout = function() { retryOrFail(null); };
    xhr.onerror = function() { retryOrFail(null); };
    xhr.open("GET", url);
    try { xhr.setRequestHeader("User-Agent", LIBGEN_UA); } catch (e) {}
    xhr.send();
}

function cellsOf(rowHtml) {
    var cells = [], re = /<td[^>]*>([\s\S]*?)<\/td>/gi, m;
    while ((m = re.exec(rowHtml)) !== null) cells.push(m[1]);
    return cells;
}

// Format policy (shared): the reader renders epub/mobi/fb2/azw3/pdf (getEngineCandidates).
// Arc 14 D6 ground-truth (2026-08-21): AZW3 is KF8 in a PalmDB container — the vendored
// engine's mobi.js detects it by content (PalmDB 'BOOKMOBI' magic, not extension) and opens
// it through the same reflowable MOBI/KF8 path as .mobi, so it TTS's the same as mobi/fb2.
// Preference is TTS-aware — reflowable + read-aloud-capable formats (epub, then mobi/fb2/azw3)
// beat fixed-layout PDF, which the reader can't TTS. djvu/cbz and anything else the reader
// can't open (no engine path exists for DJVU at all) score 0 and are hidden. LibGen shows
// only the best-available tier.
var LIBGEN_FORMAT_TIER = { epub: 3, mobi: 2, fb2: 2, azw3: 2, pdf: 1 };   // absent = not renderable → hidden
function libgenFormatTier(fmt, epubOnly) {
    var ext = String(fmt || '').toLowerCase().trim();
    return epubOnly && ext !== 'epub' ? 0 : (LIBGEN_FORMAT_TIER[ext] || 0);
}

function readableDownloadedPath(path, epubOnly) {
    return !!path && (!epubOnly || /\.epub$/i.test(String(path)));
}

function downloadedEditionPath(book, books, torrents, epubOnly) {
    if (!book || !book.editionId) return '';
    var path = book.editionTransport === 'books' && books ? books.localBook(book.editionId)
        : book.editionTransport === 'torrent' && torrents ? torrents.localFile(book.editionId) : '';
    return readableDownloadedPath(path, epubOnly) ? String(path) : '';
}
// Keep only the highest-preference tier present (epub → mobi/fb2 → pdf), dropping the rest
// and every non-renderable format. Returns [] when nothing is readable.
function cascadeEditions(editions, epubOnly) {
    var renderable = [];
    for (var i = 0; i < editions.length; i++)
        if (libgenFormatTier(editions[i].format, epubOnly) > 0) renderable.push(editions[i]);
    if (!renderable.length) return [];
    var top = 0;
    for (var j = 0; j < renderable.length; j++) {
        var t = libgenFormatTier(renderable[j].format, epubOnly);
        if (t > top) top = t;
    }
    return renderable.filter(function (e) { return libgenFormatTier(e.format, epubOnly) === top; });
}

// search libgen for a book → its available editions (one row = one downloadable file)
// columns (verified 2026-06-27): [3]=year [4]=language [6]=size [7]=extension [8]=mirrors(md5)
function searchLibgen(title, author, done, epubOnly) {
    var term = (title || "") + (author ? " " + author : "");
    if (!term.trim()) { done([]); return; }
    // &nc= cache-buster: the app's shared NAM prefers-cache (built for images) — without a unique
    // param a slow/partial first scrape gets cached and every later view shows the stunted list.
    var url = LIBGEN + "/index.php?req=" + encodeURIComponent(term)
            + "&topics%5B%5D=l&topics%5B%5D=f&nc=" + Date.now();
    requestText(url, function(html) {
        if (!html) { done([]); return; }
        var tm = html.match(/<table[^>]*id="tablelibgen"[^>]*>([\s\S]*?)<\/table>/i);
        if (!tm) { done([]); return; }
        var body = tm[1].replace(/<(br|wbr|hr)\s*\/?>/gi, " ");
        var rows = body.match(/<tr[^>]*>[\s\S]*?<\/tr>/gi) || [];
        var out = [];
        for (var i = 0; i < rows.length; i++) {
            var md5m = rows[i].match(/(?:ads|get)\.php\?[^"']*md5=([a-fA-F0-9]{32})/i);
            if (!md5m) continue;                       // skips the header row
            var c = cellsOf(rows[i]);
            if (c.length < 9) continue;
            var ed = {
                md5: md5m[1].toLowerCase(),
                format: stripHtml(c[7]).toLowerCase(),
                size: stripHtml(c[6]),
                year: stripHtml(c[3]),
                language: stripHtml(c[4]),
                detailUrl: LIBGEN + "/ads.php?md5=" + md5m[1],
                best: false
            };
            out.push(ed);
            if (out.length >= 40) break;   // gather generously; the cascade filters down a tier
        }
        // Cascade to the best-available renderable tier, then recommend the first of it.
        var shown = cascadeEditions(out, epubOnly).slice(0, 12);
        for (var k = 0; k < shown.length; k++) shown[k].best = (k === 0);
        done(shown, !!epubOnly && shown.length === 0 && out.length > 0);
    });
}
