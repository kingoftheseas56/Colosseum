pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "FeriaTabColors.js" as Colors

// One passive card for the whole strip. Never request focus, intercept a
// click, or realize a deferred tab to get metadata.
Rectangle {
    id: card
    objectName: "feriaTabCard"
    required property var strip
    required property var previews
    property var cell: null
    property string sessionId: ""
    property bool shown: false
    property string memory: ""
    readonly property var page: cell ? cell.view : null
    readonly property var tab: cell ? cell.tab : null
    readonly property bool anchored: !!(parent && cell && cell.visible && cell.sessionId === sessionId
        && strip.visible && strip.allowHover && strip.deck && strip.deck.ready && !strip.dragging)
    readonly property string origin: {
        if (!visible) return ""
        if (page?.siteOrigin) return page.siteOrigin
        if (!tab?.url || tab.url === "about:blank") return "New tab"
        return strip.deck.accountStore.browserOrigin(tab.url)
    }
    readonly property string heading: {
        if (!visible) return ""
        const title = String(cell?.row?.title || page?.title || "").replace(/[\u202a-\u202e\u2066-\u2069]/g, "")
        return !title || /^https?:\/\//i.test(title) ? origin || "New tab" : title
    }
    readonly property string activity: {
        if (!visible || !tab) return ""
        const parts = []
        if (tab.privateBrowsing) parts.push("Private")
        if (tab.pinned) parts.push("Pinned")
        if (!page) parts.push("Loads when selected")
        else if (page.rendererLost) parts.push("Page stopped")
        else if (page.discarded) parts.push("Unloaded")
        else if (page.loading) parts.push("Loading")
        else if (page.lifecycleState === WebEngineView.LifecycleState.Frozen) parts.push("Frozen")
        else if (cell.current) parts.push("Current tab")
        if (page?.screenAccessOrigin) parts.push("Screen access allowed")
        if (page?.audioMuted) parts.push("Muted")
        else if (page?.recentlyAudible) parts.push("Playing audio")
        if (memory) parts.push(memory)
        return parts.join("  ·  ")
    }
    readonly property string imageSource: visible && !strip.privateMode ? previews.preview(page) : ""
    visible: shown && anchored
    width: parent ? Math.min(316, Math.max(1, parent.width - 24)) : 1
    height: body.implicitHeight + 24
    color: theme.biblioWashTop
    radius: 12
    border.color: theme.edge
    z: 50
    Accessible.role: Accessible.ToolTip
    Accessible.name: [heading, origin, activity].filter(value => value).join(". ")
    // A delegate can be repurposed while the mouse stays still. Cancel the
    // reveal without mutating the inputs to the anchored binding here.
    onAnchoredChanged: if (!anchored) {
        if (delay) delay.stop()
        shown = false
        memory = ""
    }
    onHeightChanged: if (visible) place()
    onWidthChanged: if (visible) place()
    function enter(item) {
        dismiss()
        sessionId = item.sessionId
        cell = item
        if (anchored) delay.restart()
    }
    function dismiss(item) {
        if (item && item !== cell) return
        if (delay) delay.stop()
        shown = false
        cell = null
        sessionId = memory = ""
    }
    function place() {
        if (!anchored) return
        const spot = cell.mapToItem(parent, 0, 0)
        const left = strip.vertical ? spot.x + cell.width + 12 : spot.x
        const top = strip.vertical ? spot.y : spot.y + cell.height + 8
        x = Math.max(8, Math.min(Math.round(left), parent.width - width - 8))
        y = Math.max(8, Math.min(Math.round(top), parent.height - height - 8))
    }
    Timer {
        id: delay
        interval: 500
        onTriggered: {
            if (!card.anchored) return
            const view = card.page
            const deck = card.strip.deck
            if (view && !view.discarded && view.renderProcessPid > 0 && deck.policy?.rendererSample
                    && deck.accountStore?.browserPreferences?.tabMemory !== false) {
                const stats = deck.policy.rendererSample(view)
                if (stats.workingSet > 0 && Number(stats.pid) === Number(view.renderProcessPid))
                    card.memory = "Renderer " + Math.round(stats.workingSet / 1048576) + " MiB"
            }
            card.shown = true
            card.place()
        }
    }

    Colosseum.Theme { id: theme }
    component Line: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        elide: Text.ElideRight
        color: theme.inkDim
    }
    ColumnLayout {
        id: body
        x: 14; y: 12
        width: Math.max(1, parent.width - 28)
        spacing: 5
        Line {
            visible: !!text
            text: card.visible ? card.tab?.tabGroup || "" : ""
            color: card.tab?.tabGroupColor ? Colors.accent(card.tab.tabGroupColor) : theme.gold
            font.weight: Font.DemiBold
        }
        Line {
            text: card.heading
            wrapMode: Text.Wrap
            maximumLineCount: 2
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: theme.ink
        }
        Line {
            objectName: "feriaCardOrigin"
            text: card.origin
            visible: !!text && text !== card.heading
        }
        Image {
            objectName: "feriaCardImage"
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(164, card.width * 0.52)
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectFit
            cache: false
            source: card.imageSource
        }
        Line {
            text: card.activity
            wrapMode: Text.Wrap
            maximumLineCount: 2
            visible: !!text
            font.pixelSize: 12
        }
    }
}
