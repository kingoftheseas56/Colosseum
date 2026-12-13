import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "VinylSongPortrait"
    when: windowShown

    Component {
        id: fixture
        Window {
            id: host
            width: 412
            height: 915
            visible: true
            property bool narrowPortrait: true
            property bool fullscreenVideo: false
            readonly property bool compactLandscape: !narrowPortrait && width > height && height <= 480
            readonly property real footerMargin: compactLandscape ? 12 : theme.margin
            readonly property real bottomMargin: compactLandscape ? 8 : 18
            readonly property bool portraitSongStage: narrowPortrait && !song.videoShown

            App.Theme { id: theme }
            Vinyl.VinylPageData {
                id: playback
                frozen: true
                property bool canDownloadPlayingSong: true
                function downloadPlayingSong() {}
                function artwork(file) { return "" }
            }
            Item { id: backdrop; anchors.fill: parent }
            // The song page and HUD are siblings in VinylRuntime as well.
            Vinyl.VinylSongPage {
                id: song
                anchors.fill: parent
                pageData: playback
                portraitPlayerHeight: host.portraitSongStage ? hud.songHeight : 0
                titleBarHeight: host.fullscreenVideo ? 0 : host.compactLandscape ? 56 : 76
                contentBottomInset: host.fullscreenVideo ? 0 : host.bottomMargin
                    + (host.portraitSongStage ? 0 : hud.songHeight + (host.compactLandscape ? 8 : 14))
                videoFullscreen: host.fullscreenVideo
                App.TitlePageBar {
                    width: song.width
                    height: song.titleBarHeight
                    visible: !host.fullscreenVideo
                    z: 40
                    backLabel: "Album"
                    backObjectName: visible ? "vinylSongBack" : ""
                }
            }
            Vinyl.VinylPlayerBar {
                id: hud
                page: "song"
                pageData: playback
                backdrop: backdrop
                portraitLayout: host.portraitSongStage
                identityInStage: host.portraitSongStage
                x: portraitLayout ? song.sideInset : host.footerMargin
                y: portraitLayout ? song.portraitPlayerTop : host.height - height - host.bottomMargin
                width: host.width - x - (portraitLayout ? song.sideInset : host.footerMargin)
                onVideoRequested: playback.toggleVideo()
            }
        }
    }

    SignalSpy { id: coverMotion; signalName: "widthChanged" }

    function openPreview(properties) {
        const host = createTemporaryObject(fixture, null, properties || {});
        verify(host);
        host.requestActivate();
        verify(waitForRendering(host.contentItem));
        return host;
    }

    function verifyCentering(host) {
        const page = findChild(host, "vinylSongPage");
        const cover = findChild(host, "vinylSongPoster");
        const pills = findChild(host, "vinylSongLyricsHeading");
        const topGap = cover.mapToItem(page, 0, 0).y - page.titleBarHeight;
        const bottomGap = page.viewportHeight - pills.mapToItem(page, 0, pills.height).y;
        verify(Math.abs(topGap - bottomGap) <= 2,
            "Top and bottom gaps should match: " + topGap + " vs " + bottomGap);
    }

    function test_closedLyricsCentersStack_data() {
        return [{ tag: "full-width", height: 915 }, { tag: "height-limited", height: 700 }];
    }

    function test_closedLyricsCentersStack(data) {
        const host = openPreview({ height: data.height });
        const page = findChild(host, "vinylSongPage");
        const cover = findChild(host, "vinylSongPoster");
        const metadata = findChild(host, "vinylSongMetadata");
        const hud = findChild(host, "vinylPlayerBar");
        const pills = findChild(host, "vinylSongLyricsHeading");
        verify(!findChild(host, "vinylLyricsColumn").visible);
        verifyCentering(host);
        const contentWidth = page.width - 2 * page.sideInset;
        // Allow the existing gaps between art, metadata, controls and pills.
        const expectedWidth = Math.min(contentWidth, page.viewportHeight - page.titleBarHeight
            - metadata.height - hud.height - pills.height - 10 - 16 - 12);
        fuzzyCompare(cover.width, expectedWidth, 0.5);
    }

    function test_lyricsToggleMovesCoverAndKeepsReaderBelowPills() {
        const host = openPreview();
        const page = findChild(host, "vinylSongPage");
        const cover = findChild(host, "vinylSongPoster");
        const pills = findChild(host, "vinylSongLyricsHeading");
        const tool = findChild(host, "vinylBarLyrics");
        const lyrics = findChild(host, "vinylLyricsColumn");
        const closedWidth = cover.width;
        coverMotion.target = cover;
        coverMotion.clear();
        mouseClick(tool);
        tryCompare(cover, "width", 216);
        verify(coverMotion.count > 1, "The cover animates rather than snapping to 216");
        verify(lyrics.visible && lyrics.height > 0);
        compare(lyrics.mapToItem(page, 0, 0).y, pills.mapToItem(page, 0, pills.height).y + 8);
        mouseClick(tool);
        tryCompare(cover, "width", closedWidth);
        verify(!lyrics.visible);
        verifyCentering(host);
        coverMotion.target = null;
    }

    function test_videoHudSpansPortrait_data() {
        return [{ tag: "412", width: 412 }, { tag: "320", width: 320 }];
    }

    function test_videoHudSpansPortrait(data) {
        const host = openPreview({ width: data.width });
        const page = findChild(host, "vinylSongPage");
        const hud = findChild(host, "vinylPlayerBar");
        const tool = findChild(host, "vinylBarVideo");
        mouseClick(tool);
        tryCompare(page, "videoShown", true);
        compare(hud.width, page.width, "The HUD spans the whole page");
        compare(hud.mapToItem(page, 0, 0).x, 0, "The HUD starts at the left edge");
        compare(hud.height, 164);
        compare(hud.y, host.height - 164 - 18);
        const download = findChild(hud, "vinylBarDownload");
        verify(download.visible && download.enabled);
        for (const name of ["Download", "Like", "Video", "Queue", "Mute", "VolumeInline"]) {
            const button = findChild(hud, "vinylBar" + name);
            const pos = button.mapToItem(hud, 0, 0);
            verify(button.visible && pos.x >= 18 && pos.x + button.width <= hud.width - 18,
                name + " fits inside the HUD's horizontal padding");
            compare(pos.y, name === "VolumeInline" ? download.y + 3 : download.y);
        }
        mouseClick(tool);
        tryCompare(page, "videoShown", false);
        compare(hud.x, page.sideInset);
        compare(hud.width, page.width - 2 * page.sideInset);
        host.width += 4;
        tryCompare(hud, "width", page.width - 2 * page.sideInset);
    }

    function test_videoBackUsesSongHeader_data() {
        return [{ tag: "412x915", width: 412, height: 915 },
                { tag: "320x568", width: 320, height: 568 }];
    }

    function test_videoBackUsesSongHeader(data) {
        const host = openPreview({ width: data.width, height: data.height });
        const page = findChild(host, "vinylSongPage");
        const albumBack = findChild(page, "vinylSongBack");
        verify(albumBack.visible);
        // Match the chevron/label centerline, not the video Back's larger hit area.
        const normalPosition = albumBack.mapToItem(page, 0, albumBack.height / 2);
        mouseClick(findChild(host, "vinylBarVideo"));
        tryCompare(page, "videoShown", true);
        // The live runtime enters its immersive video state even on a portrait phone.
        host.fullscreenVideo = true;
        const videoBack = findChild(page, "vinylSongBack");
        const frame = page.videoSurface;
        verify(videoBack.visible && frame.visible);
        const backBottom = videoBack.mapToItem(page, 0, videoBack.height).y;
        verify(backBottom <= frame.mapToItem(page, 0, 0).y,
            "Back must be entirely above the video frame");
        compare(videoBack.mapToItem(page, 0, videoBack.height / 2), normalPosition);
        compare(videoBack.variant, albumBack.variant);
        verify(!findChild(videoBack, "vinylSongBackScrim").visible);
        fuzzyCompare(frame.width / frame.height, 16 / 9, 0.001);
        let backRequests = 0;
        page.backRequested.connect(() => backRequests++);
        mouseClick(videoBack);
        compare(backRequests, 1);
    }

    function test_nonPortraitGeometry_data() {
        return [{ tag: "compact-landscape", width: 915, height: 412, margin: 12, bottom: 8 },
                { tag: "desktop", width: 1280, height: 800, margin: 54, bottom: 18 }];
    }

    function test_nonPortraitGeometry(data) {
        const host = openPreview({ width: data.width, height: data.height, narrowPortrait: false });
        const page = findChild(host, "vinylSongPage");
        const cover = findChild(host, "vinylSongPoster");
        const hud = findChild(host, "vinylPlayerBar");
        const hudWidth = data.width - 2 * data.margin;
        // HEAD's square cover fit: compact landscape reserves the title/byline;
        // desktop has room for the full 36% centre column.
        const art = data.tag === "compact-landscape"
            ? page.viewportHeight - page.fitReserve : data.width * 0.36;
        fuzzyCompare(cover.width, art, 0.01);
        fuzzyCompare(cover.height, art, 0.01);
        mouseClick(findChild(host, "vinylBarLyrics"));
        fuzzyCompare(cover.width, art, 0.01);
        host.fullscreenVideo = true;
        mouseClick(findChild(host, "vinylBarVideo"));
        tryCompare(page, "videoShown", true);
        const frame = findChild(host, "vinylSongVideoFrame");
        compare(frame.parent, page);
        compare(frame.width, page.width);
        compare(frame.height, page.height);
        compare(hud.x, data.margin);
        compare(hud.width, hudWidth);
        compare(hud.height, 104);
        compare(hud.y, data.height - 104 - data.bottom);
        compare(findChild(hud, "vinylBarDownload").x, hudWidth - 371);
    }
}
