// Direct-entry tile for the Universes list.
import QtQuick
import "HallArtwork.js" as HallArtwork

Item {
    id: bar

    property var entry: ({})
    // Prefer the printed board over the small title, imprint and badge layers.
    readonly property string ambientArtwork: {
        if (spineArtReady) {
            const board = Object.keys(artworkUrls).find(path =>
                /\/(field|board|case|saga-board|paper|cloth-spine|binding|leather)\.(webp|png)$/.test(path))
            if (board) return artworkUrls[board]
        }
        return ledgerArt.status === Image.Ready ? String(ledgerArt.source) : ""
    }
    function presentArtwork() {
        if (ambientArtwork && Window.window?.cueArtwork) Window.window.cueArtwork(bar, ambientArtwork)
    }
    onHighlightedChanged: if (highlighted) presentArtwork()
    onKeyboardSelectedChanged: if (keyboardSelected) presentArtwork()
    onAmbientArtworkChanged: if (highlighted || keyboardSelected) presentArtwork()
    property bool highlighted: false
    property bool keyboardSelected: false
    property color baseColor: "#14161d"
    property string spine: ""
    property bool artActive: true
    property bool inOpeningViewport: false
    property bool hasOpeningCaptionSpace: false
    property bool opening: false
    property bool subduedForOpening: false
    property bool openingFailed: false
    property bool edgeToEdge: false
    property real artworkScale: 1
    property bool artRequested: false
    onArtActiveChanged: if (artActive) artRequested = true
    Component.onCompleted: if (artActive) artRequested = true

    readonly property bool compact: width / artworkScale < 550
    readonly property real surfaceRadius: edgeToEdge ? 0 : 14
    readonly property bool reducedMotion: !!(Window.window && Window.window["reducedMotion"] === true)
    readonly property var artworkUrls: artRequested && spine !== ""
                                       ? HallArtwork.urls(spine, typeof Content !== "undefined" ? Content : null)
                                       : ({})
    readonly property bool spineArtReady: spineArt.status === Loader.Ready && spineArt.item.ready
    readonly property bool openingArtworkInView: inOpeningViewport
        && (spineArtReady || ledgerArt.status === Image.Ready)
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
        visible: bar.spineArtReady
        anchors.top: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 5
        anchors.rightMargin: 5
        height: 7
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.54) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: bar.surfaceRadius; clip: true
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
            id: ledgerArt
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
            // Scale the artwork's existing trim as well as the spine to retain its aspect ratio.
            anchors.margins: bar.artworkScale
            active: bar.artRequested && bar.spine !== ""
            visible: bar.spineArtReady
            sourceComponent: {
                switch (bar.spine) {
                case "attack-on-titan": return attackOnTitanSpine
                case "avatar": return avatarSpine
                case "dexter": return dexterSpine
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
                case "star-wars": return starWarsSpine
                case "star-trek": return starTrekSpine
                case "slough-house": return sloughHouseSpine
                case "sherlock-holmes": return sherlockHolmesSpine
                default: return null
                }
            }
        }
    }

    Component {
        id: dexterSpine
        DexterHallArt {
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            motionEnabled: bar.artActive && !bar.reducedMotion
        }
    }
    Component { id: attackOnTitanSpine; AttackOnTitanHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: avatarSpine; AvatarHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component {
        id: dcauSpine
        HallPrintLayout {
            objectName: "dcauHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            franchise: "dcau"
            marks: [
                { piece: "superman", center: .085, span: .17, narrowCenter: .115, narrowSpan: .23, height: 1, right: true },
                { piece: "steel-title", center: 0.500, span: 0.460, height: 0.93 },
                { piece: "batman", center: .8325, span: .175, height: 1, right: true },
                { piece: "publisher", center: 0.966, span: 0.055, height: 0.57 }
            ]
        }
    }
    Component { id: studioGhibliSpine; StudioGhibliHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: witcherSpine; TheWitcherHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component {
        id: wizardingWorldSpine
        HallPrintLayout {
            objectName: "wizardingWorldHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            franchise: "wizarding-world"
            marks: [
                { piece: "rowling", center: 0.100, span: 0.195, height: 0.82 },
                { piece: "title", center: 0.473, span: 0.325, height: 0.76 },
                { piece: "hogwarts", center: 0.811, span: 0.363, height: 0.90 }
            ]
        }
    }
    Component {
        id: duneSpine
        HallPrintLayout {
            objectName: "duneHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            franchise: "dune"
            marks: [
                { piece: "herbert", center: 0.086, span: 0.125, height: 0.89 },
                { piece: "d", center: 0.376, span: 0.093, height: 0.86 },
                { piece: "u", center: 0.458, span: 0.092, height: 0.86 },
                { piece: "n", center: 0.543, span: 0.092, height: 0.86 },
                { piece: "e", center: 0.625, span: 0.093, height: 0.86 },
                { piece: "ace", center: 0.943, span: 0.081, height: 0.63 }
            ]
        }
    }
    Component {
        id: dragonBallSpine
        HallPrintLayout {
            objectName: "dragonBallHallArt"
            compact: bar.compact
            artworkUrls: bar.artworkUrls
            franchise: "dragon-ball"
            marks: [
                { piece: "jump", center: 0.055, span: 0.090, height: 0.79 },
                { piece: "title", center: 0.245, span: 0.275, height: 0.83 },
                { piece: "toriyama", center: 0.455, span: 0.120, height: 0.73 },
                { piece: "shenron", center: 0.711, span: 0.365, height: 0.92 },
                { piece: "viz", center: 0.949, span: 0.070, height: 0.73 }
            ]
        }
    }
    Component { id: jurassicParkSpine; JurassicParkHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: westerosSpine; WesterosHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: middleEarthSpine; MiddleEarthHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: onePieceSpine; OnePieceHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: narutoSpine; NarutoHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: percyJacksonSpine; PercyJacksonHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: jamesBondSpine; JamesBondHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
    Component { id: starWarsSpine; StarWarsHallArt { compact: bar.compact; artworkUrls: bar.artworkUrls } }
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

    Rectangle {
        anchors.fill: parent
        radius: bar.surfaceRadius
        visible: bar.subduedForOpening
        color: "#a20b0c0e"
    }

    UniverseOpeningIndicator {
        objectName: "universeOpeningSpineIndicator"
        anchors.fill: parent
        visible: bar.opening && bar.openingArtworkInView
        universeName: String(bar.entry.name || "")
        failed: bar.openingFailed
        reducedMotion: bar.reducedMotion
        onSpine: true
        captionBelowSpine: bar.hasOpeningCaptionSpace
    }

    FocusRing {
        anchors.fill: parent
        radius: bar.surfaceRadius
        shown: bar.keyboardSelected
    }
}
