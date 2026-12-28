pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaSiteOptions.js" as SiteOptions

ColumnLayout {
    id: panel
    required property var deck
    required property var accountStore
    property var sourceBrowser: deck?.activeBrowser || null
    readonly property var browser: visible && deck && deck.ready ? sourceBrowser : null
    readonly property var profile: browser ? browser.profile : null
    property var items: []
    property int generation: -1
    property int revision: 0
    property double blocked: 0
    property var transport: ({})
    property var cookies: null
    property var selectedDomain: null
    property var cookieRows: []
    readonly property bool reviewing: !!cookies
    readonly property bool pending: !!cookies?.pending
    readonly property var filtered: {
        const words = query.text.toLowerCase().trim().split(/\s+/)
        return (reviewing ? cookieRows : items).filter(row => words.every(word => row.search.includes(word)))
    }
    signal backRequested()
    signal message(string text)
    spacing: 12
    Colosseum.Theme { id: theme }

    function finishCookies() {
        const old = cookies
        selectedDomain = null
        cookieRows = []
        cookies = null
        if (old) old.discard()
    }
    function showCookies() {
        finishCookies()
        if (!browser || !profile || browser.profileState?.engine !== profile
                || profile.offTheRecord !== browser.temporarySettings
                || generation !== accountStore?.browserGeneration) return
        cookies = deck.policy.reviewProfileCookies(browser)
        if (!cookies) {
            message("Open a browser tab to review cookies.")
            return
        }
        updateCookies()
        query.clear()
        query.forceActiveFocus()
    }
    function updateCookies() {
        if (!cookies) return
        const rows = cookies.domains().map(bucket => {
            const shared = bucket.domain.startsWith(".")
            const origin = shared ? bucket.domain.slice(1) : bucket.domain
            const amount = bucket.count + (bucket.count === 1 ? " cookie" : " cookies")
            const text = amount + (shared ? " · This domain and its subdomains" : " · This host only")
            return {origin, text, amount, shared, domain:bucket.domain, revision:bucket.revision,
                    search:(origin + " " + text).toLowerCase()}
        })
        rows.sort((a,b) => a.origin.localeCompare(b.origin) || a.domain.localeCompare(b.domain))
        if (selectedDomain && !rows.some(row => row.domain === selectedDomain.domain
                && row.revision === selectedDomain.revision)) {
            selectedDomain = null
            message("Cookies changed. Review the updated list.")
        }
        cookieRows = rows
    }
    function removeCookies() {
        const row = selectedDomain
        selectedDomain = null
        query.forceActiveFocus()
        if (!row || !browser || !cookies || !profile || browser !== sourceBrowser
                || browser.profileState?.engine !== profile || generation !== accountStore?.browserGeneration
                || !cookies.eraseDomain(row.domain, row.revision)) {
            message("Cookies changed. Review the updated list.")
            updateCookies()
        }
    }
    Connections {
        target: panel.cookies
        function onChanged() {
            if (panel.cookies && !panel.cookies.busy) panel.updateCookies()
        }
    }
    Connections {
        target: panel.reviewing ? panel.browser : null
        function onNavigationGenerationChanged() { panel.finishCookies() }
    }
    function refresh() {
        ++revision
        if (!profile || !accountStore || !browser || !browser.browserRequests || browser.profileState?.engine !== profile
                || !deck.ready || browser !== sourceBrowser || profile !== sourceBrowser?.profile) {
            items = []
            return
        }
        generation = accountStore.browserGeneration
        const rows = []
        // This signal may run before the page's browsing mode updates.
        // Never choose the regular store while switching to a private view.
        if (profile.offTheRecord !== browser.temporarySettings) {
            items = []
            return
        }
        const sites = (profile.offTheRecord ? browser.profileState.privateSites : accountStore.browserSites) || {}
        for (const origin of Object.keys(sites)) {
            const prefs = sites[origin]
            const details = Object.keys(prefs).map(key => SiteOptions.describe(key, prefs[key])).filter(Boolean)
            if (!details.length) continue
            rows.push({origin, text:details.join(" · "), permission:false})
        }
        const permissions = profile.listAllPermissions()
        for (const permission of permissions) {
            if (!permission.isValid || permission.state === WebEnginePermission.State.Ask) continue
            const origin = accountStore.browserOrigin(permission.origin.toString())
            if (!origin) continue
            const name = browser.browserRequests.permissionLabel(permission.permissionType)
            const text = (permission.state === WebEnginePermission.State.Granted ? "Allowed to " : "Denied permission to ") + name
            // Snapshot scalar values only. A live permission belongs to its
            // profile and must not be retained in a recycled delegate.
            rows.push({origin, text, permission:true, kind:Number(permission.permissionType),
                       state:Number(permission.state)})
        }
        for (const row of rows) {
            row.search = (row.origin + " " + row.text).toLowerCase()
            row.revision = revision
        }
        rows.sort((a, b) => a.origin.localeCompare(b.origin) || Number(!!a.permission) - Number(!!b.permission)
                  || a.text.localeCompare(b.text))
        items = rows
        blocked = browser.profileState.filterActive ? deck.policy.blockedRequestCount(profile) : 0
        transport = browser.profileState.securePages ? deck.policy.pageTransportCounts(profile) : ({})
    }
    function reset(row) {
        if (!profile || !browser || !accountStore || !deck.ready || !row || row.revision !== revision
                || generation !== accountStore.browserGeneration || browser !== sourceBrowser || profile !== sourceBrowser?.profile) return
        if (row.permission) {
            const live = profile.queryPermission(row.origin, row.kind)
            if (!live.isValid || live.state !== row.state) { refresh(); return }
            live.reset()
        } else if (profile.offTheRecord) {
            if (browser.profileState?.engine !== profile) return
            const copy = Object.assign({}, browser.profileState.privateSites)
            delete copy[row.origin]
            browser.profileState.privateSites = copy
        } else if (!accountStore.setBrowserSite(generation, row.origin, {})) {
            message("Could not reset the settings for this site.")
            return
        }
        message(row.permission ? "Permission cleared." : "Settings reset. Reload open pages to apply all changes.")
        refresh()
    }
    onVisibleChanged: {
        finishCookies()
        items = []
        generation = -1
        query.clear()
        if (visible) {
            refresh()
            query.forceActiveFocus()
        }
    }
    onBrowserChanged: finishCookies()
    onProfileChanged: {
        finishCookies()
        if (visible) refresh()
    }
    Connections {
        target: panel.visible ? panel.accountStore : null
        function onBrowserSitesChanged() { panel.refresh() }
        function onProfileChanged() { panel.finishCookies(); panel.items = []; panel.generation = -1 }
    }
    component LabelText: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(80, contentItem.implicitWidth + 28)
        implicitHeight: 34
        Accessible.name: text
    }
    RowLayout {
        Layout.fillWidth: true
        Action {
            objectName: "feriaSiteSettingsBack"
            text: panel.width < 500 ? "Back" : "Back to settings"
            onClicked: panel.backRequested()
        }
        Action {
            objectName: "feriaSiteRulesTab"
            text: panel.width < 500 ? "Permissions" : "Rules and permissions"
            variant: "tab"
            selected: !panel.reviewing
            onClicked: { panel.finishCookies(); query.clear(); query.forceActiveFocus() }
        }
        Action {
            objectName: "feriaSiteCookiesTab"
            text: "Cookies"
            variant: "tab"
            selected: panel.reviewing
            enabled: !panel.pending
            onClicked: panel.showCookies()
        }
        Item { Layout.fillWidth: true }
        Action {
            objectName: "feriaSiteSettingsRefresh"
            text: "Refresh"
            enabled: !panel.pending || !!panel.cookies?.delayed
            onClicked: panel.reviewing ? panel.showCookies() : panel.refresh()
        }
    }
    LabelText {
        objectName: "feriaBlockedRequests"
        visible: !panel.reviewing
        text: "Use site information on an open page to change how that site works. " +
              (panel.browser?.profileState?.filterActive
               ? "Blocked requests since this profile opened · " + panel.blocked : "")
        wrapMode: Text.Wrap
    }
    LabelText {
        objectName: "feriaSecurePageCounts"
        visible: !panel.reviewing && !!panel.browser?.profileState?.securePages
        text: "HTTPS upgrade attempts · " + (panel.transport.upgraded || 0)
              + "     Blocked page requests · " + (panel.transport.refused || 0)
        wrapMode: Text.Wrap
    }
    LabelText {
        objectName: "feriaCookieWarning"
        visible: !!panel.cookies && !panel.cookies.previousAvailable
        color: theme.gold
        wrapMode: Text.Wrap
        text: SiteOptions.partialCookieWarning
    }
    LabelText {
        objectName: "feriaCookieStatus"
        visible: panel.reviewing && !panel.selectedDomain
        wrapMode: Text.Wrap
        text: !panel.cookies ? "" : panel.cookies.delayed ? "Some removals are unconfirmed. Refresh to check."
            : panel.pending ? "Waiting for the browser to confirm removal…"
            : panel.cookies.removed ? "Removed " + panel.cookies.removed + (panel.cookies.removed === 1 ? " cookie." : " cookies.")
            : "Removing cookies can sign you out. Other site data stays on this device."
    }
    TextField {
        id: query
        objectName: "feriaSiteSettingsSearch"
        Layout.fillWidth: true
        implicitHeight: 40
        leftPadding: 12; rightPadding: 12
        color: theme.ink
        font.family: theme.ui; font.pixelSize: 14
        selectByMouse: true
        placeholderTextColor: theme.inkDimmer
        placeholderText: panel.reviewing ? "Search cookie domains" : "Search sites, settings and permissions"
        onTextChanged: panel.selectedDomain = null
        Accessible.name: placeholderText
        background: Rectangle { radius: 10; color: theme.glassTint; border.color: query.activeFocus ? theme.gold : theme.edge }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: !!panel.selectedDomain
        LabelText {
            color: theme.ink
            text: panel.selectedDomain ? "Remove " + panel.selectedDomain.amount + " from "
                + panel.selectedDomain.origin + (panel.selectedDomain.shared ? " and its subdomains" : "")
                + "? You may be signed out." : ""
            wrapMode: Text.Wrap
        }
        Action {
            id: cancel
            objectName: "feriaCancelCookieRemoval"
            text: "Cancel"
            onClicked: { panel.selectedDomain = null; query.forceActiveFocus() }
        }
        Action {
            objectName: "feriaConfirmCookieRemoval"
            text: "Remove"
            onClicked: panel.removeCookies()
        }
    }
    ListView {
        id: list
        objectName: "feriaSiteSettingsList"
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: panel.filtered
        spacing: 6
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
        delegate: Rectangle {
            id: entry
            required property int index
            required property var modelData
            width: Math.max(0, list.width - 18)
            height: Math.max(68, fields.implicitHeight + 24)
            color: theme.glassTint
            radius: 10
            RowLayout {
                id: fields
                anchors { left: parent.left; right: parent.right; margins: 14; verticalCenter: parent.verticalCenter }
                spacing: 14
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    LabelText {
                        color: theme.ink
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        text: entry.modelData.origin
                        elide: Text.ElideMiddle
                    }
                    LabelText { text: entry.modelData.text; wrapMode: Text.Wrap }
                }
                Action {
                    objectName: (entry.modelData.domain ? "feriaRemoveCookies_" : "feriaSiteReset_") + entry.index
                    text: entry.modelData.domain ? "Remove…" : entry.modelData.permission ? "Ask again" : "Reset settings"
                    enabled: !entry.modelData.domain || !panel.pending
                    Accessible.name: text + " for " + entry.modelData.origin + ", " + entry.modelData.text
                    onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(entry.index, ListView.Contain)
                    onClicked: {
                        if (!entry.modelData.domain) panel.reset(entry.modelData)
                        else {
                            panel.selectedDomain = entry.modelData
                            cancel.forceActiveFocus()
                        }
                    }
                }
            }
        }
        LabelText {
            anchors.centerIn: parent
            visible: !list.count
            width: Math.max(0, parent.width - 20)
            horizontalAlignment: Text.AlignHCenter
            text: query.text.trim() ? "No sites match your search."
                : panel.reviewing ? "No cookies to show." : "No saved site settings or permissions."
        }
    }
}
