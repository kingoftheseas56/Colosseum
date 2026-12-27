pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel

Dialog {
    id: panel
    objectName: "feriaWorkspaceDialog"
    required property var strip
    readonly property var deck: strip.deck
    property int generation: -1
    property string source: ""
    property string operation: ""
    property string error: ""
    property var targets: []
    signal message(string text)
    readonly property bool moving: operation === "move"
    readonly property bool renaming: operation === "rename"
    readonly property bool merging: operation === "merge"
    readonly property bool available: !!(strip.workspaceAvailable && deck?.accountStore
        && generation === deck.accountStore.browserGeneration && source === deck.sessions.activeId)
    readonly property var spaces: {
        if (!visible || !available) return []
        deck.sessions.revision
        return TabModel.workspaces(deck.sessions.browsers())
    }
    readonly property var current: spaces.find(group => group.label === strip.workspace) || null
    readonly property string label: available ? deck.sessions.browserWorkspaceName(field.text) : ""
    readonly property bool duplicate: !!field.text.trim() && (field.text.trim().toLowerCase() === "main"
        || spaces.some(row => row.label.toLowerCase() === label.toLowerCase() && (!renaming || row.label !== strip.workspace)))
    readonly property bool canSubmit: available && !!label && !duplicate && (!renaming || label !== strip.workspace)
    function showFor(ids) {
        if (!strip.workspaceAvailable) return
        source = deck.sessions.activeId
        generation = deck.accountStore.browserGeneration
        targets = ids.slice()
        operation = targets.length ? "move" : ""
        error = ""
        field.clear()
        open()
    }
    function choose(label) {
        if (!available) return
        if (moving || renaming || merging) {
            if (!current || (renaming || merging) && current.outside) return
            const ids = moving ? targets : current.ids
            if (!ids.length || !deck.moveToWorkspace(ids, label, generation)) {
                error = "A tab changed or is in a separate window. Choose the tabs again."
                return
            }
            message((renaming ? "Workspace renamed to " : "Moved to ") + (label || "Main"))
        } else if (label !== strip.workspace) {
            const group = spaces.find(row => row.label === label)
            const opened = group?.latest ? deck.activate(group.latest) : deck.openWebTab(false, true, "", label)
            if (!opened) { error = "Couldn’t open the workspace."; return }
        }
        close()
    }
    function submit() {
        if (canSubmit) choose(label)
    }
    function rename() {
        operation = "rename"
        field.text = strip.workspace
        field.forceActiveFocus()
        field.selectAll()
    }
    function validate() { if (!available && visible) close() }
    onAvailableChanged: if (visible && !available) Qt.callLater(validate)
    onOpened: {
        list.currentIndex = Math.max(0, spaces.findIndex(row => row.label === strip.workspace))
        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
        if (spaces.length <= 1) field.forceActiveFocus()
        else list.forceActiveFocus()
    }
    onClosed: {
        targets = []
        generation = -1
        source = ""
        field.clear()
        error = ""
    }
    modal: true
    focus: true
    padding: 20
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.max(0, Math.min(540, parent ? parent.width - 24 : 540))
    height: Math.max(0, Math.min(body.implicitHeight + 40, parent ? parent.height - 24 : 490))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, .48) }
    component Action: AccountUi.AccountButton {
        implicitHeight: 36
        implicitWidth: Math.max(68, contentItem.implicitWidth + 22)
        variant: "secondary"
    }
    component Caption: Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        wrapMode: Text.Wrap
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 13
        textFormat: Text.PlainText
    }
    contentItem: ColumnLayout {
        id: body
        spacing: 12
        Caption {
            objectName: "feriaWorkspaceTitle"
            text: panel.renaming ? "Rename workspace" : panel.merging ? "Merge into Main?"
                : panel.moving ? panel.targets.length === 1 ? "Move tab to workspace" : "Move " + panel.targets.length + " tabs"
                : "Workspaces"
            font.family: theme.display
            font.pixelSize: 26
            color: theme.ink
        }
        Caption {
            text: panel.merging ? "All tabs in this workspace will move to Main. Groups with the same name will join."
                : panel.renaming ? "Choose a new name for this set of tabs."
                : panel.moving ? "Choose another workspace or name a new one. The pages stay open."
                : "Switch between sets of open tabs. Workspaces share browsing data and disappear when their last tab closes."
        }
        ListView {
            id: list
            objectName: "feriaWorkspaceList"
            visible: !panel.renaming && !panel.merging
            Layout.fillWidth: true
            Layout.minimumHeight: 52
            Layout.preferredHeight: Math.min(280, Math.max(1, count) * 56)
            topMargin: 4
            bottomMargin: 4
            leftMargin: 4
            rightMargin: 4
            contentX: -leftMargin
            spacing: 8
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: panel.spaces
            keyNavigationEnabled: true
            highlightMoveDuration: 80
            ScrollBar.vertical: Colosseum.HouseScrollBar { id: scroll; flick: list }
            function chooseCurrent() {
                if (currentItem?.enabled && panel.spaces[currentIndex])
                    panel.choose(panel.spaces[currentIndex].label)
            }
            Keys.onReturnPressed: chooseCurrent()
            Keys.onEnterPressed: chooseCurrent()
            delegate: Action {
                id: choice
                required property var modelData
                required property int index
                objectName: "feriaWorkspace_" + index
                readonly property bool here: modelData.label === panel.strip.workspace
                readonly property string caption: modelData.label || "Main"
                readonly property int total: modelData.ids.length + modelData.outside
                readonly property string countLabel: (total === 1 ? "1 tab" : total + " tabs")
                    + (here ? "  ·  Current" : "")
                width: list.width - 8 - (scroll.policy === ScrollBar.AlwaysOn ? 16 : 0)
                height: 48
                variant: "tab"
                selected: here || (list.activeFocus && ListView.isCurrentItem)
                enabled: !panel.moving || !here
                focusPolicy: Qt.NoFocus
                Accessible.name: caption + ", " + countLabel
                contentItem: RowLayout {
                    spacing: 10
                    Caption {
                        Layout.leftMargin: 12
                        text: choice.caption
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        color: choice.here ? theme.gold : theme.ink
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Caption {
                        Layout.fillWidth: false
                        Layout.rightMargin: 12
                        text: choice.countLabel
                        wrapMode: Text.NoWrap
                    }
                }
                background: Rectangle {
                    radius: 8
                    color: choice.hovered || choice.here ? theme.glassHi : theme.glassTint
                    border.color: theme.edge
                }
                onClicked: panel.choose(modelData.label)
            }
        }
        RowLayout {
            visible: !panel.merging
            Layout.fillWidth: true
            TextField {
                id: field
                objectName: "feriaWorkspaceName"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                implicitHeight: 38
                maximumLength: 48
                placeholderText: panel.renaming ? "Workspace name" : "New workspace name"
                placeholderTextColor: theme.inkDimmer
                Accessible.name: placeholderText
                leftPadding: 10; rightPadding: 10
                color: theme.ink
                font.family: theme.ui
                font.pixelSize: 13
                selectByMouse: true
                background: Rectangle { radius: 8; color: theme.glassTint; border.color: field.activeFocus ? theme.gold : theme.edge }
                onTextEdited: panel.error = ""
                onAccepted: panel.submit()
            }
            Action {
                objectName: "feriaCreateWorkspace"
                text: panel.renaming ? "Save" : panel.moving ? "Create and move" : "Create"
                enabled: panel.canSubmit
                variant: "primary"
                onClicked: panel.submit()
            }
        }
        Caption {
            visible: !!text
            color: theme.gold
            text: panel.error || (panel.duplicate ? "Choose a different name. This one is in use."
                : panel.current?.outside && !panel.moving && panel.strip.workspace
                    ? "Return separate windows before renaming or merging this workspace." : "")
        }
        RowLayout {
            Layout.fillWidth: true
            Action {
                objectName: "feriaRenameWorkspace"
                visible: !panel.operation && !!panel.strip.workspace
                text: "Rename"
                enabled: !!panel.current && !panel.current.outside
                onClicked: panel.rename()
            }
            Action {
                objectName: "feriaMergeWorkspace"
                visible: !panel.operation && !!panel.strip.workspace
                text: "Merge into Main…"
                enabled: !!panel.current && !panel.current.outside
                onClicked: panel.operation = "merge"
            }
            Action {
                objectName: "feriaConfirmMerge"
                visible: panel.merging
                text: "Merge into Main"
                enabled: !!panel.current && !panel.current.outside
                variant: "primary"
                onClicked: panel.choose("")
            }
            Item { Layout.fillWidth: true }
            Action {
                objectName: "feriaCancelWorkspace"
                text: panel.operation ? "Cancel" : "Close"
                onClicked: panel.close()
            }
        }
    }
}
