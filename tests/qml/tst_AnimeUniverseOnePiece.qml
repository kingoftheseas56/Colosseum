import QtQuick
import QtTest
import "../../qml" as Colosseum

// The template's second layout (One Piece, 2026-11-30): the anime carousel, one live-action
// billboard, a further manga edition, and no soundtracks.
Item {
    id: harness
    width: 1280
    height: 720

    Colosseum.AnimeUniversePage {
        id: world
        anchors.fill: parent
        universeName: "One Piece"
        reducedMotion: true
    }

    SignalSpy { id: series; target: world; signalName: "seriesEntryRequested" }
    SignalSpy { id: watch; target: world; signalName: "watchRequested" }
    SignalSpy { id: book; target: world; signalName: "bookRequested" }
    SignalSpy { id: pace; target: world; signalName: "onePaceEditRequested" }
    SignalSpy { id: trailer; target: world; signalName: "trailerRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }

    TestCase {
        name: "AnimeUniverseOnePiece"
        when: windowShown

        function init() { series.clear(); watch.clear(); book.clear(); pace.clear(); trailer.clear(); audio.clear(); world.themeIndex = 0 }

        function test_sectionsRenderWithoutSoundtracks() {
            const names = ["Manga", "Anime", "Films", "Live", "Novels", "Themes", "Beyond", "Featured", "Information"]
            let previous = -1
            for (const name of names) {
                const section = findChild(world, "animeUniverse" + name + "Section")
                verify(section.visible, name)
                verify(section.y > previous, name + " out of order")
                previous = section.y
            }
            verify(!findChild(world, "animeUniverseSoundtracksSection").visible)
        }

        function test_catalogueCoverage() {
            compare(world.volumes.length, 113)
            compare(world.volumes[112].number, 113)
            compare(world.animeSlides.map(entry => entry.title),
                    ["One Piece", "One Pace", "One Piece Log: Fish-Man Island Saga"])
            compare(world.seasons.length, 0)
            compare(world.films.length, 15)
            compare(world.liveFilms.length, 1)
            compare(world.openings.length, 28)
            compare(world.endings.length, 23)
            compare(world.themeGroups.map(g => g.openings.length), [28, 0])
            compare(world.themeGroups.map(g => g.endings.length), [23, 1])
            compare(world.shelves.map(s => s.key), ["spinoffs", "specials"])
            compare(world.novels.map(novel => novel.id), ["1509329459", "1528233153", "6741084754", "6736634886"])
            compare(world.shelves[1].items.length, 18)
            compare(world.shelves[1].items[0].id, "tt36600601")
            compare(world.catalogues.map(c => c.name), ["MyAnimeList", "Cinemeta", "YouTube Music", "Apple Books"])
            verify(world.catalogues.find(c => c.name === "YouTube Music").mark.endsWith("youtubemusic-black.svg"))
            const every = world.animeSlides.concat(world.films, world.liveFilms, world.novels,
                world.themeGroups.reduce((all, group) => all.concat(world.entries(group.openings), world.entries(group.endings)), []),
                world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
            verify(every.every(work => String(work.cover).startsWith("file:")), "every work has real art")
        }

        function test_carouselSlidesOpenTheirOwnEntry() {
            const carousel = findChild(world, "animeUniverseCarousel")
            verify(carousel !== null && carousel.visible)
            compare(carousel.slides.length, 3)
            carousel.primaryClicked(0)
            compare(watch.signalArguments[0][0].id, "tt0388629")
            carousel.primaryClicked(1)
            compare(pace.signalArguments[0][0].id, "pp_onepace")
            carousel.secondaryClicked(2)
            compare(watch.signalArguments[1][0].id, "tt33992229")
            compare(watch.count, 2)
        }

        function test_specialsUseTheatreReelAndNovelsUseBookcase() {
            const reel = findChild(world, "animeUniverseReel_specials")
            verify(reel && reel.visible)
            verify(reel.catalogueMode)
            compare(reel.heading, "Specials")
            compare(reel.stills.length, 18)
            compare(reel.stills.map(item => item.id), world.shelves[1].items.map(item => item.id))
            // The shared legacy section is instantiated but must remain empty and hidden.
            const legacySpecials = findChild(world, "animeUniverseSpecialsSection")
            verify(!legacySpecials.visible)
            compare(world.specials.length, 0)
            verify(!findChild(world, "animeUniverseRow_novels"))
            for (const frame of reel.stills) {
                reel.frameRequested(frame)
                compare(watch.signalArguments[watch.count - 1][0].id, frame.id)
                compare(watch.signalArguments[watch.count - 1][0].type, frame.type)
            }
            compare(watch.count, 18)
            const section = findChild(world, "animeUniverseNovelsSection")
            verify(section.visible)
            compare(world.novelHeading, "Novels")
            for (const novel of world.novels) {
                const cover = findChild(section, "wizardingWork_" + novel.id)
                verify(cover && cover.visible)
                cover.triggered()
                compare(book.signalArguments[book.count - 1][0].id, novel.id)
            }
            compare(book.count, 4)
        }

        function test_recutEndingHasItsOwnAnimeTab() {
            const opening = findChild(world, "animeUniverseOpenings")
            const ending = findChild(world, "animeUniverseEndings")
            verify(world.endings.every(clip => clip.videoId !== "pzsv9JpbpH8"))
            findChild(world, "animeUniverseThemeTab_1").triggered()
            compare(world.themeGroup.label, "Fish-Man Island")
            compare(world.openings.length, 0)
            compare(world.endings.length, 1)
            verify(!opening.visible)
            verify(ending.visible)
            compare(String(ending.startCover), "")
            compare(String(ending.endCover), "")
            ending.clipRequested(ending.clips[0])
            compare(audio.count, 1)
            compare(audio.signalArguments[0][0].videoId, "pzsv9JpbpH8")
            compare(trailer.count, 0)
            verify(world.catalogues.some(c => c.name === "YouTube Music"))
            findChild(world, "animeUniverseThemeTab_0").triggered()
            compare(world.endings.length, 23)
            verify(opening.visible)
            verify(String(ending.startCover).endsWith("first-back.jpg"))
        }

        function test_liveBillboardEditionAndBookends() {
            const live = findChild(world, "animeUniverseLiveShowcase")
            verify(live !== null)
            live.triggered()
            compare(watch.signalArguments[0][0].id, "tt11737520")

            const color = findChild(world, "animeUniverseEdition_one-piece-color")
            verify(color !== null)
            color.triggered()
            compare(series.signalArguments[0][0].provider, "tankoban")
            compare(series.signalArguments[0][0].seriesId, "mal:13:color")

            const openings = findChild(world, "animeUniverseOpenings")
            openings.coverRequested("start")
            openings.coverRequested("end")
            compare(series.signalArguments[1][0].requestedVolumeNumber, 1)
            compare(series.signalArguments[2][0].requestedVolumeNumber, 113)

            findChild(world, "wizardingWork_1509329459").triggered()
            compare(book.signalArguments[0][0].id, "1509329459")
        }
    }
}
