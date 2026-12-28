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
    property var windowHost: null
    readonly property var ownerEntry: windowHost ? windowHost.entry : deck?.activeEntry || null
    readonly property var closeQueue: windowHost ? windowHost.closeQueue : deck?.closeQueue || null
    readonly property string windowId: windowHost?.presentationId || ""
    property bool vertical: false
    property real frameWidth: 0
    property real frameHeight: 0
    property real panelWidth: 0
    // Both hosts derive vertical from preferSide. Keep this sizing decision
    // independent of vertical so a resize cannot feed back through the host.
    property bool collapsedSide: false
    readonly property bool rail: vertical && collapsedSide
    readonly property real sideWidth: collapsedSide ? 100 : Math.max(218, Math.min(306, Math.round(frameWidth * 0.21)))
    readonly property bool preferSide: frameHeight >= 420 && frameWidth >= 800
        && frameWidth - panelWidth - sideWidth >= 480 && !!deck?.accountStore?.browserPreferences?.verticalTabs
    function toggleVertical() {
        const store = deck?.accountStore
        if (!store) return
        const requested = !store.browserPreferences.verticalTabs
        if (!store.setBrowserPreference("verticalTabs", requested)) message("Could not change the tab layout.")
        else if (requested && !vertical) message("Tabs move to the left when space allows.")
    }
    property bool allowHover: true
    columns: vertical ? 1 : (showWorkspaceSwitch ? 3 : 2)
    readonly property string workspace: windowHost ? ownerEntry?.workspace || "" : deck?.activeWorkspace || ""
    readonly property bool workspaceAvailable: !!(!windowHost && deck?.ready && deck.activeEntry
        && deck.activeEntry.descriptor.providerId === "browser" && !privateMode && !deck.embeddedConsent
        && !deck.closeQueue?.busy)
    readonly property bool showWorkspaceSwitch: workspaceAvailable && !picked.active
        && (vertical || width >= 660 || !!workspace)
    readonly property bool privateMode: !!ownerEntry?.descriptor.privateBrowsing
    readonly property var partition: {
        if (!deck || !deck.sessions) return {tabs:[], switchTo:""}
        deck.sessions.revision
        if (windowHost && !windowHost.tabbed) return {tabs:[], switchTo:""}
        return TabModel.partition(deck.sessions.browsers().filter(row => windowHost
            ? row.browserIdentity?.hostId === windowId
            : !String(row.browserIdentity?.hostId).startsWith("desktop:")), privateMode, workspace)
    }
    readonly property var records: partition.tabs
    readonly property int windowCount: deck && deck.desktopTabCount ? deck.desktopTabCount : 0
    readonly property var groups: TabModel.groups(records, activeId)
    property var folded: []
    property string dragging: ""
    property string destination: ""
    property bool pullingOut: false
    property point windowPoint: Qt.point(0, 0)
    property var dragSource: null
    property var landing: null
    property bool receiving: false
    Binding {
        target: strip.deck
        property: "embeddedTabStrip"
        value: strip
        when: !!strip.deck?.tabLanding && !strip.windowHost && strip.visible
    }
    Binding {
        target: strip.landing?.strip || null
        property: "receiving"
        value: true
        when: !!strip.landing?.strip
    }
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
    onVisibleChanged: if (!visible) {
        cancelDrag()
        if (picked) picked.clear()
    }
    readonly property string activeId: windowHost ? windowHost.sessionId : deck?.sessions?.activeId || ""
    signal cycleRequested(string id)
    readonly property bool recentFirst: !!deck?.accountStore?.browserPreferences?.recentTabCycle
    function cycle(step, usePreference) {
        if (editing || !activeId || records.length < 2) return
        const index = records.findIndex(row => row.id === activeId)
        if (index < 0) return
        if (usePreference && recentFirst && visible) {
            card.dismiss()
            recent.begin(step)
        } else {
            cycleRequested(records[(index + step + records.length) % records.length].id)
        }
    }
    function selectTab(id) {
        picked.clear()
        if (windowHost) windowHost.selectTab(id)
        else deck.activate(id)
    }
    onActiveIdChanged: {
        cancelDrag()
        if (picked?.ids.length) picked.clear()
    }
    readonly property alias picking: picked.active
    readonly property bool editing: picked.visible || spaces.visible || recent.visible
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
    function beginDrag(point) {
        const p = tabs.contentItem.mapFromItem(null, point.x, point.y)
        const source = displayed[tabs.indexAt(p.x, p.y)]
        if (!source || editing) return
        picked.clear()
        dragging = source.id
        dragSource = deck.sessions.browserIdentity(dragging)
    }
    function targetAt(point) {
        if (!dragging) return
        const source = displayed.find(row => row.id === dragging)
        if (!source || !deck) { cancelDrag(); return }
        // Flickable delivers handler coordinates in its content item. Use
        // scene coordinates so a nonzero list origin is only applied once.
        const cursor = tabs.mapFromItem(null, point.x, point.y)
        const axis = vertical ? cursor.y : cursor.x
        const length = vertical ? tabs.height : tabs.width
        const distance = vertical ? Math.max(-cursor.x, cursor.x - tabs.width)
                                  : Math.max(-cursor.y, cursor.y - tabs.height)
        const frame = strip.Window.window?.contentItem
        const local = frame ? tabs.mapToItem(frame, cursor.x, cursor.y) : null
        const outside = local && (local.x < 0 || local.x >= frame.width || local.y < 0 || local.y >= frame.height)
        if (outside || distance > 38) windowPoint = tabs.mapToGlobal(cursor.x, cursor.y)
        landing = outside && deck.tabLanding ? deck.tabLanding(dragging, windowPoint) : null
        pullingOut = !!landing || !!(deck.entries[dragging]?.browser && source.target.providerId === "browser" && deck.ready
            && (windowHost ? windowHost.canSwitch && records.length > 1 : !closeQueue.busy && !deck.embeddedConsent)
            && (distance > 38 || outside))
        edgeScroll.direction = 0
        if (pullingOut) {
            destination = ""
            return
        }
        if (distance <= 0 && axis >= 0 && axis <= length && length > 80)
            edgeScroll.direction = axis < 24 ? -1 : axis > length - 24 ? 1 : 0
        const p = tabs.mapToItem(tabs.contentItem, cursor.x, cursor.y)
        const target = displayed[vertical ? tabs.indexAt(tabs.width / 2, p.y) : tabs.indexAt(p.x, tabs.height / 2)]
        destination = target && (!!target.target.pinned === !!source.target.pinned)
            && distance < (vertical ? tabs.width : tabs.height) / 2 ? target.id : ""
    }
    function cancelDrag() {
        dragging = ""
        destination = ""
        dragSource = null
        landing = null
        pullingOut = false
        if (edgeScroll) edgeScroll.direction = 0
    }
    function finishDrag(releasePosition) {
        const id = dragging, target = destination, detach = pullingOut
        const source = dragSource, drop = landing
        cancelDrag()
        if (!id || !deck || !visible) return
        if (detach && !deck.hostLeaseCurrent(source)) return
        if (detach && releasePosition) {
            const released = tabs.mapFromItem(null, releasePosition.x, releasePosition.y)
            windowPoint = tabs.mapToGlobal(released.x, released.y)
        }
        if (drop) {
            if (!deck.finishTabDrop(source, drop, windowPoint))
                message("That window changed. Drag the tab again.")
        } else if (detach) {
            const bounds = Qt.rect(Math.round(windowPoint.x - 140), Math.round(windowPoint.y - 22), 900, 700)
            if (!deck.detachTab(id, false, bounds)) message("This tab can't move to a window right now.")
        } else if (target && id !== target) deck.sessions.moveBrowserTo(id, target)
    }
    function compact(tab) {
        return !!(tab?.pinned && tab.providerId === "browser" && !tab.tabGroup && !vertical
            && !privateMode && deck?.accountStore?.browserPreferences?.compactPins !== false)
    }
    readonly property int pinCount: displayed.filter(row => compact(row.target)).length
    readonly property real ordinaryWidth: Math.min(252,
        Math.max(172, (tabs.width + 4 - pinCount * 52) / Math.max(1, displayed.length - pinCount) - 4))
    readonly property int selectedIndex: displayed.findIndex(row => row.id === activeId)
    signal editRequested(string sessionId)
    signal message(string text)
    signal newRequested()
    rowSpacing: 6
    columnSpacing: 6
    Colosseum.Theme { id: theme }
    FeriaTabPreviews {
        id: thumbnails
        deck: strip.deck
        windowHost: strip.windowHost
        presented: strip.visible && !strip.privateMode
    }
    FeriaTabCard {
        id: card
        parent: strip.Window.window?.contentItem || null
        strip: strip
        previews: thumbnails
    }
    FeriaTabContextMenu { id: actions; strip: strip }
    FeriaTabCycler {
        id: recent
        parent: Overlay.overlay
        strip: strip
        onChosen: id => strip.cycleRequested(id)
    }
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
    RowLayout {
        visible: strip.vertical || strip.showWorkspaceSwitch
        Layout.fillWidth: strip.vertical
        Layout.maximumWidth: strip.vertical ? 500 : strip.width < 560 ? 78 : 156
        spacing: 4
        AccountUi.AccountButton {
            id: switcher
            objectName: "feriaWorkspaceSwitch"
            visible: strip.showWorkspaceSwitch
            text: strip.rail ? "" : strip.workspace || "Workspaces"
            icon.source: strip.rail ? "../../assets/icons/lucide/folder-open.svg" : ""
            contentItem: Text {
                text: switcher.text
                leftPadding: strip.rail ? 16 : 0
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
            implicitWidth: strip.rail ? 32 : Math.min(156, Math.max(80, contentItem.implicitWidth + 24))
            implicitHeight: 32
            Layout.fillWidth: strip.vertical && !strip.rail
            ToolTip.visible: hovered || (strip.rail && visualFocus)
            ToolTip.delay: 750
            ToolTip.text: strip.rail ? Accessible.name.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                                     : "Switch workspaces or move tabs (Ctrl+Alt+W)"
            onClicked: strip.showWorkspaces()
        }
        Image {
            objectName: "feriaRailPrivate"
            visible: strip.vertical && strip.privateMode
            source: "../../assets/icons/lucide/eye-off.svg"
            sourceSize: Qt.size(18, 18)
            Layout.leftMargin: 8
            Accessible.role: Accessible.StaticText
            Accessible.name: "Private tabs"
        }
        Item { visible: strip.vertical && (strip.rail || !strip.showWorkspaceSwitch); Layout.fillWidth: true }
        FeriaPageToolButton {
            objectName: "feriaToggleTabRail"
            visible: strip.vertical
            iconSource: strip.rail ? "../../assets/icons/lucide/chevron-right.svg"
                                   : "../../assets/icons/lucide/chevron-left.svg"
            helpText: strip.rail ? "Expand vertical tabs" : "Collapse vertical tabs"
            onClicked: {
                card.dismiss()
                strip.cancelDrag()
                strip.collapsedSide = !strip.collapsedSide
            }
        }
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
        readonly property bool railMode: strip.rail
        readonly property int selectionCount: picked.active ? picked.ids.length : 0
        ScrollBar.vertical: Colosseum.HouseScrollBar { id: scrolling; objectName: "feriaVerticalTabScroll"; flick: tabs }
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: 4
        model: strip.displayed.length
        interactive: !strip.dragging
        currentIndex: strip.selectedIndex
        highlightMoveDuration: 100
        FeriaAddressDrop {
            parent: tabs
            deck: strip.deck
            entry: strip.ownerEntry
            newTab: true
        }
        Rectangle {
            parent: tabs
            z: 2
            anchors.centerIn: parent
            objectName: "feriaTabDropHint"
            visible: strip.pullingOut || strip.receiving
            width: Math.min(tabs.width, hint.implicitWidth + 24)
            height: 32
            color: theme.biblioWashTop
            border.color: theme.gold
            radius: 7
            Text {
                id: hint
                anchors.centerIn: parent
                width: parent.width - 12
                font.family: theme.ui
                font.pixelSize: 13
                color: theme.gold
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: strip.rail ? (strip.receiving || strip.landing ? "Move" : "Detach")
                    : strip.receiving ? "Release to move here"
                    : strip.landing ? "Move to this window  ·  Esc to cancel"
                    : strip.vertical ? "Release for a window" : "Release to open in a new window  ·  Esc to cancel"
            }
        }
        function bringIntoView() {
            if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        }
        onWidthChanged: bringIntoView()
        onHeightChanged: bringIntoView()
        onOrientationChanged: {
            strip.cancelDrag()
            contentX = 0; contentY = 0
            Qt.callLater(bringIntoView)
        }
        // The viewport keeps the grab even after a recycled delegate
        // scrolls away. Only tab IDs survive the drag.
        DragHandler {
            id: drag
            parent: tabs
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedButtons: Qt.LeftButton
            acceptedModifiers: Qt.NoModifier
            onActiveChanged: if (active) {
                strip.beginDrag(centroid.scenePressPosition)
                strip.targetAt(centroid.scenePosition)
            }
            onGrabChanged: function(transition, point) {
                if (transition === PointerDevice.UngrabExclusive) strip.finishDrag(point.scenePosition)
                else if (transition === PointerDevice.CancelGrabExclusive) strip.cancelDrag()
            }
            onCentroidChanged: if (active) strip.targetAt(centroid.scenePosition)
        }
        Timer {
            id: edgeScroll
            property int direction: 0
            interval: 32
            repeat: true
            running: !!strip.dragging && direction !== 0
            onTriggered: {
                const side = strip.vertical
                const origin = side ? tabs.originY : tabs.originX
                const max = origin + Math.max(0, side ? tabs.contentHeight - tabs.height : tabs.contentWidth - tabs.width)
                const from = side ? tabs.contentY : tabs.contentX
                const next = Math.max(origin, Math.min(max, from + direction * (side ? 11 : 24)))
                if (from === next) { direction = 0; return }
                if (side) tabs.contentY = next
                else tabs.contentX = next
                strip.targetAt(drag.centroid.scenePosition)
            }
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
            readonly property bool iconOnly: compactPin || strip.rail
            readonly property int groupHeader: strip.rail && groupButton.visible ? 30 : 0
            width: strip.vertical ? Math.max(0, tabs.width - (scrolling.policy === ScrollBar.AlwaysOn ? 16 : 0))
                    : compactPin ? (sound ? 80 : 48) : strip.ordinaryWidth
            height: strip.vertical ? 42 + groupHeader : tabs.height
            opacity: strip.dragging && strip.dragging === sessionId ? 0.55 : 1
            AccountUi.AccountButton {
                id: select
                anchors.fill: parent
                anchors.topMargin: cell.groupHeader
                objectName: "feriaStripTab_" + cell.sessionId
                variant: "tab"
                selected: cell.marked || cell.current
                text: (cell.view?.screenAccessOrigin ? "Screen access · " : "")
                    + (cell.tab.privateBrowsing ? "Private · " : "") + (cell.tab.pinned ? "Pinned · " : "")
                    + (cell.tab.tabGroup ? cell.tab.tabGroup + " · " : "")
                    + ((cell.row && cell.row.title) || cell.tab.url || "New tab")
                Accessible.name: text + (cell.view ? (cell.view.discarded ? " · Unloaded" : "") : " · Loads when selected")
                Accessible.role: Accessible.PageTab
                Accessible.selected: picked.active ? cell.marked : cell.current
                Accessible.description: "Ctrl-click to select individual tabs or Shift-click for a range. Use the menu for selection actions."
                readonly property bool hint: (hovered || (strip.rail && visualFocus)) && !down && !closeButton.hovered && !muteButton.hovered
                    && !strip.dragging && !tabs.moving && !picked.visible && !actions.visible && strip.allowHover
                onHintChanged: if (hint) card.enter(cell); else card.dismiss(cell)
                onClicked: strip.selectTab(cell.sessionId)
                ContextMenu.onRequested: point => strip.showContext(cell.sessionId, select, point.x, point.y)
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                        event.accepted = true
                        strip.showContext(cell.sessionId, select, 0, select.height)
                    } else if ((event.key === Qt.Key_Space || event.key === Qt.Key_Return)
                            && (event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier))) {
                        picked.pick(cell.sessionId, event.modifiers)
                        event.accepted = true
                    }
                }
                contentItem: Text {
                    objectName: "feriaStripCaption_" + cell.sessionId
                    text: {
                        if (!cell.iconOnly) return (cell.view?.discarded ? "↻  " : "") + select.text
                        if (favicon.visible) return ""
                        const title = String(cell.row?.title || cell.tab.url || "")
                            .replace(/^https?:\/\/(www\.)?/i, "").trim()
                        return Array.from(title)[0]?.toUpperCase() || "·"
                    }
                    textFormat: Text.PlainText
                    horizontalAlignment: cell.iconOnly ? Text.AlignHCenter : Text.AlignLeft
                    leftPadding: cell.iconOnly ? 0 : favicon.x + (favicon.visible ? 22 : 0)
                    rightPadding: (cell.sound ? 32 : 0) + (cell.iconOnly ? 0 : closeButton.visible ? 34 : 8)
                    verticalAlignment: Text.AlignVCenter
                    font.family: theme.ui
                    font.pixelSize: cell.iconOnly ? 15 : strip.vertical ? 13 : 12
                    font.weight: cell.current ? Font.DemiBold : Font.Medium
                    color: cell.current || cell.marked ? theme.gold
                        : (!cell.view || cell.view.discarded) ? theme.inkDim : theme.ink
                    elide: Text.ElideRight
                }
                Image {
                    id: favicon
                    objectName: "feriaTabIcon_" + cell.sessionId
                    x: strip.rail ? Math.round((select.width - (cell.sound ? 32 : 0) - width) / 2)
                        : cell.compactPin ? 16 : groupButton.visible ? groupButton.width + 4 : 10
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
                    y: strip.rail ? 3 : parent.height - height - 3
                    x: strip.rail ? favicon.x + 2 : 18
                    width: 12
                    height: 2
                    radius: 1
                    visible: cell.compactPin || (strip.rail && !!cell.tab.pinned)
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
                    acceptedButtons: Qt.MiddleButton
                    onTapped: strip.deck.closePage(cell.sessionId)
                }
            }
            AccountUi.AccountButton {
                id: groupButton
                objectName: "feriaCollapseGroup_" + cell.sessionId
                visible: !!cell.group && cell.group.count > 1 && (cell.collapsed || cell.group.first === cell.sessionId)
                anchors.left: strip.rail ? undefined : parent.left
                anchors.horizontalCenter: strip.rail ? parent.horizontalCenter : undefined
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: strip.rail ? -21 : 0
                implicitWidth: Math.max(34, contentItem.implicitWidth + 12)
                implicitHeight: 30
                variant: "tab"
                text: (cell.collapsed ? "+" : "−") + (cell.group ? cell.group.count : 0)
                selected: cell.collapsed
                Accessible.name: (cell.collapsed ? "Expand " : "Collapse ") + (cell.tab.tabGroup || "") + " group"
                ToolTip.visible: strip.rail && (hovered || visualFocus)
                ToolTip.text: Accessible.name.replace(/&/g, "&amp;").replace(/</g, "&lt;")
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
                anchors.verticalCenter: select.verticalCenter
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
                    visible: !cell.tab.pinned && !strip.rail
                    iconSource: "../../assets/icons/lucide/x.svg"
                    helpText: "Close tab"
                    onClicked: strip.deck.closePage(cell.sessionId)
                }
            }
        }
    }
    GridLayout {
        Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
        columns: strip.rail ? 1 : 5
        rowSpacing: 4
        columnSpacing: 6
        AccountUi.AccountButton {
            objectName: "feriaSelectionActions"
            visible: picked.active
            variant: "tab"
            selected: true
            text: picked.ids.length + (strip.rail ? "" : " selected")
            Accessible.name: "Manage " + picked.ids.length + " selected tabs"
            ToolTip.visible: strip.rail && (hovered || visualFocus)
            ToolTip.text: Accessible.name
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
            text: strip.rail ? "" : strip.privateMode ? "Regular" : "Private"
            icon.source: !strip.rail ? "" : strip.privateMode ? "../../assets/icons/lucide/eye.svg" : "../../assets/icons/lucide/eye-off.svg"
            Accessible.name: strip.privateMode ? "Switch to regular tabs" : "Switch to private tabs"
            ToolTip.visible: strip.rail && (hovered || visualFocus)
            ToolTip.text: Accessible.name
            variant: "tab"
            implicitWidth: strip.rail ? 32 : contentItem.implicitWidth + 20
            implicitHeight: 32
            onClicked: strip.deck.activate(strip.partition.switchTo)
        }
        AccountUi.AccountButton {
            objectName: "feriaStripSplit"
            readonly property var split: !strip.windowHost && strip.deck ? strip.deck.splitView || null : null
            visible: !picked.active && !!split && (split.selected || split.possible) && (strip.vertical || strip.width >= 640)
            selected: !!split && split.selected
            text: strip.rail ? "" : selected ? "Unsplit" : "Split"
            icon.source: strip.rail ? "../../assets/icons/lucide/arrow-left-right.svg" : ""
            variant: "tab"
            implicitWidth: strip.rail ? 32 : contentItem.implicitWidth + 22
            implicitHeight: 32
            Accessible.name: (selected ? "Unsplit" : "Split") + " view (Alt+Shift+N)"
            ToolTip.visible: strip.rail && (hovered || visualFocus)
            ToolTip.text: Accessible.name
            onClicked: split.toggle()
        }
        FeriaPageToolButton {
            objectName: "feriaStripNew"
            FeriaAddressDrop { deck: strip.deck; entry: strip.ownerEntry; newTab: true }
            iconSource: "../../assets/icons/lucide/minus.svg"
            crossBar: true
            helpText: "New tab (Ctrl+T)"
            onClicked: strip.newRequested()
        }
    }
}
