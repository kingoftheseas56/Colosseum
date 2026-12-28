// Arc 74-C: run the actual Main.qml Continue router against isolated service doubles.
// No real Progress, Downloads, or user profile is used.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const main = readFileSync(new URL("../qml/Main.qml", import.meta.url), "utf8");
const start = main.indexOf("    function resumeContinue(entry) {");
const end = main.indexOf("    //  detail", start);
assert(start >= 0 && end > start, "current production Continue function found");
const source = main.slice(start, end);
const records = [];
const details = [];
const downloader = { states: Object.create(null),
    statusOf: id => downloader.states[String(id)] || {state: "none"} };
const volumes = {states: Object.create(null),
    statusOf: id => volumes.states[String(id)] || {state: "none"} };
const win = {
    cancelCatalogueRoute() {},
    cancelPendingVinylContinueOpen() {},
    openComicSession(...args) { records.push({kind:"reader", args}) },
    detailContinue(entry) { details.push(entry) },
    openComicSeries(...args) { records.push({kind:"comic-page", args}) },
    openVaultComic(...args) { records.push({kind:"vault", args}) },
    openBookSession(...args) { records.push({kind:"book", args}) },
    openBook(...args) { records.push({kind:"book-detail", args}) },
    openLocalVideoSession(...args) { records.push({kind:"video", args}) },
    openMovieSession(...args) { records.push({kind:"movie", args}) },
    openTheatreSeries(...args) { records.push({kind:"theatre-detail", args}) },
    openVinylResume(...args) { records.push({kind:"music", args}) },
    // PF-04 missing-download route; the file-present path is covered here, the missing
    // path by tests/android_continue_missing_download_test.mjs.
    openMissingDownloadSources() { return false }
};
const ctx = {win, Qt: {platform: {os: "windows"}}, Downloads: downloader, TankobanVolumes: volumes,
    BiblioApi: {bookForRoute: (book, entry) => book || {id: entry.id, title: entry.title},
                readableDownloadedPath: path => path === "C:/Books/Novel.epub"},
    VideoPresentation: {forEntry: () => ({title: "",cover:"",type:""})}};
runInNewContext(source,ctx);
let checked=0;
function visit(entry) {
    const before=JSON.stringify(entry);
    const previous=records.length, oldDetails=details.length;
    ctx.resumeContinue(entry);
    assert.equal(JSON.stringify(entry), before, "production routing must never mutate Progress payload");
    return {route: records.slice(previous), details: details.slice(oldDetails)};
}
function check(condition,message) {assert.ok(condition,message);checked++;}
const chapter={id:"mal:1",kind:"manga",title:"Monster",resume:{
    chapterId:"tankoyomi:pt:provider:chapter-47",page:12,pageFraction:.35}};
downloader.states[chapter.resume.chapterId]={state:"done"};
let result=visit(chapter);
check(result.route.length===1 && result.route[0].kind==="reader",
      "downloaded Portuguese manga routes directly to reader");
check(result.route[0].args.slice(0,3).join("|")===[chapter.title,chapter.id,chapter.resume.chapterId].join("|"),
      "reader receives exact qualified chapter ID and canonical series ID");
check(result.details.length===0, "successful resume must not open chapter selection");
check(result.route[0].args[4]!==true, "an ordinary saved chapter stays in the manga reader");
// Cinematic Reading keeps its own record beside the series' own.
const cinematic={...chapter,id:"cinematic:mal:1",resume:{...chapter.resume,cinematic:true,seriesId:"mal:1"}};
result=visit(cinematic);
check(result.route.length===1 && result.route[0].args[1]==="mal:1" && result.route[0].args[4]===true,
      "a Cinematic entry reopens its own player under the real series ID");
delete downloader.states[chapter.resume.chapterId];
ctx.Manga={liveReadingEnabled:false};
ctx.Extensions={installed:()=>[{id:"colosseum.well.tankoyomi",enabled:true}]};
result=visit(cinematic);
check(result.route.length===1 && result.route[0].args[4]===true, "a Cinematic chapter that is not here streams");
ctx.Extensions={installed:()=>[]};
result=visit(cinematic);
check(result.route.length===0 && result.details.length===1, "without a source it opens the series");
delete ctx.Manga; delete ctx.Extensions;
delete downloader.states[chapter.resume.chapterId];
result=visit(chapter);
check(result.route.length===0 && result.details.length===1,
      "missing saved chapter opens details rather than an empty reader");
