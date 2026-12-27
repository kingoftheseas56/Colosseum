pragma ComponentBehavior: Bound
import QtQuick

// Only native Feria actions are addressable. No generated keystrokes, script
// names, parameters from a site, or persisted action history.
QtObject {
    required property var host
    required property var menu
    required property var privacy
    required property var tasks
    required property var library

    function entries() {
        if (!host.browserShortcuts || !host.webTab || !host.browserItem) return []
        const deck = host.controller.browserDeck
        const id = host.controller.hostSessionId
        if (!deck.ready || deck.sessions.activeId !== id || host.browserItem !== deck.activeBrowser
                || deck.activeEntry?.closePending) return []
        const page = host.browserItem
        const ready = host.browserReady && !host.newWebTab
        const regular = !menu.privateBrowsing
        const commands = []
        function add(key, title, shortcut, keywords, run, allowed) {
            if (allowed !== false) commands.push({key, title, shortcut, keywords, run})
        }
        add("settings", "Browser settings", host.webTab ? "Ctrl+," : "", "preferences language appearance", () => host.showBrowserTools("settings"))
        add("tabs", "Search tabs", "Ctrl+Shift+A", "switch open", () => menu.searchTabs())
        add("copies", "Review duplicate tabs", "", "find copies clean up extras", () => menu.searchTabs(true))
        add("bookmarks", "Manage bookmarks", "Ctrl+Shift+O", "favorites folders import export", () => host.showBrowserTools("bookmarks"))
        add("history", "Browsing history", "Ctrl+H", "visits", () => host.showBrowserTools("history"), regular)
        add("downloads", "Downloads", "Ctrl+J", "files", () => deck.showDownloads())
        add("file", "Open a file offline", "Ctrl+O", "archive local document html", () => host.openLocalFile())
        add("media", "Media controls", "Ctrl+Alt+M", "audio video music pause", () => host.showMedia())
        add("tasks", "Browser task manager", "Shift+Esc", "cpu memory freeze unload", () => tasks.open())
        add("workspaces", "Workspaces", "Ctrl+Alt+W", "move switch tabs", () => host.showWorkspaces(), regular && !deck.closeQueue?.busy)
        add("groups", "Saved tab groups", "Ctrl+Alt+G", "snapshot", () => host.showBrowserTools("groups"), menu.groupsAvailable)
        add("list", "Open reading list", "", "read later", () => menu.openReadingList())
        add("side", "Toggle side panel", "Ctrl+Alt+B", "library sidebar", () => host.togglePanel(), library.roomy)
        add("private", "Open private tab", "Ctrl+Shift+N", "new incognito", () => host.newTab(true))
        add("new", "New tab", "Ctrl+T", "open", () => host.newTab(menu.privateBrowsing))
        add("window", "Open new window", "Ctrl+N", "desktop", () => deck.openDesktopTab(menu.privateBrowsing))
        add("clear", "Clear browsing data…", "Ctrl+Shift+Delete", "privacy cookies cache", () => privacy.showData(), regular)
        add("restore", "Reopen closed tab", "Ctrl+Shift+T", "restore", () => deck.restoreClosedTab(),
            regular && deck.recentlyClosed.some(row => row.descriptor.providerId === "browser"))
        if (!ready) return commands
        add("site", "Site settings", "", "permissions privacy cookies zoom", () => privacy.showSite(), !!page.siteOrigin)
        add("find", "Find in page", "Ctrl+F", "search text", () => host.pageTools.openFind(), !!host.pageTools?.active)
        add("read", "Reading mode", "F9", "reader article aloud", () => host.readPage(), menu.readerAvailable)
        add("screen", "Capture screenshot", "Ctrl+Shift+S", "crop image", () => host.capturePage(), menu.captureAvailable)
        add("share", "Share link or QR code", "Ctrl+Alt+S", "copy clean tracking", () => host.sharePage("", ""), menu.shareAvailable)
        add("bookmark", "Bookmark this page", "Ctrl+D", "favorite save", () => host.saveBookmark())
        add("duplicate", "Duplicate tab", "", "clone copy page", () => deck.duplicateTab(id))
        add("split", host.paired ? "Leave split view" : "Open split view", "Alt+Shift+N", "compare panes", () => host.toggleSplit())
        add("mute", page.audioMuted ? "Unmute tab" : "Mute tab", "Ctrl+M", "sound", () => deck.toggleTabMute(id))
        add("site-mute", page.siteSilent ? "Unmute site" : "Mute site", "", "sound at this site",
            () => deck.toggleSiteMute(id, page.siteOrigin, deck.accountStore.browserGeneration), !!page.siteOrigin)
        add("float", "Float tab above windows", "Ctrl+Alt+P", "picture in picture", () => deck.detachTab(id, true))
        add("detach", "Move tab to a window", "", "detach desktop", () => deck.detachTab(id))
        add("reload", "Reload without cache", "Ctrl+Shift+R", "refresh hard", () => deck.reload(id, true))
        add("print", "Print or save as PDF", "Ctrl+P", "preview", () => page.browserRequests.printPage())
        add("save", "Save page", "Ctrl+S", "archive html", () => page.browserRequests.savePage())
        add("source", "View page source", "Ctrl+U", "html", () => host.inspect(false, true), host.canInspect)
        add("devtools", "Developer tools", "F12", "inspect devtools console", () => host.inspect(false), host.canInspect)
        return commands
    }
    function execute(key, sessionId) {
        if (sessionId !== host.controller.hostSessionId) return
        const picked = entries().find(row => row.key === key)
        if (!picked) return
        if (host.newWebTab) host.focusStart()
        else host.focusApp()
        picked.run()
    }
}
