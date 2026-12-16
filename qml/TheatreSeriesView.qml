// TheatreSeriesView — the rebuilt Theatre title page (movies and series), built to replace
// TheatreSeries.qml. World feel design, 2026-09-24 (docs/superpowers/specs/
// 2026-09-24-colosseum-world-feel-design.md): the shared TitlePageBar with the world pills,
// the title art kept, facts that wrap, a synopsis you can expand, and the long-list episode
// ledger — a one-line sticky bar, 96px rows (about eight on screen), a range strip for long
// runs like One Piece, and an inline Go-to field. Every behaviour of the old page is kept:
// Absolute/Seasons order, season picker (dropdown past ten), per-episode progress, Next Up,
// descriptions, per-episode Play/Download, season download, sources sheet, downloaded-first
// play, Library, Ratings & Reviews, Notifications, cast, More Like This.
//
// The data/behaviour half below is carried over from TheatreSeries.qml unchanged except for
// the geometry seams (uniform 96px rows, the new sticky header height) so the two pages can
// never disagree about what an episode, a queue or a download is.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "TheatreApi.js" as TheatreApi
import "AnimeEpisodePresentation.js" as AnimeEpisodePresentation
import "TheatreFacts.js" as TheatreFacts
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: page
    AdaptiveLayout {
        id: touchMetrics
        androidHost: Qt.platform.os === "android" || !!(page.Window.window && page.Window.window.androidHost === true)
    }
    readonly property bool narrowPortrait: Window.window && Window.window.narrowPortrait === true
    readonly property bool phoneNarrow: narrowPortrait || !!(page.Window.window && page.Window.window.androidHost && page.Window.window.desktopPresentation !== true
                                            && page.Window.window.width < 840)
    readonly property int bodyInset: page.phoneNarrow ? 20 : theme.margin
    readonly property int phoneArtHeight: 216
    signal libraryRemovalRequested(var entry, bool clearProgress)
    objectName: "theatreSeriesPage"
    property Item backdrop
    property var itemData: ({})
    function homeServerMetadataFallback(meta, type, id) {
        if (meta) return meta
        if (typeof HomeServers === "undefined" || !HomeServers.titleMetadata) return null
        var identity = { "id": id, "type": type }
        if (itemData && Number(itemData.tmdbId) > 0) identity.tmdbId = Number(itemData.tmdbId)
        if (itemData && Number(itemData.tvdbId) > 0) identity.tvdbId = Number(itemData.tvdbId)
        var fallback = HomeServers.titleMetadata(identity)
        return fallback && fallback.id ? fallback : null
    }
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal localMediaRequested(string path)
    signal playRequested(string infoHash, int fileIdx, string title, string backdropUrl, string subType, string subId, var streamCandidates, var playbackContext)
    signal smartPickStarted(string title, string backdropUrl, string subType, string subId, var playbackContext)
    signal smartPickFailed()
    function cancelSmartPick() { if (sources.smartPickInPlayer) sources.hide() }
    function chooseSmartPickSourceManually() { sources.chooseSourceManually() }
    signal playLocalRequested(var payload)   // downloaded copy on disk → openLocalVideoSession, no sources sheet
    signal playArrivingRequested(var job)    // still-downloading copy → routeArrivingPlay (disk-first .part play)
    signal openItemRequested(var item)
    signal openExtensionsRequested(bool browseMoreSources)
    signal worldRequested(string world)
    signal searchRequested()
    // Where Back goes, named in the Back pill ("Theatre", "Search", a title). Main sets it.
    property string backLabel: "Theatre"

    property string title: ""
    property string mediaType: "movie"
    property string banner: ""
    property string cover: ""
    property string logo: ""      // show logo (transparent art) for the player's startup loader
    property string year: ""
    property string genresLine: ""
    property string rating: ""
    property string runtime: ""
    property var sourceMetadata: ({})
    property string synopsis: ""
    property var factRows: []
    property var castPeople: []
    property var moreLikeCards: []
    property var _moreLikeCancel: null
    function cancelMoreLike() { if (typeof _moreLikeCancel === "function") _moreLikeCancel(); _moreLikeCancel = null; }
    property var metadataRequest: null
    Component.onDestruction: {
        if (metadataRequest) metadataRequest.cancelled = true
        cancelMoreLike()
    }
    property string animeDoor: ""
    // Keyless anime ordering (spec 2026-07-15) sits between the raw provider list
    // and the episode UI. sourceVideos is the untouched provider array; animeOrder
    // is the native resolver's annotation; videos/episodes derive from it and fall
    // back to sourceVideos whenever ordering is unavailable or incomplete.
    property var sourceVideos: []
    property var animeOrder: page.defaultAnimeOrder()
    property string episodeOrderMode: ""
    property string requestedSourceId: ""
    property int animeOrderRevision: (typeof AnimeOrder !== "undefined") ? AnimeOrder.revision : 0
    onAnimeOrderRevisionChanged: page.rebuildAnimeOrder()
    property var videos: (animeOrder && animeOrder.episodes && animeOrder.episodes.length)
                         ? animeOrder.episodes : sourceVideos
    property string effectiveEpisodeOrder: AnimeEpisodePresentation.effectiveMode(animeOrder, episodeOrderMode)
    property var seasons: []
    property int activeSeason: 0
    property var episodes: AnimeEpisodePresentation.visibleEpisodes(animeOrder, effectiveEpisodeOrder, activeSeason)
    readonly property int compactEpisodeRowHeight: page.phoneNarrow ? 280 : 96
    readonly property int nextUpEpisodeRowHeight: page.phoneNarrow ? 280 : 96
    readonly property int episodeWindowOverscanRows: 3
    readonly property int nextUpEpisodeIndex: page.computeNextUpEpisodeIndex()
    readonly property bool measuredEpisodes: narrowPortrait && episodeGeometry.offsets.length === episodes.length + 1
    readonly property bool seasonMenuAvailable: effectiveEpisodeOrder !== "absolute"
                                                && (narrowPortrait ? seasons.length > 0 : seasons.length > 10)
    readonly property int episodeContentHeight: page.episodeOffsetForIndex(page.episodes.length)
    onSeasonMenuAvailableChanged: if (!seasonMenuAvailable && seasonMenuOpen) closeSeasonMenu(false)

    TextMetrics {
        id: specialBadgeMetrics
        text: "SPECIAL"
        font.family: theme.ui
        font.pixelSize: 9
        font.letterSpacing: 1
        font.weight: Font.DemiBold
    }

    TheatreEpisodeGeometry {
        id: episodeGeometry
        active: page.narrowPortrait
        entries: page.episodes
        nextUpIndex: page.nextUpEpisodeIndex
        revision: (typeof Progress !== "undefined" ? Progress.revision : 0)
                  + (typeof ProfileHistory !== "undefined" ? ProfileHistory.revision : 0)
                  + (page.nuvioAccount ? page.nuvioAccount.removalRevision : 0)
                  + (typeof Download !== "undefined" ? Download.queueRevision : 0)
        copyWidth: page.width - 2 * (page.bodyInset + 8)
        fontFamily: theme.ui
        copyTop: 107
        descriptionLineHeight: 1.3
        nextUpTitleSize: 15
        titleInsetForSpecial: Math.ceil(specialBadgeMetrics.advanceWidth) + 22
        specialHeight: 17
        normalSpacing: 3
        nextUpSpacing: 3
        titleFor: page.episodeTitle
        statusFor: (entry, nextUp) => {
            const sid = page.episodeStreamId(entry)
            return page.episodeStatusText(entry, nextUp, page.episodeWatched(entry), page.episodeProgressRatio(entry),
                typeof Download !== "undefined" && Download.hasVideo(sid), page.queuedDownloadIds[sid] === true)
        }
        isSpecial: page.episodeIsSpecial
    }
    // Bind to the positioners' coordinates so the window follows changes above the rows.
    readonly property real episodeVirtualContentY: episodesSection.y + episodesCol.y + episodeVirtualSpace.y
    readonly property real episodeWindowLocalTop: flick.contentY - page.episodeVirtualContentY
    readonly property real episodeWindowLocalBottom: page.episodeWindowLocalTop + flick.height
    readonly property int episodeWindowStart: page.computeEpisodeWindowStart()
    readonly property int episodeWindowEnd: page.computeEpisodeWindowEnd()
    readonly property bool episodeWindowNearViewport:
        page.episodeWindowLocalBottom >= -page.compactEpisodeRowHeight * page.episodeWindowOverscanRows
        && page.episodeWindowLocalTop <= page.episodeContentHeight
                                      + page.compactEpisodeRowHeight * page.episodeWindowOverscanRows
    readonly property var episodeWindowModel: page.episodeWindowNearViewport
                                              ? page.episodes.slice(page.episodeWindowStart, page.episodeWindowEnd)
                                              : []
    readonly property int liveEpisodeDelegateCount: episodeWindowRepeater.count
    property bool episodeJumpOpen: false
    property color watchedInk: "#76b8aa"
    property var seasonQueued: ({})   // season -> queued this visit
    property var pendingDownloadEpisode: null   // episode awaiting a source pick in the sheet
    property var sheetEpisode: null   // episode the PLAY-mode sheet is open for (per-row download)
    property bool pendingSeasonPick: false   // season checkout's picker is open in the sheet
    property bool seasonMenuOpen: false
    property int seasonMenuKeyboardIndex: 0
    property Item seasonMenuReturnItem: null
    property int episodeKeyboardIndex: 0
    property bool episodeContextOpen: false
    property string episodeContextChoice: "play"
    property Item episodeContextReturnItem: null
    readonly property var nuvioAccount: typeof NuvioAccounts !== "undefined" ? NuvioAccounts : null
    readonly property var episodeContextActions: episodeContextOpen ? episodeContextOptions(episodeKeyboardIndex) : []
    property Item episodeJumpReturnItem: null
    property string episodeJumpDraft: ""
    property bool loading: true
    property string errorMsg: ""
    // When an anime meta pivots to Cinemeta (kitsu -> imdb id), the meta's own id is
    // the identity everything keys off (episode stream ids, progress, last-season).
    property string resolvedId: ""
    // Keyless TMDB id from the RESOLVED Cinemeta record (moviedb_id). 0 when unknown.
    // Generic title identity carried in the sources context (extensions like NoTorrent
    // accept tmdb ids); taken from the final Cinemeta meta, never the original anime
    // provider object, so an anime→Cinemeta pivot keeps the right id. Reset to 0 before
    // every load so a stale id can never leak across titles.
    property int tmdbId: 0

    function currentId() {
        if (resolvedId.length) return resolvedId;
        if (itemData && itemData.canonicalSourceId) return itemData.canonicalSourceId;
        return (itemData && itemData.id) ? itemData.id : "";
    }
    // Keep the provider door in the Collection snapshot while a pinned reopen resolves
    // its separate canonicalSourceId as the active title identity.
    function collectionEntry() {
        var sourceId = (itemData && (itemData.sourceId || itemData.id)) || resolvedId
        return { "id": String(sourceId),
                 "type": mediaType, "title": title, "cover": cover,
                 "payload": { "art": banner } }
    }
    // Notify-about-new-episodes flag (spec §4.5), read off the saved Collection entry. Default
    // ON (undefined libNotif == on); a scan of the small theatre collection is cheap. Naming
    // Collection.revision in the caller keeps it live.
    function libNotifOn() {
        var id = String(page.collectionEntry().id)
        var items = (typeof Collection !== "undefined") ? Collection.items("theatre") : []
        for (var i = 0; i < items.length; i++)
            if (String(items[i].id) === id)
                return !(items[i].payload && items[i].payload.libNotif === false)
        return true
    }
    // Flip libNotif on the STORED entry (preserving its stamps) via the upsert pattern. A
    // silenced series never badges or counts in the ledger (buildRows forces its newCount to 0).
    function toggleLibNotif() {
        if (typeof Collection === "undefined") return
        var id = String(page.collectionEntry().id)
        var items = Collection.items("theatre")
        for (var i = 0; i < items.length; i++) {
            if (String(items[i].id) !== id) continue
            var e = items[i]
            var patched = {}
            for (var k in e) patched[k] = e[k]
            var payload = {}
            var src = e.payload || {}
            for (var pk in src) payload[pk] = src[pk]
            payload.libNotif = (payload.libNotif === false)   // off → on (true) ; on → off (false)
            patched.payload = payload
            Collection.add("theatre", patched)
            return
        }
    }
    // Canonical annotations win when present (sourceSeason/sourceEpisode from the
    // native resolver); raw provider rows fall back to season/episode so non-anime
    // and unmapped titles behave exactly as before.
    function episodeSeason(v) {
        return (v.sourceSeason !== undefined) ? v.sourceSeason
             : ((v.season !== undefined) ? v.season : (v.seasonNumber || 0))
    }
    function episodeNumber(v) {
        return (v.sourceEpisode !== undefined) ? v.sourceEpisode
             : ((v.episode !== undefined) ? v.episode : (v.number || 0))
    }
    // The number shown to the user: the continuous absolute number in Absolute
    // view, otherwise the provider episode number.
    function episodeDisplayNumber(v) {
        if (page.effectiveEpisodeOrder === "absolute"
                && v.absoluteNumber !== undefined && v.absoluteNumber !== null)
            return v.absoluteNumber
        return episodeNumber(v)
    }
    function episodeIsSpecial(v) {
        return v.kind === "special" || episodeSeason(v) === 0
    }
    function defaultAnimeOrder() {
        return { "status": "unavailable", "episodes": [], "seasons": [],
                 "absoluteComplete": false, "defaultOrder": "seasons" }
    }
    // Ask the native AnimeOrder service to annotate this title's provider rows.
    // Runs on first meta load and whenever the service installs a new generation
    // (revision change). It never fetches anything from QML; the C++ service owns
    // all transport, cache, and completeness decisions.
    function rebuildAnimeOrder() {
        if (typeof AnimeOrder === "undefined") {
            page.animeOrder = page.defaultAnimeOrder()
            return
        }
        var ids = {}
        if (page.requestedSourceId && page.requestedSourceId.length)
            ids.sourceId = page.requestedSourceId
        if (page.resolvedId && page.resolvedId.length)
            ids.resolvedId = page.resolvedId
        if (page.resolvedId && page.resolvedId.indexOf("tt") === 0)
            ids.imdbIds = [page.resolvedId]
        page.animeOrder = AnimeOrder.resolve(ids, page.sourceVideos)
        // Adopt the native default view once per title; the selector overrides it.
        if (page.animeOrder.absoluteComplete === true && page.episodeOrderMode === "")
            page.episodeOrderMode = page.animeOrder.defaultOrder
    }

    function filterEpisodes(vids, season) {
        var out = [];
        for (var i = 0; i < vids.length; i++)
            if (episodeSeason(vids[i]) === season) out.push(vids[i]);
        return out;
    }

    function computeSeasons(vids) {
        var seen = {}, out = [];
        for (var i = 0; i < vids.length; i++) {
            var s = episodeSeason(vids[i]);
            if (s >= 0 && !seen[s]) { seen[s] = true; out.push(s); }
        }
        // Numbered seasons ascending; Specials (season 0) pinned to the end of the row.
        out.sort(function(a, b) {
            if (a === 0) return 1;
            if (b === 0) return -1;
            return a - b;
        });
        return out;
    }

    function defaultSeason() {
        if (!seasons.length)
            return 0;
        if (typeof Progress !== "undefined") {
            var saved = Progress.lastSeason(currentId());
            if (seasonExists(saved))
                return saved;
            var resumeSeason = recentProgressSeason();
            if (seasonExists(resumeSeason))
                return resumeSeason;
        }
        // Fresh show: land on the FIRST numbered season, never on Specials (Hemanth
        // 2026-07-20). Seasons are numbered-ascending with Specials (0) pinned last,
        // so the earliest numbered season is the first entry that is > 0.
        for (var i = 0; i < seasons.length; i++)
            if (seasons[i] > 0)
                return seasons[i];
        return seasons[0];
    }

    function seasonExists(season) {
        for (var i = 0; i < seasons.length; i++)
            if (seasons[i] === season)
                return true;
        return false;
    }

    function seasonLabel() {
        return activeSeason === 0 ? "Specials" : "Season " + activeSeason;
    }
    function selectEpisodeOrder(mode) {
        page.episodeOrderMode=mode
        Qt.callLater(page.scrollToEpisodesTop)
    }
    function selectSeason(season) {
        page.activeSeason=season
        Qt.callLater(page.scrollToEpisodesTop)
    }
    function openSeasonMenu(invoker) {
        if (page.seasonMenuOpen) { page.closeSeasonMenu(true); return }
        page.seasonMenuReturnItem=invoker||null
        var idx=Math.max(0,page.seasons.indexOf(page.activeSeason))
        page.seasonMenuKeyboardIndex=idx; page.seasonMenuOpen=true
        Qt.callLater(function(){ seasonMenuFocus.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeSeasonMenu(restore) {
        page.seasonMenuOpen=false
        var target=page.seasonMenuReturnItem; page.seasonMenuReturnItem=null
        if(restore!==false && target) Qt.callLater(function(){ if(target.visible&&target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function activateSeasonMenu(index) {
        if(index<0||index>=page.seasons.length) return
        page.selectSeason(page.seasons[index]); page.closeSeasonMenu(true)
    }
    function toggleEpisodeJump(invoker) {
        if(page.episodeJumpOpen) { page.closeEpisodeJump(true); return }
        page.episodeJumpReturnItem=invoker||null; page.episodeJumpOpen=true
        Qt.callLater(function(){ jumpInput.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeEpisodeJump(restore) {
        page.episodeJumpOpen=false; page.episodeJumpDraft=""
        var target=page.episodeJumpReturnItem; page.episodeJumpReturnItem=null
        if(restore!==false && target) Qt.callLater(function(){ if(target.visible&&target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }

    // Season checkout (torrent-pick rework 2026-07-19): `pick` (optional) is the
    // FULL-SEASON torrent Hemanth chose in the sheet — every episode job pins that
    // infoHash with fileIdx -1 ("find my file inside it at resolve time"); an
    // episode the pack doesn't carry falls back to rank-best on its own. No pick
    // (the no-packs fallback) = the original per-episode auto path. Episodes
    // enqueue in ascending order and the store promotes one at a time, FIFO — the
    // season always downloads sequentially.
    function queueSeasonDownload(pick) {
        if (typeof Download === "undefined")
            return;
        var pinHash = "";
        if (pick) {
            var h = String(pick.infoHash || "");
            if (h.length && h.indexOf("url:") !== 0)
                pinHash = h;
        }
        var reqs = [];
        for (var i = 0; i < episodes.length; i++) {
            var v = episodes[i];
            var sid = episodeStreamId(v);
            if (Download.hasVideo(sid))
                continue;   // already on disk
            var req = {
                "id": sid,
                "kind": "episode",
                "title": page.title + " - S" + episodeSeason(v) + "E" + episodeNumber(v),
                "subtitle": v.title || v.name || "",
                "seriesTitle": page.title,
                "season": episodeSeason(v),
                "episode": episodeNumber(v),
                "art": page.cover
            };
            if (pinHash.length) {
                req["infoHash"] = pinHash;
                req["fileIdx"] = -1;   // hash-only pin: resolver matches the episode's file
            }
            reqs.push(req);
        }
        if (reqs.length) {
            Download.enqueueBatch(reqs);
            Collection.add("theatre", page.collectionEntry())
        }
        var q = seasonQueued;
        q[activeSeason] = true;
        seasonQueued = q;
    }

    // "Download <season>" now fronts the sheet as a FULL-SEASON torrent picker
    // (season mode). The first not-yet-downloaded episode carries the ask — packs
    // ride every episode's stream list. Zero packs → onSeasonNoPacks → auto path.
    function openSeasonPicker() {
        if (typeof Download === "undefined")
            return;
        var target = null;
        for (var i = 0; i < episodes.length; i++) {
            if (!Download.hasVideo(episodeStreamId(episodes[i]))) { target = episodes[i]; break; }
        }
        if (!target) {   // whole season already on disk — just mark it
            var q = seasonQueued;
            q[activeSeason] = true;
            seasonQueued = q;
            return;
        }
        page.pendingSeasonPick = true
        sources.show("series", episodeStreamId(target),
                     page.title + " - " + seasonLabel(),
                     Object.assign({
                         "title": page.title,
                         "metaLine": seasonLabel(),
                         "backdrop": sourceBackdrop(),
                         "season": activeSeason
                     }, adjacentEpisodeContext(target)),
                     "season")
    }

    // Single-episode download (parity spec 2026-07-06 F4; torrent-choice spec
    // 2026-07-11): same request shape as the season checkout, for exactly one
    // episode. `pick` (optional) is the SourcesSheet row Hemanth chose — a torrent
    // row pins infoHash/fileIdx (resolver skips the search), a direct/url row
    // carries its url (DownloadStore downloads it with no resolve at all). The
    // season checkout passes no pick and keeps the rank-best auto path.
    function queueEpisodeDownload(v, pick) {
        if (typeof Download === "undefined")
            return;
        var sid = episodeStreamId(v);
        if (Download.hasVideo(sid))
            return;   // already on disk
        var req = {
            "id": sid,
            "kind": "episode",
            "title": page.title + " - S" + episodeSeason(v) + "E" + episodeNumber(v),
            "subtitle": v.title || v.name || "",
            "seriesTitle": page.title,
            "season": episodeSeason(v),
            "episode": episodeNumber(v),
            "art": page.cover
        };
        applyPick(req, pick);
        Download.enqueueBatch([req]);
        Collection.add("theatre", page.collectionEntry())
    }

    // Pin a hand-picked SourcesSheet row onto a download request: a direct/url row
    // goes straight to startHttp (no resolve), a torrent row pins infoHash/fileIdx
    // so the resolver prefetches exactly that torrent. No pick -> rank-best auto path.
    function applyPick(req, pick) {
        if (!pick)
            return;
        var h = String(pick.infoHash || "");
        var direct = pick.url ? String(pick.url)
                   : (h.indexOf("url:") === 0 ? h.substring(4) : "");
        if (direct.length) {
            req["url"] = direct;
            req["headers"] = (pick.headers && typeof pick.headers === "object" && !Array.isArray(pick.headers))
                             ? pick.headers : ({});
        } else if (h.length) {
            req["infoHash"] = h;
            req["fileIdx"] = Number(pick.fileIdx || 0);
        }
    }

    // Movie flavour of the per-row sheet download (2026-07-19): same pinned request,
    // no season/episode fields — the store's groupKey falls through to the plain id.
    function queueMovieDownload(pick) {
        if (typeof Download === "undefined")
            return;
        var sid = currentId();
        if (Download.hasVideo(sid))
            return;   // already on disk
        var req = {
            "id": sid,
            "kind": "movie",
            "title": page.title,
            "art": page.cover
        };
        applyPick(req, pick);
        Download.enqueueBatch([req]);
        Collection.add("theatre", page.collectionEntry())
    }

    // ids currently sitting in the download queue (any state) — recomputed on every queue
    // change so the per-episode button can show "on its way" instead of re-queueing.
    property var queuedDownloadIds: (typeof Download !== "undefined")
        ? (Download.queueRevision, (function() {
              var m = ({});
              var js = Download.jobs();
              for (var i = 0; i < js.length; i++) m[js[i].id] = true;
              return m;
          })())
        : ({})

    function episodeStreamId(v) {
        if (v.streamId && v.streamId.length) return v.streamId;
        if (v.id && v.id.length) return v.id;
        return currentId() + ":" + episodeSeason(v) + ":" + episodeNumber(v);
    }

    // The hero Watch target for a series: the first visible episode of the default
    // season (the Continue row owns resume; this is the front door). Null-safe.
    function heroEpisode() {
        return (mediaType === "series" && episodes && episodes.length) ? episodes[0] : null
    }
    function openHeroForPlay() {
        if (page.mediaType === "series") {
            var ep=page.heroEpisode(); if(!ep) return
            var label=page.title+" - S"+page.episodeSeason(ep)+"E"+page.episodeNumber(ep)
            if (page.tryPlayLocal(page.episodeStreamId(ep),label,"episode") || page.tryPlayArriving(page.episodeStreamId(ep))) return
            page.sheetEpisode=ep
            sources.show("series",page.episodeStreamId(ep),label,Object.assign({"title":page.title,"metaLine":page.episodeSourceLine(ep),"backdrop":page.sourceBackdrop(),"tmdbId":page.tmdbId,"imdbId":page.currentId(),"season":page.episodeSeason(ep),"episode":page.episodeNumber(ep)},page.adjacentEpisodeContext(ep)))
        } else {
            if (page.tryPlayLocal(page.currentId(),page.title,"movie") || page.tryPlayArriving(page.currentId())) return
            page.sheetEpisode=null
            sources.show("movie",page.currentId(),page.title,{"title":page.title,"year":page.year,"metaLine":page.sourceMetaLine(),"backdrop":page.sourceBackdrop(),"tmdbId":page.tmdbId,"imdbId":page.currentId()})
        }
    }

    // PF-04: Continue for a missing download reopens this exact title/episode's Sources
    // sheet carrying the saved resumePosition; the user chooses the source explicitly.
    function openResumeSources(request) {
        if (!request || !request.id) return
        var context = request.context || ({})
        page.sheetEpisode = request.type === "series"
            ? { "id": request.id, "season": context.season, "episode": context.episode } : null
        sources.show(request.type, request.id, request.title, context)
    }

    function openEpisodeForPlay(v) {
        if (!v) return
        var label=page.title+" - S"+page.episodeSeason(v)+"E"+page.episodeNumber(v)
        if (page.tryPlayLocal(page.episodeStreamId(v),label,"episode") || page.tryPlayArriving(page.episodeStreamId(v))) return
        page.sheetEpisode=v
        sources.show("series",page.episodeStreamId(v),label,Object.assign({"title":page.title,"metaLine":page.episodeSourceLine(v),"backdrop":page.sourceBackdrop(),"tmdbId":page.tmdbId,"imdbId":page.currentId(),"season":page.episodeSeason(v),"episode":page.episodeNumber(v)},page.adjacentEpisodeContext(v)))
    }
    function openEpisodeDownload(v) {
        if (!v || typeof Download === "undefined") return
        var sid=page.episodeStreamId(v)
        if (Download.hasVideo(sid) || page.queuedDownloadIds[sid] === true) return
        page.pendingDownloadEpisode=v
        var label=page.title+" - S"+page.episodeSeason(v)+"E"+page.episodeNumber(v)
        var context=Object.assign({"title":page.title,"metaLine":page.episodeSourceLine(v),"backdrop":page.sourceBackdrop()},page.adjacentEpisodeContext(v))
        sources.show("series",sid,label,context,"download")
    }
    function episodeContextOptions(index) {
        const episode = page.episodes[index]
        if (!episode)
            return []
        const sid = page.episodeStreamId(episode)
        const actions = [{ key: "play", label: qsTr("Play"), activate: () => page.openEpisodeForPlay(episode) }]
        if (typeof Download !== "undefined" && !Download.hasVideo(sid) && page.queuedDownloadIds[sid] !== true)
            actions.push({ key: "download", label: qsTr("Download"), activate: () => page.openEpisodeDownload(episode) })

        const nuvio = page.nuvioAccount
        if (nuvio && nuvio.available && nuvio.primaryProvider === "nuvio"
                && typeof nuvio.canUnwatchEpisode === "function" && typeof nuvio.unwatchEpisode === "function"
                && nuvio.canUnwatchEpisode(sid) && page.episodeWatched(episode))
            actions.push({ key: "unwatch", label: qsTr("Mark unwatched"), activate: () => nuvio.unwatchEpisode(sid) })
        if (typeof Progress !== "undefined" && Progress && typeof Progress.clearVideoResume === "function"
                && page.progressEntry(episode).id === sid)
            actions.push({ key: "clearResume", label: qsTr("Clear episode progress…"),
                activate: () => page.libraryRemovalRequested({
                    id: sid, type: "episode",
                    title: page.title + " · S" + page.episodeSeason(episode) + "E" + page.episodeNumber(episode)
                }, true) })
        return actions
    }
    function openEpisodeContext(index) {
        page.episodeKeyboardIndex=index; page.episodeContextChoice="play"; page.episodeContextReturnItem=episodeVirtualSpace
        page.episodeContextOpen=true
        Qt.callLater(function(){ episodeContextFocus.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeEpisodeContext(restore) {
        page.episodeContextOpen=false
        if (restore!==false && page.episodeContextReturnItem) Qt.callLater(function(){ episodeVirtualSpace.forceActiveFocus(Qt.PopupFocusReason) })
        page.episodeContextReturnItem=null
    }
    // Shell Back delegation (PF-03): true when one visible transient was closed.
    function requestEscape() {
        if (page.episodeContextOpen) { page.closeEpisodeContext(true); return true }
        if (sources.requestEscape()) return true
        if (page.episodeJumpOpen) { page.closeEpisodeJump(true); return true }
        if (page.seasonMenuOpen) { page.closeSeasonMenu(true); return true }
        return false
    }

    function activateEpisodeContext(choice) {
        const action = page.episodeContextActions.find(candidate => candidate.key === choice)
        if (action && choice === "clearResume") {
            page.closeEpisodeContext(false)
            episodeVirtualSpace.forceActiveFocus(Qt.PopupFocusReason)
            action.activate()
            return
        }
        if (action)
            action.activate()
        page.closeEpisodeContext(true)
    }

    function sourceBackdrop() {
        return banner.length ? banner : cover;
    }

    function sourceMetaLine() {
        var parts = [];
        if (year.length) parts.push(year);
        if (genresLine.length) parts.push(genresLine);
        return parts.join(" - ");
    }

    function episodeSourceLine(v) {
        var label = "S" + episodeSeason(v) + "E" + episodeNumber(v);
        var epTitle = v.title || v.name || "";
        return epTitle.length ? (label + " - " + epTitle) : label;
    }

    // "S1 · E03 · Name" for the player's startup loader — omits unknown parts, never null/undefined.
    function loadingEpisodeLine(v) {
        if (!v) return "";
        var parts = [];
        var s = episodeSeason(v);
        var e = episodeNumber(v);
        if (s !== undefined && s !== null && String(s).length) parts.push("S" + s);
        if (e !== undefined && e !== null && String(e).length) {
            var en = String(e);
            parts.push("E" + (en.length < 2 ? "0" + en : en));
        }
        var nm = v.title || v.name || "";
        if (nm.length) parts.push(nm);
        return parts.join(" · ");
    }

    function episodePlaybackTarget(v) {
        if (!v)
            return null;
        var target = shallowEpisodeTarget(v);
        target.context = adjacentEpisodeContext(v);
        return target;
    }

    function shallowEpisodeTarget(v) {
        if (!v)
            return null;
        return {
            "type": "series",
            "id": episodeStreamId(v),
            "title": page.title + " - S" + episodeSeason(v) + "E" + episodeNumber(v),
            "backdrop": sourceBackdrop(),
            "season": episodeSeason(v),
            "episode": episodeNumber(v),
            "metaLine": episodeSourceLine(v)
        };
    }

    // The playback queue for the active view, built from the native order:
    // Absolute yields one regular queue across source seasons; Seasons yields the
    // active-season queue exactly as before. The clicked row is located by exact
    // stream id (never by episode number, which repeats across seasons).
    function adjacentEpisodeContext(v) {
        var queue = AnimeEpisodePresentation.playbackTargets(
                        page.animeOrder, page.effectiveEpisodeOrder, page.activeSeason,
                        page.title, page.sourceBackdrop(), page.currentId());
        var targetId = episodeStreamId(v);
        var idx = -1;
        for (var i = 0; i < queue.length; i++)
            if (queue[i].id === targetId) { idx = i; break; }
        return {
            "metadata": page.sourceMetadata,
            "year": page.year,
            "episodeQueue": queue,
            "episodeIndex": idx,
            // Per-show startup-loader identity (Task 4a) — merged into every episode context.
            "logo": page.logo,
            "episodeStill": TheatreApi.normalizeArtUrl((v && v.thumbnail) || ""),
            "loaderBackdrop": page.banner,
            "episodeLine": page.loadingEpisodeLine(v),
            "adjacentEpisodes": {
                "prev": idx > 0 ? Object.assign({}, queue[idx - 1],
                                                { "context": { "year": page.year, "episodeQueue": queue, "episodeIndex": idx - 1 } }) : null,
                "next": (idx >= 0 && idx + 1 < queue.length)
                        ? Object.assign({}, queue[idx + 1],
                                        { "context": { "year": page.year, "episodeQueue": queue, "episodeIndex": idx + 1 } }) : null
            }
        };
    }

    function episodeIndex(number) {
        for (var i = 0; i < episodes.length; i++)
            if (episodeDisplayNumber(episodes[i]) === number)
                return i;
        return -1;
    }

    // Page-coordinate positioning (scroll-UX rework 2026-08-24): `episodeList` no longer
    // owns its own scrolling — `flick` (the page Flickable) is the single scroll surface, so
    // "jump to episode N" / "open at next-up" have to translate a row index into a
    // flick.contentY, not a ListView-internal position.
    //
    // The pinned chrome's total height (72px Back clearance + the chrome content itself);
    // scrollToEpisodeIndex lands a row just below it rather than under it.
    property real stickyHeaderHeight: titleBar.height + (ledgerBarFloat.visible ? ledgerBarFloat.height : 0)

    // Episode geometry is arithmetic because only a small moving window of delegates exists.
    // This keeps jump-to-episode and next-up positioning independent of delegate realization.
    function episodeOffsetForIndex(index) {
        if (index <= 0)
            return 0
        if (page.measuredEpisodes)
            return episodeGeometry.offsets[index]
        var y = index * page.compactEpisodeRowHeight
        if (page.nextUpEpisodeIndex >= 0 && page.nextUpEpisodeIndex < index)
            y += page.nextUpEpisodeRowHeight - page.compactEpisodeRowHeight
        return y
    }

    function episodeIndexAtOffset(offset) {
        if (!page.episodes.length)
            return 0
        var y = Math.max(0, Number(offset || 0))
        if (page.measuredEpisodes)
            return episodeGeometry.indexAtOffset(y)
        var nextIdx = page.nextUpEpisodeIndex
        if (nextIdx >= 0) {
            var nextStart = nextIdx * page.compactEpisodeRowHeight
            var nextEnd = nextStart + page.nextUpEpisodeRowHeight
            if (y >= nextStart && y < nextEnd)
                return nextIdx
            if (y >= nextEnd)
                y -= page.nextUpEpisodeRowHeight - page.compactEpisodeRowHeight
        }
        return Math.max(0, Math.min(page.episodes.length - 1,
                                    Math.floor(y / page.compactEpisodeRowHeight)))
    }

    function computeEpisodeWindowStart() {
        if (!page.episodes.length || page.episodeWindowLocalBottom < 0)
            return 0
        var first = page.episodeIndexAtOffset(Math.max(0, page.episodeWindowLocalTop))
        return Math.max(0, first - page.episodeWindowOverscanRows)
    }

    function computeEpisodeWindowEnd() {
        if (!page.episodes.length)
            return 0
        if (page.episodeWindowLocalTop > page.episodeContentHeight)
            return page.episodes.length
        if (page.episodeWindowLocalBottom < 0)
            return Math.min(page.episodes.length, page.episodeWindowOverscanRows * 2 + 1)
        var bottom = Math.max(0, Math.min(page.episodeContentHeight - 1,
                                         page.episodeWindowLocalBottom))
        var last = page.episodeIndexAtOffset(bottom)
        return Math.min(page.episodes.length, last + 1 + page.episodeWindowOverscanRows)
    }

    function computeNextUpEpisodeIndex() {
        for (var i = 0; i < page.episodes.length; i++)
            if (!page.episodeWatched(page.episodes[i]))
                return i
        return page.episodes.length ? page.episodes.length - 1 : -1
    }

    function scrollToEpisodeIndex(index) {
        if (index < 0)
            return
        var target = page.episodeVirtualContentY + page.episodeOffsetForIndex(index) - page.stickyHeaderHeight - 8
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, target))
    }

    // Season switch / order-mode switch (2026-08-24): land on the top of the episodes
    // section instead of resetting the list's own scroll (there is no list-owned scroll
    // any more) — the sticky chrome anchors itself there once flick.contentY reaches it.
    function scrollToEpisodesTop() {
        var top = ledgerBarFloat.placeholderContentY - titleBar.height
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, top))
    }

    function jumpToEpisodeNumber(number) {
        var index = episodeIndex(number);
        if (index < 0)
            return false;
        Qt.callLater(function() { page.scrollToEpisodeIndex(index) })
        page.closeEpisodeJump(true)
        return true;
    }

    function submitEpisodeJump() {
        var n = parseInt(episodeJumpDraft, 10);
        if (isNaN(n))
            return;
        jumpToEpisodeNumber(n);
    }

    function progressEntry(v) {
        if (typeof Progress === "undefined")
            return ({});
        var rev = Progress.revision;
        var entry = Progress.get("video", episodeStreamId(v));
        return entry || ({});
    }

    // Downloaded-first play (2026-07-31, Hemanth: a downloaded season still routed Play to the
    // sources sheet). If the stream id is in Download's library AND the file still exists, play
    // the local copy through the same openLocalVideoSession path the Continue card uses — never
    // a stream fetch. Returns true when it handled the play; false → caller opens sources as
    // before. `missing` (file deleted outside the app) deliberately falls back to sources.
    function tryPlayLocal(sid, label, kind) {
        if (typeof Download === "undefined" || !Download.hasVideo(sid))
            return false;
        var vids = Download.downloadedVideos() || [];
        for (var i = 0; i < vids.length; i++) {
            if (vids[i].id !== sid) continue;
            if (vids[i].missing) return false;
            var entry = (typeof Progress !== "undefined") ? (Progress.get("video", sid) || {}) : {};
            var resume = entry.resume || {};
            page.playLocalRequested({
                "path": vids[i].path,
                "id": sid,
                "title": vids[i].title || label,
                "art": vids[i].art || page.cover,
                "kind": kind,
                "playbackContext": { "metadata": page.sourceMetadata, "year": page.year, "logo": page.logo },
                "position": Number(resume.position || 0)
            });
            return true;
        }
        return false;
    }

    // Still downloading? Route through the arriving path (2026-07-31): it plays the
    // job's .part off disk and only goes live if the watcher outruns the download.
    function tryPlayArriving(sid) {
        if (typeof Download === "undefined")
            return false;
        var rows = Download.jobs() || [];
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].id === sid && String(rows[i].url || "").length) {
                page.playArrivingRequested(Object.assign({}, rows[i], {
                    playbackContext: Object.assign({}, rows[i].playbackContext || ({}), {
                        metadata: page.sourceMetadata, year: page.year, logo: page.logo })
                }));
                return true;
            }
        }
        return false;
    }

    function episodeProgressRatio(v) {
        var entry = progressEntry(v);
        var p = Number(entry.progress || 0);
        if (!isFinite(p) || p < 0)
            return 0;
        return Math.max(0, Math.min(1, p));
    }

    function episodeWatched(v) {
        var entry = progressEntry(v);
        var historyStore = typeof ProfileHistory !== "undefined" ? ProfileHistory : null;
        var historyRevision = historyStore ? historyStore.revision : 0;
        var nuvio = page.nuvioAccount;
        if (nuvio && nuvio.primaryProvider === "nuvio" && typeof nuvio.episodeUnwatched === "function") {
            var removalRevision = nuvio.removalRevision;
            if (nuvio.episodeUnwatched(episodeStreamId(v)))
                return false;
        }
        if (entry.watched === true || episodeProgressRatio(v) >= 0.90)
            return true;
        if (!historyStore)
            return false;
        var history = historyStore.get("episode", episodeStreamId(v));
        return !!history && (history.source === "nuvio" || history.source === "stremio")
            && Number(history.completedAt || 0) > 0;
    }

    function nextUpEpisode() {
        return page.nextUpEpisodeIndex >= 0 && page.nextUpEpisodeIndex < page.episodes.length
               ? page.episodes[page.nextUpEpisodeIndex] : null
    }
    function nextUpEpisodeNumber() {
        var e = page.nextUpEpisode()
        return e ? page.episodeNumber(e) : 0
    }
    // Next-up identity rides the stream id: provider episode numbers repeat across
    // seasons, so matching by number lights up two rows at once in Absolute view.
    function nextUpEpisodeId() {
        var e = page.nextUpEpisode()
        return e ? page.episodeStreamId(e) : ""
    }
    function nextUpDisplayNumber() {
        var e = page.nextUpEpisode()
        return e ? page.episodeDisplayNumber(e) : 0
    }

    function recentProgressSeason() {
        if (typeof Progress === "undefined")
            return -1;
        var rev = Progress.revision;
        var rows = Progress.recent("video", 80, true);
        var prefix = currentId() + ":";
        for (var i = 0; i < rows.length; i++) {
            var id = rows[i].id || "";
            if (id.indexOf(prefix) !== 0)
                continue;
            var parts = id.split(":");
            if (parts.length > 2)
                return Number(parts[1]);
        }
        return -1;
    }

    Theme { id: theme }
    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => {
        if (!sources.open && !page.episodeContextOpen && !page.seasonMenuOpen
                && titleNav.handleTitleArrow(event)) event.accepted = true
        else if (!event.accepted) theatreSeriesScrollKeys.handle(event)
    }
    Keys.onReleased: (event) => {
        titleNav.handleRelease(event)
        theatreSeriesScrollKeys.handleRelease(event)
    }
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    readonly property string automationFocusedObject: titleNav.automationActiveFocusIdentity
    KeyboardSpatialNavigator {
        id: titleNav
        root: page
        editableVerticalExit: true
        titleReady: !page.loading && flick.opacity > 0.01
        titlePrimary: heroWatchKeyboard
        titleSections: [titleBar, hero, ledgerBarFloat, episodeVirtualSpace, castRow, relatedRow]
    }

    onItemDataChanged: resolve()
    onEpisodesChanged: {
        page.episodeKeyboardIndex = page.episodes.length ? Math.max(0, Math.min(page.episodes.length - 1, page.episodeKeyboardIndex)) : 0
    }
    onActiveSeasonChanged: {
        // >= 0 so a Specials (season 0) pick is remembered too; resets during
        // resolve() are already guarded by `loading`.
        if (!loading && mediaType === "series" && activeSeason >= 0 && typeof Progress !== "undefined")
            Progress.rememberLastSeason(currentId(), activeSeason)
    }
    Component.onCompleted: if (currentId().length) resolve()

    function resolve() {
        if (page.metadataRequest) page.metadataRequest.cancelled = true
        var request = { cancelled: false }
        page.metadataRequest = request
        page.cancelMoreLike();
        if (sources.open) sources.hide()
        page.closeEpisodeContext(false)
        page.closeSeasonMenu(false)
        page.closeEpisodeJump(false)
        page.sheetEpisode = null
        page.pendingDownloadEpisode = null
        page.pendingSeasonPick = false
        page.seasonQueued = ({})
        page.moreLikeCards = []
        page.castPeople = []
        page.factRows = []
        page.logo = ""
        page.animeDoor = ""
        revealGuard.stop()
        loading = true;
        errorMsg = "";
        title = (itemData && itemData.title) ? itemData.title : "";
        mediaType = (itemData && itemData.type) ? itemData.type : "movie";
        banner = (itemData && itemData.art) ? itemData.art : "";
        cover = (itemData && itemData.cover) ? itemData.cover : "";
        year = "";
        genresLine = "";
        rating = "";
        runtime = "";
        sourceMetadata = ({});
        synopsis = "";
        sourceVideos = [];
        animeOrder = page.defaultAnimeOrder();
        episodeOrderMode = "";
        seasons = [];
        activeSeason = 0;
        resolvedId = "";
        tmdbId = 0;
        // Keep provider context for the episode-order/cast helpers, but resolve the
        // active title using the pinned canonical id when this page came from a collection.
        requestedSourceId = String((itemData && itemData.sourceId) || currentId());
        var id = currentId();
        if (!id) { loading = false; errorMsg = "No id for this title."; return; }
        revealGuard.restart();
        // Provider-backed page extras follow the canonical title too; keep the original
        // door only as saved/local ordering context, never as a second metadata lookup.
        page.animeDoor = String((itemData && itemData.canonicalSourceId)
            ? id : ((itemData && (itemData.sourceId || itemData.id)) || ""))
        var expectedCanonicalId = String((itemData && itemData.canonicalSourceId) || "")
        // PF-06: the exact catalogue record is a movie-only fallback after provider misses.
        var requestedType = mediaType
        TheatreApi.loadMeta(requestedType, id, function(meta) {
            if (request.cancelled) return
            meta = page.homeServerMetadataFallback(meta, requestedType, id)
            if (!meta) {
                errorMsg = "Couldn't load details.";
                loading = false;
                revealGuard.stop();
                return;
            }
            if (expectedCanonicalId && (!meta.id || String(meta.id) !== expectedCanonicalId)) {
                errorMsg = "This saved title no longer matches its canonical identity.";
                loading = false;
                revealGuard.stop();
                return;
            }
            if (meta.id) resolvedId = String(meta.id);
            // Take the TMDB id from the FINAL Cinemeta record (after any anime→imdb pivot),
            // so source extensions resolve the right title rather than the anime provider's id.
            page.tmdbId = Math.max(0, Math.floor(Number(meta.moviedb_id || meta.tmdbId || 0)));
            if (meta.name) title = meta.name;
            var bg = TheatreApi.normalizeArtUrl(meta.background || "");
            if (bg) banner = bg;
            var po = TheatreApi.normalizeArtUrl(meta.poster || "");
            if (po) cover = po;
            // per-show loader logo (stylized title art). Cinemeta often omits meta.logo, so fall
            // back to the metahub logo endpoint keyed by the imdb id — the same source Stremio uses.
            logo = TheatreApi.normalizeArtUrl(meta.logo
                || (meta.id ? "https://live.metahub.space/logo/medium/" + meta.id + "/img" : ""));
            year = meta.year ? String(meta.year) : (meta.releaseInfo || "");
            if (meta.genres && meta.genres.length) genresLine = meta.genres.slice(0, 3).join(" - ");
            rating = meta.imdbRating || "";
            runtime = meta.runtime || "";
            sourceMetadata = { released: meta.released || "", runtime: meta.runtime || "",
                aliases: meta.aliases || [], sourceId: page.requestedSourceId };
            synopsis = meta.description || "";
            page.factRows = TheatreFacts.factRows(meta, null)
            TheatreApi.loadAnimeCast(page.animeDoor, function(anime) {
                if (request.cancelled) return
                if (anime) {
                    page.castPeople = anime.cast
                    page.factRows = TheatreFacts.factRows(meta, anime)   // Studio + Source rows join
                } else {
                    page.castPeople = (meta.cast || []).map(function(n) {
                        return { "name": n, "role": "", "image": "" }
                    })
                }
            })
            var mltGenre = (meta.genres && meta.genres.length) ? meta.genres[0] : ""
            page._moreLikeCancel = TheatreApi.moreLikeThis(page.mediaType, page.animeDoor, page.resolvedId, mltGenre,
                                    (typeof MalCatalog !== "undefined") ? MalCatalog : null,
                                    function(cards) {
                                        if (request.cancelled) return
                                        page.moreLikeCards = cards || []
                                    })
            sourceVideos = meta.videos || [];
            page.rebuildAnimeOrder();
            page.onMetaLoaded(request);
            loading = false;
            revealGuard.stop();
        }, itemData);
    }

    function onMetaLoaded(request) {
        if (mediaType === "series") {
            seasons = computeSeasons(videos);
            var requestedSeason = Number((itemData && itemData.requestedSeason) || -1)
            var requestedEpisode = Number((itemData && itemData.requestedEpisode) || 0)
            activeSeason = (requestedSeason >= 0 && seasonExists(requestedSeason))
                           ? requestedSeason : defaultSeason();
            if (requestedEpisode > 0) {
                Qt.callLater(function() {
                    if (request.cancelled) return
                    var requestedIdx = page.episodeIndex(requestedEpisode)
                    if (requestedIdx >= 0)
                        page.scrollToEpisodeIndex(requestedIdx)
                })
                return
            }
            // Open on next-up, not episode 1 (Hemanth, scroll-UX rework 2026-08-24). If
            // everything is unwatched, next-up IS episode 1 (index 0) — leave the page at
            // the top so the hero stays visible instead of "scrolling" nowhere.
            var nextIdx = page.nextUpEpisodeIndex
            if (nextIdx > 0)
                Qt.callLater(function() {
                    if (!request.cancelled) page.scrollToEpisodeIndex(nextIdx)
                })
        } else {
            seasons = [];
            activeSeason = 0;
        }
    }

    Timer { id: revealGuard; interval: 12000; repeat: false; onTriggered: page.loading = false }

    // =====================================================================================
    // Visual half (new). Everything below is the rebuilt page; the logic above is unchanged.
    // =====================================================================================

    readonly property color focusGold: Qt.rgba(0.94, 0.77, 0.29, 1.0)
    readonly property int ledgerBarHeight: ledgerBarFloat.stackControls
        ? ledgerLeft.implicitHeight + ledgerRight.implicitHeight + 38
        : Math.max(56, Math.max(ledgerLeft.implicitHeight, ledgerRight.implicitHeight) + 16)
    readonly property int episodeRangeSize: 100
    readonly property bool longRun: page.episodes.length > page.episodeRangeSize
    property bool synopsisExpanded: false
    property real _lastPointerX: -1
    property real _lastPointerY: -1
    // The first episode row visible under the pinned bars — drives the range strip's marker.
    readonly property int firstVisibleEpisodeIndex:
        page.episodeIndexAtOffset(Math.max(0, flick.contentY + page.stickyHeaderHeight - page.episodeVirtualContentY))

    onRequestedSourceIdChanged: page.synopsisExpanded = false
    // Land keyboard focus on the episode the page opens at (next-up), not on row 1.
    onNextUpEpisodeIndexChanged: {
        if (page.episodeKeyboardIndex === 0 && page.nextUpEpisodeIndex > 0)
            page.episodeKeyboardIndex = page.nextUpEpisodeIndex
    }

    function focusEpisode(index) {
        if (index < 0 || index >= page.episodes.length) return
        page.episodeKeyboardIndex = index
        page.scrollToEpisodeIndex(index)
        episodeVirtualSpace.forceActiveFocus(Qt.OtherFocusReason)
    }
    function goToEpisodeDraft() {
        var n = parseInt(page.episodeJumpDraft, 10)
        if (isNaN(n)) return
        var idx = page.episodeIndex(n)
        if (idx < 0) return
        page.episodeJumpDraft = ""
        jumpInput.text = ""
        page.episodeJumpOpen = false
        page.focusEpisode(idx)
    }
    function jumpToNextUp() {
        if (page.nextUpEpisodeIndex >= 0) page.focusEpisode(page.nextUpEpisodeIndex)
    }
    function episodeTitle(entry) {
        return entry.name && entry.name.length ? entry.name
             : entry.title && entry.title.length ? entry.title : "Episode " + page.episodeDisplayNumber(entry)
    }

    // Status names only what differs from the ordinary "available" state; the date always shows.
    function episodeStatusText(v, nextUp, watched, ratio, onDisk, inQueue) {
        var parts = []
        if (nextUp) parts.push("Next up")
        else if (watched) parts.push("Watched")
        else if (ratio > 0.01) parts.push(Math.round(ratio * 100) + "% watched")
        if (onDisk) parts.push("Downloaded")
        else if (inQueue) parts.push("Downloading")
        if (v && v.released) {
            var d = new Date(v.released)
            if (d.getTime() > Date.now()) parts.push("Airs " + d.toLocaleDateString(Qt.locale(), Locale.ShortFormat))
            else parts.push(d.toLocaleDateString(Qt.locale(), Locale.ShortFormat))
        } else if (v) {
            parts.push("Upcoming")
        }
        return parts.join("  ·  ")
    }
    function ledgerHeading() {
        if (page.effectiveEpisodeOrder === "absolute") return "All episodes"
        return page.seasonLabel()
    }
    function ledgerCountText() {
        var watchedCount = 0
        for (var i = 0; i < page.episodes.length; ++i)
            if (page.episodeWatched(page.episodes[i])) watchedCount++
        var n = page.episodes.length
        var s = n.toLocaleString(Qt.locale(), "f", 0) + (n === 1 ? " episode" : " episodes")
        if (watchedCount > 0) s += "  ·  " + watchedCount.toLocaleString(Qt.locale(), "f", 0) + " watched"
        return s
    }

    MouseArea { anchors.fill: parent }
    Rectangle { anchors.fill: parent; color: "#06070b" }
    ShaderEffectSource {
        anchors.fill: parent
        sourceItem: page.backdrop
        live: true
        hideSource: false
        visible: page.backdrop !== null
        opacity: 0.32
    }
    Rectangle { anchors.fill: parent; color: Qt.rgba(0.024, 0.027, 0.043, 0.72) }

    Flickable {
        id: flick
        objectName: "theatreSeriesScroll"
        anchors.fill: parent
        contentWidth: width
        contentHeight: pageCol.height + Math.max(titleNav.tvDockBottomInset,
            touchMetrics.androidHost && page.Window.window ? (page.Window.window.browseBottomInset || 0) : 0)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: HouseScrollBar { flick: flick; showTrack: !touchMetrics.androidHost }
        opacity: page.loading ? 0.0 : 1.0
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        Column {
            id: pageCol
            width: flick.width
            spacing: 0
            topPadding: page.narrowPortrait ? titleBar.height : 0

            // ---- hero: the title's own art, washed, with the promise and the actions ----
            Item {
                id: hero
                width: parent.width
                height: page.phoneNarrow ? page.phoneArtHeight + heroCopy.implicitHeight + 46
                                         : Math.max(heroCopy.implicitHeight + titleBar.height + 72, Math.min(640, page.height * 0.6))
                Image {
                    id: heroArt
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: page.phoneNarrow ? page.phoneArtHeight : parent.height
                    source: page.banner.length ? page.banner : page.cover
                    sourceSize.width: 1920
                    fillMode: Image.PreserveAspectCrop
                    verticalAlignment: Image.AlignTop
                    asynchronous: true
                    cache: true
                    opacity: status === Image.Ready ? 0.9 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                }
                Rectangle {     // left-to-right: keeps the copy legible over any art
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.92) }
                        GradientStop { position: 0.55; color: Qt.rgba(0.024, 0.027, 0.043, 0.45) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.15) }
                    }
                }
                Rectangle {     // bottom fade into the page ground
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0.024, 0.027, 0.043, 0.0) }
                        GradientStop { position: 0.62; color: Qt.rgba(0.024, 0.027, 0.043, 0.25) }
                        GradientStop { position: 1.0; color: "#06070b" }
                    }
                }

                Column {
                    id: heroCopy
                    anchors.left: parent.left
                    anchors.leftMargin: page.bodyInset
                    anchors.bottom: page.phoneNarrow ? undefined : parent.bottom
                    anchors.top: page.phoneNarrow ? parent.top : undefined
                    anchors.topMargin: page.phoneNarrow ? page.phoneArtHeight + 20 : 0
                    anchors.bottomMargin: page.phoneNarrow ? 0 : 34
                    width: page.phoneNarrow ? parent.width - 2 * page.bodyInset
                                            : Math.min(820, parent.width - 2 * theme.margin)
                    spacing: 12
                    // The copy fades as it climbs, so it is gone before it reaches the title bar.
                    opacity: page.phoneNarrow ? 1 : Math.max(0, 1 - flick.contentY / Math.max(1, hero.height - titleBar.height - 40))

                    Text {
                        text: page.mediaType === "series" ? "Series  ·  Theatre" : "Movie  ·  Theatre"
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: 11
                        font.letterSpacing: 3
                        font.capitalization: Font.AllUppercase
                    }
                    Text {
                        width: parent.width
                        text: page.title
                        color: theme.ink
                        font.family: theme.display
                        font.pixelSize: page.phoneNarrow ? 36 : 60
                        font.weight: Font.DemiBold
                        lineHeight: 0.98
                        wrapMode: page.phoneNarrow ? Text.WrapAtWordBoundaryOrAnywhere : Text.WordWrap
                        maximumLineCount: page.phoneNarrow ? 2147483647 : 2
                        elide: page.phoneNarrow ? Text.ElideNone : Text.ElideRight
                    }
                    Flow {
                        width: parent.width
                        spacing: 12
                        Text {
                            visible: page.year.length > 0
                            text: page.year
                            color: theme.ink
                            font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                        }
                        Text {
                            visible: page.genresLine.length > 0
                            text: page.genresLine.split(" - ").join("  ·  ")
                            width: Math.min(implicitWidth, parent.width)
                            wrapMode: page.phoneNarrow ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                            color: theme.inkDim
                            font.family: theme.ui; font.pixelSize: 14
                        }
                        Row {
                            visible: page.rating.length > 0
                            spacing: 7
                            height: 20
                            Rectangle {
                                width: 34; height: 18; radius: 3
                                color: "#F5C518"
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    anchors.centerIn: parent
                                    text: "IMDb"
                                    color: "#111111"
                                    font.family: theme.ui; font.pixelSize: 10; font.weight: Font.Black
                                    font.letterSpacing: -0.45
                                }
                            }
                            Text {
                                text: page.rating
                                color: theme.ink
                                font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        Text {
                            visible: page.runtime.length > 0
                            text: page.runtime
                            color: theme.inkDim
                            font.family: theme.ui; font.pixelSize: 14
                        }
                    }
                    // On a phone, the secondary facts join the primary facts above the synopsis.
                    Grid {
                        objectName: "theatreDetailFacts"
                        visible: page.phoneNarrow && page.factRows.length > 0
                        width: parent.width
                        columns: page.narrowPortrait ? 2 : 1
                        columnSpacing: 16
                        rowSpacing: 12
                        Repeater {
                            model: page.factRows
                            Column {
                                required property var modelData
                                width: (parent.width - (parent.columns - 1) * parent.columnSpacing) / parent.columns
                                spacing: 3
                                Text { width: parent.width; text: modelData.k
                                       color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12 }
                                Text { width: parent.width; text: modelData.v
                                       color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                                       wrapMode: Text.WrapAtWordBoundaryOrAnywhere }
                            }
                        }
                    }
                    // Synopsis: desktop keeps More; phone shows the complete, wrapping text.
                    Column {
                        width: parent.width
                        spacing: 4
                        visible: page.synopsis.length > 0
                        Text {
                            id: synopsisText
                            width: Math.min(parent.width, 720)
                            text: page.synopsis
                            color: theme.inkDim
                            font.family: theme.ui
                            font.pixelSize: 15
                            lineHeight: 1.45
                            wrapMode: Text.WordWrap
                            maximumLineCount: page.phoneNarrow ? 2147483647 : (page.synopsisExpanded ? 40 : 3)
                            elide: page.phoneNarrow ? Text.ElideNone : Text.ElideRight
                        }
                        Item {
                            visible: !page.phoneNarrow && (synopsisText.truncated || page.synopsisExpanded)
                            width: moreText.implicitWidth + 8
                            height: 26
                            Text {
                                id: moreText
                                anchors.verticalCenter: parent.verticalCenter
                                x: 4
                                text: page.synopsisExpanded ? "Less" : "More"
                                color: synopsisMore.interactionActive ? theme.gold : theme.ink
                                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                            }
                            KeyboardAction {
                                id: synopsisMore
                                objectName: "theatreSynopsisMore"
                                anchors.fill: parent
                                accessibleName: page.synopsisExpanded ? "Show less" : "Read the full synopsis"
                                focusRadius: 6
                                focusColor: page.focusGold
                                onTriggered: page.synopsisExpanded = !page.synopsisExpanded
                            }
                        }
                    }
                    Flow {
                        id: heroActions
                        width: parent.width
                        spacing: 12
                        topPadding: 6

                        Rectangle {
                            objectName: "theatreSeriesWatch"
                            visible: page.mediaType !== "series" || page.heroEpisode() !== null
                            width: watchRow.implicitWidth + 40
                            height: page.narrowPortrait ? touchMetrics.targetSize(44) : 44
                            radius: 12
                            color: theme.gold
                            scale: heroWatchKeyboard.activeFocus ? 1.04 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Rectangle {     // the primary action's focus: a dark gap, then the gold ring
                                anchors.fill: parent
                                anchors.margins: -6
                                radius: parent.radius + 6
                                color: "transparent"
                                border.width: 3
                                border.color: theme.gold
                                visible: heroWatchKeyboard.activeFocus
                            }
                            Row {
                                id: watchRow
                                anchors.centerIn: parent
                                spacing: 9
                                PlayerIcon {
                                    kind: "play"
                                    ink: "#1a1306"
                                    width: 16; height: 16
                                    iconSize: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: {
                                        var ep = page.mediaType === "series" ? page.nextUpEpisode() : null
                                        if (!ep && page.mediaType === "series") ep = page.heroEpisode()
                                        if (!ep) return "Watch"
                                        var verb = page.episodeProgressRatio(ep) > 0.01 ? "Resume" : "Watch"
                                        return verb + "  S" + page.episodeSeason(ep) + " · E" + page.episodeDisplayNumber(ep)
                                    }
                                    color: "#1a1306"
                                    font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                            KeyboardAction {
                                id: heroWatchKeyboard
                                objectName: "theatreWatchAction"
                                anchors.fill: parent
                                anchors.leftMargin: -touchMetrics.targetInset(parent.width)
                                anchors.rightMargin: -touchMetrics.targetInset(parent.width)
                                anchors.topMargin: -touchMetrics.targetInset(parent.height)
                                anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
                                accessibleName: "Watch " + page.title
                                focusRadius: parent.radius
                                showFocusFrame: false
                                onTriggered: {
                                    // Series: the primary plays the next-up episode (the one you are
                                    // actually on), falling back to the first visible episode.
                                    if (page.mediaType === "series" && page.nextUpEpisode())
                                        page.openEpisodeForPlay(page.nextUpEpisode())
                                    else
                                        page.openHeroForPlay()
                                }
                            }
                        }
                        SmartPickToggle {
                            objectName: "theatreHeroSmartPick"
                            visible: page.narrowPortrait || page.mediaType !== "series"
                            sourcePicker: sources
                            fitContent: page.narrowPortrait
                            touchTargetSize: page.narrowPortrait ? touchMetrics.touchTargetSize : 44
                            width: Math.min(implicitWidth, parent.width)
                        }
                        // A full-width group starts a new line even when play leaves room.
                        // Outside portrait the keep buttons still join the original flow.
                        Flow {
                            id: keepActions
                            visible: page.narrowPortrait
                            width: heroActions.width
                            spacing: heroActions.spacing
                        }
                        states: State {
                            when: page.narrowPortrait
                            ParentChange { target: libraryAction; parent: keepActions }
                            ParentChange { target: collectionsAction; parent: keepActions }
                            ParentChange { target: notifPill; parent: keepActions }
                        }
                        LibraryButton {
                            id: libraryAction
                            world: "theatre"
                            entry: page.collectionEntry()
                            onRemoveRequested: (entry) => page.libraryRemovalRequested(entry, false)
                        }
                        CollectionsUi.AddToCollectionsButton {
                            id: collectionsAction
                            objectName: "theatreAddToCollections"
                            reference: CollectionsReferences.theatre(page)
                        }
                        // Notify-about-new-episodes toggle — only for SAVED series (spec §4.5).
                        Rectangle {
                            id: notifPill
                            objectName: "theatreSeriesNotifications"
                            visible: page.mediaType === "series" && (typeof Collection !== "undefined")
                                     && (Collection.revision, Collection.has("theatre", String(page.collectionEntry().id)))
                            readonly property bool on: (typeof Collection !== "undefined") ? (Collection.revision, page.libNotifOn()) : false
                            width: notifText.implicitWidth + 32
                            height: 42
                            radius: 11
                            color: notificationKeyboard.interactionActive ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.05)
                            border.width: 1
                            border.color: theme.edge
                            Text {
                                id: notifText
                                anchors.centerIn: parent
                                text: notifPill.on ? "Notifications on" : "Notifications off"
                                color: notifPill.on ? theme.ink : theme.inkDimmer
                                font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            KeyboardAction {
                                id: notificationKeyboard
                                anchors.fill: parent
                                accessibleName: notifPill.on ? "Turn notifications off" : "Turn notifications on"
                                focusRadius: parent.radius
                                focusColor: page.focusGold
                                onTriggered: page.toggleLibNotif()
                            }
                        }
                    }
                }
            }

            // ---- the facts: two wrapping columns, never clipped ----
            Item {
                width: parent.width
                height: !page.phoneNarrow && page.factRows.length ? factsGrid.implicitHeight + 36 : 0
                visible: !page.phoneNarrow && page.factRows.length > 0
                Grid {
                    id: factsGrid
                    x: theme.margin
                    y: 8
                    width: parent.width - 2 * theme.margin
                    columns: width > 1100 ? 2 : 1
                    columnSpacing: 56
                    rowSpacing: 10
                    readonly property real cellWidth: (width - (columns - 1) * columnSpacing) / columns
                    Repeater {
                        model: page.factRows
                        Row {
                            id: factRow
                            required property var modelData
                            width: factsGrid.cellWidth
                            spacing: 18
                            Text {
                                width: 104
                                text: factRow.modelData.k
                                color: theme.inkDimmer
                                font.family: theme.ui; font.pixelSize: 13
                            }
                            Text {
                                width: factRow.width - 122
                                text: factRow.modelData.v
                                color: theme.ink
                                font.family: theme.ui; font.pixelSize: 13
                                wrapMode: Text.WordWrap
                                lineHeight: 1.3
                            }
                        }
                    }
                }
            }

            // ---- episodes: the long-list ledger ----
            Item {
                id: episodesSection
                width: parent.width
                height: episodesCol.height
                visible: page.mediaType === "series" && page.videos.length > 0

                Column {
                    id: episodesCol
                    width: parent.width
                    spacing: 0

                    // Reserves the sticky bar's slot in the flow; ledgerBarFloat paints it.
                    Item {
                        id: ledgerPlaceholder
                        width: parent.width
                        height: page.ledgerBarHeight + 10
                    }

                    Item {
                        id: episodeVirtualSpace
                        objectName: "theatreEpisodeVirtualSpace"
                        width: parent.width
                        height: page.episodeContentHeight
                        property int currentIndex: page.episodeKeyboardIndex
                        onCurrentIndexChanged: page.episodeKeyboardIndex = currentIndex
                        focusPolicy: page.episodes.length > 0 ? Qt.TabFocus : Qt.NoFocus
                        function keyboardFocusEntry(reason) {
                            page.scrollToEpisodeIndex(currentIndex)
                            forceActiveFocus(reason)
                            return activeFocus
                        }
                        Keys.onPressed: (event) => {
                            // Typing digits on the list starts a Go-to, like a TV remote.
                            if (event.text.length === 1 && event.text >= "0" && event.text <= "9"
                                    && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
                                page.episodeJumpOpen = true
                                jumpInput.text = event.text
                                jumpInput.forceActiveFocus(Qt.ShortcutFocusReason)
                                jumpInput.cursorPosition = jumpInput.text.length
                                event.accepted = true
                                return
                            }
                            episodeKeys.handle(event)
                        }
                        KeyboardCollectionController {
                            id: episodeKeys; view: episodeVirtualSpace; orientation: "vertical"
                            count: page.episodes.length; contextEnabled: true
                            pageStep: Math.max(1, Math.floor((flick.height - page.stickyHeaderHeight) / page.compactEpisodeRowHeight))
                            positionIndexFn: function(index) { page.scrollToEpisodeIndex(index) }
                            onActivated: (index) => page.openEpisodeForPlay(page.episodes[index])
                            onContextRequested: (index) => page.openEpisodeContext(index)
                        }

                        Repeater {
                            id: episodeWindowRepeater
                            objectName: "theatreEpisodeWindow"
                            model: page.episodeWindowModel

                            delegate: Item {
                                id: ep
                                required property int index
                                required property var modelData
                                readonly property int absoluteIndex: page.episodeWindowStart + index
                                readonly property real progressRatio: page.episodeProgressRatio(modelData)
                                readonly property bool watched: page.episodeWatched(modelData)
                                readonly property bool nextUp: ep.absoluteIndex === page.nextUpEpisodeIndex
                                readonly property bool focused: episodeVirtualSpace.activeFocus
                                                               && page.episodeKeyboardIndex === ep.absoluteIndex
                                readonly property bool narrow: episodeVirtualSpace.width < 980
                                readonly property string sid: page.episodeStreamId(modelData)
                                readonly property bool onDisk: (typeof Download !== "undefined")
                                    ? (Download.queueRevision, Download.hasVideo(ep.sid)) : false
                                readonly property bool inQueue: page.queuedDownloadIds[ep.sid] === true
                                readonly property string still: ep.modelData.thumbnail
                                    ? TheatreApi.normalizeArtUrl(String(ep.modelData.thumbnail)) : ""
                                // Stills load only for rows that stay on screen: a fling past
                                // hundreds of episodes requests nothing for the rows it skipped.
                                property bool stillWanted: false
                                Timer { interval: 150; running: true; repeat: false; onTriggered: ep.stillWanted = true }

                                y: page.episodeOffsetForIndex(ep.absoluteIndex)
                                width: episodeVirtualSpace.width
                                height: page.episodeOffsetForIndex(ep.absoluteIndex + 1) - y

                                Rectangle {
                                    id: rowGround
                                    x: page.narrowPortrait ? page.bodyInset : theme.margin
                                    width: parent.width - 2 * x
                                    height: parent.height - 4
                                    y: 2
                                    radius: 10
                                    color: ep.focused ? Qt.rgba(0.94, 0.77, 0.29, 0.10)
                                         : (ep.nextUp ? Qt.rgba(0.94, 0.77, 0.29, 0.05)
                                         : (rowMa.containsMouse ? Qt.rgba(1, 1, 1, 0.04) : "transparent"))
                                    border.width: ep.focused ? 3 : 0
                                    border.color: theme.gold
                                }
                                Rectangle {
                                    objectName: ep.nextUp ? "theatreNextUpRail" : ""
                                    visible: ep.nextUp && !ep.focused && !page.narrowPortrait
                                    x: theme.margin
                                    y: 14
                                    width: 3
                                    height: parent.height - 28
                                    radius: 2
                                    color: theme.gold
                                }

                                Column {
                                    id: numberCol
                                    x: page.bodyInset + 8
                                    width: 58
                                    anchors.verticalCenter: page.phoneNarrow ? undefined : parent.verticalCenter
                                    y: page.phoneNarrow ? 25 : 0
                                    spacing: 1
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: page.episodeDisplayNumber(ep.modelData)
                                        color: ep.nextUp ? theme.gold : theme.ink
                                        font.family: theme.display
                                        font.pixelSize: 22
                                        font.weight: Font.DemiBold
                                        font.features: { "tnum": 1 }
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: page.episodeIsSpecial(ep.modelData) ? "SPECIAL" : "S" + page.episodeSeason(ep.modelData)
                                        color: theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 9
                                        font.letterSpacing: 1.1; font.weight: Font.DemiBold
                                    }
                                }

                                Rectangle {
                                    id: thumb
                                    x: numberCol.x + numberCol.width + (page.phoneNarrow ? 8 : 12)
                                    anchors.verticalCenter: page.phoneNarrow ? undefined : parent.verticalCenter
                                    y: page.phoneNarrow ? 10 : 0
                                    width: page.phoneNarrow ? 140 : 128
                                    height: page.phoneNarrow ? 82 : 72
                                    radius: 6
                                    clip: true
                                    color: "#15171f"
                                    Image {
                                        anchors.fill: parent
                                        source: ep.stillWanted ? (ep.still.length ? ep.still : page.sourceBackdrop()) : ""
                                        sourceSize.width: 256
                                        sourceSize.height: 144
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: true
                                        visible: status === Image.Ready
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !ep.still.length
                                        text: "E" + page.episodeDisplayNumber(ep.modelData)
                                        color: Qt.rgba(1, 1, 1, 0.5)
                                        font.family: theme.display; font.pixelSize: 20
                                    }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        height: 3
                                        visible: ep.progressRatio > 0.01 && !ep.watched
                                        color: Qt.rgba(0, 0, 0, 0.55)
                                        Rectangle { width: parent.width * ep.progressRatio; height: parent.height; color: theme.gold }
                                    }
                                    Rectangle {     // watched: a quiet check over the still
                                        visible: ep.watched
                                        anchors.right: parent.right; anchors.top: parent.top
                                        anchors.margins: 5
                                        width: 20; height: 20; radius: 10
                                        color: Qt.rgba(0, 0, 0, 0.6)
                                        Text { anchors.centerIn: parent; text: "✓"; color: page.watchedInk; font.pixelSize: 12; font.weight: Font.Bold }
                                    }
                                }

                                Column {
                                    id: episodeCopy
                                    objectName: "theatreEpisodeCopy_" + ep.absoluteIndex
                                    x: page.phoneNarrow ? page.bodyInset + 8 : thumb.x + thumb.width + 18
                                    y: page.phoneNarrow ? 107 : (ep.height - height) / 2
                                    width: page.phoneNarrow ? ep.width - 2 * (page.bodyInset + 8)
                                          : rowActions.x - 22 - x
                                    spacing: 3
                                    Row {
                                        width: parent.width
                                        spacing: 10
                                        Text {
                                            width: Math.min(implicitWidth, parent.width - (spBadge.visible ? spBadge.width + 10 : 0))
                                            text: page.episodeTitle(ep.modelData)
                                            color: theme.ink
                                            font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
                                            wrapMode: page.phoneNarrow ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                                            maximumLineCount: page.phoneNarrow ? 4 : 1
                                            elide: page.phoneNarrow ? Text.ElideNone : Text.ElideRight
                                        }
                                        Rectangle {
                                            id: spBadge
                                            visible: page.episodeIsSpecial(ep.modelData)
                                            width: spText.implicitWidth + 12; height: 17; radius: 4
                                            color: Qt.rgba(1, 1, 1, 0.08)
                                            border.width: 1; border.color: theme.edge
                                            Text { id: spText; anchors.centerIn: parent; text: "SPECIAL"; color: theme.inkDim
                                                   font.family: theme.ui; font.pixelSize: 9; font.letterSpacing: 1; font.weight: Font.DemiBold }
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        text: page.episodeStatusText(ep.modelData, ep.nextUp, ep.watched, ep.progressRatio, ep.onDisk, ep.inQueue)
                                        visible: text.length > 0
                                        color: ep.nextUp ? theme.gold : (ep.watched ? page.watchedInk : theme.inkDimmer)
                                        font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                        wrapMode: page.phoneNarrow ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                                        elide: page.phoneNarrow ? Text.ElideNone : Text.ElideRight
                                    }
                                    Text {
                                        visible: !!(ep.modelData.overview || ep.modelData.description)
                                        width: parent.width
                                        text: ep.modelData.overview || ep.modelData.description || ""
                                        color: theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        lineHeight: 1.3
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: page.phoneNarrow ? 3 : 2
                                        elide: page.phoneNarrow ? Text.ElideNone : Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    id: rowMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    // Hover is focus: moving the mouse over a row makes it the row
                                    // the keyboard continues from, so there is only ever one highlight.
                                    onPositionChanged: (mouse) => {
                                        // Only real pointer movement moves focus. When the list scrolls under a
                                        // still cursor, Qt reports a move at the same screen point: ignore it,
                                        // or focus and scrolling would chase each other.
                                        var g = rowMa.mapToItem(null, mouse.x, mouse.y)
                                        if (Math.abs(g.x - page._lastPointerX) < 1 && Math.abs(g.y - page._lastPointerY) < 1) return
                                        page._lastPointerX = g.x; page._lastPointerY = g.y
                                        if (page.episodeKeyboardIndex !== ep.absoluteIndex || !episodeVirtualSpace.activeFocus) {
                                            page.episodeKeyboardIndex = ep.absoluteIndex
                                            episodeVirtualSpace.forceActiveFocus(Qt.MouseFocusReason)
                                        }
                                    }
                                    onClicked: {
                                        page.episodeKeyboardIndex = ep.absoluteIndex
                                        episodeVirtualSpace.forceActiveFocus(Qt.MouseFocusReason)
                                        page.openEpisodeForPlay(ep.modelData)
                                    }
                                }

                                Row {
                                    id: rowActions
                                    anchors.right: parent.right
                                    anchors.rightMargin: page.phoneNarrow ? page.bodyInset : theme.margin + 16
                                    anchors.verticalCenter: page.phoneNarrow ? undefined : parent.verticalCenter
                                    y: page.phoneNarrow ? 30 : 0
                                    spacing: 8
                                    Rectangle {
                                        // Automation identity (Lanista): keyed by the episode's stream id,
                                        // stable while the virtual window recreates rows.
                                        objectName: "theatreEpisodePlay_" + String(ep.sid)
                                        width: 40; height: 40; radius: 20
                                        color: playMa.containsMouse ? theme.ink : Qt.rgba(1, 1, 1, 0.07)
                                        border.width: 1
                                        border.color: ep.nextUp ? theme.gold : theme.edge
                                        // Plain glyphs, not PlayerIcon: its per-icon colour effect is too
                                        // costly for rows that are rebuilt on every jump through 1,000+ episodes.
                                        Text {
                                            anchors.centerIn: parent
                                            anchors.horizontalCenterOffset: 2
                                            text: "▶︎"
                                            color: playMa.containsMouse ? "#111111" : (ep.nextUp ? theme.gold : theme.ink)
                                            font.family: "Segoe UI Symbol"
                                            font.pixelSize: 13
                                        }
                                        MouseArea {
                                            id: playMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                page.episodeKeyboardIndex = ep.absoluteIndex
                                                episodeVirtualSpace.forceActiveFocus(Qt.MouseFocusReason)
                                                page.openEpisodeForPlay(ep.modelData)
                                            }
                                        }
                                    }
                                    Rectangle {
                                        visible: typeof Download !== "undefined"
                                        width: 40; height: 40; radius: 20
                                        color: dlMa.containsMouse && !ep.onDisk && !ep.inQueue
                                               ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(1, 1, 1, 0.05)
                                        border.width: 1
                                        border.color: ep.onDisk ? page.watchedInk : theme.edge
                                        Text {
                                            anchors.centerIn: parent
                                            text: ep.onDisk ? "✓" : "↓"
                                            color: ep.onDisk ? page.watchedInk
                                                 : ep.inQueue ? theme.inkDimmer
                                                 : (dlMa.containsMouse ? theme.ink : theme.inkDim)
                                            font.pixelSize: 16
                                            font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            id: dlMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: (ep.onDisk || ep.inQueue) ? Qt.ArrowCursor : Qt.PointingHandCursor
                                            onClicked: {
                                                page.episodeKeyboardIndex = ep.absoluteIndex
                                                episodeVirtualSpace.forceActiveFocus(Qt.MouseFocusReason)
                                                page.openEpisodeDownload(ep.modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Item { width: 1; height: 44 }
                }
            }

            CastRow {
                id: castRow
                x: page.bodyInset
                width: parent.width - 2 * page.bodyInset
                people: page.castPeople
            }
            Item {
                width: parent.width
                height: 44
                visible: (page.castPeople || []).length > 0 && (page.moreLikeCards || []).length > 0
            }
            MoreLikeThisRow {
                id: relatedRow
                x: page.bodyInset
                width: parent.width - 2 * page.bodyInset
                cards: page.moreLikeCards
                onOpenRequested: function(item) { page.openItemRequested(item) }
            }
            Text {
                visible: !page.loading && page.errorMsg.length > 0
                x: theme.margin
                text: page.errorMsg
                color: "#e6a3a3"
                font.family: theme.ui; font.pixelSize: 13
                topPadding: 18
            }
            Item { width: 1; height: 110 }
        }
    }

    // ---- the ledger's sticky bar: order · season · Download season · Next · Go to ----
    Item {
        id: ledgerBarFloat
        // Keep touch drags on the sticky controls in the page Flickable.
        parent: touchMetrics.androidHost ? flick.contentItem : page
        objectName: "theatreLedgerBar"
        z: 30
        width: page.width
        height: page.ledgerBarHeight
        visible: page.mediaType === "series" && page.videos.length > 0 && !page.loading
        readonly property real controlsWidth: Math.max(0, width - 2 * page.bodyInset)
        readonly property bool stackControls: page.phoneNarrow
            || (ledgerRight.width > 0 && controlsWidth < ledgerRight.width + ledgerLeft.spacing + 160)
        readonly property real placeholderContentY: episodesSection.y + episodesCol.y + ledgerPlaceholder.y
        readonly property bool pinned: flick.contentY > (placeholderContentY - titleBar.height)
        y: Math.max(titleBar.height, placeholderContentY - flick.contentY)
            + (touchMetrics.androidHost ? flick.contentY : 0)

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0.024, 0.027, 0.043, 0.97)
            opacity: ledgerBarFloat.pinned ? 1.0 : 0.0
            Behavior on opacity {
                enabled: !page.narrowPortrait
                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
            }
            Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        height: 1; color: theme.edge }
        }

        Flow {
            id: ledgerLeft
            x: page.bodyInset
            width: ledgerBarFloat.stackControls ? ledgerBarFloat.controlsWidth
                                               : ledgerBarFloat.controlsWidth - ledgerRight.width - spacing
            y: ledgerBarFloat.stackControls ? 8 : (parent.height - implicitHeight) / 2
            spacing: page.phoneNarrow ? 8 : 22

            Column {
                visible: (page.seasons.length <= 1 && !page.seasonMenuAvailable) || page.effectiveEpisodeOrder === "absolute"
                spacing: 1
                Text {
                    text: page.ledgerHeading()
                    color: theme.ink
                    font.family: theme.display; font.pixelSize: 20; font.weight: Font.DemiBold
                }
                Text {
                    text: page.ledgerCountText()
                    color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 11; font.letterSpacing: 0.3
                }
            }

            // Absolute / Seasons — only when the native mapping is complete.
            Rectangle {
                visible: page.animeOrder && page.animeOrder.absoluteComplete === true
                height: 36
                width: orderRow.implicitWidth + 8
                radius: 18
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: 1; border.color: theme.edge
                Row {
                    id: orderRow
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: ["absolute", "seasons"]
                        delegate: Item {
                            id: orderBtn
                            required property string modelData
                            readonly property bool on: page.effectiveEpisodeOrder === orderBtn.modelData
                            width: orderText.implicitWidth + 28
                            height: 28
                            Rectangle { anchors.fill: parent; radius: 14
                                        color: orderBtn.on ? Qt.rgba(1, 1, 1, 0.14) : (orderAction.interactionActive ? Qt.rgba(1, 1, 1, 0.08) : "transparent") }
                            Text {
                                id: orderText
                                anchors.centerIn: parent
                                text: orderBtn.modelData === "absolute" ? "Absolute" : "Seasons"
                                color: orderBtn.on ? theme.gold : theme.inkDim
                                font.family: theme.ui; font.pixelSize: 13
                                font.weight: orderBtn.on ? Font.DemiBold : Font.Normal
                            }
                            KeyboardAction {
                                id: orderAction
                                objectName: orderBtn.modelData === "absolute" ? "theatreOrderAbsolute" : "theatreOrderSeasons"
                                anchors.fill: parent
                                accessibleName: orderText.text + " order"
                                focusRadius: 14
                                focusColor: page.focusGold
                                onTriggered: page.selectEpisodeOrder(orderBtn.modelData)
                            }
                        }
                    }
                }
            }

            // Seasons, ten or fewer: one row of pills.
            Flickable {
                id: seasonStrip
                visible: page.seasons.length > 1 && !page.seasonMenuAvailable && page.effectiveEpisodeOrder !== "absolute"
                width: Math.min(seasonPills.implicitWidth, ledgerLeft.width, Math.max(160, page.width * 0.42))
                height: 36
                contentWidth: seasonPills.implicitWidth
                contentHeight: height
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: seasonPills
                    spacing: 4
                    Repeater {
                        model: page.seasons
                        delegate: Item {
                            id: seasonBtn
                            required property var modelData
                            readonly property bool on: page.activeSeason === seasonBtn.modelData
                            width: seasonText.implicitWidth + 26
                            height: 36
                            Rectangle { anchors.fill: parent; anchors.topMargin: 3; anchors.bottomMargin: 3; radius: 15
                                        color: seasonBtn.on ? Qt.rgba(1, 1, 1, 0.14) : (seasonAction.interactionActive ? Qt.rgba(1, 1, 1, 0.08) : "transparent") }
                            Text {
                                id: seasonText
                                anchors.centerIn: parent
                                text: seasonBtn.modelData === 0 ? "Specials" : ("Season " + seasonBtn.modelData)
                                color: seasonBtn.on ? theme.gold : theme.inkDim
                                font.family: theme.ui; font.pixelSize: 13
                                font.weight: seasonBtn.on ? Font.DemiBold : Font.Normal
                            }
                            KeyboardAction {
                                id: seasonAction
                                objectName: "theatreSeason_" + seasonBtn.modelData
                                anchors.fill: parent
                                accessibleName: seasonText.text
                                focusRadius: 15
                                focusColor: page.focusGold
                                onActiveFocusChanged: if (activeFocus) {
                                    var p = seasonBtn.mapToItem(seasonPills, 0, 0)
                                    if (p.x < seasonStrip.contentX) seasonStrip.contentX = p.x
                                    else if (p.x + seasonBtn.width > seasonStrip.contentX + seasonStrip.width)
                                        seasonStrip.contentX = p.x + seasonBtn.width - seasonStrip.width
                                }
                                onTriggered: page.selectSeason(seasonBtn.modelData)
                            }
                        }
                    }
                }
            }

            // Portrait uses the same dropdown as long-running shows on desktop.
            Item {
                visible: page.seasonMenuAvailable
                width: seasonTrigger.width
                height: 36
                z: 40
                Rectangle {
                    id: seasonTrigger
                    width: seasonTrigT.implicitWidth + 50
                    height: 36
                    radius: 18
                    color: (seasonTriggerKeyboard.interactionActive || page.seasonMenuOpen) ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.06)
                    border.width: 1
                    border.color: page.seasonMenuOpen ? theme.gold : theme.edge
                    Text {
                        id: seasonTrigT
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.seasonLabel()
                        color: theme.ink
                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: "▾"
                        color: page.seasonMenuOpen ? theme.gold : theme.inkDim
                        font.pixelSize: 12
                    }
                    KeyboardAction {
                        id: seasonTriggerKeyboard
                        objectName: "theatreSeasonMenuButton"
                        anchors.fill: parent
                        accessibleName: "Choose season"
                        focusRadius: parent.radius
                        focusColor: page.focusGold
                        onTriggered: page.openSeasonMenu(seasonTriggerKeyboard)
                    }
                }
                Rectangle {
                    anchors.top: seasonTrigger.bottom
                    anchors.topMargin: 8
                    width: 236
                    height: Math.min(320, seasonMenuList.contentHeight + 12)
                    visible: page.seasonMenuOpen
                    radius: 14
                    color: Qt.rgba(0.045, 0.05, 0.075, 0.98)
                    border.width: 1
                    border.color: theme.edge
                    FocusScope {
                        id: seasonMenuFocus; anchors.fill: parent; z: 4
                        Keys.onPressed: (event) => {
                            var n = page.seasons.length
                            if (event.key === Qt.Key_Escape) { page.closeSeasonMenu(true); event.accepted = true; return }
                            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { event.accepted = true; return }
                            if (!n) return
                            if (event.key === Qt.Key_Up) page.seasonMenuKeyboardIndex = (page.seasonMenuKeyboardIndex + n - 1) % n
                            else if (event.key === Qt.Key_Down) page.seasonMenuKeyboardIndex = (page.seasonMenuKeyboardIndex + 1) % n
                            else if (event.key === Qt.Key_Home) page.seasonMenuKeyboardIndex = 0
                            else if (event.key === Qt.Key_End) page.seasonMenuKeyboardIndex = n - 1
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space
                                     || (titleNav.titleTvMode && event.key === Qt.Key_Select)) {
                                page.activateSeasonMenu(page.seasonMenuKeyboardIndex); event.accepted = true; return
                            }
                            else return
                            seasonMenuList.positionViewAtIndex(page.seasonMenuKeyboardIndex, ListView.Contain)
                            event.accepted = true
                        }
                    }
                    ListView {
                        id: seasonMenuList
                        anchors.fill: parent
                        anchors.margins: 6
                        clip: true
                        model: page.seasons
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Rectangle {
                            id: smRow
                            required property var modelData
                            required property int index
                            width: seasonMenuList.width
                            height: 36
                            radius: 9
                            color: seasonMenuFocus.activeFocus && page.seasonMenuKeyboardIndex === smRow.index
                                ? Qt.rgba(0.94, 0.77, 0.29, 0.12)
                                : (smMa.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                            border.width: seasonMenuFocus.activeFocus && page.seasonMenuKeyboardIndex === smRow.index ? 2 : 0
                            border.color: theme.gold
                            Text {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: smRow.modelData === 0 ? "Specials" : "Season " + smRow.modelData
                                color: page.activeSeason === smRow.modelData ? theme.gold : theme.inkDim
                                font.family: theme.ui; font.pixelSize: 13
                                font.weight: page.activeSeason === smRow.modelData ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                                id: smMa
                                objectName: "theatreSeasonMenu_" + smRow.modelData
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: page.seasonMenuKeyboardIndex = smRow.index
                                onClicked: page.activateSeasonMenu(smRow.index)
                            }
                        }
                    }
                }
            }
        }

        Flow {
            id: ledgerRight
            // Measure the controls before wrapping so a previous row cannot constrain this Flow.
            readonly property real singleRowWidth: {
                var total = 0
                for (const control of children) {
                    if (control.visible)
                        total += control.width + spacing
                }
                return Math.max(0, total - spacing)
            }
            x: ledgerBarFloat.stackControls ? page.bodyInset : parent.width - page.bodyInset - width
            y: ledgerBarFloat.stackControls ? ledgerLeft.y + ledgerLeft.implicitHeight + 10
                                            : (parent.height - implicitHeight) / 2
            width: Math.min(ledgerBarFloat.controlsWidth, singleRowWidth)
            spacing: 10

            SmartPickToggle {
                objectName: "theatreLedgerSmartPick"
                visible: !page.narrowPortrait
                sourcePicker: sources
                width: Math.min(implicitWidth, ledgerBarFloat.controlsWidth)
            }
            // Download the active season (hidden in Absolute order: "episodes" is the whole run).
            Rectangle {
                id: seasonDownloadAction
                visible: typeof Download !== "undefined" && page.episodes.length > 0
                         && page.effectiveEpisodeOrder !== "absolute" && (ledgerBarFloat.width > 1180 || page.phoneNarrow)
                height: 36
                width: dlSeasonRow.implicitWidth + 28
                radius: 18
                color: seasonDownloadKeyboard.interactionActive && !page.seasonQueued[page.activeSeason]
                       ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(1, 1, 1, 0.06)
                border.width: 1
                border.color: theme.edge
                Row {
                    id: dlSeasonRow
                    anchors.centerIn: parent
                    spacing: 8
                    PlayerIcon {
                        width: 15; height: 15
                        kind: page.seasonQueued[page.activeSeason] ? "check" : "download"
                        ink: page.seasonQueued[page.activeSeason] ? page.watchedInk : theme.inkDim
                    }
                    Text {
                        text: page.seasonQueued[page.activeSeason] ? "Season queued" : "Download season"
                        color: theme.inkDim
                        font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                    }
                }
                KeyboardAction {
                    id: seasonDownloadKeyboard
                    objectName: "theatreSeasonDownload"
                    anchors.fill: parent
                    enabled: !page.seasonQueued[page.activeSeason]
                    accessibleName: "Download season"
                    focusRadius: parent.radius
                    focusColor: page.focusGold
                    onTriggered: page.openSeasonPicker()
                }
            }

            // Next: jump straight to the episode you are on.
            Rectangle {
                visible: page.nextUpEpisodeIndex >= 0 && page.episodes.length > 1
                height: 36
                width: nextText.implicitWidth + 28
                radius: 18
                color: nextAction.interactionActive ? Qt.rgba(0.94, 0.77, 0.29, 0.16) : Qt.rgba(0.94, 0.77, 0.29, 0.08)
                border.width: 1
                border.color: Qt.rgba(0.94, 0.77, 0.29, 0.45)
                Text {
                    id: nextText
                    anchors.centerIn: parent
                    text: "Next · E" + page.nextUpDisplayNumber()
                    color: theme.gold
                    font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                }
                KeyboardAction {
                    id: nextAction
                    objectName: "theatreLedgerNextUp"
                    anchors.fill: parent
                    accessibleName: "Go to the next episode to watch"
                    focusRadius: parent.radius
                    focusColor: page.focusGold
                    onTriggered: page.jumpToNextUp()
                }
            }

            // Go to: an always-there number field (also reached by typing digits on the list).
            Rectangle {
                visible: page.episodes.length >= 12
                height: 36
                width: 132
                radius: 18
                color: Qt.rgba(1, 1, 1, 0.06)
                border.width: jumpInput.activeFocus ? 3 : 1
                border.color: jumpInput.activeFocus ? theme.gold : theme.edge
                Text {
                    anchors.left: parent.left; anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    visible: jumpInput.text.length === 0
                    text: "Go to #"
                    color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 13
                }
                TextInput {
                    id: jumpInput
                    objectName: "theatreLedgerGoTo"
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    verticalAlignment: TextInput.AlignVCenter
                    color: theme.ink
                    selectionColor: theme.gold
                    selectedTextColor: "#111111"
                    font.family: theme.ui; font.pixelSize: 13
                    validator: IntValidator { bottom: 0; top: 99999 }
                    activeFocusOnTab: true
                    onTextChanged: page.episodeJumpDraft = text
                    Keys.onReturnPressed: page.goToEpisodeDraft()
                    Keys.onEnterPressed: page.goToEpisodeDraft()
                    Keys.onPressed: (event) => {
                        if (titleNav.titleTvMode && event.key === Qt.Key_Select) {
                            page.goToEpisodeDraft()
                            event.accepted = true
                        }
                    }
                    Keys.onEscapePressed: {
                        text = ""
                        page.episodeJumpOpen = false
                        episodeVirtualSpace.forceActiveFocus(Qt.OtherFocusReason)
                    }
                    Keys.onDownPressed: episodeVirtualSpace.forceActiveFocus(Qt.TabFocusReason)
                }
            }
        }
    }

    // ---- the range strip: jump through a long run (One Piece) by hundreds ----
    Item {
        id: rangeStrip
        objectName: "theatreLedgerRangeStrip"
        z: 29
        visible: !touchMetrics.androidHost && page.longRun && ledgerBarFloat.visible && ledgerBarFloat.pinned
        x: page.width - theme.margin + 8
        y: titleBar.height + page.ledgerBarHeight + 10
        width: Math.max(34, theme.margin - 16)
        height: page.height - y - 110
        readonly property int rangeCount: Math.ceil(page.episodes.length / page.episodeRangeSize)
        readonly property real slot: rangeCount > 0 ? height / rangeCount : height
        readonly property int currentRange: Math.floor(page.firstVisibleEpisodeIndex / page.episodeRangeSize)
        readonly property int labelEvery: Math.max(1, Math.ceil(20 / Math.max(1, rangeStrip.slot)))

        function rangeAt(yy) {
            return Math.max(0, Math.min(rangeCount - 1, Math.floor(yy / slot)))
        }
        function jumpToRange(r) {
            var idx = Math.min(page.episodes.length - 1, r * page.episodeRangeSize)
            page.episodeKeyboardIndex = idx
            page.scrollToEpisodeIndex(idx)
        }

        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 2; height: parent.height; radius: 1; color: Qt.rgba(1, 1, 1, 0.08) }
        Repeater {
            model: rangeStrip.rangeCount
            delegate: Item {
                id: tick
                required property int index
                readonly property bool current: tick.index === rangeStrip.currentRange
                y: tick.index * rangeStrip.slot
                width: rangeStrip.width
                height: rangeStrip.slot
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.verticalCenter
                    width: tick.current ? 6 : 4
                    height: Math.max(4, Math.min(tick.current ? 18 : 6, parent.height - 2))
                    radius: 3
                    color: tick.current ? theme.gold : Qt.rgba(1, 1, 1, stripMa.containsMouse ? 0.45 : 0.25)
                }
                Text {
                    visible: tick.current || (tick.index % rangeStrip.labelEvery === 0 && stripMa.containsMouse)
                    anchors.right: parent.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: (tick.index * page.episodeRangeSize + 1).toLocaleString(Qt.locale(), "f", 0)
                    color: tick.current ? theme.gold : theme.inkDim
                    font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold
                    style: Text.Outline; styleColor: "#06070b"
                }
            }
        }
        MouseArea {
            id: stripMa
            anchors.fill: parent
            anchors.leftMargin: -8
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            onPressed: (mouse) => rangeStrip.jumpToRange(rangeStrip.rangeAt(mouse.y))
            onPositionChanged: (mouse) => { if (pressed) rangeStrip.jumpToRange(rangeStrip.rangeAt(mouse.y)) }
        }
    }

    // ---- the title bar: Back pill, world pills, search, system menu ----
    TitlePageBar {
        id: titleBar
        z: 40
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: page.narrowPortrait ? 46 : 76
        backInset: page.narrowPortrait ? page.bodyInset - 8 : theme.margin
        backObjectName: "theatreDetailBack"
        world: "Theatre"
        backLabel: page.backLabel
        solid: flick.contentY > 40 || page.loading
        onBackRequested: page.backRequested()
        onWorldRequested: (w) => page.worldRequested(w)
        onSearchRequested: page.searchRequested()
        onMinimizeRequested: page.minimizeRequested()
        onFullscreenRequested: page.fullscreenRequested()
        onQuitRequested: page.closeRequested()
    }

    Rectangle {
        id: episodeContextMenu
        visible: page.episodeContextOpen
        z: 80; anchors.centerIn: parent
        width: 210; height: episodeContextCol.implicitHeight + 12; radius: 12
        color: Qt.rgba(0.045, 0.05, 0.075, 0.98); border.width: 1; border.color: theme.edge
        FocusScope {
            id: episodeContextFocus; anchors.fill: parent
            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Escape) { page.closeEpisodeContext(true); event.accepted = true; return }
                if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { event.accepted = true; return }
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    page.activateEpisodeContext(page.episodeContextChoice); event.accepted = true; return
                }
                const actions = page.episodeContextActions
                const count = actions.length
                if (count === 0) return
                const current = actions.findIndex(action => action.key === page.episodeContextChoice)
                let next
                if (event.key === Qt.Key_Up) next = current < 0 ? count - 1 : (current + count - 1) % count
                else if (event.key === Qt.Key_Down) next = (current + 1) % count
                else if (event.key === Qt.Key_Home) next = 0
                else if (event.key === Qt.Key_End) next = count - 1
                else return
                page.episodeContextChoice = actions[next].key
                event.accepted = true
            }
        }
        Column {
            id: episodeContextCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.topMargin: 6
            Repeater {
                model: page.episodeContextActions
                delegate: Rectangle {
                    required property var modelData
                    width: episodeContextCol.width; height: 36; radius: 8
                    color: episodeContextFocus.activeFocus && page.episodeContextChoice === modelData.key ? Qt.rgba(1, 1, 1, 0.11) : "transparent"
                    Text { anchors.centerIn: parent; text: modelData.label; color: theme.ink; font.family: theme.ui; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: page.activateEpisodeContext(modelData.key) }
                }
            }
        }
    }

    Column {
        id: loadingState
        visible: page.loading
        opacity: page.loading ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        anchors.centerIn: parent
        width: parent.width * 0.7
        spacing: 14
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: page.title
            color: theme.ink
            font.family: theme.display; font.pixelSize: 34
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: page.errorMsg.length ? page.errorMsg : "Loading…"
            color: page.errorMsg.length ? "#e6a3a3" : theme.inkDim
            font.family: theme.ui; font.pixelSize: 14
        }
    }

    ScrollGlide { id: theatreSeriesGlide; flick: flick }
    KeyboardScrollController { id: theatreSeriesScrollKeys; flick: flick; glide: theatreSeriesGlide }

    SourcesSheet {
        id: sources
        // The Android page already fills the window; don't extend the sheet past it.
        anchors.bottomMargin: !touchMetrics.androidHost && page.Window.window
            ? -(page.Window.window.browseBottomInset || 0) : 0
        mediaMetadata: page.sourceMetadata
        z: 60
        backdrop: page.backdrop
        onOpenExtensionsRequested: (browseMoreSources) => page.openExtensionsRequested(browseMoreSources)
        onLocalMediaRequested: (path) => page.localMediaRequested(path)
        onPlayRequested: (infoHash, fileIdx, title, backdropUrl, subType, subId, streamCandidates, playbackContext) => page.playRequested(infoHash, fileIdx, title, backdropUrl, subType, subId, streamCandidates, playbackContext)
        onSmartPickStarted: (title, backdropUrl, subType, subId, playbackContext) =>
            page.smartPickStarted(title, backdropUrl, subType, subId, playbackContext)
        onSmartPickFailed: page.smartPickFailed()
        onDownloadRequested: (row) => {
            if (page.pendingSeasonPick) {
                page.queueSeasonDownload(row)
                page.pendingSeasonPick = false
            } else if (page.pendingDownloadEpisode) {
                page.queueEpisodeDownload(page.pendingDownloadEpisode, row)
                page.pendingDownloadEpisode = null
            } else if (page.mediaType === "series" && page.sheetEpisode) {
                page.queueEpisodeDownload(page.sheetEpisode, row)
            } else if (page.mediaType === "movie") {
                page.queueMovieDownload(row)
            }
        }
        onSeasonNoPacks: {
            if (page.pendingSeasonPick)
                page.queueSeasonDownload(null)
            page.pendingSeasonPick = false
        }
        onOpenChanged: if (!sources.open) {
            page.pendingSeasonPick = false
            page.pendingDownloadEpisode = null
        }
    }
}
