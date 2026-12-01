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
            const left = findChild(credits, "filmCreditPeople")
            const right = findChild(credits, "filmCreditMetadata")
            verify(!!left && !!right && left.x < right.x)
            for (let i = 0; i < credits.people.length; i++) {
                const pair = findChild(left, "filmCreditThanks_" + i)
                verify(!!pair)
                const copy = findChild(pair, "filmCreditThanksCopy")
                verify(copy.visible && copy.text.startsWith("For "))
                compare(findChild(right, "filmCreditThanks_" + i), null)
            }
        }
        function test_sectionOrderAndLocalArt() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const keys = ["television", "films", "comics", "soundtracks",
                          "audiobooks", "seriesReels", "behindTheScenes", "information"]
            verify(!findChild(sidebar, "wizardingIndexRow_beyondAction"))
            for (const key of keys)
                verify(!!findChild(sidebar, "wizardingIndexRow_" + key + "Action"), key)
            const cards = world.episodes.concat(world.films, world.comicWorks,
                world.albums, world.recordings, ...world.behindTheScenesShelves.map(s => s.items), ...world.seriesReels.map(s => s.items))
            compare(cards.length, new Set(cards.map(c => c.id)).size)
            compare(world.albums.length, 17)
            for (const card of cards) {
                if (!card.cover) continue
                verify(String(card.cover).startsWith("file:"), card.title)
                const probe = createTemporaryObject(imageProbe, world, { source: card.cover })
                compare(probe.status, Image.Ready, card.title)
                probe.destroy()
            }
            verify(world.episodes.concat(world.films, world.albums, world.recordings).every(c => c.cover))
        }
        function test_indexFollowsComicsEnteringViewport() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const scroll = findChild(world, "wizardingScroll")
            const comics = findChild(world, "wizardingComicsSection")
            const top = comics.mapToItem(scroll.contentItem, 0, 0).y
            scroll.contentY = top - sidebar._readingInset - 12
            compare(sidebar.automationCurrentRow, "Films")
            scroll.contentY = top - sidebar._readingInset + 12
            compare(sidebar.automationCurrentRow, "Comics")
            scroll.contentY = top - sidebar._readingInset - 12
            compare(sidebar.automationCurrentRow, "Films")
            scroll.contentY = 0
        }
        function test_comicGroupFansOpenCompleteCatalogue() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            findChild(sidebar, "wizardingIndexRow_comicsAction").triggered()
            const gotham = findChild(world, "wizardingComicGroup_dcau-comics-gotham")
            const metropolis = findChild(world, "wizardingComicGroup_dcau-comics-metropolis")
            verify(!!gotham && !!metropolis)
            const watchtower = findChild(world, "wizardingComicGroup_dcau-comics-justice")
            const future = findChild(world, "wizardingComicGroup_dcau-comics-future")
            verify(!!watchtower && !!future)
            compare(gotham.y, metropolis.y)
            verify(metropolis.x > gotham.x)
            compare(watchtower.y, future.y)
            verify(watchtower.y > gotham.y && future.x > watchtower.x)
            const position = findChild(world, "wizardingScroll").contentY
            const art = findChild(gotham, "wizardingComicGroupArt")
            compare(art.books.length, 5)
            verify(art.books.every(book => String(book.cover).startsWith("file:")))
            compare(art.focusPolicy, Qt.NoFocus)
            compare(gotham.accessibleName, "See all Gotham comics")
            comic.clear()
            mouseClick(gotham, gotham.width / 2, gotham.height / 2)
            compare(world.openShelf.key, "dcau-comics-gotham")
            compare(world.openShelf.items.length, 28)
            verify(world.openShelf.items.some(c => c.gcdId === 19002))
            const seeAll = findChild(world, "wizardingSeeAll")
            verify(!!seeAll)
            compare(comic.count, 0)
            seeAll.itemRequested(world.openShelf.items.find(c => c.gcdId === 19002))
            compare(comic.signalArguments[0][0].gcdId, 19002)
            comic.clear()
            world.closeOverlay()
            tryCompare(gotham, "activeFocus", true)
            compare(findChild(world, "wizardingScroll").contentY, position)
            compare(sidebar.automationCurrentRow, "Comics")
            metropolis.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(world.openShelf.key, "dcau-comics-metropolis")
            compare(world.openShelf.items.length, 6)
            compare(comic.count, 0)
            world.closeOverlay()
            watchtower.triggered()
            compare(world.openShelf.items[0].gcdId, 10924)
            compare(world.openShelf.items.length, 9)
            world.closeOverlay()
            future.triggered()
            compare(world.openShelf.items.length, 6)
            world.closeOverlay()
        }
        function test_manifestoReelsAndAlbums() {
            const compilationIds = ["tt0177267", "tt0169590", "tt0231237", "tt4608596"]
            compare(world.films.length, 6)
            verify(world.films.every(work => !compilationIds.includes(work.id)))
            const compilation = findChild(world, "wizardingSeriesReel_dcau-episode-compilations")
            verify(!!compilation && compilation.visible && compilation.catalogueMode)
            compare(compilation.stills.map(work => work.id), compilationIds)
            const documentary = findChild(world, "wizardingDocumentaryReel_dcau-documentaries")
            verify(!!documentary && documentary.visible && documentary.catalogueMode)
            compare(documentary.stills.map(work => work.id), ["tt9555800", "tt13478014"])
            verify(!findChild(world, "wizardingRow_dcau-documentaries"))
            screen.clear()
            for (const item of compilation.stills) compilation.frameRequested(item)
            for (const item of documentary.stills) documentary.frameRequested(item)
            compare(screen.count, 6)
            compare(screen.signalArguments.map(args => args[0].id), compilationIds.concat(["tt9555800", "tt13478014"]))
            verify(world.albumGroups.every(group => group.items.length > 0))
            verify(world.albums.every(item => item.browseId !== "MPREb_E8uQpo4O9nA"))
            screen.clear()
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
