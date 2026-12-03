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
        universeName: "Star Wars"
        reducedMotion: true
    }
    SignalSpy { id: screen; target: world; signalName: "watchRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    SignalSpy { id: manga; target: world; signalName: "seriesEntryRequested" }
    TestCase {
        name: "WizardingStarWars"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            tryVerify(() => Math.abs(section.mapToItem(world, 0, 0).y - world.sectionOffset) < 2)
        }
        function test_rosterAndCoreWidgets() {
            const sw = Roster.worldRoster().find(w => w.name === "Star Wars")
            verify(!!sw)
            compare(sw.page, "wizarding")
            const installed = [{ name: "Star Wars", extensionId: "com.colosseum.universe.starwars" }]
            compare(Roster.worldRoster(installed).find(w => w.name === "Star Wars").page, "wizarding")
            compare(Roster.tributes(installed)[0].extensionId, installed[0].extensionId)
            compare(world.films.length, 13)
            compare(world.screenGroups.map(group => group.title),
                ["Prequel Trilogy", "Original Trilogy", "Sequel Trilogy",
                 "A Star Wars Story", "Clone Wars & Mandalorian Films"])
            compare(world.profile.announcedFilms.map(film => film.id), ["tt28069611"])
            verify(!world.films.some(film => film.id === "tt28069611"))
            compare(world.televisionLabel, "TV Shows")
            compare(world.episodeGroups.map(group => group.title), ["TV Shows"])
            compare(world.episodeGroups[0].items.map(show => show.title),
                ["Andor", "The Mandalorian", "Star Wars: The Clone Wars"])
            compare(world.seriesReelLabel, "Animated Series & Specials")
            compare(world.episodes.map(s => s.id), ["tt9253284", "tt8111088", "tt0458290"])
            compare(world.seriesSlides.slice(0, 2).map(s => s.id), ["tt2930604", "tt13622776"])
            const all = world.episodes.concat(world.seriesSlides,
                world.seriesReelGroups.reduce((a, g) => a.concat(g.items), []))
            compare(all.length, 35)
            compare(new Set(world.films.concat(all).map(s => s.id)).size, 48)
            compare(world.seriesReels.map(group => group.items.length), [2, 2, 3, 9, 3])
            compare(world.seriesReels.map(group => group.key), world.profile.seriesReels.map(group => group.key))
            compare(new Set(all.map(s => s.id)).size, all.length)
            verify(world.seriesReels.some(g => g.items.some(s => s.id === "tt0361243")))
            verify(world.seriesReels.every(group => group.items.length > 1))
            compare(world.seriesReels[0].title, "Animated Shorts")
            compare(world.seriesReels[0].items.map(show => show.id), ["tt27791497", "tt6779076"])
        }
        function test_carouselSearchFindsTheWholeSeriesLibrary() {
            visitSection("SeriesCarousel")
            screen.clear()
            const button = findChild(world, "wizardingSeriesCarouselSearch")
            verify(!!button)
            compare(button.accessibleName, "Search Series")
            button.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            const shelf = findChild(world, "wizardingSeeAll")
            verify(!!shelf)
            const wall = findChild(shelf, "universeSeeAllPosterWall")
            const search = findChild(shelf, "universeSeeAllSearch")
            tryCompare(search, "activeFocus", true)
            compare(shelf.pin.title, "Series")
            compare(wall.items.length, 29)
            compare(new Set(wall.items.map(item => item.id)).size, 29)
            verify(wall.items.every(item => item.type === "series"))
            for (const id of ["tt2930604", "tt9253284", "tt20674124", "tt8336340", "tt0361243"])
                verify(wall.items.some(item => item.id === id), id)
            keyClick(Qt.Key_R)
            keyClick(Qt.Key_E)
            compare(search.text.toLowerCase(), "re")
            search.text = search.text + "sistance"
            tryCompare(wall, "count", 2)
            verify(wall.items.some(item => item.id === "tt8336340"))
            search.text = "Star Wars: Resistance"
            tryCompare(wall, "count", 1)
            keyClick(Qt.Key_Return)
            tryCompare(wall, "activeFocus", true)
            keyClick(Qt.Key_Return)
            compare(screen.count, 1)
            compare(screen.signalArguments[0][0].canonicalSourceId, "tt8336340")
            keyClick(Qt.Key_Escape)
            tryCompare(world, "openShelf", null)
            tryCompare(button, "activeFocus", true)

            keyClick(Qt.Key_Return)
            const reopenedShelf = findChild(world, "wizardingSeeAll")
            const reopenedSearch = findChild(reopenedShelf, "universeSeeAllSearch")
            tryCompare(reopenedSearch, "activeFocus", true)
            compare(reopenedSearch.text, "")
            compare(reopenedShelf.visibleItems.length, 29)
            findChild(reopenedShelf, "universeSeeAllBack").triggered()
            tryCompare(button, "activeFocus", true)
            screen.clear()
        }
        function test_theReelKeepsExactIdentityWhenChangingGroups() {
            visitSection("SeriesReels")
            const tab = findChild(world, "wizardingReelTab_2")
            verify(!!tab)
            tab.triggered()
            const reel = findChild(world, "wizardingSeriesReel_vintage-legends")
            verify(!!reel)
            compare(reel.stills[0].id, "tt0361243")
            screen.clear()
            reel.frameRequested(reel.stills[0])
            compare(screen.signalArguments[0][0].id, "tt0361243")
            world.seriesReelIndex = 0
            screen.clear()
        }
        function test_sharedTelevisionCinemaWallKeepsExactSeriesRoutes() {
            visitSection("Television")
            const section = findChild(world, "wizardingTelevisionSection")
            verify(!!section)
            const stage = findChild(section, "wizardingCinemaStage")
            verify(!!stage)
            const cinema = stage.parent
            const expected = ["tt9253284", "tt8111088", "tt0458290"]
            compare(cinema.filmGroups.length, 1)
            compare(cinema.posters.map(show => show.id), expected)
            verify(!findChild(section, "wizardingFilmSeries_1"))
            for (let i = 0; i < expected.length; ++i) {
                if (i > 0) cinema.turn(1)
                screen.clear()
                stage.triggered()
                compare(screen.count, 1)
                compare(screen.signalArguments[0][0].id, expected[i])
                compare(screen.signalArguments[0][0].type, "series")
                compare(screen.signalArguments[0][0].requestedSeason, undefined)
            }
            cinema.turn(-1)
            cinema.turn(-1)
            screen.clear()
        }
        function test_movedSpecialsUseTheatreReelsAndExactRoutes() {
            visitSection("SeriesReels")
            const groups = [
                { key: "lego-star-wars", index: 3,
                  ids: ["tt12885438", "tt15164924", "tt20784210"] },
                { key: "vintage-films-specials", index: 4,
                  ids: ["tt0087225", "tt0089110", "tt0193524"] }
            ]
            for (const group of groups) {
                findChild(world, "wizardingReelTab_" + group.index).triggered()
                const reel = findChild(world, "wizardingSeriesReel_" + group.key)
                verify(!!reel)
                verify(reel.stills.length > 1)
                for (const id of group.ids) {
                    verify(!world.films.some(film => film.id === id))
                    const work = reel.stills.find(item => item.id === id)
                    verify(!!work)
                    screen.clear()
                    reel.frameRequested(work)
                    compare(screen.count, 1)
                    compare(screen.signalArguments[0][0].id, id)
                    compare(screen.signalArguments[0][0].type, "movie")
                }
            }
            world.seriesReelIndex = 0
            screen.clear()
        }
        function test_comicFansOpenOriginalEraShelves() {
            visitSection("Comics")
            const scroll = findChild(world, "wizardingScroll")
            const sizes = [11, 12, 16, 14]
            const keys = ["high-republic-comics", "fall-empire-comics",
                          "rebellion-comics", "new-republic-first-order-comics"]
            const fans = keys.map(key => findChild(world, "wizardingComicGroup_" + key))
            verify(fans.every(fan => !!fan))
            compare(fans[0].y, fans[1].y)
            verify(fans[2].y > fans[0].y)
            for (let i = 0; i < keys.length; ++i) {
                const fan = fans[i]
                const art = findChild(fan, "wizardingComicGroupArt")
                compare(art.books.length, 5)
                verify(art.books.every(book => String(book.cover).startsWith("file:")))
                comic.clear()
                const center = fan.mapToItem(scroll.contentItem, 0, fan.height / 2).y
                scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, center - scroll.height / 2))
                mouseClick(fan, fan.width / 2, fan.height / 2)
                compare(world.openShelf.key, keys[i])
                compare(world.openShelf.items.length, sizes[i])
                compare(comic.count, 0)
                const first = world.openShelf.items[0]
                findChild(world, "wizardingSeeAll").itemRequested(first)
                compare(comic.signalArguments[0][0].posts, first.posts)
                world.closeOverlay()
                tryCompare(fan, "activeFocus", true)
            }
        }
        function test_anthologyUsesNamedPosterRailAndExactSeriesRoute() {
            visitSection("Manga")
            verify(!findChild(world, "wizardingMangaFlow_visions-manga"))
            const row = findChild(world, "wizardingRow_visions-manga")
            verify(!!row)
            compare(row.title, "Manga Anthology")
            compare(row.items.length, 1)
            verify(String(row.items[0].cover).endsWith("manga-visions-en.webp"))
            verify(!!row.seeAllPin)
            manga.clear()
            row.itemRequested(row.items[0])
            compare(manga.count, 1)
            compare(manga.signalArguments[0][0].seriesId, "148967")
            compare(manga.signalArguments[0][0].malId, "154395")
            compare(manga.signalArguments[0][0].requestedVolumeNumber, undefined)
            manga.clear()
            row.seeAllRequested(row.seeAllPin)
            compare(world.openShelf.key, "visions-manga")
            const seeAll = findChild(world, "wizardingSeeAll")
            verify(!!seeAll)
            seeAll.itemRequested(world.openShelf.items[0])
            compare(manga.count, 1)
            compare(manga.signalArguments[0][0].seriesId, "148967")
            compare(manga.signalArguments[0][0].requestedVolumeNumber, undefined)
            world.closeOverlay()
            manga.clear()
        }
        function test_soundtracksContainAlbumsOnly() {
            compare(world.albums.length, 27)
            verify(!world.soundtrackGroups.some(group => group.key === "official_themes_performances"))
            const excluded = ["MPREb_cjP5Yey66Ps", "MPREb_dZCBycm4aCS",
                "MPREb_9rOKGyuvgNt", "MPREb_2RRUIkChBeo", "MPREb_NFYnkDh9JMt"]
            for (const id of excluded)
                verify(!world.albums.some(album => album.id === id))
            const group = world.soundtrackGroups.find(group => group.key === "animated_series")
            verify(group.items.some(album => album.browseId === "MPREb_Zu4W7EPlLV7"))
            compare(world.albums.filter(album => album.browseId === "MPREb_Zu4W7EPlLV7").length, 1)
        }
        function test_starfieldPreservesBothCreditBanks() {
            visitSection("Information")
            const credits = findChild(world, "universeFilmCredits")
            verify(!!credits)
            const starfield = findChild(credits, "filmCreditBackdrop")
            verify(!!starfield)
            tryCompare(starfield, "status", Image.Ready)
            verify(String(starfield.source).endsWith("credits-starfield.svg"))
            compare(credits.people.length, 4)
            verify(credits.catalogues.length > 0)
            compare(credits.scenicEnabled, false)
            const left = findChild(credits, "filmCreditPeople")
            const right = findChild(credits, "filmCreditMetadata")
            verify(left.visible && right.visible && left.x < right.x)
        }
        function test_routesAndQualifiedCatalogueCounts() {
            compare(world.books.length, 72)
            compare(world.comicWorks.length, 53)
            compare(world.recordings.length, 115)
            compare(world.albums.length, 27)
            compare(world.mangaShelves[0].items.length, 1)
            world.activate(world.episodes[0])
            compare(screen.signalArguments[0][0].id, "tt9253284")
            visitSection("SeriesCarousel")
            const carousel = findChild(world, "wizardingSeriesCarousel")
            verify(!!carousel)
            carousel.primaryClicked(0)
            compare(screen.signalArguments[1][0].id, "tt2930604")
            visitSection("SeriesReels")
            const reel = findChild(world, "wizardingSeriesReel_" + world.seriesReels[0].key)
            verify(!!reel)
            reel.frameRequested(reel.stills[0])
            compare(screen.signalArguments[2][0].id, reel.stills[0].id)
            world.activate(world.recordings[0])
            verify(!!audio.signalArguments[0][0].workId && !!audio.signalArguments[0][0].recordingId)
            world.activate(world.albums[0])
            verify(audio.signalArguments[1][0].browseId.startsWith("MPREb_"))
            world.activate(world.comicWorks[0])
            verify(comic.signalArguments[0][0].posts.length > 0)
            world.activate(world.mangaShelves[0].items[0])
            compare(String(manga.signalArguments[0][0].malId), "154395")
        }
    }
}
