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
        id: chapters
        App.MangaChapterSeriesView {
            seriesTitle: "One Piece"
            chapterLanguages: [{ code: "en", label: "English" }]
        }
    }
    Component { id: reader; Reader.ComicReaderCommandBar {} }
    Component { id: commandSpy; SignalSpy { signalName: "commandTriggered" } }

    function test_chapterModeSwitchAndLanguageToolsFitPortrait() {
        const host = createTemporaryObject(fixture, null, {sourceComponent: chapters, width: 360})
        verify(host && host.narrowPortrait)
        const page = host.item
        const header = findChild(page, "mangaSeriesSharedHeader")
        const modes = findChild(header, "mangaSeriesModeSwitch")
        const volume = findChild(modes, "mangaModeTankoban")
        const chapter = findChild(modes, "mangaModeChapter")
        const combo = findChild(page, "mangaLanguageCombo")
        const order = findChild(page, "mangaChapterOrder")
        tryCompare(header, "width", 360)
        verify(modes.visible && volume.visible && chapter.visible)
        verify(chapter.highlighted && !volume.highlighted)
        verify(chapter.x >= volume.x + volume.width)
        verify(chapter.mapToItem(modes, chapter.width, 0).x <= modes.width)
        verify(combo.visible && combo.enabled)
        compare(findChild(header, "mangaLanguageCombo"), null)
        compare(combo.displayText, "Default · English")
        page.hasSeriesLanguageOverride = true
        compare(combo.displayText, "English")
        for (const control of [combo, order]) {
            const left = control.mapToItem(page, 0, 0).x
            verify(left >= 0 && left + control.width <= page.width)
        }
        page.allowTankobanMode = false
        tryCompare(modes, "visible", false)
    }

    function test_volumeLanesFollowHeaderAndAdaptToWidth() {
        const host = createTemporaryObject(fixture, null, {sourceComponent: room})
        const page = host.item
        tryVerify(() => !!page.keyboardHeader)
        const header = page.keyboardHeader
        const actions = findChild(header, "mangaSeriesHeaderActions")
        const collect = findChild(header, "mangaAddToCollections")
        const bookmark = findChild(header, "mangaSeriesLibraryButton")
        const shelf = findChild(page, "readingRoomLibrary")
        const heading = findChild(shelf, "volumeLaneTools")
        const scroll = findChild(page, "mangaReadingRoomScroll")

        verify(host.narrowPortrait)
        // Make the production bookmark visible without the native Collections context.
        bookmark.visible = true
        compare(collect.parent, actions)
        compare(bookmark.parent, actions)
        tryVerify(() => collect.x >= bookmark.x + bookmark.width || collect.y >= bookmark.y + bookmark.height)
        tryCompare(shelf, "renderedCount", 113)
        tryVerify(() => shelf.liveVolumeTiles > 0 && shelf.liveVolumeTiles < 12)
        const first = scroll.currentItem
        verify(first && first.compact)
        const gap = first.mapToItem(page, 0, 0).y - heading.mapToItem(page, 0, heading.height).y
        verify(Math.abs(gap) < 1, "first lane begins immediately below the toolbar")
        const art = findChild(first, "tankobanVolumeCard_1")
        const read = first.keyboardPrimary
        verify(read.mapToItem(first, 0, 0).y >= art.mapToItem(first, 0, art.height).y)
        verify(page.scrollsContent)
        shelf.jumpToNumber(90)
        tryCompare(scroll, "currentIndex", 89)
        compare(scroll.currentItem.volumeToken, "90")
        verify(shelf.liveVolumeTiles < 12)

        page.seriesTitle = "A long title that needs all of the available space for reading"
        compare(collect.parent, actions)
        verify(actions.width <= host.width)

        host.androidHost = false
        host.width = 1280
        host.height = 720
        tryVerify(() => !scroll.currentItem.compact)
        verify(page.scrollsContent)
        shelf.jumpToNumber(1)
        tryCompare(scroll, "currentIndex", 0)
        const desktopLane = scroll.currentItem
        const desktopCover = findChild(desktopLane, "tankobanVolumeCard_1")
        verify(desktopLane.keyboardPrimary.mapToItem(desktopLane, 0, 0).x
               > desktopCover.mapToItem(desktopLane, desktopCover.width, 0).x)
        compare(collect.parent, actions)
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
            const icon = findChild(item, "readerCommandIcon")
            const action = findChild(item, "readerCommandAction")
            const origin = item.mapToItem(bar, 0, 0)
            verify(origin.x >= 0 && origin.x + item.width <= bar.width, name + " fits")
            verify(icon && icon.visible && icon.y >= 0 && icon.y + icon.height <= item.height,
                   name + " icon fits inside the command height")
            compare(icon.kind, bar.glyphFor(name))
            verify(action && action.visible)
            compare(action.Accessible.name, bar.labelFor(name))
            const x = bar.anchorFor(name)
            verify(Math.abs(x - (origin.x + item.width / 2)) < 1, name + " has a correct popover anchor")
            mouseClick(bar, Math.round(x), Math.round(item.height / 2))
            compare(spy.count, bar.commands.indexOf(name) + 1)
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
