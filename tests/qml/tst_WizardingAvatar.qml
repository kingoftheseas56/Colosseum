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
        universeName: "Avatar: The Last Airbender"
        reducedMotion: true
        musicAvailable: true
    }
    SignalSpy { id: screen; target: world; signalName: "watchRequested" }
    SignalSpy { id: book; target: world; signalName: "bookRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    Component { id: imageProbe; Image { asynchronous: false } }

    TestCase {
        name: "WizardingAvatar"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            tryVerify(() => Math.abs(section.mapToItem(world, 0, 0).y - world.sectionOffset) < 2)
        }

        function init() { screen.clear(); book.clear(); audio.clear(); comic.clear() }

        function test_rosterAndSectionOrder() {
            const entry = Roster.worldRoster().find(w => w.name === world.universeName)
            verify(!!entry && entry.page === "wizarding")
            verify(!Roster.archive.some(w => w.name === world.universeName))
            const ids = ["Television", "Films", "LiveAction", "Comics", "Novels", "Audiobooks"]
            let previous = -1
            for (const id of ids) {
                const section = findChild(world, "wizarding" + id + "Section")
                verify(!!section && section.visible, id)
                verify(section.y > previous, id)
                previous = section.y
            }
        }

        function test_companionWorksHaveSpecificHeaders() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            verify(!!findChild(sidebar, "wizardingIndexRow_behindTheScenesAction"))
            verify(!findChild(sidebar, "wizardingIndexRow_beyondAction"))
            verify(!findChild(world, "wizardingBeyondSection").visible)
            const novels = findChild(world, "wizardingNovelsSection")
            const comics = findChild(world, "wizardingComicsSection")
            const docs = findChild(world, "wizardingBehindTheScenesSection")
            verify(!!docs && docs.visible)
            visitSection("Novels")
            visitSection("Comics")
            // Review log L46, L49; Claude handoff L34: book groups live in one library.
            const library = findChild(novels, "universeLibrary")
            verify(library && library.visible)
            const lostScrolls = world.libraryCategories.find(category => category.title === "The Lost Scrolls")
            verify(!!lostScrolls)
            compare(lostScrolls.books.map(book => book.id),
                    ["679748378", "679751924", "679751992", "679751919"])
            verify(!findChild(novels, "wizardingRow_lost-scrolls"))
            verify(!!findChild(comics, "wizardingRow_adaptation-comics"))
        }

        function test_behindTheScenesDoubleFeatureOpensBothDocumentaries() {
            visitSection("BehindTheScenes")
            const docs = findChild(world, "wizardingBehindTheScenesSection")
            const bill = findChild(docs, "wizardingDocumentaryBill_behind-the-scenes")
            verify(bill && bill.visible)
            compare(bill.billTitle, "Behind the Scenes")
            verify(!findChild(docs, "wizardingRow_behind-the-scenes"))
            const ids = ["tt1900832", "tt1828167"]
            compare(bill.films.map(film => film.id), ids)
            for (const [index, id] of ids.entries()) {
                const half = findChild(bill, "universeLiveFilm_" + id)
                verify(half && half.visible)
                half.forceActiveFocus()
                keyClick(Qt.Key_Return)
                compare(screen.count, index + 1)
                compare(screen.signalArguments[index][0].canonicalSourceId, id)
                compare(screen.signalArguments[index][0].type, "movie")
            }
        }

        function test_seasonRoutesKeepParentIds() {
            verify(world.episodeGroups.length >= 2)
            compare(world.episodeGroups[0].items.length, 3)
            compare(world.episodeGroups[1].items.length, 4)
            for (const [g, i, id] of [[0, 1, "tt0417299"], [1, 3, "tt1695360"]]) {
                const item = world.episodeGroups[g].items[i]
                world.activate(item)
                const emitted = screen.signalArguments[g][0]
                compare(emitted.id, id)
                compare(emitted.type, "series")
                compare(emitted.requestedSeason, i + 1)
            }
        }

        function test_animatedFilmAndLiveActionNeverMix() {
            verify(world.screenGroups.length > 0)
            compare(world.films.map(i => i.id), ["tt18259538"])
            compare(world.liveActionGroups.length, 2)
            verify(world.liveActionGroups[0].items.every(i => i.seriesId === "tt9018736"))
            compare(world.liveActionGroups[1].items[0].id, "tt0938283")
            world.activate(world.liveActionGroups[0].items[0])
            compare(screen.signalArguments[0][0].id, "tt9018736")
            world.activate(world.films[0])
            compare(screen.signalArguments[1][0].id, "tt18259538")
        }

        function test_nativeComicsAndSeeAll() {
            visitSection("Comics")
            verify(world.comics !== null)
            verify(world.comics.rows.length >= 2)
            compare(world.comicFanGroups.map(group => group.key), ["aang-comics", "korra-comics"])
            const fan = findChild(world, "wizardingComicGroup_aang-comics")
            verify(!!fan && fan.visible)
            fan.triggered()
            verify(world.openShelf !== null)
            compare(world.openShelf.items.length, 3)
            world.activate(world.openShelf.items[0])
            compare(comic.signalArguments[0][0].gcdId, 92636)
            compare(comic.signalArguments[0][0].nativeCatalogueOnly, true)
            verify(comic.signalArguments[0][0].issueIds.length > 0)
            world.closeOverlay()
            compare(world.openShelf, null)
        }

        function test_bookAndRecordingPins() {
            verify(world.books.length > 0)
            compare(world.books[0].id, "1434542033")
            world.activate(world.books[0])
            compare(book.signalArguments[0][0].appleId, "1434542033")
            verify(!world.books.some(i => i.id === "6815300293"))
            world.narrator = 0
            compare(world.narration.name, "Maya Aoki Tuttle")
            verify(world.narrated.length > 0)
            world.activate(world.narrated[0])
            compare(audio.signalArguments[0][0].recordingId, "maya-aoki-tuttle-2024")
            world.stepNarrator(1)
            compare(world.narration.name, "Nancy Wu")
            world.activate(world.narrated[0])
            compare(audio.signalArguments[1][0].workId, "avatar-the-last-airbender-the-rise-of-kyoshi")
            compare(audio.signalArguments[1][0].recordingId, "nancy-wu-2020")
        }

        function test_sidebarKeyboardAndSeasonActivation() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const index = findChild(sidebar, "wizardingIndexRow_televisionAction")
            verify(!!index && index.visible)
            index.forceActiveFocus()
            keyClick(Qt.Key_Return)
            const section = findChild(world, "wizardingTelevisionSection")
            const korra = findChild(section, "wizardingFilmSeries_1")
            verify(!!korra && korra.visible)
            mouseClick(korra, korra.width / 2, korra.height / 2)
            const wall = findChild(section, "wizardingCinemaStage")
            wall.forceActiveFocus()
            keyClick(Qt.Key_Right)
            keyClick(Qt.Key_Return)
            compare(screen.count, 1)
            compare(screen.signalArguments[0][0].id, "tt1695360")
            compare(screen.signalArguments[0][0].requestedSeason, 2)
        }

        function test_verifiedAlbumsUseBrowseIdsAndFeaturedUsesVideo() {
            compare(world.albumGroups.map(g => g.items.length), [3, 1, 2, 2])
            const section = findChild(world, "wizardingSoundtracksSection")
            visitSection("Soundtracks")
            const tab = findChild(section, "wizardingAlbumSeries_2")
            mouseClick(tab, tab.width / 2, tab.height / 2)
            const rack = findChild(section, "wizardingSoundtrackRack")
            compare(rack.entries[0].browseId, "MPREb_SBEVwdiKioC")
            rack.itemRequested(rack.entries[0])
            compare(audio.signalArguments[0][0].browseId, "MPREb_SBEVwdiKioC")
            compare(world.feature.trailer, "nhdh962_ee0")
        }

        function test_creditsSplitOriginalSeriesFromCatalogue() {
            visitSection("Information")
            const show = findChild(world, "scenicOriginalShow")
            const catalogue = findChild(world, "scenicCatalogue")
            verify(!!show && !!catalogue)
            verify(show.y < catalogue.y)
            tryVerify(() => Math.abs(show.mapToItem(world, 0, 0).y - world.sectionOffset) < 2)
            tryCompare(findChild(show, "scenicCreditArtwork"), "status", Image.Ready)
            tryCompare(findChild(catalogue, "scenicCreditArtwork"), "status", Image.Ready)
            verify(!findChild(world, "filmCreditPeople").visible)
            verify(!findChild(world, "filmCreditMetadata").visible)
            const groups = world.informationData.filmPeople
            verify(groups.find(g => g.role === "Executive Producers").name.includes("Michael Dante DiMartino"))
            verify(groups.some(g => g.name.includes("Nickelodeon")))
            verify(groups.some(g => g.name.includes("Aaron Ehasz")))
            const mark = findChild(catalogue, "scenicMarker_4")
            verify(!!mark)
            tryCompare(mark, "status", Image.Ready)
        }

        function test_localArtworkAndMetadata() {
            verify(world.episodes.length > 0)
            const entries = world.episodes.concat(world.films, world.liveAction, world.books, world.comicWorks,
                world.albums, world.recordings, ...world.bookShelves.map(s => s.items), ...world.behindTheScenesShelves.map(s => s.items))
            verify(entries.filter(i => !!i.cover).length >= 16)
            for (const entry of entries) {
                if (!entry.cover) continue
                verify(String(entry.cover).startsWith("file:"), entry.title)
                const probe = createTemporaryObject(imageProbe, world, { source: entry.cover })
                compare(probe.status, Image.Ready, entry.title)
                probe.destroy()
            }
            verify(world.filmCredits)
            verify(world.informationData.filmPeople.some(p => p.name.includes("Bryan Konietzko")))
            verify(world.informationCatalogues.every(p => !!p.mark))
        }
    }
}
