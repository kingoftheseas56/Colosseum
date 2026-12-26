// Copyright (C) 2022 The Qt Company Ltd.
// SPDX-License-Identifier: BSD-3-Clause
// Adapted from Qt Quick Nano Browser's WebToolBar.qml and BrowserWindow.qml,
// qt/qtwebengine c8e817ac60146921c9d73de2e420e1445c9cf513 (Qt 6.11).
// See NanoBrowser-LICENSE.txt. Feria supplies engine actions and Colosseum styling.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../account" as AccountUi
import ".." as Colosseum

Item {
    id: root
    implicitWidth: 146
    implicitHeight: 36
    readonly property Item overlay: Overlay.overlay
    property string currentUrl: ""
    property bool canGoBack: false
    property bool canGoForward: false
    property bool loading: false
    property bool browserReady: false
    property bool showHome: false
    signal homeRequested()
    property var accountStore: null
    property var deck: null
    property var sourceEntry: deck ? deck.activeEntry || null : null
    property var sourceBrowser: deck ? deck.activeBrowser || null : null
    property string sourceId: deck && deck.sessions ? deck.sessions.activeId : ""
    property int popupOffset: 0
    property Item dock: null
    readonly property int addressHeight: addressOpen ? addressPanel.height : 0
    signal newTabRequested(string address, bool foreground)
    signal tabRequested(string id)
    readonly property bool popupOpen: addressOpen || historyPopup.visible
    property bool addressEdited: false
    readonly property bool addressOpen: addressPanel.visible
    property var suggestionRows: []
    function clearSuggestions() {
        suggestionRows = []
        suggestions.currentIndex = -1
    }
    function updateSuggestions() {
        suggestions.currentIndex = -1
        if (!addressPanel.visible || !addressEdited || !accountStore
                || !address.text.trim().length) {
            clearSuggestions()
            return
        }
        // The native store performs matching and ordering. QML only merges.
        var query = address.text.trim()
        const scope = /^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.exec(query)
        if (scope) query = query.substring(scope[0].length)
        const kind = scope ? scope[1].toLowerCase() : ""
        const tabs = deck && sourceEntry && (!kind || kind === "tabs")
            ? deck.sessions.browsers().filter(function(row) {
                if (row.id === root.sourceId
                        || !!row.target.privateBrowsing !== !!root.sourceEntry.descriptor.privateBrowsing)
                    return false
                const text = [row.title, row.target.url, row.target.tabGroup].join(" ").toLowerCase()
                return query.toLowerCase().split(/\s+/).every(word => text.includes(word))
            }).map(row => ({url: row.target.url, title: row.title, tabId: row.id})) : []
        const privateTab = !!(sourceEntry && sourceEntry.descriptor.privateBrowsing)
        const groups = [tabs,
            kind === "reading" ? accountStore.searchBrowserBookmarks(query).filter(row => !!row.reading)
                : !kind || kind === "bookmarks" ? accountStore.searchBrowserBookmarks(query, 6) : [],
            !privateTab && (!kind || kind === "history") ? accountStore.searchBrowserHistory(query) : []]
        var rows = []
        var seen = new Set()
        for (var g = 0; g < groups.length && rows.length < 6; ++g) {
            for (var i = 0; i < groups[g].length && rows.length < 6; ++i) {
                var row = groups[g][i]
                var url = row && row.url ? String(row.url) : ""
                if (!url.length || (!row.tabId && seen.has(url))) continue
                seen.add(url)
                rows.push({url: url, title: row.title ? String(row.title) : "", tabId: row.tabId || "",
                           visit: g === 2 ? row : null, generation: accountStore.browserGeneration,
                           source: g === 0 ? "Switch to tab" : g === 1
                               ? (kind === "reading" ? "Reading list" : "Bookmark") : "History"})
            }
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
        if (index < 0 || index >= suggestionRows.length) return
        const row = suggestionRows[index]
        hideAddress()
        if (row.tabId) tabRequested(row.tabId)
        else addressAccepted(row.url)
    }
    signal backRequested()
    signal forwardRequested()
    signal reloadRequested()
    signal addressAccepted(string address)
    signal editingCancelled()
    signal addressEditingStarted()
    signal findRequested()
    function focusAddress(search) {
        addressEdited = false
        clearSuggestions()
        addressEditingStarted()
        addressPanel.open()
        address.forceActiveFocus()
        if (search) {
            address.text = "? "
            address.cursorPosition = address.length
        } else {
            address.text = root.currentUrl
            address.selectAll()
        }
        addressEdited = false
        clearSuggestions()
    }
    function hideAddress() { addressPanel.close() }
    function cancelAddressEditing() {
        if (!addressPanel.visible) return false
        addressMenu.close()
        hideAddress()
        root.editingCancelled()
        return true
    }
    onVisibleChanged: if (!visible) hideAddress()
    Colosseum.Theme { id: theme }

    RowLayout {
        anchors.fill: parent
        spacing: 6
        FeriaPageToolButton {
            objectName: "feriaBrowserBack"
            iconSource: "../../assets/icons/lucide/arrow-left.svg"
            helpText: "Back (Alt+Left)"
            enabled: root.canGoBack
            onClicked: root.backRequested()
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.openHistory(false) }
        }
        FeriaPageToolButton {
            objectName: "feriaBrowserForward"
            iconSource: "../../assets/icons/lucide/arrow-left.svg"; iconRotation: 180
            helpText: "Forward (Alt+Right)"
            enabled: root.canGoForward
            onClicked: root.forwardRequested()
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.openHistory(true) }
        }
        FeriaPageToolButton {
            objectName: "feriaBrowserReload"
            iconSource: root.loading ? "../../assets/icons/reader2/close.svg" : "../../assets/icons/lucide/rotate-cw.svg"
            helpText: root.loading ? "Stop loading" : "Reload (Ctrl+R / F5)"
            enabled: root.browserReady
            onClicked: root.reloadRequested()
        }
        FeriaPageToolButton {
            objectName: root.showHome ? "feriaToolbarHome" : "feriaBrowserAddressToggle"
            iconSource: root.showHome ? "../../assets/icons/tabs/home.svg" : "../../assets/icons/link.svg"
            helpText: root.showHome ? "Home (Alt+Home)" : "Web address (Ctrl+L)"
            variant: addressPanel.visible ? "secondary" : "link"
            Accessible.description: root.showHome ? "Go to the browser home page" : "Show or hide the web address"
            onClicked: {
                if (root.showHome) { root.hideAddress(); root.homeRequested(); return }
                if (addressPanel.visible) root.cancelAddressEditing()
                else root.focusAddress()
            }
        }
    }
    function openHistory(forward) {
        if (!deck || !sourceBrowser || !sourceId) return
        historyPopup.sessionId = sourceId
        historyPopup.revision = sourceBrowser.navigation.historyRevision
        historyPopup.forward = forward
        historyPopup.open()
    }
    Popup {
        id: historyPopup
        objectName: "feriaPageHistory"
        property string sessionId: ""
        property int revision: -1
        property bool forward: false
        readonly property var browser: visible && root.deck && root.sourceId === sessionId
            ? root.sourceBrowser : null
        onBrowserChanged: if (!browser) close()
        Connections {
            target: historyPopup.browser ? historyPopup.browser.navigation : null
            function onHistoryRevisionChanged() { historyPopup.close() }
        }
        y: root.height + 8 + root.popupOffset
        width: Math.min(380, root.overlay ? root.overlay.width - 24 : 380)
        height: Math.min(336, historyRows.count * 40 + 16)
        padding: 8
        focus: true
        background: Rectangle { radius: 12; color: theme.biblioWashTop; border.color: theme.edge }
        contentItem: ListView {
            id: historyRows
            clip: true
            model: !historyPopup.browser ? null : historyPopup.forward
                ? historyPopup.browser.history.forwardItems : historyPopup.browser.history.backItems
            delegate: AccountUi.AccountButton {
                required property var model
                width: historyRows.width
                height: 40
                variant: "link"
                text: model.title || String(model.url)
                Accessible.name: text
                contentItem: Text {
                    textFormat: Text.PlainText
                    text: parent.text
                    elide: Text.ElideRight
                    font.family: theme.ui
                    font.pixelSize: 13
                    color: theme.ink
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 8
                }
                onClicked: {
                    const offset = model.offset
                    historyPopup.close()
                    root.deck.historyOffset(historyPopup.sessionId, offset, historyPopup.revision)
                }
            }
        }
    }
    Popup {
        id: addressPanel
        objectName: "feriaBrowserAddressPanel"
        parent: root.dock || root
        x: !root.dock && root.overlay ? Math.min(0, root.overlay.width - root.mapToItem(root.overlay, 0, 0).x - width - 12) : 0
        y: parent.height + (root.dock ? 0 : 8 + root.popupOffset)
        width: root.dock ? root.dock.width : root.overlay ? Math.min(520, Math.max(0, root.overlay.width - 24)) : 520
        height: 52 + (suggestions.visible ? 6 + suggestions.height : 0)
        padding: 8
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onClosed: {
            root.addressEdited = false
            root.clearSuggestions()
            addressMenu.close()
            address.text = root.currentUrl
        }
        background: Rectangle {
            radius: root.dock ? 0 : 12
            color: theme.biblioWashTop
            border.color: theme.edge
        }
        contentItem: Column {
            spacing: 6
            TextField {
            id: address
            width: parent.width
            height: 36
            objectName: "feriaBrowserAddress"
            focus: true
            leftPadding: 12
            rightPadding: 12
            color: theme.ink
            selectionColor: theme.gold
            selectedTextColor: "#141207"
            placeholderTextColor: theme.inkDimmer
            placeholderText: "Search the web or enter an address"
            font.family: theme.ui
            font.pixelSize: 13
            selectByMouse: true
            Accessible.name: "Web address"
            Accessible.description: "Enter to open, Alt+Enter for a new tab. Search @tabs, @bookmarks, @reading or @history."
            Binding on text {
                when: !address.activeFocus && !addressMenu.visible
                value: root.currentUrl
                restoreMode: Binding.RestoreNone
            }
            onAccepted: {
                if (suggestions.currentIndex >= 0)
                    root.openSuggestion(suggestions.currentIndex)
                else if (!/^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.test(text.trim())) root.addressAccepted(text)
                else if (suggestions.count) root.openSuggestion(0)
            }
            onTextChanged: {
                if (addressPanel.visible && address.activeFocus) {
                    root.addressEdited = true
                    root.updateSuggestions()
                }
            }
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Delete && event.modifiers === Qt.ShiftModifier && suggestions.currentIndex >= 0) {
                    root.forgetSuggestion(suggestions.currentIndex)
                    event.accepted = true
                    return
                }
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                        && event.modifiers === Qt.ControlModifier
                        && /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(text.trim())) {
                    event.accepted = true
                    root.addressAccepted("https://www." + text.trim() + ".com")
                    return
                }
                if (root.deck && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                        && (event.modifiers & Qt.AltModifier)) {
                    event.accepted = true
                    const row = root.suggestionRows[suggestions.currentIndex]
                    if (!row && /^@(tabs|history|bookmarks|reading)(?:\s+|$)/i.test(text.trim())) return
                    root.newTabRequested(row ? row.url : text, !(event.modifiers & Qt.ShiftModifier))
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
                    root.findRequested()
                    event.accepted = true
                }
            }
            Keys.onEscapePressed: function(event) {
                root.cancelAddressEditing()
                event.accepted = true
            }
            background: Rectangle {
                radius: 10
                color: theme.glassTint
                border.width: 1
                border.color: address.activeFocus ? theme.gold : theme.edge
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onClicked: function(mouse) { addressMenu.popup(mouse.x, mouse.y) }
            }
            Menu {
                id: addressMenu
                objectName: "feriaAddressMenu"
                palette.window: theme.biblioWashTop
                palette.windowText: theme.ink
                palette.text: theme.ink
                palette.highlight: theme.glassHi
                palette.highlightedText: theme.ink
                font.family: theme.ui
                MenuItem { text: "Cut"; enabled: address.selectedText.length > 0; onTriggered: address.cut() }
                MenuItem { text: "Copy"; enabled: address.selectedText.length > 0; onTriggered: address.copy() }
                MenuItem { text: "Paste"; enabled: address.canPaste; onTriggered: address.paste() }
                MenuItem {
                    text: "Paste and go"
                    enabled: address.canPaste
                    onTriggered: {
                        address.clear()
                        address.paste()
                        if (address.text.trim().length) root.addressAccepted(address.text)
                    }
                }
                MenuItem { objectName: "feriaAddressDelete"; text: "Delete"; enabled: address.selectedText.length > 0; onTriggered: address.remove(address.selectionStart, address.selectionEnd) }
                MenuSeparator {}
                MenuItem { text: "Select all"; enabled: address.text.length > 0; onTriggered: address.selectAll() }
            }
        }

            ListView {
                id: suggestions
                objectName: "feriaAddressSuggestions"
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Address suggestions")
                width: parent.width
                height: visible ? Math.min(count * 46, root.overlay ? Math.max(46,
                    root.overlay.height - (root.dock ? root.dock.height : 52) - 170) : 276) : 0
                visible: root.addressEdited && count > 0
                model: root.suggestionRows
                currentIndex: -1
                interactive: contentHeight > height
                clip: true
                spacing: 2
                delegate: Rectangle {
                    required property int index
                    required property var modelData
                    objectName: "feriaAddressSuggestion_" + index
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
                            objectName: "feriaAddressSuggestionTitle_" + index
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
                            objectName: "feriaAddressSuggestionUrl_" + index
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
                        objectName: "feriaForgetSuggestion_" + index
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        visible: !!modelData.visit
                        iconSource: "../../assets/icons/reader2/close.svg"
                        helpText: "Remove from history (Shift+Delete)"
                        onClicked: root.forgetSuggestion(index)
                    }
                }
            }
        }
    }
}
