import QtQuick
import QtQuick.Controls

Popup {
    id: sheet
    objectName: "readerNarrationSettings"
    required property Item host
    required property Item dock
    // Read Along opens one small section at a time, above the button
    // that asked for it. anchorRight is that button's right edge in the host's coordinates.
    property string section: "all"
    property real anchorRight: -1
    // Pressing the bar's button closes the sheet (press outside) before its click lands here;
    // that same button's click must read as "close", not "reopen".
    property double closedAt: 0
    // Closing hands focus back to the bar button that opened the sheet. If a mouse opened it,
    // say so again, or the bar reads the returned focus as keyboard use and never idles away.
    property Item opener: null
    property bool openerByPointer: false
    property bool restorePointer: false
    onClosed: {
        closedAt = Date.now()
        restorePointer = openerByPointer && !!opener
        if (restorePointer && opener.activeFocus) { opener.pointerFocused = true; restorePointer = false }
    }
    onAboutToShow: restorePointer = false
    Connections {
        target: sheet.restorePointer ? sheet.opener : null
        function onActiveFocusChanged() {
            if (!sheet.opener.activeFocus) return
            sheet.opener.pointerFocused = true
            sheet.restorePointer = false
        }
    }
    function openSection(name, button) {
        if (visible && section === name) { close(); return }
        if (!visible && section === name && Date.now() - closedAt < 400) return
        var w = host.Window.window
        opener = w ? w.activeFocusItem : null
        openerByPointer = !!opener && opener.pointerFocused === true
        section = name
        anchorRight = button ? button.mapToItem(host, button.width, 0).x : -1
        open()
    }
    x: anchorRight >= 0 ? Math.max(8, Math.min(host.width - width - 8, anchorRight - width))
                        : Math.max(8, dock.x + dock.width - width - 32)
    y: Math.max(8, dock.y - height - 12)
    readonly property bool light: !host.stock.dark
    width: Math.min(section === "motion" ? 216 : section === "font" ? 352 : 448, host.width - 24)
    height: Math.min(scroll.contentHeight + 2 * padding, Math.max(100, host.height - dock.height - 16))
    padding: section !== "all" ? 10 : 18
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle {
        color: sheet.host.stock.bg
        radius: sheet.section !== "all" ? 4 : 18
        border.color: sheet.light ? "#40000000" : "#45ffffff"
    }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 145 }
    }

    onOpened: scroll.contentY = 0

    contentItem: Flickable {
        id: scroll
        clip: true
        contentWidth: width
        contentHeight: unified.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: scroll.contentHeight > scroll.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        ReadAlongPanel {
            id: unified
            width: scroll.width
            host: sheet.host
            section: sheet.section
        }
    }
}
