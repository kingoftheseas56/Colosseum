import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/Subtitles.js" as Subtitles

TestCase {
    id: suite
    name: "EssentialInstallDialog"
    when: windowShown
    property int resumes: 0
    App.Theme { id: theme }
    property int streamQueries: 0
    property int subtitleQueries: 0

    Window {
        id: host
        width: 320
        height: 540
        visible: true
        property bool androidHost: false
        function requestEssentialInstall(id, item, resume) {
            return prompt.ask(id, item, resume)
        }
        Item {
            id: owner
            anchors.fill: parent
            App.EssentialInstallDialog {
                id: prompt
                registry: fakeRegistry
                vinylPackage: ({ address: "https://example.test/vinyl/manifest.json" })
            }
        }
    }
    Component {
        id: theatreSheet
        App.SourcesSheet {
            id: sheet
            extensionsService: fakeRegistry
            onSmartPickStarted: sheet.chooseSourceManually()
            loadStremioStreams: function(extensions, type, id, partial, done) {
                suite.streamQueries++
                done([])
            }
        }
    }
    Component {
        id: subtitlesMenu
        App.SubtitleMenu { searchType: "movie"; searchId: "tt0133093"; panelOpen: true; searching: true }
    }
    Component {
        id: comicSeries
        App.ComicSeries {
            seriesTitle: "Fixture Comic"
            bakedReleases: []
            extensionsRef: fakeRegistry
            comicsRef: comics
        }
    }
    Component {
        id: chapterList
        App.TankobanChapterList { sourceEnabled: false }
    }
    QtObject {
        id: comics
        property string requested: ""
        signal finished(string releaseId)
        signal failed(string releaseId, string reason)
        signal removed(string releaseId)
        function statusOf(id) { return { state: "none" } }
        function localPages(id) { return [] }
        function downloadIssue(id, url, series, title, release, size) { requested = id }
    }

    QtObject {
        id: fakeRegistry
        property int revision: 0
        property var rows: []
        property string requested: ""
        signal installFinished(string id, string name)
        signal installFailed(string url, string reason)

        function installed() { return rows }
        function normalizeUrl(url) { return url }
        function install(url) { requested = url }
        function setEnabledInstance(url, enabled) {
            rows = rows.map(row => row.transportUrl === url
                ? Object.assign({}, row, { enabled: enabled }) : row)
            revision++
        }
        function complete(id, manifest) {
            rows = rows.concat([{ id: id, transportUrl: requested, enabled: true, manifest: manifest }])
            revision++
            installFinished(id, id)
        }
    }

    function init() {
        resumes = 0
        owner.visible = true
        fakeRegistry.rows = []
        fakeRegistry.revision++
        fakeRegistry.requested = ""
    }

    function cleanup() {
        prompt.close()
        tryCompare(prompt, "opened", false)
    }

    function request(id) {
        verify(prompt.ask(id, owner, function() { suite.resumes++ }))
        tryCompare(prompt, "opened", true)
    }

    function confirm() {
        const action = findChild(prompt.contentItem, "essentialInstallAccept")
        verify(action)
        mouseClick(action)
    }

    function test_roster_data() {
        return [
            {tag: "Torrentio", id: "com.stremio.torrentio.addon", art: "torrentio.png"},
            {tag: "OpenSubtitles", id: "org.stremio.opensubtitlesv3", art: "opensubtitles.png"},
            {tag: "Tankoyomi", id: "colosseum.well.tankoyomi", art: "tankoyomi.png"},
            {tag: "GetComics", id: "colosseum.well.getcomics.issues", art: "getcomics.png"},
            {tag: "Tankorent", id: "colosseum.well.indexers", art: "tankorent.png"},
            {tag: "LibGen", id: "colosseum.well.libgen", art: "libgen.ico"},
            {tag: "AudioBookBay", id: "colosseum.well.audiobookbay", art: "audiobookbay.png"},
            {tag: "yt-dlp", id: "colosseum.vinyl.ytdlp", art: "yt-dlp.svg"}
        ]
    }

    function test_roster(row) {
        request(row.id)
        compare(fakeRegistry.requested, "")
        compare(prompt.width, host.width - 32)
        const logo = findChild(prompt.contentItem, "essentialInstallLogo")
        verify(logo && logo.visible && !logo.showFallback)
        tryCompare(logo, "_showImage", true)
        compare(logo._src, "../assets/addon-logos/" + row.art)
        const cinzel = findChild(prompt.contentItem, "essentialInstallCinzel")
        verify(cinzel)
        tryCompare(cinzel, "status", FontLoader.Ready)
        verify(cinzel.name.indexOf("Cinzel") >= 0)
        const title = findChild(prompt.contentItem, "essentialInstallTitle")
        compare(title.font.family, cinzel.name)
        compare(title.font.weight, Font.Medium)
        verify(Math.abs(title.font.letterSpacing - 0.8) < 0.01)
        const description = findChild(prompt.contentItem, "essentialInstallDescription")
        compare(description.font.family, row.tag === "Tankorent" ? cinzel.name : theme.ui)
        for (const name of ["essentialInstallAccept", "essentialInstallCancel"]) {
            const button = findChild(prompt.contentItem, name)
            verify(button)
            tryVerify(() => {
                const x = button.mapToItem(prompt.contentItem, 0, 0).x
                return button.height >= 44 && x >= -0.5 && x + button.width <= prompt.width + 0.5
            }, 1000, name + " should fit within the compact card")
            compare(button.contentItem.font.family, cinzel.name)
            compare(button.contentItem.font.weight, Font.Medium)
            verify(Math.abs(button.contentItem.font.letterSpacing - 0.8) < 0.01)
        }
        confirm()
        compare(fakeRegistry.requested, prompt.addonFor(row.id).manifestUrl)
        const pending = findChild(prompt.contentItem, "essentialInstallAccept")
        compare(pending.text, "Installing…")
        compare(pending.contentItem.font.family, cinzel.name)
        compare(resumes, 0)
        fakeRegistry.complete(row.id)
        tryCompare(suite, "resumes", 1)
        tryCompare(prompt, "opened", false)
    }

    function test_enable_existing_exact_url() {
        const id = "com.stremio.torrentio.addon"
        fakeRegistry.rows = [{id: id, enabled: false, transportUrl: "https://example.test/config/manifest.json"}]
        fakeRegistry.revision++
        request(id)
        compare(prompt.actionText, "Enable")
        confirm()
        tryCompare(suite, "resumes", 1)
        verify(fakeRegistry.rows[0].enabled)
        compare(fakeRegistry.requested, "")
    }

    function test_failure_retry_and_dismiss() {
        request("colosseum.well.libgen")
        confirm()
        fakeRegistry.installFailed("https://unrelated.test/manifest.json", "Unrelated")
        compare(prompt.busy, true)
        fakeRegistry.installFailed(fakeRegistry.requested, "The provider is unavailable. Try again at https://example.test/private-address")
        compare(prompt.busy, false)
        compare(prompt.errorText, "The provider is unavailable. Try again at [add-on address]")
        const error = findChild(prompt.contentItem, "essentialInstallError")
        compare(error.font.family, theme.ui)
        compare(error.font.weight, Font.Normal)
        compare(error.font.letterSpacing, 0)
        compare(resumes, 0)
        confirm()
        prompt.close()
        tryCompare(prompt, "opened", false)
        request("colosseum.well.getcomics.issues")
        fakeRegistry.complete("colosseum.well.libgen")
        compare(resumes, 0)
        compare(prompt.busy, false)
        compare(prompt.request.addon.id, "colosseum.well.getcomics.issues")
        prompt.close()
        tryCompare(prompt, "opened", false)
    }

    function test_theatre_play_restarts_the_requested_movie() {
        streamQueries = 0
        const sheet = createTemporaryObject(theatreSheet, owner)
        verify(sheet)
        sheet.show("movie", "tt0133093", "The Matrix", {}, "play")
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Torrentio")
        compare(streamQueries, 0)
        confirm()
        fakeRegistry.complete("com.stremio.torrentio.addon", { resources: ["stream"], types: ["movie"] })
        tryCompare(suite, "streamQueries", 1)
        compare(sheet.subId, "tt0133093")
    }

    function test_theatre_uses_an_enabled_alternative_before_offering_torrentio() {
        streamQueries = 0
        fakeRegistry.rows = [{ id: "fixture.alternative", enabled: true,
            transportUrl: "https://example.test/alternate/manifest.json",
            manifest: { resources: ["stream"], types: ["movie"] } }]
        fakeRegistry.revision++
        const sheet = createTemporaryObject(theatreSheet, owner)
        verify(sheet)
        sheet.show("movie", "tt0133093", "The Matrix", {}, "play")
        compare(streamQueries, 1)
        compare(prompt.opened, false)
        const setup = findChild(sheet, "sourcesSheetExtensionsAction")
        tryVerify(() => setup && setup.visible)
        verify(setup.activate())
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Torrentio")
        prompt.close()
        tryCompare(prompt, "opened", false)
    }

    function test_subtitles_search_restarts_with_exact_media() {
        subtitleQueries = 0
        Subtitles.setExtensions([])
        const savedFetch = Subtitles.fetch
        const menu = createTemporaryObject(subtitlesMenu, owner)
        verify(menu)
        try {
            Subtitles.fetch = function(type, id, done) {
                suite.subtitleQueries++
                compare(id, "tt0133093")
                done([])
            }
            menu.runSearch()
            tryCompare(prompt, "opened", true)
            compare(prompt.request.addon.name, "OpenSubtitles v3")
            compare(subtitleQueries, 0)
            confirm()
            fakeRegistry.complete("org.stremio.opensubtitlesv3", { resources: ["subtitles"], types: ["movie"] })
            Subtitles.setExtensions(fakeRegistry.rows)
            tryCompare(suite, "subtitleQueries", 1)
        } finally {
            Subtitles.fetch = savedFetch
            Subtitles.setExtensions([])
        }
    }

    function test_comic_read_waits_then_restarts_exact_issue() {
        comics.requested = ""
        const page = createTemporaryObject(comicSeries, owner)
        verify(page)
        page.readRelease({id: "issue-1", name: "Issue 1", url: "https://example.test/issue-1"})
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "GetComics")
        compare(comics.requested, "")
        confirm()
        fakeRegistry.complete("colosseum.well.getcomics.issues")
        tryCompare(comics, "requested", "issue-1")
        compare(page.pendingReadReleaseId, "issue-1")
    }

    function test_chapter_sources_request_tankoyomi() {
        const chapters = createTemporaryObject(chapterList, owner)
        verify(chapters)
        chapters.requestExtensions()
        tryCompare(prompt, "opened", true)
        compare(prompt.request.addon.name, "Tankoyomi")
        compare(fakeRegistry.requested, "")
        confirm()
        fakeRegistry.complete("colosseum.well.tankoyomi")
        tryCompare(prompt, "opened", false)
    }
}
