import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    id: suite
    name: "TvScreensJourney"
    when: windowShown
    Window {
        id: tv
        width: 1280; height: 720; visible: true
        property bool televisionMode: true
        property bool androidHost: true
        property var tvReaderLayerFocus: null
        property Item tvDockOccluder: null
        property real tvDockBottomInset: 0
    }
    Component { id: scenes; TvScreensFixture { window: tv } }
    property var fixture
    function init() {
        tv.requestActivate()
        fixture = createTemporaryObject(scenes, tv.contentItem)
        verify(fixture)
        fixture.init()
    }
    function cleanup() {
        tv.tvReaderLayerFocus = null
        tv.tvDockOccluder = null
        tv.tvDockBottomInset = 0
    }
    function focused() { return tv.activeFocusItem?.objectName || "" }
    function focusDescription() {
        const f = tv.activeFocusItem
        return focused() + " " + f + " " + f?.accessibleName + " parent=" + f?.parent
    }
    function press(key) { keyClick(key); wait(0) }
    function test_search_data() { return [{tag: "Theatre"}, {tag: "Biblio"}] }
    function test_search(row) {
        fixture.medium = row.tag
        const icon = findChild(fixture.topBar, row.tag === "Theatre" ? "topBarSearch" : "topBarSearch_Biblio")
        verify(icon)
        const opener = icon.children.find(item => typeof item.activate === "function")
        verify(opener)
        opener.forceActiveFocus()
        press(Qt.Key_Select)
        tryVerify(() => !!fixture.opened)
        const search = fixture.opened
        const input = search.searchInputObjectName
        tryVerify(() => focused() === input, 1200, "Search starts on the query, got " + focused())
        press(Qt.Key_Select) // offscreen has no IME; OK must not activate a result or leave the input.
        compare(focused(), input)
        compare(fixture.selectedResult, "")
        search.fillAndSearch(row.tag === "Theatre" ? "Needle" : "Dune")
        tryVerify(() => search.resultCount > 1)
        press(Qt.Key_Down)
        compare(focused(), "unifiedTopAction")
        press(Qt.Key_Right)
        verify(focused().startsWith("searchResult_"), "Right reaches the results column, got " + focusDescription())
        if (row.tag === "Theatre") {
            const first = focused()
            press(Qt.Key_Down)
            verify(focused().startsWith("searchResult_") && focused() !== first)
            press(Qt.Key_Up)
            compare(focused(), first)
        }
        const id = focused().slice("searchResult_".length)
        press(Qt.Key_Select)
        compare(fixture.selectedResult, id)
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", opener)
        compare(fixture.opened, null)
    }
    function openSettings() {
        const account = findChild(fixture.topBar, "colosseumTopbarAccountInput")
        verify(account, "Use actual top bar account control")
        account.forceActiveFocus()
        const opener = tv.activeFocusItem
        press(Qt.Key_Select)
        tryCompare(fixture.flyout, "visible", true)
        if (!fixture.signedIn) press(Qt.Key_Down) // Sign in -> Data & privacy.
        press(Qt.Key_Select)
        tryCompare(fixture.settings, "visible", true)
        return opener
    }
    function test_settings() {
        const opener = openSettings()
        const settings = fixture.settings
        tryCompare(settings, "opacity", 1)
        tryVerify(() => focused() === "privacySearchHistorySwitch", 1200,
            "Enter on search history switch, got " + focusDescription())
        press(Qt.Key_Left)
        compare(focused(), "privacyClearSearchButton")
        press(Qt.Key_Right)
        compare(focused(), "privacySearchHistorySwitch")
        const before = settings.privacyRememberSearchHistory
        press(Qt.Key_Select)
        compare(settings.privacyRememberSearchHistory, !before)
        press(Qt.Key_Down)
        compare(focused(), "privacyActivityHistorySwitch")
        press(Qt.Key_Up)
        compare(focused(), "privacySearchHistorySwitch")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", opener)
        compare(settings.visible, false)
    }
    function test_signedInSettings() {
        fixture.signedIn = true
        const opener = openSettings()
        tryCompare(fixture.settings, "automationFocusedObject", "accountProfileMedallion_initial")
        press(Qt.Key_Right)
        compare(focused(), "accountProfileMedallion_laurel")
        press(Qt.Key_Select)
        compare(fixture.accountState.avatarId, "laurel")
        for (let i = 0; i < 4 && focused() !== "accountCenterRailRegion"; ++i) press(Qt.Key_Up)
        compare(focused(), "accountCenterRailRegion", focusDescription())
        press(Qt.Key_Down)
        compare(fixture.settings.activeSection, "security")
        press(Qt.Key_Right)
        verify(focused() !== "accountCenterRailRegion", "Right enters the selected settings section")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", opener)
    }
    function test_comicReader() {
        fixture.title.visible = true
        fixture.chapter.forceActiveFocus()
        tryCompare(tv, "activeFocusItem", fixture.chapter)
        press(Qt.Key_Select)
        const reader = fixture.comic
        tryCompare(tv, "activeFocusItem", reader)
        reader.order = "ltr"
        reader.layout = "single_page"
        reader._pages = Array(10).fill("fixture")
        reader.currentPage = 2
        press(Qt.Key_Right)
        compare(reader.currentPage, 3)
        press(Qt.Key_Left)
        compare(reader.currentPage, 2)
        reader.chromeVisible = false
        keyClick(Qt.Key_Select, Qt.KeypadModifier)
        tryVerify(() => tv.activeFocusItem?.accessibleName === "Library")
        compare(reader.chromeVisible, true)
        press(Qt.Key_Down)
        press(Qt.Key_Right)
        const pagesButton = tv.activeFocusItem
        compare(pagesButton.keyboardLabel, "Pages")
        compare(reader.currentPage, 2, "HUD navigation must not turn pages")
        press(Qt.Key_Select)
        const pages = findChild(reader, "pagesOverlay")
        tryCompare(pages, "open", true)
        tryVerify(() => {
            for (let item = tv.activeFocusItem; item; item = item.parent)
                if (item instanceof ListView && item.count === 10) return true
            return false
        })
        press(Qt.Key_Right)
        compare(pages.flowCurrentIndex, 2)
        press(Qt.Key_Select)
        compare(reader.currentPage, 3)
        compare(pages.open, false)
        tryCompare(tv, "activeFocusItem", pagesButton)
        for (let i = 0; i < 3; ++i) press(Qt.Key_Right)
        const layoutButton = tv.activeFocusItem
        compare(layoutButton.keyboardLabel, "Single page")
        press(Qt.Key_Select)
        const layoutPanel = findChild(reader, "layoutPopover")
        tryCompare(layoutPanel, "open", true)
        tryVerify(() => tv.activeFocusItem?.keyboardLabel === "Single page"
                  && tv.activeFocusItem !== layoutButton)
        press(Qt.Key_Down)
        compare(tv.activeFocusItem?.keyboardLabel, "Paired pages")
        press(Qt.Key_Select)
        compare(reader.layout, "paired_pages")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", layoutButton)
        press(Qt.Key_Back)
        compare(reader.chromeVisible, false)
        compare(reader.visible, true)
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", fixture.chapter)
        compare(reader.visible, false)
    }
    function test_bookReader() {
        fixture.title.visible = true
        fixture.openBookFromChapter = true
        fixture.chapter.forceActiveFocus()
        tryCompare(tv, "activeFocusItem", fixture.chapter)
        press(Qt.Key_Select)
        tryVerify(() => !!fixture.bookReader)
        const reader = fixture.bookReader
        tv.requestActivate()
        wait(0)
        verify(reader.tvReader)
        tryVerify(() => reader.automationFocusedObject === "reader2Paper", 1200,
            "Book entry focus: " + focusDescription())
        press(Qt.Key_Right); press(Qt.Key_Left)
        compare(fixture.bookMotion, "+-")
        press(Qt.Key_Down)
        compare(fixture.bookMotion, "+-")
        reader.appearance = Object.assign({}, reader.appearance, {flow: "scrolled"})
        press(Qt.Key_Down); press(Qt.Key_Up)
        compare(fixture.bookMotion, "+-+-")
        const chrome = reader.children.find(item => typeof item.toggle === "function" && item.awake !== undefined)
        verify(chrome)
        keyClick(Qt.Key_Select, Qt.KeypadModifier)
        tryVerify(() => tv.activeFocusItem?.keyboardLabel === "Back")
        compare(chrome.awake, true)
        reader.bookToc = [{label: "Chapter one", href: "one"}, {label: "Chapter two", href: "two"}]
        // Wait for the real slide/fade before sampling the top row's geometry.
        const bar = findChild(chrome, "bookReaderBack").parent.parent
        tryCompare(bar, "opacity", 1)
        press(Qt.Key_Right)
        compare(tv.activeFocusItem?.keyboardLabel, "Search")
        press(Qt.Key_Right)
        const contents = tv.activeFocusItem
        compare(contents.keyboardLabel, "Contents")
        press(Qt.Key_Select)
        tryCompare(chrome, "panelOpen", true)
        tryVerify(() => tv.activeFocusItem !== contents && tv.activeFocusItem?.keyboardLabel === "Contents")
        const column = tv.activeFocusItem.parent.parent.parent
        tryVerify(() => column.mapToItem(chrome, 0, 0).x === 0, 1500, "Contents panel finished sliding")
        press(Qt.Key_Down)
        let list = tv.activeFocusItem
        while (list && !(list instanceof ListView)) list = list.parent
        verify(list, focusDescription())
        press(Qt.Key_Down)
        compare(list.currentIndex, 1)
        press(Qt.Key_Select)
        compare(fixture.bookTarget, "two")
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", contents)
        press(Qt.Key_Back)
        compare(chrome.awake, false)
        compare(reader.visible, true)
        press(Qt.Key_Back)
        tryCompare(tv, "activeFocusItem", fixture.chapter)
        compare(reader.visible, false)
    }

    Component {
        id: overlapScene
        Item {
            width: 600; height: tv.height
            property alias view: flick
            property alias first: first
            property alias last: last
            property alias dock: dock
            Item {
                anchors.fill: parent
                Flickable {
                    id: flick
                    anchors.fill: parent
                    clip: true
                    contentHeight: last.y + last.height + nav.tvDockBottomInset
                    App.KeyboardAction { id: first; y: 580; width: 180; height: 40 }
                    App.KeyboardAction { id: last; y: 650; width: 180; height: 40 }
                }
                App.KeyboardSpatialNavigator {
                    id: nav; root: parent; titleReady: true; titleSections: [flick]
                }
                Keys.onPressed: event => { event.accepted = nav.handleTitleArrow(event) }
            }
            Rectangle { id: dock; z: 1; width: 200; height: 64; y: parent.height - height - 16 }
        }
    }
    function test_dockOverlap() {
        const scene = createTemporaryObject(overlapScene, tv.contentItem)
        tv.tvDockOccluder = scene.dock
        tv.tvDockBottomInset = 84
        const last = scene.last
        verify(last.mapToItem(scene.dock, 0, last.height).y > 0, "Unscrolled row overlaps the dock")
        scene.first.forceActiveFocus()
        press(Qt.Key_Down)
        verify(tv.activeFocusItem === last, "Down lands on the last row")
        verify(scene.view.contentY > 0)
        verify(last.mapToItem(scene.dock, 0, last.height).y <= 0, "Focus ring must clear the dock")
        compare(last.height, 40)
        compare(scene.dock.height, 64)
    }
}
