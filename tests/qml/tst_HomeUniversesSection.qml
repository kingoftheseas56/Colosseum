import QtQuick
import QtTest
import "../../qml" as App

Item {
    id: host
    width: 1050; height: 500

    Flickable {
        id: page
        anchors.fill: parent
        clip: true
        contentHeight: board.implicitHeight + 18
        Column {
            id: board
            width: page.width
            Item { width: 1; height: 360 }
            App.UniversesSection {
                id: section
                width: board.width - 32
                x: 16
                spacing: 20
                pageFlickable: page
                installed: [
                    { extensionId: "com.colosseum.universe.onepiece", name: "One Piece" },
                    { extensionId: "com.colosseum.universe.cosmere", name: "Cosmere" }
                ]
            }
        }
    }
    SignalSpy { id: universeOpened; target: section; signalName: "universeRequested" }
    SignalSpy { id: tributeOpened; target: section; signalName: "tributeRequested" }

    TestCase {
        name: "HomeUniversesSection"
        when: windowShown

        function init() {
            host.width = 1050
            page.contentY = 300
            section.currentTab = "universes"
            findChild(section, "universesSearch").clear()
            universeOpened.clear()
            tributeOpened.clear()
        }

        function test_tabsAndLedger_data() {
            return [{ tag: "landscape", width: 1050 }, { tag: "compact", width: 420 }]
        }
        function test_tabsAndLedger(data) {
            host.width = data.width
            const tabs = findChild(section, "homeUniversesTabs")
            const universesTab = findChild(tabs, "homeUniversesTab_universes")
            const tributesTab = findChild(tabs, "homeUniversesTab_tributes")
            const ledger = findChild(section, "universesLedger")
            ledger.forceLayout()
            const first = ledger.children[0]
            compare(universesTab.width, tributesTab.width)
            compare(tabs.currentTab, "universes")
            verify(!section.roster.some(entry => entry.name === "Cosmere"))
            compare(first.height, 80)
            compare(first.width, ledger.width)
            compare(ledger.children[1].y - first.y - first.height, 24)

            tabs.forceActiveFocus()
            keyClick(Qt.Key_Right)
            compare(section.currentTab, "tributes")
            verify(!ledger.visible)
            const gallery = findChild(section, "universesTributeCarousel")
            compare(gallery.slides.length, 2)
            verify(gallery.visible)
            gallery.primaryClicked(1)
            compare(tributeOpened.signalArguments[0][0].name, "Cosmere")
            compare(tributeOpened.signalArguments[0][1], gallery)
            gallery.secondaryClicked(0)
            compare(universeOpened.signalArguments[0][0].page, "animeUniverse")
            compare(gallery.slides[1].secondaryLabel, "")
            keyClick(Qt.Key_Left)
            compare(section.currentTab, "universes")
        }

        function test_searchAndLedgerInvocationOrigins() {
            const tabs = findChild(section, "homeUniversesTabs")
            const search = findChild(section, "universesSearch")
            const ledger = findChild(section, "universesLedger")
            tabs.forceActiveFocus()
            keyClick(Qt.Key_Down)
            verify(search.activeFocus)
            search.text = "westeros"
            keyClick(Qt.Key_Return)
            compare(universeOpened.signalArguments[0][0].name, "A Song of Ice and Fire")
            compare(universeOpened.signalArguments[0][1], search)
            keyClick(Qt.Key_Down)
            verify(ledger.activeFocus)
            keyClick(Qt.Key_Return)
            compare(universeOpened.signalArguments[1][1], ledger)
            const scroll = page.contentY
            tabs.forceActiveFocus()
            section.restoreFocus(ledger)
            verify(ledger.activeFocus)
            compare(page.contentY, scroll)
            keyClick(Qt.Key_Up)
            verify(search.activeFocus)
            keyClick(Qt.Key_Up)
            verify(tabs.activeFocus)
        }
    }
}
