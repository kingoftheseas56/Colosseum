pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabColors.js" as Colors

// The selection is temporary presentation state. SessionStore still owns
// each live, pending or unloaded tab, including its group and pinned state.
Dialog {
    id: panel
    objectName: "feriaTabSelection"
    required property var strip
    signal message(string text)
    readonly property var deck: strip.deck
    property var ids: []
    property string anchorId: ""
    property int generation: -1
    readonly property var rows: ids.length ? strip.records.filter(row => ids.includes(row.id)) : []
    readonly property bool active: !!(ids.length && deck && deck.ready && strip.visible
        && deck.accountStore && deck.accountStore.browserGeneration === generation
        && (strip.windowHost || !deck.embeddedConsent) && !strip.closeQueue.busy && rows.length === ids.length
        && rows.every(row => deck.entries[row.id] && !deck.entries[row.id].closePending
            && !deck.entries[row.id].retiring && (deck.entries[row.id].hostWindow || null) === strip.windowHost
            && !deck.entries[row.id].fullSizeHost))
    readonly property bool allPinned: rows.length > 0 && rows.every(row => row.target.pinned)
    readonly property int closable: rows.filter(row => !row.target.pinned).length
    readonly property var audibleViews: deck ? rows.map(row => deck.entries[row.id]?.browser).filter(page => !!page) : []
    readonly property bool allMuted: audibleViews.length > 0 && audibleViews.every(page => page.audioMuted)
    readonly property string groupName: name.text.trim().replace(/\s+/g, " ")
    readonly property var existing: groupName ? strip.records.find(row =>
        !ids.includes(row.id) && row.target.tabGroup === groupName) : null
    property int chosenColor: 1
    readonly property int groupColor: existing ? (existing.target.tabGroupColor || 0) : chosenColor
    readonly property string originalGroup: rows.length
        && rows.every(row => row.target.tabGroup === rows[0].target.tabGroup) ? rows[0].target.tabGroup || "" : ""
    readonly property var activeRow: strip.records.find(row => row.id === anchorId) || rows[0] || null
    readonly property string site: activeRow && deck && deck.accountStore
        ? deck.accountStore.browserOrigin(activeRow.target.url || "") : ""
    readonly property string group: activeRow ? activeRow.target.tabGroup || "" : ""
    function clear() {
        if (visible) close()
        ids = []
        anchorId = ""
        generation = -1
        name.clear()
    }
    function validate() {
        if (ids.length && !active) clear()
    }
    onActiveChanged: if (!active && ids.length) Qt.callLater(validate)
    function choose(next, anchor) {
        if (!deck?.ready || !strip.visible || !next.length) { clear(); return }
        if (!ids.length) generation = deck.accountStore.browserGeneration
        anchorId = next.includes(anchor) ? anchor : next[0]
        ids = next
        validate()
    }
    function pick(id, modifiers) {
        if (!deck || !deck.ready || visible) return
        const shown = strip.displayed.map(row => row.id)
        const current = strip.activeId
        const index = shown.indexOf(id)
        if (index < 0) return
        const origin = shown.includes(anchorId) ? anchorId : current
        const extend = modifiers & Qt.ShiftModifier
        const keep = modifiers & Qt.ControlModifier
        const next = new Set(active ? ids : (current && current !== id && shown.includes(current) ? [current] : []))
        if (extend && shown.includes(origin)) {
            if (!keep) next.clear()
            const start = shown.indexOf(origin)
            for (let i = Math.min(start, index); i <= Math.max(start, index); ++i) next.add(shown[i])
        } else if (next.has(id)) next.delete(id)
        else next.add(id)
        choose(Array.from(next), extend ? origin : id)
    }
    function openFor(id) {
        if (!active || !ids.includes(id)) choose([id], id)
        if (!active) return
        anchorId = id
        name.text = originalGroup
        chosenColor = rows[0].target.tabGroupColor || 1
        open()
    }
    function expand(kind) {
        if (!active) return
        const selected = strip.records.filter(row =>
            kind === "all" || (kind === "group" && row.target.tabGroup === group)
            || (kind === "site" && deck.accountStore.browserOrigin(row.target.url || "") === site))
        choose(selected.map(row => row.id), anchorId)
        name.text = originalGroup
        chosenColor = rows[0]?.target.tabGroupColor || 1
    }
    function finish(ok, success) {
        clear()
        if (!ok) message("Those tabs changed. Select the tabs again.")
        else if (success) message(success)
    }
    function groupSelected(remove) {
        if (!active || (!remove && !groupName)) return
        const next = remove ? "" : groupName
        const color = remove ? 0 : groupColor
        if (next && strip.folded.includes(next)) strip.toggleGroup(next)
        finish(deck.sessions.groupBrowserTabs(ids, next, color, strip.windowId))
    }
    function mute() {
        if (!active || !audibleViews.length) return
        const value = !allMuted
        for (const view of audibleViews) view.setTabMuted(value)
        clear()
    }
    function bookmark() {
        if (!active || strip.privateMode) return
        const tabs = rows.map(row => ({title:row.title || "", url:row.target.url, privateBrowsing:!!row.target.privateBrowsing}))
        const result = deck.accountStore.bookmarkBrowserTabs(generation, tabs, groupName)
        if (result.ok) finish(true, "Bookmarks added · " + result.added + (result.skipped ? "   Skipped · " + result.skipped : ""))
        else message("Couldn’t save the bookmarks.")
    }
    function closePicked() {
        if (!active) return
        const picked = ids.slice()
        const queue = strip.closeQueue
        clear()
        if (!queue.closeSelected(picked)) message("Pinned or unavailable tabs stayed open.")
    }
    onClosed: clear()
    onOpened: { name.forceActiveFocus(); name.selectAll() }
    modal: true
    focus: true
    padding: 20
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.max(0, Math.min(504, parent ? parent.width - 28 : 504))
    height: Math.max(0, Math.min(body.implicitHeight + 40, parent ? parent.height - 28 : 460))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, .48) }
    component Action: AccountUi.AccountButton {
        implicitHeight: 36
        implicitWidth: Math.max(66, contentItem.implicitWidth + 22)
        variant: "secondary"
        enabled: panel.active
    }
    component Caption: Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: theme.inkDim
        font.family: theme.ui; font.pixelSize: 13
        textFormat: Text.PlainText
    }
    contentItem: ColumnLayout {
        id: body
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            Caption {
                text: panel.rows.length === 1 ? "1 tab selected" : panel.rows.length + " tabs selected"
                font.family: theme.display
                font.pixelSize: 26
                color: theme.ink
            }
            Action {
                objectName: "feriaGroupTabsBySite"
                text: "Group all by site"
                visible: panel.activeRow?.target.providerId === "browser"
                Accessible.description: "Group all unpinned, ungrouped tabs in this window and workspace by host"
                ToolTip.visible: hovered || visualFocus
                ToolTip.text: Accessible.description
                onClicked: {
                    if (!panel.active) return
                    const count = panel.deck.sessions.groupBrowserTabsBySite(panel.anchorId, panel.strip.windowId)
                    panel.finish(count >= 0, count > 0 ? (count === 1 ? "Created 1 group" : "Created " + count + " groups")
                        : "No matching ungrouped tabs in this window and workspace.")
                }
            }
        }
        Caption { text: "Ctrl-click to add or remove a tab. Shift-click to select a range." }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Action {
                objectName: "feriaSelectAllTabs"
                text: "Select all"
                onClicked: panel.expand("all")
            }
            Action {
                objectName: "feriaSelectSiteTabs"
                text: "Same site"
                visible: !!panel.site
                Accessible.name: "Select tabs from " + panel.site
                onClicked: panel.expand("site")
            }
            Action {
                objectName: "feriaSelectTabGroup"
                text: "Same group"
                visible: !!panel.group
                Accessible.name: "Select group " + panel.group
                onClicked: panel.expand("group")
            }
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: theme.edge }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: name
                objectName: "feriaSelectionName"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 38
                maximumLength: 64
                placeholderText: "Group or bookmark folder name"
                placeholderTextColor: theme.inkDimmer
                Accessible.name: placeholderText
                leftPadding: 10; rightPadding: 10
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 13
                selectByMouse: true
                background: Rectangle { radius: 8; color: theme.glassTint; border.color: name.activeFocus ? theme.gold : theme.edge }
                onAccepted: panel.groupSelected(false)
            }
            Action {
                objectName: "feriaGroupSelection"
                text: "Apply group"
                variant: "primary"
                enabled: panel.active && !!panel.groupName
                onClicked: panel.groupSelected(false)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: 8
                delegate: AccountUi.AccountButton {
                    id: shade
                    required property int index
                    objectName: "feriaChooseColor_" + index
                    variant: "tab"
                    implicitWidth: 36; implicitHeight: 34
                    selected: index + 1 === panel.groupColor
                    enabled: panel.active && !panel.existing
                    Accessible.name: Colors.names[index + 1]
                    Accessible.selected: selected
                    onClicked: panel.chosenColor = index + 1
                    contentItem: Item {
                        Rectangle {
                            width: 18; height: width; radius: width / 2
                            anchors.centerIn: parent
                            color: Colors.accent(shade.index + 1)
                            Rectangle {
                                anchors.centerIn: parent
                                width: 8; height: width; radius: width / 2
                                color: theme.biblioWashTop
                                visible: shade.selected
                            }
                        }
                    }
                }
            }
            Item { Layout.fillWidth: true }
            Action {
                objectName: "feriaUngroupSelection"
                text: "Ungroup"
                variant: "link"
                enabled: panel.active && panel.rows.some(row => !!row.target.tabGroup)
                onClicked: panel.groupSelected(true)
            }
        }
        Caption { visible: !!panel.existing; text: "Joining an existing group uses its color. Select the entire group to change it." }
        RowLayout {
            spacing: 8
            Action {
                objectName: "feriaPinSelection"
                text: panel.allPinned ? "Unpin tabs" : "Pin tabs"
                onClicked: panel.finish(panel.deck.sessions.pinBrowserTabs(panel.ids, !panel.allPinned, panel.strip.windowId))
            }
            Action {
                objectName: "feriaMuteSelection"
                text: (panel.allMuted ? "Unmute" : "Mute")
                    + (panel.audibleViews.length < panel.rows.length ? " loaded tabs" : " tabs")
                enabled: panel.active && panel.audibleViews.length > 0
                onClicked: panel.mute()
            }
            Action {
                objectName: "feriaBookmarkSelection"
                visible: !panel.strip.privateMode
                text: "Bookmark"
                onClicked: panel.bookmark()
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Action {
                objectName: "feriaCloseSelection"
                variant: "link"
                text: panel.closable === panel.rows.length ? "Close selected tabs" : "Close unpinned (" + panel.closable + ")"
                enabled: panel.active && panel.closable > 0
                onClicked: panel.closePicked()
            }
            Action {
                objectName: "feriaWorkspaceSelection"
                visible: panel.strip.workspaceAvailable && panel.rows.every(row => row.target.providerId === "browser")
                text: "Move to…"
                Accessible.name: "Move selection to workspace"
                onClicked: panel.strip.showWorkspaces(panel.ids.slice())
            }
            Item { Layout.fillWidth: true }
            Action { objectName: "feriaCancelSelection"; text: "Cancel"; enabled: true; onClicked: panel.close() }
        }
    }
}
