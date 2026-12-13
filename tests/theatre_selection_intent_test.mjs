import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";

const source = file => readFileSync(new URL("../qml/" + file, import.meta.url), "utf8");
const noop = () => {};

function loadFunctions(file, names, scope) {
    const text = source(file);
    const functions = names.map(name => {
        const match = text.match(new RegExp("^    function " + name + "\\([^]*?^    }", "m"));
        assert.ok(match, name + " in " + file);
        return match[0];
    });
    runInNewContext(functions.join("\n"), scope);
}

for (const file of ["TheatreSeries.qml", "TheatreSeriesView.qml"]) {
    test(file + " ignores old metadata and dependent work after A → B → A", () => {
        const meta = [], cast = [], recommendations = [], deferred = [], visible = [];
        const scope = {
            resolvedId: "", animeDoor: "", nextUpEpisodeIndex: 0, videos: [],
            TheatreApi: {
                loadMeta: (type, id, done) => meta.push(done),
                loadAnimeCast: (door, done) => cast.push(done),
                moreLikeThis: (type, door, id, genre, catalog, done) => {
                    recommendations.push(done);
                    return noop;
                },
                normalizeArtUrl: url => url
            },
            TheatreFacts: { factRows: row => [row.name] },
            Qt: { callLater: fn => deferred.push(fn) },
            sources: { open: false, hide: () => visible.push("hide old sources"),
                show: (_type, id) => visible.push(id) },
            revealGuard: { restart: noop, stop: noop },
            homeServerMetadataFallback: row => row,
            defaultAnimeOrder: () => ({}), rebuildAnimeOrder: noop,
            closeEpisodeContext: noop, closeSeasonMenu: noop, closeEpisodeJump: noop,
            tryPlayLocal: () => false, tryPlayArriving: () => false,
            sourceMetaLine: () => "", sourceBackdrop: () => "",
            computeSeasons: () => [1], seasonExists: () => true, defaultSeason: () => 1,
            episodeIndex: () => 2, scrollToEpisodeIndex: i => visible.push(i),
        };
        scope.page = scope;
        loadFunctions(file, ["resolve", "currentId", "onMetaLoaded", "openHeroForPlay"], scope);
        scope.cancelMoreLike = function() {
            if (typeof scope._moreLikeCancel === "function") scope._moreLikeCancel();
        };
        const a = { id: "mal:1", type: "series", requestedSeason: 1, requestedEpisode: 3 };
        scope.itemData = a;
        scope.resolve();
        meta[0]({ id: "tt11", name: "First A", logo: "old-logo" });
        scope.sources.open = true;
        scope.itemData = { id: "tt22", type: "movie" };
        scope.resolve();
        assert.equal(scope.logo, "");
        assert.deepEqual(visible, ["hide old sources"]);
        scope.sources.open = false;

        scope.itemData = a;
        scope.resolve();
        meta[2]({ id: "tt12", name: "Newest A", logo: "new-logo" });
        meta[1](null);
        cast[0]({ cast: ["old cast"] });
        recommendations[0](["old recommendations"]);
        cast[1]({ cast: ["current cast"] });
        recommendations[1](["current recommendations"]);
        deferred.forEach(fn => fn());

        assert.equal(scope.currentId(), "tt12", "current anime can still pivot to IMDb");
        assert.equal(scope.title, "Newest A");
        assert.equal(scope.errorMsg, "");
        assert.deepEqual(scope.castPeople, ["current cast"]);
        assert.deepEqual(scope.moreLikeCards, ["current recommendations"]);
        assert.deepEqual(visible, ["hide old sources", 2]);

        scope.itemData = { id: "tt33", type: "movie" };
        scope.resolve();
        scope.itemData = { id: "tt44", type: "movie" };
        scope.resolve();
        meta[4]({ id: "tt44", name: "Latest Movie" });
        meta[3]({ id: "tt33", name: "Obsolete Movie" });
        scope.openHeroForPlay();
        assert.equal(scope.title, "Latest Movie");
        assert.equal(visible.at(-1), "tt44", "Watch must request the latest movie");

        scope.itemData = { id: "tt55", type: "movie" };
        scope.resolve();
        const destruction = source(file).match(/^    Component\.onDestruction: (\{[^]*?^    })/m);
        assert.ok(destruction);
        runInNewContext("(() => " + destruction[1] + ")()", scope);
        meta[5]({ id: "tt55", name: "Dismissed Movie" });
        assert.equal(scope.resolvedId, "");
        assert.equal(scope.title, "");
    });
}

