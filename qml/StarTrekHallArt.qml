pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: art
    objectName: "starTrekHallArt"
    required property bool compact
    required property var artworkUrls
    Accessible.ignored: true
    readonly property bool ready: silver.status === Image.Ready && delta.status === Image.Ready
        && wordmark.status === Image.Ready && enterprise.status === Image.Ready

    component Print: Image {
        required property string piece
        source: art.artworkUrls["assets/universes/hall/star-trek/" + piece + ".webp"] || ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        mipmap: true
        smooth: true
    }
    Print {
        id: silver
        piece: "silver"
        anchors.fill: parent
        fillMode: Image.Stretch
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#ba393d3f" }
            GradientStop { position: 0.045; color: "#acffffff" }
            GradientStop { position: 0.12; color: "#22ffffff" }
            GradientStop { position: 0.72; color: "transparent" }
            GradientStop { position: 0.92; color: "#40595555" }
            GradientStop { position: 0.96; color: "#9af7f5eb" }
            GradientStop { position: 1; color: "#a63e413f" }
        }
    }
    Rectangle {
        id: leftCompartment
        x: art.width * 0.018
        width: art.width * (art.compact ? 0.12 : 0.145)
        height: art.height * 0.82
        anchors.verticalCenter: parent.verticalCenter
        radius: 3
        color: "#123c4142"
        border.color: "#88797b77"
        Print {
            id: delta
            anchors.centerIn: parent
            width: parent.width * 0.74
            height: parent.height * 0.89
            piece: "delta"
        }
    }
    Rectangle {
        id: plate
        x: art.width * (art.compact ? 0.155 : 0.19)
        width: art.width * (art.compact ? 0.59 : 0.575)
        height: art.height * 0.76
        anchors.verticalCenter: parent.verticalCenter
        radius: 3
        color: "#9b797c79"
        border.color: "#f2f1e9"
        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: 2
            border.color: "#626762"
            gradient: Gradient {
                GradientStop { position: 0; color: "#ba5b605e" }
                GradientStop { position: 0.10; color: "#66686d69" }
                GradientStop { position: 0.34; color: "#4cd0d0c9" }
                GradientStop { position: 0.84; color: "#44ffffff" }
                GradientStop { position: 1; color: "#a8f7f7ed" }
            }
        }
        Print {
            id: wordmark
            piece: "wordmark"
            anchors.centerIn: parent
            width: parent.width * 0.87
            height: parent.height * 0.82
        }
    }
    Print {
        id: enterprise
        piece: "enterprise"
        x: art.width * (art.compact ? 0.761 : 0.785)
        width: art.width * (art.compact ? 0.22 : 0.19)
        height: art.height * 0.78
        anchors.verticalCenter: parent.verticalCenter
    }
}
