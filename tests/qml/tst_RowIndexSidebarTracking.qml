import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as C

TestCase {
    id: tc
    name: "RowIndexSidebarTracking"
    when: windowShown

    Window {
        id: win
        width: 1050
        height: 600
        visible: true
        Item {
            id: root
            anchors.fill: parent
            property bool tallTab: false
            property bool smoothPark: true
            property bool retainRequestedRow: false
            property bool shortFinalSection: false
            property int lateFooterGrowth: 0
            property int dragStarts: 0
            property int flickStarts: 0
            property real releaseY: 0
            function park(target) {
                page.cancelFlick()
                nav.stop()
                glide.cancelGlide("index")
                const y = Math.max(0, Math.min(page.contentHeight - page.height,
                    target.mapToItem(page.contentItem, 0, 0).y - rail.currentOffset))
                if (smoothPark) {
                    nav.to = y
                    nav.start()
                } else {
                    page.contentY = y
                }
            }
            function releaseIndexSelection() {
                if (rail.retainRequestedRow && rail.clearRequestedRow())
                    nav.stop()
            }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)
                    root.releaseIndexSelection()
                pageKeys.handle(event)
            }
            Keys.onReleased: event => pageKeys.handleRelease(event)
            Flickable {
                id: page
                x: 80
                width: root.width - x
                height: root.height
                clip: true
                contentWidth: width
                contentHeight: sections.height
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                acceptedButtons: Qt.LeftButton
                onMovementStarted: {
                    root.releaseIndexSelection()
                    nav.stop()
                }
                onDragStarted: root.dragStarts++
                onFlickStarted: root.flickStarts++
                onDragEnded: root.releaseY = contentY
                Column {
                    id: sections
                    width: page.width
                    spacing: 20
                    Item { id: books; width: parent.width; height: 800 }
                    Item { id: shortRow; width: parent.width; height: root.tallTab ? 320 : 40 }
                    Item { id: films; width: parent.width; height: width < 800 ? 980 : 800 }
                    Item { id: previous; width: parent.width; height: 700 }
                    Item { id: folio; width: parent.width; height: root.shortFinalSection ? 140 : 440 }
                    Item { width: parent.width; height: root.shortFinalSection ? root.lateFooterGrowth : 260 }
                }
                NumberAnimation {
                    id: nav
                    target: page
                    property: "contentY"
                    duration: 260
                    easing.type: Easing.InOutCubic
                }
            }
            C.ScrollGlide {
                id: glide
                flick: page
                onWheelInput: root.releaseIndexSelection()
            }
            C.KeyboardScrollController { id: pageKeys; flick: page; glide: glide }
            C.RowIndexSidebar {
                id: rail
                pageFlick: page
                currentOffset: 96
                retainRequestedRow: root.retainRequestedRow
                rows: [{key:"books", title:"Books", target:books},
                       {key:"short", title:"Short", target:shortRow},
                       {key:"films", title:"Films", target:films},
                       {key:"previous", title:"Featured", target:previous},
                       {key:"folio", title:"The Final Deduction", target:folio}]
                onRowRequested: target => root.park(target)
            }
            C.KeyboardAction {
                id: tab
                x: root.width - 40
                width: 40
                height: 40
                accessibleName: "Change section tab"
                onTriggered: root.tallTab = !root.tallTab
            }
        }
    }

    function rowTop(item) { return item.mapToItem(page.contentItem, 0, 0).y }
    function pageEnd() { return page.contentHeight - page.height }
    function settle(y) {
        tryVerify(() => Math.abs(page.contentY - y) < 0.5 && !nav.running &&
                         !page.moving && glide._pendingPx === 0, 5000, "settle at " + y)
    }
    function expected() {
        if (page.contentY <= page.originY + 0.5) return 0
        if (page.contentY >= pageEnd() - 0.5) return rail.visibleRows.length - 1
        let i = 0
        for (let j = 0; j < rail.visibleRows.length; j++)
            if (rowTop(rail.visibleRows[j].target) <= page.contentY + page.height / 3 + 0.001)
                i = j
        return i
    }
    function checkCurrent() {
        tryCompare(rail, "currentIndex", expected())
        const descriptor = rail.visibleRows[expected()]
        verify(findChild(rail, "rowIndexRow_" + descriptor.key).current)
    }
    function wheel(delta) {
        mouseWheel(page, page.width / 2, page.height / 2, 0, delta)
    }
    function clickRow(key) {
        const action = findChild(rail, "rowIndexRow_" + key + "Action")
        verify(action !== null)
        tryVerify(() => action.width > 0 && action.height > 0)
        mouseClick(action, action.width / 2, action.height / 2)
    }
    function init() {
        win.width = 1050
        root.tallTab = false
        root.smoothPark = true
        root.releaseIndexSelection()
        root.retainRequestedRow = false
        root.shortFinalSection = false
        root.lateFooterGrowth = 0
        nav.stop()
        page.cancelFlick()
        glide.cancelGlide("test")
        page.contentY = 0
        win.requestActivate()
        page.forceActiveFocus()
        tryCompare(page, "width", 970)
        tryCompare(folio, "y", 2420)
        settle(0)
    }
    function test_finalDeductionWheel() {
        page.contentY = rowTop(folio) - 348
        wheel(-120)
        settle(rowTop(folio) - 180)
        const visible = Math.min(rowTop(folio) + folio.height, page.contentY + page.height)
                        - Math.max(rowTop(folio), page.contentY)
        verify(visible > page.height / 2)
        console.log("REPRO y=" + page.contentY + " folioTop=" + rowTop(folio)
                    + " visible=" + visible + "/" + page.height
                    + " readingInset=" + rail._readingInset
                    + " actual=" + rail.automationCurrentRow)
        compare(rail.automationCurrentRow, "The Final Deduction")
        wheel(120)
        settle(rowTop(folio) - 348)
        checkCurrent()
    }
    function test_clickShortRowThenScroll() {
        clickRow("short")
        settle(rowTop(shortRow) - rail.currentOffset)
        compare(rail.automationCurrentRow, "Short")
        wheel(-120)
        settle(rowTop(shortRow) - rail.currentOffset + 168)
        compare(rail.automationCurrentRow, "Films")
        // Returning to the old parking coordinate by scrolling must not resurrect the override.
        wheel(120)
        settle(rowTop(shortRow) - rail.currentOffset)
        compare(rail.automationCurrentRow, "Films")
        root.smoothPark = false
        clickRow("short")
        settle(rowTop(shortRow) - rail.currentOffset)
        compare(rail.automationCurrentRow, "Short")
    }
    function test_requestedRowSurvivesBottomReflow() {
        root.retainRequestedRow = true
        root.shortFinalSection = true
        tryVerify(() => pageEnd() < rowTop(folio) - rail.currentOffset)
        page.contentY = rowTop(previous) - rail.currentOffset
        clickRow("folio")
        compare(rail.automationCurrentRow, "The Final Deduction")
        settle(pageEnd())
        compare(rail.automationCurrentRow, "The Final Deduction")

        // Lazy content grows below the landed section after its jump was clamped.
        root.lateFooterGrowth = 5
        tryCompare(page, "contentHeight", rowTop(folio) + folio.height + 25)
        compare(rail.automationCurrentRow, "The Final Deduction")

        const beforeWheel = page.contentY
        wheel(120)
        settle(beforeWheel - 168)
        compare(rail.automationCurrentRow, "Featured")

        const action = findChild(rail, "rowIndexRow_folioAction")
        action.forceActiveFocus()
        keyClick(Qt.Key_Return)
        compare(rail.automationCurrentRow, "The Final Deduction")

        verify(nav.running)
        // A new click supersedes a keyboard-initiated jump that has yet to land.
        clickRow("short")
        settle(rowTop(shortRow) - rail.currentOffset)
        compare(rail.automationCurrentRow, "Short")

        keyClick(Qt.Key_PageDown)
        settle(rowTop(shortRow) - rail.currentOffset + page.height * 0.85)
        compare(rail.automationCurrentRow, "Films")

        clickRow("short")
        settle(rowTop(shortRow) - rail.currentOffset)
        const dragCount = root.dragStarts
        mousePress(page, 300, 480)
        mouseMove(page, 300, 440, 10, Qt.LeftButton)
        mouseMove(page, 300, 320, 10, Qt.LeftButton)
        mouseMove(page, 300, 200, 10, Qt.LeftButton)
        mouseRelease(page, 300, 200)
        tryVerify(() => root.dragStarts > dragCount)
        tryCompare(page, "moving", false)
        checkCurrent()
        verify(rail.automationCurrentRow !== "Short")
    }

    function test_keyboardAndEndpoints() {
        compare(rail.automationCurrentRow, "Books")
        keyClick(Qt.Key_PageDown)
        settle(page.height * 0.85)
        checkCurrent()
        keyClick(Qt.Key_PageDown)
        settle(page.height * 1.7)
        checkCurrent()
        keyClick(Qt.Key_PageUp)
        settle(page.height * 0.85)
        checkCurrent()
        keyClick(Qt.Key_End)
        settle(pageEnd())
        compare(rail.automationCurrentRow, "The Final Deduction")
        keyClick(Qt.Key_Home)
        settle(0)
        compare(rail.automationCurrentRow, "Books")
    }
    function test_dragAndInertia() {
        page.contentY = rowTop(films) - 350
        const before = page.contentY
        const dragCount = root.dragStarts
        const flickCount = root.flickStarts
        mousePress(page, 300, 480)
        mouseMove(page, 300, 440, 10, Qt.LeftButton)
        mouseMove(page, 300, 350, 10, Qt.LeftButton)
        mouseMove(page, 300, 220, 10, Qt.LeftButton)
        mouseMove(page, 300, 120, 10, Qt.LeftButton)
        mouseRelease(page, 300, 120)
        tryVerify(() => root.dragStarts > dragCount)
        tryVerify(() => root.flickStarts > flickCount)
        tryCompare(page, "moving", false)
        verify(page.contentY > before)
        verify(page.contentY > root.releaseY + 1, "inertia moved after release")
        checkCurrent()
    }
    function test_widthAndTabReflow() {
        page.contentY = rowTop(previous) - 180
        checkCurrent()
        compare(rail.automationCurrentRow, "Featured")
        win.width = 800
        tryCompare(page, "width", 720)
        tryCompare(films, "height", 980)
        tryCompare(previous, "y", 1880)
        compare(rail.automationCurrentRow, "Films")
        wheel(-120)
        settle(rowTop(previous) - 192)
        compare(rail.automationCurrentRow, "Featured")
        mouseClick(tab, 20, 20)
        tryCompare(shortRow, "height", 320)
        tryCompare(previous, "y", 2160)
        compare(rail.automationCurrentRow, "Films")
        clickRow("previous")
        settle(rowTop(previous) - rail.currentOffset)
        compare(rail.automationCurrentRow, "Featured")
    }
}
