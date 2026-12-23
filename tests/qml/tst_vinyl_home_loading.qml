import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id:test
    name:"VinylHomeLoading"
    when:windowShown
    visible:true
    width:1280; height:700
    property var view:null
    property var gateData:null
    Rectangle { id:wallpaper; anchors.fill:parent; color:"#101015" }
    Component { id:shellFactory; Vinyl.VinylHouseShell { width:test.width; height:test.height; backdrop:wallpaper;contentBottomInset:80 } }
    Component {
        id:dataFactory
        QtObject {
            property var session:null
            property var personalLibrary:null
            property var recommendationService:null
            property bool usesRecommendationService:false
            property var heroSlides:[]
            property var crateItems:[]
            property var spinSongs:[]
            property var spinAlbums:[]
            property var spinArtists:[]
            property var v1HomeRows:[]
            property var libraryRows:[]
            property var picks:[{id:"one"},{id:"two"},{id:"three"},{id:"four"},{id:"five"}]
            property var homeRows:[]
            property var coldShelves:[]
            property var shelves:[]
            property var carouselSlides:[]
            property string activeTab:"home"
            property string lensTitle:"Everything"
            property var lens:({kind:"albums",genre:"",decade:"",country:"",language:""})
            property bool catalogueReachable:true
            property bool canEnterVinyl:true
            property int minimumArtistCount:5
            property bool tastePickerOpen:false
            property bool tasteGateLocked:false
            property bool pickerAnswered:true
            property string onboardingState:"answered"
            property int savedArtistCount:5
            property string pickerQuery:""
            property var pickerDraft:[]
            property var savedPicks:[]
            property string artistSearchError:""
            property bool artistSearchLoading:false
            property bool artistSearchHasMore:false
            property bool discoveryLanding:false
            property bool onlineMode:false
            property bool discoveryLoading:false
            property string discoveryError:""
            property bool discoveryCached:false
            property string discoveryFetchedAt:""
            property bool cataloguePagingSupported:true
            property bool searchHasMore:false
            property bool searchLoading:false
            property string searchError:""
            property string homeStatus:"ready"
            property var homeSourcePool:({pendingCount:0})
            property string homeError:""
            property int retryCount:0
            function retryHomeRecommendations(){++retryCount;}
            property var homeListSnapshot:null
            signal listRequested(string key,bool home)
            signal artistSearchFocusRequested()
            function selectTab(tab){activeTab=tab;}
            function artwork(value){return value;}
            function artistOptions(query){return [];}
            function filterOptions(key){return [];}
            function setKind(kind){lens=Object.assign({},lens,{kind:kind});}
            function row(key,home){return {key:key,title:key,items:[]};}
            function listItems(key){return [];}
            function activate(item){}
            function playHomeItem(item){}
            function openHomeItem(item){}
            function saveHomeItem(item){}
            function radioHomeItem(item){}
            function hideHomeItem(item){}
            function pinCrateItem(item,pinned){}
            function feedbackHomeItem(item,action){}
            function beginTasteEdit(){tastePickerOpen=true;}
            function togglePickerArtist(item){}
            function cancelTasteEdit(){tastePickerOpen=false;}
            function skipPicker(){}
            function answerPicker(){}
            function retryArtistSearch(){}
            function loadMoreArtistSearch(){}
            function openList(key,home){listRequested(key,home);}
        }
    }
    function initTestCase(){
        // Start before Home has ever presented content, with the picker owning the screen.
        gateData=dataFactory.createObject(test,{homeStatus:"loading",tastePickerOpen:true});
        view=shellFactory.createObject(test,{worldData:gateData,runtimeReady:true,hostReady:true});
        verify(view!==null); verify(waitForRendering(view));
    }
    function cleanupTestCase(){view.destroy();gateData.destroy();wait(0);}
    function test_03_unansweredHomeShowsPublicCardsWithoutTastePrompt() {
        const artist={id:"chart-artist",kind:"artists",title:"Top artist",cover:""};
        const album={id:"chart-album",kind:"albums",title:"New release",cover:""};
        const cold=dataFactory.createObject(test, {savedArtistCount:0,pickerAnswered:false,
            onboardingState:"unanswered",picks:[],crateItems:[album,artist],spinArtists:[artist]});
        const shell=createTemporaryObject(shellFactory,test,{worldData:cold,runtimeReady:true,hostReady:true});
        try {
            verify(shell);
            const crate=findChild(shell,"vinylCrate"), spin=findChild(shell,"vinylSpin");
            tryCompare(crate,"count",2);
            verify(crate.visible);
            compare(findChild(crate,"vinylCrateTasteSetup"),null);
            verify(!findChild(shell,"vinylTastePicker").visible);
            function hasPicksPrompt(item) {
                return item.text === "Your picks will grow as you listen."
                    || Array.from(item.children || []).some(hasPicksPrompt);
            }
            verify(!hasPicksPrompt(findChild(shell,"vinylHome")));
            cold.v1HomeRows=[{key:"v1:new-from-your-artists",homeKey:"new-from-your-artists",
                title:"New releases",items:[album]}];
            spin.view="artists";
            tryCompare(spin,"visible",true);
            tryVerify(function(){return spin.items.length===1 && spin.items[0].id===artist.id;});
            const shelf=findChild(shell,"vinylHomeRow_new-from-your-artists");
            tryCompare(shelf,"visible",true);
        } finally { if(shell) shell.destroy(); cold.destroy(); }
    }
    function test_00_homeLoadingEndsWhenContentArrives() {
        var loading=findChild(view,"vinylHomeLoading"),bar=findChild(view,"vinylHomeLoadingBar");
        verify(loading!==null); verify(bar!==null); verify(!loading.visible);
        gateData.tastePickerOpen=true; gateData.homeStatus="loading";
        verify(!loading.visible,"The artist picker owns the screen until Save");
        gateData.tastePickerOpen=false; tryCompare(loading,"visible",true);
        verify(bar.indeterminate,"Provider work has no honest percentage");
        verify(!findChild(view,"vinylCrate").visible);
        verify(!findChild(view,"vinylSpin").visible);
        verify(!findChild(view,"vinylFlowTabs").visible);
        verify(!findChild(view,"vinylHome").visible,"An empty Home must not appear underneath the loading view");
        gateData.crateItems=[{id:"ready-album",kind:"albums",title:"Ready album",artist:"Artist",cover:""}];
        gateData.homeSourcePool={pendingCount:3};
        compare(gateData.homeStatus,"loading");
        verify(loading.visible && bar.indeterminate,"Home waits for the carousel instead of being pushed down by it");
        verify(!findChild(view,"vinylCrate").visible);
        gateData.heroSlides=[{kind:"topAlbum",item:gateData.crateItems[0],sideItems:[]}];
        verify(!loading.visible,"The carousel brings Home with it, even during other provider work");
        verify(findChild(view,"vinylHero").visible);
        verify(findChild(view,"vinylCrate").visible);
        verify(findChild(view,"vinylSpin").visible);
        gateData.crateItems=[]; gateData.heroSlides=[];
        gateData.homeStatus="loading"; loading.heroWaitMs=50;
        gateData.crateItems=[{id:"ready-album",kind:"albums",title:"Ready album",artist:"Artist",cover:""}];
        verify(loading.visible);
        tryCompare(loading,"visible",false,2000,"A carousel that never comes must not hold Home");
        verify(!findChild(view,"vinylHero").visible && findChild(view,"vinylCrate").visible);
        loading.heroWaitMs=8000;
        gateData.crateItems=[]; gateData.homeStatus="error";
        verify(loading.visible,"A failed catalogue needs a dedicated failure view");
        verify(!bar.indeterminate && !bar.spinning,"A failed provider must not leave the record spinning");
        compare(findChild(view,"vinylHomeLoadingMessage").text,"","a failed load shows no sentence; the Retry control is its state");
        gateData.homeStatus="loading"; view.setTab("library"); verify(!loading.visible);
        view.setTab("home"); verify(loading.visible);
        gateData.crateItems=[{id:"ready-album",kind:"albums",title:"Ready album",artist:"Artist",cover:""}]; gateData.homeStatus="ready";
    }
    function source(path) {
        var request = new XMLHttpRequest();
        request.open("GET", Qt.resolvedUrl("../../qml/" + path), false);
        request.send();
        verify(request.responseText.length > 0, "Read production " + path);
        return request.responseText;
    }
    function makeHostLoading() {
        // Main's data and native services are not linked by the QML runner.
        // Execute its actual Loader presentation bindings with controlled states.
        var main = source("Main.qml");
        var start = main.indexOf("readonly property bool continuousVinylLoading:");
        var end = main.indexOf("// Pass the initial activation state", start);
        verify(start >= 0 && end > start, "Find Main's production loading presentation");
        return Qt.createQmlObject('import QtQuick; import "../../qml"; Item {\n'
            + 'component ShellLoadingText: Text {}\n'
            + 'id: worldLoader; property string mode: "Vinyl"; property int status: Loader.Loading; property Item item;\n'
            + 'QtObject { id: win; property bool androidHost: false; property bool phonePreviewActive: false; property bool televisionMode: false; property bool reducedMotion: false;'
            + 'property var pendingVinylResume: null; function hasPendingVinylResume() { return !!pendingVinylResume; }'
            + 'function hasPendingUniverseVinyl() { return false; } }\n'
            + 'property alias pendingVinylResume: win.pendingVinylResume; property alias androidHost: win.androidHost;\n'
            + 'QtObject { id: boot; property bool visible: false } property alias bootVisible: boot.visible;\n'
            + 'QtObject { id: phoneShell; property bool nativeAndroid: win.androidHost }\n'
            + 'QtObject { id: topbar; property real implicitHeight: 56 }\n'
            + main.slice(start, end) + '\n}', test, "hostLoadingUnderTest.qml");
    }
    function test_worldOpeningArtwork() {
        var host = makeHostLoading();
        try {
            host.width = 390;
            host.height = 785;
            host.androidHost = true;
            host.status = Loader.Ready;
            verify(!findChild(host, "worldOpeningArt_Vinyl").active);
            for (var mode of ["Tankoban", "Theatre", "Biblio"]) {
                host.mode = mode;
                var art = findChild(host, "worldOpeningArt_" + mode);
                verify(!art.active, "Ready world must stay instant");
                host.status = Loader.Loading;
                verify(art.item);
                compare(art.item.sceneIndex, {Tankoban:1, Theatre:2, Biblio:3}[mode]);
                verify(art.width * art.scale <= host.width);
                host.visible = false;
                verify(!art.item);
                host.bootVisible = true;
                host.visible = true;
                verify(!art.item);
                host.bootVisible = false;
                verify(art.item);
                host.status = Loader.Error;
                verify(!art.item);
                host.status = Loader.Ready;
                verify(!art.item);
            }
        } finally { host.destroy(); }
    }
    function test_01_refreshKeepsContent() {
        var loading=findChild(view,"vinylHomeLoading");
        var album={id:"ready-album",kind:"albums",title:"Ready album",artist:"Artist",cover:""};
        gateData.homeStatus="ready"; gateData.homeSourcePool={pendingCount:0};
        gateData.crateItems=[album];
        gateData.heroSlides=[{kind:"topAlbum",item:album,sideItems:[]}];
        gateData.v1HomeRows=[{key:"v1:albums-for-you",homeKey:"albums-for-you",title:"For you",items:[album]}];
        verify(waitForRendering(view));
        verify(!loading.visible);
        view.pageFlickable.contentY=100;
        var scrollY=view.pageFlickable.contentY;
        verify(scrollY>0);
        function verifyContent() {
            verify(!loading.visible,"Refresh must not replace existing content with loading or failure");
            for(var name of ["vinylHero","vinylCrate","vinylSpin","vinylFlowTabs","vinylHome","vinylHomeRow_albums-for-you"])
                verify(findChild(view,name).visible,name+" must stay visible during refresh");
            compare(view.pageFlickable.contentY,scrollY,"Refresh must preserve Home scroll position");
        }
        gateData.homeStatus="loading";
        verifyContent();
        gateData.homeStatus="idle";
        verifyContent();
        gateData.homeStatus="ready"; gateData.homeSourcePool={pendingCount:2};
        verifyContent();
        gateData.homeSourcePool={pendingCount:0}; gateData.homeStatus="error";
        verifyContent();
        gateData.tastePickerOpen=true; gateData.homeStatus="loading";
        gateData.tastePickerOpen=false;
        verifyContent();
        // Each source independently counts as content; empty rows do not.
        gateData.crateItems=[]; gateData.heroSlides=[];
        verify(!loading.visible,"A populated Home row keeps Home visible");
        gateData.v1HomeRows=[{key:"v1:albums-for-you",homeKey:"albums-for-you",title:"For you",items:[]}];
        gateData.homeStatus="loading";
        tryCompare(loading,"visible",true);
        gateData.crateItems=[album];
        verify(loading.visible,"A new first load waits for the carousel again");
        gateData.heroSlides=[{kind:"topAlbum",item:album,sideItems:[]}];
        verify(!loading.visible,"Home can reappear before first-load work ends");
        gateData.homeStatus="ready"; gateData.homeSourcePool={pendingCount:0};
        tryCompare(loading,"visible",false);
        verify(waitForRendering(view));
        // A replacement with cards is ready to show during its own refresh.
        var replacement=dataFactory.createObject(test,{homeStatus:"loading",crateItems:[album]});
        try {
            view.worldData=replacement;
            tryCompare(loading,"visible",false);
            replacement.homeStatus="ready";
            tryCompare(loading,"visible",false);
            replacement.homeStatus="loading";
            verify(!loading.visible,"The replacement world stays visible during refresh");
        } finally {
            view.worldData=gateData;
            replacement.destroy();
        }
        gateData.heroSlides=[]; gateData.v1HomeRows=[];
        gateData.homeStatus="ready"; gateData.homeSourcePool={pendingCount:0};
        view.pageFlickable.contentY=0;
    }
    function test_02_oneLoader() {
        var host = makeHostLoading();
        var data = dataFactory.createObject(test, {homeStatus:"loading"});
        var shell;
        try {
            host.width = test.width;
            host.height = test.height;
            for (var child of host.children)
                verify(!(child.visible && child.text === "Loading Vinyl…"),
                       "The shell must never present a separate Loading Vinyl message on desktop");
            var message = findChild(host, "vinylHomeLoadingMessage");
            var bar = findChild(host, "vinylHomeLoadingBar");
            verify(message && message.visible && bar && bar.visible && bar.indeterminate);
            shell = shellFactory.createObject(test, {worldData:data, contentBottomInset:0});
            verify(shell);
            var localMessage = findChild(shell, "vinylHomeLoadingMessage");
            var localBar = findChild(shell, "vinylHomeLoadingBar");
            function geometry(item) {
                var point = item.mapToItem(host, 0, 0);
                return [point.x, point.y, item.width, item.height];
            }
            verify(waitForRendering(shell));
            var messageBefore = geometry(message), barBefore = geometry(bar);
            compare(messageBefore, geometry(localMessage));
            compare(barBefore, geometry(localBar));
            compare(message.text, localMessage.text);
            compare(message.color, localMessage.color);
            compare(message.font.pixelSize, localMessage.font.pixelSize);
            compare(bar.labelColor, localBar.labelColor);

            shell.hostedHomeLoading = true;
            host.item = shell;
            host.status = Loader.Ready;
            verify(waitForRendering(shell));
            verify(message.visible && bar.visible && bar.indeterminate);
            verify(!localMessage.visible && !localBar.visible);
            compare(messageBefore, geometry(message));
            compare(barBefore, geometry(bar));

            host.pendingVinylResume = {entry:{title:"Test song"}};
            verify(!message.visible && !bar.visible);
            verify(host.children.some(child => child.visible && child.text === "Opening Test song…"));
            host.pendingVinylResume = null;
            data.homeStatus = "error";
            verify(!message.visible && localMessage.visible && !localBar.spinning);
            compare(localMessage.text, "");
            var retry = localMessage.parent.children.find(child => child.label === "Retry");
            verify(retry && retry.visible);
            retry.triggered();
            compare(data.retryCount, 1);
            data.crateItems = [{id:"ready-album",kind:"albums",title:"Ready album",cover:""}];
            data.homeStatus = "ready";
            verify(!message.visible && !localMessage.visible);

            host.androidHost = true;
            host.status = Loader.Loading;
            verify(host.children.some(child => child.visible && child.text === "Loading Vinyl…"));
        } finally {
            host.destroy();
            if (shell) shell.destroy();
            wait(0);
            data.destroy();
        }
    }

    function test_blackWallForBrowseOnly() {
        // Exercise the production host wall and route bindings without the native audio module.
        var main = source("Main.qml");
        var runtime = source("vinyl/VinylRuntime.qml");
        var wallpaper = /    Rectangle \{\s*id: vinylWall\b[^]*?\n    \}/.exec(main);
        var route = /    readonly property bool detailPage:[^]*?(?=\r?\n    readonly property bool discoverOnlineMode:)/.exec(runtime);
        var browse = /    readonly property Item browseBackdrop:[^\r\n]+/.exec(runtime);
        var artwork = /    VinylBackdrop \{id:vinylBackdrop;[^\r\n]+/.exec(runtime);
        verify(wallpaper && route && browse && artwork);
        var albumArt = Qt.resolvedUrl("../../tests/fixtures/vinyl-generated-art/artist-media/eminem-early.jpg");
        var songArt = Qt.resolvedUrl("../../tests/fixtures/vinyl-generated-art/artist-media/eminem-hood.jpg");
        var fixture = Qt.createQmlObject(`import QtQuick; import "../../qml"; import "../../qml/vinyl";
            Item {
                id: root
                property string page: "home"
                property bool canEnterVinyl: true
                property bool openingAlbum: false
                property Item browseShell: null
                readonly property Item detailView: page === "artist" ? artist : page === "album" ? album : page === "song" ? song : null
                readonly property bool fullWindowDetail: ["artist", "album", "song"].includes(page)
                property bool searchOpen: false
                property Item backdrop: wall
                property Item blackBrowseBackdrop: vinylWall
                property alias world: worldStack.current
                Theme { id: theme }
                QtObject { id: win; property Item vinylWorld: root }
                QtObject { id: worldStack; property string current: "Vinyl" }
                Item { id: artist; property Item portraitBackdrop: portrait }
                Item { id: album }
                Item { id: portrait; objectName: "portraitBackdrop" }
                Item { id: song; property var pageData: ({playingEdition:{cover:"${songArt}"}}) }
                QtObject { id: session; property var shownEdition: ({cover:"${albumArt}"}) }
                Item { id: dockScene; anchors.fill: parent }
                Item { id: wall; objectName: "userWallpaper"; parent: dockScene }
                ${wallpaper[0]}
                ${browse[0]}
                ${route[0]}
                ${artwork[0]}
            }`, test, "vinylBackdropUnderTest.qml");
        try {
            var wall = findChild(fixture, "vinylBrowseWall");
            verify(wall.visible);
            compare(wall.color, "#000000");
            for (var page of ["home", "discover", "library", "songs", "albums", "artists"]) {
                fixture.page = page;
                compare(fixture.chromeBackdrop, wall, page);
                verify(wall.visible);
            }
            fixture.page = "artist";
            compare(fixture.chromeBackdrop.objectName, "portraitBackdrop");
            verify(!wall.visible);
            for (var detail of ["album", "song"]) {
                fixture.page = detail;
                verify(!wall.visible);
                compare(fixture.chromeBackdrop.objectName, "vinylBackdrop");
                compare(fixture.chromeBackdrop.source.toString(), (detail === "album" ? albumArt : songArt).toString());
            }
            fixture.searchOpen = true;
            verify(wall.visible, "Vinyl Search keeps the black backing when opened from a detail page");
            fixture.searchOpen = false;
            fixture.world = "Theatre";
            verify(!wall.visible && fixture.backdrop.visible);
            fixture.world = "Vinyl";
            fixture.page = "home";
            verify(wall.visible);
            compare(fixture.chromeBackdrop, wall);
        } finally {
            fixture.destroy();
        }
    }

    function test_houseSpacing() {
        var album = {id:"spacing-album",kind:"albums",title:"Album",artist:"Artist",cover:""};
        var song = {id:"spacing-song",kind:"songs",title:"Song",artist:"Artist",cover:""};
        var data = createTemporaryObject(dataFactory,test,{
            homeStatus:"ready",crateItems:[album],spinSongs:[song],
            heroSlides:[{kind:"topAlbum",item:album,sideItems:[]}],
            v1HomeRows:[
                {key:"v1:new-from-your-artists",homeKey:"new-from-your-artists",kind:"albums",title:"New",items:[album]},
                {key:"v1:albums-for-you",homeKey:"albums-for-you",kind:"albums",title:"For you",items:[album]}
            ]
        });
        verify(data);
        var shell = createTemporaryObject(shellFactory,test,{
            worldData:data,runtimeReady:true,hostReady:true,width:1280,height:900
        });
        verify(shell);
        var hero=findChild(shell,"vinylHero"), tabs=findChild(shell,"vinylFlowTabs");
        var crate=findChild(shell,"vinylCrate"), spin=findChild(shell,"vinylSpin");
        var first=findChild(shell,"vinylHomeRow_new-from-your-artists");
        var second=findChild(shell,"vinylHomeRow_albums-for-you");
        verify(hero && tabs && crate && spin && first && second);
        function gap(a,b) {
            return b.mapToItem(shell,0,0).y-a.mapToItem(shell,0,a.height).y;
        }
        function checkGaps(intro,firstRow,rowGap) {
            shell.finishPageLayout();
            tryVerify(function(){return hero.visible && tabs.visible && crate.visible
                && spin.visible && first.visible && second.visible;});
            compare(gap(hero,tabs),intro,"hero to tabs");
            compare(gap(tabs,crate),firstRow,"tabs to Crate");
            compare(gap(crate,spin),rowGap,"Crate to Spin");
            compare(gap(spin,first),rowGap,"Spin to first body shelf");
            compare(gap(first,second),rowGap,"consecutive body shelves");
        }
        checkGaps(36,36,46);
        shell.height=720;
        checkGaps(36,36,46); // Hemanth's 1280x720 screen gets the mock's gaps too
        shell.width=390;
        shell.height=900;
        compare(shell.layoutClass,"compact-phone");
        checkGaps(30,30,30);
    }
}
