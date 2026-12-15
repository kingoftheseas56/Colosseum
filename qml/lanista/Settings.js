function commands() {
    const target = {instance: "opaque instance from settings.extensions", revision: "current registry revision"}
    return [
        { name: "settings.set-extension-enabled", strict: true, description: "Enable or disable one installed extension.",
          arguments: Object.assign({}, target, {enabled: "required boolean"}), returns: "revision, instance, enabled, index" },
        { name: "settings.move-extension", strict: true, description: "Move one installed extension in registry order.",
          arguments: Object.assign({}, target, {index: "absolute registry position OR supply world and direction", world: "world from settings.extensions", direction: "up or down within world"}), returns: "revision, instance, enabled, index" },
        { name: "settings.remove-extension", strict: true, description: "Uninstall one non-core registry extension.",
          arguments: Object.assign({}, target, {confirm: "required true"}), returns: "revision, instance, removed" },
        { name: "settings.state", description: "Read shell motion, content policy and settings navigation state",
          arguments: {}, returns: "Session motion preference, content policy and open surfaces" },
        { name: "settings.set-reduced-motion", description: "Set reduced motion for this application instance",
          arguments: { enabled: "required boolean" }, returns: "Acceptance and current reduced-motion value" },
        { name: "settings.open", description: "Open an existing settings or network surface",
          arguments: { page: "required string: wallpaper, extensions, dlna, home-servers or watch-party",
                       world: "optional wallpaper slot: Home, Tankoban, Biblio or Theatre (default Home)" },
          returns: "Accepted page request; poll settings.state for current surface state" },
        { name: "settings.extensions", description: "Inspect installed extensions in registry order",
          arguments: { offset: "optional zero-based integer, default 0" },
          returns: "Registry revision, count and up to 32 rows with manifest IDs and enabled/core flags" },
        { name: "settings.network-state", description: "Read local state for LAN sharing, home servers and Watch Party",
          arguments: {}, returns: "Feature availability and current connection or sharing state" }
    ]
}

function settingsState(win) {
    return {
        reducedMotion: win.reducedMotion,
        showExplicit: contentPreferences.showExplicit,
        wallpaperPickerOpen: wallpaperLayer.active,
        wallpaperWorld: wallpaperLayer.active ? wallpaperLayer.targetWorld : null,
        extensionsOpen: extensionsLayer.active,
        syncCenterOpen: syncCenterLayer.active,
        homeServersNavigationPending: win.vaultServerConnectionsPending,
        dlnaPopupOpen: dlnaSharePopup.visible,
        watchPartyJoinOpen: watchPartyJoinSheet.opened
    }
}

function openPage(win, args) {
    if (args.world !== undefined && args.page !== "wallpaper")
        return { error: "BAD_ARGUMENT", message: "world is only supported for the wallpaper picker." }

    switch (args.page) {
    case "wallpaper": {
        const world = args.world === undefined ? "Home" : args.world
        if (["Home", "Tankoban", "Biblio", "Theatre"].indexOf(world) < 0)
            return { error: "BAD_ARGUMENT", message: "Unknown wallpaper slot." }
        if (wallpaperLayer.active && wallpaperLayer.targetWorld !== world)
            win.closeWallpaperSearch()
        win.openWallpaperSearch(world)
        break
    }
    case "extensions":
        if (typeof Extensions === "undefined" || !Extensions)
            return { error: "UNAVAILABLE", message: "Extensions are unavailable in this application instance." }
        win.openExtensionsPage()
        break
    case "dlna":
        if (!dlnaSharePopup.available)
            return { error: "UNAVAILABLE", message: "LAN sharing is unavailable in this application instance." }
        dlnaSharePopup.open()
        break
    case "home-servers":
        if (typeof HomeServers === "undefined" || !HomeServers)
            return { error: "UNAVAILABLE", message: "Home Servers are unavailable in this application instance." }
        win.openVaultServerConnections()
        break
    case "watch-party": {
        if (typeof WatchPartyUi === "undefined" || !WatchPartyUi)
            return { error: "UNAVAILABLE", message: "Watch Party is unavailable in this application instance." }
        const open = function() {
            if (!watchPartyJoinSheet.visible)
                watchPartyJoinSheet.openSheet()
        }
        if (!win.guardNamedCollectionsNavigation(open))
            open()
        break
    }
    default:
        return { error: "BAD_ARGUMENT", message: "Unknown settings page." }
    }

    return { accepted: true, page: args.page, state: settingsState(win) }
}

function instanceId(entry) {
    return entry.transportUrl ? Qt.md5("extension:" + entry.transportUrl) : null
}

function editable(entry) {
    return !entry.core && /^(?:https?|colosseum):\/\//i.test(entry.transportUrl)
}

