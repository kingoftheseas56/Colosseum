import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/comicreader" as Reader

TestCase {
    name: "PortraitManga"

    Component {
        id: fixture
        Window {
            id: host
            width: 390
            height: 844
            visible: true
            property bool androidHost: true
            readonly property alias narrowPortrait: metrics.narrowPortrait
            property alias item: surface.item
            property alias sourceComponent: surface.sourceComponent

            App.AdaptiveLayout {
                id: metrics
                androidHost: host.androidHost
                viewportWidth: host.width
                viewportHeight: host.height
            }
            Loader { id: surface; anchors.fill: parent }
        }
    }

    Component {
        id: room
        App.MangaReadingRoom {
            seriesId: "fixture"
            seriesTitle: "One Piece"
            collectionEntry: ({id: "fixture", title: seriesTitle})
            synopsis: "A pirate crew sets sail to find a treasure. ".repeat(15)
            service: QtObject {
                function volumesForSeries(seriesId) {
                    return Array.from({ length: 113 }, (_, index) => ({
                        id: "vol" + (index + 1), number: String(index + 1), title: ""
                    }))
                }
                function statusOf(volumeId) { return {state: "none"} }
            }
        }
    }

    Component {
        id: sharedHeader
        App.MangaSeriesSharedHeader {
            seriesTitle: "One Piece"
            chapterLanguages: [{ code: "en", label: "English" }]
        }
    }
    Component { id: reader; Reader.ComicReaderCommandBar {} }
    Component { id: commandSpy; SignalSpy { signalName: "commandTriggered" } }

    function test_portraitTraysHugPillsInBothModes() {
        const host = createTemporaryObject(fixture, null, {sourceComponent: sharedHeader, width: 360})
        verify(host && host.narrowPortrait)
        const header = host.item
        const modes = findChild(header, "mangaSeriesModeSwitch")
        const volume = findChild(modes, "mangaModeTankoban")
        const chapter = findChild(modes, "mangaModeChapter")
        const languages = findChild(header, "mangaLanguageSelector")
        const combo = findChild(languages, "mangaLanguageCombo")
        tryCompare(header, "width", 360)
        tryCompare(modes, "width", volume.width + chapter.width + 8)
        compare(modes.height, volume.height + 8)
        compare(languages.height, combo.height + 8)
        verify(languages.width < modes.width)
        verify(!combo.enabled)
        header.tankobanMode = false
        verify(combo.enabled)
        compare(combo.displayText, "Default · English")
        tryVerify(() => languages.width <= header.width - 2 * header.contentMargin + 0.5, 2000,
            `Language tray ${languages.width} in ${header.width - 2 * header.contentMargin}`)
        header.allowTankobanMode = false
        tryCompare(modes, "width", chapter.width + 8)
    }

    function test_volumeArtFollowsItsHeading() {
        const host = createTemporaryObject(fixture, null, {sourceComponent: room})
        const page = host.item
        const header = findChild(page, "mangaSeriesSharedHeader")
        const actions = findChild(header, "mangaSeriesHeaderActions")
        const collect = findChild(header, "mangaAddToCollections")
        const bookmark = findChild(header, "mangaSeriesLibraryButton")
        const shelf = findChild(page, "readingRoomLibrary")
        const heading = findChild(shelf, "volumeFlowHead")
        const flow = findChild(shelf, "volumeFlow")
        const scroll = findChild(page, "mangaReadingRoomScroll")

        verify(host.narrowPortrait)
        // Make the production bookmark visible without the native Collections context.
        bookmark.visible = true
        tryCompare(header, "actionsInline", true)
        compare(collect.parent, actions)
        compare(bookmark.parent, actions)
        tryVerify(() => collect.x >= bookmark.x + bookmark.width
                  || bookmark.x >= collect.x + collect.width)
        tryCompare(shelf, "renderedCount", 113)
        tryVerify(() => flow.liveCount > 0)
        const gap = flow.mapToItem(shelf, 0, flow.tableY - flow.centerHeight).y - heading.height
        verify(gap < 100, "first cover begins " + gap + "px below the heading")
        verify(page.scrollsContent)
        verify(scroll.contentHeight - header.height < 400)
        verify(shelf.currentActionLabel.endsWith("1"))

        page.seriesTitle = "A long title that needs all of the available space for reading"
        tryCompare(header, "actionsInline", false)
        compare(collect.parent, actions)
        verify(actions.width <= host.width)

        host.androidHost = false
        host.width = 1280
        host.height = 720
        tryCompare(header, "height", 263)
        verify(!page.scrollsContent)
        verify(collect.parent !== actions)
        compare(collect.horizontalInset, 17)
    }

    function test_readerCommands_data() {
        return [
            {tag: "narrow", width: 320, layout: "single_page", order: "ltr"},
            {tag: "portrait", width: 390, layout: "paired_pages", order: "rtl"},
            {tag: "tall", width: 413, layout: "long_strip", order: "rtl"}
        ]
    }

    function test_readerCommands(data) {
        const host = createTemporaryObject(fixture, null, {sourceComponent: reader, width: data.width})
        const bar = host.item
        const spy = createTemporaryObject(commandSpy, null, {target: bar})
        bar.height = bar.implicitHeight
        bar.layout = data.layout
        bar.order = data.order
        bar.activeOverlay = "layout"
        bar.bookmarked = true
        tryVerify(() => bar.anchorFor("bookmark") > 0)

        for (const name of bar.commands) {
            const item = findChild(bar, "readerCommand_" + name)
            const label = item.children.find(child => child.text === bar.labelFor(name))
            const origin = item.mapToItem(bar, 0, 0)
            verify(origin.x >= 0 && origin.x + item.width <= bar.width, name + " fits")
            verify(label.visible && label.y + label.contentHeight <= item.height,
                   name + " label fits inside the command height")
            const x = bar.anchorFor(name)
            verify(Math.abs(x - (origin.x + item.width / 2)) < 1, name + " has a correct popover anchor")
            mouseClick(bar, Math.round(x), Math.round(item.height / 2))
            compare(spy.signalArguments[spy.count - 1][0], name)
        }
        compare(spy.count, bar.commands.length)

        host.androidHost = false
        host.width = 1280
        tryVerify(() => bar.anchorFor("bookmark") > 600)
        for (const name of bar.commands) {
            const item = findChild(bar, "readerCommand_" + name)
            const label = item.children.find(child => child.text === bar.labelFor(name))
            verify(label.visible && label.x > 0, "desktop label remains beside its icon")
        }
    }
}
