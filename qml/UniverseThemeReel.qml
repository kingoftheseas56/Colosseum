pragma ComponentBehavior: Bound
import QtQuick

// UniverseThemeReel — one row of an anime's openings or endings, bookended by manga covers.
// Left to right is the story: volume 1 at the start, the final (or latest) volume at the end.
// Openings are bookended by the two front covers, endings by the two back covers.
// Each clip carries the Top 10 numeral (Fraunces bold, 16% ink, card overlapping it) and opens in
// Vinyl's yt-dlp video player. Drag or wheel sideways to travel the row; chevrons when it overflows.
Item {
    id: root

    required property string textFamily
    property var clips: []                 // [{ videoId, title, artist, thumb }]
    property url startCover                // volume 1
    property url endCover                  // final or latest volume
    property string face: "front"          // "front" for openings, "back" for endings
    property bool reducedMotion: false
    signal clipRequested(var clip)
    signal coverRequested(string which)

    readonly property int tileHeight: 167
    readonly property int clipWidth: 296   // 16:9, twice a gallery poster
    readonly property int coverWidth: 148  // a gallery poster, as tall as clip plus its name
    readonly property int coverHeight: 222
    readonly property int numeralSize: 112
    readonly property int numeralOverlap: 27
    readonly property int gap: 30
    readonly property int captionHeight: 46  // song title + artist under each clip
    // a clip's centre line sits on the cover's centre line; its name hangs below
    readonly property real clipTop: (coverHeight - tileHeight) / 2
    height: Math.max(coverHeight, clipTop + tileHeight + 9 + captionHeight) + 8

    Theme { id: theme }

    Flickable {
        id: flick
        objectName: "universeThemeReelFlick"
        anchors.fill: parent
        contentWidth: track.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        // only a sideways wheel or swipe moves the row; the vertical wheel scrolls the page
        WheelHandler {
            orientation: Qt.Horizontal
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const delta = event.pixelDelta.x || event.angleDelta.x
                const across = event.pixelDelta.y || event.angleDelta.y
                if (!delta || Math.abs(across) > Math.abs(delta)) { event.accepted = false; return }
                flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX - delta))
            }
        }
        NumberAnimation on contentX { id: slide; running: false; duration: 300; easing.type: Easing.OutCubic }

        Row {
            id: track
            height: flick.height
            spacing: root.gap

            Bookend { which: "start"; source: root.startCover }

            Repeater {
                model: root.clips
                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    width: numeral.width + root.clipWidth - root.numeralOverlap
                    height: track.height

                    Text {
                        id: numeral
                        text: cell.index + 1
                        color: Qt.rgba(1, 1, 1, 0.16)
                        font.family: theme.display
                        font.bold: true
                        font.pixelSize: root.numeralSize
                        anchors.left: parent.left
                        // sits on the clip's bottom edge, not under the name
                        y: root.clipTop + root.tileHeight - height + 7
                    }
                    Column {
                        anchors.top: clip.bottom
                        anchors.topMargin: 9
                        anchors.left: clip.left
                        width: root.clipWidth
                        spacing: 3
                        Text {
                            width: parent.width
                            text: cell.modelData.title
                            elide: Text.ElideRight
                            color: theme.ink
                            font.family: "Switzer"   // the Universe page's bundled UI face
                            font.weight: Font.DemiBold
                            font.pixelSize: 14
                        }
                        Text {
                            width: parent.width
                            text: cell.modelData.artist
                            elide: Text.ElideRight
                            color: theme.inkDim
                            font.family: "Switzer"
                            font.pixelSize: 12
                        }
                    }
                    KeyboardAction {
                        id: clip
                        objectName: "universeThemeClip_" + cell.modelData.videoId
                        anchors.left: numeral.right
                        anchors.leftMargin: -root.numeralOverlap
                        y: root.clipTop
                        width: root.clipWidth
                        height: root.tileHeight
                        focusRadius: 12
                        accessibleName: cell.modelData.title + ", " + cell.modelData.artist
                        onTriggered: root.clipRequested(cell.modelData)

                        Rectangle { x: 0; y: 3; width: parent.width; height: parent.height; radius: 13; color: "#47000000" }
                        Rectangle {
                            id: frame
                            anchors.fill: parent
                            radius: 12
                            color: "#1b1c22"
                            clip: true
                            Image {
                                anchors.fill: parent
                                source: cell.modelData.thumb
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 600
                                asynchronous: true
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: "#000000"
                                opacity: clip.interactionActive ? 0.0 : 0.12
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 46; height: 46; radius: 23
                                color: "#cc0c0b10"
                                border.color: "#55ffffff"
                                opacity: clip.interactionActive ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 160 } }
                                Canvas {
                                    anchors.centerIn: parent
                                    width: 18; height: 18
                                    onPaint: {
                                        const c = getContext("2d")
                                        c.fillStyle = "#f7f7f5"
                                        c.beginPath(); c.moveTo(5, 2); c.lineTo(16, 9); c.lineTo(5, 16); c.closePath(); c.fill()
                                    }
                                }
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: "transparent"
                            border.width: clip.interactionActive ? 2 : 1
                            border.color: clip.interactionActive ? Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.72)
                                                                 : Qt.rgba(1, 1, 1, 0.08)
                        }
                    }
                }
            }

            Bookend { which: "end"; source: root.endCover }
        }
    }

    component Bookend: KeyboardAction {
        id: bookend
        required property string which
        required property url source
        objectName: "universeThemeBookend_" + which
        visible: String(source).length > 0
        readonly property bool front: root.face === "front"
        width: root.coverWidth
        height: root.coverHeight
        focusRadius: 6
        accessibleName: (which === "start" ? qsTr("First volume") : qsTr("Last volume"))
            + ", " + (front ? qsTr("front cover") : qsTr("back cover"))
        onTriggered: root.coverRequested(which)
        Rectangle { x: 2; y: 4; width: parent.width; height: parent.height; radius: 5; color: "#66000000" }
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: "#1b1c22"
            clip: true
            Image {
                anchors.fill: parent
                source: bookend.source
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: 320
                asynchronous: true
            }
            // the binding edge: a front cover's spine sits left, a back cover's sits right
            Rectangle {
                width: 5; height: parent.height
                x: bookend.front ? 0 : parent.width - width
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: bookend.front ? "#70000000" : "#00000000" }
                    GradientStop { position: 1; color: bookend.front ? "#00000000" : "#70000000" }
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: "transparent"
            border.width: bookend.interactionActive ? 2 : 1
            border.color: bookend.interactionActive ? Qt.rgba(240 / 255, 196 / 255, 74 / 255, 0.72)
                                                   : Qt.rgba(1, 1, 1, 0.10)
        }
    }

    // the same chevrons as the cinema wall, shown only where the row continues
    Repeater {
        model: [-1, 1]
        delegate: KeyboardAction {
            id: arrow
            required property int modelData
            z: 3
            width: 44; height: 48
            x: modelData < 0 ? 8 : root.width - width - 8
            y: root.coverHeight / 2 - height / 2
            visible: modelData < 0 ? flick.contentX > 1 : flick.contentX < flick.contentWidth - flick.width - 1
            accessibleName: modelData < 0 ? qsTr("Previous") : qsTr("Next")
            onTriggered: {
                slide.to = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX + arrow.modelData * flick.width * 0.8))
                slide.start()
            }
            Rectangle {
                anchors.fill: parent
                radius: 22
                border.color: "#24ffffff"
                color: arrow.interactionActive ? "#38362f" : "#c4171714"
            }
            Image {
                anchors.centerIn: parent
                width: 21; height: 21
                source: arrow.modelData < 0 ? "../assets/icons/lucide/chevron-left.svg"
                                            : "../assets/icons/lucide/chevron-right.svg"
            }
        }
    }

    function scrollToStart() { flick.contentX = 0 }
    function scrollToEnd() { flick.contentX = Math.max(0, flick.contentWidth - flick.width) }
}
