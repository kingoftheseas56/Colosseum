pragma ComponentBehavior: Bound
import QtQuick

// Only native Feria actions are addressable. No generated keystrokes, script
// names, parameters from a site, or persisted action history.
QtObject {
    // The main host has a permanently mounted library. A desktop host
    // opens its own tools lazily and can have a different active session.
    required property var host
    property var desktop: null
    property var menu: null
    property var privacy: null
    property var tasks: null
    property var library: null
    readonly property string sessionId: desktop ? host.sessionId : host.controller?.hostSessionId || ""

    function entries() {
        if (desktop) {
            if (!host.canSwitch || !desktop.available) return []
        } else if (!host.browserShortcuts || !host.webTab || !host.browserItem) return []
        const deck = desktop ? desktop.deck : host.controller.browserDeck
        const id = sessionId
        if (!deck.ready || !id || deck.entries[id]?.closePending) return []
        if (!desktop && (deck.sessions.activeId !== id || host.browserItem !== deck.activeBrowser)) return []
        const page = desktop ? desktop.page : host.browserItem
        const ready = page.ready && !(desktop ? host.blank : host.newWebTab)
        const regular = !(desktop ? host.privateMode : menu.privateBrowsing)
        const actions = desktop || host
        const tools = desktop || menu
        const site = desktop || privacy
        const commands = []
        function add(key, title, shortcut, keywords, run, allowed) {
            if (allowed !== false) commands.push({key, title, shortcut, keywords, run})
        }
        function show(section) {
            if (desktop) desktop.showSection(section)
            else host.showBrowserTools(section)
        }
        add("settings", "Browser settings", "Ctrl+,", "preferences language appearance", () => show("settings"))
        add("tabs", "Search tabs", "Ctrl+Shift+A", "switch open", () => desktop ? show("search") : menu.searchTabs())
        if (!desktop) add("copies", "Review duplicate tabs", "", "find copies clean up extras", () => menu.searchTabs(true))
        add("bookmarks", "Manage bookmarks", "Ctrl+Shift+O", "favorites folders import export", () => show("bookmarks"))
        add("history", "Browsing history", "Ctrl+H", "visits", () => show("history"), regular)
        add("downloads", "Downloads", "Ctrl+J", "files", () => desktop ? desktop.showDownloads() : deck.showDownloads())
        add("file", "Open a file offline", "Ctrl+O", "archive local document html", () => desktop ? desktop.openFile() : host.openLocalFile())
        add("media", "Media controls", "Ctrl+Alt+M", "audio video music pause", () => actions.showMedia())
        add("tasks", "Browser task manager", "Shift+Esc", "cpu memory freeze unload", () => desktop ? desktop.showTasks() : tasks.open())
        if (!desktop) {
            add("workspaces", "Workspaces", "Ctrl+Alt+W", "move switch tabs", () => host.showWorkspaces(), regular && !deck.closeQueue?.busy)
            add("groups", "Saved tab groups", "Ctrl+Alt+G", "snapshot", () => show("groups"), menu.groupsAvailable)
            add("side", "Toggle side panel", "Ctrl+Alt+B", "library sidebar", () => host.togglePanel(), library.roomy)
        }
        add("list", "Open reading list", "", "read later", () => desktop ? show("reading") : menu.openReadingList())
        add("private", desktop ? "Open private window" : "Open private tab", "Ctrl+Shift+N", "new incognito",
            () => desktop ? deck.openDesktopTab(true) : host.newTab(true))
        add("new", "New tab", "Ctrl+T", "open", () => desktop ? host.newTab("", true) : host.newTab(!regular))
        add("window", "Open new window", "Ctrl+N", "desktop", () => deck.openDesktopTab(!regular, "", desktop ? desktop.entry.workspace : undefined))
        add("clear", "Clear browsing data…", "Ctrl+Shift+Delete", "privacy cookies cache", () => site.showData(), regular)
        if (regular) {
            const recent = desktop ? deck.sessions.closedBrowserRecords("browser") : deck.recentlyClosed
            add("restore", "Reopen closed tab", "Ctrl+Shift+T", "restore",
                () => desktop ? deck.reopenClosedSpace("browser", "", host) : deck.restoreClosedTab(),
                recent.some(row => row.descriptor.providerId === "browser"))
        }
        if (!ready) return commands
        add("site", "Site settings", "", "permissions privacy cookies zoom", () => site.showSite(), !!page.siteOrigin)
        add("find", "Find in page", "Ctrl+F", "search text", () => page.pageTools.openFind(), !!page.pageTools?.active)
        add("read", "Reading mode", "F9", "reader article aloud", () => desktop ? desktop.read() : host.readPage(), tools.readerAvailable)
        add("screen", "Capture screenshot", "Ctrl+Shift+S", "crop image", () => actions.capturePage(), tools.captureAvailable)
        add("share", "Share link or QR code", "Ctrl+Alt+S", "copy clean tracking", () => actions.sharePage("", ""), tools.shareAvailable)
        add("bookmark", "Bookmark this page", "Ctrl+D", "favorite save", () => desktop ? show("bookmark") : host.saveBookmark())
        add("duplicate", "Duplicate tab", "", "clone copy page", () => deck.duplicateTab(id))
        if (!desktop) add("split", host.paired ? "Leave split view" : "Open split view", "Alt+Shift+N", "compare panes", () => host.toggleSplit())
        add("mute", page.audioMuted ? "Unmute tab" : "Mute tab", "Ctrl+M", "sound", () => deck.toggleTabMute(id))
        const soundOwner = page.soundOwner
        add(soundOwner ? "restore-others" : "mute-others",
            soundOwner ? "Undo mute other tabs" : "Mute other tabs", "", "sound across tabs",
            () => deck.muteOtherTabs(id, soundOwner))
        add("site-mute", page.siteSilent ? "Unmute site" : "Mute site", "", "sound at this site",
            () => deck.toggleSiteMute(id, page.siteOrigin, deck.accountStore.browserGeneration), !!page.siteOrigin)
        add("float", "Float tab above windows", desktop ? "" : "Ctrl+Alt+P", "picture in picture", () => deck.detachTab(id, true))
        add("detach", "Move tab to a window", "", "detach desktop", () => deck.detachTab(id), !desktop || host.tabCount > 1)
        if (desktop) add("return", "Move tab back to Feria", "", "return main app", () => deck.returnTab(host.lease))
        add("reload", "Reload without cache", "Ctrl+Shift+R", "refresh hard", () => deck.reload(id, true))
        add("print", "Print or save as PDF", "Ctrl+P", "preview", () => page.browserRequests.printPage())
        add("save", "Save page", "Ctrl+S", "archive html", () => page.browserRequests.savePage())
        add("source", "View page source", "Ctrl+U", "html", () => actions.inspect(false, true), actions.canInspect)
        add("devtools", "Developer tools", "F12", "inspect devtools console", () => actions.inspect(false), actions.canInspect)
        return commands
    }
    function execute(key, sourceId) {
        if (sourceId !== sessionId) return
        const picked = entries().find(row => row.key === key)
        if (!picked) return
        if (desktop) host.focusContent()
        else if (host.newWebTab) host.focusStart()
        else host.focusApp()
        if (sourceId === sessionId) picked.run()
    }
}
