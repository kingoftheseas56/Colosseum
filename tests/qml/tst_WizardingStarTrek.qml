import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/Universes.js" as Roster

Item {
    width: 1366
    height: 900
    House.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Star Trek"
        reducedMotion: true
    }
    SignalSpy { id: screen; target: world; signalName: "watchRequested" }
    SignalSpy { id: books; target: world; signalName: "bookRequested" }
    SignalSpy { id: comics; target: world; signalName: "comicsArchiveRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: trailers; target: world; signalName: "trailerRequested" }
    TestCase {
        name: "WizardingStarTrek"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const scroll = findChild(world, "wizardingScroll")
            tryVerify(() => Math.abs(scroll.contentY - Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                section.mapToItem(scroll.contentItem, 0, 0).y - world.sectionOffset))) < 2)
        }
        function cleanup() {
            world.closeOverlay()
            screen.clear(); books.clear(); comics.clear(); audio.clear(); trailers.clear()
        }
        function test_nativeRosterAndPinnedScreenIdentities() {
            compare(Roster.worldRoster().find(w => w.name === "Star Trek").page, "wizarding")
            compare(world.screenGroups.map(g => g.items.length), [6, 4, 3, 1])
            compare(world.episodeGroups.map(g => g.title), [
                "The Original Series", "The Next Generation", "Deep Space Nine", "Voyager", "Strange New Worlds"
            ])
            const reel = world.seriesReels.reduce((all, g) => all.concat(g.items), [])
            const screens = world.films.concat(world.episodes, world.seriesSlides, reel)
            compare(new Set(screens.map(x => x.seriesId || x.id)).size, 44)
            compare(world.episodeGroups.map(g => g.items.length), [3, 7, 7, 7, 4])
            visitSection("Television")
            const series = findChild(world, "wizardingTelevisionSection")
            const tab = findChild(series, "wizardingFilmSeries_1")
            verify(!!tab)
            compare(tab.accessibleName, "The Next Generation")
            visitSection("Films")
            const films = findChild(world, "wizardingFilmsSection")
            compare(findChild(films, "wizardingFilmSeries_0").accessibleName, "The Original Crew")
            tab.triggered()
            const tng = world.episodeGroups[1].items[6]
            world.activate(tng)
            compare(screen.signalArguments[0][0].id, "tt0092455")
            compare(screen.signalArguments[0][0].requestedSeason, 7)
            visitSection("SeriesCarousel")
            const carousel = findChild(world, "wizardingSeriesCarousel")
            verify(!!carousel)
            carousel.primaryClicked(0)
            compare(screen.signalArguments[1][0].id, world.seriesSlides[0].id)
            visitSection("SeriesReels")
            const reelWidget = findChild(world, "wizardingSeriesReel_" + world.seriesReels[0].key)
            verify(!!reelWidget)
            reelWidget.frameRequested(reelWidget.stills[0])
            compare(screen.signalArguments[2][0].id, reelWidget.stills[0].id)
        }
        function test_carouselSearchKeepsItsOwnSection() {
            visitSection("SeriesCarousel")
            const button = findChild(world, "wizardingSeriesCarouselSearch")
            verify(!!button)
            button.activate(Qt.ShortcutFocusReason)
            const shelf = findChild(world, "wizardingSeeAll")
            verify(!!shelf)
            tryCompare(findChild(shelf, "universeSeeAllSearch"), "activeFocus", true)
            compare(shelf.pin.title, "Television Series")
            compare(shelf.items.map(item => item.id), world.seriesSlides.map(item => item.id))
            verify(!shelf.items.some(item => item.id === world.episodes[0].id))
            verify(world.requestEscape())
            tryCompare(button, "activeFocus", true)
        }
        function test_oneLibraryAndExactAppleBooks() {
            visitSection("Novels")
            const library = findChild(world, "universeLibrary")
            verify(!!library)
            compare(library.compartmentCount, world.bookGroups.length)
            compare(world.books.length, 89)
            compare(library.bookCount, 89)
            const book = world.books.find(item => item.id === "1168652167")
            verify(!!book)
            const hit = findChild(library, "wizardingWork_" + book.id)
            verify(!!hit)
            library.activate(hit.index)
            compare(books.signalArguments[0][0].id, "1168652167")
        }
        function test_groupFanOpensSeeAllThenExactGcd() {
            const rail = findChild(world, "wizardingIndexSidebar")
            findChild(rail, "wizardingIndexRow_comicsAction").triggered()
            compare(world.comicWorks.length, 68)
            const group = world.comicFanGroups[0]
            visitSection("Comics")
            const fan = findChild(world, "wizardingComicGroup_" + group.key)
            verify(!!fan)
            mouseClick(fan, fan.width / 2, fan.height / 2)
            compare(world.openShelf.key, group.key)
            compare(comics.count, 0)
            const work = group.items[0]
            findChild(world, "wizardingSeeAll").itemRequested(work)
            compare(comics.signalArguments[0][0].id, "gcd:" + work.gcdId)
            verify(comics.signalArguments[0][0].nativeCatalogueOnly)
        }
        function test_exactAudioAndEndCredits() {
            compare(world.recordings.length, 70)
            compare(world.narration.name, "Robert Petkoff")
            compare(world.albums.length, 46)
            compare(world.scoreShelves.length, 0)
            compare(world.carouselLabel, "Television Series")
            verify(world.soundtrackGroups.every(g => g.items.every(a => a.browseId && !a.videoId)))
            world.activate(world.recordings[0])
            compare(audio.signalArguments[0][0].recordingId, world.recordings[0].recordingId)
            world.activate(world.albums[0])
            compare(audio.signalArguments[1][0].browseId, world.albums[0].browseId)
            visitSection("Information")
            const credits = findChild(world, "universeFilmCredits")
            verify(!!credits)
            compare(credits.catalogues.length, 5)
            verify(credits.catalogues.every(c => !!c.mark))
            compare(world.informationLabel, "End Credits")
            const featured = findChild(world, "wizardingFeaturedSection")
            const information = findChild(world, "wizardingInformationSection")
            verify(featured.y < information.y)
            findChild(featured, "wizardingLatestTeaser").triggered()
            compare(trailers.signalArguments[0][0].videoId, "85nfSzEho68")
            const index = findChild(world, "wizardingIndexSidebar")
            findChild(index, "wizardingIndexRow_informationAction").triggered()
            tryCompare(index, "automationCurrentRow", "End Credits")
        }
    }
}
