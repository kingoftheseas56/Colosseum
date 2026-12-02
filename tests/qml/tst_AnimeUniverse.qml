import QtQuick
import QtTest
import "../../qml" as Colosseum
import "../../qml/AnimeUniverseData.js" as Anime
import "../../qml/UniverseAudio.js" as UniverseAudio

Item {
    id: harness
    width: 1280
    height: 720

    Colosseum.AnimeUniversePage {
        id: world
        anchors.fill: parent
        universeName: "Attack on Titan"
        reducedMotion: true
    }

    SignalSpy { id: series; target: world; signalName: "seriesEntryRequested" }
    SignalSpy { id: watch; target: world; signalName: "watchRequested" }
    SignalSpy { id: book; target: world; signalName: "bookRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: trailer; target: world; signalName: "trailerRequested" }

    TestCase {
        name: "AnimeUniverse"
        when: windowShown

        function init() { series.clear(); watch.clear(); book.clear(); audio.clear(); trailer.clear(); world.albumGroupIndex = 0 }

        function test_sectionsRenderInTheReviewedOrder() {
            const names = ["Manga", "Anime", "Films", "Live", "Novels", "Themes", "Soundtracks", "Beyond", "Featured", "Information"]
            let previous = -1
            for (const name of names) {
                const section = findChild(world, "animeUniverse" + name + "Section")
                verify(section !== null, name)
                verify(section.visible, name)
                verify(section.y > previous, name + " out of order")
                previous = section.y
            }
        }

        function test_eachShelfIsItsOwnSection() {
            const rail = findChild(world, "animeUniverseIndexSidebar")
            verify(rail !== null)
            tryVerify(() => rail.rows.some(row => row.key === "shelf-guidebooks"))
            const titles = rail.rows.map(row => row.title)
            for (const title of ["Light Novels", "Spin-off Manga", "Spin-off Shows", "Guidebooks"])
                verify(titles.includes(title), title)
            verify(!titles.some(title => /beyond/i.test(title)), "no Beyond the Saga")
            verify(titles.indexOf("Soundtracks") < titles.indexOf("Spin-off Manga"))
            verify(titles.indexOf("Guidebooks") < titles.indexOf("Featured"))
        }

        function test_catalogueCoverageAndExactIdentities() {
            compare(world.volumes.length, 34)
            compare(world.manga.malId, 23390)
            compare(world.seasons.map(s => s.requestedSeason), [1, 2, 3, 4])
            verify(world.seasons.every(s => s.seriesId === "tt2560140"))
            compare(world.films.map(f => f.seriesId),
                    ["tt3646944", "tt3646946", "tt7941892", "tt12415546", "tt33175825"])
            compare(world.liveFilms.map(f => f.seriesId), ["tt2072230", "tt4294052"])
            compare(world.openings.length, 8)
            compare(world.endings.length, 8)
            compare(world.albums.length, 7)
            compare(world.shelves.map(s => s.key),
                    ["spinoffs", "spinoff-shows", "guidebooks"])
            verify(!world.shelves.some(s => /ova|recap|short/i.test(s.key)), "no episode lists")
            compare(world.catalogues.map(c => c.name),
                    ["MyAnimeList", "Cinemeta", "YouTube Music", "Apple Books"])
            verify(world.catalogues.every(c => String(c.mark).endsWith("-black.svg")))
            compare(world.feature.trailer, "hdoIp2PEQaQ")
            const every = world.seasons.concat(world.films, world.liveFilms, world.albums, world.novels, world.openings,
                world.endings, world.shelves.reduce((all, shelf) => all.concat(shelf.items), []))
            verify(every.every(work => String(work.cover).startsWith("file:")), "every work has real art")
        }

        function test_activationRoutesEachMediumExactly() {
            world.openVolume(7)
            compare(series.signalArguments[0][0].malId, 23390)
            compare(series.signalArguments[0][0].requestedVolumeNumber, 7)
            compare(series.signalArguments[0][0].provider, "anilist")

            world.activate(world.seasons[2])
            compare(watch.signalArguments[0][0].id, "tt2560140")
            compare(watch.signalArguments[0][0].requestedSeason, 3)

            world.activate(world.openings[6])
            compare(trailer.count, 0)
            compare(audio.signalArguments[0][0].videoId, "2S4qGKmzBJE")

            world.activate(world.albums[0])
            compare(audio.signalArguments[1][0].browseId, "MPREb_V5AagYs4EfU")

            findChild(world, "wizardingWork_1445076075").triggered()
            compare(book.signalArguments[0][0].id, "1445076075")

            world.activate(world.shelves.find(s => s.key === "spinoffs").items[1])
            compare(series.signalArguments[1][0].malId, 58007)
        }

        function test_themeClicksChooseVinylSongsAndFeaturedStillTrailers() {
            try {
                for (const [reelName, entry] of [["animeUniverseOpenings", world.openings[0]],
                                                 ["animeUniverseEndings", world.endings[0]]]) {
                    const reel = findChild(world, reelName)
                    verify(reel !== null)
                    world.revealSection(reel, false)
                    const action = findChild(reel, "universeThemeClip_" + entry.videoId)
                    verify(action !== null)
                    wait(0)
                    audio.clear()
                    mouseClick(action)
                    compare(trailer.count, 0, "OP/ED must not open the trailer")
                    compare(audio.count, 1)
                    const target = UniverseAudio.vinylItem(audio.signalArguments[0][0])
                    compare(target.destination.kind, "song")
                    compare(target.destination.providerId, entry.videoId)
                    compare(target.playOnOpen, true)
                    compare(target.trackIndex, 0)
                    compare(target.record.title, entry.title)
                    compare(target.record.artists, [entry.artist])
                    compare(target.record.cover, entry.cover)
                    compare(target.record.tracks[0].videoId, entry.videoId)
                }
                audio.clear()
                const featured = findChild(world, "animeUniverseFeaturedSection")
                world.revealSection(featured, false)
                const action = findChild(featured, "wizardingLatestTeaser")
                verify(action !== null && action.enabled)
                wait(0)
                mouseClick(action)
                compare(audio.count, 0)
                compare(trailer.count, 1)
                compare(trailer.signalArguments[0][0].videoId, world.feature.trailer)
            } finally {
                world.revealSection(findChild(world, "animeUniverseMangaSection"), false)
            }
        }

        function test_mangaFlowOpensTheCentredVolumeAndRingsRound() {
            const flow = findChild(world, "animeUniverseMangaFlow")
            verify(flow !== null)
            compare(flow.count, 34)
            compare(flow.currentIndex, 0)
            flow.step(-1, true)
            tryCompare(flow, "currentIndex", 33)
            flow.defaultPress(flow.currentIndex)
            compare(series.signalArguments[0][0].requestedVolumeNumber, 34)
            flow.selectIndex(0, true)
        }

        function test_bookendsOpenTheFirstAndLastVolume() {
            const openings = findChild(world, "animeUniverseOpenings")
            openings.coverRequested("start")
            openings.coverRequested("end")
            compare(series.signalArguments[0][0].requestedVolumeNumber, 1)
            compare(series.signalArguments[1][0].requestedVolumeNumber, 34)
        }

        function test_compactWidthKeepsEverySectionReachable() {
            const width = harness.width
            try {
                harness.width = 420
                tryCompare(world, "compact", true)
                const info = findChild(world, "animeUniverseInformationSection")
                world.revealSection(info)
                const note = findChild(info, "universeAuthorNote")
                verify(note.width <= info.width + 1)
                const quote = findChild(info, "universeAuthorQuote")
                verify(quote.text.indexOf("merciless") >= 0)
                const flow = findChild(world, "animeUniverseMangaFlow")
                verify(flow.width <= findChild(world, "animeUniverseMangaSection").width + 1)
            } finally {
                harness.width = width
            }
        }

        function test_wheelGlidesLikeTheMainWorlds() {
            const page = findChild(world, "animeUniverseScroll")
            page.contentY = 0
            // one ordinary notch on the page's edge, clear of the Cover Flow's sideways wheel
            mouseWheel(page, page.width - 4, page.height / 2, 0, -120)
            // the glide lands the whole ~168 px notch over a few frames, not Qt's short nudge
            tryVerify(() => page.contentY > 150, 2000, "one notch glides ~168 px")
            page.contentY = 0
        }

        function test_keyboardScrollsLikeTheMainWorlds() {
            const page = findChild(world, "animeUniverseScroll")
            page.contentY = 0
            world.forceActiveFocus()
            world.takeKeyboardFocus()
            keyClick(Qt.Key_PageDown)
            tryVerify(() => page.contentY > page.height * 0.6, 2000, "PageDown glides most of a screen")
            // the page is far deeper than the wheel backlog cap; End and Home still arrive
            keyClick(Qt.Key_End)
            tryVerify(() => page.contentY >= page.contentHeight - page.height - 2, 3000, "End reaches the bottom")
            keyClick(Qt.Key_Home)
            tryVerify(() => page.contentY <= 1, 3000, "Home returns to the top")
            keyClick(Qt.Key_Down)
            wait(400)
            verify(page.contentY > 0 || world.Window.window.activeFocusItem !== findChild(world, "animeUniverseBack"),
                   "Down from the top moves the page or the focus")
            page.contentY = 0
        }

        function test_manifestoWidgetsAndExactRoutes() {
            const rack = findChild(world, "animeUniverseSoundtrackRack")
            verify(rack && !rack.divided)
            const tv = findChild(world, "animeUniverseAlbumTab_0")
            const film = findChild(world, "animeUniverseAlbumTab_1")
            verify(tv && film)
            compare(tv.accessibleName, "TV scores")
            compare(film.accessibleName, "Film releases")
            compare(rack.entries.length, 6)
            film.triggered()
            compare(rack.entries.map(e => e.id), ["MPREb_8s2BNWNWYo8"])
            rack.itemRequested(rack.entries[0])
            compare(audio.signalArguments[0][0].browseId, "MPREb_8s2BNWNWYo8")
            tv.triggered()
            compare(rack.entries.length, 6)
            const shows = findChild(world, "animeUniverseReel_spinoff-shows")
            verify(shows && shows.catalogueMode)
            compare(shows.stills.map(w => w.id), ["tt4906830", "tt4573582"])
            verify(!findChild(world, "animeUniverseRow_spinoff-shows"))
            for (const frame of shows.stills) shows.frameRequested(frame)
            compare(watch.signalArguments[0][0].id, "tt4906830")
            compare(watch.signalArguments[1][0].id, "tt4573582")
            const caseWidget = findChild(world, "animeUniverseBookcase_0")
            verify(caseWidget && caseWidget.visible)
            compare(caseWidget.books.map(w => w.id),
                ["1445076075", "1445076821", "1445077293", "1445077738"])
            verify(!findChild(world, "animeUniverseRow_novels"))
            const ending = findChild(world, "animeUniverseEndings")
            compare(String(ending.endCover), "")
            verify(!findChild(ending, "universeThemeBookend_end").visible)
            verify(!findChild(world, "universeAuthorPortrait").visible)
        }

        function test_seeAllListsTheWholeRow() {
            const row = findChild(world, "animeUniverseRow_spinoffs")
            verify(row !== null)
            row.seeAllRequested(row.seeAllPin)
            const seeAll = findChild(world, "animeUniverseSeeAll")
            tryVerify(() => seeAll !== null || findChild(world, "animeUniverseSeeAll") !== null)
            const shelf = findChild(world, "animeUniverseSeeAll")
            compare(shelf.items.length, 2)
            const wall = findChild(shelf, "universeSeeAllPosterWall")
            const search = findChild(shelf, "universeSeeAllSearch")
            compare(wall.items.map(item => item.title), row.seeAllPin.items.map(item => item.title))
            search.text = "No such title"
            tryCompare(wall, "count", 0)
            search.clear()
            tryCompare(wall, "count", 2)
            verify(world.requestEscape())
        }
    }
}
