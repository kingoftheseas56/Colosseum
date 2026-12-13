import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: surface
    width: 1280
    height: 700

    App.Theme { id: palette }
    QtObject {
        id: extensions
        readonly property bool tankorentMangaEnabled: true
        readonly property int revision: 0
        function installed() { return [] }
    }
    QtObject {
        id: volumesApi
        property var calls: []
        signal progress(string volumeId, real done, real total)
        function searchSources(volumeId) {}
        function statusOf(volumeId) { return { state: "downloading" } }
        function downloadNyaa(volumeId, hash) { calls.push([volumeId, hash]) }
        function downloadNyaaBatch(ids, hash) { calls.push([Array.from(ids), hash]) }
    }
    QtObject {
        id: api
        property var calls: []
        function searchTorrentSources() {}
        function cancelTorrentSourceSearch(id) { calls.push(["cancel search", id]) }
        function downloadTorrentEdition(...args) { calls.push(args) }
    }
    Component {
        id: mangaPage
        App.MangaTankobanSourcesPage { service: volumesApi; extensionsRef: extensions }
    }
    Component {
        id: comicPage
        App.ComicTorrentSourcesPage { comicsApi: api }
    }

    TestCase {
        name: "TankorentSourcesWideRows"
        when: windowShown

        readonly property string torrentName: "[Group] One Piece v01-105 (Digital)"
        readonly property var comicContext: ({ issueId: "issue", seriesId: "series", seriesTitle: "One Piece",
            editionTitle: "One Piece Omnibus", isbn: "123", collects: "1–3", format: "Omnibus" })
        readonly property var comicExpected: [["cancel search", "issue"],
            ["issue", "series", "One Piece", "One Piece Omnibus", "123", "1–3", "Omnibus", "hash", "magnet:fixture"]]

        function init() {
            volumesApi.calls = []
            api.calls = []
        }
        function openPage(manga, overrides, batch) {
            const page = createTemporaryObject(manga ? mangaPage : comicPage, surface)
            verify(page)
            const fixture = manga
                ? { kind: "nyaa", releaseTitle: torrentName, infoHash: "hash", uploader: "Group", format: "CBZ",
                    language: "English", sizeBytes: 2 * 1073741824, seeders: 142, digital: true, indexed: true,
                    verifiedVolumeIds: ["v1", "v2"], tier: 1 }
                : { title: torrentName, infoHash: "hash", sourceName: "Group", site: "Nyaa", format: "CBZ",
                    languages: ["en"], sizeText: "2.00 GB", seeders: 142, confidence: "strong", coverage: true,
                    evidence: ["ISSUES"], uploader: "TrustedUploader", trustTier: 2, magnetUri: "magnet:fixture" }
            const source = Object.assign(fixture, overrides || {})
            if (manga) {
                page.show(batch ? { volumeId: "v1", volumeIds: ["v1", "v2"] } : { volumeId: "v1" })
                page.applySources("v1", [source])
            } else {
                page.show(comicContext)
                page.applySources("issue", [source], true)
            }
            const prefix = manga ? "tankoban" : "comic"
            const list = findChild(page, prefix + "SourcesList")
            verify(list)
            mouseMove(surface, 2, 2)
            tryCompare(page, "opacity", 1)
            tryVerify(() => list.itemAtIndex(0) !== null)
            return { page, row: list.itemAtIndex(0), prefix }
        }
        function field(row, name) {
            const item = findChild(row, name)
            verify(item, name)
            return item
        }
        function pages() { return [{ tag: "manga", manga: true }, { tag: "comic", manga: false }] }
        function test_titleAndPack_data() { return pages() }
        function test_titleAndPack(data) {
            const { row } = openPage(data.manga)
            const title = field(row, "sourceReleaseWide_0")
            verify(title.visible)
            compare(title.text, torrentName)
            compare(title.textFormat, Text.PlainText)
            compare(title.wrapMode, Text.Wrap)
            compare(title.elide, Text.ElideNone)
            const pack = field(row, "sourcePackTag_0")
            verify(pack.visible)
            compare(pack.text, "PACK · VOL 1–105")
            verify(!field(row, "sourceEpisodeFile_0").visible)
        }
        function test_wrappedChapterPackAndInferredFormat_data() { return pages() }
        function test_wrappedChapterPackAndInferredFormat(data) {
            const name = "[Group] One Piece c001-150 " + "Long.Unbroken.Title.".repeat(14) + " <literal>.epub  "
            const { row } = openPage(data.manga, { releaseTitle: name, title: name, format: "" })
            const title = field(row, "sourceReleaseWide_0")
            compare(title.text, name)
            verify(title.lineCount > 1)
            verify(!title.truncated)
            compare(field(row, "sourcePackTag_0").text, "PACK · CH 1–150")
            const tile = field(row, "sourceQualityTile_0")
            verify(tile.visible)
            compare(tile.children[0].text, "EPUB")
        }
        function test_metaAndComparisonColumns_data() { return pages() }
        function test_metaAndComparisonColumns(data) {
            const { page, row, prefix } = openPage(data.manga)
            compare(field(row, "sourceProviderWide_0").text, "Group · Nyaa ·")
            const flag = field(row, "sourceFlag_0_0")
            verify(flag.visible && flag.drawn)
            compare(flag.flagCode, "GB")
            const evidence = data.manga ? ["STRONG", "DIGITAL", "2 VERIFIED VOLUMES", "TRUSTED"]
                : ["STRONG MATCH", "FORMAT RANGE", "ISSUES", "TRUSTED · TrustedUploader"]
            for (let i = 0; i < evidence.length; ++i) {
                const label = field(row, "sourceMetaDetail_0_" + i)
                verify(label.visible)
                compare(label.text, "· " + evidence[i])
            }
            const tile = field(row, "sourceQualityTile_0")
            verify(tile.visible)
            compare(tile.children[0].text, "CBZ")
            const size = field(row, "sourceSize_0")
            compare(size.text, data.manga ? "2.0 GB" : "2.00 GB")
            compare(field(row, "sourceSeeders_0").text, "142")
            const dot = field(row, "sourceSeedHealth_0")
            verify(dot.visible)
            compare(dot.color, palette.vaultHealthy)
            const columns = field(page, prefix + "SourcesColumns")
            verify(columns.visible)
            compare(field(columns, "sourceQualityHeading").text, "FORMAT")
            compare(field(columns, "sourceReleaseHeading").text, "RELEASE")
            const sizeHead = field(columns, "sourceSizeHeading")
            const seedHead = field(columns, "sourceSeedersHeading")
            compare(sizeHead.text, "SIZE")
            compare(seedHead.text, "SEEDERS")
            compare(size.mapToItem(page, size.width, 0).x, sizeHead.mapToItem(page, sizeHead.width, 0).x)
            compare(dot.mapToItem(page, dot.width, 0).x, seedHead.mapToItem(page, seedHead.width, 0).x)
        }
        function test_missingFormatAndRealProvider_data() { return pages() }
        function test_missingFormatAndRealProvider(data) {
            const { row, prefix } = openPage(data.manga, { title: "One Piece (French)", releaseTitle: "One Piece v105",
                format: "", sourceName: data.manga ? undefined : "ExtraTorrents", site: "", uploader: "",
                language: "", languages: [] })
            const wide = field(row, prefix + "WideSource_0")
            verify(!field(row, "sourceQualityTile_0").visible)
            compare(wide.qualityWidth, 0)
            compare(field(row, "sourceProviderWide_0").text, data.manga ? "Nyaa ·" : "ExtraTorrents ·")
            tryVerify(() => findChild(row, "sourceFlag_0_0") !== null, 1000, "Release flags: " + wide.flags)
            compare(field(row, "sourceFlag_0_0").flagCode, data.manga ? "GB" : "FR")
            verify(!field(row, "sourcePackTag_0").visible)
        }
        function test_hoverAndNoInventedSecondaryVerbs_data() { return pages() }
        function test_hoverAndNoInventedSecondaryVerbs(data) {
            const { row, prefix } = openPage(data.manga)
            const wide = field(row, prefix + "WideSource_0")
            const copy = field(row, "sourceCopyWide_0")
            const download = field(row, "sourceDownloadWide_0")
            verify(!copy.visible && !download.visible)
            mouseMove(row, row.width / 2, row.height / 2)
            tryCompare(wide, "revealActions", true)
            verify(!copy.visible && !download.visible, "Neither original row had a secondary verb")
            mouseMove(surface, 2, 2)
            tryCompare(wide, "revealActions", false)
        }
        function test_download_data() { return pages() }
        function test_download(data) {
            const { page, row } = openPage(data.manga)
            const button = field(row, data.manga ? "tankobanSourceDownload_0" : "comicSourceDownload")
            verify(button.visible)
            compare(button.color, palette.gold)
            mouseClick(button)
            if (data.manga) {
                compare(volumesApi.calls, [["v1", "hash"]])
                verify(!button.visible)
                volumesApi.progress("v1", 25, 100)
                compare(field(row, "sourceBestMatch_0").text, "Downloading · 25%")
                compare(field(row, "sourceSize_0").text, "2.0 GB")
            } else {
                compare(api.calls, comicExpected)
                compare(page.selectionState, "inspecting")
            }
        }
        function test_mangaCoverageAndFileFormat() {
            const { row } = openPage(true, { releaseTitle: "One Piece Vol. 1-24", format: "", filePath: "Vol. 1.cbr",
                indexed: false, tier: 99, coverageLo: "01", coverageHi: "24" })
            compare(field(row, "sourcePackTag_0").text, "PACK · VOL 1–24")
            compare(field(row, "sourceQualityTile_0").children[0].text, "CBR")
            compare(field(row, "sourceMetaDetail_0_0").text, "· POSSIBLE")
            compare(field(row, "sourceMetaDetail_0_1").text, "· DIGITAL")
            verify(!findChild(row, "sourceMetaDetail_0_2"), "Do not repeat the same volume range")
        }
        function test_comicWithoutLanguageDoesNotAssumeEnglish() {
            const { row, prefix } = openPage(false, { title: "One Piece (Digital)", languages: [] })
            compare(field(row, prefix + "WideSource_0").flags, [])
        }
        function test_mangaBatchDownload() {
            const { row } = openPage(true, {}, true)
            mouseClick(field(row, "tankobanSourceDownload_0"))
            compare(volumesApi.calls, [[["v1", "v2"], "hash"]])
        }
        function test_comicDownloadStillConfirmsWeakMatch() {
            const { page, row } = openPage(false, { confidence: "weak" })
            mouseClick(field(row, "comicSourceDownload"))
            verify(page.confirmingWeak)
            compare(api.calls, [])
            page.confirmWeakSelection()
            compare(api.calls, comicExpected)
        }
    }
}
