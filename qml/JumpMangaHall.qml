pragma ComponentBehavior: Bound
import QtQuick
import "AnimeUniverseData.js" as Anime

// The old Hall ledger bars, with a single series' existing glass table inside
// the open bar. Join on the exact manga identity, never on display title.
Item {
    id: hall

    property var works: []
    property bool reducedMotion: false
    property int expandedMal: 0
    property var catalogue: typeof TankobanCatalog !== "undefined" ? TankobanCatalog : null
    property var catalogueRows: []
    property bool requestPending: false
    signal opening()
    signal headerFocused(Item banner)
    onExpandedMalChanged: {
        requestTimeout.stop()
        requestPending = false
        catalogueRows = []
    }
    onWorksChanged: expandedMal = 0

    // The installed Tankoban catalogue owns these identities. Count-only rows
    // aren't artwork; don't replace them with guessed volume covers.
    function coveredRows(mal) {
        const rows = catalogue ? (catalogue.volumes(mal) || []) : []
        const seen = new Set()
        return rows.filter(row => {
            const number = String(row.number || "")
            if (!/^(0|[1-9][0-9]*)(\.[0-9]+)?$/.test(number) || !String(row.cover || "").trim()
                    || seen.has(number))
                return false
            seen.add(number)
            return true
        }).map(row => Object.assign({}, row, { number: String(row.number), binding: "right" }))
    }

    function finishRequest(mal) {
        if (expandedMal !== mal || profilesByMal[mal])
            return
        catalogueRows = coveredRows(mal)
        requestPending = false
        requestTimeout.stop()
    }

    function openBanner(mal) {
        if (expandedMal === mal) {
            expandedMal = 0
            return
        }
        opening()
        expandedMal = mal
        if (!catalogue || profilesByMal[mal])
            return
        catalogueRows = coveredRows(mal)
        if (!catalogueRows.length) {
            requestPending = true
            requestTimeout.start()
            catalogue.requestSeries(mal)
        }
    }

    Connections {
        target: hall.catalogue
        function onSeriesChanged(malId) { hall.finishRequest(malId) }
        function onSeriesFailed(malId, reason) { hall.finishRequest(malId) }
    }
    Timer {
        id: requestTimeout
        interval: 10000
        onTriggered: hall.finishRequest(hall.expandedMal)
    }
    signal volumeRequested(var entry)
    signal seriesRequested(var entry)
    readonly property real stageHeight: width < 600
        ? Math.max(300, width * 0.8)
        : Math.min(600, Math.max(340, width * 0.5))

    implicitHeight: stack.implicitHeight
    height: implicitHeight

    readonly property var profilesByMal: {
        const index = {}
        for (const profile of Object.values(Anime.profiles)) {
            const manga = profile.manga
            if (!manga) continue
            for (const series of manga.series || [manga]) {
                const mal = Number(series.malId)
                if (mal <= 0 || !series.volumes?.length)
                    continue
                // A single MAL ID can be split into multiple editorial flows
                // (Dragon Ball / Z). Do not let a slice overwrite the full series.
                index[mal] = Object.prototype.hasOwnProperty.call(index, mal)
                    ? null : { rows: series.volumes, art: profile.wallpaper || "" }
            }
        }
        return index
    }

    function art(path) {
        const source = String(path || "")
        return source.startsWith("anime/") ? String(Qt.resolvedUrl("../assets/universes/" + source)) : source
    }

    Column {
        id: stack
        width: hall.width
        spacing: 8

        Repeater {
            model: hall.works
            delegate: UniverseLedgerBar {
                id: banner
                required property var modelData
                required property int index
                readonly property int mal: Number(modelData.mal) || 0
                readonly property var profile: hall.profilesByMal[mal] || null
                readonly property var selectedRows: !open ? [] : (profile?.rows || hall.catalogueRows)
                objectName: "jumpMangaBanner_" + mal
                numeral: index
                entry: ({ name: modelData.title, banner: hall.art(profile?.art || modelData.art || modelData.cover) })
                disclosure: true
                expandable: mal > 0 && modelData.resolved !== false
                open: expandable && hall.expandedMal === mal
                reducedMotion: hall.reducedMotion
                expandedHeight: selectedRows.length > 0 ? hall.stageHeight : 102
                onHeaderFocusEntered: hall.headerFocused(banner)
                onActivated: {
                    if (modelData.resolved === false)
                        return
                    if (!expandable) {
                        hall.expandedMal = 0
                        hall.seriesRequested(modelData)
                        return
                    }
                    hall.openBanner(mal)
                }

                expandedContent: FocusScope {
                    id: body
                    Keys.onEscapePressed: {
                        banner.focusHeader()
                        hall.expandedMal = 0
                    }

                    Loader {
                        anchors.fill: parent
                        active: banner.selectedRows.length > 0
                        sourceComponent: MangaUniverseCoverFlow {
                            objectName: "jumpMangaVolumeFlow"
                            seriesTitle: banner.modelData.title
                            volumes: banner.selectedRows.map(row =>
                                Object.assign({}, row, { cover: hall.art(row.cover) }))
                            reducedMotion: hall.reducedMotion
                            allowCoverEdgeSpine: !!banner.profile
                            onVolumeRequested: volume => {
                                if (volume && volume.number !== undefined)
                                    hall.volumeRequested({ provider: "anilist", title: seriesTitle,
                                                           malId: banner.mal, requestedVolumeNumber: volume.number })
                            }
                        }
                    }

                    Column {
                        x: 22; y: 7; width: parent.width - 44
                        spacing: 8
                        visible: !banner.selectedRows.length
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            color: theme.inkDim
                            font.family: theme.ui
                            font.pixelSize: 13
                            text: hall.requestPending ? qsTr("Checking the Tankoban catalogue…")
                                                      : qsTr("No volume covers in Tankoban’s catalogue yet.")
                        }
                        KeyboardAction {
                            id: action
                            objectName: "jumpMangaOpenSeries"
                            accessibleName: qsTr("Open %1 in Tankoban").arg(banner.modelData.title)
                            width: actionLabel.implicitWidth + 24; height: 34
                            focusRadius: 8
                            onTriggered: hall.seriesRequested(banner.modelData)
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: action.interactionActive ? "#36ffffff" : "#1cffffff"
                            }
                            Text {
                                id: actionLabel
                                anchors.centerIn: parent
                                text: qsTr("Open in Tankoban")
                                font.family: theme.ui
                                font.pixelSize: 13
                                color: theme.ink
                            }
                        }
                    }
                }
            }
        }
    }
    Theme { id: theme }
}
