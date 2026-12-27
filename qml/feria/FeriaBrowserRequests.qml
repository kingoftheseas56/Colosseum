// Copyright (C) 2022 The Qt Company Ltd.
// SPDX-License-Identifier: BSD-3-Clause
// Qt WebEngine request APIs follow Qt Quick Nano Browser; see NanoBrowser-LICENSE.txt.
// Passkey state handling adapted from example/WebAuthDialog.qml at
// qt/qtwebengine a7a7106bc839974d9172c19707da15c21a8a7126.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtWebEngine
import ".."
import "../account" as Account
import "FeriaJavaScript.js" as Callbacks

Item {
    id: root
    // The active view owns the print picker; these are read-only probe surfaces.
    objectName: active ? "feriaActiveBrowserRequests" : ""
    readonly property bool printPromptPending: printTicket !== null
    required property var browser
    property Item serviceSlot: null
    readonly property real serviceHeight: serviceSlot && prompt.visible ? Math.ceil(prompt.implicitHeight) : 0
    // A retained view moves between top-level windows. A Popup's own
    // overlay may still belong to the window where the view was created.
    readonly property var ownerWindow: browser ? browser.Window.window : null
    onOwnerWindowChanged: {
        downloadPermit = null
        if (current || pending.length || fileTicket || archiveTicket || printTicket) cancelPending()
        else if (screen?.armed) screen.withdraw()
    }
    property bool closingSession: browser ? !!browser.closingSession : false
    property bool active: browser && browser.visible && !browser.secondaryPane && !closingSession
    signal message(string text)
    // Qt drops unaccepted downloads as soon as its signal returns. On a
    // platform without the synchronous Windows picker, authorize one fresh
    // attempt instead. Keep display metadata and a URL digest, never the request.
    property var downloadPermit: null
    readonly property bool reviewingDownload: current?.kind === "download"
    Timer {
        id: permitExpiry
        interval: 60000
        onTriggered: root.downloadPermit = null
    }
    function reviewDownload(info) {
        const grant = downloadPermit
        downloadPermit = null
        if (!active || !info?.review || !browser.siteOrigin || browser.fullScreenActive || !ownerWindow?.active
                || current || pending.length || fileTicket || printTicket || archiveTicket) return false
        if (grant && permitExpiry.running && Date.now() < grant.expires && grant.origin === browser.siteOrigin
                && grant.file.source === info.source && grant.file.name === info.name
                && grant.file.type === info.type && grant.file.resource === info.resource) return true
        enqueue("download", info, browser.siteOrigin)
        return false
    }
    property int generation: 0
    property int nextId: 0
    property var pending: []
    property var current: null
    // Standalone pages and their popups share this signal on the opener.
    // Retained windows share the profile owner, never a different account.
    signal permissionAnswered(string origin, int type)
    property var permissionGroup: browser?.profileState || root
    readonly property bool rememberable: !!current?.rememberable
    readonly property bool temporaryPermission: !!browser?.profile?.offTheRecord
    Connections {
        target: root.permissionGroup
        function onPermissionAnswered(origin, type) { root.finishMatchingPermissions(origin, type) }
    }
    property var printTicket: null
    property var archiveTicket: null
    readonly property bool canArchive: !!(active && browser && browser.documentReady
        && !browser.loading && /^https?:\/\//i.test(String(browser.url)))
    property string printingPath: ""
    property int authState: -1
    property var authDetails: null
    property string authValidationMessage: ""
    readonly property bool authenticating: current !== null && current.kind === "webauth"
    // Page dialogs (alert, confirm, prompt, leave-page), HTTP and proxy sign-in
    // and file choosers are owned here, not by Qt's stock delegates: a page
    // blocked in alert() must be answerable by closing or leaving the tab, and
    // every prompt follows the same queue, fences and look.
    readonly property bool pageDialog: current !== null && current.kind === "dialog"
    readonly property var fileAccess: current?.kind === "filesystem" ? current.access : null
    readonly property alias screenAccess: screen
    FeriaScreenAccess {
        id: screen
        browser: root.browser
        foreground: root.active
        onWithdrawn: if (root.current?.capture) root.answer(root.current.id, false)
    }
    readonly property int pageDialogType: pageDialog ? current.request.type : -1
    readonly property bool signingIn: current !== null && current.kind === "signin"
    property var fileTicket: null
    // Prompts raised by a registered engine view hold a native work ticket
    // bound to the document that asked. Component doubles that are not engine
    // views are unmanaged (-1) and keep only the local generation fence.
    readonly property var runtime: typeof FeriaBrowserPolicy !== "undefined" ? FeriaBrowserPolicy.runtime : null
    function admitWork() {
        return runtime && runtime.hasView(browser) ? runtime.admitWork(browser, "request") : -1
    }
    function workLive(entry) { return entry.work < 0 || runtime.workValid(entry.work) }
    function settleWork(entry) {
        if (entry && entry.work > 0) { runtime.releaseWork(entry.work); entry.work = 0 }
    }
    Theme { id: theme }

    function originLabel(url) {
        var match = String(url || "").match(/^([a-z][a-z0-9+.-]*:)\/\/([^/?#]+)/i)
        // Credentials are not part of an origin and can impersonate another host.
        return match ? match[1].toLowerCase() + "//" + match[2].replace(/^.*@/, "") : qsTr("This page")
    }
    function certificateHostLabel(host) {
        var value = String(host || "")
        return value.indexOf("://") >= 0 ? originLabel(value)
            : value.split(/[/?#]/)[0].replace(/^.*@/, "") || qsTr("This page")
    }
    function permissionLabel(type) {
        var labels = [qsTr("access a device"), qsTr("use your microphone"), qsTr("use your camera"),
            qsTr("use your camera and microphone"), qsTr("share your screen"),
            qsTr("share your screen and audio"), qsTr("lock your pointer"),
            qsTr("send notifications"), qsTr("use your location"),
            qsTr("read and change your clipboard"), qsTr("use installed fonts")]
        return labels[Number(type)] || labels[0]
    }
    function currentSitePermissions() {
        if (!active || !browser.profile || typeof browser.profile.listPermissionsForOrigin !== "function") return []
        return browser.profile.listPermissionsForOrigin(browser.url)
    }
    function resetSitePermissions() {
        var permissions = currentSitePermissions()
        var count = 0
        for (var i = 0; i < permissions.length; ++i) {
            if (permissions[i].isValid) { permissions[i].reset(); ++count }
        }
        message(qsTr("Cleared %1 site permissions for %2.").arg(count).arg(originLabel(browser.url)))
        return count
    }
    function finishMatchingPermissions(origin, type) {
        function matches(entry) {
            return entry?.permissionOrigin === origin && entry.permissionType === type
        }
        const others = pending.filter(entry => {
            if (!matches(entry)) return true
            settleWork(entry)
            return false
        })
        if (others.length !== pending.length) pending = others
        if (matches(current)) {
            const previous = current
            current = null
            prompt.close()
            settleWork(previous)
            Qt.callLater(showNext)
        }
    }
    function resolvePermission(entry, allow, remember) {
        const permission = entry.request
        if (!permission?.isValid) return
        // reset() alone does not answer a pending Chromium request. Send
        // its decision first, then restore Ask before processing more input.
        if (allow) permission.grant()
        else permission.deny()
        if (entry.rememberable) {
            if (!remember && permission.isValid) permission.reset()
            entry.permissionOwner?.permissionAnswered(entry.permissionOrigin, entry.permissionType)
        }
    }
    function reject(entry, remember) {
        if (!entry) return
        if (entry.capture) screen.withdraw()
        settleWork(entry)
        if (!entry.request) return
        if (entry.kind === "permission") {
            resolvePermission(entry, false, remember)
            if (entry.capture && entry.request.isValid) entry.request.reset()
        } else if (entry.kind === "filesystem") entry.request.reject()
        else if (entry.kind === "certificate") entry.request.selectNone()
        else if (entry.kind === "desktop" || entry.kind === "webauth") entry.request.cancel()
        else if (entry.kind === "dialog" || entry.kind === "signin") entry.request.dialogReject()
    }
    function blockStoredNotifications() {
        // Qt may honor a persisted grant without emitting permissionRequested.
        const profile = browser ? browser.profile : null
        if (!profile || typeof profile.listPermissionsForPermissionType !== "function") return
        const saved = profile.listPermissionsForPermissionType(WebEnginePermission.PermissionType.Notifications)
        for (const permission of saved)
            if (permission.isValid && permission.state === WebEnginePermission.State.Granted) permission.deny()
    }
    // A site may ask to edit a handle returned by a previous file picker.
    // This is distinct from selecting a file for an upload. Chromium owns
    // the handle and its lifetime. Never store a path or grant in settings.
    function fileAccessDetails(request) {
        const directory = request.handleType === WebEngineFileSystemAccessRequest.HandleType.Directory
        if (!directory && request.handleType !== WebEngineFileSystemAccessRequest.HandleType.File) return null
        const read = WebEngineFileSystemAccessRequest.AccessFlags.Read
        const write = WebEngineFileSystemAccessRequest.AccessFlags.Write
        const flags = Number(request.accessFlags)
        if (flags !== read && flags !== write && flags !== (read | write)) return null
        const location = String(request.filePath)
        if (!/^file:\/\/\/[^/]/i.test(location)) return null
        let path
        try { path = localPath(location) } catch (_) { return null }
        // An ambiguous name must never masquerade as a different target.
        if (!path || /[\0-\x1f\x7f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]/.test(path)
                || /^(?:[a-z]:)?\/$/i.test(path) || /(?:^|\/)\.\.?(?:\/|$)/.test(path)) return null
        return {path, directory, read: !!(flags & read), write: !!(flags & write)}
    }
    function fileAccessCurrent(entry) {
        if (!active || !browser.Window.window?.active || browser.rendererLost || browser.clearingSession
                || entry.location !== String(browser.url) || entry.origin !== originLabel(browser.url)) return false
        return /^https:\/\/[^@/?#\s]+$/i.test(entry.origin)
            || /^http:\/\/(?:127\.0\.0\.1|\[::1\]|localhost)(?::\d+)?$/i.test(entry.origin)
    }
    function enqueue(kind, request, origin) {
        if (kind === "permission" && request.permissionType === WebEnginePermission.PermissionType.Notifications) {
            if (request.isValid) request.deny()
            return
        }
        var entry = {id: ++nextId, generation: generation, kind: kind, work: -1,
                     request: request, origin: kind === "certificate" ? certificateHostLabel(origin)
                        : kind === "webauth" ? String(origin || originLabel(browser.url))
                        : kind === "proxy" ? String(origin) : originLabel(origin)}
        if (kind === "proxy") { entry.kind = "signin"; entry.proxy = true }
        if (kind === "permission" && request.isValid && typeof request.isPersistent === "function"
                && request.isPersistent(request.permissionType)
                && browser?.profile?.persistentPermissionsPolicy !== WebEngineProfile.AskEveryTime) {
            entry.rememberable = true
            entry.permissionOwner = permissionGroup
            // Handles obtained by querying the profile can include the path.
            // Match by the requesting origin, including its non-default port.
            entry.permissionOrigin = browser?.siteStore?.browserOrigin(String(request.origin))
                || (/^https?:\/\//.test(entry.origin) ? entry.origin : String(request.origin))
            entry.permissionType = request.permissionType
        }
        if (!active) { reject(entry); return }
        if (kind === "desktop" || (kind === "permission" && screen.isDisplay(request.permissionType))) {
            // Qt falls back to the primary screen on destruction of an
            // unanswered desktop request. Reject explicitly on every exit.
            entry.location = String(browser.url)
            entry.source = screen.selection
            if (current || pending.length || !screen.current(entry)) {
                reject(entry)
                if (kind === "permission" && screen.selection && !current?.capture) screen.withdraw()
                return
            }
            entry.capture = true
        }
        if (kind === "filesystem") {
            entry.location = String(browser.url)
            entry.access = fileAccessDetails(request)
            if (!entry.access || !fileAccessCurrent(entry)) { reject(entry); return }
        }
        entry.work = admitWork()
        // Not admitted: the page that asked is retiring or no longer current.
        if (entry.work === 0) { reject(entry); return }
        pending = pending.concat([entry])
        showNext()
    }
    function showNext() {
        if (current || !active || !pending.length) return
        var next = pending[0]
        pending = pending.slice(1)
        if ((next.kind === "filesystem" && (!workLive(next) || !fileAccessCurrent(next)))
                || (next.capture && (!workLive(next) || !screen.current(next)))) {
            reject(next)
            Qt.callLater(showNext)
            return
        }
        if (!next.request || (next.kind === "webauth" && authFinished(next.request.state))) {
            settleWork(next)
            Qt.callLater(showNext)
            return
        }
        current = next
        if (current) prompt.open()
    }
    function answer(id, allow, sourceKind, sourceRow, remember) {
        var entry = current
        if (!entry || entry.id !== id || entry.generation !== generation || !active) return false
        if (allow && entry.kind === "webauth") return false
        // What was typed is read before the prompt is cleared with its request.
        var typed = dialogInput.text, user = signInUser.text, secret = signInPassword.text
        if (allow && entry.kind === "download" && (entry.origin !== browser.siteOrigin
                || !ownerWindow?.active || browser.fullScreenActive || requestMessage.truncated)) allow = false
        const choice = allow && entry.kind === "desktop" ? picker.resolve(id) : null
        current = null
        prompt.close()
        // An answer for a document that has since been replaced is a denial.
        const live = workLive(entry)
        const save = remember === true && entry.rememberable && live
        if (allow && !live) allow = false
        if (allow && entry.kind === "filesystem" && !fileAccessCurrent(entry)) allow = false
        if (allow && entry.capture && (!screen.current(entry) || (entry.kind === "desktop" && !choice))) allow = false
        settleWork(entry)
        if (!allow) reject(entry, save)
        else if (entry.kind === "download") {
            downloadPermit = {origin: entry.origin, file: entry.request, expires: Date.now() + permitExpiry.interval}
            permitExpiry.restart()
            message(qsTr("Choose the same file again in this tab within one minute."))
        }
        else if (entry.kind === "desktop") screen.select(entry, choice)
        else if (entry.capture) screen.allow(entry)
        else if (entry.kind === "filesystem") entry.request.accept()
        else if (entry.kind === "permission") {
            resolvePermission(entry, true, save)
        } else if (entry.kind === "certificate") {
            if (sourceRow >= 0 && sourceRow < entry.request.certificates.length)
                entry.request.select(sourceRow)
            else entry.request.selectNone()
        } else if (entry.kind === "dialog") {
            entry.request.dialogAccept(typed)
        } else if (entry.kind === "signin") {
            entry.request.dialogAccept(user, secret)
        }
        Qt.callLater(showNext)
        return true
    }
    function authFinished(state) {
        return state === WebEngineWebAuthUxRequest.WebAuthUxState.Completed
            || state === WebEngineWebAuthUxRequest.WebAuthUxState.Cancelled
    }
    function refreshAuthState() {
        if (!current || current.kind !== "webauth" || !current.request) {
            authState = -1; authDetails = null; authValidationMessage = ""
            if (pinInput) pinInput.clear()
            if (confirmPinInput) confirmPinInput.clear()
            return
        }
        var request = current.request
        // These Qt properties are constant in the QML type description; take a
        // fresh snapshot on stateChanged, including retries in the same state.
        authDetails = {pin: request.pinRequest, names: request.userNames,
                       failure: request.requestFailureReason}
        authState = request.state
        authValidationMessage = ""
        pinInput.clear(); confirmPinInput.clear()
        if (authFinished(authState)) {
            settleWork(current)
            current = null
            prompt.close()
            Qt.callLater(showNext)
        }
    }
    function submitAuth(id, action, value, confirmation) {
        var entry = current
        if (!entry || entry.id !== id || entry.generation !== generation || !active || entry.kind !== "webauth"
            || !workLive(entry)) return false
        var request = entry.request
        if (action === "account" && request.state === WebEngineWebAuthUxRequest.WebAuthUxState.SelectAccount) {
            if (request.userNames.indexOf(value) < 0) return false
            request.setSelectedAccount(value)
            return true
        }
        if (action === "pin" && request.state === WebEngineWebAuthUxRequest.WebAuthUxState.CollectPin) {
            var info = request.pinRequest
            var setsPin = info.reason !== WebEngineWebAuthUxRequest.PinEntryReason.Challenge
            if (!value || value.length < info.minPinLength) {
                authValidationMessage = qsTr("Enter a PIN with at least %1 characters.").arg(info.minPinLength)
                return false
            }
            if (setsPin && value !== confirmation) {
                authValidationMessage = qsTr("The PINs do not match.")
                return false
            }
            // Clear secrets before calling Qt: the request can finish synchronously.
            pinInput.clear(); confirmPinInput.clear()
            request.setPin(value)
            return true
        }
        if (action === "retry" && request.state === WebEngineWebAuthUxRequest.WebAuthUxState.RequestFailed) {
            request.retry()
            return true
        }
        return false
    }
    function authDescription() {
        if (!current || !authDetails) return ""
        if (authState === WebEngineWebAuthUxRequest.WebAuthUxState.SelectAccount)
            return qsTr("Choose a passkey for %1.").arg(current.origin)
        if (authState === WebEngineWebAuthUxRequest.WebAuthUxState.CollectPin)
            return authDetails.pin.reason === WebEngineWebAuthUxRequest.PinEntryReason.Challenge
                ? qsTr("Enter the PIN for your security key.") : qsTr("Set a new PIN for your security key.")
        if (authState === WebEngineWebAuthUxRequest.WebAuthUxState.FinishTokenCollection)
            return qsTr("Touch your security key to finish signing in to %1.").arg(current.origin)
        if (authState === WebEngineWebAuthUxRequest.WebAuthUxState.RequestFailed) {
            var failures = [qsTr("The request timed out."), qsTr("This key is not registered."),
                qsTr("This key is already registered."), qsTr("Remove and reconnect your security key to unlock it."),
                qsTr("Your security key is locked and needs to be reset."), qsTr("Reconnect your security key and try again."),
                qsTr("This key cannot store passkeys."), qsTr("This key cannot verify your identity."),
                qsTr("This key does not support the required storage."), qsTr("This key is not compatible with this site."),
                qsTr("Your security key is full."), qsTr("The sign-in request was declined."), qsTr("Sign-in was canceled.")]
            return failures[authDetails.failure] || qsTr("Could not sign in with this passkey.")
        }
        return qsTr("Follow the instructions on your security key to sign in to %1.").arg(current.origin)
    }
    function pinErrorDescription() {
        if (!authDetails || authState !== WebEngineWebAuthUxRequest.WebAuthUxState.CollectPin) return ""
        var errors = ["", qsTr("Verification is locked."), qsTr("The PIN is incorrect."), qsTr("The PIN is too short."),
            qsTr("The PIN contains unsupported characters."), qsTr("Choose a different PIN.")]
        var text = errors[authDetails.pin.error] || ""
        if (text && authDetails.pin.remainingAttempts >= 0)
            text += " " + qsTr("%1 attempts remaining.").arg(authDetails.pin.remainingAttempts)
        return text
    }
    function cancelPending() {
        ++generation
        var entries = pending.slice()
        if (current) entries.unshift(current)
        current = null
        screen.withdraw()
        pending = []
        endPrint()
        archiveTicket = null
        archivePicker.close()
        var files = fileTicket
        fileTicket = null
        prompt.close()
        filePicker.close()
        folderPicker.close()
        for (var i = 0; i < entries.length; ++i) reject(entries[i])
        if (files) { settleWork(files); files.request.dialogReject() }
    }
    // Page dialog and sign-in fields start from the request, never from the
    // previous prompt.
    function refreshFields() {
        // Read from the entry itself: derived properties settle after this runs.
        var entry = current
        dialogInput.text = entry && entry.kind === "dialog"
            && entry.request.type === JavaScriptDialogRequest.DialogTypePrompt
            ? String(entry.request.defaultText || "") : ""
        signInUser.clear(); signInPassword.clear()
        savePermission.checked = false
    }
    function promptTitle() {
        if (!current) return ""
        if (reviewingDownload) return qsTr("Review this download")
        if (authenticating || signingIn) return qsTr("Sign in to %1").arg(current.origin)
        if (fileAccess) return fileAccess.directory ? qsTr("Folder access") : qsTr("File access")
        if (pageDialog) return pageDialogType === JavaScriptDialogRequest.DialogTypeBeforeUnload
            ? qsTr("Leave this page?") : qsTr("%1 says").arg(current.origin)
        return current.kind === "certificate" ? qsTr("Choose a certificate")
             : current.kind === "desktop" ? qsTr("Share a screen or window") : qsTr("Site permission")
    }
    function promptText() {
        if (!current) return ""
        if (reviewingDownload) {
            const origin = current.request.source || current.origin
            return qsTr("This file type can run software or change your device. Feria has not scanned the file.")
                + "\n\n" + origin + "\n" + current.request.name + "\n\n"
                + qsTr("If you trust the source, allow one attempt and choose the file again within a minute.")
        }
        if (authenticating) return authDescription()
        if (signingIn) return current.proxy ? qsTr("The proxy %1 needs a user name and password.").arg(current.origin)
                                            : qsTr("%1 needs a user name and password.").arg(current.origin)
        if (pageDialog) return pageDialogType === JavaScriptDialogRequest.DialogTypeBeforeUnload
            ? qsTr("Changes you made may not be saved.") : String(current.request.message || "")
        if (current.kind === "certificate") return qsTr("Choose a certificate to identify yourself to %1.").arg(current.origin)
        if (current.kind === "desktop")
            return qsTr("The page at %1 wants to share a screen or window. Choose a source, then check the requesting site.").arg(current.origin)
        if (current.capture) {
            const audio = current.request.permissionType === WebEnginePermission.PermissionType.DesktopAudioVideoCapture
            const source = current.source.screen ? qsTr("Entire screen") : qsTr("Window")
            return qsTr("Allow %1 to see this source%2? End sharing in the page or close the tab.\n\n%3 · %4")
                .arg(current.origin).arg(audio ? qsTr(" and hear audio") : "").arg(source).arg(current.source.name)
        }
        if (fileAccess) {
            if (fileAccess.directory) {
                if (!fileAccess.write) return qsTr("Allow %1 to read the files in this folder and its subfolders?").arg(current.origin)
                return fileAccess.read
                    ? qsTr("Allow %1 to read, change and delete files in this folder and its subfolders?").arg(current.origin)
                    : qsTr("Allow %1 to change and delete files in this folder and its subfolders?").arg(current.origin)
            }
            if (!fileAccess.write) return qsTr("Allow %1 to read this file?").arg(current.origin)
            return fileAccess.read ? qsTr("Allow %1 to read and edit this file?").arg(current.origin)
                                   : qsTr("Allow %1 to edit this file?").arg(current.origin)
        }
        return qsTr("Allow %1 to %2?").arg(current.origin).arg(permissionLabel(current.request.permissionType))
    }
    function acceptLabel() {
        if (reviewingDownload) return qsTr("Allow once")
        if (rememberable && !savePermission.checked) return qsTr("Allow now")
        if (current?.kind === "desktop") return qsTr("Continue")
        if (current?.capture) return current.source.screen ? qsTr("Share screen") : qsTr("Share window")
        if (fileAccess) return fileAccess.write ? qsTr("Allow edits") : qsTr("Allow reading")
        if (signingIn) return qsTr("Sign in")
        if (pageDialog) return pageDialogType === JavaScriptDialogRequest.DialogTypeBeforeUnload ? qsTr("Leave") : qsTr("OK")
        return qsTr("Allow")
    }
    // A page asked for files. The system chooser answers; leaving or closing
    // the page withdraws it.
    function fileFilters(types) {
        var patterns = []
        for (var i = 0; i < (types || []).length; ++i)
            if (/^\.[a-z0-9]+$/i.test(String(types[i]))) patterns.push("*" + String(types[i]).toLowerCase())
        return patterns.length ? [qsTr("Suggested files (%1)").arg(patterns.join(" ")), qsTr("All files (*)")]
                               : [qsTr("All files (*)")]
    }
    function chooseFiles(request) {
        request.accepted = true
        if (!active || fileTicket) { request.dialogReject(); return }
        var work = admitWork()
        if (work === 0) { request.dialogReject(); return }
        fileTicket = {generation: generation, request: request, work: work}
        if (request.mode === FileDialogRequest.FileModeUploadFolder) { folderPicker.open(); return }
        filePicker.fileMode = request.mode === FileDialogRequest.FileModeOpenMultiple ? FileDialog.OpenFiles
            : request.mode === FileDialogRequest.FileModeSave ? FileDialog.SaveFile : FileDialog.OpenFile
        filePicker.nameFilters = fileFilters(request.acceptedMimeTypes)
        filePicker.open()
    }
    function finishFiles(urls) {
        var ticket = fileTicket
        fileTicket = null
        if (!ticket) return false
        var live = active && ticket.generation === generation && workLive(ticket)
        settleWork(ticket)
        if (!live || !urls || !urls.length) { ticket.request.dialogReject(); return false }
        ticket.request.dialogAccept(urls.map(localPath))
        return true
    }
    function rejectCertificate(error) {
        error.rejectCertificate()
        message(qsTr("Could not securely connect to %1. The site's certificate is not trusted.").arg(originLabel(error.url)))
    }
    function localPath(url) {
        var path = decodeURIComponent(String(url)).replace(/^file:\/\//i, "")
        if (/^\/[a-z]:\//i.test(path)) path = path.slice(1)
        else if (path.length && path[0] !== "/") path = "//" + path
        return path
    }
    function archiveDocumentCurrent() {
        // A requested URL can appear before Chromium starts the replacement
        // load. Only offer bytes from the document actually in the main frame.
        if (!canArchive) return false
        const frame = browser.mainFrame
        return frame.isValid && String(frame.url) === String(browser.url)
    }
    function prepareArchive() {
        if (!archiveDocumentCurrent() || archiveTicket || printTicket || fileTicket) return false
        archiveTicket = {generation: generation, view: browser, url: String(browser.url),
                         navigation: browser.navigationGeneration}
        return true
    }
    function savePage() {
        if (prepareArchive()) archivePicker.open()
    }
    function finishArchive(url, formatIndex) {
        const ticket = archiveTicket
        archiveTicket = null
        if (!ticket || ticket.generation !== generation || !archiveDocumentCurrent() || ticket.view !== browser
            || ticket.navigation !== browser.navigationGeneration || ticket.url !== String(browser.url)
            || !/^file:\/\//i.test(String(url))) return false
        const path = localPath(url)
        // Permit only the selected document type. Do not silently rename a
        // different path after the native overwrite confirmation.
        if (formatIndex === 0 ? !/\.mht(ml)?$/i.test(path) : !/\.html?$/i.test(path)) {
            message(qsTr("Choose a filename matching the selected web page format."))
            return false
        }
        const formats = [WebEngineDownloadRequest.MimeHtmlSaveFormat,
                         WebEngineDownloadRequest.CompleteHtmlSaveFormat,
                         WebEngineDownloadRequest.SingleHtmlSaveFormat]
        if (formatIndex < 0 || formatIndex >= formats.length) return false
        browser.save(path, formats[formatIndex])
        return true
    }
    property var printPanel: null
    property var printDocument: null
    property var rendering: null
    property string printError: ""
    readonly property bool printing: rendering !== null
    Component {
        id: previewFactory
        FeriaPrintPreview { requests: root }
    }
    function requestPrint() {
        if (!active || printTicket || archiveTicket || fileTicket || current || printingPath.length) return
        const work = admitWork()
        if (!work) return
        printTicket = {generation: generation, browser: browser, url: String(browser.url),
                       origin: originLabel(browser.url), work: work}
        if (work < 0) {
            // Standalone child views without a registered engine owner can
            // still use the original destination picker, but own no preview.
            printPicker.open()
            return
        }
        printPanel = previewFactory.createObject(root)
        if (!printPanel) { endPrint(); message(qsTr("Could not prepare print preview.")); return }
        printPanel.open()
    }
    function printPage() { requestPrint() }
    function currentPrint() {
        const ticket = printTicket
        return !!(ticket && active && ticket.generation === generation && ticket.browser === browser
               && ticket.url === String(browser.url) && workLive(ticket))
    }
    function endPrint() {
        const ticket = printTicket
        if (!ticket) return
        printTicket = null
        finishRendering()
        if (printDocument) { printDocument.discard(); printDocument = null }
        const panel = printPanel
        printPanel = null
        printPicker.close()
        if (panel) { panel.close(); panel.destroy() }
        printError = ""
        settleWork(ticket)
    }
    function renderPrint(size, orientation, backgrounds, headers, margins) {
        if (!currentPrint() || !printPanel || rendering || (printDocument && printDocument.busy)) return
        if (printDocument) { printDocument.discard(); printDocument = null }
        printError = ""
        const options = browser.settings
        const before = [options.printElementBackgrounds, options.printHeaderAndFooter, options.preferCSSMarginsForPrinting]
        const token = {owner: root, settings: options, before: before}
        rendering = token
        options.printElementBackgrounds = backgrounds
        options.printHeaderAndFooter = headers
        options.preferCSSMarginsForPrinting = margins
        // WebEngineSettings applies preference changes on the next event
        // loop turn. Capture after that update, while the ticket is valid.
        Qt.callLater(function() {
            if (!token.owner || token !== root.rendering) return
            if (!root.currentPrint()) { root.endPrint(); return }
            if (!root.browser.renderPdf(Callbacks.printResult(token), size, orientation)) {
                root.finishRendering()
                root.printError = qsTr("This page could not be printed.")
            }
        })
    }
    // Chromium samples these settings asynchronously. Keep them in effect
    // for just this render, including when a navigation cancels the request.
    function finishRendering() {
        const token = rendering
        if (!token) return
        token.owner = null
        if (token.settings) {
            token.settings.printElementBackgrounds = token.before[0]
            token.settings.printHeaderAndFooter = token.before[1]
            token.settings.preferCSSMarginsForPrinting = token.before[2]
            token.settings = null
        }
        rendering = null
    }
    function receivePreview(token, bytes) {
        if (!rendering || token !== rendering) return
        finishRendering()
        if (!currentPrint()) { endPrint(); return }
        printDocument = FeriaBrowserPolicy.createPrintDocument(browser, printTicket.work, bytes)
        if (!printDocument) printError = qsTr("Could not preview this page. Try fewer graphics or a smaller document.")
    }
    function choosePdf() {
        if (currentPrint() && printDocument && !printDocument.busy) printPicker.open()
    }
    function savePrint(url) {
        if (!currentPrint() || !/^file:\/\//i.test(String(url))) return false
        const path = localPath(url)
        if (!/\.pdf$/i.test(path)) {
            message(qsTr("Choose a PDF filename."))
            return false
        }
        if (printTicket.work < 0) {
            printingPath = path
            endPrint()
            browser.printToPdf(printingPath)
            return true
        }
        if (!printDocument || !printDocument.savePdf(url)) {
            printError = qsTr("Could not save the PDF. Choose another folder or filename.")
            return false
        }
        endPrint()
        message(qsTr("PDF saved."))
        return true
    }
    onActiveChanged: if (!active) { downloadPermit = null; cancelPending() }
    onBrowserChanged: { downloadPermit = null; cancelPending() }
    onCurrentChanged: { refreshAuthState(); refreshFields() }
    Component.onDestruction: cancelPending()
    Connections {
        target: root.browser
        ignoreUnknownSignals: true
        function onPermissionRequested(permission) {
            if (permission.isValid) root.enqueue("permission", permission, permission.origin)
        }
        function onDesktopMediaRequested(request) { root.enqueue("desktop", request, root.browser.url) }
        function onSelectClientCertificate(selection) { root.enqueue("certificate", selection, selection.host) }
        function onWebAuthUxRequested(request) { root.enqueue("webauth", request, request.relyingPartyId) }
        function onCertificateError(error) { root.rejectCertificate(error) }
        // Accepting the request here keeps Qt's stock delegate from opening.
        // A hidden or closing page is refused by enqueue, as before.
        function onAuthenticationDialogRequested(request) {
            request.accepted = true
            if (request.type === AuthenticationDialogRequest.AuthenticationTypeProxy)
                root.enqueue("proxy", request, request.proxyHost)
            else root.enqueue("signin", request, request.url)
        }
        function onJavaScriptDialogRequested(request) {
            // Retained close/navigation unload consent has one exact-origin
            // owner, including hidden pages. Other dialog policies stay intact.
            if (root.browser && root.browser.managedBeforeUnload === true
                && request.type === JavaScriptDialogRequest.DialogTypeBeforeUnload) return
            request.accepted = true
            root.enqueue("dialog", request, request.securityOrigin)
        }
        function onFileDialogRequested(request) { root.chooseFiles(request) }
        function onFileSystemAccessRequested(request) { root.enqueue("filesystem", request, request.origin) }
        function onNavigationRequested(request) { if (request.isMainFrame) root.cancelPending() }
        function onUrlChanged() { root.downloadPermit = null; root.cancelPending() }
        function onMainDocumentLoaded() {
            root.downloadPermit = null
            if (root.reviewingDownload) root.cancelPending()
        }
        function onRendererLostChanged() {
            if (root.browser?.rendererLost) { root.downloadPermit = null; root.cancelPending() }
        }
        function onWindowCloseRequested() { root.cancelPending() }
        function onPrintRequested() { root.requestPrint() }
        function onPdfPrintingFinished(path, success) {
            if (path !== root.printingPath) return
            root.printingPath = ""
            root.message(success ? qsTr("PDF saved.") : qsTr("Could not save this page as a PDF."))
        }
    }
    Connections {
        target: root.current && root.current.kind === "webauth" ? root.current.request : null
        ignoreUnknownSignals: true
        function onStateChanged() { root.refreshAuthState() }
    }
    FileDialog {
        id: archivePicker
        parentWindow: root.ownerWindow
        title: qsTr("Save page from %1").arg(root.archiveTicket ? root.originLabel(root.archiveTicket.url) : "")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("Web page, single archive (*.mhtml *.mht)"),
                      qsTr("Web page, complete (*.html *.htm)"), qsTr("Web page, HTML only (*.html *.htm)")]
        defaultSuffix: selectedNameFilter.index > 0 ? "html" : "mhtml"
        onAccepted: root.finishArchive(selectedFile, selectedNameFilter.index)
        onRejected: root.archiveTicket = null
    }
    FileDialog {
        id: printPicker
        parentWindow: root.ownerWindow
        title: root.printTicket ? qsTr("Save page from %1 as PDF").arg(root.printTicket.origin || root.originLabel(root.browser.url)) : qsTr("Save page as PDF")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("PDF files (*.pdf)")]
        defaultSuffix: "pdf"
        onAccepted: root.savePrint(selectedFile)
        onRejected: if (!root.printPanel) root.endPrint()
    }
    component PromptField: TextField {
        id: promptField
        implicitHeight: 40
        leftPadding: 12; rightPadding: 12; topPadding: 0; bottomPadding: 0
        verticalAlignment: TextInput.AlignVCenter
        color: theme.ink
        placeholderTextColor: theme.inkDimmer
        font.family: theme.ui; font.pixelSize: 14
        selectByMouse: true
        Accessible.name: placeholderText
        background: Rectangle {
            radius: 10
            color: Qt.rgba(0.015, 0.018, 0.03, 0.68)
            border.width: promptField.activeFocus ? 2 : 1
            border.color: promptField.activeFocus ? theme.gold : theme.edge
        }
    }
    FileDialog {
        id: filePicker
        parentWindow: root.ownerWindow
        objectName: "feriaSiteFilePicker"
        title: (fileMode === FileDialog.SaveFile ? qsTr("Save a file for %1") : qsTr("Choose a file for %1"))
            .arg(root.originLabel(root.browser ? root.browser.url : ""))
        onAccepted: root.finishFiles(fileMode === FileDialog.OpenFiles ? selectedFiles : [selectedFile])
        onRejected: root.finishFiles([])
    }
    FolderDialog {
        id: folderPicker
        parentWindow: root.ownerWindow
        objectName: "feriaSiteFolderPicker"
        title: qsTr("Choose a folder for %1").arg(root.originLabel(root.browser ? root.browser.url : ""))
        onAccepted: root.finishFiles([selectedFolder])
        onRejected: root.finishFiles([])
    }
    Dialog {
        id: prompt
        objectName: "feriaBrowserPermissionDialog"
        parent: root.serviceSlot || root.ownerWindow?.contentItem || root
        anchors.centerIn: parent
        readonly property bool compactPermission: !!root.serviceSlot && width >= 840
            && root.current?.kind === "permission" && !root.current.capture
        width: root.serviceSlot ? parent.width : Math.min(500, parent ? parent.width - 32 : 500)
        height: root.serviceSlot ? parent.height
            : (root.current?.capture || root.reviewingDownload || root.rememberable) && parent
            ? Math.min(implicitHeight, parent.height - 16) : implicitHeight
        modal: true
        dim: !root.serviceSlot
        closePolicy: Popup.CloseOnEscape
        title: root.promptTitle()
        background: Rectangle { color: "#202027"; radius: root.serviceSlot ? 0 : 16; border.color: theme.edge }
        header: Text {
            visible: !prompt.compactPermission
            text: prompt.title; textFormat: Text.PlainText
            color: theme.ink; font.family: theme.ui; font.pixelSize: 18
            padding: 18; wrapMode: Text.Wrap
        }
        onRejected: if (root.current) root.answer(root.current.id, false)
        onOpened: {
            if (dialogInput.visible) { dialogInput.forceActiveFocus(); dialogInput.selectAll() }
            else if (signInUser.visible) signInUser.forceActiveFocus()
            else if (root.fileAccess || root.current?.capture || root.reviewingDownload
                     || root.current?.kind === "permission") refuse.forceActiveFocus()
        }
        contentItem: GridLayout {
            columns: prompt.compactPermission ? 3 : 1
            rowSpacing: 14
            columnSpacing: 12
            Text {
                id: requestMessage
                objectName: "feriaRequestMessage"
                Layout.fillWidth: true
                Layout.maximumHeight: 260
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: theme.ink; font.family: theme.ui; font.pixelSize: 14
                text: root.promptText()
            }
            FeriaBrowserCheckBox {
                id: savePermission
                objectName: "feriaRememberPermission"
                Layout.maximumWidth: prompt.compactPermission ? 304 : Number.POSITIVE_INFINITY
                visible: root.rememberable
                enabled: !requestMessage.truncated
                text: root.temporaryPermission ? qsTr("Remember during this private session")
                                               : qsTr("Remember for this site")
            }
            ScrollView {
                visible: !!root.fileAccess
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(104, fileName.implicitHeight)
                clip: true
                contentWidth: availableWidth
                TextArea {
                    id: fileName
                    objectName: "feriaPermissionPath"
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    text: root.fileAccess?.path || ""
                    color: theme.ink
                    font.family: theme.ui
                    font.pixelSize: 14
                    wrapMode: TextEdit.WrapAnywhere
                    padding: 9
                    background: Rectangle { radius: 7; color: "#101116"; border.color: theme.edge }
                }
            }
            Text {
                visible: !!root.fileAccess?.write
                Layout.fillWidth: true
                text: qsTr("Edits change files on this device, even in private browsing.")
                textFormat: Text.PlainText
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }
            PromptField {
                id: dialogInput
                objectName: "feriaDialogInput"
                Accessible.name: qsTr("Answer to the page's question")
                Layout.fillWidth: true
                visible: root.pageDialog && root.pageDialogType === JavaScriptDialogRequest.DialogTypePrompt
                onAccepted: if (root.current) root.answer(root.current.id, true)
            }
            PromptField {
                id: signInUser
                objectName: "feriaSignInUser"
                Layout.fillWidth: true
                visible: root.signingIn
                placeholderText: qsTr("User name")
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                onAccepted: signInPassword.forceActiveFocus()
            }
            PromptField {
                id: signInPassword
                objectName: "feriaSignInPassword"
                Layout.fillWidth: true
                visible: root.signingIn
                placeholderText: qsTr("Password")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: if (root.current) root.answer(root.current.id, true)
            }
            Repeater {
                model: root.current && root.current.kind === "certificate" ? root.current.request.certificates : []
                delegate: Account.AccountButton {
                    id: certificateButton
                    required property int index
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.subject + " — " + modelData.issuer
                    contentItem: Text {
                        text: certificateButton.text; textFormat: Text.PlainText
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }
                    onClicked: root.answer(root.current.id, true, "certificate", index)
                }
            }
            Repeater {
                model: root.authenticating && root.authDetails && root.authState === WebEngineWebAuthUxRequest.WebAuthUxState.SelectAccount ? root.authDetails.names : []
                delegate: Account.AccountButton {
                    id: passkeyButton
                    required property string modelData
                    Layout.fillWidth: true
                    text: modelData
                    contentItem: Text {
                        text: passkeyButton.text; textFormat: Text.PlainText
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }
                    onClicked: root.submitAuth(root.current.id, "account", modelData)
                }
            }
            PromptField {
                id: pinInput
                objectName: "feriaPasskeyPin"
                Layout.fillWidth: true
                visible: root.authenticating && root.authState === WebEngineWebAuthUxRequest.WebAuthUxState.CollectPin
                placeholderText: qsTr("PIN")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: if (root.current) root.submitAuth(root.current.id, "pin", text, confirmPinInput.text)
            }
            PromptField {
                id: confirmPinInput
                objectName: "feriaPasskeyConfirmPin"
                Layout.fillWidth: true
                visible: pinInput.visible && root.authDetails && root.authDetails.pin.reason !== WebEngineWebAuthUxRequest.PinEntryReason.Challenge
                placeholderText: qsTr("Confirm PIN")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                onAccepted: if (root.current) root.submitAuth(root.current.id, "pin", pinInput.text, text)
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.authValidationMessage || root.pinErrorDescription()
                color: theme.inkDim; font.family: theme.ui
                wrapMode: Text.Wrap; textFormat: Text.PlainText
            }
            FeriaScreenPicker {
                id: picker
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !!entry
                entry: root.current?.kind === "desktop" ? root.current : null
                colors: theme
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.maximumWidth: prompt.compactPermission ? 250 : Number.POSITIVE_INFINITY
                Account.AccountButton {
                    Layout.fillWidth: true; implicitWidth: 100
                    visible: pinInput.visible
                    variant: "primary"; text: qsTr("Continue")
                    onClicked: if (root.current) root.submitAuth(root.current.id, "pin", pinInput.text, confirmPinInput.text)
                }
                Account.AccountButton {
                    Layout.fillWidth: true; implicitWidth: 100
                    visible: root.authenticating && root.authState === WebEngineWebAuthUxRequest.WebAuthUxState.RequestFailed
                    text: qsTr("Try again")
                    onClicked: if (root.current) root.submitAuth(root.current.id, "retry")
                }
                Account.AccountButton {
                    id: refuse
                    objectName: "feriaRequestCancel"
                    Layout.fillWidth: true; implicitWidth: 100
                    // An alert has nothing to refuse.
                    visible: !(root.pageDialog && root.pageDialogType === JavaScriptDialogRequest.DialogTypeAlert)
                    text: root.rememberable ? (savePermission.checked ? qsTr("Block") : qsTr("Not now"))
                        : root.pageDialog && root.pageDialogType === JavaScriptDialogRequest.DialogTypeBeforeUnload
                            ? qsTr("Stay") : qsTr("Cancel")
                    onClicked: if (root.current) root.answer(root.current.id, false, "", -1,
                        savePermission.enabled && savePermission.checked)
                }
                Account.AccountButton {
                    objectName: "feriaRequestAccept"
                    Layout.fillWidth: true; implicitWidth: 100
                    visible: root.current && (root.current.kind === "permission" || root.reviewingDownload || !!picker.entry
                        || !!root.fileAccess || root.pageDialog || root.signingIn)
                    enabled: !(root.current?.capture || root.reviewingDownload || root.rememberable)
                        || (!requestMessage.truncated && (!picker.entry || !!picker.choice))
                    variant: root.reviewingDownload ? "secondary" : "primary"
                    text: root.acceptLabel()
                    onClicked: if (root.current) root.answer(root.current.id, true, "", -1, savePermission.checked)
                }
            }
        }
    }
}
