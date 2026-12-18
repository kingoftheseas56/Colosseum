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
    readonly property color ink: "#fff3d9"
    readonly property color accent: "#ebc071"
    property bool scrubbing: false
    property bool toolsOpen: false
    onVisibleChanged: if (!visible) { scrubbing = false; toolsOpen = false }
    onNarrowChanged: toolsOpen = false
    readonly property bool showingNotice: !!host.seekNotice && !scrubbing && !toolsOpen
    implicitHeight: 54 + (scrubbing ? 40 : toolsOpen ? 48 : showingNotice ? 30 : 0)
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: hud.showingNotice
        height: 30
        width: parent.width - 16
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        color: hud.ink
        text: hud.host.seekNotice
    }
    opacity: host.awake ? 1 : 0
    enabled: opacity > 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Rectangle { anchors.fill: parent; color: "#401d13" }
    Image {
        objectName: "readAlongLeather"
        anchors.fill: parent
        source: Qt.platform.os === "android" ? "qrc:/Reader4/leather.webp"
                : Qt.resolvedUrl("../../assets/universes/hall/sherlock-holmes/leather.webp")
        sourceClipRect: Qt.rect(292,38,624,154)
        fillMode: Image.Tile
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#4c713319" }
            GradientStop { position: .36; color: "#5934110b" }
            GradientStop { position: 1; color: "#8a170905" }
        }
    }
    Rectangle { width: parent.width; height: 1; color: hud.accent; opacity: .65 }
    MouseArea { anchors.fill: parent }
    component Button: Item {
        id: button
        required property string icon
        required property string label
        property string caption: ""
        signal pressed()
        width: hud.narrow ? Math.min(44, Math.floor(hud.width * .13)) : 40
        height: hud.narrow ? 44 : width
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: hit.containsMouse || hit.activeFocus ? Qt.alpha(hud.ink,.12) : "transparent"
        }
        App.PlayerIcon {
            anchors.fill: parent
            visible: !button.caption
            kind: button.icon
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
        anchors.bottom: parent.bottom
        height: 54
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: hud.narrow ? 4 : 16
        anchors.rightMargin: anchors.leftMargin
        Button { id: exitButton; icon: "back"; label: qsTr("Exit Read Along"); onPressed: hud.host.backRequested() }
        Text {
            anchors.left: exitButton.right
            anchors.leftMargin: 6
            visible: !hud.narrow
            anchors.right: playback.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: hud.host.chapterLabel || hud.host.title || hud.host.audioTitle
            textFormat: Text.PlainText
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.1
            font.pixelSize: hud.narrow ? 12 : 14
            font.family: "Georgia"
            color: hud.ink
            elide: Text.ElideRight
        }
        Button {
            id: tools
            objectName: "readAlongTools"
            anchors.right: parent.right
            visible: hud.narrow
            icon: "type"
            caption: hud.toolsOpen ? "×" : "Aa"
            label: hud.toolsOpen ? qsTr("Close reading tools") : qsTr("Reading tools")
            onPressed: {
                hud.host.touchStyleOpen = false
                hud.scrubbing = false
                hud.toolsOpen = !hud.toolsOpen
            }
        }
        Row {
            id: settings
            visible: !hud.narrow || hud.toolsOpen
            x: hud.narrow ? (parent.width - width) / 2 : parent.width - width
            y: hud.narrow ? -48 : 0
            height: hud.narrow ? 48 : 54
            spacing: hud.narrow ? 0 : 4
            Button { icon: "speed"; label: qsTr("Speed"); caption: (hud.audio?.speed || 1) + "×"; onPressed: hud.audio.cycleSpeed() }
            Button { id: fontButton; objectName: "readAlongFontButton"; icon: "type"; label: qsTr("Font"); onPressed: hud.settingsRequested("font", fontButton) }
            Button { id: paperButton; objectName: "readAlongPaperToggle"; icon: hud.host.stock.dark ? "moon" : "sun"; label: qsTr("Paper"); onPressed: hud.settingsRequested("paper", paperButton) }
            Button { id: motionButton; objectName: "readAlongMotionButton"; icon: "audioLines"; label: qsTr("Spoken word"); onPressed: hud.settingsRequested("motion", motionButton) }
            Button { objectName: "readAlongFullscreenButton"; visible: hud.host.desktopReader && !hud.narrow; icon: hud.host.shellWindowed ? "fullscreen" : "fullscreenExit"; label: qsTr("Fullscreen"); onPressed: hud.host.fullscreenRequested() }
        }
        Row {
            id: playback
            anchors.horizontalCenter: parent.horizontalCenter
            height: 54
            spacing: hud.narrow ? 2 : 10
            Button { objectName: "readAlongBack15"; icon: ""; caption: "−15s"; label: qsTr("Back 15 seconds"); onPressed: clock.seekRelative(-15) }
            Button {
                objectName: "readAlongPlay"
                icon: hud.audio?.paused ? "play" : "pause"
                label: hud.audio?.paused ? qsTr("Play") : qsTr("Pause")
                onPressed: hud.audio.togglePlay()
            }
            Button { objectName: "readAlongForward15"; icon: ""; caption: "+15s"; label: qsTr("Forward 15 seconds"); onPressed: clock.seekRelative(15) }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 16; color: hud.ink; opacity: .4 }
            Button {
                objectName: "readAlongTime"
                icon: ""
                width: Math.max(50, captionWidth + 12)
                caption: rail.fmtTime(rail.shownPos)
                label: qsTr("Seek in chapter") + " " + caption
                onPressed: {
                    hud.host.touchStyleOpen = false
                    hud.toolsOpen = false
                    hud.scrubbing = !hud.scrubbing
                }
            }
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
