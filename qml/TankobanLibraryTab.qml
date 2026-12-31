// TankobanLibraryTab — Tankoban's Library tab. TB-001 shipped the mixed manga+comic wall
// + Details routing; TB-002 added the manga-chapter progress join + resume-vs-Details tap
// branch + the Collection identity fix; TB-003 added the volume-lane + comic joins and the
// most-recent-lane rule; TB-004 added the download badge (resume-target chapter on disk);
// TB-005 adds search + 3 filters (All / In Progress / Downloaded) + 3 sorts (Last Read /
// Recently Added / A-Z) + the card ⋮ menu with Remove from Library. The pure row-derivation
// lives in TankobanLibraryApi.js; this page owns the live singletons (Collection / Progress /
// Downloads), the toolbar state, and the menu. Mirrors LibraryPage.qml's construction
// discipline (every singleton typeof-guarded so this constructs offscreen for the harness)
// but carries Tankoban's own vocabulary. Renders as tab content inside TankobanWorld (no
// standalone chrome), retained across tab switches like TankobanDiscoverPage and Theatre's
// LibraryPage — same fixed-viewport-height + self-scrolling GridView pattern both ship.
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import "TankobanLibraryApi.js" as Api
import "ComicsDb.js" as ComicsDb

Item {
    id: root
    readonly property bool narrowPortrait: !!(root.Window.window && root.Window.window.narrowPortrait === true)
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
    }
    property bool touchInput: Qt.platform.os === "android"

    // The retained Library tab keeps its filter state, but hidden worlds must not scan all three
    // Progress lanes or probe Downloads while the tab is not visible.
    property bool active: true
    property Flickable pageFlick: null
    readonly property bool pageFlow: pageFlick !== null
    readonly property rect menuViewport: {
        if (!root.touchInput || !root.pageFlick)
            return Qt.rect(0, 0, root.width, root.height)
        // The page can be taller than its clipped WorldPage scroll viewport.
        const origin = (root.pageFlick.contentY, root.y, root.pageFlick.mapToItem(root, 0, 0))
        const top = Math.max(0, origin.y)
        const bottom = Math.min(root.height, origin.y + root.pageFlick.height)
        return Qt.rect(0, top, root.width, Math.max(0, bottom - top))
    }
    readonly property real flowHeight: wallHost.y + wallHost.flowContentHeight + 18
    NumberAnimation {
        id: pageParkAnim
        target: root.pageFlick; property: "contentY"
        duration: 220; easing.type: Easing.OutCubic
    }
    function revealCell(index) {
        if (!pageFlow || index < 0) return
        var row = Math.floor(index / Math.max(1, wall.columnCount))
        var rowTop = wallHost.mapToItem(pageFlick.contentItem, 0, 0).y + row * wall.cellHeight
        var target = Math.max(0, Math.min(pageFlick.contentHeight - pageFlick.height,
                                          rowTop - 64 - 14))
        if (Math.abs(target - pageFlick.contentY) < 1) return
        pageParkAnim.stop()
        pageParkAnim.from = pageFlick.contentY
        pageParkAnim.to = target
        pageParkAnim.start()
    }

    property int collRev: (typeof Collection !== "undefined" ? Collection.revision : 0)
    property int progRev: (typeof Progress !== "undefined" ? Progress.revision : 0)
    property int dlRev: 0
    // Recheck external file availability when the app regains focus.
    property var allRows: computeRows(collRev, progRev, dlRev, active, Qt.application.state)

    // ── TB-005 toolbar state: filter chip + sort mode + search needle ──
    // Filter values: "" (All) | "inProgress" | "downloaded". Sort values: "lastRead"
    // (default) | "added" | "az". query is the search field text. visibleRows is the
    // filter+sort result the wall binds; it depends on allRows + filter + sort + query,
    // so naming each in the binding keeps the wall reactive to all of them.
    property string filter: ""
    property string sortMode: "lastRead"
    property string query: ""
    function setLibraryQuery(value) {
        searchField.text = value
        query = searchField.text
    }
    property var visibleRows: Api.sortRows(
        Api.applyFilters(allRows, { filter: root.filter, query: root.query }),
        root.sortMode)

    function refreshDownloadReadiness() { if (root.active) root.dlRev++ }

    Connections {
        target: typeof Downloads !== "undefined" ? Downloads : null
        function onFinished() { root.refreshDownloadReadiness() }
        function onRemoved() { root.refreshDownloadReadiness() }
        function onDownloadPathsChanged() { Qt.callLater(root.refreshDownloadReadiness) }
    }
    Connections {
        target: typeof Comics !== "undefined" ? Comics : null
        function onFinished() { root.refreshDownloadReadiness() }
        function onRemoved() { root.refreshDownloadReadiness() }
        function onDownloadPathsChanged() { Qt.callLater(root.refreshDownloadReadiness) }
    }
    Connections {
        target: typeof TankobanVolumes !== "undefined" ? TankobanVolumes : null
        function onFinished() { root.refreshDownloadReadiness() }
        function onRemoved() { root.refreshDownloadReadiness() }
        function onRecoveryReadyChanged() { root.refreshDownloadReadiness() }
    }

    signal detailRequested(var entry)
    signal resumeRequested(var record)
    // TB-005: the ⋮ menu's Remove action asks the owner (TankobanWorld) to drop the row's
    // entry from the Collection. The page never calls Collection.remove itself — same
    // separation as detailRequested/resumeRequested, and same as Theatre's LibraryPage.
    signal removeRequested(var entry)
    function handleCardTap(row) {
        if (!row) return
        if (row.resumeTarget)
            root.resumeRequested(row.resumeTarget)
        else
            root.detailRequested(row.entry)
    }

    Theme { id: theme }

    function resumeUnitReady(lane, id) {
        if (lane === "manga")
            return typeof Downloads !== "undefined" && Downloads.statusOf(id).state === "done"
        if (lane === "tankoban")
            return typeof TankobanVolumes !== "undefined" && TankobanVolumes.statusOf(id).state === "ready"
        return lane === "comic" && typeof Comics !== "undefined" && Comics.localPages(id).length > 0
    }

    function computeRows(cr, pr, dr, isActive, applicationState) {
        if (!isActive || typeof Collection === "undefined") return []
        var entries = Collection.items("tankoban")
        var mp = (typeof Progress !== "undefined") ? Progress.recent("manga", 0, true) : []
        var vp = (typeof Progress !== "undefined") ? Progress.recent("tankoban", 0, true) : []
        var cp = (typeof Progress !== "undefined") ? Progress.recent("comic", 0, true) : []

        // The curated ComicSeriesPage explicitly opens locg:<catalogue-id> as
        // gc:<catalogue-id>. A live GetComics tag or a GCD run has its own key.
        var aliases = Object.create(null)
        for (var i = 0; i < entries.length; i++) {
            var entry = entries[i]
            if (!entry) continue
            var id = String(entry.id || "")
            if (entry.type === "comic" && id.indexOf("locg:") === 0 && ComicsDb.series(id))
                aliases[id] = "gc:" + id.slice(5)
        }
        return Api.buildRows(entries, mp, vp, cp, root.resumeUnitReady, aliases)
    }

    // ── TB-005 menu state: the row the ⋮ menu is open for, plus its anchor coords in
    //    root space. The menu panel is a root-level child (not inside the wall) because
    //    the wall's clip:true would clip a popup rendered inside a delegate. ──
    property var menuRow: null
    property real menuX: 0
    property real menuY: 0
    property Item menuFocusReturn: null
    readonly property string menuRowId: menuRow ? String(menuRow.entry && menuRow.entry.id || "") : ""
    function openMenu(row, x, y, invoker) {
        menuRow = row; menuX = x; menuY = y; menuFocusReturn = invoker || wall
        Qt.callLater(function() { menuPanel.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeMenu(restoreFocus) {
        const target = menuFocusReturn
        menuFocusReturn = null; menuRow = null; menuX = 0; menuY = 0
        if (restoreFocus !== false && target)
            Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }
    // A flick can carry a pressed card outside either clipping viewport before a hold fires.
    function holdPointVisible(area, x, y) {
        if (!area || !area.visible || !area.enabled || !root.visible || !root.enabled)
            return false
        const wallPoint = area.mapToItem(wall, x, y)
        if (wallPoint.x < 0 || wallPoint.y < 0
                || wallPoint.x > wall.width || wallPoint.y > wall.height)
            return false
        if (root.pageFlick) {
            const flowPoint = area.mapToItem(root.pageFlick, x, y)
            if (flowPoint.x < 0 || flowPoint.y < 0
                    || flowPoint.x > root.pageFlick.width || flowPoint.y > root.pageFlick.height)
                return false
        }
        return true
    }
    function triggerMenuIndex(index) {
        if (index !== 0 || !menuRow) return
        removeRequested(menuRow.entry); closeMenu(true)
    }
    function toggleFilter(key) { filter = (key === "" || filter === key) ? "" : key }

    // ── toolbar: search field + 3 filter pills + 3 sort pills ──
    Item {
        id: toolbar
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        // Unwrapped width of a pill row, independent of how it is currently laid out.
        function rowWidth(row) {
            let total = -row.spacing
            for (const child of row.children)
                if (child.width > 0) total += child.width + row.spacing
            return total
        }
        readonly property real filtersWidth: rowWidth(filterRow)
        readonly property real sortsWidth: rowWidth(sortRow)
        readonly property real besideSearch: searchField.width + adaptive.libraryToolsGap
        readonly property bool wrapped: adaptive.androidHost
            && width < besideSearch + filtersWidth + adaptive.libraryToolsGap + sortsWidth
        // The filters drop under the search when they do not fit beside it.
        readonly property bool stacked: wrapped && width < besideSearch + filtersWidth
        readonly property real sortTop: searchField.height + adaptive.libraryToolsGap
            + (stacked ? filterRow.height + adaptive.libraryToolsGap : 0)
        height: root.narrowPortrait ? sortRow.y + sortRow.height
            : wrapped ? sortTop + sortRow.height : 44
        anchors.leftMargin: root.narrowPortrait ? 18 : Math.max(48, theme.margin)
        anchors.rightMargin: root.narrowPortrait ? 18 : Math.max(38, theme.margin - 10)
        anchors.topMargin: 8

        // search field (mirrors LibraryPage.qml's searchField shape)
        TextField {
            id: searchField
            anchors.left: parent.left
            y: root.narrowPortrait || toolbar.wrapped ? 0 : (toolbar.height - height) / 2
            width: root.narrowPortrait ? toolbar.width : 220
            height: adaptive.androidHost ? 44 : 38; leftPadding: 16; rightPadding: 16
            // The input grows on a touch host; the drawn field stays 38 high.
            topInset: adaptive.androidHost ? 3 : 0; bottomInset: topInset
            placeholderText: "Search your library"; placeholderTextColor: theme.inkDimmer
            color: theme.ink; selectionColor: theme.gold; selectedTextColor: "#111111"
            font.family: theme.ui; font.pixelSize: 14
            background: Rectangle {
                radius: 19; color: Qt.rgba(0.03, 0.04, 0.06, 0.62)
                border.width: 1; border.color: searchField.activeFocus ? theme.gold : theme.edge
            }
            onTextEdited: root.query = text
            Keys.onEscapePressed: { text = ""; root.query = "" }
        }

        // 3 filter pills: All / In Progress / Downloaded
        Flow {
            id: filterRow
            width: root.narrowPortrait || toolbar.stacked ? toolbar.width : undefined
            // Centred, except where a touch host's longer side would reach it.
            x: root.narrowPortrait || toolbar.stacked ? 0
                : toolbar.wrapped ? toolbar.besideSearch
                : !adaptive.androidHost ? (toolbar.width - width) / 2
                : Math.max(toolbar.besideSearch, Math.min((toolbar.width - width) / 2,
                      toolbar.width - toolbar.sortsWidth - adaptive.libraryToolsGap - width))
            y: root.narrowPortrait || toolbar.stacked
                ? searchField.y + searchField.height + adaptive.libraryToolsGap
                : ((toolbar.wrapped ? searchField.height : toolbar.height) - height) / 2
            spacing: 8
            Repeater {
                model: [
                    { label: "All", key: "" },
                    { label: "In Progress", key: "inProgress" },
                    { label: "Downloaded", key: "downloaded" }
                ]
                FilterPill {
                    label: modelData.label
                    active: root.filter === modelData.key
                    onPicked: root.toggleFilter(modelData.key)
                }
            }
        }

        // 3 sort pills: Last Read / Recently Added / A-Z
        Flow {
            id: sortRow
            width: root.narrowPortrait || (toolbar.wrapped && toolbar.sortsWidth > toolbar.width)
                ? toolbar.width : undefined
            anchors.right: parent.right
            y: root.narrowPortrait ? filterRow.y + filterRow.height + adaptive.libraryToolsGap
                : toolbar.wrapped ? toolbar.sortTop
                               : (toolbar.height - height) / 2
            spacing: 8
            Repeater {
                model: [
                    { label: "Last Read", key: "lastRead" },
                    { label: "Recently Added", key: "added" },
                    { label: "A-Z", key: "az" }
                ]
                FilterPill {
                    label: modelData.label
                    active: root.sortMode === modelData.key
                    onPicked: root.sortMode = modelData.key
                }
            }
        }
    }

    // ── the wall ──
    Item {
        id: wallHost
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: toolbar.bottom; anchors.topMargin: 14
        anchors.bottom: root.pageFlow ? undefined : parent.bottom
        anchors.bottomMargin: 18
        height: root.pageFlow ? flowContentHeight : implicitHeight
        readonly property real flowContentHeight: Math.max(420,
            Math.ceil(root.visibleRows.length / Math.max(1, wall.columnCount)) * wall.cellHeight)
        readonly property real visibleTop: {
            if (!root.pageFlow) return 0
            root.pageFlick.contentY; root.pageFlick.contentHeight; wallHost.y
            return root.pageFlick.contentY - wallHost.mapToItem(root.pageFlick.contentItem, 0, 0).y
        }
        readonly property real windowHeight: root.pageFlow
            ? Math.min(flowContentHeight, root.pageFlick.height) : height
        readonly property real windowTop: root.pageFlow
            ? Math.max(0, Math.min(visibleTop, flowContentHeight - windowHeight)) : 0
    GridView {
        id: wall
        objectName: "tankobanLibraryWall"
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: root.pageFlow ? undefined : parent.top
        anchors.bottom: root.pageFlow ? undefined : parent.bottom
        y: root.pageFlow ? wallHost.windowTop : 0
        height: root.pageFlow ? wallHost.windowHeight : parent.height
        anchors.leftMargin: Math.max(48, theme.margin); anchors.rightMargin: Math.max(38, theme.margin - 10)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        interactive: !root.pageFlow
        highlightFollowsCurrentItem: !root.pageFlow
        model: root.visibleRows
        readonly property int columnCount: Math.max(2, Math.floor(width / 178))
        cellWidth: Math.floor(width / columnCount)
        cellHeight: Math.floor((cellWidth - 16) * 1.5) + 56
        cacheBuffer: cellHeight * 2
        ScrollBar.vertical: HouseScrollBar { flick: wall; visible: !root.pageFlow }
        Binding {
            target: wall; property: "contentY"
            value: wall.originY + wallHost.windowTop
            when: root.pageFlow
            restoreMode: Binding.RestoreNone
        }
        // closing the menu on scroll stops a stale-positioned popup following a flick
        onContentYChanged: if (root.menuRow) root.closeMenu(false)
        onCurrentIndexChanged: if (root.pageFlow && activeFocus) root.revealCell(currentIndex)
        focusPolicy: root.visibleRows.length > 0 ? Qt.TabFocus : Qt.NoFocus
        Keys.onPressed: (event) => wallKeys.handle(event)
        KeyboardCollectionController {
            id: wallKeys; view: wall; orientation: "grid"; columns: Math.max(1, wall.columnCount)
            positionIndexFn: root.pageFlow ? root.revealCell : null
            count: root.visibleRows.length; contextEnabled: true
            onActivated: (index) => root.handleCardTap(root.visibleRows[index])
            onContextRequested: (index) => {
                const host = wall.currentItem
                if (!host) return
                const pt = host.mapToItem(root, host.width, 0)
                root.openMenu(host.modelData, pt.x, pt.y, wall)
            }
        }

        delegate: Item {
            id: host
            required property var modelData
            required property int index
            width: wall.cellWidth - 16; height: wall.cellHeight - 18
            CataloguePosterCard {
                id: card
                anchors.fill: parent
                item: ({ "title": host.modelData.entry.title || "", "cover": host.modelData.entry.cover || "" })
                badgeText: host.modelData.downloaded ? qsTr("Downloaded") : ""
                completed: host.modelData.state === "completed"
                progressFraction: host.modelData.state === "inProgress" ? host.modelData.progress : 0
                keyboardFocused: wall.activeFocus && wall.currentIndex === host.index
                onActivated: root.handleCardTap(host.modelData)
            }
            // Reuse the existing tap/menu actions; the owning Flickable may steal any drag.
            MouseArea {
                id: cardHold
                objectName: "tankobanLibraryCardTouch_" + String(host.modelData.entry.id)
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                enabled: root.touchInput
                pressAndHoldInterval: 500
                property bool holdMenuFired: false
                property bool touchPress: false
                property bool pressCanceled: false
                function cancelTouchPress() {
                    holdMenuFired = false
                    touchPress = false
                    pressCanceled = true
                }
                onPressed: (mouse) => {
                    holdMenuFired = false
                    pressCanceled = false
                    // Qt reconstructs the hold event; its source is not the original press source.
                    touchPress = mouse.source !== Qt.MouseEventNotSynthesized
                }
                onPressAndHold: (mouse) => {
                    if (!cardHold.touchPress || cardHold.pressCanceled) {
                        mouse.accepted = false
                        return
                    }
                    if (!root.holdPointVisible(cardHold, mouse.x, mouse.y)) {
                        cardHold.cancelTouchPress()
                        mouse.accepted = false
                        return
                    }
                    cardHold.holdMenuFired = true
                    wall.currentIndex = host.index
                    wall.forceActiveFocus(Qt.MouseFocusReason)
                    // The held card is already visible; keyboard parking would close its menu.
                    pageParkAnim.stop()
                    const anchor = cardHold.mapToItem(root, mouse.x, mouse.y)
                    root.openMenu(host.modelData, anchor.x, anchor.y, wall)
                }
                onCanceled: cancelTouchPress()
                onEnabledChanged: if (!enabled) cancelTouchPress()
                onVisibleChanged: if (!visible) cancelTouchPress()
                onClicked: {
                    if (cardHold.pressCanceled) return
                    if (cardHold.holdMenuFired) { cardHold.holdMenuFired = false; return }
                    root.handleCardTap(host.modelData)
                }
            }
            // ⋮ hover button — top-right of the card. Mirrors LibraryPage.qml's dots
            // button; the menu panel lives at root level (wall.clip would clip it here).
            Rectangle {
                id: dots
                anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                width: 26; height: 26; radius: 8; color: Qt.rgba(0.04, 0.04, 0.075, 0.82)
                border.width: 1
                border.color: root.menuRowId === String(modelData.entry.id || "") ? theme.gold : theme.edge
                visible: card.effectiveHovered || root.menuRowId === String(modelData.entry.id || "")
                Text { anchors.centerIn: parent; text: "⋮"; color: theme.ink; font.pixelSize: 15 }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        wall.currentIndex = host.index
                        wall.forceActiveFocus(Qt.MouseFocusReason)
                        var pt = dots.mapToItem(root, dots.width, dots.height)
                        root.openMenu(host.modelData, pt.x, pt.y, wall)
                    }
                }
            }
        }
    }
    ScrollGlide { flick: root.pageFlow ? null : wall }

    // ── empty states ──
    // TB-001: empty Collection ("Your library is empty"). TB-005 adds the no-match state
    // (Collection non-empty but the filter/search narrowed the wall to nothing) — same
    // Column, branch on whether allRows itself is empty.
    Column {
        anchors.centerIn: wall; spacing: 12
        visible: root.visibleRows.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.allRows.length === 0 ? "Your library is empty" : "No matches"
            color: theme.ink; font.family: theme.display; font.pixelSize: 30
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.allRows.length === 0
                ? "Save a manga or comic series — it lands here."
                : "Try a different filter or search."
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
        }
    }
    }

    // ── TB-005 ⋮ menu panel (root-level so wall.clip doesn't clip it) ──
    // A click-swallower behind the panel closes it on outside click. The single action is
    // Remove from Library, which emits removeRequested(entry) — the owner (TankobanWorld)
    // does the actual Collection.remove. Same shape as Theatre's LibraryPage menu.
    Item {
        id: menuLayer
        anchors.fill: parent
        visible: root.menuRow !== null
        MouseArea {
            anchors.fill: parent
            onClicked: root.closeMenu(true)      // outside click swallows + closes
        }
        Rectangle {
            id: menuPanel
            objectName: "tankobanLibraryMenuPanel"
            width: 200
            implicitHeight: menuColumn.implicitHeight + 12
            height: implicitHeight
            x: Math.max(8, Math.min(root.menuX - width, root.width - width - 8))
            y: Math.max(root.menuViewport.y + 8,
                        Math.min(root.menuY, root.menuViewport.y + root.menuViewport.height - height - 8))
            radius: 12
            color: Qt.rgba(0.06, 0.07, 0.10, 0.97)
            border.width: 1; border.color: theme.edge
            visible: root.menuRow !== null
            focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    root.triggerMenuIndex(0); event.accepted = true; return
                }
                if (event.key === Qt.Key_Escape) { root.closeMenu(true); event.accepted = true; return }
                if (event.key === Qt.Key_Tab) { event.accepted = true }
            }
            Column {
                id: menuColumn
                anchors.fill: parent; anchors.margins: 6; spacing: 2
                MenuRow {
                    label: "Remove from Library"; warn: true
                    onClicked: root.triggerMenuIndex(0)
                }
            }
        }
    }

    // ── inline components (house style: copy-pasted per page, no shared file) ──
    // FilterPill mirrors LibraryPage.qml's FilterPill inline component verbatim.
    component FilterPill: Item {
        id: pill
        property string label: ""
        property bool active: false
        signal picked()
        implicitWidth: Math.max(adaptive.androidHost ? 44 : 0, pillText.implicitWidth + 30)
        height: adaptive.androidHost ? 44 : 34
        Rectangle {
            id: face
            anchors.centerIn: parent; width: parent.width; height: 34; radius: 14
            color: pill.active ? theme.gold : (pillHover.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
            border.width: pill.active ? 0 : 1; border.color: Qt.rgba(1, 1, 1, 0.14)
            Behavior on color { ColorAnimation { duration: 130 } }
            Text {
                id: pillText; anchors.centerIn: parent; text: pill.label
                color: pill.active ? "#17120a" : theme.ink
                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
            }
        }
        HoverHandler { id: pillHover }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: pill.picked() }
        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: pill.label; focusRadius: face.radius
            onTriggered: pill.picked() }
    }

    // MenuRow mirrors LibraryPage.qml's MenuItem inline component shape.
    component MenuRow: Item {
        property string label: ""
        property bool warn: false
        signal clicked()
        width: menuPanel.width - 12; height: adaptive.androidHost ? 44 : 38
        Rectangle {
            anchors.fill: parent; radius: 8
            color: rowHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
            Text {
                anchors.centerIn: parent; text: label
                color: warn ? "#d9534f" : theme.ink
                font.family: theme.ui; font.pixelSize: 14
            }
            HoverHandler { id: rowHover }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }
}
