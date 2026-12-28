pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi
import "FeriaTabModel.js" as TabModel
import "FeriaMediaControls.js" as Transport

// This dialog has no player or persistent playback state of its own.
// Each row controls a live, explicitly identified element in a single tab.
Dialog {
    id: controls
    objectName: "feriaMediaControls"
    required property var deck
    required property bool presented
    property var sourceEntry: deck ? deck.activeEntry : null
    readonly property bool privateMode: !!sourceEntry?.descriptor.privateBrowsing
    readonly property string soundOwner: sourceEntry?.browser?.soundOwner || ""
    property int epoch: 0
    property int cursor: 0
    property int serial: 0
    property var owners: ({})
    property string notice: ""
    property bool showFormats: false
    modal: true
    focus: true
    width: parent ? Math.max(0, Math.min(710, parent.width - 32)) : 0
    height: parent ? Math.max(0, Math.min(660, parent.height - 32,
        showFormats ? 560 : 135 + Math.max(1, players.count) * 210)) : 0
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    padding: 20
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop; radius: 18; border.color: theme.edge }
    Overlay.modal: Rectangle { color: Qt.rgba(0,0,0,0.50) }
    ListModel { id: players }

    function pageFor(id) {
        if (!visible || !presented || !deck || !deck.ready || !sourceEntry) return null
        const page = deck.browserForSession(id)
        if (!page || !!page.temporarySettings !== privateMode || page.activitySuspended
                || !page.documentReady || page.replacementLoadPending || page.loading
                || page.lifecycleState !== WebEngineView.LifecycleState.Active || page.lifecycleBlocked
                || page.closingSession || page.rendererLost || page.clearingSession
                || !page.settings.javascriptEnabled || !page.siteOrigin) return null
        return page
    }
    function indexOfTab(id) {
        for (let i = 0; i < players.count; ++i)
            if (players.get(i).space === id) return i
        return -1
    }
    function forget(i) {
        delete owners[players.get(i).space]
        players.remove(i)
    }
    function request(id, page, action, key, value) {
        const session = epoch
        const document = page.javascriptEpoch
        return page.evaluateJavaScript(Transport.request(action, key, value), function(sample) {
            if (!controls || session !== controls.epoch || !page || page.javascriptEpoch !== document
                    || controls.pageFor(id) !== page) return
            const i = controls.indexOfTab(id)
            if (!sample || !sample.key) {
                if (i >= 0) controls.forget(i)
                if (action !== "read") controls.notice = "The player changed. Use the controls on its page."
                return
            }
            let owner = controls.owners[id]
            if (!owner || owner.page !== page || owner.document !== document || owner.element !== sample.key) {
                if (i >= 0) controls.forget(i)
                owner = {page:page, document:document, key:++controls.serial, element:sample.key}
                controls.owners[id] = owner
            }
            const data = {space:id, mediaKey:owner.key, title:page.title || page.siteOrigin,
                origin:page.siteOrigin, kind:sample.kind, position:sample.position, duration:sample.duration,
                live:sample.live, windowStart:sample.windowStart,
                playing:sample.playing, muted:sample.muted, speed:sample.speed, volume:sample.volume,
                repeating:sample.loop, seekable:sample.seekable, denied:sample.denied,
                canFrame:!!sample.video && page.providerId === "browser",
                captionChoices:sample.captions, captionIndex:sample.activeTrack, bufferEnd:sample.buffered,
                resolution:sample.width ? sample.width + " × " + sample.height : "",
                frameCount:sample.frames, dropped:sample.dropped,
                tabMuted:page.audioMuted, detached:!!controls.deck.entries[id].hostWindow}
            const current = controls.indexOfTab(id)
            if (current < 0) players.append(data)
            else players.set(current, data)
        }, WebEngineScript.ApplicationWorld)
    }
    function refresh() {
        if (!visible || !deck || !deck.ready || !presented || showFormats) return
        for (let i = players.count - 1; i >= 0; --i) {
            const id = players.get(i).space
            const page = pageFor(id)
            const owner = owners[id]
            if (!page || !owner || owner.page !== page || owner.document !== page.javascriptEpoch) forget(i)
        }
        // Avoid waking dormant tabs or queuing calls behind a busy renderer.
        const tabs = TabModel.partition(deck.sessions.browsers(), privateMode).tabs
        let count = 0
        for (let i = 0; i < tabs.length && count < 12; ++i) {
            cursor %= tabs.length
            const id = tabs[cursor++].id
            const page = pageFor(id)
            if (page && !page.pendingJavaScript && request(id, page, "read", 0, 0)) ++count
        }
    }
    function change(id, key, action, value) {
        const page = pageFor(id)
        const owner = owners[id]
        if (!page || !owner || owner.page !== page || owner.document !== page.javascriptEpoch
                || owner.key !== key || page.browserRequests.current || page.browserRequests.printTicket) {
            notice = "The tab is no longer available. Check its page."
            return
        }
        notice = ""
        if (action === "switch") {
            close()
            deck.presentTab(id)
        } else if (action === "float" || action === "video") {
            const target = action === "video" ? {key:owner.element, epoch:owner.document,
                width:page.width, height:page.height, url:String(page.url)} : null
            if (!deck.detachTab(id, true)) {
                notice = "This tab could not move to a floating window."
                return
            }
            const window = deck.entries[id]?.hostWindow
            if (target && window) window.focusVideo(target)
            close()
        } else if (action === "muteOthers") {
            deck.muteOtherTabs(id, "")
            refresh()
        } else if (action === "tabMute") {
            deck.toggleTabMute(id)
            refresh()
        } else if (!request(id, page, action, owner.element, value)) {
            notice = "The page could not accept that control."
        }
    }

    onOpened: {
        ++epoch
        cursor = 0
        notice = ""
        refresh()
        done.forceActiveFocus()
    }
    onClosed: { ++epoch; players.clear(); owners = ({}); notice = ""; showFormats = false }
    onPrivateModeChanged: if (visible) close()
    onPresentedChanged: if (!presented && visible) close()
    Connections {
        target: controls.deck
        function onQuiescingChanged() { if (!controls.deck.ready) controls.close() }
    }
    Timer { interval: 900; running: controls.opened && !controls.showFormats; repeat: true; onTriggered: controls.refresh() }
    Shortcut { sequence: "Ctrl+Alt+M"; enabled: controls.visible; onActivated: controls.close() }
    component LabelText: Text {
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.inkDim
        textFormat: Text.PlainText
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(46, contentItem.implicitWidth + 18)
        implicitHeight: 34
        variant: "tab"
    }

    contentItem: ColumnLayout {
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            LabelText {
                Layout.fillWidth: true
                text: controls.showFormats ? "Playback support"
                    : controls.privateMode ? "Media in private tabs" : "Media controls"
                font.family: theme.display
                font.pixelSize: 26
                color: theme.ink
            }
            Action {
                objectName: "feriaMediaSupportToggle"
                text: controls.showFormats ? "Players" : "Formats"
                Accessible.name: controls.showFormats ? "Show media controls" : "Check playback format support"
                onClicked: {
                    controls.showFormats = !controls.showFormats
                    if (!controls.showFormats) controls.refresh()
                }
            }
            Action {
                id: done
                text: "Done"
                objectName: "feriaMediaDone"
                onClicked: controls.close()
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: theme.edge }
        FeriaMediaSupport {
            host: controls
            visible: controls.showFormats
            Layout.fillWidth: true
            Layout.fillHeight: true
        }
        ListView {
            id: list
            visible: !controls.showFormats
            objectName: "feriaMediaList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            spacing: 10
            model: players
            ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
            LabelText {
                anchors.centerIn: parent
                width: parent.width - 32
                horizontalAlignment: Text.AlignHCenter
                visible: !list.count
                text: "No players available. Start audio or video in a tab and try again."
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            delegate: Rectangle {
                id: row
                required property int index
                required property var model
                readonly property bool compact: width < 550
                readonly property bool wide: width >= 460
                component MuteOthers: Action {
                    objectName: visible ? "feriaMuteOthers_" + row.index : ""
                    text: "Mute others"
                    Accessible.description: "Mute other tabs and service spaces in this browsing mode"
                    onClicked: row.send("muteOthers")
                }
                function send(action, value) {
                    controls.change(model.space, model.mediaKey, action, Number(value || 0))
                }
                width: list.width - 14
                height: layout.implicitHeight + 24
                color: theme.glassTint
                radius: 12
                ColumnLayout {
                    id: layout
                    x: 14; y: 12
                    width: parent.width - 28
                    spacing: 7
                    RowLayout {
                        Layout.fillWidth: true
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 3
                            LabelText {
                                objectName: "feriaMediaTitle_" + row.index
                                Layout.fillWidth: true
                                font.weight: Font.DemiBold
                                font.pixelSize: 16
                                color: theme.ink
                                text: row.model.title
                            }
                            LabelText {
                                Layout.fillWidth: true
                                color: controls.soundOwner === row.model.space ? theme.gold : theme.inkDim
                                text: row.model.kind + "  ·  " + row.model.origin
                                    + (controls.soundOwner === row.model.space ? "  ·  Other tabs muted" : "")
                                Accessible.name: text
                            }
                        }
                        MuteOthers { visible: row.wide && !controls.soundOwner }
                        Action {
                            objectName: "feriaMediaPopOut_" + row.index
                            text: "Float video"
                            visible: row.model.canFrame && !row.model.detached
                            Accessible.description: "Focus a visible video in the floating tab"
                            onClicked: row.send("video")
                        }
                        Action {
                            text: "Open tab"
                            objectName: "feriaMediaOpen_" + row.index
                            onClicked: row.send("switch")
                        }
                        FeriaPageToolButton {
                            objectName: "feriaMediaFloat_" + row.index
                            visible: !row.model.detached
                            iconSource: "../../assets/icons/lucide/picture-in-picture-2.svg"
                            helpText: "Float tab on top"
                            onClicked: row.send("float")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        LabelText {
                            text: row.model.live && row.model.seekable ? "−" + seek.behindLive
                                : seek.fmtTime(seek.shownPos)
                            visible: !row.model.live || row.model.seekable
                            color: theme.ink
                        }
                        Colosseum.PlaybackSeekBar {
                            id: seek
                            objectName: "feriaMediaSeek_" + row.index
                            Layout.fillWidth: true
                            enabled: row.model.seekable
                            // Hold the original time axis during a drag. A later
                            // poll may advance the start or change the span.
                            property real dragStart: 0
                            property real dragDuration: 0
                            readonly property string behindLive: fmtTime(Math.max(0, dur - shownPos))
                            onSeekingChanged: if (seeking) {
                                dragStart = row.model.windowStart
                                dragDuration = row.model.duration
                            }
                            onEnabledChanged: if (!enabled) seeking = false
                            Accessible.name: row.model.live ? "Seek live stream" : "Seek"
                            Accessible.description: row.model.live && enabled
                                ? behindLive + " behind live. " + fmtTime(dur) + " available." : ""
                            Accessible.onIncreaseAction: if (seek.enabled) seek.session.seekRelative(10)
                            Accessible.onDecreaseAction: if (seek.enabled) seek.session.seekRelative(-10)
                            session: QtObject {
                                readonly property real duration: seek.seeking ? seek.dragDuration : row.model.duration
                                readonly property real position: row.model.position
                                readonly property real bufferedSeconds: row.model.bufferEnd
                                readonly property var chapters: []
                                function seekExact(seconds) {
                                    if (row.model.live && seconds >= duration) row.send("live")
                                    else row.send("seek", (seek.seeking ? seek.dragStart : row.model.windowStart) + seconds)
                                }
                                function seekRelative(delta) { row.send("skip", delta) }
                            }
                        }
                        LabelText {
                            visible: !row.model.live || !row.model.seekable
                            text: row.model.live ? "Live" : seek.fmtTime(row.model.duration)
                        }
                        Action {
                            objectName: "feriaMediaLive_" + row.index
                            visible: row.model.live && row.model.seekable
                            text: "Live"
                            Accessible.name: "Jump to live"
                            onClicked: row.send("live")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Action {
                            objectName: "feriaMediaBack_" + row.index
                            text: "−10 s"
                            Accessible.name: "Back ten seconds"
                            enabled: row.model.seekable
                            visible: row.wide
                            onClicked: seek.session.seekRelative(-10)
                        }
                        Action {
                            objectName: "feriaMediaPlay_" + row.index
                            text: row.model.playing ? "Pause" : "Play"
                            variant: "primary"
                            implicitWidth: 78
                            onClicked: row.send(row.model.playing ? "pause" : "play")
                        }
                        Action {
                            objectName: "feriaMediaForward_" + row.index
                            text: "+10 s"
                            Accessible.name: "Forward ten seconds"
                            enabled: row.model.seekable
                            visible: row.wide
                            onClicked: seek.session.seekRelative(10)
                        }
                        Action {
                            objectName: "feriaMediaLoop_" + row.index
                            text: "Loop"
                            selected: row.model.repeating
                            Accessible.checkable: true
                            Accessible.checked: selected
                            onClicked: row.send("loop", !row.model.repeating)
                        }
                        Item { Layout.fillWidth: true }
                        Action {
                            objectName: "feriaMediaSpeed_" + row.index
                            text: row.model.speed + "×"
                            Accessible.name: "Playback speed " + text
                            onClicked: {
                                const speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
                                row.send("speed", speeds[(speeds.indexOf(row.model.speed) + 1) % speeds.length])
                            }
                        }
                        FeriaPageToolButton {
                            objectName: "feriaMediaMute_" + row.index
                            readonly property bool silenced: row.model.muted || row.model.tabMuted
                            iconSource: silenced ? "../../assets/icons/lucide/volume-x.svg" : "../../assets/icons/lucide/volume-2.svg"
                            helpText: row.model.tabMuted ? "Unmute tab" : row.model.muted ? "Unmute player" : "Mute player"
                            onClicked: row.send(row.model.tabMuted ? "tabMute" : "mute", !row.model.muted)
                        }
                        RowLayout {
                            visible: !row.compact
                            spacing: 3
                            Action {
                                objectName: "feriaMediaSofter_" + row.index
                                text: "−"
                                implicitWidth: 30
                                Accessible.name: "Lower player volume"
                                enabled: row.model.volume > 0
                                onClicked: row.send("volume", Math.max(0, Math.round(row.model.volume * 10 - 1) / 10))
                            }
                            LabelText {
                                Layout.preferredWidth: 42
                                text: Math.round(100 * row.model.volume) + "%"
                                horizontalAlignment: Text.AlignHCenter
                            }
                            Action {
                                objectName: "feriaMediaLouder_" + row.index
                                text: "+"
                                implicitWidth: 30
                                Accessible.name: "Raise player volume"
                                enabled: row.model.volume < 1
                                onClicked: row.send("volume", Math.min(1, Math.round(row.model.volume * 10 + 1) / 10))
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!row.model.resolution || captions.tracks.length > 0
                        spacing: 8
                        LabelText {
                            objectName: "feriaMediaQuality_" + row.index
                            Layout.fillWidth: true
                            text: row.model.resolution + (row.model.frameCount
                                ? "   ·   " + row.model.dropped + " dropped of " + row.model.frameCount + " frames" : "")
                        }
                        FeriaBrowserPicker {
                            id: captions
                            objectName: "feriaMediaCaptions_" + row.index
                            readonly property var tracks: JSON.parse(row.model.captionChoices || "[]")
                            property var choices: []
                            label: "Captions and subtitles"
                            Layout.fillWidth: false
                            Layout.preferredWidth: Math.min(210, Math.max(128, row.width * 0.38))
                            visible: tracks.length > 0
                            model: ["Captions off"].concat(tracks.map(track => track.label))
                            currentIndex: row.model.captionIndex
                            // A playlist may reorder its tracks with the picker open.
                            popup.onAboutToShow: choices = tracks
                            onActivated: index => {
                                const active = popup.visible || choices.length ? choices : tracks
                                choices = []
                                if (index === 0) row.send("caption", 0)
                                else if (active[index - 1]?.id && active[index - 1]?.id === tracks[index - 1]?.id)
                                    row.send("caption", active[index - 1].id)
                                else controls.notice = "The captions changed. Choose a track again."
                            }
                        }
                    }
                    MuteOthers { visible: !row.wide && !controls.soundOwner }
                    LabelText {
                        Layout.fillWidth: true
                        visible: row.model.denied
                        color: theme.gold
                        text: "This player requires interaction on its page."
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !controls.showFormats
            LabelText {
                Layout.fillWidth: true
                text: controls.notice || (controls.soundOwner
                    ? "Other tabs muted in this browsing mode. Site and tab mute settings still apply."
                    : "One player per live tab. Some embedded players only respond on their own page.")
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                Accessible.role: Accessible.StatusBar
            }
            Action {
                objectName: "feriaRestoreTabSound"
                text: "Undo"
                visible: !!controls.soundOwner
                Accessible.name: "Undo mute other tabs"
                onClicked: {
                    if (controls.soundOwner && controls.deck.muteOtherTabs(controls.sourceEntry.sessionId, controls.soundOwner))
                        controls.refresh()
                }
            }
        }
    }
}
