import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylMusicDiscover"
    width: 1280; height: 800
    visible: true
    when: windowShown
    QtObject {
        id: source
        property int serial: 0
        property var calls: []
        property var cancelled: []
        signal completed(string lane, int id, var data, string error)
        signal profileLeaving()
        signal shuttingDown()
        function request(lane,operation,value,options) {
            var id=++serial;calls=calls.concat([{id:id,lane:lane,operation:operation,value:value,options:options}]);return id;
        }
        function cancel(lane) {cancelled=cancelled.concat([lane]);}
    }
    QtObject {
        id: session
        property var source: source
        property bool profileActive: true
        property bool shuttingDown: false
        property int profileGeneration: 1
    }
    QtObject {
        id: world
        property var session: session
        property var activated: null
        function activate(item) {activated=item;}
    }
    Item {id: wallpaper}
    Flickable {id: flick;width:1200;height:700;contentWidth:width;contentHeight:page ? page.implicitHeight : 0}
    Component {
        id: factory
        Vinyl.VinylDiscoverPage {width:1200;worldData:world;backdrop:wallpaper;pageFlick:flick;active:false}
    }
    Component {
        id: cacheProbe
        Image { visible: false; cache: true; fillMode: Image.PreserveAspectCrop }
    }
    property var page
    property var browser
    function init() {
        source.calls=[];source.cancelled=[];world.activated=null;
        flick.contentY=0;
        page=createTemporaryObject(factory,test);verify(page!==null);
        browser=findChild(page,"vinylDiscoverBrowser");verify(browser!==null);
        page.active=true;
        tryVerify(function(){return source.calls.length>0;});
    }
    function last() {return source.calls[source.calls.length-1];}
    function reply(request,items,cursor,stale) {
        source.completed(request.lane,request.id,{version:1,kind:request.value,source:request.options.catalogueSource,
            list:request.options.list,genre:request.options.genre,items:items,nextCursor:cursor || {},complete:!cursor,
            fetchedAt:"2026-11-04",stale:!!stale},"");
    }
    function entry(id,provider,cover) {
        return {id:id,kind:"songs",catalogueCard:true,title:"Catalogue song",artist:"Artist",
            source:provider || "kworb",cover:cover===undefined ? "fixture.svg" : cover};
    }
    function filterPicker() {
        return findChild(browser,"discoverFilterPicker");
    }
    function pickGenre(key) {
        var picker=filterPicker();verify(picker!==null);
        var encoded=key==="all" ? "" : "Genre|"+key;
        var index=picker.options.findIndex(option=>option.key===encoded);
        verify(index>=0,key+" must be offered by FILTER");
        picker.choose(index);
    }
    function pickList(key) {
        var index=browser.sourceCatalogs.findIndex(choice=>choice.key===key);
        verify(index>=0,key+" must be offered by the title picker");
        browser.chooseCatalog(index);
    }
    function categoryAction(trigger) {
        var action = trigger.parent.children.find(child => child.accessibleName === "Choose category");
        verify(action !== undefined && action !== null);
        return action;
    }
    function test_mouse_category_choose_no_focus() {
        var trigger = findChild(browser, "vinylDiscoverCategoryPicker");
        verify(trigger !== null && trigger.visible && trigger.enabled);
        var action = categoryAction(trigger);
        mouseClick(trigger);
        tryCompare(browser, "catalogMenuOpen", true);
        var menu = findChild(browser, "discoverCatalogMenu");
        var list = menu.children.find(child => child instanceof ListView);
        tryCompare(list, "activeFocus", true);
        var weekly = findChild(menu, "vinylDiscoverCategory_chartWeek");
        verify(weekly !== null && weekly.visible);
        mouseClick(weekly);
        tryCompare(browser, "catalogMenuOpen", false);
        compare(last().options.list, "chartWeek");
        wait(50); // Allow the queued focus restoration to execute.
        compare(action.activeFocus, false, "Mouse choice must not restore keyboard focus to the category action");
    }
    function test_mouse_category_outside_close_no_focus() {
        var trigger = findChild(browser, "vinylDiscoverCategoryPicker");
        verify(trigger !== null && trigger.visible && trigger.enabled);
        var action = categoryAction(trigger);
        mouseClick(trigger);
        tryCompare(browser, "catalogMenuOpen", true);
        var menu = findChild(browser, "discoverCatalogMenu");
        var list = menu.children.find(child => child instanceof ListView);
        tryCompare(list, "activeFocus", true);
        mouseClick(browser, 20, 20);
        tryCompare(browser, "catalogMenuOpen", false);
        wait(50);
        compare(action.activeFocus, false);
    }
    function test_keyboard_category_escape_restores_focus() {
        var trigger = findChild(browser, "vinylDiscoverCategoryPicker");
        verify(trigger !== null && trigger.visible && trigger.enabled);
        var action = categoryAction(trigger);
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(browser, "catalogMenuOpen", true);
        var menu = findChild(browser, "discoverCatalogMenu");
        var list = menu.children.find(child => child instanceof ListView);
        tryCompare(list, "activeFocus", true);
        keyClick(Qt.Key_Escape);
        tryCompare(browser, "catalogMenuOpen", false);
        tryCompare(action, "activeFocus", true);
    }
    function test_keyboard_category_choose_restores_focus() {
        var action = categoryAction(findChild(browser, "vinylDiscoverCategoryPicker"));
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(browser, "catalogMenuOpen", true);
        var menu = findChild(browser, "discoverCatalogMenu");
        var list = menu.children.find(child => child instanceof ListView);
        tryCompare(list, "activeFocus", true);
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        tryCompare(browser, "catalogMenuOpen", false);
        compare(last().options.list, "new");
        tryCompare(action, "activeFocus", true);
    }
    function filterPart(suffix) {
        var name = "vinylDiscoverFilterPicker" + suffix;
        var part = findChild(filterPicker(), name) || findChild(test, name);
        verify(part !== null && part !== undefined, name);
        return part;
    }
    function openFilterWithMouse() {
        var action = filterPart("Action");
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        mouseClick(filterPart("Pill"));
        tryCompare(filterPicker(), "open", true);
        var list = filterPart("List");
        tryCompare(list, "activeFocus", true);
        return list;
    }
    function test_mouse_filter_choose_no_focus() {
        var list = openFilterWithMouse();
        var index = filterPicker().options.findIndex(option => option.key === "Genre|pop");
        verify(index >= 0);
        tryVerify(() => list.itemAtIndex(index) !== null);
        mouseClick(list.itemAtIndex(index));
        tryCompare(filterPicker(), "open", false);
        compare(last().options.genre, "pop");
        wait(50);
        compare(filterPart("Action").activeFocus, false);
    }
    function test_mouse_filter_outside_close_no_focus() {
        openFilterWithMouse();
        mouseClick(browser, 20, 20);
        tryCompare(filterPicker(), "open", false);
        compare(last().options.genre, "all");
        wait(50);
        compare(filterPart("Action").activeFocus, false);
    }
    function test_keyboard_filter_escape_restores_focus() {
        var action = filterPart("Action");
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(filterPicker(), "open", true);
        tryCompare(filterPart("List"), "activeFocus", true);
        keyClick(Qt.Key_Escape);
        tryCompare(filterPicker(), "open", false);
        tryCompare(action, "activeFocus", true);
    }
    function test_keyboard_filter_choose_restores_focus() {
        var action = filterPart("Action");
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        keyClick(Qt.Key_Return);
        tryCompare(filterPicker(), "open", true);
        tryCompare(filterPart("List"), "activeFocus", true);
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Return);
        tryCompare(filterPicker(), "open", false);
        compare(last().options.genre, "pop");
        tryCompare(action, "activeFocus", true);
    }
    function test_mouse_filter_clear_no_focus() {
        pickGenre("pop");
        var action = filterPart("Action");
        action.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(action, "activeFocus", true);
        var pill = filterPart("Pill");
        mouseClick(pill, pill.width - 14, pill.height / 2);
        compare(last().options.genre, "all");
        wait(50);
        compare(action.activeFocus, false);
    }
    function test_one_source_and_raw_activation() {
        compare(browser.posterVisualProfile,"gallery");compare(browser.currentType,"songs");
        verify(findChild(browser,"vinylDiscoverWall").reuseItems);
        compare(browser.sources.length,1,"Discover must have exactly one source");
        compare(browser.currentSource,"Vinyl");
        compare(last().operation,"browseCatalogue");compare(last().options.catalogueSource,"vinyl");
        compare(last().options.list,"popular");verify(last().options.preferYoutube);compare(last().options.pageSize,50);
        reply(last(),[entry("one"),entry("two","youtube-music")]);compare(page.items.length,2);verify(browser.exhausted);
        compare(source.calls.length,1);compare(world.activated,null);
        browser.itemOpenRequested(page.items[0]);compare(world.activated.id,"one");verify(world.activated.catalogueCard);
        compare(world.activated.source,"kworb");
    }
    function test_widget_faces_and_caption_geometry() {
        var first=entry("known","kworb","");
        first.artist="Singer";
        first.hints={album:"Debut"};
        var second=entry("unknown","kworb","");
        second.artist="Other singer";
        reply(last(),[first,second]);
        tryVerify(function(){return findChild(browser,"discoverCard_known")!==null;});
        tryVerify(function(){
            var widget=findChild(browser,"discoverCard_known_widget");
            return widget!==null && widget instanceof Vinyl.VinylItemCard;
        },2000,"Discover must use the VinylItemCard widget face");
        var song=findChild(browser,"discoverCard_known_widget");
        compare(song.width, 196);
        tryCompare(song, "implicitHeight", 251);
        compare(song.height, 251);
        compare(findChild(song, song.objectName + "_captionTitle").text, first.title);
        const songDetail = findChild(song, song.objectName + "_captionDetail");
        compare(songDetail.text, "Singer");
        compare(songDetail.style, Text.Raised);
        var wall = findChild(browser, "vinylDiscoverWall");
        compare(wall.cellHeight, song.height + wall.gapY);
        compare(findChild(song,"vinylArtworkImage").status,Image.Null);
        verify(findChild(song,"vinylArtworkPlaceholder").visible);
        tryVerify(function(){return findChild(browser,"discoverCard_unknown_widget")!==null;});
        var other=findChild(browser,"discoverCard_unknown_widget");
        compare(findChild(other, other.objectName + "_captionDetail").text, "Other singer");
        mouseClick(song,song.width/2,song.width/2);
        tryVerify(function(){return world.activated && world.activated.id==="known";});
        keyClick(Qt.Key_Right);
        tryCompare(other, "keyboardFocused", true);
        compare(findChild(other, other.objectName + "_artRing").border.color, "#f0c44a");
        keyClick(Qt.Key_Return);
        tryVerify(function(){return world.activated && world.activated.id==="unknown";});

        browser.selectType("albums");
        var album=entry("album","kworb","");
        album.kind="albums";album.artist="Band";
        reply(last(),[album]);
        tryVerify(function(){return findChild(browser,"discoverCard_album_widget")!==null;});
        var jewel=findChild(browser,"discoverCard_album_widget");
        verify(jewel!==null && jewel instanceof Vinyl.VinylItemCard);
        const albumDetail = findChild(jewel, jewel.objectName + "_captionDetail");
        compare(albumDetail.text, "Band");
        compare(albumDetail.style, Text.Raised);
        compare(findChild(jewel, jewel.objectName + "_captionTitle").horizontalAlignment, Text.AlignLeft);
        compare(albumDetail.horizontalAlignment, Text.AlignLeft);
        compare(albumDetail.styleColor.toString(), Qt.rgba(0, 0, 0, 0.55).toString());
        compare(wall.cellHeight, jewel.width + 55 + wall.gapY);
        compare(findChild(jewel,"vinylArtworkImage").status, Image.Null);
        verify(findChild(jewel,"vinylArtworkPlaceholder").visible);

        browser.selectType("artists");
        var artist=entry("artist","kworb","");
        artist.kind="artists";artist.title="Band Name";artist.artist=artist.title;
        reply(last(),[artist]);
        tryVerify(function(){return findChild(browser,"discoverCard_artist_widget")!==null;});
        var record=findChild(browser,"discoverCard_artist_widget");
        verify(record!==null && record instanceof Vinyl.VinylItemCard);
        const artistDetail = findChild(record, record.objectName + "_captionDetail");
        compare(record.captionDetail, "");
        compare(artistDetail.text, "");
        verify(!artistDetail.visible);
        compare(record.height, 251);
        compare(wall.cellHeight, record.height + wall.gapY);
        var fallback=findChild(record,"vinylArtworkFallback");
        verify(fallback.visible);
        compare(fallback.border.width,0);
        compare(fallback.radius,fallback.width/2);
        var initials=findChild(record,"vinylArtistInitials");
        verify(initials.visible);compare(initials.text,"BN");
        var edge=findChild(record,"vinylPortraitEdge");
        verify(edge.visible);compare(edge.radius,fallback.radius);compare(edge.border.width,1);

        const artistTitle = findChild(record, record.objectName + "_captionTitle");
        record.showArtistKindLabel = true;
        verify(artistDetail.visible);
        const hint = findChild(record, "vinylTileHint");
        const centerX = fallback.mapToItem(record, fallback.width / 2, 0).x;
        for (const focused of [false, true]) {
            record.keyboardFocused = focused;
            compare(hint.active, focused);
            for (const line of [artistTitle, artistDetail]) {
                compare(line.horizontalAlignment, Text.AlignHCenter);
                fuzzyCompare(line.mapToItem(record, line.width / 2, 0).x, centerX, 1);
                compare(line.elide, Text.ElideRight);
            }
        }
        verify(artistDetail.width < artistTitle.width, "the hint reserves room without shifting the detail");
    }
    function test_artist_scroll_back_keeps_last_good_portrait() {
        page.parent=flick.contentItem;
        browser.selectType("artists");
        var cover=String(Qt.resolvedUrl("../../assets/wallpaper/cold-ripple.jpg"));
        var wall=findChild(browser,"vinylDiscoverWall");
        var rowIndex=wall.columnCount+1; // Not the current item, which the grid keeps alive.
        var items=[];
        for(var i=0;i<50;i++) {
            var item=entry("artist-"+i,"kworb",i===rowIndex ? cover : "");
            item.kind="artists";item.title="Artist "+i;item.artist=item.title;
            items.push(item);
        }
        reply(last(),items);
        tryVerify(() => wall.itemAtIndex(rowIndex) !== null);
        var first=wall.itemAtIndex(rowIndex);
        var image=findChild(first,"vinylArtworkImage");
        tryCompare(image,"status",Image.Ready);
        var decodeSize=image.sourceSize;
        verify(!findChild(first,"vinylArtistInitials").visible);
        var count=source.calls.length;

        // Force pooling and reuse, and prove a blank artist never inherits the old pixels.
        flick.contentY=wall.cellHeight*6;
        tryVerify(() => wall.itemAtIndex(rowIndex) === null);
        flick.contentY+=wall.cellHeight;
        tryVerify(function() {
            for (var j=rowIndex+1;j<items.length;++j) {
                if(wall.itemAtIndex(j)===first) return true;
            }
            return false;
        },2000,"The originally loaded delegate must be reused for another artist");
        compare(image.status,Image.Null);
        verify(findChild(first,"vinylArtistInitials").visible);

        // Exceed Qt's unreferenced pixmap cache with distinct local URLs.
        // An asynchronous request for a still-pinned pixmap is Ready immediately.
        var pressure=createTemporaryObject(cacheProbe,test,{sourceSize:decodeSize});
        var pressureCover=String(Qt.resolvedUrl("../../qml/vinyl/assets/record-ring.svg"));
        for(var k=0;k<48;k++) {
            pressure.source=pressureCover+"#"+k;
            compare(pressure.status,Image.Ready);
        }
        var probe=createTemporaryObject(cacheProbe,test,{source:cover,sourceSize:decodeSize,asynchronous:true});
        compare(probe.status,Image.Ready,"The offscreen artist's decode must survive cache pressure");
        probe.source="";

        // Simulate a catalogue refresh with no art for this ID. The remembered
        // source can still draw from the pinned decode; it must not re-resolve.
        browser.items=browser.items.map((row,j) => j===rowIndex
            ? Object.assign({},row,{cover:"",raw:Object.assign({},row.raw,{cover:""})}) : row);
        flick.contentY=0;
        tryVerify(() => wall.itemAtIndex(rowIndex) !== null);
        var returning=wall.itemAtIndex(rowIndex);
        var restored=findChild(returning,"vinylArtworkImage");
        compare(restored.status,Image.Ready);
        compare(String(restored.source),cover);
        verify(!findChild(returning,"vinylArtistInitials").visible);
        compare(source.calls.length,count);
    }
    function test_filter_offers_genre_only() {
        var row=findChild(browser,"discoverFilterLabel").parent;
        var pickers=row.children.filter(child=>typeof child.choose==="function");
        compare(pickers.length,1,"Discover must have one FILTER pill");
        var genre=filterPicker();
        verify(genre!==null && genre.visible);
        verify(!genre.options.some(choice=>choice.header==="List"
            || (choice.key || "").startsWith("List|")),"FILTER must not contain a List section or choices");
        compare(genre.label,"Genre");
        compare(genre.options.map(choice=>choice.text),["All","Pop","Rock","Hip-hop","R&B","Indie",
            "Electronic","Dance","Metal","Jazz","Classical","Soul","Folk","Punk","Alternative",
            "K-pop","J-pop","Latin","Reggae","Blues","Country","Soundtrack","Lo-fi","Ambient"]);
        compare(genre.current.text,"All");
    }
    function test_title_menu_selects_list_and_preserves_genre_per_kind() {
        var title=findChild(browser,"vinylDiscoverHeadingTitle");
        var byline=findChild(browser,"vinylDiscoverHeadingProvider");
        compare(title.text,"Vinyl");compare(byline.text,"Popular");
        pickList("chartWeek");compare(byline.text,"This week");
        pickGenre("metal");compare(last().options.list,"chartWeek");compare(last().options.genre,"metal");
        var trigger=findChild(browser,"vinylDiscoverCategoryPicker");
        verify(trigger.visible && trigger.enabled);
        mouseClick(trigger);
        tryCompare(browser,"catalogMenuOpen",true);
        var menu=findChild(browser,"discoverCatalogMenu");
        verify(menu.visible);
        var list=menu.children.find(child=>child instanceof ListView);
        compare(list.model.map(choice=>choice.text),["This week","Popular","New"]);
        tryCompare(list,"activeFocus",true);
        compare(list.currentIndex,0);
        var popular=findChild(menu,"vinylDiscoverCategory_popular");
        verify(popular!==null && popular.visible);
        mouseClick(popular);
        tryCompare(browser,"catalogMenuOpen",false);
        compare(last().options.list,"popular");compare(last().options.genre,"metal");
        compare(byline.text,"Popular");
        pickList("new");compare(last().options.list,"new");compare(last().options.genre,"metal");
        compare(byline.text,"New");
        pickGenre("rock");compare(last().options.list,"new");compare(last().options.genre,"rock");
        browser.selectType("albums");compare(last().options.list,"popular");compare(last().options.genre,"all");
        pickList("popular");pickGenre("jazz");
        browser.selectType("songs");compare(last().options.list,"new");compare(last().options.genre,"rock");
        compare(byline.text,"New");compare(filterPicker().current.text,"Rock");
        pickList("chartWeek");compare(last().options.list,"chartWeek");compare(last().options.genre,"rock");
        compare(byline.text,"This week");
        pickList("new");
        filterPicker().clearSelection();
        compare(last().options.list,"new");compare(last().options.genre,"all");
        compare(filterPicker().current.text,"All");
        browser.selectType("albums");compare(last().options.list,"popular");compare(last().options.genre,"jazz");
        compare(byline.text,"Popular");compare(filterPicker().current.text,"Jazz");
        pickGenre("all");compare(last().options.list,"popular");compare(last().options.genre,"all");
    }
    function test_missing_key_is_plain_retry_and_does_not_block_other_lists() {
        for (var list of ["chartWeek", "new", "popular"]) {
            pickList(list);
            if (list!=="popular") {
                reply(last(),[entry(list)]);
                compare(page.items.length,1);verify(!browser.pageFailed);verify(!browser.bannerVisible);
                pickGenre("metal");
            }
            var request=last();
            source.completed(request.lane,request.id,null,"Vinyl's catalogue key is missing");
            verify(browser.pageFailed);verify(browser.pageRetryable);compare(browser.bannerText,"Retry");   // the control label alone: no sentence
            browser.retryPage();verify(last().id>request.id);compare(last().options.list,list);
            pickGenre("all");
        }
    }
    function test_uncached_genre_page_shows_partial_results_without_a_sentence() {
        pickList("chartWeek");
        pickGenre("metal");
        var request=last();
        source.completed(request.lane,request.id,{version:1,kind:"songs",source:"vinyl",list:"chartWeek",
            genre:"metal",items:[],complete:true,genresPending:true},"");
        verify(!browser.pageFailed);
        verify(!browser.bannerVisible);
        pickGenre("metal");reply(last(),[entry("metal")]);
        compare(page.items.length,1);verify(!browser.bannerVisible);
    }
    function test_art_updates_same_cards_and_a_stale_page_has_no_sentence() {
        pickList("popular");
        var items=[];
        for(var i=0;i<40;i++) items.push(entry("song-"+i,"lastfm",""));
        reply(last(),items,null,true);
        compare(page.items.length,40);compare(last().operation,"browseCatalogue");
        verify(!browser.bannerVisible);
        tryVerify(function(){return last().operation==="resolveCatalogueArt";});
        var call=last();compare(call.options.items.length,12);
        flick.contentY=180;
        var y=flick.contentY;
        source.completed(call.lane,call.id,{version:1,covers:{"song-0":"cover.svg"}},"");
        compare(page.items.length,40);compare(page.items[0].id,"song-0");
        compare(page.items[0].cover,"cover.svg");compare(flick.contentY,y);
        tryVerify(function(){return last().id>call.id;});
        compare(last().options.items[0].id,"song-12");
        compare(last().options.items.length,12);
    }
    function test_week_art_arrives_without_replacing_the_widget() {
        pickList("chartWeek");
        var song=entry("week","kworb","");
        song.artist="Singer";song.artPending=true;
        reply(last(),[song]);
        compare(last().operation,"browseCatalogue");
        verify(!browser.loading);
        tryVerify(function(){return findChild(browser,"discoverCard_week_widget")!==null;});
        var widget=findChild(browser,"discoverCard_week_widget");
        compare(widget.captionTitle, song.title);
        compare(widget.captionDetail, "Singer");
        var artwork=findChild(widget,"vinylArtworkImage");
        verify(artwork!==null);
        compare(page.items[0].cover,"");
        compare(artwork.status,Image.Null);
        tryVerify(function(){return last().operation==="resolveCatalogueArt";});
        var call=last();compare(call.value,"kworb");
        source.completed(call.lane,call.id,{version:1,covers:{},settled:[]},"");
        tryVerify(function(){return last().id>call.id;});
        call=last();
        var cover=String(Qt.resolvedUrl("../../qml/vinyl/assets/record-ring.svg"));
        source.completed(call.lane,call.id,{version:1,covers:{week:cover},albums:{week:"Debut"},settled:["week"]},"");
        compare(page.items[0].cover,cover);
        compare(findChild(browser,"discoverCard_week_widget"),widget);
        compare(widget.captionTitle, song.title);
        compare(widget.implicitHeight, widget.width + 55);
        tryCompare(artwork,"status",Image.Ready);
    }
    function test_next_page_cancels_art() {
        pickList("popular");
        reply(last(),[entry("one","lastfm","")],{offset:12});
        tryVerify(function(){return last().operation==="resolveCatalogueArt";});
        var art=last();
        browser.requestPage();compare(last().operation,"browseCatalogue");
        verify(source.cancelled.indexOf("catalogue-art")>=0);
        source.completed(art.lane,art.id,{version:1,covers:{one:"stale.svg"}},"");
        compare(page.items[0].cover,"");
    }
    function test_finite_pagination_and_inactive_stale_completion() {
        var first=last();reply(first,[entry("one")],{offset:12});
        page.active=false;var count=source.calls.length;page.active=true;compare(source.calls.length,count);
        browser.requestPage();var second=last();compare(second.options.cursor.offset,12);
        page.active=false;verify(source.cancelled.indexOf(second.lane)>=0);
        reply(second,[entry("stale")]);compare(page.items.length,1);
        page.active=true;tryCompare(source,"serial",second.id+1);
        reply(last(),[entry("two")]);compare(page.items.length,2);verify(browser.exhausted);
        count=source.calls.length;browser.requestPage();compare(source.calls.length,count);
    }
    function test_failed_page_retry_and_nonprogressing_cursor() {
        var request=last();
        source.completed(request.lane,request.id,null,"Network unavailable");
        verify(browser.pageFailed);compare(page.items.length,0);
        browser.retryPage();verify(last().id>request.id);
        reply(last(),[entry("one")],{offset:12});
        browser.requestPage();reply(last(),[entry("two")],{offset:12});
        verify(browser.exhausted);
    }
    function test_duplicate_continuation_can_advance_cursor() {
        pickList("popular");
        reply(last(),[entry("one")],{offset:12});
        browser.requestPage();compare(last().options.cursor.offset,12);
        reply(last(),[entry("one")],{offset:24});
        compare(page.items.length,1);verify(!browser.exhausted);
        browser.requestPage();compare(last().options.cursor.offset,24);
        reply(last(),[entry("one"),entry("later-unique"),entry("later-unique")]);
        compare(page.items.length,2);compare(page.items[1].id,"later-unique");verify(browser.exhausted);
    }
    function test_missing_album_art_does_not_schedule_lookup() {
        browser.selectType("albums");
        pickList("popular");
        var call=last();
        var album=entry("album","lastfm","");
        album.kind="albums";
        reply(call,[album]);
        compare(page.items.length,1);
        wait(0);
        compare(last().id,call.id);
    }
    function test_source_replacement_cancels_only_owned_request() {
        var request=last();
        session.source=null;
        verify(source.cancelled.indexOf(request.lane)>=0);
        reply(request,[entry("stale-source")]);compare(page.items.length,0);
        session.source=source;wait(0);
        verify(last().id>request.id);
    }
    function test_profile_change_clears_retained_chart() {
        reply(last(),[entry("old-profile")]);compare(page.items.length,1);
        page.active=false;session.profileGeneration++;
        compare(page.items.length,0);
        page.active=true;tryVerify(function(){return last().id>1;});
    }
}
