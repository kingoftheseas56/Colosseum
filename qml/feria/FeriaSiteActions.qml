pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaSiteApp.js" as SiteApp

ColumnLayout {
    id: panel
    objectName: "feriaSiteActions"
    required property var host
    signal dismiss()
    readonly property var store: host.deck.accountStore
    property var page
    property var app
    property string documentUrl: ""
    property int epoch: -1
    property int generation: -1
    property int revision: -1
    property var rows: []
    property string token: ""
    property string status: ""
    readonly property bool live: !!(page && host.compactSite && host.actions?.available
        && host.page === page && page.javascriptEpoch === epoch && String(page.url) === documentUrl
        && store.browserGeneration === generation && store.browserBookmarkRevision === revision
        && host.siteApp.url === app.url && page.siteOrigin === app.origin)
    readonly property string selected: rows[picker.currentIndex]?.url || ""
    readonly property bool reviewed: !!(live && selected && !token && !address.truncated
        && store.browserWindowDestination(app.origin, selected) === selected)
    Colosseum.Theme { id: theme }
    spacing: 6

    function add(list, name, value) {
        const url = store.browserWindowDestination(app.origin, value)
        if (url && !list.some(row => row.url === url)) list.push({name, url})
    }
    Component.onCompleted: {
        app = host.siteApp
        generation = store.browserGeneration
        revision = store.browserBookmarkRevision
        page = host.page
        epoch = page.javascriptEpoch
        documentUrl = String(page.url)
        const choices = []
        add(choices, "Window start", app.startUrl || app.url)
        add(choices, "Saved bookmark", app.url)
        add(choices, "Current page", documentUrl)
        rows = choices
        picker.currentIndex = 0
        picker.forceActiveFocus()
    }
    function check() {
        if (!live || token || !page.settings.javascriptEnabled) return
        token = String(Date.now()) + "-" + Math.random()
        status = "Checking for public shortcuts…"
        watchdog.start()
        if (!page.evaluateJavaScript(SiteApp.declaration, function(address) {
            if (!panel || !panel.token || !panel.live) return
            const file = address && panel.store.browserWindowDestination(panel.app.origin, address)
            if (!file || !panel.page.evaluateJavaScript(SiteApp.request(file, panel.token), function(ok) {
                if (!panel || !panel.token || !panel.live) return
                if (ok === true) poll.start()
                else panel.finish([])
            }, WebEngineScript.ApplicationWorld)) panel.finish([])
        }, WebEngineScript.ApplicationWorld)) finish([])
    }
    function cancel() {
        poll.stop()
        watchdog.stop()
        if (token && page && page.javascriptEpoch === epoch && !page.closingSession && !page.clearingSession)
            page.evaluateJavaScript(SiteApp.read(token, true), null, WebEngineScript.ApplicationWorld)
        token = ""
    }
    Component.onDestruction: cancel()
    function finish(result) {
        watchdog.stop()
        token = ""
        const choices = rows.slice()
        const count = choices.length
        // WebEngine returns a QVariantList. Read its indexed values.
        for (let i = 0; result && i < result.length; ++i) {
            const row = result[i]
            add(choices, "Site · " + row.name, row.url)
            if (choices.length >= count + 8) break
        }
        if (choices.length > count) {
            rows = choices
            picker.currentIndex = count
            status = "Check the site’s address before opening or saving."
        } else status = "No additional public shortcuts found."
        picker.forceActiveFocus()
    }
    Timer {
        id: poll
        interval: 125
        onTriggered: {
            if (!panel.live || !panel.token) return
            if (!panel.page.evaluateJavaScript(SiteApp.read(panel.token, false), function(result) {
                if (!panel || !panel.live || !panel.token) return
                if (result === "pending") poll.start()
                else panel.finish(result)
            }, WebEngineScript.ApplicationWorld)) panel.finish([])
        }
    }
    Timer {
        id: watchdog
        interval: 6500
        onTriggered: { panel.cancel(); panel.finish([]) }
    }
    Shortcut {
        sequence: "Esc"
        enabled: panel.live && !picker.popup.visible
        onActivated: panel.dismiss()
    }
    component Button: AccountUi.AccountButton {
        implicitWidth: contentItem.implicitWidth + 22
        implicitHeight: 34
    }
    component LabelText: Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        wrapMode: Text.WrapAnywhere
    }
    RowLayout {
        Layout.fillWidth: true
        FeriaBrowserPicker {
            id: picker
            objectName: "feriaWindowDestinations"
            label: "Site window shortcuts"
            model: panel.rows.map(row => row.name)
            enabled: !panel.token
        }
        Button {
            objectName: "feriaCheckSite"
            text: "Check site"
            Accessible.description: "Check for public shortcuts from this site without sending cookies."
            enabled: panel.live && !panel.status && panel.page.settings.javascriptEnabled
            onClicked: panel.check()
        }
        FeriaPageToolButton {
            objectName: "feriaCloseShortcuts"
            iconSource: "../../assets/icons/lucide/x.svg"
            helpText: "Close site shortcuts (Esc)"
            onClicked: panel.dismiss()
        }
    }
    LabelText {
        id: address
        objectName: "feriaWindowDestination"
        text: panel.selected
        maximumLineCount: 3
        elide: Text.ElideRight
    }
    LabelText {
        color: theme.inkDim
        wrapMode: Text.Wrap
        text: address.truncated ? "Make the window wider to review the full address."
            : panel.status || "The window start also opens with Alt+Home. Your bookmark stays the same."
    }
    RowLayout {
        Button {
            objectName: "feriaOpenDestination"
            text: "Open"
            variant: "primary"
            enabled: panel.reviewed
            onClicked: {
                if (!panel.reviewed) return
                const target = panel.selected
                const owner = panel.host
                panel.dismiss()
                owner.navigate(target)
            }
        }
        Button {
            objectName: "feriaSaveDestination"
            text: panel.selected === panel.app?.startUrl ? "Current start"
                : panel.selected === panel.app?.url ? "Use bookmark as start" : "Use as start"
            enabled: panel.reviewed && panel.selected !== panel.app.startUrl
            onClicked: {
                if (!enabled || !panel.reviewed) return
                const owner = panel.host
                if (panel.store.setBrowserWindowStart(panel.generation, panel.revision, panel.app.url, panel.selected)) {
                    owner.focusContent()
                    owner.alert("Window start saved. Press Alt+Home to open it.")
                } else panel.status = "Couldn’t save the window start. Reopen the shortcuts and try again."
            }
        }
    }
}
