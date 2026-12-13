import QtQuick
import QtTest
import "../../qml"
import "../../qml/AddonClient.js" as AddonClient

Item {
    width: 1280
    height: 672

    Theme { id: palette }
    Component { id: flagComponent; TankoyomiFlag { width: 20; height: 14 } }
    QtObject {
        id: clipboard
        property string link: ""
        function copy(value) { link = value }
    }
    SourcesSheet {
        id: sheet
        clipboardService: clipboard
        canDownloadFromRows: true
    }
    SignalSpy { id: plays; target: sheet; signalName: "playRequested" }
    SignalSpy { id: downloads; target: sheet; signalName: "downloadRequested" }

    TestCase {
        name: "SourcesSheetWideRows"
        when: windowShown

        readonly property string releaseName: "You.Can.See.Everything.2026.1080p.WEBRip.10Bit.DDP5.1.x265-NeoNoir"
        readonly property string hash: "a".repeat(40)
        readonly property string packName: "[Feibanyama] One Piece EP1156-1170 & Heroines [IQIYI WebRip 2160p HEVC AAC Multi-Subs]"
        readonly property string fileName: "[Feibanyama] One Piece EP1168 [IQIYI WebRip 2160p HEVC AAC Multi-Subs].mkv"

        function init() {
            plays.clear()
            downloads.clear()
            clipboard.link = ""
            sheet.smartPlayQuality = "off"
            sheet.titleQueued = false
            sheet.title = "You Can See Everything"
            sheet.metaLine = "2026 · Documentary · Biography"
            sheet.backdropUrl = ""
            sheet.subType = "movie"
            sheet.subId = "tt1234567"
            sheet.playbackContext = { tmdbId: 456 }
            sheet.askedNames = ["Torrentio"]
        }
        function cleanup() {
            mouseMove(sheet, 2, 2)
            sheet.hide()
            sheet.rows = []
        }
        function movieRow() {
            return AddonClient.parseStream({ name: "Torrentio\n1080p", infoHash: hash, fileIdx: 3,
                title: releaseName + "\n👤 9711 💾 2.16 GB ⚙️ 1337x\n🇬🇧" }, "Torrentio", 0)
        }
        function animeRow(title, file) {
            return AddonClient.parseStream({ name: "Torrentio\n4K", infoHash: hash,
                fileIdx: 12, title: title + "\n" + (file ? file + "\n" : "")
                    + "👤 9 💾 1.11 GB ⚙️ NyaaSi\nMulti Subs / 🇬🇧 / 🇮🇹 / 🇵🇹 / 🇪🇸 / 🇫🇷 / 🇸🇦 / 🇨🇳 / 🇩🇪",
                behaviorHints: { filename: file } }, "Torrentio", 0)
        }
        function openWith(rows) {
            sheet.rows = rows
            sheet.open = true
            const list = findChild(sheet, "sourcesSheetList")
            findChild(sheet, "sourcesSheetBack").forceActiveFocus(Qt.OtherFocusReason)
            mouseMove(sheet, 2, 2)
            tryVerify(() => list.itemAtIndex(0) !== null)
            waitForRendering(sheet)
            return list.itemAtIndex(0)
        }
        function test_movieShowsComparisonColumns() {
            const row = openWith([movieRow()])
            compare(findChild(sheet, "sourcesSheetBanner").height, 176)
            const title = findChild(row, "sourceReleaseWide_0")
            compare(title.text, releaseName)
            compare(title.textFormat, Text.PlainText)
            compare(title.wrapMode, Text.Wrap)
            compare(title.elide, Text.ElideNone)
            const quality = findChild(row, "sourceQualityTile_0")
            compare(quality.width, 56)
            compare(quality.height, 34)
            compare(quality.border.color, palette.edge)
            const meta = findChild(row, "sourceProviderWide_0")
            compare(meta.text, "Torrentio · 1337x ·")
            const flag = findChild(row, "sourceFlag_0_0")
            compare(flag.flagCode, "GB")
            compare(flag.width, 20)
            compare(flag.height, 14)
            const size = findChild(row, "sourceSize_0")
            const seeders = findChild(row, "sourceSeeders_0")
            const dot = findChild(row, "sourceSeedHealth_0")
            compare(size.text, "2.16 GB")
            compare(seeders.text, (9711).toLocaleString(Qt.locale(), "f", 0))
            compare(dot.width, 7)
            compare(dot.color, palette.vaultHealthy)
            compare(size.font.features.tnum, 1)
            const columns = findChild(sheet, "sourcesSheetColumns")
            verify(columns.visible)
            compare(findChild(columns, "sourceQualityHeading").text, "QUALITY")
            compare(findChild(columns, "sourceReleaseHeading").text, "RELEASE")
            const sizeHead = findChild(columns, "sourceSizeHeading")
            const seedHead = findChild(columns, "sourceSeedersHeading")
            compare(sizeHead.text, "SIZE")
            compare(seedHead.text, "SEEDERS")
            compare(size.mapToItem(sheet, size.width, 0).x, sizeHead.mapToItem(sheet, sizeHead.width, 0).x)
            compare(dot.mapToItem(sheet, dot.width, 0).x, seedHead.mapToItem(sheet, seedHead.width, 0).x)
        }
        function test_wrapGrowsRowWithoutEliding() {
            const fullName = "Full.Unbroken.Release.Name.Without.Elision.".repeat(15)
            const row = openWith([movieRow(), Object.assign({}, movieRow(), { release: fullName, seeders: 40 })])
            const list = findChild(sheet, "sourcesSheetList")
            tryVerify(() => list.itemAtIndex(1) !== null)
            const longer = list.itemAtIndex(1)
            const title = findChild(longer, "sourceReleaseWide_1")
            compare(title.text, fullName)
            verify(title.lineCount > 1)
            tryVerify(() => longer.height > row.height, 1000,
                      "Longer row height %1 vs %2".arg(longer.height).arg(row.height))
            compare(findChild(longer, "sourceSeedHealth_1").color, palette.gold)
        }
        function test_hoverFocusAndActionRouting() {
            const source = movieRow()
            const row = openWith([source])
            const play = findChild(row, "sourcePlay_0")
            const copy = findChild(row, "sourceCopyWide_0")
            const download = findChild(row, "sourceDownloadWide_0")
            verify(play.visible)
            compare(play.width, 40)
            verify(!copy.visible)
            verify(!download.visible)
            const list = findChild(sheet, "sourcesSheetList")
            list.forceActiveFocus(Qt.TabFocusReason)
            tryCompare(copy, "visible", true)
            tryCompare(download, "visible", true)
            findChild(sheet, "sourcesSheetBack").forceActiveFocus(Qt.BacktabFocusReason)
            tryCompare(copy, "visible", false)
            mouseMove(row, 150, row.height / 2)
            tryCompare(copy, "visible", true)
            tryCompare(download, "visible", true)
            compare(copy.width, 34)
            compare(download.width, 34)
            mouseClick(copy)
            verify(clipboard.link.startsWith("magnet:?xt=urn:btih:" + hash + "&dn=" + encodeURIComponent(releaseName)),
                   "Clipboard link: " + clipboard.link + "; play calls: " + plays.count)
            verify(row.copiedTick)
            compare(plays.count, 0)
            mouseClick(download)
            compare(downloads.count, 1)
            compare(downloads.signalArguments[0][0], source)
            verify(sheet.titleQueued)
            mouseClick(download)
            compare(downloads.count, 1)
            compare(plays.count, 0)
            mouseMove(sheet, 2, 2)
            tryCompare(copy, "visible", false)
            tryCompare(download, "visible", false)
            mouseClick(play)
            compare(plays.count, 1)
            compare(Array.from(plays.signalArguments[0]),
                    [hash, 3, sheet.title, "", "movie", sheet.subId, [source], sheet.playbackContext])
        }
        function test_packShowsPackAndMember() {
            sheet.subType = "series"
            sheet.subId = "tt0388629:23:13"
            const anime = animeRow(packName, fileName)
            const row = openWith([anime])
            compare(findChild(row, "sourceReleaseWide_0").text, packName)
            compare(findChild(row, "sourceQualityTile_0").border.color, palette.gold)
            const tag = findChild(row, "sourcePackTag_0")
            verify(tag.visible)
            compare(tag.text, "PACK · EP1156–1170")
            const file = findChild(row, "sourceEpisodeFile_0")
            verify(file.visible)
            compare(file.text, "↳ " + fileName)
            compare(findChild(row, "sourceProviderWide_0").text, "Torrentio · NyaaSi ·")
            const subs = findChild(row, "sourceMultiSubs_0")
            verify(subs.visible)
            compare(subs.text, "Multi Subs")
            const expected = ["GB", "IT", "PT", "ES"]
            for (let i = 0; i < expected.length; ++i) {
                const flag = findChild(row, "sourceFlag_0_" + i)
                compare(flag.flagCode, expected[i])
                verify(flag.drawn)
            }
            verify(!findChild(row, "sourceFlag_0_4"))
            compare(findChild(row, "sourceMoreLanguages_0").text, "+4")
            compare(findChild(row, "sourceSeedHealth_0").color, palette.inkDimmer)
        }
        function test_lateMultiSubsLabelPrecedesFlags() {
            const row = openWith([animeRow("One.Piece.EP1168.2160p", "One.Piece.EP1168.mkv")])
            const subs = findChild(row, "sourceMultiSubs_0")
            const flag = findChild(row, "sourceFlag_0_0")
            verify(subs.visible)
            compare(subs.text, "Multi Subs")
            verify(flag.visible)
            compare(flag.flagCode, "GB")
            tryVerify(() => subs.y < flag.y || (subs.y === flag.y && subs.x < flag.x))
        }
        function test_packWithoutKnownRangeAndSingleEpisode() {
            sheet.subType = "series"
            const row = openWith([animeRow("One Piece Season 23 Complete", fileName), animeRow(fileName.slice(0, -4), fileName)])
            compare(findChild(row, "sourcePackTag_0").text, "PACK")
            verify(findChild(row, "sourceEpisodeFile_0").visible)
            const second = findChild(sheet, "sourcesSheetList").itemAtIndex(1)
            verify(second)
            verify(!findChild(second, "sourcePackTag_1").visible)
            verify(!findChild(second, "sourceEpisodeFile_1").visible)
        }
        function test_flagAliasesAndNeutralFallback() {
            const flag = createTemporaryObject(flagComponent, sheet)
            verify(flag)
            const aliases = { en: "GB", it: "IT", pt: "PT", es: "ES", zh: "CN", fr: "FR", de: "DE",
                ar: "SA", ja: "JP", ko: "KR", ru: "RU", nl: "NL", pl: "PL", tr: "TR", hi: "IN", "pt-BR": "BR" }
            for (const code of Object.keys(aliases)) {
                flag.countryCode = code
                compare(flag.flagCode, aliases[code])
                verify(flag.drawn)
            }
            flag.countryCode = "xy"
            compare(flag.flagCode, "XY")
            verify(!flag.drawn)
        }
        function test_directKindAndMissingNumbers() {
            const direct = AddonClient.parseStream({ url: "https://video.example.org/movie", title: "<i>Literal title</i>" }, "Fixture", 0)
            const row = openWith([direct])
            compare(findChild(row, "sourceReleaseWide_0").text, "<i>Literal title</i>")
            compare(findChild(row, "sourceProviderWide_0").text, "Fixture · video.example.org · Direct")
            compare(findChild(row, "sourceSize_0").text, "-")
            compare(findChild(row, "sourceSeeders_0").text, "-")
            verify(!findChild(row, "sourceSeedHealth_0").visible)
        }
    }
}
