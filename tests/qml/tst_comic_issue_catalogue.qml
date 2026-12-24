import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/LocgApi.js" as League

Item {
    width: 390
    height: 1100
    House.ComicIssueCatalogue {
        id: catalogue
        anchors.fill: parent
        seriesKey: ""
        seriesTitle: "Shared title"
        leagueId: "locg:123"
    }
    Component { id: spy; SignalSpy { target: catalogue } }
    component Service: QtObject {
        property string state: "none"
        property string cancelled: ""
        signal progress(string id, real done, real total)
        signal finished(string id)
        signal failed(string id, string reason)
        signal removed(string id)
        function statusOf(id) { return {state: state, done: 0, total: 0} }
        function cancelDownload(id) { cancelled += id }
    }
    Service { id: shelf }
    Service { id: fetcher }
    TestCase {
        name: "ComicIssueCatalogue"
        when: windowShown
        function rowNamed(id) { return findChild(catalogue, "mangaChapterRow_" + id) }
        function test_issuesLeadInReadingOrder() {
            catalogue.seriesKey = "gcd:order"
            catalogue.issues = [{id:"locg:1", title:"Hulk #1", date:"Jun 6th, 2018", cover:""},
                                {id:"locg:2", title:"Hulk #2"}, {id:"locg:0", title:"Hulk #0"}]
            catalogue.editions = [{id:"book", name:"Omnibus", group:"Omnibus", edition:{}}]
            compare(catalogue.chapterMode, true)
            compare(catalogue.rows.map(row => row.name), ["Issue #1", "Issue #2", "Issue #0"])
            tryVerify(() => rowNamed("locg:1") && rowNamed("locg:0"))
            verify(rowNamed("locg:1").mapToItem(catalogue, 0, 0).y < rowNamed("locg:0").mapToItem(catalogue, 0, 0).y)
            const read = createTemporaryObject(spy, catalogue, {signalName: "readRequested"})
            findChild(catalogue, "mangaChapterRead_locg:2").triggered()
            compare(read.signalArguments[0][0].issue.title, "Hulk #2")
            findChild(catalogue, "mangaModeTankoban").triggered()
            tryVerify(() => rowNamed("book"))
            catalogue.selectMode(true)
            catalogue.editions = []
        }
        function test_downloadStates() {
            catalogue.seriesKey = "gcd:download"
            catalogue.library = shelf
            catalogue.issueDownloader = fetcher
            catalogue.issues = [{id:"locg:1", title:"Hulk #1"}]
            tryVerify(() => rowNamed("locg:1"))
            const ask = createTemporaryObject(spy, catalogue, {signalName: "downloadRequested"})
            const button = findChild(catalogue, "mangaChapterDownload_locg:1")
            button.triggered()
            compare(ask.count, 1)
            fetcher.progress("locg:1", 5, 20)
            verify(rowNamed("locg:1").accessibleDescription.includes("25%"))
            shelf.progress("locg:1", 3e9, 6e9)                     // an omnibus counts past an int
            verify(rowNamed("locg:1").accessibleDescription.includes("50%"))
            shelf.state = "downloading"
            button.triggered()
            compare(shelf.cancelled + fetcher.cancelled, "locg:1locg:1")
            shelf.state = "done"
            shelf.finished("locg:1")
            compare(button.label, "Remove download of Issue #1")
            shelf.state = "none"
            catalogue.library = null
            catalogue.issueDownloader = null
        }
        function test_matchRunByYear() {
            const hits = [1990, 2010].map(function(year) {
                return '<li><div class="title color-primary"><a href="/comics/series/' + year
                    + '/run">Shared title</a></div><div class="copy-really-small">'
                    + '<span class="">Image Comics</span><span class="">' + year + '</span></div></li>'
            }).join("")
            const original = League.fetchFn
            const requests = []
            League.fetchFn = function(url, done) {
                requests.push(url)
                done(JSON.stringify({count: url.includes("series_id=") ? 0 : 2,
                                     list: url.includes("series_id=") ? "" : hits}))
            }
            try {
                catalogue.seriesKey = "gcd:match"
                catalogue.leagueId = ""
                catalogue.lookupRun = function() { return {title: "Shared title", publisher: "Image"} }
                catalogue.selectMode(true)
                compare(requests.length, 1)
                compare(catalogue.issues.length, 0)
                catalogue.seriesKey = "gcd:exact"
                catalogue.lookupRun = function() { return {title: "Shared title", publisher: "Image", year: 2010} }
                catalogue.selectMode(true)
                compare(requests[1], League.seriesUrl("locg:2010"))
                compare(catalogue.issues.length, 0)
                verify(!catalogue.retryable)
            } finally {
                catalogue.lookupRun = null
                League.fetchFn = original
            }
        }
        function test_switchAndStaleReply() {
            catalogue.seriesKey = "gcd:1"
            catalogue.leagueId = "locg:123"
            const original = League.fetchFn
            const pending = []
            League.fetchFn = function(url, done) { pending.push(done) }
            try {
                const chapter = findChild(catalogue, "mangaModeChapter")
                const editions = findChild(catalogue, "mangaModeTankoban")
                verify(chapter && editions)
                compare(catalogue.chapterMode, true)
                chapter.forceActiveFocus()
                keyClick(Qt.Key_Return)
                compare(catalogue.chapterMode, true)
                tryVerify(() => pending.length === 1)
                catalogue.seriesKey = "gcd:2"
                catalogue.leagueId = "locg:456"
                compare(catalogue.chapterMode, true)
                const issue = '<li class="issue" data-comic="21"><div class="title color-primary"><a>Shared title #1</a></div></li>'
                pending.shift()(JSON.stringify({count: 1, list: issue}))
                compare(catalogue.issues.length, 0)
                mouseClick(chapter)
                tryVerify(() => pending.length === 1)
                pending.shift()(null)
                verify(catalogue.retryable)
                catalogue.load()
                pending.shift()(JSON.stringify({count: 1, list: issue}))
                compare(catalogue.issues.length, 1)
                compare(catalogue.issues[0].id, "locg:21")
                editions.forceActiveFocus()
                keyClick(Qt.Key_Return)
                compare(catalogue.chapterMode, false)
                mouseClick(chapter)
                compare(catalogue.issues.length, 1)
                compare(pending.length, 0)
            } finally {
                League.fetchFn = original
            }
        }
    }
}
