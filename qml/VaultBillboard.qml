pragma ComponentBehavior: Bound
import QtQuick
import "VaultLibraryData.js" as VaultData

// Vault rows use the same hero renderer and navigation as the other worlds.
FocusScope {
    id: hero
    property var candidates: []
    property bool prepareArt: true
    property bool autoAdvance: true
    readonly property var rows: curated.map(entry => entry.row)
    property alias currentIndex: carousel.index
    readonly property var row: rows.length ? rows[Math.max(0, Math.min(currentIndex, rows.length - 1))] : ({})
    property var curated: []
    property bool movieAtNextAdvance: false
    property var decodedSizes: new Map()
    readonly property var traceLibrary: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    readonly property bool traceEnabled: VaultData.traceEnabled(traceLibrary)
    property string lastSelectionTrace: ""
    property string lastCurationTrace: ""
    signal activated(var row)
    signal detailsRequested(var row)
    signal moveDown()
    height: 336
    visible: curated.length > 0

    function genreText(genres) {
        return typeof genres === "string" ? genres
            : (genres ? Array.prototype.slice.call(genres, 0, 2).join(", ") : "")
    }

    function traceSelection() {
        if (!traceEnabled) return
        const selected = curated[currentIndex]
        const fields = selected ? VaultData.traceRow(selected.row) : {}
        fields.index = currentIndex
        fields.slides = curated.length
        fields.artKind = selected ? selected.artKind : ""
        if (selected) fields.sourceKey = Qt.md5(selected.art)
        const signature = JSON.stringify(fields)
        if (signature === lastSelectionTrace) return
        lastSelectionTrace = signature
        traceLibrary.traceEvent("ui.carousel.selection", fields)
    }

    function traceCuration(candidates, ready, next, needed) {
        const fields = { candidates: candidates.length, qualified: ready.length, selected: next.length,
            waitingMedia: needed.size }
        const media = ["movie", "show", "book", "audiobook"]
        for (const medium of media) {
            fields[medium + "Candidates"] = 0
            fields[medium + "Qualified"] = 0
            fields[medium + "Selected"] = 0
        }
        for (const row of candidates) {
            const medium = VaultData.heroMedium(row)
            if (medium) ++fields[medium + "Candidates"]
        }
        for (const entry of ready) ++fields[VaultData.heroMedium(entry.row) + "Qualified"]
        for (const entry of next) ++fields[VaultData.heroMedium(entry.row) + "Selected"]
        const signature = JSON.stringify(fields)
        if (signature === lastCurationTrace) return
        lastCurationTrace = signature
        traceLibrary.traceEvent("ui.carousel.curation", fields)
    }

    onCurrentIndexChanged: if (traceEnabled) Qt.callLater(traceSelection)
    onCuratedChanged: if (traceEnabled) Qt.callLater(traceSelection)

    function refreshArtwork() {
        if (!prepareArt || !probes.count) return
        const selected = curated[currentIndex]
        const ready = []
        const needed = new Map()
        const qualified = new Map()
        const retainedKeys = new Set(curated.map(entry => entry.rowKey))
        for (const row of candidates) {
            const medium = VaultData.heroMedium(row)
            const distinct = qualified.get(medium) || []
            const retained = retainedKeys.has(String(row.seriesKey || row.id || ""))
            if (distinct.length >= 5 && !retained) continue
            const sources = VaultData.heroSources(row)
            if (!sources.length) continue
            for (const source of sources) {
                if (!decodedSizes.has(source)) {
                    if (distinct.length < 5 && !needed.has(medium)) needed.set(medium, source)
                    continue
                }
                const size = decodedSizes.get(source)
                const artKind = size ? VaultData.heroArtKind(medium, size) : ""
                if (!artKind) continue
                const entry = Object.assign(VaultData.heroEntry(row), {art: source, artKind: artKind})
                const duplicate = distinct.some(other => VaultData.sameHeroWork(entry, other))
                if (retained || !duplicate) ready.push(entry)
                if (!duplicate) distinct.push(entry)
                qualified.set(medium, distinct)
                break
            }
        }
        const next = VaultData.chooseHeroes(ready, curated, selected)
        if (traceEnabled) traceCuration(candidates, ready, next, needed)
        if (next.length !== curated.length || next.some((entry, index) => entry.row !== curated[index].row
                || entry.art !== curated[index].art)) {
            const index = next.findIndex(entry => VaultData.sameHeroWork(entry, selected))
            if (next.length && next[0].medium === "movie" && selected
                    && !curated.some(entry => entry.medium === "movie"))
                movieAtNextAdvance = true
            if (!next.some(entry => entry.medium === "movie")) movieAtNextAdvance = false
            curated = next
            if (next.length) currentIndex = index >= 0 ? index : 0
        }
        for (let i = 0; i < probes.count; ++i) {
            const probe = probes.itemAt(i) as ArtworkProbe
            const url = needed.get(probe.modelData) || ""
            if (probe.status !== Image.Loading || decodedSizes.has(probe.requestedSource))
                probe.requestedSource = (qualified.get(probe.modelData) || []).length < 5 ? url : ""
        }
    }
    onCandidatesChanged: {
        if (!candidates.length) curated = []
        artworkRefresh.start()
    }
    onPrepareArtChanged: artworkRefresh.start()
    Component.onCompleted: artworkRefresh.start()
    onActiveFocusChanged: if (activeFocus) carousel.focusSlides(Qt.OtherFocusReason)

    Timer { id: artworkRefresh; interval: 16; onTriggered: hero.refreshArtwork() }

    // A single decode per medium keeps the hero responsive while a folder is still arriving.
    Repeater {
        id: probes
        model: ["movie", "show", "book", "audiobook"]
        ArtworkProbe {}
    }

    component ArtworkProbe: Image {
        id: probe
        required property string modelData
        property string requestedSource: ""
        source: requestedSource
        visible: false
        asynchronous: true
        // This provider defaults to a shelf thumbnail and only scales down to a requested box.
        sourceSize: String(source).startsWith("image://vaultbookcover/") ? Qt.size(720, 960) : Qt.size(0, 0)

        function finish(size, timedOut = false) {
            const url = probe.requestedSource
            if (!url || hero.decodedSizes.has(url)) return
            hero.decodedSizes.set(url, size)
            if (hero.traceEnabled) hero.traceLibrary.traceEvent("ui.artwork.carousel_probe", {
                sourceKey: Qt.md5(url), medium: probe.modelData,
                result: size ? "ready" : timedOut ? "timeout" : "error",
                width: size ? size.width : 0, height: size ? size.height : 0,
                artKind: size ? VaultData.heroArtKind(probe.modelData, size) : ""
            })
            artworkRefresh.start()
        }
        function recordResult() {
            if (status === Image.Ready) finish(Qt.size(implicitWidth, implicitHeight))
            else if (status === Image.Error) finish(null)
        }
        onStatusChanged: Qt.callLater(recordResult)
        Timer {
            interval: 6000
            running: probe.status === Image.Loading
            onTriggered: probe.finish(null, true)
        }
    }

    FeaturedCarousel {
        id: carousel
        objectName: "vaultFeaturedCarousel"
        preserveSlideDelegates: true
        anchors.fill: parent
        automationId: "vaultFeaturedCarouselView"
        kicker: VaultData.canResume(hero.row) ? qsTr("Continue your story") : qsTr("In your library")
        slides: hero.curated.map(entry => {
            const row = entry.row
            const rating = VaultData.imdbRating(row)
            const resume = VaultData.canResume(row)
            return {
                raw: row,
                title: String(entry.work.title || qsTr("Your library")),
                logo: row.logo || "",
                brightLogo: true,
                art: entry.art,
                artKind: entry.artKind,
                qualifiedArt: true,
                blurb: String(row.blurb || row.description || row.subtitle || ""),
                metadataText: [row.year || "", row.runtimeText || "", hero.genreText(row.genres),
                    rating ? qsTr("IMDb %1").arg(rating) : ""].filter(v => String(v).length).join("  ·  "),
                progressFraction: resume ? Number(row.progressFraction) : 0,
                progressText: String(row.progressText || qsTr("In progress")),
                cta: resume ? qsTr("Resume") : row.kind === "book" || row.kind === "comic" ? qsTr("Read")
                    : row.kind === "audio" || row.kind === "audiobooks" ? qsTr("Listen") : qsTr("Watch"),
                secondaryLabel: qsTr("Details")
            }
        })
        onPrimaryClicked: index => { if (index >= 0 && index < hero.rows.length) hero.activated(hero.rows[index]) }
        onSecondaryClicked: index => { if (index >= 0 && index < hero.rows.length) hero.detailsRequested(hero.rows[index]) }
    }
    Timer {
        objectName: "vaultBillboardAdvance"
        interval: 9000
        repeat: true
        running: hero.autoAdvance && hero.visible && hero.rows.length > 1 && !hero.activeFocus && !hover.hovered
        onTriggered: {
            hero.currentIndex = hero.movieAtNextAdvance && hero.row.kind !== "movie"
                ? 0 : (hero.currentIndex + 1) % hero.rows.length
            hero.movieAtNextAdvance = false
        }
    }
    HoverHandler { id: hover }
    Keys.onDownPressed: hero.moveDown()
}
