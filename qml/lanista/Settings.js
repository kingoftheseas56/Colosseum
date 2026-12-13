function commands() {
    return [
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
    case "settings.network-state":
        return networkState()
    default:
        return { error: "UNKNOWN_COMMAND", message: "Unknown settings command." }
    }
}
