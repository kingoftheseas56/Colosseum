import QtQuick
import QtTest
import "../../qml" as Colosseum

// The template's second layout (One Piece, 2026-11-30): the anime strip, one live-action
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

    TestCase {
        name: "AnimeUniverseOnePiece"
        when: windowShown

        function init() { series.clear(); watch.clear(); book.clear(); pace.clear(); trailer.clear() }

        function test_sectionsRenderWithoutSoundtracks() {
            const names = ["Manga", "Anime", "Films", "Live", "Themes", "Beyond", "Featured", "Information"]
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
            compare(world.stripEntries.map(entry => entry.title),
                    ["One Piece", "One Pace", "One Piece Log: Fish-Man Island Saga", "One Piece in Love", "THE ONE PIECE"])
            compare(world.seasons.length, 0)
            compare(world.films.length, 15)
            compare(world.liveFilms.length, 1)
            compare(world.openings.length, 28)
            compare(world.endings.length, 24)
            compare(world.shelves.map(s => s.key), ["spinoff-manga", "specials", "novels"])
            compare(world.shelves[1].items.length, 17)
            compare(world.catalogues.map(c => c.name), ["MyAnimeList", "Cinemeta", "Apple Books"])
            const every = world.stripEntries.concat(world.films, world.liveFilms, world.openings, world.endings,
                world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
            verify(every.every(work => String(work.cover).startsWith("file:")), "every work has real art")
        }

        function test_stripFramesOpenTheirOwnEntry() {
            const strip = findChild(world, "animeUniverseStrip")
            verify(strip !== null)
            strip.frameRequested(strip.stills[0])
            compare(watch.signalArguments[0][0].id, "tt0388629")
            strip.frameRequested(strip.stills[1])
            compare(pace.signalArguments[0][0].id, "pp_onepace")
            compare(watch.count, 1)
            // every entry is reachable from the keyboard, once
            const frame = findChild(strip, "theatreFrame_tt36600601")
            verify(frame !== null)
            frame.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            compare(watch.signalArguments[1][0].id, "tt36600601")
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

            world.activate(world.shelves[2].items[0])
            compare(book.signalArguments[0][0].id, "1509329459")
        }
    }
}
