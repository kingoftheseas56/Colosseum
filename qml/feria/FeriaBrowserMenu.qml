import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel

Dialog {
    id: root
    objectName: "feriaBrowserMenu"
    required property var deck
    required property var accountStore
    property string providerId: ""
    property string currentTitle: ""
    property string currentUrl: ""
    property string section: "tabs"
    property var tabRows: []
    property bool showingClosed: false
    property bool searchingTabs: false
    readonly property bool compactList: section === "tabs" && height < 540
        && (searchingTabs || tabFilters.copies || showingClosed || !!selectedTab)
    readonly property var closedRows: {
        if (!visible || section !== "tabs" || !deck || privateBrowsing) return []
        const inWindow = !!windowEntry?.hostWindow?.tabbed
        if (!inWindow && !workspaceActions) return []
        deck.sessions?.revision
        const records = inWindow ? deck.sessions.closedBrowserRecords("browser") : deck.recentlyClosed || []
        const offered = new Set()
        return records.map(function(row) {
            let count = 0
            if (row.windowGroup && !offered.has(row.windowGroup) && (!root.windowEntry || inWindow)) {
                offered.add(row.windowGroup)
                count = root.deck.closedWindowPages(row.windowGroup).length
            }
            return {id: row.recordId, title: row.descriptor.title, target: row.descriptor, closed: true,
                    windowGroup: row.windowGroup || "", windowCount: count}
        })
    }
    onClosedRowsChanged: if (!closedRows.length) showingClosed = false
    function switchList() {
        tabFilters.reset()
        showingClosed = !showingClosed
        editingTab = ""
        tabSearch.clear()
        tabSearch.forceActiveFocus()
    }
    property string switchTo: ""
    property string editingTab: ""
    readonly property var selectedTab: tabRows.find(row => row.id === editingTab) || null
    readonly property var selectedView: selectedTab && deck.entries && deck.entries[editingTab]
        ? deck.entries[editingTab].browser : null
    function inWindow(row) {
        return !!(row && row.browserIdentity && String(row.browserIdentity.hostId).startsWith("desktop:"))
    }
    readonly property var filteredTabs: {
        const words = tabSearch.text.trim().toLowerCase().split(/\s+/)
        return (showingClosed ? closedRows : tabFilters.filtered).filter(function(row) {
            const text = [row.title, row.target.url, row.target.providerName, row.target.tabGroup, row.target.workspace,
                          row.target.pinned ? "pinned" : "", row.target.privateBrowsing ? "private" : "",
                          root.inWindow(row) ? "window" : ""]
                         .join(" ").toLowerCase()
            return words.every(word => text.indexOf(word) !== -1)
        })
    }
    function showTabActions(id) {
        editingTab = id
        if (!selectedTab) return
        groupName.text = selectedTab.target.tabGroup || ""
        groupName.forceActiveFocus()
        groupName.selectAll()
    }
    function updateGroup() {
        if (selectedTab && deck.sessions.organizeBrowser(editingTab, !!selectedTab.target.pinned, groupName.text)) {
            editingTab = ""
            tabSearch.forceActiveFocus()
        }
    }
    function searchTabs(duplicates) {
        openSection("tabs")
        searchingTabs = true
        if (duplicates && deck?.closeQueue) tabFilters.findCopies()
        Qt.callLater(function() { if (root.visible) tabSearch.forceActiveFocus() })
    }
    property var bookmarkRows: []
    property string editReading: ""
    property bool editShortcut: false
    property bool editSiteWindow: false
    readonly property var shownBookmarks: {
        if (section !== "bookmarks") return []
        const rows = bookmarkRows.filter(row => (!bookmarkTools.folder || row.folder === bookmarkTools.folder)
            && (!bookmarkTools.readingOnly || row.reading))
        const order = bookmarkOrder?.currentIndex || 0
        if (!order && !bookmarkTools.readingOnly) return rows
        // QML's Array.sort can shuffle equal items. Unvisited bookmarks,
        // identical names and imports from the same instant keep bar order.
        const rank = new Map(rows.map((row, i) => [row.url, i]))
        const stable = (a, b) => rank.get(a.url) - rank.get(b.url)
        if (order === 1 || order === 2)
            rows.sort((a, b) => (order === 1 ? -1 : 1) * (Number(a.at || 0) - Number(b.at || 0)) || stable(a, b))
        else if (order === 3 || order === 4)
            rows.sort((a, b) => (order === 3 ? 1 : -1) *
                      (a.title || a.url).localeCompare(b.title || b.url) || stable(a, b))
        else if (order === 5) {
            const visits = new Map()
            for (const visit of accountStore?.browserHistory || []) visits.set(visit.url, Number(visit.at || 0))
            rows.sort((a, b) => (visits.get(b.url) || 0) - (visits.get(a.url) || 0) || stable(a, b))
        } else if (bookmarkTools.readingOnly)
            rows.sort((a, b) => Number(a.reading === "read") - Number(b.reading === "read") || stable(a, b))
        return rows
    }
    function openReadingList() {
        openSection("bookmarks")
        bookmarkTools.readingOnly = true
    }
    function bookmarkTabs() {
        openSection("bookmarks")
        bookmarkTools.startBatch()
    }
    function toggleRead(row) {
        const result = accountStore.editBrowserBookmark(rowsGeneration, row.url, row.url, row.title || "",
                                                        {reading: row.reading === "read" ? "unread" : "read"})
        if (!result.ok) notify("Could not update reading list.")
        refreshRows()
    }
    property var historyRows: []
    // Filtering, validation and duplicate rules are the account store's. The
    // menu holds what was typed and the generation its rows were read under.
    property string bookmarkQuery: ""
    property string historyQuery: ""
    property int bookmarkTotal: 0
    property int historyTotal: 0
    property int rowsGeneration: 0
    property bool currentBookmarked: false
    property string editingUrl: ""
    readonly property bool allowNotes: providerId === "browser" && !privateBrowsing
    property bool creatingBookmark: false
    property bool editingNote: false
    property string previousNote: ""
    property string editError: ""
    property var preferences: ({})
    property int savedTabCount: 0
    property string statusText: ""
    // A desktop host keeps a live entry independently of the main selection.
    property var windowEntry: null
    onWindowEntryChanged: if (visible) close()
    readonly property var sourceEntry: windowEntry || deck?.activeEntry || null
    readonly property var sourceBrowser: windowEntry ? windowEntry.browser : deck?.activeBrowser
    readonly property bool privateBrowsing: !!sourceEntry?.descriptor?.privateBrowsing
    readonly property string workspace: windowEntry ? windowEntry.workspace : (deck?.activeWorkspace || "")
    readonly property bool workspaceActions: !windowEntry || !!(deck?.activeEntry
        && !!deck.activeEntry.descriptor.privateBrowsing === privateBrowsing
        && workspace === (deck.activeWorkspace || ""))
    signal navigateRequested(string url)
    signal focusAddressRequested()
    property bool readerAvailable: false
    signal readRequested()
    property bool captureAvailable: false
    signal captureRequested()
    property bool shareAvailable: false
    signal shareRequested()
    property bool inspectorAvailable: false
    signal inspectorRequested()
    signal tasksRequested()
    signal mediaRequested()
    signal printRequested()
    signal savePageRequested()
    signal openFileRequested()
    signal downloadsRequested()
    signal privacyRequested()
    signal message(string text)

    readonly property bool libraryPage: section === "history" || section === "bookmarks" || section === "groups"
        || section === "settings" || section === "sites"
    readonly property bool groupsAvailable: providerId === "browser" && !privateBrowsing && workspaceActions && !!deck && !!deck.openPageGroup
    onGroupsAvailableChanged: if (!groupsAvailable && section === "groups") section = "tabs"
    width: libraryPage && parent ? parent.width : Math.min(680, Math.max(0, parent ? parent.width - 32 : 680))
    height: libraryPage && parent ? parent.height : Math.min(600, Math.max(0, parent ? parent.height - 32 : 600))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: libraryPage ? Math.max(14, Math.min(34, Math.floor(height / 28))) : 20
    leftPadding: libraryPage ? Math.max(padding, Math.floor((width - 1050) / 2)) : padding
    rightPadding: leftPadding
    modal: true
    focus: true
    closePolicy: (bulk.active ? 0 : Popup.CloseOnEscape) | Popup.CloseOnPressOutside
    Colosseum.Theme { id: theme }

    // These are presentation projections; SessionStore and FeriaAccount own the state.
    function refreshRows() {
        const mode = TabModel.partition(deck && deck.sessions ? deck.sessions.browsers() : [], privateBrowsing)
        tabRows = mode.tabs
        switchTo = mode.switchTo
        rowsGeneration = accountStore ? accountStore.browserGeneration : 0
        bookmarkTotal = accountStore ? (accountStore.browserBookmarks || []).length : 0
        historyTotal = accountStore ? (accountStore.browserHistory || []).length : 0
        bookmarkRows = accountStore && section === "bookmarks"
            ? accountStore.searchBrowserBookmarks(bookmarkQuery, 0, allowNotes) : []
        historyRows = accountStore && section === "history" ? accountStore.searchBrowserHistory(historyQuery) : []
        currentBookmarked = !!accountStore && accountStore.isBrowserBookmarked(currentUrl)
        preferences = accountStore ? accountStore.browserPreferences || ({}) : ({})
        savedTabCount = deck ? (typeof deck.restorableCountForProvider === "function"
            ? deck.restorableCountForProvider(providerId) : deck.restorableTabCount) : 0
    }
    property var pendingSearch: null
    function reviewSiteSearch(proposal) {
        if (visible || providerId !== "browser" || privateBrowsing || !proposal
                || !sourceBrowser?.siteSearchAvailable || proposal.source !== sourceBrowser.siteOrigin) return
        settingSearch.reset()
        pendingSearch = proposal
        openSection("settings")
    }
    function openSection(nextSection) {
        searchingTabs = false
        tabFilters.reset()
        showingClosed = false
        section = nextSection === "groups" && groupsAvailable ? "groups"
            : ["tabs", "bookmarks", "history", "settings"].indexOf(nextSection) >= 0 ? nextSection : "tabs"
        statusText = ""
        editingTab = ""
        tabSearch.text = ""
        bookmarkTools.reset()
        bulk.reset()
        bookmarkOrder.currentIndex = 0
        bookmarkSearch.text = ""
        historyPage.reset()
        cancelEdit()
        refreshRows()
        open()
    }
    function notify(text) { statusText = text; message(text) }
    function newTab(isPrivate) {
        close()
        if (windowEntry) deck.openWebTab(isPrivate, true, "", workspace, windowEntry.hostWindow)
        else deck.openWebTab(isPrivate, true)
    }
    // Recreating a tab updates the session list and can synchronously remove
    // the clicked delegate. Finish the action on its persistent menu.
    function reopenWindow(group) {
        if (!showingClosed || privateBrowsing || rowsGeneration !== accountStore.browserGeneration) return
        if (deck.restoreClosedWindow(group, windowEntry?.hostWindow)) close()
        else notify("That window is no longer available.")
    }
    function switchTab(id) {
        if (showingClosed) {
            const row = closedRows.find(row => row.id === id)
            if (!row || rowsGeneration !== accountStore.browserGeneration) return
            if (windowEntry?.hostWindow?.tabbed) close()
            if (!deck.reopenClosedSpace(row.target.providerId, id, windowEntry?.hostWindow)) notify("That tab is no longer available.")
            else close()
            return
        }
        close()
        if (deck.presentTab) deck.presentTab(id)
        else deck.activate(id)
    }
    function closeTab(id) {
        deck.closePage(id)
        refreshRows()
    }
    function navigate(url) { close(); navigateRequested(String(url)) }
    function setBookmark(url, title, saved) {
        if (accountStore.setBrowserBookmark(url, title, saved, rowsGeneration) === false) {
            notify("Couldn't update this bookmark.")
            return
        }
        refreshRows()
        notify(saved ? "Bookmark saved" : "Bookmark removed")
    }
    function removeBookmark(url) {
        var removed = accountStore.removeBrowserBookmark(rowsGeneration, url)
        if (editingUrl === String(url)) cancelEdit()
        refreshRows()
        notify(removed ? "Bookmark removed" : "Couldn't remove this bookmark.")
    }
    function reviewNote(quote) {
        if (visible || !allowNotes || !sourceBrowser?.siteOrigin || !quote || !accountStore
                || sourceBrowser.temporarySettings || String(sourceBrowser.url) !== currentUrl) return
        const row = accountStore.browserBookmark(currentUrl)
        openSection("bookmarks")
        beginEdit(row.url ? row : {url:currentUrl, title:currentTitle || currentUrl})
        creatingBookmark = !row.url
        editNote.text = (previousNote ? previousNote + "\n\n" : "") + quote
        showNote(true)
    }
    function showNote(enabled) {
        editingNote = enabled && allowNotes
        editError = ""
        if (editingNote) {
            editNote.forceActiveFocus()
            editNote.cursorPosition = editNote.length
        } else editTitle.forceActiveFocus()
    }
    function beginEdit(row) {
        creatingBookmark = editingNote = false
        previousNote = allowNotes ? row.note || "" : ""
        editNote.text = previousNote
        editError = ""
        editTitle.text = String(row.title || "")
        editAddress.text = String(row.url)
        editFolder.text = row.folder || ""
        editReading = row.reading || ""
        editShortcut = row.shortcut === true
        editSiteWindow = editShortcut && row.siteWindow === true
        editingUrl = String(row.url)
        editTitle.forceActiveFocus()
    }
    function cancelEdit() {
        editingUrl = editError = previousNote = ""
        creatingBookmark = editingNote = false
        if (editNote) editNote.text = ""
    }
    function saveEdit() {
        const options = {folder:editFolder.text, reading:editReading, shortcut:editShortcut,
                         siteWindow:editShortcut && editSiteWindow}
        if (creatingBookmark && !allowNotes) return
        if (allowNotes && (creatingBookmark || previousNote !== editNote.text)) {
            if (editNote.text.length > 4000 || (creatingBookmark && !editNote.text.trim())) {
                showNote(true)
                editError = "Enter a note of up to 4,000 characters."
                return
            }
            options.note = editNote.text
            options.previousNote = previousNote
            options.create = creatingBookmark
        }
        const result = accountStore.editBrowserBookmark(rowsGeneration, creatingBookmark ? "" : editingUrl,
                                                         editAddress.text, editTitle.text, options)
        if (!result.ok) {
            editError = ({
                "note-changed": "This note changed in another window. Copy your edits and reopen it.",
                "invalid-note": "Enter plain text up to 4,000 characters.",
                "full": "Bookmarks are full. Remove a page before saving another.",
                "invalid-url": "Enter a web address, like example.com.",
                "invalid-window": "Use an HTTPS address outside sign-in pages, or turn off the site window.",
                "duplicate": "Another bookmark already uses this address.",
                "not-found": "This bookmark is no longer saved.",
                "stale-account": "The account changed. Open Bookmarks again."
            })[result.reason] || "Couldn't save this bookmark."
            return
        }
        cancelEdit()
        refreshRows()
        notify("Bookmark updated")
    }
    function removeHistory(url) {
        var removed = accountStore.removeBrowserHistoryEntry(rowsGeneration, url)
        refreshRows()
        notify(removed ? "Removed from history" : "Couldn't remove this page.")
    }
    function clearHistory() {
        var cleared = accountStore.clearBrowserHistory(rowsGeneration)
        if (cleared && deck && deck.sessions && typeof deck.sessions.clearBrowserCloses === "function")
            deck.sessions.clearBrowserCloses(0)
        refreshRows()
        notify(cleared === false ? "Couldn't clear history." : "Browsing history cleared")
    }
    function setPreference(key, value) {
        if (accountStore.setBrowserPreference(key, value) === false)
            notify("Couldn't save this setting.")
        refreshRows()
    }
    onOpened: {
        if (section === "history") historyPage.focusSearch()
        else if (section === "settings" && pendingSearch && !privateBrowsing
                && sourceBrowser?.siteOrigin === pendingSearch.source) settingsView.reviewSearch(pendingSearch)
        else if (section === "settings") settingSearch.forceActiveFocus()
        else if (editingNote) editNote.forceActiveFocus()
        else if (editingUrl) editTitle.forceActiveFocus()
        else if (!bookmarkTools.savingTabs) tabsSection.forceActiveFocus()
        pendingSearch = null
    }
    onCurrentUrlChanged: {
        if (visible) close()
        currentBookmarked = !!accountStore && accountStore.isBrowserBookmarked(currentUrl)
    }
    onSectionChanged: {
        if (bulk) bulk.reset()
        searchingTabs = false
        if (tabFilters) tabFilters.reset()
        showingClosed = false
        cancelEdit()
        editingTab = ""
        if (visible) {
            refreshRows()
            if (section === "history") historyPage.focusSearch()
        }
    }
    onClosed: {
        pendingSearch = null
        settingSearch.reset()
        tabFilters.reset()
        tabRows = []
        switchTo = ""
        cancelEdit()
        bookmarkTools.reset()
        bulk.reset()
        bookmarkOrder.currentIndex = 0
        editingTab = ""
        tabSearch.text = ""
        bookmarkRows = []
        historyPage.reset()
        historyRows = []
    }
    onProviderIdChanged: if (visible) close()
    onAccountStoreChanged: if (visible) close()
    Connections {
        target: root.deck ? root.deck.sessions : null
        function onChanged() { if (root.visible) root.refreshRows() }
        function onActiveChangedProp() { if (!root.windowEntry) root.close() }
    }
    Connections {
        target: root.accountStore
        function onChanged() { if (root.visible) root.refreshRows() }
        function onProfileChanged() { root.close(); root.bookmarkRows = []; root.historyRows = [] }
    }
    Connections {
        target: root.deck
        function onQuiescingChanged() { if (root.deck.quiescing) root.close() }
        function onRestorableTabCountChanged() { if (root.visible) root.refreshRows() }
    }
    background: Rectangle {
        color: theme.biblioWashTop
        radius: root.libraryPage ? 0 : 18
        border.width: root.libraryPage ? 0 : 1
        border.color: theme.edge
    }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.48) }

    component HubButton: AccountUi.AccountButton {
        id: hubButton
        property bool leftAligned: false
        implicitWidth: Math.max(76, contentItem.implicitWidth + 24)
        implicitHeight: 36
        Accessible.name: text
        contentItem: Text {
            text: hubButton.text
            textFormat: Text.PlainText
            color: hubButton.variant === "primary" ? hubButton.primaryInk
                : (hubButton.enabled ? theme.ink : theme.inkDimmer)
            opacity: hubButton.enabled ? 1.0 : 0.58
            font.family: theme.ui
            font.pixelSize: 13
            font.weight: Font.DemiBold
            horizontalAlignment: hubButton.leftAligned ? Text.AlignLeft : Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    component HubLabel: Text {
        textFormat: Text.PlainText
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 12
        elide: Text.ElideRight
    }
    component HubField: TextField {
        id: hubField
        Layout.minimumWidth: 0
        implicitHeight: 36
        leftPadding: 12
        rightPadding: 12
        topPadding: 0
        bottomPadding: 0
        verticalAlignment: TextInput.AlignVCenter
        color: theme.ink
        placeholderTextColor: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: 13
        selectByMouse: true
        Accessible.name: placeholderText
        background: Rectangle {
            radius: 10
            color: Qt.rgba(0.015, 0.018, 0.03, 0.68)
            border.width: hubField.activeFocus ? 2 : 1
            border.color: hubField.activeFocus ? theme.gold : theme.edge
        }
    }
    contentItem: ColumnLayout {
        Accessible.name: "Browser tools"
        spacing: root.height < 540 ? 8 : 12
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: root.section === "sites" ? "Site settings and permissions"
                        : root.section === "groups" ? "Saved groups"
                        : root.section === "history" ? "History" : root.section === "settings" ? "Browser settings"
                        : root.section === "bookmarks" ? (bookmarkTools.readingOnly ? "Reading list" : "Bookmarks")
                        : root.compactList ? "Tabs" : "Browser"
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: root.libraryPage ? 32 : 26
                    font.weight: Font.DemiBold
                }
                HubLabel {
                    Layout.fillWidth: true
                    visible: !root.compactList
                    text: root.currentTitle || root.providerId || "New tab"
                    color: theme.ink
                    font.pixelSize: 13
                }
                HubLabel { visible: !root.libraryPage && !root.compactList; Layout.fillWidth: true; text: root.currentUrl || "about:blank" }
            }
            ColumnLayout {
                spacing: 2
                HubLabel {
                    objectName: "feriaBrowserPrivacy"
                    Layout.alignment: Qt.AlignRight
                    text: root.privateBrowsing ? "Private tab" : "Regular tab"
                    color: root.privateBrowsing ? theme.gold : theme.inkDimmer
                    Accessible.name: text
                }
                HubButton {
                    objectName: "feriaSwitchBrowsingMode"
                    visible: root.section === "tabs" && !!root.switchTo
                    text: root.privateBrowsing ? "Switch to regular" : "Switch to private"
                    variant: "link"
                    onClicked: root.switchTab(root.switchTo)
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: root.width < 635 ? 4 : 8
            visible: !root.libraryPage && !root.compactList
            HubButton {
                objectName: "feriaBrowserOpenAddress"
                text: root.width < 635 ? "Address" : "Go to address"
                Layout.fillWidth: true
                onClicked: { root.close(); root.focusAddressRequested() }
            }
            HubButton {
                objectName: "feriaBrowserRead"
                text: "Read"
                Accessible.name: "Reading mode (F9)"
                enabled: root.readerAvailable
                Layout.fillWidth: true
                onClicked: { root.close(); root.readRequested() }
            }
            FeriaPageToolButton {
                objectName: "feriaBrowserOpenFile"
                visible: root.providerId === "browser"
                iconSource: "../../assets/icons/lucide/folder-open.svg"
                helpText: "Open a file offline (Ctrl+O)"
                onClicked: { root.close(); root.openFileRequested() }
            }
            HubButton {
                objectName: "feriaBrowserSavePage"
                text: "Save page"
                enabled: !!root.sourceBrowser?.browserRequests?.canArchive
                Layout.fillWidth: true
                onClicked: { root.close(); root.savePageRequested() }
            }
            HubButton {
                objectName: "feriaBrowserPrint"
                text: "Print / PDF"
                Layout.fillWidth: true
                onClicked: { root.close(); root.printRequested() }
            }
            FeriaPageToolButton {
                objectName: "feriaBrowserCapture"
                visible: root.providerId === "browser"
                iconSource: "../../assets/icons/lucide/camera.svg"
                helpText: "Capture visible page (Ctrl+Shift+S)"
                enabled: root.captureAvailable
                onClicked: { root.close(); root.captureRequested() }
            }
            HubButton {
                objectName: "feriaBrowserShare"
                visible: root.providerId === "browser"
                enabled: root.shareAvailable
                Layout.fillWidth: true
                text: "Share"
                Accessible.name: "Share link or QR code (Ctrl+Alt+S)"
                onClicked: { root.close(); root.shareRequested() }
            }
            HubButton {
                objectName: "feriaBrowserDownloads"
                text: "Downloads"
                Layout.fillWidth: true
                onClicked: { root.close(); root.downloadsRequested() }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            HubButton {
                id: tabsSection
                objectName: "feriaBrowserTabsSection"
                text: "Tabs"
                Layout.fillWidth: true
                variant: root.section === "tabs" ? "primary" : "link"
                onClicked: {
                    if (root.compactList) root.openSection("tabs")
                    else root.section = "tabs"
                }
            }
            HubButton {
                objectName: "feriaBrowserGroupsSection"
                visible: root.groupsAvailable
                text: "Groups"
                Layout.fillWidth: true
                variant: root.section === "groups" ? "primary" : "link"
                Accessible.name: "Saved groups (Ctrl+Alt+G)"
                onClicked: root.section = "groups"
            }
            HubButton {
                objectName: "feriaBrowserBookmarksSection"
                text: "Bookmarks"
                Layout.fillWidth: true
                variant: root.section === "bookmarks" ? "primary" : "link"
                onClicked: root.section = "bookmarks"
            }
            HubButton {
                objectName: "feriaBrowserHistorySection"
                text: "History"
                Layout.fillWidth: true
                variant: root.section === "history" ? "primary" : "link"
                onClicked: root.section = "history"
            }
            HubButton {
                objectName: "feriaBrowserSettingsSection"
                text: "Settings"
                Layout.fillWidth: true
                variant: root.section === "settings" || root.section === "sites" ? "primary" : "link"
                onClicked: root.section = "settings"
            }
        }
        RowLayout {
            visible: root.section === "settings"
            Layout.fillWidth: true
            spacing: 10
            HubField {
                id: settingSearch
                objectName: "feriaFindSetting"
                onVisibleChanged: if (visible && root.opened) focusSearch()
                placeholderText: "Search settings"
                Layout.fillWidth: true
                maximumLength: 100
                function focusSearch() {
                    if (!visible || !root.visible) return
                    forceActiveFocus()
                    selectAll()
                }
                function reset() { clear(); settingTopic.currentIndex = 0 }
                onTextEdited: if (text.length) settingTopic.currentIndex = 0
                onAccepted: settingsView.focusResult()
                Keys.onDownPressed: settingsView.focusResult()
                Keys.onEscapePressed: event => {
                    if (text.length || settingTopic.currentIndex > 0) reset()
                    else root.close()
                }
                Shortcut {
                    sequence: "Ctrl+F"
                    enabled: root.opened && settingSearch.visible
                    onActivated: settingSearch.focusSearch()
                }
            }
            FeriaBrowserPicker {
                id: settingTopic
                objectName: "feriaSettingCategory"
                label: "Settings category"
                Layout.fillWidth: false
                Layout.preferredWidth: Math.min(240, Math.max(150, root.width * 0.28))
                model: settingsView.categories
                currentIndex: 0
                onActivated: settingSearch.clear()
            }
            HubButton {
                objectName: "feriaShowAllSettings"
                visible: !!settingSearch.text || settingTopic.currentIndex > 0
                text: "Show all"
                onClicked: { settingSearch.reset(); settingSearch.focusSearch() }
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: theme.edge }
        StackLayout {
            Layout.minimumWidth: 0
            Layout.minimumHeight: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: ["tabs", "bookmarks", "history", "settings", "sites", "groups"].indexOf(root.section)
            ColumnLayout {
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    HubField {
                        id: tabSearch
                        objectName: "feriaTabSearch"
                        Layout.fillWidth: true
                        placeholderText: root.showingClosed ? "Search recently closed tabs"
                            : tabFilters.copies ? "Search duplicate tabs"
                            : "Search " + root.tabRows.length + " tabs or groups"
                                + (root.deck?.unopenedTabCount ? " · " + root.deck.unopenedTabCount + " unloaded" : "")
                        onAccepted: if (tabsList.currentItem) root.switchTab(tabsList.currentItem.modelData.id)
                        Keys.onDownPressed: tabsList.incrementCurrentIndex()
                        Keys.onUpPressed: tabsList.decrementCurrentIndex()
                    }
                    HubButton {
                        objectName: "feriaShowClosedTabs"
                        visible: root.closedRows.length > 0
                        variant: root.showingClosed ? "primary" : "tab"
                        text: root.showingClosed ? "Open tabs" : "Recently closed (" + root.closedRows.length + ")"
                        onClicked: root.switchList()
                    }
                    HubButton { visible: !root.showingClosed; objectName: "feriaBrowserNewTab"; text: "New tab"; onClicked: root.newTab(false) }
                    HubButton { visible: !root.showingClosed; objectName: "feriaBrowserNewPrivate"; text: "New private tab"; onClicked: root.newTab(true) }
                }
                FeriaTabFilters {
                    id: tabFilters
                    workspace: root.workspace
                    allowDuplicates: !root.windowEntry
                    Layout.fillWidth: true
                    visible: !root.showingClosed && !root.selectedTab
                    deck: root.deck
                    rows: root.tabRows
                    matches: root.filteredTabs
                    onCloseCopies: picks => {
                        if (root.rowsGeneration !== root.accountStore.browserGeneration || !picks.length) return
                        const queue = root.deck.closeQueue
                        root.close()
                        if (!queue.closeCopies(picks)) root.message("The tabs changed. Review the duplicates again.")
                    }
                }
                ColumnLayout {
                    visible: root.selectedTab !== null
                    Layout.fillWidth: true
                    spacing: 6
                    RowLayout {
                        Layout.fillWidth: true
                        HubLabel {
                            Layout.fillWidth: true
                            color: theme.ink
                            text: root.selectedTab ? root.selectedTab.title || root.selectedTab.target.url : ""
                        }
                        HubButton {
                            objectName: "feriaTabSplit"
                            readonly property var split: root.deck ? root.deck.splitView || null : null
                            readonly property bool paired: !!(split && split.selected && split.containsId(root.editingTab))
                            text: paired ? "Unsplit" : "Split"
                            Accessible.name: paired ? "Leave split view" : "Open side by side"
                            enabled: !root.windowEntry && !!split && (paired || !!split.partner(root.editingTab))
                            onClicked: {
                                if (paired) split.end()
                                else if (!split.start(root.editingTab)) {
                                    root.notify("Choose two open web pages in the same browsing mode.")
                                    return
                                }
                                root.close()
                            }
                        }
                        HubButton {
                            objectName: "feriaTabWindow"
                            text: "Window"
                            Accessible.name: "Move tab to a new window"
                            enabled: !!root.selectedView && !root.deck.entries[root.editingTab].hostWindow
                            onClicked: {
                                const id = root.editingTab
                                root.close()
                                root.deck.detachTab(id)
                            }
                        }
                        HubButton {
                            objectName: "feriaTabPin"
                            text: root.selectedTab && root.selectedTab.target.pinned ? "Unpin" : "Pin"
                            onClicked: if (root.selectedTab) root.deck.sessions.organizeBrowser(
                                root.editingTab, !root.selectedTab.target.pinned, root.selectedTab.target.tabGroup || "")
                        }
                        HubButton {
                            objectName: "feriaTabDuplicate"
                            text: "Duplicate"
                            onClicked: {
                                const id = root.editingTab
                                if (root.windowEntry?.hostWindow?.tabbed) root.close()
                                if (!root.deck.duplicateTab(id)) root.notify("This tab cannot be duplicated.")
                            }
                        }
                        HubButton {
                            objectName: "feriaTabMute"
                            text: root.selectedView && root.selectedView.audioMuted ? "Unmute" : "Mute"
                            enabled: !!root.selectedView
                            onClicked: root.deck.toggleTabMute(root.editingTab)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        FeriaPageToolButton {
                            objectName: "feriaTabLeft"
                            helpText: "Move tab left"
                            iconSource: "../../assets/icons/lucide/arrow-left.svg"
                            onClicked: root.deck.sessions.moveBrowser(root.editingTab, -1)
                        }
                        FeriaPageToolButton {
                            objectName: "feriaTabRight"
                            helpText: "Move tab right"
                            iconSource: "../../assets/icons/lucide/arrow-left.svg"; iconRotation: 180
                            onClicked: root.deck.sessions.moveBrowser(root.editingTab, 1)
                        }
                        HubField {
                            id: groupName
                            objectName: "feriaTabGroup"
                            Layout.fillWidth: true
                            placeholderText: "Group name · clear to ungroup"
                            maximumLength: 64
                            onAccepted: root.updateGroup()
                        }
                        HubButton { text: "Apply"; variant: "primary"; onClicked: root.updateGroup() }
                        HubButton { text: "Cancel"; variant: "link"; onClicked: root.editingTab = "" }
                    }
                }
                ListView {
                    id: tabsList
                    objectName: "feriaBrowserTabsList"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    model: root.filteredTabs
                    onModelChanged: currentIndex = count ? 0 : -1
                    highlightMoveDuration: 60
                    highlight: Rectangle { radius: 8; color: tabSearch.activeFocus ? theme.glassHi : "transparent" }
                    ScrollBar.vertical: Colosseum.HouseScrollBar { flick: tabsList }
                    delegate: RowLayout {
                        required property var modelData
                        width: ListView.view.width - 14
                        height: tabFilters.copies ? 52 : 58
                        FeriaBrowserCheckBox {
                            objectName: "feriaExtra_" + modelData.id
                            visible: tabFilters.copies && !!modelData.review
                            Layout.fillWidth: false
                            Layout.preferredWidth: 31
                            text: ""
                            Accessible.name: "Close extra tab " + (modelData.title || modelData.target.url)
                            checked: tabFilters.isPicked(modelData.review)
                            onToggled: tabFilters.toggle(modelData.review)
                        }
                        HubLabel {
                            visible: tabFilters.copies && !modelData.review
                            color: theme.gold
                            text: "Keep"
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: 10
                            spacing: 4
                            HubLabel { Layout.fillWidth: true; color: theme.ink; text: modelData.title || modelData.target.title || "New tab"; font.pixelSize: 13 }
                            HubLabel {
                                Layout.fillWidth: true
                                text: (modelData.target.privateBrowsing ? "Private · " : "")
                                    + (modelData.target.workspace ? modelData.target.workspace + " · " : "")
                                    + (modelData.windowGroup || root.inWindow(modelData) ? "Window · " : "")
                                    + (modelData.target.pinned ? "Pinned · " : "")
                                    + (modelData.target.tabGroup ? modelData.target.tabGroup + " · " : "")
                                    + (modelData.target.url || "about:blank")
                            }
                        }
                        FeriaPageToolButton {
                            objectName: "feriaTabActions_" + modelData.id
                            visible: !modelData.closed && !tabFilters.copies
                            iconSource: "../../assets/icons/lucide/sliders-horizontal.svg"
                            helpText: "Tab options for " + (modelData.title || "tab")
                            onClicked: root.showTabActions(modelData.id)
                        }
                        HubButton {
                            objectName: "feriaReopenWindow_" + modelData.id
                            visible: modelData.closed === true && modelData.windowCount > 1
                            text: "Window (" + (modelData.windowCount || 0) + ")"
                            Accessible.name: "Reopen window with " + (modelData.windowCount || 0) + " tabs"
                            onClicked: root.reopenWindow(modelData.windowGroup)
                        }
                        HubButton {
                            objectName: "feriaBrowserSwitch_" + modelData.id
                            text: modelData.closed ? "Reopen" : root.windowEntry?.sessionId === modelData.id ? "Current"
                                : root.inWindow(modelData) ? "Window"
                                : !root.windowEntry && root.deck.sessions.activeId === modelData.id ? "Current" : "Switch"
                            variant: "link"
                            onClicked: root.switchTab(modelData.id)
                            Accessible.name: (modelData.closed ? "Reopen " : "Switch to ") + (modelData.title || "tab")
                        }
                        HubButton {
                            objectName: "feriaBrowserClose_" + modelData.id
                            visible: !tabFilters.copies
                            text: modelData.closed ? "Forget" : "Close"
                            variant: "link"
                            onClicked: {
                                if (modelData.closed) root.deck.sessions.forgetBrowserClose(modelData.id)
                                else root.closeTab(modelData.id)
                            }
                            Accessible.name: (modelData.closed ? "Forget " : "Close ") + (modelData.title || "tab")
                        }
                    }
                    HubLabel {
                        anchors.centerIn: parent
                        visible: !root.filteredTabs.length
                        text: tabFilters.copies ? "No matching duplicates in this workspace."
                            : root.tabRows.length ? "No matching tabs" : "Open a new tab to start browsing."
                    }
                }
            }
            ColumnLayout {
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: !root.editingUrl.length
                    HubField {
                        id: bookmarkSearch
                        objectName: "feriaBrowserBookmarkSearch"
                        enabled: !bulk.active
                        Layout.fillWidth: true
                        placeholderText: root.allowNotes ? "Search bookmarks and notes" : "Search bookmarks"
                        onTextChanged: { root.bookmarkQuery = text; root.refreshRows() }
                    }
                    FeriaBrowserPicker {
                        id: bookmarkOrder
                        objectName: "feriaBookmarkSort"
                        visible: !bulk.active && !bookmarkTools.editing
                        Layout.fillWidth: false
                        Layout.preferredWidth: root.width < 700 ? 112 : 148
                        label: "Sort bookmarks"
                        model: ["Bar order", "Newest", "Oldest", "A to Z", "Z to A", "Last visited"]
                    }
                    HubButton {
                        objectName: "feriaBookmarkStartSelection"
                        visible: bulk.available && !bulk.active && !bookmarkTools.editing
                        enabled: !!root.shownBookmarks.length
                        text: "Select"
                        onClicked: { root.statusText = ""; bulk.start() }
                    }
                    HubButton {
                        objectName: "feriaBookmarkUndo"
                        visible: bulk.undoable && !bulk.active && !bookmarkTools.editing
                        text: "Undo"
                        Accessible.name: "Undo last bookmark change"
                        onClicked: bulk.undo()
                    }
                    HubButton {
                        objectName: "feriaBrowserBookmarkCurrent"
                        visible: !bulk.active
                        text: root.width < 765 ? (root.currentBookmarked ? "Unsave page" : "Save page")
                            : root.currentBookmarked ? "Remove current bookmark" : "Bookmark current page"
                        enabled: /^https?:\/\//i.test(root.currentUrl)
                        onClicked: root.setBookmark(root.currentUrl, root.currentTitle || root.currentUrl, !root.currentBookmarked)
                    }
                }
                FeriaBookmarkSelection {
                    id: bulk
                    objectName: "feriaBookmarkSelection"
                    Layout.fillWidth: true
                    store: root.accountStore
                    generation: root.rowsGeneration
                    source: root.shownBookmarks
                    visible: active && !root.editingUrl.length
                    onMessage: text => root.notify(text)
                    onChanged: root.refreshRows()
                }
                FeriaBookmarkTools {
                    id: bookmarkTools
                    workspace: root.workspace
                    allowOpenGroup: root.workspaceActions
                    objectName: "feriaBookmarkTools"
                    Layout.fillWidth: true
                    visible: !root.editingUrl.length && !bulk.active
                    accountStore: root.accountStore
                    deck: root.deck
                    generation: root.rowsGeneration
                    total: root.bookmarkTotal
                    onGroupOpened: root.close()
                    onMessage: text => root.notify(text)
                    onChanged: root.refreshRows()
                }
                ColumnLayout {
                    objectName: "feriaBrowserBookmarkEditor"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    visible: root.editingUrl.length > 0
                    spacing: 10
                    RowLayout {
                        Layout.fillWidth: true
                        HubLabel {
                            Layout.fillWidth: true
                            text: root.editingNote ? (editTitle.text || editAddress.text)
                                : root.creatingBookmark ? "New bookmark" : "Edit bookmark"
                            color: theme.ink
                            font.pixelSize: 13
                        }
                        HubButton {
                            objectName: "feriaBookmarkNoteToggle"
                            visible: root.allowNotes
                            text: root.editingNote ? "Bookmark details" : editNote.length ? "Edit note" : "Add note"
                            variant: "tab"
                            onClicked: root.showNote(!root.editingNote)
                        }
                    }
                    HubField {
                        id: editTitle
                        visible: !root.editingNote
                        objectName: "feriaBrowserBookmarkEditTitle"
                        Layout.fillWidth: true
                        placeholderText: "Name"
                        maximumLength: 300
                        onAccepted: root.saveEdit()
                    }
                    HubField {
                        id: editAddress
                        visible: !root.editingNote
                        objectName: "feriaBrowserBookmarkEditAddress"
                        Layout.fillWidth: true
                        placeholderText: "Web address"
                        inputMethodHints: Qt.ImhUrlCharactersOnly
                        onAccepted: root.saveEdit()
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !root.editingNote
                        HubField {
                            id: editFolder
                            objectName: "feriaBookmarkEditFolder"
                            Layout.fillWidth: true
                            placeholderText: "Folder  ·  e.g. Travel/Japan"
                            maximumLength: 240
                            onAccepted: root.saveEdit()
                        }
                        HubButton {
                            objectName: "feriaBookmarkReadLater"
                            text: root.editReading ? "In reading list" : "Read later"
                            selected: !!root.editReading
                            variant: "tab"
                            onClicked: root.editReading = root.editReading ? "" : "unread"
                            Accessible.name: root.editReading ? "Remove from reading list" : "Add to reading list"
                        }
                        HubButton {
                            objectName: "feriaBookmarkShortcut"
                            text: root.editShortcut ? "On new tabs" : "Add to new tabs"
                            variant: "tab"
                            selected: root.editShortcut
                            Accessible.name: root.editShortcut ? "Remove new tab shortcut" : "Show shortcut on new tabs"
                            onClicked: {
                                root.editShortcut = !root.editShortcut
                                if (!root.editShortcut) root.editSiteWindow = false
                            }
                        }
                    }
                    HubLabel {
                        Layout.fillWidth: true
                        visible: root.editingNote
                        text: editAddress.text
                    }
                    ScrollView {
                        id: noteScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumHeight: 42
                        Layout.preferredHeight: 120
                        visible: root.editingNote
                        contentWidth: availableWidth
                        clip: true
                        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: noteScroll.contentItem }
                        TextArea {
                            id: editNote
                            objectName: "feriaBookmarkNote"
                            Accessible.name: "Bookmark note"
                            placeholderText: "Write a note for this page"
                            textFormat: TextEdit.PlainText
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            font.family: theme.ui
                            font.pixelSize: 15
                            padding: 14
                            rightPadding: 23
                            color: theme.ink
                            placeholderTextColor: theme.inkDimmer
                            selectionColor: theme.gold
                            selectedTextColor: "#141207"
                            background: Rectangle {
                                radius: 8
                                color: "#101116"
                                border.color: editNote.activeFocus ? theme.gold : theme.edge
                            }
                            Keys.onPressed: event => {
                                if (event.modifiers === Qt.ControlModifier
                                        && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                                    event.accepted = true
                                    if (!event.isAutoRepeat) root.saveEdit()
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.editingNote
                        HubLabel {
                            Layout.fillWidth: true
                            text: "Saved on this device. Notes stay out of HTML exports."
                        }
                        HubLabel {
                            text: editNote.text.length + " / 4000"
                            color: editNote.text.length > 4000 ? theme.gold : theme.inkDim
                        }
                    }
                    HubLabel {
                        objectName: "feriaBrowserBookmarkEditError"
                        Layout.fillWidth: true
                        visible: root.editError.length > 0
                        text: root.editError
                        color: theme.gold
                        Accessible.name: text
                    }
                    RowLayout {
                        spacing: 8
                        HubButton { objectName: "feriaBrowserBookmarkEditSave"; text: "Save"; variant: "primary"; onClicked: root.saveEdit() }
                        HubButton { objectName: "feriaBrowserBookmarkEditCancel"; text: "Cancel"; variant: "link"; onClicked: root.cancelEdit() }
                        FeriaBrowserCheckBox {
                            objectName: "feriaBookmarkSiteWindow"
                            visible: root.providerId === "browser" && !root.privateBrowsing && !root.editingNote
                            text: "Open shortcut in its own window"
                            checked: root.editSiteWindow
                            Accessible.description: "Adds a regular new tab shortcut for this site in Feria."
                            onClicked: {
                                root.editSiteWindow = checked
                                if (checked) root.editShortcut = true
                            }
                        }
                    }
                    Item { Layout.fillHeight: true; visible: !root.editingNote }
                }
                ListView {
                    id: bookmarksList
                    objectName: "feriaBrowserBookmarksList"
                    Layout.fillWidth: true; Layout.fillHeight: true
                    visible: !root.editingUrl.length
                    clip: true
                    spacing: 4
                    model: bulk.displayed
                    ScrollBar.vertical: Colosseum.HouseScrollBar { flick: bookmarksList }
                    delegate: RowLayout {
                        id: bookmarkRow
                        required property var modelData
                        required property int index
                        readonly property bool marked: bulk.active && bulk.picked.has(modelData.url)
                        width: ListView.view.width - 14
                        height: 58
                        HubButton {
                            objectName: "feriaBookmarkPick_" + index
                            visible: bulk.choosing
                            variant: "tab"
                            selected: bookmarkRow.marked
                            text: selected ? "Selected" : "Select"
                            Layout.preferredWidth: 90
                            Accessible.name: "Select " + (bookmarkRow.modelData.title || bookmarkRow.modelData.url)
                            Accessible.checkable: true
                            Accessible.checked: selected
                            onClicked: bulk.toggle(bookmarkRow.index, false)
                            MouseArea {
                                anchors.fill: parent
                                onPressed: mouse => { mouse.accepted = !!(mouse.modifiers & Qt.ShiftModifier) }
                                onClicked: bulk.toggle(bookmarkRow.index, true)
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            HubButton {
                                objectName: "feriaBrowserBookmark_" + index
                                leftAligned: true
                                Layout.fillWidth: true
                                text: modelData.title || modelData.url
                                variant: "link"
                                visible: !bulk.step
                                onClicked: bulk.active ? bulk.toggle(bookmarkRow.index, false) : root.navigate(modelData.url)
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: bulk.choosing
                                    onPressed: mouse => { mouse.accepted = !!(mouse.modifiers & Qt.ShiftModifier) }
                                    onClicked: bulk.toggle(bookmarkRow.index, true)
                                }
                            }
                            HubLabel {
                                visible: !!bulk.step
                                Layout.fillWidth: true
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: theme.ink
                                text: bookmarkRow.modelData.title || bookmarkRow.modelData.url
                            }
                            HubLabel {
                                Layout.fillWidth: true
                                text: (root.allowNotes && modelData.note ? "Note  ·  " : "")
                                    + (modelData.folder ? modelData.folder + "  ·  " : "") + modelData.url
                            }
                        }
                        HubButton {
                            objectName: "feriaOpenSiteWindow_" + index
                            visible: !bulk.active && modelData.siteWindow === true && !root.privateBrowsing
                                && root.providerId === "browser"
                            variant: "link"
                            text: "Window"
                            Accessible.name: "Open in site window"
                            onClicked: {
                                if (root.deck.openSiteWindow(modelData.url, root.rowsGeneration, root.sourceEntry)) root.close()
                                else root.notify("Couldn't open this site window.")
                            }
                        }
                        HubButton {
                            objectName: "feriaBookmarkRead_" + index
                            visible: !bulk.active && !!modelData.reading
                            variant: "link"
                            text: modelData.reading === "read" ? "Read" : "Unread"
                            Accessible.name: modelData.reading === "read" ? "Mark unread" : "Mark as read"
                            onClicked: root.toggleRead(modelData)
                        }
                        HubButton {
                            objectName: "feriaBrowserBookmarkEdit_" + index
                            visible: !bulk.active
                            text: "Edit"
                            variant: "link"
                            onClicked: root.beginEdit(modelData)
                            Accessible.name: "Edit bookmark " + (modelData.title || modelData.url)
                        }
                        HubButton {
                            objectName: "feriaBrowserBookmarkRemove_" + index
                            visible: !bulk.active
                            text: "Remove"
                            variant: "link"
                            onClicked: root.removeBookmark(modelData.url)
                            Accessible.name: "Remove bookmark " + (modelData.title || modelData.url)
                        }
                    }
                    HubLabel {
                        objectName: "feriaBrowserBookmarksEmpty"
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, parent.width - 24)
                        visible: !root.shownBookmarks.length
                        text: bookmarkTools.readingOnly ? "Choose Read later when editing a bookmark."
                            : bookmarkTools.folder ? "No matching bookmarks in this folder."
                            : root.bookmarkTotal ? "No bookmarks match \u201c" + root.bookmarkQuery.trim() + "\u201d."
                                                 : "Save a page to find it here later."
                    }
                }
            }
            FeriaHistoryPage {
                id: historyPage
                rows: root.historyRows
                account: root.accountStore
                generation: root.rowsGeneration
                total: root.historyTotal
                allowNewTab: !!root.deck && !!root.deck.openWebTab
                onQueryChanged: {
                    root.historyQuery = query
                    if (root.visible) root.refreshRows()
                }
                onReport: text => { root.refreshRows(); root.notify(text) }
                onNavigate: url => root.navigate(url)
                onRemoveOne: url => root.removeHistory(url)
                onClearAll: root.clearHistory()
                onOpenInTab: url => {
                    const privateTab = root.privateBrowsing
                    root.close()
                    if (root.windowEntry) root.deck.openWebTab(privateTab, true, url, root.workspace, root.windowEntry.hostWindow)
                    else root.deck.openWebTab(privateTab, true, url)
                }
            }
            FeriaBrowserSettings {
                id: settingsView
                objectName: "feriaBrowserPreferences"
                search: settingSearch.text
                category: Math.max(0, settingTopic.currentIndex)
                webSettings: root.providerId === "browser" && !root.privateBrowsing
                onSitesRequested: root.section = "sites"
                sitesAvailable: !!root.sourceBrowser?.profile
                accountStore: root.accountStore
                preferences: root.preferences
                currentUrl: root.currentUrl
                savedTabCount: root.workspaceActions ? root.savedTabCount : 0
                onPreferenceRequested: (key, value) => root.setPreference(key, value)
                onPrivacyRequested: { root.close(); root.privacyRequested() }
                onRestoreRequested: { root.close(); root.deck.restoreTabs(root.providerId) }
                onDismissRequested: { root.deck.dismissRestoreTabs(root.providerId); root.refreshRows() }
                onMessage: text => root.notify(text)
            }
            FeriaSiteSettings {
                accountStore: root.accountStore
                deck: root.deck
                sourceBrowser: root.sourceBrowser
                onBackRequested: root.section = "settings"
                onMessage: text => root.notify(text)
            }
            FeriaSavedGroups {
                deck: root.deck
                accountStore: root.accountStore
                onOpened: root.close()
                onMessage: text => root.notify(text)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            HubLabel { objectName: "feriaBrowserStatus"; Layout.fillWidth: true; text: root.statusText; Accessible.name: text }
            HubButton {
                objectName: "feriaBrowserTaskManager"
                visible: !root.libraryPage && !!root.deck && !!root.deck.policy
                text: "Tab activity"
                Accessible.name: "Tab activity and task manager (Shift+Escape)"
                variant: "link"
                onClicked: { root.close(); root.tasksRequested() }
            }
            FeriaPageToolButton {
                objectName: "feriaBrowserMedia"
                visible: !root.libraryPage && !!root.deck && !!root.deck.browserForSession
                iconSource: "../../assets/icons/lucide/audio-lines.svg"
                helpText: "Media controls (Ctrl+Alt+M)"
                onClicked: { root.close(); root.mediaRequested() }
            }
            HubButton {
                objectName: "feriaBrowserNewWindow"
                visible: root.section === "tabs" && !!root.deck && !!root.deck.openDesktopTab
                text: "New window"
                Accessible.name: "New window (Ctrl+N)"
                variant: "link"
                onClicked: { root.close(); root.deck.openDesktopTab(root.privateBrowsing) }
            }
            HubButton {
                objectName: "feriaBrowserInspector"
                visible: !root.libraryPage && root.inspectorAvailable
                text: root.deck && root.deck.inspectorAttached ? "Show developer tools" : "Developer tools"
                Accessible.name: text + " (F12)"
                variant: "link"
                onClicked: { root.close(); root.inspectorRequested() }
            }
            HubButton {
                visible: root.libraryPage
                text: "Downloads"
                variant: "link"
                onClicked: { root.close(); root.downloadsRequested() }
            }
            HubButton { objectName: "feriaBrowserMenuDismiss"; text: "Done"; onClicked: root.close() }
        }
    }
}
