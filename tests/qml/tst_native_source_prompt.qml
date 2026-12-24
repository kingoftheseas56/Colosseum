import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/ComicsApi.js" as ComicsApi

TestCase {
    id: suite
    name: "NativeSourcePrompt"
    when: windowShown
    Window { id: host; width: 1280; height: 800; visible: true }
    App.Theme { id: theme }
    QtObject {
        id: extensions
        property int revision: 0
        property var rows: []
        function installed() { return rows }
        function setRows(value) { rows = value; revision++ }
    }
    property var originalPoster
    QtObject {
        id: comics
        property int downloads: 0
        signal progress(string id, double done, double total)
        signal finished(string id)
        signal failed(string id, string reason)
        signal removed(string id)
        function statusOf(id) { return {state: "none", done: 0, total: 0} }
        function localPages(id) { return [] }
        function searchTorrentSources() {}
        function cancelTorrentSourceSearch() {}
        function downloadIssue(id, url, seriesId, title, label, bytes) { downloads++ }
    }
    Component { id: liveComponent; App.ComicSeries {} }
    Component { id: curatedComponent; App.ComicSeriesPage {} }
    SignalSpy { id: route; signalName: "openExtensionsRequested" }
    function initTestCase() {
        originalPoster = ComicsApi.posterFor
        ComicsApi.posterFor = function(query, done) { done(null) }
    }
    function cleanupTestCase() { ComicsApi.posterFor = originalPoster }
    function init() { extensions.setRows([]); route.clear(); comics.downloads = 0 }
    function test_gcd_download_opens_picker_data() {
        return [{tag: "external-record", nativeOnly: false}, {tag: "native-record", nativeOnly: true}]
    }
    function test_gcd_download_opens_picker(data) {
        extensions.setRows([{id: "colosseum.well.indexers", enabled: true}])
        const title = "The Lightning Thief (The Graphic Novel)"
        const item = createTemporaryObject(liveComponent, host.contentItem, {
            width: host.width, height: host.height, extensionsRef: extensions,
            seriesTitle: title, packSeriesId: "gcd:1253869", comicsRef: comics, progressRef: null,
            bakedReleases: ["1253869", "1856849"].map(id => ({
                id: "gcd:" + id, name: title, nativeCatalogueOnly: data.nativeOnly,
                catalogueUrl: "https://www.comics.org/issue/" + id + "/"
            }))
        })
        verify(item)
        compare(item.releases.length, 1)
        const button = findChild(item, "mangaChapterRead_gcd:1253869")
        tryVerify(() => button && button.visible)
        waitForRendering(item)
        verify(item.tankorentEnabled)
        mouseClick(button)
        const picker = findChild(item, "comicSourcesPicker")
        tryCompare(picker, "open", true, 500)
        compare(picker.context.issueId, "gcd:1253869")
        compare(picker.context.postUrl, "")
        compare(comics.downloads, 0)
        picker.hide()
    }
    function test_one_shot_searches_sources_by_name() {
        extensions.setRows([{id: "colosseum.well.indexers", enabled: true}])
        const item = createTemporaryObject(curatedComponent, host.contentItem, {
            width: host.width, height: host.height, extensionsRef: extensions, seriesTitle: "The Killing Joke"})
        const catalogue = findChild(item, "comicIssueCatalogue")
        const picker = findChild(item, "comicSourcesPicker")
        verify(catalogue && picker)
        item.locgIssuesRaw = [{id: "series:locg:1", title: "The Killing Joke"}]
        compare(catalogue.rows.map(row => row.name), ["The Killing Joke"])
        catalogue.readRequested(catalogue.rows[0])
        verify(picker.open)
        compare(picker.context.issueId, "series:locg:1")
        picker.hide()
        catalogue.issues = [{id: "locg:2", title: "The Killing Joke"}]
        catalogue.downloadRequested(catalogue.rows[0])
        verify(picker.open)
        compare(picker.context.issueId, "locg:2")
        picker.hide()
    }
    function test_catalogue_remains_when_download_extension_is_missing() {
        const item = createTemporaryObject(liveComponent, host.contentItem, {
                width: host.width, height: host.height, extensionsRef: extensions,
                seriesTitle: "Catalogue fixture", bakedReleases: [{id: "issue", name: "Issue #1", sizeMB: 1, url: "https://example.test/post",
                    cover: Qt.resolvedUrl("../../assets/addon-logos/getcomics.png").toString()}],
                comicsRef: comics, progressRef: null,
                poster: Qt.resolvedUrl("../../assets/addon-logos/getcomics.png").toString()
        })
        verify(item !== null)
        route.target = item
        const action = findChild(item, "comicSourceExtensionsAction")
        verify(action !== null)
        verify(action.visible)
        action.triggered()
        compare(route.count, 1)
        item.downloadRelease(item.releases[0])
        compare(comics.downloads, 0)
        extensions.setRows([{id: "colosseum.well.indexers", enabled: true}])
        compare(item.tankorentEnabled, true)
        verify(!action.visible)
        item.downloadRelease(item.releases[0])
        compare(comics.downloads, 0)
        const picker = findChild(item, "comicSourcesPicker")
        verify(picker.open)
        picker.selectRow(picker.visibleRows[0])
        compare(comics.downloads, 1)
        extensions.setRows([])
        verify(action.visible)
        compare(item.releases.length, 1)
    }
}
