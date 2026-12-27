// Copyright (C) 2019 The Qt Company Ltd.
// SPDX-License-Identifier: BSD-3-Clause
// Qt WebEngine download APIs follow Qt Quick Nano Browser; see NanoBrowser-LICENSE.txt.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".."
import "../account" as Account
import "FeriaDownloadKind.js" as DownloadKind

Item {
    id: root
    // Headless inspection of the existing Downloads panel, without changing its behaviour.
    objectName: privateBrowsing ? "feriaPrivateDownloads" : "feriaRegularDownloads"
    // One instance per shared profile, owned by the session deck, never by a tab.
    required property var profile
    property var accountStore: null
    property var policy: null
    property bool choosingDestination: false
    property var downloadPaths: activePaths
    function activePaths() {
        return items.filter(entry => !entry.finished).map(entry => entry.path)
    }
    property bool privateBrowsing: false
    // Native lifecycle owner, supplied by the session deck. Each download of a
    // registered profile holds a work ticket against that profile, so the
    // profile is not destroyed under it and a late completion cannot record
    // into another account. Component doubles stay unmanaged (-1).
    property var runtime: null
    property bool active: profile !== null
    property bool foreground: true
    property bool panelOpen: false
    // Only the panel moves. Requests, work tickets and receipts keep their
    // profile owner when the window changes or the source tab closes.
    property var windowHost: null
    readonly property bool presentable: windowHost
        ? windowHost.visible && windowHost.privateMode === privateBrowsing && windowHost.live()
        : foreground
    onPresentableChanged: if (!presentable) panelOpen = false
    property bool offlineAvailable: false
    signal offlineRequested(url file)
    property bool expanded: false
    property string category: "All"
    property int serial: 0
    property string query: ""
    property bool unfinishedOnly: false
    property string panelStatus: ""
    property var items: []
    readonly property var history: !privateBrowsing && accountStore ? accountStore.browserDownloadHistory || [] : []
    signal message(string text)
    Theme { id: theme }

    readonly property var matchingRows: {
        if (!panelOpen) return []
        const words = query.trim().toLowerCase().split(/\s+/)
        const savedIds = new Set(history.map(row => row.id))
        const liveIds = new Set()
        const rows = []
        function matches(name, source) {
            const text = [name, root.hostName(source)].join(" ").toLowerCase()
            return words.every(word => text.includes(word))
        }
        for (let i = items.length - 1; i >= 0; --i) {
            const entry = items[i]
            if (!entry) continue
            liveIds.add(entry.receiptId)
            if (entry.persisted && !savedIds.has(entry.receiptId)) continue
            if (unfinishedOnly && entry.finished && !entry.metadataPending) continue
            if (matches(entry.name, entry.sourceUrl))
                rows.push({live: entry, name: entry.name, source: entry.sourceUrl, path: entry.path,
                           category: DownloadKind.category(entry.name, entry.mediaType),
                           receiptId: entry.persisted ? entry.receiptId : ""})
        }
        if (!unfinishedOnly) {
            for (const row of history) {
                if (liveIds.has(row.id) || !matches(row.fileName, row.url)) continue
                rows.push({live: null, name: row.fileName || qsTr("Downloaded file"), source: row.url || "",
                           category: DownloadKind.category(row.fileName, row.mimeType),
                           receiptId: row.id, path: row.path || "", bytes: Number(row.receivedBytes || 0), at: row.at})
            }
        }
        return rows
    }
    readonly property var visibleRows: category === "All" ? matchingRows
        : matchingRows.filter(row => row.category === category)
    readonly property var transfers: visibleRows.filter(row => row.live?.inProgress).map(row => row.live)
    readonly property int pausedCount: transfers.filter(entry => entry.paused).length
    function pauseMatching(pause) {
        if (!panelOpen || !presentable || !active) return
        // Only act on the results of this search. A resumable interruption
        // needs an individual decision after the user reads its reason.
        for (const entry of transfers.slice()) {
            if (entry.inProgress && entry.paused !== pause && items.includes(entry)
                    && entry.workLive() && entry.owningProfile === profile
                    && entry.metadataStore === accountStore
                    && (!accountStore || entry.generation === accountStore.browserGeneration))
                entry.togglePause()
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.panelOpen && root.presentable && root.transfers.length > root.pausedCount
        onTriggered: {
            const now = Date.now()
            for (const entry of root.transfers)
                if (!entry.paused) entry.sample(now)
        }
    }
    readonly property var counts: {
        const totals = { All: matchingRows.length }
        for (const row of matchingRows) totals[row.category] = (totals[row.category] || 0) + 1
        return totals
    }
    function hostName(url) {
        const match = /^https?:\/\/([^/?#]+)/i.exec(String(url || ""))
        return match ? match[1].replace(/^.*@/, "") : ""
    }
    function sizeText(value) {
        if (value < 0) return ""
        const units = ["B", "KB", "MB", "GB", "TB"]
        let amount = Number(value || 0), unit = 0
        while (amount >= 1000 && unit < units.length - 1) { amount /= 1000; ++unit }
        return amount.toFixed(unit ? 1 : 0) + " " + units[unit]
    }
    function timeLeft(seconds) {
        if (!isFinite(seconds) || seconds <= 0) return ""
        const s = Math.ceil(seconds)
        if (s < 60) return qsTr("~%1 s left").arg(s)
        if (s < 3600) return qsTr("~%1 min left").arg(Math.round(s / 60))
        if (s < 86400) return qsTr("~%1 h left").arg((s / 3600).toFixed(1))
        return qsTr("~%1 d left").arg(Math.round(s / 86400))
    }
    function openPanel(host) {
        if (host ? (!host.live() || host.privateMode !== privateBrowsing || host.dialogWindow) : !foreground) return
        if (panelOpen && windowHost !== (host || null)) panelOpen = false
        windowHost = host || null
        expanded = true
        panelOpen = true
        Qt.callLater(function() { if (root && root.panelOpen && root.presentable) search.forceActiveFocus() })
    }
    function forgetFinished(entry) {
        if (!entry || !entry.finished || entry.metadataPending || !items.includes(entry)) return
        items = items.filter(item => item !== entry)
        entry.releaseAuthorization()
        entry.releaseWork()
        entry.request = null
        entry.destroy()
    }
    function forget(row) {
        if (!panelOpen || !row || (row.live && (!row.live.finished || row.live.metadataPending))) return
        if (row.receiptId && !privateBrowsing
            && !accountStore.removeBrowserDownload(accountStore.browserGeneration, row.receiptId)) {
            panelStatus = qsTr("Could not remove this entry.")
            return
        }
        if (row.live) forgetFinished(row.live)
        panelStatus = qsTr("Removed from Downloads. The file stays on disk.")
    }
    function clearFinished() {
        if (!panelOpen || !active) return
        if (!privateBrowsing && history.length
            && !accountStore.clearBrowsingData(accountStore.browserGeneration, 0, false, true, false)) {
            panelStatus = qsTr("Could not clear download history.")
            return
        }
        for (const entry of items.slice()) forgetFinished(entry)
        panelStatus = qsTr("Cleared finished entries. Files stay on disk.")
    }
    function reconcileHistory() {
        if (privateBrowsing || !active) return
        const ids = new Set(history.map(row => row.id))
        for (const entry of items.slice()) {
            if (entry && entry.persisted && !ids.has(entry.receiptId)) forgetFinished(entry)
        }
    }
    onHistoryChanged: if (items.length) Qt.callLater(reconcileHistory)
    function cancelActive() { retire() }
    function fileUrl(path) {
        var normalized = String(path || "").replace(/\\/g, "/")
        var encoded = normalized.split("/").map(function(part) { return encodeURIComponent(part) }).join("/")
        encoded = encoded.replace(/^([a-z])%3A\//i, "$1:/")
        return normalized.indexOf("//") === 0 ? "file:" + encoded
             : normalized[0] === "/" ? "file://" + encoded : "file:///" + encoded
    }
    function reveal(path, folder) {
        if (!panelOpen || !active || !presentable || !policy) return
        if (!policy.openDownload(path, folder))
            panelStatus = folder ? qsTr("The folder is unavailable.") : qsTr("Couldn’t open this file. Check its folder.")
    }
    function showReceipt(view, notice) {
        const fromPage = view && typeof view.allowNextDownload === "function"
        if (fromPage && (!view.visible || view.suppressed)) return
        const host = fromPage ? view.Window.window : null
        const source = host && host.page === view && typeof host.live === "function" ? host : null
        if (source ? (source.dialogWindow || !source.live() || source.privateMode !== privateBrowsing) : !foreground)
            return
        if (panelOpen) {
            if (notice && source === windowHost) panelStatus = notice
            return
        }
        windowHost = source
        query = ""
        unfinishedOnly = false
        panelStatus = notice
        panelOpen = true
    }
    function receive(request) {
        if (!active || choosingDestination) { request.cancel(); return }
        // Unaccepted requests disappear at the end of this signal.
        // An optional Windows picker returns
        // synchronously while a work ticket keeps the original profile alive.
        var view = request.view
        const direct = !!view?.downloadAvailable
        if (!request.isSavePageDownload && view && typeof view.allowNextDownload === "function"
                && !view.allowNextDownload()) {
            request.cancel()
            if (!view.downloadNoticeSent) {
                view.downloadNoticeSent = true
                showReceipt(view, qsTr("Extra download blocked. Allow multiple files in Site information, then try again."))
            }
            return
        }
        const type = String(request.mimeType || "")
        const review = !request.isSavePageDownload && policy?.downloadReview
            ? policy.downloadReview(request.downloadFileName, type, request.url) : {}
        if (review.blocked) {
            request.cancel()
            showReceipt(view, qsTr("Download blocked. The filename is invalid or could disguise the file type."))
            return
        }
        if (review.review) {
            // A site-wide exception for automatic downloads does not authorize
            // programs, nor can a hidden page open a native Save As dialog.
            if (!direct || !accountStore || !view?.visible || view.suppressed || view.fullScreenActive || !view.browserRequests?.active
                    || !view.Window.window?.active || !view.siteOrigin) {
                request.cancel()
                showReceipt(view, qsTr("Download blocked. Choose this file in a visible tab to review it."))
                return
            }
            if (!review.nativePicker && !view.browserRequests.reviewDownload(review)) {
                request.cancel()
                return
            }
        }
        var privateDownload = privateBrowsing || !!profile.offTheRecord
        var sessionId = view ? String(view.accountSessionId || "") : ""
        var visitToken = view ? String(view.accountVisitToken || "") : ""
        var work = runtime && runtime.hasProfile(profile) ? runtime.admitProfileWork(profile, "download") : -1
        if (work === 0) { request.cancel(); return } // the profile is leaving
        const options = accountStore && accountStore.browserPreferences
        let chosen = !!request.isSavePageDownload
        if (Qt.platform.os === "windows" && (review.nativePicker || options?.askDownloadLocation === true)
                && !request.isSavePageDownload) {
            const owner = profile, account = accountStore, generation = account.browserGeneration
            choosingDestination = true
            let result = null
            try {
                if (policy && view)
                    result = policy.chooseDownloadTarget(view, request.downloadDirectory,
                                                        request.downloadFileName, request.url, type)
            } catch (error) {
                result = { error: qsTr("Couldn’t choose a download location.") }
            } finally {
                choosingDestination = false
            }
            if (!result || !result.name || !result.directory || !active || profile !== owner
                    || accountStore !== account || account.browserGeneration !== generation
                    || !view || !request || request.view !== view
                    || (work > 0 && !runtime.workValid(work))) {
                if (request) request.cancel()
                if (work > 0) runtime.releaseWork(work)
                if (result && result.error) message(result.error)
                return
            }
            request.downloadDirectory = result.directory
            request.downloadFileName = result.name
            chosen = true
        }
        // Recheck both profiles after the picker. Inserting the live entry
        // before accept() reserves the name until this request finishes.
        if (policy && policy.availableDownloadName) {
            const name = policy.availableDownloadName(request.downloadDirectory,
                request.downloadFileName, downloadPaths(), chosen)
            if (name && !chosen && name !== request.downloadFileName)
                request.downloadFileName = name
            if (!name || request.downloadFileName !== name) {
                request.cancel()
                if (work > 0) runtime.releaseWork(work)
                showReceipt(view, qsTr("This download path is unavailable or in use. Try another name or folder."))
                return
            }
        }
        var token = !privateDownload && sessionId.length && visitToken.length && accountStore
            && typeof accountStore.authorizeBrowserDownload === "function"
            ? accountStore.authorizeBrowserDownload(sessionId, visitToken) : ""
        var entry = downloadEntry.createObject(root, {
            request: request, mediaType: String(request.mimeType || ""), privateDownload: privateDownload,
            receiptId: String(Date.now()) + "-" + (++serial),
            metadataStore: accountStore, generation: accountStore ? accountStore.browserGeneration : undefined,
            owningProfile: profile, downloadToken: token,
            sessionId: sessionId, visitToken: visitToken, work: work
        })
        if (!entry) {
            if (work > 0) runtime.releaseWork(work)
            if (token.length && typeof accountStore.cancelBrowserDownload === "function") accountStore.cancelBrowserDownload(token)
            request.cancel(); message(qsTr("Could not start this download.")); return
        }
        items = items.concat([entry])
        request.accept()
        showReceipt(view, "")
    }
    function retire() {
        var previous = items
        items = []
        panelOpen = false
        for (var i = 0; i < previous.length; ++i) {
            var entry = previous[i]
            if (entry.request && !entry.request.isFinished) entry.request.cancel()
            entry.releaseAuthorization()
            entry.releaseWork()
            entry.request = null
            entry.destroy()
        }
    }
    onProfileChanged: retire()
    onAccountStoreChanged: retire()
    onActiveChanged: if (!active) retire()
    Component.onDestruction: retire()
    Connections {
        target: root.profile
        ignoreUnknownSignals: true
        function onDownloadRequested(request) { root.receive(request) }
    }
    Component {
        id: downloadEntry
        QtObject {
            id: entry
            required property var request
            required property string mediaType
            property var metadataStore: null
            required property var generation
            property var owningProfile: null
            property string downloadToken: ""
            property bool privateDownload: false
            property string sessionId: ""
            property string visitToken: ""
            property real work: -1
            function workLive() { return work < 0 || (root.runtime && root.runtime.workValid(work)) }
            function releaseWork() {
                if (work > 0 && root.runtime) root.runtime.releaseWork(work)
                if (work > 0) work = 0
            }
            required property string receiptId
            property bool recorded: false
            property bool persisted: false
            property bool metadataPending: false
            property bool notified: false
            property string name: request ? request.downloadFileName : ""
            property string directory: request ? request.downloadDirectory : ""
            readonly property string path: directory.replace(/[\\/]$/, "") + "/" + name
            property string sourceUrl: request ? String(request.url) : ""
            property real received: request ? request.receivedBytes : 0
            property real total: request ? request.totalBytes : -1
            property int state: request ? request.state : WebEngineDownloadRequest.DownloadCancelled
            property bool paused: request ? request.isPaused : false
            property bool finished: request ? request.isFinished : true
            readonly property bool completed: state === WebEngineDownloadRequest.DownloadCompleted
            readonly property bool inProgress: !finished && state === WebEngineDownloadRequest.DownloadInProgress
            readonly property bool sampling: inProgress && !paused && root.panelOpen
                && root.presentable && root.transfers.includes(entry)
            property real sampleAt: 0
            property real previousBytes: 0
            property real lastProgress: 0
            property real speed: 0
            property bool waiting: false
            readonly property string estimate: {
                if (!sampling) return ""
                if (waiting) return qsTr("Waiting for data")
                if (!speed) return ""
                const left = total > received ? root.timeLeft((total - received) / speed) : ""
                return [root.sizeText(speed) + qsTr("/s"), left].filter(Boolean).join("  ·  ")
            }
            onSamplingChanged: resetSamples(Date.now())
            function resetSamples(now) {
                speed = 0
                waiting = false
                previousBytes = received
                sampleAt = lastProgress = now
            }
            function sample(now) {
                // Chromium batches byte updates. Smooth brief gaps, and drop
                // old estimates after sleep, counter resets or clock changes.
                const delta = received - previousBytes
                const elapsed = now - sampleAt
                if (!sampling || elapsed <= 0 || elapsed > 5000 || delta < 0) {
                    resetSamples(now)
                    return
                }
                if (elapsed < 500) return
                if (delta > 0) lastProgress = now
                waiting = now - lastProgress >= 4000
                const rate = delta * 1000 / elapsed
                speed = waiting ? 0 : speed ? speed * 0.65 + rate * 0.35 : rate
                sampleAt = now
                previousBytes = received
            }
            readonly property string status: completed ? qsTr("Completed")
                : state === WebEngineDownloadRequest.DownloadCancelled ? qsTr("Canceled")
                : state === WebEngineDownloadRequest.DownloadInterrupted ? qsTr("Interrupted")
                : paused ? qsTr("Paused") : qsTr("Downloading")
            function update() {
                if (!request) return
                // Interrupted requests are resumable only while Qt keeps
                // isFinished false. Either signal can arrive first.
                if (request.state === WebEngineDownloadRequest.DownloadCancelled
                        || (request.state === WebEngineDownloadRequest.DownloadInterrupted && request.isFinished)) {
                    releaseAuthorization()
                    releaseWork()
                    return
                }
                if (request.state === WebEngineDownloadRequest.DownloadCompleted && !recorded) {
                    // A profile switch invalidates every grant. Only an ordinary
                    // write failure for the same account can be retried.
                    if (!workLive() || !root.active || owningProfile !== root.profile
                            || metadataStore !== root.accountStore
                            || (metadataStore && generation !== metadataStore.browserGeneration)) {
                        recorded = true
                        metadataPending = false
                        releaseAuthorization()
                        releaseWork()
                        return
                    }
                    if (!notified) { notified = true; root.message(qsTr("Downloaded %1.").arg(name)) }
                    if (!privateDownload && downloadToken.length && metadataStore
                            && typeof metadataStore.recordBrowserDownload === "function") {
                        recorded = metadataStore.recordBrowserDownload({id: receiptId, url: sourceUrl, path: path, fileName: name,
                            mimeType: mediaType, receivedBytes: request.receivedBytes,
                            totalBytes: Math.max(0, request.totalBytes), state: "completed",
                            sessionId: sessionId, visitToken: visitToken, downloadToken: downloadToken}) === true
                        persisted = recorded
                        metadataPending = !recorded
                        if (!recorded) {
                            root.message(qsTr("The file downloaded, but its history could not be saved. Retry saving history."))
                            return // Native retains failed grants until retry or retirement.
                        }
                    } else recorded = true // Private/unowned downloads do not enter history.
                    metadataPending = false
                    releaseAuthorization()
                    releaseWork()
                }
            }
            function releaseAuthorization() {
                if (downloadToken.length && metadataStore && typeof metadataStore.cancelBrowserDownload === "function")
                    metadataStore.cancelBrowserDownload(downloadToken)
                downloadToken = ""
            }
            function togglePause() {
                if (!request || request.isFinished || completed || state === WebEngineDownloadRequest.DownloadCancelled) return
                if (paused || state === WebEngineDownloadRequest.DownloadInterrupted) request.resume()
                else request.pause()
            }
            function cancel() { if (request && !completed) request.cancel() }
            property var observer: Connections {
                target: entry.request
                ignoreUnknownSignals: true
                function onStateChanged() { entry.update() }
                function onIsFinishedChanged() { entry.update() }
            }
        }
    }
    component ActionButton: Account.AccountButton {
        implicitWidth: Math.max(74, contentItem.implicitWidth + 24)
        implicitHeight: 34
        Accessible.name: text
    }
    component LabelText: Text {
        textFormat: Text.PlainText
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    Dialog {
        id: panel
        objectName: "feriaBrowserDownloadsPanel"
        parent: root.windowHost ? root.windowHost.contentItem : root.Overlay.overlay
        anchors.centerIn: parent
        width: root.expanded && parent ? parent.width : Math.min(680, Math.max(0, parent ? parent.width - 32 : 680))
        height: root.expanded && parent ? parent.height : Math.min(560, Math.max(0, parent ? parent.height - 32 : 560))
        visible: root.panelOpen && root.presentable
        modal: root.expanded
        padding: root.expanded ? Math.max(14, Math.min(34, Math.floor(height / 28))) : 20
        leftPadding: root.expanded ? Math.max(padding, Math.floor((width - 1050) / 2)) : padding
        rightPadding: leftPadding
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: {
            root.panelOpen = false
            // A closing host can invalidate presentable. Reparenting here
            // would change that same binding while it is being evaluated.
            Qt.callLater(function() { if (root && !root.panelOpen) root.windowHost = null })
            root.query = ""
            root.panelStatus = ""
            root.unfinishedOnly = false
            root.category = "All"
            root.expanded = false
        }
        background: Rectangle { color: theme.biblioWashTop; radius: root.expanded ? 0 : 16; border.color: theme.edge }
        contentItem: ColumnLayout {
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                LabelText {
                    Layout.fillWidth: true
                    text: root.privateBrowsing ? qsTr("Private downloads") : qsTr("Downloads")
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: root.expanded ? 32 : 26
                }
                ActionButton {
                    objectName: "feriaClearFinishedDownloads"
                    text: qsTr("Clear finished")
                    variant: "link"
                    enabled: root.history.length > 0 || root.items.some(item => item && item.finished && !item.metadataPending)
                    onClicked: root.clearFinished()
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Remove all finished entries, keeping files on disk")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                TextField {
                    id: search
                    objectName: "feriaDownloadSearch"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 40
                    verticalAlignment: TextInput.AlignVCenter
                    leftPadding: 12
                    rightPadding: 12
                    color: theme.ink
                    placeholderTextColor: theme.inkDim
                    placeholderText: qsTr("Search files or sites")
                    Accessible.name: placeholderText
                    font.family: theme.ui
                    font.pixelSize: 14
                    text: root.query
                    onTextEdited: root.query = text
                    selectByMouse: true
                    background: Rectangle {
                        radius: 9
                        color: theme.glassTint
                        border.color: search.activeFocus ? theme.gold : theme.edge
                    }
                }
                ActionButton {
                    objectName: "feriaUnfinishedDownloads"
                    text: qsTr("In progress")
                    variant: "tab"
                    selected: root.unfinishedOnly
                    onClicked: root.unfinishedOnly = !root.unfinishedOnly
                }
            }
            Flow {
                visible: root.expanded
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
                spacing: 5
                Repeater {
                    objectName: "feriaDownloadFilters"
                    model: DownloadKind.kinds
                    delegate: ActionButton {
                        required property string modelData
                        objectName: "feriaDownloadKind_" + modelData
                        text: modelData + (root.counts[modelData] ? "  " + root.counts[modelData] : "")
                        variant: root.category === modelData ? "primary" : "link"
                        onClicked: root.category = modelData
                        Accessible.name: modelData + " downloads"
                    }
                }
            }
            RowLayout {
                visible: root.transfers.length > 1
                Layout.fillWidth: true
                LabelText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: qsTr("%1 downloading  ·  %2 paused").arg(root.transfers.length - root.pausedCount)
                        .arg(root.pausedCount)
                }
                ActionButton {
                    objectName: "feriaPauseDownloads"
                    text: qsTr("Pause all")
                    variant: "link"
                    enabled: root.transfers.length > root.pausedCount
                    Accessible.name: qsTr("Pause all matching downloads")
                    onClicked: root.pauseMatching(true)
                }
                ActionButton {
                    objectName: "feriaResumeDownloads"
                    text: qsTr("Resume all")
                    variant: "link"
                    enabled: root.pausedCount > 0
                    Accessible.name: qsTr("Resume all matching paused downloads")
                    onClicked: root.pauseMatching(false)
                }
            }
            ListView {
                id: list
                objectName: "feriaDownloadList"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: root.visibleRows
                ScrollBar.vertical: HouseScrollBar { flick: list }
                delegate: Rectangle {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property var live: modelData.live
                    readonly property bool done: !live || live.completed
                    readonly property bool finished: !live || live.finished
                    readonly property bool needsRetry: !!(live && live.metadataPending)
                    readonly property bool interrupted: !!(live && live.state === WebEngineDownloadRequest.DownloadInterrupted)
                    readonly property string statusText: {
                        if (needsRetry) return qsTr("File saved. Could not save its history.")
                        if (!live) return modelData.at ? Qt.formatDateTime(new Date(Number(modelData.at)), "dd MMM yyyy  hh:mm") : qsTr("Completed")
                        if (interrupted && live.request && live.request.interruptReasonString)
                            return live.request.interruptReasonString
                        if (live.finished || live.total <= 0) return live.status
                        return live.status + "  " + Math.min(100, Math.floor(100 * live.received / live.total)) + "%"
                    }
                    width: Math.max(0, list.width - 16)
                    height: Math.max(record.implicitHeight, preview.visible ? preview.height : 0) + 24
                    radius: 12
                    color: theme.glassTint
                    Rectangle {
                        id: preview
                        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter }
                        visible: root.expanded && cell.width >= 570
                        width: 84; height: 84; radius: 12
                        color: theme.glassHi
                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            LabelText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: DownloadKind.extension(cell.modelData.name).toUpperCase() || "FILE"
                                width: Math.min(implicitWidth, preview.width - 8)
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                                color: theme.gold
                            }
                            LabelText {
                                text: cell.modelData.category
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        }
                    }
                    ColumnLayout {
                        id: record
                        anchors { left: parent.left; top: parent.top; right: parent.right; margins: 12 }
                        anchors.leftMargin: preview.visible ? 114 : 12
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true
                            LabelText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: cell.modelData.name
                                elide: Text.ElideMiddle
                                font.pixelSize: 15
                                color: theme.ink
                            }
                            LabelText {
                                text: cell.live ? root.sizeText(cell.live.received)
                                    + (!cell.finished && cell.live.total > 0 ? " / " + root.sizeText(cell.live.total) : "")
                                    : root.sizeText(cell.modelData.bytes)
                            }
                        }
                        LabelText {
                            Layout.fillWidth: true
                            objectName: "feriaDownloadStatus_" + cell.index
                            text: [cell.statusText, cell.live?.estimate, root.hostName(cell.modelData.source)]
                                .filter(Boolean).join("  ·  ")
                            color: cell.needsRetry || cell.interrupted ? theme.gold : theme.inkDim
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                        }
                        LabelText {
                            Layout.fillWidth: true
                            visible: root.expanded && cell.done && !!cell.modelData.path
                            text: cell.modelData.path
                            elide: Text.ElideMiddle
                            color: theme.inkDim
                            font.pixelSize: 12
                        }
                        ProgressBar {
                            id: progress
                            visible: !!cell.live && !cell.finished
                            Layout.fillWidth: true
                            implicitHeight: 4
                            from: 0
                            to: Math.max(1, cell.live ? cell.live.total : 1)
                            value: cell.live ? cell.live.received : 0
                            indeterminate: !!cell.live && cell.live.total <= 0 && !cell.finished
                            background: Rectangle { radius: 2; color: theme.edge }
                            contentItem: Item {
                                Rectangle {
                                    id: downloadProgress
                                    radius: 2
                                    color: theme.gold
                                    height: parent.height
                                    width: parent.width * (progress.indeterminate ? 0.3 : progress.visualPosition)
                                    SequentialAnimation on x {
                                        running: progress.visible && progress.indeterminate
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 0; to: progress.width * 0.7; duration: 800 }
                                        NumberAnimation { to: 0; duration: 800 }
                                        onStopped: downloadProgress.x = 0
                                    }
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            ActionButton {
                                visible: cell.needsRetry
                                text: qsTr("Retry saving history")
                                onClicked: cell.live.update()
                            }
                            ActionButton {
                                objectName: "feriaToggleDownload_" + cell.index
                                visible: !cell.finished && !cell.done && cell.live.state !== WebEngineDownloadRequest.DownloadCancelled
                                text: cell.live && (cell.live.paused || cell.interrupted) ? qsTr("Resume") : qsTr("Pause")
                                onClicked: cell.live.togglePause()
                            }
                            ActionButton {
                                visible: !cell.finished
                                text: qsTr("Cancel")
                                onClicked: cell.live.cancel()
                            }
                            ActionButton {
                                objectName: "feriaOpenArchive_" + cell.index
                                text: qsTr("Open offline")
                                visible: (root.windowHost ? root.presentable : root.offlineAvailable)
                                    && cell.done && /\.(mht(ml)?|html?)$/i.test(cell.modelData.path || "")
                                onClicked: {
                                    const file = root.fileUrl(cell.modelData.path)
                                    const destination = root.windowHost
                                    root.panelOpen = false
                                    if (!destination) root.offlineRequested(file)
                                    else if (destination.live()) destination.openOffline(file)
                                }
                            }
                            ActionButton {
                                objectName: "feriaOpenDownload_" + cell.index
                                visible: cell.done && !!cell.modelData.path && !!root.policy
                                    && root.policy.canOpenDownload(cell.modelData.path)
                                text: qsTr("Open")
                                onClicked: root.reveal(cell.modelData.path, false)
                            }
                            ActionButton {
                                visible: cell.done && !!cell.modelData.path && !!root.policy
                                text: qsTr("Open folder")
                                onClicked: root.reveal(cell.modelData.path, true)
                            }
                            Item { Layout.fillWidth: true }
                            ActionButton {
                                objectName: "feriaRemoveDownload_" + cell.index
                                visible: cell.finished && !cell.needsRetry
                                text: qsTr("Remove")
                                variant: "link"
                                onClicked: root.forget(cell.modelData)
                                Accessible.name: qsTr("Remove %1 from the list").arg(cell.modelData.name)
                            }
                        }
                    }
                }
                LabelText {
                    anchors.centerIn: parent
                    visible: !list.count
                    text: root.query.trim() || root.category !== "All" ? qsTr("No matching downloads")
                          : root.unfinishedOnly ? qsTr("No downloads in progress") : qsTr("Your downloads will appear here.")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                LabelText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.panelStatus || (root.privateBrowsing
                        ? qsTr("The list clears when the last private tab closes. Files remain on disk.")
                        : qsTr("Removing an entry keeps the file on disk."))
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                }
                ActionButton {
                    objectName: "feriaShowAllDownloads"
                    visible: !root.expanded
                    text: qsTr("Show all")
                    variant: "link"
                    Accessible.name: qsTr("Show all downloads (Ctrl+J)")
                    onClicked: root.openPanel()
                }
                ActionButton { objectName: "feriaCloseDownloads"; text: qsTr("Close"); onClicked: root.panelOpen = false }
            }
        }
    }
}
