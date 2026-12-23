// Downloads shares its inventory, mutation guards and recovery controls across views.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Dialogs
import "WallpaperApi.js" as Wallpapers

Item {
    id: root
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
    // Presentation-independent input metrics (PF-01): 48 on Android hosts, 0 on desktop.
    AdaptiveLayout {
        id: inputMetrics
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost)
    }
    readonly property real actionTargetSize: inputMetrics.touchTargetSize
    objectName: "downloadsPage"
    property Item backdrop: null
    property real contentBottomInset: 0
    readonly property bool tvMode: root.Window.window?.televisionMode === true
    KeyboardSpatialNavigator { id: downloadsNav; root: root.tvMode ? parent : null }
    function focusTvTitleEntry() {
        return downloadsNav.focusInSection(root, Qt.Key_Down, Qt.TabFocusReason)
    }
    Keys.onPressed: event => { if (root.tvMode) event.accepted = downloadsNav.handleTitleArrow(event) }
    // Android: no window buttons; under 840 wide the header gives way to the fixed back button
    // and the two metrics lines stay inside the page.
    readonly property bool onAndroid: Qt.platform.os === "android"
    readonly property bool desktopWindowControls: !onAndroid && Window.window?.androidHost !== true
    readonly property bool phoneNarrow: onAndroid && width < 840
    signal backRequested()
    signal detailRequested(var entry, var row)
    property bool managing: false
    readonly property bool downloadedWallVisible: mediaView.visible && mediaView.wall
    function requestEscape() {
        if (confirmationOpen) { closeConfirmation(); return true }
        if (managing) { managing = false; return true }
        return mediaView.back()
    }
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal searchClicked()
    signal openRequested(var item)           // completed row → host routes by world/kind
    signal redownloadRequested(var item)     // file absent here → fetch the same logical item
    signal openWorldRequested(string world)  // empty-lane CTA → host opens that world
    signal openVinylAlbumRequested(var album)
    signal openVinylTrackRequested(var track)
    signal playArrivingRequested(var job)    // live theatre job → host streams the same url
    signal listenAudiobookRequested(var item)
    signal openAudiobookRequested(var item)
    signal replaceAudiobookRequested(string key, string attempt)

    Theme { id: theme }

    // ---- read-model bindings (revision-driven refresh) ----
    property var downloadsApi: (typeof LocalDownloads !== "undefined") ? LocalDownloads : null
    readonly property var locationApi: downloadsApi && downloadsApi.location ? downloadsApi.location : null
    property var audiobooksApi: (typeof Audiobooks !== "undefined") ? Audiobooks : null
    property var vaultApi: (typeof VaultLibrary !== "undefined") ? VaultLibrary : null
    property var vinylApi: (typeof VinylAlbumTorrents !== "undefined") ? VinylAlbumTorrents : null
    property var vinylMusicApi: (typeof Download !== "undefined") ? Download : null
    property string musicProfileScope: (typeof VinylProfileScope !== "undefined") ? VinylProfileScope : ""
    onMusicProfileScopeChanged: {
        if (confirmationOpen) closeConfirmation()
        vnRefresh()
    }
    property var jobs: []
    property var jobGroups: []
    readonly property var jobCounts: {
        var live = 0;
        var attention = 0;
        for (var k = 0; k < jobs.length; k++) {
            if (isLiveState(jobs[k].state)) live++;
            else if (jobs[k].state === "failed") attention++;
        }
        for (var key in abActive) {
            if (isLiveState(abActive[key].state)) live++;
            else if (abActive[key].state === "failed") attention++;
        }
        for (var v = 0; v < vnActive.length; v++) {
            if (isLiveState(vnActive[v].state)) live++;
            else if (vnActive[v].state === "failed") attention++;
        }
        return { live: live, attention: attention };
    }
    readonly property int liveJobCount: jobCounts.live
    readonly property int attentionCount: jobCounts.attention
    property var openGroups: ({})
    property var laneSeries: ({})      // world -> series list
    property var remoteItems: []       // intent exists in the account, bytes do not exist here
    property var totalsMap: ({})
    property string openLedgerWorld: ""
    property string openLedgerKey: ""
    property string pendingBookLedgerReveal: ""
    property var ledgerItems: []
    property string mutationMessage: ""
    // PF-08: why background work is paused/failed. Read-only projection of the native
    // BackgroundDownloadBridge (epoch-gated host state); Android only, no new lifecycle.
    property var platformDownloads: typeof PlatformDownloads !== "undefined" ? PlatformDownloads : null
    property bool backgroundHostApplicable: onAndroid
    readonly property string backgroundDownloadMessage: backgroundHostApplicable && platformDownloads
        ? String(platformDownloads.backgroundHostError || "") : ""
    property bool deletingAllDownloads: false
    property bool waitingForDownloadCancellation: false
    property double downloadCancellationDeadline: 0
    property var downloadDeletionQueue: []
    property var downloadDeletionErrors: []
    property string deletionMusicProfileScope: ""

    function requestDeleteAllDownloads() {
        if (deletingAllDownloads || !downloadsApi) return;
        confirmAction(qsTr("Delete all downloads?"),
                      qsTr("This cancels all download jobs and permanently deletes all downloaded files on this device, including audiobooks and partial files. Their Vault entries will also be removed. Manually added Vault files are kept. This cannot be undone."),
                      qsTr("Delete all"), root.deleteAllDownloads);
    }
    function deleteAllDownloads() {
        if (deletingAllDownloads) return;
        deletingAllDownloads = true;
        mutationMessage = "";
        downloadDeletionErrors = [];
        downloadDeletionQueue = [];
        deletionMusicProfileScope = musicProfileScope;
        // Resolve current jobs at confirmation time; delegates and cached rows can change.
        var currentJobs = downloadsApi.activeJobs();
        for (var i = currentJobs.length - 1; i >= 0; i--) {
            var job = currentJobs[i];
            if (job.canDismiss === true)
                downloadsApi.dismissFailure(job.world, job.id);
            else if (job.state !== "done")
                downloadsApi.cancel(job.world, job.id);
        }
        var audioJobs = audiobooksApi ? audiobooksApi.activeDownloads() : [];
        for (var a = audioJobs.length - 1; a >= 0; a--) {
            if (audioJobs[a].state === "failed")
                audiobooksApi.dismissFailure(audioJobs[a].id);
            else
                audiobooksApi.cancelDownload(audioJobs[a].id);
        }
        var vinylJobs = vinylApi ? vinylApi.activeDownloads() : [];
        for (var vj = vinylJobs.length - 1; vj >= 0; vj--) {
            if (vinylJobs[vj].state === "failed") vinylApi.dismissFailure(vinylJobs[vj].id, deletionMusicProfileScope);
            else vinylApi.cancelDownload(vinylJobs[vj].id, deletionMusicProfileScope);
        }
        const musicJobs = musicJobSnapshots(deletionMusicProfileScope);
        for (var m = musicJobs.length - 1; m >= 0; m--) {
            const job = musicJobs[m];
            if (job.state !== "done") vinylMusicApi.cancelJob(job.id);
        }
        waitingForDownloadCancellation = true;
        downloadCancellationDeadline = Date.now() + 30000;
        deleteAllTimer.start();
    }
    function finishDeletingAllDownloads() {
        deleteAllTimer.stop();
        if (vaultApi)
            vaultApi.rescanRoot(vaultApi.downloadsRootPath());
        deletingAllDownloads = false;
        refresh();
        mutationMessage = downloadDeletionErrors.length
                ? qsTr("Some downloads could not be deleted. %1").arg(downloadDeletionErrors.slice(0, 3).join("\n"))
                : "";
    }
    function advanceDownloadDeletion() {
        if (deletionMusicProfileScope !== musicProfileScope) {
            downloadDeletionErrors.push(qsTr("The profile changed. Review the remaining downloads."))
            finishDeletingAllDownloads()
            return
        }
        if (waitingForDownloadCancellation) {
            var remaining = downloadsApi.activeJobs().concat(audiobooksApi ? audiobooksApi.activeDownloads() : [])
                .concat(vinylApi ? vinylApi.activeDownloads() : [])
                .concat(musicJobSnapshots(deletionMusicProfileScope));
            for (var j = 0; j < remaining.length; j++) {
                if (!isLiveState(remaining[j].state)) continue;
                if (Date.now() < downloadCancellationDeadline) return;
                downloadDeletionErrors.push(qsTr("Some download jobs are still stopping. Try again shortly."));
                finishDeletingAllDownloads();
                return;
            }
            // Keep new cancellation failures visible rather than dismissing them as old failures.
            for (var f = 0; f < remaining.length; f++)
                if (remaining[f].state === "failed")
                    downloadDeletionErrors.push(remaining[f].error || qsTr("A download could not be cancelled."));
            // Enumerate after cancellation drains, so a just-completed download is included too.
            var queue = [], seen = {};
            for (var w = 0; w < worlds.length; w++) {
                var world = worlds[w].key;
                var shelves = downloadsApi.series(world);
                for (var s = 0; s < shelves.length; s++) {
                    var entries = downloadsApi.items(world, shelves[s].key);
                    for (var e = 0; e < entries.length; e++) {
                        var key = world + "/" + entries[e].id;
                        if (seen[key]) continue;
                        seen[key] = true;
                        queue.push({ world: world, id: entries[e].id });
                    }
                }
            }
            var audioFiles = audiobooksApi ? audiobooksApi.downloadedAudiobooks() : [];
            for (var a = 0; a < audioFiles.length; a++)
                queue.push({ world: "audiobook", id: audioFiles[a].id,
                             dir: audioFiles[a].dir, addedAt: audioFiles[a].addedAt });
            var vinylFiles = vinylApi ? vinylApi.downloadedAlbums() : [];
            for (var va = 0; va < vinylFiles.length; va++)
                queue.push({ world: "vinyl", id: vinylFiles[va].id,
                             path: vinylFiles[va].path, addedAt: vinylFiles[va].addedAt });
            const musicFiles = musicFileSnapshots(deletionMusicProfileScope);
            for (var m = 0; m < musicFiles.length; m++)
                queue.push({ world: "vinyl-music", id: musicFiles[m].id, profileScope: deletionMusicProfileScope });
            downloadDeletionQueue = queue;
            waitingForDownloadCancellation = false;
        }
        if (!downloadDeletionQueue.length) {
            var cleanupApis = [downloadsApi, audiobooksApi];
            for (var c = 0; c < cleanupApis.length; c++) {
                if (!cleanupApis[c]) continue;
                try {
                    var cleanup = cleanupApis[c].removeIncompleteDownloads();
                    if (!cleanup || cleanup.success !== true)
                        downloadDeletionErrors.push((cleanup && cleanup.message) || qsTr("Partial downloads could not be deleted."));
                } catch (error) {
                    downloadDeletionErrors.push(String(error));
                }
            }
            finishDeletingAllDownloads();
            return;
        }
        // Yield between entries to keep the page responsive during a large deletion.
        var entry = downloadDeletionQueue.shift();
        try {
            var result;
            switch (entry.world) {
            case "audiobook": result = audiobooksApi.deleteAudiobook(entry.id, entry.dir, entry.addedAt, true); break;
            case "vinyl": result = vinylApi.deleteAlbum(entry.id, deletionMusicProfileScope, entry.path, entry.addedAt, true); break;
            case "vinyl-music": result = vinylMusicApi.removeMusic(entry.id, entry.profileScope); break;
            default: result = downloadsApi.remove(entry.world, entry.id); break;
            }
            if (!result || result.success !== true)
                downloadDeletionErrors.push((result && result.message) || qsTr("A downloaded file could not be deleted."));
        } catch (error) {
            downloadDeletionErrors.push(String(error));
        }
    }
    Timer {
        id: deleteAllTimer
        interval: 16
        repeat: true
        onTriggered: root.advanceDownloadDeletion()
    }

    property bool confirmationOpen: false
    property bool locationConfirmation: false
    property string confirmationTitle: ""
    property string confirmationBody: ""
    property string confirmationLabel: ""
    property var confirmationCallback: null
    property Item confirmationInvoker: null

    function confirmAction(title, body, label, callback) {
        locationConfirmation = false;
        confirmationTitle = title;
        confirmationBody = body;
        confirmationLabel = label;
        confirmationCallback = callback;
        confirmationInvoker = root.Window.window ? root.Window.window.activeFocusItem : null;
        confirmationOpen = true;
        Qt.callLater(function() { cancelConfirmInput.forceActiveFocus(Qt.TabFocusReason) });
    }
    function closeConfirmation() {
        var invoker = confirmationInvoker;
        if (locationConfirmation && locationApi)
            locationApi.cancelPreview();
        locationConfirmation = false;
        confirmationOpen = false;
        confirmationCallback = null;
        confirmationInvoker = null;
        if (invoker && invoker.visible && invoker.enabled)
            Qt.callLater(function() { invoker.forceActiveFocus(Qt.BacktabFocusReason) });
    }
    function runConfirmedAction() {
        if (locationConfirmation) {
            if (locationApi && !locationApi.preview.error) {
                locationApi.confirmMove();
                if (locationApi.pending)
                    closeConfirmation();
            }
            return;
        }
        var callback = confirmationCallback;
        closeConfirmation();
        if (callback) callback();
    }

    function locationPreviewText(preview) {
        var text = qsTr("Current folder\n%1\n\nNew folder\n%2")
            .arg(preview.currentPath || "").arg(preview.proposedPath || "");
        text += "\n\n" + qsTr("%n managed download(s)", "", preview.items || 0)
            + " · " + (fmtBytes(preview.bytes || 0) || qsTr("0 bytes"));
        if (preview.collisions)
            text += "\n" + qsTr("%n download(s) will get a distinct name to keep existing files.", "", preview.collisions);
        if (preview.error)
            text += "\n\n" + preview.error;
        return text;
    }

    FolderDialog {
        id: downloadFolderPicker
        title: qsTr("Choose a download location")
        onAccepted: {
            if (!root.locationApi) return;
            root.locationApi.previewLocation(selectedFolder);
            root.confirmAction(qsTr("Move downloads?"), "", qsTr("Move"), null);
            root.locationConfirmation = true;
        }
    }

    Connections {
        target: root.locationApi
        function onChanged() {
            root.abRefresh();
            root.refresh();
        }
    }
    function finishMutation(result, fallbackMessage) {
        if (result && result.success === false) {
            mutationMessage = result.message || fallbackMessage;
            return false;
        }
        mutationMessage = "";
        refresh();
        return true;
    }
    function isLiveState(state) {
        return state === "stopping" || state === "finishing" || state === "queued" || state === "resolving"
                || state === "downloading" || state === "paused"
                || state === "extracting"
                // manga-volume acquisition states (MangaTankobanService) — a group entirely
                // mid-pack or mid-ingest must still count as live, not "0 of N landed".
                || state === "packing" || state === "ingesting"
                || state === "choosing"; // a volume waiting for its file to be picked
    }

    // ---- source-cooldown visibility (Task 11) ----
    // MangaDownloader (exposed to QML as `Downloads`) emits paused(chapterId,
    // resumeInMs) each time a soft-blocked source parks a page-image download for
    // 120s. Nothing consumed it, so a cooling job read as stuck ("0 of 58 pages").
    // We hold resume-at wall-clock per chapterId and surface an honest live
    // countdown on its "Now arriving" row, cleared on the next progress/finish/fail.
    property var coolMap: ({})              // chapterId -> resume-at epoch ms (absent = not cooling)

    // The downloader owns recording identities and snapshots for both active and completed jobs.
    property var abActive: ({})
    property var abDone: []            // downloadedAudiobooks() snapshot: {id,title,author,bytes,addedAt,missing,fileCount}
    function abRefresh() {
        abDone = audiobooksApi ? audiobooksApi.downloadedAudiobooks() : [];
        var m = {};
        if (audiobooksApi && audiobooksApi.activeDownloads) {
            var act = audiobooksApi.activeDownloads() || [];
            for (var i = 0; i < act.length; i++) {
                var item = act[i];
                m[item.id] = {
                    state: item.state,
                    title: item.title || "",
                    author: item.author || "",
                    error: item.error || "",
                    attempt: item.attempt || "",
                    pairKey: item.pairKey || "",
                    workId: item.workId || "",
                    recordingKey: item.recordingKey || item.id,
                    jobToken: item.jobToken || "",
                    coverUrl: item.coverUrl || "",
                    stallPhase: item.stallPhase || "",
                    seeking: !!item.seeking,
                    received: item.received || 0,
                    total: item.total || 0,
                    pct: item.total > 0 ? item.received / item.total : 0
                };
            }
        }
        abActive = m;
    }
    property var vnActive: []
    property var vnDone: []
    function musicJobSnapshots(scope) {
        return vinylMusicApi && scope && typeof vinylMusicApi.musicJobs === "function"
            ? (vinylMusicApi.musicJobs(scope) || []) : [];
    }
    function musicFileSnapshots(scope) {
        return vinylMusicApi && scope && typeof vinylMusicApi.downloadedMusic === "function"
            ? (vinylMusicApi.downloadedMusic(scope) || []) : [];
    }
    function audioFilesStatus(item, total) {
        if (item.availability === "offline")
            return qsTr("Download location unavailable")
        if (item.availability === "missing")
            return qsTr("No downloaded files found")
        if (item.availability === "partial")
            return qsTr("%1 of %2 audio files available").arg(item.availableCount).arg(total)
        return qsTr("Local audio unavailable")
    }

    function refreshVinylJobs() {
        const albums = vinylApi && vinylApi.activeDownloads ? (vinylApi.activeDownloads() || []) : [];
        const tracks = musicJobSnapshots(musicProfileScope).map(job => Object.assign({}, job, {
            artist: job.subtitle || "",
            canPause: job.state === "queued" || job.state === "resolving" || job.state === "downloading",
            canResume: job.state === "paused",
            canRetry: job.state === "failed"
        }));
        vnActive = albums.concat(tracks);
    }
    function controlVinylJob(job, action) {
        if (job.kind === "music") {
            const method = {pause: "pauseJob", resume: "resumeJob", retry: "retryJob",
                            cancel: "cancelJob", dismiss: "cancelJob"}[action];
            if (vinylMusicApi && method) vinylMusicApi[method](job.id);
        } else {
            const method = {pause: "pauseDownload", resume: "resumeDownload", cancel: "cancelDownload",
                            dismiss: "dismissFailure"}[action];
            if (vinylApi && method) vinylApi[method](job.id, job.profileScope);
        }
    }
    function vnRefresh() {
        refreshVinylJobs();
        const albums = vinylApi && vinylApi.downloadedAlbums ? (vinylApi.downloadedAlbums() || []) : [];
        vnDone = albums.concat(musicFileSnapshots(musicProfileScope));
        var bytes = 0;
        for (var i = 0; i < vnDone.length; i++) bytes += (vnDone[i].bytes || 0);
        var t = {};
        for (var k in totalsMap) t[k] = totalsMap[k];
        t.vinyl = vnDone.length;
        t.items = (t.items || 0) + vnDone.length - (totalsMap.vinyl || 0);
        t.bytes = (t.bytes || 0) + bytes - (totalsMap.vinylBytes || 0);
        t.vinylBytes = bytes;
        totalsMap = t;
    }
    function vinylJobText(job) {
        if (job.state === "failed") return qsTr("Vinyl · failed");
        if (job.state === "paused") return qsTr("Vinyl · paused — holds its place");
        if (job.state === "queued") return qsTr("Vinyl · queued");
        if (job.kind === "music" && job.state === "resolving") return qsTr("Vinyl · resolving");
        if (!(job.total > 0))
            return job.kind === "music" ? qsTr("Vinyl · downloading") : qsTr("Vinyl · resolving — reading the torrent");
        var parts = [qsTr("Vinyl · %1 of %2").arg(fmtBytes(job.received) || qsTr("0 bytes")).arg(fmtBytes(job.total))];
        var sp = fmtSpeed(job.speed || 0);
        if (sp) parts.push(sp);
        var eta = (job.speed || 0) > 0 ? fmtEta(job.etaSec) : "";
        if (eta) parts.push(eta);
        return parts.join(" · ");
    }
    Connections {
        target: root.vinylApi
        ignoreUnknownSignals: true
        function onChanged() { root.vnRefresh() }
    }
    Connections {
        target: root.vinylMusicApi
        ignoreUnknownSignals: true
        function onChanged() { root.refreshVinylJobs() }
        function onLibraryChanged() { root.vnRefresh() }
    }
    function audiobookJobText(job) {
        const progress = job.total > 0
            ? qsTr("%1 of %2").arg(job.received > 0 ? fmtBytes(job.received) : qsTr("0 bytes")).arg(fmtBytes(job.total))
            : job.received > 0 ? fmtBytes(job.received) : ""
        if (job.stallPhase === "file-list") return qsTr("Stalled while waiting for the release’s file list.")
        if (job.stallPhase === "audio-data") return progress
            ? qsTr("Stopped receiving audio data at %1.").arg(progress)
            : qsTr("Stopped receiving audio data.")
        if (job.state === "failed") return qsTr("Audiobook · failed — %1").arg(job.error || qsTr("download failed"))
        if (job.state === "queued") return qsTr("Audiobook · queued")
        if (job.seeking && (job.state === "resolving" || job.state === "downloading"))
            return job.received > 0 ? qsTr("Audiobook · %1 · looking for seeders").arg(progress)
                                    : qsTr("Audiobook · looking for seeders")
        if (job.state === "resolving") return qsTr("Audiobook · resolving")
        return progress ? qsTr("Audiobook · %1").arg(progress) : qsTr("Audiobook · downloading")
    }
    function abTitleOf(key) {          // pairKey → display title (its lowercased "title|author" front half)
        var p = String(key || "").split("|");
        return p[0] ? p[0] : String(key || "");
    }
    Connections {
        target: root.audiobooksApi
        ignoreUnknownSignals: true
        function onActiveCountChanged() { root.abRefresh() }
        function onResolving(key) { root.abRefresh() }
        function onProgress(key, received, total) { root.abRefresh() }
        function onFinished(key, path) { root.abRefresh() }
        function onRemoved(key) { root.abRefresh() }
        function onFailed(key, reason) { root.abRefresh() }
        function onFailuresChanged() { root.abRefresh() }
    }
    property double nowTick: Date.now()     // bumped 1/s while anything cools, drives the countdown
    readonly property bool anyCooling: {
        var m = root.coolMap;
        for (var k in m) if (m[k] - root.nowTick > 0) return true;
        return false;
    }

    readonly property var worlds: [
        { key: "tankoban", title: "Tankoban", unit: "chapters, volumes & issues" },
        { key: "biblio",   title: "Biblio",   unit: "books" },
        { key: "theatre",  title: "Theatre",  unit: "files" }
    ]

    function refresh() {
        abRefresh();                       // audiobooks ride their own engine, not LocalDownloads
        if (!downloadsApi) vnRefresh();
        if (!downloadsApi) return;
        jobs = downloadsApi.activeJobs();
        jobGroups = groupJobs(jobs);
        // drop cooldowns whose job left the queue without a terminal signal
        // (e.g. cancelled) so a stale countdown never lingers.
        var present = {};
        for (var c = 0; c < jobs.length; c++) present[jobs[c].id] = true;
        var pruned = {}, dropped = false;
        for (var ck in coolMap) { if (present[ck]) pruned[ck] = coolMap[ck]; else dropped = true; }
        if (dropped) coolMap = pruned;
        var baseTotals = downloadsApi.totals || ({});
        var audioBytes = 0;
        for (var a = 0; a < abDone.length; a++) audioBytes += (abDone[a].bytes || 0);
        totalsMap = {
            items: (baseTotals.items || 0) + abDone.length,
            bytes: (baseTotals.bytes || 0) + audioBytes,
            tankoban: baseTotals.tankoban || 0,
            biblio: baseTotals.biblio || 0,
            theatre: baseTotals.theatre || 0,
            audiobook: abDone.length
        };
        vnRefresh();
        var lanes = {};
        for (var i = 0; i < worlds.length; i++)
            lanes[worlds[i].key] = downloadsApi.series(worlds[i].key);
        laneSeries = lanes;
        remoteItems = downloadsApi.availableElsewhere ? downloadsApi.availableElsewhere() : [];
        if (openLedgerKey.length) {
            ledgerItems = downloadsApi.items(openLedgerWorld, openLedgerKey);
            computeLedgerSeasons();
        }
    }

    function toggleLedger(world, key) {
        if (openLedgerWorld === world && openLedgerKey === key) {
            pendingBookLedgerReveal = "";
            openLedgerWorld = ""; openLedgerKey = ""; ledgerItems = [];
            ledgerSeasonList = []; openSeasons = ({});
            return;
        }
        if (root.tvMode) {
            // Opening a ledger commits to its new controls. An old scroll must
            // not keep the new Read target moving (or consume the first tap).
            pageGlide.settleKeyboardGlide();
            page.cancelFlick();
        }
        pendingBookLedgerReveal = root.narrowPortrait && world === "biblio" ? key : "";
        openLedgerWorld = world;
        openLedgerKey = key;
        ledgerItems = downloadsApi ? downloadsApi.items(world, key) : [];
        openSeasons = ({});
        computeLedgerSeasons();
    }

    function revealBookLedgerRow(row) {
        managing = true
        if (page.height <= 0)
            return;
        const targetY = row.mapToItem(page.contentItem, 0, row.height).y + 8 - page.height;
        if (targetY > page.contentY) {
            page.cancelFlick();
            page.contentY = Math.min(targetY, page.originY + Math.max(0, page.contentHeight - page.height));
        }
    }

    function toggleGroup(key) {
        var next = {};
        for (var k in openGroups) next[k] = openGroups[k];
        next[key] = !next[key];
        openGroups = next;   // reassign so bindings wake
    }

    property var ledgerSeasonList: []   // [{season, items, bytes, newest, arriving}] or [] = flat
    property var openSeasons: ({})

    function toggleSeason(s) {
        var next = {};
        for (var k in openSeasons) next[k] = openSeasons[k];
        next[s] = !next[s];
        openSeasons = next;
    }
    // Season groupKey for a ledger item — same derivation as the engine's
    // groupKeyFor: series base = stream id minus its trailing :season:episode.
    function seasonKeyFor(item, season) {
        var parts = (item.id || "").split(":");
        if (parts.length >= 3)
            return parts.slice(0, parts.length - 2).join(":") + ":s" + season;
        return "";
    }
    function computeLedgerSeasons() {
        var out = [], byS = {}, any = false;
        if (openLedgerWorld === "theatre") {
            for (var i = 0; i < ledgerItems.length; i++) {
                var e = ledgerItems[i];
                if (e.kind === "episode" && (e.season || 0) > 0) any = true;
            }
        }
        if (!any) { ledgerSeasonList = []; return; }
        for (var j = 0; j < ledgerItems.length; j++) {
            var it = ledgerItems[j];
            var s = it.season || 0;
            if (!byS[s]) { byS[s] = { season: s, items: [], bytes: 0, newest: 0, arriving: 0 }; out.push(byS[s]); }
            byS[s].items.push(it);
            byS[s].bytes += (it.bytes || 0);
            byS[s].newest = Math.max(byS[s].newest, it.addedAt || 0);
        }
        // live cross-reference: prefer the groupKey join (same derivation as the
        // engine: series base = stream id minus trailing :season:episode); title
        // match is only the fallback for rows whose id carries no series identity.
        for (var k = 0; k < jobs.length; k++) {
            var jb = jobs[k];
            if (jb.world !== "theatre" || jb.state === "done") continue;
            for (var g = 0; g < out.length; g++) {
                var first = out[g].items[0];
                var wantKey = seasonKeyFor(first, out[g].season);
                if (wantKey.length > 0
                        ? (jb.groupKey === wantKey)
                        : ((first.seriesTitle || "").toLowerCase() === (jb.seriesTitle || "").toLowerCase()
                           && (jb.season || 0) === out[g].season))
                    out[g].arriving++;
            }
        }
        out.sort(function(a, b) { return a.season - b.season; });
        // Default fold (newest season open) ONLY when the ledger was just opened —
        // refresh() re-runs every progress tick and must never stomp the user's folds.
        if (Object.keys(openSeasons).length === 0) {
            var open = {};
            var newestSeason = out[0] ? out[0].season : 0, newestAt = -1;
            for (var m = 0; m < out.length; m++)
                if (out[m].newest > newestAt) { newestAt = out[m].newest; newestSeason = out[m].season; }
            open[newestSeason] = true;
            openSeasons = open;
        }
        ledgerSeasonList = out;
    }

    function fmtBytes(b) {
        if (b >= 1073741824) return (b / 1073741824).toFixed(1) + " GB";
        if (b >= 1048576) return Math.round(b / 1048576) + " MB";
        if (b > 0) return Math.max(1, Math.round(b / 1024)) + " KB";
        return "";
    }
    function fmtWhen(secs) {
        if (!secs) return "";
        var d = new Date(secs * 1000), now = new Date();
        var days = Math.floor((now - d) / 86400000);
        if (days <= 0) return "added today";
        if (days === 1) return "added yesterday";
        return "added " + Qt.formatDate(d, "MMMM d");
    }
    function fmtSpeed(bps) {
        if (bps >= 1048576) return (bps / 1048576).toFixed(1) + " MB/s";
        if (bps >= 1024) return Math.round(bps / 1024) + " KB/s";
        return "";
    }
    function fmtEta(secs) {
        if (secs === undefined || secs === null || secs < 0) return "";
        if (secs >= 5400) return "~" + (secs / 3600).toFixed(1) + " h left";
        if (secs >= 60) return "~" + Math.round(secs / 60) + " min left";
        return "~" + Math.round(secs) + " s left";
    }
    // ms until a cooling job resumes (0 = not cooling). Reads nowTick + coolMap so
    // any binding calling it re-evaluates on every countdown tick.
    function coolMsFor(id) {
        var u = root.coolMap[id];
        if (!u) return 0;
        var rem = u - root.nowTick;
        return rem > 0 ? rem : 0;
    }
    function fmtCooldown(ms) {
        var s = Math.ceil(ms / 1000);
        var mm = Math.floor(s / 60), ss = s % 60;
        return mm + ":" + (ss < 10 ? "0" : "") + ss;
    }
    function clearCool(id) {
        if (root.coolMap[id] === undefined) return;
        var next = {};
        for (var k in root.coolMap) if (k !== id) next[k] = root.coolMap[k];
        root.coolMap = next;   // reassign so bindings wake
    }
    // The group is a view, not an operation. Never extend consent to jobs
    // that appeared while the prompt was open, even after a resolver splits.
    function requestCancellation(world, rows, title) {
        const ids = rows.filter(r => r.canCancel === true).map(r => r.id)
        if (!ids.length) return
        confirmAction(ids.length === 1 ? qsTr("Cancel download?") : qsTr("Cancel %1 downloads?").arg(ids.length),
                      qsTr("%1\nPartial files will be deleted.").arg(title || qsTr("Download")),
                      qsTr("Cancel download"), function() {
            const current = root.downloadsApi.activeJobs()
            const targets = current.filter(j => j.world === world && j.canCancel === true && ids.includes(j.id))
            const failed = []
            for (const job of targets) {
                if (root.downloadsApi.cancel(world, job.id) === false)
                    failed.push(job.title || job.id)
            }
            if (failed.length)
                root.mutationMessage = qsTr("Couldn't cancel %1. Review the remaining downloads.").arg(failed.join(", "))
            else if (targets.length !== ids.length)
                root.mutationMessage = qsTr("The download list changed. Review the remaining downloads.")
        })
    }
    // Fold flat jobs into checkout groups (a season = a view of the queue).
    function groupJobs(list) {
        var groups = [], byKey = {};
        for (var i = 0; i < list.length; i++) {
            var j = list[i];
            var key = (j.world || "") + "|" + (j.groupKey || j.id);
            var g = byKey[key];
            if (!g) {
                g = { key: key, world: j.world || "theatre", rows: [],
                      doneCount: 0, liveCount: 0, received: 0, total: 0,
                      speed: 0, eta: -1 };
                byKey[key] = g;
                groups.push(g);
            }
            g.rows.push(j);
            if (j.state === "done") g.doneCount++;
            else if (isLiveState(j.state)) g.liveCount++;
            if ((j.total || 0) > 0) {
                g.received += (j.received || 0);
                g.total += j.total;
            }
            if (j.state === "downloading") g.speed += (j.speed || 0);
            var eta = (j.etaSec === undefined || j.etaSec === null) ? -1 : j.etaSec;
            if (eta >= 0) g.eta = Math.max(g.eta, eta);
        }
        for (var k = 0; k < groups.length; k++) {
            var g2 = groups[k];
            // m_acq (the manga-volume acquisition map) is a QHash — iteration order is
            // unspecified and can change on rehash. Without this, a batch's expanded fold
            // would visibly reshuffle its members on every refresh tick.
            g2.rows.sort(function(a, b) { return (a.id < b.id) ? -1 : (a.id > b.id ? 1 : 0); });
            g2.count = g2.rows.length;
            g2.single = g2.count === 1;
            g2.hasKnownTotal = g2.total > 0;
            g2.ratio = g2.hasKnownTotal
                    ? Math.max(0, Math.min(1, g2.received / g2.total))
                    : 0;
            var first = g2.rows[0];
            g2.season = first.season || 0;
            g2.seriesTitle = first.seriesTitle || "";
            // groupUnit is a POSITIVE, opt-in gate (not "world === theatre"): only a producer
            // that actually emits it (manga volumes, future multi-part comics) takes this
            // branch, so Theatre's season titling — and any future world that emits neither —
            // falls through unchanged. Hoisted onto the group, not read as first.groupUnit at
            // the use site, so it survives the row sort above.
            g2.groupUnit = first.groupUnit || "";
            var base = g2.seriesTitle || first.title || "Download";
            g2.title = g2.single ? (first.title || "Download")
                     : g2.groupUnit
                         ? base + " — " + g2.count + " " + g2.groupUnit
                         : base + " — Season " + g2.season;
        }
        return groups;
    }
    // deterministic quiet cover tones per title (styling, not data)
    function coverTone(title, dark) {
        var h = 0;
        for (var i = 0; i < title.length; i++) h = ((h << 5) - h + title.charCodeAt(i)) | 0;
        var hue = ((h % 360) + 360) % 360;
        return Qt.hsla(hue / 360, 0.22, dark ? 0.10 : 0.22, 1);
    }

    Component.onCompleted: refresh()
    onVisibleChanged: if (visible) refresh()
    Connections {
        target: root.downloadsApi
        ignoreUnknownSignals: true
        function onChanged() { root.refresh() }
    }
    // Cooldown feed — `Downloads` (MangaDownloader) is the only backbone that
    // rate-limits with a pause+resume, so its paused() is where the truth lives.
    // Any progress/finish/fail for that chapter means the wall lifted → clear.
    Connections {
        target: typeof Downloads !== "undefined" ? Downloads : null
        function onPaused(chapterId, resumeInMs) {
            var next = {};
            for (var k in root.coolMap) next[k] = root.coolMap[k];
            next[chapterId] = Date.now() + resumeInMs;
            root.coolMap = next;
            root.nowTick = Date.now();
        }
        function onProgress(chapterId, done, total) { root.clearCool(chapterId) }
        function onFinished(chapterId) { root.clearCool(chapterId) }
        function onFailed(chapterId, reason) { root.clearCool(chapterId) }
        function onRemoved(chapterId) { root.clearCool(chapterId) }
    }
    Timer {   // live countdown — only ticks while something is actually cooling
        interval: 1000; repeat: true; running: root.anyCooling
        onTriggered: root.nowTick = Date.now()
    }

    MouseArea { anchors.fill: parent }
    Rectangle { anchors.fill: parent; color: "#000000" }

    Item {
        id: downloadWallpaper
        anchors.fill: parent
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: root.backdrop
            live: true
            hideSource: false
            visible: root.backdrop !== null
        }
        Image { anchors.fill: parent; visible: root.backdrop === null
                source: Wallpapers.defaultBackgroundSource(typeof Content !== "undefined" ? Content : null)
                fillMode: Image.PreserveAspectCrop; cache: true }
        Rectangle {
            anchors.fill: parent
            // The shell's veil already darkens the poster glow. A second layer turns it to mud.
            color: Qt.rgba(0.03,0.04,0.07,root.managing ? 0.86 : Window.window?.downloadedAtmosphere ? 0.06 : 0.25)
            Behavior on color { ColorAnimation { duration: 360 } }
        }
    }

    DownloadMediaView {
        id: mediaView
        anchors.fill: parent
        owner: root
        wallpaper: downloadWallpaper
        visible: !root.managing
        enabled: !root.confirmationOpen && !root.deletingAllDownloads
    }
    Flickable {
        id: page
        visible: root.managing
        enabled: !root.deletingAllDownloads
        objectName: "downloadsPageScroll"   // test-only seam: Lanista ui-scroll target for the ledger Read action
        anchors.fill: parent
        anchors.bottomMargin: Math.max(root.contentBottomInset, downloadsNav.tvDockBottomInset)
        contentWidth: width
        contentHeight: col.implicitHeight + 140
        clip: true
        pixelAligned: false
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        Accessible.role: Accessible.Pane
        Accessible.name: "Downloads content"
        Keys.onPressed: (event) => { if (!root.tvMode) pageKeys.handle(event) }
        Keys.onReleased: (event) => pageKeys.handleRelease(event)
        ScrollBar.vertical: HouseScrollBar { flick: page }

        Column {
            id: col
            x: root.narrowPortrait ? 18 : theme.margin
            width: root.width - x * 2
            topPadding: 58
            spacing: 0

            // ---- header ----
            Text { text: "COLOSSEUM · LOCAL"; color: theme.inkDimmer
                   font.family: theme.ui; font.pixelSize: 12; font.letterSpacing: 2.6; font.weight: Font.DemiBold }
            Item {
                width: parent.width
                height: downloadsTitle.implicitHeight + (root.width < 640 ? deleteAllButton.height + 12 : 0)
                Text {
                    id: downloadsTitle
                    text: "Downloads"; color: theme.ink; topPadding: 8
                    font.family: theme.display; font.pixelSize: root.phoneNarrow ? 40 : 56; font.letterSpacing: -1
                }
                Rectangle {
                    id: deleteAllButton
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: root.width < 640 ? 0 : 8
                    width: deleteAllLabel.implicitWidth + 28
                    height: 36
                    radius: 18
                    enabled: !!root.downloadsApi && !root.deletingAllDownloads
                             && (!root.locationApi || !root.locationApi.pending)
                             && ((root.totalsMap.items || 0) > 0 || root.jobs.length > 0 || Object.keys(root.abActive).length > 0)
                    color: deleteAllInput.interactionActive ? "#543238" : "#302027"
                    border.color: "#805058"
                    opacity: enabled || root.deletingAllDownloads ? 1 : 0.45
                    Text {
                        id: deleteAllLabel
                        anchors.centerIn: parent
                        text: root.deletingAllDownloads ? qsTr("Deleting…") : qsTr("Delete all downloads")
                        color: "#efb2b2"
                        font.family: theme.ui
                        font.pixelSize: 13
                    }
                    KeyboardAction {
                        id: deleteAllInput
                        objectName: "deleteAllDownloadsAction"
                        anchors.fill: parent
                        accessibleName: deleteAllLabel.text
                        focusRadius: 18
                        onTriggered: root.requestDeleteAllDownloads()
                    }
                }
            }
            Item { width: 1; height: 20 }
            Rectangle { width: 34; height: 3; radius: 2; color: theme.gold }

            Column {
                width: parent.width
                visible: !!root.locationApi
                topPadding: 16
                spacing: 8

                Text {
                    width: parent.width
                    text: root.locationApi ? root.locationApi.currentPath : ""
                    color: theme.ink
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.family: theme.ui
                    font.pixelSize: 13
                    Accessible.name: qsTr("Current download folder") + " " + text
                }

                Flow {
                    width: parent.width
                    spacing: 10
                    Rectangle {
                        width: Math.min(parent.width, locationLabel.implicitWidth + 28)
                        height: 36
                        radius: 18
                        enabled: root.locationApi && !root.locationApi.working
                        opacity: enabled ? 1 : 0.5
                        color: locationInput.interactionActive ? "#ffd968" : theme.gold
                        Text {
                            id: locationLabel
                            anchors.centerIn: parent
                            text: root.locationApi && root.locationApi.pending
                                ? qsTr("Resume download move") : qsTr("Change download location")
                            color: "#111217"
                            font.family: theme.ui
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        KeyboardAction {
                            id: locationInput
                            objectName: "changeDownloadLocationAction"
                            anchors.fill: parent
                            accessibleName: locationLabel.text
                            focusRadius: 18
                            onTriggered: {
                                if (root.locationApi.pending)
                                    root.locationApi.retryMove();
                                else
                                    downloadFolderPicker.open();
                            }
                        }
                    }

                    VaultLibraryComboBox {
                        id: speedLimit
                        objectName: "downloadSpeedLimit"
                        visible: !!root.downloadsApi && root.downloadsApi.downloadLimitKiB !== undefined
                        width: Math.min(parent.width, 226)
                        height: Math.max(36, root.actionTargetSize)
                        readonly property var rates: [0, 256, 512, 1024, 2048, 5120, 10240, 20480, 51200, 102400]
                        readonly property int limit: visible ? root.downloadsApi.downloadLimitKiB : 0
                        function formatRate(kib) {
                            if (!kib) return qsTr("Unlimited")
                            return kib < 1024 ? qsTr("%1 KiB/s").arg(kib) : qsTr("%1 MiB/s").arg(kib / 1024)
                        }
                        model: rates.map(kib => formatRate(kib))
                        currentIndex: rates.indexOf(limit)
                        displayText: qsTr("Download speed · %1").arg(formatRate(limit))
                        Accessible.name: displayText
                        onActivated: index => root.downloadsApi.downloadLimitKiB = rates[index]
                    }
                }

                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: root.locationApi ? root.locationApi.status : ""
                    color: theme.inkDim
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.family: theme.ui
                    font.pixelSize: 13
                }
            }

            // one quiet inline metrics line — no stat cards, no pills
            Text {
                topPadding: 16
                width: root.narrowPortrait || root.phoneNarrow ? parent.width : implicitWidth
                wrapMode: root.narrowPortrait || root.phoneNarrow ? Text.Wrap : Text.NoWrap
                lineHeight: root.narrowPortrait || root.phoneNarrow ? 1.35 : 1.0
                textFormat: Text.StyledText
                font.family: theme.ui; font.pixelSize: 13
                color: theme.inkDimmer
                text: {
                    var t = root.totalsMap || {};
                    var parts = [
                        "<b><font color='#f7f7f5'>" + (t.items || 0) + "</font></b> items"
                    ];
                    if (t.bytes) parts.push("<b><font color='#f7f7f5'>" + root.fmtBytes(t.bytes) + "</font></b> on disk");
                    parts.push("Tankoban <font color='#c9c8d0'>" + (t.tankoban || 0) + "</font>");
                    parts.push("Biblio <font color='#c9c8d0'>" + (t.biblio || 0) + "</font>");
                    parts.push("Theatre <font color='#c9c8d0'>" + (t.theatre || 0) + "</font>");
                    parts.push("Audiobooks <font color='#c9c8d0'>" + (t.audiobook || 0) + "</font>");
                    parts.push("Vinyl <font color='#c9c8d0'>" + (t.vinyl || 0) + "</font>");
                    if (root.liveJobCount) parts.push("<b><font color='#f0c44a'>" + root.liveJobCount + " arriving</font></b>");
                    if (root.attentionCount) parts.push("<b><font color='#c98b8b'>" + root.attentionCount + " need attention</font></b>");
                    return parts.join("  ·  ");
                }
            }
            Text {
                visible: root.mutationMessage.length > 0
                topPadding: 10
                width: parent.width
                text: root.mutationMessage
                color: "#c98b8b"
                font.family: theme.ui
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }
            Text {
                objectName: "backgroundDownloadMessage"
                visible: root.backgroundDownloadMessage.length > 0
                topPadding: 10
                width: parent.width
                text: root.backgroundDownloadMessage
                color: theme.gold
                font.family: theme.ui
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }

            // ============ NOW ARRIVING — the manager zone ============
            // Ratified: agents/colosseum-downloads-manager-mock.html (2026-07-05).
            // A checkout folds to ONE collapsible group; rows carry their own
            // numbers and exact-row controls. Detail is honest: progress, speed,
            // ETA, size — our files arrive over plain HTTP from our own engine.
            Column {
                width: col.width
                visible: root.jobGroups.length > 0 || Object.keys(root.abActive).length > 0 || root.vnActive.length > 0
                topPadding: 40
                spacing: 16

                SectionHeading {
                    title: "Now arriving"
                    metadata: root.liveJobCount + (root.liveJobCount === 1 ? " live job" : " live jobs")
                              + (root.attentionCount > 0 ? " · " + root.attentionCount + " need attention" : "")
                    metadataColor: theme.inkDimmer
                }

                Rectangle {
                    width: col.width
                    implicitHeight: groupsCol.implicitHeight
                    radius: 18
                    color: Qt.rgba(0.04, 0.045, 0.065, 0.48)
                    border.width: 1; border.color: theme.edge
                    clip: true

                    Column {
                        id: groupsCol
                        width: parent.width

                        Repeater {
                            model: root.jobGroups
                            delegate: Column {
                                id: grp
                                required property var modelData
                                required property int index
                                readonly property bool open: root.openGroups[grp.modelData.key] === true
                                width: groupsCol.width

                                // ---- group header ----
                                Item {
                                    id: groupHeader
                                    width: parent.width
                                    readonly property real captionInset: grp.modelData.single ? 16 : 34
                                    height: root.narrowPortrait
                                        ? (actsRow.height > 0 ? actsRow.y + actsRow.height : actionTop) + 8
                                        : 76
                                    readonly property real actionTop: metadataBottom + (progressTrack.visible ? 10 + progressTrack.height : 2)
                                    readonly property real metadataBottom: numsT.visible ? numsT.y + numsT.height
                                        : groupCaption.y + groupCaption.height

                                    Rectangle { // hairline between groups
                                        visible: grp.index > 0
                                        anchors.left: parent.left; anchors.right: parent.right
                                        anchors.top: parent.top
                                        height: 1; color: Qt.rgba(1, 1, 1, 0.06)
                                    }
                                    KeyboardAction {
                                        id: groupDisclosure
                                        anchors.fill: parent
                                        enabled: !grp.modelData.single
                                        focusEnabled: enabled
                                        accessibleName: (grp.open ? "Collapse " : "Expand ") + grp.modelData.title
                                        focusRadius: 10
                                        onTriggered: root.toggleGroup(grp.modelData.key)
                                    }
                                    Text { // chevron (fold handle) — multi-row groups only
                                        visible: !grp.modelData.single
                                        x: root.narrowPortrait ? 12 : 26
                                        anchors.verticalCenter: root.narrowPortrait ? groupCaption.verticalCenter : parent.verticalCenter
                                        text: "›"; color: theme.inkDimmer; font.pixelSize: 18
                                        rotation: grp.open ? 90 : 0
                                        Behavior on rotation { NumberAnimation { duration: 120 } }
                                    }
                                    Column {
                                        id: groupCaption
                                        anchors.left: parent.left
                                        anchors.leftMargin: root.narrowPortrait ? groupHeader.captionInset : 52
                                        anchors.right: root.narrowPortrait ? parent.right : numsT.left
                                        anchors.rightMargin: 16
                                        anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
                                        y: root.narrowPortrait ? 12 : 0
                                        spacing: 4
                                        Text {
                                            width: parent.width
                                            textFormat: Text.PlainText
                                            text: grp.modelData.title
                                            color: theme.ink; font.family: theme.ui
                                            font.pixelSize: 15; font.weight: Font.DemiBold
                                            wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                                            elide: root.narrowPortrait ? Text.ElideNone : Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width
                                            textFormat: Text.PlainText
                                            text: {
                                                var w = grp.modelData.world;
                                                var wn = w === "tankoban" ? "Tankoban" : w === "biblio" ? "Biblio" : "Theatre";
                                                if (grp.modelData.single) {
                                                    var r0 = grp.modelData.rows[0];
                                                    if (r0.state === "failed")
                                                        return wn + " · " + (r0.error || "download failed");
                                                    if (r0.state === "stopping") return qsTr("Stopping…");
                                                    if (r0.state === "finishing") return qsTr("Finishing…");
                                                    if (r0.state === "queued")
                                                        return wn + " · queued — waits its turn";
                                                    if (r0.state === "paused")
                                                        return wn + " · paused — holds its place";
                                                    if (r0.state === "resolving")
                                                        // Tankoban/Biblio pull a torrent that's already picked — there is no
                                                        // "stream" to find; the engine is fetching the torrent's file list
                                                        // from the swarm. Only Theatre genuinely picks among streams.
                                                        return wn + " · " + (w === "theatre" ? "resolving — finding the best stream"
                                                                                             : "resolving — reading the torrent");
                                                    if (r0.state === "choosing")
                                                        return qsTr("%1 · pick its file from the volume's sources").arg(wn);
                                                    if (r0.state === "extracting")
                                                        return wn + " · unpacking";
                                                    if (r0.state === "done")
                                                        return wn + " · landed";
                                                    // The measured byte count lives on the status line in portrait.
                                                    var d = root.narrowPortrait && grp.modelData.total > 0 ? "" : (r0.detail || "");
                                                    var base = d.length ? (wn + " · " + d) : wn;
                                                    // honest cooldown: a soft-blocked source parked
                                                    // this job's page download; show the live resume
                                                    // countdown so it never reads as stuck at "0 of 58 pages".
                                                    var cd = root.coolMsFor(r0.id);
                                                    if (cd > 0)
                                                        base += " · source cooling down — resumes in "
                                                                + root.fmtCooldown(cd);
                                                    return base;
                                                }
                                                // Same positive opt-in gate as the group title: only a
                                                // producer that emits groupUnit (manga volumes, future
                                                // multi-part comics) takes this line; Theatre falls through
                                                // to its unchanged "season checkout" subtitle.
                                                return grp.modelData.groupUnit
                                                    ? wn + " · " + grp.modelData.count + " " + grp.modelData.groupUnit
                                                    : wn + " · season checkout · " + grp.modelData.count + " episodes";
                                            }
                                            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                            wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                                            elide: root.narrowPortrait ? Text.ElideNone : Text.ElideRight
                                        }
                                    }
                                    Text {
                                        id: numsT
                                        anchors.left: root.narrowPortrait ? parent.left : undefined
                                        anchors.leftMargin: groupHeader.captionInset
                                        anchors.right: root.narrowPortrait ? parent.right : actsRow.left
                                        anchors.rightMargin: root.narrowPortrait ? 16 : 24
                                        anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
                                        y: root.narrowPortrait ? groupCaption.y + groupCaption.height + 4 : 0
                                        visible: !root.narrowPortrait || text.length > 0
                                        wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                                        horizontalAlignment: root.narrowPortrait ? Text.AlignLeft : Text.AlignRight
                                        textFormat: Text.StyledText
                                        text: {
                                            var parts = [];
                                            if (!grp.modelData.single)
                                                parts.push("<b><font color='#f7f7f5'>" + grp.modelData.doneCount
                                                           + " of " + grp.modelData.count + "</font></b> landed");
                                            if (grp.modelData.total > 0)
                                                parts.push(root.fmtBytes(grp.modelData.received)
                                                           + " of " + root.fmtBytes(grp.modelData.total));
                                            if (grp.modelData.speed > 0) {
                                                var hsp = root.fmtSpeed(grp.modelData.speed);
                                                if (hsp.length) parts.push("<font color='#f0c44a'><b>" + hsp + "</b></font>");
                                            }
                                            var eta = root.fmtEta(grp.modelData.eta);
                                            if (eta.length) parts.push(eta);
                                            return parts.join(" · ");
                                        }
                                        color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                                    }
                                    Rectangle {
                                        id: progressTrack
                                        objectName: "downloadsArrivingProgress"
                                        visible: root.narrowPortrait && grp.modelData.liveCount > 0 && grp.modelData.hasKnownTotal
                                        x: groupHeader.captionInset
                                        y: groupHeader.metadataBottom + 8
                                        width: Math.max(0, parent.width - x - 16)
                                        height: 3
                                        radius: height / 2
                                        color: theme.glassHi
                                        Rectangle {
                                            width: parent.width * grp.modelData.ratio
                                            height: parent.height
                                            radius: parent.radius
                                            color: theme.gold
                                        }
                                    }
                                    Flow {
                                        id: actsRow
                                        anchors.left: root.narrowPortrait ? parent.left : undefined
                                        anchors.leftMargin: groupHeader.captionInset
                                        anchors.right: parent.right
                                        anchors.rightMargin: root.narrowPortrait ? 16 : 26
                                        anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
                                        y: root.narrowPortrait ? groupHeader.actionTop : 0
                                        spacing: root.narrowPortrait ? 12 : 20
                                        Text {
                                            // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                            width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: root.narrowPortrait ? Text.AlignTop : Text.AlignVCenter
                                            topPadding: root.narrowPortrait ? 4 : 0
                                            // Lanista-only observation seams; behavior and click routing unchanged.
                                            objectName: (grp.modelData.single ? "downloadsPlayArriving_" : "downloadsPlayArrivingGroup_") + String(grp.modelData.rows[0].id || "")
                                            readonly property bool diskFirstReady:
                                                Number(grp.modelData.rows[0].received || 0) > 8 * 1024 * 1024
                                            // play-while-arriving (2026-07-20): a LIVE job can be
                                            // watched now — only once it's actually downloading
                                            // with a resolved url (never queued/resolving).
                                            visible: grp.modelData.single
                                                     && grp.modelData.rows[0].canPlay === true
                                            text: "Play"
                                            color: hPlayInput.interactionActive ? "#ffd968" : theme.gold
                                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                            KeyboardAction { id: hPlayInput; anchors.fill: parent
                                                accessibleName: "Play arriving download"; showFocusFrame: false
                                                onTriggered: root.playArrivingRequested(grp.modelData.rows[0]) }
                                        }
                                        Text {
                                            // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                            width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: root.narrowPortrait ? Text.AlignTop : Text.AlignVCenter
                                            topPadding: root.narrowPortrait ? 4 : 0
                                            visible: grp.modelData.single
                                                     && grp.modelData.rows[0].canRetry === true
                                            text: "Retry"
                                            color: hRetryInput.interactionActive ? "#ffd968" : theme.gold
                                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                            KeyboardAction { id: hRetryInput; anchors.fill: parent
                                                accessibleName: "Retry download"; showFocusFrame: false
                                                onTriggered: root.downloadsApi.retry(grp.modelData.world, grp.modelData.rows[0].id) }
                                        }
                                        Text {
                                            // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                            width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: root.narrowPortrait ? Text.AlignTop : Text.AlignVCenter
                                            topPadding: root.narrowPortrait ? 4 : 0
                                            id: hPauseT
                                            readonly property bool anyRunning: {
                                                var rows = grp.modelData.rows;
                                                for (var i = 0; i < rows.length; i++)
                                                    if (rows[i].canPause === true) return true;
                                                return false;
                                            }
                                            readonly property bool anyPaused: {
                                                var rows = grp.modelData.rows;
                                                for (var i = 0; i < rows.length; i++)
                                                    if (rows[i].canResume === true) return true;
                                                return false;
                                            }
                                            visible: anyRunning || anyPaused
                                            text: anyRunning
                                                  ? (grp.modelData.single ? "Pause" : "Pause season")
                                                  : (grp.modelData.single ? "Resume" : "Resume season")
                                            color: hPauseInput.interactionActive ? "#ffd968" : theme.gold
                                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                            KeyboardAction { id: hPauseInput; anchors.fill: parent
                                                accessibleName: hPauseT.text; showFocusFrame: false
                                                onTriggered: {
                                                    var rows = grp.modelData.rows;
                                                    var pausing = hPauseT.anyRunning;
                                                    for (var k = 0; k < rows.length; k++) {
                                                        var i = pausing ? rows.length - 1 - k : k;
                                                        if (pausing && rows[i].canPause === true)
                                                            root.downloadsApi.pause(grp.modelData.world, rows[i].id);
                                                        else if (!pausing && rows[i].canResume === true)
                                                            root.downloadsApi.resume(grp.modelData.world, rows[i].id);
                                                    }
                                                } }
                                        }
                                        Text {
                                            // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                            width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: root.narrowPortrait ? Text.AlignTop : Text.AlignVCenter
                                            topPadding: root.narrowPortrait ? 4 : 0
                                            visible: grp.modelData.single
                                                     && grp.modelData.rows[0].state === "failed"
                                                     && grp.modelData.rows[0].canRetry !== true
                                            text: grp.modelData.world === "biblio" ? "Open Biblio" : "Open Tankoban"
                                            color: hSourceInput.interactionActive ? "#ffd968" : theme.gold
                                            font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                            KeyboardAction { id: hSourceInput; anchors.fill: parent
                                                accessibleName: "Open " + (grp.modelData.world === "biblio" ? "Biblio" : "Tankoban")
                                                showFocusFrame: false
                                                onTriggered: root.openWorldRequested(grp.modelData.world) }
                                        }
                                        Text {
                                            // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                            width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                            horizontalAlignment: Text.AlignHCenter
                                            readonly property bool anyCancelable: {
                                                var rows = grp.modelData.rows;
                                                for (var i = 0; i < rows.length; i++)
                                                    if (rows[i].canCancel === true) return true;
                                                return false;
                                            }
                                            verticalAlignment: root.narrowPortrait ? Text.AlignTop : Text.AlignVCenter
                                            topPadding: root.narrowPortrait ? 4 : 0
                                            visible: anyCancelable
                                                     || (grp.modelData.single
                                                         && grp.modelData.rows[0].canDismiss === true)
                                            text: grp.modelData.single && grp.modelData.rows[0].canDismiss === true
                                                  ? "Dismiss"
                                                  : (grp.modelData.single ? "Cancel" : grp.modelData.groupUnit ? "Cancel group" : "Cancel season")
                                            color: hCancelInput.interactionActive ? theme.ink : theme.inkDimmer
                                            font.family: theme.ui; font.pixelSize: 12
                                            KeyboardAction { id: hCancelInput; anchors.fill: parent
                                                accessibleName: parent.text; showFocusFrame: false
                                                onTriggered: {
                                                            var rows = grp.modelData.rows;
                                                            if (grp.modelData.single && rows[0].canDismiss === true) {
                                                                root.downloadsApi.dismissFailure(grp.modelData.world, rows[0].id);
                                                                return;
                                                            }
                                                            root.requestCancellation(grp.modelData.world, rows, grp.modelData.title)
                                                        } }
                                        }
                                    }
                                    Rectangle { // aggregate: gold lives on the bottom edge
                                        anchors.left: parent.left; anchors.bottom: parent.bottom
                                        width: parent.width * grp.modelData.ratio
                                        height: 3; color: theme.gold
                                        visible: !root.narrowPortrait && grp.modelData.liveCount > 0 && grp.modelData.hasKnownTotal
                                    }
                                }

                                // ---- episode rows (fold) ----
                                Repeater {
                                    model: (grp.open && !grp.modelData.single) ? grp.modelData.rows : []
                                    delegate: Item {
                                        id: epRow
                                        required property var modelData
                                        width: grp.width
                                        height: 54

                                        Rectangle {
                                            anchors.left: parent.left; anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 1; color: Qt.rgba(1, 1, 1, 0.06)
                                        }
                                        Text {
                                            id: epNoT
                                            x: 52; anchors.verticalCenter: parent.verticalCenter
                                            width: 60
                                            // badge is a positive opt-in gate: manga volumes emit
                                            // "Vol. N" (MangaTankobanService's own label, passed through
                                            // unchanged); Theatre never emits it and keeps its "E01" text;
                                            // a future producer with neither renders an honest blank gutter
                                            // instead of a lie.
                                            text: epRow.modelData.badge
                                                  ? epRow.modelData.badge
                                                  : (epRow.modelData.episode > 0
                                                     ? "E" + (epRow.modelData.episode < 10 ? "0" : "") + epRow.modelData.episode
                                                     : "")
                                            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                            elide: Text.ElideRight
                                        }
                                        Column {
                                            anchors.left: epNoT.right; anchors.leftMargin: 8
                                            anchors.right: epNums.left; anchors.rightMargin: 16
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 3
                                            Text {
                                                width: parent.width
                                                textFormat: Text.PlainText
                                                text: epRow.modelData.title || "Episode"
                                                color: epRow.modelData.state === "done" || epRow.modelData.state === "queued"
                                                       || epRow.modelData.state === "paused"
                                                       ? theme.inkDim : theme.ink
                                                font.family: theme.ui; font.pixelSize: 14; font.weight: Font.Medium
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                width: parent.width
                                                textFormat: Text.PlainText
                                                text: epRow.modelData.state === "downloading" ? "downloading"
                                                    : epRow.modelData.state === "resolving"
                                                        ? (grp.modelData.world === "theatre" ? "resolving — finding the best stream"
                                                                                             : "resolving — reading the torrent")
                                                    : epRow.modelData.state === "choosing" ? qsTr("pick its file from the volume's sources")
                                                    : epRow.modelData.state === "queued" ? "queued — waits its turn"
                                                    : epRow.modelData.state === "paused" ? "paused — holds its place"
                                                    : epRow.modelData.state === "failed"
                                                          ? "failed — " + (epRow.modelData.error || "download failed")
                                                    : "landed — on the Theatre shelf"
                                                color: epRow.modelData.state === "failed"
                                                       ? "#c98b8b" : theme.inkDimmer
                                                font.family: theme.ui; font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }
                                        Text {
                                            id: epNums
                                            anchors.right: epActs.left; anchors.rightMargin: 20
                                            anchors.verticalCenter: parent.verticalCenter
                                            textFormat: Text.StyledText
                                            text: {
                                                var m = epRow.modelData;
                                                if (m.state === "downloading") {
                                                    var parts = [];
                                                    var sp = root.fmtSpeed(m.speed || 0);
                                                    if (sp.length) parts.push("<font color='#f0c44a'><b>" + sp + "</b></font>");
                                                    if (m.total > 0) {
                                                        parts.push(Math.round((m.ratio || 0) * 100) + "%");
                                                        parts.push(root.fmtBytes(m.received || 0) + " of " + root.fmtBytes(m.total));
                                                    }
                                                    return parts.join(" · ");
                                                }
                                                if (m.state === "done" && m.total > 0) return root.fmtBytes(m.total);
                                                if (m.state === "paused" && m.total > 0)
                                                    return root.fmtBytes(m.received || 0) + " of " + root.fmtBytes(m.total);
                                                return "—";
                                            }
                                            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                                        }
                                        Row {
                                            id: epActs
                                            anchors.right: parent.right; anchors.rightMargin: 26
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 16
                                            Text {
                                                visible: epRow.modelData.state === "done"
                                                text: "✓"; color: theme.inkDim
                                                font.family: theme.ui; font.pixelSize: 13
                                            }
                                            Text {
                                                // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                                width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                                // Same Lanista-only observation seams for grouped episode rows.
                                                objectName: "downloadsPlayArriving_" + String(epRow.modelData.id || "")
                                                readonly property bool diskFirstReady:
                                                    Number(epRow.modelData.received || 0) > 8 * 1024 * 1024
                                                // play-while-arriving (2026-07-20): same gate as the
                                                // single card — downloading + resolved url only.
                                                visible: epRow.modelData.canPlay === true
                                                text: "Play"
                                                color: rPlayInput.interactionActive ? "#ffd968" : theme.gold
                                                font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                                KeyboardAction { id: rPlayInput; anchors.fill: parent
                                                    accessibleName: "Play arriving download"; showFocusFrame: false
                                                    onTriggered: root.playArrivingRequested(epRow.modelData) }
                                            }
                                            Text {
                                                // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                                width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                                visible: epRow.modelData.canPause === true
                                                         || epRow.modelData.canResume === true
                                                text: epRow.modelData.canResume === true ? "Resume" : "Pause"
                                                color: rPauseInput.interactionActive ? "#ffd968" : theme.gold
                                                font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                                KeyboardAction { id: rPauseInput; anchors.fill: parent
                                                    accessibleName: parent.text; showFocusFrame: false
                                                    onTriggered: epRow.modelData.canResume === true
                                                               ? root.downloadsApi.resume(epRow.modelData.world, epRow.modelData.id)
                                                               : root.downloadsApi.pause(epRow.modelData.world, epRow.modelData.id) }
                                            }
                                            Text {
                                                // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                                width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                                visible: epRow.modelData.canRetry === true
                                                text: "Retry"
                                                color: rRetryInput.interactionActive ? "#ffd968" : theme.gold
                                                font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold
                                                KeyboardAction { id: rRetryInput; anchors.fill: parent
                                                    accessibleName: "Retry download"; showFocusFrame: false
                                                    onTriggered: root.downloadsApi.retry(epRow.modelData.world, epRow.modelData.id) }
                                            }
                                            Text {
                                                // Android touch host: glyph unchanged, hit host >= 48 (desktop: implicit size).
                                                width: Math.max(implicitWidth, root.actionTargetSize); height: Math.max(implicitHeight, root.actionTargetSize)
                                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                                visible: epRow.modelData.canCancel === true
                                                         || epRow.modelData.canDismiss === true
                                                text: epRow.modelData.canDismiss === true ? "Dismiss" : "Cancel"
                                                color: rCancelInput.interactionActive ? theme.ink : theme.inkDimmer
                                                font.family: theme.ui; font.pixelSize: 12
                                                KeyboardAction { id: rCancelInput; anchors.fill: parent
                                                    accessibleName: parent.text; showFocusFrame: false
                                                    onTriggered: {
                                                                if (epRow.modelData.canDismiss === true) {
                                                                    root.downloadsApi.dismissFailure(epRow.modelData.world, epRow.modelData.id);
                                                                    return;
                                                                }
                                                                const row = epRow.modelData
                                                                root.requestCancellation(row.world, [row], row.title)
                                                            } }
                                            }
                                        }
                                        Rectangle { // per-row progress on the bottom edge
                                            anchors.left: parent.left; anchors.bottom: parent.bottom
                                            anchors.leftMargin: 52
                                            width: (parent.width - 78) * (epRow.modelData.ratio || 0)
                                            height: 2; color: theme.gold
                                            visible: epRow.modelData.state === "downloading"
                                                     && (epRow.modelData.total || 0) > 0
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: Object.keys(root.abActive)
                            delegate: Item {
                                id: managerAudioRow
                                required property var modelData
                                readonly property var st: root.abActive[modelData] || ({})
                                readonly property bool canReplace: st.state === "failed" && !!st.attempt
                                    && !!st.pairKey && !!st.title && (!!st.author || !!st.workId)
                                readonly property bool stacked: canReplace && width < 480
                                width: groupsCol.width
                                height: Math.max(58, managerAudioLabels.implicitHeight
                                    + (stacked ? managerAudioActions.height + 24 : 16))

                                Rectangle {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    anchors.top: parent.top
                                    height: 1; color: Qt.rgba(1, 1, 1, 0.06)
                                }
                                Column {
                                    id: managerAudioLabels
                                    anchors.left: parent.left
                                    anchors.leftMargin: managerAudioRow.stacked ? 18 : 52
                                    anchors.right: managerAudioRow.stacked ? parent.right : managerAudioActions.left
                                    anchors.rightMargin: 18
                                    anchors.top: managerAudioRow.stacked ? parent.top : undefined
                                    anchors.topMargin: 8
                                    anchors.verticalCenter: managerAudioRow.stacked ? undefined : parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width
                                        textFormat: Text.PlainText
                                        text: managerAudioRow.st.title || root.abTitleOf(managerAudioRow.modelData)
                                        color: theme.ink
                                        font.family: theme.ui; font.pixelSize: 14; font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        objectName: "downloadsAudiobookStatus_" + managerAudioRow.modelData
                                        text: root.audiobookJobText(managerAudioRow.st)
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        color: managerAudioRow.st.state === "failed" ? "#c98b8b" : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 12
                                    }
                                }
                                Row {
                                    id: managerAudioActions
                                    anchors.right: parent.right
                                    anchors.rightMargin: 26
                                    anchors.bottom: managerAudioRow.stacked ? parent.bottom : undefined
                                    anchors.bottomMargin: 8
                                    anchors.verticalCenter: managerAudioRow.stacked ? undefined : parent.verticalCenter
                                    spacing: 18

                                    Text {
                                        id: replaceAction
                                        visible: managerAudioRow.canReplace
                                        text: qsTr("Choose another release")
                                        color: replaceInput.interactionActive ? theme.ink : theme.gold
                                        font.family: theme.ui; font.pixelSize: 12
                                        KeyboardAction {
                                            id: replaceInput
                                            objectName: "downloadsReplaceAudiobook_" + managerAudioRow.modelData
                                            anchors.fill: parent
                                            accessibleName: replaceAction.text
                                            onTriggered: root.replaceAudiobookRequested(managerAudioRow.modelData, managerAudioRow.st.attempt)
                                        }
                                    }

                                    Text {
                                        id: managerAudioAction
                                        text: managerAudioRow.st.state === "failed" ? qsTr("Dismiss") : qsTr("Cancel")
                                        color: managerAudioInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 12
                                        KeyboardAction {
                                            id: managerAudioInput
                                            anchors.fill: parent
                                            accessibleName: managerAudioAction.text
                                            showFocusFrame: false
                                            onTriggered: {
                                                if (managerAudioRow.st.state === "failed") {
                                                    root.audiobooksApi.dismissFailure(managerAudioRow.modelData);
                                                    root.abRefresh();
                                                    return;
                                                }
                                                // abActive is reassigned wholesale on every event (Object.assign
                                                // builds a fresh object each time), so Object.keys(root.abActive)
                                                // is a new array reference on every refresh and this Repeater's
                                                // delegates are torn down and rebuilt just like jobGroups' above.
                                                // Capture the recording key before the dialog opens.
                                                var abKey = managerAudioRow.modelData;
                                                root.confirmAction(
                                                    "Cancel audiobook download?",
                                                    "The partial files will be deleted.",
                                                    "Cancel download",
                                                    function() {
                                                        root.audiobooksApi.cancelDownload(abKey);
                                                    });
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: root.vnActive
                            delegate: Item {
                                id: managerVinylRow
                                required property var modelData
                                objectName: "downloadsVinylRow_" + modelData.id
                                width: groupsCol.width
                                height: 62

                                Rectangle {
                                    anchors.left: parent.left; anchors.right: parent.right
                                    anchors.top: parent.top
                                    height: 1; color: Qt.rgba(1, 1, 1, 0.06)
                                }
                                Column {
                                    anchors.left: parent.left; anchors.leftMargin: 52
                                    anchors.right: managerVinylActions.left; anchors.rightMargin: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width
                                        objectName: "downloadsVinylTitle_" + managerVinylRow.modelData.id
                                        textFormat: Text.PlainText
                                        text: managerVinylRow.modelData.artist
                                              ? managerVinylRow.modelData.title + " — " + managerVinylRow.modelData.artist
                                              : managerVinylRow.modelData.title || ""
                                        color: theme.ink
                                        font.family: theme.ui; font.pixelSize: 14; font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        objectName: "downloadsVinylStatus_" + managerVinylRow.modelData.id
                                        text: root.vinylJobText(managerVinylRow.modelData)
                                        textFormat: Text.PlainText
                                        color: managerVinylRow.modelData.state === "failed" ? "#c98b8b" : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                Row {
                                    id: managerVinylActions
                                    anchors.right: parent.right; anchors.rightMargin: 26
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 18
                                    Text {
                                        visible: managerVinylRow.modelData.canPause === true
                                                 || managerVinylRow.modelData.canResume === true
                                                 || managerVinylRow.modelData.canRetry === true
                                        text: managerVinylRow.modelData.canRetry === true ? qsTr("Retry")
                                            : managerVinylRow.modelData.canResume === true ? qsTr("Resume") : qsTr("Pause")
                                        color: vinylPauseInput.interactionActive ? "#ffd968" : theme.gold
                                        font.family: theme.ui; font.pixelSize: 12
                                        KeyboardAction {
                                            id: vinylPauseInput
                                            objectName: "downloadsVinylPause_" + managerVinylRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: parent.text
                                            showFocusFrame: false
                                            onTriggered: {
                                                const job = managerVinylRow.modelData;
                                                root.controlVinylJob(job, job.canRetry ? "retry" : job.canResume ? "resume" : "pause");
                                            }
                                        }
                                    }
                                    Text {
                                        text: managerVinylRow.modelData.state === "failed" ? qsTr("Dismiss") : qsTr("Cancel")
                                        color: vinylCancelInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 12
                                        KeyboardAction {
                                            id: vinylCancelInput
                                            objectName: "downloadsVinylCancel_" + managerVinylRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: managerVinylRow.modelData.state === "failed" ? qsTr("Dismiss") : qsTr("Cancel")
                                            showFocusFrame: false
                                            onTriggered: {
                                                const job = managerVinylRow.modelData;
                                                if (job.state === "failed") {
                                                    root.controlVinylJob(job, "dismiss");
                                                    return;
                                                }
                                                root.confirmAction(
                                                    job.kind === "music" ? qsTr("Cancel track download?") : qsTr("Cancel album download?"),
                                                    qsTr("The partial files will be deleted."),
                                                    qsTr("Cancel download"),
                                                    function() { root.controlVinylJob(job, "cancel"); });
                                            }
                                        }
                                    }
                                }
                                Rectangle { // per-row progress on the bottom edge
                                    anchors.left: parent.left; anchors.bottom: parent.bottom
                                    anchors.leftMargin: 52
                                    objectName: "downloadsVinylProgress_" + managerVinylRow.modelData.id
                                    width: (parent.width - 78) * (managerVinylRow.modelData.ratio || 0)
                                    height: 2; color: theme.gold
                                    visible: managerVinylRow.modelData.state === "downloading"
                                             && (managerVinylRow.modelData.total || 0) > 0
                                }
                            }
                        }
                    }
                }
            }

            // ============ BACKGROUND ACTIVITY ============
            // Unified rows for offline-analysis jobs (guided comic panel
            // detection, audiobook text sync). Publishes via the BackgroundActivity
            // context property; vanishes entirely when nothing is running. The
            // typeof guard keeps DownloadsPage load-harnesses happy without the
            // context property alive.
            BackgroundActivitySection {
                width: col.width
                topPadding: 40
                registry: (typeof BackgroundActivity !== "undefined") ? BackgroundActivity : null
            }

            // ============ AVAILABLE ON ANOTHER DEVICE ============
            // The account sync carries only a logical download intent. A local
            // path, URL, queue, or file bytes never cross the device boundary.
            Column {
                width: col.width
                visible: root.remoteItems.length > 0
                topPadding: 40
                spacing: 16

                SectionHeading {
                    title: "Available on another device"
                    metadata: root.remoteItems.length + (root.remoteItems.length === 1 ? " item" : " items")
                    metadataColor: theme.inkDimmer
                }
                Text {
                    width: parent.width
                    text: "The file itself is not stored on this device. Download it here when you want it."
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    width: col.width
                    implicitHeight: remoteRows.implicitHeight
                    radius: 18
                    color: Qt.rgba(0.04, 0.045, 0.065, 0.48)
                    border.width: 1; border.color: theme.edge
                    Column {
                        id: remoteRows
                        width: parent.width
                        Repeater {
                            model: root.remoteItems
                            delegate: Item {
                                required property var modelData
                                width: remoteRows.width
                                height: 66
                                Rectangle { anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                           height: 1; color: Qt.rgba(1, 1, 1, 0.06) }
                                Column {
                                    anchors.left: parent.left; anchors.leftMargin: 24
                                    anchors.right: remoteAction.left; anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text { width: parent.width; text: modelData.title || "Untitled"
                                           color: theme.ink; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Medium
                                           elide: Text.ElideRight }
                                    Text { width: parent.width; text: (modelData.subtitle || modelData.seriesTitle || "") + " · not downloaded here"
                                           color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                           elide: Text.ElideRight }
                                }
                                Text {
                                    id: remoteAction
                                    anchors.right: parent.right; anchors.rightMargin: 24; anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.canRedownload ? "Download here" : "Source needed"
                                    color: modelData.canRedownload && remoteMa.containsMouse ? "#ffd968" : theme.gold
                                    font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                                    MouseArea {
                                        id: remoteMa; anchors.fill: parent; hoverEnabled: true
                                        enabled: modelData.canRedownload
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.redownloadRequested(modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ============ WORLD SHELVES ============
            Repeater {
                model: root.worlds
                delegate: Column {
                    id: lane
                    required property var modelData
                    readonly property var laneList: root.laneSeries[lane.modelData.key] || []
                    readonly property bool ledgerHere: root.openLedgerWorld === lane.modelData.key
                                                       && root.openLedgerKey.length > 0
                    width: col.width
                    topPadding: 48
                    spacing: 16

                    SectionHeading {
                        title: lane.modelData.title
                        styledMetadata: true
                        metadata: {
                            var n = 0, bytes = 0;
                            for (var i = 0; i < lane.laneList.length; i++) {
                                n += lane.laneList[i].itemCount;
                                bytes += lane.laneList[i].bytes;
                            }
                            var s = "<b><font color='#f7f7f5'>" + n + "</font></b> " + lane.modelData.unit;
                            if (bytes) s += " · " + root.fmtBytes(bytes);
                            return s;
                        }
                    }

                    Rectangle {
                        width: lane.width
                        implicitHeight: shelfCol.implicitHeight + 52
                        radius: 18
                        color: Qt.rgba(0.04, 0.045, 0.065, 0.48)
                        border.width: 1; border.color: theme.edge

                        Column {
                            id: shelfCol
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 26
                            spacing: 0

                            // honest empty lane
                            Column {
                                visible: lane.laneList.length === 0
                                spacing: 12
                                Text {
                                    text: "Nothing from " + lane.modelData.title + " lives here yet."
                                    color: theme.inkDim
                                    font.family: theme.display; font.italic: true; font.pixelSize: 19
                                }
                                Text {
                                    text: "Open " + lane.modelData.title + " and pick something ›"
                                    color: goInput.interactionActive ? "#ffd968" : theme.gold
                                    font.family: theme.ui; font.pixelSize: 14
                                    KeyboardAction { id: goInput; anchors.fill: parent
                                        accessibleName: "Open " + lane.modelData.title
                                        showFocusFrame: false
                                        onTriggered: root.openWorldRequested(lane.modelData.key) }
                                }
                            }

                            // series rail
                            Flickable {
                                id: seriesRail
                                visible: lane.laneList.length > 0
                                width: shelfCol.width
                                height: 214
                                contentWidth: railRow.width
                                contentHeight: height
                                clip: true
                                flickableDirection: Flickable.HorizontalFlick
                                boundsBehavior: Flickable.StopAtBounds
                                property int currentIndex: 0
                                readonly property int itemCount: lane.laneList.length
                                activeFocusOnTab: visible && itemCount > 0
                                Accessible.role: Accessible.List
                                Accessible.name: lane.modelData.title + " downloaded series"
                                Keys.onPressed: (event) => seriesNav.handle(event)
                                function ensureIndexVisible(i) {
                                    var it = seriesRepeater.itemAt(i);
                                    if (!it) return;
                                    var left = it.x;
                                    var right = it.x + it.width;
                                    if (left < contentX) contentX = left;
                                    else if (right > contentX + width) contentX = Math.max(0, right - width);
                                }
                                Row {
                                    id: railRow
                                    spacing: 16
                                    Repeater {
                                        id: seriesRepeater
                                        model: lane.laneList
                                        delegate: Item {
                                            id: card
                                            required property int index
                                            // Visibility phase 2, Slice J1-Manga: world-namespaced per the
                                            // Lanista ledger's DFS-collision rule (a bare "downloadsCard"
                                            // stem could resolve into a hidden pre-warmed world's own copy
                                            // of this page) and keyed by the real seriesKey so a seeded
                                            // fixture's shelf card is addressable without walking the model.
                                            objectName: "downloadsShelfCard_" + lane.modelData.key + "_" + String(card.modelData.key)
                                            required property var modelData
                                            readonly property bool on: root.openLedgerWorld === lane.modelData.key
                                                                       && root.openLedgerKey === card.modelData.key
                                            width: 148; height: 214

                                            Rectangle {
                                                id: cover
                                                width: 148; height: 198
                                                radius: 12
                                                readonly property bool keyboardCurrent: seriesRail.activeFocus
                                                    && seriesRail.currentIndex === card.index
                                                border.width: card.on || keyboardCurrent ? 2 : 1
                                                border.color: card.on || keyboardCurrent
                                                    ? Qt.rgba(0.94, 0.77, 0.29, 0.72) : theme.edge
                                                gradient: Gradient {
                                                    GradientStop { position: 0; color: root.coverTone(card.modelData.title || "", false) }
                                                    GradientStop { position: 1; color: root.coverTone(card.modelData.title || "", true) }
                                                }
                                                Image {
                                                    anchors.fill: parent
                                                    visible: (card.modelData.art || "").length > 0
                                                    source: card.modelData.art || ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    opacity: status === Image.Ready ? 1 : 0
                                                }
                                                Rectangle { // readability foot
                                                    anchors.left: parent.left; anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    height: parent.height * 0.55
                                                    radius: 12
                                                    gradient: Gradient {
                                                        GradientStop { position: 0; color: "transparent" }
                                                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.78) }
                                                    }
                                                }
                                                Text {
                                                    anchors.left: parent.left; anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 12; anchors.rightMargin: 10; anchors.bottomMargin: 30
                                                    text: card.modelData.title || "Untitled"
                                                    color: theme.ink; font.family: theme.ui
                                                    font.pixelSize: 14; font.weight: Font.DemiBold
                                                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                                }
                                                Text {
                                                    anchors.left: parent.left; anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 12; anchors.rightMargin: 10; anchors.bottomMargin: 10
                                                    textFormat: Text.StyledText
                                                    text: card.modelData.unitText
                                                          || (card.modelData.itemCount
                                                              + (card.modelData.itemCount === 1
                                                                 ? " item" : " items"))
                                                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 11
                                                }
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    seriesRail.currentIndex = card.index;
                                                    seriesRail.forceActiveFocus(Qt.MouseFocusReason);
                                                    root.toggleLedger(lane.modelData.key, card.modelData.key);
                                                }
                                            }
                                        }
                                    }
                                }
                                KeyboardCollectionController {
                                    id: seriesNav
                                    view: seriesRail
                                    orientation: "horizontal"
                                    count: seriesRail.itemCount
                                    currentIndex: seriesRail.currentIndex
                                    positionIndexFn: function(i) { seriesRail.ensureIndexVisible(i) }
                                    onActivated: function(i) {
                                        var it = seriesRepeater.itemAt(i);
                                        if (it) root.toggleLedger(lane.modelData.key, it.modelData.key);
                                    }
                                }
                            }

                            // expanded item ledger
                            Column {
                                id: completedLedger
                                visible: lane.ledgerHere
                                width: shelfCol.width
                                topPadding: 18
                                spacing: 0

                                Rectangle { width: parent.width; height: 1; color: Qt.rgba(1, 1, 1, 0.10) }

                                // season folds (theatre episode ledgers only)
                                Repeater {
                                    model: lane.ledgerHere ? root.ledgerSeasonList : []
                                    delegate: Column {
                                        id: sgrp
                                        required property var modelData
                                        readonly property bool sOpen: root.openSeasons[sgrp.modelData.season] === true
                                        width: shelfCol.width

                                        Item {
                                            width: parent.width; height: 46
                                            KeyboardAction {
                                                id: seasonInput
                                                anchors.fill: parent
                                                accessibleName: (sgrp.sOpen ? "Collapse season " : "Expand season ") + sgrp.modelData.season
                                                focusRadius: 8
                                                onTriggered: root.toggleSeason(sgrp.modelData.season)
                                            }
                                            Text {
                                                id: sChev
                                                x: 4; anchors.verticalCenter: parent.verticalCenter
                                                text: "›"; color: theme.inkDimmer; font.pixelSize: 15
                                                rotation: sgrp.sOpen ? 90 : 0
                                                Behavior on rotation { NumberAnimation { duration: 120 } }
                                            }
                                            Text {
                                                anchors.left: sChev.right; anchors.leftMargin: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "SEASON " + sgrp.modelData.season
                                                color: theme.ink; font.family: theme.ui
                                                font.pixelSize: 13; font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                            }
                                            Text {
                                                anchors.right: parent.right; anchors.rightMargin: 4
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: {
                                                    var s = sgrp.modelData.items.length + " episode"
                                                            + (sgrp.modelData.items.length === 1 ? "" : "s");
                                                    var b = root.fmtBytes(sgrp.modelData.bytes);
                                                    if (b.length) s += " · " + b;
                                                    if (sgrp.modelData.arriving > 0)
                                                        s += " · " + sgrp.modelData.arriving + " still arriving above";
                                                    return s;
                                                }
                                                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                            }
                                            Rectangle {
                                                anchors.left: parent.left; anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                height: 1; color: Qt.rgba(1, 1, 1, 0.06)
                                            }
                                        }

                                        Repeater {
                                            model: sgrp.sOpen ? sgrp.modelData.items : []
                                            delegate: LedgerRow {
                                                required property var modelData
                                                rowData: modelData; indent: 26
                                            }
                                        }
                                    }
                                }

                                Repeater {
                                    model: (lane.ledgerHere && root.ledgerSeasonList.length === 0)
                                           ? root.ledgerItems : []
                                    onItemAdded: (index, row) => {
                                        const key = root.pendingBookLedgerReveal;
                                        if (index !== 0 || !key || lane.modelData.key !== "biblio")
                                            return;
                                        Qt.callLater(function() {
                                            if (!row || !root.narrowPortrait || root.pendingBookLedgerReveal !== key
                                                    || root.openLedgerWorld !== "biblio" || root.openLedgerKey !== key)
                                                return;
                                            root.pendingBookLedgerReveal = "";
                                            completedLedger.forceLayout();
                                            shelfCol.forceLayout();
                                            lane.forceLayout();
                                            col.forceLayout();
                                            root.revealBookLedgerRow(row);
                                        });
                                    }
                                    delegate: LedgerRow {
                                        required property var modelData
                                        rowData: modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // ============ AUDIOBOOKS SHELF (A2 lane — its own engine, not LocalDownloads) ============
            Column {
                id: abLane
                width: col.width
                visible: root.abDone.length > 0 || Object.keys(root.abActive).length === 0
                topPadding: 48
                spacing: 16
                readonly property var abKeys: Object.keys(root.abActive)

                SectionHeading {
                    title: "Audiobooks"
                    styledMetadata: true
                    metadata: {
                        var bytes = 0;
                        for (var i = 0; i < root.abDone.length; i++) bytes += (root.abDone[i].bytes || 0);
                        var s = "<b><font color='#f7f7f5'>" + root.abDone.length + "</font></b> audiobooks";
                        if (bytes) s += " · " + root.fmtBytes(bytes);
                        return s;
                    }
                }

                Rectangle {
                    width: parent.width
                    implicitHeight: abShelfCol.implicitHeight + 52
                    radius: 18
                    color: Qt.rgba(0.04, 0.045, 0.065, 0.48)
                    border.width: 1; border.color: theme.edge

                    Column {
                        id: abShelfCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 26
                        spacing: 0

                        // honest empty shelf
                        Column {
                            visible: abLane.abKeys.length === 0 && root.abDone.length === 0
                            spacing: 12
                            Text {
                                text: "No audiobooks live here yet."
                                color: theme.inkDim
                                font.family: theme.display; font.italic: true; font.pixelSize: 19
                            }
                            Text {
                                text: "Open a book in Biblio and pick a release ›"
                                color: emptyAudioInput.interactionActive ? "#ffd968" : theme.inkDimmer
                                font.family: theme.ui; font.pixelSize: 14
                                KeyboardAction {
                                    id: emptyAudioInput
                                    anchors.fill: parent
                                    accessibleName: "Open Biblio audiobooks"
                                    showFocusFrame: false
                                    onTriggered: root.openWorldRequested("audiobook")
                                }
                            }
                        }

                        // completed sets
                        Repeater {
                            model: root.abDone
                            delegate: Item {
                                id: abDoneRow
                                required property var modelData
                                width: abShelfCol.width; height: 54
                                Text {
                                    id: abMark
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: abCover.visible ? abCover.width : 22
                                    text: abCover.visible ? "" : abDoneRow.modelData.missing ? "✕" : "✓"
                                    color: abDoneRow.modelData.missing ? theme.inkDimmer : theme.inkDim
                                    font.family: theme.ui; font.pixelSize: 13
                                }
                                Image {
                                    id: abCover
                                    objectName: "downloadsAudiobookCover_" + abDoneRow.modelData.id
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: 36; height: 48
                                    source: abDoneRow.modelData.coverUrl || ""
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                    visible: !abDoneRow.modelData.missing && status === Image.Ready
                                }
                                Column {
                                    anchors.left: abMark.right; anchors.leftMargin: 14
                                    anchors.right: abDoneActions.left; anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width
                                        text: abDoneRow.modelData.title || root.abTitleOf(abDoneRow.modelData.id)
                                        color: abDoneRow.modelData.missing ? theme.inkDim : theme.ink
                                        font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        text: {
                                            if (abDoneRow.modelData.missing)
                                                return root.audioFilesStatus(abDoneRow.modelData, abDoneRow.modelData.fileCount);
                                            var parts = [];
                                            if (abDoneRow.modelData.author) parts.push(abDoneRow.modelData.author);
                                            var b = root.fmtBytes(abDoneRow.modelData.bytes || 0);
                                            if (b) parts.push(b);
                                            var w = root.fmtWhen(abDoneRow.modelData.addedAt || 0);
                                            if (w) parts.push(w);
                                            return parts.join(" · ");
                                        }
                                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                Row {
                                    id: abDoneActions
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 20
                                    Text {
                                        visible: !abDoneRow.modelData.missing && !!abDoneRow.modelData.recordingKey
                                        text: qsTr("Listen")
                                        color: abListenInput.interactionActive ? "#ffd968" : theme.gold
                                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                                        KeyboardAction {
                                            id: abListenInput
                                            objectName: "downloadsListenAction_" + abDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: qsTr("Listen")
                                            showFocusFrame: false
                                            onTriggered: root.listenAudiobookRequested(abDoneRow.modelData)
                                        }
                                    }
                                    Text {
                                        visible: !abDoneRow.modelData.missing
                                                 && String(abDoneRow.modelData.bookPath || "").length > 0
                                        text: "Open book"
                                        color: abOpenInput.interactionActive ? "#ffd968" : theme.gold
                                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                                        KeyboardAction {
                                            id: abOpenInput
                                            objectName: "downloadsOpenAudiobookBookAction_" + abDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: "Open book"
                                            showFocusFrame: false
                                            onTriggered: root.openAudiobookRequested(abDoneRow.modelData)
                                        }
                                    }
                                    Text {
                                        visible: !!abDoneRow.modelData.missing
                                        text: qsTr("Refresh files")
                                        color: abRefreshInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: abRefreshInput
                                            anchors.fill: parent
                                            accessibleName: qsTr("Refresh audiobook files")
                                            showFocusFrame: false
                                            onTriggered: root.abRefresh()
                                        }
                                    }
                                    Text {
                                        visible: abDoneRow.modelData.availability === "missing"
                                                 && !!root.audiobooksApi && !!root.audiobooksApi.dismissMissingAudiobook
                                        text: qsTr("Dismiss entry")
                                        color: abDismissInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: abDismissInput
                                            anchors.fill: parent
                                            accessibleName: qsTr("Dismiss missing audiobook entry")
                                            showFocusFrame: false
                                            onTriggered: {
                                                const item = abDoneRow.modelData;
                                                root.confirmAction(
                                                    qsTr("Dismiss missing audiobook?"),
                                                    qsTr("This removes the download entry. The files are kept."),
                                                    qsTr("Dismiss entry"),
                                                    function() {
                                                        const result = root.audiobooksApi.dismissMissingAudiobook(
                                                            item.id, item.dir, item.addedAt);
                                                        root.finishMutation(result, qsTr("The audiobook entry could not be dismissed."));
                                                        root.abRefresh();
                                                    });
                                            }
                                        }
                                    }
                                    Text {
                                        visible: !abDoneRow.modelData.missing
                                        text: "Delete local copy"
                                        color: abDeleteInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: abDeleteInput
                                            anchors.fill: parent
                                            accessibleName: "Delete local audiobook copy"
                                            showFocusFrame: false
                                            onTriggered: {
                                                const item = abDoneRow.modelData;
                                                root.confirmAction(
                                                    "Delete local audiobook?",
                                                    "The downloaded audiobook files will be deleted.",
                                                    "Delete local copy",
                                                    function() {
                                                        const result = root.audiobooksApi.deleteAudiobook(
                                                            item.id, item.dir, item.addedAt);
                                                        root.finishMutation(result, "The audiobook could not be deleted.");
                                                        root.abRefresh();
                                                    });
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ============ VINYL SHELF (VinylAlbumTorrents - shared torrent engine, own ledger) ============
            Column {
                id: vnLane
                objectName: "downloadsVinylLane"
                width: col.width
                topPadding: 48
                spacing: 16

                SectionHeading {
                    title: "Vinyl"
                    styledMetadata: true
                    metadataObjectName: "downloadsVinylCount"
                    metadata: {
                        var bytes = 0;
                        for (var i = 0; i < root.vnDone.length; i++) bytes += (root.vnDone[i].bytes || 0);
                        var s = "<b><font color='#f7f7f5'>" + root.vnDone.length + "</font></b> " + qsTr("downloads");
                        if (bytes) s += " · " + root.fmtBytes(bytes);
                        return s;
                    }
                }

                Rectangle {
                    width: parent.width
                    implicitHeight: vnShelfCol.implicitHeight + 52
                    radius: 18
                    color: Qt.rgba(0.04, 0.045, 0.065, 0.48)
                    border.width: 1; border.color: theme.edge

                    Column {
                        id: vnShelfCol
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 26
                        spacing: 0

                        // honest empty lane
                        Column {
                            objectName: "downloadsVinylEmpty"
                            visible: root.vnDone.length === 0 && root.vnActive.length === 0
                            spacing: 12
                            Text {
                                text: "Nothing from Vinyl lives here yet."
                                color: theme.inkDim
                                font.family: theme.display; font.italic: true; font.pixelSize: 19
                            }
                            Text {
                                text: "Open Vinyl and pick something ›"
                                color: emptyVinylInput.interactionActive ? "#ffd968" : theme.gold
                                font.family: theme.ui; font.pixelSize: 14
                                KeyboardAction {
                                    id: emptyVinylInput
                                    objectName: "downloadsVinylOpenEmpty"
                                    anchors.fill: parent
                                    accessibleName: "Open Vinyl"
                                    showFocusFrame: false
                                    onTriggered: root.openWorldRequested("vinyl")
                                }
                            }
                        }

                        // albums still arriving (also listed under Now arriving)
                        Text {
                            visible: root.vnActive.length > 0 && root.vnDone.length === 0
                            width: parent.width
                            text: qsTr("See Now arriving above.")
                            color: theme.inkDim
                            font.family: theme.ui; font.pixelSize: 13
                            bottomPadding: 4
                        }

                        // finished albums
                        Repeater {
                            model: root.vnDone
                            delegate: Item {
                                id: vnDoneRow
                                required property var modelData
                                objectName: "downloadsVinylDone_" + modelData.id
                                width: vnShelfCol.width; height: 54
                                Text {
                                    id: vnMark
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    width: 22
                                    text: vnDoneRow.modelData.missing ? "✕" : "✓"
                                    color: vnDoneRow.modelData.missing ? theme.inkDimmer : theme.inkDim
                                    font.family: theme.ui; font.pixelSize: 13
                                }
                                Column {
                                    anchors.left: vnMark.right; anchors.leftMargin: 14
                                    anchors.right: vnDoneActions.left; anchors.rightMargin: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3
                                    Text {
                                        width: parent.width
                                        textFormat: Text.PlainText
                                        text: vnDoneRow.modelData.title
                                        color: vnDoneRow.modelData.missing ? theme.inkDim : theme.ink
                                        font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Medium
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width
                                        textFormat: Text.PlainText
                                        text: {
                                            if (vnDoneRow.modelData.missing)
                                                return root.audioFilesStatus(vnDoneRow.modelData, vnDoneRow.modelData.trackCount || 1);
                                            var parts = [];
                                            if (vnDoneRow.modelData.artist) parts.push(vnDoneRow.modelData.artist);
                                            if (vnDoneRow.modelData.trackCount)
                                                parts.push(vnDoneRow.modelData.trackCount + (vnDoneRow.modelData.trackCount === 1 ? " track" : " tracks"));
                                            var b = root.fmtBytes(vnDoneRow.modelData.bytes || 0);
                                            if (b) parts.push(b);
                                            var w = root.fmtWhen(vnDoneRow.modelData.addedAt || 0);
                                            if (w) parts.push(w);
                                            return parts.join(" · ");
                                        }
                                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                        elide: Text.ElideRight
                                    }
                                }
                                Row {
                                    id: vnDoneActions
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 20
                                    Text {
                                        // A finished album whose Library import has not gone through stays Downloaded;
                                        // Retry files it again (Vinyl also retries on its own whenever it opens).
                                        visible: vnDoneRow.modelData.canRetry === true
                                        text: qsTr("Retry import")
                                        color: vnRetryInput.interactionActive ? "#ffd968" : theme.gold
                                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                                        KeyboardAction {
                                            id: vnRetryInput
                                            objectName: "downloadsVinylRetry_" + vnDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: qsTr("Retry album import")
                                            showFocusFrame: false
                                            onTriggered: root.vinylApi.retryImport(vnDoneRow.modelData.id, vnDoneRow.modelData.profileScope)
                                        }
                                    }
                                    Text {
                                        visible: !vnDoneRow.modelData.missing
                                        text: qsTr("Open in Vinyl")
                                        color: vnOpenInput.interactionActive ? "#ffd968" : theme.gold
                                        font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                                        KeyboardAction {
                                            id: vnOpenInput
                                            objectName: "downloadsVinylOpen_" + vnDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: qsTr("Open in Vinyl")
                                            showFocusFrame: false
                                            onTriggered: {
                                                const item = vnDoneRow.modelData;
                                                if (item.kind === "music") root.openVinylTrackRequested(item);
                                                else root.openVinylAlbumRequested(item);
                                            }
                                        }
                                    }
                                    Text {
                                        visible: vnDoneRow.modelData.kind !== "music" && vnDoneRow.modelData.missing
                                        text: qsTr("Refresh files")
                                        color: vnRefreshInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: vnRefreshInput
                                            anchors.fill: parent
                                            accessibleName: qsTr("Refresh album files")
                                            showFocusFrame: false
                                            onTriggered: root.vnRefresh()
                                        }
                                    }
                                    Text {
                                        visible: vnDoneRow.modelData.availability === "missing"
                                                 && !!root.vinylApi && !!root.vinylApi.dismissMissingAlbum
                                        text: qsTr("Dismiss entry")
                                        color: vnDismissInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: vnDismissInput
                                            objectName: "downloadsVinylDismiss_" + vnDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: qsTr("Dismiss missing album entry")
                                            showFocusFrame: false
                                            onTriggered: {
                                                const item = vnDoneRow.modelData;
                                                root.confirmAction(
                                                    qsTr("Dismiss missing album?"),
                                                    qsTr("This removes the download entry. The files are kept."),
                                                    qsTr("Dismiss entry"),
                                                    function() {
                                                        const result = root.vinylApi.dismissMissingAlbum(
                                                            item.id, item.profileScope, item.path, item.addedAt);
                                                        root.finishMutation(result, qsTr("The album entry could not be dismissed."));
                                                        root.vnRefresh();
                                                    });
                                            }
                                        }
                                    }
                                    Text {
                                        visible: vnDoneRow.modelData.kind === "music" || !vnDoneRow.modelData.missing
                                        text: "Delete local copy"
                                        color: vnDeleteInput.interactionActive ? theme.ink : theme.inkDimmer
                                        font.family: theme.ui; font.pixelSize: 13
                                        KeyboardAction {
                                            id: vnDeleteInput
                                            objectName: "downloadsVinylDelete_" + vnDoneRow.modelData.id
                                            anchors.fill: parent
                                            accessibleName: vnDoneRow.modelData.kind === "music"
                                                ? qsTr("Delete local track copy") : qsTr("Delete local album copy")
                                            showFocusFrame: false
                                            onTriggered: {
                                                const item = vnDoneRow.modelData;
                                                const scope = root.musicProfileScope;
                                                const track = item.kind === "music";
                                                root.confirmAction(
                                                    track ? qsTr("Delete local track?") : qsTr("Delete local album?"),
                                                    track ? qsTr("The downloaded track file will be deleted.")
                                                          : qsTr("The downloaded album files will be deleted."),
                                                    qsTr("Delete local copy"),
                                                    function() {
                                                        const result = track ? root.vinylMusicApi.removeMusic(item.id, scope)
                                                                             : root.vinylApi.deleteAlbum(
                                                                                   item.id, item.profileScope, item.path, item.addedAt);
                                                        root.finishMutation(result, qsTr("The local copy could not be deleted."));
                                                    });
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item { width: 1; height: 40 }
        }
    }

    ScrollGlide { id: pageGlide; flick: page }
    KeyboardScrollController { id: pageKeys; flick: page; glide: pageGlide }
    Shortcut {
        sequences: ["Ctrl+F"]
        enabled: root.visible && !root.confirmationOpen
        onActivated: root.searchClicked()
    }

    Rectangle {
        anchors.fill: parent
        visible: root.confirmationOpen
        z: 100
        color: Qt.rgba(0, 0, 0, 0.72)
        Keys.onEscapePressed: root.closeConfirmation()
        MouseArea { anchors.fill: parent }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(480, root.width - 48)
            height: confirmContent.implicitHeight + 48
            radius: 16
            color: "#171820"
            border.width: 1
            border.color: theme.edge

            Column {
                id: confirmContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 24
                spacing: 14

                Text {
                    width: parent.width
                    text: root.confirmationTitle
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: 22
                    wrapMode: Text.Wrap
                }
                Text {
                    width: parent.width
                    text: root.locationConfirmation && root.locationApi
                        ? root.locationPreviewText(root.locationApi.preview) : root.confirmationBody
                    textFormat: Text.PlainText
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                Row {
                    anchors.right: parent.right
                    spacing: 10
                    Rectangle {
                        width: cancelConfirmText.implicitWidth + 28
                        height: 34
                        radius: 17
                        color: cancelConfirmInput.interactionActive ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                        Text {
                            id: cancelConfirmText
                            anchors.centerIn: parent
                            text: root.locationConfirmation ? qsTr("Cancel") : qsTr("Go back")
                            color: theme.ink
                            font.family: theme.ui
                            font.pixelSize: 13
                        }
                        KeyboardAction {
                            id: cancelConfirmInput
                            anchors.fill: parent
                            accessibleName: cancelConfirmText.text
                            focusRadius: 17
                            KeyNavigation.tab: confirmActionInput
                            KeyNavigation.backtab: confirmActionInput
                            onTriggered: root.closeConfirmation()
                        }
                    }
                    Rectangle {
                        width: confirmActionText.implicitWidth + 28
                        height: 34
                        radius: 17
                        enabled: !root.locationConfirmation || (root.locationApi && !root.locationApi.preview.error)
                        opacity: enabled ? 1 : 0.45
                        color: confirmActionInput.interactionActive ? "#ffd968" : theme.gold
                        Text {
                            id: confirmActionText
                            anchors.centerIn: parent
                            text: root.confirmationLabel
                            color: "#111217"
                            font.family: theme.ui
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        KeyboardAction {
                            id: confirmActionInput
                            anchors.fill: parent
                            accessibleName: root.confirmationLabel
                            focusRadius: 17
                            KeyNavigation.tab: cancelConfirmInput
                            KeyNavigation.backtab: cancelConfirmInput
                            onTriggered: root.runConfirmedAction()
                        }
                    }
                }
            }
        }
    }

    // ---- fixed back / system controls (mirrors GenrePage) ----
    Item {
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        height: 52; z: 30
        Rectangle {
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 22
            width: 42; height: 34; radius: 17
            color: backInput.interactionActive ? Qt.rgba(1,1,1,0.18) : Qt.rgba(0,0,0,0.40)
            Text { anchors.centerIn: parent; text: "‹"; color: theme.ink; font.pixelSize: 22 }
            KeyboardAction {
                id: backInput
                anchors.fill: parent
                accessibleName: "Back"
                focusRadius: 17
                onTriggered: if (!root.requestEscape()) root.backRequested()
            }
        }
        Text {
            anchors.left: parent.left; anchors.leftMargin: 78; anchors.verticalCenter: parent.verticalCenter
            text: root.managing ? qsTr("Back") : qsTr("Storage")
            font.family: theme.ui; font.pixelSize: 14; color: theme.ink
            KeyboardAction {
                anchors.fill: parent; anchors.margins: -10
                accessibleName: parent.text
                onTriggered: root.managing = !root.managing
            }
        }
        Text {
            visible: root.width > 600
            anchors.centerIn: parent
            text: root.managing ? qsTr("Storage & recovery") : mediaView.wall ? qsTr("Downloaded") : qsTr("Downloads")
            font.family: theme.display; font.pixelSize: 28; color: theme.ink
        }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.rightMargin: 26
            spacing: 20
            Image { source: "../assets/icons/search.svg"; width: 17; height: 17; opacity: 0.7
                    KeyboardAction { anchors.fill: parent; accessibleName: "Search"; focusRadius: 5
                        onTriggered: root.searchClicked() } }
            Image { visible: root.desktopWindowControls; source: "../assets/icons/minimize.svg"; width: 17; height: 17; opacity: 0.7
                    KeyboardAction { anchors.fill: parent; accessibleName: "Minimize"; focusRadius: 5
                        onTriggered: root.minimizeRequested() } }
            Image { visible: root.desktopWindowControls; source: (typeof WindowMode !== "undefined" && WindowMode.shellWindowed) ? "../assets/icons/fullscreen.svg" : "../assets/icons/fullscreen-exit.svg"; width: 17; height: 17; opacity: 0.7
                    KeyboardAction { anchors.fill: parent; accessibleName: "Toggle fullscreen"; focusRadius: 5
                        onTriggered: root.fullscreenRequested() } }
            Image { visible: root.desktopWindowControls; source: "../assets/icons/power.svg"; width: 17; height: 17; opacity: 0.7
                    KeyboardAction { anchors.fill: parent; accessibleName: "Close Colosseum"; focusRadius: 5
                        onTriggered: root.closeRequested() } }
        }
    }

    component SectionHeading: Item {
        id: heading
        property alias title: titleText.text
        property alias metadata: metadataText.text
        property alias metadataObjectName: metadataText.objectName
        property color metadataColor: theme.inkDim
        property bool styledMetadata: false
        readonly property bool sameLine: !root.narrowPortrait
            || titleText.implicitWidth + 14 + metadataText.implicitWidth <= width

        width: parent.width
        implicitHeight: Math.max(titleText.height, metadataText.y + metadataText.height)

        Text {
            id: titleText
            width: root.narrowPortrait ? Math.min(implicitWidth, heading.width) : implicitWidth
            wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
            color: theme.ink
            font.family: theme.display
            font.pixelSize: 28
            font.letterSpacing: -0.2
        }

        Text {
            id: metadataText
            x: heading.sameLine ? titleText.width + 14 : 0
            y: heading.sameLine ? titleText.baselineOffset - baselineOffset : titleText.height + 4
            width: root.narrowPortrait ? Math.min(implicitWidth, Math.max(0, heading.width - x)) : implicitWidth
            wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
            textFormat: heading.styledMetadata ? Text.StyledText : Text.PlainText
            color: heading.metadataColor
            font.family: theme.ui
            font.pixelSize: 13
        }
    }

    component LedgerRow: Item {
        id: row
        property var rowData: null
        property int indent: 0
        width: parent ? parent.width : 0
        height: root.narrowPortrait ? Math.max(58, ledgerLabels.height + actRow.height + 26) : 58

        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 1; color: Qt.rgba(1, 1, 1, 0.06)
        }
        Text {
            id: markT
            x: row.indent
            anchors.top: root.narrowPortrait ? ledgerLabels.top : undefined
            anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
            width: 22
            text: row.rowData.missing ? "✕" : "✓"
            color: row.rowData.missing ? theme.inkDimmer : theme.inkDim
            font.family: theme.ui; font.pixelSize: 13
        }
        Column {
            id: ledgerLabels
            anchors.left: markT.right; anchors.leftMargin: 14
            anchors.right: root.narrowPortrait ? parent.right : actRow.left
            anchors.rightMargin: root.narrowPortrait ? 0 : 16
            anchors.top: root.narrowPortrait ? parent.top : undefined
            anchors.topMargin: 8
            anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
            spacing: 3
            Text {
                width: parent.width
                text: row.rowData.title || "Untitled"
                color: row.rowData.missing ? theme.inkDim : theme.ink
                font.family: theme.ui; font.pixelSize: 15; font.weight: Font.Medium
                wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                elide: root.narrowPortrait ? Text.ElideNone : Text.ElideRight
            }
            Text {
                width: parent.width
                text: {
                    if (row.rowData.localState === "offline") return qsTr("Download drive unavailable");
                    if (row.rowData.localState === "partial") return qsTr("Download incomplete");
                    if (row.rowData.missing) return qsTr("Local file unavailable");
                    var parts = [];
                    if (row.rowData.subtitle) parts.push(row.rowData.subtitle);
                    var b = root.fmtBytes(row.rowData.bytes || 0);
                    if (b) parts.push(b);
                    var w = root.fmtWhen(row.rowData.addedAt || 0);
                    if (w) parts.push(w);
                    return parts.join(" · ");
                }
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                elide: root.narrowPortrait ? Text.ElideNone : Text.ElideRight
            }
        }
        Row {
            id: actRow
            anchors.right: parent.right
            anchors.top: root.narrowPortrait ? ledgerLabels.bottom : undefined
            anchors.topMargin: 10
            anchors.verticalCenter: root.narrowPortrait ? undefined : parent.verticalCenter
            spacing: 22
            Text {
                // Visibility phase 2, Slice J1-Manga: the ledger row's own open action had no
                // stable name (the plan's "open control"). Keyed by the row's real id so a
                // seeded fixture's row is addressable directly, matching the discoverCard_<id>
                // per-item naming convention already established for materialized delegates.
                objectName: "downloadsReadAction_" + String(row.rowData.id)
                visible: !row.rowData.missing
                text: row.rowData.world === "theatre" ? "Play" : "Read"
                color: openInput.interactionActive ? "#ffd968" : theme.gold
                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                KeyboardAction { id: openInput; anchors.fill: parent
                    accessibleName: parent.text; showFocusFrame: root.tvMode
                    onTriggered: root.openRequested(row.rowData) }
            }
            Text {
                readonly property bool chooseVolumeSource: row.rowData.world === "tankoban"
                    && row.rowData.itemKind === "volume"
                readonly property bool canRetry: row.rowData.canRedownload === true
                visible: row.rowData.missing
                text: chooseVolumeSource ? qsTr("Choose a source")
                    : canRetry ? qsTr("Download again") : qsTr("Source needed")
                color: redownloadInput.interactionActive ? "#ffd968" : theme.gold
                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                KeyboardAction {
                    id: redownloadInput
                    anchors.fill: parent
                    enabled: parent.chooseVolumeSource || parent.canRetry
                    accessibleName: parent.text
                    showFocusFrame: false
                    onTriggered: {
                        if (parent.chooseVolumeSource) root.openRequested(row.rowData)
                        else root.redownloadRequested(row.rowData)
                    }
                }
            }
            Text {
                text: row.rowData.missing ? "Dismiss missing entry" : "Delete local copy"
                color: removeInput.interactionActive ? theme.ink : theme.inkDimmer
                font.family: theme.ui; font.pixelSize: 13
                KeyboardAction { id: removeInput; anchors.fill: parent
                    accessibleName: parent.text; showFocusFrame: false
                    onTriggered: {
                        const world = row.rowData.world;
                        const id = row.rowData.id;
                        const itemKind = row.rowData.itemKind;
                        const missing = row.rowData.missing;
                        const path = row.rowData.dismissPath || row.rowData.path || "";
                        const addedAt = row.rowData.addedAt || 0;
                        root.confirmAction(
                            missing ? "Dismiss missing entry?" : "Delete local copy?",
                            missing ? "This removes the stale Downloads entry."
                                    : "The downloaded file will be deleted from this device.",
                            missing ? "Dismiss entry" : "Delete local copy",
                            function() {
                                if (missing) {
                                    const result = root.downloadsApi.dismissMissing(world, itemKind, id, path, addedAt);
                                    if (!root.finishMutation(result, "The missing entry could not be dismissed."))
                                        root.refresh();
                                } else {
                                    const result = root.downloadsApi.remove(world, id);
                                    root.finishMutation(result, "The local copy could not be deleted.");
                                }
                            });
                    }
                }
            }
        }
    }
}
