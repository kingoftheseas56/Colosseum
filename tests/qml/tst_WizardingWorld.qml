import QtQuick
import QtTest
import "../../qml" as Colosseum

Item {
    width: 1150
    height: 790

    Colosseum.WizardingWorldPage {
        id: world
        anchors.fill: parent
        reducedMotion: true
    }

    SignalSpy { id: books; target: world; signalName: "bookRequested" }
    SignalSpy { id: films; target: world; signalName: "watchRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }

    TestCase {
        name: "WizardingWorld"
        when: windowShown

        function test_catalogueCoverageAndOrdering() {
            compare(world.books.length, 43)
            compare(world.novels.length, 7)
            compare(world.films.length + world.screens.length, 19)
            compare(world.recordings.length, 33)
            compare(world.albums.length, 11)
            compare(world.music.length, 12)
            const sectionNames = ["Novels", "Films", "Audiobooks", "Soundtracks", "Beyond"]
            const sections = sectionNames.map(name => findChild(world, "wizarding" + name + "Section"))
            for (let i = 1; i < sections.length; ++i)
                verify(sections[i - 1].y < sections[i].y)
            const works = world.books.concat(world.films, world.screens, world.recordings, world.albums, world.music)
            compare(new Set(works.map(work => work.id)).size, works.length)
            verify(works.every(work => String(work.cover).startsWith("file:")))
        }

        function test_literaryProfiles_data() {
            return [
                { tag: "Dexter", universe: "Dexter", wallSize: 12, order: "films" },
                { tag: "Slow Horses", universe: "Slow Horses", wallSize: 6, order: "films" },
                { tag: "Percy Jackson", universe: "Percy Jackson", wallSize: 5, order: "novels" },
                { tag: "Dune", universe: "Dune", wallSize: 7, order: "novels" },
                { tag: "Middle-earth", universe: "Lord of the Rings", wallSize: 13, order: "novels" }
            ]
        }

        function test_literaryProfiles(data) {
            world.universeName = data.universe
            try {
                compare(world.profile.order[0], data.order)
                compare(world.films.length, data.wallSize)
                verify(world.films.every(entry => entry.cover))
                verify(world.narrated.length > 0)
                verify(world.books.every(entry => /^\d+$/.test(entry.id)))

                const details = world.films.find(entry => entry.requestedSeason === 2) || world.films[0]
                films.clear()
                world.activate(details)
                compare(films.signalArguments[0][0].id, details.seriesId)
                compare(films.signalArguments[0][0].requestedSeason, details.requestedSeason)
                if (details.requestedSeason)
                    compare(films.signalArguments[0][0].type, "series")

                audio.clear()
                world.activate(world.narrated[0])
                verify(audio.signalArguments[0][0].workId)
                verify(audio.signalArguments[0][0].recordingId)
                verify(String(audio.signalArguments[0][0].cover).startsWith("file:"))

                if (data.universe === "Dexter") {
                    const original = world.profile.screenGroups[0].items
                    compare(original[1].seriesId, "tt1595870")
                    compare(new Set(original.map(entry => entry.cover)).size, 9)
                    compare(world.profile.screenGroups[1].items[2].requestedSeason, 2)
                    const artwork = findChild(world, "wizardingFilm_tt0773262:1_art")
                    verify(artwork !== null)
                    tryCompare(artwork, "status", Image.Ready)
                    comic.clear()
                    world.activate(world.shelves.find(shelf => shelf.key === "comics").items[0])
                    compare(comic.signalArguments[0][0].gcdId, 75235)
                    compare(comic.signalArguments[0][0].issueIds[0].id, "1124955")
                }
                if (data.universe === "Slow Horses") {
                    compare(world.shelves.find(shelf => shelf.key === "oxford-audio").items.length, 8)
                    compare(world.shelves.find(shelf => shelf.key === "oxford-books").items.length, 5)
                    compare(world.shelves.find(shelf => shelf.key === "oxford-tv").items[0].seriesId, "tt32132630")
                    const earlier = world.narrated.find(entry => entry.workId === "slow-horses")
                    compare(earlier.recordingId, "gerard-doyle-2017")
                    world.stepNarrator(1)
                    const later = world.narrated.find(entry => entry.workId === "slow-horses")
                    compare(later.recordingId, "gerard-doyle-2026")
                    verify(world.narrated.length > 1)
                }
            } finally {
                world.universeName = "Harry Potter"
            }
        }

        function test_galleryEscapeAfterArrowNavigation() {
            world.showGallery(0)
            compare(world.picture, 0)
            keyClick(Qt.Key_Right)
            compare(world.picture, 1)
            keyClick(Qt.Key_Escape)
            compare(world.picture, -1)
        }

        function test_retractIndexFitsAllEightFilmFrames() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const toggle = findChild(sidebar, "wizardingIndexCollapse")
            verify(toggle.visible)
            compare(toggle.x + toggle.width / 2, sidebar.width)
            verify(!findChild(world, "wizardingIndexToggle").visible)
            const stage = findChild(world, "wizardingCinemaStage")
            world.revealSection(findChild(world, "wizardingFilmsSection"))
            const harryPotter = findChild(world, "wizardingFilmSeries_0")
            mouseClick(harryPotter, harryPotter.width / 2, harryPotter.height / 2)
            const last = findChild(stage, "wizardingFilm_tt1201607")
            verify(last !== null)
            verify(last.mapToItem(stage, last.width, last.height).x > stage.width)
            mouseClick(toggle, toggle.width / 2, toggle.height / 2)
            tryVerify(() => last.mapToItem(stage, last.width, last.height).x <= stage.width)
            stage.forceActiveFocus()
            keyClick(Qt.Key_Right)
            films.clear()
            keyClick(Qt.Key_Return)
            compare(films.signalArguments[0][0].canonicalSourceId, "tt0295297")
            keyClick(Qt.Key_Left)
            mouseClick(toggle, toggle.width / 2, toggle.height / 2)
            tryVerify(() => last.mapToItem(stage, last.width, last.height).x > stage.width)
        }

        function test_coreAndSupplementalExactRequests() {
            books.clear()
            films.clear()
            audio.clear()

            let shelf = findChild(world, "wizardingNovelsSection")
            world.revealSection(shelf)
            const novel = findChild(world, "wizardingWork_1037193578")
            verify(novel !== null)
            tryCompare(findChild(novel, "wizardingWork_1037193578_art"), "status", Image.Ready)
            mouseClick(novel, novel.width / 2, novel.height / 2)
            compare(books.signalArguments[0][0].id, "1037193578")

            shelf = findChild(world, "wizardingFilmsSection")
            world.revealSection(shelf)
            const beasts = findChild(shelf, "wizardingFilmSeries_1")
            verify(beasts !== null)
            mouseClick(beasts, beasts.width / 2, beasts.height / 2)
            const film = findChild(shelf, "wizardingFilm_tt3183660")
            verify(film !== null)
            mouseClick(film, film.width / 2, film.height / 2)
            compare(films.signalArguments[0][0].id, "tt3183660")

            shelf = findChild(world, "wizardingAudiobooksSection")
            world.revealSection(shelf)
            const arrow = findChild(shelf, "wizardingNextNarrator")
            verify(arrow !== null)
            mouseClick(arrow, arrow.width / 2, arrow.height / 2)
            compare(world.narration.suffix, "stephen-fry-2015")
            compare(world.narrated.length, 7)
            const recording = findChild(shelf, "wizardingWork_audiosilo:harry-potter-and-the-philosophers-stone:stephen-fry-2015")
            verify(recording !== null)
            mouseClick(recording, recording.width / 2, recording.height / 2)
            compare(audio.signalArguments[0][0].workId, "harry-potter-and-the-philosophers-stone")
            compare(audio.signalArguments[0][0].recordingId, "stephen-fry-2015")

            const vault = findChild(world, "wizardingRow_filmVault")
            world.revealSection(vault)
            const scroll = findChild(world, "wizardingScroll")
            const before = scroll.contentY
            verify(vault.seeAllPin !== null)
            vault.seeAllRequested(vault.seeAllPin)
            const seeAll = findChild(world, "wizardingSeeAll")
            compare(seeAll.items.length, 12)
            seeAll.itemRequested(seeAll.items[0])
            compare(books.signalArguments[1][0].id, "1596867447")
            verify(world.requestEscape())
            compare(scroll.contentY, before)

            const extras = findChild(world, "wizardingRow_screens")
            extras.currentIndex = extras.items.findIndex(item => item.id === "tt1781796")
            extras.activateFocused()
            compare(films.signalArguments[1][0].id, "tt1781796")
            compare(films.signalArguments[1][0].type, "movie")

            const records = findChild(world, "wizardingSoundtracksSection")
            const album = findChild(records, "wizardingWork_MPREb_IiJAQ82NVju")
            verify(album !== null)
            world.revealSection(album)
            mouseClick(album, album.width / 2, album.height / 2)
            compare(audio.signalArguments[1][0].browseId, "MPREb_IiJAQ82NVju")
        }
    }
}
