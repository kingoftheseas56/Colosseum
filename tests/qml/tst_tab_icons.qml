import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Window
import QtTest
import "../../qml" as App
import "../../qml/+android" as Android

TestCase {
    id: suite
    name: "TabIcons"

    Component {
        id: fixture
        Window {
            id: host
            width: 1280
            height: 720
            visible: true
            property bool narrowPortrait: false
            property bool feriaComingSoon: true
            property alias top: topLoader.item
            property alias theatre: theatre
            property alias fallback: fallback
            property bool selectorVariant: false

            Loader {
                id: topLoader
                width: parent.width
                sourceComponent: host.selectorVariant ? selectorTop : sharedTop
            }
            Component { id: sharedTop; App.TopBar { width: host.width; backdrop: null; activeMedium: "Biblio" } }
            Component { id: selectorTop; Android.TopBar { width: host.width; height: implicitHeight; backdrop: null; activeMedium: "Biblio" } }
            App.TheatreTabBar {
                id: theatre
                x: 14; y: 90; width: parent.width - 2 * x; height: implicitHeight
                backdrop: null
            }
            App.WorldTabBar {
                id: fallback
                x: 14; y: 170; width: parent.width - 2 * x; height: implicitHeight
                backdrop: null
                tabModel: [{key: "unmapped", label: "Other"}]
            }
        }
    }

    function test_world_icons_data() {
        return [{tag: "shared", selector: false}, {tag: "selector", selector: true}]
    }

    function test_world_icons(data) {
        const host = createTemporaryObject(fixture, suite, {selectorVariant: data.selector})
        verify(host)
        host.width = 1172 // 1280 px minus the two desktop gutters; set after show for offscreen QPA.
        tryCompare(host.top, "width", 1172)
        const worlds = {
            Tankoban: ["comic-book", "#f0c44a", "#8a6414"],
            Biblio: ["book-library", "#a86b3c", "#4a2a16"],
            Theatre: ["projector-simple", "#e8c46a", "#7a5a1a"],
            Vinyl: ["music", "#d6444d", "#6a1a20"],
            Feria: ["feria-tv", "#9b5ff0", "#42207a"]
        }
        mouseMove(host.contentItem, 500, 300)
        for (const name in worlds) {
            const [file, color, deep] = worlds[name]
            const pill = findChild(host.top, "modePill_" + name)
            const label = findChild(pill, "navigationPillLabel")
            const icon = findChild(pill, "navigationPillIcon")
            const tile = findChild(pill, "worldAppTile")
            const face = findChild(tile, "worldAppTileFace")
            const ring = findChild(tile, "worldAppTileActiveRing")
            const gradient = findChild(tile, "worldAppTileGradient")
            verify(pill && label && icon && tile && face && ring && gradient, name)
            verify(label.visible && icon.parent.visible, name)
            tryCompare(icon, "status", Image.Ready)
            verify(icon.source.toString().endsWith("/assets/icons/" + file + ".svg"), name)
            compare(icon.parent.ink, Qt.color("#1a1408"), name)
            compare(icon.width, 21)
            compare(tile.width, 34)
            compare(tile.height, 34)
            compare(tile.radius, 10)
            compare(gradient.stops[0].color, Qt.color(color), name)
            compare(gradient.stops[1].color, Qt.color(color), name)
            compare(gradient.stops[2].color, Qt.color(deep), name)
            compare(label.font.pixelSize, 14)
            compare(label.text, name)
            verify(!label.truncated, name)
            const action = findChild(pill, "modePillFocus_" + name)
            compare(action.Accessible.name, name)
            // The standalone runner has no Vinyl runtime qualification, so it is locked too.
            compare(face.opacity, name === "Feria" || name === "Vinyl" ? 0.5 : name === "Biblio" ? 1 : 0.72)
            compare(ring.visible, name === "Biblio", name)
            if (name === "Feria") {
                verify(findChild(pill, "navigationPillStatus").visible)
                verify(!action.enabled)
            }
            if (name === "Biblio") {
                compare(ring.border.width, 2)
                compare(ring.border.color, Qt.rgba(0.94, 0.77, 0.29, 0.85))
                compare(ring.x, -2)
                compare(ring.width, tile.width + 4)
            }
        }
        const biblio = findChild(host.top, "modePill_Biblio")
        const theatre = findChild(host.top, "modePill_Theatre")
        mouseMove(theatre, theatre.width / 2, theatre.height / 2)
        tryCompare(findChild(theatre, "worldAppTileFace"), "opacity", 1)
        verify(!findChild(theatre, "worldAppTileActiveRing").visible, "Hover is not selection")
        host.top.activeMedium = "Theatre"
        verify(!findChild(biblio, "worldAppTileActiveRing").visible)
        verify(findChild(theatre, "worldAppTileActiveRing").visible)
        host.top.activeMedium = "Biblio"
        host.width = 844
        host.height = 390
        tryCompare(host.top, "width", 844)
        const compactPill = findChild(host.top, "modePill_Biblio")
        compare(findChild(compactPill, "worldAppTile").width, 28)
        compare(findChild(compactPill, "navigationPillLabel").font.pixelSize, 13)

        host.width = 360
        host.height = 800
        host.narrowPortrait = true
        tryCompare(host.top, "narrowPortrait", true)
        for (const name of ["Tankoban", "Biblio", "Theatre", "Vinyl"]) {
            const pill = findChild(host.top, "modePill_" + name)
            const label = findChild(pill, "navigationPillLabel")
            const icon = findChild(pill, "navigationPillIcon")
            verify(icon.parent.visible && !label.visible, name)
            compare(label.text, "")
            compare(findChild(pill, "worldAppTile").width, 32)
            compare(pill.faceHeight, 38)
            const action = findChild(pill, "modePillFocus_" + name)
            verify(action.width >= 44 && action.height >= 44, name)
            compare(action.Accessible.name, name)
        }
    }

    function test_unknown_key_keeps_label() {
        const host = createTemporaryObject(fixture, suite, {width: 360, height: 800, narrowPortrait: true})
        verify(host)
        tryCompare(host.contentItem, "width", 360)
        const pill = findChild(host.fallback, "worldTab_unmapped")
        const label = findChild(pill, "navigationPillLabel")
        compare(findChild(pill, "navigationPillIcon"), null)
        verify(label.visible && !label.truncated,
               `Other: pill=${pill.width}/${pill.implicitWidth}, label=${label.width}/${label.implicitWidth}, `
               + `visible=${label.visible}, truncated=${label.truncated}`)
        compare(label.text, "Other")
        compare(pill.children.find(child => child.accessibleName === "Other").accessibleName, "Other")
    }

    function test_portrait_hold_shows_name_without_activation_data() {
        return [{tag: "world", type: "world", label: "Tankoban"},
                {tag: "section", type: "section", label: "Movies"},
                {tag: "locked-world", type: "locked", label: "Vinyl"}]
    }

    function test_portrait_hold_shows_name_without_activation(data) {
        const host = createTemporaryObject(fixture, suite, {width: 360, height: 800, narrowPortrait: true})
        verify(host)
        host.requestActivate()
        const section = data.type === "section"
        const owner = section ? host.theatre : host.top
        const pill = section ? findChild(owner, "theatreTab_movies").pill : findChild(owner, "modePill_" + data.label)
        const spy = signalSpy.createObject(host, {target: owner, signalName: section ? "tabRequested" : "mediumSelected"})
        verify(spy.valid)
        waitForRendering(pill)
        const touch = touchEvent(pill)
        touch.press(0, pill, pill.width / 2, pill.height / 2).commit()
        tryVerify(() => pill.Controls.ToolTip.visible)
        compare(pill.Controls.ToolTip.text, data.label)
        touch.release(0, pill, pill.width / 2, pill.height / 2).commit()
        tryVerify(() => !pill.Controls.ToolTip.visible)
        compare(spy.count, 0)
        mouseClick(pill)
        compare(spy.count, data.type === "locked" ? 0 : 1)
    }

    Component { id: signalSpy; SignalSpy {} }
}
