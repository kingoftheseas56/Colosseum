// The source models can move, remove and rename rows while the dialog is
// open. A pointer press and a later confirmation must refer to the same row.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as Account

ColumnLayout {
    id: picker
    objectName: "feriaScreenSourcePicker"
    required property var entry
    required property var colors
    property var choice: null
    property int revision: 0
    onEntryChanged: changed()
    function changed() {
        ++revision
        choice = null
    }
    function source(screen, row) {
        const model = screen ? entry?.request.screensModel : entry?.request.windowsModel
        if (!model || !Number.isInteger(row) || row < 0 || row >= model.rowCount()) return null
        const index = model.index(row, 0)
        if (!index || index.row !== row) return null
        const name = String((model.get ? model.get(row).display : model.data(index, Qt.DisplayRole)) || "")
        if (!usable(name)) return null
        return {name, screen, row, revision, id: entry.id, index}
    }
    function usable(name) {
        return !!name.trim() && name.length <= 260
            && !/[\0-\x1f\x7f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(name)
    }
    function resolve(id) {
        if (!choice || choice.id !== id || !entry || entry.id !== id || choice.revision !== revision) return null
        const live = source(choice.screen, choice.row)
        return live && live.name === choice.name ? live : null
    }
    component WatchModel: Connections {
        function onRowsAboutToBeInserted() { picker.changed() }
        function onRowsAboutToBeRemoved() { picker.changed() }
        function onRowsAboutToBeMoved() { picker.changed() }
        function onLayoutAboutToBeChanged() { picker.changed() }
        function onModelAboutToBeReset() { picker.changed() }
        function onDataChanged() { picker.changed() }
    }
    WatchModel { target: picker.entry?.request.screensModel || null }
    WatchModel { target: picker.entry?.request.windowsModel || null }
    component Source: Account.AccountButton {
        id: button
        required property int index
        required property var model
        readonly property string caption: String(model.display)
        required property bool entireScreen
        property var candidate: null
        objectName: (entireScreen ? "feriaShareScreen_" : "feriaShareWindow_") + index
        width: list.width
        implicitHeight: 36
        enabled: picker.usable(caption)
        selected: !!(picker.choice && picker.choice.screen === entireScreen && picker.choice.row === index)
        variant: "tab"
        text: (entireScreen ? qsTr("Entire screen · ") : qsTr("Window · "))
              + (enabled ? caption : qsTr("Unavailable"))
        contentItem: Text {
            text: button.text; textFormat: Text.PlainText
            color: button.selected ? picker.colors.gold : picker.colors.ink
            font.family: picker.colors.ui; font.pixelSize: 13
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideMiddle
        }
        onPressed: candidate = picker.source(entireScreen, index)
        onCanceled: candidate = null
        onClicked: {
            if (candidate && candidate.revision === picker.revision && candidate.row === index
                    && candidate.name === caption) picker.choice = candidate
            else picker.choice = null
            candidate = null
        }
        onActiveFocusChanged: {
            if (!activeFocus) return
            if (y < scroller.contentY) scroller.contentY = y
            if (y + height > scroller.contentY + scroller.height)
                scroller.contentY = y + height - scroller.height
        }
    }
    Flickable {
        id: scroller
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 38
        Layout.maximumHeight: 198
        Layout.preferredHeight: Math.min(198, list.implicitHeight)
        clip: true
        contentWidth: width
        contentHeight: list.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: scroller }
        Column {
            id: list
            spacing: 4
            width: Math.max(0, scroller.width - 16)
            Repeater {
                model: picker.entry?.request.windowsModel || null
                delegate: Source { entireScreen: false }
            }
            Repeater {
                model: picker.entry?.request.screensModel || null
                delegate: Source { entireScreen: true }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
        color: picker.colors.ink
        font.family: picker.colors.ui; font.pixelSize: 13
        text: picker.choice ? (picker.choice.screen ? qsTr("Entire screen · ") : qsTr("Window · "))
                                + picker.choice.name
                            : list.implicitHeight ? qsTr("Select a source to review access.")
                                                  : qsTr("No sources available.")
    }
}
