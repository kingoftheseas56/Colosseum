pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "WizardingWorldData.js" as Data

FocusScope {
    id: root
    objectName: "wizardingWorldPage"

    property Item backdrop
    property string universeName: "Harry Potter"
    property bool musicAvailable: true
    property bool reducedMotion: false
    property int narrator: 0
    property int picture: -1
    property var openShelf: null
    property Item overlayInvoker: null
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal watchRequested(var item)
    signal bookRequested(var item)
    signal audioRequested(var item)

    readonly property url assetFolder: Qt.resolvedUrl("../assets/universes/wizarding-world/")
    readonly property var books: root.withArtwork(Data.books)
    readonly property var films: root.withArtwork(Data.films)
    readonly property var screens: root.withArtwork(Data.screens)
    readonly property var recordings: root.withArtwork(Data.recordings)
    readonly property var albums: root.withArtwork(Data.albums)
    readonly property var music: root.withArtwork(Data.music)
    readonly property var gallery: root.withArtwork(Data.gallery)
    readonly property var novels: books.filter(book => book.group === "novels")
    readonly property var editions: [
        { key: "stephen-fry", name: "Stephen Fry", label: qsTr("2024 edition"), suffix: "stephen-fry-2024" },
        { key: "stephen-fry", name: "Stephen Fry", label: qsTr("2015 edition"), suffix: "stephen-fry-2015" },
        { key: "jim-dale", name: "Jim Dale", label: qsTr("2015 edition"), suffix: "jim-dale-2015" },
        { key: "full-cast", name: qsTr("Full Cast"), label: qsTr("2025–26 editions"), suffix: "" }
    ]
    readonly property var narration: editions[narrator]
    readonly property var narrated: Data.novelWorks.map(workId => recordings.find(record =>
        record.workId === workId && (narration.suffix ? record.recordingId === narration.suffix
            : !/^(stephen-fry|jim-dale)-/.test(record.recordingId)))).filter(Boolean)

    readonly property var shelves: [
        { key: "scripts", title: qsTr("The Stage Play & Screenplays"), items: bookGroup("scripts") },
        { key: "lore", title: qsTr("Hogwarts Library & Lore"), items: bookGroup("lore") },
        { key: "reference", title: qsTr("Companion Books"), items: bookGroup("reference") },
        { key: "filmVault", title: qsTr("Harry Potter Film Vault"), items: bookGroup("filmVault") },
        { key: "pocketPotters", title: qsTr("Pocket Potters"), items: bookGroup("pocketPotters") },
        { key: "screens", title: qsTr("Series & Screen Specials"), items: screens },
        { key: "recordings", title: qsTr("Companion Audiobooks & Documentaries"),
          items: recordings.filter(record => !Data.novelWorks.includes(record.workId)), square: true },
        { key: "scores", title: qsTr("Additional Scores"), items: music.filter(record => record.browseId), square: true },
        { key: "cues", title: qsTr("Songs & Recordings"), items: music.filter(record => record.videoId), square: true }
    ]

    function asset(name) {
        return !name || name.startsWith("https://") ? name : String(assetFolder) + name
    }

    function withArtwork(entries) {
        return entries.map(entry => Object.assign({}, entry, { cover: asset(entry.cover),
            shelfCover: asset(entry.shelfCover),
            ratingSource: ({ book: "Apple Books", screen: "Cinemeta",
                             audiobook: "AudioSilo", music: "YouTube Music" })[entry.medium] || "" }))
    }

    function bookGroup(group) {
        return books.filter(book => book.group === group)
    }

    function activate(entry) {
        if (entry.medium === "book") bookRequested(entry)
        else if (entry.medium === "screen")
            watchRequested(Object.assign({}, entry, { canonicalSourceId: entry.id }))
        else if (entry.medium === "audiobook" || musicAvailable) audioRequested(entry)
    }

    function stepNarrator(direction) {
        narrator = (narrator + direction + editions.length) % editions.length
    }

    function stepGallery(direction) {
        picture = (picture + direction + gallery.length) % gallery.length
    }

    function takeKeyboardFocus() {
        if (root.visible) backAction.takeKeyboardFocus()
    }

    function showGallery(index) {
        overlayInvoker = root.Window.window?.activeFocusItem || null
        picture = index
        galleryViewer.forceActiveFocus(Qt.PopupFocusReason)
    }

    function closeOverlay() {
        picture = -1
        openShelf = null
        const invoker = overlayInvoker
        overlayInvoker = null
        if (invoker) Qt.callLater(function() { invoker.forceActiveFocus(Qt.PopupFocusReason) })
    }

    function requestEscape() {
        if (picture >= 0 || openShelf) {
            closeOverlay()
            return true
        }
        return false
    }

    function revealSection(target) {
        page.cancelFlick()
        page.contentY = Math.max(0, Math.min(target.mapToItem(page.contentItem, 0, 0).y - 18,
                                             page.contentHeight - page.height))
    }

    Theme { id: theme }

    Rectangle {
        anchors.fill: parent
        color: "#14111a"
        Image {
            anchors.fill: parent
            source: "../assets/wallpaper/sagas/harry-potter.jpg"
            sourceSize.width: 1440
            fillMode: Image.PreserveAspectCrop
            opacity: 0.36
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#5317121b" }
                GradientStop { position: 1; color: "#dd15121b" }
            }
        }
    }

    Item {
        id: chrome
        anchors.top: parent.top
        width: parent.width
        height: 58
        opacity: root.openShelf || root.picture >= 0 ? 0 : 1
        enabled: opacity > 0

        UniverseChromeAction {
            id: backAction
            objectName: "wizardingBack"
            x: 22
            anchors.verticalCenter: parent.verticalCenter
            source: "../assets/icons/lucide/arrow-left.svg"
            accessibleName: qsTr("Back to Universes")
            onTriggered: root.backRequested()
        }
        HouseWindowControls {
            anchors.right: parent.right
            anchors.rightMargin: 26
            anchors.verticalCenter: parent.verticalCenter
            onMinimizeRequested: root.minimizeRequested()
            onFullscreenRequested: root.fullscreenRequested()
            onQuitRequested: root.closeRequested()
        }
    }

    RowIndexSidebar {
        id: indexRail
        anchors.left: parent.left
        anchors.top: chrome.bottom
        anchors.bottom: parent.bottom
        width: collapsed ? closedWidth : openWidth
        z: 1
        enabled: !root.openShelf && root.picture < 0
        pageFlick: page
        backdrop: root.backdrop
        collapsed: root.width < 960
        automationPrefix: "wizardingIndex"
        worldName: qsTr("Harry Potter")
        contextLabel: qsTr("UNIVERSES")
        currentOffset: 40
        rows: [
            { key: "novels", title: qsTr("The novels"), iconSource: "../assets/icons/books.svg", target: novelsSection },
            { key: "films", title: qsTr("Films"), iconSource: "../assets/icons/lucide/list-video.svg", target: filmsSection },
            { key: "audiobooks", title: qsTr("Audiobooks"), iconSource: "../assets/icons/lucide/volume-2.svg", target: audioSection },
            { key: "soundtracks", title: qsTr("Soundtracks"), iconSource: "../assets/icons/music.svg", target: albumsSection },
            { key: "beyond", title: qsTr("Beyond the Saga"), iconText: "✦", target: beyondSection },
            { key: "featured", title: qsTr("Featured"), iconSource: "../assets/icons/play.svg", target: featuredSection },
            { key: "gallery", title: qsTr("Gallery"), iconText: "▧", target: gallerySection },
            { key: "information", title: qsTr("Information"), iconSource: "../assets/icons/lucide/info.svg", target: infoSection }
        ]
        onRowRequested: (target) => root.revealSection(target)
    }

    Flickable {
        id: page
        objectName: "wizardingScroll"
        anchors.left: indexRail.right
        anchors.right: parent.right
        anchors.top: chrome.bottom
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: sections.implicitHeight + 92
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        enabled: !root.openShelf && root.picture < 0
        ScrollBar.vertical: HouseScrollBar { flick: page }

        Column {
            id: sections
            x: page.width < 600 ? 14 : 36
            width: page.width - 2 * x
            spacing: 33

            Text {
                width: parent.width
                text: qsTr("The Wizarding World")
                font.family: theme.display
                font.pixelSize: Math.min(76, Math.max(31, width * 0.072))
                color: "#f5ead6"
                wrapMode: Text.WordWrap
            }
            Column {
                id: novelsSection
                objectName: "wizardingNovelsSection"
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("The novels"); navigable: false }
                WizardingShelves {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 850)
                    entries: root.novels
                    treatment: "book"
                    reducedMotion: root.reducedMotion
                    onItemRequested: entry => root.activate(entry)
                }
            }
            Column {
                id: filmsSection
                objectName: "wizardingFilmsSection"
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Films"); navigable: false }
                WizardingCinema {
                    width: parent.width
                    films: root.films
                    plaster: root.asset(Data.plaster)
                    reducedMotion: root.reducedMotion
                    onFilmRequested: film => root.activate(film)
                }
            }
            Column {
                id: audioSection
                objectName: "wizardingAudiobooksSection"
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Audiobooks"); navigable: false }
                WizardingShelves {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 900)
                    entries: root.narrated
                    firstTile: Component {
                        WizardingNarrator {
                            edition: root.narration
                            portrait: root.asset(Data.voices[root.narration.key])
                            onStepRequested: direction => root.stepNarrator(direction)
                        }
                    }
                    onItemRequested: entry => root.activate(entry)
                }
            }
            Column {
                id: albumsSection
                objectName: "wizardingSoundtracksSection"
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Soundtracks"); navigable: false }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 870)
                    spacing: 12
                    WidgetHeader { title: qsTr("Harry Potter"); navigable: false }
                    WizardingShelves {
                        width: parent.width
                        entries: root.albums.slice(0, 8)
                        available: root.musicAvailable
                        onItemRequested: entry => root.activate(entry)
                    }
                    WidgetHeader { title: qsTr("Fantastic Beasts"); navigable: false }
                    WizardingShelves {
                        width: parent.width
                        entries: root.albums.slice(8)
                        available: root.musicAvailable
                        onItemRequested: entry => root.activate(entry)
                    }
                }
            }
            Column {
                id: beyondSection
                objectName: "wizardingBeyondSection"
                width: parent.width
                spacing: 28
                Text {
                    text: qsTr("Beyond the Saga")
                    color: "#f5ead6"
                    font.family: theme.display
                    font.pixelSize: 36
                }
                Repeater {
                    model: root.shelves
                    delegate: PosterRail {
                        id: catalogueRow
                        required property var modelData
                        objectName: "wizardingRow_" + catalogueRow.modelData.key
                        width: beyondSection.width
                        title: catalogueRow.modelData.title
                        items: catalogueRow.modelData.items
                        visualProfile: "gallery"
                        itemLimit: 8
                        squareArtwork: catalogueRow.modelData.square === true
                        fitArtwork: squareArtwork
                        seeAllAutomationId: catalogueRow.objectName + "SeeAll"
                        seeAllPin: catalogueRow.items.length > catalogueRow.itemLimit
                            || (catalogueRow.items.length > 1 && catalogueRow._fullContentWidth > width)
                            ? catalogueRow.modelData : null
                        onItemRequested: item => root.activate(item)
                        onSeeAllRequested: pin => {
                            root.overlayInvoker = root.Window.window?.activeFocusItem || null
                            root.openShelf = pin
                        }
                    }
                }
            }
            Column {
                id: featuredSection
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Featured"); navigable: false }
                Item {
                    width: parent.width
                    height: Math.min(410, width * 0.57)
                    WizardingArtwork {
                        anchors.fill: parent
                        objectName: "wizardingLatestTeaser"
                        title: qsTr("Watch the latest HBO teaser")
                        artwork: root.asset(Data.feature.cover)
                        onTriggered: Qt.openUrlExternally("https://www.youtube.com/watch?v=" + Data.feature.trailer)
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 40
                        height: 40
                        sourceSize.width: 40
                        source: "../assets/icons/play.svg"
                    }
                }
                WidgetHeader {
                    title: Data.feature.title
                    sub: qsTr("HBO · December 25, 2026")
                    navigable: false
                }
            }
            Column {
                id: gallerySection
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Gallery"); navigable: false }
                WizardingGallery {
                    width: parent.width
                    pictures: root.gallery
                    onPictureRequested: index => root.showGallery(index)
                }
            }
            Column {
                id: infoSection
                width: parent.width
                spacing: 14
                WidgetHeader { title: qsTr("Information"); navigable: false }
                WizardingInformation {
                    width: parent.width
                    facts: [
                        { label: qsTr("Creator"), value: "J.K. Rowling" },
                        { label: qsTr("Books & scripts"), value: String(root.books.length) },
                        { label: qsTr("Films"), value: qsTr("%1 · 2001 to 2022").arg(root.films.length) },
                        { label: qsTr("Television & screen specials"), value: String(root.screens.length) },
                        { label: qsTr("English audio recordings"), value: String(root.recordings.length) },
                        { label: qsTr("Catalogue"), value: "Apple Books · Cinemeta · AudioSilo · YouTube Music" }
                    ]
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        z: 2
        active: root.openShelf !== null
        sourceComponent: Rectangle {
            color: "#19151e"
            TheatreSeeAllPage {
                objectName: "wizardingSeeAll"
                anchors.fill: parent
                pin: root.openShelf
                squareArtwork: pin?.square === true
                fitArtwork: squareArtwork
                pageLoader: (shelf, offset, limit, options, done) => {
                    const end = Math.min(shelf.items.length, offset + limit)
                    done({ items: shelf.items.slice(offset, end), nextCursor: end, hasMore: end < shelf.items.length })
                }
                onBackRequested: root.closeOverlay()
                onItemRequested: item => root.activate(item)
            }
        }
    }

    Rectangle {
        id: galleryViewer
        anchors.fill: parent
        z: 3
        color: "#f4110e16"
        visible: root.picture >= 0
        focus: visible
        Keys.onShortcutOverride: event => {
            if (event.key === Qt.Key_Escape) event.accepted = true
        }
        Keys.onEscapePressed: root.closeOverlay()
        Keys.onLeftPressed: root.stepGallery(-1)
        Keys.onRightPressed: root.stepGallery(1)
        Image {
            anchors.fill: parent
            anchors.margins: 64
            source: root.picture < 0 ? "" : root.gallery[root.picture].cover
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 1080
        }
        UniverseChromeAction {
            objectName: "wizardingGalleryBack"
            x: 23
            y: 23
            source: "../assets/icons/lucide/arrow-left.svg"
            accessibleName: qsTr("Close gallery")
            onTriggered: root.closeOverlay()
        }
        UniverseChromeAction {
            x: 23
            anchors.verticalCenter: parent.verticalCenter
            source: "../assets/icons/lucide/chevron-left.svg"
            accessibleName: qsTr("Previous picture")
            onTriggered: root.stepGallery(-1)
        }
        UniverseChromeAction {
            anchors.right: parent.right
            anchors.rightMargin: 23
            anchors.verticalCenter: parent.verticalCenter
            source: "../assets/icons/lucide/chevron-right.svg"
            accessibleName: qsTr("Next picture")
            onTriggered: root.stepGallery(1)
        }
        Text {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 28
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(600, parent.width - 64)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: theme.ink
            font.family: theme.display
            font.pixelSize: 18
            text: root.picture < 0 ? "" : root.gallery[root.picture].title
        }
    }
}