test("Next Up drops superseded, departed and dismissed results before playback or fallback", () => {
    const replies = [], fallback = [], actions = [];
    const theatre = {
        lifecycleActive: true, nextUpPlayGeneration: 0, _nextUpMeta: {},
        nextUpPlayStarted: noop, activateContent: noop, recomputeNextUp: noop,
        playRequested: (_hash, _index, _title, _cover, _type, id) => actions.push(["play", id]),
        theatreItemRequested: item => actions.push(["detail", item.id]),
    };
    const scope = {
        theatre,
        Progress: { dismissContinue: (_kind, id) => actions.push(["dismiss", id]) },
        CatalogueRecents: { recent: () => [] },
        AddonClient: {
            streamExtensions: () => [{}], torrentioEnabled: () => true,
            loadStreams: (_exts, _type, _id, _partial, done) => replies.push(done)
        },
        Torrentio: { loadStreams: (_type, id, done) => fallback.push({ id, done }) }
    };
    loadFunctions("TheatreWorld.qml", ["playNextUp", "cancelNextUpPlay", "dismissNextUp"], scope);
    theatre.cancelNextUpPlay = scope.cancelNextUpPlay;
    function play(showId) {
        scope.playNextUp({ id: showId + ":1:2", title: showId,
            resume: { showId, season: 1, episode: 2 } });
    }
    const row = [{ infoHash: "fixture", fileIdx: 0 }];
    play("tt11");
    play("tt22");
    replies[1](row);
    replies[0]([]);
    assert.deepEqual(actions, [["play", "tt22:1:2"]]);
    assert.deepEqual(fallback, []);

    play("tt33");
    replies[2]([]);
    assert.equal(fallback[0].id, "tt33:1:2");
    theatre.lifecycleActive = false;
    const handler = source("TheatreWorld.qml").match(/^    onLifecycleActiveChanged: (\{[^]*?^    })/m);
    assert.ok(handler);
    runInNewContext("(() => " + handler[1] + ")()", scope);
    theatre.lifecycleActive = true;
    fallback[0].done([]);
    assert.deepEqual(actions, [["play", "tt22:1:2"]]);

    play("tt33");
    scope.dismissNextUp({ kind: "video", id: "tt33:1:2" });
    replies[3](row);
    assert.deepEqual(actions, [["play", "tt22:1:2"], ["dismiss", "tt33:1:2"]]);
});

