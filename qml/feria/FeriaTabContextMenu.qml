pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import ".." as Colosseum

Menu {
    id: menu
    objectName: "feriaTabContext"
    required property var strip
    readonly property var deck: strip.deck
    property string targetId: ""
    property string origin: ""
    property int generation: -1
    readonly property var row: strip.records.find(item => item.id === targetId) || null
    readonly property var tab: row ? row.target : ({})
    readonly property var page: row && deck.entries[targetId] ? deck.entries[targetId].browser : null
    readonly property bool web: /^https?:\/\//i.test(tab.url || "")
    readonly property bool deferred: !!(row && deck.entries[targetId]?.deferred)
    readonly property bool available: !!(row && (deferred || (page && !page.closingSession))
        && deck.ready && !deck.embeddedConsent)
    onAvailableChanged: if (!available && visible) close()
    onClosed: Qt.callLater(function() { if (!menu.visible) menu.targetId = "" })

    function showAt(id, button, x, y) {
        targetId = id
        if (!available) return
        origin = String(page?.siteOrigin || "")
        generation = deck.accountStore.browserGeneration
        const point = button.mapToItem(strip, x, y)
        popup(strip, point.x, point.y)
    }
    function newToRight() {
        const id = targetId
        const rows = strip.records
        const index = rows.findIndex(item => item.id === id)
        if (index < 0) return
        const next = rows.slice(index + 1).find(item => !item.target.pinned)
        const group = row.target.tabGroup || ""
        const fresh = deck.openWebTab(!!tab.privateBrowsing, true)
        if (!fresh) return
        if (next) deck.sessions.moveBrowserTo(fresh, next.id)
        if (group) deck.sessions.organizeBrowser(fresh, false, group)
    }

    Colosseum.Theme { id: theme }
    padding: 6
    margins: 8
    width: 250
    background: Rectangle { radius: 10; color: theme.biblioWashTop; border.color: theme.edge }
    component ActionItem: MenuItem {
        id: action
        implicitHeight: 32
        enabled: menu.available
        leftPadding: 12
        rightPadding: 12
        contentItem: Text {
            text: action.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: action.enabled ? theme.ink : theme.inkDimmer
            font.family: theme.ui; font.pixelSize: 13
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle { radius: 6; color: action.highlighted ? theme.glassHi : "transparent" }
    }
    component Batch: ActionItem {
        required property string operation
        required property string caption
        readonly property int affected: menu.available
            ? menu.deck.closeQueue.choices(menu.strip.records, menu.targetId, operation).length : 0
        enabled: affected > 0 && !menu.deck.closeQueue.busy
        text: caption + (affected ? " (" + affected + ")" : "")
        onTriggered: menu.deck.closeQueue.start(menu.targetId, operation)
    }
    component Line: MenuSeparator {
        padding: 4
        contentItem: Rectangle { implicitHeight: 1; color: theme.edge }
    }
    ActionItem {
        objectName: "feriaTabNewRight"; text: "New tab to the right"
        onTriggered: menu.newToRight()
    }
    ActionItem {
        objectName: "feriaTabSelectionMenu"; text: "Select and organize tabs…"
        enabled: menu.available && !menu.deck.closeQueue.busy && !menu.deck.entries[menu.targetId]?.fullSizeHost
        onTriggered: menu.strip.selectTabs(menu.targetId)
    }
    ActionItem {
        objectName: "feriaTabGroupMenu"; text: menu.tab.tabGroup ? "Change tab group…" : "Add to group…"
        onTriggered: menu.strip.editRequested(menu.targetId)
    }
    ActionItem {
        objectName: "feriaWorkspaceTab"; text: "Move to workspace…"
        visible: menu.strip.workspaceAvailable && menu.tab.providerId === "browser"
        enabled: menu.available && visible
        onTriggered: menu.strip.showWorkspaces([menu.targetId])
    }
    ActionItem {
        objectName: "feriaTabDetach"; text: "Move to new window"
        enabled: menu.available && !!menu.page && !menu.deck.entries[menu.targetId]?.hostWindow
        onTriggered: menu.deck.detachTab(menu.targetId)
    }
    ActionItem {
        objectName: "feriaTabFloat"; text: "Float tab on top"
        enabled: menu.available && !!menu.page && menu.web && !menu.deck.entries[menu.targetId]?.hostWindow
        onTriggered: menu.deck.detachTab(menu.targetId, true)
    }
    Line {}
    ActionItem {
        text: "Reload"; enabled: menu.available && menu.web && !menu.deferred
        onTriggered: menu.deck.reload(menu.targetId, false)
    }
    ActionItem {
        objectName: "feriaTabDuplicateMenu"; text: "Duplicate"
        enabled: menu.available && menu.web
        onTriggered: menu.deck.duplicateTab(menu.targetId)
    }
    ActionItem {
        objectName: "feriaTabPinMenu"; text: menu.tab.pinned ? "Unpin tab" : "Pin tab"
        onTriggered: menu.deck.sessions.organizeBrowser(menu.targetId, !menu.tab.pinned, menu.tab.tabGroup || "")
    }
    ActionItem {
        text: menu.page && menu.page.audioMuted ? "Unmute tab" : "Mute tab"
        enabled: menu.available && !!menu.page
        onTriggered: menu.deck.toggleTabMute(menu.targetId)
    }
    ActionItem {
        objectName: "feriaTabSiteMute"
        text: menu.page?.siteSilent ? "Unmute site" : "Mute site"
        enabled: menu.available && !!menu.origin && menu.page?.siteOrigin === menu.origin
            && menu.page.documentReady && !menu.page.loading
        onTriggered: menu.deck.toggleSiteMute(menu.targetId, menu.origin, menu.generation)
    }
    ActionItem {
        objectName: "feriaTabSplitMenu"; text: "Split with current tab"
        enabled: menu.available && !menu.deferred && menu.deck.sessions.activeId !== menu.targetId
            && !!menu.deck.splitView.partner(menu.targetId) && menu.deck.splitView.roomy
        onTriggered: menu.deck.splitView.start(menu.targetId)
    }
    Line {}
    ActionItem {
        objectName: "feriaTabCloseMenu"; text: "Close tab"
        onTriggered: menu.deck.closePage(menu.targetId)
    }
    Batch { objectName: "feriaCloseDuplicates"; caption: "Close duplicate tabs"; operation: "duplicates" }
    Batch { objectName: "feriaCloseOthers"; caption: "Close other tabs"; operation: "others" }
    Batch {
        objectName: "feriaCloseRight"
        caption: menu.strip.vertical ? "Close tabs below" : "Close tabs to the right"
        operation: "right"
    }
    ActionItem {
        objectName: "feriaCloseGroup"
        visible: !!menu.tab.tabGroup && menu.tab.providerId === "browser" && !menu.tab.privateBrowsing
        height: visible ? implicitHeight : 0
        text: "Close group (keep pinned)"
        enabled: menu.available && !menu.deck.closeQueue.busy && menu.strip.records.some(item =>
            item.target.providerId === "browser" && !item.target.pinned && item.target.tabGroup === menu.tab.tabGroup)
        onTriggered: menu.deck.closeQueue.closeGroup(menu.tab.tabGroup)
    }
}
