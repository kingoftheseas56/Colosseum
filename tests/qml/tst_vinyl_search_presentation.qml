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
        const result = findChild(page, "searchPhoneTopResultAction");
        verify(result.visible);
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
        const page = createTemporaryObject(vinylFactory,test);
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
        const action = findChild(page,"searchPhoneTopResultAction");
        const icon = findChild(page,"searchPhoneTopRetryIcon");
        verify(page.phoneNarrow && action && icon);
        tryCompare(action,"activeFocus",true);
        tryCompare(icon,"visible",true);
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
        verify(!findChild(fallback,"searchPhoneTopRetryIcon").visible);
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
        const grid = findChild(restored,"searchGroup_songs");
        verify(grid);
        tryCompare(grid,"activeFocus",true);
        compare(grid.currentIndex,0);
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
        var vinyl=createTemporaryObject(vinylFactory,test);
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

        const artistWithArtwork = {id: eminem, artistId: eminem, title: "Eminem",
                                   kind: "artists", cover: "eminem.jpg"};
        sessionStub.cataloguePages = Object.assign({}, sessionStub.cataloguePages, {
            artists: {items: [unrelated, artistWithArtwork]}
        });
        const updated = vinyl.searchProvider.groups.find(group => group.key === "artists");
        compare(updated.items.length, 1);
        compare(updated.items[0].cover, "eminem.jpg");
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
        var vinyl=createTemporaryObject(vinylFactory,test);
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