function changeExtension(command, args) {
    const invalid = {error: "INVALID_ARGUMENT", message: "Use an exact instance, revision and the documented arguments."}
    if (typeof Extensions === "undefined" || !Extensions)
        return {error: "UNAVAILABLE", message: "Extension registry unavailable."}
    if (!Number.isSafeInteger(args.revision) || typeof args.instance !== "string" || !/^[a-f0-9]{32}$/.test(args.instance))
        return invalid
    if (Extensions.revision !== args.revision)
        return {error: "STALE_TARGET", message: "Refresh settings.extensions before retrying."}
    const before = Extensions.installed()
    const matches = before.filter(entry => instanceId(entry) === args.instance)
    if (!matches.length) return {error: "NOT_FOUND", message: "Extension no longer installed."}
    if (matches.length !== 1 || !editable(matches[0]))
        return {error: "WRONG_STATE", message: "This instance cannot be changed."}
    const url = matches[0].transportUrl
    const remove = command === "settings.remove-extension"
    const move = command === "settings.move-extension"
    if (matches[0].id === "colosseum.vinyl.ytdlp" && !remove)
        return {error: "WRONG_STATE", message: "The Vinyl resolver supports uninstall only."}
    let destination = null
    if (remove) {
        if (args.confirm !== true) return invalid
        Extensions.removeInstance(url)
    } else if (move) {
        if (args.direction !== undefined || args.world !== undefined) {
            if (args.index !== undefined || !["up", "down"].includes(args.direction)
                    || !ExtCatalog.inWorld(matches[0], args.world)) return invalid
            destination = ExtCatalog.moveDestination(before, args.world, url, args.direction === "up" ? -1 : 1)
            if (!destination) return {error: "WRONG_STATE", message: "No adjacent well in this world."}
        } else {
            if (!Number.isInteger(args.index) || args.index < 0 || args.index >= before.length
                    || !editable(before[args.index])) return invalid
            destination = {transportUrl: url, index: args.index}
        }
        const movers = before.filter(item => item.transportUrl === destination.transportUrl)
        if (movers.length !== 1 || !editable(movers[0]) || !editable(before[destination.index])) return invalid
        Extensions.moveInstanceTo(destination.transportUrl, destination.index)
    } else {
        if (typeof args.enabled !== "boolean") return invalid
        Extensions.setEnabledInstance(url, args.enabled)
    }
    const after = Extensions.installed()
    const index = after.findIndex(entry => entry.transportUrl === url)
    if (remove ? index !== -1 : index < 0 || (move
            ? !after[destination.index] || after[destination.index].transportUrl !== destination.transportUrl
            : after[index].enabled !== args.enabled))
        return {error: "SAVE_FAILED", message: "The registry did not apply the requested change."}
    if (remove) return {instance: args.instance, revision: Extensions.revision, removed: true}
    return {instance: args.instance, revision: Extensions.revision, index: index, enabled: after[index].enabled}
}

function extensionsState(args) {
    const offset = args.offset === undefined ? 0 : args.offset
    if (!Number.isSafeInteger(offset) || offset < 0)
        return { error: "BAD_ARGUMENT", message: "offset must be a non-negative integer." }

    if (typeof Extensions === "undefined" || !Extensions)
        return { error: "UNAVAILABLE", message: "The installed extension registry is unavailable." }

    const installed = Extensions.installed()
    const items = []
    const end = Math.min(offset + 32, installed.length)
    for (let i = offset; i < end; ++i) {
        const entry = installed[i]
        const id = String(entry.id || "")
        // Transport URLs may contain credentials. Manifest IDs identify an add-on
        // family and can repeat when it has multiple configured installations.
        items.push({
            worlds: ExtCatalog.worldsFor(entry), well: ExtCatalog.isWell(entry),
            canRemove: editable(entry), canToggle: editable(entry) && id !== "colosseum.vinyl.ytdlp",
            instance: instanceId(entry), editable: editable(entry), index: i,
            id: /^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/.test(id) ? id : null,
            enabled: entry.enabled === true,
            core: entry.core === true
        })
    }
    return { revision: Extensions.revision, count: installed.length,
             nextOffset: end < installed.length ? end : null, items: items }
}

function networkState() {
    const servers = typeof HomeServers !== "undefined" ? HomeServers : null
    const party = typeof WatchPartyUi !== "undefined" ? WatchPartyUi : null
    return {
        dlna: {
            available: dlnaSharePopup.available,
            networkIdentificationSupported: dlnaSharePopup.networkIdentificationSupported,
            enabled: dlnaSharePopup.isOn,
            running: dlnaSharePopup.isRunning,
            busy: dlnaSharePopup.isBusy,
            approvalRequired: dlnaSharePopup.approvalRequired,
            itemCount: dlnaSharePopup.itemCount
        },
        homeServers: servers ? {
            available: servers.available,
            busy: servers.busy,
            connectionCount: servers.connections.length
        } : { available: false },
        watchParty: party ? {
            available: party.serviceConfigured,
            phase: party.phase,
            busy: party.busy,
            inRoom: party.inRoom,
            transportState: party.transportState,
            localSourceReady: party.localSourceReady,
            participantCount: party.participantCount
        } : { available: false }
    }
}

function run(win, command, args) {
    args = args || {}
    switch (command) {
    case "settings.state":
        return settingsState(win)
    case "settings.set-reduced-motion":
        if (typeof args.enabled !== "boolean")
            return { error: "BAD_ARGUMENT", message: "enabled must be a boolean." }
        win.reducedMotion = args.enabled
        return { accepted: true, reducedMotion: win.reducedMotion }
    case "settings.open":
        return openPage(win, args)
    case "settings.extensions":
        return extensionsState(args)
    case "settings.set-extension-enabled":
    case "settings.move-extension":
    case "settings.remove-extension":
        return changeExtension(command, args)
    case "settings.network-state":
        return networkState()
    default:
        return { error: "UNKNOWN_COMMAND", message: "Unknown settings command." }
    }
}
