import QtQuick

// Leave ordinary clicks, context menus, dragging and keyboard activation
// with the existing control. Bind a modified click to the original link.
MouseArea {
    required property var sourceEntry
    required property string linkUrl
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    property var pending: null
    onPressed: mouse => {
        pending = null
        const ctrl = !!(mouse.modifiers & Qt.ControlModifier)
        const shift = !!(mouse.modifiers & Qt.ShiftModifier)
        const middle = mouse.button === Qt.MiddleButton
        if (!(ctrl || shift || middle) || (mouse.modifiers & (Qt.AltModifier | Qt.MetaModifier))) {
            mouse.accepted = false
            return
        }
        if (linkUrl && sourceEntry) {
            pending = {source:sourceEntry, window:sourceEntry.hostWindow, url:linkUrl,
                       foreground:shift, separate:shift && !ctrl && !middle}
        }
    }
    onSourceEntryChanged: pending = null
    onLinkUrlChanged: pending = null
    onCanceled: pending = null
    onClicked: {
        const pick = pending
        pending = null
        if (!pick || !sourceEntry || sourceEntry !== pick.source || linkUrl !== pick.url
                || sourceEntry.hostWindow !== pick.window) return
        sourceEntry.ownerDeck.openControlLink(sourceEntry, linkUrl, pick.foreground, pick.separate)
    }
}
