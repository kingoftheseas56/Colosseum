import QtQuick
import QtQuick.Window
import QtQuick.Controls
import "../../qml" as App

Window {
    id: win
    visible: true
    width: Qt.application.arguments.includes("compact") ? 420 : 1280
    height: 720
    color: "#111216"
    title: "Colosseum · Manga Cover Flow"
    property var sets: []
    property int group: 0
    property var remembered: ({})
    property string status: ""
    property string fixture: ""
    property string capture: ""

    function changeGroup(next) {
        remembered[group] = flow.currentIndex
        group = next
        flow.selectIndex(remembered[next] || 0, true)
    }
    Component.onCompleted: {
        const args = Qt.application.arguments
        for (const arg of args) {
            if (arg.startsWith("fixture=")) fixture = arg.slice(8)
            if (arg.startsWith("capture=")) capture = arg.slice(8)
        }
        if (!fixture) { status = "Pass fixture=<local catalogue JSON> to load artwork."; return }
        const request = new XMLHttpRequest()
        request.open("GET", fixture)
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE) return
            try { sets = JSON.parse(request.responseText); flow.selectIndex(0, true) }
            catch (error) { status = String(error) }
        }
        request.send()
        if (capture) captureWait.start()
    }

    Flickable {
        anchors.fill: parent
        clip: true
        contentHeight: Math.max(height + 80, content.implicitHeight + 70)
        flickableDirection: Flickable.VerticalFlick
        Column {
            id: content
            width: parent.width
            topPadding: 18
            spacing: 12
            Row {
                spacing: 4
                x: (parent.width - width) / 2
                Repeater {
                    model: win.sets
                    delegate: Button {
                        required property var modelData
                        required property int index
                        text: modelData.title
                        highlighted: win.group === index
                        onClicked: win.changeGroup(index)
                    }
                }
            }
            App.MangaCoverFlow {
                id: flow
                width: parent.width
                height: implicitHeight
                pageColor: win.color
                seriesTitle: win.sets[win.group]?.title || ""
                volumes: win.sets[win.group]?.volumes || []
                allowCoverEdgeSpine: seriesTitle === "Attack on Titan"
                onOpened: index => win.status = "Opened " + seriesTitle + " · Volume " + (index + 1) + " (preview)"
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: win.status
                color: "#dddce1"
            }
        }
    }
    Timer {
        id: captureWait
        interval: 1200; repeat: true
        property int frame: 0
        onTriggered: {
            if (frame === 1) flow.position = .46
            if (frame === 2) flow.selectIndex(flow.count - 1, true)
            const name = ["volume-1", "mid-drag", "final-volume"][frame]
            const size = win.width + "x" + win.height
            if (++frame === 3) stop()
            Qt.callLater(() => win.contentItem.grabToImage(result => {
                const saved = result.saveToFile(win.capture + "/" + size + "-" + name + ".png")
                console.log("Capture", name, saved)
                if (name === "final-volume") Qt.quit()
            }))
        }
    }
}
