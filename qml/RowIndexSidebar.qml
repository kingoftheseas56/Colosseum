// RowIndexSidebar — a compact table of contents for shelf pages.
// The host supplies page-ordered descriptors: { key, title, target }. Targets are the
// real row items, so activation can use the page's existing parking/scrolling path.
// Track a fixed viewport reading line; short-row parking belongs only to explicit clicks.
// Optional group (add-on name) affects only the portrait drawer. Optional icons:
// iconText (short label), iconSource (URL), or iconPaths (24x24 SVG markup).
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window

Item {
    id: rail
    AdaptiveLayout {
        id: touchMetrics
        objectName: "rowIndexTouchMetrics"
        androidHost: Qt.platform.os === "android" || !!(rail.Window.window && rail.Window.window.androidHost === true)
    }

    required property Flickable pageFlick
    property Item portraitHeaderHost: pageFlick?.shelfIndexHeaderHost ?? null
    readonly property bool portraitMode: !!(portraitHeaderHost && rail.Window.window?.narrowPortrait === true)
    property string portraitSection: worldName
    property string portraitTriggerName: automationPrefix + "PortraitToggle"
    property var customizeAction: null
    property bool customizing: false
    property var extensionsAction: null
    property var topAction: pageFlick ? function() {
        rail.clearRequestedRow()
        if (typeof rail.pageFlick.scrollIndexToTop === "function") rail.pageFlick.scrollIndexToTop()
        else {
            rail.pageFlick.cancelFlick()
            rail.pageFlick.contentY = rail.pageFlick.originY
        }
    } : null
    readonly property bool portraitIndexAvailable: portraitMode && visible && enabled
        && (visibleRows.length > 1 || !!customizeAction)
    readonly property bool portraitIndexOpen: sectionPopup?.visible === true
    readonly property var sectionPopup: drawerLoader.item
    function dismissPortraitIndex() {
        if (!portraitIndexOpen) return false
        sectionPopup.close()
        return true
    }
    property Item flowHost: null
    property Item backdrop: null
    property var rows: []
    property string worldName: ""
    property url worldWordmark: ""
    property string textFamily: ""
    property string contextLabel: "WORLD"
    property string automationPrefix: "rowIndex"
    property real currentOffset: 78
    property real currentEpsilon: 4
    property real fixedTopInset: 0
    property bool scrollToFocusedRow: false
    // Hosts with explicit scroll-input events can keep a requested row selected
    // while their jump animates or its layout changes.
    property bool retainRequestedRow: false
    property var _rowActions: []
    readonly property var visibleRows: {
        var out = []
        for (var i = 0; i < rail.rows.length; i++) {
            var descriptor = rail.rows[i]
            var target = descriptor ? descriptor.target : null
            if (target && target.visible && target.height > 0)
                out.push(descriptor)
        }
        return out
    }

    signal rowRequested(var target)

    objectName: rail.automationPrefix + "Sidebar"

    Theme { id: theme }

    property bool collapsed: true
    property int openWidth: 240
    property bool showInlineToggle: true
    property int titleTopInset: 22
    property int collapsedListInset: 60
    readonly property int closedWidth: 52
    readonly property real contentLeft: portraitMode ? 0 : width + 28
    readonly property bool _panelCollapsed: !portraitMode && collapsed
    readonly property int _shellPadRight: _panelCollapsed ? 4 : 16
    readonly property int _listPadRight: _panelCollapsed ? 0 : 16
    readonly property bool _labelsShown: portraitMode || width > openWidth - 24
    property real pinLine: 12
    readonly property real bottomGap: 92
    readonly property bool _flow: flowHost !== null
    // A flow rail can be reparented outside the page to avoid its Column layout.
    // Keep the page's visibility even though it is no longer our visual parent.
    visible: !rail._flow || rail.flowHost.visible
    readonly property real _hostTop: {
        if (!rail._flow || !rail.pageFlick)
            return 0
        rail.pageFlick.contentY
        rail.pageFlick.contentHeight
        rail.flowHost.y
        return rail.flowHost.mapToItem(rail.pageFlick.contentItem, 0, 0).y
                - rail.pageFlick.contentY
    }
    readonly property real pinnedHeight: rail.pageFlick
        ? Math.max(160, rail.pageFlick.height - pinLine - bottomGap) : 0
    readonly property real _wantedY: rail._flow ? Math.max(0, pinLine - _hostTop) : 0
    readonly property real _flowBaseY: {
        if (!rail._flow || !rail.parent)
            return 0
        // mapToItem itself has no geometry-change notification. Track the host
        // position when the surrounding Column lays out after a tab switch.
        rail.flowHost.y
        return rail.flowHost.mapToItem(rail.parent, 0, 0).y
    }
    readonly property string automationRows: {
        var names = []
        for (var i = 0; i < rail.visibleRows.length; i++)
            names.push(String(rail.visibleRows[i].title || ""))
        return names.join("\n")
    }
    function _targetTop(target) {
        // mapToItem is not itself a binding dependency. Read every ancestor's
        // geometry, including a Repeater shelf's containing Column.
        for (var item = target; item && item !== rail.pageFlick.contentItem; item = item.parent) {
            item.x
            item.y
            item.width
            item.height
            item.scale
            item.rotation
            item.transformOrigin
        }
        return target.mapToItem(rail.pageFlick.contentItem, 0, 0).y
    }

    // Cache mapped tops reactively, independently of the scroll position.
    // Visit every target so a later row can move across the line on reflow.
    readonly property var _rowTops: {
        var tops = []
        if (rail.pageFlick) {
            for (var i = 0; i < rail.visibleRows.length; i++)
                tops.push(rail._targetTop(rail.visibleRows[i].target))
        }
        return tops
    }

    // The host's parking offset and viewport reading line have different jobs.
    // A short shelf elsewhere must not pull the reading line toward the top.
    readonly property real _readingInset: rail.pageFlick
        ? Math.max(Math.max(0, rail.currentOffset), rail.pageFlick.height / 3) : 0

    // Only an explicit index request can temporarily own its parking coordinate.
    // The token follows the host's synchronous or animated parking path and dies
    // on departure, interrupted movement, or a changed parking geometry.
    property Item _parkTarget: null
    property real _parkY: 0
    property real _parkDistance: 0
    readonly property int _parkIndex: rail.visibleRows.findIndex(row => row.target === rail._parkTarget)
    function _parkingY(index) {
        const flick = rail.pageFlick
        return Math.max(flick.originY, Math.min(
            flick.originY + Math.max(0, flick.contentHeight - flick.height),
            rail._rowTops[index] - rail.currentOffset))
    }
    readonly property real parkedPosition: rail.pageFlick && rail._parkIndex >= 0
        ? rail._parkingY(rail._parkIndex) : -1
    onParkedPositionChanged: {
        const target = rail._parkTarget
        const displaced = Math.abs(rail.parkedPosition - rail._parkY) > 0.5
        if (rail.retainRequestedRow || !target || !displaced)
            return
        // Row removal can invalidate the parking expression while it is still evaluating.
        Qt.callLater(() => {
            if (rail._parkTarget === target && Math.abs(rail.parkedPosition - rail._parkY) > 0.5)
                rail.clearRequestedRow()
        })
    }
    onVisibleRowsChanged: {
        if (rail.retainRequestedRow && rail._parkTarget && !rail.visibleRows.some(row => row.target === rail._parkTarget))
            rail.clearRequestedRow()
    }
    function clearRequestedRow() {
        const hadRequest = rail._parkTarget !== null
        rail._parkTarget = null
        return hadRequest
    }
    function _requestRow(target) {
        const index = rail.visibleRows.findIndex(row => row.target === target)
        rail._parkTarget = null
        if (rail.pageFlick && index >= 0) {
            rail._parkY = rail._parkingY(index)
            rail._parkDistance = Math.abs(rail.pageFlick.contentY - rail._parkY)
            rail._parkTarget = target
        }
        if (rail.portraitIndexOpen) sectionPopup.close()
        rail.rowRequested(target)
    }
    Connections {
        target: rail.pageFlick
        function onMovementStarted() {
            if (!rail.retainRequestedRow) rail._parkTarget = null
        }
        function onContentYChanged() {
            if (rail.retainRequestedRow || !rail._parkTarget)
                return
            const distance = Math.abs(rail.pageFlick.contentY - rail._parkY)
            if ((rail._parkDistance <= 0.5 && distance > 0.5)
                    || distance > rail._parkDistance + 0.001)
                rail._parkTarget = null
            else
                rail._parkDistance = distance
        }
    }

    readonly property int currentIndex: {
        if (!rail.pageFlick || rail._rowTops.length === 0)
            return -1
        const flick = rail.pageFlick
        // A click may park a short row with its successor already on the line.
        // For opted-in hosts, the next scroll gesture releases the selected row.
        if (rail._parkIndex >= 0 && (rail.retainRequestedRow || Math.abs(flick.contentY - rail._parkY) <= 0.5))
            return rail._parkIndex
        const maxY = flick.originY + Math.max(0, flick.contentHeight - flick.height)
        if (flick.contentY <= flick.originY + 0.5)
            return 0
        if (maxY > flick.originY + 0.5 && flick.contentY >= maxY - 0.5)
            return rail._rowTops.length - 1
        const line = flick.contentY + rail._readingInset
        let current = 0
        for (let i = 0; i < rail._rowTops.length; i++) {
            if (rail._rowTops[i] <= line + 0.001)
                current = i
        }
        return current
    }

    readonly property string automationCurrentRow: currentIndex >= 0
        && currentIndex < rail.visibleRows.length
        ? String(rail.visibleRows[currentIndex].title || "") : ""
    readonly property bool automationSidebarPinned: !rail.portraitMode && rail._flow
        && rail._wantedY > 0.5
        && Math.abs(rail.y - (rail._flowBaseY + rail._wantedY)) < 0.5

    function focusCurrentRow() { return _focusRow(currentIndex) }

    function _sanitise(key) { return String(key).replace(/[^A-Za-z0-9]/g, "_") }
    function _focusRow(index) {
        if (index < 0 || index >= rail.visibleRows.length)
            return false
        var action = rail.portraitMode
            ? sectionPopup?.rowActionAt(index)
            : rail._rowActions[index]
        if (!action)
            return false
        action.forceActiveFocus(Qt.TabFocusReason)
        return true
    }

    width: collapsed ? closedWidth : openWidth
    height: rail._flow
        ? Math.min(rail.pinnedHeight, rail.flowHost ? rail.flowHost.height : 0)
        : Math.max(0, (parent ? parent.height : 0) - rail.fixedTopInset)
    y: rail._flow && rail.flowHost
        ? rail._flowBaseY + Math.max(0, Math.min(rail._wantedY, rail.flowHost.height - height))
        : rail.fixedTopInset

    Behavior on width {
        NumberAnimation {
            duration: 240
            easing.type: Easing.Bezier
            easing.bezierCurve: [0.2, 0.7, 0.2, 1, 1, 1]
        }
    }

    onPortraitIndexAvailableChanged: if (!portraitIndexAvailable) sectionPopup?.close()

    function _icon(paths, color) {
        return "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + color + '" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' + paths + '</svg>')
    }
    function fallbackIconPaths(label) {
        const title = String(label || "").toLowerCase()
        if (/collection|library|shelf|shelves/.test(title))
            return '<path d="M4 4v16h5V4zM9 6h5v14H9zM16 4l4 15-4 1-4-15z"/>'
        if (/top|rated|popular|best/.test(title))
            return '<path d="m12 3 2.8 5.7 6.2.9-4.5 4.4 1.1 6.2-5.6-3-5.6 3 1.1-6.2L3 9.6l6.2-.9z"/>'
        if (/recent|new|available|release|continue/.test(title))
            return '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>'
        if (/explore|discover|genre/.test(title))
            return '<circle cx="12" cy="12" r="9"/><path d="m16 8-3 5-5 3 3-5z"/>'
        if (/edition|omnibus|omnibuses|complete|run/.test(title))
            return '<rect x="5" y="3" width="14" height="18" rx="2"/><path d="M9 7h6M9 11h6M9 15h4"/>'
        return '<path d="M4 6h16M4 12h16M4 18h16"/>'
    }
    readonly property string _indexIcon: _icon('<path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1"/><circle cx="4.5" cy="12" r="1"/><circle cx="4.5" cy="18" r="1"/>', theme.inkDim)
    readonly property var _drawerEntries: {
        if (!rail.portraitMode) return []
        const flat = [], groups = new Map()
        rail.visibleRows.forEach((row, index) => {
            const entry = { rowIndex: index, row: row }
            if (!row.group) flat.push(entry)
            else {
                const group = String(row.group)
                if (!groups.has(group)) groups.set(group, [])
                groups.get(group).push(entry)
            }
        })
        if (flat.length && groups.size) flat.push({ divider: true })
        groups.forEach((entries, heading) => flat.push({ heading: heading }, ...entries))
        return flat
    }

    component IndexCaption: Text {
        color: theme.inkDimmer
        font.family: theme.ui
        font.pixelSize: theme.vaultSmall
        font.letterSpacing: 1.3
        font.capitalization: Font.AllUppercase
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }

    KeyboardAction {
        id: portraitTrigger
        parent: rail.portraitIndexAvailable ? rail.portraitHeaderHost : rail
        objectName: rail.portraitTriggerName
        visible: rail.portraitIndexAvailable
        readonly property bool docked: visible && rail.portraitHeaderHost?.indexDocked === true
        width: docked ? 52 : Math.min(rail.portraitHeaderHost?.indexMaxWidth ?? 180,
                                     10 + triggerLine.implicitWidth + 14)
        height: docked ? 54 : 36
        focusRadius: docked ? 14 : theme.vaultControlRadius
        accessibleName: qsTr("Open section index")
        accessibleDescription: rail.automationCurrentRow
        onTriggered: {
            if (rail.pageFlick) rail.pageFlick.cancelFlick()
            rail.sectionPopup?.open()
        }
        Rectangle {
            anchors.fill: parent
            radius: portraitTrigger.focusRadius
            color: portraitTrigger.interactionActive ? theme.glassHi : theme.glassSubtle
            border.color: theme.edge
        }
        RowLayout {
            id: triggerLine
            visible: !portraitTrigger.docked
            anchors.fill: parent
            anchors.leftMargin: 10; anchors.rightMargin: 14
            spacing: 10
            Image { source: rail._indexIcon; Layout.preferredWidth: 18; Layout.preferredHeight: 18 }
            IndexCaption { text: qsTr("Index") }
            Rectangle { color: theme.edge; Layout.preferredWidth: 1; Layout.preferredHeight: 16 }
            Text {
                objectName: rail.automationPrefix + "PortraitCurrentRow"
                Layout.fillWidth: true; Layout.minimumWidth: 0
                text: rail.automationCurrentRow; textFormat: Text.PlainText; elide: Text.ElideRight
                color: theme.ink; font.family: theme.ui; font.pixelSize: theme.vaultBody; font.weight: Font.DemiBold
            }
            Image {
                Layout.preferredWidth: 14; Layout.preferredHeight: 14
                source: rail._icon('<path d="m6 9 6 6 6-6"/>', theme.inkDimmer)
            }
        }
        Column {
            visible: portraitTrigger.docked
            anchors.centerIn: parent
            spacing: 3
            Image { anchors.horizontalCenter: parent.horizontalCenter; source: rail._indexIcon; width: 18; height: 18 }
            IndexCaption { anchors.horizontalCenter: parent.horizontalCenter; text: qsTr("Index"); font.pixelSize: 10; font.letterSpacing: 1.2 }
        }
    }

    Loader {
        id: drawerLoader
        active: rail.portraitMode
        sourceComponent: PortraitDrawer {}
    }
    component PortraitDrawer: Popup {
        id: sectionPopup
        function rowActionAt(index) {
            const entryIndex = rail._drawerEntries.findIndex(entry => entry.rowIndex === index)
            return entryIndex < 0 ? null : drawerRepeater.itemAt(entryIndex)?.navAction
        }
        objectName: rail.automationPrefix + "PortraitDrawer"
        parent: rail.Window.window ? rail.Window.window.contentItem : null
        x: 12; y: 44
        width: parent ? Math.min(300, parent.width * 0.86) : 0
        height: parent ? Math.max(0, parent.height - y - 12) : 0
        padding: 12
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            radius: theme.vaultRadius
            color: theme.vaultSurface
            RectangularShadow {
                anchors.fill: parent
                radius: theme.vaultRadius
                offset.y: 20
                blur: 60
                color: theme.vaultVeilTop
                z: -1
            }
            Loader {
                anchors.fill: parent
                active: sectionPopup.visible && !!rail.backdrop
                sourceComponent: Glass {
                    backdrop: rail.backdrop
                    radius: theme.vaultRadius
                    blurMax: 26
                    scrim: 0.16
                    edge: theme.glassSubtle
                }
            }
        }
        Overlay.modal: Rectangle { color: theme.vaultScrim }
        onAboutToShow: {
            const window = rail.Window.window
            if (window && window.activePortraitRowIndex !== undefined)
                window.activePortraitRowIndex = rail
        }
        onOpened: if (!rail.focusCurrentRow()) drawerClose.forceActiveFocus(Qt.TabFocusReason)
        onClosed: {
            const window = rail.Window.window
            if (window?.activePortraitRowIndex === rail) window.activePortraitRowIndex = null
            if (portraitTrigger.visible) portraitTrigger.forceActiveFocus(Qt.OtherFocusReason)
        }

        contentItem: Item {
            Keys.onBackPressed: rail.dismissPortraitIndex()
            Item {
                id: drawerHeader
                width: parent.width; height: 38
                IndexCaption {
                    objectName: rail.automationPrefix + "PortraitHeading"
                    anchors.left: parent.left; anchors.leftMargin: 8
                    anchors.right: drawerClose.left; anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: rail.portraitSection ? qsTr("Index · %1").arg(rail.portraitSection) : qsTr("Index")
                }
                KeyboardAction {
                    id: drawerClose
                    objectName: rail.automationPrefix + "CollapseAction"
                    anchors.right: parent.right
                    width: 38; height: 38; focusRadius: theme.vaultControlRadius
                    accessibleName: qsTr("Close section index")
                    onTriggered: sectionPopup.close()
                    Rectangle {
                        objectName: rail.automationPrefix + "Collapse"
                        anchors.fill: parent; radius: theme.vaultControlRadius
                        color: drawerClose.interactionActive ? theme.glassTint : theme.glassHi
                        Image { anchors.centerIn: parent; width: 18; height: 18; source: "../assets/icons/lucide/chevron-left.svg" }
                    }
                }
            }
            Flickable {
                id: drawerList
                objectName: rail.automationPrefix + "List"
                anchors.top: drawerHeader.bottom; anchors.topMargin: 6
                anchors.bottom: drawerFooter.top; anchors.bottomMargin: 10
                width: parent.width
                contentWidth: width; contentHeight: drawerNav.implicitHeight
                clip: true; boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                interactive: contentHeight > height
                ScrollBar.vertical: HouseScrollBar { flick: drawerList; visible: drawerList.interactive }
                Column {
                    id: drawerNav
                    width: drawerList.width
                    Repeater {
                        id: drawerRepeater
                        model: sectionPopup.visible ? rail._drawerEntries : []
                        delegate: Item {
                            id: entry
                            required property var modelData
                            required property int index
                            readonly property Item navAction: modelData.row ? navButton : null
                            width: drawerNav.width
                            height: modelData.row ? theme.vaultRowHeight : modelData.divider ? 17 : 36
                            Rectangle {
                                objectName: visible ? rail.automationPrefix + "GroupDivider" : ""
                                visible: !!entry.modelData.divider
                                x: 4; width: parent.width - 8; height: 1
                                anchors.verticalCenter: parent.verticalCenter; color: theme.edge
                            }
                            Rectangle {
                                visible: !!entry.modelData.heading
                                x: 8; y: 14; width: 16; height: 16; radius: 4
                                color: theme.inkDim
                                Text {
                                    anchors.centerIn: parent; text: (entry.modelData.heading || "").charAt(0).toUpperCase()
                                    font.family: theme.ui; font.pixelSize: 9; font.bold: true; color: theme.vaultGoldInk
                                }
                            }
                            IndexCaption {
                                visible: !!entry.modelData.heading
                                objectName: visible ? rail.automationPrefix + "Group_" + rail._sanitise(entry.modelData.heading) : ""
                                x: 32; y: 14; height: 16; width: parent.width - x - 8
                                verticalAlignment: Text.AlignVCenter; text: entry.modelData.heading || ""
                            }
                            Item {
                                objectName: entry.modelData.row ? rail.automationPrefix + "Row_" + rail._sanitise(entry.modelData.row.key) : ""
                                anchors.fill: parent
                                VaultLibraryNavItem {
                                    id: navButton
                                    readonly property int rowIndex: entry.modelData.rowIndex ?? -1
                                    readonly property string rowName: parent.objectName
                                    // Retain the existing Row/Action/Icon/Label automation names.
                                    objectName: rowName + "Action"
                                    automationVisualPrefix: rowName
                                    anchors.fill: parent
                                    padding: 0
                                    visible: rowIndex >= 0
                                    active: rowIndex === rail.currentIndex
                                    text: entry.modelData.row?.title || ""
                                    iconText: entry.modelData.row?.iconText || ""
                                    iconPath: iconText ? "" : entry.modelData.row?.iconSource || rail._icon(
                                        entry.modelData.row?.iconPaths || rail.fallbackIconPaths(text), active ? theme.gold : theme.inkDim)
                                    onClicked: rail._requestRow(entry.modelData.row.target)
                                    onActiveFocusChanged: if (activeFocus) {
                                        drawerList.contentY = Math.max(0, Math.min(entry.y,
                                            Math.max(drawerList.contentY, entry.y + entry.height - drawerList.height)))
                                    }
                                    Keys.onUpPressed: {
                                        for (let i = entry.index - 1; i >= 0; --i) {
                                            const next = drawerRepeater.itemAt(i)?.navAction
                                            if (next) { next.forceActiveFocus(Qt.BacktabFocusReason); return }
                                        }
                                        drawerClose.forceActiveFocus(Qt.BacktabFocusReason)
                                    }
                                    Keys.onDownPressed: {
                                        for (let i = entry.index + 1; i < drawerRepeater.count; ++i) {
                                            const next = drawerRepeater.itemAt(i)?.navAction
                                            if (next) { next.forceActiveFocus(Qt.TabFocusReason); return }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                anchors.left: drawerList.left; anchors.right: drawerList.right
                anchors.bottom: drawerList.bottom
                height: Math.min(40, drawerList.height)
                visible: drawerList.interactive && !drawerList.atYEnd
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: theme.vaultSurface }
                }
            }
            Column {
                id: drawerFooter
                anchors.bottom: parent.bottom
                width: parent.width; height: implicitHeight; spacing: 10
                visible: footerTiles.count > 0
                Rectangle { visible: drawerFooter.visible; width: parent.width; height: 1; color: theme.edge }
                RowLayout {
                    width: parent.width; height: footerTiles.count > 0 ? 46 : 0; spacing: 4
                    Repeater {
                        id: footerTiles
                        model: !sectionPopup.visible ? [] : [
                            { key: "Customize", label: rail.customizing ? qsTr("Done") : qsTr("Customize"), run: rail.customizeAction,
                              icon: '<path d="M21 4h-7M10 4H3M21 12h-9M8 12H3M21 20h-5M12 20H3M14 2v4M8 10v4M16 18v4"/>' },
                            { key: "Extensions", label: qsTr("Extensions"), run: rail.extensionsAction,
                              icon: '<path d="M9 2v6M15 2v6M6 8h12v4a6 6 0 0 1-12 0zM12 18v4"/>' },
                            { key: "Top", label: qsTr("Top"), run: rail.topAction,
                              icon: '<circle cx="12" cy="12" r="9"/><path d="m8 12 4-4 4 4M12 16V8"/>' }
                        ].filter(tile => typeof tile.run === "function")
                        delegate: KeyboardAction {
                            id: tile
                            required property var modelData
                            objectName: rail.automationPrefix + modelData.key + "Tile"
                            Layout.fillWidth: true; Layout.fillHeight: true
                            accessibleName: modelData.label; focusRadius: theme.vaultControlRadius
                            onTriggered: {
                                const run = modelData.run
                                sectionPopup.close()
                                run()
                            }
                            Rectangle {
                                anchors.fill: parent; radius: theme.vaultControlRadius
                                color: tile.interactionActive ? theme.glassHi : "transparent"
                            }
                            Column {
                                anchors.centerIn: parent; spacing: 7
                                Image { anchors.horizontalCenter: parent.horizontalCenter; width: 20; height: 20; source: rail._icon(tile.modelData.icon, theme.inkDim) }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: tile.modelData.label; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: theme.vaultSmall }
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: railBody
        anchors.fill: parent
        visible: !rail.portraitMode

        Keys.priority: Keys.AfterItem
        Keys.onPressed: (event) => {
            if (event.key !== Qt.Key_Up && event.key !== Qt.Key_Down)
                return
            var focused = -1
            for (var i = 0; i < rail._rowActions.length; i++) {
                var action = rail._rowActions[i]
                if (action && action.activeFocus) {
                    focused = i
                    break
                }
            }
            if (focused >= 0 && rail._focusRow(focused + (event.key === Qt.Key_Down ? 1 : -1)))
                event.accepted = true
        }

        Rectangle {
            x: railBody.width - 1
            y: 2
            width: 1
            height: Math.max(0, railBody.height - 4)
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.10; color: Qt.rgba(1, 1, 1, 0.18) }
                GradientStop { position: 0.86; color: Qt.rgba(1, 1, 1, 0.10) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        Item {
            id: brand
            x: 12
            y: rail.titleTopInset
            width: rail.openWidth - (rail.showInlineToggle ? 44 : 24)
            height: rail._panelCollapsed ? 38 : brandColumn.implicitHeight + 20
            clip: true
            opacity: rail._panelCollapsed ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: 150 } }

            Column {
                id: brandColumn
                y: 2
                spacing: 5
                Text {
                    visible: rail.contextLabel.length > 0
                    text: rail.contextLabel
                    color: theme.gold
                    font.family: theme.ui
                    font.pixelSize: 10
                    font.letterSpacing: 2.8
                }
                Image {
                    objectName: "indexWorldWordmark"
                    visible: status === Image.Ready
                    width: Math.min(brand.width, 134)
                    height: visible ? 32 : 0
                    fillMode: Image.PreserveAspectFit
                    horizontalAlignment: Image.AlignLeft
                    source: rail.worldWordmark
                    Accessible.role: Accessible.Heading
                    Accessible.name: rail.worldName
                    id: indexWordmark
                }
                Text {
                    visible: !indexWordmark.visible
                    text: rail.worldName
                    color: theme.ink
                    width: rail.textFamily ? brand.width : implicitWidth
                    fontSizeMode: rail.textFamily ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: 16
                    // A long Universe name still too wide at the smallest size takes a second line.
                    wrapMode: rail.textFamily ? Text.WordWrap : Text.NoWrap
                    height: rail.textFamily ? contentHeight : implicitHeight
                    font.family: rail.textFamily || theme.display
                    font.pixelSize: 27
                    font.letterSpacing: -0.54
                }
            }
        }

        Flickable {
            id: list
            objectName: rail.portraitMode ? "" : rail.automationPrefix + "List"
            x: 0
            y: rail._panelCollapsed ? rail.collapsedListInset : brand.y + brand.height
            width: railBody.width - rail._shellPadRight
            height: Math.max(0, railBody.height - y - 18)
            contentHeight: rowColumn.implicitHeight
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: HouseScrollBar { flick: list; visible: list.interactive && !rail._panelCollapsed }

            function revealRow(rowTop, rowHeight) {
                if (rowTop < contentY)
                    contentY = rowTop
                else if (rowTop + rowHeight > contentY + height)
                    contentY = Math.min(rowTop, rowTop + rowHeight - height)
            }

            Column {
                id: rowColumn
                width: list.width - rail._listPadRight
                spacing: 4

                Repeater {
                    id: rowRepeater
                    model: rail.portraitMode ? [] : rail.visibleRows

                    delegate: Item {
                        id: rowItem
                        required property var modelData
                        required property int index
                        readonly property bool current: rowItem.index === rail.currentIndex
                        readonly property color iconColor: rowItem.current ? theme.gold : theme.inkDim
                        readonly property alias action: rowAction

                        objectName: rail.automationPrefix + "Row_" + rail._sanitise(rowItem.modelData.key)
                        width: rail._panelCollapsed ? 44 : rowColumn.width
                        height: rail._panelCollapsed ? 46 : Math.max(46, rowLabel.implicitHeight + 20)

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: rowItem.current ? Qt.rgba(1, 1, 1, 0.09)
                                 : rowAction.interactionActive ? Qt.rgba(1, 1, 1, 0.07) : "transparent"
                            Behavior on color { ColorAnimation { duration: 160 } }
                        }
                        Rectangle {
                            visible: rowItem.current
                            x: (rail._panelCollapsed ? -2 : -1) - 6
                            y: 4
                            width: 15
                            height: parent.height - 8
                            radius: 7
                            color: Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.14)
                        }
                        Rectangle {
                            visible: rowItem.current
                            x: rail._panelCollapsed ? -2 : -1
                            y: 10
                            width: 3
                            height: parent.height - 20
                            radius: 4
                            color: theme.gold
                        }
                        Image {
                            id: rowIcon
                            objectName: rowItem.objectName + "Icon"
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 20
                            height: 20
                            sourceSize.width: 40
                            sourceSize.height: 40
                            fillMode: Image.PreserveAspectFit
                            visible: !iconTextLoader.active
                            source: {
                                if (iconTextLoader.active) return ""
                                if (rowItem.modelData.iconSource) return rowItem.modelData.iconSource
                                const paths = rowItem.modelData.iconPaths || rail.fallbackIconPaths(rowItem.modelData.title)
                                return "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="' + rowItem.iconColor + '" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">' + paths + '</svg>')
                            }
                        }
                        Loader {
                            id: iconTextLoader
                            anchors.fill: rowIcon
                            active: !!rowItem.modelData.iconText
                            sourceComponent: Text {
                                objectName: rowItem.objectName + "IconText"
                                text: String(rowItem.modelData.iconText || "")
                                textFormat: Text.PlainText
                                color: rowItem.iconColor
                                font.family: theme.ui
                                font.bold: true
                                font.pixelSize: 14
                                fontSizeMode: Text.Fit
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                        Text {
                            id: rowLabel
                            objectName: rowItem.objectName + "Label"
                            x: 42
                            anchors.verticalCenter: parent.verticalCenter
                            visible: rail._labelsShown
                            width: Math.max(1, rowColumn.width - x - 12)
                            text: String(rowItem.modelData.title || "")
                            wrapMode: Text.Wrap
                            color: (rowItem.current || rowAction.interactionActive) ? theme.ink : theme.inkDim
                            Behavior on color { ColorAnimation { duration: 160 } }
                            font.family: rail.textFamily || theme.ui
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        KeyboardAction {
                            id: rowAction
                            objectName: rowItem.objectName + "Action"
                            anchors.fill: parent
                            accessibleName: "Row " + String(rowItem.modelData.title || "row")
                            focusRadius: 12
                            focusOnPointer: false
                            onActiveFocusChanged: {
                                if (activeFocus && (rail.scrollToFocusedRow || rail.portraitMode))
                                    list.revealRow(rowItem.y, rowItem.height)
                            }
                            onTriggered: rail._requestRow(rowItem.modelData.target)
                        }
                        Component.onCompleted: rail._rowActions[rowItem.index] = rowAction
                        Component.onDestruction: {
                            if (rail._rowActions[rowItem.index] === rowAction)
                                rail._rowActions[rowItem.index] = null
                        }
                    }
                }
            }
        }
        ScrollGlide { flick: list }

        Item {
            id: toggle
            visible: rail.showInlineToggle
            objectName: rail.portraitMode ? "" : rail.automationPrefix + "Collapse"
            x: railBody.width - (rail.portraitMode ? width + 12 : 14)
            y: 18
            width: 28
            height: 28
            opacity: toggleAction.interactionActive ? 1 : 0.74

            Glass {
                anchors.fill: parent
                backdrop: rail.backdrop
                radius: 14
                tint: toggleAction.interactionActive ? 0.10 : 0.0
                scrim: toggleAction.interactionActive ? 0.0 : 0.46
                blurMax: 16
                edge: Qt.rgba(1, 1, 1, 0.16)
                track: rail.pageFlick ? rail.pageFlick.contentY : 0
            }
            Item {
                anchors.centerIn: parent
                width: 15
                height: 15
                rotation: rail._panelCollapsed ? 180 : 0
                Behavior on rotation {
                    NumberAnimation {
                        duration: 240
                        easing.type: Easing.Bezier
                        easing.bezierCurve: [0.2, 0.7, 0.2, 1, 1, 1]
                    }
                }
                Rectangle {
                    x: 5; y: 6.6; width: 6; height: 1.8; radius: 0.9
                    rotation: -45; transformOrigin: Item.Left
                    color: toggleAction.interactionActive ? theme.ink : theme.inkDim
                    antialiasing: true
                }
                Rectangle {
                    x: 5; y: 6.6; width: 6; height: 1.8; radius: 0.9
                    rotation: 45; transformOrigin: Item.Left
                    color: toggleAction.interactionActive ? theme.ink : theme.inkDim
                    antialiasing: true
                }
            }
            KeyboardAction {
                id: toggleAction
                objectName: rail.portraitMode ? "" : rail.automationPrefix + "CollapseAction"
                anchors.fill: parent
                anchors.leftMargin: -touchMetrics.targetInset(parent.width)
                anchors.rightMargin: -touchMetrics.targetInset(parent.width)
                anchors.topMargin: -touchMetrics.targetInset(parent.height)
                anchors.bottomMargin: -touchMetrics.targetInset(parent.height)
                accessibleName: rail.portraitMode ? qsTr("Close section index")
                    : rail._panelCollapsed ? "Expand row index" : "Retract row index"
                focusRadius: 14
                focusOnPointer: false
                onTriggered: {
                    rail.collapsed = !rail.collapsed
                }
            }
        }
    }
}
