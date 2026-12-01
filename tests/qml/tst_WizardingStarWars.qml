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
            verify(world.seriesReels.every(group => group.items.length > 1))
            verify(world.seriesReels[0].items.some(show => show.id === "tt8336340"))
        }
        function test_theReelKeepsExactIdentityWhenChangingGroups() {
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
        function test_comicFansOpenOriginalEraShelves() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            findChild(sidebar, "wizardingIndexRow_comicsAction").triggered()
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
        function test_anthologyUsesMangaWidgetAndExactSeriesRoute() {
            const flow = findChild(world, "wizardingMangaFlow_visions-manga")
            verify(!!flow)
            compare(flow.count, 1)
            compare(flow.volumeWheel, false)
            verify(String(flow.volumes[0].cover).endsWith("manga-visions-en.webp"))
            const cover = findChild(flow, "tankobanVolumeCard_1")
            verify(!!cover)
            findChild(findChild(world, "wizardingIndexSidebar"), "wizardingIndexRow_mangaAction").triggered()
            manga.clear()
            flow.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(manga.count, 1)
            compare(manga.signalArguments[0][0].seriesId, "148967")
            compare(manga.signalArguments[0][0].malId, "154395")
            compare(manga.signalArguments[0][0].requestedVolumeNumber, undefined)
            manga.clear()
        }
        function test_starfieldPreservesBothCreditBanks() {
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
