pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: selection
    required property var store
    required property var source
    // A visit in another tab can re-sort the library while selecting a range.
    // Freeze the view until Done. A bookmark edit invalidates the revision.
    property var snapshot: []
    readonly property var rows: active ? snapshot : source
    readonly property var displayed: step ? rows.filter(row => picked.has(row.url)) : rows
    required property int generation
    readonly property int revision: store?.browserBookmarkRevision || 0
    readonly property bool available: !!store?.organizeBrowserBookmarks
    readonly property bool undoable: !!store?.browserBookmarkUndoAvailable
    readonly property bool active: stamp >= 0
    readonly property bool choosing: active && !step
    readonly property bool inFolder: step === "folder"
    readonly property bool confirming: step === "remove"
    readonly property int count: picked.size
    property int stamp: -1
    property int owner: -1
    property var picked: new Set()
    property int anchor: -1
    property string step: ""
    property bool saving: false
    signal message(string text)
    signal changed()
    spacing: 8
    Colosseum.Theme { id: theme }

    function start() {
        if (!available || generation !== store.browserGeneration || !rows.length) return
        reset()
        snapshot = source.slice()
        owner = generation
        stamp = revision
        selectAll.forceActiveFocus()
    }
    function reset() {
        stamp = -1
        snapshot = []
        owner = -1
        picked = new Set()
        anchor = -1
        step = ""
        if (action) action.currentIndex = 0
        if (destination) destination.text = ""
    }
    function toggle(index, extend) {
        if (!choosing || index < 0 || index >= rows.length) return
        const next = new Set(picked)
        if (extend && anchor >= 0) {
            for (let i = Math.min(index, anchor); i <= Math.max(index, anchor); ++i)
                next.add(rows[i].url)
        } else {
            const url = rows[index].url
            if (next.has(url)) next.delete(url)
            else next.add(url)
            anchor = index
        }
        picked = next
    }
    function all() {
        if (!choosing) return
        picked = new Set(rows.map(row => row.url))
        anchor = -1
    }
    function choose() {
        if (!count || !choosing) return
        const command = ["folder", "first", "last", "unread", "read", "unlist", "remove"][action.currentIndex]
        if (command === "folder") {
            step = command
            destination.text = ""
            existing.currentIndex = 0
            destination.forceActiveFocus()
        } else if (command === "remove") {
            step = command
            cancel.forceActiveFocus()
        } else apply(command)
    }
    function apply(command) {
        if (!active || !count || saving || command === "remove" && !confirming) return
        const n = count
        const before = stamp
        saving = true
        const ok = store.organizeBrowserBookmarks(owner, stamp, Array.from(picked), command,
            command === "folder" ? destination.text : "")
        saving = false
        if (!ok) {
            if (stamp !== revision || generation !== owner) reset()
            message("Could not update the selected bookmarks. Check the list and try again.")
            return
        }
        reset()
        changed()
        message(revision === before ? "No changes needed."
            : (command === "remove" ? "Removed " : "Updated ") + n + (n === 1 ? " bookmark" : " bookmarks"))
    }
    function undo() {
        if (!undoable || active) return
        if (store.undoBrowserBookmarks(generation, revision)) {
            changed()
            message("Restored the previous bookmark list.")
        } else message("Could not undo the last change.")
    }
    onGenerationChanged: if (active) reset()
    onRevisionChanged: {
        if (!active || saving || revision === stamp) return
        reset()
        message("The list changed. Select the bookmarks again.")
    }
    Shortcut { sequence: StandardKey.SelectAll; enabled: selection.visible && selection.choosing; onActivated: selection.all() }
    Shortcut {
        sequence: "Esc"
        enabled: selection.visible && selection.active
        onActivated: {
            if (selection.step) selection.step = ""
            else selection.reset()
        }
    }

    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(64, contentItem.implicitWidth + 22)
        implicitHeight: 34
        variant: "tab"
        Accessible.name: text
    }
    Action {
        id: selectAll
        objectName: "feriaBookmarkPickAll"
        visible: selection.choosing
        text: selection.count === selection.rows.length ? "Clear" : "Select all"
        onClicked: {
            if (selection.count === selection.rows.length) {
                selection.picked = new Set()
                selection.anchor = -1
            } else selection.all()
        }
    }
    Text {
        visible: !selection.inFolder
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        textFormat: Text.PlainText
        text: selection.confirming
            ? "Delete " + selection.count + (selection.count === 1 ? " bookmark?" : " bookmarks?")
            : selection.count + " selected"
        color: selection.confirming ? theme.gold : theme.ink
        elide: Text.ElideRight
        font.family: theme.ui
        font.pixelSize: 13
    }
    FeriaBrowserPicker {
        id: action
        objectName: "feriaBookmarkOperation"
        visible: selection.choosing
        Layout.preferredWidth: 212
        Layout.maximumWidth: 248
        label: "Action for selected bookmarks"
        model: ["Move to folder", "Move to top", "Move to bottom", "Read later",
                "Mark as read", "Remove from reading list", "Delete bookmarks"]
    }
    Action {
        objectName: "feriaBookmarkApply"
        visible: selection.choosing
        enabled: selection.count > 0
        text: action.currentIndex === 0 || action.currentIndex === 6 ? "Next" : "Apply"
        variant: "primary"
        onClicked: selection.choose()
    }
    FeriaBrowserPicker {
        id: existing
        objectName: "feriaBookmarkDestinations"
        visible: selection.inFolder
        Layout.preferredWidth: 180
        Layout.maximumWidth: 225
        label: "Choose a bookmark folder"
        model: {
            if (!selection.inFolder) return []
            const paths = new Set()
            for (const row of selection.store.browserBookmarks)
                if (row.folder) paths.add(row.folder)
            return ["Choose folder", "No folder"].concat(Array.from(paths).sort((a, b) => a.localeCompare(b)))
        }
        onActivated: index => {
            if (index > 0) destination.text = index === 1 ? "" : model[index]
        }
    }
    TextField {
        id: destination
        objectName: "feriaBookmarkDestination"
        visible: selection.inFolder
        Layout.fillWidth: true
        Layout.minimumWidth: 45
        implicitHeight: 36
        leftPadding: 10
        rightPadding: 10
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        placeholderTextColor: theme.inkDim
        placeholderText: existing.currentIndex === 1 ? "No folder" : "Folder or path, e.g. Travel/Paris"
        Accessible.name: "Destination folder"
        maximumLength: 240
        selectByMouse: true
        onTextEdited: existing.currentIndex = 0
        onAccepted: if (move.enabled) selection.apply("folder")
        background: Rectangle { radius: 8; color: theme.glassTint; border.color: destination.activeFocus ? theme.gold : theme.edge }
    }
    Action {
        id: move
        objectName: "feriaBookmarkMove"
        visible: selection.inFolder
        enabled: !!destination.text.trim() || existing.currentIndex === 1
        text: "Move " + selection.count
        variant: "primary"
        onClicked: selection.apply("folder")
    }
    Action {
        objectName: "feriaBookmarkDelete"
        visible: selection.confirming
        text: "Delete"
        onClicked: selection.apply("remove")
    }
    Action {
        id: cancel
        objectName: "feriaBookmarkCancel"
        text: selection.choosing ? "Done" : "Cancel"
        onClicked: {
            if (selection.step) selection.step = ""
            else selection.reset()
        }
    }
}
