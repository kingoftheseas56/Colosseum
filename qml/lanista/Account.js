function commands() {
    const world = "required string, theatre, tankoban or biblio"
    return [
        { name: "account.status", description: "Read redacted local profile and account status",
          arguments: {}, returns: "Account mode, busy state, onboarding and sync status, and history settings" },
        { name: "account.library", description: "Read the saved Library count and tab state for a world",
          arguments: { world: world }, returns: "world, entryCount, ready, open" },
        { name: "account.open-library", description: "Navigate to a world's Library tab",
          arguments: { world: world }, returns: "accepted, world, ready, open; retry this command when ready is false" },
        { name: "account.history", description: "Read the local history record counts and History page state",
          arguments: {}, returns: "recordCount, completedCount, ready, open" },
        { name: "account.open-history", description: "Open the local History page",
          arguments: {}, returns: "accepted, ready, open; poll account.history if still loading" },
        { name: "account.collections", description: "Read collection and member counts and Collections page state",
          arguments: {}, returns: "collectionCount, memberCount, open, overview, selectedMemberCount, hasUnsavedChanges" },
        { name: "account.open-collections", description: "Open the personal Collections overview",
          arguments: {}, returns: "accepted, open, overview; read account.collections for counts" }
    ]
}

function fail(code, message) {
    return { error: code, message: message }
}

function status() {
    if (typeof AccountController === "undefined" || !AccountController)
        return fail("UNAVAILABLE", "The account controller is unavailable.")
    const preferences = typeof ProfilePreferences !== "undefined" ? ProfilePreferences : null
    return { mode: AccountController.mode, busy: AccountController.busy,
             onboardingRequired: AccountController.onboardingRequired,
             accountFeaturesAvailable: AccountController.accountFeaturesAvailable,
             syncState: AccountController.syncState, restoreStage: AccountController.restoreStage,
             historySettings: preferences ? {
                 rememberSearchHistory: preferences.rememberSearchHistory,
                 keepActivityHistory: preferences.keepActivityHistory,
                 syncActivityHistory: preferences.syncActivityHistory
             } : null }
}

function worldLoader(medium) {
    for (let i = 0; i < worldRepeater.count; ++i) {
        const loader = worldRepeater.itemAt(i)
        if (loader && loader.mode === medium) return loader
    }
    return null
}

function libraryCovered(win, shell) {
    return win.fullWindowPageOpen || shell.taskbarOpen || shell.profileActive
        || shell.historyStatsActive || shell.downloadsActive || shell.vaultActive
        || shell.extensionsActive || shell.updateActive || shell.syncCenterActive
        || shell.yourFeriaActive || shell.developerToolsActive || shell.feriaActive
        || shell.searchActive || shell.worldSearchActive || shell.universeActive
        || shell.onePieceArcActive || shell.continueSeeAllActive || shell.genreActive
        || shell.genreIndexActive || shell.biblioGenreActive || shell.biblioGenreIndexActive
        || shell.theatreGenreActive || shell.theatreGenreIndexActive
}

function libraryView(win, medium, world) {
    const loader = worldLoader(medium)
    const ready = !!(loader && loader.status === Loader.Ready && loader.item)
    return { world: world, ready: ready,
             open: ready && loader.visible && loader.item.activeTab === "library"
                 && worldStack.visible && !libraryCovered(win, win.shellEscapeState()) }
}

function historyView() {
    const page = historyStatsLayer.status === Loader.Ready ? historyStatsLayer.item : null
    return { ready: !!page, open: !!page && historyStatsLayer.active && page.activeSection === "history" }
}

function collectionsView() {
    return { open: collectionsPanel.showing,
             overview: collectionsPanel.showing && !collectionsPanel.collectionId }
}

function navigationBlock(shell) {
    if (shell.transitioning || shell.bootVisible || shell.accountHostVisible || shell.feedbackActive
            || shell.identityCeremonyOpen || shell.watchPartyJoinOpen || shell.stremioSyncOpen
            || shell.wallpaperActive || shell.dlnaPopupVisible || shell.accountFlyoutVisible || shell.accountCenterVisible
            || shell.openRecentOpen
            || shell.collectionsModalOpen || collectionsPanel.pendingChanges)
        return fail("WRONG_TARGET", "Finish the active dialog or collection edit before navigating.")
    if (shell.playerOpen || shell.bookReaderActive || shell.comicReaderActive || shell.vaultComicActive
            || shell.vinylHudOpen)
        return fail("WRONG_TARGET", "Leave the active player or reader before navigating.")
    return null
}

