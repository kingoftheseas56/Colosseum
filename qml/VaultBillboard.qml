pragma ComponentBehavior: Bound
import QtQuick
import "VaultLibraryData.js" as VaultData

// Vault rows use the same hero renderer and navigation as the other worlds.
FocusScope {
    id: hero
    property var rows: []
    property var previousRows: []
    property bool autoAdvance: true
    property alias currentIndex: carousel.index
    readonly property var row: rows.length ? rows[Math.max(0, Math.min(currentIndex, rows.length - 1))] : ({})
    signal activated(var row)
    signal detailsRequested(var row)
    signal moveDown()
    height: 336

    function genreText(genres) {
        return typeof genres === "string" ? genres
            : (genres ? Array.prototype.slice.call(genres, 0, 2).join(", ") : "")
    }

    onRowsChanged: {
        const selected = previousRows[currentIndex]
        const index = selected ? rows.findIndex(row => (row.seriesKey || row.id) === (selected.seriesKey || selected.id)) : -1
        if (rows.length) currentIndex = index >= 0 ? index : 0
        previousRows = rows
    }
    onActiveFocusChanged: if (activeFocus) carousel.focusSlides(Qt.OtherFocusReason)

    FeaturedCarousel {
        id: carousel
        objectName: "vaultFeaturedCarousel"
        preserveSlideDelegates: true
        anchors.fill: parent
        automationId: "vaultFeaturedCarouselView"
        kicker: VaultData.canResume(hero.row) ? qsTr("Continue your story") : qsTr("In your library")
        slides: hero.rows.map(row => {
            const rating = VaultData.imdbRating(row)
            const resume = VaultData.canResume(row)
            return {
                raw: row,
                title: String(row.title || qsTr("Your library")),
                logo: row.logo || "",
                brightLogo: true,
                art: row.backdrop || row.art || row.cover || row.poster || "",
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
        onTriggered: hero.currentIndex = (hero.currentIndex + 1) % hero.rows.length
    }
    HoverHandler { id: hover }
    Keys.onDownPressed: hero.moveDown()
}
