import QtQuick
import QtTest
import QtQuick.Window
import "../../qml"
import "../../qml/AddonClient.js" as AddonClient

// Theatre and Vinyl source rows act on their own download: Cancel while it runs,
// then Open and Delete (asks once) when it is done. Wide and phone rows.
Item {
    id: host
    width: 1280
    height: 672

    QtObject {
        id: store
        property var jobList: []
        property var videos: []
        property string cancelled: ""
        property string removedId: ""
        signal changed()
        signal libraryChanged()
        signal removed(string id)
        function jobs() { return jobList }
        function hasVideo(id) { return videos.some(v => v.id === id) }
        function downloadedVideos() { return videos }
        function cancelJob(id) { cancelled = id; jobList = jobList.filter(j => j.id !== id); changed() }
        function removeVideo(id) { removedId = id; videos = videos.filter(v => v.id !== id); libraryChanged(); return { success: true } }
    }
    SourcesSheet {
        id: sheet
        canDownloadFromRows: true
        downloadStore: store
    }
    Window {
        id: phoneWindow
        width: 390; height: 844
        visible: false
        property bool narrowPortrait: true
        SourcesSheet { id: phoneSheet; anchors.fill: parent; canDownloadFromRows: true; downloadStore: store }
    }
    SignalSpy { id: localPlays; target: sheet; signalName: "localMediaRequested" }
    SignalSpy { id: downloads; target: sheet; signalName: "downloadRequested" }

    TestCase {
        name: "SourcesSheetRowDownloads"
        when: windowShown
        readonly property string hash: "b".repeat(40)

        function init() {
            localPlays.clear(); downloads.clear()
            store.jobList = []; store.videos = []; store.cancelled = ""; store.removedId = ""
            sheet.rowDownloadState = null
            sheet.stayOpenOnDownload = false
            sheet.mode = "play"
            sheet.smartPlayQuality = "off"
            sheet.titleQueued = false
            sheet.title = "Row Downloads"
            sheet.subType = "movie"
            sheet.subId = "tt7654321"
            sheet.askedNames = ["Torrentio"]
            sheet.setTheatrePin(sheet.subId, "")
        }
        function cleanup() { sheet.hide(); sheet.rows = [] }
        function row() {
            return AddonClient.parseStream({ name: "Torrentio\n1080p", infoHash: hash, fileIdx: 0,
                title: "Row.Downloads.2026.1080p.WEB-DL\n👤 50 💾 2.0 GB ⚙️ 1337x" }, "Torrentio", 0)
        }
        function openRow() {
            sheet.rows = [row()]
            sheet.open = true
            const list = findChild(sheet, "sourcesSheetList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            waitForRendering(sheet)
            return list.itemAtIndex(0)
        }

        function test_theatre_row_cancels_opens_and_deletes() {
            let item = openRow()
            const wide = findChild(item, "sourceCancel_0")
            verify(wide !== null)
            verify(!wide.shown)
            sheet.downloadSource(0)
            compare(downloads.count, 1)
            store.jobList = [{ id: sheet.subId, infoHash: hash, state: "downloading", ratio: 0.4 }]
            store.changed()
            tryVerify(() => findChild(item, "sourceCancel_0").shown)
            compare(sheet.downloadNote(sheet.downloadInfo(sheet.rows[0])), "Downloading 40%")
            mouseClick(findChild(item, "sourceCancel_0"))
            compare(store.cancelled, sheet.subId)
            tryVerify(() => !findChild(item, "sourceCancel_0").shown)

            // Done: Open plays the file, Delete asks once then removes it.
            sheet.setTheatrePin(sheet.subId, hash)
            store.videos = [{ id: sheet.subId, path: "C:/Movies/row.mkv", missing: false }]
            store.libraryChanged()
            tryVerify(() => findChild(item, "sourceDelete_0").shown)
            const del = findChild(item, "sourceDelete_0")
            mouseClick(del)
            compare(store.removedId, "")
            mouseClick(del)
            compare(store.removedId, sheet.subId)

            store.videos = [{ id: sheet.subId, path: "C:/Movies/row.mkv", missing: false }]
            store.libraryChanged()
            sheet.setTheatrePin(sheet.subId, hash)
            sheet.rowDownloadRevision++
            sheet.activateSource(0)
            compare(localPlays.count, 1)
            compare(localPlays.signalArguments[0][0], "C:/Movies/row.mkv")
        }

        function test_another_rows_download_is_not_this_row() {
            const item = openRow()
            store.jobList = [{ id: sheet.subId, infoHash: "c".repeat(40), state: "downloading", ratio: 0.2 }]
            store.changed()
            wait(50)
            verify(!findChild(item, "sourceCancel_0").shown)
        }

        function test_world_supplied_state_on_phone() {
            // Vinyl supplies the row state and handles the requests itself.
            phoneWindow.visible = true
            let state = { state: "downloading", ratio: 0.5 }
            let cancels = 0, deletes = 0, opens = 0
            phoneSheet.mode = "download"
            phoneSheet.stayOpenOnDownload = true
            phoneSheet.title = "Album"
            phoneSheet.subType = "music"
            phoneSheet.askedNames = ["Tankorent"]
            phoneSheet.rowDownloadState = r => state
            phoneSheet.rowCancelRequested.connect(r => cancels++)
            phoneSheet.rowDeleteRequested.connect(r => deletes++)
            phoneSheet.rowOpenRequested.connect(r => opens++)
            verify(phoneSheet.phoneLayout)
            phoneSheet.rows = [row()]
            phoneSheet.open = true
            const list = findChild(phoneSheet, "sourcesSheetList")
            tryVerify(() => list.itemAtIndex(0) !== null)
            const item = list.itemAtIndex(0)
            tryVerify(() => findChild(item, "sourcePhoneDownloadAction_0").visible)
            compare(findChild(item, "sourcePhoneDownloadNote_0").text, "Downloading 50%")
            waitForRendering(phoneSheet)
            mouseClick(findChild(item, "sourcePhoneDownloadAction_0"))
            compare(cancels, 1)
            state = { state: "done", ratio: 1 }
            phoneSheet.rowDownloadRevision++
            const action = findChild(item, "sourcePhoneDownloadAction_0")
            tryVerify(() => action.visible)
            mouseClick(action)
            compare(deletes, 0)
            mouseClick(action)
            compare(deletes, 1)
            phoneSheet.activateSource(0)
            compare(opens, 1)
            phoneSheet.hide()
            phoneWindow.visible = false
        }
    }
}
