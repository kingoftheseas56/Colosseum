// Copyright (C) 2022 The Qt Company Ltd.
// SPDX-License-Identifier: BSD-3-Clause
// Adapted from Qt Quick Nano Browser's WebToolBar.qml and BrowserWindow.qml,
// qt/qtwebengine c8e817ac60146921c9d73de2e420e1445c9cf513 (Qt 6.11).
// See NanoBrowser-LICENSE.txt. Feria supplies engine actions and Colosseum styling.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "FeriaAddressTools.js" as LocalTools

// One input for the new-tab page and the address popup in every host.
// Suggestions stay local. Both entry points share privacy, activation and
// deletion rules. A page only sees text submitted for navigation.
FocusScope {
    id: root
    required property var toolbar
    property bool start: false
    property int availableHeight: 276
    readonly property int inputHeight: start ? 52 : 36
    readonly property string prefix: start ? "feriaStartAddress" : "feriaAddress"
    readonly property var accountStore: toolbar.accountStore
    readonly property var deck: toolbar.deck
    readonly property var sourceEntry: toolbar.sourceEntry
    readonly property var settings: accountStore ? accountStore.browserPreferences || ({}) : ({})
    readonly property bool privateTab: !!(sourceEntry && sourceEntry.descriptor.privateBrowsing)
    readonly property string completion: addressEdited && settings.completeHost !== false && address.activeFocus
        && !address.inputMethodComposing && !address.selectedText && address.cursorPosition === address.length
        && suggestions.currentIndex < 0 ? LocalTools.hostCompletion(address.text, suggestionRows) : ""
    readonly property string sourceId: toolbar.sourceId
    property bool addressEdited: false
    property bool initializing: false
    implicitHeight: inputHeight
    readonly property int extraHeight: suggestions.visible ? 6 + suggestions.height : 0

    Colosseum.Theme { id: theme }

    function begin(search) {
        initializing = true
        clearSuggestions()
        address.forceActiveFocus()
        if (search) {
            address.text = search === "commands" ? "> " : "? "
            address.cursorPosition = address.length
        } else {
            address.text = toolbar.currentUrl
            address.selectAll()
        }
        addressEdited = search === "commands"
        initializing = false
        if (addressEdited) updateSuggestions()
    }
    function showMenu(x, y) { addressMenu.popup(x, y) }
    function reviewDrop(text) {
        address.forceActiveFocus()
        address.text = text
        address.cursorPosition = address.length
        address.deselect()
        addressEdited = true
        updateSuggestions()
    }
    function dismiss() {
        addressEdited = false
        clearSuggestions()
        addressMenu.close()
        if (!start) toolbar.hideAddress()
    }
    function clear() {
        initializing = true
        addressMenu.close()
        addressEdited = false
        clearSuggestions()
        address.text = start ? "" : toolbar.currentUrl
        initializing = false
    }
    onSourceIdChanged: {
        if (start) clear()
        else if (toolbar?.addressOpen) dismiss()
    }
    onVisibleChanged: if (!visible && start) clear()
    property var suggestionRows: []
    function clearSuggestions() {
        suggestionRows = []
        suggestions.currentIndex = -1
    }
    function updateSuggestions() {
        suggestions.currentIndex = -1
        if (!visible || !addressEdited || !accountStore
                || !address.text.trim().length) {
            clearSuggestions()
            return
        }
        // The native store performs matching and ordering. QML only merges.
        var query = address.text.trim()
        if (query.startsWith(">")) {
            suggestionRows = toolbar.commands ? LocalTools.commands(toolbar.commands, query.slice(1),
                accountStore.browserGeneration, sourceId) : []
            if (!suggestionRows.length)
                suggestionRows = [{source:"No command found", title:"Use ? to search the web", url:"", hint:true}]
            suggestions.currentIndex = -1
            return
        }
        if (query.startsWith("=")) {
            const answer = LocalTools.calculate(query.slice(1))
            suggestionRows = [{source:"Calculator", title:answer || "Enter a calculation",
                               url:answer ? "Enter to select the answer" : "Try = (22 + 8) × 4",
                               answer:answer, hint:!answer, generation:accountStore.browserGeneration}]
            suggestions.currentIndex = -1
            return
        }
        const scope = /^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.exec(query)
        if (!scope && /^@[a-z0-9_-]*$/i.test(address.text)) {
            const options = LocalTools.shortcuts(query, privateTab, accountStore.browserSearchEngines || [],
                                                 accountStore.browserGeneration, settings.siteSearches)
            if (options.length) {
                suggestionRows = options
                suggestions.currentIndex = -1
                return
            }
        }
        if (scope) query = query.substring(scope[0].length)
        const kind = scope ? scope[1].toLowerCase() : ""
        const rankHost = !kind
        const tabs = deck && sourceEntry && ((!kind && settings.suggestTabs !== false) || kind === "tabs")
            ? deck.sessions.browsers().filter(function(row) {
                if (row.id === root.sourceId
                        || !!row.target.privateBrowsing !== !!root.sourceEntry.descriptor.privateBrowsing)
                    return false
                if (!kind && (row.target.workspace || "") !== (root.sourceEntry.workspace || "")) return false
                const text = [row.title, row.target.url, row.target.tabGroup, row.target.workspace].join(" ").toLowerCase()
                return query.toLowerCase().split(/\s+/).every(word => text.includes(word))
            }).map(row => ({url: row.target.url, title: (row.target.workspace ? row.target.workspace + " · " : "")
                                                 + (row.title || row.target.url), tabId: row.id})) : []
        // Rank only the eligible tabs; retain separate tab identities even
        // when they share a URL. Stable buckets preserve order within ties.
        const tabRanks = [[], [], []]
        for (const tab of tabs) {
            const rank = accountStore.addressSuggestionRank(query, tab.url, rankHost)
            if (rank >= 0) tabRanks[rank].push(tab)
        }
        const rows = []
        const seen = new Set()
        function append(group, source, history) {
            for (let i = 0; i < group.length && rows.length < 6; ++i) {
                const row = group[i]
                const url = row && row.url ? String(row.url) : ""
                if (!url.length || (!row.tabId && seen.has(url))) continue
                seen.add(url)
                rows.push({url, title: row.title ? String(row.title) : "", tabId: row.tabId || "",
                    visit: history ? row : null, generation: accountStore.browserGeneration, source})
            }
        }
        for (const bucket of tabRanks) append(bucket, "Switch to tab", false)
        // Native projections inspect cached host/search fields and return
        // only the remaining slots, not a potentially huge QVariantList.
        if (rows.length < 6 && (kind === "reading" || kind === "bookmarks" || (!kind && settings.suggestBookmarks !== false))) {
            const reading = kind === "reading"
            const result = accountStore.localAddressSuggestions(reading ? "reading" : "bookmarks", query,
                6 - rows.length, Array.from(seen), rankHost, privateTab)
            append(result, reading ? "Reading list" : "Bookmark", false)
        }
        if (rows.length < 6 && !privateTab && ((!kind && settings.suggestHistory !== false) || kind === "history")) {
            const result = accountStore.localAddressSuggestions("history", query, 6 - rows.length,
                Array.from(seen), rankHost, privateTab)
            append(result, "History", true)
        }
        suggestionRows = rows
        suggestions.currentIndex = -1
    }
    function forgetSuggestion(index) {
        const row = suggestionRows[index]
        if (!row || !row.visit || !accountStore || row.generation !== accountStore.browserGeneration) return
        accountStore.removeBrowserHistoryEntries(row.generation, [row.visit])
        updateSuggestions()
        suggestions.currentIndex = Math.min(index, suggestions.count - 1)
    }
    function openSuggestion(index) {
        if (index < 0 || index >= suggestionRows.length || !accountStore) return
        const row = suggestionRows[index]
        if (row.hint) return
        if (row.generation !== accountStore.browserGeneration) { dismiss(); return }
        if (row.prefix) {
            address.forceActiveFocus()
            address.text = row.prefix
            address.cursorPosition = address.length
            updateSuggestions()
            return
        }
        if (row.answer) {
            address.text = "= " + row.answer
            address.forceActiveFocus()
            address.select(2, address.length)
            return
        }
        if (row.command) {
            const commands = toolbar.commands
            dismiss()
            if (start) clear()
            if (commands && row.session === sourceId) commands.execute(row.command, row.session)
            return
        }
        dismiss()
        if (row.tabId) toolbar.tabRequested(row.tabId)
        else toolbar.addressAccepted(row.url)
    }

    TextField {
        id: address
        width: parent.width
        height: root.inputHeight
        objectName: root.start ? "feriaStartAddress" : "feriaBrowserAddress"
        FeriaAddressDrop {
            deck: root.deck
            entry: root.sourceEntry
            onDraft: text => root.reviewDrop(text)
        }
        focus: true
        leftPadding: root.start ? 48 : 12
        rightPadding: closeEditor.visible ? closeEditor.width + 8 : root.start ? 16 : 12
        maximumLength: 8192
        color: theme.ink
        selectionColor: theme.gold
        selectedTextColor: "#141207"
        placeholderTextColor: theme.inkDimmer
        placeholderText: root.start && root.toolbar.commands && width > 430
            ? "Search, enter an address or type > for commands" : "Search the web or enter an address"
        font.family: theme.ui
        font.pixelSize: root.start ? 16 : 13
        selectByMouse: true
        Accessible.name: "Web address"
        Accessible.description: "Enter to open, Alt+Enter for a new tab. Search @tabs, @bookmarks, @reading or @history. Use = to calculate."
            + (root.toolbar.commands ? " Use > or press F2 for commands." : "")
            + (completionText.visible ? " Tab completes " + text + root.completion : "")
        Binding on text {
            when: !root.start && !address.activeFocus && !addressMenu.visible
            value: root.toolbar.currentUrl
            restoreMode: Binding.RestoreNone
        }
        onAccepted: {
            if (!text.trim().length) return
            if (suggestions.currentIndex >= 0)
                root.openSuggestion(suggestions.currentIndex)
            else if (/^[>=]/.test(text.trim()) || root.suggestionRows[0]?.prefix) root.openSuggestion(0)
            else if (!/^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.test(text.trim())) root.toolbar.addressAccepted(text)
            else if (suggestions.count) root.openSuggestion(0)
        }
        onTextChanged: {
            if (root.visible && address.activeFocus && !root.initializing) {
                root.addressEdited = true
                root.updateSuggestions()
            }
        }
        Keys.onShortcutOverride: event => {
            if (!root.start && event.key === Qt.Key_Escape && !addressMenu.visible)
                event.accepted = true
        }
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                event.accepted = true
                root.showMenu(address.cursorRectangle.x, address.height)
                return
            }
            if ((event.key === Qt.Key_Right || event.key === Qt.Key_Tab)
                    && event.modifiers === Qt.NoModifier && !address.inputMethodComposing) {
                if (completionText.visible) {
                    event.accepted = true
                    address.insert(address.length, root.completion)
                    address.cursorPosition = address.length
                    return
                }
                if (event.key === Qt.Key_Tab && root.suggestionRows[Math.max(0, suggestions.currentIndex)]?.prefix) {
                    event.accepted = true
                    root.openSuggestion(Math.max(0, suggestions.currentIndex))
                    return
                }
            }
            if (event.key === Qt.Key_Delete && event.modifiers === Qt.ShiftModifier && suggestions.currentIndex >= 0) {
                root.forgetSuggestion(suggestions.currentIndex)
                event.accepted = true
                return
            }
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    && (event.modifiers === Qt.ControlModifier
                        || event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier))
                    && /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(text.trim())) {
                event.accepted = true
                const url = "https://www." + text.trim() + ".com"
                if (event.modifiers & Qt.ShiftModifier) {
                    if (root.deck?.openDesktopTab && root.deck.currentCommandSource(root.sourceEntry)
                            && root.deck.openDesktopTab(root.privateTab, url, root.sourceEntry.workspace)) root.dismiss()
                } else root.toolbar.addressAccepted(url)
                return
            }
            if (root.deck && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    && (event.modifiers & Qt.AltModifier)) {
                event.accepted = true
                if (/^[>=]/.test(text.trim())) return
                const row = root.suggestionRows[suggestions.currentIndex]
                if (row?.prefix || root.suggestionRows[0]?.prefix) return
                if (!row && /^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.test(text.trim())) return
                root.toolbar.newTabRequested(row ? row.url : text, !(event.modifiers & Qt.ShiftModifier))
                return
            }
            if (event.key === Qt.Key_Down && suggestions.count > 0) {
                suggestions.currentIndex = Math.min(suggestions.count - 1,
                                                    suggestions.currentIndex + 1)
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Up && suggestions.currentIndex >= 0) {
                suggestions.currentIndex -= 1
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
                root.toolbar.findRequested()
                event.accepted = true
            }
        }
        Keys.onEscapePressed: function(event) {
            if (root.start) root.clear()
            else root.toolbar.cancelAddressEditing()
            event.accepted = true
        }
        background: Rectangle {
            radius: root.start ? 16 : 10
            color: theme.glassTint
            border.width: 1
            border.color: address.activeFocus ? theme.gold : theme.edge
            Image {
                visible: root.start
                anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                width: 18; height: 18
                source: visible ? "../../assets/icons/lucide/search.svg" : ""
            }
        }
        Text {
            id: completionText
            objectName: root.prefix + "Completion"
            text: root.completion
            textFormat: Text.PlainText
            color: theme.inkDim
            font: address.font
            x: address.cursorRectangle.x + 1
            y: address.cursorRectangle.y
            height: address.cursorRectangle.height
            verticalAlignment: Text.AlignVCenter
            visible: !!text && x + implicitWidth <= address.width - address.rightPadding
        }
        ContextMenu.menu: FeriaMenu {
            id: addressMenu
            objectName: root.prefix + "Menu"
            width: 200
            component AddressAction: FeriaMenuAction { colors: addressMenu.menuColors }
            AddressAction { text: "Cut"; enabled: address.selectedText.length > 0; onTriggered: address.cut() }
            AddressAction { text: "Copy"; enabled: address.selectedText.length > 0; onTriggered: address.copy() }
            AddressAction { text: "Paste"; enabled: address.canPaste; onTriggered: address.paste() }
            AddressAction {
                text: "Paste and go"
                enabled: address.canPaste
                onTriggered: {
                    address.clear()
                    address.paste()
                    const input = address.text.trim()
                    if (/^[>=@]/.test(input)) {
                        address.forceActiveFocus()
                        root.addressEdited = true
                        root.updateSuggestions()
                    } else if (input) root.toolbar.addressAccepted(input)
                }
            }
            AddressAction { objectName: root.prefix + "Delete"; text: "Delete"; enabled: address.selectedText.length > 0; onTriggered: address.remove(address.selectionStart, address.selectionEnd) }
            MenuSeparator {}
            AddressAction { text: "Select all"; enabled: address.text.length > 0; onTriggered: address.selectAll() }
        }
    }

    FeriaPageToolButton {
        id: closeEditor
        objectName: root.prefix + "Cancel"
        anchors { right: address.right; rightMargin: 2; verticalCenter: address.verticalCenter }
        visible: !root.start && !!root.toolbar.addressDock
        focusPolicy: Qt.NoFocus
        iconSource: "../../assets/icons/lucide/x.svg"
        helpText: "Cancel editing (Esc)"
        onClicked: root.toolbar.cancelAddressEditing()
    }
    Rectangle {
        visible: root.start && suggestions.visible
        anchors.fill: suggestions
        anchors.margins: -4
        radius: 10
        color: theme.biblioWashTop
        border.color: theme.edge
    }
    ListView {
        id: suggestions
        objectName: root.prefix + "Suggestions"
        Accessible.role: Accessible.List
        Accessible.name: qsTr("Address suggestions")
        width: parent.width
        y: address.height + 6
        height: visible ? Math.min(count * 46, Math.max(46, root.availableHeight)) : 0
        visible: root.addressEdited && count > 0 && (!root.start || root.activeFocus)
        model: root.suggestionRows
        // The next keystroke replaces the entire model. Incubating offscreen
        // suggestions for an obsolete query can leave work pending in Qt.
        cacheBuffer: 0
        currentIndex: -1
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: suggestions }
        interactive: contentHeight > height
        clip: true
        spacing: 2
        delegate: Rectangle {
            required property int index
            required property var modelData
            objectName: root.prefix + "Suggestion_" + index
            Accessible.role: Accessible.ListItem
            Accessible.name: modelData.title && modelData.title !== modelData.url
                             ? modelData.title + " - " + modelData.url : modelData.url
            Accessible.selected: index === suggestions.currentIndex
            Accessible.onPressAction: root.openSuggestion(index)
            width: suggestions.width
            height: 44
            radius: 8
            color: index === suggestions.currentIndex ? theme.glassHi : "transparent"
            Column {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: modelData.visit ? 46 : 12
                anchors.topMargin: 5
                spacing: 2
                Text {
                    objectName: root.prefix + "SuggestionTitle_" + index
                    width: parent.width
                    text: modelData.source + " · " + (modelData.title || modelData.url)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 13
                }
                Text {
                    objectName: root.prefix + "SuggestionUrl_" + index
                    width: parent.width
                    text: modelData.url
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    color: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 11
                }
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.openSuggestion(index)
            }
            FeriaPageToolButton {
                objectName: (root.start ? "feriaStartForgetSuggestion_" : "feriaForgetSuggestion_") + index
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                visible: !!modelData.visit
                focusPolicy: Qt.NoFocus
                iconSource: "../../assets/icons/reader2/close.svg"
                helpText: "Remove from history (Shift+Delete)"
                onClicked: root.forgetSuggestion(index)
            }
        }
    }
}
