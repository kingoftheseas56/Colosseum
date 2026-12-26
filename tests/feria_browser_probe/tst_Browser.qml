import QtQuick
import QtQuick.Window
import QtTest
import QtWebEngine
import "../../qml/feria" as Feria

// Exercise the actual host with the native runtime, session registry, account
// and loopback WebEngine pages. Like Main, place web content below the host.
Item {
    id: stage
    width: 1280
    height: 720
    Rectangle { anchors.fill: parent; color: "#101117" }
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
        function test_reorderGroupsAndModeSwitch() {
            const a = open("/first")
            const secret = open("/sensitive-title", true)
            const b = open("/second")
            const c = open("/third")
            host().topEdgeRevealed = true
            const tabs = findChild(host(), "feriaTabStrip")
            tryCompare(tabs, "count", 3)
            function button(id) { return findChild(host(), "feriaStripTab_" + id) }
            tryVerify(() => !!button(a) && !!button(c))
            wait(200)
            verify(!button(secret))
            const initial = deck.browserForSession(a)
            const from = button(a)
            mouseDrag(from, 48, 18, Math.round(2 * (from.width + 4)), 0, Qt.LeftButton)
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
            tryVerify(() => page.profile.filterActive)
            fetchResult(page, "blocked")
            verify(FeriaBrowserPolicy.blockedRequestCount(page.profile) > 0)
            const dialog = privacy()
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            waitForRendering(stage)
            const allow = findChild(dialog.contentItem, "feriaSite_allowTrackers")
            verify(allow && allow.visible)
            mouseClick(allow)
            tryVerify(() => !!page.siteOptions.allowTrackers)
            dialog.close()
            fetchResult(page, "ok")
            open("/filters", true)
            const temporary = deck.activeBrowser
            verify(temporary.profile.filterActive)
            fetchResult(temporary, "blocked")
            verify(temporary.changeSite(temporary.siteOrigin, FeriaAccount.browserGeneration, {allowTrackers:true}))
            fetchResult(temporary, "ok")
            verify(deck.activate(regular))
            verify(FeriaAccount.setBrowserSite(FeriaAccount.browserGeneration, FixtureUrl, {}))
            fetchResult(page, "blocked")
            verify(FeriaAccount.setBrowserPreference("blockTrackers", false))
            tryVerify(() => !page.profile.filterActive && !temporary.profile.filterActive)
            fetchResult(page, "ok")
        }
        function test_preferencesAndCookies() {
            const a = open("/prefs")
            const page = deck.activeBrowser
            compare(page.freezeDelay, 30000)
            host().showBrowserTools("settings")
            tryCompare(menu(), "opened", true)
            waitForRendering(stage)
            const settings = tool("feriaBrowserPreferences")
            const thirdParty = tool("feriaThirdPartyCookies")
            mouseClick(thirdParty)
            tryCompare(deck.sharedProfile, "cookieFilterActive", true)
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
            verify(temporary.profile.cookieFilterActive)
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
        function reader() { return findChild(host(), "feriaReader") }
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
            keyClick(Qt.Key_F9)
            tryCompare(r, "opened", true)
            tryCompare(r, "loading", false, 10000)
            verify(r.article.includes("Comet in Feria."))
            verify(r.article.includes("<em>Plain text</em>"))
            for (const ignored of ["Open popup tab", "No passwords", "Navigation should be hidden", "Hidden text", "Invisible", "Editable draft"])
                verify(!r.article.includes(ignored), ignored)
            verify(!r.selectionOnly)
            verify(!page.pageTools.active)
            const body = findChild(r.contentItem, "feriaReaderText")
            compare(body.textFormat, TextEdit.PlainText)
            tryCompare(body, "activeFocus", true)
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
            keyClick(Qt.Key_L, Qt.ControlModifier)
            tryVerify(() => address().activeFocus && page.height <= height - 52)
            address().text = "@bookmarks walk"
            tryVerify(() => page.height < height - 90)
            const popup = findChild(host(), "feriaBrowserAddressPanel")
            compare(Math.round(popup.contentItem.mapToItem(null, 0, 0).y + popup.contentItem.height + popup.bottomPadding),
                    Math.round(deck.y))
            tryVerify(() => Math.abs(js(page, "window.innerWidth") - page.width) < 2)
            wait(120)
            shot("address-lane")
            keyClick(Qt.Key_Escape)
            tryCompare(page, "height", height)
            compare(js(page, "window.libraryMarker"), 67)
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
            mouseClick(toggle)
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
            mouseClick(tool("feriaBookmarkShortcut"))
            mouseClick(tool("feriaBrowserBookmarkEditSave"))
            menu().close()
            tryCompare(list, "count", 6)
            verify(FeriaAccount.isBrowserBookmarked(FixtureUrl + "/visit/6"))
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
                waitForRendering(stage)
                mouseClick(button)
                tryCompare(menu(), "section", "sites")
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
        function test_siteSettingsAndPrivateBoundary() {
            const a = open("/site-a")
            const regular = deck.activeBrowser
            const dialog = privacy()
            compare(regular.siteOrigin, FixtureUrl)
            verify(regular.settings.javascriptEnabled)
            dialog.showSite()
            tryCompare(dialog, "opened", true)
            const noScripts = findChild(dialog.contentItem, "feriaSite_noScripts")
            verify(noScripts && noScripts.visible)
            mouseClick(noScripts)
            tryCompare(regular.settings, "javascriptEnabled", false)
            verify(FeriaAccount.browserSites[FixtureUrl].noScripts)
            regular.zoomFactor = 1.25
            tryCompare(regular, "zoomFactor", 1.25)
            waitForRendering(stage)
            mouseClick(findChild(dialog.contentItem, "feriaRememberZoom"))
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
