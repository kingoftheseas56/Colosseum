pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel
import "FeriaTabColors.js" as Colors

// A projection of the shell's sessions. No second tab registry or page owners.
GridLayout {
    id: strip
    required property var deck
    property bool vertical: false
    property bool allowHover: true
    columns: vertical ? 1 : (switcher.visible ? 3 : 2)
    readonly property string workspace: deck?.activeWorkspace || ""
    readonly property bool workspaceAvailable: !!(deck?.ready && deck.activeEntry
        && deck.activeEntry.descriptor.providerId === "browser" && !privateMode && !deck.embeddedConsent
        && !deck.closeQueue?.busy)
    readonly property bool privateMode: !!(deck && deck.activeEntry && deck.activeEntry.descriptor.privateBrowsing)
    readonly property var partition: {
        if (!deck || !deck.sessions) return {tabs:[], switchTo:""}
        deck.sessions.revision
        return TabModel.partition(deck.sessions.browsers().filter(row =>
            !row.browserIdentity || !String(row.browserIdentity.hostId).startsWith("desktop:")), privateMode, workspace)
    }
    readonly property var records: partition.tabs
    readonly property int windowCount: deck && deck.desktopTabCount ? deck.desktopTabCount : 0
    readonly property var groups: TabModel.groups(records, deck ? deck.sessions.activeId : "")
    property var folded: []
    property string dragging: ""
    property string destination: ""
    readonly property var displayed: records.filter(row => {
        if (!row.target.tabGroup || !folded.includes(row.target.tabGroup)) return true
        const group = groups["$" + row.target.tabGroup]
        return !group || group.representative === row.id
    })
    onPrivateModeChanged: { folded = []; if (picked) picked.clear() }
    onWorkspaceChanged: {
        folded = []
        if (picked) picked.clear()
        if (card) card.dismiss()
    }
    onVisibleChanged: if (!visible && picked) picked.clear()
    readonly property string activeId: deck && deck.sessions ? deck.sessions.activeId : ""
    onActiveIdChanged: if (picked?.ids.length) picked.clear()
    readonly property alias picking: picked.active
    readonly property bool editing: picked.visible || spaces.visible
    function showWorkspaces(ids) {
        if (!workspaceAvailable) return
        const targets = ids || (picked.active ? picked.ids.slice() : [])
        if (picked.active) picked.clear()
        spaces.showFor(targets)
    }
    function closePicked() { picked.closePicked() }
    function clearSelection() { picked.clear() }
    function selectTabs(id) { picked.openFor(id) }
    function showContext(id, button, x, y) {
        if (picked.active && picked.ids.includes(id)) picked.openFor(id)
        else {
            picked.clear()
            actions.showAt(id, button, x, y)
        }
    }
    onGroupsChanged: {
        const next = folded.filter(name => !!groups["$" + name] && groups["$" + name].count > 1)
        if (next.length !== folded.length) folded = next
    }
    function toggleGroup(name) {
        folded = folded.includes(name) ? folded.filter(value => value !== name) : folded.concat([name])
    }
    function targetAt(cell, point) {
        const p = cell.mapToItem(tabs.contentItem, point.x, point.y)
        const target = displayed[vertical ? tabs.indexAt(tabs.width / 2, p.y) : tabs.indexAt(p.x, tabs.height / 2)]
        destination = target && (!!target.target.pinned === !!cell.tab.pinned)
            && (vertical ? Math.abs(p.x - tabs.width / 2) < tabs.width
                         : Math.abs(p.y - tabs.height / 2) < tabs.height) ? target.id : ""
    }
    function finishDrag() {
        const id = dragging, target = destination
        dragging = ""
        destination = ""
        if (id && target && id !== target && deck) deck.sessions.moveBrowserTo(id, target)
    }
    function compact(tab) {
        return !!(tab?.pinned && tab.providerId === "browser" && !tab.tabGroup && !vertical
            && !privateMode && deck?.accountStore?.browserPreferences?.compactPins !== false)
    }
    readonly property int pinCount: displayed.filter(row => compact(row.target)).length
    readonly property real ordinaryWidth: Math.min(252,
        Math.max(172, (tabs.width + 4 - pinCount * 52) / Math.max(1, displayed.length - pinCount) - 4))
    readonly property int selectedIndex: displayed.findIndex(row => row.id === deck.sessions.activeId)
    signal editRequested(string sessionId)
    signal message(string text)
    signal newRequested()
    rowSpacing: 6
    columnSpacing: 6
    Colosseum.Theme { id: theme }
    FeriaTabPreviews {
        id: thumbnails
        deck: strip.deck
        presented: strip.visible && !strip.privateMode
    }
    FeriaTabCard {
        id: card
        parent: strip.Window.window?.contentItem || null
        strip: strip
        previews: thumbnails
    }
    FeriaTabContextMenu { id: actions; strip: strip }
    FeriaWorkspaces {
        id: spaces
        parent: Overlay.overlay
        strip: strip
        onMessage: text => strip.message(text)
    }
    FeriaTabSelection {
        id: picked
        parent: Overlay.overlay
        strip: strip
        onMessage: text => strip.message(text)
    }
    AccountUi.AccountButton {
        id: switcher
        objectName: "feriaWorkspaceSwitch"
        visible: strip.workspaceAvailable && !picked.active
            && (strip.vertical || strip.width >= 660 || !!strip.workspace)
        text: strip.workspace || "Workspaces"
        contentItem: Text {
            text: switcher.text
            textFormat: Text.PlainText
            font.family: switcher.labelFamily
            font.pixelSize: switcher.labelSize
            font.weight: Font.DemiBold
            color: switcher.selected ? theme.gold : theme.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        Accessible.name: "Workspaces, current " + (strip.workspace || "Main") + " (Ctrl+Alt+W)"
        variant: "tab"
        selected: !!strip.workspace
        implicitWidth: Math.min(156, Math.max(80, contentItem.implicitWidth + 24))
        implicitHeight: 32
        Layout.fillWidth: strip.vertical
        Layout.maximumWidth: strip.vertical ? 500 : strip.width < 560 ? 78 : 156
        ToolTip.visible: hovered
        ToolTip.delay: 750
        ToolTip.text: "Switch workspaces or move tabs (Ctrl+Alt+W)"
        onClicked: strip.showWorkspaces()
    }
    ListView {
        id: tabs
        objectName: "feriaTabStrip"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        Layout.minimumHeight: 0
        orientation: strip.vertical ? ListView.Vertical : ListView.Horizontal
        readonly property bool sideTabs: strip.vertical
        readonly property int selectionCount: picked.active ? picked.ids.length : 0
        ScrollBar.vertical: Colosseum.HouseScrollBar { id: scrolling; objectName: "feriaVerticalTabScroll"; flick: tabs }
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: 4
        model: strip.displayed.length
        interactive: !strip.dragging
        currentIndex: strip.selectedIndex
        highlightMoveDuration: 100
        function bringIntoView() {
            if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        }
        onWidthChanged: bringIntoView()
        onHeightChanged: bringIntoView()
        onOrientationChanged: {
            contentX = 0; contentY = 0
            Qt.callLater(bringIntoView)
        }
        WheelHandler {
            enabled: !strip.vertical
            onWheel: event => {
                const delta = event.pixelDelta.x || event.pixelDelta.y || event.angleDelta.x || event.angleDelta.y
                tabs.contentX = Math.max(0, Math.min(tabs.contentWidth - tabs.width, tabs.contentX - delta))
                event.accepted = true
            }
        }
        delegate: Item {
            id: cell
            required property int index
            readonly property var row: strip.displayed[index] || null
            readonly property var tab: row ? row.target : ({})
            readonly property string sessionId: row ? row.id : ""
            readonly property var view: row && strip.deck && strip.deck.entries[sessionId]
                                        ? strip.deck.entries[sessionId].browser : null
            readonly property bool current: index === strip.selectedIndex
            readonly property bool marked: picked.active && picked.ids.includes(sessionId)
            readonly property int groupColor: tab.tabGroupColor || 0
            objectName: current ? "feriaCurrentTab" : ""
            readonly property var group: tab.tabGroup ? strip.groups["$" + tab.tabGroup] : null
            readonly property bool collapsed: !!group && strip.folded.includes(tab.tabGroup)
            readonly property bool sound: view && (view.recentlyAudible || view.audioMuted)
            readonly property bool compactPin: strip.compact(tab)
            width: strip.vertical ? Math.max(0, tabs.width - (scrolling.policy === ScrollBar.AlwaysOn ? 16 : 0))
                    : compactPin ? (sound ? 80 : 48) : strip.ordinaryWidth
            height: strip.vertical ? 42 : tabs.height
            opacity: strip.dragging && strip.dragging === sessionId ? 0.55 : 1
            AccountUi.AccountButton {
                id: select
                anchors.fill: parent
                objectName: "feriaStripTab_" + cell.sessionId
                variant: "tab"
                selected: cell.marked || cell.current
                text: (cell.tab.privateBrowsing ? "Private · " : "") + (cell.tab.pinned ? "Pinned · " : "")
                    + (cell.tab.tabGroup ? cell.tab.tabGroup + " · " : "")
                    + ((cell.row && cell.row.title) || cell.tab.url || "New tab")
                Accessible.name: text + (cell.view ? (cell.view.discarded ? " · Unloaded" : "") : " · Loads when selected")
                Accessible.role: Accessible.PageTab
                Accessible.selected: picked.active ? cell.marked : cell.current
                Accessible.description: "Ctrl-click to select individual tabs or Shift-click for a range. Use the menu for selection actions."
                readonly property bool hint: hovered && !down && !closeButton.hovered && !muteButton.hovered
                    && !strip.dragging && !tabs.moving && !picked.visible && !actions.visible && strip.allowHover
                onHintChanged: if (hint) card.enter(cell); else card.dismiss(cell)
                onClicked: { picked.clear(); strip.deck.activate(cell.sessionId) }
                Keys.onMenuPressed: strip.showContext(cell.sessionId, select, 0, select.height)
                Keys.onPressed: function(event) {
                    if ((event.key === Qt.Key_Space || event.key === Qt.Key_Return)
                            && (event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                        picked.pick(cell.sessionId, event.modifiers)
                        event.accepted = true
                    }
                }
                contentItem: Text {
                    objectName: "feriaStripCaption_" + cell.sessionId
                    text: {
                        if (!cell.compactPin) return (cell.view?.discarded ? "↻  " : "") + select.text
                        if (favicon.visible) return ""
                        const title = String(cell.row?.title || cell.tab.url || "")
                            .replace(/^https?:\/\/(www\.)?/i, "").trim()
                        return Array.from(title)[0]?.toUpperCase() || "·"
                    }
                    textFormat: Text.PlainText
                    horizontalAlignment: cell.compactPin ? Text.AlignHCenter : Text.AlignLeft
                    leftPadding: cell.compactPin ? 0 : favicon.x + (favicon.visible ? 22 : 0)
                    rightPadding: (cell.sound ? 32 : 0) + (cell.compactPin ? 0 : closeButton.visible ? 34 : 8)
                    verticalAlignment: Text.AlignVCenter
                    font.family: theme.ui
                    font.pixelSize: cell.compactPin ? 15 : strip.vertical ? 13 : 12
                    font.weight: cell.current ? Font.DemiBold : Font.Medium
                    color: cell.current || cell.marked ? theme.gold
                        : (!cell.view || cell.view.discarded) ? theme.inkDim : theme.ink
                    elide: Text.ElideRight
                }
                Image {
                    id: favicon
                    objectName: "feriaTabIcon_" + cell.sessionId
                    x: cell.compactPin ? 16 : groupButton.visible ? groupButton.width + 4 : 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16
                    sourceSize: Qt.size(16, 16)
                    cache: false
                    visible: status === Image.Ready
                    // Only the live view's engine-managed icon is eligible.
                    // Do not fetch URLs from tab records or another profile.
                    source: cell.view && !cell.view.discarded && !strip.privateMode
                            && String(cell.view.icon).startsWith("image://favicon/")
                        ? cell.view.icon : ""
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 3
                    x: 18
                    width: 12
                    height: 2
                    radius: 1
                    visible: cell.compactPin
                    color: theme.gold
                }
                Rectangle {
                    objectName: "feriaTabColor_" + cell.sessionId
                    visible: !!cell.tab.tabGroup && !!cell.tab.tabGroupColor
                    anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: 4 }
                    height: 2; radius: 1
                    color: Colors.accent(cell.tab.tabGroupColor)
                }
                Rectangle {
                    anchors.fill: parent
                    visible: cell.marked
                    color: "transparent"
                    radius: 7
                    border.width: 2
                    border.color: theme.gold
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton
                    onPressed: mouse => {
                        mouse.accepted = !!(mouse.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))
                    }
                    onClicked: mouse => picked.pick(cell.sessionId, mouse.modifiers)
                }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton | Qt.RightButton
                    onTapped: (point, button) => {
                        if (button === Qt.MiddleButton) strip.deck.closePage(cell.sessionId)
                        else strip.showContext(cell.sessionId, select, point.position.x, point.position.y)
                    }
                }
            }
            DragHandler {
                id: drag
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                acceptedButtons: Qt.LeftButton
                acceptedModifiers: Qt.NoModifier
                xAxis.enabled: !strip.vertical
                yAxis.enabled: strip.vertical
                onActiveChanged: {
                    if (active) {
                        picked.clear()
                        strip.dragging = cell.sessionId
                        strip.targetAt(cell, centroid.position)
                    } else strip.finishDrag()
                }
                onCentroidChanged: if (active) strip.targetAt(cell, centroid.position)
                onCanceled: { strip.dragging = ""; strip.destination = "" }
            }
            AccountUi.AccountButton {
                id: groupButton
                objectName: "feriaCollapseGroup_" + cell.sessionId
                visible: !!cell.group && cell.group.count > 1 && (cell.collapsed || cell.group.first === cell.sessionId)
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: Math.max(34, contentItem.implicitWidth + 12)
                implicitHeight: 30
                variant: "tab"
                text: (cell.collapsed ? "+" : "−") + (cell.group ? cell.group.count : 0)
                selected: cell.collapsed
                Accessible.name: (cell.collapsed ? "Expand " : "Collapse ") + (cell.tab.tabGroup || "") + " group"
                onClicked: { picked.clear(); strip.toggleGroup(cell.tab.tabGroup) }
            }
            Rectangle {
                visible: !!strip.dragging && strip.destination === cell.sessionId && strip.dragging !== cell.sessionId
                anchors.fill: parent
                radius: 6
                color: "transparent"
                border.color: theme.gold
                border.width: 2
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                FeriaPageToolButton {
                    id: muteButton
                    visible: cell.sound
                    iconSource: cell.view && cell.view.audioMuted
                        ? "../../assets/icons/lucide/volume-x.svg" : "../../assets/icons/lucide/volume-2.svg"
                    helpText: cell.view && cell.view.audioMuted ? "Unmute tab" : "Mute tab"
                    onClicked: strip.deck.toggleTabMute(cell.sessionId)
                }
                FeriaPageToolButton {
                    id: closeButton
                    objectName: "feriaStripClose_" + cell.sessionId
                    visible: !cell.tab.pinned
                    iconSource: "../../assets/icons/lucide/x.svg"
                    helpText: "Close tab"
                    onClicked: strip.deck.closePage(cell.sessionId)
                }
            }
        }
    }
    RowLayout {
        Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
        spacing: 6
        AccountUi.AccountButton {
            objectName: "feriaSelectionActions"
            visible: picked.active
            variant: "tab"
            selected: true
            text: picked.ids.length + " selected"
            Accessible.name: "Manage " + text + " tabs"
            implicitWidth: contentItem.implicitWidth + 20
            implicitHeight: 32
            onClicked: picked.openFor(picked.anchorId)
        }
        FeriaPageToolButton {
            objectName: "feriaClearSelection"
            visible: picked.active
            iconSource: "../../assets/icons/lucide/x.svg"
            helpText: "Clear tab selection (Esc)"
            onClicked: picked.clear()
        }
        AccountUi.AccountButton {
            objectName: "feriaStripBrowsingMode"
            visible: !picked.active && !!strip.partition.switchTo
            text: strip.privateMode ? "Regular" : "Private"
            Accessible.name: "Switch to " + text + " tabs"
            variant: "tab"
            implicitWidth: contentItem.implicitWidth + 20
            implicitHeight: 32
            onClicked: strip.deck.activate(strip.partition.switchTo)
        }
        AccountUi.AccountButton {
            objectName: "feriaStripSplit"
            readonly property var split: strip.deck ? strip.deck.splitView || null : null
            visible: !picked.active && !!split && (split.selected || split.possible) && (strip.vertical || strip.width >= 640)
            selected: !!split && split.selected
            text: selected ? "Unsplit" : "Split"
            variant: "tab"
            implicitWidth: contentItem.implicitWidth + 22
            implicitHeight: 32
            Accessible.name: text + " view (Alt+Shift+N)"
            onClicked: split.toggle()
        }
        FeriaPageToolButton {
            objectName: "feriaStripNew"
            iconSource: "../../assets/icons/lucide/minus.svg"
            crossBar: true
            helpText: "New tab (Ctrl+T)"
            onClicked: strip.newRequested()
        }
    }
}
