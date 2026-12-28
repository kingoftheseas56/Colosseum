import QtQuick
import QtTest
import "../../qml/feria" as Feria

Item {
    id: scene
    width: 960; height: 640
    property var deck: null
    Component {
        id: deckFactory
        Feria.FeriaSessionDeck {
            anchors.fill: parent
            sessions: Sessions; accountStore: FeriaAccount; policy: FeriaBrowserPolicy
            displayed: true
        }
    }
    TestCase {
        name: "FeriaRestore"
        when: windowShown
        property int serial: 0
        function init() { Fixture.switchProfile("restore-v1-" + (++serial)) }
        function cleanup() {
            if (!scene.deck) return
            scene.deck.startQuiescence(false)
            tryCompare(scene.deck, "quiescing", false, 15000)
            scene.deck.destroy(); scene.deck = null
            wait(0)
        }
        function saved(path, provider) {
            return {providerId: provider || "mangaplus", providerName: "Fixture", mode: "read", url: FixtureUrl + path}
        }
        function create(savedRows) {
            verify(FeriaAccount.saveBrowserTabs(savedRows))
            scene.deck = deckFactory.createObject(scene)
            verify(scene.deck !== null)
            tryCompare(scene.deck, "ready", true)
        }
        function eligible(path, selected) {
            return Object.assign(saved(path, "browser"), {resumeOnOpen: true, selected: !!selected,
                                 mode: "browser", tabGroup: "Last session"})
        }
        function savedWindow(name, number, selected) {
            return Object.assign(eligible("/" + name), {restoreWindow:number, windowSelected:!!selected,
                windowRect:[-6000,-7000,630,441], workspace:"Project", tabGroup:"References"})
        }
        function restoredEntry(name) {
            const record = Sessions.browsers().find(row => row.target.url === FixtureUrl + "/" + name)
            verify(!!record, name)
            return scene.deck.entries[record.id]
        }
        function restartDeck() {
            scene.deck.persistTabs()
            scene.deck.startQuiescence(false)
            tryCompare(scene.deck, "quiescing", false, 20000)
            Fixture.switchProfile("alternate-" + serial)
            tryCompare(scene.deck, "ready", true, 20000)
            compare(Sessions.browsers().length, 0)
            compare(scene.deck.startupIds.length, 0)
            Fixture.switchProfile("restore-v1-" + serial)
            tryCompare(scene.deck, "ready", true, 20000)
        }
        function test_separateWindowsKeepTheirSelection() {
            failOnWarning(/TypeError|ReferenceError|Binding loop|Cannot read/)
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            const pinned = Object.assign(savedWindow("pinned", 1, false), {pinned:true})
            create([eligible("/main", true), pinned, savedWindow("first", 1, true),
                savedWindow("background", 1, false), savedWindow("second", 2, true)])
            compare(FeriaBrowserPolicy.runtimeViewCount, 0)
            verify(scene.deck.launchBrowser())
            const main = restoredEntry("main")
            const first = restoredEntry("first"), second = restoredEntry("second")
            const other = restoredEntry("background"), pin = restoredEntry("pinned")
            const host = first.hostWindow
            verify(!!host && !!second.hostWindow && second.hostWindow !== host)
            compare(main.sessionId, Sessions.activeId)
            verify(!main.hostWindow)
            compare(host.sessionId, first.sessionId)
            compare(host.tabCount, 3)
            compare(second.hostWindow.tabCount, 1)
            compare(remaining(host), 2)
            verify(!pin.browser && !other.browser)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 3, 15000)
            tryCompare(scene.deck, "restorableTabCount", 2, 20000)
            const area = FeriaBrowserPolicy.windowWorkArea(host)
            verify(host.x >= area.x && host.y >= area.y && host.width <= 630 && host.height <= 441)
            verify(host.selectTab(other.sessionId))
            tryCompare(scene.deck, "restorableTabCount", 1, 20000)
            compare(Sessions.activeId, main.sessionId)
            compare(host.page, other.browser)
            compare(remaining(host), 1)
            compare(host.page.profile, main.browser.profile)
            // A private window never contributes a page or an extra host.
            const hidden = scene.deck.openDesktopTab(true, FixtureUrl + "/private-start")
            verify(!!hidden)
            tryVerify(() => scene.deck.entries[hidden].browser?.documentReady, 15000)
            scene.deck.persistTabs()
            const snapshot = FeriaAccount.browserTabs
            compare(snapshot.length, 5)
            compare(snapshot.filter(r => r.selected).length, 1)
            compare(snapshot.find(r => r.selected).url, FixtureUrl + "/main")
            compare(snapshot.filter(r => r.windowSelected).length, 2)
            verify(snapshot.some(r => r.windowSelected && r.url === FixtureUrl + "/background"))
            restartDeck()
            compare(scene.deck.startupIds.length, 5)
            verify(scene.deck.launchBrowser())
            const restored = restoredEntry("background").hostWindow
            verify(!!restored)
            compare(restored.tabCount, 3)
            compare(restored.sessionId, restoredEntry("background").sessionId)
            compare(restoredEntry("main").sessionId, Sessions.activeId)
            compare(restored.tabStrip.records[0].id, restoredEntry("pinned").sessionId)
            compare(restored.tabStrip.records[1].id, restoredEntry("first").sessionId)
            compare(restored.tabStrip.records[2].id, restoredEntry("background").sessionId)
            verify(restoredEntry("second").hostWindow !== restored)
            verify(!restoredEntry("pinned").browser && !restoredEntry("first").browser)
            compare(remaining(restored), 2)
            compare(Sessions.browsers().length, 5)
            verify(Sessions.browsers().every(row => !row.target.privateBrowsing && !row.target.restoreWindow))
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 3, 20000)
            verify(scene.deck.closeTab(restoredEntry("pinned").sessionId))
            tryCompare(restored, "tabCount", 2)
            compare(remaining(restored), 1)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 3)
            verify(scene.deck.presentTab(restoredEntry("first").sessionId))
            tryCompare(restored, "sessionId", restoredEntry("first").sessionId)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 4)
        }
        function remaining(host) {
            return host.tabStrip.records.filter(row => scene.deck.entries[row.id].deferred).length
        }
        function test_inconsistentLayoutKeepsTabsTogetherInMain() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            const peer = Object.assign(savedWindow("peer", 1, true), {workspace:"Elsewhere"})
            create([savedWindow("test", 1), peer, savedWindow("invalid", 9)])
            verify(scene.deck.launchBrowser())
            compare(Sessions.browsers().length, 3)
            verify(Sessions.browsers().every(row => !scene.deck.entries[row.id].hostWindow))
            compare(scene.deck.unopenedTabCount, 2)
        }
        function test_manualRestoreKeepsTabsEmbedded() {
            create([savedWindow("a", 1), savedWindow("b", 1, true)])
            verify(scene.deck.restoreTabs("browser"))
            compare(Sessions.browsers().length, 2)
            verify(Sessions.browsers().every(row => !scene.deck.entries[row.id].hostWindow))
            compare(scene.deck.unopenedTabCount, 1)
        }
        function test_oneDetachedWindowSurvivesPartialSelection() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            // The previous main document is no longer eligible. Retain the
            // window's own selection, even if the final tab is in the back.
            create([savedWindow("front", 1, true), savedWindow("later", 1, false)])
            verify(scene.deck.launchBrowser())
            const first = restoredEntry("front"), next = restoredEntry("later")
            const host = first.hostWindow
            verify(!!host && host === next.hostWindow)
            compare(host.sessionId, first.sessionId)
            verify(!next.browser)
            tryVerify(() => first.browser?.documentReady, 15000)
            verify(scene.deck.closeTab(first.sessionId))
            tryCompare(host, "sessionId", next.sessionId)
            tryVerify(() => next.browser?.documentReady && host.live(), 15000)
            compare(String(host.page.url), FixtureUrl + "/later")
            host.closeWindow()
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 0, 15000)
            compare(Sessions.browsers().length, 0)
        }
        function test_closeRestoredWindowBeforeSwitching() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            create([eligible("/current", true), savedWindow("first", 1, true), savedWindow("unopened", 1)])
            verify(scene.deck.launchBrowser())
            const main = restoredEntry("current"), first = restoredEntry("first")
            const host = first.hostWindow
            tryVerify(() => host.live() && main.browser.documentReady && host.page.documentReady, 15000)
            verify(!restoredEntry("unopened").browser)
            host.closeWindow()
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1, 15000)
            compare(Sessions.browsers().length, 1)
            compare(Sessions.activeId, main.sessionId)
            verify(!FeriaAccount.browserHistory.some(row => row.url === FixtureUrl + "/unopened"))
        }
        function test_continueWithFullRestoreList() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            const pending = []
            for (let i = 0; i < 50; ++i) pending.push(eligible("/old-" + i))
            verify(FeriaAccount.saveBrowserRestoreOffers(pending))
            create([eligible("/first"), eligible("/focus", true)])
            compare(scene.deck.restorableTabCount, 50)
            compare(Sessions.browsers().length, 0)
            verify(scene.deck.launchBrowser())
            compare(Sessions.browsers().length, 2)
            compare(Sessions.get(Sessions.activeId).target.url, FixtureUrl + "/focus")
            verify(!restoredEntry("first").browser)
            tryCompare(scene.deck, "restorableTabCount", 49, 15000)
            compare(FeriaAccount.browserHistory.length, 1)
            verify(scene.deck.restoreSource.some(row => row.url === FixtureUrl + "/first"))
            verify(!scene.deck.restoreSource.some(row => row.url === FixtureUrl + "/focus"))
        }
        function test_explicitLaunchLoadsSelectedPageOnly() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            verify(FeriaAccount.saveBrowserRestoreOffers([eligible("/old-failed")]))
            create([eligible("/first"), Object.assign(eligible("/focus", true), {pinned: true}),
                    eligible("/first"), saved("/manual", "browser"), saved("/provider"),
                    eligible("/sign-in"), eligible("/?code=xyz"),
                    Object.assign(eligible("/secret"), {privateBrowsing: true})])
            wait(150)
            compare(Sessions.browsers().length, 0)
            compare(scene.deck.startupIds.length, 3)
            compare(scene.deck.restorableTabCount, 6)
            verify(scene.deck.launchBrowser())
            const rows = Sessions.browsers()
            compare(rows.length, 3)
            verify(rows.every(row => row.target.providerId === "browser" && !row.target.privateBrowsing))
            const chosen = Sessions.get(Sessions.activeId)
            compare(chosen.target.url, FixtureUrl + "/focus")
            compare(chosen.target.tabGroup, "Last session")
            verify(chosen.target.pinned)
            tryCompare(scene.deck, "restorableTabCount", 5, 15000)
            tryCompare(scene.deck, "unopenedTabCount", 2)
            tryCompare(FeriaBrowserPolicy, "runtimeViewCount", 1)
            compare(FeriaAccount.browserHistory.length, 1)
            const peers = rows.filter(row => row.id !== chosen.id)
            verify(peers[0].id !== peers[1].id && peers[0].target.url === peers[1].target.url)
            verify(scene.deck.launchBrowser())
            compare(Sessions.activeId, chosen.id)
            compare(Sessions.browsers().length, 3)
            verify(scene.deck.activate(peers[1].id))
            tryCompare(scene.deck, "restorableTabCount", 4, 15000)
            tryCompare(scene.deck, "unopenedTabCount", 1)
            scene.deck.persistTabs()
            const next = FeriaAccount.browserTabs
            compare(next.length, 3)
            verify(next.every(row => row.resumeOnOpen))
            compare(next.filter(row => row.selected).length, 1)
            compare(next.find(row => row.selected).restoreId, peers[1].id)
            verify(next.some(row => row.restoreId === peers[0].target.restoreId))
            verify(scene.deck.restoreSource.some(row => row.url === FixtureUrl + "/old-failed"))
            verify(scene.deck.restoreSource.some(row => row.url === FixtureUrl + "/provider"))
        }
        function test_workspacesRestoreIndependently() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            create([eligible("/both"), Object.assign(eligible("/both", true), {workspace:"Morning"}),
                    Object.assign(eligible("/evening"), {workspace:"Evening"})])
            verify(scene.deck.launchBrowser())
            tryCompare(scene.deck, "activeWorkspace", "Morning")
            tryCompare(scene.deck, "unopenedTabCount", 2)
            tryCompare(scene.deck, "restorableTabCount", 2, 15000)
            const rows = Sessions.browsers()
            const main = rows.find(row => !row.target.workspace)
            verify(main && main.id !== Sessions.activeId)
            verify(scene.deck.activate(main.id))
            tryCompare(scene.deck, "activeWorkspace", "")
            tryCompare(scene.deck, "restorableTabCount", 1, 15000)
            compare(scene.deck.restoreSource[0].workspace, "Evening")
            const last = rows.find(row => row.target.workspace === "Evening")
            verify(scene.deck.activate(last.id))
            tryCompare(scene.deck, "activeWorkspace", "Evening")
            tryCompare(scene.deck, "restorableTabCount", 0, 15000)
            scene.deck.persistTabs()
            const saved = FeriaAccount.browserTabs
            compare(saved.length, 3)
            compare(saved.find(row => row.selected).workspace, "Evening")
        }
        function test_unchangedPagesCanContinueOnSuccessiveRuns() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            create([eligible("/same", true)])
            const account = "restore-v1-" + serial
            for (let i = 0; i < 3; ++i) {
                compare(scene.deck.startupIds.length, 1)
                verify(scene.deck.launchBrowser())
                tryCompare(scene.deck, "restorableTabCount", 0, 15000)
                compare(String(scene.deck.activeBrowser.url), FixtureUrl + "/same")
                scene.deck.persistTabs()
                const nextId = Sessions.activeId
                compare(FeriaAccount.browserTabs[0].restoreId, nextId)
                scene.deck.startQuiescence(false)
                tryCompare(scene.deck, "quiescing", false, 15000)
                Fixture.switchProfile("alternate-" + serial)
                tryCompare(scene.deck, "ready", true, 15000)
                compare(scene.deck.startupIds.length, 0)
                Fixture.switchProfile(account)
                tryCompare(scene.deck, "ready", true, 15000)
                compare(scene.deck.startupIds[0], nextId)
                compare(scene.deck.restorableTabCount, 1)
                compare(Sessions.browsers().length, 0)
            }
        }
        function test_privateLaunchDoesNotConsumeStartup() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            create([eligible("/normal", true)])
            const privateId = scene.deck.openWebTab(true, true, FixtureUrl + "/secret")
            verify(!!privateId)
            tryVerify(() => scene.deck.activeBrowser?.documentReady, 15000)
            scene.deck.persistTabs()
            compare(FeriaAccount.browserTabs.length, 0)
            compare(scene.deck.restorableTabCount, 1)
            verify(scene.deck.launchBrowser())
            verify(Sessions.activeId !== privateId)
            tryCompare(scene.deck, "restorableTabCount", 0, 15000)
            compare(String(scene.deck.activeBrowser.url), FixtureUrl + "/normal")
            verify(!scene.deck.activeBrowser.profile.offTheRecord)
            compare(Sessions.browsers().length, 2)
        }
        function test_dismissedAndLegacyPagesStayParked() {
            verify(FeriaAccount.setBrowserPreference("browserStartup", "continue"))
            create([saved("/legacy", "browser"), eligible("/dismissed", true)])
            verify(scene.deck.dismissRestoreTabs("browser"))
            verify(scene.deck.launchBrowser())
            compare(Sessions.browsers().length, 1)
            compare(Sessions.get(Sessions.activeId).target.url, "about:blank")
            compare(scene.deck.restorableTabCount, 0)
        }
        function test_startupGroupWithoutAnActiveTab() {
            const result = FeriaAccount.saveBrowserGroup(FeriaAccount.browserGeneration, "", "Evening",
                [saved("/one", "browser"), saved("/two", "browser")])
            verify(result.ok)
            verify(FeriaAccount.setBrowserPreference("browserStartup", "group:" + result.id))
            create([])
            compare(Sessions.browsers().length, 0)
            verify(scene.deck.launchBrowser())
            tryVerify(() => scene.deck.activeBrowser?.documentReady, 15000)
            compare(String(scene.deck.activeBrowser.url), FixtureUrl + "/one")
            compare(Sessions.browsers().length, 2)
            compare(scene.deck.unopenedTabCount, 1)
            verify(scene.deck.launchBrowser())
            compare(Sessions.browsers().length, 2)
        }
        function test_failedLoadKeepsOfferAndRetryReusesSpace() {
            create([saved("/broken")])
            compare(scene.deck.restorableTabCount, 1)
            scene.deck.restoreTabs("mangaplus")
            compare(Sessions.browsers().length, 1)
            var id = Sessions.browsers()[0].id
            tryVerify(function() { return scene.deck.entries[id].errorText.length > 0 }, 15000)
            compare(scene.deck.restorableTabCount, 1, "Failed navigation must remain offered")
            scene.deck.restoreTabs("mangaplus")
            compare(Sessions.browsers().length, 1, "Retry must reuse the existing failed space")
        }
        function test_realLoadConsumesOnlyItsAppOffer() {
            create([saved("/a"), saved("/b", "ytmusic")])
            scene.deck.restoreTabs("mangaplus")
            compare(Sessions.browsers().length, 1, "An app restores only its own spaces")
            tryCompare(scene.deck, "restorableTabCount", 1, 15000)
            compare(scene.deck.restoreSource[0].providerId, "ytmusic")
            compare(FeriaAccount.browserRestoreOffers.length, 1)
        }
        function test_duplicateUrlsRemainSeparateSpaces() {
            create([saved("/a"), saved("/a")])
            scene.deck.restoreTabs("mangaplus")
            compare(Sessions.browsers().length, 2)
            tryCompare(scene.deck, "restorableTabCount", 0, 15000)
        }
        function test_pendingDuplicateDoesNotMatchSuccessfulSibling() {
            create([saved("/a"), saved("/a")])
            var pending = scene.deck.restoreSource[1]
            scene.deck.restoreTabs("mangaplus")
            tryCompare(scene.deck, "restorableTabCount", 0, 15000)
            var records = Sessions.browsers()
            var failed = records.find(function(row) { return row.target.restoreId === pending.restoreId })
            verify(failed !== undefined)
            scene.deck.browserForSession(failed.id).renderProcessTerminated(1, 9)
            verify(FeriaAccount.saveBrowserRestoreOffers([pending]))
            scene.deck.restoreTabs("mangaplus")
            compare(Sessions.activeId, failed.id, "Retry must raise the exact duplicate that lost its renderer")
            compare(Sessions.browsers().length, 2)
            tryCompare(scene.deck, "restorableTabCount", 0, 15000)
        }
        function test_legacyPreferenceNeverRestoresAutomatically() {
            verify(FeriaAccount.setBrowserPreference("restoreTabs", true))
            create([saved("/a")])
            wait(300)
            compare(Sessions.browsers().length, 0)
            compare(scene.deck.restorableTabCount, 1)
        }
        function test_currentSnapshotDoesNotEraseDurableOffer() {
            create([saved("/broken")])
            var id = Sessions.openBrowser(saved("/a"), true)
            tryVerify(function() { var p=scene.deck.browserForSession(id); return p && p.documentReady && !p.loading }, 15000)
            scene.deck.persistTabs()
            compare(scene.deck.restoreSource[0].url, FixtureUrl + "/broken")
            compare(FeriaAccount.browserRestoreOffers[0].url, FixtureUrl + "/broken")
            verify(scene.deck.dismissRestoreTabs("mangaplus"))
            compare(FeriaAccount.browserRestoreOffers.length, 0)
        }
    }
}
