pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// This page is a projection of regular browsing history, including when
// explicitly opened from a private tab. It never writes a visit of its own.
ColumnLayout {
    id: historyPage
    required property var rows
    required property int total
    required property var account
    required property int generation
    property bool allowNewTab: false
    property bool allowGroup: false
    signal openGroup(string name, var pages)
    signal navigate(string url)
    signal openInTab(string url)
    signal removeOne(string url)
    signal clearAll()
    signal report(string text)
    property alias query: search.text
    property string selectedHost: ""
    property bool bySite: false
    property int days: 0
    property double now: Date.now()
    property var selected: ({})
    property bool confirming: false
    readonly property var selection: Object.values(selected)
    readonly property bool compact: width < 740
    readonly property var matches: {
        const earliest = new Date(now)
        earliest.setHours(0, 0, 0, 0)
        if (days) earliest.setDate(earliest.getDate() - days + 1)
        return rows.filter(row => (!days || Number(row.at) >= earliest.getTime())
            && (!selectedHost || host(row.url) === selectedHost))
    }
    // Entries arrive most recent first. Map preserves that order both
    // between sites and within a site, without reordering the visit store.
    readonly property var sites: {
        const groups = new Map()
        if (bySite) {
            for (const row of matches) {
                const key = host(row.url)
                if (!groups.has(key)) groups.set(key, [])
                groups.get(key).push(row)
            }
        }
        return groups
    }
    readonly property var filtered: {
        if (!bySite) return matches
        const result = []
        for (const pages of sites.values()) result.push(...pages)
        return result
    }
    readonly property bool groupSelection: allowGroup && selection.length > 1
    readonly property bool allSelected: filtered.length > 0
        && filtered.every(row => selected[row.url] !== undefined)
    spacing: 12
    Colosseum.Theme { id: theme }
    function host(address) {
        const result = /^https?:\/\/([^/?#]+)/i.exec(String(address || ""))
        return result ? result[1].replace(/^.*@/, "").toLowerCase() : ""
    }
    function day(at) {
        if (!Number(at)) return "Earlier"
        const when = new Date(Number(at))
        const reference = new Date(now)
        if (when.toDateString() === reference.toDateString()) return "Today"
        reference.setDate(reference.getDate() - 1)
        if (when.toDateString() === reference.toDateString()) return "Yesterday"
        return Qt.formatDate(when, "dddd, d MMMM yyyy")
    }
    function reset() {
        search.text = ""
        days = 0
        now = Date.now()
        selectedHost = ""
        bySite = false
        resetSelection()
        list.positionViewAtBeginning()
    }
    function focusSearch() { search.forceActiveFocus(); search.selectAll() }
    function resetSelection() { selected = ({}); confirming = false }
    function toggle(row) {
        const next = Object.assign({}, selected)
        if (next[row.url]) delete next[row.url]
        else next[row.url] = row
        selected = next
        confirming = false
    }
    function selectAll() {
        const next = {}
        if (!allSelected) for (const row of filtered) next[row.url] = row
        selected = next
        confirming = false
    }
    function openPages(pages) {
        if (!allowGroup || !visible || generation !== account?.browserGeneration
                || pages.length < 2 || pages.length > 50) return
        const first = host(pages[0].url)
        const name = first && pages.every(row => host(row.url) === first) ? first : "History"
        openGroup(name, pages)
    }
    function removeSelection() {
        if (!selection.length) { confirming = true; return }
        const count = selection.length
        const saved = account.removeBrowserHistoryEntries(generation, selection)
        resetSelection()
        report(saved ? (count === 1 ? "Removed one page." : "Removed " + count + " pages.")
                     : "Couldn’t remove these visits. Check the list and try again.")
    }
    onQueryChanged: resetSelection()
    onSelectedHostChanged: resetSelection()
    onDaysChanged: resetSelection()
    onVisibleChanged: if (!visible) resetSelection()
    onGenerationChanged: resetSelection()
    onFilteredChanged: if (list) list.positionViewAtBeginning()

    component Caption: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(64, contentItem.implicitWidth + 24)
        implicitHeight: 36
        Accessible.name: text
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        TextField {
            id: search
            objectName: "feriaBrowserHistorySearch"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: 42
            verticalAlignment: TextInput.AlignVCenter
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 15
            leftPadding: 16; rightPadding: 12
            placeholderText: "Search history by title or address"
            placeholderTextColor: theme.inkDimmer
            selectByMouse: true
            Accessible.name: "Search browsing history"
            background: Rectangle {
                radius: 12
                color: theme.glassTint
                border.color: search.activeFocus ? theme.gold : theme.edge
                border.width: search.activeFocus ? 2 : 1
            }
            onAccepted: if (list.count) historyPage.navigate(historyPage.filtered[0].url)
            Keys.onDownPressed: if (list.count) {
                list.currentIndex = 0
                list.forceActiveFocus()
            }
        }
        Action {
            objectName: "feriaHistoryBySite"
            text: "By site"
            variant: historyPage.bySite ? "primary" : "link"
            Accessible.checkable: true
            Accessible.checked: historyPage.bySite
            Accessible.name: "Group history by site"
            onClicked: historyPage.bySite = !historyPage.bySite
        }
        Action {
            objectName: "feriaBrowserClearHistory"
            text: historyPage.selection.length ? "Remove selected (" + historyPage.selection.length + ")" : "Clear history"
            enabled: historyPage.total > 0 && !historyPage.confirming
            onClicked: historyPage.removeSelection()
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: historyPage.confirming
        Caption {
            Layout.fillWidth: true
            text: "Remove all regular browsing history? Bookmarks and downloads stay."
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
        Action { text: "Cancel"; onClicked: historyPage.confirming = false }
        Action {
            objectName: "feriaConfirmClearHistory"
            text: "Clear all"
            variant: "primary"
            onClicked: { historyPage.resetSelection(); historyPage.clearAll() }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        visible: !historyPage.confirming
        Repeater {
            objectName: "feriaHistoryDateFilters"
            model: [0, 1, 7, 30]
            delegate: Action {
                required property int modelData
                objectName: "feriaHistoryDays_" + modelData
                variant: historyPage.days === modelData ? "primary" : "link"
                text: modelData === 0 ? "All time" : modelData === 1 ? "Today" : modelData + " days"
                onClicked: historyPage.days = modelData
            }
        }
        Item { Layout.fillWidth: true }
        Caption {
            visible: !historyPage.compact
            text: list.count === 1 ? "1 page" : list.count + " pages"
            Layout.rightMargin: 12
        }
        Action {
            objectName: "feriaSelectAllVisits"
            enabled: list.count > 0
            text: historyPage.allSelected ? "Deselect all" : "Select all"
            variant: "link"
            onClicked: historyPage.selectAll()
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: !!historyPage.selectedHost || historyPage.groupSelection
        Caption {
            Layout.fillWidth: true
            color: theme.gold
            text: historyPage.groupSelection && historyPage.selection.length > 50
                ? "Choose up to 50 pages for a group"
                : historyPage.selectedHost ? "Visits to " + historyPage.selectedHost : "Selected pages"
        }
        Action {
            objectName: "feriaOpenHistorySelection"
            visible: historyPage.groupSelection && historyPage.selection.length <= 50
            text: "Open " + historyPage.selection.length + " as group"
            onClicked: historyPage.openPages(historyPage.selection)
        }
        Action {
            objectName: "feriaAllHistorySites"
            visible: !!historyPage.selectedHost
            text: "All sites"
            onClicked: historyPage.selectedHost = ""
        }
    }
    ListView {
        id: list
        objectName: "feriaBrowserHistoryList"
        Layout.fillWidth: true; Layout.fillHeight: true
        clip: true
        spacing: 3
        reuseItems: true
        model: historyPage.filtered
        keyNavigationEnabled: true
        highlightMoveDuration: 90
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
        Keys.onPressed: event => {
            const current = historyPage.filtered[currentIndex]
            if (event.matches(StandardKey.SelectAll)) historyPage.selectAll()
            else if (event.matches(StandardKey.Find)) historyPage.focusSearch()
            else if (current && event.key === Qt.Key_Space) historyPage.toggle(current)
            else if (current && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
                historyPage.navigate(current.url)
            else if (historyPage.selection.length && event.key === Qt.Key_Delete) historyPage.removeSelection()
            else return
            event.accepted = true
        }
        delegate: Column {
            id: entry
            required property int index
            required property var modelData
            readonly property string domain: historyPage.host(modelData.url)
            readonly property string label: modelData.title || modelData.url
            readonly property string dateLabel: historyPage.day(modelData.at)
            readonly property bool chosen: !!historyPage.selected[modelData.url]
            width: Math.max(0, list.width - 14)
            readonly property var previous: historyPage.filtered[index - 1]
            readonly property var sitePages: historyPage.bySite && (!previous || historyPage.host(previous.url) !== domain)
                ? historyPage.sites.get(domain) : null
            RowLayout {
                width: parent.width
                height: 38
                visible: historyPage.bySite ? !!entry.sitePages
                    : !entry.previous || historyPage.day(entry.previous.at) !== entry.dateLabel
                Caption {
                    objectName: "feriaHistoryHeading_" + entry.index
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: entry.sitePages ? entry.domain + "   ·   " + entry.sitePages.length
                        + (entry.sitePages.length === 1 ? " page" : " pages") : entry.dateLabel
                    color: theme.gold
                    font.weight: Font.DemiBold
                    font.pixelSize: 14
                }
                Action {
                    objectName: "feriaOpenHistorySite_" + entry.index
                    visible: historyPage.allowGroup && !historyPage.selection.length
                        && !!entry.sitePages && entry.sitePages.length > 1 && entry.sitePages.length <= 50
                    text: "Open in tab group"
                    variant: "link"
                    Accessible.name: "Open matching pages for " + entry.domain + " in a tab group"
                    onClicked: historyPage.openPages(entry.sitePages)
                }
            }
            Rectangle {
                width: parent.width
                height: 68
                radius: 12
                color: entry.chosen || openPage.hovered ? theme.glassHi : theme.glassTint
                border.color: list.activeFocus && entry.ListView.isCurrentItem ? theme.gold : "transparent"
                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                    spacing: 12
                    FeriaBrowserCheckBox {
                        objectName: "feriaSelectVisit_" + entry.index
                        Layout.fillWidth: false
                        Layout.preferredWidth: 26
                        Accessible.name: "Select " + entry.label
                        checked: entry.chosen
                        onClicked: historyPage.toggle(entry.modelData)
                    }
                    Caption {
                        visible: !historyPage.compact
                        Layout.preferredWidth: historyPage.bySite ? 100 : 48
                        text: entry.modelData.at ? Qt.formatDateTime(new Date(Number(entry.modelData.at)),
                            historyPage.bySite ? "d MMM, hh:mm" : "hh:mm") : ""
                    }
                    // A local monogram also works offline and does not ask the
                    // network (or a different profile) for historical favicons.
                    Rectangle {
                        Layout.preferredWidth: 36; Layout.preferredHeight: 36
                        radius: 10; color: theme.glassHi
                        Caption {
                            anchors.centerIn: parent
                            text: entry.domain.replace(/^www\./, "").charAt(0).toUpperCase()
                            color: theme.ink; font.pixelSize: 17; font.weight: Font.DemiBold
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 1
                        Action {
                            id: openPage
                            objectName: "feriaBrowserHistory_" + entry.index
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: 28
                            text: entry.label
                            variant: "link"
                            onClicked: historyPage.navigate(entry.modelData.url)
                            contentItem: Caption {
                                text: openPage.text
                                font.pixelSize: 15; font.weight: Font.DemiBold
                                color: openPage.activeFocus || openPage.hovered ? theme.gold : theme.ink
                            }
                        }
                        Caption { Layout.fillWidth: true; text: entry.modelData.url }
                    }
                    Action {
                        objectName: "feriaVisitsForSite_" + entry.index
                        text: "This site"
                        variant: "link"
                        visible: !!entry.domain && !historyPage.selectedHost && !historyPage.bySite
                        onClicked: historyPage.selectedHost = entry.domain
                        Accessible.name: "Show history for " + entry.domain
                    }
                    Action {
                        objectName: "feriaHistoryNewTab_" + entry.index
                        text: "New tab"
                        variant: "link"
                        visible: historyPage.allowNewTab && !historyPage.compact
                        onClicked: historyPage.openInTab(entry.modelData.url)
                        Accessible.name: "Open " + entry.label + " in a new tab"
                    }
                    Action {
                        objectName: "feriaBrowserHistoryRemove_" + entry.index
                        text: "Remove"
                        variant: "link"
                        onClicked: { historyPage.resetSelection(); historyPage.removeOne(entry.modelData.url) }
                        Accessible.name: "Remove from history " + entry.label
                    }
                }
            }
        }
        Caption {
            objectName: "feriaBrowserHistoryEmpty"
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 24)
            visible: !list.count
            text: historyPage.total ? "No visited pages match these filters."
                                    : "Pages visited in regular tabs appear here."
        }
    }
}
