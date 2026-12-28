pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaSiteOptions.js" as SiteOptions

Dialog {
    id: panel
    objectName: "feriaPrivacyDialog"
    required property var deck
    required property var accountStore
    signal reloadRequested()
    property string origin: ""
    property int generation: -1
    property string sessionId: ""
    property string notice: ""
    property var permissions: []
    property bool modified: false
    property bool pendingCache: false
    property bool cookieRequested: false
    property var resourceCounts: ({})
    readonly property var allowedRules: (valid && site && browser.siteOptions?.allowedHostRules)
        ? browser.siteOptions.allowedHostRules.split(" ") : []
    property var ruleRows: []
    property bool showingRules: false
    readonly property bool filtering: !!(valid && site && browser.profileState?.filterActive
        && deck.policy?.blockedSiteRequests)
    function refreshRules() {
        resourceCounts = filtering ? deck.policy.blockedSiteRequests(browser) : ({})
        const rows = Array.from(resourceCounts.rules || [])
        // A saved exception must remain removable even after counters expire.
        for (const rule of allowedRules)
            if (!rows.some(row => row.rule === rule)) rows.push({rule, blocked:0})
        ruleRows = rows
    }
    function toggleHostRule(row) {
        if (!valid || !site || !row.rule) return
        const rules = allowedRules.slice()
        const index = rules.indexOf(row.rule)
        if (index >= 0) rules.splice(index, 1)
        else {
            if (!filtering || !row.imported || browser.siteOptions.allowTrackers) return
            if (rules.length >= 32) {
                notice = "You can allow up to 32 imported rules per site."
                return
            }
            rules.push(row.rule)
        }
        const next = Object.assign({}, browser.siteOptions)
        if (rules.length) next.allowedHostRules = rules.join(" ")
        else delete next.allowedHostRules
        save(next)
    }
    onFilteringChanged: {
        showingRules = false
        if (visible) refreshRules()
    }
    property var cookieList: null
    readonly property bool reviewing: !!cookieList || storage.active
    property int cookieGeneration: -1
    function finishCookieReview() {
        const old = cookieList
        cookieList = null
        if (old) old.discard()
        includeShared.checked = false
        cookieGeneration = -1
        notice = ""
    }
    function showCookies() {
        if (!valid || !site || !browser.documentReady) return
        storage.stop()
        finishCookieReview()
        cookieGeneration = browser.navigationGeneration
        cookieList = deck.policy.reviewSiteCookies(browser)
        if (!cookieList) notice = "Couldn’t check cookies for this page."
        else scroll.contentY = 0
    }
    Connections {
        target: panel.cookieList ? panel.browser : null
        function onNavigationGenerationChanged() {
            if (panel.browser.navigationGeneration !== panel.cookieGeneration) panel.finishCookieReview()
        }
    }
    readonly property bool site: !!origin
    property var browser: deck ? deck.activeBrowser : null
    property string sourceId: deck?.sessions?.activeId || ""
    readonly property bool valid: !!(deck && deck.ready && accountStore
        && accountStore.browserGeneration === generation && sessionId === sourceId
        && browser && (!site || browser.siteOrigin === origin))
    readonly property bool allTime: period.currentIndex === 4
    onValidChanged: if (visible && !valid) close()
    onClosed: {
        storage.stop()
        finishCookieReview()
        permissions = []
        resourceCounts = ({})
        ruleRows = []
        showingRules = false
        pendingCache = false
        notice = ""
    }
    modal: true
    focus: true
    closePolicy: pendingCache || storage.clearing ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.min(540, Math.max(0, parent ? parent.width - 32 : 540))
    height: Math.min(cookieList ? 476 : site ? 676 : 596, Math.max(0, parent ? parent.height - 32 : 540))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: 22
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    function prepare(address) {
        if (!deck || !browser || !accountStore) return
        storage.stop()
        finishCookieReview()
        origin = address
        sessionId = sourceId
        generation = accountStore.browserGeneration
        notice = ""
        modified = false
        cookieRequested = false
        if (!valid) return
        refreshPermissions()
        showingRules = false
        refreshRules()
        open()
        scroll.contentY = 0
    }
    function showSite() {
        if (browser && browser.siteOrigin) prepare(browser.siteOrigin)
    }
    function showData() {
        period.currentIndex = 0
        history.checked = true
        downloads.checked = false
        sites.checked = false
        cache.checked = cookies.checked = grants.checked = false
        prepare("")
    }
    function refreshPermissions() {
        permissions = valid && site ? browser.browserRequests.currentSitePermissions().filter(p => p.isValid) : []
    }
    function save(options) {
        if (!valid || !site) return
        if (!browser.changeSite(origin, generation, options)) {
            notice = "Could not save these settings."
            return
        }
        modified = true
        notice = "Reload to apply all changes."
    }
    function toggle(key, reset) {
        if (!valid) return
        const next = Object.assign({}, browser.siteOptions)
        const value = !browser.siteFlag(key)
        if (reset || value === browser.siteDefault(key)) delete next[key]
        else next[key] = value
        save(next)
    }
    function clearSelected() {
        if (!valid || site || pendingCache) return
        cookieRequested = false
        const hours = [1, 24, 168, 672, 0][period.currentIndex]
        const clearSites = allTime && sites.checked
        const clearCache = allTime && cache.visible && cache.checked
        const deleteCookies = allTime && cookies.visible && cookies.checked
        const resetPermissions = allTime && grants.visible && grants.checked
        if (history.checked || downloads.checked || clearSites) {
            if (!accountStore.clearBrowsingData(generation, hours, history.checked, downloads.checked, clearSites)) {
                notice = "Could not clear browsing data."
                return
            }
            if (history.checked && deck.sessions && typeof deck.sessions.clearBrowserCloses === "function")
                deck.sessions.clearBrowserCloses(hours)
        }
        history.checked = downloads.checked = sites.checked = false
        if (resetPermissions) {
            const list = deck.sharedProfile.listAllPermissions()
            for (const permission of list)
                if (permission.isValid) permission.reset()
            grants.checked = false
        }
        if (deleteCookies) {
            if (!deck.policy.requestCookieDeletion(deck.sharedProfile)) {
                notice = "Could not start cookie removal."
                return
            }
            cookies.checked = false
            cookieRequested = true
        }
        if (clearCache) {
            pendingCache = deck.clearWebCache()
            if (pendingCache) cache.checked = false
            notice = pendingCache ? "Clearing cached files…" : "Cache busy. Wait for page loads and downloads to finish, then retry."
        } else notice = cookieRequested ? "Cookie removal requested. Other selected records cleared." : "Selected records cleared."
    }
    Connections {
        target: panel.deck
        function onCacheClearingChanged() {
            if (panel.pendingCache && !panel.deck.cacheClearing) {
                panel.pendingCache = false
                panel.notice = panel.cookieRequested ? "Cache cleared. Cookie removal requested." : "Selected data cleared."
            }
        }
    }
    component LabelText: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
    }
    component ActionButton: AccountUi.AccountButton {
        implicitWidth: Math.max(72, contentItem.implicitWidth + 28)
        implicitHeight: 36
        Accessible.name: text
    }
    contentItem: ColumnLayout {
        spacing: 12
        LabelText {
            text: panel.cookieList ? "Site cookies" : storage.active ? "Site storage"
                : panel.site ? "Site settings" : "Clear browsing data"
            font.family: theme.display
            font.pixelSize: 26
            font.weight: Font.DemiBold
        }
        LabelText {
            objectName: "feriaPrivacyOrigin"
            text: panel.site ? panel.origin : "Regular profile only. Files, bookmarks, account activity and open tabs stay in place."
            color: panel.site && panel.origin.startsWith("http://") ? theme.gold : theme.inkDim
            maximumLineCount: 2
            elide: Text.ElideMiddle
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: theme.edge }
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: scroll }
            function reveal(control) {
                if (!control || !control.activeFocus) return
                let parentItem = control
                while (parentItem && parentItem !== body) parentItem = parentItem.parent
                if (!parentItem) return
                const top = control.mapToItem(body, 0, 0).y
                if (top < contentY) contentY = Math.max(0, top - 4)
                else if (top + control.height + 4 > contentY + height)
                    contentY = Math.min(Math.max(0, contentHeight - height), top + control.height + 4 - height)
            }
            Connections {
                target: panel.visible ? scroll.Window.window : null
                function onActiveFocusItemChanged() { scroll.reveal(scroll.Window.window?.activeFocusItem) }
            }
            ColumnLayout {
                id: body
                width: Math.max(0, scroll.width - 18)
                spacing: 4
                ColumnLayout {
                    visible: panel.site && !panel.reviewing
                    Layout.fillWidth: true
                    spacing: 4
                    LabelText {
                        text: (panel.origin.startsWith("http://") ? "Unencrypted HTTP" : "HTTPS address")
                            + (panel.browser && panel.browser.temporarySettings
                                ? " · Changes last until all private tabs close." : " · Saved for this site only.")
                        color: theme.inkDim
                    }
                    LabelText {
                        objectName: "feriaDocumentResponse"
                        readonly property var response: panel.valid && panel.browser.documentReady
                            ? panel.browser.documentResponse : null
                        text: response ? [response.status ? "HTTP " + response.status : "", response.type]
                            .filter(value => !!value).join(" · ") : ""
                        visible: !!text
                        color: theme.inkDim
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        ActionButton {
                            objectName: "feriaReviewSiteCookies"
                            text: "Review site cookies"
                            visible: !!panel.deck && !!panel.deck.policy && !!panel.deck.policy.reviewSiteCookies
                            enabled: panel.valid && !!panel.browser && panel.browser.documentReady
                            onClicked: panel.showCookies()
                        }
                        ActionButton {
                            objectName: "feriaReviewSiteStorage"
                            text: "Site storage"
                            enabled: panel.valid && !!panel.browser?.documentReady && !panel.browser.loading
                                && !panel.browser.replacementLoadPending && !!panel.browser.settings?.javascriptEnabled
                            onClicked: storage.review()
                        }
                    }
                    ColumnLayout {
                        visible: panel.filtering || panel.allowedRules.length > 0
                        Layout.fillWidth: true
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            LabelText {
                                objectName: "feriaBlockedCount"
                                text: !panel.filtering ? "Host blocking is off"
                                    : panel.resourceCounts.count === undefined ? "No blocking details available"
                                    : "Blocked requests here  ·  " + panel.resourceCounts.count
                                color: panel.resourceCounts.count ? theme.gold : theme.inkDim
                            }
                            ActionButton {
                                objectName: "feriaShowBlockedHosts"
                                variant: "link"
                                text: panel.showingRules ? "Hide details" : "Details"
                                onClicked: {
                                    panel.showingRules = !panel.showingRules
                                    if (panel.showingRules) panel.refreshRules()
                                }
                            }
                        }
                        LabelText {
                            visible: panel.showingRules
                            color: theme.inkDim
                            text: panel.ruleRows.some(row => row.imported) || panel.allowedRules.length
                                ? "An exception allows this domain and its subdomains here. Other blocking rules still apply."
                                : "Recent blocks across tabs on this site."
                        }
                        Repeater {
                            model: panel.showingRules ? panel.ruleRows : []
                            delegate: RowLayout {
                                id: hit
                                required property var modelData
                                required property int index
                                readonly property bool allowed: panel.allowedRules.includes(modelData.rule)
                                visible: !!modelData.blocked || allowed
                                Layout.fillWidth: true
                                LabelText {
                                    objectName: "feriaBlockedRule_" + hit.index
                                    text: hit.modelData.rule || qsTr("Other matching rules")
                                    wrapMode: Text.WrapAnywhere
                                }
                                LabelText {
                                    Layout.fillWidth: false
                                    text: String(hit.modelData.blocked)
                                    color: theme.inkDim
                                }
                                ActionButton {
                                    objectName: "feriaToggleHostRule_" + hit.index
                                    visible: hit.allowed || !!hit.modelData.imported
                                    enabled: hit.allowed || (panel.filtering && !panel.browser?.siteOptions?.allowTrackers)
                                    variant: "link"
                                    text: hit.allowed ? "Block again" : "Allow on this site"
                                    Accessible.name: text + " · " + hit.modelData.rule
                                    onClicked: panel.toggleHostRule(hit.modelData)
                                }
                            }
                        }
                        ActionButton {
                            objectName: "feriaRefreshBlockedHosts"
                            visible: panel.showingRules
                            Layout.leftMargin: 4
                            Layout.topMargin: 3
                            variant: "link"
                            text: "Check again"
                            onClicked: panel.refreshRules()
                        }
                        FeriaBrowserCheckBox {
                            objectName: "feriaSite_allowTrackers"
                            visible: panel.filtering
                            text: "Allow blocked resources on this site"
                            checked: !!panel.browser?.siteOptions?.allowTrackers
                            onClicked: panel.toggle("allowTrackers")
                        }
                    }
                    RowLayout {
                        id: sharing
                        readonly property var access: panel.valid ? panel.browser?.browserRequests?.screenAccess : null
                        visible: !!access?.available
                        Layout.fillWidth: true
                        LabelText {
                            text: sharing.access?.allowedOrigin
                                ? "Screen access was allowed. End sharing in the page or close the tab."
                                : "Screen or window sharing"
                        }
                        ActionButton {
                            objectName: "feriaAskToShare"
                            visible: !sharing.access?.allowedOrigin
                            text: sharing.access?.armed ? "Cancel request" : "Let page ask once"
                            Accessible.description: "For two minutes, this page can ask to share a screen or window. You choose the source."
                            onClicked: {
                                const gate = sharing.access
                                if (!gate || gate.origin !== panel.origin || !gate.available) return
                                if (gate.armed) gate.withdraw()
                                else if (gate.enableOnce()) panel.close()
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        LabelText { text: "Sound"; Layout.preferredWidth: 96 }
                        FeriaBrowserPicker {
                            id: sound
                            objectName: "feriaSiteSound"
                            label: "Sound for this site"
                            model: [(panel.browser?.muteByDefault ? "Default (mute)" : "Default (allow)"), "Allow", "Mute"]
                            currentIndex: panel.browser?.siteSound || 0
                            enabled: panel.valid && panel.site
                            onActivated: index => {
                                if (!panel.valid || !panel.browser.changeSiteSound(panel.origin, panel.generation, index)) {
                                    panel.notice = "Could not change site sound."
                                    sound.currentIndex = Qt.binding(() => panel.browser?.siteSound || 0)
                                    return
                                }
                                panel.notice = panel.browser.tabSilent && !panel.browser.siteSilent
                                    ? "Sound allowed here. This tab is still muted." : "Site sound updated."
                            }
                        }
                    }
                    Repeater {
                        model: SiteOptions.switches
                        delegate: RowLayout {
                            id: exception
                            required property var modelData
                            Layout.fillWidth: true
                            readonly property string key: modelData.key
                            readonly property bool custom: !!(panel.valid && !modelData.siteOnly
                                && typeof panel.browser.siteOptions[key] === "boolean")
                            FeriaBrowserCheckBox {
                                id: option
                                objectName: "feriaSite_" + exception.key
                                Layout.minimumWidth: 0
                                text: exception.modelData.label
                                checked: panel.valid && panel.browser.siteFlag(exception.key)
                                Accessible.description: exception.custom ? "Site exception" : "Default"
                                onClicked: panel.toggle(exception.key)
                            }
                            FeriaPageToolButton {
                                objectName: "feriaInherit_" + exception.key
                                visible: exception.custom
                                iconSource: "../../assets/icons/lucide/rotate-ccw.svg"
                                helpText: "Use the browser default for " + exception.modelData.label
                                onClicked: {
                                    // Reset hides this button. Keep keyboard
                                    // input and Escape in the site dialog.
                                    option.forceActiveFocus()
                                    panel.toggle(exception.key, true)
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        LabelText {
                            text: "Saved zoom  " + Math.round((panel.browser ? panel.browser.savedZoom || 1 : 1) * 100) + "%"
                        }
                        ActionButton {
                            objectName: "feriaRememberZoom"
                            text: "Remember current zoom"
                            onClicked: panel.save(Object.assign({}, panel.browser.siteOptions, {zoom: panel.browser.zoomFactor}))
                        }
                    }
                    LabelText {
                        text: panel.permissions.length ? "Permissions" : "No saved permissions for this site."
                        color: theme.inkDim
                    }
                    Repeater {
                        model: panel.permissions
                        delegate: RowLayout {
                            id: permissionRow
                            required property var modelData
                            Layout.fillWidth: true
                            LabelText {
                                text: panel.browser ? panel.browser.browserRequests.permissionLabel(permissionRow.modelData.permissionType)
                                    + (permissionRow.modelData.state === WebEnginePermission.State.Granted ? " · Allowed" : " · Blocked") : ""
                            }
                            ActionButton {
                                text: "Ask again"
                                onClicked: {
                                    if (!panel.valid || !permissionRow.modelData.isValid) return
                                    permissionRow.modelData.reset()
                                    panel.refreshPermissions()
                                }
                            }
                        }
                    }
                }
                FeriaSiteStorage {
                    id: storage
                    Layout.fillWidth: true
                    visible: active
                    hostPanel: panel
                    onReviewed: { panel.notice = ""; scroll.contentY = 0 }
                }
                ColumnLayout {
                    id: siteCookies
                    objectName: "feriaSiteCookies"
                    visible: !!panel.cookieList
                    Layout.fillWidth: true
                    spacing: 14
                    readonly property var review: panel.cookieList
                    readonly property int hostCount: review ? review.count - review.shared : 0
                    readonly property int selectedCount: review && includeShared.checked ? review.count : hostCount
                    readonly property int removed: review ? review.removed : 0
                    LabelText {
                        text: panel.browser && panel.browser.temporarySettings
                            ? "Private browsing only" : "Regular browsing only"
                        color: theme.gold
                    }
                    LabelText {
                        objectName: "feriaCookieCount"
                        text: !siteCookies.review || siteCookies.review.busy ? "Checking cookies…"
                            : siteCookies.review.count ? "Only on this host   " + siteCookies.hostCount
                                + "     ·     Shared across hosts   " + siteCookies.review.shared
                            : "No cookies reported for this host."
                    }
                    LabelText {
                        color: theme.inkDim
                        text: "Cookie removal can sign you out. Sites may set new cookies, and other site storage stays in place."
                    }
                    LabelText {
                        visible: !!siteCookies.review && !siteCookies.review.previousAvailable
                        color: theme.gold
                        text: "Earlier cookies were unavailable. Only changes since this browser session began are shown."
                    }
                    FeriaBrowserCheckBox {
                        id: includeShared
                        objectName: "feriaIncludeSharedCookies"
                        text: "Also remove cookies shared with related hosts"
                        visible: !!siteCookies.review && siteCookies.review.shared > 0
                        enabled: !!siteCookies.review && !siteCookies.review.pending
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        ActionButton {
                            objectName: "feriaDeleteSiteCookies"
                            text: "Remove selected (" + siteCookies.selectedCount + ")"
                            enabled: panel.valid && !!siteCookies.review && !siteCookies.review.busy
                                && !siteCookies.review.pending && siteCookies.selectedCount > 0
                            onClicked: {
                                if (!panel.valid || !panel.cookieList || !panel.cookieList.erase(includeShared.checked))
                                    panel.notice = "Couldn’t request removal. Check again."
                            }
                        }
                        ActionButton { text: "Check again"; onClicked: panel.showCookies() }
                    }
                    LabelText {
                        visible: !!siteCookies.review && (siteCookies.review.pending > 0 || siteCookies.removed > 0)
                        text: siteCookies.review && siteCookies.review.delayed
                            ? "Some removals are still unconfirmed. Check again or reload the site."
                            : siteCookies.review && siteCookies.review.pending
                            ? "Waiting for confirmation from the browser · " + siteCookies.review.pending
                            : "Cookies removed · " + siteCookies.removed
                        Accessible.role: Accessible.StatusBar
                        color: theme.gold
                    }
                }
                ColumnLayout {
                    visible: !panel.site
                    Layout.fillWidth: true
                    spacing: 10
                    LabelText { text: "Time range"; color: theme.inkDim }
                    RowLayout {
                        Layout.fillWidth: true
                        Repeater {
                            id: rangeButtons
                            model: ["1 hour", "24 hours", "7 days", "4 weeks", "All time"]
                            delegate: ActionButton {
                                required property int index
                                required property string modelData
                                objectName: "feriaDataPeriod_" + index
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                text: modelData
                                variant: period.currentIndex === index ? "primary" : "tab"
                                onClicked: period.currentIndex = index
                            }
                        }
                        QtObject { id: period; property int currentIndex: 0 }
                    }
                    FeriaBrowserCheckBox { id: history; objectName: "feriaClearVisits"; text: "Browsing history" }
                    FeriaBrowserCheckBox { id: downloads; objectName: "feriaClearDownloadList"; text: "Download history" }
                    FeriaBrowserCheckBox { id: sites; objectName: "feriaClearSiteSettings"; visible: panel.allTime; text: "Saved site settings and zoom levels" }
                    FeriaBrowserCheckBox {
                        id: cache
                        objectName: "feriaClearCache"
                        visible: panel.allTime && !!(panel.deck && panel.deck.sharedProfile)
                        text: "Cached web files"
                    }
                    FeriaBrowserCheckBox {
                        id: grants
                        objectName: "feriaClearPermissions"
                        visible: panel.allTime && !!(panel.deck && panel.deck.sharedProfile)
                        text: "Saved website permissions"
                    }
                    FeriaBrowserCheckBox {
                        id: cookies
                        objectName: "feriaClearCookies"
                        visible: panel.allTime && !!(panel.deck && panel.deck.sharedProfile)
                        text: "All cookies · May sign you out of sites"
                    }
                    LabelText {
                        text: panel.allTime ? "Site storage such as IndexedDB stays in place."
                            : "Choose All time for site settings, permissions, cookies and cache."
                        color: theme.inkDim
                    }
                }
            }
        }
        LabelText {
            text: storage.active ? storage.status : panel.notice
            visible: !!text
            color: theme.gold
            Accessible.name: text
            Accessible.role: Accessible.StatusBar
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "feriaBackToSite"
                visible: panel.reviewing
                enabled: !storage.clearing
                text: "Back"
                onClicked: {
                    if (storage.active) storage.stop()
                    else panel.finishCookieReview()
                    scroll.contentY = 0
                }
            }
            ActionButton {
                objectName: "feriaBrowserResetPermissions"
                visible: panel.site && !panel.reviewing
                text: "Reset site"
                onClicked: {
                    if (!panel.valid) return
                    panel.browser.browserRequests.resetSitePermissions()
                    panel.refreshPermissions()
                    panel.save({})
                }
            }
            Item { Layout.fillWidth: true }
            ActionButton {
                text: "Done"
                enabled: !panel.pendingCache && !storage.clearing
                onClicked: panel.close()
            }
            ActionButton {
                visible: panel.site ? panel.modified && !panel.reviewing : true
                objectName: "feriaPrivacyApply"
                variant: "primary"
                enabled: panel.valid && !panel.pendingCache && (panel.site || history.checked || downloads.checked
                    || (panel.allTime && (sites.checked || (cache.visible && cache.checked)
                        || (cookies.visible && cookies.checked) || (grants.visible && grants.checked))))
                text: panel.site ? "Reload" : "Clear selected"
                onClicked: {
                    if (panel.site) { panel.close(); panel.reloadRequested() }
                    else panel.clearSelected()
                }
            }
        }
    }
}