result=visit({...chapter,resume:{}});
check(result.route.length===0 && result.details.length===1,
      "empty chapter target does not open an empty reader");
result=visit({...chapter,resume:{chapterId:chapter.resume.chapterId,page:12}});
check(result.route.length===0 && result.details.length===1,
      "failed/offline chapter cannot silently substitute another chapter");
const volume={id:"mal:13",kind:"tankoban",title:"One Piece",resume:{
    chapterId:"volume-mal13-6",page:9,pageFraction:.6}};
volumes.states[volume.resume.chapterId]={state:"ready"};
result=visit(volume);
check(result.route.length===1 && result.route[0].args[2]===volume.resume.chapterId
      && result.route[0].args[3]==="tankoban",
      "ready volume routes with exact saved volume ID and distinct namespace");
delete volumes.states[volume.resume.chapterId];
result=visit(volume);
check(result.route.length===0 && result.details.length===1,
      "missing volume routes to series page without erasing saved record");
result=visit({...volume,resume:{}});
check(result.route.length===0 && result.details.length===1,
      "empty volume target routes to recovery/detail");
result=visit({id:"gc:comic",kind:"comic",title:"Western issue",resume:{chapterId:"issue-2"}});
check(result.route.length===1 && result.route[0].args[2]==="issue-2",
      "western comic routing stays unchanged");
// A comic's Cinematic entry: its own player, or the page that can stream it.
const comicCinematic={id:"cinematic:gc:hulk",kind:"comic",title:"Hulk",
    resume:{chapterId:"locg:1",cinematic:true,seriesId:"gc:hulk"}};
ctx.Comics={statusOf:id=>({state:id==="locg:1"?"done":"none"})};
result=visit(comicCinematic);
check(result.route.length===1 && result.route[0].args[1]==="gc:hulk" && result.route[0].args[2]==="locg:1"
      && result.route[0].args[4]===true, "a comic's Cinematic entry reopens its own player under the real series ID");
result=visit({...comicCinematic,resume:{...comicCinematic.resume,chapterId:"locg:2"}});
check(result.route.length===0 && result.details.length===1, "an issue that is gone opens the comic's page");
result=visit({...comicCinematic,resume:{...comicCinematic.resume,chapterId:"locg:2",seriesPage:"locg:9"}});
check(result.route.length===1 && result.route[0].kind==="comic-page" && result.route[0].args[0].id==="locg:9"
      && result.route[0].args[0].continueIssue==="locg:2" && result.route[0].args[0].cinematic===true,
      "an issue read from the web starts again from its page");
// The same in the reader, also for places saved before they named their page.
for (const [id, seriesPage] of [["gc:hulk","locg:9"],["gc:9",undefined]]) {
    result=visit({id,kind:"comic",title:"Hulk",resume:{chapterId:"locg:2",page:3,seriesPage}});
    check(result.route.length===1 && result.route[0].kind==="comic-page" && result.route[0].args[0].id==="locg:9"
          && result.route[0].args[0].continueIssue==="locg:2" && result.route[0].args[0].cinematic===false,
          "a web issue reopens in the reader from its page: "+id);
}
result=visit({id:"gc:hulk",kind:"comic",title:"Hulk",resume:{chapterId:"locg:1",seriesPage:"locg:9"}});
check(result.route.length===1 && result.route[0].args[2]==="locg:1", "a downloaded issue opens from this device");
result=visit({id:"gc:hulk",kind:"comic",title:"Hulk",resume:{chapterId:"getcomics-2"}});
check(result.route.length===0 && result.details.length===1, "a GetComics issue that is gone opens the comic's page");
result=visit({id:"vault:comic:1",kind:"manga",title:"Loose archive",
              resume:{chapterId:"C:/Fixtures/Comic.cbz"}});
check(result.route.length===1 && result.route[0].kind==="vault",
      "Vault manga legacy identity stays on local archive door");
result=visit({id:"book:1",kind:"book",title:"Novel",resume:{path:"C:/Books/Novel.epub"}});
check(result.route.length===1 && result.route[0].kind==="book",
      "book resume unaffected");
