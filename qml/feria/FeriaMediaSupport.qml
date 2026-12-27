pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum

// An explicit, one-shot question to the current renderer. No media is
// requested or played and no capabilities are recorded in the profile.
ColumnLayout {
    id: support
    objectName: "feriaMediaSupport"
    required property var host
    property int ticket: 0
    property var results: []
    property var versions: ({})
    property string notice: ""
    readonly property var formats: [
        ["WebM · VP8", 'video/webm; codecs="vp8"'],
        ["WebM · VP9", 'video/webm; codecs="vp9"'],
        ["WebM · AV1", 'video/webm; codecs="av01.0.04M.08"'],
        ["MP4 · H.264", 'video/mp4; codecs="avc1.42E01E"'],
        ["MP4 · H.265", 'video/mp4; codecs="hvc1.1.6.L93.B0"'],
        ["M4A · AAC", 'audio/mp4; codecs="mp4a.40.2"'],
        ["WebM · Opus", 'audio/webm; codecs="opus"'],
        ["Ogg · Vorbis", 'audio/ogg; codecs="vorbis"'],
        ["MP3", "audio/mpeg"],
        ["FLAC", "audio/flac"]
    ]
    spacing: 8
    Colosseum.Theme { id: theme }
    Timer {
        id: watchdog
        interval: 7000
        onTriggered: support.unavailable()
    }
    function unavailable() {
        ++ticket
        watchdog.stop()
        notice = "Open a loaded page with JavaScript enabled and try again."
    }
    function measure() {
        const token = ++ticket
        const deck = host.deck
        const id = deck?.activeEntry?.sessionId
        const page = id ? host.pageFor(id) : null
        versions = deck?.policy?.engineVersions() || ({})
        if (!page) { unavailable(); return }
        const document = page.javascriptEpoch
        const types = formats.map(f => f[1])
        const script = "(() => { const v = document.createElement('video');" +
            "return " + JSON.stringify(types) + ".map(mime => [" +
            "v.canPlayType(mime), window.MediaSource?.isTypeSupported?.(mime) ?? null]) })()"
        notice = "Checking this browser…"
        watchdog.restart()
        if (!page.evaluateJavaScript(script, function(rows) {
            if (!support || token !== support.ticket || !support.visible) return
            if (!page || page.javascriptEpoch !== document || support.host.pageFor(id) !== page
                    || !rows || rows.length !== support.formats.length) {
                support.unavailable()
                return
            }
            watchdog.stop()
            support.notice = ""
            support.results = rows
        }, WebEngineScript.ApplicationWorld)) unavailable()
    }
    onVisibleChanged: {
        if (visible) measure()
        else {
            ++ticket
            watchdog.stop()
            results = []
            versions = ({})
            notice = ""
        }
    }

    component LabelText: Text {
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    LabelText {
        Layout.fillWidth: true
        text: "Qt WebEngine " + (support.versions.webEngine || "—") +
              "   ·   Chromium " + (support.versions.chromium || "—")
        color: theme.inkDim
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.rightMargin: 14
        LabelText { Layout.fillWidth: true; text: "Format"; font.weight: Font.DemiBold }
        LabelText { Layout.preferredWidth: 74; text: "Playback"; font.weight: Font.DemiBold }
        LabelText { Layout.preferredWidth: 82; text: "Streaming"; font.weight: Font.DemiBold }
    }
    ListView {
        id: list
        objectName: "feriaMediaFormats"
        Layout.fillHeight: true
        Layout.fillWidth: true
        activeFocusOnTab: true
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: support.results
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
        delegate: Rectangle {
            id: row
            required property int index
            required property var modelData
            width: list.width - 14
            height: 30
            radius: 5
            color: ListView.isCurrentItem && list.activeFocus ? theme.glassHi
                : index % 2 ? theme.glassTint : "transparent"
            RowLayout {
                anchors.fill: parent
                LabelText { Layout.fillWidth: true; text: support.formats[row.index][0] }
                LabelText {
                    objectName: "feriaMediaPlayback_" + row.index
                    Layout.preferredWidth: 74
                    text: row.modelData[0] === "probably" ? "Likely" : row.modelData[0] === "maybe" ? "Maybe" : "No"
                    color: row.modelData[0] ? theme.ink : theme.inkDim
                }
                LabelText {
                    objectName: "feriaMediaStreaming_" + row.index
                    Layout.preferredWidth: 82
                    text: row.modelData[1] === true ? "Likely" : row.modelData[1] === false ? "No" : "—"
                    color: row.modelData[1] ? theme.ink : theme.inkDim
                }
            }
        }
        LabelText {
            anchors.centerIn: parent
            width: parent.width - 24
            elide: Text.ElideNone
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: support.notice
            Accessible.role: Accessible.StatusBar
        }
    }
    LabelText {
        Layout.fillWidth: true
        color: theme.inkDim
        elide: Text.ElideNone
        wrapMode: Text.Wrap
        text: "Estimates for sample codecs. Streaming uses the Media Source API. Actual playback depends on the file, site and any content protection."
    }
}
