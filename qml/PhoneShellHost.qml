// PhoneShellHost.qml — Android phone/tablet/TV shell seam extracted from Main.qml (A02).
// Hosts the desktop `--phone-shell` and `--tv-shell` developer switches too,
// keeping Main.qml to one-line hooks per seam.
import QtQuick
import QtQuick.Window
import QtCore
import "PhonePreview.js" as PhonePreview

Item {
    id: host
    objectName: "phoneShellHost"
    anchors.fill: parent
    z: 55

    required property Window window
    required property Item worldStack
    required property Item topbar
    required property Flickable page
    required property Item contentCol
    required property Loader downloadsLayer
    required property Loader extensionsLayer
    required property Loader historyStatsLayer
    required property Loader syncCenterLayer
    required property Item stremioPanel
    required property Item accountFlyout
    required property Item wall
    required property QtObject escapeCommand
    property bool fullWindowPageOpen: false
    property real desktopDockInset: 0
    property QtObject previewScreenshot: null
    property QtObject previewVideoRecorder: null

    readonly property bool televisionMode: tvShellArg || (typeof PlatformRuntime !== "undefined"
        && PlatformRuntime && PlatformRuntime["androidTelevision"] === true)

    // Developer switches simulate Android presentation/input in a plain desktop window.
    // `--phone-shell` accepts an optional size; `--tv-shell` uses a landscape viewport.
    // Android readers, playback and IME behaviour still require a real device.
    property var launchArguments: Qt.application.arguments
    readonly property bool nativeAndroid: Qt.platform.os === "android"
    readonly property bool tvShellArg: {
        if (host.nativeAndroid) return false
        const args = host.launchArguments
        for (let i = 1; i < args.length; ++i)
            if (String(args[i]) === "--tv-shell") return true
        return false
    }
    readonly property var preview: PhonePreview.parse(tvShellArg ? [] : launchArguments, Qt.platform.os)
    readonly property string phoneShellArg: {
        var args = host.launchArguments
        for (var i = 2; i < args.length; ++i)
            if (String(args[i]).indexOf("--phone-shell") === 0) return String(args[i])
        return ""
    }
    // Existing shared callers use androidHost for Android composition/touch metrics.
    // Keep nativeAndroid separate for any path that actually requires Android.
    property bool androidHost: nativeAndroid || tvShellArg || preview.enabled || phoneShellArg.length > 0
    readonly property alias desktopPresentation: adaptive.desktopPresentation
    readonly property bool phonePresentation: host.androidHost && !host.desktopPresentation
    AdaptiveLayout {
        id: adaptive
        viewportWidth: Math.max(0, (host.window ? host.window.width : 0) - host.wideWorldNavigationLeftInset)
    }

    Binding {
        target: adaptive
        property: "desktopPresentation"
        value: host.window ? host.window.desktopPresentation !== false : true
        when: host.window !== null
    }

    // Legacy phone presentation resumes its last world, Theatre the first time.
    // Desktop presentation starts on Home, including on an actual Android host.
    Settings {
        id: androidShellSettings
        category: "androidShell"
        property string lastWorld: ""
    }

    // Slice S3: the Profile tab is a plain list of doors to pages the app already has.
    readonly property var profileRows: [
        // The same doors the desktop has, under the names the app already uses for them
        // (Hemanth, 2026-10-10): the account page, Your Colosseum, trackers, and Stremio.
        { key: "collections", label: "Your Collections", note: "Titles you keep together" },
        { key: "downloads",  label: "Downloads",      note: "Everything saved on this device" },
        { key: "extensions", label: "Extensions",     note: "Add-ons and sources for every world" },
        { key: "colosseum",  label: "Your Colosseum", note: "History, highlights and stats" },
        { key: "trackers",   label: "Trackers",       note: "Connections to other libraries" },
        { key: "stremio",    label: "Stremio",        note: "Bring your Stremio library across" },
        { key: "wallpaper",  label: "Wallpaper",      note: "Change the background" },
        { key: "account",    label: "Account",        note: "Sign in, devices and security" }
    ]

    readonly property bool profileActive: profileLayer.active
    readonly property bool phoneImeVisible: host.androidHost && Qt.inputMethod.visible
    readonly property bool phoneWorldNavigationVisible:
        host.phonePresentation && host.window && host.window.width < 840
        && !host.window.immersiveSurfaceOpen && !host.phoneImeVisible && !host.fullWindowPageOpen
    readonly property bool wideWorldNavigationVisible:
        host.phonePresentation && host.window && host.window.width >= 840
        && !host.window.immersiveSurfaceOpen && !host.phoneImeVisible && !host.fullWindowPageOpen
    readonly property real wideWorldNavigationLeftInset:
        host.wideWorldNavigationVisible ? wideWorldRail.width : 0
    readonly property real contentBottomInset:
        phoneWorldTabs.visible ? phoneWorldTabs.height : host.desktopDockInset

    readonly property var openMediaNameFilters: Qt.platform.os === "android" ? ["All files (*)"] : [
        "Media files (*.cbz *.cbr *.epub *.mp4 *.mkv *.avi *.mov *.webm *.m4v *.mp3 *.m4a *.m4b *.aac *.flac *.wav *.ogg *.oga *.opus *.wma *.aiff *.aif *.alac)",
        "Comics (*.cbz *.cbr)",
        "Books (*.epub)",
        "Video (*.mp4 *.mkv *.avi *.mov *.webm *.m4v)",
        "Audio (*.mp3 *.m4a *.m4b *.aac *.flac *.wav *.ogg *.oga *.opus *.wma *.aiff *.aif *.alac)",
        "All files (*)"
    ]

    function openProfilePage() { profileLayer.active = true }
    function closeProfilePage() { profileLayer.active = false }
    // leaving the Profile tab for a world closes the list and whichever of its pages is open
    function closeProfileStack() {
        profileLayer.active = false
        if (host.downloadsLayer.active) host.window.closeDownloadsPage()
        if (host.extensionsLayer.active) host.window.closeExtensionsPage()
        if (host.historyStatsLayer.active) host.window.closeHistoryStatsPage()
        if (host.syncCenterLayer.active) host.window.closeSyncCenterPage()
        host.stremioPanel.shown = false
        if (host.accountFlyout.visible) host.accountFlyout.close()
    }
    function openProfileRow(key) {
        switch (key) {
        case "collections": host.window.openNamedCollectionsPage(); return
        case "downloads":  host.window.openDownloadsPage(); return
        case "extensions": host.window.openExtensionsPage(); return
        case "colosseum":  host.window.openHistoryStatsPage(); return
        case "trackers":   host.window.openSyncCenterPage(); return
        case "stremio":    host.window.openStremioSyncPanel(); return
        case "wallpaper":  host.window.openWallpaperSearch(); return
        // the account door the top bar's pill opens: signed out it offers Sign in
        case "account":    host.accountFlyout.toggleAt(host.window.width - 16, 76); return
        }
    }
    function openPreviewStartPage() {
        return PhonePreview.openStartPage(host.window, host.preview.startPage)
    }
    function enterAndroidStartWorld() {
        if (!host.phonePresentation || host.worldStack.current !== "") return
        if (typeof DevOpenWorld !== "undefined" && ["home", "universes"].includes(String(DevOpenWorld).toLowerCase())) return
        var want = androidShellSettings.lastWorld
        if (want === "Universes") want = "Home"
        var known = false
        for (var i = 0; i < host.window.worldDefinitions.length; ++i)
            if (host.window.worldDefinitions[i].name === want) { known = true; break }
        host.window.openWorld(known ? want : "Theatre")
    }
    function recordWorldOpened(medium) {
        if (host.androidHost) androidShellSettings.lastWorld = medium
    }
    function initializeWindow(windowModeObj) {
        if (host.preview.enabled) {
            // Keep the native title bar for moving the window, but omit maximize.
            let flags = Qt.Window | Qt.CustomizeWindowHint | Qt.WindowTitleHint
                        | Qt.WindowSystemMenuHint | Qt.WindowMinimizeButtonHint | Qt.WindowCloseButtonHint
            if (Qt.platform.os === "windows")
                flags |= Qt.MSWindowsFixedSizeDialogHint
            host.window.flags = flags
            // Apply the same bounds to every new window, including on live reload.
            host.window.minimumWidth = host.window.maximumWidth = host.preview.width
            host.window.minimumHeight = host.window.maximumHeight = host.preview.height
            host.window.width = host.preview.width
            host.window.height = host.preview.height
            host.window.showNormal()
            return true
        }
        if (host.tvShellArg || host.phoneShellArg.length > 0) {
            var shellSize = host.tvShellArg ? "1280x720" : (host.phoneShellArg.split("=")[1] || "412x700")
            host.window.flags = Qt.Window
            host.window.width = parseInt(shellSize.split("x")[0]) || 412
            host.window.height = parseInt(shellSize.split("x")[1]) || 700
            host.window.show()
            return true
        }
        return false
    }
    function attachHostedItem(item) {
        if (item && item.contentBottomInset !== undefined)
            item.contentBottomInset = Qt.binding(function() { return host.contentBottomInset })
        if (item && host.tvShellArg) {
            // WorldPage normally gets its Android metrics from Qt.platform.os.
            const shell = item.browseShell || item
            if (shell instanceof WorldPage)
                shell.androidHost = Qt.binding(function() { return host.androidHost })
        }
    }

    // The shortcuts belong to the shell so each reloaded window registers them again.
    Shortcut {
        objectName: "phonePreviewScreenshotShortcut"
        sequence: "Ctrl+Shift+S"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: host.preview.enabled && host.previewScreenshot !== null
        onActivated: host.previewScreenshot.capture(host.window, host.window.runtimeCaptureContext())
    }
    Shortcut {
        objectName: "phonePreviewRecorderShortcut"
        sequence: "Ctrl+Shift+R"
        context: Qt.ApplicationShortcut
        autoRepeat: false
        enabled: host.preview.enabled && host.previewVideoRecorder !== null
        onActivated: {
            const recorder = host.previewVideoRecorder
            if (recorder.busy && !recorder.recording) return
            const context = host.window.runtimeCaptureContext()
            if (recorder.recording || recorder.showOnDock) {
                recorder.toggle(host.window, context)
                return
            }
            // Only toggle() opts into the native clipboard copy on save, but it
            // checks showOnDock when starting. The preview dock stays gated off.
            recorder.showOnDock = true
            try {
                recorder.toggle(host.window, context)
            } finally {
                recorder.showOnDock = false
            }
        }
    }

    // The native Runtime owns Android Back. Keep this fallback only for a shell
    // fixture without that native bridge, preventing a parallel Shortcut delivery.
    Shortcut {
        sequence: "Back"
        enabled: host.androidHost && !host.preview.enabled && !(typeof PlatformRuntime !== "undefined"
                                      && PlatformRuntime && PlatformRuntime.systemBackAvailable === true)
        onActivated: host.escapeCommand.invoke("androidBack")
    }

    // A Back press nothing claimed reaches Qt as a request to close this window, and the app
    // exits (seen on the Nokia, 2026-10-10: Back while a book was still loading, Android's exit
    // record EXIT_SELF). On Android that request is treated as Back; the app never quits on it.
    Connections {
        target: host.window
        function onClosing(close) {
            if (!host.nativeAndroid) return
            close.accepted = false
            host.escapeCommand.invoke("androidClose")
        }
    }

    // Phone-only geometry overrides; Android platform behaviour is independent of these bindings.
    Binding {
        target: host.topbar
        property: "x"
        value: host.wideWorldNavigationLeftInset + adaptive.pageMargin
        when: host.phonePresentation
    }
    Binding {
        target: host.topbar
        property: "y"
        value: adaptive.topInset
        when: host.phonePresentation
    }
    Binding {
        target: host.topbar
        property: "width"
        value: (host.window ? host.window.width : 0) - host.wideWorldNavigationLeftInset - adaptive.pageMargin * 2
        when: host.phonePresentation
    }
    Binding {
        target: host.page
        property: "y"
        value: host.topbar.y + host.topbar.height + (host.televisionMode ? 18 : (adaptive.compactChrome ? 8 : 10))
        when: host.phonePresentation || (host.televisionMode && !host.desktopPresentation)
    }
    Binding {
        target: host.contentCol
        property: "x"
        value: adaptive.pageMargin
        when: host.phonePresentation
    }
    Binding {
        target: host.contentCol
        property: "width"
        value: host.page.width - adaptive.pageMargin * 2
        when: host.phonePresentation
    }
    Binding {
        target: host.contentCol
        property: "spacing"
        value: adaptive.homeSectionSpacing
        when: host.phonePresentation
    }
    // ---- Profile tab (Android shell, Slice S3): the list of doors. Its pages (z 56) open over it,
    // so closing one returns to the list. Above every browse/detail page, below the taskbar pages.
    Loader {
        id: profileLayer
        objectName: "profileLayer"
        anchors.fill: parent
        anchors.leftMargin: host.wideWorldNavigationLeftInset
        active: false
        visible: active
        source: "PhoneProfilePage.qml"
        onLoaded: {
            item.rows = Qt.binding(function() { return host.profileRows })
            item.contentBottomInset = Qt.binding(function() { return host.contentBottomInset })
            item.rowRequested.connect(host.openProfileRow)
        }
    }

    // Android phone shell. S1-B owns the opaque bar/inset; S1-C suppresses that browsing
    // chrome whenever the existing immersive-surface authority owns the whole canvas.
    PhoneWorldTabBar {
        id: phoneWorldTabs
        objectName: "phoneWorldTabBar"
        z: 2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        worlds: host.window ? host.window.worldDefinitions : []
        activeTab: profileLayer.active ? "Profile" : (host.worldStack.current || "Home")
        visible: host.phoneWorldNavigationVisible
        onWorldRequested: (world) => {
            host.closeProfileStack()
            host.window.openWorld(world)
        }
        onProfileRequested: host.openProfilePage()
    }

    // Wide Android shell (landscape tablets / open foldables). It uses the exact same
    // registry and route handlers as the narrow bar; rotation merely changes which shell
    // presentation is visible at the 840 dp breakpoint.
    WideWorldRail {
        id: wideWorldRail
        z: 2
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        worlds: host.window ? host.window.worldDefinitions : []
        activeTab: profileLayer.active ? "Profile" : (host.worldStack.current || "Home")
        visible: host.wideWorldNavigationVisible
        onWorldRequested: (world) => {
            host.closeProfileStack()
            host.window.openWorld(world)
        }
        onProfileRequested: host.openProfilePage()
    }
}
