// The Hall ledger and authored Tribute gallery share the host page scroller.
import QtQuick
import "collections" as Collections
import "UniverseContentApi.js" as UniverseContent
import "Universes.js" as Universes
import "SagaApi.js" as Saga

Column {
    id: universes
    readonly property int universeContentGeneration: typeof Content !== "undefined" ? (UniverseContent.reload(Content.generation), Content.generation) : 0
    required property Flickable pageFlickable
    property Item backdrop
    property var installed: []
    property bool tabsVisible: true
    property bool androidHost: Qt.platform.os === "android"
    property string currentTab: "universes"
    property int spineHeight: 80

    property Item openingSpine: null
    property bool openingFailed: false

    signal universeRequested(var entry, Item origin, Item spine)
    signal universeRequestFormRequested(Item invoker)
    signal tributeRequested(var entry, Item origin)
    signal revealRequested(Item item)

    readonly property real viewportContentY: pageFlickable ? pageFlickable.contentY : 0
    readonly property real viewportHeight: pageFlickable ? pageFlickable.height : 0
    readonly property bool hallVisible: !tabsVisible || currentTab === "universes"
    readonly property bool galleryVisible: !tabsVisible || currentTab === "tributes"

    Theme { id: theme }

    function showUniverses() {
        currentTab = "universes"
        if (pageFlickable) {
            pageFlickable.cancelFlick()
            const top = mapToItem(pageFlickable.contentItem, 0, 0).y
            pageFlickable.contentY = Math.max(0, Math.min(top - 10, pageFlickable.contentHeight - pageFlickable.height))
        }
        tabs.forceActiveFocus(Qt.TabFocusReason)
    }

    function openingRow(name) {
        if (!visible || !hallVisible) return null
        const index = shown.findIndex(entry => entry.name === name)
        const row = index >= 0 ? ledgerRepeater.itemAt(index) : null
        return row?.openingArtworkInView ? row : null
    }

    function restoreFocus(origin) {
        if (!visible || !enabled)
            return
        if (origin === tributeCarousel && tributeCarousel.visible)
            tributeCarousel.focusSlides(Qt.BacktabFocusReason)
        else if (origin && origin.visible && origin.enabled)
            origin.forceActiveFocus(Qt.BacktabFocusReason)
        else
            tabs.forceActiveFocus(Qt.BacktabFocusReason)
    }

    function focusSectionTabs() {
        tabs.forceActiveFocus(Qt.BacktabFocusReason)
        revealRequested(tabs)
    }

    readonly property var tributes: (universes.universeContentGeneration, Universes.tributes)(universes.installed)

    readonly property var roster: (universes.universeContentGeneration, Universes.worldRoster)(universes.installed)
    readonly property var hallSpines: ({
        "Attack on Titan": { artwork: "attack-on-titan", title: "Attack on Titan" },
        "Avatar: The Last Airbender": { artwork: "avatar", title: "Avatar" },
        "DC Animated Universe": { artwork: "dcau", title: "DCAU" },
        "Studio Ghibli": { artwork: "studio-ghibli", title: "Studio Ghibli" },
        "The Witcher": { artwork: "the-witcher", title: "The Witcher" },
        "Harry Potter": { artwork: "wizarding-world", title: "Wizarding World" },
        "Dexter": { artwork: "dexter", title: "Dexter" },
        "Dune": { artwork: "dune", title: "Dune" },
        "Dragon Ball": { artwork: "dragon-ball", title: "Dragon Ball" },
        "Jurassic Park": { artwork: "jurassic-park", title: "Jurassic Park" },
        "A Song of Ice and Fire": { artwork: "westeros", title: "Westeros" },
        "Lord of the Rings": { artwork: "middle-earth", title: "Middle-earth" },
        "One Piece": { artwork: "one-piece", title: "One Piece" },
        "Naruto": { artwork: "naruto", title: "Naruto" },
        "Percy Jackson": { artwork: "percy-jackson", title: "Percy Jackson" },
        "James Bond": { artwork: "james-bond", title: "James Bond" },
        "Star Wars": { artwork: "star-wars", title: "Star Wars" },
        "Star Trek": { artwork: "star-trek", title: "Star Trek" },
        "Slow Horses": { artwork: "slough-house", title: "Slough House" },
        "Sherlock Holmes": { artwork: "sherlock-holmes", title: "Sherlock Holmes" }
    })
    readonly property var shown: {
        const query = hallSearch.text.trim().toLowerCase()
        return query ? roster.filter(entry => entry.name.toLowerCase().includes(query)
                                               || hallSpines[entry.name]?.title.toLowerCase().includes(query)) : roster
    }
    onShownChanged: {
        universes.hovered = -1
        pile.currentIndex = universes.shown.length > 0 ? 0 : -1
    }

    // A stationary cursor must not warm rows as the page scrolls under it.
    property int hovered: -1              // which banner the pointer is on (-1 = none)
    property bool walking: false
    Timer { id: walkSettle; interval: 260; onTriggered: universes.walking = false }
    Connections {
        target: universes.pageFlickable
        function onContentYChanged() {
            universes.walking = true
            universes.hovered = -1
            walkSettle.restart()
        }
    }

    // ---- WARMING: a banner that is pointed at (hovered, or selected by keyboard) for a
    //      moment has the first posters of its shelves page fetched ahead of the click, so
    //      the page does not open on empty tiles. One universe at a time, shelves pages only;
    //      same sourceSize as the page's tiles, so the decoded image is reused as it is ----
    readonly property var pointedAt: universes.hovered >= 0 ? universes.shown[universes.hovered]
            : (pile.activeFocus && pile.currentIndex >= 0 ? universes.shown[pile.currentIndex] : null)
    property string warming: ""
    onPointedAtChanged: warmDelay.restart()
    Timer {
        id: warmDelay; interval: 320
        onTriggered: if (universes.pointedAt && universes.pointedAt.page === "shelves")
                         universes.warming = universes.pointedAt.name
    }
    Repeater {
        objectName: "universesWarmer"
        model: universes.visible && universes.hallVisible && universes.warming.length ? Saga.shelfImageUrls(universes.warming, 8) : []
        delegate: Image {
            required property string modelData
            source: modelData
            asynchronous: true; cache: true; visible: false
            sourceSize.width: 400
        }
    }

    WorldTabBar {
        id: tabs
        objectName: "homeUniversesTabs"
        width: universes.width
        visible: universes.tabsVisible
        backdrop: universes.backdrop
        track: universes.viewportContentY
        tabPrefix: "homeUniversesTab"
        currentTab: universes.currentTab
        tabModel: [{ key: "universes", label: qsTr("Universes") },
                   { key: "tributes", label: qsTr("Tributes") }]
        onTabRequested: (tab) => universes.currentTab = tab
        Keys.onDownPressed: (event) => {
            event.accepted = true
            if (universes.hallVisible) {
                hallSearch.forceActiveFocus(Qt.TabFocusReason)
                universes.revealRequested(hallSearch)
            } else if (tributeCarousel.visible) {
                tributeCarousel.focusSlides(Qt.TabFocusReason)
                universes.revealRequested(tributeCarousel)
            } else {
                event.accepted = false
            }
        }
    }

    // ---- TRIBUTES — the art pages; the second button goes to the same universe's page ----
    FeaturedCarousel {
        id: tributeCarousel
        objectName: "universesTributeCarousel"
        automationId: "universesTributeCarouselView"
        visible: universes.galleryVisible && universes.tributes.length > 0
        androidHost: universes.androidHost
        kicker: qsTr("Tribute")
        primaryLabel: qsTr("Enter tribute")
        secondaryLabel: qsTr("Browse universe")
        Keys.onUpPressed: (event) => {
            event.accepted = universes.tabsVisible
            if (event.accepted) universes.focusSectionTabs()
        }
        // Keep vertical navigation on the catalogue sections. The heading action
        // remains in the Tab chain.
        Keys.onDownPressed: (event) => {
            event.accepted = hallSearch.visible
            if (event.accepted) {
                hallSearch.forceActiveFocus(Qt.TabFocusReason)
                universes.revealRequested(hallSearch)
            }
        }
        slides: universes.tributes.map(function(t) {
            // one button when the Tribute is the universe's only page (Cosmere)
            const slide = { id: t.extensionId, title: t.name, blurb: t.blurb, ghost: "",
                            c1: "#14161d", c2: "#0c0e11", art: t.banner }
            if (!t.standard) slide.secondaryLabel = ""
            return slide
        })
        onPrimaryClicked: (i) => universes.tributeRequested(universes.tributes[i], tributeCarousel)
        // the same universe's standard page (a Tribute with none shows no second button)
        onSecondaryClicked: (i) => {
            const tribute = universes.tributes[i]
            for (let r = 0; r < universes.roster.length; ++r)
                if (universes.roster[r].extensionId === tribute.extensionId) {
                    universes.universeRequested(universes.roster[r], tributeCarousel, null)
                    return
                }
            universes.universeRequested(tribute, tributeCarousel, null)
        }
    }

    Text {
        visible: universes.tabsVisible && universes.galleryVisible && universes.tributes.length === 0
        width: universes.width
        horizontalAlignment: Text.AlignHCenter
        text: qsTr("No Tributes installed.")
        color: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 14
    }

    // ---- the catalogue heading and request button ----
    Item {
        id: heading
        objectName: "universesHeading"
        visible: universes.hallVisible
        width: parent.width
        height: compact ? headingLabel.height + 4 + headingActions.height
                        : Math.max(headingLabel.height, headingActions.height)
        readonly property bool compact: width < headingMetrics.width + 2 * (headingActions.width + 16)
        TextMetrics {
            id: headingMetrics
            text: headingLabel.text
            font.family: theme.display
            font.pixelSize: 34
        }
        Text {
            id: headingLabel
            objectName: "universesHeadingLabel"
            anchors.horizontalCenter: parent.horizontalCenter
            horizontalAlignment: Text.AlignHCenter
            width: heading.compact ? heading.width : heading.width - 2 * (headingActions.width + 16)
            y: heading.compact ? 0 : (heading.height - height) / 2
            text: qsTr("Hall of Universes")
            wrapMode: Text.WordWrap
            color: theme.ink
            font.family: theme.display
            font.pixelSize: heading.compact ? 28 : 34
        }
        FeedbackActionButton {
            id: headingActions
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            backdrop: universes.backdrop
            track: universes.viewportContentY
            compact: universes.width <= 740
            label: qsTr("Request a Universe")
            iconSource: "../assets/icons/universes-atom.svg"
            iconTile: true
            highlighted: requestAction.interactionActive
            KeyboardAction {
                id: requestAction
                objectName: "requestUniverse"
                readonly property var availableUniverses: universes.roster.map(entry => entry.name)
                anchors.fill: parent
                accessibleName: headingActions.label
                focusRadius: 10
                onTriggered: universes.universeRequestFormRequested(requestAction)
            }
        }
    }

    Collections.CollectionSearchField {
        id: hallSearch
        objectName: "universesSearch"
        visible: universes.hallVisible
        width: Math.min(parent.width, 560)
        anchors.horizontalCenter: parent.horizontalCenter
        placeholderText: qsTr("Search universes")
        onAccepted: if (universes.shown.length)
            universes.universeRequested(universes.shown[0], hallSearch, ledgerRepeater.itemAt(0))
        Keys.onUpPressed: (event) => {
            event.accepted = tributeCarousel.visible
            if (event.accepted) {
                tributeCarousel.focusSlides(Qt.BacktabFocusReason)
                universes.revealRequested(tributeCarousel)
            } else if (universes.tabsVisible) {
                universes.focusSectionTabs()
                event.accepted = true
            }
        }
        // Down from the strip enters the list. The list is one region far taller than the
        // window, which the page's spatial router cannot land on its own, so the strip
        // hands over by name: bring the top of the list into view, then give it the focus.
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Down && universes.shown.length > 0) {
                universes.enterLedger()
                event.accepted = true
            }
        }
    }
    function enterLedger() {
        const flick = universes.pageFlickable
        if (!flick) return
        const top = pile.mapToItem(flick.contentItem, 0, 0).y
        const maxY = Math.max(0, flick.contentHeight - flick.height)
        // leave the strip on screen above the first banner
        if (top - flick.contentY > flick.height * 0.5)
            flick.contentY = Math.min(maxY, Math.max(0, top - flick.height * 0.35))
        pile.forceActiveFocus(Qt.TabFocusReason)
    }

    // ---- THE UNIVERSES — one large banner each, alphabetical ----
    Rectangle {
        id: ledgerSurface
        objectName: "universesLedgerSurface"
        visible: universes.hallVisible
        width: parent.width
        height: pile.implicitHeight + 2 * inset
        readonly property int inset: width < 550 ? 16 : 24
        radius: 20
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.08, 0.085, 0.10, 0.90) }
            GradientStop { position: 1.0; color: Qt.rgba(0.025, 0.028, 0.04, 0.94) }
        }
        border.width: 1
        border.color: theme.edgeSubtle

        Column {
            id: pile
            objectName: "universesLedger"     // one keyboard focus region (the Hall's own law)
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: ledgerSurface.inset
            spacing: 24

            property int currentIndex: universes.shown.length > 0 ? 0 : -1
            focusPolicy: universes.shown.length > 0 ? Qt.TabFocus : Qt.NoFocus
            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Up && currentIndex === 0 && universes.tabsVisible) {
                    hallSearch.forceActiveFocus(Qt.BacktabFocusReason)
                    universes.revealRequested(hallSearch)
                    event.accepted = true
                } else {
                    ledgerNav.handle(event)
                }
            }

            Repeater {
                id: ledgerRepeater
                model: universes.shown
                delegate: UniverseBanner {
                    id: bar
                    required property var modelData
                    required property int index
                    height: universes.spineHeight
                    entry: bar.modelData
                    spine: universes.hallSpines[bar.modelData.name]?.artwork || ""
                    baseColor: Universes.configFor(bar.modelData.name).c1 || "#14161d"
                    // Repeater creates the whole ledger; request art only around the page viewport.
                    property bool artLayoutReady: false
                    Component.onCompleted: Qt.callLater(function() {
                        if (!bar || !pile) return
                        pile.forceLayout()
                        bar.artLayoutReady = true
                    })
                    readonly property real artTop: {
                        universes.y; ledgerSurface.y; pile.y; bar.y
                        return universes.pageFlickable
                            ? bar.mapToItem(universes.pageFlickable.contentItem, 0, 0).y : 0
                    }
                    artActive: bar.artLayoutReady && ledgerSurface.visible && universes.viewportHeight > 0
                               && bar.artTop + bar.height >= universes.viewportContentY - bar.height - pile.spacing
                               && bar.artTop <= universes.viewportContentY + universes.viewportHeight + bar.height + pile.spacing
                    inOpeningViewport: ledgerSurface.visible && universes.viewportHeight > 0
                        && bar.artTop + bar.height - 24 >= universes.viewportContentY
                        && bar.artTop + bar.height <= universes.viewportContentY + universes.viewportHeight
                    hasOpeningCaptionSpace: bar.artTop + bar.height + 23
                        <= universes.viewportContentY + universes.viewportHeight
                    opening: universes.openingSpine === bar
                    subduedForOpening: !!universes.openingSpine && !universes.openingFailed
                        && universes.openingSpine.openingArtworkInView && !opening
                    openingFailed: universes.openingFailed
                    keyboardSelected: pile.activeFocus && pile.currentIndex === bar.index
                    highlighted: universes.hovered >= 0 ? universes.hovered === bar.index : bar.keyboardSelected
                    onHoverEntered: if (!universes.walking && !ledgerNav.keyboardRecentlyMoved)
                                        universes.hovered = bar.index
                    onHoverExited: if (universes.hovered === bar.index) universes.hovered = -1
                    onActivated: {
                        pile.currentIndex = bar.index
                        universes.universeRequested(bar.modelData, pile, bar)
                    }
                }
            }

            Text {
                visible: universes.shown.length === 0
                text: qsTr("No matching universes.")
                color: theme.inkDim
                font.family: theme.ui; font.pixelSize: 14
                topPadding: 24; bottomPadding: 24
            }

            // Up/Down walk the pile, Enter opens; an arrow at either end stays unaccepted so
            // WorldPage's spatial router can move focus off the list (the Hall's own contract).
            KeyboardCollectionController {
                id: ledgerNav
                view: pile
                orientation: "vertical"
                count: universes.shown.length
                onKeyboardRecentlyMovedChanged: if (keyboardRecentlyMoved) universes.hovered = -1
                // the pile scrolls with WorldPage's ONE page scroller — keep the landed bar
                // inside it (the Hall's own reveal math, mapped into the page's contentItem)
                positionIndexFn: function(index) {
                    const item = ledgerRepeater.itemAt(index)
                    const flick = universes.pageFlickable
                    if (!item || !flick) return
                    const top = item.mapToItem(flick.contentItem, 0, 0).y
                    const bottom = top + item.height
                    const maxY = Math.max(0, flick.contentHeight - flick.height)
                    if (top < flick.contentY) flick.contentY = Math.max(0, top)
                    else if (bottom > flick.contentY + flick.height)
                        flick.contentY = Math.min(maxY, bottom - flick.height)
                }
                onActivated: (index) => {
                    if (index >= 0 && index < universes.shown.length)
                        universes.universeRequested(universes.shown[index], pile, ledgerRepeater.itemAt(index))
                }
            }
        }
    }
}
