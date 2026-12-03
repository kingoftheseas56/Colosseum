import QtQuick

Rectangle {
    id: surface

    required property string message
    property real viewportTop: 0
    property bool failed: false
    property bool reducedMotion: false
    color: "#16120f"

    Theme { id: theme }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(240, parent.width * 0.7)
        y: Math.max(0, Math.min(surface.height - height, surface.viewportTop + 28))
        spacing: 11

        Text {
            width: parent.width
            text: surface.message
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 15
        }

        VaultScanProgress {
            objectName: "universeWidgetLoadingBar"
            width: parent.width
            visible: !surface.failed && !surface.reducedMotion
            Accessible.name: surface.message
        }
    }
}
