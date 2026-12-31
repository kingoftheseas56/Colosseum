import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    name: "TankobanPhoneTouchTargets"
    when: windowShown

    Window {
        id: host
        width: 360; height: 800; visible: true
        property bool narrowPortrait: true
        readonly property bool androidHost: narrowPortrait
        readonly property bool desktopPresentation: !narrowPortrait
        Item { id: surface; anchors.fill: parent }
    }

    Component {
        id: services
        QtObject {
            property bool tankorentMangaEnabled: true
            property int revision: 0
            property var downloaded: []
            property var cancelled: []
            property var removed: []

            function installed() { return [] }
            function statusOf(id) { return { state: "none" } }
            function downloadChapter(id, seriesId, title, label) { downloaded = downloaded.concat(id) }
            function cancel(id) { cancelled = cancelled.concat(id) }
            function remove(id) { removed = removed.concat(id); return { success: true } }
            function cancelDownload(id) { cancel(id) }
            function cancelTorrentSourceSearch(id) {}
            function deleteIssue(id) { return remove(id) }
        }
    }

    Component {
        id: chapterPage
        App.MangaChapterSeriesView {
            anchors.fill: parent
            seriesTitle: "Series"
            newest: true
            chapterLanguages: [{ code: "en", label: "English" }]
            cinematicAvailable: true
            batchAvailable: true
            chapters: Array.from({ length: 12 }, (_, i) => ({ id: "ch" + (i + 1), number: i + 1 }))
            property var read: []
            onReadChapterRequested: (chapterId) => read = read.concat(chapterId)
        }
    }

    Component { id: mangaPage; App.MangaTankobanSourcesPage { anchors.fill: parent } }
    Component { id: comicPage; App.ComicTorrentSourcesPage { anchors.fill: parent } }
    Component { id: openSpy; SignalSpy { signalName: "openRequested" } }

    function checkSquare(item, size) {
        verify(item && item.visible)
        compare(item.width, size)
        compare(item.height, size)
    }

    function checkHorizontalFit(item, container) {
        const x = item.mapToItem(container, 0, 0).x
        verify(x >= 0 && x + item.width <= container.width, item.objectName + " fits horizontally")
    }

    function tap(item, x, y) {
        touchEvent(item).press(0, item, x, y).commit()
        touchEvent(item).release(0, item, x, y).commit()
    }

    function test_chapters_data() {
        return [
            { tag: "chapter-320", width: 320, comic: false, phone: true },
            { tag: "issue-360", width: 360, comic: true, phone: true },
            { tag: "desktop", width: 1280, comic: false, phone: false },
            { tag: "narrow-desktop", width: 740, comic: false, phone: false }
        ]
    }

    function test_chapters(data) {
        host.width = data.width
        host.narrowPortrait = data.phone
        const backend = createTemporaryObject(services, surface)
        const page = createTemporaryObject(chapterPage, surface, { downloader: backend, comic: data.comic })
        verify(page)
        tryVerify(() => !!findChild(page, "mangaChapterDownload_ch12"))

        const list = findChild(page, "mangaChapterScroll")
        const language = findChild(page, "mangaLanguageCombo")
        const read = findChild(page, "mangaChapterRead_ch12")
        const download = findChild(page, "mangaChapterDownload_ch12")
        const cinematic = findChild(page, "mangaChapterCinematic_ch12")
        const body = findChild(page, "mangaChapterRow_ch12")
        checkSquare(language, data.phone ? 44 : 38)
        for (const action of [read, download, cinematic]) {
            checkSquare(action, data.phone ? 44 : 42)
            compare(action.iconSize, 19)
            checkHorizontalFit(action, page)
        }
        verify(read.x + read.width <= download.x && download.x + download.width <= cinematic.x)

        page.selecting = true
        page.selected = { ch12: page.chapters[11] }
        wait(0)
        for (const name of ["mangaChapterSearch", "mangaChapterBatch", "mangaLanguageCombo",
                            "mangaChapterOrder", "mangaChapterSelect"]) {
            const tool = findChild(page, name)
            verify(tool && tool.visible)
            checkHorizontalFit(tool, page)
        }
        page.clearSelection()
        if (!data.phone) return

        verify(body.mapToItem(page, 0, body.height).y <= download.mapToItem(page, 0, 0).y)
        const rowIndex = page.rows.findIndex(row => row.chapter?.id === "ch12")
        list.positionViewAtIndex(rowIndex, ListView.Center)
        wait(0)
        tap(body, 24, 24)
        tap(read, 2, 1)
        compare(page.read, ["ch12", "ch12"])

        const before = list.contentY
        const p = download.mapToItem(page, 2, 1)
        const flick = touchEvent(page)
        flick.press(0, page, p.x, p.y).commit()
        flick.move(0, page, p.x, p.y - 28).commit()
        wait(20)
        flick.move(0, page, p.x, p.y - 64).commit()
        wait(20)
        flick.move(0, page, p.x, p.y - 100).commit()
        flick.release(0, page, p.x, p.y - 100).commit()
        tryVerify(() => list.contentY > before + 20,
                  1000, "Flick starting on Download moves the chapter list")
        compare(backend.downloaded, [])
        compare(page.read, ["ch12", "ch12"])

        list.cancelFlick()
        list.positionViewAtIndex(rowIndex, ListView.Center)
        wait(0)
        tap(download, 2, 1)
        compare(backend.downloaded, ["ch12"])
    }

    function test_sources_data() {
        return [
            { tag: "manga-320", width: 320, manga: true },
            { tag: "manga-360", width: 360, manga: true },
            { tag: "comic-320", width: 320, manga: false },
            { tag: "comic-360", width: 360, manga: false }
        ]
    }

    function test_sources(data) {
        host.width = data.width
        host.narrowPortrait = true
        const backend = createTemporaryObject(services, surface)
        const page = data.manga ? createTemporaryObject(mangaPage, surface, { service: backend, extensionsRef: backend })
                                : createTemporaryObject(comicPage, surface, { comicsApi: backend })
        verify(page)
        page.context = { issueId: "id", volumeId: "id", seriesTitle: "Series", editionTitle: "Edition" }
        page.rows = [{ infoHash: "hash", kind: "nyaa", releaseTitle: "Complete Edition", title: "Complete Edition",
                       sourceName: "Long comics source name", confidence: "strong", evidence: ["ISSUES"],
                       coverage: true, uploader: "Long uploader name", trustTier: 1, digital: true,
                       indexed: true, tier: 1, verifiedVolumeIds: ["id"] }]
        page.open = true
        const prefix = data.manga ? "tankoban" : "comic"
        const list = findChild(page, prefix + "SourcesList")
        const actionName = prefix + "SourcePhoneAction_0"
        const downloadName = data.manga ? "tankobanSourceDownload_0" : "comicSourceDownload"
        const setState = done => {
            if (data.manga) {
                page.pickedHash = "hash"
                page.liveIds = ["id"]
                page.livePhase = done ? "done" : "live"
            } else {
                page.activeKey = "hash"
                page.issueState = done ? "done" : "downloading"
            }
        }
        setState(false)
        tryVerify(() => list.currentItem && findChild(list.currentItem, actionName)?.visible)
        const row = list.currentItem
        const action = findChild(row, actionName)
        const launch = findChild(row, downloadName)
        checkSquare(action, 44)
        checkHorizontalFit(action, row)
        tap(action, 1, 22)
        compare(backend.cancelled, ["id"])
        tryCompare(action, "visible", false)

        setState(true)
        tryCompare(action, "visible", true)
        wait(0)
        checkSquare(launch, 48)
        verify(action.mapToItem(row, action.width, 0).x <= launch.mapToItem(row, 0, 0).x)
        const evidence = findChild(row, prefix + "SourceEvidence")
        const metadata = evidence.parent
        verify(metadata.mapToItem(row, metadata.width, 0).x <= action.mapToItem(row, 0, 0).x,
               "Metadata fits to the left of the active action")
        verify(metadata.y >= 0 && metadata.y + metadata.height <= row.height,
               "Metadata height " + metadata.height + " at y=" + metadata.y + " fits row height " + row.height)
        for (const label of metadata.children[0].children)
            verify(label.x + label.width <= metadata.width,
                   label.text + " at x=" + label.x + " with width " + label.width
                       + " fits inside the metadata width " + metadata.width)

        tap(action, 1, 22)
        compare(backend.removed, [])
        verify(row.deleteArmed)
        tap(action, 1, 22)
        compare(backend.removed, ["id"])

        const opened = createTemporaryObject(openSpy, surface, { target: page })
        setState(true)
        tryCompare(launch, "visible", true)
        tap(launch, 24, 24)
        compare(opened.count, 1)
        compare(opened.signalArguments[0][0], "id")
        compare(backend.removed, ["id"])
    }
}
