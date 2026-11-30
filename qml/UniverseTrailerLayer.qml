pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

// A Universe trailer or OP/ED clip, full screen over the Universe page. The video is Vinyl's
// yt-dlp player: Vinyl draws it into `surface` here instead of its Song page, so the app never
// switches to Vinyl. Back or Esc closes it and the Universe is exactly where it was
// (Hemanth 2026-11-30: "you click the trailer and you see the trailer, and when you click back,
// you should be in universe").
FocusScope {
    id: root
    objectName: "universeTrailerLayer"

    property var session: null
    property string title: ""
    readonly property alias surface: surface
    readonly property bool showing: !!session && session.videoShown
    signal dismissed()

    // when the clip ends or cannot be played, go back to the Universe on our own
    property bool started: false
    onShowingChanged: {
        if (showing) started = true
        else if (started && session && !session.videoBusy) dismissed()
    }
    Connections {
        target: root.session
        function onVideoErrorChanged() { if (root.session.videoError) root.dismissed() }
    }

    function takeKeyboardFocus() { backAction.forceActiveFocus(Qt.TabFocusReason) }

    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) event.accepted = true
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
            event.accepted = true
            root.dismissed()
        } else if (event.key === Qt.Key_Space && root.session) {
            event.accepted = true
            root.session.togglePause()
        }
    }

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        // swallow every click so nothing underneath reacts; a click on the picture pauses
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: if (root.session && root.showing) root.session.togglePause()
            onWheel: wheel => wheel.accepted = true
        }
    }

    Item {
        id: surface
        objectName: "universeTrailerSurface"
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height * 16 / 9)
        height: width * 9 / 16
    }

    BusyIndicator {
        anchors.centerIn: parent
        width: 40; height: 40
        running: visible
        visible: !root.showing
        palette.dark: "#ffffff"
    }

    Rectangle {
        width: parent.width
        height: 96
        gradient: Gradient {
            GradientStop { position: 0; color: "#b0000000" }
            GradientStop { position: 1; color: "transparent" }
        }
    }

    Row {
        x: 54
        y: 23
        spacing: 22

        KeyboardAction {
            id: backAction
            objectName: "universeTrailerBack"
            width: backLabel.implicitWidth + 39
            height: 44
            accessibleName: qsTr("Close trailer")
            onTriggered: root.dismissed()

            Image {
                x: 2
                anchors.verticalCenter: parent.verticalCenter
                width: 20; height: 20
                source: "../assets/icons/lucide/chevron-left.svg"
            }
            Text {
                id: backLabel
                x: 31
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Back")
                color: backAction.interactionActive ? theme.gold : theme.ink
                font.family: theme.ui
                font.weight: Font.DemiBold
                font.pixelSize: 15
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width - 54 - backAction.width - 22 - 54)
            text: root.title
            elide: Text.ElideRight
            color: theme.ink
            opacity: 0.8
            font.family: theme.ui
            font.pixelSize: 15
        }
    }
}
