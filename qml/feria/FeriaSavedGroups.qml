pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// A saved group is a named snapshot. Editing or removing one never mutates
// live sessions. Opening one reuses matching grouped tabs where possible.
ColumnLayout {
    id: pane
    required property var deck
    required property var accountStore
    signal message(string text)
    signal opened()
    spacing: 12
    Colosseum.Theme { id: theme }
    property int generation: -1
    property string editing: ""
    property string removing: ""
    property string expanded: ""
    readonly property bool active: !!(visible && deck && deck.ready && deck.activeEntry
        && !deck.activeEntry.descriptor.privateBrowsing && accountStore
        && generation === accountStore.browserGeneration)
    readonly property var groups: active ? accountStore.savedBrowserGroups || [] : []
    readonly property var selected: groups.find(row => row.id === editing) || null
    readonly property var candidates: {
        if (!active) return []
        deck.sessions.revision
        return deck.tabDescriptors().filter(tab => tab.providerId === "browser" && !tab.privateBrowsing
            && (tab.workspace || "") === (deck.activeWorkspace || "")
            && /^https?:\/\//i.test(tab.url))
    }
    readonly property var sources: {
        const names = new Set()
        for (const tab of candidates) if (tab.tabGroup) names.add(tab.tabGroup)
        return [""].concat(Array.from(names).sort((a, b) => a.localeCompare(b)))
    }
    readonly property string source: sources[chooser.currentIndex] || ""
    readonly property var pages: source ? candidates.filter(tab => tab.tabGroup === source) : candidates
    readonly property bool canSave: active && pages.length > 0 && pages.length <= 50 && !!nameField.text.trim()

    function reset() {
        editing = ""; removing = ""; expanded = ""
        nameField.clear()
        chooser.currentIndex = 0
    }
    function beginEdit(group) {
        reset()
        editing = group.id
        nameField.text = group.name
        chooser.currentIndex = Math.max(0, sources.indexOf(group.name))
        nameField.forceActiveFocus()
        nameField.selectAll()
    }
    function save(replace) {
        if (!active || (editing && !selected)) return
        const result = accountStore.saveBrowserGroup(generation, editing, nameField.text,
            selected && !replace ? selected.tabs : pages)
        if (!result.ok) {
            message(({
                "empty-group": "There are no regular web pages that can be saved.",
                "tab-limit": "Choose a group of 50 tabs or fewer.",
                "name-in-use": "This name is already saved. Choose another or edit that group.",
                "invalid-name": "Enter a group name of up to 64 characters.",
                "group-limit": "Remove a saved group before adding another.",
                "stale-account": "Profile changed. Open Groups again."
            })[result.reason] || "Could not save the group.")
            return
        }
        reset()
        message("Saved " + result.saved + (result.saved === 1 ? " tab" : " tabs")
            + (result.skipped ? " · Skipped " + result.skipped : ""))
    }
    function openGroup(id) {
        if (!active) return
        const group = groups.find(item => item.id === id)
        if (group && deck.openPageGroup(group.name, group.tabs, generation)) opened()
        else message("Could not open the saved group.")
    }
    function removeGroup(id) {
        if (!active) return
        if (removing !== id) {
            reset()
            removing = id
            return
        }
        if (accountStore.removeBrowserGroup(generation, id)) {
            reset()
            message("Saved group removed. Open tabs are unchanged.")
        } else message("Could not remove the group.")
    }
    onVisibleChanged: {
        generation = visible && accountStore ? accountStore.browserGeneration : -1
        reset()
    }
    Connections {
        target: pane.visible ? pane.accountStore : null
        function onProfileChanged() { pane.generation = -1; pane.reset() }
    }
    component LabelText: Text {
        Layout.minimumWidth: 0
        textFormat: Text.PlainText
        color: theme.inkDim
        elide: Text.ElideRight
        font.family: theme.ui
        font.pixelSize: 13
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(64, contentItem.implicitWidth + 22)
        implicitHeight: 36
        variant: "tab"
        Accessible.name: text
    }
    LabelText {
        Layout.fillWidth: true
        text: pane.selected ? "Rename this saved group, or replace its contents with the tabs you choose below."
            : "Save open browser tabs to this profile. Private tabs and sign-in links stay out. Reopen a group to load the first page and keep the rest ready."
        wrapMode: Text.WordWrap
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        TextField {
            id: nameField
            objectName: "feriaSavedGroupName"
            Layout.fillWidth: true
            Layout.minimumWidth: 90
            implicitHeight: 36
            maximumLength: 64
            leftPadding: 12; rightPadding: 12
            color: theme.ink
            font.family: theme.ui; font.pixelSize: 13
            placeholderText: "Group name"
            placeholderTextColor: theme.inkDimmer
            Accessible.name: placeholderText
            selectByMouse: true
            background: Rectangle {
                radius: 8; color: theme.glassTint; border.color: nameField.activeFocus ? theme.gold : theme.edge
            }
            onAccepted: if (pane.selected || pane.canSave) pane.save(false)
            Keys.onEscapePressed: pane.reset()
        }
        FeriaBrowserPicker {
            id: chooser
            objectName: "feriaSavedGroupSource"
            Layout.maximumWidth: Math.max(140, pane.width * 0.38)
            label: "Choose the tabs to save"
            model: pane.sources.map(name => name ? "Group · " + name : "All tabs in this workspace")
            currentIndex: 0
            onActivated: if (!pane.selected && pane.source) nameField.text = pane.source
        }
        Action {
            objectName: "feriaSaveBrowserGroup"
            text: pane.selected ? "Rename" : "Save group"
            variant: "primary"
            enabled: pane.selected ? pane.active && !!nameField.text.trim() : pane.canSave
            onClicked: pane.save(false)
        }
    }
    RowLayout {
        Layout.fillWidth: true
        LabelText {
            Layout.fillWidth: true
            text: pane.pages.length > 50 ? "Choose up to 50 tabs."
                : pane.pages.length + (pane.pages.length === 1 ? " tab selected" : " tabs selected")
            color: pane.pages.length > 50 ? theme.gold : theme.inkDim
        }
        Action {
            objectName: "feriaUpdateSavedGroup"
            text: "Replace with selected tabs"
            visible: !!pane.selected
            enabled: pane.canSave
            onClicked: pane.save(true)
        }
        Action { visible: !!pane.selected; text: "Cancel"; onClicked: pane.reset() }
    }
    Rectangle { Layout.fillWidth: true; height: 1; color: theme.edge }
    ListView {
        id: list
        objectName: "feriaSavedGroupList"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 4
        model: pane.groups
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
        delegate: ColumnLayout {
            id: row
            required property var modelData
            required property int index
            width: list.width - 14
            readonly property string groupId: modelData.id
            readonly property bool deleting: pane.removing === groupId
            readonly property bool showing: pane.expanded === groupId
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 62
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    LabelText {
                        Layout.fillWidth: true
                        color: theme.ink
                        font.weight: Font.DemiBold
                        font.pixelSize: 15
                        text: row.modelData.name + "  ·  " + row.modelData.tabs.length
                    }
                    LabelText {
                        Layout.fillWidth: true
                        text: row.deleting ? "Remove the saved copy? Open tabs will remain."
                            : row.modelData.tabs.map(tab => tab.title || tab.url).join("  ·  ")
                        color: row.deleting ? theme.gold : theme.inkDim
                    }
                }
                Action {
                    objectName: "feriaOpenGroup_" + row.index
                    text: "Open group"
                    visible: !row.deleting
                    onClicked: pane.openGroup(row.groupId)
                }
                Action {
                    objectName: "feriaViewGroup_" + row.index
                    text: row.showing ? "Hide" : "View"
                    visible: !row.deleting
                    onClicked: pane.expanded = row.showing ? "" : row.groupId
                }
                Action {
                    objectName: "feriaEditGroup_" + row.index
                    text: row.deleting ? "Cancel" : "Edit"
                    onClicked: row.deleting ? pane.reset() : pane.beginEdit(row.modelData)
                }
                Action {
                    objectName: "feriaRemoveGroup_" + row.index
                    text: row.deleting ? "Remove saved group" : "Remove"
                    variant: row.deleting ? "primary" : "link"
                    onClicked: pane.removeGroup(row.groupId)
                }
            }
            Repeater {
                model: row.showing ? row.modelData.tabs : []
                delegate: Action {
                    id: entry
                    required property var modelData
                    required property int index
                    objectName: "feriaOpenGroupPage_" + index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.leftMargin: 18
                    variant: "link"
                    text: (modelData.title || "Open") + "  ·  " + modelData.url
                    contentItem: RowLayout {
                        spacing: 12
                        LabelText {
                            Layout.preferredWidth: 22
                            text: String(entry.index + 1)
                            color: theme.inkDimmer
                        }
                        LabelText {
                            Layout.preferredWidth: (list.width - 90) * 0.40
                            text: entry.modelData.title || entry.modelData.url
                            color: entry.hovered ? theme.gold : theme.ink
                        }
                        LabelText {
                            Layout.fillWidth: true
                            text: entry.modelData.url
                            elide: Text.ElideMiddle
                        }
                    }
                    onClicked: if (pane.active && pane.deck.openWebTab(false, true, modelData.url)) pane.opened()
                }
            }
        }
        LabelText {
            anchors.centerIn: parent
            visible: list.count === 0
            text: "Saved groups will appear here."
        }
    }
}
