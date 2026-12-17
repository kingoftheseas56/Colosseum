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
    Loader {
        id: detail
        anchors.fill: parent
        active: false
        sourceComponent: Rectangle { color: "black" }
    }
    SignalSpy { id: universeOpened; target: section; signalName: "universeRequested" }
    SignalSpy { id: tributeOpened; target: section; signalName: "tributeRequested" }

    Component {
        id: portraitHost
        Window {
            id: phone
            property bool narrowPortrait: false
            property int gutter: 54
            property int rowHeight: 80
            property alias shelf: portraitShelf
            property alias flick: portraitFlick
            height: 650
            visible: true
            Flickable {
                id: portraitFlick
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: column.implicitHeight
                flickableDirection: Flickable.VerticalFlick
                Column {
                    id: column
                    x: phone.gutter
                    width: portraitFlick.width - 2 * x
                    App.UniversesSection {
                        id: portraitShelf
                        width: parent.width
                        pageFlickable: portraitFlick
                        spineHeight: phone.rowHeight
                        tabsVisible: phone.rowHeight === 80
                    }
                }
            }
        }
    }

    Component { id: textMeasure; TextMetrics {} }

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
            const gallery = findChild(section, "tributeExhibition")
            const firstRoom = findChild(gallery, "tributeRoom_0")
            const secondRoom = findChild(gallery, "tributeRoom_1")
            verify(gallery.visible)
            tryVerify(() => secondRoom.y >= firstRoom.y + firstRoom.height)
            compare(secondRoom.flipped, data.width > 720)
            verify(!findChild(gallery, "tributeBrowse_1").visible)
            keyClick(Qt.Key_Down)
            verify(firstRoom.activeFocus)
            keyClick(Qt.Key_Right)
            keyClick(Qt.Key_Return)
            compare(universeOpened.signalArguments[0][0].page, "animeUniverse")
            keyClick(Qt.Key_Left)
            keyClick(Qt.Key_Down)
            verify(secondRoom.activeFocus)
            keyClick(Qt.Key_Return)
            compare(tributeOpened.signalArguments[0][0].name, "Cosmere")
            compare(tributeOpened.signalArguments[0][1], secondRoom)
            tabs.forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(section.currentTab, "universes")
        }

        function test_roomRoundTrip() {
            section.tributeLayer = detail
            section.currentTab = "tributes"
            const room = findChild(section, "tributeRoom_1")
            const art = room.artwork
            tryVerify(() => art.ready && room.y > 0)
            page.contentY = room.mapToItem(board, 0, 0).y - 12
            const before = page.contentY
            mouseClick(art)
            compare(tributeOpened.count, 1)
            compare(tributeOpened.signalArguments[0][1], room)
            detail.active = true
            const flight = findChild(host, "tributeFlight")
            verify(section.tributeOpening)
            tryCompare(flight, "progress", 1)
            compare(flight.width, host.width)
            tryCompare(flight, "visible", false)
            detail.active = false
            section.restoreFocus(room)
            tryCompare(flight, "progress", 0)
            verify(room.activeFocus)
            compare(page.contentY, before)
            section.tributeLayer = null
        }

        function test_portraitSpines_data() {
            return [
                { tag: "home-360", width: 360, gutter: 54, rowHeight: 80 },
                { tag: "home-412", width: 412, gutter: 54, rowHeight: 80 },
                { tag: "world-360", width: 360, gutter: 14, rowHeight: 64 },
                { tag: "world-412", width: 412, gutter: 14, rowHeight: 64 }
            ]
        }
        function test_portraitSpines(data) {
            const phone = createTemporaryObject(portraitHost, host,
                { width: data.width, gutter: data.gutter, rowHeight: data.rowHeight })
            verify(phone)
            const shelf = phone.shelf
            const ledger = findChild(shelf, "universesLedger")
            const tabs = findChild(shelf, "homeUniversesTabs")
            const search = findChild(shelf, "universesSearchRow")
            tryCompare(ledger, "width", data.width - 2 * data.gutter - 32)
            ledger.forceLayout()
            const spines = ledger.children.filter(item => item.entry !== undefined)
            compare(spines.length, shelf.shown.length)
            verify(spines.length > 1)
            const ratios = spines.map(spine => spine.height / spine.width)
            const searchX = search.mapToItem(null, 0, 0).x
            const tabsX = tabs.mapToItem(null, 0, 0).x
            phone.narrowPortrait = true
            tryCompare(ledger, "width", phone.width)
            ledger.forceLayout()
            for (let i = 0; i < spines.length; ++i) {
                const spine = spines[i]
                compare(spine.mapToItem(null, 0, 0).x, 0)
                compare(spine.mapToItem(null, spine.width, 0).x, phone.width)
                fuzzyCompare(spine.height / spine.width, ratios[i], 0.0001)
                if (i > 0)
                    fuzzyCompare(spine.y - spines[i - 1].y - spines[i - 1].height, 24, 0.001)
            }
            compare(search.mapToItem(null, 0, 0).x, searchX)
            compare(tabs.mapToItem(null, 0, 0).x, tabsX)

            // A margin change must update the scene mapping even without a window resize.
            phone.gutter += 4
            tryVerify(() => spines[0].mapToItem(null, 0, 0).x === 0)

            // The extended edge is interactive and still passes the real spine to the opener.
            let opened = null
            shelf.universeRequested.connect((entry, origin, spine) => { opened = spine })
            mouseClick(phone.flick, 2, spines[0].mapToItem(phone.flick, 0, spines[0].height / 2).y)
            compare(opened, spines[0])

            ledger.forceActiveFocus()
            for (let i = 1; i < spines.length; ++i) keyClick(Qt.Key_Down)
            const last = spines[spines.length - 1]
            verify(last.keyboardSelected)
            verify(phone.flick.contentY > 0)
            fuzzyCompare(last.mapToItem(phone.flick, 0, last.height).y, phone.flick.height, 1)
            keyClick(Qt.Key_Return)
            compare(opened, last)
        }

        function test_portraitTabNamesAndSearchFitAt360() {
            const phone = createTemporaryObject(portraitHost, host, { width: 360, narrowPortrait: true })
            verify(phone)
            const shelf = phone.shelf
            const tabs = findChild(shelf, "homeUniversesTabs")
            const tray = findChild(tabs, "worldTabGlass")
            const pills = ["universes", "tributes"].map(key => findChild(tabs, "homeUniversesTab_" + key))
            for (const pill of pills) {
                verify(pill && !pill.iconsOnly)
                const label = findChild(pill, "navigationPillLabel")
                verify(label)
                tryVerify(() => label.visible && label.text === pill.label && !label.truncated
                    && label.width >= label.implicitWidth)
                verify(waitForPolish(label.parent.parent))
                const left = label.mapToItem(pill, 0, 0).x
                const right = pill.width - label.mapToItem(pill, label.width, 0).x
                verify(left >= 14 && right >= 14, `${pill.label}: left clearance ${left}, right clearance ${right}`)
                const icon = findChild(pill, "navigationPillIcon")
                verify(icon)
                compare(icon.width, 18)
                compare(left - icon.mapToItem(pill, icon.width, 0).x, 8)
                compare(label.font.pixelSize, 14)
                compare(pill.faceHeight, 44)
                compare(pill.faceRadius, 11)
                const hit = pill.children.find(child => child.accessibleName === pill.label)
                verify(hit && hit.height >= 44 && hit.width >= 44, `${pill.label}: touch target`)
            }
            compare(pills[0].width, pills[1].width)
            compare(tray.height, 44 + 2 * tabs.pillInset)
            fuzzyCompare(tray.mapToItem(null, tray.width / 2, 0).x, phone.width / 2, 0.5)

            // Even the outside end of a pill is tappable if the tray uses the gutter.
            const tributes = pills[1]
            const tap = tributes.mapToItem(phone.flick, tributes.width - 1, tributes.height / 2)
            touchEvent(phone.flick).press(0, phone.flick, tap.x, tap.y).commit()
            touchEvent(phone.flick).release(0, phone.flick, tap.x, tap.y).commit()
            compare(shelf.currentTab, "tributes")
            shelf.currentTab = "universes"

            const search = findChild(shelf, "universesSearch")
            const request = findChild(shelf, "requestUniverse")
            verify(search && request)
            compare(search.placeholderText, "Search universes")
            const metrics = createTemporaryObject(textMeasure, host, { font: search.font, text: search.placeholderText })
            tryVerify(() => search.width - search.leftPadding - search.rightPadding >= metrics.width)
            tryVerify(() => search.mapToItem(shelf, search.width, 0).x <= shelf.width + 0.5, 2000,
                `Search right edge ${search.mapToItem(shelf, search.width, 0).x}, shelf ${shelf.width}`)
            tryVerify(() => request.mapToItem(shelf, request.width, 0).x <= shelf.width + 0.5, 2000,
                `Request right edge ${request.mapToItem(shelf, request.width, 0).x}, shelf ${shelf.width}`)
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
