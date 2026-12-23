import QtQuick
import QtQuick.Effects
import "../"
import "GutterPassage.js" as Passage

FocusScope {
    id: trial
    objectName: "gutterCrossingTrial"
    required property var core
    signal closed()

    // A single playhead belongs to the passage. Changing the camera never writes to it.
    property int beatIndex: 0
    property real elapsed: 0
    property int preset: 0
    property bool paused: false
    property bool keyOverview: false
    property bool finished: false
    readonly property bool overview: keyOverview || overviewButton.pressed
    readonly property var beat: Passage.beats[beatIndex]
    readonly property bool ready: rightPage.ready && leftPage.ready
    readonly property real travel: beat.travel ? Math.min(1, elapsed / beat.travel) : 1
    readonly property real eased: travel * travel * (3 - 2 * travel)
    readonly property var ink: {
        let t = elapsed - beat.travel
        if (t >= 0) {
            for (const w of beat.words) {
                if (t < w[4]) return { box: w, fraction: Math.min(1, t / (0.8 * w[4])) }
                t -= w[4]
            }
        }
        return null
    }

    function replay() {
        beatIndex = 0
        elapsed = 0
        finished = false
        paused = false
    }
    function togglePlayback() {
        if (finished) replay()
        else paused = !paused
    }
    function advance(ms) {
        let t = elapsed + ms
        while (t >= Passage.beats[beatIndex].duration) {
            if (beatIndex + 1 === Passage.beats.length) {
                elapsed = beat.duration
                finished = true
                return
            }
            t -= Passage.beats[beatIndex].duration
            beatIndex++
        }
        elapsed = t
    }
    FrameAnimation {
        running: trial.visible && trial.Window.window && trial.Window.window.active && trial.ready
                 && !trial.finished && !trial.paused && !trial.overview
        onTriggered: trial.advance(frameTime * 1000)
    }

    Component.onCompleted: { forceActiveFocus(); core.setVisible([55, 56]) }
    Keys.onPressed: event => {
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_3) preset = event.key - Qt.Key_1
        else if (event.key === Qt.Key_P) { if (!event.isAutoRepeat) togglePlayback() }
        else if (event.key === Qt.Key_Space) keyOverview = true
        else if (event.key === Qt.Key_Escape) closed()
        else return
        event.accepted = true
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Space) {
            if (!event.isAutoRepeat) keyOverview = false
            event.accepted = true
        }
    }
    onActiveFocusChanged: if (!activeFocus) keyOverview = false

    Rectangle { anchors.fill: parent; color: "#111214" }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }

    Item {
        id: stage
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: controls.top }
        clip: true
        readonly property bool strip: trial.preset === 2 && !trial.overview
        readonly property real fullScale: Math.min(width / 1204, height / 900)
        function pose(b) {
            if (trial.overview || trial.preset === 1)
                return { x: 602, y: 450, scale: fullScale }
            const p = b.panel
            if (strip) {
                const scale = Math.min(width / 600, height / 435)
                // The offer, reaction and question share the same horizontal
                // row. Keep the row still while attention travels right to left.
                const cy = b.page === 0 ? 728 : 904 + p[1] + p[3] / 2
                const half = height / (2 * scale)
                return { x: 300, y: Math.max(half, Math.min(1804 - half, cy)), scale: scale }
            }
            const scale = Math.min(width / (p[2] + 80), height / (p[3] + 65), fullScale * 2.7)
            return { x: (b.page ? 0 : 604) + p[0] + p[2] / 2,
                     y: p[1] + p[3] / 2, scale: scale }
        }
        readonly property var target: pose(trial.beat)
        readonly property var previous: trial.beatIndex ? pose(Passage.beats[trial.beatIndex - 1])
                : (!strip ? {x:602, y:450, scale:fullScale} : target)
        readonly property real mix: trial.eased
        readonly property bool crossing: trial.beatIndex > 0
                && trial.beat.page !== Passage.beats[trial.beatIndex - 1].page
        readonly property real magnification: (previous.scale * (1-mix) + target.scale * mix)
                * (crossing && trial.preset === 0 && !trial.overview ? 1 - 0.28 * Math.sin(Math.PI * mix) : 1)
        Item {
            id: paper
            objectName: "gutterTrialPaper"
            transformOrigin: Item.TopLeft
            scale: stage.magnification
            x: stage.width / 2 - scale * (stage.previous.x * (1-stage.mix) + stage.target.x * stage.mix)
            y: stage.height / 2 - scale * (stage.previous.y * (1-stage.mix) + stage.target.y * stage.mix)
            TrialPage { id: rightPage; page: 0; x: stage.strip ? 0 : 604 }
            TrialPage { id: leftPage; page: 1; y: stage.strip ? 904 : 0 }
        }
    }

    component TrialPage: Item {
        id: sheet
        required property int page
        property int revision: 0
        readonly property bool ready: art.status === Image.Ready
        readonly property bool failed: art.status === Image.Error
        readonly property bool selected: trial.beat.page === page && !trial.overview
        width: 600
        height: 900
        Connections {
            target: trial.core
            function onPageReady(index) { if (index === sheet.page + 55) sheet.revision++ }
        }
        Image {
            id: art
            anchors.fill: parent
            source: (sheet.revision, trial.core.imageUrl(sheet.page + 55, "hq"))
            asynchronous: true
            mipmap: true
        }
        Loader {
            anchors.fill: parent
            active: trial.preset === 1 && !trial.overview && trial.ready
            sourceComponent: Component {
                MultiEffect {
                    source: art
                    blurEnabled: true
                    blurMax: 8
                    blur: 0.14
                    brightness: -0.025
                    autoPaddingEnabled: false
                }
            }
        }
        ShaderEffectSource {
            visible: sheet.selected && trial.preset === 1
            x: trial.beat.panel[0]; y: trial.beat.panel[1]
            width: trial.beat.panel[2]; height: trial.beat.panel[3]
            sourceItem: visible ? art : null
            sourceRect: Qt.rect(x,y,width,height)
        }
        Rectangle {
            visible: sheet.selected && trial.preset === 1
            x: trial.beat.panel[0]; y: trial.beat.panel[1]
            width: trial.beat.panel[2]; height: trial.beat.panel[3]
            color: "transparent"; border.color: "#58998265"; border.width: 1
        }
        Rectangle {
            readonly property var rim: trial.beat.bubble
            visible: sheet.selected && !!rim
            opacity: trial.eased
            x: rim ? rim[0] : 0; y: rim ? rim[1] : 0
            width: rim ? rim[2] : 0; height: rim ? rim[3] : 0
            radius: Math.min(width,height)/2
            color: "transparent"; border.color: "#60998265"; border.width: 1.2
        }
        Item {
            readonly property var w: trial.ink ? trial.ink.box : null
            visible: sheet.selected && !!w
            x: w ? w[0] : 0; y: w ? w[1] : 0
            width: w ? w[2] * trial.ink.fraction : 0; height: w ? w[3] : 0
            clip: true
            ShaderEffectSource {
                id: letters
                visible: false
                width: parent.w ? parent.w[2] : 0; height: parent.height
                sourceItem: parent.visible ? art : null
                sourceRect: Qt.rect(parent.x,parent.y,width,height)
            }
            MultiEffect { width: letters.width; height: letters.height; source: letters; brightness: 0.3 }
        }
    }

    Text {
        anchors.centerIn: stage
        visible: !trial.ready
        text: rightPage.failed || leftPage.failed ? qsTr("Could not load the passage") : qsTr("Loading passage…")
        color: "white"
    }
    component Command: KeyboardAction {
        id: cmd
        required property string label
        property bool chosen: false
        accessibleName: label
        width: title.implicitWidth + 18; height: 32
        Rectangle { anchors.fill: parent; radius: 7; color: cmd.chosen ? "#e7c688" : cmd.hovered ? "#393939" : "#242528" }
        Text { id: title; anchors.centerIn: parent; text: cmd.label; color: cmd.chosen ? "#171719" : "#eeeeee"; font.pixelSize: 13 }
    }
    Flow {
        id: controls
        objectName: "gutterTrialControls"
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 5 }
        width: Math.min(parent.width, 560)
        spacing: 4
        Repeater {
            model: [qsTr("Guided camera"),qsTr("Focused spread"),qsTr("Smart scroll")]
            Command {
                required property int index
                required property string modelData
                label: modelData
                chosen: trial.preset === index
                onTriggered: trial.preset = index
            }
        }
        Command { label: trial.finished ? qsTr("Replay") : trial.paused ? qsTr("Resume") : qsTr("Pause")
            onTriggered: trial.togglePlayback() }
        Command { id: overviewButton; label: qsTr("Hold for spread") }
        Command { label: qsTr("Close"); onTriggered: trial.closed() }
    }
}
