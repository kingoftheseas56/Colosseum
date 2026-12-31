import QtQuick
import ".." as App
import "Reader2Logic.js" as Logic

Item {
    id: hud
    objectName: "readAlongHud"
    required property Item host
    readonly property var audio: host.audioSession
    property bool singleRow: Qt.platform.os === "android" && host.height > host.width
    readonly property bool inlineActive: singleRow && (toolsOpen || scrubbing)
    readonly property bool interacting: rail.seeking || inlineActive
    readonly property bool narrow: singleRow || width < 840
    readonly property int touchTargetSize: 44
    readonly property real compactButtonWidth: Math.min(touchTargetSize, Math.floor(width * .13))
    // The six inline settings share the bottom row with Back and Reading tools.
    readonly property bool wrappedSettings: singleRow && width - 8 - 2 * compactButtonWidth < 6 * touchTargetSize
    property string section: ""
    function closeInline() {
        section = ""
        toolsOpen = false
        scrubbing = false
    }
    onSingleRowChanged: {
        closeInline()
        if (host) host.touchStyleOpen = false
    }
    onToolsOpenChanged: if (!toolsOpen) section = ""
    signal settingsRequested(string section, Item button)
    readonly property color ink: "#fff3d9"
    readonly property color accent: "#ebc071"
    property bool scrubbing: false
    property bool toolsOpen: false
    onVisibleChanged: if (!visible) { scrubbing = false; toolsOpen = false }
    onNarrowChanged: toolsOpen = false
    readonly property bool showingNotice: !!(host.seekNotice || host.narrationStatus) && !scrubbing && !toolsOpen
    implicitHeight: 54 + (singleRow ? (wrappedSettings && toolsOpen && !section ? touchTargetSize : 0)
                                   : scrubbing ? 40 : toolsOpen ? 48 : showingNotice ? 30 : 0)
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        z: 1
        visible: hud.showingNotice
        height: hud.singleRow ? 54 : 30
        width: parent.width - (hud.singleRow ? 104 : 16)
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        color: hud.ink
        text: hud.host.seekNotice || hud.host.narrationStatus
    }
    opacity: host.awake ? 1 : 0
    enabled: opacity > 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Rectangle { anchors.fill: parent; color: "#401d13" }
    Image {
        objectName: "readAlongLeather"
        anchors.fill: parent
        source: Qt.platform.os !== "windows" ? "qrc:/Reader4/leather.webp"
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
        readonly property real visualWidth: hud.singleRow && parent === settings
            ? Math.min(hud.touchTargetSize, Math.floor((hud.width - 8 - 2 * hud.compactButtonWidth) / 6))
            : hud.narrow ? hud.compactButtonWidth : 40
        width: hud.singleRow && parent === settings ? hud.touchTargetSize : visualWidth
        height: hud.narrow ? hud.touchTargetSize : width
        anchors.verticalCenter: parent === settings ? undefined : parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: hit.containsMouse || hit.activeFocus ? Qt.alpha(hud.ink,.12) : "transparent"
        }
        Loader {
            anchors.centerIn: parent
            width: hud.singleRow ? button.visualWidth : button.width
            height: button.height
            active: !!button.icon && !button.caption
            sourceComponent: App.PlayerIcon { kind: button.icon; ink: hud.ink }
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
        Button {
            id: exitButton
            objectName: "readAlongBack"
            icon: "back"
            label: hud.inlineActive ? qsTr("Back") : qsTr("Exit Read Along")
            onPressed: {
                if (hud.section) hud.section = ""
                else if (hud.inlineActive) hud.closeInline()
                else hud.host.backRequested()
            }
        }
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
            caption: hud.toolsOpen || hud.inlineActive ? "×" : "Aa"
            label: hud.inlineActive ? qsTr("Return to playback") : hud.toolsOpen ? qsTr("Close reading tools") : qsTr("Reading tools")
            onPressed: {
                hud.host.touchStyleOpen = false
                if (hud.inlineActive) { hud.closeInline(); return }
                hud.scrubbing = false
                hud.toolsOpen = !hud.toolsOpen
            }
        }
        Grid {
            id: settings
            visible: !hud.narrow || (hud.toolsOpen && !hud.section)
            columns: hud.wrappedSettings ? 3 : 7
            x: hud.narrow ? (parent.width - width) / 2 : parent.width - width
            y: hud.narrow && !hud.singleRow ? -48 + (48 - height) / 2 : 54 - height - (hud.narrow ? 5 : 7)
            columnSpacing: hud.narrow ? 0 : 4
            Button { objectName: "readAlongSpeed"; icon: "speed"; label: qsTr("Speed"); caption: (hud.audio?.speed || 1) + "×"; onPressed: hud.audio.cycleSpeed() }
            Button { id: fontButton; objectName: "readAlongFontButton"; icon: "type"; label: qsTr("Font"); onPressed: hud.settingsRequested("font", fontButton) }
            Button { id: paperButton; objectName: "readAlongPaperToggle"; icon: hud.host.stock.dark ? "moon" : "sun"; label: qsTr("Paper"); onPressed: hud.settingsRequested("paper", paperButton) }
            Button { id: motionButton; objectName: "readAlongMotionButton"; icon: "audioLines"; label: qsTr("Spoken word"); onPressed: hud.settingsRequested("motion", motionButton) }
            Button { objectName: "readAlongMinimize"; icon: "minimizeToBar"; label: qsTr("Minimize Read Along"); onPressed: hud.host.minimizeRequested() }
            Button { objectName: "readAlongFullscreenButton"; visible: hud.host.desktopReader && !hud.narrow; icon: hud.host.shellWindowed ? "fullscreen" : "fullscreenExit"; label: qsTr("Fullscreen"); onPressed: hud.host.fullscreenRequested() }
            Button { objectName: "readAlongClose"; icon: "cancel"; label: qsTr("Close Read Along"); onPressed: hud.host.closeRequested() }
        }
        Row {
            id: picker
            anchors.centerIn: parent
            height: parent.height
            visible: hud.singleRow && !!hud.section
            readonly property bool fontMode: hud.section === "font"
            readonly property bool paperMode: hud.section === "paper"
            readonly property var prefs: hud.host.narrationPage
            readonly property string key: fontMode ? "typeface" : paperMode ? "paper" : "motion"
            readonly property var choices: fontMode ? ["Georgia", "Literata"]
                                                  : paperMode ? Logic.readAlongPapers : Logic.motionEffects
            readonly property int current: Math.max(0, choices.indexOf(prefs[key]))
            function cycle(delta) {
                hud.host.readAlongOptionPicked(key, choices[(current + delta + choices.length) % choices.length])
            }
            Button { icon: "chevronLeft"; label: qsTr("Previous option"); onPressed: picker.cycle(-1) }
            Text {
                width: Math.max(0, Math.min(190, hud.width - 8 - (picker.fontMode ? 6 : 4) * tools.width))
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                color: hud.ink
                elide: Text.ElideRight
                font.pixelSize: 14
                text: picker.paperMode ? qsTr(Logic.readAlongPaperNames[picker.current]) : picker.choices[picker.current]
            }
            Button {
                objectName: "readAlongNextOption"
                icon: "chevronRight"; label: qsTr("Next option")
                onPressed: picker.cycle(1)
            }
            Repeater {
                model: picker.fontMode ? 2 : 0
                Button {
                    required property int index
                    icon: ""
                    caption: index ? "A+" : "A−"
                    label: index ? qsTr("Larger text") : qsTr("Smaller text")
                    enabled: index ? picker.prefs.size < 42 : picker.prefs.size > 16
                    opacity: enabled ? 1 : 0.45
                    onPressed: hud.host.readAlongOptionPicked("size", picker.prefs.size + (index ? 2 : -2))
                }
            }
        }
        Row {
            id: playback
            visible: !hud.inlineActive && !(hud.singleRow && hud.showingNotice)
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
        width: Math.min(640, parent.width - (hud.singleRow ? 108 : 28))
        height: hud.singleRow ? 54 : 40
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
