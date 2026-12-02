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
        universeName: "Naruto"
        reducedMotion: true
    }
    SignalSpy { id: series; target: world; signalName: "seriesEntryRequested" }
    SignalSpy { id: watch; target: world; signalName: "watchRequested" }
    SignalSpy { id: book; target: world; signalName: "bookRequested" }
    SignalSpy { id: trailer; target: world; signalName: "trailerRequested" }

    TestCase {
        name: "AnimeUniverseNaruto"
        when: windowShown
        function init() {
            series.clear(); watch.clear(); book.clear(); trailer.clear()
            harness.width = 1280
            world.mangaSeriesIndex = 0
            world.themeIndex = 0
        }
        function section(name) { return findChild(world, "animeUniverse" + name + "Section") }
        function test_sectionsAndCoverage() {
            const pin = Universes.worldRoster().find(work => work.name === "Naruto")
            verify(pin && !Universes.archive.find(work => work.name === "Naruto"))
            compare(pin.page, "animeUniverse")
            let last = -1
            const names = ["Manga", "Anime", "Films", "Novels", "Themes", "Beyond"]
            if (world.feature) names.push("Featured")
            names.push("Information")
            for (const name of names) {
                const item = section(name)
                verify(item.visible && item.y > last, name)
                last = item.y
            }
            verify(!section("Live").visible)
            verify(!section("Soundtracks").visible)
            compare(world.mangaSeries.map(s => s.volumes.length), [72, 20, 6])
            compare(world.animeSlides.map(s => s.id), ["tt0409591", "tt0988824", "tt6342474"])
            compare(world.filmEras.map(s => s.items.length), [3, 7, 1])
            compare(world.novels.length, 11)
            compare(world.catalogues.map(c => c.name), ["MyAnimeList", "Cinemeta", "YouTube Music", "Apple Books"])
            verify(world.catalogues.find(c => c.name === "YouTube Music").mark.endsWith("youtubemusic-black.svg"))
            verify(world.novels.every(novel => /^\d+$/.test(novel.id) && !novel.editions))
            compare(world.shelves[0].items[0].malId, 87866)
        }
        function test_seriesVolumeAndBookendIdentity() {
            findChild(world, "animeUniverseMangaTab_1").triggered()
            compare(world.volumes.length, 20)
            const flow = findChild(world, "animeUniverseMangaFlow")
            flow.volumeRequested(world.volumes[19])
            compare(series.signalArguments[0][0].malId, 95210)
            compare(series.signalArguments[0][0].requestedVolumeNumber, 20)
            findChild(world, "animeUniverseMangaTab_2").triggered()
            flow.volumeRequested(world.volumes[5])
            compare(series.signalArguments[1][0].malId, 160786)
            compare(series.signalArguments[1][0].requestedVolumeNumber, 6)
            const reel = findChild(world, "animeUniverseOpenings")
            for (const [i,mal,first,last] of [[0,11,1,27],[1,11,28,72],[2,95210,1,20]]) {
                findChild(world, "animeUniverseThemeTab_" + i).triggered()
                const at = series.count
                reel.coverRequested("start")
                reel.coverRequested("end")
                compare(series.signalArguments[at][0].malId, mal)
                compare(series.signalArguments[at][0].requestedVolumeNumber, first)
                compare(series.signalArguments[at + 1][0].requestedVolumeNumber, last)
            }
            const back = findChild(world, "animeUniverseEndings")
            compare(String(back.startCover), "")
            verify(!findChild(back, "universeThemeBookend_start").visible)
            verify(findChild(world, "universeAuthorPortrait").visible)
            verify(findChild(world, "universeAuthorQuote").visible)  // Kishimoto, vol 72 (Hemanth 2026-11-30)
        }
        function test_localArtAndThemes() {
            const groups = world.themeGroups
            compare(groups.map(g => g.openings.length), [9,20,7])
            compare(groups.map(g => g.endings.length), [15,40,15])
            const every = world.mangaSeries.reduce((all, work) => all.concat(world.entries(work.volumes)), [])
                .concat(world.animeSlides, world.films, world.novels,
                        world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
            for (let i = 0; i < groups.length; ++i) {
                const group = groups[i]
                for (const clips of [group.openings, group.endings]) {
                    compare(new Set(clips.map(clip => clip.number)).size, clips.length)
                    verify(clips.every(clip => clip.artist && /^[\w-]{11}$/.test(clip.videoId)))
                    every.push(...world.entries(clips))
                }
                verify(group.bookends.firstFront && group.bookends.lastFront)
            }
            verify(every.every(work => String(work.cover).startsWith("file:")))
            verify(world.feature && world.feature.trailer === "yKELA1qBAKA")
        }
        function test_activation() {
            const carousel = findChild(world, "animeUniverseCarousel")
            const expected = ["tt0409591","tt0988824","tt6342474"]
            for (let i = 0; i < expected.length; ++i) {
                carousel.primaryClicked(i)
                carousel.secondaryClicked(i)
                compare(watch.signalArguments[2*i][0].id, expected[i])
                compare(watch.signalArguments[2*i+1][0].type, "series")
                compare(watch.signalArguments[2*i+1][0].id, expected[i])
            }
            findChild(world, "wizardingWork_1051140307").triggered()
            compare(book.signalArguments[0][0].id, "1051140307")
            if (world.feature) compare(world.feature.trailer, "yKELA1qBAKA")
        }
        function test_categorySelectorsKeepTheirSelectionOnResize() {
            const manga = findChild(world, "animeUniverseMangaTab_Picker")
            const themes = findChild(world, "animeUniverseThemeTab_Picker")
            verify(!manga.visible && !themes.visible)
            const mangaTab = findChild(world, "animeUniverseMangaTab_2")
            const themeTab = findChild(world, "animeUniverseThemeTab_1")
            mangaTab.triggered()
            themeTab.triggered()

            harness.width = 340
            tryVerify(() => manga.visible && themes.visible)
            verify(!mangaTab.visible && !themeTab.visible)
            compare(manga.current.text, world.mangaSeries[2].label)
            compare(themes.current.text, world.themeGroups[1].label)

            harness.width = 1280
            tryVerify(() => !manga.visible && !themes.visible)
            verify(mangaTab.visible && themeTab.visible)
            compare(world.mangaSeriesIndex, 2)
            compare(world.themeIndex, 1)
        }
    }
}
