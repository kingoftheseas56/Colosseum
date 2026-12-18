import QtQuick
import ".." as App

Item {
    id: hud
    objectName: "readAlongHud"
    required property Item host
    readonly property var audio: host.audioSession
    readonly property bool interacting: rail.seeking
    readonly property bool narrow: width < 680
    signal settingsRequested(string section, Item button)
    readonly property color ink: host.stock.fg
    readonly property color accent: host.stock.accent
    readonly property bool parchment: host.narrationPage.paper === "parchment"
    readonly property bool glossy: host.narrationPage.paper === "glossy"
    implicitHeight: 96
    opacity: host.awake ? 1 : 0
    enabled: opacity > 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Rectangle {
        anchors.fill: parent
        color: hud.host.stock.bg
        Image {
            anchors.fill: parent
            source: !hud.parchment ? "" : Qt.platform.os === "android"
                    ? "assets:/reader2/parchment.jpg" : Qt.resolvedUrl("../../resources/reader2/parchment.jpg")
            fillMode: Image.Tile
        }
        Rectangle {
            anchors.fill: parent
            visible: hud.glossy || hud.parchment
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: hud.parchment ? "#42653916" : "#248392ae" }
                GradientStop { position: .016; color: "transparent" }
                GradientStop { position: .31; color: hud.glossy ? "#b0ffffff" : "transparent" }
                GradientStop { position: .984; color: "transparent" }
                GradientStop { position: 1; color: hud.parchment ? "#42653916" : "#228392ae" }
            }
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
        width: hud.narrow ? Math.min(44, Math.floor(hud.width * .108)) : hero ? 46 : 38
        height: hud.narrow ? 44 : width
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            anchors.margins: button.hero ? 2 : 0
            color: button.hero ? hud.accent : hit.containsMouse || hit.activeFocus ? Qt.alpha(hud.ink,.12) : "transparent"
        }
        App.PlayerIcon {
            anchors.fill: parent
            visible: button.icon !== "seekBack" && button.icon !== "seekForward" && !button.caption
            kind: button.icon
            ink: button.hero ? hud.host.stock.bg : hud.ink
        }
        App.PlayerSeekIcon {
            anchors.fill: parent
            visible: button.icon === "seekBack" || button.icon === "seekForward"
            forward: button.icon === "seekForward"
            seconds: 15
            ink: hud.ink
        }
        Text { anchors.centerIn: parent; text: button.caption; color: hud.ink; font.bold: true; font.pixelSize: 13 }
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
        anchors.top: parent.bottom
        anchors.topMargin: 6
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
        Text { id: elapsed; y: 64; color: hud.ink; font.bold: true; font.pixelSize: 13; text: rail.fmtTime(rail.shownPos) }
        App.PlaybackSeekBar {
            id: rail
            objectName: "readAlongSeek"
            y: 53
            height: 38
            theme: QtObject {
                readonly property color gold: hud.accent
                readonly property color ink: "white"
            }
            trackInk: hud.ink
            anchors.left: elapsed.right
            anchors.right: remaining.left
            anchors.margins: 14
            session: clock
            Keys.onEscapePressed: if (seeking) { cancelled = true; seeking = false }
            property bool cancelled: false
            property int origin: -1
            onSeekingChanged: if (seeking) { cancelled = false; origin = hud.audio.chapterIndex }
        }
        Text { id: remaining; anchors.right: parent.right; y: 64; color: hud.ink; font.bold: true; font.pixelSize: 13; text: rail.fmtTime(clock.duration) }
        Item {
            y: 4; height: 52; width: parent.width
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
                Text { width: parent.width; text: hud.host.title || hud.host.audioTitle; color: hud.ink; font.family: hud.glossy ? "Roboto" : "Georgia"; font.bold: true; elide: Text.ElideRight }
                Text { width: parent.width; text: hud.host.chapterLabel; color: hud.ink; opacity: .8; elide: Text.ElideRight }
            }
            Row {
                id: centre
                x: hud.narrow ? exitButton.width : Math.round((parent.width-width)/2)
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
                Button { icon: "speed"; label: qsTr("Speed"); caption: (hud.audio?.speed || 1) + "×"; onPressed: hud.audio.cycleSpeed() }
                Button {
                    id: paperButton
                    objectName: "readAlongPaperToggle"
                    icon: hud.host.stock.dark ? "moon" : "sun"
                    label: qsTr("Paper")
                    onPressed: hud.settingsRequested("paper", paperButton)
                }
                Button { id: fontButton; objectName: "readAlongFontButton"; icon: "type"; label: qsTr("Font"); onPressed: hud.settingsRequested("font", fontButton) }
                Button { id: motionButton; objectName: "readAlongMotionButton"; icon: "audioLines"; label: qsTr("Spoken word"); onPressed: hud.settingsRequested("motion", motionButton) }
                Button { objectName: "readAlongFullscreenButton"; visible: hud.host.desktopReader && !hud.narrow; icon: hud.host.shellWindowed ? "fullscreen" : "fullscreenExit"; label: qsTr("Fullscreen"); onPressed: hud.host.fullscreenRequested() }
            }
        }
    }
}
