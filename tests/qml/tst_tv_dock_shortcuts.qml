import QtQuick
import QtQuick.Window
import QtTest
import "../../qml" as App

TestCase {
    id: suite
    name: "TvDockShortcuts"
    when: windowShown

    function mount(television) {
        // Use the actual shell handlers; Main's native dependencies are not
        // registered by the stock Qt Quick Test runner.
        const request = new XMLHttpRequest()
        request.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        request.send()
        function extract(pattern) {
            const match = request.responseText.match(pattern)
            verify(match, String(pattern))
            return match[0]
        }
        return Qt.createQmlObject([
            'import QtQuick', 'import QtQuick.Window', 'import "../../qml"',
            'import "../../qml/SystemFocusContainment.js" as FocusContainment',
            'Window { id: win; width: 1200; height: 720; visible: true',
            'property bool televisionMode: ' + television,
            'property bool androidHost: true; property bool feriaComingSoon: true',
            'property bool tvBrowseFocusAvailable: true; property int otherBack: 0; property int contextCount: 0',
            'property alias home: topbar; property alias world: worldPage; property alias card: cardAction',
            'property alias dock: taskbar; property alias mode: worldStack.current',
            'QtObject { id: worldStack; property string current: "" }',
            'function focusHomePrimary() { return topbar.focusFirst() }',
            'function focusCurrentWorldEntry(reason) { return worldPage.focusEntry() }',
            extract(/^    property Item tvDockReturnItem:[\s\S]*?^    property string tvDockReturnWorld:[^\r\n]*/m),
            extract(/^    readonly property bool tvDockHasFocus:[\s\S]*?^    \}\r?\n\r?\n    Taskbar/m).replace(/\s*Taskbar$/, ''),
            extract(/^    function handleShellBack\(keyboardBack\) \{[\s\S]*?(?=^        const worldKeyboardBack)/m),
            '    ++otherBack }',
            'Shortcut { sequence: "Back"; onActivated: win.handleShellBack(true) }',
            'Item { id: homeUniverses; property bool keyboardRouteFromTop: false }',
            'Item { id: page; visible: !worldStack.current }',
            'KeyboardSpatialNavigator { id: homePageSpatialNav; root: page }',
            'TopBar { id: topbar; width: parent.width; visible: page.visible; androidHost: true; backdrop: null',
            '    updateAvailable: true; accountController: ({accountFeaturesAvailable: true})',
            extract(/^        onBoundaryArrowRequested: \(key, fromItem\) => \{[\s\S]*?^        \}/m),
            '}',
            'WorldPage { id: worldPage; anchors.fill: parent; medium: "Theatre"; androidHost: true;',
            '    lifecycleActive: visible; visible: !!worldStack.current; onDockFocusRequested: win.focusTvDock()',
            '    KeyboardAction { id: cardAction; width: 180; height: 76; contextEnabled: true;',
            '        onContextRequested: ++win.contextCount }',
            '}',
            'Taskbar { id: taskbar; anchors.fill: parent; pickerScene: parent }',
            '}'
        ].join('\n'), suite, Qt.resolvedUrl('DockShortcutFixture.qml'))
    }

    function test_upFromTopBar_data() {
        return [ { tag: "Home-pill", mode: "", name: "modePillFocus_Tankoban" },
                 { tag: "Home-account", mode: "", name: "colosseumTopbarAccountInput" },
                 { tag: "Home-update", mode: "", name: "colosseumTopbarUpdateButton", useInput: true },
                 { tag: "World-pill", mode: "Theatre", name: "modePillFocus_Theatre" } ]
    }
    function test_upFromTopBar(data) {
        const shell = mount(true)
        try {
            shell.mode = data.mode
            shell.requestActivate()
            wait(0)
            const control = findChild(data.mode ? shell.world : shell.home, data.name)
            verify(control)
            const opener = data.useInput ? control.children.find(child => child.focusEnabled === true) : control
            verify(opener)
            opener.forceActiveFocus()
            tryCompare(shell, "activeFocusItem", opener)
            keyClick(Qt.Key_Up)
            tryCompare(shell, "tvDockHasFocus", true)
            keyClick(Qt.Key_Back)
            tryCompare(shell, "activeFocusItem", opener)
            compare(shell.otherBack, 0)
        } finally { shell.destroy() }
    }

    function test_menuToggle() {
        const shell = mount(true)
        try {
            shell.mode = "Theatre"
            shell.requestActivate()
            wait(0)
            shell.card.forceActiveFocus()
            tryCompare(shell, "activeFocusItem", shell.card)
            shell.tvBrowseFocusAvailable = false
            keyClick(Qt.Key_Menu)
            compare(shell.activeFocusItem, shell.card)
            compare(shell.contextCount, 1)
            shell.tvBrowseFocusAvailable = true
            keyClick(Qt.Key_Menu)
            tryCompare(shell, "tvDockHasFocus", true)
            compare(shell.contextCount, 1)
            keyClick(Qt.Key_Menu)
            tryCompare(shell, "activeFocusItem", shell.card)
            keyClick(Qt.Key_Menu)
            tryCompare(shell, "tvDockHasFocus", true)
            keyClick(Qt.Key_Select) // Open the picker, then Back must still return directly.
            tryCompare(shell.dock, "open", true)
            keyClick(Qt.Key_Back)
            tryCompare(shell, "activeFocusItem", shell.card)
            compare(shell.dock.open, false)
            compare(shell.otherBack, 0)
        } finally { shell.destroy() }
    }

    function test_desktop() {
        const shell = mount(false)
        try {
            shell.requestActivate()
            tryVerify(() => shell.active)
            const opener = findChild(shell.home, "modePillFocus_Tankoban")
            verify(opener)
            opener.forceActiveFocus()
            tryCompare(shell, "activeFocusItem", opener)
            keyClick(Qt.Key_Up)
            keyClick(Qt.Key_Menu)
            compare(shell.activeFocusItem, opener)
            shell.mode = "Theatre"
            shell.card.forceActiveFocus()
            tryCompare(shell, "activeFocusItem", shell.card)
            keyClick(Qt.Key_Menu)
            compare(shell.contextCount, 1)
            keyClick(Qt.Key_Back)
            compare(shell.otherBack, 1)
        } finally { shell.destroy() }
    }

    Window { id: repeatWindow; visible: false; width: 420; height: 430 }
    Component {
        id: longList
        Item {
            width: 420; height: 430
            property alias navigator: nav
            property alias rows: rows
            Flickable {
                anchors.fill: parent; clip: true
                contentHeight: 80 * 48
                Repeater {
                    id: rows
                    model: 80
                    delegate: App.KeyboardAction {
                        required property int index
                        y: index * 48; width: 180; height: 40
                    }
                }
            }
            App.KeyboardSpatialNavigator { id: nav; root: parent }
        }
    }
    function test_heldDownTraversesLongList() {
        repeatWindow.show()
        repeatWindow.requestActivate()
        const list = createTemporaryObject(longList, repeatWindow.contentItem)
        verify(list)
        const nav = list.navigator
        list.rows.itemAt(0).forceActiveFocus()
        tryCompare(repeatWindow, "activeFocusItem", list.rows.itemAt(0))
        // Quick Test's keyClick sends a terminal release, not a platform repeat.
        // Feed the production navigator the autorepeat fields from a held key.
        for (let i = 1; i < 80; ++i) {
            verify(nav.handle({key: Qt.Key_Down, modifiers: Qt.NoModifier, isAutoRepeat: i !== 1}), "Down to row " + i)
            compare(nav.activeItem(), list.rows.itemAt(i))
            nav.handleRelease({key: Qt.Key_Down, isAutoRepeat: true})
            compare(nav.heldNavigationKey, Qt.Key_Down)
            compare(nav.navigationActive, true)
        }
        nav.handleRelease({key: Qt.Key_Down, isAutoRepeat: false})
        compare(nav.heldNavigationKey, -1)
        compare(nav.navigationActive, false)
        repeatWindow.hide()
    }
}
