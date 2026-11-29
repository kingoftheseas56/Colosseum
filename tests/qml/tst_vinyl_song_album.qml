import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

// The album under a playing song: the real album when the row was filed under a
// single, hidden when there is none, and a click that opens that album.
TestCase {
    id: test
    name: "VinylSongAlbum"
    when: windowShown
    visible: true
    width: 1280
    height: 620
    property var data
    property var page

    Component {
        id: dataFactory
        QtObject {
            property var playingTrack: ({title: "Till I Collapse (feat. Nate Dogg)", artists: ["Eminem"]})
            property var playingEdition: ({id: "song", title: "Till I Collapse (feat. Nate Dogg)", artist: "Eminem", cover: "", origin: "youtube-music"})
            property var playingAlbum: ({name: "The Eminem Show", browseId: "MPREb_6hyn9PhqicQ", external: true})
            property bool personalEnabled: false
            property var playingCredits: []
            property bool lyricsShown: false
            property bool autoNotes: false
            property bool videoShown: false
            property bool hasLyrics: false
            property bool hasNotes: false
            property bool timedLyrics: false
            property var lyrics: []
            property string lyricsStatus: "unavailable"
            property string lyricsSource: "lrclib"
            property string lyricsError: ""
            property string lyricsDocumentId: ""
            property string readingContextKey: "song:one"
            property bool lyricsFollowing: true
            property real lyricsScrollY: 0
            property real notesScrollY: 0
            property int currentLineIndex: -1
            property int manualNoteLine: -1
            property int activeNoteLine: -1
            property real position: NaN
            property var notes: ({})
            property string annotationsStatus: "ready"
            property int annotationCount: 0
            property string geniusSongId: ""
            function noteWindow(index) { return 120000; }
            function artwork(value) { return ""; }
        }
    }
    Component { id: pageFactory; Vinyl.VinylSongPage {} }
    SignalSpy { id: albumSpy; signalName: "albumRequested" }

    function init() {
        data = dataFactory.createObject(test);
        page = pageFactory.createObject(test, {pageData: data, width: test.width, height: test.height,
            artistNavigationEnabled: true});
        verify(page !== null);
        albumSpy.target = page;
        albumSpy.clear();
        wait(0);
    }
    function cleanup() {
        page.destroy();
        data.destroy();
        wait(0);
    }
    function albumText() {
        var action = findChild(page, "vinylSongAlbum");
        var found = "";
        (function walk(o) {
            (o.children || []).forEach(function (c) {
                if (c.text !== undefined && c.text !== "" && !found) found = c.text;
                walk(c);
            });
        })(action);
        return found;
    }

    function test_theRealAlbumReplacesTheSongTitle() {
        var action = findChild(page, "vinylSongAlbum");
        verify(action.visible && action.enabled);
        compare(albumText(), "The Eminem Show");
        verify(albumText() !== data.playingTrack.title);
        mouseClick(action);
        compare(albumSpy.count, 1);
        compare(page.albumRef.browseId, "MPREb_6hyn9PhqicQ");
    }
    function test_noAlbumHidesTheLabelInsteadOfRepeatingTheTitle() {
        data.playingAlbum = {name: "", browseId: "", external: true};
        var action = findChild(page, "vinylSongAlbum");
        verify(!action.visible, "no album, no label");
    }
    function test_anAlbumWithoutAPageIsShownButNotClickable() {
        data.playingAlbum = {name: "The Eminem Show", browseId: "", external: true};
        var action = findChild(page, "vinylSongAlbum");
        verify(action.visible);
        verify(!action.enabled);
    }
    function test_dataWithoutAlbumInfoKeepsTheEditionTitle() {
        data.playingAlbum = undefined;
        data.playingEdition = {id: "a", title: "Original album", artist: "Eminem", cover: "", origin: "stream"};
        compare(albumText(), "Original album");
        compare(page.albumRef.external, false);
    }
}
