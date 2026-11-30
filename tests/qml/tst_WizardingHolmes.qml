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
        function test_screenAndScoreGroups() {
            compare(world.screenGroups.map(g => g.title), ["Granada", "BBC Sherlock", "Guy Ritchie"])
            compare(world.albumGroups.map(g => g.title), world.screenGroups.map(g => g.title))
            compare(world.albumGroups.map(g => g.items.length), [1,5,2])
            for (const [group, id, type] of [[0,"tt0086661","series"],[1,"tt1475582","series"],[2,"tt0988045","movie"]]) {
                const item = world.screenGroups[group].items[0]
                world.activate(item)
                compare(screen.signalArguments[group][0].id, id)
                compare(screen.signalArguments[group][0].type, type)
            }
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
            verify(world.shelves.find(s => s.key === "radio-dramas").items.length > 0)
            const comicShelf = world.shelves.find(s => s.key === "comics")
            verify(comicShelf.items.length > 0)
            verify(comicShelf.items.every(e => e.nativeCatalogueOnly && e.issueIds.length))
            world.activate(comicShelf.items[0])
            compare(comic.signalArguments[0][0].gcdId, 36141)
        }
        function test_nativeOnlyComicDoesNotOfferBrowserAction() {
            const work = world.shelves.find(s => s.key === "comics").items[0]
            const issue = work.issueIds[0]
            const detail = createTemporaryObject(comicDetail, harness, {
                width: 1280, height: 720, seriesTitle: work.title, packSeriesId: work.id, gcdId: work.gcdId,
                poster: work.cover,
                bakedReleases: [{ id: "gcd:" + issue.id, name: issue.title,
                    catalogueUrl: "https://www.comics.org/issue/" + issue.id + "/",
                    collection: false, nativeCatalogueOnly: work.nativeCatalogueOnly }]
            })
            verify(!!detail)
            const action = () => findChild(detail, "comicReadAction_gcd:" + issue.id)
            tryVerify(() => !!action())
            compare(action().visible, false)
            const row = findChild(detail, "comicReleaseRow_gcd:" + issue.id)
            verify(!!row && row.visible)
        }
        function test_localArtDecodes() {
            const entries = world.books.concat(world.films,world.albums,world.recordings,
                ...world.shelves.map(s => s.items))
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
