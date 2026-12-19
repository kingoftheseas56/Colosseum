// AudiobookReleases.js: Biblio's audiobook editions from an installed
// Tankorent site file (search + book page through TankorentSites). No site
// address, page layout or tracker list lives here: the site file has them.
// Releases supply upload facts, never canonical work or recording identity.
.pragma library

var SITE = "audiobookbay";

function isBundleTitle(title) {
    var text = String(title || "").trim();
    if (/\b(?:box\s*set|collection)\b/i.test(text)) return true;
    if (/\b(?:parts?|episodes?|chapters?|discs?)\s*#?\s*\d+\s*[-–—]\s*\d+\b/i.test(text))
        return false;
    var range = /(?:\b(?:books?|series|vol(?:ume)?s?)\s*#?\s*|#\s*)(\d{1,2})\s*[-–—]\s*(\d{1,2})\b/i.exec(text);
    if (!range) range = /(?:^|\s)(\d{1,2})\s*[-–—]\s*(\d{1,2})$/.exec(text);
    return !!range && Number(range[2]) > Number(range[1]);
}

// "Title - Author" release names: split the credit off when it looks like one.
function splitCredit(name) {
    var title = String(name || "").trim(), author = "";
    var dash = title.lastIndexOf(" - ");
    if (dash > 0 && dash < title.length - 3) {
        var after = title.substring(dash + 3).trim();
        if (after && after.length <= 60 && after.indexOf("/") < 0 && after.indexOf("[") < 0 && !/^[0-9]/.test(after)) {
            author = after; title = title.substring(0, dash).trim();
        }
    }
    return { title: title, author: author };
}

// The last path segment names the release; it is what downloads keep as sourceRef.
function slugOf(url) {
    var path = String(url || "").replace(/[?#].*$/, "").replace(/\/+$/, "");
    var name = path.substring(path.lastIndexOf("/") + 1);
    try { return decodeURIComponent(name); } catch (e) { return name; }
}

function humanSize(bytes) {
    var n = Number(bytes);
    if (!(n > 0)) return "";
    if (n >= 1e9) return (n / 1e9).toFixed(2) + " GB";
    return (n / 1e6).toFixed(2) + " MB";
}

function abridgementOf(edition) {
    var e = String(edition || "").trim().toLowerCase();
    return e === "unabridged" ? "unabridged" : e === "abridged" ? "abridged"
         : (e === "dramatization" || e === "dramatized") ? "dramatized" : "";
}

function searchTerm(title, author) {
    return ((title || "") + (author ? " " + author : "")).trim().toLowerCase();
}

// Words that can't establish relevance on their own.
var STOP = { "the": 1, "and": 1, "for": 1, "with": 1, "book": 1, "series": 1,
             "audiobook": 1, "unabridged": 1, "novel": 1, "volume": 1 };

// Keep only rows sharing a meaningful word with the requested book, so an
// unrelated page (a redirect, no-match filler) collapses to nothing.
function relevantRows(rows, title, author) {
    var raw = ((title || "") + " " + (author || "")).toLowerCase().match(/[a-z0-9]{3,}/g) || [];
    var words = raw.filter(function(w) { return !STOP[w]; });
    if (words.length === 0) words = raw;
    if (words.length === 0) return rows;
    var out = [];
    for (var i = 0; i < rows.length; i++) {
        var hay = ((rows[i].title || "") + " " + (rows[i].author || "")).toLowerCase();
        for (var j = 0; j < words.length; j++) {
            if (hay.indexOf(words[j]) >= 0) { out.push(rows[i]); break; }
        }
    }
    return out;
}

var detailUrls = Object.create(null);   // slug -> book page, from searches

function listing(row) {
    var credit = splitCredit(row.title);
    var slug = slugOf(row.detailsUrl);
    if (slug) detailUrls[slug] = row.detailsUrl;
    return {
        slug: slug, detailUrl: row.detailsUrl, detailsUrl: row.detailsUrl,
        title: credit.title, author: credit.author, cover: "", language: "", format: "",
        size: humanSize(row.sizeBytes), seeders: undefined, posted: row.published || "",
        bundle: isBundleTitle(credit.title)
    };
}

// done(page, error): page = { rows, page, hasMore, stale, offline }. The site
// search returns one page; later pages are reported as exhausted.
function search(term, page, done, service) {
    var n = Number(page) >= 1 ? Math.floor(Number(page)) : 1;
    var query = String(term || "").trim();
    var empty = { rows: [], page: n, hasMore: false, stale: false, offline: false };
    if (!query || n > 1) { done(empty); return { cancel: function() {} }; }
    if (!service) { done(Object.assign({}, empty, { offline: true }), "not-installed"); return { cancel: function() {} }; }
    var request = service.search(SITE, query, "audiobooks", function(rows, error) {
        if (error) {
            console.warn("[AudioBookBay] search failed (" + error + ")");
            done(Object.assign({}, empty, { offline: true }), error);
            return;
        }
        done(Object.assign({}, empty, { rows: (rows || []).filter(function(r) { return r && r.detailsUrl; }).map(listing) }));
    });
    return { cancel: function() { service.cancel(request); } };
}

// done(facts, error): the book page's upload facts, infoHash required.
function fetchDetail(ref, done, service) {
    var url = /^https:\/\//.test(String(ref || "")) ? String(ref) : detailUrls[String(ref || "")];
    if (!url) { done(null, "invalid-detail"); return { cancel: function() {} }; }
    if (!service) { done(null, "not-installed"); return { cancel: function() {} }; }
    var request = service.resolve(SITE, url, function(facts, error) {
        if (error || !facts || !/^[a-f0-9]{40}$/.test(facts.infoHash || "") || !facts.title) {
            if (error) console.warn("[AudioBookBay] detail failed (" + error + ")");
            done(null, error || "invalid-response");
            return;
        }
        done({
            title: facts.title, infoHash: facts.infoHash, author: facts.author || "",
            narrator: String(facts.narrator || "").split(", ").filter(Boolean),
            format: facts.format || "", bitrate: facts.bitrate || "",
            abridgement: abridgementOf(facts.edition), language: facts.language || "",
            size: humanSize(facts.size),
            trackers: String([facts.announce, facts.trackers].filter(Boolean).join(", ")).split(", ").filter(Boolean)
        });
    });
    return { cancel: function() { service.cancel(request); } };
}

// The adapter AudiobookSmartDownload expects.
function adapter(service) {
    return {
        search: function(term, page, done) { return search(term, page, done, service); },
        detail: function(ref, done) { return fetchDetail(ref, done, service); },
        searchTerm: searchTerm,
        relevantRows: relevantRows
    };
}

// A book page owns this temporary catalogue. A listing is never a library ID.
// The page lists every upload that names the book; the user picks the edition
// (Hemanth 2026-12-17: strict work matching hid real editions).
function workMatches(matcher, title, author, releaseTitle, releaseAuthor) {
    if (!title || !author || !releaseTitle || !releaseAuthor) return false;
    if (matcher && typeof matcher.matchesWork === "function")
        return matcher.matchesWork(title, author, releaseTitle, releaseAuthor);
    return title.trim().toLowerCase() === releaseTitle.trim().toLowerCase()
        && author.trim().toLowerCase() === releaseAuthor.trim().toLowerCase();
}

function editionFor(matcher, title, author, row, facts) {
    if (!facts || !facts.title || !facts.infoHash || facts.audioFileCount === 0 && facts.fileCount > 0)
        return null;
    const credit = facts.author || row.author || "";
    let name = facts.title.trim();
    for (const suffix of [credit, row.author]) {
        if (suffix && name.toLowerCase().endsWith(" - " + suffix.toLowerCase()))
            name = name.slice(0, -suffix.length - 3).trim();
    }
    return Object.assign({}, row, {
        title: name, author: credit, language: facts.language || row.language,
        format: facts.format || row.format, abridgement: facts.abridgement || "",
        narrators: facts.narrator || [], infoHash: facts.infoHash, trackers: facts.trackers || [],
        size: facts.size || row.size
    });
}

// done(rows, failed, complete)
function bookCatalogue(title, author, matcher, done, service) {
    const pending = [];
    const seen = Object.create(null);
    const rows = [];
    let cancelled = false, failed = false, triedTitle = false, searchHandle, detailHandle;
    function next() {
        if (cancelled) return;
        if (!pending.length) {
            // AudioBookBay's search can bury the book under the author's
            // other titles ("a game of thrones george r. r. martin" finds no
            // English Game of Thrones); the title alone finds it.
            if (!rows.length && !triedTitle && author) {
                triedTitle = true;
                run(String(title || "").trim().toLowerCase());
                return;
            }
            done(rows.slice(), failed, true);
            return;
        }
        const row = pending.shift();
        detailHandle = fetchDetail(row.detailsUrl || row.slug, function(facts, error) {
            if (cancelled) return;
            if (error || !facts) failed = true;
            const edition = editionFor(matcher, title, author, row, facts);
            if (edition && !rows.some(function(item) { return item.infoHash === edition.infoHash; })) {
                rows.push(edition);
                if (pending.length) done(rows.slice(), false, false);
            }
            next();
        }, service);
    }
    function run(term) {
        searchHandle = search(term, 1, function(page, error) {
            if (cancelled || (page && page.stale && !error)) return;
            if (error || !page || page.offline) {
                done(rows.slice(), true, true);
                return;
            }
            // Box sets stay out: a pick here is filed as this one book.
            for (const row of relevantRows(page.rows || [], title, "")) {
                if (!row.slug || seen[row.slug] || isBundleTitle(row.title + " " + row.author)) continue;
                seen[row.slug] = true;
                pending.push(row);
            }
            next();
        }, service);
    }
    run(searchTerm(title, author));
    return { cancel: function() {
        cancelled = true;
        if (searchHandle) searchHandle.cancel();
        if (detailHandle) detailHandle.cancel();
    }};
}
