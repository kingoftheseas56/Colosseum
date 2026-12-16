// KeyboardAction — one semantic input face for Colosseum's hand-built controls.
// Atomic controls route pointer, keyboard and accessibility through `triggered()`.
// Complex controls may set pointerEnabled=false and keep specialized pointer handlers.
import QtQuick
import QtQuick.Window

Item {
    id: action

    property string accessibleName: ""
    property string accessibleDescription: ""
    property bool focusEnabled: visible && enabled
    property bool pointerEnabled: true
    property bool focusOnPointer: true
    property Item pointerFocusTarget: null
    property int activationFocusReason: Qt.OtherFocusReason
    // PlayStation-style map: Enter is the universal primary action. Space remains
    // opt-in for controls whose native/scoped convention actually owns it.
    property bool spaceActivates: false
    property bool repeatActivates: true
    property bool contextEnabled: false
    property bool longPressEnabled: false
    property QtObject command: null
    property bool showFocusFrame: true
    readonly property bool televisionMode: {
        const w = action.Window.window
        return !!(w && w["televisionMode"] === true)
    }
    property real focusRadius: 10
    property real focusInset: -2
    // Retained for callers; the ring is always FocusRing's gold (one look everywhere).
    property color focusColor: Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.28)
    // Gold buttons (Watch / Read): FocusRing's dark gap keeps the gold ring visible.
    property bool focusPrimary: false
    property int cursorShape: Qt.PointingHandCursor

    readonly property bool hovered: hover.hovered
    readonly property bool pressed: primaryTap.pressed
    readonly property bool interactionActive: hovered || pressed || activeFocus

    signal triggered()
    signal contextRequested()
    signal longPressed()

    // Some visible delegates are clipped offscreen or are pointer-only faces.
    // Their explicit focusEnabled contract must also govern the native Tab chain.
    // Qt cannot revoke Tab focus on the active item. Keep it until focus moves,
    // then re-evaluate so an excluded face cannot re-enter the next traversal.
    focusPolicy: (action.focusEnabled || action.activeFocus) ? Qt.TabFocus : Qt.NoFocus

    function activate(focusReason) {
        if (!action.enabled || !action.visible)
            return false
        if (focusReason === Qt.MouseFocusReason && action.pointerFocusTarget)
            action.pointerFocusTarget.forceActiveFocus(focusReason)
        else if (action.focusEnabled && focusReason !== undefined
                && (focusReason !== Qt.MouseFocusReason || action.focusOnPointer))
            action.forceActiveFocus(focusReason)
        action.activationFocusReason = focusReason === undefined ? Qt.OtherFocusReason : focusReason
        // A pointer activation need not take focus. Expose its real invoker only
        // during dispatch so the shell can remember it without focusing the button.
        const window = action.Window.window
        const tracked = window && window.shellActivationItem !== undefined
        const previous = tracked ? window.shellActivationItem : null
        if (tracked) window.shellActivationItem = action
        try {
            if (action.command && action.command.invoke)
                return action.command.invoke(action)
            action.triggered()
            return true
        } finally {
            if (tracked) window.shellActivationItem = previous
        }
    }
    function requestContext(focusReason) {
        if (!action.enabled || !action.visible || !action.contextEnabled)
            return
        if (action.focusEnabled && focusReason !== undefined)
            action.forceActiveFocus(focusReason)
        action.contextRequested()
        return true
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Select
                || (action.spaceActivates && event.key === Qt.Key_Space)) {
            if (action.repeatActivates || !event.isAutoRepeat) action.activate(Qt.ShortcutFocusReason)
            event.accepted = true
            return
        }
        const menuKey = event.key === Qt.Key_Menu
        const shiftF10 = event.key === Qt.Key_F10
            && (event.modifiers & Qt.ShiftModifier) !== 0
        if (action.contextEnabled && (menuKey || shiftF10)) {
            action.requestContext(Qt.ShortcutFocusReason)
            event.accepted = true
        }
    }

    HoverHandler {
        id: hover
        enabled: action.pointerEnabled && action.enabled
        cursorShape: enabled ? action.cursorShape : undefined
    }

    TapHandler {
        id: primaryTap
        enabled: action.pointerEnabled && action.enabled
        acceptedButtons: Qt.LeftButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: action.activate(Qt.MouseFocusReason)
        // A press held past the long-press threshold never emits tapped, so a
        // long press never also triggers.
        onLongPressed: if (action.longPressEnabled) action.longPressed()
    }
    TapHandler {
        enabled: action.pointerEnabled && action.contextEnabled && action.enabled
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        acceptedButtons: Qt.RightButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: action.requestContext(Qt.MouseFocusReason)
    }

    // Colosseum's one focus look (world-feel R1): a solid gold ring outside the control.
    // Built only while shown: an idle button doesn't pay for its ring (Vinyl cards carry four buttons).
    Loader {
        anchors.fill: parent
        anchors.margins: action.focusInset + 2
        z: 10000
        active: action.showFocusFrame && action.activeFocus
        sourceComponent: FocusRing {
            radius: action.focusRadius
            primary: action.focusPrimary
            shown: true
        }
    }

    Accessible.role: Accessible.Button
    Accessible.name: action.accessibleName
    Accessible.description: action.accessibleDescription
    Accessible.focusable: action.focusEnabled
    Accessible.onPressAction: action.activate(Qt.OtherFocusReason)
}
