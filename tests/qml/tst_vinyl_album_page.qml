import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "VinylAlbumPage"
    when: windowShown
    property var host
    Component { id: isolatedBackdrop; Vinyl.VinylBackdrop { contentStore: null } }
    Component {
        id: albumWithActions
        Vinyl.VinylAlbumPage {
            backdrop: host.contentItem
            width: host.width
            height: host.height
            tankorentEnabled: true
            queueActionsEnabled: true
            pageData: Vinyl.VinylPageData {
                snapshotEdition: Object.assign({}, host.pageData.shownEdition, { sourceAlbum: { type: "album" } })
                property bool personalEnabled: true
                function enqueueAlbum() {}
                function shownAlbumRows() { return [{}] }
                function addRowsToPlaylist() {}
            }
        }
    }
    function item(name) {
        function walk(o) {
            if (o.objectName === name)
                return o;
            var children = o.children || [];
            for (var i = 0; i < children.length; i++) {
                var found = walk(children[i]);
                if (found)
                    return found;
            }
            return null;
        }
        return findChild(host, name) || walk(host.contentItem);
    }
    function init() {
        var c = Qt.createComponent("../../qml/vinyl/VinylPagesPrototype.qml");
        verify(c.status === Component.Ready, c.errorString());
        host = c.createObject(null);
        verify(host !== null);
        host.pageData.frozen = true;
        tryCompare(host, "ready", true);
    }
    function cleanup() {
        if (host) {
            host.close();
            host.destroy();
        }
    }
    function test_backdropResizeUsesCurrentArtworkGeometry() {
        function standardEffect(node) {
            if (node.blurMax !== undefined && node.source && node.source.fillMode !== undefined)
                return node;
            for (var i = 0; i < node.children.length; ++i) {
                var effect = standardEffect(node.children[i]);
                if (effect)
                    return effect;
            }
            return null;
        }
        var backdrop = createTemporaryObject(isolatedBackdrop, host.contentItem);
        verify(backdrop !== null);
        backdrop.width = 640;
        backdrop.height = 480;
        var effect = standardEffect(backdrop);
        verify(effect !== null);
        var originalWidth = backdrop.width;
        var originalHeight = backdrop.height;
        for (var offset of [1, 0]) {
            backdrop.width = originalWidth + offset;
            backdrop.height = originalHeight + offset;
            tryVerify(function() {
                var padding = effect.blurMax * (1 + effect.blurMultiplier);
                var expectedWidth = effect.source.width * (1 + 2 * padding / effect.width);
                var expectedHeight = effect.source.height * (1 + 2 * padding / effect.height);
                return Math.abs(effect.itemRect.width - expectedWidth) < 0.001
                    && Math.abs(effect.itemRect.height - expectedHeight) < 0.001;
            }, 1000, "Blur source rectangle must follow the current artwork size after resize");
        }
    }
    function test_sectionIconsAreDistinctAndLoaded() {
        var sidebar = item("vinylRowIndexSidebar");
        var sources = {};
        for (var i = 0; i < sidebar.visibleRows.length; ++i) {
            var row = sidebar.visibleRows[i];
            verify(!!row.iconSource, row.key + " needs an explicit section icon");
            verify(!sources[row.iconSource], "Section icons must be distinct");
            sources[row.iconSource] = true;
            var icon = item("vinylRowIndexRow_" + row.key + "Icon");
            verify(icon !== null);
            tryCompare(icon, "status", Image.Ready);
        }
    }
    function test_hudOpensSongWithoutHijackingControls() {
        var bar = item("vinylPlayerBar");
        mouseClick(bar, 35, 35);
        compare(host.page, "song", "Artwork must open the playing song");
        host.page = "album";
        mouseClick(item("vinylBarOpenSong"));
        compare(host.page, "song");
        host.page = "album";
        var paused = host.pageData.paused;
        mouseClick(item("vinylBarPlay"));
        compare(host.page, "album", "Transport must not navigate");
        compare(host.pageData.paused, !paused);
        var index = host.pageData.playingIndex;
        mouseClick(item("vinylBarNext"));
        compare(host.page, "album");
        compare(host.pageData.playingIndex, index + 1);
    }
    function test_headerActionsAlign_data() {
        return [
            { tag: "laptop", width: 1280, queue: true },
            { tag: "short-landscape", width: 820, queue: true },
            { tag: "narrow", width: 568, queue: false }
        ];
    }
    function test_headerActionsAlign(data) {
        host.width = data.width;
        const page = createTemporaryObject(albumWithActions, host.contentItem, { queueActionsEnabled: data.queue });
        verify(page);
        const group = findChild(page, "vinylAlbumActions");
        const title = findChild(page, "vinylAlbumTitle");
        const source = findChild(page, "vinylAlbumTankorent");
        const play = findChild(group, "vinylAlbumPlay");
        const collections = findChild(group, "vinylAlbumAddToCollections");
        const more = findChild(group, "vinylAlbumMore");
        const menu = findChild(group, "vinylAlbumMenu");
        verify(group && title && source && play && collections && more && menu);
        verify(waitForRendering(group));
        compare(play.mapToItem(page, 0, 0).x, title.mapToItem(page, 0, 0).x);
        compare(collections.y, play.y);
        compare(more.y, play.y);
        verify(collections.x > play.x + play.width);
        verify(more.x > collections.x + collections.width);
        verify(more.x + more.width <= group.width);
        verify(source.mapToItem(page, 0, 0).y + source.height <= group.mapToItem(page, 0, 0).y);
        verify(!menu.opened);

        more.activate();
        tryCompare(menu, "opened", true);
        for (const name of ["Shuffle", "Save", "Playlist"])
            verify(findChild(menu, "vinylAlbum" + name).visible);
        compare(findChild(menu, "vinylAlbumNext").visible, data.queue);
        compare(findChild(menu, "vinylAlbumQueue").visible, data.queue);
        keyClick(Qt.Key_Escape);
        tryCompare(menu, "opened", false);
        play.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(play, "activeFocus", true);
        verify(more.activate(Qt.MouseFocusReason));
        tryCompare(menu, "opened", true);
        menu.close();
        tryCompare(menu, "opened", false);
        tryCompare(page, "activeFocus", true);
        verify(!play.activeFocus);
    }
    function test_tankorentHeaderActionShowsLogoAndRequestsSources() {
        const page = createTemporaryObject(albumWithActions, host.contentItem);
        verify(page);
        const tankorent = findChild(page, "vinylAlbumTankorent");
        verify(tankorent && tankorent.visible);
        const logo = findChild(tankorent, "vinylAlbumTankorentIcon");
        verify(logo && String(logo.source).endsWith("/tankorent.png"), "Tankorent must have its own logo");
        tryCompare(logo, "status", Image.Ready);
        const label = findChild(tankorent, "vinylAlbumTankorentLabel");
        compare(label.text, "Find lossless releases on Tankorent");
        compare(label.font.family, "Fraunces");
        compare(tankorent.accessibleName, label.text);
        let invoker = null;
        page.tankorentRequested.connect(item => invoker = item);
        verify(tankorent.activate());
        compare(invoker, tankorent);
    }
    function test_downloadedAlbumKeepsTankorentForAnotherEdition() {
        const page = createTemporaryObject(albumWithActions, host.contentItem);
        verify(page);
        const slot = findChild(page, "vinylAlbumTankorent");
        verify(slot && slot.visible);
        verify(!page.albumDownloaded, "an undownloaded album keeps its Tankorent action");
        compare(slot.accessibleName, "Find lossless releases on Tankorent");
        const edition = Object.assign({}, page.pageData.shownEdition, {origin: "youtube-music"});
        page.pageData.snapshotEdition = edition;
        page.pageData.shownEditionId = edition.id;
        const completed = {artist: edition.artist, title: edition.name, albumEditionId: edition.id, availability: "ready"};
        const legacy = {artist: edition.artist, title: edition.name, availability: "ready"};
        page.downloadedAlbums = [legacy];
        verify(!page.albumDownloaded, "an ambiguous old row does not identify this edition");
        page.downloadedAlbums = [completed];
        verify(page.albumDownloaded, "the exact edition is recognised as downloaded");
        // Your copies shows what is here; Tankorent stays open for another edition.
        compare(slot.accessibleName, "Find lossless releases on Tankorent");
        verify(findChild(slot, "vinylAlbumTankorentIcon").visible);
        let requests = 0;
        page.tankorentRequested.connect(() => requests++);
        verify(slot.activate());
        compare(requests, 1, "a downloaded album can still look for another release");
        page.downloadedAlbums = [Object.assign({}, completed, {availability: "partial"})];
        verify(!page.albumDownloaded, "a partial copy clears the downloaded state");
        page.downloadedAlbums = [];
        verify(!page.albumDownloaded, "a deleted row clears the downloaded state");
    }
    function test_yourCopiesKeepTheTracklistAndChooseWhatPlays() {
        const page = createTemporaryObject(albumWithActions, host.contentItem);
        verify(page);
        const section = findChild(page, "vinylAlbumCopies");
        verify(section && !section.visible, "no copies, no section");
        const tracks = page.trackCount;
        const flac = {id: "a".repeat(40), title: "Album", path: "/music/Album-AAAA", bytes: 314572800, trackCount: 2,
                      paths: ["/music/Album-AAAA/Album (2007) [FLAC]/01.flac", "/music/Album-AAAA/Album (2007) [FLAC]/02.flac"]};
        const mp3 = {id: "b".repeat(40), title: "Album", path: "/music/Album-BBBB", bytes: 104857600, trackCount: 1,
                     paths: ["/music/Album-BBBB/02.mp3"]};
        page.copies = [mp3];
        verify(!section.visible, "one copy simply plays, as in Biblio");
        page.copies = [flac, mp3];
        tryCompare(section, "visible", true);
        compare(page.trackCount, tracks, "copies never replace the catalogue tracklist");
        verify(!findChild(page, "vinylAlbumCopyCatalogue"), "the choice is between copies only");
        const first = findChild(page, "vinylAlbumCopy_0");
        const second = findChild(page, "vinylAlbumCopy_1");
        verify(first && second);
        verify(first.accessibleName.indexOf("FLAC edition") === 0, first.accessibleName);
        verify(first.accessibleName.indexOf("Copy 1") > 0 && first.accessibleName.indexOf("300 MB") > 0);
        verify(first.accessibleName.indexOf("Album (2007) [FLAC]") > 0, "the release folder names the copy");
        verify(second.accessibleName.indexOf("MP3 edition") === 0);
        page.chosenCopyId = mp3.id;
        verify(second.chosen && !first.chosen);
        let chosen = "";
        page.copyChosen.connect(id => chosen = id);
        verify(first.activate());
        compare(chosen, flac.id);
        let played = [];
        page.copyPlayer = index => { played.push(index); return true; };
        verify(findChild(page, "vinylAlbumPlay").activate());
        compare(played, [-1], "Play uses the chosen copy");
        verify(findChild(page, "vinylTrackRow_0").activate());
        compare(played, [-1, 0], "a track row plays that song from the chosen copy");
        page.chosenCopyId = "";
        verify(findChild(page, "vinylTrackRow_0").activate());
        compare(played, [-1, 0], "with no copy chosen the catalogue streams");
    }
    function test_songTheCatalogueCannotStreamPlaysFromTheChosenCopy() {
        const page = createTemporaryObject(albumWithActions, host.contentItem);
        verify(page);
        page.pageData.snapshotEdition = Object.assign({}, page.pageData.shownEdition, {
            discs: [[{ id: "a", title: "BLOOD.", seconds: 118, available: false }, { id: "b", title: "DNA.", seconds: 185 }]]
        });
        const row = findChild(page, "vinylTrackRow_0");
        verify(row);
        tryCompare(row, "enabled", false);
        let played = [];
        page.copyPlayer = index => { played.push(index); return true; };
        page.copyHas = index => index === 0;
        page.chosenCopyId = "c".repeat(40);
        tryCompare(row, "enabled", true);
        verify(row.activate());
        compare(played, [0], "the copy plays the song YouTube cannot");
        page.chosenCopyId = "";
        tryCompare(row, "enabled", false);
    }
    function test_localAlbumRequiresOneCompleteDownloadCopy() {
        const page = createTemporaryObject(albumWithActions, host.contentItem);
        verify(page);
        const shared = "/music/Album-test/shared.flac";
        const other = "/music/Album-test/other.flac";
        page.pageData.snapshotEdition = Object.assign({}, page.pageData.shownEdition, {
            origin: "local", discs: [[{localPath: shared}, {localPath: other}]]
        });
        page.downloadedAlbums = [{paths: [shared], availability: "ready"}, {paths: [other], availability: "ready"}];
        verify(!page.albumDownloaded, "one shared track or paths from unrelated copies do not prove the album");
        page.downloadedAlbums = [{paths: [other, shared], availability: "ready"}];
        verify(page.albumDownloaded, "a complete matching copy is marked downloaded");
    }
    function backdropNode(node, name) {
        if (node.objectName === name)
            return node;
        for (var i = 0; i < node.children.length; ++i) {
            var found = backdropNode(node.children[i], name);
            if (found)
                return found;
        }
        return null;
    }
    // Hemanth 2026-11-29 (Dexter: Season 1): light text vanished over a near-white cover. The
    // backdrop measures the cover and deepens its wash on bright art; dark art keeps the baseline.
    function test_brightCoverDeepensWashDarkCoverKeepsBaseline() {
        var backdrop = createTemporaryObject(isolatedBackdrop, host.contentItem, { width: 640, height: 480 });
        verify(backdrop !== null);
        var wash = backdropNode(backdrop, "vinylBackdropWash");
        var luma = backdropNode(backdrop, "vinylBackdropLuma");
        verify(wash !== null && luma !== null);
        backdrop.source = Qt.resolvedUrl("fixtures/backdrop/white-cover.png");
        tryVerify(function() { return luma.luma > 0.9; }, 5000, "the white cover is measured as bright");
        tryVerify(function() { return wash.topAlpha >= 0.77 && wash.bottomAlpha >= 0.89; }, 3000,
                  "a bright cover gets the deep wash so light text keeps contrast");
        backdrop.source = Qt.resolvedUrl("fixtures/backdrop/dark-cover.png");
        tryVerify(function() { return luma.luma < 0.15; }, 5000, "the dark cover is measured as dark");
        tryVerify(function() { return Math.abs(wash.topAlpha - 0.42) < 0.001
                                  && Math.abs(wash.bottomAlpha - 0.76) < 0.001; }, 3000,
                  "a dark cover keeps the baseline wash exactly");
    }
    // The dock and player bar float over the page bottom; the title block must clear them.
    function test_albumTextClearsFloatingDockAndBar_data() {
        return [
            { tag: "short-desktop", width: 1280, height: 672 },
            { tag: "large-desktop", width: 1600, height: 900 },
            { tag: "full-hd", width: 1920, height: 1040 }
        ];
    }
    function test_albumTextClearsFloatingDockAndBar(data) {
        host.width = data.width;
        host.height = data.height;
        var page = item("vinylAlbumPage");
        // Full-window details: the real page spans the window (y 0, height = window); the prototype
        // anchors it between its own chrome, so release those anchors here.
        page.anchors.top = undefined;
        page.anchors.bottom = undefined;
        page.y = 0;
        page.height = data.height;
        page.titleBarHeight = 76;       // the full-window DetailBar (TitlePageBar) height
        page.contentEndPadding = 124;   // dock + player bar footprint + gap, as VinylScrollInsets reports it
        page.contentY = 0;
        var cover = item("vinylAlbumCover");
        verify(waitForRendering(cover));
        verify(page.coverSize >= 220 && page.coverSize <= 440, "the cover stays between its 220 floor and 440");
        var actions = item("vinylAlbumActions");
        verify(page.albumDetailsFit, "cover, title, artist, facts and actions fit above the dock and bar");
        verify(actions.mapToItem(page, 0, 0).y + actions.height <= page.visibleHeight,
               "nothing in the info column sits under the dock or bar at first load");
    }
    function test_coverKeepsScaleInShortViewport() {
        var page=item("vinylAlbumPage");
        page.height=390;
        wait(0);
        // Agent 0 2026-11-29: on short windows the cover shrinks (floor 220) so the info column clears the dock.
        verify(page.coverSize>=220, "Album artwork keeps at least its 220 short-window floor.");
        verify(page.contentHeight>=page.coverSize+page.albumMetadataHeight+48,
            "Scrolling must keep artwork and metadata reachable in a short viewport.");
    }
    function test_barStates() {
        var bar = item("vinylPlayerBar");
        verify(item("vinylBarQueue").visible);
        verify(!item("vinylBarLyrics").visible);
        verify(!item("vinylBarNotes").visible);
        host.page = "song";
        verify(item("vinylBarQueue").visible);
        verify(item("vinylBarLyrics").visible);
        verify(item("vinylBarNotes").visible);
        verify(item("vinylBarVideo").visible);
        host.pageData.setFixture("mounamela");
        verify(!item("vinylBarVideo").enabled);
        host.pageData.setSourceState("finding");
        compare(item("vinylBarYouTube"), null, "The song bar no longer has a source switch");
        compare(item("vinylBarTankorent"), null, "Tankorent is an album action, not a song source");
        verify(bar.busy);
        host.pageData.setSourceState("playing");
        verify(!bar.busy);
        host.pageData.position = host.pageData.duration / 2;
        compare(bar.seekFraction, 0.5);
        var old = host.pageData.playingIndex;
        mouseClick(item("vinylBarNext"));
        compare(host.pageData.playingIndex, old + 1);
    }

    function test_trackRows() {
        var page = item("vinylAlbumPage");
        compare(page.trackCount, 9);
        var count = 0;
        for (var i = 0; i < 9; i++)
            if (item("vinylTrackRow_" + i).artistLine)
                count++;
        compare(count, 1);
        var row = item("vinylTrackRow_2");
        mouseClick(row);
        compare(host.pageData.playingIndex, 2);
        verify(row.playing);
        var first = item("vinylTrackRow_0");
        var at = first.mapToItem(host.contentItem, 0, 0);
        verify(at.y >= 0 && at.y + first.height < host.height);
        verify(!page.discSwitchVisible);
        host.pageData.selectEdition("40");
        verify(page.discSwitchVisible);
        verify(waitForRendering(item("vinylDisc_1")));
        mouseClick(item("vinylDisc_1"));
        compare(page.trackCount, 10);
    }
    function test_coverRetainsScaleAndScrollReachability_data() {
        return [
            { tag: "short-desktop", width: 1280, height: 672 },
            { tag: "desktop", width: 1280, height: 720 },
            { tag: "large-desktop", width: 1600, height: 900 }
        ];
    }
    function test_coverRetainsScaleAndScrollReachability(data) {
        host.width = data.width;
        host.height = data.height;
        var page = item("vinylAlbumPage");
        var cover = item("vinylAlbumCover");
        page.contentY = 0;
        verify(waitForRendering(cover));
        compare(cover.width, cover.height, "Album artwork must stay square");
        verify(cover.width >= 220 && cover.width <= 440,
               "Album artwork stays between its 220 short-window floor and 440");
        var at = cover.mapToItem(page, 0, 0);
        verify(at.y >= 0 && at.y < page.height,
               "The top of the cover must be visible before scrolling");
        var maxScroll = Math.max(0, page.contentHeight - page.height);
        page.contentY = Math.max(0, Math.min(maxScroll, at.y + cover.height - page.height));
        verify(waitForRendering(cover));
        at = cover.mapToItem(page, 0, 0);
        verify(at.y + cover.height > 0 && at.y + cover.height <= page.height,
               "The bottom of the cover must be reachable by scrolling");
        var action = item("vinylAlbumPlay");
        var actionAt = action.mapToItem(page, 0, 0);
        page.contentY = Math.max(0, Math.min(maxScroll, page.contentY + actionAt.y));
        verify(waitForRendering(cover));
        actionAt = action.mapToItem(page, 0, 0);
        verify(actionAt.y >= 0 && actionAt.y + action.height <= page.height,
               "Album actions must remain reachable by scrolling");
    }
    function test_sectionsAndEdition() {
        var page = item("vinylAlbumPage");
        var names = ["about", "credits", "videos", "editions", "more", "information"];
        var y = -1;
        for (var i = 0; i < names.length; i++) {
            var section = item("vinylSection_" + names[i]);
            verify(section !== null);
            verify(section.y > y);
            y = section.y;
        }
        var grid = item("vinylCreditsGrid");
        var before = grid.groupCount;
        item("vinylAllCredits").activate();
        verify(grid.groupCount > before);
        compare(item("vinylAllCredits").accessibleName, "Fewer credits");
        var sections = item("vinylSection_editions");
        for (i = 1; i < sections.editionYears.length; i++)
            verify(sections.editionYears[i] >= sections.editionYears[i - 1]);
        page.contentY = 300;
        var index = host.pageData.playingIndex;
        item("vinylEdition_40").activate();
        compare(page.shownEditionId, "40");
        compare(page.contentY, 0);
        compare(host.pageData.playingIndex, index);
        compare(host.pageData.playingEditionId, "original");
        host.pageData.setFixture("without-me");
        verify(item("vinylInfo_barcode") === null || !item("vinylInfo_barcode").visible);
    }
    function test_barcode() {
        var c = Qt.createComponent("../../qml/vinyl/VinylBarcode.qml");
        verify(c.status === Component.Ready, c.errorString());
        var b = createTemporaryObject(c, host.contentItem, {
            digits: "074643811217"
        });
        verify(b.valid);
        verify(b.bars.length > 0);
        compare(b.bars.length, 95);
        // The width of the encoded symbol must preserve zero-bit spaces.
        verify(b.symbolWidth >= 159);
        b.digits = "074643811218";
        verify(!b.valid);
        compare(b.bars.length, 0);
        compare(b.displayDigits, "074643811218");
    }
    function test_sidebar() {
        var page = item("vinylAlbumPage");
        var sidebar = item("vinylRowIndexSidebar");
        compare(sidebar.visibleRows.length, 6);
        var section = item("vinylSection_more");
        section.visible = false;
        compare(sidebar.visibleRows.length, 5);
        section.visible = true;
        sidebar.rowRequested(item("vinylSection_editions"));
        compare(page.currentSectionKey, "editions");
        sidebar.collapsed = false;
        tryCompare(sidebar, "width", sidebar.openWidth);
        verify(item("vinylSection_editions").mapToItem(page, 0, 0).x >= sidebar.x + sidebar.width, "Open sidebar must not cover section text");
        var railY = sidebar.mapToItem(page, 0, 0).y;
        verify(railY >= 0 && railY < page.height, "Sidebar must be inside the visible page after a jump");
        sidebar.rowRequested(item("vinylSection_editions"));
        var y = item("vinylSection_editions").mapToItem(page, 0, 0).y;
        verify(Math.abs(y - sidebar.pinLine) < 2);
    }

    function test_allEditions() {
        var sections = item("vinylSection_editions").parent;
        sections.editionThreshold = 2;
        verify(item("vinylAllEditions").visible);
        item("vinylAllEditions").activate();
        verify(item("vinylEdition_40") !== null);
        compare(item("vinylAllEditions").accessibleName, "Fewer editions");
    }
    function test_captureStates() {
        if (typeof VinylCaptureDirectory === "undefined" || !VinylCaptureDirectory)
            skip("Set VINYL_CAPTURE_DIR for visual captures");
        host.developerStrip = false;
        var page = item("vinylAlbumPage");
        for (var size = 0; size < 2; size++) {
            host.width = size ? 1600 : 1280;
            host.height = size ? 900 : 720;
            page.contentY = 0;
            host.requestUpdate();
            waitForRendering(host.contentItem);
            var capture = grabImage(host.contentItem);
            compare(capture.width, host.width);
            capture.save(VinylCaptureDirectory + '/album-' + host.width + '-first.png');
            var sections = ['about', 'credits', 'videos', 'editions', 'more', 'information'];
            for (var i = 0; i < sections.length; i++) {
                item('vinylRowIndexSidebar').rowRequested(item('vinylSection_' + sections[i]));
                host.requestUpdate();
                waitForRendering(host.contentItem);
                var capture = grabImage(host.contentItem);
                compare(capture.width, host.width);
                capture.save(VinylCaptureDirectory + '/album-' + host.width + '-' + sections[i] + '.png');
            }
            item('vinylRowIndexSidebar').collapsed = false;
            tryCompare(item('vinylRowIndexSidebar'), 'width', 240);
            item('vinylRowIndexSidebar').rowRequested(item('vinylSection_information'));
            host.requestUpdate();
            waitForRendering(host.contentItem);
            var capture = grabImage(host.contentItem);
            compare(capture.width, host.width);
            capture.save(VinylCaptureDirectory + '/album-' + host.width + '-sidebar-open.png');
            item('vinylRowIndexSidebar').collapsed = true;
            tryCompare(item('vinylRowIndexSidebar'), 'width', 52);
        }
        page.contentY = 0;
        for (var state of ['playing', 'finding', 'retrying']) {
            host.pageData.setSourceState(state);
            host.requestUpdate();
            waitForRendering(host.contentItem);
            var capture = grabImage(host.contentItem);
            compare(capture.width, host.width);
            capture.save(VinylCaptureDirectory + '/bar-' + state + '.png');
        }
    }

    function test_albumVideoCanReturnToPoster() {
        item("vinylVideo_0").activate();
        compare(host.page, "song");
        verify(host.pageData.videoShown);
        verify(item("vinylBarVideo").enabled);
        waitForRendering(host.contentItem);
        mouseClick(item("vinylBarVideo"));
        verify(!host.pageData.videoShown);
    }
}