result=visit({id:"tt1",kind:"video",title:"Film",resume:{localPath:"C:/Video/test.mp4",position:130}});
check(result.route.length===1 && result.route[0].kind==="video",
      "video resume unaffected");
// An opted-in live chapter keeps its exact saved source even after its temporary cache expires.
ctx.Manga = {liveReadingEnabled:true};
ctx.Extensions = {installed: () => [{id:"colosseum.well.tankoyomi",enabled:true}]};
result=visit(chapter);
check(result.route.length===1 && result.route[0].kind==="reader"
      && result.route[0].args[2]===chapter.resume.chapterId && result.details.length===0,
      "opted-in live Continue retains the exact evicted chapter target");
ctx.Extensions = {installed: () => [{id:"colosseum.well.tankoyomi",enabled:false}]};
result=visit(chapter);
check(result.route.length===0 && result.details.length===1,
      "disabled Tankoyomi does not launch a remote chapter from Continue");
ctx.Extensions = {installed: () => [{id:"colosseum.well.tankoyomi",enabled:true}]};
ctx.Manga.liveReadingEnabled=false;
result=visit(chapter);
check(result.route.length===0 && result.details.length===1,
      "turning live reading off restores the existing missing-download route");
delete ctx.Manga; delete ctx.Extensions;
console.log("PASS " + checked + " production Main.qml Continue routing checks");

const extensionsStart = main.indexOf("    function openStreamExtensionSetup() {");
const pendingStart = main.indexOf("    function openPendingExtensionConfiguration() {", extensionsStart);
const closeStart = main.indexOf("    function closeExtensionsPage(", pendingStart);
const updateStart = main.indexOf("    // ---- Update page:", closeStart);
assert(extensionsStart >= 0 && pendingStart > extensionsStart && closeStart > pendingStart
       && updateStart > closeStart,
       "current production Extensions navigation functions found");
const extensionsSource = main.slice(extensionsStart, updateStart).replace(/^    property bool .*$/gm, "");

let extensionChecks = 0;
function checkExtension(condition, message) {
    assert.ok(condition, message);
    extensionChecks++;
}

function makeExtensionsRouter({loaded = true, guard = () => false} = {}) {
    const opened = [];
    const item = loaded ? {
        world: "",
        openConfiguration(id) { opened.push(id); },
        openSuggestedStreamSource() { opened.push("torrentio"); },
        openPlaySources() { opened.push("play sources"); },
        takeKeyboardFocus() {}
    } : null;
    const ctx = {
        shellLayerFocus: {remember() {}, restore() {}, discard() {}}, developerToolsLayer: {active:false},
        pendingExtensionConfiguration: "",
        pendingStreamExtensionSetup: false,
        pendingPlaySourcesBrowse: false,
        pendingVinylResolver: false,
        extensionsLayer: {active: false, item},
        developerToolsLayer: {active: true},
        downloadsLayer: {active: true},
        updateLayer: {active: true},
        historyStatsLayer: {active: true},
        syncCenterLayer: {active: true},
        vaultLayer: {active: true},
        taskbar: {open: true},
        Qt: {callLater(callback) { callback(); }}
    };
    const win = {
        bookRouteGeneration: 0,
        parkFeria() {},
        guardNamedCollectionsNavigation(continuation) { return guard(continuation); },
        openExtensionsPage(...args) { return ctx.openExtensionsPage(...args); },
        openPendingExtensionConfiguration() { return ctx.openPendingExtensionConfiguration(); },
        openPendingStreamExtensionSetup() { return ctx.openPendingStreamExtensionSetup(); },
        openPendingPlaySourcesBrowse() { return ctx.openPendingPlaySourcesBrowse(); },
        openPendingVinylResolver() { return ctx.openPendingVinylResolver(); }
    };
    ctx.win = win;
    runInNewContext(extensionsSource, ctx);
    return {ctx, item, opened};
}

const configurationId = "colosseum.well.tankoyomi";

// An already-created Loader item should receive the requested configuration once.
{
    const router = makeExtensionsRouter();
    router.ctx.openExtensionsPage("tankoban", configurationId);
    router.ctx.openPendingExtensionConfiguration();
    checkExtension(router.opened.length === 1 && router.opened[0] === configurationId,
                   "ready Extensions item opens the requested Tankoyomi configuration once");
    checkExtension(router.ctx.pendingExtensionConfiguration === "",
                   "ready configuration open clears the pending ID");
    checkExtension(router.item.world === "tankoban",
                   "ready Extensions item receives the requested world");
}

