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
    property string device: ""
    property var codecs: []
    property bool armed: false
    property bool started: false
    readonly property var status: player ? player.outputStatus || {} : {}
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
        settings.outputPreferencesJson = JSON.stringify({video, device, codecs})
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
    function outputSummary() {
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
    readonly property var options: page === "video" ? videoLabels : page === "sound" ? sounds
        : page === "device" ? Object.assign({"": qsTr("Player default")}, devices)
        : page === "formats" ? formats : sections
    readonly property var values: ({"video": /^(rejected|restore-failed|renderer-unsupported)/.test(status.videoDecision)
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
                value: panel.sections[panel.page] || ""
                onTriggered: panel.page = ""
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
                objectName: "playerOutputEnable"
                visible: panel.page === "formats"
                enabled: panel.receiver && panel.sound === "off" && panel.codecs.length > 0
                label: panel.needsConfirmation ? qsTr("Enable passthrough") : qsTr("Disable passthrough")
                onTriggered: panel.select("formats", "enable")
            }
            Text {
                objectName: "playerOutputStatus"
                visible: !panel.page || panel.page === "formats"
                width: parent.width
                topPadding: lineCount > 1 ? 0 : 6
                horizontalAlignment: Text.AlignHCenter
                text: panel.page === "formats" ? qsTr("Choose only formats your receiver supports.") : panel.outputSummary()
                wrapMode: Text.WordWrap
                color: theme.inkDim
                font.family: theme.hud
                font.pixelSize: 12
            }
        }
    }
}
