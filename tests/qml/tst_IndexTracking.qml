import QtQuick
import QtTest
import "../../qml" as Colosseum

Item {
    id: harness
    width: 1280
    height: 720
    Loader { id: worldLoader; anchors.fill: parent }
    Component {
        id: geometryFixture
        Item {
            width: 1000
            height: 900
            property alias page: scroller
            property alias rail: rail
            property alias ancestor: wrapper
            property alias lateRow: late
            property alias lastRow: last
            Flickable {
                id: scroller
                width: parent.width - 60
                height: parent.height
                contentHeight: 2100
                contentWidth: width
                boundsBehavior: Flickable.StopAtBounds
                Item { id: first; y: 100; width: 100; height: 160 }
                Item {
                    id: wrapper
                    y: 500
                    width: 100
                    height: 300
                    Item { id: second; width: 100; height: 100 }
                    Item { id: late; y: 140; width: 100; height: 0 }
                }
                Item { id: last; y: 2050; width: 100; height: 50 }
            }
            Colosseum.RowIndexSidebar {
                id: rail
                x: scroller.width
                pageFlick: scroller
                currentOffset: 14
                rows: [{key:"first", title:"First", target:first},
                       {key:"second", title:"Second", target:second},
                       {key:"late", title:"Late", target:late},
                       {key:"last", title:"Last", target:last}]
                onRowRequested: target => {
                    scroller.contentY = Math.max(0, Math.min(scroller.contentHeight - scroller.height,
                        target.mapToItem(scroller.contentItem, 0, 0).y - currentOffset))
                }
            }
        }
    }
  
    TestCase {
        id: tc
        name: "IndexTracking"
        when: windowShown

        function cases() {
            let result = []
            for (const world of ["Attack on Titan", "Dexter", "Lord of the Rings"])
                for (const size of [[1280,720], [1920,1080]])
                    result.push({tag: world + "-" + size.join("x"), world: world,
                                 w: size[0], h: size[1]})
            return result
        }

        function load(data, candidate) {
            worldLoader.source = ""
            harness.width = data.w
            harness.height = data.h
            const anime = data.world === "Attack on Titan"
            const prefix = anime ? "animeUniverse" : "wizarding"
            const file = anime ? "AnimeUniversePage" : "WizardingWorldPage"
            worldLoader.setSource("../../qml/" + file + ".qml",
                                  {universeName: data.world, reducedMotion: true})
            tryCompare(worldLoader, "status", Loader.Ready)
            const world = worldLoader.item
            const page = findChild(world, prefix + "Scroll")
            const rail = findChild(world, prefix + "IndexSidebar")
            verify(page !== null)
            verify(rail !== null)
            tryVerify(() => rail.visibleRows.length > 2)
            if (anime)
                tryVerify(() => rail.visibleRows.some(row => row.key === "shelf-guidebooks"))
            wait(100)
            return {world: world, page: page, rail: rail, prefix: prefix}
        }

        function oracle(page, rows, line) {
            let selected = 0
            for (let i = 0; i < rows.length; ++i)
                if (rows[i].target.mapToItem(page, 0, 0).y <= line + 0.001)
                    selected = i
            return selected
        }

        function sweep(data, candidate) {
            const env = load(data, candidate)
            const page = env.page
            const rail = env.rail
            const rows = rail.visibleRows
            const end = Math.max(0, page.contentHeight - page.height)
            const line = Math.max(rail.currentOffset, page.height / 3)
            let points = [0, end, Math.max(0, end - 2), Math.max(0, end - 40)]
            for (let y = 0; y < end; y += 120)
                points.push(y)
            page.contentY = 0
            for (const row of rows) {
                const top = row.target.mapToItem(page, 0, 0).y
                for (const delta of [-1, 1])
                    points.push(Math.max(0, Math.min(end, top - line + delta)))
                console.log("SECTION", data.tag, row.key, "top=" + top.toFixed(1),
                            "height=" + row.target.height.toFixed(1))
            }
            points = [...new Set(points)].sort((a,b) => a-b)
            let mismatch = 0
            for (const direction of [points, points.slice().reverse()]) {
                for (const y of direction) {
                    page.contentY = y
                    const atTop = oracle(page, rows, 0)
                    const expected = end > 0.5 && y >= end - 0.5 ? rows.length - 1
                                     : oracle(page, rows, line)
                    const actual = rail.currentIndex
                    console.log("TRACE", candidate ? "AFTER" : "BEFORE", data.tag,
                                "y=" + y.toFixed(1), "rail=" + rail.automationCurrentRow,
                                "top=" + rows[atTop].title, "reading=" + rows[expected].title)
                    if (actual !== expected)
                        ++mismatch
                    if (candidate)
                        compare(actual, expected, data.tag + " y=" + y)
                }
            }
            console.log("SUMMARY", data.tag, "samples=" + points.length*2, "mismatches=" + mismatch)
            if (candidate) {
                page.contentY = end
                compare(rail.currentIndex, rows.length - 1, "bottom")
                for (let i = 0; i < rows.length; ++i) {
                    const row = rows[i]
                    const action = findChild(rail, env.prefix + "IndexRow_" +
                                             String(row.key).replace(/[^A-Za-z0-9]/g, "_") + "Action")
                    verify(action !== null, row.key)
                    action.triggered()
                    tryCompare(rail, "currentIndex", i, 15000, "click " + row.key)
                    tryVerify(() => Math.abs(page.contentY - Math.max(0, Math.min(page.contentHeight - page.height,
                           row.target.mapToItem(page.contentItem, 0, 0).y - rail.currentOffset))) < 1, 15000, "park " + row.key)
                }
            }
            worldLoader.source = ""
        }

        function test_geometryAndShortRows() {
            const fixture = createTemporaryObject(geometryFixture, harness)
            verify(fixture !== null)
            const page = fixture.page
            const rail = fixture.rail
            compare(rail.visibleRows.length, 3)
            // Initial third-height line (300) is below the first, above the second.
            page.contentY = 100
            compare(rail.automationCurrentRow, "First")
            // Only the ancestor moves; target.y and contentHeight stay unchanged.
            fixture.ancestor.y = 350
            compare(page.contentY, 100)
            compare(rail.automationCurrentRow, "Second")
            fixture.ancestor.y = 500
            compare(rail.automationCurrentRow, "First")
            // Simulate an async row becoming available and leaving the fixed reading inset unchanged.
            fixture.lateRow.height = 100
            compare(rail.visibleRows.length, 4)
            compare(rail._readingInset, 300)
            page.contentY = 0
            const action = findChild(rail, "rowIndexRow_secondAction")
            verify(action !== null)
            // Repeater/Column delegates are positioned on the next polish pass.
            tryVerify(() => action.parent.y > 0 && action.width > 0 && action.height > 0)
            mouseClick(action, action.width / 2, action.height / 2)
            compare(page.contentY, 486)
            compare(rail.automationCurrentRow, "Second")
            page.contentY = 490
            compare(rail.automationCurrentRow, "Late")
            fixture.lateRow.height = 0
            compare(rail.visibleRows.length, 3)
            compare(rail.automationCurrentRow, "Second")
            page.contentY = 1198
            compare(rail.automationCurrentRow, "Second")
            page.contentY = 1200
            compare(rail.automationCurrentRow, "Last")
            // Last row can never reach viewport top or reading line.
            verify(fixture.lastRow.mapToItem(page, 0, 0).y > page.height / 3)
            // Content-height change at rest must remove the old bottom override.
            page.contentHeight = 2300
            compare(page.contentY, 1200)
            compare(rail.automationCurrentRow, "Second")
            page.contentY = 1400
            compare(rail.automationCurrentRow, "Last")
            console.log("GEOMETRY", "ancestor-only move, async height, short shelves and bottom reflow passed")
        }


        function test_tracking_data() { return cases() }
        function test_tracking(data) { sweep(data, true) }
    }
}
