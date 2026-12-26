pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: bar
    objectName: "feriaReadAloud"
    required property var page
    required property TextEdit articleItem
    required property bool live
    property var speaker: null
    property bool showing: false
    readonly property bool active: !!speaker && speaker.active
    readonly property bool paused: active && speaker.paused
    readonly property bool supported: !!speaker && speaker.voices.length > 0
    property int speed: 0
    property string problem: ""
    signal reveal(int offset)
    visible: showing
    spacing: 6
    Colosseum.Theme { id: theme }

    function show() {
        if (!live || showing) return
        speaker = FeriaBrowserPolicy.createReaderVoice(page)
        problem = supported ? "" : "No local Windows voice is available."
        showing = true
        if (supported) {
            voicePicker.currentIndex = 0
            play.forceActiveFocus()
        }
    }
    function release() {
        showing = false
        if (speaker) speaker.discard()
        speaker = null
        speed = 0
        problem = ""
    }
    onLiveChanged: if (!live && showing) release()
    onActiveChanged: if (!active) articleItem.deselect()
    function toggle() {
        if (!live || !supported) return
        if (active) {
            speaker.togglePause()
            return
        }
        problem = ""
        const selected = articleItem.selectionStart !== articleItem.selectionEnd
        speaker.start(articleItem.text, selected ? articleItem.selectionStart : 0,
                      selected ? articleItem.selectionEnd : articleItem.text.length,
                      voicePicker.currentIndex, speed)
    }
    function adjust(delta) {
        speed = Math.max(-6, Math.min(6, speed + delta))
        if (speaker) speaker.setRate(speed)
    }
    Connections {
        target: bar.speaker
        function onFailed() { bar.problem = "Couldn’t play this voice. Check the audio device or choose another voice." }
        function onHighlight(from, to) {
            if (!bar.active || !bar.live) return
            bar.articleItem.select(from, to)
            bar.reveal(from)
        }
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(36, contentItem.implicitWidth + 18)
        implicitHeight: 36
        variant: "tab"
        visible: bar.supported
    }
    component Caption: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        visible: bar.supported
    }
    FeriaPageToolButton {
        objectName: "feriaSpeechPrevious"
        visible: bar.supported
        iconSource: "../../assets/icons/lucide/chevron-left.svg"
        helpText: "Previous sentence"
        enabled: bar.active && bar.speaker.position > 1
        onClicked: bar.speaker.step(-1)
    }
    Action {
        id: play
        objectName: "feriaSpeechPlay"
        text: !bar.active ? "Play" : bar.paused ? "Resume" : "Pause"
        Accessible.name: text + (!bar.active && bar.articleItem.selectedText ? " selection" : " reading")
        variant: "secondary"
        Layout.preferredWidth: 80
        onClicked: bar.toggle()
    }
    FeriaPageToolButton {
        objectName: "feriaSpeechNext"
        visible: bar.supported
        iconSource: "../../assets/icons/lucide/chevron-right.svg"
        helpText: "Next sentence"
        enabled: bar.active && bar.speaker.position < bar.speaker.count
        onClicked: bar.speaker.step(1)
    }
    Action {
        objectName: "feriaSpeechStop"
        text: "Stop"
        enabled: bar.active
        onClicked: bar.speaker.stop()
    }
    Caption {
        visible: bar.supported && bar.width >= 660
        text: bar.active ? bar.speaker.position + " / " + bar.speaker.count
                         : bar.articleItem.selectedText.length ? "Selection" : "On device"
        Layout.preferredWidth: 82
        horizontalAlignment: Text.AlignHCenter
    }
    FeriaBrowserPicker {
        id: voicePicker
        objectName: "feriaSpeechVoices"
        visible: bar.supported
        label: "Installed Windows voice"
        model: bar.speaker ? bar.speaker.voices : []
        onActivated: index => {
            bar.problem = ""
            if (bar.speaker) bar.speaker.selectVoice(index)
        }
    }
    Action {
        objectName: "feriaSpeechSlower"
        text: "−"
        Accessible.name: "Slower speech"
        enabled: bar.speed > -6
        onClicked: bar.adjust(-1)
    }
    Caption {
        text: !bar.speed ? "Normal" : (bar.speed > 0 ? "+" : "") + bar.speed
        Layout.preferredWidth: 52
        horizontalAlignment: Text.AlignHCenter
        Accessible.name: "Speech rate " + text
    }
    Action {
        objectName: "feriaSpeechFaster"
        text: "+"
        Accessible.name: "Faster speech"
        enabled: bar.speed < 6
        onClicked: bar.adjust(1)
    }
}
