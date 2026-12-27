pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import "../account" as AccountUi
import ".." as Colosseum

RowLayout {
    id: bar
    required property var deck
    required property var rows
    required property var matches
    required property bool listActive
    signal closeCopies(var picks)
    property bool recentFirst: false
    property string workspace: deck?.activeWorkspace || ""
    property bool allowDuplicates: true
    property var picks: []
    readonly property bool copies: mode.currentIndex === 7
    readonly property var filtered: {
        if (!deck || !rows.length) return []
        if (copies) {
            if (!allowDuplicates || !deck.closeQueue?.reviewCopies) return []
            // Keep the protected copy with its extra tabs when sorting.
            deck.sessions.revision
            return deck.closeQueue.reviewCopies(deck.closeQueue.available())
        }
        const choice = mode.currentIndex
        const list = rows.filter(row => {
            if (choice <= 0) return true
            if (choice === 1) return (row.target.workspace || "") === workspace
            if (choice === 2) return !!row.target.pinned
            const item = deck.entries?.[row.id]
            const view = item?.browser
            if (choice === 3) return view?.recentlyAudible
            if (choice === 4) return view?.audioMuted
            if (choice === 5) return view?.lifecycleState === WebEngineView.LifecycleState.Frozen
            return item?.deferred || view?.discarded
        })
        if (recentFirst) list.sort((a,b) => (b.browserUseOrder || 0) - (a.browserUseOrder || 0))
        return list
    }
    readonly property var reviewable: copies ? matches.filter(row => !!row.review).map(row => row.review) : []
    readonly property var selected: reviewable.filter(item => isPicked(item))
    function isPicked(item) {
        return !!item && picks.some(pick => pick.id === item.id && pick.keeper === item.keeper
            && pick.url === item.url && pick.document === item.document && pick.host === item.host)
    }
    function toggle(item) {
        if (!item) return
        const next = selected.filter(pick => pick.id !== item.id)
        picks = isPicked(item) ? next : next.concat([item])
    }
    // Clear the controls when leaving the open-tab list. Jumping straight
    // to a service's settings never needs to initialize or reset them.
    onListActiveChanged: if (!listActive) reset()
    function reset() {
        mode.currentIndex = 0
        picks = []
        recentFirst = false
    }
    function findCopies() { if (allowDuplicates) mode.currentIndex = 7 }
    Colosseum.Theme { id: theme }
    component Action: AccountUi.AccountButton {
        implicitHeight: 34
        implicitWidth: Math.max(72, contentItem.implicitWidth + 22)
        variant: "secondary"
    }
    FeriaBrowserPicker {
        id: mode
        objectName: "feriaTabFilter"
        label: "Filter open tabs"
        Layout.maximumWidth: bar.copies && bar.width < 510 ? 132 : 182
        model: ["All tabs", "This workspace", "Pinned", "Playing audio", "Muted", "Frozen", "Unloaded"]
            .concat(bar.allowDuplicates ? ["Duplicates"] : [])
        onCurrentIndexChanged: bar.picks = []
    }
    Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        visible: !bar.copies || bar.width >= 510
        text: bar.copies ? "In this workspace" : bar.matches.length === 1 ? "1 tab" : bar.matches.length + " tabs"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 12
        leftPadding: 5
    }
    Action {
        objectName: "feriaRecentTabsFirst"
        visible: !bar.copies
        text: "Recent first"
        variant: "tab"
        selected: bar.recentFirst
        Accessible.checkable: true
        Accessible.checked: selected
        onClicked: bar.recentFirst = !bar.recentFirst
    }
    Action {
        objectName: "feriaReviewCopies"
        visible: bar.allowDuplicates && !bar.copies && bar.width >= 470 && !!bar.deck?.closeQueue
        text: "Find duplicates"
        onClicked: bar.findCopies()
    }
    Action {
        objectName: "feriaSelectCopies"
        visible: bar.copies
        enabled: bar.reviewable.length > 0
        text: bar.selected.length === bar.reviewable.length && bar.selected.length ? "Clear" : "Select extras"
        onClicked: bar.picks = bar.selected.length === bar.reviewable.length ? [] : bar.reviewable.slice()
    }
    Action {
        objectName: "feriaCloseCopies"
        visible: bar.copies
        text: "Close (" + bar.selected.length + ")"
        enabled: !!bar.selected.length && !bar.deck?.closeQueue?.busy
        variant: enabled ? "primary" : "secondary"
        onClicked: bar.closeCopies(bar.selected.slice())
    }
}
