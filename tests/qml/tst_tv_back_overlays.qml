import QtQuick
import QtQuick.Controls
import QtTest
import "../../qml" as Colosseum
import "../../qml/account" as Account
import "../../qml/ShellBackPolicy.js" as ShellBackPolicy
import "../../qml/SystemFocusContainment.js" as FocusContainment

// Main requires native services not registered by stock qmltestrunner. Run its actual
// focus owner in a small shell, using production layers where they can run standalone.
TestCase {
    id: test
    name: "TvBackOverlays"
    when: windowShown
    property var focusOwner
    property var overlay
    property var opener
    property string stateKey
    property string expectedAction
    property int fallsBack

    Window {
        id: testWindow
        width: 1100; height: 700; visible: true
        property bool televisionMode: true
        property Item shellActivationItem: null
        function focusReopenedSurface(reason) {
            ++test.fallsBack
            entry.forceActiveFocus(reason)
        }
        Item { id: ignition }
        Button { id: entry; text: "Page entry"; x: 10; y: 10 }
        Colosseum.KeyboardAction {
            id: pointerDoor
            x: 280; y: 10; width: 70; height: 30
            focusOnPointer: false
            onTriggered: test.overlay.openAt(400, 40)
        }
        Shortcut { sequence: "Escape"; onActivated: test.dispatchBack() }
    }

    Component { id: openerComponent; Button { text: "Specific opener"; x: 160; y: 10 } }
    Component {
        id: simpleLayer
        Loader {
            anchors.fill: parent
            active: false
            visible: active
            sourceComponent: Item {
                property alias first: firstControl
                Button { id: firstControl; text: "First overlay control"; x: 20; y: 80 }
            }
            onLoaded: test.focusOwner.enter(item)
        }
    }
    Component {
        id: updateLayer
        Colosseum.UpdatePage {
            anchors.fill: parent; visible: false; updates: null
            shellHandlesBack: true
            onBackRequested: test.dispatchBack()
        }
    }
    Component {
        id: developerTools
        Colosseum.DeveloperToolsPage {
            anchors.fill: parent; visible: false; screenshot: null; backdrop: null
            onBackRequested: test.dispatchBack()
        }
    }
    QtObject {
        id: accountController
        property string mode: "localOnly"
        property string username: ""
        property string syncState: "inactive"
        property int pendingOutboxCount: 0
        property bool syncRetryAvailable: false
        property bool accountFeaturesAvailable: true
    }
    Component {
        id: accountFlyout
        Account.AccountFlyout { controller: accountController; layerFocusOwner: test.focusOwner }
    }
    Component {
        id: accountCenter
        Account.AccountCenter { layerFocusOwner: test.focusOwner }
    }
    Component {
        id: watchParty
        Colosseum.WatchPartyJoinSheet { layerFocusOwner: test.focusOwner; x: 180; y: 120 }
    }
    Component {
        id: recentPanel
        Colosseum.OpenRecentPanel {
            visible: false; x: 200; y: 100
            shellOwnsFocusReturn: true
            model: [{ title: "Test file", kind: "book", available: true }]
            onDismissRequested: test.dispatchBack()
        }
    }

    function initTestCase() {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", Qt.resolvedUrl("../../qml/Main.qml"), false)
        xhr.send()
        const main = xhr.responseText.replace(/\r/g, "")
        const start = main.indexOf("    QtObject {\n        id: shellLayerFocus")
        const end = main.indexOf("\n    function focusReopenedSurface(", start)
        verify(start >= 0 && end > start, "Main's focus owner was not found")
        const source = main.slice(start, end).replace("id: shellLayerFocus", "property var win")
        focusOwner = Qt.createQmlObject('import QtQuick\n'
            + 'import "../../qml/SystemFocusContainment.js" as FocusContainment\n' + source,
            testWindow, Qt.resolvedUrl("MainFocusOwner.qml"))
        focusOwner.win = testWindow
    }
    function init() {
        testWindow.televisionMode = true
        testWindow.requestActivate()
        fallsBack = 0
        opener = openerComponent.createObject(testWindow.contentItem)
        opener.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(testWindow, "activeFocusItem", opener)
    }
    function cleanup() {
        if (overlay) { focusOwner.discard(overlay); overlay.destroy() }
        if (opener) opener.destroy()
        overlay = null
        opener = null
    }

    function openLayer(row) {
        stateKey = row.tag
        expectedAction = row.action
        const component = row.component || simpleLayer
        overlay = component.createObject(testWindow.contentItem)
        verify(overlay !== null)
        if (component === accountFlyout) overlay.openAt(400, 40)
        else if (component === accountCenter) overlay.open("privacy", opener)
        else if (component === watchParty) overlay.openSheet()
        else {
            focusOwner.remember(overlay)
            if (component === simpleLayer) overlay.active = true
            else {
                overlay.visible = true
                if (overlay.takeKeyboardFocus) overlay.takeKeyboardFocus()
            }
        }
        tryCompare(overlay, "visible", true)
        tryVerify(function() {
            return FocusContainment.isWithin(testWindow.activeFocusItem,
                component === watchParty ? overlay.contentItem : overlay)
        })
    }
    function dispatchBack() {
        if (!overlay || !overlay.visible) return
        const state = {}
        state[stateKey] = true
        compare(ShellBackPolicy.actionFor(state), expectedAction)
        if (overlay.close) overlay.close()
        else {
            if (overlay.active !== undefined) overlay.active = false
            else overlay.visible = false
            focusOwner.restore(overlay)
        }
    }

    function test_escapeRestoresOpener_data() {
        return [
            {tag:"downloadsActive", action:"downloads"},
            {tag:"extensionsActive", action:"extensions"},
            {tag:"historyStatsActive", action:"historyStats"},
            {tag:"syncCenterActive", action:"syncCenter"},
            {tag:"updateActive", action:"update", component:updateLayer},
            {tag:"wallpaperActive", action:"wallpaper"},
            {tag:"accountFlyoutVisible", action:"accountFlyout", component:accountFlyout},
            {tag:"accountCenterVisible", action:"accountCenter", component:accountCenter},
            {tag:"watchPartyJoinOpen", action:"watchPartyJoin", component:watchParty},
            {tag:"openRecentOpen", action:"openRecent", component:recentPanel},
            {tag:"vaultActive", action:"vault"},
            {tag:"developerToolsActive", action:"developerTools", component:developerTools},
            {tag:"collectionsActive", action:"collections"},
            {tag:"bookActive", action:"book"},
            {tag:"seriesActive", action:"series"},
            {tag:"theatreSeriesActive", action:"theatreSeries"},
            {tag:"westernActive", action:"western"},
            {tag:"comicSeriesActive", action:"comicSeries"}
        ]
    }
    function test_escapeRestoresOpener(row) {
        if (row.component === updateLayer) testWindow.televisionMode = false
        openLayer(row)
        keyClick(Qt.Key_Escape)
        tryCompare(overlay, "visible", false)
        tryVerify(function() { return testWindow.activeFocusItem === opener }, 700,
                  "Escape must return focus to the exact opener")
        compare(fallsBack, 0)
    }
    function test_openerDestroyed_landsOnEntry() {
        openLayer({tag:"downloadsActive", action:"downloads"})
        opener.destroy()
        tryCompare(test, "opener", null)
        keyClick(Qt.Key_Escape)
        tryCompare(testWindow, "activeFocusItem", entry)
        compare(fallsBack, 1)
    }
    function test_noOpener_entersFirstControl() {
        ignition.forceActiveFocus()
        openLayer({tag:"downloadsActive", action:"downloads"})
        verify(testWindow.activeFocusItem === overlay.item.first)
        keyClick(Qt.Key_Escape)
        tryCompare(testWindow, "activeFocusItem", entry)
    }
    function test_desktopClickAway_restoresActualNonFocusingPointerDoor() {
        testWindow.televisionMode = false
        overlay = accountFlyout.createObject(testWindow.contentItem)
        verify(pointerDoor.activate(Qt.MouseFocusReason))
        tryVerify(function() { return FocusContainment.isWithin(testWindow.activeFocusItem, overlay) })
        compare(overlay.focusReturnItem, pointerDoor)
        compare(testWindow.shellActivationItem, null)
        mouseClick(overlay, 900, 640)
        tryCompare(overlay, "visible", false)
        tryVerify(function() { return testWindow.activeFocusItem === pointerDoor })
    }
    function test_twoLayers_returnIndependently() {
        openLayer({tag:"downloadsActive", action:"downloads"})
        const underlying = overlay
        const inside = testWindow.activeFocusItem
        openLayer({tag:"accountFlyoutVisible", action:"accountFlyout", component:accountFlyout})
        const flyout = overlay
        keyClick(Qt.Key_Escape)
        tryCompare(flyout, "visible", false)
        tryVerify(function() { return testWindow.activeFocusItem === inside })
        verify(underlying.visible)
        flyout.destroy()
        overlay = underlying
        stateKey = "downloadsActive"
        expectedAction = "downloads"
        keyClick(Qt.Key_Escape)
        tryVerify(function() { return testWindow.activeFocusItem === opener })
    }
}
