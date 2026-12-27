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
            const store = host.deck.accountStore
            host.siteApp = store.browserSiteWindow(store.browserGeneration, host.siteApp.url)
        }
    }
    property bool retiring: false
    property var lease: null
    readonly property var entry: { deck.presentationRevision; return deck.entries[sessionId] || null }
    readonly property alias viewport: videoSurface.viewport
    readonly property alias videoFocused: videoSurface.active
    readonly property alias videoReady: videoSurface.ready
    function focusVideo(target) {
        if (!videoSurface.begin(target)) notice = videoSurface.fallback
    }
    readonly property alias findPanel: windowFind
    objectName: "feriaDesktopHost"
    title: compactSite ? siteApp.origin + (siteApp.title ? "  ·  " + siteApp.title : "") + "  ·  Feria"
        : (privateMode ? "Private  ·  " : "") + (page && page.title || "Feria")
    transientParent: dialogWindow ? deck.Window.window : null
    flags: dialogWindow ? Qt.Dialog : floating ? Qt.Window | Qt.WindowStaysOnTopHint : Qt.Window
    width: 900; height: 700
    function applyGeometry(rect) {
        var bounded = deck.policy.boundedWindowGeometry(rect, host)
        if (bounded.width <= 0 || bounded.height <= 0) return false
        x = bounded.x; y = bounded.y; width = bounded.width; height = bounded.height
        return true
    }
    onClosing: function(event) {
        if (retiring) return
        event.accepted = false
        deck.hostCommand(lease, "close", "")
    }
    // Native focus is window-local, not another writer of sidebar selection.
    // Foreground requests/selecting a space use SessionStore explicitly; a late
    // platform activation event cannot undo a newer canonical selection.
    readonly property var page: entry && !retiring ? entry.browser : null
    readonly property bool privateMode: !!(entry && entry.descriptor.privateBrowsing)
    readonly property bool blank: !!page && !entry.initialWindowRequest && String(page.url) === "about:blank"
    readonly property bool fullscreenPage: !!page && page.fullScreenActive
    property bool previouslyMaximized: false
    property string notice: ""
    property string temporaryNotice: ""
    readonly property var actions: commandSlot.item
    readonly property bool keysEnabled: !retiring && !actions?.blocked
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
        if (target.url) navigate(target.url)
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
        if (!live()) return
        const url = text ? deck.resolveAddress(text) : ""
        if (text && !url) { notice = "Enter a web address or search."; return }
        if (deck.openWebTab(privateMode, foreground, url, entry.workspace)) navigation.hideAddress()
    }
    onFullscreenPageChanged: {
        // A site's fullscreen control can fill the floating viewport while
        // the user continues to browse in the underlying window.
        if (!live() || floating) return
        if (fullscreenPage) {
            previouslyMaximized = visibility === Window.Maximized
            showFullScreen()
        } else if (previouslyMaximized) showMaximized()
        else showNormal()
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
        HostKey { sequence: "Ctrl+M"; onActivated: if (host.live()) host.deck.toggleTabMute(host.sessionId) }
        HostKey { sequences: ["Ctrl+W", "Ctrl+F4"]; onActivated: host.command("close") }
        Shortcut { sequence: "Ctrl+Alt+P"; enabled: host.floating && !host.fullscreenPage; onActivated: host.command("attach") }
        HostKey { sequence: "Ctrl+T"; onActivated: host.newTab("", true) }
        HostKey { sequence: "Ctrl+N"; onActivated: if (host.live()) host.deck.openDesktopTab(host.privateMode) }
        HostKey { sequence: "Ctrl+Shift+N"; onActivated: if (host.live()) host.deck.openDesktopTab(true) }
        HostKey { sequence: "Ctrl+P"; onActivated: if (host.live()) host.page.browserRequests.printPage() }
        HostKey { sequence: "Ctrl+S"; onActivated: if (host.live()) host.page.browserRequests.savePage() }
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.preferredHeight: host.floating || host.compactSite ? 42 : 50
            visible: !host.fullscreenPage
            spacing: 8
            FeriaBrowserToolbar {
                id: navigation
                visible: !host.floating || addressOpen
                objectName: "feriaWindowToolbar"
                siteWindowMode: host.compactSite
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
                onEditingCancelled: if (host.page) host.page.forceActiveFocus()
                onAddressEditingStarted: videoSurface.stop()
                onAddressAccepted: text => host.navigate(text)
                onNewTabRequested: (text, foreground) => host.newTab(text, foreground)
                onTabRequested: id => { if (host.live()) host.deck.presentTab(id) }
                onFindRequested: if (host.live()) host.page.pageTools.openFind()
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
                visible: (host.floating || host.compactSite) && !!host.page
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
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 34
                text: host.videoFocused && host.page ? (host.privateMode ? "Private  ·  " : "") + host.page.siteOrigin
                    : host.compactSite ? host.siteApp.origin
                    : (host.privateMode ? "Private  ·  " : "") + (navigation.currentUrl || "Search or enter address")
                variant: host.compactSite ? "link" : "secondary"
                Accessible.description: host.compactSite ? "Show the full site address" : "Edit address"
                Accessible.name: text
                onClicked: host.editAddress(false)
                ContextMenu.onRequested: point => navigation.addressContext(point.x, point.y)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                        event.accepted = true
                        navigation.addressContext(12, height)
                    }
                }
                contentItem: Text {
                    text: addressDisplay.text
                    textFormat: Text.PlainText
                    color: host.privateMode ? theme.gold : theme.ink
                    font.family: theme.ui
                    font.pixelSize: 13
                    leftPadding: 12; rightPadding: 12
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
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
                text: host.floating ? "Return" : host.siteWindow ? "Open in tab" : "Return to Feria"
                Accessible.name: "Return to Feria"
                implicitWidth: contentItem.implicitWidth + 24
                implicitHeight: 34
                visible: !host.dialogWindow && (host.floating || host.width >= 500)
                onClicked: host.command("attach")
            }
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
            FeriaFloatingVideo {
                id: videoSurface
                hostWindow: host
                anchors.fill: parent
            }
            Rectangle {
                anchors.fill: parent
                z: 10
                visible: host.blank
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
    }
}
