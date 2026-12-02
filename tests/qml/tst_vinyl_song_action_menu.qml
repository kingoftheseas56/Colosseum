import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtTest
import "../../qml/vinyl"

Item {
    id: testRoot

    width: 640
    height: 480
    visible: true

    QtObject {
        id: viewedTrack
        property string title: "Viewed song"
        property bool available: true
    }

    QtObject {
        id: globalPlaybackTrack
        property string title: "Currently playing song"
        property bool available: true
    }

    QtObject {
        id: otherViewedTrack
        property string title: "Another viewed song"
        property bool available: true
    }

    QtObject {
        id: unsupportedTrack
        property string title: "Unsupported song"
        property bool available: true
    }

    QtObject {
        id: viewedSong
        property var playingTrack: viewedTrack
        property bool hasLyrics: true
        property bool hasNotes: true
        property bool lyricsShown: false
        property bool autoNotes: false
        property int manualNoteLine: -1
        function toggleLyrics() { lyricsShown = !lyricsShown }
        function toggleNotes() { autoNotes = !autoNotes; manualNoteLine = -1 }
        property bool hasVideo: false
        property bool videoShown: false
        property bool torrentAvailable: false
        property bool torrentBusy: false
        property string torrentError: ""
        property int torrentRequests: 0
        property int torrentCancels: 0
        function findTorrent() { torrentRequests += 1 }
        function cancelTorrent() { torrentCancels += 1 }
        property bool videoBusy: false
        property bool videoSwitchCancellable: false
        property bool personalEnabled: true
        property bool saved: false
        property int toggles: 0
        property int playlists: 0
        property int queueCalls: 0
        property bool lastPlayNext: false

        property bool canDownloadPlayingSong: false
        property bool downloadedPlayingSong: false
        property string playingSongDownloadState: ""
        property int downloadCalls: 0
        function downloadPlayingSong() { downloadCalls += 1 }

        function songIsSaved() { return saved }
        function togglePlayingSongSaved() {
            toggles += 1
            saved = !saved
        }
        function addPlayingSongToPlaylist() { playlists += 1 }
        function enqueuePlayingSong(playNext) {
            queueCalls += 1
            lastPlayNext = playNext
        }
    }

    QtObject {
        id: playingSong
        property var playingTrack: globalPlaybackTrack
        property bool personalEnabled: true
        property bool saved: true
        property int toggles: 0
        property int playlists: 0
        property int queueCalls: 0
        property bool lastPlayNext: false

        function songIsSaved() { return saved }
        function togglePlayingSongSaved() {
            toggles += 1
            saved = !saved
        }
        function addPlayingSongToPlaylist() { playlists += 1 }
        function enqueuePlayingSong(playNext) {
            queueCalls += 1
            lastPlayNext = playNext
        }
    }

    QtObject {
        id: otherSong
        property var playingTrack: otherViewedTrack
        property bool personalEnabled: true
        property bool saved: false
        property int toggles: 0
        property int playlists: 0
        property int queueCalls: 0
        property bool lastPlayNext: false

        function songIsSaved() { return saved }
        function togglePlayingSongSaved() {
            toggles += 1
            saved = !saved
        }
        function addPlayingSongToPlaylist() { playlists += 1 }
        function enqueuePlayingSong(playNext) {
            queueCalls += 1
            lastPlayNext = playNext
        }
    }

    QtObject {
        id: unsupportedSong
        property var playingTrack: unsupportedTrack
        property bool personalEnabled: true
    }

    Item {
        id: scene
        width: 640
        height: 480

        VinylSongActionMenu {
            id: control
            x: 20
            y: 400
            songData: viewedSong
            showPlay: true
            contextKey: "viewed"
        }
    }

    SignalSpy { id: playSpy; target: control; signalName: "playRequested" }
    SignalSpy { id: fullscreenSpy; target: control; signalName: "videoFullscreenRequested" }
    TestCase {
        name: "VinylSongActionMenu"
        when: windowShown
        function action(name) { return findChild(control,name) }
        function init() {
            control.songData=viewedSong;control.showPlay=true;control.showLyricsTools=true;control.showReaderTools=true;
            control.collectionHost=null;control.personalHost=null;control.playlistHost=null;control.videoFullscreen=false;
            viewedTrack.available=true;viewedSong.saved=false;viewedSong.toggles=0;viewedSong.playlists=0;
            viewedSong.canDownloadPlayingSong=false;viewedSong.downloadedPlayingSong=false;viewedSong.downloadCalls=0;
            viewedSong.playingSongDownloadState="";
            viewedSong.personalEnabled=true;viewedSong.lyricsShown=false;viewedSong.autoNotes=false;viewedSong.manualNoteLine=-1;
            viewedSong.videoShown=false;otherSong.toggles=0;otherSong.playlists=0;
            playSpy.clear();fullscreenSpy.clear();
        }
        function test_viewedPersonalActionsRemainSeparateFromPlayback() {
            action("vinylSongSave").activate();compare(viewedSong.toggles,1);compare(playingSong.toggles,0);
            verify(action("vinylSongSave").selected);compare(action("vinylSongSave").accessibleName,"Unsave");
            action("vinylSongPlaylist").activate();compare(viewedSong.playlists,1);
            control.songData=otherSong;action("vinylSongSave").activate();compare(otherSong.toggles,1);compare(viewedSong.toggles,1);
            action("vinylSongPlaylist").activate();compare(otherSong.playlists,1);
        }
        function test_personalGateAndExplicitViewedPlay() {
            viewedSong.personalEnabled=false;verify(!action("vinylSongSave").visible);verify(!action("vinylSongPlaylist").visible);
            verify(action("vinylSongPlay").enabled);action("vinylSongPlay").activate();compare(playSpy.count,1);
            viewedTrack.available=false;verify(!action("vinylSongPlay").enabled);action("vinylSongPlay").activate();compare(playSpy.count,1);
            control.showPlay=false;verify(!action("vinylSongPlay").visible);
        }
        function test_readingFunctionsAndLabelsRemainIntact() {
            compare(action("vinylBarLyrics").label,"Lyrics");verify(action("vinylBarLyrics").iconSource.toString().length>0);
            action("vinylBarLyrics").activate();verify(viewedSong.lyricsShown);
            verify(action("vinylBarNotes").iconSource.toString().endsWith("genius.png"));
            action("vinylBarNotes").activate();verify(viewedSong.autoNotes);
            viewedSong.manualNoteLine=3;compare(action("vinylBarNotes").accessibleName,"Resume automatic annotations");
            action("vinylBarNotes").activate();compare(viewedSong.manualNoteLine,-1);
        }
        function test_unavailableLyricsAndAnnotationsNeverShowGold() {
            viewedSong.hasLyrics=false;viewedSong.hasNotes=false;viewedSong.lyricsShown=true;viewedSong.autoNotes=true;viewedSong.manualNoteLine=-1;
            for(const name of ["vinylBarLyrics","vinylBarNotes"]) {
                const pill=action(name);
                verify(!pill.enabled,name+" unavailable");verify(pill.selected,name+" still marked selected underneath");
                const fill=findChild(pill,name+"Fill");
                verify(!Qt.colorEqual(fill.color,"#f0c44a"),name+" fill must not be gold");
                verify(!Qt.colorEqual(fill.border.color,"#f0c44a"),name+" border must not be gold");
                compare(pill.opacity,0.34);
            }
            viewedSong.hasLyrics=true;
            const lit=action("vinylBarLyrics");
            verify(lit.enabled);verify(Qt.colorEqual(findChild(lit,"vinylBarLyricsFill").color,"#f0c44a"));
            viewedSong.hasLyrics=false;viewedSong.hasNotes=true;
        }
        function test_collectionUsesCanonicalLabelAndNoTooltip() {
            const button=action("vinylSongAddToCollections");
            compare(button.labelText,"Add to Collection");verify(!button.ToolTip.visible);
            compare(button.iconOnly,true);compare(button.width,34);compare(button.height,34);
            const caption=findChild(button,"vinylSongAddToCollectionsCaption");
            verify(caption!==null);verify(!caption.visible);
            const keyboardAction=findChild(button,"vinylSongAddToCollectionsAction");
            verify(keyboardAction!==null);compare(keyboardAction.accessibleName,"Add to Collection");
            verify(action("vinylSongPlaylist").iconSource.toString().includes("svg"));
        }
        function test_noQueueOrVideoActionOnSongPage() {
            compare(action("vinylSongNext"),null);compare(action("vinylSongQueue"),null);
            compare(action("vinylSongTorrent"),null);compare(action("vinylBarVideo"),null);
        }
        function test_noCreditsAndFullscreenSignals() {
            compare(action("vinylBarCredits"),null);
            compare(action("vinylBarFullscreen"),null);viewedSong.videoShown=true;
            compare(action("vinylBarFullscreen"),null,"No fullscreen toggle inside a fullscreen app");
            compare(fullscreenSpy.count,0);
        }
        function test_hostsSeparateSingleActionInstances() {
            const collection=Qt.createQmlObject('import QtQuick; Item { x:20; y:20 }',scene);
            const personal=Qt.createQmlObject('import QtQuick; Item { x:20; y:80 }',scene);
            const playlist=Qt.createQmlObject('import QtQuick; Item { x:150; y:80 }',scene);
            const saveAction=action("vinylSongSave"),playlistAction=action("vinylSongPlaylist"),collectionAction=action("vinylSongAddToCollections");
            control.collectionHost=collection;control.personalHost=personal;control.playlistHost=playlist;
            waitForRendering(scene);
            compare(saveAction.parent.parent,personal);compare(playlistAction.parent.parent,playlist);
            compare(collectionAction.parent.parent,collection);
            compare(action("vinylSongSave"),saveAction);compare(action("vinylSongPlaylist"),playlistAction);
            saveAction.activate();compare(viewedSong.toggles,1);
            playlistAction.activate();compare(viewedSong.playlists,1);
            control.collectionHost=null;control.personalHost=null;control.playlistHost=null;
            collection.destroy();personal.destroy();playlist.destroy();
        }
        function test_trackAdmissionFailurePresentsRetryOnThatSong() {
            viewedSong.canDownloadPlayingSong = true;
            const button = action("vinylSongDownload");
            verify(button);
            viewedSong.playingSongDownloadState = "failed";
            compare(button.accessibleName, "Retry download");
            verify(button.enabled && button.iconSource.toString().endsWith("rotate-cw.svg"));
            button.activate();
            compare(viewedSong.downloadCalls,1);
            viewedSong.playingSongDownloadState = "queued";
            verify(!button.enabled && button.loading);
            button.activate();
            compare(viewedSong.downloadCalls,1);
        }
        function test_downloadUsesCurrentSongAndExistingPersonalHost() {
            const button=action("vinylSongDownload");
            verify(!button.visible);
            viewedSong.canDownloadPlayingSong=true;
            verify(button.visible);verify(button.enabled);compare(button.label,"");
            compare(button.accessibleName,"Download");verify(button.iconSource.toString().endsWith("download.svg"));
            compare(button.parent,action("vinylSongSave").parent);
            waitForRendering(scene);mouseClick(button,button.width/2,button.height/2);
            compare(viewedSong.downloadCalls,1);compare(playingSong.toggles,0);
            control.songData=unsupportedSong;verify(!button.visible);
            control.songData=viewedSong;viewedTrack.available=false;
            verify(!button.visible);verify(!button.enabled);button.activate();compare(viewedSong.downloadCalls,1);
        }
        function test_alreadyDownloadedIsLabeledAndCannotDispatchAgain() {
            viewedSong.canDownloadPlayingSong=true;viewedSong.downloadedPlayingSong=true;
            const button=action("vinylSongDownload");
            verify(button.visible);verify(!button.enabled);
            compare(button.label,"");compare(button.accessibleName,"Downloaded");
            verify(button.iconSource.toString().endsWith("circle-check.svg"));
            button.activate();compare(viewedSong.downloadCalls,0);
            viewedSong.downloadedPlayingSong=false;
            button.forceActiveFocus();keyClick(Qt.Key_Return);compare(viewedSong.downloadCalls,1);
        }
        function test_keyboardActivatesPlaylist() {
            const button=action("vinylSongPlaylist");button.forceActiveFocus();keyClick(Qt.Key_Return);compare(viewedSong.playlists,1);
        }
    }
}
