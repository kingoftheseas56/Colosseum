pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel

// A browser library alongside the live page. This is a projection of the same
// account and tab owners as the full library, with no second history store.
Rectangle {
    id: panel
    required property var deck
    required property var accountStore
    required property bool privateMode
    property string section: "Tabs"
    property real preferredWidth: 346
    property bool expanded: false
    readonly property real maximumWidth: Math.min(500, parent.width - 480)
    readonly property bool roomy: maximumWidth >= 320 && parent.height >= 400
    readonly property bool showing: expanded && roomy && !!deck && deck.ready
    signal dismissRequested()
    signal openRequested(string url, bool newTab)
    signal libraryRequested(string section)
    signal editTabRequested(string id)
    signal saveRequested()
    readonly property bool tabs: section === "Tabs"
    readonly property bool history: section === "History"
    readonly property bool reading: section === "Reading"
    readonly property var openTabs: {
        if (!visible || !tabs || !deck) return []
        deck.sessions.revision
        return TabModel.partition(deck.sessions.browsers(), privateMode, deck.activeWorkspace || "").tabs
    }
    readonly property var rows: {
        if (!visible || !accountStore || !deck) return []
        const term = filter.text.trim()
        if (tabs) {
            const words = term.toLowerCase().split(/\s+/)
            return openTabs.filter(row => {
                const text = [row.title, row.target.url, row.target.tabGroup].join(" ").toLowerCase()
                return words.every(word => text.includes(word))
            })
        }
        if (history) {
            if (privateMode) return []
            accountStore.browserHistory
            return accountStore.searchBrowserHistory(term)
        }
        accountStore.browserBookmarks
        const entries = accountStore.searchBrowserBookmarks(term)
        return reading ? entries.filter(row => row.reading).sort((a, b) =>
            Number(a.reading === "read") - Number(b.reading === "read")) : entries
    }

    function showSection(name) {
        section = name === "History" && privateMode ? "Tabs" : name
        expanded = true
        filter.clear()
        Qt.callLater(function() { if (panel.visible) filter.forceActiveFocus() })
    }
    function visit(row, fresh) {
        if (!row || !visible) return
        if (tabs) deck.presentTab(row.id)
        else openRequested(row.url, fresh)
    }
    function close() {
        expanded = false
        dismissRequested()
    }
    onPrivateModeChanged: {
        filter.clear()
        section = "Tabs"
    }
    onVisibleChanged: if (!visible) filter.clear()
    Connections {
        target: panel.accountStore
        ignoreUnknownSignals: true
        function onProfileChanged() {
            panel.expanded = false
            panel.section = "Tabs"
            filter.clear()
        }
    }

    color: theme.biblioWashTop
    clip: true
    Colosseum.Theme { id: theme }
    component Caption: Text {
        textFormat: Text.PlainText
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 13
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    component Action: AccountUi.AccountButton {
        implicitHeight: 32
        implicitWidth: Math.max(64, contentItem.implicitWidth + 18)
        Accessible.name: text
        variant: "tab"
    }
    component Tool: FeriaPageToolButton {
        implicitHeight: 30
        implicitWidth: 30
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Caption {
                Layout.fillWidth: true
                text: panel.privateMode ? "Private browsing" : "Library"
                font.family: theme.display
                font.pixelSize: 23
                font.weight: Font.DemiBold
            }
            Tool {
                objectName: "feriaPanelClose"
                iconSource: "../../assets/icons/reader2/close.svg"
                helpText: "Close side panel"
                onClicked: panel.close()
            }
        }
        RowLayout {
            spacing: 3
            Layout.fillWidth: true
            Repeater {
                model: panel.privateMode ? ["Tabs", "Saved", "Reading"] : ["Tabs", "Saved", "Reading", "History"]
                delegate: Action {
                    required property string modelData
                    objectName: "feriaPanel" + modelData
                    text: modelData
                    selected: panel.section === modelData
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    onClicked: panel.showSection(modelData)
                }
            }
        }
        TextField {
            id: filter
            Layout.fillWidth: true
            objectName: "feriaPanelSearch"
            implicitHeight: 36
            placeholderText: panel.tabs ? "Search tabs and groups" : panel.history ? "Search visits"
                : panel.reading ? "Search reading list" : "Search bookmarks"
            Accessible.name: placeholderText
            placeholderTextColor: theme.inkDimmer
            leftPadding: 12; rightPadding: 10
            autoScroll: true; selectByMouse: true
            color: theme.ink
            maximumLength: 512
            font.family: theme.ui; font.pixelSize: 13
            background: Rectangle { radius: 9; color: theme.glassTint; border.color: filter.activeFocus ? theme.gold : theme.edge }
            onAccepted: panel.visit(panel.rows[list.currentIndex], false)
            Keys.onDownPressed: list.incrementCurrentIndex()
            Keys.onUpPressed: list.decrementCurrentIndex()
            Keys.onEscapePressed: { if (text) clear(); else panel.close() }
        }
        ListView {
            id: list
            objectName: "feriaPanelList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: panel.rows
            onModelChanged: currentIndex = count ? 0 : -1
            highlightMoveDuration: 80
            spacing: 3
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
            delegate: RowLayout {
                id: entry
                required property var modelData
                required property int index
                readonly property var item: modelData.target || modelData
                readonly property bool current: panel.tabs && panel.deck && panel.deck.sessions.activeId === modelData.id
                readonly property string label: modelData.title || item.url || "New tab"
                readonly property string detail: (item.pinned ? "Pinned · " : "")
                    + (item.tabGroup ? item.tabGroup + " · " : "") + (item.folder ? item.folder + " · " : "")
                    + (panel.reading ? (item.reading === "read" ? "Read · " : "Unread · ") : "") + (item.url || "")
                spacing: 3
                width: Math.max(0, list.width - 12)
                height: 56
                Action {
                    objectName: "feriaPanelRow_" + entry.index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.fillHeight: true
                    leftPadding: 12
                    rightPadding: 10
                    topPadding: Math.max(0, (height - contentItem.implicitHeight) / 2)
                    selected: entry.current || (filter.activeFocus && list.currentIndex === entry.index)
                    Accessible.name: entry.label + " " + entry.detail
                    onClicked: panel.visit(entry.modelData, false)
                    FeriaLinkClick {
                        enabled: !panel.tabs
                        sourceEntry: panel.deck?.activeEntry || null
                        linkUrl: entry.modelData.url || ""
                    }
                    onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(entry.index, ListView.Contain)
                    contentItem: Column {
                        spacing: 4
                        Caption {
                            width: parent.width
                            text: entry.label
                            font.weight: Font.DemiBold
                            color: entry.current ? theme.gold : theme.ink
                        }
                        Caption { width: parent.width; color: theme.inkDim; font.pixelSize: 12; text: entry.detail }
                    }
                    TapHandler {
                        enabled: panel.tabs
                        acceptedButtons: Qt.MiddleButton | Qt.RightButton
                        onTapped: (point, button) => {
                            if (button === Qt.RightButton) panel.editTabRequested(entry.modelData.id)
                            else panel.deck.closePage(entry.modelData.id)
                        }
                    }
                }
                Tool {
                    objectName: "feriaPanelAction_" + entry.index
                    iconSource: panel.tabs ? "../../assets/icons/reader2/close.svg" : "../../assets/icons/lucide/minus.svg"
                    crossBar: !panel.tabs
                    helpText: panel.tabs ? "Close tab" : "Open in a background tab"
                    onClicked: {
                        if (panel.tabs) panel.deck.closePage(entry.modelData.id)
                        else panel.visit(entry.modelData, true)
                    }
                }
            }
            Caption {
                width: parent.width
                anchors.centerIn: parent
                visible: list.count === 0
                color: theme.inkDim
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: filter.text ? "No matches" : panel.tabs ? "No open tabs" : panel.history
                    ? "No visits yet" : panel.reading ? "Save a bookmark for later with Ctrl+D." : "Bookmark a page with Ctrl+D."
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Action {
                objectName: "feriaPanelPrimary"
                text: panel.tabs ? "New tab" : "Save page"
                visible: panel.tabs || !panel.history
                enabled: panel.tabs || !!(panel.deck && panel.deck.activeBrowser && panel.deck.activeBrowser.siteOrigin)
                onClicked: {
                    if (panel.tabs) panel.deck.openWebTab(panel.privateMode, true)
                    else panel.saveRequested()
                }
            }
            Item { Layout.fillWidth: true }
            Action {
                text: panel.tabs ? "Manage tabs" : panel.history ? "All history" : "Manage saved"
                variant: "link"
                onClicked: panel.libraryRequested(panel.section)
            }
        }
    }
    Rectangle {
        width: 1; height: parent.height
        color: resize.containsMouse || resize.pressed ? theme.gold : theme.edge
    }
    MouseArea {
        id: resize
        objectName: "feriaResizeBrowserPanel"
        width: 9; height: parent.height
        cursorShape: Qt.SplitHCursor
        hoverEnabled: true
        preventStealing: true
        property real offset: 0
        onPressed: event => offset = event.x
        onPositionChanged: event => {
            if (!pressed) return
            panel.preferredWidth = Math.round(Math.max(310, Math.min(panel.maximumWidth,
                panel.width + offset - event.x)))
        }
    }
}
