import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/Subtitles.js" as Subtitles
import "../../qml/SourceFilterRows.js" as SourceFilterRows

// The player's Sources drawer filters, and the subtitle pop-up's layout, empty states and choice.
TestCase {
    id: testCase
    name: "PlayerSourcesAndSubtitles"
    width: 1280; height: 720
    visible: true
    when: windowShown

    Component { id: drawerComponent; App.BrowserDrawer {} }
    Component { id: menuComponent; App.SubtitleMenu {} }
    SignalSpy { id: picked; signalName: "sourcePicked" }
    SignalSpy { id: refreshed; signalName: "refreshRequested" }

    function source(hash, quality, addon, extra) {
        return Object.assign({ infoHash: hash, fileIdx: 0, title: "Film." + hash, quality: quality, seeders: 10,
            sourceName: "YTS", addonName: addon, streamKind: "Torrent" }, extra || {})
    }
    readonly property var sources: [
        source("a", "4K DV | HDR", "Torrentio"),
        source("b", "1080p", "Torrentio"),
        source("url:https://x.test/c", "1080p", "ShowBox", { nuvio: true, streamKind: "Direct" }),
        source("d", "720p", "Comet"),
        source("e", "480p", "Comet")
    ]
    function find(item, predicate) {
        if (predicate(item)) return item
        const children = item.children || []
        for (let i = 0; i < children.length; ++i) {
            const child = find(children[i], predicate)
            if (child) return child
        }
        return null
    }
    function openDrawer(props) {
        const drawer = createTemporaryObject(drawerComponent, testCase, Object.assign(
            { subType: "movie", nowId: "tt1", candidates: sources, currentStreamIndex: 1 }, props || {}))
        verify(drawer)
        picked.target = drawer; picked.clear()
        drawer.open = true
        waitForRendering(drawer)
        return drawer
    }

    function test_filters_offer_providers_and_resolutions() {
        const drawer = openDrawer()
        compare(drawer.tab, "sources")
        compare(drawer.providerOptions.map(o => o.key), ["all", "nuvio", "stremio:Torrentio", "stremio:Comet"])
        compare(drawer.qualityOptions, ["all", "4K", "1080p", "720p", "SD"])
        compare(drawer.qualityCount("SD"), 1, "480p counts as SD instead of vanishing")
    }
    function test_filtered_row_plays_its_own_source() {
        const drawer = openDrawer()
        mouseClick(findChild(drawer, "playerSourceProvider_stremio:Comet"))
        compare(drawer.shownRows.map(r => r.index), [3, 4])
        mouseClick(findChild(drawer, "playerSourceQuality_SD"))
        compare(drawer.shownRows.map(r => r.index), [4])
        waitForRendering(drawer)
        mouseClick(findChild(drawer, "playerSourcePlay_0"))
        compare(picked.count, 1)
        compare(picked.signalArguments[0][0], 4, "The first filtered row is the fifth source, not the first")
    }
    function test_playing_and_failed_sources_cannot_be_picked() {
        const drawer = openDrawer({ isDead: function(i) { return i === 0 } })
        mouseClick(drawer, drawer.width - 200, find(drawer, i => i.objectName === "sourceReleaseWide_1").mapToItem(drawer, 0, 5).y)
        mouseClick(drawer, drawer.width - 200, find(drawer, i => i.objectName === "sourceReleaseWide_0").mapToItem(drawer, 0, 5).y)
        compare(picked.count, 0)
    }
    function test_late_answers_keep_choice_and_place() {
        const many = []
        for (let i = 0; i < 60; ++i) many.push(source("h" + i, "1080p", "Torrentio"))
        const drawer = openDrawer({ candidates: many })
        const list = find(drawer, i => i.visible && i.contentY !== undefined && i.count === 60)
        verify(list)
        list.contentY = 900
        drawer.candidates = many.concat([sources[2]])
        compare(list.count, 61)
        fuzzyCompare(list.contentY, 900, 2)
        compare(drawer.providerOptions.map(o => o.key), ["all", "nuvio", "stremio:Torrentio"])
        // A choice whose rows disappear falls back to everything rather than to an empty page.
        drawer.providerFilter = "nuvio"
        drawer.candidates = many
        compare(drawer.activeProvider, "all")
        compare(list.count, 60)
    }
    function test_series_opens_on_the_page_its_button_names() {
        const props = { subType: "series", nowId: "tt1:1:1", queue: [{ id: "tt1:1:1", title: "One", season: 1, episode: 1 }] }
        const texts = drawer => ["Episodes", "Sources"].filter(t => find(drawer, i => i.visible && i.text === t))
        const episodes = openDrawer(props)
        compare(episodes.tab, "episodes")
        compare(texts(episodes), ["Episodes"], "Sources have their own button, not a place inside Episodes")
        const sourcesPage = openDrawer(Object.assign({ openTab: "sources" }, props))
        compare(sourcesPage.tab, "sources")
        compare(texts(sourcesPage), ["Sources"])
    }

    function openMenu(props) {
        const menu = createTemporaryObject(menuComponent, testCase, Object.assign(
            { overlayParent: testCase, x: 1100, y: 660, touchInput: false, searchType: "movie", searchId: "tt0133093" }, props))
        verify(menu)
        refreshed.target = menu; refreshed.clear()
        menu.panelOpen = true
        const panel = find(testCase, i => i.objectName === "subtitlePanel" && i.visible)
        verify(panel)
        waitForRendering(panel)
        return { menu: menu, panel: panel }
    }
    function button(panel, text) {
        return find(panel, i => i.text === text && typeof i.clicked === "function")
    }
    function test_source_buttons_stand_side_by_side() {
        const rows = [{ id: "1", label: "English", lang: "eng" }, { id: "2", label: "English", lang: "eng", external: true, forced: true }]
        const p = openMenu({ tracks: rows }).panel
        const at = t => { const b = button(p, t); verify(b, t); return b.mapToItem(p, 0, 0) }
        compare(at("Embedded 1").y, at("All 2").y)
        compare(at("External 1").y, at("All 2").y)
        verify(at("External 1").x >= at("Embedded 1").x + button(p, "Embedded 1").width)
        verify(at("Forced").y >= at("External 1").y + button(p, "External 1").height)
    }
    function test_no_tracks_says_why_and_offers_the_fix_data() {
        return [
            { tag: "looking", props: { loading: true }, says: "Finding subtitles…", action: "" },
            { tag: "no source", props: {}, says: "This video has no subtitles of its own. OpenSubtitles can find them online.", action: "Add OpenSubtitles" },
            { tag: "unreachable", wells: true, props: { failed: true }, says: "Couldn't reach the subtitle service.", action: "Try again" },
            { tag: "none", wells: true, props: {}, says: "No subtitles found for this title.", action: "" },
            { tag: "unmatched", props: { searchId: "" }, says: "This video has no subtitles of its own.", action: "" }
        ]
    }
    function test_no_tracks_says_why_and_offers_the_fix(data) {
        Subtitles.setExtensions(data.wells ? [{ id: "w", enabled: true, transportUrl: "https://x.test/manifest.json",
            manifest: { name: "W", resources: ["subtitles"], types: ["movie"] } }] : [])
        const opened = openMenu(data.props), menu = opened.menu
        Subtitles.setExtensions([])
        compare(menu.emptyMessage, data.says)
        compare(menu.emptyAction, data.action)
        verify(opened.panel.height < 520, "An empty panel stays small")
        if (data.action === "Try again") {
            mouseClick(findChild(opened.panel, "subtitleEmptyAction"))
            compare(refreshed.count, 1)
        }
    }
    function test_language_from_the_last_title_does_not_hide_tracks() {
        const menu = openMenu({ tracks: [{ id: "1", label: "English", lang: "eng" }], lang: "fre" }).menu
        compare(menu.visibleTracks.length, 1)
    }
    function test_closest_release_comes_first() {
        const well = Subtitles._normalizeWell({ subtitles: [
            { id: 1, lang: "eng", url: "u1", subtitleFileName: "Dune.Part.Two.2024.1080p.AMZN.WEB-DL.H.264-FLUX.srt" },
            { id: 2, lang: "eng", url: "u2", subtitleFileName: "Dune.Part.Two.2024.1080p.WEBRip.x264.AAC-[YTS.MX].srt" },
            { id: 3, lang: "eng", url: "u3", subtitleFileName: "Dune.Part.Two.2024.720p.BluRay.x264-ROEN.srt" },
            { id: 4, lang: "eng", url: "u4", subtitleFileName: "Dune.Part.Two.2024.1080p.WEBRip.x264.AAC-[YTS.MX].SDH.srt" }
        ] }, "OpenSubtitles v3", 0)
        const order = playing => Subtitles._mergeAndCap([well], { release: playing }).map(r => r.url)
        compare(order("Dune Part Two (2024) [1080p] [WEBRip] [YTS.MX]"), ["u2", "u4", "u1", "u3"])
        compare(order("Dune.Part.Two.2024.1080p.BluRay.x264-ROEN")[0], "u3")
        compare(order("").length, 4)
        compare(Subtitles._mergeAndCap([Array.from({ length: 9 }, (_, i) => ({ url: "x" + i, lang: "eng", langName: "English", source: "s", downloads: 0 }))]).length, 6)
        compare(Subtitles._mergeAndCap([Array.from({ length: 9 }, (_, i) => ({ url: "x" + i, lang: "eng", langName: "English", source: "s", downloads: 0 }))], { all: true }).length, 9)
    }
}
