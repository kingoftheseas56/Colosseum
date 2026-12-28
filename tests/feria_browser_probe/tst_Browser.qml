import QtQuick
import QtQuick.Window
import QtTest
import QtWebEngine
import "../../qml/feria" as Feria
import "../../qml/feria/FeriaAppMode.js" as AppMode

// Exercise the actual host with the native runtime, session registry, account
// and loopback WebEngine pages. Like Main, place web content below the host.
Item {
    id: stage
    width: 1280
    height: 720
    Rectangle { anchors.fill: parent; color: "#101117" }
    Component {
        id: occupied
        WebEngineProfilePrototype {
            storageName: "feria"
            persistentStoragePath: FeriaBrowserPolicy.storageRoot + "/qtwebengine"
            cachePath: FeriaBrowserPolicy.storageRoot + "/qtwebengine-cache"
        }
    }
    Feria.FeriaSessionDeck {
        id: deck
        x: world.browserViewport.x; y: world.browserViewport.y
        width: world.browserViewport.width; height: world.browserViewport.height
        sessions: Sessions
        accountStore: FeriaAccount
        policy: FeriaBrowserPolicy
        displayed: true
    }
    Feria.FeriaWorld {
        id: world
        // Keep the discovery catalogue behind the browser from loading
        // dozens of remote images. WebEngine still uses real test pages.
        function artUrl(item, wide) { return "" }
        anchors.fill: parent
        lifecycleActive: true
        sharedAccount: true
        browserDeck: deck
        onBrowserOpenRequested: (descriptor, fresh, navigate) => deck.open(descriptor, fresh, navigate, true)
    }
    Connections {
        target: Sessions
        function onActiveChangedProp() {
            if (Sessions.activeId) world.activateBrowserRecord(Sessions.get(Sessions.activeId))
        }
    }
    TestCase {
        id: suite
        name: "FeriaBrowser"
        when: windowShown
        property int serial: 0
        function host() { return findChild(world, "feriaBrowserHost") }
        function menu() { return findChild(host(), "feriaBrowserMenu") }
        function resize(w, h) {
            stage.Window.window.width = w; stage.Window.window.height = h
            stage.width = w; stage.height = h
            tryCompare(stage.Window.window, "width", w)
            stage.Window.window.update()
            verify(waitForRendering(stage))
        }
        function init() {
            failOnWarning(/TypeError|ReferenceError|incompatible arguments|Could not convert argument|Binding loop/)
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            resize(1280, 720)
            // Service layout belongs to the device. Switching the test account
            // alone would keep the previous case's sidebar in place of tabs.
            deck.serviceOptions.preferences.appsJson = "{}"
            Fixture.switchProfile("browser-" + (++serial))
            tryCompare(deck, "ready", true, 10000)
        }
        function cleanup() {
            if (menu()) menu().close()
            world.restoreBrowserWorld()
            deck.startQuiescence(false)
            tryCompare(deck, "quiescing", false, 20000)
        }
        function open(path, privateMode) {
            const id = deck.open({url: FixtureUrl + path, startUrl: FixtureUrl + "/a",
                providerId: "youtube", providerName: "YouTube", mode: "watch",
                title: "Test page", privateBrowsing: !!privateMode}, true, false, true)
            verify(id.length > 0)
            tryCompare(world, "hostSessionId", id)
            // documentReady may signal first content while subresources are
            // still loading. Navigation and site settings need a settled visit.
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady
                && !deck.activeBrowser.loading && !deck.activeBrowser.replacementLoadPending, 20000)
            deck.activeBrowser.forceActiveFocus()
            tryCompare(deck.activeBrowser, "activeFocus", true)
            wait(100)
            return id
        }
        function address() { return findChild(findChild(host(), "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress") }
        function shot(name) {
            if (!Fixture.evidenceRoot.length) return
            waitForRendering(stage)
            verify(Fixture.captureWindow(stage, name + ".png"))
        }
        function test_servicesOpensWithFeriaController() {
            const hostComponent = Qt.createComponent(Qt.resolvedUrl("../../qml/account/AccountCenter.qml"))
            compare(hostComponent.status, Component.Ready, hostComponent.errorString())
            const center = createTemporaryObject(hostComponent, stage,
                {width:stage.width, height:stage.height, feriaEnabled:true, feriaController:world})
            verify(!!center)
            const loader = findChild(center, "accountFeriaContent")
            verify(!!loader && !loader.active)
            for (let pass = 0; pass < 2; ++pass) {
                center.open("feria", null, "feria")
                tryCompare(loader, "status", Loader.Ready)
                compare(center.activeSection, "feria")
                compare(loader.item.controller, world)
                verify(loader.item.embedded && loader.item.servicesOnly)
                tryCompare(findChild(loader.item, "account-apps-content"), "visible", true)
                tryCompare(findChild(loader.item, "account-apps-service-region"), "visible", true)
                verify(world.sharedAccountActive && world.sharedAccountView === loader.item)
                tryCompare(center, "opacity", 1)
                if (!pass) shot("feria-services")
                center.close(false)
                tryCompare(loader, "active", false)
                tryCompare(world, "sharedAccountActive", false)
                tryVerify(() => !world.sharedAccountView)
            }
        }
        function test_addressSuggestionsFromStartPage() {
            const first = open("/only-regular")
            tryVerify(() => FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/only-regular"))
            verify(FeriaAccount.setBrowserBookmark(FixtureUrl + "/book", "A saved page", true))
            const blank = deck.openWebTab(false, true)
            tryVerify(() => host().newWebTab)
            const field = findChild(host(), "feriaStartAddress")
            const list = findChild(host(), "feriaStartAddressSuggestions")
            tryCompare(field, "activeFocus", true)
            field.text = "@history only-regular"
            tryCompare(list, "count", 1)
            tryCompare(list, "visible", true)
            keyClick(Qt.Key_Down)
            compare(list.currentIndex, 0)
            keyClick(Qt.Key_Delete, Qt.ShiftModifier)
            tryCompare(list, "count", 0)
            verify(!FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/only-regular"))
            field.text = "@tabs only-regular"
            tryCompare(list, "count", 1)
            wait(120)
            shot("start-tabs")
            keyClick(Qt.Key_Return)
            tryCompare(Sessions, "activeId", first)
            verify(deck.activate(blank))
            tryCompare(field, "activeFocus", true)
            compare(field.text, "")
            field.text = "unfinished regular query"
            const secret = deck.openWebTab(true, true)
            tryCompare(Sessions, "activeId", secret)
            tryCompare(field, "activeFocus", true)
            compare(field.text, "")
            field.text = "@tabs only-regular"
            compare(list.count, 0)
            keyClick(Qt.Key_Return)
            compare(Sessions.activeId, secret)
            compare(String(deck.activeBrowser.url), "about:blank")
            field.text = "private query"
            verify(deck.activate(blank))
            tryCompare(field, "activeFocus", true)
            compare(field.text, "")
            resize(800, 600)
            field.text = "@bookmarks saved"
            tryVerify(() => list.count === 1 && !!list.itemAtIndex(0))
            const row = list.itemAtIndex(0)
            waitForRendering(stage)
            verify(row.mapToItem(stage, 0, row.height).y <= stage.height)
            mouseClick(row)
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady
                      && String(deck.activeBrowser.url) === FixtureUrl + "/book", 15000)
            compare(Sessions.activeId, blank)
        }
        function test_quickCommands() {
            const page = webPage("/quick")
            page.forceActiveFocus()
            tryCompare(page, "activeFocus", true)
            const id = Sessions.activeId
            const field = address()
            const list = findChild(host(), "feriaAddressSuggestions")
            function begin(value) {
                keyClick(Qt.Key_F2)
                tryCompare(field, "activeFocus", true)
                compare(field.text, "> ")
                tryVerify(() => list.visible && list.count >= 12)
                field.text += value
                tryCompare(list, "count", 1)
            }
            begin("task memory")
            compare(list.model[0].command, "tasks")
            shot("command-search")
            keyClick(Qt.Key_Return)
            const panel = findChild(host(), "feriaTaskManager")
            tryCompare(panel, "opened", true)
            panel.close()
            tryCompare(panel, "visible", false)
            begin("mute tab")
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(page, "audioMuted", true)
            begin("something not recognized")
            verify(list.model[0].hint)
            keyClick(Qt.Key_Return)
            keyClick(Qt.Key_Return, Qt.AltModifier)
            compare(Sessions.browsers().length, 1)
            compare(Sessions.activeId, id)
            compare(String(page.url), FixtureUrl + "/quick")
            field.text = "> private tab"
            tryVerify(() => list.visible && !!list.itemAtIndex(0))
            mouseClick(list.itemAtIndex(0))
            tryVerify(() => host().newWebTab && deck.activeEntry.descriptor.privateBrowsing)
            const start = findChild(host(), "feriaStartAddress")
            const rows = findChild(host(), "feriaStartAddressSuggestions")
            tryCompare(start, "activeFocus", true)
            start.text = "> browsing history"
            tryCompare(rows, "count", 1)
            verify(rows.model[0].hint)
            start.text = "> groups"
            verify(rows.model[0].hint)
            start.text = "> appearance"
            tryCompare(rows, "count", 1)
            keyClick(Qt.Key_Return)
            tryCompare(menu(), "opened", true)
            compare(menu().section, "settings")
            compare(start.text, "")
        }
        function test_localCalculator() {
            const id = deck.openWebTab(false, true)
            tryVerify(() => host().newWebTab && Sessions.activeId === id)
            const field = findChild(host(), "feriaStartAddress")
            const rows = findChild(host(), "feriaStartAddressSuggestions")
            tryCompare(field, "activeFocus", true)
            for (const [text, expected] of [["4 + 10 * 2", "24"], ["(9 + 6) × 20%", "3"],
                    ["0.1 + 0.2", "0.3"], ["2e-3 ÷ -.5", "-0.004"], ["-7 - -12", "5"],
                    ["((23+4)*2)/3", "18"], ["10/0", ""], ["1+1(", ""], ["1 2", ""],
                    ["alert(1)", ""], ["2**9", ""], ["3+1/0", ""], ["(", ""], ["+".repeat(200), ""]]) {
                field.text = "= " + text
                tryCompare(rows, "count", 1)
                compare(rows.model[0].answer, expected, text)
            }
            field.text = "= page.navigate()"
            keyClick(Qt.Key_Return)
            keyClick(Qt.Key_Return, Qt.AltModifier)
            field.text = "= (29 + 3) * 4"
            shot("calculator")
            keyClick(Qt.Key_Return)
            compare(field.selectedText, "128")
            compare(Sessions.browsers().length, 1)
            compare(String(deck.activeBrowser.url), "about:blank")
            keyClick(Qt.Key_Escape)
            compare(field.text, "")
        }
        function test_standaloneBrowserAndPrivateProfile() {
            verify(findChild(world, "feriaOpenBrowser") !== null)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(world, "hostApp", "browser")
            const field = findChild(host(), "feriaStartAddress")
            tryVerify(() => field.visible && field.activeFocus, 10000)
            wait(300)
            shot("start")
            field.text = FixtureUrl + "/browser"
            keyClick(Qt.Key_Return)
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/browser", 10000)
            tryVerify(() => FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/browser"), 10000)
            verify(!deck.activeBrowser.observationEnabled)
            keyClick(Qt.Key_N, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => field.visible && field.activeFocus, 10000)
            compare(field.text, "")
            verify(deck.activeBrowser.profile.offTheRecord)
            field.text = FixtureUrl + "/private"
            keyClick(Qt.Key_Return)
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/private", 10000)
            deck.persistTabs()
            compare(FeriaAccount.browserTabs.length, 1)
            compare(FeriaAccount.browserTabs[0].providerId, "browser")
            compare(FeriaAccount.browserHistory.length, 1)
        }
        function test_closeAndReopen() {
            const a = open("/a")
            open("/private", true)
            const b = open("/b")
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", a, 10000)
            verify(!deck.entries[b])
            compare(deck.closedTabs.length, 1)
            keyClick(Qt.Key_T, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => deck.activeBrowser && String(deck.activeBrowser.url) === FixtureUrl + "/b"
                      && deck.activeBrowser.documentReady, 10000)
            tryCompare(deck, "closedTabs", [], 10000)
            verify(Sessions.activeId !== b)
            verify(!deck.activeBrowser.profile.offTheRecord)
        }
        function test_chooseRecentlyClosed() {
            const first = open("/first")
            const second = open("/second")
            const last = open("/last")
            verify(deck.closePage(first))
            tryVerify(() => !deck.entries[first])
            verify(deck.closePage(second))
            tryVerify(() => !deck.entries[second])
            compare(deck.recentlyClosed.length, 2)
            const older = deck.recentlyClosed[1].recordId
            const newer = deck.recentlyClosed[0].recordId
            const secret = open("/private", true)
            compare(deck.recentlyClosed.length, 0)
            compare(deck.restoreClosedTab(), "")
            compare(Sessions.activeId, secret)
            verify(deck.activate(last))
            tryCompare(world, "hostSessionId", last)
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            mouseClick(tool("feriaShowClosedTabs"))
            tryCompare(menu(), "showingClosed", true)
            const search = tool("feriaTabSearch")
            search.text = "first"
            tryCompare(tool("feriaBrowserTabsList"), "count", 1)
            waitForRendering(stage)
            shot("recently-closed")
            mouseClick(tool("feriaBrowserSwitch_" + older))
            tryVerify(() => deck.activeBrowser && String(deck.activeBrowser.url) === FixtureUrl + "/first"
                    && deck.activeBrowser.documentReady && !menu().visible, 15000)
            tryVerify(() => deck.recentlyClosed.length === 1)
            compare(deck.recentlyClosed[0].recordId, newer)
            menu().searchTabs()
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            mouseClick(tool("feriaShowClosedTabs"))
            waitForRendering(stage)
            mouseClick(tool("feriaBrowserClose_" + newer))
            tryVerify(() => !menu().showingClosed && !deck.recentlyClosed.length)
            menu().close()
            verify(deck.closePage(last))
            tryVerify(() => deck.recentlyClosed.length === 1)
            privacy().showData()
            tryCompare(privacy(), "opened", true)
            waitForRendering(stage)
            mouseClick(findChild(privacy().contentItem, "feriaPrivacyApply"))
            tryCompare(FeriaAccount, "browserHistory", [])
            compare(deck.recentlyClosed.length, 0)
            compare(deck.restoreClosedTab(), "")
        }
        function tabAction(id, name) {
            mouseMove(host(), 220, 3)
            tryVerify(() => host().toolbarShown)
            wait(180)
            const tab = findChild(host(), "feriaStripTab_" + id)
            verify(tab && tab.visible, name)
            waitForRendering(stage)
            mouseClick(tab, 41, tab.height / 2, Qt.RightButton)
            const context = findChild(host(), "feriaTabContext")
            verify(context)
            tryCompare(context, "opened", true)
            const action = findChild(context.contentItem, name)
            verify(action && action.visible && action.enabled, name)
            waitForRendering(stage)
            if (name === "feriaCloseDuplicates") shot("tab-context")
            mouseClick(action)
            tryCompare(context, "visible", false)
        }
        function showSavedGroups() {
            tryVerify(() => host() && host().browserShortcuts && menu().groupsAvailable)
            keyClick(Qt.Key_G, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(menu(), "opened", true)
            tryCompare(menu(), "section", "groups")
            waitForRendering(stage)
        }
        function showHistoryGroups(temporary) {
            const page = webPage("/chapter/one")
            const other = FixtureUrl.replace("127.0.0.1", "localhost")
            for (const url of [other + "/other", FixtureUrl + "/chapter/two"]) {
                const generation = page.navigationGeneration
                page.url = url
                tryVerify(() => page.navigationGeneration > generation && page.documentReady
                    && !page.loading && !page.replacementLoadPending && String(page.url) === url, 15000)
            }
            if (temporary) webPage("/secret/chapter", true)
            tryVerify(() => FeriaAccount.browserHistory.length === 3)
            tryVerify(() => host().browserShortcuts)
            keyClick(Qt.Key_H, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            tryCompare(menu(), "section", "history")
            waitForRendering(stage)
            const list = tool("feriaBrowserHistoryList")
            compare(list.count, 3)
            compare(list.model[1].url, other + "/other")
            mouseClick(tool("feriaHistoryBySite"))
            tryVerify(() => list.model[1].url === FixtureUrl + "/chapter/one")
            compare(list.model[0].url, FixtureUrl + "/chapter/two")
            compare(list.model[2].url, other + "/other")
            compare(FeriaAccount.browserHistory[1].url, other + "/other")
            waitForRendering(stage)
            return list
        }
        function test_historyBySite() {
            const list = showHistoryGroups(false)
            const views = FeriaBrowserPolicy.runtimeViewCount
            const label = FixtureUrl.slice("http://".length)
            verify(tool("feriaHistoryHeading_0").text.includes(label))
            verify(tool("feriaHistoryHeading_2").text.includes("localhost"))
            shot("history-by-site")
            const search = tool("feriaBrowserHistorySearch")
            search.text = "chapter"
            tryCompare(list, "count", 2)
            waitForRendering(stage)
            mouseClick(tool("feriaOpenHistorySite_0"))
            tryCompare(menu(), "visible", false)
            tryCompare(deck, "unopenedTabCount", 1)
            const group = Sessions.browsers().filter(row => row.target.tabGroup === label)
            compare(group.length, 2)
            compare(group[0].target.url, FixtureUrl + "/chapter/two")
            compare(group[1].target.url, FixtureUrl + "/chapter/one")
            compare(Sessions.activeId, group[0].id)
            compare(deck.entries[group[1].id].browser, null)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", views + 1)
        }
        function test_historySelectionGroup() {
            const list = showHistoryGroups(false)
            mouseClick(tool("feriaHistoryBySite"))
            tryVerify(() => list.model[1].url.endsWith("/other"))
            waitForRendering(stage)
            mouseClick(tool("feriaSelectVisit_1"))
            mouseClick(tool("feriaSelectVisit_0"))
            resize(600, 520)
            shot("history-selection")
            const command = tool("feriaOpenHistorySelection")
            compare(command.text, "Open 2 as group")
            mouseClick(command)
            tryCompare(menu(), "visible", false)
            tryCompare(deck, "unopenedTabCount", 1)
            const group = Sessions.browsers().filter(row => row.target.tabGroup === "History")
            compare(group.length, 2)
            verify(group[0].target.url.endsWith("/other"))
            compare(group[1].target.url, FixtureUrl + "/chapter/two")
        }
        function test_historyPrivateGroup() {
            const list = showHistoryGroups(true)
            verify(!list.model.some(page => page.url.includes("secret")))
            verify(!findChild(menu().contentItem, "feriaOpenHistorySite_0").visible)
            mouseClick(tool("feriaSelectAllVisits"))
            verify(!findChild(menu().contentItem, "feriaOpenHistorySelection").visible)
            compare(Sessions.browsers().length, 2)
            compare(deck.unopenedTabCount, 0)
        }
        function test_recentCycle() {
            const one = webPage("/first").accountSessionId
            const two = webPage("/second").accountSessionId
            const three = webPage("/third").accountSessionId
            deck.openWebTab(true, false, FixtureUrl + "/private")
            deck.openWebTab(false, false, FixtureUrl + "/different", "Other")
            tryCompare(Sessions, "activeId", three)
            tryVerify(() => host().browserShortcuts)
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            const input = tool("feriaFindSetting")
            input.text = "cycle tabs"
            waitForRendering(stage)
            keyClick(Qt.Key_Return)
            const cycle = tool("feriaRecentTabCycle")
            tryCompare(cycle, "activeFocus", true)
            verify(!cycle.checked)
            keyClick(Qt.Key_Space)
            tryVerify(() => FeriaAccount.browserPreferences.recentTabCycle === true)
            menu().close()
            tryVerify(() => host().browserShortcuts)
            deck.activeBrowser.forceActiveFocus()
            const chooser = findChild(host(), "feriaRecentTabs")
            const list = findChild(chooser.contentItem, "feriaRecentTabList")
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(chooser, "opened", true)
            compare(list.count, 3)
            compare(list.currentIndex, 1)
            compare(chooser.ids, [three, two, one])
            compare(Sessions.activeId, three)
            // The tab can finish loading while the shortcut is still held.
            compare(js(deck.entries[one].browser, "document.title = 'Later edition'"), "Later edition")
            tryVerify(() => list.itemAtIndex(2)?.title === "Later edition")
            compare(list.currentIndex, 1)
            shot("tab-cycler")
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(list, "currentIndex", 2)
            keyPress(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(list, "currentIndex", 1)
            compare(Sessions.activeId, three)
            keyRelease(Qt.Key_Control)
            tryCompare(chooser, "visible", false)
            tryCompare(Sessions, "activeId", two)
            compare(chooser.ids.length, 0)
            tryVerify(() => deck.activeBrowser.activeFocus)
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", three)
            keyClick(Qt.Key_PageDown, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", one)
            verify(!chooser.visible)
        }
        function test_recentCycleClickAndClose() {
            verify(FeriaAccount.setBrowserPreference("recentTabCycle", true))
            const first = webPage("/first").accountSessionId
            const second = webPage("/second").accountSessionId
            const third = webPage("/third").accountSessionId
            const chooser = findChild(host(), "feriaRecentTabs")
            const list = findChild(chooser.contentItem, "feriaRecentTabList")
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(chooser, "opened", true)
            compare(chooser.ids, [third, second, first])
            tryVerify(() => !!list.itemAtIndex(2))
            mouseClick(list.itemAtIndex(2))
            keyRelease(Qt.Key_Control)
            tryCompare(Sessions, "activeId", first)
            tryVerify(() => deck.activeBrowser.activeFocus)
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(chooser, "opened", true)
            compare(chooser.ids[list.currentIndex], third)
            verify(deck.closePage(third))
            tryCompare(chooser, "visible", false)
            keyRelease(Qt.Key_Control)
            compare(Sessions.activeId, first)
            verify(!!deck.entries[second])
        }
        function test_recentCycleCancel() {
            verify(FeriaAccount.setBrowserPreference("recentTabCycle", true))
            const first = webPage("/source").accountSessionId
            const group = [ {url:FixtureUrl+"/new"}, {url:FixtureUrl+"/later"} ]
            verify(deck.openPageGroup("New group", group, FeriaAccount.browserGeneration))
            tryCompare(deck, "unopenedTabCount", 1)
            tryVerify(() => deck.activeBrowser.documentReady && !deck.activeBrowser.loading && host().browserShortcuts)
            const active = Sessions.activeId
            const chooser = findChild(host(), "feriaRecentTabs")
            const list = findChild(chooser.contentItem, "feriaRecentTabList")
            keyPress(Qt.Key_Tab, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(chooser, "opened", true)
            compare(list.currentIndex, 2)
            const deferred = chooser.ids[2]
            compare(deck.entries[deferred].browser, null)
            keyClick(Qt.Key_Escape)
            keyRelease(Qt.Key_Control)
            tryCompare(chooser, "visible", false)
            compare(Sessions.activeId, active)
            compare(chooser.ids.length, 0)
            compare(deck.entries[deferred].browser, null)
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(chooser, "opened", true)
            verify(deck.activate(first))
            tryCompare(chooser, "visible", false)
            keyRelease(Qt.Key_Control)
            compare(Sessions.activeId, first)
            compare(deck.unopenedTabCount, 1)
        }
        function test_recentCycleWindow() {
            verify(FeriaAccount.setBrowserPreference("recentTabCycle", true))
            const desk = detachedPage("/separate", false)
            const primary = Sessions.activeId
            const first = desk.sessionId
            const two = deck.openWebTab(false, true, FixtureUrl + "/other", "", desk)
            const three = deck.openWebTab(false, true, FixtureUrl + "/morning", "", desk)
            tryCompare(desk, "sessionId", three)
            tryVerify(() => desk.active && desk.page.documentReady && !desk.page.loading)
            const chooser = findChild(desk.tabStrip, "feriaRecentTabs")
            verify(!!chooser)
            const list = findChild(chooser.contentItem, "feriaRecentTabList")
            tryCompare(desk.page, "activeFocus", true)
            keyPress(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(chooser, "opened", true)
            compare(chooser.ids, [three, two, first])
            const previous = chooser.ids[1]
            compare(list.count, 3)
            verify(chooser.ids.includes(first) && chooser.ids.includes(two) && chooser.ids.includes(three))
            compare(Sessions.activeId, primary)
            // Updating recency must not redirect this key release.
            verify(Sessions.noteDesktopTabUse(Sessions.browserIdentity(first)))
            compare(chooser.ids, [three, two, first])
            compare(list.currentIndex, 1)
            keyRelease(Qt.Key_Control)
            tryCompare(desk, "sessionId", previous)
            tryCompare(desk.page, "activeFocus", true)
            compare(Sessions.activeId, primary)
            keyClick(Qt.Key_PageUp, Qt.ControlModifier)
            tryCompare(desk, "sessionId", first)
            compare(Sessions.activeId, primary)
        }
        function test_editSavedGroupPages() {
            const live = webPage("/unrelated")
            const generation = FeriaAccount.browserGeneration
            const rows = [
                {providerId:"browser", title:"Article", url:FixtureUrl + "/article"},
                {providerId:"browser", title:"Another copy", url:FixtureUrl + "/article"},
                {providerId:"browser", title:"Index", url:FixtureUrl + "/index", tabGroupColor:4}]
            const result = FeriaAccount.saveBrowserGroup(generation, "", "Study", rows)
            verify(result.ok && result.saved === 3)
            verify(FeriaAccount.setBrowserPreference("browserStartup", "group:" + result.id))
            resize(760, 540)
            showSavedGroups()
            function button(name) { return findChild(menu().contentItem, "feriaSavedPage" + name) }
            function edit() {
                waitForRendering(stage)
                mouseClick(tool("feriaEditGroup_0"))
                tryVerify(() => button("List")?.visible && button("List").count === 3)
                waitForRendering(stage)
            }
            edit()
            verify(!button("Up_0").enabled && !button("Down_2").enabled)
            mouseClick(button("Down_0"))
            tryCompare(button("List").itemAtIndex(0).page, "title", "Another copy")
            shot("saved-edit-small")
            mouseClick(button("Remove_0"))
            tryCompare(button("List"), "count", 2)
            mouseClick(button("Remove_0"))
            tryCompare(button("List"), "count", 1)
            verify(!button("Remove_0").enabled)
            mouseClick(tool("feriaCancelGroupEdit"))
            compare(FeriaAccount.savedBrowserGroups[0].tabs.length, 3)
            edit()
            mouseClick(button("Remove_0"))
            tryCompare(button("List"), "count", 2)
            waitForRendering(stage)
            mouseClick(button("Up_1"))
            tryVerify(() => button("List").itemAtIndex(0).page.title === "Index")
            mouseClick(tool("feriaSaveBrowserGroup"))
            tryVerify(() => !button("List").visible)
            const saved = FeriaAccount.savedBrowserGroups[0]
            compare(saved.id, result.id)
            compare(saved.tabs.map(t => t.title).join(","), "Index,Another copy")
            compare(saved.tabs[0].tabGroupColor, 4)
            compare(FeriaAccount.browserPreferences.browserStartup, "group:" + result.id)
            compare(deck.activeBrowser, live)
            compare(String(live.url), FixtureUrl + "/unrelated")
            resize(1280, 720)
            waitForRendering(stage)
            mouseClick(tool("feriaEditGroup_0"))
            tryVerify(() => button("List").visible)
            shot("saved-edit")
            verify(FeriaAccount.saveBrowserGroup(generation, result.id, "Other window", rows).ok)
            tryVerify(() => !findChild(menu().contentItem, "feriaSaveBrowserGroup").enabled)
            verify(!findChild(menu().contentItem, "feriaUpdateSavedGroup").enabled)
            keyClick(Qt.Key_Return)
            compare(FeriaAccount.savedBrowserGroups[0].name, "Other window")
        }
        function test_saveAndOpenGroups() {
            const a = deck.openWebTab(false, true, FixtureUrl + "/one")
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            const b = deck.openWebTab(false, true, FixtureUrl + "/two")
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            deck.openWebTab(true, false, FixtureUrl + "/sensitive")
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 3)
            verify(Sessions.groupBrowserTabs([a, b], "Source pages", 5))
            showSavedGroups()
            const field = tool("feriaSavedGroupName")
            field.text = "Research"
            mouseClick(tool("feriaSaveBrowserGroup"))
            tryCompare(tool("feriaSavedGroupList"), "count", 1)
            compare(FeriaAccount.savedBrowserGroups[0].tabs.length, 2)
            verify(FeriaAccount.savedBrowserGroups[0].tabs.every(row => row.tabGroupColor === 5))
            verify(!JSON.stringify(FeriaAccount.savedBrowserGroups).includes("sensitive"))
            waitForRendering(stage)
            mouseClick(tool("feriaEditGroup_0"))
            tryCompare(field, "text", "Research")
            field.text = "Evening reading"
            keyClick(Qt.Key_Return)
            tryVerify(() => FeriaAccount.savedBrowserGroups[0].name === "Evening reading")
            waitForRendering(stage)
            mouseClick(tool("feriaViewGroup_0"))
            tryVerify(() => findChild(menu().contentItem, "feriaOpenGroupPage_1")?.visible === true)
            shot("saved-groups")
            resize(760, 540)
            shot("groups-compact")
            mouseClick(tool("feriaOpenGroup_0"))
            tryCompare(menu(), "visible", false)
            tryCompare(deck, "unopenedTabCount", 1, 10000)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 4)
            const grouped = () => Sessions.browsers().filter(row => row.target.tabGroup === "Evening reading")
            compare(grouped().length, 2)
            verify(grouped().every(row => row.target.tabGroupColor === 5))
            const first = grouped()[0].id
            const later = grouped()[1].id
            compare(Sessions.activeId, first)
            compare(deck.entries[later].browser, null)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            showSavedGroups()
            mouseClick(tool("feriaOpenGroup_0"))
            tryCompare(menu(), "visible", false)
            compare(grouped().length, 2)
            verify(deck.activate(later))
            tryCompare(deck, "unopenedTabCount", 0)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 5)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            compare(String(deck.activeBrowser.url), grouped()[1].target.url)
            verify(Sessions.organizeBrowser(first, true, "Evening reading"))
            verify(deck.closeQueue.closeGroup("Evening reading"))
            tryVerify(() => !deck.closeQueue.busy && !deck.entries[later], 10000)
            compare(grouped().length, 1)
            verify(!!deck.entries[first] && !!deck.entries[a] && !!deck.entries[b])
            verify(deck.activate(a))
            showSavedGroups()
            mouseClick(tool("feriaRemoveGroup_0"))
            compare(FeriaAccount.savedBrowserGroups.length, 1)
            waitForRendering(stage)
            mouseClick(tool("feriaRemoveGroup_0"))
            tryCompare(tool("feriaSavedGroupList"), "count", 0)
            compare(grouped().length, 1)
        }
        function test_deferredTabsAndBatchClose() {
            const base = deck.openWebTab(false, true, FixtureUrl + "/other")
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            const rows = []
            for (let i = 0; i < 8; ++i) rows.push({url: FixtureUrl + "/topic" + i, title: "Topic " + i})
            const generation = FeriaAccount.browserGeneration
            verify(!deck.openPageGroup("Research", rows, generation + 1))
            verify(deck.openPageGroup("Research", rows, generation))
            tryCompare(deck, "unopenedTabCount", 7)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 2)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 20000)
            verify(!FeriaAccount.browserHistory.some(row => row.url.endsWith("/topic6")))
            const members = Sessions.browsers().filter(row => row.target.tabGroup === "Research")
            compare(members.length, 8)
            resize(860, 470)
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            const strip = findChild(host(), "feriaTabStrip")
            tryCompare(strip, "sideTabs", true)
            tryCompare(findChild(strip, "feriaVerticalTabScroll"), "visible", true)
            strip.positionViewAtEnd()
            waitForRendering(stage)
            verify(strip.contentY > 0)
            compare(deck.unopenedTabCount, 7)
            shot("vertical-overflow")
            verify(deck.closePage(members[6].id))
            tryCompare(deck, "unopenedTabCount", 6)
            verify(deck.closeQueue.closeGroup("Research"))
            tryVerify(() => !deck.closeQueue.busy && Sessions.browsers().length === 1, 15000)
            compare(Sessions.activeId, base)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1)
            compare(deck.unopenedTabCount, 0)
            verify(!FeriaAccount.browserHistory.some(row => row.url.endsWith("/topic6")))
            const p = deck.openWebTab(true, true)
            tryCompare(Sessions, "activeId", p)
            verify(!menu().groupsAvailable)
            verify(!deck.openPageGroup("Research", rows, generation))
        }
        function stripList() { return findChild(host(), "feriaTabStrip") }
        function pickTab(id, modifiers) {
            const tab = findChild(host(), "feriaStripTab_" + id)
            tryVerify(() => tab && tab.visible && tab.width >= 48)
            waitForRendering(stage)
            mouseClick(tab, Math.min(82, tab.width / 2), tab.height / 2, Qt.LeftButton, modifiers)
        }
        function actionPanel() { return findChild(host(), "feriaTabSelection") }
        function showSelection() {
            const action = findChild(host(), "feriaSelectionActions")
            tryCompare(action, "visible", true)
            waitForRendering(stage)
            mouseClick(action)
            tryCompare(actionPanel(), "opened", true)
            waitForRendering(stage)
        }
        function pickedTool(name) {
            const item = findChild(actionPanel().contentItem, "feria" + name)
            verify(item && item.visible && item.enabled, name)
            return item
        }
        function test_selectMultipleTabs() {
            const first = webPage("/first")
            const a = Sessions.activeId
            const second = webPage("/middle")
            const b = Sessions.activeId
            const secret = webPage("/secret", true)
            const p = Sessions.activeId
            const third = webPage("/third")
            const c = Sessions.activeId
            const strip = stripList()
            const panel = actionPanel()
            compare(strip.count, 3)
            pickTab(a, Qt.ControlModifier)
            tryCompare(strip, "selectionCount", 2)
            compare(Sessions.activeId, c)
            compare(panel.rows.map(row => row.id), [a,c])
            shot("tab-selection")
            showSelection()
            const name = pickedTool("SelectionName")
            name.text = "Research"
            mouseClick(pickedTool("ChooseColor_1"))
            compare(panel.groupColor, 2)
            shot("tab-actions")
            const revision = Sessions.revision
            mouseClick(pickedTool("GroupSelection"))
            tryCompare(panel, "visible", false)
            verify(Sessions.revision > revision)
            compare(strip.selectionCount, 0)
            compare(Sessions.get(a).target.tabGroup, "Research")
            compare(Sessions.get(c).target.tabGroupColor, 2)
            verify(!Sessions.get(p).target.tabGroup && !Sessions.get(b).target.tabGroup)
            tryCompare(findChild(host(), "feriaTabColor_" + a), "visible", true)
            deck.persistTabs()
            compare(FeriaAccount.browserTabs.filter(row => row.tabGroupColor === 2).length, 2)
            tabAction(a, "feriaTabSelectionMenu")
            tryCompare(panel, "opened", true)
            compare(panel.rows.length, 1)
            mouseClick(pickedTool("SelectTabGroup"))
            tryCompare(strip, "selectionCount", 2)
            compare(name.text, "Research")
            mouseClick(pickedTool("BookmarkSelection"))
            tryCompare(panel, "visible", false)
            compare(FeriaAccount.browserBookmarks.filter(row => row.folder === "Research").length, 2)
            verify(!JSON.stringify(FeriaAccount.browserBookmarks).includes("secret"))
            pickTab(a, Qt.ShiftModifier)
            tryCompare(strip, "selectionCount", 3)
            compare(Sessions.activeId, c)
            pickTab(b, Qt.ControlModifier)
            tryCompare(strip, "selectionCount", 2)
            showSelection()
            mouseClick(pickedTool("MuteSelection"))
            tryCompare(panel, "visible", false)
            verify(first.audioMuted && third.audioMuted && !second.audioMuted && !secret.audioMuted)
            pickTab(a, Qt.ControlModifier)
            showSelection()
            mouseClick(pickedTool("PinSelection"))
            tryCompare(panel, "visible", false)
            verify(Sessions.get(a).target.pinned && Sessions.get(c).target.pinned)
            compare(Sessions.get(c).target.tabGroupColor, 2)
            compare(Sessions.activeId, c)
            pickTab(a, Qt.ControlModifier)
            showSelection()
            verify(!findChild(panel.contentItem, "feriaCloseSelection").enabled)
            mouseClick(pickedTool("PinSelection"))
            tryCompare(panel, "visible", false)
            pickTab(a, Qt.ControlModifier)
            keyClick(Qt.Key_Escape)
            tryCompare(strip, "selectionCount", 0)
            compare(Sessions.activeId, c)
            pickTab(a, Qt.ShiftModifier)
            tryCompare(strip, "selectionCount", 3)
            verify(deck.activate(p))
            tryCompare(strip, "selectionCount", 0)
            compare(strip.count, 1)
            verify(!panel.visible)
            const privateTwo = webPage("/secret-2", true)
            const two = Sessions.activeId
            pickTab(p, Qt.ControlModifier)
            showSelection()
            verify(!findChild(panel.contentItem, "feriaBookmarkSelection").visible)
            compare(panel.rows.map(row => row.id), [p,two])
            mouseClick(pickedTool("CloseSelection"))
            tryVerify(() => !deck.closeQueue.busy && !deck.entries[p] && !deck.entries[two], 15000)
            tryVerify(() => host().newWebTab && deck.activeBrowser.profile.offTheRecord)
            compare(strip.count, 1)
            compare(Sessions.browsers().length, 4)
            compare(FeriaAccount.browserBookmarks.length, 2)
        }
        function test_groupAllBySite() {
            webPage("/first-page")
            const a = Sessions.activeId
            const b = deck.openWebTab(false, true, FixtureUrl + "/another")
            const manual = deck.openWebTab(false, true, FixtureUrl + "/manual")
            verify(Sessions.organizeBrowser(manual, false, "Manual"))
            const pin = deck.openWebTab(false, true, FixtureUrl + "/pinned")
            verify(Sessions.organizeBrowser(pin, true, ""))
            const other = deck.openWebTab(false, true, FixtureUrl.replace("127.0.0.1", "localhost") + "/other")
            tryCompare(Sessions, "activeId", other)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            const page = deck.activeBrowser
            const order = Sessions.browsers().map(row => row.id)
            resize(640, 480)
            const panel = actionPanel()
            panel.openFor(a)
            tryCompare(panel, "opened", true)
            compare(panel.rows.length, 1)
            const group = pickedTool("GroupTabsBySite")
            waitForRendering(stage)
            verify(group.mapToItem(stage, group.width, 0).x <= stage.width)
            shot("group-site-small")
            group.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryCompare(panel, "visible", false)
            compare(Sessions.get(a).target.tabGroup, "127.0.0.1")
            compare(Sessions.get(b).target.tabGroup, "127.0.0.1")
            compare(Sessions.get(manual).target.tabGroup, "Manual")
            verify(!Sessions.get(pin).target.tabGroup)
            verify(!Sessions.get(other).target.tabGroup)
            compare(Sessions.browsers().map(row => row.id), order)
            compare(Sessions.activeId, other)
            compare(deck.activeBrowser, page)
        }
        function test_selectBySiteAndKeyboard() {
            const first = webPage("/first")
            const a = Sessions.activeId
            const second = webPage("/second")
            const b = Sessions.activeId
            verify(Sessions.organizeBrowser(b, true, ""))
            const other = deck.openWebTab(false, true, FixtureUrl.replace("127.0.0.1", "localhost") + "/other")
            tryCompare(Sessions, "activeId", other)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            resize(720, 480)
            const tab = findChild(host(), "feriaStripTab_" + a)
            tab.forceActiveFocus()
            tryCompare(tab, "activeFocus", true)
            keyClick(Qt.Key_Space, Qt.ControlModifier)
            tryCompare(stripList(), "selectionCount", 2)
            compare(Sessions.activeId, other)
            showSelection()
            mouseClick(pickedTool("SelectSiteTabs"))
            const panel = actionPanel()
            tryVerify(() => panel.rows.length === 2 && panel.rows.every(row => row.id === a || row.id === b))
            compare(panel.closable, 1)
            shot("tab-actions-small")
            mouseClick(pickedTool("CloseSelection"))
            tryVerify(() => !deck.closeQueue.busy && !deck.entries[a], 15000)
            compare(Sessions.activeId, other)
            verify(deck.entries[b]?.browser === second)
            verify(Sessions.get(b).target.pinned)
            verify(deck.entries[other])
        }
        function test_selectAndCloseVertical() {
            const initial = webPage("/one")
            const a = Sessions.activeId
            webPage("/two")
            const b = Sessions.activeId
            webPage("/three")
            const c = Sessions.activeId
            const strip = stripList()
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(strip, "orientation", ListView.Vertical)
            tryVerify(() => Math.abs(js(deck.activeBrowser, "innerHeight") - deck.height) < 2)
            pickTab(a, Qt.ControlModifier)
            tryCompare(strip, "selectionCount", 2)
            shot("vertical-selection")
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => !deck.closeQueue.busy && !deck.entries[a] && !deck.entries[c], 15000)
            compare(Sessions.activeId, b)
            compare(strip.count, 1)
            verify(!actionPanel().visible)
        }
        function test_selectTabsStopsAtStay() {
            const keep = webPage("/keep")
            const a = Sessions.activeId
            webPage("/earlier")
            const b = Sessions.activeId
            const guarded = webPage("/hosting")
            const c = Sessions.activeId
            const pos = js(guarded, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(guarded)
            mouseClick(guarded, pos[0], pos[1])
            tryVerify(() => js(guarded, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            webPage("/last")
            const d = Sessions.activeId
            pickTab(b, Qt.ShiftModifier)
            tryCompare(stripList(), "selectionCount", 3)
            showSelection()
            mouseClick(pickedTool("CloseSelection"))
            tryVerify(() => !deck.entries[d] && !!deck.entries[c].closeConsent, 15000)
            verify(!deck.entries[b].closePending)
            const consent = deck.entries[c].closeConsent
            verify(deck.answerClose(c, consent.attempt, false))
            tryCompare(deck.closeQueue, "busy", false)
            tryVerify(() => !!deck.entries[c] && !deck.entries[c].closePending)
            verify(deck.entries[b] && !deck.entries[b].closePending)
            compare(Sessions.activeId, a)
            compare(deck.recentlyClosed.length, 1)
        }
        function test_keyboardMenuTargets() {
            const page = webPage("/context-targets")
            const first = Sessions.activeId
            const other = webPage("/other-page")
            verify(FeriaAccount.setBrowserBookmark(FixtureUrl + "/mark", "A bookmark", true))
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.ShiftModifier)
            const bar = findChild(host(), "feriaBookmarksBar")
            tryCompare(bar, "shown", true)
            tryCompare(bar, "visible", true)
            tryCompare(findChild(host(), "feriaAppBar"), "y", 0)
            function request(item, keys) {
                item.forceActiveFocus()
                tryCompare(item, "activeFocus", true)
                keyClick(keys[0], keys[1])
            }
            for (const keys of [[Qt.Key_Menu, Qt.NoModifier], [Qt.Key_F10, Qt.ShiftModifier]]) {
                const tab = findChild(host(), "feriaStripTab_" + first)
                const tabMenu = findChild(host(), "feriaTabContext")
                request(tab, keys)
                tryCompare(tabMenu, "opened", true)
                compare(tabMenu.targetId, first)
                keyClick(Qt.Key_Escape)
                tryCompare(tabMenu, "visible", false)
                const button = findChild(host(), "feriaCurrentAddress")
                request(button, keys)
                const editMenu = findChild(host(), "feriaAddressMenu")
                tryCompare(editMenu, "opened", true)
                keyClick(Qt.Key_Escape)
                tryCompare(editMenu, "visible", false)
                const edit = address()
                if (!edit.visible) keyClick(Qt.Key_L, Qt.ControlModifier)
                tryCompare(edit, "visible", true)
                request(edit, keys)
                tryCompare(editMenu, "opened", true)
                keyClick(Qt.Key_Escape)
                tryCompare(editMenu, "visible", false)
                mouseClick(edit, 35, edit.height / 2, Qt.RightButton)
                tryCompare(editMenu, "opened", true)
                keyClick(Qt.Key_Escape)
                tryCompare(editMenu, "visible", false)
                if (edit.visible) keyClick(Qt.Key_Escape)
                tryCompare(edit, "visible", false)
                request(findChild(bar, "feriaBookmarkBar_0"), keys)
                tryCompare(menu(), "opened", true)
                tryCompare(menu(), "editingUrl", FixtureUrl + "/mark")
                menu().close()
                tryCompare(menu(), "visible", false)
                verify(deck.activeBrowser === other && !host().optionsOpen)
            }
            other.forceActiveFocus()
            tryCompare(other, "activeFocus", true)
            keyClick(Qt.Key_Menu)
            tryCompare(host(), "optionsOpen", true)
            keyClick(Qt.Key_F10)
            tryCompare(host(), "optionsOpen", false)
            verify(deck.entries[first].browser === page)
        }
        function test_tabContextAndCloseQueue() {
            const pinned = open("/left")
            const keep = open("/book")
            tabAction(pinned, "feriaTabPinMenu")
            tryVerify(() => !!Sessions.get(pinned).target.pinned)
            const secret = open("/book", true)
            const repeat = open("/book")
            const last = open("/last")
            tabAction(keep, "feriaCloseDuplicates")
            tryVerify(() => !deck.entries[repeat] && !deck.closeQueue.busy, 10000)
            compare(Sessions.activeId, last)
            verify(deck.entries[secret] && deck.entries[pinned])
            tabAction(keep, "feriaTabNewRight")
            tryCompare(host(), "newWebTab", true)
            const fresh = Sessions.activeId
            compare(Sessions.browsers().filter(row => !row.target.privateBrowsing).map(row => row.id),
                    [pinned, keep, fresh, last])
            tabAction(keep, "feriaCloseRight")
            tryVerify(() => !deck.entries[fresh] && !deck.entries[last] && !deck.closeQueue.busy, 15000)
            compare(Sessions.activeId, keep)
            verify(deck.entries[pinned] && deck.entries[secret])
            // The two provider pages and the blank browser tab have
            // independent per-provider undo stacks.
            compare(deck.recentlyClosed.length, 2)
            compare(Sessions.closedBrowserRecords("browser").length, 1)
            compare(Sessions.closedBrowserRecords("browser")[0].descriptor.url, "about:blank")
        }
        function test_batchCloseStopsAtStay() {
            const keep = open("/keep")
            const earlier = open("/still-open")
            const guarded = open("/hosting")
            const page = deck.activeBrowser
            const point = js(page, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(page)
            mouseClick(page, point[0], point[1])
            tryVerify(() => js(page, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            const last = open("/last")
            verify(deck.closeQueue.start(keep, "others"))
            tryVerify(() => !deck.entries[last] && !!deck.entries[guarded].closeConsent, 10000)
            verify(!deck.closeQueue.start(keep, "others"))
            verify(deck.entries[earlier] && !deck.entries[earlier].closePending)
            const consent = deck.entries[guarded].closeConsent
            verify(deck.answerClose(guarded, consent.attempt, false))
            tryCompare(deck.closeQueue, "busy", false)
            wait(200)
            verify(deck.entries[guarded] && deck.entries[earlier] && !deck.entries[earlier].closePending)
            compare(Sessions.activeId, keep)
            compare(deck.recentlyClosed.length, 1)
        }
        function workspaceDialog() { return findChild(host(), "feriaWorkspaceDialog") }
        function workspaceAction(name) {
            const dialog = workspaceDialog()
            tryCompare(dialog, "opened", true)
            const item = findChild(dialog.contentItem, "feria" + name)
            tryVerify(() => item && item.visible && item.enabled && item.width > 0, 5000, name)
            waitForRendering(stage)
            return item
        }
        function workspaces() {
            tryCompare(host(), "browserShortcuts", true)
            keyClick(Qt.Key_W, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(workspaceDialog(), "opened", true)
            waitForRendering(stage)
            return workspaceDialog()
        }
        function test_liveWorkspaces() {
            const home = webPage("/journal")
            const a = Sessions.activeId
            const firstIdentity = Sessions.browserIdentity(a)
            compare(js(home, "window.unsaved = 671"), 671)
            let panel = workspaces()
            compare(panel.spaces.length, 1)
            const field = workspaceAction("WorkspaceName")
            field.text = "Main"
            verify(!panel.canSubmit && panel.duplicate)
            field.text = "Night reading"
            verify(panel.canSubmit)
            field.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(panel, "visible", false)
            tryCompare(deck, "activeWorkspace", "Night reading")
            const blank = Sessions.activeId
            verify(blank && blank !== a)
            tryCompare(host(), "newWebTab", true)
            tryCompare(stripList(), "count", 1)
            const second = webPage("/reading")
            const b = Sessions.activeId
            tryCompare(stripList(), "count", 2)
            verify(!deck.splitView.partner(a))
            compare(Sessions.get(b).target.workspace, "Night reading")
            compare(js(second, "window.unsaved = 181"), 181)
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", blank)
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", b)
            const trigger = findChild(host(), "feriaWorkspaceSwitch")
            tryCompare(trigger, "text", "Night reading")
            waitForRendering(stage)
            mouseClick(trigger)
            const main = workspaceAction("Workspace_0")
            compare(panel.spaces[0].latest, a)
            compare(panel.spaces[1].latest, b)
            shot("workspaces")
            mouseClick(main)
            tryCompare(deck, "activeBrowser", home)
            tryCompare(stripList(), "count", 1)
            compare(Sessions.browserIdentity(a), firstIdentity)
            compare(js(home, "window.unsaved"), 671)
            panel = workspaces()
            const list = workspaceAction("WorkspaceList")
            tryCompare(list, "activeFocus", true)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(deck, "activeBrowser", second)
            compare(js(second, "window.unsaved"), 181)
            panel = workspaces()
            mouseClick(workspaceAction("RenameWorkspace"))
            tryCompare(panel, "renaming", true)
            field.text = "  Long   reads "
            mouseClick(workspaceAction("CreateWorkspace"))
            tryCompare(deck, "activeWorkspace", "Long reads")
            compare(Sessions.get(blank).target.workspace, "Long reads")
            compare(deck.entries[b].browser, second)
            compare(js(second, "window.unsaved"), 181)
            verify(deck.closePage(b))
            tryCompare(Sessions, "activeId", blank, 10000)
            verify(deck.restoreClosedTab())
            tryVerify(() => deck.activeBrowser?.documentReady && String(deck.activeBrowser.url).endsWith("/reading"), 15000)
            compare(deck.activeWorkspace, "Long reads")
            deck.persistTabs()
            verify(FeriaAccount.browserTabs.some(row => row.workspace === "Long reads" && row.url.endsWith("/reading")))
        }
        function test_moveTabsIntoWorkspace() {
            const home = webPage("/main")
            const a = Sessions.activeId
            const left = webPage("/left-side")
            const b = Sessions.activeId
            const right = webPage("/right-side")
            const c = Sessions.activeId
            const identity = Sessions.browserIdentity(c)
            verify(Sessions.groupBrowserTabs([b,c], "Notes", 4))
            compare(js(right, "window.unsaved = 92"), 92)
            pickTab(b, Qt.ControlModifier)
            tryCompare(stripList(), "selectionCount", 2)
            showSelection()
            mouseClick(pickedTool("WorkspaceSelection"))
            const field = workspaceAction("WorkspaceName")
            compare(workspaceDialog().targets.length, 2)
            field.text = "Research"
            shot("workspace-move")
            mouseClick(workspaceAction("CreateWorkspace"))
            tryCompare(deck, "activeWorkspace", "Research")
            tryCompare(stripList(), "count", 2)
            compare(Sessions.browserIdentity(c), identity)
            compare(Sessions.get(b).target.tabGroupColor, 4)
            compare(Sessions.get(c).target.tabGroup, "Notes")
            compare(js(right, "window.unsaved"), 92)
            verify(deck.splitView.start(b))
            tryCompare(deck.splitView, "showing", true)
            tabAction(b, "feriaWorkspaceTab")
            mouseClick(workspaceAction("Workspace_0"))
            tryCompare(deck.splitView, "pair", null)
            tryCompare(stripList(), "count", 1)
            compare(Sessions.activeId, c)
            compare(Sessions.get(b).target.workspace || "", "")
            compare(deck.entries[b].browser, left)
            const duplicate = deck.duplicateTab(c)
            verify(!!duplicate)
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            compare(Sessions.get(duplicate).target.workspace, "Research")
            tabAction(c, "feriaCloseOthers")
            tryVerify(() => !deck.entries[duplicate] && !deck.closeQueue.busy, 15000)
            compare(deck.entries[b].browser, left)
            compare(deck.entries[a].browser, home)
            compare(Sessions.activeId, c)
            resize(660, 480)
            const panel = workspaces()
            shot("workspaces-compact")
            mouseClick(workspaceAction("MergeWorkspace"))
            tryCompare(panel, "merging", true)
            compare(deck.activeWorkspace, "Research")
            mouseClick(workspaceAction("ConfirmMerge"))
            tryCompare(deck, "activeWorkspace", "")
            tryCompare(stripList(), "count", 3)
            compare(deck.activeBrowser, right)
            compare(js(right, "window.unsaved"), 92)
        }
        function test_workspaceBoundaries() {
            const home = webPage("/main-tab")
            const a = Sessions.activeId
            const g = FeriaAccount.browserGeneration
            const id = deck.openWebTab(false, true, FixtureUrl + "/review", "Project")
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            compare(deck.activeWorkspace, "Project")
            const background = deck.newTab(false, FixtureUrl + "/notes", false)
            compare(Sessions.get(background).target.workspace, "Project")
            verify(!deck.moveToWorkspace([a], "Project", g))
            verify(!deck.moveToWorkspace([id], "Changed", g + 1))
            host().showAddress(false)
            tryVerify(() => address() && address().activeFocus)
            address().text = "@tabs main-tab"
            const input = findChild(host(), "feriaBrowserAddressPanel")
            const list = findChild(input.contentItem, "feriaAddressSuggestions")
            tryCompare(list, "count", 1)
            compare(list.model[0].tabId, a)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(deck, "activeBrowser", home)
            tryCompare(stripList(), "count", 1)
            verify(deck.activate(id))
            const privatePage = webPage("/secret", true)
            const p = Sessions.activeId
            tryCompare(deck, "activeWorkspace", "")
            tryCompare(stripList(), "count", 1)
            verify(!findChild(host(), "feriaWorkspaceSwitch").visible)
            verify(!deck.moveToWorkspace([p], "Hidden", g))
            keyClick(Qt.Key_W, Qt.ControlModifier | Qt.AltModifier)
            wait(100)
            verify(!workspaceDialog().visible && !workspaceDialog().spaces.length)
            verify(deck.activate(id))
            tryCompare(deck, "activeWorkspace", "Project")
            const panel = workspaces()
            verify(!JSON.stringify(panel.spaces).includes(p))
            panel.close()
            verify(deck.activate(background))
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            verify(deck.closePage(background))
            tryCompare(Sessions, "activeId", id, 15000)
            verify(deck.closePage(id))
            tryCompare(Sessions, "activeId", a, 15000)
            tryVerify(() => deck.activeBrowser === home)
            verify(deck.entries[p].browser === privatePage)
        }
        function hoverTab(id) {
            const target = findChild(host(), "feriaStripTab_" + id)
            tryVerify(() => target && target.visible && target.width >= 48)
            waitForRendering(stage)
            mouseMove(stage, stage.width - 100, stage.height - 150)
            mouseMove(target, Math.min(72, target.width / 2), 16, 60)
            tryCompare(target, "hovered", true)
            const card = findChild(host(), "feriaTabCard")
            verify(!!card)
            tryCompare(card, "visible", true)
            compare(card.sessionId, id)
            verify(card.x >= 0 && card.y >= 0 && card.x + card.width <= stage.width + 1 && card.y + card.height <= stage.height + 1)
            return card
        }
        function test_tabHover() {
            const first = webPage("/first-hover")
            const a = Sessions.activeId
            verify(Sessions.organizeBrowser(a, false, "Morning"))
            const other = webPage("/other-hover")
            const b = Sessions.activeId
            verify(!first.thumbnailAllowed && !other.thumbnailAllowed)
            verify(!FeriaBrowserPolicy.capturePage(other, true))
            const card = hoverTab(a)
            compare(card.origin, FixtureUrl)
            verify(card.heading.includes("first-hover"))
            compare(card.imageSource, "")
            if (FeriaBrowserPolicy.rendererSample(first).workingSet) verify(card.memory.includes("MiB"))
            compare(Sessions.activeId, b)
            shot("tab-card")
            mouseMove(stage, 512, 240)
            tryCompare(card, "visible", false)
            verify(FeriaAccount.setBrowserPreference("tabMemory", false))
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(stripList(), "orientation", ListView.Vertical)
            const next = hoverTab(b)
            compare(next.memory, "")
            verify(next.x >= host().leftTabWidth - 12)
            verify(next.activity.includes("Current tab"))
            shot("tab-card-side")
            mouseMove(stage, 512, 240)
            tryCompare(card, "visible", false)
            compare(Sessions.activeId, b)
        }
        function test_tabImages() {
            const first = webPage("/hover-image")
            const a = Sessions.activeId
            const previews = findChild(host(), "feriaTabPreviews")
            verify(previews && !previews.enabled)
            verify(FeriaAccount.setBrowserPreference("tabImages", true))
            tryCompare(first, "thumbnailAllowed", true)
            tryVerify(() => !!previews.preview(first), 10000)
            const job = previews.frames[0].job
            verify(job.pixels.width <= 360 && job.pixels.height <= 216)
            const other = webPage("/other-image")
            const b = Sessions.activeId
            const card = hoverTab(a)
            tryVerify(() => !!card.imageSource)
            const picture = findChild(card, "feriaCardImage")
            tryCompare(picture, "status", Image.Ready)
            verify(picture.visible && picture.paintedWidth > 120)
            shot("tab-preview")
            compare(Sessions.activeId, b)
            mouseMove(stage, 500, 400)
            verify(deck.activate(a))
            tryCompare(deck, "activeBrowser", first)
            js(first, "history.pushState({}, '', '/login')")
            tryCompare(first, "thumbnailAllowed", false)
            tryCompare(previews, "page", first)
            tryVerify(() => !previews.preview(first))
            verify(!FeriaBrowserPolicy.capturePage(first, true))
            const secret = webPage("/private-hover", true)
            tryCompare(previews, "count", 0)
            verify(!secret.thumbnailAllowed && !previews.enabled)
            verify(!FeriaBrowserPolicy.capturePage(secret, true))
            const privateCard = hoverTab(Sessions.activeId)
            compare(privateCard.imageSource, "")
            verify(privateCard.activity.includes("Private"))
            mouseMove(stage, 500, 400)
            verify(deck.activate(b))
            tryVerify(() => !!previews.preview(other), 10000)
            verify(FeriaAccount.setBrowserPreference("tabImages", false))
            tryCompare(previews, "count", 0)
            verify(!previews.preview(other))
        }
        function test_skipFormPreview() {
            const page = webPage("/editor")
            const store = findChild(host(), "feriaTabPreviews")
            verify(js(page, "const input=document.createElement('input'); input.type='password';document.body.appendChild(input); !!input"))
            verify(FeriaAccount.setBrowserPreference("tabImages", true))
            tryCompare(store, "eligible", true)
            wait(1600)
            tryCompare(page, "pendingJavaScript", 0)
            compare(store.count, 0)
            js(page, "document.querySelector('input[type=password]').remove(); window.scrollTo(0, 180)")
            tryVerify(() => !!store.preview(page), 10000)
            page.formSubmission = true
            tryCompare(store, "count", 0)
            verify(!store.preview(page))
        }
        function test_collapsedVerticalTabs() {
            const initial = webPage("/icon-doc")
            const a = Sessions.activeId
            tryVerify(() => !!findChild(host(), "feriaTabIcon_" + a)?.visible, 10000)
            verify(Sessions.organizeBrowser(a, true, ""))
            webPage("/notes")
            const b = Sessions.activeId
            const last = webPage("/sources")
            const c = Sessions.activeId
            verify(Sessions.groupBrowserTabs([b, c], "Study", 4))
            compare(js(last, "window.tabMarker=32"), 32)
            const tabs = findChild(host(), "feriaTabStrip")
            const toggle = findChild(host(), "feriaToggleTabRail")
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(toggle, "visible", true)
            const wide = host().leftTabWidth
            waitForRendering(tabs)
            mouseClick(toggle)
            tryCompare(tabs, "railMode", true)
            tryVerify(() => host().leftTabWidth < wide && last.width === stage.width - host().leftTabWidth)
            tryVerify(() => Math.abs(js(last, "innerWidth") - last.width) < 2)
            const fold = findChild(host(), "feriaCollapseGroup_" + b)
            tryCompare(fold, "visible", true)
            mouseMove(last, 50, 50)
            shot("vertical-rail")
            mouseClick(fold)
            tryCompare(tabs, "count", 2)
            const card = hoverTab(a)
            shot("vertical-rail-hover")
            mouseClick(findChild(host(), "feriaStripTab_" + a))
            tryCompare(deck, "activeBrowser", initial)
            tryCompare(card, "visible", false)
            resize(680, 540)
            tryCompare(tabs, "railMode", false)
            tryCompare(toggle, "visible", false)
            resize(800, 540)
            tryCompare(tabs, "railMode", true)
            const regular = deck.activeBrowser
            webPage("/private", true)
            tryCompare(findChild(host(), "feriaRailPrivate"), "visible", true)
            verify(!findChild(host(), "feriaWorkspaceSwitch").visible)
            shot("vertical-rail-private")
            mouseClick(findChild(host(), "feriaStripBrowsingMode"))
            tryCompare(deck, "activeBrowser", regular)
            tryCompare(findChild(host(), "feriaRailPrivate"), "visible", false)
            toggle.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Space)
            tryVerify(() => tabs.sideTabs && !tabs.railMode)
            verify(deck.activate(c))
            compare(js(last, "window.tabMarker"), 32)
        }
        function test_verticalTabs() {
            const first = webPage("/icon-doc")
            const a = Sessions.activeId
            tryVerify(() => !!findChild(host(), "feriaTabIcon_" + a)?.visible, 10000)
            const second = webPage("/middle")
            const b = Sessions.activeId
            const page = webPage("/end")
            const c = Sessions.activeId
            compare(js(page, "window.sessionMarker=72"), 72)
            const tabs = findChild(host(), "feriaTabStrip")
            function button(id) { return findChild(host(), "feriaStripTab_" + id) }
            compare(tabs.orientation, ListView.Horizontal)
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(tabs, "orientation", ListView.Vertical)
            tryCompare(findChild(tabs, "feriaVerticalTabScroll"), "visible", false)
            tryVerify(() => button(c) && button(a) && page.width < stage.width - 200)
            tryVerify(() => Math.abs(js(page, "innerWidth") - page.width) < 2)
            compare(page.width + host().leftTabWidth, stage.width)
            verify(FeriaAccount.browserPreferences.verticalTabs)
            const from = button(a)
            const point = button(c).mapToItem(from, 48, 18)
            verify(point.y > 80)
            mouseMove(from, 48, 18)
            tryCompare(from, "hovered", true)
            mousePress(from, 48, 18, Qt.LeftButton)
            try {
                verify(from.down)
                mouseMove(from, 48, 40, 30, Qt.LeftButton)
                mouseMove(from, 48, 60, 30, Qt.LeftButton)
                tryCompare(tabs.parent, "dragging", a)
                mouseMove(from, point.x, point.y, 30, Qt.LeftButton)
                tryCompare(tabs.parent, "destination", c)
            } finally {
                mouseRelease(from, point.x, point.y, Qt.LeftButton)
            }
            tryVerify(() => Sessions.browsers().map(row => row.id).join(",") === [b, c, a].join(","))
            verify(Sessions.organizeBrowser(b, false, "Writing"))
            verify(Sessions.organizeBrowser(c, false, "Writing"))
            const fold = findChild(host(), "feriaCollapseGroup_" + b)
            tryCompare(fold, "visible", true)
            tryVerify(() => !!findChild(host(), "feriaTabIcon_" + a)?.visible)
            waitForRendering(tabs)
            shot("vertical")
            mouseClick(fold)
            tryCompare(tabs, "count", 2)
            keyClick(Qt.Key_9, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", a)
            verify(deck.activeBrowser === first)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            const library = findChild(host(), "feriaSiteSidebarSlot")
            tryVerify(() => library.visible && tabs.sideTabs)
            tryCompare(first, "width", stage.width - host().leftTabWidth - library.width)
            resize(800, 600)
            tryCompare(tabs, "sideTabs", false)
            tryCompare(first, "width", 480)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(tabs, "sideTabs", true)
            tryVerify(() => first.width === 800 - host().leftTabWidth)
            resize(680, 560)
            tryCompare(tabs, "sideTabs", false)
            tryCompare(first, "width", 680)
            verify(FeriaAccount.browserPreferences.verticalTabs)
            resize(1280, 720)
            tryCompare(tabs, "sideTabs", true)
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(tabs, "orientation", ListView.Horizontal)
            verify(deck.activate(c))
            compare(js(page, "window.sessionMarker"), 72)
            verify(deck.browserForSession(b) === second)
        }
        function test_compactPins() {
            const page = webPage("/icon-doc")
            const a = Sessions.activeId
            tryVerify(() => String(page.icon).startsWith("image://favicon/"), 10000)
            const other = webPage("/no-logo")
            const b = Sessions.activeId
            verify(Sessions.pinBrowserTabs([a, b], true))
            webPage("/wide")
            const c = Sessions.activeId
            function tab(id) { return findChild(host(), "feriaStripTab_" + id) }
            tryVerify(() => !!tab(a) && tab(a).width === 48 && tab(b).width === 48)
            verify(findChild(host(), "feriaTabIcon_" + a).visible)
            verify(tab(c).width > 140)
            verify(!findChild(host(), "feriaStripClose_" + a).visible)
            const fallback = findChild(host(), "feriaStripCaption_" + b)
            tryVerify(() => fallback.text.length === 1 || findChild(host(), "feriaTabIcon_" + b).visible)
            waitForRendering(stage)
            shot("compact-pins")
            const card = hoverTab(a)
            verify(card.activity.includes("Pinned"))
            mouseClick(tab(a))
            tryCompare(Sessions, "activeId", a)
            keyClick(Qt.Key_M, Qt.ControlModifier)
            tryCompare(page, "audioMuted", true)
            tryCompare(tab(a), "width", 80)
            pickTab(b, Qt.ControlModifier)
            tryCompare(stripList(), "selectionCount", 2)
            keyClick(Qt.Key_Escape)
            tryCompare(stripList(), "selectionCount", 0)
            verify(FeriaAccount.setBrowserPreference("compactPins", false))
            tryVerify(() => tab(a).width > 140 && tab(b).width > 140)
            verify(FeriaAccount.setBrowserPreference("compactPins", true))
            tryCompare(tab(a), "width", 80)
            verify(Sessions.organizeBrowser(b, true, "Notes"))
            tryVerify(() => tab(b).width > 140 && tab(a).width === 80)
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(stripList(), "orientation", ListView.Vertical)
            tryVerify(() => tab(a).width > 140)
            verify(deck.entries[b].browser === other)
        }
        function test_tabActivityFilters() {
            const one = webPage("/one")
            const a = Sessions.activeId
            const two = webPage("/two")
            const b = Sessions.activeId
            verify(Sessions.organizeBrowser(a, true, ""))
            verify(deck.toggleTabMute(b))
            const c = deck.openWebTab(false, true, FixtureUrl + "/project", "Research")
            tryVerify(() => deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            const picker = tool("feriaTabFilter")
            const list = tool("feriaBrowserTabsList")
            tryCompare(list, "count", 3)
            mouseClick(tool("feriaRecentTabsFirst"))
            tryVerify(() => menu().filteredTabs[0].id === c)
            waitForRendering(stage)
            shot("tab-search-filters")
            resize(600, 480)
            shot("tab-search-small")
            picker.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryCompare(picker, "currentIndex", 1)
            tryCompare(list, "count", 1)
            compare(menu().filteredTabs[0].id, c)
            keyClick(Qt.Key_Down)
            tryCompare(picker, "currentIndex", 2)
            compare(menu().filteredTabs[0].id, a)
            picker.currentIndex = 4
            tryCompare(list, "count", 1)
            compare(menu().filteredTabs[0].id, b)
            verify(deck.toggleTabMute(b))
            tryCompare(list, "count", 0)
            verify(!two.audioMuted)
            picker.currentIndex = 2
            tryCompare(list, "count", 1)
            mouseClick(tool("feriaBrowserSwitch_" + a))
            tryVerify(() => deck.activeBrowser === one)
            tryCompare(deck, "activeWorkspace", "")
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            compare(picker.currentIndex, 0)
            verify(!tool("feriaRecentTabsFirst").selected)
            // Changing section leaves the list even though the menu stays open.
            resize(1060, 720)
            const recent = tool("feriaRecentTabsFirst")
            mouseClick(recent)
            tryCompare(recent, "selected", true)
            picker.currentIndex = 2
            tryCompare(list, "count", 1)
            mouseClick(tool("feriaBrowserSettingsSection"))
            tryCompare(menu(), "section", "settings")
            tryCompare(picker, "currentIndex", 0)
            verify(!recent.selected)
            // Settings resizes the section buttons on the next layout pass.
            stage.Window.window.update()
            verify(waitForRendering(stage))
            mouseClick(tool("feriaBrowserTabsSection"))
            tryCompare(menu(), "section", "tabs")
            tryCompare(list, "count", 3)
            compare(menu().filteredTabs.map(row => row.id), menu().tabRows.map(row => row.id))
        }
        function test_duplicateReview() {
            const waiting = deck.openWebTab(false, false, FixtureUrl + "/copy", "Other")
            const secret = webPage("/copy", true)
            const p = Sessions.activeId
            const first = webPage("/copy")
            const a = Sessions.activeId
            const second = webPage("/copy")
            const b = Sessions.activeId
            verify(Sessions.pinBrowserTabs([b], true))
            const third = webPage("/copy")
            const c = Sessions.activeId
            const last = webPage("/copy")
            const d = Sessions.activeId
            compare(js(first, "window.retained = 84"), 84)
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            mouseClick(tool("feriaReviewCopies"))
            const list = tool("feriaBrowserTabsList")
            tryCompare(list, "count", 4)
            const review = () => menu().filteredTabs.filter(row => row.review).map(row => row.id)
            compare(review().length, 2)
            verify(review().includes(a) && review().includes(c))
            const close = findChild(menu().contentItem, "feriaCloseCopies")
            verify(!close.enabled)
            mouseClick(tool("feriaSelectCopies"))
            tryCompare(close, "text", "Close (2)")
            shot("duplicate-tabs")
            resize(660, 480)
            shot("duplicate-small")
            resize(1280, 720)
            mouseClick(tool("feriaExtra_" + a))
            tryCompare(close, "text", "Close (1)")
            tool("feriaTabSearch").text = "unrelated"
            tryCompare(close, "enabled", false)
            tool("feriaTabSearch").clear()
            tryCompare(close, "enabled", true)
            waitForRendering(stage)
            mouseClick(close)
            tryVerify(() => !deck.entries[c] && !deck.closeQueue.busy, 15000)
            compare(Sessions.activeId, d)
            verify(deck.entries[b].browser === second && deck.entries[a].browser === first)
            verify(deck.entries[p].browser === secret && !!deck.entries[waiting])
            verify(deck.activeBrowser === last)
            compare(js(first, "window.retained"), 84)
            verify(deck.activate(p))
            menu().searchTabs(true)
            tryCompare(menu(), "opened", true)
            tryCompare(list, "count", 0)
            verify(!close.enabled)
        }
        function test_duplicatePromptsRecheckEverySet() {
            const first = webPage("/set-one")
            const a = Sessions.activeId
            const survivor = webPage("/set-one")
            const b = Sessions.activeId
            const guarded = webPage("/hosting")
            const c = Sessions.activeId
            const pos = js(guarded, "(() => {const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(guarded)
            mouseClick(guarded, pos[0], pos[1])
            tryVerify(() => js(guarded, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            const last = webPage("/hosting")
            const d = Sessions.activeId
            const q = deck.closeQueue
            const picks = q.reviewCopies(q.available()).filter(row => row.review).map(row => row.review)
            compare(picks.map(pick => pick.id), [a, c])
            verify(q.closeCopies(picks))
            tryVerify(() => !!deck.entries[c].closeConsent, 15000)
            verify(!deck.entries[a].closePending)
            js(survivor, "history.pushState({}, '', '/different')")
            tryVerify(() => String(survivor.url) === FixtureUrl + "/different" && Sessions.get(b).target.url === FixtureUrl + "/different")
            const consent = deck.entries[c].closeConsent
            verify(deck.answerClose(c, consent.attempt, true))
            tryVerify(() => !deck.entries[c] && !q.busy, 15000)
            compare(Sessions.activeId, d)
            verify(deck.entries[a].browser === first && deck.entries[b].browser === survivor)
            verify(!deck.entries[a].closePending && !deck.entries[b].closePending)
            verify(deck.activeBrowser === last)
        }
        function test_staleCopyReview() {
            const left = webPage("/matching")
            const a = Sessions.activeId
            const right = webPage("/matching")
            const b = Sessions.activeId
            const q = deck.closeQueue
            const review = () => q.reviewCopies(q.available()).filter(row => row.review).map(row => row.review)
            tryVerify(() => review().length === 1)
            const original = review()
            compare(original[0].id, a)
            compare(original[0].keeper, b)
            js(right, "history.pushState({}, '', '/elsewhere')")
            tryVerify(() => review().length === 0)
            verify(!q.closeCopies(original))
            verify(!deck.entries[a].closePending)
            js(right, "history.pushState({}, '', '/matching')")
            tryVerify(() => review().length === 1)
            left.formSubmission = true
            tryVerify(() => review().length === 0)
            verify(!q.closeCopies(original))
            verify(deck.entries[b] && deck.entries[a])
        }
        function test_liveFavicon() {
            const page = webPage("/icon-doc")
            const id = Sessions.activeId
            tryVerify(() => String(page.icon).startsWith("image://favicon/"), 10000)
            tryVerify(() => !!findChild(host(), "feriaTabIcon_" + id)?.visible)
            const hidden = webPage("/icon-doc", true)
            const other = Sessions.activeId
            tryVerify(() => !!findChild(host(), "feriaTabIcon_" + other))
            verify(!findChild(host(), "feriaTabIcon_" + other).visible)
            compare(String(findChild(host(), "feriaTabIcon_" + other).source), "")
            verify(hidden !== page)
        }
        function test_dragWindow_data() {
            return [{tag: "horizontal", vertical: false}, {tag: "private side tabs", vertical: true}]
        }
        function test_dragWindow(data) {
            const vertical = data.vertical
            webPage("/a", vertical)
            const first = Sessions.activeId
            const page = webPage("/b", vertical)
            const id = Sessions.activeId
            const profile = page.profile
            compare(js(page, "window.sessionMarker=782"), 782)
            const tabs = findChild(host(), "feriaTabStrip")
            if (vertical) keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(tabs, "sideTabs", vertical)
            const strip = tabs.parent
            function drag(cancel) {
                const from = findChild(host(), "feriaStripTab_" + id)
                waitForRendering(stage)
                const x = vertical ? from.width + 120 : 48
                const y = vertical ? 18 : 126
                mouseMove(from, 48, 18)
                tryCompare(from, "hovered", true)
                mousePress(from, 48, 18, Qt.LeftButton)
                try {
                    mouseMove(from, vertical ? 80 : 48, vertical ? 18 : 50, 30, Qt.LeftButton)
                    mouseMove(from, x, y, 30, Qt.LeftButton)
                    tryCompare(strip, "dragging", id)
                    tryCompare(strip, "pullingOut", true)
                    compare(strip.destination, "")
                    if (cancel) {
                        waitForRendering(stage)
                        shot(vertical ? "drag-side" : "drag-top")
                        keyClick(Qt.Key_Escape)
                        tryCompare(strip, "dragging", "")
                        mouseMove(from, x + 4, y + 4, 30, Qt.LeftButton)
                        compare(strip.pullingOut, false)
                    }
                } finally {
                    mouseRelease(from, x, y, Qt.LeftButton)
                }
            }
            drag(true)
            compare(deck.desktopTabCount, 0)
            compare(Sessions.activeId, id)
            drag(false)
            tryCompare(deck, "desktopTabCount", 1)
            const desk = deck.entries[id].hostWindow
            tryCompare(desk, "visible", true)
            compare(desk.privateMode, vertical)
            compare(desk.page, page)
            compare(page.profile, profile)
            compare(js(page, "window.sessionMarker"), 782)
            compare(Sessions.activeId, first)
            tryCompare(tabs, "count", 1)
            waitForRendering(page)
            mouseClick(findChild(desk.contentItem, "feriaWindowReturn"))
            tryCompare(deck, "desktopTabCount", 0)
            tryCompare(Sessions, "activeId", id)
            compare(deck.activeBrowser, page)
            compare(js(page, "window.sessionMarker"), 782)
            if (vertical) keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
        }
        function test_dragAlongEdge_data() {
            return [{tag: "top", vertical: false}, {tag: "side", vertical: true}]
        }
        function test_dragAlongEdge(data) {
            const vertical = data.vertical
            webPage("/a")
            const pages = []
            for (let i = 0; i < 18; ++i)
                pages.push({url: FixtureUrl + "/edge-" + i, title: "Tab " + i})
            verify(deck.openPageGroup("Long", pages, FeriaAccount.browserGeneration))
            const current = Sessions.activeId
            const group = Sessions.browsers().filter(row => row.target.tabGroup === "Long")
            const source = group[1].id, last = group[group.length - 1].id
            const tabs = findChild(host(), "feriaTabStrip")
            resize(840, 480)
            if (vertical) keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(tabs, "sideTabs", vertical)
            tryCompare(tabs, "count", 19)
            tryCompare(deck, "unopenedTabCount", 17)
            const strip = tabs.parent
            tryVerify(() => !!findChild(host(), "feriaStripTab_" + source))
            const from = findChild(host(), "feriaStripTab_" + source)
            waitForRendering(stage)
            const start = from.mapToItem(tabs, 48, 18)
            const x = vertical ? 48 : tabs.width - 12
            const y = vertical ? tabs.height - 12 : 18
            mousePress(tabs, start.x, start.y, Qt.LeftButton)
            try {
                mouseMove(tabs, start.x + 28, start.y, 30, Qt.LeftButton)
                mouseMove(tabs, x, y, 30, Qt.LeftButton)
                tryCompare(strip, "dragging", source)
                tryCompare(strip, "destination", last, 12000)
            } finally {
                mouseRelease(tabs, x, y, Qt.LeftButton)
            }
            tryVerify(() => Sessions.browsers()[18].id === source)
            compare(Sessions.activeId, current)
            compare(deck.unopenedTabCount, 17)
            compare(deck.desktopTabCount, 0)
        }
        function test_reorderGroupsAndModeSwitch() {
            const a = open("/first")
            const secret = open("/sensitive-title", true)
            const b = open("/second")
            const c = open("/third")
            // Enter the reveal zone from the page, even after a previous
            // window left the synthetic pointer at the top of the screen.
            mouseMove(stage, stage.width - 100, stage.height - 150)
            mouseMove(host(), 120, 2, 60)
            const bar = findChild(host(), "feriaAppBar")
            tryCompare(bar, "y", 0)
            tryCompare(bar, "enabled", true)
            const tabs = findChild(host(), "feriaTabStrip")
            tryCompare(tabs, "visible", true)
            tryCompare(tabs, "count", 3)
            function button(id) { return findChild(host(), "feriaStripTab_" + id) }
            tryVerify(() => !!button(a) && !!button(c))
            waitForRendering(stage)
            verify(!button(secret))
            const initial = deck.browserForSession(a)
            const from = button(a)
            const strip = tabs.parent
            tryCompare(tabs, "moving", false)
            mouseMove(from, 48, 8, 30)
            mouseMove(from, 48, 18, 30)
            tryCompare(from, "hovered", true)
            const end = button(c).mapToItem(from, 48, 18)
            mousePress(from, 48, 18, Qt.LeftButton)
            try {
                verify(from.down)
                mouseMove(from, 76, 18, 30, Qt.LeftButton)
                mouseMove(from, 88, 18, 30, Qt.LeftButton)
                tryCompare(strip, "dragging", a)
                mouseMove(from, end.x, end.y, 30, Qt.LeftButton)
                tryCompare(strip, "destination", c)
            } finally {
                mouseRelease(from, end.x, end.y, Qt.LeftButton)
            }
            tryVerify(() => Sessions.browsers().filter(row => !row.target.privateBrowsing).map(row => row.id).join(",")
                      === [b, c, a].join(","))
            compare(Sessions.browsers()[1].id, secret)
            compare(deck.browserForSession(a), initial)
            verify(Sessions.organizeBrowser(b, false, "Trip"))
            verify(Sessions.organizeBrowser(c, false, "Trip"))
            const fold = findChild(host(), "feriaCollapseGroup_" + b)
            tryCompare(fold, "visible", true)
            mouseClick(fold)
            tryCompare(tabs, "count", 2)
            verify(!!button(c))
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", a)
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", b)
            wait(150)
            shot("group-folded")
            mouseClick(findChild(host(), "feriaCollapseGroup_" + b))
            tryCompare(tabs, "count", 3)
            mouseClick(findChild(host(), "feriaStripBrowsingMode"))
            tryCompare(Sessions, "activeId", secret)
            tryCompare(tabs, "count", 1)
            host().showBrowserTools("tabs")
            tryCompare(menu(), "opened", true)
            compare(menu().tabRows.length, 1)
            compare(menu().tabRows[0].id, secret)
            waitForRendering(stage)
            mouseClick(tool("feriaSwitchBrowsingMode"))
            tryCompare(Sessions, "activeId", b)
            tryCompare(tabs, "count", 3)
            host().showBrowserTools("tabs")
            tryCompare(menu(), "opened", true)
            verify(!JSON.stringify(menu().tabRows).includes("sensitive-title"))
            verify(!JSON.stringify(menu().tabRows).includes(secret))
        }
        function test_tabsAndPrivacy() {
            const a = open("/a")
            const b = open("/b")
            const secret = open("/private", true)
            verify(deck.activate(b))
            tryCompare(world, "hostSessionId", b)
            verify(Sessions.organizeBrowser(b, true, "  Research  "))
            compare(Sessions.browsers()[0].id, b)
            const original = deck.activeBrowser
            verify(deck.toggleTabMute(b))
            compare(original.audioMuted, true)
            verify(!deck.entries[a].browser.audioMuted)
            const copy = deck.duplicateTab(b)
            verify(copy && copy !== b)
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 15000)
            compare(String(deck.activeBrowser.url), FixtureUrl + "/b")
            compare(Sessions.get(copy).target.tabGroup, "Research")
            verify(!Sessions.get(copy).target.pinned)
            deck.persistTabs()
            compare(FeriaAccount.browserTabs.length, 3)
            compare(FeriaAccount.browserTabs[0].tabGroup, "Research")
            compare(FeriaAccount.browserTabs[0].pinned, true)
            verify(!JSON.stringify(FeriaAccount.browserTabs).includes("/private"))
            keyClick(Qt.Key_1, Qt.ControlModifier)
            tryCompare(world, "hostSessionId", b)
            compare(deck.activeBrowser, original)
            verify(original.audioMuted)
            keyClick(Qt.Key_9, Qt.ControlModifier)
            tryCompare(world, "hostSessionId", copy)
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            const search = findChild(menu(), "feriaTabSearch")
            tryCompare(search, "activeFocus", true)
            search.text = "research"
            compare(menu().filteredTabs.length, 2)
            menu().showTabActions(b)
            wait(180)
            shot("tabs-organize")
            menu().close()
            verify(deck.activate(secret))
            const duplicate = deck.duplicateTab(secret)
            verify(duplicate && Sessions.get(duplicate).target.privateBrowsing)
            deck.persistTabs()
            compare(FeriaAccount.browserTabs.length, 3)
        }
        function js(page, script) {
            let done = false
            let value = undefined
            verify(page.evaluateJavaScript(script, result => { value = result; done = true }))
            tryVerify(() => done, 10000)
            return value
        }
        // Only ever return the fixture's disposable text file from the
        // system picker. The user gesture, handle and write run in Chromium.
        function requestEdit(privateMode) {
            const page = webPage("/editor", privateMode)
            const requests = page.browserRequests
            const pick = Fixture.siteEditFile()
            verify(String(pick).startsWith("file:///") && String(pick).endsWith("/notes.txt"))
            compare(js(page, "typeof window.showOpenFilePicker"), "function")
            verify(js(page, "window.progress='idle'; window.onclick=async()=>{ try {"
                + " window.progress='opening'; const [file]=await window.showOpenFilePicker();"
                + " window.progress='selected'; const grant=await file.requestPermission({mode:'readwrite'});"
                + " if (grant==='granted') { const writer=await file.createWritable();"
                + " await writer.write('Updated in Feria.'); await writer.close() }"
                + " window.progress=grant } catch(error){ window.progress+=':'+error.name } };true"))
            waitForRendering(page)
            mouseClick(page, 30, 20)
            tryVerify(() => !!requests.fileTicket, 15000)
            const picker = findChild(requests, "feriaSiteFilePicker")
            verify(requests.finishFiles([pick]))
            picker.close()
            // Closing a fallback picker offscreen has no window manager
            // to deliver the desktop's normal reactivation.
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            tryVerify(() => !!requests.fileAccess || js(page, "window.progress").includes(":"), 15000)
            verify(!!requests.fileAccess, js(page, "window.progress"))
            compare(requests.current.origin, FixtureUrl)
            compare(requests.fileAccess.path, requests.localPath(pick))
            verify(requests.fileAccess.write && !requests.fileAccess.directory)
            const prompt = findChild(requests, "feriaBrowserPermissionDialog")
            tryCompare(prompt, "opened", true)
            const path = findChild(prompt.contentItem, "feriaPermissionPath")
            verify(path.visible)
            compare(path.text, requests.localPath(pick))
            const cancel = findChild(prompt.contentItem, "feriaRequestCancel")
            const allow = findChild(prompt.contentItem, "feriaRequestAccept")
            tryCompare(cancel, "activeFocus", true)
            compare(allow.text, "Allow edits")
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "edit-permission.png"))
            return {page, requests, prompt, allow, cancel, pick}
        }
        function test_fileEditAccept() {
            const test = requestEdit(false)
            mouseClick(test.allow)
            tryCompare(test.prompt, "visible", false)
            tryVerify(() => js(test.page, "window.progress") === "granted", 15000)
            compare(Fixture.siteEditText(), "Updated in Feria.")
        }
        function test_fileEditDecline() {
            const test = requestEdit(true)
            keyClick(Qt.Key_Escape)
            tryCompare(test.prompt, "visible", false)
            tryVerify(() => js(test.page, "window.progress") === "denied", 15000)
            compare(Fixture.siteEditText(), "A note in a quiet room.")
            verify(!FeriaAccount.browserHistory.some(row => row.url.includes("/editor")))
        }
        function test_fileEditSwitch() {
            const test = requestEdit(false)
            const id = Sessions.activeId
            const stale = test.requests.current.id
            const other = webPage("/elsewhere")
            tryCompare(test.requests, "current", null)
            verify(!test.requests.answer(stale, true))
            verify(!other.browserRequests.current)
            verify(deck.activate(id))
            tryVerify(() => js(test.page, "window.progress") === "denied", 15000)
            compare(Fixture.siteEditText(), "A note in a quiet room.")
        }
        function test_fileEditLeave() {
            const test = requestEdit(false)
            const stale = test.requests.current.id
            test.page.url = FixtureUrl + "/next"
            tryCompare(test.requests, "current", null)
            verify(!test.requests.answer(stale, true))
            compare(Fixture.siteEditText(), "A note in a quiet room.")
        }
        function test_siteDirectory() {
            resize(620, 500)
            const page = webPage("/folder", false)
            const requests = page.browserRequests
            const pick = String(Fixture.siteEditFile()).replace(/\/notes\.txt$/, "")
            verify(pick.startsWith("file:///") && pick.includes("feria-test-edit-"))
            verify(js(page, "window.progress='waiting';window.onclick=async()=>{ try {"
                + " window.progress='opening'; const dir=await showDirectoryPicker({mode:'readwrite'});"
                + " window.progress='result:'+dir.name } catch(e){ window.progress+=':'+e.name } };true"))
            waitForRendering(page)
            mouseClick(page, 30, 20)
            tryVerify(() => !!requests.fileTicket, 15000)
            compare(requests.fileTicket.request.mode, FileDialogRequest.FileModeUploadFolder)
            verify(requests.finishFiles([pick]))
            findChild(requests, "feriaSiteFolderPicker").close()
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            tryVerify(() => !!requests.fileAccess, 15000)
            verify(requests.fileAccess.read && requests.fileAccess.write && requests.fileAccess.directory)
            compare(requests.fileAccess.path, requests.localPath(pick))
            verify(requests.promptText().includes("delete"))
            verify(requests.promptText().includes("subfolders"))
            const prompt = findChild(requests, "feriaBrowserPermissionDialog")
            tryCompare(prompt, "opened", true)
            const refuse = findChild(prompt.contentItem, "feriaRequestCancel")
            tryCompare(refuse, "activeFocus", true)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "folder-permission.png"))
            mouseClick(refuse)
            tryCompare(prompt, "visible", false)
            tryVerify(() => js(page, "window.progress") === "opening:AbortError", 15000)
            compare(Fixture.siteEditText(), "A note in a quiet room.")
        }
        function test_domainList() {
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            const page = webPage("/domain-settings")
            const regular = Sessions.activeId
            const destination = FixtureUrl.replace("127.0.0.1", "stats.localhost")
            function resource(view, state) {
                const path = "/plain-counter-host-list-" + Date.now()
                js(view, "window.listProbe='loading';fetch(" + JSON.stringify(destination + path)
                    + ",{mode:'no-cors',cache:'no-store'}).then(()=>window.listProbe='ok',()=>window.listProbe='blocked');true")
                tryVerify(() => js(view, "window.listProbe") === state, 12000)
                compare(Fixture.plainRequestsFor(path), state === "ok" ? 1 : 0)
            }
            function openPrivacy() {
                keyClick(Qt.Key_Comma, Qt.ControlModifier)
                tryCompare(menu(), "opened", true)
                tool("feriaFindSetting").text = "filter list"
                tryCompare(tool("feriaBlockTrackers"), "visible", true)
                waitForRendering(stage)
            }
            function press(name) {
                const control = tool("feria" + name)
                control.forceActiveFocus()
                tryCompare(control, "activeFocus", true)
                keyClick(Qt.Key_Space)
            }
            resource(page, "ok")
            openPrivacy()
            press("BlockTrackers")
            const lists = tool("feriaHostList")
            tryCompare(lists, "visible", true)
            compare(lists.info.count, 0)
            const source = Fixture.hostListFile()
            lists.review(FeriaAccount.browserGeneration - 1, source)
            verify(!lists.preview)
            lists.review(FeriaAccount.browserGeneration, source)
            compare(lists.preview.count, 2)
            compare(lists.preview.skipped, 1)
            compare(lists.preview.duplicates, 1)
            tryCompare(tool("feriaCancelHosts"), "activeFocus", true)
            waitForRendering(stage)
            shot("review-host-list")
            keyClick(Qt.Key_Space)
            tryCompare(lists, "confirming", false)
            compare(lists.info.count, 0)
            lists.review(FeriaAccount.browserGeneration, source)
            press("ApplyHosts")
            tryVerify(() => lists.info.count === 2)
            menu().close()
            tryCompare(menu(), "visible", false)
            resource(page, "blocked")
            compare(FeriaBrowserPolicy.blockedSiteRequests(page).rules[0].rule, "stats.localhost")
            function toggleException(label) {
                const dialog = privacy()
                dialog.showSite()
                tryCompare(dialog, "opened", true)
                const control = name => findChild(dialog.contentItem, "feria" + name)
                tryVerify(() => control("ShowBlockedHosts")?.visible)
                waitForRendering(stage)
                mouseClick(control("ShowBlockedHosts"))
                tryCompare(dialog, "showingRules", true)
                tryVerify(() => control("ToggleHostRule_0")?.visible)
                compare(control("BlockedRule_0").text, "stats.localhost")
                const action = control("ToggleHostRule_0")
                compare(action.text, label)
                action.forceActiveFocus()
                tryCompare(action, "activeFocus", true)
                shot(label === "Block again" ? "rule-revoke" : "rule-exception")
                keyClick(Qt.Key_Space)
                tryVerify(() => !!page.siteOptions.allowedHostRules === (label !== "Block again"))
                verify(!page.siteOptions.allowTrackers)
                dialog.close()
                tryCompare(dialog, "visible", false)
            }
            toggleException("Allow on this site")
            compare(page.siteOptions.allowedHostRules, "stats.localhost")
            resource(page, "ok")
            const other = webPage("/domain-private", true)
            const privateId = Sessions.activeId
            resource(other, "blocked")
            compare(FeriaBrowserPolicy.blockedSiteRequests(other).count, 1)
            verify(deck.activate(regular))
            tryCompare(deck, "activeBrowser", page)
            resource(page, "ok")
            // The exception must stay removable even without any recent hits.
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            tryVerify(() => !page.profileState.filterActive)
            toggleException("Block again")
            verify(FeriaAccount.setBrowserPreference("blockTrackers", true))
            tryVerify(() => page.profileState.filterActive)
            resource(page, "blocked")
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {allowTrackers:true}))
            resource(page, "ok")
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {}))
            resource(page, "blocked")
            openPrivacy()
            press("RemoveHosts")
            press("CancelHosts")
            compare(lists.info.count, 2)
            press("RemoveHosts")
            press("ApplyHosts")
            tryVerify(() => lists.info.count === 0)
            menu().close()
            tryCompare(menu(), "visible", false)
            resource(page, "ok")
            compare(FeriaBrowserPolicy.blockedSiteRequests(page).count, 0)
            // A hidden page cannot disclose its private profile counters.
            verify(FeriaBrowserPolicy.blockedSiteRequests(other).count === undefined)
            verify(deck.activate(privateId))
            tryCompare(deck, "activeBrowser", other)
            resource(other, "ok")
            compare(FeriaBrowserPolicy.blockedSiteRequests(other).count, 0)
        }
        // Run with Chromium --host-resolver-rules mapping these exact
        // names to 127.0.0.1 and --no-proxy-server. No public requests.
        function test_defaultTrackerBaseline() {
            if (typeof TrackerFixtureEnabled === "undefined" || !TrackerFixtureEnabled) skip("Requires explicit loopback host mappings")
            verify(FeriaAccount.browserPreferences.blockTrackers === true)
            const regular = open("/tracker-baseline")
            const page = deck.activeBrowser
            tryVerify(() => page.profileState.filterActive)
            const tracker = TrackerFixtureHost
            verify(tracker.length > 0, "Set FERIA_TRACKER_FIXTURE_HOST using --fixture-host")
            const child = "child." + tracker
            const lookalike = "not" + tracker
            function address(host, path) { return FixtureUrl.replace("127.0.0.1", host) + path }
            let requestSerial = 0
            function fetchResult(view, host, expected) {
                const path = "/plain-counter-tracker-" + (++requestSerial)
                const url = address(host, path)
                js(view, "window.filterProbe='pending'; fetch(" + JSON.stringify(url)
                    + ", {mode:'no-cors', cache:'no-store'}).then(()=>window.filterProbe='ok',()=>window.filterProbe='blocked'); true")
                tryVerify(() => js(view, "window.filterProbe") === expected, 12000)
                compare(Fixture.plainRequestsFor(path), expected === "ok" ? 1 : 0)
            }
            fetchResult(page, tracker, "blocked")
            fetchResult(page, child, "blocked")
            fetchResult(page, lookalike, "ok")
            verify(FeriaBrowserPolicy.blockedSiteRequests(page).count >= 2)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            const show = findChild(dialog.contentItem, "feriaShowBlockedHosts")
            tryVerify(() => show.visible)
            verify(waitForRendering(stage))
            mouseClick(show)
            tryCompare(dialog, "showingRules", true)
            tryVerify(() => dialog.resourceCounts.rules.some(row => row.rule === tracker))
            shot("tracker-baseline-rules")
            dialog.close()
            tryCompare(dialog, "opened", false)
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {allowTrackers:true}))
            fetchResult(page, tracker, "ok")
            const temporary = webPage("/tracker-private", true)
            fetchResult(temporary, tracker, "blocked")
            verify(deck.activate(regular))
            tryCompare(deck, "activeBrowser", page)
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {}))
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            fetchResult(page, tracker, "ok")
            verify(FeriaAccount.setBrowserPreference("blockTrackers", true))
            fetchResult(page, tracker, "blocked")
            verify(deck.navigateSession(regular, address(tracker, "/tracker-first-party")))
            tryVerify(() => page.documentReady && page.title === "Fixture /tracker-first-party", 15000)
            fetchResult(page, tracker, "ok")
            fetchResult(page, child, "ok")
        }
        function test_profileResourceFilter() {
            const regular = open("/filters")
            const page = deck.activeBrowser
            const other = FixtureUrl.replace("127.0.0.1", "localhost")
            verify(other !== FixtureUrl)
            function fetchResult(view, expected) {
                const url = other + "/probe?now=" + Date.now()
                js(view, "window.filterProbe='pending'; fetch(" + JSON.stringify(url)
                    + ", { mode:'no-cors', cache:'no-store' }).then(() => window.filterProbe='ok', () => window.filterProbe='blocked'); true")
                tryVerify(() => js(view, "window.filterProbe") === expected, 12000)
            }
            fetchResult(page, "ok")
            verify(FeriaAccount.setBrowserPreference("blockedHosts", "localhost"))
            verify(FeriaAccount.setBrowserPreference("blockTrackers", true))
            tryVerify(() => page.profileState.filterActive)
            fetchResult(page, "blocked")
            verify(FeriaBrowserPolicy.blockedRequestCount(page.profile) > 0)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            const count = findChild(dialog.contentItem, "feriaBlockedCount")
            const show = findChild(dialog.contentItem, "feriaShowBlockedHosts")
            tryVerify(() => count.visible && show.visible && !!dialog.resourceCounts.count)
            verify(!dialog.showingRules)
            // Counts can arrive before the site panel's first layout pass.
            verify(waitForRendering(stage))
            mouseClick(show)
            tryCompare(dialog, "showingRules", true)
            const details = findChild(dialog.contentItem, "feriaBlockedRule_0")
            tryCompare(details, "text", "localhost")
            compare(dialog.resourceCounts.rules.length, 1)
            const previous = dialog.resourceCounts.count
            verify(!JSON.stringify(dialog.resourceCounts).includes("probe"))
            fetchResult(page, "blocked")
            const again = findChild(dialog.contentItem, "feriaRefreshBlockedHosts")
            again.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryVerify(() => dialog.resourceCounts.count > previous)
            compare(dialog.resourceCounts.count, dialog.resourceCounts.rules[0].blocked)
            stage.Window.window.update()
            verify(waitForRendering(stage))
            shot("blocked-hosts")
            const allow = findChild(dialog.contentItem, "feriaSite_allowTrackers")
            verify(allow && allow.visible)
            allow.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(allow)
            tryVerify(() => !!page.siteOptions.allowTrackers)
            dialog.close()
            fetchResult(page, "ok")
            open("/filters", true)
            const temporary = deck.activeBrowser
            verify(temporary.profileState.filterActive)
            compare(FeriaBrowserPolicy.blockedSiteRequests(temporary).count, 0)
            verify(!FeriaBrowserPolicy.blockedSiteRequests(page).count)
            fetchResult(temporary, "blocked")
            verify(FeriaBrowserPolicy.blockedSiteRequests(temporary).count > 0)
            verify(FeriaAccount.clearBrowserHistory(FeriaAccount.browserGeneration))
            verify(FeriaBrowserPolicy.blockedSiteRequests(temporary).count > 0)
            verify(temporary.changeSite(temporary.siteOrigin, FeriaAccount.browserGeneration, {allowTrackers:true}))
            fetchResult(temporary, "ok")
            verify(deck.activate(regular))
            tryCompare(page, "visible", true)
            compare(FeriaBrowserPolicy.blockedSiteRequests(page).count, 0)
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {}))
            fetchResult(page, "blocked")
            verify(FeriaBrowserPolicy.blockedSiteRequests(page).count > 0)
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            tryVerify(() => !page.profileState.filterActive && !temporary.profileState.filterActive)
            fetchResult(page, "ok")
            verify(FeriaAccount.setBrowserPreference("blockTrackers", true))
            tryVerify(() => page.profileState.filterActive)
            compare(FeriaBrowserPolicy.blockedSiteRequests(page).count, 0)
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
        }
        function clickCookieReview(panel) {
            // Popup.opened can precede the first layout of these adjacent
            // buttons. A click at their shared initial x opens Site storage.
            const cookies = findChild(panel.contentItem, "feriaReviewSiteCookies")
            const storage = findChild(panel.contentItem, "feriaReviewSiteStorage")
            tryVerify(() => cookies.visible && cookies.enabled && storage.visible
                && cookies.x + cookies.width <= storage.x)
            mouseClick(cookies)
            tryVerify(() => !!panel.cookieList)
            tryCompare(panel.cookieList, "busy", false)
        }
        function test_occupiedProfile_data() {
            return [{tag:"button"}, {tag:"shortcut"}, {tag:"close"}]
        }
        function test_occupiedProfile(data) {
            const other = occupied.createObject(stage)
            const url = FixtureUrl + "/profile-recovery"
            let id = ""
            try {
                verify(!!other.instance())
                ignoreWarning(/Unable to create new Profile, as another profile is using the same data path/)
                id = deck.openWebTab(false, true, url)
                verify(!!id)
                tryVerify(() => !!deck.activeEntry && deck.activeEntry.creationSuspended)
                verify(!deck.activeBrowser && !deck.sharedProfile && !deck.privateProfile)
                verify(deck.activeError.includes("profile"))
                compare(FeriaBrowserPolicy.runtimeViewCount, 0)
                compare(FeriaBrowserPolicy.runtimeProfileCount, 0)
                const retry = findChild(host(), "feriaRetryCreation")
                tryCompare(retry, "visible", true)
                tryCompare(retry, "activeFocus", true)
                if (data.tag === "button" && Fixture.evidenceRoot.length) {
                    wait(260)
                    shot("profile-unavailable")
                }
                if (data.tag === "close") {
                    waitForRendering(stage)
                    mouseClick(findChild(host(), "feriaCloseUnavailable"))
                    tryCompare(Sessions, "activeId", "")
                    compare(Sessions.browsers().length, 0)
                    return
                }
                ignoreWarning(/Unable to create new Profile, as another profile is using the same data path/)
                keyClick(Qt.Key_Return)
                verify(retry.visible)
                verify(!deck.activeBrowser && !deck.sharedProfile)
            } finally { other.destroy() }
            tryVerify(() => !Qt.isQtObject(other))
            if (data.tag === "shortcut") keyClick(Qt.Key_F5)
            else mouseClick(findChild(host(), "feriaRetryCreation"))
            tryVerify(() => deck.activeBrowser?.documentReady && String(deck.activeBrowser.url) === url, 15000)
            compare(Sessions.activeId, id)
            compare(Sessions.browsers().length, 1)
            compare(deck.activeBrowser.profile, deck.sharedProfile)
            verify(!deck.activeBrowser.profile.offTheRecord)
            compare(deck.activeError, "")
            verify(!findChild(host(), "feriaRetryCreation").visible)
        }
        function test_cookieProfileRestart() {
            const first = webPage("/saved-cookie")
            verify(js(first, "document.cookie='feria_restart=1; Max-Age=3600; path=/';document.cookie.includes('feria_restart=1')"))
            world.restoreBrowserWorld()
            deck.startQuiescence(false)
            tryCompare(deck, "quiescing", false, 20000)
            tryCompare(FeriaBrowserPolicy, "runtimeProfileCount", 0)
            const next = webPage("/restored-cookie")
            verify(js(next, "document.cookie.includes('feria_restart=1')"))
            const panel = privacy()
            panel.showSite()
            tryCompare(panel, "opened", true)
            clickCookieReview(panel)
            tryCompare(panel.cookieList, "count", 1)
            mouseClick(findChild(panel.contentItem, "feriaDeleteSiteCookies"))
            tryCompare(panel.cookieList, "removed", 1)
            verify(!js(next, "document.cookie.includes('feria_restart=1')"))
        }
        function test_linkPreviewAndSiteInfo() {
            const page = webPage("/site-info")
            const preview = findChild(page, "feriaLinkStatus")
            const security = findChild(host(), "feriaSiteInformation")
            verify(!!preview && !!security)
            verify(security.visible && security.unencrypted && security.helpText.includes("Unencrypted HTTP"))
            tryCompare(preview, "active", true)
            compare(page.documentResponse.type, "text/html", JSON.stringify(page.documentResponse))
            compare(page.documentResponse.status, 200)
            waitForRendering(page)
            mouseMove(page, 330, 90)
            mouseMove(page, 52, 81, 80)
            tryCompare(preview, "destination", FixtureUrl + "/b")
            tryCompare(preview, "visible", true)
            shot("link-preview")
            mouseMove(page, 340, 80)
            tryCompare(preview, "visible", false)
            js(page, "document.querySelector('a').href = '/login?access_token=fixture'")
            mouseMove(page, 52, 81, 80)
            tryCompare(preview, "destination", FixtureUrl + "/…")
            mouseClick(security)
            const panel = privacy()
            tryCompare(panel, "opened", true)
            const response = findChild(panel.contentItem, "feriaDocumentResponse")
            verify(response.visible && response.text.includes("text/html"), response.text)
            shot("link-info")
            panel.close()
            tryCompare(panel, "visible", false)
            mouseMove(page, 340, 80)
            mouseMove(page, 52, 81, 80)
            tryCompare(preview, "visible", true)
            webPage("/next-tab", true)
            tryCompare(preview, "active", false)
            compare(preview.destination, "")
        }
        function storagePanel() {
            const panel = privacy()
            panel.showSite()
            tryCompare(panel, "opened", true)
            const action = findChild(panel.contentItem, "feriaReviewSiteStorage")
            verify(action.visible && action.enabled)
            waitForRendering(stage)
            mouseClick(action)
            const inspector = findChild(panel.contentItem, "feriaSiteStorage")
            tryCompare(inspector, "active", true)
            tryCompare(inspector, "busy", false, 15000)
            waitForRendering(stage)
            return inspector
        }
        function pressStorage(name) {
            const action = findChild(privacy().contentItem, "feriaSiteStorage" + name)
            verify(action && action.visible && action.enabled, name)
            waitForRendering(stage)
            action.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(action)
            if (name === "Confirm")
                tryCompare(findChild(privacy().contentItem, "feriaSiteStorage"), "confirming", false)
        }
        function test_siteStorageReview() {
            const page = webPage("/offline-reader")
            const id = Sessions.activeId
            verify(js(page, `(() => {
                localStorage.fixture = 'local kept'
                sessionStorage.fixture = 'session kept'
                document.cookie = 'reader=kept; path=/'
                window.readyForReview = 'pending'
                const db = new Promise((ok, fail) => {
                    const request = indexedDB.open('disposable-example', 1)
                    request.onsuccess = () => { request.result.close(); ok() }
                    request.onerror = fail
                })
                Promise.all([db, caches.open('offline-shelf'),
                    navigator.serviceWorker.register('/storage-worker.js', {scope:'/fixture-scope/'})])
                    .then(() => window.readyForReview = 'ready', e => window.readyForReview = e.name)
                return true
            })()`))
            tryVerify(() => js(page, "window.readyForReview") !== "pending", 10000)
            compare(js(page, "window.readyForReview"), "ready")
            const otherId = deck.openWebTab(false, true, FixtureUrl.replace("127.0.0.1", "localhost") + "/neighbor")
            tryCompare(Sessions, "activeId", otherId)
            const other = deck.activeBrowser
            tryVerify(() => other?.documentReady && !other.loading, 15000)
            verify(js(other, "localStorage.fixture='neighbor';true"))
            const secret = webPage("/local-private", true)
            const privateId = Sessions.activeId
            verify(js(secret, "localStorage.fixture='private';true"))
            verify(deck.activate(id))
            tryVerify(() => page.documentReady && page.visible)
            const inspector = storagePanel()
            for (const name of ["local", "session", "databases", "caches", "workers"])
                compare(inspector.counts[name], 1, name)
            verify(inspector.usage >= 0)
            compare(inspector.categories, 0)
            verify(!js(page, "'__feriaSiteStorage' in globalThis"))
            verify(!JSON.stringify(inspector.counts).includes("disposable-example"))
            shot("site-storage")
            pressStorage("_databases")
            pressStorage("_caches")
            pressStorage("_workers")
            compare(inspector.categories, 3)
            pressStorage("Request")
            tryCompare(inspector, "confirming", true)
            shot("site-storage-confirm")
            pressStorage("Cancel")
            compare(inspector.counts.databases, 1)
            compare(inspector.categories, 3)
            pressStorage("Request")
            pressStorage("Confirm")
            tryCompare(inspector, "busy", false, 15000)
            for (const key of ["databases", "caches", "workers"]) compare(inspector.counts[key], 0, key)
            verify(inspector.status.includes("removed"))
            verify(js(page, "localStorage.fixture==='local kept' && sessionStorage.fixture==='session kept'"))
            pressStorage("_session")
            pressStorage("Request")
            pressStorage("Confirm")
            tryCompare(inspector, "busy", false, 15000)
            verify(js(page, "localStorage.fixture==='local kept' && !sessionStorage.length"))
            pressStorage("_local")
            pressStorage("Request")
            pressStorage("Confirm")
            tryCompare(inspector, "busy", false, 15000)
            verify(js(page, "!localStorage.length && document.cookie.includes('reader=kept')"))
            mouseClick(findChild(privacy().contentItem, "feriaBackToSite"))
            tryCompare(inspector, "active", false)
            compare(inspector.owner, null)
            verify(deck.activate(otherId))
            tryCompare(privacy(), "visible", false)
            compare(js(other, "localStorage.fixture"), "neighbor")
            verify(deck.activate(privateId))
            compare(js(secret, "localStorage.fixture"), "private")
            const privatePanel = storagePanel()
            compare(privatePanel.counts.local, 1)
            pressStorage("_local")
            pressStorage("Request")
            verify(deck.activate(id))
            tryCompare(privatePanel, "active", false)
            privatePanel.clearSelected()
            verify(deck.activate(privateId))
            compare(js(secret, "localStorage.fixture"), "private")
        }
        function test_siteStorageBusyDatabase() {
            const page = webPage("/busy-database")
            verify(js(page, "indexedDB.open('busy', 1).onsuccess = e => window.busyDatabase=e.target.result;true"))
            tryVerify(() => js(page, "!!window.busyDatabase"))
            resize(618, 460)
            const inspector = storagePanel()
            compare(inspector.counts.databases, 1)
            pressStorage("_databases")
            pressStorage("Request")
            pressStorage("Confirm")
            tryCompare(inspector, "busy", false, 15000)
            verify(inspector.status.includes("in use"), inspector.status)
            shot("site-storage-busy")
            verify(js(page, "window.busyDatabase.close();true"))
            pressStorage("Refresh")
            tryCompare(inspector, "busy", false, 15000)
            compare(inspector.counts.databases, 0)
        }
        function test_siteStorageChangedDocument() {
            const page = webPage("/change-address")
            verify(js(page, "localStorage.check='kept';true"))
            const inspector = storagePanel()
            pressStorage("_local")
            pressStorage("Request")
            tryCompare(inspector, "confirming", true)
            const document = page.javascriptEpoch
            verify(deck.navigateSession(Sessions.activeId, FixtureUrl + "/next-address"))
            tryVerify(() => page.javascriptEpoch !== document && !page.loading && page.documentReady, 12000)
            tryCompare(inspector, "active", false)
            inspector.clearSelected()
            compare(js(page, "localStorage.check"), "kept")
        }
        function test_cookieReview() {
            const page = webPage("/cookie-source")
            const id = Sessions.activeId
            compare(page.title, "Cookie source")
            verify(js(page, "document.cookie='feria_demo=regular; path=/'; document.cookie.includes('feria_demo=regular')"))
            const neighborId = deck.openWebTab(false, true, FixtureUrl.replace("127.0.0.1", "localhost") + "/other-host")
            tryCompare(Sessions, "activeId", neighborId)
            const neighbor = deck.activeBrowser
            tryVerify(() => neighbor.documentReady && !neighbor.loading, 15000)
            verify(js(neighbor, "document.cookie='feria_demo=neighbor; path=/'; document.cookie.includes('feria_demo=neighbor')"))
            const secret = webPage("/private-host", true)
            const privateId = Sessions.activeId
            verify(js(secret, "document.cookie='feria_demo=private; path=/'; document.cookie.includes('feria_demo=private')"))
            const panel = privacy()
            function review(total) {
                panel.showSite()
                tryCompare(panel, "opened", true)
                clickCookieReview(panel)
                tryCompare(panel.cookieList, "count", total)
                compare(panel.cookieList.shared, 0)
            }
            review(1)
            verify(deck.activate(id))
            tryCompare(panel, "visible", false)
            tryCompare(panel, "cookieList", null)
            tryVerify(() => page.visible && page.documentReady)
            review(2)
            shot("cookie-host")
            const erase = findChild(panel.contentItem, "feriaDeleteSiteCookies")
            tryCompare(erase, "enabled", true)
            mouseClick(erase)
            tryCompare(panel.cookieList, "removed", 2, 10000)
            tryCompare(panel.cookieList, "pending", 0)
            tryCompare(panel.cookieList, "count", 0)
            mouseClick(findChild(panel.contentItem, "feriaBackToSite"))
            tryCompare(panel, "cookieList", null)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            verify(!js(page, "document.cookie.includes('feria_demo=regular')"))
            verify(deck.navigateSession(id, FixtureUrl + "/cookie-check"))
            tryCompare(page, "title", "absent", 10000)
            verify(deck.activate(neighborId))
            verify(js(neighbor, "document.cookie.includes('feria_demo=neighbor')"))
            verify(deck.activate(privateId))
            verify(js(secret, "document.cookie.includes('feria_demo=private')"))
            review(1)
            verify(deck.closePage(privateId))
            tryCompare(panel, "cookieList", null)
            tryVerify(() => !deck.entries[privateId], 15000)
        }
        function test_sharedCookieChoice() {
            const parent = "feria-probe.localhost"
            const url = FixtureUrl.replace("127.0.0.1", "one." + parent)
            const id = deck.openWebTab(false, true, url + "/inside/details")
            tryCompare(Sessions, "activeId", id)
            const page = deck.activeBrowser
            tryCompare(page, "title", "Fixture /inside/details", 20000)
            tryVerify(() => page.documentReady && !page.loading)
            // Leave the same-named parent cookie alone until explicitly selected.
            verify(js(page, "document.cookie='common_demo=host; path=/'; true"))
            verify(js(page, "document.cookie='common_demo=nested; path=/inside'; true"))
            verify(js(page, "document.cookie='common_demo=shared; path=/; domain=feria-probe.localhost'; true"))
            const seen = value => js(page, "document.cookie.includes('common_demo=" + value + "')")
            verify(seen("host") && seen("nested") && seen("shared"))
            const panel = privacy()
            panel.showSite()
            tryCompare(panel, "opened", true)
            clickCookieReview(panel)
            compare(panel.cookieList.count, 3)
            compare(panel.cookieList.shared, 1)
            const button = findChild(panel.contentItem, "feriaDeleteSiteCookies")
            const shared = findChild(panel.contentItem, "feriaIncludeSharedCookies")
            verify(shared.visible && !shared.checked)
            compare(button.text, "Remove selected (2)")
            mouseClick(button)
            tryCompare(panel.cookieList, "removed", 2, 10000)
            tryCompare(panel.cookieList, "count", 1)
            verify(!seen("host") && !seen("nested") && seen("shared"))
            tryCompare(button, "enabled", false)
            tryCompare(shared, "enabled", true)
            waitForRendering(stage)
            mouseClick(shared)
            tryCompare(shared, "checked", true)
            tryCompare(button, "enabled", true)
            compare(button.text, "Remove selected (1)")
            shot("cookie-shared")
            mouseClick(button)
            tryCompare(panel.cookieList, "count", 0, 10000)
            compare(panel.cookieList.removed, 1)
            verify(!seen("shared"))
        }
        function test_securePages() {
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            const page = webPage("/secure-switch")
            const id = Sessions.activeId
            const profile = page.profile
            const localAlias = FixtureUrl.replace("127.0.0.1", "feria-probe.localhost")
            // A .localhost subdomain reaches only the loopback fixture but is
            // not the explicit bare localhost exemption used for development.
            const initial = localAlias + "/plain-counter-before"
            verify(deck.navigateSession(id, initial))
            tryVerify(() => page.documentReady && !page.loading && String(page.url) === initial
                      && page.title === "Fixture /plain-counter-before", 18000)
            compare(Fixture.plainRequestsFor("/plain-counter-before"), 1)
            verify(!page.profileState.securePages)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            const toggle = tool("feriaSecurePages")
            toggle.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(toggle)
            tryCompare(page.profileState, "securePages", true)
            verify(!page.profileState.filterActive)
            compare(String(page.url), initial)
            menu().close()
            tryCompare(menu(), "visible", false)
            function stats(p) { return FeriaBrowserPolicy.pageTransportCounts(p) }
            compare(stats(profile).upgraded, 0)
            verify(deck.navigateSession(id, localAlias + "/plain-counter-upgrade"))
            tryVerify(() => stats(profile).upgraded > 0, 15000)
            tryVerify(() => !page.loading, 15000)
            compare(Fixture.plainRequestsFor("/plain-counter-upgrade"), 0)
            // Real POST submissions must never be replayed to a new scheme.
            verify(deck.navigateSession(id, FixtureUrl + "/plain-counter-local"))
            tryVerify(() => page.documentReady && !page.loading && page.title === "Fixture /plain-counter-local", 15000)
            compare(Fixture.plainRequestsFor("/plain-counter-local"), 1)
            const post = localAlias + "/plain-counter-post"
            verify(js(page, "(()=>{const f=document.createElement('form'); f.method='post'; f.action="
                    + JSON.stringify(post) + ";document.body.appendChild(f);setTimeout(()=>f.submit(),30);return true})()"))
            tryVerify(() => stats(profile).refused > 0, 15000)
            compare(Fixture.plainRequestsFor("/plain-counter-post"), 0)
            const temporary = webPage("/secure-private", true)
            verify(temporary.profileState.securePages)
            compare(stats(temporary.profile).upgraded, 0)
            compare(stats(temporary.profile).refused, 0)
            verify(FeriaAccount.setBrowserPreference("blockTrackers", true))
            tryVerify(() => page.profileState.filterActive && page.profileState.securePages)
            verify(FeriaAccount.setBrowserPreference("securePages", false))
            tryVerify(() => !page.profileState.securePages && !temporary.profileState.securePages)
            verify(page.profileState.filterActive)
            verify(deck.navigateSession(Sessions.activeId, localAlias + "/plain-counter-after"))
            tryVerify(() => temporary.documentReady && temporary.title === "Fixture /plain-counter-after", 15000)
            compare(Fixture.plainRequestsFor("/plain-counter-after"), 1)
        }
        function test_webSpelling() {
            const language = "en_US"
            if (!FeriaBrowserPolicy.spellDictionaries().includes(language))
                skip("An English (US) Qt dictionary is unavailable on this kit.")
            const page = webPage("/spelling")
            const profile = page.profile
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            tool("feriaFindSetting").text = "spelling"
            const choices = tool("feriaSpellLanguage")
            compare(choices.currentText, "Off")
            const target = choices.values.indexOf(language)
            verify(target > 0)
            choices.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(choices)
            keyClick(Qt.Key_Home)
            for (let i = 0; i < target; ++i) keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(choices, "currentText", "English (US)")
            waitForRendering(stage)
            shot("spelling-settings")
            menu().close()
            tryCompare(menu(), "visible", false)
            tryCompare(profile, "spellCheckEnabled", true)
            compare(profile.spellCheckLanguages[0], language)
            verify(js(page, "document.body.innerHTML='<textarea lang=en-US spellcheck=true id=spell style=\"position:fixed;left:30px;top:32px;width:480px;height:128px;font:28px monospace;\"></textarea>';true"))
            waitForRendering(page)
            page.forceActiveFocus()
            mouseClick(page, 58, 52)
            tryVerify(() => js(page, "document.activeElement.id") === "spell")
            for (const letter of "speling ") keyClick(letter)
            tryVerify(() => js(page, "document.querySelector('#spell').value") === "speling ")
            for (let cycle = 0; cycle < 12; ++cycle) {
                wait(550)
                mouseClick(page, 61, 52, Qt.RightButton)
                tryCompare(page.pageMenu, "visible", true)
                if (page.pageMenu.corrections.length) break
                page.pageMenu.cancel()
                tryCompare(page.pageMenu, "visible", false)
            }
            const idx = page.pageMenu.corrections.indexOf("spelling")
            verify(idx >= 0)
            const action = page.pageMenu.entry("feriaSpellSuggestion_" + idx)
            verify(action && action.visible && action.enabled)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "spelling.png"))
            mouseClick(action)
            tryCompare(page.pageMenu, "visible", false)
            tryVerify(() => js(page, "document.querySelector('#spell').value.trim()") === "spelling")
            verify(FeriaAccount.setBrowserPreference("spellLanguage", ""))
            tryCompare(profile, "spellCheckEnabled", false)
        }
        function test_languagesAndKeyboard() {
            const page = webPage("/use-arrows")
            const id = Sessions.activeId
            const original = page.profile.httpAcceptLanguage
            verify(!page.settings.spatialNavigationEnabled)
            verify(page.settings.readingFromCanvasEnabled)
            verify(page.changeSite(page.siteOrigin, FeriaAccount.browserGeneration, {noCanvasRead:true}))
            tryCompare(page.settings, "readingFromCanvasEnabled", false)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            function select(name) {
                const control = tool(name)
                control.forceActiveFocus()
                waitForRendering(stage)
                mouseClick(control)
                tryCompare(control, "checked", true)
            }
            select("feriaArrowNavigation")
            select("feriaStillImages")
            const tags = tool("feriaSiteLanguages")
            tags.forceActiveFocus()
            tags.text = "te-IN, hi, en-US"
            keyClick(Qt.Key_Return)
            tryCompare(page.profile, "httpAcceptLanguage", "te-IN,hi,en-US")
            shot("preferences-language")
            menu().close()
            tryCompare(menu(), "visible", false)
            tryCompare(page.settings, "spatialNavigationEnabled", true)
            compare(page.settings.imageAnimationPolicy, WebEngineSettings.ImageAnimationPolicy.Disallow)
            verify(js(page, "document.body.innerHTML = '<button id=first>First</button><button id=second>Second</button>'; document.querySelector('#first').focus(); true"))
            page.forceActiveFocus()
            tryCompare(page, "activeFocus", true)
            tryVerify(() => js(page, "document.activeElement.id") === "first")
            waitForRendering(stage)
            keyClick(Qt.Key_Right)
            tryVerify(() => js(page, "document.activeElement.id") === "second")
            verify(deck.navigateSession(id, FixtureUrl + "/site-languages"))
            tryCompare(page, "title", "preferred", 15000)
            const other = webPage("/site-languages", true)
            compare(other.title, "preferred")
            verify(other.settings.readingFromCanvasEnabled)
            verify(other.settings.spatialNavigationEnabled)
            verify(FeriaAccount.setBrowserPreference("siteLanguages", ""))
            tryCompare(page.profile, "httpAcceptLanguage", original)
            tryCompare(other.profile, "httpAcceptLanguage", original)
            verify(FeriaAccount.setBrowserPreference("stillImages", false))
            tryCompare(other.settings, "imageAnimationPolicy", WebEngineSettings.ImageAnimationPolicy.Allow)
        }
        function test_searchSettings() {
            const page = webPage("/settings")
            const site = FixtureUrl + "/sensitive-home-field"
            verify(FeriaAccount.setBrowserPreference("homePage", site))
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const input = tool("feriaFindSetting")
            const picker = tool("feriaSettingCategory")
            const list = tool("feriaBrowserPreferences")
            const all = list.results.length
            verify(all >= 10)
            tryCompare(input, "activeFocus", true)
            input.text = "third party cookies"
            tryVerify(() => list.results.length === 1)
            compare(list.results[0].title, "Privacy and security")
            verify(!findChild(menu().contentItem, "feriaHomePageField").visible)
            waitForRendering(stage)
            shot("settings-search")
            keyClick(Qt.Key_Return)
            const cookies = tool("feriaThirdPartyCookies")
            tryCompare(cookies, "activeFocus", true)
            keyClick(Qt.Key_Space)
            tryVerify(() => FeriaAccount.browserPreferences.blockThirdPartyCookies === true)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(input, "activeFocus", true)
            compare(input.selectedText, input.text)
            input.text = "sensitive-home-field"
            tryVerify(() => !list.results.length)
            verify(tool("feriaNoSettings"))
            keyClick(Qt.Key_Escape)
            tryCompare(input, "text", "")
            verify(menu().opened)
            compare(list.results.length, all)
            resize(600, 480)
            picker.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryVerify(() => list.results.length === 1 && list.results[0].title === "Search")
            keyClick(Qt.Key_Down)
            tryVerify(() => list.results.length === 1 && list.results[0].title === "Performance")
            waitForRendering(stage)
            shot("settings-category")
            mouseClick(tool("feriaShowAllSettings"))
            tryCompare(input, "activeFocus", true)
            compare(list.results.length, all)
            input.text = "mute site"
            keyClick(Qt.Key_Down)
            const mute = tool("feriaMuteSites")
            tryCompare(mute, "activeFocus", true)
            keyClick(Qt.Key_Space)
            tryCompare(page, "audioMuted", true)
            menu().close()
            tryCompare(menu(), "visible", false)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            compare(input.text, "")
            compare(list.results.length, all)
            compare(tool("feriaHomePageField").text, site)
            compare(tool("feriaMuteSites").checked, true)
        }
        function embeddedCookieProbe(page, expected) {
            const childUrl = FixtureUrl.replace("127.0.0.1", "localhost") + "/cookie-frame"
            verify(js(page, `(() => {
                const frame = document.createElement("iframe");
                window.frameResult = "";
                window.onmessage = event => {
                    if (event.source !== frame.contentWindow) return;
                    window.frameResult = event.data;
                    frame.remove();
                };
                frame.src = "${childUrl}";
                document.body.appendChild(frame);
                return true;
            })()`))
            let report = ""
            tryVerify(() => {
                report = js(page, "window.frameResult")
                return !!report
            }, 15000)
            compare(report, expected ? "true,true" : "false,false")
            verify(js(page, "document.cookie='top_test=ok; Path=/';document.cookie.includes('top_test=ok')"))
        }
        function test_crossSiteCookies() {
            const page = webPage("/cookie-top")
            const id = Sessions.activeId
            const panel = privacy()
            function change(reset) {
                panel.showSite()
                tryCompare(panel, "opened", true)
                const option = findChild(panel.contentItem, "feriaSite_blockThirdPartyCookies")
                const inherit = findChild(panel.contentItem, "feriaInherit_blockThirdPartyCookies")
                const action = reset ? inherit : option
                verify(action.visible)
                action.forceActiveFocus()
                tryCompare(action, "activeFocus", true)
                keyClick(Qt.Key_Space)
                tryCompare(inherit, "visible", !reset)
                panel.close()
                tryCompare(panel, "visible", false)
            }
            embeddedCookieProbe(page, true)
            verify(FeriaAccount.setBrowserPreference("blockThirdPartyCookies", true))
            tryCompare(deck.regularOwner, "cookieFilterActive", true)
            embeddedCookieProbe(page, false)
            change(false)
            compare(FeriaAccount.browserSites[FixtureUrl].blockThirdPartyCookies, false)
            embeddedCookieProbe(page, true)
            const temporary = webPage("/private-cookie-top", true)
            verify(temporary.siteFlag("blockThirdPartyCookies"))
            embeddedCookieProbe(temporary, false)
            change(false)
            embeddedCookieProbe(temporary, true)
            verify(deck.activate(id))
            tryCompare(deck, "activeBrowser", page)
            change(true)
            embeddedCookieProbe(page, false)
            verify(!temporary.siteFlag("blockThirdPartyCookies"))
            verify(FeriaAccount.setBrowserPreference("blockThirdPartyCookies", false))
            embeddedCookieProbe(page, true)
            change(false)
            compare(FeriaAccount.browserSites[FixtureUrl].blockThirdPartyCookies, true)
            embeddedCookieProbe(page, false)
            change(true)
            embeddedCookieProbe(page, true)
        }
        function test_preferencesAndCookies() {
            const a = open("/prefs")
            const page = deck.activeBrowser
            compare(page.freezeDelay, 30000)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const settings = tool("feriaBrowserPreferences")
            tryCompare(menu(), "width", stage.width)
            const delay = tool("feriaBrowserDiscardDelay")
            compare(delay.currentText, "Never")
            delay.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryCompare(page, "discardDelay", 300000)
            keyClick(Qt.Key_Up)
            tryCompare(page, "discardDelay", 0)
            const thirdParty = tool("feriaThirdPartyCookies")
            thirdParty.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(thirdParty)
            tryCompare(deck.regularOwner, "cookieFilterActive", true)
            verify(FeriaAccount.browserPreferences.blockThirdPartyCookies)
            compare(js(page, "document.cookie='feriaFixture=regular; path=/'; document.cookie.includes('feriaFixture=regular')"), true)
            const permission = page.profile.queryPermission(page.url, WebEnginePermission.PermissionType.Geolocation)
            verify(permission.isValid)
            permission.deny()
            tryVerify(() => page.profile.listPermissionsForOrigin(page.url).length > 0)
            verify(FeriaAccount.setBrowserPreference("freezeDelay", 300))
            tryCompare(page, "freezeDelay", 300000)
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {keepAwake:true}))
            tryCompare(page, "freezeBackground", false)
            verify(FeriaAccount.setBrowserPreference("defaultZoom", 1.25))
            tryCompare(page, "zoomFactor", 1.25)
            verify(FeriaAccount.setBrowserPreference("smoothScroll", true))
            tryCompare(page.settings, "scrollAnimatorEnabled", true)
            const directory = tool("feriaDownloadDirectory")
            directory.forceActiveFocus()
            directory.text = "//remote/share"
            keyClick(Qt.Key_Return)
            verify(!FeriaAccount.browserPreferences.downloadFolder)
            directory.text = Fixture.downloadRoot
            keyClick(Qt.Key_Return)
            compare(page.profile.downloadPath.replace(/\\/g, "/"), Fixture.downloadRoot.replace(/\\/g, "/"))
            compare(directory.text.replace(/\\/g, "/"), Fixture.downloadRoot.replace(/\\/g, "/"))
            settings.contentY = 0
            wait(150)
            shot("preferences")
            settings.contentY = Math.max(0, settings.contentHeight - settings.height)
            waitForRendering(stage)
            const home = tool("feriaHomePageField")
            home.text = FixtureUrl + "/chosen-home"
            mouseClick(tool("feriaSaveHomePage"))
            tryVerify(() => FeriaAccount.browserPreferences.homePage === FixtureUrl + "/chosen-home")
            shot("preferences-downloads")
            menu().close()
            const secret = open("/private", true)
            const temporary = deck.activeBrowser
            verify(temporary.profileState.cookieFilterActive)
            compare(js(temporary, "document.cookie='feriaFixture=temporary; path=/'; document.cookie.includes('feriaFixture=temporary')"), true)
            verify(!FeriaBrowserPolicy.requestCookieDeletion(temporary.profile))
            verify(deck.activate(a))
            tryCompare(world, "hostSessionId", a)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            verify(dialog.permissions.length > 0)
            dialog.close()
            dialog.showData()
            tryCompare(dialog, "opened", true)
            waitForRendering(stage)
            mouseClick(findChild(dialog.contentItem, "feriaDataPeriod_4"))
            tryCompare(dialog, "allTime", true)
            waitForRendering(stage)
            const cookies = findChild(dialog.contentItem, "feriaClearCookies")
            const grants = findChild(dialog.contentItem, "feriaClearPermissions")
            mouseClick(cookies)
            mouseClick(grants)
            verify(cookies.checked && grants.checked)
            mouseClick(findChild(dialog.contentItem, "feriaPrivacyApply"))
            tryVerify(() => dialog.notice.includes("Cookie removal requested"))
            tryVerify(() => !js(page, "document.cookie.includes('feriaFixture=regular')"), 10000)
            tryVerify(() => page.profile.listPermissionsForOrigin(page.url).length === 0)
            dialog.close()
            verify(deck.activate(secret))
            tryCompare(world, "hostSessionId", secret)
            compare(js(temporary, "document.cookie.includes('feriaFixture=temporary')"), true)
        }
        function test_mediaCommandCallbacks() {
            const page = webPage("/callback-commands")
            tryCompare(page, "pendingJavaScript", 0)
            verify(js(page, "delete window.__feriaRequestToken; true"))
            const before = page.javascriptTicketSerial
            page.cancelMediaResume(true)
            page.applyPresentationActivity()
            compare(page.javascriptTicketSerial, before, "Media commands need no engine callback")
            compare(page.pendingJavaScript, 0)
            verify(page.runtime.drained(page))
            // A subsequent read travels through the same renderer queue.
            verify(js(page, "Number.isFinite(window.__feriaRequestToken)"))
            verify(page.javascriptTicketSerial > before)
            tryCompare(page, "pendingJavaScript", 0)
        }
        function test_busyRendererBoundsAutomaticPolling() {
            const id = open("/waiting")
            const page = deck.entries[id].browser
            const requests = page.browserRequests
            tryCompare(page, "pendingJavaScript", 0, 10000)
            let completed = false
            verify(page.evaluateJavaScript("window.alert('Waiting for your answer');true",
                function(done) { completed = done === true }))
            tryVerify(() => requests.current && requests.pageDialog, 10000)
            const prompt = requests.current.id
            // Leave the active renderer waiting across both the 1.5s
            // presentation interval and the 2s media interval.
            wait(3200)
            const pending = page.pendingJavaScript
            verify(requests.answer(prompt, true))
            tryVerify(() => completed && page.pendingJavaScript === 0, 10000)
            compare(pending, 1, "No background scripts should queue behind a blocking alert")
        }
        function webPage(path, privateMode) {
            const id = deck.openWebTab(!!privateMode, true, FixtureUrl + path)
            verify(!!id)
            tryCompare(Sessions, "activeId", id)
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady
                && !deck.activeBrowser.loading && !deck.activeBrowser.replacementLoadPending, 15000)
            return deck.activeBrowser
        }
        function historyHop(page, path, action) {
            const generation = page.navigationGeneration
            page.forceActiveFocus()
            action()
            tryVerify(() => page.navigationGeneration > generation && page.documentReady
                && !page.loading && !page.replacementLoadPending && String(page.url) === FixtureUrl + path, 15000)
            tryVerify(() => Object.keys(page.pendingNavOps).length === 0)
            compare(deck.activeEntry.errorText, "")
            compare(Sessions.get(Sessions.activeId).target.url, FixtureUrl + path)
        }
        function test_fastHistory_data() {
            return [{tag:"default",cache:false}, {tag:"enabled",cache:true}]
        }
        function test_fastHistory(data) {
            const first = "/plain-counter/history-" + Number(data.cache)
            const page = webPage(first)
            verify(!page.settings.backForwardCacheEnabled)
            if (data.cache) {
                keyClick(Qt.Key_Comma, Qt.ControlModifier)
                tryCompare(menu(), "opened", true)
                tool("feriaFindSetting").text = "back forward"
                const fast = tool("feriaFastHistory")
                tryVerify(() => fast.visible && !fast.checked)
                waitForRendering(stage)
                shot("fast-history")
                mouseClick(fast)
                tryCompare(page.settings, "backForwardCacheEnabled", true)
                menu().close()
                tryCompare(menu(), "visible", false)
            }
            const one = "window.draft='first';window.addEventListener('pageshow',e=>window.persisted=e.persisted);window.draft"
            compare(js(page, one), "first")
            historyHop(page, "/reading", () => host().navigate(FixtureUrl + "/reading"))
            compare(js(page, one.replace("first","second")), "second")
            historyHop(page, first, () => keyClick(Qt.Key_Left, Qt.AltModifier))
            compare(js(page, "window.draft || 'empty'"), data.cache ? "first" : "empty")
            compare(js(page, "!!window.persisted"), data.cache)
            compare(page.fromHistoryCache, data.cache)
            if (data.cache) compare(Fixture.plainRequestsFor(first), 1)
            compare(page.documentResponse.status, 200)
            compare(page.documentResponse.type, "text/html")
            verify(!page.formSubmission)
            historyHop(page, "/reading", () => keyClick(Qt.Key_Right, Qt.AltModifier))
            compare(js(page, "window.draft || 'empty'"), data.cache ? "second" : "empty")
            compare(page.fromHistoryCache, data.cache)
            historyHop(page, first, () => keyClick(Qt.Key_Left, Qt.AltModifier))
            compare(page.fromHistoryCache, data.cache)
            compare(js(page, "window.draft || 'empty'"), data.cache ? "first" : "empty")
            historyHop(page, first, () => keyClick(Qt.Key_F5))
            verify(!page.fromHistoryCache)
            compare(js(page, "window.draft || 'empty'"), "empty")
            if (data.cache) {
                verify(FeriaAccount.setBrowserPreference("historyCache", false))
                tryCompare(page.settings, "backForwardCacheEnabled", false)
            }
        }
        function test_fastHistoryBoundaries() {
            verify(FeriaAccount.setBrowserPreference("historyCache", true))
            const privatePage = webPage("/private", true)
            verify(!privatePage.settings.backForwardCacheEnabled)
            open("/service")
            verify(!deck.activeBrowser.settings.backForwardCacheEnabled)
            const page = webPage("/submit")
            verify(page.settings.backForwardCacheEnabled)
            historyHop(page, "/post", () => page.evaluateJavaScript("document.forms[0].target='_self';document.forms[0].submit()"))
            verify(page.formSubmission)
            compare(js(page, "window.postBody"), "marker=original-post-body")
            historyHop(page, "/other", () => host().navigate(FixtureUrl + "/other"))
            verify(!page.formSubmission)
            historyHop(page, "/post", () => keyClick(Qt.Key_Left, Qt.AltModifier))
            verify(page.formSubmission && page.loadedFromForm)
            deck.persistTabs()
            verify(FeriaAccount.browserTabs.some(row => row.url.endsWith("/post") && !row.resumeOnOpen))
            // A page cannot claim a cache hit by setting a same-named function
            // in its script world or dispatching a synthetic pageshow.
            verify(js(page, "globalThis.__feriaPageReturn=()=>({url:location.href,form:false});"
                + "dispatchEvent(new PageTransitionEvent('pageshow',{persisted:true})); true"))
            let value = "waiting"
            verify(page.evaluateJavaScript("globalThis.__feriaPageReturn()", result => value = result, WebEngineScript.ApplicationWorld))
            tryVerify(() => value !== "waiting")
            verify(!value)
            const generation = page.navigationGeneration
            host().navigate(FixtureUrl.replace("http://", "https://") + "/no-tls")
            tryVerify(() => page.navigationGeneration > generation && !page.loading
                && !page.replacementLoadPending && deck.activeEntry.errorText.length > 0, 15000)
            verify(!page.documentReady && !page.fromHistoryCache)
        }
        function test_memorySaver() {
            const page = webPage("/idle")
            const a = Sessions.activeId
            const generation = page.navigationGeneration
            compare(page.discardDelay, 0)
            verify(!page.canUnload)
            compare(js(page, "window.sessionMarker = 63"), 63)
            const current = webPage("/foreground")
            const b = Sessions.activeId
            verify(!current.canUnload)
            tryVerify(() => page.canUnload, 15000)
            keyClick(Qt.Key_Escape, Qt.ShiftModifier)
            const panel = findChild(host(), "feriaTaskManager")
            tryCompare(panel, "opened", true)
            const i = panel.rows.findIndex(row => row.id === a)
            const button = findChild(panel.contentItem, "feriaUnloadTab_" + i)
            tryCompare(button, "enabled", true)
            verify(button.visible)
            mouseClick(button)
            tryCompare(page, "discarded", true, 10000)
            tryVerify(() => findChild(panel.contentItem, "feriaUnloadTab_" + i)?.text === "Reload")
            compare(findChild(panel.contentItem, "feriaTaskState_" + i).unloaded, true)
            verify(!page.documentReady)
            compare(Sessions.activeId, b)
            compare(String(page.url), FixtureUrl + "/idle")
            shot("memory-saver")
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            verify(deck.activate(a))
            tryVerify(() => page.documentReady && !page.loading && page.navigationGeneration > generation, 15000)
            compare(js(page, "window.sessionMarker"), 0)
            compare(js(page, "document.title"), "Fixture /idle")
            tryCompare(host(), "pageTitle", "Fixture /idle")
            const reloaded = page.navigationGeneration
            keyClick(Qt.Key_R, Qt.ControlModifier)
            tryVerify(() => page.documentReady && !page.loading && page.navigationGeneration > reloaded, 15000)
            tryCompare(host(), "pageTitle", "Fixture /idle")
            verify(deck.activate(b))
            tryVerify(() => page.canUnload, 15000)
            verify(page.freezeNow())
            tryVerify(() => page.canUnload)
            verify(page.unloadIdle())
            tryCompare(page, "discarded", true, 10000)
            let restarted = false
            page.started.connect(() => restarted = true)
            verify(deck.closePage(a))
            tryVerify(() => !deck.entries[a])
            compare(Sessions.activeId, b)
            verify(!restarted)
            compare(deck.closedTabs[0].url, FixtureUrl + "/idle")
        }
        function test_memorySaverSafety() {
            verify(!FeriaBrowserPolicy.canReloadAutomatically("https://username@example.com/"))
            verify(!FeriaBrowserPolicy.canReloadAutomatically("https://example.com/oauth/authorize"))
            verify(!FeriaBrowserPolicy.canReloadAutomatically("https://example.com/?signature=sample"))
            verify(!FeriaBrowserPolicy.canReloadAutomatically("https://example.com/#access_token=sample"))
            verify(!FeriaBrowserPolicy.canReloadAutomatically("about:blank"))
            const draft = webPage("/draft")
            const a = Sessions.activeId
            compare(js(draft, "document.body.appendChild(document.createElement('textarea')).value = 'private draft'"), "private draft")
            const secret = webPage("/private", true)
            const submitted = webPage("/submit")
            submitted.evaluateJavaScript("document.forms[0].target='_self'; document.forms[0].submit()")
            tryVerify(() => String(submitted.url) === FixtureUrl + "/post" && !submitted.loading)
            verify(submitted.formSubmission)
            const provider = open("/provider")
            webPage("/now")
            tryVerify(() => draft.canUnload, 15000)
            verify(!secret.canUnload && !submitted.canUnload && !deck.browserForSession(provider).canUnload)
            verify(Sessions.organizeBrowser(a, true, ""))
            tryVerify(() => !draft.canUnload)
            verify(!draft.unloadIdle())
            verify(Sessions.organizeBrowser(a, false, ""))
            tryVerify(() => draft.canUnload)
            verify(draft.unloadIdle())
            tryCompare(draft, "checkingForDiscard", false)
            verify(draft.unloadDeclined && !draft.discarded)
            verify(deck.activate(a))
            compare(js(draft, "document.querySelector('textarea').value"), "private draft")
            // The loopback server streams the WAV without byte ranges. Play
            // silently, then pause it so the page has a real position to lose.
            js(draft, "document.querySelector('textarea').remove(); const sound=document.querySelector('audio'); sound.muted=true; sound.play(); true")
            tryVerify(() => js(draft, "document.querySelector('audio').currentTime > 0.1"))
            verify(js(draft, "document.querySelector('audio').pause(); document.querySelector('audio').currentTime > 0"))
            webPage("/now2")
            tryVerify(() => draft.canUnload)
            verify(draft.unloadIdle())
            tryCompare(draft, "checkingForDiscard", false)
            verify(draft.unloadDeclined && !draft.discarded)
        }
        function test_memorySaverTimer() {
            verify(FeriaAccount.setBrowserPreference("discardDelay", 300))
            const idle = webPage("/automatic")
            compare(idle.discardDelay, 300000)
            const current = webPage("/not-idle")
            idle.discardDelay = 500
            idle.freezeDelay = 150
            tryCompare(idle, "discarded", true, 15000)
            verify(!current.discarded)
            verify(FeriaAccount.setBrowserPreference("discardDelay", 0))
            compare(current.discardDelay, 0)
        }
        function test_taskManager() {
            const a = open("/metrics")
            const page = deck.activeBrowser
            const secret = open("/not-in-samples", true)
            const b = open("/working")
            const current = deck.activeBrowser
            const panel = findChild(host(), "feriaTaskManager")
            verify(!current.canFreezeNow)
            verify(!current.freezeNow())
            keyClick(Qt.Key_Escape, Qt.ShiftModifier)
            tryCompare(panel, "opened", true)
            tryVerify(() => !!panel.samples[a] && !!panel.samples[b], 15000)
            verify(!panel.samples[secret])
            verify(!JSON.stringify(panel.rows).includes("/not-in-samples"))
            compare(panel.rows.length, 2)
            compare(Number(panel.samples[a].pid), Number(page.renderProcessPid))
            verify(Number(panel.samples[a].pid) > 0)
            verify(panel.versions.chromium.length > 0 && panel.versions.webEngine.length > 0)
            if (Qt.platform.os === "windows") {
                verify(Number(panel.samples[a].workingSet) > 0, JSON.stringify(panel.samples[a]))
                tryVerify(() => Number.isFinite(panel.samples[b].cpu), 10000)
                verify(panel.samples[b].cpu >= 0 && panel.samples[b].cpu <= 100)
            }
            tryVerify(() => page.canFreezeNow, 15000)
            const button = findChild(panel.contentItem, "feriaFreezeTab_" + a)
            tryCompare(button, "enabled", true)
            mouseClick(button)
            tryCompare(page, "lifecycleState", WebEngineView.LifecycleState.Frozen)
            compare(current.lifecycleState, WebEngineView.LifecycleState.Active)
            compare(button.text, "Wake")
            shot("tasks")
            mouseClick(button)
            tryCompare(page, "lifecycleState", WebEngineView.LifecycleState.Active)
            tryVerify(() => page.canFreezeNow, 15000)
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {keepAwake:true}))
            tryCompare(button, "enabled", false)
            verify(!page.freezeNow())
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {}))
            tryCompare(button, "enabled", true)
            mouseClick(findChild(panel.contentItem, "feriaFreezeEligible"))
            tryCompare(page, "lifecycleState", WebEngineView.LifecycleState.Frozen)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            compare(Object.keys(panel.samples).length, 0)
            verify(deck.activate(a))
            tryCompare(page, "lifecycleState", WebEngineView.LifecycleState.Active)
            compare(js(page, "document.title"), "Fixture /metrics")
        }
        function sampleVideo(page) {
            tryCompare(page, "title", "Silent video playing", 20000)
            tryVerify(() => js(page, "document.querySelector('video')?.videoWidth===320 && document.querySelector('video').currentTime > 0.05"), 15000)
        }
        function videoWindow(page) {
            const id = Sessions.activeId
            const entry = deck.entries[id]
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            const list = findChild(panel.contentItem, "feriaMediaList")
            tryCompare(list, "count", 1, 13000)
            tryVerify(() => !!findChild(panel.contentItem, "feriaMediaPopOut_0")?.visible)
            const action = findChild(panel.contentItem, "feriaMediaPopOut_0")
            verify(action.enabled)
            waitForRendering(stage)
            shot("float-video-menu")
            mouseClick(action)
            tryVerify(() => entry.hostWindow && entry.hostWindow.visible, 10000)
            const window = entry.hostWindow
            tryCompare(window, "videoReady", true, 11000)
            compare(window.page, page)
            verify(window.floating && window.videoFocused)
            return window
        }
        function greenPlayer(window) {
            const image = grabImage(window.contentItem)
            if (!image || image.width < 120 || image.height < 120) return false
            for (const x of [0.12, 0.88])
                for (const y of [0.35, 0.75]) {
                    const left = Math.round(image.width * x)
                    const top = Math.round(image.height * y)
                    if (image.red(left, top) >= 70 || image.green(left, top) < 115) return false
                }
            return true
        }
        function test_openShadowVideo() {
            const page = webPage("/focus-video-shadow")
            tryCompare(page, "title", "Silent video playing", 15000)
            verify(js(page, "!document.querySelector('video') && movie.getRootNode().host.getRootNode().host.isConnected"))
            keyClick(Qt.Key_MediaPause)
            tryCompare(page, "title", "Silent video paused")
            keyClick(Qt.Key_MediaPlay)
            tryCompare(page, "title", "Silent video playing")
            const win = videoWindow(page)
            tryVerify(() => greenPlayer(win), 6000)
            verify(js(page, `(() => {
                const cover = movie.getRootNode().appendChild(document.createElement('div'))
                cover.style = 'position:fixed;inset:0;background:black;z-index:9'
                return true
            })()`))
            tryCompare(win, "videoFocused", false, 6000)
            verify(win.command("attach"))
            tryVerify(() => page === deck.activeBrowser && page.enabled)
        }
        function test_liveMediaWindow() {
            const page = webPage("/focus-video")
            sampleVideo(page)
            // Build a DVR timeline from the same two-second silent VP8 clip.
            // No remote stream or wall-clock fixture is needed.
            verify(js(page, `(() => {
                movie.pause()
                movie.loop = false
                movie.controls = true
                const live = new MediaSource()
                live.addEventListener('sourceopen', () => {
                    const track = live.addSourceBuffer('video/webm; codecs="vp8"')
                    track.mode = 'sequence'
                    let repeats = 10
                    track.addEventListener('updateend', () => {
                        if (--repeats > 0) { track.appendBuffer(bytes); return }
                        live.duration = Infinity
                        live.setLiveSeekableRange(0, 20)
                        movie.currentTime = 4
                    })
                    track.appendBuffer(bytes)
                }, {once:true})
                movie.src = URL.createObjectURL(live)
                return true
            })()`))
            tryVerify(() => js(page, "movie.readyState >= 2 && movie.duration === Infinity && movie.seekable.end(0) >= 19 && Math.abs(movie.currentTime - 4)<0.1"), 15000)
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            const action = name => findChild(panel.contentItem, "feriaMedia" + name + "_0")
            tryVerify(() => action("Live")?.visible && action("Seek")?.enabled, 10000)
            const seek = action("Seek")
            tryVerify(() => seek.dur >= 19 && Math.abs(seek.shownPos - 4) < 0.2)
            shot("media-live")
            resize(490, 410)
            tryVerify(() => action("Live").visible && action("Live").mapToItem(stage, action("Live").width, 0).x <= stage.width)
            shot("media-live-small")
            seek.forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryVerify(() => js(page, "movie.currentTime > 8 && movie.currentTime < 19"))
            mouseClick(action("Live"))
            tryVerify(() => js(page, "movie.currentTime >= 19"))
            panel.close()
            tryCompare(panel, "visible", false)
            // The same DVR player and clock survive a move to a small window.
            resize(1280, 720)
            verify(js(page, "movie.pause();movie.currentTime=4;movie.volume=0.6;movie.muted=true;true"))
            tryVerify(() => js(page, "movie.readyState>=2 && Math.abs(movie.currentTime-4)<0.1"))
            const win = videoWindow(page)
            const control = name => findChild(win.contentItem, "feriaFloatingVideo" + name)
            win.width = 320
            win.height = 280
            tryCompare(win, "width", 320)
            tryVerify(() => control("Live")?.visible && control("Seek")?.enabled && control("Volume")?.text === "60%")
            tryVerify(() => control("Seek").width > 28 && control("Louder").mapToItem(win.contentItem, control("Louder").width, 0).x <= win.width)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "float-video-live-small.png"))
            const tabMuted = page.audioMuted
            mouseClick(control("Softer"))
            tryCompare(control("Volume"), "text", "50%")
            verify(js(page, "movie.muted && movie.paused && movie.volume===0.5"))
            compare(page.audioMuted, tabMuted)
            keyClick(Qt.Key_Up)
            tryCompare(control("Volume"), "text", "60%")
            control("Seek").forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryVerify(() => js(page, "movie.currentTime>8 && movie.currentTime<19 && movie.paused"))
            mouseClick(control("Live"))
            tryVerify(() => js(page, "movie.currentTime>=19"))
            keyClick(Qt.Key_Escape)
            tryCompare(win, "videoFocused", false)
            tryCompare(control("Seek"), "visible", false)
        }
        function test_floatVideoByContextMenu() {
            const page = webPage("/focus-video")
            const id = Sessions.activeId
            sampleVideo(page)
            page.zoomFactor = 1.25
            tryCompare(page, "zoomFactor", 1.25)
            verify(js(page, `(() => {
                const second = window.second = movie.cloneNode()
                second.id = 'second'
                second.muted = true
                second.volume = 0.7
                second.style.left = '552px'
                second.width = 192
                second.height = 108
                second.src = movie.src
                document.body.appendChild(second)
                return true
            })()`))
            tryVerify(() => js(page, "second.readyState>=2 && second.paused && !movie.paused"), 12000)
            function openPlayerMenu() {
                waitForRendering(page)
                mouseClick(page, 800, 170, Qt.RightButton)
                tryCompare(page.pageMenu, "opened", true)
                const item = page.pageMenu.entry("feriaPageMenuFloatVideo")
                tryVerify(() => item.visible && item.enabled)
                waitForRendering(page)
                return item
            }
            const stale = openPlayerMenu()
            verify(js(page, "second.disablePictureInPicture=true; true"))
            mouseClick(stale)
            tryCompare(page.pageMenu, "visible", false)
            tryVerify(() => !page.pendingJavaScript)
            compare(deck.desktopTabCount, 0)
            mouseClick(page, 800, 170, Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            tryCompare(page, "pendingJavaScript", 0)
            verify(!page.pageMenu.entry("feriaPageMenuFloatVideo").visible)
            keyClick(Qt.Key_Escape)
            tryCompare(page.pageMenu, "visible", false)
            verify(js(page, "second.disablePictureInPicture=false; true"))
            const action = openPlayerMenu()
            shot("video-menu")
            mouseClick(action)
            tryVerify(() => !!deck.entries[id].hostWindow?.videoReady, 12000)
            const win = deck.entries[id].hostWindow
            compare(win.page, page)
            const level = findChild(win.contentItem, "feriaFloatingVideoVolume")
            tryCompare(level, "text", "70%")
            mouseClick(findChild(win.contentItem, "feriaFloatingVideoSofter"))
            tryVerify(() => js(page, "second.volume===0.6 && second.paused && movie.volume===1 && !movie.paused"))
        }
        function test_focusVideo() {
            const page = webPage("/focus-video")
            const id = Sessions.activeId
            sampleVideo(page)
            verify(js(page, "window.marker=42;true"))
            const win = videoWindow(page)
            const surface = findChild(win.contentItem, "feriaFloatingVideo")
            tryCompare(surface, "playing", true)
            waitForRendering(page)
            tryVerify(() => greenPlayer(win), 5000)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "float-video.png"))
            mouseClick(findChild(win.contentItem, "feriaFloatingVideoPlay"))
            tryVerify(() => js(page, "document.querySelector('video').paused"))
            tryCompare(surface, "playing", false)
            keyClick(Qt.Key_Space)
            tryVerify(() => js(page, "!document.querySelector('video').paused"))
            keyClick(Qt.Key_MediaPause)
            tryVerify(() => js(page, "document.querySelector('video').paused"))
            keyClick(Qt.Key_MediaTogglePlayPause)
            tryVerify(() => js(page, "!document.querySelector('video').paused"))
            verify(js(page, "document.querySelector('video').style.left = '214px';true"))
            tryVerify(() => surface.frame && surface.frame.x * page.width > 210)
            win.width = 580
            win.height = 410
            tryVerify(() => win.videoReady && win.width === 580)
            waitForRendering(page)
            tryVerify(() => greenPlayer(win), 5000)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "float-video-moved.png"))
            keyClick(Qt.Key_Escape)
            tryCompare(win, "videoFocused", false)
            tryVerify(() => page.width === win.width)
            compare(js(page,"window.marker"), 42)
            mouseClick(findChild(win.contentItem, "feriaWindowReturn"))
            tryCompare(Sessions, "activeId", id)
            tryVerify(() => deck.activeBrowser === page)
            compare(js(page,"window.marker"), 42)
        }
        function test_focusVideoNavigation() {
            const page = webPage("/floating-navigation")
            sampleVideo(page)
            const popup = videoWindow(page)
            const validity = popup.lease
            verify(popup.command("navigate", FixtureUrl + "/replaced-video"))
            tryCompare(popup, "videoFocused", false)
            tryVerify(() => page.documentReady && !page.loading && page.enabled
                && String(page.url) === FixtureUrl + "/replaced-video", 12000)
            verify(popup.command("attach"))
            tryVerify(() => deck.activeBrowser === page && page.enabled)
            verify(!deck.hostCommand(validity, "reload"))
        }
        function test_focusVideoBoundaries() {
            const page = webPage("/private-clip", true)
            sampleVideo(page)
            verify(js(page,"document.querySelector('video').disablePictureInPicture=true"))
            const panel = findChild(host(), "feriaMediaControls")
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(panel, "opened", true)
            tryCompare(findChild(panel.contentItem,"feriaMediaList"), "count", 1, 12000)
            tryVerify(() => !!findChild(panel.contentItem, "feriaMediaPopOut_0"))
            verify(!findChild(panel.contentItem, "feriaMediaPopOut_0").visible)
            panel.close()
            tryCompare(panel, "visible", false)
            js(page,"document.querySelector('video').disablePictureInPicture=false")
            const win = videoWindow(page)
            verify(win.privateMode)
            js(page,"document.querySelector('video').remove();true")
            tryCompare(win, "videoFocused", false, 6000)
            tryVerify(() => !!win.notice && page.width === win.width)
            compare(FeriaAccount.searchBrowserHistory("private-clip").length, 0)
        }
        function test_mediaCaptionsAndQuality() {
            const page = webPage("/focus-video")
            const id = Sessions.activeId
            sampleVideo(page)
            verify(js(page, `(() => {
                const video = document.querySelector('video')
                const chapter = video.addTextTrack('chapters','Player timeline','en')
                chapter.mode = 'hidden'
                video.addTextTrack('subtitles','Español','es').mode = 'disabled'
                const transient = document.createElement('track')
                transient.kind = 'subtitles'
                transient.label = 'Temporary'
                video.appendChild(transient)
                return true
            })()`))
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            function control(name) { return findChild(panel.contentItem, "feriaMedia" + name + "_0") }
            tryVerify(() => !!control("Captions") && control("Captions").visible)
            const picker = control("Captions")
            tryCompare(picker, "count", 4)
            const first = picker.find("English · en")
            const second = picker.find("Español · es")
            verify(first > 0 && second > 0)
            compare(picker.currentIndex, 0)
            const privateText = JSON.stringify(picker.tracks)
            verify(!privateText.includes("white square") && !privateText.includes("Player timeline"))
            tryVerify(() => control("Quality").text.includes("320 × 180")
                && control("Quality").text.includes("frames"), 8000)
            tryVerify(() => control("Seek").session.bufferedSeconds > 0)
            const modes = "Array.from(document.querySelector('video').textTracks).map(t => t.label + '=' + t.mode).join(' ')"
            function choose(index) {
                mouseClick(picker)
                tryCompare(picker.popup, "opened", true)
                keyClick(Qt.Key_Home)
                for (let n = 0; n < index; ++n) keyClick(Qt.Key_Down)
                keyClick(Qt.Key_Return)
                tryCompare(picker.popup, "visible", false)
                tryCompare(picker, "currentIndex", index)
            }
            choose(first)
            tryVerify(() => js(page, modes).includes("English=showing"))
            tryCompare(page, "title", "Captions visible")
            choose(second)
            tryVerify(() => js(page, modes).includes("Español=showing"))
            verify(js(page, modes).includes("English=disabled"))
            verify(js(page, modes).includes("Player timeline=hidden"))
            shot("media-captions")
            resize(580, 485)
            waitForRendering(stage)
            verify(picker.mapToItem(stage, picker.width, picker.height).x < stage.width)
            shot("media-captions-small")
            choose(0)
            tryVerify(() => !js(page, modes).includes("showing"))
            const removed = picker.tracks.find(track => track.label === "Temporary").id
            const owner = panel.owners[id].key
            verify(js(page, "document.querySelector('track').remove();true"))
            panel.change(id, owner, "caption", removed)
            tryVerify(() => panel.notice.includes("changed"))
            verify(!js(page, modes).includes("showing"))
            verify(js(page, modes).includes("Player timeline=hidden"))
            panel.close()
        }
        function test_mediaSupport() {
            const page = webPage("/simple-media-check", true)
            const address = String(page.url)
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            const button = findChild(panel.contentItem, "feriaMediaSupportToggle")
            const formats = findChild(panel.contentItem, "feriaMediaSupport")
            const list = findChild(panel.contentItem, "feriaMediaFormats")
            compare(list.count, 0)
            mouseClick(button)
            tryCompare(formats, "visible", true)
            tryCompare(list, "count", 10, 10000)
            verify(!!formats.versions.chromium)
            for (let i = 0; i < formats.formats.length; ++i) {
                const type = JSON.stringify(formats.formats[i][1])
                const expected = js(page, "document.createElement('video').canPlayType(" + type + ")")
                compare(formats.results[i][0], expected)
                compare(formats.results[i][1], js(page, "MediaSource.isTypeSupported(" + type + ")"))
            }
            verify(formats.results[0][0] !== "")
            tryVerify(() => findChild(list, "feriaMediaPlayback_0")?.text === "Likely")
            waitForRendering(stage)
            shot("media-formats")
            resize(560, 420)
            waitForRendering(stage)
            verify(list.contentHeight > list.height)
            list.positionViewAtEnd()
            tryVerify(() => findChild(list, "feriaMediaPlayback_9")?.visible)
            shot("media-formats-small")
            mouseClick(button)
            tryCompare(formats, "visible", false)
            compare(list.count, 0)
            compare(String(page.url), address)
            compare(FeriaAccount.searchBrowserHistory("simple-media-check").length, 0)
            mouseClick(button)
            panel.close()
            tryCompare(panel, "visible", false)
            compare(formats.results.length, 0)
        }
        function test_windowMediaKeys() {
            const page = webPage("/evening-audio")
            const keys = findChild(host(), "feriaMediaKeys")
            page.forceActiveFocus()
            tryCompare(keys, "available", true)
            tryVerify(() => js(page, "audio.readyState >= 2 && audio.paused && audio.seekable.length > 0"))
            keyClick(Qt.Key_MediaPlay)
            tryVerify(() => js(page, "!audio.paused && audio.currentTime > 0.1"))
            keyClick(Qt.Key_MediaPlay)
            verify(js(page, "!audio.paused"))
            keyClick(Qt.Key_MediaTogglePlayPause)
            tryVerify(() => js(page, "audio.paused"))
            keyClick(Qt.Key_MediaPause)
            verify(js(page, "audio.paused"))
            const paused = js(page, "audio.currentTime")
            keyClick(Qt.Key_AudioForward)
            tryVerify(() => Math.abs(js(page, "audio.currentTime") - paused - 10) < 0.02)
            keyClick(Qt.Key_AudioRewind)
            tryVerify(() => Math.abs(js(page, "audio.currentTime") - paused) < 0.02)
            keyClick(Qt.Key_MediaTogglePlayPause)
            tryVerify(() => js(page, "!audio.paused"))
            keyClick(Qt.Key_MediaStop)
            tryVerify(() => js(page, "audio.paused && audio.currentTime < 0.01"))
            // A hidden, never-played preload with no controls must not start.
            verify(js(page, "window.dormant=audio.cloneNode();dormant.removeAttribute('controls');"
                + "audio.remove();document.body.append(dormant);true"))
            tryVerify(() => js(page, "dormant.readyState > 0"))
            keyClick(Qt.Key_MediaPlay)
            wait(120)
            verify(js(page, "dormant.paused"))
        }
        function test_mediaKeyScope() {
            const saved = webPage("/evening-audio")
            const secret = webPage("/evening-audio", true)
            const keys = findChild(host(), "feriaMediaKeys")
            tryCompare(keys, "available", true)
            tryVerify(() => js(secret, "audio.readyState >= 2 && audio.paused"))
            secret.forceActiveFocus()
            keyClick(Qt.Key_MediaPlay)
            tryVerify(() => js(secret, "!audio.paused"))
            verify(js(saved, "audio.paused"))
            keyClick(Qt.Key_MediaPause)
            tryVerify(() => js(secret, "audio.paused"))
            keyClick(Qt.Key_H, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            tryCompare(keys, "available", false)
            keyClick(Qt.Key_MediaPlay)
            verify(js(secret, "audio.paused"))
            verify(js(saved, "audio.paused"))
            menu().close()
            tryCompare(keys, "available", true)
            const id = Sessions.activeId
            verify(deck.detachTab(id, false))
            const entry = deck.entries[id]
            tryVerify(() => entry.hostWindow && Fixture.focusWindowMatches(entry.hostWindow))
            const ownKeys = findChild(entry.hostWindow.contentItem, "feriaMediaKeys")
            tryCompare(ownKeys, "available", true)
            secret.forceActiveFocus()
            keyClick(Qt.Key_MediaTogglePlayPause)
            tryVerify(() => js(secret, "!audio.paused"))
            verify(js(saved, "audio.paused"))
            keyClick(Qt.Key_MediaStop)
            tryVerify(() => js(secret, "audio.paused"))
            verify(js(saved, "audio.paused"))
        }
        function test_mediaControls() {
            const player = webPage("/evening-audio")
            const source = Sessions.activeId
            js(player, "document.querySelector('audio').play();true")
            tryVerify(() => js(player, "document.querySelector('audio').currentTime > 0.1"))
            const secret = webPage("/hidden-song", true)
            const other = webPage("/quiet")
            const foreground = Sessions.activeId
            js(other, "document.querySelector('audio').remove();true")
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            function control(name) { return findChild(panel.contentItem, "feriaMedia" + name + "_0") }
            const list = findChild(panel.contentItem, "feriaMediaList")
            tryCompare(list, "count", 1, 15000)
            tryVerify(() => !!control("Play") && control("Play").text === "Pause")
            compare(control("Title").text, "Fixture /evening-audio")
            const muteOthers = findChild(panel.contentItem, "feriaMuteOthers_0")
            tryVerify(() => !!muteOthers && muteOthers.visible)
            mouseClick(muteOthers)
            tryCompare(panel, "soundOwner", source)
            compare(player.audioMuted, false)
            compare(other.audioMuted, true)
            compare(secret.audioMuted, false)
            verify(js(player, "!document.querySelector('audio').paused"))
            const undoMute = findChild(panel.contentItem, "feriaRestoreTabSound")
            tryCompare(undoMute, "visible", true)
            shot("media-mute-others")
            mouseClick(undoMute)
            tryCompare(panel, "soundOwner", "")
            compare(other.audioMuted, false)
            verify(!player.audioMuted && !other.tabSilent)
            mouseClick(control("Play"))
            tryVerify(() => js(player, "document.querySelector('audio').paused"))
            tryCompare(control("Play"), "text", "Play")
            const paused = js(player, "document.querySelector('audio').currentTime")
            tryCompare(control("Forward"), "enabled", true)
            mouseClick(control("Forward"))
            tryVerify(() => js(player, "document.querySelector('audio').currentTime") >= paused + 9.9)
            mouseClick(control("Back"))
            tryVerify(() => Math.abs(js(player, "document.querySelector('audio').currentTime") - paused) < 0.1)
            mouseClick(control("Loop"))
            tryVerify(() => js(player, "!document.querySelector('audio').loop"))
            mouseClick(control("Speed"))
            tryVerify(() => js(player, "document.querySelector('audio').playbackRate === 1.25"))
            mouseClick(control("Softer"))
            tryVerify(() => js(player, "document.querySelector('audio').volume < 0.95"))
            mouseClick(control("Mute"))
            tryVerify(() => js(player, "document.querySelector('audio').muted"))
            mouseClick(control("Mute"))
            tryVerify(() => js(player, "!document.querySelector('audio').muted"))
            verify(js(secret, "document.querySelector('audio').paused && document.querySelector('audio').loop"))
            compare(Sessions.activeId, foreground)
            shot("media-controls")
            resize(600, 520)
            const display = findChild(host(), "feriaCurrentAddress")
            tryVerify(() => display.visible && display.width >= 120)
            tryVerify(() => control("Speed").mapToItem(stage, control("Speed").width, 0).x < stage.width)
            shot("media-compact")
            mouseClick(control("Play"))
            tryVerify(() => js(player, "!document.querySelector('audio').paused"))
            verify(control("Open").visible)
            mouseClick(control("Open"))
            tryCompare(panel, "visible", false)
            tryCompare(Sessions, "activeId", source)
            compare(list.count, 0)
            verify(deck.activeBrowser === player)
        }
        function test_mediaReplacementAndPrivacy() {
            const a = webPage("/audio-1")
            const first = Sessions.activeId
            const secret = webPage("/private-audio", true)
            const second = Sessions.activeId
            verify(deck.activate(first))
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const panel = findChild(host(), "feriaMediaControls")
            tryCompare(panel, "opened", true)
            const list = findChild(panel.contentItem, "feriaMediaList")
            tryCompare(list, "count", 1)
            const ticket = panel.owners[first].key
            verify(!panel.owners[second])
            // A single-page player replaces its element under the same URL.
            js(a, "const el=document.querySelector('audio'); el.replaceWith(el.cloneNode()); true")
            tryVerify(() => js(a, "document.querySelector('audio').readyState > 0"))
            panel.change(first, ticket, "mute", 1)
            tryVerify(() => !!panel.owners[first] && panel.owners[first].key !== ticket, 8000)
            verify(!js(a, "document.querySelector('audio').muted"))
            const oldKey = panel.owners[first].key
            verify(deck.navigateInput(first, FixtureUrl + "/audio-2"))
            tryVerify(() => a.documentReady && !a.loading && String(a.url) === FixtureUrl + "/audio-2", 15000)
            compare(panel.pageFor(first), a)
            tryVerify(() => !!panel.owners[first] && panel.owners[first].key !== oldKey)
            panel.change(first, oldKey, "mute", 1)
            verify(!js(a, "document.querySelector('audio').muted"))
            verify(deck.activate(second))
            tryCompare(panel, "visible", false)
            compare(Object.keys(panel.owners).length, 0)
            panel.change(first, oldKey, "mute", 1)
            verify(!js(a, "document.querySelector('audio').muted"))
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(panel, "opened", true)
            tryCompare(list, "count", 1)
            verify(panel.owners[second] && !panel.owners[first])
            verify(!js(secret, "document.querySelector('audio').muted"))
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
        }
        function test_floatLiveTab() {
            const other = webPage("/pinned-behind")
            const prior = Sessions.activeId
            const page = webPage("/float")
            const id = Sessions.activeId
            const entry = deck.entries[id]
            const generation = page.navigationGeneration
            compare(js(page, "window.sessionMarker=59"), 59)
            keyClick(Qt.Key_P, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => !!entry.hostWindow && entry.hostWindow.visible)
            const window = entry.hostWindow
            verify(window.floating)
            verify((window.flags & Qt.WindowStaysOnTopHint) !== 0)
            tryVerify(() => page.Window.window === window)
            tryCompare(Sessions, "activeId", prior)
            compare(deck.activeBrowser, other)
            tryVerify(() => Fixture.focusWindowMatches(window))
            tryVerify(() => window.width <= 520 && window.height <= 340)
            mouseClick(findChild(window.contentItem, "feriaWindowMute"))
            tryCompare(page, "audioMuted", true)
            verify(!other.audioMuted)
            keyClick(Qt.Key_L, Qt.ControlModifier)
            const toolbar = findChild(window.contentItem, "feriaWindowToolbar")
            tryCompare(toolbar, "addressOpen", true, 10000)
            keyClick(Qt.Key_Escape)
            tryCompare(toolbar, "addressOpen", false)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "floating.png"))
            // Real page fullscreen should take over the compact viewport and
            // leave the desktop and the retained tab behind it in place.
            js(page, "const expand=document.createElement('button'); expand.textContent='Fill window';"
                + "expand.style='position:fixed;left:0;top:0;z-index:99;width:120px;height:48px';"
                + "expand.onclick=()=>document.documentElement.requestFullscreen();document.body.appendChild(expand);true")
            waitForRendering(page)
            mouseClick(page, 30, 20)
            tryCompare(page, "fullScreenActive", true)
            tryCompare(page, "height", window.height)
            verify(window.visibility !== Window.FullScreen && window.width <= 520 && window.height <= 340)
            compare(deck.activeBrowser, other)
            keyClick(Qt.Key_Escape)
            tryCompare(page, "fullScreenActive", false)
            tryVerify(() => page.height < window.height)
            mouseClick(findChild(window.contentItem, "feriaWindowReturn"))
            tryCompare(entry, "hostWindow", null)
            tryCompare(Sessions, "activeId", id)
            compare(page, deck.activeBrowser)
            compare(js(page, "window.sessionMarker"), 59)
            compare(page.navigationGeneration, generation)
        }
        function test_siteWindow() {
            const url = FixtureUrl + "/my-site"
            const account = FeriaAccount.browserGeneration
            const regular = webPage("/my-site")
            verify(js(regular, "localStorage.setItem('appSeen','regular');true"))
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            const edit = tool("feriaBrowserBookmarkEditTitle")
            edit.text = "Morning paper"
            const app = tool("feriaBookmarkSiteWindow")
            verify(!app.checked)
            waitForRendering(stage)
            mouseClick(app)
            tryCompare(tool("feriaBookmarkShortcut"), "selected", true)
            resize(620, 480)
            waitForRendering(stage)
            shot("site-window-setup")
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            tryVerify(() => FeriaAccount.browserSiteWindow(account, url).url === url)
            menu().close()
            tryCompare(menu(), "visible", false)
            resize(1280, 720)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(host(), "newWebTab", true)
            const home = Sessions.activeId
            tryVerify(() => !!findChild(host(), "feriaNewTabShortcut_0"))
            const button = findChild(host(), "feriaNewTabShortcut_0")
            tryCompare(button, "siteWindow", true)
            waitForRendering(stage)
            tryVerify(() => button.width >= 110 && button.width <= 160)
            shot("site-window-tile")
            compare(deck.openSiteWindow(url, account - 1), "")
            compare(deck.openSiteWindow(url + "-untrusted", account), "")
            mouseClick(button)
            tryVerify(() => Object.values(deck.entries).some(entry => !!entry.hostWindow), 10000)
            const entry = Object.values(deck.entries).find(candidate => !!candidate.hostWindow)
            const id = entry.sessionId
            const win = entry.hostWindow
            const page = entry.browser
            const origin = findChild(win.contentItem, "feriaWindowAddress")
            tryCompare(win, "compactSite", true, 15000)
            verify(win.title.includes("Morning paper"))
            // The regular tab at this same address is eligible. Its
            // shortcut window is a separate, manually launched surface.
            const savedCopies = deck.tabDescriptors().filter(row => row.url === url)
            compare(savedCopies.length, 2)
            compare(savedCopies.filter(row => row.resumeOnOpen).length, 1)
            verify(savedCopies.every(row => !row.restoreWindow))
            compare(String(page.url), url)
            compare(origin.text, FixtureUrl)
            compare(Sessions.activeId, home)
            compare(js(page, "localStorage.getItem('appSeen')"), "regular")
            compare(js(page, "window.liveSite=1"), 1)
            const count = Sessions.browsers().length
            compare(deck.openSiteWindow(url, account), id)
            compare(Sessions.browsers().length, count)
            compare(js(page, "window.liveSite"), 1)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "site-window.png"))
            mouseClick(origin)
            const toolbar = findChild(win.contentItem, "feriaWindowToolbar")
            tryCompare(toolbar, "addressOpen", true)
            tryCompare(win, "compactSite", false)
            const field = findChild(findChild(toolbar, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            tryCompare(field, "activeFocus", true)
            compare(field.text, url)
            const other = url.replace("127.0.0.1", "localhost")
            field.text = other
            keyClick(Qt.Key_Return)
            tryVerify(() => !page.loading && page.documentReady && String(page.url) === other, 15000)
            compare(win.compactSite, false)
            compare(origin.text, other)
            verify(!win.title.includes("Morning paper"))
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "site-window-away.png"))
            mouseClick(findChild(win.contentItem, "feriaToolbarHome"))
            tryCompare(win, "compactSite", true, 15000)
            compare(String(page.url), url)
            verify(win.command("navigate", FixtureUrl + "/login"))
            tryVerify(() => !page.loading && String(page.url) === FixtureUrl + "/login", 15000)
            compare(win.compactSite, false)
            keyClick(Qt.Key_Home, Qt.AltModifier)
            tryCompare(win, "compactSite", true, 15000)
            verify(FeriaAccount.editBrowserBookmark(account, url, url, "Paper", {siteWindow:false}).ok)
            tryCompare(win, "siteWindow", false)
            compare(origin.text, url)
            compare(deck.openSiteWindow(url, account), "")
            mouseClick(findChild(win.contentItem, "feriaWindowReturn"))
            tryCompare(Sessions, "activeId", id)
            tryCompare(entry, "hostWindow", null)
            verify(deck.activeBrowser === page)
        }
        function test_siteWindowCloseRestoresShortcuts() {
            const account = FeriaAccount.browserGeneration
            const url = FixtureUrl + "/paper"
            webPage("/article")
            const home = deck.openWebTab(false, true)
            tryCompare(host(), "newWebTab", true)
            verify(FeriaAccount.setBrowserBookmark(url, "Paper", true))
            verify(FeriaAccount.editBrowserBookmark(account, url, url, "Paper", {shortcut:true, siteWindow:true}).ok)
            const id = deck.openSiteWindow(url, account)
            const win = deck.entries[id].hostWindow
            tryCompare(win, "compactSite", true, 15000)
            tryVerify(() => Fixture.focusWindowMatches(win))
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(deck, "desktopTabCount", 0)
            compare(Sessions.activeId, home)
            tryVerify(() => Fixture.focusWindowMatches(stage.Window.window))
            keyClick(Qt.Key_N, Qt.ControlModifier)
            tryCompare(deck, "desktopTabCount", 1)
            compare(Sessions.activeId, home)
        }
        function test_siteWindowDestinations() {
            const account = FeriaAccount.browserGeneration
            const saved = FixtureUrl + "/paper"
            const current = FixtureUrl + "/local"
            webPage("/newspaper")
            verify(FeriaAccount.setBrowserBookmark(saved, "Paper", true))
            verify(FeriaAccount.editBrowserBookmark(account, saved, saved, "Paper", {shortcut:true, siteWindow:true}).ok)
            const id = deck.openSiteWindow(saved, account)
            verify(id)
            const win = deck.entries[id].hostWindow
            const page = deck.entries[id].browser
            const tool = name => findChild(win.contentItem, "feria" + name)
            tryCompare(win, "compactSite", true, 15000)
            const first = page.javascriptEpoch
            verify(win.command("navigate", current))
            tryVerify(() => page.javascriptEpoch > first && win.compactSite && String(page.url) === current, 15000)
            win.width = 385
            win.height = 420
            waitForRendering(page)
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            tryCompare(tool("WindowDestinations"), "count", 2)
            compare(tool("WindowDestination").text, saved)
            mouseClick(tool("CheckSite"))
            tryCompare(tool("SiteActions"), "status", "No additional public shortcuts found.")
            keyClick(Qt.Key_Down)
            tryCompare(tool("WindowDestination"), "text", current)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "window-start-small.png"))
            keyClick(Qt.Key_Escape)
            tryVerify(() => !tool("SiteActions")?.visible)
            tryCompare(page, "activeFocus", true)
            keyClick(Qt.Key_Home, Qt.AltModifier | Qt.ShiftModifier)
            tryVerify(() => !!tool("SiteActions")?.visible)
            keyClick(Qt.Key_Down)
            tryCompare(tool("WindowDestination"), "text", current)
            mouseClick(tool("SaveDestination"))
            tryVerify(() => !tool("SiteActions")?.visible)
            tryCompare(page, "activeFocus", true)
            compare(win.siteApp.startUrl, current)
            compare(String(page.url), current)
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            tryCompare(tool("WindowDestinations"), "count", 2)
            compare(tool("WindowDestination").text, current)
            verify(!tool("SaveDestination").enabled)
            keyClick(Qt.Key_Down)
            tryCompare(tool("WindowDestination"), "text", saved)
            const local = page.javascriptEpoch
            mouseClick(tool("OpenDestination"))
            tryVerify(() => page.javascriptEpoch > local && win.compactSite && String(page.url) === saved, 15000)
            const beforeHome = page.javascriptEpoch
            keyClick(Qt.Key_Home, Qt.AltModifier)
            tryVerify(() => page.javascriptEpoch > beforeHome && win.compactSite && String(page.url) === current, 15000)
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            verify(js(page, "history.pushState(null, '', '/new-location'); true"))
            tryVerify(() => !tool("SiteActions")?.visible)
            verify(js(page, "history.pushState(null, '', '/long/' + 'a'.repeat(600)); true"))
            tryVerify(() => String(page.url).includes("/long/"))
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            tryCompare(tool("WindowDestinations"), "count", 3)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Down)
            tryVerify(() => tool("WindowDestination").text.includes("/long/"))
            tryCompare(tool("WindowDestination"), "truncated", true)
            verify(!tool("SaveDestination").enabled && !tool("OpenDestination").enabled)
            compare(win.siteApp.startUrl, current)
            keyClick(Qt.Key_Escape)
            tryVerify(() => !tool("SiteActions")?.visible)
            verify(win.command("close"))
            tryVerify(() => !deck.entries[id])
        }
        function test_siteWindowPublicManifest() {
            const account = FeriaAccount.browserGeneration
            const origin = FixtureUrl
            const saved = origin + "/window-daily"
            const start = origin + "/mail/inbox"
            const compose = origin + "/mail/compose?mode=plain"
            webPage("/personal")
            verify(FeriaAccount.setBrowserBookmark(saved, "Morning news", true))
            verify(FeriaAccount.editBrowserBookmark(account, saved, saved, "Morning news", {shortcut:true, siteWindow:true}).ok)
            const id = deck.openSiteWindow(saved, account)
            verify(id)
            const win = deck.entries[id].hostWindow
            const page = deck.entries[id].browser
            const tool = name => findChild(win.contentItem, "feria" + name)
            tryCompare(win, "compactSite", true, 15000)
            verify(js(page, "document.cookie='daily=ok;path=/'; document.cookie.includes('daily=ok')"))
            // Page scripts must not be able to supply the manifest by replacing fetch.
            verify(js(page, "window.fetch=()=>Promise.reject('page'); true"))
            waitForRendering(page)
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            tryCompare(tool("WindowDestinations"), "count", 1)
            waitForRendering(page)
            mouseClick(tool("CheckSite"))
            tryCompare(tool("SiteActions"), "token", "", 10000)
            compare(tool("WindowDestinations").count, 4)
            compare(tool("WindowDestinations").currentIndex, 1)
            compare(tool("WindowDestination").text, start)
            verify(!FeriaAccount.browserBookmark(saved).windowStart)
            compare(String(page.url), saved)
            keyClick(Qt.Key_Down)
            tryCompare(tool("WindowDestination"), "text", compose)
            compare(tool("WindowDestinations").currentText, "Site · Compose")
            keyClick(Qt.Key_Down)
            tryCompare(tool("WindowDestination"), "text", origin + "/mail/archive%20box")
            compare(tool("WindowDestinations").currentText, "Site · Archive")
            keyClick(Qt.Key_Up)
            tryCompare(tool("WindowDestination"), "text", compose)
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "window-site-shortcuts.png"))
            mouseClick(tool("SaveDestination"))
            tryVerify(() => !tool("SiteActions")?.visible)
            compare(win.siteApp.startUrl, compose)
            compare(String(page.url), saved)
            compare(FeriaAccount.browserBookmark(saved).title, "Morning news")
            compare(FeriaAccount.browserBookmark(saved).windowStart, compose)
            verify(!FeriaAccount.isBrowserBookmarked(compose))
            verify(win.command("close"))
            tryVerify(() => !deck.entries[id])
            const reopened = deck.openSiteWindow(saved, account)
            verify(reopened)
            const entry = deck.entries[reopened]
            tryCompare(entry.hostWindow, "compactSite", true, 15000)
            compare(String(entry.browser.url), compose)
            compare(deck.openSiteWindow(saved, account), reopened)
            const panel = name => findChild(entry.hostWindow.contentItem, "feria" + name)
            waitForRendering(entry.browser)
            mouseClick(panel("WindowSiteActions"))
            tryVerify(() => !!panel("SiteActions")?.visible)
            keyClick(Qt.Key_Down)
            tryCompare(panel("WindowDestination"), "text", saved)
            mouseClick(panel("SaveDestination"))
            tryVerify(() => !panel("SiteActions")?.visible)
            compare(entry.hostWindow.siteApp.startUrl, saved)
            verify(!FeriaAccount.browserBookmark(saved).windowStart)
            compare(String(entry.browser.url), compose)
            verify(entry.hostWindow.command("close"))
            tryVerify(() => !deck.entries[reopened])
        }
        function test_siteWindowRefusedManifest() {
            const account = FeriaAccount.browserGeneration
            const origin = FixtureUrl
            const saved = origin + "/window-daily"
            webPage("/personal")
            verify(FeriaAccount.setBrowserBookmark(saved, "Morning news", true))
            verify(FeriaAccount.editBrowserBookmark(account, saved, saved, "News", {shortcut:true, siteWindow:true}).ok)
            const id = deck.openSiteWindow(saved, account)
            verify(id)
            const win = deck.entries[id].hostWindow
            const page = deck.entries[id].browser
            const tool = name => findChild(win.contentItem, "feria" + name)
            tryCompare(win, "compactSite", true, 15000)
            for (const path of ["/mail/oversized", "/mail/broken", "/mail/wrong-media",
                                "/mail/site.webmanifest"]) {
                verify(js(page, "var l = document.querySelector('link[rel=manifest]'); !!l"))
                verify(js(page, "l.href=" + JSON.stringify(path) + "; true"))
                if (path.endsWith(".webmanifest")) verify(js(page, "l.crossOrigin='use-credentials'; true"))
                waitForRendering(page)
                mouseClick(tool("WindowSiteActions"))
                tryVerify(() => !!tool("SiteActions")?.visible)
                waitForRendering(page)
                mouseClick(tool("CheckSite"))
                tryCompare(tool("SiteActions"), "status", "No additional public shortcuts found.", 10000)
                compare(tool("WindowDestinations").count, 1)
                compare(tool("WindowDestination").text, saved)
                keyClick(Qt.Key_Escape)
                tryVerify(() => !tool("SiteActions")?.visible)
            }
            verify(js(page, "l.removeAttribute('crossorigin'); l.href='/slow'; true"))
            mouseClick(tool("WindowSiteActions"))
            tryVerify(() => !!tool("SiteActions")?.visible)
            waitForRendering(page)
            mouseClick(tool("CheckSite"))
            tryVerify(() => !!tool("SiteActions").token)
            function inFlight() {
                let result
                verify(page.evaluateJavaScript("!!globalThis.__feriaSiteApp",
                    value => result = value, WebEngineScript.ApplicationWorld))
                tryVerify(() => result !== undefined)
                return result
            }
            tryVerify(inFlight)
            verify(FeriaAccount.setBrowserBookmark(origin + "/other", "Another", true))
            tryVerify(() => !tool("SiteActions")?.visible)
            tryVerify(() => !inFlight())
            tryCompare(page, "pendingJavaScript", 0)
            verify(!FeriaAccount.browserBookmark(saved).windowStart)
            verify(win.command("close"))
            tryVerify(() => !deck.entries[id])
        }
        function test_siteWindowPrivate() {
            const account = FeriaAccount.browserGeneration
            const url = FixtureUrl + "/paper"
            verify(FeriaAccount.setBrowserBookmark(url, "Paper", true))
            verify(FeriaAccount.editBrowserBookmark(account, url, url, "Paper", {shortcut:true, siteWindow:true}).ok)
            webPage("/secret-paper", true)
            compare(deck.openSiteWindow(url, account), "")
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(host(), "newWebTab", true)
            verify(deck.activeBrowser.temporarySettings)
            compare(findChild(host(), "feriaNewTabShortcuts").count, 0)
            keyClick(Qt.Key_O, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            tryVerify(() => !!findChild(menu().contentItem, "feriaOpenSiteWindow_0"))
            verify(!findChild(menu().contentItem, "feriaOpenSiteWindow_0").visible)
            verify(!Object.values(deck.entries).some(item => !!item.hostWindow))
        }
        function detachedPage(path, privateMode) {
            const main = webPage("/still-in-the-app")
            const original = Sessions.activeId
            const page = webPage(path, privateMode)
            const id = Sessions.activeId
            verify(deck.detachTab(id, false))
            const desk = deck.entries[id].hostWindow
            verify(!!desk)
            if (Sessions.activeId !== original) verify(deck.activate(original))
            tryCompare(Sessions, "activeId", original)
            tryVerify(() => desk.actions && desk.actions.available && page.visible)
            desk.requestActivate()
            page.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            compare(desk.page, page)
            compare(deck.activeBrowser, main)
            return desk
        }
        function closeWindowPanel(desk, panel) {
            verify(panel.visible)
            panel.close()
            tryCompare(panel, "visible", false)
            tryVerify(() => desk.actions.available)
            desk.page.forceActiveFocus()
        }
        function test_windowPageActions() {
            const desk = detachedPage("/a", false)
            const page = desk.page, tools = desk.actions
            verify(page.readerAvailable && page.shareAvailable && page.inspectorAvailable)
            verify(tools.captureAvailable)
            for (const name of ["feriaReader", "feriaSharePage", "feriaPageCapture", "feriaLocalDocument",
                                "feriaPrivacyDialog", "feriaMediaControls", "feriaTaskManager"])
                verify(!findChild(tools, name), name + " should wait until requested")
            keyClick(Qt.Key_F9)
            const article = findChild(tools, "feriaReader")
            tryCompare(article, "opened", true)
            tryCompare(article, "loading", false, 10000)
            compare(article.sourcePage, page)
            verify(article.article.includes("Comet in Feria."))
            verify(!reader().visible)
            verify(!findChild(tools, "feriaLocalDocument"))
            verify(!findChild(tools, "feriaPageCapture"))
            keyClick(Qt.Key_F9)
            tryCompare(article, "visible", false)
            tryCompare(tools, "available", true)
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.AltModifier)
            const share = findChild(tools, "feriaSharePage")
            tryCompare(share, "opened", true)
            compare(findChild(share.contentItem, "feriaShareUrl").text, String(page.url))
            verify(!sharePanel().visible)
            closeWindowPanel(desk, share)
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier)
            const preview = findChild(tools, "feriaPageCapture")
            tryVerify(() => preview.opened && preview.ready, 15000)
            compare(preview.owner, page)
            verify(!capture().visible)
            closeWindowPanel(desk, preview)
            keyClick(Qt.Key_O, Qt.ControlModifier)
            const offline = findChild(tools, "feriaLocalDocument")
            tryCompare(offline, "opened", true)
            verify(offline.readFile(Fixture.offlineExample("pdf")))
            tryCompare(offline.view, "documentReady", true)
            compare(offline.view.pageCount, 1)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(offline, "visible", false)
            tryCompare(tools, "available", true)
            verify(desk.live())
            compare(String(page.url), FixtureUrl + "/a")
            compare(String(deck.activeBrowser.url), FixtureUrl + "/still-in-the-app")
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "desktop-tools.png"))
            const epoch = page.navigationGeneration
            keyClick(Qt.Key_R, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => page.navigationGeneration > epoch && page.documentReady && !page.loading, 15000)
            compare(String(deck.activeBrowser.url), FixtureUrl + "/still-in-the-app")
        }
        function test_windowInspector() {
            const desk = detachedPage("/a", false)
            const id = desk.sessionId, page = desk.page, regular = deck.activeBrowser
            const location = String(page.url)
            verify(!deck.inspectPage(regular, false, false, desk))
            keyClick(Qt.Key_U, Qt.ControlModifier)
            tryVerify(() => deck.inspector && deck.inspector.sourceMode, 10000)
            compare(deck.inspector.sourcePage, page)
            compare(String(deck.inspector.sourceAddress), location)
            tryVerify(() => !deck.inspector.view.loading, 15000)
            deck.closeInspector()
            tryCompare(deck, "inspector", null)
            desk.requestActivate()
            page.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            keyClick(Qt.Key_F12)
            tryVerify(() => deck.inspector && deck.inspector.attached, 10000)
            compare(deck.inspector.view.inspectedView, page)
            compare(page.devToolsView, deck.inspector.view)
            verify(!regular.devToolsView)
            tryVerify(() => String(deck.inspector.view.url).startsWith("devtools://") && !deck.inspector.view.loading, 20000)
            compare(deck.activeBrowser, regular)
            desk.requestActivate()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            mouseClick(findChild(desk.contentItem, "feriaWindowReturn"))
            tryCompare(Sessions, "activeId", id)
            tryCompare(deck.entries[id], "hostWindow", null)
            tryCompare(deck, "inspector", null)
            compare(page, deck.activeBrowser)
            tryVerify(() => page.readerAvailable && page.shareAvailable && page.inspectorAvailable)
            stage.Window.window.requestActivate()
            page.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(stage.Window.window))
            keyClick(Qt.Key_F9)
            tryCompare(reader(), "opened", true)
            compare(reader().sourcePage, page)
            keyClick(Qt.Key_F9)
            tryCompare(reader(), "visible", false)
        }
        function test_windowFullscreen() {
            const desk = detachedPage("/window-size", false)
            const page = desk.page
            const main = deck.Window.window
            const original = main.visibility
            const source = Sessions.activeId
            const leave = findChild(desk.contentItem, "feriaWindowExitFullscreen")
            verify(!!leave && !leave.visible)
            tryCompare(deck, "desktopBrowserActive", true)
            tryCompare(desk, "visibility", Window.Windowed)
            keyClick(Qt.Key_F11)
            tryCompare(desk, "visibility", Window.FullScreen)
            tryCompare(leave, "visible", true)
            verify(desk.tabStrip.visible && !page.fullScreenActive)
            compare(main.visibility, original)
            // This document shadows its own exit function. Browser controls
            // must be able to exit through the engine independently.
            verify(js(page, "const fill=document.createElement('button'); fill.textContent='Fullscreen';"
                + "fill.style='position:fixed;left:0;top:0;z-index:90;width:120px;height:48px';"
                + "document.exitFullscreen=()=>{};"
                + "fill.onclick=()=>document.documentElement.requestFullscreen();document.body.appendChild(fill);true"))
            waitForRendering(page)
            mouseClick(page, 30, 20)
            tryCompare(page, "fullScreenActive", true)
            tryCompare(desk.tabStrip, "visible", false)
            compare(desk.visibility, Window.FullScreen)
            keyClick(Qt.Key_Escape)
            tryCompare(page, "fullScreenActive", false)
            tryCompare(leave, "visible", true)
            compare(desk.visibility, Window.FullScreen)
            waitForRendering(page)
            mouseClick(leave)
            tryCompare(desk, "visibility", Window.Windowed)
            tryCompare(leave, "visible", false)
            desk.showMaximized()
            tryCompare(desk, "visibility", Window.Maximized)
            keyClick(Qt.Key_F11)
            tryCompare(desk, "visibility", Window.FullScreen)
            keyClick(Qt.Key_F11)
            tryCompare(desk, "visibility", Window.Maximized)
            waitForRendering(page)
            mouseClick(page, 30, 20)
            tryCompare(page, "fullScreenActive", true)
            keyClick(Qt.Key_F11)
            tryCompare(page, "fullScreenActive", false)
            tryCompare(desk, "visibility", Window.Maximized)
            compare(main.visibility, original)
            compare(Sessions.activeId, source)
            compare(desk.page, page)
        }
        function test_windowLibrary() {
            const desk = detachedPage("/desk-bookmark", false)
            const page = desk.page, tools = desk.actions
            const address = String(page.url)
            verify(!tools.library)
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryVerify(() => tools.library && tools.library.opened)
            const library = tools.library
            compare(library.currentUrl, address)
            compare(library.editingUrl, address)
            verify(!library.privateBrowsing)
            verify(FeriaAccount.isBrowserBookmarked(address))
            verify(!FeriaAccount.isBrowserBookmarked(String(deck.activeBrowser.url)))
            const save = findChild(library.contentItem, "feriaBrowserBookmarkEditSave")
            tryVerify(() => save.visible && save.enabled)
            waitForRendering(page)
            mouseClick(save)
            tryCompare(library, "editingUrl", "")
            verify(!menu().visible)
            closeWindowPanel(desk, library)
            keyClick(Qt.Key_D, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(library, "opened", true)
            const folder = findChild(library.contentItem, "feriaBookmarkTabsFolder")
            tryVerify(() => folder.visible && folder.activeFocus)
            keyClick(Qt.Key_Escape)
            tryCompare(folder, "visible", false)
            verify(library.opened)
            const search = findChild(library.contentItem, "feriaBrowserBookmarkSearch")
            verify(!folder.activeFocus, "Hidden folder field kept keyboard focus")
            tryCompare(search, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(library, "visible", false)
            tryVerify(() => desk.actions.available)
            keyClick(Qt.Key_H, Qt.ControlModifier)
            tryCompare(library, "opened", true)
            compare(library.section, "history")
            closeWindowPanel(desk, library)
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(library, "opened", true)
            compare(library.section, "settings")
            keyClick(Qt.Key_F, Qt.ControlModifier)
            verify(!page.pageTools.findOpen)
            closeWindowPanel(desk, library)
            keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(library, "opened", true)
            verify(library.searchingTabs && library.tabRows.some(row => row.id === desk.sessionId))
            verify(!findChild(library.contentItem, "feriaReviewCopies").visible)
            closeWindowPanel(desk, library)
            desk.width = 600
            desk.height = 520
            const toggle = findChild(desk.contentItem, "feriaWindowMenu")
            waitForRendering(page)
            mouseClick(toggle)
            tryCompare(library, "opened", true)
            compare(library.section, "tabs")
            waitForRendering(page)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "desktop-menu.png"))
            const share = findChild(library.contentItem, "feriaBrowserShare")
            verify(share.visible && share.enabled)
            mouseClick(share)
            const panel = findChild(tools, "feriaSharePage")
            tryCompare(panel, "opened", true)
            compare(panel.owner, page)
            closeWindowPanel(desk, panel)
            compare(String(deck.activeBrowser.url), FixtureUrl + "/still-in-the-app")
        }
        function test_windowPrivatePanels() {
            const desk = detachedPage("/window-private", true)
            const page = desk.page, tools = desk.actions
            const regular = deck.activeBrowser
            verify(page.temporarySettings && !regular.temporarySettings)
            const info = findChild(desk.contentItem, "feriaWindowSite")
            tryVerify(() => info.enabled && info.unencrypted)
            waitForRendering(page)
            mouseClick(info)
            const site = findChild(tools, "feriaPrivacyDialog")
            tryCompare(site, "opened", true)
            compare(site.browser, page)
            compare(site.sessionId, desk.sessionId)
            verify(!privacy().visible)
            const picker = findChild(site.contentItem, "feriaSiteSound")
            waitForRendering(page)
            mouseClick(picker)
            keyClick(Qt.Key_End)
            keyClick(Qt.Key_Return)
            tryCompare(page, "audioMuted", true)
            verify(!regular.audioMuted)
            closeWindowPanel(desk, site)
            keyClick(Qt.Key_Escape, Qt.ShiftModifier)
            const tasks = findChild(tools, "feriaTaskManager")
            tryCompare(tasks, "opened", true)
            verify(tasks.privateMode && tasks.rows.some(row => row.id === desk.sessionId))
            verify(tasks.rows.every(row => row.target.privateBrowsing))
            closeWindowPanel(desk, tasks)
            keyClick(Qt.Key_M, Qt.ControlModifier | Qt.AltModifier)
            const players = findChild(tools, "feriaMediaControls")
            tryCompare(players, "opened", true)
            verify(players.privateMode)
            verify(players.pageFor(desk.sessionId) === page)
            verify(!players.pageFor(Sessions.activeId))
            closeWindowPanel(desk, players)
            keyClick(Qt.Key_F, Qt.AltModifier)
            tryVerify(() => tools.library && tools.library.opened)
            const library = tools.library
            verify(library.privateBrowsing && !library.workspaceActions)
            verify(library.tabRows.every(row => row.target.privateBrowsing))
            compare(library.sourceBrowser, page)
            closeWindowPanel(desk, library)
            keyClick(Qt.Key_J, Qt.ControlModifier)
            const manager = deck.downloadsFor(desk)
            verify(manager.privateBrowsing)
            tryCompare(manager, "windowHost", desk)
            tryCompare(manager, "panelOpen", true)
            verify(!deck.downloads.panelOpen)
            const downloads = findChild(manager, "feriaBrowserDownloadsPanel")
            tryCompare(downloads, "opened", true)
            compare(downloads.contentItem.Window.window, desk)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "desktop-private-downloads.png"))
            keyClick(Qt.Key_Escape)
            tryCompare(manager, "panelOpen", false)
            tryCompare(manager, "windowHost", null)
            compare(deck.activeBrowser, regular)
            verify(!FeriaAccount.browserHistory.some(row => row.url.includes("window-private")))
        }
        function windowTab(desk, path, foreground) {
            const old = desk.sessionId
            const id = desk.newTab(FixtureUrl + path, foreground !== false)
            verify(!!id)
            const item = deck.entries[id]
            compare(item.hostWindow, desk)
            tryVerify(() => item.browser && item.browser.documentReady && !item.browser.loading
                && !item.browser.replacementLoadPending, 15000)
            compare(item.browser.Window.window, desk)
            compare(item.browser.visible, foreground !== false)
            compare(desk.sessionId, foreground === false ? old : id)
            return item
        }
        function test_windowSiteShortcut() {
            const account = FeriaAccount.browserGeneration
            const url = FixtureUrl + "/desk-paper"
            verify(FeriaAccount.setBrowserBookmark(url, "Paper", true))
            verify(FeriaAccount.editBrowserBookmark(account, url, url, "Paper", {shortcut:true, siteWindow:true}).ok)
            const privatePage = webPage("/private", true)
            const selected = Sessions.activeId
            const id = deck.openDesktopTab(false, "", "News")
            const desk = deck.entries[id].hostWindow
            tryVerify(() => desk.live() && desk.blank && desk.actions?.available)
            desk.requestActivate()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            const start = findChild(desk.contentItem, "feriaWindowStartPage")
            const navigation = findChild(desk.contentItem, "feriaWindowToolbar")
            tryCompare(navigation, "addressOpen", true)
            keyClick(Qt.Key_Escape)
            tryCompare(navigation, "addressOpen", false)
            const open = findChild(start, "feriaNewTabShortcut_0")
            tryVerify(() => open?.visible && open.siteWindow)
            waitForRendering(start)
            mouseClick(open)
            const app = () => Object.values(deck.entries).find(row => row.hostWindow?.siteApp?.url === url)
            tryVerify(() => !!app()?.browser?.documentReady && !app().browser.loading, 15000)
            compare(app().workspace, "News")
            compare(app().browser.profile, desk.page.profile)
            verify(!app().descriptor.privateBrowsing && desk.blank)
            verify(!deck.openSiteWindow(url, account, deck.activeEntry))
            compare(Sessions.activeId, selected)
            compare(deck.activeBrowser, privatePage)
        }
        function test_windowLayout() {
            const desk = detachedPage("/first", false)
            seedReading()
            const main = deck.activeEntry
            const first = desk.entry
            const second = windowTab(desk, "/reading")
            const page = second.browser, id = second.sessionId
            compare(js(page, "window.draft='work';window.draft"), "work")
            const version = page.navigationGeneration
            desk.width = 800
            desk.height = 650
            const strip = desk.tabStrip
            const bar = findChild(desk.contentItem, "feriaWindowBookmarks")
            const list = findChild(bar, "feriaBookmarkBarList")
            tryVerify(() => !bar.visible && !strip.vertical && page.width === desk.width)
            page.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => strip.vertical && host().sideTabs && strip.height > 520)
            tryCompare(page, "width", desk.width - strip.sideWidth)
            tryVerify(() => Math.abs(js(page, "innerWidth") - page.width) < 2)
            const before = page.height
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => bar.visible && list.count === 4 && page.height === before - 36)
            verify(FeriaAccount.browserPreferences.bookmarksBar)
            tryVerify(() => !!list.itemAtIndex(0) && !!list.itemAtIndex(3))
            desk.update()
            verify(waitForRendering(page))
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "window-sidebar.png"))
            desk.width = 550
            tryVerify(() => !strip.vertical && strip.height === 36 && page.width === 550)
            verify(host().sideTabs && bar.visible)
            desk.width = 800
            tryVerify(() => strip.vertical && page.width === desk.width - strip.sideWidth)
            compare(js(page, "window.draft"), "work")
            compare(page.navigationGeneration, version)
            waitForRendering(page)
            mouseClick(list.itemAtIndex(0), 20, 14, Qt.MiddleButton)
            tryCompare(desk, "tabCount", 3)
            compare(desk.sessionId, id)
            const background = strip.records.find(row => row.id !== id && row.id !== first.sessionId)
            tryVerify(() => String(deck.entries[background.id].browser.url).endsWith("/delta"))
            mouseClick(findChild(bar, "feriaBookmarkBarReading"))
            tryVerify(() => desk.actions.library?.opened)
            compare(desk.actions.library.section, "bookmarks")
            closeWindowPanel(desk, desk.actions.library)
            waitForRendering(page)
            mouseClick(findChild(strip, "feriaStripTab_" + first.sessionId))
            tryCompare(desk, "sessionId", first.sessionId)
            mouseClick(list.itemAtIndex(1))
            tryVerify(() => String(first.browser.url) === FixtureUrl + "/charlie"
                && first.browser.documentReady && !first.browser.loading, 10000)
            compare(deck.activeEntry, main)
            compare(js(page, "window.draft"), "work")
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.ShiftModifier)
            keyClick(Qt.Key_V, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => !bar.visible && !strip.vertical && !host().sideTabs && first.browser.width === desk.width)
        }
        function test_windowQuickCommands() {
            const desk = detachedPage("/window-commands", false)
            const source = desk.entry, main = deck.activeEntry
            const navigation = findChild(desk.contentItem, "feriaWindowToolbar")
            const field = findChild(findChild(navigation, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            const rows = findChild(findChild(navigation, "feriaBrowserAddressPanel").contentItem, "feriaAddressSuggestions")
            function pick(search, action) {
                keyClick(Qt.Key_F2)
                tryCompare(field, "activeFocus", true)
                compare(field.text, "> ")
                tryVerify(() => rows.visible && rows.count > 10)
                field.text += search
                tryCompare(rows, "count", 1)
                compare(rows.model[0].command, action)
                keyClick(Qt.Key_Return)
                if (action !== "new") tryCompare(navigation, "addressOpen", false)
            }
            pick("mute other tabs", "mute-others")
            tryCompare(main.browser, "audioMuted", true)
            compare(source.browser.audioMuted, false)
            pick("undo mute other tabs", "restore-others")
            tryCompare(main.browser, "audioMuted", false)
            compare(source.browser.audioMuted, false)
            pick("mute tab", "mute")
            tryCompare(source.browser, "audioMuted", true)
            verify(!main.browser.audioMuted)
            pick("reading list", "list")
            tryVerify(() => desk.actions.library?.opened)
            compare(desk.actions.library.section, "bookmarks")
            verify(!menu().visible)
            closeWindowPanel(desk, desk.actions.library)
            pick("duplicate tab", "duplicate")
            tryCompare(desk, "tabCount", 2)
            const page = desk.page
            verify(source.browser !== page)
            tryVerify(() => page.documentReady && String(page.url) === FixtureUrl + "/window-commands", 10000)
            const original = page.audioMuted
            // A command highlighted for a previous tab cannot affect either.
            navigation.commands.execute("mute", source.sessionId)
            compare(page.audioMuted, original)
            verify(source.browser.audioMuted)
            pick("site settings", "site")
            const info = findChild(desk.actions, "feriaPrivacyDialog")
            tryCompare(info, "opened", true)
            compare(info.browser, page)
            closeWindowPanel(desk, info)
            pick("new tab", "new")
            tryCompare(desk, "tabCount", 3)
            tryCompare(navigation, "addressOpen", true)
            keyClick(Qt.Key_Escape)
            const start = findChild(desk.contentItem, "feriaStartAddress")
            tryCompare(start, "activeFocus", true)
            start.text = "> browser settings"
            keyClick(Qt.Key_Return)
            tryVerify(() => desk.actions.library.opened)
            compare(desk.actions.library.section, "settings")
            compare(start.text, "")
            compare(deck.activeEntry, main)
        }
        function test_windowStart_data() {
            return [{tag:"regular", privateMode:false}, {tag:"private", privateMode:true}]
        }
        function test_windowStart(data) {
            const url = FixtureUrl + "/window-shortcut"
            const account = FeriaAccount.browserGeneration
            verify(FeriaAccount.setBrowserBookmark(url, "Newspaper", true))
            verify(FeriaAccount.editBrowserBookmark(account, url, url, "Newspaper", {shortcut:true}).ok)
            const desk = detachedPage("/other-tab", data.privateMode)
            const main = Sessions.activeId
            tryVerify(() => FeriaAccount.browserHistory.some(row => row.url.endsWith("/still-in-the-app")))
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(desk, "tabCount", 2)
            const blank = desk.entry
            const page = findChild(desk.contentItem, "feriaWindowStartPage")
            const field = findChild(page, "feriaStartAddress")
            const rows = findChild(page, "feriaStartAddressSuggestions")
            const list = findChild(page, "feriaNewTabShortcuts")
            const navigation = findChild(desk.contentItem, "feriaWindowToolbar")
            tryCompare(navigation, "addressOpen", true)
            keyClick(Qt.Key_Escape)
            tryCompare(field, "activeFocus", true)
            tryCompare(list, "count", data.privateMode ? 0 : 1)
            compare(page.privateBrowsing, data.privateMode)
            desk.update()
            verify(waitForRendering(page))
            if (Fixture.evidenceRoot.length)
                verify(Fixture.captureWindow(page, data.privateMode ? "window-private.png" : "window-start.png"))
            field.text = "@history still-in-the-app"
            tryCompare(rows, "count", data.privateMode ? 0 : 1)
            field.text = "@tabs other-tab"
            tryCompare(rows, "count", 1)
            tryVerify(() => rows.visible && rows.model[0].url.endsWith("/other-tab"))
            keyClick(Qt.Key_Escape)
            tryCompare(field, "text", "")
            mouseClick(findChild(page, "feriaStartSettings"))
            tryVerify(() => desk.actions.library?.opened)
            compare(desk.actions.library.section, "settings")
            verify(!menu().visible)
            closeWindowPanel(desk, desk.actions.library)
            if (!data.privateMode) {
                const shortcut = findChild(page, "feriaNewTabShortcut_0")
                tryVerify(() => shortcut.visible && shortcut.width > 80)
                mouseClick(shortcut, 40, 30, Qt.RightButton)
                tryVerify(() => desk.actions.library.opened && desk.actions.library.editingUrl === url)
                closeWindowPanel(desk, desk.actions.library)
                waitForRendering(page)
                mouseClick(shortcut)
            } else {
                mouseClick(field)
                tryCompare(field, "activeFocus", true)
                field.text = url
                keyClick(Qt.Key_Return)
            }
            tryVerify(() => String(blank.browser.url) === url && blank.browser.documentReady
                && !blank.browser.loading, 15000)
            compare(desk.entry, blank)
            compare(Sessions.activeId, main)
            compare(desk.page.temporarySettings, data.privateMode)
            if (data.privateMode) verify(!FeriaAccount.browserHistory.some(row => row.url === url))
        }
        function test_windowTabs() {
            const desk = detachedPage("/a", false)
            const first = desk.entry, main = deck.activeBrowser
            const id = first.sessionId, lease = desk.lease, primaryId = Sessions.activeId
            const strip = findChild(desk.contentItem, "feriaWindowTabs")
            tryVerify(() => strip.visible && strip.records.length === 1)
            tryVerify(() => strip.height === 36 && desk.page.height >= desk.height - 110)
            compare(js(first.browser, "window.draft='untouched'; window.draft"), "untouched")
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(desk, "tabCount", 2)
            const second = desk.entry, b = second.sessionId
            verify(first !== second && !first.browser.visible && first.browser.suppressed)
            verify(!deck.hostCommand(lease, "navigate", FixtureUrl + "/wrong-tab"))
            compare(Sessions.activeId, primaryId)
            const navigation = findChild(desk.contentItem, "feriaWindowToolbar")
            const bar = findChild(findChild(navigation, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            tryCompare(bar, "activeFocus", true)
            bar.text = FixtureUrl + "/second"
            keyClick(Qt.Key_Return)
            tryVerify(() => String(second.browser.url) === FixtureUrl + "/second"
                && second.browser.documentReady && !second.browser.loading, 15000)
            compare(desk.page, second.browser)
            tryCompare(second.browser, "activeFocus", true)
            keyClick(Qt.Key_Tab, Qt.ControlModifier)
            tryCompare(desk, "sessionId", id)
            tryCompare(first.browser, "activeFocus", true)
            compare(js(first.browser, "window.draft"), "untouched")
            keyClick(Qt.Key_9, Qt.ControlModifier)
            tryCompare(desk, "sessionId", b)
            keyClick(Qt.Key_PageUp, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => strip.records[0].id === b)
            tryCompare(strip, "selectedIndex", 0)
            compare(Sessions.activeId, primaryId)
            compare(stripList().count, 1)
            compare(deck.activeBrowser, main)
            const third = windowTab(desk, "/background", false)
            compare(desk.page, second.browser)
            tryCompare(desk, "tabCount", 3)
            desk.width = 840
            desk.height = 540
            tryVerify(() => {
                const viewport = js(desk.page, "[innerWidth,innerHeight]")
                return viewport && Math.abs(viewport[0] * desk.page.zoomFactor - desk.page.width) < 2
                    && Math.abs(viewport[1] * desk.page.zoomFactor - desk.page.height) < 2
            })
            desk.update()
            verify(waitForRendering(desk.page))
            compare(strip.height, 36)
            verify(desk.page.height >= desk.height - 110)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(desk.page, "desktop-tabs.png"))
            const select = findChild(strip, "feriaStripTab_" + third.sessionId)
            tryVerify(() => select && select.visible)
            mouseClick(select)
            tryVerify(() => desk.entry === third)
            tryCompare(third.browser, "activeFocus", true)
            const thirdId = third.sessionId
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => !deck.entries[thirdId])
            tryCompare(desk, "tabCount", 2)
            tryCompare(desk, "sessionId", id)
            tryCompare(first.browser, "activeFocus", true)
            keyClick(Qt.Key_T, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(desk, "tabCount", 3)
            tryVerify(() => desk.page?.documentReady && String(desk.page.url) === FixtureUrl + "/background", 15000)
            verify(desk.sessionId !== thirdId)
            compare(Sessions.activeId, primaryId)
            verify(deck.presentTab(id))
            tryVerify(() => desk.entry === first)
            mouseClick(findChild(desk.contentItem, "feriaWindowReturn"))
            tryCompare(Sessions, "activeId", id)
            tryCompare(desk, "tabCount", 2)
            verify(desk.visible && desk.live() && desk.page !== first.browser)
            compare(deck.activeBrowser, first.browser)
            compare(first.browser.Window.window, stage.Window.window)
            compare(js(first.browser, "window.draft"), "untouched")
            verify(!deck.hostCommand(lease, "reload", ""))
            desk.close()
            tryCompare(deck, "desktopTabCount", 0, 15000)
            compare(Sessions.activeId, id)
            compare(Sessions.browsers().length, 2)
        }
        function windowTabMenu(desk, id) {
            const strip = findChild(desk.contentItem, "feriaWindowTabs")
            const button = findChild(strip, "feriaStripTab_" + id)
            tryVerify(() => button && button.visible && button.width > 40)
            desk.update()
            verify(waitForRendering(desk.page))
            mouseClick(button, 22, button.height / 2, Qt.RightButton)
            const menu = findChild(strip, "feriaTabContext")
            tryCompare(menu, "opened", true)
            return menu
        }
        function test_dragBackToFeria() {
            const desk = detachedPage("/bring-back", false)
            const id = desk.sessionId, page = desk.page, lease = desk.lease
            const version = page.navigationGeneration
            const strip = desk.tabStrip
            desk.width = 360
            desk.height = 340
            desk.x = 310
            desk.y = 250
            tryVerify(() => deck.embeddedTabStrip?.visible && strip.width === 344)
            const destination = deck.embeddedTabStrip
            const point = destination.mapToGlobal(145, 18)
            const from = findChild(strip, "feriaStripTab_" + id)
            const local = from.mapFromGlobal(point.x, point.y)
            const target = deck.tabLanding(id, point)
            verify(!!target && target.hostId === "embedded")
            // The location is still over the target strip but a different
            // native window now covers it. A delayed release must do nothing.
            desk.x = Math.max(0, Math.floor(point.x) - 40)
            desk.y = Math.max(0, Math.floor(point.y) - 40)
            tryVerify(() => FeriaBrowserPolicy.windowAtPoint(desk, point))
            verify(!deck.tabLanding(id, point))
            verify(!deck.finishTabDrop(lease, target, point))
            compare(desk.page, page)
            desk.x = 310
            desk.y = 250
            tryVerify(() => FeriaBrowserPolicy.windowAtPoint(stage.Window.window, point))
            verify(waitForRendering(page))
            mouseMove(from, 42, 18)
            tryCompare(from, "hovered", true)
            mousePress(from, 42, 18, Qt.LeftButton)
            try {
                mouseMove(from, 42, 48, 30, Qt.LeftButton)
                mouseMove(from, local.x, local.y, 50, Qt.LeftButton)
                tryCompare(destination, "receiving", true)
                compare(strip.landing.hostId, "embedded")
            } finally {
                mouseRelease(from, local.x, local.y, Qt.LeftButton)
            }
            tryVerify(() => deck.activeBrowser === page && page.Window.window === stage.Window.window)
            compare(page.navigationGeneration, version)
            tryCompare(destination, "receiving", false)
            verify(!deck.hostLeaseCurrent(lease))
            compare(deck.desktopTabCount, 0)
            tryCompare(stage.Window.window, "active", true)
        }
        function test_dragToWindow() {
            const desk = detachedPage("/drag-me", false)
            const main = Sessions.activeId
            const entry = desk.entry, id = entry.sessionId, page = entry.browser
            compare(js(page, "window.draft='dragged';window.draft"), "dragged")
            const peer = deck.openDesktopTab(false, FixtureUrl + "/receiver")
            const receiving = deck.entries[peer].hostWindow
            tryVerify(() => receiving?.live() && receiving.page.documentReady && !receiving.page.loading, 15000)
            desk.width = 350
            desk.height = 380
            desk.x = 18
            desk.y = 140
            receiving.width = 350
            receiving.height = 380
            receiving.x = 416
            receiving.y = 140
            desk.requestActivate()
            page.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            const source = desk.tabStrip, destination = receiving.tabStrip
            tryVerify(() => source.width === 334 && destination.width === 334)
            const from = findChild(source, "feriaStripTab_" + id)
            const point = destination.mapToGlobal(65, 18)
            const local = from.mapFromGlobal(point.x, point.y)
            verify(local.x > desk.width)
            verify(FeriaBrowserPolicy.windowAtPoint(receiving, point))
            verify(!FeriaBrowserPolicy.windowAtPoint(desk, point))
            const landing = deck.tabLanding(id, point)
            verify(landing && landing.id === peer)
            verify(!deck.tabLanding(id, Qt.point(point.x, point.y + 90)))
            const release = cancel => {
                mouseMove(from, 42, 18)
                tryCompare(from, "hovered", true)
                mousePress(from, 42, 18, Qt.LeftButton)
                try {
                    mouseMove(from, 79, 18, 30, Qt.LeftButton)
                    mouseMove(from, local.x, local.y, 70, Qt.LeftButton)
                    tryCompare(source, "dragging", id)
                    tryCompare(destination, "receiving", true)
                    compare(source.landing.id, peer)
                    if (cancel) {
                        receiving.update()
                        verify(waitForRendering(receiving.page))
                        if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(receiving.page, "window-drop.png"))
                        keyClick(Qt.Key_Escape)
                        tryCompare(source, "dragging", "")
                        tryCompare(destination, "receiving", false)
                    }
                } finally {
                    mouseRelease(from, local.x, local.y, Qt.LeftButton)
                }
            }
            release(true)
            compare(desk.entry, entry)
            compare(receiving.tabCount, 1)
            release(false)
            tryVerify(() => receiving.entry === entry && page.Window.window === receiving)
            tryCompare(destination, "receiving", false)
            compare(receiving.tabCount, 2)
            compare(Sessions.activeId, main)
            compare(js(page, "window.draft"), "dragged")
        }
        function test_moveBetweenWindows() {
            const desk = detachedPage("/a", false)
            const main = Sessions.activeId
            const first = desk.entry
            const second = windowTab(desk, "/second")
            const id = second.sessionId, moved = second.browser
            compare(js(moved, "window.notes='window draft';window.notes"), "window draft")
            const generation = moved.navigationGeneration, lease = desk.lease
            const third = deck.openDesktopTab(false, FixtureUrl + "/third")
            const receiving = deck.entries[third].hostWindow
            tryVerify(() => receiving && receiving.live() && receiving.page.documentReady && !receiving.page.loading, 15000)
            compare(deck.otherWindows(id).length, 1)
            const targets = deck.otherWindows(id)
            const added = windowTab(receiving, "/fourth")
            verify(!deck.moveToWindow(lease, targets[0]))
            compare(desk.entry, second)
            desk.requestActivate()
            moved.forceActiveFocus()
            tryVerify(() => Fixture.focusWindowMatches(desk))
            const actions = windowTabMenu(desk, id)
            const move = findChild(actions.contentItem, "feriaTabMoveWindow_0")
            tryVerify(() => move && move.visible && move.enabled && move.text.includes("/fourth"))
            desk.update()
            verify(waitForRendering(desk.page))
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(moved, "desktop-move.png"))
            mouseClick(move)
            tryVerify(() => receiving.entry === second && second.hostWindow === receiving)
            tryVerify(() => Fixture.focusWindowMatches(receiving))
            compare(receiving.tabCount, 3)
            compare(desk.tabCount, 1)
            compare(desk.entry, first)
            verify(!added.browser.visible && first.browser.visible && moved.visible)
            compare(moved.Window.window, receiving)
            compare(moved.navigationGeneration, generation)
            compare(js(moved, "window.notes"), "window draft")
            verify(!deck.hostCommand(lease, "reload"))
            compare(Sessions.activeId, main)
            // Moving from a window back to the app, even for a background
            // tab, preserves the live page and its original parent.
            verify(receiving.selectTab(third))
            const context = windowTabMenu(receiving, id)
            const back = findChild(context.contentItem, "feriaTabReturn")
            tryVerify(() => back && back.visible && back.enabled)
            receiving.update()
            verify(waitForRendering(receiving.page))
            mouseClick(back)
            tryCompare(Sessions, "activeId", id)
            tryVerify(() => deck.activeBrowser === moved && moved.visible)
            compare(receiving.sessionId, third)
            compare(receiving.tabCount, 2)
            compare(moved.Window.window, stage.Window.window)
            compare(js(moved, "window.notes"), "window draft")
            compare(moved.navigationGeneration, generation)
            verify(deck.otherWindows(id).length === 2)
            const choice = deck.otherWindows(id).find(row => row.id === first.sessionId)
            verify(deck.moveToWindow(Sessions.browserIdentity(id), choice))
            tryVerify(() => desk.page === moved && moved.Window.window === desk)
            compare(Sessions.activeId, main)
            compare(desk.tabCount, 2)
            compare(js(moved, "window.notes"), "window draft")
            const otherLease = desk.lease
            verify(deck.detachTab(id, false))
            const newWindow = second.hostWindow
            verify(newWindow !== desk && newWindow !== receiving)
            tryVerify(() => newWindow.live() && newWindow.page === moved)
            compare(newWindow.tabCount, 1)
            compare(desk.tabCount, 1)
            verify(!deck.hostCommand(otherLease, "reload"))
            compare(js(moved, "window.notes"), "window draft")
        }
        function test_moveWindowBoundaries() {
            const desk = detachedPage("/private", true)
            const secret = desk.entry
            const main = Sessions.activeId
            const otherId = deck.openDesktopTab(false, FixtureUrl + "/regular")
            const other = deck.entries[otherId].hostWindow
            const separate = deck.openDesktopTab(false, FixtureUrl + "/different", "Different")
            const blocked = deck.entries[separate].hostWindow
            tryVerify(() => other.live() && other.page.documentReady && blocked.live() && blocked.page.documentReady, 15000)
            compare(deck.otherWindows(secret.sessionId).length, 0)
            compare(deck.otherWindows(otherId).length, 0)
            compare(deck.otherWindows(separate).length, 0)
            const destination = {id:otherId, hostId:other.presentationId}
            verify(!deck.moveToWindow(desk.lease, destination))
            verify(!deck.moveToWindow(blocked.lease, destination))
            compare(deck.otherWindows(main).length, 1)
            compare(deck.otherWindows(main)[0].id, otherId)
            compare(desk.page, secret.browser)
            verify(desk.page.profile.offTheRecord)
            verify(!other.page.profile.offTheRecord)
            const id = secret.sessionId, old = desk.lease
            const privatePeer = deck.openDesktopTab(true, FixtureUrl + "/private-peer")
            const receiving = deck.entries[privatePeer].hostWindow
            tryVerify(() => receiving.live() && receiving.page.documentReady, 15000)
            const targets = deck.otherWindows(id)
            compare(targets.length, 1)
            compare(targets[0].id, privatePeer)
            verify(deck.moveToWindow(old, targets[0]))
            tryVerify(() => receiving.entry === secret && receiving.tabCount === 2)
            verify(receiving.privateMode && receiving.page.profile.offTheRecord)
            verify(!deck.hostLeaseCurrent(old))
            compare(Sessions.activeId, main)
            verify(!FeriaAccount.browserHistory.some(row => row.url.includes("private")))
        }
        function test_windowTabAdoption() {
            const desk = detachedPage("/a", false)
            const source = desk.entry, main = Sessions.activeId
            const page = source.browser
            desk.update()
            verify(waitForRendering(page))
            mouseClick(page, 32, 76, Qt.LeftButton, Qt.ControlModifier)
            tryCompare(desk, "tabCount", 2, 10000)
            const child = Object.values(deck.entries).find(item => item !== source && item.hostWindow === desk)
            verify(!!child)
            tryVerify(() => child.adoptionState === "observed" && child.browser.documentReady, 15000)
            compare(String(child.browser.url), FixtureUrl + "/b")
            compare(child.browser.profile, page.profile)
            compare(desk.entry, source)
            verify(!child.browser.visible)
            verify(Sessions.moveBrowser(child.sessionId, -1))
            keyClick(Qt.Key_PageDown, Qt.ControlModifier)
            tryVerify(() => desk.entry === child)
            tryCompare(child.browser, "activeFocus", true)
            keyClick(Qt.Key_W, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => !Object.values(deck.entries).some(entry => !!entry.hostWindow), 15000)
            compare(Sessions.activeId, main)
            compare(Sessions.browsers().length, 1)
        }
        function test_windowMultiSelect() {
            const desk = detachedPage("/one", false)
            const first = desk.entry, main = Sessions.activeId
            const second = windowTab(desk, "/two")
            const third = windowTab(desk, "/three")
            const strip = findChild(desk.contentItem, "feriaWindowTabs")
            const panel = findChild(strip, "feriaTabSelection")
            desk.update()
            verify(waitForRendering(desk.page))
            const button = findChild(strip, "feriaStripTab_" + first.sessionId)
            mouseClick(button, button.width / 2, button.height / 2, Qt.LeftButton, Qt.ControlModifier)
            tryCompare(strip, "picking", true)
            compare(panel.rows.map(row => row.id), [first.sessionId, third.sessionId])
            desk.update()
            verify(waitForRendering(desk.page))
            mouseClick(findChild(strip, "feriaSelectionActions"))
            tryCompare(panel, "opened", true)
            waitForRendering(desk.page)
            mouseClick(findChild(panel.contentItem, "feriaPinSelection"))
            tryCompare(panel, "visible", false)
            tryVerify(() => !!Sessions.get(first.sessionId).target.pinned && !!Sessions.get(third.sessionId).target.pinned)
            verify(!Sessions.get(second.sessionId).target.pinned && !Sessions.get(main).target.pinned)
            const b = second.sessionId
            verify(desk.closeQueue.start(first.sessionId, "others"))
            tryVerify(() => !deck.entries[b] && !desk.closingTabs)
            compare(desk.tabCount, 2)
            compare(Sessions.activeId, main)
            desk.page.forceActiveFocus()
            keyClick(Qt.Key_W, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => Sessions.browsers().length === 1)
            compare(Sessions.activeId, main)
        }
        function test_windowSelectionKeys() {
            const desk = detachedPage("/kept", false)
            const first = desk.entry, main = Sessions.activeId
            const b = windowTab(desk, "/two").sessionId
            const c = windowTab(desk, "/three").sessionId
            const strip = findChild(desk.contentItem, "feriaWindowTabs")
            const button = findChild(strip, "feriaStripTab_" + b)
            function selectPair() {
                desk.update()
                verify(waitForRendering(desk.page))
                mouseClick(button, button.width / 2, button.height / 2, Qt.LeftButton, Qt.ControlModifier)
                tryCompare(strip, "picking", true)
            }
            selectPair()
            keyClick(Qt.Key_Escape)
            tryCompare(strip, "picking", false)
            compare(desk.tabCount, 3)
            selectPair()
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => !deck.entries[b] && !deck.entries[c] && !desk.closingTabs)
            tryVerify(() => desk.entry === first)
            compare(desk.tabCount, 1)
            compare(Sessions.activeId, main)
        }
        function test_windowMenuRouting() {
            const desk = detachedPage("/current", false)
            const first = desk.entry
            const main = Sessions.activeId
            function openLibrary() {
                // Closing the current page can unload its command surface.
                // Only interact with the controls of the live presentation.
                tryVerify(() => !!desk.actions?.available)
                desk.actions.showSection("tabs")
                tryVerify(() => !!desk.actions?.library?.opened)
                return desk.actions.library
            }
            const library = openLibrary()
            library.showTabActions(desk.sessionId)
            const duplicate = findChild(library.contentItem, "feriaTabDuplicate")
            tryVerify(() => duplicate && duplicate.visible && duplicate.enabled)
            desk.update()
            verify(waitForRendering(desk.page))
            mouseClick(duplicate)
            tryCompare(desk, "tabCount", 2)
            verify(desk.entry !== first)
            const copy = desk.entry
            tryVerify(() => copy.browser.documentReady && String(copy.browser.url) === FixtureUrl + "/current", 15000)
            verify(copy.browser !== first.browser)
            verify(desk.command("close"))
            tryVerify(() => desk.entry === first)
            const recent = openLibrary()
            tryVerify(() => recent.closedRows.length === 1)
            recent.showingClosed = true
            recent.switchTab(recent.closedRows[0].id)
            tryCompare(desk, "tabCount", 2)
            const restored = desk.entry
            verify(restored !== first)
            tryVerify(() => restored.browser.documentReady && !restored.reopenRecordId, 15000)
            compare(Sessions.activeId, main)
            openLibrary().newTab(true)
            tryVerify(() => Object.values(deck.entries).some(row => row.hostWindow?.privateMode))
            const other = Object.values(deck.entries).find(row => row.hostWindow?.privateMode)
            verify(other.hostWindow !== desk && other.browser.profile.offTheRecord)
            compare(desk.entry, restored)
            compare(desk.tabCount, 2)
            compare(Sessions.activeId, main)
        }
        function test_reopenWindow_data() {
            return [{tag:"keyboard",forget:false}, {tag:"from-list",forget:true}]
        }
        function test_reopenWindow(data) {
            const desk = detachedPage("/chapter-one", false)
            const main = Sessions.activeId
            const first = desk.sessionId
            const second = windowTab(desk, "/chapter-two").sessionId
            const third = windowTab(desk, "/chapter-three", false).sessionId
            const previous = [first, second, third]
            verify(Sessions.organizeBrowser(first, true, ""))
            verify(Sessions.groupBrowserTabs([second, third], "Chapters", 4, desk.presentationId))
            compare(desk.sessionId, second)
            desk.close()
            tryVerify(() => previous.every(id => !deck.entries[id]), 15000)
            compare(Sessions.activeId, main)
            const original = Sessions.closedBrowserRecords("browser")
            compare(original.length, 3)
            const group = original[0].windowGroup
            verify(!!group && original.every(row => row.windowGroup === group))
            const rows = deck.closedWindowPages(group)
            compare(rows.map(row => row.windowIndex), [0,1,2])
            compare(rows.map(row => row.windowSelected), [false,true,false])
            verify(!rows[0].descriptor.windowGroup && !rows[1].descriptor.windowSelected)
            if (data.forget) verify(Sessions.forgetBrowserClose(rows[2].recordId))
            const expectedCount = data.forget ? 2 : 3
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            deck.activeBrowser.forceActiveFocus()
            if (data.forget) {
                resize(640, 500)
                keyClick(Qt.Key_A, Qt.ControlModifier | Qt.ShiftModifier)
                tryCompare(menu(), "opened", true)
                waitForRendering(stage)
                mouseClick(tool("feriaShowClosedTabs"))
                tryCompare(menu(), "showingClosed", true)
                const row = menu().closedRows.find(item => item.windowCount === 2)
                verify(!!row)
                const recover = tool("feriaReopenWindow_" + row.id)
                waitForRendering(stage)
                shot("reopen-window-list")
                mouseClick(recover)
                tryCompare(menu(), "visible", false)
            } else keyClick(Qt.Key_T, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => Sessions.browsers().length === expectedCount + 1)
            const pages = Sessions.browsers().filter(row => row.id !== main).map(row => deck.entries[row.id])
            const host = pages[0].hostWindow
            verify(host && host.visible && host.tabbed && !host.privateMode)
            tryCompare(host, "tabCount", expectedCount)
            compare(host.sessionId, pages[1].sessionId)
            compare(Sessions.activeId, main)
            compare(deck.restoreClosedWindow(group), "")
            for (let i = 0; i < expectedCount; ++i) {
                const entry = pages[i]
                compare(entry.hostWindow, host)
                verify(!previous.includes(entry.sessionId))
                tryVerify(() => entry.browser.documentReady && !entry.browser.loading, 15000)
                compare(String(entry.browser.url), rows[i].descriptor.url)
                compare(!!entry.descriptor.pinned, !i)
                if (i) compare(entry.descriptor.tabGroup, "Chapters")
            }
            tryVerify(() => Sessions.closedBrowserRecords("browser").length === 0)
            compare(deck.restoreClosedTab(), "")
        }
        function test_reopenWindowWithNewTab() {
            const desk = detachedPage("/first", false)
            const original = Sessions.activeId
            const blank = desk.newTab("", true)
            verify(!!blank)
            tryCompare(desk, "blank", true)
            tryVerify(() => desk.page && desk.page.documentReady && !desk.page.loading)
            desk.close()
            tryVerify(() => Sessions.closedBrowserRecords("browser").length === 2, 15000)
            const selected = deck.restoreClosedTab()
            verify(!!selected)
            const second = deck.entries[selected].hostWindow
            verify(!!second && second.visible)
            tryCompare(second, "tabCount", 2)
            tryCompare(second, "blank", true)
            tryVerify(() => Sessions.closedBrowserRecords("browser").length === 0, 15000)
            second.requestActivate()
            tryCompare(second, "active", true)
            second.editAddress(false)
            const toolbar = findChild(second.contentItem, "feriaWindowToolbar")
            const bar = findChild(findChild(toolbar, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            tryCompare(bar, "activeFocus", true)
            keyClick(Qt.Key_1, Qt.ControlModifier)
            tryCompare(second.tabStrip, "selectedIndex", 0)
            tryCompare(toolbar, "addressOpen", false)
            tryCompare(toolbar, "currentUrl", FixtureUrl + "/first")
            compare(Sessions.activeId, original)
        }
        function test_retryCloseKeepsWindowSetsSeparate() {
            const desk = detachedPage("/first-page", false)
            const guarded = windowTab(desk, "/hosting")
            const page = guarded.browser
            const point = js(page, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(page)
            mouseClick(page, point[0], point[1])
            tryVerify(() => js(page, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            const last = windowTab(desk, "/already-closed", false).sessionId
            desk.close()
            tryVerify(() => !!guarded.closeConsent, 15000)
            verify(!deck.entries[last])
            verify(deck.answerClose(guarded.sessionId, guarded.closeConsent.attempt, false))
            tryCompare(desk, "closingTabs", false)
            tryVerify(() => guarded.closeController.canTransfer(), 10000)
            const prior = Sessions.closedBrowserRecords("browser")
            compare(prior.length, 1)
            compare(deck.restoreClosedWindow(prior[0].windowGroup), "")
            desk.close()
            tryVerify(() => !!guarded.closeConsent, 10000)
            verify(deck.answerClose(guarded.sessionId, guarded.closeConsent.attempt, true))
            tryVerify(() => Sessions.closedBrowserRecords("browser").length === 3)
            const current = Sessions.closedBrowserRecords("browser")[0]
            verify(current.windowGroup && current.windowGroup !== prior[0].windowGroup)
            compare(deck.closedWindowPages(current.windowGroup).length, 2)
            verify(Sessions.clearBrowserCloses(0))
            compare(deck.restoreClosedWindow(current.windowGroup), "")
        }
        function test_windowCloseConsent() {
            const desk = detachedPage("/one", true)
            const main = Sessions.activeId
            const earlier = desk.entry
            const guarded = windowTab(desk, "/hosting")
            const page = guarded.browser
            const point = js(page, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(page)
            mouseClick(page, point[0], point[1])
            tryVerify(() => js(page, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            verify(desk.selectTab(earlier.sessionId))
            compare(page.visible, false)
            desk.close()
            tryVerify(() => !!guarded.closeConsent, 10000)
            tryVerify(() => desk.entry === guarded)
            verify(page.visible && !deck.embeddedConsent)
            verify(deck.answerClose(guarded.sessionId, guarded.closeConsent.attempt, false))
            tryCompare(desk, "closingTabs", false)
            tryCompare(guarded, "closePending", false)
            verify(earlier.browser && !earlier.closePending && desk.visible)
            compare(Sessions.activeId, main)
            compare(desk.tabCount, 2)
            tryVerify(() => guarded.closeController.canTransfer(), 10000)
            desk.close()
            tryVerify(() => !!guarded.closeConsent, 10000)
            verify(deck.answerClose(guarded.sessionId, guarded.closeConsent.attempt, true))
            tryVerify(() => !Object.values(deck.entries).some(item => !!item.hostWindow), 15000)
            compare(Sessions.activeId, main)
            compare(Sessions.closedBrowserRecords("browser").length, 0)
            verify(!FeriaAccount.browserHistory.some(row => row.url.endsWith("/hosting")))
        }
        function test_desktopWindow() {
            const a = open("/a")
            keyClick(Qt.Key_N, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", a)
            tryVerify(() => Sessions.browsers().length === 2)
            const id = Sessions.browsers().find(row => row.id !== a).id
            const entry = deck.entries[id]
            tryVerify(() => entry && entry.hostWindow && entry.hostWindow.visible)
            const desk = entry.hostWindow
            const page = entry.browser
            const lease = desk.lease
            compare(page.Window.window, desk)
            const toolbar = findChild(desk.contentItem, "feriaWindowToolbar")
            tryCompare(toolbar, "addressOpen", true, 10000)
            const field = findChild(findChild(toolbar, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            tryCompare(field, "activeFocus", true)
            field.text = FixtureUrl + "/detached"
            keyClick(Qt.Key_Return)
            tryVerify(() => String(page.url) === FixtureUrl + "/detached" && page.documentReady, 15000)
            compare(Sessions.activeId, a)
            compare(deck.activeBrowser, deck.browserForSession(a))
            verify(Fixture.focusWindowMatches(desk))
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(field, "activeFocus", true)
            compare(field.text, FixtureUrl + "/detached")
            field.text = FixtureUrl + "/elsewhere"
            keyClick(Qt.Key_Return)
            tryVerify(() => String(page.url) === FixtureUrl + "/elsewhere" && page.documentReady, 15000)
            tryCompare(toolbar, "canGoBack", true)
            keyClick(Qt.Key_Left, Qt.AltModifier)
            tryVerify(() => String(page.url) === FixtureUrl + "/detached" && page.documentReady, 15000)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(page.pageTools, "findOpen", true)
            const find = desk.findPanel
            tryCompare(find, "opened", true)
            tryCompare(find.input, "activeFocus", true)
            for (const letter of "comet") keyClick(letter)
            tryCompare(page.pageTools, "query", "comet")
            tryCompare(page.pageTools, "pending", false, 10000)
            tryCompare(page.pageTools, "numberOfMatches", 3, 10000)
            wait(180)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(page, "desktop.png"))
            keyClick(Qt.Key_Escape)
            tryCompare(page.pageTools, "findOpen", false)
            compare(js(page, "window.sessionMarker=32; window.sessionMarker"), 32)
            mouseClick(findChild(desk.contentItem, "feriaWindowReturn"))
            tryCompare(Sessions, "activeId", id)
            tryCompare(entry, "hostWindow", null)
            compare(page, deck.activeBrowser)
            compare(page.Window.window, stage.Window.window)
            verify(!deck.hostCommand(lease, "navigate", FixtureUrl + "/wrong-window"))
            compare(js(page, "window.sessionMarker"), 32)
        }
        function test_detachExistingPage() {
            const a = open("/a", true)
            const b = open("/b", true)
            const view = deck.activeBrowser
            compare(js(view, "window.sessionMarker=17; window.sessionMarker"), 17)
            host().showBrowserTools("tabs")
            tryCompare(menu(), "opened", true)
            menu().showTabActions(b)
            waitForRendering(stage)
            mouseClick(tool("feriaTabWindow"))
            tryCompare(Sessions, "activeId", a)
            const entry = deck.entries[b]
            tryVerify(() => !!entry.hostWindow && entry.hostWindow.visible)
            const desk = entry.hostWindow
            compare(view.Window.window, desk)
            verify(desk.privateMode)
            verify(view.profile.offTheRecord)
            compare(js(view, "window.sessionMarker"), 17)
            tryCompare(findChild(host(), "feriaTabStrip"), "count", 1)
            desk.close()
            tryVerify(() => !deck.entries[b], 15000)
            compare(Sessions.activeId, a)
            compare(deck.closedTabs.length, 0)
        }
        function test_viewSource() {
            const id = open("/source")
            const page = deck.activeBrowser
            const location = String(page.url)
            const count = FeriaAccount.browserHistory.length
            verify(!FeriaBrowserPolicy.allowsNavigation("view-source:" + location))
            keyClick(Qt.Key_U, Qt.ControlModifier)
            tryVerify(() => deck.inspector && deck.inspector.sourceMode, 10000)
            const tools = deck.inspector
            const view = tools.view
            compare(String(tools.sourceAddress), location)
            compare(view.profile, page.profile)
            verify(!view.settings.javascriptEnabled)
            verify(!tools.attached)
            tryVerify(() => tools.sourceReady || tools.sourceFailed, 20000)
            verify(tools.sourceReady, String(view.url))
            compare(String(view.url), "view-source:" + location)
            tryVerify(() => Fixture.focusWindowMatches(tools))
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(view, "source-before.png"))
            keyClick(Qt.Key_F, Qt.ControlModifier)
            const search = findChild(tools, "feriaSourceFind")
            tryCompare(search, "activeFocus", true)
            const results = findChild(tools, "feriaSourceMatches")
            search.text = "<h1>"
            tryCompare(results, "text", "1 / 1", 10000)
            compare(Sessions.activeId, id)
            compare(String(page.url), location)
            compare(FeriaAccount.browserHistory.length, count)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(view, "source.png"))
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(deck, "inspector", null)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1)
        }
        function test_developerTools() {
            const id = deck.openWebTab(false, true, FixtureUrl + "/inspection")
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 15000)
            const page = deck.activeBrowser
            page.forceActiveFocus()
            tryCompare(page, "activeFocus", true)
            keyClick(Qt.Key_I, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => !!deck.inspector && deck.inspector.attached, 10000)
            const tools = deck.inspector
            const view = tools.view
            compare(view.inspectedView, page)
            compare(page.devToolsView, view)
            compare(view.profile, page.profile)
            compare(Sessions.browsers().length, 1)
            compare(Sessions.activeId, id)
            verify(!page.videoStatsEnabled)
            compare(FeriaBrowserPolicy.runtimeViewCount, 2)
            tryVerify(() => String(view.url).startsWith("devtools://") && !view.loading, 20000)
            // Chromium reports the frontend URL before the Elements tree
            // has painted. Search the rendered tree for our page's body.
            let searching = false, matched = false
            tryVerify(() => {
                if (!searching && !matched) {
                    searching = true
                    view.findText("body", 0, found => { matched = !!found; searching = false })
                }
                return matched
            }, 20000)
            view.findText("")
            wait(350)
            if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(view, "inspector.png"))
            verify(deck.inspectPage(page, false))
            compare(deck.inspector, tools)
            tools.close()
            tryCompare(deck, "inspector", null)
            tryCompare(page, "devToolsView", null)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1)
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            mouseClick(page, 26, 76, Qt.RightButton)
            tryCompare(page.pageMenu, "visible", true)
            const action = page.pageMenu.entry("feriaPageMenuInspect")
            verify(action && action.visible)
            action.triggered()
            tryVerify(() => deck.inspector && deck.inspector.attached)
            tryVerify(() => String(deck.inspector.view.url).startsWith("devtools://") && !deck.inspector.view.loading, 20000)
            const secret = deck.openWebTab(true, true, FixtureUrl + "/private")
            tryCompare(deck, "inspector", null)
            tryCompare(page, "devToolsView", null)
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 15000)
            verify(!deck.inspectPage(page, false))
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 2)
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            deck.activeBrowser.forceActiveFocus()
            keyClick(Qt.Key_F12)
            tryVerify(() => deck.inspector && deck.inspector.attached, 10000)
            verify(deck.inspector.view.profile.offTheRecord)
            verify(deck.closePage(secret))
            tryCompare(deck, "inspector", null)
            tryVerify(() => !deck.privateProfile, 15000)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1, 10000)
        }
        function test_menuSkipsHiddenActions() {
            const page = webPage("/a")
            mouseClick(page, 320, 300, Qt.RightButton)
            const popup = page.pageMenu
            tryCompare(popup, "opened", true)
            for (const item of popup.entries()) {
                if (!item.visible) verify(!item.enabled, item.objectName)
            }
            const first = popup.entry("feriaPageMenuShare")
            const next = popup.entry("feriaPageMenuReload")
            keyClick(Qt.Key_Down)
            tryCompare(first, "highlighted", true)
            keyClick(Qt.Key_Down)
            tryCompare(next, "highlighted", true)
            keyClick(Qt.Key_Up)
            tryCompare(first, "highlighted", true)
            keyClick(Qt.Key_Escape)
            tryCompare(popup, "visible", false)
        }

        function test_shortLinkMenu() {
            resize(820, 416)
            const page = webPage("/daily")
            verify(js(page, "(()=>{const img=document.getElementById('dailyImage'),a=document.createElement('a');a.href='/b';img.before(a);a.append(img);return img.naturalWidth>0})()"))
            waitForRendering(stage)
            mouseClick(page, 65, 175, Qt.RightButton)
            const popup = page.pageMenu
            tryCompare(popup, "opened", true)
            const action = popup.entry("feriaPageMenuInspect")
            verify(action && action.visible && action.enabled)
            const view = popup.contentItem
            function inFrame(item) {
                const p = item.mapToItem(page, 0, 0)
                const inner = item.mapToItem(view, 0, 0)
                return p.y >= 0 && p.y + item.height <= page.height
                    && inner.y >= -0.5 && inner.y + item.height <= view.height + 0.5
            }
            tryVerify(() => view.contentHeight > view.height && view.height > 0)
            tryVerify(() => inFrame(popup.entry("feriaPageMenuWindowLink")))
            for (let i = 0; i < popup.count + 1 && !action.highlighted; ++i) keyClick(Qt.Key_Down)
            tryVerify(() => inFrame(view) && inFrame(action))
            verify(action.highlighted)
            compare(String(action.background.color), String(popup.menuColors.glassHi))
            compare(String(action.contentItem.color), String(popup.menuColors.ink))
            shot("menu-bottom")
            keyClick(Qt.Key_Escape)
            tryCompare(popup, "visible", false)
            mouseClick(page, 65, 175, Qt.RightButton)
            tryCompare(popup, "opened", true)
            tryVerify(() => inFrame(popup.entry("feriaPageMenuWindowLink")))
            shot("menu-reopen")
            keyClick(Qt.Key_Escape)
            tryCompare(popup, "visible", false)
        }

        function test_windowLinkContext() {
            const desk = detachedPage("/a", true)
            const page = desk.page
            const main = deck.activeBrowser
            const prior = Sessions.browsers().map(row => row.id)
            desk.update()
            verify(waitForRendering(page))
            mouseClick(page, 32, 76, Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            const link = page.pageMenu.entry("feriaPageMenuBackgroundLink")
            verify(link && link.visible && link.enabled)
            waitForRendering(page)
            mouseClick(link)
            tryVerify(() => Sessions.browsers().length === prior.length + 1)
            const bg = Sessions.browsers().find(row => !prior.includes(row.id))
            verify(bg && bg.target.privateBrowsing)
            const child = deck.entries[bg.id].browser
            compare(child.profile, page.profile)
            compare(deck.entries[bg.id].hostWindow, desk)
            compare(desk.tabCount, 2)
            verify(!child.visible && page.visible && desk.page === page)
            tryVerify(() => child.documentReady && String(child.url) === FixtureUrl + "/b", 15000)
            compare(deck.activeBrowser, main)
            compare(String(page.url), FixtureUrl + "/a")
            const before = Sessions.browsers().length
            child.linkTabRequested(FixtureUrl + "/hidden", false)
            compare(Sessions.browsers().length, before)
        }
        function previewFrom(page) {
            const prior = Sessions.browsers().map(row => row.id)
            const main = Sessions.activeId
            page.Window.window.update()
            waitForRendering(page)
            mouseClick(page, 32, 76, Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            const action = page.pageMenu.entry("feriaPageMenuPreviewLink")
            verify(action && action.visible && action.enabled)
            waitForRendering(page)
            mouseClick(action)
            tryVerify(() => Sessions.browsers().length === prior.length + 1)
            const row = Sessions.browsers().find(item => !prior.includes(item.id))
            const preview = deck.entries[row.id].hostWindow
            tryVerify(() => preview?.previewing && preview.actions?.available && preview.page?.documentReady
                && String(preview.page.url) === FixtureUrl + "/b", 15000)
            tryVerify(() => Fixture.focusWindowMatches(preview))
            compare(preview.page.profile, page.profile)
            compare(preview.entry.workspace, deck.entries[page.accountSessionId].workspace)
            verify(!preview.tabStrip.visible && !findChild(preview.contentItem, "feriaWindowBookmarks").visible)
            verify(findChild(preview.contentItem, "feriaWindowToolbar").visible)
            compare(Sessions.activeId, main)
            verify(page.visible)
            compare(String(page.url), FixtureUrl + "/a")
            return preview
        }
        function test_keepPreview_data() {
            return [{tag:"main", separate:false}, {tag:"private window", separate:true}]
        }
        function test_keepPreview(data) {
            const owner = data.separate ? detachedPage("/a", true) : null
            const source = owner ? owner.page : webPage("/a")
            const main = Sessions.activeId
            const preview = previewFrom(source)
            const id = preview.sessionId
            const child = preview.page
            const lease = preview.lease
            const generation = child.navigationGeneration
            compare(js(child, "window.previewTest = 'present'"), "present")
            if (!owner) {
                const saved = deck.tabDescriptors().find(row => row.restoreId === id)
                verify(!!saved && !saved.restoreWindow && !saved.resumeOnOpen)
            }
            const keep = findChild(preview.contentItem, "feriaWindowReturn")
            tryCompare(keep, "text", "Keep tab")
            verify(keep.visible && keep.enabled)
            waitForRendering(child)
            if (owner && Fixture.evidenceRoot.length) verify(Fixture.captureWindow(child, "link-preview.png"))
            if (owner) {
                preview.width = 340
                tryCompare(keep, "text", "Keep")
                const address = findChild(preview.contentItem, "feriaWindowAddress")
                tryVerify(() => keep.mapToItem(preview.contentItem, keep.width, 0).x <= preview.width
                    && address.width >= 90 && address.visible && address.enabled)
                const endpoint = String(FixtureUrl).split("//")[1]
                tryVerify(() => address.contentItem.text.replace("\n", "").includes(endpoint)
                    && !address.contentItem.truncated)
                verify(address.text.includes(FixtureUrl + "/b"))
                waitForRendering(child)
                if (Fixture.evidenceRoot.length) verify(Fixture.captureWindow(child, "link-preview-small.png"))
            }
            mouseClick(keep)
            tryVerify(() => deck.entries[id].hostWindow === owner)
            tryVerify(() => (owner ? owner.page : deck.activeBrowser) === child && child.visible)
            compare(Sessions.activeId, owner ? main : id)
            verify(!deck.keepPreview(lease))
            compare(child.navigationGeneration, generation)
            compare(js(child, "window.previewTest"), "present")
            if (owner) {
                verify(child.profile.offTheRecord)
                verify(!FeriaAccount.browserHistory.some(item => item.url.endsWith("/b")))
                compare(owner.tabCount, 2)
                compare(String(source.url), FixtureUrl + "/a")
            }
        }
        function test_previewEscape() {
            const source = webPage("/a", true)
            const before = Sessions.activeId
            const preview = previewFrom(source)
            const entry = preview.entry
            const id = entry.sessionId
            const page = preview.page
            const toolbar = findChild(preview.contentItem, "feriaWindowToolbar")
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(toolbar, "addressOpen", true)
            keyClick(Qt.Key_Escape)
            tryCompare(toolbar, "addressOpen", false)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(page.pageTools, "findOpen", true)
            keyClick(Qt.Key_Escape)
            tryCompare(page.pageTools, "findOpen", false)
            verify(preview.previewing && page.visible)
            const generation = page.navigationGeneration
            preview.navigate(FixtureUrl + "/hosting")
            tryVerify(() => page.navigationGeneration > generation && page.documentReady && !page.loading
                && !page.replacementLoadPending && page.title === "Fixture /hosting", 15000)
            const point = js(page, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(page)
            mouseClick(page, point[0], point[1])
            tryVerify(() => js(page, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            keyClick(Qt.Key_Escape)
            tryVerify(() => !!entry.closeConsent, 10000)
            verify(deck.answerClose(id, entry.closeConsent.attempt, false))
            tryVerify(() => preview.canSwitch && entry.closeController.canTransfer(), 10000)
            verify(preview.previewing && page.visible)
            page.forceActiveFocus()
            keyClick(Qt.Key_Escape)
            tryVerify(() => !!entry.closeConsent, 10000)
            verify(deck.answerClose(id, entry.closeConsent.attempt, true))
            tryVerify(() => !deck.entries[id])
            compare(Sessions.activeId, before)
            compare(deck.activeBrowser, source)
            compare(Sessions.closedBrowserRecords("browser").length, 0)
            verify(!FeriaAccount.browserHistory.length)
        }
        function test_previewAfterOwnerClose() {
            const owner = detachedPage("/a", false)
            const previous = owner.entry
            compare(deck.previewLink(previous, "file:///local.txt"), "")
            compare(deck.previewLink(previous, "javascript:alert(1)"), "")
            const current = windowTab(owner, "/a")
            compare(deck.previewLink(previous, FixtureUrl + "/hidden"), "")
            const preview = previewFrom(current.browser)
            const child = preview.page
            const lease = preview.lease
            const id = preview.sessionId
            owner.close()
            tryCompare(deck, "desktopTabCount", 1, 15000)
            verify(deck.keepPreview(lease))
            tryCompare(Sessions, "activeId", id)
            compare(deck.activeBrowser, child)
            compare(deck.desktopTabCount, 0)
        }
        function test_previewMoreTabs() {
            const source = webPage("/a")
            const preview = previewFrom(source)
            const child = preview.page
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(preview, "tabCount", 2)
            verify(!preview.previewing && preview.tabStrip.visible)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(preview, "tabCount", 1)
            compare(preview.page, child)
            verify(!preview.previewing && preview.tabStrip.visible)
            compare(deck.activeBrowser, source)
        }
        function test_linkWindow() {
            const page = webPage("/a", true)
            const source = Sessions.activeId
            waitForRendering(page)
            mouseClick(page, 32, 76, Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            const link = page.pageMenu.entry("feriaPageMenuWindowLink")
            verify(link && link.visible && link.enabled)
            waitForRendering(page)
            mouseClick(link)
            tryCompare(deck, "desktopTabCount", 1, 15000)
            const row = Sessions.browsers().find(item => item.id !== source)
            verify(row && row.target.privateBrowsing)
            const desk = deck.entries[row.id].hostWindow
            tryVerify(() => desk?.page?.documentReady && String(desk.page.url) === FixtureUrl + "/b", 15000)
            compare(desk.page.profile, page.profile)
            verify(desk.page.profile.offTheRecord)
            compare(Sessions.activeId, source)
            verify(page.visible)
            compare(String(page.url), FixtureUrl + "/a")
            verify(!FeriaAccount.browserHistory.length)
        }
        function test_shiftClickWindow() {
            const page = webPage("/a")
            const id = Sessions.activeId
            waitForRendering(page)
            mouseClick(page, 32, 76, Qt.LeftButton, Qt.ShiftModifier)
            tryCompare(deck, "desktopTabCount", 1, 10000)
            const row = Sessions.browsers().find(item => item.id !== id)
            const desk = deck.entries[row.id].hostWindow
            tryVerify(() => desk?.page?.documentReady && String(desk.page.url) === FixtureUrl + "/b", 15000)
            compare(desk.page.profile, page.profile)
            verify(!desk.privateMode)
            compare(Sessions.activeId, id)
            compare(String(page.url), FixtureUrl + "/a")
        }
        function test_privateSplitLink() {
            const source = open("/a", true)
            const view = deck.activeBrowser
            mouseClick(view, 32, 76, Qt.RightButton)
            tryCompare(view.pageMenu, "visible", true)
            const action = view.pageMenu.entry("feriaPageMenuSplitLink")
            verify(action && action.visible)
            action.triggered()
            const split = deck.splitView
            tryCompare(split, "showing", true, 15000)
            compare(Sessions.activeId, source)
            const target = split.second.browser
            tryVerify(() => target.documentReady && String(target.url) === FixtureUrl + "/b", 15000)
            compare(target.profile, view.profile)
            verify(target.profile.offTheRecord)
            compare(Sessions.browsers().length, 2)
            verify(deck.closePage(split.second.sessionId))
            tryCompare(split, "showing", false)
            tryVerify(() => !split.pair)
            compare(Sessions.activeId, source)
            compare(view.width, deck.width)
        }
        function test_splitView() {
            const a = open("/a")
            const left = deck.activeBrowser
            const secret = open("/private", true)
            const b = open("/news")
            const right = deck.activeBrowser
            const split = deck.splitView
            verify(!split.start(secret))
            verify(!split.pair)
            compare(js(right, "window.sessionMarker=51; window.sessionMarker"), 51)
            verify(deck.activate(a))
            tryCompare(world, "hostSessionId", a)
            keyClick(Qt.Key_N, Qt.AltModifier | Qt.ShiftModifier)
            tryCompare(split, "showing", true)
            compare(split.first.browser, left)
            compare(split.second.browser, right)
            tryCompare(left, "visible", true)
            tryCompare(right, "visible", true)
            verify(!deck.entries[secret].browser.visible)
            verify(left.pageTools.active && !right.pageTools.active)
            verify(left.browserRequests.active && !right.browserRequests.active)
            tryCompare(left, "width", Math.round((deck.width - split.handle) / 2))
            compare(left.height, deck.height - split.header)
            wait(250)
            shot("split")
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(left.pageTools, "findOpen", true)
            verify(!right.pageTools.findOpen)
            keyClick(Qt.Key_Escape)
            tryCompare(left.pageTools, "findOpen", false)
            const handle = findChild(split, "feriaSplitDivider")
            const old = left.width
            mouseDrag(handle, handle.width / 2, 90, 90, 0, Qt.LeftButton)
            tryVerify(() => left.width >= old + 60)
            handle.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(left, "width", old)
            // The inactive pane must receive the very click that focuses it.
            mouseClick(right, 35, 78)
            tryCompare(world, "hostSessionId", b)
            tryVerify(() => right.documentReady && String(right.url) === FixtureUrl + "/b", 15000)
            verify(right.pageTools.active && !left.pageTools.active)
            verify(right.browserRequests.active && !left.browserRequests.active)
            verify(right.canGoBack)
            compare(deck.activeBrowser, right)
            mouseClick(findChild(split, "feriaSplitSwap"))
            tryCompare(split.first, "browser", right)
            mouseClick(findChild(split, "feriaSplitLayout"))
            tryCompare(split, "vertical", true)
            compare(right.width, deck.width)
            compare(right.height, split.extent - split.header)
            // The QML geometry updates synchronously. The two Chromium
            // renderers repaint asynchronously after the resize.
            tryVerify(() => js(right, "window.innerWidth") === Math.round(right.width)
                         && js(left, "window.innerWidth") === Math.round(left.width), 15000)
            wait(300)
            shot("split-stacked")
            keyClick(Qt.Key_Right, Qt.ShiftModifier | Qt.AltModifier)
            tryCompare(Sessions, "activeId", a)
            verify(deck.activate(secret))
            tryCompare(split, "showing", false)
            verify(!right.visible && !left.visible)
            verify(deck.activate(b))
            tryCompare(split, "showing", true)
            verify(deck.back(b))
            tryVerify(() => right.documentReady && String(right.url) === FixtureUrl + "/news", 15000)
            mouseClick(findChild(split, "feriaSplitEnd"))
            tryCompare(split, "showing", false)
            compare(deck.browserForSession(a), left)
            compare(deck.browserForSession(b), right)
            compare(right.width, deck.width)
            verify(!left.visible)
            compare(Sessions.browsers().length, 3)
        }
        function test_splitFocusAndClose() {
            const id = deck.openWebTab(false, true, FixtureUrl + "/start")
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 15000)
            const page = deck.activeBrowser
            verify(js(page, `document.body.insertAdjacentHTML("beforeend",
                "<input id='draft' value='Unsent text'>"); true`))
            const middle = open("/middle")
            const end = open("/end")
            host().showBrowserTools("tabs")
            tryCompare(menu(), "opened", true)
            menu().showTabActions(id)
            waitForRendering(stage)
            mouseClick(tool("feriaTabSplit"))
            const split = deck.splitView
            tryCompare(split, "showing", true)
            tryCompare(menu(), "visible", false)
            compare(split.other(end), id)
            compare(js(page, "document.getElementById('draft').value"), "Unsent text")
            resize(600, 640)
            tryCompare(split, "vertical", true)
            tryCompare(page, "width", 600)
            resize(1280, 720)
            tryCompare(split, "vertical", false)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(Sessions, "activeId", id, 10000)
            verify(!split.pair)
            verify(!deck.entries[end])
            verify(deck.entries[middle] && !deck.entries[middle].browser.visible)
            compare(page, deck.activeBrowser)
            compare(page.width, deck.width)
            compare(js(page, "document.getElementById('draft').value"), "Unsent text")
        }
        function sharePanel() { return findChild(host(), "feriaSharePage") }
        function test_sharePage() {
            const page = webPage("/guide?utm_source=feria&keep=1#part")
            const panel = sharePanel()
            const actual = String(page.url)
            verify(panel.available)
            page.forceActiveFocus()
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(panel, "opened", true)
            verify(!host().browserShortcuts)
            const field = findChild(panel.contentItem, "feriaShareUrl")
            compare(field.text, actual)
            const clean = findChild(panel.contentItem, "feriaCleanLink")
            verify(clean.visible && !clean.checked)
            mouseClick(clean)
            tryCompare(field, "text", FixtureUrl + "/guide?keep=1#part")
            compare(String(page.url), actual)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            verify(!panel.job && !panel.destination)
            for (const bad of ["file:///file.html", "https://me@example.org/", "https://a.example/#access_token=x",
                    "https://a.example/?sessionid=x", "javascript:alert(1)"]) verify(!panel.begin(bad, ""), bad)
            verify(!panel.begin("https://example.org/", "not on that page"))
            const link = "https://example.org/guide?utm_source=feria&keep=1&fbclid=xyz#part"
            verify(panel.begin(link, ""))
            tryCompare(panel, "opened", true)
            compare(field.text, link)
            compare(panel.job.removed, 2)
            verify(!clean.checked)
            const toggle = findChild(panel.contentItem, "feriaShowShareCode")
            mouseClick(toggle)
            tryCompare(panel, "hasCode", true)
            const qr = findChild(panel.contentItem, "feriaShareCodeImage")
            tryCompare(qr, "rendered", true, 3000)
            const original = qr.cells
            compare(original.length, panel.code.modules * panel.code.modules)
            shot("link-code-full")
            mouseClick(clean)
            tryCompare(field, "text", "https://example.org/guide?keep=1#part")
            tryVerify(() => qr.visible && qr.rendered && qr.width >= 112 && !!panel.code.cells
                && qr.cells === panel.code.cells && qr.cells !== original, 3000)
            verify(!panel.job.saveCode("file://remote/unc.png", true))
            const path = encodeURI("file:///" + Fixture.downloadRoot + "/link.png")
            verify(!panel.job.saveCode(path, false))
            verify(panel.job.saveCode(path, true))
            const bytes = new Uint8Array(Fixture.downloadedContent(Fixture.downloadRoot + "/link.png"))
            verify(bytes.length > 100)
            compare(bytes[18] * 256 + bytes[19], panel.code.modules * 8)
            shot("link-code-preview")
            if (Fixture.evidenceRoot.length)
                verify(panel.save(encodeURI("file:///" + Fixture.evidenceRoot.replace(/\\/g, "/") + "/link-code.png")))
            else panel.close()
            tryCompare(panel, "visible", false)
            tryCompare(qr, "cells", "")
            verify(!qr.rendered)
            compare(String(page.url), actual)
            verify(panel.begin("https://example.org/" + "a".repeat(700), ""))
            tryCompare(panel, "opened", true)
            mouseClick(toggle)
            tryCompare(qr, "rendered", true, 3000)
            verify(qr.width >= qr.modules && qr.width % qr.modules === 0)
            panel.close()
            tryCompare(panel, "visible", false)
            verify(panel.begin("https://example.org/" + "b".repeat(1024), ""))
            tryCompare(panel, "opened", true)
            mouseClick(toggle)
            verify(panel.showCode && !panel.hasCode && !panel.code.cells)
            verify(findChild(panel.contentItem, "feriaCopyShareLink").enabled)
            panel.close()
        }
        function noteMenu(page) {
            const point = js(page, "(function(){document.body.innerHTML='<p>Late sunlight</p>';"
                + "const r=document.createRange(); r.selectNodeContents(document.querySelector('p'));"
                + "const s=getSelection(); s.removeAllRanges(); s.addRange(r);"
                + "const b=r.getBoundingClientRect(); return {x:b.x+10,y:b.y+b.height/2} })()")
            waitForRendering(page)
            mouseClick(page, Math.round(point.x), Math.round(point.y), Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            compare(page.pageMenu.selectedText, "Late sunlight")
            const save = page.pageMenu.entry("feriaPageMenuNote")
            verify(!!save)
            return save
        }
        function test_noteSelection() {
            const page = webPage("/sunrise")
            const url = String(page.url)
            const save = noteMenu(page)
            verify(save.visible && save.enabled)
            waitForRendering(page)
            mouseClick(save)
            tryCompare(menu(), "opened", true)
            const note = tool("feriaBookmarkNote")
            tryCompare(note, "activeFocus", true)
            compare(note.text, "Late sunlight")
            compare(FeriaAccount.browserBookmarks.length, 0)
            mouseClick(tool("feriaBrowserBookmarkEditCancel"))
            tryCompare(note, "visible", false)
            compare(FeriaAccount.browserBookmarks.length, 0)
            menu().close()
            tryCompare(menu(), "visible", false)
            noteMenu(page).triggered()
            tryCompare(menu(), "opened", true)
            tryCompare(note, "activeFocus", true)
            note.text = "<b>Low light</b>\nLate sunlight"
            waitForRendering(stage)
            shot("bookmark-note")
            compare(note.textFormat, TextEdit.PlainText)
            keyClick(Qt.Key_Return, Qt.ControlModifier)
            tryCompare(note, "visible", false)
            tryVerify(() => FeriaAccount.browserBookmark(url).note === "<b>Low light</b>\nLate sunlight")
            compare(FeriaAccount.browserBookmarks.length, 1)
            const query = tool("feriaBrowserBookmarkSearch")
            query.text = "sunrise late"
            tryVerify(() => menu().bookmarkRows.length === 1)
            query.text = "missing word"
            tryVerify(() => menu().bookmarkRows.length === 0)
            query.text = "low"
            tryVerify(() => menu().bookmarkRows.length === 1)
            compare(FeriaAccount.searchBrowserBookmarks("low").length, 0)
            tryVerify(() => !!findChild(menu().contentItem, "feriaBrowserBookmarkEdit_0"))
            waitForRendering(stage)
            mouseClick(tool("feriaBrowserBookmarkEdit_0"))
            tryCompare(tool("feriaBookmarkNoteToggle"), "text", "Edit note")
            mouseClick(tool("feriaBookmarkNoteToggle"))
            tryCompare(note, "activeFocus", true)
            compare(note.text, "<b>Low light</b>\nLate sunlight")
            note.text = "a".repeat(4001)
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            tryVerify(() => menu().editError.includes("4,000"))
            compare(FeriaAccount.browserBookmark(url).note, "<b>Low light</b>\nLate sunlight")
            note.text = ""
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            tryVerify(() => !FeriaAccount.browserBookmark(url).note)
            compare(FeriaAccount.browserBookmarks.length, 1)
            menu().close()
        }
        function test_noteWindow() {
            const desk = detachedPage("/sunset", false)
            const original = Sessions.activeId
            const url = String(desk.page.url)
            verify(FeriaAccount.setBrowserBookmark(url, "Evening", true))
            const generation = FeriaAccount.browserGeneration
            verify(FeriaAccount.editBrowserBookmark(generation, url, url, "Evening",
                {note:"Clouds", reading:"unread", folder:"Lakes"}).ok)
            noteMenu(desk.page).triggered()
            tryVerify(() => desk.actions.library?.opened)
            const note = findChild(desk.actions.library.contentItem, "feriaBookmarkNote")
            tryCompare(note, "activeFocus", true)
            compare(note.text, "Clouds\n\nLate sunlight")
            verify(!menu().visible)
            keyClick(Qt.Key_Return, Qt.ControlModifier)
            tryVerify(() => FeriaAccount.browserBookmark(url).note === "Clouds\n\nLate sunlight")
            const row = FeriaAccount.browserBookmark(url)
            compare(row.reading, "unread")
            compare(row.folder, "Lakes")
            compare(row.title, "Evening")
            compare(Sessions.activeId, original)
            desk.actions.library.close()
        }
        function test_notePrivacy() {
            const page = webPage("/same-address")
            const url = String(page.url)
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            const add = tool("feriaBookmarkNoteToggle")
            compare(add.text, "Add note")
            waitForRendering(stage)
            mouseClick(add)
            const field = tool("feriaBookmarkNote")
            field.text = "Eucalyptus"
            keyClick(Qt.Key_Return, Qt.ControlModifier)
            tryVerify(() => FeriaAccount.browserBookmark(url).note === "Eucalyptus")
            menu().close()
            tryCompare(menu(), "visible", false)
            const privatePage = webPage("/same-address", true)
            const context = noteMenu(privatePage)
            verify(!context.visible && !context.enabled)
            privatePage.pageMenu.close()
            tryCompare(privatePage.pageMenu, "visible", false)
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            verify(!add.visible && !field.visible)
            compare(field.text, "")
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            compare(FeriaAccount.browserBookmark(url).note, "Eucalyptus")
            tool("feriaBrowserBookmarkSearch").text = "eucalyptus"
            tryVerify(() => menu().bookmarkRows.length === 0)
            menu().close()
        }
        function test_translateSelection_data() {
            return [{tag:"regular"}, {tag:"private", privateMode:true}, {tag:"window", separate:true}]
        }
        function test_translateSelection(data) {
            const desk = data.separate ? detachedPage("/translation?source=window", false) : null
            const page = desk ? desk.page : webPage("/translation?source=main", data.privateMode)
            const original = String(page.url)
            const total = Sessions.browsers().length
            noteMenu(page)
            const command = page.pageMenu.entry("feriaPageMenuTranslate")
            verify(command.visible && command.enabled)
            waitForRendering(page)
            mouseClick(command)
            const panel = desk ? findChild(desk.actions, "feriaSharePage") : sharePanel()
            tryCompare(panel, "opened", true)
            compare(panel.owner, page)
            verify(panel.translating && !panel.job && !panel.quote)
            verify(!findChild(panel.contentItem, "feriaShareUrl").visible)
            verify(!findChild(panel.contentItem, "feriaShowShareCode").visible)
            const field = findChild(panel.contentItem, "feriaTranslateText")
            const send = findChild(panel.contentItem, "feriaTranslateSend")
            const languages = findChild(panel.contentItem, "feriaTranslateLanguage")
            tryCompare(languages, "activeFocus", true)
            compare(field.text, "Late sunlight")
            compare(languages.currentText, "English")
            compare(panel.translationAddress, "https://translate.google.com/?sl=auto&tl=en&text=Late%20sunlight&op=translate")
            keyClick(Qt.Key_Down)
            tryCompare(languages, "currentText", "Hindi")
            field.text = "a".repeat(801)
            verify(!send.enabled)
            field.text = " "
            verify(!send.enabled)
            field.text = "Sun & sky + आँचल?"
            verify(send.enabled)
            compare(panel.translationAddress, "https://translate.google.com/?sl=auto&tl=hi&text="
                    + encodeURIComponent(field.text) + "&op=translate")
            if (!desk && !data.privateMode) shot("translate-review")
            compare(Sessions.browsers().length, total)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            tryCompare(field, "text", "")
            compare(panel.translationAddress, "")
            compare(String(page.url), original)
            compare(Sessions.browsers().length, total)
        }
        function test_translateStale() {
            const page = webPage("/translation-first")
            const panel = sharePanel()
            verify(!panel.begin("", "a".repeat(801), true))
            verify(panel.begin("", "First page", true))
            tryCompare(panel, "opened", true)
            verify(deck.navigateSession(Sessions.activeId, FixtureUrl + "/translation-next"))
            tryCompare(panel, "visible", false)
            tryVerify(() => page.documentReady && String(page.url) === FixtureUrl + "/translation-next", 15000)
            panel.translatePassage()
            compare(Sessions.browsers().length, 1)
            verify(!deck.privateProfile)
            compare(panel.translationAddress, "")
            tryVerify(() => panel.available && !page.loading && !page.replacementLoadPending, 15000)
            verify(panel.begin("", "Second page"))
            tryCompare(panel, "opened", true)
            verify(panel.quote && !panel.translating)
            compare(panel.destination, FixtureUrl + "/translation-next#:~:text=Second%20page")
            panel.close()
        }
        // Capture the outbound request without sending test data to a service.
        Component {
            id: translationAdapter
            QtObject {
                readonly property var accountStore: FeriaAccount
                readonly property var entries: deck.entries
                readonly property bool quiescing: deck.quiescing
                property var sent: []
                function currentCommandSource(source) { return deck.currentCommandSource(source) }
                function openWebTab(temporary, foreground, url, workspace, window) {
                    sent.push({temporary, foreground, url, workspace, window})
                    return "captured"
                }
            }
        }
        Component {
            id: translationPanel
            Feria.FeriaSharePage { presented: true }
        }
        function test_translateConsent() {
            const desk = detachedPage("/do-not-send?source=cabin", false)
            const adapter = createTemporaryObject(translationAdapter, stage)
            const panel = createTemporaryObject(translationPanel, desk.contentItem, {deck:adapter, page:desk.page})
            verify(!!panel)
            verify(panel.begin("", "Original selection", true))
            tryCompare(panel, "opened", true)
            const field = findChild(panel.contentItem, "feriaTranslateText")
            field.text = "Edited #1 & 2"
            compare(adapter.sent.length, 0)
            waitForRendering(desk.page)
            mouseClick(findChild(panel.contentItem, "feriaTranslateSend"))
            tryCompare(panel, "visible", false)
            compare(adapter.sent.length, 1)
            const request = adapter.sent[0]
            verify(request.temporary && request.foreground)
            compare(request.window, desk)
            compare(request.workspace, "")
            compare(request.url, "https://translate.google.com/?sl=auto&tl=en&text=Edited%20%231%20%26%202&op=translate")
            compare(field.text, "")
        }
        function test_shareSelection() {
            const page = webPage("/passage#earlier")
            const panel = sharePanel()
            const pos = js(page, `(() => {
                const p = document.createElement("p")
                p.textContent = "one-two & three"
                p.style.cssText = "position:fixed;left:32px;top:120px;font:25px Arial"
                document.body.append(p)
                const sel = window.getSelection(), range = document.createRange()
                range.selectNodeContents(p)
                sel.removeAllRanges()
                sel.addRange(range)
                const rect = range.getBoundingClientRect()
                return {x:rect.x + 5, y:rect.y + 7}
            })()`)
            wait(150)
            mouseClick(page, pos.x, pos.y, Qt.RightButton)
            tryCompare(page.pageMenu, "visible", true)
            const item = page.pageMenu.entry("feriaPageMenuShare")
            verify(item && item.visible)
            item.triggered()
            tryCompare(panel, "opened", true)
            verify(panel.quote)
            compare(panel.destination, FixtureUrl + "/passage#:~:text=one%2Dtwo%20%26%20three")
            compare(String(page.url), FixtureUrl + "/passage#earlier")
            panel.close()
            tryCompare(panel, "visible", false)
            verify(!panel.begin("", "a".repeat(513)))
        }
        function test_sharePrivate() {
            const page = webPage("/a", true)
            const panel = sharePanel()
            mouseClick(page, 32, 76, Qt.RightButton)
            tryCompare(page.pageMenu, "visible", true)
            const item = page.pageMenu.entry("feriaPageMenuShare")
            verify(item && item.visible)
            item.triggered()
            tryCompare(panel, "opened", true)
            compare(panel.destination, FixtureUrl + "/b")
            panel.showCode = true
            tryCompare(panel, "hasCode", true)
            const secret = Sessions.activeId
            const generation = page.navigationGeneration
            verify(deck.navigateSession(secret, FixtureUrl + "/private-code"))
            tryCompare(panel, "visible", false)
            compare(panel.job, null)
            compare(panel.destination, "")
            verify(!panel.showCode && !panel.code.cells)
            tryVerify(() => page.navigationGeneration > generation && panel.available && !page.loading
                && String(page.url) === FixtureUrl + "/private-code", 15000)
            verify(panel.begin("", ""))
            tryCompare(panel, "opened", true)
            verify(deck.closePage(secret))
            tryCompare(panel, "visible", false)
            tryVerify(() => !deck.entries[secret], 15000)
            compare(panel.job, null)
            verify(!FeriaAccount.searchBrowserHistory("private-code").length)
        }
        function capture() { return findChild(host(), "feriaPageCapture") }
        function test_captureFullPage_data() {
            return [{tag:"normal", zoom:1}, {tag:"zoomed", zoom:1.5}]
        }
        function test_captureFullPage(data) {
            const page = webPage("/big-shot")
            const ratio = js(page, "window.devicePixelRatio")
            page.zoomFactor = data.zoom
            tryVerify(() => Math.abs(js(page, "devicePixelRatio") - ratio * data.zoom) < 0.01, 10000)
            const scale = js(page, `document.body.innerHTML = ''
                document.body.style.cssText = "margin:0;width:1820px;height:1830px;position:relative;background:#bc2030"
                for (let band = 1; band < 6; ++band) {
                    const section = document.createElement("div")
                    section.style.cssText = "position:absolute;width:910px;height:610px;left:"
                        + (band % 2 * 910) + "px;top:" + (Math.floor(band / 2) * 610)
                        + "px;background:rgb(" + (20 * band) + ", 30, " + (30 + band) + ")"
                    document.body.appendChild(section)
                }
                scrollTo(280, 320)
                window.devicePixelRatio`)
            tryVerify(() => js(page, "scrollY===320 && scrollX===280"))
            const panel = capture()
            verify(panel.begin())
            tryVerify(() => panel.opened && panel.ready, 12000)
            const button = findChild(panel.contentItem, "feriaCaptureFullPage")
            verify(button.enabled)
            verify(!panel.job.beginDocument(6000, 4100))
            verify(!panel.job.beginDocument(0, 1))
            verify(panel.job.beginDocument(70, 34))
            verify(!panel.job.grabTile(Qt.rect(0, 0, 32, 32), Qt.point(2, 0)))
            verify(!panel.job.grabTile(Qt.rect(0, 0, 70, 36), Qt.point(0, 0)))
            verify(!panel.job.showDocument(findChild(panel.contentItem, "feriaCaptureDocument")))
            panel.job.cancelDocument()
            waitForRendering(stage)
            mouseClick(button)
            tryVerify(() => panel.scrolling || panel.full || !!panel.problem)
            tryVerify(() => panel.ready && !panel.scrolling, 32000)
            verify(panel.full, panel.problem)
            compare(panel.pixelWidth, Math.round(1820 * scale))
            compare(panel.pixelHeight, Math.round(1830 * scale))
            tryVerify(() => js(page, "scrollY===320 && scrollX===280"))
            const area = findChild(panel.contentItem, "feriaCaptureArea")
            tryVerify(() => area.width > 300 && area.height > 300)
            waitForRendering(stage)
            shot("capture-full-" + data.tag)
            // QuickTest's grab of an overlay child can include the wrong
            // window-frame offset. Sample the actual mapped pixels in the window.
            const image = grabImage(stage)
            for (let band = 0; band < 6; ++band) {
                for (const y of [0.06, 0.5, 0.94]) {
                    const p = area.mapToItem(stage, area.width * (0.25 + 0.5 * (band % 2)),
                        area.height * (y + Math.floor(band / 2)) / 3)
                    const px = Math.round(p.x * image.width / stage.width)
                    const py = Math.round(p.y * image.height / stage.height)
                    compare(image.red(px, py), band ? 20 * band : 188, "band " + band + " at " + y)
                }
            }
            mouseDrag(area, 20, 40, 100, 120)
            tryCompare(panel, "cropped", true)
            verify(panel.selection.height < panel.pixelHeight / 2)
            keyClick(Qt.Key_A, Qt.ControlModifier)
            tryCompare(panel, "cropped", false)
            const path = Fixture.downloadRoot + "/whole.png"
            verify(panel.save(encodeURI("file:///" + path)))
            tryCompare(panel, "visible", false)
            const bytes = new Uint8Array(Fixture.downloadedContent(path))
            compare(bytes[18] * 256 + bytes[19], Math.round(1820 * scale))
            compare(bytes[22] * 256 + bytes[23], Math.round(1830 * scale))
        }
        function test_captureStop() {
            const page = webPage("/long-private", true)
            const panel = capture()
            verify(js(page, "document.body.style.height='60000px'; scrollTo(0,310); true"))
            tryVerify(() => js(page, "scrollY===310"))
            verify(panel.begin())
            tryVerify(() => panel.opened && panel.ready, 10000)
            const button = findChild(panel.contentItem, "feriaCaptureFullPage")
            const original = panel.pixelHeight
            mouseClick(button)
            tryVerify(() => panel.problem.includes("too large"), 8000)
            verify(!panel.full && panel.ready)
            compare(panel.pixelHeight, original)
            verify(js(page, "document.body.style.height='7840px'; true"))
            mouseClick(button)
            tryVerify(() => panel.scrolling && js(page, "scrollY!==310"), 8000)
            waitForRendering(stage)
            mouseClick(button)
            tryVerify(() => !panel.scrolling && panel.ready && panel.problem.includes("stopped"))
            compare(panel.pixelHeight, original)
            tryVerify(() => js(page, "scrollY===310"))
            mouseClick(button)
            tryVerify(() => panel.scrolling && js(page, "scrollY!==310"), 8000)
            verify(js(page, "document.body.style.height='8001px';true"))
            tryVerify(() => panel.ready && panel.problem.includes("changed size"), 12000)
            tryVerify(() => js(page, "scrollY===310"))
            mouseClick(button)
            tryVerify(() => panel.scrolling && js(page, "scrollY!==310"), 8000)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            tryVerify(() => js(page, "scrollY===310"))
            compare(panel.job, null)
        }
        function test_captureInterruption() {
            const page = webPage("/capture-interruption", true)
            const panel = capture()
            verify(js(page, "document.body.style.height='5820px'; scrollTo(0,245); true"))
            tryVerify(() => js(page, "scrollY===245"))
            verify(panel.begin())
            tryVerify(() => panel.opened && panel.ready, 10000)
            mouseClick(findChild(panel.contentItem, "feriaCaptureFullPage"))
            tryVerify(() => panel.scrolling && js(page, "scrollY!==245"), 8000)
            verify(deck.navigateSession(Sessions.activeId, FixtureUrl + "/replacement"))
            tryCompare(panel, "visible", false)
            tryVerify(() => page.documentReady && !page.loading && String(page.url) === FixtureUrl + "/replacement", 15000)
            compare(panel.job, null)
            compare(panel.owner, null)
            compare(panel.scrolling, false)
            compare(js(page, "scrollY"), 0)
            verify(page.changeSite(page.siteOrigin, FeriaAccount.browserGeneration, {noScripts:true}))
            verify(panel.begin())
            tryVerify(() => panel.opened && panel.ready, 10000)
            verify(!findChild(panel.contentItem, "feriaCaptureFullPage").enabled)
            panel.close()
            tryCompare(panel, "visible", false)
        }
        function test_captureViewport() {
            const page = webPage("/screenshot")
            verify(js(page, "document.body.innerHTML=''; document.body.style.background='#127344'; true"))
            tryVerify(() => {
                const view = grabImage(page)
                return view.width > 0 && view.green(view.width >> 1, view.height >> 1) === 115
            }, 10000)
            const panel = capture()
            verify(panel.available)
            keyClick(Qt.Key_S, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => panel.opened && panel.ready, 10000)
            verify(!host().browserShortcuts)
            const area = findChild(panel.contentItem, "feriaCaptureArea")
            tryVerify(() => area.width > 0 && area.height > 0)
            waitForRendering(stage)
            const rgb = grabImage(area)
            compare(rgb.red(rgb.width >> 1, rgb.height >> 1), 18)
            compare(rgb.green(rgb.width >> 1, rgb.height >> 1), 115)
            compare(rgb.blue(rgb.width >> 1, rgb.height >> 1), 68)
            const before = Qt.size(panel.selection.width, panel.selection.height)
            verify(!panel.cropped && before.width > 100 && before.height > 100)
            mouseDrag(area, 36, 44, 272, 140)
            tryCompare(panel, "cropped", true)
            const r = Qt.rect(panel.selection.x, panel.selection.y, panel.selection.width, panel.selection.height)
            verify(Math.abs(r.x - 36 / area.dx) < 2 && Math.abs(r.width - 272 / area.dx) < 2)
            keyClick(Qt.Key_Right)
            compare(panel.selection.x, r.x + 10)
            keyClick(Qt.Key_Up, Qt.ShiftModifier)
            compare(panel.selection.height, r.height - 10)
            shot("capture-crop")
            mouseClick(findChild(panel.contentItem, "feriaCaptureReset"))
            compare(panel.cropped, false)
            compare(panel.selection.width, before.width)
            verify(!panel.save("https://example.invalid/image.png"))
            verify(!panel.job.save("file://remote/path/demo.png", panel.selection))
            verify(!panel.job.save(encodeURI("file:///" + Fixture.downloadRoot + "/forbidden.jpg"), panel.selection))
            verify(!panel.job.save(encodeURI("file:///" + Fixture.downloadRoot + "/forbidden.png"), Qt.rect(-5, 0, 20, 10)))
            mouseDrag(area, 420, 310, -226, -163)
            tryCompare(panel, "cropped", true)
            const finalRect = Qt.size(panel.selection.width, panel.selection.height)
            const path = Fixture.downloadRoot + "/page crop.png"
            verify(panel.save(encodeURI("file:///" + path)))
            tryCompare(panel, "visible", false)
            compare(panel.job, null)
            const bytes = new Uint8Array(Fixture.downloadedContent(path))
            verify(bytes.length > 40)
            compare(bytes[0], 137)
            compare(bytes[1], 80)
            compare(bytes[2], 78)
            compare(bytes[3], 71)
            compare(bytes[18] * 256 + bytes[19], finalRect.width)
            compare(bytes[22] * 256 + bytes[23], finalRect.height)
            tryVerify(() => host().browserShortcuts && page.pageTools.active)
        }
        function test_captureOnePane() {
            const neighbor = webPage("/neighbor")
            const other = Sessions.activeId
            const page = webPage("/active-capture")
            verify(js(page, "document.body.innerHTML=''; document.body.style.background='#334499'; true"))
            verify(js(neighbor, "document.body.innerHTML=''; document.body.style.background='#880088'; true"))
            verify(deck.splitView.start(other))
            tryCompare(deck.splitView, "showing", true)
            tryVerify(() => page.visible && neighbor.visible && neighbor.secondaryPane)
            tryVerify(() => js(page, "window.innerWidth") === page.width)
            verify(!FeriaBrowserPolicy.capturePage(neighbor))
            const panel = capture()
            verify(panel.begin())
            tryVerify(() => panel.opened && panel.ready, 10000)
            const area = findChild(panel.contentItem, "feriaCaptureArea")
            tryVerify(() => area.width > 0 && area.height > 0)
            verify(Math.abs(panel.pixelWidth / panel.pixelHeight - page.width / page.height) < 0.01)
            const image = grabImage(area)
            for (const x of [0.08, 0.5, 0.92]) {
                compare(image.red(Math.round(image.width * x), image.height >> 1), 51)
                compare(image.blue(Math.round(image.width * x), image.height >> 1), 153)
            }
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            verify(deck.splitView.showing && page.pageTools.active && !neighbor.pageTools.active)
            compare(panel.job, null)
        }
        function test_captureLifetime() {
            const page = webPage("/capture-secret", true)
            const id = Sessions.activeId
            const panel = capture()
            menu().openSection("tabs")
            tryCompare(menu(), "opened", true)
            const action = findChild(menu().contentItem, "feriaBrowserCapture")
            verify(action.enabled && action.visible)
            waitForRendering(stage)
            mouseClick(action)
            tryCompare(panel, "opened", true)
            tryVerify(() => panel.opened && panel.ready, 10000)
            resize(760, 600)
            shot("capture-private")
            compare(panel.owner, page)
            const generation = page.navigationGeneration
            verify(deck.navigateSession(id, FixtureUrl + "/after-capture"))
            tryCompare(panel, "visible", false)
            compare(panel.job, null)
            compare(panel.address, "")
            compare(panel.owner, null)
            verify(!FeriaAccount.searchBrowserHistory("capture-secret").length)
            tryVerify(() => page.navigationGeneration > generation && page.documentReady && !page.loading
                && String(page.url) === FixtureUrl + "/after-capture" && panel.available, 15000)
            verify(panel.begin())
            verify(deck.closePage(id))
            tryCompare(panel, "visible", false)
            tryVerify(() => !deck.entries[id], 15000)
            compare(panel.job, null)
            compare(panel.address, "")
        }
        function reader() { return findChild(host(), "feriaReader") }
        function prepareVoice() {
            if (Qt.platform.os !== "windows") skip("Desktop voices require Windows")
            keyClick(Qt.Key_F9)
            const r = reader()
            tryVerify(() => r.opened && !!r.article, 15000)
            const button = findChild(r.contentItem, "feriaReaderListen")
            verify(button.visible && button.enabled)
            mouseClick(button)
            const bar = findChild(r.contentItem, "feriaReadAloud")
            tryCompare(bar, "visible", true)
            tryVerify(() => bar.width > 0 && bar.height > 0)
            verify(!!bar.speaker)
            if (!bar.supported) skip("No local Microsoft desktop voices")
            // The foundation owner routes speech to a private memory stream.
            // Never trigger audible output from a production owner in tests.
            verify(typeof bar.speaker.bytesRendered === "number")
            return bar
        }
        function test_readAloud() {
            const page = webPage("/narration")
            verify(js(page, "document.body.innerHTML = '<article><p>' + 'First sentence with a comet. Next sentence. '.repeat(80) + '</p></article>'; true"))
            const bar = prepareVoice()
            const body = bar.articleItem
            const play = findChild(bar, "feriaSpeechPlay")
            const faster = findChild(bar, "feriaSpeechFaster")
            const slower = findChild(bar, "feriaSpeechSlower")
            const next = findChild(bar, "feriaSpeechNext")
            const previous = findChild(bar, "feriaSpeechPrevious")
            const voice = findChild(bar, "feriaSpeechVoices")
            verify(!bar.active && play.enabled && !previous.enabled)
            mouseClick(play)
            tryVerify(() => bar.active && bar.speaker.bytesRendered > 0, 15000)
            keyClick(Qt.Key_U, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(bar, "paused", true)
            const at = bar.speaker.position
            wait(250)
            compare(bar.speaker.position, at)
            verify(body.selectedText.length > 0)
            mouseClick(next)
            compare(bar.speaker.position, at + 1)
            verify(bar.paused)
            mouseClick(previous)
            compare(bar.speaker.position, at)
            mouseClick(faster)
            compare(bar.speed, 1)
            if (voice.count > 1) {
                voice.currentIndex = 1
                voice.activated(1)
                verify(bar.paused)
            }
            resize(800, 620)
            shot("listen")
            verify(faster.mapToItem(stage, faster.width, 0).x <= stage.width)
            mouseClick(slower)
            compare(bar.speed, 0)
            mouseClick(play)
            tryVerify(() => !bar.paused && bar.speaker.position > at, 15000)
            mouseClick(findChild(bar, "feriaSpeechStop"))
            tryCompare(bar, "active", false)
            compare(body.selectedText, "")
            body.select(0, 14)
            mouseClick(play)
            compare(bar.speaker.count, 1)
            compare(body.selectedText, "First sentence")
            tryVerify(() => !bar.active && bar.speaker.bytesRendered > 0, 15000)
            compare(bar.problem, "")
            mouseClick(play)
            verify(bar.active)
            keyClick(Qt.Key_Escape)
            tryCompare(reader(), "visible", false)
            compare(bar.speaker, null)
            compare(reader().article, "")
        }
        function test_readAloudLifetime() {
            const page = webPage("/local-narration", true)
            const id = Sessions.activeId
            verify(js(page, "document.body.innerHTML = '<article><p>' + 'Hello. Second sentence. '.repeat(80) + '</p></article>'; true"))
            const bar = prepareVoice()
            const before = JSON.stringify(FeriaAccount.browserPreferences)
            keyClick(Qt.Key_U, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => bar.active && bar.speaker.bytesRendered > 0, 15000)
            mouseClick(findChild(bar, "feriaSpeechFaster"))
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(bar, "speaker", null)
            keyClick(Qt.Key_Escape)
            keyClick(Qt.Key_U, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => bar.active && bar.speaker.bytesRendered > 0, 15000)
            verify(deck.navigateSession(id, FixtureUrl + "/elsewhere"))
            tryCompare(bar, "speaker", null)
            tryCompare(reader(), "visible", false)
            compare(reader().article, "")
            compare(JSON.stringify(FeriaAccount.browserPreferences), before)
            verify(!FeriaAccount.searchBrowserHistory("local-narration").length)
        }
        function test_readingMode() {
            const id = open("/a")
            const page = deck.activeBrowser
            const r = reader()
            verify(r.available)
            verify(js(page, `document.body.insertAdjacentHTML("beforeend",
                "<nav>Navigation should be hidden</nav><p style='opacity:0'>Invisible</p>"
                + "<p hidden>Hidden text</p><input type='password' value='No passwords'>"
                + "<p contenteditable>Editable draft</p><p>&lt;em&gt;Plain text&lt;/em&gt;</p>"
                + "<p>" + "Another paragraph. ".repeat(320) + "</p>"); true`))
            const body = findChild(r.contentItem, "feriaReaderText")
            const scroll = findChild(r.contentItem, "feriaReaderScroll")
            // Check the first instant the reader accepts scrolling keys,
            // before tryCompare has a chance to process another frame.
            let extentAtFocus
            function onFocus() {
                if (body.activeFocus && extentAtFocus === undefined)
                    extentAtFocus = scroll.contentHeight - scroll.height
            }
            body.activeFocusChanged.connect(onFocus)
            try {
                keyClick(Qt.Key_F9)
                tryCompare(r, "opened", true)
                tryCompare(r, "loading", false, 10000)
                tryCompare(body, "activeFocus", true)
            } finally {
                body.activeFocusChanged.disconnect(onFocus)
            }
            verify(extentAtFocus > 0, "Scrollable height at first focus: " + extentAtFocus)
            verify(r.article.includes("Comet in Feria."))
            verify(r.article.includes("<em>Plain text</em>"))
            for (const ignored of ["Open popup tab", "No passwords", "Navigation should be hidden", "Hidden text", "Invisible", "Editable draft"])
                verify(!r.article.includes(ignored), ignored)
            verify(!r.selectionOnly)
            verify(!page.pageTools.active)
            compare(body.textFormat, TextEdit.PlainText)
            keyClick(Qt.Key_End)
            tryCompare(r, "progress", 1)
            keyClick(Qt.Key_Home)
            tryCompare(r, "progress", 0)
            shot("reader")
            keyClick(Qt.Key_F, Qt.ControlModifier)
            const field = findChild(r.contentItem, "feriaReaderFind")
            tryCompare(field, "activeFocus", true)
            field.text = "comet"
            tryCompare(r, "occurrence", 0)
            compare(r.matches.length, 3)
            compare(body.selectedText, "Comet")
            keyClick(Qt.Key_F3)
            tryCompare(r, "occurrence", 1)
            field.text = "Feria."
            compare(r.matches.length, 1)
            field.text = "[missing]"
            compare(r.matches.length, 0)
            field.text = "Comet"
            verify(!page.pageTools.findOpen)
            mouseClick(findChild(r.contentItem, "feriaReaderTheme"))
            mouseClick(findChild(r.contentItem, "feriaReaderLarger"))
            tryVerify(() => FeriaAccount.browserPreferences.readerSize === 22)
            compare(FeriaAccount.browserPreferences.readerTheme, "sepia")
            resize(800, 600)
            shot("reader-find")
            keyClick(Qt.Key_Escape)
            tryCompare(r, "finding", false)
            verify(r.visible)
            keyClick(Qt.Key_Escape)
            tryCompare(r, "visible", false)
            tryCompare(r, "article", "")
            tryCompare(page.pageTools, "active", true)
            compare(Sessions.activeId, id)
            verify(js(page, `const s=window.getSelection(), range=document.createRange();
                range.selectNodeContents(document.querySelector("p")); s.removeAllRanges(); s.addRange(range); !!s.toString()`))
            keyClick(Qt.Key_F9)
            tryVerify(() => r.article.length > 0)
            verify(r.selectionOnly)
            compare(r.article, "Comet in the reading room. Comet in the listening room. Comet in Feria.")
            compare(r.paletteName, "sepia")
            verify(deck.navigateSession(id, FixtureUrl + "/next"))
            tryCompare(r, "article", "")
            tryCompare(r, "visible", false)
            tryVerify(() => page.documentReady && String(page.url) === FixtureUrl + "/next", 15000)
        }
        function test_contextReader() {
            open("/reader")
            const page = deck.activeBrowser
            const r = reader()
            const pos = js(page, `(() => {
                const p = document.createElement("article")
                p.textContent = "Only read the words I selected."
                p.style.cssText = "position:fixed;left:36px;top:396px;font:24px Arial"
                document.body.append(p)
                const sel = window.getSelection(), range = document.createRange()
                range.setStart(p.firstChild, 5)
                range.setEnd(p.firstChild, 19)
                sel.removeAllRanges()
                sel.addRange(range)
                const rect = range.getBoundingClientRect()
                return {x:rect.x + 3, y:rect.y + 8}
            })()`)
            wait(150)
            mouseClick(page, pos.x, pos.y, Qt.RightButton)
            tryCompare(page.pageMenu, "visible", true)
            const item = page.pageMenu.entry("feriaPageMenuRead")
            verify(item && item.visible)
            item.triggered()
            tryCompare(r, "article", "read the words", 10000)
            verify(r.selectionOnly)
            keyClick(Qt.Key_F9)
            tryCompare(r, "visible", false)
            compare(r.article, "")
        }
        function test_privateReader() {
            open("/private", true)
            const r = reader()
            const before = JSON.stringify(FeriaAccount.browserPreferences)
            host().showBrowserTools("tabs")
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            mouseClick(tool("feriaBrowserRead"))
            tryVerify(() => r.article.length > 0)
            mouseClick(findChild(r.contentItem, "feriaReaderTheme"))
            tryCompare(r, "paletteName", "sepia")
            compare(JSON.stringify(FeriaAccount.browserPreferences), before)
            verify(deck.activeBrowser.changeSite(deck.activeBrowser.siteOrigin, FeriaAccount.browserGeneration, {noScripts:true}))
            tryCompare(r, "available", false)
            tryCompare(r, "visible", false)
            verify(!r.read())
            compare(r.article, "")
        }
        function serviceSidebar() { return findChild(host(), "feriaServiceSidebar") }
        function serviceControl(name) {
            const item = findChild(serviceSidebar(), "feria" + name)
            verify(!!item, "Missing service control " + name)
            return item
        }
        function serviceClick(name, button) {
            tryVerify(() => {
                const item = findChild(serviceSidebar(), "feria" + name)
                return !!item && item.visible && item.enabled && item.width > 0 && item.height > 0
            },
                      5000, "Service action unavailable " + name)
            // Static controls do not necessarily schedule another frame.
            stage.Window.window.update()
            verify(waitForRendering(stage), "Render service action " + name)
            const item = serviceControl(name)
            mouseClick(item, item.width / 2, item.height / 2, button || Qt.LeftButton)
        }
        function enableSidebar() {
            const side = serviceSidebar()
            verify(side.available)
            if (!side.visible) keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => side.visible && side.working && host().toolbarShown)
            tryCompare(findChild(host(), "feriaAppBar"), "y", 0)
            if (side.compact && host().width >= 660) serviceClick("ServiceCollapse")
            tryVerify(() => !side.compact)
            return side
        }
        function test_servicePermissions_data() {
            return [{tag:"ordinary", temporary:false}, {tag:"private", temporary:true}]
        }
        function test_servicePermissions(data) {
            resize(1160, 640)
            const id = open("/permissions", data.temporary)
            const page = deck.activeBrowser, ui = page.browserRequests
            const generation = page.navigationGeneration
            const side = enableSidebar()
            const panel = findChild(ui, "feriaBrowserPermissionDialog")
            const choice = findChild(ui, "feriaRememberPermission")
            const cancel = findChild(ui, "feriaRequestCancel")
            const allow = findChild(ui, "feriaRequestAccept")
            const label = findChild(ui, "feriaRequestMessage")
            verify(js(page, `(() => {
                document.body.innerHTML = '<button style="position:fixed;inset:0;font-size:24px;background:#b2dae9">Check permission</button>';
                document.querySelector('button').onclick = () => {
                    window.queryLocalFonts({postscriptNames:["Feria-Permission-Fixture-Nonexistent"]})
                        .then(() => { window.answered = true });
                };
                return window.innerHeight > 0;
            })()`))
            function checkBand() {
                tryVerify(() => ui.serviceHeight > 0 && panel.opened && page.height > 0)
                tryVerify(() => Math.abs(js(page, "innerHeight") - page.height) < 2)
                const bottom = cancel.mapToItem(page, 0, cancel.height).y
                verify(bottom <= 0, "Prompt ends before the website: " + bottom)
                verify(!label.truncated)
                compare(page.mapToItem(stage, 0, 0).y, side.y + panel.height)
                compare(page.width, stage.width - side.width)
                compare(page.height + panel.height, stage.height - side.y)
                verify(!choice.checked)
            }
            page.Window.window.update()
            verify(waitForRendering(stage))
            mouseClick(page)
            tryCompare(cancel, "activeFocus", true)
            checkBand()
            verify(panel.height <= 100)
            if (!data.temporary) shot("service-permission")
            resize(600, 460)
            tryCompare(side, "compact", true)
            checkBand()
            if (data.temporary) shot("service-permission-private")
            mouseClick(data.temporary ? cancel : allow)
            tryVerify(() => !panel.visible && !ui.current && js(page, "!!window.answered"))
            compare(ui.serviceHeight, 0)
            tryCompare(page, "height", stage.height - side.y)
            tryVerify(() => Math.abs(js(page, "innerHeight") - page.height) < 2)
            compare(page.navigationGeneration, generation)
            compare(deck.entries[id].browser, page)
        }
        function test_serviceDialogs() {
            const id = open("/confirm")
            const page = deck.activeBrowser
            const ui = page.browserRequests
            const dialog = findChild(ui, "feriaBrowserPermissionDialog")
            const accept = findChild(ui, "feriaRequestAccept")
            const field = findChild(ui, "feriaDialogInput")
            const initial = page.height
            let result = null
            verify(page.evaluateJavaScript("window.prompt('Where to next?', 'Lake')", value => { result = value }))
            tryCompare(dialog, "opened", true)
            tryCompare(field, "activeFocus", true)
            verify(dialog.parent.Window.window === page.Window.window)
            compare(dialog.height + page.height, initial)
            verify(accept.mapToItem(page, 0, accept.height).y <= 0)
            keyClick(Qt.Key_L, Qt.ControlModifier)
            verify(!findChild(host(), "feriaBrowserAddressPanel").popupOpen)
            keyClick(Qt.Key_A, Qt.ControlModifier)
            keyClick("f"); keyClick("o"); keyClick("x")
            keyClick(Qt.Key_Return)
            tryCompare(dialog, "visible", false)
            tryVerify(() => result === "fox")
            compare(page.height, initial)
            compare(deck.entries[id].browser, page)
            enableSidebar()
            verify(page.evaluateJavaScript("window.confirm('Leave this reading list?')", value => { result = value }))
            tryCompare(dialog, "opened", true)
            verify(accept.mapToItem(page, 0, accept.height).y <= 0)
            keyClick(Qt.Key_Escape)
            tryCompare(dialog, "visible", false)
            tryVerify(() => result === false)
            compare(deck.entries[id].browser, page)
            compare(ui.serviceHeight, 0)
        }
        function test_serviceViewport() {
            const id = open("/youtube-example")
            const page = deck.activeBrowser
            const initial = page.navigationGeneration
            compare(js(page, "window.testPosition = 456"), 456)
            const side = enableSidebar()
            const slot = findChild(host(), "feriaBrowserSlot")
            function checkWidth(width) {
                tryCompare(side, "width", width)
                tryCompare(slot, "x", width)
                tryCompare(page, "width", stage.width - width)
                tryCompare(slot, "y", side.y)
                tryVerify(() => Math.abs(js(page, "innerWidth") - page.width) < 2)
                compare(page.navigationGeneration, initial)
                compare(js(page, "window.testPosition"), 456)
            }
            compare(side.provider, "youtube")
            compare(side.singular, "Watchspace")
            compare(side.home, FixtureUrl + "/a")
            checkWidth(232)
            shot("service-watch")
            // Use a stationary coordinate system. The grip itself moves
            // during the individual test drag events.
            mouseDrag(side, side.width - 3, 120, 90, 0, Qt.LeftButton)
            checkWidth(280)
            serviceClick("ServiceCollapse")
            checkWidth(48)
            shot("service-rail")
            serviceClick("ServiceCollapse")
            checkWidth(280)
            resize(820, 520)
            checkWidth(184)
            shot("service-narrow")
            resize(610, 440)
            checkWidth(48)
            resize(510, 410)
            tryCompare(side, "visible", false)
            tryCompare(page, "width", stage.width)
            resize(1280, 720)
            checkWidth(280)
            mouseDrag(side, side.width - 3, 120, -48, 0, Qt.LeftButton)
            checkWidth(232)
            serviceClick("SpaceSearchToggle")
            const field = serviceControl("ServiceSearch")
            tryCompare(field, "activeFocus", true)
            field.text = "review locally"
            compare(page.navigationGeneration, initial)
            compare(side.home, FixtureUrl + "/a")
            keyClick(Qt.Key_Escape)
            tryCompare(page, "activeFocus", true)
            compare(field.text, "")
            serviceClick("ServiceDestination_0")
            tryVerify(() => page.documentReady && !page.loading && String(page.url) === FixtureUrl + "/a", 15000)
            compare(Sessions.activeId, id)
            compare(side.spaces.length, 1)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
            tryCompare(page, "width", stage.width)
            tryCompare(page, "activeFocus", true)
        }
        function test_serviceActions() {
            const first = open("/service-first")
            const page = deck.activeBrowser
            const side = enableSidebar()
            function row(id) { return side.rows.findIndex(item => item.id === id) }
            tryVerify(() => row(first) >= 0)
            serviceClick("SpaceRow_" + row(first), Qt.RightButton)
            tryCompare(side, "editing", true)
            shot("service-editor")
            serviceClick("SpacePin")
            tryVerify(() => side.pins.length === 1 && side.rows[0].kind === "pin")
            compare(side.pins[0].url, FixtureUrl + "/service-first")
            compare(side.rows[0].id, first)
            serviceClick("ServiceNew")
            tryVerify(() => side.spaces.length === 2 && Sessions.activeId !== first && deck.activeBrowser?.documentReady, 15000)
            const second = Sessions.activeId
            compare(String(deck.activeBrowser.url), FixtureUrl + "/a")
            serviceClick("SpaceGroup")
            const group = serviceControl("SpaceGroupName")
            tryCompare(group, "activeFocus", true)
            group.text = "Weekend"
            keyClick(Qt.Key_Return)
            tryVerify(() => side.rows.some(item => item.kind === "group" && item.title === "Weekend"))
            compare(Sessions.get(second).target.tabGroup, "Weekend")
            serviceClick("SpaceRow_" + row(second), Qt.RightButton)
            serviceClick("SpaceDuplicate")
            tryVerify(() => side.spaces.length === 3 && side.rows.length === 4 && deck.activeBrowser?.documentReady, 15000)
            const third = Sessions.activeId
            compare(Sessions.get(third).target.tabGroup, "Weekend")
            shot("service-groups")
            serviceClick("SpaceRow_1")
            tryVerify(() => side.rows[1].collapsed && side.rows.length === 2)
            serviceClick("SpaceRow_1")
            tryVerify(() => side.rows.length === 4)
            serviceClick("SpaceClose_0")
            tryVerify(() => !deck.entries[first] && side.rows[0]?.kind === "pin" && !side.rows[0].id)
            compare(Sessions.activeId, third)
            serviceClick("SpaceRow_0")
            tryVerify(() => side.rows[0]?.id && side.rows[0].id === Sessions.activeId
                && String(deck.activeBrowser?.url) === FixtureUrl + "/service-first" && deck.activeBrowser.documentReady, 15000)
            const reopened = Sessions.activeId
            verify(reopened !== first && deck.activeBrowser !== page)
            serviceClick("SpaceRow_0", Qt.RightButton)
            serviceClick("SpacePin")
            tryVerify(() => !side.pins.length && row(reopened) >= 0)
            verify(FeriaAccount.isBrowserBookmarked(FixtureUrl + "/service-first"))
            const header = side.rows.findIndex(item => item.kind === "group")
            serviceClick("SpaceRow_" + header, Qt.RightButton)
            serviceControl("SpaceGroupName").text = "Films"
            serviceClick("SpaceApplyGroup")
            tryVerify(() => [second, third].every(id => Sessions.get(id).target.tabGroup === "Films"))
            serviceClick("SpaceRow_" + side.rows.findIndex(item => item.kind === "group"), Qt.RightButton)
            serviceClick("SpaceCloseGroup")
            tryVerify(() => side.spaces.length === 1 && !deck.entries[second] && !deck.entries[third], 20000)
            compare(Sessions.activeId, reopened)
            for (const keys of [[Qt.Key_Menu, Qt.NoModifier], [Qt.Key_F10, Qt.ShiftModifier]]) {
                const button = serviceControl("SpaceRow_0")
                button.forceActiveFocus()
                tryCompare(button, "activeFocus", true)
                keyClick(keys[0], keys[1])
                tryCompare(side, "editing", true)
                tryCompare(group, "activeFocus", true)
                keyClick(Qt.Key_Escape)
                tryCompare(side, "editing", false)
            }
            // A stale text menu from an earlier right-click must not
            // intercept subsequent shortcuts in the browser.
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
        }

        function test_serviceOptionsPrivate() {
            const regular = open("/visible")
            const regularPage = deck.activeBrowser
            const original = JSON.stringify(host().appPreferences)
            const originalLayout = regularPage.appLayout, originalKeys = regularPage.appKeyboard
            const first = open("/private-first", true)
            const firstPage = deck.activeBrowser
            const second = open("/private-next", true)
            const current = deck.activeBrowser
            verify(current.profile.offTheRecord)
            compare(current.appLayout, true)
            compare(current.appKeyboard, true)
            keyClick(Qt.Key_F10)
            const panel = findChild(host(), "feriaOptionsPanel")
            tryCompare(panel, "opened", true)
            const controls = findChild(host(), "feriaSiteControls")
            const firstY = controls.mapToItem(stage, 0, 0).y
            tryCompare(findChild(host(), "feriaAppBar"), "y", 0)
            stage.Window.window.update()
            verify(waitForRendering(stage))
            fuzzyCompare(controls.mapToItem(stage, 0, 0).y, firstY, 1)
            mouseClick(controls)
            tryCompare(panel, "siteControlsView", true)
            stage.Window.window.update()
            verify(waitForRendering(stage))
            mouseClick(findChild(host(), "feriaAppLayout"))
            mouseClick(findChild(host(), "feriaAppKeyboard"))
            tryCompare(current, "appKeyboard", false)
            compare(current.appLayout, false)
            compare(JSON.stringify(host().appPreferences), original)
            tryCompare(firstPage, "appKeyboard", false)
            compare(firstPage.appLayout, false)
            compare(regularPage.appKeyboard, originalKeys)
            compare(regularPage.appLayout, originalLayout)
            keyClick(Qt.Key_F10)
            tryCompare(panel, "visible", false)
            verify(deck.activate(regular))
            tryCompare(deck, "activeBrowser", regularPage)
            compare(regularPage.appKeyboard, originalKeys)
            compare(regularPage.appLayout, originalLayout)
            verify(deck.closePage(first))
            tryVerify(() => !deck.entries[first])
            verify(deck.closePage(second))
            tryVerify(() => !deck.privateProfile && !deck.privateProfileRetiring, 15000)
            open("/next-private", true)
            compare(deck.activeBrowser.appLayout, true)
            compare(deck.activeBrowser.appKeyboard, true)
            compare(JSON.stringify(host().appPreferences), original)
        }
        function test_servicePrivacy() {
            const id = open("/ordinary-service")
            const side = enableSidebar()
            serviceClick("SpaceRow_0", Qt.RightButton)
            serviceClick("SpacePin")
            tryVerify(() => side.pins.length === 1 && side.rows[0].kind === "pin")
            const snapshot = JSON.stringify(host().appPreferences)
            const total = FeriaAccount.browserBookmarks.length
            serviceClick("SpacePrivate")
            tryVerify(() => side.privateMode && side.visible && side.spaces.length === 1
                && deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
            const secret = Sessions.activeId
            verify(secret !== id)
            verify(deck.activeBrowser.profile.offTheRecord)
            compare(side.provider, "youtube")
            compare(side.pins.length, 0)
            verify(!JSON.stringify(side.rows).includes("ordinary-service"))
            verify(!serviceControl("ServiceHistory").visible)
            verify(!serviceControl("SpacePrivate").visible)
            serviceClick("SpaceRow_0", Qt.RightButton)
            verify(!serviceControl("SpacePin").visible)
            serviceClick("SpaceCancel")
            serviceClick("ServiceCollapse")
            tryVerify(() => side.compact)
            compare(JSON.stringify(host().appPreferences), snapshot)
            verify(deck.activate(id))
            tryVerify(() => !side.privateMode && !side.compact && side.visible)
            compare(side.rows.length, 1)
            compare(side.rows[0].id, id)
            compare(FeriaAccount.browserBookmarks.length, total)
            verify(deck.closePage(secret))
            tryVerify(() => !deck.privateProfile && !deck.privateProfileRetiring, 15000)
            compare(Object.keys(side.privateOptions).length, 0)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
        }
        function test_serviceProviders() {
            const a = open("/regular-watch")
            const side = enableSidebar()
            serviceClick("ServiceCollapse")
            compare(side.width, 48)
            function openService(provider, label, mode, space) {
                const id = deck.open({url: FixtureUrl + "/" + mode, startUrl: FixtureUrl + "/" + mode + "-home",
                    providerId: provider, providerName: label, mode, title: label}, true, false, true)
                verify(!!id)
                tryVerify(() => side.provider === provider && Sessions.activeId === id
                    && deck.activeBrowser?.documentReady && !deck.activeBrowser.loading, 15000)
                enableSidebar()
                compare(side.spaces.length, 1)
                compare(side.singular, space)
                compare(side.width, 232)
                compare(side.home, FixtureUrl + "/" + mode + "-home")
                compare(side.rows[0].id, id)
                shot("service-" + mode)
                return id
            }
            const b = openService("spotify", "Spotify", "listen", "Soundspace")
            const c = openService("mangaplus", "MANGA Plus", "read", "Readspace")
            verify(deck.activate(a))
            tryCompare(side, "width", 48)
            serviceClick("ServiceCollapse")
            tryCompare(side, "width", 232)
            keyClick(Qt.Key_T, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => side.spaces.length === 2 && side.activeId !== a
                && deck.activeBrowser?.documentReady, 15000)
            const other = side.activeId
            compare(String(deck.activeBrowser.url), FixtureUrl + "/a")
            serviceClick("SpaceClose_" + side.rows.findIndex(item => item.id === other))
            tryCompare(Sessions, "activeId", a)
            verify(deck.entries[b] && deck.entries[c])
            for (const id of [b, c, a]) {
                verify(deck.activate(id))
                tryCompare(side, "visible", true)
                keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
                tryCompare(side, "visible", false)
            }
        }
        function test_serviceTools() {
            const id = open("/service-tools")
            const side = enableSidebar()
            const page = deck.activeBrowser
            for (const action of [["ServiceHistory", "history"], ["ServiceSettings", "settings"], ["ServiceSaved", "bookmarks"]]) {
                serviceClick(action[0])
                tryCompare(menu(), "opened", true)
                compare(menu().section, action[1])
                menu().close()
                tryCompare(menu(), "visible", false)
            }
            serviceClick("ServiceDownloads")
            const downloads = deck.downloadsFor(null)
            tryCompare(downloads, "panelOpen", true)
            downloads.panelOpen = false
            tryCompare(host(), "browserShortcuts", true)
            const surface = Qt.createQmlObject('import QtQuick; Item { anchors.fill: parent }', stage)
            try {
                compare(js(page, "window.beforeMax=717"), 717)
                verify(deck.maximizeSession(id, surface))
                tryCompare(host(), "fullScreenActive", true)
                tryCompare(side, "visible", false)
                tryCompare(side, "width", 0)
                verify(deck.restoreSession(id))
                tryCompare(side, "visible", true)
                tryCompare(page, "width", stage.width - side.width)
                compare(js(page, "window.beforeMax"), 717)
            } finally {
                if (deck.entries[id]?.fullSizeHost) deck.restoreSession(id)
                surface.destroy()
            }
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
        }
        function test_serviceSearch() {
            // Observe explicit submissions without requesting a live account or site.
            const component = Qt.createComponent(Qt.resolvedUrl("../../qml/feria/FeriaServiceNavigation.qml"))
            compare(component.status, Component.Ready, component.errorString())
            const nav = createTemporaryObject(component, stage,
                {x:8, y:8, width:232, provider:"youtube", home:"https://youtube.com/", current:""})
            verify(!!nav)
            nav.current = "https://www.youtube.com/?test=1"
            verify(nav.atDestination(nav.links[0].url))
            nav.current = "https://www.youtube.com/playlist?list=other"
            verify(!nav.atDestination(nav.links[2].url))
            nav.current = "https://www.youtube.com/playlist?list=WL&view=1#list"
            verify(nav.atDestination(nav.links[2].url))
            nav.provider = "mangaplus"
            for (const page of ["https://other.example/ranking/hottest",
                    "https://mangaplus.shueisha.co.jp/rankings"]) {
                nav.current = page
                verify(!nav.atDestination(nav.links[2].url))
            }
            nav.current = "https://mangaplus.shueisha.co.jp/ranking/hottest"
            tryCompare(findChild(nav, "feriaServiceDestination_2"), "selected", true)
            nav.current = "https://mangaplus.shueisha.co.jp/manga_list/ongoing"
            tryCompare(findChild(nav, "feriaServiceDestination_1"), "selected", true)
            tryCompare(findChild(nav, "feriaServiceDestination_2"), "selected", false)
            let destinations = []
            nav.requested.connect(url => destinations.push(url))
            const field = findChild(nav, "feriaServiceSearch")
            for (const route of [
                    ["youtube","https://youtube.com/results?search_query="],
                    ["spotify","https://open.spotify.com/search/"],
                    ["mangaplus","https://mangaplus.shueisha.co.jp/search_result?keyword="],
                    ["netflix","https://www.netflix.com/search?q="]]) {
                nav.provider = route[0]
                nav.beginSearch()
                tryCompare(field, "activeFocus", true)
                field.text = "  City & sea? #3  "
                compare(destinations.length, 0)
                keyClick(Qt.Key_Return)
                tryVerify(() => destinations.length === 1)
                compare(destinations.pop(), route[1] + "City%20%26%20sea%3F%20%233")
                compare(field.text, "")
                verify(!nav.searching)
            }
            nav.provider = "ytmusic"
            nav.home = "https://music.youtube.com"
            compare(nav.links.length, 3)
            compare(nav.links[1].url, "https://music.youtube.com/explore")
            compare(nav.links[2].url, "https://music.youtube.com/library")
            nav.current = nav.links[1].url + "/"
            tryCompare(findChild(nav, "feriaServiceDestination_1"), "selected", true)
            nav.beginSearch()
            field.text = "do not send"
            nav.provider = "applebooks"
            compare(field.text, "")
            nav.beginSearch()
            verify(!nav.searching)
            compare(destinations.length, 0)
        }

        function test_serviceCloseGroup_data() {
            return [{tag:"stay", leave:false}, {tag:"move-out", leave:true}]
        }
        function test_serviceCloseGroup(data) {
            const keep = open("/keep")
            const other = open("/other")
            const id = open("/hosting")
            const page = deck.activeBrowser
            const pos = js(page, "(()=>{const r=document.querySelector('#guard').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
            waitForRendering(page)
            mouseClick(page, pos[0], pos[1])
            tryVerify(() => js(page, "typeof window.onbeforeunload === 'function' && navigator.userActivation.hasBeenActive"))
            verify(Sessions.groupBrowserTabs([other, id], "Unfinished", -1))
            verify(deck.activate(keep))
            const side = enableSidebar()
            tryVerify(() => side.rows[0]?.kind === "group" && side.rows[0].ids.length === 2)
            serviceClick("SpaceRow_0", Qt.RightButton)
            serviceClick("SpaceCloseGroup")
            tryVerify(() => !!deck.entries[id]?.closeConsent, 15000)
            const consent = deck.entries[id].closeConsent
            verify(!deck.entries[other].closePending)
            if (data.leave) verify(Sessions.organizeBrowser(other, false, "Different"))
            verify(deck.answerClose(id, consent.attempt, data.leave))
            tryCompare(deck.closeQueue, "busy", false, 15000)
            if (data.leave) tryVerify(() => !deck.entries[id])
            else tryVerify(() => deck.entries[id] && !deck.entries[id].closePending)
            verify(!!deck.entries[other] && !deck.entries[other].closePending)
            verify(!deck.answerClose(id, consent.attempt, true))
            compare(Sessions.activeId, keep)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
        }
        function test_serviceStaleEditor() {
            const first = open("/service-one")
            const second = open("/service-two")
            const side = enableSidebar()
            serviceClick("SpaceRow_" + side.rows.findIndex(row => row.id === second), Qt.RightButton)
            const page = deck.activeBrowser
            const oldGeneration = page.navigationGeneration
            verify(deck.reload(second))
            tryVerify(() => page.navigationGeneration !== oldGeneration && page.documentReady && !page.loading, 15000)
            serviceClick("SpacePin")
            compare(side.pins.length, 0)
            verify(!FeriaAccount.isBrowserBookmarked(FixtureUrl + "/service-two"))
            verify(Sessions.organizeBrowser(first, false, "Before"))
            serviceClick("SpaceRow_0", Qt.RightButton)
            const name = serviceControl("SpaceGroupName")
            name.text = "After"
            verify(Sessions.organizeBrowser(second, false, "Before"))
            serviceClick("SpaceApplyGroup")
            for (const id of [first, second]) compare(Sessions.get(id).target.tabGroup, "Before")
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(side, "visible", false)
        }

        function test_browserLibraryResizesLiveViewport() {
            const id = deck.openWebTab(false, true, FixtureUrl + "/library")
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady && !deck.activeBrowser.loading, 20000)
            const page = deck.activeBrowser
            const width = page.width
            const panel = findChild(host(), "feriaSiteSidebarSlot")
            verify(!panel.visible)
            compare(js(page, "window.libraryMarker=67; window.libraryMarker"), 67)
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
            tryVerify(() => panel.visible && panel.width > 300)
            tryCompare(page, "width", width - panel.width)
            tryVerify(() => Math.abs(js(page, "innerWidth") - page.width) < 2)
            compare(js(page, "window.libraryMarker"), 67)
            const list = findChild(panel, "feriaPanelList")
            tryCompare(list, "count", 1)
            const handle = findChild(panel, "feriaResizeBrowserPanel")
            const before = panel.width
            mouseDrag(handle, 3, 70, -45, 0, Qt.LeftButton)
            tryVerify(() => panel.width > before + 25 && page.width === width - panel.width)
            const saved = FixtureUrl + "/saved"
            const generation = FeriaAccount.browserGeneration
            verify(FeriaAccount.setBrowserBookmark(saved, "An evening walk", true, generation))
            verify(FeriaAccount.editBrowserBookmark(generation, saved, saved, "An evening walk",
                                                     {folder:"Travel", reading:"unread"}).ok)
            mouseClick(findChild(panel, "feriaPanelReading"))
            tryCompare(panel, "section", "Reading")
            tryCompare(list, "count", 1)
            compare(panel.rows[0].url, saved)
            waitForRendering(panel)
            shot("library")
            mouseClick(findChild(panel, "feriaPanelAction_0"))
            tryVerify(() => Sessions.browsers().length === 2)
            compare(Sessions.activeId, id)
            mouseClick(findChild(panel, "feriaPanelTabs"))
            tryCompare(list, "count", 2)
            const search = findChild(panel, "feriaPanelSearch")
            search.text = "saved"
            tryCompare(list, "count", 1)
            resize(800, 640)
            tryCompare(panel, "width", 320)
            tryCompare(page, "width", 480)
            tryVerify(() => Math.abs(js(page, "innerWidth") - page.width) < 2)
            shot("library-compact")
            resize(780, 640)
            tryCompare(panel, "visible", false)
            tryCompare(page, "width", stage.width)
            resize(1280, 720)
            tryCompare(panel, "visible", true)
            compare(search.text, "")
            keyClick(Qt.Key_N, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => panel.privateMode && panel.visible)
            tryCompare(list, "count", 1)
            verify(!JSON.stringify(panel.rows).includes("/library"))
            verify(!findChild(panel, "feriaPanelHistory") || !findChild(panel, "feriaPanelHistory").visible)
            verify(deck.activate(id))
            tryCompare(panel, "privateMode", false)
            mouseClick(findChild(panel, "feriaPanelClose"))
            tryCompare(panel, "visible", false)
            tryCompare(page, "width", width)
            const height = page.height
            const pageHeight = js(page, "innerHeight")
            const field = findChild(host(), "feriaCurrentAddress")
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryVerify(() => address().activeFocus && page.height === height)
            address().text = "@bookmarks walk"
            tryCompare(findChild(host(), "feriaAddressSuggestions"), "count", 1)
            const popup = findChild(host(), "feriaBrowserAddressPanel")
            compare(Math.round(address().mapToItem(null, 0, address().height / 2).y),
                    Math.round(field.mapToItem(null, 0, field.height / 2).y))
            verify(field.width > 300)
            compare(Math.round(address().mapToItem(null, 0, 0).x), Math.round(field.mapToItem(null, 0, 0).x))
            compare(Math.round(address().width), Math.round(field.width))
            verify(popup.contentItem.mapToItem(null, 0, 0).x >= 0)
            verify(popup.contentItem.mapToItem(null, popup.contentItem.width, 0).x <= stage.width)
            tryVerify(() => Math.abs(js(page, "window.innerWidth") - page.width) < 2)
            wait(120)
            compare(page.height, height)
            compare(js(page, "innerHeight"), pageHeight)
            shot("address-lane")
            keyClick(Qt.Key_Escape)
            tryCompare(page, "height", height)
            compare(js(page, "window.libraryMarker"), 67)
        }
        function frequentSettings() {
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            const input = tool("feriaFindSetting")
            tryCompare(input, "activeFocus", true)
            input.text = "most visited"
            waitForRendering(stage)
            keyClick(Qt.Key_Return)
            const picker = tool("feriaShortcutMode")
            tryCompare(picker, "activeFocus", true)
            return picker
        }
        function test_frequentShortcuts() {
            webPage("/article?city=lake")
            const second = webPage("/next")
            const address = FixtureUrl + "/my-shortcut"
            const owner = FeriaAccount.browserGeneration
            verify(FeriaAccount.setBrowserBookmark(address, "Saved page", true))
            verify(FeriaAccount.editBrowserBookmark(owner, address, address, "Saved page", {shortcut:true}).ok)
            const choice = frequentSettings()
            compare(choice.currentText, "My shortcuts")
            keyClick(Qt.Key_Down)
            tryCompare(choice, "currentText", "Most visited")
            tryVerify(() => FeriaAccount.browserPreferences.newTabShortcuts === "frequent")
            waitForRendering(stage)
            shot("frequent-settings")
            menu().close()
            tryCompare(menu(), "visible", false)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(host(), "newWebTab", true)
            const list = findChild(host(), "feriaNewTabShortcuts")
            tryCompare(list, "count", 1)
            const button = findChild(host(), "feriaNewTabShortcut_0")
            tryCompare(button, "visible", true)
            compare(button.modelData.url, FixtureUrl)
            verify(!button.text.includes("city") && !button.text.includes("/next"))
            waitForRendering(stage)
            mouseClick(button, button.width / 2, button.height / 2, Qt.RightButton)
            const popup = findChild(host(), "feriaFrequentMenu")
            tryCompare(popup, "opened", true)
            const action = findChild(popup.contentItem, "feriaFrequentHide")
            waitForRendering(stage)
            mouseClick(action)
            tryCompare(list, "count", 0)
            compare(FeriaAccount.browserMostVisited.hidden, 1)
            compare(FeriaAccount.browserHistory.length, 2)
            verify(FeriaAccount.browserBookmark(address).shortcut)
            tryVerify(() => host().browserShortcuts)
            frequentSettings()
            const reset = tool("feriaRestoreShortcuts")
            reset.forceActiveFocus()
            tryCompare(reset, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryVerify(() => !FeriaAccount.browserMostVisited.hidden)
            tryCompare(choice, "activeFocus", true)
            menu().close()
            tryCompare(menu(), "visible", false)
            tryCompare(list, "count", 1)
            const regularTab = Sessions.activeId
            keyClick(Qt.Key_N, Qt.ControlModifier | Qt.ShiftModifier)
            tryVerify(() => host().newWebTab && deck.activeEntry.descriptor.privateBrowsing)
            tryCompare(list, "count", 0)
            verify(!popup.visible)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => !deck.privateProfile, 15000)
            verify(deck.activate(regularTab))
            tryCompare(host(), "newWebTab", true)
            tryCompare(list, "count", 1)
            verify(FeriaAccount.setBrowserPreference("newTabShortcuts", "none"))
            tryCompare(list, "count", 0)
            verify(FeriaAccount.setBrowserPreference("newTabShortcuts", "saved"))
            tryCompare(list, "count", 1)
            tryVerify(() => list.itemAtIndex(0)?.modelData.title === "Saved page")
            verify(FeriaAccount.setBrowserPreference("newTabShortcuts", "frequent"))
            tryVerify(() => list.itemAtIndex(0)?.modelData.url === FixtureUrl)
            waitForRendering(stage)
            mouseClick(list.itemAtIndex(0))
            tryVerify(() => deck.activeBrowser?.documentReady && deck.activeBrowser !== second
                && String(deck.activeBrowser.url) === FixtureUrl + "/", 15000)
        }
        function test_windowFrequentSites() {
            verify(FeriaAccount.setBrowserPreference("newTabShortcuts", "frequent"))
            const desk = detachedPage("/recommended", false)
            const initial = Sessions.activeId
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(desk, "tabCount", 2)
            const start = findChild(desk.contentItem, "feriaWindowStartPage")
            const list = findChild(start, "feriaNewTabShortcuts")
            tryCompare(list, "count", 1)
            const button = findChild(start, "feriaNewTabShortcut_0")
            button.forceActiveFocus()
            tryCompare(button, "activeFocus", true)
            keyClick(Qt.Key_F10, Qt.ShiftModifier)
            const popup = findChild(start, "feriaFrequentMenu")
            tryCompare(popup, "opened", true)
            verify(FeriaAccount.clearBrowserHistory(FeriaAccount.browserGeneration))
            tryCompare(popup, "visible", false)
            tryCompare(list, "count", 0)
            compare(Sessions.activeId, initial)
        }
        function test_controlLink_data() {
            return [
                {tag:"service-background", service:true, middle:true},
                {tag:"service-private", service:true, secret:true, ctrl:true, shift:true},
                {tag:"service-window", service:true, shift:true},
                {tag:"shortcut", shortcut:true, ctrl:true},
                {tag:"bookmark-new-window", shift:true},
                {tag:"bookmark-private", secret:true, ctrl:true},
                {tag:"bookmark-foreground", ctrl:true, shift:true},
                {tag:"reading-list", panel:true, ctrl:true},
                {tag:"reading-list-middle", panel:true, middle:true, shift:true},
                {tag:"window-background", desk:true, ctrl:true},
                {tag:"window-private", desk:true, secret:true, ctrl:true, shift:true},
                {tag:"window-shortcut", desk:true, shortcut:true, middle:true}
            ]
        }
        function test_controlLink(data) {
            const target = FixtureUrl + (data.service ? "/a" : "/saved")
            const mode = !!data.secret
            const window = !!data.shift && !(data.middle || data.ctrl)
            const foreground = !!data.shift && !window
            let owner, button, rendering = stage
            if (data.service) {
                open("/source", mode)
                enableSidebar()
                button = serviceControl("ServiceDestination_0")
            } else {
                const generation = FeriaAccount.browserGeneration
                verify(FeriaAccount.setBrowserBookmark(target, "Test link", true, generation))
                verify(FeriaAccount.editBrowserBookmark(generation, target, target, "Test link",
                    {shortcut:true, reading:"unread"}).ok)
                if (!data.panel && !data.shortcut)
                    verify(FeriaAccount.setBrowserPreference("bookmarksBar", true))
                const start = data.shortcut ? "" : FixtureUrl + "/original"
                if (data.desk) {
                    webPage("/main")
                    const id = deck.openDesktopTab(mode, start, "News")
                    owner = deck.entries[id].hostWindow
                    tryVerify(() => owner.live() && owner.canSwitch)
                    owner.requestActivate()
                    tryVerify(() => Fixture.focusWindowMatches(owner))
                    rendering = owner.contentItem
                    if (data.shortcut) {
                        const bar = findChild(rendering, "feriaWindowToolbar")
                        tryCompare(bar, "addressOpen", true)
                        keyClick(Qt.Key_Escape)
                        tryCompare(bar, "addressOpen", false)
                    }
                } else {
                    const id = deck.openWebTab(mode, true, start, "News")
                    tryCompare(Sessions, "activeId", id)
                    tryVerify(() => deck.activeBrowser && (data.shortcut ? host().newWebTab
                        : deck.activeBrowser.documentReady && !deck.activeBrowser.loading), 15000)
                }
                const parent = data.desk ? rendering : host()
                if (data.panel) {
                    keyClick(Qt.Key_B, Qt.ControlModifier | Qt.AltModifier)
                    const panel = findChild(parent, "feriaSiteSidebarSlot")
                    tryCompare(panel, "visible", true)
                    tryVerify(() => panel.width > 300 && !!findChild(panel, "feriaPanelReading")?.visible)
                    stage.Window.window.update()
                    verify(waitForRendering(panel))
                    mouseClick(findChild(panel, "feriaPanelReading"))
                    tryCompare(panel, "section", "Reading")
                }
                const name = data.panel ? "feriaPanelRow_0" : data.shortcut
                    ? "feriaNewTabShortcut_0" : "feriaBookmarkBar_0"
                tryVerify(() => !!findChild(parent, name)?.visible)
                button = findChild(parent, name)
            }
            const main = Sessions.activeId
            const source = owner ? owner.entry : deck.activeEntry
            const original = source.sessionId, current = String(source.browser.url)
            const before = Object.keys(deck.entries)
            rendering.Window.window.update()
            verify(waitForRendering(rendering))
            verify(button.visible && button.enabled && button.width > 0)
            mouseClick(button, button.width / 2, button.height / 2,
                data.middle ? Qt.MiddleButton : Qt.LeftButton,
                (data.ctrl ? Qt.ControlModifier : 0) | (data.shift ? Qt.ShiftModifier : 0))
            tryVerify(() => Object.keys(deck.entries).length === before.length + 1)
            const id = Object.keys(deck.entries).find(key => !before.includes(key))
            const added = deck.entries[id]
            tryVerify(() => added.browser?.documentReady && !added.browser.loading, 15000)
            compare(String(added.browser.url), target)
            compare(String(source.browser.url), current)
            compare(added.browser.profile, source.browser.profile)
            compare(added.browser.profile.offTheRecord, mode)
            compare(added.workspace, source.workspace)
            compare(added.descriptor.providerId, source.descriptor.providerId)
            compare(Sessions.activeId, foreground && !owner ? id : main)
            if (owner) compare(owner.sessionId, foreground ? id : original)
            if (window) tryVerify(() => !!added.hostWindow && added.hostWindow.live())
            else compare(added.hostWindow, owner || null)
        }
        function test_controlLinkBinding() {
            const firstPage = webPage("/origin-one")
            const first = Sessions.activeId
            const secondPage = webPage("/origin-two")
            const second = Sessions.activeId
            verify(FeriaAccount.setBrowserBookmark(FixtureUrl + "/saved", "Saved", true))
            verify(FeriaAccount.setBrowserPreference("bookmarksBar", true))
            const bar = findChild(host(), "feriaBookmarksBar")
            tryVerify(() => !!findChild(bar, "feriaBookmarkBar_0")?.visible)
            const button = findChild(bar, "feriaBookmarkBar_0")
            tryCompare(findChild(host(), "feriaAppBar"), "y", 0)
            stage.Window.window.update()
            verify(waitForRendering(bar))
            const x = button.width / 2, y = button.height / 2
            mousePress(button, x, y, Qt.LeftButton, Qt.ControlModifier)
            verify(deck.activate(first))
            tryCompare(bar, "sourceEntry", deck.entries[first])
            verify(deck.activate(second))
            tryCompare(bar, "sourceEntry", deck.entries[second])
            mouseRelease(button, x, y, Qt.LeftButton, Qt.ControlModifier)
            compare(Sessions.browsers().length, 2)
            compare(String(firstPage.url), FixtureUrl + "/origin-one")
            compare(String(secondPage.url), FixtureUrl + "/origin-two")
            compare(deck.openControlLink(deck.entries[first], FixtureUrl + "/saved", true, false), "")
            compare(deck.openControlLink(deck.entries[second], "not a link", true, false), "")
        }
        function test_controlPinClick() {
            const first = open("/saved-service")
            const side = enableSidebar()
            serviceClick("SpaceRow_0", Qt.RightButton)
            serviceClick("SpacePin")
            tryVerify(() => side.rows[0].kind === "pin" && side.rows[0].id === first)
            const other = open("/current-service")
            tryVerify(() => side.working && side.spaces.length === 2)
            serviceClick("SpaceRow_0", Qt.MiddleButton)
            tryVerify(() => !deck.entries[first] && !side.rows[0].id)
            compare(Sessions.activeId, other)
            compare(side.pins.length, 1)
            serviceClick("SpaceRow_0", Qt.MiddleButton)
            tryVerify(() => side.spaces.length === 2 && !!side.rows[0].id)
            const added = deck.entries[side.rows[0].id]
            tryVerify(() => added.browser?.documentReady && !added.browser.loading, 15000)
            compare(String(added.browser.url), FixtureUrl + "/saved-service")
            compare(added.descriptor.providerId, "youtube")
            compare(Sessions.activeId, other)
            compare(side.pins.length, 1)
            const savedId = side.rows[0].id
            serviceClick("SpaceRow_0")
            tryCompare(Sessions, "activeId", savedId)
            serviceClick("SpaceRow_1", Qt.MiddleButton)
            tryVerify(() => !deck.entries[other] && side.spaces.length === 1)
            compare(Sessions.activeId, savedId)
            compare(side.pins.length, 1)
        }
        function test_newTabShortcuts() {
            const id = deck.openWebTab(false, true, FixtureUrl + "/garden")
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 20000)
            const button = findChild(host(), "feriaBookmarkPage")
            tryCompare(button, "visible", true)
            waitForRendering(stage)
            mouseClick(button)
            tryCompare(menu(), "opened", true)
            const toggle = tool("feriaBookmarkShortcut")
            verify(!toggle.selected)
            // Wait for the full-page editor's first layout before clicking.
            waitForRendering(stage)
            mouseClick(toggle)
            tryCompare(menu(), "editShortcut", true)
            waitForRendering(stage)
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            tryVerify(() => !!FeriaAccount.browserBookmark(FixtureUrl + "/garden").shortcut)
            menu().close()
            tryCompare(menu(), "visible", false)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(host(), "newWebTab", true)
            const list = findChild(host(), "feriaNewTabShortcuts")
            tryCompare(list, "count", 1)
            const shortcut = findChild(host(), "feriaNewTabShortcut_0")
            tryVerify(() => shortcut && shortcut.width > 80 && shortcut.visible)
            waitForRendering(stage)
            mouseClick(shortcut)
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/garden", 10000)
            verify(Sessions.activeId !== id)
            keyClick(Qt.Key_N, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(host(), "newWebTab", true)
            tryCompare(list, "count", 0)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => !deck.privateProfile, 10000)
            verify(deck.activate(id))
            for (let i = 1; i <= 6; ++i) {
                const url = FixtureUrl + "/visit/" + i
                const title = "Reading " + i
                verify(FeriaAccount.setBrowserBookmark(url, title, true))
                verify(FeriaAccount.editBrowserBookmark(FeriaAccount.browserGeneration, url, url, title, {shortcut:true}).ok)
            }
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryCompare(list, "count", 7)
            wait(300)
            shot("shortcuts")
            const first = findChild(host(), "feriaNewTabShortcut_0")
            mouseClick(first, first.width / 2, first.height / 2, Qt.RightButton)
            tryCompare(menu(), "opened", true)
            tryCompare(menu(), "editShortcut", true)
            waitForRendering(stage)
            mouseClick(tool("feriaBookmarkShortcut"))
            tryCompare(menu(), "editShortcut", false)
            waitForRendering(stage)
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            menu().close()
            tryCompare(list, "count", 6)
            verify(FeriaAccount.isBrowserBookmarked(FixtureUrl + "/visit/6"))
        }
        function test_returnFromWorld() {
            const page = webPage("/regular")
            const regular = Sessions.activeId
            const separate = deck.openDesktopTab(false, FixtureUrl + "/separate")
            tryVerify(() => !!deck.entries[separate]?.hostWindow, 10000)
            webPage("/private", true)
            const hidden = Sessions.activeId
            Sessions.switchTo("")
            verify(deck.launchBrowser(true))
            tryCompare(Sessions, "activeId", regular)
            compare(deck.activeBrowser, page)
            compare(Sessions.browsers().length, 3)

            // A private tab and a separate window must stay where they are.
            verify(deck.closeTab(regular))
            tryVerify(() => !deck.entries[regular] && !Sessions.activeId, 15000)
            verify(deck.launchBrowser(true))
            tryVerify(() => host().newWebTab && !!deck.activeBrowser, 15000)
            verify(!deck.activeBrowser.profile.offTheRecord)
            verify(Sessions.activeId !== separate && Sessions.activeId !== hidden)
            verify(!!deck.entries[separate].hostWindow)
            verify(!!deck.entries[hidden])
            compare(Sessions.browsers().length, 3)
        }
        function test_startupChoice() {
            const page = webPage("/startup")
            const regular = Sessions.activeId
            const saved = FeriaAccount.saveBrowserGroup(FeriaAccount.browserGeneration, "", "Morning", [
                {providerId: "browser", url: FixtureUrl + "/first"},
                {providerId: "browser", url: FixtureUrl + "/second"}])
            verify(saved.ok)
            resize(760, 540)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const field = tool("feriaHomePageField")
            field.forceActiveFocus()
            field.text = FixtureUrl + "/start-here"
            keyClick(Qt.Key_Return)
            tryVerify(() => FeriaAccount.browserPreferences.homePage === FixtureUrl + "/start-here")
            const choice = tool("feriaBrowserStartup")
            compare(choice.currentText, "New tab")
            choice.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryVerify(() => FeriaAccount.browserPreferences.browserStartup === "home")
            menu().close()
            tryCompare(menu(), "visible", false)
            world.launchBrowser()
            tryVerify(() => deck.activeBrowser?.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/start-here", 15000)
            const home = Sessions.activeId
            verify(home !== regular)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryVerify(() => host().newWebTab && Sessions.activeId !== home)
            verify(deck.activate(regular))
            tryCompare(deck, "activeBrowser", page)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            choice.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryVerify(() => FeriaAccount.browserPreferences.browserStartup === "continue")
            verify(tool("feriaBrowserPreferences").contentY > 0)
            shot("startup")
            keyClick(Qt.Key_Down)
            tryVerify(() => FeriaAccount.browserPreferences.browserStartup === "group:" + saved.id)
            compare(choice.currentText, "Group · Morning")
            menu().close()
            tryCompare(menu(), "visible", false)
            world.launchBrowser()
            tryVerify(() => deck.activeBrowser?.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/first", 15000)
            compare(deck.unopenedTabCount, 1)
            webPage("/private", true)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            verify(!choice.visible)
            verify(!choice.values.includes("group:" + saved.id))
        }
        function test_startupExcludesForms() {
            webPage("/normal")
            const page = webPage("/submit")
            const generation = page.navigationGeneration
            page.evaluateJavaScript("document.forms[0].target='_self'; document.forms[0].submit()")
            tryVerify(() => page.navigationGeneration > generation && page.documentReady && !page.loading
                && String(page.url) === FixtureUrl + "/post", 15000)
            verify(page.formSubmission)
            page.profile.downloadPath = Fixture.downloadRoot
            verify(page.evaluateJavaScript("const file = document.createElement('a'); file.href='/download'; file.click()"))
            tryVerify(() => deck.downloads.items.length && deck.downloads.items[0].completed, 15000)
            deck.downloads.panelOpen = false
            tryCompare(page, "documentReady", true)
            verify(page.formSubmission)
            compare(String(page.url), FixtureUrl + "/post")
            const secret = webPage("/secret", true)
            verify(secret.profile.offTheRecord)
            open("/provider")
            deck.persistTabs()
            const saved = FeriaAccount.browserTabs
            verify(!saved.some(row => row.url.includes("secret")))
            verify(saved.some(row => row.url.endsWith("/post") && !row.resumeOnOpen))
            const eligible = saved.filter(row => row.resumeOnOpen)
            compare(eligible.length, 1)
            compare(eligible[0].url, FixtureUrl + "/normal")
            verify(eligible[0].selected)
        }
        function test_browserHome() {
            const id = deck.openWebTab(false, true, FixtureUrl + "/from")
            tryVerify(() => deck.activeBrowser && deck.activeBrowser.documentReady, 20000)
            const tab = findChild(host(), "feriaTabStrip")
            tryCompare(tab, "visible", true)
            verify(FeriaAccount.setBrowserPreference("alwaysShowTabs", false))
            tryCompare(tab, "visible", false)
            verify(FeriaAccount.setBrowserPreference("alwaysShowTabs", true))
            tryCompare(tab, "visible", true)
            const bookmark = findChild(host(), "feriaBookmarkPage")
            verify(bookmark.visible && !bookmark.saved)
            waitForRendering(stage)
            mouseClick(bookmark)
            tryCompare(menu(), "opened", true)
            tryCompare(bookmark, "saved", true)
            menu().close()
            tryCompare(menu(), "visible", false)
            wait(180)
            shot("single-tab")
            verify(FeriaAccount.setBrowserPreference("homePage", FixtureUrl + "/home"))
            mouseClick(findChild(host(), "feriaToolbarHome"))
            tryVerify(() => String(deck.activeBrowser.url) === FixtureUrl + "/home" && deck.activeBrowser.documentReady, 15000)
            tryCompare(bookmark, "saved", false)
            compare(Sessions.activeId, id)
            verify(FeriaAccount.setBrowserPreference("homePage", ""))
            keyClick(Qt.Key_Home, Qt.AltModifier)
            tryCompare(host(), "newWebTab", true, 10000)
            tryCompare(host(), "currentUrl", "about:blank")
            compare(String(deck.activeBrowser.url), "about:blank")
            compare(Sessions.activeId, id)
        }
        function privacy() { return findChild(host(), "feriaPrivacyDialog") }
        function tool(name) {
            const control = findChild(menu().contentItem, name)
            verify(control && control.visible && control.enabled, name)
            return control
        }
        function test_importBookmarksUsingPath() {
            open("/reading")
            const url = FixtureUrl + "/imported"
            const path = Fixture.downloadRoot + "/file #1 & 100%.html"
            verify(FeriaAccount.setBrowserBookmark(url, "From HTML", true))
            verify(FeriaAccount.exportBrowserBookmarks(FeriaAccount.browserGeneration, deck.downloads.fileUrl(path)))
            verify(FeriaAccount.setBrowserBookmark(url, "From HTML", false))
            keyClick(Qt.Key_O, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const manage = findChild(tool("feriaBookmarkTools"), "feriaBookmarkManageMenu")
            mouseClick(tool("feriaBookmarkManage"))
            tryCompare(manage, "opened", true)
            waitForRendering(stage)
            mouseClick(findChild(manage.contentItem, "feriaBookmarkImport"))
            tryCompare(tool("feriaBookmarkTools"), "importing", true)
            const field = tool("feriaBookmarkImportPath")
            field.text = "https://example.org/example.html"
            field.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(menu(), "statusText", "Enter a local HTML file path or choose Browse.")
            compare(FeriaAccount.browserBookmarks.length, 0)
            field.text = '"' + path + '"'
            shot("bookmark-file")
            keyClick(Qt.Key_Return)
            tryCompare(menu(), "statusText", "Added 1 · Skipped 0")
            compare(tool("feriaBookmarkTools").importing, false)
            compare(FeriaAccount.browserBookmarks[0].title, "From HTML")
            compare(FeriaAccount.browserBookmarks[0].url, url)
        }
        function seedReading() {
            const rows = [
                ["/alpha", "Alpha"], ["/bravo", "Bravo"], ["/charlie", "Charlie"], ["/delta", "Delta"]
            ]
            for (const row of rows) {
                verify(FeriaAccount.setBrowserBookmark(FixtureUrl + row[0], row[1], true))
                wait(5)
            }
            const a = FixtureUrl + "/alpha"
            verify(FeriaAccount.editBrowserBookmark(FeriaAccount.browserGeneration, a, a, "Alpha",
                {shortcut:true, folder:"Travel/Stockholm", reading:"unread"}).ok)
        }
        function openLibrary() {
            keyClick(Qt.Key_O, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            tryCompare(menu(), "section", "bookmarks")
            waitForRendering(stage)
        }
        function bookmarkTitles() {
            return FeriaAccount.browserBookmarks.map(row => row.title).join(" ")
        }
        function bookmarkAction(index) {
            const picker = tool("feriaBookmarkOperation")
            picker.currentIndex = index
            mouseClick(tool("feriaBookmarkApply"))
        }
        function test_bookmarkBatches() {
            webPage("/alpha")
            seedReading()
            openLibrary()
            const barOrder = "Delta Charlie Bravo Alpha"
            const picker = tool("feriaBookmarkSort")
            function order() { return menu().shownBookmarks.map(row => row.title).join(" ") }
            compare(order(), barOrder)
            picker.currentIndex = 2
            tryVerify(() => order() === "Alpha Bravo Charlie Delta")
            picker.currentIndex = 1
            compare(order(), barOrder)
            picker.currentIndex = 5
            compare(order(), "Alpha Delta Charlie Bravo")
            picker.currentIndex = 3
            compare(order(), "Alpha Bravo Charlie Delta")
            compare(bookmarkTitles(), barOrder)
            mouseClick(tool("feriaBookmarkStartSelection"))
            const selection = tool("feriaBookmarkSelection")
            tryCompare(selection, "active", true)
            waitForRendering(stage)
            mouseClick(tool("feriaBookmarkPick_0"))
            mouseClick(tool("feriaBrowserBookmark_2"), 24, 12, Qt.LeftButton, Qt.ShiftModifier)
            tryCompare(selection, "count", 3)
            shot("bookmark-selection")
            bookmarkAction(0)
            tryCompare(selection, "inFolder", true)
            tryCompare(tool("feriaBrowserBookmarksList"), "count", 3)
            compare(selection.displayed.map(row => row.title).join(" "), "Alpha Bravo Charlie")
            const field = tool("feriaBookmarkDestination")
            verify(!findChild(selection, "feriaBookmarkMove").enabled)
            field.text = " Trip / Winter "
            shot("bookmark-move")
            mouseClick(tool("feriaBookmarkMove"))
            tryCompare(selection, "active", false)
            const a = FixtureUrl + "/alpha"
            compare(FeriaAccount.browserBookmark(a).folder, "Trip/Winter")
            verify(FeriaAccount.browserBookmark(a).shortcut)
            compare(FeriaAccount.browserBookmark(a).reading, "unread")
            compare(FeriaAccount.browserBookmark(FixtureUrl + "/bravo").folder, "Trip/Winter")
            compare(FeriaAccount.browserBookmark(FixtureUrl + "/charlie").folder, "Trip/Winter")
            verify(!FeriaAccount.browserBookmark(FixtureUrl + "/delta").folder)
            compare(bookmarkTitles(), barOrder)
            mouseClick(tool("feriaBookmarkUndo"))
            tryVerify(() => FeriaAccount.browserBookmark(a).folder === "Travel/Stockholm")
            verify(!FeriaAccount.browserBookmark(FixtureUrl + "/bravo").folder)
            resize(600, 510)
            tool("feriaBrowserBookmarkSearch").text = "Bravo"
            tryCompare(tool("feriaBrowserBookmarksList"), "count", 1)
            mouseClick(tool("feriaBookmarkStartSelection"))
            waitForRendering(stage)
            keyClick(Qt.Key_A, Qt.ControlModifier)
            tryCompare(selection, "count", 1)
            bookmarkAction(3)
            compare(FeriaAccount.browserBookmark(FixtureUrl + "/bravo").reading, "unread")
            compare(FeriaAccount.browserBookmark(a).reading, "unread")
            mouseClick(tool("feriaBookmarkStartSelection"))
            mouseClick(tool("feriaBookmarkPickAll"))
            bookmarkAction(6)
            tryCompare(selection, "confirming", true)
            compare(menu().statusText, "")
            compare(selection.displayed.length, 1)
            compare(bookmarkTitles(), barOrder)
            shot("bookmark-confirm")
            mouseClick(tool("feriaBookmarkCancel"))
            compare(selection.count, 1)
            compare(bookmarkTitles(), barOrder)
            bookmarkAction(6)
            mouseClick(tool("feriaBookmarkDelete"))
            compare(bookmarkTitles(), "Delta Charlie Alpha")
            mouseClick(tool("feriaBookmarkUndo"))
            compare(bookmarkTitles(), barOrder)
            tool("feriaBrowserBookmarkSearch").clear()
            mouseClick(tool("feriaBookmarkStartSelection"))
            mouseClick(tool("feriaBookmarkPickAll"))
            tryCompare(selection, "count", 4)
            verify(FeriaAccount.setBrowserBookmark(a, "Changed", true))
            tryCompare(selection, "active", false)
            compare(selection.count, 0)
            compare(FeriaAccount.browserBookmark(a).title, "Changed")
            verify(!FeriaAccount.browserBookmarkUndoAvailable)
        }
        function reorderBookmarks(bar, from, to) {
            waitForRendering(stage)
            const x = Math.round(from.width / 2), y = Math.round(from.height / 2)
            const p = to.mapToItem(from, to.width * 0.8, to.height / 2)
            const url = to.modelData.url
            verify(p.x > x + 40)
            mouseMove(from, x, y)
            mousePress(from, x, y, Qt.LeftButton)
            try {
                mouseMove(from, x + 20, y, 30, Qt.LeftButton)
                mouseMove(from, x + 38, y, 30, Qt.LeftButton)
                tryVerify(() => !!bar.dragFrom)
                mouseMove(from, p.x, p.y, 30, Qt.LeftButton)
                tryVerify(() => bar.dragTo && bar.dragTo.url === url && bar.dragTo.after)
            } finally {
                mouseRelease(from, p.x, p.y, Qt.LeftButton)
            }
        }
        function test_bookmarkBarOrder() {
            const original = webPage("/order")
            seedReading()
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.ShiftModifier)
            host().topEdgeRevealed = true
            const bar = findChild(host(), "feriaBookmarksBar")
            tryCompare(bar, "visible", true)
            function link(index) { return findChild(bar, "feriaBookmarkBar_" + index) }
            tryVerify(() => !!link(0) && !!link(3))
            reorderBookmarks(bar, link(0), link(2))
            tryVerify(() => bookmarkTitles() === "Charlie Bravo Delta Alpha")
            compare(String(original.url), FixtureUrl + "/order")
            verify(FeriaAccount.browserBookmarkUndoAvailable)
            openLibrary()
            mouseClick(tool("feriaBookmarkUndo"))
            tryVerify(() => bookmarkTitles() === "Delta Charlie Bravo Alpha")
            menu().close()
            tryCompare(menu(), "visible", false)
            const c = FixtureUrl + "/charlie"
            verify(FeriaAccount.editBrowserBookmark(FeriaAccount.browserGeneration, c, c, "Charlie", {shortcut:true}).ok)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryVerify(() => host().newWebTab)
            const shortcuts = findChild(host(), "feriaNewTabShortcuts")
            tryCompare(shortcuts, "count", 2)
            tryVerify(() => shortcuts.itemAtIndex(0) && shortcuts.itemAtIndex(1))
            reorderBookmarks(shortcuts.parent, shortcuts.itemAtIndex(0), shortcuts.itemAtIndex(1))
            tryVerify(() => bookmarkTitles() === "Delta Bravo Alpha Charlie")
            tryVerify(() => shortcuts.itemAtIndex(0)?.modelData.title === "Alpha")
            verify(host().newWebTab)
            compare(String(original.url), FixtureUrl + "/order")
        }
        function test_foldersReadingListAndBar() {
            const a = open("/reading")
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            tryVerify(() => menu().editingUrl === FixtureUrl + "/reading")
            waitForRendering(stage)
            tool("feriaBrowserBookmarkEditTitle").text = "Night reading"
            tool("feriaBookmarkEditFolder").text = "Research/Evening"
            mouseClick(tool("feriaBookmarkReadLater"))
            compare(menu().editReading, "unread")
            wait(100)
            shot("bookmark-folder")
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            compare(FeriaAccount.browserBookmarks[0].reading, "unread")
            compare(FeriaAccount.browserBookmarks[0].folder, "Research/Evening")
            menu().close()
            keyClick(Qt.Key_D, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            compare(tool("feriaBrowserBookmarkEditTitle").text, "Night reading")
            compare(tool("feriaBookmarkEditFolder").text, "Research/Evening")
            menu().close()
            keyClick(Qt.Key_B, Qt.ControlModifier | Qt.ShiftModifier)
            const bar = findChild(host(), "feriaBookmarksBar")
            tryCompare(bar, "shown", true)
            host().topEdgeRevealed = true
            tryVerify(() => bar.visible && findChild(bar, "feriaBookmarkBarReading") !== null)
            mouseMove(findChild(bar, "feriaBookmarkBarReading"))
            wait(160)
            mouseClick(findChild(bar, "feriaBookmarkBarReading"))
            tryCompare(menu(), "opened", true)
            compare(menu().section, "bookmarks")
            compare(menu().shownBookmarks.length, 1)
            waitForRendering(stage)
            mouseClick(tool("feriaBookmarkRead_0"))
            compare(FeriaAccount.browserBookmarks[0].reading, "read")
            menu().close()
            open("/no-private-bookmark", true)
            const b = open("/second")
            keyClick(Qt.Key_D, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            tool("feriaBookmarkTabsFolder").text = "Collected"
            mouseClick(tool("feriaSaveTabBookmarks"))
            compare(FeriaAccount.browserBookmarks.length, 2)
            compare(FeriaAccount.browserBookmarks[0].url, FixtureUrl + "/second")
            compare(FeriaAccount.browserBookmarks[0].folder, "Collected")
            compare(FeriaAccount.browserBookmarks[1].title, "Night reading")
            wait(140)
            shot("bookmark-library")
            const list = tool("feriaBrowserBookmarksList")
            mouseClick(tool("feriaBookmarkReadingFilter"))
            compare(list.count, 1)
            mouseClick(tool("feriaBookmarkReadingFilter"))
            compare(list.count, 2)
            mouseClick(tool("feriaBookmarkFolderFilter"))
            const chooser = findChild(menu(), "feriaBookmarkFolderMenu")
            tryCompare(chooser, "opened", true)
            tryCompare(chooser.contentItem, "count", 3)
            tryVerify(() => chooser.contentItem.itemAtIndex(1) !== null)
            mouseClick(chooser.contentItem.itemAtIndex(1))
            compare(list.count, 1)
            compare(menu().shownBookmarks[0].folder, "Collected")
            menu().close()
        }
        function test_manageCookiesAcrossSites() {
            const first = webPage("/cookie-source")
            const old = Sessions.activeId
            tryCompare(first, "title", "Cookie source")
            verify(js(first, "document.cookie='feria_demo=regular; path=/'; true"))
            const other = FixtureUrl.replace("127.0.0.1", "one.feria-probe.localhost")
            const current = deck.openWebTab(false, true, other + "/inside/details")
            tryCompare(Sessions, "activeId", current)
            const page = deck.activeBrowser
            tryCompare(page, "title", "Fixture /inside/details", 20000)
            tryVerify(() => page.documentReady && !page.loading)
            verify(js(page, "document.cookie='demo=kept; path=/'; document.cookie='demo=parent; path=/; domain=feria-probe.localhost'; true"))
            verify(deck.closePage(old))
            tryVerify(() => !deck.entries[old], 15000)
            function cookies() {
                menu().openSection("settings")
                tryCompare(menu(), "opened", true)
                const button = tool("feriaManageSites")
                button.forceActiveFocus()
                tryCompare(button, "activeFocus", true)
                keyClick(Qt.Key_Space)
                tryCompare(menu(), "section", "sites")
                const tab = tool("feriaSiteCookiesTab")
                tab.forceActiveFocus()
                keyClick(Qt.Key_Space)
                tryCompare(tab, "selected", true)
                return tool("feriaSiteSettingsList")
            }
            const list = cookies()
            tryCompare(list, "count", 3)
            verify(!JSON.stringify(list.model).includes("feria_demo"))
            const search = tool("feriaSiteSettingsSearch")
            search.text = "127.0.0.1"
            tryCompare(list, "count", 1)
            verify(list.model[0].text.startsWith("2 cookies"))
            function removeFirst() {
                waitForRendering(stage)
                mouseClick(tool("feriaRemoveCookies_0"))
                tryCompare(tool("feriaCancelCookieRemoval"), "activeFocus", true)
                verify(waitForRendering(stage))
            }
            removeFirst()
            keyClick(Qt.Key_Space)
            compare(list.count, 1)
            verify(!findChild(menu().contentItem, "feriaConfirmCookieRemoval").visible)
            removeFirst()
            const confirm = tool("feriaConfirmCookieRemoval")
            mouseClick(confirm)
            tryCompare(confirm, "visible", false)
            tryCompare(list, "count", 0, 10000)
            tryCompare(tool("feriaCookieStatus"), "text", "Removed 2 cookies.")
            search.clear()
            tryCompare(list, "count", 2)
            shot("cookies-profile")
            resize(800, 520)
            search.text = "subdomains"
            tryCompare(list, "count", 1)
            removeFirst()
            shot("cookies-shared-confirm")
            // Same domain, same count, different cookie. An earlier
            // confirmation must not authorize this replacement.
            verify(js(page, "document.cookie='demo=replaced; path=/; domain=feria-probe.localhost'; true"))
            tryCompare(findChild(menu().contentItem, "feriaConfirmCookieRemoval"), "visible", false)
            verify(js(page, "document.cookie.includes('demo=replaced')"))
            removeFirst()
            mouseClick(tool("feriaConfirmCookieRemoval"))
            tryCompare(list, "count", 0, 10000)
            verify(js(page, "document.cookie.includes('demo=kept') && !document.cookie.includes('demo=replaced')"))
            mouseClick(tool("feriaSiteRulesTab"))
            tryCompare(tool("feriaSiteCookiesTab"), "selected", false)
            menu().close()
            const check = webPage("/cookie-check")
            tryCompare(check, "title", "absent", 10000)
            const secret = webPage("/private-cookie-list", true)
            verify(js(secret, "document.cookie='demo=private; path=/'; true"))
            const temporary = cookies()
            tryCompare(temporary, "count", 1)
            compare(temporary.model[0].origin, "127.0.0.1")
            removeFirst()
            verify(deck.activate(current))
            tryCompare(menu(), "visible", false)
            tryCompare(page, "visible", true)
            const regular = cookies()
            tryCompare(regular, "count", 1)
            compare(regular.model[0].origin, "one.feria-probe.localhost")
            verify(!findChild(menu().contentItem, "feriaConfirmCookieRemoval").visible)
            verify(js(secret, "document.cookie.includes('demo=private')"))
        }
        function test_manageSavedSitesAndPermissions() {
            open("/preferences")
            const page = deck.activeBrowser
            const permission = page.profile.queryPermission(page.url, WebEnginePermission.PermissionType.Geolocation)
            permission.deny()
            tryVerify(() => page.profile.listPermissionsForOrigin(page.url).length > 0)
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {keepAwake:true}))
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, "https://other.example", {noScripts:true}))
            function manage() {
                menu().openSection("settings")
                tryCompare(menu(), "opened", true)
                const button = tool("feriaManageSites")
                button.forceActiveFocus()
                const prefs = tool("feriaBrowserPreferences")
                // The first rendered layout can shrink the viewport.
                // Its focused item is then revealed on the next turn.
                waitForRendering(stage)
                tryVerify(() => {
                    const y = button.mapToItem(prefs, 0, 0).y
                    return button.activeFocus && button.height > 0 && y >= 0 && y + button.height <= prefs.height
                })
                mouseClick(button)
                tryCompare(menu(), "section", "sites")
                tryCompare(menu(), "width", stage.width)
                return tool("feriaSiteSettingsList")
            }
            const sites = manage()
            tryCompare(sites, "count", 3)
            const search = tool("feriaSiteSettingsSearch")
            search.text = "location"
            tryCompare(sites, "count", 1)
            waitForRendering(stage)
            const reset = tool("feriaSiteReset_0")
            compare(reset.text, "Ask again")
            mouseClick(reset)
            tryCompare(sites, "count", 0)
            compare(page.profile.listPermissionsForOrigin(page.url).length, 0)
            search.text = ""
            tryCompare(sites, "count", 2)
            shot("site-manager")
            menu().close()
            open("/private", true)
            verify(deck.activeBrowser.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {noImages:true}))
            tryCompare(deck.activeBrowser.settings, "autoLoadImages", false)
            const privateList = manage()
            verify(deck.activeBrowser.profile.offTheRecord)
            verify(!privateList.model.some(row => row.origin === "https://other.example" || row.text.includes("Always active")),
                   JSON.stringify(privateList.model))
            tryCompare(privateList, "count", 1)
            waitForRendering(stage)
            mouseClick(tool("feriaSiteReset_0"))
            tryCompare(privateList, "count", 0)
            tryCompare(deck.activeBrowser.settings, "autoLoadImages", true)
            verify(FeriaAccount.browserSites[FixtureUrl].keepAwake)
            verify(FeriaAccount.browserSites["https://other.example"].noScripts)
        }
        function test_muteOtherTabs() {
            const regular = webPage("/already-muted")
            const first = Sessions.activeId
            verify(deck.toggleTabMute(first))
            const second = webPage("/other-tab")
            const next = Sessions.activeId
            const player = webPage("/primary-tab")
            const chosen = Sessions.activeId
            const generation = FeriaAccount.browserGeneration
            verify(!deck.muteOtherTabs("missing", ""))
            verify(!deck.muteOtherTabs(chosen, next))
            tabAction(chosen, "feriaTabMuteOthers")
            tryCompare(player, "soundOwner", chosen)
            compare(player.audioMuted, false)
            compare(second.audioMuted, true)
            compare(second.tabSilent, false)
            compare(regular.audioMuted, true)
            verify(!deck.muteOtherTabs(first, ""))
            const other = webPage("/later")
            compare(other.audioMuted, true)
            verify(deck.toggleTabMute(next))
            compare(second.audioMuted, false)
            verify(regular.audioMuted && other.audioMuted)
            const service = open("/service-audio")
            compare(deck.browserForSession(service).audioMuted, true)
            const secret = webPage("/private-music", true)
            const hidden = Sessions.activeId
            compare(secret.audioMuted, false)
            compare(secret.soundOwner, "")
            const quiet = webPage("/private-quiet", true)
            verify(deck.muteOtherTabs(hidden, ""))
            compare(secret.audioMuted, false)
            compare(quiet.audioMuted, true)
            compare(player.soundOwner, chosen)
            verify(deck.muteOtherTabs(next, chosen))
            compare(second.audioMuted, false)
            compare(regular.audioMuted, true)
            compare(other.audioMuted, false)
            compare(deck.browserForSession(service).audioMuted, false)
            compare(quiet.audioMuted, true)
            verify(deck.muteOtherTabs(chosen, ""))
            compare(second.audioMuted, true)
            verify(second.changeSiteSound(FixtureUrl, generation, 2))
            compare(player.audioMuted, true)
            verify(deck.toggleTabMute(chosen))
            compare(player.audioMuted, false)
            verify(deck.closeTab(chosen))
            tryVerify(() => !deck.entries[chosen])
            tryCompare(second, "soundOwner", "")
            compare(second.audioMuted, true)
            verify(second.changeSiteSound(FixtureUrl, generation, 0))
            tryCompare(second, "audioMuted", false)
            compare(regular.audioMuted, true)
            compare(quiet.audioMuted, true)
            verify(deck.closeTab(hidden))
            tryCompare(quiet, "audioMuted", false)
            compare(regular.audioMuted, true)
        }
        function test_siteSound() {
            const a = webPage("/regular-sound")
            const first = Sessions.activeId
            const generation = FeriaAccount.browserGeneration
            const b = webPage("/another-page")
            const second = Sessions.activeId
            compare(a.audioMuted, false)
            compare(b.siteSound, 0)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            const picker = findChild(dialog.contentItem, "feriaSiteSound")
            picker.forceActiveFocus()
            tryCompare(picker, "activeFocus", true)
            keyClick(Qt.Key_Down)
            tryCompare(b, "siteSound", 1)
            compare(FeriaAccount.browserSites[FixtureUrl].muteSite, false)
            keyClick(Qt.Key_Down)
            tryCompare(b, "siteSound", 2)
            tryCompare(a, "audioMuted", true)
            tryCompare(b, "audioMuted", true)
            wait(100)
            shot("site-sound")
            dialog.close()
            tryCompare(dialog, "visible", false)
            verify(!deck.toggleSiteMute(first, FixtureUrl, generation - 1))
            verify(!deck.toggleSiteMute(first, "https://wrong.example", generation))
            verify(deck.toggleTabMute(first))
            tryCompare(a, "audioMuted", false)
            compare(a.siteSilent, true)
            compare(b.audioMuted, true)
            tabAction(second, "feriaTabSiteMute")
            tryCompare(b, "audioMuted", false)
            compare(a.tabAllowed, false)
            compare(b.siteSound, 1)
            verify(deck.toggleTabMute(second))
            tryCompare(b, "audioMuted", true)
            verify(FeriaAccount.setBrowserPreference("muteSites", true))
            compare(a.audioMuted, false)
            verify(a.changeSiteSound(FixtureUrl, generation, 0))
            tryCompare(a, "audioMuted", true)
            compare(FeriaAccount.browserSites[FixtureUrl], undefined)
            verify(FeriaAccount.setBrowserPreference("muteSites", false))
            tryCompare(a, "audioMuted", false)
            compare(b.audioMuted, true)
            verify(deck.toggleTabMute(second))
            verify(b.changeSiteSound(FixtureUrl, generation, 2))
            tryCompare(b, "audioMuted", true)
            verify(deck.toggleTabMute(second))
            tryCompare(b, "audioMuted", false)
            const other = FixtureUrl.replace("127.0.0.1", "localhost")
            b.url = other + "/other"
            tryVerify(() => b.documentReady && b.siteOrigin === other && !b.loading, 15000)
            compare(b.tabAllowed, false)
            compare(b.audioMuted, false)
            b.url = FixtureUrl + "/back"
            tryVerify(() => b.documentReady && b.siteOrigin === FixtureUrl && !b.loading, 15000)
            tryCompare(b, "audioMuted", true)
        }
        function test_siteSoundPrivate() {
            const regular = webPage("/regular")
            const generation = FeriaAccount.browserGeneration
            verify(regular.changeSiteSound(FixtureUrl, generation, 1))
            const temp = webPage("/unrecorded", true)
            const first = Sessions.activeId
            compare(temp.siteSound, 0)
            verify(temp.changeSiteSound(FixtureUrl, generation, 2))
            const other = webPage("/also-unrecorded", true)
            tryCompare(other, "audioMuted", true)
            compare(regular.audioMuted, false)
            compare(FeriaAccount.browserSites[FixtureUrl].muteSite, false)
            verify(deck.closePage(Sessions.activeId))
            verify(deck.closePage(first))
            tryVerify(() => !deck.privateProfile, 15000)
            const clean = webPage("/fresh", true)
            compare(clean.siteSound, 0)
            compare(clean.audioMuted, false)
        }
        function test_movedPageDialog() {
            const desk = detachedPage("/moved-prompt", false)
            const page = desk.page, id = desk.sessionId
            const requests = page.browserRequests
            const dialog = findChild(requests, "feriaBrowserPermissionDialog")
            function confirmIn(owner, accept) {
                let answer = null
                verify(page.evaluateJavaScript("window.confirm('Move with this tab?')", result => { answer = result }))
                tryCompare(dialog, "opened", true)
                verify(dialog.parent.Window.window === owner)
                verify(requests.pageDialog)
                const choice = findChild(dialog.contentItem, accept ? "feriaRequestAccept" : "feriaRequestCancel")
                waitForRendering(page)
                mouseClick(choice)
                tryCompare(dialog, "visible", false)
                tryVerify(() => answer === accept)
            }
            confirmIn(desk, true)
            verify(desk.command("attach"))
            tryCompare(Sessions, "activeId", id)
            tryVerify(() => deck.activeBrowser === page && page.Window.window === stage.Window.window)
            stage.Window.window.requestActivate()
            tryCompare(stage.Window.window, "active", true)
            confirmIn(stage.Window.window, false)
        }
        function armSharing(view, desk) {
            verify(!view.settings.screenCaptureEnabled)
            const shell = desk ? desk.contentItem : host()
            mouseClick(findChild(shell, desk ? "feriaWindowSite" : "feriaSiteInformation"))
            const panel = desk ? findChild(desk.actions, "feriaPrivacyDialog") : privacy()
            tryCompare(panel, "opened", true)
            const ask = findChild(panel.contentItem, "feriaAskToShare")
            tryCompare(ask, "visible", true)
            ask.forceActiveFocus()
            waitForRendering(shell)
            if (!desk) shot("screen-request")
            keyClick(Qt.Key_Space)
            tryCompare(panel, "visible", false)
            tryCompare(view.settings, "screenCaptureEnabled", true)
            tryCompare(findChild(shell, "feriaScreenAccessAction"), "text", "Cancel")
        }
        // Only use synthetic sources. Do not ask the OS to capture a screen.
        function syntheticShare(view, desk) {
            const requests = view.browserRequests
            const prompt = findChild(requests, "feriaBrowserPermissionDialog")
            const request = { screensModel: FixtureDisplays, windowsModel: FixtureWindows, selected: -1,
                selectScreen: function(index) { this.selected = index.row },
                selectWindow: function(index) { this.selected = 10 + index.row },
                cancel: function() { this.selected = -2 } }
            requests.enqueue("desktop", request, view.url)
            tryCompare(prompt, "opened", true)
            verify(prompt.parent.Window.window === view.Window.window)
            verify(findChild(requests, "feriaSiteFolderPicker").parentWindow === view.Window.window)
            verify(findChild(requests, "feriaSiteFilePicker").parentWindow === view.Window.window)
            const allow = findChild(prompt.contentItem, "feriaRequestAccept")
            const refuse = findChild(prompt.contentItem, "feriaRequestCancel")
            const window = findChild(prompt.contentItem, "feriaShareWindow_1")
            tryCompare(refuse, "activeFocus", true)
            verify(!allow.enabled)
            waitForRendering(view)
            mouseClick(window)
            tryCompare(window, "selected", true)
            compare(request.selected, -1)
            if (!desk) shot("screen-picker")
            mouseClick(allow)
            compare(request.selected, 11)
            const p = { isValid: true, permissionType: WebEnginePermission.PermissionType.DesktopVideoCapture,
                value: "", grant: function() { this.value = "grant" }, deny: function() { this.value = "deny" },
                reset: function() { this.isValid = false } }
            requests.enqueue("permission", p, FixtureUrl)
            tryCompare(prompt, "opened", true)
            tryCompare(refuse, "activeFocus", true)
            compare(p.value, "")
            verify(requests.promptText().includes("Slides <b>draft</b>"))
            compare(allow.text, "Share window")
            waitForRendering(view)
            if (!desk) shot("screen-confirm")
            mouseClick(allow)
            compare(p.value, "grant")
            verify(!p.isValid)
            tryCompare(view.settings, "screenCaptureEnabled", false)
            tryCompare(view, "screenAccessOrigin", FixtureUrl)
        }
        function test_screenConsent_data() {
            return [{tag:"embedded", windowed:false}, {tag:"detached", windowed:true}]
        }
        function test_screenConsent(data) {
            const desk = data.windowed ? detachedPage("/first", false) : null
            const page = desk ? desk.page : webPage("/first")
            const first = desk ? desk.sessionId : Sessions.activeId
            const shell = desk ? desk.contentItem : host()
            const notice = findChild(shell, "feriaScreenAccessNotice")
            const action = findChild(shell, "feriaScreenAccessAction")
            verify(!!notice && !notice.visible)
            armSharing(page, desk)
            syntheticShare(page, desk)
            tryCompare(notice, "visible", true)
            verify(notice.text.includes(FixtureUrl))
            compare(action.text, "Close tab")
            if (!desk) shot("screen-grant")
            // A change within the same page cannot clear a grant.
            js(page, "location.hash = 'one'")
            tryVerify(() => String(page.url).endsWith("#one"))
            compare(page.screenAccessOrigin, FixtureUrl)
            const other = desk ? windowTab(desk, "/different").browser : webPage("/different")
            verify(!other.settings.screenCaptureEnabled)
            verify(!page.freezeEligible && !page.canUnload)
            tryCompare(action, "text", "Show tab")
            verify(notice.visible)
            waitForRendering(shell)
            if (!desk) shot("screen-background")
            mouseClick(action)
            tryVerify(() => (desk ? desk.page : deck.activeBrowser) === page)
            tryCompare(action, "text", "Close tab")
            waitForRendering(shell)
            mouseClick(action)
            tryVerify(() => !deck.entries[first], 15000)
            tryVerify(() => (desk ? desk.page : deck.activeBrowser) === other)
            tryCompare(notice, "visible", false)
        }
        function test_screenConsentExpiry() {
            const view = webPage("/first")
            const gate = view.browserRequests.screenAccess
            armSharing(view, null)
            const action = findChild(host(), "feriaScreenAccessAction")
            waitForRendering(view)
            mouseClick(action)
            tryCompare(view.settings, "screenCaptureEnabled", false)
            armSharing(view, null)
            const id = Sessions.activeId
            const other = webPage("/other")
            tryCompare(view.settings, "screenCaptureEnabled", false)
            verify(deck.activate(id))
            tryVerify(() => view.visible && deck.activeBrowser === view)
            verify(!gate.armed)
            armSharing(view, null)
            syntheticShare(view, null)
            view.reload()
            tryVerify(() => !view.screenAccessOrigin && view.documentReady && !view.loading, 15000)
            verify(!gate.armed)
            verify(!view.settings.screenCaptureEnabled)
            const temporary = webPage("/first", true)
            verify(!temporary.browserRequests.screenAccess.enableOnce())
            verify(!temporary.settings.screenCaptureEnabled)
            const service = open("/other")
            verify(!deck.activeBrowser.browserRequests.screenAccess.enableOnce())
            verify(!deck.activeBrowser.settings.screenCaptureEnabled)
        }
        function test_websiteDefaults() {
            const page = webPage("/defaults")
            keyClick(Qt.Key_Comma, Qt.ControlModifier)
            tryCompare(menu(), "opened", true)
            const input = tool("feriaFindSetting")
            const list = tool("feriaBrowserPreferences")
            input.text = "website defaults"
            tryVerify(() => list.results.length === 1 && list.results[0].title === "Website defaults")
            waitForRendering(stage)
            verify(!findChild(menu().contentItem, "feriaDefault_allowMultipleDownloads"))
            for (const key of ["dark", "pauseAutoplay", "blockPopups", "noImages",
                               "noScripts", "hideLocalIPs", "noCanvasRead", "noPdf"]) {
                const button = tool("feriaDefault_" + key)
                verify(!button.checked, key)
                button.forceActiveFocus()
                waitForRendering(stage)
                keyClick(Qt.Key_Space)
                tryVerify(() => FeriaAccount.browserPreferences[key] === true)
            }
            shot("website-defaults")
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(input, "activeFocus", true)
            input.text = "disable javascript"
            keyClick(Qt.Key_Return)
            tryCompare(tool("feriaDefault_noScripts"), "activeFocus", true)
            menu().close()
            verify(FeriaAccount.setBrowserPreference("stillImages", true))
            verify(page.settings.forceDarkMode && !page.settings.autoLoadImages
                   && page.settings.playbackRequiresUserGesture && !page.settings.pdfViewerEnabled
                   && !page.settings.javascriptEnabled && !page.settings.javascriptCanOpenWindows
                   && page.settings.webRTCPublicInterfacesOnly && !page.settings.readingFromCanvasEnabled)
            verify(!page.browserRequests.screenAccess.available)
            const panel = privacy()
            panel.showSite()
            tryCompare(panel, "opened", true)
            function flip(key) {
                const button = findChild(panel.contentItem, "feriaSite_" + key)
                verify(button.checked)
                button.forceActiveFocus()
                waitForRendering(stage)
                keyClick(Qt.Key_Space)
                tryCompare(button, "checked", false)
                verify(page.siteOptions[key] === false)
            }
            flip("noImages")
            flip("noAnimation")
            flip("noScripts")
            shot("website-exceptions")
            verify(page.settings.autoLoadImages && page.settings.javascriptEnabled)
            compare(page.settings.imageAnimationPolicy, WebEngineSettings.ImageAnimationPolicy.Allow)
            const inherit = findChild(panel.contentItem, "feriaInherit_noAnimation")
            verify(inherit.visible)
            mouseClick(inherit)
            tryCompare(page.settings, "imageAnimationPolicy", WebEngineSettings.ImageAnimationPolicy.Disallow)
            verify(!("noAnimation" in page.siteOptions))
            verify(page.settings.autoLoadImages && page.settings.javascriptEnabled)
            tryCompare(findChild(panel.contentItem, "feriaSite_noAnimation"), "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            menu().openSection("settings")
            tryCompare(menu(), "opened", true)
            const manage = tool("feriaManageSites")
            manage.forceActiveFocus()
            tryCompare(manage, "activeFocus", true)
            waitForRendering(stage)
            keyClick(Qt.Key_Space)
            tryCompare(menu(), "section", "sites")
            const search = tool("feriaSiteSettingsSearch")
            const sites = tool("feriaSiteSettingsList")
            search.text = "javascript allowed"
            tryCompare(sites, "count", 1)
            search.text = "images allowed"
            tryCompare(sites, "count", 1)
            menu().close()
            const temporary = webPage("/site-rules", true)
            tryCompare(temporary, "title", "No script")
            verify(!temporary.settings.autoLoadImages && !temporary.settings.javascriptEnabled)
            verify(temporary.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {noImages:false}))
            verify(temporary.settings.autoLoadImages)
            compare(FeriaAccount.browserSites[FixtureUrl].noScripts, false)
            verify(deck.closePage(Sessions.activeId))
            tryVerify(() => !deck.privateProfile, 15000)
            verify(!webPage("/site-rules", true).settings.autoLoadImages)
        }
        function test_displaySpaces_data() {
            return [{tag:"regular", temporary:false}, {tag:"private", temporary:true}]
        }
        function test_displaySpaces(data) {
            const path = "/a%20walk?place=new%20town#section%202"
            const page = webPage(path, data.temporary)
            const generation = FeriaAccount.browserGeneration
            compare(page.siteOrigin, FixtureUrl)
            compare(js(page, "location.href"), FixtureUrl + path)
            compare(FeriaAccount.browserOrigin(Sessions.get(Sessions.activeId).target.url), FixtureUrl)
            verify(page.changeSite(FixtureUrl, generation, {zoom:1.25, noScripts:true}))
            tryCompare(page, "zoomFactor", 1.25)
            compare(page.settings.javascriptEnabled, false)
            compare(!!FeriaAccount.browserSites[FixtureUrl]?.noScripts, !data.temporary)
            const dialog = sharePanel()
            verify(!dialog.begin(FixtureUrl + "/a walk?token=secret", ""))
            verify(!dialog.begin(FixtureUrl + "/a walk?bad=%ZZ", ""))
            verify(dialog.begin(String(page.url), ""))
            tryCompare(dialog, "opened", true)
            compare(dialog.destination, FixtureUrl + path)
            dialog.close()
            tryCompare(dialog, "visible", false)
            const other = FixtureUrl.replace("127.0.0.1", "localhost")
            function loadRules(origin, title) {
                const previous = page.navigationGeneration
                page.url = origin + "/site-rules#section%202"
                tryVerify(() => page.navigationGeneration > previous && !page.loading && page.documentReady
                    && !page.replacementLoadPending && page.siteOrigin === origin, 15000)
                tryCompare(page, "title", title)
            }
            loadRules(other, "Script ran external")
            loadRules(FixtureUrl, "No script")
            tryCompare(page, "zoomFactor", 1.25)
            compare(page.settings.javascriptEnabled, false)
        }
        function test_websiteFrames_data() {
            return [{tag:"allowed"}, {tag:"blocked parent", parentBlocked:true},
                    {tag:"blocked child", childBlocked:true}]
        }
        function test_websiteFrames(data) {
            const frame = FixtureUrl.replace("127.0.0.1", "localhost")
            const generation = FeriaAccount.browserGeneration
            if (data.parentBlocked || data.childBlocked)
                verify(FeriaAccount.setBrowserSite(generation, data.parentBlocked ? FixtureUrl : frame,
                    {noImages:true, noScripts:true}))
            const routes = ["frame/name", "script/name", "image/name", "remote/ip"]
            const count = route => Fixture.plainRequestsFor("/plain-counter-rule-" + route)
            const before = routes.map(count)
            const page = webPage("/plain-counter-rule-parent")
            compare(page.title, "Embedded article")
            // Wait through an extra compositor frame for speculative requests.
            waitForRendering(page)
            const fetched = routes.map((route, i) => count(route) - before[i])
            compare(fetched, data.parentBlocked || data.childBlocked ? [1,0,0,0] : [1,1,1,1])
        }
        function test_websiteRulesOnLoad_data() {
            return [{tag:"block by default", block:true}, {tag:"allow by default", block:false}]
        }
        function test_websiteRulesOnLoad(data) {
            const other = FixtureUrl.replace("127.0.0.1", "localhost")
            const requests = ["/plain-counter-rule-image", "/plain-counter-rule-script"]
            const crossSite = "/plain-counter-rule-remote"
            const expected = {}
            for (const request of requests.concat(crossSite))
                for (const host of ["/ip", "/name"])
                    expected[request + host] = Fixture.plainRequestsFor(request + host)
            verify(FeriaAccount.setBrowserPreference("noScripts", data.block))
            verify(FeriaAccount.setBrowserPreference("noImages", data.block))
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl,
                                                {noScripts:!data.block, noImages:!data.block}))
            const page = webPage("/site-rules")
            let generation = -1
            function check(origin, allow) {
                tryVerify(() => page.navigationGeneration > generation && !page.loading && !page.replacementLoadPending
                    && page.documentReady && String(page.url) === origin + "/site-rules", 15000)
                generation = page.navigationGeneration
                compare(page.requestedOrigin, "")
                compare(page.settings.javascriptEnabled, allow)
                compare(page.settings.autoLoadImages, allow)
                // Observe what Chromium actually ran and requested during
                // parsing, independent of the settings after load.
                tryCompare(page, "title", allow ? "Script ran external" : "No script", 5000, origin)
                if (allow) {
                    ++expected[crossSite + (origin === FixtureUrl ? "/name" : "/ip")]
                    for (const request of requests)
                        ++expected[request + (origin === FixtureUrl ? "/ip" : "/name")]
                }
                for (const key in expected)
                    compare(Fixture.plainRequestsFor(key), expected[key], key + " loading " + origin)
            }
            check(FixtureUrl, data.block)
            page.url = other + "/site-rules"
            check(other, !data.block)
            page.url = other + "/rules-to-ip"
            check(FixtureUrl, data.block)
            page.url = FixtureUrl + "/rules-to-localhost"
            check(other, !data.block)
            // A terminal load event can precede the new renderer's first
            // compositor frame. Prove which page will receive the click.
            const preview = findChild(page, "feriaLinkStatus")
            function clickLinkTo(target) {
                waitForRendering(page)
                const destination = target + "/site-rules"
                tryVerify(() => {
                    if (preview.destination === destination) return true
                    mouseMove(page, 320, 95)
                    mouseMove(page, 135, 95, 70)
                    return preview.destination === destination
                }, 8000, destination)
                mouseClick(page, 135, 95)
            }
            clickLinkTo(FixtureUrl)
            check(FixtureUrl, data.block)
            clickLinkTo(other)
            check(other, !data.block)
        }
        function test_siteSettingsAndPrivateBoundary() {
            const a = open("/site-a")
            const regular = deck.activeBrowser
            const dialog = privacy()
            compare(regular.siteOrigin, FixtureUrl)
            verify(regular.settings.javascriptEnabled)
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            waitForRendering(stage)
            const noScripts = findChild(dialog.contentItem, "feriaSite_noScripts")
            verify(noScripts && noScripts.visible)
            mouseClick(noScripts)
            tryCompare(regular.settings, "javascriptEnabled", false)
            verify(FeriaAccount.browserSites[FixtureUrl].noScripts)
            regular.zoomFactor = 1.25
            tryCompare(regular, "zoomFactor", 1.25)
            waitForRendering(stage)
            const remember = findChild(dialog.contentItem, "feriaRememberZoom")
            remember.forceActiveFocus()
            waitForRendering(stage)
            mouseClick(remember)
            compare(FeriaAccount.browserSites[FixtureUrl].zoom, 1.25)
            wait(140)
            shot("site-settings")
            const before = regular.navigationGeneration
            mouseClick(findChild(dialog.contentItem, "feriaPrivacyApply"))
            tryCompare(dialog, "visible", false)
            tryVerify(() => regular.documentReady && regular.navigationGeneration > before, 20000)
            verify(!regular.settings.javascriptEnabled)
            const b = open("/same-site")
            const second = deck.activeBrowser
            verify(!second.settings.javascriptEnabled)
            tryCompare(second, "zoomFactor", 1.25)
            const p = open("/secret", true)
            const temporary = deck.activeBrowser
            verify(temporary.settings.javascriptEnabled)
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            waitForRendering(stage)
            mouseClick(findChild(dialog.contentItem, "feriaSite_noImages"))
            tryCompare(temporary.settings, "autoLoadImages", false)
            verify(!FeriaAccount.browserSites[FixtureUrl].noImages)
            verify(regular.settings.autoLoadImages)
            dialog.close()
            verify(deck.closePage(p))
            tryVerify(() => !deck.privateProfile, 15000)
            verify(deck.activate(a))
            tryCompare(world, "hostSessionId", a)
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            mouseClick(findChild(dialog.contentItem, "feriaBrowserResetPermissions"))
            tryCompare(regular.settings, "javascriptEnabled", true)
            tryCompare(second, "zoomFactor", 1)
            compare(FeriaAccount.browserSites[FixtureUrl], undefined)
            dialog.close()
        }
        function askForDownload(page) {
            // Following a link can retire the page callback. Observe the
            // engine request and its result in Downloads instead.
            verify(page.evaluateJavaScript("document.querySelector('a[href=\"/download\"]').click()"))
        }
        function test_downloadReview_data() {
            const rows = [{tag: "retry", native: false}]
            if (Qt.platform.os === "windows") rows.push({tag: "picker", native: true})
            return rows
        }
        function test_downloadReview(data) {
            const page = webPage("/review-page")
            const source = Sessions.activeId
            const owner = deck.downloads
            const policy = owner.policy
            const requests = page.browserRequests
            const prompt = findChild(requests, "feriaBrowserPermissionDialog")
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            const file = Fixture.downloadRoot + "/review-notice.docm"
            let choices = 0
            page.profile.downloadPath = Fixture.downloadRoot
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {allowMultipleDownloads:true}))
            verify(!FeriaAccount.browserPreferences.askDownloadLocation)
            // The server sends plain text with a macro document extension.
            // Never open an OS dialog or a downloaded file in this test.
            owner.policy = {
                downloadReview: function(name, type, url) {
                    const info = policy.downloadReview(name, type, url)
                    return Object.assign({}, info, {nativePicker: data.native})
                },
                chooseDownloadTarget: function(view, directory, name, url, type) {
                    if (data.native && view === page && name.startsWith("review-notice")
                            && policy.downloadReview(name, type, url).review) ++choices
                    if (choices === 2) return {directory:Fixture.downloadRoot, name:"review-copy.docm"}
                    return {}
                },
                availableDownloadName: function(directory, name, active, explicit) {
                    return policy.availableDownloadName(directory, name, active, explicit)
                },
                canOpenDownload: function(path) { return policy.canOpenDownload(path) }
            }
            function choose(other) {
                const path = other ? "/review-file?other" : "/review-file"
                verify(js(page, "document.body.innerHTML='<a download href=\"" + path
                    + "\" style=\"display:block;position:fixed;inset:0\">Review</a>'; true"))
                waitForRendering(page)
                mouseClick(page, 155, 110)
            }
            function respond(accept) {
                tryCompare(prompt, "opened", true, 10000)
                const allow = findChild(prompt.contentItem, "feriaRequestAccept")
                const cancel = findChild(prompt.contentItem, "feriaRequestCancel")
                tryCompare(cancel, "activeFocus", true)
                const warning = findChild(prompt.contentItem, "feriaRequestMessage")
                // On the first layout the text can still be one line high.
                // The affirmative action stays disabled until it all fits.
                tryCompare(warning, "truncated", false)
                verify(warning.text.includes("review-notice.docm")
                       && warning.text.includes(FixtureUrl) && !warning.text.includes("?other"))
                verify(allow.enabled && allow.text === "Allow once")
                compare(owner.items.length, 0)
                compare(FeriaAccount.browserDownloadHistory.length, 0)
                verify(!Fixture.downloadedContent(file)?.byteLength)
                compare(policy.availableDownloadName(Fixture.downloadRoot, "review-notice.docm", [], false),
                        "review-notice.docm")
                if (!accept) shot("review-download")
                mouseClick(accept ? allow : cancel)
                tryCompare(prompt, "visible", false)
                compare(!!requests.downloadPermit, accept)
            }
            try {
                choose(false)
                if (data.native) {
                    tryVerify(() => choices === 1, 10000)
                    verify(!prompt.opened && !owner.items.length)
                    compare(FeriaAccount.browserDownloadHistory.length, 0)
                } else {
                    respond(false)
                    choose(false)
                    respond(true)
                    webPage("/different-tab")
                    tryCompare(requests, "downloadPermit", null)
                    verify(deck.activate(source))
                    tryCompare(deck, "activeBrowser", page)
                    choose(true)
                    respond(true)
                    // The same name and origin with a different URL still needs approval.
                    choose(false)
                    respond(true)
                    verify(!page.downloadAvailable)
                    verify(page.evaluateJavaScript("document.querySelector('a').click()"))
                    tryVerify(() => owner.panelStatus.includes("visible tab"), 10000)
                    verify(!owner.items.length)
                    panel.close()
                    tryCompare(panel, "visible", false)
                }
                choose(false)
                tryVerify(() => owner.items.length === 1 && owner.items[0].persisted, 15000)
                const path = owner.items[0].path
                verify(path.endsWith(data.native ? "review-copy.docm" : "review-notice.docm"))
                verify(!policy.canOpenDownload(path))
                compare(new Uint8Array(Fixture.downloadedContent(path)).length, 35)
                compare(FeriaAccount.browserDownloadHistory.length, 1)
                compare(requests.downloadPermit, null)
                compare(choices, data.native ? 2 : 0)
            } finally {
                owner.policy = Qt.binding(() => deck.policy)
                page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {})
            }
        }
        function test_downloadBatch() {
            const page = webPage("/batch")
            const owner = deck.downloads
            page.profile.downloadPath = Fixture.downloadRoot
            const source = Sessions.activeId
            const copy = JSON.stringify(page.documentResponse)
            verify(page.documentResponse.type)
            compare(js(page, "window.sessionMarker=31"), 31)
            function checkRetainedPage() {
                compare(Sessions.activeId, source)
                compare(Sessions.get(source).target.url, FixtureUrl + "/batch")
                compare(host().currentUrl, FixtureUrl + "/batch")
                verify(host().loadSucceeded && !host().errorText)
                verify(deck.entries[source].mainLoadSucceeded)
                verify(page.documentReady && !page.replacementLoadPending)
                compare(JSON.stringify(page.documentResponse), copy)
                compare(js(page, "window.sessionMarker"), 31)
                verify(!FeriaAccount.browserHistory.some(row => row.url.endsWith("/download")))
            }
            // A DOM click does not grant a fresh download.
            askForDownload(page)
            tryVerify(() => owner.items.length === 1 && owner.items[0].persisted, 20000)
            checkRetainedPage()
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            tryCompare(panel, "opened", true)
            askForDownload(page)
            tryVerify(() => owner.panelStatus.includes("Extra download blocked"), 10000)
            checkRetainedPage()
            compare(owner.items.length, 1)
            compare(FeriaAccount.browserDownloadHistory.length, 1)
            panel.close()
            tryCompare(panel, "visible", false)
            waitForRendering(page)
            mouseClick(page, 290, 220)
            tryVerify(() => owner.items.length === 2 && owner.items[1].persisted, 20000)
            tryCompare(panel, "opened", true)
            panel.close()
            tryCompare(panel, "visible", false)
            page.forceActiveFocus()
            compare(js(page, "document.querySelector('a[href=\"/download\"]').focus();true"), true)
            keyClick(Qt.Key_Return)
            tryVerify(() => owner.items.length === 3 && owner.items[2].persisted, 20000)
            tryCompare(panel, "opened", true)
            panel.close()
            tryCompare(panel, "visible", false)
            verify(!page.downloadAvailable)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            const allow = findChild(dialog.contentItem, "feriaSite_allowMultipleDownloads")
            verify(allow && !allow.checked)
            allow.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryVerify(() => !!FeriaAccount.browserSites[FixtureUrl]?.allowMultipleDownloads)
            dialog.close()
            tryCompare(dialog, "visible", false)
            askForDownload(page)
            tryVerify(() => owner.items.length === 4 && owner.items[3].persisted, 20000)
            tryCompare(panel, "opened", true)
            panel.close()
            tryCompare(panel, "visible", false)
            const other = webPage("/another-document")
            verify(other.siteOptions.allowMultipleDownloads)
            const secret = webPage("/private", true)
            verify(!secret.siteOptions.allowMultipleDownloads)
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {}))
            verify(!other.siteOptions.allowMultipleDownloads)
        }
        function test_downloadFromAddress() {
            const page = webPage("/first")
            const owner = deck.downloads
            page.profile.downloadPath = Fixture.downloadRoot
            askForDownload(page)
            tryVerify(() => owner.items.length === 1 && owner.items[0].completed, 15000)
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            panel.close()
            tryCompare(panel, "visible", false)
            verify(!page.downloadAvailable)
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(address(), "activeFocus", true)
            address().text = FixtureUrl + "/download"
            keyClick(Qt.Key_Return)
            tryVerify(() => owner.items.length === 2 && owner.items[1].completed, 15000)
            verify(page.documentReady && !page.loading)
            compare(String(page.url), FixtureUrl + "/first")
            compare(host().currentUrl, FixtureUrl + "/first")
            compare(Sessions.get(Sessions.activeId).target.url, FixtureUrl + "/first")
        }
        function test_downloadRates() {
            const first = webPage("/transfer-1")
            const owner = deck.downloads
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            for (let i = 1; i <= 2; ++i) {
                const page = i === 1 ? first : webPage("/transfer-2")
                page.profile.downloadPath = Fixture.downloadRoot
                verify(page.evaluateJavaScript("const file=document.createElement('a'); file.href='/stream-download'; file.click()"))
                tryVerify(() => owner.items.length === i && owner.items[i - 1].received > 0, 15000)
                tryCompare(panel, "opened", true)
                if (i === 1) {
                    panel.close()
                    tryCompare(panel, "visible", false)
                    verify(!owner.items[0].sampling)
                }
            }
            tryCompare(owner, "pausedCount", 0)
            compare(owner.transfers.length, 2)
            verify(owner.items[0].path !== owner.items[1].path)
            tryVerify(() => owner.items.every(item => item.speed > 0 && item.estimate.includes("left")), 10000)
            const status = findChild(panel.contentItem, "feriaDownloadStatus_0")
            tryVerify(() => status.text.includes("/s") && status.text.includes("left"))
            shot("download-rates")
            mouseClick(findChild(panel.contentItem, "feriaPauseDownloads"))
            tryCompare(owner, "pausedCount", 2)
            verify(owner.items.every(item => item.paused && !item.sampling && !item.estimate))
            tryVerify(() => status.text.startsWith("Paused") && !status.text.includes("/s"))
            mouseClick(findChild(panel.contentItem, "feriaResumeDownloads"))
            tryCompare(owner, "pausedCount", 0)
            tryVerify(() => owner.items.every(item => item.sampling && item.speed > 0), 10000)
            for (const item of owner.items) item.cancel()
            tryVerify(() => owner.items.every(item => item.finished && !item.estimate))
            tryVerify(() => !Fixture.streamingDownloads(), 10000)
            compare(FeriaAccount.browserDownloadHistory.length, 0)
        }
        function test_matchingDownloadNames() {
            function begin(kind, privateMode) {
                const page = webPage("/page-" + kind, privateMode)
                const owner = deck.downloadsFor(null)
                page.profile.downloadPath = Fixture.downloadRoot
                verify(page.evaluateJavaScript("const a=document.createElement('a'); a.href='/matching-" + kind + "'; a.click()"))
                tryVerify(() => owner.items.length === 1 && owner.items[0].received > 0, 15000)
                owner.panelOpen = false
                return owner.items[0]
            }
            const regular = begin("regular", false)
            const temporary = begin("private", true)
            compare(regular.name, "matching.txt")
            verify(!regular.finished && !temporary.finished)
            Fixture.releaseMatchingDownloads()
            tryVerify(() => regular.completed && temporary.completed, 15000)
            verify(regular.path !== temporary.path)
            compare(temporary.name, "matching (1).txt")
            function checkFile(item, byte) {
                const contents = new Uint8Array(Fixture.downloadedContent(item.path))
                compare(contents.length, 4096)
                verify(contents.every(value => value === byte.charCodeAt(0)))
            }
            checkFile(regular, "R")
            checkFile(temporary, "P")
            tryVerify(() => FeriaAccount.browserDownloadHistory.length === 1)
            compare(FeriaAccount.browserDownloadHistory[0].path, regular.path)
            compare(deck.activeDownloadPaths().length, 0)
        }
        function test_privateTransferStopsWithProfile() {
            webPage("/regular")
            const page = webPage("/private-transfer", true)
            const owner = deck.downloadsFor(null)
            const id = Sessions.activeId
            page.profile.downloadPath = Fixture.downloadRoot
            verify(page.evaluateJavaScript("const file = document.createElement('a'); file.href='/stream-download'; file.click()"))
            tryVerify(() => owner.items.length && owner.items[0].received > 0, 15000)
            compare(Fixture.streamingDownloads(), 1)
            verify(!owner.items[0].finished)
            owner.panelOpen = false
            verify(deck.closePage(id))
            tryVerify(() => !deck.privateProfile, 15000)
            tryVerify(() => Fixture.streamingDownloads() === 0, 10000)
            compare(owner.items.length, 0)
            compare(FeriaAccount.browserDownloadHistory.length, 0)
        }
        function test_privateWindowDownload() {
            const desk = detachedPage("/window-download", true)
            const page = desk.page
            const owner = deck.downloadsFor(desk)
            page.profile.downloadPath = Fixture.downloadRoot
            waitForRendering(page)
            mouseClick(page, 290, 220)
            tryVerify(() => owner.items.length === 1 && owner.items[0].completed, 20000)
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            tryCompare(panel, "opened", true)
            compare(owner.windowHost, desk)
            compare(panel.contentItem.Window.window, desk)
            verify(owner.items[0].privateDownload)
            verify(!deck.downloads.items.length)
            verify(!FeriaAccount.browserDownloadHistory.length)
            askForDownload(page)
            tryVerify(() => owner.panelStatus.includes("Extra download blocked"), 10000)
            compare(owner.items.length, 1)
            closeWindowPanel(desk, panel)
            verify(page.changeSite(FixtureUrl, FeriaAccount.browserGeneration, {allowMultipleDownloads:true}))
            askForDownload(page)
            tryVerify(() => owner.items.length === 2 && owner.items[1].completed, 20000)
            compare(FeriaAccount.browserSites[FixtureUrl], undefined)
            verify(!FeriaAccount.browserDownloadHistory.length)
        }
        function test_downloadToChosenDestination() {
            if (Qt.platform.os !== "windows") skip("Windows destination picker")
            open("/download-choice")
            const owner = deck.downloads
            const page = deck.activeBrowser
            const filename = "selected-" + Date.now() + ".txt"
            const file = Fixture.downloadRoot + "/" + filename
            let requests = 0
            const policy = owner.policy
            try {
                // Replace only the OS choice. The request, file, download
                // profile and recorded history below are real WebEngine I/O.
                owner.policy = {
                    chooseDownloadTarget: function(view, directory, name, source) {
                        if (view === page && String(source) === FixtureUrl + "/download") ++requests
                        return {directory:Fixture.downloadRoot, name:filename}
                    },
                    canOpenDownload: function(path) { return policy.canOpenDownload(path) }
                }
                verify(FeriaAccount.setBrowserPreference("askDownloadLocation", true))
                mouseClick(page, 290, 220)
                tryVerify(() => owner.items.length === 1 && owner.items[0].persisted, 20000)
                compare(requests, 1)
                compare(FeriaAccount.browserDownloadHistory[0].fileName, filename)
                compare(owner.items[0].path.replace(/\\/g, "/"), file.replace(/\\/g, "/"))
                verify(new Uint8Array(Fixture.downloadedContent(file)).length > 0)
            } finally {
                owner.policy = Qt.binding(() => deck.policy)
                owner.panelOpen = false
                FeriaAccount.setBrowserPreference("askDownloadLocation", false)
            }
        }
        function test_downloadSearchAndForget() {
            const a = open("/downloads")
            const owner = deck.downloads
            const browser = deck.activeBrowser
            browser.profile.downloadPath = Fixture.downloadRoot
            mouseClick(browser, 290, 220)
            tryVerify(() => owner.items.length === 1 && owner.items[0].completed, 20000)
            const entry = owner.items[0]
            const path = entry.path
            const size = new Uint8Array(Fixture.downloadedContent(path)).length
            verify(size > 0)
            tryCompare(entry, "persisted", true, 10000)
            compare(FeriaAccount.browserDownloadHistory.length, 1)
            const panel = findChild(owner, "feriaBrowserDownloadsPanel")
            tryCompare(panel, "opened", true)
            const list = findChild(panel.contentItem, "feriaDownloadList")
            tryCompare(list, "count", 1)
            wait(140)
            shot("downloads")
            compare(owner.expanded, false)
            mouseClick(findChild(panel.contentItem, "feriaShowAllDownloads"))
            tryCompare(owner, "expanded", true)
            tryCompare(panel, "width", stage.width)
            tryCompare(panel, "height", stage.height)
            const filters = findChild(panel.contentItem, "feriaDownloadFilters")
            waitForRendering(stage)
            tryCompare(filters, "count", 7)
            shot("download-centre")
            mouseClick(filters.itemAt(3))
            compare(owner.category, "Books")
            tryCompare(list, "count", 0)
            mouseClick(filters.itemAt(6))
            compare(owner.category, "Other")
            tryCompare(list, "count", 1)
            const search = findChild(panel.contentItem, "feriaDownloadSearch")
            search.forceActiveFocus()
            keyClick(Qt.Key_Q)
            keyClick(Qt.Key_Q)
            tryCompare(list, "count", 0)
            keyClick(Qt.Key_A, Qt.ControlModifier)
            keyClick(Qt.Key_Backspace)
            tryCompare(list, "count", 1)
            mouseClick(findChild(panel.contentItem, "feriaUnfinishedDownloads"))
            tryCompare(list, "count", 0)
            const secret = open("/downloads-private", true)
            tryCompare(panel, "visible", false)
            compare(owner.foreground, false)
            verify(deck.activate(a))
            tryCompare(owner, "foreground", true)
            keyClick(Qt.Key_J, Qt.ControlModifier)
            tryCompare(panel, "opened", true)
            verify(owner.expanded)
            compare(owner.category, "All")
            tryCompare(list, "count", 1)
            tryVerify(() => list.itemAtIndex(0) !== null)
            waitForRendering(stage)
            mouseClick(findChild(list.itemAtIndex(0), "feriaRemoveDownload_0"))
            tryCompare(list, "count", 0)
            compare(FeriaAccount.browserDownloadHistory.length, 0)
            compare(owner.items.length, 0)
            compare(new Uint8Array(Fixture.downloadedContent(path)).length, size)
            owner.panelOpen = false
        }
        function test_printPreviewAndPageSetup() {
            open("/print")
            const page = deck.activeBrowser
            const requests = page.browserRequests
            const path = Fixture.downloadRoot + "/layout.pdf"
            const file = deck.downloads.fileUrl(path)
            const before = page.settings.printElementBackgrounds
            keyClick(Qt.Key_P, Qt.ControlModifier)
            tryVerify(() => requests.printPanel && requests.printPanel.opened)
            tryVerify(() => !!requests.printDocument || !!requests.printError, 20000)
            compare(requests.printError, "")
            const panel = requests.printPanel
            const sheet = findChild(panel.contentItem, "feriaPrintSheet")
            tryVerify(() => sheet.sourceSize.width > 0, 10000)
            verify(sheet.width > 600)
            waitForRendering(stage)
            shot("print-portrait")
            const noGraphics = grabImage(sheet)
            verify(noGraphics.red(noGraphics.width >> 1, noGraphics.height >> 1) > 230)
            verify(sheet.sourceSize.height > sheet.sourceSize.width)
            verify(panel.pageCount >= 2)
            verify(panel.document.acceptsPages(""))
            verify(panel.document.acceptsPages("1-2"))
            verify(!panel.document.acceptsPages("1-"))
            verify(!panel.document.acceptsPages("2-1"))
            verify(!panel.document.acceptsPages("0"))
            verify(!panel.document.acceptsPages("1, 5000"))
            verify(!panel.document.print("no such device", "1", 1, false))
            const stray = deck.runtime.admitWork(page, "script")
            verify(stray > 0)
            compare(FeriaBrowserPolicy.createPrintDocument(page, stray, new Uint8Array(0).buffer), null)
            deck.runtime.releaseWork(stray)
            waitForRendering(stage)
            mouseClick(findChild(panel.contentItem, "feriaPrintNext"))
            tryCompare(panel, "page", 2)
            const layout = findChild(panel.contentItem, "feriaPrintLayout")
            layout.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryCompare(layout, "currentIndex", 1)
            tryVerify(() => !panel.waiting && sheet.sourceSize.height > 0
                    && sheet.sourceSize.height < sheet.sourceSize.width, 20000)
            mouseClick(findChild(panel.contentItem, "feriaPrintGraphics"))
            tryVerify(() => !panel.waiting && !!panel.document && sheet.sourceSize.width > 0, 20000)
            compare(page.settings.printElementBackgrounds, before)
            verify(panel.canSubmit && !panel.usePrinter)
            mouseClick(findChild(panel.contentItem, "feriaPrintPrevious"))
            tryCompare(panel, "page", 1)
            shot("print-preview")
            const withGraphics = grabImage(sheet)
            verify(withGraphics.red(withGraphics.width >> 1, withGraphics.height >> 1) < 70)
            resize(760, 540)
            tryVerify(() => sheet.width >= 350)
            shot("print-compact")
            verify(!requests.savePrint(file + ".exe"))
            verify(!requests.savePrint("https://example.org/report.pdf"))
            verify(requests.savePrint(file))
            tryCompare(requests, "printPromptPending", false)
            const pdf = new Uint8Array(Fixture.downloadedContent(path))
            verify(pdf.length > 500)
            compare(String.fromCharCode(pdf[0], pdf[1], pdf[2], pdf[3]), "%PDF")
        }
        function test_closingDuringPdfGeneration() {
            open("/print-close", true)
            const page = deck.activeBrowser
            const before = page.pendingJavaScript
            let delivered = false
            verify(page.renderPdf(() => { delivered = true }, WebEngineView.A4, WebEngineView.Portrait))
            compare(page.pendingJavaScript, before + 1)
            deck.startQuiescence(false)
            tryCompare(deck, "quiescing", false, 20000)
            verify(!delivered)
        }
        function test_cancelPreviewOnNavigation() {
            open("/original", true)
            const page = deck.activeBrowser
            const requests = page.browserRequests
            const path = Fixture.downloadRoot + "/stale-print.pdf"
            const file = encodeURI("file:///" + path)
            requests.printPage()
            tryVerify(() => !!requests.printDocument, 20000)
            const document = requests.printDocument
            const work = requests.printTicket.work
            verify(deck.runtime.workValid(work))
            page.url = FixtureUrl + "/replacement"
            tryVerify(() => !requests.printPromptPending && !requests.printDocument)
            verify(!deck.runtime.workValid(work))
            verify(!requests.savePrint(file))
            if (document) verify(!document.savePdf(file))
            verify(!Fixture.downloadedContent(path)?.byteLength)
            tryVerify(() => requests.archiveDocumentCurrent() && String(page.url) === FixtureUrl + "/replacement", 20000)
            requests.printPage()
            tryVerify(() => !!requests.printPanel && requests.printPanel.opened)
            requests.printPanel.close()
            tryCompare(requests, "printPromptPending", false)
            verify(!requests.printDocument && !requests.rendering)
        }
        function offlinePanel() {
            keyClick(Qt.Key_O, Qt.ControlModifier)
            const panel = findChild(host(), "feriaLocalDocument")
            tryCompare(panel, "opened", true)
            waitForRendering(stage)
            return panel
        }
        function offlineDocument(panel, file) {
            verify(panel.readFile(file), panel.notice)
            tryVerify(() => panel.view && panel.view.documentReady && !panel.view.loading, 15000, panel.notice)
            verify(panel.view.profile.offTheRecord)
            verify(!panel.view.settings.javascriptEnabled)
            verify(!panel.view.settings.localContentCanAccessRemoteUrls)
            verify(!panel.view.settings.localContentCanAccessFileUrls)
            verify(!panel.view.settings.dnsPrefetchEnabled)
            waitForRendering(panel.view)
            return panel.view
        }
        function test_browserAccessibilityPanes() {
            // Keep the catalogue and the live browser in distinct panes.
            // None of the pane labels should take keyboard focus.
            function pane(item, label) {
                verify(!!item)
                compare(item.Accessible.role, Accessible.Pane)
                compare(item.Accessible.name, label)
                verify(!item.Accessible.ignored)
                verify(!item.activeFocusOnTab)
            }
            const home = findChild(world, "home-focus-variant")
            pane(world, "Feria")
            pane(home, "Feria home")
            pane(host(), "Browser controls")
            pane(deck, "Web content")
            const page = webPage("/open-file")
            verify(!home.visible && host().visible && page.visible)
            verify(Fixture.accessibleChild(world, home))
            verify(Fixture.accessibleChild(world, host()))
            for (const name of ["feriaStartPage", "feriaServiceSidebar",
                                "feriaSiteSidebarSlot", "feriaBookmarksBar"]) {
                const region = findChild(host(), name)
                verify(!!region, name)
                verify(Fixture.accessibleChild(host(), region), name)
                verify(region.Accessible.name.length > 0, name)
            }
            const panel = offlinePanel()
            const entry = findChild(panel.contentItem, "feriaLocalPath")
            verify(entry.activeFocus && entry.Accessible.name.length > 0)
            panel.close()
            tryCompare(page, "activeFocus", true)
        }
        function test_openFileOffline() {
            const original = webPage("/open-file")
            const id = Sessions.activeId
            const views = FeriaBrowserPolicy.runtimeViewCount
            const profiles = FeriaBrowserPolicy.runtimeProfileCount
            const panel = offlinePanel()
            verify(original.pageTools.suspended)
            const field = findChild(panel.contentItem, "feriaLocalPath")
            compare(field.text, "")
            verify(field.activeFocus)
            verify(!panel.readFile("https://example.org/file.html"))
            verify(!panel.readFile("file://other.example/remote/other.html"))
            verify(!panel.readFile("file:///D:/fake.txt:other.txt"))
            verify(!panel.readFile(deck.downloads.fileUrl(Fixture.downloadRoot + "/missing.mht")))
            verify(!panel.readFile(Fixture.offlineExample("text") + "?route=bad"))
            verify(!panel.readFile(Fixture.offlineExample("text") + "#bad"))
            compare(FeriaBrowserPolicy.runtimeProfileCount, profiles)
            js(original, "document.cookie = 'viewer_test=yes; path=/'")
            const file = Fixture.offlineExample("html")
            verify(!FeriaBrowserPolicy.allowsNavigation(file))
            field.text = '"' + Fixture.downloadRoot + '/Notes #100%.html"'
            shot("local-open")
            keyClick(Qt.Key_Return)
            tryVerify(() => !!panel.view, 5000, panel.notice)
            const view = panel.view
            tryCompare(view, "documentReady", true, 18000)
            compare(view.title, "Offline edition")
            compare(String(view.url), String(file))
            verify(view.profile !== original.profile && view.profile.offTheRecord)
            compare(FeriaBrowserPolicy.runtimeViewCount, views + 1)
            compare(FeriaBrowserPolicy.runtimeProfileCount, profiles + 1)
            tryCompare(view, "loading", false)
            waitForRendering(view)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(view.tools, "findOpen", true)
            verify(!original.pageTools.findOpen)
            view.tools.search("comet", false)
            tryCompare(view.tools, "numberOfMatches", 1)
            view.tools.search("Another local file", false)
            tryCompare(view.tools, "hasResults", true)
            compare(view.tools.numberOfMatches, 0)
            shot("local-view")
            keyClick(Qt.Key_Escape)
            tryCompare(view.tools, "findOpen", false)
            verify(panel.visible)
            keyClick(Qt.Key_Plus, Qt.ControlModifier)
            tryVerify(() => view.zoomFactor > 1)
            compare(original.zoomFactor, 1)
            keyClick(Qt.Key_0, Qt.ControlModifier)
            tryCompare(view, "zoomFactor", 1)
            mouseClick(view, 52, 39)
            tryVerify(() => panel.notice.includes("blocked"))
            compare(String(view.url), String(file))
            compare(Fixture.plainRequestsFor("/plain-counter/offline-image"), 0)
            compare(Fixture.plainRequestsFor("/plain-counter/offline-frame"), 0)
            compare(Fixture.plainRequestsFor("/plain-counter/offline-link"), 0)
            verify(!FeriaAccount.browserHistory.some(row => row.url.startsWith("file:")))
            mouseClick(findChild(panel.contentItem, "feriaLocalClose"))
            tryCompare(panel, "visible", false)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", views)
            tryCompare(FeriaBrowserPolicy, "runtimeProfileCount", profiles)
            compare(Sessions.activeId, id)
            compare(deck.activeBrowser, original)
            verify(!original.pageTools.suspended)
            verify(js(original, "document.cookie.includes('viewer_test=yes')"))
            compare(field.text, "")
        }
        function test_offlinePrivateAndRetirement() {
            const page = webPage("/open-offline", true)
            resize(560, 480)
            const panel = offlinePanel()
            const text = offlineDocument(panel, Fixture.offlineExample("text"))
            verify(text.profile !== page.profile)
            text.tools.openFind()
            text.tools.search("quiet room", false)
            tryCompare(text.tools, "numberOfMatches", 1)
            text.tools.closeFind(true)
            waitForRendering(stage)
            mouseClick(findChild(panel.contentItem, "feriaLocalAnother"))
            tryCompare(panel, "view", null)
            const image = offlineDocument(panel, Fixture.offlineExample("image"))
            const center = image.mapToItem(stage, image.width / 2, image.height / 2)
            tryVerify(() => grabImage(stage).blue(Math.floor(center.x), Math.floor(center.y)) === 180, 7000)
            shot("local-image")
            deck.startQuiescence(false)
            tryCompare(deck, "quiescing", false, 18000)
            compare(FeriaBrowserPolicy.runtimeViewCount, 0)
            compare(FeriaBrowserPolicy.runtimeProfileCount, 0)
        }
        function test_offlineSavedPage() {
            const page = webPage("/saved-offline")
            const requests = page.browserRequests
            const file = deck.downloads.fileUrl(Fixture.downloadRoot + "/evening.mhtml")
            verify(requests.prepareArchive())
            verify(requests.finishArchive(file, 0))
            tryVerify(() => deck.downloads.items.some(row => row.completed && row.name === "evening.mhtml"), 20000)
            const downloads = findChild(deck.downloads, "feriaBrowserDownloadsPanel")
            tryCompare(downloads, "opened", true)
            waitForRendering(stage)
            const archive = findChild(downloads.contentItem, "feriaOpenArchive_0")
            verify(archive.visible && archive.enabled)
            mouseClick(archive)
            const panel = findChild(host(), "feriaLocalDocument")
            tryCompare(panel, "opened", true)
            tryVerify(() => panel.view && panel.view.documentReady && !panel.view.loading, 15000)
            const view = panel.view
            compare(String(view.url), String(file))
            verify(!view.settings.javascriptEnabled && view.profile.offTheRecord)
            view.tools.openFind()
            view.tools.search("Comet in Feria", false)
            tryCompare(view.tools, "numberOfMatches", 1)
            shot("local-archive")
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(panel, "visible", false)
        }
        function test_openLocalFromBrowserMenu() {
            const source = webPage("/file-menu")
            keyClick(Qt.Key_F, Qt.AltModifier)
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const button = tool("feriaBrowserOpenFile")
            shot("open-file-menu")
            mouseClick(button)
            const panel = findChild(host(), "feriaLocalDocument")
            tryCompare(panel, "opened", true)
            verify(!panel.readFile(Fixture.offlineExample("unreadable")))
            verify(panel.notice.includes("unreadable"))
            verify(!panel.view)
            verify(panel.readFile(Fixture.offlineExample("pdf")))
            const view = panel.view
            tryCompare(view, "documentReady", true)
            compare(view.pageCount, 1)
            view.tools.openFind()
            view.tools.search("Feria daily PDF", false)
            tryCompare(view.tools, "numberOfMatches", 1)
            view.tools.closeFind(true)
            resize(550, 440)
            waitForRendering(stage)
            shot("local-pdf-compact")
            keyClick(Qt.Key_O, Qt.ControlModifier)
            tryCompare(panel, "view", null)
            verify(!!offlineDocument(panel, Fixture.offlineExample("text")))
            panel.close()
            tryCompare(panel, "visible", false)
            compare(deck.activeBrowser, source)
        }
        function test_pdfChapters() {
            webPage("/offline-outline")
            const panel = offlinePanel()
            verify(panel.readFile(Fixture.offlineExample("chapters")), panel.notice)
            const view = panel.view
            const marks = findChild(view, "feriaPdfMarks")
            const outline = findChild(view, "feriaPdfOutline")
            const filter = findChild(view, "feriaPdfOutlineFilter")
            const list = findChild(view, "feriaPdfOutlineList")
            tryCompare(view, "documentReady", true, 10000)
            compare(view.pageCount, 2)
            compare(marks.links.length, 2)
            waitForRendering(stage)
            keyClick(Qt.Key_A, Qt.ControlModifier)
            tryCompare(view, "hasSelection", true)
            verify(marks.selection.text.includes("Feria daily PDF fixture") && marks.selection.text.includes("Open test site"))
            verify(marks.selection.boxes.length >= 3)
            verify(findChild(view,"feriaLocalPdfCopy").enabled)
            if (Fixture.isolatedClipboard()) {
                keyClick(Qt.Key_C, Qt.ControlModifier)
                tryVerify(() => Fixture.copiedTextIs(marks.selection.text))
                filter.paste()
                tryVerify(() => filter.text.includes("Feria daily PDF fixture"))
                filter.clear()
            }
            shot("pdf-selected")
            keyClick(Qt.Key_Escape)
            tryCompare(view, "hasSelection", false)
            verify(panel.opened)
            const ratio = view.ratio
            const x1 = Math.round(74 * ratio)
            const x2 = Math.round(184 * ratio)
            const line = Math.round(82 * ratio)
            mouseDrag(marks, x1, line, x2 - x1, 0, Qt.LeftButton)
            tryCompare(view, "hasSelection", true)
            verify(marks.selection.text.includes("daily") && !marks.selection.text.includes("Open test site"))
            const phrase = marks.selection.text
            mouseDrag(marks, x2, line, x1 - x2, 0, Qt.LeftButton)
            compare(marks.selection.text, phrase)
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(view.tools, "findOpen", true)
            tryCompare(view.tools, "query", phrase.trim())
            tryVerify(() => view.tools.numberOfMatches > 0)
            verify(!view.hasSelection)
            keyClick(Qt.Key_Escape)
            tryCompare(view.tools, "findOpen", false)
            tryCompare(view, "activeFocus", true)
            keyClick(Qt.Key_O, Qt.ControlModifier | Qt.AltModifier)
            tryCompare(filter, "activeFocus", true)
            tryCompare(list, "count", 2)
            compare(list.model[1].depth, 1)
            compare(list.model[1].title, "Final notes")
            waitForRendering(stage)
            shot("pdf-outline")
            filter.text = "final"
            tryCompare(list, "count", 1)
            view.fitWidth = true
            keyClick(Qt.Key_Return)
            tryCompare(view, "pageIndex", 1)
            tryCompare(view, "documentReady", true)
            tryVerify(() => view.scrollPosition.y > 60)
            keyClick(Qt.Key_Left, Qt.AltModifier)
            tryCompare(view, "pageIndex", 0)
            tryCompare(view, "documentReady", true)
            mouseClick(findChild(view, "feriaLocalPdfForward"))
            tryCompare(view, "pageIndex", 1)
            tryCompare(view, "documentReady", true)
            tryVerify(() => view.scrollPosition.y > 60)
            mouseClick(findChild(view, "feriaLocalPdfBack"))
            tryCompare(view, "pageIndex", 0)
            tryCompare(view, "documentReady", true)
            filter.clear()
            tryCompare(list, "count", 2)
            resize(552, 490)
            waitForRendering(stage)
            verify(view.compact)
            shot("pdf-narrow-outline")
            mouseClick(findChild(view, "feriaPdfHeading_1"))
            tryCompare(outline, "visible", false)
            tryCompare(view, "pageIndex", 1)
            tryCompare(view, "documentReady", true)
            view.fitWidth = false
            view.turns = 1
            view.go(0)
            tryCompare(view, "documentReady", true)
            waitForRendering(stage)
            const link = findChild(view, "feriaPdfLink_0")
            compare(link.modelData.page, 1)
            mouseClick(link)
            tryCompare(view, "pageIndex", 1)
            tryCompare(view, "documentReady", true)
            compare(view.following.length, 0)
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(panel, "visible", false)
        }
        function test_pdfWebLink_data() {
            return [{tag:"regular", privateTab:false}, {tag:"private", privateTab:true}]
        }
        function test_pdfWebLink(data) {
            const original = webPage("/pdf-link", data.privateTab)
            const panel = offlinePanel()
            const route = "/plain-counter-pdf-link"
            const requests = Fixture.plainRequestsFor(route)
            verify(panel.readFile(Fixture.offlineExample("chapters")), panel.notice)
            const view = panel.view
            tryCompare(view, "documentReady", true)
            waitForRendering(stage)
            const link = findChild(view, "feriaPdfLink_1")
            compare(link.modelData.url, FixtureUrl + route)
            link.forceActiveFocus()
            keyClick(Qt.Key_Return)
            const review = findChild(view, "feriaPdfReviewLink")
            tryCompare(review, "text", FixtureUrl + route)
            tryCompare(findChild(view, "feriaPdfCancelLink"), "activeFocus", true)
            waitForRendering(stage)
            shot(data.privateTab ? "pdf-private-link" : "pdf-link")
            keyClick(Qt.Key_Escape)
            tryCompare(review, "visible", false)
            verify(panel.opened)
            waitForRendering(stage)
            mouseClick(link)
            tryCompare(review, "visible", true)
            compare(Fixture.plainRequestsFor(route), requests)
            const button = findChild(view, "feriaPdfOpenLink")
            compare(button.text, data.privateTab ? "Open private tab" : "Open tab")
            waitForRendering(stage)
            mouseClick(button)
            tryCompare(review, "visible", false)
            tryVerify(() => Fixture.plainRequestsFor(route) === requests + 1)
            compare(Sessions.browsers().length, 2)
            compare(deck.activeBrowser, original)
            const opened = Sessions.browsers().find(e => e.id !== Sessions.activeId)
            compare(!!opened.target.privateBrowsing, data.privateTab)
            const child = deck.entries[opened.id].browser
            tryVerify(() => child.documentReady && !child.loading)
            compare(String(child.url), FixtureUrl + route)
            compare(child.profile, original.profile)
            compare(child.profile.offTheRecord, data.privateTab)
            verify(panel.opened && panel.view === view)
            panel.close()
            tryCompare(panel, "visible", false)
        }
        function test_protectedPdf_data() {
            return [ {tag: "regular", privateMode:false}, {tag:"private", privateMode:true} ]
        }
        function test_protectedPdf(data) {
            const active = webPage("/offline-from", data.privateMode)
            const history = JSON.stringify(FeriaAccount.browserHistory)
            const profiles = FeriaBrowserPolicy.runtimeProfileCount
            const panel = offlinePanel()
            const file = Fixture.offlineExample("protected")
            verify(panel.readFile(file), panel.notice)
            const password = findChild(panel.contentItem, "feriaLocalPassword")
            const submit = findChild(panel.contentItem, "feriaLocalOpen")
            tryCompare(password, "activeFocus", true)
            compare(password.text, "")
            compare(password.echoMode, TextInput.Password)
            compare(password.passwordMaskDelay, 0)
            verify(!submit.enabled)
            verify(!panel.view && panel.locked.pdf.protectedFile)
            compare(panel.locked.pdf.pageCount, 0)
            verify(!panel.readFile(file))
            password.text = "mistyped"
            keyClick(Qt.Key_Return)
            tryCompare(password, "text", "")
            verify(password.activeFocus && !panel.view && !submit.enabled)
            keyClick(Qt.Key_Z, Qt.ControlModifier)
            compare(password.text, "")
            verify(panel.notice.includes("password"))
            if (!data.privateMode) shot("pdf-password")
            password.text = "sunrise"
            if (data.privateMode) mouseClick(submit)
            else keyClick(Qt.Key_Return)
            tryVerify(() => !!panel.view, 5000, panel.notice)
            compare(panel.notice, "")
            compare(password.text, "")
            verify(!password.visible && !panel.locked)
            const view = panel.view
            tryCompare(view, "documentReady", true, 10000)
            compare(view.pageCount, 1)
            verify(view.document.protectedFile)
            if (!data.privateMode) shot("protected-pdf")
            verify(!findChild(view, "feriaLocalPdfCopy").visible)
            compare(Object.keys(view.document.selectText(Qt.point(0,0), Qt.point(0,0), true)).length, 0)
            view.tools.openFind()
            view.tools.search("Evening", false)
            tryCompare(view.tools, "numberOfMatches", 1)
            view.tools.closeFind(true)
            compare(FeriaBrowserPolicy.runtimeProfileCount, profiles)
            compare(JSON.stringify(FeriaAccount.browserHistory), history)
            keyClick(Qt.Key_O, Qt.ControlModifier)
            tryCompare(panel, "view", null)
            verify(panel.readFile(file), panel.notice)
            tryCompare(password, "activeFocus", true)
            compare(password.text, "")
            verify(!panel.view && panel.locked.pdf.protectedFile)
            keyClick(Qt.Key_Escape)
            tryCompare(panel, "visible", false)
            tryCompare(active, "activeFocus", true)
            compare(JSON.stringify(FeriaAccount.browserHistory), history)
        }
        function test_cancelProtectedPdf() {
            webPage("/cancel-pdf")
            resize(540, 460)
            const panel = offlinePanel()
            const file = Fixture.offlineExample("protected")
            verify(panel.readFile(file), panel.notice)
            const password = findChild(panel.contentItem, "feriaLocalPassword")
            tryCompare(password, "activeFocus", true)
            password.text = "test"
            mouseClick(findChild(panel.contentItem, "feriaLocalBrowse"))
            tryCompare(password, "visible", false)
            compare(password.text, "")
            verify(!panel.locked && !panel.view && !panel.holder)
            tryCompare(findChild(panel.contentItem, "feriaLocalPath"), "activeFocus", true)
            verify(panel.readFile(file), panel.notice)
            tryCompare(password, "activeFocus", true)
            password.text = "test"
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryCompare(panel, "visible", false)
            compare(password.text, "")
            verify(!panel.locked && !panel.view && !panel.holder)
            offlinePanel()
            verify(panel.readFile(file), panel.notice)
            tryCompare(password, "activeFocus", true)
            password.text = "test"
            deck.startQuiescence(false)
            tryCompare(deck, "quiescing", false, 18000)
            compare(FeriaBrowserPolicy.runtimeViewCount, 0)
            compare(FeriaBrowserPolicy.runtimeProfileCount, 0)
            compare(password.text, "")
            verify(!panel.locked && !panel.view && !panel.holder)
        }
        function test_offlinePdf() {
            const page = webPage("/pdf-offline")
            const requests = page.browserRequests
            const file = deck.downloads.fileUrl(Fixture.downloadRoot + "/printed.pdf")
            keyClick(Qt.Key_P, Qt.ControlModifier)
            tryVerify(() => !!requests.printDocument || !!requests.printError, 20000)
            compare(requests.printError, "")
            verify(requests.savePrint(file))
            tryCompare(requests, "printPromptPending", false)
            const panel = offlinePanel()
            const profiles = FeriaBrowserPolicy.runtimeProfileCount
            verify(panel.readFile(file), panel.notice)
            const view = panel.view
            verify(!!view.record.pdf && view.pageCount >= 2)
            compare(FeriaBrowserPolicy.runtimeProfileCount, profiles)
            tryCompare(view, "documentReady", true, 10000)
            waitForRendering(stage)
            const sheet = findChild(view, "feriaLocalPdfSheet")
            verify(sheet.visible && sheet.height > sheet.width)
            shot("local-pdf")
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(view.tools, "findOpen", true)
            view.tools.search("Comet", false)
            tryVerify(() => view.tools.numberOfMatches >= 2)
            tryCompare(view.tools, "activeMatch", 1)
            const mark = findChild(view, "feriaLocalPdfMatch")
            tryVerify(() => mark.visible && mark.width >= 5)
            const first = mark.x
            view.tools.findNext()
            tryCompare(view.tools, "activeMatch", 2)
            tryVerify(() => mark.x !== first)
            shot("local-pdf-search")
            keyClick(Qt.Key_Escape)
            tryCompare(view.tools, "findOpen", false)
            tryCompare(mark, "visible", false)
            mouseClick(findChild(view, "feriaLocalPdfNext"))
            tryCompare(view, "pageIndex", 1)
            tryCompare(view, "documentReady", true)
            mouseClick(findChild(view, "feriaLocalPdfPrevious"))
            tryCompare(view, "pageIndex", 0)
            tryCompare(view, "documentReady", true)
            mouseClick(findChild(view, "feriaLocalPdfFit"))
            tryCompare(view, "fitWidth", true)
            mouseClick(findChild(view, "feriaLocalPdfRotate"))
            tryCompare(view, "turns", 1)
            const viewport = findChild(view, "feriaLocalPdfViewport")
            tryVerify(() => sheet.height > viewport.width * 0.9)
            shot("local-pdf-rotate")
            keyClick(Qt.Key_End)
            tryCompare(view, "pageIndex", view.pageCount - 1)
            keyClick(Qt.Key_Home)
            tryCompare(view, "pageIndex", 0)
            compare(panel.notice, "")
            // Cancelling rapid page changes may leave a render in flight.
            for (let i = 0; i < 8; ++i) view.go(i % 2)
            panel.close()
            tryCompare(panel, "visible", false)
            compare(FeriaBrowserPolicy.runtimeProfileCount, profiles)
        }
        function test_savePageUsesOwnedDownload() {
            open("/archive")
            const page = deck.activeBrowser
            const requests = page.browserRequests
            const path = Fixture.downloadRoot + "/feria-page.mhtml"
            const file = deck.downloads.fileUrl(path)
            tryCompare(requests, "canArchive", true)
            verify(requests.prepareArchive())
            verify(!requests.finishArchive(file + ".exe", 0))
            verify(requests.prepareArchive())
            const generation = page.navigationGeneration
            page.url = FixtureUrl + "/changed"
            tryVerify(() => !requests.archiveTicket && String(page.url) === FixtureUrl + "/changed")
            verify(!requests.finishArchive(file, 0), "stale document must not write to a chosen path")
            if (page.navigationGeneration === generation)
                verify(!requests.prepareArchive(), "address can change before the frame is replaced")
            tryVerify(() => page.navigationGeneration > generation && requests.archiveDocumentCurrent(), 15000)
            verify(requests.prepareArchive())
            verify(requests.finishArchive(file, 0))
            tryVerify(() => deck.downloads.items.some(row => row.completed && row.name === "feria-page.mhtml"), 20000)
            const bytes = new Uint8Array(Fixture.downloadedContent(path))
            verify(bytes.length > 300)
            let header = ""
            for (let i = 0; i < Math.min(1024, bytes.length); ++i) header += String.fromCharCode(bytes[i])
            verify(header.includes("multipart/related") && header.includes("/changed"), header)
        }
        function test_clearBrowsingData() {
            const a = open("/forget")
            const dialog = privacy()
            const regular = deck.activeBrowser
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {noAnimation: true}))
            tryVerify(() => FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/forget"))
            keyClick(Qt.Key_Delete, Qt.ControlModifier | Qt.ShiftModifier)
            tryCompare(dialog, "opened", true)
            verify(!dialog.site)
            const apply = findChild(dialog.contentItem, "feriaPrivacyApply")
            mouseClick(apply)
            tryCompare(FeriaAccount, "browserHistory", [])
            verify(FeriaAccount.browserSites[FixtureUrl])
            compare(deck.activeBrowser, regular)
            waitForRendering(stage)
            const period = findChild(dialog.contentItem, "feriaDataPeriod_4")
            verify(period.visible && period.enabled)
            mouseClick(period)
            tryCompare(dialog, "allTime", true)
            waitForRendering(stage)
            const sites = findChild(dialog.contentItem, "feriaClearSiteSettings")
            const cache = findChild(dialog.contentItem, "feriaClearCache")
            mouseClick(sites)
            mouseClick(cache)
            verify(sites.checked && cache.checked)
            wait(120)
            shot("clear-browsing-data")
            mouseClick(apply)
            tryCompare(dialog, "notice", "Selected data cleared.", 15000)
            verify(!deck.cacheClearing)
            compare(FeriaAccount.browserSites[FixtureUrl], undefined)
            compare(Sessions.activeId, a)
            dialog.close()
        }
        function searchForm(page, form, field, extra) {
            const markup = '<form ' + form + '><input id="box" style="position:fixed;top:60px;left:40px;'
                + 'width:200px;height:38px" ' + field + ' value="draft words">'
                + '<input type="hidden" name="getAttribute" value="other"><input type="hidden" name="token" value="private">'
                + (extra || "") + '</form>'
            verify(js(page, "document.body.innerHTML=" + JSON.stringify(markup) + ";"
                + "document.getElementById('box').focus();true"))
            page.forceActiveFocus()
            waitForRendering(page)
            mouseClick(page, Math.round(154 * page.zoomFactor), Math.round(78 * page.zoomFactor), Qt.RightButton)
            tryCompare(page.pageMenu, "opened", true)
            verify(page.pageMenu.isEditable)
            return page.pageMenu.entry("feriaPageMenuAddSearch")
        }
        function test_offerSearchFromField_data() {
            return [{tag:"regular",window:false}, {tag:"window",window:true}]
        }
        function test_offerSearchFromField(data) {
            const desk = data.window ? detachedPage("/books", false) : null
            const page = desk ? desk.page : webPage("/books")
            tryCompare(page, "siteSearchAvailable", true)
            if (!desk) { page.zoomFactor = 1.5; tryCompare(page, "zoomFactor", 1.5) }
            const item = searchForm(page, 'method="GET" action="https://127.0.0.1/catalogue?old=data#detail"',
                'type="search" name="topic"')
            tryVerify(() => item.visible && item.enabled)
            const candidate = page.pageMenu.searchProposal
            compare(candidate.pattern, "https://127.0.0.1/catalogue?topic=%s")
            compare(candidate.host, "127.0.0.1")
            if (desk) desk.update()
            waitForRendering(page)
            mouseClick(item)
            tryVerify(() => desk ? !!desk.actions?.library?.opened : menu().opened)
            const library = desk ? desk.actions.library : menu()
            compare(library.section, "settings")
            verify(desk ? !menu().visible : true)
            function field(name) { return findChild(library.contentItem, "feriaSearch" + name) }
            tryVerify(() => field("Keyword").activeFocus)
            compare(field("Name").text, candidate.host)
            compare(field("Url").text, candidate.pattern)
            compare(field("Keyword").text, "")
            for (const letter of "books") keyClick(letter)
            waitForRendering(page)
            verify(!FeriaAccount.browserPreferences.siteSearches?.books)
            if (desk) {
                mouseClick(findChild(library.contentItem, "feriaCancelSiteSearch"))
                tryVerify(() => !field("Keyword").visible)
                verify(!FeriaAccount.browserPreferences.siteSearches?.books)
            } else {
                shot("site-search-review")
                mouseClick(findChild(library.contentItem, "feriaSaveSiteSearch"))
                tryVerify(() => !!FeriaAccount.browserPreferences.siteSearches?.books)
                compare(deck.resolveAddress("@books apples + pears").replace(/ /g, "%20"),
                        "https://127.0.0.1/catalogue?topic=apples%20%2B%20pears")
            }
            library.close()
            tryCompare(library, "visible", false)
            compare(String(page.url), FixtureUrl + "/books")
            compare(js(page, "document.getElementById('box').value"), "draft words")
        }
        function test_skipUnsafeSearchFields() {
            const page = webPage("/forms")
            const get = 'action="https://127.0.0.1/search"'
            const text = 'name="q"'
            const box = 'type="search" name="q"'
            for (const row of [[get + ' method="post"',box], [get, text,'<input type=password>'],
                    ['action="/find"', box], ['action="https://example.org/find"',box],
                    [get,'type="password" name="q"'],[get,'name="name"'],[get,box+' autocomplete="username"'],
                    [get,'type="search" name="token"']]) {
                const item = searchForm(page, row[0], row[1], row[2])
                tryCompare(page, "pendingJavaScript", 0)
                verify(!item.visible && !item.enabled, String(row))
                page.pageMenu.cancel()
                tryCompare(page.pageMenu, "visible", false)
            }
            const action = searchForm(page, get, text)
            tryVerify(() => action.enabled)
            page.pageMenu.cancel()
            action.triggered()
            verify(!menu().visible)
            const temporary = webPage("/forms", true)
            const privateAction = searchForm(temporary, get, box)
            tryCompare(temporary, "pendingJavaScript", 0)
            verify(!privateAction.visible && !privateAction.enabled)
            temporary.pageMenu.cancel()
        }
        function test_lookupSelection_data() {
            return [{tag:"choose",beside:false},{tag:"split-private",beside:true}]
        }
        function test_lookupSelection(data) {
            // Both destinations are loopback placeholders on a browser-blocked
            // port. Verify the request and its target, never submit to a service.
            const endpoint = "https://127.0.0.1:1/"
            for (const key of ["localbook", "localmap"])
                verify(FeriaAccount.setBrowserShortcut(FeriaAccount.browserGeneration, key, key, endpoint + key + "?q=%s"))
            verify(FeriaAccount.setBrowserPreference("searchEngine", "localbook"))
            const page = webPage("/lookup", data.beside)
            const original = Sessions.activeId
            const point = js(page, "(function() { document.body.innerHTML = '<p>Lake + shore</p>';"
                + "const r=document.createRange(); r.selectNodeContents(document.querySelector('p'));"
                + "const s=getSelection(); s.removeAllRanges(); s.addRange(r);"
                + "const box=r.getBoundingClientRect(); return {x:box.x+10,y:box.y+box.height/2} })()")
            waitForRendering(page)
            mouseClick(page, Math.round(point.x), Math.round(point.y), Qt.RightButton)
            const popup = page.pageMenu
            tryCompare(popup, "opened", true)
            compare(popup.selectedText, "Lake + shore")
            verify(popup.entry("feriaPageMenuSearch").text.includes("localbook"))
            verify(popup.entry("feriaPageMenuSearchBeside").visible)
            const providers = popup.entry("feriaPageMenuSearchWith")
            verify(providers && providers.visible && providers.enabled)
            waitForRendering(page)
            if (data.beside) {
                mouseClick(popup.entry("feriaPageMenuSearchBeside"))
                tryCompare(deck.splitView, "showing", true)
                compare(Sessions.activeId, original)
                compare(deck.splitView.second.browser.profile, page.profile)
                verify(page.profile.offTheRecord)
            } else {
                mouseClick(providers)
                tryCompare(providers.subMenu, "opened", true)
                const choice = findChild(providers.subMenu.contentItem, "feriaSearchWith_localmap")
                tryVerify(() => choice?.visible && choice.enabled)
                compare(Sessions.browsers().length, 1)
                waitForRendering(page)
                shot("search-selected-engine")
                mouseClick(choice)
                tryVerify(() => Sessions.activeId !== original)
                verify(!page.profile.offTheRecord)
            }
            tryCompare(popup, "visible", false)
            compare(Sessions.browsers().length, 2)
            const target = Sessions.browsers().find(row => row.id !== original)
            compare(String(target.target.url).replace(/ /g, "%20"), endpoint + (data.beside ? "localbook" : "localmap") + "?q=Lake%20%2B%20shore")
            compare(FeriaAccount.browserPreferences.searchEngine, "localbook")
            // A shortcut removed in another window cannot fall back to sending
            // selected text to the default engine.
            const count = Sessions.browsers().length
            verify(FeriaAccount.setBrowserShortcut(FeriaAccount.browserGeneration, "localmap", "", ""))
            deck.activeBrowser.searchSelectionRequested("another lookup", "localmap", false)
            compare(Sessions.browsers().length, count)
        }
        function test_siteSearchAndForgetSuggestion() {
            const first = open("/forget-this")
            const second = open("/selected")
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            mouseClick(tool("feriaManageSiteSearch"))
            tryVerify(() => findChild(menu().contentItem, "feriaAddSiteSearch")?.visible === true)
            waitForRendering(stage)
            mouseClick(tool("feriaAddSiteSearch"))
            waitForRendering(stage)
            const keyword = tool("feriaSearchKeyword")
            keyword.text = "@lib"
            tool("feriaSearchName").text = "Books"
            tool("feriaSearchUrl").text = "https://books.example.org/search?q=%s"
            mouseClick(tool("feriaSaveSiteSearch"))
            tryVerify(() => !!FeriaAccount.browserPreferences.siteSearches?.lib)
            verify(FeriaAccount.setBrowserPreference("searchEngine", "lib"))
            compare(decodeURI(deck.resolveAddress("book titles")), "https://books.example.org/search?q=book titles")
            compare(deck.resolveAddress("@lib hello"), "https://books.example.org/search?q=hello")
            compare(deck.resolveAddress("@bing topics"), "https://www.bing.com/search?q=topics")
            shot("search-shortcuts")
            mouseClick(tool("feriaDeleteSearch_lib"))
            tryVerify(() => FeriaAccount.browserPreferences.searchEngine === "duckduckgo")
            menu().close()
            tryCompare(menu(), "visible", false)
            host().showAddress(false)
            tryCompare(address(), "activeFocus", true)
            address().text = "@history forget-this"
            const suggestions = findChild(host(), "feriaAddressSuggestions")
            tryCompare(suggestions, "count", 1)
            keyClick(Qt.Key_Down)
            tryCompare(suggestions, "currentIndex", 0)
            keyClick(Qt.Key_Delete, Qt.ShiftModifier)
            tryCompare(suggestions, "count", 0)
            verify(!FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/forget-this"))
            compare(Sessions.activeId, second)
            verify(deck.entries[first])
            keyClick(Qt.Key_Escape)
            open("/temporary", true)
            host().showAddress(false)
            tryCompare(address(), "activeFocus", true)
            address().text = "@history selected"
            compare(suggestions.count, 0)
        }
        function test_dropOnAddress() {
            const page = webPage("/a")
            const display = findChild(host(), "feriaCurrentAddress")
            const edit = address()
            waitForRendering(stage)
            verify(Fixture.dropData(display, "about planets", []))
            tryCompare(edit, "activeFocus", true)
            compare(edit.text, "about planets")
            compare(String(page.url), FixtureUrl + "/a")
            verify(Fixture.dropData(edit, "different text", [FixtureUrl + "/b"]))
            compare(edit.text, FixtureUrl + "/b")
            compare(String(page.url), FixtureUrl + "/a")
            keyClick(Qt.Key_Return)
            tryVerify(() => page.documentReady && String(page.url) === FixtureUrl + "/b", 15000)
            keyClick(Qt.Key_T, Qt.ControlModifier)
            const start = findChild(host(), "feriaStartAddress")
            tryCompare(start, "visible", true)
            waitForRendering(stage)
            verify(Fixture.dropData(start, "review before search", []))
            compare(start.text, "review before search")
            compare(String(deck.activeBrowser.url), "about:blank")
        }
        function test_dropLinkInStrip() {
            const existing = webPage("/a", true)
            const profile = existing.profile
            webPage("/b", true)
            const tabs = findChild(host(), "feriaTabStrip")
            tryCompare(tabs, "count", 2)
            waitForRendering(stage)
            verify(!Fixture.dropData(tabs, "a search term", []))
            verify(!Fixture.dropData(tabs, "", ["file:///not-a-page.txt"]))
            verify(!Fixture.dropData(tabs, FixtureUrl + "/b", ["https://secret@bad.example.org/"]))
            verify(!Fixture.dropData(tabs, "", [FixtureUrl + "/c", FixtureUrl + "/d"]))
            verify(!Fixture.dropData(tabs, "javascript:alert(1)", []))
            verify(!Fixture.dropData(tabs, "data:text/plain,ignore", []))
            verify(!Fixture.dropData(tabs, FixtureUrl + "/c", [], true))
            compare(tabs.count, 2)
            verify(Fixture.dropData(tabs, "", [FixtureUrl + "/c"]))
            tryCompare(tabs, "count", 3)
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/c", 15000)
            compare(deck.activeBrowser.profile, profile)
            verify(profile.offTheRecord)
            verify(Fixture.dropData(findChild(host(), "feriaStripNew"), FixtureUrl + "/d", []))
            tryCompare(tabs, "count", 4)
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/d", 15000)
            compare(String(existing.url), FixtureUrl + "/a")
            verify(!FeriaAccount.browserHistory.length)
        }
        function test_windowDropAddress() {
            const desk = detachedPage("/a", true)
            waitForRendering(desk.page)
            verify(Fixture.dropData(findChild(desk.contentItem, "feriaWindowAddress"), "", [FixtureUrl + "/b"]))
            const toolbar = findChild(desk.contentItem, "feriaWindowToolbar")
            tryCompare(toolbar, "addressOpen", true)
            const edit = findChild(findChild(toolbar, "feriaBrowserAddressPanel").contentItem, "feriaBrowserAddress")
            tryCompare(edit, "activeFocus", true)
            compare(edit.text, FixtureUrl + "/b")
            compare(String(desk.page.url), FixtureUrl + "/a")
            verify(desk.page.profile.offTheRecord)
        }
        Component {
            id: addressForShortcut
            Feria.FeriaAddressInput { start: true; width: 520; z: 10 }
        }
        function test_completeHostShortcuts() {
            // Capture the dispatch so no .com site is contacted by the test.
            const page = webPage("/a", true)
            const entry = deck.activeEntry
            let current = "", opened = null
            const toolbar = {
                sourceEntry: entry, sourceId: entry.sessionId, accountStore: null, currentUrl: "",
                addressAccepted: text => current = text,
                deck: {
                    currentCommandSource: source => deck.currentCommandSource(source),
                    openDesktopTab: (mode, url, workspace) => {
                        opened = [mode, url, workspace]
                        return deck.openDesktopTab(mode, FixtureUrl + "/b", workspace)
                    }
                }
            }
            const control = createTemporaryObject(addressForShortcut, stage, {toolbar})
            verify(!!control)
            const edit = findChild(control, "feriaStartAddress")
            edit.forceActiveFocus()
            tryCompare(edit, "activeFocus", true)
            edit.text = "example"
            keyClick(Qt.Key_Return, Qt.ControlModifier)
            compare(current, "https://www.example.com")
            compare(opened, null)
            edit.text = "example-site"
            keyClick(Qt.Key_Return, Qt.ControlModifier | Qt.ShiftModifier)
            compare(opened, [true, "https://www.example-site.com", ""])
            compare(current, "https://www.example.com")
            tryCompare(deck, "desktopTabCount", 1)
            const row = Sessions.browsers().find(item => item.id !== entry.sessionId)
            const desk = deck.entries[row.id].hostWindow
            tryVerify(() => desk?.page?.documentReady && String(desk.page.url) === FixtureUrl + "/b", 15000)
            compare(desk.page.profile, page.profile)
            compare(Sessions.activeId, entry.sessionId)
        }
        function test_completeAndChooseAddress() {
            const page = webPage("/first")
            const height = page.height
            const button = findChild(host(), "feriaCurrentAddress")
            const edit = address()
            const list = findChild(host(), "feriaAddressSuggestions")
            const hint = findChild(host(), "feriaAddressCompletion")
            verify(FeriaAccount.setBrowserBookmark("https://green.example.org/personal?q=hidden", "Green", true))
            verify(FeriaAccount.setBrowserBookmark("http://blue.example.org:9000/start", "Blue", true))
            mouseClick(button)
            tryCompare(edit, "activeFocus", true)
            compare(edit.selectedText, FixtureUrl + "/first")
            keyClick(Qt.Key_G)
            keyClick(Qt.Key_R)
            keyClick(Qt.Key_E)
            tryCompare(hint, "visible", true)
            compare(edit.text, "gre")
            compare(hint.text, "en.example.org")
            shot("site-completion")
            keyClick(Qt.Key_Tab)
            tryCompare(edit, "text", "green.example.org")
            verify(!hint.visible)
            verify(edit.activeFocus)
            compare(page.height, height)
            compare(String(page.url), FixtureUrl + "/first")
            edit.text = "https://gre"
            edit.cursorPosition = edit.length
            tryCompare(hint, "visible", true)
            keyClick(Qt.Key_Right)
            compare(edit.text, "https://green.example.org")
            edit.text = "green.example.org/p"
            edit.cursorPosition = edit.length
            compare(hint.visible, false)
            edit.text = "blu"
            edit.cursorPosition = edit.length
            compare(hint.visible, false)
            edit.text = "@"
            tryCompare(list, "count", 4 + FeriaAccount.browserSearchEngines.length)
            shot("scope-list")
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Return)
            tryCompare(edit, "text", "@bookmarks ")
            tryCompare(list, "count", 2)
            edit.text = "@wik"
            tryCompare(list, "count", 1)
            keyClick(Qt.Key_Tab)
            compare(edit.text, "@wikipedia ")
            compare(list.count, 0)
            compare(String(page.url), FixtureUrl + "/first")
            keyClick(Qt.Key_Escape)
            resize(550, 480)
            waitForRendering(button)
            mouseClick(button, button.width / 2, button.height / 2, Qt.RightButton)
            const menu = findChild(host(), "feriaAddressMenu")
            tryCompare(menu, "opened", true)
            compare(edit.text, FixtureUrl + "/first")
            keyClick(Qt.Key_Escape)
            tryCompare(menu, "visible", false)
            if (!edit.activeFocus) keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(edit, "activeFocus", true)
            edit.text = "green"
            tryCompare(list, "count", 1)
            tryVerify(() => edit.mapToItem(stage, 0, 0).x >= 0 && edit.mapToItem(stage, edit.width, 0).x <= stage.width)
            shot("address-tight")
            const before = page.height
            mouseClick(findChild(host(), "feriaAddressCancel"))
            tryCompare(edit, "visible", false)
            compare(String(page.url), FixtureUrl + "/first")
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(edit, "activeFocus", true)
            verify(FeriaAccount.setBrowserBookmark(FixtureUrl + "/change", "Next test page", true))
            edit.text = "@bookmarks Next test"
            tryCompare(list, "count", 1)
            waitForRendering(stage)
            mouseClick(list.itemAtIndex(0), 22, 22)
            tryVerify(() => !edit.visible && String(page.url) === FixtureUrl + "/change" && !page.loading, 15000)
            compare(page.height, before)
        }
        function test_suggestionPrivacySettings() {
            const page = webPage("/saved-history")
            const oldId = Sessions.activeId
            webPage("/switch")
            tryVerify(() => FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/saved-history"))
            verify(FeriaAccount.setBrowserBookmark("https://chosen.example.org/", "Chosen", true))
            for (const setting of ["suggestHistory", "suggestTabs", "suggestBookmarks", "completeHost"]) {
                verify(FeriaAccount.browserPreferences[setting])
                verify(!FeriaAccount.setBrowserPreference(setting, "off"))
                verify(FeriaAccount.setBrowserPreference(setting, false))
            }
            keyClick(Qt.Key_L, Qt.ControlModifier)
            const edit = address()
            const list = findChild(host(), "feriaAddressSuggestions")
            tryCompare(edit, "activeFocus", true)
            edit.text = "saved-history"
            compare(list.count, 0)
            edit.text = "chosen"
            compare(list.count, 0)
            edit.text = "@history saved-history"
            tryCompare(list, "count", 1)
            edit.text = "@bookmarks chosen"
            tryCompare(list, "count", 1)
            edit.text = "@tabs saved-history"
            tryCompare(list, "count", 1)
            keyClick(Qt.Key_Return)
            tryCompare(Sessions, "activeId", oldId)
            verify(deck.activeBrowser === page)
            verify(FeriaAccount.setBrowserPreference("suggestBookmarks", true))
            webPage("/private", true)
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryCompare(edit, "activeFocus", true)
            edit.text = "@history saved-history"
            compare(list.count, 0)
            edit.text = "@"
            tryVerify(() => list.count > 0)
            verify(!list.model.some(row => row.prefix === "@history "))
            edit.text = "chos"
            edit.cursorPosition = edit.length
            tryCompare(list, "count", 1)
            verify(!findChild(host(), "feriaAddressCompletion").visible)
            keyClick(Qt.Key_Escape)
        }
        Component { id: addressSample; Feria.FeriaAddressLabel { height: 34 } }
        function test_earlyShortcut_data() {
            return [{tag: "regular"}, {tag: "private", privateMode: true}]
        }
        function test_earlyShortcut(data) {
            world.viewState = "home"
            world.browserDeck = null
            try {
                verify(world.visible && world.lifecycleActive && !world.browserSuppressed)
                keyClick(Qt.Key_T, Qt.ControlModifier)
                // A second request supersedes a pending one. A private
                // request must never create an extra regular tab.
                if (data.privateMode) keyClick(Qt.Key_N, Qt.ControlModifier | Qt.ShiftModifier)
                compare(Sessions.browsers().length, 0)
            } finally { world.browserDeck = deck }
            tryCompare(world, "viewState", "host")
            tryCompare(host(), "newWebTab", true)
            tryCompare(findChild(host(), "feriaStartAddress"), "activeFocus", true)
            compare(!!deck.activeEntry.descriptor.privateBrowsing, !!data.privateMode)
            compare(Sessions.browsers().length, 1)
        }
        function test_cancelEarlyShortcut() {
            world.viewState = "home"
            for (const cancel of ["route", "overlay", "profile", "timeout"]) {
                world.browserDeck = null
                try {
                    keyClick(Qt.Key_T, Qt.ControlModifier)
                    if (cancel === "route") {
                        world.viewState = "apps"
                        world.viewState = "home"
                    } else if (cancel === "overlay") {
                        world.browserSuppressed = true
                        world.browserSuppressed = false
                    } else if (cancel === "profile") {
                        const generation = FeriaAccount.browserGeneration
                        Fixture.switchProfile("browser-" + (++serial))
                        tryVerify(() => generation !== FeriaAccount.browserGeneration)
                        tryCompare(deck, "ready", true, 10000)
                    } else {
                        tryVerify(() => world.toast.includes("still starting"))
                    }
                } finally { world.browserDeck = deck }
                wait(100)
                compare(world.viewState, "home", cancel)
                compare(Sessions.browsers().length, 0, cancel)
            }
        }
        function test_mouseGestureHistory_data() {
            return [{tag:"main"}, {tag:"window", separate:true}]
        }
        function test_mouseGestureHistory(data) {
            verify(FeriaAccount.setBrowserPreference("mouseGestures", true))
            const desk = data.separate ? detachedPage("/gesture-a", false) : null
            const p = desk ? desk.page : webPage("/gesture-a")
            const hint = findChild(p, "feriaLinkStatus")
            const original = Sessions.activeId
            const target = desk || host()
            const x = Math.floor(p.width/2), y = Math.floor(p.height/2)
            function step(url, action) {
                const generation = p.navigationGeneration
                waitForRendering(p)
                action()
                tryVerify(() => p.navigationGeneration > generation && p.documentReady && !p.loading
                    && !p.replacementLoadPending && String(p.url) === FixtureUrl + url, 15000)
                tryVerify(() => !Object.keys(p.pendingNavOps).length)
                compare(Sessions.activeId, original)
                compare(hint.gesture, "")
                verify(!p.pageMenu.visible)
            }
            step("/gesture-b", () => target.navigate(FixtureUrl + "/gesture-b"))
            function drag(dx, dy, message, reload) {
                mousePress(p,x,y,Qt.RightButton)
                mouseMove(p,x+dx,y+dy,30,Qt.RightButton)
                tryCompare(hint,"gesture",message)
                verify(hint.visible)
                if (reload) {
                    mouseMove(p,x,y,30,Qt.RightButton)
                    tryCompare(hint,"gesture","Release to reload")
                }
                mouseRelease(p,reload?x:x+dx,reload?y:y+dy,Qt.RightButton)
            }
            step("/gesture-a", () => drag(-80,0,"Release to go back"))
            step("/gesture-b", () => drag(80,0,"Release to go forward"))
            step("/gesture-b", () => drag(0,-85,"Move down to reload",true))
            mouseClick(p,x,y,Qt.RightButton)
            tryCompare(p.pageMenu,"opened",true)
            p.pageMenu.close()
        }
        function test_mouseGestureCancel() {
            verify(FeriaAccount.setBrowserPreference("mouseGestures", true))
            const p = webPage("/gesture-cancel")
            const id = Sessions.activeId
            const hint = findChild(p, "feriaLinkStatus")
            const x = 340, y = 240
            const before = p.navigationGeneration
            function press() {
                mousePress(p,x,y,Qt.RightButton)
                mouseMove(p,x,y+80,30,Qt.RightButton)
                tryCompare(hint,"gesture","Release for a new tab")
            }
            function release(dx,dy) {
                mouseRelease(p,x+dx,y+dy,Qt.RightButton)
                tryCompare(hint,"gesture","")
                wait(200)
                verify(!p.pageMenu.visible)
                compare(Sessions.activeId, id)
                compare(p.navigationGeneration, before)
            }
            press()
            shot("mouse-gesture")
            keyClick(Qt.Key_Escape)
            tryCompare(hint,"gesture","No action")
            release(0,80)
            press()
            mouseMove(p,x+74,y+84,30,Qt.RightButton)
            tryCompare(hint,"gesture","No action")
            release(74,84)
            press()
            mouseMove(p,x,y,30,Qt.RightButton)
            tryCompare(hint,"gesture","No action")
            release(0,0)
            mousePress(p,x,y,Qt.RightButton)
            mouseMove(p,x+3,y+6,30,Qt.RightButton)
            mouseRelease(p,x+3,y+6,Qt.RightButton)
            tryCompare(p.pageMenu,"opened",true)
        }
        function test_mouseGestureTab_data() {
            return [{tag:"private", privateMode:true}, {tag:"regular"}, {tag:"window", separate:true}]
        }
        function test_mouseGestureTab(data) {
            verify(FeriaAccount.setBrowserPreference("mouseGestures", true))
            const desk = data.separate ? detachedPage("/drag-tab", false) : null
            const p = desk ? desk.page : webPage("/drag-tab", !!data.privateMode)
            const first = p.accountSessionId
            const main = Sessions.activeId
            const hint = findChild(p, "feriaLinkStatus")
            const x = 280, y = 220
            waitForRendering(p)
            mousePress(p,x,y,Qt.RightButton)
            mouseMove(p,x+12,y+110,30,Qt.RightButton)
            tryCompare(hint,"gesture",data.privateMode ? "Release for a new private tab" : "Release for a new tab")
            mouseRelease(p,x+12,y+110,Qt.RightButton)
            tryVerify(() => (desk ? desk.sessionId : Sessions.activeId) !== first)
            const tab = Sessions.get(desk ? desk.sessionId : Sessions.activeId)
            compare(!!tab.target.privateBrowsing, !!data.privateMode)
            compare(String(tab.target.url), "about:blank")
            if (desk) compare(Sessions.activeId, main)
            verify(!p.pageMenu.visible)
        }
        function test_mouseGestureDefault() {
            const p = webPage("/gesture-default")
            const id = Sessions.activeId
            const hint = findChild(p, "feriaLinkStatus")
            verify(!FeriaAccount.browserPreferences.mouseGestures)
            function move() {
                mousePress(p,320,260,Qt.RightButton)
                mouseMove(p,320,356,30,Qt.RightButton)
                compare(hint.gesture,"")
                mouseRelease(p,320,356,Qt.RightButton)
                tryCompare(p.pageMenu,"opened",true)
                p.pageMenu.close()
                tryCompare(p.pageMenu,"visible",false)
                compare(Sessions.activeId,id)
            }
            move()
            verify(FeriaAccount.setBrowserPreference("mouseGestures", true))
            p.formSubmission = true
            const generation = p.navigationGeneration
            mousePress(p,320,260,Qt.RightButton)
            mouseMove(p,320,180,30,Qt.RightButton)
            mouseMove(p,320,300,30,Qt.RightButton)
            tryCompare(hint,"gesture","No action")
            mouseRelease(p,320,300,Qt.RightButton)
            wait(250)
            verify(!p.pageMenu.visible)
            compare(p.navigationGeneration, generation)
            p.formSubmission = false
            verify(FeriaAccount.setBrowserPreference("mouseGestures", false))
            move()
        }
        function test_pageRecovery_data() {
            return [{tag:"reload"}, {tag:"private", privateMode:true}, {tag:"close", closeTab:true},
                    {tag:"window", separate:true}]
        }
        function test_pageRecovery(data) {
            if (data.privateMode) resize(532, 440)
            // The renderer fixture requires exactly one test view.
            const separate = data.separate && deck.openDesktopTab(false, FixtureUrl + "/article")
            const desk = separate ? deck.entries[separate].hostWindow : null
            if (data.separate) {
                verify(!!desk)
                tryVerify(() => Fixture.focusWindowMatches(desk) && desk.page?.documentReady && !desk.page.loading, 15000)
            }
            const p = desk ? desk.page : webPage("/article", !!data.privateMode)
            tryCompare(FeriaBrowserPolicy,"runtimeViewCount",1)
            const id = p.accountSessionId
            const current = Sessions.activeId
            const entry = deck.entries[id]
            p.forceActiveFocus()
            tryCompare(p,"activeFocus",true)
            tryVerify(() => p.renderProcessPid > 0)
            if (desk) {
                js(p, "const fill=document.createElement('button'); fill.textContent='Fullscreen';"
                    + "fill.style='position:fixed;left:0;top:0;z-index:90;width:120px;height:48px';"
                    + "fill.onclick=()=>document.documentElement.requestFullscreen();document.body.appendChild(fill);true")
                waitForRendering(p)
                mouseClick(p,30,20)
                tryCompare(p,"fullScreenActive",true)
            }
            verify(Fixture.terminateOnlyRenderer(p))
            tryCompare(p,"rendererLost",true,10000)
            tryVerify(() => !!findChild(entry,"feriaCrashedPage")?.visible)
            compare(p.fullScreenActive,false)
            const recover = findChild(entry,"feriaCrashedPage")
            const reload = findChild(recover, "feriaReloadCrashedPage")
            const close = findChild(recover, "feriaCloseCrashedPage")
            waitForRendering(recover)
            verify(reload.visible && close.visible)
            verify(!p.loading && !p.documentReady)
            if (!data.separate) shot(data.privateMode ? "page-recovery-small" : "page-recovery")
            if (data.closeTab) {
                mouseClick(close)
                tryVerify(() => !deck.entries[id], 12000)
                return
            }
            if (data.privateMode || desk) mouseClick(reload)
            else {
                tryCompare(reload,"activeFocus",true)
                keyClick(Qt.Key_Space)
            }
            tryVerify(() => p.documentReady && !p.rendererLost && !p.loading, 15000)
            verify(!findChild(entry,"feriaCrashedPage")?.visible)
            compare(deck.browserForSession(id), p)
            compare(!!entry.descriptor.privateBrowsing, !!data.privateMode)
            compare(Sessions.activeId, current)
            if (desk) compare(desk.sessionId, id)
            compare(String(p.url), FixtureUrl + "/article")
            compare(entry.errorText, "")
            compare(js(p, "document.title"), "Fixture /article")
        }
        function test_replacementError_data() {
            return [{tag:"site", path:"/service-unavailable"}, {tag:"chromium", path:"/empty-unavailable"}]
        }
        function test_replacementError(data) {
            const p = webPage("/before-crash")
            const id = p.accountSessionId
            const entry = deck.entries[id]
            tryVerify(() => p.renderProcessPid > 0)
            verify(Fixture.terminateOnlyRenderer(p))
            tryCompare(p, "rendererLost", true, 10000)
            tryVerify(() => !!findChild(entry, "feriaCrashedPage")?.visible)
            const path = FixtureUrl + data.path
            const count = FeriaAccount.browserHistory.length
            host().navigate(path)
            tryVerify(() => !p.loading && !p.replacementLoadPending && String(p.url) === path, 12000)
            tryCompare(p, "rendererLost", false)
            verify(!findChild(entry, "feriaCrashedPage")?.visible)
            compare(entry.mainLoadSucceeded, false)
            verify(!p.documentReady && !host().loadSucceeded)
            compare(FeriaAccount.browserHistory.length, count)
            verify(!FeriaAccount.browserHistory.some(hit => hit.url === path))
            if (data.tag === "site") {
                tryCompare(p, "title", "Maintenance")
                compare(js(p, "document.querySelector('a').textContent"), "Visit the news page")
            }
            shot("replacement-" + data.tag)
            historyHop(p, "/news", () => host().navigate(FixtureUrl + "/news"))
        }
        function test_serviceDirections_data() {
            return [
                { tag:"default", focus:"second", handled:true },
                { tag:"covered", setup:"cover.hidden=false", focus:"last", handled:true },
                { tag:"transparent", setup:"wrapper.style.opacity=0", focus:"last", handled:true },
                { tag:"unfocusable", setup:"second.outerHTML='<span role=button id=second>label</span>'", focus:"last", handled:true },
                { tag:"modal", setup:"promptBox.hidden=false" },
                { tag:"dialog", setup:"popup.show()", focus:"popup" },
                { tag:"password", setup:"login.hidden=false" },
                { tag:"route", setup:"history.pushState({}, '', '/checkout/billing')" },
                { tag:"editor", setup:"first.contentEditable='plaintext-only'" },
                { tag:"grid", setup:"first.parentNode.setAttribute('role','grid')" },
                { tag:"carousel", setup:"first.parentNode.setAttribute('aria-roledescription','carousel')" },
                { tag:"player", setup:"history.pushState({}, '', '/watch'); document.body.appendChild(document.createElement('video'))" },
                { tag:"popover", setup:"promptBox.hidden=false;promptBox.removeAttribute('role');promptBox.removeAttribute('aria-modal');promptBox.popover='auto';promptBox.showPopover()" },
                { tag:"site", setup:"first.onkeydown=e=>e.preventDefault()", handled:true },
                { tag:"menu", setup:"first.onkeydown=e=>e.stopPropagation()" },
                { tag:"edge", setup:"last.disabled=second.disabled=true" },
                { tag:"footer", footer:true }
            ]
        }
        function test_serviceDirections(data) {
            // The same installer as provider tabs, with the test origin scoped
            // to this fixture. The page can still manage its own keyboard events.
            const page = webPage("/a")
            function isolated(script) {
                let answer, ready = false
                verify(page.evaluateJavaScript(script, result => { answer = result; ready = true },
                    WebEngineScript.ApplicationWorld))
                tryVerify(() => ready)
                return answer
            }
            page.forceActiveFocus()
            verify(js(page, `(() => {
                document.body.innerHTML = '<style>body{margin:0} main{display:flex} main button,#second{width:100px;height:50px;box-sizing:border-box} #cover{position:fixed;left:100px;top:0;width:100px;height:50px;background:black}</style>'
                    + '<main><button id=first>First</button><div id=wrapper><button id=second>Next</button></div><button id=last>Last</button></main>'
                    + '<div hidden id=cover></div><div hidden id=promptBox aria-modal=true role=dialog>Cookies</div>'
                    + '<input hidden id=login type=password><dialog id=popup>Dialog</dialog>'
                    + '<footer id=help><a href="/privacy" tabindex="-1">Privacy policy</a></footer>';
                first.focus();
                return document.activeElement === first;
            })()`))
            const profile = { id:"test", domains:["127.0.0.1"], kind:"watch" }
            verify(isolated(AppMode.scriptForProfile(profile,true,true,"#ffaa00")).adapted)
            verify(js(page, "!window.__feriaAppMode && !window.__feriaUpdateLayout"))
            if (data.footer) {
                verify(js(page, "help.offsetHeight>0"))
                return
            }
            // Run after install to include dynamic dialogs and in-page routes.
            if (data.setup) js(page, data.setup)
            const state = js(page, `(() => {
                const e = new KeyboardEvent('keydown', {key:'ArrowRight',bubbles:true,composed:true,cancelable:true});
                document.activeElement.dispatchEvent(e);
                return {focus:document.activeElement.id, handled:e.defaultPrevented};
            })()`)
            compare(state.focus, data.focus || "first")
            compare(state.handled, !!data.handled)
            if (data.tag === "password") {
                compare(isolated(AppMode.refreshSource).adapted, false)
                verify(js(page, "!document.getElementById('feria-app-layout')"))
                js(page, "login.hidden = true")
                compare(isolated(AppMode.refreshSource).adapted, true)
                verify(js(page, "!!document.getElementById('feria-app-layout')"))
                verify(!isolated(AppMode.scriptForProfile(profile,false,false,"#ffaa00")).adapted)
                verify(!isolated(AppMode.refreshSource).adapted)
                verify(js(page, "!document.getElementById('feria-app-layout')"))
            }
            if (data.tag === "default") {
                keyClick(Qt.Key_Right)
                tryVerify(() => js(page, "document.activeElement===last"))
            }
        }
        function test_permissionDecisions_data() {
            return [{tag:"ordinary", temporary:false}, {tag:"private", temporary:true}]
        }
        function test_permissionDecisions(data) {
            const page = webPage("/a", data.temporary)
            if (data.temporary) resize(490, 390)
            const ui = page.browserRequests, profile = page.profile
            const kind = WebEnginePermission.PermissionType.LocalFontsAccess
            const panel = findChild(ui, "feriaBrowserPermissionDialog")
            const remember = findChild(ui, "feriaRememberPermission")
            const refuse = findChild(ui, "feriaRequestCancel")
            const allow = findChild(ui, "feriaRequestAccept")
            function state() { return profile.queryPermission(page.url, kind).state }
            function records() {
                return profile.listPermissionsForOrigin(page.url).filter(p => p.permissionType === kind).length
            }
            // Request only a nonexistent face. No user fonts, clipboard
            // contents, location or media device are needed for this test.
            verify(js(page, `(() => {
                document.body.innerHTML = '<button id=fonts style="position:absolute;left:10px;top:10px;width:150px;height:50px">Test</button>';
                fonts.onclick = () => {
                    window.fontResult = "pending";
                    window.queryLocalFonts({postscriptNames:["Feria-Permission-Fixture-Nonexistent"]})
                        .then(() => { window.fontResult = "done" }, e => { window.fontResult = e.name });
                };
                return typeof window.queryLocalFonts === "function";
            })()`))
            function request() {
                page.forceActiveFocus()
                tryCompare(page, "activeFocus", true)
                js(page, "window.fontResult = 'ready'")
                page.Window.window.update()
                verify(waitForRendering(page))
                mouseClick(page, 75, 32)
            }
            function review(choice, save) {
                request()
                tryVerify(() => ui.current?.kind === "permission" && panel.opened)
                compare(ui.current.request.permissionType, kind)
                compare(ui.current.origin, page.siteOrigin)
                verify(remember.visible && !remember.checked)
                compare(remember.text.includes("private"), data.temporary)
                compare(allow.text, "Allow now")
                compare(refuse.text, "Not now")
                tryCompare(refuse, "activeFocus", true)
                page.Window.window.update()
                verify(waitForRendering(stage))
                if (save) {
                    mouseClick(remember)
                    tryCompare(remember, "checked", true)
                    compare(refuse.text, "Block")
                    compare(allow.text, "Allow")
                }
                if (choice === "no")
                    shot("permission-" + (data.temporary ? "private" : "regular") + (save ? "-saved" : ""))
                if (choice === "escape") keyClick(Qt.Key_Escape)
                else mouseClick(choice === "yes" ? allow : refuse)
                tryVerify(() => !ui.current && !panel.visible)
                tryVerify(() => js(page, "window.fontResult") === "done")
            }
            compare(state(), WebEnginePermission.State.Ask)
            for (const choice of ["escape", "no", "yes"]) {
                review(choice, choice === "escape")
                tryCompare(ui, "current", null)
                compare(state(), WebEnginePermission.State.Ask)
                compare(records(), 0)
            }
            for (const choice of ["yes", "no"]) {
                review(choice, true)
                compare(state(), choice === "yes" ? WebEnginePermission.State.Granted : WebEnginePermission.State.Denied)
                compare(records(), 1)
                request()
                tryVerify(() => js(page, "window.fontResult") === "done")
                verify(!ui.current)
                compare(ui.resetSitePermissions(), 1)
                compare(state(), WebEnginePermission.State.Ask)
            }
        }
        function test_sharedPermissionDecision_data() {
            return [{tag:"shared", same:true}, {tag:"private", same:false}]
        }
        function test_sharedPermissionDecision(data) {
            const desk = detachedPage("/second", !data.same)
            const main = deck.activeBrowser
            const side = desk.page
            compare(main.profile === side.profile, data.same)
            const kind = WebEnginePermission.PermissionType.LocalFontsAccess
            const other = WebEnginePermission.PermissionType.ClipboardReadWrite
            // Drive the real profile permission handles. No clipboard read.
            function permission(page, type) { return page.profile.queryPermission(page.url, type) }
            function issue(page, type) {
                const request = permission(page, type)
                verify(request.isValid)
                page.browserRequests.enqueue("permission", request, request.origin)
            }
            const first = main.browserRequests
            const second = side.browserRequests
            issue(main, kind)
            issue(main, kind)
            issue(main, other)
            issue(side, kind)
            compare(first.pending.length, 2)
            const old = first.current.id
            verify(second.answer(second.current.id, true, "", -1, true))
            compare(permission(side, kind).state, WebEnginePermission.State.Granted)
            if (!data.same) {
                compare(first.current.id, old)
                compare(first.pending.length, 2)
                compare(permission(main, kind).state, WebEnginePermission.State.Ask)
                verify(first.answer(old, false))
            }
            tryVerify(() => first.current?.request.permissionType === other)
            compare(first.pending.length, 0)
            verify(!first.answer(old, false, "", -1, true))
            first.cancelPending()
            compare(permission(main, other).state, WebEnginePermission.State.Ask)
            compare(permission(side, kind).state, WebEnginePermission.State.Granted)
            permission(side, kind).reset()
        }
        function test_mouseHistory_data() {
            return [{tag:"main"}, {tag:"window", separate:true}]
        }
        function test_mouseHistory(data) {
            const desk = data.separate ? detachedPage("/mouse-first", false) : null
            const page = desk ? desk.page : webPage("/mouse-first")
            const id = page.accountSessionId
            const original = Sessions.activeId
            const other = desk ? deck.activeBrowser : null
            function hop(path, action) {
                const before = page.navigationGeneration
                waitForRendering(page)
                action()
                tryVerify(() => page.navigationGeneration > before && page.documentReady && !page.loading
                    && !page.replacementLoadPending && String(page.url) === FixtureUrl + path, 15000)
                tryVerify(() => Object.keys(page.pendingNavOps).length === 0)
                tryVerify(() => Sessions.get(id).target.url === FixtureUrl + path)
                compare(Sessions.activeId, original)
                if (other) compare(String(other.url), FixtureUrl + "/still-in-the-app")
            }
            const target = desk || host()
            hop("/mouse-second", () => target.navigate(FixtureUrl + "/mouse-second"))
            hop("/mouse-third", () => target.navigate(FixtureUrl + "/mouse-third"))
            const back = () => mouseClick(page, page.width/2, page.height/2, Qt.BackButton)
            const forward = () => mouseClick(page, page.width/2, page.height/2, Qt.ForwardButton)
            hop("/mouse-second", back)
            hop("/mouse-first", back)
            hop("/mouse-second", forward)
            hop("/mouse-third", forward)
            verify(!page.canGoForward)
        }
        function test_addressLabel() {
            const prefix = "Private  ·  "
            const domain = "not-example.co.uk:8080"
            const origin = "http://" + domain
            const url = prefix + origin + "/news?tag=<test>&part=\u202e"
            const item = createTemporaryObject(addressSample, stage,
                {caption:url, origin:origin, prefix:prefix, width:540, privateMode:true})
            verify(!!item)
            tryCompare(item, "text", prefix + origin + "/news?tag=%3Ctest%3E&part=%E2%80%AE")
            verify(item.hint.includes("&amp;part="))
            item.caption = prefix + origin + "/return?access_token=temporary"
            compare(item.text, prefix + origin + "/…")
            verify(!item.hint.includes("temporary"))
            item.caption = url
            for (let w = 55; w <= 420; w += 5) {
                item.width = w
                const shown = item.text.replace("\n", "")
                if (shown !== "Show URL") {
                    verify(shown.includes(domain), shown)
                    if (item.truncated) verify(item.fits(prefix + origin + "…"), shown)
                }
            }
            item.width = 120
            item.caption = prefix + "https://example.org/hello"
            item.origin = "https://example.org"
            verify(item.text.includes("example.org"))
            item.width = 105
            item.origin = "https://an-entire-label-that-cannot-fit.example.org"
            item.caption = prefix + item.origin + "/"
            compare(item.text, "Show URL")
            item.origin = ""
            item.caption = "about:blank"
            compare(item.text, "about:blank")
        }
        function test_addressShellKeys_data() {
            return [{tag:"main", desk:false}, {tag:"window", desk:true}]
        }
        function test_addressShellKeys(data) {
            const desk = data.desk ? detachedPage("/one", false) : null
            const page = data.desk ? desk.page : webPage("/one")
            const navigation = data.desk ? findChild(desk.contentItem, "feriaWindowToolbar") : null
            const field = data.desk ? findChild(findChild(navigation, "feriaBrowserAddressPanel").contentItem,
                "feriaBrowserAddress") : address()
            function edit() {
                keyClick(Qt.Key_L, Qt.ControlModifier)
                tryCompare(field, "activeFocus", true)
                field.text = "unsubmitted"
            }
            page.forceActiveFocus()
            tryCompare(page, "activeFocus", true)
            edit()
            keyClick(Qt.Key_K, Qt.ControlModifier)
            tryCompare(field, "text", "? ")
            keyClick(Qt.Key_F2)
            tryCompare(field, "text", "> ")
            keyClick(Qt.Key_Escape)
            tryCompare(field, "visible", false)
            edit()
            keyClick(Qt.Key_F, Qt.ControlModifier)
            tryCompare(page.pageTools, "findOpen", true)
            tryCompare(field, "visible", false)
            const find = findChild(data.desk ? desk.contentItem : host(), "feriaFindInput")
            tryCompare(find, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(page.pageTools, "findOpen", false)
            const before = Sessions.browsers().length
            edit()
            keyClick(Qt.Key_T, Qt.ControlModifier)
            tryVerify(() => Sessions.browsers().length === before + 1)
            tryCompare(data.desk ? desk : host(), data.desk ? "blank" : "newWebTab", true)
            edit()
            keyClick(Qt.Key_W, Qt.ControlModifier)
            tryVerify(() => Sessions.browsers().length === before)
            tryVerify(() => (data.desk ? desk.page : deck.activeBrowser) === page)
            tryCompare(field, "visible", false)
            compare(String(page.url), FixtureUrl + "/one")
        }
        function test_switchFromAddress_data() { return [{tag:"web", web:true}, {tag:"service", web:false}] }
        function test_switchFromAddress(data) {
            if (data.web) webPage("/first")
            else open("/first")
            const first = Sessions.activeId
            if (data.web) webPage("/last")
            else open("/last")
            const last = Sessions.activeId
            function switchFromField(key, target, backwards) {
                keyClick(Qt.Key_L, Qt.ControlModifier)
                tryCompare(address(), "activeFocus", true)
                address().text = "not submitted"
                keyClick(key, backwards ? Qt.ControlModifier | Qt.ShiftModifier : Qt.ControlModifier)
                tryCompare(world, "hostSessionId", target)
                tryCompare(address(), "visible", false)
                tryCompare(deck.activeBrowser, "activeFocus", true)
            }
            switchFromField(Qt.Key_1, first)
            switchFromField(Qt.Key_9, last)
            switchFromField(Qt.Key_Tab, first)
            switchFromField(Qt.Key_Tab, last, true)
            switchFromField(Qt.Key_PageUp, first)
            switchFromField(Qt.Key_PageDown, last)
            compare(String(deck.activeBrowser.url), FixtureUrl + "/last")
        }
        function test_addressAndNavigation() {
            const a = open("/a")
            open("/private", true)
            const b = open("/b")
            keyClick(Qt.Key_K, Qt.ControlModifier)
            tryCompare(address(), "activeFocus", true)
            compare(address().text, "? ")
            address().text = "@tabs "
            const suggestions = findChild(host(), "feriaAddressSuggestions")
            tryCompare(suggestions, "count", 1)
            keyClick(Qt.Key_Return)
            tryCompare(world, "hostSessionId", a)
            keyClick(Qt.Key_D, Qt.AltModifier)
            tryCompare(address(), "activeFocus", true)
            address().text = FixtureUrl + "/c"
            keyClick(Qt.Key_Return, Qt.AltModifier)
            tryCompare(world, "hostUrl", FixtureUrl + "/c")
            compare(Sessions.browsers().length, 4)
            compare(Sessions.get(a).target.url, FixtureUrl + "/a")
            verify(deck.activate(b))
            host().navigate(FixtureUrl + "/c")
            tryVerify(() => deck.activeBrowser.documentReady && String(deck.activeBrowser.url) === FixtureUrl + "/c", 15000)
            tryCompare(deck.activeBrowser, "canGoBack", true, 10000)
            host().showAddress(false)
            tryCompare(address(), "activeFocus", true)
            wait(200)
            shot("browser-wide")
            keyClick(Qt.Key_Escape)
            host().topEdgeRevealed = true
            mouseMove(findChild(host(), "feriaBrowserBack"))
            wait(160)
            mouseClick(findChild(host(), "feriaBrowserBack"), 16, 16, Qt.RightButton)
            const history = findChild(host(), "feriaPageHistory")
            tryCompare(history, "visible", true)
            tryVerify(() => history.contentItem.itemAtIndex(0) !== null)
            mouseClick(history.contentItem.itemAtIndex(0))
            tryVerify(() => String(deck.activeBrowser.url) === FixtureUrl + "/b", 10000)
            resize(800, 600)
            host().showAddress(false)
            wait(180)
            shot("browser-compact")
        }
    }
}
