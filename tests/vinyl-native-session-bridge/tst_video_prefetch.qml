import QtQuick
import QtTest
import Colosseum.Vinyl 1.0

// The matched video's stream is resolved quietly once the song is playing, so the
// camera click can commit at once. It never replaces or races the user's request.
TestCase {
    id: test
    name: "VinylVideoPrefetch"
    when: windowShown
    property var session
    property var source
    property var streams
    property string audioUrl
    property bool holdMatch
    property var heldMatch
    readonly property string goodUrl: "https://media.googlevideo.com/videoplayback"
    Component { id: sourceFactory; VideoTestSource {} }
    function init() {
        streams=[];holdMatch=false;heldMatch=null;
        var path=BridgeFixtures.createIdentityAudio();BridgeFixtures.changeIdentityAudio(path,120*8000);
        audioUrl="file:///"+path.replace(/\\/g,"/");
        source=sourceFactory.createObject(test);
        source.requested.connect(function(lane,id,operation,value,options) {
            if(lane==="play")Qt.callLater(function(){source.reply(lane,id,{trackId:value,url:audioUrl,provider:"youtube"},"");});
            if(lane==="video-match") {
                var reply=function(){source.reply(lane,id,{version:1,status:"ready",trackId:value,
                    sourceVideoId:value==="track-a" ? "abcdefghijk" : "bcdefghijkl",videoId:"YVkUvmDQ3HY"},"");};
                if(holdMatch)heldMatch=reply;else Qt.callLater(reply);
            }
            if(lane==="video-stream")streams.push({id:id,operation:operation,trackId:value,options:options});
        });
        var component=Qt.createComponent("../../qml/vinyl/VinylLiveSession.qml");
        compare(component.status,Component.Ready,component.errorString());
        session=component.createObject(test,{source:source,collectionStore:null,progressStore:null});
        session.shownEdition=session.normalize({id:"remote",origin:"youtube-music",title:"Album",artists:["Artist"],tracks:[
            {id:"track-a",videoId:"abcdefghijk",title:"Song A",artists:["Artist"],seconds:120,available:true},
            {id:"track-b",videoId:"bcdefghijkl",title:"Song B",artists:["Artist"],seconds:120,available:true}]});
    }
    function cleanup(){session.destroy();source.destroy();wait(0);}
    function play() {session.playTrack(0);tryCompare(session,"loaded",true);tryCompare(session,"hasVideo",true);session.paused=true;}
    function answer(request,url) {
        source.reply("video-stream",request.id,{version:1,trackId:request.trackId,videoId:"YVkUvmDQ3HY",
            url:url||goodUrl,headers:{},hasVideo:true,hasAudio:true},"");
    }
    function test_prefetch_fires_once_after_match_and_audio_loaded() {
        play();
        tryCompare(streams,"length",1,3000);
        compare(streams[0].operation,"resolveVideo");compare(streams[0].trackId,"track-a");
        compare(streams[0].options.videoId,"YVkUvmDQ3HY");
        verify(!session.videoBusy,"a prefetch is invisible to the user");
        wait(1200);compare(streams.length,1,"one prefetch per song");
    }
    function test_click_with_fresh_prefetch_commits_without_a_new_request() {
        play();tryCompare(streams,"length",1,3000);
        answer(streams[0]);wait(100);
        session.toggleVideo();
        verify(session.videoBusy);
        tryCompare(session,"videoShown",true);
        compare(streams.length,1,"the click must not ask the provider again");
    }
    function test_click_while_prefetch_is_in_flight_adopts_it() {
        play();tryCompare(streams,"length",1,3000);
        session.toggleVideo();
        verify(session.videoBusy);verify(session.videoSwitchCancellable);
        compare(streams.length,1,"the running resolve is adopted, not restarted");
        answer(streams[0]);
        tryCompare(session,"videoShown",true);
    }
    function test_expired_prefetch_is_ignored_and_resolves_normally() {
        play();tryCompare(streams,"length",1,3000);
        answer(streams[0],goodUrl+"?expire=1");wait(100);
        session.toggleVideo();
        verify(session.videoBusy);
        compare(streams.length,2,"an expired prefetch must not be committed");
        verify(!session.videoShown);
    }
    function test_track_change_drops_the_prefetch() {
        play();tryCompare(streams,"length",1,3000);
        answer(streams[0]);wait(100);
        session.next(1);tryCompare(session,"playingIndex",1);tryCompare(session,"loaded",true);tryCompare(session,"hasVideo",true);
        session.paused=true;
        tryCompare(streams,"length",2,3000);compare(streams[1].trackId,"track-b");
        session.toggleVideo();
        verify(session.videoBusy);verify(!session.videoShown,"track A's resource must not start track B's video");
        compare(streams.length,2);
    }
    function test_user_resolve_in_flight_suppresses_prefetch() {
        holdMatch=true;
        session.playTrack(0);tryCompare(session,"loaded",true);session.paused=true;
        tryVerify(function(){return heldMatch!==null;});
        heldMatch();tryCompare(session,"hasVideo",true);
        session.toggleVideo();
        verify(session.videoBusy);
        wait(1200);
        compare(streams.length,1,"only the user's own resolve is in flight");
    }
}
