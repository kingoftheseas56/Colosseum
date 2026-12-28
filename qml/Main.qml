// Colosseum — HOME (v1, on the proven spine)
// Fullscreen-exclusive frameless OS surface: persistent wallpaper + frosted-glass chrome.
//   Top bar -> universal Continue -> per-medium widgets.
// Glass = proven material (see Glass.qml).
// Run:  C:/Qt/6.11.1/mingw_64/bin/qml.exe qml/Main.qml      (Esc / Ctrl+Q to quit)

import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls
import QtCore
import QtQuick.Dialogs
import "account"
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences
import "Catalog.js" as Catalog
import "TheatreApi.js" as TheatreApi
import "ContinueVideoPresentation.js" as VideoPresentation
import "UniverseExtApi.js" as UniverseApi
import "UniverseContentApi.js" as UniverseContent
import "UniverseAudio.js" as UniverseAudio
import "Universes.js" as UniverseCanon
import "ExtensionsCatalog.js" as ExtCatalog
import "LocgApi.js" as Locg
import "ComicsApi.js" as GcApi
import "ComicsDb.js" as ComicsDb
import "CatalogDelivery.js" as CatalogDelivery
import "ComicResolve.js" as Resolve
import "AddonClient.js" as AddonClient
import "Subtitles.js" as Subtitles
import "Torrentio.js" as Torrentio
import "EpisodeBrowser.js" as EpisodeBrowser
import "DirectSourcePolicy.js" as DirectSourcePolicy
import "BiblioApi.js" as BiblioApi
import "AudiobookShelfApi.js" as AudiobookShelfApi
import "AudiobookBridgeData.js" as AudiobookBridge
import "CollectionBackfill.js" as CollectionBackfill
import "WarmingQueue.js" as Warming
import "lanista/Account.js" as LanistaAccount
import "lanista/Personal.js" as LanistaPersonal
import "lanista/Progress.js" as LanistaProgress
import "lanista/Audiobooks.js" as LanistaAudiobooks
import "lanista/Biblio.js" as LanistaBiblio
import "lanista/Downloads.js" as LanistaDownloads
import "lanista/Settings.js" as LanistaSettings
import "lanista/Shell.js" as LanistaShell
import "lanista/Tankoban.js" as LanistaTankoban
import "lanista/Theatre.js" as LanistaTheatre
import "lanista/Universes.js" as LanistaUniverses
import "lanista/Vault.js" as LanistaVault
import "lanista/Video.js" as LanistaVideo
import "lanista/Vinyl.js" as LanistaVinyl
import "ShellBackPolicy.js" as ShellBackPolicy
import "SystemFocusContainment.js" as FocusContainment
import "WallpaperApi.js" as Wallpapers

Window {
    id: win
    // Hidden until the native WindowModeStore chooses the startup presentation
    // (fullscreen by default; developer-windowed if that was the last stable mode).
    visible: false
    flags: Qt.Window | Qt.FramelessWindowHint
    // Request an alpha-capable Qt surface before the Android window is created.
    // Keep the original opaque shell colour in the scene when no native video is showing.
    color: Qt.platform.os === "android" ? "transparent" : "#05060a"
    readonly property bool nativeVideoPresenting: Qt.platform.os === "android" && win.playerOpen
        && playerLayer.item?.nativeVideoPresenting === true
    onNativeVideoPresentingChanged: {
        // Order matters: the live page must never inherit a hidden parent during a switch.
        if (win.nativeVideoPresenting) {
            playerLayer.parent = nativePlayerSlot
            dockScene.visible = false
        } else {
            dockScene.visible = true
            playerLayer.parent = dockScene
        }
    }
    Rectangle {
        objectName: "androidShellClearColor"
        anchors.fill: parent
        z: -1000000
        color: "#05060a"
        visible: Qt.platform.os === "android" && !win.nativeVideoPresenting
    }
    title: "Colosseum"
    objectName: "colosseumMainWindow"
    property bool applicationQuitPending: false
    property bool applicationQuitReady: false
    property bool applicationQuitWaitingForRecording: false
    property string applicationQuitError: ""

    function completeApplicationQuit() {
        if (!applicationQuitPending || applicationQuitReady) return
        if (win.dockVideoRecorder && win.dockVideoRecorder.busy) {
            applicationQuitWaitingForRecording = true
            win.dockVideoRecorder.stop()
            return
        }
        applicationQuitReady = true
        console.info("[quit] Feria drained")
        Qt.callLater(function() {
            if (win.nativePlayerControlsActive && playerLayer.item) {
                // Retire mpv while the host window and event loop are still alive.
                playerLayer.item.stop()
                playerLayer.active = false
                Qt.callLater(function() { Qt.quit() })
            } else {
                Qt.quit()
            }
        })
    }
    function failApplicationQuit(reason) {
        if (!applicationQuitPending) return
        applicationQuitPending = false
        applicationQuitError = reason
        console.warn("[quit] Waiting for Feria: " + reason)
    }
    function requestApplicationQuit() {
        if (win.guardNamedCollectionsNavigation(function() { win.requestApplicationQuit() })) return

        if (applicationQuitPending) return
        applicationQuitPending = true
        applicationQuitError = ""
        // Android never loads the browser deck. Do not instantiate it just to quit.
        if (!feriaAvailable || !feriaSessionDeck.item) {
            completeApplicationQuit()
            return
        }
        // Keep the event loop alive until Feria retires its views, then profiles.
        console.info("[quit] Closing Feria sessions")
        feriaSessionDeck.item.startQuiescence(true)
    }
    onClosing: function(event) {
        if (applicationQuitReady) return
        event.accepted = false
        win.requestApplicationQuit()
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: quitErrorText.implicitHeight + 24
        z: 1000
        color: "#321e25"
        visible: win.applicationQuitError.length > 0
        Text {
            id: quitErrorText
            anchors.centerIn: parent
            width: parent.width - 32
            wrapMode: Text.WordWrap
            color: "#fff2ee"
            text: "Feria is still closing a browser page. Wait a moment, then try quitting again."
        }
    }

    property string currentSurface: "Home"
    property bool runtimeMarketingCapture: false
    onCurrentSurfaceChanged: recordRuntime("navigation",
        { action: "surfaceChanged", world: runtimeWorld(), surface: currentSurface })
    function runtimeWorld() {
        return typeof worldStack !== "undefined" && worldStack && worldStack.current
            ? String(worldStack.current) : "Home"
    }
    function recordRuntime(kind, fields) {
        if (typeof RuntimeDiary !== "undefined" && RuntimeDiary)
            RuntimeDiary.record(kind, fields)
    }
    function runtimeCaptureContext() {
        return { world: String(worldStack.current || ""), surface: currentSurface, shellEscape: shellEscapeState() }
    }
    Connections {
        target: worldStack
        function onCurrentChanged() {
            win.recordRuntime("navigation", { action: "worldChanged",
                world: win.runtimeWorld(), surface: win.currentSurface })
        }
    }
    Connections {
        target: win.vinylWorld ? win.vinylWorld.session : null
        ignoreUnknownSignals: true
        function onPlayingTrackChanged() {
            win.recordRuntime("playback", { world: "Vinyl", action: "trackChanged",
                state: target && target.ephemeralTrailer ? "ephemeral" : "library" })
        }
        function onSourceStateChanged() {
            win.recordRuntime("playback", { world: "Vinyl", action: "stateChanged",
                state: target ? String(target.sourceState) : "unavailable" })
        }
        function onPausedChanged() {
            win.recordRuntime("playback", { world: "Vinyl", action: "pauseChanged",
                state: target && target.paused ? "paused" : "playing" })
        }
    }
    readonly property QtObject dockScreenshot: !win.phonePreviewActive && typeof DockScreenshot !== "undefined" ? DockScreenshot : null
    readonly property QtObject dockVideoRecorder: typeof DockVideoRecorder !== "undefined" ? DockVideoRecorder : null
    readonly property bool feriaComingSoon: !win.feriaAvailable || typeof FeriaLiveEnabled === "undefined" || !FeriaLiveEnabled
    property bool feriaRuntimeReady: false
    // Only the separate TV prototype shell opts into provider discovery.
    property bool feriaTvPreview: false
    readonly property alias televisionMode: phoneShell.televisionMode
    readonly property Item tvDockOccluder: televisionMode && taskbar.visible ? taskbar.dockFace : null
    readonly property real tvDockBottomInset: tvDockOccluder ? taskbar.contentBottomInset + 4 : 0
    property var vinylWorld: null
    readonly property bool vinylWorldFront: !!win.vinylWorld && worldStack.current === "Vinyl"
        && win.vinylWorld.visible && !win.vinylWorld.searchOpen && !win.vinylWorld.artistSearchOpen
        && !win.fullWindowPageOpen && !downloadsLayer.active && !extensionsLayer.active
        && !updateLayer.active && !historyStatsLayer.active && !syncCenterLayer.active
        && !yourFeriaLayer.active && !feriaLayer.open && !developerToolsLayer.active
    readonly property bool vinylSongPageOpen: win.vinylWorldFront
        && win.vinylWorld.page === "song" && win.vinylWorld.canEnterVinyl
    readonly property bool vinylVideoFullscreen: !!win.vinylWorld && (songVisit.visible || worldStack.current === "Vinyl")
        && win.vinylWorld.videoFullscreen === true
    property var vinylVideoReturnWindowed: null
    onVinylVideoFullscreenChanged: {
        if (vinylVideoFullscreen && vinylVideoReturnWindowed === null && typeof WindowMode !== "undefined")
            vinylVideoReturnWindowed = WindowMode.shellWindowed
        win.syncVinylVideoWindowMode()
    }
    function syncVinylVideoWindowMode() {
        if (win.phonePreviewActive || typeof WindowMode === "undefined" || fullscreenTransition.transitioning) return
        var wanted = vinylVideoFullscreen ? false : vinylVideoReturnWindowed
        if (wanted === null) return
        if (WindowMode.shellWindowed !== wanted) {
            win.toggleFullscreenShell()
            return
        }
        if (!vinylVideoFullscreen) vinylVideoReturnWindowed = null
    }
    readonly property bool feriaBrowserFullscreen: feriaLayer.open
        && !!feriaLayer.item
        && feriaLayer.item.viewState === "host"
    // The focused desktop browser owns Ctrl+Shift+D (bookmark tabs) and
    // Ctrl+Shift+V (paste without formatting) while it is in the foreground.
    readonly property bool feriaBrowserOwnsShortcuts: win.active && win.feriaBrowserFullscreen
        && feriaLayer.item.managedBrowserRoute && !feriaLayer.item.browserSuppressed
    // Application shortcuts remain registered even when another native
    // window has focus. Leave the keys below to that browser or its page.
    readonly property bool feriaDesktopOwnsShortcuts: !!feriaSessionDeck.item?.desktopBrowserActive
    property var feriaBrowserReturnWindowed: null
    property var feriaBrowserTargetWindowed: null
    onFeriaBrowserFullscreenChanged: {
        if (feriaBrowserFullscreen) {
            if (feriaBrowserReturnWindowed === null && typeof WindowMode !== "undefined")
                feriaBrowserReturnWindowed = WindowMode.shellWindowed
            feriaBrowserTargetWindowed = false
        } else {
            feriaBrowserTargetWindowed = feriaBrowserReturnWindowed
        }
        win.syncFeriaBrowserWindowMode()
    }
    function syncFeriaBrowserWindowMode() {
        if (win.phonePreviewActive || typeof WindowMode === "undefined" || fullscreenTransition.transitioning)
            return
        if (!feriaBrowserFullscreen && win.vinylVideoFullscreen) {
            feriaBrowserTargetWindowed = null
            feriaBrowserReturnWindowed = null
            return
        }
        var wanted = feriaBrowserTargetWindowed
        if (wanted === null) return
        if (WindowMode.shellWindowed !== wanted) {
            win.toggleFullscreenShell()
            return
        }
        feriaBrowserTargetWindowed = null
        if (!feriaBrowserFullscreen)
            feriaBrowserReturnWindowed = null
    }
    property var pendingVinylResume: null
    property var pendingUniverseVinyl: null
    property var pendingVaultMusic: null
    property int vinylResumeSerial: 0
    property var vinylContinueOpenStates: ({})
    property bool audioHandoffBusy: false
    property string audioOwner: ""
    property bool vinylProfileActive: true
    property int vinylShellGeneration: 0
    // Arbitration lives at the shell; engines retain their own queues and resume state.
    function claimAudio(owner) {
        if (win.audioHandoffBusy) return
        if (universeTrailer.active && (owner !== "vinyl" || !win.vinylWorld?.session.ephemeralTrailer))
            win.closeUniverseTrailer(false)
        win.audioHandoffBusy = true
        try {
            win.audioOwner = owner
            win.recordRuntime("playback", { action: "audioOwnerChanged", state: owner })
            if (owner !== "vinyl" && win.vinylWorld)
                win.vinylWorld.session.pauseForAudioHandoff()
            if (owner !== "audiobook") audioSession.suspendForAudioHandoff()
            if (owner !== "theatre") {
                win.pendingPlayerOpen = null
                if (playerLayer.item) {
                    if (playerLayer.item.suspendForAudioHandoff)
                        playerLayer.item.suspendForAudioHandoff()
                    else if (playerLayer.item.suspendForMinimize)
                        playerLayer.item.suspendForMinimize()
                }
            }
        } finally { win.audioHandoffBusy = false }
    }
    function requestTheatreAudio() {
        win.claimAudio("theatre")
        if (playerLayer.item && playerLayer.item.requestAudioPlayback)
            playerLayer.item.requestAudioPlayback()
    }

    function openVinylNowPlaying(restoreSession) {
        const item = win.vinylWorld
        if (!item || !item.canEnterVinyl || item.session.ephemeralTrailer) return
        const hasPlayback = restoreSession === true ? item.session.playingIndex >= 0 : item.hudHasLoadedMedia
        if (!hasPlayback) return
        if ((!win.vinylWorldFront || collectionsPanel.showing) && !songVisit.visible) {
            songVisit.originLabel = downloadsLayer.active ? qsTr("Downloads")
                : vaultLayer.active ? qsTr("Vault") : universeLayer.active ? qsTr("Universe")
                : collectionsPanel.showing ? qsTr("Collections")
                : searchLayer.active || worldSearchLayer.active ? qsTr("Search")
                : extensionsLayer.active ? qsTr("Extensions") : updateLayer.active ? qsTr("Update")
                : historyStatsLayer.active ? qsTr("History") : syncCenterLayer.active ? qsTr("Sync")
                : seriesLayer.active ? seriesLayer.title : westernLayer.active ? westernLayer.title
                : comicSeriesLayer.active ? comicSeriesLayer.title : win.currentSurface
            songVisit.originLabel = songVisit.originLabel || qsTr("Back")
            songVisit.open()
            item.showSong(true)
        } else item.showSong()
    }
    Popup {
        id: songVisit
        property string originLabel: ""
        parent: Overlay.overlay
        width: parent.width
        height: parent.height
        padding: 0
        modal: true
        focus: true
        closePolicy: Popup.NoAutoClose
        background: Rectangle { color: theme.vinylBackground }
    }
    function registerVinylSession() {
        if (!win.vinylEnabled || !win.vinylProfileActive) return
        Sessions.openOrSwitch({ appType: "vinyl", contentKind: "music", title: "Vinyl",
                                target: { id: "vinyl-session" } })
    }
    function leaveVinylProfile() {
        songVisit.close()
        win.closeUniverseTrailer(false)
        win.vinylProfileActive = false
        win.vinylShellGeneration++
        win.cancelPendingVinylContinueOpen()
        win.vinylContinueOpenStates = ({})
        win.vinylCollectionOpenStates = ({})
        win.pendingUniverseVinyl = null
        win.pendingPlayerOpen = null
        win.audioOwner = ""
        if (win.vinylWorld) win.vinylWorld.session.suspendPlayback("profile-leaving")
        audioSession.stop()
        if (playerLayer.item) {
            if (playerLayer.item.suspendForAudioHandoff) playerLayer.item.suspendForAudioHandoff()
            playerLayer.item.stop()
        }
        win.warmPlayerSessionId = ""
        win.playerOpen = false
        var records = Sessions.list()
        for (var i = 0; i < records.length; i++)
            if (["music", "movie", "book"].indexOf(records[i].contentKind) >= 0)
                win.closeSession(records[i].id)
    }
    readonly property bool vinylEnabled: typeof VinylLiveEnabled !== "undefined" && VinylLiveEnabled
    function traceVinylResume(phase, pending) {
        if (typeof CatalogueTraceEnabled === "undefined" || !CatalogueTraceEnabled || !pending) return
        var track = String(pending.entry && pending.entry.resume && pending.entry.resume.trackId || "")
        if (phase === "commit" && win.vinylWorld && win.vinylWorld.session.playingTrack)
            track = String(win.vinylWorld.session.playingTrack.id || "")
        var entryId = String(pending.entry && pending.entry.id || "")
        if (!/^[a-zA-Z0-9:_-]{1,200}$/.test(track)) track = "unavailable"
        if (!/^[a-zA-Z0-9:_-]{1,200}$/.test(entryId)) entryId = "unavailable"
        win.setGuiStallContext("vinyl-" + phase, "Vinyl")
        console.info("[vinyl-opening] phase=" + phase + " serial=" + pending.serial
                     + " entryId=" + entryId + " track=" + track + " atMs=" + Date.now())
    }
    function vinylContinueOpenState(entry, play) {
        if (!entry || entry.kind !== "music") return ""
        const result = vinylContinueOpenStates[JSON.stringify([entry.id, play])]
        return result && result.updatedAt === entry.updatedAt ? result.state : ""
    }
    function setVinylContinueOpenState(request, state) {
        const key = JSON.stringify([request.entry.id, request.play])
        const states = Object.assign({}, vinylContinueOpenStates)
        if (state) states[key] = {state: state, updatedAt: request.entry.updatedAt}
        else delete states[key]
        vinylContinueOpenStates = states
    }
    function finishVinylContinueOpen(state) {
        if (!pendingVinylResume) return false
        vinylContinueOpenDeadline.stop()
        setVinylContinueOpenState(pendingVinylResume, state)
        pendingVinylResume = null
        return true
    }
    function cancelPendingVinylContinueOpen() {
        return finishVinylContinueOpen("")
    }
    function ensureVinylOpenLoader() {
        if (win.vinylWorld) return
        for (let i = 0; i < openModes.count; ++i) {
            if (openModes.get(i).mode !== "Vinyl") continue
            const loader = worldRepeater.itemAt(i)
            if (!loader || loader.status !== Loader.Error) return
            openModes.remove(i)
            break
        }
        openModes.append({mode: "Vinyl"})
    }
    function openVinylResume(entry, play) {
        if (!entry || !vinylProfileActive) return
        const state = vinylContinueOpenState(entry, play)
        if (state === "pending" || state === "unavailable") return
        cancelPendingVinylContinueOpen()
        pendingUniverseVinyl = null
        pendingVinylResume = {
            entry: entry, play: play, generation: vinylShellGeneration, serial: ++vinylResumeSerial,
            origin: catalogueRouteSnapshot(), seeAll: continueSeeAllLayer.active
        }
        if (!vinylEnabled) { finishVinylContinueOpen("unavailable"); return }
        setVinylContinueOpenState(pendingVinylResume, "pending")
        vinylContinueOpenDeadline.restart()
        win.traceVinylResume("pending", pendingVinylResume)
        ensureVinylOpenLoader()
        applyVinylResume()
    }
    function hasPendingVinylResume() {
        return !!pendingVinylResume && vinylProfileActive
            && pendingVinylResume.generation === vinylShellGeneration
    }
    function hasPendingUniverseVinyl() {
        return !!pendingUniverseVinyl && vinylProfileActive
            && pendingUniverseVinyl.generation === vinylShellGeneration
    }
    function applyVinylResume() {
        if (!pendingVinylResume) return
        var pending = pendingVinylResume
        if (!hasPendingVinylResume() || pending.origin !== catalogueRouteSnapshot()) {
            cancelPendingVinylContinueOpen()
            return
        }
        if (!vinylWorld || !vinylWorld.canEnterVinyl) return
        win.traceVinylResume("restore", pending)
        const session = vinylWorld.session
        const outcome = {failure: "retry"}
        const restored = session.restore(pending.entry, outcome) === true
        if (pending !== pendingVinylResume || !vinylProfileActive
                || pending.generation !== vinylShellGeneration) return false
        if (!restored) {
            win.traceVinylResume("failure", pending)
            finishVinylContinueOpen(outcome.failure)
            return false
        }
        vinylWorld.browsingSong = false
        vinylWorld.searchOpen = false
        vinylWorld.artistSearchOpen = false
        vinylWorld.page = pending.play ? "song" : "album"
        win.traceVinylResume("commit", pending)
        finishVinylContinueOpen("")
        if (pending.seeAll) closeContinueSeeAll()
        openWorld("Vinyl")
        if (pending.play) session.paused = false
        return true
    }
    Timer {
        id: vinylContinueOpenDeadline
        interval: 30000
        onTriggered: win.finishVinylContinueOpen("retry")
    }
    Connections {
        target: win.vinylWorld
        ignoreUnknownSignals: true
        function onCanEnterVinylChanged() {
            if (win.vinylWorld && win.vinylWorld.canEnterVinyl) {
                Qt.callLater(win.applyVinylResume)
                Qt.callLater(win.applyUniverseVinyl)
                Qt.callLater(win.applyNamedCollectionVinylOpen)
                Qt.callLater(win.applyVaultMusic)
            }
        }
        function onHostReadyChanged() {
            if (win.vinylWorld && win.vinylWorld.hostReady) {
                Qt.callLater(win.applyUniverseVinyl)
                Qt.callLater(win.applyVaultMusic)
            }
        }
    }
    property var feriaReturnSnapshot: null
    // Feria is desktop-only (its deck rides QtWebEngine, which Android does not ship).
    // Every Feria surface below is a string-source Loader gated on this flag, so nothing
    // under qml/feria/ is parsed on Android.
    readonly property bool feriaAvailable: !phoneShell.nativeAndroid && !win.phonePreviewActive
    readonly property bool worldWarmerEnabled: (typeof DevWorldWarmer !== "undefined") && DevWorldWarmer
    property var pendingIdentityRoute: null
    // The Biblio detail layer is owned by this shell. Keep one route-local
    // return snapshot so closing it restores the live page item and bounded
    // offsets without introducing a global focus history service.
    property var bookReturnSnapshot: null
    property int bookRouteGeneration: 0
    property var pendingBookReturn: null
    // Keep the same 25% identifiable-portion threshold as spatial landing.
    readonly property real bookReturnIdentifiablePortionRatio: 0.25
    // Explicit layer references keep route coverage tests and helpers on the actual Loader
    // owners; the component ids themselves are not Window properties.
    readonly property var bookLayerRef: bookLayer
    readonly property var bookReaderLayerRef: bookReaderLayer
    readonly property var playerLayerRef: playerLayer
    readonly property var searchLayerRef: searchLayer
    readonly property var vaultLayerRef: vaultLayer
    property bool reducedMotion: false     // single shell motion preference seam for Update surfaces
    readonly property string defaultWallpaperSource: typeof Content !== "undefined"
        ? (Content.generation, Wallpapers.imageSource(null, Content)) : ""
    property alias ambientPosters: wallpaperSettings.ambient
    // Only artwork in hand lights the shell. A carousel turning by itself does not.
    function cueArtwork(item, cover) {
        if (!item.highlighted && !item.keyboardSelected && artworkTracker.watchedImage !== item) return
        if (cover && artworkTracker.presented(item)) followPoster(Qt.resolvedUrl(cover, item), item)
    }
    // The poster in hand lights Colosseum's own wallpapers everywhere. One found through
    // search stays as it was picked.
    readonly property bool ambientOn: ambientPosters
        && Wallpapers.isColosseum(wallpaperSource, typeof Content !== "undefined" ? (Content.generation, Content) : null)
    readonly property bool ambientLit: ambientOn && wall.lit
    // Universe artwork lights the page's own painting. Leave the shell's
    // previous poster intact for the return trip.
    readonly property bool lightingUniverse: artworkTracker.surface === universeLayer
        && universeLayer.visible && (universeLayer.templatePage.length > 0 || universeLayer.plain)
    readonly property string universeArtwork: lightingUniverse && artworkTracker.enabled
        && artworkTracker.currentArt && artworkTracker.presented(artworkTracker.watchedImage)
        ? artworkTracker.currentArt : ""
    readonly property Item universeArtworkItem: artworkTracker.watchedImage
    function followPoster(cover, item) {
        if (lightingUniverse) return
        if (cover && ambientOn && !win.immersiveSurfaceOpen) wall.follow(cover, item)
    }
    property string wallpaperSource: win.defaultWallpaperSource
    onDefaultWallpaperSourceChanged: Qt.callLater(win.refreshWallpaper)
    property alias androidHost: phoneShell.androidHost
    readonly property real layoutWidth: rotationCover.layoutSize.width
    readonly property real layoutHeight: rotationCover.layoutSize.height
    AndroidRotationCover {
        id: rotationCover
        host: win
        androidHost: phoneShell.nativeAndroid && win.androidHost
        wallpaperSource: win.wallpaperSource
        // The rotation cover must stay opaque even when the window clears to alpha.
        color: win.nativeVideoPresenting ? "#000000" : "#05060a"
    }
    readonly property bool phonePreviewActive: phoneShell.preview.enabled
    // Three older settings files otherwise write beside qml/ regardless of the AppData tag.
    readonly property bool profileSettings: phonePreviewActive || Qt.application.name === "Colosseum Developer"
        || Qt.application.name.indexOf("Colosseum-dltest-") === 0
    readonly property string phonePreviewSettingsRoot: profileSettings
        ? String(StandardPaths.writableLocation(StandardPaths.AppDataLocation)) + "/" : ""
    readonly property real browseBottomInset: win.androidHost ? phoneShell.contentBottomInset : 0
    AdaptiveLayout {
        id: presentationPolicy
        viewportWidth: win.layoutWidth
        viewportHeight: win.layoutHeight
        bottomInset: win.browseBottomInset
        androidHost: win.androidHost
    }
    readonly property alias desktopPresentation: presentationPolicy.desktopPresentation
    readonly property alias narrowPortrait: presentationPolicy.narrowPortrait
    readonly property real headerOuterMargin: win.androidHost ? presentationPolicy.headerMargin : theme.margin
    readonly property real outerPageMargin: theme.margin

    // Non-visual, non-secret bridge projection for the tagged Stremio connection fixture.
    // Lanista deliberately reads QQuickItem properties only; never expose credentials,
    // provider account ids, callback URLs, or configured addon state here.
    Item {
        objectName: "stremioSyncState"
        visible: false
        width: 0
        height: 0
        property var status: stremioSyncState.status
        property var pendingCount: stremioSyncState.pendingCount
        property var lastSuccessAt: stremioSyncState.lastSuccessAt
        property var activeProfileId: stremioSyncState.activeProfileId
        property var mergeComplete: stremioSyncState.mergeComplete
        property var completedRun: stremioSyncState.completedRun
        property var accountDisplayName: stremioSyncState.accountDisplayName
        property var lastResultSummary: stremioSyncState.lastResultSummary
        property var linkedAccount: stremioSyncState.linkedAccount
    }

    // Lanista's existing qml-get reads named QQuickItems. Keep the RR state
    // projection read-only and content-free; the native owner exposes fixture
    // scalars only in its exact compile/tag-gated test build.
    Item {
        objectName: "ratingsReviewsDeliveryState"
        visible: false
        width: 0
        height: 0
        property var sourceState: ratingsReviewsDeliveryState
        property var activeProfileId: sourceState ? sourceState.activeProfileId : ""
        property int pendingCount: sourceState ? sourceState.pendingCount : 0
        property int unknownCount: sourceState ? sourceState.unknownCount : 0
        property var providerRows: sourceState ? sourceState.providerRows : []
        property string fixturePhase: sourceState && sourceState.fixturePhase !== undefined
                                      ? sourceState.fixturePhase : ""
        property int fixtureARatingSendCount: sourceState
                                             ? Number(sourceState.fixtureARatingSendCount || 0) : 0
        property int fixtureAReviewSendCount: sourceState
                                             ? Number(sourceState.fixtureAReviewSendCount || 0) : 0
        property int fixtureBSendCount: sourceState
                                       ? Number(sourceState.fixtureBSendCount || 0) : 0
        property int fixtureBReconcileCount: sourceState
                                            ? Number(sourceState.fixtureBReconcileCount || 0) : 0
        property int fixtureSpoilerBlockedSendCount: sourceState
                                                     ? Number(sourceState.fixtureSpoilerBlockedSendCount || 0) : 0
    }

    function theatreWorldItem() {
        for (let i = 0; i < worldRepeater.count; ++i) {
            const loader = worldRepeater.itemAt(i)
            if (loader && loader.mode === "Theatre" && loader.item)
                return loader.item
        }
        return null
    }
    function openStremioSyncPanel(nuvio) {
        stremioPanel.openForProvider(nuvio === true ? "nuvio" : "stremio", win.activeFocusItem)
    }
    function openTheatreSyncFromAccount(invoker) {
        win.externalServiceCardsPending = true
        win.openSyncCenterPage(invoker || undefined)
        if (syncCenterLayer.item && syncCenterLayer.item.openExternalServices) {
            syncCenterLayer.item.openExternalServices()
            win.externalServiceCardsPending = false
        }
    }
    function closeStremioSyncPanel() {
        stremioPanel.shown = false
    }
    function requestTheatreRemoval(entry, clearProgress) {
        theatreRemoval.openFor(entry, !!clearProgress)
    }

    // The existing Theatre metadata reader is the only QML participant in
    // Stremio episode-state reconciliation. It receives a one-shot opaque
    // request and returns an identity-only ordered episode map; the native
    // owner retains profile/account fences, timeouts, compressed watched data,
    // and all validation. This has no visual or user-control surface.
    Connections {
        target: (typeof stremioSyncState !== "undefined") ? stremioSyncState : null
        function onEpisodeMetadataRequested(requestId, seriesId) {
            TheatreApi.loadMeta("series", seriesId, function(meta) {
                var projection = TheatreApi.stremioEpisodeMetadataProjection(meta, seriesId)
                stremioSyncState.submitEpisodeMetadata(
                    requestId, projection.metadataRootId, projection.episodes)
            })
        }
        Component.onCompleted: {
            if (target)
                target.setEpisodeMetadataBridgeReady(true)
        }
    }

    Connections {
        target: typeof Content !== "undefined" ? Content : null
        function onGenerationChanged() { UniverseContent.reload(Content.generation) }
    }

    // Arc 41 semantic keyboard authority. Commands hold meaning and metadata; the shell's
    // Shortcut objects below only deliver the physical chord into this registry-backed action.
    KeyboardRegistry {
        id: keyboardRegistry
        objectName: "keyboardRegistry"
    }
    KeyboardCommand {
        id: openMediaCommand
        enabled: win.localMediaAvailable
        semanticId: "global.openMedia"
        label: "Open media"
        category: "Shortcuts"
        scope: "application"
        sequences: ["Ctrl+O"]
        icon: "file.svg"
        onTriggered: if (win.localMediaAvailable) openMediaDialog.open()
    }
    KeyboardCommand {
        id: openVaultCommand
        semanticId: "global.openVault"
        label: "Open Vault"
        category: "Shortcuts"
        scope: "application"
        sequences: ["Ctrl+Shift+V"]
        icon: "vault.svg"
        onTriggered: win.openVaultPage()
    }
    KeyboardCommand {
        id: openDownloadsCommand
        semanticId: "global.openDownloads"
        label: "Open Downloads"
        category: "Shortcuts"
        scope: "application"
        sequences: ["Ctrl+Shift+D"]
        icon: "download.svg"
        onTriggered: win.openDownloadsPage()
    }
    KeyboardCommand {
        id: openExtensionsCommand
        semanticId: "global.openExtensions"
        label: "Open Extensions"
        category: "Shortcuts"
        scope: "application"
        sequences: ["Ctrl+Shift+E"]
        icon: "extensions.svg"
        onTriggered: win.openExtensionsPage()
    }
    KeyboardCommand {
        id: fullscreenCommand
        semanticId: "global.fullscreen"
        label: "Fullscreen"
        category: "Shortcuts"
        scope: "application"
        sequences: ["F11"]
        icon: "fullscreen.svg"
        onTriggered: {
            if (win.vinylVideoFullscreen) win.vinylWorld.exitVideoFullscreen()
            else win.toggleFullscreenShell()
        }
    }
    KeyboardCommand {
        id: quitCommand
        semanticId: "global.quit"
        label: "Quit Colosseum"
        category: "Shortcuts"
        scope: "application"
        sequences: ["Ctrl+Q"]
        icon: "power.svg"
        onTriggered: win.requestApplicationQuit()
    }
    KeyboardCommand {
        id: escapeCommand
        semanticId: "global.escape"
        label: "Back / close"
        category: "Features"
        scope: "application"
        sequences: ["Escape"]
        icon: "back.svg"
        onTriggered: source => win.handleShellBack(source !== "mouseBack" && source !== "backspace")
    }
    function setGuiStallContext(operation, surface) {
        win.recordRuntime("navigation", { action: operation, surface: surface, world: win.runtimeWorld() })
        if (typeof GuiStallProbe !== "undefined" && GuiStallProbe)
            GuiStallProbe.setContext(operation, surface)
    }

    // Collection backfill and Biblio cover enrichment are intentionally post-frame work. Both
    // functions are idempotent, but their initial local-model scans can be large enough to hold
    // the GUI inside Component.onCompleted. Start only after native startup has observed the first
    // frame, then give the shell a short settling window so the first interaction is responsive.
    Timer {
        id: postFrameStartupWork
        interval: 350
        repeat: false
        onTriggered: {
            win.runCollectionBackfill()
            win.enrichBiblioCovers()
        }
    }
    property bool startupIdleWorkArmed: false
    property bool auxiliaryFontsReady: false
    property bool startupWindowInitialized: false
    property bool startupRoutesResolved: false
    property bool homeWidgetsRetained: false
    readonly property Loader startupPageLoader: {
        if (bakeoffStripLayer.active) return bakeoffStripLayer
        if (extensionsLayer.active) return extensionsLayer
        if (historyStatsLayer.active) return historyStatsLayer
        if (syncCenterLayer.active) return syncCenterLayer
        if (downloadsLayer.active) return downloadsLayer
        if (vaultLayer.open) return vaultLayer
        if (feriaLayer.open) return feriaLayer
        if (universeOpening.active || (universeLayer.active && !universeLayer.parkedForVinyl))
            return universeLayer
        return null
    }
    readonly property Loader startupWorldLoader: {
        if (worldStack.current === "") return null
        for (let i = 0; i < worldRepeater.count; ++i) {
            const loader = worldRepeater.itemAt(i)
            if (loader?.mode === worldStack.current)
                return loader
        }
        return null
    }
    readonly property bool homeWidgetForeground: page.visible && page.enabled
        && !accountHost.visible && !fullWindowPageOpen && !startupPageLoader

    function resolveStartupRoute() {
        if (startupRoutesResolved || !startupWindowInitialized || accountHost.visible)
            return
        // The native reload handler restores the current route.
        if (!boot.skipWarmup && !phoneShell.openPreviewStartPage())
            phoneShell.enterAndroidStartWorld()
        startupRoutesResolved = true
    }

    function recoverStartupHome() {
        if (startupPageLoader === feriaLayer) win.closeFeriaPage()
        else if (startupPageLoader === extensionsLayer) win.closeExtensionsPage()
        else if (startupPageLoader === historyStatsLayer) win.closeHistoryStatsPage()
        else if (startupPageLoader === syncCenterLayer) win.closeSyncCenterPage()
        else if (startupPageLoader === downloadsLayer) win.closeDownloadsPage()
        else if (startupPageLoader === vaultLayer) win.closeVaultPage()
        else if (startupPageLoader === universeLayer) win.closeUniverse()
        else if (startupPageLoader === bakeoffStripLayer) bakeoffStripLayer.active = false
        else if (collectionsPanel.showing) win.closeNamedCollectionsPage(false)
        win.openWorld("Home")
    }

    Timer {
        id: startupIdleGate
        interval: 2500
        repeat: false
        onTriggered: {
            if (win.androidHost && worldStack.current !== "" && !win.immersiveSurfaceOpen) {
                // Android always stands in a world: do the post-frame work, skip the Home board.
                auxiliaryFontsReady = true
                postFrameStartupWork.start()
                return
            }
            if (!win.homeWidgetForeground) {
                startupIdleWorkArmed = false
                win.armStartupIdleWork()
                return
            }
            auxiliaryFontsReady = true
            postFrameStartupWork.start()
            win.warmTankobanDiscover()
        }
    }
    // Hosted catalogues only: warm Tankoban Discover once the Home shell is idle, so a
    // subsequent Manga/Comics Discover open reads the query cache instead
    // of waiting on two sequential static-shard round trips. Same native calls and arguments
    // as TankobanDiscoverApi's default view ("popular", no filters, first 24). A local SQLite
    // catalogue reports source "local" and is skipped, so nothing runs SQL on the GUI thread.
    function warmTankobanDiscover() {
        var x = !!contentPreferences.showExplicit
        function remote(catalog) {
            return catalog && catalog.remoteEnabled && typeof catalog.discoverPageFilteredState === "function"
                && catalog.discoverPageFilteredState("popular", [], x, 0, 24).source === "remote"
        }
        var mal = typeof MalCatalog !== "undefined" ? MalCatalog : null
        if (remote(mal)) {
            mal.cachedDiscoverFilters("genre", x)
            mal.cachedDiscoverFilters("demographic", x)
            mal.discoverPageFiltered("popular", [], x, 0, 24)
        }
        var comics = typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null
        if (remote(comics)) {
            for (var axis of ["genre", "publisher", "format", "availability"])
                comics.discoverFilters(axis, x)
            comics.discoverPageFiltered("popular", [], x, 0, 24)
        }
    }
    function armStartupIdleWork() {
        if (startupIdleWorkArmed || boot.visible) return
        startupIdleWorkArmed = true
        startupIdleGate.start()
    }
    Connections {
        target: (typeof GuiStallProbe !== "undefined") ? GuiStallProbe : null
        function onFirstFrameReady() {
            win.armStartupIdleWork()
        }
    }
    // The rebuilt title pages (world feel design, 2026-09-24): TheatreSeriesView.qml and
    // TankobanSeriesView.qml are built to replace TheatreSeries.qml and MangaSeries.qml.
    // Until Hemanth signs them off, a local views.ini (git-ignored, beside wallpapers.ini)
    // selects them: [views] rebuiltTitlePages=true.
    Settings {
        id: viewSettings
        location: win.profileSettings ? win.phonePreviewSettingsRoot + "views.ini" : Qt.resolvedUrl("../views.ini")
        category: "views"
        property bool rebuiltTitlePages: false
    }

    Settings {
        id: wallpaperSettings
        location: win.profileSettings ? win.phonePreviewSettingsRoot + "wallpapers.ini" : Qt.resolvedUrl("../wallpapers.ini")
        category: "wallpapers"
        // Not "ambientPosters": that key was written as false into settings nobody had changed.
        property bool ambient: true
        property string homePick: ""
        property string tankobanPick: ""
        property string biblioPick: ""
        property string theatrePick: ""
    }

    // The ONE global preference store the whole shell reads (Task 2). Production leaves
    // settingsLocation unset, so it uses the application QSettings store. Threading
    // showExplicit into Theatre/Tankoban/Biblio is Task 9 — here it is only set + surfaced.
    ContentPreferences { id: contentPreferences }

    // Keep direct extension installs aligned with unrestricted catalogue browsing.
    Binding {
        target: typeof Extensions !== "undefined" ? Extensions : null
        property: "showExplicit"
        value: contentPreferences.showExplicit
    }

    function wallpaperKey(world) {
        if (world === "Tankoban") return "tankobanPick"
        if (world === "Biblio") return "biblioPick"
        if (world === "Theatre") return "theatrePick"
        return "homePick"
    }
    function parsePick(raw) {
        if (!raw) return null
        if (typeof raw === "object") return raw
        try {
            var parsed = JSON.parse(raw)
            if (typeof parsed === "string") return { image_url: parsed }
            return parsed
        } catch (e) {
            return { image_url: raw }
        }
    }
    function pickFor(world) {
        return parsePick(wallpaperSettings[wallpaperKey(world)])
    }
    property string activeBrowserSessionId: ""
    property bool browserReturnToFeria: false
    property bool parkingBrowserForWorld: false
    function wallpaperWorldForSession(rec) {
        var appType = rec && rec.appType ? ("" + rec.appType).toLowerCase() : ""
        var contentKind = rec && rec.contentKind ? ("" + rec.contentKind).toLowerCase() : ""
        if (contentKind === "music") return "Vinyl"
        if (contentKind === "browser") return "Feria"
        if (appType === "theatre" || contentKind === "movie") return "Theatre"
        if (appType === "tankoban" || contentKind === "comic") return "Tankoban"
        if (appType === "biblio" || contentKind === "book" || contentKind === "audiobook") return "Biblio"
        return currentSurface || "Home"
    }
    function refreshWallpaper() {
        var pick = pickFor(currentSurface)
        wallpaperSource = Wallpapers.imageSource(pick, typeof Content !== "undefined" ? Content : null)
    }
    function setWallpaperPick(world, pick) {
        wallpaperSettings[wallpaperKey(world)] = typeof pick === "string" ? pick : JSON.stringify(pick || {})
        if (currentSurface === world) refreshWallpaper()
    }
    function setWallpaperEverywhere(pick) {
        var raw = typeof pick === "string" ? pick : JSON.stringify(pick || {})
        wallpaperSettings.homePick = raw
        wallpaperSettings.tankobanPick = raw
        wallpaperSettings.biblioPick = raw
        wallpaperSettings.theatrePick = raw
        refreshWallpaper()
    }

    // One-time migration: everything already downloaded becomes a Collection entry
    // (grouped to the series). Guarded by a hidden "_meta" marker so it runs once —
    // manual removals then stick. New downloads collect live via the detail pages.
    function runCollectionBackfill() {
        if (typeof Collection === "undefined" || typeof LocalDownloads === "undefined") return
        if (Collection.has("_meta", "backfill_v3")) return
        var ths = LocalDownloads.series("theatre") || []
        for (var i = 0; i < ths.length; i++) {
            var te = CollectionBackfill.entryForTheatreSeries(ths[i], LocalDownloads.items("theatre", ths[i].key))
            if (te && !Collection.has("theatre", String(te.id))) Collection.add("theatre", te)
        }
        var tks = LocalDownloads.series("tankoban") || []
        for (var j = 0; j < tks.length; j++) {
            var ke = CollectionBackfill.entryForTankobanSeries(tks[j])
            if (ke && !Collection.has("tankoban", String(ke.id))) Collection.add("tankoban", ke)
        }
        // Biblio: dedup by BOTH exact id and normalized title, so a book already
        // saved as "title|author" isn't re-added as an authorless "title|" tile.
        var biblioTitles = {}
        var existingBiblio = Collection.items("biblio") || []
        for (var b0 = 0; b0 < existingBiblio.length; b0++)
            biblioTitles[CollectionBackfill.titleKey(existingBiblio[b0].title)] = true
        function addBook(entry) {
            if (!entry || !entry.id) return
            var tk = CollectionBackfill.titleKey(entry.title)
            if (Collection.has("biblio", String(entry.id)) || biblioTitles[tk]) return
            Collection.add("biblio", entry)
            biblioTitles[tk] = true
        }
        if (typeof Books !== "undefined") {
            var bks = Books.downloadedBooks() || []
            for (var k = 0; k < bks.length; k++)
                addBook(CollectionBackfill.entryForBook(bks[k], BiblioApi.pairKey(bks[k].title || "", bks[k].author || "")))
        }
        if (typeof Audiobooks !== "undefined") {
            var abs = Audiobooks.downloadedAudiobooks() || []
            for (var m = 0; m < abs.length; m++)
                if (!abs[m].bundle)
                    addBook(CollectionBackfill.entryForBook(abs[m], abs[m].pairKey || abs[m].id))
        }
        Collection.add("_meta", { "id": "backfill_v3", "type": "flag", "title": "", "cover": "" })
    }

    // Fill covers for backfilled books that have no local cover anywhere. Books with a
    // Progress cover are filled reactively by the Biblio Collection row; this handles the
    // rest by fetching the cover from Apple Books by title and baking it into the entry.
    // Runs each startup but only touches cover-less entries, so it converges.
    function enrichBiblioCovers() {
        if (typeof Collection === "undefined" || typeof BiblioApi === "undefined") return
        var entries = Collection.items("biblio") || []
        if (!entries.length) return
        var progCovered = {}
        if (typeof Progress !== "undefined") {
            var prog = Progress.recent("book", 200, true) || []
            for (var i = 0; i < prog.length; i++)
                if (prog[i].cover) progCovered[CollectionBackfill.titleKey(prog[i].title)] = true
        }
        for (var j = 0; j < entries.length; j++) {
            var e = entries[j]
            if (e.cover && e.cover !== "") continue                              // already has a cover
            if (progCovered[CollectionBackfill.titleKey(e.title)]) continue      // Progress fills it (render-time)
            if (!e.title) continue
            ;(function(entry) {
                var seed = BiblioApi.bookForRoute(entry.payload && entry.payload.book, entry);
                var appleId = BiblioApi.appleBookId(seed);
                function applyCover(book) {
                    if (!book || !book.cover) return
                    var e2 = {}
                    for (var k in entry) e2[k] = entry[k]
                    e2.cover = book.cover
                    e2.art = book.cover
                    Collection.add("biblio", e2)   // upsert same id, now with a cover
                }
                if (appleId) BiblioApi.lookupBookById(appleId, applyCover)
                else if (seed.author) BiblioApi.lookupBook(seed.title, applyCover, seed.author)
            })(e)
        }
    }

    Component.onCompleted: {
        // Let the synchronous native/window and direct-entry routing below settle before
        // admitting the desktop Home scene or resolving a different destination.
        Qt.callLater(function() {
            win.startupWindowInitialized = true
            win.resolveStartupRoute()
        })
        keyboardRegistry.registerCommand(openMediaCommand)
        keyboardRegistry.registerCommand(openVaultCommand)
        keyboardRegistry.registerCommand(openDownloadsCommand)
        keyboardRegistry.registerCommand(openExtensionsCommand)
        keyboardRegistry.registerCommand(fullscreenCommand)
        keyboardRegistry.registerCommand(quitCommand)
        keyboardRegistry.registerCommand(escapeCommand)

        // C++ owns the payload read (Qt blocks file:// XHR by default, and house doctrine keeps
        // transport off the GUI thread's JS). Installed once, here, because a .pragma library
        // holds one shared instance per QML engine. FIRST in this handler on purpose: the dev
        // harnesses below can `return` early, and a universe with no reader renders empty.
        if (typeof Content !== "undefined") {
            UniverseContent.setAssetResolver(function (path) { return Content.assetUrl(path) })
            UniverseContent.setReader(function (key) { return Content.document(key) })
            UniverseContent.reload(Content.generation)
            UniverseApi.setReader(function (file) { return JSON.stringify(Content.document("universe-" + file)) })
        } else if (typeof Extensions !== "undefined") {
            UniverseApi.setReader(function (file) { return Extensions.universePayload(file) })
        }
        // Efficiency gate: play a given local file through the real player as soon as the shell is
        // up, so both backends can be measured under identical conditions.
        if (typeof DevAbbaClip !== "undefined" && String(DevAbbaClip).length > 0) {
            var abbaPath = String(DevAbbaClip)
            abbaTimer.path = abbaPath
            abbaTimer.start()
        }
        // Which video backend this launch will use. Announced at startup so a run can be diagnosed
        // without playing anything (Task 17).
        console.log("[player] startup backend = " + (win.usePlayer2 ? "PLAYER 2" : "mpv (player 1)")
                    + "  (booted=" + Player2Available + ")")
        // Native state owns the startup presentation and shows the window; the fallback
        // keeps a bare QML run (harnesses) fullscreen as before.
        if (phoneShell.initializeWindow(typeof WindowMode !== "undefined" ? WindowMode : null))
            ;
        else if (typeof WindowMode !== "undefined")
            WindowMode.initializeShell(win)
        else
            win.showFullScreen()
        refreshWallpaper()
        // The full comics catalog is intentionally absent here. TankobanWorld owns its generated
        // import and ingest so root startup never parses the multi-megabyte payload.
        // LOCG catalogue: real clock + polite request spacer + the resolve machine's deps
        Locg.nowFn = function() { return Date.now() }
        Locg.delayFn = function(ms, cb) { locgSpacer.fire(ms, cb) }
        Resolve.store = {
            get: function(k) { return comicMapStore.value(k, "") },
            set: function(k, v) { comicMapStore.setValue(k, v) }
        }
        // GetComics is the content lane (spec 2026-07-10).
        // Adapter shape: GC tag hits → {id: "<slug>|<tagId>", title}; the composite id
        // is what persists — the series page splits it (slug feeds gc: routing, tagId
        // feeds releases()). GC has no blocked signal: empty = plain no-match,
        // session-only, retry free next launch.
        Resolve.searchFn = function(q, cb) {
            GcApi.searchSeries(q, function(hits) {
                cb((hits || []).map(function(h) {
                    return { id: h.tag + "|" + h.tagId, title: h.title };
                }), { ok: true, blocked: false });
            });
        }
        // Slug-first lane (2026-07-12): WP's tag search floods popular titles out of its
        // own results (Batman 1417 buries Absolute Batman 27) — the exact slug never does.
        Resolve.slugFn = function(slug, cb) {
            GcApi.tagBySlug(slug, function(h) {
                cb(h ? { id: h.tag + "|" + h.tagId, title: h.title } : null);
            });
        }
        // Theatre reads the extension registry through a pushed copy — a .pragma
        // library can't reach context properties (extensions spec Phase 3)
        if (typeof Extensions !== "undefined") {
            TheatreApi.setExtensions(Extensions.installed())
            Subtitles.setExtensions(Extensions.installed())
        }
        // Task 9: push the global Explicit Content preference into TheatreApi so its
        // marquee rows (loadTheatre/loadHome, airing-anime top-10) honour it. Sexually-explicit
        // ONLY — Berserk/GoT/Ecchi/Mature/TV-MA stay visible; only EXPLICIT_TAGS gate.
        TheatreApi.setShowExplicit(contentPreferences.showExplicit)
        // dev harness (COLOSSEUM_OPEN_EXTENSIONS=1): boot straight into the store,
        // so smoke runs exercise the Loader (QML errors only surface on activation)
        if (typeof DevOpenExtensions !== "undefined" && DevOpenExtensions)
            win.openExtensionsPage()
        // dev harness (COLOSSEUM_OPEN_WORLD="Theatre"): boot straight into a world
        if (typeof DevOpenWorld !== "undefined" && String(DevOpenWorld).length)
            win.openWorld(String(DevOpenWorld))
        // dev harness (COLOSSEUM_OPEN_UNIVERSE="starwars"): boot straight into a universe
        if (typeof DevOpenUniverse !== "undefined" && String(DevOpenUniverse).length) {
            var devUniverse = String(DevOpenUniverse).toLowerCase()
            if (devUniverse === "starwars" || devUniverse === "star-wars")
                win.openUniverse("com.colosseum.universe.starwars", "Star Wars")
            else if (devUniverse === "cosmere")
                win.openUniverse("com.colosseum.universe.cosmere", "Cosmere")
            else if (devUniverse === "dexter")
                win.openUniverse("com.colosseum.universe.dexter", "Dexter")
            else if (devUniverse === "marvel" || devUniverse === "mcu")
                win.openUniverse("com.colosseum.universe.marvel", "Marvel Cinematic Universe")
            else   // COLOSSEUM_OPEN_UNIVERSE="Harry Potter": an archived universe, by curated name
                win.openUniverseByName(String(DevOpenUniverse))
        }
        // bakeoff harness (COLOSSEUM_BAKEOFF_STRIP=<dir>): page-only production
        // MangaReader over the canonical fixture (long-strip bakeoff spec §10)
        if (typeof DevBakeoffStripPages !== "undefined" && DevBakeoffStripPages.length)
            bakeoffStripLayer.active = true
        // dev harness (COLOSSEUM_SUBS_SELFTEST="movie|tt0111161"): headless proof
        // of the multi-well subtitle pipeline — logs subtitle rows per source
        if (typeof DevSubsSelfTest !== "undefined" && String(DevSubsSelfTest).length) {
            var sp = String(DevSubsSelfTest).split("|")
            if (sp[0] === "MERGETEST") {
                var m = Subtitles.selfTestMerge()
                var mBySrc = ({})
                for (var mi = 0; mi < m.length; mi++)
                    mBySrc[m[mi].source] = (mBySrc[m[mi].source] || 0) + 1
                console.log("[subs-selftest] MERGE:", m.length, "rows (expect 5: 1 shared url deduped)")
                for (var ms in mBySrc) console.log("[subs-selftest]   via", ms + ":", mBySrc[ms])
                for (var mj = 0; mj < m.length; mj++)
                    console.log("[subs-selftest]   row", m[mj].langName, m[mj].source, m[mj].url)
                return
            }
            Subtitles.fetch(sp[0], sp[1], function(list) {
                var bySource = ({})
                for (var i = 0; i < list.length; i++)
                    bySource[list[i].source] = (bySource[list[i].source] || 0) + 1
                console.log("[subs-selftest]", list.length, "subtitles for", sp[0], sp[1])
                for (var src in bySource)
                    console.log("[subs-selftest]   via", src + ":", bySource[src])
            })
        }
        // dev harness (COLOSSEUM_CATALOG_SELFTEST="movies"): headless proof of the
        // extension-shelf pipeline — logs every row the tab would render
        if (typeof DevCatalogSelfTest !== "undefined" && String(DevCatalogSelfTest).length) {
            TheatreApi.loadCatalogPage(String(DevCatalogSelfTest), function(result) {
                console.log("[catalog-selftest] tab", result.pageKey, "->", result.rows.length, "rows")
                for (var i = 0; i < result.rows.length; i++)
                    console.log("[catalog-selftest] row", i, JSON.stringify(result.rows[i].title),
                                result.rows[i].sub || "(house)", result.rows[i].items.length, "items,",
                                "first:", result.rows[i].items.length ? result.rows[i].items[0].id : "-")
            })
        }
        // dev harness (COLOSSEUM_STREAMS_SELFTEST="movie|tt123"): headless proof of
        // the multi-extension stream pipeline — logs per-extension answers and rows
        if (typeof DevStreamsSelfTest !== "undefined" && String(DevStreamsSelfTest).length) {
            var st = String(DevStreamsSelfTest).split("|")
            var exts = AddonClient.streamExtensions(Extensions.installed(), st[0], st[1])
            console.log("[streams-selftest] asking", exts.length, "extensions for", st[0], st[1])
            AddonClient.loadStreams(exts, st[0], st[1],
                function(rows) { console.log("[streams-selftest] partial:", rows.length, "rows") },
                function(rows, names) {
                    console.log("[streams-selftest] DONE:", rows.length, "rows via", names.join(","))
                    for (var i = 0; i < Math.min(rows.length, 6); i++)
                        console.log("[streams-selftest] #" + i, rows[i].addonName,
                                    rows[i].quality, rows[i].streamKind,
                                    String(rows[i].infoHash).substring(0, 24))
                })
        }
        // The production native entry point starts this timer from its first-frame signal. A
        // bare QML harness has no bridge, so retain a deterministic fallback for those fixtures.
        if (typeof GuiStallProbe === "undefined" || !GuiStallProbe) {
            win.armStartupIdleWork()
        }
    }

    // locg:<id> → "<gc-tag-slug>|<gc-tagId>", persisted forever (survives restarts)
    // V3: content lane settled on GetComics (2026-07-10) — the category bump orphans stale
    // prior-source mappings so they can never poison a GC attach (V2's own bump orphaned
    // the year-gate poison the same way)
    Settings { id: comicMapStore; category: "comicResolveV3" }
    // polite spacer for LOCG's request queue (Locg.delayFn)
    Timer {
        id: locgSpacer
        property var _cb: null
        function fire(ms, cb) { _cb = cb; interval = Math.max(1, ms); restart() }
        onTriggered: { var c = _cb; _cb = null; if (c) c() }
    }

    // Named collections own their profile store and drafts. Navigation asks the
    // panel to resolve a draft before the shell changes the surface beneath it.
    property var namedCollectionsNavigation: null
    property bool namedCollectionsRouteBypass: false
    property var namedCollectionsReturn: null
    property var namedCollectionsOpening: null
    property var namedCollectionsVaultPending: null
    property int namedCollectionsProfileGeneration: 0
    property var vinylCollectionOpenStates: ({})
    function guardNamedCollectionsNavigation(continuation) {
        if (namedCollectionsRouteBypass) return false
        namedCollectionsReturn = null
        if (win.vinylWorld) win.vinylWorld.namedCollectionReturn = null
        if (!collectionsPanel.showing && !collectionsPanel.pickerActive && !collectionsPanel.deleteActive)
            return false
        namedCollectionsNavigation = continuation
        collectionsPanel.requestClose()
        return true
    }
    function openNamedCollectionsPicker(reference, opener) {
        if (typeof CollectionsIdentity === "undefined") return false
        var resolved = CollectionsIdentity.collectionReference(reference)
        if (!resolved.ok) { collectionsPanel.showMessage(resolved.error); return false }
        return collectionsPanel.openPicker(resolved.reference, opener)
    }
    function openNamedCollectionsPage() {
        win.cancelPendingVinylContinueOpen()
        if (collectionsPanel.showing) { collectionsPanel.showOverview(); return }
        shellLayerFocus.remember(collectionsPanel)
        namedCollectionsReturn = null
        win.parkFeria(true)
        downloadsLayer.active = false
        vaultLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        yourFeriaLayer.open = false
        developerToolsLayer.active = false
        taskbar.open = false
        collectionsPanel.showOverview()
        shellLayerFocus.enter(collectionsPanel)
    }
    function closeNamedCollectionsPage(restoreDockFocus = true) {
        collectionsPanel.requestClose(restoreDockFocus)
    }
    function restoreNamedCollectionsReturn() {
        if (!namedCollectionsReturn) return false
        var target = namedCollectionsReturn
        namedCollectionsReturn = null
        collectionsPanel.collectionId = target.collectionId
        shellLayerFocus.remember(collectionsPanel, undefined, target.opener)
        collectionsPanel.showing = true
        collectionsPanel.forceActiveFocus(Qt.BacktabFocusReason)
        return true
    }
    function vinylCollectionOpenKey(collectionId, key) {
        return JSON.stringify([collectionId, key])
    }
    function setVinylCollectionOpenState(key, state) {
        const states = Object.assign({}, vinylCollectionOpenStates)
        if (state) states[key] = state
        else delete states[key]
        vinylCollectionOpenStates = states
    }
    function failNamedCollectionVinylOpen(state) {
        if (!namedCollectionsOpening) return
        const key = namedCollectionsOpening.key
        cancelNamedCollectionsOpen()
        setVinylCollectionOpenState(key, state)
    }
    function cancelNamedCollectionsOpen() {
        vinylCollectionOpenDeadline.stop()
        if (namedCollectionsOpening) setVinylCollectionOpenState(namedCollectionsOpening.key, "")
        namedCollectionsOpening = null
        namedCollectionsVaultPending = null
        if (win.vinylWorld) win.vinylWorld.cancelNamedCollectionOpen()
    }
    function resetNamedCollectionVisit() {
        cancelNamedCollectionsOpen()
        vinylCollectionOpenStates = ({})
    }
    function applyNamedCollectionVinylOpen() {
        const pending = namedCollectionsOpening
        if (!pending || pending.dispatched || !vinylWorld || !vinylWorld.canEnterVinyl) return
        if (!collectionsPanel.showing || collectionsPanel.collectionId !== pending.collectionId
                || pending.generation !== namedCollectionsProfileGeneration || !vinylProfileActive) {
            cancelNamedCollectionsOpen()
            return
        }
        pending.dispatched = true
        vinylWorld.openNamedCollectionReference(pending.reference, pending.retry)
    }
    Timer {
        id: vinylCollectionOpenDeadline
        interval: 30000
        onTriggered: win.failNamedCollectionVinylOpen("retry")
    }
    function finishNamedCollectionVaultOpen() {
        var pending = namedCollectionsVaultPending
        if (!pending || !vaultLayer.item) return
        var detail = CollectionsReferences.vaultDetail(VaultLibrary,
            {sourceId:pending.sourceId, payload:{vaultKey:pending.key}}, Qt.platform.os === "windows")
        namedCollectionsVaultPending = null
        if (!detail) {
            vaultLayer.active = false
            win.restoreNamedCollectionsReturn()
            collectionsPanel.showMessage("This exact Vault film is unavailable. Reconnect its source and try again.")
            return
        }
        vaultLayer.item.openDetailSheet({key:detail.key, state:detail.identityState, kind:"video", nodeType:"film"})
    }
    function clearBrowsingPages(keepParkedUniverse) {
        // Clear detail covers only. This does not close, resume, or create a
        // playback/reader session and never writes Library or Progress.
        seriesLayer.active = false
        westernLayer.active = false
        comicSeriesLayer.active = false
        theatreSeriesLayer.active = false
        bookLayer.active = false
        audiobookFlow.clear()
        bookReturnSnapshot = null
        searchLayer.active = false
        worldSearchLayer.active = false
        if (!keepParkedUniverse) {
            universeOpening.cancel()
            universeLayer.active = false
        }
        onePieceArcLayer.active = false
        locgPublisherLayer.active = false
        comicIndexLayer.active = false
        comicBoardLayer.active = false
        continueSeeAllLayer.active = false
        genreLayer.active = false
        genreIndexLayer.active = false
        biblioGenreLayer.active = false
        biblioGenreIndexLayer.active = false
        theatreGenreLayer.active = false
        theatreGenreIndexLayer.active = false
        phoneShell.closeProfilePage()
    }
    function acceptNamedCollectionsRoute(continuation) {
        var target = {collectionId:collectionsPanel.collectionId,
            opener:shellLayerFocus.openers.get(collectionsPanel), cardOpener:shellLayerFocus.capture(null)}
        vinylCollectionOpenDeadline.stop()
        if (namedCollectionsOpening) setVinylCollectionOpenState(namedCollectionsOpening.key, "")
        namedCollectionsOpening = null
        namedCollectionsNavigation = function() {
            namedCollectionsRouteBypass = true
            try {
                clearBrowsingPages()
                namedCollectionsReturn = target
                continuation()
            } finally { namedCollectionsRouteBypass = false }
        }
        collectionsPanel.requestClose()
    }
    function openNamedCollectionReference(saved) {
        if (collectionsPanel.pendingChanges) {
            collectionsPanel.showMessage("Save or cancel your collection changes before opening a title.")
            return
        }
        const vinyl = saved && (saved.world === "vinyl" || String(saved.route || "").startsWith("vinyl-"))
        const collectionId = collectionsPanel.collectionId
        const key = vinyl ? vinylCollectionOpenKey(collectionId, saved.key) : ""
        const state = vinyl ? vinylCollectionOpenStates[key] : ""
        if (state === "pending" || state === "unavailable") return
        cancelPendingVinylContinueOpen()
        cancelNamedCollectionsOpen()
        if (typeof CollectionsIdentity === "undefined") {
            if (vinyl) setVinylCollectionOpenState(key, "retry")
            else collectionsPanel.showMessage("Title identity is unavailable. The saved item has been kept.")
            return
        }
        var resolution = CollectionsIdentity.collectionReference(saved)
        if (!resolution.ok) {
            if (vinyl) setVinylCollectionOpenState(key, "unavailable")
            else collectionsPanel.showMessage(resolution.error)
            return
        }
        var ref = resolution.reference
        var p = ref.payload || {}
        collectionsPanel.showMessage("")
        if (ref.route.indexOf("vinyl-") === 0) {
            if (!win.vinylEnabled || !win.vinylProfileActive) {
                setVinylCollectionOpenState(key, "unavailable")
                return
            }
            namedCollectionsOpening = {
                reference: ref, key: key, collectionId: collectionId,
                generation: namedCollectionsProfileGeneration, dispatched: false, retry: state === "retry"
            }
            setVinylCollectionOpenState(key, "pending")
            vinylCollectionOpenDeadline.restart()
            ensureVinylOpenLoader()
            applyNamedCollectionVinylOpen()
            return
        }
        if (ref.route === "vault-film-detail") {
            if (typeof VaultLibrary === "undefined") {
                collectionsPanel.showMessage("Vault is unavailable on this device. The saved item has been kept.")
                return
            }
            var detail = CollectionsReferences.vaultDetail(VaultLibrary, ref, Qt.platform.os === "windows")
            if (!detail) {
                collectionsPanel.showMessage("This exact Vault film is unavailable. Reconnect its source and try again.")
                return
            }
            acceptNamedCollectionsRoute(function() {
                win.openVaultPage()
                namedCollectionsVaultPending = {key:detail.key, sourceId:ref.sourceId}
                win.finishNamedCollectionVaultOpen()
            })
            return
        }
        if (ref.route === "comic-pack-detail") {
            var pack = typeof Comics !== "undefined" ? Comics.packVolumes(ref.sourceId) : null
            if (!pack || (!(pack.mains || []).length && !(pack.extras || []).length)) {
                collectionsPanel.showMessage("This exact comic pack is unavailable. The saved item has been kept.")
                return
            }
        }
        if (ref.route === "comic-gcd-detail" && !(p.posts || []).length) {
            var gcd = Number(ref.sourceId.substring(4))
            var series = typeof ComicsCatalog !== "undefined" && CatalogDelivery.available(ComicsCatalog)
                ? ComicsCatalog.series(gcd) : null
            if (!series || Number(series.gcdId) !== gcd) {
                collectionsPanel.showMessage("This exact comic catalogue reference is unavailable. The saved item can be retried later.")
                return
            }
        }
        var theatreOpenItem = null
        if (ref.route === "theatre-detail") {
            var theatreSourceId = String(ref.sourceId || "")
            var canonicalSourceId = String(p.canonicalSourceId || "")
            var directImdb = /^tt[0-9]+$/.test(theatreSourceId)
            if (!theatreSourceId) {
                collectionsPanel.showMessage("This saved Theatre item has no source identity. The saved item has been kept.")
                return
            }
            if (directImdb && canonicalSourceId && canonicalSourceId !== theatreSourceId) {
                collectionsPanel.showMessage("This saved Theatre item has conflicting canonical identities. The saved item has been kept.")
                return
            }
            if (!canonicalSourceId) {
                if (!directImdb) {
                    collectionsPanel.showMessage("This saved Theatre item has no canonical identity. The saved item has been kept.")
                    return
                }
                canonicalSourceId = theatreSourceId
            }
            theatreOpenItem = {id:canonicalSourceId, canonicalSourceId:canonicalSourceId,
                sourceId:theatreSourceId, type:ref.kind, title:ref.title, cover:ref.cover, art:p.art || ""}
        }
        acceptNamedCollectionsRoute(function() {
            if (ref.route === "theatre-detail") {
                win.openWorld("Theatre")
                win.openTheatreSeries(theatreOpenItem)
            } else if (ref.route === "book-detail") {
                win.openWorld("Biblio")
                win.openBook(p.book)
            } else {
                win.openWorld("Tankoban")
                if (ref.route === "manga-detail") {
                    win.openSeries(ref.title, p.malId, {malId:p.malId, seriesId:ref.sourceId,
                        sourceSearchTitle:p.sourceSearchTitle || "", sourceSearchAliases:p.sourceSearchAliases || [],
                        sourceRequiredMarkers:p.sourceRequiredMarkers || []}, "")
                } else if (ref.route === "manga-weebcentral-detail") {
                    shellLayerFocus.remember(seriesLayer)
                    clearSeriesEditionProfile()
                    seriesLayer.legacyWeebCentral = true
                    seriesLayer.exactCollectionReference = ref
                    seriesLayer.resumeSeriesId = ""
                    seriesLayer.resumeChapterId = ""
                    seriesLayer.resumeVolumeId = ""
                    seriesLayer.requestedVolumeNumber = ""
                    seriesLayer.title = ref.title
                    seriesLayer.active = true
                } else if (ref.route === "comic-locg-detail") {
                    win._openComicSeriesReady({id:ref.sourceId, title:ref.title, cover:ref.cover, locgMeta:p.locgMeta || {}})
                } else if (ref.route === "comic-gcd-detail") {
                    var data = {gcdId:Number(ref.sourceId.substring(4)), title:ref.title, cover:ref.cover, year:ref.year, posts:p.posts || []}
                    if (data.posts.length) win._openPinnedGcdSeries(data)
                    else win._openGcdSeriesReady(data, true)
                } else if (ref.route === "comic-posts-detail") {
                    win.openUniverseComic({title:ref.title, cover:ref.cover, posts:p.posts})
                } else if (ref.route === "comic-pack-detail") {
                    win.openPackSeries({seriesId:ref.sourceId, seriesTitle:ref.title})
                } else if (ref.route === "comic-tag-detail") {
                    shellLayerFocus.remember(westernLayer)
                    westernLayer.baked = null
                    westernLayer.title = ref.title
                    westernLayer.tagId = Number(p.tagId || 0)
                    westernLayer.tagSlug = p.tag
                    westernLayer.resumeChapterId = ""
                    westernLayer.active = true
                }
            }
        })
    }
    CollectionsUi.CollectionsPanel {
        id: collectionsPanel
        parent: dockScene
        anchors.fill: parent
        z: 58.6
        onMinimizeRequested: win.minimizeShell()
        onFullscreenRequested: win.toggleFullscreenShell()
        onQuitRequested: win.requestApplicationQuit()
        nativeStore: typeof NamedCollections !== "undefined" ? NamedCollections : null
        wallpaperItem: wall
        bottomInset: taskbar.visible ? taskbar.closedSize + taskbar.bottomGap + 16 : 24
        vinylOpenStates: win.vinylCollectionOpenStates
        vinylOpenPending: !!win.namedCollectionsOpening
        onOpenReferenceRequested: reference => win.openNamedCollectionReference(reference)
        onVinylOpenCancelRequested: win.cancelNamedCollectionsOpen()
        onCollectionIdChanged: win.resetNamedCollectionVisit()
        onPickerActiveChanged: if (pickerActive) win.cancelNamedCollectionsOpen()
        onDeleteActiveChanged: if (deleteActive) win.cancelNamedCollectionsOpen()
        onPendingChangesChanged: if (pendingChanges) win.cancelNamedCollectionsOpen()
        onNavigationCanceled: win.namedCollectionsNavigation = null
        onClosed: restoreDockFocus => {
            win.cancelNamedCollectionsOpen()
            var continuation = win.namedCollectionsNavigation
            win.namedCollectionsNavigation = null
            var profileGeneration = win.namedCollectionsProfileGeneration
            if (continuation) {
                shellLayerFocus.discard(collectionsPanel)
                Qt.callLater(function() {
                    if (profileGeneration === win.namedCollectionsProfileGeneration) continuation()
                })
            } else if (restoreDockFocus) shellLayerFocus.restore(collectionsPanel)
            else shellLayerFocus.discard(collectionsPanel)
        }
    }
    Connections {
        target: typeof NamedCollectionsProfileScope !== "undefined" ? NamedCollectionsProfileScope : null
        function onStoresAboutToChange() {
            essentialInstallDialog.close()
            win.namedCollectionsProfileGeneration++
            win.clearDockPickReturns()
            win.resetNamedCollectionVisit()
            win.namedCollectionsNavigation = null
            win.namedCollectionsReturn = null
            collectionsPanel.profileChanged()
        }
    }
    Connections {
        target: win.vinylWorld
        function onNamedCollectionOpened(success, state) {
            if (!win.namedCollectionsOpening) return
            if (!success) {
                win.failNamedCollectionVinylOpen(state)
                return
            }
            win.acceptNamedCollectionsRoute(function() { win.openWorld("Vinyl") })
        }
        function onNamedCollectionBackRequested() { win.restoreNamedCollectionsReturn() }
        function onExternalDetailBackRequested() {
            if (!win.returnToVault("vinyl")) win.restoreUniverseFromVinyl()
        }
        function onVaultMusicCopyRequested(groupKey, fileId) {
            if (!win.vaultReturnIs("vinyl") || !win.vinylProfileActive) return
            const path = VaultLibrary.availableMusicPath(groupKey, fileId)
            if (path) win.openLocalMedia([path])
            else localLaunchToast.flash(qsTr("This track is no longer available from Vault."), false)
        }
    }

    property Item shellActivationItem: null
    readonly property var tvReaderLayerFocus: televisionMode ? shellLayerFocus : null

    // Keep one return target per open surface, not a second Back stack. Some pages
    // replace one another and others park an underlying page without destroying it.
    QtObject {
        id: shellLayerFocus
        readonly property var openers: new Map()
        property int generation: 0

        function capture(layer, invoker) {
            if (invoker === undefined && win.namedCollectionsRouteBypass && win.namedCollectionsReturn)
                return win.namedCollectionsReturn.cardOpener
            return FocusContainment.captureOpener(win, layer,
                invoker === undefined ? win.shellActivationItem || win.activeFocusItem : invoker)
        }
        function remember(layer, invoker, snapshot) {
            const saved = snapshot || capture(layer, invoker)
            openers.set(layer, saved)
            generation++
            return saved.item
        }
        function discard(layer) { openers.delete(layer) }
        function restore(layer, routeFallback) {
            const snapshot = openers.get(layer)
            discard(layer)
            const closingGeneration = ++generation
            Qt.callLater(function() {
                if (closingGeneration !== generation) return
                FocusContainment.restoreOpener(snapshot, win.televisionMode, function(reason) {
                    if (!routeFallback || !routeFallback(reason)) win.focusReopenedSurface(reason)
                })
            })
        }
        function enter(surface) {
            if (!win.televisionMode || !surface) return
            const openingGeneration = generation
            Qt.callLater(function() {
                // Loader.onLoaded can run before its visible binding settles.
                if (generation !== openingGeneration || !surface || !surface.visible || !surface.enabled) return
                if (surface.focusTvTitleEntry && surface.focusTvTitleEntry()) return
                const active = win.activeFocusItem
                if (active !== surface && FocusContainment.isWithin(active, surface) && active.activeFocusOnTab)
                    return
                FocusContainment.first(surface, Qt.TabFocusReason)
            })
        }
    }

    function focusReopenedSurface(reason) {
        // Ask the existing policy which page is exposed; never select a covered world.
        const action = ShellBackPolicy.actionFor(win.shellEscapeState())
        const surfaces = {
            accountFlyout: accountFlyout, accountCenter: accountCenter, openRecent: openRecentPanel,
            watchPartyJoin: watchPartyJoinSheet.contentItem, wallpaper: wallpaperLayer.item,
            collections: collectionsPanel, developerTools: developerToolsLayer.item,
            update: updateLayer.item, historyStats: historyStatsLayer.item, yourFeria: yourFeriaLayer.item,
            syncCenter: syncCenterLayer.item, extensions: extensionsLayer.item, vault: vaultLayer.item,
            downloads: downloadsLayer.item, book: bookLayer.item, series: seriesLayer.item,
            western: westernLayer.item, comicSeries: comicSeriesLayer.item,
            theatreSeries: theatreSeriesLayer.item, universe: universeLayer.item,
            search: searchLayer.item, worldSearch: worldSearchLayer.item,
            continueSeeAll: continueSeeAllLayer.item, feria: feriaLayer.item,
            genre: genreLayer.item, genreIndex: genreIndexLayer.item,
            biblioGenre: biblioGenreLayer.item, biblioGenreIndex: biblioGenreIndexLayer.item,
            theatreGenre: theatreGenreLayer.item, theatreGenreIndex: theatreGenreIndexLayer.item,
            onePieceArc: onePieceArcLayer.item, onePieceAtlasTransient: universeLayer.item,
            locgPublisher: locgPublisherLayer.item, comicIndex: comicIndexLayer.item, comicBoard: comicBoardLayer.item,
            player: playerLayer.item, bookReader: bookReaderLayer.item,
            taskbar: taskbar, vinylHud: shellVinylHud, stremioSync: stremioPanel
        }
        const surface = surfaces[action]
        if (surface && surface.visible && surface.enabled) {
            if (!FocusContainment.first(surface, reason)) surface.forceActiveFocus(reason)
            return
        }
        if (action === "consume") return
        if (win.focusCurrentWorldEntry(reason)) return
        const homeFocused = reason === Qt.MouseFocusReason
            ? FocusContainment.first(page, reason) || FocusContainment.first(topbar, reason)
            : win.focusHomePrimary()
        if (!homeFocused) win.recoverKeyboardFocus()
    }

    // Escape has one shell entry point. ShellBackPolicy owns precedence; each selected
    // surface still owns the meaning of Back/Escape so session, progress and overlay
    // semantics cannot be bypassed by a parallel root-level close path.
    function shellEscapeState() {
        var rec = (typeof Sessions !== "undefined" && Sessions && Sessions.activeId)
                ? Sessions.get(Sessions.activeId) : ({})
        return {
            transitioning: fullscreenTransition.transitioning,
            bootVisible: boot.visible,
            accountHostVisible: accountHost.visible,
            feedbackActive: feedbackLayer.active,
            identityCeremonyOpen: identityCeremonyDialog.opened,
            watchPartyJoinOpen: watchPartyJoinSheet.opened,
            wallpaperActive: wallpaperLayer.active,
            dlnaPopupVisible: dlnaSharePopup.visible,
            accountFlyoutVisible: accountFlyout.visible,
            accountCenterVisible: accountCenter.visible,
            openRecentOpen: openRecentPanel.open,
            taskbarOpen: taskbar.open,
            vinylHudOpen: shellVinylHud.visible && !!win.vinylWorld
                && win.vinylWorld.hudAtShell && win.vinylWorld.hudOpen,
            collectionsModalOpen: collectionsPanel.pickerActive || collectionsPanel.deleteActive,
            collectionsActive: collectionsPanel.showing,
            stremioSyncOpen: stremioPanel.shown,
            activeSessionKind: rec && rec.contentKind ? String(rec.contentKind) : "",
            playerOpen: win.playerOpen && !win.playerMini,
            bookReaderActive: bookReaderLayer.active,
            vaultComicActive: vaultComicLayer.active,
            comicReaderActive: win.embeddedComicReaderOpen(),
            developerToolsActive: developerToolsLayer.active,
            updateActive: updateLayer.active,
            historyStatsActive: historyStatsLayer.active,
            yourFeriaActive: yourFeriaLayer.active,
            syncCenterActive: syncCenterLayer.active,
            extensionsActive: extensionsLayer.active,
            feriaActive: feriaLayer.open,
            vaultActive: vaultLayer.open,
            downloadsActive: downloadsLayer.active,
            profileActive: phoneShell.profileActive,
            bookActive: bookLayer.active,
            audiobookActive: audiobookFlow.active,
            theatreSeriesActive: theatreSeriesLayer.active,
            westernActive: westernLayer.active,
            seriesActive: seriesLayer.active,
            onePieceArcActive: onePieceArcLayer.active,
            onePieceAtlasTransientOpen: universeLayer.active
                    && universeLayer.extensionId === "com.colosseum.universe.onepiece"
                    && universeLayer.item
                    && universeLayer.item.atlasTransientOpen === true,
            universeActive: universeOpening.active || (universeLayer.active && !universeLayer.parkedForVinyl),
            searchActive: searchLayer.active,
            worldSearchActive: worldSearchLayer.active || (worldStack.current === "Vinyl" && win.vinylWorld && win.vinylWorld.searchOpen),
            comicSeriesActive: comicSeriesLayer.active,
            locgPublisherActive: locgPublisherLayer.active,
            comicIndexActive: comicIndexLayer.active,
            comicBoardActive: comicBoardLayer.active,
            continueSeeAllActive: continueSeeAllLayer.active,
            theatreGenreActive: theatreGenreLayer.active,
            theatreGenreIndexActive: theatreGenreIndexLayer.active,
            biblioGenreActive: biblioGenreLayer.active,
            biblioGenreIndexActive: biblioGenreIndexLayer.active,
            genreActive: genreLayer.active,
            genreIndexActive: genreIndexLayer.active,
            worldOpen: worldStack.current !== ""
        }
    }
    function embeddedComicReaderOpen() {
        return !!((seriesLayer.active && seriesLayer.item && String(seriesLayer.item.openChapterId || "").length)
               || (westernLayer.active && westernLayer.item && String(westernLayer.item.openChapterId || "").length)
               || (comicSeriesLayer.active && comicSeriesLayer.item && String(comicSeriesLayer.item.openChapterId || "").length))
    }
    function requestPlayerEscape() {
        if (win.smartPickPlayerPending) { win.closePlayer(); return }
        var rec = Sessions.get(Sessions.activeId)
        if (playerLayer.active && playerLayer.item && playerLayer.item.requestEscape) {
            playerLayer.item.requestEscape()
            return
        }
        if (rec && rec.contentKind === "movie") { win.minimizePlayer(); return }
        if (win.playerOpen) win.closePlayer()
    }
    function requestBookReaderEscape() {
        var rec = Sessions.get(Sessions.activeId)
        if (bookReaderLayer.active && bookReaderLayer.item && bookReaderLayer.item.requestEscape) {
            bookReaderLayer.item.requestEscape()
            return
        }
        if (win.isReaderWindow(rec)) { win.closeBookReaderSession(); return }
        if (bookReaderLayer.active) win.closeBookReader()
    }
    function requestUniverseEscape() {
        if (universeLayer.active && universeLayer.item && universeLayer.item.requestEscape
                && universeLayer.item.requestEscape()) {
            return
        }
        win.closeUniverse()
    }
    function requestComicReaderEscape() {
        if (vaultComicLayer.active && vaultComicLayer.item && vaultComicLayer.item.requestEscape) {
            vaultComicLayer.item.requestEscape(); return
        }
        if (comicSeriesLayer.active && comicSeriesLayer.item
                && String(comicSeriesLayer.item.openChapterId || "").length
                && comicSeriesLayer.item.requestReaderEscape) {
            comicSeriesLayer.item.requestReaderEscape(); return
        }
        if (westernLayer.active && westernLayer.item
                && String(westernLayer.item.openChapterId || "").length
                && westernLayer.item.requestReaderEscape) {
            westernLayer.item.requestReaderEscape(); return
        }
        if (seriesLayer.active && seriesLayer.item
                && String(seriesLayer.item.openChapterId || "").length
                && seriesLayer.item.requestReaderEscape) {
            seriesLayer.item.requestReaderEscape(); return
        }
        var rec = Sessions.get(Sessions.activeId)
        if (rec && rec.contentKind === "comic") win.closeSession(rec.id)
    }
    function requestOnePieceAtlasEscape() {
        if (universeLayer.active
                && universeLayer.extensionId === "com.colosseum.universe.onepiece"
                && universeLayer.item
                && universeLayer.item.requestEscape)
            universeLayer.item.requestEscape()
    }
    function cancelPendingIdentityCeremony() {
        if (win.pendingIdentityRoute && win.pendingIdentityRoute.vinylImport && win.vinylWorld)
            win.vinylWorld.session.cancelImportIdentity(true)
        win.pendingIdentityRoute = null
        identityCeremonyDialog.close()
    }
    readonly property var shellInputMethod: Qt.inputMethod
    // TV: the remote leaving a text field must also release Android's keyboard, or its
    // Back callback swallows the next remote Back (PlatformRuntime.dismissKeyboard).
    property bool _tvFocusWasEditable: false
    onActiveFocusItemChanged: {
        if (!win.televisionMode || !PlatformRuntime.android) return
        const item = win.activeFocusItem
        const editable = !!item && item.cursorPosition !== undefined && item.readOnly !== true
        if (win._tvFocusWasEditable && !editable)
            PlatformRuntime.dismissKeyboard()
        win._tvFocusWasEditable = editable
    }
    property Item activePortraitRowIndex: null
    // Native C++ (Android Back) invokes this exact zero-argument entry; keep it parameterless.
    function handleEscape() { win.handleShellBack(true) }
    function handleShellBack(keyboardBack) {
        if (keyboardBack && win.tvDockHasFocus && win.tvBrowseFocusAvailable) {
            win.returnFromTvDock()
            return
        }
        const worldKeyboardBack = keyboardBack && (win.televisionMode || !win.androidHost)
        if (theatreRemoval.shown) {
            theatreRemoval.closeRequested()
            return
        }
        var keyboard = win.shellInputMethod
        if (win.androidHost && !win.phonePreviewActive && keyboard.visible) {
            keyboard.hide()
            return
        }
        if (essentialInstallDialog.visible) {
            essentialInstallDialog.close()
            return
        }
        if (universeTrailer.active) {
            win.closeUniverseTrailer()
            return
        }
        if (songVisit.visible) { win.vinylWorld.goBack(); return }
        if (win.activePortraitRowIndex?.dismissPortraitIndex()) return
        win.cancelCatalogueRoute();
        var action = ShellBackPolicy.actionFor(win.shellEscapeState())
        if (["continueSeeAll", "world", "homeTop"].includes(action) && win.cancelPendingVinylContinueOpen())
            return
        if (win.androidHost && !win.phonePreviewActive) {
            if (action === "consume" && !fullscreenTransition.transitioning && !boot.visible
                    && accountHost.requestNuvioSignInBack())
                return
            if (action === "stremioSync" && stremioPanel.requestNuvioSignInBack())
                return
        }
        switch (action) {
        case "consume": return
        case "feedback": win.closeFeedback(); return
        case "cancelIdentityCeremony": identityCeremonyDialog.cancelRequested(); return
        case "watchPartyJoin": watchPartyJoinSheet.close(); return
        case "wallpaper": win.closeWallpaperSearch(); return
        case "dlnaPopup": dlnaSharePopup.close(); return
        case "accountFlyout": accountFlyout.close(); return
        case "accountCenter": accountCenter.close(); return
        case "openRecent": openRecentPanel.open = false; return
        case "collections": collectionsPanel.requestEscape(); return
        case "taskbar": taskbar.open = false; return
        case "vinylHud":
            if (!win.vinylWorld.requestOverlayBack()) win.vinylWorld.minimiseHud(false)
            return
        case "stremioSync": win.closeStremioSyncPanel(); return
        case "player": win.requestPlayerEscape(); return
        case "bookReader": win.requestBookReaderEscape(); return
        case "comicReader": win.requestComicReaderEscape(); return
        case "developerTools": win.closeDeveloperToolsPage(); return
        case "update": win.closeUpdatePage(); return
        case "historyStats": win.closeHistoryStatsPage(); return
        case "yourFeria": win.closeYourFeriaPage(); return
        case "syncCenter":
            if (syncCenterLayer.item && syncCenterLayer.item.requestEscape)
                syncCenterLayer.item.requestEscape()
            else
                win.closeSyncCenterPage()
            return
        case "extensions":
            if (extensionsLayer.item && extensionsLayer.item.requestEscape
                    && extensionsLayer.item.requestEscape()) return
            win.closeExtensionsPage(); return
        case "feria":
            if (feriaLayer.item && !feriaLayer.awaitingBrowser) feriaLayer.item.back()
            else win.closeFeriaPage()
            return
        case "vault": win.vaultBack(); return
        case "downloads":
            if (audiobookFlow.replacingDownload) audiobookFlow.back()
            else if (!downloadsLayer.item?.requestEscape()) win.closeDownloadsPage()
            return
        case "profile": phoneShell.closeProfilePage(); return
        case "book": if (!bookLayer.item?.closeSources()) win.closeBook(); return
        case "audiobook": audiobookFlow.back(); return
        case "theatreSeries":
            // Native Back (PF-03) closes the title's visible transient first (episode
            // context, Sources context/extension menu/sheet, episode jump, season menu);
            // only an unconsumed Back leaves the title. Desktop Escape keeps its key routes.
            if (win.androidHost && theatreSeriesLayer.item
                    && theatreSeriesLayer.item.requestEscape
                    && theatreSeriesLayer.item.requestEscape()) return
            win.closeTheatreSeries(); return
        case "western":
            if (westernLayer.item && westernLayer.item.dismissIssueRemoval
                    && westernLayer.item.dismissIssueRemoval()) return
            win.closeWestern(); return
        case "series": win.closeSeries(); return
        case "onePieceArc": win.closeOnePieceArc(); return
        case "onePieceAtlasTransient": win.requestOnePieceAtlasEscape(); return
        case "universe": win.requestUniverseEscape(); return
        case "search": win.closeSearch(); return
        case "worldSearch":
            if (worldStack.current === "Vinyl" && win.vinylWorld && win.vinylWorld.searchOpen)
                win.vinylWorld.goBack()
            else win.closeWorldSearch()
            return
        case "comicSeries": win.closeComicSeries(); return
        case "locgPublisher": win.closeLocgPublisher(); return
        case "comicIndex": win.closeComicArchive(); return
        case "comicBoard": win.closeComicArchiveBoard(); return
        case "continueSeeAll": win.closeContinueSeeAll(); return
        case "theatreGenre": win.closeTheatreGenre(); return
        case "theatreGenreIndex": win.closeTheatreGenreIndex(); return
        case "biblioGenre": win.closeBiblioGenre(); return
        case "biblioGenreIndex": win.closeBiblioGenreIndex(); return
        case "genre": win.closeGenre(); return
        case "genreIndex": win.closeGenreIndex(); return
        case "world":
            if (worldStack.current === "Vinyl" && win.vinylWorld
                    && win.vinylWorld.goBack && win.vinylWorld.goBack()) return
            if (win.restoreUniverseFromVinyl()) return
            if (worldKeyboardBack) {
                // Only after overlays/readers/details have had their existing first claim.
                for (let i = 0; i < worldRepeater.count; ++i) {
                    const loader = worldRepeater.itemAt(i)
                    if (loader?.visible && loader.item?.orderedKeyboardRoute) {
                        if (loader.item.returnToKeyboardTabs()) return
                        win.closeWorld(true)
                        return
                    }
                }
            }
            win.closeWorld()
            return
        default: // "homeTop": Back never quits (Ctrl+Q does)
            if (worldKeyboardBack && homeUniverses.returnToKeyboardTabs()) return
            homeUniverses.keyboardRouteFromTop = false
            win.goHomeTop()
            return
        }
    }
    Shortcut {
        sequences: escapeCommand.sequences
        autoRepeat: worldStack.current !== "Vinyl" && !(win.televisionMode && win.playerOpen)
        enabled: !(feriaLayer.open && feriaLayer.item && feriaLayer.item.hostFullScreenActive)
        onActivated: escapeCommand.invoke("shortcut")
    }
    // Backspace is Back too (world-feel Slice 6). Text fields keep it (they claim it before any
    // shortcut), and the Vault keeps its own Backspace (folder up), so it is off while Vault is open.
    Shortcut {
        sequence: "Backspace"
        autoRepeat: worldStack.current !== "Vinyl"
        enabled: !vaultLayer.open
        onActivated: escapeCommand.invoke("backspace")
    }

    Shortcut {
        sequence: "Back"
        autoRepeat: false
        enabled: worldStack.current === "Vinyl"
        onActivated: escapeCommand.invoke("back")
    }

    // The mouse's Back button is Back too (world-feel Slice 6). A full-window item that only
    // accepts the Back button: every other button, hover and wheel pass straight through it.
    Item {
        anchors.fill: parent
        z: 100000
        TapHandler {
            // Qt WebEngine already handles both mouse history buttons. A
            // shell Back here parks the page before Chromium can navigate.
            enabled: !win.feriaBrowserOwnsShortcuts
            // acceptedButtons filters mouse buttons only; touch would otherwise trigger Back.
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.BackButton
            onTapped: escapeCommand.invoke("mouseBack")
        }
    }

    // Home is the bottom of the Back ladder: scroll Home to its top and focus its first control.
    function goHomeTop() {
        if (win.guardNamedCollectionsNavigation(function() { win.goHomeTop() })) return

        homeGlide.toTop()
        win.focusHomePrimary()
    }
    Shortcut {
        sequences: quitCommand.sequences
        // Keep the same Quit command in detached browser and inspector windows.
        context: win.feriaDesktopOwnsShortcuts || feriaSessionDeck.item?.inspector?.active
            ? Qt.ApplicationShortcut : Qt.WindowShortcut
        onActivated: quitCommand.invoke("shortcut")
    }

    function focusHomePrimary() {
        if (!page.visible || !page.enabled)
            return false
        if (win.televisionMode && topbar.focusFirst())
            return true
        if (homePageSpatialNav.focusNamed("homeWidgetPage_" + homeWidgetCarousel.currentIndex, Qt.TabFocusReason))
            return true
        return homeTopSpatialNav.focusNamed("modePillFocus_Tankoban", Qt.TabFocusReason)
    }
    function focusCurrentWorldEntry(reason) {
        for (let i = 0; i < worldRepeater.count; ++i) {
            const loader = worldRepeater.itemAt(i)
            if (loader && loader.visible && loader.item) {
                if (reason !== Qt.MouseFocusReason && typeof loader.item.focusEntry === "function")
                    return loader.item.focusEntry()
                return FocusContainment.first(loader.item, reason)
            }
        }
        return false
    }

    // ── Keyboard ignition (Arc 41 repair) ──────────────────────────────────────────
    // Qt Quick starts a Tab traversal only from an item that BOTH holds focus and has
    // activeFocusOnTab. On a cold launch nothing in the shell claims focus, so the
    // window's contentItem holds it — and contentItem.activeFocusOnTab is false. Every
    // focus-dependent key (Tab, Backtab, the arrows) therefore died on arrival, while the
    // ApplicationShortcut chords kept working because Qt's shortcut map never consults
    // focus. That asymmetry was the whole bug: Arc 41's chain, controllers and focus rings
    // were all correct, with no origin to start from.
    //
    // This item is the missing origin. It holds focus at rest and paints nothing, so a
    // mouse user is never greeted by a focus ring; the first navigation key hands focus to
    // the first real control, and from there Arc 41's own machinery carries it.
    Item {
        id: keyboardIgnition
        objectName: "keyboardIgnition"
        width: 0
        height: 0
        focus: true
        // Deliberately NOT activeFocusOnTab: the origin must never become a stop in the
        // chain, or Tab would eventually cycle back into an invisible item.

        readonly property var navigationKeys: [
            Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Up, Qt.Key_Down,
            Qt.Key_Left, Qt.Key_Right, Qt.Key_Home, Qt.Key_End
        ]

        // Directional ignition follows the page's explicit focus origin. Tab/Backtab keeps
        // the conventional focus chain as a secondary accessibility route.
        function ignite(key, modifiers) {
            var directional = key === Qt.Key_Up || key === Qt.Key_Down
                || key === Qt.Key_Left || key === Qt.Key_Right
            if (directional && win.focusHomePrimary())
                return true
            if (!win.contentItem)
                return false
            var backward = key === Qt.Key_Backtab
                || (key === Qt.Key_Tab && (modifiers & Qt.ShiftModifier) !== 0)
            var first = win.contentItem.nextItemInFocusChain(!backward)
            if (!first || first === keyboardIgnition || first === win.contentItem)
                return false
            first.forceActiveFocus(backward ? Qt.BacktabFocusReason : Qt.TabFocusReason)
            return true
        }

        Keys.onPressed: (event) => {
            if (keyboardIgnition.navigationKeys.indexOf(event.key) < 0)
                return
            if (keyboardIgnition.ignite(event.key, event.modifiers))
                event.accepted = true
        }
    }

    // Keyboard focus is dead when no live control owns it. Three ways that happens here:
    // nothing has claimed it yet (a cold launch), it fell back to the window's contentItem,
    // or — the one that actually strands the running shell — it is still held by an item
    // that has since been hidden or disabled. Onboarding leaves focus on a hidden control
    // when it dismisses, and the layer closers (closeVaultPage, closeExtensionsPage and
    // friends) deactivate a Loader the same way. A hidden owner is worse than no owner:
    // Qt keeps delivering keys to it, and it traverses nothing, so every navigation key
    // disappears into an item the user cannot see.
    // This has to be a BINDING, not a function called from onActiveFocusItemChanged. The
    // stranding case never changes activeFocusItem at all — the same item keeps focus and
    // simply goes invisible — so no focus signal is emitted and a change handler would
    // never re-run. Reading visible/enabled here makes them binding dependencies, so the
    // shell notices the moment its focus owner stops being real.
    readonly property bool keyboardFocusDead: {
        var item = win.activeFocusItem
        if (!item || item === win.contentItem)
            return true
        return item.visible !== true || item.enabled !== true
    }

    function recoverKeyboardFocus() {
        if (!win.keyboardFocusDead)
            return
        // A focused HUD control disappears when the video player hides its chrome.
        // Keep playback keys in the player until the player itself closes.
        const player = playerLayer.item
        if (win.playerOpen && !win.playerMini && player && player.visible && player.enabled)
            player.forceActiveFocus(Qt.OtherFocusReason)
        else if (!(win.televisionMode && !boot.visible && win.tvBrowseFocusAvailable
                   && !taskbar.pickerShown && win.focusHomePrimary()))
            keyboardIgnition.forceActiveFocus(Qt.OtherFocusReason)
    }

    // Let a newly opened surface set its focus before recovering an abandoned one.
    onKeyboardFocusDeadChanged: {
        if (win.keyboardFocusDead)
            Qt.callLater(win.recoverKeyboardFocus)
    }

    // The secret developer door: F11 flips the whole shell between fullscreen (Colosseum's
    // public identity) and the frameless developer window. Application-scoped so it works on
    // home, world pages, readers, overlays, and active playback alike. The native store is the
    // single authority — it exits PiP first if needed, then toggles the base mode.
    Shortcut {
        sequences: fullscreenCommand.sequences
        enabled: !win.feriaDesktopOwnsShortcuts
        context: Qt.ApplicationShortcut
        onActivated: fullscreenCommand.invoke("shortcut")
    }

    // Minimize the OS surface to the taskbar — "get it off my screen" WITHOUT quitting (the shell
    // keeps running, art stays warm). Windows restores it to whatever base mode it held before
    // minimizing (fullscreen or the developer window), so no forced snap-back is needed.
    function minimizeShell() { win.showMinimized() }
    // Topbar fullscreen toggle — the same shell flip as the F11 developer door
    // (WindowModeStore stays the single native authority for the mode).
    function toggleFullscreenShell() {
        if (!win.phonePreviewActive && typeof WindowMode !== "undefined" && !fullscreenTransition.transitioning)
            fullscreenTransition.begin()
    }

    // ---- navigation: open a medium's world page over the persistent wallpaper ----
    // Each visited mode keeps ONE live Loader (created on first entry, never destroyed); navigating
    // Home or between modes just toggles visibility. So returning to a mode shows the already-loaded
    // world with its covers INTACT instead of re-downloading them. Real mode pages route to their
    // own QML; unbuilt modes fall back to DemoWorld.qml.
    // The phone shell uses this registry for its Home and world navigation.
    readonly property var worldDefinitions: [
        { name: "Home",     source: "",                icon: "../assets/icons/colosseum.svg" },
        { name: "Theatre",  source: "TheatreWorld.qml",  icon: "../assets/icons/projector-theatre.svg" },
        { name: "Tankoban", source: "TankobanWorld.qml", icon: "../assets/icons/comic-book.svg" },
        { name: "Biblio",   source: "BiblioWorld.qml",   icon: "../assets/icons/book-library.svg" }
    ].concat(androidHost && vinylEnabled ? [{ name: "Vinyl", source: "vinyl/VinylAppWorld.qml", icon: "../assets/icons/music.svg" }] : [])
    function worldSourceFor(medium) {
        if (medium === "Vinyl" && vinylEnabled) return "vinyl/VinylAppWorld.qml"
        for (var i = 0; i < win.worldDefinitions.length; ++i)
            if (win.worldDefinitions[i].name === medium)
                return win.worldDefinitions[i].source
        return "DemoWorld.qml"
    }
    function ensureFeriaRuntime() {
        if (win.feriaComingSoon !== false || !win.feriaAvailable) return false
        if (!win.feriaRuntimeReady)
            win.feriaRuntimeReady = true
        return true
    }
    function parkFeria(preserveSnapshot) {
        var preserve = preserveSnapshot !== false
        if (!preserve) {
            feriaReturnSnapshot = null
        } else if (feriaLayer.open && feriaLayer.item && feriaLayer.item.navigationSnapshot) {
            feriaReturnSnapshot = feriaLayer.item.navigationSnapshot()
        }
        if (win.activeBrowserSessionId.length > 0) {
            win.parkingBrowserForWorld = true
            Sessions.switchTo("")
            win.parkingBrowserForWorld = false
        }
        if (feriaLayer.open) feriaLayer.open = false
    }
    function restoreFeriaIfReady() {
        if (win.activeBrowserSessionId.length > 0) return false
        if (!feriaLayer.open || !feriaReturnSnapshot || !feriaLayer.item
                || !feriaLayer.item.restoreNavigationSnapshot)
            return false
        var snapshot = feriaReturnSnapshot
        if (!feriaLayer.item.restoreNavigationSnapshot(snapshot))
            return false
        feriaReturnSnapshot = null
        return true
    }
    function switchWorldFromDockMap(world) {
        if (win.guardNamedCollectionsNavigation(function() { win.switchWorldFromDockMap(world) })) return
        taskbar.open = false
        win.cancelCatalogueRoute()
        win.bookRouteGeneration += 1
        win.pendingBookReturn = null
        if (win.smartPickPlayerPending) win.closePlayer()
        win.clearBrowsingPages()
        vaultLayer.returnContext = null
        if (world === "vault") win.openVaultPage()
        else {
            vaultLayer.active = false
            win.openWorld(world.charAt(0).toUpperCase() + world.slice(1))
        }
    }
    function openWorld(medium, biblioTab) {
        win.cancelPendingVinylContinueOpen()
        if (win.guardNamedCollectionsNavigation(function() { win.openWorld(medium, biblioTab) })) return
        win.cancelCatalogueRoute()
        // These worlds are not available in this release, including through indirect callers.
        var requestedWorld = String(medium || "").trim().toLowerCase()
        if ((requestedWorld === "feria" && win.feriaComingSoon !== false) || (requestedWorld === "vinyl" && !win.vinylEnabled)) return
        if (vaultLayer.showingFolderScan) win.closeVaultPage()
        if (requestedWorld === "home" || requestedWorld === "universes") {
            universeOpening.cancel()
            universeLayer.active = false
            win.showHome()
            if (requestedWorld === "universes")
                Qt.callLater(function() {
                    if (page.visible && page.enabled) homeUniverses.showUniverses()
                })
            return
        }
        if (medium !== "Vinyl") {
            win.pendingUniverseVinyl = null
            universeLayer.parkedForVinyl = false
            if (win.vinylWorld) win.vinylWorld.externalDetailReturnDepth = -1
        }
        if (medium === "Feria") { win.openFeriaPage(); return }
        developerToolsLayer.active = false
        if (win.parkFeria) win.parkFeria(true)
        if (medium === "Biblio" && biblioTab === "books" && audiobookFlow.world)
            audiobookFlow.world.activeTab = "books"
        var found = false
        for (var i = 0; i < openModes.count; i++)
            if (openModes.get(i).mode === medium) { found = true; break }
        if (!found) openModes.append({ mode: medium })   // first visit → create its keep-alive Loader
        worldStack.current = medium
        currentSurface = medium
        phoneShell.recordWorldOpened(medium)
        setGuiStallContext("navigate", String(medium))
        refreshWallpaper()
    }
    // Vault identity door: reuse the already-owned world entry points. The Vault never edits a
    // world page or invents a second reader route; it only hands over a certain identity.
    function openVaultIdentity(identity) {
        if (!identity || !identity.world) return
        if (identity.world === "Biblio" && identity.medium) {
            win.openVaultBiblio(identity)
            return
        }
        if (identity.world === "Vinyl") {
            if (!win.vinylEnabled || !win.vinylProfileActive || !vaultLayer.open) return
            win.pendingVaultMusic = identity
            vaultMusicOpenTimeout.restart()
            if (!win.vinylWorld) {
                let added = false
                for (let i = 0; i < openModes.count; ++i)
                    if (openModes.get(i).mode === "Vinyl") added = true
                if (!added) openModes.append({mode: "Vinyl"})
            }
            win.applyVaultMusic()
            return
        }
        if (!identity.identityId) return
        var source = String(identity.source || "")
        var sid = String(identity.identityId || "")
        if (identity.world === "Tankoban") {
            const mal = win.canonicalMalId(sid)
            if (identity.vaultMangaGroupKey && mal) {
                win.parkVaultFor("tankoban")
                win.openWorld("Tankoban")
                win.openSeries(identity.title || identity.vaultMangaTitle, mal, {
                    vaultMangaGroupKey: identity.vaultMangaGroupKey,
                    sourceSearchAliases: identity.vaultMangaTitle ? [identity.vaultMangaTitle] : []
                })
                return
            }
            win.closeVaultPage(false)
            win.openWorld("Tankoban")
            if (source === "COMICS")
                win.openGcdSeries({ gcdId: Number(sid.replace(/^comics:/, "")), title: identity.title || "" })
            else
                win.openSeries(identity.title || "")
        } else if (identity.world === "Theatre") {
            win.parkVaultFor("theatre")
            win.openWorld("Theatre")
            win.openTheatreSeries({ id: sid.replace(/^imdb:/, ""), type: identity.type === "series" ? "series" : "movie",
                                    tmdbId: identity.tmdbId || 0, tvdbId: identity.tvdbId || 0,
                                    title: identity.title || "", cover: identity.coverUrl || "",
                                    resumeSources: identity.resumeSources || null })
        } else if (identity.world === "Biblio") {
            win.parkVaultFor("book")
            win.openWorld("Biblio")
            win.openBook({ id: sid, title: identity.title || "", synopsis: identity.synopsis || "" })
        }
    }
    function applyVaultMusic() {
        const pending = pendingVaultMusic
        if (!pending || !vinylWorld || !vinylWorld.hostReady || !vinylWorld.canEnterVinyl) return
        pendingVaultMusic = null
        vaultMusicOpenTimeout.stop()
        if (!vinylProfileActive || !vaultLayer.visible || !vaultLayer.item
                || vaultLayer.item.currentView !== "musicTracks" || vaultLayer.item.searchViewActive
                || !vaultLayer.item.currentMusic || vaultLayer.item.currentMusicKey !== pending.groupKey) return
        if (vinylWorld.openVaultMusicAlbum(pending.groupKey, pending.album, pending.copies)) {
            win.parkVaultFor("vinyl")
            win.openWorld("Vinyl")
        }
    }
    Timer {
        id: vaultMusicOpenTimeout
        interval: 12000
        onTriggered: win.pendingVaultMusic = null
    }
    function openVaultBiblio(identity) {
        if (identity.medium === "audio") {
            const copy = VaultLibrary.audiobookCopy(identity.fileId)
            if (identity.listen && !copy.available) {
                localLaunchToast.flash(qsTr("This audiobook is unavailable. Reconnect its drive and try again."), false)
                return
            }
            if (!copy.recordingKey) {
                if (identity.offline)
                    localLaunchToast.flash(qsTr("Reconnect the drive to open this audio file."), false)
                else if (identity.audiobook)
                    localLaunchToast.flash(qsTr("This audiobook is no longer available in Vault."), false)
                else
                    win.openLocalMedia([identity.path])
                return
            }
            win.parkVaultFor("audiobook")
            win.openWorld("Biblio", "books")
            if (!identity.listen) {
                audiobookFlow.openVaultCopy(identity.fileId, copy, identity.coverUrl, identity.synopsis)
            } else if (!audiobookFlow.playVaultFromHero(identity.fileId, copy, identity.coverUrl)) {
                win.returnToVault("audiobook")
                localLaunchToast.flash(qsTr("This audiobook could not be opened."), false)
            }
        } else if (identity.medium === "book") {
            win.parkVaultFor("book")
            win.openWorld("Biblio", "books")
            audiobookFlow.clear()
            win.openBook({ id: identity.identityId || identity.fileId, vaultFileId: identity.fileId,
                           vaultFileIds: identity.fileIds,
                           vaultIdentityId: identity.identityId, title: identity.title || "",
                           author: identity.author || "", cover: identity.coverUrl || "",
                           synopsis: identity.synopsis || "" })
        }
    }
    function closeWorld(restoreWorldPill) {
        if (win.guardNamedCollectionsNavigation(function() { win.closeWorld(restoreWorldPill) })) return

        if (win.androidHost && !win.desktopPresentation) return
        win.showHome(restoreWorldPill === true ? worldStack.current : "")
    }
    function showHome(returnMedium) {
        win.cancelPendingVinylContinueOpen()
        win.pendingUniverseVinyl = null
        win.cancelCatalogueRoute()
        win.parkFeria(true)
        worldStack.current = ""                           // hide all worlds; none destroyed
        currentSurface = "Home"
        phoneShell.recordWorldOpened("Home")
        setGuiStallContext("navigate", "Home")
        refreshWallpaper()
        homeUniverses.keyboardRouteFromTop = false
        if (win.televisionMode || returnMedium)
            Qt.callLater(function() {
                if (page.visible && win.tvBrowseFocusAvailable && !taskbar.pickerShown
                        && !(returnMedium && topbar.focusWorldPill(returnMedium)))
                    win.focusHomePrimary()
            })
    }

    function openGenre(name) {
        genreLayer.genreName = name
        if (genreLayer.active && genreLayer.item) genreLayer.item.genreName = name
        else genreLayer.active = true
    }
    function closeGenre() { genreLayer.active = false }

    // ---- genre INDEX (the "Explore" directory of all genres) — a layer below the genre page so a
    //      picked genre opens its GenrePage over the index. Reached from a genre widget's "Explore"
    //      or the genre page's "Explore" pill. ----
    function openGenreIndex() { genreIndexLayer.active = true }
    function closeGenreIndex() { genreIndexLayer.active = false }

    // ---- Continue see-all: the whole resume backlog, scoped per door (spec: haven
    //      docs/superpowers/specs/2026-07-11-colosseum-continue-see-all-design.md) ----
    function openContinueSeeAll(scope) {
        win.cancelPendingVinylContinueOpen()
        continueSeeAllLayer.scope = scope
        if (continueSeeAllLayer.active && continueSeeAllLayer.item) continueSeeAllLayer.item.scope = scope
        else continueSeeAllLayer.active = true
    }
    function closeContinueSeeAll() {
        if (win.cancelPendingVinylContinueOpen()) return
        continueSeeAllLayer.active = false
    }

    // Menu "Resume / Play": resume the series' current episode through the EXACT Continue path
    // when there's watch history; otherwise (fresh save / "Play") open the detail page to start.
    function resumeLibraryEntry(entry) {
        if (!entry) return
        var pid = String(entry.id || "")
        var list = (typeof Progress !== "undefined") ? Progress.recent("video", 0, true) : []
        for (var i = 0; i < list.length; i++) {
            var id = String(list[i].id || "")
            if (id === pid || id.indexOf(pid + ":") === 0) { win.resumeContinue(list[i]); return }
        }
        win.openCollectionEntry(entry)
    }
    // Menu "Mark watched / unwatched" (spec §4.3). Marking watched = "I'm done": clear Continue
    // AND Next Up (both derive from Progress) FIRST, then set the mark — forget() clears the mark
    // by design, so the ORDER matters. Unmark just reverses the flag; progress history stays.
    function markLibraryWatched(entry, watched) {
        if (!entry || typeof Progress === "undefined") return
        var id = String(entry.id || "")
        if (watched) { Progress.forget("video", id); Progress.setWatchedMark(id, true) }
        else { Progress.setWatchedMark(id, false) }
    }

    function openBiblioGenre(name) {
        biblioGenreLayer.genreName = name
        if (biblioGenreLayer.active && biblioGenreLayer.item) biblioGenreLayer.item.genreName = name
        else biblioGenreLayer.active = true
    }
    function closeBiblioGenre() { biblioGenreLayer.active = false }

    // ---- Biblio genre INDEX (the books "Explore" directory) — sits below BiblioGenrePage so a
    //      picked genre opens its page over the index (same layering law as the manga pair). ----
    function openBiblioGenreIndex() { biblioGenreIndexLayer.active = true }
    function closeBiblioGenreIndex() { biblioGenreIndexLayer.active = false }

    // ---- Theatre genre page + index: Theatre-owned twins of the manga pair above. The index
    //      layer sits BELOW the page layer so a picked genre opens its page over the index. ----
    function openTheatreGenre(kind, name) {
        theatreGenreLayer.mediaKind = kind
        theatreGenreLayer.genreName = name
        if (theatreGenreLayer.active && theatreGenreLayer.item) {
            theatreGenreLayer.item.mediaKind = kind
            theatreGenreLayer.item.genreName = name
        } else theatreGenreLayer.active = true
    }
    function closeTheatreGenre() { theatreGenreLayer.active = false }
    function openTheatreGenreIndex(kind) {
        theatreGenreIndexLayer.mediaKind = kind
        if (theatreGenreIndexLayer.active && theatreGenreIndexLayer.item)
            theatreGenreIndexLayer.item.mediaKind = kind
        theatreGenreIndexLayer.active = true
    }
    function closeTheatreGenreIndex() { theatreGenreIndexLayer.active = false }

    // ---- series detail: a layer over the current world page (opened from a Top-10 title tile) ----
    function clearSeriesEditionProfile() {
        seriesLayer.malId = ""
        seriesLayer.seriesIdOverride = ""
        seriesLayer.sourceSearchTitle = ""
        seriesLayer.sourceSearchAliases = []
        seriesLayer.sourceRequiredMarkers = []
        seriesLayer.vaultMangaGroupKey = ""
        if (seriesLayer.active && seriesLayer.item) {
            seriesLayer.item.malId = ""
            seriesLayer.item.seriesIdOverride = ""
            seriesLayer.item.sourceSearchTitle = ""
            seriesLayer.item.sourceSearchAliases = []
            seriesLayer.item.sourceRequiredMarkers = []
            if (seriesLayer.item.vaultMangaGroupKey !== undefined)
                seriesLayer.item.vaultMangaGroupKey = ""
        }
    }
    function applySeriesEditionProfile(profile, fallbackMalId) {
        clearSeriesEditionProfile()
        var p = profile || ({})
        seriesLayer.malId = String(p.malId || fallbackMalId || "")
        seriesLayer.seriesIdOverride = String(p.seriesId || "")
        seriesLayer.sourceSearchTitle = String(p.sourceSearchTitle || "")
        seriesLayer.sourceSearchAliases = p.sourceSearchAliases || []
        seriesLayer.sourceRequiredMarkers = p.sourceRequiredMarkers || []
        seriesLayer.vaultMangaGroupKey = String(p.vaultMangaGroupKey || "")
        if (seriesLayer.active && seriesLayer.item) {
            seriesLayer.item.malId = seriesLayer.malId
            seriesLayer.item.seriesIdOverride = seriesLayer.seriesIdOverride
            seriesLayer.item.sourceSearchTitle = seriesLayer.sourceSearchTitle
            seriesLayer.item.sourceSearchAliases = seriesLayer.sourceSearchAliases
            seriesLayer.item.sourceRequiredMarkers = seriesLayer.sourceRequiredMarkers
            if (seriesLayer.item.vaultMangaGroupKey !== undefined)
                seriesLayer.item.vaultMangaGroupKey = seriesLayer.vaultMangaGroupKey
        }
    }
    // Only canonical MAL series keys may cross into the remote catalogue seam.
    // Reject suffixes, other namespaces and out-of-range IDs rather than guessing.
    function canonicalMalId(seriesId) {
        var sid = String(seriesId || "")
        var match = /^mal:([1-9][0-9]*)$/.exec(sid)
        if (!match || match[0] !== sid) return ""
        var id = Number(match[1])
        return Number.isInteger(id) && id <= 2147483647 ? match[1] : ""
    }
    function restoreSeriesEditionProfile(seriesId) {
        var sid = String(seriesId || "")
        if (sid !== "mal:13:color") {
            if (sid.length) applySeriesEditionProfile({ seriesId: sid }, canonicalMalId(sid))
            else clearSeriesEditionProfile()
            return
        }
        applySeriesEditionProfile({
            malId: "13", seriesId: sid, sourceSearchTitle: "One Piece Colored",
            sourceSearchAliases: ["One Piece Digital Colored Comics"],
            sourceRequiredMarkers: ["colored", "full color", "full colour"]
        }, "13")
    }
    function openSeries(title, malId, profile, requestedVolumeNumber, pickerIntent, opener) {
        if (!seriesLayer.active) shellLayerFocus.remember(seriesLayer, undefined, opener || win.vaultOpener("tankoban"))
        const pickerReturn = win.prepareDockPickDetail(seriesLayer, pickerIntent)
        seriesLayer.exactCollectionReference = null
 if (win.cancelCatalogueRoute) win.cancelCatalogueRoute();
        if (seriesLayer.legacyWeebCentral) { seriesLayer.active = false; seriesLayer.legacyWeebCentral = false }
        seriesLayer.resumeSeriesId = ""
        seriesLayer.resumeChapterId = ""
        seriesLayer.resumeVolumeId = ""
        seriesLayer.requestedVolumeNumber = String(requestedVolumeNumber || "")
        applySeriesEditionProfile(profile, malId)
        seriesLayer.title = title
        if (seriesLayer.active && seriesLayer.item) {
            seriesLayer.item.openEntryKind = "manga"   // a reused item may still be in a volume read
            seriesLayer.item.openChapterId = ""        // leave the reader, show the chapter list
            if (seriesLayer.item.requestedVolumeNumber !== undefined)
                seriesLayer.item.requestedVolumeNumber = seriesLayer.requestedVolumeNumber
            if (seriesLayer.item.seriesTitle === title && typeof seriesLayer.item.resolve === "function")
                seriesLayer.item.resolve()
            else seriesLayer.item.seriesTitle = title
        } else seriesLayer.active = true
        win.attachDockPickDetail(seriesLayer, pickerReturn)
    }
    // Direct provider compatibility for the returning WeebCentral colored edition.
    function openWeebCentralSeries(title, requestedVolumeNumber) {
        if (!seriesLayer.active) shellLayerFocus.remember(seriesLayer)
        seriesLayer.dockPickReturn = null
        seriesLayer.exactCollectionReference = null

        if (seriesLayer.active) seriesLayer.active = false
        clearSeriesEditionProfile()
        seriesLayer.legacyWeebCentral = true
        seriesLayer.resumeSeriesId = ""
        seriesLayer.resumeChapterId = ""
        seriesLayer.resumeVolumeId = ""
        seriesLayer.requestedVolumeNumber = String(requestedVolumeNumber || "")
        seriesLayer.title = title || ""
        seriesLayer.active = true
    }

    // Open a manga series at an exact saved chapter or volume.
    function openSeriesAt(title, seriesId, entryId, itemKind) {
        if (!seriesLayer.active) shellLayerFocus.remember(seriesLayer)
        const volume = itemKind === "volume"
        seriesLayer.dockPickReturn = null
        seriesLayer.exactCollectionReference = null
 win.cancelCatalogueRoute();
        if (seriesLayer.legacyWeebCentral) { seriesLayer.active = false; seriesLayer.legacyWeebCentral = false }
        seriesLayer.resumeSeriesId = seriesId || ""
        seriesLayer.resumeChapterId = volume ? "" : (entryId || "")
        seriesLayer.resumeVolumeId = volume ? (entryId || "") : ""
        seriesLayer.requestedVolumeNumber = ""
        restoreSeriesEditionProfile(seriesId)
        seriesLayer.title = title
        if (seriesLayer.active && seriesLayer.item) {
            seriesLayer.item.seriesTitle = title
            if (seriesId) seriesLayer.item.seriesId = seriesId
            if (seriesLayer.item.requestedVolumeNumber !== undefined)
                seriesLayer.item.requestedVolumeNumber = ""
            if (volume) {
                seriesLayer.item.resumeTankobanVolume(seriesLayer.resumeVolumeId)
            } else {
                seriesLayer.item.openEntryKind = "manga"
                if (typeof seriesLayer.item.openSavedChapter === "function")
                    seriesLayer.item.openSavedChapter(seriesLayer.resumeChapterId)
                else seriesLayer.item.openChapterId = seriesLayer.resumeChapterId
            }
        } else seriesLayer.active = true
    }
    function closeSeries(returnToPicker) {
        const pick = win.takeDockPickDetail(seriesLayer, returnToPicker)
        seriesLayer.active = false
        if (returnToPicker !== false && win.returnToVault("tankoban")) {
            shellLayerFocus.restore(seriesLayer, () => true)
            return
        }
        if (win.vaultReturnIs("tankoban")) vaultLayer.active = false
        const reopenedPicker = win.finishDockPickDetail(seriesLayer, pick)
        if (!reopenedPicker) win.restoreNamedCollectionsReturn()
        if (reopenedPicker || returnToPicker === false) shellLayerFocus.discard(seriesLayer)
        else shellLayerFocus.restore(seriesLayer)
    }

    // Featured Read (WT-06). Comics (ghost "C") need the GetComics source: without it the
    // Extensions page opens instead of a dead end. Manga opens the existing series owner and
    // reads its primary target once THAT title has finished loading. The deferred read rides
    // the catalogue-route generation, so any later route (another title, Back, a different
    // world/profile) cancels it and it can never land on a new context.
    function readTankobanFeatured(slide) {
        if (!slide || !String(slide.title || "").length) return
        var title = String(slide.title)
        if (slide.ghost === "C") {
            win.openWestern({ title: title })
            return
        }
        win.openSeries(title)
        var page = seriesLayer.item
        if (page && page.readPrimary && page.seriesTitle === title && !page.loading) {
            page.readPrimary()
            return
        }
        var request = { title: title, generation: win._catalogueRouteGeneration }
        seriesLayer.featuredRead = request
        win._catalogueRouteCancel = function() {
            if (seriesLayer.featuredRead === request) seriesLayer.featuredRead = null
        }
    }
    function consumeFeaturedRead() {
        var request = seriesLayer.featuredRead
        var page = seriesLayer.item
        if (!request || !page || !page.readPrimary || page.loading) return
        if (request.generation !== win._catalogueRouteGeneration || page.seriesTitle !== request.title) {
            seriesLayer.featuredRead = null
            return
        }
        seriesLayer.featuredRead = null
        win._catalogueRouteCancel = null
        page.readPrimary()
    }

    // ---- western-comics detail: the GetComics shelf (ComicSeries), parallel to the
    //      manga seriesLayer. Series id app-wide = "gc:<tag-slug>" — the prefix is how
    //      every shared kind:"comic" route below tells the two lanes apart. ----
    property int _catalogueRouteGeneration: 0
    property var _catalogueRouteCancel: null
    function cancelCatalogueRoute() {
        _catalogueRouteGeneration++;
        win.theatreWorldItem()?.cancelNextUpPlay()
        if (typeof _catalogueRouteCancel === "function") _catalogueRouteCancel();
        _catalogueRouteCancel = null;
        if (biblioMatchPicker.visible) biblioMatchPicker.close()
    }
    function catalogueRouteSnapshot() {
        return String(currentSurface) + "|" + JSON.stringify(win.shellEscapeState());
    }
    function openWestern(d, returnFocus) {
        const opener = returnFocus || shellLayerFocus.capture(westernLayer)
        win.cancelCatalogueRoute();
        var generation = _catalogueRouteGeneration;
        var snapshot = win.catalogueRouteSnapshot();
        var catalog = typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null;
        _catalogueRouteCancel = CatalogDelivery.wait(catalog, function() {
            var title = (d && d.title) || "";
            var hit = win.comicsDbHit(title);
            if (CatalogDelivery.available(catalog)) catalog.exactMatches(title);
            return hit;
        }, function() {
            if (generation !== _catalogueRouteGeneration || snapshot !== win.catalogueRouteSnapshot()) return;
            _catalogueRouteCancel = null;
            win._openWesternReady(d, false, opener);
        });
    }
    function _openWesternReady(d, skipGcd, opener) {
        westernLayer.baked = null
        if (westernLayer.active && westernLayer.item) westernLayer.item.bakedReleases = null
        // DB-first (Hemanth 2026-07-15): the catalog series view is THE series
        // view now. Resolve the title against our DB (ingesting it on demand);
        // the GetComics shelf remains only for series the catalog doesn't carry.
        var hit = d && d.exactSavedTag ? null : win.comicsDbHit((d && d.title) || "")
        if (hit) {
            win.openComicSeries({ id: hit.locgId, title: hit.title,
                                  cover: hit.cover || (d && d.cover) || "" }, undefined, opener)
            return
        }
        // catalogue redirect (spec 2026-07-17): exactly ONE run bears this title ->
        // its run-scoped page. Multiple same-name runs -> the live shelf keeps the
        // whole-franchise view; never guess a run.
        if (!skipGcd && typeof ComicsCatalog !== "undefined" && CatalogDelivery.available(ComicsCatalog)) {
            var ex = ComicsCatalog.exactMatches((d && d.title) || "")
            if (ex.length === 1) {
                win.openGcdSeries({ gcdId: ex[0].gcdId, title: (d && d.title) || "",
                                    cover: (d && d.cover) || "" }, opener)
                return
            }
        }
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer, undefined, opener)
        westernLayer.resumeChapterId = ""
        westernLayer.title = (d && d.title) || ""
        westernLayer.tagId = (d && d.tagId) || 0
        westernLayer.tagSlug = (d && d.tag) || ""
        if (westernLayer.active && westernLayer.item) {
            westernLayer.item.openChapterId = ""       // leave the reader, show the shelf
            westernLayer.item.seriesTitle = westernLayer.title
            westernLayer.item.tagId = westernLayer.tagId
            westernLayer.item.tagSlug = westernLayer.tagSlug
        } else westernLayer.active = true
        // title-only open (Top-10 / genre tile): no tag change fires, ask the page to resolve
        if (!westernLayer.tagSlug.length && westernLayer.item) westernLayer.item.resolve()
    }
    // open a western series AND jump straight into the reader (Continue / session resume)
    // The layer's saved issue, in the reader it was left in.
    function resumeWestern(item) {
        item.cinematic = westernLayer.resumeCinematic && westernLayer.resumeChapterId.length > 0
        item.openChapterId = westernLayer.resumeChapterId
    }
    function openWesternAt(title, tagSlug, chapterId, cinematic) { win.cancelCatalogueRoute();
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer)
        westernLayer.baked = null
        if (westernLayer.active && westernLayer.item) westernLayer.item.bakedReleases = null
        westernLayer.title = title || ""
        westernLayer.tagId = 0
        westernLayer.tagSlug = tagSlug || ""
        westernLayer.resumeChapterId = chapterId || ""
        westernLayer.resumeCinematic = cinematic === true
        if (westernLayer.active && westernLayer.item) {
            westernLayer.item.seriesTitle = title || ""
            westernLayer.item.tagSlug = tagSlug || ""
            win.resumeWestern(westernLayer.item)
        } else westernLayer.active = true
    }
    function closeWestern() {
        win.cancelCatalogueRoute()
        westernLayer.active = false
        win.restoreNamedCollectionsReturn()
        shellLayerFocus.restore(westernLayer)
    }

    // ---- catalogue run page: the western shelf in baked mode (spec 2026-07-17).
    //      d: { gcdId, title?, cover?, resumeChapterId? } ----
    function _openPinnedGcdSeries(d, opener) {
        var gcdId = Number((d && d.gcdId) || 0)
        var posts = (d && d.posts) || []
        if (!gcdId || !posts.length) return false
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer, undefined, opener)
        var rel = []
        for (var i = 0; i < posts.length; i++)
            rel.push({ id: String(posts[i]), url: "https://getcomics.org/?p=" + posts[i],
                       name: (d && d.title) || "", cover: "", year: Number((d && d.year) || 0),
                       sizeMB: 0, synopsis: "", date: "", collection: true })
        westernLayer.baked = { gcdId: gcdId, releases: rel, cover: (d && d.cover) || "" }
        westernLayer.title = (d && d.title) || ""
        westernLayer.tagSlug = ""; westernLayer.tagId = 0
        westernLayer.resumeChapterId = (d && d.resumeChapterId) || ""
        westernLayer.resumeCinematic = !!(d && d.cinematic)
        if (westernLayer.active && westernLayer.item) {
            var it = westernLayer.item
            it.bakedReleases = null
            it.seriesTitle = westernLayer.title
            it.poster = westernLayer.baked.cover || ""
            it.packSeriesId = ""                 // release a previous post/pack identity
            it.gcdId = gcdId
            it.bakedReleases = rel
            it.tagId = 0; it.tagSlug = ""
            win.resumeWestern(it)
        } else westernLayer.active = true
        return true
    }

    function openGcdSeries(d, opener) {
        const returnFocus = opener || shellLayerFocus.capture(westernLayer)
        win.cancelCatalogueRoute();
        var generation = _catalogueRouteGeneration;
        var snapshot = win.catalogueRouteSnapshot();
        var catalog = typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null;
        _catalogueRouteCancel = CatalogDelivery.wait(catalog, function() {
            if (!CatalogDelivery.available(catalog)) return null;
            var id = Number((d && d.gcdId) || 0);
            return { series: catalog.series(id), downloads: catalog.downloadsFor(id) };
        }, function() {
            if (generation !== _catalogueRouteGeneration || snapshot !== win.catalogueRouteSnapshot()) return;
            _catalogueRouteCancel = null;
            win._openGcdSeriesReady(d, false, returnFocus);
        });
    }
    function _openGcdSeriesReady(d, strictNamedCollection, opener) {
        if (typeof ComicsCatalog === "undefined" || !CatalogDelivery.available(ComicsCatalog)) {
            if (_openPinnedGcdSeries(d, opener)) return
            if (strictNamedCollection) {
                win.restoreNamedCollectionsReturn()
                collectionsPanel.showMessage("This exact comic catalogue reference is unavailable. The saved item has been kept.")
                return
            }
            if (d && d.title) win._openWesternReady({ title: d.title }, true, opener)
            return
        }
        var gcdId = Number((d && d.gcdId) || 0)
        var s = ComicsCatalog.series(gcdId)
        if (!s || s.gcdId === undefined) {
            if (_openPinnedGcdSeries(d, opener)) return
            if (strictNamedCollection) {
                win.restoreNamedCollectionsReturn()
                collectionsPanel.showMessage("This exact comic catalogue reference is unavailable. The saved item has been kept.")
                return
            }
            if (d && d.title) win._openWesternReady({ title: d.title }, true, opener)
            return
        }
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer, undefined, opener)
        var rows = ComicsCatalog.downloadsFor(gcdId)
        var rel = []
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i]
            rel.push({ id: String(r.postId), url: r.link, name: r.title, cover: "",
                       year: r.yearStart || 0, sizeMB: 0, synopsis: "",
                       date: r.date || "", collection: r.kind !== "single" })
        }
        westernLayer.baked = { gcdId: gcdId, releases: rel,
                               cover: s.cover || (d && d.cover) || "" }
        westernLayer.title = s.title + (s.year ? " (" + s.year + ")" : "")
        westernLayer.tagSlug = ""; westernLayer.tagId = 0
        westernLayer.resumeChapterId = (d && d.resumeChapterId) || ""
        westernLayer.resumeCinematic = !!(d && d.cinematic)
        if (westernLayer.active && westernLayer.item) {
            var it = westernLayer.item
            it.bakedReleases = null                 // reset first so re-injection repaints
            it.seriesTitle = westernLayer.title
            it.poster = westernLayer.baked.cover || ""
            // Resolve the baked IDENTITY (gcdId + bakedReleases -> seriesId "gcd:<id>")
            // BEFORE opening the reader. Opening the reader first (as this did) mounts
            // ComicReaderShell while seriesId is still the transient "gc:<empty-slug>",
            // so its resume reads the wrong (empty) progress key and lands on page 1 —
            // then the identity flips to "gcd:<id>" and every save goes to the OTHER key,
            // and the shell's first presentation writes page 1 over the real record.
            // Confirmed via runtime trace 2026-08-06 (save under gcd:119237, restore under
            // gc:). Set identity first; open the reader last, when seriesId is stable.
            it.packSeriesId = ""                 // release a previous post/pack identity
            it.gcdId = westernLayer.baked.gcdId
            it.bakedReleases = westernLayer.baked.releases   // seriesId now "gcd:<id>" (non-null baked)
            it.tagId = 0; it.tagSlug = ""                    // resolve() guard true (baked non-null), no stray live lookup
            win.resumeWestern(it)   // open the reader LAST — identity fully stable
        } else westernLayer.active = true
    }

    // ---- a demuxed multi-volume pack shelf (Slice 5, 2026-08-07). The downloads index
    //      already holds the demuxed volumes (Slice 2's demultiplexPack wrote them with
    //      packRole "main"/"extra" + packOrder); packVolumes() (Slice 4) hands them back as
    //      {mains:[...], extras:[...]} in natural reading order. We inject those rows into the
    //      western series surface as a BAKED release list, with a packSeriesId that pins the
    //      reader's progress identity — mirroring openGcdSeries' baked injection (Main.qml:591)
    //      but sourced from the downloads store instead of the catalogue.
    //
    //      IDENTITY-ORDERING LAW (df003eb, non-negotiable): packSeriesId + bakedReleases are
    //      set BEFORE openChapterId — ComicReaderShell must mount with a STABLE seriesId so its
    //      resume reads the right progress key. Same sequence as openGcdSeries.
    //      d: { seriesId, seriesTitle, resumeChapterId? } ----
    function _packRow(r) {
        // Map a packVolumes() row to the release shape ComicSeries.qml renders. The pack
        // fields (packRole/packOrder/packId/pages) ride along so the section builder can split
        // mains from extras and the reader chain can build a mains-only crossing list.
        return { id: String(r.id || ""), name: String(r.label || ""),
                 url: "", cover: String(r.art || ""), year: 0, sizeMB: 0, synopsis: "",
                 date: "", collection: false,
                 packRole: String(r.packRole || ""), packOrder: Number(r.packOrder || 0),
                 packId: String(r.id || ""), pages: Number(r.pages || 0) }
    }
    function openPackSeries(d) { win.cancelCatalogueRoute();
        var seriesId = String((d && d.seriesId) || "")
        if (!seriesId.length) { console.warn("pack: openPackSeries — no seriesId"); return }
        var pv = (typeof Comics !== "undefined") ? Comics.packVolumes(seriesId) : { mains: [], extras: [] }
        var rel = []
        var mains = pv.mains || []
        var extras = pv.extras || []
        for (var i = 0; i < mains.length; i++) rel.push(_packRow(mains[i]))
        for (var j = 0; j < extras.length; j++) rel.push(_packRow(extras[j]))
        if (!rel.length) { console.warn("pack: openPackSeries — no volumes for", seriesId); return }
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer)
        westernLayer.baked = { packSeriesId: seriesId, releases: rel, cover: "" }
        westernLayer.title = (d && d.seriesTitle) || ""
        westernLayer.tagSlug = ""; westernLayer.tagId = 0
        westernLayer.resumeChapterId = (d && d.resumeChapterId) || ""
        westernLayer.resumeCinematic = !!(d && d.cinematic)
        if (westernLayer.active && westernLayer.item) {
            var it = westernLayer.item
            it.bakedReleases = null                 // reset first so re-injection repaints
            it.seriesTitle = westernLayer.title
            it.packSeriesId = westernLayer.baked.packSeriesId   // identity FIRST (df003eb)
            it.bakedReleases = westernLayer.baked.releases      // seriesId now stable
            it.tagId = 0; it.tagSlug = ""                       // resolve() guard: baked, no live lookup
            win.resumeWestern(it)   // open reader LAST — identity stable
        } else westernLayer.active = true
    }

    // ---- a universe's comic row: each entry pins explicit GetComics post IDs and,
    //      when known, an exact GCD series ID. Mirrors openGcdSeries' baked injection
    //      (Main.qml:578) — an explicit release list, tagSlug/tagId deliberately empty.
    //      `?p=<id>` is GetComics' permalink; ComicSeries.qml:531 feeds it to downloadIssue.
    //      d: { title, posts:[Number], year?, gcdId? } ----
    function openUniverseComicCatalogue(entry) {
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer)
        const nativeCatalogueOnly = entry.nativeCatalogueOnly === true
        const rows = (entry.issueIds || []).map(issue => ({
            id: "gcd:" + issue.id, name: issue.title || entry.title,
            catalogueUrl: "https://www.comics.org/issue/" + issue.id + "/",
            cover: "", collection: false, nativeCatalogueOnly
        })).filter(issue => /^gcd:\d+$/.test(issue.id))
        if (!rows.length)
            rows.push({ id: entry.id, name: entry.title, catalogueUrl: entry.catalogueUrl,
                        cover: entry.cover || "", collection: true, nativeCatalogueOnly })
        westernLayer.baked = { gcdId: Number(entry.gcdId) || 0, packSeriesId: entry.id,
                               releases: rows, cover: entry.cover || "" }
        westernLayer.title = entry.title || ""
        westernLayer.tagSlug = ""
        westernLayer.tagId = 0
        westernLayer.resumeChapterId = ""
        if (westernLayer.active && westernLayer.item) {
            const page = westernLayer.item
            page.bakedReleases = null
            page.openChapterId = ""
            page.seriesTitle = westernLayer.title
            page.poster = westernLayer.baked.cover
            page.packSeriesId = entry.id
            page.gcdId = westernLayer.baked.gcdId
            page.tagSlug = ""
            page.tagId = 0
            page.bakedReleases = rows
        } else westernLayer.active = true
    }

    function openUniverseComic(d) {
        if (d && /^gcd:\d+$/.test(String(d.id || "")) && /^https:\/\/www\.comics\.org\/(issue|series)\/\d+\/$/.test(d.catalogueUrl)) {
            win.cancelCatalogueRoute()
            win.openUniverseComicCatalogue(d)
            return
        }
        var posts = (d && d.posts) || []
        if (!posts.length) { console.warn("universes: openUniverseComic — no posts for", (d && d.title) || "(untitled)"); return }
        if (!westernLayer.active) shellLayerFocus.remember(westernLayer)
        var gcdId = Number((d && d.gcdId) || 0)
        if (!Number.isInteger(gcdId) || gcdId <= 0) gcdId = 0
        // GCD is authoritative only for an unambiguous series. An era collection may
        // contain multiple GCD runs, so use its pinned first GetComics post as a stable
        // independent identity; never let several collections share "gcd:0".
        var fallbackId = gcdId ? "" : "gc:posts:" + String(posts[0])
        var year = parseInt(String((d && d.year) || "").slice(0, 4), 10) || 0
        var rel = []
        for (var i = 0; i < posts.length; i++)
            rel.push({ id: String(posts[i]),
                       url: "https://getcomics.org/?p=" + posts[i],
                       name: d.title || "", cover: "",
                       year: year, sizeMB: 0, synopsis: "",
                       date: "", collection: true })
        westernLayer.baked = { gcdId: gcdId, packSeriesId: fallbackId,
                               releases: rel, cover: (d && d.cover) || "" }
        westernLayer.title = (d.title || "") + (d.year ? " (" + d.year + ")" : "")
        westernLayer.tagSlug = ""; westernLayer.tagId = 0
        westernLayer.resumeChapterId = ""
        if (westernLayer.active && westernLayer.item) {
            var it = westernLayer.item
            it.bakedReleases = null                 // reset first so re-injection repaints
            it.openChapterId = ""
            it.seriesTitle = westernLayer.title
            it.poster = westernLayer.baked.cover
            it.packSeriesId = fallbackId           // identity FIRST; also clears stale pack IDs
            it.gcdId = gcdId
            it.bakedReleases = rel                  // stable gcd:/gc:posts: identity before mount
            it.tagId = 0; it.tagSlug = ""           // no name/tag lookup
        } else westernLayer.active = true
    }

    // A pinned cross-run GetComics collection is not a live tag search. Resolve its
    // durable first-post key back to the bundled Universe's exact curated post list.
    function reopenPinnedUniverseComic(id, title, cover) {
        var match = /^gc:posts:([1-9][0-9]*)$/.exec(String(id || ""))
        if (!match) return false
        var stems = ["com.colosseum.universe.onepiece",
                     "com.colosseum.universe.dcau",
                     "com.colosseum.universe.starwars"]
        var matched = false
        var outstanding = stems.length
        for (var i = 0; i < stems.length; ++i) {
            UniverseApi.load(stems[i], function(payload) {
                if (!matched && payload) {
                    var sections = payload.sections || []
                    for (var si = 0; si < sections.length && !matched; ++si) {
                        if (sections[si].kind !== "comic") continue
                        var entries = sections[si].entries || []
                        for (var ei = 0; ei < entries.length; ++ei) {
                            var entry = entries[ei]
                            if (String((entry.posts || [])[0] || "") !== match[1]) continue
                            matched = true
                            win.openUniverseComic({
                                title: entry.title || title, year: entry.year || "",
                                cover: entry.cover || cover, posts: entry.posts,
                                gcdId: entry.gcdId || 0, gcdIds: entry.gcdIds || []
                            })
                            break
                        }
                    }
                }
                outstanding--
                if (!outstanding && !matched)
                    console.warn("Saved universe comic is no longer bundled:", id)
            })
        }
        return true
    }

    // ---- comic series: a LOCG catalogue series' issue list (GetComics content attached).
    //      Opened from search (data.locg), the world Top-Comics row, or a publisher grid. ----
    // catalog lookup with on-demand ingest: Main never imports the multi-MB
    // gen.js itself; the first route that needs the catalog activates the tiny
    // ComicsDbLoader (synchronous Loader -> ingest completes before we return).
    function comicsDbHit(title) {
        if (!title || !String(title).length) return null
        if (!ComicsDb.ready()) comicsDbLoader.active = true
        return ComicsDb.ready() ? ComicsDb.seriesByTitle(title) : null
    }

    function openComicSeries(d, pickerIntent, opener) {
        const returnFocus = opener || shellLayerFocus.capture(comicSeriesLayer)
        win.cancelCatalogueRoute();
        var generation = _catalogueRouteGeneration;
        var snapshot = win.catalogueRouteSnapshot();
        var catalog = typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null;
        _catalogueRouteCancel = CatalogDelivery.wait(catalog, function() {
            if (!CatalogDelivery.available(catalog)) return null;
            return catalog.curatedSeries(String((d && d.id) || "").replace(/^locg:/, ""));
        }, function() {
            if (generation !== _catalogueRouteGeneration || snapshot !== win.catalogueRouteSnapshot()) return;
            _catalogueRouteCancel = null;
            win._openComicSeriesReady(d, pickerIntent, returnFocus);
        });
    }
    function _openComicSeriesReady(d, pickerIntent, opener) {
        if (!comicSeriesLayer.active) shellLayerFocus.remember(comicSeriesLayer, undefined, opener)
        const pickerReturn = win.prepareDockPickDetail(comicSeriesLayer, pickerIntent)
        comicSeriesLayer.locgSid = (d && d.id) || ""
        comicSeriesLayer.locgMeta = (d && d.locgMeta) || ({})
        comicSeriesLayer.title = (d && d.title) || ""
        comicSeriesLayer.cover = (d && d.cover) || ""
        comicSeriesLayer.continueIssue = (d && d.continueIssue) || ""
        comicSeriesLayer.continueCinematic = d?.cinematic === true
        if (comicSeriesLayer.active && comicSeriesLayer.item) {
            comicSeriesLayer.item.openChapterId = ""       // leave the reader, show the list
            comicSeriesLayer.item.seriesTitle = comicSeriesLayer.title
            comicSeriesLayer.item.cover = comicSeriesLayer.cover
            comicSeriesLayer.item.locgMeta = comicSeriesLayer.locgMeta
            comicSeriesLayer.item.locgId = comicSeriesLayer.locgSid   // set LAST — triggers attach()
            comicSeriesLayer.item.continueCinematic = comicSeriesLayer.continueCinematic
            comicSeriesLayer.item.continueIssueId = comicSeriesLayer.continueIssue
        } else comicSeriesLayer.active = true
        win.attachDockPickDetail(comicSeriesLayer, pickerReturn)
    }
    function closeComicSeries(returnToPicker) {
        win.cancelCatalogueRoute()
        const pick = win.takeDockPickDetail(comicSeriesLayer, returnToPicker)
        comicSeriesLayer.active = false
        const reopenedPicker = win.finishDockPickDetail(comicSeriesLayer, pick)
        if (!reopenedPicker) win.restoreNamedCollectionsReturn()
        if (reopenedPicker || returnToPicker === false) shellLayerFocus.discard(comicSeriesLayer)
        else shellLayerFocus.restore(comicSeriesLayer)
    }

    // ---- LOCG publisher grid: one publisher shelf (Marvel/DC/Image...) as a paginated
    //      series grid; tile → LOCG series list via openComicSeries. ----
    function openLocgPublisher(box) {
        locgPublisherLayer.box = box || ({})
        if (locgPublisherLayer.active && locgPublisherLayer.item) locgPublisherLayer.item.box = locgPublisherLayer.box
        else locgPublisherLayer.active = true
    }
    function closeLocgPublisher() { locgPublisherLayer.active = false }

    // ---- GetComics Archives board: the publisher/franchise taxonomy, full page ----
    function openComicArchiveBoard() { comicBoardLayer.active = true }
    function closeComicArchiveBoard() { comicBoardLayer.active = false }

    // ---- western-comics archive index: the SERIES ARCHIVES under an explore box
    //      (a publisher/franchise tag holds raw release posts — this is the middle
    //      layer that shows the /tag/ archives inside it, Hemanth's 2026-07-04 call) ----
    function openComicArchive(box) {
        comicIndexLayer.boxTitle = (box && box.name) || (box && box.title) || ""
        comicIndexLayer.tagSlug = (box && box.tag) || ""
        comicIndexLayer.boxCount = (box && box.count) || 0
        comicIndexLayer.tagId = (box && box.tagId) || 0
        if (comicIndexLayer.active && comicIndexLayer.item) {
            comicIndexLayer.item.boxTitle = comicIndexLayer.boxTitle
            comicIndexLayer.item.tagSlug = comicIndexLayer.tagSlug
            comicIndexLayer.item.boxCount = comicIndexLayer.boxCount
            comicIndexLayer.item.tagId = comicIndexLayer.tagId   // change fires resolve()
        } else comicIndexLayer.active = true
    }
    function closeComicArchive() { comicIndexLayer.active = false }


    // ---- Theatre detail: its own layer (Cinemeta meta + Torrentio sources), parallel to series ----
    function openTheatreSeries(item, pickerIntent, opener) {
        if (!theatreSeriesLayer.active)
            shellLayerFocus.remember(theatreSeriesLayer, undefined, opener || win.vaultOpener("theatre"))
        win.cancelCatalogueRoute()
        if (win.smartPickPlayerPending) win.closePlayer()
        const pickerReturn = win.prepareDockPickDetail(theatreSeriesLayer, pickerIntent)
        theatreSeriesLayer.pendingItem = item
        if (theatreSeriesLayer.active && theatreSeriesLayer.item) {
            theatreSeriesLayer.item.itemData = item
            if (item && item.resumeSources && theatreSeriesLayer.item.openResumeSources)
                theatreSeriesLayer.item.openResumeSources(item.resumeSources)
        }
        else theatreSeriesLayer.active = true
        win.attachDockPickDetail(theatreSeriesLayer, pickerReturn)
    }
    // PF-04: Continue on a download whose local file is gone. Returns true when it routed to
    // the exact title/episode Sources sheet (canonical tt/anime ids only); false keeps the
    // existing local-player path (and its error/retry) for files that are present or ids that
    // have no catalogue route.
    function openMissingDownloadSources(entry, r, presentation, title, cover) {
        if (typeof Download === "undefined" || !Download || typeof Download.localFileAvailable !== "function")
            return false
        var location = typeof LocalDownloads !== "undefined" && LocalDownloads ? LocalDownloads.location : null
        if (location && location.pathWaitingForDrive(String(r.localPath))) {
            localLaunchToast.flash(qsTr("Reconnect the download drive to play this video."), false)
            return true
        }
        if (Download.localFileAvailable(String(r.localPath)))
            return false
        var sourceId = String(r.subId || entry.id || "")
        var rootId = EpisodeBrowser.seriesRootId(sourceId)
        if (!/^(tt\d+|(?:mal|kitsu|anilist|anidb):\d+)$/.test(rootId))
            return false
        var sourceType = r.subType === "series" || presentation.type === "series"
                         || sourceId !== rootId ? "series" : "movie"
        var showTitle = EpisodeBrowser.showTitleFrom(title)
        win.openTheatreSeries({ "id": rootId, "type": sourceType, "title": showTitle, "cover": cover,
            "resumeSources": {
                "id": sourceId, "type": sourceType, "title": title,
                "context": { "title": showTitle, "backdrop": cover, "imdbId": rootId,
                    "season": EpisodeBrowser.seasonOf(sourceId),
                    "episode": sourceType === "series" ? Number(sourceId.split(":").pop()) || 0 : 0,
                    "resumePosition": Number(r.position) || 0 } } })
        return true
    }
    function closeTheatreSeries(returnToPicker) {
        if (returnToPicker !== false && (theatreSeriesLayer.dockPickReturn
                || (!win.androidHost && win.vaultReturnIs("theatre"))) && theatreSeriesLayer.item
                && theatreSeriesLayer.item.requestEscape && theatreSeriesLayer.item.requestEscape())
            return
        if (win.smartPickPlayerPending) win.closePlayer()
        const pick = win.takeDockPickDetail(theatreSeriesLayer, returnToPicker)
        theatreSeriesLayer.active = false
        if (returnToPicker !== false && win.returnToVault("theatre")) {
            shellLayerFocus.restore(theatreSeriesLayer, () => true)
            return
        }
        if (win.vaultReturnIs("theatre")) vaultLayer.active = false
        const reopenedPicker = win.finishDockPickDetail(theatreSeriesLayer, pick)
        if (!reopenedPicker) win.restoreNamedCollectionsReturn()
        if (reopenedPicker || returnToPicker === false) shellLayerFocus.discard(theatreSeriesLayer)
        else shellLayerFocus.restore(theatreSeriesLayer)
    }

    // ---- video player: a fullscreen layer over everything; kept alive once opened so mpv
    //      isn't torn down/recreated each play (avoids the use-after-free teardown trap). ----
    property bool playerOpen: false
    // Picture-in-picture is a small player inside the app: the video keeps playing in a corner
    // while everything underneath works as usual.
    property bool playerMini: false
    property point playerMiniShift: Qt.point(0, 0)
    readonly property rect playerMiniRect: {
        const w = Math.min(420, win.width / 2), h = Math.round(w * 9 / 16)
        return Qt.rect(Math.max(0, Math.min(win.width - w, win.width - w - 24 + playerMiniShift.x)),
                       Math.max(0, Math.min(win.height - h, win.height - h - 110 + playerMiniShift.y)), w, h)
    }
    onPlayerMiniChanged: if (playerMini) keyboardIgnition.forceActiveFocus(Qt.OtherFocusReason)
        else if (playerLayer.item) playerLayer.item.forceActiveFocus(Qt.OtherFocusReason)
    // No session is created until Smart Pick returns a playable source.
    property bool smartPickPlayerPending: false
    // The movie session the player minimized while still loaded. Reopening it from the
    // taskbar finds the stream warm — we resume in place instead of re-streaming.
    property string warmPlayerSessionId: ""
    property string lanistaPlaybackStoreId: ""
    property int lanistaPlaybackOpenSerial: 0
    // First PlayerPage construction is large enough to block weak machines for visible chunks.
    // Keep the Loader cold until first use, incubate it across event-loop turns, then replay the
    // one latest open request after onLoaded. Once created, the existing keep-alive policy wins.
    property var pendingPlayerOpen: null
    property bool playerLayerRetryPending: false

    function ensurePlayerLayerLoading() {
        if (playerLayerRetryPending)
            return
        if (playerLayer.status === Loader.Error) {
            retryPlayerLayerLoading()
            return
        }
        if (!playerLayer.active)
            playerLayer.active = true
    }
    function retryPlayerLayerLoading() {
        if (playerLayerRetryPending || !win.playerOpen || !win.pendingPlayerOpen)
            return
        playerLayerRetryPending = true
        var sameSource = playerLayer.source
        playerLayer.active = false
        playerLayer.source = ""
        Qt.callLater(function() {
            playerLayer.source = sameSource
            playerLayerRetryPending = false
            playerLayer.active = win.playerOpen && !!win.pendingPlayerOpen
        })
    }
    function queuePlayerSessionOpen(sessionId) {
        win.pendingPlayerOpen = { "kind": "session", "sessionId": String(sessionId || "") }
        win.ensurePlayerLayerLoading()
    }
    function queueDirectPlayerOpen(infoHash, fileIdx, title, backdrop, subType, subId, candidates, context) {
        win.pendingPlayerOpen = { "kind": "direct", "infoHash": infoHash, "fileIdx": fileIdx,
                                  "title": title, "backdrop": backdrop, "subType": subType,
                                  "subId": subId, "candidates": candidates || [], "context": context || ({}) }
        win.ensurePlayerLayerLoading()
    }

    function queueSmartPickPlayerOpen(title, backdrop, subType, subId, context) {
        win.pendingPlayerOpen = { "kind": "smartPick", "title": title, "backdrop": backdrop,
                                  "subType": subType, "subId": subId, "context": context || ({}) }
        win.ensurePlayerLayerLoading()
    }
    function queueWatchPartyPlayerOpen() {
        win.pendingPlayerOpen = { "kind": "watchParty" }
        win.ensurePlayerLayerLoading()
    }
    function clearPendingPlayerSession(sessionId) {
        var p = win.pendingPlayerOpen
        if (p && p.kind === "session" && p.sessionId === String(sessionId || "")) {
            win.pendingPlayerOpen = null
            return true
        }
        return false
    }
    function flushPendingPlayerOpen() {
        if (!playerLayer.item || !win.pendingPlayerOpen)
            return
        var p = win.pendingPlayerOpen
        win.pendingPlayerOpen = null
        if (p.kind === "smartPick") {
            if (win.playerOpen && win.smartPickPlayerPending && playerLayer.item.beginSmartPick)
                playerLayer.item.beginSmartPick(p.title, p.backdrop, p.subType, p.subId, p.context)
            return
        }
        if (p.kind === "session") {
            if (!win.playerOpen || Sessions.activeId !== p.sessionId)
                return
            var rec = Sessions.get(p.sessionId)
            if (rec && rec.id)
                win.activateMovieSession(rec)
            return
        }
        if (p.kind === "direct") {
            if (win.playerOpen) {
                win.requestTheatreAudio()
                playerLayer.item.playTorrent(p.infoHash, p.fileIdx, p.title, p.backdrop, p.subType, p.subId,
                                             p.candidates || [], p.context || ({}))
            }
            return
        }
        if (p.kind === "watchParty" && win.playerOpen)
            win.openWatchPartyRoomSource()
    }

    // Gives the shell a moment to finish coming up before the player is opened on top of it.
    Timer {
        id: abbaTimer
        property string path: ""
        interval: 2500
        repeat: false
        onTriggered: win.openMediaAfterStartup(function() {
            console.log("[abba] auto-playing " + abbaTimer.path)
            win.openLocalVideoSession({ "id": "abba:clip", "title": "ABBA measurement clip",
                                        "path": abbaTimer.path })
        })
    }

    // The backend is a BOOT fact: COLOSSEUM_PLAYER2 selects the D3D11 RHI in C++, and
    // Player2Available reports what this process actually booted on. There is no runtime
    // fallback in a Player 2 boot - mpv cannot render on D3D11 - so failures surface on the
    // player page's error screen instead of swapping engines.
    readonly property bool usePlayer2: Player2Available === true
    readonly property bool nativePlayerControlsAvailable: !win.usePlayer2 && !win.phonePreviewActive
        && typeof NativeTheatreVideoAvailable !== "undefined" && NativeTheatreVideoAvailable
    property bool nativePlayerControlsActive: false

    // Every immersive manga/comic/reader/player surface suppresses the OS-shell taskbar.
    // A Tankoban series detail is itself an immersive Reading Room now: the fixed rail and
    // volume pane own the whole window before a reader is opened, so the taskbar must not
    // remain visible underneath that surface.
    readonly property bool immersiveSurfaceOpen: win.playerOpen && !win.playerMini
        || bookReaderLayer.active
        || vaultComicLayer.active
        || seriesLayer.active
        || (seriesLayer.active && seriesLayer.item && seriesLayer.item.openChapterId.length > 0)
        || (westernLayer.active && westernLayer.item && westernLayer.item.openChapterId.length > 0)
        || (comicSeriesLayer.active && comicSeriesLayer.item && comicSeriesLayer.item.openChapterId.length > 0)

    // Full-window pages opened from browsing own the canvas while they are active. Downloads is
    // deliberately excluded because it is the Profile destination and keeps shell navigation.
    readonly property bool fullWindowPageOpen:
        collectionsPanel.showing
        || theatreSeriesLayer.active
        || bookLayer.active
        || audiobookFlow.active
        || seriesLayer.active
        || westernLayer.active
        || comicSeriesLayer.active
        || locgPublisherLayer.active
        || comicIndexLayer.active
        || comicBoardLayer.active
        || genreLayer.active
        || genreIndexLayer.active
        || biblioGenreLayer.active
        || biblioGenreIndexLayer.active
        || theatreGenreLayer.active
        || theatreGenreIndexLayer.active
        || searchLayer.active
        || worldSearchLayer.active
        // A parked Universe stays loaded for Back but no longer owns the foreground.
        || (universeLayer.active && !universeLayer.parkedForVinyl)
        || onePieceArcLayer.active
        || vaultLayer.open
        || continueSeeAllLayer.active

    readonly property bool androidUniverseDetailReady:
        win.androidHost && universeLayer.active && universeLayer.status === Loader.Ready
        && universeLayer.item !== null

    readonly property alias wideWorldNavigationLeftInset: phoneShell.wideWorldNavigationLeftInset

    // ---- season-download resolver: a promoted queue job carries only the episode's
    //      stream id; we pick the rank-best Torrentio stream and feed back the local
    //      engine URL. Deferred while the player streams (one engine, playback wins). ----
    property var pendingResolves: []
    property var pendingFeeds: ({})   // "hash:idx" -> job id, answered by onFetchReady
    property int downloadResolveEpoch: 0
    Connections {
        target: typeof PlatformDownloads !== "undefined" ? PlatformDownloads : null
        function onOpenDownloadsRequested() { win.openDownloadsPage() }
    }
    // torrent-choice pin (spec 2026-07-11): a hand-picked job carries infoHash/fileIdx
    // in its request; jobs() exposes them. Pinned -> prefetch exactly that torrent, no
    // source search, and Retry retries the SAME pick (the choice is durable — never
    // silently swapped). fileIdx -1 = hash-only pin (season-pack checkout 2026-07-19):
    // the torrent is chosen, the episode's file inside it resolves via the source
    // search below. Unpinned (auto fallback, old queued jobs) -> rank-best below.
    function pinnedPickFor(id) {
        var js = Download.jobs()
        for (var i = 0; i < js.length; i++) {
            if (js[i].id !== id) continue
            var h = String(js[i].infoHash || "")
            if (h.length) return { "infoHash": h, "fileIdx": Number(js[i].fileIdx || 0) }
            return null
        }
        return null
    }
    function resolveDownloadJob(id, streamId, mediaType) {
        var resolveEpoch = win.downloadResolveEpoch
        var pin = pinnedPickFor(id)
        if (pin && pin.fileIdx >= 0) {
            var pkey = pin.infoHash.toLowerCase() + ":" + pin.fileIdx
            win.pendingFeeds[pkey] = id
            Stream.prefetch(pin.infoHash, pin.fileIdx)
            return
        }
        var onRows = function(rows) {
            if (resolveEpoch !== win.downloadResolveEpoch) return
            if (!rows || !rows.length) {
                Download.failJob(id, "No stream found for this episode.")
                return
            }
            var best = rows[0]
            // hash-only pin (fileIdx -1, the season-pack checkout 2026-07-19): the
            // torrent was hand-picked, the file inside it wasn't known at queue time.
            // Prefer THIS episode's row from the picked torrent; the pack not
            // carrying this episode -> the rank-best fallback above stands.
            if (pin) {
                for (var p = 0; p < rows.length; p++) {
                    if (String(rows[p].infoHash || "").toLowerCase() === pin.infoHash.toLowerCase()) {
                        best = rows[p]
                        break
                    }
                }
            }
            // prefetch (NOT play): the url arrives via onFetchReady once the engine
            // is genuinely up. The old synchronous streamUrl() read raced a cold
            // engine and fed "" — the job then sat "resolving" forever (the
            // nothing-downloads wedge, diagnosed 2026-07-05). play() is also the
            // player's signal — prefetch keeps downloads out of mpv's ears.
            var directUrl = best.url ? String(best.url) : ""
            if (!directUrl.length && String(best.infoHash || "").indexOf("url:") === 0)
                directUrl = String(best.infoHash).substring(4)
            if ((best.streamKind === "Direct" || directUrl.length) && directUrl.length) {
                Download.feedSource(id, directUrl,
                                    (best.headers && typeof best.headers === "object" && !Array.isArray(best.headers))
                                    ? best.headers : ({}))
                return
            }
            var key = (best.infoHash || "").toLowerCase() + ":" + (best.fileIdx || 0)
            win.pendingFeeds[key] = id
            Stream.prefetch(best.infoHash, best.fileIdx || 0)
        }
        // Same source ladder as the player and the picker: every installed stream
        // extension in ask-order first, Torrentio only if it is still installed AND
        // enabled. This path used to call Torrentio.js directly and never look at the
        // store at all, so removing Torrentio did nothing here and a well ranked above
        // it was ignored outright. (2026-07-25, A5 — Torrentio-honesty fix.)
        var installed = (typeof Extensions !== "undefined") ? Extensions.installed() : []
        var exts = AddonClient.streamExtensions(installed, mediaType, streamId)
        var lastResort = function() {
            if (resolveEpoch !== win.downloadResolveEpoch) return
            if (AddonClient.torrentioEnabled(installed))
                Torrentio.loadStreams(mediaType, streamId, onRows)
            else
                Download.failJob(id, "No source installed for this. Add one in Extensions.")
        }
        if (exts.length) {
            AddonClient.loadStreams(exts, mediaType, streamId, function() {}, function(rows) {
                if (rows && rows.length) onRows(rows)
                else lastResort()
            })
        } else {
            lastResort()
        }
    }
    Connections {
        target: typeof Stream !== "undefined" ? Stream : null
        function onFetchReady(url, infoHash, fileIdx) {
            var key = infoHash.toLowerCase() + ":" + fileIdx
            var id = win.pendingFeeds[key]
            if (id === undefined)
                return
            delete win.pendingFeeds[key]
            Download.feedTorrentUrl(id, url, infoHash, fileIdx)
        }
        function onStreamError(message) {
            // Engine went away mid-warmup: fail the waiting jobs honestly (Retry
            // re-resolves) instead of leaving them wedged in "resolving".
            var any = false
            for (var key in win.pendingFeeds) {
                Download.failJob(win.pendingFeeds[key], message)
                any = true
            }
            if (any)
                win.pendingFeeds = ({})
        }
    }
    Connections {
        target: typeof Download !== "undefined" ? Download : null
        function onResolutionReset() {
            win.downloadResolveEpoch++
            win.pendingFeeds = ({})
            win.pendingResolves = []
        }
        function onNeedResolve(id, streamId, mediaType) {
            if (mediaType === "music") return; // The native Vinyl source answers its audio download lane.
            if (win.playerOpen) { win.pendingResolves.push({ id: id, sid: streamId, mt: mediaType }); return }
            win.resolveDownloadJob(id, streamId, mediaType)
        }
    }
    Connections {
        target: typeof Sessions !== "undefined" ? Sessions : null
        function onTargetReplaced(id) {
            if (win.lanistaPlaybackStoreId === id)
                win.lanistaPlaybackStoreId = ""
            // one-tab-per-show: the tile now points at NEW content — a warm-kept old
            // stream must not resume as if it were the new pick, and if the record is
            // somehow active (taskbar path) the live surface follows the new target.
            if (win.warmPlayerSessionId === id)
                win.warmPlayerSessionId = ""
            if (Sessions.activeId === id)
                win.activateSession(Sessions.get(id))
        }
        function onSourceReplaced(id) {
            if (win.lanistaPlaybackStoreId === id)
                win.lanistaPlaybackStoreId = ""
            // Same content, a different chosen source (BR-SOURCE-REPLACEMENT). The record
            // already carries the new target. A parked (warm) session must not resume the
            // old stream: drop warm ownership so the pending setActive loads the new target
            // with its saved position. An already-active session never receives
            // activeChanged, so checkpoint the live position of the old transport first and
            // re-dispatch here; the player's demand epoch retires the old route's callbacks.
            if (Sessions.activeId === id) {
                var rec = Sessions.get(id)
                if (rec && rec.contentKind === "movie" && playerLayer.item && playerLayer.item.captureState) {
                    var live = playerLayer.item.captureState()
                    if (live && Number.isFinite(live.position) && live.position >= 0)
                        Sessions.saveState(id, live)
                }
                win.warmPlayerSessionId = ""
                win.activateSession(Sessions.get(id))
            } else if (win.warmPlayerSessionId === id) {
                win.warmPlayerSessionId = ""
            }
        }
    }
    Connections {
        target: win
        function onPlayerOpenChanged() {
            win.recordRuntime("playback", { world: "Theatre", action: "surfaceChanged",
                state: win.playerOpen ? "opened" : "closed" })
            if (win.playerOpen) win.claimAudio("theatre")
            if (win.playerOpen || !win.pendingResolves.length)
                return
            var p = win.pendingResolves.shift()
            win.resolveDownloadJob(p.id, p.sid, p.mt)
        }
    }

    // ---- Feria: desktop browser, entered from the shared world selector ----
    function openFeriaPage() {
        if (win.guardNamedCollectionsNavigation(function() { win.openFeriaPage() })) return

        if (!win.ensureFeriaRuntime()) return
        developerToolsLayer.active = false
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        vaultLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        feriaLayer.open = true
        worldStack.current = ""
        currentSurface = "Feria"
        setGuiStallContext("browser", "Feria")
        refreshWallpaper()
        taskbar.open = false
        if (win.feriaTvPreview) Qt.callLater(win.restoreFeriaIfReady)
        else if (!win.activeBrowserSessionId.length) feriaLayer.deferFeriaAction("startup")
    }
    function closeFeriaPage() {
        win.parkFeria(false)
        win.closeWorld()
    }

    // ---- Tracker Sync Center: tracker connections, separate from Stremio Main Sync ----
    function openSyncCenterPage(invoker) {
        if (win.guardNamedCollectionsNavigation(function() { win.openSyncCenterPage(invoker) })) return
        if (!syncCenterLayer.active) shellLayerFocus.remember(syncCenterLayer, invoker, win.vaultOpener("sync"))
        developerToolsLayer.active = false
        const openingServices = win.vaultServerConnectionsPending || win.externalServiceCardsPending

        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        if (!win.vaultReturnIs("sync")) vaultLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = true
        taskbar.open = false
        if (!openingServices && syncCenterLayer.item && syncCenterLayer.item.takeKeyboardFocus)
            Qt.callLater(syncCenterLayer.item.takeKeyboardFocus)
    }
    property bool vaultServerConnectionsPending: false
    property bool externalServiceCardsPending: false
    function openVaultServerConnections() {
        win.parkVaultFor("sync")
        vaultServerConnectionsPending = true
        win.openSyncCenterPage()
        if (syncCenterLayer.item && syncCenterLayer.item.openHomeServers) {
            syncCenterLayer.item.openHomeServers()
            vaultServerConnectionsPending = false
        }
    }
    function closeSyncCenterPage() {
        syncCenterLayer.active = false
        const reopenedVault = win.returnToVault("sync")
        shellLayerFocus.restore(syncCenterLayer, function() { return reopenedVault })
    }
    function toggleSyncCenterPage() {
        !syncCenterLayer.active ? win.openSyncCenterPage() : win.closeSyncCenterPage()
    }

    // ---- Arc 35: local-first History, Highlights, and Stats ----
    function openHistoryStatsPage() {
        if (win.guardNamedCollectionsNavigation(function() { win.openHistoryStatsPage() })) return
        if (!historyStatsLayer.active) shellLayerFocus.remember(historyStatsLayer)

        developerToolsLayer.active = false
        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        vaultLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        syncCenterLayer.active = false
        historyStatsLayer.active = true
        taskbar.open = false
        if (historyStatsLayer.item && historyStatsLayer.item.takeKeyboardFocus)
            Qt.callLater(historyStatsLayer.item.takeKeyboardFocus)
    }
    function openYourFeriaPage(section) {
        if (!win.feriaTvPreview) return
        if (win.guardNamedCollectionsNavigation(function() { win.openYourFeriaPage(section) })) return

        if (!win.ensureFeriaRuntime()) return
        if (!feriaLayer.open) win.openFeriaPage()
        if (!feriaLayer.item || feriaLayer.opening) {
            feriaLayer.deferFeriaAction("account", section)
            return
        }
        shellLayerFocus.remember(yourFeriaLayer, accountCenter.visible ? accountCenter.focusReturnItem : undefined)
        accountCenter.close(false)
        feriaLayer.item.accountTab = ["history", "highlights", "stats"].indexOf(section) >= 0 ? section : "history"
        yourFeriaLayer.open = true
        taskbar.open = false
        if (yourFeriaLayer.item) Qt.callLater(yourFeriaLayer.item.takeKeyboardFocus)
    }
    function closeYourFeriaPage() {
        yourFeriaLayer.open = false
        shellLayerFocus.restore(yourFeriaLayer)
    }
    function closeHistoryStatsPage() {
        historyStatsLayer.active = false
        shellLayerFocus.restore(historyStatsLayer)
    }

    // ---- Downloads page: the taskbar's own full page over everything non-immersive ----
    // Downloads and Extensions are taskbar full-pages; opening either one
    // closes the other two so only one taskbar surface is ever the front page (Task 2).
    function openDownloadsPage() {
        if (win.guardNamedCollectionsNavigation(function() { win.openDownloadsPage() })) return
        if (!downloadsLayer.active) shellLayerFocus.remember(downloadsLayer)

        developerToolsLayer.active = false
        win.parkFeria(true)
        win.bookRouteGeneration += 1
        setGuiStallContext("open", "Downloads")
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        vaultLayer.active = false
        downloadsLayer.active = true
        taskbar.open = false
    }
    function closeDownloadsPage(restoreFocus = true) {
        downloadsLayer.active = false
        setGuiStallContext("navigate", currentSurface || "Home")
        if (restoreFocus) shellLayerFocus.restore(downloadsLayer)
        else shellLayerFocus.discard(downloadsLayer)
    }

    function openVaultPage() {
        if (win.guardNamedCollectionsNavigation(function() { win.openVaultPage() })) return
        if (!vaultLayer.open) shellLayerFocus.remember(vaultLayer)

        developerToolsLayer.active = false
        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        vaultLayer.returnContext = null
        vaultLayer.active = true
        taskbar.open = false
        if (vaultLayer.item) {
            if (win.televisionMode) shellLayerFocus.enter(vaultLayer.item)
            else vaultLayer.item.restoreNavigationFocus()
        }
    }
    function closeVaultPage(restoreFocus = true) {
        vaultLayer.active = false
        win.restoreNamedCollectionsReturn()
        if (restoreFocus) shellLayerFocus.restore(vaultLayer)
        else shellLayerFocus.discard(vaultLayer)
    }

    // Keep the originating Vault page alive while a title or source manager has focus.
    function parkVaultFor(destination) {
        if (!vaultLayer.open || !vaultLayer.item) return
        vaultLayer.item.rememberNavigationFocus()
        vaultLayer.returnContext = {
            destination: destination, world: worldStack.current, surface: currentSurface,
            collection: namedCollectionsReturn, opener: shellLayerFocus.capture(null)
        }
    }
    function vaultOpener(destination) {
        return win.vaultReturnIs(destination) ? vaultLayer.returnContext.opener : null
    }
    function vaultReturnIs(destination) {
        return !!vaultLayer.returnContext && vaultLayer.returnContext.destination === destination
    }
    function returnToVault(destination) {
        if (!win.vaultReturnIs(destination)) return false
        const origin = vaultLayer.returnContext
        if (worldStack.current !== origin.world) {
            worldStack.current = origin.world
            currentSurface = origin.surface
            setGuiStallContext("navigate", currentSurface || "Home")
            refreshWallpaper()
        }
        namedCollectionsReturn = origin.collection
        vaultLayer.returnContext = null
        vaultLayer.item.restoreNavigationFocus()
        return true
    }

    function vaultBack() {
        if (vaultLayer.item && vaultLayer.item.handleBack) vaultLayer.item.handleBack()
        else win.closeVaultPage()
    }

    Loader {
        id: yourFeriaLayer
        parent: dockScene
        objectName: "yourFeriaLayer"
        anchors.fill: parent
        z: 58.5
        property bool open: false
        active: !win.feriaComingSoon && open && feriaLayer.open && feriaLayer.item !== null
        visible: active
        onActiveChanged: if (!active) open = false
        source: "feria/YourFeriaPage.qml"
        onLoaded: {
            item.controller = feriaLayer.item
            item.backRequested.connect(win.closeYourFeriaPage)
            item.settingsRequested.connect(function() { feriaLayer.item.openApps() })
            item.takeKeyboardFocus()
        }
    }

    // ---- Extensions page: the store, entered from the taskbar beside Downloads ----
    // The installed roster, live. The universes rail derives from it rather than from a
    // baked list, so installing or removing a universe changes Home with no other edit.
    property var installedExtensions:
        (typeof Extensions !== "undefined") ? Extensions.installed() : []

    // The carousel and the Hall both derive from the ROSTER, so installing or removing a
    // universe is the only way either surface changes. Replaces the five baked universes.
    readonly property var installedUniverses: {
        var out = []
        for (var i = 0; i < win.installedExtensions.length; i++) {
            var e = win.installedExtensions[i]
            if (!ExtCatalog.isUniverse(e)) continue
            if (e.enabled !== true) continue
            var m = e.manifest || ({})
            // Cosmere's manifest banner is a Wikimedia hotlink that answers 429/403 to the app's
            // default user agent, leaving the hero blank; use the bundled copy of the same art.
            var banner = e.id === "com.colosseum.universe.cosmere"
                ? Qt.resolvedUrl("../assets/extensions/house/cosmere.jpg") : (m.background || "")
            out.push({ extensionId: e.id, name: m.name || e.id,
                       banner: banner, logo: m.logo || "" })
        }
        return out
    }

    // A universe is opened BY EXTENSION ID: the extension supplies identity, and the payload
    // is looked up from the curation point by that id. That join is what makes an installed
    // universe a real page instead of a row in a list. (Universes design §5.3 — a universe
    // supplies identity and ordering, never sources.) The name rides along only as a label,
    // for the header band before the payload lands.
    // One renderer for every universe. The per-category dispatcher is gone: it existed to
    // pick between bespoke per-IP pages, and those are being deleted (next task).
    function openUniverse(extensionId, name, plain, pickerIntent, openingTicket) {
        if (!openingTicket && universeOpening.active) win.cancelUniverseOpening()
        universeLayer.returnToExtensions = false
        const pickerReturn = win.prepareDockPickDetail(universeLayer, pickerIntent)
        if (!extensionId) return
        win.closeOnePieceArc()
        universeLayer.templatePage = ""
        universeLayer.plain = plain === true
        universeLayer.extensionId = extensionId
        universeLayer.universeName = name || ""
        if (universeLayer.item) {
            universeLayer.item.extensionId = extensionId
            universeLayer.item.universeName = name || ""
        }
        universeLayer.active = true
        win.attachDockPickDetail(universeLayer, pickerReturn)
    }
    // An archived universe has no extension; it opens by name on its category's template.
    function openArchivedUniverse(name, page, pickerIntent) {
        universeLayer.returnToExtensions = false
        if (name === "Harry Potter" && page === "saga") page = "wizarding"
        if (!name || !universeLayer.templateSources[page]) return
        const pickerReturn = win.prepareDockPickDetail(universeLayer, pickerIntent)
        win.closeOnePieceArc()
        universeLayer.plain = false
        universeLayer.extensionId = "archive." + page
        universeLayer.universeName = name
        universeLayer.templatePage = page
        if (!universeLayer.nativePage && universeLayer.item && universeLayer.status === Loader.Ready
                && universeLayer.item.universeName !== undefined)
            universeLayer.item.universeName = name
        universeLayer.active = true
        win.attachDockPickDetail(universeLayer, pickerReturn)
    }
    // A banner in the Home Hall opens the universe's STANDARD page. An entry with a
    // page (a curated sagaGrid, or an archived universe's template) opens through
    // openArchivedUniverse; only an entry with no page falls back to the extension route —
    // an installed One Piece carries both, and its story-grid page wins over the payload
    // route (a payload-less Cosmere still lands on its Tribute).
    function openRosterUniverse(entry, pickerIntent, origin, spine) {
        if (!entry || !entry.name) return
        const plain = !entry.page && !!entry.extensionId && UniverseApi.fileFor(entry.extensionId).length > 0
        if (!entry.page && !plain) {
            win.openUniverse(entry.extensionId, entry.name, false, pickerIntent)
            if (universeLayer.active && origin) universeLayer.homeReturnFocus = origin
            return
        }
        const returnFocus = origin || universeLayer.homeReturnFocus || universeOpening.origin
        const key = entry.name + "|" + (entry.page || entry.extensionId)
        const pick = pickerIntent ? { intent: pickerIntent, previous: win.snapshotDockPickDetail(universeLayer) } : null
        if (universeLayer.openingTicket && universeOpening.routeKey !== key)
            universeLayer.active = false
        const visibleSpine = spine || (page.visible && !universeLayer.visible && !taskbar.pickerShown
            ? homeUniverses.openingRow(entry.name) : null)
        universeOpening.begin(entry.name, key, visibleSpine, returnFocus, ticket => {
            universeLayer.active = false
            universeLayer.openingTicket = ticket
            if (entry.page)
                win.openArchivedUniverse(entry.name, entry.page, pickerIntent)
            else
                win.openUniverse(entry.extensionId, entry.name, plain, pickerIntent, ticket)
            universeLayer.homeReturnFocus = returnFocus
            if (pick && universeLayer.active) win.attachDockPickDetail(universeLayer, pick, true)
            if (!universeLayer.active) {
                universeLayer.openingTicket = 0
                universeOpening.fail(ticket)
            }
        }, pick)
    }

    function cancelUniverseOpening() {
        universeOpening.cancel()
        if (universeLayer.openingTicket) universeLayer.active = false
    }
    // The Tribute gallery opens the hand-made art page.
    function openTribute(entry, pickerIntent) {
        if (entry && entry.extensionId)
            win.openUniverse(entry.extensionId, entry.name, false, pickerIntent)
    }
    // A "More universes" card names a sibling; its template comes from the curated list.
    function openUniverseByName(name) {
        var cfg = UniverseCanon.configFor(name)
        // same rule as the Universes world's roster: an anime universe (curated manga)
        // opens its shelves page; a curated sagaGrid opens the story grid
        if (cfg && cfg.category && !UniverseCanon.isTributeOnly(cfg.name))
            win.openRosterUniverse({ name: cfg.name,
                page: cfg.standardPage || ((cfg.shelves || cfg.manga) ? "shelves" : (cfg.sagaGrid ? "saga" : cfg.category)) })
    }
    function openHomeUniverse(entry, origin, tribute, spine) {
        if (!tribute) {
            win.openRosterUniverse(entry, undefined, origin, spine)
            return
        }
        win.openTribute(entry)
        if (universeLayer.active) universeLayer.homeReturnFocus = origin
    }
    function closeUniverse() {
        const origin = universeOpening.origin || universeLayer.homeReturnFocus
        const openingPick = universeOpening.pickerReturn
        universeOpening.cancel()
        const returnToExtensions = universeLayer.returnToExtensions
        const detailPick = win.takeDockPickDetail(universeLayer)
        const pick = openingPick || detailPick
        win.closeOnePieceArc()
        universeLayer.active = false
        win.finishDockPickDetail(universeLayer, pick)
        if (returnToExtensions) win.openExtensionsPage()
        else if (origin && !pick) Qt.callLater(function() {
            if (page.visible && page.enabled) homeUniverses.restoreFocus(origin)
        })
    }
    function openUniverseAudio(item, keepUniverse) {
        if (!item) return
        if (item.medium === "audiobook" && item.workId && item.recordingId) {
            openAudiobookBridge(item, "", null, keepUniverse ? item : null)
            return
        }
        const target = UniverseAudio.vinylItem(item)
        if (target) openUniverseVinyl(target, item.title, universeLayer.active)
    }
    // Universe trailers play full screen over the Universe page through Vinyl's
    // yt-dlp video player, without switching to Vinyl; Back returns to the page (Hemanth 2026-11-30).
    function openUniverseTrailer(video) {
        if (!video || !/^[A-Za-z0-9_-]{11}$/.test(String(video.videoId || ""))) return
        if (!vinylEnabled || !vinylProfileActive || universeTrailer.active) return
        // The layer shows at once. Build Vinyl hidden on first use, and use the
        // request object to identify this particular trailer through teardown.
        universeTrailer.invoker = win.activeFocusItem
        universeTrailer.title = String(video.title || "")
        universeTrailer.request = { videoId: video.videoId, title: video.title, cover: video.cover || "" }
        universeTrailer.active = true
        if (!win.vinylWorld) {
            var found = false
            for (var i = 0; i < openModes.count; ++i)
                if (openModes.get(i).mode === "Vinyl") found = true
            if (!found) openModes.append({ mode: "Vinyl" })
        }
        win.startPendingUniverseTrailer()
    }
    function startPendingUniverseTrailer() {
        const request = universeTrailer.request
        const world = win.vinylWorld
        if (!request || !universeTrailer.active || universeTrailer.playbackWorld
                || !universeTrailer.item || !world || !world.canEnterVinyl || !vinylProfileActive) return
        universeTrailer.playbackWorld = world
        world.trailerSurface = universeTrailer.item.surface
        if (!world.session.beginUniverseTrailer(request)) {
            win.failUniverseTrailer(qsTr("Trailer unavailable."), request)
            return
        }
        if (universeTrailer.request === request) universeTrailer.item.takeKeyboardFocus()
    }
    function failUniverseTrailer(message, request) {
        if (!request || request !== universeTrailer.request) return
        win.closeUniverseTrailer(true, request)
        localLaunchToast.flash(message, false)
    }
    function closeUniverseTrailer(resumePlayback, request) {
        const activeRequest = universeTrailer.request
        if (!universeTrailer.active || (request && request !== activeRequest)) return
        const world = universeTrailer.playbackWorld
        const invoker = universeTrailer.invoker
        universeTrailer.request = null
        universeTrailer.invoker = null
        universeTrailer.playbackWorld = null
        if (world) world.trailerSurface = null
        universeTrailer.active = false
        if (world) world.session.endUniverseTrailer(activeRequest, resumePlayback !== false)
        if (resumePlayback === false) return
        if (invoker && invoker.forceActiveFocus) invoker.forceActiveFocus(Qt.OtherFocusReason)
        else if (universeLayer.item && universeLayer.item.takeKeyboardFocus) universeLayer.item.takeKeyboardFocus()
    }
    // Dock picker "Top 5 Songs": resolve the chart card to a playable song, then open
    // Vinyl playing it through the same hand-off as Universe songs.
    property var pendingDockSong: null
    function playDockSong(item) {
        if (!item || !item.id || !vinylEnabled || !vinylProfileActive || typeof VinylProvider === "undefined") return
        const id = VinylProvider.requestPayload("dock-song", "resolveCatalogueItem", item.id, { item: item })
        win.pendingDockSong = id >= 0 ? { id: id, item: item } : null
    }
    Connections {
        target: typeof VinylProvider !== "undefined" ? VinylProvider : null
        ignoreUnknownSignals: true
        function onCompleted(lane, id, data, error) {
            const pending = win.pendingDockSong
            if (lane !== "dock-song" || !pending || pending.id !== id) return
            win.pendingDockSong = null
            try { data = JSON.parse(JSON.stringify(data)) } catch (conversionError) { data = null }
            const tracks = !error && data && data.matched === true && data.record && Array.isArray(data.record.tracks)
                ? data.record.tracks : []
            if (!tracks.length) return
            win.openUniverseVinyl({
                destination: { kind: "song", provider: "youtube-music", providerId: String(tracks[0].videoId || "") },
                trackIndex: 0, playOnOpen: true, record: data.record
            }, pending.item.title, false)
        }
    }
    function openUniverseVinyl(target, title, keepUniverse) {
        if (!vinylEnabled || !vinylProfileActive) return
        if (guardNamedCollectionsNavigation(function() { win.openUniverseVinyl(target, title, keepUniverse) })) return
        win.cancelPendingVinylContinueOpen()
        const request = { target: target, title: title, generation: vinylShellGeneration,
                          keepUniverse: keepUniverse === true }
        if (keepUniverse) universeLayer.vinylOrigin = worldStack.current
        pendingUniverseVinyl = request
        openWorld("Vinyl")
        if (worldStack.current !== "Vinyl") {
            if (pendingUniverseVinyl === request) pendingUniverseVinyl = null
            return
        }
        if (keepUniverse) universeLayer.parkedForVinyl = true
        else closeUniverse()
        Qt.callLater(win.applyUniverseVinyl)
    }
    function applyUniverseVinyl() {
        if (!hasPendingUniverseVinyl() || !vinylWorld || !vinylWorld.hostReady
                || worldStack.current !== "Vinyl") return
        if (pendingUniverseVinyl.keepUniverse && universeLayer.parkedForVinyl
                && vinylWorld.externalDetailReturnDepth < 0)
            vinylWorld.externalDetailReturnDepth = vinylWorld.routeStack.length
        if (!vinylWorld.canEnterVinyl) return
        const target = pendingUniverseVinyl.target
        vinylWorld.activateItem(target)
        pendingUniverseVinyl = null
    }
    function restoreUniverseFromVinyl() {
        if (!universeLayer.active || !universeLayer.parkedForVinyl) return false
        if (universeLayer.vinylOrigin) {
            win.openWorld(universeLayer.vinylOrigin)
        } else {
            universeLayer.parkedForVinyl = false
            win.showHome()
        }
        if (universeLayer.item && universeLayer.item.takeKeyboardFocus)
            Qt.callLater(universeLayer.item.takeKeyboardFocus)
        return true
    }
    function openOnePieceArc(arc) {
        if (!arc) return
        onePieceArcLayer.arcData = arc
        onePieceArcLayer.active = true
    }
    function closeOnePieceArc() {
        onePieceArcLayer.active = false
        onePieceArcLayer.arcData = null
        if (universeLayer.active && universeLayer.item && universeLayer.item.takeKeyboardFocus)
            Qt.callLater(universeLayer.item.takeKeyboardFocus)
    }
    function routeUniverseSeries(e) {
        var requested = (e && e.requestedVolumeNumber) ? String(e.requestedVolumeNumber) : ""
        if (e && e.provider === "weebcentral") win.openWeebCentralSeries(e.title || "", requested)
        else if (e && e.provider === "tankoban") win.openSeries(e.title || "", e.malId || "", {
            malId: e.malId || "", seriesId: e.seriesId || "",
            sourceSearchTitle: e.sourceSearchTitle || "",
            sourceSearchAliases: e.sourceSearchAliases || [],
            sourceRequiredMarkers: e.sourceRequiredMarkers || []
        }, requested)
        else if (e && e.provider === "anilist" && Number(e.malId) > 0)
            win.openSeries(e.title || "", String(e.malId), null, requested)
        else win.openSeries((e && e.title) || e || "", "", null, requested)
    }
    function openOnePaceArc(arc) { win.openExtensionsPage("theatre") }
    // The anime strip's One Pace frame: the add-on's own series when it is on, else the
    // Extensions page where it is switched on.
    function openUniverseOnePace(entry) {
        for (var i = 0; i < win.installedExtensions.length; i++) {
            var extension = win.installedExtensions[i]
            if (extension && extension.id === "com.onepace.fedew" && extension.enabled === true) {
                win.openTheatreSeries({ id: "pp_onepace", type: "series", title: "One Pace",
                                        cover: String(entry.cover || ""), art: String(entry.cover || "") })
                return
            }
        }
        win.openExtensionsPage("theatre")
    }

    // world (optional, R1 2026-08-21): lands the page straight on that world's Sources
    // tab instead of the default "theatre" — the manga picker's empty-state route
    // passes "tankoban" so enabling Nyaa is one click, not a hunt through tabs.
    property string pendingExtensionConfiguration: ""
    property bool pendingStreamExtensionSetup: false
    property bool pendingPlaySourcesBrowse: false
    property bool pendingVinylResolver: false
    function openStreamExtensionSetup() {
        win.openExtensionsPage("theatre", "", true)
    }
    function openPlaySourcesExtensions() {
        win.openExtensionsPage("theatre", "", "playSources")
    }
    function openPendingStreamExtensionSetup() {
        if (!pendingStreamExtensionSetup || !extensionsLayer.active || !extensionsLayer.item) return
        pendingStreamExtensionSetup = false
        extensionsLayer.item.openSuggestedStreamSource()
    }
    function openPendingPlaySourcesBrowse() {
        if (!pendingPlaySourcesBrowse || !extensionsLayer.active || !extensionsLayer.item) return
        pendingPlaySourcesBrowse = false
        extensionsLayer.item.openPlaySources()
    }
    property bool tvExtensionsFromPicker: false
    function openExtensionsPage(world, configurationId, suggestedStreamSource) {
        if (win.guardNamedCollectionsNavigation(function() { win.openExtensionsPage(world, configurationId, suggestedStreamSource) })) return
        if (!extensionsLayer.active) {
            const opener = shellLayerFocus.remember(extensionsLayer)
            win.tvExtensionsFromPicker = win.televisionMode && taskbar.pickerShown
                && opener?.objectName === "dockShortcut_extensions"
        }

        developerToolsLayer.active = false
        pendingExtensionConfiguration = String(configurationId || "")
        pendingStreamExtensionSetup = suggestedStreamSource === true
        pendingPlaySourcesBrowse = suggestedStreamSource === "playSources"
        pendingVinylResolver = suggestedStreamSource === "vinylResolver"
        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        vaultLayer.active = false
        extensionsLayer.active = true
        if (world && extensionsLayer.item) extensionsLayer.item.world = world
        win.openPendingExtensionConfiguration()
        win.openPendingStreamExtensionSetup()
        win.openPendingPlaySourcesBrowse()
        win.openPendingVinylResolver()
        taskbar.open = false
        if (extensionsLayer.item && extensionsLayer.item.takeKeyboardFocus)
            Qt.callLater(extensionsLayer.item.takeKeyboardFocus)
    }
    function openPendingVinylResolver() {
        if (!pendingVinylResolver || !extensionsLayer.item) return
        pendingVinylResolver = false
        extensionsLayer.item.openVinylResolver()
    }
    function openPendingExtensionConfiguration() {
        if (!pendingExtensionConfiguration.length || !extensionsLayer.item) return
        extensionsLayer.item.openConfiguration(pendingExtensionConfiguration)
        pendingExtensionConfiguration = ""
    }
    function closeExtensionsPage(restoreFocus = true) {
        pendingExtensionConfiguration = ""
        pendingStreamExtensionSetup = false
        pendingPlaySourcesBrowse = false
        pendingVinylResolver = false
        extensionsLayer.active = false
        if (restoreFocus && win.tvExtensionsFromPicker) taskbar.open = true
        win.tvExtensionsFromPicker = false
        if (restoreFocus) shellLayerFocus.restore(extensionsLayer)
        else shellLayerFocus.discard(extensionsLayer)
    }

    function openDeveloperToolsPage() {
        if (!win.dockScreenshot || developerToolsLayer.active) return
        if (win.guardNamedCollectionsNavigation(win.openDeveloperToolsPage)) return
        shellLayerFocus.remember(developerToolsLayer)

        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        vaultLayer.active = false
        extensionsLayer.active = false
        updateLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        taskbar.open = false
        developerToolsLayer.active = true
    }
    function closeDeveloperToolsPage() {
        developerToolsLayer.active = false
        shellLayerFocus.restore(developerToolsLayer)
    }

    // ---- Update page: the verified release chronicle, mutually exclusive with the other
    // taskbar full-pages. Opening it marks only the current release as seen; availability stays.
    function openUpdatePage() {
        if (win.guardNamedCollectionsNavigation(function() { win.openUpdatePage() })) return
        if (!updateLayer.active) shellLayerFocus.remember(updateLayer)

        developerToolsLayer.active = false
        win.parkFeria(true)
        win.bookRouteGeneration += 1
        downloadsLayer.active = false
        extensionsLayer.active = false
        vaultLayer.active = false
        historyStatsLayer.active = false
        syncCenterLayer.active = false
        updateLayer.active = true
        // Full-bleed: the chronicle owns the whole page. The taskbar closes like
        // every other full-page destination (Downloads/Vault/Extensions)
        // and still reveals on hover for session switching.
        taskbar.open = false
        if (typeof Updates !== "undefined" && Updates.markSeen)
            Updates.markSeen()
    }
    function closeUpdatePage() {
        updateLayer.active = false
        shellLayerFocus.restore(updateLayer)
    }
    property Item feedbackInvoker: null
    FeedbackDraftStore {
        id: requestDrafts
        profileId: typeof ProfileRuntime !== "undefined" ? ProfileRuntime.activeProfileId : ""
        service: typeof FeedbackRequests !== "undefined" ? FeedbackRequests : null
    }
    Connections {
        target: typeof ProfileRuntime !== "undefined" ? ProfileRuntime : null
        function onStoresAboutToChange() {
            theatreRemoval.shown = false
            win.closeFeedback(true)
        }
    }
    function openFeedback(invoker, homeFeedbackKind = "") {
        if (win.guardNamedCollectionsNavigation(function() { win.openFeedback(invoker, homeFeedbackKind) })) return
        if (feedbackLayer.active || feedbackLayer.capturingBackdrop) return
        feedbackLayer.universeRequest = !!invoker && !homeFeedbackKind
        feedbackLayer.homeFeedbackKind = homeFeedbackKind
        if (feedbackLayer.requestForm && !requestDrafts.profileId) return
        const generation = ++feedbackLayer.generation
        win.feedbackInvoker = invoker || win.activeFocusItem
        taskbar.open = false
        if (feedbackLayer.requestForm && !win.androidHost) {
            feedbackLayer.capturingBackdrop = true
            if (win.contentItem.grabToImage(function(result) {
                if (generation !== feedbackLayer.generation) return
                feedbackLayer.capturingBackdrop = false
                feedbackLayer.backdrop = result
                feedbackLayer.active = true
            })) return
            feedbackLayer.capturingBackdrop = false
            feedbackLayer.active = true
            return
        }
        feedbackLayer.active = true
    }
    function closeFeedback(profileChanging = false) {
        if (!profileChanging && feedbackLayer.requestForm && feedbackLayer.item && feedbackLayer.item.sending) return
        const generation = ++feedbackLayer.generation
        if (feedbackLayer.active && win.androidHost && !win.phonePreviewActive && win.shellInputMethod.visible)
            win.shellInputMethod.hide()
        feedbackLayer.active = false
        feedbackLayer.capturingBackdrop = false
        feedbackLayer.backdrop = null
        const invoker = win.feedbackInvoker
        win.feedbackInvoker = null
        if (profileChanging) return
        Qt.callLater(function() {
            if (generation === feedbackLayer.generation && invoker && invoker.visible && invoker.enabled)
                invoker.forceActiveFocus()
        })
    }
    function routeDownloadItem(item) {
        if (item.world === "biblio" && Qt.platform.os === "android"
                && !BiblioApi.readableDownloadedPath(item.path)) {
            localLaunchToast.flash(qsTr("Colosseum reads EPUB and PDF books."), false)
            return
        }
        win.closeDownloadsPage(false)
        if (item.world === "theatre") {
            // Downloaded videos take the SAME check-in as streams (spec 2026-07-06 parity):
            // a real session (taskbar tile, honest minimize) with identity (Continue store,
            // online subtitles). Resume where a previous watch left off, if the store knows one.
            var prog = Progress.get("video", item.id || "")
            var pos = (prog && prog.resume && Number(prog.resume.position || 0) > 0)
                      ? Number(prog.resume.position) : 0
            win.openLocalVideoSession({ "path": item.path, "id": item.id || "",
                                        "title": item.title || "", "art": item.art || "",
                                        "playbackContext": item.playbackContext || ({}),
                                        "kind": item.kind || "", "position": pos })
        } else if (item.world === "biblio") {
            win.openBookSession(item.path, { id: item.id || item.path, title: item.title || "",
                author: item.author || "", editionId: item.editionId || item.id || "",
                cover: /^https?:\/\//i.test(item.art || "") ? item.art : "",
                editionTransport: item.editionTransport || (String(item.id || "").length === 40 ? "torrent" : "books") })
        } else if (item.kind === "comic") {
            // A demuxed pack child carries packRole (Slice 1 field, forwarded by
            // tankobanItems from downloadedIssueRow). Route it to the downloads-backed
            // pack shelf — NOT the live gc:/gcd: tag lanes, which can't see the demuxed
            // volumes. Ordinary single issues (empty packRole) stay on the existing paths.
            if (item.packRole && String(item.packRole).length > 0) {
                win.openPackSeries({ seriesId: item.seriesId,
                                     seriesTitle: item.seriesTitle,
                                     resumeChapterId: item.id })
            } else if (String(item.seriesId || "").indexOf("gc:") === 0)
                win.openWesternAt(item.seriesTitle, String(item.seriesId).slice(3), item.id)
            else if (String(item.seriesId || "").indexOf("gcd:") === 0)
                win.openGcdSeries({ gcdId: Number(String(item.seriesId).slice(4)),
                                    title: item.seriesTitle, resumeChapterId: item.id })
            else
                console.log("[route] ignoring unknown comic id:", item.seriesId)
        } else {
            win.openSeriesAt(item.seriesTitle, item.seriesId, item.id, item.itemKind)
        }
    }
    // Play-while-arriving (2026-07-20): a LIVE theatre job can be watched now — the
    // player streams the same resolved url the download is pulling. Progress shares
    // the video id, so the landed copy resumes where the live watch left off.
    function routeArrivingPlay(job) {
        if (!job || !String(job.url || "").length) return
        win.cancelCatalogueRoute()
        win.closeDownloadsPage(false)
        var prog = Progress.get("video", job.id || "")
        var pos = (prog && prog.resume && Number(prog.resume.position || 0) > 0)
                  ? Number(prog.resume.position) : 0
        // disk-first (2026-07-31): with enough of the file on disk to probe and play
        // (8MB floor), the session opens on the .part instead of re-streaming bytes we
        // already have. Below the floor the stream url behaves exactly as before.
        var part = (Number(job.received || 0) > 8 * 1024 * 1024) ? String(job.partPath || "") : ""
        Sessions.openOrSwitch({
            "appType": "theatre", "contentKind": "movie", "title": job.title || "Video",
            "target": { "showKey": EpisodeBrowser.seriesRootId(job.id || ""),
                        "streamUrl": job.url, "partPath": part, "id": job.id || "",
                        "title": job.title || "", "headers": job.headers || ({}),
                        "playbackContext": job.playbackContext || ({}),
                        "art": job.art || "", "kind": job.kind || "", "position": pos }
        })
    }
    // Landed-restore guard: an Arriving session restored after the download finished
    // (app restart) must not chase a dead url when the file is already on disk.
    function downloadedVideoPath(id) {
        if (!id || typeof Download === "undefined") return ""
        var vids = Download.downloadedVideos() || []
        for (var i = 0; i < vids.length; i++)
            if (vids[i].id === id) return String(vids[i].path || "")
        return ""
    }
    function routeDownloadWorld(worldKey) {
        win.closeDownloadsPage(false)
        var medium = worldKey === "tankoban" ? "Tankoban"
                   : (worldKey === "biblio" || worldKey === "audiobook") ? "Biblio"
                   : worldKey === "vinyl" ? "Vinyl" : "Theatre"
        win.openWorld(medium)
    }
    readonly property string vinylDownloadProfileScope: (typeof VinylProfileScope !== "undefined") ? VinylProfileScope : ""
    property var pendingVinylDownload: null
    onVinylDownloadProfileScopeChanged: pendingVinylDownload = null
    function routeDownloadVinylTrack(track) {
        if (!track || !win.vinylEnabled || !win.vinylProfileActive || !win.vinylDownloadProfileScope) return
        win.routeDownloadWorld("vinyl")
        if (worldStack.current !== "Vinyl") return
        pendingVinylDownload = { item: track, profileScope: win.vinylDownloadProfileScope }
        Qt.callLater(win.applyVinylDownload)
    }
    function applyVinylDownload() {
        const pending = pendingVinylDownload
        if (!pending || !win.vinylProfileActive || worldStack.current !== "Vinyl"
                || downloadsLayer.active || pending.profileScope !== win.vinylDownloadProfileScope) {
            pendingVinylDownload = null
            return
        }
        if (!win.vinylWorld || !win.vinylWorld.canEnterVinyl) return
        pendingVinylDownload = null
        win.vinylWorld.openDownloadedTrack(pending.item)
    }
    Connections {
        target: win.vinylWorld
        function onCanEnterVinylChanged() {
            if (win.pendingVinylDownload) Qt.callLater(win.applyVinylDownload)
        }
    }
    Connections {
        target: worldStack
        function onCurrentChanged() {
            if (worldStack.current !== "Vinyl") win.pendingVinylDownload = null
        }
    }

    // "Open in Vinyl" on a finished album download: enter Vinyl, then open that album in the library
    // (falls back to the library shelf while its import has not landed yet).
    function routeDownloadVinylAlbum(album) {
        win.routeDownloadWorld("vinyl")
        Qt.callLater(function() {
            if (win.vinylWorld && win.vinylWorld.openDownloadedAlbum)
                win.vinylWorld.openDownloadedAlbum(album)
        })
    }
    function routeDownloadedAudiobook(item, pickerIntent) {
        if (!item || !String(item.bookPath || "").length || (pickerIntent && item.missing)) return
        if (!pickerIntent) win.closeDownloadsPage(false)
        const sessionId = win.openBookSession(item.bookPath, {
            "id": item.bookId || item.bookPath,
            "title": item.title || "Book",
            "author": item.author || "",
            "pairKey": item.id || "",
            // The dock's audiobook picker is for listening; "Open book" is for reading.
            "resume": { readAlongKey: pickerIntent && item.recordingKey || "" }
        })
        if (pickerIntent && sessionId && Sessions.activeId === sessionId && bookReaderLayer.active
                && bookReaderLayer.status !== Loader.Error)
            win.dockPickAudiobookReturn = { sessionId: sessionId, intent: pickerIntent }
    }
    function routeDownloadListen(item) {
        const key = item && item.recordingKey
        const downloads = audiobookFlow.downloads
        if (key && !item.missing && downloads && downloads.resolveRecordingKey(key) === key
                && audiobookFlow.openListen(key, item)) {
            if (worldStack.current !== "Biblio") win.openWorld("Biblio")
            win.closeDownloadsPage(false)
        } else if (downloadsLayer.item) {
            downloadsLayer.item.abRefresh()
            downloadsLayer.item.mutationMessage = qsTr("This downloaded recording could not be opened.")
        }
    }

    function beginSmartPickPlayer(title, backdrop, subType, subId, playbackContext) {
        win.cancelCatalogueRoute()
        setGuiStallContext("open", "Player")
        win.smartPickPlayerPending = true
        win.showPlayer()
        if (!playerLayer.item) {
            win.queueSmartPickPlayerOpen(title, backdrop, subType, subId, playbackContext)
            return
        }
        if (playerLayer.item.beginSmartPick)
            playerLayer.item.beginSmartPick(title, backdrop, subType, subId, playbackContext)
        else
            win.chooseSmartPickSourceManually()
    }
    function chooseSmartPickSourceManually() {
        if (!win.smartPickPlayerPending) return
        if (theatreSeriesLayer.item && theatreSeriesLayer.item.chooseSmartPickSourceManually)
            theatreSeriesLayer.item.chooseSmartPickSourceManually()
        win.closePlayer()
    }
    function smartPickNoSource() {
        if (win.smartPickPlayerPending) win.closePlayer()
    }
    function openPlayer(infoHash, fileIdx, title, backdrop, subType, subId, streamCandidates, playbackContext) {
        win.cancelCatalogueRoute()
        setGuiStallContext("open", "Player")
        win.showPlayer()
        if (!playerLayer.item) {
            win.queueDirectPlayerOpen(infoHash, fileIdx, title, backdrop, subType, subId,
                                      streamCandidates || [], playbackContext || ({}))
            return
        }
        win.requestTheatreAudio()
        playerLayer.item.playTorrent(infoHash, fileIdx, title, backdrop, subType, subId,
                                     streamCandidates || [], playbackContext || ({}))
    }

    function openWatchPartyRoomSource() {
        if (typeof WatchPartyUi === "undefined" || !WatchPartyUi.inRoom)
            return false
        var source = WatchPartyUi.roomSource || ({})
        if (String(source.kind || "") !== "torrent")
            return false
        var hash = String(source.infoHash || "").toLowerCase()
        var fileIdx = Number(source.fileIdx || 0)
        if (hash.length !== 40 || !isFinite(fileIdx) || fileIdx < 0 || Math.floor(fileIdx) !== fileIdx)
            return false
        if (playerLayer.active && playerLayer.item
                && playerLayer.item.watchPartySourceEligible
                && playerLayer.item.watchPartySourceMatchesRoom) {
            playerLayer.item.syncWatchPartyPlayerObservation()
            return true
        }
        win.showPlayer()
        if (!playerLayer.item) {
            win.queueWatchPartyPlayerOpen()
            return true
        }
        var candidate = { "infoHash": hash, "fileIdx": fileIdx }
        win.requestTheatreAudio()
        playerLayer.item.playTorrent(hash, fileIdx, "Watch Party", "", "", "",
                                    [candidate], { "watchPartyJoin": true })
        return true
    }
    function showPlayer() {
        if (win.televisionMode && !win.playerOpen && !shellLayerFocus.openers.has(playerLayer))
            shellLayerFocus.remember(playerLayer)
        win.playerMini = false
        win.playerOpen = true
    }
    onPlayerOpenChanged: {
        if (!playerOpen) playerMini = false
        if (playerOpen || !win.televisionMode || !shellLayerFocus.openers.has(playerLayer)) return
        shellLayerFocus.restore(playerLayer, () => vaultLayer.open && vaultLayer.item?.focusTvTitleEntry())
    }
    function closePlayer() {
        if (win.smartPickPlayerPending && theatreSeriesLayer.item && theatreSeriesLayer.item.cancelSmartPick)
            theatreSeriesLayer.item.cancelSmartPick()
        win.smartPickPlayerPending = false
        win.pendingPlayerOpen = null
        if (playerLayer.item) playerLayer.item.stop()
        win.playerOpen = false
        setGuiStallContext("navigate", currentSurface || "Home")
    }

    // ---- book detail: Biblio's own dust-jacket page, a layer over the world ----
    function _stableKeyboardIdentity(item) {
        if (!item)
            return ""
        if (item.stableId !== undefined && item.stableId !== null)
            return String(item.stableId)
        return item.objectName ? String(item.objectName) : ""
    }

    function _keyboardCollectionOwner(item) {
        for (var node = item; node; node = node.parent) {
            if (node.keyboardReturnOwner === true && node.currentIndex !== undefined)
                return node
            if (node === win)
                break
        }
        return null
    }

    function _keyboardCollectionIdentity(owner, index) {
        if (!owner || index < 0)
            return ""
        if (owner.keyboardIdentityForIndex)
            return String(owner.keyboardIdentityForIndex(index) || "")
        var items = owner.keyboardItems !== undefined ? owner.keyboardItems : owner.model
        var value = items && items[index]
        if (value && value.entry && value.entry.id !== undefined)
            return String(value.entry.id)
        if (value && value.id !== undefined)
            return String(value.id)
        return ""
    }

    function _keyboardCollectionIndex(owner, identity) {
        if (!owner || !identity)
            return -1
        if (owner.keyboardIndexForIdentity)
            return Number(owner.keyboardIndexForIdentity(identity))
        var items = owner.keyboardItems !== undefined ? owner.keyboardItems : owner.model
        var count = items && items.length !== undefined ? items.length : Number(owner.count || 0)
        for (var i = 0; i < count; ++i) {
            if (win._keyboardCollectionIdentity(owner, i) === String(identity))
                return i
        }
        return -1
    }

    function _keyboardCollectionCount(owner) {
        if (!owner)
            return 0
        var items = owner.keyboardItems !== undefined ? owner.keyboardItems : owner.model
        if (items && items.length !== undefined)
            return Number(items.length)
        return Number(owner.count || 0)
    }

    function _keyboardCollectionModelRevision(owner) {
        if (!owner)
            return undefined
        if (owner.keyboardModelRevision !== undefined)
            return Number(owner.keyboardModelRevision)
        if (owner.modelRevision !== undefined)
            return Number(owner.modelRevision)
        return undefined
    }

    function _keyboardCollectionTarget(owner, index) {
        if (!owner)
            return null
        if (owner.keyboardItemAtIndex)
            return owner.keyboardItemAtIndex(index)
        if (owner.itemAtIndex)
            return owner.itemAtIndex(index)
        if (owner.currentItem && owner.currentIndex === index)
            return owner.currentItem
        if (owner.keyboardItems !== undefined || owner.model !== undefined
                || owner.count !== undefined)
            return null
        return owner
    }

    function _realizeKeyboardCollectionTarget(owner, index) {
        var target = win._keyboardCollectionTarget(owner, index)
        if (target)
            return target
        if (owner && owner.keyboardRevealIndex)
            owner.keyboardRevealIndex(index)
        else if (owner && owner.positionViewAtIndex)
            owner.positionViewAtIndex(index, GridView.Contain)
        return win._keyboardCollectionTarget(owner, index)
    }

    function _scheduleBookReturnLanding(snapshot, generation, owner, index, revision) {
        var pending = { snapshot: snapshot, generation: generation, owner: owner,
                        index: index, revision: revision }
        win.pendingBookReturn = pending
        Qt.callLater(function() {
            if (win.pendingBookReturn !== pending)
                return
            win.pendingBookReturn = null
            if (generation !== win.bookRouteGeneration || !owner
                    || !win._bookReturnTargetUsable(owner)
                    || (revision !== undefined
                        && win._keyboardCollectionModelRevision(owner) !== revision))
                return
            var resolvedIndex = win._keyboardCollectionIndex(owner, snapshot.identity)
            var count = win._keyboardCollectionCount(owner)
            if (resolvedIndex < 0 && count > 0)
                resolvedIndex = Math.max(0, Math.min(count - 1, Number(snapshot.index)))
            if (resolvedIndex < 0 || count <= 0)
                return
            var target = win._keyboardCollectionTarget(owner, resolvedIndex)
            if (!target || !win._bookReturnTargetUsable(target)
                    || !win._bookReturnTargetVisible(target)
                    || (snapshot.identity
                        && win._keyboardCollectionIdentity(owner, resolvedIndex)
                            !== String(snapshot.identity)))
                return
            owner.currentIndex = resolvedIndex
            if (target.forceActiveFocus)
                target.forceActiveFocus(Qt.PopupFocusReason)
        })
    }

    function _layerCoversReturn(layer) {
        if (!layer || layer.active !== true || layer.visible === false
                || Number(layer.opacity) <= 0.01)
            return false
        var item = layer.item
        return !item || (item.visible !== false && Number(item.opacity) > 0.01)
    }

    function _bookReturnCovered() {
        return win._layerCoversReturn(win.bookLayerRef)
            || win._layerCoversReturn(win.bookReaderLayerRef)
            || win._layerCoversReturn(win.playerLayerRef)
            || win._layerCoversReturn(win.searchLayerRef)
            || win._layerCoversReturn(win.vaultLayerRef)
    }

    function _bookReturnTargetVisible(item) {
        if (!item || item.visible === false || item.enabled === false)
            return false
        for (var node = item; node; node = node.parent) {
            if (node.visible === false || node.enabled === false)
                return false
            if (node.opacity !== undefined && Number(node.opacity) <= 0.01)
                return false
            if (node.clip === true) {
                var p0 = item.mapToItem(node, 0, 0)
                var p1 = item.mapToItem(node, Number(item.width), Number(item.height))
                var left = Math.min(p0.x, p1.x)
                var right = Math.max(p0.x, p1.x)
                var top = Math.min(p0.y, p1.y)
                var bottom = Math.max(p0.y, p1.y)
                var targetWidth = right - left
                var targetHeight = bottom - top
                var oversizedWidth = targetWidth > Number(node.width) + 0.000001
                var oversizedHeight = targetHeight > Number(node.height) + 0.000001
                if (oversizedWidth) {
                    var overlapWidth = Math.min(right, Number(node.width))
                        - Math.max(left, 0)
                    if (overlapWidth < Number(node.width) * win.bookReturnIdentifiablePortionRatio)
                        return false
                } else if (left < -0.000001
                           || right > Number(node.width) + 0.000001) {
                    return false
                }
                if (oversizedHeight) {
                    var overlapHeight = Math.min(bottom, Number(node.height))
                        - Math.max(top, 0)
                    if (overlapHeight < Number(node.height) * win.bookReturnIdentifiablePortionRatio)
                        return false
                } else if (top < -0.000001
                           || bottom > Number(node.height) + 0.000001) {
                    return false
                }
            }
            if (node === win)
                break
        }
        return true
    }

    function _bookReturnTargetUsable(item) {
        if (!item || item.visible === false || item.enabled === false)
            return false
        for (var node = item; node; node = node.parent) {
            if (node.visible === false || node.enabled === false
                    || (node.opacity !== undefined && Number(node.opacity) <= 0.01))
                return false
            if (node === win)
                break
        }
        return true
    }

    function _captureBookReturn() {
        var item = win.activeFocusItem
        var owner = win._keyboardCollectionOwner(item)
        var index = owner ? Number(owner.currentIndex) : -1
        var identity = owner ? win._keyboardCollectionIdentity(owner, index)
                             : win._stableKeyboardIdentity(item)
        if (!item || !identity)
            return null
        var scrolls = []
        for (var node = item; node; node = node.parent) {
            if (node.contentX !== undefined && node.contentY !== undefined) {
                scrolls.push({ flick: node, x: Number(node.contentX), y: Number(node.contentY) })
            }
            if (node === win)
                break
        }
        return {
            item: item,
            identity: identity,
            owner: owner,
            index: index,
            scrolls: scrolls
        }
    }

    function _restoreBookReturn(snapshot, generation, deferred) {
        if (!snapshot || (generation !== undefined && generation !== win.bookRouteGeneration)
                || win._bookReturnCovered())
            return false
        var target = null
        var resolvedOwnerIndex = -1
        var resolvedOwnerRevision = undefined
        var targetRealizationRequested = false
        if (snapshot.owner && win._bookReturnTargetUsable(snapshot.owner)) {
            resolvedOwnerRevision = win._keyboardCollectionModelRevision(snapshot.owner)
            var index = win._keyboardCollectionIndex(snapshot.owner, snapshot.identity)
            var count = win._keyboardCollectionCount(snapshot.owner)
            if (index < 0 && count > 0)
                index = Math.max(0, Math.min(count - 1, snapshot.index))
            if (index >= 0 && count > 0) {
                resolvedOwnerIndex = index
                snapshot.owner.currentIndex = index
                target = win._realizeKeyboardCollectionTarget(snapshot.owner, index)
                targetRealizationRequested = true
            }
        } else if (snapshot.item
                   && win._stableKeyboardIdentity(snapshot.item) === snapshot.identity) {
            target = snapshot.item
        }
        if (!win._bookReturnTargetUsable(target)
                && (!snapshot.owner || resolvedOwnerIndex < 0))
            return false
        for (var i = 0; i < snapshot.scrolls.length; ++i) {
            var saved = snapshot.scrolls[i]
            var flick = saved.flick
            if (!flick || flick.visible === false || flick.enabled === false)
                continue
            if (flick.contentX !== undefined) {
                var minX = flick.originX - flick.leftMargin
                var maxX = Math.max(minX, flick.originX + flick.contentWidth
                        - flick.width + flick.rightMargin)
                flick.contentX = Math.max(minX, Math.min(maxX, saved.x))
            }
            if (flick.contentY !== undefined) {
                var minY = flick.originY - flick.topMargin
                var maxY = Math.max(minY, flick.originY + flick.contentHeight
                        - flick.height + flick.bottomMargin)
                flick.contentY = Math.max(minY, Math.min(maxY, saved.y))
            }
        }
        if (snapshot.owner && resolvedOwnerIndex >= 0) {
            // Restore a valid historical owner offset first. A minimal owner reveal is only
            // needed when the resolved identity is clipped after reorder/removal/shrink.
            target = win._keyboardCollectionTarget(snapshot.owner, resolvedOwnerIndex)
            if (!target && !targetRealizationRequested)
                target = win._realizeKeyboardCollectionTarget(snapshot.owner, resolvedOwnerIndex)
            if (!win._bookReturnTargetVisible(target)) {
                if (target || !targetRealizationRequested) {
                    if (snapshot.owner.keyboardRevealIndex)
                        snapshot.owner.keyboardRevealIndex(resolvedOwnerIndex)
                    else if (snapshot.owner.positionViewAtIndex)
                        snapshot.owner.positionViewAtIndex(resolvedOwnerIndex, GridView.Contain)
                }
                target = win._keyboardCollectionTarget(snapshot.owner, resolvedOwnerIndex)
                if (!target && !targetRealizationRequested)
                    target = win._realizeKeyboardCollectionTarget(snapshot.owner, resolvedOwnerIndex)
            }
        }
        if (!win._bookReturnTargetVisible(target)) {
            if (!deferred && snapshot.owner && resolvedOwnerIndex >= 0) {
                snapshot.owner.forceActiveFocus(Qt.PopupFocusReason)
                win._scheduleBookReturnLanding(snapshot, generation, snapshot.owner,
                                               resolvedOwnerIndex, resolvedOwnerRevision)
                return true
            }
            return false
        }
        if (target.forceActiveFocus)
            target.forceActiveFocus(Qt.PopupFocusReason)
        return target.activeFocus === true || (snapshot.owner && snapshot.owner.activeFocus === true)
    }

    function openBook(b, pickerIntent, opener) {
        const snapshot = opener || win.vaultOpener("book") || shellLayerFocus.capture(bookLayer)
        if (!BiblioApi.bookIdentity(b)) {
            win.resolveBiblioTitle(BiblioApi.bookForRoute(b), false, pickerIntent, snapshot)
            return
        }
        win.cancelCatalogueRoute()
        const pickerReturn = win.prepareDockPickDetail(bookLayer, pickerIntent)
        win.pendingBookReturn = null
        if (!bookLayer.active) {
            shellLayerFocus.remember(bookLayer, undefined, snapshot)
            win.bookReturnSnapshot = win._captureBookReturn()
        }
        win.bookRouteGeneration += 1
        bookLayer.book = BiblioApi.bookForRoute(b)
        bookLayer.active = true
        win.attachDockPickDetail(bookLayer, pickerReturn)
    }

    function resolveBiblioTitle(book, audio, pickerIntent, opener) {
        if (!book.title) return
        win.cancelCatalogueRoute()
        const generation = _catalogueRouteGeneration
        biblioMatchPicker.title = book.title
        biblioMatchPicker.audio = audio
        biblioMatchPicker.generation = generation
        biblioMatchPicker.matches = []
        biblioMatchPicker.loading = true
        biblioMatchPicker.message = ""
        biblioMatchIntent = { picker: pickerIntent, opener: opener }
        biblioMatchPicker.open()
        let completed = false
        function resolved(books, error) {
            completed = true
            if (generation !== _catalogueRouteGeneration) return
            _catalogueRouteCancel = null
            if (books.length === 1) {
                win.openBiblioMatch(books[0], audio, biblioMatchIntent)
                return
            }
            biblioMatchPicker.matches = books
            biblioMatchPicker.loading = false
            biblioMatchPicker.message = error ? qsTr("The catalogue could not be reached.")
                                              : qsTr("No exact match found.")
        }
        const cancel = audio
            ? AudiobookShelfApi.search(audiobookFlow.catalog, book.title, function(rows, error) {
                resolved(BiblioApi.exactBookMatches(rows, book.title, book.author), error)
            })
            : BiblioApi.lookupBookMatches(book.title, book.author, resolved)
        if (!completed && generation === _catalogueRouteGeneration) _catalogueRouteCancel = cancel
    }

    property var biblioMatchIntent: null
    function openBiblioMatch(book, audio, intent) {
        if (!audio) { win.openBook(book, intent?.picker, intent?.opener); return }
        win.cancelCatalogueRoute()
        audiobookFlow.openWork(book.workId, book.recordingId, book)
    }

    BiblioMatchPicker {
        id: biblioMatchPicker
        onPicked: (book) => win.openBiblioMatch(book, audio, win.biblioMatchIntent)
        onClosed: if (generation === win._catalogueRouteGeneration) win.cancelCatalogueRoute()
    }
    function closeBook() {
        var generation = ++win.bookRouteGeneration
        win.pendingBookReturn = null
        const pick = win.takeDockPickDetail(bookLayer)
        var snapshot = win.bookReturnSnapshot
        win.bookReturnSnapshot = null
        bookLayer.active = false
        if (win.returnToVault("book")) {
            shellLayerFocus.restore(bookLayer, () => true)
            return
        }
        if (win.finishDockPickDetail(bookLayer, pick)) {
            shellLayerFocus.discard(bookLayer)
            return
        }
        const reopenedCollections = win.restoreNamedCollectionsReturn()
        shellLayerFocus.restore(bookLayer, function(reason) {
            return !reopenedCollections && reason !== Qt.MouseFocusReason && snapshot
                && win._restoreBookReturn(snapshot, generation)
        })
    }

    // ---- the reader: ReaderShell (Reader 4 and Read Along), or BiblioPdfReader for a PDF. bookMeta
    //      stays on the layer for the session/Continue records; the shell itself needs only the path
    //      (it derives identity + resumes through Reader2Bridge/BookStores). ----
    function openBookReader(path, book) {
        if (!path) return
        if (win.televisionMode && !bookReaderLayer.active) shellLayerFocus.remember(bookReaderLayer)
        setGuiStallContext("open", "Reader")
        bookReaderLayer.bookPath = path
        bookReaderLayer.bookMeta = book || ({})
        if (bookReaderLayer.reuses(path)) {
            bookReaderLayer.item.bookMeta = bookReaderLayer.bookMeta   // fresh catalog identity per book
            bookReaderLayer.item.openBook(path)
        } else if (bookReaderLayer.item) {
            bookReaderLayer.item.bookMeta = bookReaderLayer.bookMeta   // just reloaded for a new format
        } else bookReaderLayer.active = true
    }
    function closeBookReader() {
        bookReaderLayer.active = false
        setGuiStallContext("navigate", currentSurface || "Home")
    }

    // ---- search: each world supplies its own catalogue to the shared search surface. ----
    function openDockSearch() {
        if (win.portraitDockSearch) win.openSearch(true)
    }

    function openSearch(fromDock = false) {
        win.cancelPendingVinylContinueOpen()
        if (win.guardNamedCollectionsNavigation(function() { win.openSearch(fromDock) })) return
        developerToolsLayer.active = false
        if (fromDock) {
            win.parkFeria(true)
            downloadsLayer.active = false
            vaultLayer.active = false
            extensionsLayer.active = false
            updateLayer.active = false
            historyStatsLayer.active = false
            syncCenterLayer.active = false
            if (worldStack.current === "") {
                homeUniverses.focusSearch()
                return
            }
        }
        win.cancelCatalogueRoute()
        win.bookRouteGeneration += 1
        setGuiStallContext("open", "Search")
        var w = worldStack.current
        if (w === "Vinyl" && win.vinylWorld) { win.vinylWorld.enterDiscoverSearch(true, false); return }
        if (w === "Biblio") {
            if (win.televisionMode && !searchLayer.active) shellLayerFocus.remember(searchLayer)
            searchLayer.active = true
            return
        }
        if (win.televisionMode && !worldSearchLayer.active && (w === "Tankoban" || w === "Theatre"))
            shellLayerFocus.remember(worldSearchLayer)
        if (w === "Tankoban") {
            worldSearchLayer.searchMode = "Tankoban"
            worldSearchLayer.placeholder = "Search manga…"
            worldSearchLayer.active = true
        } else if (w === "Theatre") {
            worldSearchLayer.searchMode = "Theatre"
            worldSearchLayer.placeholder = "Search movies & series…"
            worldSearchLayer.active = true
        }
    }
    function closeSearch() {
        const restore = win.televisionMode && searchLayer.active
        searchLayer.active = false
        if (restore) shellLayerFocus.restore(searchLayer)
        setGuiStallContext("navigate", currentSurface || "Home")
    }
    function closeWorldSearch(restoreFocus = true) {
        if (win.vinylWorld && win.vinylWorld.searchOpen) win.vinylWorld.closeSearch()
        const restore = win.televisionMode && worldSearchLayer.active && restoreFocus
        worldSearchLayer.active = false
        if (restore) shellLayerFocus.restore(worldSearchLayer)
        setGuiStallContext("navigate", currentSurface || "Home")
    }
    function routeWorldSearchItem(data) {
        if (data && data.notice) return   // a cooldown/status notice row isn't clickable content
        const opener = win.televisionMode ? shellLayerFocus.openers.get(worldSearchLayer) : null
        if (win.televisionMode) shellLayerFocus.discard(worldSearchLayer)
        win.closeWorldSearch(false)
        if (worldSearchLayer.searchMode === "Tankoban") {
            if (data && data.locg) win.openComicSeries(data, undefined, opener)
            else if (data && data.gcd) win.openGcdSeries(data, opener)
            else if (data && data.western) win.openWestern(data, opener)
            else win.openSeries(data.title, data.malId, undefined, undefined, undefined, opener)
        } else if (worldSearchLayer.searchMode === "Theatre") win.openTheatreSeries(data, undefined, opener)
    }

    function openWallpaperSearch(world, invoker) {
        if (!wallpaperLayer.active) shellLayerFocus.remember(wallpaperLayer, invoker)
        wallpaperLayer.targetWorld = world || currentSurface || "Home"
        wallpaperLayer.active = true
    }
    function closeWallpaperSearch() {
        wallpaperLayer.active = false
        shellLayerFocus.restore(wallpaperLayer)
    }

    // ---- Continue: the center control resumes; the rest of the thumbnail
    //      opens the series/detail page, consistently across media. ----
    function resumeContinue(entry) {
        if (!entry) return
        if (entry.kind === "music") { win.openVinylResume(entry, true); return }
        win.cancelPendingVinylContinueOpen()
        var r = entry.resume || ({})
        // Continue never guesses a replacement chapter or drops saved progress.
        // A vanished download leads to the series/download surface, not an empty reader.
        var isLocalArchive = /^(vault:|vault-file:)/.test(String(entry.id || ""))
        if (entry.kind === "tankoban" || (entry.kind === "manga" && !isLocalArchive)) {
            var savedId = String(r.chapterId || "").trim()
            if (!savedId.length) { win.detailContinue(entry); return }
            if (entry.kind === "manga" && typeof Downloads !== "undefined" && Downloads.statusOf) {
                var chapterState = Downloads.statusOf(savedId) || ({})
                if (String(chapterState.state || "") !== "done") {
                    var liveAllowed = r.cinematic === true || typeof Manga !== "undefined" && Manga.liveReadingEnabled === true
                    var liveSources = typeof Extensions !== "undefined" && Extensions.installed
                        ? (Extensions.installed() || []) : []
                    liveAllowed = liveAllowed && liveSources.some(function(source) {
                        return String(source.id || "") === "colosseum.well.tankoyomi" && source.enabled === true
                    })
                    if (!liveAllowed) { win.detailContinue(entry); return }
                }
            }
            if (entry.kind === "tankoban" && typeof TankobanVolumes !== "undefined" && TankobanVolumes.statusOf) {
                var volumeState = TankobanVolumes.statusOf(savedId) || ({})
                if (String(volumeState.state || "") !== "ready") { win.detailContinue(entry); return }
            }
        }
        if (entry.kind === "comic" && !isLocalArchive && typeof Comics !== "undefined"
                && Comics.statusOf(r.chapterId)?.state !== "done") {
            // The reader did not always keep the page; an issue's own ID says the number is the page's.
            const issuePage = r.seriesPage || (/^locg:/.test(r.chapterId) && /^gc:\d+$/.test(entry.id)
                ? "locg:" + entry.id.slice(3) : "")
            if (issuePage) win.openComicSeries({ id: issuePage, title: entry.title || "", cover: entry.cover || "",
                                                 continueIssue: r.chapterId, cinematic: r.cinematic === true })
            else win.detailContinue(entry)          // a GetComics issue has to be downloaded
            return
        }
        var presentation = VideoPresentation.forEntry(entry,
            typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null)
        var title = entry.title || entry.caption || presentation.title || ""
        var cover = entry.cover || presentation.cover || ""
        if (entry.kind === "video") {
            win.cancelCatalogueRoute()
            // A pre-teardown hosted-player (VidKing) watch: the hosted surface is gone
            // (House HTTP slice 4), so route to the Theatre detail — the user picks a real
            // source there instead of resuming into a player that no longer exists.
            if (r.hostedPlayerId) {
                win.openTheatreSeries({ "id": (r.imdbId || String(entry.id || "").split(":")[0]),
                                        "type": r.subType === "series" ? "series" : "movie",
                                        "title": title, "cover": cover })
                return
            }
            // downloaded file first: resume the LOCAL copy at position, never a stream fetch.
            // A deleted/moved download (PF-04) reopens the same title/episode's Sources sheet
            // with its saved position instead of erroring; the user picks the replacement
            // source explicitly (nothing is chosen for them, progress is not rewritten).
            if (r.localPath && String(r.localPath).length
                    && win.openMissingDownloadSources(entry, r, presentation, title, cover))
                return
            var position = Number(r.position) || 0
            var playbackContext = { "resumePosition": position }
            if (r.localPath && String(r.localPath).length)
                win.openLocalVideoSession({ "path": r.localPath, "id": entry.id || "",
                                            "title": title, "art": cover,
                                            "kind": r.subType === "series" ? "episode" : "movie",
                                            "playbackContext": playbackContext, "position": position })
            else if (r.infoHash) {
                const movieId = r.subType === "movie" ? entry.id : ""
                win.openMovieSession(r.infoHash, r.fileIdx || 0, title, cover,
                                     r.subType || "", r.subId || movieId || "", [], playbackContext, position)
            }
            else if (presentation.type) win.openTheatreSeries({ id: presentation.detailId || String(entry.id).split(":")[0],
                                                                type: presentation.type, title: title, cover: cover })
        } else if (entry.kind === "tankoban") {
            // a saved VOLUME read: same manga series, Tankoban Mode ON, the saved
            // volume id rides in resume.chapterId (curChapterId of the volume reader).
            win.openComicSession(title, r.cinematic ? r.seriesId : entry.id || "", r.chapterId || "", "tankoban", r.cinematic === true)
        } else if (entry.kind === "manga" || entry.kind === "comic") {
            // Loose Vault comics save the archive as chapterId; they have no series page.
            if (/^(vault:|vault-file:)/.test(String(entry.id || "")))
                win.openVaultComic(r.path || r.chapterId || "", entry.id, title)
            else win.openComicSession(title, r.cinematic ? r.seriesId : entry.id || "", r.chapterId || "", "", r.cinematic === true)
        } else if (entry.kind === "book") {
            const book = BiblioApi.bookForRoute(r.book, entry)
            const streams = typeof BookStreams !== "undefined" ? BookStreams : null
            const path = book.editionId
                ? BiblioApi.downloadedEditionPath(book, typeof Books !== "undefined" ? Books : null,
                    typeof BookTorrents !== "undefined" ? BookTorrents : null)
                    || (streams ? streams.localBook(book.editionId, book.title) : "")
                : r.path
            if (BiblioApi.readableDownloadedPath(path))
                win.openBookSession(path, book)
            else {
                win.openBook(book)
                if (book.editionId && streams) bookLayer.item?.readBook(r.readAlongKey)      // fetches it again
            }
        }
    }
    //  detail (click anywhere else on the card): the series / movie / book page.
    // Bound the lookup for legacy Continue records whose title type is unknown.
    Timer {
        id: continueKindFloor
        interval: 4000
        repeat: false
        property var settle: null
        onTriggered: if (settle) settle()
    }

    function detailContinue(entry) {
        if (!entry) return
        // A Cinematic Reading entry is filed beside its series; the page is the series' own.
        if (entry.resume?.cinematic) entry = Object.assign({}, entry, { id: entry.resume.seriesId })
        // Loose files have no catalogue detail owner. Keep their exact local reader
        // route, just as raw local video falls back to resume below. Do not infer
        // local ownership from a downloaded path on a catalogue-associated title.
        if (/^(vault:|vault-file:)/.test(String(entry.id || ""))
                && (entry.kind === "comic" || entry.kind === "manga"
                    || (entry.kind === "book" && entry.resume && entry.resume.path))) {
            win.resumeContinue(entry)
            return
        }
        if (entry.kind === "music") { win.openVinylResume(entry, false); return }
        win.cancelPendingVinylContinueOpen()
        var presentation = VideoPresentation.forEntry(entry,
            typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null)
        var title = entry.title || entry.caption || presentation.title || ""
        var cover = entry.cover || presentation.cover || ""
        if (entry.kind === "video") {
            win.cancelCatalogueRoute()
            if (presentation.detailId) {
                win.openTheatreSeries({ id: presentation.detailId, type: presentation.type, title: title, cover: cover })
                return
            }
            var id = (entry.id || "").split(":")[0]                      // base tt id (strip episode suffix)
            if (id.indexOf("tt") !== 0) {
                // Non-Cinemeta id: anime comes from Jikan (id "mal:<malId>") and resolves through
                // the Kitsu addon. Its episode id is PREFIX:NUM(:season:episode); the series id is
                // PREFIX:NUM. Open the SAME series view shows/movies use (TheatreSeries), not the
                // universe landing page.
                var p = String(entry.id || "").split(":")
                if (p.length >= 2 && /^(mal|kitsu|anilist|anidb)$/.test(p[0])) {
                    win.openTheatreSeries({ id: p[0] + ":" + p[1],
                                            type: entry.type === "movie" ? "movie" : "series",
                                            title: title, cover: cover })
                    return
                }
                win.resumeContinue(entry); return   // raw torrent, no detail page
            }
            if (presentation.type) {
                win.openTheatreSeries({ id: id, type: presentation.type, title: title, cover: cover })
                return
            }
            // Resolve movie vs series live from Cinemeta, then open the Theatre detail —
            // no stored type needed, so existing entries work too.
            // Cinemeta answers a wrong-type meta ask with a 307 into the unpinned live host —
            // a leg the pinned transport cannot follow (it stalls, and QML XHR ignores
            // .timeout) — so a lone series-probe hung forever on every movie tile
            // (diagnosed 2026-08-08). Race both typed asks instead: the matching type's
            // direct 200 settles the choice. If neither answers, leave the card in place.
            var generation = _catalogueRouteGeneration
            var origin = win.catalogueRouteSnapshot()
            var settle = function(type) {
                if (generation !== _catalogueRouteGeneration) return
                if (origin !== win.catalogueRouteSnapshot()) {
                    win.cancelCatalogueRoute()
                    return
                }
                if (type) win.openTheatreSeries({ id: id, type: type, title: title, cover: cover })
                else {
                    win.cancelCatalogueRoute()
                    localLaunchToast.flash(qsTr("Could not identify this title. Try again."), false)
                }
            }
            _catalogueRouteCancel = function() {
                continueKindFloor.stop()
                continueKindFloor.settle = null
            }
            continueKindFloor.settle = function() { settle("") }
            continueKindFloor.restart()
            TheatreApi.loadMeta("movie", id, function(meta) { if (meta) settle("movie") })
            if (generation === _catalogueRouteGeneration)
                TheatreApi.loadMeta("series", id, function(meta) { if (meta) settle("series") })
        } else if (entry.kind === "tankoban") {
            // detail = the manga series page; Tankoban Mode restores itself from the
            // service's per-series flag once the id resolves.
            win.openSeries(title, canonicalMalId(entry.id))
        } else if (entry.kind === "manga" || entry.kind === "comic") {
            if (win.reopenPinnedUniverseComic(entry.id, title, entry.cover || "")) return
            if (entry.resume?.seriesPage) { win.openComicSeries({ id: entry.resume.seriesPage, title: title, cover: cover }); return }
            if (String(entry.id || "").indexOf("gc:") === 0)
                win.openWestern({ title: title, tag: String(entry.id).slice(3) })
            else if (String(entry.id || "").indexOf("gcd:") === 0)
                win.openGcdSeries({ gcdId: Number(String(entry.id).slice(4)), title: title,
                                    cover: entry.cover || "" })
            else if (entry.kind === "comic")
                // retired-source or unknown comic id — honest no-op (preset-pages source cut 2026-07-12);
                // comics open only via the gc: lane, so a stale id never opens the manga page
                console.log("[route] ignoring unknown comic id:", entry.id)
            else win.openSeries(title, canonicalMalId(entry.id))                                   // manga → the chapter-list series page
        } else if (entry.kind === "book") {
            win.openBook(BiblioApi.bookForRoute(entry.resume && entry.resume.book, entry))
        }
    }

    // A Collection tile always opens the DETAIL surface (saved is a bookmark, not a
    // promise it's downloaded/started). Routes by world + saved snapshot; the gc:/gcd:/
    // locg: prefixes pick the comics lane; manga keeps its canonical MAL identity.
    function openCollectionEntry(e) {
        if (!e || !e.world) return
        var id = String(e.id || "")
        if (e.world === "theatre") {
            win.openTheatreSeries({ "id": id, "type": e.type || "series", "title": e.title || "",
                                    "cover": e.cover || "", "art": (e.payload && e.payload.art) || "" })
        } else if (e.world === "biblio") {
            win.openBook(BiblioApi.bookForRoute(e.payload && e.payload.book, e))
        } else if (e.world === "tankoban") {
            if (win.reopenPinnedUniverseComic(id, e.title || "", e.cover || "")) return
            if (e.type === "manga") { win.openSeries(e.title || id, canonicalMalId(id)); return }
            if (id.indexOf("locg:") === 0) {
                win.openComicSeries({ "id": id, "title": e.title || "", "cover": e.cover || "",
                                      "locgMeta": (e.payload && e.payload.locgMeta) || null })
            } else if (id.indexOf("gcd:") === 0) {
                win.openGcdSeries({ "gcdId": parseInt(id.substring(4)), "title": e.title || "", "cover": e.cover || "" })
            } else if (id.startsWith("gc:") && !id.startsWith("gc:posts:") && id.length > 3) {
                win.cancelCatalogueRoute()
                win._openWesternReady({ title: e.title || "", tag: id.slice(3), exactSavedTag: true,
                    tagId: (e.payload && e.payload.tagId) || 0, cover: e.cover || "" }, true)
            } else {
                win.openWestern({ "title": e.title || "", "tag": (e.payload && e.payload.tag) || "",
                                  "tagId": (e.payload && e.payload.tagId) || 0, "cover": e.cover || "" })
            }
        }
    }

    // ===== OS-shell session engine (Approach 2: only the active surface is instantiated) =====
    // The UI opens content by registering a SESSION; Sessions.activeChanged then drives the
    // capture -> teardown -> build -> restore switch. contentKind picks the surface.

    // UI entry points (replace direct open* calls from cards / world pages):
    function openMovieSession(infoHash, fileIdx, title, backdrop, subType, subId, streamCandidates, playbackContext, position) {
        win.cancelCatalogueRoute()
        win.smartPickPlayerPending = false
        setGuiStallContext("open", "Player")
        // Library membership (spec §4.4): the moment playback starts, it joins the shelf.
        // The show root is EpisodeBrowser.seriesRootId (tt123:1:2 → tt123 ; kitsu:9:3:4 → kitsu:9);
        // a movie's subId IS its id. Downloads keep auto-adding; one shelf, no saved-vs-watched split.
        var joinId = (subType === "series" && subId) ? EpisodeBrowser.seriesRootId(subId) : subId
        if (joinId && typeof Collection !== "undefined" && !Collection.has("theatre", String(joinId)))
            Collection.add("theatre", { "id": String(joinId),
                "type": (subType === "series") ? "series" : "movie",
                "title": title || "", "cover": backdrop || "", "payload": ({}) })
        // An explicit Nuvio source pick must load its own transport and headers
        // even when a parked player is ready to resume this same title.
        var warm = win.warmPlayerSessionId ? Sessions.get(win.warmPlayerSessionId) : null
        var restartActive = false
        if (warm && warm.target && subId && warm.target.subId === subId
                && (DirectSourcePolicy.isNuvioSelection(streamCandidates, infoHash)
                    || DirectSourcePolicy.isNuvioSelection(warm.target.streamCandidates, warm.target.infoHash))) {
            restartActive = Sessions.activeId === warm.id
            win.warmPlayerSessionId = ""
        }
        var id = Sessions.openOrSwitch({
            "appType": "theatre", "contentKind": "movie", "title": title || "Movie",
            "target": { "showKey": EpisodeBrowser.seriesRootId(subId || ""),
                        "infoHash": infoHash, "fileIdx": fileIdx || 0, "title": title || "",
                        "backdrop": backdrop || "", "subType": subType || "", "subId": subId || "",
                        "streamCandidates": streamCandidates || [], "playbackContext": playbackContext || ({}),
                        // A Continue source pick (PF-04) keeps its saved position; an explicit
                        // caller position still wins.
                        "position": position || Number((playbackContext || ({})).resumePosition) || 0 }
        })
        if (restartActive && id === warm.id && playerLayer.item)
            win.activateMovieSession(Sessions.get(id))
    }
    // A downloaded video's session: dedup key = target.id (the stream id, e.g. "tt123:1:2"),
    // so re-opening the same episode reuses its tile. `position` rides along for first-open
    // resume; a fresher captured position (minimize) wins via restoreState.
    function resolvedDownloadPath(path) {
        var location = typeof LocalDownloads !== "undefined" && LocalDownloads ? LocalDownloads.location : null
        return location ? location.resolveLocalPath(String(path || "")) : path
    }
    function openLocalVideoSession(v, forLanista) {
        win.cancelCatalogueRoute()
        setGuiStallContext("open", "Player")
        const target = { "showKey": EpisodeBrowser.seriesRootId(v.id || ""),
                         "localPath": forLanista === true ? v.path : win.resolvedDownloadPath(v.path),
                         "id": v.id || "", "title": v.title || "",
                         "playbackContext": v.playbackContext || ({}),
                         "art": v.art || "", "kind": v.kind || "", "position": v.position || 0 }
        if (forLanista === true) {
            target.lanistaPlayback = true
            target.showKey = "lanista-playback:" + (++win.lanistaPlaybackOpenSerial)
        }
        return Sessions.openOrSwitch({
            "appType": "theatre", "contentKind": "movie", "title": v.title || "Video",
            "target": target
        })
    }

    function lanistaUniverseRoster(tribute) {
        return tribute ? UniverseCanon.tributes(win.installedUniverses) : UniverseCanon.worldRoster(win.installedUniverses)
    }
    function lanistaUniverseBackAction() { return ShellBackPolicy.actionFor(win.shellEscapeState()) }

    // Only the commands advertised by these modules are callable. Never resolve user input on a QObject.
    function lanistaApp(request) {
        const modules = [
            [LanistaAccount.commands, LanistaAccount.run],
            [LanistaPersonal.commands, LanistaPersonal.run],
            [LanistaProgress.commands, LanistaProgress.run],
            [LanistaAudiobooks.commands, LanistaAudiobooks.run],
            [LanistaBiblio.commands, LanistaBiblio.run],
            [LanistaDownloads.commands, LanistaDownloads.run],
            [LanistaSettings.commands, LanistaSettings.run],
            [LanistaShell.commands, LanistaShell.run],
            [LanistaTankoban.commands, LanistaTankoban.run],
            [LanistaTheatre.commands, LanistaTheatre.run],
            [LanistaUniverses.commands, LanistaUniverses.run],
            [LanistaVault.commands, LanistaVault.run],
            [LanistaVideo.commands, LanistaVideo.run],
            [LanistaVinyl.commands, LanistaVinyl.run]
        ]
        const descriptions = []
        for (const [describe, run] of modules) {
            const entries = describe()
            if (request.command === "app.commands") {
                descriptions.push(...entries)
                continue
            }
            const spec = entries.find(entry => entry.name === request.action)
            if (!spec)
                continue
            if (boot.visible || !AccountController || AccountController.busy)
                return { error: "APP_NOT_READY", message: "Wait for Colosseum to finish starting." }
            if (AccountController.onboardingRequired)
                AccountController.continueWithoutAccount()
            if (AccountController.mode !== "localOnly")
                return { error: "PROFILE_REQUIRED", message: "Use an isolated local profile." }
            // Qt exposes nested QVariantLists as sequence wrappers. Restore JSON
            // arrays before validating strict command contracts.
            const args = spec.strict ? JSON.parse(JSON.stringify(request.args || {})) : request.args
            if (spec.strict && Object.keys(args).some(key => !Object.prototype.hasOwnProperty.call(spec.arguments, key)))
                return { error: "INVALID_ARGUMENT", message: "Unexpected argument. See app.commands." }
            const result = run(win, request.action, args)
            return result.error ? result : { result: result }
        }
        if (request.command === "app.commands")
            return { commands: descriptions }
        return { error: "UNKNOWN_CMD", message: "See app.commands for supported actions." }
    }

    function lanistaPlayback(request) {
        const fail = (code, message) => ({ error: code, message: message })
        if (!request || request.isolated !== true)
            return fail("PLAYBACK_PROFILE_REQUIRED", "Playback requires an isolated test profile.")
        if (request.command === "app.commands" || request.command === "app.call")
            return lanistaApp(request)
        if (win.usePlayer2)
            return fail("PLAYER1_REQUIRED", "Lanista playback requires Theatre Player 1.")
        if (boot.visible || typeof AccountController === "undefined" || !AccountController || AccountController.busy)
            return fail("APP_NOT_READY", "Colosseum is still starting.")

        const command = request.command
        if (command !== "state" && typeof WatchPartySync !== "undefined" && WatchPartySync.active)
            return fail("WATCH_PARTY_ACTIVE", "Leave Watch Party before driving local playback.")
        if (command === "open" && AccountController.onboardingRequired)
            AccountController.continueWithoutAccount()
        if (AccountController.mode !== "localOnly")
            return fail("APP_NOT_READY", "The isolated local profile is not ready.")

        const active = Sessions.get(Sessions.activeId) || ({})
        const target = active.target || ({})
        const selected = win.playerOpen && active.id && active.id === win.lanistaPlaybackStoreId
                       && active.contentKind === "movie" && target.lanistaPlayback === true
        const player = playerLayer.status === Loader.Ready ? playerLayer.item : null
        const matches = selected && player && win.warmPlayerSessionId === active.id
                     && player.mediaId === target.id && player.mediaLocalPath === target.localPath
        const pending = selected && win.pendingPlayerOpen && win.pendingPlayerOpen.kind === "session"
                     && win.pendingPlayerOpen.sessionId === active.id
        const sessionId = matches || pending ? "playback-" + active.id : ""
        const ready = matches && player.playerReady && !player.starting && !player.resumeChoiceOpen

        if (command === "open") {
            if (win.playerOpen && !sessionId)
                return fail("PLAYBACK_IN_USE", "The active player was opened outside Lanista.")
            if (sessionId)
                win.closeSession(active.id)
            const opened = win.openLocalVideoSession({ path: request.path, id: request.mediaId,
                                                       title: request.title, kind: "video" }, true)
            if (!opened)
                return fail("OPEN_NOT_ACCEPTED", "The Theatre session could not be opened.")
            win.lanistaPlaybackStoreId = opened
            return { accepted: true, sessionId: "playback-" + opened }
        }

        if ((command !== "state" || request.sessionId) && (!sessionId || request.sessionId !== sessionId))
            return fail("SESSION_MISMATCH", "The requested playback session is no longer active.")
        if (command === "state") {
            let status = "idle"
            if (sessionId) {
                if (playerLayer.status === Loader.Error || (matches && player.errored)) status = "error"
                else if (matches && player.playbackEnded && !player.starting) status = "ended"
                else if (!ready) status = "loading"
                else status = player.playbackPaused ? "paused" : "playing"
            }
            return { sessionId: sessionId, status: status,
                     positionSeconds: ready ? player.playbackPosition : null,
                     durationSeconds: ready ? player.playbackDuration : null }
        }
        if (!ready)
            return fail("PLAYER_NOT_READY", "The requested video is not ready for playback controls.")
        if (command === "seek") {
            if (!Number.isFinite(request.seconds) || request.seconds < 0 || request.seconds >= player.playbackDuration)
                return fail("BAD_ARGUMENT", "Seek seconds must be inside the video duration.")
            player.requestUserSeekTo(request.seconds)
        } else if (command === "pause" || command === "resume") {
            if (player.playbackPaused !== (command === "pause"))
                player.togglePlayPause()
        } else {
            return fail("UNKNOWN_COMMAND", "Unknown Lanista playback command.")
        }
        return { accepted: true }
    }

    // entryKind "tankoban" marks a VOLUME read (the same manga series, Tankoban Mode
    // ON); anything else is a chapter read. It rides the target so restore/resume
    // rebuilds the right surface.
    // An issue being streamed also names the page that can stream it again.
    function openComicSession(title, seriesId, chapterId, entryKind, cinematic, seriesPage, cover) {
        const target = { "title": title || "", "seriesId": seriesId || "", "chapterId": chapterId || "",
                         "entryKind": entryKind === "tankoban" ? "tankoban" : "" }
        // Cinematic keeps one title a series: it rolls on into the next chapter by itself.
        if (cinematic === true) Object.assign(target, { cinematic: true, showKey: "cinematic:" + (seriesId || title) })
        if (seriesPage) Object.assign(target, { seriesPage: seriesPage, cover: cover || "" })
        Sessions.openOrSwitch({
            "appType": "tankoban", "contentKind": "comic",
            "title": (cinematic === true ? qsTr("Cinematic Reading") + " · " : "") + (title || "Comic"),
            "target": target
        })
    }
    function openBookSession(path, book) {
        if (!path) return
        win.dockPickAudiobookReturn = null
        path = win.resolvedDownloadPath(path)
        setGuiStallContext("open", "Reader")
        const b = book || {}
        const key = b.resume?.readAlongKey || ""
        const title = b.title || "Book"
        return Sessions.openOrSwitch({
            appType: "biblio", contentKind: key ? "readAlong" : "book",
            title: key ? qsTr("Read Along") + " · " + title : title,
            target: { path: path, book: b, recordingKey: key, id: key ? JSON.stringify([path,key]) : path }
        })
    }

    property int ebookDownloadRevision: 0

    function isReaderWindow(rec) {
        return rec?.contentKind === "book" || rec?.contentKind === "readAlong"
    }

    property string parkedAudioOwner: ""
    function openListenWindow(route, book, jump, direct) {
        const key = route.recordingKey
        const id = Sessions.openOrSwitch({
            appType: "biblio", contentKind: "audiobook",
            title: qsTr("Audiobook") + " · " + (book.title || route.title || key),
            target: { id: key, recordingKey: key, route: route, book: book, direct: direct }
        })
        if (!id || Sessions.activeId !== id || !audiobookFlow.showingPlayer) return false
        audiobookFlow.currentPage.listeningJump = jump || null
        return true
    }

    function closeListenWindow() {
        const id = Sessions.activeId
        if (Sessions.get(id).contentKind !== "audiobook") return
        const vault = audiobookFlow.currentPage?.backToVault
        win.closeSession(id)
        if (vault) win.returnToVault("audiobook")
    }

    function openReadAlong(ebook, recordingKey, fromBook) {
        if (!ebook || !ebook.path || !recordingKey) return
        const path = win.resolvedDownloadPath(ebook.path)
        if (!path) return
        const current = fromBook ? null : audiobookFlow.currentPage
        const meta = Object.assign({}, ebook, { audiobookWorkId: current && current.route
                ? current.route.workId || ebook.audiobookWorkId : ebook.audiobookWorkId })
        meta.resume = Object.assign({}, meta.resume, {readAlongKey: recordingKey, readOnly: false})
        return openBookSession(path, meta)
    }

    function openAudiobookBridge(bridge, recordingKey, jump, cataloguePin) {
        if (!bridge || (!bridge.workId && !recordingKey)) return
        if (worldStack.current !== "Biblio") openWorld("Biblio")
        if (recordingKey) {
            if (!audiobookFlow.openListen(recordingKey, {
                    workId: bridge.workId, recordingId: bridge.recordingId, pairKey: bridge.pairKey
                }, jump)) return
        } else audiobookFlow.openWork(bridge.workId, bridge.recordingId, null, cataloguePin)
    }

    // ── Vault launch pillar (execution plan Slice 8): hand the app a local file ──
    // The picker / an OS drag-drop / Ctrl+O all funnel here. LocalLaunch (C++) routes the
    // FIRST file and decides if it can open at all; QML paints the door — the right reader/
    // player as a normal taskbar session, or a categorized "can't open" with NO tile.
    function dispatchLocalRoute(r) {
        if (!r) return
        if (r.prompt && typeof LocalLaunch !== "undefined") {
            win.pendingIdentityRoute = r
            identityCeremonyDialog.ceremony = r
            identityCeremonyDialog.open()
            return
        }
        localLaunchState.lastRouteKind = r.family || "unknown"
        localLaunchState.lastRejectCategory = r.accepted ? "" : (r.reject || "unsupported")
        if (!r.accepted) { win.showLocalRejection(r); return }
        if (r.family === "audio" && !Qt.openUrlExternally(r.openUrl)) {
            localLaunchToast.flash(qsTr("No app could open this audio file."), false)
            return
        }
        localLaunchState.openCount = localLaunchState.openCount + 1
        if (r.family === "comic")      win.openVaultComic(r.path, r.vaultId, r.title)
        else if (r.family === "book")  win.openBookSession(r.path, { "id": r.vaultId, "title": r.title, "format": r.format || "" })
        else if (r.family === "video") {
            if (win.televisionMode && vaultLayer.open && !win.playerOpen
                    && FocusContainment.isWithin(win.activeFocusItem, vaultLayer.item))
                shellLayerFocus.remember(playerLayer, win.activeFocusItem)
            win.openLocalVideoSession(win.videoTargetFor(r.path, r.vaultId, r.title))
            if (win.televisionMode && !win.playerOpen) shellLayerFocus.discard(playerLayer)
        }
    }
    readonly property bool localMediaAvailable: typeof LocalLaunch !== "undefined" && LocalLaunch !== null
    // A player or reader would hide the destination whose readiness dismisses the splash.
    // Hold the original intent until both reveal and startup account/route selection settle.
    readonly property bool startupMediaReady: boot?.visible === false
        && startupRoutesResolved && accountHost?.visible === false
    property var pendingStartupMedia: []
    onStartupMediaReadyChanged: {
        if (startupMediaReady && pendingStartupMedia.length)
            Qt.callLater(win.flushStartupMedia)
    }
    function openMediaAfterStartup(open) {
        if (!startupMediaReady || pendingStartupMedia.length)
            pendingStartupMedia.push(open)
        else
            open()
    }
    function flushStartupMedia() {
        if (!startupMediaReady)
            return
        const requests = pendingStartupMedia
        pendingStartupMedia = []
        for (const open of requests)
            win.openMediaAfterStartup(open)
    }
    property var dockPickAudiobookReturn: null

    // A pick returns through the route it opened. Keep the picker snapshot on that
    // detail loader, or on its exact audiobook reader session.
    function snapshotDockPickDetail(layer) {
        if (!layer.active) return null
        const values = {}
        for (const field of layer.dockPickFields)
            values[field] = layer[field]
        return { values: values, pickerReturn: layer.dockPickReturn,
                 bookReturn: layer === bookLayer ? win.bookReturnSnapshot : null }
    }
    function prepareDockPickDetail(layer, intent) {
        const result = intent ? { intent: intent, previous: win.snapshotDockPickDetail(layer) } : null
        layer.dockPickReturn = null
        return result
    }
    function attachDockPickDetail(layer, pick, restoring) {
        if (layer.active && layer.status !== Loader.Error
                && (!pick || restoring || ShellBackPolicy.actionFor(win.shellEscapeState()) === layer.dockPickAction))
            layer.dockPickReturn = pick
    }
    function takeDockPickDetail(layer, returnToPicker) {
        const pick = returnToPicker !== false && layer.active && layer.status !== Loader.Error
                   ? layer.dockPickReturn : null
        layer.dockPickReturn = null
        return pick
    }
    function restoreDockPickDetail(layer, snapshot) {
        for (const field of layer.dockPickFields)
            layer[field] = snapshot.values[field]
        if (layer === bookLayer) {
            win.bookReturnSnapshot = snapshot.bookReturn
        } else if (layer === seriesLayer) {
            layer.resumeChapterId = ""
            layer.resumeVolumeId = ""
        }
        layer.active = true
        win.attachDockPickDetail(layer, snapshot.pickerReturn, true)
    }
    function canReturnToDockPick(intent) {
        return !!intent && taskbar.visible && intent.world === worldStack.current
            && intent.profile === win.namedCollectionsProfileGeneration
            && intent.showExplicit === contentPreferences.showExplicit
    }
    function finishDockPickDetail(layer, pick) {
        if (!pick || !win.canReturnToDockPick(pick.intent))
            return false
        if (pick.previous)
            win.restoreDockPickDetail(layer, pick.previous)
        return taskbar.restorePicker(pick.intent.state)
    }
    function clearDockPickReturns() {
        for (const layer of [seriesLayer, comicSeriesLayer, theatreSeriesLayer, bookLayer, universeLayer])
            if (layer) layer.dockPickReturn = null
        win.dockPickAudiobookReturn = null
    }
    function openDockPick(medium, entry, returnState) {
        if (!entry || !entry.title || !returnState) return
        if (vaultLayer.showingFolderScan) win.closeVaultPage()
        const raw = entry.raw || entry
        const intent = { state: returnState, world: worldStack.current,
                         profile: win.namedCollectionsProfileGeneration, showExplicit: contentPreferences.showExplicit }
        switch (medium) {
        case "manga":
        case "manhwa": win.openSeries(entry.title, entry.id, null, "", intent); break
        case "comics": win.openComicSeries({
            id: raw.locgId || raw.locg_id || entry.id || "",
            title: entry.title, cover: entry.cover, locgMeta: raw
        }, intent); break
        case "books": win.openBook(raw, intent); break
        case "audiobooks": win.routeDownloadedAudiobook(raw, intent); break
        case "anime":
        case "tv":
        case "movies": win.openTheatreSeries(raw, intent); break
        case "songs": win.playDockSong(raw); break
        case "universes": win.openRosterUniverse(raw, intent); break
        case "tributes": win.openTribute(raw, intent); break
        }
    }
    function openDroppedMedia(urls) {
        if (!win.localMediaAvailable || !urls || !urls.length) return false
        var files = []
        var anyFolder = false
        for (var i = 0; i < urls.length; i++) {
            var url = String(urls[i])
            if (LocalLaunch.isDir(url)) anyFolder = true
            else files.push(url)
        }
        if (files.length === 0 && anyFolder) win.showFolderDropExplain()
        else win.openLocalMedia(files)
        return true
    }
    function openLocalMedia(paths) {
        if (!paths || !paths.length) return
        if (!win.localMediaAvailable) return
        win.openMediaAfterStartup(function() {
            if (win.localMediaAvailable)
                LocalLaunch.openAsync(paths)
        })
    }
    function openNextToOpen(index) {
        if (typeof LocalLaunch === "undefined") return
        LocalLaunch.openNextToOpenAsync(index)
    }
    function removeNextToOpen(index) {
        if (typeof LocalLaunch !== "undefined") LocalLaunch.removeNextToOpen(index)
    }
    function decidePendingIdentity(choice) {
        var pending = win.pendingIdentityRoute
        if (pending && pending.vinylImport) {
            win.pendingIdentityRoute = null
            identityCeremonyDialog.close()
            if (win.vinylWorld) win.vinylWorld.session.decideImportIdentity(pending.relationship || "", choice)
            return
        }
        if (!pending || typeof LocalLaunch === "undefined") return
        if (!LocalLaunch.decideIdentityCeremony(pending.relationship || "", choice)) return
        win.pendingIdentityRoute = null
        identityCeremonyDialog.close()
        LocalLaunch.routeInfoAsync(pending.path || "")
    }
    // Build the player target for a local video, resuming at the saved spot. A finished movie
    // (>=90%) is dropped from Progress, so its lookup is empty → position 0 → restart from the
    // top; an unfinished one carries its resume position (Slice 9 reopen semantics).
    function videoTargetFor(path, vaultId, title) {
        var pos = 0
        if (typeof Progress !== "undefined") {
            var pg = Progress.get("video", vaultId || "")
            if (pg && pg.resume && pg.resume.position !== undefined)
                pos = Number(pg.resume.position) || 0
        }
        return { "path": path, "id": vaultId, "title": title, "kind": "video", "position": pos }
    }
    // One-click reopen from the recent list. A dead file offers nothing. If the file is already
    // open, focus its tile (no duplicate, no re-count); otherwise route it fresh — comics/books
    // resume via their reader, video resumes-or-restarts via videoTargetFor above.
    function reopenRecent(entry) {
        if (!entry || !entry.available) return
        var existing = win.findVaultSession(entry.vaultId)
        if (existing.length) { Sessions.switchTo(existing); return }
        win.openLocalMedia([entry.path])
    }
    function findVaultSession(vaultId) {
        if (!vaultId) return ""
        var list = Sessions.list()
        for (var i = 0; i < list.length; i++) {
            var t = list[i].target || ({})
            if (String(t.id || "") === vaultId) return list[i].id
        }
        return ""
    }
    // A loose local comic has no series page — open it in the standalone Vault reader host
    // (vaultComicLayer) as a taskbar comic session keyed to its content id.
    function openVaultComic(path, vaultId, title) {
        if (!path) return
        Sessions.openOrSwitch({
            "appType": "tankoban", "contentKind": "comic", "title": title || "Comic",
            "target": { "vaultPath": path, "id": vaultId || ("vault-file:" + path), "title": title || "" }
        })
    }
    function showLocalRejection(r) {
        var msg = "Can't open this file."
        var c = r ? r.reject : ""
        if (r && r.family === "comic" && r.detail) msg = r.detail
        else if (c === "corrupt") msg = "This comic looks damaged — there's nothing to read."
        else if (c === "no-decoder") msg = "This video can't be played."
        else if (c === "not-found") msg = "That file no longer exists."
        else msg = "That file type isn't supported."
        localLaunchToast.flash(msg, false)
    }
    function showFolderDropExplain() {
        // The folder → Vault shelf gesture is Slice 10; until then, explain + offer the picker.
        localLaunchToast.flash("Folders open in the Vault (coming soon). For now, pick media files:", true)
    }

    // ---- window-verbs for the reader/player chrome (Windows-taskbar vocabulary, 2026-07-04) ----
    // minimize = capture the exact spot, drop the surface, KEEP the session in the taskbar,
    // land on the world behind. close = the session is gone. Back keeps its old meaning.
    function closeSession(id) {
        if (!id) return
        var rec = Sessions.get(id)
        // Browser close must await the exact page's unload veto/terminal result.
        // The changed/active signals tear down its presentation after acceptance.
        if (rec && rec.contentKind === "browser") {
            feriaSessionDeck.closeTab(id)
            return
        }
        // the store removes the record BEFORE the switch glue can look it up, so the live
        // surface must come down here when closing the active one (else it lingers on screen).
        if (id === Sessions.activeId || (rec && rec.contentKind === "music")) win.teardownSession(rec)
        // a real close ends the stream for good — minimize keeps the movie warm, close does not.
        if (rec && rec.contentKind === "movie" && win.warmPlayerSessionId === id) {
            if (playerLayer.item) playerLayer.item.stop()
            win.warmPlayerSessionId = ""
        }
        if (win.parkedAudioOwner === id) {
            win.parkedAudioOwner = ""
            if (audioSession.activePairKey === rec.target.recordingKey) audioSession.stop()
        }
        Sessions.close(id)
    }
    // Park the open title: photograph its page, take it down, fold the photo into the dock.
    function parkSession() { if (!win.foldIntoDock()) Sessions.switchTo("") }
    function foldIntoDock() {
        const id = Sessions.activeId
        if (!dockFlight.available) return false
        // A native video window sits outside this scene, so a photo would miss the picture.
        const native = win.playerOpen && win.nativePlayerControlsActive
        const frame = native && playerLayer.item?.dockFrame ? playerLayer.item.dockFrame() : ""
        if (native && !frame) return false
        return dockFlight.park(id, () => { if (Sessions.activeId === id) Sessions.switchTo("") }, frame)
    }
    function minimizePlayer() {
        if (win.smartPickPlayerPending) { win.closePlayer(); return }
        var rec = Sessions.get(Sessions.activeId)
        if (rec && rec.contentKind === "movie") win.parkSession()
        else win.closePlayer()                       // not session-run (legacy path): just drop it
    }
    function closePlayerSession() {
        if (win.smartPickPlayerPending) { win.closePlayer(); return }
        var rec = Sessions.get(Sessions.activeId)
        if (rec && rec.contentKind === "movie") win.closeSession(rec.id)
        else win.closePlayer()
    }
    function minimizeComicReader() {
        var rec = Sessions.get(Sessions.activeId)
        const cinematic = [comicSeriesLayer, westernLayer, seriesLayer].some(layer =>
            layer.item?.cinematic === true && layer.item.openChapterId.length > 0)
        if (!(rec && rec.contentKind === "comic") || cinematic) {
            // reading began from a browse (no session yet) — register it from the live reader.
            // Check every comic lane (LOCG-catalogue / western / manga) — the reader chrome is shared.
            var x = comicSeriesLayer.active ? comicSeriesLayer.item : null
            var w = westernLayer.active ? westernLayer.item : null
            if (x && x.openChapterId) {
                win.openComicSession(x.seriesTitle, "gc:" + x.gcTag, x.openChapterId, "", cinematic, x.locgId, x.cover)   // LOCG page reads GetComics content
            } else if (w && w.openChapterId) {
                win.openComicSession(w.seriesTitle, w.seriesId, w.openChapterId, "", cinematic)   // seriesId = "gc:<slug>" (live) or "gcd:<id>" (baked catalogue run)
            } else {
                var s = seriesLayer.item
                if (!s || !s.openChapterId) { win.closeSeries(false); return }
                win.openComicSession(s.seriesTitle, s.seriesId, s.openChapterId, s.openEntryKind, cinematic)
            }
        }
        win.parkSession()
    }
    function closeComicReader() {
        var rec = Sessions.get(Sessions.activeId)
        if (rec && rec.contentKind === "comic") win.closeSession(rec.id)
        else if (comicSeriesLayer.active && comicSeriesLayer.item && comicSeriesLayer.item.openChapterId.length) win.closeComicSeries(false)
        else if (westernLayer.active && westernLayer.item && westernLayer.item.openChapterId.length) win.closeWestern()
        else win.closeSeries(false)
    }
    function returnDockComicDetail(layer) {
        if (!layer.active || !layer.dockPickReturn || !layer.item || !layer.item.openChapterId)
            return false
        const snapshot = win.snapshotDockPickDetail(layer)
        win.closeComicReader()
        layer.active = false
        win.restoreDockPickDetail(layer, snapshot)
        return true
    }
    // An inline reader does not own a session: uncover the same title instead
    // of reloading its catalogue (which would destroy its opening delegate).
    function returnFromTvEmbeddedReader(layer) {
        const page = layer.item
        if (!win.televisionMode || !layer.active || !page?.openChapterId || !page.focusTvTitleEntry)
            return false
        if (Sessions.get(Sessions.activeId)?.contentKind === "comic") return false
        const reader = page.lanistaReader
        page.openChapterId = ""
        shellLayerFocus.restore(reader, () => page.focusTvTitleEntry())
        return true
    }
    // Started from a series page, Cinematic Reading goes back to it: the page is right underneath.
    function returnFromCinematic(page) {
        if (page?.cinematic !== true || Sessions.get(Sessions.activeId)?.contentKind === "comic") return false
        page.openChapterId = ""
        return true
    }
    function backFromMangaReader() {
        if (win.returnDockComicDetail(seriesLayer) || win.returnFromTvEmbeddedReader(seriesLayer)) return
        var page = seriesLayer.item
        if (!page || !page.openChapterId) { win.closeComicReader(); return }
        if (win.returnFromCinematic(page)) return
        var title = page.seriesTitle
        var legacy = seriesLayer.legacyWeebCentral
        var profile = {
            malId: seriesLayer.malId,
            seriesId: seriesLayer.seriesIdOverride,
            sourceSearchTitle: seriesLayer.sourceSearchTitle,
            sourceSearchAliases: seriesLayer.sourceSearchAliases,
            sourceRequiredMarkers: seriesLayer.sourceRequiredMarkers
        }
        win.closeComicReader()
        if (legacy) win.openWeebCentralSeries(title)
        else win.openSeries(title, profile.malId, profile)
    }
    // Vault comic (standalone reader host) session verbs — mirror the comic reader verbs,
    // but the live surface is vaultComicLayer, not a series page.
    function minimizeVaultComic() { win.parkSession() }
    function closeVaultComic() {
        var rec = Sessions.get(Sessions.activeId)
        if (rec && rec.contentKind === "comic") win.closeSession(rec.id)
        else vaultComicLayer.active = false
    }
    // Book minimize is BACK (2026-07-18, Hemanth — the swap had dropped the affordance):
    // the fresh reader's chrome carries a minimize icon → minimized() lands here. Every
    // live open path registers a session first (openBookSession), so this is normally just
    // a park; the register-if-missing arm mirrors minimizeComicReader's defensive shape.
    function minimizeBookReader() {
        var rec = Sessions.get(Sessions.activeId)
        if (!win.isReaderWindow(rec)) {
            if (!bookReaderLayer.active || !bookReaderLayer.bookPath.length) { win.closeBookReader(); return }
            win.openBookSession(bookReaderLayer.bookPath, bookReaderLayer.bookMeta)
        }
        if (!win.foldIntoDock()) Sessions.switchTo("")
    }
    function closeBookReaderSession() {
        var rec = Sessions.get(Sessions.activeId)
        const pick = win.dockPickAudiobookReturn
        win.dockPickAudiobookReturn = null
        if (win.isReaderWindow(rec)) win.closeSession(rec.id)
        else win.closeBookReader()
        if (pick && rec && rec.id === pick.sessionId && win.canReturnToDockPick(pick.intent)) {
            taskbar.restorePicker(pick.intent.state)
            if (win.televisionMode) shellLayerFocus.discard(bookReaderLayer)
        } else if (win.televisionMode) shellLayerFocus.restore(bookReaderLayer)
    }

    // dispatcher: build the active surface from a record (+ restore its saved state).
    // Player-specific half of session activation. This only runs with a READY Loader item.
    // First-open callers queue the session id and onLoaded re-enters here on a later event turn.
    function activateMovieSession(rec) {
        if (!rec || !rec.id || !playerLayer.item)
            return
        win.claimAudio("theatre")
        var t = rec.target || ({})
        var st = rec.savedState || ({})
        if (win.warmPlayerSessionId === rec.id) {
            playerLayer.item.resumeFromMinimize()
        } else {
            win.requestTheatreAudio()
            if (t.localPath && String(t.localPath).length) {
                // Lanista already admitted a canonical fixture path. Download moves must not remap it.
                if (t.lanistaPlayback !== true)
                    t.localPath = win.resolvedDownloadPath(t.localPath)
                playerLayer.item.playLocalFile(t)
            } else if (t.streamUrl && String(t.streamUrl).length) {
                var landed = win.downloadedVideoPath(t.id || "")
                if (landed.length) {
                    t.localPath = landed
                    playerLayer.item.playLocalFile(t)
                } else if (t.partPath && String(t.partPath).length) {
                    t.localPath = t.partPath
                    t.arrivingUrl = t.streamUrl
                    playerLayer.item.playLocalFile(t)
                } else {
                    playerLayer.item.playRemoteUrl(t)
                }
            } else {
                playerLayer.item.playTorrent(t.infoHash, t.fileIdx || 0, t.title, t.backdrop,
                                             t.subType, t.subId, t.streamCandidates || [],
                                             t.playbackContext || ({}))
            }
            var resumeSt = (st && Number(st.position) > 0) ? st
                         : { "position": Number(t.position) || 0 }
            if (playerLayer.item.restoreState)
                playerLayer.item.restoreState(resumeSt)
        }
        win.warmPlayerSessionId = rec.id
    }

    function switchTaskbarSession(id) {
        const record = Sessions.get(id)
        Sessions.switchTo(id)
        // The music record can still be selected while its keep-alive world is in the background.
        if (record && record.contentKind === "music") win.openVinylNowPlaying(true)
    }

    function activateSession(rec) {
        if (!rec || !rec.id) return
        if (rec.contentKind === "music") {
            if (!win.vinylEnabled || !win.vinylProfileActive) return
            win.openWorld("Vinyl")
            // The kept-alive Vinyl owner alone restores queue/position; taskbar is presentation.
            return
        }
        if (rec.contentKind === "browser") {
            if (!win.ensureFeriaRuntime()) return
            if (!win.activeBrowserSessionId.length) win.browserReturnToFeria = win.feriaTvPreview && feriaLayer.open
            win.activeBrowserSessionId = rec.id
            feriaLayer.open = true
            win.currentSurface = "Feria"
            win.refreshWallpaper()
            if (feriaLayer.item) feriaLayer.item.activateBrowserRecord(rec)
            return
        }
        win.activeBrowserSessionId = ""
        var t = rec.target || ({})
        var st = rec.savedState || ({})
        currentSurface = wallpaperWorldForSession(rec)
        refreshWallpaper()
        if (rec.contentKind === "movie") {
            win.showPlayer()
            if (!playerLayer.item) {
                win.queuePlayerSessionOpen(rec.id)
                return
            }
            win.activateMovieSession(rec)
        } else if (rec.contentKind === "comic") {
            if (t.vaultPath && String(t.vaultPath).length) {
                // a loose local comic (Vault): no series page — mount the standalone reader
                // host with the injected VaultPageStore (execution plan Slice 8).
                vaultComicLayer.archivePath = t.vaultPath
                vaultComicLayer.vaultId = t.id || ""
                vaultComicLayer.title = t.title || rec.title || "Comic"
                if (vaultComicLayer.active && vaultComicLayer.item) {
                    vaultComicLayer.item.vaultId = t.id || ""
                    vaultComicLayer.item.title = vaultComicLayer.title
                    vaultComicLayer.item.archivePath = t.vaultPath
                } else vaultComicLayer.active = true
                return
            }
            if (t.seriesPage && Comics.statusOf(t.chapterId)?.state !== "done") {
                win.openComicSeries({ id: t.seriesPage, title: t.title, cover: t.cover || "",
                                      continueIssue: t.chapterId, cinematic: t.cinematic === true })
                return
            }
            if (String(t.seriesId || "").indexOf("gc:") === 0) {
                // GetComics content (western shelf OR LOCG-catalogue page) restores via the
                // GetComics shelf — same tag, same reader, resumed at the chapter.
                win.openWesternAt(t.title, String(t.seriesId).slice(3), (st.chapterId || t.chapterId || ""), t.cinematic === true)
                if (westernLayer.item && westernLayer.item.restoreState) westernLayer.item.restoreState(st)
                return
            }
            if (String(t.seriesId || "").indexOf("gcd:") === 0) {
                // catalogue run page (baked mode, spec 2026-07-17) restores via the same
                // western shelf, baked branch — same run, same reader, resumed at the chapter.
                win.openGcdSeries({ gcdId: Number(String(t.seriesId).slice(4)), title: t.title,
                                    resumeChapterId: (st.chapterId || t.chapterId || ""), cinematic: t.cinematic === true })
                if (westernLayer.item && westernLayer.item.restoreState) westernLayer.item.restoreState(st)
                return
            }
            if (seriesLayer.dockPickReturn && (!seriesLayer.item || seriesLayer.item.seriesId !== t.seriesId))
                seriesLayer.dockPickReturn = null
            var savedComicId = (st.chapterId || t.chapterId || "")
            seriesLayer.resumeCinematic = t.cinematic === true
            if (seriesLayer.active && seriesLayer.item && seriesLayer.item.cinematicNext !== undefined) {
                seriesLayer.item.cinematicNext = seriesLayer.resumeCinematic
                seriesLayer.resumeCinematic = false
            }
            if (t.entryKind === "tankoban") {
                // a VOLUME session: restore the series with Tankoban Mode ON, then open the
                // saved volume through the shared reader (never the chapter path).
                seriesLayer.resumeSeriesId = t.seriesId || ""
                seriesLayer.resumeChapterId = ""
                seriesLayer.resumeVolumeId = savedComicId
                restoreSeriesEditionProfile(t.seriesId)
                seriesLayer.title = t.title
                if (seriesLayer.active && seriesLayer.item) {
                    seriesLayer.item.seriesTitle = t.title
                    if (t.seriesId) seriesLayer.item.seriesId = t.seriesId
                    seriesLayer.item.resumeTankobanVolume(savedComicId)
                } else seriesLayer.active = true
                return
            }
            seriesLayer.resumeSeriesId = t.seriesId || ""
            seriesLayer.resumeChapterId = savedComicId
            seriesLayer.resumeVolumeId = ""
            restoreSeriesEditionProfile(t.seriesId)
            seriesLayer.title = t.title
            if (seriesLayer.active && seriesLayer.item) {
                seriesLayer.item.seriesTitle = t.title
                if (t.seriesId) seriesLayer.item.seriesId = t.seriesId
                seriesLayer.item.openEntryKind = "manga"   // a reused item may still be in a volume read
                if (typeof seriesLayer.item.openSavedChapter === "function")
                    seriesLayer.item.openSavedChapter(savedComicId)
                else seriesLayer.item.openChapterId = savedComicId
            } else seriesLayer.active = true
            if (seriesLayer.item && seriesLayer.item.restoreState) seriesLayer.item.restoreState(st)  // Task 4
        } else if (rec.contentKind === "audiobook") {
            win.parkedAudioOwner = ""
            if (!audiobookFlow.showPlayer(t.route, t.book, null, t.direct, !!st.parked))
                win.closeSession(rec.id)
        } else if (win.isReaderWindow(rec)) {
            win.parkedAudioOwner = ""
            if (win.televisionMode && !bookReaderLayer.active) shellLayerFocus.remember(bookReaderLayer)
            bookReaderLayer.bookPath = t.path
            bookReaderLayer.bookMeta = Object.assign({}, t.book, {parked: !!st.parked})
            // Fresh-reader contract (the old item.open(path, book) survived the swap here and
            // THREW when the layer was already live — Continue resume into an open reader died).
            if (bookReaderLayer.reuses(t.path)) {
                bookReaderLayer.item.bookMeta = bookReaderLayer.bookMeta
                bookReaderLayer.item.openBook(t.path, bookReaderLayer.bookMeta.resume?.readAlongKey || "")
            } else bookReaderLayer.active = true
            // book precision: the reader restores its own saved position on reopen (resume seam).
        }
    }
    // capture the live outgoing surface's state (called BEFORE teardown).
    function captureSession(rec) {
        if (!rec || !rec.id) return ({})
        if (rec.contentKind === "audiobook" || rec.contentKind === "readAlong") return { parked: true }
        if (rec.contentKind === "music") return { page: win.vinylWorld ? win.vinylWorld.page : "library" }
        if (rec.contentKind === "movie" && playerLayer.item && playerLayer.item.captureState) return playerLayer.item.captureState()
        if (rec.contentKind === "comic") {
            // one comic surface hosts the reader at a time — capture from whichever is live
            var lay = comicSeriesLayer.active ? comicSeriesLayer
                    : (westernLayer.active ? westernLayer : seriesLayer)
            return (lay.item && lay.item.captureState) ? lay.item.captureState() : ({})
        }
        if (win.isReaderWindow(rec) && bookReaderLayer.item && bookReaderLayer.item.captureState) return bookReaderLayer.item.captureState()
        return ({})
    }
    // tear the outgoing surface down. Player: stop media but KEEP the mpv host (use-after-free guard).
    function teardownSession(rec) {
        if (!rec || !rec.id) return
        if (rec.contentKind === "music") {
            if (win.vinylWorld) win.vinylWorld.session.suspendPlayback("session-parked")
            return
        }
        if (rec.contentKind === "browser") {
            // activeId's property signal already selects the incoming entry.
            // Tear down presentation on the outgoing record, never its sibling.
            var outgoing = feriaSessionDeck.entries[rec.id]
            if (outgoing && outgoing.fullSizeHost) feriaSessionDeck.restoreSession(rec.id)
            if (outgoing && outgoing.browser && outgoing.browser.fullScreenActive)
                outgoing.browser.runJavaScript(
                    "if(document.fullscreenElement) document.exitFullscreen()")
            var incoming = Sessions.get(Sessions.activeId)
            if (!incoming || incoming.contentKind !== "browser")
                feriaLayer.open = false
            return
        }
        if (rec.contentKind === "movie") {
            // If first-open incubation has not dispatched playback yet, cancel that queued open;
            // there is no warm stream to resume. Once playback exists, preserve the old keep-alive.
            var wasPending = win.clearPendingPlayerSession(rec.id)
            if (playerLayer.item && !wasPending) {
                playerLayer.item.suspendForMinimize()
                win.warmPlayerSessionId = rec.id
            } else {
                win.warmPlayerSessionId = ""
            }
            win.playerOpen = false
        } else if (rec.contentKind === "comic") {
            // one comic surface hosts the reader at a time — drop whichever is live
            if (vaultComicLayer.active) vaultComicLayer.active = false
            else if (comicSeriesLayer.active) comicSeriesLayer.active = false
            else if (westernLayer.active) westernLayer.active = false
            else seriesLayer.active = false
        } else if (rec.contentKind === "audiobook" || win.isReaderWindow(rec)) {
            // Disarm alignment callbacks before pausing the shared transport.
            if (rec.contentKind === "readAlong" && bookReaderLayer.item)
                bookReaderLayer.item.stopSync()
            if (rec.target.recordingKey && audioSession.activePairKey === rec.target.recordingKey) {
                if (Sessions.activeId === rec.id) audioSession.stop()
                else {
                    audioSession.suspendForAudioHandoff()
                    win.parkedAudioOwner = rec.id
                }
            }
            if (rec.contentKind === "audiobook") {
                if (audiobookFlow.showingPlayer) audiobookFlow.leavePage(false)
            } else bookReaderLayer.active = false
        }
    }

    // ---- design tokens (the skin: glass is the constant; gold is sparing) ----
    Theme { id: theme }
    // ---- bundled editorial serif (the theme's target display face: theme.display = "Fraunces") ----
    FontLoader { source: "../assets/fonts/Fraunces-Regular.ttf" }
    FontLoader { source: "../assets/fonts/Fraunces-Italic.ttf" }

    // ---- player HUD face: Switzer (Harbor-parity), bundled weights (theme.hud) ----
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Switzer-Regular.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Switzer-Medium.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Switzer-Semibold.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Switzer-Bold.otf" : "" }

    // ---- HUD fallback face: Inter statics (theme.hud flip target). STATICS ON PURPOSE:
    // a variable TTF registers under its typographic name ("Inter Variable"), so asking
    // for "Inter" silently falls back to Tahoma on Windows (probe-proven 2026-07-08).
    // The statics register as plain "Inter" and weight-match across files. ----
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Inter-Regular.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Inter-Medium.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Inter-SemiBold.otf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Inter-Bold.otf" : "" }

    // ---- reading serif: Literata statics for the FRESH reader's chrome (Appearance panel
    // card + serif UI). STATICS for the same reason as Inter above — the variable TTF would
    // register as "Literata Variable" and silently Tahoma-fall. The BOOK text gets Literata
    // separately via @font-face injected into the paper page (paper_glue.js FONT_FACE_CSS). ----
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Literata-Regular.ttf" : "" }
    FontLoader { source: win.auxiliaryFontsReady ? "../assets/fonts/Literata-Italic.ttf" : "" }

    // =====================================================================
    // BACKDROP — the persistent wallpaper everything composites over.
    // =====================================================================
    // The launcher captures this scene once, below the taskbar and modal layers.
    // It also gives the retained pages one size to hold during an Android rotation.
    Item {
        id: dockScene
        objectName: "retainedDockScene"
        width: win.layoutWidth
        height: win.layoutHeight
        // Hidden as a unit while presenting natively; its loaders and scroll stay alive.
    }

    Item {
        id: nativePlayerSlot
        anchors.fill: dockScene
    }

    ArtworkTracker {
        id: artworkTracker
        parent: dockScene
        scene: dockScene
        shell: win
        enabled: win.ambientOn && wall.visible && !accountHost.visible && !boot.visible && !wallpaperLayer.active
        surface: {
            if (collectionsPanel.showing) return collectionsPanel
            if (win.fullWindowPageOpen || win.startupPageLoader) {
                let top = null
                for (const child of dockScene.children) {
                    if (child instanceof Loader && child.visible && child.active && child.enabled
                            && child.height >= dockScene.height * 0.8 && (!top || child.z >= top.z))
                        top = child
                }
                return top || win.startupPageLoader
            }
            return win.startupWorldLoader || page
        }
    }

    ShellWallpaper {
        id: wall
        parent: dockScene
        wallpaperSource: win.wallpaperSource
        // Keep the wallpaper behind the pages that share the dock snapshot.
        z: -1
        anchors.fill: parent
        // Not painted while the player is up. The player layer is opaque (PlayerPage draws a
        // full-bleed black Rectangle at z:-1) and does not fade, so nothing below it is ever
        // seen — yet Qt kept rendering all of it every frame, on a GPU the film needs. Costs
        // nothing visually; the object and its caches stay alive, so returning from the player
        // re-shows instantly with no re-fetch. (2026-07-29 render-load diet.)
        visible: !win.immersiveSurfaceOpen
            && !win.vinylVideoFullscreen
    }

    component ShellWallpaper: Rectangle {
        id: backdrop
        readonly property alias lit: posterWash.lit
        function follow(cover, item) { posterWash.follow(cover, item) }
        property string wallpaperSource
        color: "transparent"
        Image {
            anchors.fill: parent
            source: backdrop.wallpaperSource
            fillMode: Image.PreserveAspectCrop
            cache: true
        }
        PosterAtmosphere {
            id: posterWash
            objectName: backdrop === wall ? "shellPosterAtmosphere" : ""
            anchors.fill: parent
            allowed: backdrop === wall && win.ambientOn
            held: allowed && artworkTracker.currentArt !== ""
            visible: allowed
        }
        // Global vignette so chrome + text read against the wallpaper, bright or dark.
        // The middle stop carries the world tab strips and catalogue headings; at 0.10 they
        // washed out on light wallpapers (parchment maps), so it holds 0.28 (2026-09-28).
        // Adaptive (2026-09-29, Hemanth's call over a curated roster or a per-text restyle):
        // wallpaper search is open-ended, so the vignette reads each pick's brightness and
        // deepens on bright ones — from luma 0.50 up to full at 0.85, every stop capped at 0.55
        // so a bright image still looks like itself. Dark picks keep the baseline untouched.
        WallpaperVeil {
            objectName: "wallVignette"
            source: Qt.resolvedUrl(backdrop.wallpaperSource)
        }
    }

    component ShellLoadingText: Text {
        anchors.centerIn: parent
        color: "#9a99a5"; font.family: "Segoe UI"; font.pixelSize: 14
    }

    component AndroidRotationCover: Item {
        id: rotationGate
        required property Window host
        required property bool androidHost
        property string wallpaperSource
        property color color
        readonly property size windowSize: Qt.size(host.width, host.height)
        property size layoutSize
        readonly property bool canDefer: androidHost && host.visible
        property int syncCount: 0

        property string phase: "idle"
        width: windowSize.width
        height: windowSize.height
        z: 2000000 // above the shell and in-window Qt Quick Controls overlays
        visible: phase !== "idle"

        function resize() {
            const next = windowSize
            const previous = layoutSize
            if (!canDefer || next.width <= 0 || next.height <= 0) {
                fade.stop()
                phase = "idle"
            } else if (phase === "cover"
                       || (previous.width > 0 && previous.height > 0
                           && (previous.width > previous.height) !== (next.width > next.height))) {
                fade.stop()
                opacity = 1
                phase = "cover"
                syncCount = 0
                host.update()
                return
            }
            layoutSize = next
            if (phase === "layout") {
                syncCount = 0
                host.update()
            }
        }
        onCanDeferChanged: if (!canDefer) resize()
        Component.onCompleted: resize()

        Connections {
            target: rotationGate.host
            function onWidthChanged() { rotationGate.resize() }
            function onHeightChanged() { rotationGate.resize() }
        }
        Connections {
            target: rotationGate.phase === "cover" || rotationGate.phase === "layout"
                ? rotationGate.host : null
            function onAfterAnimating() { ++rotationGate.syncCount }
            function onFrameSwapped() {
                // A queued swap can belong to the previous scene. Wait through a second
                // GUI-to-render sync so at least one swap includes this phase's changes.
                if (rotationGate.syncCount < 2) {
                    rotationGate.host.update()
                    return
                }
                if (rotationGate.phase === "cover") {
                    rotationGate.phase = "layout"
                    rotationGate.syncCount = 0
                    rotationGate.layoutSize = rotationGate.windowSize
                    rotationGate.host.update()
                } else {
                    rotationGate.phase = "fade"
                    fade.start()
                }
            }
        }

        // Keep the wallpaper warm on Android; do not load a second backdrop on desktop.
        Loader {
            active: rotationGate.androidHost
            anchors.fill: parent
            sourceComponent: ShellWallpaper {
                wallpaperSource: rotationGate.wallpaperSource
                color: rotationGate.color
            }
        }
        ShellLoadingText { text: rotationGate.windowSize.width > rotationGate.windowSize.height ? qsTr("Loading landscape mode…") : qsTr("Loading portrait mode…") }
        MouseArea { anchors.fill: parent }
        NumberAnimation {
            id: fade
            target: rotationGate
            property: "opacity"
            from: 1
            to: 0
            duration: 150
            onFinished: rotationGate.phase = "idle"
        }
    }

    component WallpaperVeil: Rectangle {
        id: veil
        property alias source: luma.source
        property real extra: 0.27 * Math.max(0, Math.min(1, (luma.luma - 0.50) / 0.35))
        Behavior on extra { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        anchors.fill: parent
        WallpaperLuma { id: luma; objectName: "wallLuma"; visible: false }
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0,0,0, Math.min(0.55, 0.34 + veil.extra)) }
            GradientStop { position: 0.5; color: Qt.rgba(0,0,0, Math.min(0.55, 0.28 + veil.extra)) }
            GradientStop { position: 1.0; color: Qt.rgba(0,0,0, Math.min(0.55, 0.46 + veil.extra)) }
        }
    }

    // Vinyl's loading, browse and search surfaces show the wallpaper (default Tide) and their glass
    // samples it (Hemanth, 2026-11-28: "make tide the default, even for vinyl").
    Rectangle {
        id: vinylWall
        objectName: "vinylBrowseWall"
        parent: dockScene
        // Above the shared wallpaper (z -1, created after this item) and below the pages.
        z: -0.5
        anchors.fill: parent
        readonly property bool useAtmosphere: win.ambientOn
        color: useAtmosphere ? "transparent" : theme.vinylBackground
        visible: worldStack.current === "Vinyl" && wall.visible
            && (!win.vinylWorld || !win.vinylWorld.fullWindowDetail || win.vinylWorld.searchOpen)
        Image {
            id: vinylWallImage
            visible: !vinylWall.useAtmosphere
            objectName: "vinylBrowseWallImage"
            anchors.fill: parent
            source: win.wallpaperSource || win.defaultWallpaperSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
        }
    }

    // (RowHeader — the old hover-reveal row header — is gone: its one user was the home
    //  Continue row, which now wears the SAME WidgetHeader as the world rows, so the
    //  "See all ›" affordance reads identically on every Continue surface.)

    // (The unified Continue card now lives in ContinueTile.qml — one component worn two ways,
    //  shared with the world pages' ContinueRow. Spec: haven docs/superpowers/specs/
    //  2026-07-05-colosseum-continue-tiles-design.md.)

    // (PortraitTile · Pill · SysIcon · the top bar now live in shared sibling files:
    //  PortraitTile.qml and TopBar.qml — reused by the world-page template.)

    // =====================================================================
    // FOREGROUND
    // =====================================================================

    // ---- 1. TOP BAR (fixed, glass over wallpaper) — shared shell chrome.
    //      activeMedium "" → HOME: no pill selected (the no-selection rule). Tapping a pill
    //      enters that world. ----
    TopBar {
        onAccountClicked: (anchorRight, anchorBottom) => accountFlyout.toggleAt(anchorRight, anchorBottom)
        id: topbar
        parent: dockScene
        z: 20
        visible: !win.immersiveSurfaceOpen && !win.androidUniverseDetailReady
                 && !feriaLayer.open && worldStack.current === ""
        backdrop: wall
        activeMedium: ""
        androidHost: win.androidHost
        reserveHomeBackSpace: true
        x: win.headerOuterMargin
        y: win.androidHost ? presentationPolicy.topInset : 18
        width: win.layoutWidth - win.headerOuterMargin * 2
        onMediumSelected: (medium) => win.openWorld(medium)
        onWallpaperClicked: win.openWallpaperSearch("Home")
        onDlnaClicked: (anchorRight, anchorBottom) => dlnaSharePopup.toggleAt(anchorRight, anchorBottom)
        onFullscreenClicked: win.toggleFullscreenShell()
        onMinimizeClicked: win.minimizeShell()
        onPowerClicked: win.requestApplicationQuit()
        // Toggle mirrors the taskbar launcher: open when closed, close when already front.
        updateAvailable: typeof Updates !== "undefined" ? Updates.updateAvailable : false
        updateUnseen: typeof Updates !== "undefined" ? Updates.unseenUpdate : false
        reducedMotion: win.reducedMotion
        onUpdateClicked: !updateLayer.active ? win.openUpdatePage() : win.closeUpdatePage()
        utilityActionsInPicker: win.desktopPickerUtilities
        dlnaInPicker: win.pickerDlnaAvailable
        trackersEnabled: true
        trackersActive: syncCenterLayer.active
        onTrackersClicked: win.toggleSyncCenterPage()
        onBoundaryArrowRequested: (key, fromItem) => {
            if (key === Qt.Key_Up && page.visible && win.televisionMode) {
                win.focusTvDock()
            } else if (key === Qt.Key_Down && page.visible) {
                if (win.televisionMode && homeUniverses.keyboardRouteFromTop)
                    homeUniverses.focusSectionTabs()
                else
                    homePageSpatialNav.moveFrom(fromItem, key)
            }
        }
    }

    KeyboardSpatialNavigator {
        id: homeTopSpatialNav
        root: topbar
    }

    // Chrome-free desktop interaction for developer-windowed mode. Reuses the existing TopBar
    // as the drag surface (no titlebar added) and self-disables in fullscreen. See WindowBehavior.qml.
    WindowBehavior {
        visible: !win.androidHost
        shell: win
        dragSurface: topbar
        controller: win.androidHost ? null : WindowMode
    }

    // The existing ContinueTile tree is still deferred. Its local projection also
    // supplies the rail height before the Home page becomes interactive.
    Component {
        id: homeContinueRailComponent
        Column {
            id: contCol
            width: parent ? parent.width : 0
            spacing: 14
            readonly property var contItems: homeContinueRailLoader.rows
            property bool hasResumeItems: contItems.length > 0
            property int currentIndex: contItems.length > 0 ? 0 : -1
            onContItemsChanged: currentIndex = contItems.length > 0
                                                ? Math.max(0, Math.min(currentIndex, contItems.length - 1)) : -1
            function ensureCurrentVisible() {
                var item = contRepeater.itemAt(currentIndex)
                if (!item) return
                var maxX = Math.max(0, contFlick.contentWidth - contFlick.width)
                if (item.x < contFlick.contentX)
                    contFlick.contentX = Math.max(0, item.x)
                else if (item.x + item.width > contFlick.contentX + contFlick.width)
                    contFlick.contentX = Math.min(maxX, item.x + item.width - contFlick.width)
            }
            function navigate(delta) {
                if (contItems.length === 0) return false
                var next = Math.max(0, Math.min(contItems.length - 1, currentIndex + delta))
                if (next === currentIndex) return false
                currentIndex = next
                ensureCurrentVisible()
                return true
            }
            visible: hasResumeItems
            // same header as the world Continue rows — "See all ›" visibly present, not hover-gated
            WidgetHeader {
                width: parent.width; title: "Continue"
                moreLabel: "See all"
                automationId: "homeContinueSeeAll"
                onMoreClicked: win.openContinueSeeAll("home")
            }
            Flickable {
                id: contFlick
                width: parent.width; height: 148
                contentWidth: contRow.width; contentHeight: height
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                activeFocusOnTab: win.televisionMode && contCol.hasResumeItems
                Accessible.role: Accessible.List
                Accessible.name: "Continue"
                Keys.onPressed: (event) => {
                    if (!win.televisionMode) return
                    if (event.key === Qt.Key_Left) event.accepted = contCol.navigate(-1)
                    else if (event.key === Qt.Key_Right) event.accepted = contCol.navigate(1)
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                             || event.key === Qt.Key_Select || event.key === Qt.Key_Space) {
                        if (contCol.currentIndex >= 0 && contCol.currentIndex < contCol.contItems.length) {
                            const tileItem = contRepeater.itemAt(contCol.currentIndex)
                            if (tileItem) tileItem.activateResumeControl()
                            else win.resumeContinue(contCol.contItems[contCol.currentIndex])
                        }
                        event.accepted = true
                    }
                }
                Row {
                    id: contRow
                    spacing: 18
                    Repeater {
                        id: contRepeater
                        model: contCol.contItems
                        delegate: ContinueTile {
                            required property var modelData
                            required property int index
                            variant: "home"
                            backdrop: wall
                            track: page.contentY + contFlick.contentX
                            entry: modelData
                            detailOpenState: win.vinylContinueOpenState(modelData, false)
                            resumeOpenState: win.vinylContinueOpenState(modelData, true)
                            focusManagedByCollection: true
                            keyboardFocused: contFlick.activeFocus && index === contCol.currentIndex
                            onResumeRequested: win.resumeContinue(modelData)
                            onDetailRequested: win.detailContinue(modelData)
                            onRemoveRequested: Progress.dismissContinue(modelData.kind, modelData.id)
                        }
                    }
                }
            }
        }
    }

    // ---- pinned top bar is above; everything below SCROLLS (vertical wheel/drag) ----
    Flickable {
        id: page
        parent: dockScene
        objectName: "homePageFlickable"
        z: 0
        visible: !win.immersiveSurfaceOpen && !win.androidUniverseDetailReady
                 && !feriaLayer.open && worldStack.current === "" && !collectionsPanel.showing
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: win.wideWorldNavigationLeftInset
        enabled: !universeLayer.active || universeLayer.parkedForVinyl || universeOpening.active
        y: topbar.y + topbar.height + 10
        height: Math.max(0, win.layoutHeight - y)
        contentWidth: width
        // Keep the viewport behind the Android dock, but let the final row clear it.
        contentHeight: contentCol.implicitHeight + 40 + Math.max(win.browseBottomInset, homePageSpatialNav.tvDockBottomInset)
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: HouseScrollBar { flick: page; showTrack: !win.androidHost }
        KeyboardSpatialNavigator {
            id: homePageSpatialNav
            root: page
            onLanded: (item, key) => {
                if (win.televisionMode || key === Qt.Key_Up || key === Qt.Key_Down) page.revealFocusedItem(item)
            }
            onBoundaryRequested: (key, fromItem) => {
                if (key === Qt.Key_Up && topbar.visible) {
                    if (!homeTopSpatialNav.moveFrom(fromItem, key) && win.televisionMode)
                        topbar.focusFirst()
                } else if (key === Qt.Key_Down && fromItem && !page.isInsidePage(fromItem, homeUniverses)
                           && fromItem.mapToItem(page, 0, 0).y < homeUniverses.mapToItem(page, 0, 0).y) {
                    homeUniverses.focusSectionTabs()
                } else if (key === Qt.Key_Down && win.televisionMode) {
                    win.focusTvDock()
                }
            }
        }
        Keys.onReleased: function(event) { homePageSpatialNav.handleRelease(event) }
        // the HOME page never had the eased wheel — the one surface scrolled most was the
        // one raw Flickable left (Hemanth: rough on the hand, 2026-07-12)
        ScrollGlide { id: homeGlide; flick: page }

        function isInsidePage(item, boundary) {
            var p = item
            while (p) {
                if (p === (boundary || page)) return true
                p = p.parent
            }
            return false
        }
        function revealFocusedItem(item) {
            if (!item || !page.isInsidePage(item)) return
            var point = item.mapToItem(page, 0, 0)
            const bottom = homePageSpatialNav.availableBottom(page, item)
            if (item.height + 36 > bottom) {
                if (point.y >= bottom || point.y + item.height <= 0)
                    page.contentY = Math.min(Math.max(0, page.contentHeight - page.height),
                                             Math.max(0, page.contentY + point.y - 18))
            } else if (point.y < 18)
                page.contentY = Math.max(0, page.contentY + point.y - 18)
            else if (point.y + item.height > bottom - 18)
                page.contentY = Math.min(Math.max(0, page.contentHeight - page.height),
                                         page.contentY + point.y + item.height - bottom + 18)
        }
        // Keep rail-owned arrows first. TV uses the same spatial, clip-aware
        // directional navigation as the desktop keyboard, not global Tab order.
        Keys.priority: Keys.AfterItem
        Keys.onPressed: (event) => homePageSpatialNav.handle(event)

        Column {
            id: contentCol
            x: win.outerPageMargin
            width: page.width - win.outerPageMargin * 2
            topPadding: 10
            spacing: 32

            // ---- THE WIDGETS open Home (Hemanth 2026-12-24: "the widgets were the best choice") ----
            HomeWidgetCarousel {
                id: homeWidgetCarousel
                x: win.narrowPortrait ? 14 - contentCol.x : 0
                width: win.narrowPortrait ? Math.max(0, page.width - 2 * 14) : parent.width
                height: implicitHeight
                backdrop: wall
                track: page.contentY
                active: win.homeWidgetsRetained || (win.startupRoutesResolved && win.homeWidgetForeground)
                awaitingLaunch: active && !win.homeWidgetsRetained
                inViewport: !boot.visible && win.homeWidgetForeground && win.active && y + height >= page.contentY
                            && y <= page.contentY + page.height
                vinylEnabled: win.vinylEnabled
                reducedMotion: win.reducedMotion
                mangaBooks: Catalog.topManga
                comicsBooks: Catalog.topComics
                onWorldRequested: (world, section) => win.openWorld(world, section)
                onAudiobookPicked: (book) => {
                    if (book.audiobookWorkId)
                        audiobookFlow.openWork(book.audiobookWorkId, book.recordingId, book)
                    else win.openBook(book)
                }
                onGenrePicked: (name) => {
                    win.openWorld("Biblio")
                    win.openBiblioGenre(name)
                }
                onFocusEntered: item => page.revealFocusedItem(item)
                onSceneReadyChanged: {
                    if (sceneReady && !boot.visible && win.homeWidgetForeground)
                        win.homeWidgetsRetained = true
                }
            }

            // ---- CONTINUE (one unified row, all mediums mixed; scrolls horizontally) ----
            HomeContinueRail {
                id: homeContinueRailLoader
                x: homeWidgetCarousel.x
                width: homeWidgetCarousel.width
                contents: homeContinueRailComponent
                progressOwner: typeof Progress !== "undefined" ? Progress : null
                foreground: win.startupRoutesResolved && win.homeWidgetForeground
                revealed: !boot.visible
            }

            UniversesSection {
                id: homeUniverses
                tributeLayer: win.reducedMotion ? null : universeLayer
                objectName: "homeUniverses"
                keyboardWorldRoute: win.televisionMode || !win.androidHost
                televisionMode: win.televisionMode
                onKeyboardTopRequested: topbar.focusFirst()
                onKeyboardHomeRequested: win.goHomeTop()
                onKeyboardDockRequested: win.focusTvDock()
                width: parent.width
                spacing: contentCol.spacing
                pageFlickable: page
                backdrop: wall
                androidHost: win.androidHost
                installed: win.installedUniverses
                openingSpine: universeOpening.active ? universeOpening.spine : null
                openingFailed: universeOpening.failed
                onCurrentTabChanged: if (currentTab !== "universes" && universeOpening.origin)
                    win.cancelUniverseOpening()
                onUniverseRequested: (entry, origin, spine) => win.openHomeUniverse(entry, origin, false, spine)
                onTributeRequested: (entry, origin) => win.openHomeUniverse(entry, origin, true)
                onUniverseRequestFormRequested: invoker => win.openFeedback(invoker)
                onRevealRequested: item => page.revealFocusedItem(item)
            }

            HomeFeedbackActions {
                visible: typeof FeedbackRequests !== "undefined"
                width: parent.width
                backdrop: wall
                track: page.contentY
                compact: page.width <= 740
                onRequested: (invoker, kind) => win.openFeedback(invoker, kind)
            }
            Item { width: 1; height: 16 }   // bottom breathing room
        }
    }

    // Readiness describes the presented initial surface, not merely a live process.
    // Keep Home and loaded-world markers distinct for fresh-launch smoke consumers.
    property bool androidHomeReadyReported: false
    property bool androidWorldReadyReported: false
    property bool androidLocalOnboardingReported: false
    Timer {
        id: androidInitialSurfaceReadiness
        interval: 100
        repeat: true
        running: win.androidHost && !win.phonePreviewActive && !win.androidHomeReadyReported && !win.androidWorldReadyReported
        onTriggered: {
            if (win.androidHomeReadyReported || win.androidWorldReadyReported) return
            if (!win.visible || boot.visible) return
            if (accountHost.visible) {
                if (!win.androidLocalOnboardingReported
                        && typeof AccountController !== "undefined" && AccountController
                        && AccountController.mode === "signedOut"
                        && AccountController.onboardingRequired) {
                    win.androidLocalOnboardingReported = true
                    console.info("[boot] local onboarding visible")
                }
                return
            }
            if (worldStack.current === "") {
                if (win.desktopPresentation && page.visible && topbar.visible && page.width > 0 && page.height > 0
                        && topbar.width > 0 && topbar.height > 0) {
                    win.androidHomeReadyReported = true
                    console.info("[boot] android home ready")
                }
                return
            }
            for (var i = 0; i < worldRepeater.count; ++i) {
                var loader = worldRepeater.itemAt(i)
                if (loader && loader.mode === worldStack.current && loader.visible
                        && loader.status === Loader.Ready && loader.item) {
                    win.androidWorldReadyReported = true
                    console.info("[boot] android world ready: " + loader.mode)
                    return
                }
            }
        }
    }

    // ---- world pages: one keep-alive Loader PER visited mode, stacked over the home on the SAME
    //      wallpaper. worldStack.current picks which is visible; "" = home. Kept alive so covers
    //      don't re-fetch on return (the home's top bar + scroll hide while a world is up). ----
    // ---- Stage 2 warming: after the home screen settles, quietly pre-build the world
    //      pages the user hasn't opened yet — one at a time, only while on Home — so the
    //      first click lands on an already-painted page instead of paying the cold build.
    //      Each append builds a hidden async Loader (worldStack) and pre-caches its covers.
    Timer {
        id: warmStart
        interval: 2500          // let the home page finish its own first paint first
        running: win.worldWarmerEnabled
        repeat: false
        onTriggered: warmer.running = true
    }
    Timer {
        id: warmer
        interval: 1800          // stagger: one world at a time, easy on CPU/network
        running: false
        repeat: true
        readonly property var targets: ["Tankoban", "Theatre", "Biblio"]
        onTriggered: {
            // Yield while a world is open OR while the player is up. The player check was missing
            // and it was THE video stutter (2026-07-29): opening the player from Home leaves
            // worldStack.current === "", so this kept firing every 1.8s behind the film, and each
            // append builds a ~190-tile world page plus its cover pre-cache. Even with an async
            // Loader, component completion, bindings and image decode land on the GUI thread — and
            // Qt Quick cannot present a video frame while the GUI thread is busy. Measured: 130
            // GUI-thread stalls in a 76s playback, 10.3s blocked, worst single stall 1094ms, which
            // is exactly the hitch Hemanth reported. Everything else in this file already stands
            // down for immersiveSurfaceOpen (wallpaper animation :1423, download reveal :2328/:2337,
            // chrome :2345); the warmer was the one that did not.
            if (worldStack.current !== "" || feriaLayer.open || win.immersiveSurfaceOpen) return   // → yield, retry next tick
            var names = []
            for (var i = 0; i < openModes.count; i++) names.push(openModes.get(i).mode)
            var next = Warming.nextWarmMode(names, warmer.targets)
            if (next === "") { warmer.running = false; return }   // everything warmed → stop
            openModes.append({ mode: next })               // builds its hidden async Loader
        }
    }
    ListModel { id: openModes }
    Item {
        id: worldStack
        objectName: "shellWorldStack"
        parent: dockScene
        visible: !collectionsPanel.showing && !win.androidUniverseDetailReady
        anchors.fill: parent
        anchors.leftMargin: win.wideWorldNavigationLeftInset
        property string current: ""                      // "" = home; else the visible mode
        onCurrentChanged: {
            win.clearDockPickReturns()
            if (current !== "Biblio") {
                audiobookFlow.clear()
            }
        }
        Repeater {
            id: worldRepeater
            model: openModes
            delegate: Loader {
                id: worldLoader
                required property string mode
                objectName: "worldLoader_" + mode
                anchors.fill: parent
                readonly property bool visitingSong: mode === "Vinyl" && songVisit.visible
                states: State {
                    when: worldLoader.visitingSong
                    ParentChange { target: worldLoader; parent: songVisit.contentItem }
                }
                visible: visitingSong || (worldStack.current === mode && !win.immersiveSurfaceOpen)
                readonly property bool continuousVinylLoading: mode === "Vinyl" && !win.androidHost
                // Reuse the local launch artwork only during a visible, cold world open.
                // Build the scene ahead of the async page, keeping image decoding async.
                Loader {
                    id: openingArt
                    objectName: "worldOpeningArt_" + worldLoader.mode
                    readonly property int scene: ["Vinyl", "Tankoban", "Theatre", "Biblio"].indexOf(worldLoader.mode)
                    active: scene > 0 && worldLoader.visible && !boot.visible
                            && worldLoader.status === Loader.Loading
                    anchors.centerIn: parent
                    width: 1080
                    height: 420
                    scale: Math.min(1.08, parent.width * 0.91 / width, parent.height * 0.59 / height)
                    sourceComponent: BootSplashScenes {
                        asynchronous: false
                        sceneIndex: openingArt.scene
                        motion: !win.reducedMotion
                        reducedMotion: win.reducedMotion
                    }
                }
                ShellLoadingText {
                    visible: worldLoader.mode === "Vinyl"
                        ? (win.hasPendingVinylResume() || win.hasPendingUniverseVinyl()
                            || (!worldLoader.continuousVinylLoading && worldLoader.status !== Loader.Ready))
                        : ((phoneShell.nativeAndroid || win.phonePreviewActive) && !openingArt.active
                           && worldLoader.status !== Loader.Ready)
                    text: {
                        if (worldLoader.mode === "Vinyl" && win.hasPendingVinylResume()) {
                            const title = win.pendingVinylResume.entry && win.pendingVinylResume.entry.title
                            if (title) return qsTr("Opening %1…").arg(title)
                            if (worldLoader.continuousVinylLoading) return qsTr("Opening your music…")
                        }
                        if (worldLoader.mode === "Vinyl" && win.hasPendingUniverseVinyl())
                            return qsTr("Opening %1…").arg(win.pendingUniverseVinyl.title)
                        return qsTr("Loading %1…").arg(worldLoader.mode)
                    }
                }
                Loader {
                    active: worldLoader.continuousVinylLoading
                    visible: active && !win.hasPendingVinylResume() && !win.hasPendingUniverseVinyl()
                        && (worldLoader.status !== Loader.Ready || worldLoader.item.homeLoadingIndeterminate)
                    width: Math.max(0, Math.min(420, parent.width - 2 * loadingLayout.outerPageMargin))
                    x: (parent.width - width) / 2
                    AdaptiveLayout { id: loadingLayout; viewportWidth: worldLoader.width; desktopPresentation: false }
                    // Match the Vinyl WorldPage viewport at its resting scroll position.
                    // Keep the same indicator (including its animation) across Loader.Ready.
                    readonly property real viewportTop: (parent.width >= 760 && parent.height <= 760 ? 8 : 24)
                        + topbar.implicitHeight + (win.televisionMode ? 18 : loadingLayout.compactChrome ? 8 : 10)
                    y: viewportTop + Math.max(0, (parent.height - viewportTop) * 0.4)
                    sourceComponent: VinylHomeLoadingIndicator {
                        indeterminate: worldLoader.status !== Loader.Error
                        // Home is ready: the needle drops, then the record fades into Home.
                        dropping: worldLoader.status === Loader.Ready && !!worldLoader.item
                            && worldLoader.item.homeLoadingFinishing === true
                    }
                }
                // Pass the initial activation state into the component before Component.onCompleted.
                // This keeps opt-in warmers from running a world's synchronous setup while hidden.
                active: false
                // Stage 2: build off the GUI thread so instantiating a world (~190 tiles)
                // never freezes the app — the page fills in progressively, and warming
                // (below) builds it hidden ahead of the first click.
                asynchronous: true
                onStatusChanged: {
                    if (mode !== "Vinyl" || status !== Loader.Error) return
                    win.finishVinylContinueOpen("retry")
                    win.failNamedCollectionVinylOpen("retry")
                }
                Component.onCompleted: {
                    // showExplicitContent too: otherwise Tankoban Discover's first page is
                    // fetched with the WorldPage default and refetched when onLoaded binds it.
                    var initialProperties = {
                        "lifecycleActive": worldStack.current === mode && !win.immersiveSurfaceOpen
                    }
                    // Vinyl's local catalogue does not expose the WorldPage filter.
                    if (mode !== "Vinyl") {
                        initialProperties.showExplicitContent = contentPreferences.showExplicit
                        // A half-built page draws over the opening art with placeholder rows.
                        // Opacity, not visible: the page's own logic reads visible while it builds.
                        initialProperties.opacity = Qt.binding(function() {
                            return worldLoader.status === Loader.Ready ? 1 : 0
                        })
                    } else {
                        initialProperties.backdrop = wall
                        initialProperties.blackBrowseBackdrop = Qt.binding(function() { return vinylWall.useAtmosphere ? wall : vinylWall })
                        initialProperties.wallpaperImage = vinylWallImage
                        initialProperties.hostedHomeLoading = worldLoader.continuousVinylLoading
                        initialProperties.homeLanding = true
                        initialProperties.hostReady = Qt.binding(function() {
                            return worldLoader.status === Loader.Ready
                        })
                        initialProperties.deferInitialRestore = Qt.binding(function() {
                            return win.hasPendingVinylResume()
                        })
                        initialProperties.resumePresentationPending = Qt.binding(function() {
                            return win.hasPendingVinylResume() || win.hasPendingUniverseVinyl()
                        })
                        initialProperties.universeMusicTitle = Qt.binding(function() {
                            return win.hasPendingUniverseVinyl() ? win.pendingUniverseVinyl.title : ""
                        })
                        // Give the player bar the taskbar's footprint from construction, so it
                        // never lays out under the taskbar pill while the world is still loading.
                        initialProperties.shellHudHost = shellVinylHud
                        initialProperties.shellHudOutsideWorld = Qt.binding(function() {
                            return !worldLoader.visitingSong && !win.vinylWorldFront
                        })
                        initialProperties.shellDockRight = Qt.binding(function() {
                            return !worldLoader.visitingSong && taskbar.visible ? taskbar.leftEdge + taskbar.closedWidth : 0
                        })
                        initialProperties.shellDockBottomExtent = Qt.binding(function() {
                            return taskbar.visible ? taskbar.bottomGap + taskbar.closedSize : 0
                        })
                    }
                    setSource(win.worldSourceFor(mode), initialProperties)
                    active = true
                }
                onLoaded: {
                    if (item.lifecycleActive !== undefined)
                        item.lifecycleActive = Qt.binding(function() {
                            return worldLoader.visitingSong || (worldStack.current === mode && !win.immersiveSurfaceOpen)
                        })
                    phoneShell.attachHostedItem(item)
                    item.medium = mode
                    item.backdrop = wall
                    item.homeRequested.connect(win.closeWorld)
                    item.mediumSelected.connect(win.openWorld)
                    if (item.dockFocusRequested !== undefined)
                        item.dockFocusRequested.connect(win.focusTvDock)
                    if (mode === "Vinyl") {
                        item.accountClicked.connect(function(anchorRight, anchorBottom) {
                            accountFlyout.toggleAt(anchorRight, anchorBottom)
                        })
                        win.vinylWorld = item
                        item.shellHudButton = taskbar["vinylHudButton"] || null
                        item.songVisitLabel = Qt.binding(function() { return songVisit.visible ? songVisit.originLabel : "" })
                        item.songVisitFinished.connect(function() { songVisit.close() })
                        item.shellHudSongRequested.connect(win.openVinylNowPlaying)
                        item.shellDockRight = Qt.binding(function() {
                            return !worldLoader.visitingSong && taskbar.visible ? taskbar.leftEdge + taskbar.closedWidth : 0
                        })
                        item.shellDockBottomExtent = Qt.binding(function() {
                            return taskbar.visible ? taskbar.bottomGap + taskbar.closedSize : 0
                        })
                        item.minimizeClicked.connect(win.minimizeShell)
                        item.fullscreenClicked.connect(win.toggleFullscreenShell)
                        item.powerClicked.connect(function() { win.requestApplicationQuit() })
                        item.playbackRequested.connect(function() {
                            if (!win.vinylProfileActive) return
                            win.claimAudio("vinyl")
                            if (worldStack.current === "Vinyl") win.registerVinylSession()
                        })
                        item.homeLanding = true
                        if (win.pendingVinylDownload) Qt.callLater(win.applyVinylDownload)
                        if (win.hasPendingUniverseVinyl()) Qt.callLater(win.applyUniverseVinyl)
                        else if (win.hasPendingVinylResume()) win.applyVinylResume()
                        else {item.showHome();win.applyVinylResume()}
                        win.applyNamedCollectionVinylOpen()
                        Qt.callLater(win.applyVaultMusic)
                        return
                    }
                    item.seriesRequested.connect(win.openSeries)
                    if (item.mangaOpenById) item.mangaOpenById.connect(win.openSeries)
                    if (item.featuredReadRequested) item.featuredReadRequested.connect(win.readTankobanFeatured)
                    item.bookRequested.connect(win.openBook)
                    item.genreRequested.connect(win.openGenre)
                    if (item.genreIndexRequested) item.genreIndexRequested.connect(win.openGenreIndex)
                    var westernSignal = item["westernRequested"]
                    if (westernSignal) westernSignal.connect(function(title) { win.openWestern({ title: title }) })
                    var westernExploreSignal = item["westernExploreRequested"]
                    if (westernExploreSignal) westernExploreSignal.connect(win.openComicArchive)
                    var comicSeriesSignal = item["comicSeriesRequested"]
                    if (comicSeriesSignal) comicSeriesSignal.connect(win.openComicSeries)
                    var gcdSignal = item["gcdSeriesRequested"]
                    if (gcdSignal) gcdSignal.connect(win.openGcdSeries)
                    var locgPubSignal = item["locgPublisherRequested"]
                    if (locgPubSignal) locgPubSignal.connect(win.openLocgPublisher)
                    var comicBoardSignal = item["comicArchiveBoardRequested"]
                    if (comicBoardSignal) comicBoardSignal.connect(win.openComicArchiveBoard)
                    var biblioGenreSignal = item["biblio" + "GenreRequested"]
                    if (biblioGenreSignal) biblioGenreSignal.connect(win.openBiblioGenre)
                    var biblioGenreIndexSignal = item["biblio" + "GenreIndexRequested"]
                    if (biblioGenreIndexSignal) biblioGenreIndexSignal.connect(win.openBiblioGenreIndex)
                    if (mode === "Biblio") {
                        audiobookFlow.world = item
                    }
                    if (item.continueResumeRequested) item.continueResumeRequested.connect(win.resumeContinue)
                    if (item.continueDetailRequested) item.continueDetailRequested.connect(win.detailContinue)
                    if (item.collectionOpenRequested) item.collectionOpenRequested.connect(win.openCollectionEntry)
                    if (item.libraryResumeRequested) item.libraryResumeRequested.connect(win.resumeLibraryEntry)
                    if (item.libraryMarkWatchedRequested) item.libraryMarkWatchedRequested.connect(win.markLibraryWatched)
                    if (item.readAlongSeeAllRequested) item.readAlongSeeAllRequested.connect(function() {
                        win.openContinueSeeAll("readAlong")
                    })
                    if (item.continueSeeAllRequested) item.continueSeeAllRequested.connect(function() {
                        win.openContinueSeeAll(mode === "Theatre" ? "video"
                                             : mode === "Biblio"  ? "book" : "tankoban")
                    })
                    if (item.wallpaperClicked) item.wallpaperClicked.connect(function() { win.openWallpaperSearch(mode) })
                    if (item.dlnaClicked) item.dlnaClicked.connect(function(anchorRight, anchorBottom) {
                        dlnaSharePopup.toggleAt(anchorRight, anchorBottom)
                    })
                    // Next Up rows (spec 2026-07-18): Theatre's direct play walks the same
                    // openMovieSession door as the series page; Tankoban's read walks the
                    // same openComicSession door as Continue resume. Guarded — only the
                    // worlds that declare the signals connect.
                    var nextUpPlay = item["playRequested"]
                    if (nextUpPlay) nextUpPlay.connect(win.openMovieSession)
                    if (item.nextUpPlayStarted) item.nextUpPlayStarted.connect(win.cancelCatalogueRoute)
                    var nextUpRead = item["nextUpReadRequested"]
                    if (nextUpRead) nextUpRead.connect(win.openComicSession)
                    // Thread the global Explicit Content preference into every world's
                    // inherited WorldPage.showExplicitContent (Task 7 Step 4). Tankoban's
                    // Discover wall reads it now; Theatre/Biblio Discover walls read it
                    // via Task 9. The property is guarded so a world that pre-dates the
                    // inherited field (none currently, but defensive) loads cleanly.
                    if (item.showExplicitContent !== undefined)
                        item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
                    // Biblio's Discover/Explore split (Task 8) reads its OWN showExplicit
                    // property — distinct from the inherited WorldPage.showExplicitContent above
                    // (Tankoban's Discover wall) — same guarded-binding shape either way.
                    if (item.showExplicit !== undefined)
                        item.showExplicit = Qt.binding(function() { return contentPreferences.showExplicit })
                    if (mode === "Theatre") {
                        item.contentPreferences = contentPreferences   // the one global preference into the deep catalogue
                        var theatreSignal = item["theatre" + "ItemRequested"]
                        if (theatreSignal) theatreSignal.connect(win.openTheatreSeries)
                        var tgSignal = item["theatre" + "GenreRequested"]
                        if (tgSignal) tgSignal.connect(win.openTheatreGenre)
                        var tgiSignal = item["theatre" + "GenreIndexRequested"]
                        if (tgiSignal) tgiSignal.connect(win.openTheatreGenreIndex)
                    }
                    item.searchClicked.connect(win.openSearch)
                    if (win.androidHost && item.updateClicked) {
                        item.updateAvailable = Qt.binding(() => topbar.updateAvailable)
                        item.updateUnseen = Qt.binding(() => topbar.updateUnseen)
                        item.updateReducedMotion = Qt.binding(() => topbar.reducedMotion)
                        item.updateClicked.connect(() => topbar.updateClicked())
                    }
                    if (item.stremioClicked) item.stremioClicked.connect(win.openStremioSyncPanel)
                    if (item.topBarUtilityActionsInPicker !== undefined)
                        item.topBarUtilityActionsInPicker = Qt.binding(function() { return win.desktopPickerUtilities })
                    if (item.trackersClicked) {
                        item.trackersClicked.connect(win.toggleSyncCenterPage)
                        item.trackersActive = Qt.binding(function() { return syncCenterLayer.active })
                    }
                    if (item.libraryRemovalRequested) item.libraryRemovalRequested.connect(win.requestTheatreRemoval)
                    if (item.fullscreenClicked) item.fullscreenClicked.connect(win.toggleFullscreenShell)
                    item.minimizeClicked.connect(win.minimizeShell)
                    item.powerClicked.connect(function() { win.requestApplicationQuit() })
                    if (item.accountClicked) item.accountClicked.connect(function(anchorRight, anchorBottom) {
                        accountFlyout.toggleAt(anchorRight, anchorBottom)
                    })
                }
            }
        }
    }

    PhoneShellHost {
        id: phoneShell
        visible: !win.nativeVideoPresenting
        anchors.fill: dockScene
        window: win
        previewScreenshot: typeof DockScreenshot !== "undefined" ? DockScreenshot : null
        previewVideoRecorder: win.applicationQuitPending ? null : win.dockVideoRecorder
        desktopDockInset: taskbar.contentBottomInset
        worldStack: worldStack
        topbar: topbar
        page: page
        contentCol: contentCol
        downloadsLayer: downloadsLayer
        extensionsLayer: extensionsLayer
        historyStatsLayer: historyStatsLayer
        syncCenterLayer: syncCenterLayer
        stremioPanel: stremioPanel
        accountFlyout: accountFlyout
        wall: wall
        escapeCommand: escapeCommand
        fullWindowPageOpen: win.fullWindowPageOpen
            || (worldStack.current === "Vinyl" && !!win.vinylWorld && win.vinylWorld.fullWindowSurface)
    }

    Loader {
        id: genreLayer
        parent: dockScene
        anchors.fill: parent
        z: 45
        active: false
        visible: active
        property string genreName: ""
        source: "GenrePage.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.genreName = genreLayer.genreName
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeGenre)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.seriesRequested.connect(win.openSeries)
            item.exploreRequested.connect(function() { win.closeGenre(); win.openGenreIndex() })
        }
    }

    // ---- genre INDEX layer (the "Explore" directory). z below genreLayer so picking a genre opens
    //      its page over the index. ----
    Loader {
        id: genreIndexLayer
        parent: dockScene
        anchors.fill: parent
        z: 44
        active: false
        visible: active
        source: "GenreIndex.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeGenreIndex)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.genrePicked.connect(win.openGenre)
        }
    }

    // Biblio genre INDEX layer — same z as the page layer but declared FIRST, so the
    // later-declared BiblioGenrePage paints over it when both are up.
    Loader {
        id: biblioGenreIndexLayer
        parent: dockScene
        anchors.fill: parent
        z: 46
        active: false
        visible: active
        source: "BiblioGenreIndex.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeBiblioGenreIndex)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.genrePicked.connect(win.openBiblioGenre)
        }
    }

    Loader {
        id: biblioGenreLayer
        parent: dockScene
        anchors.fill: parent
        z: 46
        active: false
        visible: active
        property string genreName: ""
        source: "BiblioGenrePage.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.genreName = biblioGenreLayer.genreName
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeBiblioGenre)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.bookRequested.connect(win.openBook)
            if (item.exploreRequested) item.exploreRequested.connect(function() {
                win.closeBiblioGenre(); win.openBiblioGenreIndex()
            })
        }
    }

    Loader {
        id: theatreGenreLayer
        parent: dockScene
        anchors.fill: parent
        z: 48
        active: false
        visible: active
        property string mediaKind: "movie"
        property string genreName: ""
        source: "TheatreGenrePage.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.mediaKind = theatreGenreLayer.mediaKind
            item.genreName = theatreGenreLayer.genreName
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeTheatreGenre)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.itemRequested.connect(win.openTheatreSeries)
            item.exploreRequested.connect(function() {
                win.closeTheatreGenre(); win.openTheatreGenreIndex(theatreGenreLayer.mediaKind)
            })
        }
    }

    Loader {
        id: theatreGenreIndexLayer
        parent: dockScene
        anchors.fill: parent
        z: 47
        active: false
        visible: active
        property string mediaKind: "movie"
        source: "TheatreGenreIndex.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.mediaKind = theatreGenreIndexLayer.mediaKind
            item.showExplicitContent = Qt.binding(function() { return contentPreferences.showExplicit })
            item.backRequested.connect(win.closeTheatreGenreIndex)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.genrePicked.connect(function(name) {
                win.openTheatreGenre(theatreGenreIndexLayer.mediaKind, name)
            })
        }
    }

    // ---- series detail layer: opened from a Top-10 title tile, sits OVER the world page ----
    Loader {
        id: seriesLayer
        parent: dockScene
        anchors.fill: parent
        z: 53     // above the universe overlay (z:52): a manga opened from a universe stacks on top, back returns to the universe
        active: false
        visible: active
        // Pending Featured Read for one exact title (WT-06); see readTankobanFeatured.
        property var featuredRead: null
        property var dockPickReturn: null
        readonly property string dockPickAction: "series"
        readonly property var dockPickFields: ["title", "malId", "seriesIdOverride", "sourceSearchTitle",
            "sourceSearchAliases", "sourceRequiredMarkers", "resumeSeriesId", "requestedVolumeNumber",
            "legacyWeebCentral", "exactCollectionReference", "vaultMangaGroupKey"]
        onActiveChanged: if (!active) {
            featuredRead = null
            dockPickReturn = null
        }
        onStatusChanged: if (status === Loader.Error) dockPickReturn = null
        Connections {
            target: seriesLayer.item
            ignoreUnknownSignals: true
            function onLoadingChanged() { if (seriesLayer.featuredRead) Qt.callLater(win.consumeFeaturedRead) }
        }
        property string title: ""
        property string malId: ""             // Slice C: Discover card's MAL id, threaded to the series page
        property string seriesIdOverride: ""
        property string sourceSearchTitle: ""
        property var sourceSearchAliases: []
        property var sourceRequiredMarkers: []
        property string vaultMangaGroupKey: ""
        property string resumeSeriesId: ""    // Continue resume: jump straight to this chapter…
        property string resumeChapterId: ""   //   …in this series (set seriesId BEFORE the chapter)
        property string resumeVolumeId: ""    // Tankoban resume: open this VOLUME (Mode ON) instead
        property bool resumeCinematic: false  // …in the Cinematic Reading player
        property string requestedVolumeNumber: "" // temporary arc-volume landing; chapter catalogue follows
        property bool legacyWeebCentral: false
        property var exactCollectionReference: null
        source: legacyWeebCentral ? "MangaSeriesThumbnailMock.qml"
              : (viewSettings.rebuiltTitlePages ? "TankobanSeriesView.qml" : "MangaSeries.qml")
        onLoaded: {
            item.backdrop = wall
            item.malId = seriesLayer.malId
            if (item.exactCollectionReference !== undefined)
                item.exactCollectionReference = seriesLayer.exactCollectionReference
            if (item.seriesIdOverride !== undefined) item.seriesIdOverride = seriesLayer.seriesIdOverride
            if (item.sourceSearchTitle !== undefined) item.sourceSearchTitle = seriesLayer.sourceSearchTitle
            if (item.sourceSearchAliases !== undefined) item.sourceSearchAliases = seriesLayer.sourceSearchAliases
            if (item.sourceRequiredMarkers !== undefined) item.sourceRequiredMarkers = seriesLayer.sourceRequiredMarkers
            if (item.requestedVolumeNumber !== undefined)
                item.requestedVolumeNumber = seriesLayer.requestedVolumeNumber
            if (item.vaultMangaGroupKey !== undefined) item.vaultMangaGroupKey = seriesLayer.vaultMangaGroupKey
            item.seriesTitle = seriesLayer.title
            if (seriesLayer.resumeSeriesId) item.seriesId = seriesLayer.resumeSeriesId
            if (item.cinematicNext !== undefined) item.cinematicNext = seriesLayer.resumeCinematic
            seriesLayer.resumeCinematic = false
            if (seriesLayer.resumeChapterId) {
                if (typeof item.openSavedChapter === "function") item.openSavedChapter(seriesLayer.resumeChapterId)
                else item.openChapterId = seriesLayer.resumeChapterId
            }
            if (seriesLayer.resumeVolumeId) item.resumeTankobanVolume(seriesLayer.resumeVolumeId)
            item.backRequested.connect(win.closeSeries)
            if (item.vaultChapterRequested)
                item.vaultChapterRequested.connect(function(path) { win.openLocalMedia([path]) })
            if (item.vaultFilesRequested)
                item.vaultFilesRequested.connect(function() {
                    const key = seriesLayer.vaultMangaGroupKey
                    win.closeSeries()
                    if (key.length && vaultLayer.open && vaultLayer.item)
                        vaultLayer.item.showView("mangaChapters", key)
                })
            if (item.malMatchSelected)
                item.malMatchSelected.connect(function(id) { seriesLayer.malId = id })
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            if (item.openExtensionsRequested)
                item.openExtensionsRequested.connect(function() { win.openExtensionsPage("tankoban") })
            if (item.languageSettingsRequested)
                item.languageSettingsRequested.connect(function() {
                    win.openExtensionsPage("tankoban", "colosseum.well.tankoyomi")
                })
            if (item.resumeSavedRequested)
                item.resumeSavedRequested.connect(win.resumeContinue)
            // the READER's own chrome (not the page topbar): session verbs
            item.readerMinimizeRequested.connect(win.minimizeComicReader)
            item.readerFullscreenRequested.connect(win.toggleFullscreenShell)
            item.readerCloseRequested.connect(win.closeComicReader)
            item.readerBackRequested.connect(win.backFromMangaReader)
            // Rebuilt title page only: the world pills, search and a Back pill that names its place.
            if (item.worldRequested)
                item.worldRequested.connect(function(w) { win.closeSeries(false); win.openWorld(w) })
            if (item.searchRequested)
                item.searchRequested.connect(function() {
                    win.closeSeries(false)
                    if (worldStack.current !== "Tankoban") win.openWorld("Tankoban")
                    win.openSearch()
                })
            if (item.backLabel !== undefined)
                item.backLabel = Qt.binding(function() { return win.vaultReturnIs("tankoban") ? qsTr("Vault")
                    : worldStack.current.length ? worldStack.current : "Home" })
            if (!item.openChapterId.length) shellLayerFocus.enter(item)
        }
    }

    // ---- western-comics detail layer: the GetComics shelf (ComicSeries), over the world ----
    Loader {
        id: westernLayer
        parent: dockScene
        anchors.fill: parent
        z: 53     // above the universe overlay (z:52): a comic opened from a universe stacks on top, back returns to the universe
        active: false
        visible: active
        property string title: ""
        property string tagSlug: ""
        property int    tagId: 0
        property string resumeChapterId: ""   // Continue/session resume: straight into the reader
        property bool   resumeCinematic: false // …the Cinematic Reading player
        property var    baked: null           // catalogue run {gcdId,releases,cover} OR pack {packSeriesId,releases,cover} OR universe {gcdId:0,releases,cover}
        source: "ComicSeries.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.openExtensionsRequested.connect(function() { win.openExtensionsPage("tankoban") })
            item.backdrop = wall
            item.seriesTitle = westernLayer.title
            item.tagId = westernLayer.tagId
            // Resolve the baked IDENTITY (-> seriesId "gcd:<id>" for catalogue, or the explicit
            // packSeriesId for a downloads-backed pack shelf) BEFORE opening the reader, so
            // ComicReaderShell mounts with a STABLE seriesId and its resume reads the RIGHT
            // progress key. Opening the reader first mounted it under the transient
            // "gc:<empty-slug>" identity -> restored page 1, then saved to the OTHER key and
            // wrote page 1 over the real record (runtime-confirmed 2026-08-06). Same fix as
            // openGcdSeries() above. The pack branch (Slice 5) sets packSeriesId — an explicit
            // downloads-backed identity that needs no gcdId resolution.
            if (westernLayer.baked) {
                item.poster = westernLayer.baked.cover || item.poster
                if (westernLayer.baked.packSeriesId !== undefined
                    && String(westernLayer.baked.packSeriesId).length > 0) {
                    item.packSeriesId = westernLayer.baked.packSeriesId   // pack identity (stable, explicit)
                } else {
                    item.gcdId = westernLayer.baked.gcdId                 // catalogue identity
                }
                item.bakedReleases = westernLayer.baked.releases   // seriesId now stable (gcd:<id> or pack id)
            }
            item.tagSlug = westernLayer.tagSlug        // triggers resolve() (no-op when baked); live-mode identity
            win.resumeWestern(item)   // open reader LAST — identity stable
            item.backRequested.connect(win.closeWestern)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.readerMinimizeRequested.connect(win.minimizeComicReader)
            item.readerFullscreenRequested.connect(win.toggleFullscreenShell)
            item.readerCloseRequested.connect(win.closeComicReader)
            item.readerBackRequested.connect(function() {
                if (!win.returnFromTvEmbeddedReader(westernLayer) && !win.returnFromCinematic(item)) win.closeComicReader()
            })
            if (!item.openChapterId.length) shellLayerFocus.enter(item)
        }
    }

    // ---- comic series layer: a LOCG-catalogue comic's issue list with GetComics content
    //      attached (peer of westernLayer) ----
    Loader {
        id: comicSeriesLayer
        parent: dockScene
        anchors.fill: parent
        z: 50
        active: false
        visible: active
        property var dockPickReturn: null
        readonly property string dockPickAction: "comicSeries"
        readonly property var dockPickFields: ["title", "cover", "locgSid", "locgMeta"]
        onActiveChanged: if (!active) dockPickReturn = null
        onStatusChanged: if (status === Loader.Error) dockPickReturn = null
        property string title: ""
        property string cover: ""
        property string locgSid: ""          // "locg:<id>" — the catalogue entry
        property string continueIssue: ""    // Continue: the issue to open once the page knows it
        property bool continueCinematic: false
        property var locgMeta: ({})          // {publisher, rating, startYear…} enriches the hero
        source: "ComicSeriesPage.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.openExtensionsRequested.connect(function() { win.openExtensionsPage("tankoban") })
            item.backdrop = wall
            item.seriesTitle = comicSeriesLayer.title
            item.cover = comicSeriesLayer.cover
            item.backRequested.connect(win.closeComicSeries)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.readerMinimizeRequested.connect(win.minimizeComicReader)
            item.readerFullscreenRequested.connect(win.toggleFullscreenShell)
            item.readerCloseRequested.connect(win.closeComicReader)
            item.readerBackRequested.connect(function() {
                if (!win.returnDockComicDetail(comicSeriesLayer) && !win.returnFromTvEmbeddedReader(comicSeriesLayer)
                        && !win.returnFromCinematic(item))
                    win.closeComicReader()
            })
            item.locgMeta = comicSeriesLayer.locgMeta
            item.locgId = comicSeriesLayer.locgSid       // set LAST — triggers attach()
            item.continueCinematic = comicSeriesLayer.continueCinematic
            item.continueIssueId = comicSeriesLayer.continueIssue
            shellLayerFocus.enter(item)
        }
    }

    // On-demand comics-catalog ingest (see comicsDbHit) — never active at startup.
    Loader {
        id: comicsDbLoader
        active: false
        source: "ComicsDbLoader.qml"
    }

    // Bakeoff-only page surface (COLOSSEUM_BAKEOFF_STRIP): topmost so the blind
    // trial shows nothing but pages — no world chrome, no identity tells.
    Loader {
        id: bakeoffStripLayer
        parent: dockScene
        anchors.fill: parent
        z: 200
        active: false
        visible: active
        source: "BakeoffStripHost.qml"
    }

    // ---- Continue see-all layer: the whole resume backlog, scoped per door (home/world).
    //      z 49: above world pages, below the detail/series layers (z 50+) so a tapped tile
    //      opens its detail OVER the backlog and back returns here. ----
    Loader {
        id: continueSeeAllLayer
        parent: dockScene
        anchors.fill: parent
        z: 49
        active: false
        visible: active
        property string scope: "home"
        source: "ContinueSeeAllPage.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.scope = continueSeeAllLayer.scope
            item.musicOpenState = function(entry, play) { return win.vinylContinueOpenState(entry, play) }
            item.backRequested.connect(win.closeContinueSeeAll)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.resumeRequested.connect(win.resumeContinue)     // same sinks the rows use
            item.detailRequested.connect(win.detailContinue)
        }
    }


    // ---- LOCG publisher grid layer: one publisher shelf's paginated series grid
    //      (tile → LOCG series list via openComicSeries) ----
    Loader {
        id: locgPublisherLayer
        parent: dockScene
        anchors.fill: parent
        z: 50
        active: false
        visible: active
        property var box: ({})
        source: "LocgPublisherPage.qml"
        onLoaded: {
            item.backdrop = wall
            item.box = locgPublisherLayer.box
            item.backRequested.connect(win.closeLocgPublisher)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.seriesRequested.connect(win.openComicSeries)   // tile → LOCG series list (over this grid)
        }
    }

    // ---- GetComics Archives board layer: the publisher/franchise taxonomy ----
    Loader {
        id: comicBoardLayer
        parent: dockScene
        anchors.fill: parent
        z: 49
        active: false
        visible: active
        source: "ComicArchiveBoard.qml"
        onLoaded: {
            item.backdrop = wall
            item.backRequested.connect(win.closeComicArchiveBoard)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.boxRequested.connect(win.openComicArchive)    // box → existing archive index
        }
    }

    // ---- western-comics archive index layer: series archives under an explore box
    //      (below the series detail, so a picked series opens OVER it) ----
    Loader {
        id: comicIndexLayer
        parent: dockScene
        anchors.fill: parent
        z: 49
        active: false
        visible: active
        property string boxTitle: ""
        property string tagSlug: ""
        property int    tagId: 0
        property int    boxCount: 0
        source: "ComicArchiveIndex.qml"
        onLoaded: {
            item.backdrop = wall
            item.boxTitle = comicIndexLayer.boxTitle
            item.tagSlug = comicIndexLayer.tagSlug
            item.boxCount = comicIndexLayer.boxCount
            item.tagId = comicIndexLayer.tagId          // set LAST — assigning it triggers resolve()
            item.backRequested.connect(win.closeComicArchive)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.westernPicked.connect(win.openWestern)
            item.allReleasesRequested.connect(win.openWestern)
        }
    }

    // ---- Theatre detail layer: opened from a Theatre tile, sits OVER the world page ----
    Loader {
        id: theatreSeriesLayer
        parent: dockScene
        // The series Flickable now reserves the Android dock in its scroll content.
        anchors.fill: parent
        z: 53     // above the universe overlay (z:52): a film/show opened from a universe stacks on top, back returns to the universe
        active: false
        visible: active
        property var dockPickReturn: null
        readonly property string dockPickAction: "theatreSeries"
        readonly property var dockPickFields: ["pendingItem"]
        onActiveChanged: if (!active) dockPickReturn = null
        onStatusChanged: if (status === Loader.Error) dockPickReturn = null
        property var pendingItem: ({})
        source: viewSettings.rebuiltTitlePages ? "TheatreSeriesView.qml" : "TheatreSeries.qml"
        onLoaded: {
            item.backdrop = wall
            item.itemData = theatreSeriesLayer.pendingItem
            item.backRequested.connect(win.closeTheatreSeries)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.playRequested.connect(win.openMovieSession)
            item.smartPickStarted.connect(win.beginSmartPickPlayer)
            item.smartPickFailed.connect(win.smartPickNoSource)
            item.playLocalRequested.connect(win.openLocalVideoSession)
            item.localMediaRequested.connect(function(path) { win.openLocalMedia([path]) })
            item.playArrivingRequested.connect(win.routeArrivingPlay)
            item.openItemRequested.connect(win.openTheatreSeries)
            item.libraryRemovalRequested.connect(win.requestTheatreRemoval)
            item.openExtensionsRequested.connect(function(browseMoreSources) {
                if (browseMoreSources) win.openPlaySourcesExtensions()
                else if (win.androidHost) win.openExtensionsPage("theatre")
                else win.openStreamExtensionSetup()
            })
            // Rebuilt title page only: the world pills, search and a Back pill that names its place.
            if (item.worldRequested)
                item.worldRequested.connect(function(w) { win.closeTheatreSeries(false); win.openWorld(w) })
            if (item.searchRequested)
                item.searchRequested.connect(function() {
                    win.closeTheatreSeries(false)
                    if (worldStack.current !== "Theatre") win.openWorld("Theatre")
                    win.openSearch()
                })
            if (item.backLabel !== undefined)
                item.backLabel = Qt.binding(function() { return win.vaultReturnIs("theatre") ? qsTr("Vault") : worldStack.current || "Home" })
            // Cold load continuation (PF-04), after playback signals are connected: only the
            // latest pending request opens its Sources sheet.
            if (theatreSeriesLayer.pendingItem && theatreSeriesLayer.pendingItem.resumeSources
                    && item.openResumeSources)
                item.openResumeSources(theatreSeriesLayer.pendingItem.resumeSources)
            else shellLayerFocus.enter(item)
        }
    }

    StremioSyncPanel {
        id: stremioPanel
        objectName: "stremioSyncOverlay"
        anchors.fill: dockScene
        z: 960
        syncState: typeof stremioSyncState !== "undefined" ? stremioSyncState : null
        actions: typeof StremioActions !== "undefined" ? StremioActions : null
        onCloseRequested: win.closeStremioSyncPanel()
    }

    TheatreRemovalDialog {
        id: theatreRemoval
        objectName: "theatreRemovalOverlay"
        anchors.fill: dockScene
        z: 961
        syncState: typeof stremioSyncState !== "undefined" ? stremioSyncState : null
        actions: typeof StremioActions !== "undefined" ? StremioActions : null
        onAccepted: (message) => localLaunchToast.flash(message, false)
    }

    Loader {
        id: nativePlayerControls
        active: win.nativePlayerControlsAvailable && (win.playerOpen || playerLayer.active)
        sourceComponent: Window {
            transientParent: win
            flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint
            color: Qt.rgba(0, 0, 0, 1 / 255)
            title: qsTr("Colosseum player controls")
            x: win.x + (win.playerMini ? win.playerMiniRect.x : 0)
            y: win.y + (win.playerMini ? win.playerMiniRect.y : 0)
            // A monitor-sized translucent controls surface can be occluded by
            // D3D11 presentation. Keep a one-pixel inset on the controls only.
            width: win.playerMini ? win.playerMiniRect.width : Math.max(1, win.width - (Qt.platform.os === "windows" && win.width === win.screen?.width ? 1 : 0))
            height: win.playerMini ? win.playerMiniRect.height : win.height
            visible: win.nativePlayerControlsActive && win.playerOpen
                     && win.visible && win.visibility !== Window.Minimized
            onVisibleChanged: {
                if (visible && playerLayer.item) {
                    if (win.active)
                        requestActivate()
                    playerLayer.item.forceActiveFocus(Qt.OtherFocusReason)
                }
            }
            onClosing: event => {
                if (win.applicationQuitReady)
                    return
                event.accepted = false
                win.requestApplicationQuit()
            }
        }
    }

    // The window mpv draws into. A child of the shell, so it can shrink to the small player;
    // mpv always fills whichever window it was given.
    WindowContainer {
        // Always there (one pixel, off screen, while idle): mpv needs the window to exist
        // when the player page loads, and a window made on demand arrives a frame too late.
        readonly property bool playing: win.playerOpen && win.nativePlayerControlsActive
        visible: win.nativePlayerControlsAvailable && Qt.platform.os === "windows"
        x: !playing ? -1 : win.playerMini ? win.playerMiniRect.x : 0
        y: !playing ? -1 : win.playerMini ? win.playerMiniRect.y : 0
        width: !playing ? 1 : win.playerMini ? win.playerMiniRect.width : win.width
        height: !playing ? 1 : win.playerMini ? win.playerMiniRect.height : win.height
        window: Window {
            id: playerVideoHost
            flags: Qt.FramelessWindowHint
            color: "black"
        }
    }

    // ---- video player layer: above every detail/series layer (mpv under house glass) ----
    Loader {
        id: playerLayer
        // Desktop native video uses the separate controls window. Android surface playback
        // moves the live page out of the retained scene via onNativeVideoPresentingChanged.
        parent: win.nativePlayerControlsActive && nativePlayerControls.status === Loader.Ready
                ? nativePlayerControls.item.contentItem : dockScene
        objectName: "playerPageLoader"
        // On the native path the controls window is already card-sized.
        readonly property bool carded: win.playerMini && !win.nativePlayerControlsActive
        x: carded ? win.playerMiniRect.x : 0
        y: carded ? win.playerMiniRect.y : 0
        width: carded ? win.playerMiniRect.width : (parent ? parent.width : 0)
        height: carded ? win.playerMiniRect.height : (parent ? parent.height : 0)
        z: 60
        active: false
        property bool presentationReady: false
        // Let the native path opt in before Qt can allocate an embedded framebuffer.
        visible: win.playerOpen && (!win.nativePlayerControlsAvailable || presentationReady)
        // Spread first construction across event-loop turns. After the first load this Loader stays
        // active forever, preserving the existing warm player/minimize behavior and avoiding churn.
        // Except on the native path: a page built over several frames gets drawn before it
        // can opt in, and mpv will not move to its own window after that.
        asynchronous: !win.nativePlayerControlsAvailable
        // The ONE production line that selects the backend. Player2Page.qml deliberately exposes the
        // same interface as PlayerPage.qml, so every playerLayer.item.* call site below stays as-is.
        source: win.usePlayer2 ? "player2host/Player2Page.qml" : "PlayerPage.qml"
        onStatusChanged: {
            if (status !== Loader.Ready) {
                presentationReady = false
                win.nativePlayerControlsActive = false
            }
            if (status === Loader.Error)
                console.error("[player] page load failed; pending playback retained for retry")
        }
        onLoaded: {
            if (win.nativePlayerControlsAvailable && nativePlayerControls.status === Loader.Ready
                    && item.enableNativeVideo)
                win.nativePlayerControlsActive = item.enableNativeVideo(Qt.platform.os === "windows" ? playerVideoHost : win)
            presentationReady = true
            // Say which engine is driving, every time the player opens. Without this, telling the two
            // apart means reading process paths after the fact - which is exactly what happened on the
            // first swap attempt (2026-07-25).
            console.log("[player] backend = " + (win.usePlayer2 ? "PLAYER 2" : "mpv (player 1)")
                        + "  (booted=" + Player2Available + ")")
            item.backdrop = wall
            if (item.miniRequested) {
                item.shellWindow = win
                item.pipMode = Qt.binding(() => win.playerMini)
                item.miniRequested.connect(function() { win.playerMiniShift = Qt.point(0, 0); win.playerMini = true })
                item.miniExpandRequested.connect(function() { win.playerMini = false })
                item.miniDragged.connect(function(dx, dy) {
                    // Stop at the edges, so the next drag moves the card straight away.
                    const r = win.playerMiniRect, at = win.playerMiniShift
                    win.playerMiniShift = Qt.point(
                        at.x + Math.max(-r.x, Math.min(win.width - r.width - r.x, dx)),
                        at.y + Math.max(-r.y, Math.min(win.height - r.height - r.y, dy)))
                })
            }
            if (item.playbackRequested)
                item.playbackRequested.connect(function() { win.claimAudio("theatre") })
            item.backRequested.connect(win.minimizePlayer)
            if (item.manualSourceRequested)
                item.manualSourceRequested.connect(win.chooseSmartPickSourceManually)
            item.minimizeRequested.connect(win.minimizePlayer)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(win.closePlayerSession)
            // Player-2-only seams; absent on the mpv page, hence the guards. Log only: there is
            // no backend to swap to in this boot, so the page itself shows the failure.
            if (item.backendFallback)
                item.backendFallback.connect(function(reason) {
                    console.warn("[player2] declined/failed before first frame: " + reason)
                })
            if (item.backendRestartRequired)
                item.backendRestartRequired.connect(function(reason) {
                    console.warn("[player2] failed after first frame: " + reason)
                })
            // Do not start media from the Loader's own completion event. Yield one turn so Qt can
            // present the newly-created player/loading face before mpv/file-open work begins.
            Qt.callLater(win.flushPendingPlayerOpen)
        }
    }

    PlayerLoadFailure {
        anchors.fill: dockScene
        z: 61
        visible: win.playerOpen && playerLayer.status === Loader.Error
        onRetryRequested: win.retryPlayerLayerLoading()
        onBackRequested: win.minimizePlayer()
    }

    // ---- book detail layer: Biblio's OWN dust-jacket page over the world (above series) ----
    Loader {
        id: bookLayer
        parent: dockScene
        objectName: "biblioBookRouteState"
        enabled: !audiobookFlow.active
        anchors.fill: parent
        z: 53
        active: false
        visible: active
        property var dockPickReturn: null
        readonly property string dockPickAction: "book"
        readonly property var dockPickFields: ["book"]
        onActiveChanged: if (!active) dockPickReturn = null
        onStatusChanged: if (status === Loader.Error) dockPickReturn = null
        property var book: ({})
        source: "BiblioBook.qml"
        onLoaded: {
            if (win.androidHost) phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.audioSessionRef = audioSession
            item.audiobookCatalog = audiobookFlow.catalog
            item.contentBottomInset = Qt.binding(() => win.androidHost ? win.browseBottomInset : taskbar.closedSize + taskbar.bottomGap + 12)
            item.volumeRequested.connect(function(volume) { bookLayer.book = BiblioApi.bookForRoute(volume) })
            item.openExtensionsRequested.connect(function() { win.openExtensionsPage("biblio") })
            item.audiobookBridge = Qt.binding(function() {
                audiobookFlow.downloadsRevision
                const catalogue = audiobookFlow.catalog
                if (catalogue) catalogue.revision
                return item ? AudiobookBridge.describe(catalogue, audiobookFlow.downloads, item.bookDetails) : null
            })
            item.audiobookBridgeRequested.connect(function(bridge) {
                win.openAudiobookBridge(bridge, bridge.recordingKey, null)
            })
            item.audiobookListenRequested.connect(function(request) { audiobookFlow.listenLive(request) })
            item.failedStreams = Qt.binding(() => audiobookFlow.failedStreams)
            item.audioCopies = Qt.binding(() => audiobookFlow.vaultCopiesFor(item?.audiobookBridge?.workId))
            item.audioCopyRequested.connect(function(copy) { audiobookFlow.openVaultListen(copy) })
            item.book = Qt.binding(function() { return bookLayer.book })
            item.backRequested.connect(win.closeBook)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.readAlongRequested.connect(function(ebook, key) { win.openReadAlong(ebook, key, true) })
            item.readRequested.connect(win.openBookSession)
            shellLayerFocus.enter(item)
        }
    }

    Connections {
        target: typeof Books !== "undefined" ? Books : null
        function onFinished(key, path) { ++win.ebookDownloadRevision }
        function onRemoved(key) { ++win.ebookDownloadRevision }
    }

    Connections {
        target: typeof BookTorrents !== "undefined" ? BookTorrents : null
        function onFinished(key, path) { ++win.ebookDownloadRevision }
        function onRemoved(key) { ++win.ebookDownloadRevision }
    }

    AudiobookFlow {
        id: audiobookFlow
        parent: dockScene
        objectName: "audiobookFlow"
        shellFocus: shellLayerFocus
        anchors.fill: parent
        z: replacingDownload ? 57 : 54 // Above ebook detail (53), below Downloads (56) during browsing.
        backdrop: wall
        androidHost: win.androidHost
        dockClearance: win.androidHost ? win.browseBottomInset : taskbar.contentBottomInset
        session: audioSession
        onTitleMatchRequested: (book) => win.resolveBiblioTitle(book, true, null)
        ebookLibrary: {
            win.ebookDownloadRevision
            let rows = typeof Books !== "undefined" ? Array.prototype.slice.call(Books.downloadedBooks()) : []
            if (typeof BookTorrents !== "undefined" && BookTorrents.downloadedBooks)
                rows = rows.concat(Array.prototype.slice.call(BookTorrents.downloadedBooks()))
            if (bookLayer.item && bookLayer.item.localPath)
                rows.push(Object.assign({}, bookLayer.book, { path: bookLayer.item.localPath }))
            return rows
        }
        onReplacingDownloadChanged: {
            if (!replacingDownload && downloadsLayer.active && downloadsLayer.item)
                downloadsLayer.item.forceActiveFocus()
        }
        onOpenExtensionsRequested: win.openExtensionsPage("biblio")
        openPlayerWindow: (route, book, jump, direct) => win.openListenWindow(route, book, jump, direct)
        onParkPlayer: if (Sessions.get(Sessions.activeId).contentKind === "audiobook") win.parkSession()
        onClosePlayer: win.closeListenWindow()
        onReadRequested: (path, book) => win.openBookSession(path, book)
        onReadAlongRequested: (ebook, key) => win.openReadAlong(ebook, key)
        onReturnToVaultRequested: win.returnToVault("audiobook")
        onMinimizeRequested: win.minimizeShell()
        onFullscreenRequested: win.toggleFullscreenShell()
        onQuitRequested: win.requestApplicationQuit()
    }

    // ---- the ONE audiobook engine (read-along), hoisted at the window root (never in a
    // Loader). The Biblio listening page and the reader's transport share this session. ----
    AudiobookSession {
        id: audioSession
        objectName: "vinylHandoffAudiobook"
        onPlaybackRequested: win.claimAudio("audiobook")
    }

    EssentialInstallDialog {
        id: essentialInstallDialog
        // The Overlay is a sibling of the application scene. Sampling dockScene
        // keeps the glass grounded in the current page, outside the dialog itself.
        backdrop: dockScene
    }

    function requestEssentialInstall(id, owner, resume) {
        const generation = win.namedCollectionsProfileGeneration
        return essentialInstallDialog.ask(id, owner, function() {
            if (generation === win.namedCollectionsProfileGeneration && resume) resume()
        })
    }

    Connections {
        target: win.vinylWorld ? win.vinylWorld.session : null
        ignoreUnknownSignals: true
        function onResolverInstallationRequired() {
            const session = win.vinylWorld ? win.vinylWorld.session : null
            if (!win.vinylProfileActive || !session || !session.activeQueueRow) return
            const occurrence = session.readingContextKey
            const audioFailed = session.sourceState === "error"
            win.requestEssentialInstall("colosseum.vinyl.ytdlp", win.contentItem, function() {
                if (!win.vinylProfileActive || win.vinylWorld.session !== session
                        || session.readingContextKey !== occurrence) return
                if (audioFailed && session.sourceState === "error") session.retry()
                else if (!audioFailed && session.videoError.length) session.toggleVideo()
            })
        }
        function onAudioResumeRequested() { win.claimAudio("vinyl") }
        function onIdentityDecisionRequested(ceremony) {
            if (!win.vinylProfileActive) return
            win.pendingIdentityRoute = Object.assign({}, ceremony, {vinylImport:true})
            identityCeremonyDialog.ceremony = ceremony
            identityCeremonyDialog.open()
        }
    }
    Connections {
        target: typeof VinylLocalSource !== "undefined" ? VinylLocalSource : null
        function onProfileLeaving() {
            win.pendingVaultMusic = null
            vaultMusicOpenTimeout.stop()
            win.returnToVault("vinyl")
            if (essentialInstallDialog.request?.addon.id === "colosseum.vinyl.ytdlp")
                essentialInstallDialog.close()
            if (win.pendingIdentityRoute && win.pendingIdentityRoute.vinylImport) win.cancelPendingIdentityCeremony()
            win.leaveVinylProfile()
        }
        function onProfileEntered() { win.vinylProfileActive = true }
    }

    Loader {
        id: bookReaderLayer
        parent: dockScene
        anchors.fill: parent
        z: 58
        active: false
        visible: active
        onActiveChanged: {
            if (!active) {
                win.dockPickAudiobookReturn = null
            }
        }
        onStatusChanged: if (status === Loader.Error) win.dockPickAudiobookReturn = null
        property string bookPath: ""
        property var bookMeta: ({})
        // Biblio PDFs read in the comic reader (Agent 1, 2026-12-16, Hemanth's call): fixed pages
        // with page fit, spreads and the filmstrip. Same
        // slot, same verbs, so sessions/minimize/Escape/TV focus are untouched.
        readonly property bool pdfBook: (bookPath.startsWith("content://") && bookMeta?.format === "pdf") || /\.pdf([?#].*)?$/i.test(bookPath)
        // A format switch reloads the slot, and onLoaded opens the book; the caller that set
        // bookPath must not open it a second time in the same turn.
        property string freshLoadPath: ""
        function reuses(path) {
            if (!active || !item) return false
            if (freshLoadPath.length && freshLoadPath === path) { freshLoadPath = ""; return false }
            return true
        }
        source: pdfBook ? "comicreader/BiblioPdfReader.qml" : "reader2/ReaderShell.qml"
        onLoaded: {
            bookReaderLayer.freshLoadPath = bookReaderLayer.bookPath
            Qt.callLater(function() { bookReaderLayer.freshLoadPath = "" })
            item.audioSession = audioSession   // the ONE shared audiobook engine → read-along Audio tab
            item.bookMeta = bookReaderLayer.bookMeta   // catalog identity → the pairing self-heal
            if (item.switchReaderWindow !== undefined) item.switchReaderWindow = function(key) {
                const meta = Object.assign({}, bookReaderLayer.bookMeta)
                meta.resume = Object.assign({}, meta.resume, {readOnly: !key, readAlongKey: key})
                win.openBookSession(bookReaderLayer.bookPath, meta)
            }
            item.openBook(bookReaderLayer.bookPath, bookReaderLayer.bookMeta.resume?.readAlongKey || "")
            shellLayerFocus.enter(item)
            item.closed.connect(win.closeBookReaderSession)
            item.minimized.connect(win.minimizeBookReader)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
        }
    }

    // ---- Vault standalone comic reader: a single loose CBZ opened from the Vault, with the
    // injected VaultPageStore — no series page behind it (execution plan Slice 8). ----
    Loader {
        id: vaultComicLayer
        parent: dockScene
        anchors.fill: parent
        z: 57
        active: false
        visible: active
        property string archivePath: ""
        property string vaultId: ""
        property string title: "Comic"
        source: "comicreader/VaultComicReader.qml"
        onLoaded: {
            // archivePath opens the reader synchronously. Supply its progress key
            // first so the first load can restore the saved page.
            item.vaultId = vaultComicLayer.vaultId
            item.title = vaultComicLayer.title
            item.archivePath = vaultComicLayer.archivePath
            item.minimizeRequested.connect(win.minimizeVaultComic)
            item.closeRequested.connect(win.closeVaultComic)
            item.backRequested.connect(win.closeVaultComic)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
        }
    }

    // (The standalone audiobook player layer is retired — 2026-07-18, Hemanth: the reader
    // IS the audiobook player. AudiobookSession above stays: it is the ENGINE the reader's
    // HUD transport and Audio tab drive.)

    // ---- generic world search layer: Tankoban + Theatre (SearchSurface + their own source) ----
    Loader {
        id: worldSearchLayer
        parent: dockScene
        anchors.fill: parent
        z: 51
        active: false
        visible: active
        property string searchMode: ""
        property string placeholder: "Search…"
        source: "SearchSurface.qml"
        onLoaded: {
            item.backdrop = wall
            item.searchMode = worldSearchLayer.searchMode
            item.placeholder = worldSearchLayer.placeholder
            item.showExplicit = Qt.binding(() => contentPreferences.showExplicit)
            item.unifiedLayout = true
            item.bottomInset = Qt.binding(() => win.androidHost ? win.browseBottomInset : taskbar.closedSize + taskbar.bottomGap + 12)
            item.backRequested.connect(win.closeWorldSearch)
            item.itemRequested.connect(win.routeWorldSearchItem)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            shellLayerFocus.enter(item)
        }
    }

    // ---- Biblio search remains mounted beneath either detail so Back returns to the results. ----
    Loader {
        id: searchLayer
        parent: dockScene
        anchors.fill: parent
        z: 51
        active: false
        visible: active
        enabled: !audiobookFlow.active && !bookLayer.active
        source: "BiblioSearch.qml"
        onLoaded: {
            item.backdrop = wall
            item.androidHost = win.androidHost
            item.audiobookCatalog = audiobookFlow.catalog
            item.bottomInset = Qt.binding(() => win.androidHost ? win.browseBottomInset : taskbar.closedSize + taskbar.bottomGap + 12)
            item.inventoryRevision = Qt.binding(() => win.ebookDownloadRevision + audiobookFlow.downloadsRevision)
            item.backRequested.connect(win.closeSearch)
            item.bookRequested.connect(win.openBook)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            shellLayerFocus.enter(item)
        }
    }

    // ---- Biblio series detail layer: opened from a SERIES card (above search, below the book detail) ----
    // ---- session switch glue: capture the outgoing surface, tear it down, build + restore the next ----
    Connections {
        target: Sessions
        function onActiveChanged(prevId, nextId) {
            if (prevId && win.lanistaPlaybackStoreId === prevId)
                win.lanistaPlaybackStoreId = ""
            if (win.dockPickAudiobookReturn && win.dockPickAudiobookReturn.sessionId === prevId)
                win.dockPickAudiobookReturn = null
            var prev = Sessions.get(prevId)
            if (prev && prev.id) {
                Sessions.saveState(prevId, win.captureSession(prev))
                // Vinyl playback belongs to the kept-alive world, even while another session has focus.
                if (prev.contentKind !== "music") win.teardownSession(prev)
            }
            var next = Sessions.get(nextId)
            // An accepted Close removes the record before activeChanged.
            // There is then no outgoing session for teardownSession to see.
            if (prevId && win.activeBrowserSessionId === prevId && !prev?.id
                    && !win.feriaTvPreview && next?.contentKind !== "browser")
                feriaLayer.open = false
            if (next && next.id) win.activateSession(next)
            else {
                // no next session: land on the world behind (Windows-like), not always home
                if (win.activeBrowserSessionId === prevId && win.browserReturnToFeria
                        && !win.parkingBrowserForWorld && feriaLayer.item) {
                    feriaLayer.item.restoreBrowserWorld()
                    feriaLayer.open = true
                    currentSurface = "Feria"
                } else currentSurface = worldStack.current || "Home"
                win.activeBrowserSessionId = ""
                refreshWallpaper()
                // a MINIMIZE (record kept, nothing became active): pop the taskbar out so the
                // user sees where the session went; it pulls back after 15 idle seconds.
                if (prevId && Sessions.get(prevId).id) taskbar.reveal()
            }
        }
    }

    // ---- Downloads page: unified local-media vault, entered from the taskbar ----
    Loader {
        id: downloadsLayer
        parent: dockScene
        objectName: "downloadsLayer"
        anchors.fill: parent
        anchors.leftMargin: win.wideWorldNavigationLeftInset
        z: 56     // taskbar full-page: ABOVE every browsing/detail page (universe 52, series/book 53)
                  // so clicking Downloads always lands on top — below only the immersive surfaces
                  // (book reader 58, player 60). Was 52: any detail page silently covered it.
        active: false
        visible: active && !audiobookFlow.replacingDownload
        onActiveChanged: if (!active && audiobookFlow.replacingDownload) audiobookFlow.back()
        // DownloadsPage is a large, taskbar-only surface. Spread component creation across
        // frames so opening the download ledger does not synchronously block the world underneath.
        // The route handlers only touch the item from onLoaded, after construction completes.
        asynchronous: true
        source: "DownloadsPage.qml"
        onLoaded: {
            phoneShell.attachHostedItem(item)
            item.backdrop = wall
            item.backRequested.connect(win.closeDownloadsPage)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            item.detailRequested.connect(function(entry, row) {
                if (entry.world === "biblio") {
                    const book = {title:entry.title, author:row.author || "", cover:entry.cover}
                    if (typeof win.openBookCopies === "function") return win.openBookCopies(book,row)
                    win.closeDownloadsPage(false)
                    return win.openBook(book)
                }
                win.closeDownloadsPage(false)
                if (row.packRole) {
                    win.openPackSeries({seriesId:row.seriesId, seriesTitle:row.seriesTitle})
                } else win.detailContinue(entry)
            })
            item.openRequested.connect(win.routeDownloadItem)
            item.redownloadRequested.connect(function(downloadItem) {
                var result = LocalDownloads.redownload(downloadItem);
                item.finishMutation(result, "This file could not be queued again.");
            })
            item.openWorldRequested.connect(win.routeDownloadWorld)
            item.openVinylAlbumRequested.connect(win.routeDownloadVinylAlbum)
            item.openVinylTrackRequested.connect(win.routeDownloadVinylTrack)
            item.playArrivingRequested.connect(win.routeArrivingPlay)
            item.listenAudiobookRequested.connect(win.routeDownloadListen)
            item.openAudiobookRequested.connect(win.routeDownloadedAudiobook)
            item.replaceAudiobookRequested.connect(function(key, attempt) {
                if (!audiobookFlow.openReplacement(key, attempt)) {
                    item.abRefresh()
                    item.mutationMessage = qsTr("This stalled download is no longer available.")
                }
            })
            shellLayerFocus.enter(item)
        }
    }

    Loader {
        id: vaultLayer
        parent: dockScene
        objectName: "vaultLayer"
        anchors.fill: parent
        z: 56
        active: false
        property var returnContext: null
        readonly property bool open: active && !returnContext
        readonly property bool showingFolderScan: open && typeof VaultLibrary !== "undefined" && !!VaultLibrary.folderScan.root
        visible: open && status === Loader.Ready && !win.immersiveSurfaceOpen
        onActiveChanged: if (!active) returnContext = null
        onReturnContextChanged: {
            if ((!returnContext || returnContext.destination !== "vinyl")
                    && win.vinylWorld && win.vinylWorld.vaultMusicRoute)
                win.vinylWorld.externalDetailReturnDepth = -1
        }
        // VaultPage is a large, taskbar-only surface. Spread component creation across
        // frames so opening the folder door does not synchronously block the world underneath.
        // The open/close paths tolerate item being null until onLoaded (see vaultBack()).
        asynchronous: true
        source: "VaultLibraryPage.qml"
        onLoaded: {
            item.backdrop = wall
            item.musicCatalogueSource = Qt.binding(function() {
                return win.vinylEnabled && win.vinylProfileActive && typeof VinylCatalogueSource !== "undefined"
                    ? VinylCatalogueSource : null
            })
            item.desktopDockInset = Qt.binding(function() {
                return win.androidHost && !win.desktopPresentation ? win.browseBottomInset : taskbar.contentBottomInset
            })
            item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            item.backRequested.connect(win.closeVaultPage)
            item.addFolderRequested.connect(function() {
                if (phoneShell.nativeAndroid || (win.androidHost && !win.phonePreviewActive)) item.beginAndroidAddFolder()
                else item.desktopChoosing = true
            })
            item.folderChosen.connect(path => { vaultState.lastAddedFolder = path })
            if (item.openMediaRequested)                      // Slice 14: folder-view row / preview door → the shared LocalLaunch open path
                item.openMediaRequested.connect(function(path) {
                    win.pendingVaultMusic = null
                    vaultMusicOpenTimeout.stop()
                    win.openLocalMedia([path])
                })
            item.viewWorldRequested.connect(win.openVaultIdentity)
            item.connectServerRequested.connect(function() { win.openVaultServerConnections() })
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            win.finishNamedCollectionVaultOpen()
            shellLayerFocus.enter(item)
        }
    }

    Connections {
        target: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
        function onTheatreCatalogueRequested(imdb) {
            TheatreApi.loadMeta("series", imdb, function(meta) {
                VaultLibrary.receiveTheatreCatalogue(imdb, meta && meta.id === imdb ? (meta.videos || []) : [])
            })
        }
    }

    // Slice 15: the live-shelf watcher defers its upserts while an immersive surface
    // (player/reader) is open — "no watcher activity during playback beyond the debounce
    // accumulating" (behavior to preserve). The gate is C++ state (VaultLibrary.immersive);
    // QML only reports the surface fact. Null-target Binding is a no-op in tests.
    Binding {
        target: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
        property: "immersive"
        value: win.immersiveSurfaceOpen
    }

    Connections {
        target: typeof Extensions !== "undefined" ? Extensions : null
        function onChanged() {
            TheatreApi.setExtensions(Extensions.installed())
            Subtitles.setExtensions(Extensions.installed())
            win.installedExtensions = Extensions.installed()
        }
    }

    // Task 9: re-push the global Explicit Content preference into TheatreApi whenever it
    // changes, so the boot-time marquee rows that read the module flag (not a Qt.binding)
    // pick up the new value on their next fetch. The page-bound properties re-evaluate on
    // their own (Qt.binding); this covers the .pragma-library side.
    Connections {
        target: contentPreferences
        function onChanged() { TheatreApi.setShowExplicit(contentPreferences.showExplicit) }
    }

    Loader {
        id: universeTrailer
        parent: dockScene
        objectName: "universeTrailerLoader"
        anchors.fill: parent
        // over the taskbar and the Vinyl bar: the trailer owns the screen until Back
        z: 950
        active: false
        property string title: ""
        property var invoker: null
        property var request: null
        property var playbackWorld: null
        readonly property var playbackSession: playbackWorld ? playbackWorld.session : null
        onLoaded: {
            item.takeKeyboardFocus()
            Qt.callLater(win.startPendingUniverseTrailer)
        }
        onStatusChanged: if (status === Loader.Error) reportFailure(qsTr("Trailer unavailable."))

        function reportFailure(message) {
            const trailer = request
            Qt.callLater(function() { win.failUniverseTrailer(message, trailer) })
        }
        function dismissAfterPlaybackSignal(resumePlayback) {
            const trailer = request
            if (trailer) Qt.callLater(function() { win.closeUniverseTrailer(resumePlayback, trailer) })
        }
        // A newly built Vinyl world must finish wiring playback and profile handlers first.
        Connections {
            target: win
            function onVinylWorldChanged() { Qt.callLater(win.startPendingUniverseTrailer) }
        }
        Connections {
            target: win.vinylWorld
            ignoreUnknownSignals: true
            function onCanEnterVinylChanged() { Qt.callLater(win.startPendingUniverseTrailer) }
        }
        Connections {
            target: universeTrailer.playbackSession
            function onSourceStateChanged() {
                if (!target.ephemeralTrailer) return
                if (target.sourceState === "error")
                    universeTrailer.reportFailure(qsTr("Trailer could not be played."))
                else if (target.sourceState === "ended")
                    universeTrailer.dismissAfterPlaybackSignal(true)
            }
            function onVideoErrorChanged() {
                if (target.ephemeralTrailer && target.videoError)
                    universeTrailer.reportFailure(qsTr("Trailer could not be played."))
            }
            function onEphemeralTrailerChanged() {
                if (!target.ephemeralTrailer) universeTrailer.dismissAfterPlaybackSignal(false)
            }
        }
        // Bound the wait for the hidden Vinyl world and Android video startup.
        Timer {
            interval: 20000
            running: universeTrailer.active && (!universeTrailer.playbackSession
                || (win.androidHost && !(universeTrailer.playbackSession.loaded
                                         && universeTrailer.playbackSession.videoShown)))
            onTriggered: win.failUniverseTrailer(qsTr("Trailer timed out."), universeTrailer.request)
        }
        sourceComponent: UniverseTrailerLayer {
            session: universeTrailer.playbackSession
            title: universeTrailer.title
            onDismissed: universeTrailer.dismissAfterPlaybackSignal(true)
        }
    }

    UniverseOpenTransition {
        id: universeOpening
        parent: dockScene
    }
    UniverseOpeningIndicator {
        objectName: "universeOpeningFallback"
        parent: dockScene
        z: 53
        visible: universeOpening.active && !universeOpening.inline
        anchors.horizontalCenter: parent.horizontalCenter
        y: topbar.y + topbar.height + 24
        width: Math.min(parent.width - 36, 320)
        height: 36
        universeName: universeOpening.universeName
        bindingTint: UniverseCanon.configFor(universeOpening.universeName)?.c1 || "#45404b"
        failed: universeOpening.failed
        reducedMotion: win.reducedMotion
    }

    // ---- Universes: extension-backed bespoke pages + generic fallback ----
    Loader {
        id: universeLayer
        parent: dockScene
        objectName: "universeLayer"
        opacity: homeUniverses.tributeOpening ? 0 : 1
        anchors.fill: parent
        z: 52
        active: false
        // Native pages take their Universe name at construction, so they show only once ready.
        readonly property bool nativePage: templatePage === "wizarding" || templatePage === "animeUniverse"
        visible: active && !parkedForVinyl && (!nativePage || status === Loader.Ready)
            && (!openingTicket || (openingTicket === universeOpening.ticket && (!plain || !!item?.payload)))
        readonly property bool endCreditsVisible: visible && status === Loader.Ready && !!item
            && item["endCreditsVisible"] === true
            && !collectionsPanel.showing && !theatreSeriesLayer.visible && !bookLayer.visible
            && !audiobookFlow.visible && !downloadsLayer.visible && !vaultLayer.visible && !feriaLayer.visible
            && !extensionsLayer.visible && !syncCenterLayer.visible && !historyStatsLayer.visible
            && !yourFeriaLayer.visible && !updateLayer.visible && !developerToolsLayer.visible
        property var dockPickReturn: null
        readonly property string dockPickAction: "universe"
        readonly property var dockPickFields: ["extensionId", "universeName", "templatePage", "plain"]
        property bool returnToExtensions: false
        property bool parkedForVinyl: false
        property string vinylOrigin: ""
        property Item homeReturnFocus: null
        property int openingTicket: 0
        onActiveChanged: if (!active) {
            if (openingTicket) universeOpening.cancel(openingTicket)
            openingTicket = 0
            dockPickReturn = null
            returnToExtensions = false
            homeReturnFocus = null
            if (parkedForVinyl && win.vinylWorld) win.vinylWorld.externalDetailReturnDepth = -1
            parkedForVinyl = false
        }
        onStatusChanged: if (status === Loader.Error) {
            dockPickReturn = null
            if (openingTicket) universeOpening.fail(openingTicket)
        }
        asynchronous: true
        property string extensionId: ""
        property string universeName: ""
        // An archived universe on a shared template (Arc 58) is opened by NAME, not by an
        // installed extension: "saga" | "eras" | "studio" | "anime", empty for extensions.
        property string templatePage: ""
        // An installed universe has two faces (Arc 58): its hand-made TRIBUTE page, and — when
        // it ships a payload — the plain standard page the Universes world's banner opens.
        property bool plain: false
        readonly property string bespokeId: plain ? "" : extensionId
        readonly property var templateSources: ({ "saga": "SagaUniversePage.qml", "shelves": "ShelvesUniversePage.qml",
                                                  "wizarding": "WizardingWorldPage.qml",
                                                  "animeUniverse": "AnimeUniversePage.qml" })
        readonly property url routeSource: templatePage.length ? (templateSources[templatePage] || "SagaUniversePage.qml")
              : bespokeId === "com.colosseum.universe.dexter"
                ? "DexterTributePage.qml"
              : bespokeId === "com.colosseum.universe.marvel"
                ? "MarvelTributePage.qml"
              : bespokeId === "com.colosseum.universe.dcau"
                ? "DCAUUniversePage.qml"
                : (bespokeId === "com.colosseum.universe.starwars"
                   ? "GalaxyUniversePage.qml"
                   : (bespokeId === "com.colosseum.universe.onepiece"
                      ? "OnePieceUniversePage.qml"
                      : (bespokeId === "com.colosseum.universe.cosmere"
                         ? "CosmereUniversePage.qml"
                         : "UniverseExtensionPage.qml")))
        function loadRoute() {
            if (templatePage === "wizarding" || templatePage === "animeUniverse")
                setSource(routeSource, { universeName: universeName })
            else source = routeSource
        }
        Component.onCompleted: loadRoute()
        onRouteSourceChanged: loadRoute()
        onUniverseNameChanged: {
            if (!nativePage) return
            if (status === Loader.Ready && item) item.universeName = universeName
            else loadRoute()
        }
        Connections {
            target: universeLayer.status === Loader.Ready && universeLayer.plain ? universeLayer.item : null
            function onPayloadSettledChanged() {
                if (!universeLayer.openingTicket || !universeLayer.item?.payloadSettled) return
                if (!universeLayer.item.payload) {
                    universeOpening.fail(universeLayer.openingTicket)
                    return
                }
                universeOpening.finish(universeLayer.openingTicket)
                universeLayer.openingTicket = 0
                if (!accountHost.visible && !taskbar.pickerShown && universeLayer.item.takeKeyboardFocus)
                    Qt.callLater(universeLayer.item.takeKeyboardFocus)
            }
        }
        onLoaded: {
            if (openingTicket && openingTicket !== universeOpening.ticket) return
            if (openingTicket && !plain) {
                universeOpening.finish(openingTicket)
                openingTicket = 0
            }
            if (win.androidHost)
                phoneShell.attachHostedItem(item)
            if (universeLayer.templatePage.length) {
                // Template pages share one contract; a page simply lacks the signals it has no use for.
                item.backdrop = wall
                if (!universeLayer.nativePage) item.universeName = universeLayer.universeName
                item.backRequested.connect(win.closeUniverse)
                item.minimizeRequested.connect(win.minimizeShell)
                item.fullscreenRequested.connect(win.toggleFullscreenShell)
                item.closeRequested.connect(function() { win.requestApplicationQuit() })
                if (accountHost.visible) accountHost.focusReturnItem = item
                item.watchRequested.connect(win.openTheatreSeries)
                if (item.bookRequested) item.bookRequested.connect(win.openBook)
                if (item.audioRequested) {
                    item.musicAvailable = Qt.binding(function() { return win.vinylEnabled && win.vinylProfileActive })
                    if (universeLayer.nativePage)
                        item.audioRequested.connect(function(entry) { win.openUniverseAudio(entry, true) })
                    else item.audioRequested.connect(win.openUniverseAudio)
                }
                if (universeLayer.nativePage) {
                    item.trailerRequested.connect(win.openUniverseTrailer)
                    item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
                    if (item.sectionRailBottomInset !== undefined) {
                        item.sectionRailBottomInset = Qt.binding(function() {
                            return taskbar.visible ? taskbar.closedSize + taskbar.bottomGap : 0
                        })
                    }
                    if (!accountHost.visible && !taskbar.pickerShown)
                        Qt.callLater(item.takeKeyboardFocus)
                }
                if (item.comicsArchiveRequested) item.comicsArchiveRequested.connect(win.openUniverseComic)
                if (item.seriesRequested) item.seriesRequested.connect(win.openSeries)
                // an edition manga (e.g. the One Piece colour edition) arrives as a whole
                // entry — same router as the arc pages, its provider/seriesId profile intact
                if (item.seriesEntryRequested) item.seriesEntryRequested.connect(win.routeUniverseSeries)
                if (item.onePaceEditRequested) item.onePaceEditRequested.connect(win.openUniverseOnePace)
                if (item.continueResumeRequested) item.continueResumeRequested.connect(win.resumeContinue)
                if (item.continueDetailRequested) item.continueDetailRequested.connect(win.detailContinue)
                if (item.universeRequested) item.universeRequested.connect(win.openUniverseByName)
                return
            }
            item.extensionId = universeLayer.extensionId
            item.universeName = universeLayer.universeName
            if (universeLayer.bespokeId === "com.colosseum.universe.dcau" ||
                    universeLayer.bespokeId === "com.colosseum.universe.starwars" ||
                    universeLayer.bespokeId === "com.colosseum.universe.onepiece" ||
                    universeLayer.bespokeId === "com.colosseum.universe.dexter" ||
                    universeLayer.bespokeId === "com.colosseum.universe.marvel")
                item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            if (universeLayer.bespokeId === "com.colosseum.universe.onepiece")
                item.installedExtensions = Qt.binding(function() { return win.installedExtensions })
            item.backRequested.connect(win.closeUniverse)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            // If a dev/startup route loads a universe behind account onboarding, remember
            // that universe as the surface onboarding must return focus to when it closes.
            // Normal user navigation never opens a universe through the onboarding cover.
            if (accountHost.visible)
                accountHost.focusReturnItem = item
            else if (!openingTicket && !taskbar.pickerShown && item.takeKeyboardFocus)
                Qt.callLater(item.takeKeyboardFocus)
            // Works open ABOVE this overlay — series/theatre/western are z:53 (> this layer's 52),
            // book is z:53 — so a clicked work paints on top and the overlay stays loaded beneath.
            // Their Esc checks sit before closeUniverse, so back closes the work first, then the
            // universe. (Replaces an earlier close-on-click that broke back-nav to the universe.)
            if (universeLayer.bespokeId === "com.colosseum.universe.onepiece") {
                item.arcPageOpen = Qt.binding(function() { return onePieceArcLayer.active })
                item.arcRequested.connect(win.openOnePieceArc)
                item.mediaRequested.connect(win.openTheatreSeries)
            } else if (universeLayer.bespokeId === "com.colosseum.universe.cosmere") {
                // The Cognitive Atlas self-sources from CosmereApi; its only content signal
                // is a resolved Biblio book opening into the reader.
                item.bookRequested.connect(win.openBook)
            } else {
                item.watchRequested.connect(win.openTheatreSeries)
                if (universeLayer.bespokeId === "com.colosseum.universe.dcau") {
                    item.comicRequested.connect(win.openGcdSeries)
                    item.continueResumeRequested.connect(win.resumeContinue)
                    item.continueDetailRequested.connect(win.detailContinue)
                } else if (universeLayer.bespokeId === "com.colosseum.universe.marvel") {
                    // Infinity Gauntlet comics: a pinned GetComics post opens the comic page;
                    // an entry with no post resolves by title through the comics catalogue.
                    item.comicsArchiveRequested.connect(win.openUniverseComic)
                    item.comicTitleRequested.connect(win.openWestern)
                } else if (universeLayer.bespokeId !== "com.colosseum.universe.dexter") {
                    item.bookRequested.connect(win.openBook)
                    item.comicsArchiveRequested.connect(win.openUniverseComic)
                    item.seriesRequested.connect(win.routeUniverseSeries)
                }
            }
        }
    }

    Loader {
        id: onePieceArcLayer
        parent: dockScene
        anchors.fill: parent
        z: 52.5
        active: false
        visible: active
        asynchronous: true
        property var arcData: null
        sourceComponent: Component {
            OnePieceArcPage {
                arc: onePieceArcLayer.arcData
                extensionId: universeLayer.extensionId
                installedExtensions: win.installedExtensions
                reducedMotion: win.reducedMotion
            }
        }
        onLoaded: {
            item.backRequested.connect(win.closeOnePieceArc)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.watchRequested.connect(win.openTheatreSeries)
            item.seriesRequested.connect(win.routeUniverseSeries)
            item.onePaceRequested.connect(win.openOnePaceArc)
        }
    }

    // ---- Feria shares one browser deck across visits to the world. ----
    Loader {
        id: feriaLayer
        parent: dockScene
        objectName: "feriaLayer"
        anchors.fill: parent
        z: 58
        enabled: win.feriaRuntimeReady
        // Compile off the UI thread. Construct a complete object graph in
        // one turn. Incubating these live controls over multiple frames
        // crashed Qt 6.11.1 in the desktop startup probe.
        readonly property var prepared: win.feriaRuntimeReady && win.feriaAvailable && !win.feriaComingSoon
            ? Qt.createComponent("feria/FeriaWorld.qml", Component.Asynchronous, feriaLayer) : null
        property bool open: false
        readonly property bool opening: open && active && (!item || !feriaSessionDeck.item)
        readonly property bool awaitingBrowser: open && !win.feriaTvPreview && !win.activeBrowserSessionId.length
        property bool launchFailed: false
        readonly property bool unavailable: launchFailed || status === Loader.Error || feriaSessionDeck.status === Loader.Error
            || prepared?.status === Component.Error || feriaSessionDeck.prepared?.status === Component.Error
        readonly property bool covered: taskbar.open || yourFeriaLayer.active || accountCenter.visible
            || accountFlyout.visible || accountHost.visible || watchPartyJoinSheet.opened || openRecentPanel.visible
        property var waitingForFeria: null
        function deferFeriaAction(action, section) {
            if (!(opening || awaitingBrowser) || unavailable || win.applicationQuitPending) return
            if (typeof FeriaAccount === "undefined" || !FeriaAccount) {
                launchFailed = true
                return
            }
            waitingForFeria = {action, section, fromAccount: accountCenter.visible,
                               generation: FeriaAccount.browserGeneration}
            if (!opening) Qt.callLater(finishFeriaOpening)
        }
        function finishFeriaOpening() {
            if (opening) return
            const pending = waitingForFeria
            waitingForFeria = null
            if (!pending || !open || !item || !feriaSessionDeck.item || win.applicationQuitPending) return
            if (!FeriaAccount || pending.generation !== FeriaAccount.browserGeneration) {
                if (awaitingBrowser) open = false
                return
            }
            if (pending.action === "account") {
                if (!pending.fromAccount || accountCenter.visible) win.openYourFeriaPage(pending.section)
            } else if (awaitingBrowser) {
                if (covered) { open = false; return }
                const opened = item.requestBrowser(pending.action)
                // Ctrl+N and a restored desktop-only session have no embedded page.
                if (opened && awaitingBrowser) open = false
                else if (!opened && awaitingBrowser) launchFailed = true
            } else if (!covered && item.launchShortcuts) item.requestBrowser(pending.action)
        }
        onOpeningChanged: if (!opening && waitingForFeria) Qt.callLater(finishFeriaOpening)
        onCoveredChanged: if (covered && waitingForFeria && waitingForFeria.action !== "account") {
            waitingForFeria = null
            if (awaitingBrowser) open = false
        }
        onOpenChanged: {
            if (!open) {
                waitingForFeria = null
                launchFailed = false
            }
            if (open && !win.ensureFeriaRuntime()) {
                open = false
                return
            }
            if (!open && win.currentSurface === "Feria") {
                win.currentSurface = worldStack.current || "Home"
                win.refreshWallpaper()
            }
        }
        active: win.feriaAvailable && !win.feriaComingSoon && win.feriaRuntimeReady
            && (open || (win.feriaTvPreview && accountCenter.visible) || (Sessions.revision, Sessions.browsers().length > 0))
        visible: open && active && !opening && !awaitingBrowser
        // Set the route before construction so a first visit never builds the TV pages.
        readonly property bool canLoad: active && prepared?.status === Component.Ready
        onCanLoadChanged: {
            if (canLoad) setSource("feria/FeriaWorld.qml", {browserOnly: !win.feriaTvPreview, sharedAccount: true})
            else if (!active) source = ""
        }
        Binding {
            target: feriaLayer.item
            property: "lifecycleActive"
            value: feriaLayer.open
            when: feriaLayer.item !== null
        }
        Binding {
            target: feriaLayer.item
            property: "browserDeck"
            // A Binding, not an onLoaded assignment: the deck Loader may complete after
            // this layer's item when a browser session restores at startup.
            value: feriaSessionDeck.item
        }
        Binding {
            target: feriaLayer.item
            property: "browserSuppressed"
            value: feriaLayer.covered
            when: feriaLayer.item !== null
        }
        onLoaded: {
            item.backdrop = wall
            item.browserOpenRequested.connect(function(descriptor, fresh, navigate, siteClickMs) {
                var id = feriaSessionDeck.open(descriptor, fresh, navigate, siteClickMs)
                if (!id.length) { item.setToast("Browser session is unavailable for this profile."); return }
                item.activateBrowserRecord(Sessions.get(id))
                if (navigate) Qt.callLater(function() {
                    if (Sessions.get(id).id) feriaSessionDeck.navigateSession(
                        id, descriptor.url, descriptor.position, descriptor.locator, descriptor.visitContext)
                })
            })
            item.browserParkRequested.connect(function(returnToFeria) {
                if (returnToFeria && win.feriaTvPreview) win.browserReturnToFeria = true
                Sessions.switchTo("")
            })
            item.browserCloseRequested.connect(win.closeSession)
            if (win.activeBrowserSessionId.length)
                item.activateBrowserRecord(Sessions.get(win.activeBrowserSessionId))
            item.mediumSelected.connect(win.openWorld)
            item.accountRequested.connect(function(tab) {
                yourFeriaLayer.open = false
                accountCenter.open("feria", item.keyboardTarget, "feria")
            })
            item.accountDestinationRequested.connect(function() {
                win.openFeriaPage()
                yourFeriaLayer.open = false
                accountCenter.close()
            })
            item.homeRequested.connect(win.closeFeriaPage)
            item.fullscreenClicked.connect(win.toggleFullscreenShell)
            item.minimizeClicked.connect(win.minimizeShell)
            item.powerClicked.connect(function() { win.requestApplicationQuit() })
            item.accountClicked.connect(function(anchorRight, anchorBottom) {
                accountFlyout.toggleAt(anchorRight, anchorBottom)
            })
            if (win.feriaTvPreview) Qt.callLater(win.restoreFeriaIfReady)
        }
    }
    Connections {
        target: typeof FeriaAccount !== "undefined" ? FeriaAccount : null
        function onProfileChanged() { win.feriaReturnSnapshot = null }
    }

    // Keep the shell responsive while the presentation and browser owners
    // are compiled and instantiated. Neither loader needs the other to start.
    Loader {
        id: feriaOpening
        objectName: "feriaOpening"
        parent: dockScene
        anchors.fill: parent
        z: 58
        active: feriaLayer.opening || feriaLayer.awaitingBrowser
        visible: active
        sourceComponent: Rectangle {
            id: opening
            color: theme.biblioWashTop
            readonly property bool acceptsKeys: visible && !feriaLayer.covered && !feriaLayer.unavailable
            Shortcut {
                sequences: ["Ctrl+T", "Ctrl+L"]
                enabled: opening.acceptsKeys
                autoRepeat: false
                onActivated: feriaLayer.deferFeriaAction("tab")
            }
            Shortcut {
                sequence: "Ctrl+N"
                enabled: opening.acceptsKeys
                autoRepeat: false
                onActivated: feriaLayer.deferFeriaAction("window")
            }
            Shortcut {
                sequence: "Ctrl+Shift+N"
                enabled: opening.acceptsKeys
                autoRepeat: false
                onActivated: feriaLayer.deferFeriaAction("private")
            }
            Shortcut {
                sequence: "Ctrl+Shift+T"
                enabled: opening.acceptsKeys
                autoRepeat: false
                onActivated: feriaLayer.deferFeriaAction("restore")
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }
            Column {
                anchors.centerIn: parent
                spacing: 16
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 52; height: 52
                    source: "../assets/icons/feria.svg"
                    sourceSize: Qt.size(104, 104)
                }
                Text {
                    objectName: "feriaOpeningStatus"
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: theme.fontSize(24)
                    text: feriaLayer.unavailable ? qsTr("Feria couldn’t open")
                        : feriaLayer.waitingForFeria?.action === "private" ? qsTr("Opening a private tab…")
                        : feriaLayer.waitingForFeria?.action === "account" ? qsTr("Opening your activity…")
                        : feriaLayer.waitingForFeria ? qsTr("Opening the browser…") : qsTr("Opening Feria…")
                    Accessible.role: Accessible.StatusBar
                    Accessible.name: text
                }
                AccountButton {
                    objectName: "feriaOpeningBack"
                    anchors.horizontalCenter: parent.horizontalCenter
                    variant: "link"
                    text: qsTr("Back")
                    onClicked: win.closeFeriaPage()
                }
            }
        }
    }
    // The deck is a string-source Loader so Android (no Feria, no QtWebEngine) never
    // parses FeriaSessionDeck.qml. Shell-side faces below stay null-safe while inactive.
    Loader {
        id: feriaSessionDeck
        parent: dockScene
        objectName: "feriaSessionDeckLoader"
        active: win.feriaAvailable && !win.feriaComingSoon && win.feriaRuntimeReady
        // Populate the same engine's component cache in the background.
        // setSource below still supplies all required properties up front.
        readonly property var prepared: active
            ? Qt.createComponent("feria/FeriaSessionDeck.qml", Component.Asynchronous, feriaSessionDeck) : null
        readonly property bool sourceReady: prepared?.status === Component.Ready
        // Required properties must exist during construction; onLoaded is too late.
        // Defer until the native enabledChanged handler has exposed Feria services.
        function loadBrowserDeck() {
            if (!active || item) return
            setSource("feria/FeriaSessionDeck.qml", {
                sessions: Sessions, accountStore: FeriaAccount, policy: FeriaBrowserPolicy
            })
        }
        onSourceReadyChanged: if (sourceReady) Qt.callLater(loadBrowserDeck)
        onActiveChanged: if (!active) source = ""
        Component.onCompleted: if (sourceReady) Qt.callLater(loadBrowserDeck)
        // Sit just under feriaLayer (58) so the overlay toolbar renders and hovers over the live page.
        z: 57.9
        readonly property rect viewport: feriaLayer.item ? feriaLayer.item.browserViewport
                                                        : Qt.rect(0, 160, win.width, win.height - 160)
        x: viewport.x; y: viewport.y; width: viewport.width; height: viewport.height
        // Forwarded faces for shell references (feriaConsentSurface geometry, session teardown).
        readonly property var activeEntry: item ? item.activeEntry : null
        readonly property var embeddedConsent: item ? item.embeddedConsent : false
        readonly property var embeddedDiagnostic: item ? item.embeddedDiagnostic : ""
        readonly property var entries: item ? item.entries : ({})
        function open(descriptor, fresh, navigate, siteClickMs) {
            if (!item) return ""
            return siteClickMs >= 0
                ? item.open(descriptor, fresh, navigate, true, siteClickMs)
                : item.open(descriptor, fresh, navigate)
        }
        function closeTab(id) { if (item) item.closeTab(id) }
        function restoreSession(id) { if (item) item.restoreSession(id) }
        function navigateSession(id, url, position, locator, ctx) { if (item) item.navigateSession(id, url, position, locator, ctx) }
        Binding {
            target: feriaSessionDeck.item
            property: "displayed"
            value: feriaLayer.visible && feriaLayer.item && feriaLayer.item.viewState === "host"
                && feriaLayer.item.hostSessionId.length > 0
        }
        Binding {
            target: feriaSessionDeck.item
            property: "suppressed"
            value: taskbar.open || yourFeriaLayer.active || accountCenter.visible || accountFlyout.visible
                || accountHost.visible || watchPartyJoinSheet.opened || openRecentPanel.visible
        }
        onLoaded: {
            item.fullSizeSurface = feriaFullSizeSurface
            item.applicationQuitPending = Qt.binding(function() { return win.applicationQuitPending })
            item.message.connect(function(id, text) {
                if (Sessions.activeId === id && feriaLayer.item) feriaLayer.item.setToast(text)
            })
            item.attachConsentSurface(feriaConsentSurface)
        }
    }

    // Connect to the lazy deck before a request starts quiescence (it may finish
    // synchronously when there are no browser sessions).
    Connections {
        target: feriaSessionDeck.item
        function onQuiesced() { win.completeApplicationQuit() }
        function onQuiescenceFailed(reason) { win.failApplicationQuit(reason) }
    }

    // Permanent hosts outlive the Feria Loader. Max moves the live page here;
    // the embedded world's geometry and anchors remain its saved restore point.
    Item {
        id: feriaFullSizeSurface
        parent: dockScene
        objectName: "feriaFullSizeSurface"
        anchors.fill: parent
        anchors.topMargin: feriaConsentSurface.height
        z: 58.75
        visible: false
    }
    Item {
        id: feriaConsentSurface
        parent: dockScene
        objectName: "feriaConsentSurface"
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: !feriaSessionDeck.activeEntry || !feriaSessionDeck.activeEntry.hostWindow
            ? (feriaSessionDeck.embeddedConsent || feriaSessionDeck.embeddedDiagnostic.length ? 100 : 0) : 0
        // Hidden Feria pages may ask while Theatre's z:60 player is open.
        // Keep shell consent above world surfaces and below the taskbar.
        z: 899
    }

    // ---- Extensions page: the store (Stremio-protocol addons), from the taskbar ----
    Loader {
        id: extensionsLayer
        parent: dockScene
        objectName: "extensionsLayer"
        anchors.fill: parent
        z: 58     // full-page cover
        active: false
        visible: active
        // The Extensions world: House, Essentials and the Store rows (live from stremio-addons.net).
        source: "ExtensionsStorePage.qml"
        onLoaded: {
            item.shellWallpaper = wall
            item.tributes = Qt.binding(function() { return win.installedUniverses })
            item.bottomInset = Qt.binding(function() {
                if (win.androidHost) return win.browseBottomInset + 12
                return taskbar.visible ? taskbar.closedSize + taskbar.bottomGap + 16 : 24
            })
            item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            item.tributeRequested.connect(function(tribute) {
                win.closeExtensionsPage(false)
                win.openTribute(tribute)
                universeLayer.returnToExtensions = true
            })
            item.catalogueWorldRequested.connect(function(world) {
                win.closeExtensionsPage(false)
                win.openWorld(world)
            })
            // Same global preference Discover/genres/search read — a live binding so
            // the registry follows the shell visibility policy.
            item.showExplicit = Qt.binding(function() { return contentPreferences.showExplicit })
            win.openPendingExtensionConfiguration()
            win.openPendingStreamExtensionSetup()
            win.openPendingPlaySourcesBrowse()
            win.openPendingVinylResolver()
            item.backRequested.connect(win.closeExtensionsPage)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.searchClicked.connect(win.openSearch)
            if (item.takeKeyboardFocus)
                Qt.callLater(item.takeKeyboardFocus)
        }
    }

    // ---- Sync Center: the approved tracker catalogue and profile-owned controls ----
    Loader {
        id: syncCenterLayer
        parent: dockScene
        objectName: "syncCenterLayer"
        anchors.fill: parent
        z: 58
        active: false
        visible: active
        source: "TrackerSyncCenterPage.qml"
        onLoaded: {
            item.backdrop = wall
            item.trackerModel = Qt.binding(function() {
                return (typeof TrackerSyncCenter !== "undefined") ? TrackerSyncCenter : null
            })
            item.stremioState = Qt.binding(function() {
                return (typeof stremioSyncState !== "undefined") ? stremioSyncState : null
            })
            item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            item.backRequested.connect(win.closeSyncCenterPage)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.mainSyncRequested.connect(win.openStremioSyncPanel)
            if (win.vaultServerConnectionsPending && item.openHomeServers) {
                item.openHomeServers()
                win.vaultServerConnectionsPending = false
            } else if (win.externalServiceCardsPending && item.openExternalServices) {
                item.openExternalServices()
                win.externalServiceCardsPending = false
            } else {
                item.takeKeyboardFocus()
            }
        }
    }

    Loader {
        id: historyStatsLayer
        parent: dockScene
        objectName: "historyStatsLayer"
        anchors.fill: parent
        z: 58
        active: false
        visible: active
        source: "HistoryHighlightsStatsPage.qml"
        onLoaded: {
            item.backdrop = wall
            item.feriaStatsPending = Qt.binding(function() {
                return win.feriaAvailable && win.feriaComingSoon
            })
            item.activityStore = Qt.binding(function() {
                return (typeof ProfileActivity !== "undefined") ? ProfileActivity : null
            })
            item.historyStore = Qt.binding(function() {
                return (typeof ProfileHistory !== "undefined") ? ProfileHistory : null
            })
            item.trackerModel = Qt.binding(function() {
                return (typeof TrackerSyncCenter !== "undefined") ? TrackerSyncCenter : null
            })
            item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            item.backRequested.connect(win.closeHistoryStatsPage)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            item.syncCenterRequested.connect(win.openSyncCenterPage)
            item.takeKeyboardFocus()
        }
    }

    // ---- Update page: the release chronicle, entered from the permanent taskbar item ----
    Loader {
        id: updateLayer
        parent: dockScene
        objectName: "updateLayer"
        anchors.fill: parent
        z: 58
        active: false
        visible: active
        source: "UpdatePage.qml"
        onLoaded: {
            item.backdrop = wall
            item.updates = typeof Updates !== "undefined" ? Updates : null
            item.shellHandlesBack = true
            item.reducedMotion = Qt.binding(function() { return win.reducedMotion })
            item.backRequested.connect(win.closeUpdatePage)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.closeRequested.connect(function() { win.requestApplicationQuit() })
            if (item.takeKeyboardFocus)
                Qt.callLater(item.takeKeyboardFocus)
        }
    }

    Loader {
        id: developerToolsLayer
        parent: dockScene
        anchors.fill: parent
        z: 58
        active: false
        visible: active
        sourceComponent: Component {
            DeveloperToolsPage {
                backdrop: wall
                screenshot: win.dockScreenshot
                videoRecorder: win.dockVideoRecorder
                bottomInset: taskbar.contentBottomInset
                onBackRequested: win.closeDeveloperToolsPage()
                onMinimizeRequested: win.minimizeShell()
                onFullscreenRequested: win.toggleFullscreenShell()
                onQuitRequested: win.requestApplicationQuit()
            }
        }
        onLoaded: item.takeKeyboardFocus()
    }

    Loader {
        id: feedbackLayer
        objectName: "feedbackLayer"
        anchors.fill: dockScene
        z: 950
        active: false
        visible: active && !win.nativeVideoPresenting
        property bool universeRequest: false
        property string homeFeedbackKind: ""
        readonly property bool requestForm: universeRequest || (homeFeedbackKind.length > 0 && homeFeedbackKind !== "support")
        property bool capturingBackdrop: false
        property int generation: 0
        property var backdrop: null
        sourceComponent: requestForm ? requestFormComponent : genericFeedbackComponent

        Component {
            id: requestFormComponent
            RequestFormOverlay {
                kind: feedbackLayer.universeRequest ? "universe" : feedbackLayer.homeFeedbackKind
                backdropUrl: feedbackLayer.backdrop ? feedbackLayer.backdrop.url : ""
                availableUniverses: feedbackLayer.universeRequest && win.feedbackInvoker
                                    ? win.feedbackInvoker.availableUniverses : []
                draftStore: requestDrafts
                onCloseRequested: win.closeFeedback()
            }
        }
        Component {
            id: genericFeedbackComponent
            FeedbackPanel {
                homeFeedbackKind: feedbackLayer.homeFeedbackKind
                onCloseRequested: win.closeFeedback()
                onMinimizeRequested: win.minimizeShell()
                onFullscreenRequested: win.toggleFullscreenShell()
                onQuitRequested: win.requestApplicationQuit()
            }
        }
    }

    // ---- download feedback (2026-07-18, Hemanth): clicking Download anywhere pops the
    //      taskbar out so the gold jobs badge is SEEN arriving — same auto-reveal (and same
    //      15s pull-back) as a minimize. Fires only when the live-job count GROWS (a finish
    //      or cancel never pops the bar). While a reader/player owns the screen the taskbar
    //      is suppressed, so the reveal is held and fires when the shell is back — unless
    //      every job already finished by then (no stale pop for nothing). ----
    property int lastActiveDownloads: 0
    property bool pendingDownloadReveal: false
    // ONE number for the badge AND the pop: every live download, whichever engine owns
    // it. Audiobooks ride their own engine (not LocalDownloads) — folding its activeCount
    // in here is what makes an audiobook download "behave the same way as any other
    // download" (Hemanth 2026-07-20: taskbar pops, gold chip counts it). Vinyl album
    // downloads (VinylAlbumTorrents) are folded in the same way (2026-11-29).
    readonly property int totalActiveDownloads:
        ((typeof LocalDownloads !== "undefined")
            ? (LocalDownloads.revision, Number(LocalDownloads.totals.active || 0)) : 0)
        + ((typeof Audiobooks !== "undefined") ? Audiobooks.activeCount : 0)
        + ((typeof VinylAlbumTorrents !== "undefined") ? VinylAlbumTorrents.activeCount : 0)
        + ((typeof Download !== "undefined") ? Number(Download.musicActiveCount || 0) : 0)
    onImmersiveSurfaceOpenChanged: {
        if (immersiveSurfaceOpen && continueKindFloor.running) win.cancelCatalogueRoute()
        ForegroundPriority.setImmersiveSurfaceOpen(win.immersiveSurfaceOpen)
        if (!immersiveSurfaceOpen && pendingDownloadReveal) {
            pendingDownloadReveal = false
            if (lastActiveDownloads > 0) taskbar.reveal()
        }
    }
    onTotalActiveDownloadsChanged: {
        var grew = totalActiveDownloads > lastActiveDownloads
        lastActiveDownloads = totalActiveDownloads
        if (!grew) return
        if (immersiveSurfaceOpen) { pendingDownloadReveal = true; return }
        taskbar.reveal()
    }

    // ---- the OS-shell taskbar: auto-hidden switcher over everything (under the boot splash) ----
    readonly property int theatreSourcesDockInset: taskbar.visible ? taskbar.closedSize + taskbar.bottomGap : 0

    readonly property bool desktopPickerUtilities: !win.androidHost && taskbar.visible && !!taskbar.pickerScene
    readonly property bool portraitPickerUtilities: win.narrowPortrait && taskbar.visible && !!taskbar.pickerScene
    readonly property bool portraitDockSearch: portraitPickerUtilities
        && (worldStack.current === "" || ["Tankoban", "Biblio", "Theatre", "Vinyl"].includes(worldStack.current))
    readonly property bool pickerDlnaAvailable: desktopPickerUtilities || portraitPickerUtilities
    readonly property Item portraitPickerTopBar: {
        if (!portraitPickerUtilities) return null
        if (worldStack.current === "") return topbar
        for (let i = 0; i < worldRepeater.count; ++i) {
            const loader = worldRepeater.itemAt(i)
            if (loader?.mode === worldStack.current)
                return loader.item?.shellTopBar ?? topbar
        }
        return topbar
    }
    readonly property var portraitNavigationShortcuts: portraitPickerUtilities ? [
        {
            key: "index", title: qsTr("Index"), icon: "book-library.svg",
            available: portraitPickerTopBar?.indexInPicker === true, utility: true,
            run: () => win.portraitPickerTopBar?.openShelfIndex()
        },
        {
            key: "account", title: qsTr("Account Centre"), icon: "lucide/user-plus.svg",
            available: portraitPickerTopBar?.accountInPicker === true, utility: true,
            run: invoker => {
                const anchor = invoker.mapToItem(null, invoker.width, invoker.height)
                accountFlyout.toggleAt(anchor.x, anchor.y)
            }
        },
        {
            key: "updates", title: qsTr("Updates"), icon: "update.svg", available: true, utility: true,
            badge: () => topbar.updateAvailable ? "#f2f2ef" : "transparent",
            accessibleTitle: () => topbar.updateAvailable ? qsTr("Update available") : qsTr("Updates"),
            run: () => topbar.updateClicked()
        }
    ].filter(shortcut => shortcut.available) : []

    Item {
        id: shellVinylHud
        objectName: "shellVinylHud"
        parent: dockScene
        anchors.fill: parent
        z: 70
        visible: taskbar.visible
    }

    Connections {
        target: win.dockVideoRecorder
        function onFinished(saved, error) {
            if (!win.phonePreviewActive && !win.runtimeMarketingCapture)
                localLaunchToast.flash(saved ? qsTr("Video saved to Videos/Colosseum") : error, false)
            if (win.applicationQuitWaitingForRecording) {
                win.applicationQuitWaitingForRecording = false
                win.completeApplicationQuit()
            }
        }
    }

    DockPickerCatalog {
        id: dockCatalog
        page: taskbar.pickerCataloguePage
        installedAddons: win.installedExtensions
        installedUniverses: win.installedUniverses
        showExplicit: contentPreferences.showExplicit
    }

    // A TV boundary may enter the closed dock from the current browsing surface.
    // Remember its actual focus owner (a rail may own the selected delegate).
    property Item tvDockReturnItem: null
    property string tvDockReturnWorld: ""
    readonly property bool tvBrowseFocusAvailable: !win.immersiveSurfaceOpen && !win.fullWindowPageOpen
        && !downloadsLayer.active && !extensionsLayer.active && !historyStatsLayer.active
        && !syncCenterLayer.active && !updateLayer.active && !wallpaperLayer.active
        && !accountHost.visible && !accountCenter.visible && !accountFlyout.visible
        && !watchPartyJoinSheet.opened && !openRecentPanel.visible
    readonly property bool tvDockHasFocus: win.televisionMode
        && taskbar.visible && taskbar.enabled && FocusContainment.isWithin(win.activeFocusItem, taskbar)
    Shortcut {
        id: tvDockMenuShortcut
        sequence: "Menu" // Qt.Key_Menu (Android remote KEYCODE_MENU)
        autoRepeat: false
        enabled: win.televisionMode && win.tvBrowseFocusAvailable && taskbar.visible && taskbar.enabled
            && !(taskbar.pickerShown && win.activeFocusItem?.objectName === "dockShortcut_media")
        onActivated: win.tvDockHasFocus ? win.returnFromTvDock() : win.focusTvDock()
    }
    function focusTvDock() {
        if (win.tvDockHasFocus) return true
        if (!win.televisionMode || !win.tvBrowseFocusAvailable
                || !taskbar.visible || !taskbar.enabled)
            return false
        const previous = win.activeFocusItem
        if (!taskbar.focusPickerButton())
            return false
        win.tvDockReturnItem = previous
        win.tvDockReturnWorld = worldStack.current
        return true
    }
    function returnFromTvDock() {
        if (!win.tvBrowseFocusAvailable) {
            win.tvDockReturnItem = null
            return false
        }
        const previous = win.tvDockReturnItem
        const sameWorld = win.tvDockReturnWorld === worldStack.current
        win.tvDockReturnItem = null
        if (taskbar.open) taskbar.open = false
        if (sameWorld && previous && previous.visible && previous.enabled) {
            previous.forceActiveFocus(Qt.BacktabFocusReason)
            if (previous.activeFocus) return true
        }
        if (worldStack.current === "")
            return win.focusHomePrimary()
        return win.focusCurrentWorldEntry(Qt.BacktabFocusReason)
    }

    Taskbar {
        id: taskbar
        anchors.fill: dockScene
        pickerScene: dockScene
        onBoundaryArrowRequested: (key, fromItem) => {
            if (win.televisionMode && key === Qt.Key_Up && !taskbar.dockExpanded)
                win.returnFromTvDock()
        }
        pickerPicks: dockCatalog.picks
        searchAvailable: win.portraitDockSearch
        onSearchClicked: win.openDockSearch()
        screenshotAvailable: !win.runtimeMarketingCapture && win.dockScreenshot !== null && win.dockScreenshot.showOnDock
        onScreenshotRequested: {
            if (taskbar.screenshotAvailable) win.dockScreenshot.capture(win, win.runtimeCaptureContext())
        }
        Connections {
            target: win.dockScreenshot
            function onFinished(saved) {
                if (win.runtimeMarketingCapture) return
                localLaunchToast.flash(saved ? qsTr("Screenshot saved to Pictures/Colosseum")
                                            : qsTr("Could not save screenshot"), false)
            }
        }
        recorderAvailable: !win.phonePreviewActive && !win.runtimeMarketingCapture && win.dockVideoRecorder !== null
            && (win.dockVideoRecorder.showOnDock || win.dockVideoRecorder.busy)
        recorderRecording: !win.phonePreviewActive && win.dockVideoRecorder !== null && win.dockVideoRecorder.recording
        recorderBusy: !win.phonePreviewActive && win.dockVideoRecorder !== null && win.dockVideoRecorder.busy
        onRecorderRequested: {
            if (!win.applicationQuitPending && win.dockVideoRecorder) win.dockVideoRecorder.toggle(win, win.runtimeCaptureContext())
        }
        pickerUtilityShortcuts: win.portraitNavigationShortcuts.concat([
            {
                key: "sync", title: qsTr("Sync"), icon: "trackers.svg", available: true, utility: true,
                badge: () => topbar.trackersDotState === "ok" ? "#5fd18b"
                    : topbar.trackersDotState === "error" ? "#ef6a5a"
                    : topbar.trackersDotState === "pending" ? "#f0c44a" : "transparent",
                accessibleTitle: () => topbar.trackersDotState === "error"
                    ? qsTr("Sync, attention required") : qsTr("Sync"),
                run: () => win.toggleSyncCenterPage()
            },
            {
                key: "dlna", title: qsTr("DLNA"), icon: "access-point.svg", available: true, utility: true,
                badge: () => dlnaSharePopup.isRunning ? "#f0c44a" : "transparent",
                accessibleTitle: () => dlnaSharePopup.isRunning ? qsTr("DLNA, sharing active") : qsTr("DLNA"),
                run: invoker => {
                    const anchor = invoker.mapToItem(null, invoker.width, invoker.height)
                    dlnaSharePopup.toggleAt(anchor.x, anchor.y)
                }
            },
            {
                key: "developerTools", title: qsTr("Developer Tools"), icon: "settings.svg",
                available: true, utility: true, run: win.openDeveloperToolsPage
            }
        ].filter(shortcut => {
            if (shortcut.key === "dlna") return win.pickerDlnaAvailable && dlnaSharePopup.available
            if (shortcut.key === "sync") return win.desktopPickerUtilities || win.portraitPickerUtilities
            return win.desktopPickerUtilities && (shortcut.key !== "developerTools" || win.dockScreenshot !== null)
        }))
        pickerMapSlide: Component {
            DockWorldMap {
                onWorldRequested: world => win.switchWorldFromDockMap(world)
            }
        }
        pickerReducedMotion: win.reducedMotion
        onPickerPickRequested: (medium, entry, returnState) => {
            const open = () => {
                developerToolsLayer.active = false
                win.openDockPick(medium, entry, returnState)
            }
            if (!win.guardNamedCollectionsNavigation(open)) open()
        }
        onPickerWallpaperRequested: win.openWallpaperSearch(win.currentSurface)
        localMediaAvailable: win.localMediaAvailable
        z: 900
        onFeedbackClicked: win.openFeedback()
        visible: !win.immersiveSurfaceOpen
            && !win.vinylSongPageOpen
            && !win.feriaBrowserFullscreen
            && !win.vinylVideoFullscreen
            && !universeLayer.endCreditsVisible
            && (!win.androidHost || win.desktopPresentation)
            && !(feriaLayer.open && feriaLayer.item && feriaLayer.item.hostFullScreenActive)
            && !(universeLayer.active
                && universeLayer.bespokeId === "com.colosseum.universe.onepiece")
        enabled: visible
        onSwitchRequested: (id) => {
            const activate = () => {
                developerToolsLayer.active = false
                if (id === Sessions.activeId || !dockFlight.raise(id, () => win.switchTaskbarSession(id)))
                    win.switchTaskbarSession(id)
            }
            if (!win.guardNamedCollectionsNavigation(activate)) activate()
        }
        onCloseRequested: (id) => win.closeSession(id)
        pagePicture: id => dockFlight.pictureUrl(id)
        landingId: dockFlight.landingId
        vinylTitle: vinylHasMedia ? win.vinylWorld.session.playingTrack.title : ""
        onCloseVinylRequested: {
            const music = taskbar.sessions.find(record => record.contentKind === "music")
            if (music) win.closeSession(music.id)
            else if (win.vinylWorld) win.vinylWorld.session.suspendPlayback("session-closed")
            if (win.vinylWorld) win.vinylWorld.hudOpen = false
        }
        vinylCover: vinylHasMedia ? win.vinylWorld.session.artwork(win.vinylWorld.session.playingEdition.cover) : ""
        // A parked audiobook keeps its place in the one audio engine, so it can play from the dock.
        playableId: {
            const rec = win.parkedAudioOwner ? Sessions.get(win.parkedAudioOwner) : null
            return rec && rec.contentKind === "audiobook" && audioSession.ready
                && audioSession.activePairKey === rec.target.recordingKey ? rec.id : ""
        }
        playableSounding: playableId.length > 0 && !audioSession.paused
        onPlayToggleRequested: id => { if (id === playableId) audioSession.togglePlay() }
        onStartClicked: { /* Start menu is a later spec - placeholder */ }
        onOpenMediaClicked: {
            if (!win.localMediaAvailable) return
            if (!win.guardNamedCollectionsNavigation(function() { openMediaDialog.open() })) openMediaDialog.open()
        }
        onOpenRecentRequested: {
            if (!win.localMediaAvailable) return
            if (!win.guardNamedCollectionsNavigation(function() { openRecentPanel.toggle() })) openRecentPanel.toggle()
        }
        onWatchPartyJoinClicked: {
            if (!win.guardNamedCollectionsNavigation(function() { watchPartyJoinSheet.openSheet() })) watchPartyJoinSheet.openSheet()
        }
        watchPartyJoinOpen: watchPartyJoinSheet.opened
        watchPartyJoinPhase: typeof WatchPartyUi !== "undefined" ? WatchPartyUi.phase : "unavailable"
        watchPartyJoinErrorCategory: typeof WatchPartyUi !== "undefined"
                                     ? WatchPartyUi.errorCategory : "unavailable"
        downloadsBadge: win.totalActiveDownloads
        downloadsActive: downloadsLayer.active
        onDownloadsClicked: {
            if (!downloadsLayer.active) win.openDownloadsPage()
            else {
                if (taskbar.pickerShown) taskbar.open = false
                win.closeDownloadsPage()
            }
        }
        collectionsActive: collectionsPanel.showing
        onCollectionsClicked: {
            if (collectionsPanel.showing) {
                if (taskbar.pickerShown) taskbar.open = false
                win.closeNamedCollectionsPage()
            } else win.openNamedCollectionsPage()
        }
        vaultActive: vaultLayer.open
        onVaultClicked: {
            if (vaultLayer.visible && vaultLayer.status === Loader.Ready) {
                if (taskbar.pickerShown) taskbar.open = false
                win.closeVaultPage()
            } else if (!vaultLayer.active || vaultLayer.status !== Loader.Loading) {
                if (vaultLayer.status === Loader.Error)
                    vaultLayer.active = false
                win.openVaultPage()
            }
        }
        vinylHudAvailable: !!win.vinylWorld && win.vinylWorld.hudHasLoadedMedia
        vinylHudOpen: !!win.vinylWorld && win.vinylWorld.hudOpen
        vinylPlaying: !!win.vinylWorld && win.vinylWorld.session.musicPlaying
        vinylHasMedia: vinylHudAvailable
        onVinylHudClicked: viaPointer => {
            const item = win.vinylWorld // The keep-alive Vinyl worldLoader's item.
            if (!item || typeof item.toggleHud !== "function") return
            taskbar.open = false
            item.toggleHud(viaPointer)
        }
        extensionsActive: extensionsLayer.active
        onExtensionsClicked: !extensionsLayer.active ? win.openExtensionsPage() : win.closeExtensionsPage()
        historyStatsActive: historyStatsLayer.active || yourFeriaLayer.active
        feriaContext: win.feriaTvPreview && feriaLayer.open
        feriaBrowserActive: feriaLayer.open && !!feriaSessionDeck.item?.displayed && !yourFeriaLayer.active
        onHistoryStatsClicked: {
            if (win.feriaTvPreview && feriaLayer.open) {
                if (yourFeriaLayer.active) win.closeYourFeriaPage()
                else win.openYourFeriaPage("history")
            } else {
                if (historyStatsLayer.active) win.closeHistoryStatsPage()
                else win.openHistoryStatsPage()
            }
        }
    }

    DockPageFlight {
        id: dockFlight
        anchors.fill: dockScene
        z: 901     // over the dock it lands on
        available: !win.androidHost && !win.televisionMode && !win.narrowPortrait
        page: win.contentItem
        landingItem: id => taskbar.titleArt(id)
        coverFor: id => taskbar.describeSession(Sessions.get(id)).cover
        reducedMotion: win.reducedMotion
        surfaceReady: !bookReaderLayer.active || bookReaderLayer.item?.bookReady === true
    }
    Connections {
        target: Sessions
        function onChanged() {
            dockFlight.keepOnly(Array.prototype.slice.call(Sessions.list()).map(record => record.id))
        }
    }

    // Slice 6: the account-optional Room ID door lives outside immersive Player 1.
    // It joins room membership only; playback readiness remains false until Player 1
    // positively loads the authoritative room source.

    Connections {
        target: typeof WatchPartyUi !== "undefined" ? WatchPartyUi : null
        function onRoomActivated(roomId) {
            void roomId
            win.openWatchPartyRoomSource()
        }
    }

    WatchPartyJoinSheet {
        id: watchPartyJoinSheet
        layerFocusOwner: shellLayerFocus
        controller: typeof WatchPartyUi !== "undefined" ? WatchPartyUi : null
        x: Math.round((win.layoutWidth - width) / 2)
        y: Math.round((win.layoutHeight - height) / 2)
    }

    // ── Vault launch entry points (execution plan Slice 8): Open Media…, drag-drop, Ctrl+O ──
    // The taskbar Open Media control, an app-wide file DropArea, and Ctrl+O all funnel into
    // win.openLocalMedia(). localLaunchState is the invisible automation surface (Lanista reads
    // lastRouteKind / lastRejectCategory / openCount by objectName).
    Item {
        id: localLaunchState
        objectName: "localLaunchState"
        visible: false
        property string lastRouteKind: ""
        property string lastRejectCategory: ""
        property int openCount: 0
    }

    FileDialog {
        id: openMediaDialog
        title: "Open Media"
        fileMode: FileDialog.OpenFiles
        nameFilters: phoneShell.openMediaNameFilters
        onAccepted: {
            if (!win.localMediaAvailable) return
            var arr = []
            for (var i = 0; i < selectedFiles.length; i++) arr.push("" + selectedFiles[i])
            win.openLocalMedia(arr)   // multi-select opens the FIRST; the Next-to-Open tray is Slice 20
        }
    }

    // Vault Add-folder picker (Slice 10). Opening the native folder picker is live now; what the app
    // DOES with the chosen folder — canonicalize · add as a Vault root · scan · shelve — is Slice 11.
    // vaultState is the invisible automation surface (a Lanista replay reads pageOpen / lastAddedFolder).
    Item {
        id: vaultState
        objectName: "vaultState"
        visible: false
        property bool pageOpen: vaultLayer.open
        property string lastAddedFolder: ""
    }

    // Data-vault Slice 3 (2026-08-22): catalogVaultState is the invisible automation surface for
    // CatalogVaultClient's fetch progress + the four catalogs' live ready state. On a dev machine
    // every catalog resolves locally so CatalogVault never fetches and readyCount sits at 4 from
    // boot; on a fresh install fetching flips true and readyCount climbs from 0 to 4 as each db
    // lands. readyCount is wired through Connections (not a plain binding) because ready() is a
    // Q_INVOKABLE method shadowing the Q_PROPERTY of the same name — calling it in a binding
    // expression does NOT register as a live dependency, so a bare `MalCatalog.ready()` read would
    // freeze at its first value and never notice a later readyChanged (see MangaSeries.qml's
    // resolve() for the same house convention: reads call .ready(), reactivity rides Connections).
    Item {
        id: catalogVaultState
        objectName: "catalogVaultState"
        visible: false
        property bool fetching: (typeof CatalogVault !== "undefined") ? CatalogVault.fetching : false
        property string tag: (typeof CatalogVault !== "undefined") ? CatalogVault.currentTag : ""
        property int _readyRev: 0
        readonly property int readyCount: {
            var _rev = catalogVaultState._readyRev
            var n = 0
            if (typeof MalCatalog !== "undefined" && MalCatalog && MalCatalog.ready()) n++
            if (typeof TankobanCatalog !== "undefined" && TankobanCatalog && TankobanCatalog.ready()) n++
            if (typeof ComicsCatalog !== "undefined" && ComicsCatalog && ComicsCatalog.ready()) n++
            if (typeof ImdbCatalog !== "undefined" && ImdbCatalog && ImdbCatalog.ready()) n++
            return n
        }
        Connections {
            target: (typeof MalCatalog !== "undefined") ? MalCatalog : null
            function onReadyChanged() { catalogVaultState._readyRev++ }
        }
        Connections {
            target: (typeof TankobanCatalog !== "undefined") ? TankobanCatalog : null
            function onReadyChanged() { catalogVaultState._readyRev++ }
        }
        Connections {
            target: (typeof ComicsCatalog !== "undefined") ? ComicsCatalog : null
            function onReadyChanged() { catalogVaultState._readyRev++ }
        }
        Connections {
            target: (typeof ImdbCatalog !== "undefined") ? ImdbCatalog : null
            function onReadyChanged() { catalogVaultState._readyRev++ }
        }
    }

    FileDialog {
        id: accountExportDialog
        title: qsTr("Save Colosseum account export")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("JSON files (*.json)")]
        defaultSuffix: "json"
        onAccepted: {
            if (typeof AccountLifecycle !== "undefined" && AccountLifecycle)
                AccountLifecycle.exportAccountData(selectedFile)
        }
    }

    // App-wide file drop. Sits LOW (z:5) so an open player/reader — and PlayerPage's own subtitle
    // DropArea — claim drops on their surface first; only the general app surface routes a dropped
    // media file here. A dropped FOLDER explains + offers the picker (the folder gesture is Slice 10).
    DropArea {
        id: appFileDrop
        parent: dockScene
        anchors.fill: parent
        z: 5
        keys: ["text/uri-list"]
        onDropped: drop => drop.accepted = drop.hasUrls && win.openDroppedMedia(drop.urls)
    }

    Shortcut {
        sequences: openMediaCommand.sequences
        enabled: win.localMediaAvailable && !win.feriaDesktopOwnsShortcuts && !(win.feriaBrowserOwnsShortcuts && feriaLayer.item.hostApp === "browser")
        context: Qt.ApplicationShortcut
        onActivated: openMediaCommand.invoke("shortcut")
    }

    // Vault ux uplift S15: a global shortcut opens the Vault from anywhere, via the same
    // door function the taskbar folder door uses (the layer-priority chain is respected —
    // openVaultPage already deactivates the other taskbar layers; Escape's law closes it).
    Shortcut {
        sequences: openVaultCommand.sequences
        enabled: !win.feriaBrowserOwnsShortcuts && !win.feriaDesktopOwnsShortcuts
        context: Qt.ApplicationShortcut
        onActivated: openVaultCommand.invoke("shortcut")
    }

    // Arc 41 essentials: direct doors for utility pages.
    Shortcut {
        sequences: openDownloadsCommand.sequences
        enabled: !win.feriaBrowserOwnsShortcuts && !win.feriaDesktopOwnsShortcuts
        context: Qt.ApplicationShortcut
        onActivated: openDownloadsCommand.invoke("shortcut")
    }
    Shortcut {
        sequences: openExtensionsCommand.sequences
        context: Qt.ApplicationShortcut
        onActivated: openExtensionsCommand.invoke("shortcut")
    }

    // ── Open Recent panel (Slice 9): the Open Media control remembers ──
    // A same-window popup (so the bridge can see it) that pops up above the taskbar dock near the
    // Open Media control. Lists recently opened local files for one-click reopen; a dead file is
    // shown dimmed and offers nothing; Clear wipes the shortcuts (never reading progress).
    // Click-away MouseArea below (z:905) closes it; the panel (z:906) sits above it.
    MouseArea {
        anchors.fill: parent
        z: 905
        visible: openRecentPanel.open
        onClicked: openRecentPanel.open = false
    }
    OpenRecentPanel {
        id: openRecentPanel
        objectName: "openRecentPanel"
        z: 906
        visible: opacity > 0.01
        opacity: 0
        property bool open: false
        x: (Math.max(18, Math.min(80, parent.width * 0.045))) + 58
        // hug the dock (Windows-taskbar-preview feel): the closed dock top is a deterministic
        // parent.height - (closedSize 64 + bottomGap 16) = parent.height - 80, so sit the panel
        // bottom ~2px above it (Hemanth 2026-08-09; tunable ±6px on eyes-on).
        y: parent.height - height - 82
        Behavior on opacity { NumberAnimation { duration: 140 } }

        function refresh() { model = (typeof LocalLaunch !== "undefined") ? LocalLaunch.recentItems() : [] }
        shellOwnsFocusReturn: true
        property bool tvFromPicker: false
        function toggle() { open = !open }
        onOpenChanged: {
            if (open) {
                const opener = shellLayerFocus.remember(openRecentPanel)
                tvFromPicker = win.televisionMode && taskbar.pickerShown
                    && opener?.objectName === "dockShortcut_media"
                if (tvFromPicker) taskbar.open = false
                refresh()
            } else {
                if (!openingRecent) {
                    if (tvFromPicker) taskbar.open = true
                    shellLayerFocus.restore(openRecentPanel)
                }
                tvFromPicker = false
            }
            opacity = open ? 1 : 0
        }
        property bool openingRecent: false
        onDismissRequested: open = false
        Component.onCompleted: refresh()
        Connections {
            target: (typeof LocalLaunch !== "undefined") ? LocalLaunch : null
            function onRecentChanged() { openRecentPanel.refresh() }
        }
        onReopenRequested: (entry) => {
            openingRecent = true
            open = false
            openingRecent = false
            shellLayerFocus.discard(openRecentPanel)
            win.reopenRecent(entry)
        }
        onClearRequested: if (typeof LocalLaunch !== "undefined") LocalLaunch.clearRecent()
    }

    // Slice 20: explicit multi-file queue. The first selected file is dispatched immediately;
    // these rows never auto-advance and are not part of Open Recent until opened here.
    NextToOpenTray {
        id: nextToOpenTray
        objectName: "nextToOpenTray"
        z: 907
        visible: stagedCount > 0
        x: parent.width - width - 42
        y: parent.height - height - 92
        model: (typeof LocalLaunch !== "undefined") ? LocalLaunch.nextToOpenItems() : []
        function refresh() {
            model = (typeof LocalLaunch !== "undefined") ? LocalLaunch.nextToOpenItems() : []
        }
        Connections {
            target: (typeof LocalLaunch !== "undefined") ? LocalLaunch : null
            function onNextToOpenChanged() { nextToOpenTray.refresh() }
        }
        onOpenRequested: (index, entry) => win.openNextToOpen(index)
        onRemoveRequested: (index, entry) => win.removeNextToOpen(index)
    }

    Connections {
        target: (typeof LocalLaunch !== "undefined") ? LocalLaunch : null
        function onOpenReady(result) { win.dispatchLocalRoute(result) }
        function onRouteInfoReady(result) { win.dispatchLocalRoute(result) }
        function onOpenNextToOpenReady(result) { win.dispatchLocalRoute(result) }
    }

    // Slice 21: launch sessions use the same seedable ceremony component as VaultPage.
    LocalIdentityDialog {
        id: identityCeremonyDialog
        anchors.centerIn: dockScene
        z: 960
        onChoiceMade: (relationship, choice) => win.decidePendingIdentity(choice)
        onCancelRequested: win.cancelPendingIdentityCeremony()
    }

    // A quiet, no-color status pill for local-open feedback: a categorized rejection, or the
    // folder-drop explain with a "Select Media Files…" action. Grays/white only (house rule).
    Rectangle {
        id: localLaunchToast
        objectName: "localLaunchToast"
        z: 950
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 96
        width: Math.min(parent.width - 96, toastRow.implicitWidth + 40)
        height: 52
        radius: 12
        color: Qt.rgba(0.05, 0.05, 0.07, 0.95)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)
        opacity: 0
        visible: opacity > 0.01
        property string message: ""
        property bool showPick: false
        Behavior on opacity { NumberAnimation { duration: 180 } }
        function flash(msg, withPick) {
            message = msg; showPick = !!withPick; opacity = 1; toastTimer.restart()
        }
        Timer { id: toastTimer; interval: 4600; onTriggered: localLaunchToast.opacity = 0 }
        Row {
            id: toastRow
            anchors.centerIn: parent
            spacing: 18
            Text {
                text: localLaunchToast.message
                color: "#e9e9ec"; font.pixelSize: 14
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: localLaunchToast.showPick
                text: "Select Media Files…"
                color: "#ffffff"; font.pixelSize: 14; font.underline: true
                anchors.verticalCenter: parent.verticalCenter
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { localLaunchToast.opacity = 0; if (win.localMediaAvailable) openMediaDialog.open() }
                }
            }
        }
    }

    Loader {
        id: wallpaperLayer
        anchors.fill: dockScene
        z: 920
        active: false
        visible: active && !win.nativeVideoPresenting
        property string targetWorld: "Home"
        source: "WallpaperSearch.qml"
        onLoaded: {
            item.backdrop = wall
            item.targetWorld = wallpaperLayer.targetWorld
            item.inheritedImageUrl = win.wallpaperSource
            item.closeRequested.connect(win.closeWallpaperSearch)
            item.minimizeRequested.connect(win.minimizeShell)
            item.fullscreenRequested.connect(win.toggleFullscreenShell)
            item.quitRequested.connect(function() { win.requestApplicationQuit() })
            item.applyRequested.connect(function(scope, world, pick) {
                if (scope === "all") win.setWallpaperEverywhere(pick)
                else win.setWallpaperPick(world, pick)
                item.inheritedImageUrl = win.wallpaperSource
                win.closeWallpaperSearch()
            })
            item.forceActiveFocus()
            shellLayerFocus.enter(item)
        }
        onActiveChanged: if (active && item) {
            item.targetWorld = wallpaperLayer.targetWorld
            item.inheritedImageUrl = win.wallpaperSource
            item.forceActiveFocus()
            shellLayerFocus.enter(item)
        }
    }

    LaunchDestination {
        id: launchDestination
        anchors.fill: parent
        z: 899
        windowReady: win.startupWindowInitialized && win.visible && win.width > 0 && win.height > 0
        routesResolved: win.startupRoutesResolved
        awaitingReveal: boot.visible
        accountSurface: accountHost
        routeSurface: collectionsPanel.showing ? collectionsPanel : null
        directRoute: win.startupPageLoader || routeSurface || worldStack.current
        routeLoader: win.startupPageLoader || (routeSurface ? null : win.startupWorldLoader)
        homeReady: win.homeWidgetForeground && page.width > 0 && page.height > 0
            && homeWidgetCarousel.launchReady && homeContinueRailLoader.layoutReady
        onHomeRequested: win.recoverStartupHome()
    }

    // ---- OS-style boot loader: reveal after the selected destination is usable. ----
    BootSplash {
        id: boot
        destinationReady: launchDestination.ready
        includeVinyl: win.vinylEnabled
        reducedMotion: win.reducedMotion
        // Automation identity (Lanista): scenarios wait for `visible == false` here before
        // driving anything — the first pilot run proved every click lands "green" on the
        // occluded tree while this splash still owns the screen (vacuous pass, 2026-08-06).
        objectName: "bootSplash"
        anchors.fill: dockScene
        z: 1000
        onFinished: bootFade.start()
        NumberAnimation { id: bootFade; target: boot; property: "opacity"; to: 0
            duration: win.reducedMotion ? 0 : 180
            onFinished: boot.visible = false }
    }
    Connections {
        target: boot
        function onVisibleChanged() {
            if (boot.visible)
                return
            if (win.homeWidgetForeground && homeWidgetCarousel.sceneReady)
                win.homeWidgetsRetained = true
            win.armStartupIdleWork()
            // Onboarding is the topmost startup surface and must retain first focus. Otherwise
            // Android TV enters through TopBar; desktop dead-focus recovery keeps Arc 41 ignition.
            if (accountHost.visible)
                accountHost.focusFirstInside()
            else if (launchDestination.focusFallback())
                return
            else if (win.televisionMode)
                Qt.callLater(function() {
                    if (!accountHost.visible && !win.focusHomePrimary())
                        win.recoverKeyboardFocus()
                })
            else
                win.recoverKeyboardFocus()
        }
    }

    // Account identity flyout, dropped from the topbar medallion.
    AccountCenter {
        id: accountCenter
        objectName: "accountCenter"
        anchors.fill: dockScene
        layerFocusOwner: shellLayerFocus
        onMinimizeRequested: win.minimizeShell()
        onFullscreenRequested: win.toggleFullscreenShell()
        onQuitRequested: win.requestApplicationQuit()
        feriaController: feriaLayer.item
        feriaEnabled: win.feriaAvailable && !win.feriaComingSoon && win.feriaTvPreview
        onFeriaActivityRequested: function(section) { win.openYourFeriaPage(section) }
        controller: typeof AccountController !== "undefined" ? AccountController : null
        recoveryPresenter: typeof AccountRecoveryPresenter !== "undefined" ? AccountRecoveryPresenter : null
        privacyDataExportBusy: typeof AccountLifecycle !== "undefined"
            && AccountLifecycle ? AccountLifecycle.exportBusy : false
        privacyAccountDeletionFlowBusy: typeof AccountLifecycle !== "undefined"
            && AccountLifecycle ? AccountLifecycle.deletionBusy : false
        onPrivacyDataExportRequested: {
            privacyErrorMessage = ""
            privacyStatusMessage = ""
            accountExportDialog.open()
        }
        onPrivacyDataExportCancelRequested: {
            if (typeof AccountLifecycle !== "undefined" && AccountLifecycle)
                AccountLifecycle.cancelExport()
        }
        onPrivacyAccountDeletionFlowRequested: function(currentPassword) {
            privacyErrorMessage = ""
            privacyStatusMessage = ""
            if (typeof AccountLifecycle !== "undefined" && AccountLifecycle)
                AccountLifecycle.deleteAccount(currentPassword)
        }
    }

    Connections {
        target: typeof AccountLifecycle !== "undefined" ? AccountLifecycle : null
        function onExportSucceeded(path, itemCount) {
            accountCenter.privacyErrorMessage = ""
            accountCenter.privacyStatusMessage = qsTr("Exported %1 account records to %2.")
                .arg(itemCount).arg(path)
        }
        function onExportFailed(message) {
            accountCenter.privacyStatusMessage = ""
            accountCenter.privacyErrorMessage = message
        }
        function onDeletionSucceeded() {
            accountCenter.privacyErrorMessage = ""
            accountCenter.privacyStatusMessage = qsTr("The Colosseum account was deleted. Local media files were preserved.")
            accountCenter.close()
        }
        function onDeletionFailed(message, retryAvailable) {
            accountCenter.privacyStatusMessage = ""
            accountCenter.privacyErrorMessage = retryAvailable
                ? message + qsTr(" Colosseum saved the recovery request and will retry safely.")
                : message
        }
    }

    AccountFlyout {
        id: accountFlyout
        objectName: "accountFlyout"
        anchors.fill: dockScene
        layerFocusOwner: shellLayerFocus
        controller: typeof AccountController !== "undefined" ? AccountController : null
        accountSettings: accountCenter
        onTheatreSyncRequested: function(invoker) { win.openTheatreSyncFromAccount(invoker) }
        utilityEntries: win.androidHost
        onTrackersRequested: invoker => win.openSyncCenterPage(invoker)
        onWallpaperRequested: invoker => win.openWallpaperSearch(undefined, invoker)
        initial: {
            const who = (typeof AccountController !== "undefined" && AccountController)
                        ? AccountController.username : "";
            return who.length > 0 ? who.charAt(0).toUpperCase() : "?";
        }
    }

    // DLNA flyout, opened from the app picker on desktop.
    DlnaSharePopup {
        id: dlnaSharePopup
        objectName: "dlnaSharePopup"
        backdrop: wall
    }

    // Account onboarding + session surfaces (Bundle 8C adoption, 2026-08-16).
    // The host is invisible unless an account flow is actually live (signed-out
    // gate after boot, device approval, recovery, sign-out warning). Controller
    // and recovery presenter are context properties owned by AccountRuntime.
    AccountOnboardingHost {
        id: accountHost
        objectName: "accountHost"
        anchors.fill: dockScene
        z: 900   // above all chrome; below the boot splash (1000)
        topInset: 0   // full-bleed cover: no app chrome peeks above the flow
        controller: typeof AccountController !== "undefined" ? AccountController : null
        recoveryPresenter: typeof AccountRecoveryPresenter !== "undefined" ? AccountRecoveryPresenter : null
        backdrop: wall
        onVisibleChanged: if (!visible && win.startupWindowInitialized) Qt.callLater(win.resolveStartupRoute)
        onTheatreSyncSettingsRequested: Qt.callLater(win.openTheatreSyncFromAccount)
        onTheatreProviderRequested: function(provider) {
            Qt.callLater(win.openStremioSyncPanel, provider === "nuvio")
        }
    }

    // One shell-wide cover turns the full-monitor geometry jump into a deliberate beat.
    // Every entry point (F11, global chrome, player, book, comic) reaches this same gate.
    FullscreenTransitionShield {
        id: fullscreenTransition
        // Named so automation can wait out the shell-mode flip instead of racing it: the
        // shield animates and holds a 250ms settle timer, so a get-state fired straight
        // after F11 reads the OLD window state and reports a phantom failure.
        objectName: "fullscreenTransition"
        onTransitioningChanged: if (!transitioning) {
            win.syncVinylVideoWindowMode()
            win.syncFeriaBrowserWindowMode()
        }
        anchors.fill: parent
        onApplyRequested: WindowMode.toggleShellMode(win)
    }
}
