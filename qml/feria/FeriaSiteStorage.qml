pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaSiteStorage.js" as Storage

ColumnLayout {
    id: storage
    objectName: "feriaSiteStorage"
    required property var hostPanel
    property var owner: null
    property string token: ""
    property int operation: 0
    property int documentId: -1
    property var counts: ({})
    property double usage: -1
    property bool busy: false
    property bool clearing: false
    property bool confirming: false
    property bool waiting: false
    property string status: ""
    property var chosen: []
    readonly property bool active: !!token
    readonly property bool live: !!(active && hostPanel.visible && hostPanel.valid && hostPanel.site && owner
        && owner === hostPanel.browser && owner.javascriptEpoch === documentId && owner.documentReady
        && !owner.loading && !owner.replacementLoadPending && !owner.rendererLost
        && !owner.clearingSession && !owner.closingSession && owner.settings.javascriptEnabled)
    readonly property int categories: chosen.length
    signal reviewed()
    spacing: 8
    Colosseum.Theme { id: theme }

    function stop() {
        ++operation
        watchdog.stop()
        poll.stop()
        waiting = busy = clearing = confirming = false
        token = ""
        owner = null
        documentId = -1
        counts = ({})
        usage = -1
        chosen = []
        status = ""
    }
    function review() {
        if (busy || !hostPanel.valid || !hostPanel.site || !hostPanel.browser?.documentReady) return
        stop()
        owner = hostPanel.browser
        documentId = owner.javascriptEpoch
        token = String(Date.now()) + "-" + operation
        if (!live) { stop(); return }
        run([])
        reviewed()
    }
    function select(name) {
        if (busy || confirming || !live || !(counts[name] > 0)) return
        chosen = chosen.includes(name) ? chosen.filter(v => v !== name) : chosen.concat([name])
    }
    function clearSelected() {
        if (live && !busy && confirming && chosen.length) run(chosen.slice())
    }
    function unavailable() {
        ++operation
        watchdog.stop()
        poll.stop()
        status = clearing ? "Removal could not be confirmed. Some changes may still finish."
                          : "Could not check storage in this page."
        busy = waiting = clearing = confirming = false
        counts = ({})
        chosen = []
        usage = -1
    }
    function run(selected) {
        const serial = ++operation
        clearing = !!selected.length
        busy = true
        confirming = false
        waiting = false
        status = clearing ? "Removing selected storage…" : "Checking this site…"
        watchdog.restart()
        if (!owner.evaluateJavaScript(Storage.request(hostPanel.origin, token, selected), function(ok) {
            if (!storage || serial !== storage.operation || !storage.live) return
            if (ok === true) poll.start()
            else storage.unavailable()
        }, WebEngineScript.ApplicationWorld)) unavailable()
    }
    function read() {
        if (!live || !busy || waiting) return
        waiting = true
        const serial = operation
        if (!owner.evaluateJavaScript(Storage.poll(token), function(result) {
            if (!storage || storage.operation !== serial || !storage.live) return
            storage.waiting = false
            if (result === "pending") return
            if (!result || !result.counts) { storage.unavailable(); return }
            poll.stop()
            watchdog.stop()
            storage.counts = result.counts
            storage.usage = result.usage
            storage.chosen = []
            storage.status = !storage.clearing ? ""
                : result.blocked ? "A database is in use. Its deletion may finish after you close tabs for this site."
                : result.complete ? "The selected storage was removed. The site may create new data."
                : "Some items remain or could not be checked. Close other tabs for this site and check again."
            storage.busy = storage.clearing = false
        }, WebEngineScript.ApplicationWorld)) unavailable()
    }
    onLiveChanged: {
        if (!active || live) return
        const serial = operation
        Qt.callLater(function() {
            if (storage && serial === storage.operation && storage.active && !storage.live) storage.stop()
        })
    }
    Timer { id: poll; interval: 130; repeat: true; triggeredOnStart: true; onTriggered: storage.read() }
    Timer { id: watchdog; interval: 12000; onTriggered: storage.unavailable() }

    component LabelText: Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        wrapMode: Text.Wrap
        font.family: theme.ui
        font.pixelSize: 13
        textFormat: Text.PlainText
        color: theme.inkDim
    }
    component Button: AccountUi.AccountButton {
        implicitWidth: Math.max(74, contentItem.implicitWidth + 22)
        implicitHeight: 36
    }
    LabelText {
        text: "For this address only, including its scheme and port. Cookies, browser history and downloaded files are separate."
    }
    LabelText {
        objectName: "feriaSiteStorageUsage"
        visible: storage.usage >= 0
        text: "Estimated usage including other storage   " + (storage.usage < 1048576
           ? Math.ceil(Math.max(0, storage.usage) / 1024) + " KiB" : (storage.usage / 1048576).toFixed(1) + " MiB")
        color: theme.ink
        font.weight: Font.DemiBold
    }
    Repeater {
        model: [
            {key:"local", label:"Local storage entries"},
            {key:"session", label:"Session entries in this tab"},
            {key:"databases", label:"IndexedDB databases"},
            {key:"caches", label:"Offline caches"},
            {key:"workers", label:"Service worker registrations"}
        ]
        delegate: FeriaBrowserCheckBox {
            required property var modelData
            readonly property int total: storage.counts[modelData.key] ?? -1
            objectName: "feriaSiteStorage_" + modelData.key
            text: modelData.label + "   ·   " + (total >= 0 ? total : storage.busy ? "…" : "Unavailable")
            enabled: total > 0 && storage.live && !storage.busy && !storage.confirming
            checked: storage.chosen.includes(modelData.key)
            onClicked: storage.select(modelData.key)
        }
    }
    LabelText {
        visible: storage.confirming
        color: theme.gold
        text: "Remove the checked items? This can sign you out or erase offline work. You can’t undo it."
    }
    RowLayout {
        Layout.fillWidth: true
        Button {
            objectName: "feriaSiteStorageRequest"
            visible: !storage.confirming
            enabled: storage.live && !storage.busy && storage.categories > 0
            text: "Remove selected"
            onClicked: {
                storage.confirming = true
                Qt.callLater(function() {
                    if (storage && storage.confirming && cancel.visible) cancel.forceActiveFocus()
                })
            }
        }
        Button {
            objectName: "feriaSiteStorageConfirm"
            visible: storage.confirming
            enabled: storage.live && !storage.busy && storage.categories > 0
            text: "Confirm removal"
            onClicked: storage.clearSelected()
        }
        Button {
            id: cancel
            objectName: "feriaSiteStorageCancel"
            visible: storage.confirming
            text: "Cancel"
            onClicked: storage.confirming = false
        }
        Button {
            objectName: "feriaSiteStorageRefresh"
            visible: !storage.confirming
            enabled: storage.live && !storage.busy
            text: "Check again"
            onClicked: storage.review()
        }
    }
}
