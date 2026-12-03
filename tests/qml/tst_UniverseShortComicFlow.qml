import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: harness
    width: 1280
    height: 720
    App.WizardingWorldPage {
        id: world
        anchors.fill: parent
        universeName: "Percy Jackson"
        reducedMotion: true
    }
    SignalSpy { id: comic; target: world; signalName: "comicsArchiveRequested" }

    TestCase {
        name: "UniverseShortComicFlow"
        when: windowShown

        function visitSection(name) {
            const section = findChild(world, "wizarding" + name + "Section")
            verify(section && section.available, name)
            world.revealSection(section, false)
            tryCompare(section, "ready", true, 15000)
            const scroll = findChild(world, "wizardingScroll")
            tryVerify(() => Math.abs(scroll.contentY - Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                section.mapToItem(scroll.contentItem, 0, 0).y - world.sectionOffset))) < 2)
        }
        function test_readingSequences_data() {
            return [
                {tag: "Percy", universe: "Percy Jackson", sizes: [5, 4, 3]},
                {tag: "Dune", universe: "Dune", sizes: [3, 3, 3, 3, 3, 3]}
            ]
        }
        function test_readingSequences(data) {
            world.universeName = data.universe
            compare(world.comicChronologyGroups.map(group => group.items.length), data.sizes)
            const section = findChild(world, "wizardingComicsSection")
            visitSection("Comics")
            const flow = findChild(world, "wizardingChronologicalComics")
            verify(section && flow)
            verify(flow.forceGlassTable)
            for (let g = 0; g < data.sizes.length; ++g) {
                findChild(world, "wizardingComicSeriesTab_" + g).triggered()
                const ids = world.comicChronologyGroups[g].items.map(work => work.id)
                compare(flow.volumes.map(work => work.id), ids)
                compare(flow.shortSeries, false)
                flow.selectIndex(0, true)
                tryCompare(flow, "liveCount", data.sizes[g])
                world.revealSection(section)
                for (let i = 0; i < ids.length; ++i) {
                    tryVerify(() => {
                        const card = findChild(flow, "tankobanVolumeCard_" + (i + 1))
                        return card && card.visible && card.enabled && card.width > 0
                            && card.reflectionStrength > 0
                    }, 5000, "Glass-table volume visible: " + ids[i])
                }
                for (let i = 0; i < ids.length; ++i) {
                    flow.selectIndex(i, true)
                    let card
                    tryVerify(() => {
                        card = findChild(flow, "tankobanVolumeCard_" + (i + 1))
                        return card && card.visible && card.enabled
                            && Math.abs(card.mapToItem(flow, card.width / 2, 0).x - flow.width / 2) < 2
                    }, 5000, "Centered volume: " + ids[i])
                    comic.clear()
                    mouseClick(card)
                    tryCompare(comic, "count", 1, 2000)
                    compare(comic.signalArguments[0][0].id, ids[i])
                }
            }
        }
    }
}
