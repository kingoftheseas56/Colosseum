pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi

ColumnLayout {
    id: panel
    required property var deck
    required property var accountStore
    property var sourceBrowser: deck?.activeBrowser || null
    readonly property var browser: visible && deck && deck.ready ? sourceBrowser : null
    readonly property var profile: browser ? browser.profile : null
    readonly property bool temporary: !!(profile && profile.offTheRecord)
    property var items: []
    property int generation: -1
    property int revision: 0
    property double blocked: 0
    property var transport: ({})
    readonly property var filtered: {
        const words = query.text.toLowerCase().trim().split(/\s+/)
        return items.filter(row => words.every(word => row.search.includes(word)))
    }
    signal backRequested()
    signal message(string text)
    spacing: 12
    Colosseum.Theme { id: theme }

    function refresh() {
        ++revision
        if (!profile || !accountStore || !browser || !browser.browserRequests
                || !deck.ready || browser !== sourceBrowser || profile !== sourceBrowser?.profile) {
            items = []
            return
        }
        generation = accountStore.browserGeneration
        const rows = []
        // This signal may run before the derived 'temporary' label updates.
        // Never choose the regular store while switching to a private view.
        if (profile.offTheRecord !== browser.temporarySettings) {
            items = []
            return
        }
        const sites = (profile.offTheRecord ? profile.privateSites : accountStore.browserSites) || {}
        const labels = {
            dark: "Dark colors", keepAwake: "Always active", noAnimation: "Still images",
            noScripts: "JavaScript off", noPdf: "Download PDFs", noImages: "Images off",
            hideLocalIPs: "Public WebRTC interfaces", blockPopups: "Popups blocked",
            noCanvasRead: "Canvas reading off",
            pauseAutoplay: "Autoplay off", allowTrackers: "Resource blocking off",
            allowMultipleDownloads: "Multiple downloads allowed"
        }
        for (const origin of Object.keys(sites)) {
            const prefs = sites[origin]
            const details = Object.keys(prefs).filter(key => key === "muteSite" || prefs[key])
                .map(key => key === "muteSite" ? (prefs[key] ? "Sound muted" : "Sound allowed")
                    : key === "zoom" ? "Zoom " + Math.round(prefs.zoom * 100) + "%" : labels[key] || key)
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
        blocked = profile.filterActive ? deck.policy.blockedRequestCount(profile) : 0
        transport = profile.securePages ? deck.policy.pageTransportCounts(profile) : ({})
    }
    function reset(row) {
        if (!profile || !browser || !accountStore || !deck.ready || !row || row.revision !== revision
                || generation !== accountStore.browserGeneration || browser !== sourceBrowser || profile !== sourceBrowser?.profile) return
        if (row.permission) {
            const live = profile.queryPermission(row.origin, row.kind)
            if (!live.isValid || live.state !== row.state) { refresh(); return }
            live.reset()
        } else if (profile.offTheRecord) {
            const copy = Object.assign({}, profile.privateSites)
            delete copy[row.origin]
            profile.privateSites = copy
        } else if (!accountStore.setBrowserSite(generation, row.origin, {})) {
            message("Could not reset the settings for this site.")
            return
        }
        message(row.permission ? "Permission cleared." : "Settings reset. Reload open pages to apply all changes.")
        refresh()
    }
    onVisibleChanged: {
        items = []
        generation = -1
        query.clear()
        if (visible) {
            refresh()
            query.forceActiveFocus()
        }
    }
    onProfileChanged: if (visible) refresh()
    Connections {
        target: panel.visible ? panel.accountStore : null
        function onBrowserSitesChanged() { panel.refresh() }
        function onProfileChanged() { panel.items = []; panel.generation = -1 }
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
            text: "Back to settings"
            onClicked: panel.backRequested()
        }
        LabelText {
            horizontalAlignment: Text.AlignRight
            text: panel.temporary ? "Private session only" : "Regular profile"
        }
        Action {
            objectName: "feriaSiteSettingsRefresh"
            text: "Refresh"
            onClicked: panel.refresh()
        }
    }
    LabelText {
        objectName: "feriaBlockedRequests"
        text: "Use site information on an open page to change how that site works. " +
              (panel.profile && panel.profile.filterActive
               ? "Blocked requests since this profile opened · " + panel.blocked : "")
        wrapMode: Text.Wrap
    }
    LabelText {
        objectName: "feriaSecurePageCounts"
        visible: !!(panel.profile && panel.profile.securePages)
        text: "HTTPS upgrade attempts · " + (panel.transport.upgraded || 0)
              + "     Blocked page requests · " + (panel.transport.refused || 0)
        wrapMode: Text.Wrap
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
        placeholderText: "Search sites, settings and permissions"
        Accessible.name: placeholderText
        background: Rectangle { radius: 10; color: theme.glassTint; border.color: query.activeFocus ? theme.gold : theme.edge }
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
                    objectName: "feriaSiteReset_" + entry.index
                    text: entry.modelData.permission ? "Ask again" : "Reset settings"
                    Accessible.name: text + " for " + entry.modelData.origin + ", " + entry.modelData.text
                    onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(entry.index, ListView.Contain)
                    onClicked: panel.reset(entry.modelData)
                }
            }
        }
        LabelText {
            anchors.centerIn: parent
            visible: !list.count
            width: Math.max(0, parent.width - 20)
            horizontalAlignment: Text.AlignHCenter
            text: query.text.trim() ? "No sites match your search." : "No saved site settings or permissions."
        }
    }
}
