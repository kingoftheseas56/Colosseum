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
            compare(world.animeSlides.map(w => w.id), ["tt0088509", "tt0121220", "tt0139774", "tt4644488", "tt29485149"])
            compare(world.filmEras.map(e => e.items.length), [4,13,4])
            const row = findChild(world, "animeUniverseReel_specials")
            verify(row && row.catalogueMode)
            const ids = row.stills.map(w => w.id)
            compare(ids, ["tt0142245", "tt0142247", "tt1286785", "tt0142232", "tt1317478", "tt4008518", "tt2980736"])
            verify(world.films.every(w => !ids.includes(w.id)))
            verify(!findChild(world, "animeUniverseRow_specials"))
            row.frameRequested(row.stills[2])
            compare(watch.signalArguments[0][0].id, "tt1286785")
            const shows = findChild(world, "animeUniverseReel_spinoff-shows")
            verify(shows && shows.catalogueMode)
            compare(shows.stills.map(w => w.id), ["tt1409055", "tt8433216"])
            for (const frame of shows.stills) shows.frameRequested(frame)
            compare(watch.signalArguments[1][0].id, "tt1409055")
            compare(watch.signalArguments[2][0].id, "tt8433216")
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
                compare(watch.signalArguments[2*i+1][0].id, world.animeSlides[i].id)
            }
            world.themeIndex = 5
            const reel = findChild(world, "animeUniverseOpenings")
            reel.clipRequested(world.openings[0])
            compare(video.count, 0)
            compare(audio.signalArguments[0][0].videoId, "YUDbl9qBihk")
            verify(world.information.quote.endsWith("Until we meet again—so long!"))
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
            const tab = findChild(world, "animeUniverseMangaTab_2")
            tryVerify(() => tab.x + tab.width <= section("Manga").width + 0.5)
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
