pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// A presentation of two existing deck entries. Neither the web views nor
// their history, profile, focus lease or close controllers move to a new owner.
Item {
    id: split
    objectName: "feriaSplitView"
    required property var deck
    property var pair: null
    property real fraction: 0.5
    property bool stacked: false
    readonly property int header: 38
    readonly property int handle: 10
    readonly property bool vertical: stacked || width < 690
    readonly property real span: Math.max(0, (vertical ? height : width) - handle)
    readonly property real minimum: Math.min(span / 2, vertical ? 190 : 300)
    readonly property int extent: Math.round(Math.max(minimum, Math.min(span - minimum, span * fraction)))
    readonly property var first: pair ? pair[0] : null
    readonly property var second: pair ? pair[1] : null
    readonly property bool selected: !!(pair && containsId(deck.sessions.activeId))
    readonly property bool showing: selected && deck.displayed && !deck.suppressed && deck.ready
        && (!vertical || height >= 400) && width >= 340
        && compatible(first, second)
    readonly property bool possible: !!partner("")
    readonly property bool roomy: width >= 340 && (width >= 690 || height >= 400)
    visible: showing
    Colosseum.Theme { id: theme }

    function containsId(id) {
        return !!(first && second && (id === first.sessionId || id === second.sessionId))
    }
    function other(id) {
        return !containsId(id) ? "" : id === first.sessionId ? second.sessionId : first.sessionId
    }
    function eligible(entry) {
        return !!(entry && !entry.retiring && !entry.closePending && !entry.hostWindow && !entry.fullSizeHost
            && entry.browser && !entry.browser.closingSession && !entry.browser.adoptingWindowRequest
            && !entry.browser.fullScreenActive && !entry.browser.rendererLost
            && /^https?:\/\//i.test(String(entry.browser.url)))
    }
    function compatible(a, b) {
        return a !== b && eligible(a) && eligible(b)
            && a.workspace === b.workspace
            && !!a.descriptor.privateBrowsing === !!b.descriptor.privateBrowsing
            && a.browser.profile === b.browser.profile
    }
    function partner(requested) {
        const active = deck.activeEntry
        if (!eligible(active)) return null
        if (requested && requested !== active.sessionId) {
            const candidate = deck.entries[requested]
            return compatible(active, candidate) ? candidate : null
        }
        deck.sessions.revision
        deck.presentationRevision
        const tabs = deck.sessions.browsers()
        const index = tabs.findIndex(row => row.id === active.sessionId)
        for (let i = 1; i < tabs.length; ++i) {
            const candidate = deck.entries[tabs[(index + i) % tabs.length].id]
            if (compatible(active, candidate)) return candidate
        }
        return null
    }
    function start(id) {
        const candidate = partner(id)
        if (!deck.ready || !candidate || !roomy) return false
        fraction = 0.5
        stacked = false
        pair = [deck.activeEntry, candidate]
        return true
    }
    function openLink(source, url) {
        if (!deck.ready || !roomy || source !== deck.activeEntry || !eligible(source)) return
        // Use the normal tab and address policy. A brand-new page can still
        // be blank here, so keep both IDs and show only once it has a web URL.
        const id = deck.openWebTab(!!source.descriptor.privateBrowsing, false, url)
        const target = id ? deck.entries[id] : null
        if (!target || source !== deck.activeEntry) return
        fraction = 0.5
        stacked = false
        pair = [source, target]
    }
    function end() {
        pair = null
    }
    function toggle() {
        if (selected) { end(); return true }
        return start("")
    }
    function swap() {
        if (!showing) return
        pair = [second, first]
        fraction = 1 - fraction
    }
    function select(entry) {
        if (!showing || !entry || !containsId(entry.sessionId)) return
        if (entry !== deck.activeEntry && !deck.activate(entry.sessionId)) return
        if (entry.browser) entry.browser.forceActiveFocus()
    }
    function resizeTo(offset) {
        if (span > 0) fraction = Math.max(minimum, Math.min(span - minimum, offset)) / span
    }
    // Promote the page on the original press, then leave the event
    // unaccepted so WebEngine gets that same press and release.
    MouseArea {
        readonly property bool next: split.deck.activeEntry === split.first
        x: next && !split.vertical ? split.extent + split.handle : 0
        y: split.header + (next && split.vertical ? split.extent + split.handle : 0)
        width: split.vertical ? split.width : next ? split.width - x : split.extent
        height: split.vertical && !next ? split.extent - y : split.height - y
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => {
            mouse.accepted = false
            split.select(next ? split.second : split.first)
        }
    }
    component PaneHeader: Rectangle {
        id: bar
        required property var entry
        readonly property bool current: !!entry && entry === split.deck.activeEntry
        readonly property var page: entry ? entry.browser : null
        height: split.header
        color: theme.biblioWashTop
        RowLayout {
            anchors { fill: parent; leftMargin: 4; rightMargin: 4; bottomMargin: 2 }
            spacing: 4
            AccountUi.AccountButton {
                id: label
                objectName: bar.entry ? "feriaPane_" + bar.entry.sessionId : ""
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                text: bar.page ? bar.page.siteOrigin + "  ·  " + bar.page.title : ""
                variant: "tab"
                selected: bar.current
                Accessible.name: "Focus page " + text
                onClicked: split.select(bar.entry)
                contentItem: Text {
                    text: label.text
                    textFormat: Text.PlainText
                    leftPadding: 10; rightPadding: 8
                    font.family: theme.ui
                    font.pixelSize: 12
                    font.weight: bar.current ? Font.DemiBold : Font.Medium
                    color: bar.current ? theme.gold : theme.ink
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
            FeriaPageToolButton {
                visible: bar.entry === split.second
                objectName: visible ? "feriaSplitSwap" : ""
                helpText: "Swap pages"
                iconSource: "../../assets/icons/lucide/arrow-left-right.svg"
                iconRotation: split.vertical ? 90 : 0
                onClicked: split.swap()
            }
            AccountUi.AccountButton {
                visible: bar.entry === split.second && split.width >= 690 && split.height >= 400
                objectName: visible ? "feriaSplitLayout" : ""
                text: split.vertical ? "Side by side" : "Stack"
                Accessible.name: text
                variant: "tab"
                implicitWidth: contentItem.implicitWidth + 20
                implicitHeight: 32
                onClicked: split.stacked = !split.stacked
            }
            FeriaPageToolButton {
                visible: bar.entry === split.second
                objectName: visible ? "feriaSplitEnd" : ""
                helpText: "Leave split view and keep both tabs (Alt+Shift+N)"
                iconSource: "../../assets/icons/lucide/x.svg"
                onClicked: split.end()
            }
        }
        Rectangle {
            anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
            height: 2
            color: bar.current ? theme.gold : theme.edge
        }
    }
    PaneHeader {
        entry: split.first
        width: split.vertical ? split.width : split.extent
    }
    PaneHeader {
        entry: split.second
        x: split.vertical ? 0 : split.extent + split.handle
        y: split.vertical ? split.extent + split.handle : 0
        width: split.width - x
    }
    Rectangle {
        id: divider
        objectName: "feriaSplitDivider"
        color: grab.containsMouse || grab.pressed || activeFocus ? theme.gold : theme.edge
        x: split.vertical ? 0 : split.extent
        y: split.vertical ? split.extent : 0
        width: split.vertical ? split.width : split.handle
        height: split.vertical ? split.handle : split.height
        activeFocusOnTab: true
        Accessible.role: Accessible.Splitter
        Accessible.name: "Resize pages with arrows. Press Return to center."
        Keys.onLeftPressed: split.resizeTo(split.extent - 24)
        Keys.onUpPressed: split.resizeTo(split.extent - 24)
        Keys.onRightPressed: split.resizeTo(split.extent + 24)
        Keys.onDownPressed: split.resizeTo(split.extent + 24)
        Keys.onReturnPressed: split.fraction = 0.5
        MouseArea {
            id: grab
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: split.vertical ? Qt.SplitVCursor : Qt.SplitHCursor
            property real hold: 0
            onPressed: mouse => {
                hold = split.vertical ? mouse.y : mouse.x
                divider.forceActiveFocus()
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                const p = mapToItem(split, mouse.x, mouse.y)
                split.resizeTo((split.vertical ? p.y : p.x) - hold)
            }
            onDoubleClicked: split.fraction = 0.5
        }
    }
}