test("Player Close and replacement discard pending episode replies", () => {
    const replies = [], actions = [];
    const root = {
        adjacentResolveGen: 0, requestAudioPlayback: noop,
        cancelUpNext: noop, recordProgress: noop, downloadedEpisodeTarget: () => null,
        wakeChrome: noop, currentStreamCandidate: () => null, pickEpisodeSource: rows => rows[0],
        playTorrent: (_hash, _index, _title, _cover, _type, id) => actions.push(["play", id]),
        episodePlaybackContext: () => ({}), sendTraktPlayback: noop, activityEndSession: noop,
    };
    for (const fn of ["clearStreamRouteRestore", "resetRecoveryResume", "clearActiveDirectHeaders",
        "closeMenus", "clearAbLoop", "cancelSleepTimer", "resetSkipSegments", "resetTrackAutomation",
        "updateMediaSubtitle", "forceActiveFocus", "resetRecoveryWatch"]) root[fn] = noop;
    const scope = {
        root, Qt: { platform: { os: "windows" } },
        AddonClient: {
            streamExtensions: () => [{}],
            loadStreams: (_exts, _type, _id, _partial, done) => replies.push(done)
        },
        streamWatchdog: { restart: noop, stop: noop },
        mpv: { stopPlayback: () => actions.push(["stop"]), loadSource: url => actions.push(["open", url]) }
    };
    loadFunctions("PlayerPage.qml", ["jumpToEpisode", "stop", "playUrl"], scope);
    const episode = { type: "series", id: "tt11:1:2" };
    const row = [{ infoHash: "fixture", fileIdx: 0 }];
    scope.jumpToEpisode(episode);
    replies[0](row);
    assert.deepEqual(actions, [["play", episode.id]]);
    scope.jumpToEpisode(episode);
    scope.stop();
    replies[1](row);
    assert.equal(root.statusMsg, "");
    assert.deepEqual(actions, [["play", episode.id], ["stop"]]);

    scope.jumpToEpisode(episode);
    scope.playUrl("C:/fixture.mp4", "Different film");
    replies[2](row);
    assert.deepEqual(actions, [["play", episode.id], ["stop"], ["open", "C:/fixture.mp4"]]);
    assert.equal(root.mediaTitle, "Different film");
});

test("A delayed Continue probe and its timeout cannot open after a newer title or Back", () => {
    const replies = [], opens = [], notices = [];
    const timer = { running: false, settle: null,
        stop() { this.running = false; }, restart() { this.running = true; } };
    const scope = {
        _catalogueRouteGeneration: 0, _catalogueRouteCancel: null,
        continueKindFloor: timer,
        qsTr: text => text,
        localLaunchToast: { flash: text => notices.push(text) },
        biblioMatchPicker: { visible: false },
        VideoPresentation: { forEntry: entry => entry.presentation || {} },
        TheatreApi: { loadMeta: (type, id, done) => replies.push({ type, id, done }) },
        theatreSeriesLayer: { active: true, item: {} },
    };
    loadFunctions("Main.qml", ["detailContinue", "cancelCatalogueRoute", "openTheatreSeries"], scope);
    scope.win = {
        cancelCatalogueRoute: scope.cancelCatalogueRoute, theatreWorldItem: () => null,
        catalogueRouteSnapshot: () => "Home", cancelPendingVinylContinueOpen: noop,
        prepareDockPickDetail: noop,
        attachDockPickDetail: layer => opens.push(layer.item.itemData.id),
        openTheatreSeries: scope.openTheatreSeries,
    };
    const legacy = { kind: "video", id: "tt11" };
    const typed = { kind: "video", id: "tt22", presentation: { detailId: "tt22", type: "movie" } };
    scope.detailContinue(legacy);
    const oldTimeout = timer.settle;
    scope.detailContinue(typed);
    oldTimeout();
    replies[1].done({ id: "tt11" });
    assert.deepEqual(opens, ["tt22"]);

    scope.detailContinue(legacy);
    const cancelledTimeout = timer.settle;
    scope.win.cancelCatalogueRoute();
    assert.equal(timer.running, false);
    assert.equal(timer.settle, null);
    replies[2].done({ id: "tt11" });
    cancelledTimeout();
    assert.deepEqual(opens, ["tt22"]);

    scope.detailContinue(legacy);
    replies[5].done({ id: "tt11" });
    replies[4].done({ id: "tt11" });
    assert.deepEqual(opens, ["tt22", "tt11"]);

    scope.detailContinue(legacy);
    timer.settle();
    assert.equal(notices.length, 1, "an unresolved title stays in place with a retry message");
    assert.equal(timer.running, false);
    replies[6].done({ id: "tt11" });
    replies[7].done({ id: "tt11" });
    assert.deepEqual(opens, ["tt22", "tt11"], "late metadata after timeout cannot open the title");
});
