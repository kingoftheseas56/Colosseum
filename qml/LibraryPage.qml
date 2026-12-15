// LibraryPage — shared Theatre and Vinyl library. The "Shelf Ledger" design
// (agents/colosseum-library-tab-mock.html, approved by Hemanth): the ledger leads (every
// fragment IS a filter), the quiet bar (sort / type / airing pills), and a life-marked
// poster wall with a floating ⋮ menu. Theatre uses LibraryApi. Vinyl supplies its own
// projected entries and artwork through VinylLibraryTab. Context properties (Collection/Progress/LocalDownloads) are typeof-
// guarded so it constructs offscreen for the harness.
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window
import "LibraryApi.js" as Api
import "CollectionBackfill.js" as CB

Item {
    id: root
    // Vinyl supplies its own collection, actions and square delegate. Theatre
    // keeps its existing video model and menu without importing music types.
    property var musicLibrary: null
    readonly property bool music: musicLibrary !== null
    readonly property real libraryInset: music && width < 760 ? 12 : Math.max(64, theme.margin)
    readonly property string controlPrefix: music ? "vinylLibrary" : "theatreLibrary"
    function layoutWall() { wall.forceLayout() }
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
    }
    property bool touchInput: Qt.platform.os === "android"

    // Retained Theatre worlds keep this page instance for filter/scroll state, but the saved
    // library model is only needed while its tab is active. A hidden page therefore keeps its
    // shell state without synchronously scanning Collection/Progress/LocalDownloads.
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

    // ── page state (the ledger + quiet bar drive these) ──
    property string sortMode: music ? "recent" : "lastWatched"   // lastWatched | added | az | year
    property string typeFilter: ""            // "" | movie | series
    property string airingFilter: ""          // "" | ongoing | ended
    property string stateFilter: ""           // "" | inProgress | unwatched | watched | newEpisodes | downloaded
    property string query: ""
    function setLibraryQuery(value) {
        searchField.text = value
        query = searchField.text
    }

    // ── reactive data (recompute on Collection / Progress change) ──
    property int collRev: !music && typeof Collection !== "undefined" ? Collection.revision : 0
    property int progRev: !music && typeof Progress !== "undefined" ? Progress.revision : 0
    property var allRows: music ? (active ? musicLibrary.entries : []) : computeRows(collRev, progRev, active)
    property var counts: music ? musicLibrary.totals : Api.ledgerCounts(allRows)
    property var visibleRows: music
        ? musicLibrary.filterEntries(allRows, stateFilter, typeFilter, query, sortMode)
        : Api.sortRows(
        Api.applyFilters(allRows, { stateFilter: stateFilter, typeFilter: typeFilter,
                                    airingFilter: airingFilter, query: query }),
        sortMode)

    onSortModeChanged: if (wallKeys) wallKeys.invalidateLane()
    onTypeFilterChanged: if (wallKeys) wallKeys.invalidateLane()
    onAiringFilterChanged: if (wallKeys) wallKeys.invalidateLane()
    onStateFilterChanged: if (wallKeys) wallKeys.invalidateLane()
    onQueryChanged: if (wallKeys) wallKeys.invalidateLane()

    // ── the floating ⋮ menu (rendered at root level; the wall GridView clips) ──
    property var menuRow: null
    property string menuRowId: ""
    property real menuX: 0
    property real menuY: 0
    property Item menuFocusReturn: null

    // card menu → owning surface (spec §4.2)
    signal resumeRequested(var entry)
    signal detailRequested(var entry)
    signal dismissRequested(var entry)
    signal markWatchedRequested(var entry, bool watched)
    signal removeRequested(var entry)

    Theme { id: theme }

    function computeRows(cr, pr, isActive) {
        if (!isActive || typeof Collection === "undefined" || typeof Progress === "undefined") return []
        var entries = Collection.items("theatre")
        var plist = Progress.recent("video", 0, true)
        return Api.buildRows(entries, plist,
            function (id) {
                return ({ mark: Progress.watchedMark(id),
                          manual: Progress.watchedMarkIsManual(id),
                          actionAt: Progress.watchedMarkActionAt(id) })
            },
            function (entry) {
                if (!entry || entry.type === "series") return false
                if (typeof ProfileHistory === "undefined" || !ProfileHistory) return false
                return ProfileHistory.get("movie", String(entry.id))
            },
            downloadedIds(), Date.now())
    }

    // Collection ids with >=1 episode/movie on disk, via CollectionBackfill's id mapping.
    function downloadedIds() {
        if (typeof LocalDownloads === "undefined") return []
        var out = []
        var series = LocalDownloads.series("theatre") || []
        for (var i = 0; i < series.length; i++) {
            var s = series[i]
            var items = LocalDownloads.items("theatre", s.key)
            var e = CB.entryForTheatreSeries(s, items)
            if (e && e.id) out.push(String(e.id))
        }
        return out
    }

    function wallIdentityAt(index) {
        var row = root.visibleRows[index]
        if (music) return row ? row.identity : ""
        return row && row.entry && row.entry.id !== undefined
            ? String(row.entry.id) : ""
    }

    function wallIndexForIdentity(identity) {
        var wanted = String(identity || "")
        for (var i = 0; i < root.visibleRows.length; ++i) {
            if (root.wallIdentityAt(i) === wanted)
                return i
        }
        return -1
    }

    function toggleStateFilter(key) {
        stateFilter = (key === "" || stateFilter === key) ? "" : key
    }
    function openMenu(row, x, y, invoker) {
        if (menuRowId === row.entry.id) { closeMenu(true); return }
        menuRow = row; menuRowId = row.entry.id; menuX = x; menuY = y
        menuFocusReturn = invoker || wall; menuPanel.currentIndex = 0
        Qt.callLater(function() { menuPanel.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeMenu(restoreFocus) {
        const target = menuFocusReturn
        menuFocusReturn = null; menuRow = null; menuRowId = ""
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
    function cap(s) { return s ? s.charAt(0).toUpperCase() + s.slice(1) : "" }
    function menuActions() {
        var out = ["resume", "detail"]
        if (menuRow && menuRow.progress > 0) out.push("dismiss")
        out.push("watch"); out.push("remove")
        return out
    }
    function menuActionIndex(action) { return menuActions().indexOf(action) }
    function triggerMenuAction(action) {
        if (!menuRow) return
        if (action === "dismiss" || action === "remove") {
            const entry = menuRow.entry
            const invoker = menuFocusReturn
            closeMenu(false)
            if (invoker && invoker.visible && invoker.enabled)
                invoker.forceActiveFocus(Qt.PopupFocusReason)
            if (action === "dismiss") dismissRequested(entry)
            else removeRequested(entry)
            return
        }
        if (action === "resume") resumeRequested(menuRow.entry)
        else if (action === "detail") detailRequested(menuRow.entry)
        else if (action === "watch") markWatchedRequested(menuRow.entry, menuRow.state !== "watched")
        closeMenu(true)
    }
    function triggerMenuIndex(index) { const a = menuActions(); if (index >= 0 && index < a.length) triggerMenuAction(a[index]) }

    // one tinted Lucide glyph (mirrors PlayerIcon's Image+MultiEffect technique)
    component Glyph: Item {
        property string file: ""
        property color ink: theme.inkDim
        Image {
            id: g; anchors.fill: parent
            source: Qt.resolvedUrl("../assets/icons/lucide/" + parent.file + ".svg")
            sourceSize.width: Math.max(2, Math.round(width * 2))
            sourceSize.height: Math.max(2, Math.round(height * 2))
            fillMode: Image.PreserveAspectFit; smooth: true; cache: true; visible: false
        }
        MultiEffect { anchors.fill: g; source: g; colorization: 1.0; colorizationColor: parent.ink }
    }

    // ── header: the shelf ledger leads (the active "Library" tab already names it) + search ──
    Item {
        id: header
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.leftMargin: root.libraryInset; anchors.rightMargin: root.libraryInset
        readonly property bool stacked: root.music && width < 870
        height: stacked ? ledger.implicitHeight + 70
                        : root.music ? Math.max(76, ledger.implicitHeight + 20) : 76
        z: 20

        // THE SHELF LEDGER — every fragment is the filter itself (gold + underline when active)
        Flow {
            id: ledger
            width: header.stacked ? header.width : Math.max(0, searchField.x - 24)
            y: header.stacked ? 8 : (header.height - height) / 2
            spacing: 7
            Repeater {
                model: root.music ? root.musicLibrary.categories : [
                    {key:"", field:"saved", label:"saved"}, {key:"inProgress", label:"in progress"},
                    {key:"unwatched", label:"unwatched"}, {key:"watched", label:"watched"},
                    {key:"newEpisodes", label:"new episodes"}, {key:"downloaded", label:"downloaded"}
                ]
                delegate: Row {
                    required property var modelData
                    required property int index
                    spacing: 7
                    LedgerDot { visible: parent.index > 0 }
                    LedgerFrag {
                        objectName: root.controlPrefix + "State_" + (parent.modelData.key || "all")
                        label: root.music && !fragKey && value === 1 ? qsTr("item") : parent.modelData.label
                        value: root.counts[parent.modelData.field || parent.modelData.key] || 0
                        fragKey: parent.modelData.key
                    }
                }
            }
        }
        Loader {
            id: headerAction
            anchors.right: parent.right
            anchors.verticalCenter: searchField.verticalCenter
            sourceComponent: root.music ? root.musicLibrary.headerAction : null
        }
        TextField {
            id: searchField
            objectName: root.controlPrefix + "Search"
            anchors.right: parent.right
            anchors.rightMargin: root.music ? headerAction.width + 10 : 0
            y: header.stacked ? header.height - height - 10 : (header.height - height) / 2
            width: header.stacked ? Math.max(0, header.width - anchors.rightMargin) : 250; height: 38; leftPadding: 16; rightPadding: 16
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
    }

    // ledger fragment: bold number + label, gold+underline when its filter is active
    component LedgerFrag: Item {
        property string label: ""
        property int value: 0
        property string fragKey: ""
        readonly property bool active: fragKey === "" ? root.stateFilter === "" : root.stateFilter === fragKey
        implicitWidth: fragRow.implicitWidth
        implicitHeight: 22
        Row {
            id: fragRow; anchors.verticalCenter: parent.verticalCenter; spacing: 0
            Text {
                text: parent.parent.value; color: parent.parent.active ? theme.gold : theme.ink
                font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
            }
            Text {
                text: " " + parent.parent.label
                color: parent.parent.active ? theme.gold : theme.inkDim
                font.family: theme.ui; font.pixelSize: 14
            }
        }
        Rectangle {
            anchors.left: fragRow.left; anchors.right: fragRow.right
            anchors.top: fragRow.bottom; anchors.topMargin: 1
            height: 1; visible: parent.active || fragHover.hovered
            color: parent.active ? theme.gold : theme.inkDimmer
        }
        HoverHandler { id: fragHover }
        MouseArea {
            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: root.toggleStateFilter(parent.fragKey)
        }
        KeyboardAction { anchors.fill: parent; pointerEnabled: false
            accessibleName: parent.label; focusRadius: 4; onTriggered: root.toggleStateFilter(parent.fragKey) }
    }
    component LedgerDot: Item {
        implicitWidth: 12; implicitHeight: 22
        Rectangle { anchors.centerIn: parent; width: 3; height: 3; radius: 1.5; color: theme.inkDimmer }
    }

    // ── the quiet filter bar: sorts | type | airing ──
    Item {
        id: filterBar
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: header.bottom
        height: root.music ? Math.max(54, filters.implicitHeight + 20)
                : adaptive.androidHost ? Math.max(54, filters.implicitHeight + 2 * adaptive.libraryFilterInset) : 54
        z: 19

        component FilterPill: Rectangle {
            property string label: ""
            property bool active: false
            signal picked()
            implicitWidth: pillText.implicitWidth + 30; height: 34; radius: 14
            color: active ? theme.gold : (pillHover.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent")
            border.width: active ? 0 : 1; border.color: Qt.rgba(1, 1, 1, 0.14)
            Behavior on color { ColorAnimation { duration: 130 } }
            Text {
                id: pillText; anchors.centerIn: parent; text: parent.label
                color: parent.active ? "#17120a" : theme.ink
                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
            }
            HoverHandler { id: pillHover }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.picked() }
            KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: parent.label; focusRadius: parent.radius
                onTriggered: parent.picked() }
        }

        Flow {
            id: filters
            anchors.left: parent.left; anchors.leftMargin: root.libraryInset
            anchors.verticalCenter: parent.verticalCenter; spacing: 8
            readonly property real rowWidth: {
                let total = 0
                let count = 0
                for (const child of children) {
                    if (!child.visible || child.width <= 0 || child.height <= 0) continue
                    total += child.width
                    count++
                }
                return total + Math.max(0, count - 1) * spacing
            }
            width: root.music || adaptive.androidHost ? Math.max(0, parent.width - 2 * root.libraryInset)
                                        : Math.max(parent.width, rowWidth)

            Repeater {
                model: root.music ? root.musicLibrary.sorts : [ { key: "lastWatched", label: "Last watched" }, { key: "added", label: "Recently added" },
                         { key: "az", label: "A–Z" }, { key: "year", label: "Year" } ]
                delegate: FilterPill {
                    required property var modelData
                    objectName: root.controlPrefix + "Sort_" + modelData.key
                    label: modelData.label; active: root.sortMode === modelData.key
                    onPicked: root.sortMode = modelData.key
                }
            }
            Item {
                width: 1; height: 34
                Rectangle { width: 1; height: 22; anchors.centerIn: parent; color: theme.edge }
            }
            Repeater {
                model: root.music ? root.musicLibrary.types : [ { key: "", label: "All" }, { key: "movie", label: "Movies" }, { key: "series", label: "Series" } ]
                delegate: FilterPill {
                    required property var modelData
                    objectName: root.controlPrefix + "Type_" + (modelData.key || "all")
                    label: modelData.label; active: root.typeFilter === modelData.key
                    onPicked: root.typeFilter = modelData.key
                }
            }
            Item {
                visible: !root.music
                width: 1; height: 34
                Rectangle { width: 1; height: 22; anchors.centerIn: parent; color: theme.edge }
            }
            Repeater {
                model: root.music ? [] : [ { key: "", label: "All" }, { key: "ongoing", label: "Ongoing" }, { key: "ended", label: "Ended" } ]
                delegate: FilterPill {
                    required property var modelData
                    label: modelData.label; active: root.airingFilter === modelData.key
                    onPicked: root.airingFilter = modelData.key
                }
            }
        }
    }

    Loader {
        id: jobs
        anchors.top: filterBar.bottom
        x: root.libraryInset
        width: Math.max(0, root.width - 2 * x)
        sourceComponent: root.music ? root.musicLibrary.downloadPanel : null
    }

    // ── the wall ──
    Item {
        id: wallHost
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: jobs.bottom; anchors.topMargin: 22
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
        objectName: root.controlPrefix + "Wall"
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: root.pageFlow ? undefined : parent.top
        anchors.bottom: root.pageFlow ? undefined : parent.bottom
        y: root.pageFlow ? wallHost.windowTop : 0
        height: root.pageFlow ? wallHost.windowHeight : parent.height
        anchors.leftMargin: root.music ? root.libraryInset : Math.max(48, theme.margin)
        anchors.rightMargin: root.music ? root.libraryInset : Math.max(38, theme.margin - 10)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        interactive: !root.pageFlow
        highlightFollowsCurrentItem: !root.pageFlow
        model: root.visibleRows
        // fixed gallery poster size (148×222) matches ContinueTile / discover shelves — the
        // deliberate, consistent card size that reads as one family with the rest of the app.
        readonly property int posterW: root.music ? Math.max(1, Math.min(148, cellWidth - 12)) : 148
        readonly property int posterH: root.music ? posterW : 222
        readonly property int columnCount: Math.max(2, Math.floor((width + 20) / (148 + 20)))
        cellWidth: Math.floor(width / columnCount)
        cellHeight: posterH + (root.music ? 78 : 60)
        cacheBuffer: cellHeight * 2
        ScrollBar.vertical: HouseScrollBar { flick: wall; visible: !root.pageFlow }
        Binding {
            target: wall; property: "contentY"
            value: wall.originY + wallHost.windowTop
            when: root.pageFlow
            restoreMode: Binding.RestoreNone
        }
        onContentYChanged: if (root.menuRow) root.closeMenu(false)
        onCurrentIndexChanged: if (root.pageFlow && activeFocus) root.revealCell(currentIndex)
        focusPolicy: root.visibleRows.length > 0 ? Qt.TabFocus : Qt.NoFocus
        Keys.onPressed: (event) => wallKeys.handle(event)
        KeyboardCollectionController {
            id: wallKeys; view: wall; orientation: "grid"; columns: Math.max(1, wall.columnCount)
            positionIndexFn: root.pageFlow ? root.revealCell : null
            count: root.visibleRows.length; contextEnabled: true
            modelRevision: root.music ? root.musicLibrary.revision : root.collRev * 100000 + root.progRev
            identityForIndex: root.wallIdentityAt
            indexForIdentity: root.wallIndexForIdentity
            onActivated: (index) => {
                if (root.music) {
                    if (wall.currentItem && wall.currentItem.enabled) wall.currentItem.triggered()
                } else root.detailRequested(root.visibleRows[index].entry)
            }
            onContextRequested: (index) => {
                const card = wall.currentItem
                if (!card) return
                if (root.music) {
                    if (card.contextEnabled) card.contextRequested()
                    return
                }
                const pt = card.mapToItem(root, card.width, 0)
                root.openMenu(card.modelData, pt.x, pt.y, wall)
            }
        }

        delegate: root.music ? root.musicLibrary.musicCard : wall.theatreCard
        readonly property Component theatreCard: Item {
            id: card
            required property var modelData
            required property int index
            width: wall.posterW; height: wall.cellHeight - 18
            x: (wall.cellWidth - width) / 2
            readonly property real coverH: wall.posterH
            readonly property bool hovered: cardHover.hovered || root.menuRowId === card.modelData.entry.id
            readonly property bool keyboardSelected: wall.activeFocus && wall.currentIndex === card.index
            readonly property bool watched: modelData.state === "watched"

            // ── two offset depth plates behind the poster (ContinueTile world grammar) ──
            // plate 1: subtle drop, darkens on hover
            Rectangle {
                x: 0; y: 3; width: card.width; height: card.coverH; radius: 13
                color: Qt.rgba(0, 0, 0, card.hovered ? 0.42 : 0.28)
                Behavior on color { ColorAnimation { duration: 200 } }
            }
            // plate 2: deeper, slides down on hover (the lift)
            Rectangle {
                x: -2; y: card.hovered ? 11 : 7
                width: card.width + 4; height: card.coverH; radius: 15
                color: Qt.rgba(0, 0, 0, card.hovered ? 0.20 : 0.10)
                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            // ── the poster (cover art + scrim + badges + hairline), one rounded mask ──
            Item {
                id: worldContent
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                height: card.coverH
                layer.enabled: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: worldMask; maskThresholdMin: 0.5 }

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#33405c" }
                        GradientStop { position: 1; color: "#12161f" }
                    }
                    Text {
                        anchors.centerIn: parent; width: parent.width - 24
                        text: card.modelData.entry.title || "Untitled"
                        color: Qt.rgba(1, 1, 1, 0.8); font.family: theme.display
                        font.pixelSize: 17; font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        maximumLineCount: 4; elide: Text.ElideRight
                    }
                }
                Image {
                    anchors.fill: parent
                    source: card.modelData.entry.cover || card.modelData.entry.art || ""
                    fillMode: Image.PreserveAspectCrop; verticalAlignment: Image.AlignTop
                    asynchronous: true; cache: true
                    opacity: status === Image.Ready ? (card.watched ? 0.45 : 1) : 0
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                }

                // new-episode "+N" (Library page ONLY) — top-left
                Rectangle {
                    visible: card.modelData.newCount > 0
                    anchors.left: parent.left; anchors.top: parent.top; anchors.margins: 8
                    radius: 7; height: 20; width: newLabel.implicitWidth + 16; color: theme.gold
                    Text {
                        id: newLabel; anchors.centerIn: parent; text: "+" + card.modelData.newCount
                        color: "#17120a"; font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                }
                // downloaded ↓ chip — bottom-right
                Rectangle {
                    visible: card.modelData.downloaded
                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 8
                    width: 20; height: 20; radius: 6; color: Qt.rgba(0.04, 0.04, 0.055, 0.72)
                    border.width: 1; border.color: theme.edge
                    Glyph { anchors.centerIn: parent; width: 11; height: 11; file: "download"; ink: theme.inkDim }
                }
                // watched ✓ — top-right (hidden while hovering so the ⋮ can take the corner)
                Rectangle {
                    visible: card.watched && !card.hovered
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8
                    width: 22; height: 22; radius: 11; color: Qt.rgba(0.04, 0.04, 0.055, 0.72)
                    border.width: 1; border.color: theme.edge
                    Text { anchors.centerIn: parent; text: "✓"; color: theme.inkDim; font.pixelSize: 12 }
                }
                // in-progress hairline — cover base
                Rectangle {
                    visible: card.modelData.state === "progress" && card.modelData.progress > 0
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: 3; color: Qt.rgba(1, 1, 1, 0.16)
                    Rectangle {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: parent.width * Math.max(0, Math.min(1, card.modelData.progress)); color: theme.gold
                    }
                }
            }
            // stable rounded mask source (no animation) — a texture provider, not drawn directly
            Item {
                id: worldMask
                visible: false
                anchors.fill: worldContent
                layer.enabled: true
                Rectangle { anchors.fill: parent; radius: 12; color: "black" }
            }

            // ── the hover film + gold edge (ContinueTile shared grammar) ──
            Rectangle {
                anchors.fill: worldContent
                radius: 12; color: "transparent"
                border.width: card.keyboardSelected ? 3 : 2
                border.color: card.keyboardSelected ? Qt.rgba(240/255,196/255,74/255,0.78) : (card.hovered ? theme.gold : "transparent")
                Behavior on border.color { ColorAnimation { duration: 120 } }
            }
            Rectangle {
                anchors.fill: worldContent
                radius: 12
                color: card.hovered ? Qt.rgba(1, 1, 1, 0.10) : "transparent"
                Behavior on color { ColorAnimation { duration: 120 } }
            }

            // ⋮ button — top-right, fades in on hover (ContinueTile shared grammar)
            Rectangle {
                id: dots
                anchors.right: worldContent.right; anchors.top: worldContent.top; anchors.margins: 8
                width: 26; height: 26; radius: 8; color: Qt.rgba(0.04, 0.04, 0.075, 0.82)
                border.width: 1; border.color: root.menuRowId === card.modelData.entry.id ? theme.gold : theme.edge
                opacity: card.hovered ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Text { anchors.centerIn: parent; text: "⋮"; color: theme.ink; font.pixelSize: 15 }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        wall.currentIndex = card.index
                        wall.forceActiveFocus(Qt.MouseFocusReason)
                        var pt = dots.mapToItem(root, dots.width, dots.height)
                        root.openMenu(card.modelData, pt.x, pt.y, wall)
                    }
                }
            }

            Text {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: worldContent.bottom; anchors.topMargin: 9
                text: card.modelData.entry.title || "Untitled"
                color: card.watched ? theme.inkDim : theme.ink
                font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                elide: Text.ElideRight; maximumLineCount: 1
            }
            Text {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: worldContent.bottom; anchors.topMargin: 30
                text: {
                    var parts = []
                    if (card.modelData.year > 0) parts.push(card.modelData.year)
                    parts.push(card.modelData.isSeries ? "Series" : "Movie")
                    if (card.modelData.isSeries && card.modelData.airing) parts.push(root.cap(card.modelData.airing))
                    return parts.join(" · ")
                }
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12; elide: Text.ElideRight
            }

            HoverHandler { id: cardHover }
            MouseArea {
                id: cardTap
                objectName: "theatreLibraryCardTouch_" + String(card.modelData.entry.id)
                anchors.fill: worldContent; cursorShape: Qt.PointingHandCursor
                pressAndHoldInterval: root.touchInput ? 500 : 2147483647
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
                    if (!root.touchInput || !cardTap.touchPress || cardTap.pressCanceled) {
                        mouse.accepted = false
                        return
                    }
                    if (!root.holdPointVisible(cardTap, mouse.x, mouse.y)) {
                        cardTap.cancelTouchPress()
                        mouse.accepted = false
                        return
                    }
                    cardTap.holdMenuFired = true
                    wall.currentIndex = card.index
                    wall.forceActiveFocus(Qt.MouseFocusReason)
                    // The held card is already visible; keyboard parking would close its menu.
                    pageParkAnim.stop()
                    const anchor = cardTap.mapToItem(root, mouse.x, mouse.y)
                    root.openMenu(card.modelData, anchor.x, anchor.y, wall)
                }
                onCanceled: cancelTouchPress()
                onEnabledChanged: if (!enabled) cancelTouchPress()
                onVisibleChanged: if (!visible) cancelTouchPress()
                onClicked: {
                    if (cardTap.pressCanceled) return
                    if (cardTap.holdMenuFired) { cardTap.holdMenuFired = false; return }
                    root.detailRequested(card.modelData.entry)
                }
            }
        }
    }
    ScrollGlide { flick: root.pageFlow ? null : wall }

    // ── empty states ──
    Column {
        anchors.centerIn: wall; spacing: 12
        visible: root.allRows.length === 0 && (!root.music || !root.musicLibrary.hasJobs)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; text: "Your library is empty"
            color: theme.ink; font.family: theme.display; font.pixelSize: root.music && wall.width < 400 ? 22 : 30
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, wall.width - 16)
            wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
            text: root.music ? qsTr("Play a song, save music or add a music folder.")
                             : "Press play on anything, or tap + Library — it lands here."
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
        }
    }
    Column {
        anchors.centerIn: wall; spacing: 12
        visible: root.allRows.length > 0 && root.visibleRows.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing matches these filters"
            width: wall.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            color: theme.ink; font.family: theme.display; font.pixelSize: 30
        }
    }
    }

    // ── the floating ⋮ menu (root level — the wall clips) ──
    MouseArea {
        anchors.fill: parent; z: 55; visible: root.menuRow !== null
        onClicked: root.closeMenu(true)
    }
    Rectangle {
        id: menuPanel
        objectName: "theatreLibraryMenuPanel"
        z: 56; visible: root.menuRow !== null
        width: 200; radius: 13
        color: Qt.rgba(0.043, 0.047, 0.075, 0.98); border.width: 1; border.color: theme.edge
        implicitHeight: menuCol.implicitHeight + 12
        height: implicitHeight
        property int currentIndex: 0
        focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
        Keys.onPressed: (event) => {
            const n = root.menuActions().length
            if (n <= 0) return
            var delta = 0
            if (event.key === Qt.Key_Down || (event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier))) delta = 1
            else if (event.key === Qt.Key_Up || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) delta = -1
            if (delta !== 0) { currentIndex = (currentIndex + delta + n) % n; event.accepted = true; return }
            if (event.key === Qt.Key_Home) { currentIndex = 0; event.accepted = true; return }
            if (event.key === Qt.Key_End) { currentIndex = n - 1; event.accepted = true; return }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { root.triggerMenuIndex(currentIndex); event.accepted = true; return }
            if (event.key === Qt.Key_Escape) { root.closeMenu(true); event.accepted = true }
        }
        x: Math.max(8, Math.min(root.menuX - width, root.width - width - 8))
        y: Math.max(root.menuViewport.y + 8,
                    Math.min(root.menuY, root.menuViewport.y + root.menuViewport.height - height - 8))

        MouseArea { anchors.fill: parent }   // click-swallower body

        component MenuItem: Item {
            property string label: ""
            property string file: ""
            property string actionId: ""
            property bool warn: false
            readonly property bool keyboardSelected: menuPanel.activeFocus && root.menuActionIndex(actionId) === menuPanel.currentIndex
            signal picked()
            width: parent ? parent.width : 0; height: 38
            Rectangle {
                anchors.fill: parent; anchors.margins: 2; radius: 9
                color: miHover.hovered || parent.keyboardSelected ? Qt.rgba(1, 1, 1, 0.09) : "transparent"
                border.width: parent.keyboardSelected ? 2 : 0; border.color: theme.gold
            }
            Row {
                anchors.left: parent.left; anchors.leftMargin: 11
                anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Glyph {
                    width: 14; height: 14; anchors.verticalCenter: parent.verticalCenter
                    file: parent.parent.file; ink: parent.parent.warn ? "#e08a8a" : theme.inkDim
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter; text: parent.parent.label
                    color: parent.parent.warn ? "#e08a8a" : theme.ink
                    font.family: theme.ui; font.pixelSize: 13
                }
            }
            HoverHandler { id: miHover }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.picked() }
        }

        Column {
            id: menuCol
            anchors.top: parent.top; anchors.topMargin: 6
            anchors.left: parent.left; anchors.right: parent.right
            MenuItem {
                actionId: "resume"; file: "play"
                label: {
                    if (!root.menuRow) return "Play"
                    var resume = root.menuRow.progress > 0 || root.menuRow.state === "progress"
                    if (resume) return "Resume" + (root.menuRow.sub ? " " + root.menuRow.sub : "")
                    return "Play"
                }
                onPicked: root.triggerMenuAction("resume")
            }
            MenuItem {
                actionId: "detail"; file: "info"; label: "Details"
                onPicked: root.triggerMenuAction("detail")
            }
            Rectangle { width: parent.width - 16; x: 8; height: 1; color: theme.edge }
            MenuItem {
                actionId: "dismiss"; file: "rotate-ccw"
                label: root.menuRow && root.menuRow.entry.type === "series"
                    ? qsTr("Clear series progress…") : qsTr("Clear progress…")
                visible: root.menuRow && root.menuRow.progress > 0
                height: visible ? 38 : 0
                onPicked: root.triggerMenuAction("dismiss")
            }
            MenuItem {
                actionId: "watch"; file: "circle-check"
                label: (root.menuRow && root.menuRow.state === "watched") ? "Mark unwatched" : "Mark watched"
                onPicked: root.triggerMenuAction("watch")
            }
            Rectangle { width: parent.width - 16; x: 8; height: 1; color: theme.edge }
            MenuItem {
                actionId: "remove"; file: "x"; label: "Remove from Library"; warn: true
                onPicked: root.triggerMenuAction("remove")
            }
        }
    }

}
