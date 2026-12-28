pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: timeline
    required property var sample
    required property QtObject colors
    property string namePrefix: "feriaMedia"
    property string nameSuffix: ""
    readonly property bool live: !!sample?.live
    readonly property bool seekFocused: seek.activeFocus
    signal command(string action, real value)
    spacing: 10

    component TimeLabel: Text {
        font.family: timeline.colors.ui
        font.pixelSize: 13
        color: timeline.colors.inkDim
        textFormat: Text.PlainText
    }
    TimeLabel {
        visible: !timeline.live || seek.enabled
        text: timeline.live ? "−" + seek.behindLive : seek.fmtTime(seek.shownPos)
        color: timeline.colors.ink
    }
    Colosseum.PlaybackSeekBar {
        id: seek
        objectName: timeline.namePrefix + "Seek" + timeline.nameSuffix
        Layout.fillWidth: true
        enabled: !!timeline.sample?.seekable
        // Hold the time axis while dragging, even if a live window slides.
        property real dragStart: 0
        property real dragDuration: 0
        readonly property string behindLive: fmtTime(Math.max(0, dur - shownPos))
        onSeekingChanged: if (seeking) {
            dragStart = timeline.sample.windowStart
            dragDuration = timeline.sample.duration
        }
        onEnabledChanged: if (!enabled) seeking = false
        Accessible.name: timeline.live ? "Seek live stream" : "Seek"
        Accessible.description: timeline.live && enabled
            ? behindLive + " behind live. " + fmtTime(dur) + " available." : ""
        Accessible.onIncreaseAction: if (seek.enabled) seek.session.seekRelative(10)
        Accessible.onDecreaseAction: if (seek.enabled) seek.session.seekRelative(-10)
        session: QtObject {
            readonly property real duration: seek.seeking ? seek.dragDuration : timeline.sample?.duration ?? 0
            readonly property real position: timeline.sample?.position ?? 0
            readonly property real bufferedSeconds: timeline.sample?.buffered ?? -1
            readonly property var chapters: []
            function seekExact(seconds) {
                if (!seek.enabled) return
                if (timeline.live && seconds >= duration) timeline.command("live", 0)
                else timeline.command("seek", (seek.seeking ? seek.dragStart : timeline.sample.windowStart) + seconds)
            }
            function seekRelative(delta) { timeline.command("skip", delta) }
        }
    }
    TimeLabel {
        visible: !timeline.live || !seek.enabled
        text: timeline.live ? "Live" : seek.fmtTime(seek.dur)
    }
    AccountUi.AccountButton {
        objectName: timeline.namePrefix + "Live" + timeline.nameSuffix
        visible: timeline.live && seek.enabled
        text: "Live"
        variant: "tab"
        implicitWidth: Math.max(46, contentItem.implicitWidth + 18)
        implicitHeight: 34
        Accessible.name: "Jump to live"
        onClicked: timeline.command("live", 0)
    }
}
