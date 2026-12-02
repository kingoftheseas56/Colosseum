pragma ComponentBehavior: Bound
import QtQuick

HallPrintLayout {
    id: art
    objectName: "dexterHallArt"
    required property bool motionEnabled
    franchise: "dexter"
    marks: [
        { piece: "showtime", center: .09, span: .13, height: .62 },
        { piece: "portrait", center: .23, span: .15, height: .89 },
        { piece: "title", center: .50, span: .32, height: .88 },
        { piece: "media", center: .86, span: .23, height: .55 }
    ]

    Item {
        id: liquid
        objectName: "dexterLiquid"
        z: 1
        x: art.width * .024
        width: art.width * .952
        height: art.height * .83
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        property real phase: 0
        NumberAnimation on phase {
            from: 0; to: 1
            duration: 4000
            loops: Animation.Infinite
            running: art.ready && art.visible && art.motionEnabled
        }
        Repeater {
            model: art.compact ? 33 : 67
            delegate: Rectangle {
                required property int index
                readonly property real rise: (liquid.phase * (1 + index % 3) + (index * .61803) % 1) % 1
                readonly property real stream: (index % 3 === 0 ? .73 + .255 * ((index * .439) % 1)
                                                               : (index * .38197) % 1)
                width: (1.9 + (index % 5) * .65) * (.58 + .42 * rise)
                height: width
                radius: width / 2
                x: liquid.width * stream + 2 * Math.sin(rise * 5 + index)
                y: liquid.height * (1 - rise) - height / 2
                opacity: .70 * Math.min(1, rise * 9, (1 - rise) * 15)
                color: "#4d0615"
                border.color: "#e38b81"
                border.width: .7
            }
        }
    }
}
