.pragma library

function isWithin(item, container) {
    var node = item
    while (node) {
        if (node === container)
            return true
        node = node.parent
    }
    return false
}

// Keep the actual Item, not its object name: recycled delegate names need not be unique.
function captureOpener(windowObject, container, invoker) {
    const item = invoker === undefined ? windowObject.activeFocusItem : invoker
    const valid = item && item !== windowObject.contentItem && item.visible && item.enabled
        && item.width > 0 && item.height > 0 && !isWithin(item, container)
    const pointer = valid && (item.activationFocusReason === Qt.MouseFocusReason
        || item.focusReason === Qt.MouseFocusReason)
    return { item: valid ? item : null, pointer: !!pointer }
}

function restoreOpener(snapshot, televisionMode, fallback) {
    const target = snapshot && snapshot.item
    const reason = !televisionMode && snapshot && snapshot.pointer
        ? Qt.MouseFocusReason : Qt.BacktabFocusReason
    if (target && target.visible && target.enabled && target.forceActiveFocus) {
        target.forceActiveFocus(reason)
        if (target.activeFocus)
            return true
    }
    return fallback ? fallback(reason) : false
}

function first(container, reason) {
    return focusInChain(container, container, true, reason)
}

function move(windowObject, container, forward) {
    var active = windowObject ? windowObject.activeFocusItem : null
    var seed = active && active.nextItemInFocusChain ? active : container
    return focusInChain(seed, container, forward, Qt.OtherFocusReason)
}

function focusInChain(seed, container, forward, reason) {
    if (!seed || !seed.nextItemInFocusChain)
        return false

    var candidate = seed
    for (var i = 0; i < 256; ++i) {
        candidate = candidate.nextItemInFocusChain(forward)
        if (!candidate || candidate === seed)
            break
        if (isWithin(candidate, container) && candidate.visible && candidate.enabled) {
            candidate.forceActiveFocus(reason)
            if (candidate.activeFocus) return true
        }
    }
    return false
}
