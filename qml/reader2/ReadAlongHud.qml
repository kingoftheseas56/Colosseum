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
    required property bool transportVisible
    readonly property real transportHeight: transport.height
    property bool scrubbing: false
    onVisibleChanged: if (!visible) scrubbing = false
    implicitHeight: 52
    opacity: host.awake ? 1 : 0
    enabled: opacity > 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    component Sheet: Rectangle {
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
    Sheet {}
    MouseArea { anchors.fill: parent }
    component Button: Item {
        id: button
        required property string icon
        required property string label
        property string caption: ""
        signal pressed()
        width: hud.narrow ? Math.min(44, Math.floor(hud.width * .108)) : 40
        height: hud.narrow ? 44 : width
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: hit.containsMouse || hit.activeFocus ? Qt.alpha(hud.ink,.12) : "transparent"
        }
        App.PlayerIcon {
            anchors.fill: parent
            visible: button.icon !== "seekBack" && button.icon !== "seekForward" && !button.caption
            kind: button.icon
            ink: hud.ink
        }
        App.PlayerSeekIcon {
            anchors.fill: parent
            visible: button.icon === "seekBack" || button.icon === "seekForward"
            forward: button.icon === "seekForward"
            seconds: 15
            ink: hud.ink
        }
        Text { id: captionText; anchors.centerIn: parent; text: button.caption; color: hud.ink; font.bold: true; font.pixelSize: 13 }
        readonly property real captionWidth: captionText.implicitWidth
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
    Item {
        anchors.fill: parent
        anchors.leftMargin: hud.narrow ? 6 : 32
        anchors.rightMargin: anchors.leftMargin
        Button { id: exitButton; icon: "back"; label: qsTr("Exit Read Along"); onPressed: hud.host.backRequested() }
        Text {
            anchors.left: exitButton.right
            anchors.leftMargin: 6
            anchors.right: settings.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: hud.host.chapterLabel || hud.host.title || hud.host.audioTitle
            textFormat: Text.PlainText
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.1
            font.pixelSize: hud.narrow ? 12 : 14
            font.family: hud.glossy ? "Roboto" : "Georgia"
            color: hud.ink
            elide: Text.ElideRight
        }
        Row {
            id: settings
            anchors.right: parent.right
            height: parent.height
            spacing: hud.narrow ? 0 : 4
            Button { icon: "speed"; label: qsTr("Speed"); caption: (hud.audio?.speed || 1) + "×"; onPressed: hud.audio.cycleSpeed() }
            Button { id: fontButton; objectName: "readAlongFontButton"; icon: "type"; label: qsTr("Font"); onPressed: hud.settingsRequested("font", fontButton) }
            Button { id: paperButton; objectName: "readAlongPaperToggle"; icon: hud.host.stock.dark ? "moon" : "sun"; label: qsTr("Paper"); onPressed: hud.settingsRequested("paper", paperButton) }
            Button { id: motionButton; objectName: "readAlongMotionButton"; icon: "audioLines"; label: qsTr("Spoken word"); onPressed: hud.settingsRequested("motion", motionButton) }
            Button { objectName: "readAlongFullscreenButton"; visible: hud.host.desktopReader && !hud.narrow; icon: hud.host.shellWindowed ? "fullscreen" : "fullscreenExit"; label: qsTr("Fullscreen"); onPressed: hud.host.fullscreenRequested() }
        }
    }

    // Keep the centre of the WebView available for scrolling and double-tap seek.
    ReaderOverlay {
        id: transport
        objectName: "readAlongTransport"
        parent: hud.host
        anchors.bottom: parent.bottom
        width: parent.width
        height: 52 + (hud.scrubbing ? 40 : 0)
        opacity: hud.opacity
        visible: hud.transportVisible && hud.visible
        overlayActive: visible && hud.host.awake
        Sheet {}
        MouseArea { anchors.fill: parent }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            height: 52
            spacing: hud.narrow ? 6 : 12
            Button { icon: "seekBack"; label: qsTr("Back 15 seconds"); onPressed: clock.seekRelative(-15) }
            Button {
                objectName: "readAlongPlay"
                icon: hud.audio?.paused ? "play" : "pause"
                label: hud.audio?.paused ? qsTr("Play") : qsTr("Pause")
                onPressed: hud.audio.togglePlay()
            }
            Button { icon: "seekForward"; label: qsTr("Forward 15 seconds"); onPressed: clock.seekRelative(15) }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 16; color: hud.ink; opacity: .4 }
            Button {
                objectName: "readAlongTime"
                icon: ""
                width: Math.max(50, captionWidth + 12)
                caption: hud.host.seekNotice || rail.fmtTime(rail.shownPos)
                label: qsTr("Seek in chapter") + " " + caption
                onPressed: hud.scrubbing = !hud.scrubbing
            }
        }
        Item {
            visible: hud.scrubbing
            width: Math.min(640,parent.width-28)
            height: 40
            anchors.horizontalCenter: parent.horizontalCenter
            Text { id: elapsed; anchors.verticalCenter: parent.verticalCenter; color: hud.ink; font.pixelSize: 13; text: rail.fmtTime(rail.shownPos) }
            Text { id: remaining; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; color: hud.ink; font.pixelSize: 13; text: rail.fmtTime(clock.duration) }
            App.PlaybackSeekBar {
                id: rail
                objectName: "readAlongSeek"
                height: parent.height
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
        }
    }
}
