import QtQuick
import QtTest
import "../../../qml" as App

TestCase {
    id: suite
    name: "VaultLibraryAdapterUpdates"
    when: windowShown
    readonly property string cover: String(Qt.resolvedUrl("../../comicreader_fixtures/page-150x300.png"))
    readonly property string alternateCover: String(Qt.resolvedUrl("../../comicreader_fixtures/page-200x300.png"))
    readonly property string invalidCover: String(Qt.resolvedUrl("../../fixtures/vault/media/not-a-video.mp4"))
    property var adapter
    property var library
    property var progress
    property var service
    Component {
        id: libraryComponent
        QtObject {
            signal changed()
            signal personalPathsChanged()
            signal browseArtResolved(string rowKey)
            signal browseArtworkReady(string rowKey, string coverUrl)
            property bool scanning: false
            property bool firstFolderIndexing: false
            property bool scanCanCancel: false
            property string scanPhase: "discovering"
            property int scanDone: 0
            property string scanFolder: ""
            property int scanFolderDone: 0
            property int scanFolderTotal: 0
            property int cancelCalls: 0
            property string scanningRoot: "/private/stories"
            property var reads: ({})
            property string movieTitle: "A film"
            property string movieCover: suite.cover
            property bool movieAway: false
            property bool audiobookEnabled: false
            property bool mangaEnabled: false
            property bool mangaIdentified: false
            property var mangaKeys: ["manga"]
            function cancelScan() { ++cancelCalls }
            function count(name) { reads[name] = (reads[name] || 0) + 1 }
            function rootsDetail() { count("roots"); return [{path:"/fixture",fileCount:2,itemCount:2,available:true}] }
            function series(kind) {
                count("series")
                if (kind === "comic") {
                    count("requestedComic")
                    return [{key:"comic",kind:"comic",title:"An indexed comic"}]
                }
                if (kind === "manga")
                    return mangaEnabled ? mangaKeys.map(key => ({key:key, kind:"comic", mangaChapters:true,
                        localTitle:"a local manga", title:"a local manga", identityId:mangaIdentified ? "mal:12" : "",
                        identityTitle:mangaIdentified ? "A Catalogue Manga" : "",
                        coverUrl:mangaIdentified ? suite.alternateCover : ""})) : []
                return kind === "video" ? [{key:"film",kind:"video",identityId:"imdb:tt1234",identSource:"IMDB",identityTitle:movieTitle,identityType:"movie",identityYear:2020,coverUrl:movieCover,synopsis:"Synopsis"}]
                    : kind === "book" ? [{key:"book",kind:"book",identityId:"book:1",identityTitle:"A book",coverUrl:suite.cover}]
                    : kind === "audio" && audiobookEnabled
                        ? [{key:"vault-audio",kind:"audio",audiobook:true,title:"A story"}] : []
            }
            function shelfItems(kind,key) {
                count("shelfItems")
                if (mangaKeys.includes(key))
                    return [{id:"manga-chapter", kind:"comic", path:"/fixture/chapter",
                        coverUrl:suite.cover, chapterNumber:"1"}]
                var rows = [{id:key+"-file",kind:kind,path:"/fixture/"+key,size:10,mtimeMs:1000,durationSec:600,
                             identityRating:8.2,identityGenres:"Drama",identityId:key==="film"?"imdb:tt1234":"book:1",
                             identityTitle:key==="film"?movieTitle:"A book"}]
                if (key === "film") {
                    rows[0].away = movieAway
                    rows.push({id:"extra-file",kind:kind,path:"/fixture/Extra",extra:true,away:movieAway})
                }
                if (key === "vault-audio") return [{id:"local-audio",kind:"audio",path:"/fixture/story.mp3"}]
                return rows
            }
            function audiobookCopy(fileId) {
                count("audiobookCopy")
                return fileId === "local-audio" ? { workEvidence: {
                    title:"A story", series:"Stories", number:4, narrator:"A Reader"
                } } : {}
            }
            function seasonFactsForShow(key) { count("seasons"); return {} }
            function browseDetail(key) { count("physical"); return {runtimeText:"10m",ratingText:"IMDb 8.2",genresLine:"Drama",copies:[{path:"/fixture/film"}]} }
            function presentationDetail(key) { count("presentation"); return {runtimeText:"10m",ratingText:"IMDb 8.2",genresLine:"Drama",copies:[{path:"/fixture/film"}]} }
            function hiddenSeries() {
                count("hidden")
                return [{key:"hidden-comic",kind:"comic",title:"A hidden comic"}]
            }
            function admissionById() { count("admission"); return {"film-file":"Admitted"} }
        }
    }
    // Mirrors native Vault: sorted keys first, then one group at a time.
    Component {
        id: slicedLibraryComponent
        QtObject {
            id: sliced
            signal changed()
            signal personalPathsChanged()
            property int shelfRevision: 1
            property bool scanning: false
            property int titles: 300
            property string suffix: ""
            property int keyReads: 0
            property bool identified: true
            // Playability checks commit one video at a time, faster than a full load.
            property Timer checks: Timer {
                interval: 5; repeat: true
                onTriggered: { ++sliced.shelfRevision; sliced.changed() }
            }
            function rootsDetail() { return [] }
            function admissionById() { return {} }
            function shelfKeys() {
                ++keyReads
                return Array.from({length:titles}, (_, i) => ({kind:"video", key:"film" + i}))
            }
            function shelfGroup(kind, key) {
                const until = Date.now() + 1
                while (Date.now() < until) {}
                return {key:key, kind:kind, identityId:identified ? "imdb:tt" + key.slice(4) : "", identSource:"IMDB",
                    localTitle:"Clip " + key.slice(4),
                    identityTitle:identified ? "Film " + key.slice(4) + suffix : "", identityType:identified ? "movie" : "", coverUrl:suite.cover}
            }
            function shelfItems(kind, key) { return [{id:key + "-file", kind:kind, path:"/fixture/" + key}] }
        }
    }
    Component {
        id: audiobookCatalogComponent
        QtObject {
            signal revisionChanged()
            property bool titleCached: false
            property bool workCached: false
            property int searches: 0
            function search(title, limit) {
                ++searches
                return titleCached && title === "A story" ? [{id:"story",title:title}] : []
            }
            function work(id) {
                return workCached && id === "story" ? {
                    id:id, title:"A story", series:[{id:"stories",name:"Stories",numberText:"4"}],
                    recordings:[
                        {narrators:["A Reader","Castmate"],coverUrl:suite.invalidCover},
                        {narrators:["A Reader"],coverUrl:suite.alternateCover},
                        {narrators:["A Reader"],coverUrl:suite.cover}]
                } : {}
            }
        }
    }
    Component {
        id: progressComponent
        QtObject {
            signal changed()
            property var records: ({})
            function get(kind,id) { return records[id] || null }
            function recent(kind,limit) { return [] }
            function watchedMark(id) { return 0 }
        }
    }
    Component {
        id: serviceComponent
        QtObject {
            signal changed()
            signal profileChanged()
            property bool busy: false
            property int profileGeneration: 1
            property int reads: 0
            property var serverTabs: [{id:"server",provider:"jellyfin",state:"ready",enabled:true}]
            function serverLibraries(id) { reads++; return [{id:"movies",titles:[{id:"tt5678",kind:"movie",title:"Remote film"}]}] }
        }
    }
    Component { id: adapterComponent; App.VaultLibraryAdapter {} }
    function init() {
        library = createTemporaryObject(libraryComponent,suite)
        progress = createTemporaryObject(progressComponent,suite)
        service = createTemporaryObject(serviceComponent,suite)
        adapter = createTemporaryObject(adapterComponent,suite,{library:library,progressStore:progress,homeServers:service})
        tryVerify(function() { return adapter.allItems.length === 2 && adapter.readyShelfTitleCount === 2 })
        tryVerify(function() { return !adapter.shelfArtworkChecking })
        library.reads = ({}); service.reads = 0
    }
    function noLibraryReads() { compare(Object.keys(library.reads).length,0); compare(service.reads,0) }
    function test_hiddenLibraryCoalescesChangesAndClearsPrivateRows() {
        adapter.suspended = true
        library.movieTitle = "Changed offscreen"
        for (let i = 0; i < 40; ++i) library.changed()
        service.changed()
        progress.changed()
        wait(120)
        noLibraryReads()
        library.personalPathsChanged()
        compare(adapter.movies.length, 0)
        compare(adapter.allItems.length, 0)
        compare(adapter.roots.length, 0)
        adapter.suspended = false
        tryVerify(() => adapter.movies[0]?.title === "Changed offscreen")
        compare(library.reads.roots, 1)
        compare(service.reads, 1)
    }
    function test_reportsCurrentFolderAndEstimatesKnownWork() {
        library.scanning = true
        library.scanFolder = "/fixture/Dragon Ball"
        library.scanDone = 12
        compare(adapter.indexingFolder, "/fixture/Dragon Ball")
        compare(adapter.indexingStatus, "Finding files · 12 checked")
        compare(adapter.indexingEstimate, "")

        library.scanFolderTotal = 100
        library.scanFolderDone = 25
        adapter.stageSeconds = 10
        compare(adapter.indexingStatus, "Indexing current folder · 25 of 100 files")
        verify(adapter.indexingEstimate.includes("30"))

        library.scanFolder = "/fixture/Another series"
        library.scanFolderDone = 0
        library.scanFolderTotal = 0
        compare(adapter.indexingEstimate, "")
        noLibraryReads()
    }
    function test_audiobookArtFollowsCatalogueCacheWithoutRescanning() {
        const catalog = createTemporaryObject(audiobookCatalogComponent, suite)
        adapter.audiobookCatalog = catalog
        library.audiobookEnabled = true
        library.changed()
        tryVerify(() => adapter.allItems.some(row => row.audiobook))
        compare(adapter.audiobooks.length, 0)
        compare(library.reads.audiobookCopy, 1)
        const film = adapter.movies[0]
        catalog.titleCached = true
        catalog.revisionChanged()
        tryVerify(() => catalog.searches >= 2)
        compare(adapter.audiobooks.length, 0)
        catalog.workCached = true
        catalog.revisionChanged()
        tryVerify(() => adapter.audiobooks.length === 1 && adapter.audiobooks[0].cover === suite.alternateCover)
        const projectedAudio = adapter.allItems.find(row => row.audiobook)
        compare(projectedAudio.coverCandidates, [suite.cover])
        compare(adapter.audiobooks[0].identity.coverUrl, adapter.audiobooks[0].cover)
        verify(adapter.movies[0] === film)
        compare(library.reads.audiobookCopy, 1)
        const searches = catalog.searches
        library.changed()
        tryVerify(() => !adapter.busy)
        compare(library.reads.audiobookCopy, 1)
        compare(catalog.searches, searches)
        const reopened = createTemporaryObject(adapterComponent, suite,
            {library:library,audiobookCatalog:catalog,progressStore:progress,homeServers:service})
        tryVerify(() => reopened.audiobooks.length === 1)
        compare(reopened.audiobooks[0].cover, suite.alternateCover)
    }
    function test_deferredComicsStayOutOfSearchAndHidden() {
        library.mangaEnabled = true
        library.changed()
        tryVerify(() => adapter.manga.length === 1)
        compare(library.reads.series, 4)
        compare(library.reads.requestedComic, undefined)
        compare(adapter.search("local manga", "all", "").length, 1)
        compare(adapter.search("comic", "all", "").length, 0)
        compare(adapter.hiddenItems.length, 0)
        compare(adapter.unmatchedItems.length, 0)
    }
    function test_mangaShelfUsesCatalogueDisplayAndKeepsLocalChapterArtwork() {
        library.mangaEnabled = true
        library.changed()
        tryVerify(() => adapter.manga.length === 1)
        compare(adapter.manga[0].title, "a local manga")
        compare(adapter.manga[0].cover, "")
        compare(adapter.manga[0].items[0].coverUrl, suite.cover)

        library.mangaIdentified = true
        library.changed()
        tryVerify(() => adapter.manga[0].title === "A Catalogue Manga")
        tryVerify(() => adapter.manga[0].cover === suite.alternateCover)
        compare(adapter.manga[0].matchTitle, "a local manga")
        compare(adapter.manga[0].items[0].coverUrl, suite.cover)
    }
    function test_matchedMangaCombinesFoldersOnlyWithinReadingMode() {
        library.mangaEnabled = true
        library.mangaKeys = ["manga::folder-a", "manga::folder-b", "manga::volumes::folder-c"]
        library.changed()
        tryVerify(() => adapter.manga.length === 3)
        library.mangaIdentified = true
        library.changed()
        tryVerify(() => adapter.manga.length === 2)
        const chapters = adapter.manga.find(row => !row.seriesKey.startsWith("manga::volumes::"))
        compare(chapters.copies.length, 2)
        compare(chapters.items.length, 2)
        compare(adapter.manga.find(row => row !== chapters).copies.length, 1)
    }
    function test_indexingUsesNativeStateWithoutReprojectingShelves() {
        service.busy = true
        library.firstFolderIndexing = true
        compare(adapter.busy, true)
        compare(adapter.indexing, false)
        compare(adapter.firstFolderIndexing, false)
        compare(adapter.indexingStatus, "")
        service.busy = false
        library.changed()
        compare(adapter.busy, true)
        compare(adapter.indexing, false)
        tryCompare(adapter, "busy", false)
        library.reads = ({})

        library.scanning = true
        library.scanDone = 1
        library.scanCanCancel = true
        compare(adapter.indexing, true)
        compare(adapter.firstFolderIndexing, true)
        compare(adapter.indexingStatus, "Scanning folders · 2 titles ready")
        adapter.cancelScan()
        compare(library.cancelCalls, 1)
        library.scanPhase = "processing"
        library.scanDone = 14
        compare(adapter.indexingStatus, "Scanning folders · 2 titles ready")
        library.scanPhase = "publishing"
        library.scanCanCancel = false
        compare(adapter.indexingStatus, "Scanning folders · 2 titles ready")
        adapter.cancelScan()
        compare(library.cancelCalls, 1)
        library.scanning = false
        compare(adapter.indexingStatus, "")
        noLibraryReads()
    }
    function test_artworkBurstPatchesOnlyFinalCover() {
        const books = adapter.books
        const unmatched = adapter.unmatchedItems
        const hidden = adapter.hiddenItems
        for (let i=0;i<20;++i) {
            library.browseArtResolved("film")
            library.browseArtworkReady("film", i < 19 ? suite.invalidCover : suite.alternateCover)
        }
        tryVerify(function() { return adapter.movies[0].cover === suite.alternateCover })
        noLibraryReads()
        compare(adapter.movies[0].runtimeText,"10m")
        compare(adapter.movies[0].imdbRating,8.2)
        compare(adapter.movies[0].genres,"Drama")
        compare(adapter.movies[0].identity.coverUrl,suite.alternateCover)
        verify(adapter.books === books)
        verify(adapter.unmatchedItems === unmatched)
        verify(adapter.hiddenItems === hidden)
    }
    function test_invalidCoverAndDelayedArtworkLeaveIndexedRowsAccessible() {
        library.personalPathsChanged()
        library.movieCover = suite.invalidCover
        library.changed()
        tryVerify(() => !adapter.busy && adapter.books.length === 1)
        compare(adapter.movies.length, 0)
        compare(adapter.counts.movies, 0)
        compare(adapter.readyShelfTitleCount, 1)
        const row = adapter.search("film", "all", "")[0]
        compare(row.seriesKey, "film")
        compare(row.items[0].path, "/fixture/film")

        // A backend notification can carry a source before the image decoder accepts it.
        library.browseArtworkReady("film", suite.alternateCover)
        adapter.flushArtwork()
        compare(adapter.movies.length, 0)
        verify(adapter.shelfArtworkChecking)
        tryVerify(() => adapter.counts.movies === 1)
        compare(adapter.movies[0].cover, suite.alternateCover)
        compare(adapter.rowsForKind("movie"), adapter.movies)
        compare(adapter.readyShelfTitleCount, 2)
        compare(adapter.movies[0].items[0].path, "/fixture/film")
    }
    function test_cachedArtworkSurvivesOfflineRescan() {
        const movie = adapter.movies[0]
        library.scanning = true
        library.movieAway = true
        library.changed()
        tryVerify(() => adapter.movies.length === 1 && adapter.movies[0].offline)
        compare(adapter.movies[0].cover, movie.cover)
        compare(adapter.movies[0].id, movie.id)
        compare(adapter.readyShelfTitleCount, 2)
        library.scanning = false
        tryCompare(adapter, "busy", false)
        compare(adapter.counts.movies, 1)
    }
    function test_progressBurstRejoinsAndClearsDeletedProgress() {
        progress.records = {"book-file":{id:"book-file",progress:0.4,updatedAt:10,resume:{path:"/fixture/book",chapterTitle:"Chapter 2"}}}
        for(let i=0;i<20;++i) progress.changed()
        tryVerify(function() { return adapter.books[0].hasProgress === true })
        noLibraryReads()
        compare(adapter.continueItems[0].title,"A book")
        compare(adapter.books[0].progressFraction,0.4)
        progress.records=({}); progress.changed()
        tryVerify(function() { return adapter.books[0].hasProgress === false })
        compare(adapter.books[0].progressFraction,0)
        compare(adapter.books[0].resumePath,"")
        compare(adapter.continueItems.length,0)
        noLibraryReads()
    }
    function test_structuralBurstIsCoalescedAndRetainsMetadata() {
        library.movieTitle="Updated film"
        for(let i=0;i<20;++i) library.changed()
        tryVerify(function() { return adapter.movies[0].title === "Updated film" })
        compare(library.reads.roots,1); compare(library.reads.series,4)
        compare(library.reads.shelfItems,2)
        compare(library.reads.seasons,undefined)
        compare(library.reads.presentation,undefined)
        compare(library.reads.physical,undefined)
        compare(adapter.movies[0].progressItems.length,1)
        compare(adapter.movies[0].imdbRating,8.2)
    }
    function test_artworkCannotPublishAheadOfPendingRevision() {
        library.movieTitle="Revised film"
        library.changed()
        library.browseArtworkReady("film","file:///obsolete.jpg")
        adapter.artworkTimer.triggered()
        compare(adapter.movies[0].cover,suite.cover)
        compare(Object.keys(library.reads).length,0)
        tryVerify(function() { return adapter.movies[0].title==="Revised film" })
        compare(adapter.movies[0].cover,suite.cover)
    }
    function test_personalChoicesRetireCachedArtworkBeforeRefresh() {
        compare(adapter.movies[0].cover, suite.cover)
        library.browseArtworkReady("film", "file:///pending.jpg")
        library.movieCover = ""
        library.changed()
        library.personalPathsChanged()
        compare(adapter.movies.length, 0)
        compare(Object.keys(adapter.pendingArtwork).length, 0)
        tryVerify(function() { return adapter.allItems.some(row => row.kind === "movie") })
        compare(adapter.allItems.find(row => row.kind === "movie").cover, "")
        compare(adapter.movies.length, 0)
    }
    function test_profileSwitchRetiresRemoteRowsBeforeQueuedProgress() {
        progress.changed()
        service.serverTabs=[];service.profileGeneration++;service.profileChanged()
        tryVerify(function() { return adapter.servers.length===0 })
        compare(Object.keys(adapter.serverRows).length,0)
        noLibraryReads()
    }
    function test_steadyChangesCannotStarveTheFullShelf() {
        const busy = createTemporaryObject(slicedLibraryComponent, suite)
        busy.checks.start()
        adapter.library = busy
        tryVerify(() => adapter.allItems.length === busy.titles, 8000)
        verify(busy.checks.running)

        // Changes that landed during a load still arrive, without a reload for each one.
        busy.suffix = " revised"
        wait(200)
        busy.checks.stop()
        tryVerify(() => !adapter.localShelvesUpdating, 12000)
        verify(adapter.allItems.every(row => row.title.endsWith(" revised")))
        verify(busy.keyReads < 10, "reloads " + busy.keyReads)
    }
    function test_unrecognisedVideosStayInUnmatched() {
        const clips = createTemporaryObject(slicedLibraryComponent, suite, {titles: 3, identified: false})
        adapter.library = clips
        tryVerify(() => adapter.unmatchedItems.length === 3 && !adapter.busy)
        compare(adapter.movies.length, 0)
        compare(adapter.counts.movies, 0)
        compare(adapter.heroItems.length, 0)
        compare(adapter.search("clip", "all", "").length, 3)
        clips.identified = true; ++clips.shelfRevision
        clips.changed()
        tryVerify(() => adapter.movies.length === 3 && !adapter.busy)
        compare(adapter.unmatchedItems.length, 0)
    }
    function test_largeLibraryKeepsFillingWhileItLoads() {
        const large = createTemporaryObject(slicedLibraryComponent, suite, {titles: 1500})
        const seen = new Set()
        const note = () => seen.add(adapter.allItems.length)
        adapter.allItemsChanged.connect(note)
        adapter.library = large
        tryVerify(() => adapter.allItems.length === large.titles, 15000)
        adapter.allItemsChanged.disconnect(note)
        verify(Array.from(seen).some(count => count >= 512 && count < large.titles), Array.from(seen).join())
    }
    function test_personalChoicesStopALoadInProgress() {
        const busy = createTemporaryObject(slicedLibraryComponent, suite)
        adapter.library = busy
        tryVerify(() => adapter.projectionBuild !== null && adapter.allItems.length > 0)
        busy.titles = 0
        busy.personalPathsChanged()
        compare(adapter.projectionBuild, null)
        compare(adapter.allItems.length, 0)
        tryVerify(() => !adapter.localShelvesUpdating)
        compare(adapter.allItems.length, 0)
    }
    function test_replacementAndDestructionCancelQueuedWork() {
        library.browseArtworkReady("film","file:///obsolete.jpg")
        const replacement=createTemporaryObject(libraryComponent,suite,{movieTitle:"Replacement"})
        adapter.library=replacement
        tryVerify(function() { return adapter.movies.length === 1 && adapter.movies[0].title==="Replacement" })
        compare(adapter.movies[0].cover,suite.cover)
        replacement.reads=({})
        progress.changed();replacement.browseArtworkReady("film","file:///pending.jpg")
        adapter.destroy();adapter=null;wait(30)
        compare(Object.keys(replacement.reads).length,0)
    }
}