// If activation precedes Loader completion, retain the ID until the item arrives.
{
    const router = makeExtensionsRouter({loaded: false});
    router.ctx.openExtensionsPage("tankoban", configurationId);
    checkExtension(router.ctx.pendingExtensionConfiguration === configurationId
                   && router.opened.length === 0,
                   "unloaded Extensions item keeps the pending configuration ID");
    router.ctx.extensionsLayer.item = {
        world: "",
        openConfiguration(id) { router.opened.push(id); },
        openSuggestedStreamSource() { router.opened.push("torrentio"); },
        openPlaySources() { router.opened.push("play sources"); },
        takeKeyboardFocus() {}
    };
    router.ctx.openPendingExtensionConfiguration();
    checkExtension(router.opened.length === 1 && router.opened[0] === configurationId
                   && router.ctx.pendingExtensionConfiguration === "",
                   "pending configuration opens and clears when the Loader item arrives");
}

// A title with no enabled stream source lands on Torrentio's setup action.
{
    const router = makeExtensionsRouter();
    router.ctx.openStreamExtensionSetup();
    checkExtension(router.ctx.extensionsLayer.active && router.opened.length === 1
                   && router.opened[0] === "torrentio" && !router.ctx.pendingStreamExtensionSetup,
                   "ready Extensions item opens Torrentio setup once");
}
{
    const router = makeExtensionsRouter({loaded: false});
    router.ctx.openStreamExtensionSetup();
    checkExtension(router.ctx.pendingStreamExtensionSetup && router.opened.length === 0,
                   "unloaded Extensions item retains the stream setup route");
    router.ctx.extensionsLayer.item = {
        openSuggestedStreamSource() { router.opened.push("torrentio"); },
        takeKeyboardFocus() {}
    };
    router.ctx.openPendingStreamExtensionSetup();
    checkExtension(router.opened.length === 1 && !router.ctx.pendingStreamExtensionSetup,
                   "Loader completion opens the pending Torrentio setup once");
    router.ctx.openPendingStreamExtensionSetup();
    checkExtension(router.opened.length === 1,
                   "Loader completion cannot reopen an already consumed setup route");
}

{
    const router = makeExtensionsRouter();
    router.ctx.openPlaySourcesExtensions();
    checkExtension(router.ctx.extensionsLayer.active && router.opened.length === 1
                   && router.opened[0] === "play sources" && !router.ctx.pendingPlaySourcesBrowse,
                   "an empty provider response reaches the Play sources list");
}
{
    const router = makeExtensionsRouter({loaded: false});
    router.ctx.openPlaySourcesExtensions();
    checkExtension(router.ctx.pendingPlaySourcesBrowse && router.opened.length === 0,
                   "unloaded Extensions item retains the Play sources route");
    router.ctx.extensionsLayer.item = {
        openPlaySources() { router.opened.push("play sources"); },
        takeKeyboardFocus() {}
    };
    router.ctx.openPendingPlaySourcesBrowse();
    checkExtension(router.opened.length === 1 && !router.ctx.pendingPlaySourcesBrowse,
                   "Loader completion opens Play sources once");
}

// The navigation guard must keep the original arguments in its deferred callback.
{
    let shouldDefer = true;
    let deferred = null;
    const router = makeExtensionsRouter({guard(continuation) {
        if (!shouldDefer) return false;
        deferred = continuation;
        return true;
    }});
    router.ctx.openExtensionsPage("tankoban", configurationId);
    checkExtension(typeof deferred === "function" && !router.ctx.extensionsLayer.active
                   && router.opened.length === 0,
                   "named-collection guard defers the Extensions route");
    shouldDefer = false;
    deferred();
    checkExtension(router.opened.length === 1 && router.opened[0] === configurationId
                   && router.ctx.pendingExtensionConfiguration === "",
                   "deferred callback preserves and opens the requested configuration ID");
}

