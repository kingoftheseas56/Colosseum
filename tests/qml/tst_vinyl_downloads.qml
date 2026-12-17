import QtQuick
import QtTest
import "../../qml"

// Vinyl album downloads on the dock Downloads page: the Vinyl section (empty
// state, finished albums, delete) and the album row under "Now arriving"
// (progress, pause/resume, cancel, failure dismissal). Fixtures stand in for
// LocalDownloads / VinylAlbumTorrents; the page code is the real one.
Item {
    id: host
    width: 1280
    height: 720

    QtObject {
        id: fakeDownloads
        property var totals: ({ items: 0, bytes: 0, tankoban: 0, biblio: 0, theatre: 0 })
        function activeJobs() { return [] }
        function series(world) { return [] }
        function items(world, key) { return [] }
    }
    QtObject {
        id: fakeAudiobooks
        function downloadedAudiobooks() { return [] }
        function activeDownloads() { return [] }
    }
    QtObject {
        id: fakeVinyl
        property var active: []
        property var done: []
        property var calls: []
        signal changed()
        function activeDownloads() { return active }
        function downloadedAlbums() { return done }
        function note(name, id) { calls = calls.concat([name + ":" + id]) }
        function pauseDownload(id) {
            note("pause", id)
            active = active.map(j => j.id === id ? Object.assign({}, j, { state: "paused", canPause: false, canResume: true }) : j)
            changed()
        }
        function resumeDownload(id) {
            note("resume", id)
            active = active.map(j => j.id === id ? Object.assign({}, j, { state: "downloading", canPause: true, canResume: false }) : j)
            changed()
        }
        function cancelDownload(id) { note("cancel", id); active = active.filter(j => j.id !== id); changed() }
        function dismissFailure(id) { note("dismiss", id); active = active.filter(j => j.id !== id); changed() }
        function deleteAlbum(id) { note("delete", id); done = done.filter(a => a.id !== id); changed(); return { success: true } }
        function dismissMissingAlbum(id, profile, folder, addedAt) {
            calls = calls.concat([[id, profile, folder, addedAt]])
            if (!done.some(album => album.id === id && album.availability === "missing"))
                return { success: false, message: "The album changed." }
            done = done.filter(album => album.id !== id)
            changed()
            return { success: true }
        }
    }

    QtObject {
        id: fakeMusic
        property var active: []
        property var done: []
        property var calls: []
        signal changed()
        signal libraryChanged()
        function musicJobs(scope) { return scope === "music-a" ? active : [] }
        function downloadedMusic(scope) { return scope === "music-a" ? done : [] }
        function changeJob(id, state) {
            active = active.map(j => j.id === id ? Object.assign({}, j, {state: state}) : j);
            changed();
        }
        function pauseJob(id) { calls = calls.concat(["pause:" + id]); changeJob(id, "paused"); }
        function resumeJob(id) { calls = calls.concat(["resume:" + id]); changeJob(id, "queued"); }
        function retryJob(id) { calls = calls.concat(["retry:" + id]); changeJob(id, "queued"); }
        function cancelJob(id) { calls = calls.concat(["cancel:" + id]); active = active.filter(j => j.id !== id); changed(); }
        function removeMusic(id, scope) {
            calls = calls.concat(["delete:" + scope + ":" + id]);
            done = done.filter(item => item.id !== id);
            libraryChanged();
            return {success: true};
        }
    }

    readonly property string hashA: "a".repeat(40)
    readonly property var liveJob: ({ world: "vinyl", id: host.hashA, title: "All Eyez On Me", artist: "2Pac",
        profileScope: "music-a", state: "downloading", received: 485 * 1048576, total: 971 * 1048576, ratio: 0.4995,
        speed: 2 * 1048576, etaSec: 240, error: "", canPause: true, canResume: false, canCancel: true, canDismiss: false })
    readonly property var doneAlbum: ({ world: "vinyl", id: "b".repeat(40), title: "Illmatic", artist: "Nas",
        bytes: 310 * 1048576, addedAt: Math.floor(Date.now() / 1000), trackCount: 10, missing: false,
        profileScope: "music-a", path: "C:/Music/Album-AAA" })

    Component {
        id: pageComponent
        DownloadsPage {
            managing: true // Storage and recovery controls
            anchors.fill: parent
            downloadsApi: fakeDownloads
            audiobooksApi: fakeAudiobooks
            vaultApi: null
            vinylApi: fakeVinyl
            vinylMusicApi: fakeMusic
            musicProfileScope: "music-a"
        }
    }
    Component { id: spyComponent; SignalSpy { signalName: "openWorldRequested" } }
    Component { id: albumSpyComponent; SignalSpy { signalName: "openVinylAlbumRequested" } }
    Component { id: trackSpyComponent; SignalSpy { signalName: "openVinylTrackRequested" } }

    TestCase {
        name: "VinylDownloadsPage"
        when: windowShown
        property var page: null

        function init() {
            fakeVinyl.active = []
            fakeVinyl.done = []
            fakeVinyl.calls = []
            fakeMusic.active = []; fakeMusic.done = []; fakeMusic.calls = [];
            page = createTemporaryObject(pageComponent, host)
            verify(page)
            page.refresh()
        }
        function cleanup() { if (page) page.destroy(); page = null }
        function node(name) { return findChild(page, name) }
        function textOf(name) { const n = node(name); return n ? n.text : null }

        function test_emptyStateMatchesSiblings() {
            const empty = node("downloadsVinylEmpty")
            verify(empty && empty.visible, "Vinyl section shows the honest empty state")
            verify(textOf("downloadsVinylCount").indexOf("downloads") > 0)
            const lane = node("downloadsVinylLane")
            verify(lane && lane.visible)
            const opener = node("downloadsVinylOpenEmpty")
            verify(opener)
            const spy = createTemporaryObject(spyComponent, host, { target: page })
            opener.triggered()
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0], "vinyl")
        }

        function test_activeAlbumRowShowsProgressAndCountsAsLive() {
            fakeVinyl.active = [host.liveJob]
            fakeVinyl.changed()
            compare(textOf("downloadsVinylTitle_" + host.hashA), "All Eyez On Me — 2Pac")
            const status = textOf("downloadsVinylStatus_" + host.hashA)
            verify(status.indexOf("485 MB of 971 MB") >= 0, status)
            verify(status.indexOf("2.0 MB/s") >= 0, status)
            verify(status.indexOf("min left") >= 0, status)
            const bar = node("downloadsVinylProgress_" + host.hashA)
            verify(bar && bar.visible && bar.width > 0)
            compare(page.liveJobCount, 1)
            verify(!node("downloadsVinylEmpty").visible, "empty state yields to an arriving album")
        }

        function test_rowIsLiveFromTheFirstSecondAndFollowsProgressEvents() {
            // Before metadata: the same state a Tankoban row shows (reading the torrent), no fake bar.
            const early = Object.assign({}, host.liveJob, { received: 0, total: 0, ratio: 0, speed: 0, etaSec: 0 })
            fakeVinyl.active = [early]
            fakeVinyl.changed()
            compare(page.liveJobCount, 1, "counts as live immediately")
            compare(textOf("downloadsVinylStatus_" + host.hashA), "Vinyl · resolving — reading the torrent")
            verify(!node("downloadsVinylProgress_" + host.hashA).visible)
            // Metadata arrives, then progress events move the row.
            const total = 400 * 1048576
            fakeVinyl.active = [Object.assign({}, early, { total: total, received: 0, ratio: 0 })]
            fakeVinyl.changed()
            verify(textOf("downloadsVinylStatus_" + host.hashA).indexOf("0 bytes of 400 MB") >= 0)
            let lastWidth = 0
            for (let step = 1; step <= 3; ++step) {
                fakeVinyl.active = [Object.assign({}, early, { total: total, received: total * step / 4, ratio: step / 4,
                                                               speed: 3 * 1048576, etaSec: 60 })]
                fakeVinyl.changed()
                const bar = node("downloadsVinylProgress_" + host.hashA)
                verify(bar.visible && bar.width > lastWidth, "bar grows at step " + step)
                lastWidth = bar.width
            }
            verify(textOf("downloadsVinylStatus_" + host.hashA).indexOf("300 MB of 400 MB") >= 0)
        }

        function test_openInVinylHandsOverTheAlbumItself() {
            fakeVinyl.done = [Object.assign({}, host.doneAlbum, { paths: ["C:/Music/Album-AAA/01.flac"] })]
            fakeVinyl.changed()
            const spy = createTemporaryObject(albumSpyComponent, host, { target: page })
            node("downloadsVinylOpen_" + host.doneAlbum.id).triggered()
            compare(spy.count, 1)
            compare(spy.signalArguments[0][0].id, host.doneAlbum.id)
            compare(spy.signalArguments[0][0].paths[0], "C:/Music/Album-AAA/01.flac")
        }

        function test_pauseResumeAndCancel() {
            fakeVinyl.active = [host.liveJob]
            fakeVinyl.changed()
            node("downloadsVinylPause_" + host.hashA).triggered()
            compare(fakeVinyl.calls, ["pause:" + host.hashA])
            verify(textOf("downloadsVinylStatus_" + host.hashA).indexOf("paused") >= 0)
            node("downloadsVinylPause_" + host.hashA).triggered()
            compare(fakeVinyl.calls[1], "resume:" + host.hashA)
            node("downloadsVinylCancel_" + host.hashA).triggered()
            verify(page.confirmationOpen, "cancel asks first, like Theatre")
            compare(fakeVinyl.calls.length, 2)
            page.confirmationCallback()
            compare(fakeVinyl.calls[2], "cancel:" + host.hashA)
            compare(page.vnActive.length, 0)
            verify(node("downloadsVinylEmpty").visible)
        }

        function test_failedAlbumShowsReasonAndDismisses() {
            fakeVinyl.active = [Object.assign({}, host.liveJob, { state: "failed", error: "The album download failed.",
                canPause: false, canCancel: false, canDismiss: true })]
            fakeVinyl.changed()
            verify(textOf("downloadsVinylStatus_" + host.hashA).indexOf("failed") >= 0)
            compare(page.attentionCount, 1)
            node("downloadsVinylCancel_" + host.hashA).triggered()
            compare(fakeVinyl.calls, ["dismiss:" + host.hashA])
            compare(page.attentionCount, 0)
        }

        function test_trackAndAlbumJobsShareDownloadsAndKeepTheirOwners() {
            fakeVinyl.active = [host.liveJob];
            fakeVinyl.changed();
            fakeMusic.active = [{id:"music-id",kind:"music",title:"Exact track",subtitle:"Artist",state:"failed"}];
            fakeMusic.changed();
            compare(page.liveJobCount,1);
            compare(page.attentionCount,1);
            const transfer = node("downloadsVinylPause_music-id");
            verify(transfer && transfer.visible);
            compare(transfer.accessibleName,"Retry");
            transfer.triggered();
            compare(fakeMusic.calls,["retry:music-id"]);
            compare(page.liveJobCount,2);
            compare(page.attentionCount,0);
            node("downloadsVinylPause_music-id").triggered();
            compare(fakeMusic.calls[1],"pause:music-id");
            node("downloadsVinylPause_music-id").triggered();
            compare(fakeMusic.calls[2],"resume:music-id");
            node("downloadsVinylCancel_music-id").triggered();
            verify(page.confirmationOpen);
            page.confirmationCallback();
            compare(fakeMusic.calls[3],"cancel:music-id");
            compare(fakeVinyl.calls.length,0);
            compare(page.liveJobCount,1);
        }

        function test_completedTrackUsesExactOpenAndProfileScopedDelete() {
            fakeVinyl.done = [host.doneAlbum];
            fakeVinyl.changed();
            fakeMusic.done = [{id:"music-file",kind:"music",title:"Exact track",bytes:2048,
                               music:{videoId:"ID000000000",trackIndex:2,album:{id:"exact-album"}}}];
            fakeMusic.libraryChanged();
            compare(page.totalsMap.vinyl,2);
            const spy = createTemporaryObject(trackSpyComponent, host, {target:page});
            node("downloadsVinylOpen_music-file").triggered();
            compare(spy.count,1);
            compare(spy.signalArguments[0][0].music.album.id,"exact-album");
            compare(spy.signalArguments[0][0].music.trackIndex,2);
            node("downloadsVinylDelete_music-file").triggered();
            verify(page.confirmationOpen);
            page.confirmationCallback();
            compare(fakeMusic.calls,["delete:music-a:music-file"]);
            compare(page.totalsMap.vinyl,1);
            compare(page.vnDone[0].id,host.doneAlbum.id);
            fakeMusic.active = [{id:"hidden-scope",kind:"music",title:"Hidden track",state:"queued"}];
            fakeMusic.changed();
            compare(page.liveJobCount,1);
            page.musicProfileScope = "music-b";
            compare(page.liveJobCount,0);
        }

        function test_incompleteAlbumUsesMetadataOnlyDismissal() {
            const id = host.doneAlbum.id
            const partial = Object.assign({}, host.doneAlbum, {missing: true, availability: "partial", availableCount: 2})
            fakeVinyl.done = [partial]
            fakeVinyl.changed()
            compare(page.audioFilesStatus(partial, 10), "2 of 10 audio files available")
            verify(!node("downloadsVinylDelete_" + id).visible)
            verify(!node("downloadsVinylDismiss_" + id).visible)

            const missing = Object.assign({}, partial, {availability: "missing", availableCount: 0})
            fakeVinyl.done = [missing]
            fakeVinyl.changed()
            verify(node("downloadsVinylDismiss_" + id).visible)
            node("downloadsVinylDismiss_" + id).triggered()
            verify(page.confirmationOpen)
            compare(fakeVinyl.calls.length, 0)

            fakeVinyl.done = [partial]
            fakeVinyl.changed()
            page.confirmationCallback()
            compare(fakeVinyl.calls[0], [id, "music-a", host.doneAlbum.path, host.doneAlbum.addedAt])
            compare(page.vnDone.length, 1)

            fakeVinyl.done = [missing]
            fakeVinyl.changed()
            node("downloadsVinylDismiss_" + id).triggered()
            page.confirmationCallback()
            compare(page.vnDone.length, 0)
        }

        function test_finishedAlbumListedAndDeletable() {
            fakeVinyl.done = [host.doneAlbum]
            fakeVinyl.changed()
            verify(node("downloadsVinylDone_" + host.doneAlbum.id), "finished album row")
            verify(!node("downloadsVinylEmpty").visible)
            compare(page.totalsMap.vinyl, 1)
            node("downloadsVinylDelete_" + host.doneAlbum.id).triggered()
            verify(page.confirmationOpen)
            page.confirmationCallback()
            compare(fakeVinyl.calls, ["delete:" + host.doneAlbum.id])
            compare(page.vnDone.length, 0)
            compare(page.totalsMap.vinyl, 0)
        }
    }

    Window {
        id: sheetWindow
        width: 1280
        height: 720
        visible: true
        property bool androidHost: false
        property bool desktopPresentation: false
        property int theatreSourcesDockInset: 0
        SourcesSheet {
            id: sheet
            // Same wiring as the Vinyl album Sources sheet: the host answers the pick.
            property bool hostAccepts: true
            onDownloadRequested: row => {
                picks.push(row.infoHash)
                if (!hostAccepts) downloadError = "Could not start the album download."
            }
        }
    }
    property var picks: []

    TestCase {
        name: "VinylAlbumSourcesSheetPick"
        when: windowShown
        function init() { host.picks = []; sheet.hostAccepts = true }
        function cleanup() { sheet.hide() }
        function openWithOneRow() {
            sheet.show("music", "", "Album", { title: "Album" }, "download")
            sheet.rows = [{ infoHash: "d".repeat(40), fileIdx: 0, streamKind: "Torrent", addonName: "Tankorent",
                            sourceName: "Tankorent", release: "Album FLAC", quality: "", seeders: 12, tags: [] }]
        }
        function test_successfulPickClosesTheSheet() {
            openWithOneRow()
            sheet.activateSource(0)
            compare(host.picks.length, 1)
            compare(sheet.open, false)
            compare(sheet.downloadError, "")
        }
        function test_failedPickKeepsSheetOpenWithInlineReason() {
            openWithOneRow()
            sheet.hostAccepts = false
            sheet.activateSource(0)
            compare(host.picks.length, 1)
            compare(sheet.open, true, "a failed start must not close the sheet")
            const banner = findChild(sheet, "sourcesDownloadError")
            verify(banner && banner.visible)
            compare(findChild(sheet, "sourcesDownloadErrorText").text, "Could not start the album download.")
            sheet.hostAccepts = true
            sheet.activateSource(0)
            compare(sheet.open, false)
            compare(sheet.downloadError, "")
        }
    }
}
