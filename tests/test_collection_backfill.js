const fs = require("fs"), path = require("path")
const src = fs.readFileSync(path.join(__dirname, "..", "qml", "CollectionBackfill.js"), "utf8")
    .replace(/^\.pragma library\s*/m, "").replace(/^\.import .*$/gm, "")
const lib = {}
new Function("exports", src + "\nexports.seriesBaseId=seriesBaseId;exports.entryForTheatreSeries=entryForTheatreSeries;exports.entryForTankobanSeries=entryForTankobanSeries;exports.entryForBook=entryForBook;exports.titleKey=titleKey;exports.withProgressCovers=withProgressCovers;")(lib)
function assert(c, m) { if (!c) { console.error("FAIL: " + m); process.exit(1) } }

assert(lib.seriesBaseId("tt123:1:5") === "tt123", "strip tt episode")
assert(lib.seriesBaseId("mal:9:3:4") === "mal:9", "strip anime episode")
assert(lib.seriesBaseId("tt777") === "tt777", "movie id unchanged")

var ep = lib.entryForTheatreSeries({ kind: "episode", key: "show:one piece", title: "One Piece", art: "http://p.jpg" },
                                   [{ id: "tt0388629:13:585" }])
assert(ep.id === "tt0388629" && ep.type === "series" && ep.cover === "http://p.jpg", "theatre episode -> series base id + poster")
var mv = lib.entryForTheatreSeries({ kind: "movie", key: "movie:tt777", title: "A Movie", art: "http://m.jpg" }, [{ id: "tt777" }])
assert(mv.id === "tt777" && mv.type === "movie", "theatre movie -> id")

var mg = lib.entryForTankobanSeries({ kind: "manga", key: "manga:WC123", title: "Berserk", art: "file:///p.png" })
assert(mg.id === "Berserk" && mg.type === "manga", "manga -> title id")
var cm = lib.entryForTankobanSeries({ kind: "comic", key: "comic:gc:batman-slug", title: "Batman", art: "" })
assert(cm.id === "gc:batman-slug" && cm.type === "comic", "comic -> prefixed seriesId")

var bk = lib.entryForBook({ title: "Joe Country", author: "Mick Herron" }, "joe country|mick herron")
assert(bk.id === "joe country|mick herron" && bk.type === "book" && bk.payload.book.author === "Mick Herron", "book -> pairKey id + payload")
assert(lib.entryForTheatreSeries(null) === null && lib.entryForTankobanSeries({kind:"manga",title:""}) === null && lib.entryForBook(null, "x") === null, "null/empty safe")
assert(lib.titleKey("  The   Hobbit ") === "the hobbit", "titleKey normalizes")
assert(lib.titleKey("Joe Country") === lib.titleKey("joe country"), "titleKey case-insensitive")

var enriched = lib.withProgressCovers(
    [{ id: "joe country|", title: "Joe Country", cover: "" },
     { id: "hp|", title: "Harry Potter", cover: "" },
     { id: "keep|", title: "Kept", cover: "http://have.jpg" }],
    [{ title: "joe country", cover: "http://jc.jpg" }])
assert(enriched[0].cover === "http://jc.jpg", "fills missing cover from progress by title")
assert(enriched[1].cover === "", "no progress match -> stays blank")
assert(enriched[2].cover === "http://have.jpg", "existing cover preserved")
const main = fs.readFileSync(path.join(__dirname, "..", "qml", "Main.qml"), "utf8");
const backfillStart = main.indexOf("    function runCollectionBackfill() {");
const backfillEnd = main.indexOf("    // Fill covers for backfilled books", backfillStart);
assert(backfillStart >= 0 && backfillEnd > backfillStart, "locate the actual startup backfill");
const runBackfill = new Function("Collection", "LocalDownloads", "CollectionBackfill", "Books", "Audiobooks", "BiblioApi",
    main.slice(backfillStart, backfillEnd) + "\nrunCollectionBackfill();");
for (const alreadyBackfilled of [false, true]) {
    const saved = [
        bk,
        { id: "audiobook:work-1", title: bk.title, payload: { kind: "audiobook", recordingId: "recording-1" } },
        { id: "joe country|another author", title: bk.title, payload: { book: { author: "Another Author" } } },
        { id: "joe country|", title: bk.title, payload: { book: { author: "" } } }
    ];
    let marker = alreadyBackfilled;
    let writes = 0;
    const collection = {
        items: () => saved,
        has: (world, id) => world === "_meta" ? marker : saved.some(entry => entry.id === id),
        remove: (world, id) => { throw Error("backfill tried to delete " + world + " " + id); },
        add: (world, entry) => {
            ++writes;
            if (world === "_meta") marker = true;
            else saved.push(entry);
        }
    };
    const localDownloads = { series: () => [] };
    const books = { downloadedBooks: () => [{ title: bk.title, author: bk.payload.book.author }] };
    const biblio = { pairKey: (title, author) => lib.titleKey(title) + "|" + lib.titleKey(author) };
    const audiobooks = { downloadedAudiobooks: () => [{ title: bk.title, id: "audiobook:local" }] };
    runBackfill(collection, localDownloads, lib, books, audiobooks, biblio);
    runBackfill(collection, localDownloads, lib, books, audiobooks, biblio);
    assert(saved.length === 4 && saved[1].payload.recordingId === "recording-1",
        "backfill preserves the saved audiobook, both authored books and the ambiguous legacy entry");
    assert(writes === (alreadyBackfilled ? 0 : 1), "backfill sets the marker once without duplicating entries");
}
console.log("CollectionBackfill contract passed.")
