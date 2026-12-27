pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel
import "PorticoData.js" as Data

// Native counterpart of Feria's service sidebar. The deck owns every page
// and close request. Explicit service pins live on account bookmarks.
FocusScope {
    id: side
    required property var host
    required property var strip
    readonly property var deck: host.retained ? host.controller.browserDeck : null
    readonly property var store: host.controller.accountStore
    readonly property string provider: host.controller.hostApp || ""
    readonly property var service: Data.P[provider] || null
    readonly property string singular: service?.v === "listen" ? "Soundspace"
        : service?.v === "read" ? "Readspace" : "Watchspace"
    readonly property bool privateMode: strip.privateMode
    readonly property bool available: !!(deck && service && !host.webTab && host.width >= 528 && host.height >= 400)
    readonly property var options: privateMode ? (privateOptions[provider] || ({})) : host.appOptions
    readonly property bool compact: host.width < 660 || options.rail === true
    readonly property bool shown: available && !host.fullScreenActive && options.sidebar === true
    readonly property bool working: shown && deck.ready && !deck.embeddedConsent
        && !deck.closeQueue.busy && !host.controller.browserSuppressed
        && deck.activeEntry?.descriptor.providerId === provider
        && deck.activeEntry.sessionId === host.controller.hostSessionId
    readonly property int sidebarWidth: compact ? 48 : Math.min(host.width < 900 ? 184 : 280,
        Math.max(180, dragWidth || Number(options.sidebarWidth) || 232))
    property int dragWidth: 0
    property var privateOptions: ({})
    width: visible ? sidebarWidth : 0
    visible: shown
    enabled: working
    clip: true
    signal visitRequested(string url)
    signal toolsRequested(string section)
    signal message(string text)
    signal focusPage()
    readonly property string activeId: strip.activeId
    readonly property var spaces: visible ? strip.records.filter(row => row.target.providerId === provider) : []
    readonly property var pins: visible && !privateMode && store
        ? store.browserBookmarks.filter(row => row.spacePins?.includes(provider)) : []
    readonly property var rows: TabModel.serviceRows(spaces, pins, activeId, folded)
    readonly property var activeSpace: spaces.find(row => row.id === activeId) || null
    readonly property string home: visible && deck ? deck.spaceHome(activeId) : ""
    property var folded: []
    property var target: null
    readonly property bool editing: !!target
    Colosseum.Theme { id: theme }

    function remember(key, value) {
        if (privateMode) {
            const next = Object.assign({}, privateOptions)
            const data = Object.assign({}, options)
            data[key] = value
            next[provider] = data
            privateOptions = next
        } else {
            host.setAppOption(key, value)
        }
    }
    function toggle() {
        if (!available) return
        const next = !shown
        remember("sidebar", next)
        if (next) Qt.callLater(function() { if (side.visible) collapse.forceActiveFocus() })
        else focusPage()
    }
    function reset() {
        target = null
        dragWidth = 0
        if (nav) nav.reset()
        if (groupField) groupField.clear()
    }
    function cancelEditing() {
        if (!visible || (!editing && !nav.searching)) return false
        reset()
        focusPage()
        return true
    }
    function current(id) {
        return working && visible && deck.currentCommandSource(deck.activeEntry)
            && (!id || spaces.some(row => row.id === id && !deck.entries[id]?.closePending))
    }
    function addSpace(temporary) {
        if (!current("")) return
        reset()
        const serviceId = provider
        if (!deck.newSpace(activeId, temporary, true)) {
            message("Could not open this service.")
        } else if (temporary) {
            const next = Object.assign({}, privateOptions)
            next[serviceId] = Object.assign({}, next[serviceId] || {}, {sidebar: true})
            privateOptions = next
        }
    }
    function revealActive() {
        if (!visible || !activeSpace || !list) return
        const group = activeSpace.target.tabGroup
        if (group && folded.includes(group)) folded = folded.filter(name => name !== group)
        const index = rows.findIndex(row => row.id === activeId)
        if (index >= 0) list.positionViewAtIndex(index, ListView.Contain)
    }
    function choose(row) {
        if (!row || !current(row.id)) return
        if (row.kind === "group") {
            folded = row.collapsed ? folded.filter(name => name !== row.group) : folded.concat([row.group])
        } else if (row.id) {
            if (row.id !== activeId) deck.presentTab(row.id)
            else focusPage()
        } else if (!privateMode && pins.some(pin => pin.url === row.url)) {
            if (!deck.newTab(false, row.url, true)) message("Could not open this pin.")
        }
    }
    function beginEdit(row, groupOnly) {
        if (!row || !current(row.id) || !store) return
        if (compact) {
            if (host.width < 660) { message("Widen the window to edit spaces."); return }
            remember("rail", false)
        }
        nav.reset()
        const ids = row.kind === "group" ? row.ids : (row.id ? [row.id] : [])
        const witnesses = spaces.filter(item => ids.includes(item.id)).map(item => deck.closeQueue.snapshot(item))
        if (witnesses.length !== ids.length) return
        target = {row, groupOnly: !!groupOnly, generation: store.browserGeneration,
                  revision: store.browserBookmarkRevision, provider, privateMode, witnesses}
        groupField.text = row.group || ""
        Qt.callLater(function() {
            if (!side.editing || !side.visible) return
            if (groupField.visible) { groupField.forceActiveFocus(); groupField.selectAll() }
            else cancelEdit.forceActiveFocus()
        })
    }
    function editActive() {
        if (!activeSpace) return
        const tab = activeSpace.target
        beginEdit({kind: "space", id: activeId, title: activeSpace.title, url: tab.url, group: tab.tabGroup || ""}, true)
    }
    function change(operation) {
        const request = target
        if (!request) return
        const row = request.row
        const name = groupField.text.trim()
        reset()
        if (!current(row.id) || provider !== request.provider || privateMode !== request.privateMode
                || store.browserGeneration !== request.generation) return
        const latest = row.id ? spaces.find(item => item.id === row.id) : null
        if (!request.witnesses.every(item => deck.closeQueue.current(item))
                || (row.id && (!latest || latest.target.url !== row.url
                    || (latest.target.tabGroup || "") !== row.group))) {
            message("This space changed. Select it again.")
            return
        }
        let changed = false
        if (operation === "pin" && !privateMode) {
            const save = row.kind !== "pin"
            changed = store.setBrowserSpacePin(request.generation, request.revision, provider,
                                                row.url, row.title, save)
            if (changed) message(save ? "Pinned and saved to bookmarks." : "Unpinned. The bookmark is still saved.")
        } else if (operation === "duplicate" && latest) {
            changed = !!deck.duplicateTab(row.id)
        } else if (operation === "detach" && latest) {
            changed = !!deck.detachTab(row.id)
        } else if (operation === "mute" && latest) {
            changed = !!deck.toggleTabMute(row.id)
        } else if (operation === "group" || operation === "closeGroup") {
            const ids = row.kind === "group" ? row.ids : [row.id]
            if (row.kind === "group") {
                const currentGroup = rows.find(item => item.kind === "group" && item.group === row.group)
                if (!currentGroup || ids.length !== currentGroup.ids.length
                        || !ids.every(id => currentGroup.ids.includes(id))) {
                    message("This group changed. Select it again.")
                    return
                }
            }
            changed = operation === "closeGroup" ? deck.closeQueue.closeSelected(ids, {provider, name: row.group})
                : deck.sessions.groupBrowserTabs(ids, name, -1)
            if (changed && name) folded = folded.filter(item => item !== name)
        }
        if (!changed) message("This action is no longer available for that page.")
        if (visible) focusPage()
    }
    onActiveIdChanged: { reset(); Qt.callLater(revealActive) }
    onProviderChanged: { reset(); folded = [] }
    onPrivateModeChanged: { reset(); folded = [] }
    onVisibleChanged: { reset(); if (visible) Qt.callLater(revealActive) }
    Connections {
        target: side.deck
        function onPrivateProfileChanged() {
            if (!side.deck?.privateProfile) side.privateOptions = ({})
        }
    }
    Connections {
        target: side.store
        ignoreUnknownSignals: true
        function onProfileChanged() { side.reset(); side.folded = []; side.privateOptions = ({}) }
    }
    Keys.onEscapePressed: if (!cancelEditing()) focusPage()

    Colosseum.Glass {
        anchors.fill: parent
        backdrop: side.host.controller.backdrop
        radius: 10; tint: 0.05; scrim: 0.58; edge: "transparent"
    }
    component LabelText: Text {
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        Layout.minimumWidth: 0
    }
    component Small: FeriaPageToolButton {
        implicitWidth: 28
        implicitHeight: 28
    }
    component RowButton: AccountUi.AccountButton {
        id: button
        required property url glyph
        property bool plus: false
        implicitHeight: 32
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Accessible.name: text
        variant: "link"
        ToolTip.visible: hovered && side.compact
        ToolTip.delay: 400
        ToolTip.text: text
        contentItem: RowLayout {
            spacing: 9
            Item {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 24
                Image {
                    anchors.centerIn: parent
                    width: 16; height: 16; sourceSize: Qt.size(24, 24)
                    source: button.glyph
                }
                Image {
                    visible: button.plus
                    anchors.centerIn: parent
                    width: 16; height: 16; sourceSize: Qt.size(24, 24)
                    source: button.glyph
                    rotation: 90
                }
            }
            LabelText {
                text: button.text
                visible: !side.compact
                Layout.fillWidth: true
                color: button.hovered || button.visualFocus ? theme.ink : theme.inkDim
            }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 6
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            spacing: 1
            LabelText {
                visible: !side.compact
                leftPadding: 7
                Layout.fillWidth: true
                font.weight: Font.DemiBold
                text: (side.privateMode ? "Private · " : "") + (side.service?.n || "")
            }
            Small {
                visible: !side.compact && !!side.service?.sp && !side.editing
                objectName: "feriaSpaceSearchToggle"
                iconSource: nav.searching ? "../../assets/icons/lucide/x.svg" : "../../assets/icons/lucide/search.svg"
                helpText: nav.searching ? "Cancel search" : "Search " + (side.service?.n || "")
                onClicked: {
                    if (nav.searching) { nav.reset(); side.focusPage() }
                    else nav.beginSearch()
                }
            }
            Small {
                id: collapse
                objectName: "feriaServiceCollapse"
                Layout.alignment: Qt.AlignHCenter
                Layout.fillWidth: side.compact
                iconSource: side.compact ? "../../assets/icons/lucide/chevron-right.svg"
                                         : "../../assets/icons/lucide/chevron-left.svg"
                helpText: side.host.width < 660 ? "Hide sidebar" : side.compact ? "Expand sidebar" : "Retract sidebar"
                onClicked: {
                    side.reset()
                    if (side.host.width < 660) side.toggle()
                    else side.remember("rail", !side.compact)
                }
            }
        }
        FeriaServiceNavigation {
            id: nav
            objectName: "feriaServiceNavigation"
            visible: !side.compact && !side.editing
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            provider: side.provider
            home: side.home
            current: side.host.currentUrl
            onDismissed: side.focusPage()
            onRequested: url => {
                if (side.current("")) side.visitRequested(url)
            }
        }
        ListView {
            id: list
            objectName: "feriaSpaceList"
            visible: !side.editing
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 36
            Layout.preferredHeight: Math.max(36, contentHeight)
            Layout.maximumHeight: Layout.preferredHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            model: side.rows
            spacing: 2
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
            delegate: Item {
                id: row
                required property int index
                required property var modelData
                readonly property bool group: modelData.kind === "group"
                readonly property bool pin: modelData.kind === "pin"
                readonly property bool active: !!modelData.id && modelData.id === side.activeId
                readonly property bool marked: pin || !!modelData.pinned
                readonly property bool indented: !side.compact && !group && !pin && !!modelData.group
                width: list.width - (list.contentHeight > list.height && !side.compact ? 8 : 0)
                height: 35
                Rectangle {
                    anchors.fill: parent
                    color: row.active ? theme.glassHi : pick.hovered || pick.visualFocus ? theme.glassTint : "transparent"
                    radius: 8
                    border.width: pick.visualFocus ? 1 : 0
                    border.color: theme.gold
                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        height: parent.height - 10; width: 2; radius: 1
                        color: theme.gold
                        visible: row.active
                    }
                }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    AccountUi.AccountButton {
                        id: pick
                        objectName: "feriaSpaceRow_" + row.index
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.fillHeight: true
                        leftPadding: row.indented ? 13 : 0
                        rightPadding: 0
                        Accessible.name: (row.group ? "Group " : row.pin ? "Pinned " : side.singular + " ")
                            + row.modelData.title + (row.group ? " · " + row.modelData.ids.length : "")
                        Accessible.description: row.group ? (row.modelData.collapsed ? "Collapsed" : "Expanded") : row.modelData.url
                        ToolTip.visible: hovered && !down && (side.compact || rowLabel.truncated)
                        ToolTip.delay: 550
                        ToolTip.text: Accessible.name.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                        background: Item {}
                        contentItem: RowLayout {
                            spacing: 5
                            Item {
                                Layout.preferredWidth: side.compact ? 36 : 32
                                Layout.preferredHeight: 26
                                Image {
                                    anchors.centerIn: parent
                                    width: 16; height: 16; sourceSize: Qt.size(24, 24)
                                    visible: row.group || row.marked
                                    source: row.group ? "../../assets/icons/lucide/folder-open.svg"
                                                      : "../../assets/icons/lucide/bookmark-check.svg"
                                    opacity: row.pin && !row.modelData.id ? 0.6 : 1
                                }
                                PorticoCombinedGlyph {
                                    anchors.centerIn: parent
                                    width: 17; height: 17
                                    visible: !row.group && !row.marked
                                    glyphKey: side.provider || "portico"
                                }
                            }
                            LabelText {
                                id: rowLabel
                                visible: !side.compact
                                Layout.fillWidth: true
                                text: row.modelData.title
                                color: row.active ? theme.ink : row.pin && !row.modelData.id ? theme.inkDimmer : theme.inkDim
                            }
                            LabelText {
                                visible: !side.compact && row.group
                                rightPadding: 6
                                color: theme.inkDimmer
                                text: row.group ? (row.modelData.collapsed ? "▸ " : "▾ ") + row.modelData.ids.length : ""
                            }
                        }
                        onClicked: side.choose(row.modelData)
                        onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(row.index, ListView.Contain)
                        // Consume the platform context request here. Opening
                        // during a right tap can deliver the very same request
                        // to the newly visible group name editor on Windows.
                        ContextMenu.onRequested: side.beginEdit(row.modelData, false)
                        Keys.onMenuPressed: side.beginEdit(row.modelData, false)
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier) {
                                event.accepted = true
                                side.beginEdit(row.modelData, false)
                            }
                        }
                        TapHandler {
                            acceptedButtons: Qt.MiddleButton
                            onTapped: {
                                if (row.modelData.id && side.current(row.modelData.id))
                                    side.deck.closePage(row.modelData.id, true)
                            }
                        }
                    }
                    Small {
                        visible: !side.compact && !!row.modelData.id
                        objectName: "feriaSpaceClose_" + row.index
                        iconSource: "../../assets/icons/lucide/x.svg"
                        helpText: "Close " + row.modelData.title
                        implicitWidth: 24
                        implicitHeight: 28
                        opacity: row.active || hovered || visualFocus || pick.hovered ? 1 : 0.54
                        onClicked: if (side.current(row.modelData.id)) side.deck.closePage(row.modelData.id, true)
                    }
                }
            }
        }
        RowLayout {
            visible: !side.editing
            Layout.fillWidth: true
            spacing: 0
            RowButton {
                objectName: "feriaServiceNew"
                glyph: "../../assets/icons/lucide/minus.svg"
                plus: true
                text: side.width < 220 ? "New space" : "New " + side.singular.toLowerCase()
                Accessible.name: "New " + side.singular.toLowerCase()
                onClicked: side.addSpace(side.privateMode)
            }
            Small {
                visible: !side.compact && !side.privateMode
                objectName: "feriaSpacePrivate"
                iconSource: "../../assets/icons/lucide/eye-off.svg"
                helpText: "New private " + side.singular.toLowerCase()
                onClicked: side.addSpace(true)
            }
            Small {
                visible: !side.compact
                objectName: "feriaSpaceGroup"
                iconSource: "../../assets/icons/lucide/folder-open.svg"
                helpText: "Group this " + side.singular.toLowerCase()
                onClicked: side.editActive()
            }
        }
        ColumnLayout {
            id: editor
            readonly property var row: side.target?.row || null
            readonly property bool group: row?.kind === "group"
            readonly property bool pin: row?.kind === "pin"
            readonly property bool actions: !side.target?.groupOnly
            visible: side.editing
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                LabelText {
                    text: editor.row?.title || ""
                    Layout.fillWidth: true
                    font.weight: Font.DemiBold
                    leftPadding: 6
                }
                Small {
                    id: cancelEdit
                    objectName: "feriaSpaceCancel"
                    iconSource: "../../assets/icons/lucide/x.svg"
                    helpText: "Cancel (Esc)"
                    onClicked: { side.reset(); side.focusPage() }
                }
            }
            ColumnLayout {
                visible: !editor.pin
                Layout.fillWidth: true
                spacing: 5
                LabelText {
                    Layout.fillWidth: true
                    text: "Group name"
                    color: theme.inkDim
                    leftPadding: 5
                }
                TextField {
                    id: groupField
                    objectName: "feriaSpaceGroupName"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    implicitHeight: 34
                    placeholderText: "Ungrouped"
                    Accessible.name: "Group name"
                    placeholderTextColor: theme.inkDimmer
                    color: theme.ink
                    maximumLength: 64
                    leftPadding: 9; rightPadding: 9
                    selectByMouse: true
                    font.family: theme.ui
                    font.pixelSize: 13
                    background: Rectangle {
                        radius: 7; color: theme.glassTint
                        border.color: groupField.activeFocus ? theme.gold : theme.edge
                    }
                    onAccepted: if (applyGroup.enabled) side.change("group")
                    Keys.onEscapePressed: side.cancelEditing()
                }
                AccountUi.AccountButton {
                    id: applyGroup
                    objectName: "feriaSpaceApplyGroup"
                    implicitHeight: 32
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    variant: enabled ? "primary" : "secondary"
                    enabled: !!editor.row && groupField.text.trim() !== editor.row.group
                    text: !groupField.text.trim() && editor.row?.group ? "Ungroup"
                        : editor.group ? "Rename group" : "Set group"
                    onClicked: side.change("group")
                }
            }
            RowButton {
                objectName: "feriaSpacePin"
                visible: editor.actions && !editor.group && !side.privateMode
                glyph: "../../assets/icons/lucide/bookmark-check.svg"
                text: editor.pin ? "Unpin from sidebar" : "Pin to sidebar"
                onClicked: side.change("pin")
            }
            RowButton {
                objectName: "feriaSpaceDuplicate"
                visible: editor.actions && !!editor.row?.id
                glyph: "../../assets/icons/lucide/minus.svg"; plus: true
                text: "Duplicate"
                onClicked: side.change("duplicate")
            }
            RowButton {
                objectName: "feriaSpaceMute"
                visible: editor.actions && !!editor.row?.id
                glyph: "../../assets/icons/lucide/volume-x.svg"
                text: side.deck?.entries[editor.row?.id]?.browser?.audioMuted ? "Unmute space" : "Mute space"
                onClicked: side.change("mute")
            }
            RowButton {
                objectName: "feriaSpaceDetach"
                visible: editor.actions && !!editor.row?.id
                glyph: "../../assets/icons/lucide/picture-in-picture-2.svg"
                text: "Move to window"
                onClicked: side.change("detach")
            }
            RowButton {
                objectName: "feriaSpaceCloseGroup"
                visible: editor.group
                glyph: "../../assets/icons/lucide/x.svg"
                text: "Close unpinned spaces"
                onClicked: side.change("closeGroup")
            }
            Item { Layout.fillHeight: true }
        }
        Item { visible: !side.editing; Layout.fillHeight: true }
        LabelText {
            Layout.fillWidth: true
            visible: !side.editing && !side.compact && !!text
            Accessible.role: Accessible.StatusBar
            text: side.host.controller.toast || ""
            leftPadding: 7
            rightPadding: 4
            font.pixelSize: 12
            wrapMode: Text.Wrap
            maximumLineCount: 2
            color: theme.inkDim
        }
        Rectangle {
            Layout.fillWidth: true
            visible: !side.editing
            height: 1
            color: theme.edge
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !side.editing
            spacing: 0
            RowButton {
                objectName: "feriaServiceHistory"
                visible: !side.privateMode
                glyph: "../../assets/icons/tracker-history.svg"
                text: "History"
                onClicked: side.toolsRequested("history")
            }
            RowButton {
                objectName: "feriaServiceDownloads"
                glyph: "../../assets/icons/lucide/download.svg"
                text: "Downloads"
                onClicked: side.deck.showDownloads()
            }
            RowButton {
                objectName: "feriaServiceSaved"
                glyph: "../../assets/icons/reader2/bookmark.svg"
                text: "Saved"
                onClicked: side.toolsRequested("bookmarks")
            }
            RowButton {
                objectName: "feriaServiceSettings"
                glyph: "../../assets/icons/lucide/sliders-horizontal.svg"
                text: "Settings"
                onClicked: side.toolsRequested("settings")
            }
        }
    }
    MouseArea {
        id: resize
        objectName: "feriaSpaceResize"
        anchors.right: parent.right
        width: 6; height: parent.height
        enabled: !side.compact && side.host.width >= 900
        hoverEnabled: true
        cursorShape: Qt.SplitHCursor
        preventStealing: true
        property real offset: 0
        onPressed: event => offset = event.x
        onPositionChanged: event => {
            if (pressed) side.dragWidth = Math.round(Math.max(180, Math.min(280, side.width + event.x - offset)))
        }
        onReleased: {
            if (side.dragWidth) side.remember("sidebarWidth", side.dragWidth)
            side.dragWidth = 0
        }
        onCanceled: side.dragWidth = 0
        Rectangle {
            anchors.right: parent.right
            height: parent.height; width: 1
            color: resize.containsMouse || resize.pressed ? theme.gold : "transparent"
        }
    }
}
