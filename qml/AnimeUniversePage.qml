pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "AnimeUniverseData.js" as Anime
import "UniverseContentApi.js" as UniverseContent

// The manga/anime Universe template: the glass-table manga flow, season and film walls, the
// live-action bill, openings and endings, the record shelves (each its own section), Featured and the
// author's-note Information page. A franchise supplies its profile in AnimeUniverseData.js; a
// section without data does not render. A series without seasons shows the house carousel
// instead of the season wall, one live-action series gets a billboard instead of the two-film bill, and
// a manga may offer further editions beside its Cover Flow.
FocusScope {
    id: root
    objectName: "animeUniversePage"

    property Item backdrop
    required property string universeName
    onUniverseNameChanged: root.cancelIndexJump()
    property bool musicAvailable: true
    property bool reducedMotion: false
    property bool compactIndexOpen: false
    onCompactChanged: if (!compact && compactIndexOpen) closeOverlay()
    readonly property bool compact: width < 800
    readonly property real leftGutter: width <= 480 ? 14 : compact ? 24 : 54
    readonly property real rightGutter: compact ? 24 : 64
    readonly property real sectionOffset: compact ? 80 : 96
    readonly property real titleSize: Math.min(75, Math.max(36, width * 0.06))
    readonly property real indexGap: Math.min(36, Math.max(24, width * 0.025))
    readonly property string textFamily: cinzel.status === FontLoader.Ready ? cinzel.name : theme.display
    property var openShelf: null
    property Item overlayInvoker: null
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal watchRequested(var item)
    signal bookRequested(var item)
    signal audioRequested(var item)
    signal trailerRequested(var video)
    signal seriesEntryRequested(var entry)
    signal onePaceEditRequested(var item)

    readonly property var profile: Anime.profiles[universeName] || null
    onProfileChanged: {
        mangaSeriesIndex = 0
        themeIndex = 0
        albumGroupIndex = 0
        openShelf = null
        compactIndexOpen = false
        if (page) page.contentY = 0
    }

    function visual(path) {
        return UniverseContent.visual(path, typeof Content !== "undefined" ? Content : null)
    }
    function assetSource(path) {
        const source = String(path || "")
        return source.startsWith("anime/") ? String(Qt.resolvedUrl("../assets/universes/" + source)) : source
    }
    function asset(path) {
        return visual(assetSource(path))
    }
    function entryCover(entry, source) {
        return UniverseContent.entryCover(entry, source, typeof Content !== "undefined" ? Content : null)
    }
    function volumeCover(volume) {
        const source = assetSource(volume.cover)
        if (source) return visual(source)
        const store = typeof Content !== "undefined" ? Content : null
        const mal = String(root.manga?.malId || "")
        const apple = String(volume.appleId || "")
        const number = String(volume.number || "")
        const appleCover = /^\d+$/.test(apple)
            ? UniverseContent.visual("assets/universes/catalogue/apple-books/" + apple + ".jpg", store, "") : ""
        return !appleCover && /^\d+$/.test(mal) && /^[1-9]\d*$/.test(number)
            ? UniverseContent.visual("assets/universes/catalogue/mal/" + mal + "/volume-" + number + ".jpg", store, "")
            : appleCover
    }
    function entries(list) {
        return (list || []).map(entry => {
            const source = assetSource(entry.cover)
            return Object.assign({}, entry, { cover: entryCover(entry, source), sourceCover: source })
        })
    }

    readonly property var mangaSeries: profile?.manga?.series || []
    property int mangaSeriesIndex: 0
    readonly property var manga: mangaSeries[mangaSeriesIndex] || profile?.manga || null
    readonly property var volumes: (manga?.volumes || []).map(volume =>
        Object.assign({}, volume, { cover: assetSource(volume.cover) }))
    readonly property var seasons: entries(profile?.seasons)
    readonly property var editions: profile?.manga?.editions || []
    // the classic Colosseum carousel for a series without seasons (Hemanth 2026-11-30)
    readonly property var animeSlides: entries(profile?.animeCarousel).map(entry => Object.assign(entry, {
        art: entry.cover, qualifiedArt: true, c1: entry.c1 || "#1b1a20", c2: entry.c2 || "#0d0d10" }))
    readonly property var films: entries(profile?.films)
    readonly property var filmEras: (profile?.filmEras || []).map(group => ({ title: group.title, items: entries(group.items) }))
    readonly property var liveFilms: entries(profile?.live)
    readonly property var novels: entries(profile?.novels)
    readonly property string novelHeading: profile?.novelHeading || qsTr("Light Novels")
    readonly property var themeGroups: profile?.themes || []
    property int themeIndex: 0
    readonly property var themeGroup: themeGroups[themeIndex] || null
    readonly property var openings: entries(themeGroup?.openings || profile?.openings).map(clip => Object.assign(clip, { thumb: clip.cover }))
    readonly property var endings: entries(themeGroup?.endings || profile?.endings).map(clip => Object.assign(clip, { thumb: clip.cover }))
    readonly property var bookends: themeGroup?.bookends || profile?.bookends || ({})
    readonly property var albums: entries(profile?.albums)
    property int albumGroupIndex: 0
    readonly property var albumGroups: profile?.albumGroups || []
    readonly property var displayedAlbums: albumGroups.length > 0
        ? albums.filter(entry => (albumGroups[albumGroupIndex]?.ids || []).includes(entry.id))
        : albums
    readonly property var shelves: (profile?.shelves || []).map(group => Object.assign({}, group, { items: entries(group.items) }))
    readonly property var specials: entries(profile?.specials)
    readonly property var feature: profile?.feature || null
    readonly property var information: profile?.information || null

    // Only the catalogues that supply this Universe's entries, with their verified monochrome marks.
    readonly property var catalogueMarks: ({
        "MyAnimeList": "myanimelist-black.svg", "Cinemeta": "stremio-black.svg",
        "YouTube Music": "youtubemusic-black.svg", "Apple Books": "apple-books-black.svg"
    })
    readonly property var catalogues: {
        const works = seasons.concat(animeSlides, films, liveFilms, novels, albums, specials)
        for (const shelf of shelves) works.push(...shelf.items)
        const sources = new Set(works.map(work => work.ratingSource))
        if (manga) sources.add("MyAnimeList")
        // OP/ED videos route into Vinyl, regardless of the currently selected anime tab.
        const hasThemeClips = group => (group?.openings || []).concat(group?.endings || []).some(clip => clip.videoId)
        if (themeGroups.length ? themeGroups.some(hasThemeClips) : hasThemeClips(profile))
            sources.add("YouTube Music")
        return Object.keys(catalogueMarks).filter(name => sources.has(name))
            .map(name => ({ name: name, mark: visual(Qt.resolvedUrl("../assets/universes/information/" + catalogueMarks[name])) }))
    }

    function activate(entry) {
        if (entry.sourceCover !== undefined)
            entry = Object.assign({}, entry, { cover: entry.sourceCover })
        if (entry.medium === "book") bookRequested(entry)
        else if (entry.medium === "screen")
            watchRequested(Object.assign({}, entry, { id: entry.seriesId || entry.id, canonicalSourceId: entry.seriesId || entry.id }))
        else if (entry.medium === "manga")
            seriesEntryRequested({ provider: "anilist", title: entry.title, malId: entry.malId })
        else if (entry.medium === "onePace") onePaceEditRequested(entry)
        // OP/ED clips are listening choices; only Featured sends trailerRequested.
        else if (musicAvailable) audioRequested(entry)
    }

    // Opens the exact volume in Tankoban.
    function openVolume(number, series) {
        const work = series || manga
        if (!work || !(number > 0)) return
        seriesEntryRequested({ provider: "anilist", title: work.title, malId: work.malId,
                               requestedVolumeNumber: number })
    }

    function openBookend(which) {
        const first = which === "start"
        const work = themeGroup ? (mangaSeries.length
                    ? mangaSeries.find(series => themeGroup.mangaKey
                        ? series.key === themeGroup.mangaKey : series.malId === themeGroup.malId)
                    : (manga?.malId === themeGroup.malId ? manga : null)) : manga
        if (!work) return
        const number = first ? bookends.firstVolume : bookends.lastVolume
        const volumes = work.volumes || []
        openVolume(number || (first ? volumes[0]?.number : volumes[volumes.length - 1]?.number), work)
    }

    function takeKeyboardFocus() {
        if (root.visible) backAction.takeKeyboardFocus()
    }

    function showShelf(pin, invoker) {
        overlayInvoker = invoker || root.Window.window?.activeFocusItem || null
        openShelf = pin
    }

    function closeOverlay() {
        compactIndexOpen = false
        openShelf = null
        const invoker = overlayInvoker
        overlayInvoker = null
        if (invoker) Qt.callLater(function() { invoker.forceActiveFocus(Qt.PopupFocusReason) })
    }

    function requestEscape() {
        if (indexRail.dismissPortraitIndex()) return true
        if (openShelf || compactIndexOpen) {
            closeOverlay()
            return true
        }
        return false
    }

    function shelfIcon(shelf) {
        const medium = shelf.items?.[0]?.medium || ""
        if (medium === "screen")
            return '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>'
        if (medium === "music")
            return '<path d="M9 18V5l12-2v13"/><ellipse cx="6" cy="18" rx="3" ry="2"/><ellipse cx="18" cy="16" rx="3" ry="2"/>'
        return '<path d="M12 6v15M3 18V4c4-1 7 0 9 2 2-2 5-3 9-2v14c-4-1-7 0-9 2-2-2-5-3-9-2z"/>'
    }

    function cancelIndexJump() {
        indexRail?.clearRequestedRow()
        navigation?.stop()
    }

    function revealSection(target, smooth) {
        page.cancelFlick()
        pageGlide.cancelGlide("section")
        navigation.stop()
        const end = Math.max(0, Math.min(target.mapToItem(page.contentItem, 0, 0).y - root.sectionOffset,
                                         page.contentHeight - page.height))
        if (smooth && !root.reducedMotion) {
            navigation.to = end
            navigation.start()
        } else {
            page.contentY = end
        }
    }

    Theme { id: theme }
    FontLoader { source: "../assets/fonts/Switzer-Regular.otf" }
    FontLoader { source: "../assets/fonts/Switzer-Semibold.otf" }
    FontLoader { source: "../assets/fonts/Fraunces-Regular.ttf" }
    FontLoader { id: cinzel; source: "../assets/fonts/cinzel/Cinzel-Variable.ttf" }

    // the franchise backdrop from the reviewed design, held well back behind the shelves
    Item {
        id: pageBackdrop
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#151418" }
        Image {
            objectName: "animeUniverseBackdrop"
            anchors.fill: parent
            source: root.asset(root.profile?.wallpaper)
            fillMode: Image.PreserveAspectCrop
            opacity: 0.40
            asynchronous: true
            sourceSize.width: 1400
        }
        PosterAtmosphere { anchors.fill: parent; universeLighting: true; visible: !root.openShelf }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#e3131418" }
                GradientStop { position: 0.45; color: "#b5131418" }
                GradientStop { position: 1; color: "#69131418" }
            }
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "#99101418" }
                GradientStop { position: 0.36; color: "transparent" }
                GradientStop { position: 1; color: "#e9101013" }
            }
        }
    }

    Item {
        id: chrome
        anchors.top: parent.top
        width: parent.width
        height: 94
        z: 4
        visible: !root.openShelf && !root.compactIndexOpen

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: page.contentY > 4 ? "#f80c0e13" : "#ad0c0e13" }
                GradientStop { position: 0.57; color: page.contentY > 4 ? "#f80c0e13" : "#610c0e13" }
                GradientStop { position: 0.78; color: page.contentY > 4 ? "#990c0e13" : "#230c0e13" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Row {
            x: root.leftGutter
            y: root.compact ? 14 : 23
            spacing: 12

            KeyboardAction {
                id: backAction
                objectName: "animeUniverseBack"
                width: backLabel.implicitWidth + 39
                height: 44
                accessibleName: qsTr("Back to Universes")
                onTriggered: root.backRequested()
                function takeKeyboardFocus() { forceActiveFocus(Qt.TabFocusReason) }

                Image {
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20; height: 20
                    source: "../assets/icons/lucide/chevron-left.svg"
                }
                Text {
                    id: backLabel
                    x: 31
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Back")
                    color: backAction.interactionActive ? theme.gold : theme.ink
                    font.family: theme.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: 15
                }
            }
            KeyboardAction {
                id: indexToggle
                objectName: indexRail.portraitMode ? "" : "animeUniverseIndexToggle"
                visible: root.compact && !indexRail.portraitMode
                width: 66
                height: 44
                accessibleName: qsTr("Open section index")
                onTriggered: {
                    root.overlayInvoker = indexToggle
                    root.compactIndexOpen = true
                    Qt.callLater(() => indexRail.focusCurrentRow())
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 10
                    color: indexToggle.interactionActive ? "#13ffffff" : "transparent"
                }
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Index")
                    font.family: "Switzer"
                    font.pixelSize: 13
                    color: theme.inkDim
                }
            }
        }
        HouseWindowControls {
            anchors.right: parent.right
            anchors.rightMargin: root.leftGutter + 6
            y: root.compact ? 25 : 34
            spacing: root.compact ? 9 : 20
            onMinimizeRequested: root.minimizeRequested()
            onFullscreenRequested: root.fullscreenRequested()
            onQuitRequested: root.closeRequested()
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#8006070b"
        z: 5
        visible: root.compact && root.compactIndexOpen
        TapHandler { onTapped: root.closeOverlay() }
    }

    RowIndexSidebar {
        id: indexRail
        retainRequestedRow: true
        x: root.compact ? 0 : root.leftGutter
        y: root.compact ? 0 : 96
        height: parent.height - y - (root.compact ? 0 : 12)
        openWidth: root.compact ? Math.min(272, root.width * 0.86)
                                : Math.min(210, Math.max(150, root.width * 0.15))
        z: 6
        visible: (portraitMode || !root.compact || root.compactIndexOpen) && !root.openShelf
        pageFlick: page
        portraitHeaderHost: portraitIndexLine
        portraitTriggerName: "animeUniverseIndexToggle"
        topAction: function() { root.cancelIndexJump(); page.cancelFlick(); page.contentY = page.originY }
        backdrop: root.backdrop
        collapsed: false
        Binding on collapsed {
            when: root.compact
            value: false
        }
        worldName: root.universeName
        textFamily: root.textFamily
        contextLabel: ""
        titleTopInset: root.compact ? 20 : 3
        showInlineToggle: !root.compact
        automationPrefix: "animeUniverseIndex"
        currentOffset: root.sectionOffset
        readonly property var availableRows: [
            { key: "manga", title: qsTr("Manga"), iconPaths: '<path d="M12 6v15M3 18V4c4-1 7 0 9 2 2-2 5-3 9-2v14c-4-1-7 0-9 2-2-2-5-3-9-2z"/>', target: mangaSection },
            { key: "anime", title: qsTr("Anime"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>', target: animeSection },
            { key: "films", title: qsTr("Anime Films"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>', target: filmsSection },
            { key: "live", title: qsTr("Live Action"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>', target: liveSection },
            { key: "novels", title: root.novelHeading, iconPaths: '<path d="M4 4h6a2 2 0 0 1 2 2v15a3 3 0 0 0-3-3H4zM20 4h-6a2 2 0 0 0-2 2v15a3 3 0 0 1 3-3h5z"/>', target: novelsSection },
            { key: "themes", title: qsTr("OPs & EDs"), iconPaths: '<rect x="3" y="4" width="18" height="14" rx="2"/><path d="m10 8 5 3-5 3zM8 22h8"/>', target: themesSection },
            { key: "soundtracks", title: qsTr("Soundtracks"), iconPaths: '<path d="M9 18V5l12-2v13"/><ellipse cx="6" cy="18" rx="3" ry="2"/><ellipse cx="18" cy="16" rx="3" ry="2"/>', target: soundtracksSection },
            { key: "specials", title: qsTr("Specials"), iconText: "✦", target: specialsSection },
            { key: "featured", title: qsTr("Featured"), iconPaths: '<rect x="3" y="4" width="18" height="14" rx="2"/><path d="m10 8 5 3-5 3zM8 22h8"/>', target: featuredSection },
            { key: "information", title: qsTr("Author's Note"), iconPaths: '<path d="M12 20h9"/><path d="M16.5 3.5a2.12 2.12 0 0 1 3 3L7 19l-4 1 1-4Z"/>', target: informationSection }
        ]
        // each record shelf (spin-offs, novels, guidebooks...) is a section of its own, named by its
        // shelf; there is no catch-all "Beyond the Saga" (Hemanth 2026-11-30)
        readonly property var shelfRows: root.shelves.map((shelf, i) => ({
            key: "shelf-" + shelf.key, title: shelf.title,
            iconPaths: root.shelfIcon(shelf),
            target: shelfRepeater.count > i ? shelfRepeater.itemAt(i) : null
        }))
        rows: [].concat(...sections.order.map(key => key === "beyond" ? shelfRows
                                     : [availableRows.find(row => row.key === key)])).filter(row => row && row.target)
        onRowRequested: target => {
            root.closeOverlay()
            root.revealSection(target, true)
        }

        Rectangle {
            anchors.fill: parent
            z: -1
            radius: 12
            color: "#262832"
            visible: root.compact && !indexRail.portraitMode
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds }
        }
        UniverseChromeAction {
            visible: root.compact && !indexRail.portraitMode
            anchors.right: parent.right
            anchors.rightMargin: 15
            y: 23
            source: "../assets/icons/lucide/x.svg"
            accessibleName: qsTr("Close section index")
            onTriggered: root.closeOverlay()
        }
    }

    // the main worlds' wheel glide (WorldPage's ScrollGlide): notches pile up and glide out,
    // instead of Qt's raw wheel nudges (Hemanth 2026-11-30: "absolutely tuff to scroll")
    ScrollGlide {
        id: pageGlide
        flick: page
        onWheelInput: root.cancelIndexJump()
    }
    // ...and their keyboard face: Up/Down walk the page's items (or step the page),
    // PageUp/PageDown/Home/End glide. Keys a focused piece leaves unhandled bubble here;
    // an open overlay (shelf, gallery, compact index) keeps the page still underneath.
    KeyboardScrollController { id: pageKeys; flick: page; glide: pageGlide }
    Keys.onPressed: event => {
        if (!page.enabled) return
        const key = event.key
        if (key === Qt.Key_Up || key === Qt.Key_Down
                || (!(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                    && (key === Qt.Key_PageUp || key === Qt.Key_PageDown || key === Qt.Key_Home || key === Qt.Key_End)))
            root.cancelIndexJump()
        if (pageKeys.handle(event)) return
        // from the header (Back, the index rail) there is no card to walk from: step the page
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
            event.accepted = pageKeys.scrollBy(event.key === Qt.Key_Down ? pageKeys.lineStep : -pageKeys.lineStep)
    }
    Keys.onReleased: event => { if (page.enabled) pageKeys.handleRelease(event) }

    Flickable {
        id: page
        objectName: "animeUniverseScroll"
        anchors.fill: parent
        anchors.leftMargin: root.compact ? root.rightGutter : indexRail.x + indexRail.width + root.indexGap
        contentWidth: width
        contentHeight: sections.y + sections.implicitHeight + 96
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        enabled: !root.openShelf && !root.compactIndexOpen
        onMovementStarted: root.cancelIndexJump()
        NumberAnimation {
            id: navigation
            target: page
            property: "contentY"
            duration: 260
            easing.type: Easing.InOutCubic
        }
        ScrollBar.vertical: HouseScrollBar {
            flick: page
            onPressedChanged: if (pressed) root.cancelIndexJump()
        }

        Row {
            id: portraitIndexLine
            y: 83
            readonly property real indexMaxWidth: page.width - root.rightGutter
        }
        Item {
            id: sections
            y: indexRail.portraitMode ? 83 + (portraitIndexLine.height > 0 ? portraitIndexLine.height + 12 : 0)
                : root.compact ? 83 : 104
            width: Math.max(0, page.width - root.rightGutter)
            readonly property real spacing: root.compact ? 48 : 62
            readonly property var targets: ({
                manga: mangaSection, anime: animeSection, films: filmsSection, live: liveSection,
                novels: novelsSection, themes: themesSection, soundtracks: soundtracksSection, specials: specialsSection, beyond: beyondSection,
                featured: featuredSection, information: informationSection
            })
            readonly property var requestedOrder: ["manga", "anime", "films", "live", "novels", "themes",
                                                   "soundtracks", "specials", "beyond", "featured", "information"]
            readonly property var order: requestedOrder.filter(key => targets[key]?.available)
            implicitHeight: offsetFor("") - (order.length ? spacing : 0)
            function offsetFor(key) {
                let offset = franchiseHeading.height + 30
                for (const preceding of order) {
                    if (preceding === key) break
                    offset += targets[preceding].height + spacing
                }
                return offset
            }

            Text {
                id: franchiseHeading
                width: parent.width
                text: root.profile?.title || ""
                color: theme.ink
                font.family: root.textFamily
                font.pixelSize: root.titleSize
                wrapMode: Text.Wrap
                Accessible.role: Accessible.Heading
            }

            Column {
                id: mangaSection
                objectName: "animeUniverseMangaSection"
                readonly property bool available: root.volumes.length > 0
                visible: available
                y: sections.offsetFor("manga")
                width: parent.width
                spacing: 16
                Row {
                    visible: root.mangaSeries.length > 0
                    width: parent.width
                    spacing: 8
                    SectionHeading {
                        id: mangaHeading
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Manga")
                    }
                    WizardingGroupTabs {
                        width: Math.max(0, parent.width - mangaHeading.width - parent.spacing)
                        titles: root.mangaSeries.map(series => series.label)
                        textFamily: theme.ui
                        currentIndex: root.mangaSeriesIndex
                        automationPrefix: "animeUniverseMangaTab_"
                        pickerLabel: qsTr("Manga series")
                        onGroupRequested: index => {
                            if (root.mangaSeriesIndex === index) return
                            root.mangaSeriesIndex = index
                            mangaFlow.position = 0
                            mangaFlow.currentIndex = 0
                        }
                    }
                }
                Row {
                    visible: root.mangaSeries.length === 0 || root.editions.length > 0
                    spacing: 18
                    SectionHeading { visible: root.mangaSeries.length === 0; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Manga") }
                    Repeater {
                        model: root.editions
                        delegate: KeyboardAction {
                            id: edition
                            required property var modelData
                            objectName: "animeUniverseEdition_" + modelData.id
                            anchors.verticalCenter: parent.verticalCenter
                            width: editionLabel.implicitWidth + 28
                            height: 32
                            focusRadius: 16
                            accessibleName: modelData.title
                            onTriggered: root.seriesEntryRequested(edition.modelData)
                            Rectangle {
                                anchors.fill: parent
                                radius: 16
                                color: edition.interactionActive ? "#24ffffff" : "#0fffffff"
                                border.color: edition.interactionActive ? theme.gold : "#2effffff"
                            }
                            Text {
                                id: editionLabel
                                anchors.centerIn: parent
                                text: edition.modelData.label + "  \u203a"
                                color: edition.interactionActive ? theme.gold : theme.ink
                                font.family: theme.ui
                                font.pixelSize: 13
                            }
                        }
                    }
                }
                MangaUniverseCoverFlow {
                    id: mangaFlow
                    objectName: "animeUniverseMangaFlow"
                    width: parent.width
                    height: implicitHeight
                    volumes: root.volumes
                    coverFor: volume => root.volumeCover(volume)
                    seriesTitle: root.manga?.title || ""
                    reducedMotion: root.reducedMotion
                    allowCoverEdgeSpine: true
                    onVolumeRequested: volume => root.openVolume(volume.number)
                }
            }
            Column {
                id: animeSection
                objectName: "animeUniverseAnimeSection"
                readonly property bool available: root.seasons.length > 0 || root.animeSlides.length > 0
                visible: available
                y: sections.offsetFor("anime")
                width: parent.width
                spacing: 20
                SectionHeading { text: root.animeSlides.length > 0 ? qsTr("Anime") : qsTr("Anime \u00b7 TV seasons") }
                Loader {
                    width: parent.width
                    active: root.seasons.length > 0
                    visible: active
                    sourceComponent: WizardingCinema {
                        objectName: "animeUniverseSeasonWall"
                        textFamily: root.textFamily
                        films: root.seasons
                        filmGroups: [{ title: qsTr("TV seasons"), items: root.seasons }]
                        wall: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/cinema-wall.png"))
                        compactWall: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/cinema-wall-compact.png"))
                        viewportHeight: root.height
                        expandedWall: !root.compact && indexRail.collapsed
                        reducedMotion: root.reducedMotion
                        reelWear: true
                        onFilmRequested: film => root.activate(film)
                    }
                }
                FeaturedCarousel {
                    objectName: "animeUniverseCarousel"
                    width: parent.width
                    visible: root.animeSlides.length > 0
                    kicker: qsTr("Anime")
                    primaryLabel: qsTr("Watch")
                    secondaryLabel: qsTr("Details")
                    searchLabel: qsTr("Search Anime")
                    slides: root.animeSlides
                    onPrimaryClicked: index => root.activate(root.animeSlides[index])
                    onSecondaryClicked: index => root.activate(root.animeSlides[index])
                    onSearchClicked: invoker => root.showShelf({
                        title: qsTr("Anime"), items: root.animeSlides, focusSearch: true
                    }, invoker)
                }
            }
            Column {
                id: filmsSection
                objectName: "animeUniverseFilmsSection"
                readonly property bool available: root.films.length > 0
                visible: available
                y: sections.offsetFor("films")
                width: parent.width
                spacing: 20
                SectionHeading { text: qsTr("Anime Films") }
                WizardingCinema {
                    objectName: "animeUniverseFilmWall"
                    width: parent.width
                    textFamily: root.textFamily
                    films: root.films
                    filmGroups: root.filmEras.length ? root.filmEras : [{ title: qsTr("Anime Films"), items: root.films }]
                    wall: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/cinema-wall.png"))
                    compactWall: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/cinema-wall-compact.png"))
                    viewportHeight: root.height
                    expandedWall: !root.compact && indexRail.collapsed
                    reducedMotion: root.reducedMotion
                    onFilmRequested: film => root.activate(film)
                }
            }
            Column {
                id: liveSection
                objectName: "animeUniverseLiveSection"
                readonly property bool available: root.liveFilms.length > 0
                visible: available
                y: sections.offsetFor("live")
                width: parent.width
                spacing: 20
                SectionHeading { text: qsTr("Live Action") }
                Loader {
                    width: parent.width
                    active: root.liveFilms.length > 1
                    visible: active
                    sourceComponent: AnimeDoubleFeature {
                        textFamily: root.textFamily
                        films: root.liveFilms
                        onFilmRequested: film => root.activate(film)
                    }
                }
                Loader {
                    width: parent.width
                    active: root.liveFilms.length === 1
                    visible: active
                    sourceComponent: AnimeLiveShowcase {
                        objectName: "animeUniverseLiveShowcase"
                        textFamily: root.textFamily
                        series: root.liveFilms[0]
                        onTriggered: root.activate(root.liveFilms[0])
                    }
                }
            }
            Column {
                id: novelsSection
                objectName: "animeUniverseNovelsSection"
                readonly property bool available: root.novels.length > 0
                visible: available
                y: sections.offsetFor("novels")
                width: parent.width
                spacing: 20
                SectionHeading { text: root.novelHeading }
                Repeater {
                    model: Math.ceil(root.novels.length / 8)
                    delegate: WizardingBookcase {
                        required property int index
                        objectName: "animeUniverseBookcase_" + index
                        width: novelsSection.width
                        books: root.novels.slice(index * 8, index * 8 + 8)
                        desktopCase: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/bookcase-desktop.png"))
                        compactCase: root.visual(Qt.resolvedUrl("../assets/universes/wizarding-world/bookcase-compact.png"))
                        preserveCovers: true
                        useWorkAuthor: true
                        reducedMotion: root.reducedMotion
                        onBookRequested: entry => root.activate(entry)
                    }
                }
            }
            Column {
                id: themesSection
                objectName: "animeUniverseThemesSection"
                readonly property bool available: root.themeGroups.length
                    ? root.themeGroups.some(group => group.openings?.length || group.endings?.length)
                    : root.openings.length > 0 || root.endings.length > 0
                readonly property bool showOpenings: root.openings.length > 0 || !!root.bookends.firstFront || !!root.bookends.lastFront
                readonly property bool showEndings: root.endings.length > 0 || !!root.bookends.firstBack || !!root.bookends.lastBack
                visible: available
                y: sections.offsetFor("themes")
                width: parent.width
                spacing: 16
                SectionHeading { text: qsTr("Openings & Endings") }
                WizardingGroupTabs {
                    width: parent.width
                    titles: root.themeGroups.map(group => group.label)
                    textFamily: theme.ui
                    currentIndex: root.themeIndex
                    automationPrefix: "animeUniverseThemeTab_"
                    pickerLabel: qsTr("Anime series")
                    onGroupRequested: index => {
                        if (root.themeIndex === index) return
                        root.themeIndex = index
                        openingReel.scrollToStart()
                        endingReel.scrollToStart()
                    }
                }
                SectionHeading { visible: themesSection.showOpenings; text: qsTr("Openings"); font.pixelSize: 19 }
                UniverseThemeReel {
                    id: openingReel
                    objectName: "animeUniverseOpenings"
                    visible: themesSection.showOpenings
                    width: parent.width
                    textFamily: root.textFamily
                    face: "front"
                    clips: root.openings
                    startCover: root.asset(root.bookends.firstFront)
                    endCover: root.asset(root.bookends.lastFront)
                    reducedMotion: root.reducedMotion
                    onClipRequested: clip => root.activate(clip)
                    onCoverRequested: which => root.openBookend(which)
                }
                Item { visible: themesSection.showOpenings && themesSection.showEndings; width: 1; height: 8 }
                SectionHeading { visible: themesSection.showEndings; text: qsTr("Endings"); font.pixelSize: 19 }
                UniverseThemeReel {
                    id: endingReel
                    objectName: "animeUniverseEndings"
                    visible: themesSection.showEndings
                    width: parent.width
                    textFamily: root.textFamily
                    face: "back"
                    clips: root.endings
                    startCover: root.asset(root.bookends.firstBack)
                    endCover: root.asset(root.bookends.lastBack)
                    reducedMotion: root.reducedMotion
                    onClipRequested: clip => root.activate(clip)
                    onCoverRequested: which => root.openBookend(which)
                }
            }
            Column {
                id: soundtracksSection
                objectName: "animeUniverseSoundtracksSection"
                readonly property bool available: root.albums.length > 0
                visible: available
                y: sections.offsetFor("soundtracks")
                width: parent.width
                spacing: 15
                SectionHeading { text: qsTr("Soundtracks") }
                WizardingGroupTabs {
                    width: parent.width
                    textFamily: root.textFamily
                    titles: root.albumGroups.map(group => group.title)
                    currentIndex: root.albumGroupIndex
                    automationPrefix: "animeUniverseAlbumTab_"
                    onGroupRequested: index => root.albumGroupIndex = index
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 1040)
                    Text {
                        visible: root.albumGroups.length === 0 && !!root.profile?.albumHeading
                        height: 32
                        color: theme.ink
                        font.family: root.textFamily
                        font.pixelSize: 19
                        text: root.profile?.albumHeading || ""
                    }
                    WizardingShelves {
                        objectName: "animeUniverseSoundtrackRack"
                        width: parent.width
                        textFamily: root.textFamily
                        entries: root.displayedAlbums
                        dividerTitle: root.albumGroups.length ? "" : (root.profile?.albumDividerTitle || "")
                        available: root.musicAvailable
                        reducedMotion: root.reducedMotion
                        onItemRequested: entry => root.activate(entry)
                    }
                }
            }
            component UniverseShelf: PosterRail {
                id: row
                required property var shelfModel
                objectName: "animeUniverseRow_" + row.shelfModel.key
                width: sections.width
                title: row.shelfModel.title
                headerTextFamily: root.textFamily
                items: row.shelfModel.items
                visualProfile: "gallery"
                itemLimit: 8
                squareArtwork: row.shelfModel.square === true
                fitArtwork: squareArtwork
                seeAllAutomationId: row.objectName + "SeeAll"
                seeAllPin: row.items.length > 0 ? row.shelfModel : null
                onItemRequested: item => root.activate(item)
                onSeeAllRequested: pin => root.showShelf(pin, null)
            }
            // Opt-in extras use the existing Theatre home filmstrip in finite catalogue mode.
            component UniverseReel: TheatreStrip {
                required property var shelfModel
                objectName: "animeUniverseReel_" + shelfModel.key
                width: sections.width
                catalogueMode: true
                heading: shelfModel.title
                stills: shelfModel.items.map(entry => Object.assign({}, entry, {
                    art: entry.cover, lane: entry.type === "series" ? qsTr("Shows") : qsTr("Specials"),
                    c1: "#33445d", c2: "#0c1118"
                }))
                onFrameRequested: frame => root.activate(frame)
            }
            component UniverseExtra: Loader {
                id: extra
                required property var shelfModel
                width: sections.width
                sourceComponent: (shelfModel.reel === true || shelfModel.widget === "reel") && shelfModel.items.length > 1
                    ? reelComponent : posterComponent
                Component {
                    id: reelComponent
                    UniverseReel { shelfModel: extra.shelfModel }
                }
                Component {
                    id: posterComponent
                    UniverseShelf { shelfModel: extra.shelfModel }
                }
            }
            Column {
                id: specialsSection
                objectName: "animeUniverseSpecialsSection"
                readonly property bool available: root.specials.length > 0
                visible: available
                y: sections.offsetFor("specials")
                width: parent.width
                UniverseExtra {
                    shelfModel: ({ key: "specials", title: qsTr("Specials"), items: root.specials,
                                   reel: root.profile?.specialsReel === true })
                }
            }
            Column {
                id: beyondSection
                objectName: "animeUniverseBeyondSection"
                readonly property bool available: root.shelves.length > 0
                visible: available
                y: sections.offsetFor("beyond")
                width: parent.width
                spacing: sections.spacing
                Repeater {
                    id: shelfRepeater
                    model: root.shelves
                    delegate: UniverseExtra { required property var modelData; shelfModel: modelData }
                }
            }
            Column {
                id: featuredSection
                objectName: "animeUniverseFeaturedSection"
                readonly property bool available: !!root.feature?.trailer
                visible: available
                y: sections.offsetFor("featured")
                width: parent.width
                spacing: 20
                SectionHeading { text: qsTr("Featured") }
                WizardingFeatured {
                    id: featureCard
                    width: parent.width
                    textFamily: root.textFamily
                    viewportWidth: root.width
                    title: root.feature?.title || ""
                    artwork: root.asset(root.feature?.cover)
                    credit: root.feature?.credit || ""
                    releaseLabel: root.feature?.releaseLabel || ""
                    playbackAvailable: root.musicAvailable
                    onTrailerRequested: root.trailerRequested({ videoId: root.feature.trailer,
                        title: featureCard.title, cover: String(featureCard.artwork || "") })
                }
            }
            Column {
                id: informationSection
                objectName: "animeUniverseInformationSection"
                readonly property bool available: !!root.information
                visible: available
                y: sections.offsetFor("information")
                width: parent.width
                height: Math.max(implicitHeight, root.height - root.sectionOffset - 96)
                spacing: 20
                SectionHeading { text: qsTr("Author's Note") }  // Hemanth 2026-11-30: manga-led Universes
                AnimeAuthorNote {
                    width: parent.width
                    textFamily: "Switzer"
                    emblem: root.information?.emblem ? root.visual(Qt.resolvedUrl(root.information.emblem)) : ""
                    portrait: root.asset(root.information?.portrait)
                    quote: root.information?.quote || ""
                    signature: root.information?.signature || ""
                    catalogues: root.catalogues
                }
            }
        }
    }

    component SectionHeading: Text {
        color: theme.ink
        font.family: root.textFamily
        font.pixelSize: 22
        height: Math.max(26.4, implicitHeight)
    }

    Loader {
        anchors.fill: parent
        z: 2
        active: root.openShelf !== null
        sourceComponent: UniverseSeeAllPage {
            objectName: "animeUniverseSeeAll"
            artworkResolver: (item, candidates) => UniverseContent.posterCandidates(item, candidates,
                typeof Content !== "undefined" ? Content : null)
            pin: root.openShelf
            titleFamily: root.textFamily
            focusSearch: pin?.focusSearch === true
            squareArtwork: pin?.square === true
            fitArtwork: squareArtwork
            onBackRequested: root.closeOverlay()
            onItemRequested: item => root.activate(item)
        }
    }
}
