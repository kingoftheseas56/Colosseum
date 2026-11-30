import QtQuick
import QtTest
import "../../qml/vinyl"

TestCase {
    id: test
    name: "VinylLiveWorldState"
    when: windowShown
    property var viewData
    QtObject {
        id: fakeSession
        property var library: []
        property var onlineAlbums: []
        property var onlineArtists: []
        property string browseError: ""
        property string browseOperation: ""
        property bool browsing: false
        property bool pagedSearchSupported: false
        property bool searchComplete: false
        property string searchQuery: ""
        property var results: []
        property var activeQueueRow: null
        property int playingIndex: -1
        property var playingTrack: ({})
        property var playingEdition: ({})
        property int profileGeneration: 0
        property real lastPlaybackAtMs: 0
        property string sourceState: "paused"
        property real duration: 0
        property real position: 0
        property bool paused: true
        property bool profileActive: true
        property bool shuttingDown: false
        property var searches: []
        function plainData(value) { return value === undefined ? null : JSON.parse(JSON.stringify(value)); }
        function search(value) { searchQuery=value; searches=searches.concat([value]); }
        function searchCatalogue(value) { browseOperation="catalogueSearch"; browsing=true; searches=searches.concat([value]); }
        function cancelBrowse() { browsing=false; browseOperation=""; }
    }
    QtObject {
        id: fakeRecommendationService
        property int minimumArtists: 5
        property bool profileActive: true
        property string profileScope: "local"
        property var selectedArtists: []
        property var draftArtists: []
        property int beginTasteEditCalls: 0
        readonly property bool canEnterVinyl: selectedArtists.length >= minimumArtists
        property int homeRevision: 0
        property string homeStatus: "ready"
        property string homeError: ""
        property string error: ""
        property string onboardingState: "answered"
        property var homeSnapshot: ({historyEnabled:true,activityResetGeneration:0,historyResetGeneration:0})
        property var homeSections: []
        property var homeQuickPicks: []
        property var homeListeningCards: []
        property var homeSourcePool: ({})
        property var homeCarouselItems: []
        property var artistResults: ({})
        function beginHomeVisit() {}
        function beginTasteEdit() {
            beginTasteEditCalls++;
            draftArtists=selectedArtists.slice();
            onboardingState="editing";
        }
        function cancelTasteEdit() { onboardingState = selectedArtists.length ? "answered" : "unanswered"; }
        function refreshHomeSelection() {}
    }
    QtObject {
        id: fakePreferences
        property bool vinylTasteAnswered: true
        property var vinylTasteArtistIds: []
        function setVinylTasteSelections(answered, artists) { return true; }
    }
    Component {
        id: factory
        VinylLiveWorldData {
            session: fakeSession
            preferencesStore: fakePreferences
            recommendationService: fakeRecommendationService
            searchHistoryStore: null
        }
    }
    QtObject {
        id: fakeTasteService
        property int minimumArtists: 5
        property int draftArtistCount: 0
    }
    QtObject {
        id: fakePickerData
        property var recommendationService: fakeTasteService
        property bool usesRecommendationService: true
        property string onboardingState: "draft"
        property var pickerDraft: []
        property string pickerQuery: ""
        property string artistSearchError: ""
        property bool artistSearchLoading: false
        property bool artistSearchHasMore: false
        function artistOptions() { return []; }
        function artwork() { return ""; }
        function togglePickerArtist() {}
        function cancelTasteEdit() {}
        function answerPicker() {}
        function skipPicker() {}
        function retryArtistSearch() {}
        function loadMoreArtistSearch() {}
    }
    Item { id: fakeBackdrop; width: 640; height: 480 }
    Flickable { id: fakePageFlick; width: 640; height: 480 }
    Component {
        id: pickerFactory
        VinylTastePicker { worldData: fakePickerData; backdrop: fakeBackdrop; pageFlick: fakePageFlick }
    }
    function album(id, title, origin) {
        return {id:id,title:title,origin:origin || "local",artists:["Artist"],artistIds:["artist"],year:2000,genre:"Jazz",tracks:[{id:id+"-song",title:"Song",artists:["Artist"],disc:1,number:1}]};
    }
    function test_positionTickKeepsHomeRowsStable() {
        // The array identity detects the expensive projection, not just equal output.
        fakeSession.activeQueueRow={queueId:"q",editionId:"e",title:"Song"};
        fakeSession.duration=120;
        var before=viewData.homeRows;
        fakeSession.position=1;
        verify(viewData.homeRows===before);
        fakeSession.activeQueueRow=null;
    }
    function test_continueFirstAndAlbumProgressWithoutArtists() {
        var tracks=Array.from({length:20},(_,i)=>({id:"t"+i,title:"Track "+i}));
        fakeSession.activeQueueRow={queueId:"q",editionId:"album-edition",albumId:"album",
            trackId:"t1",title:"Track 1",artist:"Artist",discIndex:0,trackIndex:1,
            edition:{name:"Album title",artist:"Album artist",discs:[tracks]}};
        fakeSession.duration=100; fakeSession.position=25;
        viewData.homeResumePosition=25;
        viewData.recentContinue=[
            {kind:"artists",id:"artist",title:"Artist"},
            {kind:"resume",resumeKind:"artists",id:"bad",title:"Bad"},
            {kind:"resume",resumeKind:"songs",id:"song",editionId:"single",
                title:"Single",artist:"Artist",progress:-1,unavailable:true}
        ];
        var row=viewData.homeRows[0];
        compare(row.key,"continue-listening");
        compare(row.items.length,2);
        compare(row.items[0].resumeKind,"albums");
        compare(row.items[0].kind,"resume");
        verify(row.items[0].resumeCurrent);
        compare(row.items[0].title,"Album title");
        compare(row.items[0].artist,"Album artist");
        compare(row.items[0].resumeTrack,2);
        compare(row.items[0].totalTracks,20);
        fuzzyCompare(row.items[0].progress,0.0625,0.0001);
        compare(row.items[1].resumeKind,"songs");
        compare(row.items[1].progress,-1);
        verify(row.items[1].unavailable);
        var component=Qt.createComponent("../../qml/vinyl/VinylItemCard.qml");
        compare(component.status,Component.Ready,component.errorString());
        var card=createTemporaryObject(component,test,{worldData:viewData,item:row.items[0],width:168});
        verify(card!==null);
        compare(card.captionDetail,"Album artist");
        var bar=findChild(card,card.objectName+"_progress");
        verify(bar!==null); verify(card.progressVisible);
        compare(bar.height,3);
        fuzzyCompare(card.progress,0.0625,0.0001);
        var before=viewData.homeRows;
        fakeSession.position=75;
        fuzzyCompare(card.progress,0.0875,0.0001);
        verify(viewData.homeRows===before,"clock must not rebuild the Home model");
        var unknown=createTemporaryObject(component,test,{worldData:viewData,item:row.items[1],width:168});
        verify(unknown!==null);
        compare(unknown.progress,-1);
        verify(!unknown.progressVisible);
        fakeSession.activeQueueRow=null;
        viewData.recentContinue=[];
        compare(viewData.homeRows[0].key,"quick-picks");
    }
    function test_continueSongFractionAndMissingPosition() {
        var song={editionId:"song-edition",title:"Song",artist:"Artist",trackId:"track"};
        var item=viewData.continueItem(song,20,80);
        compare(item.resumeKind,"songs");
        fuzzyCompare(item.progress,0.25,0.0001);
        compare(viewData.continueItem(song,undefined,80).progress,-1);
        compare(viewData.continueItem(song,null,80).progress,-1);
        compare(viewData.continueItem(song,0,0).progress,-1);
        compare(viewData.continueItem(song,0,80).progress,0);
        var album={editionId:"disc-edition",title:"Track",artist:"Artist",discIndex:1,trackIndex:0,
            edition:{name:"Multi-disc album",discs:[[{},{}],[{},{}]]}};
        fuzzyCompare(viewData.continueItem(album,50,100).progress,0.625,0.0001);
        compare(viewData.continueItem(album,undefined,100).progress,-1);
    }
    function fixtureArtists() {
        return ["one","two","three","four","five"].map(function(id) {
            return {provider:"local",providerId:id,localId:id,name:"Artist "+id};
        });
    }
    function fixtureCarouselItems(count) {
        var result=[];
        for(var i=0;i<count;i++) result.push({key:"spotlight-"+(i+1),title:"Spotlight "+(i+1),
            subtitle:"Artist",cover:"",spotlightKind:"new-from-your-artists"});
        return result;
    }
    function init() {
        fakeSession.library=[{payload:{album:album("local-a","Alpha")}},{payload:{album:album("local-b","Beta")}}];
        fakeSession.onlineAlbums=[];fakeSession.onlineArtists=[];fakeSession.browseOperation="";fakeSession.browsing=false;
        fakeSession.searches=[];fakeSession.profileGeneration=0;fakeSession.browseError="";
        fakeSession.playingIndex=-1;fakeSession.playingTrack={};fakeSession.playingEdition={};
        fakeSession.lastPlaybackAtMs=0;fakeSession.sourceState="paused";fakeSession.duration=0;fakeSession.position=0;
        fakeRecommendationService.selectedArtists=fixtureArtists();
        fakeRecommendationService.draftArtists=[];fakeRecommendationService.beginTasteEditCalls=0;
        fakeRecommendationService.onboardingState="answered";
        fakeRecommendationService.homeQuickPicks=[{id:"quick-one",title:"Quick song",kind:"songs"}];
        fakeRecommendationService.homeListeningCards=[{id:"mix-one",title:"Daily mix",kind:"mixes"},
            {id:"radio-one",title:"Artist radio",kind:"radio"}];
        fakeRecommendationService.homeSourcePool={};
        fakeRecommendationService.homeCarouselItems=fixtureCarouselItems(6);
        fakeTasteService.draftArtistCount=0;fakePickerData.pickerDraft=[];fakePickerData.pickerQuery="";
        viewData=factory.createObject(test);
        verify(viewData!==null);
    }
    function cleanup() { viewData.destroy();wait(0); }
    function test_cached_compilation_never_heads_hero() {
        const real = Array.from({length: 5}, (_, i) => ({id:"real-"+i, title:"Music "+i, artist:"Artist"}));
        fakeRecommendationService.homeSourcePool = {charts: {
            albums: [{id:"game", title:"Grand Theft Auto VI", artist:"Multi-interprètes"},
                     {id:"various", title:"Compilation", artist:"Various Artists"}].concat(real),
            artists: [{id:"game-artist", title:"Grand Theft Auto VI"}].concat(real)
        }};
        const albumHero = viewData.heroSlides.find(slide => slide.kind === "topAlbum");
        const artistHero = viewData.heroSlides.find(slide => slide.kind === "topArtist");
        verify(albumHero); compare(albumHero.item.id, "real-0"); compare(albumHero.item.rank, 1);
        verify(artistHero); compare(artistHero.item.id, "real-0");
        compare(albumHero.sideItems.map(item => item.id), ["real-1", "real-2", "real-3", "real-4"]);
    }
    function test_homeDoesNotUseActiveLibraryFilter() {
        viewData.query="missing";
        compare(viewData.row("library",false).items.length,0);
        compare(viewData.homeRows.find(function(row){return row.key==="quick-picks";}).items[0].id,
            fakeRecommendationService.homeQuickPicks[0].id,"Home consumes the supplied quick picks");
        verify(!viewData.homeRows.some(function(row){return ["library","saved-albums","saved-songs","saved-artists"].indexOf(row.key)>=0;}));
        compare(viewData.catalogue.homeRegion.length,0,"Home has no regional catalogue feed");
        compare(viewData.carouselSlides[0].title,"Spotlight 1");
    }
    function test_homeMixesAndRadioMergesListeningCards() {
        var mix = fakeRecommendationService.homeListeningCards[0];
        var station = fakeRecommendationService.homeListeningCards[1];
        var secondMix = {id:"mix-two",title:"Discovery mix",kind:"mixes"};
        fakeRecommendationService.homeListeningCards = [station, mix, secondMix];
        var rows = viewData.homeRows.filter(row => ["mixes", "radio", "mixes-radio"].includes(row.key));
        compare(rows.map(row => row.key), ["mixes-radio"], "Home must merge the two listening rows");
        compare(rows[0].title, "Mixes & radio");
        compare(rows[0].items.map(item => item.id), [mix.id, secondMix.id, station.id]);
        compare(viewData.row("mixes-radio", true).items.length, 3, "See all resolves the merged row");

        fakeRecommendationService.homeListeningCards = [station];
        compare(viewData.row("mixes-radio", true).items[0].id, station.id, "The row can start with stations only");
        fakeRecommendationService.homeListeningCards = [];
        verify(!viewData.homeRows.some(row => row.key === "mixes-radio"));
    }
    function test_houseListeningRowKeepsItsTrackingMetadataWhenOrderingItems() {
        fakeRecommendationService.homeSourcePool = {rows:[{key:"mixes-radio",title:"Mixes & radio",
            items:fakeRecommendationService.homeListeningCards.slice().reverse()}]};
        var row = viewData.v1HomeRows[0];
        compare(row.key, "v1:mixes-radio");
        compare(row.sectionId, "mixes-radio");
        compare(row.profileGeneration, viewData.recommendationProfileGeneration());
        verify(row.recommendation);
        compare(row.items.map(item => item.id), ["mix-one", "radio-one"]);
    }
    function test_artistPickerSavesOneOrCancelsWithoutSaving() {
        var picker=pickerFactory.createObject(test);
        verify(picker!==null);
        var done=findChild(picker,"vinylPickerDone");
        verify(done!==null);
        verify(!done.enabled);
        verify(findChild(picker,"vinylPickerCancel").enabled);
        fakeTasteService.draftArtistCount=1;
        verify(done.enabled);
        picker.destroy();
    }
    function test_eachTabRestoresOwnQueryKindSortAndMode() {
        viewData.query="Alpha";viewData.setKind("songs");viewData.sortOrder="year";
        viewData.selectTab("discover");compare(viewData.query,"");verify(viewData.onlineMode);
        viewData.setQuery("Remote");viewData.setKind("artists");viewData.sortOrder="title";
        viewData.selectTab("home");compare(viewData.query,"");verify(!viewData.onlineMode);
        viewData.selectTab("library");compare(viewData.query,"Alpha");compare(viewData.lens.kind,"songs");compare(viewData.sortOrder,"year");verify(!viewData.onlineMode);
        viewData.selectTab("discover");compare(viewData.query,"Remote");compare(viewData.lens.kind,"artists");compare(viewData.sortOrder,"title");verify(viewData.onlineMode);
    }
    function test_remoteResultsNeverReplaceHomeOrLibrary() {
        viewData.selectTab("discover");viewData.setQuery("Remote");viewData.submitSearch();
        fakeSession.onlineArtists=[{id:"remote-artist",name:"Remote Artist"}];fakeSession.onlineAlbums=[album("remote","Remote","youtube-music")];fakeSession.browsing=false;
        compare(viewData.albums[0].id,"remote");
        viewData.selectTab("home");compare(viewData.homeQuickPicks[0].id,"quick-one");
        viewData.selectTab("library");compare(viewData.row("library",false).items.length,2);verify(!viewData.onlineMode);
        compare(viewData.findAlbum("remote").id,"remote");
        viewData.selectTab("discover");compare(viewData.albums[0].id,"remote");
    }
    function test_changedOrClearedQueryDoesNotMislabelPreviousMatches() {
        viewData.selectTab("discover");viewData.query="Remote";viewData.submitSearch();
        fakeSession.onlineAlbums=[album("remote","Remote","youtube-music")];fakeSession.browsing=false;
        compare(viewData.albums.length,1);
        viewData.query="Different";compare(viewData.albums.length,0);
        viewData.query="";compare(viewData.albums.length,0);
        viewData.query="Remote";compare(viewData.albums.length,1);
    }
    function test_cancelledSearchCannotRelabelOldResults() {
        viewData.selectTab("discover");viewData.query="One";viewData.submitSearch();
        fakeSession.onlineAlbums=[album("one","One","youtube-music")];fakeSession.browsing=false;
        viewData.query="Two";viewData.submitSearch();viewData.selectTab("library");
        viewData.selectTab("discover");compare(viewData.query,"Two");compare(viewData.albums.length,0);
    }
    function test_profileResetClearsAllTabState() {
        viewData.query="Alpha";viewData.sortOrder="year";viewData.selectTab("discover");viewData.query="Remote";viewData.setKind("artists");
        fakeSession.profileGeneration++;
        compare(viewData.activeTab,"library");compare(viewData.query,"");compare(viewData.lens.kind,"albums");compare(viewData.sortOrder,"title");
        viewData.selectTab("discover");compare(viewData.query,"");compare(viewData.albums.length,0);compare(viewData.lens.kind,"albums");
    }
    function test_remoteSavedAlbumIsNotLabelledOnDevice() {
        fakeSession.library=[{id:"saved",payload:{album:album("saved","Saved remote","youtube-music"),saved:false}}];
        verify(!viewData.homeRows.some(function(row){return row.title==="Your library";}));
        compare(viewData.visibleLibraryAlbums.length,0,"An unsaved remote album is not a local library entry");
        compare(viewData.carouselSlides[0].title,"Spotlight 1");
    }
    function test_routeSnapshotRestoresOriginalSearchAndResults() {
        viewData.query="Alpha";viewData.selectTab("discover");viewData.query="One";viewData.submitSearch();
        fakeSession.onlineAlbums=[album("one","One","youtube-music")];fakeSession.browsing=false;
        var snapshot=viewData.captureBrowseState();
        viewData.query="Two";viewData.submitSearch();
        fakeSession.onlineAlbums=[album("two","Two","youtube-music")];fakeSession.browsing=false;
        compare(viewData.albums[0].id,"two");
        viewData.restoreBrowseState(snapshot);compare(viewData.query,"One");compare(viewData.albums[0].id,"one");
        viewData.selectTab("library");compare(viewData.query,"Alpha");
    }
    function test_localDiscoverDoesNotBorrowLibraryQuery() {
        viewData.query="Alpha";viewData.selectTab("discover");viewData.setOnlineMode(false);viewData.query="Beta";
        compare(viewData.albums[0].id,"local-b");compare(viewData.row("library",false).items[0].id,"local-a");
        viewData.selectTab("home");compare(viewData.homeQuickPicks[0].id,"quick-one");
        viewData.selectTab("discover");compare(viewData.query,"Beta");verify(!viewData.onlineMode);
    }
    function test_returnToLibraryDoesNotEraseNewDiscoverSearch() {
        viewData.query="Alpha";var libraryRoute=viewData.captureBrowseState();
        viewData.selectTab("discover");viewData.query="Remote";viewData.submitSearch();
        fakeSession.onlineAlbums=[album("remote","Remote","youtube-music")];fakeSession.browsing=false;
        viewData.restoreBrowseState(libraryRoute);compare(viewData.query,"Alpha");
        viewData.selectTab("discover");compare(viewData.query,"Remote");compare(viewData.albums[0].id,"remote");
    }
    function test_homeRecommendationsUseSuppliedServiceData() {
        verify(viewData.canEnterVinyl);
        compare(viewData.homeQuickPicks[0].id,"quick-one");
        compare(viewData.homeListeningCards[0].id,"mix-one");
        verify(viewData.homeRows.some(function(row){return row.key==="taste-artists";}));
        fakeRecommendationService.selectedArtists=fixtureArtists().slice(0,4);
        verify(viewData.canEnterVinyl);
        verify(viewData.homeRows.some(function(row){return row.key==="taste-artists";}));
        fakeRecommendationService.selectedArtists=fixtureArtists();
        verify(viewData.canEnterVinyl);
    }
    function test_artistChoicesNeverBlockAccessOrAutomaticallyOpenPicker() {
        viewData.selectTab("home");
        fakeRecommendationService.selectedArtists=[];
        fakeRecommendationService.onboardingState="unanswered";
        wait(0);
        verify(viewData.canEnterVinyl);
        verify(!viewData.tastePickerOpen);
        compare(fakeRecommendationService.beginTasteEditCalls,0);
        viewData.beginTasteEdit();
        verify(viewData.tastePickerOpen);
        viewData.cancelTasteEdit();
        verify(!viewData.tastePickerOpen);
        for (var count of [1,4,5]) {
            fakeRecommendationService.selectedArtists=fixtureArtists().slice(0,count);
            fakeRecommendationService.onboardingState="answered";
            verify(viewData.canEnterVinyl);
            verify(!viewData.tastePickerOpen);
            viewData.beginTasteEdit();
            verify(viewData.tastePickerOpen);
            viewData.cancelTasteEdit();
            verify(!viewData.tastePickerOpen);
            compare(viewData.picks.length,count);
        }
    }
    function test_yourArtistsSeeAllOpensTasteEditorAndPreservesPicks() {
        viewData.selectTab("home");
        fakeRecommendationService.onboardingState="answered";
        fakeRecommendationService.beginTasteEditCalls=0;
        var saved=JSON.stringify(fakeRecommendationService.selectedArtists);
        viewData.artistSearchText="Bonobo";
        compare(viewData.pickerQuery,"Bonobo","the previous onboarding search is still present before editing");
        var focusRequests=0,listRequests=0;
        var onFocus=function(){focusRequests++;};
        var onList=function(){listRequests++;};
        viewData.artistSearchFocusRequested.connect(onFocus);
        viewData.listRequested.connect(onList);

        verify(viewData.homeRows.some(function(row){return row.key==="taste-artists";}));
        verify(viewData.openList("taste-artists",true));

        compare(fakeRecommendationService.beginTasteEditCalls,1);
        compare(viewData.onboardingState,"editing");
        verify(viewData.tastePickerOpen);
        compare(viewData.pickerQuery,"","a new taste edit starts with the fresh saved-artist suggestion query");
        compare(JSON.stringify(fakeRecommendationService.draftArtists),saved,
            "the existing taste editor starts from the saved artist choices");
        compare(JSON.stringify(fakeRecommendationService.selectedArtists),saved,
            "opening the editor does not mutate saved artist choices");
        compare(focusRequests,1,"the open-list path requests focus for the dedicated artist field");
        compare(listRequests,0,"Your artists See all does not enter the generic list route");

        viewData.artistSearchFocusRequested.disconnect(onFocus);
        viewData.listRequested.disconnect(onList);
    }
    function test_carouselUsesSuppliedItemsAndCapsAtFive() {
        fakeRecommendationService.homeCarouselItems=fixtureCarouselItems(8);
        compare(viewData.carouselSlides.length,5);
        compare(viewData.carouselSlides[0].id,"spotlight-1");
        compare(viewData.carouselSlides[4].id,"spotlight-5");
    }
    function test_resumeCarouselRequiresRecentPlaybackTimestamp() {
        var now=Date.now()+1000;
        viewData.homeNowMs=now;
        fakeSession.playingIndex=0;
        fakeSession.playingTrack={title:"Recent track"};
        fakeSession.playingEdition={artist:"Artist",cover:""};
        fakeSession.duration=180;
        fakeSession.position=30;
        fakeSession.sourceState="paused";
        fakeSession.lastPlaybackAtMs=now-72*3600000;
        compare(viewData.carouselSlides[0].key,"resume","the 72 hour boundary is inclusive");
        compare(viewData.carouselSlides[0].title,"Recent track");
        fakeSession.lastPlaybackAtMs=now-72*3600000-1;
        compare(viewData.carouselSlides[0].key,"spotlight-1","a stale playback timestamp is excluded");
        fakeSession.lastPlaybackAtMs=0;
        compare(viewData.carouselSlides[0].key,"spotlight-1","an absent timestamp cannot create a resume slide");
        fakeSession.lastPlaybackAtMs=now;
        fakeSession.sourceState="ended";
        compare(viewData.carouselSlides[0].key,"spotlight-1","ended playback is not resumable");
    }
}
