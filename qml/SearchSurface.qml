// SearchSurface — shared search overlay with Top Match, grouped results and recents.
// Hosts can supply a catalogue adapter or use the dispatchers in WorldSearch.

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window
import "WorldSearch.js" as WorldSearch

Item {
    id: surf
    objectName: searchMode.length ? searchMode.toLowerCase() + "SearchSurface" : "searchSurface"
    property Item backdrop
    property bool androidHost: Qt.platform.os === "android"
        || !!(surf.Window.window && surf.Window.window.androidHost === true)
    property string searchMode: ""
    property string chromeObjectNamePrefix: "worldSearch"
    property string searchInputObjectName: "searchSurfaceInput"
    property string placeholder: "Search…"
    property string primaryLabel: "Open"
    // Optional paged catalogue adapter. The shared layout stays the owner of
    // search interaction; each world keeps its existing transport and identity.
    property var searchProvider: null
    // Optional desktop result content. The delegate receives `entry`; this surface owns input.
    // Opt in per world. The input, cancellation, history and shell remain shared.
    property bool unifiedLayout: false
    property var resultFilters: unifiedLayout && !searchProvider ? WorldSearch.unifiedFilters(searchMode) : []
    property int resultFilter: 0
    property string resultStatus: searching ? qsTr("Searching…") : searchError
    property var unifiedResults: !searchProvider && resultFilters.length
        ? WorldSearch.unifiedEntries(searchMode, lastDispatchedQuery, results, resultFilter) : results
    // Optional paging/retry controls from a paged provider's existing groups.
    property var unifiedPageGroups: []
    property string resultAction: qsTr("Open")
    readonly property bool showingUnified: unifiedLayout && !isEmpty
    property Component resultPresentation: null
    // Optional failure predicate for a result's original open action.
    property var resultOpenFailure: null
    // Optional passive loading footprint per desktop result group.
    property Component resultLoadingPresentation: null
    readonly property real desktopResultCardWidth: Math.max(0, (scroll.width - 5 * 22) / 6)
    property real coverAspect: 2 / 3
    property url primaryIcon: ""
    property bool keepOpenOnActivation: false
    property bool activateTopOnEnter: !searchProvider
    property bool showSearchErrorSummary: true
    // A world that reports failures by state alone (Vinyl) turns the per-group error sentence off;
    // the group's retry control still appears. Default true: every other world is unchanged.
    property bool showGroupErrorText: true
    property bool commitOnDestruction: true
    property real bottomInset: 0
    property alias query: queryInput.text
    property alias contentY: scroll.contentY
    readonly property Flickable resultScroller: unified.item
        ? findVisualItem(unified.item, item => item instanceof Flickable) : scroll
    property var results: searchProvider ? searchProvider.results : []
    property var topResult: (showingUnified ? unifiedResults : results)[0] || null
    property bool _searching: false
    readonly property bool searching: searchProvider ? searchProvider.loading : _searching
    property bool searched: false
    property var expandedGroups: []   // group names the user opened via "See more" (per query)
    property var recent: []
    property string lastDispatchedQuery: ""
    property var historyStore: typeof SearchHistory !== "undefined" ? SearchHistory : null
    property var searchDispatcher: WorldSearch.searchFor
    property bool showExplicit: false   // gates explicit titles from extensions
    readonly property var nativeCatalogues: ({
        malCatalog: (typeof MalCatalog !== "undefined") ? MalCatalog : null,
        imdbCatalog: (typeof ImdbCatalog !== "undefined") ? ImdbCatalog : null,
        extensions: surf.searchMode === "Theatre" && typeof Extensions !== "undefined" ? Extensions.installed() : [],
        showExplicit: surf.showExplicit
    })
    property string searchError: searchProvider ? searchProvider.error : ""
    property string browseError: ""
    readonly property int resultCount: results.length
    readonly property int recentCount: recent.length
    readonly property bool showingProviderError: searchError.length > 0 && !searching
    readonly property bool showingNoResults: searched && results.length === 0
        && !searching && searchError.length === 0
        && !(searchProvider && (searchProvider.groups || []).some(group => !!group.error))
    property var _searchCancel: null
    property var _browseCancel: null
    property var _surpriseCancel: null
    property int _searchGeneration: 0
    property int _browseGeneration: 0
    property int _surpriseGeneration: 0

    signal backRequested()
    signal itemRequested(var data)
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()

    readonly property bool isEmpty: queryInput.text.trim().length === 0
        && !(searchProvider && searchProvider.showSuggestions)
    readonly property bool phoneNarrow: (surf.androidHost || unifiedLayout) && width < 840

    // Harbor's empty-state "Try a genre": chips open an inline, popularity-ranked browse grid in place.
    property var genres: searchProvider ? [] : WorldSearch.genresFor(searchMode)
    property var genreSearchQuery: null
    property string browseGenre: ""            // "" = the default empty view; set = inline genre grid
    property var browseItems: []
    property bool browseLoading: false
    property bool surprising: false

    Theme { id: theme }

    // Vinyl has its own route; the shared surface only opts the other worlds in.
    readonly property bool tvSearch: searchNav.titleTvMode
    readonly property string automationFocusedObject: searchNav.automationActiveFocusIdentity
    function focusTvTitleEntry() { return tvSearch && searchNav.focusTitleEntry() }
    KeyboardSpatialNavigator {
        id: searchNav
        root: surf
        titleReady: surf.tvSearch
        titlePrimary: queryInput
        editableVerticalExit: true
        titleSections: [searchBack, unified.item?.formatAction, field,
            unified.item?.resultViewport ?? scroll, pageControls, winChrome]
    }

    // One tappable, full-width row per hit on a phone; desktop cover grids stay unchanged.
    component PhoneSearchResult: Rectangle {
        id: phoneRow
        property var entry: ({})
        property bool keyboardSelected: false
        property bool retryOpen: false
        signal activated()
        height: Math.max(116, phoneDetails.implicitHeight + 24)
        radius: 12
        color: theme.glassTint
        border.width: keyboardSelected ? 2 : 1
        border.color: keyboardSelected ? theme.gold : theme.edge
        Row {
            anchors.fill: parent; anchors.margins: 12; spacing: 14
            Rectangle {
                width: 66; height: width / surf.coverAspect; radius: 7; clip: true; color: "#14131a"
                Image { anchors.fill: parent; source: phoneRow.entry.cover || ""
                    fillMode: phoneRow.entry.squareCover ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                    asynchronous: true; cache: true }
                Loader {
                    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 5
                    width: 18; height: 18
                    active: phoneRow.retryOpen
                    sourceComponent: MediaControlIcon { symbol: "retry"; Accessible.ignored: true }
                }
            }
            Column {
                id: phoneDetails
                width: Math.max(0, parent.width - 80); spacing: 7
                Text {
                    width: parent.width; text: phoneRow.entry.title || ""
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 16
                    wrapMode: Text.Wrap
                }
                Text {
                    width: parent.width; text: phoneRow.entry.subtitle || ""
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
            }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
            onClicked: phoneRow.activated() }
    }

    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => {
        if (surf.tvSearch) event.accepted = searchNav.handleTitleArrow(event)
        else if (!event.accepted) searchScrollKeys.handle(event)
    }
    Keys.onReleased: (event) => {
        if (surf.tvSearch) searchNav.handleRelease(event)
        else searchScrollKeys.handleRelease(event)
    }
    MouseArea { anchors.fill: parent }
    Component.onCompleted: {
        surf.loadRecent()
        surf.focusQuery()
    }
    Component.onDestruction: {
        surf.cancelAllRequests()
        if (surf.commitOnDestruction) surf.commitCurrentQuery()
    }
    onSearchModeChanged: {
        surf.cancelAllRequests()
        surf.loadRecent()
    }
    onHistoryStoreChanged: surf.loadRecent()
    Connections {
        target: surf.historyStore
        function onChanged(scope) {
            if (scope === surf.historyScope())
                surf.loadRecent()
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#0c0f18" }
            GradientStop { position: 1.0; color: "#06070b" }
        }
    }

    // race guard: apply a result only if its query still matches the field
    function cancelHandle(handle) {
        if (!handle) return
        if (typeof handle === "function") { handle(); return }
        if (handle.cancel && typeof handle.cancel === "function") handle.cancel()
    }
    function cancelSearch() {
        surf._searchGeneration++
        if (surf.searchProvider) { surf.searchProvider.cancel(); return }
        surf.cancelHandle(surf._searchCancel)
        surf._searchCancel = null
        surf._searching = false
    }
    function cancelBrowse() {
        surf._browseGeneration++
        surf.cancelHandle(surf._browseCancel)
        surf._browseCancel = null
        surf.browseLoading = false
    }
    function cancelSurprise() {
        surf._surpriseGeneration++
        surf.cancelHandle(surf._surpriseCancel)
        surf._surpriseCancel = null
        surf.surprising = false
    }
    function cancelAllRequests() {
        surf.cancelSearch()
        surf.cancelBrowse()
        surf.cancelSurprise()
    }
    function runSearch() {
        var q = queryInput.text.trim()
        surf.cancelSearch()
        if (surf.searchProvider) {
            surf.lastDispatchedQuery = q.length >= 2 ? q : ""
            surf.searched = q.length >= 2
            surf.expandedGroups = []
            surf.searchProvider.search(q)
            return
        }
        if (q.length < 2) {
            surf.lastDispatchedQuery = ""
            surf.searchError = ""
            surf.results = []; surf.searched = false; return
        }
        surf.lastDispatchedQuery = q
        surf.searchError = ""   // fresh dispatch → stale provider error must not linger
        surf.expandedGroups = []   // a NEW query starts collapsed again (See-more state is per-query)
        surf._searching = true
        if (typeof GuiStallProbe !== "undefined" && GuiStallProbe)
            GuiStallProbe.setContext("search", surf.searchMode)
        var generation = surf._searchGeneration
        surf._searchCancel = surf.searchDispatcher(surf.searchMode, q, function(items, error) {
            if (generation !== surf._searchGeneration || q !== queryInput.text.trim()) return
            surf.results = items || []
            surf.searchError = error || ""
            surf._searching = false
            surf.searched = true
        }, (typeof ComicsCatalog !== "undefined") ? ComicsCatalog : null, surf.nativeCatalogues)
    }
    function historyScope() { return surf.searchMode.toLowerCase() }
    function loadRecent() { surf.recent = surf.historyStore ? surf.historyStore.list(surf.historyScope()) : [] }
    function commitCurrentQuery() {
        var q = queryInput.text.trim()
        if (surf.historyStore && q.length >= 2 && q === surf.lastDispatchedQuery)
            surf.recent = surf.historyStore.record(surf.historyScope(), q)
    }
    function fillAndSearch(q) { queryInput.text = q; debounce.stop(); runSearch(); commitCurrentQuery() }
    function restoreQuery(q) { queryInput.text = q; debounce.stop(); lastDispatchedQuery = q.length >= 2 ? q : "" }
    function focusQuery() { queryInput.forceActiveFocus() }
    function resultRequiresRetry(entry) {
        return !!entry && !!entry.data && !!surf.resultOpenFailure && surf.resultOpenFailure(entry.data);
    }
    function resultActionName(entry, retry) {
        const title = String(entry && entry.title || "");
        return retry ? qsTr("Retry %1").arg(title) : qsTr("Open %1").arg(title);
    }
    function findVisualItem(item, matches) {
        if (matches(item)) return item;
        for (const child of item.children) {
            const found = findVisualItem(child, matches);
            if (found) return found;
        }
        return null;
    }
    function focusResult(id, kind) {
        if (!id) return false;
        if (unified.item) {
            const index = unifiedResults.findIndex(row => String(row.data.id) === id && String(row.data.kind || "") === kind);
            if (index < 0) return false;
            unified.item.move(index - unified.item.cursor);
            const target = findVisualItem(unified.item, item => item.objectName === (index === 0 ? "unifiedTopAction" : "searchResult_" + id));
            const action = index === 0 && target
                ? findVisualItem(target, item => typeof item.activate === "function") : target;
            if (!action || !action.visible || !action.enabled) return false;
            action.forceActiveFocus(Qt.TabFocusReason);
            return true;
        }
        if (topCard.m.data && String(topCard.m.data.id) === id
                && String(topCard.m.data.kind || "") === kind) {
            const action = topCard.visible ? topResultAction : phoneTopResultAction;
            if (action.visible && action.enabled) {
                action.forceActiveFocus(Qt.TabFocusReason);
                return true;
            }
        }
        for (let i = 0; i < resultSections.count; ++i) {
            const section = resultSections.itemAt(i);
            if (section && section.focusResult(id, kind)) return true;
        }
        return false;
    }
    function openItem(data) {
        debounce.stop()
        if (!surf.keepOpenOnActivation) surf.cancelAllRequests()
        surf.commitCurrentQuery(); surf.itemRequested(data)
    }
    function openTop() { if (surf.topResult) surf.openItem(surf.topResult.data) }
    function removeRecent(q) { if (surf.historyStore) surf.recent = surf.historyStore.remove(surf.historyScope(), q) }
    function keepSearchDelegateVisible(item) {
        if (!item || !scroll) return
        const p = item.mapToItem(scroll.contentItem, 0, 0)
        if (p.y < scroll.contentY + 12) scroll.contentY = Math.max(0, p.y - 12)
        else if (p.y + item.height > scroll.contentY + scroll.height - 12)
            scroll.contentY = Math.min(Math.max(0, scroll.contentHeight - scroll.height), p.y + item.height - scroll.height + 12)
    }

    // Harbor's genre-browse: open a genre into an inline grid (guarded so a slow reply for a genre
    // you've since left doesn't paint over the new one).
    function openGenre(g) {
        if (surf.genreSearchQuery) {
            surf.fillAndSearch(surf.genreSearchQuery(g))
            return
        }
        surf.cancelBrowse()
        surf.browseGenre = g
        surf.browseItems = []
        surf.browseError = ""
        surf.browseLoading = true
        var generation = surf._browseGeneration
        surf._browseCancel = WorldSearch.browseGenre(surf.searchMode, g, function(items, error) {
            if (generation !== surf._browseGeneration || surf.browseGenre !== g) return
            surf.browseItems = items || []
            surf.browseError = error || ""
            surf.browseLoading = false
        }, surf.nativeCatalogues)
    }
    function closeGenre() { surf.cancelBrowse(); surf.browseGenre = ""; surf.browseItems = []; surf.browseError = "" }
    function doSurprise() {
        if (surf.surprising) return
        surf.cancelSurprise()
        surf.surprising = true
        var generation = surf._surpriseGeneration
        surf._surpriseCancel = WorldSearch.surprise(surf.searchMode, function(item, error) {
            if (generation !== surf._surpriseGeneration) return
            surf.surprising = false
            surf.browseError = error || ""
            if (item && item.data) surf.itemRequested(item.data)
        }, surf.nativeCatalogues)
    }

    // results (minus the Top Match) split into ordered sections by their group — Movies / Series for
    // Theatre, a single Manga group for Tankoban (Harbor-style grouped discovery).
    function groupedResults() {
        if (surf.searchProvider) {
            var first = surf.topResult
            return surf.searchProvider.groups.map(function(group) {
                return Object.assign({}, group, {
                    items: group.items.filter(function(item) {
                        return !first || item.data.id !== first.data.id || item.data.kind !== first.data.kind
                    }),
                    showEmpty: !!group.emptyText && !group.items.length && !group.loading
                        && !group.error && !group.hasMore && surf.results.length > 0
                })
            }).filter(function(group) {
                return group.items.length || group.loading || group.error || group.hasMore || group.showEmpty
            })
        }
        var rest = surf.results.length > 1 ? surf.results.slice(1) : []
        var order = [], map = ({})
        for (var i = 0; i < rest.length; i++) {
            var g = rest[i].group || "Results"
            if (!map[g]) { map[g] = []; order.push(g) }
            map[g].push(rest[i])
        }
        return order.map(function(g) { return { group: g, items: map[g] } })
    }

    Timer { id: debounce; interval: 220; onTriggered: surf.runSearch() }

    Shortcut {
        enabled: !surf.tvSearch && !surf.androidHost && surf.visible && surf.enabled
            && (surf.showingUnified ? queryInput.activeFocus
                : !surf.searchProvider || !surf.activateTopOnEnter || queryInput.activeFocus)
        sequences: ["Return", "Enter"]
        onActivated: {
            if ((surf.showingUnified || surf.searchProvider) && surf.activateTopOnEnter
                    && queryInput.text.trim() === surf.lastDispatchedQuery && surf.searched) {
                if (unified.item) unified.item.open(surf.unifiedResults[unified.item.cursor])
                else if (surf.topResult) surf.openTop()
                else surf.commitCurrentQuery()
                return
            }
            debounce.stop()
            surf.runSearch()
            surf.commitCurrentQuery()
            if (!surf.searchProvider && surf.activateTopOnEnter) surf.openTop()
        }
    }

    // ── visible exit (audit fix: Esc was the only door out) + the search field ──
    BackAction {
        id: searchBack
        objectName: surf.chromeObjectNamePrefix + "Back"
        x: surf.phoneNarrow ? 16 : theme.margin
        y: surf.phoneNarrow ? 14 : field.y + (field.height - height) / 2
        onTriggered: { surf.cancelAllRequests(); surf.commitCurrentQuery(); surf.backRequested() }
    }
    Rectangle {
        id: field
        objectName: surf.chromeObjectNamePrefix + "Field"
        // The field stops short of the window-chrome cluster instead of running under it: both were
        // anchored to the same right margin, and their vertical bands overlapped by 12px, so the
        // minimize/fullscreen/power buttons sat on the field's top-right corner. Derived from the
        // chrome row's own width so it can never drift apart again.
        x: surf.phoneNarrow ? 16 : searchBack.x + searchBack.width + 20
        y: surf.phoneNarrow ? 72 : 44
        width: surf.phoneNarrow ? Math.max(0, surf.width - 32)
                                : surf.width - x - theme.margin - (winChrome.visible ? winChrome.width + 24 : 0)
        height: surf.phoneNarrow ? 56 : 72; radius: 16
        color: Qt.rgba(0, 0, 0, 0.30)
        border.width: surf.tvSearch && queryInput.activeFocus ? 2 : 1
        border.color: surf.tvSearch && queryInput.activeFocus ? theme.gold : theme.edge

        Canvas {
            id: glass; width: surf.phoneNarrow ? 19 : 21; height: width
            x: surf.phoneNarrow ? 15 : 22; anchors.verticalCenter: parent.verticalCenter
            onPaint: {
                var ctx = getContext("2d"); ctx.reset()
                ctx.strokeStyle = "#9a99a5"; ctx.lineWidth = 1.7; ctx.lineCap = "round"
                ctx.beginPath(); ctx.arc(9, 9, 6.3, 0, Math.PI * 2); ctx.stroke()
                ctx.beginPath(); ctx.moveTo(13.6, 13.6); ctx.lineTo(19.5, 19.5); ctx.stroke()
            }
        }
        TextInput {
            id: queryInput
            objectName: surf.searchInputObjectName
            anchors.left: glass.right; anchors.leftMargin: surf.phoneNarrow ? 10 : 15
            anchors.right: rightCluster.left; anchors.rightMargin: surf.phoneNarrow ? 4 : 14
            anchors.verticalCenter: parent.verticalCenter
            color: theme.ink; font.family: theme.display; font.pixelSize: surf.phoneNarrow ? 18 : 22
            clip: true; focus: true; selectByMouse: true
            activeFocusOnTab: surf.tvSearch
            Keys.onPressed: event => {
                if (!surf.tvSearch) return
                if (!Qt.inputMethod.visible && (event.key === Qt.Key_Select
                           || event.key === Qt.Key_Enter || event.key === Qt.Key_Return)) {
                    Qt.inputMethod.show()
                    event.accepted = true
                }
            }
            Keys.onDownPressed: event => {
                event.accepted = surf.tvSearch ? searchNav.handleTitleArrow(event) : !!unified.item
                if (!surf.tvSearch && unified.item) unified.item.move(1)
            }
            Keys.onUpPressed: event => {
                event.accepted = surf.tvSearch ? searchNav.handleTitleArrow(event) : !!unified.item
                if (!surf.tvSearch && unified.item) unified.item.move(-1)
            }
            onTextChanged: {
                surf.cancelSearch()
                if (unified.item) unified.item.reset()
                debounce.restart()
            }
            onAccepted: {
                if (!surf.androidHost) return
                Qt.inputMethod.commit()
                debounce.stop()
                surf.runSearch()
                surf.commitCurrentQuery()
                Qt.inputMethod.hide()
                if (!surf.tvSearch) queryInput.focus = false
            }
            Keys.onEscapePressed: { surf.cancelAllRequests(); surf.commitCurrentQuery(); surf.backRequested() }
        }
        Text {
            visible: queryInput.text.length === 0
            anchors.left: queryInput.left
            width: queryInput.width; clip: true
            anchors.verticalCenter: parent.verticalCenter
            text: surf.placeholder; color: theme.inkDimmer; font.family: theme.display
            font.pixelSize: surf.phoneNarrow ? 18 : 22
        }
        Row {
            id: rightCluster
            anchors.right: parent.right; anchors.rightMargin: surf.phoneNarrow ? 6 : 16
            anchors.verticalCenter: parent.verticalCenter; spacing: surf.phoneNarrow ? 0 : 12
            Rectangle {
                visible: queryInput.text.length > 0
                width: surf.phoneNarrow ? 44 : 26; height: width; radius: height / 2
                anchors.verticalCenter: parent.verticalCenter
                color: clearMa.containsMouse ? Qt.rgba(1,1,1,0.14) : Qt.rgba(1,1,1,0.06)
                Text { anchors.centerIn: parent; text: "×"; color: theme.inkDimmer; font.pixelSize: 14 }
                MouseArea { id: clearMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: { queryInput.text = ""; queryInput.forceActiveFocus() } }
                KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Clear search"; focusRadius: 13
                    onTriggered: { queryInput.text = ""; queryInput.forceActiveFocus() } }
            }
            Rectangle {
                visible: !surf.phoneNarrow
                width: escTxt.width + 16; height: 24; radius: 6
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"; border.width: 1; border.color: theme.edge
                Text { id: escTxt; anchors.centerIn: parent; text: "Esc"; color: theme.inkDimmer
                    font.family: theme.ui; font.pixelSize: 11; font.letterSpacing: 0.5 }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { surf.cancelAllRequests(); surf.backRequested() } }
                KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Exit search"; focusRadius: 6
                    onTriggered: { surf.cancelAllRequests(); surf.backRequested() } }
            }
        }
    }

    // ── content ──
    // Render structure deliberately mirrors BiblioSearch's Flickable (the surface that provably paints
    // through this same active-toggled Loader): an UNCLIPPED Top Match card carrying a SINGLE
    // layer.enabled effect (the cover shadow). The earlier divergence — a clipped card wrapping a
    // second full-fill MultiEffect blur backdrop — was the black-paint bug (a blurred FBO-backed layer
    // inside a freshly-activated Loader subtree never painted). No backdrop blur, no card clip, no
    // hairline workaround: match the proven painter, don't patch a broken one.
    Loader {
        id: unified
        active: surf.showingUnified
        anchors.top: field.bottom
        anchors.topMargin: 8
        anchors.bottom: parent.bottom
        anchors.bottomMargin: pageControls.visible ? pageControls.height + 8 : 0
        width: parent.width
        sourceComponent: UnifiedSearchResults {
            tvSearch: surf.tvSearch
            tvNavigator: searchNav
            results: surf.unifiedResults
            useEntryRowAspect: surf.searchMode !== "Biblio"
            formats: surf.resultFilters
            filter: surf.resultFilter
            status: surf.resultStatus
            actionLabel: surf.resultAction
            bottomInset: surf.bottomInset
            tvDockBottomInset: surf.tvSearch ? searchNav.tvDockBottomInset : 0
            accent: best?.series ? "#30465b" : "#592b30"
            emptyLabel: surf.searching ? qsTr("Searching…")
                : surf.unifiedPageGroups.some(group => !!group.error) ? "" : qsTr("No matches")
            onActivated: entry => surf.openItem(entry.data)
            onFilterSelected: index => {
                surf.resultFilter = index
                reset()
                surf.focusQuery()
            }
        }
    }
    Flow {
        id: pageControls
        visible: surf.showingUnified && surf.unifiedPageGroups.length > 0
        anchors.left: parent.left; anchors.right: parent.right
        anchors.margins: surf.phoneNarrow ? 16 : theme.margin
        anchors.bottom: parent.bottom; anchors.bottomMargin: surf.bottomInset + 8
        spacing: 8
        Repeater {
            model: surf.showingUnified ? surf.unifiedPageGroups : []
            KeyboardAction {
                id: pageControl
                required property var modelData
                objectName: "unifiedSearchMore_" + modelData.key
                enabled: !modelData.loading
                width: pageControlLabel.implicitWidth + 24; height: 44
                accessibleName: modelData.error ? qsTr("Retry %1").arg(modelData.group) : qsTr("More %1").arg(modelData.group)
                onTriggered: surf.searchProvider.loadMore(modelData.key)
                Rectangle { anchors.fill: parent; radius: 22; color: pageControl.interactionActive ? theme.glassHi : theme.glassTint; border.width: 1; border.color: theme.edge }
                Text {
                    id: pageControlLabel
                    anchors.centerIn: parent; text: pageControl.accessibleName
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                }
            }
        }
    }
    Flickable {
        id: scroll
        visible: !surf.showingUnified
        anchors.top: field.bottom; anchors.topMargin: surf.phoneNarrow ? 20 : 30
        anchors.left: parent.left; anchors.leftMargin: surf.phoneNarrow ? 16 : theme.margin
        anchors.right: parent.right; anchors.rightMargin: surf.phoneNarrow ? 16 : theme.margin
        anchors.bottom: parent.bottom; anchors.bottomMargin: 8 + surf.bottomInset
        clip: true
        contentWidth: width
        contentHeight: content.implicitHeight + 30
        boundsBehavior: Flickable.StopAtBounds
        pixelAligned: false
        ScrollBar.vertical: HouseScrollBar { flick: scroll }

        Column {
            id: content
            width: scroll.width
            spacing: 0

            // ── empty state = Harbor's extended view. Default: Recent + Try-a-genre + Surprise me.
            //    Picking a genre swaps THIS view for an inline, popularity-ranked browse grid. ──
            Column {
                width: parent.width; spacing: 0
                visible: surf.isEmpty

                // ===== INLINE GENRE BROWSE (replaces the default view while a genre is open) =====
                Column {
                    visible: surf.browseGenre.length > 0
                    width: parent.width; spacing: 0

                    Row {
                        spacing: 16
                        BackAction {                                     // subview exit → back to search
                            label: "Search"
                            labelSize: 13
                            anchors.verticalCenter: parent.verticalCenter
                            onTriggered: surf.closeGenre()
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text { text: "BROWSING"; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11
                                font.weight: Font.DemiBold; font.letterSpacing: 1.8 }
                            Text { text: surf.browseGenre; color: theme.ink; font.family: theme.display; font.pixelSize: 24 }
                        }
                    }
                    Item { width: 1; height: 24 }

                    Text {
                        visible: surf.browseLoading && surf.browseItems.length === 0
                        text: "Loading…"; color: theme.inkDimmer; font.family: theme.display
                        font.pixelSize: 18; topPadding: 16
                    }
                    Grid {
                        id: browseGrid
                        visible: surf.browseItems.length > 0
                        width: parent.width; columns: surf.phoneNarrow ? 1 : 6
                        columnSpacing: surf.phoneNarrow ? 0 : 22; rowSpacing: surf.phoneNarrow ? 12 : 26
                        property real cellW: (width - columnSpacing * (columns - 1)) / columns
                        property int currentIndex: surf.browseItems.length > 0 ? 0 : -1
                        focusPolicy: surf.browseItems.length > 0 ? Qt.TabFocus : Qt.NoFocus
                        Keys.onPressed: (event) => browseKeys.handle(event)
                        KeyboardCollectionController {
                            id: browseKeys; view: browseGrid; orientation: "grid"; columns: browseGrid.columns; count: surf.browseItems.length
                            positionIndexFn: function(index) { surf.keepSearchDelegateVisible(browseRepeater.itemAt(index)) }
                            onActivated: (index) => surf.openItem(surf.browseItems[index].data)
                        }
                        Repeater {
                            id: browseRepeater
                            model: surf.browseItems
                            delegate: Column {
                                id: browseCard
                                required property var modelData
                                required property int index
                                readonly property bool keyboardSelected: browseGrid.activeFocus && browseGrid.currentIndex === index
                                width: browseGrid.cellW; spacing: surf.phoneNarrow ? 0 : 9
                                PhoneSearchResult {
                                    visible: surf.phoneNarrow; width: parent.width
                                    entry: browseCard.modelData; keyboardSelected: browseCard.keyboardSelected
                                    onActivated: surf.openItem(browseCard.modelData.data)
                                }
                                Rectangle {
                                    visible: !surf.phoneNarrow
                                    width: parent.width; height: width * 1.5; radius: 8; clip: true; color: "#14131a"
                                    border.width: browseCard.keyboardSelected ? 2 : 0; border.color: theme.gold
                                    Image { anchors.fill: parent; source: modelData.cover ? modelData.cover : ""
                                        fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true }
                                    scale: bcMa.containsMouse ? 1.03 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                    MouseArea { id: bcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: surf.openItem(modelData.data) }
                                }
                                Text { visible: !surf.phoneNarrow; width: parent.width; text: modelData.title ? modelData.title : ""
                                    color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                                    elide: Text.ElideRight; maximumLineCount: 1 }
                                Text { visible: !surf.phoneNarrow; width: parent.width; text: modelData.subtitle ? modelData.subtitle : ""
                                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                    elide: Text.ElideRight; maximumLineCount: 1 }
                            }
                        }
                    }
                    Text {
                        visible: !surf.browseLoading && surf.browseItems.length === 0 && surf.browseError.length === 0
                        text: "Nothing here"; color: theme.inkDimmer; font.family: theme.display
                        font.pixelSize: 18; topPadding: 16
                    }
                }

                Text {
                    visible: surf.browseError.length > 0
                    text: surf.browseError
                    color: theme.inkDimmer
                    font.family: theme.ui
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }

                // ===== DEFAULT EMPTY VIEW =====
                Column {
                    visible: surf.browseGenre.length === 0
                    width: parent.width; spacing: 0

                    // RECENT SEARCHES — chip searches; ✕ removes (Harbor parity)
                    Text {
                        visible: surf.recent.length > 0
                        text: "RECENT SEARCHES"; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                        font.weight: Font.DemiBold; font.letterSpacing: 1.8
                    }
                    Item { visible: surf.recent.length > 0; width: 1; height: 16 }
                    Flow {
                        id: recentFlow
                        visible: surf.recent.length > 0
                        width: parent.width; spacing: 10
                        property int currentIndex: surf.recent.length > 0 ? 0 : -1
                        focusPolicy: surf.recent.length > 0 ? Qt.TabFocus : Qt.NoFocus
                        Keys.onPressed: (event) => recentKeys.handle(event)
                        KeyboardCollectionController {
                            id: recentKeys; view: recentFlow; orientation: "horizontal"; count: surf.recent.length; contextEnabled: true
                            onActivated: (index) => surf.fillAndSearch(surf.recent[index])
                            onContextRequested: (index) => surf.removeRecent(surf.recent[index])
                        }
                        Repeater {
                            id: recentRepeater
                            model: surf.recent
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool keyboardSelected: recentFlow.activeFocus && recentFlow.currentIndex === index
                                height: surf.phoneNarrow ? Math.max(48, rcLabel.implicitHeight + 16) : 40
                                radius: 999; width: surf.phoneNarrow ? recentFlow.width : rcRow.width + 30
                                color: rcMa.containsMouse || keyboardSelected ? Qt.rgba(1,1,1,0.10) : theme.glassTint
                                border.width: keyboardSelected ? 2 : 1; border.color: keyboardSelected ? theme.gold : theme.edge
                                MouseArea { id: rcMa; objectName: "searchRecentBody"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: surf.fillAndSearch(modelData) }
                                Row { id: rcRow; anchors.centerIn: parent; spacing: 8
                                    Text { id: rcLabel; text: modelData; color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                                        width: surf.phoneNarrow ? Math.max(0, recentFlow.width - 72) : implicitWidth
                                        wrapMode: surf.phoneNarrow ? Text.Wrap : Text.NoWrap
                                        anchors.verticalCenter: parent.verticalCenter }
                                    Rectangle { width: surf.phoneNarrow ? 44 : 20; height: width; radius: height / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: xMa.containsMouse ? Qt.rgba(1,1,1,0.18) : "transparent"
                                        Text { anchors.centerIn: parent; text: Qt.platform.os === "android" ? "×" : "✕"; color: theme.inkDimmer; font.pixelSize: 10 }
                                        MouseArea { id: xMa; objectName: "searchRecentRemove"; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: surf.removeRecent(modelData) } }
                                }
                            }
                        }
                    }
                    Item { visible: surf.recent.length > 0; width: 1; height: 36 }

                    // TRY A GENRE — a chip opens the inline browse grid above
                    Text {
                        visible: surf.genres.length > 0
                        text: "TRY A GENRE"; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                        font.weight: Font.DemiBold; font.letterSpacing: 1.8
                    }
                    Item { visible: surf.genres.length > 0; width: 1; height: 16 }
                    Flow {
                        id: genreFlow
                        visible: surf.genres.length > 0
                        width: parent.width; spacing: 10
                        property int currentIndex: surf.genres.length > 0 ? 0 : -1
                        focusPolicy: surf.genres.length > 0 ? Qt.TabFocus : Qt.NoFocus
                        Keys.onPressed: (event) => genreKeys.handle(event)
                        KeyboardCollectionController {
                            id: genreKeys; view: genreFlow; orientation: "grid"; columns: Math.max(1, Math.min(4, surf.genres.length)); count: surf.genres.length
                            onActivated: (index) => surf.openGenre(surf.genres[index])
                        }
                        Repeater {
                            id: genreRepeater
                            model: surf.genres
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool keyboardSelected: genreFlow.activeFocus && genreFlow.currentIndex === index
                                height: 44; radius: 999; width: surf.phoneNarrow ? genreFlow.width : gLbl.width + 36
                                color: gMa.containsMouse || keyboardSelected ? Qt.rgba(1,1,1,0.10) : theme.glassTint
                                border.width: keyboardSelected ? 2 : 1; border.color: keyboardSelected ? theme.gold : theme.edge
                                Text { id: gLbl; anchors.centerIn: parent; text: modelData
                                    color: gMa.containsMouse ? theme.ink : theme.inkDim
                                    font.family: theme.ui; font.pixelSize: 13 }
                                MouseArea { id: gMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: surf.openGenre(modelData) }
                            }
                        }
                    }
                    Item { visible: !surf.searchProvider; width: 1; height: 42 }

                    // SURPRISE ME — random genre → random top title → opens it
                    Item {
                        visible: !surf.searchProvider
                        width: parent.width; height: surf.phoneNarrow ? 44 : 24
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                            Text { visible: Qt.platform.os !== "android"; text: "✦"; color: surMa.containsMouse ? theme.gold : theme.inkDimmer; font.pixelSize: 14
                                anchors.verticalCenter: parent.verticalCenter }
                            Image { visible: Qt.platform.os === "android"; source: "../assets/icons/star.svg"; width: 14; height: 14
                                fillMode: Image.PreserveAspectFit; opacity: surMa.containsMouse ? 1.0 : 0.65
                                anchors.verticalCenter: parent.verticalCenter }
                            Text { text: surf.surprising ? "Picking…" : "Surprise me"
                                color: surMa.containsMouse ? theme.ink : theme.inkDim
                                font.family: theme.ui; font.pixelSize: 14
                                anchors.verticalCenter: parent.verticalCenter }
                        }
                        MouseArea { id: surMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: surf.doSurprise() }
                        KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Surprise me"; focusRadius: 8
                            onTriggered: surf.doSurprise() }
                    }
                }
            }

            // results state
            Column {
                objectName: "searchSurfaceResults"
                width: parent.width; spacing: 0
                visible: !surf.isEmpty

                Text {
                    visible: !!surf.topResult
                    text: "TOP MATCH"; color: theme.gold; font.family: theme.ui; font.pixelSize: 12
                    font.weight: Font.DemiBold; font.letterSpacing: 1.8
                }
                Item { visible: !!surf.topResult; width: 1; height: 14 }
                Rectangle {
                    id: topCard
                    // Automation identity (Lanista), same DiscoverBrowser.qml:727 precedent: keyed by
                    // the result's own data.id (theatre meta.id) or its title fallback, never index.
                    objectName: (topCard.m && topCard.m.title)
                                ? ("searchResult_" + String(topCard.m.data && topCard.m.data.id ? topCard.m.data.id : topCard.m.title))
                                : ""
                    visible: !!surf.topResult && !surf.phoneNarrow
                    property var m: surf.topResult || ({})
                    readonly property real artworkAspect: m.squareCover ? 1 : surf.coverAspect
                    readonly property bool retryOpen: surf.resultRequiresRetry(m)
                    width: parent.width; height: Math.max(210, topPresentation.active ? topPresentation.height + 56 : 0); radius: 18
                    color: theme.glassTint; border.width: 1; border.color: theme.edge

                    Item {                                   // cover-object (Biblio's mini dust-jacket)
                        id: tmCover
                        anchors.left: parent.left; anchors.leftMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: topPresentation.active ? 196 : topCard.artworkAspect === 1 ? 154 : 110
                        height: topPresentation.active ? topPresentation.height : width / topCard.artworkAspect
                        Loader {
                            id: topPresentation
                            objectName: "searchTopPresentation"
                            property var entry: topCard.m
                            active: !!surf.resultPresentation && !surf.phoneNarrow
                            width: parent.width
                            height: status === Loader.Ready && item ? (item as Item).implicitHeight : width
                            sourceComponent: surf.resultPresentation
                        }
                        Image {
                            id: tmImg; visible: !topPresentation.active; anchors.fill: parent
                            source: topCard.m && topCard.m.cover ? topCard.m.cover : ""
                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true
                            layer.enabled: surf.GraphicsInfo.api !== GraphicsInfo.Software
                            layer.effect: MultiEffect { shadowEnabled: true; shadowColor: Qt.rgba(0,0,0,0.7)
                                shadowBlur: 1.0; shadowVerticalOffset: 16; autoPaddingEnabled: true }
                        }
                        Rectangle { visible: !topPresentation.active && topCard.artworkAspect !== 1; anchors.left: parent.left; width: 8; height: parent.height; radius: 2
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.rgba(0,0,0,0.5) }
                                GradientStop { position: 0.6; color: Qt.rgba(0,0,0,0.05) }
                                GradientStop { position: 1; color: Qt.rgba(1,1,1,0.08) } } }
                    }
                    Column {
                        visible: !topPresentation.active
                        anchors.left: tmCover.right; anchors.leftMargin: 28
                        anchors.right: openBtn.left; anchors.rightMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10
                        Text { width: parent.width; text: topCard.m && topCard.m.title ? topCard.m.title : ""
                            color: theme.ink; font.family: theme.display; font.pixelSize: 32
                            elide: Text.ElideRight; maximumLineCount: 1 }
                        Text { width: parent.width
                            text: (topCard.m ? (topCard.m.meta || topCard.m.subtitle || "") : "").toUpperCase()
                            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                            font.letterSpacing: 1.0; elide: Text.ElideRight; maximumLineCount: 1 }
                        Text { visible: text.length > 0; width: parent.width
                            text: topCard.m && topCard.m.synopsis ? topCard.m.synopsis : ""
                            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13; lineHeight: 1.32
                            wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; opacity: 0.85 }
                    }
                    Rectangle {
                        id: openBtn
                        anchors.right: parent.right; anchors.rightMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: 116; height: 48; radius: 12; color: theme.gold
                        Row { anchors.centerIn: parent; spacing: 7
                            Text { visible: !topCard.retryOpen && !surf.primaryIcon.toString(); text: surf.primaryLabel; color: "#241a05"; font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold }
                            Text { visible: !topCard.retryOpen && !surf.primaryIcon.toString(); text: "›"; color: "#241a05"; font.pixelSize: 16 }
                            Image { visible: !topCard.retryOpen && !!surf.primaryIcon.toString(); width: 22; height: 22; source: topCard.m.selected ? "../assets/icons/lucide/circle-check.svg" : surf.primaryIcon }
                            Loader {
                                objectName: "searchTopRetryIcon"
                                width: 22; height: 22
                                active: topCard.retryOpen
                                visible: active
                                sourceComponent: MediaControlIcon { symbol: "retry"; color: "#241a05"; Accessible.ignored: true }
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: if (topCard.m) surf.openItem(topCard.m.data) }
                    }
                    MouseArea { anchors.fill: parent; z: -1; onClicked: if (topCard.m) surf.openItem(topCard.m.data) }
                    KeyboardAction {
                        id: topResultAction
                        objectName: "searchTopResultAction"
                        anchors.fill: parent; pointerEnabled: false; focusRadius: 18
                        accessibleName: topCard.retryOpen ? surf.resultActionName(topCard.m, true) : qsTr("Open top match")
                        onTriggered: surf.openTop()
                    }
                }
                Rectangle {
                    id: phoneTopCard
                    visible: surf.phoneNarrow && !!surf.topResult
                    width: parent.width
                    height: phoneTopContents.implicitHeight + 28
                    radius: 16; color: theme.glassTint
                    border.width: 1; border.color: theme.edge
                    Column {
                        id: phoneTopContents
                        x: 14; y: 14; width: parent.width - 28; spacing: 14
                        Item {
                            width: parent.width
                            height: Math.max(126, phoneTopDetails.implicitHeight)
                            Row {
                                anchors.fill: parent; spacing: 14
                                Rectangle {
                                    width: 84; height: width / topCard.artworkAspect; radius: 8; clip: true; color: "#14131a"
                                    Image { anchors.fill: parent; source: topCard.m.cover || ""
                                        fillMode: Image.PreserveAspectCrop; asynchronous: true }
                                }
                                Column {
                                id: phoneTopDetails
                                width: Math.max(0, parent.width - 98); spacing: 8
                                Text { width: parent.width; text: topCard.m.title || ""
                                    color: theme.ink; font.family: theme.display; font.pixelSize: 23
                                    wrapMode: Text.Wrap }
                                Text { width: parent.width
                                    text: (topCard.m.meta || topCard.m.subtitle || "").toUpperCase()
                                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                    wrapMode: Text.Wrap }
                                Text { visible: text.length > 0; width: parent.width
                                    text: topCard.m.synopsis || ""; color: theme.inkDim
                                    font.family: theme.ui; font.pixelSize: 13
                                    wrapMode: Text.Wrap; lineHeight: 1.3 }
                            }
                            }
                            MouseArea { anchors.fill: parent; onClicked: surf.openTop() }
                        }
                        Rectangle {
                            width: parent.width; height: 48; radius: 12; color: theme.gold
                            Text { visible: !topCard.retryOpen && !surf.primaryIcon.toString(); anchors.centerIn: parent; text: surf.primaryLabel + "  ›"
                                color: "#241a05"; font.family: theme.ui; font.pixelSize: 15
                                font.weight: Font.DemiBold }
                            MouseArea { anchors.fill: parent; onClicked: surf.openTop() }
                            Image { visible: !topCard.retryOpen && !!surf.primaryIcon.toString(); anchors.centerIn: parent; width: 22; height: 22; source: surf.primaryIcon }
                            Loader {
                                objectName: "searchPhoneTopRetryIcon"
                                anchors.centerIn: parent
                                width: 22; height: 22
                                active: phoneTopCard.visible && topCard.retryOpen
                                visible: active
                                sourceComponent: MediaControlIcon { symbol: "retry"; color: "#241a05"; Accessible.ignored: true }
                            }
                            KeyboardAction {
                                id: phoneTopResultAction
                                objectName: "searchPhoneTopResultAction"
                                anchors.fill: parent; pointerEnabled: false; focusRadius: 12
                                visible: !!surf.resultOpenFailure
                                accessibleName: surf.resultActionName(topCard.m, topCard.retryOpen)
                                onTriggered: surf.openTop()
                            }
                        }
                    }
                }
                Item { visible: !!surf.topResult; width: 1; height: 38 }

                // grouped sections (Movies / Series / Manga) — capped at one row until "See more"
                Repeater {
                    id: resultSections
                    model: surf.showingUnified ? [] : surf.groupedResults()
                    delegate: Column {
                        id: section
                        required property var modelData          // { group, items }
                        readonly property bool expanded: surf.expandedGroups.indexOf(modelData.group) >= 0
                        readonly property bool usingCustomLoading: !!surf.resultLoadingPresentation
                            && !surf.phoneNarrow && !!modelData.loading
                        readonly property bool showLoadingPresentation: usingCustomLoading && modelData.items.length === 0
                        function focusResult(id, kind) {
                            const index = secGrid.visibleItems.findIndex(entry =>
                                entry.data && String(entry.data.id) === id && String(entry.data.kind || "") === kind);
                            if (index < 0 || !secGrid.visible || !secGrid.enabled) return false;
                            secGrid.currentIndex = index;
                            secGrid.forceActiveFocus(Qt.TabFocusReason);
                            surf.keepSearchDelegateVisible(resultRepeater.itemAt(index));
                            return true;
                        }
                        function toggleExpanded() {
                            var g = section.modelData.group
                            var open = surf.expandedGroups.slice()
                            var at = open.indexOf(g)
                            if (at >= 0) open.splice(at, 1); else open.push(g)
                            surf.expandedGroups = open
                        }
                        width: parent.width; spacing: 0
                        Text {
                            objectName: "searchGroupHeading_" + (section.modelData.key || "")
                            text: modelData.group.toUpperCase() + (section.showLoadingPresentation
                                ? "" : "  ·  " + modelData.items.length)
                            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                            font.weight: Font.DemiBold; font.letterSpacing: 1.6
                        }
                        Item { width: 1; height: 16 }
                        Grid {
                            id: secGrid
                            objectName: "searchGroup_" + (section.modelData.key || section.modelData.group)
                            width: parent.width; columns: surf.phoneNarrow ? 1 : 6
                            columnSpacing: surf.phoneNarrow ? 0 : 22; rowSpacing: surf.phoneNarrow ? 12 : 26
                            property real cellW: surf.phoneNarrow ? width : surf.desktopResultCardWidth
                            readonly property var visibleItems: section.expanded ? section.modelData.items : section.modelData.items.slice(0, secGrid.columns)
                            property int currentIndex: visibleItems.length > 0 ? 0 : -1
                            focusPolicy: visibleItems.length > 0 ? Qt.TabFocus : Qt.NoFocus
                            Keys.onPressed: (event) => resultKeys.handle(event)
                            KeyboardCollectionController {
                                id: resultKeys; view: secGrid; orientation: "grid"; columns: secGrid.columns; count: secGrid.visibleItems.length
                                positionIndexFn: function(index) { surf.keepSearchDelegateVisible(resultRepeater.itemAt(index)) }
                                onActivated: (index) => surf.openItem(secGrid.visibleItems[index].data)
                            }
                            Repeater {
                                id: resultRepeater
                                model: secGrid.visibleItems
                                delegate: Column {
                                    id: resultCard
                                    required property var modelData
                                    required property int index
                                    readonly property bool keyboardSelected: secGrid.activeFocus && secGrid.currentIndex === index
                                    readonly property bool retryOpen: surf.resultRequiresRetry(modelData)
                                    Accessible.role: surf.resultOpenFailure ? Accessible.Button : Accessible.NoRole
                                    Accessible.name: surf.resultOpenFailure ? surf.resultActionName(modelData, retryOpen) : ""
                                    Accessible.onPressAction: {
                                        if (surf.resultOpenFailure && resultCard.visible && resultCard.enabled)
                                            surf.openItem(resultCard.modelData.data)
                                    }
                                    // Same keyed precedent as topCard above (DiscoverBrowser.qml:727): id-or-title, never index.
                                    objectName: modelData && modelData.title
                                                ? ("searchResult_" + String(modelData.data && modelData.data.id ? modelData.data.id : modelData.title))
                                                : ""
                                    width: secGrid.cellW; spacing: surf.phoneNarrow ? 0 : 9
                                    PhoneSearchResult {
                                        visible: surf.phoneNarrow; width: parent.width
                                        entry: resultCard.modelData; keyboardSelected: resultCard.keyboardSelected
                                        retryOpen: resultCard.retryOpen
                                        onActivated: surf.openItem(resultCard.modelData.data)
                                    }
                                    Loader {
                                        id: resultPresentation
                                        objectName: "searchGroupedPresentation_" + String(resultCard.modelData.data.id || resultCard.index)
                                        property var entry: resultCard.modelData
                                        active: !!surf.resultPresentation && !surf.phoneNarrow
                                        visible: active
                                        width: parent.width
                                        height: status === Loader.Ready && item ? (item as Item).implicitHeight : width
                                        sourceComponent: surf.resultPresentation
                                        Rectangle {
                                            anchors.fill: parent; visible: resultCard.keyboardSelected
                                            color: "transparent"; radius: 8; border.width: 2; border.color: theme.gold
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: surf.openItem(resultCard.modelData.data) }
                                    }
                                    Rectangle {
                                        visible: !surf.phoneNarrow && !resultPresentation.active
                                        width: parent.width; height: width / surf.coverAspect; radius: 8; clip: true; color: "#14131a"
                                        border.width: resultCard.keyboardSelected ? 2 : 0; border.color: theme.gold
                                        Image { anchors.fill: parent; source: modelData.cover ? modelData.cover : ""
                                            fillMode: modelData.squareCover ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                                            asynchronous: true; cache: true }
                                        Image { visible: !!modelData.selected; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 10; width: 24; height: 24; source: "../assets/icons/lucide/circle-check.svg" }
                                        scale: cardMa.containsMouse ? 1.03 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        MouseArea { id: cardMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: surf.openItem(modelData.data) }
                                    }
                                    Text { visible: !surf.phoneNarrow && !resultPresentation.active; width: parent.width; text: modelData.title ? modelData.title : ""
                                        color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                                        elide: Text.ElideRight; maximumLineCount: 1 }
                                    Text { visible: !surf.phoneNarrow && !resultPresentation.active; width: parent.width; text: modelData.subtitle ? modelData.subtitle : ""
                                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                                        elide: Text.ElideRight; maximumLineCount: 1 }
                                }
                            }
                        }
                        Row {
                            objectName: "searchLoadingRow_" + (section.modelData.key || "")
                            visible: section.showLoadingPresentation
                            width: parent.width
                            spacing: secGrid.columnSpacing
                            Accessible.role: Accessible.StaticText
                            Accessible.name: qsTr("Loading %1").arg(section.modelData.group)
                            Accessible.ignored: !visible
                            Repeater {
                                model: section.showLoadingPresentation ? secGrid.columns : 0
                                delegate: Loader {
                                    required property int index
                                    objectName: "searchLoading_" + (section.modelData.key || "") + "_" + index
                                    property string loadingKind: section.modelData.key || ""
                                    width: secGrid.cellW
                                    height: status === Loader.Ready && item ? (item as Item).implicitHeight : width
                                    sourceComponent: surf.resultLoadingPresentation
                                    Accessible.ignored: true
                                }
                            }
                        }
                        // See more / Show less — only when the group actually overflows one row
                        Item { visible: seeMorePill.visible; width: 1; height: 18 }
                        Rectangle {
                            id: seeMorePill
                            visible: modelData.items.length > secGrid.columns
                            height: surf.phoneNarrow ? 44 : 34; radius: height / 2
                            width: seeMoreRow.implicitWidth + 30
                            color: seeMoreMa.containsMouse ? theme.glassHi : theme.glassTint
                            border.width: 1; border.color: seeMoreMa.containsMouse ? Qt.rgba(0.94, 0.77, 0.29, 0.55) : theme.edge
                            Row {
                                id: seeMoreRow; anchors.centerIn: parent; spacing: 7
                                Text {
                                    text: section.expanded ? "Show less"
                                        : "See more · " + (section.modelData.items.length - secGrid.columns)
                                    color: seeMoreMa.containsMouse ? theme.gold : theme.inkDim
                                    font.family: theme.ui; font.pixelSize: 13
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text {
                                    text: section.expanded ? "▴" : "▾"
                                    color: seeMoreMa.containsMouse ? theme.gold : theme.inkDimmer
                                    font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                            MouseArea {
                                id: seeMoreMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: section.toggleExpanded()
                            }
                            KeyboardAction { anchors.fill: parent; pointerEnabled: false
                                accessibleName: section.expanded ? "Show less" : "See more"; focusRadius: 17
                                onTriggered: section.toggleExpanded()
                            }
                        }
                        Item { width: 1; height: surf.resultLoadingPresentation && !surf.phoneNarrow ? 24 : 34 }
                        Text {
                            objectName: "searchGroupStatus_" + (section.modelData.key || "")
                            visible: (!!section.modelData.loading && !section.usingCustomLoading)
                                || (!!section.modelData.error && surf.showGroupErrorText) || !!section.modelData.showEmpty
                            width: parent.width; wrapMode: Text.Wrap
                            text: (surf.showGroupErrorText && section.modelData.error) || (section.modelData.showEmpty
                                ? section.modelData.emptyText : qsTr("Searching…"))
                            color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 14
                        }
                        KeyboardAction {
                            id: pageMore
                            objectName: "searchMore_" + (section.modelData.key || "")
                            visible: !!surf.searchProvider && (!!section.modelData.hasMore || !!section.modelData.error)
                            enabled: !section.modelData.loading
                            width: 44; height: visible ? 44 : 0; focusRadius: 22
                            focusOnPointer: false
                            accessibleName: section.modelData.error ? "Retry " + section.modelData.group : "More " + section.modelData.group
                            onTriggered: surf.searchProvider.loadMore(section.modelData.key)
                            Rectangle { anchors.fill: parent; radius: 22; color: pageMore.interactionActive ? theme.glassHi : theme.glassTint; border.width: 1; border.color: theme.edge }
                            Text { anchors.centerIn: parent; text: section.modelData.error ? "↻" : "+"; color: theme.ink; font.pixelSize: 24 }
                        }
                    }
                }

                Text {
                    visible: surf.showSearchErrorSummary && surf.showingProviderError
                    text: surf.searchError
                    width: parent.width; wrapMode: Text.Wrap
                    color: theme.inkDimmer; font.family: theme.display
                    font.pixelSize: 18; topPadding: 30
                }
                Text {
                    visible: surf.showingNoResults
                    text: "No results"; color: theme.inkDimmer; font.family: theme.display
                    font.pixelSize: 20; topPadding: 30
                }
            }
        }
    }

    ScrollGlide { id: searchGlide; flick: scroll }
    KeyboardScrollController {
        id: searchScrollKeys; flick: scroll; glide: searchGlide; arrowScrolling: surf.tvSearch
    }

    // window chrome (fullscreen rule removed 2026-07-20): the canonical
    // minimize · fullscreen-toggle · power cluster every page carries.
    Row {
        id: winChrome
        objectName: surf.chromeObjectNamePrefix + "WindowControls"
        width: visible ? implicitWidth : 0
        z: 30
        visible: !surf.androidHost && !surf.phoneNarrow
        anchors.right: parent.right
        anchors.rightMargin: theme.margin
        y: 34
        spacing: 20
        Item {
            width: 22
            height: 22
            Image {
                anchors.fill: parent
                source: "../assets/icons/minimize.svg"
                sourceSize.width: 22
                sourceSize.height: 22
                fillMode: Image.PreserveAspectFit
                opacity: chromeMinMa.containsMouse ? 1.0 : 0.72
            }
            MouseArea {
                id: chromeMinMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: surf.minimizeRequested()
            }
            KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Minimize"; focusRadius: 4
                onTriggered: surf.minimizeRequested() }
        }
        Item {
            width: 22
            height: 22
            Image {
                anchors.fill: parent
                source: (typeof WindowMode !== "undefined" && WindowMode.shellWindowed)
                        ? "../assets/icons/fullscreen.svg"
                        : "../assets/icons/fullscreen-exit.svg"
                sourceSize.width: 22
                sourceSize.height: 22
                fillMode: Image.PreserveAspectFit
                opacity: fsMa.containsMouse ? 1.0 : 0.72
            }
            KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Toggle fullscreen"; focusRadius: 4
                onTriggered: surf.fullscreenRequested() }
            MouseArea {
                id: fsMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: surf.fullscreenRequested()
            }
        }
        Item {
            width: 22
            height: 22
            Image {
                anchors.fill: parent
                source: "../assets/icons/power.svg"
                sourceSize.width: 22
                sourceSize.height: 22
                fillMode: Image.PreserveAspectFit
                opacity: chromePowMa.containsMouse ? 1.0 : 0.72
            }
            KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Close Colosseum"; focusRadius: 4
                onTriggered: { surf.cancelAllRequests(); surf.closeRequested() } }
            MouseArea {
                id: chromePowMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { surf.cancelAllRequests(); surf.closeRequested() }
            }
        }
    }
}
