pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root

    required property var films
    required property url plaster
    property bool reducedMotion: false
    property int series: 0
    property int selected: 0
    readonly property var posters: series === 0 ? films.slice(0, 8) : films.slice(8)
    signal filmRequested(var film)

    spacing: 16

    function turn(direction) {
        selected = Math.max(0, Math.min(posters.length - 1, selected + direction))
    }

    Theme { id: theme }

    Row {
        spacing: 20

        Repeater {
            model: [qsTr("Harry Potter"), qsTr("Fantastic Beasts")]
            delegate: KeyboardAction {
                id: seriesButton
                required property string modelData
                required property int index
                width: seriesText.implicitWidth + 28
                height: 40
                accessibleName: seriesButton.modelData
                objectName: "wizardingFilmSeries_" + seriesButton.index
                onTriggered: {
                    if (root.series === seriesButton.index) return
                    root.series = seriesButton.index
                    root.selected = 0
                }
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: root.series === seriesButton.index ? "#28b68b4e" : "transparent"
                    border.color: root.series === seriesButton.index ? theme.gold : "transparent"
                }
                Text {
                    id: seriesText
                    anchors.centerIn: parent
                    text: seriesButton.modelData
                    color: root.series === seriesButton.index || seriesButton.interactionActive ? theme.ink : theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 15
                }
            }
        }
    }

    Rectangle {
        id: stage
        width: root.width
        height: Math.round(Math.min(540, Math.max(294, width * 0.56)))
        radius: 4
        color: "#41392f"
        clip: true
        readonly property real frameWidth: Math.min(width * 0.35, height * 0.49)

        Image {
            anchors.fill: parent
            source: root.plaster
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 800
            asynchronous: true
            opacity: 0.57
        }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#27200ed0" }
                GradientStop { position: 0.18; color: "#150b0a1c" }
                GradientStop { position: 0.64; color: "#22352e23" }
                GradientStop { position: 1; color: "#c51e1914" }
            }
        }
        Rectangle { anchors.top: parent.top; width: parent.width; height: 9; color: "#5e4732" }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 13; color: "#352516" }

        Repeater {
            model: root.posters
            delegate: Item {
                id: slot
                required property int index
                required property var modelData
                readonly property int step: slot.index - root.selected
                readonly property real taper: step < 0 ? 0.46 : 1 / (1 + step * 0.43)
                x: step < 0 ? -width * 0.74 : stage.width * 0.105 + stage.frameWidth * (1.02 * step / (1 + 0.16 * step))
                y: (stage.height - height) / 2
                width: stage.frameWidth * taper
                height: width * 1.49
                visible: step >= 0 && step < 6 && x < stage.width - 32
                z: 10 - step
                Behavior on x { NumberAnimation { duration: root.reducedMotion ? 0 : 260; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.topMargin: 6
                    anchors.rightMargin: -7
                    anchors.bottomMargin: -6
                    color: "#75110a08"
                    radius: 7
                    transform: Rotation {
                        origin.y: slot.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: 50
                    }
                }

                WizardingArtwork {
                    anchors.fill: parent
                    objectName: "wizardingFilm_" + slot.modelData.id
                    title: slot.modelData.title
                    artwork: slot.modelData.cover
                    treatment: "frame"
                    transform: Rotation {
                        origin.y: slot.height / 2
                        axis { x: 0; y: 1; z: 0 }
                        angle: 50
                    }
                    onTriggered: root.filmRequested(slot.modelData)
                }
            }
        }

        DragHandler {
            id: drag
            target: null
            yAxis.enabled: false
            onActiveChanged: if (!active && Math.abs(activeTranslation.x) > 35)
                root.turn(activeTranslation.x < 0 ? 1 : -1)
        }

        UniverseChromeAction {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            z: 12
            iconSize: 29
            source: "../assets/icons/lucide/chevron-left.svg"
            accessibleName: qsTr("Previous film")
            visible: root.selected > 0
            onTriggered: root.turn(-1)
        }
        UniverseChromeAction {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            z: 12
            iconSize: 29
            source: "../assets/icons/lucide/chevron-right.svg"
            accessibleName: qsTr("Next film")
            visible: root.selected < root.posters.length - 1
            onTriggered: root.turn(1)
        }
    }
}
