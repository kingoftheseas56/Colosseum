// WorldPage — the REUSABLE world-page shell (the doctrine's "lean board of distinct OS-widgets").
// A mode owner (A1 Comics/Manga · A2 Books · A3 Video/Music · A4 Theatre) instantiates THIS and
// declares their own widgets as children; the shell supplies the wallpaper hookup, the top bar
// (this medium's pill selected), page margins, and the vertical scroll. Widgets float as a board
// on the SAME persistent wallpaper — never a self-skinned sub-app.
//
//   WorldPage {
//       medium: "Comics"; backdrop: wall
//       FeaturedCarousel { ... }
//       ContinueRow      { ... }
//       TrendingTop10    { ... }
//       GenreMosaic      { ... }
//   }
//
// Content-row discipline lives with the instantiator: cap at ~two rows (Continue + Trending);
// vary widget TYPES instead of stacking rows.

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window

Item {
    id: world

    // Shared world-shell D-pad router. Child rails/grids keep first claim on arrows;
    // when they hit a boundary, the unaccepted key bubbles here and moves to the
    // nearest visible focus region in that direction (including the pinned TopBar).
    KeyboardSpatialNavigator {
        id: spatialNav
        root: world
        onBoundaryRequested: (key, fromItem) => {
            if (world.televisionMode && key === Qt.Key_Down && world.lifecycleActive)
                world.dockFocusRequested()
        }
        onLanded: (target, key) => {
            if (key === Qt.Key_Up || key === Qt.Key_Down)
                world.parkRow(target)
        }
    }

    // Rows park (world-feel Slice 8, the mock's "park"): after Up/Down lands focus, the page glides
    // so the landed row (its whole section, header included) sits just under the docked tab bar.
    // Landing on the tab bar parks the bar at the top; anything above the tab bar (the carousel)
    // returns the page to its top. A row taller than the room below the dock parks the landed
    // item itself instead.
    readonly property real parkDockSpace: narrowPortrait ? Math.max(64, 4 + tabDock.height + 10) : 64
    readonly property real parkGap: 14
    function _inside(item, ancestor) {
        for (var node = item; node; node = node.parent) {
            if (node === ancestor)
                return true
        }
        return false
    }
    function parkY(item) {
        if (!item || !world._inside(item, page.contentItem))
            return NaN
        var bar = world.tabBarSource
        var top = item.mapToItem(page.contentItem, 0, 0).y
        if (bar && bar.visible) {
            var barTop = bar.mapToItem(page.contentItem, 0, 0).y
            if (world._inside(item, bar))
                return barTop + world.dockedViewportInset - 12
            if (top + item.height <= barTop)
                return 0
        }
        var dock = bar && bar.visible ? world.parkDockSpace : 0
        var room = page.height + world.dockedViewportInset - dock - world.parkGap
        var anchor = item
        for (var node = item.parent; node && node !== page.contentItem && node !== board; node = node.parent) {
            if (node.height > room)
                break
            if (node.height > 0)
                anchor = node
        }
        return anchor.mapToItem(page.contentItem, 0, 0).y + world.dockedViewportInset - dock - world.parkGap
    }
    function parkRow(item) {
        var y = world.parkY(item)
        if (isFinite(y))
            pageGlide.glideTo(y)
    }
    // In TV mode the board's declaration order is the route, not the tab bar's
    // physical position in the scroller. Shared hero/Continue rows are still
    // first, even though the in-flow tab strip is drawn after them.
    property bool orderedKeyboardRoute: false
    property var keyboardRouteSections: null // optional sections inside a nested board
    readonly property bool tvTabRoute: orderedKeyboardRoute && televisionMode
    readonly property bool keyboardOnTabs: tabBarSource !== null
        && (tabBarSource.activeFocus || tabDock.activeFocus)

    function focusKeyboardTabs(reason) {
        if (!tabBarSource || !tabBarSource.visible)
            return false
        if (!tabsDocked && !spatialNav._centerVisibleThroughClips(tabBarSource)) {
            parkRow(tabBarSource)
            pageGlide.settleKeyboardGlide()
        }
        const bar = tabsDocked ? tabDock : tabBarSource
        bar.syncKeyboardIndex()
        bar.forceActiveFocus(reason)
        return bar.activeFocus
    }

    function returnToKeyboardTabs() {
        const focused = world.Window.window?.activeFocusItem
        if (!orderedKeyboardRoute || !lifecycleActive || !visible || keyboardOnTabs
                || !world._inside(focused, page.contentItem))
            return false
        if (tvTabRoute) {
            // GridView can give active focus to its selected delegate. Bookmark
            // the durable owner and its selection, not a recycled delegate.
            let owner = focused
            for (let node = focused; node && node !== page.contentItem; node = node.parent) {
                if (node.keyboardReturnOwner === true || node instanceof GridView || node instanceof ListView) {
                    owner = node
                    break
                }
            }
            keyboardSections.rememberTab(tabBarSource.currentTab, owner)
        }
        keyboardSections.clear()
        spatialNav.cancelNavigation("tabs")
        return focusKeyboardTabs(Qt.BacktabFocusReason)
    }

    function _landSection(item, key) {
        if (typeof item.keyboardFocusEntry === "function")
            return item.keyboardFocusEntry()
        return spatialNav._land(item, key, key === Qt.Key_Up ? Qt.BacktabFocusReason : Qt.TabFocusReason,
                                Number.MAX_VALUE)
    }

    function _enterSection(section, key) {
        if (!section.visible || !section.enabled || section === tabBarSource)
            return false
        if (typeof section.focusSlides === "function" && section.slides.length) {
            parkRow(section)
            section.focusSlides(key === Qt.Key_Up ? Qt.BacktabFocusReason : Qt.TabFocusReason)
            return section.activeFocus
        }
        const items = []
        spatialNav._appendFocusable(section, items, true)
        for (const item of items) {
            const owner = spatialNav._collectionFocusOwner(item)
            const selected = owner?.keyboardItemAtIndex?.(owner.currentIndex)
            if (_landSection(selected || item, key)) return true
            if (selected && selected !== item && _landSection(item, key)) return true
        }
        return false
    }

    function _enterTab() {
        const record = keyboardSections.tabEntries[tabBarSource.currentTab]
        if (record) {
            // Retained stops keep their item; a deferred tab can recreate a named owner.
            const item = spatialNav._eligible(record.item) ? record.item
                : record.name ? spatialNav.namedItem(record.name, board, true) : null
            if (item) {
                if (record.index >= 0 && item.currentIndex !== undefined) {
                    const index = record.identity && item.keyboardIndexForIdentity
                        ? item.keyboardIndexForIdentity(record.identity) : -1
                    const count = item.keyboardItems?.length ?? item.count
                    item.currentIndex = Math.max(0, Math.min((count ?? record.index + 1) - 1,
                                                             index < 0 ? record.index : index))
                    if (item.keyboardRevealIndex) item.keyboardRevealIndex(item.currentIndex)
                }
                if (_landSection(item, Qt.Key_Down)) return true
            }
        }
        for (const section of (keyboardRouteSections || board.children)) {
            if (_enterSection(section, Qt.Key_Down)) return true
        }
        return false
    }

    function _routeTvArrow(key) {
        if (!tvTabRoute || !lifecycleActive || !tabBarSource?.visible)
            return false
        if (keyboardOnTabs) {
            if (key === Qt.Key_Up) return topbar.focusFirst()
            if (key === Qt.Key_Down) {
                _enterTab()
                return true
            }
            return key === Qt.Key_Left || key === Qt.Key_Right // no lateral escape at the end pills
        }
        const focus = world.Window.window?.activeFocusItem
        if (key === Qt.Key_Down && world._inside(focus, topbar))
            return focusKeyboardTabs(Qt.TabFocusReason)
        if (key !== Qt.Key_Up && key !== Qt.Key_Down)
            return false
        pageGlide.settleKeyboardGlide()
        const order = keyboardRouteSections || board.children
        const index = order.findIndex(section => world._inside(focus, section))
        if (index < 0) return false
        // Children (including grids and carousel actions) keep first claim. For
        // an unhandled key, try another stop *within* this section before leaving it.
        const section = order[index]
        const local = spatialNav.targetFrom(spatialNav.activeItem(), key, section, true)
        if (local && _landSection(local, key)) return true
        if (key === Qt.Key_Down) {
            // A Discover wall can sit beside its filters rather than below them.
            // Follow its declared entry after the last filter, not the geometry.
            const stops = []
            spatialNav._appendFocusable(section, stops, true)
            const entry = stops.find(item => typeof item.keyboardFocusEntry === "function")
            if (entry && !entry.activeFocus && _landSection(entry, key)) return true
        }
        const step = key === Qt.Key_Up ? -1 : 1
        for (let i = index + step; i >= 0 && i < order.length; i += step) {
            if (_enterSection(order[i], key)) return true
        }
        if (key === Qt.Key_Up) return returnToKeyboardTabs()
        world.dockFocusRequested()
        return true
    }

    // An embedded board (e.g. Extensions) can own the TV route across both
    // the WorldPage and its surrounding header controls.
    property var tvArrowHandler: null
    Keys.onPressed: function(event) {
        if (televisionMode && tvArrowHandler && tvArrowHandler(event)) {
            event.accepted = true
            return
        }
        if (orderedKeyboardRoute && (televisionMode || !androidHost) && (event.key === Qt.Key_Escape
                || (televisionMode && event.key === Qt.Key_Back))) {
            if (world.returnToKeyboardTabs()) event.accepted = true
            else if (keyboardOnTabs) {
                world.homeRequested()
                event.accepted = true
            }
            return
        }
        if (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                && world._routeTvArrow(event.key)) {
            event.accepted = true
            return
        }
        // A routed world can receive its first arrow while the world root owns
        // focus. Use that ordinary key to land the declared entry region; the
        // next arrow then follows the region's own collection/scroll contract.
        if (spatialNav.isDirectionalKey(event.key)
                && spatialNav.activeItem() === world
                && world.initialFocusName.length > 0
                && spatialNav.focusNamed(world.initialFocusName)) {
            event.accepted = true
            return
        }
        // TV is not a global Tab chain. Preserve rail ownership and directional
        // row/viewport logic, including remembered return positions.
        event.accepted = spatialNav.handle(event)
    }
    Keys.onReleased: function(event) { spatialNav.handleRelease(event) }
    KeyboardSectionCoordinator { id: keyboardSections }

    property Item backdrop                    // the persistent wallpaper (set post-load by the host; Glass is null-safe)
    readonly property var keyboardSectionCoordinator: keyboardSections
    readonly property string automationFocusedObject: spatialNav.automationActiveFocusIdentity
    readonly property bool automationFocusedObjectFullyVisible: spatialNav.automationActiveFocusFullyVisible
    // Opt-in for the retained Discover routes. Other World tabs keep their
    // existing navigation behavior, including surfaces rebuilt on activation.
    property Item _retainedDiscover: null
    readonly property bool _discoverSelected: _retainedDiscover !== null
        && tabBarSource !== null && tabBarSource.currentTab === "discover"
    property Item _discoverFocus: null
    property var _discoverItems: null
    property real _discoverScrollY: 0
    property real _discoverTop: 0
    property real _discoverWidth: 0
    property real _discoverYOnReturn: NaN
    property bool _discoverReturning: false
    on_DiscoverSelectedChanged: if (!_discoverSelected) world._discardDiscoverReturn()
    function _discardDiscoverReturn() {
        _discoverFocus = null
        _discoverItems = null
        _discoverReturning = false
        _discoverYOnReturn = NaN
    }
    Connections {
        target: world._retainedDiscover && typeof NamedCollectionsProfileScope !== "undefined"
            ? NamedCollectionsProfileScope : null
        function onStoresChanged() { world._discardDiscoverReturn() }
    }
    function _trackDiscoverPosition() {
        if (!_discoverSelected || !visible || !lifecycleActive || _discoverReturning)
            return
        _discoverItems = _retainedDiscover.items
        _discoverScrollY = page.contentY
        _discoverTop = _retainedDiscover.y
        _discoverWidth = page.width
    }
    Connections {
        target: world._retainedDiscover
        function onYChanged() { world._trackDiscoverPosition() }
        function onItemsChanged() { world._trackDiscoverPosition() }
    }
    Connections {
        target: world._retainedDiscover ? world.Window.window : null
        function onActiveFocusItemChanged() {
            if (!world._discoverSelected || !world.visible || !world.lifecycleActive
                    || world._discoverReturning)
                return
            const item = target.activeFocusItem
            if (!item || item === world || !world._inside(item, world))
                return
            world._discoverFocus = world._inside(item, world._retainedDiscover)
                    || world._inside(item, world.tabBarSource) || world._inside(item, tabDock)
                ? item : null
        }
    }
    function _parkWorld() {
        keyboardSections.clear()
        if (world._discoverSelected && world._discoverItems) {
            world._discoverReturning = true
            world._discoverYOnReturn = NaN
        }
    }
    function _queueWorldReturn(focusTopbar) {
        if (world._discoverReturning && isNaN(world._discoverYOnReturn))
            world._discoverYOnReturn = page.contentY
        Qt.callLater(world._claimKeyboardFocus, focusTopbar)
    }
    function _claimKeyboardFocus(focusTopbar) {
        if (!world.visible || !world.lifecycleActive)
            return
        if (world._discoverReturning) {
            const sameItems = world._discoverItems === world._retainedDiscover.items
            const target = sameItems ? world._discoverFocus : null
            if (sameItems && world._discoverWidth === page.width && page.height > 0 && !page.moving
                    && world._discoverYOnReturn === page.contentY) {
                // Continue and Next Up can shrink while suspended. Use the
                // selected section's position after the board has laid out.
                board.forceLayout()
                const shift = world._discoverScrollY >= world._discoverTop
                    ? world._retainedDiscover.y - world._discoverTop : 0
                const minimum = page.originY - page.topMargin
                const maximum = Math.max(minimum,
                    page.originY + page.contentHeight - page.height + page.bottomMargin)
                page.contentY = Math.max(minimum, Math.min(maximum, world._discoverScrollY + shift))
            }
            world._discoverReturning = false
            world._discoverYOnReturn = NaN
            world._trackDiscoverPosition()
            const current = world.Window.window?.activeFocusItem
            // Discover gives its grid focus on activation. Respect any other
            // live control that has already taken focus during the return.
            const activationFocus = current === world
                || (current instanceof GridView && world._inside(current, world._retainedDiscover))
            if (!activationFocus && current && current.visible && current.enabled
                    && current.width > 0 && current.height > 0)
                return
            if (spatialNav._centerVisibleThroughClips(target)) {
                target.forceActiveFocus(Qt.OtherFocusReason)
                return
            }
            if (current && current !== world && current.visible && current.enabled)
                return
            // A retained virtual grid can outlive a saved poster's visible region.
            // Give its grid the keys without scrolling back to the clipped poster.
            if (world._inside(target, world._retainedDiscover)) {
                for (let owner = target.parent; owner && owner !== world._retainedDiscover; owner = owner.parent) {
                    if (owner instanceof GridView && spatialNav._centerVisibleThroughClips(owner)) {
                        owner.forceActiveFocus(Qt.OtherFocusReason)
                        return
                    }
                }
            }
        }
        world._trackDiscoverPosition()
        if (focusTopbar)
            world.focusEntry()
        else
            world.forceActiveFocus(Qt.TabFocusReason)
    }
    onLifecycleActiveChanged: {
        if (!lifecycleActive)
            world._parkWorld()
        else if (visible)
            world._queueWorldReturn(world.televisionMode)
    }
    onVisibleChanged: {
        if (!visible)
            world._parkWorld()
        else if (lifecycleActive)
            world._queueWorldReturn(world.televisionMode)
    }
    onEnabledChanged: if (!enabled) keyboardSections.clear()
    property string medium: ""               // which library pill reads as selected
    property bool topBarBackOnly: false       // Extensions: the bar keeps only Back and the page's name
    property string topBarObjectName: ""
    property bool topBarTrackersEnabled: true
    property bool topBarUtilityActionsInPicker: false
    property string topBarTitle: ""
    property string topBarTitleFont: ""
    property string topBarSubtitle: ""
    property string initialFocusName: ""
    // Main binds this to the current world. Bare page harnesses keep the default true, while
    // retained hidden worlds can stop timers, paging and refresh work without being destroyed.
    property bool lifecycleActive: true
    // A world is an ordinary keyboard entry point after the TopBar route opens it.
    // Claim focus on the next event-loop turn so the first D-pad key reaches the
    // world spatial router instead of dying on Main's hidden ignition item.
    focus: visible && lifecycleActive

    Timer {
        id: initialFocusTimer
        interval: 50
        repeat: true
        running: world.visible && world.lifecycleActive && world.initialFocusName.length > 0
        onTriggered: {
            // A user may navigate before this deferred initial landing runs.
            // Keep that child focus instead of stealing it back to the carousel.
            if (spatialNav.activeItem() !== world) {
                stop()
                return
            }
            if (spatialNav.focusNamed(world.initialFocusName))
                stop()
        }
    }
    // Host/layout seam shared by Tankoban, Biblio and Theatre. Writable for desktop viewport tests.
    property bool androidHost: Qt.platform.os === "android"
        || !!(world.Window.window && world.Window.window.phonePreviewActive === true)
    AdaptiveLayout {
        id: adaptive
        viewportWidth: world.width
        androidHost: world.androidHost
        desktopPresentation: world.androidHost
            && (!world.Window.window || world.Window.window.desktopPresentation !== false)
    }
    readonly property real pageMargin: narrowPortrait ? 14 : adaptive.pageMargin
    readonly property real outerPageMargin: narrowPortrait ? pageMargin : adaptive.outerPageMargin
    readonly property real headerOuterMargin: adaptive.headerMargin
    property real headerTopInset: adaptive.topInset
    // Host-owned chrome (the dock, phone tabs) that floats over the bottom of the board.
    readonly property bool narrowPortrait: Window.window && Window.window.narrowPortrait === true
    readonly property alias shellTopBar: topbar
    property real contentBottomInset: 0
    property real contentEndPadding: 0       // Extra scroll room for floating chrome, without clipping the viewport.
    property bool prominentScrollBar: false
    property bool glassScrollBar: false

    readonly property string layoutClass: adaptive.layoutClass
    // The global Explicit Content preference, threaded in by Main's world-loader onLoaded
    // (Task 7 Step 4). Worlds that own a Discover wall (Tankoban now; Theatre/Biblio via
    // Task 9) read this to drive the sexually-explicit-only gate. Default false so a bare
    // construct (the page harness, a cold world) stays conservative.
    property bool showExplicitContent: false
    readonly property bool televisionMode: {
        const w = world.Window.window
        return !!(w && w["televisionMode"] === true)
    }
    default property alias content: board.data

    function focusEntry() {
        if (!world.visible || !world.enabled || !world.lifecycleActive)
            return false
        if (world.televisionMode && topbar.focusFirst())
            return true
        world.forceActiveFocus(Qt.TabFocusReason)
        return world.activeFocus === true
    }
    signal dockFocusRequested()

    Keys.priority: Keys.AfterItem

    signal homeRequested()
    signal mediumSelected(string medium)     // tapped another pill → host switches world
    signal seriesRequested(string title)     // tapped a title tile → host opens its detail page
    signal bookRequested(var book)           // Biblio: tapped a book → host opens the BiblioBook detail
    signal genreRequested(string genreName)  // tapped a genre tile opens its GenrePage
    signal genreIndexRequested()             // tapped a genre widget's "Explore" → host opens the full genre index
    signal continueResumeRequested(var item) // Continue tile's center icon → host resumes the content
    signal continueDetailRequested(var item) // Continue tile elsewhere → host opens its detail view
    signal continueSeeAllRequested()         // Continue row's "See all ›" → host opens the scoped backlog page
    signal searchClicked()
    signal updateClicked()
    property alias updateAvailable: topbar.updateAvailable
    property alias updateUnseen: topbar.updateUnseen
    property alias updateReducedMotion: topbar.reducedMotion
    signal trackersClicked()                 // topbar third-party trackers door -> host opens the Sync Center
    property bool trackersActive: false
    signal settingsClicked()
    signal accountClicked(real anchorRight, real anchorBottom) // topbar account control -> anchored flyout
    signal wallpaperClicked()
    signal dlnaClicked(real anchorRight, real anchorBottom) // topbar "Share on your Wi-Fi" -> host flyout
    signal fullscreenClicked()               // topbar fullscreen toggle → host flips the shell (same door as F11)
    signal minimizeClicked()
    signal powerClicked()

    function focusStremioButton() { topbar.focusTrackersButton() }
    function focusTrackersButton() { topbar.focusTrackersButton() }

    Theme { id: theme }

    // absorb stray clicks so the home underneath never receives them
    MouseArea { anchors.fill: parent }

    // ---- pinned top bar (this medium selected; "‹ Home" shown) ----
    TopBar {
        id: topbar
        objectName: world.topBarObjectName
        backdrop: world.backdrop
        activeMedium: world.medium
        backOnly: world.topBarBackOnly
        pageTitle: world.topBarTitle
        pageTitleFont: world.topBarTitleFont
        pageSubtitle: world.topBarSubtitle
        lifecycleActive: world.lifecycleActive
        androidHost: world.androidHost
        x: world.headerOuterMargin; y: world.headerTopInset
        width: world.width - world.headerOuterMargin * 2
        onHomeRequested: world.homeRequested()
        onBoundaryArrowRequested: (key, fromItem) => {
            if (key === Qt.Key_Up && world.televisionMode && world.lifecycleActive)
                world.dockFocusRequested()
        }
        onMediumSelected: (m) => world.mediumSelected(m)
        onSearchClicked: world.searchClicked()
        onUpdateClicked: world.updateClicked()
        utilityActionsInPicker: world.topBarUtilityActionsInPicker
        trackersEnabled: world.topBarTrackersEnabled
        trackersActive: world.trackersActive
        onTrackersClicked: world.trackersClicked()
        onSettingsClicked: world.settingsClicked()
        onAccountClicked: (anchorRight, anchorBottom) =>
            world.accountClicked(anchorRight, anchorBottom)
        onWallpaperClicked: world.wallpaperClicked()
        onDlnaClicked: (anchorRight, anchorBottom) => world.dlnaClicked(anchorRight, anchorBottom)
        onFullscreenClicked: world.fullscreenClicked()
        onMinimizeClicked: world.minimizeClicked()
        onPowerClicked: world.powerClicked()
    }

    Component.onCompleted: if (world.televisionMode && world.visible && world.lifecycleActive)
        world._queueWorldReturn(true)

    // Read-only viewport seam for viewport-aware lazy shelves (LazyPosterShelf). These expose the
    // existing page Flickable's scroll offset and height WITHOUT adding a second vertical scroller or
    // touching the scroll controller — WorldPage stays the only vertical scroll owner.
    readonly property real viewportContentY: page.contentY
    readonly property real viewportHeight: page.height
    // The one vertical scroller itself, for content that must scroll WITH the page rather than
    // inside its own box (the Discover walls, world-feel Slice 7).
    readonly property Flickable pageFlickable: page
    property real boardTopPadding: 12
    readonly property real boardSectionSpacing: board.spacing

    // ---- the widget board (scrolls vertically) ----
    Flickable {
        id: page
        readonly property bool keyboardTabsOwnFocus: world.tvTabRoute && world.keyboardOnTabs
        readonly property Item shelfIndexHeaderHost: world.tabsHostIndex ? shelfIndexBelowTabs
            : topbar.shelfIndexHeaderHost
        function scrollIndexToTop() { pageGlide.toTop() }
        // Automation identity (Lanista): the production world board is the one vertical
        // scroll owner. World-qualified naming keeps Theatre/Biblio/Tankoban journeys
        // addressable without introducing a second scroller or a presentation shell.
        objectName: world.medium.length > 0 ? world.medium.toLowerCase() + "WorldScroll" : "worldPageScroll"
        anchors.left: parent.left; anchors.right: parent.right
        readonly property real undockedY: topbar.y + topbar.height
            + (world.televisionMode ? 18 : (adaptive.compactChrome ? 8 : 10))
        y: undockedY + world.dockedViewportInset
        // The board runs to the window's bottom edge, behind and beside the dock; the dock's
        // height comes back as scroll room so the last row can still be lifted clear of it
        // (Hemanth 2026-11-30: no dark band beside the dock).
        height: Math.max(0, world.height - y)
        contentWidth: width
        bottomMargin: world.narrowPortrait ? world.contentBottomInset : 0
        contentHeight: board.implicitHeight - world.dockedViewportInset + 50 + world.contentEndPadding
            + (world.narrowPortrait ? 0 : Math.max(world.contentBottomInset, spatialNav.tvDockBottomInset))
        clip: true
        pixelAligned: false
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: world._trackDiscoverPosition()
        onMovementStarted: world._discoverYOnReturn = NaN
        ScrollBar.vertical: HouseScrollBar {
            objectName: world.medium.length ? world.medium.toLowerCase() + "WorldScrollBar" : "worldPageScrollBar"
            flick: page
            showTrack: !world.androidHost
            prominent: world.prominentScrollBar
            glassStyle: world.glassScrollBar
        }
        // Soft top edge (2026-09-29): content leaving under the top bar fades out over 28px
        // instead of being sliced by the clip line mid-glyph (the catalogue name, "Popular").
        // Only layered once the page has scrolled, so the resting page renders as before.
        // MultiEffect needs the shader renderer. Its software-backend fallback
        // must keep the board visible rather than replacing it with a blank layer.
        layer.enabled: page.contentY > 0 && page.GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: pageTopFade
            // min 0.5 + spread 1.0 = smoothstep(0, 1, maskAlpha): the ramp passes through as-is
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        Column {
            id: board
            x: world.outerPageMargin
            // Move the clip edge, not the content on screen or its scroll offset.
            y: -world.dockedViewportInset
            width: world.width - world.outerPageMargin * 2
            topPadding: world.boardTopPadding; bottomPadding: 24
            spacing: adaptive.sectionSpacing
        }
    }

    // Alpha ramp for the page's soft top edge: clear at the clip line, opaque 28px below.
    Item {
        id: pageTopFade
        width: page.width; height: page.height
        visible: false
        layer.enabled: true
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 28 / Math.max(28, pageTopFade.height); color: "black" }
                GradientStop { position: 1.0; color: "black" }
            }
        }
    }

    ScrollGlide {
        id: pageGlide
        flick: page
        onWheelInput: world._discoverYOnReturn = NaN
    }
    // The world shell is the only vertical viewport for its board. Register
    // its keyboard face so nested collection boundaries can spend their
    // directional budget on this viewport before exporting to another route.
    KeyboardScrollController { id: pageKeys; flick: page; glide: pageGlide }

    // ---- the docked tab bar (world-feel Slice 8, the halfway mock's dock) ----
    // The world's own tab bar scrolls with the page. Once it slides under the TopBar, this
    // compact copy pins at the top of the board and the in-flow bar keeps its space, hidden.
    // A world opts in by pointing tabBarSource at its in-flow tab bar.
    property Item tabBarSource: null
    property bool insetDockedPortraitViewport: false
    readonly property real dockedViewportInset: insetDockedPortraitViewport && narrowPortrait && tabsDocked
        ? 4 + tabDock.height : 0
    readonly property Item dockedTabBar: tabDock
    readonly property bool tabsHostIndex: narrowPortrait && !topBarBackOnly
        && tabBarSource !== null && tabBarSource.indexSpace !== undefined
    // Keep the inline reservation stable while the single trigger moves into the dock.
    readonly property real indexSpace: tabsHostIndex && shelfIndexBelowTabs.width > 0 ? 50 : 0
    property string dockObjectName: medium.length > 0 ? medium.toLowerCase() + "TabDock" : "worldTabDock"
    property string dockTabPrefix: medium.length > 0 ? medium.toLowerCase() + "TabDock" : "worldTabDock"
    // Where the content column starts inside the board when a page puts a rail beside it (the
    // Discover sidebar): the docked bar then sits over that column, right of the rail, as in the
    // retractable concept (.dock left = margin + rail + gap, right = margin). 0 = full width.
    property real dockContentLeft: 0
    readonly property bool tabsDocked: {
        page.contentY;       // re-evaluate as the page scrolls
        if (world.insetDockedPortraitViewport && world.narrowPortrait) {
            board.implicitHeight;
            // Compare in undocked coordinates, independent of the clip edge.
            return !!world.tabBarSource && world.tabBarSource.visible && world.lifecycleActive
                && world.tabBarSource.mapToItem(board, 0, 0).y < page.contentY
        }
        page.contentHeight; // …and as content above the bar changes size
        if (!world.tabBarSource || !world.tabBarSource.visible || !world.lifecycleActive)
            return false
        return world.tabBarSource.mapToItem(world, 0, 0).y < page.y
    }
    Binding {
        target: world.tabBarSource
        property: "opacity"
        value: 0
        when: world.tabsDocked && world.tabBarSource !== null
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: world.tabBarSource
        property: "indexSpace"
        value: world.indexSpace
        when: world.tabsHostIndex
    }

    Row {
        id: shelfIndexBelowTabs
        objectName: "worldShelfIndexBelowTabs"
        parent: world.tabsHostIndex ? (world.tabsDocked ? tabDock : world.tabBarSource) : world
        readonly property bool indexDocked: world.tabsDocked
        readonly property real indexMaxWidth: parent.width
        anchors.left: parent.left
        y: !world.tabsHostIndex ? 0 : indexDocked ? (tabDock.height - height) / 2 : parent.stripHeight + 10
        visible: world.tabsHostIndex
    }

    WorldTabBar {
        id: tabDock
        objectName: world.dockObjectName
        tabPrefix: world.dockTabPrefix
        compact: true
        // Reserve the dock geometry before the jump crosses the pin line.
        leadingSpace: world.indexSpace > 0 ? 60 : 0
        anchors.left: parent.left; anchors.right: parent.right
        anchors.leftMargin: world.narrowPortrait ? world.outerPageMargin
            : world.dockContentLeft > 0 ? (world.androidHost && adaptive.desktopPresentation
            ? world.outerPageMargin : theme.margin) + world.dockContentLeft : 0
        anchors.rightMargin: world.narrowPortrait ? world.outerPageMargin
            : world.dockContentLeft > 0 ? (world.androidHost && adaptive.desktopPresentation
            ? world.outerPageMargin : theme.margin) : 0
        y: page.undockedY + 4
        visible: world.tabsDocked
        backdrop: world.backdrop
        track: page.contentY
        contentBackdrop: page
        contentTrack: page.contentY
        tabModel: world.tabBarSource ? world.tabBarSource.tabModel : []
        currentTab: world.tabBarSource ? world.tabBarSource.currentTab : ""
        onTabRequested: (tab) => { if (world.tabBarSource) world.tabBarSource.tabRequested(tab) }
    }
    // Keyboard focus follows the bar the user can see when it docks or undocks.
    onTabsDockedChanged: {
        var from = world.tabsDocked ? world.tabBarSource : tabDock
        var to = world.tabsDocked ? tabDock : world.tabBarSource
        if ((!world._retainedDiscover || (world.visible && world.lifecycleActive))
                && from && to && from.activeFocus) {
            to.keyboardIndex = from.keyboardIndex
            to.forceActiveFocus(Qt.OtherFocusReason)
        }
    }
}
