import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtTest
import "../../../qml" as App

// Declarative fixture only: no scanning, server requests, or writes to the user's library.
TestCase {
    id: suite
    name: "VaultLibraryPage"
    width: 1280; height: 700; visible: true
    when: windowShown
    property var page
    property var model
    readonly property url heroBackdrop: Qt.resolvedUrl("../vault_library_views/artwork/backdrop.png")
    readonly property url heroBookCover: Qt.resolvedUrl("../vault_library_views/artwork/portrait.png")
    readonly property url heroAudioCover: Qt.resolvedUrl("../vault_library_views/artwork/square.png")
    readonly property string shelfCover: String(Qt.resolvedUrl("../../comicreader_fixtures/page-150x300.png"))
    readonly property string secondShelfCover: String(Qt.resolvedUrl("../../comicreader_fixtures/page-200x300.png"))
    property var film: ({id:"film", title:"Dunkirk", kind:"movie", backdrop:heroBackdrop, copies:[],items:[], identified:true, year:2017, progressFraction:0.62, progressText:"40 min left", identity:{identityId:"imdb:tt5013056"}})
    property var book: ({id:"book", title:"Dune", kind:"book", cover:heroBookCover, copies:[],items:[], identified:true, path:"/fixture/dune.epub", year:1965})
    Component { id: adapterComponent; App.VaultLibraryAdapter { library: null; progressStore: null; homeServers: null } }
    Component {
        id: admissionLibraryComponent
        QtObject {
            property bool cardVisible: true
            property var folderSelection: ({})
            property var candidate: [{subtreePath:"/fixture/new",groupTitle:"New books",kind:"book",count:2}]
            property string candidateRoot: "/fixture/new"
            property var identityCeremonies: []
            property int offered: 0
            property int degraded: 0
            property int confirmed: 0
            property int dismissed: 0
            property var attached: []
            property var supplementalByShow: null
            function offerUnconfirmedRoots() { offered++ }
            function rescanDegradedRoots() { degraded++ }
            function confirmRoot(path, overrides) { confirmed++; cardVisible=false }
            function dismissCard() { dismissed++; cardVisible=false }
            function cancelFolderSelection() { folderSelection = ({}) }
            function attachExtrasToShow(from, to) { attached = [from, to]; return true }
            function extrasForShow(key) {
                return supplementalByShow
                    ? (supplementalByShow[key] || [])
                    : [{id:"supplement",title:"Featurette",path:"/fixture/extra.mkv",supplemental:true,away:false}]
            }
        }
    }
    Component {
        id: serverComponent
        QtObject {
            property bool busy: false
            property int profileGeneration: 4
            property var serverTabs: []
            function serverLibraries(id) { return [] }
        }
    }
    Component {
        id: pageComponent
        App.VaultLibraryPage {
            width: 1280; height: 700
            sidebarSettings: QtObject { property bool railExpanded: true }
        }
    }
    Window {
        id: layoutHost
        property bool androidHost: false
        property bool televisionMode: false
        readonly property bool narrowPortrait: androidHost && width < height
        property real dockInset: 0
        Item {
            id: fixtureDock
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: layoutHost.dockInset
            visible: layoutHost.androidHost
            z: 100
            MouseArea { anchors.fill: parent }
        }
    }
    Component {
        id: scanLibraryComponent
        QtObject {
            signal indexingFailed()
            signal indexingCancelled()
            property bool cardVisible: false
            property var candidate: [{ subtreePath: "/private/stories", groupTitle: "Stories", kind: "book", count: 2 }]
            property string candidateRoot: "/private/stories"
            property var titleScanProgress: ({})
            property var folderScan: ({})
            property bool confirmed: false
            property bool scanning: false
            property bool firstFolderIndexing: false
            property bool scanCanCancel: false
            property string scanPhase: "discovering"
            property int scanDone: 0
            property var scanCounts: ({})
            property var mangaReview: []
            property var confirmedManga: []
            property string scanningRoot: "/private/stories"
            property int stops: 0
            property int retries: 0
            property int duplicateCancels: 0
            function cancelDuplicateImport() { duplicateCancels++ }
            function folderScanTitle(key, withArtwork) {
                return key === "series" ? {title:"The Wire", count:13, linked:12, local:1,
                    show:true, kind:"video", theatreReady:true, cover:withArtwork ? suite.shelfCover : ""}
                    : {title:"Dunkirk", kind:"video", count:1, theatreReady:true}
            }
            function folderImportTitles() { return [] }
            function startIndexing(first) {
                firstFolderIndexing = first
                scanPhase = "discovering"
                scanDone = 0
                scanCanCancel = true
                scanning = true
            }
            function confirmRoot(path, overrides) {
                confirmed = true
                cardVisible = false
                startIndexing(true)
            }
            function confirmMangaReview(keys) {
                confirmedManga = keys
                mangaReview = []
            }
            function cancelScan() {
                ++stops
                finishIndexing()
                indexingCancelled()
            }
            function rescanRoot(path) {
                ++retries
                startIndexing(true)
            }
            function finishIndexing() {
                scanning = false
                scanCanCancel = false
                firstFolderIndexing = false
            }
        }
    }
    Component {
        id: projectionLibraryComponent
        QtObject {
            signal changed()
            signal browseArtworkReady(string rowKey, string coverUrl)
            property int revision: 1
            property bool scanning: false
            property string scanPhase: "processing"
            property bool cardVisible: false
            property var identityCeremonies: []
            property var reads: ({})
            property var extrasReads: ({count:0})
            property var counts: [0,1,2]
            property string firstCover: suite.shelfCover
            function count(name) { reads[name]=(reads[name] || 0)+1 }
            function rootsDetail() { count("roots"); return [{path:"/fixture",available:true,fileCount:3,itemCount:3}] }
            function series(kind) {
                count("series")
                return kind === "video" ? counts.map(function(n,i) {
                    return {key:"show-"+i,kind:"video",identityId:"imdb:tt"+(1000+i),identityTitle:"Show "+i,
                        identityType:"series",supplementalCount:n,coverUrl:i === 0 ? firstCover : suite.shelfCover}
                }) : []
            }
            function items(kind,key) { count("items"); return [{id:key+"-file",kind:kind,path:"/fixture/"+key}] }
            function hiddenSeries() { count("hidden"); return [] }
            function admissionById() { count("admission"); return {} }
            function seasonFactsForShow(key) { count("seasons"); return {} }
            function presentationDetail(key) { count("presentation"); return {} }
            function extrasForShow(key) {
                extrasReads.count++
                const n=counts[Number(key.split("-").pop())]
                return Array.from({length:n},function(_,i) { return {id:key+"-extra-"+i,title:"Featurette "+i,path:"/fixture/extra-"+i+".mkv",supplemental:true} })
            }
        }
    }
    Component {
        id: progressComponent
        QtObject {
            signal changed()
            function get(kind,id) { return null }
            function recent(kind,limit) { return [] }
            function watchedMark(id) { return 0 }
        }
    }
    SignalSpy { id: playback; signalName:"openMediaRequested" }
    SignalSpy { id: world; signalName:"viewWorldRequested" }
    SignalSpy { id: addFolder; signalName:"addFolderRequested" }
    SignalSpy { id: connect; signalName:"connectServerRequested" }
    SignalSpy { id: left; signalName:"backRequested" }
    Component {
        id: localVideoLibrary
        QtObject {
            property var movies: [{id:"movie",path:"/fixture/movie.mkv"},
                {id:"trailer",path:"/fixture/trailer.mkv",extra:true}]
            readonly property var episodes: [{id:"later",path:"/fixture/episode-3.mkv",season:1,episode:3},
                {id:"earlier",path:"/fixture/episode-2.mkv",season:1,episode:2},
                {id:"away",path:"/offline/episode-1.mkv",season:1,episode:1,away:true}]
            function series(kind) {
                return kind === "video" ? [{key:"movie",identityId:"imdb:tt1"},{key:"show",identityId:"imdb:tt2"}] : []
            }
            function items(kind, key) { return key === "movie" ? movies : episodes }
            function browseDetail(key) { return {copies: movies.filter(file => !file.extra)} }
            function seasonFactsForShow(key) { return {seasons: [{key:"season",episodes:episodes}]} }
            function admissionById() {
                const result = {}
                for (const file of movies.concat(episodes)) result[file.id] = "Admitted"
                return result
            }
        }
    }
    function init() {
        model = createTemporaryObject(adapterComponent, suite)
        model.movies = [film]
        model.shows = [{id:"show",title:"The Wire",kind:"show",copies:[],items:[], identified:true}]
        model.books = [book]
        model.allItems = model.movies.concat(model.shows, model.books)
        model.heroItems = [film]; model.continueItems = [film]
        model.roots = [{name:"Stories",path:"/fixture/media",subtitle:"4 titles · 12 files",state:"Watching",available:true}]
        model.servers = [{id:"offline",name:"Family Jellyfin",provider:"jellyfin",count:1,offline:true}]
        model.serverRows = {offline:[{id:"remote",title:"Arrival",kind:"movie",serverId:"offline",copies:[],items:[],offline:true}]}
        model.unmatchedItems = [{key:"unmatched",seriesKey:"unmatched",path:"/fixture/unknown-video.mkv",title:"Unidentified video",kind:"movie",nativeKind:"video",subtitle:"1 video"}]
        model.hiddenItems = [{key:"hidden",items:[],copies:[],title:"Hidden story",kind:"book",path:"/fixture/hidden.epub"}]
        page = createTemporaryObject(pageComponent, suite, {adapter:model})
        verify(page !== null)
        playback.target = page; world.target = page; connect.target = page; addFolder.target = page
        wait(260)
    }
    function cleanup() {
        playback.clear(); world.clear(); connect.clear(); addFolder.clear()
        page.destroy()
        layoutHost.hide()
        wait(0)
    }
    function content() { return findChild(page,"vaultLibraryContent").item }
    function test_page_chrome_data() {
        return [
            { tag: "phone_320", width: 320, height: 570, phone: true },
            { tag: "phone_360", width: 360, height: 740, phone: true },
            { tag: "phone_428", width: 428, height: 956, phone: true },
            { tag: "desktop", width: 1280, height: 700, phone: false }
        ]
    }

    function test_page_chrome(data) {
        page.destroy()
        wait(0)
        layoutHost.width = data.width
        layoutHost.height = data.height
        layoutHost.androidHost = data.phone
        layoutHost.dockInset = 80
        model.heroItems = []
        model.continueItems = []
        model.movies = []
        model.shows = []
        model.books = []
        model.manga = Array.from({length: 36}, (_, index) => ({
            id: "manga-" + index, kind: "manga", title: "Fixture story " + index,
            copies: [], items: []
        }))
        model.allItems = model.manga

        page = createTemporaryObject(pageComponent, layoutHost.contentItem, {
            adapter: model, width: data.width, height: data.height, desktopDockInset: layoutHost.dockInset
        })
        verify(page)
        layoutHost.show()
        layoutHost.requestActivate()

        const header = findChild(page, "vaultHeader")
        const loader = findChild(page, "vaultLibraryContent")
        const rail = findChild(content(), "vaultShelfRail_manga")
        verify(rail)
        const shelf = rail.parent
        const title = shelf.children.find(item => item.visible && item.text === "Manga")
        const seeAll = Array.from(shelf.children, face =>
            Array.from(face.children).find(action => action.accessibleName === "See all Manga")
        ).find(action => action)
        verify(title)
        verify(seeAll)
        compare(loader.y, data.phone ? header.y + header.height : 84)
        compare(loader.y + loader.height, page.height, "Home already provides scroll clearance")
        verify(title.mapToItem(page, 0, 0).y >= header.y + header.height)
        verify(seeAll.mapToItem(page, 0, 0).y >= header.y + header.height)
        if (data.phone) {
            const touch = touchEvent(seeAll)
            touch.press(0, seeAll, seeAll.width / 2, seeAll.height / 2).commit()
            touch.release(0, seeAll, seeAll.width / 2, seeAll.height / 2).commit()
        } else {
            mouseClick(seeAll)
        }
        tryCompare(page, "currentView", "manga")
        verify(findChild(content(), "vaultKindGrid"))

        const search = findChild(header, "vaultBrowseSearchInput")
        search.forceActiveFocus()
        search.text = "Fixture"
        tryVerify(() => !!findChild(content(), "vaultKindGrid"))
        tryCompare(content(), "title", "Search")
        tryVerify(() => search.activeFocus)
        verify(content().mapToItem(page, 0, 0).y >= header.y + header.height)
        const grid = findChild(content(), "vaultKindGrid")
        tryCompare(grid, "count", model.manga.length)
        grid.positionViewAtEnd()
        tryVerify(() => grid.atYEnd && grid.contentY > grid.originY)
        tryVerify(() => !!grid.itemAtIndex(grid.count - 1))
        const last = grid.itemAtIndex(grid.count - 1)
        const contentBottom = data.phone ? fixtureDock.y : page.height
        compare(loader.y + loader.height, contentBottom)
        verify(last.mapToItem(page, 0, last.height).y <= contentBottom)

        const sources = findChild(page, "vaultStorageSheet")
        const sidebar = findChild(page, "vaultLibrarySidebar")
        const sourceButton = findChild(page, "vaultsourcesTile")
        sourceButton.forceActiveFocus()
        mouseClick(sourceButton)
        tryCompare(sources, "open", true)
        const panel = findChild(sources, "vaultSourcesPanel")
        const patterns = findChild(sources, "vaultEditIgnorePatterns")
        tryCompare(panel, "x", page.width - panel.width - 24)
        compare(panel.y + panel.height, data.phone ? fixtureDock.y - 8 : page.height - 24)
        verify(patterns.mapToItem(page, 0, patterns.height).y <= panel.y + panel.height)
        mouseClick(patterns)
        tryCompare(sources, "editingIgnore", true)
        sources.close()
        tryVerify(() => patterns.activeFocus)
        sources.close()
        tryVerify(() => sidebar.activeFocus)
    }
    function test_heroPrimaryStartsLocalAudioAndBookWhileDetailsOpenCatalogue() {
        const audio = {id:"audio",kind:"audio",nativeKind:"audio",audiobook:true,title:"A recording",
            items:[{id:"track-1",path:"/fixture/track-1.mp3"}],cover:heroAudioCover}
        const ebook = {id:"ebook",kind:"book",nativeKind:"book",title:"A book",
            items:[{id:"book-1",path:"/fixture/book-1.epub"}], cover:heroBookCover}
        model.heroItems = [audio]
        const hero = findChild(content(), "vaultHomeBillboard")
        tryVerify(() => hero.row.id === "audio" && !!findChild(hero, "featuredPrimaryAction_0"))
        wait(100)
        mouseClick(findChild(hero, "featuredPrimaryAction_0"))
        compare(world.count, 1)
        compare(world.signalArguments[0][0].fileId, "track-1")
        verify(world.signalArguments[0][0].listen)
        world.clear()
        mouseClick(findChild(hero, "featuredSecondaryAction_0"))
        compare(world.count, 1)
        verify(!world.signalArguments[0][0].listen)
        world.clear()
        model.heroItems = [ebook]
        tryVerify(() => hero.row.id === "ebook" && !!findChild(hero, "featuredPrimaryAction_0"))
        wait(100)
        mouseClick(findChild(hero, "featuredPrimaryAction_0"))
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/book-1.epub")
        compare(world.count, 0)
        mouseClick(findChild(hero, "featuredSecondaryAction_0"))
        compare(world.count, 1)
        compare(world.signalArguments[0][0].fileId, "book-1")
    }
    function test_heroVideoWatchPrefersLocalAndLeavesAmbiguousCopyChoiceInTheatre() {
        const library = createTemporaryObject(localVideoLibrary, suite)
        model.library = library
        model.admission = library.admissionById()
        const movie = {kind:"movie",nativeKind:"video",title:"A movie",identity:{world:"Theatre",identityId:"imdb:tt1"}}
        page.playRow(movie)
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/movie.mkv")
        compare(world.count, 0)
        playback.clear()
        library.movies = library.movies.concat([{id:"second-copy",path:"/fixture/other.mkv"}])
        page.playRow(movie)
        compare(playback.count, 0)
        compare(world.count, 1)
        compare(world.signalArguments[0][0].resumeSources.id, "tt1")
        world.clear()
        const show = {kind:"show",nativeKind:"video",title:"A show",identity:{world:"Theatre",identityId:"imdb:tt2"},
            copies:[{key:"show"}],items:library.episodes}
        page.playRow(show)
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/episode-2.mkv")
        playback.clear()
        page.playRow(Object.assign({}, show, {progressFraction:0.4,resumePath:"/fixture/episode-3.mkv"}))
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/episode-3.mkv")
    }
    function test_multiFormatBookOpensBiblioWithoutAFilePopup() {
        const ebook = {
            id: "book", kind: "book", nativeKind: "book", title: "A Clash of Kings", identified: true, cover:heroBookCover,
            identity: {identityId: "biblio:work"},
            items: [
                {id: "epub", path: "/fixture/Clash.epub"},
                {id: "mobi", path: "/fixture/Clash.mobi"},
                {id: "pdf", path: "/fixture/Clash.pdf"}
            ]
        }
        model.heroItems = [ebook]
        const hero = findChild(content(), "vaultHomeBillboard")
        tryVerify(() => hero.row.id === "book" && !!findChild(hero, "featuredPrimaryAction_0"))
        wait(100)
        mouseClick(findChild(hero, "featuredPrimaryAction_0"))
        verify(!findChild(page, "vaultExtrasDialog").opened)
        compare(playback.count, 0)
        compare(world.count, 1)
        const destination = world.signalArguments[0][0]
        compare(destination.world, "Biblio")
        compare(destination.identityId, "biblio:work")
        compare(destination.fileIds, ["epub", "mobi", "pdf"])
        mouseClick(findChild(hero, "featuredSecondaryAction_0"))
        compare(world.count, 2)
        verify(!findChild(page, "vaultExtrasDialog").opened)
    }
    function test_unmatchedVideoPlaysFromItsList() {
        page.showView("match", "")
        tryVerify(() => !!findChild(content(), "vaultPlayUnmatched"))
        const play = findChild(content(), "vaultPlayUnmatched")
        tryVerify(() => play.visible && play.width > 0)
        mouseClick(play)
        tryCompare(playback, "count", 1)
        compare(playback.signalArguments[0][0], "/fixture/unknown-video.mkv")
        compare(page.currentView, "match")
    }
    function test_unmatchedVideoWithMultipleFilesOpensMatchingView() {
        const row = Object.assign({}, model.unmatchedItems[0], {
            items: [{path: "/fixture/one.mkv"}, {path: "/fixture/two.mkv"}]
        })
        page.openRow(row)
        verify(!findChild(page, "vaultExtrasDialog").opened)
        compare(playback.count, 0)
        compare(world.count, 0)
        compare(page.currentView, "match")
    }
    function countMatchButtons(item) {
        if (item.objectName === "vaultMatchTitle") return 1
        return (item.children || []).reduce((count, child) => count + countMatchButtons(child), 0)
    }
    function test_largeUnmatchedListKeepsOnlyNearbyRows() {
        model.unmatchedItems = Array.from({length: 158}, (_, index) => ({
            seriesKey: "fixture-" + index, path: "/fixture/title-" + index + ".mkv",
            nativeKind: "video"
        }))
        page.showView("match", "")
        tryVerify(() => !!findChild(content(), "vaultMatchTitle"))
        tryVerify(() => countMatchButtons(content()) < 30)

        const firstButton = findChild(content(), "vaultMatchTitle")
        const rows = model.unmatchedItems.slice()
        rows[100] = Object.assign({}, rows[100], {cover: "file:///fixture/new-cover.jpg"})
        model.unmatchedItems = rows
        wait(0)
        compare(findChild(content(), "vaultMatchTitle"), firstButton)

        content().positionViewAtEnd()
        tryVerify(() => content().itemAtIndex(157) !== null)
        const lastButton = findChild(content().itemAtIndex(157), "vaultMatchTitle")
        verify(lastButton.visible)
        mouseClick(lastButton)
        tryCompare(findChild(page, "vaultIdentifyDialog"), "groupKey", "fixture-157")
    }
    function test_mangaReviewWaitsForImportAndSubmitsSelectedSeries() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.startIndexing(true)
        library.mangaReview = [{key:"unknown",title:"Unknown series",folder:"/fixture",example:"Unknown 1.cbz",count:2}]
        const review = findChild(page, "vaultMangaImportReview")
        verify(!review.opened)
        library.finishIndexing()
        tryCompare(review, "opened", true)
        const choice = findChild(review.contentItem, "vaultMangaReviewSeries")
        verify(choice !== null)
        const confirm = findChild(review.contentItem, "vaultConfirmMangaReview")
        verify(!confirm.enabled)
        mouseClick(choice)
        verify(confirm.enabled)
        mouseClick(confirm)
        compare(library.confirmedManga, [])
        tryCompare(review, "opened", false)
        const matching = findChild(page, "vaultIdentifyDialog")
        tryCompare(matching, "opened", true)
        compare(matching.groupKey, "unknown")
        compare(matching.kind, "manga")
    }

    function test_matchedMangaOpensTankobanWithItsVaultGroup() {
        page.openRow({
            seriesKey: "vault-dragon-ball", title: "Dragon Ball", nativeKind: "comic",
            identity: { identityId: "mal:42", title: "Dragon Ball", source: "MAL" }
        })
        compare(world.count, 1)
        const request = world.signalArguments[0][0]
        compare(request.world, "Tankoban")
        compare(request.identityId, "mal:42")
        compare(request.vaultMangaGroupKey, "vault-dragon-ball")
    }

    function test_vaultMangaCannotOpenUntilItsIndexingCompletes() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.startIndexing(true)
        const local = {seriesKey:"vault-bleach", title:"Bleach", nativeKind:"comic", items:[]}
        const matched = Object.assign({}, local, {identity:{identityId:"mal:12", title:"Bleach"},
                                                 resumePath:"/fixture/bleach/ch1"})
        model.manga = [local]
        library.titleScanProgress = {"vault-bleach":{done:1}}
        page.showView("manga", "")
        page.openRow(local)
        compare(page.currentView, "manga")
        verify(page.notice.includes("still indexing"))
        compare(world.count, 0)

        model.manga = [matched]
        library.titleScanProgress = {"vault-bleach":{matching:true}}
        page.openRow(matched)
        page.playRow(matched)
        page.resumeRow(matched)
        compare(world.count, 0)
        compare(playback.count, 0)

        const ready = Object.assign({}, matched, {seriesKey:"vault-other"})
        page.openRow(ready)
        compare(world.count, 1)

        library.titleScanProgress = {"vault-other":{done:1}}
        model.projectionBuild = ({})
        page.openRow(Object.assign({}, local, {seriesKey:"local-only"}))
        compare(page.currentView, "mangaChapters")
        model.projectionBuild = null
        page.openRow(matched)
        compare(world.count, 2)
        compare(world.signalArguments[1][0].vaultMangaGroupKey, "vault-bleach")
    }

    function test_vaultMusicKeepsLocalTracksWhenCatalogueFails() {
        const library = createTemporaryObject(musicLibraryComponent, suite)
        const source = createTemporaryObject(musicSourceComponent, suite)
        model.library = library
        tryVerify(() => !model.localShelvesUpdating)
        const album = {id: "audio::fixture", seriesKey: "audio::fixture", title: "Fixture album",
            author: "Fixture artist", kind: "audio", nativeKind: "audio", items: [
                {id: "one", displayTitle: "First track", path: "/fixture/first.flac"},
                {id: "two", displayTitle: "Second track", path: "/fixture/second.flac"}
            ]}
        model.audio = [album]
        page.musicCatalogueSource = source
        page.showView("audio", "")
        page.openRow(album)
        compare(source.serial, 1)
        compare(page.currentView, "musicTracks")
        compare(content().rows.length, 2)
        source.completed("vault-music", source.serial, {}, "Catalogue unavailable")
        compare(world.count, 0)
        content().activated(content().rows[1])
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/second.flac")
        page.handleBack()
        compare(page.currentView, "audio")

        // One trustworthy position cannot identify an otherwise uncertain edition.
        library.tracks = library.tracks.slice(0, 1)
        page.openRow(album)
        compare(source.serial, 1)
        content().activated(content().rows[0])
        compare(playback.signalArguments[1][0], "/fixture/first.flac")
    }
    Component {
        id: musicLibraryComponent
        QtObject {
            property var tracks: [
                {id: "one", title: "First track", disc: 1, number: 1, seconds: 30},
                {id: "two", title: "Second track", disc: 1, number: 2, seconds: 40}
            ]
            function musicAlbumEvidence(groupKey) { return tracks }
        }
    }
    Component {
        id: musicSourceComponent
        QtObject {
            property int serial: 0
            signal completed(string lane, int id, var data, string error)
            signal profileLeaving()
            function request(lane, operation, value, options) { return ++serial }
            function cancel(lane) {}
        }
    }

    function test_mangaChaptersKeepLocalPathsAndNumbers() {
        const series = {
            id: "chapter-series", seriesKey: "chapter-series", nativeKind: "comic", kind: "comic",
            title: "Local Manga",
            items: [
                {id: "first", path: "/fixture/first.cbz", chapterNumber: "2"},
                {id: "next", path: "/fixture/next.cbz", chapterNumber: "9.5"},
                {id: "collection", path: "/fixture/collection.cbz", chapterNumber: "10", chapterEnd: "12"}
            ]
        }
        model.manga = [series]
        page.showView("manga", "")
        compare(content().rows.length, 1)
        page.openRow(series)
        tryCompare(page, "currentView", "mangaChapters")
        compare(content().rows[0].title, "Chapter 2")
        compare(content().rows[1].title, "Chapter 9.5")
        compare(content().rows[1].path, "/fixture/next.cbz")
        compare(content().rows[2].title, "Chapters 10–12")
        content().activated(content().rows[1])
        compare(playback.count, 1)
        compare(playback.signalArguments[0][0], "/fixture/next.cbz")
        page.handleBack()
        compare(page.currentView, "manga")
    }

    function test_navigationAllViewsAndEscape() {
        compare(page.currentView,"home")
        compare(content().heroRows[0].title,"Dunkirk")
        const views = ["home","movies","shows","books","match"]
        for (let i = 0; i < views.length; ++i) {
            const destination=findChild(page,"vaultNav_"+views[i])
            verify(destination.visible)
            mouseClick(destination)
            compare(page.currentView,views[i])
            if (i > 0 && i < 4) { compare(content().rows.length,1); verify(content().rows[0].identified) }
            page.forceActiveFocus(); keyClick(Qt.Key_Escape)
            compare(page.currentView,"home")
        }
        mouseClick(findChild(page,"vaulthiddenTile"))
        compare(page.currentView,"hidden")
        page.forceActiveFocus(); keyClick(Qt.Key_Escape); compare(page.currentView,"home")
    }
    function test_sourcesRepeatedOpenEscapeAndScrim() {
        const tile = findChild(page,"vaultsourcesTile")
        const sheet = findChild(page,"vaultStorageSheet")
        for (let i=0;i<2;++i) {
            mouseClick(tile); compare(page.sourcesOpen,true); wait(260)
            const panel = findChild(page,"vaultSourcesPanel")
            verify(panel.x >= 0 && panel.x+panel.width <= page.width)
            verify(panel.y+panel.height <= page.height)
            tryVerify(() => Math.abs(panel.x + panel.width + 24 - page.width) < 0.5)
            compare(findChild(page,"vaultSourcesFolderList").count,1)
            keyClick(Qt.Key_Escape); compare(page.sourcesOpen,false); wait(260)
        }
        mouseClick(tile); wait(260); mouseClick(sheet,300,300)
        compare(page.sourcesOpen,false)
    }
    function test_offlineServerAndOpenDestinations() {
        page.showView("server","offline"); wait(260)
        compare(content().server.offline,true)
        compare(content().rows[0].title,"Arrival")
        page.openRow(content().rows[0]); verify(page.notice.indexOf("Reconnect") >= 0)
        compare(world.count,0)
        page.openRow(book); compare(playback.count,1); compare(playback.signalArguments[0][0],"/fixture/dune.epub")
        page.openRow(Object.assign({}, film, {nativeKind: "video"})); compare(world.count,1)
        content().reconnectRequested(); compare(page.providerConnectionOpen,true)
        compare(page.connectionProvider,"jellyfin")
        page.handleBack(); compare(page.providerConnectionOpen,false)
    }
    function clearLibrary() {
        model.movies=[]; model.shows=[]; model.books=[]; model.allItems=[]
        model.roots=[]; model.servers=[]; model.unmatchedItems=[]; model.heroItems=[]; model.continueItems=[]; model.hiddenItems=[]
    }
    function test_emptyAndSourceBounds() {
        clearLibrary()
        tryCompare(page,"vaultState","empty")
        const sidebar=findChild(page,"vaultLibrarySidebar")
        const pane=findChild(page,"vaultLibraryContent")
        compare(sidebar.y,68); compare(sidebar.y+sidebar.height,696)
        verify(sidebar.x+sidebar.width < pane.x)
        verify(pane.x+pane.width <= 1240)
        verify(Math.abs(pane.y+pane.height-page.height)<0.1)
        verify(content().heroRows === undefined)
    }
    function test_folderPickerUsesContentPaneAndBackRestoresTheShelf() {
        const library = createTemporaryObject(admissionLibraryComponent, suite, { cardVisible: false })
        model.library = library
        model.books = [book]
        page.showView("books", "")
        const loader = findChild(page, "vaultLibraryContent")
        const previous = loader.item
        const sidebar = findChild(page, "vaultLibrarySidebar")
        library.folderSelection = {root:"d:/collection", directory:"d:/collection", canSave:true,
                                   location:{volume:"Backup Drive (D:)",segments:["Collection"]}, entries:[]}
        tryVerify(() => !!findChild(page, "vaultFolderSelection"))
        const picker = findChild(page, "vaultFolderSelection")
        verify(picker.visible)
        verify(sidebar.visible)
        verify(!sidebar.enabled)
        compare(picker.mapToItem(page, 0, 0).x, loader.x)
        verify(!loader.visible)
        mouseClick(findChild(page, "vaultHeaderBack"))
        tryCompare(loader, "visible", true)
        verify(sidebar.enabled)
        compare(loader.item, previous)
        compare(page.currentView, "books")
    }
    function test_firstConfirmedScanUsesHomeAndFollowsNavigation() {
        clearLibrary()
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.cardVisible = true
        findChild(page, "vaultCard").shelveRequested({})
        compare(library.confirmed, true)
        tryCompare(content(), "objectName", "vaultHomeView")
        verify(!findChild(page, "vaultScanStrip"))
        mouseClick(findChild(page, "vaultNav_books"))
        compare(page.currentView, "books")
        mouseClick(findChild(page, "vaultNav_home"))
        const home = content()
        model.books = [book]
        model.allItems = [book]
        compare(content(), home)
        compare(home.kindRows.book[0], book)
        library.finishIndexing()
        compare(page.vaultState, "populated")
        compare(content(), home)
    }
    function test_foregroundScanReplacesVaultAndSurvivesLeaving() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        model.roots = [{name:"TV", path:library.scanningRoot, displayPath:"D:/TV", volume:"Seagate"}]
        left.target = page
        left.clear()
        library.startIndexing(true)
        library.folderScan = {root:library.scanningRoot}
        tryVerify(() => findChild(page, "vaultScanOpening")?.visible)
        compare(findChild(page, "vaultScanOpening").text, "Indexing your library")
        verify(!findChild(page, "vaultHeader").visible)
        verify(!findChild(page, "vaultsourcesTile").visible)

        library.scanPhase = "processing"
        library.titleScanProgress = {"series": {done:5, total:13, seconds:3}}
        library.folderScan = {root:library.scanningRoot, title:{key:"series", file:"Ep.05.mkv"}}
        tryCompare(findChild(page, "vaultScanTitle"), "text", "The Wire")
        verify(!findChild(page, "vaultScanFile"))
        compare(findChild(page, "vaultScanPhase").text,
                "Indexing files · 5 of 13 files · 38% · About 3 seconds left for this title")
        mouseClick(findChild(page, "vaultLeaveScan"))
        compare(left.count, 1)
        left.target = null
        page.destroy()
        wait(0)
        compare(library.duplicateCancels, 0)
        verify(library.scanning)

        library.folderScan = {root:library.scanningRoot, recentKey:"series", title:{key:"film", file:"Dunkirk.mkv"}}
        page = createTemporaryObject(pageComponent, suite, {adapter:model})
        tryCompare(findChild(page, "vaultScanTitle"), "text", "Dunkirk")
        compare(findChild(page, "vaultScanRecentlyIndexed").text, "Just indexed · The Wire")
        verify(!findChild(page, "vaultHeader").visible)
        library.finishIndexing()
        verify(!findChild(page, "vaultHeader").visible)
        library.folderScan = {}
        tryCompare(findChild(page, "vaultHeader"), "visible", true)
        compare(page.currentView, "import")
    }
    function test_scanTitleStaysPutWhenCopyChangesHeight() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.startIndexing(true)
        const scan = {root: library.scanningRoot, showPhase: "files", fileTotal: 13,
                      fileDone: 5, title: {key: "film", title: "Dunkirk"}}
        library.folderScan = scan
        tryVerify(() => findChild(page, "vaultScanTitle")?.visible)
        const title = findChild(page, "vaultScanTitle")
        const phase = findChild(page, "vaultScanPhase")
        const progress = findChild(page, "vaultScanTitleProgress")
        const position = item => item.mapToItem(page, 0, 0).y
        tryCompare(title, "lineCount", 1)
        wait(0)
        const titleTop = position(title)
        const phaseTop = position(phase)
        const progressTop = position(progress)

        const longTitle = "Justice League: Crisis on Two Earths"
        library.folderScan = Object.assign({}, scan, {
            title: {key: "film", title: longTitle},
            recentKey: "series", fileDone: 0, fileTotal: 0
        })
        tryCompare(title, "text", longTitle)
        tryCompare(title, "lineCount", 2)
        compare(findChild(page, "vaultScanRecentlyIndexed").text, "Just indexed · The Wire")
        wait(0)
        compare(position(title), titleTop)
        compare(position(phase), phaseTop)
        compare(position(progress), progressTop)
    }

    function test_scanPacesScenesIndependentlyOfFilesAndFinishesImmediately() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.startIndexing(true)
        const scene = (key, title) => ({root: library.scanningRoot, showPhase: "files",
            title: {key: key, title: title}, showCover: suite.shelfCover, fileTotal: 2, fileDone: 1})
        library.folderScan = scene("first", "First")
        tryVerify(() => findChild(page, "vaultScanTitle")?.text === "First")
        const title = findChild(page, "vaultScanTitle")
        const summary = findChild(page, "vaultScanRecentlyIndexed")
        const progress = findChild(page, "vaultScanTitleProgress")
        for (let i = 0; i < 20; ++i) {
            library.folderScan = scene("key" + i, "Next " + i)
            library.scanCounts = {processed: i + 1, discovered: 200, complete: true}
            wait(20)
            compare(title.text, "First")
        }
        tryCompare(progress, "value", 20)
        compare(progress.to, 200)
        verify(summary.text.indexOf("20 of 200") >= 0)
        verify(findChild(page, "vaultScanPhase").text.indexOf("complete") < 0)
        wait(1800)
        compare(title.text, "First")
        tryCompare(title, "text", "Next 19", 5500)
        tryCompare(findChild(page, "vaultScanPresentation"), "blend", 1)
        library.folderScan = scene("last", "Last")
        compare(title.text, "Next 19")
        library.finishIndexing()
        library.folderScan = {}
        tryCompare(findChild(page, "vaultHeader"), "visible", true, 1500)
        tryVerify(() => !findChild(page, "vaultScanPresentation"), 1500)
    }

    function test_foregroundShowKeepsItsPosterThroughCatalogueLookup() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        library.startIndexing(true)
        const activity = {key:"series", title:"The Wire"}
        const fixture = {root:library.scanningRoot, title:activity, file:"Ep.05.mkv",
                         showCover:suite.shelfCover, showBackdrop:suite.shelfCover}
        library.folderScan = Object.assign({}, fixture, {showPhase:"identify"})
        tryVerify(() => findChild(page, "vaultScanOpening")?.visible)
        const poster = findChild(page, "vaultScanArtwork")
        const backdrop = findChild(page, "vaultScanBackdrop")
        compare(poster.source.toString(), "")
        compare(backdrop.source.toString(), "")

        library.folderScan = Object.assign({}, fixture, {showPhase:"poster", showCover:""})
        tryCompare(backdrop, "opacity", 1)

        library.folderScan = Object.assign({}, fixture, {showPhase:"poster"})
        tryCompare(poster, "status", Image.Ready)
        tryCompare(poster, "opacity", 1)
        tryCompare(backdrop, "opacity", 0)
        compare(findChild(page, "vaultScanTitle").text, "The Wire")
        compare(findChild(page, "vaultScanPhase").text, "Show identified")
        verify(poster.paintedHeight > page.height * 0.50)

        library.folderScan = Object.assign({}, fixture, {showPhase:"catalogue"})
        tryCompare(backdrop, "status", Image.Ready)
        tryCompare(backdrop, "opacity", 0)
        tryCompare(poster, "opacity", 1)
        compare(findChild(page, "vaultScanPhase").text, "Loading the Theatre catalogue")
        verify(!findChild(page, "vaultScanFile"))

        library.folderScan = Object.assign({}, fixture, {showPhase:"files", fileDone:3, fileTotal:13,
                                                         showBackdrop:"file:///missing/backdrop.jpg"})
        tryCompare(backdrop, "status", Image.Error)
        tryCompare(poster, "opacity", 1)
        compare(findChild(page, "vaultScanPhase").text, "Checking local episodes · 3 of 13 files · 23%")
    }
    function test_scanCancellationAndFailedRetry() {
        clearLibrary()
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        model.roots = [{ path: "/private/stories", available: true }]
        library.startIndexing(true)
        mouseClick(findChild(page, "vaultrescanTile"))
        compare(library.stops, 1)
        verify(page.notice.indexOf("Scan stopped") >= 0)
        verify(!findChild(page, "vaultScanStripProgress"))
        mouseClick(findChild(page, "vaultrescanTile"))
        compare(library.retries, 1)
        tryCompare(content(), "objectName", "vaultHomeView")
        library.finishIndexing()
        library.indexingFailed()
        verify(page.notice.indexOf("Select Rescan in Sources") >= 0)
        verify(!findChild(page, "vaultScanStripProgress"))
        verify(!findChild(page, "vaultScanStrip"))
    }
    function test_scanBatchesKeepHomeShelfAndHeroSelection() {
        clearLibrary()
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        model.roots = [{ path: "/private/stories", available: true }]
        library.startIndexing(true)
        const firstBooks = Array.from({length: 12}, (_, i) =>
            Object.assign({}, book, {id: "book-" + i, seriesKey: "book-" + i, title: "Book " + i}))
        model.books = firstBooks
        model.allItems = firstBooks
        model.heroItems = firstBooks.slice(0, 3)
        const home = content()
        const hero = findChild(home, "vaultHomeBillboard")
        const shelf = findChild(home, "vaultShelfRail_book")
        tryCompare(shelf, "count", 12)
        tryVerify(() => hero.rows.length === 3)
        hero.currentIndex = 1
        tryCompare(hero, "currentIndex", 1)
        shelf.currentIndex = 5
        shelf.positionViewAtIndex(4, ListView.Beginning)
        home.contentY = 140
        wait(0)
        const contentX = shelf.contentX
        const contentY = home.contentY
        const selection = shelf.currentItem
        const movie = Object.assign({}, film, {id: "film-new", seriesKey: "film-new"})
        model.movies = [movie]
        model.books = firstBooks.map(row => Object.assign({}, row, {subtitle: "Updated"})).concat(
            [Object.assign({}, book, {id: "book-new", seriesKey: "book-new"})])
        model.allItems = model.books.concat(model.movies)
        model.heroItems = model.books.slice(0, 3).concat([movie])
        tryCompare(shelf, "count", 13)
        tryVerify(() => hero.rows.length === 4)
        compare(content(), home)
        compare(hero.currentIndex, 1)
        compare(hero.row.id, "book-1")
        compare(hero.row.subtitle, "Updated")
        compare(shelf.currentIndex, 5)
        compare(shelf.currentItem, selection)
        compare(shelf.contentX, contentX)
        compare(home.contentY, contentY)
        library.finishIndexing()
        compare(content(), home)
        compare(home.contentY, contentY)
    }
    function test_scanPublishesBeforeLargeProjectionFinishes() {
        clearLibrary()
        const library = createTemporaryObject(projectionLibraryComponent, suite, {
            counts: []
        })
        model.library = library
        library.scanning = true
        library.counts = Array.from({length: 120}, () => 0)
        model.refreshLocal()
        verify(model.indexing)
        verify(model.localShelvesUpdating)
        tryVerify(() => model.shows.length > 0)
        verify(model.localShelvesUpdating)
        verify(model.shows.length < 120)
        compare(content().kindRows.show.length, model.shows.length)
        tryCompare(model, "localShelvesUpdating", false)
        compare(model.shows.length, 120)
    }
    function test_scanPublishesNewTitlesAndArtworkAcrossRevisionBursts() {
        clearLibrary()
        const library = createTemporaryObject(projectionLibraryComponent, suite, { counts: [] })
        model.library = library
        library.scanning = true
        library.counts = Array.from({length: 240}, () => 0)
        model.refreshLocal()
        tryVerify(() => model.shows.length > 0)
        const initialCount = model.shows.length
        library.firstCover = suite.secondShelfCover
        for (let number = 0; number < 4; ++number) {
            library.revision++
            library.changed()
            model.refreshLocal()
        }
        tryVerify(() => model.shows.length > initialCount)
        verify(model.localShelvesUpdating)
        verify(model.shows.length < 240)
        tryVerify(() => model.shows[0].cover === library.firstCover)
        compare(model.shows[0].seriesKey, "show-0")
        tryCompare(model, "localShelvesUpdating", false)
        compare(model.shows.length, 240)
    }
    function test_scanGeometryStaysStable_data() {
        return [
            { tag: "first-scan", first: true, width: 1280 },
            { tag: "populated-scan", first: false, width: 1280 },
            { tag: "first-scan-narrow", first: true, width: 580 },
            { tag: "populated-scan-narrow", first: false, width: 580 }
        ]
    }
    function test_scanGeometryStaysStable(data) {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        page.width = data.width
        model.books = [book]
        model.allItems = [book]
        const loader = findChild(page, "vaultLibraryContent")
        const initialHeight = loader.height
        library.startIndexing(data.first)
        const stop = findChild(page, "vaultrescanTile")
        verify(stop.enabled)
        compare(stop.actionTitle, "Stop scan")
        library.scanCanCancel = false
        verify(!stop.enabled)
        compare(loader.height, initialHeight)
        library.scanCanCancel = true
        stop.forceActiveFocus()
        keyClick(Qt.Key_Space)
        compare(library.stops, 1)
        compare(loader.height, initialHeight)
    }
    function test_rescanWithNoShelvesUsesHomeUntilProjectionFinishes() {
        clearLibrary()
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        model.roots = [{ path: "/private/stories", available: true }]
        library.startIndexing(false)
        tryCompare(content(), "objectName", "vaultHomeView")
        const home = content()
        const loader = findChild(page, "vaultLibraryContent")
        const height = loader.height
        model.projectionBuild = ({})
        library.finishIndexing()
        compare(content(), home)
        compare(page.libraryStatus, "Loading Vault library…")
        model.books = [book]
        model.allItems = [book]
        model.projectionBuild = null
        compare(content().kindRows.book[0], book)
        compare(loader.height, height)
    }
    function test_backRestoresPreviousViewSearchScrollAndSelection() {
        model.books = Array.from({length: 84}, (_, index) => Object.assign({}, book, {
            id: "book-" + index, title: "Dune " + String(index).padStart(2, "0")
        }))
        model.allItems = model.movies.concat(model.books)
        page.showView("books", "")
        const grid = findChild(content(), "vaultKindGrid")
        tryCompare(grid, "count", 84)
        wait(0)
        grid.currentIndex = 42
        grid.positionViewAtIndex(42, GridView.Center)
        const offset = grid.contentY - grid.originY
        verify(offset > 0)
        findChild(page, "vaultBrowseSearchInput").text = "Dune 42"
        tryCompare(findChild(content(), "vaultKindGrid"), "count", 1)
        page.showView("movies", "")
        compare(page.currentView, "movies")
        page.handleBack()
        compare(page.currentView, "books")
        compare(findChild(page, "vaultBrowseSearchInput").text, "Dune 42")
        page.handleBack()
        const returned = findChild(content(), "vaultKindGrid")
        tryCompare(returned, "currentIndex", 42)
        compare(returned.contentY - returned.originY, offset)
        page.handleBack()
        compare(page.currentView, "home")
    }
    function test_matchedTheatreCardsOpenDirectly() {
        const movie = Object.assign({}, film, {
            title: "2001: A Space Odyssey", nativeKind: "video",
            identity: {world: "Theatre", identityId: "imdb:tt0062622", type: "movie"},
            items: [{path: "/fixture/movie.mkv"}]
        })
        const show = {
            id: "series", kind: "show", title: "The Sopranos", nativeKind: "video",
            identity: {world: "Theatre", identityId: "imdb:tt0141842", type: "series"},
            items: [{path: "/fixture/episode1.mkv"}, {path: "/fixture/episode2.mkv"}]
        }
        model.movies = [movie]
        model.shows = [show]
        model.allItems = [movie, show]
        model.heroItems = []
        model.continueItems = []
        const shelf = findChild(content(), "vaultShelfRail_movie")
        tryCompare(shelf, "count", 1)
        shelf.forceActiveFocus()
        shelf.currentIndex = 0
        keyClick(Qt.Key_Return)
        compare(world.count, 1)
        compare(world.signalArguments[0][0].identityId, "imdb:tt0062622")
        verify(!findChild(page, "vaultExtrasDialog").visible)

        page.showView("shows", "")
        const grid = findChild(content(), "vaultKindGrid")
        tryCompare(grid, "count", 1)
        tryVerify(() => grid.activeFocus)
        keyClick(Qt.Key_Return)
        compare(world.count, 2)
        compare(world.signalArguments[1][0].identityId, "imdb:tt0141842")
        verify(!findChild(page, "vaultExtrasDialog").visible)
        compare(playback.count, 0)
    }
    function test_scanPercentageBelongsToEachTitleAndSurvivesNavigation() {
        const library = createTemporaryObject(scanLibraryComponent, suite)
        model.library = library
        model.books = ["Alpha", "Beta", "Gamma"].map(title =>
            Object.assign({}, book, {title: title, id: title, seriesKey: title}))
        model.allItems = model.books
        library.startIndexing(false)
        library.titleScanProgress = {Alpha:{done:2,total:8,seconds:6}, Beta:{done:6,total:8}}
        page.showView("books", "")
        tryCompare(findChild(content(), "vaultKindGrid"), "count", 3)
        const card = i => findChild(content(), "vaultKindPoster_" + i)
        tryVerify(() => card(0) && card(1) && card(2))
        compare(card(0).badgeText, "Indexing 25% · ~6s left")
        compare(card(1).badgeText, "Indexing 75%")
        compare(card(2).badgeText, "")
        page.showView("home", "")
        tryVerify(() => !!findChild(content(), "vaultShelfRail_book"))
        page.showView("books", "")
        tryVerify(() => card(0) && card(0).badgeText === "Indexing 25% · ~6s left")
        library.titleScanProgress = {Alpha:{done:3}, Beta:{done:8,total:8}}
        compare(card(0).badgeText, "3 indexed")
        compare(card(1).badgeText, "Finishing indexing…")
        library.titleScanProgress = {Alpha:{matching:true}}
        compare(card(0).badgeText, "Matching series…")
        compare(card(1).badgeText, "")
        library.finishIndexing()
        compare(card(0).badgeText, "")
    }
    function findButton(item, text) {
        if (item.text === text && typeof item.clicked === "function") return item
        for (let i=0; i<item.children.length; ++i) {
            let hit=findButton(item.children[i],text)
            if (hit) return hit
        }
        return null
    }
    function test_sourceAddConnectAndIgnoreCancel() {
        mouseClick(findChild(page,"vaultsourcesTile")); wait(260)
        const sheet=findChild(page,"vaultStorageSheet")
        const panel=findChild(sheet,"vaultSourcesPanel")
        tryVerify(() => Math.abs(panel.x + panel.width + 24 - page.width) < 0.5)
        mouseClick(findChild(sheet,"vaultSourcesAddFolder"))
        compare(addFolder.count,1)
        compare(page.sourcesOpen,false)
        tryCompare(sheet, "visible", false)
        mouseClick(findChild(page,"vaultsourcesTile"))
        tryVerify(() => Math.abs(panel.x + panel.width + 24 - page.width) < 0.5)
        mouseClick(findChild(sheet,"vaultEditIgnorePatterns")); compare(sheet.editingIgnore,true)
        const input=findChild(page,"vaultIgnorePatterns")
        input.text="*.tmp"
        mouseClick(findChild(sheet,"vaultCancelIgnorePatterns")); compare(sheet.editingIgnore,false)
        mouseClick(findChild(sheet,"vaultSourcesConnectServer"))
        compare(connect.count,1)
        verify(page.sourcesOpen)
        page.handleBack()
        verify(!page.sourcesOpen)
    }
    function test_forgetConfirmationEscapeStaysInSources() {
        mouseClick(findChild(page,"vaultsourcesTile")); wait(260)
        const sheet=findChild(page,"vaultStorageSheet")
        const confirmation=findChild(page,"vaultForgetSourceConfirmation")
        sheet.pendingSource={name:"Media",path:"/fixture/media"}
        findChild(sheet,"vaultCancelForgetSource").forceActiveFocus()
        verify(confirmation.visible)
        keyClick(Qt.Key_Escape)
        compare(confirmation.visible,false); compare(page.sourcesOpen,true)
        keyClick(Qt.Key_Escape); compare(page.sourcesOpen,false)
        sheet.show(null); wait(260)
        sheet.pendingSource={name:"Media",path:"/fixture/media"}
        verify(confirmation.visible)
        sheet.open=false; compare(confirmation.visible,false)
    }
    function test_folderAdmissionConfirmationAndDismiss() {
        page.destroy(); wait(0)
        const library=createTemporaryObject(admissionLibraryComponent,suite)
        model.library=library
        page=createTemporaryObject(pageComponent,suite,{adapter:model})
        wait(40)
        compare(library.offered,1); compare(library.degraded,1)
        compare(page.cardVisible,true)
        const card=findChild(page,"vaultCard")
        compare(card.sliceCount,1)
        card.shelveRequested({}); compare(library.confirmed,1); compare(page.cardVisible,false)
        library.cardVisible=true
        page.handleBack(); compare(library.dismissed,1); compare(page.cardVisible,false)
    }
    function test_matchSearchPrefersFilenameStem() {
        const dialog = findChild(page, "vaultIdentifyDialog")
        verify(dialog !== null)
        var queries = []
        dialog.searchProvider = { search: function(query, kind, callback) {
            queries.push(query)
            return []
        } }
        page.matchRow({seriesKey:"/fixture/vault",nativeKind:"video",kind:"movie",
            path:"/fixture/vault/qualification-unmatched-xyz-4827.mp4",payload:{title:"vault"}})
        tryCompare(dialog, "opened", true)
        compare(dialog.titleText, "qualification-unmatched-xyz-4827")
        compare(dialog.query, "qualification-unmatched-xyz-4827")
        verify(queries.length > 0)
        compare(queries[queries.length - 1], "qualification-unmatched-xyz-4827")
        dialog.close(); tryCompare(dialog, "opened", false)
        page.matchRow({seriesKey:"group",nativeKind:"video",kind:"movie",payload:{title:"vault"},
            items:[{path:"C:\\Media\\Film.Name.2024.mkv"}]})
        tryCompare(dialog, "opened", true)
        compare(dialog.query, "Film.Name.2024")
        dialog.close(); tryCompare(dialog, "opened", false)
        page.matchRow({seriesKey:"group",nativeKind:"video",kind:"movie",payload:{title:"Known group"}})
        tryCompare(dialog, "opened", true)
        compare(dialog.query, "Known group")
        dialog.close()
    }
    function test_canonicalServerResumeContext() {
        model.homeServers=createTemporaryObject(serverComponent,suite)
        page.resumeRow({serverId:"server",profileGeneration:4,kind:"show",title:"Show",identity:{world:"Theatre",identityId:"tmdb:tv:123"},
            progressRecord:{id:"tmdb:tv:123:2:3",resume:{position:45}}})
        compare(world.count,1)
        var context=world.signalArguments[0][0].resumeSources.context
        compare(context.tmdbId,123); compare(context.season,2); compare(context.episode,3)
        verify(context.imdbId === undefined); compare(context.resumePosition,45)
        page.resumeRow({serverId:"server",profileGeneration:3,kind:"show",identity:{identityId:"tt1"},progressRecord:{id:"tt1:1:1"}})
        compare(world.count,1)
    }
    function test_extrasExplicitTargetAndSupplementalOpen() {
        const library=createTemporaryObject(admissionLibraryComponent,suite,{cardVisible:false})
        model.library=library
        model.allItems=[{seriesKey:"show-group",kind:"show",title:"The Wire",items:[]}]
        page.fileExtras({seriesKey:"extra-group",nativeKind:"video"})
        const dialog=findChild(page,"vaultExtrasDialog")
        tryCompare(dialog,"opened",true)
        mouseClick(findButton(dialog.contentItem,"The Wire"))
        compare(library.attached.length,2); compare(library.attached[0],"extra-group"); compare(library.attached[1],"show-group")
        compare(dialog.listRows.length,1); verify(dialog.listRows[0].supplemental)
        mouseClick(findButton(dialog.contentItem,"Featurette"))
        compare(playback.count,1); compare(playback.signalArguments[0][0],"/fixture/extra.mkv")
        page.handleBack(); tryCompare(dialog,"opened",false)
    }
    function test_onlyShowsWithAttachedExtrasHaveAnExtrasEntry() {
        const library=createTemporaryObject(admissionLibraryComponent,suite,{cardVisible:false})
        library.supplementalByShow={
            "show-empty":[],
            "show-attached":[{id:"supplement",title:"Featurette",path:"/fixture/extra.mkv",supplemental:true,away:false}]
        }
        model.library=library
        model.allItems=[
            {id:"empty",seriesKey:"show-empty",title:"Empty Show",kind:"show",supplementalCount:0,items:[]},
            {id:"attached",seriesKey:"show-attached",title:"The Wire",kind:"show",supplementalCount:1,items:[]}
        ]
        page.showView("match","")
        verify(findChild(page,"vaultShowExtras_empty") === null,"Empty shows have no supplemental-files entry")
        const entry=findChild(page,"vaultShowExtras_attached")
        verify(!!entry,"The show with attached extras remains reachable")
        compare(entry.accessibleName,"1 supplemental file for The Wire")
        mouseClick(entry)
        const dialog=findChild(page,"vaultExtrasDialog")
        tryCompare(dialog,"opened",true)
        compare(dialog.listRows.length,1)
        mouseClick(findButton(dialog.contentItem,"Featurette"))
        compare(playback.count,1)
        compare(playback.signalArguments[0][0],"/fixture/extra.mkv")
    }
    function test_matchViewNarrowUpdatesUseProjectedExtrasCounts() {
        const library=createTemporaryObject(projectionLibraryComponent,suite)
        const progress=createTemporaryObject(progressComponent,suite)
        model=createTemporaryObject(adapterComponent,suite,{library:library,progressStore:progress})
        page.adapter=model
        page.showView("match","")
        tryVerify(function() { return !!findChild(page,"vaultShowExtras_imdb:tt1001") })
        verify(findChild(page,"vaultShowExtras_imdb:tt1000") === null)
        compare(findChild(page,"vaultShowExtras_imdb:tt1002").accessibleName,"2 supplemental files for Show 2")
        library.reads=({});library.extrasReads.count=0
        for(let i=0;i<20;++i) {
            library.browseArtworkReady("show-1", i < 19 ? suite.shelfCover : suite.secondShelfCover)
            progress.changed()
        }
        tryVerify(function() {
            return model.shows.some(row => row.seriesKey === "show-1" && row.cover === suite.secondShelfCover)
        })
        compare(Object.keys(library.reads).length,0)
        compare(library.extrasReads.count,0)
        verify(!!findChild(page,"vaultShowExtras_imdb:tt1001"))
        verify(findChild(page,"vaultShowExtras_imdb:tt1000") === null)

        library.counts=[0,0,1];library.revision++;library.changed()
        tryVerify(function() { return findChild(page,"vaultShowExtras_imdb:tt1001") === null })
        compare(findChild(page,"vaultShowExtras_imdb:tt1002").accessibleName,"1 supplemental file for Show 2")
        compare(library.extrasReads.count,0)
        library.reads=({})
        progress.changed();library.browseArtworkReady("show-2",suite.secondShelfCover)
        tryVerify(function() {
            return model.shows.some(row => row.seriesKey === "show-2" && row.cover === suite.secondShelfCover)
        })
        compare(Object.keys(library.reads).length,0)
        compare(library.extrasReads.count,0)
        mouseClick(findChild(page,"vaultShowExtras_imdb:tt1002"))
        const dialog=findChild(page,"vaultExtrasDialog")
        tryCompare(dialog,"opened",true)
        compare(library.extrasReads.count,1)
        compare(dialog.listRows.length,1)
        mouseClick(findButton(dialog.contentItem,"Featurette 0"))
        compare(playback.count,1)
        compare(playback.signalArguments[0][0],"/fixture/extra-0.mkv")
    }
    function test_comicSeriesHasNoVaultEntryPoint() {
        const row = { id: "comic-series", nativeKind: "comic", kind: "comic", title: "Night Signal",
            items: [
                { id: "issue-2", path: "/fixture/Night Signal 002.cbr", realName: "Night Signal 002.cbr", comicIssue: true },
                { id: "issue-47", path: "/fixture/Night Signal 047.cbr", realName: "Night Signal 047.cbr", comicIssue: true },
                { id: "special", path: "/fixture/Special/Guest.cbr", realName: "Guest.cbr", comicSpecial: true }
            ] }
        verify(!findChild(page, "vaultNav_comics"))
        verify(!findChild(page, "vaultShelfRail_comic"))
        compare(model.counts.comics, undefined)
        page.showView("comics", "")
        compare(page.currentView, "home")
        page.openRow(row)
        page.resumeRow(row)
        page.matchRow(row)
        compare(playback.count, 0)
        compare(world.count, 0)
        verify(!findChild(page, "vaultExtrasDialog").opened)
        verify(!findChild(page, "vaultIdentifyDialog").opened)
    }
    function test_hoverFocusAndPress() {
        const nav=findChild(page,"vaultNav_books")
        mouseMove(nav,nav.width/2,nav.height/2)
        tryCompare(nav,"hovered",true)
        nav.forceActiveFocus(Qt.TabFocusReason)
        verify(nav.activeFocus); verify(nav.visualFocus)
        mousePress(nav); verify(nav.down)
        mouseRelease(nav); compare(page.currentView,"books")
    }
}
