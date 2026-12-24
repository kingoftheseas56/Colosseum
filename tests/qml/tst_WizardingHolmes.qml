import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/Universes.js" as Roster

Item {
    id: harness
    width: 1280
    height: 720
    House.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Sherlock Holmes"
        reducedMotion: true
        musicAvailable: true
    }
    SignalSpy { id: book; target: world; signalName: "bookRequested" }
    SignalSpy { id: screen; target: world; signalName: "watchRequested" }
    SignalSpy { id: audio; target: world; signalName: "audioRequested" }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }
    Component { id: imageProbe; Image { asynchronous: false } }
    Component { id: comicDetail; House.ComicSeries {} }
    TestCase {
        name: "WizardingHolmes"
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
        function init() { book.clear(); screen.clear(); audio.clear(); comic.clear() }
        function test_rosterAndBookFirstOrder() {
            const entry = Roster.worldRoster().find(w => w.name === "Sherlock Holmes")
            verify(!!entry && entry.page === "wizarding")
            verify(!Roster.archive.some(w => w.name === "Sherlock Holmes"))
            const novels = findChild(world, "wizardingNovelsSection")
            const films = findChild(world, "wizardingFilmsSection")
            verify(novels.visible && films.visible && novels.y < films.y)
            compare(world.books.map(b => b.id), ["395540660","395537209","1070877076","492292162","496782692",
                "395539542","501906639","498694520","807489521"])
            world.activate(world.books[0])
            compare(book.signalArguments[0][0].id, "395540660")
            compare(world.filmCredits, false)
        }
        // Hemanth 2026-12-01: one library holds the continuations; radio dramas live in the
        // audiobook rack; documentaries ride the reels; only BBC Sherlock gets the cinema wall.
        function test_namedSectionsReplaceCatchAll() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const keys = ["novels", "films", "seriesCarousel", "seriesReels", "audiobooks",
                          "comics", "soundtracks", "featured", "information"]
            verify(!findChild(sidebar, "wizardingIndexRow_beyondAction"))
            const labels = keys.map(key => {
                const action = findChild(sidebar, "wizardingIndexRow_" + key + "Action")
                verify(!!action, key)
                return action.accessibleName.replace(/^Row /, "")
            })
            compare(labels, ["Books", "Screen Adaptations", "Television Series",
                             "Films, Television & Documentaries", "Audiobooks", "Comics",
                             "Soundtracks", "Featured", "The Final Deduction"])
            visitSection("Information")
            const closing = findChild(world, "wizardingInformationHeading")
            verify(closing.visible)
            compare(closing.text, "The Final Deduction")
            const library = findChild(world, "universeLibrary")
            const titles = library.categories.map(c => c.title)
            verify(titles.some(t => t.indexOf("Andrew Lane") >= 0), "continuations sit in the one library")
            verify(titles.some(t => t.indexOf("Anthony Horowitz") >= 0), "continuations sit in the one library")
        }
        function test_closingSectionClaimsIndexWhenInView() {
            const sidebar = findChild(world, "wizardingIndexSidebar")
            const scroll = findChild(world, "wizardingScroll")
            const closing = findChild(world, "wizardingInformationSection")
            const top = closing.mapToItem(scroll.contentItem, 0, 0).y
            scroll.contentY = top - sidebar._readingInset - 12
            compare(sidebar.automationCurrentRow, "Featured")
            scroll.contentY = top - sidebar._readingInset + 12
            verify(scroll.contentY < scroll.contentHeight - scroll.height - world.sectionOffset)
            compare(sidebar.automationCurrentRow, "The Final Deduction")
            scroll.contentY = top - sidebar._readingInset - 12
            compare(sidebar.automationCurrentRow, "Featured")
            findChild(sidebar, "wizardingIndexRow_informationAction").triggered()
            tryCompare(sidebar, "automationCurrentRow", "The Final Deduction", 15000)
            scroll.contentY = scroll.contentHeight - scroll.height
            compare(sidebar.automationCurrentRow, "The Final Deduction")
            scroll.contentY = 0
        }
        function test_keyedAdaptationTabsRouteToTheatre() {
            compare(world.seriesReels.map(r => r.title), ["Guy Ritchie films", "Rathbone & Bruce films",
                "Enola Holmes films", "Television series & documentaries", "Animation & standalone films"])
            compare(world.seriesReels.map(r => r.items.length), [2, 13, 3, 6, 4])
            verify(world.seriesReels.every(r => r.items.length > 1), "no one-title reel")
            const firstIds = ["tt0988045", "tt0031448", "tt7846844", "tt7755494", "tt0088109"]
            for (let i = 0; i < firstIds.length; i++) {
                world.activate(world.seriesReels[i].items[0])
                compare(screen.signalArguments[i][0].id, firstIds[i])
            }
        }
        function test_screenAndScoreGroups() {
            // Only the Cumberbatch Sherlock earns the cinema wall (Hemanth 2026-12-01).
            compare(world.screenGroups.map(g => g.title), ["Sherlock"])
            compare(world.screenGroups[0].items.length, 4)
            compare(world.seriesSlides.map(s => s.id || s.seriesId), ["tt0086661", "tt2191671"])
            compare(world.albumGroups.map(g => g.title), ["Granada", "BBC Sherlock", "Guy Ritchie"])
            compare(world.albumGroups.map(g => g.items.length), [1,5,2])
            world.activate(world.screenGroups[0].items[0])
            compare(screen.signalArguments[0][0].type, "series")
            verify(String(screen.signalArguments[0][0].id).indexOf("tt1475582") === 0)
            visitSection("Soundtracks")
            const rack = findChild(world,"wizardingSoundtrackRack")
            const switcher = findChild(world,"wizardingAlbumSeries_2")
            verify(!!rack && !!switcher)
            switcher.triggered()
            compare(rack.entries.map(e => e.browseId), ["MPREb_cDh7XNoXfXz","MPREb_Ie05zEMDin7"])
            rack.itemRequested(rack.entries[0])
            compare(audio.signalArguments[0][0].browseId, "MPREb_cDh7XNoXfXz")
        }
        function test_narratorAndNativeCatalogueSignals() {
            world.narrator = 0
            compare(world.narrated.length, 9)
            verify(world.narrated.every(e => e.recordingId.startsWith("ben-werling-")))
            audio.clear()
            world.activate(world.narrated[0])
            compare(audio.signalArguments[0][0].workId, "a-study-in-scarlet-a-sherlock-holmes-mystery-unabridged")
            compare(audio.signalArguments[0][0].recordingId, "ben-werling-2023")
            verify(world.audioDramaShelves[0].items.length > 0)
            const comicShelf = world.comics.rows.find(s => s.key === "comic-series")
            verify(comicShelf.items.length > 0)
            verify(comicShelf.items.every(e => e.nativeCatalogueOnly && e.issueIds.length))
            world.activate(comicShelf.items[0])
            compare(comic.signalArguments[0][0].gcdId, 36141)
        }
        function test_catalogueComicOffersDownload() {
            const work = world.comics.rows.find(s => s.key === "comic-series").items[0]
            const issue = work.issueIds[0]
            const detail = createTemporaryObject(comicDetail, harness, {
                width: 1280, height: 720, seriesTitle: work.title, packSeriesId: work.id, gcdId: work.gcdId,
                poster: work.cover,
                bakedReleases: [{ id: "gcd:" + issue.id, name: issue.title,
                    catalogueUrl: "https://www.comics.org/issue/" + issue.id + "/",
                    collection: false, nativeCatalogueOnly: work.nativeCatalogueOnly }]
            })
            verify(!!detail)
            const action = () => findChild(detail, "mangaChapterRead_gcd:" + issue.id)
            tryVerify(() => !!action())
            compare(action().visible, true)
            const row = findChild(detail, "mangaChapterRow_gcd:" + issue.id)
            verify(!!row && row.visible)
            verify(findChild(detail, "mangaChapterDownload_gcd:" + issue.id).visible)
        }
        function test_localArtDecodes() {
            const entries = world.books.concat(world.films,world.albums,world.recordings,
                ...world.continuationGroups.concat(world.audioDramaShelves, world.audioCompanionShelves,
                world.scoreShelves, world.behindTheScenesShelves, world.comics.rows).map(s => s.items))
            for (const entry of entries) {
                verify(!!entry.id, entry.title)
                if (!entry.cover) continue
                verify(String(entry.cover).startsWith("file:"), entry.title)
                const p = createTemporaryObject(imageProbe,world,{source:entry.cover})
                compare(p.status,Image.Ready,entry.title)
                p.destroy()
            }
            verify(world.books.every(b => String(b.cover).startsWith("file:")))
            verify(world.films.every(b => String(b.cover).startsWith("file:")))
        }
    }
}
