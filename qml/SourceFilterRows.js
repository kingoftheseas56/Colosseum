.pragma library

// The one set of rules behind source filters: which provider a row belongs to, and which
// resolution pill it counts under. Used by the title page's Sources sheet and by the
// player's Sources drawer, so both always offer the same choices.

var QUALITIES = ["all", "4K", "1080p", "720p", "SD"];

function providerKey(row) {
    if (row.vaultLocal) return "vault-local";
    if (row.homeServer) return "home-server:" + row.connectionId;
    return row.nuvio ? "nuvio" : "stremio:" + (row.addonName || "?");
}

// Native plugins share a menu entry. Stremio add-ons follow the existing row order.
function providerOptions(rows) {
    var all = { key: "all", label: qsTr("All"), count: rows.length };
    var nuvio = { key: "nuvio", label: qsTr("Nuvio"), count: 0 };
    var byKey = ({ nuvio: nuvio });
    var stremio = [];
    var homeServers = [];
    var localCopies = [];
    for (var i = 0; i < rows.length; ++i) {
        var row = rows[i];
        var key = providerKey(row);
        if (!byKey[key]) {
            var option = { key: key, label: row.vaultLocal ? qsTr("Your Copy") : row.addonName || "?", count: 0 };
            byKey[key] = option;
            if (row.vaultLocal) localCopies.push(option);
            else if (row.homeServer) homeServers.push(option);
            else stremio.push(option);
        }
        ++byKey[key].count;
    }
    if (nuvio.count && byKey["stremio:Nuvio"])
        byKey["stremio:Nuvio"].label = qsTr("Nuvio (Stremio)");
    return [all].concat(localCopies, homeServers, nuvio.count ? [nuvio] : [], stremio);
}

// ---- the player's side: its rows carry a quality LINE ("4K DV | HDR") ----

function resolution(row) {
    var text = String(row.resolution || row.quality || "").toLowerCase();
    if (/2160p|\b4k\b|\buhd\b/.test(text)) return "4K";
    if (/1080p/.test(text)) return "1080p";
    if (/720p/.test(text)) return "720p";
    return "SD";
}

// [{index, source}]: index is the row's place in the FULL list, which is what the player
// switches by. A filtered row must never be played by its place in the filtered list.
function pick(rows, provider, quality) {
    var out = [];
    for (var i = 0; i < rows.length; ++i) {
        if (provider !== "all" && providerKey(rows[i]) !== provider) continue;
        if (quality !== "all" && resolution(rows[i]) !== quality) continue;
        out.push({ index: i, source: rows[i] });
    }
    return out;
}

// What the shared SourceRow needs, plus the facts the narrow drawer shows on one line.
function displayRow(row) {
    return Object.assign({}, row, { quality: resolution(row) });
}

function details(row) {
    var out = [];
    var range = String(row.quality || "").replace(/^(?:4K|2160p|1080p|720p|480p|SD)\b\s*/i, "")
                                         .replace(/\s*\|\s*/g, " ").trim();
    if (range.length) out.push(range);
    if (row.size) out.push(String(row.size));
    var seeders = Number(row.seeders);
    if (seeders >= 0 && !row.homeServer && String(row.streamKind || "Torrent") === "Torrent")
        out.push(qsTr("%1 seeders").arg(seeders));
    return out.length ? [out.join(" · ")] : [];
}
