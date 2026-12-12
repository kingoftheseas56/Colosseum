// ComicDbLedger — the DB-centered series view (step 3 of the comics-brain wiring).
//
// Renders a series straight from the weekly comics_db.json (via ComicsDb.js): a hero with
// creators + synopsis, then collected editions GROUPED BY FORMAT (Compendium / Omnibus /
// Complete Library / …), each edition a catalogue record — collected-issues, page count, year —
// with a download-state symbol (download → % → read). No live LOCG/GetComics resolution; the app
// just reads the file. Shown by ComicSeriesPage when ComicsDb has the series; otherwise the old
// live flow runs. Design ratified with Hemanth via HTML mock 2026-07-13.
//
// Download reuses the SAME engine as the live rows: the global `Comics` bridge (downloadIssue /
// statusOf / progress signals) + Resolve.failureIsTerminal. Reading is emitted up via readRequested.
import QtQuick
import QtQuick.Controls
import "ComicResolve.js" as Resolve
import "ExtensionsCatalog.js" as ExtensionCatalog
import "EssentialInstall.js" as EssentialInstall
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: ledger
    objectName: "comicDbLedger"
    // Canonical comic downloader facade (injectable for host fixtures).
    property var comicsApi: typeof Comics !== "undefined" ? Comics : null
    property var extensionsRef: typeof Extensions !== "undefined" ? Extensions : null
    readonly property bool getComicsEnabled:
        ExtensionCatalog.sourceEnabled(ledger.extensionsRef, "colosseum.well.getcomics.issues")
    signal openExtensionsRequested()

    property var    theme                       // injected from ComicSeriesPage
    property var    dbSeries: null              // ComicsDb series record { title, publisher, cover, editions[] }
    property string seriesTitle: ""
    property string gcTag: ""                    // download namespace: "gc:<tag>"
    property real   contentWidth: width
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    property var libraryEntry: null   // Collection snapshot passed by the host page (+ Library / download-collect)

    signal readRequested(string chId, string label)
    // A user opened the alternate-sources picker for an idle, undownloaded edition.
    signal alternateSourcesRequested(var edition, string chId)

    implicitHeight: col.implicitHeight
    height: col.implicitHeight        // a Column child sizes by height, not implicitHeight

    // ---- group editions by format, in a sensible collection-type order ----
    readonly property var formatGroups: computeGroups(dbSeries && dbSeries.editions ? dbSeries.editions : [])
    function requestGetComics(owner, resume) {
        if (!EssentialInstall.request(owner, ledger.Window.window, "colosseum.well.getcomics.issues", resume))
            ledger.openExtensionsRequested()
    }

    function computeGroups(eds) {
        var order = ["Compendium", "Omnibus", "Complete Library", "Ultimate Collection",
                     "Epic Collection", "Absolute", "Deluxe", "Hardcover", "Trade Paperback",
                     "Graphic Novel", "Other"]
        var byFmt = {}
        for (var i = 0; i < eds.length; i++) {
            var f = eds[i].format || "Other"
            if (!byFmt[f]) byFmt[f] = []
            byFmt[f].push(eds[i])
        }
        var out = []
        for (var j = 0; j < order.length; j++)
            if (byFmt[order[j]]) { out.push({ format: order[j], editions: byFmt[order[j]] }); delete byFmt[order[j]] }
        // any format not in the known order (e.g. "Collected Edition") — append it, never drop editions
        for (var k in byFmt)
            out.push({ format: k, editions: byFmt[k] })
        return out
    }
    // series-level hints (the DB is per-edition): synopsis from the first enriched edition,
    // byline = every distinct creator across editions (a run spans authors — Batman is King + Tynion)
    readonly property string heroCreators: distinctCreators()
    readonly property var seriesCoverage: dbSeries && dbSeries.coverage ? dbSeries.coverage : ({})
    function coverageLabel() {
        var state = String(seriesCoverage.availabilityState || "")
        if (state === "complete") return "Complete run"
        if (state === "near_complete") return "Near complete"
        if (state === "partial") return "Partial run"
        if (state === "collected_only") return "Collected editions available"
        if (state === "bibliography_only") return "Bibliography only"
        if (state === "unknown") return "Coverage unknown"
        return ""
    }
    // Series-level synopsis (Wikipedia lead via the Wikidata P3589 join) wins;
    // the first edition's PRH back-cover copy remains the fallback.
    readonly property string heroSynopsis: (dbSeries && dbSeries.synopsis)
                                           ? String(dbSeries.synopsis)
                                           : firstField("description")
    function firstField(k) {
        var eds = dbSeries && dbSeries.editions ? dbSeries.editions : []
        for (var i = 0; i < eds.length; i++) if (eds[i][k]) return eds[i][k]
        return ""
    }
    function distinctCreators() {
        var eds = dbSeries && dbSeries.editions ? dbSeries.editions : []
        var seen = ({}), out = []
        for (var i = 0; i < eds.length; i++) {
            var c = eds[i].creators
            if (c && !seen[c]) { seen[c] = true; out.push(c) }
        }
        return out.slice(0, 3).join(", ")
    }
    // the edition title is the full, honest record ("Batman Vol. 1: I Am Gotham"); on a series
    // page the leading series name is redundant, so trim it for the row (keeping any divergent
    // part, e.g. "Batman: Detective Comics …" → "Detective Comics …"). Hemanth's call 2026-07-13.
    function displayTitle(t) {
        var s = String(t || "")
        var pre = String(ledger.seriesTitle || "")
        if (pre.length && s.toLowerCase().indexOf(pre.toLowerCase()) === 0) {
            var rest = s.slice(pre.length).replace(/^[\s:,./–—\-]+/, "")   // strip dangling "/" (Batman / The Flash) and "," (TWD, Book One)
            if (rest.length >= 2) return rest
        }
        return s
    }
    function specLine(ed) {
        var bits = []
        if (ed.creators)  bits.push(ed.creators)
        if (ed.pages)     bits.push(ed.pages + " Pages")
        if (ed.published) {                              // GCD dates look like "[October] 2017"
            var y = String(ed.published).match(/\d{4}/)  // → pull the 4-digit year, not slice(0,4)
            if (y) bits.push(y[0])
        }
        return bits
    }
    Column {
        id: col

        width: ledger.contentWidth
        spacing: 0

        // ================= HERO =================
        Row {
            width: parent.width
            spacing: ledger.narrowPortrait ? 14 : 26
            bottomPadding: ledger.narrowPortrait ? 12 : 26

            Rectangle {                                   // series cover
                id: heroCover
                visible: !ledger.narrowPortrait || !!dbSeries?.cover
                width: ledger.narrowPortrait ? 88 : 158
                height: ledger.narrowPortrait ? 132 : 236
                radius: 9
                color: "#15171f"; border.width: 1; border.color: theme.edge; clip: true
                Image {
                    anchors.fill: parent; anchors.margins: 1
                    source: dbSeries && dbSeries.cover ? dbSeries.cover : ""
                    fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true
                    sourceSize.width: 320
                }
            }
            Column {
                id: heroCaption
                width: parent.width - (!ledger.narrowPortrait || heroCover.visible ? heroCover.width + parent.spacing : 0)
                anchors.verticalCenter: ledger.narrowPortrait ? undefined : parent.verticalCenter
                spacing: 8
                Text { text: "Comics"; color: theme.gold; font.family: theme.ui; font.pixelSize: 11
                    font.letterSpacing: 3.4; font.capitalization: Font.AllUppercase }
                Text { width: parent.width; text: seriesTitle
                    color: theme.ink; font.family: theme.display; font.pixelSize: ledger.narrowPortrait ? 30 : 50; font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                Text { visible: heroCreators.length > 0; width: parent.width; text: "by " + heroCreators
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                    elide: Text.ElideRight }
                Text {
                    text: {
                        var b = []
                        if (dbSeries && dbSeries.rank) b.push("#" + dbSeries.rank + " Most-Read")
                        if (dbSeries && dbSeries.publisher) b.push(dbSeries.publisher)
                        var n = dbSeries && dbSeries.editions ? dbSeries.editions.length : 0
                        b.push(n + " collected edition" + (n === 1 ? "" : "s"))
                        if (coverageLabel().length) b.push(coverageLabel())
                        return b.join("   ·   ")
                    }
                    width: ledger.narrowPortrait ? parent.width : implicitWidth
                    wrapMode: ledger.narrowPortrait ? Text.Wrap : Text.NoWrap
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 14
                }
                Text { visible: heroSynopsis.length > 0; width: Math.min(parent.width, 620)
                    text: heroSynopsis; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 14
                    wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                    lineHeight: 1.35; topPadding: 5 }
                LibraryButton {
                    parent: ledger.narrowPortrait ? heroActions : heroCaption
                    world: "tankoban"
                    visible: !!ledger.libraryEntry
                    entry: ledger.libraryEntry
                }
                CollectionsUi.AddToCollectionsButton {
                    parent: ledger.narrowPortrait ? heroActions : heroCaption
                    objectName: "comicAddToCollections"
                    reference: CollectionsReferences.locg(ledger.libraryEntry)
                }
            }
        }
        Flow {
            id: heroActions
            visible: ledger.narrowPortrait
            width: parent.width
            bottomPadding: 16
            spacing: 8
        }
        Rectangle { width: parent.width; height: 1; color: theme.edge }
        SourceExtensionPrompt {
            width: ledger.width
            visible: !ledger.getComicsEnabled
            namePrefix: "comicLedgerSource"
            message: qsTr("GetComics is needed to download these editions.")
            actionLabel: qsTr("Set up GetComics")
            onOpenExtensionsRequested: ledger.requestGetComics(ledger)
        }

        // ================= FORMAT GROUPS =================
        Repeater {
            model: ledger.formatGroups
            delegate: Column {
                required property var modelData
                width: col.width
                topPadding: 26
                spacing: 4

                Row {                                     // section header
                    width: parent.width; spacing: 14
                    Text { text: modelData.format; color: theme.gold; font.family: theme.ui; font.pixelSize: 12
                        font.letterSpacing: 2.8; font.capitalization: Font.AllUppercase
                        anchors.verticalCenter: parent.verticalCenter }
                    Text { text: modelData.editions.length; color: theme.inkDimmer
                        font.family: theme.ui; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle { width: parent.width - x; height: 1; color: Qt.rgba(0.94,0.77,0.29,0.34)
                        anchors.verticalCenter: parent.verticalCenter }
                }

                // ---- edition rows ----
                Repeater {
                    model: modelData.editions
                    delegate: Item {
                        id: ed
                        objectName: "comicDbEdition_" + ed.chId
                        required property var modelData
                        width: col.width
                        height: ledger.narrowPortrait ? (sourceRail.visible ? sourceRail.y + sourceRail.height
                            : rowBottom) + 12 : 192 + sourceRail.implicitHeight
                        readonly property real rowBottom: Math.max(edCover.visible ? edCover.y + edCover.height : 0,
                            actionTop + (ed.inFlight || ed.canAcquire || ed.canAlternate ? 48 : 0))
                        readonly property real actionTop: edCaption.y + edCaption.height + 8
                        readonly property real captionX: edCover.visible ? edCover.x + edCover.width + 12 : 4

                        property string chId: String(ed.modelData.locg_comic_id || ed.modelData.slug || "")
                        property var sourceRows: ed.modelData.sources || []
                        readonly property var officialSources: sourceRows.filter(function(s) {
                            return !s.fanMade && s.available !== false
                                   && (s.confidenceClass === "exact" || s.confidenceClass === "strong")
                        })
                        readonly property var communitySources: sourceRows.filter(function(s) { return !!s.fanMade })
                        readonly property var primarySource: officialSources.length ? officialSources[0] : null
                        property string postUrl: primarySource ? (primarySource.postUrl || "") : (ed.modelData.getcomics_post || "")
                        property bool   hasSource: officialSources.length > 0 || (!!ed.modelData.available && postUrl.length > 0)
                        readonly property bool canAcquire: chId.length > 0 && (hasSource || dlState === "done")
                        property string dlState: "none"     // none|resolving|queued|downloading|extracting|done|error|dead
                        property real   dlDone: 0
                        property real   dlTotal: 0
                        readonly property bool inFlight: dlState === "downloading" || dlState === "queued"
                                                      || dlState === "resolving"   || dlState === "extracting"
                                                      || dlState === "choosing"
                        // Every idle, undownloaded edition offers a smaller "Find alternate
                        // sources" action — whether or not a verified GetComics post exists.
                        readonly property bool canAlternate: chId.length > 0 && !inFlight && dlState !== "done"
                        // WT-08: one cancel request per in-flight download; cleared by the
                        // downloader's own finished/failed/removed outcome for this edition.
                        property bool cancelPending: false

                        function refreshDl() {
                            if (!ledger.comicsApi || !chId.length) return
                            var st = ledger.comicsApi.statusOf(chId)
                            ed.dlState = st.state; ed.dlDone = st.done; ed.dlTotal = st.total
                        }
                        // In-place cancel through the canonical downloader: no delete, no
                        // progress/forget side effect; teardown stays the downloader's.
                        function cancel() {
                            if (!ledger.comicsApi || !ed.inFlight || ed.cancelPending) return
                            ed.cancelPending = true
                            ledger.comicsApi.cancelDownload(ed.chId)
                        }
                        function primary() {
                            if (!ledger.comicsApi || !chId.length || !canAcquire) return
                            if (dlState === "dead") return
                            if (dlState === "done") { ledger.readRequested(chId, String(ed.modelData.display_title || ed.modelData.title || "")); return }
                            if (inFlight) return
                            if (!ledger.getComicsEnabled) {
                                ledger.requestGetComics(ed, function() { ed.primary() })
                                return
                            }
                            ed.dlState = "queued"
                            var editionTitle = String(ed.modelData.display_title || ed.modelData.title || "")
                            ledger.comicsApi.downloadIssue(chId, postUrl, ledger.gcTag, ledger.seriesTitle,
                                                 editionTitle, 0)
                            if (ledger.libraryEntry) Collection.add("tankoban", ledger.libraryEntry)
                        }
                        Component.onCompleted: refreshDl()
                        Connections {
                            target: ledger.comicsApi
                            function onProgress(cid, done, total) {
                                if (cid !== ed.chId) return
                                ed.dlState = "downloading"; ed.dlDone = done; ed.dlTotal = total
                            }
                            function onFinished(cid) {
                                if (cid !== ed.chId) return
                                ed.cancelPending = false; ed.dlState = "done"
                            }
                            function onFailed(cid, reason) {
                                if (cid !== ed.chId) return
                                ed.cancelPending = false
                                ed.dlState = Resolve.failureIsTerminal(reason) ? "dead" : "error"
                            }
                            function onRemoved(cid) {
                                if (cid !== ed.chId) return
                                ed.cancelPending = false; ed.dlState = "none"
                            }
                        }

                        Rectangle { anchors.fill: parent; color: ed.canAcquire && edMa.containsMouse ? Qt.rgba(1,1,1,0.045) : "transparent"; radius: 8 }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.rgba(1,1,1,0.055) }

                        Rectangle {                          // LARGE edition cover
                            id: edCover
                            anchors.left: parent.left; anchors.leftMargin: 4
                            anchors.top: parent.top; anchors.topMargin: 18
                            objectName: ed.objectName + "Cover"
                            visible: !ledger.narrowPortrait || editionArt.status === Image.Ready
                            width: ledger.narrowPortrait ? 64 : 104
                            height: ledger.narrowPortrait ? 96 : 156
                            radius: 7
                            color: "#15171f"
                            border.width: 1
                            border.color: ed.dlState === "done" ? Qt.rgba(0.94,0.77,0.29,0.5) : theme.edge
                            clip: true
                            Image { id: editionArt; anchors.fill: parent; anchors.margins: 1
                                // cover ladder (Hemanth 2026-07-17): baked cover first, else PRH's
                                // keyless ISBN cover CDN (images.penguinrandomhouse.com/cover/<isbn>,
                                // IPv4-only — no dead-IPv6 stall) carries art for most ISBN'd
                                // editions the pipeline missed. Error -> next rung -> quiet card.
                                property int rung: 0
                                readonly property var ladder: {
                                    var l = []
                                    if (ed.modelData.cover) l.push(ed.modelData.cover)
                                    var isbn = String(ed.modelData.isbn || "").replace(/-/g, "")
                                    if (isbn.length) l.push("https://images.penguinrandomhouse.com/cover/" + isbn)
                                    return l
                                }
                                source: rung < ladder.length ? ladder[rung] : ""
                                onStatusChanged: if (status === Image.Error && rung < ladder.length) rung += 1
                                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true
                                sourceSize.width: 220 }
                        }

                        Column {                             // title · spec · blurb
                            id: edCaption
                            anchors.left: ledger.narrowPortrait ? parent.left : edCover.right
                            anchors.leftMargin: ledger.narrowPortrait ? ed.captionX : 20
                            anchors.right: ledger.narrowPortrait ? parent.right : ed.canAlternate ? altBtn.left : edState.left
                            anchors.rightMargin: ledger.narrowPortrait ? 8 : 16
                            anchors.verticalCenter: ledger.narrowPortrait ? undefined : edCover.verticalCenter
                            y: ledger.narrowPortrait ? 12 : 0
                            spacing: 7
                            Text { objectName: ed.objectName + "Title"; width: parent.width; text: ledger.displayTitle(ed.modelData.display_title || ed.modelData.title)
                                color: edMa.containsMouse && ed.canAcquire ? theme.gold : theme.ink
                                opacity: 1
                                font.family: theme.display; font.pixelSize: ledger.narrowPortrait ? 19 : 21; font.weight: Font.Medium
                                wrapMode: ledger.narrowPortrait ? Text.Wrap : Text.NoWrap
                                maximumLineCount: ledger.narrowPortrait ? 2 : 1
                                elide: Text.ElideRight }
                            // "Collects #1-6" lines REMOVED (Hemanth 2026-07-17, reversing his
                            // 2026-07-13 headline-datum call): GCD titles collected editions like
                            // single issues, so "…#1 · Collects #1-6" read as confusion, not data.
                            Text {
                                objectName: ed.objectName + "Metadata"
                                width: parent.width
                                text: ledger.specLine(ed.modelData).join(" · ")
                                visible: ledger.narrowPortrait && text.length > 0
                                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                                wrapMode: Text.Wrap
                            }
                            Row {
                                spacing: 13; visible: !ledger.narrowPortrait && specRep.count > 0
                                Repeater { id: specRep; model: ledger.specLine(ed.modelData)
                                    delegate: Row { spacing: 13
                                        required property var modelData
                                        required property int index
                                        Text { visible: index > 0; text: "·"; color: theme.inkDimmer; opacity: 0.5
                                            font.family: theme.ui; font.pixelSize: 14 }
                                        Text { text: modelData; color: index === 0 ? theme.inkDim : theme.inkDimmer
                                            font.family: theme.ui; font.pixelSize: 14 }
                                    }
                                }
                            }
                            Text {
                                parent: ledger.narrowPortrait ? sourceRail : edCaption
                                width: parent.width; visible: !!ed.modelData.description
                                text: ed.modelData.description || ""
                                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.3 }
                        }

                        Column {
                            id: sourceRail
                            anchors.left: ledger.narrowPortrait ? parent.left : edCover.right
                            anchors.leftMargin: ledger.narrowPortrait ? ed.captionX : 20
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.top: ledger.narrowPortrait ? undefined : edCover.bottom
                            anchors.topMargin: 10
                            y: ledger.narrowPortrait ? ed.rowBottom + 8 : 0
                            spacing: 4
                            visible: ed.officialSources.length > 0 || ed.communitySources.length > 0
                                || (ledger.narrowPortrait && !!ed.modelData.description)

                            Text {
                                visible: ed.officialSources.length > 0
                                text: ed.officialSources.length + " verified source" + (ed.officialSources.length === 1 ? "" : "s")
                                color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                            }
                            Repeater {
                                model: ed.officialSources
                                delegate: Row {
                                    required property var modelData
                                    width: sourceRail.width; height: 22; spacing: 10
                                    Text { text: modelData.format || modelData.kind || "GetComics"; color: theme.gold; font.family: theme.ui; font.pixelSize: 11 }
                                    Text { text: modelData.date || ""; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11 }
                                    Text { width: parent.width - x; text: modelData.title || ""; color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11; elide: Text.ElideRight }
                                }
                            }
                            Text {
                                visible: ed.communitySources.length > 0
                                text: "Community Collections · " + ed.communitySources.length
                                color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12; topPadding: 3
                            }
                            Repeater {
                                model: ed.communitySources
                                delegate: Text {
                                    required property var modelData
                                    width: sourceRail.width
                                    text: (modelData.format || modelData.kind || "Community") + " · " + (modelData.title || "")
                                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11; elide: Text.ElideRight
                                }
                            }
                        }

                        // download-state symbol: read (done) · % (in flight) · GetComics download.
                        // Unavailable editions stay visible as bibliography with no action glyph.
                        Item {
                            id: edState
                            objectName: "comicDbEditionState_" + ed.chId
                            anchors.right: ledger.narrowPortrait ? undefined : parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: ledger.narrowPortrait ? undefined : edCover.verticalCenter
                            x: ledger.narrowPortrait ? ed.captionX + (ed.canAlternate ? 56 : 0) : 0
                            y: ledger.narrowPortrait ? ed.actionTop : 0
                            // In flight: progress at the left, Cancel (below) at the right.
                            width: ed.inFlight ? 156 : ledger.narrowPortrait ? 48 : 40
                            height: ledger.narrowPortrait ? 48 : 40
                            Rectangle {
                                visible: ledger.narrowPortrait && ed.canAcquire && !ed.inFlight
                                anchors.fill: parent; radius: 12
                                color: editionKeyboard.interactionActive ? theme.glassHi : theme.glassSubtle
                                border.color: theme.edge
                            }
                            Image {                          // read (downloaded)
                                anchors.centerIn: parent; visible: ed.dlState === "done"
                                source: "../assets/icons/books.svg"; width: ledger.narrowPortrait ? 20 : 24; height: width }
                            Text {                           // download progress %
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                width: 48; horizontalAlignment: Text.AlignHCenter; visible: ed.inFlight
                                text: ed.dlTotal > 0 ? Math.round(ed.dlDone / ed.dlTotal * 100) + "%" : "…"
                                color: theme.gold; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Image {                          // verified GetComics download
                                anchors.centerIn: parent
                                visible: ed.hasSource && !ed.inFlight && ed.dlState !== "done"
                                source: "../assets/icons/download.svg"; width: ledger.narrowPortrait ? 20 : 23; height: width
                                opacity: 0.92 }
                        }
                        MouseArea {
                            id: edMa
                            anchors.fill: ledger.narrowPortrait ? edState : parent
                            enabled: ed.canAcquire && (!ledger.narrowPortrait || !ed.inFlight)
                            hoverEnabled: enabled
                            cursorShape: (ed.canAcquire || ed.dlState === "done") ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: ed.primary()
                        }
                        KeyboardAction {
                            id: editionKeyboard
                            anchors.fill: ledger.narrowPortrait ? edState : parent
                            pointerEnabled: false
                            focusEnabled: ed.canAcquire && (!ledger.narrowPortrait || !ed.inFlight)
                            focusRadius: 12
                            accessibleName: (ed.dlState === "done" ? "Read " : "Download ")
                                + ledger.displayTitle(ed.modelData.display_title || ed.modelData.title)
                            onTriggered: ed.primary()
                        }

                        // WT-08: in-place Cancel for this edition's in-flight download, declared
                        // after edMa so it owns its own taps (never starts/reads the edition).
                        Rectangle {
                            objectName: "comicDbCancel_" + ed.chId
                            visible: ed.inFlight
                            enabled: !ed.cancelPending
                            x: edState.x + edState.width - width
                            y: edState.y + (edState.height - height) / 2
                            width: 100; height: 48; radius: 12
                            color: cancelAction.interactionActive ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                            border.width: 1; border.color: theme.edge
                            Text {
                                anchors.centerIn: parent
                                text: ed.cancelPending ? "Cancelling…" : "Cancel"
                                color: theme.gold; font.family: theme.ui; font.pixelSize: 13
                            }
                            KeyboardAction {
                                id: cancelAction
                                anchors.fill: parent
                                accessibleName: "Cancel download of " + ledger.displayTitle(ed.modelData.display_title || ed.modelData.title)
                                onTriggered: ed.cancel()
                            }
                        }

                        // ── Find alternate sources: a smaller circular action with its OWN
                        //    MouseArea, declared AFTER edMa so it stacks above it — clicking
                        //    here opens the torrent picker and NEVER the GetComics download. ──
                        Rectangle {
                            id: altBtn
                            objectName: ed.objectName + "Search"
                            visible: ed.canAlternate
                            anchors.right: ledger.narrowPortrait ? undefined : edState.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: ledger.narrowPortrait ? undefined : edCover.verticalCenter
                            x: ledger.narrowPortrait ? ed.captionX : 0
                            y: ledger.narrowPortrait ? ed.actionTop : 0
                            width: ledger.narrowPortrait ? 48 : 38
                            height: width; radius: ledger.narrowPortrait ? 12 : 19
                            color: altMa.containsMouse ? Qt.rgba(1,1,1,0.10) : Qt.rgba(1,1,1,0.05)
                            border.width: 1
                            border.color: altMa.containsMouse ? Qt.rgba(0.94,0.77,0.29,0.45) : theme.edge
                            Behavior on border.color { ColorAnimation { duration: 140 } }
                            Image {
                                anchors.centerIn: parent
                                source: "../assets/icons/search.svg"; width: ledger.narrowPortrait ? 20 : 17; height: width
                                opacity: altMa.containsMouse ? 1.0 : 0.82
                            }
                            MouseArea {
                                id: altMa; anchors.fill: parent; enabled: ed.canAlternate
                                hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: ledger.alternateSourcesRequested(ed.modelData, ed.chId)
                            }
                            KeyboardAction {
                                id: alternateSourcesKeyboard
                                anchors.fill: parent
                                pointerEnabled: false
                                focusEnabled: ed.canAlternate
                                accessibleName: "Find alternate sources"
                                onTriggered: ledger.alternateSourcesRequested(ed.modelData, ed.chId)
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Find alternate sources"
                        }
                    }
                }
            }
        }

    }
}
