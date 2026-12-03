import QtQuick
import QtTest
import "../../qml" as House

Item {
    width: 1280
    height: 720
    House.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Studio Ghibli"
        reducedMotion: true
    }
    SignalSpy { id: theatre; target: world; signalName: "watchRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: biblio; target: world; signalName: "bookRequested" }
    SignalSpy { id: video; target: world; signalName: "trailerRequested" }
    Component { id: spyComponent; SignalSpy { target: world; signalName: "seriesEntryRequested" } }
    TestCase {
        name: "WizardingGhibli"
        when: windowShown

        function visitSection(section) {
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const scroll = findChild(world, "wizardingScroll")
            tryVerify(() => Math.abs(scroll.contentY - Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                section.mapToItem(scroll.contentItem, 0, 0).y - world.sectionOffset))) < 2)
        }

        function test_sectionsAndGroupedCatalogue() {
            verify(world.profile !== null)
            compare(world.profile.order, ["films", "soundtracks", "beyond", "featured", "information"])
            compare(world.screenGroups.map(g => g.items.length), [11, 5, 8])
            compare(world.albumGroups.map(g => g.items.length), [11, 3, 7])
            compare(world.screenGroups.map(g => g.title), world.albumGroups.map(g => g.title))
            let lastY = -1
            for (const section of ["Films", "Soundtracks", "Beyond", "Featured", "Information"]) {
                const item = findChild(world, "wizarding" + section + "Section")
                verify(item.available)
                verify(item.y > lastY)
                lastY = item.y
            }
            compare(world.films[0].id, "tt0087544")
            verify(!world.films.some(f => f.id === "tt3666024"))
            compare(world.shelves.map(g => g.items.length), [1,4])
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
            visitSection(section)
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
            world.takeKeyboardFocus()
            keyClick(Qt.Key_PageDown)
            tryVerify(() => scroller.contentY > 0)
            wait(450)
            const start = scroller.contentY
            mouseWheel(scroller, scroller.width - 30, 250, 0, -120)
            tryVerify(() => scroller.contentY > start)
        }

        function test_nausicaaFlowOpensExactVolumes() {
            const mangaSection = findChild(world, "wizardingMangaSection")
            visitSection(mangaSection)
            const flow = findChild(mangaSection, "wizardingMangaFlow_studio-manga")
            verify(flow && flow.visible)
            verify(!findChild(mangaSection, "wizardingRow_studio-manga"))
            compare(flow.volumes.map(volume => volume.number), [1, 2, 3, 4, 5, 6, 7])
            verify(flow.forceGlassTable && !flow.volumeWheel)

            const manga = createTemporaryObject(spyComponent, world)
            verify(manga.valid)
            // Clicking an off-centre volume goes to that volume in the same series.
            const second = findChild(flow, "tankobanVolumeCard_2")
            verify(second && second.visible)
            mouseClick(second, second.width / 2, second.height / 2)
            compare(manga.count, 1)
            compare(manga.signalArguments[0][0].requestedVolumeNumber, 2)
            manga.clear()

            flow.forceActiveFocus()
            keyClick(Qt.Key_Home)
            for (let number = 1; number <= 7; ++number) {
                keyClick(Qt.Key_Return)
                compare(manga.count, number)
                const route = manga.signalArguments[number - 1][0]
                compare(route.malId, "651")
                compare(route.provider, "anilist")
                compare(route.requestedVolumeNumber, number)
                if (number < 7) keyClick(Qt.Key_Right)
            }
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
            const manga = createTemporaryObject(spyComponent, world)
            verify(manga.valid)
            world.activate(world.shelves[0].items[0])
            compare(manga.count, 1)
            compare(manga.signalArguments[0][0].seriesId, "651")
            compare(manga.signalArguments[0][0].provider, "anilist")
            visitSection(findChild(world, "wizardingFeaturedSection"))
            findChild(world, "wizardingLatestTeaser").triggered()
            compare(video.count, 1)
            compare(video.signalArguments[0][0].videoId, "t5khm-VjEu4")
        }
    }
}
