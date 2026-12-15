import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/ScrollGlideRegistry.js" as Glides

TestCase {
    id: suite
    name: "TvWorldRoute"
    when: windowShown

    Window {
        id: tv
        width: 1280; height: 720; visible: true
        property bool televisionMode: true
        property bool androidHost: televisionMode
        property bool desktopPresentation: true
        property bool feriaComingSoon: true
    }
    QtObject { id: theme; readonly property real margin: 28 }
    Component { id: tankoban; App.TankobanWorld {} }
    Component { id: biblio; App.BiblioWorld { activeTab: "discover" } }
    Component { id: theatre; App.TheatreWorld { progressRevision: 0; _contentInitialized: true } }
    SignalSpy { id: homeSpy; signalName: "homeRequested" }
    SignalSpy { id: dockSpy; signalName: "dockFocusRequested" }

    function adapter(type) {
        const rows = Array.from({ length: 12 }, (_, i) => ({
            id: type + "-" + i, type: type, title: "Fixture " + i, cover: "", raw: {}
        }))
        return {
            types: () => [{ key: type, label: type }],
            catalogs: () => [{ key: "fixture", title: "Fixture", label: "Fixture", sourceKind: "house" }],
            defaultCatalog: () => "fixture",
            filters: () => [],
            fetchPage: (state, cursor, generation, done) => {
                done(generation, { items: rows, nextCursor: null, exhausted: true })
                return null
            }
        }
    }

    function press(key) {
        keyClick(key, Qt.NoModifier, 0)
        wait(0)
        Glides.settleKeyboardGlides()
        wait(0)
    }

    function checkBar(world, tab, message) {
        verify(world.keyboardOnTabs, message || "Focus must stay on tab " + tab
            + "; actual focus: " + tv.activeFocusItem?.objectName)
        const bar = world.dockedTabBar.activeFocus ? world.dockedTabBar : world.tabBarSource
        compare(bar.tabModel[bar.keyboardIndex].key, tab)
        verify(world.automationFocusedObjectFullyVisible)
    }

    function test_worldRoute_data() {
        return [
            { tag: "Tankoban", component: tankoban, type: "manga", alternate: "manga" },
            { tag: "Biblio", component: biblio, type: "book", alternate: "library" },
            { tag: "Theatre", component: theatre, type: "movie", alternate: "movies" }
        ]
    }

    function test_worldRoute(data) {
        const prefix = data.tag.toLowerCase()
        const world = createTemporaryObject(data.component, tv.contentItem, {
            width: tv.width, height: tv.height, lifecycleActive: false, androidHost: true
        })
        verify(world)
        if (data.tag === "Tankoban") findChild(world, "tankobanBrowseLoader").active = false
        const browser = findChild(world, prefix + "DiscoverBrowser")
        verify(browser)
        browser.adapter = adapter(data.type)
        world.lifecycleActive = true
        tryCompare(browser, "loading", false)
        tryVerify(() => browser.items.length === 12)
        const board = world.tabBarSource.parent
        const hero = board.children.find(item => typeof item.focusSlides === "function" && item.visible)
        const wall = findChild(world, prefix + "DiscoverWall")
        verify(hero && wall)
        tv.requestActivate()
        wait(0) // Drain the production world's deferred activation before sending arrows.
        tryVerify(() => world.focusEntry())
        compare(tv.activeFocusItem.objectName, "modePillFocus_" + data.tag)
        homeSpy.target = world
        dockSpy.target = world
        homeSpy.clear()
        dockSpy.clear()

        press(Qt.Key_Down)
        checkBar(world, "discover", "Top bar Down must focus the current tab pill; actual " + tv.activeFocusItem?.objectName)
        press(Qt.Key_Up)
        compare(tv.activeFocusItem.objectName, "modePillFocus_" + data.tag)
        press(Qt.Key_Down)
        checkBar(world, "discover")
        press(Qt.Key_Down)
        verify(hero.activeFocus, "Down from the tab bar enters the first section; got " + tv.activeFocusItem)
        press(Qt.Key_Up)
        checkBar(world, "discover", "Up from the first section must focus the current tab pill")

        press(Qt.Key_Down)
        press(Qt.Key_Down)
        compare(tv.activeFocusItem.objectName, "featuredPrimaryAction_0")
        press(Qt.Key_Right)
        compare(tv.activeFocusItem.objectName, "featuredSecondaryAction_0")
        press(Qt.Key_Up)
        verify(hero.activeFocus)
        press(Qt.Key_Down)
        for (let i = 0; i < 8 && !wall.activeFocus; ++i) press(Qt.Key_Down)
        verify(wall.activeFocus, "Down follows the ordered sections into the Discover wall")
        press(Qt.Key_Right)
        verify(wall.activeFocus)
        verify(wall.currentIndex > 0)
        const card = wall.currentItem.objectName
        verify(card.length > 0)
        press(Qt.Key_Back)
        checkBar(world, "discover")
        compare(homeSpy.count, 0)
        press(Qt.Key_Right)
        checkBar(world, data.alternate)
        press(Qt.Key_Left)
        checkBar(world, "discover")
        wall.currentIndex = 0 // Changing model selection while away must not replace the bookmark.
        press(Qt.Key_Down)
        verify(wall.activeFocus)
        compare(wall.currentItem.objectName, card)
        for (let i = 0; i < 8 && !dockSpy.count; ++i) press(Qt.Key_Down)
        compare(dockSpy.count, 1)
        press(Qt.Key_Back)
        checkBar(world, "discover")
        press(Qt.Key_Back)
        compare(homeSpy.count, 1)
    }

    function test_desktopEscapeUsesSameBackRule() {
        tv.televisionMode = false
        try {
            const world = createTemporaryObject(biblio, tv.contentItem, { width: tv.width, height: tv.height })
            verify(world)
            homeSpy.target = world
            homeSpy.clear()
            tv.requestActivate()
            const hero = findChild(world, "biblioFeaturedCarousel")
            hero.focusSlides(Qt.TabFocusReason)
            tryVerify(() => hero.focusWithinCarousel)
            press(Qt.Key_Escape)
            checkBar(world, "discover")
            compare(homeSpy.count, 0)
            press(Qt.Key_Escape)
            compare(homeSpy.count, 1)
        } finally {
            tv.televisionMode = true
        }
    }
}
