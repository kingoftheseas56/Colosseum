pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Flickable {
    id: home
    objectName: "vaultHomeView"
    property var heroRows: []
    property var continueRows: []
    property var kindRows: ({})
    property bool scanActive: false
    property Component footer: null
    signal activated(var row)
    signal playRequested(var row)
    signal resumeRequested(var row)
    signal detailsRequested(var row)
    signal hideRequested(var row)
    signal showKind(string kind)
    signal artworkDemand(var keys)
    Theme { id: theme }
    contentWidth: width; contentHeight: body.height + 96
    clip: true; boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: HouseScrollBar { flick: home }
    readonly property var shelfKinds: [
        {kind: "movie", title: qsTr("Movies")}, {kind: "show", title: qsTr("Shows")},
        {kind: "book", title: qsTr("Books")},
        {kind: "audiobooks", title: qsTr("Audiobooks")}, {kind: "audio", title: qsTr("Audio")}
    ]
    property var mountedKinds: ({})
    property var pendingHeroNavigation: null
    function mountShelves() {
        if (!shelfOrder) return
        for (const shelf of shelfKinds) {
            if (!mountedKinds[shelf.kind] && (kindRows[shelf.kind] || []).length) {
                mountedKinds[shelf.kind] = true
                shelfOrder.append(shelf)
            }
        }
        scheduleArtworkDemand()
    }
    onKindRowsChanged: mountShelves()
    Component.onCompleted: mountShelves()
    ListModel { id: shelfOrder }

    function captureNavigation() {
        const shelfStates = {}
        for (let i = 0; i < shelves.count; ++i) {
            const shelf = shelves.itemAt(i)
            if (shelf) shelfStates[shelf.kind] = shelf.captureNavigation()
        }
        return {y: contentY - originY, heroKey: billboard.row.seriesKey || billboard.row.id,
                heroFocused: billboard.activeFocus, continueShelf: continueShelf.captureNavigation(), shelves: shelfStates}
    }
    function restoreNavigation(state, takeFocus) {
        if (state) {
            pendingHeroNavigation = state.heroKey ? {key: state.heroKey, focus: takeFocus && state.heroFocused} : null
            restoreHeroNavigation()
            continueShelf.restoreNavigation(state.continueShelf, takeFocus)
            for (let i = 0; i < shelves.count; ++i) {
                const shelf = shelves.itemAt(i)
                if (shelf && state.shelves[shelf.kind]) shelf.restoreNavigation(state.shelves[shelf.kind], takeFocus)
            }
        }
        contentY = originY + (state ? state.y : 0)
        returnToBounds()
    }
    function restoreHeroNavigation() {
        if (!pendingHeroNavigation) return
        const hero = billboard.rows.findIndex(row => (row.seriesKey || row.id) === pendingHeroNavigation.key)
        if (hero < 0) return
        const takeFocus = pendingHeroNavigation.focus
        pendingHeroNavigation = null
        billboard.currentIndex = hero
        if (takeFocus && billboard.visible) billboard.forceActiveFocus()
    }

    function scheduleArtworkDemand() {
        if (visible && demandTimer) demandTimer.start()
    }
    onContentYChanged: scheduleArtworkDemand()
    onHeightChanged: scheduleArtworkDemand()
    onVisibleChanged: scheduleArtworkDemand()
    onHeroRowsChanged: scheduleArtworkDemand()
    Timer {
        id: demandTimer
        interval: 100
        onTriggered: {
            if (!home.visible) return
            const top = home.contentY
            const bottom = top + home.height
            const keys = new Set()
            function priority(row) {
                if (row && row.seriesKey && (row.kind === "book" || row.kind === "movie" || row.kind === "show"))
                    keys.add(row.seriesKey)
            }
            if (home.scanActive && !(home.kindRows.movie || []).length) {
                // A movie waiting for a poster cannot be requested by a visible shelf tile yet.
                const movies = home.heroRows.filter(row => row.kind === "movie" && !row.offline)
                priority(movies.find(row => row.identity && row.identity.identityId) || movies[0])
            }
            if (billboard.visible && billboard.y < bottom && billboard.y + billboard.height > top)
                priority(billboard.row)
            if (continueShelf.visible && continueShelf.y < bottom && continueShelf.y + continueShelf.height > top)
                continueShelf.visibleRows().forEach(priority)
            for (let index = 0; index < shelves.count; ++index) {
                const shelf = shelves.itemAt(index) as VaultLibraryShelf
                if (shelf && shelf.visible && shelf.y < bottom && shelf.y + shelf.height > top)
                    shelf.visibleRows().forEach(priority)
            }
            if (keys.size) home.artworkDemand(Array.from(keys))
        }
    }
    function focusShelf(index) {
        let target = index < 0 ? continueShelf : (shelves.itemAt(index) as VaultLibraryShelf)
        if (index >= 0) {
            while (target && !target.visible && ++index < shelves.count) target = shelves.itemAt(index) as VaultLibraryShelf
        }
        if (target && target.visible) {             target.focusFirst();
             home.contentY = Math.max(0, Math.min(target.y - 30, home.contentHeight - home.height)) }
    }
    Column {
        id: body; width: home.width; spacing: 28
        VaultBillboard {
            id: billboard
            objectName: "vaultHomeBillboard"
            width: parent.width; candidates: home.heroRows; height: visible ? 308 : 0
            prepareArt: home.visible
            autoAdvance: !home.scanActive || billboard.movieAtNextAdvance
            onRowsChanged: if (home.pendingHeroNavigation) Qt.callLater(home.restoreHeroNavigation)
            onCurrentIndexChanged: home.scheduleArtworkDemand()
            onActivated: row => home.playRequested(row)
            onDetailsRequested: row => home.detailsRequested(row)
            onMoveDown: home.continueRows.length ? home.focusShelf(-1) : home.focusShelf(0)
        }
        VaultLibraryShelf {
            id: continueShelf; width: parent.width; title: "Continue"; rows: home.continueRows; continueShelf: true; visible: rows.length > 0
            stableRows: true
            onViewportChanged: home.scheduleArtworkDemand()
            onActivated: row => home.resumeRequested(row)
            onMoveDown: home.focusShelf(0)
        }
        Repeater {
            id: shelves
            model: shelfOrder
            delegate: VaultLibraryShelf {
                required property int index
                required title
                required kind
                width: body.width
                stableRows: kind === "book" || kind === "movie" || kind === "show"
                rows: home.kindRows[kind] || []; visible: rows.length > 0
                onViewportChanged: home.scheduleArtworkDemand()
                onActivated: row => home.activated(row)
                onHideRequested: row => home.hideRequested(row)
                onShowKind: kind => home.showKind(kind)
                onMoveUp: { let n = index - 1; while (n >= 0 && !shelves.itemAt(n).visible) --n; home.focusShelf(n) }
                onMoveDown: { let n = index + 1; while (n < shelves.count && !shelves.itemAt(n).visible) ++n; home.focusShelf(n) }
            }
        }
        Loader { width: parent.width; sourceComponent: home.footer }
    }
}
