import QtQuick
import QtTest
import "../../qml" as House

Item {
    width: 1280
    height: 720
    House.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "James Bond"
        reducedMotion: true
    }
    SignalSpy { id: theatre; target: world; signalName: "watchRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: biblio; target: world; signalName: "bookRequested" }
    SignalSpy { id: video; target: world; signalName: "trailerRequested" }
    TestCase {
        name: "WizardingBond"
        when: windowShown

        function test_sectionsAndGroupedCatalogue() {
            verify(world.profile !== null)
            compare(world.profile.order, ["films", "soundtracks", "novels", "information"])
            compare(world.screenGroups.map(g => g.items.length), [7, 1, 7, 2, 4, 5])
            compare(world.albumGroups.map(g => g.items.length), [5, 1, 4, 2, 4, 5])
            compare(world.screenGroups.map(g => g.title), world.albumGroups.map(g => g.title))
            let lastY = -1
            for (const section of ["Films", "Soundtracks", "Novels", "Information"]) {
                const item = findChild(world, "wizarding" + section + "Section")
                verify(item.available)
                verify(item.y > lastY)
                lastY = item.y
            }
            compare(world.books.length, 14)
            compare(world.screenGroups[0].items[6].mark, "Unofficial")
            verify(!world.films.some(f => f.id === "tt0061452"))
            verify(!findChild(world, "wizardingFeaturedSection").available)
        }

        Component { id: artProbe; Image { asynchronous: false } }

        function test_localArt() {
            verify(world.profile !== null)
            const entries = world.books.concat(world.films, world.albums, ...world.shelves.map(g => g.items))
            for (const entry of entries) {
                verify(String(entry.cover).startsWith("file:") || String(entry.cover).startsWith("qrc:"), entry.title)
                const probe = createTemporaryObject(artProbe, world, {source: entry.cover})
                compare(probe.status, Image.Ready, entry.title)
                probe.destroy()
            }
        }

        function test_soundtrackTabsMatchFilmGroupsAndOpenExactAlbums() {
            const section = findChild(world, "wizardingSoundtracksSection")
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const rack = findChild(section, "wizardingSoundtrackRack")
            verify(!!rack)
            const groups = world.albumGroups
            for (let index = 0; index < groups.length; ++index) {
                const tab = findChild(section, "wizardingAlbumSeries_" + index)
                verify(!!tab)
                compare(tab.accessibleName, world.screenGroups[index].title)
                if (index % 2 === 0) {
                    mouseClick(tab)
                } else {
                    tab.forceActiveFocus()
                    keyClick(Qt.Key_Return)
                }
                tryCompare(world, "albumGroupIndex", index)
                const albums = groups[index].items
                compare(rack.entries.map(item => item.id), albums.map(item => item.id))
                const card = findChild(rack, "wizardingWork_" + albums[0].id)
                verify(!!card)
                audio.clear()
                card.triggered()
                compare(audio.count, 1)
                compare(audio.signalArguments[0][0].browseId, albums[0].id)
            }
            verify(!findChild(section, "wizardingAlbumSeries_" + groups.length))
        }

        function test_scrollInput() {
            const scroller = findChild(world, "wizardingScroll")
            scroller.contentY = 0
            world.forceActiveFocus()
            keyClick(Qt.Key_PageDown)
            tryVerify(() => scroller.contentY > 0)
            wait(450)
            const start = scroller.contentY
            mouseWheel(scroller, scroller.width - 30, 250, 0, -120)
            tryVerify(() => scroller.contentY > start)
        }

        function test_exactNativeRoutePayloads() {
            verify(world.profile !== null)
            for (const film of world.films) {
                theatre.clear()
                world.activate(film)
                compare(theatre.count, 1)
                compare(theatre.signalArguments[0][0].canonicalSourceId, film.id)
                compare(theatre.signalArguments[0][0].type, "movie")
            }
            for (const album of world.albums) {
                audio.clear()
                world.activate(album)
                compare(audio.count, 1)
                compare(audio.signalArguments[0][0].browseId, album.id)
            }
            const books = world.books.concat(...world.shelves.filter(g => g.key === "studio-books").map(g => g.items))
            for (const book of books) {
                biblio.clear()
                world.activate(book)
                compare(biblio.count, 1)
                compare(biblio.signalArguments[0][0].id, book.id)
            }

        }
    }
}
