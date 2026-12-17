pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "WizardingWorldData.js" as Data
import "LiteraryUniverseData.js" as Literary
import "UniverseInformationData.js" as Information
import "UniverseLibraryCoverAspects.js" as LibraryCovers
import "UniverseContentApi.js" as UniverseContent

FocusScope {
    id: root
    objectName: "wizardingWorldPage"

    property Item backdrop
    required property string universeName
    property bool musicAvailable: true
    property bool reducedMotion: false
    property real sectionRailBottomInset: 0
    property int narrator: 0
    property int audioGroupIndex: 0
    readonly property bool wizardingEditorial: universeName === "Harry Potter"
    readonly property bool audioEditionTabs: wizardingEditorial || !!profile
    property int albumGroupIndex: 0
    property int screenGroupIndex: 0
    property int seriesReelIndex: 0
    property int comicGroupIndex: 0
    property int picture: -1
    property string selectedRecording: ""
    property bool compactIndexOpen: false
    onCompactChanged: if (!compact && compactIndexOpen) closeOverlay()
    readonly property bool compact: width < 800
    readonly property real leftGutter: width <= 480 ? 14 : compact ? 24 : 54
    readonly property real rightGutter: compact ? 24 : 64
    readonly property real sectionOffset: compact ? 80 : 96
    readonly property real titleSize: Math.min(profile?.titleMaxSize ?? 75, Math.max(36, width * 0.06))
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
    signal comicsArchiveRequested(var item)
    signal seriesEntryRequested(var item)

    readonly property var profile: Literary.profiles[universeName] || null
    readonly property bool filmCredits: profile?.informationStyle === "filmCredits"
    readonly property bool endCreditsVisible: filmCredits && infoSection.ready && page.enabled
        && indexRail.visibleRows[indexRail.currentIndex]?.target === infoSection
    readonly property var informationData: Information.worlds[root.universeName] || null
    // a franchise may name its closing section (Dexter: "Written in Blood",
    // Sherlock Holmes: "The Final Deduction")
    readonly property string informationTitle: profile?.informationTitle
        || root.informationData?.sectionTitle
        || (filmCredits ? qsTr("End Credits") : qsTr("Information"))
    readonly property string informationLabel: root.informationTitle
    readonly property var informationCatalogues: {
        const works = books.concat(films, screens, episodes, seriesSlides, liveAction, recordings, albums, music, comicWorks)
        for (const shelf of shelves.concat(bookShelves, behindTheScenesShelves, companionBookGroups,
                continuationGroups, audioDramaShelves, audioCompanionShelves, scoreShelves, seriesReels, mangaShelves)) works.push(...shelf.items)
        const sources = new Set(works.map(work => work.ratingSource))
        return Information.catalogues.filter(catalogue => sources.has(catalogue.source || catalogue.name))
            .map(catalogue => ({ name: catalogue.name,
                mark: root.catalogueMark(catalogue) }))
    }
    readonly property string informationSummary: root.synopsisFor(root.informationData)
    readonly property string heading: profile?.title || qsTr("The Wizarding World")
    readonly property url franchiseMark: profile?.wordmark ? root.visual(Qt.resolvedUrl(profile.wordmark)) : ""
    readonly property string televisionLabel: profile?.televisionLabel || qsTr("Animated Series")
    readonly property string carouselLabel: profile?.carouselLabel || qsTr("Series")
    readonly property string seriesReelLabel: wizardingEditorial ? qsTr("Specials & Documentaries")
        : (profile?.seriesReelLabel || qsTr("Series Reels"))
    readonly property string beyondLabel: profile?.remainingShelfLabel || qsTr("More Books")
    readonly property string screenLabel: profile?.screenLabel || qsTr("Films")
    readonly property var feature: profile ? profile.feature : Data.feature
    onUniverseNameChanged: {
        audioGroupIndex = 0
        if (sections) {
            sections.cancelJump()
            sections.loadingSection = null
            sections.visit += 1
        }
    }
    onProfileChanged: {
        albumGroupIndex = 0
        screenGroupIndex = 0
        narrator = 0
        audioGroupIndex = 0
        seriesReelIndex = 0
        comicGroupIndex = 0
        picture = -1
        selectedRecording = ""
        openShelf = null
        compactIndexOpen = false
        if (page) page.contentY = 0
    }

    readonly property url assetFolder: Qt.resolvedUrl("../assets/universes/wizarding-world/")
    readonly property var bookGroups: profile ? sagaGroups(profile.bookGroups) : []
    readonly property var episodeGroups: profile?.episodeGroups ? sagaGroups(profile.episodeGroups) : []
    readonly property var seriesSlides: sagaEntries(profile?.seriesCarousel || []).map(reelEntry)
    readonly property var seriesReelGroups: wizardingEditorial ? [
        { key: "specials", title: "", items: screens.filter(entry => entry.id !== feature.seriesId) }
    ] : sagaGroups(profile?.seriesReels || []).concat(companionScreenReels)
    readonly property var seriesReels: profile?.searchAllSeries ? nonEmptyRows(seriesReelGroups.map(group =>
        Object.assign({}, group, { items: group.items.filter(entry => !entry.seriesLibraryOnly) })))
        : seriesReelGroups
    readonly property var mangaShelves: sagaGroups(profile?.mangaShelves || []).concat(shelfRowsForMedium("manga"))
    readonly property var episodes: episodeGroups.reduce((works, group) => works.concat(group.items), [])
    readonly property var seriesLibrary: profile?.searchAllSeries
        ? seriesReelGroups.reduce((works, group) => works.concat(group.items), seriesSlides.concat(episodes))
            .filter(entry => entry.type === "series")
        : seriesSlides
    readonly property var screenGroups: profile ? sagaGroups(profile.screenGroups) : []
    readonly property bool screenTabsEnabled: profile?.screenTabs === true && screenGroups.length > 1
    readonly property var liveActionGroups: sagaGroups(profile?.liveActionGroups || [])
    readonly property var liveAction: liveActionGroups.reduce((works, group) => works.concat(group.items), [])
    readonly property var books: profile ? bookGroups.reduce((works, group) => works.concat(group.items), [])
                                         : root.withArtwork(Data.books)
    readonly property var films: profile ? screenGroups.reduce((works, group) => works.concat(group.items), []) : root.withArtwork(Data.films)
    readonly property var screens: profile ? [] : root.withArtwork(Data.screens)
    readonly property var recordings: profile ? sagaEntries(profile.recordings) : root.withArtwork(Data.recordings)
    readonly property var companionRecordings: wizardingEditorial
        ? recordings.filter(record => !Data.novelWorks.includes(record.workId))
        : audioCompanionShelves.reduce((works, group) => works.concat(group.items), [])
    readonly property bool companionAudioActive: companionRecordings.length > 0 && audioGroupIndex === editions.length
    readonly property var rackDramaRecordings: profile?.audioDramasInRack
        ? audioDramaShelves.reduce((works, group) => works.concat(group.items), []) : []
    readonly property int dramaAudioIndex: editions.length + (companionRecordings.length ? 1 : 0)
    readonly property bool dramaAudioActive: rackDramaRecordings.length > 0 && audioGroupIndex === dramaAudioIndex
    readonly property var displayedRecordings: dramaAudioActive ? rackDramaRecordings
        : companionAudioActive ? companionRecordings : narrated
    readonly property var albumGroups: profile?.albumGroups ? sagaGroups(profile.albumGroups) : []
    readonly property var additionalScores: wizardingEditorial ? music.filter(record => record.browseId)
        : profile ? additionalAlbumEntries() : []
    readonly property var soundtrackGroups: additionalScores.length
        ? (albumGroups.length ? albumGroups : albums.length
            ? [{ title: wizardingEditorial ? qsTr("Film Scores") : qsTr("Main Scores"), items: albums }] : [])
            .concat([{ title: qsTr("Additional Scores"), items: additionalScores }])
        : albumGroups
    readonly property var albums: albumGroups.length
        ? albumGroups.reduce((works, group) => works.concat(group.items), [])
        : (profile ? sagaEntries(profile.albums) : root.withArtwork(Data.albums))
    readonly property var music: profile ? [] : root.withArtwork(Data.music)
    readonly property var gallery: profile ? sagaEntries(profile.gallery) : root.withArtwork(Data.gallery)

    // A main comics section: a fanned hand of one adaptation's volumes, then companion rows.
    readonly property var comics: profile ? ({
        title: profile.comics?.title || "",
        series: profile.comics?.series ? sagaEntries([profile.comics.series])[0] : null,
        volumes: sagaEntries(profile.comics?.volumes || []),
        rows: sagaGroups(profile.comics?.rows || []).concat(shelfRowsForMedium("comic"))
    }) : null
    // Only editorially marked, non-chronological groups get a fan.
    readonly property var comicChronologyGroups: profile?.chronologicalComics
        ? [{ title: qsTr("Graphic novel adaptations"), items: comics.rows.reduce((works, row) =>
            works.concat(row.items), comics.volumes) }]
        : (profile?.comicFlowGroups || []).map(group => ({
            title: group.title,
            items: group.ids.map(id => comicWorks.find(entry => entry.id === id)).filter(Boolean)
        })).filter(group => group.items.length > 0)
    readonly property var comicChronology: comicChronologyGroups[comicGroupIndex]?.items || []
    readonly property var comicBill: profile?.comicDoubleFeature && comics?.rows?.length === 1
        && comics.rows[0].items.length === 2 ? comics.rows[0].items : []
    readonly property var separateComicRows: {
        if (comicBill.length) return []
        const ordered = new Set()
        for (const group of comicChronologyGroups)
            for (const work of group.items) ordered.add(work.id)
        return nonEmptyRows((comics?.rows || []).map(row => {
            const items = row.items.filter(item => !ordered.has(item.id))
            const previewIds = row.previewIds?.length ? row.previewIds
                : profile?.comicFanShelfKeys?.includes(row.key)
                    ? items.filter(item => !!item.cover).slice(0, 5).map(item => item.id) : []
            return Object.assign({}, row, { items, previewIds })
        }))
    }
    readonly property var comicFanGroups: separateComicRows.filter(row => row.previewIds?.length > 0)
    readonly property var comicPosterRows: separateComicRows.filter(row => !row.previewIds?.length)
    readonly property var comicWorks: comics
        ? comics.rows.reduce((works, row) => works.concat(row.items),
            (comics.series ? [comics.series] : []).concat(comics.volumes)) : []

    function catalogueMark(catalogue) {
        if (filmCredits && !root.informationData?.scenicCredits) {
            const names = { "Apple Books": "apple-books", "AudioSilo": "audiosilo",
                "YouTube Music": "youtubemusic", "Cinemeta": "cinemeta",
                "MyAnimeList (MAL)": "myanimelist" }
            const mark = names[catalogue.name]
            if (mark) return visual(Qt.resolvedUrl("../assets/universes/information/" + mark + "-film-credit.svg"))
        }
        const override = root.informationData?.catalogueMarks?.[catalogue.name]
        return override || catalogue.mark ? visual(Qt.resolvedUrl(override || catalogue.mark)) : ""
    }

    function synopsisFor(information) {
        const synopsis = String(information?.synopsis || "").trim()
        return synopsis
    }
    readonly property var novels: profile ? books : books.filter(book => book.group === "novels")
    readonly property var editions: profile ? profile.editions : [
        { key: "stephen-fry", name: "Stephen Fry", label: qsTr("2024 edition"), suffix: "stephen-fry-2024" },
        { key: "stephen-fry", name: "Stephen Fry", label: qsTr("2015 edition"), suffix: "stephen-fry-2015" },
        { key: "jim-dale", name: "Jim Dale", label: qsTr("2015 edition"), suffix: "jim-dale-2015" },
        { key: "full-cast", name: qsTr("Full Cast"), label: qsTr("2025–26 editions"), suffix: "" }
    ]
    readonly property var narration: editions[narrator] || editions[0] || ({ name: "", label: "" })
    readonly property var narrated: profile ? recordings.filter(record => record.editionKeys && record.editionKeys.includes(narration.key))
        : Data.novelWorks.map(workId => recordings.find(record =>
        record.workId === workId && (narration.suffix ? record.recordingId === narration.suffix
            : !/^(stephen-fry|jim-dale)-/.test(record.recordingId)))).filter(Boolean)

    readonly property var companionBookGroups: sagaGroups(profile?.companionBookGroups || [])
    readonly property var continuationGroups: sagaGroups(profile?.continuationGroups || [])
    readonly property var audioDramaShelves: sagaGroups(profile?.audioDramaShelves || [])
    readonly property var audioCompanionShelves: sagaGroups(profile?.audioCompanionShelves || [])
        .concat(shelfRowsForMedium("audiobook"))
    readonly property var scoreShelves: profile?.albumsOnly ? [] : nonEmptyRows(sagaGroups(profile?.scoreShelves || [])
        .concat(shelfRowsForMedium("music"))
        .map(group => Object.assign({}, group, { items: group.items.filter(item => !isScoreAlbum(item)) })))
    readonly property var companionScreenReels: nonEmptyRows(shelfRowsForMedium("screen")
        .filter(group => group.key !== "upcoming-film")
        .map(group => Object.assign({}, group, { title: "" }))).reduce((reels, group) => {
            if (!reels.length) reels.push({ key: "companions", title: "", items: [] })
            reels[0].items = reels[0].items.concat(group.items)
            return reels
        }, [])
    readonly property var bookShelves: sagaGroups(profile?.bookShelves || [])
    readonly property var behindTheScenesShelves: sagaGroups(profile?.behindTheScenesShelves || [])
    readonly property var shelves: profile ? sagaGroups(profile.shelves) : [
        { key: "scripts", title: qsTr("The Stage Play & Screenplays"), items: bookGroup("scripts") },
        { key: "lore", title: qsTr("Hogwarts Library & Lore"), items: bookGroup("lore") },
        { key: "reference", title: qsTr("Reference & Companion Books"), items: bookGroup("reference") },
        { key: "filmVault", title: qsTr("Harry Potter Film Vault"), items: bookGroup("filmVault") },
        { key: "pocketPotters", title: qsTr("Pocket Potters"), items: bookGroup("pocketPotters") },
        { key: "screens", title: qsTr("Series & Screen Specials"), items: screens },
        { key: "recordings", title: qsTr("Companion Audiobooks & Documentaries"),
          items: recordings.filter(record => !Data.novelWorks.includes(record.workId)), square: true },
        { key: "scores", title: qsTr("Additional Scores"), items: music.filter(record => record.browseId), square: true }
    ].filter(row => !wizardingEditorial || !["screens", "recordings", "scores"].includes(row.key))

    readonly property bool desktopLibrary: Qt.platform.os !== "android"
    readonly property var doubleBillPanels: (profile?.doubleBill?.panels || []).map(panel => {
        const entry = shelves.find(shelf => shelf.key === panel.shelf)?.items[0]
        return entry ? Object.assign({}, entry, { sign: panel.sign }) : null
    }).filter(Boolean)
    readonly property var residualShelves: profile ? nonEmptyRows(shelves.map(shelf =>
        Object.assign({}, shelf, { items: shelf.items.filter(item => item.medium === "book"
            || (item.medium === "screen" && shelf.key === "upcoming-film" && !profile.hideUpcomingFilmShelf && !isDoubleBillShelf(shelf))) }))) : shelves

    // Profiles that need multiple bills reuse the same house widget for each pair.
    readonly property var screenDoubleBills: profile?.screenDoubleBills
        ? sagaGroups(profile.screenDoubleBills).filter(bill => bill.items.length === 2)
        : doubleBillPanels.length === 2
            ? [{ title: profile.doubleBill.title, items: doubleBillPanels }] : []

    function isDoubleBillShelf(shelf) {
        return doubleBillPanels.length === 2 && profile.doubleBill.panels.some(panel => panel.shelf === shelf.key)
    }

    function nonEmptyRows(groups) {
        return groups.filter(group => group.items.length > 0)
    }

    function shelfRowsForMedium(medium) {
        if (!profile) return []
        return nonEmptyRows(shelves.filter(group => !isDoubleBillShelf(group)).map(group =>
            Object.assign({}, group, { items: group.items.filter(item => item.medium === medium) })))
    }

    function isScoreAlbum(item) {
        return !!item.browseId && !item.videoId
    }

    function additionalAlbumEntries() {
        const seen = new Set(albums.map(album => album.id))
        const extra = sagaGroups(profile.scoreShelves || []).concat(shelfRowsForMedium("music"))
        return extra.reduce((items, row) => items.concat(row.items.filter(item => {
            if (!isScoreAlbum(item) || seen.has(item.id)) return false
            seen.add(item.id)
            return true
        })), [])
    }

    function orderedProfileSections() {
        const base = profile.order
        // Rehome legacy shelves where the old group used to appear, unless the
        // franchise already has that medium explicitly placed in its index.
        const additions = ["comics", "manga", "seriesReels"].filter(key => !base.includes(key))
        return base.reduce((result, key) => key === "beyond"
            ? result.concat(additions, key) : result.concat(key), [])
    }
    readonly property var beyondRows: desktopLibrary ? rowsWithoutBooks(residualShelves) : residualShelves
    readonly property var behindRows: desktopLibrary ? rowsWithoutBooks(behindTheScenesShelves) : behindTheScenesShelves
    readonly property var continuationRows: desktopLibrary ? rowsWithoutBooks(continuationGroups) : continuationGroups
    readonly property var libraryCategories: desktopLibrary ? collectLibraryCategories() : []
    readonly property int libraryBookCount: libraryCategories.reduce((n, group) => n + group.books.length, 0)

    function rowsWithoutBooks(groups) {
        return groups.map(group => Object.assign({}, group, {
            items: group.items.filter(entry => entry.medium !== "book")
        })).filter(group => group.items.length > 0)
    }

    function collectLibraryCategories() {
        const core = profile ? bookGroups : [{ title: qsTr("The novels"), items: novels }]
        const groups = core.concat(companionBookGroups, bookShelves, shelves,
                                   behindTheScenesShelves, continuationGroups)
        const seen = new Set()
        const categories = []
        for (const group of groups) {
            const entries = []
            for (const entry of group.items) {
                if (entry.medium !== "book" || !entry.id || seen.has(entry.id)) continue
                seen.add(entry.id)
                const url = String(entry.sourceShelfCover || entry.sourceCover || entry.cover || "")
                const key = url.match(/\/assets\/universes\/(.*)$/)
                const aspect = key ? LibraryCovers.aspects[key[1]] : 0
                entries.push({ id: entry.id, cover: url, aspect: aspect || 0.67, entry })
            }
            if (entries.length) categories.push({ title: group.title || qsTr("Books"), books: entries })
        }
        return categories
    }

    function visual(path) {
        return UniverseContent.visual(path, typeof Content !== "undefined" ? Content : null)
    }

    function sagaAssetSource(path) {
        const source = String(path || "")
        return /^(?:saga|literary)\//.test(source) ? String(Qt.resolvedUrl("../assets/universes/" + source)) : source
    }

    function sagaAsset(path) {
        return visual(sagaAssetSource(path))
    }

    function entryCover(entry, source) {
        return UniverseContent.entryCover(entry, source, typeof Content !== "undefined" ? Content : null)
    }

    function seriesVolumeCover(work, volume) {
        const mal = String(work?.malId || "")
        if (!/^\d+$/.test(mal)) return volume.cover || ""
        const key = "assets/universes/catalogue/mal/" + mal + "/volume-" + volume.number + ".jpg"
        return UniverseContent.visual(key, typeof Content !== "undefined" ? Content : null, volume.cover || "")
    }

    function sagaEntries(entries) {
        return entries.map(entry => {
            const sourceCover = sagaAssetSource(entry.cover)
            const sourceShelfCover = sagaAssetSource(entry.shelfCover)
            return Object.assign({}, entry, {
                cover: entryCover(entry, sourceCover), shelfCover: visual(sourceShelfCover),
                art: sagaAsset(entry.art), sourceCover, sourceShelfCover
            })
        })
    }

    function reelEntry(entry) {
        return Object.assign({}, entry, { art: entry.art || entry.cover || "",
            qualifiedArt: !!entry.art, lane: entry.releaseInfo || "",
            c1: "#1c2733", c2: "#0d111a" })
    }

    function sagaGroups(groups) {
        return groups.map(group => Object.assign({}, group, { items: sagaEntries(group.items) }))
    }

    function assetSource(name) {
        const source = String(name || "")
        return !source || /^([a-z][a-z0-9+.-]*:|\/)/i.test(source) ? source : String(assetFolder) + source
    }

    function asset(name) {
        return visual(assetSource(name))
    }

    function withArtwork(entries) {
        return entries.map(entry => {
            const sourceCover = assetSource(entry.cover)
            const sourceShelfCover = assetSource(entry.shelfCover)
            const ratingSource = ({ book: "Apple Books", screen: "Cinemeta",
                audiobook: "AudioSilo", music: "YouTube Music" })[entry.medium] || ""
            const work = Object.assign({}, entry, { ratingSource, sourceCover, sourceShelfCover })
            return Object.assign(work, { cover: entryCover(work, sourceCover), shelfCover: visual(sourceShelfCover) })
        })
    }

    function bookGroup(group) {
        return books.filter(book => book.group === group)
    }

    function activate(entry) {
        if (entry.sourceCover !== undefined)
            entry = Object.assign({}, entry, { cover: entry.sourceCover, shelfCover: entry.sourceShelfCover })
        if (entry.medium === "book") bookRequested(entry)
        else if (entry.medium === "screen")
            watchRequested(Object.assign({}, entry, { id: entry.seriesId || entry.id, canonicalSourceId: entry.seriesId || entry.id }))
        else if (entry.medium === "manga") seriesEntryRequested(entry)
        else if (entry.medium === "comic") comicsArchiveRequested(entry)
        else if (entry.medium === "audiobook" || musicAvailable) audioRequested(entry)
    }

    function pickAudioGroup(index) {
        if (index < 0 || index >= editions.length + (companionRecordings.length ? 1 : 0) + (rackDramaRecordings.length ? 1 : 0)) return
        audioGroupIndex = index
        selectedRecording = ""
        if (index < editions.length)
            narrator = index
    }

    function stepNarrator(direction) {
        if (editions.length < 2) return
        const work = narrated.find(entry => entry.id === selectedRecording)?.workId
        narrator = (narrator + direction + editions.length) % editions.length
        selectedRecording = narrated.find(entry => entry.workId === work)?.id || narrated[0]?.id || ""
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

    function showShelf(pin, invoker) {
        overlayInvoker = invoker || root.Window.window?.activeFocusItem || null
        openShelf = pin
    }

    function closeOverlay() {
        picture = -1
        compactIndexOpen = false
        openShelf = null
        const invoker = overlayInvoker
        overlayInvoker = null
        if (invoker) Qt.callLater(function() { invoker.forceActiveFocus(Qt.PopupFocusReason) })
    }

    function requestEscape() {
        if (indexRail.dismissPortraitIndex()) return true
        if (picture >= 0 || openShelf || compactIndexOpen) {
            closeOverlay()
            return true
        }
        return false
    }

    function revealSection(target, smooth, atEnd) {
        if (!target || !target.available) return
        page.cancelFlick()
        pageGlide.cancelGlide("section")
        sections.jumpSection = target
        sections.jumpSmoothly = smooth === true
        sections.jumpToEnd = atEnd === true
        if (target.ready) {
            sections.finishJump()
        } else {
            if (target.revealWhileLoading)
                page.contentY = sections.destination(target, sections.jumpToEnd)
            sections.loadNearby()
        }
    }

    Theme { id: theme }
    FontLoader { source: "../assets/fonts/Switzer-Regular.otf" }
    FontLoader { source: "../assets/fonts/Switzer-Semibold.otf" }
    FontLoader { id: fraunces; source: "../assets/fonts/Fraunces-Regular.ttf" }
    FontLoader {
        id: cinzel
        source: "../assets/fonts/cinzel/Cinzel-Variable.ttf"
    }

    Image {
        anchors.fill: parent
        source: "../assets/wallpaper/colosseum-tide.jpg"
        fillMode: Image.PreserveAspectCrop
    }
    PosterAtmosphere { anchors.fill: parent; universeLighting: true; visible: !root.openShelf }

    // The black ground travels with the credits, below page content and house chrome.
    Rectangle {
        objectName: "universeFilmCreditsGround"
        visible: infoSection.available && root.filmCredits && y < root.height
        x: 0
        y: root.filmCredits ? Math.max(0, sections.y + infoSection.y - page.contentY) : root.height
        width: root.width
        height: Math.max(0, root.height - y)
        color: "#000000"
    }

    Item {
        id: chrome
        anchors.top: parent.top
        width: parent.width
        height: 94
        z: 4
        visible: !root.openShelf && root.picture < 0 && !root.compactIndexOpen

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
                objectName: "wizardingBack"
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
                objectName: indexRail.portraitMode ? "" : "wizardingIndexToggle"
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
                Row {
                    anchors.centerIn: parent
                    spacing: 5
                    Image {
                        width: 22; height: 22
                        source: "data:image/svg+xml," + encodeURIComponent(
                            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#c9c8d0" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M15 4v16m-4-12-3 4 3 4"/></svg>')
                    }
                    Text {
                        height: 22
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Index")
                        font.family: "Switzer"
                        font.pixelSize: 13
                        color: theme.inkDim
                    }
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
        x: root.compact ? 0 : root.leftGutter
        y: root.compact ? 0 : 96
        height: Math.max(0, parent.height - y - Math.max(root.compact ? 0 : 12, root.sectionRailBottomInset))
        scrollToFocusedRow: true
        retainRequestedRow: true
        openWidth: root.compact ? Math.min(272, root.width * 0.86)
                                : Math.min(210, Math.max(150, root.width * 0.15))
        z: 6
        visible: (portraitMode || !root.compact || root.compactIndexOpen) && !root.openShelf && root.picture < 0
        pageFlick: page
        portraitHeaderHost: portraitIndexLine
        portraitTriggerName: "wizardingIndexToggle"
        topAction: function() { sections.cancelJump(); page.cancelFlick(); page.contentY = page.originY }
        backdrop: root.backdrop
        collapsed: false
        Binding on collapsed {
            when: root.compact
            value: false
        }
        worldName: root.universeName
        worldWordmark: root.franchiseMark
        textFamily: root.textFamily
        contextLabel: ""
        titleTopInset: root.compact ? 20 : 3
        showInlineToggle: !root.compact
        automationPrefix: "wizardingIndex"
        currentOffset: root.sectionOffset
        readonly property var availableRows: [
            { key: "novels", title: qsTr("Books"), iconPaths: '<path d="M12 6v15M3 18V4c4-1 7 0 9 2 2-2 5-3 9-2v14c-4-1-7 0-9 2-2-2-5-3-9-2z"/>', target: novelsSection },
            { key: "continuations", title: qsTr("Continuations"), iconPaths: '<rect x="4" y="3" width="16" height="18" rx="2"/><path d="M8 7h8m-8 4h8m-8 4h5"/>', target: continuationsSection },
            { key: "audioDramas", title: qsTr("Audio Dramas"), iconPaths: '<rect x="9" y="3" width="6" height="12" rx="3"/><path d="M5 11v1a7 7 0 0 0 14 0v-1m-7 8v3"/>', target: audioDramasSection },
            { key: "comics", title: qsTr("Comics"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="1.5"/><path d="M3 11h18M10 3v8m4 0v10"/>', target: comicsSection },
            { key: "films", title: root.screenLabel, iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>', target: filmsSection },
            { key: "television", title: root.televisionLabel, iconPaths: '<rect x="2" y="7" width="20" height="14" rx="2"/><path d="m7 2 5 5 5-5"/>', target: televisionSection },
            { key: "seriesCarousel", title: root.carouselLabel, iconPaths: '<rect x="2" y="7" width="20" height="14" rx="2"/><path d="m7 2 5 5 5-5"/>', target: seriesCarouselSection },
            { key: "seriesReels", title: root.wizardingEditorial ? qsTr("Specials") : (root.profile?.seriesReelIndexLabel || root.seriesReelLabel), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><path d="M7 3v18m10-18v18M3 8h4m-4 8h4m10-8h4m-4 8h4"/>', target: seriesReelsSection },
            { key: "manga", title: qsTr("Manga"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="1.5"/><path d="M3 11h18M10 3v8m4 0v10"/>', target: mangaSection },
            { key: "liveAction", title: qsTr("Live Action"), iconPaths: '<rect x="3" y="4" width="18" height="15" rx="2"/><path d="m10 8 5 3-5 3z"/>', target: liveActionSection },
            { key: "audiobooks", title: qsTr("Audiobooks"), iconPaths: '<path d="M3 14v-2a9 9 0 0 1 18 0v2"/><rect x="3" y="12" width="5" height="8" rx="2"/><rect x="16" y="12" width="5" height="8" rx="2"/>', target: audioSection },
            { key: "soundtracks", title: qsTr("Soundtracks"), iconPaths: '<path d="M9 18V5l12-2v13"/><ellipse cx="6" cy="18" rx="3" ry="2"/><ellipse cx="18" cy="16" rx="3" ry="2"/>', target: albumsSection },
            { key: "doubleBill", title: root.profile?.screenDoubleBillsLabel || root.profile?.doubleBill?.indexTitle || "", iconPaths: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M12 4v16"/>', target: doubleBillSection },
            { key: "beyond", title: root.beyondLabel, iconText: "✦", target: beyondSection },
            { key: "behindTheScenes", title: qsTr("Behind the Scenes"), iconPaths: '<rect x="3" y="5" width="18" height="15" rx="2"/><path d="M3 9h18M8 5l2 4m4-4 2 4"/>', target: behindTheScenesSection },
            { key: "featured", title: qsTr("Featured"), iconPaths: '<rect x="3" y="4" width="18" height="14" rx="2"/><path d="m10 8 5 3-5 3zM8 22h8"/>', target: featuredSection },
            { key: "gallery", title: qsTr("Gallery"), iconPaths: '<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m3 18 5-4 4 3 4-6 5 6"/>', target: gallerySection },
            { key: "information", title: root.informationTitle, iconPaths: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-8h.01"/>', target: infoSection }
        ]
        rows: sections.order.map(key => availableRows.find(row => row.key === key)).filter(Boolean)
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
        onWheelInput: sections.cancelJump()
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
            sections.cancelJump()
        if (event.key === Qt.Key_End && event.modifiers === Qt.NoModifier && sections.order.length) {
            root.revealSection(sections.targets[sections.order[sections.order.length - 1]], true, true)
            event.accepted = true
            return
        }
        if (pageKeys.handle(event)) return
        // from the header (Back, the index rail) there is no card to walk from: step the page
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
            event.accepted = pageKeys.scrollBy(event.key === Qt.Key_Down ? pageKeys.lineStep : -pageKeys.lineStep)
    }
    Keys.onReleased: event => { if (page.enabled) pageKeys.handleRelease(event) }

    Flickable {
        id: page
        objectName: "wizardingScroll"
        anchors.fill: parent
        anchors.leftMargin: root.compact ? root.rightGutter : indexRail.x + indexRail.width + root.indexGap
        contentWidth: width
        contentHeight: sections.y + sections.implicitHeight + 96
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        enabled: !root.openShelf && root.picture < 0 && !root.compactIndexOpen
        onMovementStarted: sections.cancelJump()
        onContentYChanged: sections.scheduleLoad()
        onHeightChanged: sections.scheduleLoad()
        onEnabledChanged: sections.scheduleLoad()
        ScrollBar.vertical: HouseScrollBar {
            flick: page
            onPressedChanged: if (pressed) sections.cancelJump()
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
            readonly property real sectionEstimate: Math.max(360, page.height * 0.7)
            property int visit: 0
            property Item loadingSection: null
            property Item jumpSection: null
            property bool jumpSmoothly: false
            property bool jumpToEnd: false
            property bool prefetchReady: false
            readonly property var targets: ({
                novels: novelsSection, continuations: continuationsSection, audioDramas: audioDramasSection, comics: comicsSection, films: filmsSection, audiobooks: audioSection,
                soundtracks: albumsSection, doubleBill: doubleBillSection, beyond: beyondSection, behindTheScenes: behindTheScenesSection,
                featured: featuredSection,
                gallery: gallerySection, television: televisionSection, seriesCarousel: seriesCarouselSection,
                seriesReels: seriesReelsSection, manga: mangaSection, liveAction: liveActionSection, information: infoSection
            })
            readonly property var requestedOrder: (root.profile ? root.orderedProfileSections() : null) || ["novels", "films", "audiobooks", "soundtracks", "seriesReels", "beyond", "featured", "gallery", "information"]
            readonly property var order: {
                const keys = requestedOrder.slice()
                if (doubleBillSection.available && !keys.includes("doubleBill")) {
                    const extras = keys.indexOf("beyond")
                    keys.splice(extras < 0 ? keys.length : extras, 0, "doubleBill")
                }
                if (root.desktopLibrary && novelsSection.available && keys.indexOf("novels") < 0) {
                    const i = keys.findIndex(key => ["beyond", "behindTheScenes", "continuations", "information"].indexOf(key) >= 0)
                    keys.splice(i < 0 ? keys.length : i, 0, "novels")
                }
                return keys.filter(key => targets[key]?.available)
            }
            implicitHeight: offsetFor("") - (order.length ? spacing : 0)
            onOrderChanged: scheduleLoad()

            // Give the first section a frame before starting background incubation.
            FrameAnimation {
                running: root.visible && page.height > 0 && !sections.prefetchReady
                onTriggered: if (currentFrame >= 2) {
                    sections.prefetchReady = true
                    sections.scheduleLoad()
                }
            }

            function scheduleLoad() {
                Qt.callLater(sections.loadNearby)
            }

            function loadNearby() {
                if (jumpSection) {
                    if (jumpSection.ready)
                        finishJump()
                    else if (jumpSection.available)
                        loadingSection = jumpSection
                    return
                }
                if (!root.visible || !page.enabled || !prefetchReady) return

                const readingY = page.contentY + root.sectionOffset
                let next = null
                let nearest = page.height * 1.2
                for (const key of order) {
                    const slot = targets[key]
                    if (slot.ready || slot.failed || slot.first) continue
                    const top = y + slot.y
                    const bottom = top + slot.height
                    // Prepare the next section before its heading enters the viewport.
                    const distance = top > readingY ? top - readingY
                        : bottom >= readingY ? 0 : readingY - bottom + page.height / 3
                    if (distance < nearest) {
                        nearest = distance
                        next = slot
                    }
                }
                if (next)
                    loadingSection = next
            }

            function cancelJump() {
                jumpSection = null
                if (indexRail?.clearRequestedRow())
                    pageGlide.cancelGlide("section interrupted")
                scheduleLoad()
            }

            function destination(target, atEnd) {
                const limit = Math.max(0, page.contentHeight - page.height)
                return atEnd ? limit : Math.max(0, Math.min(limit, y + target.y - root.sectionOffset))
            }

            function finishJump() {
                const target = jumpSection
                if (!target || !target.ready || !page.enabled) return
                const end = destination(target, jumpToEnd)
                const animate = jumpSmoothly && !root.reducedMotion && Math.abs(end - page.contentY) <= page.height
                jumpSection = null
                if (animate)
                    pageGlide.glideTo(end)
                else
                    page.contentY = end
                scheduleLoad()
            }
            function offsetFor(key) {
                let offset = root.profile ? franchiseHeading.height + 30 : 0
                for (const preceding of order) {
                    if (preceding === key) break
                    offset += targets[preceding].height + spacing
                }
                return offset
            }

            Item {
                id: franchiseHeading
                visible: !!root.profile
                width: parent.width
                // Keep the heading's footprint while the wordmark decodes.
                height: root.franchiseMark.toString().length
                    ? Math.max(franchiseImage.height, headingText.implicitHeight) : headingText.implicitHeight
                Image {
                    id: franchiseImage
                    objectName: "wizardingFranchiseWordmark"
                    visible: status === Image.Ready
                    width: Math.min(parent.width, root.titleSize * 4.6)
                    height: root.titleSize * 1.16
                    fillMode: Image.PreserveAspectFit
                    horizontalAlignment: Image.AlignLeft
                    source: root.franchiseMark
                    Accessible.role: Accessible.Heading
                    Accessible.name: root.heading
                }
                Text {
                    id: headingText
                    visible: !franchiseImage.visible
                    width: parent.width
                    text: root.heading
                    color: theme.ink
                    font.family: root.textFamily
                    font.pixelSize: root.titleSize
                    wrapMode: Text.Wrap
                    Accessible.role: Accessible.Heading
                }
            }

            SectionSlot {
                id: novelsSection
                key: "novels"
                objectName: "wizardingNovelsSection"
                revealWhileLoading: root.desktopLibrary
                available: root.desktopLibrary ? root.libraryBookCount > 0
                    : root.novels.length > 0 || root.bookShelves.length > 0

                UniverseWidgetLoading {
                    id: booksLoading
                    objectName: "wizardingBooksLoading"
                    readonly property real sectionTop: sections.y + novelsSection.y
                    readonly property real shelfTop: novelsSection.loadedBody?.shelfTop || 0
                    failed: novelsSection.failed || novelsSection.loadedBody?.libraryFailed === true
                    message: failed ? qsTr("Books are unavailable") : qsTr("Loading books…")
                    viewportTop: Math.max(0, page.contentY + root.sectionOffset - sectionTop - y)
                    visible: root.desktopLibrary && novelsSection.available && height > 0
                        && sectionTop + y < page.contentY + page.height
                        && sectionTop + novelsSection.height > page.contentY
                        && (failed || novelsSection.loadedBody?.libraryPresented !== true)
                    y: shelfTop
                    width: novelsSection.width
                    height: Math.max(0, novelsSection.height - y)
                    z: 1
                }

                body: Column {
                    readonly property real shelfTop: libraryLoader.y
                    readonly property bool libraryPresented: libraryLoader.status === Loader.Ready && libraryLoader.item.presentationReady
                    readonly property bool libraryFailed: libraryLoader.status === Loader.Error

                    Item {
                        visible: !root.profile
                        width: parent.width
                        height: root.titleSize * 1.02 * (wordmark.stacked ? 2 : 1)
                        Accessible.role: Accessible.Heading
                        Accessible.name: qsTr("The Wizarding World")

                        Image {
                            id: wordmark
                            readonly property bool stacked: 722 * root.titleSize / 75 > parent.width
                            width: (stacked ? 498 : 722) * root.titleSize / 75
                            height: parent.height
                            source: root.asset(stacked ? "wizarding-title-stacked.png" : "wizarding-title-regular.png")
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                        }
                    }
                    Item { visible: !root.profile; width: 1; height: Math.min(34, Math.max(18, root.width * 0.0235)) }
                    SectionHeading {
                        objectName: "wizardingBooksHeading"
                        text: root.profile || root.desktopLibrary ? qsTr("Books") : qsTr("The novels")
                    }
                    Item { width: 1; height: 20 }
                    Loader {
                        id: libraryLoader
                        active: root.desktopLibrary && novelsSection.available
                        visible: active
                        width: novelsSection.width
                        // Resolve dynamically so Android never loads the desktop 3D shelf.
                        source: active ? Qt.resolvedUrl("UniverseLibrary.qml") : ""
                        Binding { target: libraryLoader.item; property: "visitKey"; value: root.universeName; when: !!libraryLoader.item }
                        Binding { target: libraryLoader.item; property: "categories"; value: root.libraryCategories; when: !!libraryLoader.item }
                        Binding { target: libraryLoader.item; property: "viewport"; value: page; when: !!libraryLoader.item }
                        Binding { target: libraryLoader.item; property: "reducedMotion"; value: root.reducedMotion; when: !!libraryLoader.item }
                        Connections {
                            target: libraryLoader.item
                            function onBookRequested(entry) { root.activate(entry) }
                        }
                    }
                    Loader {
                        active: !root.desktopLibrary && root.profile?.androidContinuousLibrary === true
                        visible: active
                        width: novelsSection.width
                        sourceComponent: WizardingBookcase {
                            objectName: "wizardingContinuousLibrary"
                            groups: root.bookGroups.concat(root.companionBookGroups)
                            books: []
                            columns: width < 788 ? 4 : Math.max(4, Math.floor((width - 70) / 170))
                            textFamily: root.textFamily
                            desktopCase: root.asset("bookcase-desktop.png")
                            compactCase: root.asset("bookcase-compact.png")
                            singleTierCase: root.asset("bookcase-single-tier.png")
                            preserveCovers: true
                            useWorkAuthor: root.profile?.useWorkAuthor === true
                            reducedMotion: root.reducedMotion
                            onBookRequested: entry => root.activate(entry)
                        }
                    }
                    Repeater {
                        model: root.desktopLibrary || root.profile?.androidContinuousLibrary ? []
                            : root.profile ? root.bookGroups.concat(root.companionBookGroups)
                                           : [{ title: "", items: root.novels }]
                        delegate: BookcaseGroup {}
                    }
                    Column {
                        visible: !root.desktopLibrary && root.bookShelves.length > 0
                        width: parent.width
                        spacing: 28
                        Repeater {
                            model: root.desktopLibrary ? [] : root.bookShelves
                            delegate: CatalogueRow {}
                        }
                    }
                }
            }
            SectionSlot {
                id: continuationsSection
                key: "continuations"
                objectName: "wizardingContinuationsSection"
                available: root.continuationRows.length > 0
                estimatedHeight: sections.sectionEstimate * root.continuationRows.length
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Continuations") }
                    Repeater {
                        model: root.continuationRows
                        delegate: BookcaseGroup {}
                    }
                }
            }
            SectionSlot {
                id: comicsSection
                key: "comics"
                objectName: "wizardingComicsSection"
                available: root.comicWorks.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Comics"); visible: !root.comicBill.length }
                    WizardingGroupTabs {
                        width: parent.width
                        titles: root.comicChronologyGroups.map(group => group.title)
                        textFamily: root.textFamily
                        currentIndex: root.comicGroupIndex
                        automationPrefix: "wizardingComicSeriesTab_"
                        onGroupRequested: index => root.comicGroupIndex = index
                    }
                    Loader {
                        width: parent.width
                        active: root.comicChronology.length > 0
                        visible: active
                        sourceComponent: MangaUniverseCoverFlow {
                            objectName: "wizardingChronologicalComics"
                            width: comicsSection.width
                            height: Math.min(implicitHeight, 480)
                            volumes: root.comicChronology
                            seriesTitle: root.comicChronologyGroups[root.comicGroupIndex]?.title || ""
                            tokenFor: entry => String(root.comicChronology.indexOf(entry) + 1)
                            reducedMotion: root.reducedMotion
                            onVolumeRequested: entry => root.activate(entry)
                        }
                    }
                    Loader {
                        width: parent.width
                        active: root.comicBill.length === 2
                        visible: active
                        sourceComponent: EditorialDoubleFeature {
                            objectName: "wizardingComicDoubleFeature"
                            width: comicsSection.width
                            films: root.comicBill
                            billTitle: root.universeName === "Dexter" ? qsTr("Comics") : qsTr("COMICS DOUBLE FEATURE")
                        }
                    }
                    Rectangle {
                        id: comicsPanel
                        visible: !!root.comics?.series && !root.profile?.chronologicalComics
                        readonly property bool compactLayout: width < 600
                        width: parent.width
                        height: compactLayout ? 384 : 400
                        radius: 18
                        border.color: "#39ffffff"
                        gradient: Gradient {
                            GradientStop { position: 0; color: "#451e2128" }
                            GradientStop { position: 1; color: "#5211141c" }
                        }
                        KeyboardAction {
                            objectName: "wizardingComicSeries"
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 18
                            width: comicTitle.width + 24
                            height: comicTitle.height + 14
                            focusRadius: 8
                            accessibleName: qsTr("Open %1").arg(root.comics?.title || "")
                            onTriggered: if (root.comics) root.activate(root.comics.series)
                            Text {
                                id: comicTitle
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, comicsPanel.width - 56)
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: root.comics?.title || ""
                                color: theme.ink
                                font.family: root.textFamily
                                font.pixelSize: comicsPanel.compactLayout ? 19 : 28
                            }
                        }
                        CoverFan {
                            objectName: "wizardingComicFan"
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: comicsPanel.compactLayout ? 86 : Math.round((comicsPanel.height - height) / 2 + 30)
                            width: Math.min(comicsPanel.width - 24, 560)
                            compactLayout: comicsPanel.compactLayout
                            reducedMotion: root.reducedMotion
                            books: (root.comics?.volumes || []).map(volume => ({
                                cover: volume.cover, title: volume.title, c1: "#532f49", c2: "#1d121b" }))
                            onActivated: index => root.activate(root.comics.volumes[index])
                        }
                    }
                    Grid {
                        id: comicFans
                        width: parent.width
                        visible: root.comicFanGroups.length > 0
                        columns: width >= 780 && root.comicFanGroups.length > 1 ? 2 : 1
                        columnSpacing: 24
                        rowSpacing: 28
                        Repeater {
                            model: root.comicFanGroups
                            delegate: KeyboardAction {
                                id: fanAction
                                required property var modelData
                                objectName: "wizardingComicGroup_" + modelData.key
                                width: (comicFans.width - (comicFans.columns - 1) * comicFans.columnSpacing)
                                       / comicFans.columns
                                height: fanLabel.height + groupFan.height
                                accessibleName: qsTr("See all %1 comics").arg(modelData.title)
                                focusRadius: 12
                                onTriggered: root.showShelf(modelData, fanAction)

                                SectionHeading {
                                    id: fanLabel
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: fanAction.modelData.title
                                }
                                CoverFan {
                                    id: groupFan
                                    objectName: "wizardingComicGroupArt"
                                    y: fanLabel.height
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(parent.width, 560)
                                    compactLayout: width < 460
                                    reducedMotion: root.reducedMotion
                                    decorative: true
                                    boundSpread: true
                                    books: fanAction.modelData.previewIds.map(id =>
                                        fanAction.modelData.items.find(entry => entry.id === id))
                                        .filter(Boolean)
                                        .map(entry => ({ cover: entry.cover || root.sagaAsset(fanAction.modelData.previewCovers?.[entry.id]), title: entry.title,
                                            c1: "#532f49", c2: "#1d121b" }))
                                }
                            }
                        }
                    }
                    Repeater {
                        model: root.comicPosterRows
                        delegate: CatalogueRow {}
                    }
                }
            }
            SectionSlot {
                id: filmsSection
                key: "films"
                objectName: "wizardingFilmsSection"
                available: root.films.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: root.screenLabel }
                    // Opt-in: keep the house cinema wall, but give the screen groups
                    // explicit page-level tab navigation. Legacy profiles use the
                    // cinema's existing grouping/navigation unchanged.
                    WizardingGroupTabs {
                        id: screenTabs
                        objectName: "wizardingScreenTabs"
                        width: parent.width
                        titles: root.screenTabsEnabled ? root.screenGroups.map(group => group.title) : []
                        textFamily: root.textFamily
                        currentIndex: root.screenGroupIndex
                        automationPrefix: "wizardingScreenSeries_"
                        onGroupRequested: index => root.screenGroupIndex = index

                        Keys.onDownPressed: event => {
                            if (screenTabs.needsPicker) return
                            for (const child of screenCinema.children) {
                                if (child.objectName === "wizardingCinemaStage") {
                                    child.forceActiveFocus(Qt.TabFocusReason)
                                    event.accepted = true
                                    break
                                }
                            }
                        }
                    }
                    WizardingCinema {
                        id: screenCinema
                        objectName: "wizardingScreenCinema"
                        width: parent.width
                        textFamily: root.textFamily
                        films: root.films
                        numberedScreens: root.profile?.numberedScreens === true
                        filmGroups: root.screenTabsEnabled ? [root.screenGroups[root.screenGroupIndex] || root.screenGroups[0]]
                            : root.profile ? root.screenGroups : [{ title: qsTr("Harry Potter"), items: root.films.slice(0, 8) },
                               { title: qsTr("Fantastic Beasts"), items: root.films.slice(8) }]
                        wall: root.asset("cinema-wall.png")
                        compactWall: root.asset("cinema-wall-compact.png")
                        viewportHeight: root.height
                        expandedWall: !root.compact && indexRail.collapsed
                        reducedMotion: root.reducedMotion
                        onFilmRequested: film => root.activate(film)
                    }
                }
            }
            SectionSlot {
                id: televisionSection
                key: "television"
                objectName: "wizardingTelevisionSection"
                available: root.episodeGroups.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: root.televisionLabel }
                    Loader {
                        width: parent.width
                        active: televisionSection.available
                        sourceComponent: WizardingCinema {
                            width: televisionSection.width
                            textFamily: root.textFamily
                            films: root.episodes
                            numberedScreens: root.profile?.numberedScreens === true
                            filmGroups: root.episodeGroups
                            wall: root.asset("cinema-wall.png")
                            compactWall: root.asset("cinema-wall-compact.png")
                            viewportHeight: root.height
                            expandedWall: !root.compact && indexRail.collapsed
                            reelWear: true
                            reducedMotion: root.reducedMotion
                            onFilmRequested: season => root.activate(season)
                        }
                    }
                }
            }
            SectionSlot {
                id: seriesCarouselSection
                key: "seriesCarousel"
                objectName: "wizardingSeriesCarouselSection"
                available: root.seriesSlides.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: root.carouselLabel }
                    Loader {
                        width: parent.width
                        active: seriesCarouselSection.available
                        sourceComponent: FeaturedCarousel {
                            objectName: "wizardingSeriesCarousel"
                            width: seriesCarouselSection.width
                            kicker: root.carouselLabel
                            primaryLabel: qsTr("Watch")
                            secondaryLabel: ""
                            searchLabel: qsTr("Search %1").arg(root.carouselLabel)
                            slides: root.seriesSlides
                            onPrimaryClicked: index => root.activate(root.seriesSlides[index])
                            onSearchClicked: invoker => root.showShelf({
                                title: root.carouselLabel, items: root.seriesLibrary, focusSearch: true
                            }, invoker)
                        }
                    }
                }
            }
            SectionSlot {
                id: seriesReelsSection
                key: "seriesReels"
                objectName: "wizardingSeriesReelsSection"
                available: root.seriesReels.length > 0
                body: Column {
                    spacing: 24
                    SectionHeading { text: root.seriesReelLabel }
                    WizardingGroupTabs {
                        width: parent.width
                        titles: root.seriesReels.map(group => group.title)
                        textFamily: root.textFamily
                        currentIndex: root.seriesReelIndex
                        automationPrefix: "wizardingReelTab_"
                        onGroupRequested: index => root.seriesReelIndex = index
                    }
                    Loader {
                        width: parent.width
                        active: seriesReelsSection.available
                        sourceComponent: TheatreStrip {
                            readonly property var group: root.seriesReels[root.seriesReelIndex]
                            objectName: "wizardingSeriesReel_" + (group?.key || "")
                            catalogueMode: true
                            heading: group?.title || ""
                            stills: (group?.items || []).map(root.reelEntry)
                            onFrameRequested: entry => root.activate(entry)
                        }
                    }
                }
            }
            SectionSlot {
                id: mangaSection
                key: "manga"
                objectName: "wizardingMangaSection"
                available: root.mangaShelves.length > 0
                estimatedHeight: sections.sectionEstimate * root.mangaShelves.length
                body: Column {
                    Repeater {
                        model: root.mangaShelves
                        delegate: Loader {
                            id: mangaShelf
                            required property var modelData
                            width: mangaSection.width
                            readonly property var work: modelData.items.length === 1 ? modelData.items[0] : null
                            sourceComponent: work && (modelData.volumeShowcase || work.volumeCount > 0)
                                             ? volumeShowcase : standardMangaRow

                            Component {
                                id: standardMangaRow
                                CatalogueRow { modelData: mangaShelf.modelData }
                            }
                            Component {
                                id: volumeShowcase
                                Column {
                                    id: volumeShelf
                                    readonly property var work: mangaShelf.work
                                    readonly property bool numbered: work.volumeCount > 0
                                    width: mangaShelf.width
                                    spacing: 12
                                    SectionHeading { text: mangaShelf.modelData.title }
                                    MangaUniverseCoverFlow {
                                        id: volumeFlow
                                        objectName: "wizardingMangaFlow_" + mangaShelf.modelData.key
                                        width: parent.width
                                        forceGlassTable: volumeShelf.numbered
                                        height: Math.min(implicitHeight, 440)
                                        volumes: volumeShelf.numbered
                                            ? Array.from({ length: volumeShelf.work.volumeCount }, (_, index) => ({
                                                number: index + 1, cover: index === 0 ? volumeShelf.work.cover : "", binding: "right"
                                            }))
                                            : mangaShelf.modelData.items
                                        seriesTitle: volumeShelf.work.title
                                        coverFor: volume => volumeShelf.numbered
                                            ? root.seriesVolumeCover(volumeShelf.work, volume) : (volume.cover || "")
                                        tokenFor: volume => String(volume.number || 1)
                                        reducedMotion: root.reducedMotion
                                        pressHandler: volumeShelf.numbered ? index => volumeFlow.opened(index) : null
                                        onVolumeRequested: volume => root.activate(volumeShelf.numbered
                                            ? Object.assign({}, volumeShelf.work, { requestedVolumeNumber: volume.number }) : volume)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            SectionSlot {
                id: liveActionSection
                key: "liveAction"
                objectName: "wizardingLiveActionSection"
                available: root.liveAction.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Live Action") }
                    Loader {
                        width: parent.width
                        active: liveActionSection.available
                        sourceComponent: WizardingCinema {
                            width: liveActionSection.width
                            textFamily: root.textFamily
                            films: root.liveAction
                            filmGroups: root.liveActionGroups
                            wall: root.asset("cinema-wall.png")
                            compactWall: root.asset("cinema-wall-compact.png")
                            viewportHeight: root.height
                            expandedWall: !root.compact && indexRail.collapsed
                            reducedMotion: root.reducedMotion
                            onFilmRequested: work => root.activate(work)
                        }
                    }
                }
            }
            CoverRackSection {
                id: audioSection
                loadingMessage: qsTr("Loading audiobooks…")
                failureMessage: qsTr("Audiobooks are unavailable")
                key: "audiobooks"
                objectName: "wizardingAudiobooksSection"
                available: root.recordings.length > 0
                body: Column {
                    readonly property alias rack: audiobookRack
                    readonly property real rackTop: audiobookRack.y
                    spacing: 20
                    SectionHeading { text: qsTr("Audiobooks") }
                    WizardingGroupTabs {
                        width: parent.width
                        titles: root.audioEditionTabs
                            ? root.editions.map(edition => edition.label ? qsTr("%1 (%2)").arg(edition.name).arg(edition.label) : edition.name)
                                .concat(root.companionRecordings.length ? [qsTr("Companion")] : [])
                                .concat(root.rackDramaRecordings.length ? [qsTr("Radio & Full-Cast Adaptations")] : [])
                            : []
                        textFamily: root.textFamily
                        currentIndex: root.audioGroupIndex
                        automationPrefix: "wizardingAudioTab_"
                        pickerName: "wizardingAudioPicker"
                        pickerLabel: qsTr("Narrator")
                        pickerDescription: qsTr("Choose an audiobook narrator or edition")
                        onGroupRequested: index => root.pickAudioGroup(index)
                    }
                    WizardingShelves {
                        id: audiobookRack
                        objectName: "wizardingAudiobookRack"
                        deferArtwork: true
                        viewportTop: audioSection.rackViewportTop
                        viewportHeight: audioSection.rackViewportHeight
                        opacity: audioSection.presented ? 1 : 0
                        enabled: audioSection.presented
                        width: parent.width
                        textFamily: root.textFamily
                        entries: root.displayedRecordings
                        selectedId: root.selectedRecording || root.displayedRecordings[0]?.id || ""
                        reducedMotion: root.reducedMotion
                        firstTile: root.audioEditionTabs ? null : narratorTile
                        recordingStyle: true
                        Component {
                            id: narratorTile
                            WizardingNarrator {
                                textFamily: root.textFamily
                                edition: root.narration
                                portrait: root.profile ? root.sagaAsset(root.narration.portrait)
                                                       : (root.asset(Data.voices[root.narration.key]) || "")
                                canStep: root.editions.length > 1
                                onStepRequested: direction => root.stepNarrator(direction)
                            }
                        }
                        onItemRequested: entry => {
                            root.selectedRecording = entry.id
                            root.activate(entry)
                        }
                    }
                    Repeater {
                        model: root.audioEditionTabs ? [] : root.audioCompanionShelves
                        delegate: CatalogueRow {}
                    }
                }
            }
            SectionSlot {
                id: audioDramasSection
                key: "audioDramas"
                objectName: "wizardingAudioDramasSection"
                available: root.audioDramaShelves.length > 0 && !root.profile?.audioDramasInRack
                estimatedHeight: 46 + 300 * root.audioDramaShelves.length
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Audio Dramas") }
                    Repeater {
                        model: root.profile?.audioDramasInRack ? [] : root.audioDramaShelves
                        delegate: CatalogueRow {}
                    }
                }
            }
            CoverRackSection {
                id: albumsSection
                loadingMessage: qsTr("Loading soundtracks…")
                failureMessage: qsTr("Soundtracks are unavailable")
                key: "soundtracks"
                objectName: "wizardingSoundtracksSection"
                available: root.albums.length > 0 || root.additionalScores.length > 0 || root.scoreShelves.length > 0
                body: Column {
                    readonly property alias rack: soundtrackRack
                    readonly property real rackTop: albumColumn.y + soundtrackRack.y
                    spacing: 15
                    SectionHeading { text: qsTr("Soundtracks") }
                    Column {
                        id: albumColumn
                        width: parent.width
                        Text {
                            visible: !root.wizardingEditorial && (!root.profile || (!!root.profile.albumHeading && !root.soundtrackGroups.length))
                            height: visible ? 32 : 0
                            color: theme.ink
                            font.family: root.textFamily
                            font.pixelSize: 19
                            text: root.profile?.albumHeading || qsTr("Harry Potter")
                        }
                        WizardingGroupTabs {
                            width: parent.width
                            titles: root.soundtrackGroups.map(group => group.title)
                            textFamily: root.textFamily
                            currentIndex: root.albumGroupIndex
                            automationPrefix: "wizardingAlbumSeries_"
                            onGroupRequested: index => root.albumGroupIndex = index
                        }
                        WizardingShelves {
                            id: soundtrackRack
                            objectName: "wizardingSoundtrackRack"
                            width: parent.width
                            textFamily: root.textFamily
                            deferArtwork: true
                            viewportTop: albumsSection.rackViewportTop
                            viewportHeight: albumsSection.rackViewportHeight
                            opacity: albumsSection.presented ? 1 : 0
                            enabled: albumsSection.presented
                            entries: root.soundtrackGroups.length
                                ? root.soundtrackGroups[root.albumGroupIndex]?.items || []
                                : root.albums
                            dividerTitle: root.profile ? (root.soundtrackGroups.length ? "" : (root.profile.albumDividerTitle || ""))
                                : (root.albumGroupIndex === 0 ? qsTr("Fantastic Beasts") : "")
                            available: root.musicAvailable
                            reducedMotion: root.reducedMotion
                            onItemRequested: entry => root.activate(entry)
                        }
                    }
                    Repeater {
                        model: root.scoreShelves
                        delegate: CatalogueRow {}
                    }
                }
            }
            SectionSlot {
                id: doubleBillSection
                key: "doubleBill"
                objectName: "wizardingTwoTitleSection"
                available: root.screenDoubleBills.length > 0
                estimatedHeight: sections.sectionEstimate * root.screenDoubleBills.length
                body: Column {
                    spacing: sections.spacing
                    Repeater {
                        model: root.screenDoubleBills
                        delegate: AnimeDoubleFeature {
                            required property int index
                            required property var modelData
                            objectName: "wizardingTwoTitleBill" + (index ? "_" + index : "")
                            width: doubleBillSection.width
                            textFamily: root.textFamily
                            films: modelData.items
                            billTitle: modelData.title || ""
                            banner: root.heading.toUpperCase()
                            footerText: ""
                            tag: ""
                            tomato: "#64392f"
                            turquoise: "#30463a"
                            mustard: "#e7bf76"
                            wall: root.asset("cinema-wall.png")
                            onFilmRequested: entry => root.activate(entry)
                        }
                    }
                }
            }
            SectionSlot {
                id: beyondSection
                key: "beyond"
                objectName: "wizardingBeyondSection"
                available: root.beyondRows.length > 0
                estimatedHeight: 46 + 300 * root.beyondRows.length
                body: Column {
                    spacing: 28
                    Text {
                        text: root.beyondLabel
                        color: "#f5ead6"
                        font.family: root.textFamily
                        font.pixelSize: 36
                    }
                    Repeater {
                        model: root.beyondRows
                        delegate: CatalogueRow {}
                    }
                }
            }
            component EditorialDoubleFeature: AnimeDoubleFeature {
                textFamily: root.textFamily
                banner: ""
                footerText: ""
                tag: ""
                tomato: "#9e252c"
                turquoise: "#557570"
                mustard: "#efbd74"
                onFilmRequested: entry => root.activate(entry)
            }

            SectionSlot {
                id: behindTheScenesSection
                key: "behindTheScenes"
                objectName: "wizardingBehindTheScenesSection"
                available: root.behindRows.length > 0
                estimatedHeight: 46 + 300 * root.behindRows.length
                body: Column {
                    spacing: 28
                    Repeater {
                        model: root.behindRows
                        delegate: Loader {
                            id: behindRow
                            required property var modelData
                            width: behindTheScenesSection.width
                            sourceComponent: modelData.items.length === 2 && modelData.items.every(entry => entry.medium === "screen")
                                ? documentaryBill : standardBehindRow

                            Component {
                                id: documentaryBill
                                EditorialDoubleFeature {
                                    objectName: "wizardingDocumentaryBill_" + behindRow.modelData.key
                                    films: behindRow.modelData.items
                                    billTitle: behindRow.modelData.title
                                }
                            }
                            Component {
                                id: standardBehindRow
                                CatalogueRow { modelData: behindRow.modelData }
                            }
                        }
                    }
                }
            }
            SectionSlot {
                id: featuredSection
                key: "featured"
                objectName: "wizardingFeaturedSection"
                available: !!root.feature?.trailer
                estimatedHeight: 46 + Math.min(500, Math.max(290, root.width * 0.38))
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Featured") }
                    WizardingFeatured {
                        id: featureCard
                        width: parent.width
                        textFamily: root.textFamily
                        viewportWidth: root.width
                        title: root.feature?.title || ""
                        artwork: root.profile ? root.sagaAsset(root.feature?.cover) : root.asset(root.feature?.cover)
                        credit: root.profile ? (root.feature?.credit || "") : qsTr("HBO ORIGINAL SERIES")
                        releaseLabel: root.profile ? (root.feature?.releaseLabel || "") : qsTr("December 25, 2026")
                        playbackAvailable: root.musicAvailable
                        onTrailerRequested: root.trailerRequested({ videoId: root.feature.trailer,
                            title: featureCard.title, cover: String(featureCard.artwork || "") })
                    }
                }
            }
            SectionSlot {
                id: gallerySection
                key: "gallery"
                objectName: "wizardingGallerySection"
                available: root.gallery.length > 0
                body: Column {
                    spacing: 20
                    SectionHeading { text: qsTr("Gallery") }
                    WizardingGallery {
                        width: parent.width
                        pictures: root.gallery
                        viewportWidth: root.width
                        onPictureRequested: index => root.showGallery(index)
                    }
                }
            }
            SectionSlot {
                id: infoSection
                key: "information"
                objectName: "wizardingInformationSection"
                available: root.profile?.hideInformation !== true
                    && (root.filmCredits ? !!root.informationData?.filmPeople?.length : !!root.informationSummary.trim())
                minimumHeight: Math.max(0, page.height - root.sectionOffset - 96)
                estimatedHeight: Math.max(minimumHeight, sections.sectionEstimate)
                body: Column {
                    spacing: 20
                    Loader {
                        width: infoSection.width
                        // an unloaded roll keeps no height (switching from Dexter to a folio Universe)
                        height: status === Loader.Ready && item ? item.implicitHeight : 0
                        active: root.filmCredits
                        sourceComponent: UniverseFilmCredits {
                            width: infoSection.width
                            viewportHeight: root.height
                            headingFamily: root.textFamily
                            peopleNameFamily: fraunces.status === FontLoader.Ready ? fraunces.name : theme.ui
                            title: root.heading
                            heading: root.informationTitle
                            people: root.informationData?.filmPeople || []
                            peopleHeading: root.informationData?.creditsPeopleHeading || ""
                            summary: root.informationData?.creditsOnly ? "" : root.informationSummary
                            sourceTitle: root.informationData?.sourceTitle || ""
                            catalogues: root.informationCatalogues
                            scenic: root.informationData?.scenicCredits || null
                            scenicArtwork: root.sagaAsset(scenic?.art)
                            backdrop: root.sagaAsset(root.informationData?.creditsBackdrop)
                        }
                    }
                    SectionHeading {
                        objectName: "wizardingInformationHeading"
                        visible: !root.filmCredits
                        text: root.informationTitle
                    }
                    WizardingInformation {
                        visible: !root.filmCredits
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFamily: root.textFamily
                        width: Math.min(parent.width, 880)
                        compact: root.width <= 620
                        viewportWidth: root.width
                        folioMode: !!root.informationData
                        centeredQuote: root.informationData?.centeredQuote === true
                        creator: root.informationData?.creator || ""
                        sourceTitle: root.informationData?.sourceTitle || ""
                        sourceUrl: root.informationData?.sourceUrl || ""
                        licenseName: root.informationData?.licenseName || ""
                        licenseUrl: root.informationData?.licenseUrl || ""
                        catalogues: root.informationCatalogues
                        appleBooksMark: root.asset("apple-books.png")
                        cinemetaMark: root.asset("cinemeta.svg")
                        summary: root.informationData ? root.informationSummary
                            : root.profile ? root.profile.summary : defaultSummary
                        summaryFormat: root.informationData || root.profile ? Text.PlainText : Text.RichText
                        facts: root.informationData ? [] : root.profile ? root.profile.facts : [
                            { label: qsTr("Creator"), value: "J.K. Rowling" },
                            { label: qsTr("Books & scripts"), value: String(root.books.length) },
                            { label: qsTr("Films"), value: qsTr("%1 · 2001 to 2022").arg(root.films.length) },
                            { label: qsTr("Television"), value: qsTr("%1 series").arg(root.screens.filter(entry => entry.type === "series").length) },
                            { label: qsTr("Screen specials"), value: String(root.screens.filter(entry => entry.type !== "series").length) },
                            { label: qsTr("Audio recordings"), value: String(root.recordings.length) },
                            { label: qsTr("Score releases"), value: String(root.albums.length + root.music.filter(entry => entry.browseId).length) }
                        ]
                    }
                }
            }
        }
    }

    component CoverRackSection: SectionSlot {
        id: coverSection
        required property string loadingMessage
        required property string failureMessage
        revealWhileLoading: true
        readonly property WizardingShelves rack: loadedBody?.rack ?? null
        readonly property real rackTop: loadedBody?.rackTop ?? 0
        readonly property real rackHeight: rack ? (rack.slots > 0 ? rack.height : 0) : height
        readonly property real rackViewportTop: page.contentY + root.sectionOffset - sections.y - y - rackTop
        readonly property real rackViewportHeight: Math.max(0, page.height - root.sectionOffset)
        readonly property bool rackInView: visible && rackHeight > 0 && rackViewportHeight > 0
            && rackViewportTop < rackHeight && rackViewportTop + rackViewportHeight > 0
        property int presentedVisit: -1
        readonly property bool presented: presentedVisit === sections.visit
        readonly property int presentableVisit: rackInView && rack?.presentationRowReady ? sections.visit : -1
        onPresentableVisitChanged: if (presentableVisit >= 0) presentedVisit = presentableVisit
        readonly property bool waiting: rackInView && !presented && !failed
        onWaitingChanged: if (!waiting) grace.elapsed = false

        Timer {
            id: grace
            property bool elapsed: false
            interval: 300
            running: coverSection.waiting && !elapsed
            onTriggered: elapsed = true
        }

        UniverseWidgetLoading {
            objectName: coverSection.objectName + "Loading"
            y: coverSection.rackTop
            width: coverSection.width
            height: coverSection.rackHeight
            z: 1
            visible: coverSection.rackInView
                && (coverSection.failed || (coverSection.waiting && grace.elapsed))
            failed: coverSection.failed
            reducedMotion: root.reducedMotion
            message: failed ? coverSection.failureMessage : coverSection.loadingMessage
            viewportTop: Math.max(0, coverSection.rackViewportTop)
        }
    }

    component SectionSlot: Item {
        id: slot
        required property string key
        required property bool available
        required property Component body
        property bool revealWhileLoading: false
        property real estimatedHeight: sections.sectionEstimate
        property real minimumHeight: 0
        property real measuredHeight: -1
        property int mountedVisit: -1
        property int failedVisit: -1
        readonly property bool first: sections.order[0] === key
        readonly property bool ready: content.status === Loader.Ready
        readonly property Item loadedBody: ready ? content.item : null
        readonly property bool failed: failedVisit === sections.visit

        width: sections.width
        visible: available && sections.order.includes(key)
        y: visible ? sections.offsetFor(key) : 0
        height: available ? Math.max(minimumHeight, measuredHeight >= 0 ? measuredHeight : estimatedHeight) : 0

        function recordHeight() {
            if (!ready || !content.item) return
            const measured = content.item.implicitHeight
            if (measured === measuredHeight || measured <= 0) return
            const oldHeight = height
            const newHeight = Math.max(minimumHeight, measured)
            const oldBottom = sections.y + y + oldHeight
            const readingY = page.contentY + root.sectionOffset
            // Keep the material the user is reading in place when an earlier
            // section's actual height replaces its reservation.
            const shift = oldBottom <= readingY ? newHeight - oldHeight
                : sections.y + y <= readingY ? Math.min(0, oldBottom + newHeight - oldHeight - readingY - 1) : 0
            if (root.visible && page.contentY > 0 && shift !== 0)
                pageGlide.shiftForLayout(shift, () => { slot.measuredHeight = measured })
            else
                measuredHeight = measured
            sections.scheduleLoad()
        }

        Loader {
            id: content
            width: slot.width
            visible: status === Loader.Ready
            active: slot.available && sections.order.includes(slot.key)
                && (slot.first || slot.mountedVisit === sections.visit || sections.loadingSection === slot)
            asynchronous: !slot.first
            sourceComponent: slot.body

            onLoaded: {
                if (!slot.first) slot.mountedVisit = sections.visit
                item.forceLayout()
                slot.recordHeight()
                if (sections.loadingSection === slot) sections.loadingSection = null
                sections.scheduleLoad()
            }
            onActiveChanged: if (!active) slot.measuredHeight = -1
            onStatusChanged: if (status === Loader.Error) {
                slot.failedVisit = sections.visit
                if (sections.loadingSection === slot) sections.loadingSection = null
                if (sections.jumpSection === slot) sections.cancelJump()
                sections.scheduleLoad()
            }
        }
        Connections {
            target: content.status === Loader.Ready ? content.item : null
            function onImplicitHeightChanged() { slot.recordHeight() }
        }
    }

    component BookcaseGroup: Column {
        id: branch
        required property var modelData
        width: sections.width
        bottomPadding: root.profile ? 22 : 0
        spacing: 12
        // Keep the established cover size while adding columns on wider shelves.
        readonly property int bookColumns: width < 788 ? 4
            : Math.max(4, Math.floor((width - 70) / 170))
        SectionHeading {
            visible: root.profile !== null
            text: branch.modelData.title
            wrapMode: Text.Wrap
            width: parent.width
        }
        Repeater {
            model: Math.ceil(branch.modelData.items.length / (2 * branch.bookColumns))
            delegate: WizardingBookcase {
                required property int index
                objectName: "wizardingBookcase_" + index
                width: branch.width
                columns: branch.bookColumns
                books: branch.modelData.items.slice(index * 2 * branch.bookColumns,
                                                    (index + 1) * 2 * branch.bookColumns)
                desktopCase: root.asset("bookcase-desktop.png")
                compactCase: root.asset("bookcase-compact.png")
                singleTierCase: root.asset("bookcase-single-tier.png")
                preserveCovers: root.profile !== null
                useWorkAuthor: root.profile?.useWorkAuthor === true
                reducedMotion: root.reducedMotion
                onBookRequested: entry => root.activate(entry)
            }
        }
    }

    component CatalogueRow: PosterRail {
        id: catalogueRow
        required property var modelData
        objectName: "wizardingRow_" + catalogueRow.modelData.key
        width: sections.width
        title: catalogueRow.modelData.title
        headerTextFamily: root.textFamily
        items: catalogueRow.modelData.items
        visualProfile: "gallery"
        itemLimit: 8
        squareArtwork: catalogueRow.modelData.square === true
        fitArtwork: squareArtwork
        seeAllAutomationId: catalogueRow.objectName + "SeeAll"
        seeAllPin: root.profile && catalogueRow.items.length > 0 ? catalogueRow.modelData
            : catalogueRow.items.length > catalogueRow.itemLimit
            || (catalogueRow.items.length > 1 && catalogueRow._fullContentWidth > width)
            ? catalogueRow.modelData : null
        onItemRequested: item => root.activate(item)
        onSeeAllRequested: pin => root.showShelf(pin, null)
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
            objectName: "wizardingSeeAll"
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

    Rectangle {
        id: galleryViewer
        anchors.fill: parent
        z: 3
        color: "#07080b"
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
            anchors.leftMargin: root.compact ? 48 : 84
            anchors.rightMargin: anchors.leftMargin
            anchors.topMargin: 76
            anchors.bottomMargin: 62
            source: root.picture < 0 ? "" : (root.gallery[root.picture]?.cover || "")
            fillMode: Image.PreserveAspectFit
            sourceSize.width: 1080
        }
        UniverseChromeAction {
            objectName: "wizardingGalleryBack"
            anchors.right: parent.right
            anchors.rightMargin: 24
            y: 18
            source: "../assets/icons/lucide/x.svg"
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
            font.family: root.textFamily
            font.pixelSize: 18
            text: root.picture < 0 ? "" : (root.gallery[root.picture]?.title || "")
        }
    }
}
