import QtQuick

Item {
    id: root

    required property string title
    required property url artwork
    readonly property string ambientArtwork: String(artwork)
    property string bookAuthor: "J.K. Rowling"
    property string treatment: "flat"
    property color bindingColor: "#252734"
    property real pageDepth: 10
    property real restingAngle: 0
    property real frameWidth: 7
    property bool reducedMotion: false
    property bool available: true
    property bool fitArtwork: false
    property int artworkDecodeWidth: 720
    property bool decodeAsynchronously: false
    readonly property bool artworkSettled: picture.status === Image.Ready
        || picture.status === Image.Error || root.artwork.toString() === ""
    property bool selected: false
    property bool tabStop: true
    readonly property bool hovered: action.hovered
    readonly property bool highlighted: hovered || action.activeFocus
    readonly property bool hinged: treatment === "book"
    readonly property bool framed: treatment === "frame"
    readonly property bool album: treatment === "album"
    readonly property bool recording: treatment === "recording"
    signal triggered()

    Theme { id: theme }

    Item {
        anchors.fill: parent
        transform: Rotation {
            origin.x: root.width / 2
            origin.y: root.height * 0.92
            axis.y: 1
            axis.z: 0
            angle: root.hinged ? root.restingAngle : 0
        }

        Rectangle {
            visible: root.hinged
            x: 5; y: 6
            width: parent.width - 1; height: parent.height - 1
            color: "#78000000"; radius: 4
        }
        Rectangle {
            visible: root.hinged
            x: parent.width * 0.02
            y: parent.height * 0.022
            width: parent.width - x
            height: parent.height * 0.968
            color: root.bindingColor
            radius: 3
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#9b9584" }
                    GradientStop { position: 0.6; color: "#eae4d4" }
                    GradientStop { position: 1; color: "#b9b09d" }
                }
            }
        }
        Rectangle {
            visible: root.hinged
            x: parent.width * 0.03
            y: parent.height * 0.014
            width: parent.width - root.pageDepth - x
            height: parent.height * 0.976
            radius: 2
            clip: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#b8af9b" }
                GradientStop { position: 0.21; color: "#eae4d4" }
                GradientStop { position: 0.86; color: "#f7f1e3" }
                GradientStop { position: 1; color: "#d3cbb5" }
            }
            Column {
                anchors.centerIn: parent
                width: parent.width * 0.82
                spacing: 7
                Text {
                    width: parent.width
                    text: root.title.replace(/^Harry Potter and the /, "")
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    color: "#292630"
                    font.family: theme.display
                    font.pixelSize: Math.max(8, root.width * 0.085)
                }
                Text {
                    width: parent.width
                    text: root.bookAuthor
                    visible: text.length > 0
                    horizontalAlignment: Text.AlignHCenter
                    color: "#292630"
                    font.family: theme.ui
                    font.pixelSize: Math.max(7, root.width * 0.05)
                }
            }
        }

        Item {
            id: front
            anchors.fill: parent
            anchors.rightMargin: root.hinged ? root.pageDepth : 0
            transform: [
                Rotation {
                    origin.x: 1
                    origin.y: front.height / 2
                    axis.y: 1
                    axis.z: 0
                    angle: root.hinged && root.highlighted ? -53 : 0
                    Behavior on angle {
                        NumberAnimation { duration: root.reducedMotion ? 0 : 320; easing.type: Easing.OutCubic }
                    }
                },
                Translate {
                    y: root.album && root.highlighted ? -4 : 0
                    Behavior on y {
                        NumberAnimation { duration: root.reducedMotion ? 0 : 155; easing.type: Easing.OutCubic }
                    }
                }
            ]
            Rectangle {
                anchors.fill: parent
                radius: 2
                color: root.hinged ? root.bindingColor : "#1b1511"
                border.color: root.framed ? "#53514a" : "transparent"
                gradient: root.framed ? frame : null
            }
            Gradient {
                id: frame
                GradientStop { position: 0; color: "#383630" }
                GradientStop { position: 0.11; color: "#171612" }
                GradientStop { position: 0.49; color: "#0e0d0c" }
                GradientStop { position: 1; color: "#2c2a24" }
            }
            Image {
                id: picture
                objectName: root.objectName ? root.objectName + "_art" : ""
                anchors.fill: parent
                anchors.margins: root.framed ? root.frameWidth : 0
                source: root.artwork
                asynchronous: root.decodeAsynchronously
                fillMode: root.framed || root.fitArtwork ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                sourceSize.width: root.artworkDecodeWidth
                mipmap: true
            }
            Rectangle {
                anchors.fill: picture
                color: "transparent"
                border.color: root.selected ? theme.gold : root.framed ? "#7da49a7d" : "#30eee1d0"
                visible: root.framed || root.hinged || root.album || root.recording
            }
            Rectangle {
                anchors.left: picture.left
                anchors.top: picture.top
                anchors.bottom: picture.bottom
                width: picture.width * 0.07
                visible: root.hinged
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#600a0c13" }
                    GradientStop { position: 0.4; color: "#22e5e7f4" }
                    GradientStop { position: 0.58; color: "#66070911" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            Text {
                anchors.centerIn: picture
                width: picture.width - 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: picture.status === Image.Error || picture.status === Image.Null
                    || (root.decodeAsynchronously && picture.status === Image.Loading)
                text: root.title
                textFormat: Text.PlainText
                font.family: theme.display
                font.pixelSize: 16
                color: theme.ink
            }
        }
    }

    KeyboardAction {
        id: action
        anchors.fill: parent
        enabled: root.available
        accessibleName: root.title
        accessibleDescription: root.available ? "" : qsTr("Vinyl is unavailable")
        focusEnabled: root.tabStop && visible && enabled
        focusOnPointer: false
        focusRadius: 2
        onTriggered: root.triggered()
    }
}
