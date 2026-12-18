import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import "ExtensionsStoreApi.js" as StoreApi
import "SystemFocusContainment.js" as FocusContainment

Item {
    id: root
    objectName: "extensionsStorePage"

    property Item shellWallpaper: null
    property bool showExplicit: false
    property string world: "theatre"
    property var tributes: []
    property bool reducedMotion: false
    signal tributeRequested(var tribute)
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal searchClicked()
    signal catalogueWorldRequested(string world)

    property var registry: typeof Extensions !== "undefined" ? Extensions : null
    property var nuvioRepositoryStore: typeof NuvioRepos !== "undefined" ? NuvioRepos : null
    property real bottomInset: 24
    property var catalogue: StoreApi.withTorrentio([]) // every cleaned add-on, most starred first; the bundled Torrentio card is present while/if the catalogue cannot load
    property string loadError: ""
    property url setupSheetSource: Qt.platform.os === "android" ? "ExtensionsSetupSheetAndroid.qml" : "ExtensionsSetupSheet.qml"
    property bool loading: true
    property int revision: 0                 // bumps on every Extensions change
    readonly property bool limitArtworkToViewport: {
        const w = root.Window.window
        return Qt.platform.os === "android" || !!(w && w.androidHost)
    }
    readonly property bool phoneLayout: {
        const w = root.Window.window
        return !!(w && w.androidHost && w.desktopPresentation !== true && w.width < 840)
    }
    readonly property bool actionsInPortraitHeader: storeWorld.narrowPortrait
        && storeActions.implicitWidth <= storeWorld.shellTopBar.backHeaderActionsSpace
    property var busy: ({})                  // slug -> true while an install is in flight
    property string configuringExtensionId: ""   // a House source whose settings page is open
    property string categoryName: ""
    property var seeAllRow: null             // a row whose "See all ›" is open
    property bool searching: false           // the Store's own search is open
    property bool installUrlOpen: false
    property string installUrlNormalized: ""
    property var installUrlManifest: null
    property string installUrlError: ""
    property bool installUrlPreviewing: false
    property bool installUrlInstalling: false
    property bool installUrlComplete: false
    readonly property bool installUrlPreviewReady: root.installUrlManifest !== null
        && installPreviewLogo.artworkResolved
    property bool managingInstalled: false
    property bool pendingPlaySourcesBrowse: false
    property var pendingInstallOperation: null
    property var replacingInstance: null
    property int profileGeneration: 0
    property int setupGeneration: 0
    property int urlInstallerGeneration: 0
    readonly property var installedEntries: {
        root.revision
        return root.registry ? root.registry.installed() : []
    }
    readonly property var directoryEntries: root.catalogue.filter(function(a) {
        return StoreApi.visible(a, root.showExplicit)
    })
    readonly property var vinylPackage: typeof VinylResolverAddon !== "undefined" ? VinylResolverAddon : null
    readonly property var ytDlpCard: root.vinylPackage ? StoreApi.vinylResolver(root.vinylPackage.address) : null
    readonly property var turntableCard: root.vinylPackage ? StoreApi.turntable() : null
    readonly property var essentials: StoreApi.essentialsPreview(root.catalogue).concat(root.ytDlpCard ? [root.ytDlpCard] : [])
    readonly property var moreSources: StoreApi.curated(directoryEntries, StoreApi.MORE_SOURCES)
    readonly property var enrichment: StoreApi.curated(directoryEntries, StoreApi.ENRICHMENT)
    readonly property var searchPool: {
        const pinned = root.essentials.concat(root.moreSources, root.enrichment,
                                            root.turntableCard ? [root.turntableCard] : [])
        return pinned.concat(root.directoryEntries.filter(function(a) {
            return !pinned.some(function(item) { return item.id === a.id || item.slug === a.slug })
        }))
    }
    readonly property var categories: StoreApi.supportedCategories(directoryEntries)
    readonly property var selectedCategory: root.categories.find(category => category.name === root.categoryName) || null
    readonly property var catalogues: StoreApi.catalogues().concat(root.turntableCard ? [root.turntableCard] : [], enrichment.filter(function(a) {
        return a.title === "Streaming Catalogs"
    }))
    readonly property var rows: StoreApi.rows(root.catalogue, root.showExplicit)
    readonly property var setup: setupLoader.item
    readonly property bool tvMode: root.Window.window?.televisionMode === true
    readonly property var tvOpeners: new Map()

    function rememberTvOpener(surface) {
        if (!root.tvMode) return
        const window = root.Window.window
        const focused = window.activeFocusItem
        tvOpeners.set(surface, FocusContainment.captureOpener(window, surface,
            FocusContainment.isWithin(focused, root) ? focused : null))
    }
    function restoreTvOpener(surface) {
        if (!root.tvMode) return false
        const saved = tvOpeners.get(surface)
        tvOpeners.delete(surface)
        Qt.callLater(function() {
            if (root.visible) FocusContainment.restoreOpener(saved, true, root.takeKeyboardFocus)
        })
        return true
    }
    function openInstalled(index) {
        root.rememberTvOpener(management)
        management.initialIndex = index
        root.managingInstalled = true
    }
    function openBrowse(row, search = false) {
        if (!seeAll.visible) root.rememberTvOpener(seeAll)
        root.seeAllRow = row
        root.searching = search
    }
    function closeBrowse() {
        root.seeAllRow = null
        root.searching = false
        root.restoreTvOpener(seeAll)
    }

    KeyboardSpatialNavigator {
        id: storeNav
        root: root.tvMode ? parent : null
        titleReady: storeWorld.visible
        titleEntrySection: tributeHero.visible ? tributeHero : headerActions
        titleSections: [storeWorld.shellTopBar, storeActions, tributeHero, headerActions,
                        essentialsRail, moreSourcesRail, enrichmentRail, cataloguesRail, categoryMosaic]
    }
    function handleStoreArrow(event) {
        const focused = storeNav.activeItem()
        if (event.key === Qt.Key_Down && FocusContainment.isWithin(focused, headerActions)
                && storeNav.focusInSection(essentialsRail, event.key, Qt.TabFocusReason)) return true
        if (event.key === Qt.Key_Left && FocusContainment.isWithin(focused, tierBoard)) {
            const row = [essentialsRail, moreSourcesRail, enrichmentRail, cataloguesRail, categoryMosaic]
                .find(section => FocusContainment.isWithin(focused, section))
            if (row && !storeNav.targetFrom(focused, event.key, row, true)
                    && storeNav.focusInSection(sectionIndex, event.key, Qt.BacktabFocusReason)) return true
        } else if (event.key === Qt.Key_Right && FocusContainment.isWithin(focused, sectionIndex)) {
            const section = sectionIndex.rows[sectionIndex.currentIndex]?.target || essentialsRail
            if (storeNav.focusInSection(section, event.key, Qt.TabFocusReason)) return true
        }
        return storeNav.handleTitleArrow(event)
    }
    Keys.onPressed: event => {
        if (!root.tvMode || !storeWorld.visible || root.installUrlOpen || root.setup?.open) return
        event.accepted = root.handleStoreArrow(event)
    }

    Theme { id: theme }
    FontLoader {
        id: extensionsTitleFont
        source: "../assets/fonts/cinzel/Cinzel-Variable.ttf"
    }
    function rowArtworkActive(row) {
        if (!root.limitArtworkToViewport) return true
        if (!storeWorld.visible) return false
        const height = storeWorld.viewportHeight
        if (height <= 0) return true
        const top = storeWorld.viewportContentY
        row.y
        tierBoard.y
        const rowTop = row.mapToItem(storeWorld.pageFlickable.contentItem, 0, 0).y
        return rowTop + row.height >= top - height && rowTop <= top + height * 2
    }

    function isInstalled(a) {
        if (!a || !root.registry) return false
        return (!!a.id && root.registry.isInstalled(a.id))
            || (!!a.manifestUrl && root.registry.isInstalled(a.manifestUrl))
    }
    function isDisabled(a) {
        if (!a || !root.registry) return false
        var matches = root.installedEntries.filter(function(entry) {
            return entry.id === a.id || entry.transportUrl === a.manifestUrl
        })
        return matches.length > 0 && !matches.some(function(entry) { return entry.enabled === true })
    }
    function enableInstalledUrl(url) {
        if (root.pendingInstallOperation || !root.registry) return false
        var normalized = root.registry.normalizeUrl(url)
        var existing = root.registry.installed().find(function(entry) { return entry.transportUrl === normalized })
        if (!existing || existing.core) return false
        if (existing.enabled === true) return true
        root.registry.setEnabledInstance(normalized, true)
        var updated = root.registry.installed().find(function(entry) { return entry.transportUrl === normalized })
        return !!updated && updated.enabled === true
    }
    function safeInstallMessage(message) {
        var urlPattern = new RegExp("(?:https?|stremio)://[^\\s\"'<>]+", "gi")
        return String(message).replace(urlPattern, qsTr("[add-on address]"))
    }
    function showInstallError(message) {
        root.installError = root.safeInstallMessage(message)
        installErrorTimer.restart()
    }
    function setBusy(slug, on) {
        var next = {}
        for (var k in root.busy) if (k !== slug) next[k] = root.busy[k]
        if (on) next[slug] = true
        root.busy = next
    }
    function beginInstall(url, details) {
        if (!root.registry) return false
        if (root.pendingInstallOperation) {
            root.showInstallError(qsTr("An add-on install is already finishing. Try again shortly."))
            return false
        }
        var operation = Object.assign({}, details || {})
        operation.url = root.registry.normalizeUrl(url)
        operation.profileGeneration = root.profileGeneration
        operation.startedAt = Date.now()
        root.pendingInstallOperation = operation
        return true
    }
    function openSetup(addon, replacement) {
        if (root.pendingInstallOperation) {
            root.showInstallError(qsTr("An add-on install is already finishing. Try again shortly."))
            return false
        }
        root.setupGeneration++
        root.replacingInstance = replacement || null
        root.rememberTvOpener(setup)
        setup.addon = addon
        return true
    }
    function closeSetup() {
        if (root.pendingInstallOperation && root.pendingInstallOperation.kind === "setup")
            return false
        root.setupGeneration++
        root.replacingInstance = null
        if (setup) setup.addon = null
        if (!root.restoreTvOpener(setup)) Qt.callLater(root.takeKeyboardFocus)
        return true
    }
    function failInstallOperation(operation, message) {
        var safeMessage = root.safeInstallMessage(message)
        root.setBusy(operation.slug || "", false)
        if (operation.profileGeneration !== root.profileGeneration) return
        if (operation.kind === "url" && root.urlInstallerGeneration === operation.uiGeneration
                && root.installUrlOpen) {
            root.installUrlInstalling = false
            root.installUrlError = safeMessage
            return
        }
        if (operation.kind === "setup" && root.setupGeneration === operation.setupGeneration
                && setup.open) {
            setup.status = safeMessage
            return
        }
        root.showInstallError(safeMessage)
    }
    function finishInstallOperation(id) {
        var operation = root.pendingInstallOperation
        if (!operation) return
        if (operation.profileGeneration !== root.profileGeneration) {
            root.pendingInstallOperation = null
            root.setBusy(operation.slug || "", false)
            return // profile switching invalidates this UI transaction
        }
        var rows = root.registry.installed()
        var installed = rows.find(function(entry) { return entry.transportUrl === operation.url })
        if (!installed) return // another surface's completion; this operation is still pending
        if (installed.id !== id) return // installFinished is shared; ignore unrelated add-ons
        if (operation.expectedId && installed.id !== operation.expectedId) {
            root.pendingInstallOperation = null
            root.failInstallOperation(operation, qsTr("The address returned a different add-on. The previous installation was kept."))
            return
        }

        var desiredEnabled = operation.replacingUrl ? operation.replacingEnabled : true
        if (installed.enabled !== desiredEnabled) {
            root.registry.setEnabledInstance(operation.url, desiredEnabled)
            installed = root.registry.installed().find(function(entry) { return entry.transportUrl === operation.url })
            if (!installed || installed.enabled !== desiredEnabled) {
                root.pendingInstallOperation = null
                var message = operation.replacingUrl
                        ? qsTr("The new configuration was added, but its switch couldn't be saved. The previous installation was kept.")
                        : qsTr("The add-on was added, but it couldn't be enabled. Try again.")
                root.failInstallOperation(operation, message)
                return
            }
        }

        if (operation.replacingUrl && operation.replacingUrl !== operation.url) {
            root.registry.removeInstance(operation.replacingUrl)
            if (root.registry.installed().some(function(entry) { return entry.transportUrl === operation.replacingUrl })) {
                root.pendingInstallOperation = null
                root.failInstallOperation(operation, qsTr("The new configuration was added, but the previous one couldn't be removed. Both remain installed."))
                return
            }
        }

        root.pendingInstallOperation = null
        root.setBusy(operation.slug || "", false)
        if (operation.kind === "url" && root.urlInstallerGeneration === operation.uiGeneration
                && root.installUrlOpen) {
            root.installUrlInstalling = false
            root.installUrlComplete = true
        } else if (operation.kind === "setup" && root.setupGeneration === operation.setupGeneration
                   && setup.open) {
            if (root.tvMode) root.closeSetup()
            else {
                root.replacingInstance = null
                setup.addon = null
                Qt.callLater(root.takeKeyboardFocus)
            }
        }
    }
    function activate(a) {
        if (!a || root.busy[a.slug]) return
        if (root.pendingInstallOperation) {
            root.showInstallError(qsTr("An add-on install is already finishing. Try again shortly."))
            return
        }
        // Configurable add-ons open their setup in-app.
        if (a.configurable) { root.openSetup(a, null); return }
        if (root.isInstalled(a) && !a.localPackage) {
            if (root.isDisabled(a)) root.enableAddon(a)
            return
        }
        root.setBusy(a.slug, true)
        if (!root.beginInstall(a.manifestUrl, {kind: "store", slug: a.slug})) {
            root.setBusy(a.slug, false)
            return
        }
        root.registry.install(a.manifestUrl)
    }
    function essentialInstanceIndices(addon) {
        var indices = []
        root.installedEntries.forEach(function(entry, index) {
            if (!entry.core && (entry.id === addon.id || entry.transportUrl === addon.manifestUrl))
                indices.push(index)
        })
        return indices
    }
    function enableAddon(addon) {
        const indices = root.essentialInstanceIndices(addon)
        if (indices.length > 1) {
            root.openInstalled(indices[0])
            return
        }
        const entry = root.installedEntries[indices[0]]
        if (!entry || !root.enableInstalledUrl(entry.transportUrl))
            root.showInstallError(qsTr("Couldn't enable the add-on. Try again in Your Add-ons."))
    }
    function installEssential(addon) {
        if (root.isDisabled(addon)) { root.enableAddon(addon); return }
        if (addon.id === "colosseum.well.tankoyomi" || !addon.setupRequired)
            root.activate(Object.assign({}, addon, { configurable: false }))
        else
            root.activate(addon)
    }
    function configureEssential(addon) {
        if (addon.id === "colosseum.well.tankoyomi" || addon.id === "colosseum.well.indexers") {
            root.openConfiguration(addon.id)
            return
        }
        var indices = root.essentialInstanceIndices(addon)
        if (indices.length > 1) {
            root.openInstalled(indices[0])
        } else if (indices.length && root.canConfigure(root.installedEntries[indices[0]])) {
            root.configureInstalled(root.installedEntries[indices[0]])
        } else {
            root.openSetup(addon, null)
        }
    }
    function browseCatalogue(addon) {
        if (addon.world === "Tributes") {
            if (root.tvMode && !seeAll.visible) root.rememberTvOpener(seeAll)
            root.seeAllRow = { title: qsTr("Tributes"), items: root.tributes.map(function(tribute) {
                return { slug: tribute.extensionId, title: tribute.name, logo: tribute.logo,
                         description: "", world: "Tribute", tribute: tribute }
            }) }
        } else if (addon.world === "Tribute") {
            root.tributeRequested(addon.tribute)
        } else {
            root.catalogueWorldRequested(addon.world)
        }
    }
    function openSuggestedStreamSource() {
        // The empty Sources sheet should reach the actual first-run action even
        // when the community catalogue is slow or unavailable.
        var torrentio = root.essentials.find(function(a) { return a.name === "Torrentio" })
        var installed = root.installedEntries.find(function(entry) {
            return entry.id === "com.stremio.torrentio.addon"
                    && entry.transportUrl === "https://torrentio.strem.fun/manifest.json"
        })
        var addon = torrentio || {
            id: "com.stremio.torrentio.addon", name: "Torrentio",
            manifestUrl: installed ? installed.transportUrl : "https://torrentio.strem.fun/manifest.json",
            configureUrl: "https://torrentio.strem.fun/configure",
            configurable: true, setupRequired: false
        }
        root.managingInstalled = false
        root.categoryName = ""
        root.seeAllRow = null
        root.searching = false
        root.openSetup(addon, null)
    }
    function openVinylResolver() {
        if (!root.ytDlpCard) return
        root.managingInstalled = false
        root.categoryName = ""
        root.searching = false
        root.seeAllRow = { title: qsTr("Essentials"), items: [root.ytDlpCard] }
    }
    function openPlaySources() {
        root.managingInstalled = false
        root.categoryName = ""
        root.searching = false
        root.seeAllRow = null
        root.pendingPlaySourcesBrowse = true
        root.finishPlaySourcesBrowse()
    }
    function finishPlaySourcesBrowse() {
        if (!root.pendingPlaySourcesBrowse || root.loading) return
        root.pendingPlaySourcesBrowse = false
        root.seeAllRow = root.rows.find(function(row) { return row.title === "Play sources" }) || null
    }
    function load() {
        root.loading = true
        root.loadError = ""
        StoreApi.fetchAll(function(all, error) {
            if (!root) return // Back can unload the page before the reply arrives.
            root.catalogue = all
            root.loadError = error
            root.loading = false
            root.finishPlaySourcesBrowse()
        })
    }

    function openConfiguration(extensionId) {
        if (extensionId === "colosseum.well.indexers") {
            if (root.registry?.isInstalled(extensionId)) {
                root.rememberTvOpener(tankorentConfiguration.contentItem)
                tankorentConfiguration.open()
            }
            return
        }
        root.rememberTvOpener(tankoyomiConfiguration)
        root.replacingInstance = null
        root.configuringExtensionId = extensionId
    }
    function closeConfiguration() {
        root.replacingInstance = null
        root.configuringExtensionId = ""
        root.restoreTvOpener(tankoyomiConfiguration)
    }

    function instanceLabel(index) {
        var entry = root.installedEntries[index]
        if (!entry) return ""
        var name = String(entry.manifest && entry.manifest.name || "")
        var total = 0, ordinal = 0
        for (var i = 0; i < root.installedEntries.length; ++i) {
            var candidate = root.installedEntries[i]
            var candidateName = String(candidate.manifest && candidate.manifest.name || "")
            if (candidate.id === entry.id || (name.length && candidateName === name)) {
                total++
                if (i <= index) ordinal++
            }
        }
        return total > 1 ? qsTr("Instance %1").arg(ordinal) : ""
    }
    function canConfigure(entry) {
        if (entry.id === "colosseum.well.tankoyomi" || entry.id === "colosseum.well.indexers") return true
        var hints = entry.manifest ? entry.manifest.behaviorHints : null
        return !entry.core && /^https?:\/\//i.test(String(entry.transportUrl))
                && !!(hints && (hints.configurable || hints.configurationRequired))
    }
    function configureInstalled(entry) {
        if (!root.canConfigure(entry)) return
        if (entry.id === "colosseum.well.tankoyomi" || entry.id === "colosseum.well.indexers") {
            root.replacingInstance = null
            root.openConfiguration(entry.id)
            return
        }
        var replacement = { url: entry.transportUrl, id: entry.id, enabled: entry.enabled }
        root.openSetup({
            id: entry.id,
            name: String(entry.manifest.name || qsTr("Extension")),
            manifestUrl: entry.transportUrl,
            configureUrl: String(entry.transportUrl).replace(/\/manifest\.json(?=[?#]|$)/i, "/configure"),
            configurable: true,
            setupRequired: !!entry.manifest.behaviorHints.configurationRequired
        }, replacement)
    }
    function toggleInstalled(entry) {
        if (entry.core) return
        management.actionError = ""
        root.registry.setEnabledInstance(entry.transportUrl, !entry.enabled)
        var updated = root.registry.installed().find(function(e) { return e.transportUrl === entry.transportUrl })
        if (!updated || updated.enabled === entry.enabled)
            management.actionError = qsTr("Couldn't save the change. Try again.")
    }
    function removeInstalled(entry) {
        if (entry.core) return
        management.actionError = ""
        root.registry.removeInstance(entry.transportUrl)
        if (root.registry.installed().some(function(e) { return e.transportUrl === entry.transportUrl })) {
            const message = qsTr("Couldn't remove the add-on. Try again.")
            if (root.managingInstalled) management.actionError = message
            else root.showInstallError(message)
        }
    }

    function openUrlInstaller() {
        root.rememberTvOpener(urlInstallOverlay)
        root.installUrlNormalized = ""
        root.installUrlManifest = null
        root.installUrlError = ""
        root.installUrlPreviewing = false
        root.installUrlInstalling = false
        root.installUrlComplete = false
        urlInput.text = ""
        root.urlInstallerGeneration++
        root.installUrlOpen = true
        Qt.callLater(function() { urlInput.forceActiveFocus() })
    }
    function closeUrlInstaller() {
        if (root.installUrlPreviewing || root.installUrlInstalling) return
        root.urlInstallerGeneration++
        root.installUrlOpen = false
        if (!root.restoreTvOpener(urlInstallOverlay)) Qt.callLater(root.takeKeyboardFocus)
    }
    function previewInstallUrl() {
        if (root.installUrlPreviewing || root.installUrlInstalling) return
        var pasted = urlInput.text.trim()
        if (!pasted.length) { root.installUrlError = "Paste an add-on link first."; return }
        if (!root.registry) return
        var normalized = root.registry.normalizeUrl(pasted)
        if (!normalized.length) { root.installUrlError = "That isn't a valid add-on address."; return }
        root.installUrlManifest = null
        root.installUrlComplete = false
        root.installUrlError = ""
        root.installUrlNormalized = normalized
        if (root.tvMode) cancelUrlAction.forceActiveFocus(Qt.TabFocusReason)
        root.installUrlPreviewing = true
        root.registry.preview(pasted)
    }
    function installPreviewedUrl() {
        if (!root.installUrlPreviewReady || root.installUrlInstalling || root.installUrlComplete) return
        if (root.registry.isInstalled(root.installUrlNormalized)) {
            root.installUrlError = "This add-on address is already installed."
            return
        }
        root.installUrlError = ""
        if (root.tvMode) cancelUrlAction.forceActiveFocus(Qt.TabFocusReason)
        root.installUrlInstalling = true
        if (!root.beginInstall(root.installUrlNormalized, {
            kind: "url", expectedId: String(root.installUrlManifest.id || ""),
            uiGeneration: root.urlInstallerGeneration
        })) {
            root.installUrlInstalling = false
            return
        }
        root.registry.install(root.installUrlNormalized)
    }
    function configurePreviewedUrl() {
        if (!root.installUrlPreviewReady || !root.installUrlNormalized.length) return
        var url = root.installUrlNormalized
        if (!root.tvMode) {
            root.installUrlOpen = false
            root.urlInstallerGeneration++
        }
        root.openSetup({
            id: String(root.installUrlManifest.id || ""),
            name: String(root.installUrlManifest.name || "Extension"),
            manifestUrl: url,
            configureUrl: url.replace(/\/manifest\.json(?=[?#]|$)/i, "/configure"),
            configurable: true,
            setupRequired: true
        }, null)
    }
    function needsSetup(manifest) {
        return !!(manifest && manifest.behaviorHints && manifest.behaviorHints.configurationRequired)
    }
    function manifestResources(manifest) {
        var resources = manifest && manifest.resources ? manifest.resources : []
        var names = []
        var labels = {
            catalog: qsTr("Catalogs"),
            meta: qsTr("Details"),
            subtitles: qsTr("Subtitles"),
            universe: qsTr("Universes"),
            universes: qsTr("Universes")
        }
        for (var i = 0; i < resources.length; i++) {
            var name = typeof resources[i] === "string" ? resources[i] : resources[i] && resources[i].name
            if (!name) continue
            var key = String(name).toLowerCase()
            var label = key === "stream" ? root.sourceLabel(manifest, resources[i]) : labels[key]
            if (!label) {
                label = String(name).replace(/([a-z0-9])([A-Z])/g, "$1 $2")
                    .replace(/[_-]+/g, " ").replace(/^\s+|\s+$/g, "")
                    .replace(/\b\w/g, function(letter) { return letter.toUpperCase() })
            }
            if (names.indexOf(label) < 0) names.push(label)
        }
        return names.length ? names.join(" · ") : "No resources declared"
    }

    function sourceLabel(manifest, resource) {
        const bundledSource = root.essentials.find(addon => addon.id === manifest.id
                                                        && addon.id.startsWith("colosseum.well."))
        if (bundledSource)
            return bundledSource.description

        const types = resource && resource.types && resource.types.length
            ? resource.types : manifest.types || []
        const labels = {
            manga: qsTr("Manga sources"),
            comic: qsTr("Comic sources"),
            book: qsTr("Book sources"),
            audiobook: qsTr("Audiobook sources")
        }
        const descriptions = []
        for (const type of types) {
            const label = labels[type]
            if (typeof label === "string" && !descriptions.includes(label))
                descriptions.push(label)
        }
        if (types.some(type => type === "movie" || type === "series" || type === "anime"))
            descriptions.unshift(qsTr("Playback sources"))
        return descriptions.length ? descriptions.join(" · ") : qsTr("Playback sources")
    }

    function takeKeyboardFocus() {
        if (root.tvMode && root.setup?.open) return root.setup.focusTvTitleEntry()
        if (tankoyomiConfiguration.visible) tankoyomiConfiguration.takeKeyboardFocus()
        else if (management.visible) management.takeKeyboardFocus()
        else if (categoryLoader.visible && categoryLoader.status === Loader.Ready)
            categoryLoader.item.takeKeyboardFocus()
        else if (seeAll.visible) seeAll.takeKeyboardFocus()
        else if (!storeNav.focusTitleEntry()) storeWorld.forceActiveFocus()
    }
    // Main asks first: setup closes, then a settings page, then search / See all, then the world.
    function requestEscape() {
        if (sectionIndex.dismissPortraitIndex()) return true
        if (tankorentConfiguration.opened) { tankorentConfiguration.close(); return true }
        if (urlTextMenu.opened) { urlTextMenu.close(); return true }
        if (root.installUrlOpen && !(root.tvMode && setup?.open)) { root.closeUrlInstaller(); return true }
        if (setup && setup.open) { root.closeSetup(); return true }
        if (root.configuringExtensionId.length) {
            if (root.tvMode && tankoyomiConfiguration.dismissLanguageMenu()) return true
            root.closeConfiguration()
            return true
        }
        if (management.dismissRemoval()) return true
        if (nuvioDrawer.visible) { nuvioDrawer.close(); return true }
        if (root.managingInstalled) return management.requestEscape()
        if (root.categoryName.length) {
            root.categoryName = ""
            if (!root.restoreTvOpener(categoryLoader)) Qt.callLater(root.takeKeyboardFocus)
            return true
        }
        if (root.seeAllRow || root.searching) { root.closeBrowse(); return true }
        return false
    }

    Component.onCompleted: {
        root.load()
        if (root.vinylPackage) root.vinylPackage.checkForUpdate()
    }

    onConfiguringExtensionIdChanged: if (!root.tvMode || configuringExtensionId.length) Qt.callLater(root.takeKeyboardFocus)

    Connections {
        target: typeof NamedCollectionsProfileScope !== "undefined" ? NamedCollectionsProfileScope : null
        function onStoresAboutToChange() {
            root.profileGeneration++
            root.setupGeneration++
            root.urlInstallerGeneration++
            root.installUrlOpen = false
            root.installUrlManifest = null
            root.installUrlNormalized = ""
            urlInput.text = ""
            root.installUrlPreviewing = false
            root.installUrlInstalling = false
            // ExtensionsStore invalidates pending manifest callbacks by profile generation.
            root.pendingInstallOperation = null
            root.replacingInstance = null
            root.busy = ({})
            if (root.setup) root.setup.addon = null
            management.actionError = ""
        }
    }

    Connections {
        target: root.registry
        function onChanged() { root.revision++ }
        function onInstallFinished(id, name) { root.finishInstallOperation(id) }
        function onInstallFailed(url, reason) {
            var operation = root.pendingInstallOperation
            if (!operation || root.registry.normalizeUrl(url) !== operation.url) return
            root.pendingInstallOperation = null
            root.failInstallOperation(operation, qsTr("Couldn't install it: %1").arg(reason))
        }
        function onPreviewReady(url, manifest) {
            if (!root.installUrlOpen || !root.installUrlPreviewing
                    || url !== root.installUrlNormalized) return
            root.installUrlPreviewing = false
            root.installUrlManifest = manifest
        }
        function onPreviewFailed(url, reason) {
            if (!root.installUrlOpen || !root.installUrlPreviewing
                    || root.registry.normalizeUrl(url) !== root.installUrlNormalized) return
            root.installUrlPreviewing = false
            root.installUrlError = qsTr("Couldn't preview it: %1").arg(root.safeInstallMessage(reason))
        }
    }
    Connections {
        target: root.registry
        ignoreUnknownSignals: true
        function onNuvioRepositoryPreviewed(url) {
            if (!root.installUrlOpen || !root.installUrlPreviewing || url !== root.installUrlNormalized)
                return
            root.installUrlPreviewing = false
            if (!root.nuvioRepositoryStore) {
                root.installUrlError = qsTr("Nuvio plugins are unavailable on this device.")
                return
            }
            root.closeUrlInstaller()
            nuvioDrawer.open()
            Qt.callLater(nuvioBar.offerLink, url)
        }
    }

    // A direct install that fails says so (it used to clear the busy badge and nothing else).
    property string installError: ""
    Timer { id: installErrorTimer; interval: 6000; onTriggered: root.installError = "" }

    Rectangle {
        id: storeBackdrop
        objectName: "extensionsBackdrop"
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#22232a" }
            GradientStop { position: 0.52; color: "#16171c" }
            GradientStop { position: 1; color: "#0b0d12" }
        }

        Loader {
            objectName: "extensionsWallpaperBlur"
            anchors.fill: parent
            active: root.visible && !categoryLoader.visible && root.shellWallpaper !== null
                && root.GraphicsInfo.api !== GraphicsInfo.Software
            sourceComponent: Glass {
                backdrop: root.shellWallpaper
                radius: 0
                blurAmount: 0.85
                tint: 0
                edge: "transparent"
                scrim: 0.58
            }
        }
    }

    WorldPage {
        id: storeWorld
        objectName: "extensionsStoreWorld"
        androidHost: root.phoneLayout || narrowPortrait
        anchors.fill: parent
        visible: !categoryLoader.visible && !seeAll.visible
            && !tankoyomiConfiguration.visible && !management.visible
        medium: "Extensions"
        tvArrowHandler: root.tvMode && !root.installUrlOpen && !root.setup?.open ? root.handleStoreArrow : null
        prominentScrollBar: true
        contentBottomInset: root.bottomInset
        topBarBackOnly: true
        topBarTitle: qsTr("Extensions")
        topBarTitleFont: extensionsTitleFont.name
        onVisibleChanged: if (!visible) nuvioDrawer.close()
        backdrop: storeBackdrop
        onHomeRequested: root.backRequested()

        Column {
            id: header
            width: parent.width
            spacing: 12

            Item {
                id: localStoreActions
                visible: storeWorld.narrowPortrait && !root.actionsInPortraitHeader
                width: parent.width
                height: visible ? storeActions.height : 0
            }

            Item {
                id: indexLine
                visible: storeWorld.narrowPortrait
                width: parent.width
                height: indexActions.height

                Row {
                    id: indexActions
                    objectName: "extensionsSectionIndexActions"
                    readonly property real indexMaxWidth: parent.width
                    anchors.left: parent.left
                }
            }

            FeaturedCarousel {
                id: tributeHero
                width: parent.width
                height: Math.round(Math.max(width < 520 ? 160 : 236, Math.min(320, width * 0.24)))
                visible: slides.length > 0
                automationId: "extensionsTributeCarousel"
                androidHost: root.phoneLayout
                artworkOnly: true
                autoAdvance: !root.reducedMotion
                kicker: qsTr("Tributes")
                slides: root.tributes.map(tribute => ({
                    id: tribute.extensionId,
                    title: tribute.name,
                    art: tribute.extensionId === "com.colosseum.universe.cosmere"
                        ? Qt.resolvedUrl("../assets/extensions/house/cosmere.jpg") : tribute.banner
                }))
                onPrimaryClicked: index => {
                    const tribute = root.tributes[index]
                    if (tribute) root.tributeRequested(tribute)
                }
            }

            Item {
                id: headerActions
                width: parent.width
                height: nuvioTrigger.visible ? nuvioTrigger.height : installUrlButton.height

                KeyboardAction {
                    id: nuvioTrigger
                    objectName: "extensionsNuvioRepositoriesButton"
                    visible: root.nuvioRepositoryStore !== null
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, Math.min(272, parent.width - installUrlButton.width - 12))
                    height: 60
                    readonly property bool compact: width < 222
                    accessibleName: nuvioDrawer.visible ? qsTr("Hide Nuvio repositories") : qsTr("Show Nuvio repositories")
                    onTriggered: if (nuvioDrawer.visible) nuvioDrawer.close(); else nuvioDrawer.open()

                    Rectangle {
                        anchors.fill: parent
                        radius: 16
                        color: nuvioTrigger.interactionActive ? "#cf202839" : "#b8141923"
                        border.width: 1
                        border.color: nuvioTrigger.interactionActive ? theme.gold : "#8f829bc2"
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 11
                        spacing: 9
                        Image {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 32
                            source: "../assets/icons/nuvio-official.png"
                            sourceSize.width: 68
                            fillMode: Image.PreserveAspectFit
                        }
                        Column {
                            Layout.fillWidth: true
                            spacing: 4
                            Text {
                                text: nuvioTrigger.compact ? qsTr("Nuvio") : qsTr("Nuvio repositories")
                                color: theme.ink
                                font.family: theme.ui
                                font.pixelSize: theme.fontSize(15)
                                font.weight: Font.DemiBold
                            }
                            Text {
                                visible: !nuvioTrigger.compact
                                text: qsTr("Add a repository link")
                                color: "#b2c8ec"
                                font.family: theme.ui
                                font.pixelSize: theme.fontSize(12)
                            }
                        }
                        Image {
                            Layout.preferredWidth: 15
                            Layout.preferredHeight: 15
                            source: "../assets/icons/lucide/chevron-right.svg"
                            sourceSize.width: 30
                            rotation: nuvioDrawer.visible ? -90 : 90
                        }
                    }
                }

                ExtensionsActionButton {
                    id: installUrlButton
                    objectName: "extensionsInstallUrlButton"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 44
                    text: qsTr("Install from URL")
                    onClicked: root.openUrlInstaller()
                }
            }
        }

        Column {
            id: tierBoard
            x: sectionIndex.portraitMode ? 0 : root.width < 700 ? sectionIndex.closedWidth + 12
               : (sectionIndex.collapsed ? sectionIndex.closedWidth : sectionIndex.openWidth) + 28
            width: parent.width - x
            spacing: 28

            ExtensionGrid {
                id: essentialsRail
                title: qsTr("Essentials")
                automationId: "extensionsEssentialsRail"
                items: root.essentials
            }
            ExtensionGrid {
                id: moreSourcesRail
                title: qsTr("More Sources")
                items: root.moreSources
            }
            ExtensionGrid {
                id: enrichmentRail
                title: qsTr("Enrichment")
                items: root.enrichment
            }
            ExtensionGrid {
                id: cataloguesRail
                title: qsTr("Catalogues")
                items: root.catalogues
            }
            GenreMosaic {
                id: categoryMosaic
                objectName: "extensionsCategoryMosaic"
                visible: genres.length > 0
                title: qsTr("Categories")
                genres: root.categories
                columns: Math.max(1, Math.min(5, Math.floor(width / 158)))
                navigable: false
                onGenreClicked: index => {
                    root.rememberTvOpener(categoryLoader)
                    root.categoryName = root.categories[index].name
                }
            }
        }

        RowIndexSidebar {
            id: sectionIndex
            parent: storeWorld.pageFlickable.contentItem
            z: 2
            x: storeWorld.outerPageMargin
            pageFlick: storeWorld.pageFlickable
            portraitHeaderHost: indexActions
            flowHost: tierBoard
            worldName: qsTr("Extensions")
            contextLabel: ""
            automationPrefix: "extensionsRowIndex"
            currentOffset: storeWorld.parkGap
            rows: [
                { key: "essentials", title: essentialsRail.title, target: essentialsRail, iconSource: "../assets/icons/star.svg" },
                { key: "sources", title: moreSourcesRail.title, target: moreSourcesRail, iconSource: "../assets/icons/play.svg" },
                { key: "enrichment", title: enrichmentRail.title, target: enrichmentRail, iconSource: "../assets/icons/extensions.svg" },
                { key: "catalogues", title: cataloguesRail.title, target: cataloguesRail, iconSource: "../assets/icons/book-library.svg" }
            ]
            onRowRequested: target => storeWorld.parkRow(target)

            Rectangle {
                anchors.fill: parent
                z: -1
                visible: root.width < 700 && !sectionIndex.collapsed
                color: "#f217181e"
                radius: 14
            }
        }

        RowLayout {
            objectName: "extensionsDataSourceCredits"
            visible: root.nuvioRepositoryStore !== null
            width: parent.width
            spacing: 12

            Image {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                source: "../assets/addon-logos/tmdb.png"
                sourceSize.width: 80
                sourceSize.height: 80
                fillMode: Image.PreserveAspectFit
                Accessible.name: qsTr("TMDB")
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3

                Text {
                    text: qsTr("Data source credits")
                    color: theme.ink
                    font.family: theme.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: 13
                }

                Text {
                    Layout.fillWidth: true
                    text: qsTr("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }
            }
        }

        Text {
            visible: root.loading || root.loadError.length > 0
            width: parent.width
            text: root.loading ? qsTr("Loading community add-ons…")
                               : qsTr("Couldn’t load community add-ons. Try again later.")
            color: theme.inkDim
            font.family: theme.ui; font.pixelSize: 14
        }

        Text {
            visible: root.catalogue.length > 0
            width: parent.width
            text: qsTr("Community directory by Stremio Addons")
            color: Qt.rgba(1, 1, 1, 0.34)
            font.family: theme.ui; font.pixelSize: 12
        }
    }

    component ExtensionGrid: ExtensionsStoreRail {
        id: rail
        essentialsLayout: true
        canSeeAll: false
        limitArtworkToViewport: root.limitArtworkToViewport
        artworkActive: root.rowArtworkActive(rail)
        installedFn: root.isInstalled
        disabledFn: root.isDisabled
        busy: root.busy
        revision: root.revision
        onAddonActivated: addon => root.installEssential(addon)
        onAddonConfigured: addon => root.configureEssential(addon)
        onAddonRemoved: addon => management.requestRemoval(root.essentialInstanceIndices(addon))
        onCatalogueRequested: addon => root.browseCatalogue(addon)
    }

    Popup {
        id: nuvioDrawer
        objectName: "extensionsNuvioRepositoryDrawer"
        parent: root
        readonly property real viewportTop: storeWorld.pageFlickable.y + 8
        readonly property real viewportBottom: root.height - root.bottomInset
        readonly property real triggerBottom: storeWorld.pageFlickable.y + header.y
            + headerActions.y + nuvioTrigger.y + nuvioTrigger.height - storeWorld.viewportContentY
        readonly property real anchorY: Math.max(viewportTop, triggerBottom + 12)
        x: storeWorld.outerPageMargin
        y: Math.max(viewportTop, Math.min(anchorY, viewportBottom - height))
        width: Math.max(0, Math.min(640, root.width - 2 * storeWorld.outerPageMargin))
        height: Math.min(nuvioBar.implicitHeight, Math.max(160, viewportBottom - anchorY),
                         Math.max(0, viewportBottom - viewportTop))
        padding: 0
        focus: true
        popupType: Popup.Item
        closePolicy: Popup.CloseOnEscape
        background: Glass {
            backdrop: storeBackdrop
            radius: 18
            scrim: 0.56
        }
        onOpened: Qt.callLater(nuvioBar.focusAddress)
        onClosed: {
            if (storeWorld.visible && !root.installUrlOpen) {
                if (triggerBottom > viewportTop && triggerBottom <= viewportBottom)
                    nuvioTrigger.forceActiveFocus(Qt.TabFocusReason)
                else
                    root.takeKeyboardFocus()
            }
        }
        contentItem: Flickable {
            id: repoScroll
            KeyboardSpatialNavigator {
                id: repoNav
                parent: repoScroll
                root: root.tvMode ? parent : null
                editableVerticalExit: true
            }
            Keys.onPressed: event => { if (root.tvMode) event.accepted = repoNav.handleTitleArrow(event) }
            contentWidth: width
            contentHeight: nuvioBar.height
            clip: true
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: HouseScrollBar {
                flick: repoScroll
                prominent: true
            }

            NuvioRepositoriesBar {
                id: nuvioBar
                objectName: "nuvioRepositoriesBar"
                width: repoScroll.width
                store: root.nuvioRepositoryStore
                onCloseRequested: nuvioDrawer.close()
            }
        }
    }

    Loader {
        id: categoryLoader
        anchors.fill: parent
        z: 10
        active: root.selectedCategory !== null
        visible: active && !root.managingInstalled && !tankoyomiConfiguration.visible
        onLoaded: Qt.callLater(root.takeKeyboardFocus)
        onVisibleChanged: if (visible) Qt.callLater(root.takeKeyboardFocus)
        sourceComponent: GenrePage {
            id: categoryPage
            objectName: "extensionsCategoryPage"
            backdrop: root.shellWallpaper
            bottomInset: root.bottomInset
            genreName: root.categoryName
            genreTitle: genreName.charAt(0).toUpperCase() + genreName.slice(1)
            genreContext: qsTr("EXTENSIONS · ")
            genreKind: qsTr("CATEGORY")
            siblingGenres: root.categories.map(category => category.name)
            filterPlaceholder: qsTr("Search this category")
            readonly property var categoryAddons: root.selectedCategory ? root.selectedCategory.all : []
            readonly property var results: filterText.trim().length
                ? StoreApi.search(categoryAddons, filterText) : categoryAddons
            readonly property var artwork: {
                var logos = []
                for (const addon of categoryAddons) {
                    if (addon.logo && !logos.includes(addon.logo))
                        logos.push(addon.logo)
                    if (logos.length === 6) break
                }
                return logos
            }
            genreData: ({ count: results.length, desc: "", cards: results, montage: artwork })
            catalogSummary: qsTr("%n add-on(s)", "", results.length)
            loading: false
            resultDelegate: ExtensionsStoreCard {
                id: categoryCard
                property alias card: categoryCard.addon
                essentialsLayout: true
                installed: { root.revision; return root.isInstalled(addon) }
                disabled: { root.revision; return root.isDisabled(addon) }
                busy: root.busy[addon.slug] === true
                onActivated: root.installEssential(addon)
                onConfigureRequested: root.configureEssential(addon)
                onRemoveRequested: management.requestRemoval(root.essentialInstanceIndices(addon))
            }
            onGenreRequested: name => root.categoryName = name
            onBackRequested: root.requestEscape()
            onMinimizeRequested: root.minimizeRequested()
            onFullscreenRequested: root.fullscreenRequested()
            onCloseRequested: root.closeRequested()
        }
    }

    ExtensionsSeeAllPage {
        id: seeAll
        anchors.fill: parent
        z: 10
        row: root.seeAllRow
        searching: root.searching
        pool: root.searchPool
        installedFn: root.isInstalled
        disabledFn: root.isDisabled
        busy: root.busy
        revision: root.revision
        bottomInset: root.bottomInset
        onAddonActivated: addon => root.installEssential(addon)
        onAddonConfigured: addon => root.configureEssential(addon)
        onAddonRemoved: addon => management.requestRemoval(root.essentialInstanceIndices(addon))
        onCatalogueRequested: addon => root.browseCatalogue(addon)
        onBackRequested: root.closeBrowse()
        onVisibleChanged: if (visible) Qt.callLater(seeAll.takeKeyboardFocus)
                          else if (!root.tvMode) Qt.callLater(root.takeKeyboardFocus)
    }

    ExtensionsInstalledPage {
        id: management
        objectName: "extensionsInstalledPage"
        anchors.fill: parent
        z: 10
        visible: root.managingInstalled && !tankoyomiConfiguration.visible
        titleFont: extensionsTitleFont.name
        bottomInset: root.bottomInset
        entries: root.installedEntries
        capabilitiesFor: root.manifestResources
        instanceLabelFor: root.instanceLabel
        configurableFor: root.canConfigure
        onBackRequested: {
            root.managingInstalled = false
            if (!root.restoreTvOpener(management)) Qt.callLater(root.takeKeyboardFocus)
        }
        onToggleRequested: (entry) => root.toggleInstalled(entry)
        onConfigureRequested: (entry) => root.configureInstalled(entry)
        onRemoveRequested: (entry) => root.removeInstalled(entry)
    }

    Row {
        id: storeActions
        parent: root.actionsInPortraitHeader ? storeWorld.shellTopBar.shelfIndexHeaderHost
            : storeWorld.narrowPortrait ? localStoreActions : root
        anchors.right: parent === root ? extensionsWindowControls.left
            : parent === localStoreActions ? localStoreActions.right : undefined
        anchors.rightMargin: parent === root && extensionsWindowControls.visible ? 24 : 0
        y: parent === root ? extensionsWindowControls.y + (extensionsWindowControls.height - height) / 2 : 0
        z: 15
        visible: storeWorld.visible
        spacing: 10

        KeyboardAction {
            id: installedButton
            objectName: "extensionsInstalledButton"
            width: installedLabel.implicitWidth + 30
            height: 44
            accessibleName: qsTr("Installed add-ons")
            onTriggered: root.openInstalled(0)
            Rectangle {
                anchors.fill: parent
                radius: 12
                color: installedButton.interactionActive ? theme.glassHi : theme.glassTint
                border.width: 1
                border.color: installedButton.interactionActive ? theme.gold : theme.edge
            }
            Text {
                id: installedLabel
                anchors.centerIn: parent
                text: qsTr("Installed")
                font.family: extensionsTitleFont.name || theme.display
                font.pixelSize: theme.fontSize(17)
                font.weight: Font.DemiBold
                color: installedButton.interactionActive ? theme.gold : theme.ink
            }
        }
        KeyboardAction {
            id: storeSearch
            objectName: "extensionsSearchButton"
            width: 44
            height: 44
            accessibleName: qsTr("Search add-ons")
            onTriggered: root.openBrowse(null, true)
            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                sourceSize.width: 44
                sourceSize.height: 44
                source: "../assets/icons/search.svg"
                opacity: storeSearch.interactionActive ? 1 : 0.74
            }
        }
    }
    HouseWindowControls {
        id: extensionsWindowControls
        objectPrefix: "extensionsWindow"
        anchors.right: parent.right; anchors.rightMargin: theme.margin
        y: 46
        z: 15
        controlsAllowed: !tankoyomiConfiguration.visible && !categoryLoader.visible
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onQuitRequested: root.closeRequested()
    }

    Rectangle {
        visible: root.installError.length > 0
        z: 15
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom; anchors.bottomMargin: 40
        width: Math.min(errorText.implicitWidth + 44, parent.width - 120); height: 44; radius: 22
        color: Qt.rgba(0.045, 0.05, 0.075, 0.96)
        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.14)
        Text {
            id: errorText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 44)
            elide: Text.ElideRight
            text: root.installError
            color: theme.ink
            font.family: theme.ui; font.pixelSize: 13
        }
    }

    // A Loader, not a static child: naming ExtensionsSetupSheet here would pull QtWebEngine into
    // the Android build, where it does not exist, and the whole Store would fail to load.
    Loader {
        id: setupLoader
        anchors.fill: parent
        visible: !root.tvMode || item?.open === true
        z: 20
        source: root.setupSheetSource
    }
    Connections {
        target: setupLoader.item
        function onCloseRequested() { root.closeSetup() }
        function onEnableRequested(url) {
            if (!root.setup || !root.setup.open) return
            if (root.enableInstalledUrl(url)) root.closeSetup()
            else root.setup.status = qsTr("Couldn't enable the add-on. Try again in Your Add-ons.")
        }
        function onInstallRequested(url) {
            if (!root.setup || !root.setup.open || !root.registry) return
            root.setup.pendingUrl = root.registry.normalizeUrl(url)
            if (!root.setup.pendingUrl.length) {
                root.setup.status = qsTr("That isn't a valid add-on address.")
                return
            }
            if (root.replacingInstance && root.setup.pendingUrl !== root.replacingInstance.url
                    && root.registry.isInstalled(root.setup.pendingUrl)) {
                root.setup.status = qsTr("That configuration is already installed. Choose a different configuration.")
                return
            }
            var operation = {
                kind: "setup",
                // Catalogue IDs can lag the live manifest (Comet does). Only a
                // deliberate replacement must retain its installed identity.
                expectedId: root.replacingInstance ? String(root.replacingInstance.id) : "",
                setupGeneration: root.setupGeneration,
                replacingUrl: root.replacingInstance ? root.replacingInstance.url : "",
                replacingEnabled: root.replacingInstance ? root.replacingInstance.enabled : true
            }
            if (!root.beginInstall(root.setup.pendingUrl, operation)) return
            root.registry.install(url)
        }
    }

    Dialog {
        id: tankorentConfiguration
        objectName: "tankorentConfiguration"
        parent: root
        anchors.centerIn: parent
        modal: true
        title: qsTr("Tankorent")
        standardButtons: Dialog.Close
        onOpened: tankorentNyaaSwitch.forceActiveFocus()
        onClosed: root.restoreTvOpener(tankorentConfiguration.contentItem)
        Shortcut {
            sequences: ["Select", "Return", "Enter"]
            enabled: root.tvMode && tankorentConfiguration.opened
                && tankorentConfiguration.standardButton(Dialog.Close)?.activeFocus === true
            onActivated: tankorentConfiguration.standardButton(Dialog.Close).click()
        }
        contentItem: Column {
            KeyboardSpatialNavigator {
                id: tankorentNav
                parent: tankorentConfiguration.contentItem.parent
                root: root.tvMode ? parent : null
            }
            Keys.onPressed: event => { if (root.tvMode) event.accepted = tankorentNav.handleTitleArrow(event) }
            Switch {
                id: tankorentNyaaSwitch
                KeyNavigation.down: root.tvMode ? tankorentAbbSwitch : null
                objectName: "tankorentNyaaSwitch"
                text: qsTr("Nyaa manga volumes")
                checked: root.registry?.tankorentNyaaSelected === true
                onToggled: {
                    if (!root.registry?.setTankorentNyaaSelected(checked)) {
                        checked = Qt.binding(function() { return root.registry?.tankorentNyaaSelected === true })
                        root.showInstallError(qsTr("Couldn't save the Nyaa setting. Try again."))
                    }
                }
            }
            Switch {
                id: tankorentAbbSwitch
                KeyNavigation.up: root.tvMode ? tankorentNyaaSwitch : null
                KeyNavigation.down: root.tvMode ? tankorentGetComicsSwitch : null
                objectName: "tankorentAbbSwitch"
                text: qsTr("AudioBookBay audiobooks")
                checked: root.registry?.tankorentAbbSelected === true
                onToggled: {
                    if (!root.registry?.setTankorentAbbSelected(checked)) {
                        checked = Qt.binding(function() { return root.registry?.tankorentAbbSelected === true })
                        root.showInstallError(qsTr("Couldn't save the AudioBookBay setting. Try again."))
                    }
                }
            }
            Switch {
                id: tankorentGetComicsSwitch
                KeyNavigation.up: root.tvMode ? tankorentAbbSwitch : null
                KeyNavigation.down: root.tvMode ? tankorentLibgenSwitch : null
                objectName: "tankorentGetComicsSwitch"
                text: qsTr("GetComics direct downloads")
                checked: root.registry?.tankorentGetComicsSelected === true
                onToggled: {
                    if (!root.registry?.setTankorentGetComicsSelected(checked)) {
                        checked = Qt.binding(function() { return root.registry?.tankorentGetComicsSelected === true })
                        root.showInstallError(qsTr("Couldn't save the GetComics setting. Try again."))
                    }
                }
            }
            Switch {
                id: tankorentLibgenSwitch
                KeyNavigation.up: root.tvMode ? tankorentGetComicsSwitch : null
                KeyNavigation.down: root.tvMode ? tankorentConfiguration.standardButton(Dialog.Close) : null
                objectName: "tankorentLibgenSwitch"
                text: qsTr("LibGen books")
                checked: root.registry?.tankorentLibgenSelected === true
                onToggled: {
                    if (!root.registry?.setTankorentLibgenSelected(checked)) {
                        checked = Qt.binding(function() { return root.registry?.tankorentLibgenSelected === true })
                        root.showInstallError(qsTr("Couldn't save the LibGen setting. Try again."))
                    }
                }
            }
        }
    }

    // Tankoyomi's own settings (source languages and providers), from its House tile.
    TankoyomiConfigurationPage {
        id: tankoyomiConfiguration
        anchors.fill: parent
        z: 30
        visible: root.configuringExtensionId === "colosseum.well.tankoyomi"
        backdrop: storeBackdrop
        onBackRequested: root.closeConfiguration()
        onSearchClicked: root.searchClicked()
        onMinimizeRequested: root.minimizeRequested()
        onFullscreenRequested: root.fullscreenRequested()
        onCloseRequested: root.closeRequested()
    }

    // A catalogue-independent entry point into the existing native preview/install flow.
    Item {
        id: urlInstallOverlay
        objectName: "extensionsInstallUrlOverlay"
        anchors.fill: parent
        z: 40
        visible: root.installUrlOpen && !(root.tvMode && root.setup?.open)
        focus: !root.tvMode && visible
        Keys.onEscapePressed: root.closeUrlInstaller()
        KeyboardSpatialNavigator {
            id: urlNav
            root: root.tvMode ? parent : null
            editableVerticalExit: true
        }
        Keys.onPressed: event => { if (root.tvMode) event.accepted = urlNav.handleTitleArrow(event) }

        Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.72) }
        MouseArea { anchors.fill: parent; onClicked: root.closeUrlInstaller() }

        Rectangle {
            id: urlInstallPanel
            objectName: "extensionsInstallUrlDialog"
            anchors.centerIn: parent
            width: Math.min(parent.width - 32, 540)
            height: Math.min(parent.height - 24,
                             root.installUrlPreviewReady ? 488 : 358)
            radius: 24
            color: "#141820"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.22)
            MouseArea { anchors.fill: parent; onClicked: {} }

            Column {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 26
                spacing: 12

                Item {
                    width: parent.width; height: 37
                    Text {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: "Install from URL"
                        color: theme.ink
                        font.family: theme.display; font.pixelSize: 28; font.weight: Font.DemiBold
                    }
                    Rectangle {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: 16
                        color: closeUrlAction.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06)
                        Text { anchors.centerIn: parent; text: "×"; color: theme.inkDim; font.pixelSize: 22 }
                        KeyboardAction {
                            id: closeUrlAction
                            objectName: "extensionsInstallUrlClose"
                            anchors.fill: parent; focusRadius: 16
                            accessibleName: "Close install from URL"
                            onTriggered: root.closeUrlInstaller()
                        }
                    }
                }
                Text {
                    width: parent.width
                    text: "Add a Stremio-compatible extension, even if it isn't in the Store."
                    color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 14
                    wrapMode: Text.WordWrap
                }
                Text {
                    text: "ADD-ON ADDRESS"
                    color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold
                }
                Rectangle {
                    width: parent.width; height: 50; radius: 14
                    color: Qt.rgba(1, 1, 1, 0.055)
                    border.width: 1
                    border.color: urlInput.activeFocus ? theme.gold : Qt.rgba(1, 1, 1, 0.18)
                    TextField {
                        id: urlInput
                        objectName: "extensionsInstallUrlField"
                        anchors.fill: parent
                        leftPadding: 15; rightPadding: 15
                        color: theme.ink
                        placeholderText: "https://example.com/manifest.json"
                        placeholderTextColor: theme.inkDimmer
                        font.family: theme.ui; font.pixelSize: 13
                        background: null
                        selectByMouse: true
                        // Qt 6.9+ intercepts mouse, touch and keyboard context requests.
                        ContextMenu.menu: ExtensionsTextMenu {
                            id: urlTextMenu
                            editor: urlInput
                        }
                        enabled: !root.installUrlPreviewing && !root.installUrlInstalling
                        onAccepted: root.previewInstallUrl()
                        Keys.onSelectPressed: event => {
                            event.accepted = root.tvMode
                            if (event.accepted && !event.isAutoRepeat) Qt.inputMethod.show()
                        }
                        onTextChanged: {
                            root.installUrlManifest = null
                            root.installUrlComplete = false
                            root.installUrlError = ""
                        }
                        Keys.onEscapePressed: root.closeUrlInstaller()
                    }
                }
                Text {
                    width: parent.width
                    text: "HTTPS and stremio:// links are supported."
                    color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 12
                }
                Rectangle {
                    visible: root.installUrlPreviewReady
                    width: parent.width; height: 132; radius: 16
                    color: Qt.rgba(1, 1, 1, 0.045)
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.12)
                    Row {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.top: parent.top; anchors.margins: 14
                        spacing: 13
                        AddonLogo {
                            id: installPreviewLogo
                            objectName: "extensionsInstallPreviewLogo"
                            size: 52
                            addonId: root.installUrlManifest ? String(root.installUrlManifest.id || "") : ""
                            addonName: root.installUrlManifest ? String(root.installUrlManifest.name || "") : ""
                            manifestLogo: root.installUrlManifest ? String(root.installUrlManifest.logo || "") : ""
                            preferManifestLogo: true
                            waitForArtworkResolution: true
                        }
                        Column {
                            width: parent.width - 65; spacing: 5
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: root.installUrlManifest
                                      ? String(root.installUrlManifest.name || "Unnamed extension") : ""
                                color: theme.ink
                                font.family: theme.ui; font.pixelSize: 16; font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap
                                maximumLineCount: 2; elide: Text.ElideRight
                                text: root.installUrlManifest
                                      ? String(root.installUrlManifest.description || "No description provided.") : ""
                                color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                            }
                        }
                    }
                    Text {
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.bottom: parent.bottom; anchors.margins: 14
                        elide: Text.ElideRight
                        text: "Provides: " + root.manifestResources(root.installUrlManifest)
                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                    }
                }
                Text {
                    visible: root.installUrlError.length > 0
                    width: parent.width
                    text: root.installUrlError
                    color: "#ffb4ab"
                    font.family: theme.ui; font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Text {
                    visible: root.installUrlComplete
                    text: "Added to your extensions."
                    color: theme.gold
                    font.family: theme.ui; font.pixelSize: 13
                }
            }
            Row {
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: 26
                spacing: 10
                Rectangle {
                    width: 102; height: 42; radius: 21
                    color: cancelUrlAction.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.065)
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.17)
                    Text {
                        anchors.centerIn: parent; text: "Cancel"
                        color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                    }
                    KeyboardAction {
                        id: cancelUrlAction
                        objectName: "extensionsInstallUrlCancel"
                        anchors.fill: parent; focusRadius: 21
                        accessibleName: "Cancel URL installation"
                        onTriggered: root.closeUrlInstaller()
                    }
                }
                Rectangle {
                    width: 154; height: 42; radius: 21
                    color: theme.gold
                    opacity: installUrlPrimary.enabled ? 1 : 0.46
                    Text {
                        anchors.centerIn: parent
                        text: root.installUrlComplete ? "Done"
                              : (root.installUrlPreviewing
                                 || (root.installUrlManifest !== null && !root.installUrlPreviewReady)) ? "Checking…"
                              : root.installUrlInstalling ? "Installing…"
                              : root.installUrlManifest
                                ? (root.registry?.isInstalled(root.installUrlNormalized)
                                   ? "Already installed"
                                   : root.needsSetup(root.installUrlManifest) ? "Set up add-on" : "Install add-on")
                                : "Preview add-on"
                        color: "#17150f"
                        font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    KeyboardAction {
                        id: installUrlPrimary
                        objectName: "extensionsInstallUrlConfirm"
                        anchors.fill: parent; focusRadius: 21; focusPrimary: true
                        enabled: !root.installUrlPreviewing && !root.installUrlInstalling
                                 && (root.installUrlComplete
                                     || (root.installUrlPreviewReady
                                         && !root.registry?.isInstalled(root.installUrlNormalized))
                                     || (root.installUrlManifest === null
                                         && urlInput.text.trim().length > 0))
                        accessibleName: root.installUrlComplete ? "Done"
                                         : root.installUrlManifest !== null && !root.installUrlPreviewReady
                                           ? "Checking add-on artwork"
                                         : root.installUrlManifest ? "Install add-on" : "Preview add-on"
                        onTriggered: {
                            if (root.installUrlComplete) root.closeUrlInstaller()
                            else if (root.installUrlManifest) {
                                if (root.needsSetup(root.installUrlManifest)) root.configurePreviewedUrl()
                                else root.installPreviewedUrl()
                            }
                            else root.previewInstallUrl()
                        }
                    }
                }
            }
        }
    }
}
