pragma ComponentBehavior: Bound
import QtQuick
import "UniverseContentApi.js" as UniverseContent

// A two-film "double feature" bill in a display case, for a franchise's live-action pair
// (from the reviewed Attack on Titan pass). Opt-in labels also allow a mixed-media bill.
Column {
    id: root

    required property string textFamily
    required property var films            // two entries: { title, sign, cover, ... }
    property string billTitle: qsTr("DOUBLE FEATURE!")
    property string footerText: qsTr("TWO FILMS.  BACK TO BACK.")
    property string banner: qsTr("THE 2015 JAPANESE LIVE-ACTION FILMS")
    property string tag: qsTr("JAPANESE LIVE ACTION  /  2015")
    property url wall: UniverseContent.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/cinema-wall.png"),
                                              typeof Content !== "undefined" ? Content : null)
    signal filmRequested(var film)

    spacing: 13
    readonly property color paper: "#fff0ce"
    readonly property color ink: "#191613"
    property color tomato: "#e9412d"
    property color turquoise: "#5bbbc0"
    property color mustard: "#ffd438"

    component BillLoud: Text {
        color: "#191613"
        font.family: root.textFamily
        font.weight: Font.Black
        font.variableAxes: ({ "wght": 900 })
        renderType: Text.QtRendering
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    component BillDots: Canvas {
        property color dotColor: "#241711"
        property real direction: 1
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.clearRect(0, 0, width, height)
            c.fillStyle = dotColor
            for (let y = 2; y < height; y += 7) for (let x = 3; x < width; x += 7) {
                const u = direction > 0 ? x / width : 1 - x / width
                c.globalAlpha = .22 + .34 * u
                c.beginPath(); c.arc(x + ((y / 7 | 0) % 2) * 2.3, y, .48 + 1.42 * u, 0, Math.PI * 2); c.fill()
            }
        }
    }

    Item {
        id: displayCase
        objectName: "universeDoubleFeature"
        width: parent.width
        height: bill.height + inset * 2
        readonly property int inset: width < 590 ? 8 : 13

        Image { anchors.fill: parent; anchors.margins: -14; source: root.wall; fillMode: Image.PreserveAspectCrop; z: -2 }
        Rectangle { anchors.fill: parent; anchors.topMargin: 7; anchors.leftMargin: -5; anchors.rightMargin: -7; color: "#78110b08"; radius: 4 }
        Rectangle {
            anchors.fill: parent; radius: 3; border.color: "#685749"; border.width: 1
            gradient: Gradient {
                GradientStop { position: 0; color: "#756357" }
                GradientStop { position: .045; color: "#352b25" }
                GradientStop { position: .90; color: "#211b17" }
                GradientStop { position: 1; color: "#59473b" }
            }
        }
        Rectangle {
            id: bill
            x: displayCase.inset; y: displayCase.inset
            width: parent.width - 2 * displayCase.inset
            readonly property bool compact: width < 590
            height: mast.height + body.height + foot.height + 22
            color: root.paper
            border.width: 4; border.color: root.ink
            Rectangle { anchors.fill: parent; anchors.margins: 8; color: "transparent"; border.width: 1; border.color: "#684432" }
            Column {
                x: 11; y: 11; width: parent.width - 22; spacing: 0
                Rectangle {
                    id: mast
                    width: parent.width; height: bill.compact ? 97 : 127
                    color: root.paper
                    BillLoud {
                        anchors.horizontalCenter: parent.horizontalCenter; y: 6; height: 20
                        text: root.banner; font.pixelSize: bill.compact ? 10 : 12; font.letterSpacing: bill.compact ? 1 : 2.4
                    }
                    BillLoud {
                        anchors.fill: parent; anchors.topMargin: 24; anchors.bottomMargin: 5; anchors.leftMargin: 8; anchors.rightMargin: 8
                        text: root.billTitle; color: root.tomato
                        font.pixelSize: Math.min(82, width * .088); fontSizeMode: Text.Fit; minimumPixelSize: 20
                        font.italic: true; style: Text.Outline; styleColor: root.ink
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 5; color: root.ink }
                }
                Item {
                    id: body
                    width: parent.width
                    readonly property real g: bill.compact ? 12 : 26
                    readonly property real cardW: (width - 3 * g) / 2
                    readonly property real posterH: Math.min(bill.compact ? 220 : 306, cardW * (bill.compact ? 1.36 : 0.85))
                    height: (bill.compact ? 57 : 75) + posterH + (bill.compact ? 72 : 80)
                    Rectangle { anchors.fill: parent; color: root.tomato; anchors.rightMargin: body.width / 2 }
                    Rectangle { anchors.fill: parent; color: root.turquoise; anchors.leftMargin: body.width / 2 }
                    BillDots { anchors.fill: parent; anchors.rightMargin: body.width / 2; direction: -1 }
                    BillDots { anchors.fill: parent; anchors.leftMargin: body.width / 2; direction: 1 }
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 5; height: parent.height; color: root.ink }
                    Repeater {
                        model: root.films
                        delegate: KeyboardAction {
                            id: panel
                            required property var modelData
                            required property int index
                            objectName: "universeLiveFilm_" + modelData.id
                            x: body.g + index * (body.cardW + body.g); y: bill.compact ? 11 : 13
                            width: body.cardW; height: body.height - y * 2
                            focusRadius: 4
                            accessibleName: modelData.title
                            onTriggered: root.filmRequested(modelData)
                            BillLoud {
                                width: parent.width; height: bill.compact ? 28 : 39
                                text: panel.modelData.sign || ""
                                color: root.paper; style: Text.Outline; styleColor: root.ink
                                font.pixelSize: bill.compact ? 17 : 31; font.italic: true; font.letterSpacing: 1
                                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11
                            }
                            Rectangle {
                                id: frame
                                y: bill.compact ? 36 : 50
                                anchors.horizontalCenter: parent.horizontalCenter
                                height: body.posterH
                                width: Math.min(parent.width - 3, height * 2 / 3)
                                color: root.ink
                                Rectangle { x: 5; y: 6; width: parent.width; height: parent.height; color: "#8216110d"; z: -1 }
                                Rectangle { anchors.fill: parent; anchors.margins: 3; color: root.paper }
                                Image {
                                    anchors.fill: parent; anchors.margins: 6
                                    source: panel.modelData.cover; fillMode: Image.PreserveAspectFit
                                    smooth: true; mipmap: true; asynchronous: true
                                }
                                Rectangle {
                                    anchors.fill: parent; color: "transparent"
                                    border.width: panel.interactionActive ? 3 : 0; border.color: root.mustard
                                }
                            }
                            BillLoud {
                                y: frame.y + frame.height + (bill.compact ? 12 : 14); width: parent.width; height: bill.compact ? 38 : 49
                                text: panel.modelData.title.toUpperCase(); font.pixelSize: bill.compact ? 19 : 33
                                fontSizeMode: Text.Fit; minimumPixelSize: 11; wrapMode: Text.WordWrap
                                color: root.mustard; style: Text.Outline; styleColor: root.ink
                            }
                        }
                    }
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: body.height * .39
                        width: bill.compact ? 48 : 96; height: width
                        Canvas {
                            anchors.fill: parent
                            onPaint: {
                                const c = getContext("2d"); c.clearRect(0, 0, width, height)
                                c.beginPath()
                                for (let i = 0; i < 28; ++i) {
                                    const a = i * Math.PI / 14
                                    const r = width * (i % 2 === 0 ? .485 : .36)
                                    const x = width / 2 + Math.cos(a) * r, y = height / 2 + Math.sin(a) * r
                                    if (i === 0) c.moveTo(x, y); else c.lineTo(x, y)
                                }
                                c.closePath(); c.fillStyle = root.mustard; c.fill()
                                c.strokeStyle = root.ink; c.lineWidth = bill.compact ? 2 : 3; c.stroke()
                            }
                        }
                        BillLoud { anchors.fill: parent; text: qsTr("AND"); font.pixelSize: bill.compact ? 13 : 25; font.italic: true; font.letterSpacing: 1 }
                    }
                }
                Rectangle {
                    id: foot
                    visible: root.footerText.length > 0
                    width: parent.width; height: visible ? (bill.compact ? 54 : 58) : 0
                    color: root.ink
                    BillLoud {
                        anchors.fill: parent; anchors.margins: 8
                        text: root.footerText
                        color: root.paper; font.italic: true; font.pixelSize: bill.compact ? 15 : 23; font.letterSpacing: bill.compact ? 1.4 : 2.6
                    }
                }
            }
        }
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.tag.length > 0
        width: Math.min(268, parent.width); height: visible ? 25 : 0
        radius: 3; color: "#cc211b17"; border.color: "#8c725a"
        BillLoud { anchors.fill: parent; text: root.tag; color: "#dac6aa"; font.pixelSize: 10; font.letterSpacing: 1.4 }
    }
}
