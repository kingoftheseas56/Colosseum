import QtQuick
import QtTest
import QtWebEngine
import "../../qml/feria" as Feria

Item {
    id: stage
    width: 900; height: 700
    Item {
        id: browser
        property bool closingSession: false
        property string providerId: "browser"
        property bool temporarySettings: false
        property bool documentReady: true
        property bool fullScreenActive: false
        property bool rendererLost: false
        property bool secondaryPane: false
        readonly property string siteOrigin: requests.originLabel(url)
        property url url: "https://page.example/start"
        property string printed: ""
        property string accountSessionId: "session-a"
        property string accountVisitToken: "visit-a"
        property var profile: profile
        signal permissionRequested(var permission)
        signal desktopMediaRequested(var request)
        signal certificateError(var error)
        signal selectClientCertificate(var selection)
        signal webAuthUxRequested(var request)
        signal authenticationDialogRequested(var request)
        signal javaScriptDialogRequested(var request)
        signal fileDialogRequested(var request)
        signal fileSystemAccessRequested(var request)
        signal navigationRequested(var request)
        signal windowCloseRequested()
        signal printRequested()
        signal pdfPrintingFinished(string path, bool success)
        function printToPdf(path) { printed = path }
    }
    QtObject {
        id: profile
        property bool offTheRecord: false
        property string queriedOrigin: ""
        property var originPermissions: []
        function listPermissionsForOrigin(url) { queriedOrigin = String(url); return originPermissions }
        signal downloadRequested(var request)
    }
    QtObject {
        id: store
        property var browserDownloadHistory: []
        property var grants: ({})
        property int nextGrant: 0
        property int browserGeneration: 0
        property int writeAttempts: 0
        property bool visitLive: true
        function authorizeBrowserDownload(sessionId, visitToken) {
            if (!visitLive || sessionId !== "session-a" || visitToken !== "visit-a") return ""
            var token = "grant-" + (++nextGrant)
            var next = Object.assign({}, grants)
            next[token] = {epoch: browserGeneration, sessionId: sessionId, visitToken: visitToken}
            grants = next
            return token
        }
        function cancelBrowserDownload(token) {
            if (!grants[token]) return false
            var next = Object.assign({}, grants)
            delete next[token]
            grants = next
            return true
        }
        function recordBrowserDownload(record) {
            ++writeAttempts
            var grant = grants[record.downloadToken]
            if (!grant || grant.epoch !== browserGeneration) return false
            browserDownloadHistory = browserDownloadHistory.concat([record])
            cancelBrowserDownload(record.downloadToken)
            return true
        }
    }
    Feria.FeriaBrowserRequests { id: requests; browser: browser }
    Feria.FeriaBrowserDownloads { id: downloads; profile: profile; accountStore: store }
    SignalSpy { id: notices; target: requests; signalName: "message" }
    ListModel {
        id: screenSources
        ListElement { display: "Display 1" }
        ListElement { display: "Display 2" }
    }
    ListModel {
        id: windowSources
        ListElement { display: "Document window" }
        ListElement { display: "Meeting window" }
    }
    Component {
        id: downloadMock
        QtObject {
            property string downloadDirectory: "C:/Downloads"
            property string downloadFileName: "report (1).pdf"
            property string url: "https://files.example/report.pdf"
            property string mimeType: "application/pdf"
            property real receivedBytes: 0
            property real totalBytes: 120
            property int state: WebEngineDownloadRequest.DownloadRequested
            property bool isPaused: false
            property var view: browser
            readonly property bool isFinished: state === WebEngineDownloadRequest.DownloadCompleted || state === WebEngineDownloadRequest.DownloadCancelled
            property int accepted: 0
            property int canceled: 0
            function accept() { accepted++; state = WebEngineDownloadRequest.DownloadInProgress }
            function cancel() { canceled++; state = WebEngineDownloadRequest.DownloadCancelled }
            function pause() { isPaused = true }
            function resume() { isPaused = false; state = WebEngineDownloadRequest.DownloadInProgress }
        }
    }
    Component {
        id: webAuthMock
        QtObject {
            property int state: WebEngineWebAuthUxRequest.WebAuthUxState.SelectAccount
            property string relyingPartyId: "login.example"
            property var userNames: ["first@example", "second@example"]
            property var pinRequest: ({reason: WebEngineWebAuthUxRequest.PinEntryReason.Challenge,
                minPinLength: 4, error: WebEngineWebAuthUxRequest.PinEntryError.NoError, remainingAttempts: 3})
            property int requestFailureReason: WebEngineWebAuthUxRequest.RequestFailureReason.Timeout
            property string selectedAccount: ""
            property string selectedPin: ""
            property int canceled: 0
            property int retried: 0
            function setSelectedAccount(name) { selectedAccount = name }
            function setPin(pin) { selectedPin = pin }
            function cancel() { canceled++; state = WebEngineWebAuthUxRequest.WebAuthUxState.Cancelled }
            function retry() { retried++; state = WebEngineWebAuthUxRequest.WebAuthUxState.NotStarted }
        }
    }
    TestCase {
        name: "FeriaBrowserRequests"
        when: windowShown
        function permission(origin) {
            return {origin: origin, permissionType: WebEnginePermission.PermissionType.Geolocation,
                isValid: true, granted: 0, denied: 0,
                grant: function() { this.granted++ }, deny: function() { this.denied++ }}
        }
        function init() {
            browser.visible = true; browser.closingSession = false
            browser.providerId = "browser"; browser.temporarySettings = false
            browser.secondaryPane = false; browser.documentReady = true
            browser.fullScreenActive = false; browser.rendererLost = false
            requests.screenAccess.replaced()
            browser.url = "https://page.example/start"
            requests.cancelPending(); notices.clear()
            downloads.retire(); downloads.profile = profile; downloads.accountStore = store
            downloads.active = true; downloads.privateBrowsing = false
            profile.offTheRecord = false; store.browserDownloadHistory = []
            store.grants = ({}); store.nextGrant = 0; store.browserGeneration = 0; store.visitLive = true
            store.writeAttempts = 0
            profile.queriedOrigin = ""; profile.originPermissions = []
            browser.accountSessionId = "session-a"; browser.accountVisitToken = "visit-a"
        }
        function cleanup() { requests.cancelPending(); downloads.retire() }
        function permissionWithStorage(origin) {
            const item = permission(origin)
            item.resets = 0
            item.reset = function() { this.resets++ }
            item.isPersistent = function(type) { return type === WebEnginePermission.PermissionType.Geolocation }
            return item
        }
        function test_remember_only_follows_an_explicit_choice_data() {
            return ["hidden", "navigation", "closing", "crash"].map(tag => ({ tag: tag }))
        }
        function test_remember_only_follows_an_explicit_choice(data) {
            const first = permissionWithStorage("https://frame.example/")
            const second = permissionWithStorage("https://frame.example:8443/")
            browser.permissionRequested(first)
            browser.permissionRequested(second)
            const old = requests.current.id
            const box = findChild(requests, "feriaRememberPermission")
            tryCompare(box, "visible", true)
            box.checked = true
            if (data.tag === "hidden") browser.visible = false
            else if (data.tag === "navigation") browser.navigationRequested({isMainFrame:true})
            else if (data.tag === "crash") browser.rendererLost = true
            else browser.closingSession = true
            compare(requests.current, null)
            compare(requests.pending.length, 0)
            for (const item of [first, second]) {
                compare(item.granted, 0)
                compare(item.denied, 1)
                compare(item.resets, 1)
            }
            verify(!requests.answer(old, true, "", -1, true))
            verify(!box.checked)
        }
        function test_permission_key_keeps_different_ports_and_transient_types() {
            const first = permissionWithStorage("https://frame.example/")
            const second = permissionWithStorage("https://frame.example:8443/")
            const media = permissionWithStorage(first.origin)
            media.permissionType = WebEnginePermission.PermissionType.MediaVideoCapture
            for (const item of [first, second, media]) browser.permissionRequested(item)
            verify(requests.answer(requests.current.id, true))
            compare(first.granted, 1)
            compare(first.resets, 1)
            tryVerify(() => requests.current?.request === second)
            verify(requests.answer(requests.current.id, false, "", -1, true))
            compare(second.denied, 1)
            compare(second.resets, 0)
            tryVerify(() => requests.current?.request === media)
            verify(!requests.rememberable)
            verify(requests.answer(requests.current.id, false))
            compare(media.denied, 1)
            compare(media.resets, 0)
        }
        function test_permission_uses_request_origin_and_owner() {
            var first = permission("https://frame.example/"), second = permission("https://other.example/")
            browser.permissionRequested(first); browser.permissionRequested(second)
            compare(requests.current.origin, "https://frame.example")
            requests.answer(requests.current.id, true)
            compare(first.granted, 1); compare(second.granted, 0)
            tryVerify(function() { return requests.current !== null })
            compare(requests.current.origin, "https://other.example")
            requests.answer(requests.current.id, false)
            compare(second.denied, 1)
        }
        function test_origin_labels_hide_credentials_and_keep_host_scheme_port() {
            compare(requests.originLabel("HTTPS://trusted.example:secret@actual.example:8443/path?q=1#part"), "https://actual.example:8443")
            compare(requests.originLabel("https://[::1]:8443?secret=yes"), "https://[::1]:8443")
            compare(requests.certificateHostLabel("user:secret@actual.example:443"), "actual.example:443")
            var request = permission("https://user:secret@actual.example:8443/")
            browser.permissionRequested(request)
            compare(requests.current.origin, "https://actual.example:8443")
        }
        function test_navigation_cancels_queue_and_fences_old_answer() {
            var old = permission("https://old.example"), queued = permission("https://queued.example")
            browser.permissionRequested(old); browser.permissionRequested(queued)
            var oldId = requests.current.id
            browser.navigationRequested({isMainFrame: false})
            compare(old.denied, 0)
            browser.navigationRequested({isMainFrame: true})
            compare(old.denied, 1); compare(queued.denied, 1)
            var fresh = permission("https://fresh.example")
            browser.permissionRequested(fresh)
            compare(requests.answer(oldId, true), false)
            compare(fresh.granted, 0); compare(old.granted, 0)
        }
        function test_close_denies_prompt_and_future_requests() {
            var current = permission("https://current.example")
            browser.permissionRequested(current)
            browser.closingSession = true
            compare(current.denied, 1); compare(requests.current, null)
            var next = permission("https://next.example")
            browser.permissionRequested(next)
            compare(next.denied, 1); compare(next.granted, 0)
        }
        function test_invalid_permission_cannot_be_granted() {
            var request = permission("https://site.example")
            browser.permissionRequested(request); request.isValid = false
            requests.answer(requests.current.id, true)
            compare(request.granted, 0)
        }
        function test_reset_site_permissions_uses_full_native_origin_lookup() {
            browser.url = "https://page.example:8443/path?q=1"
            var row = {isValid: true, resets: 0, reset: function() { this.resets++ }}
            var invalid = {isValid: false, resets: 0, reset: function() { this.resets++ }}
            profile.originPermissions = [row, invalid]
            compare(requests.currentSitePermissions().length, 2)
            compare(profile.queriedOrigin, "https://page.example:8443/path?q=1")
            compare(requests.resetSitePermissions(), 1)
            compare(row.resets, 1); compare(invalid.resets, 0)
            verify(notices.signalArguments[0][0].indexOf("https://page.example:8443") >= 0)
        }
        function desktop() {
            return {screensModel: screenSources, windowsModel: windowSources, selected: -1, canceled: 0,
                selectScreen: function(index) { this.selected = index.row },
                selectWindow: function(index) { this.selected = 10 + index.row },
                cancel: function() { this.canceled++ }}
        }
        function capture(origin, audio) {
            const p = permission(origin || "https://page.example/")
            p.permissionType = audio ? WebEnginePermission.PermissionType.DesktopAudioVideoCapture
                                     : WebEnginePermission.PermissionType.DesktopVideoCapture
            p.resets = 0
            p.reset = function() { this.resets++ }
            return p
        }
        function pickerButton(name) {
            const dialog = findChild(requests, "feriaBrowserPermissionDialog")
            tryCompare(dialog, "opened", true)
            waitForRendering(stage)
            const item = findChild(dialog.contentItem, name)
            verify(!!item && item.visible, name)
            return item
        }
        function choose(name) {
            const request = desktop()
            verify(requests.screenAccess.enableOnce())
            browser.desktopMediaRequested(request)
            compare(request.selected, -1)
            const accept = pickerButton("feriaRequestAccept")
            verify(!accept.enabled)
            const option = pickerButton(name)
            mouseClick(option)
            tryCompare(accept, "enabled", true)
            verify(option.selected)
            compare(request.selected, -1)
            waitForRendering(stage)
            mouseClick(accept)
            compare(request.canceled, 0)
            return request
        }
        function test_desktop_explicit_source_and_permission_data() {
            return [{tag:"window", name:"feriaShareWindow_1", row:11, audio:false},
                    {tag:"display", name:"feriaShareScreen_0", row:0, audio:true}]
        }
        function test_desktop_explicit_source_and_permission(data) {
            const request = choose(data.name)
            compare(request.selected, data.row)
            const second = desktop()
            browser.desktopMediaRequested(second)
            compare(second.canceled, 1)
            const p = capture("", data.audio)
            browser.permissionRequested(p)
            const allow = pickerButton("feriaRequestAccept")
            compare(p.granted, 0)
            verify(requests.promptText().includes("https://page.example"))
            verify(requests.promptText().includes(data.audio ? "Display 1" : "Meeting window"))
            compare(requests.promptText().includes("audio"), data.audio)
            compare(allow.text, data.audio ? "Share screen" : "Share window")
            mouseClick(allow)
            compare(p.granted, 1)
            compare(p.resets, 1)
            compare(requests.screenAccess.allowedOrigin, "https://page.example")
            verify(!requests.screenAccess.armed)
            verify(!requests.screenAccess.enableOnce())
            const again = capture()
            browser.permissionRequested(again)
            compare(again.denied, 1)
            browser.visible = false
            browser.url = "https://page.example/meeting#slide"
            compare(requests.screenAccess.allowedOrigin, "https://page.example")
            requests.screenAccess.replaced()
            compare(requests.screenAccess.allowedOrigin, "")
        }
        function test_desktop_requires_explicit_source_then_navigation_cancels() {
            const blocked = desktop()
            browser.desktopMediaRequested(blocked)
            compare(blocked.canceled, 1)
            const unsolicited = capture()
            browser.permissionRequested(unsolicited)
            compare(unsolicited.denied, 1)
            verify(requests.screenAccess.enableOnce())
            const unpicked = desktop()
            browser.desktopMediaRequested(unpicked)
            requests.answer(requests.current.id, true, "window", 1)
            compare(unpicked.canceled, 1)
            compare(unpicked.selected, -1)
            const request = desktop()
            verify(requests.screenAccess.enableOnce())
            browser.desktopMediaRequested(request)
            const stale = requests.current.id
            browser.navigationRequested({isMainFrame: true})
            compare(request.canceled, 1)
            verify(!requests.answer(stale, true))
            verify(!requests.screenAccess.armed)
        }
        function test_desktop_source_list_in_small_window() {
            const host = stage.Window.window
            const size = Qt.size(host.width, host.height)
            try {
                host.width = 460; host.height = 380
                for (let i = 0; i < 16; ++i) windowSources.append({display:"Whiteboard " + i})
                const request = desktop()
                verify(requests.screenAccess.enableOnce())
                browser.desktopMediaRequested(request)
                const source = pickerButton("feriaShareWindow_17")
                source.forceActiveFocus()
                tryCompare(source, "activeFocus", true)
                keyClick(Qt.Key_Space)
                const accept = pickerButton("feriaRequestAccept")
                verify(accept.enabled && source.selected)
                const prompt = findChild(requests, "feriaBrowserPermissionDialog")
                const y = source.mapToItem(host.contentItem, 0, 0).y
                const footer = accept.mapToItem(host.contentItem, 0, 0).y
                verify(prompt.height <= host.height && y > 0 && y + source.height <= footer)
                verify(footer + accept.height <= host.height)
                mouseClick(accept)
                compare(request.selected, 27)
            } finally {
                if (windowSources.count > 2) windowSources.remove(2, windowSources.count - 2)
                host.width = size.width; host.height = size.height
            }
        }
        function test_desktop_stale_sources() {
            const request = desktop()
            verify(requests.screenAccess.enableOnce())
            browser.desktopMediaRequested(request)
            const accept = pickerButton("feriaRequestAccept")
            try {
                mouseClick(pickerButton("feriaShareWindow_1"))
                verify(accept.enabled)
                windowSources.setProperty(1, "display", "Changed title")
                tryCompare(accept, "enabled", false)
                mouseClick(pickerButton("feriaShareWindow_0"))
                verify(accept.enabled)
                windowSources.move(0, 1, 1)
                tryCompare(accept, "enabled", false)
                windowSources.setProperty(0, "display", "Attack\u202Etitle")
                verify(!pickerButton("feriaShareWindow_0").enabled)
                mouseClick(pickerButton("feriaShareScreen_1"))
                verify(accept.enabled)
                browser.secondaryPane = true
                compare(request.canceled, 1)
                compare(request.selected, -1)
                compare(requests.current, null)
            } finally {
                windowSources.setProperty(0, "display", "Document window")
                windowSources.setProperty(1, "display", "Meeting window")
            }
        }
        function test_desktop_origin_and_document_fences() {
            const gate = requests.screenAccess
            browser.url = "http://page.example/"
            verify(!gate.enableOnce())
            browser.url = "https://page.example/"
            for (const key of ["fullScreenActive", "rendererLost", "temporarySettings", "secondaryPane"]) {
                browser[key] = true
                verify(!gate.enableOnce(), key)
                browser[key] = false
            }
            browser.providerId = "youtube"
            verify(!gate.enableOnce())
            browser.providerId = "browser"
            const request = choose("feriaShareScreen_1")
            compare(request.selected, 1)
            const otherFrame = capture("https://page.example:8443")
            browser.permissionRequested(otherFrame)
            compare(otherFrame.denied, 1)
            verify(!gate.armed)
            choose("feriaShareWindow_0")
            const p = capture()
            browser.permissionRequested(p)
            const stale = requests.current.id
            browser.visible = false
            compare(p.denied, 1)
            compare(p.granted, 0)
            verify(!requests.answer(stale, true))
            compare(gate.allowedOrigin, "")
        }
        function test_desktop_escape_and_reorder_while_pressed() {
            const request = desktop()
            verify(requests.screenAccess.enableOnce())
            browser.desktopMediaRequested(request)
            const source = pickerButton("feriaShareScreen_1")
            mousePress(source, 10, 10)
            screenSources.setProperty(1, "display", "Display B")
            mouseRelease(source, 10, 10)
            screenSources.setProperty(1, "display", "Display 2")
            verify(!pickerButton("feriaRequestAccept").enabled)
            keyClick(Qt.Key_Escape)
            tryCompare(requests, "current", null)
            compare(request.canceled, 1)
            compare(request.selected, -1)
        }
        function test_certificate_is_rejected_with_site_notice() {
            var error = {url: "https://unsafe.example/page", rejected: 0, rejectCertificate: function() { this.rejected++ }}
            browser.certificateError(error)
            compare(error.rejected, 1); compare(notices.count, 1)
            verify(notices.signalArguments[0][0].indexOf("https://unsafe.example") >= 0)
        }
        // Page dialogs and sign-in are owned by the request queue: Qt's stock
        // delegate never opens, navigation refuses what is pending, and a
        // hidden page is refused outright.
        function test_page_dialogs_and_sign_in_are_owned_fenced_and_refused_when_hidden() {
            function dialog(type) { return {accepted: false, rejected: 0, answer: null, type: type,
                message: "Sure?", defaultText: "", securityOrigin: "https://app.example/page",
                dialogAccept: function(text) { this.answer = text === undefined ? "" : text },
                dialogReject: function() { this.rejected++ }} }
            var confirm = dialog(1)
            browser.javaScriptDialogRequested(confirm)
            compare(confirm.accepted, true, "the stock delegate must not open")
            compare(requests.current.kind, "dialog")
            compare(requests.current.origin, "https://app.example")
            var stale = requests.current.id
            browser.navigationRequested({isMainFrame: true})
            compare(confirm.rejected, 1, "leaving the page refuses its dialog")
            compare(requests.answer(stale, true), false, "an answer for the old page goes nowhere")
            compare(confirm.answer, null)

            var signIn = {accepted: false, rejected: 0, user: null, type: 0, url: "https://user:pw@app.example/private",
                realm: "Members", proxyHost: "",
                dialogAccept: function(user, password) { this.user = user; this.password = password },
                dialogReject: function() { this.rejected++ }}
            browser.authenticationDialogRequested(signIn)
            compare(signIn.accepted, true)
            compare(requests.current.kind, "signin")
            compare(requests.current.origin, "https://app.example", "credentials in the address are not shown")
            compare(requests.answer(requests.current.id, false), true)
            compare(signIn.rejected, 1); compare(signIn.user, null)

            browser.visible = false
            var hidden = dialog(0)
            browser.javaScriptDialogRequested(hidden)
            browser.authenticationDialogRequested(signIn)
            compare(hidden.accepted, true); compare(hidden.rejected, 1); compare(signIn.rejected, 2)
            compare(requests.current, null)
            browser.visible = true
        }
        function fileRequest(flags, directory, path, origin) {
            return {origin: origin || "https://page.example/",
                filePath: path || "file:///D:/Studio/Final%20cut",
                handleType: directory ? WebEngineFileSystemAccessRequest.HandleType.Directory
                                      : WebEngineFileSystemAccessRequest.HandleType.File,
                accessFlags: flags, granted: 0, denied: 0,
                accept: function() { this.granted++ }, reject: function() { this.denied++ }}
        }
        function test_directory_permissions_show_scope_and_cancel_when_hidden() {
            const read = WebEngineFileSystemAccessRequest.AccessFlags.Read
            const write = WebEngineFileSystemAccessRequest.AccessFlags.Write
            const listing = fileRequest(read, true)
            const edits = fileRequest(read | write, true)
            browser.fileSystemAccessRequested(listing)
            browser.fileSystemAccessRequested(edits)
            compare(requests.fileAccess.path, "D:/Studio/Final cut")
            compare(requests.promptTitle(), "Folder access")
            compare(requests.acceptLabel(), "Allow reading")
            verify(requests.promptText().includes("https://page.example"))
            verify(requests.promptText().includes("subfolders"))
            verify(!requests.promptText().includes("delete"))
            verify(requests.answer(requests.current.id, true))
            compare(listing.granted, 1)
            compare(edits.granted, 0)
            tryVerify(() => !!requests.current)
            verify(requests.promptText().includes("delete"))
            compare(requests.acceptLabel(), "Allow edits")
            const stale = requests.current.id
            browser.visible = false
            compare(edits.denied, 1)
            verify(!requests.answer(stale, true))
            compare(edits.granted, 0)
            compare(requests.fileAccess, null)
        }
        function test_file_permissions_refuse_spoofed_and_unknown_targets() {
            const read = WebEngineFileSystemAccessRequest.AccessFlags.Read
            const bad = [fileRequest(0), fileRequest(4),
                fileRequest(read, true, "file:///C:/"),
                fileRequest(read, false, "file:///D:/demo%0A.txt"),
                fileRequest(read, false, "file:///D:/demo%E2%80%AEfdp.exe"),
                fileRequest(read, false, "https://page.example/notes.txt"),
                fileRequest(read, false, "file://server/folder/notes.txt"),
                fileRequest(read, false, "file:///D:/a/../notes.txt"),
                fileRequest(read, false, "file:///D:/%zz"),
                fileRequest(read, false, "", "https://other.example/")]
            for (const request of bad) {
                browser.fileSystemAccessRequested(request)
                compare(requests.current, null)
                compare(request.denied, 1)
                compare(request.granted, 0)
            }
            browser.url = "http://page.example/"
            const plain = fileRequest(read, false, "", "http://page.example")
            browser.fileSystemAccessRequested(plain)
            compare(plain.denied, 1)
            compare(plain.granted, 0)
        }
        function test_file_permissions_recheck_page_and_queue() {
            const read = WebEngineFileSystemAccessRequest.AccessFlags.Read
            const one = fileRequest(read)
            const two = fileRequest(read)
            browser.fileSystemAccessRequested(one)
            browser.fileSystemAccessRequested(two)
            verify(!requests.fileAccess.directory && requests.fileAccess.read)
            compare(requests.acceptLabel(), "Allow reading")
            const stale = requests.current.id
            browser.url = "https://page.example/next"
            verify(!requests.answer(stale, true))
            compare(one.denied, 1)
            compare(two.denied, 1)
            compare(requests.current, null)
            compare(requests.pending.length, 0)
        }
        function test_file_chooser_is_owned_and_withdrawn_on_navigation() {
            var chooser = {accepted: false, rejected: 0, files: null, mode: 0, acceptedMimeTypes: [".png", "image/*", ".JPG"],
                dialogAccept: function(files) { this.files = files }, dialogReject: function() { this.rejected++ }}
            compare(requests.fileFilters(chooser.acceptedMimeTypes)[0], "Suggested files (*.png *.jpg)")
            compare(requests.fileFilters([]).length, 1)
            browser.fileDialogRequested(chooser)
            compare(chooser.accepted, true)
            verify(requests.fileTicket !== null)
            var second = {accepted: false, rejected: 0, mode: 0, acceptedMimeTypes: [],
                dialogAccept: function() {}, dialogReject: function() { this.rejected++ }}
            browser.fileDialogRequested(second)
            compare(second.rejected, 1, "one chooser at a time")
            browser.navigationRequested({isMainFrame: true})
            compare(chooser.rejected, 1)
            compare(requests.finishFiles(["file:///C:/late.png"]), false)
            compare(chooser.files, null)
            browser.fileDialogRequested(chooser)
            compare(requests.finishFiles(["file:///C:/Users/Reader/My%20Art/page.png"]), true)
            compare(chooser.files[0], "C:/Users/Reader/My Art/page.png")
        }
        function test_print_destination_is_fenced_after_navigation() {
            browser.printed = ""
            requests.printTicket = {generation: requests.generation, browser: browser, url: String(browser.url), work: -1}
            browser.navigationRequested({isMainFrame: true})
            compare(requests.savePrint("file:///C:/saved.pdf"), false)
            compare(browser.printed, "")
            requests.printTicket = {generation: requests.generation, browser: browser, url: String(browser.url), work: -1}
            verify(!requests.savePrint("file:///C:/saved.exe"))
            verify(!requests.savePrint("https://example.org/saved.pdf"))
            compare(browser.printed, "")
            verify(requests.savePrint("file:///C:/A%20folder/saved.pdf"))
            compare(browser.printed, "C:/A folder/saved.pdf")
            browser.pdfPrintingFinished(browser.printed, true)
            compare(requests.printingPath, "")
        }
        function test_client_certificate_waits_for_choice_and_cancel_selects_none() {
            var selection = {host: "https://cert.example", certificates: [ {subject:"Person A",issuer:"Issuer"}, {subject:"Person B",issuer:"Issuer"} ],
                selected: -1, none: 0, select: function(index) { this.selected = index }, selectNone: function() { this.none++ }}
            browser.selectClientCertificate(selection)
            compare(selection.selected, -1); compare(requests.current.origin, "https://cert.example")
            requests.answer(requests.current.id, true, "certificate", 1)
            compare(selection.selected, 1); compare(selection.none, 0)
            browser.selectClientCertificate(selection)
            browser.navigationRequested({isMainFrame: true})
            compare(selection.none, 1)
        }
        function test_passkey_account_requires_explicit_valid_selection() {
            var request = createTemporaryObject(webAuthMock, stage)
            browser.webAuthUxRequested(request)
            compare(request.selectedAccount, ""); compare(requests.current.origin, "login.example")
            verify(!requests.submitAuth(requests.current.id, "account", "missing@example"))
            verify(requests.submitAuth(requests.current.id, "account", "second@example"))
            compare(request.selectedAccount, "second@example")
            request.state = WebEngineWebAuthUxRequest.WebAuthUxState.Completed
            compare(requests.current, null); compare(request.canceled, 0)
        }
        function test_passkey_pin_confirmation_and_state_refresh() {
            var request = createTemporaryObject(webAuthMock, stage, {state: WebEngineWebAuthUxRequest.WebAuthUxState.CollectPin})
            request.pinRequest = {reason: WebEngineWebAuthUxRequest.PinEntryReason.Set, minPinLength: 4,
                error: WebEngineWebAuthUxRequest.PinEntryError.NoError, remainingAttempts: 3}
            browser.webAuthUxRequested(request)
            var id = requests.current.id
            verify(!requests.submitAuth(id, "pin", "12", "12"))
            verify(!requests.submitAuth(id, "pin", "1234", "9876")); compare(request.selectedPin, "")
            verify(requests.submitAuth(id, "pin", "1234", "1234")); compare(request.selectedPin, "1234")
            request.state = WebEngineWebAuthUxRequest.WebAuthUxState.FinishTokenCollection
            verify(!requests.submitAuth(id, "pin", "9999", "9999"))
            request.state = WebEngineWebAuthUxRequest.WebAuthUxState.RequestFailed
            verify(requests.submitAuth(id, "retry")); compare(request.retried, 1)
        }
        function test_passkey_navigation_cancels_and_fences_stale_reply() {
            var request = createTemporaryObject(webAuthMock, stage)
            browser.webAuthUxRequested(request)
            var oldId = requests.current.id
            browser.navigationRequested({isMainFrame: true})
            compare(request.canceled, 1)
            var next = createTemporaryObject(webAuthMock, stage)
            browser.webAuthUxRequested(next)
            verify(!requests.submitAuth(oldId, "account", "first@example"))
            compare(next.selectedAccount, "")
            browser.closingSession = true
            compare(next.canceled, 1)
        }
        function test_download_acceptance_is_synchronous_and_preserves_destination() {
            var first = createTemporaryObject(downloadMock, stage)
            var second = createTemporaryObject(downloadMock, stage, {downloadFileName: "second.pdf"})
            profile.downloadRequested(first); profile.downloadRequested(second)
            compare(first.accepted, 1); compare(second.accepted, 1)
            compare(first.downloadDirectory, "C:/Downloads"); compare(first.downloadFileName, "report (1).pdf")
            compare(downloads.items.length, 2)
            browser.navigationRequested({isMainFrame: true})
            compare(first.canceled, 0); compare(second.canceled, 0)
            downloads.items[0].togglePause(); compare(first.isPaused, true)
            downloads.items[0].togglePause(); compare(first.isPaused, false)
        }
        function test_completed_download_records_once_and_private_never_records() {
            var first = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(first)
            first.receivedBytes = 120; first.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 1)
            downloads.items[0].update(); compare(store.browserDownloadHistory.length, 1)
            compare(store.browserDownloadHistory[0].path, "C:/Downloads/report (1).pdf")
            compare(store.browserDownloadHistory[0].sessionId, "session-a")
            compare(store.browserDownloadHistory[0].visitToken, "visit-a")
            compare(store.browserDownloadHistory[0].downloadToken, "grant-1")
            compare(Object.keys(store.grants).length, 0)
            downloads.privateBrowsing = true
            var second = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(second); second.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 1)
            compare(store.nextGrant, 1)
        }
        function test_download_visit_identity_is_captured_before_navigation() {
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            browser.accountSessionId = "session-b"; browser.accountVisitToken = "visit-b"
            store.visitLive = false // Native source Visit has ended when the tab closes.
            request.view = null
            request.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 1)
            compare(store.browserDownloadHistory[0].sessionId, "session-a")
            compare(store.browserDownloadHistory[0].visitToken, "visit-a")
        }
        function test_download_resumable_interruption_retains_authorization() {
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            request.state = WebEngineDownloadRequest.DownloadInterrupted
            compare(Object.keys(store.grants).length, 1)
            store.visitLive = false; request.view = null
            downloads.items[0].togglePause()
            compare(request.state, WebEngineDownloadRequest.DownloadInProgress)
            request.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 1)
            compare(Object.keys(store.grants).length, 0)
        }
        function test_download_old_account_authorization_cannot_record_in_new_account() {
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            ++store.browserGeneration
            store.grants = ({}) // Native setStoragePath invalidates previous authorizations.
            request.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 0)
            compare(store.writeAttempts, 0)
            compare(downloads.items[0].metadataPending, false)
            compare(downloads.items[0].downloadToken, "")
        }
        function test_download_cancel_releases_authorization() {
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            compare(Object.keys(store.grants).length, 1)
            downloads.items[0].cancel()
            compare(Object.keys(store.grants).length, 0)
            compare(store.browserDownloadHistory.length, 0)
        }
        function test_download_profile_or_store_replacement_cancels_and_fences_completion() {
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            downloads.profile = null
            compare(request.canceled, 1); compare(Object.keys(store.grants).length, 0)
            request.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 0)
            downloads.profile = profile
            var next = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(next)
            downloads.accountStore = null
            compare(next.canceled, 1); compare(Object.keys(store.grants).length, 0)
            next.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 0)
        }
        function test_download_without_originating_visit_skips_history() {
            var request = createTemporaryObject(downloadMock, stage, {view: null})
            profile.downloadRequested(request)
            request.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 0)
            browser.accountVisitToken = ""
            var noToken = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(noToken)
            noToken.state = WebEngineDownloadRequest.DownloadCompleted
            compare(store.browserDownloadHistory.length, 0)
        }
        function test_profile_retirement_cancels_all_unfinished_downloads() {
            var first = createTemporaryObject(downloadMock, stage), second = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(first); profile.downloadRequested(second)
            downloads.retire()
            compare(first.canceled, 1); compare(second.canceled, 1); compare(downloads.items.length, 0)
            compare(Object.keys(store.grants).length, 0)
        }
        function test_retired_profile_rejects_without_retaining_request() {
            downloads.active = false
            var request = createTemporaryObject(downloadMock, stage)
            profile.downloadRequested(request)
            compare(request.accepted, 0); compare(request.canceled, 1); compare(downloads.items.length, 0)
        }
    }
}
