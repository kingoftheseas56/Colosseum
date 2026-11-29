import QtQuick
import QtTest
import Colosseum.Vinyl 1.0
import "../../qml/vinyl" as Vinyl

// A playing song filed under a single (or none) shows its real album once the
// provider answers, and a click opens that album. Playback never waits for it.
TestCase {
    id: test
    name: "VinylSongAlbumResolution"
    width: 1280; height: 850; visible: true
    when: windowShown
    property var calls: []
    property var live
    VideoTestSource { id: source }
    Connections {
        target: source
        function onRequested(lane, id, operation, value, options) {
            test.calls = test.calls.concat([{lane: lane, id: id, operation: operation, value: value}]);
        }
    }
    QtObject {
        id: preferences
        property bool vinylTasteAnswered: true
        property var vinylTasteArtists: []
        property bool keepActivityHistory: false
        signal vinylTasteChanged()
        function setVinylTasteSelections(answered, artists) {vinylTasteAnswered = answered; vinylTasteArtists = artists; vinylTasteChanged(); return true;}
    }
    QtObject {
        id: collection
        property int revision: 0
        property bool healthy: true
        property string persistenceError: ""
        function items(world) {return [];}
        function has(world, id) {return false;}
    }
    QtObject {
        id: progress
        property bool healthy: true
        property string persistenceError: ""
        function recent(kind, count) {return [];}
        function get(kind, id) {return null;}
        function record(entry) {}
        function recordSilent(entry) {}
    }
    Component {
        id: world
        Vinyl.VinylLiveWorld {
            width: 1280; height: 850; deferInitialRestore: true
            session.source: source
            session.collectionStore: collection
            session.progressStore: progress
            session.activityPreferences: preferences
            worldData.preferencesStore: preferences
        }
    }
    readonly property string video: "Obim8BYGnOE"
    function songRecord(extra) {
        return {id: "ytm:track:" + video, browseId: "ytm:track:" + video, type: "Song", origin: "youtube-music",
            title: "Till I Collapse (feat. Nate Dogg)", artists: ["Eminem"], artistIds: [], cover: "",
            tracks: [Object.assign({id: "rec-1", videoId: video, title: "Till I Collapse (feat. Nate Dogg)",
                artists: ["Eminem"], artistIds: [], seconds: 297, available: true}, extra || {})]};
    }
    function songAlbumCalls() {return calls.filter(function(c) {return c.operation === "songAlbum";});}
    function answer(album, video) {
        var call = songAlbumCalls().slice(-1)[0];
        verify(call !== undefined, "a songAlbum request was made");
        source.reply(call.lane, call.id, {version: 1, videoId: video || call.value, album: album,
            source: "youtube-music", fetchedAt: "2026-11-29T00:00:00.000Z"}, "");
    }
    function start(record) {
        var picks = [];
        ["UCaaaaaaaaaaaaaaaaaaaaaa", "UCbbbbbbbbbbbbbbbbbbbbbb", "UCcccccccccccccccccccccc", "UCdddddddddddddddddddddd", "UCeeeeeeeeeeeeeeeeeeeeee"].forEach(function(id, i) {
            picks.push({key: JSON.stringify(["youtube-music", "artist", id]), kind: "artist", provider: "youtube-music", providerId: id, name: "Fixture " + i, image: "", mappingStatus: "unmapped"});
        });
        preferences.setVinylTasteSelections(true, picks);
        live = createTemporaryObject(world, test);
        verify(live !== null);
        tryCompare(live, "canEnterVinyl", true);
        calls = [];
        live.session.playSongs([{album: record, index: 0}], false);
        compare(live.session.playingTrack.videoId, video);
    }
    function cleanup() {if (live) {live.destroy(); live = null;} wait(0);}

    function test_singleLikeSongGetsItsRealAlbumAndTheClickOpensIt() {
        start(songRecord());
        tryVerify(function() {return songAlbumCalls().length === 1;});
        var request = songAlbumCalls()[0];
        compare(request.lane, "song-album");
        compare(request.value, video);
        compare(live.session.playingAlbum.name, "", "the song title is never shown as its album");
        answer({name: "The Eminem Show", browseId: "MPREb_6hyn9PhqicQ"});
        compare(live.session.playingAlbum.name, "The Eminem Show");
        compare(live.session.playingAlbum.browseId, "MPREb_6hyn9PhqicQ");
        live.showSong();
        compare(live.page, "song");
        var action = findChild(live, "vinylSongAlbum");
        verify(action !== null && action.visible && action.enabled);
        calls = [];
        // Activation is the same signal a click raises; the page test covers the pointer.
        action.triggered();
        var browse = calls.filter(function(c) {return c.lane === "browse" && c.operation === "album";});
        compare(browse.length, 1);
        compare(browse[0].value, "MPREb_6hyn9PhqicQ");
    }
    function test_singleTypedAlbumNamedAfterTheSongIsReplaced() {
        var single = {id: "single-1", browseId: "MPREb_single00001", type: "Single", origin: "youtube-music", title: "Till I Collapse",
            artists: ["Eminem"], artistIds: [], cover: "", tracks: [{id: "rec-1", videoId: video, title: "Till I Collapse", artists: ["Eminem"], seconds: 297, available: true}]};
        start(single);
        tryVerify(function() {return songAlbumCalls().length === 1;});
        compare(live.session.playingAlbum.name, "Till I Collapse", "until the answer, the filed single");
        answer({name: "The Eminem Show", browseId: "MPREb_6hyn9PhqicQ"});
        compare(live.session.playingAlbum.name, "The Eminem Show");
    }
    function test_aRealSingleIsKept() {
        start(songRecord());
        tryVerify(function() {return songAlbumCalls().length === 1;});
        answer({name: "Real Single", browseId: "MPREb_single00001"});
        compare(live.session.playingAlbum.name, "Real Single");
    }
    function test_aRowsOwnAlbumIsUsedAtOnceAndKeptWithoutAnAnswer() {
        start(songRecord({albumName: "The Eminem Show", albumBrowseId: "MPREb_6hyn9PhqicQ"}));
        compare(live.session.playingAlbum.name, "The Eminem Show", "the row's own album is used at once");
        tryVerify(function() {return songAlbumCalls().length === 1;});
        answer(null);
        compare(live.session.playingAlbum.name, "The Eminem Show", "no answer keeps the row's album");
    }
    function test_aFailedLookupLeavesTheOriginal() {
        start(songRecord());
        tryVerify(function() {return songAlbumCalls().length === 1;});
        var call = songAlbumCalls()[0];
        source.reply(call.lane, call.id, {}, "YouTube is unavailable for this request. Try again.");
        compare(live.session.playingAlbum.name, "");
        compare(live.session.playingAlbum.external, true);
    }
    function test_aStaleAnswerForAnotherSongIsIgnored() {
        start(songRecord());
        tryVerify(function() {return songAlbumCalls().length === 1;});
        answer({name: "Wrong Album", browseId: "MPREb_wrong000001"}, "zzzzzzzzzzz");
        compare(live.session.playingAlbum.name, "");
    }
    function test_aRealAlbumIsNeverLookedUp() {
        var album = {id: "album-1", browseId: "MPREb_6hyn9PhqicQ", type: "Album", origin: "youtube-music", title: "The Eminem Show",
            artists: ["Eminem"], artistIds: [], cover: "", tracks: [{id: "rec-1", videoId: video, title: "Till I Collapse (feat. Nate Dogg)", artists: ["Eminem"], seconds: 297, available: true}]};
        start(album);
        wait(50);
        compare(songAlbumCalls().length, 0);
        compare(live.session.playingAlbum.name, "The Eminem Show");
        compare(live.session.playingAlbum.external, false);
    }
    function test_playbackIsRequestedWithoutWaitingForTheAlbum() {
        start(songRecord());
        tryVerify(function() {return calls.some(function(c) {return c.lane === "play";});}, 3000, "playback starts at once");
    }
}
