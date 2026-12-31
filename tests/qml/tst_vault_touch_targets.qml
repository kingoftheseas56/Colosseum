// Phone touch targets (44 units) in the Vault sidebar, shelf, header bar and Sources sheet.
// Desktop sizes are pinned beside them so the phone growth cannot leak.
import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: suite
    name: "VaultTouchTargets"
    when: windowShown

    Window {
        id: host
        property bool androidHost: true
        property bool televisionMode: false
        width: 1000; height: 900; visible: true
        Item { id: wallpaper; anchors.fill: parent }
    }

    Component { id: sidebarComponent; App.VaultLibrarySidebar { backdrop: wallpaper } }
    Component { id: barComponent; App.VaultLibraryBar {} }
    Component {
        id: shelfComponent
        Flickable {
            width: 390; height: 300; contentWidth: width; contentHeight: 900; clip: true
            property alias shelf: inner
            App.VaultLibraryShelf { id: inner; y: 120; width: parent.width; title: "Movies"; kind: "movie"
                rows: [{id: "a", title: "A", kind: "movie", items: [], copies: []}] }
        }
    }
    Component {
        id: adapterComponent
        QtObject {
            property var roots: []
            property bool busy: false
            property var library: QtObject { function folderImportTitles() { return [] } }
            function scanIgnore() { return [] }
            function setScanIgnore(next) {}
            function rescan(path) {}
            function forgetRoot(path) {}
        }
    }
    Component { id: sheetComponent; App.VaultStorageSheet {} }
    SignalSpy { id: selectedSpy; signalName: "selected" }
    SignalSpy { id: addSpy; signalName: "addFolderRequested" }
    SignalSpy { id: kindSpy; signalName: "showKind" }
    SignalSpy { id: viewSpy; signalName: "viewFolderRequested" }

    function init() {
        host.androidHost = true
        host.televisionMode = false
        host.requestActivate()
    }
    function cleanup() {
        for (const spy of [selectedSpy, addSpy, kindSpy, viewSpy]) { spy.target = null; spy.clear() }
    }

    function make(component, properties) {
        const item = createTemporaryObject(component, host.contentItem, properties)
        verify(item !== null)
        return item
    }
    function find(item, predicate) {
        if (predicate(item)) return item
        for (const child of item.children) {
            const hit = find(child, predicate)
            if (hit) return hit
        }
        return null
    }
    function named(root, name) {
        const item = find(root, candidate => candidate.objectName === name)
        verify(item !== null, name + " is present")
        return item
    }
    function box(item, root) {
        const p = item.mapToItem(root, 0, 0)
        return {name: item.objectName || String(item), x: p.x, y: p.y, w: item.width, h: item.height}
    }
    function verifyTarget(item) {
        verify(item.width >= 44 && item.height >= 44,
               (item.objectName || item) + " is " + item.width + "x" + item.height + ", needs 44x44")
    }
    function verifyApart(a, b) {
        verify(a.x + a.w <= b.x + 0.1 || b.x + b.w <= a.x + 0.1 || a.y + a.h <= b.y + 0.1 || b.y + b.h <= a.y + 0.1,
               a.name + " overlaps " + b.name)
    }
    function verifyAllApart(boxes) {
        for (let i = 0; i < boxes.length; ++i)
            for (let j = i + 1; j < boxes.length; ++j) verifyApart(boxes[i], boxes[j])
    }
    function drag(item, dx, dy) {
        const x = item.width / 2, y = item.height / 2
        const origin = item.mapToItem(host.contentItem, x, y)
        const touch = touchEvent(item)
        touch.press(0, host.contentItem, origin.x, origin.y).commit()
        for (let step = 1; step <= 8; ++step) {
            wait(16)
            touch.move(0, host.contentItem, origin.x + dx * step / 8, origin.y + dy * step / 8).commit()
        }
        wait(16)
        touch.release(0, host.contentItem, origin.x + dx, origin.y + dy).commit()
        wait(30)
    }
    function tap(item) {
        const touch = touchEvent(item)
        touch.press(0, item, item.width / 2, item.height / 2).commit()
        touch.release(0, item, item.width / 2, item.height / 2).commit()
    }

    readonly property var navNames: ["vaultNav_home", "vaultNav_movies", "vaultNav_shows", "vaultNav_books",
        "vaultNav_manga", "vaultNav_audiobooks", "vaultNav_match", "vaultNav_provider_jellyfin",
        "vaultNav_provider_emby", "vaultNav_provider_plex"]
    readonly property var footerNames: ["vaultSidebarAddFolder", "vaultsourcesTile", "vaulthiddenTile", "vaultrescanTile"]

    function test_sidebar_phone_data() {
        const rows = []
        for (const height of [820, 600, 360, 250, 220])
            for (const expanded of [true, false])
                rows.push({tag: height + (expanded ? "-expanded" : "-collapsed"), height: height, expanded: expanded})
        return rows
    }
    function test_sidebar_phone(data) {
        const sidebar = make(sidebarComponent, {height: data.height, expanded: data.expanded})
        tryCompare(sidebar, "width", data.expanded ? 248 : 62)
        wait(30)
        const area = named(sidebar, "vaultSidebarNavigation")
        const toggle = named(sidebar, "vaultSidebarToggle")
        verifyTarget(toggle)
        const names = navNames.concat(footerNames)
        for (const name of names) verifyTarget(named(sidebar, name))
        for (const name of names.concat(["vaultSidebarToggle"])) {
            const item = named(sidebar, name)
            item.forceActiveFocus(Qt.TabFocusReason)
            wait(0)
            const b = box(item, sidebar)
            verify(b.x >= -0.1 && b.y >= -0.1 && b.x + b.w <= sidebar.width + 0.1 && b.y + b.h <= sidebar.height + 0.1,
                   name + " can be brought on screen: " + b.y + "+" + b.h + " in " + sidebar.height)
        }
        // Rows inside the scroller never overlap one another; what is pinned outside it stays clear of it.
        verifyAllApart(names.map(name => box(named(sidebar, name), sidebar)))
        const view = box(area, sidebar)
        verifyApart(box(toggle, sidebar), view)
        const footer = named(sidebar, "vaultSidebarFooter")
        if (footer.parent === sidebar) {
            verifyApart(box(footer, sidebar), view)
            verify(area.height >= 2 * 44, "a pinned footer leaves the middle usable: " + area.height)
        } else {
            verify(data.height < 600, "the footer stays pinned when there is room")
        }
    }

    function test_sidebar_desktop_data() {
        return [{tag: "tall-expanded", height: 900, expanded: true, toggle: 38, nav: 38, provider: 38, add: 38, tile: 58},
                {tag: "tall-collapsed", height: 900, expanded: false, toggle: 44, nav: 38, provider: 38, add: 38, tile: 28},
                {tag: "short-expanded", height: 420, expanded: true, toggle: 38, nav: 32, provider: 30, add: 30, tile: 28},
                {tag: "short-collapsed", height: 420, expanded: false, toggle: 58, nav: 28, provider: 30, add: 30, tile: 28}]
    }
    function test_sidebar_desktop(data) {
        for (const tv of [false, true]) {
            host.androidHost = tv
            host.televisionMode = tv
            const sidebar = make(sidebarComponent, {height: data.height, expanded: data.expanded})
            tryCompare(sidebar, "width", data.expanded ? 248 : 62)
            wait(30)
            const toggle = named(sidebar, "vaultSidebarToggle")
            compare(toggle.width, data.toggle); compare(toggle.height, 38)
            compare(named(sidebar, "vaultSidebarHeader").height, 38)
            compare(named(sidebar, "vaultNav_home").height, data.nav)
            compare(named(sidebar, "vaultNav_provider_plex").height, data.provider)
            compare(named(sidebar, "vaultSidebarAddFolder").height, data.add)
            compare(named(sidebar, "vaultsourcesTile").height, data.tile)
            compare(named(sidebar, "vaultSidebarFooter").parent, sidebar)
            sidebar.destroy()
        }
    }

    function test_sidebar_drag_scrolls_without_selecting_data() {
        return [{tag: "expanded", expanded: true}, {tag: "collapsed", expanded: false}]
    }
    function test_sidebar_drag_scrolls_without_selecting(data) {
        const sidebar = make(sidebarComponent, {height: 220, expanded: data.expanded})
        tryCompare(sidebar, "width", data.expanded ? 248 : 62)
        wait(30)
        selectedSpy.target = sidebar
        addSpy.target = sidebar
        const area = named(sidebar, "vaultSidebarNavigation")
        drag(named(sidebar, "vaultNav_movies"), 0, -60)
        tryCompare(area, "moving", false)
        verify(area.contentY > 0, "a drag from a row scrolls the rail")
        compare(selectedSpy.count, 0)
        const add = named(sidebar, "vaultSidebarAddFolder")
        add.forceActiveFocus(Qt.TabFocusReason)
        wait(0)
        wait(120)
        const before = area.contentY
        drag(add, 0, 60)
        tryVerify(() => area.contentY < before, 2000, "a drag from a footer row scrolls back")
        tryCompare(area, "moving", false)
        compare(addSpy.count, 0)
        named(sidebar, "vaultSidebarToggle").forceActiveFocus(Qt.TabFocusReason)
        add.forceActiveFocus(Qt.TabFocusReason)
        wait(0)
        tap(add)
        tryCompare(addSpy, "count", 1)
    }

    function seeAll(shelf) {
        const action = find(shelf, item => item.accessibleName === "See all Movies")
        verify(action !== null)
        return action
    }
    function test_shelf_see_all() {
        const view = make(shelfComponent, {})
        const shelf = view.shelf
        const rail = named(shelf, "vaultShelfRail_movie")
        const action = seeAll(shelf)
        compare(action.width, 88)
        verifyTarget(action)
        verifyApart(box(action, shelf), box(rail, shelf))
        const phoneRail = rail.height
        host.androidHost = false
        compare(action.width, 88); compare(action.height, 30)
        compare(rail.y, 40)
        compare(rail.height, phoneRail, "the poster rail keeps its own space")
    }
    function test_shelf_header_fits_beside_see_all_data() {
        // 282 is what a 390 wide portrait phone leaves beside the collapsed rail.
        return ["Movies", "Shows", "Books", "Manga", "Audiobooks", "Audio"].map(title => ({tag: title, title: title}))
    }
    function test_shelf_header_fits_beside_see_all(data) {
        const view = make(shelfComponent, {width: 282})
        const shelf = view.shelf
        shelf.title = data.title
        shelf.rows = Array.from({length: 1888}, (unused, i) => ({id: String(i), title: "A", kind: "movie", items: [], copies: []}))
        const face = box(find(shelf, item => item.accessibleName === "See all " + data.title), shelf)
        let texts = 0
        for (const child of shelf.children) {
            if (child.text === undefined || !child.visible) continue
            ++texts
            verifyApart(box(child, shelf), face)
            verify(child.y >= 0 && child.y + child.height <= named(shelf, "vaultShelfRail_movie").y, child.text)
        }
        compare(texts, 2)
    }
    function test_shelf_long_title_stops_before_see_all() {
        const view = make(shelfComponent, {width: 282})
        view.shelf.title = "Family holiday recordings and home videos"
        const face = box(find(view.shelf, item => String(item.accessibleName).startsWith("See all ")), view.shelf)
        for (const child of view.shelf.children)
            if (child.text !== undefined && child.visible) verifyApart(box(child, view.shelf), face)
    }
    function test_shelf_see_all_drag_scrolls() {
        const view = make(shelfComponent, {})
        kindSpy.target = view.shelf
        drag(seeAll(view.shelf), 0, -80)
        tryCompare(view, "moving", false)
        verify(view.contentY > 0, "a drag from See all scrolls the page")
        compare(kindSpy.count, 0)
        view.contentY = 0
        tap(seeAll(view.shelf))
        tryCompare(kindSpy, "count", 1)
    }

    function test_bar_phone_data() {
        return [{tag: "portrait", width: 380}, {tag: "landscape", width: 880}]
    }
    function test_bar_phone(data) {
        const bar = make(barComponent, {width: data.width})
        const field = named(bar, "vaultBrowseSearchField")
        const input = named(bar, "vaultBrowseSearchInput")
        input.text = "One Piece"
        const clear = named(bar, "vaultHeaderClearSearch")
        verifyTarget(field); verifyTarget(input); verifyTarget(clear)
        verifyApart(box(input, bar), box(clear, bar))
        verifyApart(box(field, bar), box(named(bar, "vaultHeaderBack"), bar))
        verifyApart(box(field, bar), box(named(bar, "vaultHeaderTitle"), bar))
        const b = box(field, bar)
        verify(b.y >= 0 && b.y + b.h <= bar.height, "the header holds the field")
        verify(input.width >= data.width / 3, "the text keeps its space")
    }
    function test_bar_desktop_data() {
        return [{tag: "stacked", width: 480, height: 104, y: 56}, {tag: "wide", width: 960, height: 56, y: 10}]
    }
    function test_bar_desktop(data) {
        host.androidHost = false
        const bar = make(barComponent, {width: data.width})
        const field = named(bar, "vaultBrowseSearchField")
        const input = named(bar, "vaultBrowseSearchInput")
        input.text = "One Piece"
        const clear = named(bar, "vaultHeaderClearSearch")
        compare(bar.height, data.height)
        compare(field.y, data.y); compare(field.height, 36)
        compare(clear.width, 34); compare(clear.height, 36)
        compare(input.width, field.width - 38 - 36)
    }

    function settle(item) {
        const panel = named(item, "vaultSourcesPanel")
        tryVerify(() => Math.abs(panel.x - (item.width - panel.width - 24)) < 0.5)
        wait(30)
    }
    function sheet() {
        const adapter = make(adapterComponent, {})
        adapter.roots = [{path: "/films", name: "Films", accessOff: true, subtitle: "3 files", state: "Access off"},
                         {path: "/books", name: "Books", accessOff: true, subtitle: "4 files", state: "Access off"}]
        const item = make(sheetComponent, {adapter: adapter, width: 390, height: 760})
        item.show(null)
        settle(item)
        return item
    }
    readonly property var sheetNames: ["vaultSourcesClose", "vaultSourcesAddFolder", "vaultSourcesConnectServer",
        "vaultSourcesFolderActions", "vaultSourcesViewFolder", "vaultSourcesAllowAccess", "vaultEditIgnorePatterns"]
    function test_sheet_phone_data() {
        return [{tag: "390", width: 390}, {tag: "360", width: 360}, {tag: "320", width: 320}]
    }
    function test_sheet_phone(data) {
        const item = sheet()
        item.width = data.width
        settle(item)
        const boxes = []
        for (const name of sheetNames) {
            const target = named(item, name)
            verifyTarget(target)
            boxes.push(box(target, item))
            const inPanel = box(target, named(item, "vaultSourcesPanel"))
            verify(inPanel.x >= 0 && inPanel.x + inPanel.w <= named(item, "vaultSourcesPanel").width + 0.1,
                   name + " stays inside the panel: " + inPanel.x + "+" + inPanel.w)
        }
        verifyAllApart(boxes)
        const actions = named(item, "vaultSourcesFolderActions")
        actions.clicked()
        tryCompare(actions.actionMenu, "opened", true)
        for (let i = 0; i < actions.actionMenu.count; ++i) {
            const entry = actions.actionMenu.itemAt(i)
            if (entry.visible) verifyTarget(entry)
        }
        actions.actionMenu.close()
    }
    function test_sheet_desktop() {
        host.androidHost = false
        const item = sheet()
        compare(named(item, "vaultSourcesClose").width, 32)
        compare(named(item, "vaultSourcesClose").height, 32)
        compare(named(item, "vaultSourcesViewFolder").height, 34)
        compare(named(item, "vaultSourcesAllowAccess").height, 34)
        compare(named(item, "vaultSourcesAddFolder").height, 38)
        compare(named(item, "vaultSourcesFolderActions").height, 38)
    }
    function test_sheet_drag_scrolls_without_activating() {
        const item = sheet()
        item.height = 520
        settle(item)
        viewSpy.target = item
        const list = named(item, "vaultSourcesFolderList")
        verify(list.contentHeight > list.height)
        drag(named(item, "vaultSourcesViewFolder"), 0, -70)
        tryVerify(() => list.contentY > 0, 2000, "a drag from View in library scrolls the folders")
        tryCompare(list, "moving", false)
        compare(viewSpy.count, 0)
    }
}
