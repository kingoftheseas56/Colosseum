// One book, its two planes and their mirror. No catalogue or route dependencies.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

Item {
    id: book
    property url cover
    property url spine
    property bool rightBound: false
    property bool allowCoverEdgeSpine: false
    property string label: ""
    property string accessibleLabel: ""
    property real turn: 0
    property real darkness: 0
    property real blurRadius: 0
    property real maxCoverWidth: 200
    property real decodeHeight: 400
    property bool focused: false
    property bool owned: false
    property bool downloading: false
    property bool selected: false
    property real download: -1
    property real reading: -1
    property color gold: "#f0c44a"
    readonly property bool hovered: hover.hovered
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property real ratio: aspectProbe.status === Image.Ready && aspectProbe.implicitHeight > 0
                                 ? aspectProbe.implicitWidth / aspectProbe.implicitHeight : 0.69
    readonly property real drawnHeight: Math.min(height, maxCoverWidth / ratio)
    readonly property real drawnWidth: drawnHeight * ratio
    readonly property real faceWidth: drawnWidth * Math.cos(turn * Math.PI / 180)
    readonly property real spineWidth: drawnWidth * (.035 + .095 * Math.min(1, Math.abs(turn) / 35))
    readonly property bool spineLeft: turn < 0 || (turn === 0 && !rightBound)
    width: faceWidth + spineWidth
    signal activated(bool touch)

    Accessible.role: Accessible.Button
    Accessible.name: accessibleLabel
    Accessible.selected: selected
    Accessible.focusable: true
    Accessible.focused: focused
    Accessible.onPressAction: activated(false)
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        gesturePolicy: TapHandler.DragThreshold
        onTapped: (point, button) => book.activated(point.device.type === PointerDevice.TouchScreen)
    }

    Image {
        id: aspectProbe
        visible: false
        source: book.cover
        sourceSize.height: Math.max(1, Math.ceil(book.decodeHeight))
        asynchronous: true
    }

    component Faces: Item {
        id: faces
        property bool marks: false
        anchors.fill: parent

        Rectangle {
            id: backStrip
            x: book.spineLeft ? 0 : book.faceWidth - 0.35
            y: faces.height - height
            width: book.spineWidth + 0.35
            height: book.drawnHeight
            color: "#25262b"
            clip: true
            Image {
                id: realSpine
                anchors.fill: parent
                source: book.spine
                sourceSize.height: Math.max(1, Math.ceil(book.decodeHeight))
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                visible: status === Image.Ready
            }
            // Output-only crop. Decode at the same bounded size as the cover, then
            // stretch its binding-edge slice inside this clipped spine face.
            Image {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width / .04
                height: parent.height
                x: book.rightBound ? parent.width - width : 0
                source: book.cover
                sourceSize.height: Math.max(1, Math.ceil(book.decodeHeight))
                visible: book.allowCoverEdgeSpine && realSpine.status !== Image.Ready && status === Image.Ready
                asynchronous: true
            }
            Rectangle {
                anchors.fill: parent
                color: "#33000000"
                visible: realSpine.status !== Image.Ready
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 1
                color: "#55ffffff"
            }
        }
        Item {
            id: plane
            width: book.drawnWidth
            height: book.drawnHeight
            x: (book.spineLeft ? book.spineWidth : 0) + (book.faceWidth - width) / 2
            y: faces.height - height
            transform: Rotation {
                origin.x: plane.width / 2
                origin.y: plane.height / 2
                axis.y: 1
                axis.z: 0
                angle: -book.turn
            }
            Rectangle {
                anchors.fill: parent
                color: "#212329"
                Text {
                    anchors.centerIn: parent
                    text: book.label
                    color: "#aaa9a6"
                    font.pixelSize: Math.max(12, Math.round(plane.height * .17))
                }
            }
            Image {
                anchors.fill: parent
                source: book.cover
                sourceSize.height: Math.max(1, Math.ceil(book.decodeHeight))
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                visible: status === Image.Ready
            }
            MangaVolumeMarks {
                anchors.fill: parent
                visible: faces.marks
                gold: book.gold
                focused: book.focused
                owned: book.owned
                downloading: book.downloading
                selected: book.selected
                download: book.download
                reading: book.reading
            }
        }
        Rectangle {
            anchors.fill: parent
            visible: book.darkness > 0
            color: Qt.rgba(0, 0, 0, book.darkness)
        }
    }

    Faces {
        marks: true
        layer.enabled: book.effects && book.blurRadius > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 8
            blur: Math.min(1, book.blurRadius / 8)
        }
    }

    Item {
        id: mirror
        y: book.height
        width: book.width
        height: book.drawnHeight / 2
        clip: true
        opacity: book.effects ? .38 : 1
        layer.enabled: book.effects
        layer.effect: ShaderEffect {
            property var source
            property vector4d fadeEdges: Qt.vector4d(0, 0, 0, 1)
            fragmentShader: "shaders/glass-fade.frag.qsb"
        }
        Item {
            width: mirror.width
            opacity: book.effects ? 1 : .38
            height: book.height
            transform: Scale { yScale: -1; origin.y: 0 }
            y: book.height
            Faces {
                layer.enabled: book.effects && book.blurRadius > 0
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 8
                    blur: Math.min(1, book.blurRadius / 8)
                    autoPaddingEnabled: false
                }
            }
        }
        Rectangle {
            visible: !book.effects
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#00000000" }
                GradientStop { position: 1; color: "#000000" }
            }
        }
    }
}
