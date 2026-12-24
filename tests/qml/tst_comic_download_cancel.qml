// The Sources picker: search order, picking, cancelling, opening. Rows are in tst_comic_issue_catalogue.
import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/ComicsApi.js" as ComicApi

TestCase {
    id: testCase
    name: "ComicDownloadCancel"
    when: windowShown

    Window {
        id: host
        visible: true
        width: 1185
        height: 792
        property bool androidHost: true
        property bool narrowPortrait: false
    }
    QtObject {
        id: api
        property string state: "downloading"
        property int cancels: 0
        property string cancelledId: ""
        signal progress(string issueId, double done, double total)
        signal finished(string issueId)
        signal failed(string issueId, string reason)
        signal removed(string issueId)
        function statusOf(id) { return {state: state, done: 10, total: 100} }
        function cancelDownload(id) { cancels++; cancelledId = id }
        property int deletions: 0
        function deleteIssue(id) { deletions++; return {success: true} }
        property string picked: ""
        function downloadIssue(id, url, series, title, edition, bytes) { picked = id + "|" + url }
        function searchTorrentSources() {}
        function searchTorrentSourcesQuery() {}
        function cancelTorrentSourceSearch() {}
        function downloadTorrentEdition() {}
    }
    Component { id: pickerComponent; App.ComicTorrentSourcesPage {} }
    Component { id: spyComponent; SignalSpy {} }

    function byName(root, name) {
        if (root.objectName === name) return root
        for (const child of root.children || []) {
            const found = byName(child, name)
            if (found) return found
        }
        return null
    }

    function init() {
        host.narrowPortrait = false
        api.picked = ""; api.state = "downloading"; api.cancels = 0; api.cancelledId = ""
    }

    function test_catalogue_records_preserve_issues_and_downloads() {
        const title = "The Lightning Thief (The Graphic Novel)"
        const rows = ["1253869", "1856849", "1552424", "1799807", "2447424"].map(id =>
            ({ id: "gcd:" + id, name: title, catalogueUrl: "https://www.comics.org/issue/" + id + "/" }))
        rows.push({id: "gcd:other", name: title + " #2", catalogueUrl: "https://www.comics.org/issue/2/"},
                  {id: "post", name: title, url: "https://getcomics.org/post/"})
        const grouped = ComicApi.catalogueRows(rows, title)
        compare(grouped.map(r => r.id), ["gcd:1253869", "gcd:other", "post"])
        compare(grouped[0].references.length, 5)
        compare(ComicApi.releaseQuery("Series", "#2"), "Series #2")
    }

    function test_catalogue_search_order_and_stale_results() {
        const calls = [], cancelled = []
        const bridge = {
            search: function(site, query, world, callback) {
                calls.push({site, query, world, callback})
                return calls.length
            },
            cancel: function(id) { cancelled.push(id) }
        }
        const sheet = createTemporaryObject(pickerComponent, host.contentItem, {comicsApi: api, siteBridge: bridge})
        const title = "The Lightning Thief (The Graphic Novel)"
        const edition = {issueId: "gcd:1253869", seriesId: "gcd:1253869", seriesTitle: title, editionTitle: title}
        sheet.show(edition)
        compare(calls[0].site, "getcomics")
        compare(calls[0].world, "tankoban")
        compare(calls[0].query, "The Lightning Thief")
        sheet.queryText = "Percy Jackson"
        sheet.submitManualQuery()
        compare(cancelled, [1])
        compare(calls[1].query, "Percy Jackson")
        const post = {title: "Percy Jackson &#8211; The Lightning Thief", detailsUrl: "https://getcomics.org/other-comics/thief/"}
        calls[0].callback([post], "")
        compare(sheet.visibleRows.length, 0)
        sheet.applySources(edition.issueId, [{title: "torrent"}], true)
        calls[1].callback([post, post, {title: "wrong", detailsUrl: "https://www.comics.org/issue/1/"}], "")
        compare(sheet.visibleRows.map(r => r.title), ["Percy Jackson \u2013 The Lightning Thief", "torrent"])
        sheet.selectRow(sheet.visibleRows[0])
        compare(api.picked, edition.issueId + "|" + post.detailsUrl)
        sheet.show(edition)
        sheet.hide()
        calls[2].callback([post], "")
        compare(sheet.directRows.length, 0)
        sheet.extensionsRef = {tankorentGetComicsSelected: false}
        sheet.show(edition)
        compare(calls.length, 3)
    }

    function test_direct_first_and_search_only() {
        const sheet = createTemporaryObject(pickerComponent, host.contentItem, {comicsApi: api})
        const edition = {issueId: "issue", seriesId: "series", seriesTitle: "Title",
                         editionTitle: "Volume 1", postUrl: "https://getcomics.org/test/"}
        sheet.show(edition)
        compare(sheet.visibleRows.length, 1)
        sheet.applySources("issue", [{title: "alternative", confidence: "strong"}], true)
        compare(sheet.visibleRows[0].sourceName, "GetComics")
        compare(sheet.visibleRows[1].title, "alternative")
        sheet.applyFailure("issue", "offline")
        compare(sheet.visibleRows.length, 1)
        compare(api.picked, "")
        sheet.selectRow(sheet.visibleRows[0])
        compare(api.picked, "issue|" + edition.postUrl)
        verify(sheet.open)                                   // stays, the picked row shows progress
        compare(sheet.rowState(sheet.visibleRows[0]), "resolving")
        sheet.show({issueId: "other", seriesTitle: "Title", editionTitle: "Volume 2"})
        sheet.applySources("other", [{title: "torrent"}], true)
        compare(sheet.visibleRows.length, 1)
        compare(sheet.visibleRows[0].title, "torrent")
        sheet.extensionsRef = {tankorentGetComicsSelected: false}
        sheet.show(edition)
        compare(sheet.visibleRows.length, 0)
        sheet.hide()
    }

    function test_sources_row_cancels_opens_and_deletes() {
        const sheet = createTemporaryObject(pickerComponent, host.contentItem, {comicsApi: api})
        const opened = createTemporaryObject(spyComponent, sheet, {target: sheet, signalName: "openRequested"})
        const edition = {issueId: "issue", seriesId: "series", seriesTitle: "Title",
                         editionTitle: "Volume 1", postUrl: "https://getcomics.org/test/"}
        sheet.show(edition)
        const source = sheet.visibleRows[0]
        sheet.selectRow(source)
        api.progress("issue", 25, 100)
        compare(sheet.rowState(source), "downloading")
        compare(sheet.rowNote(source), "Downloading 25%")
        verify(sheet.issueBusy)
        sheet.cancelActive()
        compare(api.cancels, 1)
        compare(sheet.rowState(source), "")

        sheet.selectRow(source)
        api.finished("issue")
        compare(sheet.rowState(source), "done")
        sheet.deleteActive()
        compare(api.deletions, 1)
        compare(sheet.rowState(source), "")

        sheet.selectRow(source)
        api.finished("issue")
        sheet.selectRow(source)                               // a finished row opens
        compare(opened.count, 1)
        compare(opened.signalArguments[0][0], "issue")
        compare(opened.signalArguments[0][1], "Volume 1")
        verify(!sheet.open)
    }

    function test_picker_cancels_inspection_without_leaving_results() {
        host.width = 1185
        const page = createTemporaryObject(pickerComponent, host.contentItem, {comicsApi: api})
        page.show({issueId: "local-edition", seriesId: "local", seriesTitle: "Local", editionTitle: "Local edition"})
        page.applySources("local-edition", [{infoHash: "local", confidence: "strong"}], true)
        page.selectRow(page.rows[0])
        wait(20)
        const cancel = byName(page, "comicTorrentCancelInspection")
        verify(cancel !== null && cancel.visible, "Inspection offers an explicit Cancel")
        mouseClick(cancel, cancel.width / 2, cancel.height / 2)
        compare(api.cancels, 1)
        compare(api.cancelledId, "local-edition")
        compare(page.selectionState, "results")
        verify(page.open && !page.acquiring)
        compare(page.rows.length, 1)
        api.progress("local-edition", 10, 100)
        verify(page.open, "A stale progress tick after cancel does not close the picker")
        page.hide()
        compare(api.cancels, 1, "Closing after explicit cancel does not cancel twice")
    }
}
