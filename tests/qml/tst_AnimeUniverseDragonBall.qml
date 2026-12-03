import QtQuick
import QtTest
import "../../qml" as Colosseum
import "../../qml/Universes.js" as Universes

Item {
    id: harness
    width: 1280
    height: 720
    Colosseum.AnimeUniversePage {
        id: world
        anchors.fill: parent
        universeName: "Dragon Ball"
        reducedMotion: true
    }
    SignalSpy { id: series; target: world; signalName: "seriesEntryRequested" }
    SignalSpy { id: watch; target: world; signalName: "watchRequested" }
    SignalSpy { id: video; target: world; signalName: "trailerRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    Component { id: imageProbe; Image { asynchronous: false } }
    TestCase {
        name: "AnimeUniverseDragonBall"
        when: windowShown
        function section(name) { return findChild(world, "animeUniverse" + name + "Section") }
        function init() {
            harness.width = 1280
            series.clear(); watch.clear(); video.clear(); audio.clear()
            world.mangaSeriesIndex = 0
            world.themeIndex = 0
        }
        function test_exactRosterAndSectionSeparation() {
            const pin = Universes.worldRoster().find(work => work.name === "Dragon Ball")
            verify(!!pin)
            compare(pin.page, "animeUniverse")
            const names = ["Manga", "Anime", "Films", "Themes", "Specials", "Beyond", "Featured", "Information"]
            let last = -1
            for (const name of names) {
                const item = section(name)
                verify(!!item && item.visible && item.y > last, name)
                last = item.y
            }
            verify(!section("Live").visible)
            verify(!section("Soundtracks").visible)
            const animeIds = ["tt0088509", "tt0121220", "tt1409055", "tt0139774",
                              "tt4644488", "tt8433216", "tt29485149"]
            compare(world.animeSlides.map(w => w.id), animeIds)
            compare(world.shelves.map(s => s.key), ["spinoffs"])
            compare(world.filmEras.map(e => e.items.length), [4,13,4])
            const row = findChild(world, "animeUniverseReel_specials")
            verify(row && row.catalogueMode)
            const ids = row.stills.map(w => w.id)
            compare(ids, ["tt0142245", "tt0142247", "tt1286785", "tt0142232", "tt1317478", "tt4008518", "tt2980736"])
            verify(!ids.includes("tt1409055") && !ids.includes("tt8433216"))
            verify(!findChild(world, "animeUniverseReel_spinoff-shows"))
            verify(world.films.every(w => !ids.includes(w.id)))
            verify(!findChild(world, "animeUniverseRow_specials"))
            row.frameRequested(row.stills[2])
            compare(watch.signalArguments[0][0].id, "tt1286785")
            const manga = findChild(world, "animeUniverseRow_spinoffs")
            verify(manga && manga.visible)
            compare(manga.items.map(w => w.id), ["mal:103047"])
            manga.itemRequested(manga.items[0])
            compare(series.signalArguments[0][0].malId, 103047)
            compare(world.catalogues.map(c => c.name),
                ["MyAnimeList", "Cinemeta", "YouTube Music"])
            verify(world.catalogues.every(c => String(c.mark).endsWith("-black.svg")))
        }
        function test_carouselAndArtwork() {
            const slider = findChild(world, "animeUniverseCarousel")
            verify(slider && slider.visible)
            compare(slider.slides.map(w => w.id), world.animeSlides.map(w => w.id))
            const all = world.animeSlides.concat(world.films, world.specials,
                ...world.shelves.map(s => s.items), ...world.mangaSeries.map(m => world.entries(m.volumes)),
                ...world.themeGroups.map(g => world.entries(g.openings.concat(g.endings))))
            for (const work of all) {
                const probe = createTemporaryObject(imageProbe, world, { source: work.cover })
                verify(probe && String(probe.source).startsWith("file:"), work.title || work.cover)
                compare(probe.status, Image.Ready, work.title || work.cover)
                probe.destroy()
            }
            for (let i = 0; i < world.animeSlides.length; ++i) {
                verify(world.animeSlides[i].blurb.length > 0)
                slider.primaryClicked(i)
                slider.secondaryClicked(i)
                compare(watch.signalArguments[2*i][0].id, world.animeSlides[i].id)
                compare(watch.signalArguments[2*i][0].canonicalSourceId, world.animeSlides[i].id)
                compare(watch.signalArguments[2*i+1][0].id, world.animeSlides[i].id)
                compare(watch.signalArguments[2*i+1][0].canonicalSourceId, world.animeSlides[i].id)
            }
            for (const id of ["tt1409055", "tt8433216"]) {
                const index = world.animeSlides.findIndex(work => work.id === id)
                verify(index >= 0)
                compare(world.animeSlides[index].seriesId, id)
                compare(world.animeSlides[index].artKind, "poster")
                slider.index = index
                const slide = findChild(slider, "featuredSlide_" + index)
                tryVerify(() => slide && slide.visible)
                const poster = findChild(slide, "featuredInsetArt_" + index)
                verify(poster && poster.visible)
                tryCompare(poster, "status", Image.Ready)
                compare(String(poster.source), String(world.animeSlides[index].art))
            }
            world.themeIndex = 5
            const reel = findChild(world, "animeUniverseOpenings")
            reel.clipRequested(world.openings[0])
            compare(video.count, 0)
            compare(audio.signalArguments[0][0].videoId, "YUDbl9qBihk")
            verify(world.information.quote.endsWith("Until we meet again—so long!"))
        }
        function test_carouselSearchOpensAnimeOnly() {
            const carousel = findChild(world, "animeUniverseCarousel")
            const button = findChild(carousel, "animeUniverseCarouselSearch")
            verify(!!button)
            compare(button.accessibleName, "Search Anime")
            world.revealSection(section("Anime"), false)
            mouseClick(button, button.width / 2, button.height / 2)
            const shelf = findChild(world, "animeUniverseSeeAll")
            verify(!!shelf)
            const search = findChild(shelf, "universeSeeAllSearch")
            tryCompare(search, "activeFocus", true)
            compare(shelf.pin.title, "Anime")
            compare(shelf.items.map(item => item.id), world.animeSlides.map(item => item.id))
            compare(shelf.items.length, 7)
            search.text = "the history of trunks"
            tryCompare(findChild(shelf, "universeSeeAllPosterWall"), "count", 0)
            findChild(shelf, "universeSeeAllBack").triggered()
            tryCompare(button, "activeFocus", true)
        }
        function test_wheelAndKeyboardAndCompact() {
            const scroll = findChild(world, "animeUniverseScroll")
            scroll.contentY = 0
            world.forceActiveFocus()
            keyClick(Qt.Key_PageDown)
            tryVerify(() => scroll.contentY > 0)
            scroll.contentY = 0
            mouseWheel(scroll, scroll.width / 2, 150, 0, -120)
            tryVerify(() => scroll.contentY > 0)
            harness.width = 420
            tryCompare(world, "compact", true)
            const mangaSection = section("Manga")
            const mangaPicker = findChild(world, "animeUniverseMangaTab_Picker")
            const mangaTabs = [0, 1, 2].map(index => findChild(world, "animeUniverseMangaTab_" + index))
            verify(!!mangaSection && !!mangaPicker)
            tryVerify(() => mangaPicker.visible)
            compare(mangaPicker.options.map(option => option.text), world.mangaSeries.map(item => item.label))
            compare(mangaTabs.filter(tab => tab && tab.visible).length, 0)
            const pickerLeft = mangaPicker.mapToItem(mangaSection, 0, 0).x
            const pickerRight = mangaPicker.mapToItem(mangaSection, mangaPicker.width, 0).x
            verify(pickerLeft >= -0.5)
            verify(pickerRight <= mangaSection.width + 0.5)
            mangaPicker.choose(2)
            tryCompare(world, "mangaSeriesIndex", 2)
            compare(mangaPicker.current.text, world.mangaSeries[2].label)

            harness.width = 1280
            tryVerify(() => !mangaPicker.visible)
            tryVerify(() => mangaTabs[2].visible)
            compare(world.mangaSeriesIndex, 2)
            compare(mangaTabs[2].Accessible.selected, true)
        }
        function test_volumeAndBookendRoutes() {
            compare(world.mangaSeries.map(m => m.volumes.length), [16,26,24])
            const flow = findChild(world, "animeUniverseMangaFlow")
            for (const [i, mal, n, last] of [[0,42,1,16],[1,42,17,42],[2,89734,1,24]]) {
                findChild(world, "animeUniverseMangaTab_" + i).triggered()
                flow.volumeRequested(world.volumes[0])
                flow.volumeRequested(world.volumes[world.volumes.length - 1])
                compare(series.signalArguments[2*i][0].malId, mal)
                compare(series.signalArguments[2*i][0].requestedVolumeNumber, n)
                compare(series.signalArguments[2*i+1][0].requestedVolumeNumber, last)
            }
            compare(world.themeGroups.map(g => g.label), ["Dragon Ball", "Z", "Kai", "GT", "Super", "Daima"])
            const reel = findChild(world, "animeUniverseOpenings")
            for (const [i, first, last] of [[0,1,16],[1,17,42],[2,17,42],[4,1,24]]) {
                findChild(world, "animeUniverseThemeTab_" + i).triggered()
                const at = series.count
                reel.coverRequested("start")
                reel.coverRequested("end")
                compare(series.signalArguments[at][0].requestedVolumeNumber, first)
                compare(series.signalArguments[at+1][0].requestedVolumeNumber, last)
            }
            for (const i of [3,5]) {
                findChild(world, "animeUniverseThemeTab_" + i).triggered()
                compare(String(reel.startCover), "")
            }
            compare(world.information.signature, "—Akira Toriyama, 1995")
            verify(findChild(world, "universeAuthorPortrait").visible)
        }
    }
}
