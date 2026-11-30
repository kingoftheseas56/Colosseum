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
        universeName: "DC Animated Universe"
        reducedMotion: true
    }
    SignalSpy { id: screen; target: world; signalName: "watchRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    Component { id: imageProbe; Image { asynchronous: false } }
    TestCase {
        name: "WizardingDCAU"
        when: windowShown
        function test_rosterAndTributeStayIndependent() {
            const installed = [{ name: "DC Animated Universe", extensionId: "com.colosseum.universe.dcau" }]
            for (const roster of [Roster.worldRoster(), Roster.worldRoster(installed)]) {
                const card = roster.find(w => w.name === world.universeName)
                verify(!!card)
                compare(card.page, "wizarding")
            }
            compare(Roster.tributes(installed)[0].extensionId, installed[0].extensionId)
        }
        function test_creditBanks() {
            const credits = findChild(world, "universeFilmCredits")
            verify(!!credits)
            compare(credits.people.map(p => p.name), ["Bruce Timm", "Paul Dini", "Kevin Conroy", "Mark Hamill"])
            compare(credits.catalogues.map(c => c.name).sort(),
                ["AudioSilo", "Cinemeta", "Grand Comics Database (GCD)", "YouTube Music"])
            verify(credits.catalogues.every(c => String(c.mark).length > 0))
            compare(credits.summary, "")
        }
        function test_sectionOrderAndLocalArt() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const keys = ["television", "films", "comics", "soundtracks",
                          "audiobooks", "behindTheScenes", "information"]
            verify(!findChild(sidebar, "wizardingIndexRow_beyondAction"))
            for (const key of keys)
                verify(!!findChild(sidebar, "wizardingIndexRow_" + key + "Action"), key)
            const cards = world.episodes.concat(world.films, world.comicWorks,
                world.albums, world.recordings, ...world.behindTheScenesShelves.map(s => s.items))
            compare(cards.length, new Set(cards.map(c => c.id)).size)
            compare(world.albums.length, 18)
            for (const card of cards) {
                if (!card.cover) continue
                verify(String(card.cover).startsWith("file:"), card.title)
                const probe = createTemporaryObject(imageProbe, world, { source: card.cover })
                compare(probe.status, Image.Ready, card.title)
                probe.destroy()
            }
            verify(world.episodes.concat(world.films, world.albums, world.recordings).every(c => c.cover))
        }
        function test_independentComicsFanAndChronologyRail() {
            const fan = findChild(world, "wizardingComicSeriesFan_0")
            verify(!!fan)
            compare(fan.books.map(b => b.title), ["Gotham Girls", "Batman: Harley & Ivy"])
            comic.clear()
            fan.activated(1)
            compare(comic.signalArguments[0][0].gcdId, 19002)
            const gotham = findChild(world, "wizardingRow_dcau-comics-gotham")
            verify(!!gotham)
            const ids = gotham.items.map(c => c.gcdId)
            verify(ids.indexOf(4374) < ids.indexOf(5222))
            verify(ids.indexOf(160647) < ids.indexOf(172886))
            verify(ids.indexOf(172886) < ids.indexOf(194793))
            verify(!ids.includes(13050) && !ids.includes(19002))
            comic.clear()
        }
        function test_catalogueRoutesAndBoundaries() {
            compare(world.episodeGroups.map(g => g.title), ["Gotham", "Metropolis", "Watchtower", "Future Gotham"])
            compare(world.episodes.length, 8)
            verify(world.films.some(w => w.id === "tt8752474"))
            verify(!world.films.some(w => w.id === "tt0800226"))
            world.activate(world.episodes[0])
            compare(screen.signalArguments[0][0].id, "tt0103359")
            compare(screen.signalArguments[0][0].type, "series")
            const madLove = world.comicWorks.find(w => w.gcdId === 4943)
            verify(!!madLove && madLove.nativeCatalogueOnly)
            verify(madLove.issueIds.some(w => w.id === 1660730))
            world.activate(madLove)
            compare(comic.signalArguments[0][0].gcdId, 4943)
            world.activate(world.recordings[0])
            compare(audio.signalArguments[0][0].workId, "harley-quinn-mad-love")
            compare(audio.signalArguments[0][0].recordingId, "reba-buhr-2026")
        }
    }
}
