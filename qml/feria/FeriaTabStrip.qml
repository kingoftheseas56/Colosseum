pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

// A projection of the shell's sessions. No second tab registry or page owners.
RowLayout {
    id: strip
    required property var deck
    readonly property var records: {
        if (!deck || !deck.sessions) return []
        deck.sessions.revision
        return deck.sessions.browsers()
    }
    readonly property int selectedIndex: records.findIndex(row => row.id === deck.sessions.activeId)
    signal editRequested(string sessionId)
    signal newRequested()
    spacing: 6
    Colosseum.Theme { id: theme }
    ListView {
        id: tabs
        objectName: "feriaTabStrip"
        Layout.fillWidth: true
        Layout.fillHeight: true
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: 4
        model: strip.records.length
        currentIndex: strip.selectedIndex
        highlightMoveDuration: 100
        onWidthChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
        WheelHandler {
            onWheel: event => {
                const delta = event.pixelDelta.x || event.pixelDelta.y || event.angleDelta.x || event.angleDelta.y
                tabs.contentX = Math.max(0, Math.min(tabs.contentWidth - tabs.width, tabs.contentX - delta))
                event.accepted = true
            }
        }
        delegate: Item {
            id: cell
            required property int index
            readonly property var row: strip.records[index] || null
            readonly property var tab: row ? row.target : ({})
            readonly property string sessionId: row ? row.id : ""
            readonly property var view: row && strip.deck && strip.deck.entries[sessionId]
                                        ? strip.deck.entries[sessionId].browser : null
            readonly property bool current: index === strip.selectedIndex
            readonly property bool sound: view && (view.recentlyAudible || view.audioMuted)
            width: Math.min(252, Math.max(172, (tabs.width + 4) / Math.max(1, tabs.count) - 4))
            height: tabs.height
            AccountUi.AccountButton {
                id: select
                anchors.fill: parent
                objectName: "feriaStripTab_" + cell.sessionId
                variant: "tab"
                selected: cell.current
                text: (cell.tab.privateBrowsing ? "Private · " : "") + (cell.tab.pinned ? "Pinned · " : "")
                    + (cell.tab.tabGroup ? cell.tab.tabGroup + " · " : "")
                    + ((cell.row && cell.row.title) || cell.tab.url || "New tab")
                Accessible.name: text
                Accessible.role: Accessible.PageTab
                Accessible.selected: selected
                ToolTip.visible: hovered && !closeButton.hovered && !muteButton.hovered
                ToolTip.delay: 650
                ToolTip.text: text.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                onClicked: strip.deck.activate(cell.sessionId)
                Keys.onMenuPressed: strip.editRequested(cell.sessionId)
                contentItem: Text {
                    text: select.text
                    textFormat: Text.PlainText
                    leftPadding: 10
                    rightPadding: (cell.sound ? 32 : 0) + (closeButton.visible ? 34 : 8)
                    verticalAlignment: Text.AlignVCenter
                    font.family: theme.ui
                    font.pixelSize: 12
                    font.weight: cell.current ? Font.DemiBold : Font.Medium
                    color: cell.current ? theme.gold : theme.ink
                    elide: Text.ElideRight
                }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton | Qt.RightButton
                    onTapped: (point, button) => {
                        if (button === Qt.MiddleButton) strip.deck.closePage(cell.sessionId)
                        else strip.editRequested(cell.sessionId)
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                FeriaPageToolButton {
                    id: muteButton
                    visible: cell.sound
                    iconSource: cell.view && cell.view.audioMuted
                        ? "../../assets/icons/lucide/volume-x.svg" : "../../assets/icons/lucide/volume-2.svg"
                    helpText: cell.view && cell.view.audioMuted ? "Unmute tab" : "Mute tab"
                    onClicked: strip.deck.toggleTabMute(cell.sessionId)
                }
                FeriaPageToolButton {
                    id: closeButton
                    objectName: "feriaStripClose_" + cell.sessionId
                    visible: !cell.tab.pinned
                    iconSource: "../../assets/icons/lucide/x.svg"
                    helpText: "Close tab"
                    onClicked: strip.deck.closePage(cell.sessionId)
                }
            }
        }
    }
    AccountUi.AccountButton {
        objectName: "feriaStripSplit"
        readonly property var split: strip.deck ? strip.deck.splitView || null : null
        visible: !!split && (split.selected || split.possible) && strip.width >= 640
        selected: !!split && split.selected
        text: selected ? "Unsplit" : "Split"
        variant: "tab"
        implicitWidth: contentItem.implicitWidth + 22
        implicitHeight: 32
        Accessible.name: text + " view (Alt+Shift+N)"
        onClicked: split.toggle()
    }
    FeriaPageToolButton {
        objectName: "feriaStripNew"
        iconSource: "../../assets/icons/lucide/minus.svg"
        crossBar: true
        helpText: "New tab (Ctrl+T)"
        onClicked: strip.newRequested()
    }
}
