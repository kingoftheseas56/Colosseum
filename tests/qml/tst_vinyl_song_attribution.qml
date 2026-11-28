import QtQuick
import QtQuick.Window
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylSongAttribution"
    when: windowShown
    visible: true
    width: 1280
    height: 620
    property var data
    property var page
    property var desktopWindow

    Component {
        id: dataFactory
        QtObject {
            property var playingTrack: ({title: "An original song", artists: ["Original artist"]})
            property var playingEdition: ({id: "original", title: "Original album", artist: "Original artist", cover: "", origin: "stream"})
            property bool personalEnabled: true
            property bool canDownloadPlayingSong: true
            property bool songIsSaved: false
            function downloadPlayingSong() {}
            function togglePlayingSongSaved() {}
            function addPlayingSongToPlaylist() {}
            property var playingCredits: []
            property bool lyricsShown: true
            property bool autoNotes: false
            property bool videoShown: false
            property bool hasLyrics: true
            property bool hasNotes: true
            property bool timedLyrics: false
            property var lyrics: [{text: "An original opening"}, {text: "An original ending"}]
            property string lyricsStatus: "plain"
            property string lyricsSource: "lrclib"
            property string lyricsError: ""
            property string lyricsDocumentId: "document:one"
            property string readingContextKey: "song:one"
            property bool lyricsFollowing: true
            property real lyricsScrollY: 0
            property real notesScrollY: 0
            property int currentLineIndex: -1
            property int manualNoteLine: 0
            property int activeNoteLine: 0
            property real position: NaN
            property var notes: ({})
            property string annotationsStatus: "ready"
            property int annotationCount: 2
            property string geniusSongId: "42"
            function noteWindow(index) { return 120000; }
            function artwork(value) { return ""; }
            function toggleNotes() {
                autoNotes = manualNoteLine >= 0 || !autoNotes;
                manualNoteLine = -1;
                activeNoteLine = autoNotes && notes[currentLineIndex] ? currentLineIndex : -1;
            }
            function seekToLine(index) {
                position = lyrics[index].time;
                currentLineIndex = index;
                activeNoteLine = autoNotes && notes[index] ? index : -1;
            }
            function showNotes(index) {
                manualNoteLine = index;
                activeNoteLine = index;
            }
        }
    }
    Component { id: pageFactory; Vinyl.VinylSongPage {} }
    Component {
        id: desktopFactory
        Window {
            id: desktop
            required property var songData
            visible: true
            property alias song: song
            property alias hud: hud
            Item { id: backdrop; anchors.fill: parent }
            Vinyl.VinylSongPage {
                id: song
                anchors.fill: parent
                pageData: desktop.songData
                contentBottomInset: desktop.height - hud.y + 14
                titleBarHeight: 76
                artistNavigationEnabled: true
            }
            Vinyl.VinylPageData { id: playback; frozen: true }
            Vinyl.VinylPlayerBar {
                id: hud
                width: parent.width
                y: parent.height - height - 18
                page: "song"
                pageData: playback
                backdrop: backdrop
            }
        }
    }

    function note(id, authors, votes) {
        return {source: "genius", sourceUrl: "https://genius.com/" + id,
            text: "An original explanation.", authors: authors, votes: votes || 0};
    }
    function init() {
        data = dataFactory.createObject(test);
        data.notes = {0: [note("101", [{id: "1", name: "First", url: "https://genius.com/First"}], 20)]};
        page = pageFactory.createObject(test, {pageData: data, width: test.width, height: test.height});
        verify(page !== null);
        wait(0);
    }
    function cleanup() {
        if (desktopWindow) {
            desktopWindow.close();
            desktopWindow.destroy();
            desktopWindow = null;
            wait(0);
        }
        page.destroy();
        wait(0);
        data.destroy();
        wait(0);
    }
    function rail() { return findChild(page, "vinylSongSources"); }

    function test_noCreditsAreShownOnTheSongPage() {
        compare(rail(), null, "no Sources/credits button");
        compare(findChild(page, "vinylSourceAttributionSourcesAction"), null);
        compare(findChild(page, "vinylSourceAttributionLrclibAction"), null);
        compare(findChild(page, "vinylLyricsSourceCredit").visible, false, "no LRCLIB credit");
        compare(findChild(page, "vinylGeniusAttribution").visible, false, "no annotation contributor credit");
        data.notes = {0: [note("101", [{id: "1", name: "First"}], 20),
            note("102", [{id: "2", name: "Second"}], 30)]};
        compare(findChild(page, "vinylSongSources"), null);
        compare(findChild(page, "vinylGeniusAttribution").visible, false);
    }
    function test_underlinedLyricsOfferFullReadingWhenAutoCannotShowAnExcerpt() {
        data.timedLyrics = true;
        data.lyricsStatus = "line_synced";
        data.lyrics = [{text: "An original opening", time: 0}, {text: "An original ending", time: 2}];
        var ending = note("102", [{name: "Ending author"}], 1);
        ending.text = "The full annotation for the ending.";
        data.notes = {0: [note("101", [{name: "Opening author"}])], 1: [ending]};
        data.manualNoteLine = -1;
        data.currentLineIndex = 0;
        data.position = 0;
        data.activeNoteLine = -1;
        mouseClick(findChild(page, "vinylBarNotes"));
        verify(data.autoNotes);
        var column = findChild(page, "vinylNotesColumn");
        verify(column.visible && column.width > 0 && column.height > 0);
        compare(column.noteCount, 0, "Unqualified notes must not be presented as automatic excerpts");
        var open = findChild(page, "vinylAnnotationManualFallback");
        verify(open && open.visible && open.enabled, "An annotated cue must not leave the right pane blank");

        var line = findChild(page, "vinylLyricLine_1");
        verify(line.hasAnnotation);
        mouseClick(line);
        compare(data.position, 2);
        compare(data.manualNoteLine, -1, "A lyric seek must keep Auto following");
        verify(open.visible && open.enabled);
        compare(column.shownLineIndex, 1);
        waitForRendering(open);
        mouseClick(open);
        tryCompare(data, "manualNoteLine", 1);
        compare(column.shownLineIndex, 1);
        compare(column.noteCount, 1);
        var body = findChild(column, "vinylAnnotationBody_0");
        verify(body && body.visible);
        compare(body.text, ending.text);
        verify(!open.visible);
    }
    function test_desktopLayout_data() {
        return [
            { tag: "1280x720", width: 1280, height: 720, coverSize: 416,
                lyricsX: 290.08, notesX: 913.92 },
            { tag: "1688x1008", width: 1688, height: 1008, coverSize: 540,
                lyricsX: 440.608, notesX: 1171.392 }
        ];
    }
    function test_desktopLayout(size) {
        desktopWindow = desktopFactory.createObject(null,
            {width: size.width, height: size.height, songData: data});
        var desktop = desktopWindow;
        verify(desktop);
        desktop.requestActivate();
        wait(0);
        desktop.requestUpdate();
        waitForRendering(desktop.contentItem);
        var song = desktop.song;
        var cover = findChild(song, "vinylSongPoster");
        var metadata = findChild(song, "vinylSongMetadata");
        var lyrics = findChild(song, "vinylBarLyrics");
        var notes = findChild(song, "vinylBarNotes");
        var coverAt = cover.mapToItem(song, 0, 0);
        var coverBottom = coverAt.y + cover.height;
        var lyricsAt = lyrics.mapToItem(song, 0, 0);
        var notesAt = notes.mapToItem(song, 0, 0);
        var barTop = desktop.hud.mapToItem(song, 0, 0).y;
        compare(cover.width, size.coverSize);
        compare(cover.height, size.coverSize);
        compare(lyricsAt.y, 76);
        compare(notesAt.y, 76);
        verify(Math.abs(lyricsAt.x - size.lyricsX) < 0.5, "lyricsX " + lyricsAt.x);
        verify(Math.abs(notesAt.x - size.notesX) < 0.5);
        // The old look: song, then artist and album, all below the artwork.
        var names = ["vinylSongTitle", "vinylSongArtist", "vinylSongAlbum"];
        for (var i = 0; i < names.length; ++i) {
            var it = findChild(song, names[i]);
            verify(it.visible && it.width > 0, names[i] + " is shown");
            verify(it.mapToItem(song, 0, 0).y >= coverBottom, names[i] + " starts below the cover");
        }
        compare(findChild(song, "vinylSongMetadataBand"), null, "nothing is laid over the artwork");
        var metadataBottom = metadata.mapToItem(song, 0, metadata.height).y;
        verify(metadataBottom <= barTop, "Title block clears the player bar");
        var above = coverAt.y - song.titleBarHeight, below = song.stageBottom - metadataBottom;
        verify(Math.abs(above - below) <= 4, "Cover and title block are balanced: " + above + " vs " + below);
        compare(findChild(song, "vinylSongTrackActions"), null, "the 4-icon row is gone");
        compare(findChild(song, "vinylSongSources"), null);
        verify(!findChild(song, "vinylSongAddToCollections").visible);
        verify(findChild(desktop.hud, "vinylBarDownload").visible);
        verify(findChild(desktop.hud, "vinylBarLike").visible);

        var coverAction = findChild(cover, "vinylSongOpenAlbumFromCover");
        var artist = findChild(metadata, "vinylArtistLink_0");
        compare(coverAction.nextItemInFocusChain(true), artist);
        var album = findChild(metadata, "vinylSongAlbum");
        compare(artist.nextItemInFocusChain(true), album);
    }
}
