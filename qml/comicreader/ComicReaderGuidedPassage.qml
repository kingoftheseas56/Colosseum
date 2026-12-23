import QtQuick
import QtQuick.Effects
import "ChainsawGuidedPassage.js" as Passage

Item {
    id: guide
    objectName: "chainsawGuidedPassage"
    required property Image pageImage
    signal finished()
    // -1 is stopped, 0 is the opening silent panel, then words, then the silent reaction.
    property int step: -1
    readonly property bool reading: step >= 0
    readonly property var word: step > 0 && step <= Passage.words.length ? Passage.words[step - 1] : null
    readonly property var panel: Passage.panels[step <= 0 ? 0 : (word ? 1 : 2)]
    readonly property var bubble: word ? Passage.bubbles[word[0]] : null
    property real sweep: 0
    Shortcut {
        sequence: "Shift+G"
        enabled: guide.visible && guide.Window.window && guide.Window.window.active
        onActivated: guide.step = guide.reading ? -1 : 0
    }
    onStepChanged: {
        ink.stop()
        sweep = 0
        if (step > 0 && step <= Passage.words.length) ink.start()
        if (step >= 0) clock.restart()
        else clock.stop()
    }
    NumberAnimation {
        id: ink
        target: guide
        property: "sweep"
        from: 0
        to: 1
        duration: guide.word ? guide.word[5] * 0.8 : 1
        easing.type: Easing.InOutSine
    }
    Timer {
        id: clock
        interval: guide.word ? guide.word[5] : 2400
        onTriggered: {
            if (guide.step <= Passage.words.length) guide.step++
            else {
                guide.step = -1
                guide.finished()
            }
        }
    }
    // Apply a shallow blur over the sheet, then restore the active panel at its original pixels.
    Loader {
        anchors.fill: parent
        active: guide.reading
        sourceComponent: Component {
            Item {
                MultiEffect {
                    anchors.fill: parent
                    source: guide.pageImage
                    blurEnabled: true
                    blurMax: 8
                    blur: 0.16
                    brightness: -0.025
                    autoPaddingEnabled: false
                }
                ShaderEffectSource {
                    x: outline.x
                    y: outline.y
                    width: outline.width
                    height: outline.height
                    sourceItem: guide.pageImage
                    sourceRect: Qt.rect(x + (guide.pageImage.width-guide.width)/2,
                                        y + (guide.pageImage.height-guide.height)/2, width, height)
                }
            }
        }
    }
    Item {
        id: outline
        visible: guide.reading
        x: guide.panel[0] * guide.width
        y: guide.panel[1] * guide.height
        width: guide.panel[2] * guide.width
        height: guide.panel[3] * guide.height
        Rectangle { anchors.fill: parent; color: "transparent"; border.color: "#50978f82"; border.width: 1 }
    }
    Rectangle {
        visible: guide.bubble !== null
        x: guide.bubble ? guide.bubble[0] * guide.width : 0
        y: guide.bubble ? guide.bubble[1] * guide.height : 0
        width: guide.bubble ? guide.bubble[2] * guide.width : 0
        height: guide.bubble ? guide.bubble[3] * guide.height : 0
        radius: Math.min(width,height) / 2
        color: "transparent"
        border.color: "#559f8c72"
        border.width: 1
    }
    Item {
        visible: guide.word !== null
        x: guide.word ? guide.word[1] * guide.width : 0
        y: guide.word ? guide.word[2] * guide.height : 0
        width: crop.width * guide.sweep
        height: crop.height
        clip: true
        ShaderEffectSource {
            id: crop
            visible: false
            width: guide.word ? guide.word[3] * guide.width : 0
            height: guide.word ? guide.word[4] * guide.height : 0
            sourceItem: guide.word ? guide.pageImage : null
            sourceRect: Qt.rect(parent.x + (guide.pageImage.width-guide.width)/2,
                                parent.y + (guide.pageImage.height-guide.height)/2, width, height)
        }
        MultiEffect {
            width: crop.width
            height: crop.height
            source: crop
            brightness: 0.32
        }
    }
}
