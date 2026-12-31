pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: shelf
    property string title: ""
    property string kind: ""
    property var titleScans: ({})
    property var rows: []
    property bool continueShelf: false
    property bool showSeeAll: !continueShelf
    property bool preserveEmptyHeading: false
    property bool stableRows: false
    property var previousRows: []
    property bool hideAllowed: true
    property bool dimmed: false
    readonly property bool touchLayout: (Qt.platform.os === "android" || shelf.Window.window?.androidHost === true)
        && shelf.Window.window?.televisionMode !== true
    readonly property real headerGrowth: touchLayout && showSeeAll ? 8 : 0
    signal activated(var row)
    signal hideRequested(var row)
    signal showKind(string kind)
    signal moveUp()
    signal moveDown()
    signal viewportChanged()
    function focusFirst() { rail.forceActiveFocus(); rail.currentIndex = Math.max(0, rail.currentIndex) }
    function captureNavigation() {
        const row = rows[rail.currentIndex]
        return {x: rail.contentX - rail.originX, index: rail.currentIndex,
                key: row ? row.seriesKey || row.id : "", focused: activeFocus}
    }
    function restoreNavigation(state, takeFocus) {
        const selected = state.key ? rows.findIndex(row => (row.seriesKey || row.id) === state.key) : -1
        rail.currentIndex = selected >= 0 ? selected : Math.min(state.index, rail.count - 1)
        rail.forceLayout()
        rail.contentX = rail.originX + state.x
        rail.returnToBounds()
        if (takeFocus && state.focused && visible) focusFirst()
    }
    readonly property real rowStride: (continueShelf ? 244 : theme.vaultPosterWidth) + theme.vaultGap
    function visibleRows() {
        if (rail.width <= 0) return []
        const first = Math.max(0, Math.floor((rail.contentX - rail.originX) / rowStride))
        return rows.slice(first, first + Math.ceil(rail.width / rowStride) + 1)
    }
    function syncRows() {
        if (!stableRows || !rail || !slots) return
        const selected = previousRows[rail.currentIndex]
        const priorOffset = Math.max(0, rail.contentX - rail.originX)
        const first = Math.floor(priorOffset / rowStride)
        const anchor = previousRows[first]
        if (slots.count > rows.length) slots.remove(rows.length, slots.count - rows.length)
        while (slots.count < rows.length) slots.append({})
        function locate(row) {
            return row ? rows.findIndex(candidate => (candidate.seriesKey || candidate.id) === (row.seriesKey || row.id)) : -1
        }
        const selectedIndex = locate(selected), anchorIndex = locate(anchor)
        if (selectedIndex >= 0 && selectedIndex !== rail.currentIndex) rail.currentIndex = selectedIndex
        if (anchorIndex >= 0 && anchorIndex !== first) {
            rail.forceLayout()
            rail.contentX = rail.originX + Math.max(0, Math.min(rail.contentWidth - rail.width,
                priorOffset + (anchorIndex - first) * rowStride))
        }
        previousRows = rows
    }
    ListModel { id: slots }
    onRowsChanged: syncRows()
    onStableRowsChanged: syncRows()
    Component.onCompleted: syncRows()
    implicitHeight: rows.length ? (continueShelf ? 232 : theme.vaultPosterWidth * 1.5 + 108) + headerGrowth
        : (preserveEmptyHeading ? Math.max(40 + headerGrowth, heading.implicitHeight) : 0)
    height: implicitHeight
    Theme { id: theme }
    Text { id: titleText; y: shelf.headerGrowth ? (seeAllFace.height - height) / 2 : 0; text: shelf.title; color: theme.ink; font.family: theme.display; font.pixelSize: 24
        width: shelf.headerGrowth ? Math.min(implicitWidth, Math.max(0, shelf.width - seeAllFace.width - countText.implicitWidth - 20)) : implicitWidth
        elide: Text.ElideRight }
    Text { id: countText; x: titleText.width + 12; y: titleText.y + 10; text: String(shelf.rows.length); visible: !shelf.continueShelf; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12 }
    Text { id: heading; text: shelf.title; visible: false; font.family: theme.display; font.pixelSize: 24 }
    Rectangle {
        id: seeAllFace
        visible: shelf.showSeeAll; anchors.right: parent.right; width: 88; height: shelf.touchLayout ? 44 : 30; radius: 8
        color: seeAll.interactionActive ? theme.vaultSurfaceHi : "transparent"
        Text { anchors.centerIn: parent; text: "See all ›"; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
        KeyboardAction { id: seeAll; anchors.fill: parent; accessibleName: "See all " + shelf.title; onTriggered: shelf.showKind(shelf.kind) }
    }
    ListView {
        id: rail
        objectName: "vaultShelfRail_" + shelf.kind
        y: 40 + shelf.headerGrowth; width: parent.width; height: Math.max(0, parent.height - y)
        visible: shelf.rows.length > 0
        clip: true; orientation: ListView.Horizontal; spacing: theme.vaultGap
        model: shelf.stableRows ? slots : shelf.rows
        boundsBehavior: Flickable.StopAtBounds
        onContentXChanged: shelf.viewportChanged()
        onWidthChanged: shelf.viewportChanged()
        keyNavigationEnabled: true
        Keys.onPressed: event => {
            const tv = shelf.Window.window?.televisionMode === true
            if (tv && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) return
            if (event.key === Qt.Key_Up) { shelf.moveUp(); event.accepted = true }
            else if (event.key === Qt.Key_Down) { shelf.moveDown(); event.accepted = true }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || (tv && event.key === Qt.Key_Select)) {
                if ((!tv || !event.isAutoRepeat) && currentIndex >= 0 && currentIndex < shelf.rows.length) shelf.activated(shelf.rows[currentIndex])
                event.accepted = true
            }
        }
        delegate: Loader {
            id: delegateLoader
            required property int index
            width: shelf.continueShelf ? 244 : theme.vaultPosterWidth
            height: rail.height
            sourceComponent: shelf.continueShelf ? continueComponent : posterComponent
            Component {
                id: posterComponent
                VaultLibraryPosterCard {
                    width: parent.width; row: shelf.rows[delegateLoader.index] || ({})
                    titleScans: shelf.titleScans
                    hideAllowed: shelf.hideAllowed
                    dimmed: shelf.dimmed || row.dimmed === true || row.offline === true
                    keyboardFocused: rail.activeFocus && rail.currentIndex === delegateLoader.index || activeFocus
                    onActivated: row => { rail.currentIndex = delegateLoader.index; shelf.activated(row) }
                    onHideRequested: row => shelf.hideRequested(row)
                }
            }
            Component {
                id: continueComponent
                VaultContinueCard {
                    row: shelf.rows[delegateLoader.index] || ({})
                    keyboardFocused: rail.activeFocus && rail.currentIndex === delegateLoader.index || activeFocus
                    onActivated: row => { rail.currentIndex = delegateLoader.index; shelf.activated(row) }
                }
            }
        }
    }
}
