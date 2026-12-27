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
    property bool compact: false
    property bool siteWindowMode: false
    implicitWidth: siteWindowMode ? 70 : compact ? 108 : 146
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
    property var commands: null
    property var deck: null
    property var sourceEntry: deck ? deck.activeEntry || null : null
    property var sourceBrowser: deck ? deck.activeBrowser || null : null
    property string sourceId: deck && deck.sessions ? deck.sessions.activeId : ""
    property int popupOffset: 0
    property Item dock: null
    property Item addressDock: null
    readonly property int addressHeight: addressOpen && !addressDock ? addressPanel.height : 0
    signal newTabRequested(string address, bool foreground)
    signal tabRequested(string id)
    property var addressTabs: null
    // A focused Qt Quick popup can prevent the window's Shortcut objects
    // from receiving tab keys. Only accept targets in this host's strip.
    function switchFromAddress(key, modifiers) {
        if (!addressOpen || !addressTabs?.length) return false
        const rows = addressTabs
        const current = rows.findIndex(row => row.id === sourceId)
        if (current < 0) return false
        let index
        if (modifiers === Qt.ControlModifier && key >= Qt.Key_1 && key <= Qt.Key_9)
            index = key === Qt.Key_9 ? rows.length - 1 : key - Qt.Key_1
        else if (modifiers === Qt.ControlModifier && (key === Qt.Key_Tab || key === Qt.Key_PageDown))
            index = (current + 1) % rows.length
        else if ((modifiers === Qt.ControlModifier && key === Qt.Key_PageUp)
                || (modifiers === (Qt.ControlModifier | Qt.ShiftModifier)
                    && (key === Qt.Key_Tab || key === Qt.Key_Backtab)))
            index = (current + rows.length - 1) % rows.length
        else return false
        if (rows[index] && current !== index) tabRequested(rows[index].id)
        return true
    }
    readonly property bool popupOpen: addressOpen || historyPopup.visible
    readonly property bool addressOpen: addressPanel.visible
    signal backRequested()
    signal forwardRequested()
    signal reloadRequested()
    signal addressAccepted(string address)
    signal editingCancelled()
    signal addressEditingStarted()
    signal findRequested()
    function focusAddress(search) {
        addressEditingStarted()
        addressPanel.open()
        addressEditor.begin(search)
    }
    function hideAddress() { addressPanel.close() }
    FeriaAddressDrop {
        parent: root.addressDock
        deck: root.deck
        entry: root.sourceEntry
        onDraft: text => {
            root.focusAddress(false)
            addressEditor.reviewDrop(text)
        }
    }
    function addressContext(x, y) {
        focusAddress(false)
        addressEditor.showMenu(x - addressPanel.x - addressPanel.leftPadding,
                               y - addressPanel.y - addressPanel.topPadding)
    }
    function cancelAddressEditing() {
        if (!addressPanel.visible) return false
        addressEditor.dismiss()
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
            visible: !root.siteWindowMode
            iconSource: "../../assets/icons/lucide/arrow-left.svg"; iconRotation: 180
            helpText: "Forward (Alt+Right)"
            enabled: root.canGoForward
            onClicked: root.forwardRequested()
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: root.openHistory(true) }
        }
        FeriaPageToolButton {
            objectName: "feriaBrowserReload"
            visible: !root.siteWindowMode
            iconSource: root.loading ? "../../assets/icons/reader2/close.svg" : "../../assets/icons/lucide/rotate-cw.svg"
            helpText: root.loading ? "Stop loading" : "Reload (Ctrl+R / F5)"
            enabled: root.browserReady
            onClicked: root.reloadRequested()
        }
        FeriaPageToolButton {
            objectName: root.showHome ? "feriaToolbarHome" : "feriaBrowserAddressToggle"
            visible: !root.compact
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
        // Expand the existing field in place. Suggestions overlay the page
        // so typing never changes the viewport of a live browser tab.
        parent: root.addressDock || root.dock || root
        readonly property bool inlineEditing: !!root.addressDock
        readonly property real room: root.overlay ? Math.max(0, root.overlay.width - 16) : 520
        x: {
            if (!root.overlay) return 0
            if (!inlineEditing)
                return root.dock ? 0 : Math.min(0, root.overlay.width - root.mapToItem(root.overlay, 0, 0).x - width - 12)
            const left = parent.mapToItem(root.overlay, 0, 0).x
            return Math.round(Math.max(8 - left, Math.min((parent.width - width) / 2, room + 8 - left - width)))
        }
        y: inlineEditing ? Math.round((parent.height - addressEditor.inputHeight) / 2) - padding
                         : parent.height + (root.dock ? 0 : 8 + root.popupOffset)
        width: inlineEditing ? (parent.width < 300 ? room : Math.min(room, parent.width + 2 * padding))
              : root.dock ? root.dock.width : root.overlay ? Math.min(520, Math.max(0, root.overlay.width - 24)) : 520
        height: 2 * padding + addressEditor.inputHeight + addressEditor.extraHeight
        padding: inlineEditing ? 4 : 8
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        onClosed: addressEditor.clear()
        background: Rectangle {
            radius: root.dock && !root.addressDock ? 0 : 12
            color: theme.biblioWashTop
            border.color: theme.edge
        }
        contentItem: FeriaAddressInput {
            id: addressEditor
            toolbar: root
            availableHeight: root.overlay ? root.overlay.height - (root.dock ? root.dock.height : 52) - 170 : 276
        }
    }
}
