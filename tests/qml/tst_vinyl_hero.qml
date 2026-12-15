import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/vinyl" as Vinyl
TestCase {
    id: test
    name: "VinylHero"
    when: windowShown
    visible: true
    width: 1240
    height: 760
    property var hero: null
    property bool replaceHidden: false
    Component { id: heroFactory; Vinyl.VinylHero {} }
    QtObject {
        id: artSource
        property var calls: []
        signal completed(string lane, int id, var data, string error)
        function request(lane, operation, value, payload) {
            var id = calls.length + 1;
            calls.push({lane, id, operation, value, payload});
            return id;
        }
        function cancel(lane) {}
    }
    QtObject {
        id: artSession
        property var source: artSource
        property var library: []
        property bool profileActive: true
        property int profileGeneration: 1
    }
    QtObject {
        id: preferences
        function setVinylTasteSelections() {}
    }
    Component {
        id: recommendationFactory
        QtObject {
            property var homeSourcePool: ({})
            property var selectedArtists: []
            property string onboardingState: "answered"
        }
    }
    Component { id: houseFactory; House.FeaturedCarousel {} }
    Component { id: worldFactory; Vinyl.VinylLiveWorldData { session: artSession; searchHistoryStore: null } }
    SignalSpy { id: playSpy; target: test.hero; signalName: "playRequested" }
    SignalSpy { id: radioSpy; target: test.hero; signalName: "radioRequested" }
    SignalSpy { id: openSpy; target: test.hero; signalName: "openRequested" }
    SignalSpy { id: saveSpy; target: test.hero; signalName: "saveRequested" }
    SignalSpy { id: hideSpy; target: test.hero; signalName: "hideRequested" }
    SignalSpy { id: houseSpy; signalName: "primaryClicked" }
    Connections {
        target: test.hero
        function onHideRequested(item) {
            if (!test.replaceHidden) return;
            var next = test.hero.slides.slice();
            next[3] = Object.assign({}, next[3], {item:test.card("albums", "for-you-replacement")});
            test.hero.slides = next;
        }
    }
    function card(kind, id) {
        return {kind:kind, id:id, title:"Fixture " + id, artist:"Fixture artist",
            subtitle:"Fixture metadata", reason:"Because you liked this artist",
            cover:Qt.resolvedUrl("../../qml/vinyl/assets/record-ring.svg")};
    }
    function groups() {
        return ["topAlbum", "topSong", "topArtist", "forYou"].map(function(kind, i) {
            var type = ["albums", "songs", "artists", "albums"][i];
            var side = [];
            for (var n = 0; n < 4; ++n) {
                var row = test.card(i === 3 ? ["songs", "albums", "artists", "albums"][n] : type, kind + "-side-" + n);
                row.rank = n + 2;
                if (i === 3) row.seedArtistRef = {name:"Picked artist"};
                side.push(row);
            }
            return {kind:kind, item:test.card(type, kind + "-main"), sideItems:side,
                kicker:kind === "forYou" ? "For you · picked today" : "#1 this week", week:"2026-W46"};
        });
    }
    function init() {
        replaceHidden = false;
        mouseMove(test, width - 2, height - 2);
        hero = heroFactory.createObject(test, {x:20, y:20, width:1200, slides:groups()});
        verify(hero !== null);
        verify(waitForRendering(hero));
        playSpy.clear(); radioSpy.clear(); openSpy.clear(); saveSpy.clear(); hideSpy.clear();
    }
    function cleanup() {
        if (hero) { hero.destroy(); wait(0); hero = null; }
    }
    function settle() {
        tryVerify(function() {
            var slide = findChild(hero, "vinylHeroSlide");
            return slide && Math.abs(slide.mapToItem(hero, 0, 0).x) < 1;
        });
    }
    function jump(index) {
        var dot = findChild(hero, "vinylHeroDot_" + index);
        verify(dot !== null);
        mouseClick(dot);
        tryCompare(hero, "slideIndex", index);
        settle();
    }
    function click(name) {
        var action = findChild(hero, name);
        verify(action !== null, name);
        verify(action.visible && action.enabled);
        verify(waitForRendering(action));
        mouseClick(action);
    }
    function test_spinUsesCoveredCatalogueWithoutChangingCrateOrAcceptingLateResults() {
        artSource.calls = [];
        var pool = {songs:[{id:"personal"}],crate:[{id:"pinned",pinned:true}]};
        var recommendations = createTemporaryObject(recommendationFactory, test, {homeSourcePool:pool});
        var world = createTemporaryObject(worldFactory, test, {
            preferencesStore:preferences, recommendationService:recommendations, homePageVisible:true
        });
        tryVerify(() => artSource.calls.length > 0);
        compare(world.spinSongs[0].id, "personal");
        var first = artSource.calls[0];
        compare(first.lane, "catalogue-songs");
        verify(first.payload.preferYoutube);
        function reply(call) {
            artSource.completed(call.lane,call.id,{source:"vinyl",kind:call.value,list:"popular",
                items:[{catalogueCard:true,kind:call.value,source:"youtube-music",sourceIds:{id:"abcdefghijk"},
                    id:"selected",title:"Song",cover:"https://lh3.googleusercontent.com/song"}]},"");
        }
        reply(first);
        compare(world.spinSongs[0].catalogueItem.id, "selected");
        compare(world.crateItems[0].id, "pinned");
        compare(pool.songs[0].id, "personal");
        world.homePageVisible=false;
        reply(artSource.calls[1]);
        compare(world.spinAlbums.length, 0);
        world.resetSpin();
        compare(world.spinSongs[0].id, "personal");
    }

    function test_countOrderFourAndNoResume() {
        compare(hero.slideCount, 4);
        compare(hero.objectName, "vinylHero");
        compare(hero.height, 300);
        compare(JSON.stringify(hero.slides.map(function(s) { return s.kind; })),
                JSON.stringify(["topAlbum", "topSong", "topArtist", "forYou"]));
        for (var i = 0; i < 4; ++i) {
            jump(i);
            compare(hero.slideKind, hero.slides[i].kind);
            compare(hero.itemId, hero.slides[i].item.id);
            verify(hero.slideKind !== "resume");
        }
    }
    function test_artistLineOnly() {
        compare(hero.artistLine({kind:"topArtist",item:{kind:"artists",title:"Artist"}}),"");
        compare(hero.artistLine({kind:"topAlbum",item:{kind:"albums",artist:"Artist",year:2020,trackCount:10}}),"Artist");
        compare(hero.artistLine({kind:"topSong",item:{kind:"songs",artist:"Artist",albumTitle:"Album"}}),"Artist");
        compare(hero.artistLine({kind:"forYou",item:{kind:"albums"}}),"");
    }
    function allText(item, out) {
        out = out || [];
        if (item.visible === false) return out;
        if (item.text !== undefined && String(item.text).length) out.push({name:String(item.objectName), text:String(item.text)});
        for (var i = 0; i < item.children.length; ++i) allText(item.children[i], out);
        return out;
    }
    function test_noEyebrowBlurbOrHeaderText() {
        for (var i = 0; i < 4; ++i) {
            jump(i);
            var texts = allText(findChild(hero, "vinylHeroSlide"));
            // Only the title, the artist line, side-row titles/artists and rank numbers remain.
            for (var entry of texts)
                verify(entry.text.indexOf("Fixture") === 0 || ["2", "3", "4", "5"].indexOf(entry.text) >= 0,
                    hero.slideKind + " shows text: " + entry.text);
            verify(findChild(hero, "vinylHeroStory") === null);
        }
        jump(0);
        var ranks = allText(findChild(hero, "vinylHeroSlide")).filter(e => ["2", "3", "4", "5"].indexOf(e.text) >= 0);
        compare(ranks.length, 4, "chart rank numbers stay");
    }
    function test_iconButtonsHaveTooltipsAndNames() {
        var expected = [
            [["vinylHeroPlay", "Play album"], ["vinylHeroSave", "Save"]],
            [["vinylHeroPlay", "Play song"], ["vinylHeroRadio", "Start radio"]],
            [["vinylHeroRadio", "Artist radio"]],
            [["vinylHeroPlay", "Play"], ["vinylHeroNotForMe", "Not for me"]]];
        for (var i = 0; i < 4; ++i) {
            jump(i);
            for (var pair of expected[i]) {
                var button = findChild(hero, pair[0]);
                verify(button !== null, pair[0]);
                compare(button.accessibleName, pair[1]);
                compare(button.tipText, pair[1]);
                compare(button.width, button.height, "icon buttons are round");
                compare(allText(button).length, 0, pair[0] + " must carry no text");
                mouseMove(button);
                tryCompare(button, "hovered", true);
            }
            compare(findChild(hero, "vinylHeroOpen"), null);
        }
    }
    function test_saveHeartFillsWhenSaved() {
        jump(0);
        compare(findChild(hero, "vinylHeroSave").saved, false);
        var next = groups();
        next[0].item.saved = true;
        hero.slides = next;
        tryCompare(findChild(hero, "vinylHeroSave"), "saved", true);
    }
    function test_artworkAndTitleOpenTheItem() {
        jump(0);
        click("vinylHeroOpenCover");
        compare(openSpy.count, 1); compare(openSpy.signalArguments[0][0].id, "topAlbum-main");
        click("vinylHeroOpenTitle");
        compare(openSpy.count, 2); compare(openSpy.signalArguments[1][0].id, "topAlbum-main");
        jump(2);
        click("vinylHeroOpenTitle");
        compare(openSpy.signalArguments[2][0].id, "topArtist-main");
        compare(playSpy.count, 0);
    }
    function test_everySlideHasFourSideRowsWithoutKindWords() {
        for (var i = 0; i < 4; ++i) {
            jump(i);
            for (var row = 0; row < 4; ++row) {
                var tile = findChild(hero, "vinylHeroSideRow_" + row);
                verify(tile !== null && tile.visible);
                compare(tile.item.id, hero.slides[i].sideItems[row].id);
                var subtitle = findChild(hero, "vinylHeroSideSubtitle_" + row);
                var isArtist = (i === 2) || (i === 3 && row === 2);
                compare(subtitle.text, isArtist ? "" : "Fixture artist");
                compare(subtitle.visible, !isArtist);
            }
            compare(findChild(hero, "vinylHeroSideRow_4"), null);
        }
    }
    function test_chart_artists_gain_art_without_replacing_slide() {
        artSource.calls = [];
        var next = groups();
        var artist = next[2];
        var cover = String(artist.item.cover);
        for (var row of [artist.item].concat(artist.sideItems)) {
            row.cover = "";
            row.catalogueItem = {id:"lastfm:artists:" + row.id, kind:"artists", source:"lastfm",
                title:row.title, catalogueCard:true};
        }
        hero.slides = next;
        jump(2);
        var slide = findChild(hero, "vinylHeroSlide");
        var main = slide.children.find(child => child instanceof House.RoundedPosterImage);
        var side = [];
        for (var i = 0; i < 4; ++i) {
            var tile = findChild(hero, "vinylHeroSideRow_" + i);
            side.push(tile.children.find(child => child instanceof House.RoundedPosterImage));
        }
        for (var art of [main].concat(side)) compare(String(art.activeSource), "");
        hero.session = artSession;
        tryVerify(() => artSource.calls.length > 0);
        var first = artSource.calls[0];
        compare(first.operation, "resolveCatalogueArt");
        compare(first.value, "hero");
        compare(first.payload.items.length, 5);
        artSource.completed(first.lane, first.id, {version:1, covers:{}, settled:[]}, "");
        tryVerify(() => artSource.calls.length > 1);
        var poll = artSource.calls[1];
        var ids = poll.payload.items.map(card => card.id), covers = {};
        for (var id of ids) covers[id] = cover;
        artSource.completed(poll.lane, poll.id, {version:1, covers:covers, settled:ids}, "");
        for (var image of [main].concat(side)) {
            compare(String(image.activeSource), cover);
            tryCompare(image, "ready", true);
        }
        compare(findChild(hero, "vinylHeroSlide"), slide);
        compare(hero.itemId, artist.item.id);
        compare(artist.item.cover, "", "art must not mutate the ranked card");
        artSession.profileGeneration++;
        compare(String(main.activeSource), "");
    }
    function test_allFourLiveSlideKindsGetMainAndSideArt() {
        artSource.calls = [];
        var cover = String(card("albums", "fixture").cover);
        var expected = [];
        function chart(kind, provider, index) {
            var id = provider + ":" + kind + ":" + index;
            if (index < 2) expected.push(id);
            return {kind:kind, id:id, title:"Chart " + id, cover:index < 3 ? "" : cover,
                catalogueItem:{id:id, kind:kind, source:provider, catalogueCard:true, cover:index === 2 ? cover : ""}};
        }
        function pick(kind, providerId, prefix) {
            var id = "ytm:" + prefix + ":" + providerId;
            expected.push(id);
            return {id:id, kind:kind, title:"Recommendation " + id, provider:"youtube-music",
                providerId:providerId, cover:"", image:"", artistRefs:[{name:"Picked artist"}]};
        }
        var main = pick("albums", "MPREfixture", "album");
        // Own-release recommendations can have a seed credit but no artistRefs.
        main.artistRefs = [];
        main.relation = "own-release";
        main.seedArtistRef = {name:"Picked artist"};
        var existing = {id:"picked-image", kind:"albums", title:"Existing image", image:cover};
        var nested = {id:"picked-record", kind:"albums", title:"Existing record art", record:{cover:cover}};
        var pool = {
            charts:{albums:[0,1,2,3,4].map(i => chart("albums", "apple-music", i)),
                songs:[0,1,2,3,4].map(i => chart("songs", "lastfm", i)),
                artists:[0,1,2,3,4].map(i => chart("artists", "lastfm", i))},
            forYou:[main, existing, nested],
            songs:[pick("songs", "KCMCPsUpD3w", "track")],
            artists:[pick("artists", "UCbRSywya_rl8YS15Lo9ttsA", "artist")]
        };
        var recommendations = createTemporaryObject(recommendationFactory, test, {homeSourcePool:pool});
        var world = createTemporaryObject(worldFactory, test, {
            preferencesStore:preferences, recommendationService:recommendations
        });
        verify(world !== null);
        hero.slides = world.heroSlides;
        hero.session = artSession;
        compare(hero.slideCount, 4);
        tryVerify(() => artSource.calls.length > 0);
        var call = artSource.calls[0];
        compare(call.lane, "home-hero-art");
        compare(call.operation, "resolveCatalogueArt");
        compare(call.value, "hero");
        var requested = call.payload.items.map(item => item.id);
        compare(requested.sort(), expected.sort());
        var mainRequest = call.payload.items.find(item => item.id === main.id);
        compare(mainRequest.artist, "Picked artist");
        var covers = {};
        for (var id of requested) covers[id] = cover;
        artSource.completed(call.lane, call.id, {version:1, covers:covers, settled:requested}, "");
        for (var i = 0; i < 4; ++i) {
            jump(i);
            var slide = findChild(hero, "vinylHeroSlide");
            var artwork = [slide.children.find(child => child instanceof House.RoundedPosterImage)];
            for (var row = 0; row < 4; ++row) {
                var tile = findChild(hero, "vinylHeroSideRow_" + row);
                artwork.push(tile.children.find(child => child instanceof House.RoundedPosterImage));
            }
            for (var image of artwork) {
                compare(String(image.activeSource), cover, hero.slideKind);
                tryCompare(image, "ready", true);
            }
        }
        compare(hero.currentSlide.item.id, main.id);
        compare(hero.currentSlide.item.cover, "");
    }
    function test_actionsKeepTypedItemsAndDistinctRadioDispatch() {
        jump(0); click("vinylHeroPlay"); click("vinylHeroOpenCover"); click("vinylHeroSave");
        compare(playSpy.count, 1); compare(playSpy.signalArguments[0][0].id, "topAlbum-main");
        compare(openSpy.count, 1); compare(saveSpy.count, 1);
        compare(saveSpy.signalArguments[0][0].id, "topAlbum-main");
        jump(1); click("vinylHeroPlay"); click("vinylHeroRadio");
        compare(playSpy.count, 2); compare(radioSpy.count, 1);
        compare(radioSpy.signalArguments[0][0].id, "topSong-main");
        jump(2); click("vinylHeroRadio"); click("vinylHeroOpenTitle");
        compare(radioSpy.count, 2); compare(openSpy.count, 2);
        compare(radioSpy.signalArguments[1][0].id, "topArtist-main");
        jump(3); click("vinylHeroPlay"); click("vinylHeroOpenCover");
        compare(playSpy.count, 3); compare(openSpy.count, 3);
        click("vinylHeroSideRow_0");
        compare(openSpy.signalArguments[3][0].id, "forYou-side-0");
    }
    function test_hideRequestsOwnerReplacementWithoutLocalHistory() {
        replaceHidden = true;
        jump(3);
        var oldId = hero.itemId;
        click("vinylHeroNotForMe");
        compare(hideSpy.count, 1);
        compare(hideSpy.signalArguments[0][0].id, oldId);
        tryCompare(hero, "itemId", "for-you-replacement");
        compare(hero.slideKind, "forYou");
        compare(hero.slideCount, 4);
        verify(hero.itemId !== oldId);
    }
    function laidOut() {
        var view = findChild(hero, "vinylHeroCarousel");
        for (var i = 1; i < view.count; ++i) {
            var a = view.itemAt(i - 1), b = view.itemAt(i);
            if (!a || !b || Math.abs(b.x - a.x - view.width) > 1) return false;
        }
        return true;
    }
    function test_republishKeepsSlidesLaidOutAndInPlace() {
        // Live Home republishes the hero while optional rows arrive, and
        // fullscreen toggles resize it. Neither may stack slides on top of each
        // other (blank or half-shifted hero) or jump back to the first slide.
        jump(1);
        var before = findChild(hero, "vinylHeroSlide");
        hero.slides = groups();                       // identical content
        wait(50);
        compare(hero.slideIndex, 1);
        verify(findChild(hero, "vinylHeroSlide") === before, "identical republish must not rebuild slides");
        // Hidden mid-slide (the loading gate / fullscreen flash) and resized.
        hero.slideIndex = 2; wait(60);
        hero.visible = false; hero.width = 1500; wait(150);
        hero.visible = true; wait(600);
        hero.slideIndex = 1; wait(600);
        var next = groups();
        next[1] = Object.assign({}, next[1], {kind:"topArtist"});   // same item, new group kind
        next[2] = Object.assign({}, next[2], {kind:"topSong"});
        hero.slides = next;
        tryVerify(laidOut, 3000, "slides must stay side by side after a republish");
        compare(hero.slideIndex, 1, "the shown item stays on screen when its group changes");
        compare(hero.itemId, "topSong-main");
        settle();
        hero.width = 1200; wait(100);
        jump(2);
        verify(laidOut());
    }
    function test_omittedGroupStaysOmitted() {
        hero.slides = groups().filter(function(s) { return s.kind !== "topSong"; });
        tryCompare(hero, "slideCount", 3);
        compare(JSON.stringify(hero.slides.map(function(s) { return s.kind; })),
                JSON.stringify(["topAlbum", "topArtist", "forYou"]));
    }
    function test_timerAdvancesAndHoverPauses() {
        var timer = findChild(hero, "vinylHeroTimer");
        verify(timer !== null);
        compare(timer.interval, 7000);
        mouseMove(test, width - 2, height - 2);
        tryCompare(timer, "running", true);
        mouseMove(hero, 60, 60);
        tryCompare(hero, "hovered", true);
        compare(timer.running, false);
        compare(hero.slideIndex, 0);
        mouseMove(test, width - 2, height - 2);
        tryCompare(hero, "hovered", false);
        tryCompare(timer, "running", true);
        tryCompare(hero, "slideIndex", 1, 8000);
    }
    function test_responsiveActionsAndSideRowsRemainInsideHero() {
        jump(3);
        for (var size of [360, 600, 1200]) {
            hero.width = size;
            tryCompare(hero, "height", size < 480 ? 440 : size < 760 ? 390 : 300);
            settle();
            for (var name of ["vinylHeroPlay", "vinylHeroOpenTitle", "vinylHeroNotForMe", "vinylHeroSideRow_3", "vinylHeroDot_3"]) {
                var target = findChild(hero, name);
                verify(target !== null && target.visible);
                var at = target.mapToItem(hero, 0, 0);
                verify(at.x >= -1 && at.y >= -1 && at.x + target.width <= hero.width + 1
                    && at.y + target.height <= hero.height + 1, name + " at width " + size);
            }
        }
    }
    function test_dotsStayInsideAfterInitiallyUnallocatedWidth() {
        hero.width = -36;
        hero.slides = groups().filter(function(group) { return group.kind !== "topArtist"; });
        wait(0);
        hero.width = 1172;
        tryCompare(hero, "height", 300);
        settle();
        for (var i = 0; i < 3; ++i) {
            var dot = findChild(hero, "vinylHeroDot_" + i);
            verify(dot !== null);
            var at = dot.mapToItem(hero, 0, 0);
            verify(at.x >= 30 && at.x + dot.width <= hero.width,
                "Dot " + i + " lies outside Hero: x=" + at.x);
            verify(at.y >= 0 && at.y + dot.height <= hero.height);
        }
    }
    function test_houseDefaultDelegateRemainsAvailable() {
        var house = createTemporaryObject(houseFactory, test,
            {width:1000, height:250, slides:[{title:"House default", blurb:"Unchanged"}]});
        verify(house !== null);
        var label = findChild(house, "featuredPrimaryLabel_0");
        verify(label !== null);
        compare(label.text, "Read");
        compare(house.kicker, "Featured");
        compare(house.primaryLabel, "Read");
        compare(house.secondaryLabel, "Details");
        compare(house.slideDelegate, null);
        compare(house.dotAutomationPrefix, "");
        compare(house.dotsBottomMargin, 26);
        houseSpy.target = house;
        houseSpy.clear();
        var primary = findChild(house, "featuredPrimaryAction_0");
        verify(waitForRendering(primary));
        mouseClick(primary);
        compare(houseSpy.count, 1);
        compare(houseSpy.signalArguments[0][0], 0);
        houseSpy.target = null;
    }
    function test_houseDefaultDotsKeepRightMargin() {
        var house = createTemporaryObject(houseFactory, test, {
            width:1000, height:250, dotAutomationPrefix:"houseDot",
            slides:[{title:"First"}, {title:"Second"}]
        });
        verify(house !== null);
        verify(waitForRendering(house));
        var strip = findChild(house, "houseDot_0").parent.parent;
        compare(strip.x + strip.width, house.width - house.dotsRightMargin);
        house.width = 360;
        tryCompare(house, "dotsRightMargin", 16);
        compare(strip.x + strip.width, house.width - 16);
    }
}
