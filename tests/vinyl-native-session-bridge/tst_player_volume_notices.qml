import QtQuick
import QtTest
import Colosseum.Vinyl 1.0

// Player bar plumbing in the real session: volume/mute survive track changes,
// a catalogue track never starts a per-song torrent lookup, and one-time notices
// (skipped track) disappear by themselves instead of staying as a caption.
TestCase {
    id: test
    name: "VinylPlayerVolumeNotices"
    when: windowShown
    property var session
    property var source
    property var calls
    property bool failFirst
    property string audioUrl
    Component { id: sourceFactory; VideoTestSource {} }
    function init() {
        calls=[];failFirst=false;
        var path=BridgeFixtures.createIdentityAudio();BridgeFixtures.changeIdentityAudio(path,120*8000);
        audioUrl="file:///"+path.replace(/\\/g,"/");
        source=sourceFactory.createObject(test);
        source.requested.connect(function(lane,id,operation,value,options) {
            if(lane!=="play")return;
            calls.push({operation:operation,trackId:value,options:options});
            if(failFirst && value==="track-a")Qt.callLater(function(){source.reply(lane,id,{},"Not available");});
            else Qt.callLater(function(){source.reply(lane,id,{trackId:value,url:audioUrl,provider:"youtube"},"");});
        });
        var component=Qt.createComponent("../../qml/vinyl/VinylLiveSession.qml");
        compare(component.status,Component.Ready,component.errorString());
        session=component.createObject(test,{source:source,collectionStore:null,progressStore:null});
        session.shownEdition=session.normalize({id:"remote",origin:"youtube-music",title:"Album",artists:["Artist"],tracks:[
            {id:"track-a",videoId:"abcdefghijk",title:"Song A",artists:["Artist"],seconds:120,available:true},
            {id:"track-b",videoId:"bcdefghijkl",title:"Song B",artists:["Artist"],seconds:120,available:true}]});
    }
    function cleanup(){session.destroy();source.destroy();wait(0);}
    function test_volume_and_mute_reach_the_player_and_survive_the_next_track() {
        session.playTrack(0);tryCompare(session,"loaded",true);
        compare(session.volume,100);compare(session.mute,false);
        session.volume=37;session.mute=true;
        tryCompare(session.player,"volume",37);tryCompare(session.player,"mute",true);
        session.next(1);tryCompare(session,"playingIndex",1);tryCompare(session,"loaded",true);
        tryCompare(session.player,"volume",37);tryCompare(session.player,"mute",true);
        compare(session.volume,37);compare(session.mute,true);
        session.mute=false;tryCompare(session.player,"mute",false);
        session.volume=500;compare(session.volume,100);
    }
    function test_volume_set_before_any_playback_applies_to_the_first_track() {
        session.volume=22;session.mute=true;
        session.playTrack(0);tryCompare(session,"loaded",true);
        tryCompare(session.player,"volume",22);tryCompare(session.player,"mute",true);
    }
    function test_catalogue_track_never_starts_a_torrent_lookup() {
        session.playTrack(0);tryCompare(session,"loaded",true);
        wait(300);session.next(1);tryCompare(session,"playingIndex",1);tryCompare(session,"loaded",true);wait(300);
        verify(calls.length>=2);
        for(var i=0;i<calls.length;i++)
            verify(!calls[i].options || calls[i].options.source!=="torrent","call "+i+" must not ask for a torrent");
        verify(!session.torrentBusy);compare(session.torrentError,"");
    }
    function test_skipped_notice_shows_then_disappears() {
        failFirst=true;session.noticeDuration=300;
        session.playTrack(0);
        tryCompare(session,"notice","Skipped Song A: not available.");
        tryCompare(session,"notice","",2000);
    }
    function test_notice_timeout_restarts_for_a_newer_notice() {
        session.noticeDuration=400;
        session.showNotice("first");wait(250);session.showNotice("second");wait(250);
        compare(session.notice,"second","the newer notice has its own full duration");
        tryCompare(session,"notice","",1500);
    }
    function test_download_notice_is_a_one_time_bar_notice() {
        session.noticeDuration=300;
        session.downloadNotice="Added to Downloads";
        tryCompare(session,"notice","Added to Downloads");
        compare(session.downloadNotice,"","no standing caption is left behind");
        tryCompare(session,"notice","",2000);
        session.downloadNotice="Added to Downloads";
        tryCompare(session,"notice","Added to Downloads");
    }
}
