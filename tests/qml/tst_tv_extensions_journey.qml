import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as App
import "../../qml/ExtensionsStoreApi.js" as StoreApi
import "../../qml/SystemFocusContainment.js" as FocusContainment

TestCase {
    id: test
    name: "TvExtensionsJourney"
    when: windowShown
    property var fetchAll
    property var shellFocus
    property var openStore
    property var closeStore

    Window {
        id: win
        width: 1280; height: 800; visible: true
        property bool televisionMode: true
        property bool androidHost: true
        property bool desktopPresentation: true
        property Item shellActivationItem: null
        property bool tvExtensionsFromPicker: false
        property var shellLayerFocus: test.shellFocus
        function focusReopenedSurface() { taskbar.focusPickerButton() }
        function guardNamedCollectionsNavigation() { return false }
        function parkFeria() {}
        function openPendingExtensionConfiguration() {}
        function openPendingStreamExtensionSetup() {}
        function openPendingPlaySourcesBrowse() {}
        function openPendingVinylResolver() {}
        property int bookRouteGeneration: 0
        property string pendingExtensionConfiguration: ""
        property bool pendingStreamExtensionSetup: false
        property bool pendingPlaySourcesBrowse: false
        property bool pendingVinylResolver: false
        readonly property var developerToolsLayer: { return { active: false } }
        readonly property var downloadsLayer: developerToolsLayer
        readonly property var updateLayer: developerToolsLayer
        readonly property var historyStatsLayer: developerToolsLayer
        readonly property var syncCenterLayer: developerToolsLayer
        readonly property var vaultLayer: developerToolsLayer
        readonly property alias taskbar: taskbar
        readonly property alias extensionsLayer: extensionsLayer

        Shortcut {
            sequence: "Back"
            onActivated: {
                if (extensionsLayer.active && !extensionsLayer.item.requestEscape()) test.closeStore()
                else if (!extensionsLayer.active) taskbar.open = false
            }
        }
        Item {
            id: scene
            anchors.fill: parent
            Loader {
                id: extensionsLayer
                anchors.fill: parent
                visible: active
                active: false
                sourceComponent: App.ExtensionsStorePage {
                    setupSheetSource: Qt.resolvedUrl("../../qml/ExtensionsSetupSheetAndroid.qml")
                    registry: addonRegistry
                    reducedMotion: true
                    onBackRequested: test.closeStore()
                }
            }
            App.Taskbar {
                id: taskbar
                pickerScene: scene
                pickerReducedMotion: true
                localMediaAvailable: false
                extensionsActive: extensionsLayer.active
                onExtensionsClicked: if (extensionsLayer.active) test.closeStore(); else test.openStore()
            }
        }
    }

    function initTestCase() {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        xhr.send()
        const main = xhr.responseText.replace(/\r/g, "")
        const focus = main.match(/^    QtObject \{\n        id: shellLayerFocus\b[\s\S]*?^    \}/m)
        const open = main.match(/^    function openExtensionsPage\([^\n]+[\s\S]*?^    \}/m)
        const close = main.match(/^    function closeExtensionsPage\([^\n]+[\s\S]*?^    \}/m)
        verify(focus && open && close, "Main's actual Extensions focus/Back route is required")
        const context = ['import QtQuick', 'import "../../qml/SystemFocusContainment.js" as FocusContainment',
            'QtObject { property var win: testWindow; property var testWindow;' ]
        const shell = Qt.createQmlObject(context.concat([focus[0].replace('QtObject {', 'property QtObject owner: QtObject {'),
            'readonly property var extensionsLayer: win?.extensionsLayer', 'readonly property var taskbar: win?.taskbar',
            'readonly property var developerToolsLayer: win?.developerToolsLayer', 'readonly property var downloadsLayer: win?.downloadsLayer',
            'readonly property var updateLayer: win?.updateLayer', 'readonly property var historyStatsLayer: win?.historyStatsLayer',
            'readonly property var syncCenterLayer: win?.syncCenterLayer', 'readonly property var vaultLayer: win?.vaultLayer',
            'property string pendingExtensionConfiguration: ""', 'property bool pendingStreamExtensionSetup: false',
            'property bool pendingPlaySourcesBrowse: false', 'property bool pendingVinylResolver: false',
            open[0], close[0], '}']).join('\n'), win, Qt.resolvedUrl("ExtensionsShellFixture.qml"))
        shell.testWindow = win
        shellFocus = shell.owner
        openStore = shell.openExtensionsPage
        closeStore = shell.closeExtensionsPage
    }

    function init() {
        addonRegistry.rows = []
        addonRegistry.tankorentNyaaSelected = false
        addonRegistry.tankorentAbbSelected = false
        addonRegistry.tankorentGetComicsSelected = false
        addonRegistry.tankorentLibgenSelected = false
        fetchAll = StoreApi.fetchAll
        StoreApi.fetchAll = callback => callback(StoreApi.withTorrentio([]), "")
        win.requestActivate()
        tryCompare(win, "active", true)
        tryVerify(() => taskbar.focusPickerButton())
    }
    function cleanup() {
        extensionsLayer.active = false
        taskbar.open = false
        win.tvExtensionsFromPicker = false
        shellFocus.discard(extensionsLayer)
        StoreApi.fetchAll = fetchAll
    }

    function focusName(name) {
        tryVerify(() => win.activeFocusItem?.objectName === name, 1200,
            "Expected " + name + "; got " + win.activeFocusItem + " (" + win.activeFocusItem?.objectName + ")")
    }
    function walkTo(target) {
        for (const key of [Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Up]) {
            if (target.activeFocus) break
            const before = win.activeFocusItem
            keyClick(key)
            if (!target.activeFocus && before) before.forceActiveFocus()
        }
        verify(target.activeFocus, "Arrow should reach " + target.objectName + "; at " + win.activeFocusItem?.objectName)
    }
    function openFromPicker() {
        keyClick(Qt.Key_Select)
        tryCompare(taskbar, "pickerShown", true)
        focusName("dockShortcut_wallpaper")
        keyClick(Qt.Key_Down)
        focusName("dockShortcut_watchParty")
        keyClick(Qt.Key_Down)
        focusName("dockShortcut_extensions")
        keyClick(Qt.Key_Select)
        tryCompare(extensionsLayer, "active", true)
        tryCompare(taskbar, "pickerShown", false)
        focusName("extensionsInstallUrlButton")
        return extensionsLayer.item
    }
    function test_setup_and_back() {
        const page = openFromPicker()
        keyClick(Qt.Key_Down)
        focusName("essentialsAction_torrentio")
        walkTo(findChild(page, "essentialsConfigure_torrentio"))
        const opener = win.activeFocusItem
        keyClick(Qt.Key_Select)
        tryCompare(page.setup, "open", true)
        focusName("extensionsSetupClose")
        keyClick(Qt.Key_Select)
        tryCompare(page.setup, "open", false)
        tryCompare(win, "activeFocusItem", opener)
        keyClick(Qt.Key_Select)
        tryCompare(page.setup, "open", true)
        keyClick(Qt.Key_Back)
        tryCompare(page.setup, "open", false)
        tryCompare(win, "activeFocusItem", opener)
        keyClick(Qt.Key_Back)
        tryCompare(extensionsLayer, "active", false)
        tryCompare(taskbar, "pickerShown", true)
        focusName("dockShortcut_extensions")
    }
    function test_url_popup() {
        const page = openFromPicker()
        const opener = win.activeFocusItem
        keyClick(Qt.Key_Select)
        tryCompare(page, "installUrlOpen", true)
        focusName("extensionsInstallUrlField")
        walkTo(findChild(page, "extensionsInstallUrlCancel"))
        keyClick(Qt.Key_Select)
        tryCompare(page, "installUrlOpen", false)
        tryCompare(win, "activeFocusItem", opener)
    }
    QtObject {
        id: addonRegistry
        property var rows: []
        property bool tankorentNyaaSelected: false
        property bool tankorentAbbSelected: false
        property bool tankorentGetComicsSelected: false
        property bool tankorentLibgenSelected: false
        function setTankorentGetComicsSelected(value) { tankorentGetComicsSelected = value; return true }
        function setTankorentLibgenSelected(value) { tankorentLibgenSelected = value; return true }
        function setTankorentNyaaSelected(value) { tankorentNyaaSelected = value; return true }
        function setTankorentAbbSelected(value) { tankorentAbbSelected = value; return true }
        signal changed()
        signal installFinished(string id, string name)
        signal installFailed(string url, string reason)
        signal previewReady(string url, var manifest)
        signal previewFailed(string url, string reason)
        function normalizeUrl(url) { return String(url) }
        function installed() { return rows }
        function isInstalled(value) { return rows.some(row => row.id === value || row.transportUrl === value) }
        function preview(url) {
            previewReady(url, {id: "fixture.url", name: "Fixture preview", resources: ["stream"]})
        }
        function install(url) {
            rows = [{id: "fixture.url", transportUrl: url, enabled: true, manifest: {name: "Fixture preview"}}]
            changed()
            installFinished("fixture.url", "Fixture preview")
        }
    }
    function test_url_preview_and_install() {
        const page = openFromPicker()
        const opener = win.activeFocusItem
        keyClick(Qt.Key_Select)
        focusName("extensionsInstallUrlField")
        const url = "https://example.test/manifest.json"
        // Supply text without depending on the host OS's keyboard or clipboard.
        win.activeFocusItem.text = url
        keyClick(Qt.Key_Down)
        focusName("extensionsInstallUrlCancel")
        keyClick(Qt.Key_Right)
        focusName("extensionsInstallUrlConfirm")
        keyClick(Qt.Key_Select)
        tryCompare(page, "installUrlPreviewReady", true)
        keyClick(Qt.Key_Right)
        focusName("extensionsInstallUrlConfirm")
        keyClick(Qt.Key_Select)
        tryCompare(page, "installUrlComplete", true)
        compare(addonRegistry.rows[0].transportUrl, url)
        keyClick(Qt.Key_Right)
        focusName("extensionsInstallUrlConfirm")
        keyClick(Qt.Key_Select)
        tryCompare(page, "installUrlOpen", false)
        tryCompare(win, "activeFocusItem", opener)
    }
    function test_tankorent_switches() {
        const page = openFromPicker()
        addonRegistry.rows = [{id: "colosseum.well.indexers", enabled: true}]
        addonRegistry.changed()
        const opener = findChild(page, "essentialsConfigure_tankorent")
        verify(opener && opener.visible)
        opener.forceActiveFocus(Qt.TabFocusReason)
        keyClick(Qt.Key_Select)
        focusName("tankorentNyaaSwitch")
        compare(findChild(page, "tankorentConfiguration").title, "Portus")
        keyClick(Qt.Key_Select)
        compare(addonRegistry.tankorentNyaaSelected, true)
        keyClick(Qt.Key_Down)
        focusName("tankorentAbbSwitch")
        keyClick(Qt.Key_Enter)
        compare(addonRegistry.tankorentAbbSelected, true)
        keyClick(Qt.Key_Down)
        focusName("tankorentGetComicsSwitch")
        keyClick(Qt.Key_Select)
        compare(addonRegistry.tankorentGetComicsSelected, true)
        keyClick(Qt.Key_Down)
        focusName("tankorentLibgenSwitch")
        keyClick(Qt.Key_Select)
        compare(addonRegistry.tankorentLibgenSelected, true)
        keyClick(Qt.Key_Down)
        keyClick(Qt.Key_Select)
        tryCompare(win, "activeFocusItem", opener)
    }
    Component {
        id: installedComponent
        App.ExtensionsInstalledPage {
            anchors.fill: parent
            entries: [{id: "fixture", enabled: true, manifest: {name: "Fixture"}}]
            capabilitiesFor: () => "Playback sources"
            instanceLabelFor: () => ""
            configurableFor: () => false
        }
    }
    function test_remove_confirm() {
        const page = createTemporaryObject(installedComponent, scene)
        verify(page)
        wait(0)
        page.takeKeyboardFocus()
        keyClick(Qt.Key_Down)
        focusName("extensionsInstalledSearch")
        keyClick(Qt.Key_Down)
        tryVerify(() => win.activeFocusItem?.text === "Disable")
        keyClick(Qt.Key_Right)
        const opener = win.activeFocusItem
        compare(opener.text, "Uninstall")
        keyClick(Qt.Key_Select)
        focusName("extensionsCancelRemoval")
        keyClick(Qt.Key_Return)
        tryCompare(win, "activeFocusItem", opener)
        keyClick(Qt.Key_Select)
        focusName("extensionsCancelRemoval")
        keyClick(Qt.Key_Right)
        focusName("extensionsConfirmRemoval")
        const spy = newSignalSpy(page, "removeRequested")
        keyClick(Qt.Key_Select)
        tryCompare(spy, "count", 1)
    }
    QtObject {
        id: promptRegistry
        property int revision: 0
        property string requestedUrl: ""
        function installed() { return [] }
        function normalizeUrl(url) { return String(url) }
        function install(url) { requestedUrl = url }
        signal installFinished(string id, string name)
        signal installFailed(string url, string reason)
    }
    Component { id: essentialDialog; App.EssentialInstallDialog { registry: promptRegistry } }
    function test_essential_install_ok() {
        const dialog = createTemporaryObject(essentialDialog, scene)
        verify(dialog)
        promptRegistry.requestedUrl = ""
        const opener = win.activeFocusItem
        verify(dialog.ask("com.stremio.torrentio.addon", scene, null))
        focusName("essentialInstallAccept")
        keyClick(Qt.Key_Left)
        focusName("essentialInstallCancel")
        keyClick(Qt.Key_Select)
        tryCompare(dialog, "opened", false)
        tryCompare(win, "activeFocusItem", opener)
        verify(dialog.ask("com.stremio.torrentio.addon", scene, null))
        focusName("essentialInstallAccept")
        keyClick(Qt.Key_Select)
        tryCompare(promptRegistry, "requestedUrl", "https://torrentio.strem.fun/manifest.json")
        dialog.close()
    }
    Component { id: signalSpy; SignalSpy {} }
    function newSignalSpy(target, name) {
        return createTemporaryObject(signalSpy, test, {target: target, signalName: name})
    }
}
