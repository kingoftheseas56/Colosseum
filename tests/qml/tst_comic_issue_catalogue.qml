import QtQuick
import QtTest
import "../../qml" as House
import "../../qml/LocgApi.js" as League

Item {
    width: 390
    height: 680
    House.ComicIssueCatalogue {
        id: catalogue
        width: parent.width
        seriesKey: "gcd:1"
        seriesTitle: "Shared title"
        leagueId: "locg:123"
    }
    TestCase {
        name: "ComicIssueCatalogue"
        when: windowShown
        function test_issuePaging() {
            catalogue.seriesKey = "gcd:paging"
            catalogue.issues = Array.from({length: 21}, (_, i) => ({
                id: "locg:" + i, title: "Issue #" + (i + 1), date: "", cover: ""
            }))
            catalogue.selectMode(true)
            const next = findChild(catalogue, "comicIssuesNextPage")
            const previous = findChild(catalogue, "comicIssuesPreviousPage")
            verify(next && previous)
            compare(previous.enabled, false)
            verify(waitForRendering(next))
            mouseClick(next)
            compare(catalogue.pageIndex, 1)
            compare(next.enabled, false)
            previous.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(catalogue.pageIndex, 0)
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
                const chapter = findChild(catalogue, "comicModeChapter")
                const editions = findChild(catalogue, "comicModeTankoban")
                verify(chapter && editions)
                compare(catalogue.chapterMode, false)
                chapter.forceActiveFocus()
                keyClick(Qt.Key_Return)
                compare(catalogue.chapterMode, true)
                compare(pending.length, 1)
                catalogue.seriesKey = "gcd:2"
                catalogue.leagueId = "locg:456"
                compare(catalogue.chapterMode, false)
                const issue = '<li class="issue" data-comic="21"><div class="title color-primary"><a>Shared title #1</a></div></li>'
                pending.shift()(JSON.stringify({count: 1, list: issue}))
                compare(catalogue.issues.length, 0)
                mouseClick(chapter)
                compare(pending.length, 1)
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
