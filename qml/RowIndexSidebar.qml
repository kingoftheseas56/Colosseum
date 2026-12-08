// RowIndexSidebar — a compact table of contents for shelf pages.
// The host supplies page-ordered descriptors: { key, title, target }. Targets are the
// real row items, so activation can use the page's existing parking/scrolling path.
// Track a fixed viewport reading line; short-row parking belongs only to explicit clicks.
// Optional icons: iconText (short label), iconSource (URL), or iconPaths (24x24 SVG markup).
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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
    readonly property bool portraitIndexAvailable: portraitMode && visible && enabled && visibleRows.length > 1
    readonly property bool portraitIndexOpen: sectionPopup.opened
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
        if (index < 0 || index >= rowRepeater.count)
            return false
        var action = rail._rowActions[index]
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

    onPortraitIndexAvailableChanged: if (!portraitIndexAvailable) sectionPopup.close()

    KeyboardAction {
        id: portraitTrigger
        parent: rail.portraitIndexAvailable ? rail.portraitHeaderHost : rail
        objectName: rail.automationPrefix + "PortraitToggle"
        visible: rail.portraitIndexAvailable
        width: Math.max(48, triggerLabel.implicitWidth + 20)
        height: 44
        accessibleName: qsTr("Open section index")
        onTriggered: {
            if (rail.pageFlick) rail.pageFlick.cancelFlick()
            sectionPopup.open()
        }
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: portraitTrigger.interactionActive ? "#13ffffff" : "transparent"
        }
        Text {
            id: triggerLabel
            anchors.centerIn: parent
            text: qsTr("Index")
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 13
        }
    }

    Popup {
        id: sectionPopup
        parent: rail.Window.window ? rail.Window.window.contentItem : null
        width: parent ? Math.min(272, parent.width * 0.86) : 0
        height: parent ? parent.height : 0
        padding: 0
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle {
            radius: 12
            color: "#262832"
        }
        Overlay.modal: Rectangle { color: "#8006070b" }
        onOpened: if (!rail.focusCurrentRow()) rail._focusRow(0)
        onClosed: if (portraitTrigger.visible) portraitTrigger.forceActiveFocus(Qt.OtherFocusReason)
    }

    Item {
        id: railBody
        parent: rail.portraitMode ? sectionPopup.contentItem : rail
        anchors.fill: parent
        visible: !rail.portraitMode || sectionPopup.visible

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
            objectName: rail.automationPrefix + "List"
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
                    model: rail.visibleRows

                    delegate: Item {
                        id: rowItem
                        required property var modelData
                        required property int index
                        readonly property bool current: rowItem.index === rail.currentIndex
                        readonly property color iconColor: rowItem.current ? theme.gold : theme.inkDim
                        readonly property alias action: rowAction

                        function fallbackIconPaths() {
                            const title = String(rowItem.modelData.title || "").toLowerCase()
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
                                const paths = rowItem.modelData.iconPaths || rowItem.fallbackIconPaths()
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
            objectName: rail.automationPrefix + "Collapse"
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
                objectName: rail.automationPrefix + "CollapseAction"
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
                    if (rail.portraitMode) sectionPopup.close()
                    else rail.collapsed = !rail.collapsed
                }
            }
        }
    }
}
