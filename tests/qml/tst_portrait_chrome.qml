import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    name: "PortraitChrome"
    when: windowShown

    Window {
        id: host
        visible: true
        property bool androidHost: true
        property bool feriaComingSoon: false
        property bool immersiveSurfaceOpen: false
        readonly property alias desktopPresentation: policy.desktopPresentation
        readonly property alias narrowPortrait: policy.narrowPortrait
        readonly property real browseBottomInset: androidHost ? shell.contentBottomInset : 0

        App.AdaptiveLayout {
            id: policy
            androidHost: host.androidHost
            viewportWidth: host.width
            viewportHeight: host.height
        }

        Item { id: wallpaper; anchors.fill: parent }
        Item { id: unusedItem }
        Loader { id: unusedLoader; active: false }
        App.PhoneShellHost {
            id: shell
            window: host
            worldStack: unusedItem
            topbar: unusedItem
            page: unusedFlick
            contentCol: unusedItem
            downloadsLayer: unusedLoader
            extensionsLayer: unusedLoader
            historyStatsLayer: unusedLoader
            syncCenterLayer: unusedLoader
            stremioPanel: unusedItem
            accountFlyout: unusedItem
            wall: wallpaper
            escapeCommand: QtObject {}
            androidHost: host.androidHost
            desktopDockInset: dock.contentBottomInset
        }
        Flickable { id: unusedFlick; visible: false }
        App.Taskbar { id: dock; pickerScene: wallpaper; z: 900 }
    }

    Component {
        id: worldComponent
        App.WorldPage {
            anchors.fill: parent
            medium: "Theatre"
            androidHost: host.androidHost
            Rectangle {
                width: parent.width
                height: 1400
                Rectangle { objectName: "lastButton"; width: 140; height: 44; anchors.bottom: parent.bottom }
            }
        }
    }

    Component {
        id: seriesComponent
        App.TheatreSeries {
            anchors.fill: parent
            title: "You Can See Ever."
            mediaType: "series"
            loading: false
        }
    }

    function viewports() {
        return [
            { tag: "android-portrait", width: 390, height: 840, android: true, portrait: true },
            { tag: "desktop", width: 1280, height: 900, android: false, portrait: false },
            { tag: "android-landscape", width: 840, height: 390, android: true, portrait: false }
        ]
    }

    function resize(data) {
        host.width = data.width
        host.height = data.height
        host.androidHost = data.android
        tryCompare(host.contentItem, "width", data.width)
        tryCompare(host.contentItem, "height", data.height)
        compare(host.narrowPortrait, data.portrait)
        compare(host.desktopPresentation, true)
    }

    function test_world_picker_data() { return viewports() }
    function test_world_picker(data) {
        resize(data)
        const world = createTemporaryObject(worldComponent, host.contentItem)
        const picker = findChild(world, "topBarWorldPicker")
        const chrome = findChild(world, "topBarSystemChrome")
        const left = findChild(world, "topBarLeftChrome")
        const bar = picker.parent
        bar.accountController = { mode: "signedOut", accountFeaturesAvailable: true }
        const row = findChild(picker, "modePill_Tankoban").parent
        wait(0)

        if (!data.portrait) {
            compare(picker.width, row.implicitWidth + 14)
            compare(picker.x, Math.max(left.width + 12,
                                       Math.min((bar.width - picker.width) / 2, chrome.x - picker.width - 12)))
            compare(row.mapToItem(picker, 0, 0).x, 7)
            return
        }

        verify(picker.x + picker.width < chrome.x, "picker must end before the system icons")
        const rail = row.parent.parent
        verify(rail instanceof Flickable && rail.clip && rail.interactive)
        verify(rail.contentWidth > rail.width)
        const feria = findChild(picker, "modePill_Feria")
        verify(feria.mapToItem(rail, 0, 0).x >= rail.width, "last pill starts offscreen")
        let selected = ""
        let updates = 0
        bar.mediumSelected.connect(medium => selected = medium)
        bar.updateClicked.connect(() => ++updates)

        // Scroll over the pill hit targets, then tap the actual final pill in the viewport.
        const touch = touchEvent(rail)
        const x = Math.floor(rail.width - 12), y = 23
        for (let repeat = 0; repeat < 12 && !rail.atXEnd; ++repeat) {
            touch.press(0, rail, x, y).commit()
            for (let i = 1; i <= 4; ++i) {
                wait(20)
                touch.move(0, rail, Math.round(x - i * (x - 6) / 4), y).commit()
            }
            touch.release(0, rail, 6, y).commit()
            tryCompare(rail, "moving", false)
        }
        verify(rail.atXEnd, `after swiping: x = ${rail.contentX}, width = ${rail.width}, content = ${rail.contentWidth}, selected = ${selected}`)
        compare(selected, "", "a swipe must not activate a pill")
        const center = feria.mapToItem(rail, feria.width / 2, feria.height / 2)
        verify(center.x > 0 && center.x < rail.width)
        touch.press(0, rail, center.x, center.y).commit()
        touch.release(0, rail, center.x, center.y).commit()
        compare(selected, "Feria")
        compare(updates, 0)

        host.requestActivate()
        tryCompare(host, "active", true)
        // The standalone runner has no native Vinyl service. Enable the existing
        // pill in this fixture to check the same touch target that ships on Android.
        const vinyl = findChild(picker, "modePill_Vinyl")
        vinyl.comingSoon = false
        const vinylInput = findChild(vinyl, "modePillFocus_Vinyl")
        vinylInput.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(vinylInput, "activeFocus", true)
        const vinylCenter = vinyl.mapToItem(rail, vinyl.width / 2, vinyl.height / 2)
        verify(vinylCenter.x > 0 && vinylCenter.x < rail.width)
        touch.press(0, rail, vinylCenter.x, vinylCenter.y).commit()
        touch.release(0, rail, vinylCenter.x, vinylCenter.y).commit()
        compare(selected, "Vinyl")
        compare(updates, 0)

        const first = findChild(picker, "modePillFocus_Tankoban")
        first.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(first, "activeFocus", true)
        tryVerify(() => {
            const x = first.mapToItem(rail, first.width / 2, 0).x
            return x > 0 && x < rail.width
        }, 1000, "keyboard focus brings the first pill back into the viewport")
    }

    function test_last_button_clears_dock_data() { return viewports() }
    function test_last_button_clears_dock(data) {
        resize(data)
        const world = createTemporaryObject(worldComponent, host.contentItem)
        shell.attachHostedItem(world)
        const flick = world.pageFlickable
        const button = findChild(world, "lastButton")
        const dockBody = findChild(dock, "taskbarDock")
        compare(dock.contentBottomInset, 80)
        compare(dockBody.y + dockBody.height, host.height - 16)
        compare(world.contentBottomInset, dock.contentBottomInset)
        compare(flick.y + flick.height, host.height, "the viewport still extends behind the dock")
        compare(flick.bottomMargin, data.portrait ? dock.contentBottomInset : 0)
        if (data.portrait) {
            // A focused control just behind the dock should be revealed without a manual scroll.
            flick.contentY += button.mapToItem(host.contentItem, 0, button.height).y - dockBody.y - 32
            verify(button.mapToItem(host.contentItem, 0, button.height).y > dockBody.y)
            world.revealFocusedItem(button)
            verify(button.mapToItem(host.contentItem, 0, button.height).y < dockBody.y)
        }
        flick.contentY = flick.contentHeight
        flick.returnToBounds()
        tryCompare(flick, "atYEnd", true)
        tryCompare(flick, "moving", false)
        tryCompare(flick, "contentY", flick.contentHeight + flick.bottomMargin - flick.height)
        verify(button.mapToItem(host.contentItem, 0, button.height).y < dockBody.y)
    }

    function test_title_back_band_data() {
        const rows = []
        for (const view of viewports()) {
            for (const type of ["series", "movie"])
                rows.push(Object.assign({}, view, { tag: view.tag + "-" + type, type: type }))
        }
        return rows
    }
    function test_title_back_band(data) {
        resize(data)
        const page = createTemporaryObject(seriesComponent, host.contentItem, { mediaType: data.type })
        const flick = findChild(page, "theatreSeriesScroll")
        const hero = flick.contentItem.children[0].children[0]
        const copy = hero.children.find(item => item instanceof Column)
        const title = copy.children.find(item => item.text === page.title)
        const back = page.children.find(item => item instanceof App.BackAction)
        const band = page.children.find(item => item instanceof Rectangle && item.z === 17)
        wait(0)
        const backBottom = back.y + back.height
        if (!data.portrait) {
            compare(back.y, 28)
            compare(hero.mapToItem(page, 0, 0).y, 0)
            compare(hero.height, 360)
            compare(copy.y + copy.height, hero.height - 30)
            compare(title.font.pixelSize, 64)
            flick.contentY = 48
            compare(band.visible, false)
            return
        }
        compare(back.y, 6)
        compare(back.x + 8, page.bodyInset)
        verify(title.mapToItem(page, 0, 0).y > backBottom)
        verify(hero.mapToItem(page, 0, 0).y > backBottom, "masthead starts below Back")
        flick.contentY = 1
        verify(band.visible, "Back has a solid band as soon as the masthead starts scrolling")
        compare(band.opacity, 1)
        compare(band.color.a, 1)
        verify(band.y + band.height > backBottom)
        verify(band.height < 50)
        flick.contentY = title.mapToItem(page, 0, 0).y + flick.contentY - back.y
        verify(title.mapToItem(page, 0, 0).y < backBottom)
        verify(band.visible && band.opacity === 1 && flick.z < band.z && band.z < back.z)
    }
}
