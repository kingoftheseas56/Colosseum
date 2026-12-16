// KeyboardSpatialNavigator — PlayStation-style spatial focus movement.
//
// The focused control remains the authority for keys it understands. Owners call
// handle() only for an arrow that bubbles out unaccepted; this navigator then picks
// the best visible focusable target in the requested visual direction. Direction
// alignment outranks raw distance, followed by lane overlap and primary/cross-axis
// distance. No candidate means "boundary": the key stays unaccepted for an outer
// owner to handle.
import QtQuick
import QtQuick.Window
import "KeyboardViewport.js" as Viewport
import "ScrollGlideRegistry.js" as GlideRegistry

Item {
    id: nav

    required property Item root
    property real minimumPrimaryDistance: 6
    // Up/Down rows (the mock's numbers): stops overlapping the current one by more than this are
    // not "below"/"above" it; stops whose edge gap is within the band of the nearest form its row.
    property real rowOverlapTolerance: 4
    property real rowBandTolerance: 24
    // Dense toolbars mix icon sizes and baselines. Within their common row,
    // Left/Right should take the adjacent stop, not skip to a better angle.
    property bool adjacentInRow: false
    property bool preserveEditableArrows: true
    // TV remotes have no Tab: Up/Down leave a single-line field (Left/Right keep the cursor).
    property bool editableVerticalExit: false
    property real scrollStep: 72
    // A target larger than a clip remains identifiable only when at least one
    // quarter of the viewport is visible on each oversized axis.
    property real identifiablePortionRatio: 0.25
    // Platform key repeat is the only repeat source.  A realization callback may
    // retain one pending landing, but it must belong to the current input
    // generation before it can focus anything.
    property int navigationGeneration: 0
    property int activeNavigationKey: -1
    property int heldNavigationKey: -1
    property bool navigationActive: false
    property var pendingNavigation: null
    property var pendingSectionReturn: null
    // Read-only runtime seam for assembled-app evidence. It reports the focused
    // semantic face by objectName, falling back to its accessible name when a
    // legacy control has no explicit automation id.
    // Both walk the whole item tree, so as live bindings they re-run on every child, focus and
    // geometry change: millions of calls while scrolling (profiled 2026-09-29). They are paid
    // for only where something reads them: automation sessions (AutomationFocusSeams, set by
    // the native host) and QML tests (no host, so on).
    readonly property bool automationSeamsEnabled: typeof AutomationFocusSeams === "undefined"
                                                   || AutomationFocusSeams === true
    readonly property string automationActiveFocusIdentity:
        nav.automationSeamsEnabled ? _automationFocusIdentity(nav.root) : ""
    readonly property bool automationActiveFocusFullyVisible:
        nav.automationSeamsEnabled && _automationFocusFullyVisible(nav.root)

    signal boundaryRequested(int key, Item fromItem)
    signal navigationCancelled(string reason)
    // A directional landing succeeded (the page's owner may park the landed row, WorldPage).
    signal landed(Item target, int key)

    visible: false
    width: 0
    height: 0

    Connections {
        target: nav.root
        function onActiveFocusChanged() {
            if (!nav.root || !nav.root.activeFocus)
                nav.cancelNavigation("focus")
        }
        function onVisibleChanged() {
            if (!nav.root || !nav.root.visible)
                nav.cancelNavigation("route")
        }
        function onEnabledChanged() {
            if (!nav.root || !nav.root.enabled)
                nav.cancelNavigation("route")
        }
    }

    function isDirectionalKey(key) {
        return key === Qt.Key_Up || key === Qt.Key_Down
            || key === Qt.Key_Left || key === Qt.Key_Right
    }

    function _isDescendant(item) {
        for (var node = item; node; node = node.parent) {
            if (node === nav.root)
                return true
        }
        return false
    }

    function _isEditable(item) {
        if (!item || !nav.preserveEditableArrows)
            return false
        return item.text !== undefined
            && item.cursorPosition !== undefined
            && (item.readOnly === undefined || item.readOnly === false)
    }

    function _eligible(item) {
        if (!item || !nav.root || !nav._isDescendant(item))
            return false

        var node = item
        while (node) {
            if (node.visible === false || node.enabled === false)
                return false
            if (node.opacity !== undefined && Number(node.opacity) <= 0.01)
                return false
            if (node === nav.root)
                break
            node = node.parent
        }
        if (node !== nav.root)
            return false

        if (Number(item.width) <= 0 || Number(item.height) <= 0)
            return false

        return true
    }

    function _rectIn(item, ancestor) {
        var p0 = item.mapToItem(ancestor, 0, 0)
        var p1 = item.mapToItem(ancestor, Number(item.width), Number(item.height))
        return {
            left: Math.min(p0.x, p1.x), right: Math.max(p0.x, p1.x),
            top: Math.min(p0.y, p1.y), bottom: Math.max(p0.y, p1.y)
        }
    }

    function _rectIntersectsPoint(item, point, root) {
        if (!item || item.visible === false || item.enabled === false
                || (item.opacity !== undefined && Number(item.opacity) <= 0.01))
            return false
        var rect = nav._rectIn(item, root)
        return point.x >= rect.left && point.x <= rect.right
            && point.y >= rect.top && point.y <= rect.bottom
    }

    function _coveredByHigherSibling(item) {
        if (!item || !nav.root)
            return false
        var center = item.mapToItem(nav.root, Number(item.width) / 2,
                                    Number(item.height) / 2)
        var branch = item
        while (branch && branch.parent) {
            var parent = branch.parent
            var siblings = parent.children || []
            var branchZ = Number(branch.z || 0)
            for (var i = 0; i < siblings.length; ++i) {
                var sibling = siblings[i]
                if (sibling !== branch && Number(sibling.z || 0) > branchZ
                        && nav._rectIntersectsPoint(sibling, center, nav.root))
                    return true
            }
            if (parent === nav.root)
                break
            branch = parent
        }
        return false
    }

    function _centerVisibleThroughClips(item) {
        if (!nav._eligible(item))
            return false

        for (var ancestor = item.parent; ancestor; ancestor = ancestor.parent) {
            if (ancestor.clip === true || ancestor === nav.root) {
                // mapToItem() does not expose Flickable content offsets as QML
                // binding dependencies. Read them explicitly so the assembled
                // visibility seam reevaluates when a viewport scrolls.
                var contentX = ancestor.contentX !== undefined ? Number(ancestor.contentX) : 0
                var contentY = ancestor.contentY !== undefined ? Number(ancestor.contentY) : 0
                if (!isFinite(contentX) || !isFinite(contentY))
                    return false
                var rect = nav._rectIn(item, ancestor)
                var viewportWidth = Number(ancestor.width)
                var viewportHeight = Number(ancestor.height)
                var targetWidth = rect.right - rect.left
                var targetHeight = rect.bottom - rect.top
                var oversizedWidth = targetWidth > viewportWidth + 0.000001
                var oversizedHeight = targetHeight > viewportHeight + 0.000001
                if (oversizedWidth) {
                    var overlapWidth = Math.min(rect.right, viewportWidth)
                        - Math.max(rect.left, 0)
                    if (overlapWidth < viewportWidth * nav.identifiablePortionRatio)
                        return false
                } else if (rect.left < -0.000001
                           || rect.right > viewportWidth + 0.000001) {
                    return false
                }
                if (oversizedHeight) {
                    var overlapHeight = Math.min(rect.bottom, viewportHeight)
                        - Math.max(rect.top, 0)
                    if (overlapHeight < viewportHeight * nav.identifiablePortionRatio)
                        return false
                } else if (rect.top < -0.000001
                           || rect.bottom > viewportHeight + 0.000001) {
                    return false
                }
            }
            if (ancestor === nav.root)
                break
        }
        return true
    }

    function _landingEligible(item) {
        return nav._centerVisibleThroughClips(item)
            && !nav._coveredByHigherSibling(item)
    }

    function _isFocusable(item, includeOffscreen) {
        if (!item || item === nav || item === nav.root)
            return false
        // The focus policy is a property read; eligibility maps geometry through every clipping
        // ancestor. Most of a page (text, images, plates) is never focusable, so ask the cheap
        // question first (~36k geometry checks per key press on Tankoban Comics before).
        var focusable = item.focusPolicy !== undefined ? item.focusPolicy !== Qt.NoFocus
                                                       : item.activeFocusOnTab === true
        // Collection owners hold keyboard focus, but their non-Tab action faces
        // still supply the per-item geometry for a spatial landing in that owner.
        if (!focusable && item.focusEnabled === false)
            focusable = nav._collectionFocusOwner(item) !== null
        if (!focusable)
            return false
        return includeOffscreen ? nav._eligible(item) : nav._landingEligible(item)
    }

    function _appendFocusable(node, result, includeOffscreen) {
        if (!node || node === nav || node.visible === false || node.enabled === false
                || node.keyboardSpatialExcluded === true)
            return 0

        var before = result.length
        var children = node.children || []
        for (var i = 0; i < children.length; i++)
            nav._appendFocusable(children[i], result, includeOffscreen)

        // Hand-built controls sometimes leave a legacy focusable wrapper around a
        // KeyboardAction. Prefer the deepest focusable face so one visual control is
        // one D-pad stop rather than two stacked stops at identical geometry.
        if (node !== nav.root && result.length === before && nav._isFocusable(node, includeOffscreen))
            result.push(node)
        return result.length - before
    }

    function focusableItems() {
        var result = []
        if (nav.root)
            nav._appendFocusable(nav.root, result)
        return result
    }

    function namedItem(name, scope, includeOffscreen) {
        if (!name || !nav.root)
            return null

        // An explicit named entry can name the collection owner itself, rather
        // than the deepest realized faces projected by focusableItems().
        var target = null
        function visit(node) {
            if (!node || target)
                return
            if (node.objectName === name
                    && nav._isFocusable(node, includeOffscreen)) {
                target = node
                return
            }
            var children = node.children || []
            for (var i = 0; i < children.length; ++i)
                visit(children[i])
        }
        visit(scope || nav.root)
        return target
    }

    function focusNamed(name, reason) {
        var target = nav.namedItem(name, nav.root, false)
        if (!target)
            return false
        if (target.focus !== undefined)
            target.focus = true
        target.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason)
        return target.activeFocus === true
    }

    function _activeItem(node) {
        if (!node || node === nav)
            return null
        var children = node.children || []
        for (var i = 0; i < children.length; i++) {
            var childActive = nav._activeItem(children[i])
            if (childActive)
                return childActive
        }
        return node.activeFocus === true ? node : null
    }

    function _semanticActiveItem(focused) {
        // Native/editable controls keep first claim even when nested inside a
        // collection-managed delegate. Semantic projection is only for the
        // owner after the actual focused control has declined the key.
        if (nav._isEditable(focused))
            return focused
        var owner = nav._collectionOwner(focused)
        if (owner && owner.currentIndex !== undefined) {
            var selected = owner.keyboardItemAtIndex
                ? owner.keyboardItemAtIndex(Number(owner.currentIndex))
                : (owner.itemAtIndex ? owner.itemAtIndex(Number(owner.currentIndex)) : null)
            if (selected)
                return selected
        }
        return focused
    }

    function activeItem() {
        var focused = nav.root ? nav._activeItem(nav.root) : null
        return nav._semanticActiveItem(focused)
    }

    function _automationFocusIdentity(node) {
        if (!node)
            return ""
        var children = node.children || []
        for (var i = 0; i < children.length; ++i) {
            var childIdentity = nav._automationFocusIdentity(children[i])
            if (childIdentity.length > 0)
                return childIdentity
        }
        if (node.activeFocus !== true)
            return ""
        if (node.objectName !== undefined && String(node.objectName).length > 0)
            return String(node.objectName)
        if (node.accessibleName !== undefined && String(node.accessibleName).length > 0)
            return String(node.accessibleName)
        return ""
    }

    function _automationFocusedNode(node) {
        if (!node)
            return null
        var children = node.children || []
        for (var i = 0; i < children.length; ++i) {
            var child = nav._automationFocusedNode(children[i])
            if (child)
                return child
        }
        return node.activeFocus === true ? node : null
    }

    function _automationFocusFullyVisible(node) {
        var focused = nav._automationFocusedNode(node)
        if (!focused)
            return false
        // Runtime evidence follows the same semantic projection as activeItem:
        // a focused collection owner is represented by its selected delegate.
        var semantic = nav._semanticActiveItem(focused)
        return nav._centerVisibleThroughClips(semantic || focused)
    }

    function beginNavigation(key) {
        if (!nav.isDirectionalKey(key))
            return nav.navigationGeneration
        if (nav.navigationActive && nav.activeNavigationKey !== key)
            nav.cancelNavigation("direction")
        // Every logical press, including platform autorepeat for the same key,
        // receives a fresh intent generation. Held-key identity is tracked
        // separately so only its terminal release cancels the active intent.
        nav.navigationGeneration += 1
        nav.navigationActive = true
        nav.activeNavigationKey = key
        nav.heldNavigationKey = key
        return nav.navigationGeneration
    }

    function isNavigationGenerationCurrent(generation, key) {
        if (!nav.navigationActive || Number(generation) !== nav.navigationGeneration)
            return false
        return key === undefined || key === null || nav.activeNavigationKey === key
    }

    function cancelNavigation(reason) {
        nav.navigationGeneration += 1
        nav.pendingNavigation = null
        nav.pendingSectionReturn = null
        nav.navigationActive = false
        nav.activeNavigationKey = -1
        nav.heldNavigationKey = -1
        nav.navigationCancelled(reason || "cancelled")
    }

    // Keep a single deferred landing slot.  This is intentionally not a queue:
    // every newer key replaces the prior intent, and release/focus/route loss
    // invalidates the generation before a realization callback can land.
    function deferLanding(target, key, reason, generation) {
        var token = generation === undefined ? nav.beginNavigation(key) : Number(generation)
        if (!nav.isNavigationGenerationCurrent(token, key) || !target)
            return false
        nav.pendingNavigation = { target: target, key: key,
                                  reason: reason === undefined ? Qt.OtherFocusReason : reason,
                                  generation: token }
        return true
    }

    function settlePendingLanding() {
        var pending = nav.pendingNavigation
        nav.pendingNavigation = null
        if (!pending || !nav.isNavigationGenerationCurrent(pending.generation, pending.key))
            return false
        if (pending.sectionOwner) {
            var owner = pending.sectionOwner
            var coordinator = pending.sectionCoordinator
            if (!owner || !nav.root || nav.root.visible === false || nav.root.enabled === false
                    || owner.visible === false || owner.enabled === false
                    || (owner.opacity !== undefined && Number(owner.opacity) <= 0.01)
                    || !Viewport.contains(nav.root, owner)
                    || nav._hasUnsupportedTransform(owner)) {
                if (coordinator && coordinator.clear)
                    coordinator.clear()
                nav.pendingSectionReturn = null
                return false
            }
            if (pending.revision !== undefined
                    && nav._collectionModelRevision(owner) !== pending.revision) {
                if (coordinator && coordinator.clear)
                    coordinator.clear()
                nav.pendingSectionReturn = null
                return false
            }
            var index = pending.index
            if (owner.keyboardIndexForIdentity && pending.identity) {
                var resolved = Number(owner.keyboardIndexForIdentity(pending.identity))
                if (resolved >= 0)
                    index = resolved
            }
            var target = owner.keyboardItemAtIndex ? owner.keyboardItemAtIndex(index)
                    : (owner.itemAtIndex ? owner.itemAtIndex(index) : owner.currentItem)
            if (!target || !nav._eligible(target)
                    || (pending.identity && nav._collectionIdentity(target) !== pending.identity)) {
                if (coordinator && coordinator.clear)
                    coordinator.clear()
                nav.pendingSectionReturn = null
                return false
            }
            nav.pendingSectionReturn = null
            var controller = nav._scrollControllerFor(owner)
            if (controller && controller.arrowScrolling === false)
                return false
            var sectionHorizontal = pending.key === Qt.Key_Left || pending.key === Qt.Key_Right
            var sectionFlick = nav._flickableOwner(target) || owner
            var ok = nav._land(target, pending.key, pending.reason,
                               nav._landingBudget(sectionFlick, sectionHorizontal,
                                   nav._directionalStep(owner, sectionHorizontal, controller)))
            if (ok && coordinator && coordinator.clear)
                coordinator.clear()
            return ok
        }
        var owner = nav._flickableOwner(pending.target)
        var controller = owner ? nav._scrollControllerFor(owner) : null
        var horizontal = pending.key === Qt.Key_Left || pending.key === Qt.Key_Right
        var budget = owner ? nav._landingBudget(owner, horizontal,
                                                nav._directionalStep(owner, horizontal, controller))
                           : nav.scrollStep
        if (controller && controller.arrowScrolling === false)
            return false
        return nav._land(pending.target, pending.key, pending.reason, budget)
    }

    function _collectionModelRevision(owner) {
        if (!owner)
            return undefined
        if (owner.keyboardModelRevision !== undefined)
            return Number(owner.keyboardModelRevision)
        if (owner.modelRevision !== undefined)
            return Number(owner.modelRevision)
        return undefined
    }

    function _scheduleSectionReturn(owner, index, identity, coordinator, key, reason) {
        var generation = nav.beginNavigation(key)
        nav.pendingSectionReturn = { owner: owner, index: index, identity: identity,
                                     coordinator: coordinator,
                                     revision: nav._collectionModelRevision(owner),
                                     key: key, reason: reason, generation: generation }
        nav.pendingNavigation = { sectionOwner: owner, index: index, identity: identity,
                                  sectionCoordinator: coordinator,
                                  revision: nav._collectionModelRevision(owner),
                                  key: key, reason: reason, generation: generation }
        Qt.callLater(nav.settlePendingLanding)
        return true
    }

    function handleRelease(event) {
        if (!event || !nav.isDirectionalKey(event.key))
            return false
        // Platform auto-repeat releases are not the terminal release. Native
        // owners may surface them while a held key is still active.
        if (event.isAutoRepeat === true)
            return true
        if (nav.navigationActive && nav.heldNavigationKey === event.key)
            nav.cancelNavigation("release")
        return true
    }

    // `cache` (a Map, optional) memoizes flick -> controller for one navigation step. An
    // unregistered flick costs a breadth-first walk of the whole tree, and targetFrom asks
    // once per candidate: ~1000 walks per key press on Tankoban Comics (4 s, profiled
    // 2026-09-29) without it.
    function _scrollControllerFor(flick, cache) {
        if (!nav.root || !flick)
            return null
        if (cache && cache.has(flick))
            return cache.get(flick)
        var found = Viewport.controllerFor(flick) || null
        if (!found && cache) {
            // One walk indexes every controller in the tree; later misses are answered by it.
            if (!cache.has(nav)) {
                cache.set(nav, true)
                var all = [nav.root]
                for (var k = 0; k < all.length; ++k) {
                    var n = all[k]
                    if (n !== nav && n.flick && n.lineStep !== undefined
                            && n.arrowScrolling !== undefined && !cache.has(n.flick))
                        cache.set(n.flick, n)
                    var kids = n.children || []
                    for (var j = 0; j < kids.length; ++j)
                        all.push(kids[j])
                }
            }
            found = cache.has(flick) ? cache.get(flick) : null
        } else if (!found) {
            var pending = [nav.root]
            for (var head = 0; head < pending.length && !found; ++head) {
                var node = pending[head]
                if (node !== nav && node.flick !== undefined && node.flick === flick
                        && node.lineStep !== undefined && node.arrowScrolling !== undefined) {
                    found = node
                    break
                }
                var children = node.children || []
                for (var i = 0; i < children.length; ++i)
                    pending.push(children[i])
            }
        }
        if (cache)
            cache.set(flick, found)
        return found
    }

    function _flickableOwner(item) {
        for (var node = item; node; node = node.parent) {
            if (Viewport.isFlickable(node))
                return node
            if (node === nav.root)
                break
        }
        return null
    }

    function _collectionOwner(item) {
        for (var node = item; node; node = node.parent) {
            if (node.keyboardReturnOwner === true
                    && node.keyboardIdentityForIndex !== undefined
                    && node.keyboardIndexForIdentity !== undefined)
                return node
            if (node === nav.root)
                break
        }
        return null
    }

    function _sectionCoordinator(owner) {
        return owner && owner.keyboardSectionCoordinator
                ? owner.keyboardSectionCoordinator : null
    }

    function _collectionIndex(owner, item) {
        var delegate = nav._collectionDelegate(owner, item)
        if (!delegate)
            return -1
        if (delegate.index !== undefined && isFinite(Number(delegate.index)))
            return Number(delegate.index)
        var identity = nav._collectionIdentity(delegate)
        return owner.keyboardIndexForIdentity && identity
            ? Number(owner.keyboardIndexForIdentity(identity)) : -1
    }

    function _collectionIdentity(item) {
        if (!item)
            return ""
        if (item.stableId !== undefined && item.stableId !== null && item.stableId !== "")
            return String(item.stableId)
        if (item.entry && item.entry.id !== undefined)
            return String(item.entry.id)
        if (item.slide) {
            if (item.slide.raw && item.slide.raw.id !== undefined)
                return String(item.slide.raw.id)
            if (item.slide.id !== undefined)
                return String(item.slide.id)
            if (item.slide.title !== undefined)
                return String(item.slide.title)
        }
        if (item.objectName !== undefined && item.objectName !== "")
            return String(item.objectName)
        return ""
    }

    // A spatial candidate is often a nested KeyboardAction, while collection
    // identity belongs to its delegate root. Walk the existing owner hierarchy
    // and use the delegate's index or identity seam; never scan the model.
    function _collectionDelegate(owner, item) {
        if (!owner || !item)
            return null
        for (var node = item; node && node !== owner; node = node.parent) {
            if (node.index !== undefined && isFinite(Number(node.index)))
                return node
            var identity = nav._collectionIdentity(node)
            if (identity && owner.keyboardIndexForIdentity
                    && Number(owner.keyboardIndexForIdentity(identity)) >= 0)
                return node
        }
        return null
    }

    function _collectionFocusOwner(item) {
        var owner = nav._collectionOwner(item)
        if (!owner || owner.keyboardReturnOwner !== true)
            return null
        return nav._collectionDelegate(owner, item) ? owner : null
    }

    function _collectionSemanticTarget(item) {
        var owner = nav._collectionFocusOwner(item)
        if (!owner)
            return item
        var index = nav._collectionIndex(owner, item)
        if (index < 0)
            return item
        var delegate = owner.keyboardItemAtIndex
            ? owner.keyboardItemAtIndex(index)
            : (owner.itemAtIndex ? owner.itemAtIndex(index) : owner.currentItem)
        return delegate || item
    }

    function _selectCollectionItem(owner, item) {
        var index = nav._collectionIndex(owner, item)
        if (index < 0)
            return false
        if (owner.currentIndex !== undefined)
            owner.currentIndex = index
        return owner.currentIndex === undefined || Number(owner.currentIndex) === index
    }

    function _rememberSectionTransition(fromItem, target) {
        var sourceOwner = nav._collectionOwner(fromItem)
        var targetOwner = nav._collectionOwner(target)
        if (!sourceOwner || !targetOwner || sourceOwner === targetOwner)
            return
        var coordinator = nav._sectionCoordinator(sourceOwner)
        if (!coordinator)
            coordinator = nav._sectionCoordinator(targetOwner)
        if (!coordinator || !coordinator.remember)
            return
        var sourceIndex = sourceOwner.currentIndex !== undefined
                ? Number(sourceOwner.currentIndex) : nav._collectionIndex(sourceOwner, fromItem)
        var identity = sourceOwner.keyboardIdentityForIndex(sourceIndex)
        var offset = sourceOwner.contentX !== undefined ? Number(sourceOwner.contentX) : 0
        coordinator.remember(sourceOwner, sourceIndex, identity, offset)
        nav._selectCollectionItem(targetOwner, target)
    }

    function _restoreSectionReturn(fromItem, key, reason) {
        if (key !== Qt.Key_Up)
            return false
        var currentOwner = nav._collectionOwner(fromItem)
        var coordinator = nav._sectionCoordinator(currentOwner)
        if (!currentOwner || !coordinator || !coordinator.returnRecord)
            return false
        var record = coordinator.returnRecord(currentOwner)
        if (!record || !record.owner)
            return false
        var owner = record.owner
        if (!nav.root || nav.root.visible === false || nav.root.enabled === false
                || owner.visible === false || owner.enabled === false
                || (owner.opacity !== undefined && Number(owner.opacity) <= 0.01)
                || !Viewport.contains(nav.root, owner)
                || nav._hasUnsupportedTransform(owner)) {
            coordinator.clear()
            return false
        }
        var ownerController = nav._scrollControllerFor(owner)
        if (ownerController && ownerController.arrowScrolling === false) {
            coordinator.clear()
            return false
        }
        var count = owner.keyboardItems && owner.keyboardItems.length !== undefined
                ? Number(owner.keyboardItems.length) : Number(owner.count || 0)
        var index = owner.keyboardIndexForIdentity
                ? Number(owner.keyboardIndexForIdentity(record.identity)) : -1
        if (index < 0 && count > 0)
            index = Math.max(0, Math.min(count - 1, Number(record.index)))
        if (index < 0 || count <= 0)
            return false
        if (owner.currentIndex !== undefined)
            owner.currentIndex = index
        if (owner.contentX !== undefined && isFinite(Number(record.offset))
                && Viewport.isFlickable(owner))
            Viewport.setPosition(owner, true, Number(record.offset))
        var target = owner.keyboardItemAtIndex ? owner.keyboardItemAtIndex(index)
                : (owner.itemAtIndex ? owner.itemAtIndex(index) : owner.currentItem)
        if (!target) {
            if (owner.keyboardRevealIndex)
                owner.keyboardRevealIndex(index)
            else if (owner.positionViewAtIndex)
                owner.positionViewAtIndex(index, owner.positionMode)
            target = owner.keyboardItemAtIndex ? owner.keyboardItemAtIndex(index)
                    : (owner.itemAtIndex ? owner.itemAtIndex(index) : owner.currentItem)
        }
        if (!target) {
            owner.forceActiveFocus(reason)
            if (nav._scheduleSectionReturn(owner, index, String(record.identity || ""),
                                           coordinator, key, reason))
                return true
        }
        if (!target || !nav._eligible(target) || nav._hasUnsupportedTransform(target)) {
            coordinator.clear()
            return false
        }
        if (owner.keyboardRevealIndex)
            owner.keyboardRevealIndex(index)
        else if (owner.positionViewAtIndex)
            owner.positionViewAtIndex(index, owner.positionMode)
        target = owner.keyboardItemAtIndex ? owner.keyboardItemAtIndex(index)
                : (owner.itemAtIndex ? owner.itemAtIndex(index) : target)
        if (target && !_centerVisibleThroughClips(target)) {
            var targetRect = nav._rectIn(target, owner)
            if (targetRect.left < 0 && owner.contentX !== undefined)
                owner.contentX += targetRect.left
            else if (targetRect.right > Number(owner.width) && owner.contentX !== undefined)
                owner.contentX += targetRect.right - Number(owner.width)
        }
        target = owner.keyboardItemAtIndex ? owner.keyboardItemAtIndex(index)
                : (owner.itemAtIndex ? owner.itemAtIndex(index) : target)
        // Rows park (WorldPage) can have scrolled the remembered section out of the page; bring it
        // back within the one-screen landing budget, gliding like any other landing.
        var before = []
        if (target && !nav._centerVisibleThroughClips(target)) {
            var plan = Viewport.revealPlan(target, nav.root, false)
            var pageFlick = nav._flickableOwner(owner.parent)
            if (plan !== null && pageFlick && nav._planAuthorized(plan)) {
                for (var p = 0; p < plan.length; ++p)
                    before.push({ flick: plan[p].flick, position: Viewport.position(plan[p].flick, false) })
                if (!Viewport.applyPlan(plan, false, nav._landingBudget(pageFlick, false, nav.scrollStep)))
                    before = []
            }
        }
        if (!target || !nav._centerVisibleThroughClips(target))
            return false
        var targetOwner = nav._collectionFocusOwner(target)
        if (targetOwner && nav._selectCollectionItem(targetOwner, target)) {
            targetOwner.forceActiveFocus(reason)
            nav._glideLanding(before, false)
            if (targetOwner.activeFocus === true) {
                coordinator.clear()
                nav.landed(target, key)
            }
            return targetOwner.activeFocus === true
        }
        target.forceActiveFocus(reason)
        nav._glideLanding(before, false)
        if (target.activeFocus === true) {
            coordinator.clear()
            nav.landed(target, key)
        }
        return target.activeFocus === true
    }

    function _rootDistanceForLocalDelta(flick, horizontal, localDelta) {
        if (!flick || !nav.root)
            return Math.abs(Number(localDelta))
        var before = flick.mapToItem(nav.root, 0, 0)
        var after = flick.mapToItem(nav.root,
            horizontal ? Number(localDelta) : 0,
            horizontal ? 0 : Number(localDelta))
        return horizontal ? Math.abs(after.x - before.x) : Math.abs(after.y - before.y)
    }

    // The world-feel mock's flow: the next stop within one screen lands on this key and its row
    // scrolls into view. Only a stop farther than a screen away is revealed a step at a time
    // (reading down long text). Before, any stop not already fully visible cost extra presses
    // that only scrolled while focus stayed put ("stuck on Explore", 2026-09-29).
    function _landingBudget(flick, horizontal, step) {
        var extent = horizontal ? Number(flick.width) : Number(flick.height)
        if (!isFinite(extent) || extent <= 0)
            return step
        return Math.max(step, nav._rootDistanceForLocalDelta(flick, horizontal, extent))
    }

    function _localDistanceForRootBudget(flick, horizontal, rootDistance) {
        var unit = nav._rootDistanceForLocalDelta(flick, horizontal, 1)
        return unit > 0.000001 ? Number(rootDistance) / unit : Number(rootDistance)
    }

    function _hasUnsupportedTransform(item) {
        for (var node = item; node; node = node.parent) {
            if (Math.abs(Number(node.rotation || 0)) > 0.000001)
                return true
            var transforms = node.transform
            if (transforms && transforms.length !== undefined) {
                for (var i = 0; i < transforms.length; ++i) {
                    var transform = transforms[i]
                    if (transform && (Math.abs(Number(transform.angle || 0)) > 0.000001
                            || Math.abs(Number(transform.rotation || 0)) > 0.000001))
                        return true
                }
            }
            if (node === nav.root)
                break
        }
        return false
    }

    function _blockedNestedPath(fromItem, owner, target) {
        for (var node = fromItem; node && node !== owner; node = node.parent) {
            if (!Viewport.isFlickable(node))
                continue
            var controller = nav._scrollControllerFor(node)
            if (controller && controller.arrowScrolling === false
                    && (!target || Viewport.contains(node.contentItem, target)))
                return true
        }
        return false
    }

    function _planAuthorized(plan) {
        for (var i = 0; i < plan.length; ++i) {
            var owner = plan[i].flick
            var controller = nav._scrollControllerFor(owner)
            if (controller && controller.arrowScrolling === false)
                return false
        }
        return true
    }

    function _directionalStep(flick, horizontal, controller) {
        var extent = horizontal ? Number(flick.width) : Number(flick.height)
        var configured = controller && controller.lineStep !== undefined
            ? Number(controller.lineStep) : Number(nav.scrollStep)
        if (!isFinite(extent) || !isFinite(configured) || extent <= 0 || configured <= 0)
            return 0
        var localStep = Math.min(configured, extent * 0.25)
        return nav._rootDistanceForLocalDelta(flick, horizontal, localStep)
    }

    function _rect(item) {
        var p0 = item.mapToItem(nav.root, 0, 0)
        var p1 = item.mapToItem(nav.root, Number(item.width), Number(item.height))
        var left = Math.min(p0.x, p1.x)
        var right = Math.max(p0.x, p1.x)
        var top = Math.min(p0.y, p1.y)
        var bottom = Math.max(p0.y, p1.y)
        return {
            left: left, right: right, top: top, bottom: bottom,
            cx: (left + right) / 2, cy: (top + bottom) / 2
        }
    }

    function _metric(fromRect, candidateRect, key, stableIndex) {
        var primary = 0
        var cross = 0
        var laneOverlap = false

        if (key === Qt.Key_Down) {
            primary = candidateRect.cy - fromRect.cy
            cross = Math.abs(candidateRect.cx - fromRect.cx)
            laneOverlap = candidateRect.right >= fromRect.left
                && candidateRect.left <= fromRect.right
        } else if (key === Qt.Key_Up) {
            primary = fromRect.cy - candidateRect.cy
            cross = Math.abs(candidateRect.cx - fromRect.cx)
            laneOverlap = candidateRect.right >= fromRect.left
                && candidateRect.left <= fromRect.right
        } else if (key === Qt.Key_Right) {
            primary = candidateRect.cx - fromRect.cx
            cross = Math.abs(candidateRect.cy - fromRect.cy)
            laneOverlap = candidateRect.bottom >= fromRect.top
                && candidateRect.top <= fromRect.bottom
        } else if (key === Qt.Key_Left) {
            primary = fromRect.cx - candidateRect.cx
            cross = Math.abs(candidateRect.cy - fromRect.cy)
            laneOverlap = candidateRect.bottom >= fromRect.top
                && candidateRect.top <= fromRect.bottom
        }

        if (primary < nav.minimumPrimaryDistance)
            return null
        return {
            alignment: nav.adjacentInRow && (key === Qt.Key_Left || key === Qt.Key_Right)
                ? (laneOverlap ? 0 : 1 + cross / Math.max(1, primary)) : cross / Math.max(1, primary),
            lanePenalty: laneOverlap ? 0 : 1,
            primary: primary,
            cross: cross,
            stableIndex: stableIndex
        }
    }

    function _metricBefore(a, b) {
        if (!b)
            return true
        var epsilon = 0.000001
        if (Math.abs(a.alignment - b.alignment) > epsilon)
            return a.alignment < b.alignment
        if (a.lanePenalty !== b.lanePenalty)
            return a.lanePenalty < b.lanePenalty
        if (Math.abs(a.primary - b.primary) > epsilon)
            return a.primary < b.primary
        if (Math.abs(a.cross - b.cross) > epsilon)
            return a.cross < b.cross
        return a.stableIndex < b.stableIndex
    }

    function targetFrom(fromItem, key, scope, includeOffscreen) {
        if (!fromItem || !nav.root || !nav.isDirectionalKey(key))
            return null
        var items = []
        nav._appendFocusable(scope || nav.root, items, includeOffscreen === true)
        var fromRect = nav._rect(fromItem)
        var vertical = key === Qt.Key_Up || key === Qt.Key_Down
        var rowPool = []
        // A viewport holding pure-scroll focus enters from the opposite edge,
        // rather than selecting relative to its large centre rectangle.
        if (Viewport.isFlickable(fromItem)) {
            if (key === Qt.Key_Down) { fromRect.cy = fromRect.top; fromRect.bottom = fromRect.top }
            if (key === Qt.Key_Up) { fromRect.cy = fromRect.bottom; fromRect.top = fromRect.bottom }
            if (key === Qt.Key_Right) fromRect.cx = fromRect.left
            if (key === Qt.Key_Left) fromRect.cx = fromRect.right
        }
        var sourceOwner = nav._collectionOwner(fromItem)
        var sourceIndex = sourceOwner ? nav._collectionIndex(sourceOwner, fromItem) : -1
        var bestItem = null
        var bestMetric = null
        var controllerCache = new Map()
        for (var i = 0; i < items.length; i++) {
            var candidate = items[i]
            if (candidate === fromItem)
                continue
            // A selected collection delegate is the semantic stop. Its nested
            // buttons are visual faces of that same stop; landing one of them
            // would report success while leaving the owner/index unchanged and
            // swallow the directional boundary. Preserve lateral/vertical
            // movement to another collection index, but skip same-owner faces.
            var candidateOwner = sourceOwner ? nav._collectionOwner(candidate) : null
            if (sourceOwner && candidateOwner === sourceOwner && sourceIndex >= 0
                    && nav._collectionIndex(candidateOwner, candidate) === sourceIndex)
                continue
            if (!nav._candidateAllowed(candidate, includeOffscreen === true, controllerCache))
                continue
            if (includeOffscreen && Viewport.revealPlan(candidate, nav.root,
                    key === Qt.Key_Left || key === Qt.Key_Right) === null)
                continue
            if (vertical) {
                // Up/Down scroll the page vertically only, so a stop cut off at the side of its
                // rail can never be revealed by them (the mock never offers rail items past the
                // rail's edge); only stops fully visible across the page count.
                if (includeOffscreen && !nav._crossAxisVisible(candidate))
                    continue
                if (candidate.keyboardHeaderLink === true
                        && (key === Qt.Key_Down || !nav._withinHeaderRow(fromItem, candidate)))
                    continue
                var rowRect = nav._rect(candidate)
                var gap = key === Qt.Key_Down ? rowRect.top - fromRect.bottom
                                              : fromRect.top - rowRect.bottom
                if (gap >= -nav.rowOverlapTolerance)
                    rowPool.push({ item: candidate, rect: rowRect, gap: gap })
                continue
            }
            var metric = nav._metric(fromRect, nav._rect(candidate), key, i)
            if (metric && nav._metricBefore(metric, bestMetric)) {
                bestMetric = metric
                bestItem = candidate
            }
        }
        return vertical ? nav._nearestRowTarget(rowPool, fromRect) : bestItem
    }

    function _crossAxisVisible(item) {
        for (var ancestor = item.parent; ancestor; ancestor = ancestor.parent) {
            if (ancestor.clip === true || ancestor === nav.root) {
                var rect = nav._rectIn(item, ancestor)
                var width = Number(ancestor.width)
                if (rect.right - rect.left <= width + 0.000001
                        && (rect.left < -0.5 || rect.right > width + 0.5))
                    return false
            }
            if (ancestor === nav.root)
                break
        }
        return true
    }

    function _withinHeaderRow(item, headerLink) {
        var row = headerLink.keyboardHeaderRow
        if (!row)
            return true
        for (var node = item; node; node = node.parent) {
            if (node === row)
                return true
        }
        return false
    }

    // Up/Down follow the world-feel mock: the nearest row in that direction first (every stop
    // whose edge gap is within rowBandTolerance of the closest), then within it a stop sharing
    // the current stop's lane, else the one closest horizontally. Scoring by alignment first let
    // a far but perfectly aligned stop (a column of right-aligned "Explore" links) beat the row
    // directly below, and preferring the lane across rows skipped a sparse row off to the side.
    function _nearestRowTarget(allStops, fromRect) {
        if (allStops.length === 0)
            return null
        var nearestGap = allStops[0].gap
        for (var i = 1; i < allStops.length; ++i)
            nearestGap = Math.min(nearestGap, allStops[i].gap)
        var row = allStops.filter(function(stop) {
            return stop.gap <= nearestGap + nav.rowBandTolerance
        })
        var lane = row.filter(function(stop) {
            return stop.rect.right >= fromRect.left && stop.rect.left <= fromRect.right
        })
        var pool = lane.length > 0 ? lane : row
        var best = null
        var bestCross = 0
        for (var j = 0; j < pool.length; ++j) {
            var cross = Math.abs(pool[j].rect.cx - fromRect.cx)
            if (!best || cross < bestCross - 0.000001) {
                best = pool[j].item
                bestCross = cross
            }
        }
        return best
    }

    function _candidateAllowed(candidate, includeOffscreen, controllerCache) {
        if (!candidate || nav._hasUnsupportedTransform(candidate))
            return false
        var owner = nav._flickableOwner(candidate)
        var controller = owner ? nav._scrollControllerFor(owner, controllerCache) : null
        if (controller && controller.arrowScrolling === false)
            return false
        return includeOffscreen ? nav._eligible(candidate) : nav._landingEligible(candidate)
    }

    function _verticalExit(item, key) {
        // TextInput-based fields have no lineCount; TextEdit/TextArea keep their arrows.
        return nav.editableVerticalExit && item.lineCount === undefined
            && (key === Qt.Key_Up || key === Qt.Key_Down)
    }

    function moveFrom(fromItem, key) {
        if (!nav.isDirectionalKey(key) || !fromItem
                || (nav._isEditable(fromItem) && !nav._verticalExit(fromItem, key)))
            return false
        if (nav._hasUnsupportedTransform(fromItem))
            return false
        var horizontal = key === Qt.Key_Left || key === Qt.Key_Right
        var forward = key === Qt.Key_Down || key === Qt.Key_Right
        var reason = (key === Qt.Key_Up || key === Qt.Key_Left)
            ? Qt.BacktabFocusReason : Qt.TabFocusReason
        if (nav._restoreSectionReturn(fromItem, key, reason))
            return true
        var ownedViewport = false
        var blockedViewport = false
        // Exhaust each owning viewport before exporting into unrelated chrome.
        // Indexed collections still consume their arrows before this handler.
        for (var owner = fromItem; owner; owner = owner.parent) {
            if (Viewport.isFlickable(owner) && Viewport.contains(nav.root, owner)) {
                ownedViewport = true
                var controller = nav._scrollControllerFor(owner)
                if (controller && controller.arrowScrolling === false) {
                    blockedViewport = true
                    continue
                }
                var step = nav._directionalStep(owner, horizontal, controller)
                var local = nav.targetFrom(fromItem, key, owner.contentItem, false)
                if (!local)
                    local = nav.targetFrom(fromItem, key, owner.contentItem, true)
                if (local && nav._land(local, key, reason,
                                       nav._landingBudget(owner, horizontal, step))) {
                    nav._rememberSectionTransition(fromItem, local)
                    return true
                }
                if (nav._blockedNestedPath(fromItem, owner, local))
                    continue
                if (step > 0 && Viewport.setPosition(owner, horizontal,
                        Viewport.position(owner, horizontal)
                        + ((key === Qt.Key_Up || key === Qt.Key_Left) ? -1 : 1)
                        * nav._localDistanceForRootBudget(owner, horizontal, step))) {
                    // The step is the complete budget for this event. A target that
                    // becomes visible after the write lands on the next key, avoiding
                    // a second reveal in the same transition.
                    if (!nav._centerVisibleThroughClips(fromItem))
                        owner.forceActiveFocus(reason)
                    return true
                }
            }
            if (owner === nav.root)
                break
        }
        if (blockedViewport)
            return false
        var target = nav.targetFrom(fromItem, key)
        if (!target)
            target = nav.targetFrom(fromItem, key, nav.root, true)
        if (!target) {
            nav.boundaryRequested(key, fromItem)
            return false
        }
        // A rejected transform is a disallowed operation, not an over-budget
        // reveal. Never fall through to the raw destination-owner write.
        if (nav._hasUnsupportedTransform(target))
            return false
        var targetOwner = nav._flickableOwner(target)
        if (targetOwner && Viewport.contains(nav.root, targetOwner)) {
            var targetController = nav._scrollControllerFor(targetOwner)
            if (targetController && targetController.arrowScrolling === false)
                return false
            var targetStep = nav._directionalStep(targetOwner, horizontal, targetController)
            if (!nav._land(target, key, reason,
                           nav._landingBudget(targetOwner, horizontal, targetStep))) {
                if (targetStep > 0 && Viewport.setPosition(targetOwner, horizontal,
                        Viewport.position(targetOwner, horizontal)
                        + (forward ? 1 : -1)
                        * nav._localDistanceForRootBudget(targetOwner, horizontal, targetStep))) {
                    targetOwner.forceActiveFocus(reason)
                    return true
                }
                return false
            }
            nav._rememberSectionTransition(fromItem, target)
            return true
        }
        // A content viewport owns an exhausted directional boundary. Only an
        // explicit owner transition may export into unrelated chrome; the
        // default surface has no such transition.
        if (ownedViewport && key === Qt.Key_Down)
            return false
        return nav._land(target, key, reason, nav.scrollStep)
    }

    function _land(target, key, reason, maxDistance) {
        var horizontal = key === Qt.Key_Left || key === Qt.Key_Right
        if (maxDistance === undefined || !isFinite(Number(maxDistance)))
            maxDistance = nav.scrollStep
        if (nav._hasUnsupportedTransform(target))
            return false
        if (nav._coveredByHigherSibling(target))
            return false
        // A nested face can fit inside the viewport while its selected
        // collection delegate remains clipped. Reveal and validate the
        // semantic delegate first, then project focus back to the owner.
        var semanticTarget = nav._collectionSemanticTarget(target)
        var plan = Viewport.revealPlan(semanticTarget, nav.root, horizontal, horizontal ? null : nav.tvDockOccluder)
        if (plan === null)
            return false
        if (!nav._planAuthorized(plan))
            return false
        var before = []
        for (var p = 0; p < plan.length; ++p)
            before.push({ flick: plan[p].flick, position: Viewport.position(plan[p].flick, horizontal) })
        if (!Viewport.applyPlan(plan, horizontal, maxDistance))
            return false
        if (horizontal && nav.tvDockOccluder) {
            const dock = nav.tvDockOccluder
            const r = nav._rectIn(semanticTarget, dock)
            if (r.left < dock.width && r.right > 0 && r.bottom > 0 && r.top < dock.height) {
                const vertical = Viewport.revealPlan(semanticTarget, nav.root, false, dock)
                if (vertical && nav._planAuthorized(vertical)) Viewport.applyPlan(vertical, false)
            }
        }
        if (!nav._landingEligible(semanticTarget))
            return false
        // Collection-managed rails keep focus on their Flickable owner while delegates
        // remain semantic selection faces. Land the owner after the visible target has
        // passed policy/geometry checks; do not ask a non-focusable delegate to own focus.
        // A rail whose current item lives in the rail (not in the focused face) learns which of
        // its items the navigator landed on, so the next Left/Right continues from there.
        for (var railOwner = target; railOwner && railOwner !== nav.root; railOwner = railOwner.parent) {
            if (typeof railOwner.keyboardEnterAt === "function") {
                railOwner.keyboardEnterAt(target.mapToItem(null, Number(target.width) / 2, 0).x)
                break
            }
        }
        var collectionOwner = nav._collectionFocusOwner(target)
        if (collectionOwner && nav._selectCollectionItem(collectionOwner, target)) {
            collectionOwner.forceActiveFocus(reason)
            nav._glideLanding(before, horizontal)
            if (collectionOwner.activeFocus === true)
                nav.landed(target, key)
            return collectionOwner.activeFocus === true
        }
        target.forceActiveFocus(reason)
        nav._glideLanding(before, horizontal)
        if (target.activeFocus === true)
            nav.landed(target, key)
        return target.activeFocus === true
    }

    // A landing moved its viewports instantly; a vertical viewport with a ScrollGlide replays the
    // move as a glide so the page travels to the new row instead of jumping.
    function _glideLanding(before, horizontal) {
        if (horizontal)
            return
        for (var i = 0; i < before.length; ++i) {
            var glide = GlideRegistry.glideFor(before[i].flick)
            if (glide)
                glide.glideFrom(before[i].position)
        }
    }

    function move(key) {
        return nav.moveFrom(nav.activeItem(), key)
    }

    // Title pages declare their visual sections just as WorldPage declares its
    // board order. Child collection controllers still get each key first.
    function focusInSection(section, key, reason, fromItem) {
        if (!section || !section.visible || !section.enabled)
            return false
        if (typeof section.keyboardFocusEntry === "function" && section.keyboardFocusEntry(reason))
            return true
        const stops = []
        nav._appendFocusable(section, stops, true)
        const horizontal = key === Qt.Key_Left || key === Qt.Key_Right
        if (fromItem && !horizontal) {
            // Pick the section's facing edge first, then preserve the source lane.
            const source = nav._rect(fromItem)
            const rows = stops.filter(item => nav._crossAxisVisible(item)).map(item => {
                const rect = nav._rect(item)
                return { item: item, rect: rect, gap: key === Qt.Key_Up ? -rect.bottom : rect.top }
            })
            const closest = nav._nearestRowTarget(rows, source)
            if (closest && nav._land(closest, key, reason, Number.MAX_VALUE)) return true
        }
        for (const stop of stops) {
            if (nav._land(stop, key, reason, Number.MAX_VALUE)) return true
        }
        return false
    }

    // Normally the root supplies the window; a reader's Android chrome can be
    // reparented to a native child window that does not own the shell mode.
    property Item televisionModeHost: nav.root
    readonly property bool titleTvMode: nav.televisionModeHost?.Window.window?.televisionMode === true
    readonly property Item tvDockOccluder: titleTvMode ? nav.root?.Window.window?.tvDockOccluder ?? null : null
    readonly property real tvDockBottomInset: tvDockOccluder?.visible ? nav.root?.Window.window?.tvDockBottomInset ?? 0 : 0
    function availableBottom(flick, item) { return Viewport.dockBottom(flick, item, tvDockOccluder) }
    property bool titleReady: false
    property Item titlePrimary: null
    property Item titleEntrySection: null
    property var titleSections: []
    property bool _titleEntryPending: false
    onTitleReadyChanged: if (titleReady && _titleEntryPending) Qt.callLater(nav.finishTitleEntry)

    function focusTitleEntry() {
        if (!nav.titleTvMode) return false
        if (!nav.titleReady) {
            nav._titleEntryPending = true
            nav.root.forceActiveFocus(Qt.TabFocusReason)
            return true
        }
        return nav.finishTitleEntry()
    }

    function finishTitleEntry() {
        if (!nav.root.visible || !nav.root.enabled || !nav.titleTvMode || !nav.titleReady) return false
        if (nav._titleEntryPending && nav.activeItem() !== nav.root) {
            nav._titleEntryPending = false
            return false
        }
        nav._titleEntryPending = false
        const primary = nav.titlePrimary
        if (primary && nav._isFocusable(primary, true)
                && nav._land(primary, Qt.Key_Down, Qt.TabFocusReason, Number.MAX_VALUE))
            return true
        return nav.focusInSection(nav.titleEntrySection, Qt.Key_Down, Qt.TabFocusReason)
            || nav.focusInSection(nav.root, Qt.Key_Down, Qt.TabFocusReason)
    }

    // ComboBox consumes directional keys even while closed. Use the page route
    // until OK opens it, then leave Up/Down to the popup.
    function handleTitleChoice(event, control) {
        if (!nav.titleTvMode) return false
        if (!control.popup.visible && nav.isDirectionalKey(event.key))
            return nav.handleTitleArrow(event)
        const select = event.key === Qt.Key_Select
        if (control.popup.visible && !select) return false
        if (!select && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return false
        if (!event.isAutoRepeat) {
            if (!control.popup.visible) control.popup.open()
            else {
                const index = control.highlightedIndex
                control.popup.close()
                if (index >= 0) control.activated(index)
            }
        }
        return true
    }

    function handleTitleArrow(event) {
        if (!nav.titleTvMode || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false
        if (!nav.isDirectionalKey(event.key)) {
            // Some title actions are Controls.Button rather than KeyboardAction.
            // If the control did not accept OK, invoke its normal click path.
            if (event.key !== Qt.Key_Select && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                return false
            const button = nav._activeItem(nav.root)
            if (!button?.enabled || !button.visible || typeof button.click !== "function") return false
            if (!event.isAutoRepeat) button.click()
            return true
        }
        GlideRegistry.settleKeyboardGlides()
        const from = nav.activeItem()
        const key = event.key
        if (!from || (nav._isEditable(from) && !nav._verticalExit(from, key))) return false
        nav.beginNavigation(key)
        const vertical = key === Qt.Key_Up || key === Qt.Key_Down
        const step = key === Qt.Key_Up || key === Qt.Key_Left ? -1 : 1
        const reason = step < 0 ? Qt.BacktabFocusReason : Qt.TabFocusReason
        const order = nav.titleSections.filter(item => item && item.visible && item.enabled)
        const index = order.findIndex(section => Viewport.contains(section, from))
        const scope = index < 0 ? nav.root : order[index]
        const target = index >= 0 && from === scope ? null : nav.targetFrom(from, key, scope, true)
        if (target && nav._land(target, key, reason, Number.MAX_VALUE)) return true
        if (vertical && index >= 0) {
            for (let i = index + step; i >= 0 && i < order.length; i += step) {
                if (nav.focusInSection(order[i], key, reason, from)) return true
            }
        }
        // Do not let an exhausted title arrow scroll away from its focus stop.
        return true
    }

    function handle(event) {
        if (!event || !nav.isDirectionalKey(event.key))
            return false
        GlideRegistry.settleKeyboardGlides()
        event.accepted = false
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false
        nav.beginNavigation(event.key)
        if (!nav.move(event.key))
            return false
        event.accepted = true
        return true
    }
}
