import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylWidgetIntegration"
    visible: true
    width: 600; height: 700
    when: windowShown && faceFont.status === FontLoader.Ready
    FontLoader { id: faceFont; source: "../../assets/fonts/Fraunces-Regular.ttf" }
    QtObject {
        id: worldStub
        property var session: null
        property var activated: null
        property int activationCount: 0
        property var requested: null
        property var feedbackCalls: []
        property int radioCalls: 0
        property int albumCalls: 0
        property bool pinned: false
        property var pinTarget: null
        function isCratePinned(item) { return pinned; }
        function pinCrateItem(item, newPinned) { pinTarget = item; pinned = newPinned; }
        function requestRecommendationActions(item,row) {
            if(Number(row.profileGeneration)!==0) return false;
            requested={item:item,row:row};return true;
        }
        function artwork(cover) { return String(cover || "").indexOf("file:") === 0 ? cover : cover ? "file:///resolved/" + cover : ""; }
        function activate(item) { activated = item; activationCount++; }
        function setRecommendationFeedback(ref, action, generation) { feedbackCalls=feedbackCalls.concat([{ref:ref,action:action,generation:generation}]); return true; }
        function recommendationProfileGeneration() { return 0; }
        function recommendationArtistRef(artist) { return null; }
    }
    House.Theme { id: theme }
    Component { id: factory; Vinyl.VinylItemCard { objectName: "fixtureCard"; worldData: worldStub } }
    Component { id: catalogueFactory; Vinyl.VinylArtistCard { width: 196; artistData: worldStub } }
    QtObject {
        id: libraryStub
        property string section: "artists"
        property var artists: [{id:"fixture-artist", title:"Visible library artist", cover:""}]
        property var activated: null
        function activateArtist(artist) { activated = artist; }
    }
    Component { id: libraryFactory; Vinyl.VinylPersonalLibraryPage {
        width: test.width; libraryData: libraryStub; backdrop: null
    } }
    Component {
        id: playlistLibrary
        QtObject {
            property string section: "playlists"
            property string selectedPlaylistId: "target"
            property var playlists: [{id: "target", name: "Repeated tracks"}, {id: "other", name: "Keep"}]
            property var selectedPlaylist: ({
                id: "target", name: "Repeated tracks", items: [
                    {itemId: "occurrence-b", title: "B"},
                    {itemId: "occurrence-a1", title: "A"},
                    {itemId: "occurrence-a2", title: "A"}
                ]
            })
            property bool failWrite: false
            property var attempts: []
            function deletePlaylist(id) {
                attempts = attempts.concat([id]);
                if (failWrite) return false;
                playlists = playlists.filter(playlist => playlist.id !== id);
                selectedPlaylistId = "";
                return true;
            }
            function restoreViewState(state) { selectedPlaylistId = state.selectedPlaylistId; }
        }
    }
    function test_playlistDeleteRequiresConfirmationAndRetainsDetailOnFailure() {
        const data = createTemporaryObject(playlistLibrary, test);
        const page = createTemporaryObject(libraryFactory, test, {libraryData: data});
        verify(page);
        const trash = findChild(page, "vinylPlaylistDelete");
        const dialog = findChild(page, "vinylLibraryPlaylistDialog");
        const confirm = findChild(page, "vinylLibraryPlaylistConfirm");
        const cancel = findChild(page, "vinylLibraryPlaylistCancel");
        verify(trash && dialog && confirm && cancel);

        trash.forceActiveFocus(Qt.TabFocusReason);
        verify(trash.activate());
        tryCompare(dialog, "opened", true);
        tryCompare(cancel, "activeFocus", true);
        compare(page.deletePlaylistName, "Repeated tracks");
        compare(page.deletePlaylistCount, 3);
        keyClick(Qt.Key_Escape);
        tryCompare(dialog, "opened", false);
        tryCompare(trash, "activeFocus", true);
        verify(trash.activate());
        tryCompare(dialog, "opened", true);
        keyClick(Qt.Key_Back);
        tryCompare(dialog, "opened", false);
        verify(trash.activate());
        tryCompare(dialog, "opened", true);
        verify(cancel.activate());
        tryCompare(dialog, "opened", false);
        compare(data.attempts, []);
        compare(data.selectedPlaylistId, "target");
        compare(data.selectedPlaylist.items.map(item => item.itemId), ["occurrence-b", "occurrence-a1", "occurrence-a2"]);

        data.failWrite = true;
        verify(trash.activate());
        tryCompare(dialog, "opened", true);
        verify(confirm.activate());
        compare(data.attempts, ["target"]);
        verify(page.deletePlaylistError.length > 0);
        verify(dialog.opened);
        compare(data.selectedPlaylistId, "target");
        data.failWrite = false;
        verify(confirm.activate());
        tryCompare(dialog, "opened", false);
        compare(data.attempts, ["target", "target"]);
        compare(data.selectedPlaylistId, "");
        compare(data.playlists.map(playlist => playlist.id), ["other"]);
    }
    function labelCount(node, value) {
        var count = node.visible && node.text === value ? 1 : 0;
        for (var i = 0; node.children && i < node.children.length; ++i)
            count += labelCount(node.children[i], value);
        return count;
    }
    function test_albumTileHasNoFillOrEdge() {
        mouseMove(test, width - 2, height - 2);
        const card = createTemporaryObject(factory, test, {item:{kind:"albums", title:"Album"}});
        const tile = findChild(card, "fixtureCard_tile");
        verify(tile !== null);
        verify(!(tile instanceof Rectangle) || tile.color.a === 0, "The album tile must not have a fill");
        verify(!(tile instanceof Rectangle) || tile.border.width === 0 || tile.border.color.a === 0,
            "The album tile must not have an edge");
        verify(!tile.layer.enabled, "The album tile must not use a layer for glass blur");
        compare(findChild(card, "fixtureCard_artRing"), null);
    }
    function test_libraryArtistKeepsHostCaptionAndActivation() {
        var page = createTemporaryObject(libraryFactory, test);
        verify(page !== null);
        var card = findChild(page, "vinylLibraryArtist_0");
        verify(card !== null && card.visible);
        compare(labelCount(card, "Visible library artist"), 1);
        libraryStub.activated = null;
        mouseClick(card, card.width / 2, card.height / 2);
        compare(libraryStub.activated, libraryStub.artists[0]);
    }
    function visibleActions(node) {
        if (!node.visible || node.opacity === 0) return [];
        if (node instanceof Vinyl.VinylFeedbackBadge) return [node.symbol];
        if (node.objectName === "vinylTileHint" && node.item) return ["hint"];
        return node.children.reduce((actions, child) => actions.concat(visibleActions(child)), []);
    }
    function test_hoverAndContextActions_data() {
        return [{tag:"artist", kind:"artists"}, {tag:"album", kind:"albums"}];
    }
    function test_hoverAndContextActions(data) {
        var source={id:"feedback",kind:data.kind,title:"Fixture",ref:{itemId:"feedback"}};
        var card=createTemporaryObject(factory,test,{x:30,y:20,item:source,
            recommendationRow:{recommendation:true,key:"quick-picks",profileGeneration:0},
            artistRadioAction: () => worldStub.radioCalls++, albumPlayAction: () => worldStub.albumCalls++});
        verify(card);
        worldStub.feedbackCalls=[]; worldStub.activationCount=0; worldStub.requested=null;
        worldStub.radioCalls=0; worldStub.albumCalls=0; worldStub.pinned=false;
        mouseMove(test,590,650); test.forceActiveFocus(Qt.OtherFocusReason);
        compare(visibleActions(card),[]);
        compare(findChild(card,"vinylCardContextMenu"),null,"The menu is lazy");
        var play=findChild(card,"fixtureCard"+(data.kind==="artists" ? "_artistRadio" : "_albumPlay"));
        verify(play);
        mouseMove(card,60,40);
        tryCompare(play,"opacity",1);
        compare(visibleActions(card),["play"],"Exactly one action is visible on hover");
        mouseClick(play);
        compare(worldStub.radioCalls,data.kind==="artists" ? 1 : 0);
        compare(worldStub.albumCalls,data.kind==="albums" ? 1 : 0);
        compare(worldStub.activationCount,0,"Centre play must not also open the card");
        mouseClick(card,60,40,Qt.RightButton);
        var menu=findChild(card,"vinylCardContextMenu");
        verify(menu);
        tryCompare(menu,"opened",true);
        compare(menu.count,3);
        compare([menu.itemAt(0).text,menu.itemAt(1).text,menu.itemAt(2).text],["Keep","Not for me","Pin"]);
        compare(worldStub.feedbackCalls.length,0);
        mouseClick(menu.itemAt(0));
        tryCompare(menu,"opened",false);
        compare(worldStub.feedbackCalls.length,1);
        compare(worldStub.feedbackCalls[0],{ref:source.ref,action:"like",generation:0});
        mouseMove(test,590,650); card.forceActiveFocus(Qt.TabFocusReason);
        compare(visibleActions(card),["play"],"Exactly one action is visible on keyboard focus");
        keyClick(Qt.Key_Menu);
        tryCompare(menu,"opened",true);
        keyClick(Qt.Key_Down); keyClick(Qt.Key_Down); keyClick(Qt.Key_Return);
        tryCompare(menu,"opened",false);
        compare(worldStub.feedbackCalls.length,2);
        compare(worldStub.feedbackCalls[1],{ref:source.ref,action:"hide",generation:0});
        tryCompare(card,"activeFocus",true);
        keyClick(Qt.Key_F10,Qt.ShiftModifier);
        tryCompare(menu,"opened",true);
        mouseClick(menu.itemAt(2));
        tryCompare(menu,"opened",false);
        verify(worldStub.pinned);
        compare(worldStub.pinTarget,source);
        compare(worldStub.activationCount,0,"Feedback and pin never activate the underlying card");
        compare(worldStub.requested,null,"Feedback does not navigate to preferences");
        tryCompare(card,"activeFocus",true);
        keyClick(Qt.Key_F10,Qt.ShiftModifier);
        tryCompare(menu,"opened",true);
        compare(menu.itemAt(2).text,"Unpin");
        keyClick(Qt.Key_Escape);
        tryCompare(menu,"opened",false);
        verify(worldStub.pinned,"Dismissing the menu must not trigger Unpin");
        card.recommendationRow={recommendation:true,key:"quick-picks",profileGeneration:1};
        mouseClick(card,60,40,Qt.RightButton); tryCompare(menu,"opened",true);
        mouseClick(menu.itemAt(1)); tryCompare(menu,"opened",false);
        compare(worldStub.feedbackCalls.length,2,"Stale feedback must not reach the owner");
        card.recommendationRow={key:"taste-artists",kind:"artists",profileGeneration:0};
        mouseClick(card,60,40,Qt.RightButton); tryCompare(menu,"opened",true);
        compare(menu.count,1,"An ordinary shelf has only the applicable pin action");
        keyClick(Qt.Key_Escape); tryCompare(menu,"opened",false);
        mouseClick(card,60,40);
        compare(worldStub.activationCount,1);
        compare(worldStub.activated,source);
        worldStub.pinned=false;
    }
    function test_catalogueMetadataAndSizing() {
        var song = {track:{artists:[null, "Singer"],title:"Track"},album:{artists:["Album artist"]}};
        var card = createTemporaryObject(catalogueFactory, test, {record:{title:"Track",subtitle:"Singer",song:song}});
        verify(card !== null);
        compare(card.secondaryText, "Singer");
        compare(card.artHeight, 196);
        verify(card.implicitHeight > card.artHeight);
        compare(labelCount(card, "Singer"), 1);
        compare(labelCount(card, "Track"), 1);
        card.record = {title:"Artist"}; card.shape = "round";
        compare(card.focusRadius, 98);
        compare(labelCount(card, "Artist"), 1);
        const fallback = findChild(card, "vinylArtworkFallback");
        verify(fallback.visible);
        compare(fallback.color, theme.vaultSurface);
        compare(fallback.border.width, 0);
        compare(fallback.radius, fallback.width / 2);
        card.shape = "wide";
        compare(card.artHeight, 196 * 9 / 16);
    }
    function test_songArtworkAndLabelActivateOriginalItemOnce() {
        var track={id:"recording-one",title:"Song title",artists:["Singer"],available:true};
        var album={id:"album-one",title:"Album title",artists:["Singer"],tracks:[track]};
        var source={id:track.id,kind:"songs",title:track.title,artist:"Singer",subtitle:"Singer",
            reason:"From your listening",cover:String(Qt.resolvedUrl("../../assets/icons/play.svg")),albumId:album.id,trackId:track.id,trackIndex:0,
            ref:{identity:"provider",kind:"recording",providerId:"youtube-music",itemId:track.id},
            destination:{kind:"song",id:track.id,playable:true},record:album};
        var card=createTemporaryObject(factory,test,{x:30,y:20,item:source});
        verify(card !== null);
        compare(card.artistText,"Singer");
        compare(card.secondaryText,"From your listening");
        tryCompare(findChild(card,"vinylArtworkImage"),"status",Image.Ready);
        compare(labelCount(card,"Song title"),1);
        compare(labelCount(card,"Singer"),1);
        worldStub.activationCount=0;
        mouseClick(card,card.width/2,40);
        compare(worldStub.activationCount,1,"Cover click activates exactly once");
        compare(worldStub.activated,source,"Cover preserves the complete original source item");
        worldStub.activationCount=0;
        mouseClick(card,card.width/2,card.captionTop+10);
        compare(worldStub.activationCount,1,"Caption click activates exactly once");
        compare(worldStub.activated,source);
    }
    function test_metadataAndActivation() {
        var item = {id:"song", kind:"songs", title:"Song title", subtitle:"Artist name",
            record:{artists:["Artist name"]}, reason:"From your listening", unavailable:true};
        var card = createTemporaryObject(factory, test, {item:item});
        verify(card !== null);
        compare(card.artistText, "Artist name");
        compare(card.secondaryText, "Unavailable\nFrom your listening");
        compare(card.captionTitle, "Song title");
        compare(card.captionDetail, "Unavailable");
        verify(!card.enabled);
        compare(card.accessibleName, "Song title. Unavailable");
        compare(card.implicitHeight, 251);
        card.item = Object.assign({}, item, {unavailable:false, subtitle:"Album name"});
        compare(card.secondaryText, "From your listening\nAlbum name");
        card.triggered();
        compare(worldStub.activated.id, "song");
    }
    function test_kindAndArtworkReplacement() {
        var card = createTemporaryObject(factory, test, {item:{id:"mix",kind:"mixes",title:"Mix",subtitle:"Listen again",
            artworkCovers:["one.jpg","two.jpg","three.jpg","four.jpg","five.jpg"]}});
        verify(card !== null);
        compare(card.mixArtworkSources.length, 4);
        compare(String(card.mixArtworkSources[1]), "file:///resolved/two.jpg");
        compare(card.captionDetail, "Listen again");
        card.item = {id:"artist",kind:"artists",title:"Artist",subtitle:"12 songs",reason:"Like Mariya Takeuchi"};
        compare(card.presentationKind, "artists");
        compare(card.captionDetail, "");
        compare(card.secondaryText, "Like Mariya Takeuchi\n12 songs");
        card.compactCaption = true;
        const detail = findChild(card, card.objectName + "_captionDetail");
        compare(detail.text, "Like Mariya Takeuchi");
        verify(detail.visible);
        compare(detail.style, Text.Raised);
        card.compactCaption = false;
        card.item = {id:"resume",kind:"resume",title:"Track",artist:"Real artist",subtitle:"Real artist"};
        compare(card.presentationKind, "songs");
        compare(card.captionDetail, "Real artist");
        compare(card.secondaryText, "");
    }
    function test_longTitleAndArtistElideWithoutChangingTileGeometry() {
        var card = createTemporaryObject(factory, test, {width:130,item:{kind:"songs", title:"Short title", artist:"Short artist"}});
        const title = findChild(card, "fixtureCard_captionTitle");
        const detail = findChild(card, "fixtureCard_captionDetail");
        compare(card.height, 185);
        const captionTop = card.captionTop;
        card.item = {kind:"songs", title:"An exceptionally long title that will never fit on a single line",
            artist:"An exceptionally long artist name that also needs an ellipsis"};
        tryVerify(() => title.truncated && detail.truncated);
        compare(title.lineCount, 1);
        compare(detail.lineCount, 1);
        compare(card.captionTop, captionTop);
        compare(card.height, 185);
    }
}
