.pragma library
.import "UniverseContentApi.js" as ContentApi

// The content publication retains these immutable URLs across revisions. The
// former bundle keys also occur in cached atlas and arc documents.
var posterDirectory = "../assets/universes/one-piece/east-blue/";
var posterDigests = {
    "canon/romance-dawn.png": "664e29835d7a06d2d6d535cb1c1a4c4ce5a773941ec2838313d250461f03d1c3",
    "canon/orange-town.png": "43851ee34e4f767811a8c9ed4ced007f3538cb47a2d4916a9c8ead8550f45644",
    "canon/syrup-village.png": "5109f1a4cae12026043fc637a967307fc0d88365150128be8eae02f1f4ff8e1f",
    "canon/baratie.png": "b97660bf9eb205a9136d34684476456f62d0e314d7919082a0c89fbd5bc5f46b",
    "canon/arlong-park.png": "5a6fe69779d51e053ac4c3471dfcb342085536cb1eec6c715812f267072b8d3b",
    "canon/loguetown.png": "18de2aa64f3f9876132d557563ed7e072910acfc1c53231a3d143eba37b8c7a4",
    "noncanon/01-ganzack.png": "28f382775d0f1e11068c007a51b1a6f80bd6c97902f323b2b5636a15fd0ef611",
    "noncanon/02-one-piece-movie.png": "5033a276c2fff0dacd6ab88cf352dc4e50a4075088e3e76b009273a64885da99",
    "noncanon/03-oceans-navel.png": "61ee5ee429727d7e25c759f8f7b65b5b7214ce21fdcfd7a6118eb9dacfb97406",
    "noncanon/04-jangos-dance-carnival.png": "fb58b57a5e233bd9e6bc87986d6b4fb9e7fb78c40483325817f6618cda30b710",
    "noncanon/05-clockwork-island.png": "8f72b0f5fb15a641966cf59fd5d0a05f5fcc9624b34788159f2445708c41faab"
};

function publishedPoster(key) {
    if (!Object.prototype.hasOwnProperty.call(posterDigests, key)) return "";
    return "https://colosseum-content-api.colosseum-watchparty-relay.workers.dev/assets/content/"
        + posterDigests[key] + ".webp";
}

function resolvePoster(source) {
    var raw = String(source || "");
    if (raw.indexOf(posterDirectory) !== 0) return raw;
    return publishedPoster(raw.slice(posterDirectory.length)) || raw;
}

// Static atlas geometry and Index payloads. Story/provider metadata remains in
// OnePieceEastBlueData.js; these records only bind the fitted plate to native UI.
var canonMarkers = [
    { id: "romance", x: 0.11131, y: 0.35208, badge: "../assets/universes/one-piece/east-blue-markers/romance.png", poster: publishedPoster("canon/romance-dawn.png") },
    { id: "orange", x: 0.41500, y: 0.31667, badge: "../assets/universes/one-piece/east-blue-markers/orange.png", poster: publishedPoster("canon/orange-town.png") },
    { id: "syrup", x: 0.61500, y: 0.41200, badge: "../assets/universes/one-piece/east-blue-markers/syrup.png", poster: publishedPoster("canon/syrup-village.png") },
    { id: "baratie", x: 0.35000, y: 0.64000, badge: "../assets/universes/one-piece/east-blue-markers/baratie.png", poster: publishedPoster("canon/baratie.png") },
    { id: "arlong", x: 0.80000, y: 0.35000, badge: "../assets/universes/one-piece/east-blue-markers/arlong.png", poster: publishedPoster("canon/arlong-park.png") },
    { id: "loguetown", x: 0.75000, y: 0.69000, badge: "../assets/universes/one-piece/east-blue-markers/loguetown.png", poster: publishedPoster("canon/loguetown.png") }
];

function badgeSource(id) {
    var data = typeof ContentApi !== "undefined" ? ContentApi.document("tribute-one-piece-east-blue") : {};
    if (data.artByArc && data.artByArc[id]) return ContentApi.resolveAssets(data.artByArc[id]).badgeSource;
    for (var i = 0; i < canonMarkers.length; ++i)
        if (canonMarkers[i].id === id)
            return canonMarkers[i].badge;
    return "";
}

