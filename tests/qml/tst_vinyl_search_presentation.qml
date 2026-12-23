import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl
TestCase {
    id: test
    name: "VinylSearchPresentation"
    when: windowShown
    visible: true
    width: 1280; height: 900
    property var opened: null
    property int searchBackCount: 0
    QtObject {
        id: sessionStub
        property var source: ({catalogueSearchVersion:1})
        property string catalogueQuery: "needle"
        property string browseOperation: ""
        property bool browsing: false
        property var catalogueRequests: ({})
        property var requestCalls: []
        property var failedCatalogueOpenIds: ({})
        property var catalogueKinds: ["artists","songs","albums","playlists"]
        property var cataloguePages: ({artists:{items:[{id:"artist",title:"Artist",kind:"artists"}]},
            songs:{items:[{id:"song",title:"Song",artist:"Singer",subtitle:"Singer",kind:"songs"}]},
            albums:{items:[]},playlists:{items:[]}})
        function searchCatalogue(query, kind, more) { catalogueQuery = query; }
        function restoreCatalogue(value) {}
        function captureCatalogue() { return {}; }
        function cancelCatalogueRequests() {}
        function clearCatalogue() {}
        function requestCataloguePage(kind, more) { requestCalls=requestCalls.concat([{kind:kind,more:more}]); }
    }
    QtObject {
        id: worldStub
        property bool usesRecommendationService: false
        property var pickerDraft: []
        property bool artistSearchLoading: false
        property string artistSearchError: ""
        property bool artistSearchHasMore: false
        property int minimumArtistCount: 5
        property string onboardingState: "editing"
        function artistOptions(query) { return []; }
        property var searchHistoryStore: null
        property var session: sessionStub
        function artwork(value) { return value || ""; }
    }
    Component { id: vinylFactory; Vinyl.VinylSearchPage {
        width: 1280; height: 900; session: sessionStub; worldData: worldStub
        initialState: ({query:"needle",catalogue:{}})
        onBackRequested: ++test.searchBackCount
        onItemRequested: data => test.opened=data
    } }
    Component { id: defaultFactory; App.SearchSurface {
        width: 1280; height: 900; historyStore: null
        onItemRequested: data => test.opened=data
    } }
    Component {
        id: portraitHost
        Window {
            width: 390
            height: 844
            visible: true
            property bool androidHost: true
        }
    }
    function test_phonePreviewSearchAcceptsInputAndOpensResult() {
        const host = createTemporaryObject(portraitHost, null);
        const page = createTemporaryObject(vinylFactory, host.contentItem, {
            width: host.width, height: host.height, initialState: null
        });
        const field = findChild(page, "worldSearchField");
        const input = findChild(page, "searchSurfaceInput");
        const windowControls = findChild(page, "worldSearchWindowControls");
        verify(page.phoneNarrow);
        verify(!windowControls.visible);
        verify(field.width >= 350 && input.width >= 270);
        compare(field.y, 72);

        host.requestActivate();
        tryCompare(host, "active", true);
        mouseClick(input);
        tryCompare(input, "activeFocus", true);
        keyClick(Qt.Key_N);
        keyClick(Qt.Key_A);
        keyClick(Qt.Key_S);
        keyClick(Qt.Key_Return);
        compare(page.query.toLowerCase(), "nas");
        tryCompare(sessionStub, "catalogueQuery", page.query);
        const result = findChild(page, "unifiedTopAction");
        verify(page.showingUnified && result.visible);
        compare(result.caption, "Open artist");
        mouseClick(result);
        verify(opened && opened.id === "artist");
        mouseClick(findChild(page, "worldSearchBack"));
        compare(searchBackCount, 1);
    }
    function init() {
        opened = null;
        searchBackCount = 0;
        sessionStub.catalogueQuery="needle";
        sessionStub.catalogueRequests=({});sessionStub.requestCalls=[];
        sessionStub.failedCatalogueOpenIds = ({});
        sessionStub.cataloguePages=({artists:{items:[{id:"artist",title:"Artist",kind:"artists"}]},
            songs:{items:[{id:"song",title:"Song",artist:"Singer",subtitle:"Singer",kind:"songs"}]},
            albums:{items:[]},playlists:{items:[]}});
    }
    function visibleTextCount(node,value) {
        var count=node.visible && node.text===value ? 1 : 0;
        for(var child of node.children||[])count+=visibleTextCount(child,value);
        return count;
    }
    function test_albumRetryIsOnTheExactSearchAction() {
        const top = {id:"album-top",albumId:"provider-top",title:"Same title",kind:"albums"};
        const grouped = {id:"album-grouped",albumId:"provider-grouped",title:"Same title",kind:"albums"};
        sessionStub.cataloguePages = {artists:{items:[]},songs:{items:[]},
            albums:{items:[top,grouped]},playlists:{items:[]}};
        const page = createTemporaryObject(vinylFactory,test,{unifiedLayout:false});
        const topAction = findChild(page,"searchTopResultAction");
        const topIcon = findChild(page,"searchTopRetryIcon");
        const groupedCard = findChild(page,"searchResult_album-grouped");
        const artwork = findChild(page,"searchGroupedPresentation_album-grouped");
        tryCompare(artwork,"status",Loader.Ready);
        verify(topAction && topIcon && groupedCard);

        sessionStub.failedCatalogueOpenIds = {"album-grouped":true,"provider-top":true};
        tryCompare(artwork.item,"catalogueOpenFailed",true);
        compare(groupedCard.Accessible.name,"Retry Same title");
        compare(topAction.accessibleName,"Open top match");
        verify(!topIcon.visible,"The album provider key is not its returned Search result identity.");
        groupedCard.Accessible.pressAction();
        compare(opened.id,grouped.id);

        sessionStub.failedCatalogueOpenIds = {"album-top":true};
        tryCompare(topIcon,"visible",true);
        compare(topAction.accessibleName,"Retry Same title");
        compare(groupedCard.Accessible.name,"Open Same title");
        verify(!artwork.item.catalogueOpenFailed);
        topAction.Accessible.pressAction();
        compare(opened.id,top.id);

        sessionStub.failedCatalogueOpenIds = ({});
        tryCompare(topIcon,"visible",false);
        compare(topAction.accessibleName,"Open top match");
        const standard = createTemporaryObject(defaultFactory,test);
        standard.results = [{title:top.title,data:top}];
        const standardTop = findChild(standard,"searchTopResultAction");
        sessionStub.failedCatalogueOpenIds = {"album-top":true};
        compare(standardTop.accessibleName,"Open top match");
        verify(!findChild(standard,"searchTopRetryIcon").visible);
    }

    function test_narrowTopMatchRestoresRetryAndFallsBackWhenMissing() {
        const album = {id:"narrow-album",title:"Narrow album",kind:"albums"};
        sessionStub.cataloguePages = {artists:{items:[]},songs:{items:[]},
            albums:{items:[album]},playlists:{items:[]}};
        sessionStub.failedCatalogueOpenIds = {"narrow-album":true};
        const snapshot = {query:"needle",catalogue:{},resultId:album.id,resultKind:album.kind};
        const page = createTemporaryObject(vinylFactory,test,{androidHost:true,width:650,initialState:snapshot});
        const button = findChild(page,"unifiedTopAction");
        const action = page.findVisualItem(button, item => typeof item.activate === "function");
        verify(page.phoneNarrow && button.visible && action);
        tryCompare(action,"activeFocus",true);
        compare(action.accessibleName,"Retry Narrow album");
        keyClick(Qt.Key_Return);
        compare(opened.id,album.id);
        page.destroy();
        wait(0);

        sessionStub.cataloguePages = {artists:{items:[]},songs:{items:[]},
            albums:{items:[{id:"replacement",title:album.title,kind:"albums"}]},playlists:{items:[]}};
        const fallback = createTemporaryObject(vinylFactory,test,{androidHost:true,width:650,initialState:snapshot});
        const input = findChild(fallback,"searchSurfaceInput");
        tryCompare(input,"activeFocus",true);
        compare(findChild(fallback,"unifiedTopAction").caption,"Open album");
    }

    function test_resultFocusRestoredByProviderIdentity() {
        const first = {id:"old",title:"First",kind:"songs"};
        const selected = {id:"kept",title:"Selected",kind:"songs"};
        sessionStub.cataloguePages.songs = {items:[first, selected]};
        sessionStub.cataloguePages = Object.assign({}, sessionStub.cataloguePages);
        const page = createTemporaryObject(vinylFactory,test);
        page.openItem(selected);
        const state = page.captureState(opened);
        page.destroy();
        wait(0);
        sessionStub.cataloguePages = Object.assign({}, sessionStub.cataloguePages,{songs:{items:[selected,first]}});
        const restored = createTemporaryObject(vinylFactory,test,{initialState:state});
        const row = findChild(restored,"searchResult_kept");
        verify(row && row.visible);
        tryCompare(row,"activeFocus",true);
        keyClick(Qt.Key_Return);
        compare(opened.id,selected.id);
        restored.destroy();
        wait(0);

        sessionStub.cataloguePages = Object.assign({}, sessionStub.cataloguePages,{songs:{items:[first]}});
        const missing = createTemporaryObject(vinylFactory,test,{initialState:state});
        const input = findChild(missing,"searchSurfaceInput");
        verify(input);
        tryCompare(input,"activeFocus",true);
    }

    function test_loadingFootprintsPartialErrorAndCompletion() {
        sessionStub.cataloguePages=({artists:{items:[]},songs:{items:[]},albums:{items:[]},playlists:{items:[]}});
        sessionStub.catalogueRequests=({artists:1,songs:2,albums:3,playlists:4});
        var vinyl=createTemporaryObject(vinylFactory,test,{unifiedLayout:false});
        verify(vinyl!==null);compare(vinyl.resultCount,0);verify(vinyl.searching);
        var artist=findChild(vinyl,"searchLoading_artists_0");
        var song=findChild(vinyl,"searchLoading_songs_0");
        var album=findChild(vinyl,"searchLoading_albums_0");
        verify(artist!==null && song!==null && album!==null);
        tryCompare(song,"status",Loader.Ready);
        compare(artist.item.kind,"artists");compare(song.item.kind,"songs");
        compare(song.height, song.width);
        compare(song.item.artworkHeight, song.width);
        verify(artist.height > artist.width);
        verify(song.Accessible.ignored);
        compare(findChild(vinyl,"searchLoadingRow_songs").Accessible.name,"Loading Songs");
        compare(findChild(vinyl,"searchGroupHeading_artists").text,"ARTISTS");
        compare(visibleTextCount(vinyl,"Searching…"),0);
        verify(!vinyl.showingNoResults);
        sessionStub.cataloguePages=({artists:{items:[{id:"partial",kind:"artists",title:"Real artist"},
            {id:"partial-second",kind:"artists",title:"Another real artist"}]},
            songs:{items:[]},albums:{items:[],error:"Album search failed"},playlists:{items:[]}});
        sessionStub.catalogueRequests=({artists:1,songs:2,playlists:4});wait(20);
        compare(vinyl.resultCount,2);
        verify(!findChild(vinyl,"searchLoadingRow_artists").visible);
        compare(findChild(vinyl,"searchGroupHeading_artists").text,"ARTISTS  ·  1");
        compare(visibleTextCount(vinyl,"Searching…"),0);
        verify(findChild(vinyl,"searchLoading_artists_0")===null);
        verify(findChild(vinyl,"searchLoading_songs_0")!==null);
        var top=findChild(vinyl,"searchTopPresentation");tryCompare(top,"status",Loader.Ready);
        compare(top.item.item.id,"partial");
        var retry=findChild(vinyl,"searchMore_albums");verify(retry!==null && retry.enabled);
        verify(retry.activate(Qt.MouseFocusReason));compare(sessionStub.requestCalls[0].kind,"albums");
        compare(sessionStub.requestCalls[0].more,false);
        sessionStub.catalogueRequests = ({});
        sessionStub.cataloguePages = ({artists: {items: []}, songs: {items: [], error: "Song search failed"},
                                       albums: {items: []}, playlists: {items: []}});
        tryCompare(vinyl, "resultCount", 0);
        verify(!vinyl.showingNoResults, "A failed songs request is not an empty search");
        verify(findChild(vinyl, "searchMore_songs").enabled);

        sessionStub.catalogueRequests=({});sessionStub.cataloguePages=({artists:{items:[]},songs:{items:[]},albums:{items:[]},playlists:{items:[]}});
        wait(20);verify(vinyl.showingNoResults);
        verify(findChild(vinyl,"searchLoading_songs_0")===null);
        vinyl.artistPicker=true;compare(vinyl.resultLoadingPresentation,null);
    }
    function test_exactSongTakesTopMatchAndUsesItsCredits() {
        const eminem = "ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ";
        const unrelated = {id: "ytm:artist:UCoMrxpI2gIrOB5P7FAoQ6Jw", title: "Rabbit Run", kind: "artists"};
        const eminemRecord = {id: "eminem-release", artists: ["Eminem"], artistIds: [eminem]};
        const duplicateTitle = {id: "other-record", artists: ["Other artist"],
                                artistIds: ["ytm:artist:UCaiRsZQqpIjeAkCJ0R2j6ow"]};
        sessionStub.catalogueQuery = "rabbit run";
        sessionStub.cataloguePages = ({
            artists: {items: [unrelated]},
            songs: {items: [
                {id: "other-song", kind: "songs", title: "Run Rabbit"},
                {id: "rabbit-run", kind: "songs", title: "Rabbit Run", albumId: eminemRecord.id},
                {id: "other-rabbit-run", kind: "songs", title: "Rabbit Run", albumId: duplicateTitle.id}
            ], records: [eminemRecord, duplicateTitle]}
        });
        const vinyl = createTemporaryObject(vinylFactory, test, {initialState: {query: "rabbit run", catalogue: {}}});
        verify(vinyl);
        tryCompare(vinyl, "resultCount", 4);
        compare(vinyl.topResult.data.id, "rabbit-run");
        const artists = vinyl.searchProvider.groups.find(group => group.key === "artists");
        compare(artists.items.map(item => item.title), ["Eminem"]);
        verify(!artists.hasMore);
        vinyl.openItem(artists.items[0].data);
        compare(opened.artistId, eminem);

        const artwork = Qt.resolvedUrl("../../assets/icons/lucide/search.svg").toString();
        const artistWithArtwork = {id: eminem, artistId: eminem, title: "Eminem",
                                   kind: "artists", cover: artwork};
        sessionStub.cataloguePages = Object.assign({}, sessionStub.cataloguePages, {
            artists: {items: [unrelated, artistWithArtwork]}
        });
        const updated = vinyl.searchProvider.groups.find(group => group.key === "artists");
        compare(updated.items.length, 1);
        compare(updated.items[0].cover, artwork);
    }
    function test_artistNameBeatsAnotherArtistsSongOfThatName() {
        const eminem = "ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ";
        const namesake = {id: "namesake", artists: ["Haftbefehl", "Samra"],
                          artistIds: ["ytm:artist:UCaiRsZQqpIjeAkCJ0R2j6ow", "ytm:artist:UCoMrxpI2gIrOB5P7FAoQ6Jw"]};
        const show = {id: "show", artists: ["Eminem"], artistIds: [eminem]};
        sessionStub.catalogueQuery = "eminem";
        sessionStub.cataloguePages = ({
            artists: {items: [{id: eminem, title: "Eminem", kind: "artists"},
                              {id: "ytm:artist:UCbbbbbbbbbbbbbbbbbbbbbb", title: "50 Cent", kind: "artists"}]},
            songs: {items: [
                {id: "without-me", kind: "songs", title: "Without Me", albumId: show.id},
                {id: "namesake-song", kind: "songs", title: "Eminem", albumId: namesake.id},
                {id: "superman", kind: "songs", title: "Superman (feat. Dina Rae)", albumId: show.id}
            ], records: [show, namesake]}
        });
        const page = createTemporaryObject(vinylFactory, test, {initialState: {query: "eminem", catalogue: {}}});
        tryCompare(page, "resultCount", 5);
        compare(page.topResult.data.id, eminem);
        compare(page.unifiedResults[1].title, "50 Cent");
        page.resultFilter = 1;
        compare(page.unifiedResults.map(row => row.title), ["Eminem", "50 Cent"]);
    }
    function test_featuredCreditDoesNotHideTheSong() {
        sessionStub.catalogueQuery = "starboy";
        sessionStub.cataloguePages = ({songs: {items: [
            {id: "weeknd", kind: "songs", title: "Starboy (feat. Daft Punk)"},
            {id: "cover", kind: "songs", title: "Starboy"}], records: []}});
        const page = createTemporaryObject(vinylFactory, test, {initialState: {query: "starboy", catalogue: {}}});
        tryCompare(page, "resultCount", 2);
        compare(page.topResult.data.id, "weeknd");
    }
    function test_unifiedEntriesFiltersAndArtwork() {
        const album = {id:"album", kind:"albums", title:"Album title", year:2022, artists:["A", "B"]};
        const single = {id:"single", kind:"albums", title:"Single title", albumId:"single-record"};
        const artist = {id:"artist", kind:"artists", title:"Artist title"};
        const song = {id:"song", kind:"songs", title:"Needle", albumId:"song-record", trackIndex:0};
        sessionStub.cataloguePages = {
            artists:{items:[artist]},
            albums:{items:[album,single], records:[{id:"single-record", type:"Single", artists:["C"]}]},
            songs:{items:[song], records:[{id:"song-record", artists:["Singer"], year:2023}]},
            playlists:{items:[{id:"playlist", kind:"catalogue-playlists", title:"A playlist"}]}
        };
        const page = createTemporaryObject(vinylFactory, test, {width:390});
        const shared = page.findVisualItem(page, item => typeof item.filterSelected === "function");
        verify(page.showingUnified && shared.mobile);
        compare(shared.formats,["Everything","Artists","Albums","Songs"]);
        function check(entry, subtitle, description, action, round) {
            compare(entry.subtitle,subtitle);
            compare(entry.description,description);
            compare(entry.actionLabel,action);
            compare(entry.aspect,1);
            compare(entry.round,round);
        }
        check(page.topResult,"Singer   ·   2023","Song","Play",false);
        check(page.unifiedResults[1],"Artist","","Open artist",true);
        const row = findChild(page,"unifiedRowCover_0");
        verify(row.visible && row.round);
        compare(row.width,row.height);
        mouseClick(findChild(page,"unifiedTopAction"));
        compare(opened.id,"song");
        compare(opened.record.id,"song-record");
        compare(opened.trackIndex,0);

        shared.filterSelected(1);
        compare(page.unifiedResults.length,1);
        const hero = findChild(page,"unifiedTopCover");
        verify(hero.round);
        compare(hero.width,hero.height);
        verify(hero.width <= 132,"Square art must fit next to phone metadata");
        shared.filterSelected(2);
        compare(page.unifiedResults.length,2);
        check(page.topResult,"A, B   ·   2022","Album","Open album",false);
        check(page.unifiedResults[1],"C","Single","Open album",false);
        const squareRow = findChild(page,"unifiedRowCover_0");
        verify(!squareRow.round);
        compare(squareRow.width,squareRow.height);
        shared.filterSelected(3);
        compare(page.unifiedResults.map(row => row.data.id),["song"]);
        shared.filterSelected(0);
        compare(page.unifiedResults.length,5);
        check(page.unifiedResults[4],"","Playlist","Open playlist",false);
    }
    function test_artistArtworkIsClippedInTopMatchAndRow() {
        const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="#00ff00"/></svg>';
        const green = "data:image/svg+xml;base64," + Qt.btoa(Array.from(svg, c => c.charCodeAt(0)));
        sessionStub.cataloguePages = {artists:{items:[
            {id:"first",kind:"artists",title:"First artist",cover:green},
            {id:"second",kind:"artists",title:"Second artist",cover:green}
        ]}};
        const host = createTemporaryObject(portraitHost, null);
        const page = createTemporaryObject(vinylFactory, host.contentItem, {width:host.width,height:host.height});
        for (const name of ["unifiedTopCover", "unifiedRowCover_0"]) {
            const cover = findChild(page,name);
            verify(cover && cover.round);
            const center = cover.mapToItem(host.contentItem,cover.width / 2,cover.height / 2);
            const corner = cover.mapToItem(host.contentItem,3,3);
            tryVerify(() => grabImage(host.contentItem).pixel(Math.round(center.x),Math.round(center.y)).g > 0.95,
                1500, name + " should paint the center of the artwork");
            verify(grabImage(host.contentItem).pixel(Math.round(corner.x),Math.round(corner.y)).g < 0.5,
                "The artwork must not paint in the corner outside the circle");
        }
    }
    function test_unifiedPagingAndRetryUseTheExistingGroup() {
        sessionStub.catalogueRequests = {artists:1};
        sessionStub.cataloguePages = {artists:{items:[]}, songs:{items:[]},
            albums:{items:[{id:"album",kind:"albums",title:"A release"}], nextCursor:{offset:1}},
            playlists:{items:[],error:"Unavailable"}};
        const host = createTemporaryObject(portraitHost, null);
        const page = createTemporaryObject(vinylFactory, host.contentItem, {width:host.width,height:host.height});
        compare(findChild(page,"unifiedSearchStatus").text,"Searching…");
        const more = findChild(page,"unifiedSearchMore_albums");
        const retry = findChild(page,"unifiedSearchMore_playlists");
        verify(more.visible && retry.visible);
        waitForRendering(more);
        mouseClick(more);
        mouseClick(retry);
        compare(sessionStub.requestCalls,[{kind:"albums",more:true},{kind:"playlists",more:false}]);
        sessionStub.failedCatalogueOpenIds = {album:true};
        compare(findChild(page,"unifiedTopAction").caption,"Retry A release");
        mouseClick(findChild(page,"unifiedTopAction"));
        compare(opened.id,"album");
    }
    function test_defaultAndVinylPresentation() {
        var standard=createTemporaryObject(defaultFactory,test);
        verify(standard !== null);
        compare(standard.resultPresentation, null);
        compare(standard.resultLoadingPresentation,null);
        standard.results=[{title:"Default",data:{id:"default"}}];
        standard.restoreQuery("needle");
        var defaultTop=findChild(standard,"searchTopPresentation");
        verify(defaultTop !== null); verify(!defaultTop.active);
        standard.openTop(); compare(opened.id,"default");
        var vinyl=createTemporaryObject(vinylFactory,test,{unifiedLayout:false});
        verify(vinyl !== null);
        var top=findChild(vinyl,"searchTopPresentation");
        tryCompare(top,"status",Loader.Ready);
        compare(top.item.presentationKind,"artists");
        compare(top.item.captionTitle, "Artist");
        var artistCaption = findChild(top.item, top.item.objectName + "_captionTitle");
        verify(artistCaption !== null);
        verify(artistCaption.visible);
        compare(artistCaption.text, "Artist");
        const artistDetail = findChild(top.item, top.item.objectName + "_captionDetail");
        verify(artistDetail.visible);
        compare(artistDetail.text, "Artist");
        var song=findChild(vinyl,"searchGroupedPresentation_song");
        verify(song !== null); tryCompare(song,"status",Loader.Ready);
        compare(song.item.presentationKind,"songs");
        compare(song.item.artistText,"Singer"); compare(song.item.secondaryText,"");
        tryCompare(song, "height", song.width + 55);
        compare(findChild(song.item, song.item.objectName + "_captionDetail").text, "Singer");
        standard.visible=false;
        wait(50); vinyl.keepSearchDelegateVisible(song); wait(50);
        mouseClick(song, song.width / 2, 20); compare(opened.id,"song");
        vinyl.openTop(); compare(opened.id,"artist");
        sessionStub.cataloguePages=({artists:{items:[]},songs:{items:[{id:"song-top",kind:"songs",title:"Song top",artist:"Singer"}]},albums:{items:[]},playlists:{items:[]}});
        compare(top.item.presentationKind,"songs");
        tryCompare(top, "height", top.width + 55);
        compare(findChild(top.item, top.item.objectName + "_captionTitle").text, "Song top");
        vinyl.openTop(); compare(opened.id,"song-top");
        vinyl.artistPicker=true;
        compare(vinyl.resultPresentation,null);
    }
}
