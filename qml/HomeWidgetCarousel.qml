pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import "vinyl" as Vinyl

Item {
    id: carousel
    objectName: "homeWidgetCarousel"

    required property Item backdrop
    property bool active: true
    property bool awaitingLaunch: false
    property real track: 0
    property bool inViewport: true
    property bool reducedMotion: false
    property bool vinylEnabled: false
    property var mangaBooks: []
    property var comicsBooks: []

    signal worldRequested(string world, string section)
    signal audiobookPicked(var book)
    signal genrePicked(string name)
    signal focusEntered(Item item)

    readonly property list<Component> widgets: vinylEnabled
        ? [tankoban, theatre, biblio, vinyl] : [tankoban, theatre, biblio]
    readonly property list<string> widgetWorlds: ["Tankoban", "Theatre", "Biblio", "Vinyl"]
    readonly property var widgetNames: [qsTr("Tankoban"), qsTr("Theatre"), qsTr("Biblio"), qsTr("Vinyl")]
    readonly property int widgetCount: widgets.length
    property int currentIndex: 0
    readonly property string slideArtwork: {
        if (!sceneReady || !inViewport || !scene.item) return ""
        const widget = scene.item
        if (currentIndex === 0) return mangaBooks[2]?.cover || mangaBooks[0]?.cover || comicsBooks[0]?.cover || ""
        if (currentIndex === 1) return widget.stills?.[0]?.art || ""
        if (currentIndex === 2) return widget.chart?.[0]?.cover || widget.audioChart?.[0]?.cover || ""
        return widget.coverUrl ? String(widget.coverUrl(3)) : ""
    }
    onSlideArtworkChanged: if (slideArtwork) Qt.callLater(presentArtwork)
    function presentArtwork() {
        if (slideArtwork && Window.window?.cueArtwork) Window.window.cueArtwork(carousel, slideArtwork)
    }
    readonly property bool portrait: carousel.Window.window?.narrowPortrait === true
    // Hold the outgoing height only until the next portrait slide has loaded.
    property real lastPortraitWidgetHeight: 0
    readonly property real widgetHeight: scene.status === Loader.Ready ? scene.height
        : portrait && lastPortraitWidgetHeight > 0 ? lastPortraitWidgetHeight : (width < 600 ? 235 : 318)
    readonly property bool sceneReady: scene.status === Loader.Ready && scene.item !== null
        && scene.item.visible && scene.item.enabled && scene.item.width > 0 && scene.item.height > 0
    readonly property bool launchReady: active && visible && enabled && width > 0 && height > 0
        && pager.visible && pager.enabled && pager.width > 0
        && (sceneReady || (fallback.visible && fallback.width > 0))
    property bool launchTimedOut: false

    implicitHeight: widgetHeight + pager.height
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("Home widgets")
    onWidgetCountChanged: if (currentIndex >= widgetCount) currentIndex = 0
    onWidgetHeightChanged: {
        if (portrait && scene.status === Loader.Ready && widgetHeight > 0)
            lastPortraitWidgetHeight = widgetHeight
    }
    onPortraitChanged: if (!portrait) lastPortraitWidgetHeight = 0
    onActiveChanged: if (!active) launchTimedOut = false
    onSceneReadyChanged: if (sceneReady) launchTimedOut = false

    function selectAdjacent(step: int, moveFocus: bool): void {
        selectPage((currentIndex + step + widgetCount) % widgetCount, moveFocus)
    }

    // The slide follows the hand, leaves the way it was thrown, and the next one arrives behind it.
    property real slideOffset: 0
    property int slideStep: 0
    property bool slideFocus: false

    function releaseSlide(distance: real): void {
        const step = Math.abs(distance) >= 48 ? (distance < 0 ? 1 : -1) : 0
        if (!step || carousel.reducedMotion) {
            if (step) selectAdjacent(step, scene.activeFocus)
            if (carousel.reducedMotion) slideOffset = 0
            else slideBack.restart()
            return
        }
        slideStep = step
        slideFocus = scene.activeFocus
        slideOut.restart()
    }
    function arriveSlide(): void {
        if (slideStep && !slideOut.running && scene.status !== Loader.Loading) {
            slideStep = 0
            slideBack.restart()
        }
    }

    NumberAnimation {
        id: slideOut
        target: carousel
        property: "slideOffset"
        to: -carousel.slideStep * carousel.width
        duration: 150
        easing.type: Easing.InQuad
        onFinished: {
            carousel.slideOffset = carousel.slideStep * carousel.width * 0.5
            carousel.selectAdjacent(carousel.slideStep, carousel.slideFocus)
            Qt.callLater(carousel.arriveSlide)
        }
    }
    NumberAnimation {
        id: slideBack
        target: carousel
        property: "slideOffset"
        to: 0
        duration: 240
        easing.type: Easing.OutCubic
    }

    function selectPage(index: int, moveFocus: bool): void {
        currentIndex = index
        if (autoAdvance.running)
            autoAdvance.restart()
        if (moveFocus) {
            const control = dots.itemAt(currentIndex)
            if (control)
                control.forceActiveFocus(Qt.ShortcutFocusReason)
        }
    }

    Theme { id: theme }

    HoverHandler { id: carouselHover }
    TapHandler {
        id: carouselPress
        gesturePolicy: TapHandler.DragThreshold
    }

    Timer {
        interval: 900
        running: carousel.active && carousel.awaitingLaunch && !carousel.sceneReady
                 && scene.status !== Loader.Error && !carousel.launchTimedOut
        onTriggered: carousel.launchTimedOut = true
    }

    Timer {
        id: autoAdvance
        objectName: "homeWidgetAutoAdvance"
        interval: 6500
        repeat: true
        // The pager can receive initial keyboard focus. Its buttons survive scene changes.
        // Keep the live scene in place while one of its controls has focus.
        running: carousel.active && carousel.visible && carousel.enabled && carousel.inViewport
            && !carousel.reducedMotion && carousel.widgetCount > 1
            && (scene.status === Loader.Ready || scene.status === Loader.Error)
            // Give the reel its first result before replacing it and cancelling its requests.
            && !(carousel.currentIndex === 1 && scene.item && scene.item.loading && !scene.item.stills.length)
            && !scene.activeFocus && !carouselHover.hovered && !carouselPress.pressed && !swipe.active
            && !carousel.slideStep
        onTriggered: carousel.selectAdjacent(1, false)
    }

    WidgetCarouselScene {
        id: scene
        objectName: "homeWidgetScene"
        anchors.horizontalCenter: carousel.horizontalCenter
        anchors.horizontalCenterOffset: carousel.slideOffset
        onStatusChanged: carousel.arriveSlide()
        width: carousel.currentIndex === 3 ? Math.min(1180, carousel.width) : carousel.width
        active: carousel.active
        sceneComponents: carousel.widgets
        sceneIndex: carousel.currentIndex

        DragHandler {
            id: swipe
            target: null
            enabled: !carousel.slideStep
            yAxis.enabled: false
            onActiveTranslationChanged: if (active) {
                slideBack.stop()
                carousel.slideOffset = carousel.reducedMotion ? 0 : activeTranslation.x
            }
            onGrabChanged: (transition, point) => {
                // The scene moves with the hand, so measure against the window.
                if (transition === PointerDevice.UngrabExclusive)
                    carousel.releaseSlide(point.scenePosition.x - point.scenePressPosition.x)
                else if (transition === PointerDevice.CancelGrabExclusive)
                    carousel.releaseSlide(0)
            }
        }
    }

    KeyboardAction {
        id: fallback
        objectName: "homeWidgetFallbackOpen"
        anchors.horizontalCenter: parent.horizontalCenter
        y: (carousel.widgetHeight - height) / 2
        width: Math.min(carousel.width, fallbackLabel.implicitWidth + 32)
        height: 44
        visible: carousel.active && !carousel.sceneReady
                 && (scene.status === Loader.Error || carousel.launchTimedOut)
        accessibleName: qsTr("Open %1").arg(carousel.widgetNames[carousel.currentIndex])
        onTriggered: carousel.worldRequested(carousel.widgetWorlds[carousel.currentIndex], "")

        Text {
            id: fallbackLabel
            anchors.centerIn: parent
            text: fallback.accessibleName
            color: fallback.interactionActive ? theme.gold : theme.ink
            font.family: theme.ui
            font.pixelSize: 18
        }
    }

    Row {
        id: pager
        anchors.horizontalCenter: parent.horizontalCenter
        y: carousel.widgetHeight
        height: 44
        visible: carousel.active

        Repeater {
            id: dots
            model: carousel.widgetCount
            delegate: KeyboardAction {
                id: dot
                required property int index
                readonly property bool current: index === carousel.currentIndex
                objectName: "homeWidgetPage_" + index
                width: 44
                height: 44
                focusRadius: 15
                focusEnabled: current && visible && enabled
                spaceActivates: true
                accessibleName: qsTr("Show %1 widget").arg(carousel.widgetNames[index])
                Accessible.checkable: true
                Accessible.checked: current
                onTriggered: {
                    carousel.selectPage(index, false)
                    if (activationFocusReason === Qt.MouseFocusReason)
                        forceActiveFocus(Qt.MouseFocusReason)
                }
                onActiveFocusChanged: if (activeFocus) carousel.focusEntered(dot)
                Keys.onLeftPressed: carousel.selectAdjacent(-1, true)
                Keys.onRightPressed: carousel.selectAdjacent(1, true)

                Rectangle {
                    width: dot.current ? 22 : 7
                    height: 7
                    radius: height / 2
                    anchors.centerIn: parent
                    color: dot.current || dot.interactionActive ? theme.gold : theme.inkDim
                    Accessible.ignored: true
                }
            }
        }
    }

    Component {
        id: tankoban
        Bookshelf {
            objectName: "homeWidgetTankoban"
            backdrop: carousel.backdrop
            track: carousel.track
            compactPresentation: true
            mangaBooks: carousel.mangaBooks
            comicsBooks: carousel.comicsBooks
            reducedMotion: carousel.reducedMotion
            onClicked: carousel.worldRequested("Tankoban", "")
            onBookClicked: carousel.worldRequested("Tankoban", "")
        }
    }

    Component {
        id: theatre
        TheatreStrip {
            objectName: "homeWidgetTheatre"
            backdrop: carousel.backdrop
            track: carousel.track
            compactPresentation: true
            driftEnabled: carousel.inViewport && !carousel.reducedMotion
            onClicked: carousel.worldRequested("Theatre", "")
        }
    }

    Component {
        id: biblio
        ReadingDesk {
            backdrop: carousel.backdrop
            track: carousel.track
            compactPresentation: true
            portraitPresentation: carousel.portrait
            onClicked: carousel.worldRequested("Biblio", "")
            onAudiobookPicked: (book) => carousel.audiobookPicked(book)
            onAudiobookBrowseRequested: carousel.worldRequested("Biblio", "audiobooks")
            onGenrePicked: (name) => carousel.genrePicked(name)
        }
    }

    Component {
        id: vinyl
        Vinyl.VinylHomeWidget {
            backdrop: carousel.backdrop
            track: carousel.track
            compactPresentation: true
            inViewport: carousel.inViewport
            reducedMotion: carousel.reducedMotion
            onClicked: carousel.worldRequested("Vinyl", "")
            onFocusEntered: (item) => carousel.focusEntered(item)
        }
    }
}
