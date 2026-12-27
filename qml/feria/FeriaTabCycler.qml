pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// Keep just the order for this key hold. Moving the highlight must never
// activate a tab, wake a discarded page or change the next selection.
Popup {
    id: chooser
    objectName: "feriaRecentTabs"
    required property var strip
    property var ids: []
    property string source: ""
    property string choice: ""
    property int generation: -1
    signal chosen(string id)
    // Replacing a ListView model resets its currentIndex. Keep the IDs fixed
    // for this key hold and update titles and origins independently.
    readonly property var rowsById: {
        const rows = new Map()
        if (!ids.length) return rows
        for (const row of strip.records) rows.set(row.id, row)
        return rows
    }
    function current() {
        return strip.visible && strip.enabled && source === strip.activeId && strip.deck?.ready
            && generation === strip.deck.accountStore?.browserGeneration
            && strip.Window.window?.active && ids.every(id => rowsById.has(id))
    }
    function begin(direction) {
        if (visible || strip.records.length < 2) return
        source = strip.activeId
        generation = strip.deck.accountStore.browserGeneration
        const others = strip.records.filter(row => row.id !== source)
        others.sort((a, b) => (b.browserUseOrder || 0) - (a.browserUseOrder || 0))
        ids = [source, ...others.map(row => row.id)]
        if (!current()) { reset(); return }
        open()
        list.currentIndex = direction < 0 ? ids.length - 1 : 1
        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
        list.forceActiveFocus()
    }
    function reset() {
        ids = []
        source = ""
        choice = ""
        generation = -1
    }
    function advance(step) {
        if (!current()) { close(); return }
        list.currentIndex = (list.currentIndex + list.count + step) % list.count
        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
    }
    function finish(id) {
        if (!visible) return
        if (id && current() && ids.includes(id)) choice = id
        close()
    }
    onClosed: {
        const picked = current() && choice !== source ? choice : ""
        reset()
        if (picked) chosen(picked)
    }
    readonly property bool valid: visible && current()
    onValidChanged: if (visible && !valid) Qt.callLater(function() {
        if (chooser.visible && !chooser.current()) chooser.close()
    })

    modal: true
    focus: true
    padding: 16
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.max(0, Math.min(514, parent ? parent.width - 28 : 514))
    height: Math.max(0, Math.min(76 + Math.min(6, ids.length) * 60,
                                 parent ? parent.height - 28 : 440))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    background: Rectangle { radius: 16; color: theme.biblioWashTop; border.color: theme.edge }
    Colosseum.Theme { id: theme }
    component Caption: Text {
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            Caption {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                font.pixelSize: 18
                color: theme.ink
                text: chooser.strip.privateMode ? "Recent private tabs" : "Recent tabs"
            }
            Caption {
                visible: chooser.width > 390
                text: "Release Ctrl to switch   ·   Esc to cancel"
            }
        }
        ListView {
            id: list
            objectName: "feriaRecentTabList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            focus: true
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            model: chooser.ids
            spacing: 6
            topMargin: 4
            bottomMargin: 4
            leftMargin: 4
            rightMargin: 4
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
            Keys.onShortcutOverride: event => event.accepted = true
            Keys.onPressed: event => {
                event.accepted = true
                if (event.key === Qt.Key_Escape) chooser.close()
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    chooser.finish(chooser.ids[currentIndex])
                else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Up
                         || (event.key === Qt.Key_Tab && event.modifiers & Qt.ShiftModifier)) chooser.advance(-1)
                else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Down) chooser.advance(1)
            }
            Keys.onReleased: event => {
                if (event.key === Qt.Key_Control && !event.isAutoRepeat) {
                    event.accepted = true
                    chooser.finish(chooser.ids[currentIndex])
                }
            }
            delegate: AccountUi.AccountButton {
                id: tab
                required property string modelData
                required property int index
                objectName: "feriaRecentTab_" + index
                readonly property bool highlightedRow: list.currentIndex === index
                readonly property var row: chooser.rowsById.get(modelData)
                readonly property string title: row?.title || row?.target.providerName || "New tab"
                width: Math.max(0, list.width - 8 - (list.contentHeight > list.height - 8 ? 13 : 0))
                height: 54
                activeFocusOnTab: false
                Accessible.name: title
                Accessible.selected: highlightedRow
                onClicked: chooser.finish(modelData)
                background: Rectangle {
                    radius: 9
                    color: tab.highlightedRow || tab.hovered ? theme.glassHi : theme.glassTint
                    border.color: tab.highlightedRow && !tab.activeFocus ? theme.gold : "transparent"
                }
                contentItem: RowLayout {
                    spacing: 10
                    Item { Layout.preferredWidth: 4 }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Caption {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            font.pixelSize: 15
                            text: tab.title
                            color: tab.highlightedRow ? theme.gold : theme.ink
                        }
                        Caption {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: chooser.strip.deck?.accountStore?.browserOrigin(tab.row?.target.url || "")
                                || tab.row?.target.providerName || ""
                        }
                    }
                    Caption { visible: tab.index === 0; text: "Current" }
                    Item { Layout.preferredWidth: 4 }
                }
            }
        }
    }
}
