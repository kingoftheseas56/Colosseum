import QtQuick
import QtQuick.Controls

// A listening session begins with the book jacket and a line of measured audio.
FocusScope {
    id: screen
    objectName: "narrationBuffer"
    required property string title
    required property string author
    required property url cover
    required property int scanned
    required property int buffered
    required property string error
    signal cancel()
    readonly property bool small: width < 620 || height < 520
    readonly property color gold: "#f5cc69"
    Keys.onEscapePressed: screen.cancel()
    onVisibleChanged: if (visible) forceActiveFocus()
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#292226" }
            GradientStop { position: 0.66; color: "#171519" }
            GradientStop { position: 1; color: "#100f12" }
        }
    }
    MouseArea { anchors.fill: parent; onWheel: wheel => wheel.accepted = true }
    Column {
        anchors.centerIn: parent
        width: Math.min(screen.width - 40, 650)
        spacing: screen.small ? 10 : 19
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("READ & LISTEN")
            color: screen.gold
            font { pixelSize: 11; weight: Font.DemiBold; letterSpacing: 4 }
        }
        Item {
            width: parent.width
            height: Math.min(screen.height * .35, 260)
            Item {
                anchors.fill: parent
                Repeater {
                    model: Math.max(0, Math.floor((parent.width-8)/9))
                    Rectangle {
                        required property int index
                        x: 4 + index * 9
                        width: 4
                        radius: 2
                        anchors.verticalCenter: parent.verticalCenter
                        property real d: Math.abs(x - parent.width / 2)
                        height: 3 + jacket.height * (.12 + .35 * Math.abs(Math.sin(index*9.27)))
                            * Math.max(0, 1 - d / (parent.width * .51))
                        color: screen.gold
                        opacity: 0.18
                        SequentialAnimation on opacity {
                            running: screen.visible && !screen.error
                            loops: Animation.Infinite
                            NumberAnimation { to: .52; duration: 600 + index % 7 * 95 }
                            NumberAnimation { to: .08; duration: 740 }
                        }
                    }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: height * .66
                height: parent.height
                color: "#30272a"
                Text { anchors.centerIn: parent; color: screen.gold; font { family: "Georgia"; pixelSize: 44 } text: screen.title.charAt(0) }
                Image {
                    id: jacket
                    anchors.fill: parent
                    source: screen.cover
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                }
                Rectangle { anchors.fill: parent; color: "transparent"; border.color: "#32ffffff" }
            }
        }
        Column {
            width: parent.width
            spacing: 5
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.family: "Georgia"
                font.pixelSize: screen.small ? 26 : 38
                color: "#fff5e5"
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: screen.title
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                color: "#d6c5b7"
                font.pixelSize: 16
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: screen.author
            }
        }
        Rectangle {
            width: Math.min(parent.width,340)
            anchors.horizontalCenter: parent.horizontalCenter
            height: 3
            radius: 2
            color: "#443b39"
            visible: !screen.error
            Rectangle {
                height: parent.height; radius: 2; color: screen.gold
                width: parent.width * Math.min(1, screen.buffered/25)
                Behavior on width { NumberAnimation { duration: 380 } }
            }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.pixelSize: 15
            color: screen.gold
            text: screen.error || (screen.buffered ? qsTr("%1 seconds synced").arg(screen.buffered)
                : screen.scanned ? qsTr("Finding the first passage · %1 seconds checked").arg(screen.scanned)
                : qsTr("Matching the narration to the page…"))
        }
        Button {
            objectName: "skipNarrationBuffer"
            anchors.horizontalCenter: parent.horizontalCenter
            id: back
            text: screen.error ? qsTr("Go back") : qsTr("Cancel")
            implicitWidth: Math.max(108, implicitContentWidth + 36)
            implicitHeight: 42
            onClicked: screen.cancel()
            background: Rectangle {
                radius: height / 2
                color: back.down ? "#594336" : back.hovered ? "#47352b" : "#30272a"
                border.color: back.visualFocus ? screen.gold : "#68574c"
            }
            contentItem: Text {
                text: back.text
                color: "#fff3d9"
                font { pixelSize: 14; weight: Font.DemiBold }
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
}
