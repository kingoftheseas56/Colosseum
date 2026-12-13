import QtQuick
import QtTest

TestCase {
    id: test
    name: "TankobanChapterRemoval"
    when: windowShown
    visible: true
    width: win.width
    height: 900

    property var win: ({ width: 1280, androidHost: false })

    Component {
        id: fakeDownloader
        QtObject {
            property string state: "done"
            property bool refuseRemoval: true
            property var removals: []
            property var issueRemovals: []
            property var downloads: []
            property var cancellations: []
            signal removed(string id)
            signal progress(string id, int done, int total)

            function statusOf(id) { return { state: state } }
            function localPages(id) { return [] }
            function fetchThumb(seriesId, chapterId) {}
            function downloadChapter(id, seriesId, title, label) {
                downloads = downloads.concat(id)
                state = "downloading"
                progress(id, 0, 10)
            }
            function cancelDownload(id) { cancellations = cancellations.concat(id) }
            function deleteIssue(id) {
                issueRemovals = issueRemovals.concat(id)
                if (refuseRemoval)
                    return { success: false, message: "Download location unavailable." }
                state = "none"
                removed(id)
                return { success: true }
            }
            function deleteChapter(id) {
                removals = removals.concat(id)
                if (refuseRemoval)
                    return { success: false, message: "Download location unavailable." }
                state = "none"
                removed(id)
                return { success: true }
            }
        }
    }

    function test_comicIssueRemoval() {
        win = { width: 1280, androidHost: false }
        const downloader = createTemporaryObject(fakeDownloader, test)
        const component = Qt.createComponent("../../qml/ComicSeries.qml")
        compare(component.status, Component.Ready, component.errorString())
        const view = createTemporaryObject(component, test, {
            width: win.width, height: height, gcdId: 42, comicsRef: downloader,
            bakedReleases: [{ id: "issue-7", name: "Issue 7", cover: "qrc:/fixture.svg", sizeMB: 1 }]
        })
        verify(view)
        const action = findChild(view, "comicDownloadAction_issue-7")
        const keyboard = findChild(view, "comicDownloadKeyboard_issue-7")
        const dialog = findChild(view, "tankobanIssueRemovalDialog")
        verify(action && keyboard && dialog)
        const confirm = findChild(dialog.contentItem, "confirmTankobanChapterRemoval")
        const cancel = findChild(dialog.contentItem, "cancelTankobanChapterRemoval")
        wait(30)

        tap(action)
        tryCompare(dialog, "opened", true)
        compare(dialog.chapterLabel, "Issue 7")
        tryCompare(cancel, "activeFocus", true)
        compare(downloader.issueRemovals, [])
        compare(view.openChapterId, "")
        verify(view.dismissIssueRemoval())
        tryCompare(dialog, "visible", false)
        compare(downloader.issueRemovals, [])
        tryCompare(keyboard, "activeFocus", true)

        keyClick(Qt.Key_Return)
        tryCompare(dialog, "opened", true)
        mouseClick(confirm)
        compare(downloader.issueRemovals, ["issue-7"])
        compare(downloader.removals, [])
        compare(downloader.state, "done")
        compare(dialog.errorText, "Download location unavailable.")
        verify(dialog.visible)
        downloader.refuseRemoval = false
        mouseClick(confirm)
        tryCompare(dialog, "visible", false)
        compare(downloader.issueRemovals, ["issue-7", "issue-7"])
        compare(downloader.removals, [])
        compare(downloader.state, "none")
    }

    function test_removal_data() {
        return [
            { tag: "default-desktop", file: "MangaChapterSeriesView.qml", input: "mouse", width: 1280 },
            { tag: "default-phone", file: "MangaChapterSeriesView.qml", input: "touch", width: 360 },
            { tag: "rebuilt-keyboard", file: "TankobanChapterList.qml", input: "keyboard", width: 1280 }
        ]
    }

    function tap(item) {
        const x = item.width / 2
        const y = item.height / 2
        touchEvent(item).press(0, item, x, y).commit()
        touchEvent(item).release(0, item, x, y).commit()
    }

    function test_removal(row) {
        win = { width: row.width, androidHost: row.input === "touch" }
        const downloader = createTemporaryObject(fakeDownloader, test)
        const component = Qt.createComponent("../../qml/" + row.file)
        compare(component.status, Component.Ready, component.errorString())
        const view = createTemporaryObject(component, test, {
            width: row.width, height: height, seriesId: "mal:42", seriesTitle: "Fixture",
            chapters: [{ id: "chapter-7", number: 7, name: "Chapter 7" }], downloader: downloader
        })
        verify(view)
        let reads = 0
        view.readChapterRequested.connect(function() { reads++ })
        const action = findChild(view, "mangaChapterDownload_chapter-7")
        const dialog = findChild(view, "tankobanChapterRemovalDialog")
        verify(action && dialog)
        const cancel = findChild(dialog.contentItem, "cancelTankobanChapterRemoval")
        const confirm = findChild(dialog.contentItem, "confirmTankobanChapterRemoval")
        verify(cancel && confirm)
        // Resolve the new view's layouts before placing pointer input.
        wait(30)
        verify(action.visible && action.width > 0 && action.height > 0)
        const point = action.mapToItem(test, action.width / 2, action.height / 2)
        verify(point.x >= 0 && point.x < width && point.y >= 0 && point.y < height,
               "chapter action lies outside the test viewport: " + point)

        if (row.input === "touch") {
            tap(action)
        } else if (row.input === "keyboard") {
            action.forceActiveFocus()
            keyClick(Qt.Key_Return)
        } else {
            mouseClick(action)
        }
        tryCompare(dialog, "opened", true)
        verify(dialog.width + 32 <= row.width, "confirmation fits the active viewport")
        compare(dialog.chapterLabel, "Chapter 7")
        tryCompare(cancel, "activeFocus", true)
        compare(reads, 0)
        compare(downloader.removals, [])
        if (row.input === "touch")
            tap(cancel)
        else if (row.input === "keyboard")
            keyClick(Qt.Key_Escape)
        else
            mouseClick(cancel)
        tryCompare(dialog, "visible", false)
        compare(downloader.removals, [])
        compare(downloader.state, "done")

        action.forceActiveFocus()
        keyClick(Qt.Key_Return)
        tryCompare(dialog, "opened", true)
        keyClick(Qt.Key_Tab)
        tryCompare(confirm, "activeFocus", true)
        keyClick(Qt.Key_Return)
        compare(downloader.removals, ["chapter-7"])
        compare(downloader.state, "done")
        compare(dialog.errorText, "Download location unavailable.")
        verify(dialog.visible)
        verify(action.accessibleName.startsWith("Remove download"))

        downloader.refuseRemoval = false
        mouseClick(confirm)
        tryCompare(dialog, "visible", false)
        compare(downloader.removals, ["chapter-7", "chapter-7"])
        compare(downloader.state, "none")
        tryCompare(action, "activeFocus", true)
        verify(action.accessibleName.startsWith("Download "))

        keyClick(Qt.Key_Return)
        compare(downloader.downloads, ["chapter-7"])
        keyClick(Qt.Key_Return)
        compare(downloader.cancellations, ["chapter-7"])
        verify(!dialog.visible)
    }
}
