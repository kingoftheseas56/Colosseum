.pragma library
// Native transport owns persistence, validation and network lifecycle. Bundled values
// are a declared starter snapshot, replaced atomically by validated API documents.
var _reader = null;
var _assetResolver = null;
var _subscribers = [];
var _generation = -1;
function setReader(reader) { _reader = reader; reload(); }
function setAssetResolver(resolver) { _assetResolver = resolver; }
function register(callback) { _subscribers.push(callback); if (_reader) callback(); }
function reload(generation) {
    if (generation !== undefined && generation === _generation) return;
    if (generation !== undefined) _generation = generation;
    for (var i = 0; i < _subscribers.length; ++i) _subscribers[i]();
}
function document(key) {
    // Q_INVOKABLE QVariantMaps contain Qt sequences, which are not JavaScript arrays.
    // Normalize the JSON contract before adapters map/filter or resolve nested assets.
    return _reader ? JSON.parse(JSON.stringify(_reader(key) || {})) : {};
}
function asset(path) { return _assetResolver ? _assetResolver(String(path || "")) : path; }

// Keep the logical artwork source available to catalogue actions. Resolve only when rendering.
function visual(path, content, fallback) {
    var source = String(path || "");
    var original = fallback === undefined ? source : fallback;
    if (!source || !content || typeof content.artworkUrl !== "function") return original;
    return (content.artworkGeneration, content.artworkUrl(source)) || original;
}

function entryCover(entry, source, store) {
    if (source) return visual(source, store)
    const mal = String(entry.malId || "")
    const volume = String(entry.requestedVolumeNumber || "")
    const apple = String(entry.appleId || (entry.ratingSource === "Apple Books" ? entry.id : "") || "")
    const identity = String(entry.id || "")
    if (/^\d+$/.test(mal) && /^[1-9]\d*$/.test(volume))
        return visual("assets/universes/catalogue/mal/" + mal + "/volume-" + volume + ".jpg", store, "")
    if (/^\d+$/.test(apple))
        return visual("assets/universes/catalogue/apple-books/" + apple + ".jpg", store, "")
    if (entry.ratingSource === "Cinemeta" && !entry.requestedSeason && !entry.season && /^tt\d{7,}$/.test(identity))
        return visual("assets/universes/catalogue/cinemeta/" + identity + ".jpg", store, "")
    if (entry.medium === "comic") {
        const posts = /^gc:posts:([1-9]\d*)$/.exec(identity)
        const series = /^gcd:([1-9]\d*)$/.exec(identity)
        if (posts)
            return visual("assets/universes/catalogue/getcomics/posts-" + posts[1] + ".jpg",
                                          store, "")
        const catalogueUrl = String(entry.catalogueUrl || "").replace(/\/$/, "")
        const gcdId = String(entry.gcdId || "")
        if (series && (!gcdId || gcdId === series[1])
                && (catalogueUrl ? catalogueUrl.endsWith("/series/" + series[1]) : gcdId === series[1]))
            return visual("assets/universes/catalogue/gcd/series-" + series[1] + ".jpg",
                                          store, "")
    }
    return ""
}

// A See All page can outlive the manifest request without losing its scroll position.
function posterCandidates(entry, candidates, store) {
    var source = entry.sourceCover !== undefined ? entry.sourceCover : (candidates[0] || "");
    var first = entryCover(entry, source, store);
    var result = first ? [first] : [];
    for (var i = 0; i < candidates.length; ++i) {
        var candidate = visual(candidates[i], store);
        if (candidate && result.indexOf(candidate) < 0) result.push(candidate);
    }
    return result;
}

function resolveAssets(value) {
    if (typeof value === "string") return value.indexOf("../assets/") === 0 ? asset(value) : value;
    if (!value || typeof value !== "object") return value;
    if (Array.isArray(value)) return value.map(resolveAssets);
    var out = {};
    for (var key in value) out[key] = resolveAssets(value[key]);
    return out;
}
