import QtQuick
import "TheatreApi.js" as Theatre
import "AddonClient.js" as Addons
import "TankobanDiscoverApi.js" as Tankoban
import "BiblioDiscoverApi.js" as Books
import "Universes.js" as Universes

Item {
    id: catalog
    visible: false
    property int page: -1
    readonly property bool active: page >= 0
    property bool showExplicit: false
    property var installedAddons: []
    property var installedUniverses: []
    property var picks: ({})
    property var pendingPicks: ({})
    property var readingRequests: ({})
    property var readingRefreshedAt: ({})
    property int readingGeneration: 0
    property double theatreRefreshedAt: 0
    property bool theatreLoading: false
    property int theatreGeneration: 0
    property var theatreRows: null
    property int refreshStep: 0
    property var vinylSourceOverride: null

    readonly property var manga: typeof MalCatalog !== "undefined" ? MalCatalog : null
    readonly property var comics: typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null
    readonly property var biblio: typeof BiblioCatalog !== "undefined" ? BiblioCatalog : null
    // This week's song chart from Vinyl (the Discover "This week" list), top five.
    readonly property var vinylSource: vinylSourceOverride || (typeof VinylProvider !== "undefined"
        && typeof VinylLiveEnabled !== "undefined" && VinylLiveEnabled ? VinylProvider : null)
    property var songRequest: null
    property var songItems: []
    property bool songArtPending: false
    property double songsRefreshedAt: 0

    function publish(key, rows, convert) {
        const seen = new Set()
        const entries = []
        for (const row of rows || []) {
            const entry = convert(row)
            if (!entry.title) continue
            const identity = String(entry.id || entry.title).toLowerCase()
            if (seen.has(identity)) continue
            seen.add(identity)
            entries.push(entry)
            if (entries.length >= 10) break
        }
        const before = picks[key] || []
        if (JSON.stringify(before) === JSON.stringify(entries)) {
            delete pendingPicks[key]
            return
        }
        if (active && before.length) {
            // An asynchronous refresh must not change the cover under the pointer.
            pendingPicks[key] = entries
        } else {
            picks = Object.assign({}, picks, { [key]: entries })
        }
    }
    function updateReading(key, shelf) {
        if (page !== 1 || readingRequests[key] || !(key === "comics" ? comics : manga)) return
        if (Date.now() - (readingRefreshedAt[key] || 0) < 300000) return
        readingRequests[key] = true
        const adapter = Tankoban.create(manga, comics, installedAddons, showExplicit)
        adapter.fetchPage({ type: key, catalogKey: shelf }, 0, readingGeneration, function(generation, page) {
            if (generation !== catalog.readingGeneration) return
            delete catalog.readingRequests[key]
            if (page && !page.failed) {
                if (page.items && page.items.length) catalog.readingRefreshedAt[key] = Date.now()
                catalog.publish(key, page.items, item => item)
            }
        })
    }
    function songEntry(item, cover) {
        return { id: item.id, title: item.title, cover: cover || item.cover || "",
                 subtitle: item.artist || item.subtitle || "", raw: item }
    }
    function updateSongs() {
        if (page !== 1 || !vinylSource || songRequest) return
        if (songArtPending) updateSongArt()
        if (songRequest || Date.now() - songsRefreshedAt < 300000) return
        const id = vinylSource.requestPayload("dock-songs", "browseCatalogue", "songs",
            { catalogueSource: "vinyl", list: "chartWeek", genre: "all", cursor: {}, pageSize: 5 })
        if (id >= 0) songRequest = { id: id, stage: "list" }
    }
    function updateSongArt() {
        if (page !== 1 || !vinylSource || songRequest || !songArtPending) return
        songArtPending = false
        const missing = songItems.filter(item => !item.cover)
        const id = vinylSource.requestPayload("dock-song-art", "resolveCatalogueArt", "kworb", { items: missing })
        if (id >= 0) songRequest = { id: id, stage: "art" }
    }
    function acceptSongs(id, data, error) {
        const request = songRequest
        if (!request || request.id !== id) return
        songRequest = null
        try { data = JSON.parse(JSON.stringify(data)) } catch (conversionError) { data = null }
        if (request.stage === "list") {
            if (error || !data || !Array.isArray(data.items)) return
            const items = data.items.filter(item => item && item.id && item.catalogueCard === true
                                            && item.kind === "songs").slice(0, 5)
            if (!items.length) return
            songsRefreshedAt = Date.now()
            songItems = items
            publish("songs", items, item => songEntry(item))
            songArtPending = items.some(item => !item.cover)
            updateSongArt()
        } else if (!error && data && data.covers) {
            // Covers only fill in blank artwork, so the cards stay where they are.
            const withCover = item => songEntry(item, typeof data.covers[item.id] === "string"
                                                ? data.covers[item.id] : "")
            // A newer list may itself be waiting to replace the visible cards.
            if (pendingPicks.songs) publish("songs", songItems, withCover)
            else picks = Object.assign({}, picks, { songs: songItems.map(withCover) })
        }
    }
    Connections {
        target: catalog.vinylSource
        ignoreUnknownSignals: true
        function onCompleted(lane, id, data, error) {
            if (lane === "dock-songs" || lane === "dock-song-art") catalog.acceptSongs(id, data, error)
        }
    }
    function updateBooks() {
        if (page !== 2 || !biblio || !biblio.ready) return
        const result = biblio.discoverPage("popular", "", "", showExplicit, 0, 10)
        publish("books", result && result.items, Books.normalizeBook)
    }
    function updateUniverses() {
        const roster = Universes.worldRoster(installedUniverses).filter(item => item.logo)
        const colored = roster.filter(item => item.logoColored)
        const monochrome = roster.filter(item => !item.logoColored)
        publish("universes", colored.concat(monochrome), item => ({
            id: item.extensionId || item.name, title: item.name, cover: Qt.resolvedUrl(item.logo), raw: item
        }))
    }
    function updateTributes() {
        const roster = installedUniverses.filter(item => item.extensionId)
        publish("tributes", roster, item => ({
            id: item.extensionId, title: item.name,
            cover: item.extensionId === "com.colosseum.universe.cosmere"
                ? Qt.resolvedUrl("../assets/extensions/house/cosmere.jpg") : (item.banner || ""),
            coverCandidates: item.logo ? [item.logo] : [], raw: item
        }))
    }
    function updateTheatre() {
        if (page !== 0 || theatreLoading) return
        if (theatreRows) {
            publishTheatre()
            return
        }
        if (Date.now() - theatreRefreshedAt < 300000) return
        theatreLoading = true
        const request = ++theatreGeneration
        Theatre.loadTheatre(function(rows) {
            if (request !== catalog.theatreGeneration) return
            catalog.theatreLoading = false
            catalog.theatreRows = rows
            catalog.publishTheatre()
        })
    }
    function publishTheatre() {
        // Retain finished base rows while away; only start add-on requests on the video page.
        if (page !== 0 || !theatreRows) return
        const rows = theatreRows
        theatreRows = null
        if (rows.movies.length || rows.series.length || rows.anime.length)
            theatreRefreshedAt = Date.now()
        const anime = new Set(rows.anime.map(item => item.id))
        publishVideo("movies", "movie", rows.movies, theatreGeneration)
        publishVideo("tv", "series", rows.series.filter(item => !anime.has(item.id)), theatreGeneration)
        publishVideo("anime", "anime", rows.anime, theatreGeneration)
    }
    function publishVideo(key, type, rows, generation) {
        const ranked = rows.filter(item => Theatre.visibleTheatreItem(item, item, showExplicit))
        const spec = Addons.catalogSpecs(installedAddons, type).find(
            shelf => /trending|popular|new[ _-]+releases|recent/i.test(shelf.catalogId + " " + shelf.title))
        if (!spec) {
            if (ranked.length) publish(key, ranked, item => item)
            return
        }
        Addons.fetchCatalog(spec, function(items) {
            if (generation !== catalog.theatreGeneration) return
            const extra = items.map((meta, index) => {
                if (!meta || !meta.id) return null
                const item = Theatre.mapCinemeta(Object.assign({ type: type === "movie" ? "movie" : "series" }, meta), index)
                return Theatre.visibleTheatreItem(meta, item, catalog.showExplicit) ? item : null
            }).filter(item => item !== null)
            const mixed = []
            for (let i = 0; i < Math.min(10, Math.max(extra.length, ranked.length)); i++) {
                if (extra[i]) mixed.push(extra[i])
                if (ranked[i]) mixed.push(ranked[i])
            }
            if (mixed.length) catalog.publish(key, mixed, item => item)
        })
    }
    onPageChanged: {
        openRefresh.stop()
        refreshStep = 0
        if (page < 0 && Object.keys(pendingPicks).length) {
            picks = Object.assign({}, picks, pendingPicks)
            pendingPicks = ({})
        }
    }
    Connections {
        target: catalog.active && catalog.refreshStep === 0 ? catalog.Window.window : null
        function onFrameSwapped() {
            catalog.refreshStep = 1
            if (catalog.page === 0) catalog.updateTheatre()
            else openRefresh.start()
        }
    }
    Timer {
        id: openRefresh
        interval: 48
        repeat: true
        onTriggered: {
            // The native discover queries run synchronously. Give rendering a
            // turn between them and avoid starting another query after dismissal.
            const step = catalog.refreshStep++
            if (catalog.page === 1) {
                if (step === 1) catalog.updateReading("manga", "trending")
                else if (step === 2) catalog.updateSongs()
                else catalog.updateReading("comics", "new-releases")
            } else if (catalog.page === 2) {
                if (step === 1) catalog.updateUniverses()
                else if (step === 2) catalog.updateTributes()
                else catalog.updateBooks()
            }
            if (step === 3) stop()
        }
    }
    onShowExplicitChanged: {
        picks = ({})
        pendingPicks = ({})
        readingGeneration++
        readingRequests = ({})
        readingRefreshedAt = ({})
        theatreGeneration++
        theatreLoading = false
        theatreRefreshedAt = 0
        theatreRows = null
        if (active) {
            openRefresh.stop()
            refreshStep = 0
        }
    }
    onInstalledAddonsChanged: {
        theatreGeneration++
        theatreLoading = false
        theatreRefreshedAt = 0
        theatreRows = null
        if (active && refreshStep) updateTheatre()
    }
    onInstalledUniversesChanged: if (page === 2 && refreshStep) {
        updateUniverses()
        updateTributes()
    }
    Connections {
        target: catalog.manga
        function onRevisionChanged() {
            delete catalog.readingRefreshedAt.manga
            if (catalog.refreshStep) catalog.updateReading("manga", "trending")
        }
    }
    Connections {
        target: catalog.comics
        function onRevisionChanged() {
            delete catalog.readingRefreshedAt.comics
            if (catalog.refreshStep) catalog.updateReading("comics", "new-releases")
        }
    }
    Connections {
        target: catalog.biblio
        function onReadyChanged() { if (catalog.refreshStep) catalog.updateBooks() }
        function onRevisionChanged() { if (catalog.refreshStep) catalog.updateBooks() }
    }
}
