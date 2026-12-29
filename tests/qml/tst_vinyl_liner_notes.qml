import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "VinylLinerNotes"
    when: windowShown
    visible: true
    width: 390
    height: 600

    QtObject {
        id: transport
        property int serial: 0
        property int cancellations: 0
        signal completed(string lane, int requestId, var data, string error)
        function requestPayload(lane, operation, kind, payload) {
            return lane === "liner-song" && operation === "linerNotes"
                && kind === "song" && payload.title ? ++serial : -1;
        }
        function cancel(lane) { ++cancellations; }
    }
    Vinyl.VinylLinerNotes {
        id: notes
        width: parent.width
        query: null
        kind: "song"
        provider: transport
    }
    function test_cancelAndRejectLateCredits() {
        const reply = {groups: {producer: ["Artist"], instrument: ["Player (bass)"]}};
        notes.query = {title: "First"};
        tryCompare(notes, "ticket", 1);
        notes.query = {title: "Second"};
        compare(transport.cancellations, 1);
        tryCompare(notes, "ticket", 2);
        transport.completed("liner-song", 1, reply, "");
        transport.completed("liner-album", 2, reply, "");
        verify(!notes.populated);
        transport.completed("liner-song", 2, reply, "");
        verify(notes.populated);
        compare(notes.creditLine("instrument"), "Player (bass)");
        notes.query = {title: "Third"};
        verify(!notes.populated);
        tryCompare(notes, "ticket", 3);
        transport.completed("liner-song", 3, reply, "unavailable");
        compare(notes.height, 0);
        notes.query = {title: "Hidden"};
        notes.visible = false;
        wait(800);
        compare(transport.serial, 3);
    }
    function test_storiesWithoutNetwork() {
        notes.visible = true;
        notes.active = false;
        notes.query = {title: "Kill You", artist: "Eminem"};
        verify(notes.populated);
        compare(notes.editorial.source, "Rolling Stone");
        verify(findChild(notes, "vinylStory").text.includes("jazz loop"));
        notes.query = {title: "Kill You (Live)", artist: "Eminem"};
        verify(!notes.populated);
        notes.query = {title: "Kill You", artist: "Other"};
        verify(!notes.populated);
        notes.result = {article: {text: "A sourced fact.", revision: 1234}};
        compare(notes.editorial.url, "https://en.wikipedia.org/w/index.php?oldid=1234");
        compare(findChild(notes, "vinylStory").text, "A sourced fact.");
        notes.result = {article: {text: "Invalid", revision: "../other"}};
        verify(!notes.populated);
        notes.result = {article: {text: "A sample.", revision: 25, title: "A Song", wiki: "Daft Wiki", fandom: "daftpunk"}};
        compare(notes.editorial.url, "https://daftpunk.fandom.com/wiki/A_Song?oldid=25");
        compare(notes.editorial.source, "Daft Wiki on Fandom");
        compare(notes.editorial.license.url, "https://www.fandom.com/licensing");
        notes.result = {article: {text: "Invalid", revision: 25, title: "Song", wiki: "Wiki", fandom: "other.org/"}};
        verify(!notes.populated);
        notes.kind = "album";
        notes.query = {title: "In Rainbows", artist: "Radiohead"};
        compare(notes.editorial.source, "TIME");
        notes.kind = "artist";
        notes.query = {artist: "Radiohead", mbid: "unrelated"};
        verify(!notes.populated);
        notes.query = {artist: "Radiohead", mbid: "a74b1b7f-71a5-4011-9441-d0b5e4122711"};
        compare(notes.editorial.source, "Radio X");
        notes.query = null;
        notes.kind = "song";
        notes.result = {story: {type: "sample", sampler: "B", original: "A"}};
        verify(notes.populated);
        notes.result = {};
    }
}
