pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import "../account" as AccountUi
import ".." as Colosseum

// Disposable native presentation only. The deck retains QObject ownership and
// creation context of every live entry/view; this host never owns WebContents.
Window {
    id: host
    required property var deck
    required property string sessionId
    required property string presentationId
    property bool dialogWindow: false
    property bool floating: false
    property var siteApp: ({})
    readonly property bool siteWindow: !!(siteApp?.url && !floating && !privateMode && !dialogWindow)
    readonly property bool compactSite: !!(siteWindow && page && page.documentReady && !page.loading
        && !page.replacementLoadPending && !page.rendererLost && !navigation.addressOpen
        && page.siteOrigin === siteApp.origin && deck.policy.canReloadAutomatically(page.url))
    Connections {
        target: host.siteWindow ? host.deck.accountStore : null
        function onBrowserBookmarksChanged() {
            shortcuts.expanded = false
            const store = host.deck.accountStore
            host.siteApp = store.browserSiteWindow(store.browserGeneration, host.siteApp.url)
        }
    }
    property bool retiring: false
    readonly property var lease: entry?.desktopLease || null
    readonly property var entry: { deck.presentationRevision; return deck.entries[sessionId] || null }
    readonly property bool tabbed: !!(!retiring && !dialogWindow && !floating && !siteWindow
        && entry?.descriptor.providerId === "browser")
    readonly property int tabCount: tabbed ? strip.records.length : 1
    property string previewSource: ""
    readonly property bool previewing: !!previewSource && tabbed && tabCount < 2
    // A second tab makes this a normal window for the rest of its life.
    onTabCountChanged: if (previewSource && tabCount > 1) previewSource = ""
    readonly property bool closingTabs: windowQueue.busy
    readonly property alias closeQueue: windowQueue
    readonly property alias tabStrip: strip
    readonly property bool canSwitch: !!(tabbed && live() && !closingTabs && !fullscreenPage
        && !entry.closePending && !entry.closeConsent && !actions?.blocked && !strip.editing)
    FeriaTabCloseQueue { id: windowQueue; deck: host.deck; windowHost: host }

    function selectTab(id, requiredChange) {
        const target = deck.entries[id]
        if (retiring || !target || target.hostWindow !== host || target.retiring
                || !deck.ready || !deck.runtime.leaseCurrent(target.desktopLease)) return false
        if (id !== sessionId && !requiredChange && (!canSwitch || target.closePending)) return false
        if (target.deferred) target.createInitialView()
        if (!target.browser || !deck.hostLeaseCurrent(target.desktopLease)) return false
        if (id === sessionId) return true
        if (page) page.pageTools.closeFind(false)
        finishEditing()
        sessionId = id
        deck.sessions.noteDesktopTabUse(deck.sessions.browserIdentity(id))
        if (!target.closeConsent) focusSelection(id)
        return true
    }
    function focusSelection(id) {
        Qt.callLater(function() {
            if (host.retiring || host.sessionId !== id || !host.live() || !host.visible
                    || host.entry.closePending || host.actions?.blocked || navigation.popupOpen) return
            if (host.blank) host.editAddress(false)
            else host.page.forceActiveFocus()
        })
    }
    function release(id) {
        // SessionStore can remove this row before the entry retires. Use the
        // surviving page owners, never the previous tab strip's cached count.
        const peers = deck.sessions.browsers().filter(row => {
            const other = deck.entries[row.id]
            return other && other.hostWindow === host && !other.retiring
        })
        if (!peers.length || !deck.ready) {
            // Closing a site window can leave the selected tab unchanged, so
            // no selection signal brings its keyboard shortcuts back.
            const returnFocus = active && deck.ready && !deck.entries[id]?.hostWindow
            retiring = true
            hide()
            if (returnFocus) deck.selectActive(true)
            destroy()
        } else if (sessionId === id) {
            const next = peers.find(row => row.id === neighbor)
                || peers.find(row => !deck.entries[row.id].closePending) || peers[0]
            selectTab(next.id, true)
        }
        neighbor = ""
    }
    property string neighbor: ""
    function rememberNeighbor(id) {
        if (id !== sessionId) return
        const rows = strip.records
        const index = rows.findIndex(row => row.id === id)
        neighbor = (rows[index + 1] || rows[index - 1])?.id || ""
    }
    readonly property alias viewport: videoSurface.viewport
    readonly property alias videoFocused: videoSurface.active
    readonly property alias videoReady: videoSurface.ready
    minimumWidth: videoFocused ? 320 : 0
    function focusVideo(target) {
        if (!videoSurface.begin(target)) notice = videoSurface.fallback
    }
    readonly property alias findPanel: windowFind
    objectName: "feriaDesktopHost"
    title: compactSite ? siteApp.origin + (siteApp.title ? "  ·  " + siteApp.title : "") + "  ·  Feria"
        : (privateMode ? "Private  ·  " : "") + (previewing ? "Preview  ·  " : "") + (page && page.title || "Feria")
    transientParent: dialogWindow ? deck.Window.window : null
    flags: dialogWindow ? Qt.Dialog : floating ? Qt.Window | Qt.WindowStaysOnTopHint : Qt.Window
    width: 900; height: 700
    function rememberGeometry() {
        if (visible && tabbed && !privateMode && !retiring && live()) deck.scheduleSnapshot()
    }
    onXChanged: rememberGeometry()
    onYChanged: rememberGeometry()
    onWidthChanged: rememberGeometry()
    onHeightChanged: rememberGeometry()
    function applyGeometry(rect) {
        var bounded = deck.policy.boundedWindowGeometry(rect, host)
        if (bounded.width <= 0 || bounded.height <= 0) return false
        x = bounded.x; y = bounded.y; width = bounded.width; height = bounded.height
        return true
    }
    onClosing: function(event) {
        if (retiring) return
        event.accepted = false
        closeWindow()
    }
    function closeWindow() {
        if (!live() || closingTabs || entry.closePending || entry.closeConsent || actions?.blocked) return
        if (tabbed && tabCount > 1) windowQueue.closeWindow()
        else command("close")
    }
    // Native focus is window-local, not another writer of sidebar selection.
    // Foreground requests/selecting a space use SessionStore explicitly; a late
    // platform activation event cannot undo a newer canonical selection.
    readonly property var page: entry && !retiring ? entry.browser : null
    readonly property bool privateMode: !!(entry && entry.descriptor.privateBrowsing)
    readonly property bool blank: !!page && !entry.initialWindowRequest && String(page.url) === "about:blank"
    readonly property bool fullscreenPage: !!page && page.fullScreenActive
    // The window and its web content have independent fullscreen states.
    // Escape from a player should leave the browser where F11 put it.
    readonly property bool windowFullscreen: !fullscreenPage && visibility === Window.FullScreen
    property int beforePageFullscreen: Window.Windowed
    property int beforeWindowFullscreen: Window.Windowed
    property string notice: ""
    property string temporaryNotice: ""
    readonly property var actions: commandSlot.item
    readonly property bool keysEnabled: !retiring && !closingTabs && !entry?.closePending
        && !entry?.closeConsent && !actions?.blocked && !strip.editing
    function alert(text) { temporaryNotice = text; alertTimer.restart() }
    function finishEditing() { navigation.hideAddress(); notice = ""; alertTimer.stop() }
    function openOffline(file) { if (actions && live()) actions.openFile(file) }
    function appHome() {
        if (!live() || fullscreenPage) return
        finishEditing()
        if (siteWindow) { openSiteHome(); return }
        if (!actions) return
        const address = deck.accountStore.browserPreferences.homePage
        if (address) navigate(address)
        else deck.navigateSession(sessionId, "about:blank")
    }
    color: theme.biblioWashTop
    Colosseum.Theme { id: theme }
    function live() {
        return !!(page && !retiring && entry.hostWindow === host && deck.hostLeaseCurrent(lease))
    }
    function command(action, value) {
        if (!live()) return false
        return deck.hostCommand(lease, action, value || "")
    }
    function openSiteHome() {
        if (!siteWindow || !live()) return
        const store = deck.accountStore
        const target = store.browserSiteWindow(store.browserGeneration, siteApp.url)
        shortcuts.expanded = false
        if (target.url) navigate(target.startUrl || target.url)
    }
    function focusContent() {
        if (!live() || actions?.blocked) return
        if (windowStart.active && windowStart.item) windowStart.item.focusAddress()
        else page.forceActiveFocus()
    }
    function editAddress(search) {
        if (!live() || fullscreenPage) return
        videoSurface.stop()
        notice = ""
        page.pageTools.closeFind(false)
        navigation.focusAddress(search)
    }
    function navigate(text) {
        if (!command("navigate", text)) {
            notice = "Enter a web address or search."
            return
        }
        notice = ""
        navigation.hideAddress()
        if (page) page.forceActiveFocus()
    }
    function newTab(text, foreground) {
        if (!live() || (tabbed && !canSwitch)) return ""
        const url = text ? deck.resolveAddress(text) : ""
        if (text && !url) { notice = "Enter a web address or search."; return "" }
        const id = deck.openWebTab(privateMode, foreground, url, entry.workspace, host)
        if (id) navigation.hideAddress()
        return id
    }
    function restoreDisplay(previous) {
        if (previous === Window.Maximized) showMaximized()
        else if (previous !== Window.FullScreen) showNormal()
    }
    function toggleWindowFullscreen() {
        if (!live() || dialogWindow || floating || !keysEnabled) return
        if (fullscreenPage) {
            page.exitPageFullscreen()
        } else if (windowFullscreen) {
            restoreDisplay(beforeWindowFullscreen)
        } else {
            beforeWindowFullscreen = visibility
            showFullScreen()
        }
    }
    onFullscreenPageChanged: {
        // A site's fullscreen control can fill the floating viewport while
        // the user continues to browse in the underlying window.
        if (!live() || floating) return
        if (fullscreenPage) {
            beforePageFullscreen = visibility
            if (visibility !== Window.FullScreen) showFullScreen()
        } else restoreDisplay(beforePageFullscreen)
    }
    Loader {
        id: commandSlot
        active: host.visible && !host.dialogWindow && !host.floating && !host.retiring
            && host.entry?.descriptor.providerId === "browser" && host.entry.hostWindow === host
        sourceComponent: FeriaWindowCommands { host: commandSlot.hostWindow }
        readonly property var hostWindow: host
    }
    FeriaMediaKeys {
        page: host.page
        floatingPlayer: videoSurface
        enabled: host.visible && host.keysEnabled && !host.dialogWindow && host.live() && !host.entry.closeConsent
        onUnavailable: host.alert("Use the player on this page.")
    }
    Timer { id: alertTimer; interval: 2600 }
    Item {
        component HostKey: Shortcut { enabled: host.keysEnabled }
        HostKey { sequences: ["Ctrl+L", "Alt+D", "F6"]; onActivated: host.editAddress(false) }
        HostKey { sequences: ["Ctrl+K", "Ctrl+E"]; onActivated: host.editAddress(true) }
        HostKey { sequences: ["Ctrl+R", "F5"]; onActivated: host.command("reload") }
        HostKey { sequence: "Alt+Left"; onActivated: host.command("back") }
        HostKey { sequence: "Alt+Right"; onActivated: host.command("forward") }
        HostKey { sequence: "Alt+Home"; onActivated: host.appHome() }
        Shortcut {
            sequence: "F11"
            autoRepeat: false
            enabled: host.keysEnabled && !host.dialogWindow && !host.floating && !!host.actions
            onActivated: host.toggleWindowFullscreen()
        }
        Shortcut {
            sequence: "Alt+Shift+Home"
            enabled: shortcuts.eligible
            autoRepeat: false
            onActivated: shortcuts.toggle()
        }
        HostKey { sequence: "Ctrl+M"; onActivated: if (host.live()) host.deck.toggleTabMute(host.sessionId) }
        HostKey {
            sequences: ["Ctrl+W", "Ctrl+F4"]
            onActivated: {
                if (strip.picking) strip.closePicked()
                else host.command("close")
            }
        }
        Shortcut {
            sequence: "Esc"
            enabled: host.canSwitch && !navigation.popupOpen && !host.page?.pageTools?.findOpen
                && !host.page?.pageMenu?.visible && (strip.picking || !!strip.dragging || host.previewing)
            autoRepeat: false
            onActivated: {
                if (strip.picking || strip.dragging) { strip.cancelDrag(); strip.clearSelection() }
                else if (host.previewing) host.closeWindow()
            }
        }
        Shortcut { sequence: "Ctrl+Alt+P"; enabled: host.floating && !host.fullscreenPage; onActivated: host.command("attach") }
        HostKey { sequence: "Ctrl+T"; onActivated: host.newTab("", true) }
        HostKey { sequence: "Ctrl+Shift+W"; onActivated: host.closeWindow() }
        component TabKey: Shortcut { enabled: host.canSwitch; autoRepeat: false }
        TabKey { sequence: "Ctrl+Shift+B"; onActivated: bookmarks.toggleBar() }
        TabKey { sequence: "Ctrl+Alt+V"; onActivated: strip.toggleVertical() }
        TabKey { sequence: "Ctrl+Tab"; onActivated: strip.cycle(1, true) }
        TabKey { sequence: "Ctrl+Shift+Tab"; onActivated: strip.cycle(-1, true) }
        TabKey { sequence: "Ctrl+PgDown"; onActivated: strip.cycle(1, false) }
        TabKey { sequence: "Ctrl+PgUp"; onActivated: strip.cycle(-1, false) }
        TabKey { sequence: "Ctrl+Shift+PgUp"; onActivated: host.deck.sessions.moveBrowser(host.sessionId, -1) }
        TabKey { sequence: "Ctrl+Shift+PgDown"; onActivated: host.deck.sessions.moveBrowser(host.sessionId, 1) }
        TabKey {
            sequence: "Ctrl+Shift+T"
            enabled: host.canSwitch && !host.privateMode
            onActivated: if (!host.deck.restoreClosedTab(host))
                host.alert("No closed tab to reopen.")
        }
        Repeater {
            model: host.tabbed ? 9 : 0
            delegate: Item {
                required property int index
                TabKey {
                    sequence: "Ctrl+" + (index + 1)
                    onActivated: {
                        const rows = strip.records
                        const row = rows[index === 8 ? rows.length - 1 : index]
                        if (row) host.selectTab(row.id)
                    }
                }
            }
        }
        HostKey { sequence: "Ctrl+N"; onActivated: if (host.live()) host.deck.openDesktopTab(host.privateMode, "", host.entry.workspace) }
        HostKey { sequence: "Ctrl+Shift+N"; onActivated: if (host.live()) host.deck.openDesktopTab(true) }
        HostKey { sequence: "Ctrl+P"; onActivated: if (host.live()) host.page.browserRequests.printPage() }
        HostKey { sequence: "Ctrl+S"; onActivated: if (host.live()) host.page.browserRequests.savePage() }
    }
    Rectangle {
        visible: strip.vertical
        x: strip.sideWidth - 1
        y: viewport.y
        height: viewport.height
        width: 1
        color: theme.edge
    }
    FeriaTabStrip {
        id: strip
        objectName: "feriaWindowTabs"
        readonly property int rowHeight: 36
        enabled: !host.closingTabs && !host.entry?.closeConsent && !host.entry?.closePending
        visible: host.tabbed && !host.previewing && !host.fullscreenPage && host.width >= 240 && host.height >= 180
        vertical: visible && preferSide
        frameWidth: host.width
        frameHeight: host.height
        x: 8
        y: vertical ? viewport.y + 6 : 5
        width: Math.max(0, (vertical ? sideWidth : host.width) - 16)
        height: vertical ? Math.max(0, viewport.height - 14) : rowHeight
        deck: host.deck
        windowHost: host
        allowHover: host.canSwitch && !navigation.popupOpen && !host.page?.pageTools?.findOpen
        onCycleRequested: id => host.selectTab(id)
        onNewRequested: host.newTab("", true)
        onMessage: text => host.alert(text)
        onEditRequested: id => {
            host.actions?.showSection("tabs")
            host.actions?.library?.showTabActions(id)
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: strip.visible && !strip.vertical ? strip.rowHeight + 5 : 0
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            enabled: !host.closingTabs && !host.entry?.closeConsent && !host.entry?.closePending
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.preferredHeight: host.floating || host.compactSite ? 42 : 50
            visible: !host.fullscreenPage
            spacing: 8
            FeriaBrowserToolbar {
                id: navigation
                visible: !host.floating || addressOpen
                commands: host.tabbed ? host.actions?.commands || null : null
                objectName: "feriaWindowToolbar"
                compact: host.previewing && host.width < 550
                siteWindowMode: host.compactSite || (host.previewing && host.width < 470)
                Layout.preferredWidth: host.previewing && siteWindowMode ? 32 : implicitWidth
                showHome: host.siteWindow || !!host.actions
                onHomeRequested: host.appHome()
                deck: host.deck
                sourceEntry: host.entry
                sourceBrowser: host.page
                sourceId: host.sessionId
                addressDock: addressDisplay
                accountStore: host.deck.accountStore
                currentUrl: host.page && !host.blank ? String(host.page.url) : ""
                canGoBack: !!host.page && host.page.navCanGoBack
                canGoForward: !!host.page && host.page.navCanGoForward
                loading: !!host.page && host.page.loading
                browserReady: !!host.page && host.page.ready
                onBackRequested: host.command("back")
                onForwardRequested: host.command("forward")
                onReloadRequested: host.command(loading ? "stop" : "reload")
                onEditingCancelled: host.focusContent()
                onAddressEditingStarted: videoSurface.stop()
                onAddressAccepted: text => host.navigate(text)
                onNewTabRequested: (text, foreground) => host.newTab(text, foreground)
                onTabRequested: id => { if (host.live()) host.deck.presentTab(id) }
                onFindRequested: if (host.live()) host.page.pageTools.openFind()
            }
            FeriaPageToolButton {
                objectName: "feriaWindowSiteActions"
                visible: host.compactSite
                enabled: shortcuts.eligible
                iconSource: "../../assets/icons/lucide/chevron-right.svg"
                iconRotation: shortcuts.expanded ? -90 : 90
                helpText: "Site shortcuts and window start (Alt+Shift+Home)"
                onClicked: shortcuts.toggle()
            }
            FeriaPageToolButton {
                objectName: "feriaFloatingVideoPlay"
                visible: host.videoFocused
                enabled: videoSurface.ready && !videoSurface.acting
                iconSource: videoSurface.playing ? "../../assets/icons/lucide/pause.svg" : "../../assets/icons/lucide/play.svg"
                helpText: videoSurface.playing ? "Pause (Space)" : "Play (Space)"
                onClicked: videoSurface.toggle()
            }
            FeriaPageToolButton {
                objectName: "feriaWindowMute"
                visible: (host.floating || (host.compactSite && host.width >= 440)) && !!host.page
                iconSource: host.page && host.page.audioMuted
                    ? "../../assets/icons/lucide/volume-x.svg" : "../../assets/icons/lucide/volume-2.svg"
                helpText: host.page && host.page.audioMuted ? "Unmute tab" : "Mute tab"
                onClicked: if (host.live()) host.deck.toggleTabMute(host.sessionId)
            }
            FeriaPageToolButton {
                objectName: "feriaWindowSite"
                readonly property bool unencrypted: String(host.page?.siteOrigin || "").startsWith("http://")
                visible: !!host.actions && !host.blank
                enabled: !!host.actions?.available && !!host.page?.siteOrigin
                iconSource: unencrypted ? "../../assets/icons/lucide/triangle-alert.svg" : "../../assets/icons/lucide/info.svg"
                helpText: (unencrypted ? "Unencrypted HTTP · " : "") + "Site information and permissions"
                onClicked: host.actions.showSite()
            }
            AccountUi.AccountButton {
                id: addressDisplay
                objectName: "feriaWindowAddress"
                implicitWidth: 160
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                text: host.videoFocused && host.page ? (host.privateMode ? "Private  ·  " : "") + host.page.siteOrigin
                    : host.compactSite ? host.siteApp.origin
                    : (host.privateMode ? "Private  ·  " : "") + (navigation.currentUrl || "Search or enter address")
                variant: host.compactSite ? "link" : "secondary"
                Accessible.description: host.compactSite ? "Show the full site address" : "Edit address"
                Accessible.name: windowLabel.safeCaption
                ToolTip.visible: hovered
                ToolTip.delay: 550
                ToolTip.text: windowLabel.hint
                onClicked: host.editAddress(false)
                ContextMenu.onRequested: point => navigation.addressContext(point.x, point.y)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                        event.accepted = true
                        navigation.addressContext(12, height)
                    }
                }
                contentItem: FeriaAddressLabel {
                    id: windowLabel
                    objectName: "feriaWindowAddressLabel"
                    caption: addressDisplay.text
                    origin: host.blank ? "" : host.page?.siteOrigin || ""
                    prefix: host.privateMode ? "Private  ·  " : ""
                    privateMode: host.privateMode
                }
            }
            FeriaPageToolButton {
                objectName: "feriaWindowBookmark"
                visible: !!host.actions && !host.compactSite && !host.blank && host.width >= 720
                enabled: !!host.actions?.available && !!host.page?.siteOrigin
                readonly property bool saved: {
                    if (!visible || !host.deck?.accountStore) return false
                    host.deck.accountStore.browserBookmarks
                    return host.deck.accountStore.isBrowserBookmarked(navigation.currentUrl)
                }
                iconSource: saved ? "../../assets/icons/lucide/bookmark-check.svg" : "../../assets/icons/lucide/bookmark-plus.svg"
                helpText: saved ? "Edit bookmark (Ctrl+D)" : "Bookmark this page (Ctrl+D)"
                onClicked: host.actions.showSection("bookmark")
            }
            FeriaPageToolButton {
                objectName: "feriaWindowExitFullscreen"
                visible: host.windowFullscreen && !!host.actions
                enabled: host.keysEnabled
                iconSource: "../../assets/icons/lucide/minimize.svg"
                helpText: "Exit fullscreen (F11)"
                onClicked: host.toggleWindowFullscreen()
            }
            FeriaPageToolButton {
                objectName: "feriaWindowMenu"
                visible: !!host.actions
                enabled: !!host.actions?.available
                iconSource: "../../assets/icons/lucide/sliders-horizontal.svg"
                helpText: "Browser menu (Alt+F)"
                onClicked: host.actions.showSection("tabs")
            }
            AccountUi.AccountButton {
                objectName: "feriaFloatingVideoShowPage"
                text: "Page"
                Accessible.name: "Show the whole tab (Escape)"
                implicitWidth: contentItem.implicitWidth + 22
                implicitHeight: 32
                visible: host.videoFocused
                onClicked: videoSurface.stop()
            }
            AccountUi.AccountButton {
                objectName: "feriaWindowReturn"
                text: host.previewing ? (host.width < 400 ? "Keep" : "Keep tab") : host.floating ? "Return" : host.siteWindow ? "Open in tab" : "Return to Feria"
                Accessible.name: host.previewing ? "Keep tab" : text
                ToolTip.visible: hovered && host.previewing
                ToolTip.text: "Keep this page as a tab. Escape closes the preview."
                enabled: !host.previewing || host.canSwitch
                implicitWidth: contentItem.implicitWidth + 24
                implicitHeight: 34
                visible: !host.dialogWindow && (host.floating || host.previewing || host.width >= 500)
                onClicked: {
                    if (!host.previewing) host.command("attach")
                    else if (!host.deck.keepPreview(host.lease)) host.alert("Finish the action in the other window first.")
                }
            }
        }
        Loader {
            id: shortcuts
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 4
            Layout.bottomMargin: 10
            property bool expanded: false
            readonly property bool eligible: !!(host.compactSite && host.keysEnabled && host.actions?.available
                && host.width >= 320 && host.height >= 290 && !host.page.pageTools.findOpen)
            onEligibleChanged: if (!eligible) expanded = false
            active: eligible && expanded
            visible: active
            function toggle() {
                expanded = !expanded
                if (!expanded) host.focusContent()
            }
            Connections {
                target: shortcuts.active ? host.page : null
                function onUrlChanged() { shortcuts.expanded = false }
                function onJavascriptEpochChanged() { shortcuts.expanded = false }
            }
            sourceComponent: FeriaSiteActions {
                host: commandSlot.hostWindow
                onDismiss: shortcuts.toggle()
            }
        }
        FeriaScreenNotice {
            strip: host.tabStrip
            Layout.fillWidth: true
            Layout.minimumWidth: 0
        }
        FeriaBookmarksBar {
            id: bookmarks
            objectName: "feriaWindowBookmarks"
            sourceEntry: host.entry
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: 36
            Layout.maximumHeight: 36
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            visible: shown && host.tabbed && !host.previewing && !host.fullscreenPage && host.width >= 360 && host.height >= 280
            enabled: host.canSwitch
            accountStore: host.tabbed ? host.deck.accountStore : null
            onMessage: text => host.alert(text)
            onOpenRequested: (url, newTab) => {
                if (newTab) host.newTab(url, false)
                else host.navigate(url)
            }
            onLibraryRequested: host.actions?.showSection("bookmarks")
            onReadingListRequested: host.actions?.showSection("reading")
            onEditRequested: row => host.actions?.editBookmark(row)
        }
        Text {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            visible: !!text && !host.fullscreenPage
            text: alertTimer.running ? host.temporaryNotice
                : host.notice || (host.entry ? host.entry.errorText : "")
            textFormat: Text.PlainText
            font.family: theme.ui
            font.pixelSize: 12
            color: theme.gold
            wrapMode: Text.WordWrap
        }
        Item {
            id: viewport
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: strip.vertical ? strip.sideWidth : 0
            FeriaFloatingVideo {
                id: videoSurface
                hostWindow: host
                seekFocused: floatingTimeline.seekFocused
                anchors.fill: parent
            }
            Loader {
                id: windowStart
                active: host.blank && host.tabbed && !host.fullscreenPage
                enabled: host.canSwitch
                anchors.fill: parent
                z: 10
                sourceComponent: FeriaStartPage {
                    objectName: "feriaWindowStartPage"
                    toolbar: navigation
                    onOpenRequested: (url, newTab) => {
                        if (newTab) host.newTab(url, false)
                        else host.navigate(url)
                    }
                    onMessage: text => host.alert(text)
                    onSectionRequested: name => host.actions?.showSection(name)
                    onEditRequested: row => host.actions?.editBookmark(row)
                }
            }
            Rectangle {
                anchors.fill: parent
                z: 10
                visible: host.blank && !windowStart.active
                color: theme.biblioWashTop
                Text {
                    anchors.centerIn: parent
                    text: host.privateMode ? "Private window" : "Feria"
                    color: host.privateMode ? theme.gold : theme.ink
                    font.family: theme.display
                    font.pixelSize: 32
                }
                TapHandler { onTapped: host.editAddress(false) }
            }
            FeriaFindBar {
                id: windowFind
                parent: viewport
                tools: host.page && host.page.Window.window === host ? host.page.pageTools : null
                backdrop: null
                x: Math.max(8, viewport.width - width - 16)
                y: 8
                width: Math.min(382, Math.max(0, viewport.width - 16))
            }
        }
        RowLayout {
            visible: host.videoReady
            Layout.fillWidth: true
            Layout.leftMargin: 10
            Layout.rightMargin: 10
            Layout.preferredHeight: 42
            spacing: 12
            FeriaMediaTimeline {
                id: floatingTimeline
                Layout.fillWidth: true
                namePrefix: "feriaFloatingVideo"
                colors: theme
                sample: videoSurface.frame
                onCommand: (action, value) => videoSurface.send(action, value)
            }
            FeriaMediaVolume {
                namePrefix: "feriaFloatingVideo"
                colors: theme
                level: videoSurface.frame?.volume ?? 0
                onStep: direction => videoSurface.send("volumeStep", direction)
            }
        }
    }
}
