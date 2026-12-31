// Biblio's Library renders saved books, saved audiobooks and downloaded recordings.
// BiblioLibraryApi derives the cards. BiblioWorld owns navigation and membership changes.
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import "BiblioLibraryApi.js" as Api

Item {
    id: root
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || !!(root.Window.window && root.Window.window.androidHost === true)
    }
    property bool touchInput: Qt.platform.os === "android"

    // Keep the retained page's filters and scroll position, but defer its potentially large
    // Collection/Progress derivation until the Library tab is actually shown.
    property bool active: true
    property Flickable pageFlick: null
    readonly property bool pageFlow: pageFlick !== null
    readonly property rect menuViewport: {
        if (!root.touchInput || !root.pageFlick)
            return Qt.rect(0, 0, root.width, root.height)
        // Page-flow can be taller than its clipped world viewport.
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

    // ── page state ──
    property string sortMode: "added"          // added | lastRead | az
    property string stateFilter: ""            // "" | inProgress
    property string mediumFilter: ""           // "" | book | audiobook
    property string query: ""

    property var collectionStore: typeof Collection !== "undefined" ? Collection : null
    property var progressStore: typeof Progress !== "undefined" ? Progress : null
    property var downloads: typeof Audiobooks !== "undefined" ? Audiobooks : null
    property int collRev: collectionStore ? collectionStore.revision : 0
    property int progRev: progressStore ? progressStore.revision : 0
    property int downloadRev: 0
    readonly property var localDownloads: active && downloads ? (downloadRev, downloads.downloadedAudiobooks()) : []
    property var allRows: computeRows(collRev, progRev, localDownloads, active)
    property int rowCount: allRows.length
    property var visibleRows: Api.sortBiblioRows(
        Api.applyBiblioFilters(allRows, { stateFilter: stateFilter, mediumFilter: mediumFilter, query: query }),
        sortMode)
    property int visibleCount: visibleRows.length
    readonly property Item _keyboardWallForTest: wall
    readonly property Item _keyboardControllerForTest: wallKeys

    // The retained Library page is reached below the shared Biblio chrome. Once its real
    // Collection rows exist, make the wall the keyboard owner so ordinary Tab/arrows enter the
    // same focus surface that Main.qml snapshots and restores across a book detail route.
    function _isFocusDescendant(item) {
        var cursor = item
        while (cursor) {
            if (cursor === root)
                return true
            cursor = cursor.parent
        }
        return false
    }
    function _hasActiveFocusDescendant(item) {
        if (!item)
            return false
        if (item.activeFocus)
            return true
        var children = item.children || []
        for (var i = 0; i < children.length; ++i) {
            if (_hasActiveFocusDescendant(children[i]))
                return true
        }
        return false
    }
    function _isFullyVisibleInClipChain(item) {
        if (!item)
            return false
        var windowItem = root.Window.window
        var sceneTarget = windowItem ? windowItem.contentItem : null
        if (!sceneTarget)
            return false
        var sceneTopLeft = item.mapToItem(sceneTarget, 0, 0)
        var sceneBottomRight = item.mapToItem(sceneTarget, item.width, item.height)
        if (windowItem && (sceneTopLeft.x < -0.5 || sceneTopLeft.y < -0.5
                || sceneBottomRight.x > windowItem.width + 0.5
                || sceneBottomRight.y > windowItem.height + 0.5))
            return false
        for (var ancestor = item.parent; ancestor; ancestor = ancestor.parent) {
            if (!ancestor.clip)
                continue
            var topLeft = item.mapToItem(ancestor, 0, 0)
            var bottomRight = item.mapToItem(ancestor, item.width, item.height)
            if (topLeft.x < -0.5 || topLeft.y < -0.5
                    || bottomRight.x > ancestor.width + 0.5
                    || bottomRight.y > ancestor.height + 0.5)
                return false
        }
        return true
    }
    function _automationGeometryRevision(item) {
        var revision = 0
        for (var cursor = item; cursor; cursor = cursor.parent) {
            revision += Number(cursor.x || 0) + Number(cursor.y || 0)
            revision += Number(cursor.width || 0) + Number(cursor.height || 0)
            if (cursor.contentX !== undefined)
                revision += Number(cursor.contentX || 0)
            if (cursor.contentY !== undefined)
                revision += Number(cursor.contentY || 0)
        }
        return revision
    }
    function focusKeyboardWall() {
        if (!root.visible || root.visibleRows.length === 0 || wall.activeFocus)
            return
        if (!_isFullyVisibleInClipChain(wall))
            return
        if (_hasActiveFocusDescendant(root))
            return
        var windowItem = root.Window.window
        if (windowItem && _isFocusDescendant(windowItem.activeFocusItem))
            return
        wall.forceActiveFocus(Qt.TabFocusReason)
    }
    onSortModeChanged: if (wallKeys) wallKeys.invalidateLane()
    onStateFilterChanged: if (wallKeys) wallKeys.invalidateLane()
    onQueryChanged: if (wallKeys) wallKeys.invalidateLane()

    // ── the floating ⋮ menu (rendered at root level; the wall GridView clips) ──
    property var menuRow: null
    property string menuRowId: ""
    property real menuX: 0
    property real menuY: 0
    property Item menuFocusReturn: null

    // card menu → owning surface. resumeRequested carries the matched progress record;
    // detailRequested + removeRequested carry the original Collection entry.
    signal resumeRequested(var entry)
    signal detailRequested(var entry)
    signal audiobookRequested(var item)
    signal removeRequested(var entry)

    Theme { id: theme }

    Connections {
        target: root.downloads && root.downloads.finished !== undefined ? root.downloads : null
        ignoreUnknownSignals: true
        function onDownloadPathsChanged() { root.downloadRev++ }
        function onFinished() { root.downloadRev++ }
        function onRemoved() { root.downloadRev++ }
    }

    function computeRows(cr, pr, local, isActive) {
        if (!isActive) return []
        var entries = collectionStore ? collectionStore.items("biblio") : []
        var plist = progressStore ? progressStore.recent("book", 0, true) : []
        return Api.buildBiblioRows(entries, plist, local, progressStore
            ? function(key) { return root.progressStore.get("audiobook", key) } : null)
    }

    function keyboardIdentityAt(index) {
        var row = root.visibleRows[index]
        return row && row.entry && row.entry.id !== undefined
            ? String(row.entry.id) : ""
    }

    function keyboardIndexForIdentity(identity) {
        var wanted = String(identity || "")
        for (var i = 0; i < root.visibleRows.length; ++i) {
            if (root.keyboardIdentityAt(i) === wanted)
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
        menuFocusReturn = invoker || wall
        menuPanel.currentIndex = 0
        Qt.callLater(function() { menuPanel.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeMenu(restoreFocus) {
        const target = menuFocusReturn
        menuFocusReturn = null; menuRow = null; menuRowId = ""
        if (restoreFocus !== false && target)
            Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }
    // A flick can move a card out of the clipped viewport while a finger is held.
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

    // Test seam (mirrors TankobanLibraryTab.handleCardTap): the menu items AND a direct card
    // primary-click both route through here, so the offscreen harness can exercise the action
    // logic without a real delegate/menu. action ∈ {"resume","detail","remove"}.
    function handleCardAction(row, action) {
        if (!row) return
        if (action === "resume" && row.canResume) { resumeRequested(row.progressRecord); return }
        if (action === "remove") {
            if (row.canRemove !== false) removeRequested(row.entry)
            return
        }
        if (row.medium === "audiobook") audiobookRequested(row.audiobook)
        else detailRequested(row.entry)
    }
    function menuActions() {
        const actions = menuRow && menuRow.canResume ? ["resume", "detail"] : ["detail"]
        if (menuRow && menuRow.canRemove !== false) actions.push("remove")
        return actions
    }
    function menuActionIndex(action) { return menuActions().indexOf(action) }
    function triggerMenuAction(action) {
        if (!menuRow) return
        handleCardAction(menuRow, action)
        closeMenu(true)
    }
    function triggerMenuIndex(index) {
        const actions = menuActions()
        if (index >= 0 && index < actions.length) triggerMenuAction(actions[index])
    }

    // ── header: search + the small filter/sort bar ──
    Item {
        id: header
        objectName: "biblioLibraryHeader"
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.leftMargin: Math.max(64, theme.margin); anchors.rightMargin: Math.max(64, theme.margin)
        height: 76; z: 20

        TextField {
            id: searchField
            objectName: "biblioLibrarySearch"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 250; height: adaptive.androidHost ? 44 : 38; leftPadding: 16; rightPadding: 16
            // The input grows on a touch host; the drawn field stays 38 high.
            topInset: adaptive.androidHost ? 3 : 0; bottomInset: topInset
            placeholderText: "Search by title or author"; placeholderTextColor: theme.inkDimmer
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

    // ── the quiet filter/sort bar ──
    Item {
        id: filterBar
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: header.bottom
        height: filters.implicitHeight + 20; z: 19

        component BiblioFilterPill: Item {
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

        // A group stays one row on desktop; a touch host wraps it when the page is narrower.
        component FilterGroup: Flow {
            spacing: 8
            width: {
                let total = -spacing
                for (const child of children)
                    if (child.width > 0) total += child.width + spacing
                return adaptive.androidHost ? Math.min(total, filters.width) : total
            }
        }
        component FilterDivider: Item {
            width: 1; height: adaptive.androidHost ? 44 : 34
            Rectangle { width: 1; height: 22; anchors.centerIn: parent; color: theme.edge }
        }

        Flow {
            id: filters
            anchors.left: parent.left; anchors.right: parent.right
            anchors.margins: root.width < 640 ? 16 : Math.max(64, theme.margin)
            anchors.verticalCenter: parent.verticalCenter; spacing: 8

            FilterGroup {
                Repeater {
                    model: [ { key: "added", label: "Recently added" }, { key: "lastRead", label: "Last read" },
                             { key: "az", label: "A–Z" } ]
                    delegate: BiblioFilterPill {
                        required property var modelData
                        label: modelData.label; active: root.sortMode === modelData.key
                        onPicked: root.sortMode = modelData.key
                    }
                }
            }
            FilterGroup {
                FilterDivider {}
                Repeater {
                    model: [ { key: "", label: "All" }, { key: "inProgress", label: "In Progress" } ]
                    delegate: BiblioFilterPill {
                        required property var modelData
                        label: modelData.label; active: root.stateFilter === modelData.key
                        onPicked: root.toggleStateFilter(modelData.key)
                    }
                }
            }
            FilterGroup {
                FilterDivider {}
                Repeater {
                    model: [ { key: "book", label: qsTr("Books") },
                             { key: "audiobook", label: qsTr("Audiobooks") } ]
                    delegate: BiblioFilterPill {
                        required property var modelData
                        objectName: "biblioLibraryMedium_" + modelData.key
                        label: modelData.label; active: root.mediumFilter === modelData.key
                        onPicked: root.mediumFilter = root.mediumFilter === modelData.key ? "" : modelData.key
                    }
                }
            }
        }
    }

    // ── the wall ──
    Item {
        id: wallHost
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: filterBar.bottom; anchors.topMargin: 22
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
        objectName: "biblioLibraryGrid"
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
        property bool keyboardReturnOwner: true
        property var keyboardIdentityForIndex: root.keyboardIdentityAt
        property var keyboardIndexForIdentity: root.keyboardIndexForIdentity
        // Read-only Lanista observables for the real GridView. These deliberately derive
        // from the production model/currentItem/contentItem so runtime acceptance can prove
        // virtualization and semantic focus without introducing a test-only collection.
        readonly property int automationModelCount: root.visibleRows.length
        readonly property int automationLiveDelegateCount: {
            var children = contentItem && contentItem.children ? contentItem.children : []
            var realized = 0
            for (var i = 0; i < children.length; ++i) {
                var child = children[i]
                if (child && String(child.objectName || "").indexOf("biblioLibraryCard_") === 0)
                    ++realized
            }
            return realized
        }
        readonly property string automationCurrentIdentity: root.keyboardIdentityAt(currentIndex)
        readonly property string automationCurrentItemObjectName:
            currentItem ? String(currentItem.objectName || "") : ""
        readonly property bool automationCurrentItemFullyVisible: {
            var item = currentItem
            if (!item || !item.visible || Number(item.opacity) <= 0)
                return false
            var geometryRevision = root._automationGeometryRevision(item)
            if (!isFinite(geometryRevision))
                return false
            var topLeft = item.mapToItem(wall, 0, 0)
            var bottomRight = item.mapToItem(wall, item.width, item.height)
            return topLeft.x >= -0.5 && topLeft.y >= -0.5
                && bottomRight.x <= wall.width + 0.5
                && bottomRight.y <= wall.height + 0.5
        }
        property var keyboardRevealIndex: function(index) {
            if (index < 0 || index >= root.visibleRows.length)
                return false
            if (root.pageFlow) root.revealCell(index)
            else wall.positionViewAtIndex(index, GridView.Contain)
            return true
        }
        // fixed gallery poster size (148×222) matches ContinueTile / discover shelves — the
        // deliberate, consistent card size that reads as one family with the rest of the app.
        readonly property int posterW: 148
        readonly property int posterH: 222   // posterW × gallery.posterRatio (1.5)
        readonly property int columnCount: Math.max(2, Math.floor((width + 20) / (posterW + 20)))
        cellWidth: Math.floor(width / columnCount)
        cellHeight: posterH + 72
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
            id: wallKeys; objectName: "biblioLibraryKeyboard"; view: wall; orientation: "grid"; columns: Math.max(1, wall.columnCount)
            positionIndexFn: root.pageFlow ? root.revealCell : null
            count: root.visibleRows.length; contextEnabled: true
            identityForIndex: root.keyboardIdentityAt
            indexForIdentity: root.keyboardIndexForIdentity
            modelRevision: root.collRev * 100000 + root.progRev + root.downloadRev
            onActivated: (index) => root.handleCardAction(root.visibleRows[index], root.visibleRows[index].canResume ? "resume" : "detail")
            onContextRequested: (index) => {
                const card = wall.currentItem
                if (!card) return
                const pt = card.mapToItem(root, card.width, 0)
                root.openMenu(card.modelData, pt.x, pt.y, wall)
            }
        }

        delegate: Item {
            id: card
            objectName: "biblioLibraryCard_" + (modelData.entry.id || "")
            required property var modelData
            required property int index
            width: wall.posterW; height: wall.cellHeight - 18
            x: (wall.cellWidth - width) / 2
            readonly property bool audiobook: modelData.medium === "audiobook"
            readonly property real coverH: wall.posterH
            readonly property bool hovered: cardHover.hovered || root.menuRowId === card.modelData.entry.id
            readonly property bool keyboardSelected: wall.activeFocus && wall.currentIndex === card.index

            // ── two offset depth plates behind the poster (ContinueTile world grammar) ──
            Rectangle {
                x: 0; y: 3; width: card.width; height: card.coverH; radius: 13
                color: Qt.rgba(0, 0, 0, card.hovered ? 0.42 : 0.28)
                Behavior on color { ColorAnimation { duration: 200 } }
            }
            Rectangle {
                x: -2; y: card.hovered ? 11 : 7
                width: card.width + 4; height: card.coverH; radius: 15
                color: Qt.rgba(0, 0, 0, card.hovered ? 0.20 : 0.10)
                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            // ── the poster (cover art + hairline), one rounded mask ──
            Item {
                id: worldContent
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                height: card.coverH
                layer.enabled: worldContent.GraphicsInfo.api !== GraphicsInfo.Software
                layer.effect: MultiEffect { maskEnabled: true; maskSource: worldMask; maskThresholdMin: 0.5 }

                // placeholder (title text) under any art — keeps the card legible before cover decodes
                BiblioCoverPlaceholder {
                    anchors.fill: parent
                    title: card.modelData.entry.title || qsTr("Untitled")
                    radius: 12
                }
                // cover art via the shared fallback-stack primitive — never a raw page-local Image
                Image {
                    anchors.fill: parent
                    source: card.modelData.cover || ""
                    fillMode: card.audiobook ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                    verticalAlignment: card.audiobook ? Image.AlignVCenter : Image.AlignTop
                    asynchronous: true; cache: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 180 } }
                }

                // in-progress hairline — cover base
                Rectangle {
                    visible: card.modelData.progress > 0
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    height: 3; color: Qt.rgba(1, 1, 1, 0.16)
                    Rectangle {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        objectName: "biblioLibraryProgress_" + card.modelData.entry.id
                        width: parent.width * Math.max(0, Math.min(1, card.modelData.progress)); color: theme.gold
                    }
                }
            }
            // stable rounded mask source (no animation) — a texture provider, not drawn directly
            Item {
                id: worldMask
                visible: false
                anchors.fill: worldContent
                layer.enabled: worldContent.layer.enabled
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

            // ⋮ button — addressable by name (objectName) for Lanista ui-click + harness, faded in
            // on hover like ContinueTile's remove control. The bridge addresses it by name, not
            // visibility, so the fade is purely cosmetic — the control stays clickable when hovered.
            Rectangle {
                id: dots
                objectName: "biblioLibraryCardMenu_" + (card.modelData.entry.id || "")
                anchors.right: worldContent.right; anchors.top: worldContent.top; anchors.margins: 8
                width: 26; height: 26; radius: 8; color: Qt.rgba(0.04, 0.04, 0.075, 0.82)
                border.width: 1
                border.color: root.menuRowId === card.modelData.entry.id ? theme.gold : theme.edge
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

            // title (primary line)
            Text {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: worldContent.bottom; anchors.topMargin: 9
                text: card.modelData.entry.title || "Untitled"
                color: theme.ink; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                elide: Text.ElideRight; maximumLineCount: 1
            }
            // author (secondary line — the biblio-specific card difference vs Theatre's video card)
            Text {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: worldContent.bottom; anchors.topMargin: 28
                text: card.modelData.author || ""
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                elide: Text.ElideRight; maximumLineCount: 1
            }

            Text {
                objectName: "abLibraryState_" + card.modelData.entry.id
                visible: card.audiobook
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: worldContent.bottom; anchors.topMargin: 47
                text: !card.audiobook ? "" : (card.modelData.listeningState === "finished" ? qsTr("Finished")
                      : card.modelData.listeningState === "started" ? qsTr("Started") : qsTr("New"))
                color: theme.inkDim
                font.family: theme.ui; font.pixelSize: 12
            }

            HoverHandler { id: cardHover }
            MouseArea {
                id: cardTap
                objectName: "biblioLibraryCardTouch_" + (card.modelData.entry.id || "")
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
                    // Pointer selection must not run keyboard parking and close its own menu.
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
                    // Primary tap retains the existing Resume/Details branch.
                    root.handleCardAction(card.modelData,
                                         card.modelData.canResume ? "resume" : "detail")
                }
            }
        }
    }
    ScrollGlide { flick: root.pageFlow ? null : wall }

    // ── empty states ──
    Column {
        objectName: "biblioLibraryEmptyState"
        anchors.centerIn: wall; spacing: 12
        visible: root.allRows.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; text: "Your library is empty"
            color: theme.ink; font.family: theme.display; font.pixelSize: 30
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Save a book or audiobook, or download an audiobook.")
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
        }
    }
    Column {
        objectName: "biblioLibraryNoMatchState"
        anchors.centerIn: wall; spacing: 12
        visible: root.allRows.length > 0 && root.visibleRows.length === 0
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing matches"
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
        objectName: "biblioLibraryMenuPanel"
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

        component BiblioMenuItem: Item {
            property string label: ""
            property string objectBase: ""     // the menu item's objectName stem
            property string actionId: ""
            property bool warn: false
            readonly property bool keyboardSelected: menuPanel.activeFocus && root.menuActionIndex(actionId) === menuPanel.currentIndex
            signal picked()
            width: parent ? parent.width : 0; height: adaptive.androidHost ? 44 : 38
            Rectangle {
                anchors.fill: parent; anchors.margins: 2; radius: 9
                color: miHover.hovered || parent.keyboardSelected ? Qt.rgba(1, 1, 1, 0.09) : "transparent"
                border.width: parent.keyboardSelected ? 2 : 0; border.color: theme.gold
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 14
                text: parent.label
                color: parent.warn ? "#e08a8a" : theme.ink
                font.family: theme.ui; font.pixelSize: 13
            }
            HoverHandler { id: miHover }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.picked() }
        }

        Column {
            id: menuCol
            anchors.top: parent.top; anchors.topMargin: 6
            anchors.left: parent.left; anchors.right: parent.right
            BiblioMenuItem {
                objectName: "biblioLibraryMenuItem_resume"
                actionId: "resume"; label: "Resume"
                visible: root.menuRow && root.menuRow.canResume
                height: visible ? (adaptive.androidHost ? 44 : 38) : 0
                onPicked: root.triggerMenuAction("resume")
            }
            BiblioMenuItem {
                objectName: "biblioLibraryMenuItem_details"
                actionId: "detail"; label: "Details"
                onPicked: root.triggerMenuAction("detail")
            }
            Rectangle {
                width: parent.width - 16; x: 8; height: visible ? 1 : 0; color: theme.edge
                visible: root.menuRow !== null && root.menuRow.canRemove !== false
            }
            BiblioMenuItem {
                objectName: "biblioLibraryMenuItem_remove"
                actionId: "remove"; label: "Remove from Library"; warn: true
                visible: root.menuRow !== null && root.menuRow.canRemove !== false
                height: visible ? (adaptive.androidHost ? 44 : 38) : 0
                onPicked: root.triggerMenuAction("remove")
            }
        }
    }
}
