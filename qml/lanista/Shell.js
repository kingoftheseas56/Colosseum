function commands() {
    return [
        {
            name: "shell.state",
            description: "Inspect current shell navigation and destination load state.",
            arguments: {},
            returns: "world, surface, backTarget, worldLoad, homeVisible, vaultLoad, continueScope, vinylEnabled"
        },
        {
            name: "shell.open",
            description: "Navigate through the shell's world map route.",
            arguments: { world: "required string: Home, Tankoban, Biblio, Theatre, Universes, Vault or Vinyl" },
            returns: "accepted, requestedWorld, navigationDeferred, state; poll shell.state"
        },
        {
            name: "shell.back",
            description: "Request one contextual Back action from the shell.",
            arguments: {},
            returns: "accepted, state; poll shell.state"
        },
        {
            name: "shell.continueList",
            description: "List up to 24 recent visible Continue entries from the active profile.",
            arguments: {},
            returns: "revision, items [{id, kind, title, watched}]; id is opaque"
        },
        {
            name: "shell.continueOpen",
            description: "Resume a saved local video, book or loose comic by its Continue entry ID.",
            arguments: { id: "required opaque ID from shell.continueList" },
            returns: "accepted, id, kind, state; media loading can still be pending"
        }
    ]
}

function fail(code, message) {
    return { error: code, message: message }
}

function loadState(loader) {
    if (!loader) return "loading"
    if (loader.status === Loader.Ready) return "ready"
    if (loader.status === Loader.Error) return "error"
    return "loading"
}

function isCovered(escape) {
    return escape.bootVisible || escape.transitioning || escape.accountHostVisible
        || theatreRemoval.shown || essentialInstallDialog.visible || universeTrailer.active
}

function snapshot(win) {
    const world = win.runtimeWorld()
    let worldLoad = "none"
    if (worldStack.current) {
        worldLoad = "loading"
        for (let i = 0; i < worldRepeater.count; ++i) {
            const loader = worldRepeater.itemAt(i)
            if (loader && loader.mode === world) {
                worldLoad = loadState(loader)
                break
            }
        }
    }
    return {
        world: world,
        surface: win.currentSurface,
        backTarget: ShellBackPolicy.actionFor(win.shellEscapeState()),
        worldLoad: worldLoad,
        homeVisible: page.visible && page.enabled,
        vaultLoad: vaultLayer.open ? loadState(vaultLayer) : "none",
        continueScope: continueSeeAllLayer.active ? continueSeeAllLayer.scope : "",
        vinylEnabled: win.vinylEnabled
    }
}

function navigate(win, requestedWorld) {
    if (typeof requestedWorld !== "string")
        return fail("INVALID_ARGUMENT", "world must be a named shell destination.")
    const world = requestedWorld.trim().toLowerCase()
    if (!["home", "tankoban", "biblio", "theatre", "universes", "vault", "vinyl"].includes(world))
        return fail("INVALID_ARGUMENT", "Choose Home, Tankoban, Biblio, Theatre, Universes, Vault or Vinyl.")
    if (world === "vinyl" && !win.vinylEnabled)
        return fail("UNAVAILABLE", "Vinyl is disabled in this app instance.")

    const escape = win.shellEscapeState()
    if (isCovered(escape) || escape.feedbackActive || escape.watchPartyJoinOpen
            || escape.identityCeremonyOpen || escape.playerOpen || escape.bookReaderActive
            || escape.vaultComicActive || escape.comicReaderActive)
        return fail("BUSY", "Use Back to return to shell navigation.")
    win.switchWorldFromDockMap(world)
    return {
        accepted: true,
        requestedWorld: world,
        navigationDeferred: !!win.namedCollectionsNavigation,
        state: snapshot(win)
    }
}

function continueEntries() {
    if (typeof Progress === "undefined" || !Progress || typeof Progress.recent !== "function")
        return null
    return Progress.recent("", 24).filter(function(entry) {
        return typeof entry.id === "string" && entry.id.length > 0
            && ["video", "book", "manga", "tankoban", "comic", "music"].includes(entry.kind)
    })
}

function continueId(entry) {
    // Some saved identities contain a full filename. Return a reproducible key without it.
    return Qt.md5(JSON.stringify([entry.kind, entry.id]))
}

function continueTitle(entry) {
    const title = String(entry.title || entry.caption || "").trim()
    if (/(?:^|[\s("'=])[/\\]|[a-z][a-z0-9+.-]*:\/\/|(?:file|magnet|data):|[a-z]:[\\/]|\\\\|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i.test(title))
        return ""
    return title.slice(0, 180)
}

function continueList() {
    const entries = continueEntries()
    if (!entries) return fail("UNAVAILABLE", "Continue is unavailable for this profile.")
    return {
        revision: Number(Progress.revision) || 0,
        items: entries.map(function(entry) {
            return { id: continueId(entry), kind: entry.kind, title: continueTitle(entry), watched: entry.watched === true }
        })
    }
}

function savedLocalPath(entry) {
    const resume = entry.resume || {}
    if (entry.kind === "video")
        return resume.hostedPlayerId ? "" : resume.localPath
    if (entry.kind === "book") {
        const book = BiblioApi.bookForRoute(resume.book, entry)
        return book.editionId
            ? BiblioApi.downloadedEditionPath(book, typeof Books !== "undefined" ? Books : null,
                typeof BookTorrents !== "undefined" ? BookTorrents : null)
                || (typeof BookStreams !== "undefined" ? BookStreams.localBook(book.editionId, book.title) : "")
            : BiblioApi.readableDownloadedPath(resume.path) ? resume.path : ""
    }
    if ((entry.kind === "comic" || entry.kind === "manga") && /^(vault:|vault-file:)/.test(entry.id))
        return resume.path || resume.chapterId
    return ""
}

function continueOpen(win, id) {
    if (typeof id !== "string" || !/^[a-f0-9]{32}$/.test(id))
        return fail("INVALID_ARGUMENT", "id must be an opaque ID from shell.continueList.")
    const escape = win.shellEscapeState()
    const action = ShellBackPolicy.actionFor(escape)
    if (isCovered(escape) || !["homeTop", "world", "continueSeeAll"].includes(action))
        return fail("BUSY", "Use Back to return to Home, a world or Continue.")
    const entries = continueEntries()
    if (!entries) return fail("UNAVAILABLE", "Continue is unavailable for this profile.")
    const entry = entries.find(function(candidate) { return continueId(candidate) === id })
    if (!entry)
        return fail("NOT_FOUND", "This Continue entry has left the current result set.")
    const path = savedLocalPath(entry)
    if (typeof path !== "string" || !/^(?:[a-z]:[\\/]|\/(?![/\\])|file:\/\/\/(?![/\\]))/i.test(path))
        return fail("UNAVAILABLE", "This Continue entry has no supported local file.")
    if (typeof Download === "undefined" || !Download || typeof Download.localFileAvailable !== "function"
            || !Download.localFileAvailable(path))
        return fail("UNAVAILABLE", "The saved local file is unavailable.")
    win.resumeContinue(entry)
    return { accepted: true, id: id, kind: entry.kind, state: snapshot(win) }
}

function run(win, command, args) {
    const input = args || {}
    switch (command) {
    case "shell.state": return snapshot(win)
    case "shell.open": return navigate(win, input.world)
    case "shell.back":
        win.handleEscape()
        return { accepted: true, state: snapshot(win) }
    case "shell.continueList": return continueList()
    case "shell.continueOpen": return continueOpen(win, input.id)
    default: return fail("UNKNOWN_COMMAND", "Unknown shell command.")
    }
}
