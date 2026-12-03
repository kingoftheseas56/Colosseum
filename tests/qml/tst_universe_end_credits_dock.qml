import QtQuick
import QtTest

Item {
    id: host
    width: 1280
    height: 600

    TestCase {
        name: "UniverseEndCreditsDock"
        when: windowShown
        property var shell: null

        function cleanup() {
            if (shell) shell.destroy()
            shell = null
        }

        function test_landscapeRailAndDock_data() {
            return [
                { tag: "Avatar", universe: "Avatar: The Last Airbender", key: "television", keyboard: false },
                { tag: "StarWars", universe: "Star Wars", key: "television", keyboard: true }
            ]
        }

        function test_landscapeRailAndDock(data) {
            const request = new XMLHttpRequest()
            request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
            request.send()
            const mainSource = request.responseText.replace(/\r\n/g, "\n")
            const dockStart = mainSource.indexOf("visible: !win.immersiveSurfaceOpen", mainSource.indexOf("id: taskbar\n"))
            verify(dockStart >= 0)
            const dockEnd = mainSource.indexOf("\n        enabled:", dockStart)
            verify(dockEnd > dockStart)

            // Use the shell's real visibility expression with the real page and taskbar.
            const fixture = [
                'import QtQuick',
                'import "../../qml" as House',
                'Item { id: win',
                '    anchors.fill: parent',
                '    property bool immersiveSurfaceOpen: false',
                '    property bool vinylSongPageOpen: false',
                '    property bool vinylVideoFullscreen: false',
                '    property bool androidHost: false',
                '    property bool desktopPresentation: true',
                '    property alias route: universeLayer',
                '    property alias taskbar: dock',
                '    QtObject { id: feriaLayer; property bool open: false; property Item item: null }',
                '    Loader { id: universeLayer; anchors.fill: parent; active: true',
                '        property string bespokeId: "archive.wizarding"',
                '        readonly property bool endCreditsVisible: visible && item && item["endCreditsVisible"] === true',
                '        visible: active && status === Loader.Ready',
                '        Connections { target: universeLayer.item; function onBackRequested() { universeLayer.active = false } }',
                '    }',
                '    House.Taskbar { id: dock; z: 900; ' + mainSource.slice(dockStart, dockEnd).trim() + ' }',
                '}'
            ].join("\n")
            shell = Qt.createQmlObject(fixture, host, Qt.resolvedUrl("UniverseEndCreditsDockFixture.qml"))
            shell.route.setSource(Qt.resolvedUrl("../../qml/WizardingWorldPage.qml"),
                                  { universeName: data.universe, reducedMotion: true })
            const world = shell.route.item
            verify(world)
            const taskbar = shell.taskbar
            if (world["sectionRailBottomInset"] !== undefined)
                world.sectionRailBottomInset = Qt.binding(() => taskbar.contentBottomInset)

            const dock = findChild(taskbar, "taskbarDock")
            const rail = findChild(world, "wizardingIndexSidebar")
            const list = findChild(world, "wizardingIndexList")
            const creditsAction = () => findChild(list, "wizardingIndexRow_informationAction")
            tryVerify(() => !!creditsAction())
            waitForRendering(world)
            const credits = creditsAction()
            verify(dock && list && credits)
            if (data.keyboard) {
                credits.forceActiveFocus(Qt.TabFocusReason)
                verify(credits.activeFocus)
            } else {
                list.contentY = Math.max(0, list.contentHeight - list.height)
            }
            verify(credits.mapToItem(list, 0, credits.height).y <= list.height + 0.5,
                   "The last rail row fits inside its clip")
            verify(credits.mapToItem(shell, 0, credits.height).y < dock.mapToItem(shell, 0, 0).y,
                   "The full End Credits action clears the dock")

            if (data.keyboard)
                keyClick(Qt.Key_Return)
            else
                mouseClick(credits, credits.width / 2, credits.height / 2)
            tryCompare(rail, "automationCurrentRow", world.informationTitle)
            tryCompare(shell.taskbar, "visible", false)

            if (data.keyboard) {
                keyClick(Qt.Key_Up)
                keyClick(Qt.Key_Return)
            } else {
                const other = findChild(rail, "wizardingIndexRow_" + data.key + "Action")
                other.forceActiveFocus(Qt.TabFocusReason)
                keyClick(Qt.Key_Return)
            }
            tryCompare(shell.taskbar, "visible", true)

            const restoredCredits = creditsAction()
            verify(restoredCredits)
            restoredCredits.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            tryCompare(shell.taskbar, "visible", false)
            const back = findChild(world, "wizardingBack")
            mouseClick(back, back.width / 2, back.height / 2)
            tryCompare(shell.taskbar, "visible", true)
        }
    }
}
