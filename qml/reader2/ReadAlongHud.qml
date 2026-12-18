import QtQuick
import ".." as App

Item {
    id: hud
    objectName: "readAlongHud"
    required property Item host
    readonly property var audio: host.audioSession
    readonly property bool interacting: rail.seeking
    readonly property bool narrow: width < 620
    signal settingsRequested(string section, Item button)
    implicitHeight: host.desktopReader ? 104 : 106
    opacity: host.awake ? 1 : 0
    enabled: opacity > 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: -44
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: .34; color: "#dc000000" }
            GradientStop { position: 1; color: "#fa000000" }
        }
    }
    MouseArea { anchors.fill: parent }
    component Button: Item {
        id: button
        required property string icon
        required property string label
        property bool hero: false
        property string caption: ""
        signal pressed()
        width: hero ? 48 : hud.host.desktopReader ? 38 : 42
        height: width
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: button.hero ? "#ffc957" : hit.containsMouse || hit.activeFocus ? "#33ffffff" : "transparent"
        }
        App.PlayerIcon {
            anchors.fill: parent
            visible: button.icon !== "seekBack" && button.icon !== "seekForward" && !button.caption
            kind: button.icon
            ink: button.hero ? "#141414" : "white"
        }
        App.PlayerSeekIcon {
            anchors.fill: parent
            visible: button.icon === "seekBack" || button.icon === "seekForward"
            forward: button.icon === "seekForward"
            seconds: 15
        }
        Text { anchors.centerIn: parent; text: button.caption; color: "white"; font.pixelSize: 13 }
        ReaderKeyboardArea {
            id: hit
            anchors.fill: parent
            hoverEnabled: true
            keyboardLabel: button.label
            cursorShape: Qt.PointingHandCursor
            onClicked: button.pressed()
        }
    }
    // Theatre's seek bar speaks seconds. The reader commits one chapter-relative seek on release.
    QtObject {
        id: clock
        readonly property real duration: hud.audio?.chapterDuration || 0
        readonly property real position: hud.audio?.chapterPosition || 0
        readonly property int bufferedSeconds: -1
        readonly property var chapters: []
        function seekExact(seconds) {
            if (rail.cancelled) { rail.cancelled = false; return }
            if (duration > 0 && (!rail.seeking || rail.origin === hud.audio.chapterIndex))
                hud.host.audioScrubCommitted(seconds / duration)
        }
        function seekRelative(delta) { hud.audio.skipBook(delta) }
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.top
        anchors.bottomMargin: hud.host.readAlongFollowDetached ? 54 : 6
        visible: !!text
        text: hud.host.seekNotice
        color: "white"
        padding: 8
        Rectangle { anchors.fill: parent; color: "#ed171719"; radius: 8; z: -1 }
    }
    Item {
        anchors.fill: parent
        anchors.leftMargin: Math.min(60, hud.width * .045)
        anchors.rightMargin: Math.min(60, hud.width * .045)
        Text { id: elapsed; y: 12; color: "white"; font.pixelSize: 13; text: rail.fmtTime(rail.shownPos) }
        App.PlaybackSeekBar {
            id: rail
            objectName: "readAlongSeek"
            y: hud.host.desktopReader ? 9 : 1
            height: hud.host.desktopReader ? implicitHeight : 38
            anchors.left: elapsed.right
            anchors.right: remaining.left
            anchors.margins: 14
            session: clock
            Keys.onEscapePressed: if (seeking) { cancelled = true; seeking = false }
            property bool cancelled: false
            property int origin: -1
            onSeekingChanged: if (seeking) { cancelled = false; origin = hud.audio.chapterIndex }
        }
        Text { id: remaining; anchors.right: parent.right; y: 12; color: "white"; font.pixelSize: 13; text: rail.fmtTime(clock.duration) }
        Item {
            y: 40; height: 52; width: parent.width
            Button { id: exitButton; icon: "back"; label: qsTr("Exit Read Along"); onPressed: hud.host.backRequested() }
            Image {
                id: cover
                visible: !hud.narrow
                anchors.left: exitButton.right; anchors.leftMargin: 6
                width: 38; height: 52
                source: hud.host.audioCover
                fillMode: Image.PreserveAspectFit
            }
            Column {
                visible: !hud.narrow
                anchors.left: cover.right; anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, centre.x - x - 12)
                spacing: 3
                Text { width: parent.width; text: hud.host.title || hud.host.audioTitle; color: "white"; font.bold: true; elide: Text.ElideRight }
                Text { width: parent.width; text: hud.host.chapterLabel; color: "#bbbcc1"; elide: Text.ElideRight }
            }
            Row {
                id: centre
                anchors.centerIn: parent
                height: 52; spacing: hud.narrow ? 0 : 12
                Button { icon: "seekBack"; label: qsTr("Back 15 seconds"); onPressed: clock.seekRelative(-15) }
                Button {
                    hero: true
                    icon: hud.audio?.paused ? "play" : "pause"
                    label: hud.audio?.paused ? qsTr("Play") : qsTr("Pause")
                    onPressed: hud.audio.togglePlay()
                }
                Button { icon: "seekForward"; label: qsTr("Forward 15 seconds"); onPressed: clock.seekRelative(15) }
            }
            Row {
                anchors.right: parent.right
                height: 52; spacing: hud.narrow ? 0 : 8
                Button { visible: hud.width >= (hud.host.desktopReader ? 430 : 344); icon: "speed"; label: qsTr("Speed"); caption: (hud.audio?.speed || 1) + "×"; onPressed: hud.audio.cycleSpeed() }
                // Phone widths keep the one combined sheet; wider screens split it into
                // a paper toggle and two small pop-ups (Hemanth, 2026-12-18).
                Button { visible: hud.narrow; objectName: "readAlongSettingsButton"; icon: "fit"; label: qsTr("Read Along settings"); onPressed: hud.settingsRequested("all", null) }
                Button {
                    readonly property bool day: hud.host.narrationPage.paper === "white"
                    visible: !hud.narrow
                    objectName: "readAlongPaperToggle"
                    icon: day ? "moon" : "sun"
                    label: day ? qsTr("Night paper") : qsTr("Day paper")
                    onPressed: hud.host.readAlongOptionPicked("paper", day ? "black" : "white")
                }
                Button { id: fontButton; visible: !hud.narrow; objectName: "readAlongFontButton"; icon: "type"; label: qsTr("Font"); onPressed: hud.settingsRequested("font", fontButton) }
                Button { id: motionButton; visible: !hud.narrow; objectName: "readAlongMotionButton"; icon: "audioLines"; label: qsTr("Spoken word"); onPressed: hud.settingsRequested("motion", motionButton) }
                Button { objectName: "readAlongFullscreenButton"; visible: hud.host.desktopReader && hud.width >= 360; icon: hud.host.shellWindowed ? "fullscreen" : "fullscreenExit"; label: qsTr("Fullscreen"); onPressed: hud.host.fullscreenRequested() }
            }
        }
    }
}
