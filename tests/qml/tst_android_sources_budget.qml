import QtQuick
import QtQuick.Window
import QtTest 1.3
import "../../qml" as App

// PF-02: production SourcesSheet height budget at the supported Android desktop-presentation
// viewports. The logical viewport is derived from DesktopPresentationScale's 1024x640 reference
// divided by the launch visual zoom (1.15 default, 1.20 override); these are calculated
// logical sizes, not measured device rectangles (device acceptance stays pending).
TestCase {
    id: testCase
    name: "AndroidSourcesBudget"
    when: windowShown

    property var sheet: null
    property int playCount: 0
    property string playedHash: ""

    Window {
        id: hostWindow
        width: 1280
        height: 900
        visible: true
        property bool androidHost: false
        property bool desktopPresentation: true
        property int theatreSourcesDockInset: 80
        Item { id: surface; anchors.fill: parent }
    }

    Component {
        id: sourcesComponent
        App.SourcesSheet { anchors.fill: parent }
    }

    Connections {
        target: testCase.sheet
        ignoreUnknownSignals: true
        function onPlayRequested(infoHash) {
            testCase.playCount += 1
            testCase.playedHash = infoHash
        }
    }

    function makeRows(n, qualities, addons) {
        var out = []
        for (var i = 0; i < n; ++i) {
            out.push({
                infoHash: "hash" + i, fileIdx: 0,
                quality: qualities[i % qualities.length],
                addonName: addons[i % addons.length],
                release: "Example.Release." + i + ".mkv",
                seeders: 10 + i, streamKind: "Torrent", audio: "AAC", languages: []
            })
        }
        return out
    }

    function findChild(root, name) {
        if (!root)
            return null
        if (root.objectName === name)
            return root
        var children = root.children || []
        for (var i = 0; i < children.length; ++i) {
            var found = findChild(children[i], name)
            if (found)
                return found
        }
        return null
    }

    function openSheet(width, height, android, rows) {
        hostWindow.width = width
        hostWindow.height = height
        hostWindow.androidHost = android
        sheet = sourcesComponent.createObject(surface)
        verify(sheet !== null)
        sheet.title = "Example film"
        sheet.smartPlayQuality = "off" // manual list: Smart Play hides the table while it picks
        sheet.rows = rows
        sheet.open = true
        sheet.opacity = 1
        waitForRendering(sheet)
        return sheet
    }

    function cleanup() {
        if (sheet) {
            sheet.destroy()
            sheet = null
        }
        playCount = 0
        playedHash = ""
        hostWindow.androidHost = false
    }

    function listRect() {
        var list = findChild(sheet, "sourcesSheetList")
        verify(list !== null)
        return { list: list, rect: list.mapToItem(sheet, 0, 0, list.width, list.height) }
    }

    function supportedViewports() {
        // 1024x640 reference / zoom; 20:9 phones are height-limited so width exceeds 1024/zoom.
        return [
            { zoom: 1.0, width: 1422, height: 640 },
            { zoom: 1.15, width: 1237, height: Math.floor(640 / 1.15) },
            { zoom: 1.20, width: 1185, height: Math.floor(640 / 1.20) }
        ]
    }

    function test_desktop_composition_matches_short_banner_and_table() {
        openSheet(1280, 672, false, makeRows(6, ["1080p", "720p"], ["Torrentio"]))
        verify(!sheet.compactHeight)
        compare(findChild(sheet, "sourcesSheetBanner").height, 176)
        compare(findChild(sheet, "sourcesSheetTable").y, 262)
        var r = listRect()
        compare(r.rect.y, 262 + 44 + 30)
        compare(r.rect.height, 672 - r.rect.y - 26 - 8)
    }

    function test_desktop_short_window_yields_banner_to_list() {
        openSheet(1280, 470, false, makeRows(6, ["1080p"], ["Torrentio"]))
        verify(sheet.compactHeight)
        verify(findChild(sheet, "sourcesSheetBanner").height < 176)
        verify(listRect().rect.height >= 150)
    }

    function test_list_runs_to_window_bottom_not_above_dock() {
        // The dock floats bottom-left only; the table (and list) must not stop above it.
        var sizes = [[1891, 984, false, 2.5 * 150], [1280, 700, false, 190], [1280, 573, true, 190]]
        for (var i = 0; i < sizes.length; ++i) {
            var sz = sizes[i]
            openSheet(sz[0], sz[1], sz[2], makeRows(10, ["1080p", "720p"], ["Torrentio"]))
            var table = findChild(sheet, "sourcesSheetTable")
            var tr = table.mapToItem(sheet, 0, 0, table.width, table.height)
            verify(sz[1] - (tr.y + tr.height) <= 26, "table reaches the bottom at " + sz[0] + "x" + sz[1] + ": gap " + (sz[1] - tr.y - tr.height))
            var r = listRect()
            verify(r.rect.height >= sz[3], "list height " + r.rect.height + " at " + sz[0] + "x" + sz[1])
            verify(r.list.bottomMargin > 0, "scroll padding clears the dock")
            cleanup()
        }
    }

    function test_android_tall_viewport_keeps_desktop_banner() {
        openSheet(1422, 900, true, makeRows(6, ["1080p", "720p"], ["Torrentio"]))
        verify(!sheet.compactHeight)
        compare(findChild(sheet, "sourcesSheetBanner").height, 176)
    }

    function test_android_supported_viewports_show_complete_row() {
        var vps = supportedViewports()
        for (var i = 0; i < vps.length; ++i) {
            var vp = vps[i]
            openSheet(vp.width, vp.height, true, makeRows(8, ["4K", "1080p", "720p", "SD"], ["Torrentio", "Comet"]))
            var r = listRect()
            verify(r.rect.height >= 150, "zoom " + vp.zoom + " list height " + r.rect.height)
            verify(r.rect.y + r.rect.height <= sheet.height, "list stays inside the sheet")
            var banner = findChild(sheet, "sourcesSheetBanner")
            verify(banner.height >= sheet.compactBannerMin)
            // Title block never overlaps Back and stays inside the banner.
            var title = findChild(sheet, "sourcesSheetTitleBlock")
            verify(title.y + title.height <= banner.height + 0.5, "title inside banner at zoom " + vp.zoom)
            cleanup()
        }
    }

    function test_wrapped_filters_keep_row_budget() {
        // Narrow-wide window forces quality pills to wrap; still one complete row.
        openSheet(360, Math.floor(640 / 1.20), true, makeRows(8, ["4K", "1080p", "720p", "SD"], ["Torrentio"]))
        var pills = null
        var r = listRect()
        verify(r.rect.height >= 150, "wrapped list height " + r.rect.height)
    }

    function test_final_row_reachable_and_selectable() {
        openSheet(1185, Math.floor(640 / 1.20), true, makeRows(12, ["1080p"], ["Torrentio"]))
        var r = listRect()
        r.list.positionViewAtEnd()
        waitForRendering(sheet)
        var last = r.list.itemAtIndex(11)
        verify(last !== null, "final source row instantiated")
        var p = last.mapToItem(r.list, 0, 0)
        verify(p.y >= -0.5 && p.y + last.height <= r.list.height + 0.5, "final row fully visible")
        // Explicit choice of that exact row only (no auto selection).
        compare(playCount, 0)
        sheet.activateSource(11)
        compare(playCount, 1)
        compare(playedHash, "hash11")
    }

    function test_empty_and_error_states_fit() {
        var vp = supportedViewports()[2]
        openSheet(vp.width, vp.height, true, [])
        sheet.timedOut = true
        var empty = findChild(sheet, "sourcesSheetEmptyText")
        verify(empty.visible)
        var p = empty.mapToItem(sheet, 0, 0)
        verify(p.y > findChild(sheet, "sourcesSheetBanner").height - 1)
        verify(p.y + empty.height <= sheet.height)
    }

    function test_unsupported_codec_label_is_advisory_and_contained() {
        // WT-03: explicit unsupported evidence is labelled; the row stays selectable.
        var rows = makeRows(2, ["2160p"], ["Torrentio"])
        rows[0].videoCompatibility = { state: "unsupported", reason: "No HEVC Main10 decoder is available" }
        rows[1].videoCompatibility = { state: "unknown", reason: "Codec profile is not explicit" }
        openSheet(1185, Math.floor(640 / 1.20), true, rows)
        var r = listRect()
        var first = r.list.itemAtIndex(0)
        verify(first !== null)
        var label = findChild(first, "sourceCompatibilityWide_0")
        verify(label !== null && label.visible)
        verify(label.text.indexOf("Unsupported on this device") === 0)
        var p = label.mapToItem(first, 0, 0)
        verify(p.y >= 0 && p.y + label.height <= first.height + 0.5, "label inside the row")
        var second = r.list.itemAtIndex(1)
        verify(!findChild(second, "sourceCompatibilityWide_1").visible, "unknown stays silent")
        sheet.activateSource(0)
        compare(playedHash, "hash0")
    }

    function test_extension_menu_bounded_and_scrollable() {
        var addons = []
        for (var i = 0; i < 12; ++i) addons.push("Ext" + i)
        openSheet(1185, Math.floor(640 / 1.20), true, makeRows(12, ["1080p"], addons))
        hostWindow.requestActivate()
        tryCompare(hostWindow, "active", true)
        mouseClick(findChild(sheet, "extPickerTrigger"))
        waitForRendering(sheet)
        var menu = findChild(sheet, "extPickerMenu")
        verify(menu.visible)
        var p = menu.mapToItem(sheet, 0, 0)
        verify(p.y + menu.height <= sheet.height, "menu inside sheet")
        var flick = findChild(sheet, "extPickerScroll")
        verify(flick.interactive)
        // Keyboard to the final extension scrolls it into view.
        tryVerify(function() { return findChild(sheet, "extPickerMenuFocus").activeFocus })
        keyClick(Qt.Key_End)
        compare(sheet.extMenuIndex, 12)
        var top = 8 + 12 * 52
        verify(top >= flick.contentY && top + 52 <= flick.contentY + flick.height + 0.5)
    }
}
