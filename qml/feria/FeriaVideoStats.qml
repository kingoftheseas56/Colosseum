import QtQuick
import ".." as Colosseum
import "FeriaVideoStats.js" as VideoStats

Item {
    id: root
    required property var view
    property var sample: null
    property bool pending: false
    property string runId: newRunId()

    function newRunId() {
        return Date.now() + "-" + Math.random()
    }

    function reset() {
        runId = newRunId()
        sample = null
        pending = false
    }

    function poll() {
        // Never leave a stale panel up during a stalled renderer callback.
        if (pending) {
            sample = null
            return
        }
        pending = view.sampleVideoStats(VideoStats.read(runId), runId)
        if (!pending) sample = null
    }

    function receive(run, result) {
        if (run !== runId) return
        pending = false
        sample = result && result.intrinsicWidth > 0 ? result : null
    }

    Connections {
        target: root.view
        function onUrlChanged() { root.reset() }
        function onFullScreenActiveChanged() { root.reset() }
    }
    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.poll()
    }

    Colosseum.Theme { id: theme }
    Rectangle {
        id: panel
        objectName: "feriaVideoStatsPanel"
        readonly property real zoom: root.view.zoomFactor
        visible: root.sample !== null && x + width + 8 <= Math.min(root.width, root.sample.right * zoom)
            && y + height + 8 <= Math.min(root.height, root.sample.bottom * zoom)
        x: root.sample ? root.sample.left * zoom + 8 : 0
        y: root.sample ? root.sample.top * zoom + 8 : 0
        width: statsText.implicitWidth + 20
        height: statsText.implicitHeight + 16
        color: "#e60d0f15"
        border.color: "#4cffffff"
        radius: 8

        Text {
            id: statsText
            objectName: "feriaVideoStatsText"
            anchors.centerIn: parent
            color: "#f2f3f7"
            font.family: theme.ui
            font.pixelSize: 13
            lineHeight: 1.15
            textFormat: Text.PlainText
            text: {
                const s = root.sample
                if (!s) return ""
                const unavailable = qsTr("Unavailable")
                return [
                    qsTr("Stats for Nerds"),
                    qsTr("Intrinsic video   %1 × %2 CSS px").arg(s.intrinsicWidth).arg(s.intrinsicHeight),
                    qsTr("Display box   %1 × %2 CSS px").arg(s.displayWidth).arg(s.displayHeight),
                    qsTr("Measured FPS   %1").arg(Number.isFinite(s.fps) ? s.fps.toFixed(1) : unavailable),
                    qsTr("Dropped frames   %1").arg(Number.isFinite(s.dropped) && Number.isFinite(s.total)
                        ? qsTr("%1 / %2").arg(s.dropped).arg(s.total) : unavailable),
                    qsTr("Est. video bitrate   %1").arg(Number.isFinite(s.bitrate)
                        ? qsTr("%1 Mbps").arg((s.bitrate / 1000000).toFixed(2)) : unavailable)
                ].join("\n")
            }
            Accessible.role: Accessible.StaticText
        }
    }
}
