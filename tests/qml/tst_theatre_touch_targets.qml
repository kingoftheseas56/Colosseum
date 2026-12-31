import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    name: "TheatreTouchTargets"
    when: windowShown

    Window {
        id: host
        visible: true
        height: 760
        property bool androidHost: true
        property bool desktopPresentation: true
        property bool narrowPortrait: androidHost
    }

    Component {
        id: seriesFixture
        App.TheatreSeries {
            anchors.fill: parent
            property var actions: []
            function openEpisodeForPlay(episode) { actions.push("play:" + episode.id) }
            function openEpisodeDownload(episode) { actions.push("download:" + episode.id) }
        }
    }
    Component { id: sourceFixture; App.SourcesSheet { anchors.fill: parent } }
    Component {
        id: shelfFixture
        App.TheatreSeeAllPage {
            anchors.fill: parent
            anchors.leftMargin: 54
            anchors.rightMargin: 54
            pageLoader: (pin, offset, limit, options, done) => {
                done({ items: [], hasMore: false })
            }
        }
    }
    Component { id: backSpy; SignalSpy { signalName: "backRequested" } }

    function viewports() {
        return [{ tag: "320", width: 320, phone: true, target: 44 },
                { tag: "360", width: 360, phone: true, target: 44 },
                { tag: "desktop", width: 1280, phone: false, target: 38 }]
    }

    function show(component, data, properties) {
        host.androidHost = data.phone
        host.width = data.width
        host.requestActivate()
        const view = createTemporaryObject(component, host.contentItem, properties)
        verify(view)
        verify(waitForRendering(view))
        return view
    }

    function test_episodeAndSeasonTargets_data() { return viewports() }

    function test_episodeAndSeasonTargets(data) {
        const seasons = Array.from({ length: 11 }, (_, index) => index + 1)
        const episodes = Array.from({ length: seasons.length * 6 }, (_, index) => {
            const season = seasons[Math.floor(index / 6)]
            const episode = index % 6 + 1
            return {
                id: "tt7631058:" + season + ":" + episode,
                sourceSeason: season, sourceEpisode: episode, absoluteNumber: index + 1,
                kind: "episode", mapped: true, title: "A Shadow of the Past"
            }
        })
        const page = show(seriesFixture, data, { title: "The Rings of Power" })
        page.mediaType = "series"
        page.loading = false
        page.animeOrder = { absoluteComplete: true, defaultOrder: "seasons", episodes }
        page.seasons = seasons
        page.activeSeason = 1
        tryCompare(page, "episodes", episodes.slice(0, 6))
        if (data.phone)
            tryCompare(page, "measuredEpisodes", true)
        const season = findChild(page, "theatreSeasonMenuButton")
        tryVerify(() => season && season.visible)
        page.scrollToEpisodesTop()
        verify(season.height >= data.target)
        if (data.phone) {
            mouseClick(season, season.width / 2, 1)
        } else {
            compare(season.height, 38)
            page.openSeasonMenu(null)
        }
        tryCompare(page, "seasonMenuOpen", true)
        tryVerify(() => !!findChild(page, "theatreSeasonMenu_2"))
        const secondSeason = findChild(page, "theatreSeasonMenu_2")
        if (data.phone) {
            verify(secondSeason.height >= data.target)
            mouseClick(secondSeason, secondSeason.width / 2, secondSeason.height - 1)
        } else {
            compare(secondSeason.height, 36)
            page.activateSeasonMenu(1)
        }
        tryCompare(page, "activeSeason", 2)

        const id = episodes[6].id
        tryVerify(() => !!findChild(page, "theatreEpisodePlay_" + id))
        const play = findChild(page, "theatreEpisodePlay_" + id)
        const download = findChild(page, "theatreEpisodeDownload_" + id)
        const thumb = findChild(page, "theatreEpisodeThumb_0")
        verify(play && download && thumb)
        // The stock QML runner has no Download service. Exercise hit routing with
        // the normal Download target present and capture the requested operation.
        download.visible = true
        verify(play.width >= data.target && play.height >= data.target)
        verify(download.width >= data.target && download.height >= data.target)
        verify(thumb.width > 0 && thumb.x + thumb.width <= play.x)
        verify(play.x + play.width <= download.x)
        verify(download.x + download.width <= download.parent.width)
        if (!data.phone) {
            compare(play.width, 38)
            compare(download.width, 38)
            return
        }
        mouseClick(play, play.width - 1, 1)
        mouseClick(download, 1, download.height - 1)
        mouseClick(thumb)
        compare(page.actions, ["play:" + id, "download:" + id, "play:" + id])
    }

    function test_wrappedQualityTargets_data() { return viewports() }

    function test_wrappedQualityTargets(data) {
        const qualities = ["4K", "1080p", "720p", "SD"]
        const rows = qualities.map((quality, index) => ({
            infoHash: "hash" + index, fileIdx: 0, quality, addonName: "Fixture",
            release: "Example.Release." + index + ".mkv", seeders: 10 + index
        }))
        const sheet = show(sourceFixture, data, {
            title: "Example film", smartPlayQuality: "off", rows, open: true
        })
        const pills = ["all", ...qualities].map(quality => findChild(sheet, "sourceQuality_" + quality))
        verify(pills.every(pill => pill && pill.visible))
        const flow = pills[0].parent
        flow.forceLayout()
        const list = findChild(sheet, "sourcesSheetList")
        verify(list && list.height > 0)
        verify(list.mapToItem(sheet, 0, 0).y >= flow.mapToItem(sheet, 0, flow.height).y)
        for (let i = 0; i < pills.length; ++i) {
            const pill = pills[i]
            verify(pill.width >= data.target && pill.height >= data.target)
            verify(pill.x >= 0 && pill.x + pill.width <= flow.width)
            mouseClick(pill, pill.width / 2, pill.height - 1)
            compare(sheet.qualityFilter, ["all", ...qualities][i])
        }
        if (data.phone)
            verify(pills[pills.length - 1].y > pills[0].y)
        else
            compare(pills[0].height, 38)
    }

    function test_seeAllBack_data() { return viewports() }

    function test_seeAllBack(data) {
        const page = show(shelfFixture, data, {
            pin: { title: "A long catalogue title for a narrow header", sourceKind: "extension",
                   extName: "An equally long extension name" }
        })
        const back = findChild(page, "theatreSeeAllBack")
        const heading = findChild(page, "theatreSeeAllHeading")
        verify(back && heading)
        verify(back.width >= data.target && back.height >= data.target)
        if (!data.phone)
            compare(back.height, 40)
        verify(heading.x >= back.parent.x + back.width)
        verify(heading.x + heading.width <= page.width)
        const spy = createTemporaryObject(backSpy, page, { target: page })
        mouseClick(back, back.width - 1, 1)
        compare(spy.count, 1)
    }
}
