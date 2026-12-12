import QtQuick
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: suite
    name: "VinylSpinPortrait"

    // Use the bundled Android UI face as the offscreen fallback if Segoe UI is unavailable.
    FontLoader { id: uiFont; source: "../../assets/fonts/selawik/Selawik-Bold.ttf" }

    Component {
        id: fixture
        Window {
            id: phone
            width: 360; height: 800; visible: true
            property bool narrowPortrait: true
            property alias spin: spin
            Vinyl.VinylSpin {
                id: spin
                x: 14; width: phone.width - 2 * x
                height: implicitHeight
                songs: [
                    {title: "A Song With a Full Title That Wraps", artist: "First Artist", albumTitle: "Album"},
                    {title: "Second Song", artist: "Second Artist"}
                ]
                albums: [
                    {title: "The First Album With a Longer Name", artist: "First Artist"},
                    {title: "The Second Album", artist: "Second Artist"},
                    {title: "The Third Album", artist: "First Artist"}
                ]
            }
        }
    }

    function test_songsUseFullWidthAndAlbumsKeepSquareArt() {
        tryCompare(uiFont, "status", FontLoader.Ready)
        const phone = createTemporaryObject(fixture, suite)
        verify(phone)
        const spin = phone.spin
        tryCompare(spin, "columns", 1)
        const first = findChild(spin, "vinylSpinSong_0")
        const second = findChild(spin, "vinylSpinSong_1")
        verify(first && second)
        const title = findChild(first, first.objectName + "_captionTitle")
        const artist = findChild(first, first.objectName + "_captionDetail")
        const cover = findChild(first, first.objectName + "_cover")
        compare(cover.width, 56)
        compare(cover.height, 56)
        const titleLeft = title.mapToItem(first, 0, 0).x
        compare(titleLeft, cover.x + cover.width + 10)
        compare(titleLeft + title.width, first.width - cover.x)
        compare(title.text, spin.songs[0].title)
        tryCompare(title, "lineCount", 2)
        verify(!title.truncated, `title ${title.width}/${title.implicitWidth}, grid row ${first.width}, height ${title.height}/${title.contentHeight}`)
        compare(artist.text, "First Artist")
        compare(first.parent.x, second.parent.x)
        verify(second.parent.y >= first.parent.y + first.height)
        verify(artist.y >= title.y + title.height)
        let played = null
        spin.activateRequested.connect((song, index) => { played = [song, index] })
        mouseClick(second)
        compare(played, [spin.songs[1], 1])

        spin.view = "albums"
        tryCompare(spin, "columns", 2)
        const album = findChild(spin, "vinylSpinTile_0")
        const next = findChild(spin, "vinylSpinTile_1")
        const third = findChild(spin, "vinylSpinTile_2")
        verify(album && next && third)
        const art = findChild(album, album.objectName + "_cover")
        const caption = findChild(album, album.objectName + "_captionTitle")
        const byline = findChild(album, album.objectName + "_captionDetail")
        compare(art.width, album.width)
        compare(art.height, art.width)
        compare(caption.maximumLineCount, 2)
        verify(caption.mapToItem(album, 0, 0).y >= art.height)
        compare(byline.text, "First Artist")
        compare(album.parent.y, next.parent.y)
        tryVerify(() => third.parent.y >= album.parent.y + album.height)
        let opened = null
        spin.openRequested.connect((item, index) => { opened = [item, index] })
        mouseClick(next)
        compare(opened, [spin.albums[1], 1])

        phone.narrowPortrait = false
        phone.width = 860
        tryCompare(spin, "columns", 3)
        compare(art.width, 60)
        compare(caption.maximumLineCount, 1)
    }
}
