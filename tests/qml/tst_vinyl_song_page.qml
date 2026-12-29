import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "VinylSongPage"
    when: windowShown
    property var host
    property var portraitPreview
    Component {
        id: hostedSongComponent
        Vinyl.VinylSongPage {
            id: hostedSong
            width: parent.width
            height: parent.height
            visible: false
            z: 100
            titleActionsHost: title.pageActionsHost
            titleBarHeight: title.height
            App.TitlePageBar {
                id: title
                width: hostedSong.width
                height: hostedSong.width > hostedSong.height && hostedSong.height <= 480 ? 56 : 76
                z: 40
                inlineWindowControls: true
            }
        }
    }
    Component {
        id: portraitFixture
        Window {
            id: preview
            property bool narrowPortrait: true
            required property var dataModel
            height: 844
            visible: true
            Rectangle {
                id: portraitBackdrop
                anchors.fill: parent
                color: "#17171b"
            }
            Vinyl.VinylSongPage {
                id: portraitSong
                anchors.fill: parent
                pageData: preview.dataModel
                titleBarHeight: 76
                portraitPlayerHeight: portraitBar.songHeight
                contentBottomInset: 18
            }
            Vinyl.VinylPlayerBar {
                id: portraitBar
                page: "song"
                pageData: preview.dataModel
                backdrop: portraitBackdrop
                portraitLayout: true
                identityInStage: true
                x: portraitSong.sideInset
                y: portraitSong.portraitPlayerTop
                width: preview.width - 2 * x
            }
        }
    }
    SignalSpy { id: titlePlay; signalName: "playRequested" }
    function item(name) {
        function walk(o) {
            if (o.objectName === name)
                return o;
            var children = o.children || [];
            for (var i = 0; i < children.length; i++) {
                var f = walk(children[i]);
                if (f)
                    return f;
            }
            return null;
        }
        return findChild(host, name) || walk(host.contentItem);
    }
    function containsText(object, target) {
        if (!object)
            return false;
        if (object.text === target)
            return true;
        var children = object.children || [];
        for (var i = 0; i < children.length; i++) {
            if (containsText(children[i], target))
                return true;
        }
        return false;
    }
    function activateSongOption(name) {
        waitForRendering(host.contentItem);
        mouseClick(item(name));
    }
    function verifyVideoEdgeAlignment(page) {
        var back=item("vinylSongBack");
        verify(Math.abs(back.mapToItem(page,0,0).x-12)<0.5,
            "Back uses the 12px outer page inset");
        verify(item("vinylBarFullscreen")===null,
            "A fullscreen app has no separate video fullscreen button");
    }
    function init() {
        var c = Qt.createComponent('../../qml/vinyl/VinylPagesPrototype.qml');
        verify(c.status === Component.Ready, c.errorString());
        host = c.createObject(null);
        host.pageData.frozen = true;
        host.pageData.setFixture('without-me');
        host.page = 'song';
        tryCompare(host, 'ready', true);
        // The prototype already handles the HUD's videoRequested signal.
    }
    function test_linerNotesFollowPlayer() {
        host.developerStrip = false;
        const notes = item("vinylRecordingCredits");
        const scroll = item("vinylSongDetailsScroll");
        const bar = item("vinylPlayerBar");
        notes.provider = null;
        notes.query = {artist: "Eminem", title: "Kill You"};
        for (const width of [1280, 390]) {
            host.width = width;
            host.height = width === 390 ? 844 : 720;
            scroll.contentY = 0;
            waitForRendering(host.contentItem);
            const initialTop = bar.y;
            const travel = scroll.contentHeight - scroll.height;
            verify(travel > 0);
            for (const offset of [0, travel / 2, travel]) {
                scroll.contentY = offset;
                fuzzyCompare(bar.y, initialTop - offset, 1);
                verify(notes.mapToItem(bar, 0, 0).y > bar.height);
            }
            verify(notes.mapToItem(host.contentItem, 0, notes.height).y <= host.height);
        }
        notes.query = null;
        compare(scroll.contentY, 0);
        verify(!scroll.interactive);
    }
    function cleanup() {
        titlePlay.target = null;
        if (portraitPreview) {
            portraitPreview.close();
            portraitPreview.destroy();
            portraitPreview = null;
        }
        if (host) {
            host.close();
            host.destroy();
        }
    }
    function test_browsePlayAppearsInInitiallyHiddenTitleBar() {
        const song = createTemporaryObject(hostedSongComponent, host.contentItem, {
            pageData: host.pageData
        });
        verify(song);
        song.browseMode = true;
        song.visible = true;
        const play = findChild(song, "vinylSongPlay");
        verify(play);
        tryVerify(() => play.visible && play.width > 0);
        titlePlay.target = song;
        titlePlay.clear();
        waitForRendering(host.contentItem);
        mouseClick(play);
        compare(titlePlay.count, 1);
    }
    function test_portraitKeepsTrackActionsAndReadersReachable_data() {
        return [{tag: "390", width: 390}, {tag: "413", width: 413}];
    }
    function test_portraitKeepsTrackActionsAndReadersReachable(data) {
        host.pageData.position = host.pageData.lyrics[1].time;
        portraitPreview = portraitFixture.createObject(null, { width: data.width, dataModel: host.pageData });
        const preview = portraitPreview;
        verify(preview);
        preview.requestActivate();
        const page = findChild(preview, "vinylSongPage");
        const bar = findChild(preview, "vinylPlayerBar");
        const cover = findChild(preview, "vinylBarOpenSong");
        const lyricsTool = findChild(preview, "vinylBarLyrics");
        const notesTool = findChild(preview, "vinylBarNotes");
        const lyrics = findChild(preview, "vinylLyricsColumn");
        const notes = findChild(preview, "vinylNotesColumn");
        waitForRendering(preview.contentItem);
        verify(!cover.visible, "The current song artwork is already in the room");
        verify(bar.y + bar.height < lyricsTool.mapToItem(preview.contentItem,0,0).y);
        for (const name of ["vinylBarLike", "vinylBarDownload", "vinylBarVideo", "vinylBarQueue",
                            "vinylBarVolumeInline", "vinylBarSeek", "vinylBarNext"]) {
            const control = findChild(preview, name);
            const p = control.mapToItem(bar, 0, 0);
            verify(p.x >= 0 && p.x + control.width <= bar.width + 1, name + " fits in the player");
        }
        mouseClick(lyricsTool);
        verify(lyrics.visible);
        // Wait for the portrait relayout before targeting the moving pills again.
        tryCompare(page, "centerWidth", 216);
        mouseClick(notesTool);
        tryVerify(() => notes.visible);
        verify(!lyrics.visible);
        mouseClick(lyricsTool);
        verify(lyrics.visible);
        verify(!notes.visible);
        mouseClick(notesTool);
        tryVerify(() => notes.visible, 5000, "The active annotations can be reopened without toggling them off");
        verify(page.readingHeight > 120);
    }
    function test_visibleBackPreservesPlayback() {
        var back = item("vinylSongBack");
        verify(back !== null, "Song page needs a visible Back control");
        verify(back.visible && back.width >= 40 && back.height >= 40);
        var edition = host.pageData.playingEditionId;
        var position = host.pageData.position;
        mouseClick(back);
        compare(host.page, "album");
        compare(host.pageData.playingEditionId, edition);
        compare(host.pageData.position, position);
        host.page = "song";
        back.forceActiveFocus();
        keyClick(Qt.Key_Return);
        compare(host.page, "album");
    }
    function test_songActionsResumePinnedNotesThroughTheSharedState() {
        host.pageData.autoNotes=true;
        host.pageData.showNotes(4);
        verify(host.pageData.manualNoteLine>=0);
        mouseClick(item("vinylBarNotes"));
        compare(host.pageData.manualNoteLine,-1);
        compare(host.pageData.autoNotes,true);
        mouseClick(item("vinylBarNotes"));
        compare(host.pageData.autoNotes,false);
        host.pageData.pauseLyrics(123);
        mouseClick(item("vinylBarLyrics"));
        mouseClick(item("vinylBarLyrics"));
        compare(host.pageData.lyricsScrollY,123);
        compare(host.pageData.lyricsFollowing,false);
    }
    function test_restAndTools() {
        verify(!item('vinylLyricsColumn').visible);
        verify(!item('vinylNotesColumn').visible);
        var poster = item('vinylSongPoster');
        compare(poster.width / poster.height, 1);
        compare(item('vinylPlayerBar').height, 104);
        verify(item("vinylSongPageActions") !== null, "Song actions belong on the page");
        compare(item("vinylBarCredits"), null);
        compare(item("vinylCreditsPopup"), null);
        var title = item('vinylSongPage').songTitle;
        mouseClick(item('vinylBarNext'));
        verify(item('vinylSongPage').songTitle !== title);
        host.pageData.setFixture('mounamela');
        verify(poster.width / poster.height < 1);
        verify(!item('vinylBarVideo').enabled);
        verify(!item('vinylBarNotes').enabled);
        host.page = 'album';
        compare(item('vinylPlayerBar').height, 72);
    }
    function test_lyricsAndAnnotationPillsReadSelectedAndLyricsAreReadable() {
        var gold=Qt.color("#f0c44a"),dark=Qt.color("#06070b"),ink=Qt.color("#f7f7f5"),dim=Qt.color("#c9c8d0");
        var names=["vinylBarLyrics","vinylBarNotes"];
        host.pageData.lyricsShown=false;host.pageData.autoNotes=false;
        waitForRendering(host.contentItem);
        for(var i=0;i<names.length;i++) {
            var fill=item(names[i]+"Fill"),cap=item(names[i]+"Caption");
            verify(fill.color!=gold,names[i]+" OFF is quiet glass");
            compare(cap.color,ink,names[i]+" OFF text is full ink");
            compare(item(names[i]).opacity,item(names[i]).enabled?1:0.34);
        }
        mouseClick(item("vinylBarLyrics"));
        verify(item("vinylBarLyrics").selected);
        compare(item("vinylBarLyricsFill").color,gold,"Lyrics ON uses the house selected fill");
        compare(item("vinylBarLyricsCaption").color,dark,"Lyrics ON text is dark on gold");
        host.pageData.autoNotes=true;host.pageData.manualNoteLine=-1;
        waitForRendering(host.contentItem);
        compare(item("vinylBarNotesFill").color,gold,"Annotations ON uses the house selected fill");
        compare(item("vinylBarNotesCaption").color,dark);
        verify(item("vinylLyricsColumn").visible);
        var text=item("vinylLyricText_2");
        verify(text.color.toString()===ink.toString()||text.color.toString()===dim.toString(),"lyric lines are ink or secondary ink, never dimmer: "+text.color);
    }
    function test_lyricsGeometryAndSeek() {
        var poster = item('vinylSongPoster');
        var x = poster.x;
        var y = poster.y;
        mouseClick(item('vinylBarLyrics'));
        verify(item('vinylLyricsColumn').visible);
        compare(poster.x, x);
        compare(poster.y, y);
        var line = item('vinylLyricLine_3');
        tryVerify(function () {
            return line.opacity > 0.99 && line.mapToItem(item("vinylLyricsColumn"), 0, 0).y >= 0;
        });
        var old = host.pageData.position;
        mouseClick(line);
        compare(host.pageData.position, host.pageData.lyrics[3].time);
        compare(host.pageData.manualNoteLine,3);
        host.pageData.timedLyrics = false;
        compare(host.pageData.currentLineIndex, -1);
        old = host.pageData.position;
        mouseClick(item('vinylLyricLine_2'));
        wait(Application.styleHints.mouseDoubleClickInterval+50);
        compare(host.pageData.position, old);
    }
    function test_doubleAndRightClick() {
        host.pageData.toggleLyrics();
        var line = item('vinylLyricLine_1');
        tryVerify(function () {
            return line.opacity > 0.99 && line.mapToItem(item("vinylLyricsColumn"), 0, 0).y >= 0;
        });
        var old = host.pageData.position;
        mouseDoubleClickSequence(line, line.width / 2, line.height / 2, Qt.LeftButton);
        compare(host.pageData.position, host.pageData.lyrics[1].time);
        compare(item('vinylNotesColumn').shownLineIndex, 1);
        wait(Application.styleHints.mouseDoubleClickInterval+50);
        compare(host.pageData.position, host.pageData.lyrics[1].time);
        mouseClick(item('vinylLyricLine_4'), 10, 10, Qt.RightButton);
        compare(item('vinylNotesColumn').shownLineIndex, 4);
        compare(host.pageData.position, host.pageData.lyrics[1].time);
    }
    function test_autoNotes() {
        host.pageData.toggleNotes();
        host.pageData.seekToLine(1);
        tryCompare(item('vinylNotesColumn'),"noteCount",1);
        tryCompare(item('vinylNotesColumn'),"shownLineIndex",1);
        host.pageData.seekToLine(2);
        tryCompare(item('vinylNotesColumn'),"shownLineIndex",1);
        host.pageData.seekToLine(4);
        tryCompare(item('vinylNotesColumn'),"shownLineIndex",4);
        host.pageData.toggleLyrics();
        verify(!item('vinylNotesColumn').visible);
    }
    function test_responsiveColumnsKeepCenteredArtwork() {
        var page = item("vinylSongPage");
        var poster = item("vinylSongPoster");
        var lyrics = item("vinylLyricsColumn");
        var notes = item("vinylNotesColumn");
        var lyricScroll = item("vinylLyricsScroll");
        var frame = item("vinylSongVideoFrame");
        var metadata = item("vinylSongMetadata");
        var back = item("vinylSongBack");
        var sizes = [
            { width: 1280, height: 720 },
            { width: 1280, height: 672 },
            { width: 1600, height: 900 },
            { width: 1903, height: 1008 },
            { width: 960, height: 720 },
            { width: 800, height: 720 }
        ];
        verify(page && poster && lyrics && notes && lyricScroll && frame && metadata && back);
        verify(page.videoSurface === frame, "videoSurface must expose the actual frame Item");
        compare(frame.objectName, "vinylSongVideoFrame");
        verify(item("vinylCompactLyrics") === null, "Compact lyrics overlay must be removed");
        host.pageData.autoNotes = true;
        host.pageData.manualNoteLine = -1;
        host.pageData.seekToLine(1);
        host.pageData.lyricsShown = true;

        for (var i = 0; i < sizes.length; ++i) {
            var size = sizes[i];
            host.width = size.width;
            host.height = size.height;
            host.requestUpdate();
            tryCompare(page, "width", size.width);
            waitForRendering(host.contentItem);
            verify(lyrics.visible, "Lyrics must stay on the left at " + size.width + "px");
            verify(notes.visible, "Annotations must stay on the right at " + size.width + "px");
            var readingTop = lyrics.mapToItem(page, 0, 0).y;
            var viewportBottom = lyricScroll.mapToItem(page, 0, lyricScroll.height).y;
            verify(lyricScroll.height >= (page.height - readingTop) * 0.75,
                   "Lyrics should use most of the available reading column");
            verify(viewportBottom <= page.height - 7,
                   "The viewport must end before the Song body and status row at " + size.width + "px");
            console.log("FULL_HEIGHT_GEOMETRY " + size.width + "x" + size.height
                + " page=" + page.height.toFixed(1)
                + " poster=" + poster.height.toFixed(1)
                + " lyricColumn=" + lyrics.height.toFixed(1)
                + " lyricViewport=" + lyricScroll.height.toFixed(1)
                + " top=" + readingTop.toFixed(1)
                + " viewportBottom=" + viewportBottom.toFixed(1));
            verify(lyrics.width >= 140, "Lyrics column should remain usable at " + size.width + "px");
            verify(notes.width >= 140, "Annotations column should remain usable at " + size.width + "px");
            verify(lyrics.x + lyrics.width <= poster.x + 0.5,
                   "Lyrics must not overlap artwork at " + size.width + "px");
            verify(notes.x >= poster.x + poster.width - 0.5,
                   "Annotations must not overlap artwork at " + size.width + "px");
            verify(Math.abs(poster.x + poster.width / 2 - page.width / 2) < 0.5,
                   "Artwork must remain centered at " + size.width + "px");

            var posterX = poster.x;
            var posterY = poster.y;
            var posterWidth = poster.width;
            var posterHeight = poster.height;
            host.pageData.lyricsShown = false;
            tryVerify(function() { return !lyrics.visible && !notes.visible; });
            verify(Math.abs(poster.x - posterX) < 0.01, "Artwork x must not change when columns close");
            verify(Math.abs(poster.y - posterY) < 0.01, "Artwork y must not change when columns close");
            verify(Math.abs(poster.width - posterWidth) < 0.01, "Artwork width must not change when columns close");
            verify(Math.abs(poster.height - posterHeight) < 0.01, "Artwork height must not change when columns close");

            host.pageData.lyricsShown = true;
            host.pageData.videoShown = true;
            tryVerify(function() { return !lyrics.visible && !notes.visible; });
            verify(frame.visible, "Video frame must remain visible at " + size.width + "px");
            verify(frame.width <= page.width + 0.5,
                   "Video frame must fit within the bounded width at " + size.width + "px");
            tryVerify(function() { return Math.abs(frame.width - host.width) < 0.5 && Math.abs(frame.height - host.height) < 0.5; },
                      1000, "Video fills the window at " + size.width + "px (the picture letterboxes inside)");
            var frameBounds = frame.mapToItem(page, 0, 0);
            verify(frameBounds.y >= 0,
                   "Video frame must stay inside the stage at " + size.width + "px");
            verify(frameBounds.y + frame.height <= page.height + 0.5,
                   "Video frame must stay inside the page at " + size.width + "px");
            verify(!metadata.visible, "Duplicate video metadata must be hidden");
            verify(Math.abs(frame.height - page.height) < 0.5,
                   "Video must use the available Song body at " + size.width + "px");
            verify(frame.height > page.centerWidth,
                   "Video must exceed the artwork size cap at " + size.width + "px");
            verify(!containsText(page, "Video artwork"),
                   "The placeholder label must not appear at " + size.width + "px");
            host.pageData.videoShown = false;
            tryVerify(function() { return lyrics.visible && notes.visible; });
        }
    }
    function verifyNewSongHeader(page) {
        compare(item("vinylSongTrackActions"),null,"the 4-icon row is gone");
        compare(item("vinylSongSources"),null,"no credits/sources button on the song page");
        compare(item("vinylSongMetadataBand"),null,"no title band over the artwork");
        verify(!item("vinylSongAddToCollections").visible,"no collections button in the header");
        var playlist=item("vinylSongPlaylist"),at=playlist.mapToItem(page,0,0);
        verify(playlist.visible&&playlist.accessibleName==="Add to playlist");
        verify(at.x>page.width/2&&at.y<item("vinylSongBack").height+10,"Add to playlist sits top right");
        verify(!item("vinylSongDownload").visible&&!item("vinylSongSave").visible,"Download and Like left the page");
        var bar=item("vinylPlayerBar");
        verify(bar.visible&&!bar.slim);
        verify(item("vinylBarDownload").visible&&item("vinylBarLike").visible);
    }
    function verifyTextBelowCover(page) {
        var poster=item("vinylSongPoster"),coverBottom=poster.mapToItem(page,0,poster.height).y;
        var names=["vinylSongTitle","vinylSongArtist","vinylSongAlbum"];
        for(var i=0;i<names.length;i++) {
            var it=item(names[i]);
            verify(it.visible&&it.width>0,names[i]+" is shown");
            verify(it.mapToItem(page,0,0).y>=coverBottom-0.01,names[i]+" starts below the cover ("+it.mapToItem(page,0,0).y+" vs "+coverBottom+")");
        }
    }
    function test_largeDesktopCoverAndMetadata() {
        var page=item("vinylSongPage"),poster=item("vinylSongPoster");
        // The prototype reserves 108px above this page and 42px below it.
        var sizes=[{width:1600,height:1160},{width:1903,height:1160}];
        for(var i=0;i<sizes.length;i++) {
            host.width=sizes[i].width;host.height=sizes[i].height;
            waitForRendering(host.contentItem);
            compare(poster.height, 540);
            var title=item("vinylSongTitle"),artist=item("vinylSongArtist");
            var titleAt=title.mapToItem(page,0,0);
            verify(titleAt.y>poster.mapToItem(page,0,poster.height).y,"The title belongs below artwork");
            verify(artist.mapToItem(page,0,0).y>=titleAt.y+title.height,"The byline sits below the title");
            verifyNewSongHeader(page);
        }
    }
    function test_sharedSongMetadataClearsPlayer_data() {
        return [{tag: "desktop", width: 1280, height: 720, playerInset: 136},
                {tag: "landscapeWideHud", width: 760, height: 360, playerInset: 120},
                {tag: "landscapeNarrowHud", width: 640, height: 360, playerInset: 180},
                {tag: "shortLandscape", width: 568, height: 320, playerInset: 180}];
    }
    function test_sharedSongMetadataClearsPlayer(data) {
        host.width = data.width;
        host.height = data.height;
        const song = createTemporaryObject(hostedSongComponent, host.contentItem, {
            pageData: host.pageData, contentBottomInset: data.playerInset, visible: true
        });
        verify(song);
        verify(waitForRendering(song));
        const cover = findChild(song, "vinylSongPoster");
        const title = findChild(song, "vinylSongTitle");
        const artist = findChild(song, "vinylSongArtist");
        for (const item of [cover, title, artist]) {
            verify(item.visible && item.width > 0 && item.height > 0, item.objectName);
            const top = item.mapToItem(song, 0, 0);
            const bottom = item.mapToItem(song, item.width, item.height);
            verify(top.x >= 0 && bottom.x <= song.width, item.objectName + " fits horizontally");
            verify(top.y >= song.headerBottom - 0.5, item.objectName + " clears the title bar");
            verify(bottom.y <= song.height - data.playerInset + 0.5, item.objectName + " clears the HUD");
        }
        for (const name of ["vinylBarLyrics", "vinylBarNotes"]) {
            const action = findChild(song, name);
            verify(action.visible);
            const bottom = action.mapToItem(song, action.width, action.height);
            verify(bottom.x <= song.width && bottom.y <= song.viewportHeight, name + " clears the HUD");
        }
    }
    function test_scaledDesktopUsesSongBody_data() {
        return [{tag:"150percentCapture",width:1268,height:672},{tag:"logical720",width:1280,height:720}];
    }
    function test_scaledDesktopUsesSongBody(data) {
        host.width=data.width;host.height=data.height;
        var page=item("vinylSongPage"),bar=item("vinylPlayerBar");
        // Match LiveWorld: 124px song origin, 104px HUD and 14px quiet footer gap.
        page.anchors.topMargin=124;page.anchors.bottomMargin=14;
        waitForRendering(host.contentItem);
        var poster=item("vinylSongPoster"),metadata=item("vinylSongMetadata");
        compare(bar.height,104);
        verify(poster.height>=260,"Scaled desktop cover remains large");
        verifyNewSongHeader(page);
        verifyTextBelowCover(page);
        var coverTop=poster.mapToItem(page,0,0).y,metaBottom=metadata.mapToItem(page,0,metadata.height).y;
        verify(coverTop>=page.headerBottom-0.5,"Cover starts below the top bar");
        verify(metaBottom<=page.height+0.5,"Metadata must remain above HUD");
        verify(Math.abs((coverTop-page.headerBottom)-(page.stageBottom-metaBottom))<=4,"Cover and title block are centred between top bar and player");
        var before=poster.height;
        host.pageData.lyricsShown=true;host.pageData.showNotes(1);
        waitForRendering(host.contentItem);
        compare(poster.height,before);
        verify(item("vinylLyricsColumn").mapToItem(page,0,0).y>=item("vinylSongLyricsHeading").mapToItem(page,0,34).y);
        verify(item("vinylNotesColumn").x>poster.x+poster.width);
    }
    function test_titleBlockBelowCoverAtBothSizes_data() {
        return [{tag:"1280x720",width:1280,height:720},{tag:"1688x1008",width:1688,height:1008}];
    }
    function test_titleBlockBelowCoverAtBothSizes(data) {
        host.width=data.width;host.height=data.height;
        var page=item("vinylSongPage");
        page.anchors.topMargin=124;page.anchors.bottomMargin=14;
        waitForRendering(host.contentItem);
        verifyNewSongHeader(page);
        verifyTextBelowCover(page);
        var meta=item("vinylSongMetadata");
        verify(meta.mapToItem(page,0,meta.height).y<=page.height+0.5,"Title block clears the player");
        compare(item("vinylSongPoster").height,page.cardHeight);
        // Artist and album read as links and route to their pages.
        var album=item("vinylSongAlbum"),artist=findChild(item("vinylSongArtist"),"vinylArtistLink_0");
        verify(album.enabled&&artist.enabled);
        mouseMove(album,album.width/2,album.height/2);
        verify(album.hovered,"the album hovers");
        mouseClick(album);
        compare(host.page,"album");
        host.page="song";waitForRendering(host.contentItem);
        mouseClick(findChild(item("vinylSongArtist"),"vinylArtistLink_0"));
        compare(host.page,"artist");
    }
    function test_readingHeadingsStayAtTheirOriginalHeight_data() {
        return [{tag:"scaledDesktop",width:1268,height:672},{tag:"largeDesktop",width:1600,height:900}];
    }
    function test_readingHeadingsStayAtTheirOriginalHeight(data) {
        host.width=data.width;host.height=data.height;
        var page=item("vinylSongPage");
        page.anchors.topMargin=124;page.anchors.bottomMargin=14;
        host.pageData.lyricsShown=true;host.pageData.showNotes(1);
        waitForRendering(host.contentItem);
        var poster=item("vinylSongPoster"),lyrics=item("vinylBarLyrics"),notes=item("vinylBarNotes");
        var back=item("vinylSongBack"),collection=item("vinylSongPlaylist");
        var coverAt=poster.mapToItem(page,0,0),left=lyrics.mapToItem(page,0,0),right=notes.mapToItem(page,0,0);
        compare(left.y,4);compare(right.y,4);
        verify(left.x+lyrics.width<=coverAt.x-page.sideGap+0.5);
        verify(right.x>=coverAt.x+poster.width+page.sideGap-0.5);
        verify(left.x>=back.mapToItem(page,back.width,0).x);
        verify(right.x+notes.width<=collection.mapToItem(page,0,0).x);
        verify(item("vinylLyricsColumn").mapToItem(page,0,0).y>=left.y+lyrics.height);
        verify(item("vinylNotesColumn").mapToItem(page,0,0).y>=right.y+notes.height);
        verify(poster.height>=260);
        compare(item("vinylLyricsColumn").x,page.sideInset);
        var coverHeight=poster.height;
        host.pageData.lyricsShown=false;waitForRendering(host.contentItem);
        compare(poster.height,coverHeight);compare(lyrics.mapToItem(page,0,0).y,left.y);
    }
    function test_artworkLoadsAfterTrackSourceChange() {
        host.width=1268;host.height=672;
        var page=item("vinylSongPage");
        page.anchors.topMargin=124;page.anchors.bottomMargin=14;
        var edition=JSON.parse(JSON.stringify(host.pageData.playingEdition));
        edition.cover=String(Qt.resolvedUrl("../fixtures/vinyl-song-cover.svg"));
        host.pageData.playingEdition=edition;
        var art=item("vinylSongArtwork"),poster=item("vinylSongPoster");
        tryCompare(art,"ready",true);
        compare(String(art.activeSource),edition.cover);
        verify(art.visible);
        var beforeWidth=poster.width,beforeHeight=poster.height;
        var previousTitle=page.songTitle;
        host.pageData.next(1);
        verify(page.songTitle!==previousTitle);
        edition=JSON.parse(JSON.stringify(host.pageData.playingEdition));
        edition.cover="";host.pageData.playingEdition=edition;
        tryCompare(art,"ready",false);
        edition=JSON.parse(JSON.stringify(edition));
        edition.cover=String(Qt.resolvedUrl("../fixtures/vinyl-song-cover.svg"));
        host.pageData.playingEdition=edition;
        tryCompare(art,"ready",true);
        compare(String(art.activeSource),edition.cover);
        verify(art.visible);
        compare(poster.width,beforeWidth);compare(poster.height,beforeHeight);
    }
    function test_narrowReadingBounds() {
        host.width=540;host.height=900;
        var titleText = "A Long Song Title That Needs Room to Wrap Below the Cover";
        var edition = JSON.parse(JSON.stringify(host.pageData.playingEdition));
        edition.discs[host.pageData.playingDisc][host.pageData.playingIndex].title = titleText;
        host.pageData.playingEdition = edition;
        host.pageData.lyricsShown=true;host.pageData.showNotes(1);
        waitForRendering(host.contentItem);
        var page=item("vinylSongPage"),poster=item("vinylSongPoster"),metadata=item("vinylSongMetadata");
        var title=item("vinylSongTitle");
        compare(title.text,titleText);
        compare(title.width,metadata.width);
        compare(title.lineCount,2);
        verify(!title.truncated);
        var lyrics=item("vinylLyricsColumn"),notes=item("vinylNotesColumn");
        verify(lyrics.visible && notes.visible);
        verify(lyrics.x+lyrics.width<=notes.x);
        verify(notes.x+notes.width<=page.width);
        verify(lyrics.mapToItem(page,0,0).y>=metadata.mapToItem(page,0,metadata.height).y);
        verify(lyrics.mapToItem(page,0,lyrics.height).y<=page.height);
        verify(poster.width<=page.width && poster.height>0);
    }
    function test_videoBackOverlaysFullWindowVideo_data() {
        return [{tag:"desktop",width:1280,height:720},{tag:"narrow",width:800,height:720}];
    }
    function test_videoBackOverlaysFullWindowVideo(data) {
        host.width=data.width;host.height=data.height;
        host.pageData.videoShown=true;
        tryCompare(host,"videoFullscreen",true);
        var page=item("vinylSongPage");
        waitForRendering(host.contentItem);
        var frame=page.videoSurface,back=item("vinylSongBack");
        compare(frame.width,data.width);compare(frame.height,data.height);
        verify(!item("vinylSongMetadata").visible);
        verify(back.visible && back.width>=44 && back.height>=44);
        verifyVideoEdgeAlignment(page);
        verify(back.z>frame.z || back.parent!==frame.parent,"Back must stack over the video");
        verify(item("vinylSongBackScrim").visible);
        var requests=0,fullscreenRequests=0,position=host.pageData.position,paused=host.pageData.paused;
        page.backRequested.connect(function(){requests++;});
        page.videoFullscreenRequested.connect(function(){fullscreenRequests++;});
        mouseClick(back,back.width/2,back.height/2);
        compare(requests,1);compare(fullscreenRequests,0);
        compare(host.pageData.position,position);compare(host.pageData.paused,paused);
    }

    function test_videoAlwaysFillsWindowAndRestoresCoverAndReaders() {
        var page=item("vinylSongPage"),bar=item("vinylPlayerBar"),poster=item("vinylSongPoster");
        host.pageData.toggleLyrics();host.pageData.toggleNotes();host.pageData.showNotes(1);
        host.pageData.pauseLyrics(123);
        waitForRendering(host.contentItem);
        var before=poster.mapToItem(page,0,0),width=poster.width,height=poster.height;
        var position=host.pageData.position;
        mouseClick(item("vinylBarVideo"));
        compare(host.pageData.videoShown, true, "One HUD click enters video");
        tryCompare(host, "videoFullscreen", true, 1000, "Video always fills the window, like Theatre's player");
        waitForRendering(host.contentItem);
        var frame=page.videoSurface;
        compare(frame.mapToItem(host.contentItem,0,0),Qt.point(0,0));
        compare(frame.width,host.width);compare(frame.height,host.height);
        verify(item("vinylBarFullscreen")===null,"No fullscreen toggle inside a fullscreen app");
        verify(item("vinylSongBack").visible,"Back stays available over the video");
        verify(bar.visible,"The player bar stays the transport over the video");
        mouseClick(item("vinylBarVideo"));
        compare(host.pageData.videoShown, false, "One HUD click returns to audio");
        compare(host.videoFullscreen, false);
        compare(host.page, "song");
        waitForRendering(host.contentItem);
        compare(poster.mapToItem(page,0,0),before);compare(poster.width,width);compare(poster.height,height);
        verify(host.pageData.lyricsShown);verify(host.pageData.autoNotes);compare(host.pageData.manualNoteLine,1);
        compare(host.pageData.lyricsScrollY,123);compare(host.pageData.lyricsFollowing,false);
        compare(host.pageData.position,position);
    }
    function test_videoHoldsPosition() {
        host.pageData.toggleLyrics();
        host.pageData.toggleNotes();
        host.pageData.seekToLine(1);
        var page = item('vinylSongPage');
        var lyrics = item('vinylLyricsColumn');
        var notes = item('vinylNotesColumn');
        var previousLyricsVisible = lyrics.visible;
        var previousNotesVisible = notes.visible;
        verify(previousLyricsVisible && previousNotesVisible,
               "Reader columns should be visible before opening video");
        var old = host.pageData.position;
        var albumRequestCount = 0;
        page.albumRequested.connect(function() { albumRequestCount += 1; });
        activateSongOption('vinylBarVideo');
        compare(host.pageData.position, old);
        var frame = item('vinylSongVideoFrame');
        verify(page.videoSurface === frame);
        compare(frame.objectName, "vinylSongVideoFrame");
        verify(frame.visible);
        verify(!containsText(page, "Video artwork"));
        verify(Math.abs(frame.width / frame.height - 16 / 9) < 0.001);
        verify(!lyrics.visible);
        verify(!notes.visible);
        mouseClick(frame, frame.width / 2, frame.height / 2);
        compare(albumRequestCount, 0, "The album overlay must not receive clicks during video");
        activateSongOption('vinylBarVideo');
        compare(host.pageData.videoShown, false);
        compare(host.pageData.position, old);
        compare(lyrics.visible, previousLyricsVisible);
        compare(notes.visible, previousNotesVisible);
    }

    function test_videoReusesSurfaceAndRestoresGeometry_data() {
        return [{tag:"desktop",width:1280,height:720},{tag:"narrow",width:800,height:720}];
    }
    function test_videoReusesSurfaceAndRestoresGeometry(data) {
        host.width=data.width;host.height=data.height;
        var page=item("vinylSongPage"),frame=page.videoSurface;
        waitForRendering(host.contentItem);
        var ordinaryParent=frame.parent;
        host.pageData.position=83;
        var attached=Qt.createQmlObject('import QtQuick; Item { property string identity: "existing-player-surface" }',frame);
        host.pageData.videoShown=true;
        tryCompare(host,"videoFullscreen",true);
        waitForRendering(host.contentItem);
        var position=host.pageData.position, paused=host.pageData.paused;
        var edition=host.pageData.playingEditionId, track=host.pageData.playingIndex;
        verify(page.videoSurface===frame);
        compare(frame.parent,page);
        compare(attached.parent,frame);
        compare(attached.identity,"existing-player-surface");
        compare(frame.width,data.width);compare(frame.height,data.height);
        compare(frame.mapToItem(host.contentItem,0,0),Qt.point(0,0));
        verify(item("vinylSongBack").visible);
        verifyVideoEdgeAlignment(page);
        verify(!item("vinylSongMetadata").visible);
        compare(host.pageData.playingEditionId,edition);compare(host.pageData.playingIndex,track);
        mouseClick(item("vinylBarVideo"));
        compare(host.pageData.videoShown, false, "Turning off video returns to audio");
        compare(host.videoFullscreen, false, "Leaving video leaves the full-window view");
        compare(frame.parent,ordinaryParent);
        compare(attached.parent,frame);
        compare(host.pageData.position,position);compare(host.pageData.paused,paused);
        attached.destroy();
    }
    function test_videoPointerOnlyWakesControls() {
        var page=item("vinylSongPage");
        host.pageData.videoShown=true;
        waitForRendering(host.contentItem);
        var pointer=item("vinylSongVideoPointer");
        var interactions=0, requests=0;
        page.videoInteraction.connect(function(){interactions++;});
        page.videoFullscreenRequested.connect(function(){requests++;});
        var paused=host.pageData.paused,position=host.pageData.position;
        mouseClick(pointer,pointer.width/2,pointer.height/2);
        verify(interactions>0);
        mouseDoubleClickSequence(pointer,pointer.width/2,pointer.height/2);
        compare(requests,0,"Double-click no longer toggles a second fullscreen mode");
        verify(host.pageData.videoShown);
        compare(host.pageData.paused,paused);compare(host.pageData.position,position);
    }

    function test_captureStates() {
        if (typeof VinylCaptureDirectory === "undefined" || !VinylCaptureDirectory)
            skip("Set VINYL_CAPTURE_DIR for visual captures");
        host.developerStrip = false;
        for (var size = 0; size < 2; size++) {
            host.width = size ? 1600 : 1280;
            host.height = size ? 900 : 720;
            host.pageData.setFixture('without-me');
            host.pageData.position = 36;
            var states = ['rest', 'lyrics', 'notes', 'auto', 'video', 'sagara'];
            for (var i = 0; i < states.length; i++) {
                host.pageData.lyricsShown = i > 0;
                host.pageData.autoNotes = i === 3;
                host.pageData.manualNoteLine = i === 2 ? 1 : -1;
                host.pageData.videoShown = i === 4;
                if (i === 5)
                    host.pageData.setFixture('mounamela');
                host.requestUpdate();
                waitForRendering(host.contentItem);
                var capture = grabImage(host.contentItem);
                compare(capture.width, host.width);
                capture.save(VinylCaptureDirectory + '/song-' + host.width + '-' + states[i] + '.png');
            }
        }
    }

    function test_bareSongTools() {
        var e = JSON.parse(JSON.stringify(host.pageData.playingEdition));
        e.hasLyrics = false;
        e.hasNotes = false;
        e.hasVideo = false;
        host.pageData.playingEdition = e;
        verify(!item('vinylBarLyrics').enabled);
        verify(!item('vinylBarVideo').enabled);
        verify(!item('vinylBarNotes').enabled);
        host.pageData.lyricsShown=true;
        verify(!item('vinylLyricsColumn').visible);
    }
    function test_manualNoteStaysPinnedUntilAutoResumed() {
        host.pageData.toggleNotes();
        host.pageData.seekToLine(1);
        host.pageData.showNotes(4);
        compare(item('vinylNotesColumn').shownLineIndex, 4);
        host.pageData.seekToLine(2);
        compare(item('vinylNotesColumn').shownLineIndex, 4);
        host.pageData.seekToLine(4);
        compare(host.pageData.manualNoteLine, 4);
        verify(item('vinylNotesColumn').noteCount >= 1);
        host.pageData.toggleLyrics();
        host.pageData.toggleLyrics();
        compare(host.pageData.manualNoteLine,4);
        host.page = 'album';
        host.page = 'song';
        verify(host.pageData.lyricsShown);
        verify(host.pageData.autoNotes);
        compare(host.pageData.manualNoteLine,4);
        mouseClick(item('vinylBarNotes'));
        compare(host.pageData.manualNoteLine,-1);
        verify(host.pageData.autoNotes);
        tryCompare(item('vinylNotesColumn'),"noteCount",1);
        mouseClick(item('vinylBarNotes'));
        verify(!host.pageData.autoNotes);
    }
    function test_manualScrollRestoresAndReturnDoesNotSeekOrUnpin() {
        host.pageData.toggleLyrics();host.pageData.toggleNotes();host.pageData.showNotes(4);
        var lyrics=item('vinylLyricsColumn'),scroll=item('vinylLyricsScroll');
        scroll.forceActiveFocus();keyClick(Qt.Key_PageDown);
        verify(!host.pageData.lyricsFollowing);
        verify(lyrics.contentY>0);
        var y=lyrics.contentY,position=host.pageData.position;
        host.pageData.seekToLine(4);
        compare(lyrics.contentY,y);
        host.pageData.toggleLyrics();host.pageData.toggleLyrics();
        tryCompare(lyrics,'contentY',y);
        compare(host.pageData.manualNoteLine,4);
        host.page='album';host.page='song';
        lyrics=item('vinylLyricsColumn');
        tryCompare(lyrics,'contentY',y);
        position=host.pageData.position;
        mouseClick(item('vinylLyricsResume'));
        verify(host.pageData.lyricsFollowing);
        compare(host.pageData.position,position);
        compare(host.pageData.manualNoteLine,4);
    }
    function test_immediateSeekIsNotRepeatedAfterVisibilityOrTrackChanges() {
        host.pageData.toggleLyrics();
        var before=host.pageData.position;
        mouseClick(item('vinylLyricLine_2'));
        host.pageData.toggleLyrics();
        wait(Application.styleHints.mouseDoubleClickInterval+50);
        compare(host.pageData.position,host.pageData.lyrics[2].time);
        host.pageData.toggleLyrics();
        mouseClick(item('vinylLyricLine_2'));
        host.pageData.next(1);
        wait(Application.styleHints.mouseDoubleClickInterval+50);
        compare(host.pageData.position,0);
        verify(host.pageData.lyricsFollowing);
        compare(host.pageData.manualNoteLine,-1);
    }
    function test_oneClickFollowsAutoAndReplacesManualNotes() {
        host.pageData.toggleLyrics();host.pageData.toggleNotes();
        host.pageData.seekToLine(1);
        mouseClick(item("vinylLyricLine_4"),10,10);
        compare(host.pageData.position,host.pageData.lyrics[4].time);
        compare(host.pageData.manualNoteLine,-1);verify(host.pageData.autoNotes);
        tryCompare(item("vinylNotesColumn"),"shownLineIndex",4);
        host.pageData.seekToLine(1);
        tryCompare(item("vinylNotesColumn"),"shownLineIndex",1);
        host.pageData.showNotes(4);
        mouseClick(item("vinylLyricLine_1"),10,10);
        compare(host.pageData.manualNoteLine,1);
        compare(item("vinylNotesColumn").shownLineIndex,1);
        mouseClick(item("vinylLyricLine_2"),10,10);
        compare(host.pageData.manualNoteLine,2);
        compare(host.pageData.activeNoteLine,-1);
        verify(!item("vinylNotesColumn").visible);
    }
}
