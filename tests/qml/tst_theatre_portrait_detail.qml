import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    name: "TheatrePortraitDetail"
    when: windowShown

    FontLoader { id: uiFont; source: "../../assets/fonts/selawik/Selawik-Regular.ttf" }
    FontLoader { id: boldFont; source: "../../assets/fonts/selawik/Selawik-Semibold.ttf" }

    Window {
        id: host
        visible: true
        property bool androidHost: true
        property bool desktopPresentation: true
        readonly property alias narrowPortrait: metrics.narrowPortrait
        property real browseBottomInset: 80
        App.AdaptiveLayout {
            id: metrics
            androidHost: host.androidHost
            viewportWidth: host.width
            viewportHeight: host.height
        }
    }

    Component { id: backSpy; SignalSpy { signalName: "backRequested" } }
    Component {
        id: smartPickState
        QtObject {
            property string smartPlayQuality: "4k"
            function setSmartPickEnabled(enabled) { smartPlayQuality = enabled ? "4k" : "off" }
        }
    }

    function viewports() {
        const sizes = []
        for (const file of ["TheatreSeries", "TheatreSeriesView"]) {
            sizes.push({ tag: file + "-390", file, width: 390, height: 844 })
            sizes.push({ tag: file + "-413", file, width: 413, height: 924 })
        }
        return sizes
    }

    function makePage(data, properties) {
        tryCompare(uiFont, "status", FontLoader.Ready)
        tryCompare(boldFont, "status", FontLoader.Ready)
        host.androidHost = true
        host.width = data.width
        host.height = data.height
        host.requestActivate()
        const component = Qt.createComponent(Qt.resolvedUrl("../../qml/" + data.file + ".qml"))
        compare(component.status, Component.Ready, component.errorString())
        const page = createTemporaryObject(component, host.contentItem, properties)
        verify(page !== null)
        page.width = Qt.binding(() => host.width)
        page.height = Qt.binding(() => host.height)
        return page
    }

    function test_movieCreditsAndBack_data() { return viewports() }

    function test_movieCreditsAndBack(data) {
        const page = makePage(data, {
            mediaType: "movie", title: "Whalefall", loading: false, year: "2026",
            genresLine: "Adventure · Drama · Horror", runtime: "106 min",
            banner: Qt.resolvedUrl("../../assets/wallpaper/sagas/dune.jpg"),
            synopsis: "A diver has one hour to escape after a sperm whale swallows him.",
            factRows: [
                { k: "Director", v: "Brian Duffield" },
                { k: "Writers", v: "Brian Duffield, Daniel Kraus" },
                { k: "Country", v: "United States" },
                { k: "Aired", v: "2026" }
            ]
        })
        const facts = findChild(page, "theatreDetailFacts")
        tryVerify(() => facts.visible && facts.children[1].x > 0)
        const [director, writers, country, aired] = facts.children
        compare(director.y, writers.y)
        compare(country.y, aired.y)
        verify(country.y >= director.height && country.y >= writers.height)
        verify(writers.x + writers.width <= facts.width + .01)

        const watch = findChild(page, "theatreSeriesWatch")
        const smartPick = findChild(page, "theatreHeroSmartPick")
        const toggle = findChild(smartPick, "smartPickSwitch")
        const info = findChild(smartPick, "smartPickInfo")
        const explanation = findChild(smartPick, "smartPickExplanation")
        smartPick.sourcePicker = createTemporaryObject(smartPickState, smartPick)
        smartPick.parent.forceLayout()
        verify(smartPick.y === watch.y && smartPick.x > watch.x,
            JSON.stringify({ body: smartPick.parent.width,
                             smart: [smartPick.x, smartPick.y, smartPick.width, smartPick.fitContent, smartPick.visible],
                             watch: [watch.x, watch.y, watch.width, watch.visible] }))
        verify(smartPick.x + smartPick.width <= smartPick.parent.width)
        verify(watch.height >= 48 && toggle.height >= 48 && info.height >= 48 && info.width >= 48)
        const flick = findChild(page, "theatreSeriesScroll")
        const watchY = watch.mapToItem(flick.contentItem, 0, 0).y
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, watchY - 220))
        tryVerify(() => toggle.mapToItem(page, 0, toggle.height).y < page.height)
        verify(waitForRendering(watch))
        const widthWithQuality = smartPick.width
        mouseClick(toggle)
        tryCompare(smartPick.sourcePicker, "smartPlayQuality", "off")
        tryCompare(smartPick, "width", widthWithQuality)
        mouseClick(info)
        tryCompare(explanation, "visible", true)
        compare(smartPick.sourcePicker.smartPlayQuality, "off")
        explanation.close()
        tryCompare(explanation, "visible", false)
        mouseClick(toggle)
        tryCompare(smartPick.sourcePicker, "smartPlayQuality", "4k")

        // A wide primary label can force the grouped toggle and info button onto the next line.
        const watchWidth = watch.width
        watch.width = smartPick.parent.width - smartPick.width
        tryVerify(() => smartPick.y >= watch.y + watch.height)
        compare(smartPick.x, 0)
        verify(smartPick.x + smartPick.width <= smartPick.parent.width)
        watch.width = watchWidth
        tryCompare(smartPick, "y", watch.y)

        const back = findChild(page, "theatreDetailBack")
        verify(back.y < 10)
        compare(back.mapToItem(page, 8, 0).x, page.bodyInset)
        const backSignal = createTemporaryObject(backSpy, host.contentItem, { target: page })
        back.focusControl()
        tryVerify(() => back.automationActiveFocus)
        keyClick(Qt.Key_Return)
        compare(backSignal.count, 1)
        host.width = 1280
        host.height = 720
        tryCompare(smartPick, "width", 252)
        compare(smartPick.height, 44)
    }

    function test_seriesSmartPickPlacement_data() {
        const cases = []
        for (const file of ["TheatreSeries", "TheatreSeriesView"]) {
            for (const width of [360, 412])
                cases.push({ tag: file + "-" + width, file, width, height: 800 })
        }
        return cases
    }

    function test_seriesSmartPickPlacement(data) {
        const page = makePage(data, { title: "Attack on Titan" })
        page.mediaType = "series"
        page.loading = false
        page.animeOrder = { absoluteComplete: true, defaultOrder: "seasons", episodes: [
            { id: "tt2560140:1:1", sourceSeason: 1, sourceEpisode: 1, absoluteNumber: 1,
              kind: "episode", mapped: true, title: "To You, in 2000 Years" }
        ] }
        page.seasons = [1]
        page.activeSeason = 1

        const hero = findChild(page, "theatreHeroSmartPick")
        const watch = findChild(page, "theatreSeriesWatch")
        tryVerify(() => page.narrowPortrait && page.mediaType === "series" && watch.visible)
        verify(hero.visible, "Series must show Smart Pick in the portrait hero")
        const ledger = findChild(page, "theatreLedgerSmartPick")
        verify(ledger && !ledger.visible, "Do not duplicate Smart Pick in the portrait ledger")
        const toggle = findChild(hero, "smartPickSwitch")
        const info = findChild(hero, "smartPickInfo")
        const flow = hero.parent
        compare(watch.parent, flow)
        flow.forceLayout()
        verify(hero.fitContent)
        compare(hero.width, hero.implicitWidth)
        verify(toggle.height >= 48 && info.width >= 48 && info.height >= 48)
        if (watch.width + flow.spacing + hero.width <= flow.width) {
            compare(hero.y, watch.y)
            verify(hero.x >= watch.x + watch.width)
        } else {
            compare(hero.x, 0)
            verify(hero.y >= watch.y + watch.height)
        }
        verify(hero.x + hero.width <= flow.width)
        const library = flow.children.find(item => item.world === "theatre")
        verify(library && library.visible)
        verify(library.x + library.width <= flow.width)
        if (hero.x + hero.width + flow.spacing + library.width > flow.width)
            verify(library.y >= hero.y + hero.height)

        host.width = data.height
        host.height = data.width
        tryVerify(() => !page.narrowPortrait && !hero.visible && ledger.visible)
        host.androidHost = false
        host.width = 1280
        host.height = 720
        tryVerify(() => page.width === 1280 && !page.narrowPortrait && !hero.visible && ledger.visible)
    }

    function test_episodeRowsAndSeasonSelection_data() { return viewports() }

    function test_episodeRowsAndSeasonSelection(data) {
        const descriptions = [
            "Galadriel is disturbed by signs of an ancient evil’s return; Arondir makes an unsettling discovery; Elrond is presented with an intriguing new venture.",
            "A visitor brings news.",
            ""
        ]
        const episodes = [
            ...Array.from({length: 60}, (_, i) => ({
                id: "tt7631058:1:" + (i + 1), sourceSeason: 1, sourceEpisode: i + 1,
                absoluteNumber: i + 1, kind: "episode", mapped: true,
                title: ["A Shadow of the Past", "Adrift", "Adar"][i % 3],
                overview: descriptions[i % 3], released: "2022-09-01"
            })),
            { id: "tt7631058:2:1", sourceSeason: 2, sourceEpisode: 1, absoluteNumber: 61,
              kind: "episode", mapped: true, title: "Elven Kings Under the Sky" },
            { id: "tt7631058:0:1", sourceSeason: 0, sourceEpisode: 1, kind: "special",
              title: "The Making of The Rings of Power", overview: "A look inside Middle-earth." }
        ]
        const page = makePage(data, {
            mediaType: "series", title: "The Rings of Power", loading: false,
            banner: Qt.resolvedUrl("../../assets/wallpaper/sagas/lord-of-the-rings.jpg"),
            synopsis: "Darkness rises again across Middle-earth."
        })
        page.mediaType = "series"
        page.loading = false
        page.animeOrder = { absoluteComplete: true, defaultOrder: "seasons", episodes }
        page.seasons = [1, 2, 0]
        page.activeSeason = 1
        const flick = findChild(page, "theatreSeriesScroll")
        tryCompare(page, "episodes", episodes.slice(0, 60))
        const geometry = findChild(page, "theatreEpisodeGeometry")
        tryVerify(() => geometry.active)
        tryVerify(() => page.measuredEpisodes, 5000, "Geometry entries " + geometry.entries.length
            + ", active " + geometry.active + ", width " + geometry.copyWidth + ", offsets " + geometry.offsets.length)
        page.scrollToEpisodesTop()
        const menu = findChild(page, "theatreSeasonMenuButton")
        verify(menu.visible)
        verify(findChild(page, "theatreHeroSmartPick").visible)
        verify(!findChild(page, "theatreLedgerSmartPick").visible)
        const first = findChild(page, "theatreEpisodeCopy_0")
        const second = findChild(page, "theatreEpisodeCopy_1")
        const third = findChild(page, "theatreEpisodeCopy_2")
        tryVerify(() => first.height > second.height && second.height > third.height)
        for (const copy of [first, second, third]) {
            const row = copy.parent
            const gap = row.height - copy.y - copy.height
            verify(gap >= 11 && gap <= 14, "episode copy gap " + gap)
        }
        const rail = findChild(page, "theatreNextUpRail")
        verify(rail && !rail.visible)
        verify(first.children.some(child => String(child.text).startsWith("Next up")))
        page.scrollToEpisodeIndex(45)
        tryVerify(() => !!findChild(page, "theatreEpisodeCopy_45"))
        verify(page.liveEpisodeDelegateCount < 40)
        compare(page.episodeIndexAtOffset(page.episodeOffsetForIndex(45)), 45)

        page.scrollToEpisodesTop()
        mouseClick(menu)
        tryVerify(() => page.seasonMenuOpen)
        const specials = findChild(page, "theatreSeasonMenu_0")
        verify(specials)
        mouseClick(specials)
        tryCompare(page, "activeSeason", 0)
        compare(page.episodes.length, 1)
        compare(page.episodes[0].kind, "special")

        const absolute = findChild(page, "theatreOrderAbsolute")
        mouseClick(absolute)
        tryCompare(page, "effectiveEpisodeOrder", "absolute")
        verify(!menu.visible)
        compare(page.episodes.length, 61)
        mouseClick(findChild(page, "theatreOrderSeasons"))
        tryCompare(page, "effectiveEpisodeOrder", "seasons")
        compare(page.activeSeason, 0)
        verify(menu.visible)

        host.width = data.height
        host.height = data.width
        tryVerify(() => !host.narrowPortrait && !menu.visible)
        compare(page.activeSeason, 0)
        verify(findChild(page, "theatreSeason_0").visible)
        verify(!page.measuredEpisodes)
        compare(page.compactEpisodeRowHeight, data.file === "TheatreSeries" ? 104 : 96)
        compare(page.episodeOffsetForIndex(1), data.file === "TheatreSeries" ? 148 : 96)
        host.width = data.width
        host.height = data.height
        tryVerify(() => host.narrowPortrait && menu.visible && page.measuredEpisodes)
        compare(page.activeSeason, 0)
        compare(page.seasonLabel(), "Specials")
        verify(flick.contentY >= 0)
    }
}
