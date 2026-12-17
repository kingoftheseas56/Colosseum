// FeaturedCarousel — the world page's draggable spotlight (its signature/hero moment). SwipeView
// gives mouse-drag + flick + snap natively (Electron hand-rolled the pointer math; QML has it built
// in). Each page is a CarouselSlide. Dots keep GOLD as the active accent (doctrine: gold = active)
// and read over ANY cover thanks to a dark backing strip — gold-on-gold art was invisible before.
import QtQuick
import QtQuick.Controls
import QtQuick.Window

Item {
    id: car
    property bool androidHost: Qt.platform.os === "android"
        || !!(car.Window.window && car.Window.window.phonePreviewActive === true)
    property var slides: []
    readonly property bool televisionMode: {
        const w = car.Window.window
        return !!(w && w["televisionMode"] === true)
    }                        // [{ title, blurb, ghost, c1, c2, art?, artKind?, primaryIcon? }]
    property string kicker: "Featured"
    property bool artworkOnly: false
    property bool autoAdvance: false
    property bool preserveSlideDelegates: false
    readonly property bool swiping: view.contentItem && view.contentItem.moving === true
    property string primaryLabel: "Read"
    property string secondaryLabel: "Details"
    property string searchLabel: ""
    property string automationId: ""
    property Component slideDelegate: null
    property string dotAutomationPrefix: ""
    property real dotsBottomMargin: adaptive.phone ? 16 : 26
    property real dotsRightMargin: adaptive.phone ? 16 : 26
    property real dotsLeftMargin: -1   // >= 0 pins the dots to the left edge instead of the right
    signal primaryClicked(int index)
    signal secondaryClicked(int index)
    signal searchClicked(Item invoker)
    function _findKeyboardSectionCoordinator() {
        for (var node = car.parent; node; node = node.parent) {
            if (node.keyboardSectionCoordinator !== undefined && node.keyboardSectionCoordinator)
                return node.keyboardSectionCoordinator
        }
        return null
    }
    property var keyboardSectionCoordinator: _findKeyboardSectionCoordinator()

    function focusSlides(reason) {
        const target = car.televisionMode ? car : view
        target.forceActiveFocus(reason)
    }

    property alias index: view.currentIndex
    property string ambientArtwork: String(slides[index]?.art || "")
    function presentArtwork() {
        if (visible && ambientArtwork && Window.window?.cueArtwork)
            Window.window.cueArtwork(car, ambientArtwork)
    }
    onAmbientArtworkChanged: if (visible) Qt.callLater(presentArtwork)
    onVisibleChanged: if (visible) Qt.callLater(presentArtwork)
    readonly property bool focusWithinCarousel: {
        for (let node = car.Window.window?.activeFocusItem; node; node = node.parent) {
            if (node === car)
                return true
        }
        return false
    }
    property bool keyboardActionNavigation: false
    onFocusWithinCarouselChanged: {
        if (focusWithinCarousel) presentArtwork()
        else keyboardActionNavigation = false
    }

    function syncSlideSlots() {
        if (!preserveSlideDelegates || !slideSlots) return
        if (slideSlots.count > slides.length) slideSlots.remove(slides.length, slideSlots.count - slides.length)
        while (slideSlots.count < slides.length) slideSlots.append({})
    }
    ListModel { id: slideSlots }
    onSlidesChanged: syncSlideSlots()
    onPreserveSlideDelegatesChanged: syncSlideSlots()
    Component.onCompleted: syncSlideSlots()
    width: parent ? parent.width : 800
    AdaptiveLayout {
        id: adaptive
        androidHost: car.androidHost
        viewportWidth: car.width
        viewportHeight: car.Window.window ? car.Window.window.height : 0
        bottomInset: car.Window.window && car.Window.window.browseBottomInset !== undefined
            ? car.Window.window.browseBottomInset : 0
        desktopPresentation: car.androidHost
            && (!car.Window.window || car.Window.window.desktopPresentation !== false)
    }
    readonly property bool narrowPortrait: !!(car.Window.window && car.Window.window.narrowPortrait === true)
    readonly property bool pagerAboveActions: car.narrowPortrait
        && !car.slideDelegate && car.secondaryLabel.length > 0 && car.searchLabel.length === 0
    implicitHeight: car.televisionMode ? 380 : adaptive.heroHeight
    activeFocusOnTab: car.televisionMode && car.slides.length > 0
    Accessible.role: Accessible.List
    Accessible.name: car.kicker
    Theme { id: theme }

    property bool _actionsEnteredFromOuterItem: false

    // The slide owner handles the slide; each delegate supplies its primary action
    // and its Left/Right order. At an action edge, do not run the slide controller.
    function routeSlideKey(event, slideOwner) {
        event.accepted = false
        const slide = view.currentItem
        const origin = car.Window.window?.activeFocusItem
        const actions = (slide?.keyboardActions?.() || []).filter(action => action.visible && action.enabled)
        const index = actions.indexOf(origin)
        if (index >= 0) {
            if (event.key === Qt.Key_Up) {
                // SwipeView is a focus scope and remembers the last button.
                // Focus the slide itself rather than re-entering that child.
                const target = car._actionsEnteredFromOuterItem ? car : slide
                target.forceActiveFocus(Qt.BacktabFocusReason)
                event.accepted = true
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                const left = event.key === Qt.Key_Left
                const next = actions[index + (left ? -1 : 1)]
                if (next) {
                    next.forceActiveFocus(left ? Qt.BacktabFocusReason : Qt.TabFocusReason)
                    event.accepted = true
                }
            }
            return // Down and unhandled lateral edges belong to the page.
        }
        const primary = event.key === Qt.Key_Down ? slide?.keyboardPrimaryAction?.() : null
        if (primary?.visible && primary.enabled) {
            car.keyboardActionNavigation = true
            car._actionsEnteredFromOuterItem = slideOwner === car
            primary.forceActiveFocus(Qt.TabFocusReason)
            event.accepted = true
        } else if (slideOwner === car && event.key === Qt.Key_Space && car.slides.length > 0) {
            car.primaryClicked(view.currentIndex)
            event.accepted = true
        } else {
            featuredKeys.handle(event)
            // A TV carousel entered through focusSlides() uses the outer item,
            // including after changing slides with the collection controller.
            if (slideOwner === car && event.accepted && (event.key === Qt.Key_Left || event.key === Qt.Key_Right))
                car.focusSlides(event.key === Qt.Key_Left ? Qt.BacktabFocusReason : Qt.TabFocusReason)
        }
    }

    Keys.onPressed: (event) => {
        if (car.televisionMode && car.Window.window?.activeFocusItem === car)
            car.routeSlideKey(event, car)
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -5
        radius: 24
        visible: car.televisionMode && car.activeFocus
        color: "transparent"
        border.width: 4
        border.color: theme.gold
        z: 10000
    }

    SwipeView {
        id: view
        objectName: car.automationId.length > 0 ? car.automationId : "featuredCarouselView"
        property bool keyboardReturnOwner: true
        property var keyboardSectionCoordinator: car.keyboardSectionCoordinator
        property var keyboardItemAtIndex: function(index) { return view.itemAt(index) }
        property var keyboardItems: car.slides
        property var keyboardIdentityForIndex: function(index) {
            var slide = car.slides[index]
            var raw = slide && slide.raw
            return raw && raw.id !== undefined ? String(raw.id)
                : (slide && slide.id !== undefined ? String(slide.id) : "")
        }
        property var keyboardIndexForIdentity: function(identity) {
            var wanted = String(identity || "")
            if (!wanted)
                return -1
            for (var i = 0; i < car.slides.length; ++i) {
                if (view.keyboardIdentityForIndex(i) === wanted)
                    return i
            }
            return -1
        }
        property var keyboardRevealIndex: function(index) {
            if (index < 0 || index >= car.slides.length)
                return false
            view.currentIndex = index
            return true
        }
        anchors.fill: parent
        clip: true
        Keys.priority: Keys.AfterItem
        onCurrentIndexChanged: {
            if (activeFocus && car.keyboardSectionCoordinator
                    && car.keyboardSectionCoordinator.clear)
                car.keyboardSectionCoordinator.clear()
        }
        focusPolicy: car.slides.length > 0 ? Qt.TabFocus : Qt.NoFocus
        Keys.onPressed: event => car.routeSlideKey(event, view)
        // The style's internal ListView must not consume arrows before they
        // reach the slide router (or turn an action edge into a slide change).
        Binding {
            target: view.contentItem
            property: "keyNavigationEnabled"
            value: false
            when: view.contentItem instanceof ListView
        }
        Repeater {
            model: car.preserveSlideDelegates ? slideSlots : car.slides
            delegate: car.slideDelegate || houseSlide
        }
    }

    Component {
        id: houseSlide
            CarouselSlide {
                required property int index
                readonly property var modelData: car.slides[index] || ({})
                slide: modelData
                slideIndex: index
                artworkOnly: car.artworkOnly
                shortAndroid: adaptive.shortAndroid
                kicker: car.kicker
                primaryLabel: modelData.cta !== undefined ? modelData.cta : car.primaryLabel
                primaryIcon: modelData.primaryIcon !== undefined ? String(modelData.primaryIcon) : ""
                secondaryLabel: modelData.secondaryLabel !== undefined ? modelData.secondaryLabel : car.secondaryLabel
                onPrimaryClicked: car.primaryClicked(index)
                onSecondaryClicked: car.secondaryClicked(index)
            }
    }

    KeyboardCollectionController {
        id: featuredKeys
        view: view
        orientation: "horizontal"
        count: car.slides.length
        keyboardSectionCoordinator: car.keyboardSectionCoordinator
        onActivated: (index) => car.primaryClicked(index)
    }

    HoverHandler { id: artworkHover; enabled: car.autoAdvance }

    Timer {
        interval: 6500
        repeat: true
        running: car.autoAdvance && car.visible && car.slides.length > 1
                 && !car.activeFocus && !car.keyboardActionNavigation && !car.swiping && !artworkHover.hovered
        onTriggered: view.setCurrentIndex((view.currentIndex + 1) % view.count)
    }

    Loader {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: adaptive.phone ? 16 : 26
        active: car.searchLabel.length > 0 && car.slides.length > 0
        sourceComponent: KeyboardAction {
            id: searchAction
            objectName: car.objectName + "Search"
            width: 44
            height: 44
            focusRadius: width / 2
            accessibleName: car.searchLabel
            onTriggered: car.searchClicked(searchAction)

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Qt.rgba(0, 0, 0, searchAction.interactionActive ? 0.8 : 0.6)
            }

            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                sourceSize.width: 44
                sourceSize.height: 44
                source: "../assets/icons/search.svg"
            }
        }
    }

    // color-agnostic dots: GOLD active on a dark backing strip → reads over any cover
    Rectangle {
        visible: !car.artworkOnly && car.slides.length > 1
        // The carousel can start unallocated, then switch from narrow to desktop.
        // One position binding avoids retaining geometry from the opposite anchor.
        x: car.dotsLeftMargin >= 0 ? car.dotsLeftMargin
            : parent.width - width - car.dotsRightMargin
        y: car.pagerAboveActions ? 16 : parent.height - height - car.dotsBottomMargin
        radius: 999; height: 22; width: dotsRow.implicitWidth + 22
        color: Qt.rgba(0, 0, 0, 0.42)
        Row {
            id: dotsRow
            anchors.centerIn: parent; spacing: 7
            Repeater {
                model: car.slides.length
                delegate: Rectangle {
                    required property int index
                    objectName: car.dotAutomationPrefix.length ? car.dotAutomationPrefix + "_" + index : ""
                    width: index === view.currentIndex ? 22 : 7
                    height: 7; radius: 4
                    color: index === view.currentIndex ? theme.gold : Qt.rgba(1, 1, 1, 0.5)
                    Behavior on width { NumberAnimation { duration: 150 } }
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -4
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: view.currentIndex = index
                    }
                }
            }
        }
    }
}
