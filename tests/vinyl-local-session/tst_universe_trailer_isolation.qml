import QtQuick
import QtTest
import Colosseum.Vinyl 1.0
import "../../qml/vinyl" as Vinyl
import "../../qml/vinyl/VinylLibraryProjection.js" as LibraryProjection

// Native queue/session and actual world projections; no external video fetch.
// Inject the native decoded notification at the renderer boundary. The test
// tracker observes the durable-history input port, not a real profile DB.
TestCase {
    id: test
    name: "UniverseTrailerIsolation"
    when: windowShown
    width: 1280; height: 720
    property var world
    property var source
    property var request
    property var store
    property var tracker
    Component { id: sourceFactory; VideoTestSource {} }
    Component {
        id: prefsFactory
        QtObject {
            property bool vinylTasteAnswered: true
            property var vinylTasteArtistIds: ["artist:a","artist:b","artist:c","artist:d","artist:e"]
            property bool keepActivityHistory: true
            signal vinylTasteChanged()
        }
    }
    Component {
        id: storeFactory
        QtObject {
            property var entries: ({})
            property var actions: []
            property int revision: 0
            property bool healthy: true
            function newSessionId() { return "trailer-test-" + (actions.length+1); }
            function recordMusicAction(fact) { actions=actions.concat([fact]); }
            function record(entry) { recordSilent(entry); }
            function recordSilent(entry) {
                var next=Object.assign({},entries);
                next[entry.kind+"/"+entry.id]=JSON.parse(JSON.stringify(entry));
                entries=next;revision++;
            }
            function recent(kind,count) {
                var matches=Object.keys(entries).map(k=>entries[k]).filter(e=>e.kind===kind);
                return count>0 ? matches.slice(0,count) : matches;
            }
            function get(kind,id) { return entries[kind+"/"+id] || {}; }
            function forget(kind,id) {
                var next=Object.assign({},entries);delete next[kind+"/"+id];entries=next;revision++;
            }
        }
    }
    Component {
        id: trackerFactory
        QtObject {
            property var starts: []
            property var activeIdentity: null
            property var chronology: []
            function begin(identity,id) {
                starts=starts.concat([identity]);activeIdentity=identity;
            }
            // Model the durable port using a qualified sample from the native
            // session. Production activation thresholds are covered by native
            // ActivityPlaybackTracker tests, not this test double.
            function sample(position,duration,rate,qualified) {
                if(!qualified || !activeIdentity || chronology.length) return;
                var i=activeIdentity;
                chronology=[{kind:"music",id:i.itemKey,title:i.title,albumTitle:i.itemLabel,
                    artist:i.musicTrack.artist,origin:i.musicTrack.origin,videoId:i.musicTrack.videoId,
                    seconds:i.musicTrack.seconds,lastActivityAt:Date.now()}];
            }
            function playbackStateChanged(playing,position,duration) {}
            function discontinuity(position,duration,rate) {}
            function naturalEof(position,duration) {}
            function endSession(position,duration) { activeIdentity=null; }
        }
    }
    Component { id: worldFactory; Vinyl.VinylAppWorld { width:1280;height:720;hostReady:true;deferInitialRestore:true } }
    function init() {
        source=createTemporaryObject(sourceFactory,test);verify(source!==null);
        var prefs=createTemporaryObject(prefsFactory,test);verify(prefs!==null);
        store=createTemporaryObject(storeFactory,test);verify(store!==null);
        tracker=createTemporaryObject(trackerFactory,test);verify(tracker!==null);
        world=createTemporaryObject(worldFactory,test);verify(world!==null);
        world.worldData.preferencesStore=prefs;
        world.session.source=source;
        world.session.progressStore=store;
        world.session.activityRecorder=tracker;
        world.session.activitySink=store;
        world.session.activityPreferences=prefs;
        // Prevent the actual mpv renderer from opening a URL: the same backend
        // receives a synthetic decoded notification for both occurrences.
        world.session.videoSurface=null;
        source.requested.connect(function(lane,id,op,value,options) {
            if(lane==="video-stream") request={lane:lane,id:id,trackId:value,options:options};
        });
        tryCompare(world,"canEnterVinyl",true);
    }
    function startVideo(ephemeral) {
        var s=world.session;
        request=null;
        var record={videoId:"UrJmNU1GeMg",title:"Fixture video",seconds:120};
        if(ephemeral)s.playArtistVideo(record,"","",true);
        else s.playArtistVideo(record,"Fixture artist","ytm:artist:UCedvOgsKFzcK3hA5taf3KoQ");
        tryVerify(()=>request!==null);
        compare(request.options.videoId,record.videoId);
        source.reply(request.lane,request.id,{version:1,trackId:request.trackId,videoId:record.videoId,
            url:"https://media.googlevideo.com/videoplayback",headers:{},hasVideo:true,hasAudio:true},"");
        tryVerify(()=>s.player!==null);
        var player=s.player;
        compare(player.playbackGeneration,0,"The fixture must not open the remote URL");
        player.nativePlaybackEvent("loaded",1,0,120,player.playbackGeneration,BridgeFixtures.monotonicMs(),1);
        tryCompare(s,"loaded",true);
        tryCompare(s,"sourceState","playing");
        verify(!s.paused);
        s.snapshot();
    }
    function recentCards() {
        var rows=LibraryProjection.project(null,{}, {ok:true,enabled:true,chronology:tracker.chronology}, []);
        var row=rows.find(r=>r.key==="recently-played");
        return row ? row.items : [];
    }
    function test_trailerDoesNotEnterMusicAndSameVideoStillDoes() {
        var s=world.session;
        startVideo(true);
        compare(s.queue.length,1);
        verify(s.ephemeralTrailer);
        verify(!s.activityActive);
        compare(tracker.starts.length,0);
        compare(store.actions.length,0);
        compare(store.recent("music",0).length,0);
        compare(Object.keys(store.get("music-session","vinyl")).length,0);
        verify(!s.musicPlaying);
        verify(!world.hudHasMedia);
        verify(!world.hudHasLoadedMedia);
        compare(world.worldData.continueListeningRow.items.length,0);
        // Explicitly exercise the history sampling and close paths.
        s.activitySample(true);
        compare(recentCards().length,0);
        s.clearQueue();
        compare(s.queue.length,0);
        compare(store.recent("music",0).length,0);
        verify(!!store.get("music-session","vinyl").resume.backendState);
        verify(JSON.stringify(store.get("music-session","vinyl")).indexOf("UrJmNU1GeMg")<0);
        compare(tracker.starts.length,0);
        compare(recentCards().length,0);

        startVideo(false);
        verify(!s.ephemeralTrailer);
        verify(s.activityActive);
        compare(tracker.starts.length,1);
        compare(tracker.starts[0].musicTrack.videoId,"UrJmNU1GeMg");
        verify(s.musicPlaying);
        verify(world.hudHasMedia);
        verify(world.hudHasLoadedMedia);
        compare(store.recent("music",0).length,1);
        compare(world.worldData.continueListeningRow.items.length,1);
        // Verify the actual activity port receives the correct music identity,
        // then model a qualified history entry and check the actual projection.
        tracker.sample(12000,120000,1000,true);
        compare(recentCards().length,1);
        compare(recentCards()[0].title,"Fixture video");
    }
}
