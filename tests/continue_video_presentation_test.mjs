import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const source = readFileSync(new URL("../qml/ContinueVideoPresentation.js", import.meta.url), "utf8")
    .replace(/^\.(?:pragma|import).*$/gm, "");
const catalogDeliverySource = readFileSync(new URL("../qml/CatalogDelivery.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/m, "");
const CatalogDelivery = {};
runInNewContext(catalogDeliverySource, CatalogDelivery);
let lookups = 0;
const catalog = {
    ready: () => true,
    titlePresentation: (id) => {
        lookups++;
        return id === "tt0388629" ? { title: "One Piece", type: "series" } : {};
    }
};
const context = { Qt: { hsla: (...args) => args }, catalog, CatalogDelivery };
runInNewContext(source, context);
const record = { kind: "video", id: "tt0388629:23:13", progress: 0.42 };
const first = context.forEntry(record, catalog);
const second = context.forEntry(record, catalog);
assert.equal(first.title, "One Piece");
assert.equal(first.type, "series");
assert.equal(first.cover, "https://live.metahub.space/poster/small/tt0388629/img");
assert.equal(lookups, 1, "episode cards share the same offline title lookup");
assert.equal(second.title, first.title);
assert.equal(record.title, undefined, "progress record remains untouched");
assert.equal(context.forEntry({ kind: "book", id: "tt0388629" }, catalog).cover, undefined);
assert.equal(context.forEntry({ kind: "video", id: "other:12" }, catalog).cover, undefined);
const tmdbMovie = { kind: "video", id: "tmdb:550", libraryId: "tmdb:550", type: "movie" };
const tmdbEpisode = { kind: "video", id: "tmdb:1396:1:1", libraryId: "tmdb:1396", type: "series" };
const imdbEpisode = { kind: "video", id: "tt1234567:0:1", libraryId: "tt1234567", type: "series" };
const legacyEpisode = { kind: "video", id: "tt11:2:3", libraryId: "tt11", resume: { subType: "series" } };
assert.equal(context.forEntry(legacyEpisode, catalog).detailId, "tt11");
assert.equal(context.forEntry(legacyEpisode, catalog).type, "series");
assert.equal(context.forEntry({ ...legacyEpisode, libraryId: "tt22" }, catalog).detailId, "");
assert.equal(context.forEntry({ ...legacyEpisode, id: "tt11:2:0" }, catalog).detailId, "");
assert.equal(context.forEntry({ ...legacyEpisode, type: "movie" }, catalog).detailId, "");
assert.equal(context.forEntry({ ...legacyEpisode, id: "tt11", resume: { subType: "movie" } }, catalog).type, "movie");
const imdbLookups = lookups;
assert.equal(context.forEntry(tmdbMovie, catalog).detailId, "tmdb:550");
assert.equal(context.forEntry(tmdbMovie, catalog).type, "movie");
assert.equal(context.forEntry(tmdbEpisode, catalog).detailId, "tmdb:1396");
assert.equal(context.forEntry(tmdbEpisode, catalog).type, "series");
assert.equal(context.forEntry(tmdbEpisode, catalog).cover, "");
assert.equal(lookups, imdbLookups, "native TMDB entries do not use the IMDb catalogue");
assert.equal(context.forEntry(imdbEpisode, catalog).detailId, "tt1234567");
assert.equal(context.forEntry(imdbEpisode, catalog).type, "series");
assert.equal(first.detailId, "", "legacy IMDb presentation keeps its fallback route");
for (const invalid of [
    { ...tmdbEpisode, libraryId: "tmdb:550" },
    { ...tmdbEpisode, type: "movie" },
    { ...tmdbEpisode, id: "tmdb:1396:01:1" },
    { ...tmdbEpisode, id: "tmdb:1396:1:0" },
    { ...tmdbEpisode, id: "tmdb:1396:1:1\n" },
    { ...tmdbMovie, id: "tmdb:0550", libraryId: "tmdb:0550" },
    { ...imdbEpisode, libraryId: "tt1234568" },
    { ...imdbEpisode, libraryId: undefined },
]) {
    assert.ok(!context.forEntry(invalid, catalog).detailId, JSON.stringify(invalid));
}
const main = readFileSync(new URL("../qml/Main.qml", import.meta.url), "utf8");
for (const name of ["resumeContinue", "detailContinue"]) {
    const start = main.indexOf(`    function ${name}(entry) {`);
    const end = main.indexOf("\n    }", start);
    assert.ok(start >= 0 && end > start);
    runInNewContext(main.slice(start, end + "\n    }".length), context);
}
const calls = [];
context.VideoPresentation = { forEntry: context.forEntry };
context.win = {
    resumeContinue: context.resumeContinue,
    cancelCatalogueRoute: () => {},
    cancelPendingVinylContinueOpen: () => {},
    openMissingDownloadSources: () => false,
    openTheatreSeries: (item) => calls.push(["detail", item.id, item.type]),
    openLocalVideoSession: (item) => calls.push(["local", item.path, item.position, item.playbackContext.resumePosition]),
    openMovieSession: (hash, _idx, _title, _cover, _type, _id, _sources, playbackContext, position) =>
        calls.push(["torrent", hash, position, playbackContext.resumePosition]),
};
context.resumeContinue(tmdbMovie);
for (const id of ["tmdb:movie:987", "kitsu:123"]) {
    context.detailContinue({ kind: "video", id, libraryId: id,
        resume: { subType: "movie", infoHash: "sourceA" } });
}
context.detailContinue(tmdbEpisode);
context.resumeContinue(imdbEpisode);
context.detailContinue(imdbEpisode);
context.detailContinue(legacyEpisode);
context.resumeContinue({ ...tmdbEpisode, resume: { localPath: "C:/fixture.mkv", position: 850.25 } });
context.resumeContinue({ ...tmdbEpisode, resume: { infoHash: "fixture-hash", position: 899 } });
context.detailContinue({ kind: "video", id: "mal:21:1:2" });
context.detailContinue({ kind: "video", id: "raw-torrent", resume: { infoHash: "raw-hash" } });
context.detailContinue({ ...tmdbEpisode, libraryId: "tmdb:550" });
assert.deepEqual(calls, [
    ["detail", "tmdb:550", "movie"],
    ["detail", "tmdb:movie:987", "movie"],
    ["detail", "kitsu:123", "movie"],
    ["detail", "tmdb:1396", "series"],
    ["detail", "tt1234567", "series"],
    ["detail", "tt1234567", "series"],
    ["detail", "tt11", "series"],
    ["local", "C:/fixture.mkv", 850.25, 850.25],
    ["torrent", "fixture-hash", 899, 899],
    ["detail", "mal:21", "series"],
    ["torrent", "raw-hash", 0, 0],
]);
console.log("PASS Continue video presentation and routes");
