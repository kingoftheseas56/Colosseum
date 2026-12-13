import QtQuick
import ".."

// Vinyl attaches the video surface when it is ready. Back remains available while it loads.
FocusScope {
    id: root
    objectName: "universeTrailerLayer"
    property var session: null
    property string title: ""
    readonly property alias surface: surface
    readonly property bool showing: !!session && session.ephemeralTrailer && session.videoShown
    property bool controlsRevealed: true
    signal dismissed()

    function takeKeyboardFocus() { backAction.focusControl() }

    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) event.accepted = true
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
            event.accepted = true
            root.dismissed()
        }
    }

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    Item { id: surface; anchors.fill: parent }

    MouseArea { anchors.fill: parent }

    Text {
        anchors.centerIn: parent
        text: qsTr("Loading trailer…")
        visible: !root.showing || !root.session.loaded
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: theme.fontSize(15)
    }

    BackAction {
        id: backAction
        objectName: "universeTrailerBack"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: 16
        width: 44
        height: 44
        variant: "capsule"
        tip: qsTr("Close trailer")
        onTriggered: root.dismissed()
    }
}
