// Cinematic Reading on both comic pages: asked for from an issue row, it plays downloads only.
import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/LocgApi.js" as League

Item {
    width: 1280
    height: 720
    component Shelf: QtObject {
        property var done: ({})
        property string asked: ""
        signal resolving(string id)
        signal progress(string id, real done, real total)
        signal finished(string id)
        signal failed(string id, string reason)
        signal removed(string id)
        function statusOf(id) { return {state: done[id] ? "done" : "none", done: 0, total: 0} }
        function localPages(id) { return done[id] ? [{index: 0, url: "file:///" + id + ".png"}] : [] }
        function downloadIssue(id) { asked = id }
        function startComicIssue(info) { asked = info.id; return true }
        function finish(id) { done = Object.assign({}, done, {[id]: true}); finished(id) }
    }
    QtObject {
        id: allSources
        property bool tankorentGetComicsSelected: true
        function installed() {
            return ["colosseum.well.indexers", "colosseum.well.tankoyomi-comics"].map(id => ({id: id, enabled: true}))
        }
    }
    QtObject {
        id: places
        property var saved: ({})
        property int revision: 0
        function get(kind, id) { return saved[kind + "|" + id] || ({}) }
        function record(entry) {}
        function recordSilent(entry) {}
    }
    Component { id: shelfMaker; Shelf {} }
    Component {
        id: western
        House.ComicSeries {
            anchors.fill: parent; seriesTitle: "Hulk"; extensionsRef: allSources; progressRef: places
            packSeriesId: "gcd:9"; poster: "file:///poster.png"
            bakedReleases: [{id: "2", name: "Hulk #2", url: "https://example.invalid/2", cover: "x", sizeMB: 1},
                            {id: "1", name: "Hulk #1", url: "https://example.invalid/1", cover: "x", sizeMB: 1}]
        }
    }
    Component {
        id: league
        House.ComicSeriesPage {
            anchors.fill: parent; seriesTitle: "Hulk"; extensionsRef: allSources; locgId: "locg:5"
            locgIssuesRaw: [{id: "locg:2", title: "Hulk #2"}, {id: "locg:1", title: "Hulk #1"}]
        }
    }
    TestCase {
        name: "ComicCinematic"
        when: windowShown
        property var fetch
        function initTestCase() { fetch = League.fetchFn; League.fetchFn = function() {} }
        function cleanupTestCase() { League.fetchFn = fetch }
        function player(page) {
            function look(item) {
                if (item.progressId !== undefined && item.leftToRight !== undefined) return item
                for (const child of item.children) { const hit = look(child); if (hit) return hit }
                return null
            }
            return look(page)
        }
        function release(page, id) { return page.releases.find(row => row.id === id) }

        function test_westernPage() {
            const shelf = createTemporaryObject(shelfMaker, this)
            shelf.done = {"1": true}
            const page = createTemporaryObject(western, parent, {comicsRef: shelf})
            page.readCinematic(release(page, "1"))
            verify(page.cinematic)
            const on = player(page)
            verify(on)
            compare(on.leftToRight, true)
            compare(on.progressId, "cinematic:gcd:9")
            compare(on.chapterHeading, "Issue #1")
            compare(String(on.volumeCover), "file:///1.png")
            compare(page.lanistaReader.visible, false)
            compare(page.lanistaReader.chapterId, "")
            compare(on.nextEntry.id, "2")

            // The next issue is not here: back to the list, and it plays here once it is.
            on.nextRequested("2")
            compare(page.openChapterId, "")
            compare(page.cinematic, false)
            compare(shelf.asked, "2")
            shelf.finish("2")
            compare(page.openChapterId, "2")
            verify(page.cinematic)

            // Read means the reader, even for the issue just played.
            page.openChapterId = ""
            findChild(page, "comicIssueCatalogue").readRequested({release: release(page, "2")})
            compare(page.openChapterId, "2")
            compare(page.cinematic, false)
            verify(page.lanistaReader.visible)
        }
        function test_readAfterAskingForCinematic() {
            const shelf = createTemporaryObject(shelfMaker, this)
            const page = createTemporaryObject(western, parent, {comicsRef: shelf})
            page.readCinematic(release(page, "1"))
            compare(page.openChapterId, "")
            findChild(page, "comicIssueCatalogue").readRequested({release: release(page, "1")})
            shelf.finish("1")
            compare(page.openChapterId, "1")
            compare(page.cinematic, false)
        }
        function test_resumedFromContinue() {
            places.saved = {"comic|cinematic:gcd:9": {sub: "Hulk #7", resume: {chapterId: "7", page: 1}}}
            const shelf = createTemporaryObject(shelfMaker, this)
            shelf.done = {"7": true}
            const page = createTemporaryObject(western, parent, {comicsRef: shelf})
            page.cinematic = true
            page.openChapterId = "7"
            compare(player(page).chapterLabel, "Hulk #7")
            const back = signalSpy.createObject(page, {target: page, signalName: "readerBackRequested"})
            page.requestReaderEscape()
            compare(back.count, 1)
            places.saved = {}
        }
        Component { id: signalSpy; SignalSpy {} }
        function test_leaguePage() {
            const shelf = createTemporaryObject(shelfMaker, this)
            const page = createTemporaryObject(league, parent, {issueLibrary: shelf, issueDownloader: shelf})
            const list = findChild(page, "comicIssueCatalogue")
            page.gcTag = "5"                      // what the online lookup would have settled on
            list.issues = [{id: "locg:1", title: "Hulk #1"}, {id: "locg:2", title: "Hulk #2"}]
            list.cinematicRequested(list.rowOf("locg:1"))
            compare(shelf.asked, "locg:1")
            compare(page.openChapterId, "")
            shelf.finish("locg:1")
            compare(page.openChapterId, "locg:1")
            verify(page.cinematic)
            compare(player(page).chapterHeading, "Issue #1")
            compare(player(page).progressId, "cinematic:gc:5")
            compare(player(page).nextEntry.id, "locg:2")
            page.openChapterId = ""
            list.readRequested(list.rowOf("locg:1"))
            compare(page.openChapterId, "locg:1")
            compare(page.cinematic, false)
        }
        function test_buttonOnIssuesOnly() {
            const page = createTemporaryObject(league, parent)
            const list = findChild(page, "comicIssueCatalogue")
            list.cinematicAvailable = true
            list.issues = [{id: "locg:1", title: "Hulk #1"}]
            list.editions = [{id: "book", name: "Omnibus", group: "", edition: {}}]
            let button
            tryVerify(() => button = findChild(page, "mangaChapterCinematic_locg:1"))
            verify(button.visible)
            const asked = signalSpy.createObject(page, {target: list, signalName: "cinematicRequested"})
            button.triggered()
            compare(asked.signalArguments[0][0].issue.title, "Hulk #1")
            list.selectMode(false)
            tryVerify(() => button = findChild(page, "mangaChapterCinematic_book"))
            compare(button.visible, false)
        }
    }
}
