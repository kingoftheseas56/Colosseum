pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi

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
    readonly property bool site: !!origin
    readonly property var browser: deck ? deck.activeBrowser : null
    readonly property bool valid: !!(deck && deck.ready && accountStore
        && accountStore.browserGeneration === generation && sessionId === deck.sessions.activeId
        && browser && (!site || browser.siteOrigin === origin))
    readonly property bool allTime: period.currentIndex === 4
    onValidChanged: if (visible && !valid) close()
    onClosed: {
        permissions = []
        pendingCache = false
        notice = ""
    }
    modal: true
    focus: true
    closePolicy: pendingCache ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    width: Math.min(540, Math.max(0, parent ? parent.width - 32 : 540))
    height: Math.min(site ? 622 : 540, Math.max(0, parent ? parent.height - 32 : 540))
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: 22
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.5) }

    function prepare(address) {
        if (!deck || !browser || !accountStore) return
        origin = address
        sessionId = deck.sessions.activeId
        generation = accountStore.browserGeneration
        notice = ""
        modified = false
        if (!valid) return
        refreshPermissions()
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
        cache.checked = false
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
    function toggle(key) {
        if (!valid) return
        const next = Object.assign({}, browser.siteOptions)
        if (next[key]) delete next[key]
        else next[key] = true
        save(next)
    }
    function clearSelected() {
        if (!valid || site || pendingCache) return
        const hours = [1, 24, 168, 672, 0][period.currentIndex]
        const clearSites = allTime && sites.checked
        const clearCache = allTime && cache.checked
        if (history.checked || downloads.checked || clearSites) {
            if (!accountStore.clearBrowsingData(generation, hours, history.checked, downloads.checked, clearSites)) {
                notice = "Could not clear browsing data."
                return
            }
        }
        if (clearCache) {
            pendingCache = deck.clearWebCache()
            notice = pendingCache ? "Clearing cached files…" : "Cache busy. Wait for page loads and downloads to finish, then retry."
        } else notice = "Selected records cleared."
        history.checked = downloads.checked = sites.checked = cache.checked = false
    }
    Connections {
        target: panel.deck
        function onCacheClearingChanged() {
            if (panel.pendingCache && !panel.deck.cacheClearing) {
                panel.pendingCache = false
                panel.notice = "Selected data cleared."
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
    component Choice: CheckBox {
        id: choice
        Layout.fillWidth: true
        implicitHeight: 37
        hoverEnabled: true
        indicator: Rectangle {
            x: 2; y: Math.round((choice.height - height) / 2)
            width: 20; height: 20; radius: 6
            color: theme.glassTint
            border.color: choice.activeFocus || choice.hovered || choice.checked ? theme.gold : theme.edge
            Rectangle {
                anchors.centerIn: parent
                width: 10; height: 10; radius: 3
                visible: choice.checked
                color: theme.gold
            }
        }
        contentItem: LabelText {
            leftPadding: 32
            verticalAlignment: Text.AlignVCenter
            text: choice.text
        }
    }
    contentItem: ColumnLayout {
        spacing: 12
        LabelText {
            text: panel.site ? "Site settings" : "Clear browsing data"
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
        Rectangle { Layout.fillWidth: true; height: 1; color: theme.edge }
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: body.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: scroll }
            ColumnLayout {
                id: body
                width: Math.max(0, scroll.width - 18)
                spacing: 4
                ColumnLayout {
                    visible: panel.site
                    Layout.fillWidth: true
                    spacing: 4
                    LabelText {
                        text: (panel.origin.startsWith("http://") ? "Unencrypted HTTP" : "HTTPS address")
                            + (panel.browser && panel.browser.temporarySettings
                                ? " · Changes last until all private tabs close." : " · Saved for this site only.")
                        color: theme.inkDim
                    }
                    Repeater {
                        model: [
                            {key:"dark", label:"Use dark colors"},
                            {key:"pauseAutoplay", label:"Require a gesture for media playback"},
                            {key:"blockPopups", label:"Block windows opened by scripts"},
                            {key:"noImages", label:"Stop loading images"},
                            {key:"noAnimation", label:"Stop animated images"},
                            {key:"noScripts", label:"Disable JavaScript"},
                            {key:"hideLocalIPs", label:"Limit WebRTC to public interfaces"},
                            {key:"noPdf", label:"Download PDFs instead of viewing them"}
                        ]
                        delegate: Choice {
                            required property var modelData
                            objectName: "feriaSite_" + modelData.key
                            text: modelData.label
                            checked: !!(panel.browser && panel.browser.siteOptions && panel.browser.siteOptions[modelData.key])
                            onClicked: panel.toggle(modelData.key)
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
                    Choice { id: history; objectName: "feriaClearVisits"; text: "Browsing history" }
                    Choice { id: downloads; objectName: "feriaClearDownloadList"; text: "Download history" }
                    Choice { id: sites; objectName: "feriaClearSiteSettings"; visible: panel.allTime; text: "Saved site settings and zoom levels" }
                    Choice {
                        id: cache
                        objectName: "feriaClearCache"
                        visible: panel.allTime && !!(panel.deck && panel.deck.sharedProfile)
                        text: "Cached web files"
                    }
                    LabelText {
                        text: panel.allTime ? "Cookies and permissions are unchanged."
                            : "Choose All time to also clear site settings or cached files."
                        color: theme.inkDim
                    }
                }
            }
        }
        LabelText { visible: !!panel.notice; text: panel.notice; color: theme.gold; Accessible.name: text }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                objectName: "feriaBrowserResetPermissions"
                visible: panel.site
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
                enabled: !panel.pendingCache
                onClicked: panel.close()
            }
            ActionButton {
                visible: panel.site ? panel.modified : true
                objectName: "feriaPrivacyApply"
                variant: "primary"
                enabled: panel.valid && !panel.pendingCache && (panel.site || history.checked || downloads.checked
                    || (panel.allTime && (sites.checked || (cache.visible && cache.checked))))
                text: panel.site ? "Reload" : "Clear selected"
                onClicked: {
                    if (panel.site) { panel.close(); panel.reloadRequested() }
                    else panel.clearSelected()
                }
            }
        }
    }
}
