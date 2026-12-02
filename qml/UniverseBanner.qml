// Fixed-height, direct-entry tile for the Hall of Universes.
import QtQuick
import "HallArtwork.js" as HallArtwork

Item {
    id: bar

    property var entry: ({})
    property bool highlighted: false
    property bool keyboardSelected: false
    property color baseColor: "#14161d"
    property string spine: ""
    property bool artActive: true
    property bool artRequested: false
    onArtActiveChanged: if (artActive) artRequested = true
    Component.onCompleted: if (artActive) artRequested = true

    readonly property bool compact: width < 550
    readonly property bool reducedMotion: !!(Window.window && Window.window["reducedMotion"] === true)
    readonly property var artworkUrls: artRequested && spine !== ""
                                       ? HallArtwork.urls(spine, typeof Content !== "undefined" ? Content : null)
                                       : ({})
    readonly property bool spineArtReady: spineArt.status === Loader.Ready && spineArt.item.ready
    Accessible.role: Accessible.Button
    Accessible.name: String(entry.name || "")
    Accessible.onPressAction: if (bar.enabled && bar.visible) bar.activated()
    signal hoverEntered()
    signal hoverExited()
    signal activated()

    width: parent ? parent.width : 0
    height: 64

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        radius: 14; clip: true
        color: bar.baseColor
        border.width: 1
        border.color: bar.highlighted ? Qt.rgba(0.94, 0.77, 0.29, 0.65)
                               : Qt.rgba(0.97, 0.97, 0.96, 0.10)
        Behavior on border.color {
            enabled: !bar.reducedMotion
            ColorAnimation { duration: 240 }
        }

        // the world's art, washed dark so the type carries the bar
        Image {
            objectName: "universeLedgerArt"
            anchors.fill: parent
            property string readySource: ""
            onStatusChanged: if (status === Image.Ready) readySource = String(source)
            source: bar.artRequested && !bar.spineArtReady && (bar.visible || readySource === String(bar.entry.banner || ""))
                ? (bar.entry.banner || "") : ""
            asynchronous: true
            cache: true
            sourceSize.width: 1600
            fillMode: Image.PreserveAspectCrop
            opacity: status === Image.Ready ? (bar.highlighted ? 0.55 : 0.30) : 0
            Behavior on opacity {
                enabled: !bar.reducedMotion
                NumberAnimation { duration: 300 }
            }
        }
        Rectangle {
            anchors.fill: parent
            visible: !bar.spineArtReady
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.74) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, bar.highlighted ? 0.45 : 0.28) }
            }
        }

        Text {
            objectName: "universeLedgerName"
            visible: !bar.spineArtReady
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 22
            anchors.verticalCenter: parent.verticalCenter
            text: bar.entry.name || ""
            color: theme.ink
            font.family: theme.display
            font.pixelSize: bar.compact ? 19 : 21
            elide: Text.ElideRight
        }

        Loader {
            id: spineArt
            anchors.fill: parent
            anchors.margins: 1
            active: bar.artRequested && bar.spine !== ""
            visible: bar.spineArtReady
            sourceComponent: {
                switch (bar.spine) {
                case "avatar": return avatarSpine
                case "dcau": return dcauSpine
                case "studio-ghibli": return studioGhibliSpine
                case "the-witcher": return witcherSpine
                case "wizarding-world": return wizardingWorldSpine
                case "dune": return duneSpine
                case "dragon-ball": return dragonBallSpine
                case "jurassic-park": return jurassicParkSpine
                case "westeros": return westerosSpine
                case "middle-earth": return middleEarthSpine
                case "one-piece": return onePieceSpine
                case "naruto": return narutoSpine
                case "percy-jackson": return percyJacksonSpine
                case "james-bond": return jamesBondSpine
                case "star-trek": return starTrekSpine
                case "slough-house": return sloughHouseSpine
                case "sherlock-holmes": return sherlockHolmesSpine
                default: return null
                }
            }
        }
    }

    Component { id: avatarSpine; AvatarHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component {
        id: dcauSpine
        PrintedHallSpine {
            objectName: "dcauHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/dcau/spine.png"
            sourcePixelWidth: 992
            color: "#8d1710"
        }
    }
    Component {
        id: studioGhibliSpine
        PrintedHallSpine {
            objectName: "studioGhibliHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/studio-ghibli/spine.webp"
            sourcePixelWidth: 1680
            color: "#e8d7ad"
        }
    }
    Component {
        id: witcherSpine
        PrintedHallSpine {
            objectName: "witcherHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/the-witcher/spine.webp"
            sourcePixelWidth: 1680
            color: "#391513"
        }
    }
    Component {
        id: wizardingWorldSpine
        PrintedHallSpine {
            objectName: "wizardingWorldHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/wizarding-world/spine.webp"
            sourcePixelWidth: 1680
            color: "#102364"
        }
    }
    Component {
        id: duneSpine
        PrintedHallSpine {
            objectName: "duneHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/dune/spine.png"
            sourcePixelWidth: 1470
            color: "#1a2730"
        }
    }
    Component {
        id: dragonBallSpine
        PrintedHallSpine {
            objectName: "dragonBallHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            assetKey: "assets/universes/hall/dragon-ball/spine.webp"
            sourcePixelWidth: 1680
            color: "#aa1427"
        }
    }
    Component { id: jurassicParkSpine; JurassicParkHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: westerosSpine; WesterosHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: middleEarthSpine; MiddleEarthHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: onePieceSpine; OnePieceHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: narutoSpine; NarutoHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: percyJacksonSpine; PercyJacksonHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: jamesBondSpine; JamesBondHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: starTrekSpine; StarTrekHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: sloughHouseSpine; SloughHouseHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: sherlockHolmesSpine; SherlockHolmesHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: bar.hoverEntered()
        onExited: bar.hoverExited()
        onClicked: bar.activated()
    }

    FocusRing {
        anchors.fill: parent
        radius: 14
        shown: bar.keyboardSelected
    }
}
