import QtQuick
import QtTest
TestCase {
    name: "VinylHomePage"
    when: windowShown
    property var host
    property var probeData
    property var probeHome
    property var probePicker
    Component {
        id: homeDataFactory
        QtObject {
            property var homeRows: []
            property var coldShelves: []
            property string activeTab: "home"
            property string homeStatus: "ready"
            property string homeError: ""
            property bool tastePickerOpen: false
            property bool pickerAnswered: true
            property string onboardingState: "answered"
            property string pickerQuery: ""
            property var pickerDraft: []
            property string artistSearchError: ""
            property bool artistSearchLoading: false
            property bool artistSearchHasMore: false
            property int artistSearchSubmitCalls: 0
            property int refreshCalls: 0
            property var activatedItem: null
            property var radioItem: null
            property var feedbackCall: null
            property bool pinned: false
            function radioHomeItem(item) { radioItem=item; }
            function recommendationProfileGeneration() { return 4; }
            function recommendationArtistRef(item) { return item.ref; }
            function setRecommendationFeedback(ref,action,generation) { feedbackCall={ref:ref,action:action,generation:generation}; return true; }
            function pinCrateItem(item,value) { pinned=value; }
            function isCratePinned(item) { return pinned; }
            function artistOptions(query) { return []; }
            function setArtistSearchQuery(value) { pickerQuery=value; }
            function submitArtistSearch() { artistSearchSubmitCalls++; }
            function refreshHomeSelection() { refreshCalls++; }
            function activate(item) { activatedItem=item; }
            function artwork(cover) { return ""; }
            function togglePickerArtist(artist) {}
            function cancelTasteEdit() {}
            function answerPicker() {}
            function retryArtistSearch() {}
            function loadMoreArtistSearch() {}
            function openList(key,home) {}
            function openHomeDestination(key) {}
        }
    }
    function item(name) { return findChild(host.contentItem,name) }
    function typeLatinText(value) {
        for(var i=0;i<value.length;i++) {
            var code=value.charCodeAt(i)
            if(code>=97 && code<=122)code-=32
            keyClick(code,Qt.NoModifier)
        }
    }
    function uniqueOfferedArtists(picker) {
        var seen=Object.create(null),unique=[]
        picker.offered.forEach(function(artist) {
            var id=String(artist.key || artist.id || "")
            if(id && !seen[id]) {seen[id]=true;unique.push(artist)}
        })
        return unique
    }
    function selectFiveArtists(picker) {
        var artists=uniqueOfferedArtists(picker)
        verify(artists.length>=5,"the picker must offer at least five distinct artists")
        var ids=artists.slice(0,5).map(function(artist){return artist.key||artist.id||""})
        artists.slice(0,5).forEach(function(artist){picker.toggleArtist(artist)})
        compare(picker.selected.length,5,"five distinct artists are required; offered="+
            ids.join(",")+" selected="+JSON.stringify(picker.selected))
        var done=item("vinylPickerDone")
        verify(done!==null && done.enabled,"Done must enable at five selected artists")
        return done
    }
    function createHomeProbe(rows) {
        probeData=homeDataFactory.createObject(host.contentItem)
        probeData.homeRows=rows
        var c=Qt.createComponent("../../qml/vinyl/VinylHomePage.qml")
        verify(c.status===Component.Ready,c.errorString())
        probeHome=c.createObject(host.contentItem,{
            worldData:probeData,backdrop:host.contentItem,pageFlick:host.worldScroll,width:host.width
        })
        verify(probeHome!==null)
        probeHome.height=probeHome.implicitHeight
        return {data:probeData,home:probeHome}
    }
    function init() {
        var c=Qt.createComponent("../../qml/vinyl/VinylPagesPrototype.qml")
        verify(c.status===Component.Ready,c.errorString())
        host=c.createObject(null); host.pageData.frozen=true; host.page="world"
        tryCompare(host,"ready",true)
        host.worldData.resetPicker()
    }
    function cleanup() {
        if(probePicker){probePicker.destroy();probePicker=null}
        if(probeHome){probeHome.destroy();probeHome=null}
        if(probeData){probeData.destroy();probeData=null}
        if(host){host.close();host.destroy()}
    }

    function test_pickerVisibleWithoutScrolling() {
        verify(host.worldData!==undefined)
        var world=item("vinylWorld")
        var fold=host.worldScroll.y+host.worldScroll.height
        function checkAll() {
            ;["vinylPickerQuestion","vinylPickerDone"].forEach(function(name){
                var it=item(name)
                verify(it!==null,name+" must exist")
                var p=it.mapToItem(host.contentItem,0,0)
                verify(p.y>=host.worldScroll.y-1 && p.y+it.height<=fold+1,name+" must lie fully inside the visible page")
            })
            verify(item("vinylPickerSkip")===null,"artist onboarding has no Skip action")
            verify(!item("vinylPickerDone").enabled,"An empty draft cannot be saved")
            verify(item("vinylPickerCancel").visible)
        }
        tryVerify(function(){return Math.abs(host.worldScroll.contentY-world.pickerParkY)<1})
        verify(item("vinylTastePicker").visible)
        checkAll()
        host.worldData.resetPicker()
        tryVerify(function(){return Math.abs(host.worldScroll.contentY-world.pickerParkY)<1})
        checkAll()
    }
    function test_fiveArtistDoneIsReachableAfterScrollingArtists() {
        var page=host.worldScroll
        var world=item("vinylWorld")
        var picker=item("vinylTastePicker")
        var done=selectFiveArtists(picker)
        function fitsDone() {
            var y=done.mapToItem(page,0,0).y
            return done.visible && y>=-1 && y+done.height<=page.height+1
        }
        tryVerify(function(){return Math.abs(page.contentY-world.pickerParkY)<1 && fitsDone()})
        verify(waitForRendering(picker))
        var startY=page.contentY
        // Artist cards use the outer page scroller, not an independent inner viewport.
        mouseWheel(page,page.width/2,page.height/2,0,-240)
        tryVerify(function(){return page.contentY>startY+200 && !fitsDone()})
        mouseWheel(page,page.width/2,page.height/2,0,240)
        tryVerify(function(){return Math.abs(page.contentY-startY)<1 && fitsDone()})
        mouseClick(done)
        compare(host.worldData.picks.length,5,"Done saves the five selected artists")
    }
    function test_fiveArtistOnboardingAndSearch() {
        verify(host.worldData!==undefined)
        var picker=item("vinylTastePicker")
        verify(picker.visible)
        verify(item("vinylPickerSkip")===null)
        verify(!item("vinylPickerDone").enabled)
        host.worldScroll.contentY=item("vinylWorld").contentTop
        item("vinylWorld").setTab("discover");item("vinylWorld").setTab("home")
        verify(picker.visible,"Home returns to the open artist picker")
        var search=item("vinylPickerArtistSearch")
        verify(search!==null,"the artist picker has its own search field")
        compare(search.placeholderText,"Search artists")
        compare(search.Accessible.name,"Search artists")
        verify(!search.activeFocus,"opening the picker does not move focus into search")
        verify(picker.focusArtistSearch(),"the parent's explicit search action can focus this field")
        tryCompare(search,"activeFocus",true)
        typeLatinText("rahman")
        compare(host.worldData.pickerQuery,"rahman","typed picker search uses the existing artist query API")
        verify(picker.offered.length>0)
        picker.offered.forEach(function(i){verify(i.title.toLowerCase().indexOf("rahman")>=0)})
        keyClick(Qt.Key_Return)
        compare(host.worldData.pickerQuery,"rahman")
        search.text=""
        host.worldData.setPickerQuery("")
        var status=item("vinylPickerStatus")
        compare(status.text,"0 artists selected.")
        var done=selectFiveArtists(picker)
        compare(status.text,"5 artists selected.")
        var extra=uniqueOfferedArtists(picker).find(function(artist) {
            return picker.selected.indexOf(String(artist.key || artist.id || ""))<0
        })
        verify(extra!==undefined,"the fixture offers a sixth distinct artist")
        picker.toggleArtist(extra)
        compare(picker.selected.length,6)
        compare(status.text,"6 artists selected.","the picker does not imply five is a selection cap")
        verify(done.enabled,"The optional picker also accepts larger selections")
        picker.toggleArtist(extra)
        compare(picker.selected.length,5)
        mouseClick(done)
        compare(host.worldData.picks.length,5,"Done saves five artists from the current draft")
        verify(!item("vinylTasteEdit").visible,
            "The prototype must not expose Edit tastes without an edit API")
        verify(host.worldData.homeRows.length>0)
        compare(host.worldData.coldShelves.length,0)
    }
    function test_pickerEnterSubmitsArtistSearch() {
        probeData=homeDataFactory.createObject(host.contentItem)
        probeData.onboardingState="editing"
        var component=Qt.createComponent("../../qml/vinyl/VinylTastePicker.qml")
        verify(component.status===Component.Ready,component.errorString())
        probePicker=component.createObject(host.contentItem,{
            worldData:probeData,backdrop:host.contentItem,pageFlick:host.worldScroll,
            width:host.width,height:host.worldScroll.height
        })
        verify(probePicker!==null)
        var search=findChild(probePicker,"vinylPickerArtistSearch")
        verify(search!==null)
        search.forceActiveFocus()
        tryCompare(search,"activeFocus",true)
        typeLatinText("radiohead")
        compare(probeData.pickerQuery,"radiohead")
        keyClick(Qt.Key_Return)
        compare(probeData.artistSearchSubmitCalls,1,"Enter submits through worldData.submitArtistSearch")
    }
    function test_pickerDraftDoesNotCrossProfiles() {
        host.worldData.setProfile("seasoned")
        host.worldData.resetPicker()
        var picker=item("vinylTastePicker")
        selectFiveArtists(picker)
        compare(picker.selected.length,5)
        host.worldData.setProfile("new")
        compare(picker.selected.length,0)
        compare(host.worldData.picks.length,0,"draft selections do not cross profiles")
    }
    function test_doneAcceptsOneAndDiscoverRemainsAccessible() {
        verify(host.worldData!==undefined)
        var world=item("vinylWorld"), picker=item("vinylTastePicker")
        verify(picker.visible)
        var done=item("vinylPickerDone")
        verify(done!==null && !done.enabled,"An empty draft cannot be saved")
        world.setTab("discover");compare(world.currentTab,"discover")
        world.setTab("home");host.worldScroll.contentY=world.contentTop
        picker.toggleArtist(uniqueOfferedArtists(picker)[0])
        tryCompare(done,"enabled",true)
        mouseClick(done)
        compare(host.worldData.picks.length,1)
        verify(host.worldData.pickerAnswered)
    }
    function test_seasonedRowsAndOffline() {
        verify(host.worldData!==undefined)
        host.worldData.setProfile("seasoned")
        var page=item("vinylHomePage")
        compare(page.rowKeys[0],"jump-back")
        compare(page.rowKeys[page.rowKeys.length-1],"rediscovery")
        compare(page.rowKeys.filter(function(k){return k.indexOf("recommend-")===0}).length,5)
        ;["popular","trending","new","essentials","global"].forEach(function(k){verify(page.rowKeys.indexOf(k)<0)})
        var rows=JSON.stringify(page.rowKeys)
        host.worldData.setCatalogueReachable(false);compare(JSON.stringify(page.rowKeys),rows)
        host.worldData.openList(page.rowKeys[1],true)
        compare(item("vinylListPage").itemCount,host.worldData.row(page.rowKeys[1],true).items.length)
    }
    function test_artistShelfPlayAndContextKeepNavigationSeparate() {
        var artist={id:"cepia",kind:"artists",title:"Cepia",ref:{itemId:"cepia"}};
        var probe=createHomeProbe([{key:"adjacent-artists",kind:"artists",title:"Artists like the ones you love",
            recommendation:true,profileGeneration:4,items:[artist]}]);
        var card=findChild(probe.home,"vinylCard_adjacent-artists_0");
        verify(card);
        mouseMove(card,30,40);
        var play=findChild(card,card.objectName+"_artistRadio");
        verify(play);
        tryCompare(play,"opacity",1);
        compare(findChild(card,"vinylTileHint").item,null,"No second opening hint beside radio");
        mouseClick(play);
        compare(probe.data.radioItem,artist);
        compare(probe.data.activatedItem,null);
        card.forceActiveFocus(Qt.TabFocusReason);
        keyClick(Qt.Key_F10,Qt.ShiftModifier);
        var menu=findChild(card,"vinylCardContextMenu");
        verify(menu); tryCompare(menu,"opened",true);
        compare(Array.from({length:menu.count}, (_, index) => menu.itemAt(index).text),["Keep","Not for me","Pin"]);
        keyClick(Qt.Key_Down); keyClick(Qt.Key_Return);
        tryCompare(menu,"opened",false);
        compare(probe.data.feedbackCall,{ref:artist.ref,action:"like",generation:4});
        compare(probe.data.activatedItem,null);
        mouseClick(card,30,40);
        compare(probe.data.activatedItem,artist);
    }
    function test_dataFedHomeRowsRenderAndActivateGenerically() {
        var mix={id:"mix-a",kind:"mixes",title:"Supplied mix",subtitle:"Made for you",cover:""}
        var radio={id:"radio-a",kind:"radio",title:"Artist radio",subtitle:"Radio",cover:""}
        var rows=[
            {key:"quick-picks",title:"Quick Picks",kind:"songs",items:["a","b","c","d"].map(id=>({
                id:"song-"+id,kind:"songs",title:"Supplied song "+id,subtitle:"Artist",cover:""
            }))},
            {key:"mixes-radio",title:"Mixes & radio",kind:"mixes-radio",items:[mix,{id:"mix-b",kind:"mixes",title:"Second mix",cover:""},radio]},
            {key:"from-your-artists",title:"From your artists",kind:"artists",items:[{id:"artist-a",kind:"artists",title:"Supplied artist",cover:"",round:true}]},
            {key:"adjacent-albums",title:"Albums near your artists",kind:"albums",items:[{id:"album-a",kind:"albums",title:"Adjacent album",cover:""}]},
            {key:"adjacent-artists",title:"Artists near your artists",kind:"artists",items:[{id:"artist-b",kind:"artists",title:"Adjacent artist",cover:"",round:true}]},
            {key:"new-releases",title:"New releases",kind:"albums",items:[{id:"album-b",kind:"albums",title:"New release",cover:""}]},
            {key:"rediscovery",title:"Rediscovery",kind:"songs",items:[{id:"song-b",kind:"songs",title:"Rediscovered song",cover:""}]},
            {key:"less-played",title:"Less played",kind:"songs",items:[{id:"song-c",kind:"songs",title:"Less played song",cover:""}]},
            {key:"continue-listening",title:"Continue listening",kind:"resume",items:[{id:"resume-a",kind:"resume",title:"Resume song",cover:""}]},
            {key:"regional-charts",title:"Regional charts",kind:"songs",items:[{id:"region-a",kind:"songs",title:"Regional item",cover:""}]},
            {key:"trending",title:"Trending",kind:"songs",items:[{id:"trend-a",kind:"songs",title:"Trending item",cover:""}]},
            {key:"saved-playlists",title:"Saved playlists",kind:"playlists",items:[{id:"saved-a",kind:"mixes",title:"Saved playlist",cover:""}]},
            {key:"owned-playlists",title:"Owned playlists",kind:"playlists",items:[{id:"owned-a",kind:"mixes",title:"Owned playlist",cover:""}]}
        ]
        var probe=createHomeProbe(rows),page=probe.home
        var expected=["quick-picks","mixes-radio","from-your-artists","adjacent-albums",
            "adjacent-artists","new-releases","rediscovery","less-played","continue-listening"]
        compare(JSON.stringify(page.rowKeys),JSON.stringify(expected))
        expected.forEach(function(key) {
            var shelf=findChild(page,"vinylHomeRow_"+key)
            verify(shelf!==null,key+" must render as a Home shelf")
            verify(shelf.hasCards,key+" must render its supplied cards")
            verify(findChild(page,"vinylCard_"+key+"_0")!==null,key+" must use the standard card component")
        })
        verify(findChild(page,"vinylHomeRow_regional-charts")===null)
        verify(findChild(page,"vinylHomeRow_trending")===null)
        verify(findChild(page,"vinylHomeRow_saved-playlists")===null)
        verify(findChild(page,"vinylHomeRow_owned-playlists")===null)
        var refresh=findChild(page,"vinylHomeRefresh")
        verify(refresh!==null && refresh.visible && refresh.enabled)
        compare(refresh.accessibleName,"Refresh Home")
        mouseClick(refresh)
        compare(probe.data.refreshCalls,1)
        var quick=findChild(page,"vinylCard_quick-picks_0")
        verify(quick.songLine)
        compare(quick.height,56)
        compare(findChild(quick,quick.objectName+"_lineHighlight"),null)
        quick.forceActiveFocus(Qt.TabFocusReason)
        var highlight=findChild(quick,quick.objectName+"_lineHighlight")
        verify(highlight!==null)
        compare(highlight.color,Qt.rgba(1,1,1,0.06))
        compare(highlight.border.width,1)
        compare(highlight.border.color,"#f0c44a")
        keyClick(Qt.Key_Return)
        compare(probe.data.activatedItem.id,"song-a")
        var nextLine=findChild(page,"vinylCard_quick-picks_1")
        var nextColumn=findChild(page,"vinylCard_quick-picks_3")
        keyClick(Qt.Key_Down)
        tryCompare(nextLine,"activeFocus",true)
        compare(findChild(quick,quick.objectName+"_lineHighlight"),null)
        keyClick(Qt.Key_Right)
        tryCompare(nextColumn,"activeFocus",true)
        // Continue listening is a row of square cards now (Hemanth 2026-11-30 mock), not song lines.
        var resume=findChild(page,"vinylCard_continue-listening_0")
        verify(!resume.songLine)
        verify(resume.homeSquare)
        var mixCard=findChild(page,"vinylCard_mixes-radio_0")
        var stationCard=findChild(page,"vinylCard_mixes-radio_2")
        verify(mixCard!==null && stationCard!==null)
        verify(!stationCard.wide, "Stations are square, self-contained cards")
        compare(stationCard.captionDetail,"")
        var stationFace=findChild(stationCard,stationCard.objectName+"_cover")
        compare(String(stationFace.source).split("/").pop(),"vinyl-radio-face.png")
        // Self-contained: the face fills the card width and the caption sits under it.
        compare(stationFace.width,stationCard.width)
        compare(stationFace.height,stationCard.width)
        var stationCaption=findChild(stationCard,stationCard.objectName+"_caption")
        compare(stationCaption.x,2)
        verify(stationCaption.y>=stationFace.height)
        compare(findChild(stationCard,stationCard.objectName+"_tile") instanceof Rectangle,false)
        tryCompare(stationFace,"status",Image.Ready)
        var mixFace=findChild(mixCard,mixCard.objectName+"_cover")
        compare(String(mixFace.source).split("/").pop(),"vinyl-cassette-face.png")
        tryCompare(mixFace,"status",Image.Ready)
        mouseClick(mixCard)
        compare(probe.data.activatedItem.id,"mix-a")
        stationCard.forceActiveFocus()
        tryCompare(stationCard,"activeFocus",true)
        var ring=findChild(stationCard,stationCard.objectName+"_artRing")
        compare([ring.width,ring.height,ring.border.width],[stationCard.width,stationCard.width,2])
        compare(ring.border.color,"#f0c44a")
        keyClick(Qt.Key_Return)
        compare(probe.data.activatedItem.id,"radio-a",
            "mixes and radio cards must use the same worldData.activate path")
    }

    function test_houseShelfSpacing() {
        var album={id:"spacing-album",kind:"albums",title:"Album",cover:""};
        var probe=createHomeProbe([
            {key:"spacing-first",kind:"albums",title:"First",items:[album]},
            {key:"spacing-second",kind:"albums",title:"Second",items:[album]}
        ]);
        var first=findChild(probe.home,"vinylHomeRow_spacing-first");
        var second=findChild(probe.home,"vinylHomeRow_spacing-second");
        verify(first && second);
        function gap() {
            first.parent.forceLayout();
            return second.y-first.y-first.height;
        }
        probe.home.width=1280;
        compare(gap(),46,"desktop shelf gap");
        probe.home.width=390;
        compare(gap(),54,"phone shelf gap remains unchanged");
    }
}
