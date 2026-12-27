pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQml.Models

FeriaMenu {
    id: tabMenu
    objectName: "feriaTabContext"
    required property var strip
    readonly property var deck: strip.deck
    property string targetId: ""
    property var moveSource: null
    property var windows: []
    property string origin: ""
    property int generation: -1
    readonly property var row: strip.records.find(item => item.id === targetId) || null
    readonly property var tab: row ? row.target : ({})
    readonly property var page: row && deck.entries[targetId] ? deck.entries[targetId].browser : null
    readonly property bool web: /^https?:\/\//i.test(tab.url || "")
    readonly property bool deferred: !!(row && deck.entries[targetId]?.deferred)
    readonly property bool available: !!(row && (deferred || (page && !page.closingSession))
        && deck.ready && (strip.windowHost ? !strip.windowHost.closingTabs : !deck.embeddedConsent))
    onAvailableChanged: if (!available && visible) close()
    onClosed: Qt.callLater(function() {
        if (!tabMenu.visible) {
            tabMenu.targetId = ""
            tabMenu.windows = []
            tabMenu.moveSource = null
        }
    })

    function showAt(id, button, x, y) {
        targetId = id
        if (!available) return
        origin = String(page?.siteOrigin || "")
        generation = deck.accountStore.browserGeneration
        moveSource = deck.sessions.browserIdentity(id)
        windows = deck.otherWindows(id)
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
        const fresh = strip.windowHost ? strip.windowHost.newTab("", true) : deck.openWebTab(!!tab.privateBrowsing, true)
        if (!fresh) return
        if (next) deck.sessions.moveBrowserTo(fresh, next.id)
        if (group) deck.sessions.organizeBrowser(fresh, false, group)
    }

    component ActionItem: FeriaMenuAction {
        colors: tabMenu.menuColors
        enabled: tabMenu.available
    }
    component Batch: ActionItem {
        required property string operation
        required property string caption
        readonly property int affected: tabMenu.available
            ? tabMenu.strip.closeQueue.choices(tabMenu.strip.records, tabMenu.targetId, operation).length : 0
        enabled: affected > 0 && !tabMenu.strip.closeQueue.busy
        text: caption + (affected ? " (" + affected + ")" : "")
        onTriggered: tabMenu.strip.closeQueue.start(tabMenu.targetId, operation)
    }
    component Line: MenuSeparator {
        padding: 4
        contentItem: Rectangle { implicitHeight: 1; color: tabMenu.menuColors.edge }
    }
    ActionItem {
        objectName: "feriaTabNewRight"; text: "New tab to the right"
        onTriggered: tabMenu.newToRight()
    }
    ActionItem {
        objectName: "feriaTabSelectionMenu"; text: "Select and organize tabs…"
        enabled: tabMenu.available && !tabMenu.strip.closeQueue.busy && !tabMenu.deck.entries[tabMenu.targetId]?.fullSizeHost
        onTriggered: tabMenu.strip.selectTabs(tabMenu.targetId)
    }
    ActionItem {
        objectName: "feriaTabGroupMenu"; text: tabMenu.tab.tabGroup ? "Change tab group…" : "Add to group…"
        onTriggered: tabMenu.strip.editRequested(tabMenu.targetId)
    }
    ActionItem {
        objectName: "feriaWorkspaceTab"; text: "Move to workspace…"
        visible: tabMenu.strip.workspaceAvailable && tabMenu.tab.providerId === "browser"
        enabled: tabMenu.available && visible
        onTriggered: tabMenu.strip.showWorkspaces([tabMenu.targetId])
    }
    ActionItem {
        objectName: "feriaTabDetach"; text: "Move to new window"
        visible: !tabMenu.strip.windowHost || tabMenu.strip.records.length > 1
        enabled: visible && tabMenu.available && !!tabMenu.page
        onTriggered: {
            if (!tabMenu.deck.hostLeaseCurrent(tabMenu.moveSource) || !tabMenu.deck.detachTab(tabMenu.targetId))
                tabMenu.strip.message("This tab can't move to a new window right now.")
        }
    }
    ActionItem {
        objectName: "feriaTabReturn"; text: "Move back to Feria"
        visible: !!tabMenu.strip.windowHost
        enabled: visible && tabMenu.available && !!tabMenu.page
        onTriggered: {
            if (!tabMenu.deck.returnTab(tabMenu.moveSource)) tabMenu.strip.message("This tab can't move right now.")
        }
    }
    Instantiator {
        model: tabMenu.windows
        delegate: ActionItem {
            required property var modelData
            required property int index
            objectName: "feriaTabMoveWindow_" + index
            text: "Move to window  ·  " + modelData.title
            onTriggered: {
                if (!tabMenu.deck.moveToWindow(tabMenu.moveSource, modelData))
                    tabMenu.strip.message("That window changed. Open the tab menu again.")
            }
        }
        onObjectAdded: function(index, item) {
            for (let i = 0; i < tabMenu.count; ++i) {
                if (tabMenu.itemAt(i) === floatTab) { tabMenu.insertItem(i, item); return }
            }
            tabMenu.addItem(item)
        }
        onObjectRemoved: (index, item) => tabMenu.removeItem(item)
    }
    ActionItem {
        id: floatTab
        objectName: "feriaTabFloat"; text: "Float tab on top"
        enabled: tabMenu.available && !!tabMenu.page && tabMenu.web
        onTriggered: {
            if (!tabMenu.deck.hostLeaseCurrent(tabMenu.moveSource) || !tabMenu.deck.detachTab(tabMenu.targetId, true))
                tabMenu.strip.message("This tab can't float right now.")
        }
    }
    Line {}
    ActionItem {
        text: "Reload"; enabled: tabMenu.available && tabMenu.web && !tabMenu.deferred
        onTriggered: tabMenu.deck.reload(tabMenu.targetId, false)
    }
    ActionItem {
        objectName: "feriaTabDuplicateMenu"; text: "Duplicate"
        enabled: tabMenu.available && tabMenu.web
        onTriggered: tabMenu.deck.duplicateTab(tabMenu.targetId)
    }
    ActionItem {
        objectName: "feriaTabPinMenu"; text: tabMenu.tab.pinned ? "Unpin tab" : "Pin tab"
        onTriggered: tabMenu.deck.sessions.organizeBrowser(tabMenu.targetId, !tabMenu.tab.pinned, tabMenu.tab.tabGroup || "")
    }
    ActionItem {
        text: tabMenu.page && tabMenu.page.audioMuted ? "Unmute tab" : "Mute tab"
        enabled: tabMenu.available && !!tabMenu.page
        onTriggered: tabMenu.deck.toggleTabMute(tabMenu.targetId)
    }
    ActionItem {
        objectName: "feriaTabMuteOthers"
        text: tabMenu.page?.soundOwner ? "Undo mute other tabs" : "Mute other tabs"
        enabled: tabMenu.available && !!tabMenu.page
        onTriggered: tabMenu.deck.muteOtherTabs(tabMenu.targetId, tabMenu.page.soundOwner)
    }
    ActionItem {
        objectName: "feriaTabSiteMute"
        text: tabMenu.page?.siteSilent ? "Unmute site" : "Mute site"
        enabled: tabMenu.available && !!tabMenu.origin && tabMenu.page?.siteOrigin === tabMenu.origin
            && tabMenu.page.documentReady && !tabMenu.page.loading
        onTriggered: tabMenu.deck.toggleSiteMute(tabMenu.targetId, tabMenu.origin, tabMenu.generation)
    }
    ActionItem {
        objectName: "feriaTabSplitMenu"; text: "Split with current tab"
        visible: !tabMenu.strip.windowHost
        enabled: visible && tabMenu.available && !tabMenu.deferred && tabMenu.deck.sessions.activeId !== tabMenu.targetId
            && !!tabMenu.deck.splitView.partner(tabMenu.targetId) && tabMenu.deck.splitView.roomy
        onTriggered: tabMenu.deck.splitView.start(tabMenu.targetId)
    }
    Line {}
    ActionItem {
        objectName: "feriaTabCloseMenu"; text: "Close tab"
        onTriggered: tabMenu.deck.closePage(tabMenu.targetId)
    }
    Batch { objectName: "feriaCloseDuplicates"; caption: "Close duplicate tabs"; operation: "duplicates" }
    Batch { objectName: "feriaCloseOthers"; caption: "Close other tabs"; operation: "others" }
    Batch {
        objectName: "feriaCloseRight"
        caption: tabMenu.strip.vertical ? "Close tabs below" : "Close tabs to the right"
        operation: "right"
    }
    ActionItem {
        objectName: "feriaCloseGroup"
        visible: !!tabMenu.tab.tabGroup && tabMenu.tab.providerId === "browser" && !tabMenu.tab.privateBrowsing
        height: visible ? implicitHeight : 0
        text: "Close group (keep pinned)"
        enabled: visible && tabMenu.available && !tabMenu.strip.closeQueue.busy && tabMenu.strip.records.some(item =>
            item.target.providerId === "browser" && !item.target.pinned && item.target.tabGroup === tabMenu.tab.tabGroup)
        onTriggered: tabMenu.strip.closeQueue.closeGroup(tabMenu.tab.tabGroup)
    }
}