{
    let deferred = null;
    let guarded = true;
    const router = makeExtensionsRouter({guard(continuation) {
        if (!guarded) return false;
        deferred = continuation;
        return true;
    }});
    router.ctx.openStreamExtensionSetup();
    checkExtension(typeof deferred === "function" && !router.ctx.pendingStreamExtensionSetup,
                   "guarded title navigation does not leave a stale pending setup route");
    guarded = false;
    deferred();
    checkExtension(router.opened.length === 1 && router.opened[0] === "torrentio",
                   "accepted guarded navigation reaches Torrentio setup");
}

// The title page's empty Sources action chooses setup only when no provider was asked.
{
    const routeStart = main.indexOf("            item.openExtensionsRequested.connect(function(browseMoreSources) {");
    const routeEnd = main.indexOf("            // Rebuilt title page only:", routeStart);
    assert(routeStart >= 0 && routeEnd > routeStart, "title page Extensions route found");
    let handler = null;
    const calls = [];
    runInNewContext(main.slice(routeStart, routeEnd), {
        item: {openExtensionsRequested: {connect(fn) { handler = fn; }}},
        win: {
            openPlaySourcesExtensions() { calls.push(["browse"]); },
            openStreamExtensionSetup() { calls.push(["setup"]); }
        }
    });
    handler(false);
    handler(true);
    checkExtension(calls.length === 2 && calls[0][0] === "setup"
                   && calls[1][0] === "browse",
                   "first install reaches Torrentio setup; an empty provider response reaches Play sources");
}

// Closing the Extensions page must discard any configuration still waiting on the Loader.
{
    const router = makeExtensionsRouter({loaded: false});
    router.ctx.openExtensionsPage("tankoban", configurationId);
    router.ctx.closeExtensionsPage();
    checkExtension(router.ctx.pendingExtensionConfiguration === ""
                   && !router.ctx.extensionsLayer.active,
                   "closing Extensions clears a pending configuration and deactivates the layer");
}

console.log("PASS " + extensionChecks + " production Main.qml Extensions navigation checks");

const backStart = main.indexOf("    function returnFromCinematic(page) {");
const backEnd = main.indexOf("    // Vault comic", backStart);
assert(backStart >= 0 && backEnd > backStart, "production manga reader Back route exists");
const backSource = main.slice(backStart, backEnd);
let backChecks = 0;
function checkBack(condition, message) { assert.ok(condition, message); backChecks++; }
for (const legacy of [false, true]) {
    const calls = [];
    const layer = {item: {seriesTitle: "One Piece Colored", seriesId: "mal:13:color", openChapterId: "chapter-47"},
        malId: "13", seriesIdOverride: "mal:13:color", sourceSearchTitle: "One Piece Colored",
        sourceSearchAliases: ["One Piece Digital Colored Comics"], sourceRequiredMarkers: ["colored"],
        legacyWeebCentral: legacy};
    const ctx = {seriesLayer: layer, win: {returnFromTvEmbeddedReader(){return false},
        returnDockComicDetail: () => false,
        closeComicReader() { calls.push("close"); layer.item = null; },
        openSeries(...args) { calls.push({route: "series", args}); },
        openWeebCentralSeries(...args) { calls.push({route: "legacy", args}); }
    }};
    ctx.Sessions = {activeId: "", get: () => null};
    runInNewContext(backSource, ctx);
    ctx.win.returnFromCinematic = ctx.returnFromCinematic;
    const cinematic = {cinematic: true, openChapterId: "issue"};
    checkBack(ctx.returnFromCinematic(cinematic) && cinematic.openChapterId === "",
              "Cinematic Reading goes back to the page it was started from");
    ctx.Sessions.get = () => ({contentKind: "comic"});
    checkBack(!ctx.returnFromCinematic({cinematic: true, openChapterId: "issue"}),
              "one opened from Continue closes its session instead");
    ctx.backFromMangaReader();
    checkBack(calls[0] === "close" && calls.length === 2,
              "Back closes/flushed reader before reopening its series");
    checkBack(calls[1].args[0] === "One Piece Colored"
              && calls[1].route === (legacy ? "legacy" : "series"),
              "Back returns to the same series and existing page route");
    if (!legacy) checkBack(calls[1].args[2].seriesId === "mal:13:color"
                           && calls[1].args[2].sourceRequiredMarkers[0] === "colored",
                           "Back preserves the exact edition and its source qualifiers");
}
console.log("PASS " + backChecks + " production Main.qml reader Back navigation checks");
