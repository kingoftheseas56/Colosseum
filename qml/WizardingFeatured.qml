pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root

    required property string textFamily
    required property string title
    required property url artwork
    property string credit: qsTr("HBO ORIGINAL SERIES")
    property string releaseLabel: qsTr("December 25, 2026")
    property bool playbackAvailable: true
    required property real viewportWidth
    signal trailerRequested()
    // Opt-in: each verified trailer carries its own title, local art and video ID.
    // Legacy callers retain their original single-banner API and signal.
    property var trailers: []
    property int trailerIndex: 0
    readonly property var currentTrailer: trailers[trailerIndex] || null
    readonly property string currentTitle: currentTrailer ? currentTrailer.title : title
    readonly property url currentArtwork: currentTrailer ? currentTrailer.cover : artwork
    readonly property string currentCredit: currentTrailer ? (currentTrailer.credit || "") : credit
    readonly property string currentReleaseLabel: currentTrailer ? (currentTrailer.releaseLabel || "") : releaseLabel
    signal featuredTrailerRequested(var video)
    onTrailersChanged: trailerIndex = 0

    readonly property real bannerHeight: Math.min(500, Math.max(290, viewportWidth * 0.38))
    height: banner.y + banner.height
    readonly property real inset: Math.min(53, Math.max(21, viewportWidth * 0.04))
    Theme { id: theme }

    WizardingGroupTabs {
        id: trailerTabs
        width: root.width
        titles: root.trailers.map(item => item.title)
        textFamily: root.textFamily
        currentIndex: root.trailerIndex
        automationPrefix: "wizardingFeaturedTab_"
        onGroupRequested: index => root.trailerIndex = index
    }

    Item {
        id: banner
        y: trailerTabs.visible ? trailerTabs.height + 12 : 0
        width: root.width
        height: root.bannerHeight
        Rectangle {
            anchors.fill: parent
            radius: 13
            color: "#07080e"
        }
        Image {
            anchors.fill: parent
            source: root.currentArtwork
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: Math.min(1600, width * Screen.devicePixelRatio)
            mipmap: true
        }
        Rectangle {
            anchors.fill: parent
            visible: root.viewportWidth > 620
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#e807080e" }
                GradientStop { position: 0.43; color: "#9e07080e" }
                GradientStop { position: 0.83; color: "transparent" }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.34; color: root.viewportWidth > 620 ? "transparent" : "#2807080e" }
                GradientStop { position: 0.95; color: "#ef07080e" }
                GradientStop { position: 1; color: "#f507080e" }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: 13
            color: "transparent"
            border.color: "#2bffffff"
        }
        Column {
            x: root.inset
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.inset
            width: Math.min(524, parent.width - 2 * x)

            Text {
                text: root.currentCredit
                visible: text.length > 0
                color: theme.inkDim
                font.family: root.textFamily
                font.pixelSize: 11
                font.weight: Font.DemiBold
                font.letterSpacing: 3
            }
            Item { width: 1; height: 12 }
            Text {
                width: parent.width
                text: root.viewportWidth >= 1050 && root.currentTitle === "Harry Potter and the Philosopher’s Stone"
                      ? qsTr("Harry Potter\nand the\nPhilosopher’s Stone") : root.currentTitle
                color: theme.ink
                font.family: root.textFamily
                font.pixelSize: Math.min(57, Math.max(28, root.viewportWidth * 0.044))
                lineHeight: 1.05
                wrapMode: Text.WordWrap
            }
            Item { width: 1; height: 8 }
            Text {
                text: root.currentReleaseLabel
                visible: text.length > 0
                color: theme.inkDim
                font.family: root.textFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
            Item { width: 1; height: 19 }
            KeyboardAction {
                id: trailer
                objectName: "wizardingLatestTeaser"
                width: trailerLabel.implicitWidth + 61
                height: 44
                accessibleName: root.currentTrailer ? qsTr("Play trailer: %1").arg(root.currentTitle) : trailerLabel.text
                focusRadius: 22
                enabled: root.playbackAvailable
                opacity: enabled ? 1 : 0.5
                onTriggered: {
                    if (root.currentTrailer) root.featuredTrailerRequested(root.currentTrailer)
                    else root.trailerRequested()
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 22
                    border.color: "#63efcc6c"
                    color: trailer.interactionActive ? "#303241" : "#d61a1b25"
                }
                Text {
                    x: 18
                    anchors.verticalCenter: parent.verticalCenter
                    text: "▶"
                    font.pixelSize: 15
                    color: theme.gold
                }
                Text {
                    id: trailerLabel
                    x: 45
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Play trailer")
                    font.family: root.textFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: theme.ink
                }
            }
        }
    }
}
