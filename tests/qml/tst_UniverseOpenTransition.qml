import QtQuick
import QtTest
import "../../qml" as House

Item {
    id: host
    width: 900
    height: 640

    property int started: 0
    property int lastTicket: 0
    property string mode: "fast"

    Flickable {
        id: page
        anchors.fill: parent
        clip: true
        contentHeight: section.implicitHeight + 20

        House.UniversesSection {
            id: section
            width: parent.width
            pageFlickable: page
            openingSpine: transition.active ? transition.spine : null
            openingFailed: transition.failed
            onUniverseRequested: (entry, origin, spine) => host.request(entry.name, spine, origin)
        }
    }

    House.UniverseOpenTransition { id: transition }

    House.UniverseOpeningIndicator {
        id: fallback
        anchors.horizontalCenter: parent.horizontalCenter
        y: 30
        width: 320
        height: 36
        visible: transition.active && !transition.inline
        universeName: transition.universeName
        failed: transition.failed
        reducedMotion: true
    }

    Loader {
        id: route
        onStatusChanged: {
            if (status === Loader.Ready) transition.finish(host.lastTicket)
            if (status === Loader.Error) transition.fail(host.lastTicket)
        }
    }

    Component { id: usablePage; Item { objectName: "franchiseFirstSection" } }

    Shortcut {
        sequence: "Escape"
        enabled: transition.active
        onActivated: {
            const focus = transition.origin
            transition.cancel()
            route.source = ""
            route.sourceComponent = null
            if (focus) section.restoreFocus(focus)
        }
    }

    function request(name, spine, origin) {
        transition.begin(name, name, spine, origin, ticket => {
            host.lastTicket = ticket
            host.started++
            if (host.mode === "fast") route.sourceComponent = usablePage
            if (host.mode === "error") route.source = "missing-universe-page.qml"
        })
    }

    TestCase {
        name: "UniverseOpenTransition"
        when: windowShown

        function init() {
            transition.cancel()
            route.source = ""
            route.sourceComponent = null
            host.lastTicket = 0
            host.started = 0
            host.mode = "fast"
            section.currentTab = "universes"
            page.contentY = 0
        }

        function select(name) {
            const search = findChild(section, "universesSearch")
            search.text = name
            tryVerify(() => section.shown.length > 0)
            const pile = findChild(section, "universesLedger")
            pile.forceLayout()
            const row = pile.children.find(child => child.entry?.name === section.shown[0].name)
            verify(row)
            const position = row.mapToItem(page.contentItem, 0, 0).y
            page.contentY = Math.max(0, Math.min(position - 25, page.contentHeight - page.height))
            return { pile, row }
        }

        function test_pointerGetsFeedbackBeforeFastSection() {
            const selection = select("Avatar")
            mouseClick(selection.row, selection.row.width / 2, selection.row.height / 2)
            compare(transition.phase, "waiting")
            compare(host.started, 0)
            compare(transition.spine, selection.row)
            compare(transition.origin, selection.pile)
            compare(transition.universeName, "Avatar: The Last Airbender")
            tryVerify(() => route.item?.objectName === "franchiseFirstSection")
            compare(host.started, 1)
            verify(!transition.active)
            verify(!fallback.visible)
        }

        function test_keyboardBackAndRepeatDiscardsStaleCallbacks() {
            host.mode = "slow"
            const selection = select("Avatar")
            selection.pile.currentIndex = 0
            selection.pile.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(transition, "phase", "loading")
            const old = host.lastTicket
            compare(transition.spine, selection.row)
            keyClick(Qt.Key_Return)
            compare(host.started, 1)
            compare(transition.ticket, old)

            keyClick(Qt.Key_Escape)
            tryCompare(transition, "active", false)
            tryCompare(selection.pile, "activeFocus", true)
            host.mode = "slow"
            const replacement = select("Star Wars")
            replacement.pile.currentIndex = 0
            replacement.pile.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(host, "started", 2)
            transition.finish(old)
            transition.fail(old)
            compare(transition.phase, "loading")
            compare(transition.universeName, "Star Wars")
            transition.finish(host.lastTicket)
            verify(!transition.active)
        }

        function test_failureLeavesReadableFallbackAndCanRetry() {
            host.mode = "error"
            host.request("Unavailable Universe", null, null)
            verify(fallback.visible)
            const label = findChild(fallback, "universeOpeningStatus")
            const highlight = findChild(fallback, "universeOpeningHighlight")
            compare(highlight.moving, false)
            compare(label.text, "Opening Unavailable Universe…")
            tryCompare(transition, "failed", true)
            compare(label.text, "Couldn’t open Unavailable Universe")
            host.mode = "fast"
            host.request("Unavailable Universe", null, null)
            tryCompare(host, "started", 2)
            verify(!transition.active)
            verify(!fallback.visible)
        }
    }
}
