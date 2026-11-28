// Desktop Vault library. Native services own scanning, identity and durable progress.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import "VaultLibraryData.js" as Data

FocusScope {
    id: root
    objectName: "vaultPage"
    property Item backdrop: null
    property real desktopDockInset: 0
    property var adapter: ownedAdapter
    property var sidebarSettings: ownedSidebarSettings
    property string currentView: "home"
    property string currentServer: ""
    property bool providerConnectionOpen: false
    property string connectionProvider: "jellyfin"
    property Item connectionInvoker: null
    property string notice: ""
    readonly property int itemCount: adapter.allItems.length
    readonly property string vaultState: adapter.indexing ? "scanning" : adapter.empty ? "empty" : "populated"
    readonly property bool cardVisible: admission.modalOpen
    readonly property bool sourcesOpen: sources.open
    readonly property bool searchViewActive: bar.query.trim().length > 0
    readonly property bool hasHomeShelves: itemCount > 0 || adapter.heroItems.length > 0 || adapter.continueItems.length > 0
    readonly property bool updatingEmptyShelves: !hasHomeShelves
        && adapter.roots.length > 0 && adapter.localShelvesUpdating
    readonly property string localScanStatus: adapter.indexingStatus
        || (updatingEmptyShelves ? qsTr("Updating shelves") : "")
    readonly property bool scanOnHome: currentView === "home" && !searchViewActive
        && localScanStatus.length > 0 && (adapter.firstFolderIndexing || !hasHomeShelves)
    readonly property bool scanAboveContent: localScanStatus.length > 0 && !scanOnHome && !folderPicker.active
    readonly property var searchRows: adapter.search(bar.query, "all", currentView === "server" ? currentServer : "")
    readonly property var selectedServer: adapter.providers.find(s => s.id === currentServer) || ({})
    signal backRequested()
    signal addFolderRequested()
    signal openMediaRequested(string path)
    signal viewWorldRequested(var identity)
    signal connectServerRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    Theme { id: theme }
    Settings {
        id: ownedSidebarSettings
        category: "vaultBrowseV1"
        property bool railExpanded: true
    }
    VaultLibraryAdapter { id: ownedAdapter }
    function showView(view, serverId) {
        currentView = ({ movie: "movies", show: "shows", book: "books", comic: "comics" })[view] || view
        currentServer = view === "server" ? root.adapter.providerKey(serverId || "") : (serverId || "")
        bar.query = ""
        viewReveal.restart()
        Qt.callLater(function() { if (content.status === Loader.Ready) content.item.forceActiveFocus(Qt.OtherFocusReason) })
    }
    function selectProvider(provider) {
        const entry = root.adapter.providers.find(row => row.id === provider)
        if (!entry) return
        if (entry.connected) root.showView("server", provider)
        else root.openProviderConnection(provider)
    }
    function openProviderConnection(provider) {
        if (["jellyfin", "emby", "plex"].indexOf(provider) < 0) return
        root.connectionInvoker = root.Window.window ? root.Window.window.activeFocusItem : null
        root.connectionProvider = provider
        root.providerConnectionOpen = true
    }
    function providerConnected(id) {
        const service = root.adapter.homeServers
        const connection = service ? (service.connections || []).find(row => row.id === id) : null
        if (!connection) return
        root.adapter.refresh()
        root.showView("server", connection.provider)
    }
    Connections {
        target: root.adapter
        function onProvidersChanged() {
            if (root.currentView === "server" && !root.selectedServer.connected) root.showView("home", "")
        }
    }
    function openSearch() { bar.focusSearch() }
    function leaveSearchView() { bar.query = "" }
    // ── Android: All files access card, folder chooser, away and recovery ──
    // androidAddStep is "" | "access" | "chooser". Everything below is a no-op on desktop.
    property string androidAddStep: ""
    readonly property bool androidHost: typeof PlatformRuntime !== "undefined" && !!PlatformRuntime.android
    function androidAccessGranted() {
        return !androidHost || PlatformRuntime.allFilesAccessGranted()
    }
    // Tell the engine whether access is on, so an unreadable folder keeps its titles (away)
    // instead of reading as an empty, deleted one.
    function syncStorageAccess() {
        const lib = root.adapter.library
        if (androidHost && lib && typeof lib.setStorageAccessGranted === "function")
            lib.setStorageAccessGranted(androidAccessGranted())
    }
    function beginAndroidAddFolder() {
        syncStorageAccess()
        androidAddStep = androidAccessGranted() ? "chooser" : "access"
    }
    function requestAndroidAccess() {
        if (androidHost) PlatformRuntime.requestAllFilesAccess()
    }
    function addAndroidFolder(path) {
        androidAddStep = ""
        if (root.adapter.library && path) root.adapter.library.addFolder(path)
    }
    // Rescan on open and on return to the foreground: Android's file watching is not relied on.
    // Skipped while a player/reader is open, while a scan or a card is up, and while access is off.
    function rescanOnReturn() {
        const lib = root.adapter.library
        if (!androidHost || !lib || lib.immersive || lib.scanning || admission.modalOpen
                || root.androidAddStep !== "" || !androidAccessGranted()
                || typeof lib.rootsDetail !== "function") return
        const roots = lib.rootsDetail()
        if (roots.length) lib.rescanRoot(roots[0].path)
    }
    function onAppForeground() {
        if (!androidHost) return
        syncStorageAccess()
        if (androidAddStep === "access" && androidAccessGranted()) androidAddStep = "chooser"
        rescanOnReturn()
    }
    function openRoutine() {
        syncStorageAccess()
        admission.initialize()
        rescanOnReturn()
    }
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) root.onAppForeground() }
    }
    function handleBack() {
        if (root.androidAddStep !== "") {
            if (!(root.androidAddStep === "chooser" && androidChooser.item && androidChooser.item.handleBack()))
                root.androidAddStep = ""
            return
        }
        if (root.providerConnectionOpen && providerConnection.item) { providerConnection.item.close(); return }
        if (extrasDialog.opened) { extrasDialog.close(); return }
        if (admission.handleBack()) return
        if (identifyDialog.opened) { identifyDialog.close(); return }
        if (sources.open) { sources.close(); return }
        if (bar.query.length) { bar.query = ""; return }
        if (currentView !== "home") { showView("home", ""); return }
        backRequested()
    }
    function openRow(row) {
        if (!row) return
        if (row.offline) { flash(row.serverId ? "Reconnect this server in the Sync Center." : "Drive not connected. Reconnect it to open this title."); return }
        if (row.serverId) {
            if (!adapter.homeServers || row.profileGeneration !== adapter.homeServers.profileGeneration) { flash("The server connection changed. Choose the title again."); adapter.refresh(); return }
            if (row.identity && row.identity.identityId) viewWorldRequested(row.identity)
            return
        }
        const files = (row.items || []).filter(file => !!file.path)
        const theatre = row.nativeKind === "video" && row.identity && row.identity.identityId
        if (files.length > 1 || (theatre && files.length)) {
            extrasDialog.sourceRow = null
            extrasDialog.show = null
            extrasDialog.localGroup = row
            extrasDialog.open()
        } else if (files.length && !files[0].away) openMediaRequested(files[0].path)
        else if (!files.length && row.path) openMediaRequested(row.path)
        else flash(qsTr("No local copy is available. Reconnect its source."))
    }
    function resumeRow(row) {
        if (!row || row.offline) { openRow(row); return }
        if (!row.serverId && row.resumeOffline) {
            flash("Drive not connected. Reconnect it to open this title."); return
        }
        if (row.serverId && (!adapter.homeServers || row.profileGeneration !== adapter.homeServers.profileGeneration)) {
            flash("The server connection changed. Choose the title again."); adapter.refresh(); return
        }
        if (!row.serverId && (row.resumePath || row.path)) {
            openMediaRequested(row.resumePath || row.path)
            return
        }
        if (row.serverId && row.progressRecord) {
            var identity = Object.assign({}, row.identity)
            var progress = row.progressRecord
            identity.resumeSources = { id: progress.id, title: row.title,
                type: row.kind === "show" ? "series" : "movie",
                context: Object.assign(Data.canonicalContext(progress.id), { title: row.title,
                    backdrop: row.backdrop || row.cover || "",
                    resumePosition: Number((progress.resume || {}).position) || 0 }) }
            viewWorldRequested(identity)
        } else openRow(row)
    }
    // Collections still address an exact Vault group, but the destination is now Theatre.
    function openDetailSheet(request) {
        var row = adapter.allItems.find(r => r.seriesKey === request.key || (r.copies || []).some(c => c.key === request.key))
        if (row) openRow(row)
        else { showView("match", ""); flash("This title needs a match before it can open in Theatre.") }
    }
    function matchRow(row) {
        identifyDialog.groupKey = row.seriesKey || row.key || ""
        var raw = row.payload || ({})
        var filePath = String(row.path || "")
        if (!filePath && row.items) {
            for (var i = 0; i < row.items.length; ++i) {
                if (row.items[i].path) { filePath = String(row.items[i].path); break }
            }
        }
        var fileName = filePath.split(/[\\/]/).pop() || ""
        var fileStem = fileName.replace(/\.[^.]+$/, "")
        identifyDialog.titleText = fileStem || raw.title || raw.displayTitle || row.matchTitle
            || String(row.seriesKey || "").split(/[\\/]/).pop()
        identifyDialog.kind = row.nativeKind || (row.kind === "book" ? "book" : row.kind === "comic" ? "comic" : "video")
        identifyDialog.embeddedIdentity = row.kind === "book" && row.items && row.items.length ? row.items[0] : ({})
        identifyDialog.feedback = ""
        identifyDialog.open()
    }
    function flash(text) { notice = text; noticeTimer.restart() }
    function fileExtras(row) { extrasDialog.localGroup = null; extrasDialog.sourceRow = row; extrasDialog.show = null; extrasDialog.open() }
    function showExtras(show) { extrasDialog.localGroup = null; extrasDialog.sourceRow = null; extrasDialog.show = show; extrasDialog.open() }
    function showsWithSupplementalFiles() {
        const result = []
        const shows = root.adapter.shows || []
        for (let i = 0; i < shows.length; ++i) {
            const show = shows[i]
            const count = Number(show.supplementalCount) || 0
            if (count > 0) result.push({ show: show, count: count })
        }
        return result
    }
    function activateExtras(item) {
        if (extrasDialog.sourceRow) {
            if (root.adapter.attachExtras(extrasDialog.sourceRow, item)) {
                extrasDialog.sourceRow = null
                extrasDialog.show = item
            } else root.flash("These files could not be filed as extras.")
        } else if (item.path) {
            if (extrasDialog.localGroup) extrasDialog.close()
            root.openMediaRequested(item.path)
        }
    }
    Keys.onEscapePressed: event => { handleBack(); event.accepted = true }
    Component.onCompleted: { forceActiveFocus(); Qt.callLater(root.openRoutine) }
    Item {
    anchors.fill: parent
    Rectangle { anchors.fill: parent; color: theme.vaultBackdrop }
    ShaderEffectSource { anchors.fill: parent; sourceItem: root.backdrop; live: true; hideSource: false }
    Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0; color: theme.vaultVeilTop } GradientStop { position: 1; color: theme.vaultVeilBottom } } }
    MouseArea { anchors.fill: parent }
    Glass {
        id: scanStrip
        objectName: "vaultScanStrip"
        x: content.x
        y: theme.vaultSidebarTop + 12
        width: content.width
        height: scanStripRow.implicitHeight + 24
        visible: root.scanAboveContent
        backdrop: root.backdrop
        radius: theme.vaultRadius
        RowLayout {
            id: scanStripRow
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 16
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 7
                ScanStatusText {}
                VaultScanProgress {
                    objectName: "vaultScanStripProgress"
                    Layout.fillWidth: true
                    Layout.maximumWidth: 360
                    Accessible.name: root.localScanStatus
                }
            }
            ScanStopSlot {
                buttonName: "vaultScanStripStop"
            }
        }
    }
    Loader {
        id: content
        objectName: "vaultLibraryContent"
        x: sidebar.x + sidebar.width + (theme.vaultContentLeft - theme.vaultSidebarInset - theme.vaultSidebarWidth)
        y: scanStrip.visible ? scanStrip.y + scanStrip.height + 12 : theme.vaultSidebarTop
        width: Math.max(240, root.width - x - theme.vaultContentRight)
        height: Math.max(100, root.height - y - 24)
        visible: !folderPicker.active
        sourceComponent: {
            if (root.searchViewActive) return searchComponent
            if (root.scanOnHome) return scanComponent
            if (root.currentView === "home") return root.adapter.empty ? emptyComponent : homeComponent
            if (root.currentView === "server") return serverComponent
            if (root.currentView === "match" || root.currentView === "hidden") return listComponent
            return kindComponent
        }
        NumberAnimation { id: viewReveal; target: content; property: "opacity"; from: 0; to: 1; duration: theme.vaultMotionDuration; easing.type: Easing.OutCubic }
    }
    Loader {
        id: folderPicker
        active: !!admission.selection.root
        z: 26
        x: content.x
        // As with the Android folder chooser: on a short landscape phone it may cover the Vault header.
        y: root.height < 520 ? bar.y : Math.max(theme.vaultSidebarTop, bar.y + bar.height) + 14
        width: content.width
        height: Math.max(0, root.height - y - Math.max(24, root.desktopDockInset + 8))
        sourceComponent: VaultFolderSelection {
            backdrop: root.backdrop
            selection: admission.selection
            library: admission.library
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
        onActiveChanged: {
            if (!active)
                Qt.callLater(function() {
                    if (!folderPicker.active && content.item) content.item.forceActiveFocus(Qt.OtherFocusReason)
                })
        }
    }
    VaultLibrarySidebar {
        id: sidebar
        x: theme.vaultSidebarInset; y: bar.y + bar.height
        height: Math.max(0, root.height - y - (root.desktopDockInset > 0 ? root.desktopDockInset + 8 : 4))
        expanded: root.sidebarSettings.railExpanded
        enabled: !folderPicker.active
        backdrop: root.backdrop; counts: root.adapter.counts; servers: root.adapter.providers; currentView: root.currentView; currentServer: root.currentServer
        unmatchedCount: root.adapter.unmatchedItems.length; status: root.localScanStatus || root.adapter.status; busy: root.adapter.busy
        showingScanProgress: root.localScanStatus.length > 0
        onSelected: (view, serverId) => view === "server" ? root.selectProvider(serverId) : root.showView(view, serverId)
        onSourcesRequested: sources.show(sidebar)
        onAddFolderRequested: root.addFolderRequested()
        onToggleRequested: root.sidebarSettings.railExpanded = !root.sidebarSettings.railExpanded
        onRescanRequested: { if (!root.adapter.rescan()) sources.show(sidebar) }
    }
    VaultLibraryBar {
        id: bar; objectName: "vaultHeader"
        x: 16; y: 12; width: parent.width - 32; z: 10
        backdrop: root.backdrop; contentBackdrop: content
        searchEnabled: !folderPicker.active
        scrollOffset: content.status === Loader.Ready && (content.item as Flickable) ? (content.item as Flickable).contentY : 0
        onBackRequested: root.handleBack()
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onCloseRequested: root.closeRequested()
        onAccepted: if (root.searchRows.length) root.openRow(root.searchRows[0])
    }
    }
    VaultStorageSheet {
        id: sources; anchors.fill: parent; z: 20; adapter: root.adapter
        onAddFolderRequested: { sources.close(); root.addFolderRequested() }
        onAllowAccessRequested: { sources.close(); root.requestAndroidAccess() }
        onConnectServerRequested: root.connectServerRequested()
        onEditFolderRequested: path => {
            sources.close()
            root.adapter.library.openFolderSelection(path)
        }
    }
    Loader {
        id: providerConnection
        objectName: "vaultProviderConnectionLoader"
        active: root.providerConnectionOpen
        sourceComponent: HomeServerConnectPanel {
            service: root.adapter.homeServers
            initialProvider: root.connectionProvider
            invoker: root.connectionInvoker
            onConnected: id => root.providerConnected(id)
            onDismissed: root.providerConnectionOpen = false
            Component.onCompleted: open()
        }
    }
    Connections {
        target: root.adapter.library
        ignoreUnknownSignals: true
        function onIndexingFailed() { root.flash(qsTr("Vault could not finish scanning. Select Rescan in Sources to try again.")) }
        function onIndexingCancelled() { root.flash(qsTr("Scan stopped. Select Rescan in Sources to try again.")) }
        function onPersonalPathsChanged() {
            extrasDialog.close()
            extrasDialog.show = null
            extrasDialog.sourceRow = null
            extrasDialog.localGroup = null
        }
    }
    VaultFolderAdmission { id: admission; anchors.fill: parent; z: 25; library: root.adapter.library || null }
    // Android only: the two pieces that replace the desktop file dialog. Hosted like the
    // other overlays, so Back and Escape close them through handleBack().
    Loader {
        id: androidChooser
        objectName: "vaultAndroidChooserLoader"
        active: root.androidAddStep === "chooser"
        z: 26
        x: content.x
        // On a short landscape phone the chooser may cover the Vault header (it is modal) to give the list room.
        y: root.height < 520 ? bar.y : Math.max(theme.vaultSidebarTop, bar.y + bar.height) + 14
        width: content.width
        height: Math.max(0, root.height - y - Math.max(24, root.desktopDockInset + 8))
        sourceComponent: VaultFolderChooser {
            backdrop: root.backdrop
            volumes: PlatformRuntime.storageVolumes()
            onAddRequested: path => root.addAndroidFolder(path)
            onCancelRequested: root.androidAddStep = ""
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
    }
    Loader {
        id: androidAccess
        objectName: "vaultAndroidAccessLoader"
        active: root.androidAddStep === "access"
        z: 27
        anchors.fill: parent
        sourceComponent: VaultAccessCard {
            backdrop: root.backdrop
            onOpenSettingsRequested: root.requestAndroidAccess()
            onCancelRequested: root.androidAddStep = ""
        }
        onLoaded: item.forceActiveFocus(Qt.OtherFocusReason)
    }
    VaultIdentifyDialog {
        id: identifyDialog; anchors.centerIn: parent; z: 30
        onIdentityChosen: (key, identity) => {
            if (root.adapter.identify({ seriesKey: key }, identity)) close()
            else feedback = "That match could not be applied. Your files have not moved."
        }
    }
    Dialog {
        id: extrasDialog; objectName: "vaultExtrasDialog"
        property var sourceRow: null
        property var show: null
        property var localGroup: null
        readonly property bool comicGroup: !!localGroup && localGroup.nativeKind === "comic"
        readonly property var listRows: localGroup ? localGroup.items.filter(file => !!file.path)
            : sourceRow ? root.adapter.shows : show ? root.adapter.extrasForShow(show) : []
        readonly property bool hasIssues: comicGroup && listRows.some(file => file.comicIssue)
        anchors.centerIn: parent; width: Math.min(560, root.width - 48); height: Math.min(440, root.height - 48)
        modal: true; title: localGroup ? localGroup.title
            : sourceRow ? qsTr("File as extras under a show") : qsTr("Supplemental files · %1").arg(show ? show.title : "")
        standardButtons: Dialog.Close
        onOpened: if (comicGroup) comicFiles.positionViewAtBeginning()
        onClosed: localGroup = null
        ListView {
            id: comicFiles
            anchors.fill: parent
            visible: extrasDialog.comicGroup
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: extrasDialog.comicGroup ? extrasDialog.listRows : []
            spacing: 8
            ScrollBar.vertical: HouseScrollBar { flick: comicFiles }
            delegate: Column {
                id: comicFile
                required property var modelData
                required property int index
                readonly property bool special: modelData.comicSpecial === true
                readonly property bool sectionStart: special
                    ? index === 0 || (!extrasDialog.listRows[index - 1]?.comicSpecial)
                    : index === 0 && extrasDialog.hasIssues
                width: ListView.view.width
                spacing: 6
                Text {
                    objectName: !visible ? "" : comicFile.special ? "vaultComicSpecialsSection" : "vaultComicIssuesSection"
                    visible: comicFile.sectionStart
                    text: comicFile.special ? qsTr("Specials") : qsTr("Issues")
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: theme.vaultBody
                }
                VaultLibraryButton {
                    width: parent.width
                    text: (comicFile.modelData.realName || comicFile.modelData.title || comicFile.modelData.path)
                        + (comicFile.modelData.away ? qsTr(" · Drive not connected") : "")
                    enabled: !comicFile.modelData.away
                    onClicked: root.activateExtras(comicFile.modelData)
                }
            }
        }
        ScrollView {
            anchors.fill: parent; contentWidth: availableWidth
            visible: !extrasDialog.comicGroup
            Column {
                width: parent.width; spacing: 10
                Text { width: parent.width; visible: extrasDialog.sourceRow && !root.adapter.shows.length; text: "Match a show first to file extras under it."; wrapMode: Text.Wrap; color: theme.ink }
                VaultLibraryButton {
                    readonly property var group: extrasDialog.localGroup
                    visible: !!group && group.nativeKind === "video" && !!group.identity.identityId
                    text: qsTr("View in Theatre")
                    onClicked: {
                        const identity = group.identity
                        extrasDialog.close()
                        root.viewWorldRequested(identity)
                    }
                }
                Repeater {
                    model: extrasDialog.comicGroup ? [] : extrasDialog.listRows
                    delegate: VaultLibraryButton {
                        required property var modelData
                        width: parent.width
                        text: extrasDialog.sourceRow ? modelData.title
                            : (extrasDialog.localGroup && modelData.subfolder ? modelData.subfolder + " / " : "")
                            + (extrasDialog.localGroup ? modelData.realName || modelData.title || modelData.path : modelData.title || modelData.path)
                            + (modelData.away ? qsTr(" · Drive not connected") : "")
                        enabled: !!extrasDialog.sourceRow || !modelData.away
                        onClicked: root.activateExtras(modelData)
                    }
                }
                Text { visible: !!extrasDialog.show && !extrasDialog.listRows.length; text: "No supplemental files filed here."; color: theme.inkDim }
            }
        }
    }
    Rectangle {
        visible: root.notice.length > 0; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; z: 40
        width: Math.min(parent.width - 48, noticeText.implicitWidth + 32); height: noticeText.implicitHeight + 24; radius: 12; color: theme.vaultSurface; border.color: theme.edge
        Text { id: noticeText; anchors.fill: parent; anchors.margins: 12; text: root.notice; color: theme.ink; font.family: theme.ui; font.pixelSize: theme.vaultBody; wrapMode: Text.Wrap }
    }
    Timer { id: noticeTimer; interval: 5000; onTriggered: root.notice = "" }
    Component {
        id: scanComponent
        Flickable {
            id: firstScan
            objectName: "vaultFirstScan"
            contentWidth: width
            contentHeight: panel.y + panel.height + 24
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: HouseScrollBar { flick: firstScan }
            Glass {
                id: panel
                y: 28
                width: parent.width
                height: Math.max(300, details.implicitHeight + 64)
                backdrop: root.backdrop
                radius: theme.vaultRadius
                ColumnLayout {
                    id: details
                    anchors.centerIn: parent
                    width: Math.min(540, parent.width - 48)
                    spacing: 16
                    Text {
                        objectName: "vaultFirstScanHeading"
                        Layout.fillWidth: true
                        text: root.adapter.indexing ? qsTr("Vault is scanning your folders") : qsTr("Getting your library ready")
                        color: theme.ink
                        font.family: theme.display
                        font.pixelSize: theme.vaultPageTitle
                        wrapMode: Text.Wrap
                    }
                    ScanStatusText {
                        objectName: "vaultFirstScanStage"
                    }
                    VaultScanProgress {
                        objectName: "vaultFirstScanProgress"
                        Layout.fillWidth: true
                        Accessible.name: root.localScanStatus
                    }
                    ScanStopSlot {
                        buttonName: "vaultCancelIndexing"
                    }
                }
            }
        }
    }
    component ScanStatusText: Text {
        id: status
        Layout.fillWidth: true
        Layout.preferredHeight: Math.ceil(metrics.height + (maximumLineCount - 1) * metrics.lineSpacing)
        text: root.localScanStatus
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: theme.vaultBody
        wrapMode: Text.Wrap
        maximumLineCount: width < 180 ? 3 : width < 360 ? 2 : 1
        elide: Text.ElideRight
        Accessible.ignored: true
        FontMetrics { id: metrics; font: status.font }
    }
    component ScanStopSlot: Item {
        property alias buttonName: button.objectName
        implicitWidth: button.implicitWidth
        implicitHeight: button.implicitHeight
        VaultLibraryButton {
            id: button
            anchors.fill: parent
            text: qsTr("Stop scan")
            visible: root.adapter.indexingCancellable
            enabled: visible
            onClicked: root.adapter.cancelScan()
        }
    }
    Component {
        id: homeComponent
        VaultHomeView {
            heroRows: root.adapter.heroItems; continueRows: root.adapter.continueItems
            kindRows: ({ movie: root.adapter.movies, show: root.adapter.shows, book: root.adapter.books,
                comic: root.adapter.comics, audio: root.adapter.audio })
            onActivated: row => root.openRow(row)
            onDetailsRequested: row => root.openRow(row)
            onResumeRequested: row => root.resumeRow(row)
            onShowKind: kind => root.showView(kind, "")
            onHideRequested: row => root.adapter.hide(row)
            footer: Component {
                Column {
                    visible: root.adapter.unmatchedItems.length > 0; spacing: 12
                    Text { text: "Unmatched"; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultSectionTitle }
                    Text { width: parent.width; text: qsTr("Add a catalogue match to a local title."); color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13; wrapMode: Text.Wrap }
                    VaultMatchList { width: parent.width; rows: root.adapter.unmatchedItems; compact: true; onMatchRequested: row => root.matchRow(row); onExtrasRequested: row => root.fileExtras(row) }
                    VaultLibraryButton { visible: root.adapter.unmatchedItems.length > 3; text: "See all unmatched files ›"; quiet: true; onClicked: root.showView("match", "") }
                }
            }
        }
    }
    Component {
        id: kindComponent
        VaultKindView {
            kind: ({ movies: "movie", shows: "show", books: "book", comics: "comic", audio: "audio" })[root.currentView] || "movie"
            title: ({ movies: "Movies", shows: "Shows", books: "Books", comics: "Comics", audio: qsTr("Audio") })[root.currentView] || "Library"
            rows: root.adapter.rowsForKind(kind)
            onActivated: row => root.openRow(row)
            onHideRequested: row => root.adapter.hide(row)
        }
    }
    Component {
        id: searchComponent
        VaultKindView { title: "Search"; subtitle: root.searchRows.length + " titles · “" + bar.query + "”"; rows: root.searchRows; onActivated: row => root.openRow(row); onHideRequested: row => root.adapter.hide(row) }
    }
    Component {
        id: serverComponent
        VaultServerView {
            server: root.selectedServer; rows: root.adapter.rowsForServer(root.currentServer); groups: root.adapter.groupsForServer(root.currentServer)
            onActivated: row => root.openRow(row)
            onReconnectRequested: {
                if (root.selectedServer.state === "disabled") sources.show(sidebar)
                else root.openProviderConnection(root.currentServer)
            }
        }
    }
    Component {
        id: listComponent
        VaultMatchList {
            id: listScroll
            hiddenMode: root.currentView === "hidden"
            rows: hiddenMode ? root.adapter.hiddenItems : root.adapter.unmatchedItems
            bottomMargin: theme.vaultDockClearance
            onMatchRequested: row => root.matchRow(row)
            onRestoreRequested: row => root.adapter.restore(row)
            onExtrasRequested: row => root.fileExtras(row)
            ScrollBar.vertical: HouseScrollBar { flick: listScroll }
            header: Column {
                width: listScroll.width - 12; spacing: 18; bottomPadding: 18
                Text { text: listScroll.hiddenMode ? "Hidden" : "Unmatched"; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultPageTitle }
                Text { width: parent.width; text: listScroll.hiddenMode ? "Titles you have hidden. Restore one to return it to your library." : qsTr("Choose a catalogue match for these local titles."); wrapMode: Text.Wrap; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: theme.vaultBody }
                Text {
                    visible: listScroll.count === 0; width: parent.width
                    text: listScroll.hiddenMode ? "Nothing hidden. Restored titles return to their shelves." : "Everything has a match."
                    color: theme.inkDimmer; wrapMode: Text.Wrap; font.family: theme.ui; font.pixelSize: theme.vaultBody
                }
            }
            footer: Column {
                width: listScroll.width - 12; spacing: 18
                topPadding: extrasEntries.count > 0 && listScroll.count > 0 ? 18 : 0
                Repeater {
                    id: extrasEntries
                    model: listScroll.hiddenMode ? [] : root.showsWithSupplementalFiles()
                    delegate: VaultLibraryButton {
                        required property var modelData
                        objectName: "vaultShowExtras_" + (modelData.show.id || modelData.show.seriesKey)
                        text: qsTr("Supplemental files · %1").arg(modelData.show.title)
                        accessibleName: qsTr("%1 supplemental file%2 for %3").arg(modelData.count)
                            .arg(modelData.count === 1 ? "" : "s").arg(modelData.show.title)
                        onClicked: root.showExtras(modelData.show)
                    }
                }
            }
        }
    }
    Component {
        id: emptyComponent
        Item {
            Glass {
                anchors.left: parent.left; anchors.right: parent.right; y: 28; height: Math.min(360, parent.height - 32); backdrop: root.backdrop; radius: theme.vaultRadius
                Column {
                    anchors.centerIn: parent; width: parent.width - 80; spacing: 18
                    Text { objectName: "vaultEmptyHeading"; text: qsTr("A place for your stories"); width: parent.width; color: theme.ink; font.family: theme.display; font.pixelSize: theme.vaultPageTitle; wrapMode: Text.Wrap }
                    Row { spacing: 10; VaultLibraryButton { text: "Add a folder"; primary: true; onClicked: root.addFolderRequested() } VaultLibraryButton { text: "Connect a server"; onClicked: root.connectServerRequested() } }
                }
                DropArea { anchors.fill: parent; onDropped: drop => { if (drop.hasUrls) { root.addFolderRequested(); drop.acceptProposedAction() } } }
            }
        }
    }
}
