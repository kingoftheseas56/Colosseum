import QtQuick
import QtTest
import "../../qml" as Colosseum
import "../../qml/Universes.js" as Universes

Item {
    width: 1280
    height: 720

    Colosseum.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "The Witcher"
        reducedMotion: true
    }

    Image { id: artworkProbe; visible: false }
    SignalSpy { id: bookSignal; target: world; signalName: "bookRequested" }
    SignalSpy { id: watchSignal; target: world; signalName: "watchRequested" }
    SignalSpy { id: audioSignal; target: world; signalName: "audioRequested" }

    TestCase {
        name: "WizardingWitcher"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const scroll = findChild(world, "wizardingScroll")
            tryVerify(() => Math.abs(scroll.contentY - Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                section.mapToItem(scroll.contentItem, 0, 0).y - world.sectionOffset))) < 2)
        }

        function test_rosterAndOrder() {
            const entry = Universes.universes.find(item => item.name === "The Witcher")
            verify(entry)
            compare(entry.standardPage, "wizarding")
            verify(!entry.sagaGrid && !entry.sagaBranches && !entry.archived)
            const index = findChild(world, "wizardingIndexSidebar")
            verify(index)
            compare(index.rows.map(row => row.key),
                ["novels", "television", "seriesCarousel", "doubleBill", "soundtracks",
                 "audiobooks", "seriesReels", "featured"])
            compare(world.libraryCategories.map(group => group.title),
                ["The short stories", "The five-novel saga", "Standalone novels"])
            compare(world.libraryCategories.map(group => group.books.length), [3, 5, 2])
        }

        function assertScreenRoutes(works) {
            for (const work of works) {
                watchSignal.clear()
                world.activate(work)
                compare(watchSignal.count, 1)
                const route = watchSignal.signalArguments[0][0]
                compare(route.id, work.seriesId || work.id)
                compare(route.type, work.type)
                compare(route.requestedSeason, work.requestedSeason)
            }
        }

        function test_screenTiersAndRoutes() {
            compare(world.episodes.map(entry => entry.requestedSeason), [1, 2, 3, 4])
            verify(world.episodes.every(entry => entry.seriesId === "tt5180504"))
            compare(world.seriesSlides.map(entry => entry.id), ["tt12785720"])
            verify(world.seriesSlides[0].qualifiedArt)
            visitSection("TwoTitle")
            const first = findChild(world, "wizardingTwoTitleBill")
            const second = findChild(world, "wizardingTwoTitleBill_1")
            verify(first && second)
            compare(first.films.map(entry => entry.id), ["tt11657662", "tt15495150"])
            compare(second.films.map(entry => entry.id), ["tt0300657", "tt1070742"])
            compare(world.seriesReels[0].items.map(entry => entry.id),
                ["tt28283547", "tt12987838", "tt16464142", "tt29102636", "tt30151281",
                 "tt12748032", "tt16740216", "tt43611390", "tt16477820"])
            for (const bill of [first, second]) {
                for (const work of bill.films) {
                    watchSignal.clear()
                    bill.filmRequested(work)
                    compare(watchSignal.count, 1)
                    compare(watchSignal.signalArguments[0][0].id, work.id)
                }
            }
            assertScreenRoutes(world.episodes.concat(world.seriesSlides, world.seriesReels[0].items))
            compare(world.feature.trailer, "HK9dU6JIroU")
        }

        function test_bookAudioAndAlbumRoutes() {
            for (const item of world.books) {
                bookSignal.clear()
                world.activate(item)
                compare(bookSignal.count, 1)
                compare(bookSignal.signalArguments[0][0].id, item.id)
            }
            compare(world.books.slice(0, 3).map(item => item.id), ["357656721", "6804578704", "985290686"])
            compare(world.editions.length, 4)
            compare(world.recordings.length, 33)
            compare(new Set(world.recordings.map(item => item.id)).size, 33)
            for (let i = 0; i < world.editions.length; ++i) {
                world.pickAudioGroup(i)
                verify(world.displayedRecordings.length > 0)
                verify(world.displayedRecordings.every(item => item.editionKeys.includes(world.editions[i].key)))
            }
            compare(world.soundtrackGroups.map(group => group.title),
                ["The Witcher", "Blood Origin", "Animated Films", "The Rats", "The Hexer"])
            compare(world.albums.length, 9)
            for (const item of world.recordings.concat(world.albums)) {
                audioSignal.clear()
                world.activate(item)
                compare(audioSignal.count, 1)
                const route = audioSignal.signalArguments[0][0]
                if (item.medium === "audiobook") {
                    compare(route.workId, item.workId)
                    compare(route.recordingId, item.recordingId)
                } else {
                    compare(route.browseId, item.id)
                    verify(!route.videoId)
                }
            }
        }

        function test_bundledArtworkDecodes() {
            const paths = world.books.concat(world.episodes, world.seriesSlides, world.recordings, world.albums,
                world.screenDoubleBills.reduce((items, bill) => items.concat(bill.items), []), world.seriesReels[0].items)
                .reduce((urls, item) => urls.concat(item.cover, item.art), []).filter(Boolean)
            paths.push(world.sagaAsset(world.feature.cover))
            for (const path of new Set(paths)) {
                verify(String(path).startsWith("file:"), String(path))
                artworkProbe.source = path
                tryCompare(artworkProbe, "status", Image.Ready, 2000)
            }
        }
    }
}
