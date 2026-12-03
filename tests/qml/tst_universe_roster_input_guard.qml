import QtQuick
import QtTest

Item {
    id: scene
    width: 1280
    height: 950

    TestCase {
        name: "UniverseRosterInputGuard"
        when: windowShown

        function createShell() {
            const request = new XMLHttpRequest()
            request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
            request.send()
            const main = request.responseText.replace(/\r\n/g, "\n")
            const guard = main.match(/enabled: !universeLayer\.active \|\| universeLayer\.parkedForVinyl/)
            verify(guard, "Read the real Home input guard")
            return createTemporaryQmlObject([
                "import QtQuick",
                'import "../../qml" as App',
                "Item {",
                "    id: win; anchors.fill: parent",
                "    property string currentWorld: ''",
                "    property alias roster: roster",
                "    property alias rosterPage: page",
                "    property alias detail: universeLayer",
                "    property var opened: []",
                "    Flickable { id: page; anchors.fill: parent; visible: !win.currentWorld;",
                "        contentHeight: roster.implicitHeight; contentWidth: width; clip: true",
                "        " + guard[0],
                "        App.UniversesSection {",
                "            id: roster; pageFlickable: page; width: page.width; spacing: 24",
                "            onUniverseRequested: entry => {",
                "                win.opened = win.opened.concat(entry.name)",
                "                universeLayer.universeName = entry.name",
                "                universeLayer.active = true",
                "            }",
                "        }",
                "    }",
                "    Loader {",
                "        id: universeLayer; anchors.fill: parent; z: 52; active: false",
                "        visible: active && !parkedForVinyl",
                "        property bool parkedForVinyl: false",
                "        property string universeName: ''",
                "        sourceComponent: App.WizardingWorldPage {",
                "            universeName: universeLayer.universeName",
                "            reducedMotion: true",
                "            onBackRequested: universeLayer.active = false",
                "        }",
                "    }",
                "}"
            ].join("\n"), scene, String(Qt.resolvedUrl("UniverseRosterInputGuardFixture.qml")))
        }

        function bannerNamed(roster, name) {
            const ledger = findChild(roster, "universesLedger")
            const banner = ledger.children.find(item => item.entry && item.entry.name === name)
            verify(banner !== undefined, "Find " + name + " in the production roster")
            return banner
        }

        function test_backgroundClickCannotChangeOpenUniverse() {
            const shell = createShell()
            const sherlock = bannerNamed(shell.roster, "Sherlock Holmes")
            const trek = bannerNamed(shell.roster, "Star Trek")
            const scroll = shell.roster.pageFlickable
            const ledger = sherlock.parent
            shell.roster.forceLayout()
            ledger.forceLayout()
            verify(waitForRendering(shell))

            const top = sherlock.mapToItem(scroll.contentItem, 0, 0).y
            scroll.contentY = top - 20
            const opening = sherlock.mapToItem(scene, sherlock.width / 2, sherlock.height / 2)
            verify(opening.y >= 0 && opening.y < scene.height / 2)
            mouseClick(scene, opening.x, opening.y)
            tryCompare(shell.detail, "status", Loader.Ready, 20000)
            compare(shell.detail.item.universeName, "Sherlock Holmes")
            verify(waitForRendering(shell.detail.item))

            // The lower left of the detail has no pointer control. Place the real
            // Star Trek banner behind it and click through the foreground surface.
            const gapY = scene.height - 182
            scroll.contentY += trek.mapToItem(scene, 0, trek.height / 2).y - gapY
            const hit = trek.mapToItem(scene, trek.width * 0.02, trek.height / 2)
            verify(hit.y >= gapY - 1 && hit.y <= gapY + 1)
            mouseClick(scene, hit.x, hit.y)
            compare(shell.opened, ["Sherlock Holmes"], "The background banner cannot activate")
            compare(shell.detail.item.universeName, "Sherlock Holmes")

            const back = findChild(shell.detail.item, "wizardingBack")
            verify(back && back.enabled && back.visible)
            mouseClick(back)
            tryCompare(shell.detail, "active", false)
            mouseClick(trek)
            tryCompare(shell.detail, "universeName", "Star Trek")
            compare(shell.opened, ["Sherlock Holmes", "Star Trek"])
        }

        function test_rosterInputFollowsVinylParking() {
            const shell = createShell()
            verify(shell.rosterPage.enabled)
            shell.detail.universeName = "Sherlock Holmes"
            shell.detail.active = true
            verify(!shell.rosterPage.enabled)

            shell.currentWorld = "Vinyl"
            shell.detail.parkedForVinyl = true
            verify(shell.rosterPage.enabled && !shell.rosterPage.visible)
            verify(!shell.detail.visible)

            shell.detail.parkedForVinyl = false
            shell.currentWorld = ""
            verify(shell.rosterPage.visible && !shell.rosterPage.enabled)
            verify(shell.detail.visible && shell.detail.enabled)

            shell.detail.active = false
            verify(shell.rosterPage.enabled && shell.rosterPage.visible)
        }
    }
}
