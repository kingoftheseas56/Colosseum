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
            property int cancelCalls: 0
            property string scanningRoot: "/private/stories"
            property var reads: ({})
            property string movieTitle: "A film"
            property string movieCover: suite.cover
            property bool movieAway: false
            property bool audiobookEnabled: false
            property bool movieMatched: true
            property bool persistedLooseFiles: false
            property bool traceEnabled: false
            property var traceEvents: []
            function traceEvent(name, fields) { traceEvents.push({ name: name, fields: fields }) }
            function cancelScan() { ++cancelCalls }
            function count(name) { reads[name] = (reads[name] || 0) + 1 }
            function rootsDetail() { count("roots"); return [{path:"/fixture",fileCount:2,itemCount:2,available:true}] }
            function series(kind) {
                count("series")
                if (kind === "comic") {
                    count("requestedComic")
                    return [{key:"comic",kind:"comic",title:"An indexed comic"}]
                }
                return kind === "video" ? [{key:"film",kind:"video",identityId:"imdb:tt1234",catalogueAdmitted:movieMatched,identSource:"IMDB",
                            identityTitle:movieTitle,identityType:"movie",identityYear:2020,coverUrl:movieCover,synopsis:"Synopsis"}]
                        .concat(persistedLooseFiles ? [{key:"tutorial",kind:"video",title:"Adobe Tutorial",localVideoSeries:true,coverUrl:suite.cover}] : [])
                    : kind === "book" ? [{key:"book",kind:"book",identityId:"biblio:1",catalogueAdmitted:true,identityTitle:"A book",coverUrl:suite.cover}]
                    : kind === "audio" && audiobookEnabled
                        ? [{key:"vault-audio",kind:"audio",audiobook:true,identityId:"audiosilo:story",identityTitle:"A story",catalogueAdmitted:true}]
                        : kind === "audio" && persistedLooseFiles
                            ? [{key:"gladiator-audio",kind:"audio",title:"Gladiator audio track",coverUrl:suite.cover}] : []
            }
            function shelfItems(kind,key) {
                count("shelfItems")
                var rows = [{id:key+"-file",kind:kind,path:"/fixture/"+key,size:10,mtimeMs:1000,durationSec:600,
                             catalogueAdmitted:key === "film" ? movieMatched : true,
                             identityRating:8.2,identityGenres:"Drama",identityId:key==="film"?"imdb:tt1234":"biblio:1",
                             identityTitle:key==="film"?movieTitle:"A book"}]
                if (key === "film") {
                    rows[0].away = movieAway
                    rows.push({id:"extra-file",kind:kind,path:"/fixture/Extra",extra:true,away:movieAway})
                    if (persistedLooseFiles) rows.push({id:"old-tutorial-in-film",kind:kind,path:"/fixture/Adobe Tutorial.mp4",
                        catalogueAdmitted:false,identityId:"imdb:tt1234"})
                }
                if (key === "vault-audio") return [{id:"local-audio",kind:"audio",path:"/fixture/story.mp3",
                    identityId:"audiosilo:story",identityTitle:"A story",catalogueAdmitted:true}]
                return rows
            }
            function audiobookCopy(fileId) {
                count("audiobookCopy")
                return fileId === "local-audio" ? { workId: "story", workEvidence: {
                    title:"A story", series:"Stories", number:4, narrator:"A Reader"
                } } : {}
            }
            function seasonFactsForShow(key) { count("seasons"); return {} }
            function browseDetail(key) { count("physical"); return {runtimeText:"10m",ratingText:"IMDb 8.2",genresLine:"Drama",copies:[{path:"/fixture/film"}]} }
            function presentationDetail(key) { count("presentation"); return {runtimeText:"10m",ratingText:"IMDb 8.2",genresLine:"Drama",copies:[{path:"/fixture/film"}]} }
            function hiddenSeries() {
                count("hidden")
                return [{key:"hidden-comic",kind:"comic",title:"A hidden comic",catalogueAdmitted:true}]
                    .concat(persistedLooseFiles ? [{key:"hidden-tutorial",kind:"video",title:"Hidden Adobe Tutorial",coverUrl:suite.cover}] : [])
            }
            function admissionById() { count("admission"); return {"film-file":"Admitted"} }
        }
    }
    Component {
        id: audiobookCatalogComponent
        QtObject {
            signal revisionChanged()
            property bool workCached: false
            property int searches: 0
            property int workRequests: 0
            function search(title, limit) { ++searches; return [] }
            function work(id) {
                ++workRequests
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
    function test_audiobookArtFollowsCatalogueCacheWithoutRescanning() {
        const catalog = createTemporaryObject(audiobookCatalogComponent, suite)
        adapter.audiobookCatalog = catalog
        library.audiobookEnabled = true
        library.changed()
        tryVerify(() => adapter.allItems.some(row => row.audiobook))
        compare(adapter.audiobooks.length, 0)
        compare(library.reads.audiobookCopy, 1)
        const film = adapter.movies[0]
        tryCompare(catalog, "workRequests", 1)
        compare(adapter.audiobooks.length, 0)
        catalog.workCached = true
        catalog.revisionChanged()
        tryVerify(() => adapter.audiobooks.length === 1 && adapter.audiobooks[0].cover === suite.alternateCover)
        const projectedAudio = adapter.allItems.find(row => row.audiobook)
        compare(projectedAudio.coverCandidates, [suite.cover])
        compare(adapter.audiobooks[0].identity.coverUrl, adapter.audiobooks[0].cover)
        verify(adapter.movies[0] === film)
        compare(library.reads.audiobookCopy, 1)
        const workRequests = catalog.workRequests
        library.changed()
        tryVerify(() => !adapter.busy)
        compare(library.reads.audiobookCopy, 1)
        compare(catalog.workRequests, workRequests)
        compare(catalog.searches, 0)
        const reopened = createTemporaryObject(adapterComponent, suite,
            {library:library,audiobookCatalog:catalog,progressStore:progress,homeServers:service})
        tryVerify(() => reopened.audiobooks.length === 1)
        compare(reopened.audiobooks[0].cover, suite.alternateCover)
    }
    function test_deferredComicsStayOutOfSearchAndHidden() {
        library.changed()
        tryCompare(library.reads, "series", 3)
        compare(library.reads.requestedComic, undefined)
        compare(adapter.search("comic", "all", "").length, 0)
        compare(adapter.hiddenItems.length, 0)
        compare(adapter.rowsForKind("unmatched").length, 0)
    }
    function test_legacyUnknownRowsCannotPublishWithArtworkOrProgress() {
        library.persistedLooseFiles = true
        progress.records = {"tutorial-file": {id:"tutorial-file",progress:0.4}, "old-tutorial-in-film": {id:"old-tutorial-in-film",progress:0.6}}
        library.changed()
        tryVerify(() => !adapter.busy && adapter.movies[0].items.length === 1)
        compare(adapter.allItems.length, 2)
        compare(adapter.readyShelfTitleCount, 2)
        compare(adapter.shows.length, 0)
        compare(adapter.search("adobe", "all", "").length, 0)
        compare(adapter.search("gladiator", "all", "").length, 0)
        compare(adapter.rowsForKind("audio").length, 0)
        compare(adapter.rowsForKind("unmatched").length, 0)
        compare(adapter.hiddenItems.length, 0)
        compare(adapter.continueItems.length, 0)
        compare(adapter.heroItems.map(row => row.seriesKey), ["film", "book"])

        const reopened = createTemporaryObject(adapterComponent, suite,
            {library:library,progressStore:progress,homeServers:service})
        tryVerify(() => !reopened.busy && reopened.readyShelfTitleCount === 2)
        compare(reopened.search("adobe", "all", "").length, 0)
    }
    function test_revokedIdentityRemovesPreviouslyReadyTitleDuringScan() {
        library.scanning = true
        library.movieMatched = false
        library.changed()
        tryVerify(() => adapter.counts.movies === 0)
        library.browseArtworkReady("film", suite.alternateCover)
        compare(adapter.search("film", "all", "").length, 0)
        verify(!adapter.heroItems.some(row => row.seriesKey === "film"))
        library.scanning = false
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
        verify(adapter.hiddenItems === hidden)
    }
    function test_invalidCoverAndDelayedArtworkDoNotPublishTitlesPrematurely() {
        library.personalPathsChanged()
        library.movieCover = suite.invalidCover
        library.changed()
        tryVerify(() => !adapter.busy && adapter.books.length === 1)
        compare(adapter.movies.length, 0)
        compare(adapter.counts.movies, 0)
        compare(adapter.readyShelfTitleCount, 1)
        compare(adapter.search("film", "all", "").length, 0)
        verify(!adapter.heroItems.some(row => row.seriesKey === "film"))

        // A backend notification can carry a source before the image decoder accepts it.
        library.browseArtworkReady("film", suite.alternateCover)
        adapter.flushArtwork()
        compare(adapter.movies.length, 0)
        verify(adapter.shelfArtworkChecking)
        tryVerify(() => adapter.counts.movies === 1)
        compare(adapter.search("film", "all", "")[0].seriesKey, "film")
        compare(adapter.movies[0].cover, suite.alternateCover)
        compare(adapter.rowsForKind("movie"), adapter.movies)
        compare(adapter.readyShelfTitleCount, 2)
        compare(adapter.movies[0].items[0].path, "/fixture/film")
    }
    function test_diagnosticsJoinTitleGateWithDecoderAndDeduplicate() {
        compare(library.traceEvents.length, 0)
        library.traceEnabled = true
        library.personalPathsChanged()
        library.movieCover = suite.invalidCover
        library.changed()
        function titleEvents() {
            return library.traceEvents.filter(event => event.name === "ui.shelf.title_gate"
                && event.fields.groupKey === "film").map(event => event.fields)
        }
        tryVerify(() => titleEvents().some(fields => fields.outcome === "failed"))
        const failed = titleEvents().find(fields => fields.outcome === "failed")
        compare(failed.fileId, "film-file")
        compare(failed.title, "A film")
        compare(failed.shelf, "movies")
        verify(/^[a-f0-9]{32}$/.test(failed.sourceKey))
        verify(library.traceEvents.some(event => event.name === "ui.artwork.shelf_probe"
            && event.fields.sourceKey === failed.sourceKey && event.fields.result === "error"))
        const count = titleEvents().length
        adapter.publishReadyShelves()
        compare(titleEvents().length, count)

        library.browseArtworkReady("film", suite.alternateCover)
        tryVerify(() => titleEvents().some(fields => fields.outcome === "ready"))
        compare(adapter.movies.length, 1)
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
        compare(library.reads.roots,1); compare(library.reads.series,3)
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
