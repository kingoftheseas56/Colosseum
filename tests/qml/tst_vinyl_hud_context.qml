import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylHudContext"
    when: windowShown
    property var host
    property var viewed
    property var bar
    // Exercise the production HUD and popup directly; the world prototype imports
    // catalogue fixtures which are not part of this isolated QML source checkout.
    Component {
        id: hudFactory
        Window {
            id: hudWindow
            width: 1280; height: 720; visible: true
            property alias pageData: playback
            property string page: "song"
            property bool videoFullscreen: false
            property bool ready: true
            property bool browsingSong: true
            property int videoRoutes: 0
            property string videoTargetTitle: ""
            Vinyl.VinylPageData {
                id: playback
                frozen: true
                property string sourceKind: "youtube"
                property bool loaded: true
                property bool videoBusy: false
                property bool videoSwitchCancellable: false
                property string videoError: ""
            }
            Item { id: backdrop; anchors.fill: parent }
            Vinyl.VinylSongPage {
                id: songPage
                anchors.fill: parent
                anchors.bottomMargin: hud.height + 12
                pageData: hudWindow.browsingSong ? hud.songData : playback
                browseMode: hudWindow.browsingSong && hud.showSongPlay
                visible: hudWindow.page === "song"
                videoFullscreen: hudWindow.videoFullscreen
                onVideoFullscreenRequested: hudWindow.videoFullscreen = !hudWindow.videoFullscreen
                onPlayRequested: hud.selectedSongPlayRequested()
            }
            Vinyl.VinylPlayerBar {
                id: hud
                width: hudWindow.width
                y: hudWindow.height - height
                pageData: playback
                page: hudWindow.page
                backdrop: backdrop
                videoFullscreen: hudWindow.videoFullscreen
                onVideoRequested: {
                    hudWindow.browsingSong=false;
                    hudWindow.page="song";
                    hudWindow.videoRoutes++;
                    hudWindow.videoTargetTitle=playback.playingTrack.title;
                    playback.toggleVideo();
                }
                onVideoFullscreenRequested: hudWindow.videoFullscreen = !hudWindow.videoFullscreen
            }
        }
    }
    Component {
        id: viewedFactory
        Vinyl.VinylPageData {
            frozen: true
            property bool personalEnabled: true
            property bool saved: false
            property int playlists: 0
            property int enqueues: 0
            property bool canDownloadPlayingSong: true
            property bool downloadedPlayingSong: false
            property int downloads: 0
            function downloadPlayingSong() { downloads++; }
            property bool videoBusy: false
            property bool videoSwitchCancellable: false
            function songIsSaved() { return saved; }
            function togglePlayingSongSaved() { saved = !saved; }
            function addPlayingSongToPlaylist() { playlists++; }
            function enqueuePlayingSong(next) { enqueues++; }
        }
    }
    Component {
        id: emptyPlaybackFactory
        QtObject {
            property int playingIndex: -1
            property var playingTrack: ({title:""})
            property var playingEdition: ({id:"",name:"",artist:"",cover:""})
            property string sourceState: "idle"
            property string sourceKind: ""
            property bool paused: true
            property bool canNext: false
            property bool canPrev: false
            property real position: 0
            property real duration: 0
            function artwork(url) { return url || ""; }
            function formatTime(value) { return "0:00"; }
        }
    }
    SignalSpy { id: queueSpy; target: test.bar ? test.bar.pageData : null; signalName: "queueRequested" }
    SignalSpy { id: playSpy; target: test.bar; signalName: "selectedSongPlayRequested" }
    function item(name) {
        return findChild(host,name);
    }
    function countNamed(parent, name) {
        var count = parent.objectName === name ? 1 : 0;
        var children = parent.children || [];
        for(var i=0;i<children.length;i++) count += countNamed(children[i],name);
        return count;
    }
    function init() {
        host=hudFactory.createObject(null);
        verify(host !== null);
        host.pageData.frozen=true;host.pageData.setFixture("thriller");host.page="song";
        tryCompare(host,"ready",true);
        viewed=viewedFactory.createObject(host.contentItem);
        viewed.setFixture("without-me");
        bar=findChild(host,"vinylPlayerBar");
        bar.songPageData=viewed;bar.showSongPlay=true;
        waitForRendering(host.contentItem);
        playSpy.clear();queueSpy.clear();
    }
    function cleanup() {
        if(host){host.close();host.destroy();}
        bar=null;viewed=null;host=null;
    }
    function test_readerToolsUseViewedSongWithoutChangingPlayback() {
        var owner=bar.pageData, key=bar.currentSeekTrackKey, position=owner.position;
        verify(!owner.lyricsShown);verify(!viewed.lyricsShown);
        mouseClick(item("vinylBarLyrics"));
        verify(viewed.lyricsShown);verify(!owner.lyricsShown);
        mouseClick(item("vinylBarNotes"));
        verify(viewed.autoNotes);verify(!owner.autoNotes);
        compare(bar.pageData,owner);compare(owner.position,position);compare(bar.currentSeekTrackKey,key);
        verify(findChild(host,"vinylSongBrowseActions")===null);
    }
    function test_firstViewedSongCanPlayWithoutAnExistingSession() {
        var empty=emptyPlaybackFactory.createObject(host.contentItem);
        bar.pageData=empty;
        verify(!bar.hasPlayingSong);
        compare(bar.displayedSong,empty);
        verify(!item("vinylBarPlay").enabled);
        verify(item("vinylSongPlay").enabled);
        mouseClick(item("vinylSongPlay"));
        compare(playSpy.count,1);verify(empty.paused);
        verify(!item("vinylBarSeek").enabled);
    }
    function test_fullscreenControlSignalsWithoutChangingPlayback() {
        viewed.videoShown=true;
        var owner=bar.pageData, position=owner.position, paused=owner.paused;
        verify(item("vinylBarFullscreen").visible);
        compare(item("vinylBarFullscreen").accessibleName,"Enter fullscreen");
        waitForRendering(host.contentItem);
        mouseClick(item("vinylBarFullscreen"));
        compare(host.videoFullscreen,true);
        compare(bar.videoFullscreen,true);
        compare(item("vinylBarFullscreen").accessibleName,"Exit fullscreen");
        mouseClick(item("vinylBarFullscreen"));
        compare(host.videoFullscreen,false);
        compare(owner.position,position);
        compare(owner.paused,paused);
        compare(bar.songData,viewed);
        compare(bar.pageData,owner);
    }
    function test_collectionActionsUseViewedSongAndQueueUsesPlayback() {
        var owner=bar.pageData, key=bar.currentSeekTrackKey;
        waitForRendering(host.contentItem);
        mouseClick(item("vinylBarLike"));
        verify(viewed.saved);
        verify(item("vinylBarLike").selected);
        mouseClick(item("vinylBarDownload"));
        compare(viewed.downloads,1);
        mouseClick(item("vinylSongPlaylist"));
        compare(viewed.playlists,1);
        compare(findChild(item("vinylSongPage"),"vinylSongNext"),null);
        compare(findChild(item("vinylSongPage"),"vinylSongQueue"),null);
        mouseClick(item("vinylBarQueue"));
        compare(queueSpy.count,1);
        compare(bar.pageData,owner);
        compare(bar.currentSeekTrackKey,key);
    }
    function test_downloadedSongIsAnInertStateNotAnAction() {
        waitForRendering(host.contentItem);
        const button = item("vinylBarDownload");
        compare(button.accessibleName, "Download");
        const before = viewed.downloads;
        viewed.downloadedPlayingSong = true;
        compare(button.accessibleName, "Downloaded");
        compare(button.glyph, "downloaded");
        verify(button.selected, "filled/gold state");
        compare(button.opacity, 1, "a state, not a dimmed action");
        compare(button.ToolTip.text, "Downloaded");
        mouseClick(button);
        button.activate();
        compare(viewed.downloads, before, "pressing Downloaded must never download again");
        viewed.downloadedPlayingSong = false;
        compare(button.accessibleName, "Download");
        mouseClick(button);
        compare(viewed.downloads, before + 1);
    }
    function test_videoLoadShowsSpinnerOnBarAndCoverAndCancelOnHover() {
        host.browsingSong=false;
        var owner=host.pageData, tool=item("vinylBarVideo");
        waitForRendering(host.contentItem);
        verify(!item("vinylBarVideoLoading").visible);verify(!item("vinylSongVideoLoading").visible);
        owner.videoSwitchCancellable=true;owner.videoBusy=true;
        verify(item("vinylBarVideoLoading").visible,"bar spinner while cancellable");
        verify(item("vinylSongVideoLoading").visible,"cover spinner until frames appear");
        verify(tool.enabled);
        compare(tool.accessibleName,"Loading video... click to cancel");
        mouseMove(tool,tool.width/2,tool.height/2);
        tryVerify(function(){return !item("vinylBarVideoLoading").visible;});
        verify(item("vinylBarVideoGlyph").visible,"cancel cross on hover");
        mouseMove(host.contentItem,5,5);
        tryVerify(function(){return item("vinylBarVideoLoading").visible;});
        owner.videoSwitchCancellable=false;
        verify(item("vinylBarVideoLoading").visible,"spinner when not cancellable");
        owner.videoBusy=false;
        verify(!item("vinylBarVideoLoading").visible);verify(!item("vinylSongVideoLoading").visible);
    }
    function test_videoRequestsRouteToPlayingSongBeforeToggling() {
        var owner=bar.pageData;
        host.page="album";
        verify(host.browsingSong);
        verify(item("vinylSongPage").pageData===viewed);
        viewed.videoShown=true;
        owner.videoShown=false;
        mouseClick(item("vinylBarVideo"));
        compare(host.page,"song");verify(!host.browsingSong);
        compare(host.videoRoutes,1);
        compare(host.videoTargetTitle,owner.playingTrack.title);
        compare(item("vinylSongPage").pageData,owner);
        verify(owner.videoShown);verify(viewed.videoShown);
        mouseClick(item("vinylBarVideo"));
        verify(!owner.videoShown);verify(viewed.videoShown);
        compare(host.videoRoutes,2);
        compare(bar.pageData,owner);
    }
    function test_transportAndScrubKeepPlayingContext() {
        var owner=bar.pageData, start=owner.position, viewedPosition=viewed.position;
        mouseClick(item("vinylBarPlay"));
        verify(owner.paused);
        verify(!viewed.paused);
        var seek=item("vinylBarSeek");
        bar.beginScrub(seek.width / 4);
        verify(bar.scrubbing);
        compare(owner.position,start);
        bar.commitScrub(seek.width / 2);
        verify(!bar.scrubbing);
        compare(owner.position,owner.duration / 2);
        compare(viewed.position,viewedPosition);
        bar.beginScrub(0);
        bar.cancelScrub();
        compare(owner.position,owner.duration / 2);
    }
    function test_seekKeyboardAndTrackChangeKeepPlayingIdentity() {
        var owner=bar.pageData,viewedPosition=viewed.position,seek=item("vinylBarSeek");
        owner.position=40;seek.forceActiveFocus();keyClick(Qt.Key_Right);
        compare(owner.position,45);compare(viewed.position,viewedPosition);
        bar.beginScrub(seek.width*0.8);verify(bar.scrubbing);
        var oldKey=bar.currentSeekTrackKey;
        owner.next(1);verify(bar.currentSeekTrackKey!==oldKey);verify(!bar.scrubbing);
        var newPosition=owner.position;bar.commitScrub(seek.width*0.8);compare(owner.position,newPosition);
    }
    function test_sourceReadinessChangeCancelsScrubWithoutLateCommit() {
        var owner=bar.pageData,position=owner.position,seek=item("vinylBarSeek");
        bar.beginScrub(seek.width*0.8);verify(bar.scrubbing);
        owner.sourceState="resolving";verify(!bar.scrubbing);verify(!seek.enabled);
        owner.sourceState="playing";bar.commitScrub(seek.width*0.8);
        compare(owner.position,position);
        bar.beginScrub(seek.width*0.4);seek.forceActiveFocus();keyClick(Qt.Key_Escape);
        verify(!bar.scrubbing);compare(owner.position,position);
    }
    function test_albumRetainsTransportAndQueue() {
        bar.page="album";
        waitForRendering(host.contentItem);
        compare(bar.height,72);
        var play=item("vinylBarPlay");
        compare(play.mapToItem(bar,play.width/2,0).x,bar.transportCenter);
        verify(item("vinylBarQueue").visible);
        compare(findChild(bar,"vinylSongSave"),null);
        compare(findChild(bar,"vinylBarDownload").visible,false,"the slim bar has no Download");
        compare(findChild(bar,"vinylBarLike").visible,false,"the slim bar has no Like");
        verify(findChild(bar,"vinylBarVideo")!==null);
        mouseClick(item("vinylBarQueue"));
        compare(queueSpy.count,1);
    }
    function test_barIsSlimOnEveryBrowsingWidth_data() {
        return [{tag:"desktop",width:1280},{tag:"actual",width:1028},{tag:"medium",width:800},
            {tag:"desktop-minimum",width:700},{tag:"below-desktop-minimum",width:699},
            {tag:"phone",width:360},{tag:"wide-phone",width:480}];
    }
    function test_barIsSlimOnEveryBrowsingWidth(data) {
        bar.width = data.width;
        host.page = "album";
        verify(bar.height <= 80);
        compare(item("vinylBarOpenSong").width, 44);
        compare(item("vinylBarSeek").y, 0);
        for (const name of ["vinylBarSources", "vinylBarYouTube", "vinylBarTankorent", "vinylBarClose"])
            tryVerify(() => findChild(bar, name) === null, 1000, name + " must not exist on a browsing page");
        verify(item("vinylBarMinimise").visible);
        compare(item("vinylBarMinimise").accessibleName, "Minimise");
        verify(item("vinylBarMute").visible);
        verify(!item("vinylBarVolumeInline").visible, "the inline slider is a song-page control; the slim bar uses a hover popup");

        host.page = "song";
        const wide = data.width >= 700;
        compare(bar.height, wide ? 104 : 164);
        compare(item("vinylBarSeek").y, wide ? 69 : 128);
        verify(item("vinylBarMute").visible);
        verify(item("vinylBarVolumeInline").visible);
        tryVerify(() => findChild(bar, "vinylBarMinimise") === null);
        compare(findChild(bar,"vinylSongSave"),null);
        verify(item("vinylBarDownload").visible&&item("vinylBarLike").visible,"the full bar carries Download and Like");
        verify(item("vinylBarDownload").x+item("vinylBarDownload").width<=item("vinylBarLike").x);
        verify(item("vinylBarLike").x+item("vinylBarLike").width<=item("vinylBarVideo").x);
        verify(findChild(bar,"vinylBarVideo")!==null);
        compare(findChild(bar,"vinylBarLyrics"),null);
        compare(findChild(bar,"vinylSongPlay"),null);
        verify(item("vinylSongPageActions").visible);
        compare(item("vinylSongPlaylist").accessibleDescription,"For "+viewed.playingTrack.title);
        compare(countNamed(host.contentItem,"vinylSongPlaylist"),1);
        compare(countNamed(host.contentItem,"vinylBarLike"),1);
        compare(countNamed(host.contentItem,"vinylBarDownload"),1);
        verify(!item("vinylSongSave").visible,"Like moved to the player bar");
    }
    function test_resolvingRetainsIdentityAndDisablesTransportUntilReady() {
        var owner=bar.pageData,track=owner.playingTrack,key=bar.currentSeekTrackKey;
        owner.sourceState="resolving";
        verify(bar.busy);
        verify(item("vinylBarLoading").running);
        verify(!item("vinylBarPlay").enabled);
        verify(!item("vinylBarSeek").enabled);
        compare(bar.displayedSong,owner);
        compare(owner.playingTrack,track);
        compare(bar.currentSeekTrackKey,key);
        compare(item("vinylBarNowPlaying").accessibleName,"Now playing: "+track.title);
        owner.sourceState="playing";
        verify(!bar.busy);
        verify(!item("vinylBarLoading").running);
        verify(item("vinylBarPlay").enabled);
        verify(item("vinylBarSeek").enabled);
        compare(owner.playingTrack,track);
        compare(bar.currentSeekTrackKey,key);
    }
    function test_slimProgressHoversAndSeeks() {
        host.page = "album";
        const owner = bar.pageData, seek = item("vinylBarSeek");
        const pointer = item("vinylBarSeekPointer"), line = item("vinylBarProgressTrack");
        const original = owner.position;
        mouseMove(bar, 40, bar.height - 3);
        compare(line.height, 3);
        mouseMove(pointer, 40, 4);
        tryCompare(line, "height", 6);
        mousePress(pointer, pointer.width / 4, 4);
        verify(bar.scrubbing);
        mouseMove(pointer, pointer.width / 2, 4);
        compare(owner.position, original, "Drag only previews the position");
        compare(bar.displayedPosition, owner.duration / 2);
        mouseRelease(pointer, pointer.width / 2, 4);
        compare(owner.position, owner.duration / 2);
        const quarterX = Math.round(pointer.width / 4);
        const quarterPosition = quarterX / pointer.width * owner.duration;
        mouseClick(pointer, quarterX, 4);
        compare(owner.position, quarterPosition);
        seek.forceActiveFocus();
        keyClick(Qt.Key_Right);
        compare(owner.position, quarterPosition + 5);
        verify(item("vinylBarArtist").text.includes(" · ") && item("vinylBarArtist").text.includes(" / "));
    }
    function test_slimVideoOnlyAppearsWhenAvailable() {
        host.page = "album";
        verify(item("vinylBarVideo").visible);
        host.pageData.playingEdition = Object.assign({}, host.pageData.playingEdition,
            {hasVideo: false, artist: "Fixture artist"});
        verify(!host.pageData.hasVideo);
        verify(!item("vinylBarVideo").visible);
        host.page = "song";
        verify(item("vinylBarVideo").visible);
        verify(!item("vinylBarVideo").enabled);
    }

    function test_controlsDoNotOverlap_data() {
        var rows = [{tag:"phone",width:360,height:164,page:"song"},
            {tag:"wide-phone",width:480,height:164,page:"song"},
            {tag:"wide-slim",width:1280,height:72,page:"home"},
            {tag:"with-dock",width:966,height:72,page:"home"}];
        for (const width of [306, 360, 700, 760, 860, 1000]) {
            rows.push({tag:"slim-" + width, width:width, height:72, page:"home"});
            if (width < 700) continue;
            rows.push({tag:"song-" + width, width:width, height:104, page:"song", notice:"No torrent found"});
        }
        return rows;
    }
    function test_controlsDoNotOverlap(data) {
        bar.width=data.width;
        host.page=data.page;
        host.pageData.notice=data.notice || "";
        waitForRendering(host.contentItem);
        compare(bar.height,data.height);
        var names=["vinylBarOpenSong","vinylBarNowPlaying","vinylBarPrev","vinylBarPlay",
            "vinylBarNext","vinylBarVideo","vinylBarQueue","vinylBarSeek"];
        if (data.page === "song") names.push("vinylBarMute", "vinylBarVolumeInline", "vinylBarElapsed", "vinylBarDuration");
        else { names.push("vinylBarMinimise"); if (data.width >= 340) names.push("vinylBarMute"); }
        if(data.notice) names.push("vinylBarNotice");
        var bounds=[];
        for (const name of names) {
            var control=findChild(bar,name),pos=control.mapToItem(bar,0,0);
            verify(control.visible,name+" remains visible");
            verify(control.width>0 && pos.x>=0 && pos.x+control.width<=bar.width,name+" fits width");
            verify(control.height>0 && pos.y>=0 && pos.y+control.height<=bar.height,name+" fits height");
            bounds.push({name:name,x:pos.x,y:pos.y,w:control.width,h:control.height});
        }
        for(var j=0;j<bounds.length;j++)for(var k=j+1;k<bounds.length;k++) {
            var a=bounds[j],b=bounds[k];
            verify(a.x+a.w<=b.x || b.x+b.w<=a.x || a.y+a.h<=b.y || b.y+b.h<=a.y,
                a.name+" must not overlap "+b.name);
        }
        if (!bar.narrow) {
            const identity = item("vinylBarNowPlaying");
            const title = item("vinylBarTitle"), artist = item("vinylBarArtist");
            for (const label of [title, artist]) {
                const p = label.mapToItem(identity, 0, 0);
                verify(label.visible && label.text.length > 0);
                verify(p.x >= 0 && p.x + label.width <= identity.width);
                verify(p.y >= 0 && p.y + label.height <= identity.height);
            }
            verify(title.y + title.height <= artist.y);
            verify(!artist.truncated, "Artist fixture fits without elision");
            if (data.page !== "song") return;
            if (data.notice)
                verify(!item("vinylBarNotice").truncated);
            console.info("BAR_GEOMETRY " + data.tag + " " + JSON.stringify(bounds));
        }
    }
    function test_longTimelineSpansCapsuleBelowAllControls_data() {
        return [{tag:"desktop",width:1280},{tag:"actual",width:1028},{tag:"tablet",width:800},
            {tag:"phone",width:360},{tag:"wide-phone",width:480}];
    }
    function test_longTimelineSpansCapsuleBelowAllControls(data) {
        bar.width=data.width;waitForRendering(host.contentItem);
        var seek=item("vinylBarSeek"),elapsed=item("vinylBarElapsed"),duration=item("vinylBarDuration");
        verify(seek.x<=64,"Timeline begins near the left inner edge");
        verify(seek.x+seek.width>=bar.width-64,"Timeline reaches the right inner edge");
        verify(seek.width>bar.width*0.65,"Timeline spans most of the capsule");
        for(var name of ["vinylBarOpenSong","vinylBarNowPlaying","vinylBarTransport","vinylBarVideo","vinylBarQueue","vinylBarMute","vinylBarVolumeInline","vinylBarNotice"]) {
            var control=item(name),point=control.mapToItem(bar,0,0);
            verify(point.y+control.height<=seek.y,name+" stays above the timeline");
        }
        verify(elapsed.mapToItem(bar,0,0).x>=17);
        verify(duration.mapToItem(bar,duration.width,0).x<=bar.width-17);
        compare(item("vinylBarPlay").mapToItem(bar,item("vinylBarPlay").width/2,0).x,bar.transportCenter);
    }
    function test_currentSongHasNoDuplicatePlay() {
        bar.showSongPlay=false;
        compare(item("vinylSongPlay").visible,false);
        verify(item("vinylBarPlay").enabled);
        mouseClick(item("vinylBarPlay"));
        compare(playSpy.count,0);
        verify(bar.pageData.paused);
    }
    function test_viewedPlayIsExplicitAndArtworkOnlyOpensSong() {
        var owner=bar.pageData,paused=owner.paused;
        mouseClick(item("vinylSongPlay"));
        compare(playSpy.count,1);compare(owner.paused,paused);
        var opens=0;bar.songRequested.connect(function(){opens++;});
        mouseClick(item("vinylBarOpenSong"));
        compare(opens,1);compare(playSpy.count,1);
    }
    function test_onlyThumbnailNavigatesWhileMetadataSeekAndQueueStayInPlace() {
        var opens=0;bar.songRequested.connect(function(){opens++;});
        var metadata=item("vinylBarNowPlaying"),position=bar.pageData.position;
        verify(!metadata.activeFocusOnTab);
        mouseClick(metadata,metadata.width/2,metadata.height/2);
        compare(opens,0);compare(bar.pageData.position,position);
        var pointer=item("vinylBarSeekPointer");
        mouseClick(pointer,pointer.width/2,pointer.height/2);
        compare(opens,0);compare(bar.pageData.position,bar.pageData.duration/2);
        mouseClick(item("vinylBarQueue"));compare(opens,0);compare(queueSpy.count,1);
        mouseClick(item("vinylBarOpenSong"));compare(opens,1);
    }
    function test_shellTitleAndCoverBothOpenThePlayingSong() {
        host.page = "album";
        bar.shellControls = true;
        var opens = 0;
        bar.songRequested.connect(function() { opens++; });
        var title = item("vinylBarTitle");
        mouseClick(title, title.width / 2, title.height / 2);
        compare(opens, 1);
        mouseClick(item("vinylBarOpenSong"));
        compare(opens, 2);
        verify(!item("vinylBarQueue").visible);
        verify(!item("vinylBarVideo").visible);
    }
    function test_pageVideoToolsFollowAutoHideIncludingFullscreen() {
        var page=item("vinylSongPage");
        viewed.videoShown=true;host.videoFullscreen=true;
        page.videoControlsVisible=false;
        tryCompare(item("vinylSongPageActions"),"visible",false);
        tryCompare(item("vinylSongBack"),"visible",false);
        page.videoControlsVisible=true;
        tryCompare(item("vinylSongPageActions"),"visible",true);
        tryCompare(item("vinylSongBack"),"visible",true);
        verify(item("vinylBarFullscreen").visible);
        item("vinylBarFullscreen").forceActiveFocus();
        keyClick(Qt.Key_Return);
        compare(host.videoFullscreen,false);
    }
    function test_noSourceSwitchAnywhereOnTheBar() {
        for (const name of ["vinylBarSources","vinylBarYouTube","vinylBarTankorent","vinylBarSourceCapsule","vinylBarSourceError"])
            compare(countNamed(bar,name),0,name+" is gone");
        host.page="home";waitForRendering(host.contentItem);
        for (const name of ["vinylBarSources","vinylBarYouTube","vinylBarTankorent"])
            compare(countNamed(bar,name),0,name+" is gone on the slim bar");
    }
    function test_fullBarVolumeSliderAndMuteDriveTheSession() {
        var owner=bar.pageData,slider=item("vinylBarVolumeInline"),mute=item("vinylBarMute");
        verify(slider.visible);verify(mute.visible);compare(slider.value,owner.volume);
        verify(!bar.volumeMuted);compare(mute.accessibleName,"Mute");
        mouseClick(slider,slider.width*0.25,slider.height/2);
        verify(owner.volume<50,"clicking the left quarter lowers the volume");
        compare(slider.value,owner.volume);
        mouseClick(mute);
        compare(owner.mute,true);verify(bar.volumeMuted);compare(mute.accessibleName,"Unmute");
        mouseClick(slider,slider.width*0.75,slider.height/2);
        compare(owner.mute,false,"moving the slider unmutes");verify(owner.volume>50);
        mouseClick(mute);mouseClick(mute);compare(owner.mute,false);
        owner.volume=0;verify(bar.volumeMuted,"zero volume reads as muted");
    }
    function test_slimBarVolumeRevealsSliderOnHoverAndFitsNextToVideo() {
        host.page="home";bar.width=1280;waitForRendering(host.contentItem);
        var owner=bar.pageData,mute=item("vinylBarMute");
        verify(mute.visible);compare(bar.height,72);
        verify(!item("vinylBarVolumeInline").visible);
        mouseMove(mute,mute.width/2,mute.height/2);
        var popup=item("vinylBarVolumePopup");
        tryCompare(popup,"opened",true);
        var slider=item("vinylBarVolumeSlider");
        verify(slider!==null);
        mouseClick(slider,slider.width*0.2,slider.height/2);
        verify(owner.volume<50);
        mouseClick(mute);compare(owner.mute,true);
    }
    function test_transientNoticeIsShownOnTheFullBar() {
        bar.pageData.notice="Skipped one track";
        waitForRendering(host.contentItem);
        compare(item("vinylBarNotice").text,"Skipped one track");
        bar.pageData.notice="";
        compare(item("vinylBarNotice").text,"");
    }
    function test_oneActualVideoActionAndReadablePageTools() {
        compare(countNamed(host.contentItem,"vinylBarVideo"),1);
        compare(findChild(item("vinylSongPage"),"vinylBarVideo"),null);
        verify(item("vinylBarNotes").iconSource.toString().endsWith("genius.png"));
        verify(!item("vinylSongAddToCollections").visible,"the song header no longer carries a collections button");
        var playlist=item("vinylSongPlaylist");
        verify(playlist.visible);
        compare(playlist.accessibleName,"Add to playlist");
        compare(playlist.ToolTip.text,"Add to playlist");
        compare(item("vinylBarLike").ToolTip.text,"Like");
    }
}
