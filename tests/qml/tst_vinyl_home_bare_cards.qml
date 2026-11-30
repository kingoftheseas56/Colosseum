import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylHomeBareCards"
    visible: true
    width: 1280; height: 720
    when: windowShown
    House.Theme { id: theme }
    Rectangle { anchors.fill: parent; color: "#17151a" }
    QtObject {
        id: worldStub
        property var session: null
        property var activated: null
        function artwork(cover) { return cover || ""; }
        function activate(item) { activated = item; }
    }
    Component { id: shelfFactory; Vinyl.VinylShelf {} }
    Component { id: crateFactory; Vinyl.VinylCrate {} }
    Component { id: cardFactory; Vinyl.VinylItemCard { width: 196; height: implicitHeight; worldData: worldStub } }
    function items(kind, count) {
        return Array.from({length: count}, (_, i) => ({
            id: kind + "-" + i, kind: kind,
            title: kind === "artists" ? "Burna Boy " + i : "Fixture album " + i,
            artist: "Fixture artist", cover: Qt.resolvedUrl("../../qml/vinyl/assets/record-ring.svg")
        }));
    }
    function makeShelf(kind, key, isHome) {
        const shelf = createTemporaryObject(shelfFactory, test, {
            x: 72, y: 30, width: 1136, home: isHome, worldData: worldStub,
            row: {key: key, title: "Fixture shelf", kind: kind, items: items(kind, 8)},
            // These match the production callers' legacy override pattern.
            cardSize: 124, squareSpacing: 22
        });
        verify(shelf);
        shelf.height = Qt.binding(() => shelf.implicitHeight);
        verify(waitForRendering(shelf));
        return shelf;
    }
    function card(shelf, key, index) {
        const item = findChild(shelf, "vinylCard_" + key + "_" + index);
        verify(item !== null);
        return item;
    }
    function caption(card, suffix) { return findChild(card, card.objectName + "_" + suffix); }
    function test_sixAcrossWithQuietType() {
        const shelf = makeShelf("albums", "albums-for-you", true);
        const first = card(shelf, "albums-for-you", 0);
        const last = card(shelf, "albums-for-you", 5);
        verify(first.homeSquare);
        compare(first.width, 167);
        compare(last.x - first.x, 5 * (first.width + 25));
        verify(last.mapToItem(shelf, last.width, 0).x <= shelf.width);
        compare(findChild(shelf, "vinylCard_albums-for-you_6"), null);
        const title = caption(first, "captionTitle");
        const meta = caption(first, "captionDetail");
        compare(title.font.pixelSize, 13);
        compare(title.font.weight, Font.DemiBold);
        compare(title.font.family, theme.ui);
        compare(title.maximumLineCount, 2);
        compare(meta.font.pixelSize, 11);
        compare(meta.color, theme.inkDim);
        compare(caption(first, "cover").artRadius, 12);
        shelf.width = 1500;
        tryCompare(first, "width", 196);
    }
    function test_homeArtistHasNoHintWhenEngaged() {
        // No radio action: the original Loader would create its opening arrow.
        const shelf = makeShelf("artists", "taste-artists", true);
        const artist = card(shelf, "taste-artists", 0);
        verify(!artist.hasPlayControl);
        compare(caption(artist, "cover").artRadius, artist.width / 2);
        compare(caption(artist, "captionTitle").horizontalAlignment, Text.AlignHCenter);
        mouseMove(artist, 20, 45);
        tryCompare(artist, "hovered", true);
        verify(artist.engaged);
        const hint = findChild(artist, "vinylTileHint");
        verify(hint);
        compare(hint.active, false, "Home artist must not instantiate the opening arrow");
        compare(hint.item, null);
        mouseMove(test, 1, 1);
        artist.forceActiveFocus(Qt.TabFocusReason);
        tryCompare(artist, "keyboardFocused", true);
        compare(hint.active, false, "Keyboard engagement must not bring the arrow back");
        const ring = caption(artist, "artRing");
        verify(ring);
        compare(ring.border.color, theme.gold);
    }
    function test_discoverStyleAndNonHomeShelfUnchanged() {
        // VinylDiscoverPage's delegate leaves bareHomeCard at its default.
        const discover = createTemporaryObject(cardFactory, test, {
            x: 72, y: 30, objectName: "discoverFixture", item: items("artists", 1)[0]
        });
        verify(discover);
        verify(!discover.homeSquare);
        compare(caption(discover, "captionTitle").font.pixelSize, 17);
        compare(caption(discover, "captionTitle").font.family, theme.display);
        compare(caption(discover, "captionDetail").font.pixelSize, 12);
        compare(discover.height, 251);
        discover.forceActiveFocus(Qt.TabFocusReason);
        const hint = findChild(discover, "vinylTileHint");
        tryCompare(hint, "active", true);
        verify(hint.item);
        const shelf = makeShelf("albums", "explore-fixture", false);
        compare(card(shelf, "explore-fixture", 0).width, 124);
        compare(card(shelf, "explore-fixture", 1).x - card(shelf, "explore-fixture", 0).x, 146);
        verify(card(shelf, "explore-fixture", 7));
    }
    function test_listeningFacesUnchanged() {
        const shelf = makeShelf("mixes", "mixes-radio", true);
        const first = card(shelf, "mixes-radio", 0);
        verify(!first.homeSquare);
        compare(first.width, 124);
        compare(caption(first, "captionTitle").font.pixelSize, 17);
        compare(caption(first, "cover").artRadius, 10);
    }
    function test_crateBareSixAndCenteredArtist() {
        const crate = createTemporaryObject(crateFactory, test, {
            x: 72, y: 30, width: 1136, compact: true, tileSizingWidth: 1172,
            items: items("artists", 8), worldData: worldStub
        });
        verify(crate);
        crate.height = Qt.binding(() => crate.implicitHeight);
        verify(waitForRendering(crate));
        compare(crate.columns, 6);
        compare(crate.pageCount, 2);
        const first = findChild(crate, "vinylCrateTile_0");
        const last = findChild(crate, "vinylCrateTile_5");
        verify(first && last);
        compare(first.width, 168);
        compare(last.x - first.x, 5 * (first.width + 25));
        verify(last.x + last.width <= crate.width);
        compare(findChild(first, first.objectName + "_frost"), null);
        const artist = findChild(first, first.objectName + "_card");
        compare(caption(artist, "captionTitle").font.pixelSize, 13);
        compare(caption(artist, "captionTitle").horizontalAlignment, Text.AlignHCenter);
        compare(caption(artist, "cover").artRadius, artist.width / 2);
        const radio = caption(artist, "artistRadio");
        verify(radio);
        mouseMove(artist, 20, 45);
        tryCompare(radio, "revealed", true);
        compare(findChild(artist, "vinylTileHint").item, null);
    }
}
