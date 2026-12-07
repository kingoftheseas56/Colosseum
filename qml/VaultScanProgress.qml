import QtQuick
import QtQuick.Controls.Basic

ProgressBar {
    id: progress
    padding: 0
    implicitHeight: 6
    indeterminate: true
    property color accent: theme.gold
    property bool reducedMotion: false

    Theme { id: theme }

    background: Rectangle {
        radius: height / 2
        color: Qt.rgba(theme.ink.r, theme.ink.g, theme.ink.b, 0.15)
    }
    contentItem: Item {
        id: track
        clip: true
        Rectangle {
            id: segment
            width: progress.indeterminate ? Math.max(8, track.width * 0.35) : track.width * progress.position
            height: track.height
            radius: height / 2
            color: progress.accent
            x: progress.indeterminate ? (progress.reducedMotion ? (track.width - width) / 2 : -width) : 0
            NumberAnimation on x {
                running: progress.visible && progress.indeterminate && !progress.reducedMotion
                from: -segment.width
                to: track.width
                duration: 1500
                loops: Animation.Infinite
                easing.type: Easing.InOutSine
            }
        }
    }
}
