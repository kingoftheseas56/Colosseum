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
        function test_rosterAndCoreWidgets() {
            const sw = Roster.worldRoster().find(w => w.name === "Star Wars")
            verify(!!sw)
            compare(sw.page, "wizarding")
            const installed = [{ name: "Star Wars", extensionId: "com.colosseum.universe.starwars" }]
            compare(Roster.worldRoster(installed).find(w => w.name === "Star Wars").page, "wizarding")
            compare(Roster.tributes(installed)[0].extensionId, installed[0].extensionId)
            compare(world.films.length, 20)
            compare(world.episodes.map(s => s.id), ["tt9253284", "tt8111088", "tt0458290"])
            compare(world.seriesSlides.slice(0, 2).map(s => s.id), ["tt2930604", "tt13622776"])
            const all = world.episodes.concat(world.seriesSlides,
                world.seriesReels.reduce((a, g) => a.concat(g.items), []))
            compare(all.length, 29)
            compare(new Set(all.map(s => s.id)).size, all.length)
            verify(world.seriesReels.some(g => g.items.some(s => s.id === "tt0361243")))
        }
        function test_theReelKeepsExactIdentityWhenChangingGroups() {
            const tab = findChild(world, "wizardingReelTab_3")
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
        function test_routesAndQualifiedCatalogueCounts() {
            compare(world.books.length, 72)
            compare(world.comicWorks.length, 53)
            compare(world.recordings.length, 115)
            compare(world.albums.length, 32)
            compare(world.mangaShelves[0].items.length, 1)
            world.activate(world.episodes[0])
            compare(screen.signalArguments[0][0].id, "tt9253284")
            const carousel = findChild(world, "wizardingSeriesCarousel")
            verify(!!carousel)
            carousel.primaryClicked(0)
            compare(screen.signalArguments[1][0].id, "tt2930604")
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
