// CarouselSlide — renders ONE featured slide as a rounded card: real art (manga AniList banner =
// full-bleed wide; comic iTunes poster = native rounded gradient backdrop + crisp poster on right),
// a left scrim, copy, and the ghost medium marker. Used as a SwipeView page by FeaturedCarousel.
import QtQuick
import QtQuick.Effects
import QtQuick.Controls
import QtQuick.Window

Item {
    id: slideRoot
    property bool artworkOnly: false
    objectName: "featuredSlide_" + slideIndex
    property var slide: ({})                 // { title, blurb, ghost, c1, c2, art?, artKind?, primaryIcon? }
    property int slideIndex: -1
    property string kicker: "Featured"
    property string primaryLabel: "Read"
    property string primaryIcon: ""
    property string secondaryLabel: "Details"
    property bool shortAndroid: false
    function keyboardPrimaryAction() { return primaryKeyboard }
    function keyboardActions() { return [primaryKeyboard, secondaryKeyboard] }
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || !!(slideRoot.Window.window && slideRoot.Window.window.androidHost === true)
        viewportHeight: slideRoot.Window.window ? slideRoot.Window.window.height : 0
    }
    readonly property bool narrowPortrait: !!(slideRoot.Window.window && slideRoot.Window.window.narrowPortrait === true)
    signal primaryClicked()
    signal secondaryClicked()

    readonly property bool isPoster: slide.artKind !== undefined && slide.artKind === "poster"
    readonly property bool isSquare: slide.artKind !== undefined && slide.artKind === "square"
    readonly property bool hasInsetArt: slideRoot.isPoster || slideRoot.isSquare
    readonly property bool qualifiedArt: slideRoot.slide.qualifiedArt === true
    readonly property bool fittedInset: slideRoot.hasInsetArt && slideRoot.qualifiedArt
    readonly property bool insetVisible: slideRoot.hasInsetArt && (slideRoot.fittedInset || !slideRoot.narrowLayout)
    readonly property bool directBleed: slideRoot.softwareArtwork && (slideRoot.artworkOnly || slideRoot.qualifiedArt)
    readonly property bool narrowLayout: slideRoot.width < 600
    readonly property bool softwareArtwork: GraphicsInfo.api === GraphicsInfo.Software
    readonly property bool televisionMode: {
        const w = slideRoot.Window.window
        return !!(w && w["televisionMode"] === true)
    }
    readonly property bool compactCopy: slideRoot.height < 360 || slideRoot.narrowLayout
    readonly property real progressFraction: {
        const value = Number(slideRoot.slide.progressFraction || 0)
        return isFinite(value) ? Math.max(0, Math.min(1, value)) : 0
    }
    readonly property bool extendedCopy: !!slideRoot.slide.logo || !!slideRoot.slide.metadataText || slideRoot.progressFraction > 0
    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        radius: 20; clip: true
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: slideRoot.slide.c1 !== undefined ? slideRoot.slide.c1 : "#241433" }
            GradientStop { position: 1; color: slideRoot.slide.c2 !== undefined ? slideRoot.slide.c2 : "#120b1a" }
        }
        border.width: 1; border.color: theme.edge

        Loader {
            anchors.fill: parent
            active: slideRoot.artworkOnly && slideRoot.SwipeView.isCurrentItem
                && !slideRoot.softwareArtwork && !!slideRoot.slide.art
            sourceComponent: Item {
                Image {
                    id: bannerBleed
                    anchors.fill: parent
                    source: slideRoot.slide.art
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: bannerBleed
                    visible: bannerBleed.status === Image.Ready
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 0.85
                    blurMax: 56
                    brightness: -0.30
                    maskEnabled: true
                    maskSource: artMask
                }
            }
        }

        Image {
            id: artRaw
            objectName: slideRoot.slideIndex >= 0 ? "featuredBleedArt_" + slideRoot.slideIndex : ""
            anchors.fill: parent
            property string readySource: ""
            onStatusChanged: if (status === Image.Ready) readySource = String(source)
            source: (!slideRoot.hasInsetArt || (slideRoot.isSquare && !slideRoot.insetVisible))
                && (slideRoot.qualifiedArt || slideRoot.visible || readySource === String(slideRoot.slide.art)) ? slideRoot.slide.art || "" : ""
            asynchronous: true; cache: true
            fillMode: slideRoot.artworkOnly || slideRoot.isSquare
                ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            verticalAlignment: slideRoot.artworkOnly ? Image.AlignVCenter : Image.AlignTop
            visible: slideRoot.directBleed
        }
        Item {
            id: artMask
            anchors.fill: parent; visible: false; layer.enabled: true
            Rectangle { anchors.fill: parent; radius: 20; color: "white" }
        }
        // manga wide banner: full-bleed, rounded by the mask
        MultiEffect {
            anchors.fill: parent
            source: artRaw
            maskEnabled: true; maskSource: artMask
            visible: !slideRoot.directBleed && !slideRoot.insetVisible
            opacity: !slideRoot.insetVisible && artRaw.status === Image.Ready ? 1 : 0
            Behavior on opacity { enabled: !slideRoot.qualifiedArt; NumberAnimation { duration: 300 } }
        }
        // comic poster: native rounded gradient vignette (NO blur → clean corners)…
        Rectangle {
            anchors.fill: parent; radius: 20
            visible: slideRoot.isPoster
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0;   color: Qt.rgba(0, 0, 0, 0.45) }
                GradientStop { position: 0.6; color: Qt.rgba(0, 0, 0, 0.12) }
                GradientStop { position: 1;   color: Qt.rgba(0, 0, 0, 0.45) }
            }
        }
        // …with the crisp poster stood on the right
        Image {
            id: insetArt
            objectName: slideRoot.slideIndex >= 0 ? "featuredInsetArt_" + slideRoot.slideIndex : ""
            visible: slideRoot.insetVisible
            property string readySource: ""
            onStatusChanged: if (status === Image.Ready) readySource = String(source)
            source: slideRoot.hasInsetArt && (slideRoot.qualifiedArt || slideRoot.visible || readySource === String(slideRoot.slide.art)) ? slideRoot.slide.art || "" : ""
            asynchronous: true; cache: true
            anchors.right: parent.right; anchors.rightMargin: slideRoot.fittedInset && slideRoot.narrowLayout ? 20 : 56
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: slideRoot.fittedInset ? -10 : 0
            height: parent.height - (slideRoot.fittedInset ? 80 : 44)
            width: slideRoot.fittedInset ? Math.min(parent.width * 0.34, height * (slideRoot.isSquare ? 1.12 : 0.88))
                : height * (slideRoot.isSquare ? 1 : 0.66)
            fillMode: Image.PreserveAspectFit
            sourceSize: slideRoot.qualifiedArt
                ? (String(source).startsWith("image://vaultbookcover/") ? Qt.size(720, 960) : Qt.size(0, 0))
                : Qt.size(slideRoot.isSquare ? 480 : 320, 480)
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { enabled: !slideRoot.qualifiedArt; NumberAnimation { duration: 300 } }
        }

        // left darkening wash so copy reads over ANY art
        Rectangle {
            anchors.fill: parent; radius: parent.radius
            visible: !slideRoot.artworkOnly && !slideRoot.fittedInset
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0;    color: Qt.rgba(0, 0, 0, 0.78) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.30) }
                GradientStop { position: 1;    color: Qt.rgba(0, 0, 0, 0.0) }
            }
        }
        // ghost medium marker
        Text {
            visible: !slideRoot.artworkOnly && !slideRoot.narrowLayout
            text: slideRoot.slide.ghost !== undefined ? slideRoot.slide.ghost : ""
            color: Qt.rgba(1, 1, 1, 0.06)
            font.family: theme.display; font.bold: true; font.pixelSize: 150
            anchors.right: parent.right; anchors.rightMargin: 40
            anchors.top: parent.top; anchors.topMargin: -30
        }
        KeyboardAction {
            objectName: slideRoot.SwipeView.isCurrentItem ? "extensionsFeaturedTribute" : ""
            anchors.fill: parent
            visible: slideRoot.artworkOnly && slideRoot.SwipeView.isCurrentItem
            focusEnabled: false
            showFocusFrame: false
            accessibleName: qsTr("Open %1 tribute").arg(slideRoot.slide.title || "")
            onTriggered: slideRoot.primaryClicked()
        }
        // copy
        Column {
            id: copyColumn
            visible: !slideRoot.artworkOnly
            objectName: "featuredCopy_" + slideRoot.slideIndex
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: slideRoot.shortAndroid ? adaptive.heroCopyInset : (slideRoot.televisionMode ? 52 : (slideRoot.narrowLayout ? 20 : 42))
            anchors.bottomMargin: slideRoot.shortAndroid ? adaptive.heroCopyInset : (slideRoot.televisionMode ? 48 : (slideRoot.narrowLayout ? 22 : 42))
            width: Math.min(slideRoot.televisionMode ? 680 : 560,
                            (slideRoot.fittedInset || slideRoot.shortAndroid && slideRoot.insetVisible)
                                ? Math.max(0, insetArt.x - anchors.leftMargin - adaptive.heroCoverCopyGap)
                                : parent.width - (slideRoot.televisionMode ? 104 : (slideRoot.narrowLayout ? 40 : 84)))
            spacing: slideRoot.compactCopy ? 8 : (slideRoot.televisionMode ? 12 : 10)
            Text { id: kickerText; text: slideRoot.kicker.toUpperCase(); color: theme.gold
                visible: text.length > 0
                font.family: theme.ui; font.pixelSize: slideRoot.televisionMode ? 13 : 11; font.letterSpacing: 3 }
            Image {
                id: titleLogo
                objectName: "featuredLogo_" + slideRoot.slideIndex
                width: Math.min(320, copyColumn.width)
                height: slideRoot.compactCopy ? 58 : 68
                source: slideRoot.slide.logo || ""
                sourceSize.width: 640
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                asynchronous: true
                visible: status === Image.Ready && (!slideRoot.slide.brightLogo || !slideRoot.softwareArtwork)
                layer.enabled: visible && !!slideRoot.slide.brightLogo
                layer.effect: MultiEffect {
                    colorization: 0.76
                    colorizationColor: "white"
                }
                Accessible.name: slideRoot.slide.title || ""
            }
            Text { id: titleText; text: slideRoot.slide.title !== undefined ? slideRoot.slide.title : ""
                objectName: "featuredTitle_" + slideRoot.slideIndex
                visible: !titleLogo.visible
                height: slideRoot.shortAndroid || slideRoot.extendedCopy ? Math.min(implicitHeight, Math.max(adaptive.heroMinimumTitleSize,
                    slideRoot.height - (slideRoot.shortAndroid ? adaptive.heroCopyTopInset : 20) - copyColumn.anchors.bottomMargin
                    - (kickerText.visible ? kickerText.height : 0) - (blurbText.visible ? blurbText.height : 0)
                    - (metadataText.visible ? metadataText.height : 0) - (progressRow.visible ? progressRow.height : 0)
                    - heroActions.height - copyColumn.spacing * (1 + (kickerText.visible ? 1 : 0) + (blurbText.visible ? 1 : 0)
                        + (metadataText.visible ? 1 : 0) + (progressRow.visible ? 1 : 0)))) : implicitHeight
                fontSizeMode: slideRoot.shortAndroid || slideRoot.extendedCopy ? Text.Fit : Text.FixedSize
                minimumPixelSize: adaptive.heroMinimumTitleSize
                color: theme.ink; font.family: theme.display
                font.pixelSize: slideRoot.shortAndroid ? adaptive.heroTitleSize : (slideRoot.televisionMode ? 58 : (slideRoot.narrowLayout ? 34 : (slideRoot.compactCopy ? 42 : 50)))
                lineHeight: 0.96; maximumLineCount: 2; elide: Text.ElideRight
                width: parent.width; wrapMode: Text.WordWrap }
            Text {
                id: metadataText
                objectName: "featuredMetadata_" + slideRoot.slideIndex
                text: slideRoot.slide.metadataText || ""
                visible: text.length > 0
                width: parent.width
                color: theme.inkDim
                font.family: theme.ui; font.pixelSize: 13
                elide: Text.ElideRight
            }
            Text { id: blurbText; text: slideRoot.slide.blurb !== undefined ? slideRoot.slide.blurb : ""
                visible: text.length > 0
                color: theme.inkDim; font.family: theme.ui
                font.pixelSize: slideRoot.compactCopy ? 13 : (slideRoot.televisionMode ? 16 : 14)
                maximumLineCount: slideRoot.compactCopy ? 2 : 3; elide: Text.ElideRight
                width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.25 }
            Flow {
                id: heroActions
                objectName: "featuredActions_" + slideRoot.slideIndex
                width: slideRoot.narrowPortrait ? copyColumn.width : undefined
                spacing: 10; topPadding: 6
                Rectangle {
                    radius: slideRoot.televisionMode ? 13 : 11
                    height: slideRoot.televisionMode ? 50 : 42
                    width: slideRoot.primaryIcon.length > 0
                        ? (slideRoot.televisionMode ? 50 : 42)
                        : pl.implicitWidth + (slideRoot.televisionMode ? 44 : (slideRoot.narrowLayout ? 26 : 36)); color: theme.gold
                    Text { id: pl
                        objectName: slideRoot.slideIndex >= 0 ? "featuredPrimaryLabel_" + slideRoot.slideIndex : ""
                        anchors.centerIn: parent; text: slideRoot.primaryLabel; color: "#1a1408"
                        visible: slideRoot.primaryIcon.length === 0
                        font.family: theme.ui; font.pixelSize: slideRoot.televisionMode ? 16 : 14; font.weight: Font.DemiBold }
                    PlayerIcon {
                        objectName: slideRoot.slideIndex >= 0 ? "featuredPrimaryIcon_" + slideRoot.slideIndex : ""
                        anchors.centerIn: parent
                        width: 32; height: 32; iconSize: 20
                        visible: slideRoot.primaryIcon.length > 0
                        kind: slideRoot.primaryIcon
                        ink: "#1a1408"
                        Accessible.ignored: true
                    }
                    MouseArea { anchors.fill: parent;
                        anchors.leftMargin: -adaptive.targetInset(parent.width)
                        anchors.rightMargin: -adaptive.targetInset(parent.width)
                        anchors.topMargin: -adaptive.targetInset(parent.height)
                        anchors.bottomMargin: -adaptive.targetInset(parent.height)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: slideRoot.primaryClicked() }
                    KeyboardAction {
                        id: primaryKeyboard
                        objectName: slideRoot.slideIndex >= 0 ? "featuredPrimaryAction_" + slideRoot.slideIndex : ""
                        anchors.fill: parent
                        anchors.leftMargin: -adaptive.targetInset(parent.width)
                        anchors.rightMargin: -adaptive.targetInset(parent.width)
                        anchors.topMargin: -adaptive.targetInset(parent.height)
                        anchors.bottomMargin: -adaptive.targetInset(parent.height)
                        pointerEnabled: false
                        focusRadius: 11
                        focusPrimary: true
                        accessibleName: slideRoot.primaryLabel
                        onTriggered: slideRoot.primaryClicked()
                    }
                }
                Rectangle {
                    visible: slideRoot.secondaryLabel.length > 0
                    radius: slideRoot.televisionMode ? 13 : 11
                    height: slideRoot.televisionMode ? 50 : 42
                    width: sl.implicitWidth + (slideRoot.televisionMode ? 44 : (slideRoot.narrowLayout ? 26 : 36))
                    color: Qt.rgba(1, 1, 1, 0.10); border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.18)
                    Text { id: sl; anchors.centerIn: parent; text: slideRoot.secondaryLabel; color: theme.ink
                        font.family: theme.ui; font.pixelSize: slideRoot.televisionMode ? 16 : 14; font.weight: Font.Medium }
                    MouseArea { anchors.fill: parent;
                        anchors.leftMargin: -adaptive.targetInset(parent.width)
                        anchors.rightMargin: -adaptive.targetInset(parent.width)
                        anchors.topMargin: -adaptive.targetInset(parent.height)
                        anchors.bottomMargin: -adaptive.targetInset(parent.height)
                        cursorShape: Qt.PointingHandCursor
                        onClicked: slideRoot.secondaryClicked() }
                    KeyboardAction {
                        id: secondaryKeyboard
                        objectName: slideRoot.slideIndex >= 0 ? "featuredSecondaryAction_" + slideRoot.slideIndex : ""
                        anchors.fill: parent
                        anchors.leftMargin: -adaptive.targetInset(parent.width)
                        anchors.rightMargin: -adaptive.targetInset(parent.width)
                        anchors.topMargin: -adaptive.targetInset(parent.height)
                        anchors.bottomMargin: -adaptive.targetInset(parent.height)
                        pointerEnabled: false
                        focusRadius: 11
                        focusEnabled: slideRoot.secondaryLabel.length > 0
                        accessibleName: slideRoot.secondaryLabel
                        onTriggered: slideRoot.secondaryClicked()
                    }
                }
            }
            Row {
                id: progressRow
                objectName: "featuredProgress_" + slideRoot.slideIndex
                visible: slideRoot.progressFraction > 0
                spacing: 10
                Rectangle {
                    id: progressTrack
                    width: Math.min(160, copyColumn.width * 0.4); height: 3; y: 7; radius: 2
                    color: theme.edge
                    Rectangle {
                        objectName: "featuredProgressFill_" + slideRoot.slideIndex
                        width: parent.width * slideRoot.progressFraction; height: 3; radius: 2
                        color: theme.gold
                    }
                }
                Text {
                    width: Math.max(0, copyColumn.width - progressTrack.width - progressRow.spacing)
                    text: slideRoot.slide.progressText || ""
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                    elide: Text.ElideRight
                }
            }
        }
    }
}
