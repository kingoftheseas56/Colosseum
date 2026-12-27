pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel

Dialog {
    id: tasks
    objectName: "feriaTaskManager"
    required property var deck
    required property bool presented
    property var sourceEntry: deck ? deck.activeEntry : null
    readonly property bool privateMode: !!sourceEntry?.descriptor.privateBrowsing
    readonly property var rows: {
        if (!visible || !deck || !presented || !deck.ready || !sourceEntry) return []
        deck.sessions.revision
        deck.presentationRevision
        return TabModel.partition(deck.sessions.browsers(), privateMode).tabs
    }
    property var samples: ({})
    property var versions: ({})
    property string notice: ""
    modal: true
    focus: true
    width: parent ? Math.max(0, Math.min(870, parent.width - 32)) : 0
    height: parent ? Math.max(0, Math.min(630, parent.height - 32)) : 0
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: 20
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0,0,0,0.50) }

    function refresh() {
        if (!deck || !deck.ready || !visible) return
        const next = {}
        const seen = {}
        for (let row of rows) {
            const page = deck.browserForSession(row.id)
            if (!page || page.discarded) continue
            const pid = page.renderProcessPid
            if (pid <= 0) continue
            const sample = seen[pid] || deck.policy.rendererSample(page)
            if (Number(sample.pid) !== Number(pid)) continue
            seen[pid] = sample
            const last = samples[row.id]
            const ms = last ? sample.sampleMs - last.sampleMs : 0
            if (last && sample.started && last.started === sample.started && ms > 0 && sample.cpuMs >= last.cpuMs) {
                const load = (sample.cpuMs - last.cpuMs) / (ms * sample.processors)
                sample.cpu = Math.max(0, Math.min(100, load * 100))
            }
            next[row.id] = sample
        }
        samples = next
    }
    function freezeEligible() {
        let count = 0
        for (const row of rows) {
            const page = deck.browserForSession(row.id)
            if (page && page.freezeNow()) ++count
        }
        notice = count === 1 ? "Froze one background tab."
            : count ? "Froze " + count + " background tabs." : "No eligible background tabs."
    }
    onOpened: {
        versions = deck.policy.engineVersions()
        notice = ""
        refresh()
        closeButton.forceActiveFocus()
    }
    onClosed: { samples = ({}); versions = ({}); notice = "" }
    onPresentedChanged: if (!presented && visible) close()
    onPrivateModeChanged: if (visible) close()
    Connections {
        target: tasks.deck
        function onQuiescingChanged() { if (!tasks.deck.ready) tasks.close() }
    }
    Timer { running: tasks.opened; repeat: true; interval: 2000; onTriggered: tasks.refresh() }
    Shortcut { sequence: "Shift+Esc"; enabled: tasks.visible; onActivated: tasks.close() }
    component LabelText: Text {
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(66, contentItem.implicitWidth + 22)
        implicitHeight: 34
    }

    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                LabelText {
                    Layout.fillWidth: true
                    text: tasks.privateMode ? "Private tab activity" : "Tab activity"
                    font.family: theme.display; font.pixelSize: 26
                    color: theme.ink
                }
                LabelText {
                    Layout.fillWidth: true
                    text: "Qt WebEngine " + (tasks.versions.webEngine || "") + "   ·   Chromium "
                        + (tasks.versions.chromium || "") + "   ·   Security patch " + (tasks.versions.securityPatch || "—")
                    font.pixelSize: 12
                }
            }
            Action {
                objectName: "feriaFreezeEligible"
                text: "Freeze idle tabs"
                onClicked: tasks.freezeEligible()
            }
        }
        LabelText {
            Layout.fillWidth: true
            text: "Memory and CPU belong to the renderer process. Tabs with the same process ID share these values."
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: theme.edge }
        ListView {
            id: list
            objectName: "feriaTaskList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: tasks.rows
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
            delegate: Rectangle {
                id: row
                required property int index
                required property var modelData
                readonly property string sessionId: modelData.id
                readonly property var page: tasks.deck ? tasks.deck.browserForSession(sessionId) : null
                readonly property var stats: tasks.samples[sessionId] || ({})
                readonly property bool frozen: !!page && page.lifecycleState === WebEngineView.LifecycleState.Frozen
                readonly property bool foreground: !!page && page.visible
                width: list.width - 14
                height: 86
                color: foreground ? theme.glassHi : "transparent"
                radius: 10
                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                    spacing: 7
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: 3
                        LabelText {
                            Layout.fillWidth: true
                            text: row.modelData.title || row.modelData.target.url || "New tab"
                            color: theme.ink
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                        }
                        LabelText {
                            objectName: "feriaTaskState_" + row.index
                            readonly property bool unloaded: !!row.page && row.page.discarded
                            Layout.fillWidth: true
                            color: row.foreground ? theme.gold : theme.inkDim
                            text: {
                                const page = row.page
                                if (!page) return tasks.deck.entries[row.sessionId]?.deferred ? "Loads when selected" : "Starting"
                                const state = page.rendererLost ? "Renderer unavailable" : page.loading ? "Loading"
                                    : unloaded ? "Unloaded" : page.checkingForDiscard ? "Checking page"
                                    : row.foreground ? "Visible" : page.unloadDeclined ? "Protected page"
                                    : row.frozen ? "Frozen"
                                    : page.siteOptions.keepAwake ? "Kept active" : "Background"
                                return state + (page.audioMuted ? " · Muted" : page.recentlyAudible ? " · Playing audio" : "")
                                    + (page.siteOrigin ? " · " + page.siteOrigin : "")
                            }
                        }
                        LabelText {
                            objectName: "feriaRenderer_" + row.sessionId
                            Layout.fillWidth: true
                            font.pixelSize: 12
                            text: row.page && row.page.discarded ? "Reloads when selected"
                                : row.stats.pid ? "PID " + row.stats.pid + (row.stats.workingSet !== undefined
                                 ? "   ·   " + (row.stats.workingSet / 1048576).toFixed(1) + " MiB" : "")
                                 + (row.stats.cpu !== undefined ? "   ·   " + row.stats.cpu.toFixed(1) + "% CPU" : "")
                                 : "No renderer sample"
                        }
                    }
                    Action {
                        text: row.page && row.page.audioMuted ? "Unmute" : "Mute"
                        visible: tasks.width >= 640
                        enabled: !!row.page
                        onClicked: tasks.deck.toggleTabMute(row.sessionId)
                    }
                    Action {
                        objectName: "feriaUnloadTab_" + row.index
                        text: row.page && row.page.discarded ? "Reload" : "Unload"
                        visible: !tasks.privateMode && row.modelData.target.providerId === "browser" && tasks.width >= 530
                        enabled: !!row.page && (row.page.discarded || row.page.canUnload)
                        onClicked: {
                            if (row.page.discarded) row.page.wakePage()
                            else if (!row.page.unloadIdle()) tasks.notice = "This tab is still active."
                        }
                    }
                    Action {
                        objectName: "feriaFreezeTab_" + row.sessionId
                        text: row.frozen ? "Wake" : "Freeze"
                        enabled: !!row.page && (row.frozen || row.page.canFreezeNow)
                        onClicked: {
                            if (row.frozen) row.page.wakePage()
                            else if (!row.page.freezeNow()) tasks.notice = "This tab is still active."
                        }
                    }
                    Action {
                        text: "Switch"
                        variant: "tab"
                        enabled: tasks.deck.sessions.activeId !== row.sessionId && (!!row.page
                            || !!tasks.deck.entries[row.sessionId]?.deferred)
                        onClicked: {
                            const session = row.sessionId
                            tasks.close()
                            tasks.deck.presentTab(session)
                        }
                    }
                    FeriaPageToolButton {
                        objectName: "feriaTaskClose_" + row.index
                        iconSource: "../../assets/icons/lucide/x.svg"
                        helpText: "Close this tab"
                        onClicked: {
                            const session = row.sessionId
                            tasks.close()
                            tasks.deck.closePage(session)
                        }
                    }
                }
            }
        }
        LabelText {
            Layout.fillWidth: true
            text: tasks.notice || (tasks.privateMode
                ? "Freezing pauses background work. Switching back wakes the tab."
                : "Freeze pauses work. Unload frees memory and reloads the tab when selected. Unsaved work can be lost.")
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            Accessible.role: Accessible.StatusBar
        }
        Action {
            id: closeButton
            Layout.alignment: Qt.AlignRight
            text: "Done"
            onClicked: tasks.close()
        }
    }
}
