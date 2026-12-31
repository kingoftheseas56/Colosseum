import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: testCase
    name: "ExtensionsTouchTargets"
    when: windowShown

    Window {
        id: win
        width: 1280; height: 900; visible: true
        property bool androidHost: true
        property bool televisionMode: false
    }

    Component {
        id: mangaComponent
        QtObject {
            signal chapterConfigurationChanged()
            property string chapterDefaultLanguage: "es"
            property var calls: []
            function chapterLanguages() {
                return [{ code: "en", label: "English", providerCount: 1, enabledProviderCount: 1 },
                        { code: "es", label: "Español", providerCount: 3, enabledProviderCount: 3, default: true }]
            }
            function chapterProviders(language) {
                return [{ id: "es-one", name: "ZonaTMO", allowedHosts: ["zonatmo.org"], enabled: true },
                        { id: "es-two", name: "NiAdd", allowedHosts: ["es.niadd.com"], enabled: false },
                        { id: "es-three", name: "A rather long provider name", enabled: true }]
            }
            function record(call) { calls = calls.concat([call]); return true }
            function setChapterDefaultLanguage(language) { return record("default") }
            function setChapterProviderEnabled(language, id, enabled) { return record("enabled:" + id) }
            function moveChapterProviderUp(language, id) { return record("up:" + id) }
            function moveChapterProviderDown(language, id) { return record("down:" + id) }
            function resetChapterProviderOrder(language) { return record("reset") }
        }
    }
    Component { id: pageComponent; App.TankoyomiConfigurationPage {} }
    Component { id: buttonComponent; App.ExtensionsActionButton { text: "Hide" } }
    Component {
        id: installedComponent
        App.ExtensionsInstalledCard {
            management: true
            configurable: true
            capabilities: "Sources"
            entry: ({ id: "test.addon", enabled: true, manifest: { name: "Test add-on" } })
        }
    }
    Component {
        id: repositoryComponent
        App.NuvioRepositoryCard {
            busy: false
            expanded: true
            repository: ({ id: "repo", name: "A repository with a rather long name",
                           plugins: [{ id: "a", name: "A plugin whose name runs well past a phone row", enabled: true },
                                     { id: "b", name: "Second", enabled: false }] })
        }
    }
    Component { id: sheetComponent; App.ExtensionsSetupSheetAndroid {} }

    property var item: null
    property var manga: null

    function init() {
        win.androidHost = true
        win.televisionMode = false
        win.width = 1280
        win.height = 900
    }
    function cleanup() {
        if (item) item.destroy()
        if (manga) manga.destroy()
        item = null
        manga = null
        wait(0)
    }

    function make(component, width, height, properties) {
        win.width = width
        win.height = height
        item = component.createObject(win.contentItem, properties)
        verify(item !== null)
        waitForRendering(win.contentItem)
        wait(20)
        return item
    }
    function makePage(width, height) {
        manga = mangaComponent.createObject(win)
        return make(pageComponent, width, height,
                    { width: width, height: height, mangaRef: manga, extensionsRef: null })
    }

    // Everything a finger can act on: KeyboardAction faces, buttons and switches.
    function targets(node, out) {
        if (!node || node.visible === false) return out
        const face = node.accessibleName !== undefined && node.triggered !== undefined
        const control = node.clicked !== undefined && node.down !== undefined && node.text !== undefined
        if (face || control) out.push(node)
        const children = node.children || []
        for (let i = 0; i < children.length; ++i) targets(children[i], out)
        return out
    }
    function label(node) { return String(node.accessibleName || node.text || node) }
    function box(node) {
        const p = node.mapToItem(win.contentItem, 0, 0)
        return { x: p.x, y: p.y, w: node.width, h: node.height }
    }
    function checkTargets(root, expectedAtLeast) {
        const found = targets(root, [])
        verify(found.length >= expectedAtLeast, "found " + found.length + " targets")
        const small = []
        const overlaps = []
        for (let i = 0; i < found.length; ++i) {
            const a = box(found[i])
            if (a.w < 43.99 || a.h < 43.99)
                small.push(label(found[i]) + " " + a.w.toFixed(0) + "x" + a.h.toFixed(0))
            for (let j = i + 1; j < found.length; ++j) {
                const b = box(found[j])
                if (a.x < b.x + b.w - 0.01 && b.x < a.x + a.w - 0.01
                        && a.y < b.y + b.h - 0.01 && b.y < a.y + a.h - 0.01)
                    overlaps.push(label(found[i]) + " / " + label(found[j]))
            }
        }
        compare(small.join("; "), "", "under 44")
        compare(overlaps.join("; "), "", "overlapping")
    }
    function face(root, name) {
        const found = targets(root, [])
        for (let i = 0; i < found.length; ++i)
            if (label(found[i]) === name) return found[i]
        fail("no target named " + name)
    }

    function test_configuration_phone_data() {
        return [{ tag: "320", width: 320, height: 640 }, { tag: "360", width: 360, height: 780 },
                { tag: "landscape", width: 800, height: 400 }]
    }
    function test_configuration_phone(data) {
        const page = makePage(data.width, data.height)
        checkTargets(page, 16)
        page.languageMenuOpen = true
        waitForRendering(page)
        wait(20)
        checkTargets(page, 18)
        const panel = findChild(page, "tankoyomiProviderPanel")
        for (const id of ["es-one", "es-two", "es-three"]) {
            const row = findChild(page, "tankoyomiProvider_" + id)
            verify(row.x + row.width <= panel.width)
            const toggle = findChild(page, "tankoyomiProviderToggle_" + id)
            const down = face(row, "Move " + row.modelData.name + " down").parent
            const info = findChild(page, "tankoyomiProviderInfo_" + id)
            const t = toggle.mapToItem(row, 0, 0)
            verify(t.x >= 0 && down.mapToItem(row, down.width, 0).x <= row.width + 0.01, "controls inside row")
            verify(t.y >= info.mapToItem(row, 0, info.height).y - 0.01
                   || t.x >= info.mapToItem(row, info.width, 0).x - 0.01, "controls clear of the text")
        }
    }

    function test_configuration_desktop_data() {
        return [{ tag: "wide", width: 1280, toggle: 40, arrow: 28, margin: 12, gap: 5, controls: 120 },
                { tag: "narrow", width: 600, toggle: 34, arrow: 24, margin: 8, gap: 2, controls: 92 }]
    }
    function test_configuration_desktop(data) {
        win.androidHost = false
        const page = makePage(data.width, 900)
        const toggle = findChild(page, "tankoyomiProviderToggle_es-one")
        const row = findChild(page, "tankoyomiProvider_es-one")
        const up = face(page, "Move ZonaTMO down").parent
        compare(toggle.width, data.toggle)
        compare(toggle.height, 22)
        compare(up.width, data.arrow)
        compare(up.height, 28)
        compare(row.height, 86)
        compare(toggle.mapToItem(row, 0, 0).y, 29)
        const controls = toggle.parent
        const at = controls.mapToItem(row, 0, 0)
        compare(at.x + controls.width, row.width - data.margin)
        compare(controls.width, data.controls)
        const info = findChild(page, "tankoyomiProviderInfo_es-one")
        compare(info.mapToItem(row, info.width, 0).x + (data.margin === 8 ? 8 : 12), at.x)
        compare(findChild(page, "tankoyomiMasterSwitch").height, 24)
        compare(findChild(page, "tankoyomiResetOrder").height, 34)
        compare(findChild(page, "tankoyomiDefaultLanguageSelector").height, 42)
        compare(findChild(page, "tankoyomiConfigurationTabs").height, 78)
        compare(face(page, "About").parent.height, 42)
        page.languageMenuOpen = true
        wait(20)
        compare(face(page, "Set default language to English").parent.height, 34)
        verify(face(page, "Search").height < 30)
    }

    function touchDrag(target, dy) {
        const p = target.mapToItem(win.contentItem, target.width / 2, target.height / 2)
        const touch = touchEvent(win.contentItem)
        touch.press(0, win.contentItem, p.x, p.y).commit()
        wait(25)
        for (let i = 1; i <= 6; ++i) {
            touch.move(0, win.contentItem, p.x, p.y + dy * i / 6).commit()
            wait(25)
        }
        touch.release(0, win.contentItem, p.x, p.y + dy).commit()
        wait(50)
    }
    function test_drag_scrolls_without_acting_data() {
        return [{ tag: "toggle", name: "Disable ZonaTMO" }, { tag: "up", name: "Move NiAdd up" },
                { tag: "down", name: "Move NiAdd down" }]
    }
    function test_drag_scrolls_without_acting(data) {
        const page = makePage(360, 640)
        const scroll = findChild(page, "tankoyomiConfigurationScroll")
        const target = face(page, data.name).parent
        scroll.contentY = Math.min(scroll.contentHeight - scroll.height - 150,
                                   target.mapToItem(scroll.contentItem, 0, 0).y - 300)
        wait(20)
        const before = scroll.contentY
        touchDrag(target, -120)
        verify(scroll.contentY > before + 30, "page scrolled")
        compare(manga.calls.join("|"), "")
        scroll.cancelFlick()
        wait(100)

        // A tap near the corner of the same area still acts.
        const p = target.mapToItem(win.contentItem, 3, 3)
        const touch = touchEvent(win.contentItem)
        touch.press(0, win.contentItem, p.x, p.y).commit()
        touch.release(0, win.contentItem, p.x, p.y).commit()
        tryVerify(function() { return manga.calls.length === 1 })
    }

    function test_action_button_data() {
        return [{ tag: "phone", android: true, tv: false, height: 44 },
                { tag: "desktop", android: false, tv: false, height: 40 },
                { tag: "television", android: true, tv: true, height: 40 }]
    }
    function test_action_button(data) {
        win.androidHost = data.android
        win.televisionMode = data.tv
        compare(make(buttonComponent, 320, 640, {}).height, data.height)
    }

    function cards() {
        return [{ tag: "320", width: 288 }, { tag: "360", width: 328 }]
    }
    function test_installed_card_data() { return cards() }
    function test_installed_card(data) {
        const card = make(installedComponent, data.width, 640, { width: data.width })
        checkTargets(card, 3)
    }
    function test_repository_card_data() { return cards() }
    function test_repository_card(data) {
        const card = make(repositoryComponent, data.width, 640, { width: data.width })
        checkTargets(card, 5)
        for (const node of targets(card, []))
            verify(box(node).x + node.width <= card.width + 0.01, label(node) + " inside card")
    }
    function test_repository_card_desktop() {
        win.androidHost = false
        const found = targets(make(repositoryComponent, 700, 640, { width: 700 }), [])
        for (let i = 0; i < 3; ++i) compare(found[i].height, 40)
        verify(found[3].height < 44)
        // One row, hard against the right margin, as on desktop before.
        compare(box(found[2]).x + found[2].width, 690)
        compare(box(found[1]).x + found[1].width + 8, box(found[2]).x)
        compare(box(found[0]).y, box(found[2]).y)
    }

    function test_setup_close_data() {
        return [{ tag: "320", width: 320, touch: true, size: 44 },
                { tag: "360", width: 360, touch: true, size: 44 },
                { tag: "pointer", width: 1000, touch: false, size: 34 }]
    }
    function test_setup_close(data) {
        win.androidHost = data.touch
        const sheet = make(sheetComponent, data.width, 700,
                           { width: data.width, height: 700, touchInput: data.touch })
        sheet.addon = { title: "A test add-on with a long name", setupRequired: true,
                        manifestUrl: "https://example.invalid/manifest.json" }
        waitForRendering(sheet)
        wait(30)
        const close = findChild(sheet, "extensionsSetupClose").parent
        compare(close.width, data.size)
        compare(close.height, data.size)
        compare(close.parent.height, data.size)
        if (data.touch) checkTargets(findChild(sheet, "extensionsSetupPanel"), 3)
    }
}
