import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: testCase
    name: "LibraryTabTouchTargets"
    when: windowShown

    Window {
        id: testWindow
        property bool androidHost: true
        property bool narrowPortrait: androidHost && width < 600 && height > width
        width: 360; height: 800; visible: true
        Flickable {
            id: pageFlick
            width: parent.width; height: parent.height
            contentWidth: width; clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
        }
    }
    Component { id: biblioComponent; App.BiblioLibraryPage { active: false } }
    Component { id: tankobanComponent; App.TankobanLibraryTab { active: false } }

    property var page: null
    property var pendingTouch: null

    function init() { failOnWarning(/Binding loop|TypeError|ReferenceError/) }
    function cleanup() {
        if (pendingTouch) {
            pendingTouch.release(0, testWindow.contentItem, -50, -50).commit()
            pendingTouch = null
        }
        if (page) page.destroy()
        page = null
        pageFlick.cancelFlick()
        pageFlick.contentY = 0
    }

    function createPage(world, width, height, android, flow) {
        testWindow.androidHost = android
        testWindow.width = width
        testWindow.height = height
        pageFlick.visible = !!flow
        const component = world === "biblio" ? biblioComponent : tankobanComponent
        page = component.createObject(flow ? pageFlick.contentItem : testWindow.contentItem,
                                      { width: width, height: height, pageFlick: flow ? pageFlick : null })
        verify(page !== null)
        if (flow) {
            const created = page
            page.height = Qt.binding(function() { return created.flowHeight })
            pageFlick.contentHeight = Qt.binding(function() { return created.flowHeight })
        }
        waitForRendering(testWindow.contentItem)
        wait(50)
        return page
    }

    function walk(item, visit) {
        visit(item)
        for (var i = 0; i < item.children.length; ++i)
            walk(item.children[i], visit)
    }
    function textIn(item) {
        var found = null
        walk(item, function(child) {
            if (!found && typeof child.text === "string" && child.text.length > 0) found = child
        })
        return found
    }
    // Every visible pointer target: the pills' mouse areas plus the search field.
    function targets(root) {
        var result = []
        walk(root, function(item) {
            if (!item.visible) return
            const search = item.placeholderText !== undefined && item.background !== undefined
            const area = item.containsPress !== undefined && item.pressAndHoldInterval !== undefined
            if (!search && !area) return
            const label = search ? "search" : textIn(item.parent)
            if (!label) return
            const at = item.mapToItem(page, 0, 0)
            result.push({ item: item, name: search ? "search" : label.text, search: search,
                          x: at.x, y: at.y, width: item.width, height: item.height })
        })
        return result
    }
    function target(name) {
        const match = targets(page).filter(function(t) { return t.name === name })
        compare(match.length, 1, name)
        return match[0]
    }
    function drawnPill(name) {
        var found = null
        walk(page, function(item) { if (!found && item.text === name) found = item.parent })
        verify(found !== null, name)
        return found
    }
    function wallTop(world) {
        const wall = findChild(page, world === "biblio" ? "biblioLibraryGrid" : "tankobanLibraryWall")
        return wall.mapToItem(page, 0, 0).y
    }
    function overlaps(a, b) {
        return a.x < b.x + b.width - 0.01 && b.x < a.x + a.width - 0.01
            && a.y < b.y + b.height - 0.01 && b.y < a.y + a.height - 0.01
    }
    function count(world) { return world === "biblio" ? 8 : 7 }

    function phoneCases() {
        var result = []
        for (const world of ["biblio", "tankoban"])
            for (const size of [[320, 700], [360, 800], [412, 915], [915, 412]])
                result.push({ tag: world + "-" + size[0], world: world, width: size[0], height: size[1] })
        return result
    }

    function verifyTargets(world, width, context) {
        const all = targets(page)
        compare(all.length, count(world), context)
        const top = wallTop(world)
        for (var i = 0; i < all.length; ++i) {
            const a = all[i]
            verify(a.width >= 44 && a.height >= 44, context + a.name + " is " + a.width + "x" + a.height)
            verify(a.x >= -0.01 && a.x + a.width <= width + 0.01,
                   context + a.name + " spans " + a.x + ".." + (a.x + a.width))
            verify(a.y + a.height <= top + 0.01, context + a.name + " covers the wall")
            for (var j = i + 1; j < all.length; ++j)
                verify(!overlaps(a, all[j]), context + a.name + " overlaps " + all[j].name)
        }
        return all
    }

    // One live page resized through every width, so each point where a row starts to wrap is crossed.
    function test_every_width_data() {
        return [
            { tag: "biblio-tall", world: "biblio", height: 1100 },
            { tag: "biblio-short", world: "biblio", height: 300 },
            { tag: "tankoban-tall", world: "tankoban", height: 1100 },
            { tag: "tankoban-short", world: "tankoban", height: 300 }
        ]
    }
    function test_every_width(data) {
        createPage(data.world, 1000, data.height, true)
        var rowCounts = []
        for (var width = 1000; width >= 320; width -= 4) {
            testWindow.width = width
            page.width = width
            wait(5)
            var ys = []
            for (const t of verifyTargets(data.world, width, "at " + width + ": "))
                if (ys.indexOf(t.y) < 0) ys.push(t.y)
            if (rowCounts.indexOf(ys.length) < 0) rowCounts.push(ys.length)
        }
        verify(rowCounts.length > 1, "the sweep crossed a wrap point")
    }

    function test_phone_targets_data() { return phoneCases() }
    function test_phone_targets(data) {
        createPage(data.world, data.width, data.height, true)
        const all = verifyTargets(data.world, data.width, "")
        // Only the input grows.
        compare(all.filter(function(t) { return t.search })[0].item.background.height, 38)
        compare(drawnPill(data.world === "biblio" ? "A–Z" : "A-Z").height, 34)
    }

    function test_narrow_rows_wrap_data() {
        return phoneCases().filter(function(row) { return row.width < 400 })
    }
    function test_narrow_rows_wrap(data) {
        createPage(data.world, data.width, data.height, true)
        const first = target(data.world === "biblio" ? "Recently added" : "All")
        const last = target(data.world === "biblio" ? "Audiobooks" : "A-Z")
        verify(last.y >= first.y + first.height, "later filters move to their own row")
        verify(wallTop(data.world) >= last.y + last.height)
    }

    function test_desktop_unchanged_data() {
        return [
            { tag: "biblio-1280", world: "biblio", width: 1280, wall: 152, rows: 1 },
            { tag: "biblio-360", world: "biblio", width: 360, wall: 236, rows: 3 },
            { tag: "tankoban-1280", world: "tankoban", width: 1280, wall: 66, rows: 1 }
        ]
    }
    function test_desktop_unchanged(data) {
        createPage(data.world, data.width, 760, false)
        const all = targets(page)
        compare(all.length, count(data.world))
        var ys = []
        for (const t of all) {
            compare(t.height, t.search ? 38 : 34, t.name)
            if (t.search) {
                compare(t.item.background.height, 38)
                compare(t.width, data.world === "biblio" ? 250 : 220)
                continue
            }
            compare(t.width, textIn(t.item.parent).implicitWidth + 30, t.name)
            if (ys.indexOf(t.y) < 0) ys.push(t.y)
        }
        compare(ys.length, data.rows)
        compare(wallTop(data.world), data.wall)
    }

    function touch(x, y) {
        pendingTouch = touchEvent(testWindow.contentItem)
        pendingTouch.press(0, testWindow.contentItem, x, y).commit()
        return pendingTouch
    }
    function release(x, y) {
        pendingTouch.release(0, testWindow.contentItem, x, y).commit()
        pendingTouch = null
    }
    function edgePoint(name) {
        const item = target(name).item
        return item.mapToItem(testWindow.contentItem, item.width / 2, 2)
    }

    function pillCases() {
        return [
            { tag: "biblio", world: "biblio", name: "A–Z", property: "sortMode", before: "added", after: "az" },
            { tag: "tankoban", world: "tankoban", name: "A-Z", property: "sortMode", before: "lastRead", after: "az" }
        ]
    }
    function test_touch_at_pill_edge_selects_data() { return pillCases() }
    function test_touch_at_pill_edge_selects(data) {
        createPage(data.world, 360, 800, true, true)
        const point = edgePoint(data.name)
        touch(point.x, point.y)
        wait(25)
        release(point.x, point.y)
        tryCompare(page, data.property, data.after)
    }

    function test_drag_from_pill_scrolls_without_selecting_data() { return pillCases() }
    function test_drag_from_pill_scrolls_without_selecting(data) {
        createPage(data.world, 360, 420, true, true)
        verify(pageFlick.contentHeight > pageFlick.height + 40)
        const point = edgePoint(data.name)
        const sequence = touch(point.x, point.y + 20)
        wait(20)
        for (var step = 1; step <= 5; ++step) {
            sequence.move(0, testWindow.contentItem, point.x, point.y + 20 - step * 30).commit()
            wait(20)
        }
        release(point.x, point.y - 130)
        tryVerify(function() { return pageFlick.contentY > 30 })
        compare(page[data.property], data.before)
    }

    function test_menu_rows_data() {
        return [
            { tag: "biblio-phone", world: "biblio", android: true, height: 44 },
            { tag: "biblio-desktop", world: "biblio", android: false, height: 38 },
            { tag: "tankoban-phone", world: "tankoban", android: true, height: 44 },
            { tag: "tankoban-desktop", world: "tankoban", android: false, height: 38 }
        ]
    }
    function test_menu_rows(data) {
        createPage(data.world, 360, 800, data.android)
        page.openMenu({ entry: { id: "one" }, canResume: true, canRemove: true }, 200, 200, null)
        wait(50)
        const panel = findChild(page, data.world + "LibraryMenuPanel")
        // The panel's own click swallower is not a row.
        const rows = targets(panel).filter(function(t) { return t.height < panel.height })
        compare(rows.length, data.world === "biblio" ? 3 : 1)
        for (var i = 0; i < rows.length; ++i) {
            compare(rows[i].height, data.height, rows[i].name)
            for (var j = i + 1; j < rows.length; ++j)
                verify(!overlaps(rows[i], rows[j]))
        }
        page.closeMenu(false)
    }
}
