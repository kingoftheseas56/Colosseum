pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic

Item {
    id: panel
    implicitHeight: Math.min(456, Math.max(196, rows.height + 76))
    required property var player
    required property var settings
    property string page: ""
    property string video: "default"
    property string rate: "off"
    readonly property bool canMatch: Qt.platform.os === "windows" && player
        && typeof player.setMatchRefreshRate === "function"
    readonly property var rates: ({"off": qsTr("Off"), "fullscreen": qsTr("Match in fullscreen")})
    property string device: ""
    property var codecs: []
    property bool armed: false
    property bool started: false
    readonly property var status: player ? player.outputStatus || {} : {}
    readonly property var diagnostics: player && visible && !page ? player.playbackDiagnostics || {} : {}
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: panel.visible && !panel.page && !!panel.player
                 && typeof panel.player.requestPlaybackStatsAsync === "function"
        onTriggered: panel.player.requestPlaybackStatsAsync()
    }
    readonly property var source: player && visible && !page ? player.sourceVideo || {} : {}
    readonly property var devices: status.devices || {}
    readonly property string sound: settings ? settings.loudnessMode || "off" : "off"
    readonly property var videoLabels: ({"default": qsTr("Player default"), "hdr": qsTr("Automatic HDR"), "sdr": qsTr("Map HDR to SDR")})
    readonly property var sounds: ({"off": qsTr("Original"), "dialogue": qsTr("Dialogue"), "night": qsTr("Night"),
                                   "light": qsTr("Light normalization"), "full": qsTr("Full normalization")})
    readonly property var formats: ({"ac3": "AC-3", "eac3": "E-AC-3", "dts": "DTS", "dts-hd": "DTS-HD", "truehd": "TrueHD"})
    readonly property bool receiver: device !== "" && status.deviceRequested === device && !!status.receiverAvailable
    readonly property bool needsConfirmation: !!status.deviceChanged || !armed

    Theme { id: theme }

    // Receiver formats belong to one named endpoint. Remember the list, but
    // require an explicit enable for a new player or after a hardware change.
    Component.onCompleted: {
        if (!player || !settings) return
        let saved = {}
        try { saved = JSON.parse(settings.outputPreferencesJson) || {} } catch (_) {}
        if (canMatch) {
            rate = saved.matchRefreshRate === true ? "fullscreen" : "off"
            player.setMatchRefreshRate(rate === "fullscreen")
        }
        if (Object.keys(videoLabels).includes(saved.video)) video = saved.video
        if (typeof saved.device === "string" && saved.device.indexOf("/") > 0) device = saved.device
        if (device && Array.isArray(saved.codecs))
            codecs = Object.keys(formats).filter(key => saved.codecs.includes(key))
        if (video !== "default" || device) ensureStarted()
    }
    function ensureStarted() {
        if (!started && player)
            started = player.configureOutput(video, device, [])
        else if (started && player && typeof player.refreshDisplay === "function")
            player.refreshDisplay()
    }
    function apply() {
        settings.outputPreferencesJson = JSON.stringify({video, device, codecs, matchRefreshRate: rate === "fullscreen"})
        started = player.configureOutput(video, device, armed && sound === "off" ? codecs : [])
    }
    onSoundChanged: {
        if (armed && sound !== "off") {
            armed = false
            apply()
        }
    }
    onStatusChanged: {
        if (status.deviceChanged && armed) armed = false
    }
    function select(section, key) {
        if (section === "formats" && (!receiver || sound !== "off")) return
        if ((section === "video" && key === video) || (section === "device" && key === device)) {
            page = ""
            return
        }
        if (section === "rate" && canMatch) {
            rate = key
            player.setMatchRefreshRate(rate === "fullscreen")
        }
        if (section === "video") video = key
        if (section === "device") {
            device = key
            codecs = []
            armed = false
        }
        if (section === "sound") settings.loudnessMode = key
        if (section === "formats") {
            if (key === "enable") armed = needsConfirmation
            else {
                codecs = Object.keys(formats).filter(k => k === key ? !codecs.includes(k) : codecs.includes(k))
                armed = false
            }
        }
        if (section !== "sound") apply()
        if (section !== "formats" || key === "enable") page = ""
    }
    function knownText(value) {
        return typeof value === "string" && !/^(unknown|n\/a)$/i.test(value.trim()) ? value.trim() : ""
    }
    readonly property string sourceSummary: {
        const parts = []
        if (source.width > 0 && source.height > 0)
            parts.push(source.width + "×" + source.height)
        const codec = knownText(source.codec)
        if (codec) parts.push(codec.toUpperCase())
        const hdr = knownText(diagnostics.sourceHdr)
        if (hdr) parts.push(hdr)
        const audio = knownText(diagnostics.sourceAudio)
        if (audio) parts.push(audio)
        return parts.join(" · ")
    }
    readonly property string playbackSummary: {
        const parts = []
        const dropped = diagnostics.droppedFrames
        const cache = diagnostics.cacheSeconds
        const hw = knownText(diagnostics.hwdec)
        if (Number.isInteger(dropped) && dropped >= 0)
            parts.push(qsTr("Dropped frames %1").arg(dropped))
        if (Number.isFinite(cache) && cache >= 0)
            parts.push(qsTr("Cache %1 s").arg(cache.toFixed(1)))
        if (hw) parts.push(hw === "no" ? qsTr("Software decoding") : qsTr("HW %1").arg(hw))
        return parts.join(" · ")
    }
    function outputSummary() {
        if (status.refreshRestorePending)
            return qsTr("Couldn’t restore refresh rate. Check display settings.")
        // Only readbacks belong here. A chosen policy or an HDR-capable
        // display says nothing about the current video target.
        const gamma = status.targetGamma
        const sdr = ["bt.1886", "srgb", "gamma1.8", "gamma2.0", "gamma2.2",
                     "gamma2.4", "gamma2.6", "gamma2.8"].includes(gamma)
        const target = gamma === "pq" || gamma === "hlg" ? qsTr("%1 target").arg(gamma.toUpperCase())
                     : sdr ? qsTr("SDR target") : qsTr("Target unknown")
        const display = status.displayHdr === "hdr" ? qsTr("Display in HDR")
                      : status.displayHdr === "sdr" ? qsTr("Display in SDR") : ""
        const audio = status.audioOutput === "encoded" ? qsTr("Bitstream")
                    : status.audioOutput === "pcm" ? "PCM" : qsTr("Audio unknown")
        return [target, display, audio].filter(Boolean).join(" · ")
    }
    readonly property string encodedFormat: {
        if (status.audioOutput !== "encoded") return ""
        const format = String(status.audioFormat || "").replace(/^spdif-/, "")
        return formats[format === "dtshd" ? "dts-hd" : format] || ""
    }
    readonly property string passthrough: !device ? qsTr("Select a device")
        : !receiver ? qsTr("Unavailable")
        : sound !== "off" ? qsTr("Use original sound")
        : !codecs.length ? qsTr("Off")
        : needsConfirmation ? qsTr("Enable…")
        : status.audioDecision === "processing" ? qsTr("Processing audio")
        : status.audioDecision === "codec-unconfirmed" ? qsTr("Other format")
        : status.audioDecision === "pcm-fallback" ? qsTr("PCM fallback")
        : status.audioDecision === "allow-listed" ? encodedFormat || qsTr("Requested") : qsTr("Unavailable")
    readonly property var sections: ({"video": qsTr("Video"), "sound": qsTr("Sound"),
                                     "device": qsTr("Audio device"), "formats": qsTr("Passthrough")})
    readonly property var options: page === "rate" ? rates : page === "video" ? videoLabels : page === "sound" ? sounds
        : page === "device" ? Object.assign({"": qsTr("Player default")}, devices)
        : page === "formats" ? formats : sections
    readonly property var values: ({"rate": rates[rate], "video": /^(rejected|restore-failed|renderer-unsupported)/.test(status.videoDecision)
                                              ? qsTr("Mapping unavailable") : videoLabels[video],
                                    "sound": sounds[sound],
                                    "device": !device ? qsTr("Player default") : status.deviceSelected ? devices[device] : qsTr("Unavailable"),
                                    "formats": passthrough})

    onPageChanged: {
        scroll.contentY = 0
        if (visible) Qt.callLater(function() {
            if (panel.visible && choices.count) choices.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason)
        })
    }
    Keys.onEscapePressed: function(event) { event.accepted = !!panel.page; panel.page = "" }

    component Choice: KeyboardAction {
        id: choice
        property string label
        property string value
        property bool selected: false
        width: rows.width
        height: panel.page ? 46 : 42
        opacity: enabled ? 1 : 0.55
        accessibleName: label + (value ? ", " + value : "")
        Accessible.checkable: !!panel.page && !value
        Accessible.checked: selected
        onActiveFocusChanged: {
            if (!activeFocus) return
            if (y < scroll.contentY) scroll.contentY = y
            if (y + height > scroll.contentY + scroll.height) scroll.contentY = y + height - scroll.height
        }
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: choice.selected ? Qt.rgba(1,1,1,0.1) : choice.interactionActive ? Qt.rgba(1,1,1,0.055) : "transparent"
        }
        Text {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 24 - detail.width
            text: choice.label
            elide: Text.ElideRight
            color: choice.selected ? theme.gold : theme.ink
            font.family: theme.hud
            font.pixelSize: 14
            font.weight: Font.Medium
        }
        Text {
            id: detail
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            width: text ? parent.width * 0.52 : 0
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: choice.value
            color: theme.inkDim
            font.family: theme.hud
            font.pixelSize: 12
        }
    }
    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentHeight: rows.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: HouseScrollBar { flick: scroll; glassStyle: true }
        Column {
            id: rows
            x: 4
            width: scroll.width - 12
            spacing: 3
            Choice {
                visible: !!panel.page
                objectName: "playerOutputBack"
                label: qsTr("Back")
                value: panel.page === "rate" ? qsTr("Refresh rate") : panel.sections[panel.page] || ""
                onTriggered: panel.page = panel.page === "rate" ? "video" : ""
            }
            Repeater {
                id: choices
                model: Object.keys(panel.options)
                delegate: Choice {
                    required property string modelData
                    objectName: "playerOutput_" + panel.page + "_" + modelData
                    label: panel.options[modelData] || ""
                    value: panel.page ? "" : panel.values[modelData] || ""
                    selected: panel.page === "formats" ? panel.codecs.includes(modelData)
                            : !!panel.page && panel[panel.page] === modelData
                    enabled: !!panel.page || modelData !== "formats" || (panel.receiver && panel.sound === "off")
                    onTriggered: {
                        if (panel.page) panel.select(panel.page, modelData)
                        else panel.page = modelData
                    }
                }
            }
            Choice {
                objectName: "playerOutputRefresh"
                visible: panel.canMatch && panel.page === "video"
                label: qsTr("Refresh rate")
                value: panel.rates[panel.rate]
                onTriggered: panel.page = "rate"
            }
            Choice {
                objectName: "playerOutputEnable"
                visible: panel.page === "formats"
                enabled: panel.receiver && panel.sound === "off" && panel.codecs.length > 0
                label: panel.needsConfirmation ? qsTr("Enable passthrough") : qsTr("Disable passthrough")
                onTriggered: panel.select("formats", "enable")
            }
            component Readout: Text {
                visible: !panel.page && !!text
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: theme.inkDim
                font.family: theme.hud
                font.pixelSize: 12
            }
            Readout {
                objectName: "playerOutputStatus"
                visible: !panel.page || panel.page === "formats"
                topPadding: lineCount > 1 ? 0 : 6
                text: panel.page === "formats" ? qsTr("Choose only formats your receiver supports.")
                    : panel.sourceSummary ? qsTr("Output  %1").arg(panel.outputSummary()) : panel.outputSummary()
            }
            Readout {
                objectName: "playerOutputSource"
                text: panel.sourceSummary ? qsTr("Source  %1").arg(panel.sourceSummary) : ""
            }
            Readout {
                objectName: "playerOutputPlayback"
                text: panel.playbackSummary
            }
        }
    }
}
