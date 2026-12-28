import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls as Controls
import QtTest 1.3
import "../../qml" as Colosseum

TestCase {
    id: testCase
    name: "TopBarSpatialNavigation"
    when: windowShown

    Window {
        id: testWindow
        width: 1100
        height: 180
        visible: true
        property bool feriaComingSoon: true

        Item { id: backdrop; anchors.fill: parent }

        Colosseum.TopBar {
            id: bar
            backdrop: backdrop
            x: 30; y: 30
            width: 1040
        }
    }

    SignalSpy { id: boundarySpy; target: bar; signalName: "boundaryArrowRequested" }
    SignalSpy { id: mediumSpy; target: bar; signalName: "mediumSelected" }
    SignalSpy { id: searchSpy; target: bar; signalName: "searchClicked" }

    function test_compact_world_picker_does_not_overlap_search_data() {
        return [{tag: "Tankoban", medium: "Tankoban"},
                {tag: "Biblio", medium: "Biblio"},
                {tag: "Theatre", medium: "Theatre"},
                {tag: "Universes", medium: "Universes"}]
    }
    QtObject {
        id: localAccount
        property string mode: "localOnly"
        property string username: ""
        property bool accountFeaturesAvailable: true
    }
    function test_system_controls_have_space_with_local_account_data() {
        return [{tag:"904", width:904}, {tag:"1040", width:1040},
                {tag:"1172", width:1172}, {tag:"1500", width:1500}]
    }
    function test_system_controls_have_space_with_local_account(data) {
        bar.width = data.width
        bar.activeMedium = "Theatre"
        bar.trackersEnabled = true
        bar.accountController = localAccount
        wait(30)
        var picker = findChild(bar, "topBarWorldPicker")
        var systems = findChild(bar, "topBarSystemChrome")
        var left = findChild(bar, "topBarLeftChrome")
        verify(systems.spacing >= (data.width < 1000 ? 12 : 20),
               "System controls need breathing room at the active window size")
        verify(picker.x >= left.x + left.width + 8, "Picker must clear the left controls")
        verify(picker.x + picker.width + 8 <= systems.x, "Picker must clear the right controls")
        verify(systems.x >= 0 && systems.x + systems.width <= bar.width + 1)
        bar.accountController = null
        bar.trackersEnabled = false
        bar.width = 1040
    }
    function test_picker_falls_back_to_named_tiles_and_restores_labels() {
        bar.width = 1040
        bar.activeMedium = "Theatre"
        bar.trackersEnabled = true
        bar.accountController = localAccount
        const picker = findChild(bar, "topBarWorldPicker")
        const systems = findChild(bar, "topBarSystemChrome")
        const left = findChild(bar, "topBarLeftChrome")
        const names = ["Tankoban", "Biblio", "Theatre", "Vinyl"]
        try {
            tryVerify(() => picker.x >= left.x + left.width + 8, 2000, "Picker must clear left chrome at 1040")
            tryVerify(() => picker.x + picker.width + 8 <= systems.x, 2000, "Picker must clear system chrome at 1040")
            // Font metrics can leave room for labels at 1040. Narrow further to exercise hover either way.
            bar.width = 640
            tryVerify(() => picker.x >= left.x + left.width + 8)
            tryVerify(() => picker.x + picker.width + 8 <= systems.x)
            for (const name of names) {
                const pill = findChild(picker, "modePill_" + name)
                verify(pill.visible && pill.iconsOnly, name)
                mouseMove(pill)
                tryVerify(() => pill.Controls.ToolTip.visible, 2000, name + " hover tooltip")
                compare(pill.Controls.ToolTip.text, name)
                mouseMove(testWindow.contentItem, 10, 10)
                tryVerify(() => !pill.Controls.ToolTip.visible)
            }
            bar.width = 1172
            for (const name of names) {
                const pill = findChild(picker, "modePill_" + name)
                tryCompare(pill, "iconsOnly", false)
                const label = findChild(pill, "navigationPillLabel")
                verify(label.visible && !label.truncated, name)
            }
        } finally {
            bar.accountController = null
            bar.trackersEnabled = false
            bar.width = 1040
        }
    }

    function test_home_clock_stays_visible_when_it_fits() {
        bar.width = 1172
        bar.activeMedium = ""
        bar.accountController = localAccount
        bar.trackersEnabled = true
        const clock = findChild(bar, "topBarClock")
        const picker = findChild(bar, "topBarWorldPicker")
        const systems = findChild(bar, "topBarSystemChrome")
        tryCompare(clock, "visible", true)
        tryVerify(() => picker.x >= clock.width + 8 && picker.x + picker.width + 8 <= systems.x)
        verify(picker.x >= clock.width + 8)
        verify(picker.x + picker.width + 8 <= systems.x)
        bar.accountController = null
        bar.trackersEnabled = false
        bar.width = 1040
    }
    function test_compact_world_picker_does_not_overlap_search(data) {
        bar.width = 904 // 1024px window minus the production side margins
        bar.activeMedium = data.medium
        bar.trackersEnabled = true
        wait(30)
        var picker = findChild(bar, "topBarWorldPicker")
        var systems = findChild(bar, "topBarSystemChrome")
        verify(picker.x + picker.width + 8 <= systems.x,
               "World picker must leave space before system controls")
        // Exercise an actual picker target adjacent to other worlds, not the Home section tab.
        const targetName = data.medium === "Theatre" ? "Biblio" : "Theatre"
        const target = findChild(bar, "modePillFocus_" + targetName)
        verify(target !== null)
        mediumSpy.clear(); searchSpy.clear()
        mouseClick(target)
        compare(mediumSpy.count, 1)
        compare(mediumSpy.signalArguments[0][0], targetName)
        compare(searchSpy.count, 0)
        bar.width = 1040
        bar.trackersEnabled = false
    }

    function findChild(root, objectName) {
        if (!root) return null
        if (root.objectName === objectName) return root
        var kids = root.children || []
        for (var i = 0; i < kids.length; i++) {
            var found = findChild(kids[i], objectName)
            if (found) return found
        }
        return null
    }

    function focusableFace(root) {
        if (!root) return null
        if (root.focusPolicy !== undefined && root.focusPolicy !== Qt.NoFocus)
            return root
        var kids = root.children || []
        for (var i = 0; i < kids.length; i++) {
            var found = focusableFace(kids[i])
            if (found) return found
        }
        return null
    }

    function init() {
        testWindow.requestActivate()
        boundarySpy.clear()
        mediumSpy.clear()
        bar.activeMedium = ""
        bar.lifecycleActive = true
        bar.utilityActionsInPicker = false
        testWindow.feriaComingSoon = true
        wait(20)
    }

    function test_stremio_lives_in_trackers_not_the_topbar() {
        bar.activeMedium = "Theatre"
        wait(0)
        compare(findChild(bar, "topBarStremioButton"), null)
        verify(findChild(bar, "topBarSearch") !== null)
        verify(findChild(bar, "colosseumTopbarAccountButton") !== null)
    }

    function test_tv_entry_uses_shared_topbar_and_selected_world() {
        bar.androidHost = true
        bar.width = 1120
        bar.activeMedium = ""
        wait(30)
        verify(bar.focusFirst())
        tryVerify(function() { return findChild(bar, "modePillFocus_Tankoban").activeFocus })
        keyClick(Qt.Key_Right)
        tryVerify(function() { return findChild(bar, "modePillFocus_Biblio").activeFocus })
        bar.activeMedium = "Theatre"
        wait(30)
        verify(bar.focusFirst())
        tryVerify(function() { return findChild(bar, "modePillFocus_Theatre").activeFocus })
        bar.androidHost = false
        bar.width = 1040
    }

    function test_right_moves_between_visible_mode_pills() {
        var tankoban = focusableFace(findChild(bar, "modePill_Tankoban"))
        var biblio = focusableFace(findChild(bar, "modePill_Biblio"))
        verify(tankoban !== null)
        verify(biblio !== null)
        tankoban.forceActiveFocus(Qt.OtherFocusReason)
        keyClick(Qt.Key_Right)
        verify(biblio.activeFocus)
    }

    function test_down_at_topbar_boundary_is_exported_to_host() {
        var tankoban = focusableFace(findChild(bar, "modePill_Tankoban"))
        verify(tankoban !== null)
        tankoban.forceActiveFocus(Qt.OtherFocusReason)
        keyClick(Qt.Key_Down)
        compare(boundarySpy.count, 1)
        compare(boundarySpy.signalArguments[0][0], Qt.Key_Down)
    }

    function test_keyboard_reaches_theatre_without_a_feria_tab() {
        var biblio = focusableFace(findChild(bar, "modePill_Biblio"))
        var theatre = focusableFace(findChild(bar, "modePill_Theatre"))
        // Universes opens from the Hall on Home.
        compare(findChild(bar, "modePill_Universes"), null)
        compare(findChild(bar, "modePill_Feria"), null)
        compare(findChild(bar, "modePillFocus_Feria"), null)
        var vinylFocus = findChild(bar, "modePillFocus_Vinyl")
        verify(biblio !== null && theatre !== null)
        verify(vinylFocus !== null)
        verify(!vinylFocus.enabled)
        biblio.forceActiveFocus(Qt.OtherFocusReason)
        keyClick(Qt.Key_Right)
        verify(theatre.activeFocus)
        keyClick(Qt.Key_Return)
        compare(mediumSpy.count, 1)
        compare(mediumSpy.signalArguments[0][0], "Theatre")
        bar.activeMedium = "Theatre"
        compare(findChild(bar, "modePill_Theatre").active, true)
        compare(findChild(bar, "modePill_Biblio").active, false)
    }

    function test_feria_requires_enabled_desktop_runtime() {
        compare(findChild(bar, "modePill_Feria"), null)
        testWindow.feriaComingSoon = false
        const feria = findChild(bar, "modePill_Feria")
        verify(feria !== null && feria.visible)
        const face = focusableFace(feria)
        face.forceActiveFocus(Qt.OtherFocusReason)
        keyClick(Qt.Key_Return)
        compare(mediumSpy.count, 1)
        compare(mediumSpy.signalArguments[0][0], "Feria")
        bar.androidHost = true
        compare(findChild(bar, "modePill_Feria"), null)
        bar.androidHost = false
    }

    function test_desktop_picker_owns_moved_utilities() {
        bar.trackersEnabled = true
        bar.accountController = localAccount
        const updates = findChild(bar, "colosseumTopbarUpdateButton")
        const sync = findChild(bar, "topBarTrackersButton")
        const account = findChild(bar, "colosseumTopbarAccountButton")
        verify(updates.visible && sync.visible)
        bar.utilityActionsInPicker = true
        verify(updates.visible && !sync.visible)
        verify(account.visible)
        verify(findChild(account, "colosseumTopbarAccountGlyph").visible)
        compare(findChild(account, "colosseumTopbarAccountInput").accessibleName, "Account Centre")
        bar.activeMedium = "Theatre"
        verify(findChild(bar, "topBarSearch").visible)
        bar.accountController = null
    }

    function test_wallpaper_and_compact_browser_chrome_flags() {
        var wall = findChild(bar, "topBarWallpaperButton")
        verify(wall !== null)
        compare(wall.visible, false)
        bar.wallpaperEnabled = true
        compare(wall.visible, true)
        bar.wallpaperEnabled = false
        bar.width = 1240
        compare(bar.compactChrome, false)
        bar.compactBrowserChrome = true
        compare(bar.compactChrome, true)
        bar.compactBrowserChrome = false
        compare(bar.compactChrome, false)
    }
}
