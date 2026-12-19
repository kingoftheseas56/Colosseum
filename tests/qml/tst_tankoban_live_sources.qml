import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    id: testCase
    name: "TankobanLiveSources"
    when: windowShown
    Window {
        id: hostWindow
        width: 1000; height: 800; visible: true
        property bool narrowPortrait: false
    }

    Component {
        id: fakeService
        QtObject {
            property var states: ({})
            property var calls: []
            property string refusal: ""
            signal sourcesReady(string vid, var results)
            signal progress(string vid, real done, real total)
            signal failed(string vid, string reason)
            signal finished(string vid)
            signal removed(string vid)

            function searchSources(vid) {
                sourcesReady(vid, [
                    { kind: "nyaa", infoHash: "first", releaseTitle: "First release", coverageLo: 1, coverageHi: 2 },
                    { kind: "nyaa", infoHash: "second", releaseTitle: "Second release", coverageLo: 1, coverageHi: 2 }
                ])
            }
            function statusOf(vid) { return states[vid] || { state: "none" } }
            function begin(vid) {
                if (refusal) { failed(vid, refusal); return }
                states[vid] = { state: "resolving" }
                progress(vid, 0, 0)
            }
            function downloadNyaa(vid, hash) {
                calls.push(["downloadNyaa", vid, hash])
                begin(vid)
            }
            function downloadNyaaBatch(ids, hash) {
                calls.push(["downloadNyaaBatch", ids.slice(), hash])
                ids.forEach(begin)
            }
            function remove(vid) {
                calls.push(["remove", vid])
                delete states[vid]
                removed(vid)
                return { success: true }
            }
            function chooseVolumeFile(vid, index) {
                calls.push(["chooseVolumeFile", vid, index])
                states[vid] = { state: "downloading" }
                progress(vid, 0, 0)
            }
            function cancel(vid) {
                calls.push(["cancel", vid])
                delete states[vid]
                removed(vid) // Like the real service, emitted before cancel() returns.
            }
        }
    }
    QtObject {
        id: extensions
        readonly property bool tankorentMangaEnabled: true
        readonly property int revision: 0
        function installed() { return [] }
    }
    Component {
        id: sheetComponent
        App.MangaTankobanSourcesPage { extensionsRef: extensions }
    }

    function showSheet(batch, portrait) {
        hostWindow.narrowPortrait = portrait === true
        hostWindow.width = portrait ? 360 : 1000
        const service = createTemporaryObject(fakeService, testCase)
        verify(service)
        const sheet = createTemporaryObject(sheetComponent, hostWindow.contentItem, { service: service })
        verify(sheet)
        sheet.show(batch ? { volumeId: "v1", volumeIds: ["v1", "v2"], volumeNumbers: [1, 2] }
                         : { volumeId: "v1", volumeNumber: 1 })
        tryCompare(sheet, "opacity", 1)
        return sheet
    }

    function rowAt(sheet, index) {
        const list = findChild(sheet, "tankobanSourcesList")
        verify(list)
        tryVerify(() => list.itemAtIndex(index) !== null)
        return list.itemAtIndex(index)
    }

    function clickRow(sheet, index) {
        const row = rowAt(sheet, index)
        mouseClick(row, row.width / 2, row.height / 2)
    }

    function askWhichFile(sheet) {
        sheet.service.states.v1 = { state: "choosing", infoHash: "first", files: [
            { index: 4, name: "Deluxe A.cbz", sizeBytes: 1048576 },
            { index: 6, name: "Deluxe B.cbz", sizeBytes: 1048576 }] }
        sheet.service.progress("v1", 0, 0)
    }

    function test_unclearTorrentAsksForTheFile_data() {
        return [{ tag: "wide", portrait: false }, { tag: "portrait", portrait: true }]
    }
    function test_unclearTorrentAsksForTheFile(data) {
        const sheet = showSheet(false, data.portrait)
        clickRow(sheet, 0)
        askWhichFile(sheet)
        const picker = findChild(sheet, "tankobanVolumeFilePicker")
        verify(picker.visible)
        compare(findChild(picker, "archivePickerTitle").text, "Which file is Vol. 1?")
        verify(!findChild(sheet, "tankobanSourcesList").visible)
        mouseClick(picker, picker.width / 2, 52 + 4 + 92 + 46) // the second file
        const last = sheet.service.calls[sheet.service.calls.length - 1]
        compare(last.join(), "chooseVolumeFile,v1,6")
        verify(!picker.visible)
        compare(sheet.livePhase, "live")
    }

    function test_turningEveryFileDownBringsTheReleasesBack() {
        const sheet = showSheet(false)
        clickRow(sheet, 0)
        askWhichFile(sheet)
        const picker = findChild(sheet, "tankobanVolumeFilePicker")
        const none = findChild(picker, "archivePickerDecline")
        mouseClick(none, none.width / 2, none.height / 2)
        compare(sheet.service.calls[sheet.service.calls.length - 1].join(), "cancel,v1")
        verify(!picker.visible)
        compare(sheet.livePhase, "")
        verify(findChild(sheet, "tankobanSourcesList").visible)
    }

    function test_reopeningAsksAgain() {
        const sheet = showSheet(false)
        clickRow(sheet, 0)
        askWhichFile(sheet)
        sheet.hide(true)
        sheet.show({ volumeId: "v1", volumeNumber: 1 })
        verify(sheet.choosing)
        compare(sheet.pickedHash, "first")
    }

    function test_failureUnlocksRows_data() {
        return [{ tag: "status-only" }, { tag: "failed-signal" },
                { tag: "removed" }, { tag: "removed-during-done" }]
    }
    function test_failureUnlocksRows(data) {
        const sheet = showSheet(false)
        const service = sheet.service
        clickRow(sheet, 0)
        compare(sheet.livePhase, "live")
        const removed = data.tag.startsWith("removed")
        const reason = removed ? "The download stopped" : "No usable volume"
        if (data.tag === "removed-during-done") {
            service.states.v1 = { state: "ready" }
            service.finished("v1")
            compare(sheet.livePhase, "done")
        }
        if (removed) {
            delete service.states.v1
            service.removed("v1")
        } else {
            service.states.v1 = { state: "failed", reason: reason }
            if (data.tag === "status-only") service.progress("v1", 0, 0)
            else service.failed("v1", reason)
        }
        compare(sheet.livePhase, "failed")
        compare(findChild(sheet, "tankobanSourceToastText").text,
                "Couldn't get it from that source - " + reason + ". Pick another one.")
        tryCompare(sheet, "livePhase", "", 3000)
        tryCompare(rowAt(sheet, 1), "opacity", 1)
        compare(sheet.liveIds.length, 0)
        clickRow(sheet, 1)
        compare(service.calls, [["downloadNyaa", "v1", "first"], ["downloadNyaa", "v1", "second"]])
        compare(sheet.pickedHash, "second")
    }

    function test_row_cancels_opens_and_deletes_data() {
        return [{ tag: "wide", portrait: false }, { tag: "phone", portrait: true }]
    }
    function test_row_cancels_opens_and_deletes(data) {
        const sheet = showSheet(false, data.portrait)
        const service = sheet.service
        clickRow(sheet, 0)
        compare(sheet.livePhase, "live")
        if (data.portrait) {
            const action = findChild(sheet, "tankobanSourcePhoneAction_0")
            verify(action && action.visible)
            mouseClick(action)
        } else {
            sheet.cancelPick()
        }
        compare(service.calls[1], ["cancel", "v1"])
        compare(sheet.livePhase, "")                       // no failure beat for a cancel
        compare(sheet.pickedHash, "")

        clickRow(sheet, 0)
        service.states.v1 = { state: "ready" }
        service.finished("v1")
        compare(sheet.livePhase, "done")
        wait(1600)
        verify(sheet.open, "a plain download stays open with Open and Delete")
        if (data.portrait) {
            const action = findChild(sheet, "tankobanSourcePhoneAction_0")
            mouseClick(action)
            compare(service.calls.length, 3, "the first tap only asks")
            mouseClick(action)
        } else {
            sheet.deletePick()
        }
        compare(service.calls[3], ["remove", "v1"])
        compare(sheet.livePhase, "")

        clickRow(sheet, 0)
        service.states.v1 = { state: "ready" }
        service.finished("v1")
        let opened = ""
        sheet.openRequested.connect(id => opened = id)
        clickRow(sheet, 0)
        compare(opened, "v1")
        verify(!sheet.open)
    }

    function test_switch_data() {
        return [{ tag: "single", batch: false }, { tag: "batch", batch: true }]
    }
    function test_switch(data) {
        const sheet = showSheet(data.batch)
        const service = sheet.service
        clickRow(sheet, 0)
        compare(sheet.livePhase, "live")
        clickRow(sheet, 0)
        compare(service.calls.length, 1, "Picking the live row again must do nothing")
        clickRow(sheet, 1)
        compare(service.calls, data.batch
                ? [["downloadNyaaBatch", ["v1", "v2"], "first"], ["cancel", "v1"], ["cancel", "v2"],
                   ["downloadNyaaBatch", ["v1", "v2"], "second"]]
                : [["downloadNyaa", "v1", "first"], ["cancel", "v1"], ["downloadNyaa", "v1", "second"]])
        compare(sheet.pickedHash, "second")
        compare(sheet.livePhase, "live")
        tryCompare(rowAt(sheet, 0), "opacity", 0.7)
        compare(findChild(sheet, "tankobanSourceToastText").text, "Switched to Second release")
    }

    function test_switchAfterPartialBatchFailure() {
        const sheet = showSheet(true)
        const service = sheet.service
        clickRow(sheet, 0)
        service.states.v2 = { state: "failed", reason: "Missing volume" }
        service.progress("v1", 1, 10)
        compare(sheet.livePhase, "failed")
        tryCompare(sheet, "livePhase", "", 3000)
        clickRow(sheet, 1)
        compare(service.calls, [["downloadNyaaBatch", ["v1", "v2"], "first"], ["cancel", "v1"],
                                ["downloadNyaaBatch", ["v1", "v2"], "second"]])
        compare(sheet.livePhase, "live")
    }

    function test_stallHintClearsOnProgress() {
        const sheet = showSheet(true, true)
        compare(sheet.stallInterval, 60000)
        sheet.stallInterval = 100
        clickRow(sheet, 0)
        const status = findChild(rowAt(sheet, 0), "tankobanSourceStatus")
        verify(status)
        compare(status.text, "Resolving torrent…")
        tryCompare(status, "text", "No peers yet - try another source")
        compare(sheet.service.calls.length, 1, "The hint must not cancel the pick")
        sheet.service.progress("v1", 0, 0)
        compare(status.text, "No peers yet - try another source", "A duplicate tick is not progress")
        sheet.service.states.v1 = { state: "downloading" }
        sheet.service.progress("v1", 1, 10)
        sheet.service.states.v2 = { state: "downloading" }
        sheet.service.progress("v2", 1, 10)
        compare(status.text, "Downloading · 10%")
        tryCompare(status, "text", "No peers yet - try another source")
    }

    function test_immediateRefusalUsesSameFailureBeat() {
        const sheet = showSheet(false)
        sheet.service.refusal = "Unknown source"
        clickRow(sheet, 0)
        compare(sheet.livePhase, "failed")
        compare(findChild(sheet, "tankobanSourceToastText").text,
                "Couldn't get it from that source - Unknown source. Pick another one.")
        tryCompare(sheet, "livePhase", "", 3000)
    }
}
