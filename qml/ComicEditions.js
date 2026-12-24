.pragma library

// Rows for the Collected Editions tab, from one series record in comics_db.json.
var shelves = ["Compendium", "Omnibus", "Complete Library", "Ultimate Collection", "Epic Collection",
               "Absolute", "Deluxe", "Hardcover", "Trade Paperback", "Graphic Novel", "Other"]

function list(series) { return series && series.editions ? series.editions : [] }

function rows(series) {
    function place(format) { var i = shelves.indexOf(format); return i < 0 ? shelves.length : i }
    return list(series).map(function(edition, index) {
        var year = String(edition.published || "").match(/\d{4}/)   // "[October] 2017"
        var isbn = String(edition.isbn || "").replace(/-/g, "")
        return {
            id: String(edition.locg_comic_id || edition.slug || ""),
            name: displayTitle(edition.display_title || edition.title, series.title),
            group: edition.format || "Other",
            meta: [edition.creators, edition.pages ? qsTr("%1 pages").arg(edition.pages) : "", year ? year[0] : ""]
                .filter(Boolean).join("  ·  "),
            opening: edition.description || "",
            image: edition.cover || (isbn ? "https://images.penguinrandomhouse.com/cover/" + isbn : ""),
            edition: edition, index: index
        }
    }).filter(function(row) { return row.id }).sort(function(a, b) {
        return place(a.group) - place(b.group) || a.group.localeCompare(b.group) || a.index - b.index
    })
}

// On the series' own page its name in front of every edition says nothing.
function displayTitle(title, series) {
    var text = String(title || ""), start = String(series || "")
    if (!start || text.toLowerCase().indexOf(start.toLowerCase()) !== 0) return text
    var rest = text.slice(start.length).replace(/^[\s:,.\/–—\-]+/, "")
    return rest.length >= 2 ? rest : text
}

function postUrl(edition) {
    var source = (edition.sources || []).find(function(s) {
        return !s.fanMade && s.available !== false && (s.confidenceClass === "exact" || s.confidenceClass === "strong")
    })
    return source ? source.postUrl || "" : edition.available ? edition.getcomics_post || "" : ""
}

function creators(series) {
    return list(series).map(function(e) { return e.creators }).filter(function(name, i, all) {
        return name && all.indexOf(name) === i
    }).slice(0, 3).join(", ")
}

function synopsis(series) {
    if (series && series.synopsis) return String(series.synopsis)
    var told = list(series).find(function(e) { return e.description })
    return told ? told.description : ""
}
