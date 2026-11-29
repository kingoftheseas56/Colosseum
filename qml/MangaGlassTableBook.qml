// One book, its two planes and their mirror. No catalogue or route dependencies.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: book
    property url cover
    property url spine
    property bool rightBound: false
    property bool allowCoverEdgeSpine: false
    property bool paperForeEdge: false
    property real paperExposure: 1
    property string label: ""
    property string accessibleLabel: ""
    property real turn: 0
    property real darkness: 0
    property real reflectionDepth: height / 2
    property real reflectionStrength: .40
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
    readonly property real spineWidth: String(spine).length > 0 ? drawnWidth * (.035 + .095 * Math.min(1, Math.abs(turn) / 35)) : 0
    readonly property bool spineLeft: turn < 0 || (turn === 0 && !rightBound)
    readonly property real foreEdgeWidth: paperForeEdge && rightBound && spineWidth === 0
        ? drawnWidth * (.044 + .024 * Math.min(1, Math.abs(turn) / 45)) * paperExposure : 0
    width: faceWidth + spineWidth + foreEdgeWidth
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

        Image {
            x: book.spineLeft ? 0 : book.faceWidth - .35
            y: faces.height - height
            width: book.spineWidth
            height: book.drawnHeight
            visible: width > 0 && status === Image.Ready
            source: book.spine
            sourceSize.height: Math.max(1, Math.ceil(book.decodeHeight))
            fillMode: Image.PreserveAspectFit
            asynchronous: true
        }
        ShaderEffect {
            id: paper
            // Project the visible paper face to the printed cover's left ridge,
            // using the same transform as the book so it stays attached on turns.
            readonly property point ridgeTop: {
                const pose = book.turn + plane.x + plane.y + plane.width
                return plane.mapToItem(faces, 0, 0)
            }
            readonly property point ridgeBottom: {
                const pose = book.turn + plane.x + plane.y + plane.height
                return plane.mapToItem(faces, 0, plane.height)
            }
            x: ridgeTop.x - width + .4
            y: ridgeTop.y
            width: book.foreEdgeWidth
            height: Math.max(1, ridgeBottom.y - ridgeTop.y)
            visible: width > 0 && book.effects
            property vector2d inset: Qt.vector2d(width * .43 / height, width * .31 / height)
            property real grainSeed: Number(book.label) || 1
            fragmentShader: "shaders/paper-edge.frag.qsb"
        }

        Item {
            id: plane
            width: book.drawnWidth
            height: book.drawnHeight
            x: book.foreEdgeWidth + (book.spineLeft ? book.spineWidth : 0) + (book.faceWidth - width) / 2
            y: faces.height - height
            transform: Rotation {
                origin.x: plane.width / 2
                origin.y: plane.height * .72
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

    Faces { marks: true }

    Item {
        id: mirror
        y: book.height
        width: book.width
        height: Math.max(1, Math.min(book.drawnHeight / 2, book.reflectionDepth))
        clip: true
        opacity: book.effects ? book.reflectionStrength : 1
        layer.enabled: book.effects
        layer.textureSize: Qt.size(160, 120)
        layer.effect: ShaderEffect {
            property var source
            property vector4d fadeEdges: Qt.vector4d(0, 0, 0, 1)
            fragmentShader: "shaders/glass-fade.frag.qsb"
        }
        Item {
            width: mirror.width
            opacity: book.effects ? 1 : book.reflectionStrength
            height: book.height
            transform: Scale { yScale: -1; origin.y: 0 }
            y: book.height
            Faces {}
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
