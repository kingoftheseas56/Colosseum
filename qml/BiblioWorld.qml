// BiblioWorld - the Colosseum world page for books. Owner: A2.
// Keep the carousel, Continue Reading and tab bar shared across all five pages.
import QtQuick
import "Catalog.js" as Catalog
import "BiblioApi.js" as BiblioApi

WorldPage {
    id: biblio
    dockContentLeft: discoverPage.visible ? discoverPage.contentLeft
                     : explorePage.visible ? explorePage.contentLeft : 0
    objectName: "biblioWorld"   // automation identity, like theatreWorld / tankobanWorld
    medium: "Biblio"
    orderedKeyboardRoute: true
    tabBarSource: biblioTabBarItem          // docks under the TopBar when scrolled past (WorldPage)

    property string activeTab: "books"
    readonly property var fallbackBooks: Catalog.biblioTop.map(row => ({
        title: row.caption, cover: row.cover, ratingSource: ""
    }))
    property var bookRows: [{key: "popular", title: qsTr("Popular Books"), items: fallbackBooks}]
    // The global Explicit Content preference (Main.qml binds it, mirrors showExplicitContent's
    // existing guarded-binding pattern one property over — see Main.qml's world-loader onLoaded).
    property bool showExplicit: false

    property var featuredRows: Catalog.biblioFeatured
    signal collectionOpenRequested(var entry)
    // Audiobook shelf routes (the host wires the audiobook page, genre and see-all pages).
    signal audiobookRequested(var item)
    signal audiobookGenreRequested(string genre)
    signal audiobookShelfRequested(string key)

    // The installed ColosseumDB snapshot is independent of the daily refresh.
    // Keep the daily and bundled fallbacks for profiles without the snapshot.
    property var homeCatalogue: typeof BiblioCatalog !== "undefined" ? BiblioCatalog : null
    property var catalogueRows: null
    function _slideFromNative(row, index) {
        var t = BiblioApi.tone(index)
        var r = row || {}
        return {
            title: r.title || "",
            blurb: r.author ? ("By " + r.author + ".") : "Popular on Biblio.",
            art: r.coverUrl || r.cover || "",
            artKind: "poster",
            ghost: "B",
            c1: t[0], c2: t[1],
            raw: r                 // full native BiblioWork row — feeds a direct bookRequested open
        }
    }
    function _refreshFeaturedFromNative() {
        if (!biblio.lifecycleActive)
            return
        if (catalogueRows?.length)
            return
        if (catalogueRows === null)
            catalogueRows = (homeCatalogue?.catalogueHome?.() || []).map(
                row => Object.assign(BiblioApi.bookForRoute(row), {ratingSource: ""}))
        if (catalogueRows.length) {
            const starters = catalogueRows.filter(r => r.bookSeries?.some(s => s.numberText === "1")).slice(0, 4)
            const featured = starters.length === 4 ? starters : catalogueRows.slice(0, 4)
            featuredRows = featured.map(biblio._slideFromNative)
            const remaining = catalogueRows.filter(r => !featured.some(f => f.id === r.id))
            const popular = remaining.slice(0, 20)
            const rest = remaining.slice(20)
            bookRows = [
                {key: "popular", title: qsTr("Popular Books"), items: popular},
                {key: "modern", title: qsTr("21st Century Books"), items: rest.filter(r => Number(r.year) >= 2001).slice(0, 20)},
                {key: "classics", title: qsTr("Classics"), items: rest.filter(r => Number(r.year) > 0 && Number(r.year) < 1960).slice(0, 20)}
            ].filter(s => s.items.length)
            return
        }
        if (homeCatalogue?.ready !== true)
            return
        const shelves = []
        for (const [key, title] of [["popular", qsTr("Popular Books")], ["top-rated", qsTr("Top Rated")],
                                    ["classics", qsTr("Classics")]]) {
            const rows = homeCatalogue.discoverPage(key, "", "", biblio.showExplicit, 0, 20).items || []
            if (key === "popular")
                featuredRows = rows.length ? rows.slice(0, 4).map(biblio._slideFromNative) : Catalog.biblioFeatured
            const items = rows.map(row => Object.assign(BiblioApi.bookForRoute(row), {ratingSource: ""}))
            if (items.length || key === "popular")
                shelves.push({key, title, items: items.length ? items : fallbackBooks})
        }
        bookRows = shelves
    }
    Component.onCompleted: biblio._refreshFeaturedFromNative()
    onLifecycleActiveChanged: if (biblio.lifecycleActive) {
        biblio._refreshFeaturedFromNative()
        if (activeTab === "series") seriesPage.refresh()
    }
    onShowExplicitChanged: biblio._refreshFeaturedFromNative()
    // BiblioCatalog is a native context property (identity stable for the app lifetime, per
    // BiblioDiscoverPage's own doc comment) — reacting to its ready/revision signals is how a
    // cold-boot page catches the first successful daily refresh without a manual reload.
    Connections {
        target: (typeof BiblioCatalog !== "undefined") ? BiblioCatalog : null
        function onReadyChanged() { biblio._refreshFeaturedFromNative() }
        function onRevisionChanged() { biblio._refreshFeaturedFromNative() }
    }

    function openBookCard(item) {
        if (item) biblio.bookRequested(item)
    }
    function _openFeaturedSlide(i) {
        var s = biblio.featuredRows[i]
        if (!s) return
        biblio.openBookCard(s.raw || s)
    }

    // ── the three shared widgets: rendered ONCE, above the tab bar, identical across tabs ──
    FeaturedCarousel {
        objectName: "biblioFeaturedCarousel"
        kicker: "Featured in Biblio"
        primaryLabel: "Read"
        secondaryLabel: "Details"
        slides: biblio.featuredRows
        onPrimaryClicked: (i) => biblio._openFeaturedSlide(i)
        onSecondaryClicked: (i) => biblio._openFeaturedSlide(i)
    }

    signal readAlongSeeAllRequested()
    readonly property var readingRows: lifecycleActive && typeof Progress !== "undefined"
        ? (Progress.revision, BiblioApi.continueRows(Progress.recent("book", 0)))
        : ({book: [], readAlong: []})

    ContinueRow {
        objectName: "biblioContinueReading"
        title: "Continue Reading"
        items: biblio.readingRows.book.slice(0, 12)
        forgetHandler: item => BiblioApi.dismissCopies(Progress, item)
        onResumeRequested: (item) => biblio.continueResumeRequested(item)
        onDetailRequested: (item) => biblio.continueDetailRequested(item)
        onSeeAllRequested: biblio.continueSeeAllRequested()
    }

    ContinueRow {
        objectName: "biblioContinueReadAlong"
        title: "Continue Read Along"
        items: biblio.readingRows.readAlong.slice(0, 12)
        forgetHandler: item => BiblioApi.dismissCopies(Progress, item)
        onResumeRequested: (item) => biblio.continueResumeRequested(item)
        onDetailRequested: (item) => biblio.continueDetailRequested(item)
        onSeeAllRequested: biblio.readAlongSeeAllRequested()
    }

    // Your Collection row REMOVED (Hemanth 2026-08-07): it was functionally identical to the
    // Library tab — same Collection.items("biblio") source, two surfaces. Library is the single
    // home for saved books now; Continue Reading (above) carries the in-progress titles.

    WorldTabBar {
        objectName: "biblioTabBar"
        id: biblioTabBarItem
        // Biblio-scoped pill stem: worldTab_<key> collides with Tankoban's Library/Manga/Comics
        // pills when the warmer pre-builds Tankoban's world (resolveTarget's DFS walks hidden
        // worlds too) — biblioTab_<key> is unique to this bar. See WorldTabBar.tabPrefix.
        tabPrefix: "biblioTab"
        backdrop: biblio.backdrop
        track: biblio.viewportContentY
        currentTab: biblio.activeTab
        tabModel: [ { key: "books", label: "Books" },
                    { key: "series", label: "Series" },
                    { key: "explore", label: "Explore" },
                    { key: "discover", label: "Discover" },
                    { key: "library", label: "Library" } ]
        onTabRequested: (tab) => biblio.activeTab = tab
    }

    Repeater {
        model: biblio.bookRows
        delegate: PosterRail {
            required property var modelData
            objectName: "biblioBooks_" + modelData.key
            width: parent.width
            title: modelData.title
            visible: biblio.activeTab === "books"
            visualProfile: "gallery"
            // Give the visible covers priority over the rest of the catalogue.
            artworkViewport: Qt.rect(0, biblio.viewportContentY - y, width,
                                    visible && biblio.lifecycleActive ? biblio.viewportHeight : 0)
            items: modelData.items
            onItemRequested: item => biblio.openBookCard(item)
        }
    }

    BiblioAudiobooksTab {
        id: audiobooksTab
        objectName: "biblioAudiobooksTab"
        visible: biblio.activeTab === "books"
        width: parent.width
        height: visible ? implicitHeight : 0
        active: biblio.lifecycleActive && visible
        pageFlick: biblio.pageFlickable
        onAudiobookRequested: (item) => biblio.audiobookRequested(item)
        onAudiobookGenreRequested: (genre) => biblio.audiobookGenreRequested(genre)
        onAudiobookShelfRequested: (key) => biblio.audiobookShelfRequested(key)
    }

    Column {
        id: seriesPage
        objectName: "biblioSeriesPage"
        visible: biblio.activeTab === "series"
        width: parent.width
        spacing: biblio.boardSectionSpacing
        // Main volumes in reading order. Resolve all Apple Books IDs in one request.
        readonly property var picks: [
            {name: "The Stormlight Archive", ids: [376229549, 717847678, 1198279804, 1489970175, 6474140457]},
            {name: "Dune", ids: [597944491, 357914731, 357987322, 357969577, 357994537, 396269736]},
            {name: "Harry Potter", ids: [1037193578, 1037196655, 1037196564, 1037196765, 1037196825, 1037196935, 1037196603]},
            {name: "A Song of Ice and Fire", ids: [419935229, 419935303, 419935315, 419935414, 424007351]},
            {name: "The Hunger Games", ids: [739209702, 784460279, 739216319, 1472548898, 6504027655]}
        ]
        property var rows: []
        property bool loading: false
        property var cancelRequest: null

        function refresh() {
            if (!visible || !biblio.lifecycleActive || loading || rows.length) return
            loading = true
            const ids = picks.reduce((all, pick) => all.concat(pick.ids), [])
            cancelRequest = BiblioApi.lookupSeriesBooks(ids, books => {
                cancelRequest = null
                loading = false
                rows = picks.map(pick => ({
                    name: pick.name,
                    volumes: pick.ids.map((id, i) => books[id] && Object.assign({}, books[id], {
                        volumeNumber: String(i + 1), ratingSource: ""
                    })).filter(Boolean)
                })).filter(row => row.volumes.length > 1)
            })
        }
        onVisibleChanged: if (visible) Qt.callLater(refresh)
        Component.onDestruction: if (cancelRequest) cancelRequest()
        Theme { id: seriesTheme }
        Text {
            visible: !seriesPage.rows.length
            text: seriesPage.loading ? qsTr("Loading series…") : qsTr("Series are unavailable right now.")
            color: seriesTheme.inkDim
            font.family: seriesTheme.ui
            font.pixelSize: seriesTheme.fontSize(14)
        }
        ExtensionsActionButton {
            visible: !seriesPage.loading && !seriesPage.rows.length
            text: qsTr("Retry")
            onClicked: seriesPage.refresh()
        }
        Repeater {
            model: seriesPage.rows
            delegate: PosterRail {
                required property var modelData
                objectName: "biblioSeries_" + modelData.volumes[0].id
                width: seriesPage.width
                title: modelData.name
                items: modelData.volumes
                itemLimit: items.length
                visualProfile: "gallery"
                onItemRequested: item => biblio.openBookCard(Object.assign({}, item, {seriesContext: modelData}))
            }
        }
    }

    // ── Discover: the shared Discover shell (utilitarian grid, no shelves of its own). Retained
    //    (not Loader-swapped) so its in-session catalogue/filter/scroll state survives tab
    //    switches, exactly like Theatre's DiscoverPage. ──
    BiblioDiscoverPage {
        id: discoverPage
        // Automation identity (Lanista): the pilot scenario waits on this page's `loading`
        // flag instead of sleeping — a name is what makes that wait addressable.
        objectName: "biblioDiscoverPage"
        visible: biblio.activeTab === "discover"
        width: parent.width
        pageFlick: biblio.pageFlickable
        backdrop: biblio.backdrop
        height: visible ? discoverPage.flowHeight : 0
        active: biblio.lifecycleActive && visible
        biblioCatalog: (typeof BiblioCatalog !== "undefined") ? BiblioCatalog : null
        extensions: (typeof Extensions !== "undefined") ? Extensions.installed() : []
        showExplicit: biblio.showExplicit
        onItemOpenRequested: (item) => biblio.openBookCard(item)
        // Explore sent us here with a return affordance armed (applyPin's returnToExplore) —
        // Back hands control straight back to Explore, whose own Flickable never moved.
        onExploreReturnRequested: biblio.activeTab = "explore"
    }

    // ── Explore: the deep shelf page (Top 10 + house rails + extension previews + the three
    //    fixed mosaics). catalogSource/extensionsSource auto-default to the global BiblioCatalog/
    //    Extensions context properties (see BiblioExplorePage.qml) — no need to bind them here.
    //    Deviation from the plan's literal wording: the plan says to mirror TheatreCatalogPage's
    //    bare `implicitHeight` (its root is a Column, which self-sizes from its children). Read
    //    against the actual file, BiblioExplorePage's root is a plain Item wrapping its OWN
    //    internal Flickable (own ScrollGlide + HouseScrollBar, exactly like DiscoverBrowser) —
    //    `implicitHeight` on an Item is NOT auto-derived from an anchors.fill child, so that
    //    expression would collapse Explore to 0 height. It is architecturally a bounded,
    //    self-scrolling viewport, not a self-sizing block — so it gets the SAME viewport-height
    //    expression as Discover, not Theatre's Column-only shorthand. ──
    BiblioExplorePage {
        id: explorePage
        // Automation identity (Lanista): the catalog-source smoke waits on this page's
        // housesLoading flag and reads displayRows/houseRowsMap by name — the same
        // addressability contract biblioDiscoverPage set (2026-08-15 OL-catalog arc).
        objectName: "biblioExplorePage"
        visible: biblio.activeTab === "explore"
        portraitIndexHeaderHost: biblio.pageFlickable.shelfIndexHeaderHost ?? null
        width: parent.width
        height: visible ? Math.max(620, biblio.height - 200) : 0
        active: biblio.lifecycleActive && visible
        showExplicit: biblio.showExplicit
        backdrop: biblio.backdrop
        onItemRequested: (item) => biblio.openBookCard(item)
        onDiscoverPinRequested: (pin) => {
            biblio.activeTab = "discover"
            discoverPage.applyPin(pin, true)
        }
    }

    // Retain the Library so its search, filters and scroll survive tab switches.
    BiblioLibraryPage {
        id: libraryPage
        objectName: "biblioLibraryPage"
        visible: biblio.activeTab === "library"
        active: biblio.lifecycleActive && visible
        width: parent.width
        pageFlick: biblio.pageFlickable
        height: visible ? libraryPage.flowHeight : 0
        onResumeRequested: (record) => biblio.continueResumeRequested(record)
        onDetailRequested: (entry) => biblio.collectionOpenRequested(entry)
        onAudiobookRequested: (item) => biblio.audiobookRequested(item)
        onRemoveRequested: (entry) => {
            if (typeof Collection !== "undefined") Collection.remove("biblio", String(entry.id))
        }
    }

    // Test seams: named references so the world harness can drive the real tab/pin/card-open
    // wiring without poking children[]. Production code never reads these; tests only (mirrors
    // BiblioDiscoverPage's own `_shellForTest` convention).
    readonly property Item _discoverPageForTest: discoverPage
    readonly property Item _explorePageForTest: explorePage
    readonly property Item _libraryPageForTest: libraryPage
    readonly property Item _audiobooksTabForTest: audiobooksTab
}