function bannerSource(id) {
    var data = typeof ContentApi !== "undefined" ? ContentApi.document("tribute-one-piece-east-blue") : {};
    if (data.artByArc && data.artByArc[id]) return ContentApi.resolveAssets(data.artByArc[id]).posterSource;
    for (var i = 0; i < canonMarkers.length; ++i)
        if (canonMarkers[i].id === id)
            return "../assets/universes/one-piece/east-blue/banners/" + id + ".png";
    return "";
}

var nonCanonEntries = [
    { id: "ganzack", title: "One Piece: Defeat Him! The Pirate Ganzack!", year: "1998", kindLabel: "OVA", placement: "Between Orange Town and Syrup Village", poster: publishedPoster("noncanon/01-ganzack.png"), entry: { id: "tt1012788", type: "movie", title: "One Piece: Defeat Him! The Pirate Ganzack!", year: "1998" } },
    { id: "one-piece-movie", title: "One Piece: The Movie", year: "2000", kindLabel: "MOVIE 1", placement: "Between Syrup Village and Baratie", poster: publishedPoster("noncanon/02-one-piece-movie.png"), entry: { id: "tt0814243", type: "movie", title: "One Piece: The Movie", year: "2000" } },
    { id: "oceans-navel", title: "Adventure in the Ocean's Navel", year: "2000", kindLabel: "TV SPECIAL 1", placement: "Near Loguetown · between episodes 52 and 53", poster: publishedPoster("noncanon/03-oceans-navel.png"), entry: { id: "tt0975705", type: "movie", title: "Adventure in the Ocean's Navel", year: "2000" } },
    { id: "jangos-dance-carnival", title: "Jango's Dance Carnival", year: "2001", kindLabel: "THEATRICAL SHORT", placement: "After Arlong Park · before Reverse Mountain", poster: publishedPoster("noncanon/04-jangos-dance-carnival.png"), entry: null },
    { id: "clockwork-island", title: "Clockwork Island Adventure", year: "2001", kindLabel: "MOVIE 2", placement: "After Loguetown · before Reverse Mountain", poster: publishedPoster("noncanon/05-clockwork-island.png"), entry: { id: "tt0832449", type: "movie", title: "Clockwork Island Adventure", year: "2001" } }
];

function canonMarker(id) {
    for (var i = 0; i < canonMarkers.length; ++i)
        if (canonMarkers[i].id === id) return canonMarkers[i];
    return canonMarkers[0];
}

function nonCanonEntry(id) {
    for (var i = 0; i < nonCanonEntries.length; ++i)
        if (nonCanonEntries[i].id === id) return nonCanonEntries[i];
    return null;
}

// Bundled values above are the offline starter snapshot.
function syncContent() {
    if (typeof ContentApi === "undefined") return;
    var data = ContentApi.document("tribute-one-piece-east-blue").atlas;
    if (!data || !Object.keys(data).length) return;
    for (var field of ["canonMarkers", "nonCanonEntries"]) {
        if (!Array.isArray(data[field])) continue;
        data[field] = data[field].map(function (item) {
            return item ? Object.assign({}, item, { poster: resolvePoster(item.poster) }) : item;
        });
    }
    data = ContentApi.resolveAssets(data);
    if (data.canonMarkers !== undefined && (Array.isArray(canonMarkers) ? Array.isArray(data.canonMarkers) : typeof data.canonMarkers === typeof canonMarkers)) canonMarkers = data.canonMarkers;
    if (data.nonCanonEntries !== undefined && (Array.isArray(nonCanonEntries) ? Array.isArray(data.nonCanonEntries) : typeof data.nonCanonEntries === typeof nonCanonEntries)) nonCanonEntries = data.nonCanonEntries;
}
if (typeof ContentApi !== "undefined") ContentApi.register(syncContent);