function library(win, args, openRequested) {
    const world = args && args.world
    if (world !== "theatre" && world !== "tankoban" && world !== "biblio")
        return fail("INVALID_ARGUMENT", "world must be theatre, tankoban or biblio.")
    if (typeof Collection === "undefined" || !Collection || !Collection.healthy)
        return fail("UNAVAILABLE", "The local Library is unavailable.")
    const medium = world.charAt(0).toUpperCase() + world.slice(1)
    if (!openRequested) {
        const result = libraryView(win, medium, world)
        result.entryCount = Collection.items(world).length
        return result
    }

    const shell = win.shellEscapeState()
    const blocked = navigationBlock(shell)
    if (blocked) return blocked
    if (shell.downloadsActive || shell.extensionsActive || shell.updateActive || shell.syncCenterActive
            || shell.yourFeriaActive)
        return fail("WRONG_TARGET", "Close the active dock page before navigating to the Library.")
    if (collectionsPanel.showing) win.closeNamedCollectionsPage(false)
    if (historyStatsLayer.active) win.closeHistoryStatsPage()
    if (win.runtimeWorld() !== medium || win.immersiveSurfaceOpen || libraryCovered(win, shell))
        win.switchWorldFromDockMap(world)
    const loader = worldLoader(medium)
    if (loader && loader.status === Loader.Error)
        return fail("UNAVAILABLE", "The Library's world failed to load.")
    if (loader && loader.status === Loader.Ready && loader.item)
        loader.item.activeTab = "library"
    const result = libraryView(win, medium, world)
    result.accepted = true
    return result
}

function history(win, openRequested) {
    if (typeof ProfileHistory === "undefined" || !ProfileHistory)
        return fail("UNAVAILABLE", "The local history store is unavailable.")
    if (openRequested) {
        const blocked = navigationBlock(win.shellEscapeState())
        if (blocked) return blocked
        if (collectionsPanel.showing) win.closeNamedCollectionsPage(false)
        if (!historyStatsLayer.active) win.openHistoryStatsPage()
        if (historyStatsLayer.status === Loader.Error)
            return fail("UNAVAILABLE", "The History page failed to load.")
        if (historyStatsLayer.status === Loader.Ready && historyStatsLayer.item)
            historyStatsLayer.item.selectSection("history")
        const result = historyView()
        result.accepted = true
        return result
    }

    const result = historyView()
    const records = ProfileHistory.records()
    result.recordCount = records.length
    result.completedCount = 0
    for (let i = 0; i < records.length; ++i) {
        if (records[i].completedAt > 0) ++result.completedCount
    }
    return result
}

function collections(win, openRequested) {
    if (typeof NamedCollections === "undefined" || !NamedCollections || !NamedCollections.healthy)
        return fail("UNAVAILABLE", "The local named collections store is unavailable.")
    if (openRequested) {
        const blocked = navigationBlock(win.shellEscapeState())
        if (blocked) return blocked
        win.openNamedCollectionsPage()
        const result = collectionsView()
        result.accepted = true
        return result
    }

    const result = collectionsView()
    const rows = NamedCollections.collections()
    result.collectionCount = rows.length
    result.memberCount = 0
    result.selectedMemberCount = null
    result.hasUnsavedChanges = collectionsPanel.pendingChanges
    for (let i = 0; i < rows.length; ++i) {
        const row = rows[i]
        result.memberCount += row.count
        if (result.open && row.id === collectionsPanel.collectionId)
            result.selectedMemberCount = row.count
    }
    return result
}

function run(win, command, args) {
    switch (command) {
    case "account.status": return status()
    case "account.library": return library(win, args, false)
    case "account.open-library": return library(win, args, true)
    case "account.history": return history(win, false)
    case "account.open-history": return history(win, true)
    case "account.collections": return collections(win, false)
    case "account.open-collections": return collections(win, true)
    default: return fail("UNKNOWN_COMMAND", "Unknown account command.")
    }
}
