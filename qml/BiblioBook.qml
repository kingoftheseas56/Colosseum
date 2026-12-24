// BiblioBook — the book "dust-jacket" detail page. Owner: A2. OUR OWN design (NOT the manga series
// view): the cover as a physical object · a tagline · an expandable synopsis · an
// "Editions" panel. Opens as a layer over the Biblio world (Main.qml bookLayer). `book` is a full
// Apple object from BiblioApi.fullBook.
//
// Editions are live acquisition surfaces: tracked LibGen files download in-app, while page-only
// sources remain explicit external links. Arc 19 keeps those power-user controls acquire-only.

import QtQuick
import QtCore
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window
import "BiblioApi.js" as BiblioApi
import "BiblioLibraryApi.js" as LibraryApi
import "AudiobookReleases.js" as Releases
import "ExtensionsCatalog.js" as ExtensionCatalog
import "EssentialInstall.js" as EssentialInstall
import "AudiobookFlowData.js" as AudiobookFlowData
import "collections" as CollectionsUi
import "CollectionsReferences.js" as CollectionsReferences

Item {
    id: detail
    property real contentBottomInset: 0
    objectName: "biblioBookDetail"   // test-only seam: Lanista qml-get reads localPath/readError/pendingReadTransport
    property var book: ({})
    property var copiesIntent: null
    property var audiobookCatalog: null
    signal volumeRequested(var volume)
    readonly property var seriesContext: book.seriesContext || null
    readonly property var volumes: {
        if (!seriesContext) return []
        const known = seriesContext.volumes || []
        if (!seriesContext.id || !audiobookCatalog?.series) return known
        audiobookCatalog.revision
        const works = audiobookCatalog.series(seriesContext.id)?.works || []
        if (!works.length) return known
        const result = Array.from(works).map(row => {
            const id = row.workId || row.id
            const match = known.find(v => v.audiobookWorkId === id)
            return Object.assign({}, match || { id: "audio:" + id, audiobookWorkId: id,
                title: row.title, cover: row.coverUrl || row.cover || "", author: row.author || "" },
                {volumeNumber: row.numberText || row.number_text || match?.volumeNumber || ""})
        })
        for (const v of known) {
            const n = Number(v.volumeNumber)
            if (!n || result.some(row => Number(row.volumeNumber) === n)) continue
            const index = result.findIndex(row => Number(row.volumeNumber) > n)
            if (index > 0) result.splice(index, 0, v)
        }
        return result
    }
    function selectVolume(volume) {
        if (!volume || !seriesContext) return
        const selected = Object.assign({}, volume, {seriesContext})
        if (selected.audiobookWorkId && !selected.author && audiobookCatalog?.work) {
            const work = audiobookCatalog.work(selected.audiobookWorkId) || {}
            selected.author = AudiobookFlowData.authorFor(work)
        }
        volumeRequested(selected)
    }
    // A remote series row may precede its author and artwork. Only update
    // the still-selected work when the catalogue publishes its details.
    function completeWork() {
        const selected = book
        if (!selected?.audiobookWorkId || selected.author || !audiobookCatalog?.work) return
        const work = audiobookCatalog.work(selected.audiobookWorkId) || {}
        const author = AudiobookFlowData.authorFor(work)
        if (!author || selected !== book) return
        const cover = work.coverUrl || work.recordings?.find(r => r.coverUrl)?.coverUrl || ""
        volumeRequested(Object.assign({}, selected, {author, cover: selected.cover || cover,
                                                       audioCover: selected.audioCover || cover}))
    }
    Connections {
        target: detail.audiobookCatalog
        ignoreUnknownSignals: true
        function onRevisionChanged() {
            if (detail.book?.audiobookWorkId && !detail.book.author) Qt.callLater(detail.completeWork)
        }
    }
    property string sourceMode: ""
    property string sourceFilter: "all"
    readonly property var providerOptions: sourceMode === "audio"
        ? ["all", "Tankorent", "AudioBookBay"] : ["all", "LibGen", "Tankorent"]
    readonly property int sourceCount: sourceMode === "audio" ? audioResults.length : torrents.length + editions.length
    readonly property var filteredAudio: sourceFilter === "all" ? audioResults
        : audioResults.filter(row => includesProvider(row.request ? "Tankorent" : "AudioBookBay"))
    function includesProvider(provider) { return sourceFilter === "all" || sourceFilter === provider }
    function providerCount(provider) {
        if (provider === "all") return sourceCount
        if (sourceMode === "audio")
            return audioResults.filter(row => (row.request ? "Tankorent" : "AudioBookBay") === provider).length
        return provider === "Tankorent" ? torrents.length : editions.length
    }
    readonly property int selectedSourceCount: providerCount(sourceFilter)
    onSelectedSourceCountChanged: if (!selectedSourceCount) sourceFilter = "all"
    onSourceModeChanged: {
        sourceFilter = "all"
        filters.currentIndex = 0
    }

    component BiblioSource: SourceRow {
        required property var entry
        required property var list
        required property string providerName
        required property string status
        required property real progress
        property bool selectedCopy: false
        property bool seeking: false // a running torrent nobody is sending to
        property var extra: []
        signal chosen()
        signal cancelled()
        signal deleted()
        width: parent.width
        cancelAvailable: status === "downloading" || status === "queued" || status === "resolving"
        deleteAvailable: status === "done"
        onCancelRequested: cancelled()
        onDeleteRequested: deleted()
        bookSource: true
        singleAction: true
        stackedMetadata: width < 620
        copyAvailable: false
        keyboardSelected: list.activeFocus && list.currentIndex === rowIndex
        activationEnabled: !detail.audiobookBusy(status)
        primaryObjectName: "biblioSourceDownload_" + providerName + "_" + rowIndex
        primaryIcon: status === "done" ? "play" : status === "failed" ? "reset" : "arrowDown"
        primaryLabel: status === "done" ? (detail.sourceMode === "audio" ? qsTr("Listen") : qsTr("Open"))
                                        : note || qsTr("Download")
        note: status === "done" ? (selectedCopy ? qsTr("Selected") : qsTr("Downloaded"))
            : seeking && progress > 0 ? qsTr("%1% · Looking for seeders…").arg(Math.round(progress * 100))
            : seeking ? qsTr("Looking for seeders…")
            : status === "downloading" ? Math.round(progress * 100) + "%"
            : status === "failed" ? qsTr("Retry") : status === "queued" ? qsTr("Queued")
            : detail.audiobookBusy(status) ? qsTr("Preparing…") : ""
        source: ({
            release: entry.title || detail.bookTitle,
            addonName: providerName, site: entry.site || "",
            language: entry.language || "", seeders: entry.seeders,
            size: entry.request?.selectFromPack ? "" : entry.size
        })
        metaDetails: [entry.author || detail.book?.author, entry.language].concat(extra,
            stackedMetadata && sizeText !== "-" ? sizeText : "",
            stackedMetadata && seeders >= 0 ? qsTr("%1 seeders").arg(seeders) : ""
        ).filter(Boolean).map(String)
        onActivated: {
            list.currentIndex = rowIndex
            list.forceActiveFocus(Qt.MouseFocusReason)
            chosen()
        }
    }
    property real bookScroll: 0
    property var localRecordings: []
    Settings { id: preferredBooks; category: "biblioPreferredBooks" }
    property alias preferenceLocation: preferredBooks.location

    function showSources(mode) {
        bookScroll = page.contentY
        sourceMode = mode
        page.cancelFlick()
        page.contentY = 0
        if (mode === "audio") loadAudiobookSources()
        sourceBanner.back.forceActiveFocus(Qt.TabFocusReason)
    }
    function closeSources() {
        if (!sourceMode) return false
        const button = sourceMode === "audio" ? downloadAudio : downloadBook
        sourceMode = ""
        page.cancelFlick()
        page.contentY = bookScroll
        button.forceActiveFocus(Qt.BacktabFocusReason)
        return true
    }

    function listen() {
        if (audioLocal) {
            const key = audioRecordingKey
            if (!key || !audiobooksRef?.isDownloaded(key)) {
                loadAudiobookSources()
                return
            }
            // The selected local narrator can differ from the catalogue default.
            const bridge = Object.assign({}, audiobookBridge || {}, { recordingKey: key, pairKey: pairKey })
            if (audiobookBridge?.recordingKey !== key)
                bridge.recordingId = localRecordings.find(row => row.recordingKey === key)?.recordingId || ""
            audiobookBridgeRequested(bridge)
        } else if (hasAudiobookBridge) audiobookBridgeRequested(audiobookBridge)
        else {
            showSources("audio")
            startAudiobookLookup()
        }
    }

    property var vaultLibrary: typeof VaultLibrary !== "undefined" ? VaultLibrary : null
    property var biblioCatalog: typeof BiblioCatalog !== "undefined" ? BiblioCatalog : null
    readonly property string selectedVaultFileId: String(book.vaultFileId || "")
    readonly property var catalogueWork: {
        if (!biblioCatalog || typeof biblioCatalog.ebookPageWork !== "function")
            return {}
        const identity = selectedVaultFileId ? String(book.vaultIdentityId || "") : ""
        const appleEdition = !selectedVaultFileId && /^\d+$/.test(String(book.id || "")) ? String(book.id) : ""
        if (!identity.startsWith("biblio:") && !appleEdition)
            return {}
        return (biblioCatalog.revision, localCatalogueRevision,
                biblioCatalog.ebookPageWork(book.title || "", book.author || "", identity, appleEdition))
    }
    property int localCatalogueRevision: 0
    readonly property string vaultIdentityId: String(selectedVaultFileId ? book.vaultIdentityId || ""
        : book.canonicalId || catalogueWork.identityId || book.id || "")
    readonly property string vaultCatalogueRequestKey: selectedVaultFileId && catalogueWork.identityId
        ? JSON.stringify([selectedVaultFileId, catalogueWork.identityId, catalogueWork.appleEdition]) : ""
    property string pendingVaultCatalogueKey: ""
    property int vaultCatalogueGeneration: 0
    property var pendingVaultCatalogueRequest: null
    property var vaultCatalogueMetadata: null
    readonly property bool plainLocalSynopsis: !!selectedVaultFileId && !vaultCatalogueMetadata
    readonly property string bookTitle: (vaultCatalogueMetadata && vaultCatalogueMetadata.title)
        || (plainLocalSynopsis ? BiblioApi.localEbookTitle(bookDetails.title) : bookDetails.title) || ""
    readonly property string bookCover: (vaultCatalogueMetadata && vaultCatalogueMetadata.cover)
        || bookDetails.cover || bookDetails.coverUrl || ""
    readonly property string bookGenreLine: (vaultCatalogueMetadata && vaultCatalogueMetadata.genreLine)
        || bookDetails.genreLine || BiblioApi.genreLine(Array.isArray(bookDetails.genres) ? bookDetails.genres : [],
            bookDetails.author, String(bookDetails.year || bookDetails.canonicalFirstPublished || "").substring(0, 4))
    readonly property string bookTagline: (vaultCatalogueMetadata && vaultCatalogueMetadata.tagline) || bookDetails.tagline || ""
    readonly property string bookSynopsis: {
        const raw = vaultCatalogueMetadata?.synopsis || bookDetails.synopsis || ""
        return String(raw).split(/\n\n+/).map(BiblioApi.plainBookSynopsis).filter(Boolean).join("\n\n")
    }
    readonly property var vaultCopies: vaultLibrary
        ? (vaultLibrary.revision, detail.currentVaultCopies()) : []
    readonly property var preferredVaultCopy: selectedVaultFileId
        ? vaultCopies.find(copy => copy.id === selectedVaultFileId)
        : vaultCopies.find(copy => copy.available)
    onVaultCopiesChanged: Qt.callLater(detail.refreshLocal)
    onVaultCatalogueRequestKeyChanged: Qt.callLater(detail.refreshVaultCatalogueMetadata)
    Connections {
        target: detail.biblioCatalog
        ignoreUnknownSignals: true
        function onVaultIdentityIndexReady() { ++detail.localCatalogueRevision }
    }
    property Item backdrop
    property bool androidHost: Qt.platform.os === "android"
        || !!(detail.Window.window && detail.Window.window.phonePreviewActive === true)
    property bool androidBookFormats: Qt.platform.os === "android"
    property bool unsupportedEditions: false
    property bool unsupportedTorrents: false
    property var localReadCopies: []
    property var localReadCopy: null
    property string selectedEditionId: ""
    property string selectedEditionTransport: ""
    property real safeAreaLeft: detail.SafeArea.margins.left
    property real safeAreaRight: detail.SafeArea.margins.right
    readonly property bool narrowPortrait: !!(detail.Window.window && detail.Window.window.narrowPortrait === true) || (width > 0 && width < 720)
    readonly property real outerLeftInset: Math.max(narrowPortrait ? 18 : layout.outerPageMargin, safeAreaLeft)
    readonly property real outerRightInset: Math.max(narrowPortrait ? 18 : layout.outerPageMargin, safeAreaRight)
    AdaptiveLayout {
        id: layout
        androidHost: detail.androidHost
        viewportWidth: detail.width
        viewportHeight: detail.Window.window ? detail.Window.window.height : detail.height
    }
    property var editions: []
    property bool edLoading: false
    property string localPath: ""        // a downloaded edition of this book on disk ("" = none yet)
    property var torrents: []            // ranked rows from BookTorrents (native order — no re-sort)
    property bool torLoading: false
    property bool torExpanded: false     // "See more" toggle — collapsed to torCap by default
    property int torCap: 5               // rows shown before "See more"

    // Arc 19: injectable service seams preserve production defaults while letting the
    // foreground Read contract run deterministically in an offscreen harness.
    property var extensionsRef: (typeof Extensions !== "undefined") ? Extensions : null
    readonly property bool libgenEnabled: ExtensionCatalog.libgenEnabled(detail.extensionsRef)
    property int libgenGeneration: 0
    property var libgenRequest: null
    // LibGen is a Tankorent site: install Tankorent, or turn LibGen back on in it.
    function enableLibgen(resume) {
        if (detail.libgenEnabled) return false
        if (!detail.tankorentEnabled)
            return detail.requestSource("colosseum.well.indexers", resume)
        const owner = detail.extensionsRef
        if (!owner?.setTankorentLibgenSelected || !owner.setTankorentLibgenSelected(true)) return false
        if (resume) Qt.callLater(resume)
        return true
    }
    onLibgenEnabledChanged: {
        detail.loadLibgenEditions()
        if (!detail.libgenEnabled)
            detail._resolvePendingLookup(detail.pendingReadGeneration)
    }
    property var booksRef: (typeof Books !== "undefined") ? Books : null
    property var bookTorrentsRef: (typeof BookTorrents !== "undefined") ? BookTorrents : null
    property var audiobooksRef: (typeof Audiobooks !== "undefined") ? Audiobooks : null
    property var audioSessionRef: null
    readonly property bool audiobookBayEnabled:
        ExtensionCatalog.abbEnabled(detail.extensionsRef)
    property int audiobookGeneration: 0
    onAudiobookBayEnabledChanged: detail.loadAudiobookSources()
    readonly property bool tankorentEnabled: {
        var owner = detail.extensionsRef
        if (!owner || !owner.installed) return false
        var rows = (owner.revision, owner.installed()) || []
        for (var i = 0; i < rows.length; ++i)
            if (rows[i].id === "colosseum.well.indexers") return rows[i].enabled === true
        return false
    }
    onTankorentEnabledChanged: {
        detail.loadTorrents()
        Qt.callLater(detail.loadAudiobookSources)
    }
    property var collectionRef: (typeof Collection !== "undefined") ? Collection : null
    property var progressRef: (typeof Progress !== "undefined") ? Progress : null

    // Foreground consumption intent is page-local and ephemeral. The download engines remain
    // the durable acquisition authorities and keep running when this intent is abandoned.
    property int pendingReadGeneration: 0
    property string pendingReadTransport: ""     // "lookup" | "choice" | "books" | "torrent"
    property string pendingReadAcquisitionId: "" // md5 or infoHash
    property string pendingReadBookIdentity: ""  // pairKey at the instant Read was asserted
    property string pendingReadState: ""
    property real pendingReadReceived: 0
    property real pendingReadTotal: 0
    property string readError: ""
    property string explicitEditionMd5: ""
    property string explicitEditionBookIdentity: ""
    property bool readChoiceOpen: false
    property var readChoiceRows: []
    property int readChoiceIndex: 0
    property Item readChoiceReturn: null
    readonly property bool pendingReadActive: detail.pendingReadTransport.length > 0

    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal readRequested(string path, var book)   // a downloaded edition is on disk, ready for the reader
    signal openExtensionsRequested()
    property var audiobookBridge: null
    signal audiobookBridgeRequested(var bridge)
    property var audioStreamsRef: typeof AudiobookStreams !== "undefined" ? AudiobookStreams : null
    signal audiobookListenRequested(var request)      // out of its torrent, without downloading
    signal readAlongRequested(var ebook, string recordingKey)
    readonly property string selectedRecording: audioRecordingKey || audiobookBridge?.recordingKey || ""
    readonly property bool canReadAndListen: !!localPath && !!selectedRecording && !pendingReadActive

    function readAndListen() {
        const key = detail.selectedRecording
        const path = detail.localPath
        detail.refreshLocal()
        if (!detail.canReadAndListen || detail.localPath !== path || detail.selectedRecording !== key
                || !detail.audiobooksRef || !detail.audiobooksRef.isDownloaded(key)) {
            detail.loadAudiobookSources()
            return
        }
        detail._invalidateReadIntent()
        const copy = detail.localReadCopy
        detail.readAlongRequested(Object.assign({}, detail.book, {
            path: path, editionId: copy ? copy.id : "", editionTransport: copy ? copy.transport : "",
            audiobookWorkId: detail.audiobookBridge?.workId || detail.book.audiobookWorkId || ""
        }), key)
    }
    readonly property bool hasAudiobookBridge: !!audiobookBridge
        && !!(audiobookBridge.recordingKey || audiobookBridge.workId)
    readonly property string bridgeRecording: audiobookBridge?.recordingKey || ""
    onBridgeRecordingChanged: detail.loadAudiobookSources()

    property var abRows: []
    property var audioTorrentsRef: typeof AudiobookTorrents !== "undefined" ? AudiobookTorrents : null
    property string audioTorKey: ""
    property string audioTorToken: ""
    property string audioTorError: ""
    property var audioTorRows: []
    readonly property var audioResults: audioTorRows.concat(abRows.filter(row =>
        !audioTorRows.some(hit => hit.infoHash.toLowerCase() === String(row.infoHash).toLowerCase())))

    function cancelAudioTorrents() {
        const token = audioTorToken
        audioTorToken = ""
        if (token && audioTorrentsRef) audioTorrentsRef.cancel(token)
    }
    function loadAudioTorrents(key) {
        const context = {workId: book?.audiobookWorkId || audiobookBridge?.workId || "",
                         seriesName: book?.seriesContext?.name || "", volume: book?.volumeNumber || ""}
        const query = key && (!audioLocal || sourceMode === "audio") && tankorentEnabled && book?.author && audioTorrentsRef?.searchBook
            ? JSON.stringify([key, book.title, book.author, context]) : ""
        if (query === audioTorKey) return
        cancelAudioTorrents()
        audioTorKey = query
        audioTorRows = []
        audioTorError = ""
        if (!query) return
        audioTorToken = "book-" + Date.now() + "-" + Math.random()
        audioTorrentsRef.searchBook(audioTorToken, book.title, book.author, key, context)
    }
    function audioHits(token, rows) {
        if (!token || token !== audioTorToken || !tankorentEnabled) return
        audioTorRows = rows.map(row => Object.assign({}, row, {
            infoHash: row.request.infoHash, slug: "tankorent:" + row.request.infoHash
        }))
    }
    Connections {
        target: detail.audioTorrentsRef
        ignoreUnknownSignals: true
        function onSearchProgress(token, rows) { detail.audioHits(token, rows) }
        function onSearchFinished(token, rows, error) {
            if (!token || token !== detail.audioTorToken) return
            detail.audioHits(token, rows)
            detail.audioTorToken = ""
            detail.audioTorError = error || ""
        }
    }
    property bool abLoading: false
    property bool abLookupUnavailable: false
    property string abLookupKey: ""
    property var abRequest: null
    property string audioRecordingKey: ""
    // A work pairing key is distinct from the selected local recording.
    property string pairKey: (detail.book && detail.book.pairKey) ? detail.book.pairKey
                             : BiblioApi.pairKey(detail.book ? detail.book.title : "",
                                                 detail.book ? detail.book.author : "")
    property bool audioLocal: false                     // recomputed in loadEditions + on Audiobooks.finished

    Theme { id: theme }

    component BookAction: ExtensionsActionButton {
        id: action
        property string symbol
        property bool featured: false
        property bool quiet: false
        readonly property bool gold: featured && enabled
        readonly property color ink: gold ? "#201905" : !enabled ? theme.inkDim : quiet || hovered ? theme.gold : theme.ink
        implicitHeight: quiet ? 40 : 56
        implicitWidth: title.implicitWidth + 47
        opacity: enabled ? 1 : 0.76
        hoverEnabled: true
        padding: 0
        Accessible.name: text
        onKeyboardFocusReceived: detail.ensureBookItemVisible(action)
        background: Rectangle {
            radius: action.quiet ? 11 : 17
            color: action.gold ? (action.down ? "#d5a535" : action.hovered ? "#ffdb79" : theme.gold)
                : action.down ? "#33ffffff" : action.hovered && action.enabled ? "#24ffffff"
                : action.quiet ? "transparent" : action.featured ? "#12edc462" : "#15ffffff"
            border.width: action.visualFocus ? 2 : action.quiet || action.gold ? 0 : 1
            border.color: action.visualFocus ? (action.gold ? theme.ink : theme.gold)
                        : action.featured ? "#55f0c44a" : "#30ffffff"
            Behavior on color { ColorAnimation { duration: 110 } }
        }
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 8
                CollectionsUi.CollectionIcon {
                    id: glyph
                    name: action.symbol
                    width: action.quiet ? 17 : 21; height: width
                    visible: action.quiet || action.width >= title.implicitWidth + 49
                    strokeColor: action.ink
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    id: title
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, action.width - (glyph.visible ? glyph.width + 8 : 0) - 10))
                    text: action.text; color: action.ink
                    fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11
                    font.family: theme.ui; font.weight: action.featured ? Font.Bold : Font.DemiBold
                    font.pixelSize: action.quiet || action.width < 110 ? 13 : action.featured && action.width > 190 ? 17 : 15
                    elide: Text.ElideRight
                }
            }
        }
    }

    component EditionChoice: VaultLibraryComboBox {
        id: selector
        height: 42
        property bool recording: false
        Keys.onPressed: event => {
            if (titleNav.handleTitleChoice(event, selector)) event.accepted = true
        }
        indicator: CollectionsUi.CollectionIcon {
            name: "down"; x: selector.width - 30; anchors.verticalCenter: parent.verticalCenter
        }
        delegate: ItemDelegate {
            id: option
            required property var modelData
            required property int index
            width: selector.width - 8; height: 44
            highlighted: selector.highlightedIndex === index
            contentItem: Text {
                text: selector.recording ? [option.modelData.title, option.modelData.year, option.modelData.workId].filter(Boolean).join(" · ") : option.modelData.title
                color: option.index === selector.currentIndex ? theme.gold : theme.ink
                font.family: theme.ui; font.pixelSize: 13; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
            }
            background: Rectangle { color: option.highlighted ? theme.vaultSurfaceHi : theme.vaultSurface; radius: 8 }
        }
    }
    Keys.priority: Keys.AfterItem
    Keys.onPressed: (event) => {
        if (titleNav.handleTitleArrow(event)) event.accepted = true
        else if (!event.accepted) biblioBookScrollKeys.handle(event)
    }
    Keys.onReleased: (event) => {
        titleNav.handleRelease(event)
        biblioBookScrollKeys.handleRelease(event)
    }
    function focusTvTitleEntry() { return titleNav.focusTitleEntry() }
    readonly property string automationFocusedObject: titleNav.automationActiveFocusIdentity
    KeyboardSpatialNavigator {
        id: titleNav
        root: detail
        editableVerticalExit: true
        titleReady: !!detail.book.title
        titlePrimary: detail.sourceMode ? sourceBanner.back : primaryReadKeyboard
        titleSections: detail.sourceMode ? [sourceBanner, filters, ebookSources, audioSources]
                                         : [bar, coverCol, textCol, seriesHeader, owned]
    }
    MouseArea { anchors.fill: parent }                 // swallow clicks to the world beneath
    // SOLID page (doctrine: books = page solid, frame OS) — a calm dark reading ground so the busy
    // world page never bleeds through and the long-form text stays legible.
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#0c0f18" }
            GradientStop { position: 1.0; color: "#06070b" }
        }
    }

    // raised illuminated initial: oversize the first letter inline (QML has no CSS float drop-cap)
    function cancelVaultCatalogueRequest() {
        ++detail.vaultCatalogueGeneration
        const cancel = detail.pendingVaultCatalogueRequest
        detail.pendingVaultCatalogueRequest = null
        detail.pendingVaultCatalogueKey = ""
        if (cancel)
            cancel()
    }

    function refreshVaultCatalogueMetadata() {
        const key = detail.vaultCatalogueRequestKey
        if (key === detail.pendingVaultCatalogueKey)
            return
        detail.cancelVaultCatalogueRequest()
        detail.vaultCatalogueMetadata = null
        if (!key)
            return
        detail.pendingVaultCatalogueKey = key
        const work = detail.catalogueWork
        const generation = detail.vaultCatalogueGeneration
        function accept(metadata) {
            if (generation === detail.vaultCatalogueGeneration && key === detail.vaultCatalogueRequestKey)
                detail.vaultCatalogueMetadata = metadata
        }
        if (work.appleEdition) {
            detail.pendingVaultCatalogueRequest = BiblioApi.lookupEbookEdition(work.appleEdition, accept)
            return
        }
        detail.pendingVaultCatalogueRequest = BiblioApi.search(detail.book.title + " " + detail.book.author,
            function(candidates) {
                if (generation !== detail.vaultCatalogueGeneration || key !== detail.vaultCatalogueRequestKey)
                    return
                const matching = candidates.filter(candidate =>
                    detail.biblioCatalog.ebookPageWork(candidate.title, candidate.author, work.identityId,
                        String(candidate.id)).identityId === work.identityId)
                accept(matching.length === 1 ? matching[0] : null)
            })
    }

    // ── editions: live LibGen search for this book (recreates TB2's scraper) ──
    property var appleDetails: null
    property var cancelAppleLookup: null
    readonly property var bookDetails: currentBookDetails()

    // Source lookups may run before QML refreshes the bookDetails binding.
    function currentBookDetails() {
        return detail.appleDetails || detail.book || ({})
    }

    function loadPinnedAppleDetails() {
        if (cancelAppleLookup) cancelAppleLookup()
        cancelAppleLookup = null
        appleDetails = null
        const pin = book
        const id = BiblioApi.appleBookId(pin)
        if (!id || (pin.author && pin.cover && pin.synopsis)) return
        cancelAppleLookup = BiblioApi.lookupBookById(id, function(match) {
            if (detail.book === pin && match) {
                detail.appleDetails = BiblioApi.bookForRoute(pin, match)
                if (!pin.author && detail.appleDetails.author) detail.loadEditions()
            }
        })
    }

    property string previousWork: ""
    onBookChanged: {
        const work = book.pairKey || BiblioApi.pairKey(book.title, book.author)
        if (previousWork !== work) sourceMode = ""
        previousWork = work
        if (page) page.contentY = 0
        if (synopsis) synopsis.expanded = false
        if (book.audiobookWorkId && !book.author) Qt.callLater(detail.completeWork)
        detail.selectedEditionId = String((detail.book && detail.book.editionId) || "")
        detail.selectedEditionTransport = String((detail.book && detail.book.editionTransport) || "")
        detail.loadPinnedAppleDetails()
        detail.cancelVaultCatalogueRequest()
        detail.vaultCatalogueMetadata = null
        Qt.callLater(detail.refreshVaultCatalogueMetadata)
        detail.explicitEditionMd5 = ""
        detail.explicitEditionBookIdentity = ""
        detail._invalidateReadIntent()
        detail.readChoiceOpen = false
        detail.readChoiceRows = []
        detail.readError = ""
        detail.localPath = ""                 // never expose the previous book's ready path
        detail.loadEditions()
    }
    function loadEditions() {
        abCol.abActiveSlug = ""
        abCol.abState = "idle"
        detail.loadAudiobookSources()
        if (!detail.book || !detail.book.title) return
        detail.loadLibgenEditions()
        detail.loadTorrents()
        detail.refreshLocal()
    }

    Component.onDestruction: {
        detail.cancelVaultCatalogueRequest()
        detail.cancelAudioTorrents()
        if (detail.abRequest) detail.abRequest.cancel()
        if (detail.cancelAppleLookup) detail.cancelAppleLookup()
    }

    function requestSource(id, resume) {
        const key = detail._bookIdentity()
        return EssentialInstall.request(detail, detail.Window.window, id, function() {
            if (detail._bookIdentity() === key && resume) resume()
        })
    }

    function startAudiobookLookup() {
        if (!detail.tankorentEnabled
                && detail.requestSource("colosseum.well.indexers", detail.startAudiobookLookup)) return
        if (detail.abLookupUnavailable) detail.abLookupKey = ""
        detail.loadAudiobookSources()
    }

    function loadAudiobookSources() {
        detail.audioRecordingKey = ""
        detail.audioLocal = false
        // bookChanged can run before the pairKey binding has been notified.
        const key = detail.book?.title ? (detail.book.pairKey || BiblioApi.pairKey(detail.book.title, detail.book.author)) : ""
        if (key) abCol.syncStatus(key)
        if (!detail.audiobookBusy(abCol.abState) && abCol.abState !== "done")
            abCol.abActiveSlug = ""
        const downloads = detail.audiobooksRef
        detail.localRecordings = key && downloads?.recordingsForWork
            ? downloads.recordingsForWork(key).filter(row => row.local && !row.bundle) : []
        const preferred = detail.localRecordings.find(row => row.preferred)
        if (preferred) {
            detail.audioRecordingKey = preferred.recordingKey
            detail.audioLocal = true
        } else if (key && detail.audiobookBridge?.recordingKey && downloads && downloads.isDownloaded(detail.audiobookBridge.recordingKey)) {
            detail.audioRecordingKey = detail.audiobookBridge.recordingKey
            detail.audioLocal = true
        } else if (key && !detail.audiobookBridge?.needsChoice && downloads && downloads.isDownloaded(key)) {
            detail.audioRecordingKey = downloads.resolveRecordingKey ? downloads.resolveRecordingKey(key) : key
            detail.audioLocal = !!detail.audioRecordingKey
        }
        detail.loadAudioTorrents(key)
        // Local recording and bridge notifications can arrive during the same search.
        const lookup = key && (!detail.audioLocal || sourceMode === "audio") && detail.audiobookBayEnabled
            ? JSON.stringify([key, detail.book.title, detail.book.author]) : ""
        if (lookup === detail.abLookupKey) return
        detail.abLookupKey = lookup
        const generation = ++detail.audiobookGeneration
        if (detail.abRequest) detail.abRequest.cancel()
        detail.abRequest = null
        detail.abRows = []
        detail.abLoading = false
        detail.abLookupUnavailable = false
        if (!lookup) return
        detail.abLoading = true
        const matcher = typeof AudiobookRecordingMatcher !== "undefined" ? AudiobookRecordingMatcher : null
        detail.abRequest = Releases.bookCatalogue(detail.book.title, detail.book.author, matcher, function(rows, failed, complete) {
            if (!detail || !detail.audiobookBayEnabled || generation !== detail.audiobookGeneration
                    || key !== detail.pairKey) return
            detail.abRows = rows
            detail.abLoading = !complete
            detail.abLookupUnavailable = failed
        }, typeof TankorentSites !== "undefined" ? TankorentSites : null) || null
    }

    function loadLibgenEditions() {
        var gen = ++detail.libgenGeneration
        if (detail.libgenRequest) detail.libgenRequest.cancel()
        detail.libgenRequest = null
        detail.editions = []
        detail.unsupportedEditions = false
        detail.edLoading = false
        if (!detail.libgenEnabled || !detail.book || !detail.book.title) return
        detail.edLoading = true
        const queryBook = detail.currentBookDetails()
        detail.libgenRequest = BiblioApi.searchLibgen(queryBook.title, queryBook.author, function(eds, unsupported) {
            if (!detail || gen !== detail.libgenGeneration || !detail.libgenEnabled) return
            detail.libgenRequest = null
            detail.unsupportedEditions = !!unsupported
            detail.editions = eds
            detail.edLoading = false
            detail.refreshLocal()
            detail._resolvePendingLookup(detail.pendingReadGeneration)
        }, detail.androidBookFormats, typeof TankorentSites !== "undefined" ? TankorentSites : null)
    }

    // ── torrents: live federated indexer search for this book (BookTorrents facade) ──
    function loadTorrents() {
        var service = detail.bookTorrentsRef
        detail.torrents = []
        detail.unsupportedTorrents = false
        detail.torExpanded = false       // a new book collapses the shelf back to the top matches
        if (!detail.tankorentEnabled || !service || !detail.book || !detail.book.title) {
            detail.torLoading = false
            detail._resolvePendingLookup(detail.pendingReadGeneration)
            return
        }
        detail.torLoading = true
        const queryBook = detail.currentBookDetails()
        service.search(queryBook.title, queryBook.author || "")
    }
    Connections {
        target: detail.bookTorrentsRef
        ignoreUnknownSignals: true
        function onResultsReady(rows) {
            if (!detail.tankorentEnabled) return
            const found = Array.from(rows || [])
            detail.torrents = found.filter(row => detail.supportsTorrent(row))
            detail.unsupportedTorrents = found.length > 0 && detail.torrents.length === 0
            detail.torLoading = false
            detail.refreshLocal()
            detail._resolvePendingLookup(detail.pendingReadGeneration)
        }
        function onSearchFinished() {
            detail.torLoading = false
            detail._resolvePendingLookup(detail.pendingReadGeneration)
        }
    }
    function edMeta(ed) {
        var p = []
        if (ed.size) p.push("<b>" + ed.size + "</b>")
        if (ed.source) p.push(String(ed.source).toUpperCase())   // LIBGEN / OCEANOFPDF / …
        if (ed.year) p.push(ed.year)
        if (ed.language) p.push(ed.language)
        return p.join("   ·   ")
    }
    // A clean format badge — source rows can carry messy format strings, so pull a real
    // extension out if there is one, else "WEB" for page-only sources and "FILE" as a last resort.
    function fmtLabel(ed) {
        var f = String((ed && ed.format) || "").toLowerCase()
        var m = f.match(/\b(epub|pdf|mobi|azw3|azw|cbz|cbr|djvu|fb2|txt)\b/)
        if (m) return m[1].toUpperCase()
        if (f.indexOf("/") >= 0 && f.length <= 12) return f.toUpperCase()   // e.g. "pdf/epub"
        return (ed && ed.md5) ? "FILE" : "WEB"
    }

    // ── download-fed reading: a click pulls the file IN-APP (never out to a browser) ──
    // The native `Books` engine resolves LibGen's fresh key + streams the file to
    // <appdata>/books, then the reader opens that local file. Mirrors Tankoban 2.
    function dlName(ed) {
        var base = (detail.book && detail.book.title) ? detail.book.title : "book"
        return base + "." + ((ed && ed.format) ? ed.format : "epub")
    }
    function supportsEdition(row) {
        return !detail.androidBookFormats || BiblioApi.libgenFormatTier(row.format, true) > 0
    }
    function supportsTorrent(row) {
        // Unknown labels require the manifest; only the native picker can admit a file.
        const format = String(row.format || "").toLowerCase()
        return !detail.androidBookFormats || row.pack || BiblioApi.libgenFormatTier(format, true) > 0 || format === "ebook" || !format
    }
    function unsupportedBookMessage() { return qsTr("This device supports EPUB and PDF editions.") }
    function bestEdition() {
        const supported = detail.editions.filter(row => detail.supportsEdition(row))
        return supported.find(row => row.best) || supported[0] || null
    }
    function collectionEntry() {
        return { "id": detail.pairKey, "type": "book",
                 "title": detail.book.title || "", "cover": detail.book.cover || "",
                 "payload": ({ "book": detail.book }) }
    }
    function collectBook() {
        if (detail.collectionRef && detail.collectionRef.add)
            detail.collectionRef.add("biblio", detail.collectionEntry())
    }
    function _bookIdentity() { return String(detail.pairKey || "") }
    function readingProgress() {
        if (!detail.progressRef || !detail.progressRef.get || !detail.localPath.length) return -1
        const copy = detail.localReadCopy
        const rec = detail.progressRef.get("book", copy ? copy.id : detail._progressIdentity()) || ({})
        if (Number.isFinite(rec.progress)) return rec.progress
        const legacyPath = detail.progressRef.get("book", detail.localPath) || ({})
        if (Number.isFinite(legacyPath.progress)) return legacyPath.progress
        const legacy = detail.progressRef.get("book", detail._progressIdentity()) || ({})
        return legacy.resume && legacy.resume.path === detail.localPath && Number.isFinite(legacy.progress)
            ? legacy.progress : -1
    }
    function _progressIdentity() {
        return String((detail.book && detail.book.id) || detail.localPath || "")
    }
    function primaryReadLabel() {
        if (detail.pendingReadTransport === "books" || detail.pendingReadTransport === "torrent")
            return "Read when ready"
        if (detail.localPath.length) {
            var p = detail.readingProgress()
            if (p > 0 && p < 1) return "Continue"
        }
        return "Read"
    }
    function primaryReadStatus() {
        if (detail.readError.length) return detail.readError
        if (detail.localPath.length) {
            var p = detail.readingProgress()
            return (p > 0 && p < 1) ? (Math.round(p * 100) + "% read · Ready on this device")
                                    : "Ready on this device"
        }
        if (detail.pendingReadTransport === "lookup") return "Finding a readable edition…"
        if (detail.pendingReadTransport === "choice") return "Choose an edition to continue"
        if (detail.pendingReadTransport === "books" || detail.pendingReadTransport === "torrent") {
            if (detail.pendingReadState === "resolving") return "Preparing your edition…"
            if (detail.pendingReadState === "queued") return "Queued · your Read will open when ready"
            if (detail.pendingReadTotal > 0)
                return "Your Read is attached · " + Math.round(detail.pendingReadReceived / detail.pendingReadTotal * 100) + "%"
            return "Your Read is attached · downloading"
        }
        var best = detail.bestEdition()
        if (best && best.md5 && detail.booksRef)
            return "Preferred " + detail.fmtLabel(best) + " will be prepared if needed"
        if (detail.edLoading || detail.torLoading) return "Sources are loading"
        if (detail.editions.length || detail.torrents.length) return "Read will choose a tracked edition"
        return "No tracked readable source yet"
    }
    function _clearReadIntent() {
        detail.pendingReadTransport = ""
        detail.pendingReadAcquisitionId = ""
        detail.pendingReadBookIdentity = ""
        detail.pendingReadState = ""
        detail.pendingReadReceived = 0
        detail.pendingReadTotal = 0
        detail.readChoiceOpen = false
        detail.readChoiceRows = []
    }
    function _invalidateReadIntent() {
        detail.pendingReadGeneration += 1
        detail._clearReadIntent()
    }
    function _beginReadIntent() {
        detail.pendingReadGeneration += 1
        detail.pendingReadBookIdentity = detail._bookIdentity()
        detail.pendingReadTransport = "lookup"
        detail.pendingReadAcquisitionId = ""
        detail.pendingReadState = "finding"
        detail.pendingReadReceived = 0
        detail.pendingReadTotal = 0
        detail.readError = ""
        return detail.pendingReadGeneration
    }
    function _readIntentCurrent(gen) {
        return detail.pendingReadActive
            && Number(gen) === detail.pendingReadGeneration
            && detail.pendingReadBookIdentity === detail._bookIdentity()
    }
    function _inFlight(state) {
        return state === "resolving" || state === "queued" || state === "downloading"
    }
    function _status(service, id) {
        if (!service || !service.statusOf || !id) return ({ state: "none", received: 0, total: 0 })
        return service.statusOf(id) || ({ state: "none", received: 0, total: 0 })
    }
    function _candidate(transport, id, label, meta, payload) {
        return { transport: transport, id: String(id || ""), label: String(label || ""),
                 meta: String(meta || ""), payload: payload || ({}) }
    }
    function _activeReadCandidates() {
        var out = []
        var books = detail.booksRef
        if (books) {
            for (var i = 0; i < detail.editions.length; i++) {
                var ed = detail.editions[i]
                var md5 = String(ed.md5 || "")
                if (!md5.length || !detail.supportsEdition(ed)) continue
                var bs = detail._status(books, md5)
                if (detail._inFlight(String(bs.state || "")))
                    out.push(detail._candidate("books", md5, detail.fmtLabel(ed), detail.edMeta(ed), ed))
            }
        }
        var torrents = detail.bookTorrentsRef
        if (torrents) {
            for (var j = 0; j < detail.torrents.length; j++) {
                var tor = detail.torrents[j]
                var hash = String(tor.infoHash || "").toLowerCase()
                if (!hash.length || !detail.supportsTorrent(tor)) continue
                var ts = detail._status(torrents, hash)
                if (detail._inFlight(String(ts.state || "")))
                    out.push(detail._candidate("torrent", hash, tor.format || "EBOOK",
                                               tor.title || "Torrent", tor))
            }
        }
        return out
    }
    function _trackedReadChoices() {
        var out = []
        if (detail.booksRef) {
            for (var i = 0; i < detail.editions.length; i++) {
                var ed = detail.editions[i]
                if (!ed.md5 || !detail.supportsEdition(ed)) continue
                out.push(detail._candidate("books", ed.md5, detail.fmtLabel(ed), detail.edMeta(ed), ed))
            }
        }
        if (detail.bookTorrentsRef) {
            var cap = Math.min(detail.torrents.length, detail.torCap)
            for (var j = 0; j < cap; j++) {
                var tor = detail.torrents[j]
                if (!tor.infoHash || !detail.supportsTorrent(tor)) continue
                out.push(detail._candidate("torrent", String(tor.infoHash).toLowerCase(),
                                           tor.format || "EBOOK", tor.title || "Torrent", tor))
            }
        }
        return out
    }
    function _openReadChoice(rows, gen) {
        if (!detail._readIntentCurrent(gen)) return false
        detail.readChoiceRows = rows || []
        if (!detail.readChoiceRows.length) return false
        detail.pendingReadTransport = "choice"
        detail.pendingReadAcquisitionId = ""
        detail.pendingReadState = "choice"
        detail.readChoiceIndex = 0
        detail.readChoiceReturn = primaryReadKeyboard
        detail.readChoiceOpen = true
        Qt.callLater(function() { readChoiceFocus.forceActiveFocus(Qt.PopupFocusReason) })
        return true
    }
    function restoreReadChoiceFocus() {
        var target = detail.readChoiceReturn
        detail.readChoiceReturn = null
        if (target) Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function _targetReadCandidate(candidate, gen) {
        if (!candidate || !candidate.id || !detail._readIntentCurrent(gen)) return false
        var transport = String(candidate.transport || "")
        var service = transport === "books" ? detail.booksRef : detail.bookTorrentsRef
        if (!service) return false
        var id = String(candidate.id || "")
        if (transport === "torrent") id = id.toLowerCase()
        var state = detail._status(service, id)
        var stateName = String(state.state || "none")
        if (transport === "books" && stateName !== "done" && !detail._inFlight(stateName)
                && !detail.libgenEnabled) {
            detail._invalidateReadIntent()
            detail.readError = qsTr("LibGen is off. Turn it on in Tankorent.")
            return false
        }
        if (transport === "torrent" && stateName !== "done" && !detail._inFlight(stateName)
                && !detail.tankorentEnabled) {
            detail._invalidateReadIntent()
            detail.readError = "Tankorent is disabled in Extensions"
            return false
        }
        detail.pendingReadTransport = transport
        detail.pendingReadAcquisitionId = id
        detail.pendingReadState = stateName
        detail.pendingReadReceived = Number(state.received || 0)
        detail.pendingReadTotal = Number(state.total || 0)
        detail.readChoiceOpen = false
        detail.readChoiceRows = []
        if (stateName === "done") return detail._finishRead(transport, id, gen)
        if (detail._inFlight(stateName)) return true

        detail.collectBook()
        if (transport === "books") {
            var ed = candidate.payload || ({})
            service.downloadBook(id, detail.dlName(ed),
                                 (detail.book && detail.book.title) ? detail.book.title : "", 0,
                                 (detail.book && detail.book.author) ? detail.book.author : "")
        } else {
            service.download(id, detail.book.title || "", detail.book.author || "")
        }
        if (!detail._readIntentCurrent(gen)) return true
        var fresh = detail._status(service, id)
        detail.pendingReadState = String(fresh.state || "resolving")
        detail.pendingReadReceived = Number(fresh.received || 0)
        detail.pendingReadTotal = Number(fresh.total || 0)
        return true
    }
    function chooseReadSource(candidate) {
        var gen = detail.pendingReadGeneration
        if (detail.pendingReadTransport !== "choice" || !detail._readIntentCurrent(gen)) return
        if (candidate.path) {
            detail.selectDownloadedCopy(candidate.transport, candidate.id)
            if (detail.localReadCopy) detail.openDownloadedCopy(detail.localReadCopy)
        } else {
            detail._targetReadCandidate(candidate, gen)
        }
        detail.restoreReadChoiceFocus()
    }
    function cancelReadChoice() {
        detail._invalidateReadIntent()
        detail.readError = ""
        detail.restoreReadChoiceFocus()
    }
    function _finishRead(transport, id, gen) {
        if (!detail._readIntentCurrent(gen)
                || detail.pendingReadTransport !== transport
                || detail.pendingReadAcquisitionId !== String(id)) return false
        var service = transport === "books" ? detail.booksRef : detail.bookTorrentsRef
        var state = detail._status(service, id)
        if (String(state.state || "") !== "done") return false
        var path = transport === "books" ? service.localBook(id) : service.localFile(id)
        if (!path) return false
        if (!BiblioApi.readableDownloadedPath(path, detail.androidBookFormats)) {
            detail._failRead(transport, id, detail.unsupportedBookMessage())
            return false
        }
        detail.openDownloadedCopy({ transport: transport, id: id, path: path })
        return true
    }
    function _failRead(transport, id, reason) {
        if (detail.pendingReadTransport !== transport
                || detail.pendingReadAcquisitionId !== String(id)
                || detail.pendingReadBookIdentity !== detail._bookIdentity()) return
        detail._invalidateReadIntent()
        // Cancelling is the reader's own choice, not a failure.
        if (String(reason) === "cancelled by user") return
        detail.readError = reason && String(reason).length ? ("Read failed · " + reason) : "Read failed · try again"
    }
    function _resolvePendingLookup(gen) {
        if (!detail._readIntentCurrent(gen) || detail.pendingReadTransport !== "lookup") return false
        if (!detail.selectedEditionId && detail.preferredVaultCopy && detail.preferredVaultCopy.available) {
            detail.readVaultCopy(detail.preferredVaultCopy)
            return true
        }
        detail.refreshLocal()
        if (detail.localPath.length) {
            detail.openDownloadedCopy(detail.localReadCopy)
            return true
        }

        if (detail.localReadCopies.length > 1)
            return detail._openReadChoice(detail.localReadCopies, gen)
        var active = detail._activeReadCandidates()
        if (active.length === 1) return detail._targetReadCandidate(active[0], gen)
        if (active.length > 1) return detail._openReadChoice(active, gen)

        // Source inventories must settle before choosing a NEW acquisition. An already-known
        // active job above may be adopted immediately, but otherwise waiting preserves the
        // "adopt what is already arriving" precedence when the other transport returns later.
        if (detail.edLoading || detail.torLoading) {
            detail.pendingReadState = "finding"
            return true
        }
        var best = detail.bestEdition()
        if (best && best.md5 && detail.booksRef)
            return detail._targetReadCandidate(
                detail._candidate("books", best.md5, detail.fmtLabel(best), detail.edMeta(best), best), gen)

        // A page-only "best" edition cannot carry a tracked Read through completion.
        // Ask the user to choose among tracked alternatives instead of silently substituting
        // a different edition behind the source they were shown as preferred.
        if (best) {
            var choices = detail._trackedReadChoices()
            if (detail._openReadChoice(choices, gen)) return true
            detail._invalidateReadIntent()
            detail.readError = "This book only has external editions right now · use Editions"
            return false
        }

        // No LibGen edition exists. The torrent list is already ranked by BookTorrentRanker,
        // so its first row is the current product policy rather than a new QML heuristic.
        var tor = detail.torrents.find(row => detail.supportsTorrent(row))
        if (detail.bookTorrentsRef && tor) {
            return detail._targetReadCandidate(
                detail._candidate("torrent", String(tor.infoHash || "").toLowerCase(),
                                  tor.format || "EBOOK", tor.title || "Torrent", tor), gen)
        }
        var fallbackChoices = detail._trackedReadChoices()
        if (detail._openReadChoice(fallbackChoices, gen)) return true
        detail._invalidateReadIntent()
        if (detail.unsupportedEditions || detail.unsupportedTorrents
                || (detail.androidBookFormats && (detail.editions.length || detail.torrents.length))) {
            detail.readError = detail.unsupportedBookMessage()
            return false
        }
        if (!detail.libgenEnabled && detail.booksRef && detail.enableLibgen(detail.readBook)) return true
        detail.readError = qsTr("No tracked readable source yet")
        return false
    }
    function requestReading(path, metadata) {
        // An explicit Read must override even a remembered Read Along session.
        const saved = progressRef?.get?.("book", metadata.editionId || metadata.id || path)?.resume
        const resume = { path: path, readOnly: true }
        if (saved?.readOnly && saved.path === path && saved.readingCfi)
            resume.readingCfi = saved.readingCfi
        detail.readRequested(path, Object.assign({}, metadata, { resume: resume, openAudio: false }))
    }
    function readBook() {
        detail.explicitEditionMd5 = ""
        const local = detail.preferredVaultCopy
        if (!detail.selectedEditionId && local && local.available) {
            detail.readVaultCopy(local)
            return
        }
        if (detail.selectedVaultFileId) {
            detail.readError = qsTr("This copy is unavailable. Choose another source or reconnect its drive.")
            return
        }
        detail.refreshLocal()
        if (detail.localPath.length) {
            detail.openDownloadedCopy(detail.localReadCopy)
            return
        }
        var gen = detail._beginReadIntent()
        if (detail.selectedEditionId) {
            const alternatives = detail.localReadCopies.concat(detail._trackedReadChoices().filter(candidate =>
                !detail.localReadCopies.some(copy => copy.id === candidate.id && copy.transport === candidate.transport)))
            if (!detail._openReadChoice(alternatives, gen)) {
                detail._invalidateReadIntent()
                detail.readError = qsTr("This edition is unavailable. Reconnect its drive or choose another edition.")
            }
            return
        }
        detail._resolvePendingLookup(gen)
    }

    function currentVaultCopies() {
        if (!detail.vaultLibrary || typeof detail.vaultLibrary.ebookCopies !== "function") return []
        const copies = detail.vaultLibrary.ebookCopies(detail.vaultIdentityId, detail.selectedVaultFileId).slice()
        const ids = new Set(copies.map(copy => copy.id))
        // Vault can group embedded-metadata copies that have distinct catalogue IDs.
        for (const id of detail.book.vaultFileIds || []) {
            if (ids.has(id)) continue
            const copy = detail.vaultLibrary.ebookCopies("", id)[0]
            if (copy) {
                copies.push(copy)
                ids.add(id)
            }
        }
        return copies
    }
    function readVaultCopy(copy) {
        if (!copy || !detail.vaultLibrary) return
        const confirmed = detail.currentVaultCopies().find(current => current.id === copy.id && current.available)
        if (!confirmed) {
            detail.readError = qsTr("This copy is unavailable. Reconnect its drive and try again.")
            return
        }
        detail._invalidateReadIntent()
        detail.readError = ""
        detail.requestReading(confirmed.path, Object.assign({}, detail.book, { id: confirmed.id }))
    }
    // Explicit Editions/Torrents actions are acquire-only. They deliberately invalidate any
    // foreground Read before starting, so their completion can only stop at Ready.
    // Each download keeps its own edition. Deleting a copy is a separate Downloads action.
    function downloadEdition(ed) {
        if (!ed) return
        if (!detail.supportsEdition(ed)) {
            detail.readError = detail.unsupportedBookMessage()
            return
        }
        detail.explicitEditionMd5 = ""
        detail._invalidateReadIntent()
        detail.readError = ""
        if (ed.md5 && detail.booksRef) {
            var st = detail._status(detail.booksRef, String(ed.md5))
            if (String(st.state || "") === "done" || detail._inFlight(String(st.state || ""))) return
            if (!detail.libgenEnabled) {
                if (!detail.enableLibgen(function() { detail.downloadEdition(ed) }))
                    detail.readError = qsTr("LibGen is needed to download this edition.")
                return
            }
            detail.collectBook()
            detail.explicitEditionMd5 = String(ed.md5)
            detail.explicitEditionBookIdentity = detail._bookIdentity()
            detail.booksRef.downloadBook(ed.md5, detail.dlName(ed),
                                         detail.book.title || "", 0, detail.book.author || "")
        } else if (ed.url) {
            // External pages cannot participate in auto-open because Colosseum has no exact
            // completion signal for them. Preserve the existing explicit external-source lane.
            Qt.openUrlExternally(ed.url)
        }
    }
    function editionFailure(md5, reason) {
        if (detail.explicitEditionMd5 !== String(md5)
                || detail.explicitEditionBookIdentity !== detail._bookIdentity()) return
        detail.explicitEditionMd5 = ""
        if (detail.pendingReadActive) return
        for (var i = 0; i < detail.editions.length; ++i) {
            if (String(detail.editions[i].md5 || "") === String(md5)) {
                detail.readError = "Download failed · " + (reason || "try again")
                return
            }
        }
    }
    function bookResolvingState(md5) {
        var state = String(detail._status(detail.booksRef, String(md5)).state || "")
        return state === "queued" || state === "downloading" || state === "done" ? state : "resolving"
    }
    function downloadTorrent(row) {
        if (!row || !row.infoHash || !detail.bookTorrentsRef) return
        if (!detail.supportsTorrent(row)) {
            detail.readError = detail.unsupportedBookMessage()
            return
        }
        if (!detail.tankorentEnabled) {
            if (!detail.requestSource("colosseum.well.indexers", function() { detail.downloadTorrent(row) }))
                detail.readError = qsTr("Tankorent is needed to download this edition.")
            return
        }
        detail.explicitEditionMd5 = ""
        detail._invalidateReadIntent()
        detail.readError = ""
        var hash = String(row.infoHash).toLowerCase()
        var st = detail._status(detail.bookTorrentsRef, hash)
        if (String(st.state || "") === "done" || detail._inFlight(String(st.state || ""))) return
        detail.collectBook()
        detail.bookTorrentsRef.download(hash, detail.book.title || "", detail.book.author || "")
    }
    function ensureBookItemVisible(item) {
        if (!item || !page) return
        var p=item.mapToItem(page.contentItem,0,0)
        if (p.y < page.contentY + 12) page.contentY=Math.max(0,p.y-12)
        else if (p.y+item.height > page.contentY+page.height-12)
            page.contentY=Math.min(Math.max(0,page.contentHeight-page.height),p.y+item.height-page.height+12)
    }
    function activateTorrentRow(row) {
        if (!row) return
        var st=detail._status(detail.bookTorrentsRef,String(row.infoHash||"").toLowerCase())
        if (String(st.state || "") === "done") {
            detail.openSourceCopy("torrent", row.infoHash)
            return
        }
        if (!detail._inFlight(String(st.state || ""))) detail.downloadTorrent(row)
    }
    function activateEditionRow(row) {
        if (!row) return
        var st=detail._status(detail.booksRef,String(row.md5||""))
        if (String(st.state || "") === "done") {
            detail.openSourceCopy("books", row.md5)
            return
        }
        if (!detail._inFlight(String(st.state || ""))) detail.downloadEdition(row)
    }
    // Sources page: a finished copy opens in place; cancel and delete act on
    // the same download the Downloads page shows.
    function openSourceCopy(transport, id) {
        detail.selectDownloadedCopy(transport, id)
        const wanted = String(id || "").toLowerCase()
        const copy = detail.localReadCopies.find(c => c.transport === transport && c.id === wanted)
        if (copy) detail.openDownloadedCopy(copy)
    }
    function deleteSourceCopy(transport, id) {
        const service = transport === "books" ? detail.booksRef : detail.bookTorrentsRef
        const result = transport === "books" ? service?.deleteBook(id) : service?.removeCompletedBook(id)
        if (!result || result.success !== true) {
            detail.readError = result?.message || qsTr("This copy couldn’t be removed. Check storage.")
            return false
        }
        if (detail.selectedEditionTransport === transport
                && detail.selectedEditionId === String(id || "").toLowerCase()) {
            detail.selectedEditionId = ""
            detail.selectedEditionTransport = ""
        }
        detail.refreshLocal()
        return true
    }
    function cancelAudiobookSource() {
        if (!detail.audiobooksRef || !detail.pairKey) return
        detail.audiobooksRef.cancelDownload(detail.pairKey)
        abCol.syncStatus()
    }
    function deleteAudiobookSource(row) { detail.deleteRecording(detail.pairKey + "#src:" + row.infoHash) }
    function deleteRecording(key) {
        const result = detail.audiobooksRef?.deleteAudiobook(key)
        if (!result || result.success !== true) {
            detail.readError = result?.message || qsTr("This copy couldn’t be removed. Check storage.")
            return
        }
        if (detail.audioRecordingKey === key) {
            detail.audioRecordingKey = ""
            detail.audioLocal = false
        }
        detail.loadAudiobookSources()
    }
    function audiobookBusy(state) {
        return state === "resolving" || state === "queued" || state === "downloading"
                || state === "stopping" || state === "finishing"
    }
    function chooseRecording(key) {
        if (audiobooksRef?.setDefaultRecording && audiobooksRef.setDefaultRecording(pairKey, key))
            loadAudiobookSources()
    }
    // A collection has to be searched for this book first, so it can only be downloaded.
    function canListenLive(row) {
        return !!audioStreamsRef && !!row?.infoHash && !row.request?.selectFromPack && !row.request?.bundle
    }
    function audiobookRequest(row) {
        const bookId = (detail.localPath && typeof Reader2Bridge !== 'undefined') ? Reader2Bridge.bookKey(detail.localPath) : ""
        return row.request?.sourceKind === "tankorent"
            ? Object.assign({}, row.request, {bookId: bookId, bookPath: detail.localPath}) : {
            pairKey: detail.pairKey, recordingKey: detail.pairKey + "#src:" + row.infoHash,
            infoHash: row.infoHash, trackers: row.trackers || [],
            workId: detail.audiobookBridge?.workId || "", title: detail.book.title, author: detail.book.author,
            sourceKind: "abb", sourceRef: row.slug, narrators: row.narrators, language: row.language,
            abridgement: row.abridgement, format: row.format, bookId: bookId, bookPath: detail.localPath
        }
    }
    function activateAudiobookRow(row) {
        if (!row || !row.infoHash) return
        row = detail.audioResults.find(item => item.slug === row.slug && item.infoHash === row.infoHash)
        if (!row) return
        const torrent = row.request?.sourceKind === "tankorent"
        if (detail.audiobookBusy(abCol.abState)) return
        abCol.syncStatus()
        if (detail.audiobookBusy(abCol.abState)) return
        if (!(torrent ? detail.tankorentEnabled : detail.audiobookBayEnabled) || !detail.audiobooksRef) return
        const recording = detail.pairKey + "#src:" + row.infoHash
        if (detail.localRecordings.some(copy => copy.recordingKey === recording)) {
            chooseRecording(recording)
            detail.listen()
            return
        }
        abCol.failure = ""; abCol.abActiveSlug = row.slug; abCol.abState = "resolving"
        if (!detail.audiobooksRef.downloadRecording(detail.audiobookRequest(row))) {
            if (abCol.abState === "resolving") abCol.syncStatus(recording)
            return
        }
        if (detail.collectionRef) detail.collectionRef.add("biblio", detail.collectionEntry())
    }

    function selectDownloadedCopy(transport, id) {
        detail._invalidateReadIntent()
        detail.selectedEditionId = String(id || "").toLowerCase()
        detail.selectedEditionTransport = transport
        detail.refreshLocal(true)
        if (detail.localReadCopy && detail.pairKey)
            preferredBooks.setValue(Qt.md5(detail.pairKey), transport + ":" + detail.selectedEditionId)
        detail.readError = detail.localPath ? "" : qsTr("This edition is unavailable on this device.")
    }
    function openDownloadedCopy(copy) {
        if (!copy || !copy.path) return
        detail.selectedEditionId = copy.id
        detail.selectedEditionTransport = copy.transport
        detail.localReadCopy = copy
        detail.localPath = copy.path
        detail._invalidateReadIntent()
        detail.readError = ""
        detail.requestReading(copy.path, Object.assign({}, detail.book, {
            editionId: copy.id, editionTransport: copy.transport
        }))
    }
    function refreshLocal(selecting) {
        const local = detail.preferredVaultCopy
        detail.localReadCopy = null
        detail.localReadCopies = []
        detail.localPath = ""
        if (detail.selectedVaultFileId) {
            detail.localPath = local && local.available ? local.path : ""
            return
        }

        const copies = []
        const wanted = detail.book.pairKey || BiblioApi.pairKey(detail.book.title, detail.book.author)
        function add(transport, id, path, row) {
            id = String(id || "").toLowerCase()
            if (!id || !BiblioApi.readableDownloadedPath(path, detail.androidBookFormats)
                    || copies.some(copy => copy.path === String(path) || (copy.id === id && copy.transport === transport))) return
            const name = String(path).replace(/\\/g, "/").split("/").pop()
            copies.push({ transport: transport, id: id, path: String(path), label: name,
                          art: row?.art || "", bytes: Number(row?.bytes || 0),
                          meta: transport === "books" ? qsTr("Downloaded from LibGen") : qsTr("Downloaded torrent") })
        }
        function addInventory(transport, service) {
            if (!service || !service.downloadedBooks || !detail.book.author) return
            const rows = service.downloadedBooks() || []
            for (const row of rows) {
                if (!row.missing && BiblioApi.pairKey(row.title, row.author) === wanted)
                    add(transport, row.id, row.path, row)
            }
        }
        const books = detail.booksRef
        const torrents = detail.bookTorrentsRef
        addInventory("books", books)
        addInventory("torrent", torrents)
        for (const edition of detail.editions)
            if (books && edition.md5) add("books", edition.md5, books.localBook(edition.md5))
        for (const torrent of detail.torrents)
            if (torrents && torrent.infoHash) add("torrent", torrent.infoHash, torrents.localFile(torrent.infoHash))

        const preferred = !selecting && wanted ? preferredBooks.value(Qt.md5(wanted), "") : ""
        const savedCopy = preferred && copies.find(copy => copy.transport + ":" + copy.id === preferred)
        if (savedCopy) {
            detail.selectedEditionId = savedCopy.id
            detail.selectedEditionTransport = savedCopy.transport
        } else if (preferred === detail.selectedEditionTransport + ":" + detail.selectedEditionId) {
            detail.selectedEditionId = ""
            detail.selectedEditionTransport = ""
        }
        let last = null
        if (!detail.selectedEditionId && detail.progressRef && detail.progressRef.recent) {
            last = LibraryApi.matchBookProgress(detail.collectionEntry(), detail.progressRef.recent("book", 0, true))
            const saved = last && last.resume && last.resume.book
            if (saved && saved.editionId) {
                detail.selectedEditionId = String(saved.editionId)
                detail.selectedEditionTransport = String(saved.editionTransport || "")
            }
        }

        if (detail.selectedEditionId) {
            const selected = { editionId: detail.selectedEditionId, editionTransport: detail.selectedEditionTransport }
            const path = BiblioApi.downloadedEditionPath(selected, books, torrents, detail.androidBookFormats)
            add(selected.editionTransport, selected.editionId, path)
            detail.localReadCopy = copies.find(copy => copy.id === detail.selectedEditionId
                && copy.transport === detail.selectedEditionTransport) || null
        } else if (last && last.resume && last.resume.path) {
            detail.localReadCopy = copies.find(copy => copy.path === last.resume.path) || null
        } else if (copies.length === 1) {
            detail.localReadCopy = copies[0]
        }
        detail.localReadCopies = copies
        detail.localPath = detail.localReadCopy ? detail.localReadCopy.path
            : (!detail.selectedEditionId && local && local.available ? local.path : "")
    }
    Connections {
        target: detail.booksRef
        ignoreUnknownSignals: true
        function onResolving(md5) {
            if (detail.pendingReadTransport === "books" && String(md5) === detail.pendingReadAcquisitionId) {
                detail.pendingReadState = detail.bookResolvingState(md5); detail.pendingReadReceived = 0; detail.pendingReadTotal = 0
            }
        }
        function onProgress(md5, received, total) {
            if (detail.pendingReadTransport === "books" && String(md5) === detail.pendingReadAcquisitionId) {
                detail.pendingReadState = "downloading"
                detail.pendingReadReceived = Number(received || 0); detail.pendingReadTotal = Number(total || 0)
            }
        }
        function onFinished(md5, path) {
            if (detail.explicitEditionMd5 === String(md5)) detail.explicitEditionMd5 = ""
            detail.refreshLocal()
            detail._finishRead("books", String(md5), detail.pendingReadGeneration)
        }
        function onFailed(md5, reason) {
            detail.editionFailure(md5, reason)
            detail._failRead("books", String(md5), reason)
        }
        function onRemoved(md5) {
            if (detail.explicitEditionMd5 === String(md5)) detail.explicitEditionMd5 = ""
            detail.refreshLocal()
            if (detail.pendingReadTransport === "books" && String(md5) === detail.pendingReadAcquisitionId)
                detail._failRead("books", String(md5), "edition removed")
        }
    }
    Connections {
        target: detail.bookTorrentsRef
        ignoreUnknownSignals: true
        function onResolving(hash) {
            var id = String(hash).toLowerCase()
            if (detail.pendingReadTransport === "torrent" && id === detail.pendingReadAcquisitionId) {
                detail.pendingReadState = "resolving"; detail.pendingReadReceived = 0; detail.pendingReadTotal = 0
            }
        }
        function onProgress(hash, received, total) {
            var id = String(hash).toLowerCase()
            if (detail.pendingReadTransport === "torrent" && id === detail.pendingReadAcquisitionId) {
                detail.pendingReadState = "downloading"
                detail.pendingReadReceived = Number(received || 0); detail.pendingReadTotal = Number(total || 0)
            }
        }
        function onFinished(hash, path) {
            detail.refreshLocal()
            detail._finishRead("torrent", String(hash).toLowerCase(), detail.pendingReadGeneration)
        }
        function onFailed(hash, reason) { detail._failRead("torrent", String(hash).toLowerCase(), reason) }
        function onRemoved(hash) {
            detail.refreshLocal()
            var id = String(hash).toLowerCase()
            if (detail.pendingReadTransport === "torrent" && id === detail.pendingReadAcquisitionId)
                detail._failRead("torrent", id, "edition removed")
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#101116"
        gradient: Gradient {
            GradientStop { position: 0; color: detail.sourceMode ? "#101116" : detail.seriesContext ? "#263d55" : "#45242d" }
            GradientStop { position: 0.78; color: "#101116" }
        }
    }
    SourceBanner {
        id: sourceBanner
        visible: !!detail.sourceMode
        width: parent.width
        phoneLayout: body.width < 620
        compactHeight: !phoneLayout && detail.height < 520
        height: !visible ? 0 : compactHeight ? 92 : phoneLayout ? 190 : 176
        headerOuterMargin: detail.outerLeftInset
        title: visible ? detail.bookTitle : ""
        caption: detail.sourceMode === "audio" ? qsTr("Download audiobook") : qsTr("Download book")
        backdropUrl: visible ? detail.bookCover : ""
        onClosed: detail.closeSources()
    }
    Glass {
        id: bar
        objectName: "biblioBookHeader"
        visible: !detail.sourceMode
        backdrop: detail.backdrop
        x: detail.outerLeftInset; y: 22
        width: detail.width - detail.outerLeftInset - detail.outerRightInset
        height: 64; radius: 16

        Row {
            anchors.left: parent.left; anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 22
            BackAction {
                id: biblioBackAction
                objectName: "biblioBookBack"
                // Biblio world rule: quieter size, white (ink) hover — never gold
                labelSize: 14
                idleColor: theme.inkDim
                hoverColor: theme.ink
                anchors.verticalCenter: parent.verticalCenter
                onTriggered: if (!detail.closeSources()) { detail._invalidateReadIntent(); detail.backRequested() }
            }
            Text {
                text: detail.sourceMode ? qsTr("Sources") : "Biblio"; color: theme.ink; font.family: theme.display; font.pixelSize: 20
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Row {
            objectName: "biblioBookWindowControls"
            visible: !detail.androidHost
            width: visible ? implicitWidth : 0
            anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Repeater {
                model: [ { g: "—", a: "min" }, { g: "⛶", a: "fs" }, { g: "⏻", a: "pow" } ]   // min · fullscreen · power (fullscreen rule removed 2026-07-20)
                delegate: Rectangle {
                    required property var modelData
                    width: 30; height: 30; radius: 8
                    color: sysMa.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                    Text { anchors.centerIn: parent; text: modelData.g; color: theme.inkDimmer; font.pixelSize: 14 }
                    MouseArea {
                        id: sysMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.a === "min") detail.minimizeRequested()
                            else if (modelData.a === "fs") detail.fullscreenRequested()
                            else if (modelData.a === "pow") detail.closeRequested()
                        }
                    }
                    KeyboardAction {
                        anchors.fill: parent; pointerEnabled: false; focusRadius: parent.radius
                        accessibleName: modelData.a === "min" ? "Minimize" : (modelData.a === "fs" ? "Toggle fullscreen" : "Close")
                        onTriggered: {
                            if (modelData.a === "min") detail.minimizeRequested()
                            else if (modelData.a === "fs") detail.fullscreenRequested()
                            else detail.closeRequested()
                        }
                    }
                }
            }
        }
    }

    // ── scrollable content ─────────────────────────────────────────────────
    Flickable {
        id: page
        anchors.left: parent.left; anchors.right: parent.right
        y: detail.sourceMode ? sourceBanner.height + 12 : 108
        height: Math.max(0, detail.height - y)
        contentWidth: width
        contentHeight: body.implicitHeight + 70 + Math.max(detail.contentBottomInset, titleNav.tvDockBottomInset)
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: HouseScrollBar { flick: page }

        Item {
            id: body
            objectName: "biblioBookBody"
            x: detail.outerLeftInset
            width: detail.width - detail.outerLeftInset - detail.outerRightInset
            readonly property bool shortLandscape: detail.width >= 680 && detail.height < 520 && width >= 560
            readonly property bool stacked: width < 800 && !shortLandscape
            readonly property real sourceY: Math.max(coverCol.y + coverCol.height, textCol.y + textCol.height) + 34
            implicitHeight: detail.sourceMode ? (filters.visible ? filters.height + 16 : 0)
                            + (ebookSources.visible ? ebookSources.height : audioSources.height)
                            : sourceY + owned.height
            SourceFilters {
                id: filters
                width: parent.width
                visible: !!detail.sourceMode && detail.sourceCount > 0
                options: detail.providerOptions
                selected: detail.sourceFilter
                phoneLayout: body.width < 620
                countFor: value => detail.providerCount(value)
                labelFor: value => value === "all" ? qsTr("All") : value
                onPicked: value => {
                    detail.sourceFilter = value
                    audiobookList.currentIndex = detail.filteredAudio.length ? 0 : -1
                    page.contentY = 0
                }
            }
            BiblioSeriesHeader {
                id: seriesHeader
                width: parent.width
                visible: !detail.sourceMode && !!detail.seriesContext
                height: visible ? implicitHeight : 0
                heading: detail.seriesContext?.name || ""
                author: detail.seriesContext?.volumes[0]?.author || ""
                volumes: detail.volumes
                currentId: String(detail.book.id || "")
                onChosen: volume => detail.selectVolume(volume)
            }

            // ── cover column ──
            Column {
                id: coverCol
                visible: !detail.sourceMode && !detail.seriesContext
                height: visible ? implicitHeight : 0
                y: seriesHeader.height + 16
                x: body.stacked ? (body.width - width) / 2 : 0
                width: body.shortLandscape ? body.width * 0.265 : body.stacked ? Math.min(220, body.width) : Math.min(390, body.width * 0.33)
                // the book as a physical object: soft shadow + cover + spine + page edge
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Math.min(coverCol.width * 1.38, body.stacked ? 245 : 475)
                    width: height * 2 / 3

                    Rectangle {                       // page edge (right)
                        anchors.right: parent.right; anchors.rightMargin: -5
                        y: 5; width: 7; height: parent.height - 10; radius: 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "#d3cdbe" }
                            GradientStop { position: 1; color: "#a8a294" }
                        }
                    }
                    Image {
                        id: coverImg
                        anchors.fill: parent
                        source: detail.bookCover
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true; cache: true
                        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            shadowColor: Qt.rgba(0, 0, 0, 0.7)
                            shadowBlur: 1.0
                            shadowVerticalOffset: 26
                            shadowHorizontalOffset: 0
                            autoPaddingEnabled: true
                        }
                    }
                    Rectangle {                       // base tint while the cover loads
                        anchors.fill: coverImg; z: -1; radius: 3
                        color: (detail.book && detail.book.c1) ? detail.book.c1 : "#14131a"
                    }
                    Rectangle {                       // spine (left)
                        anchors.left: parent.left; width: 11; height: parent.height; radius: 3
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.5) }
                            GradientStop { position: 0.6; color: Qt.rgba(0, 0, 0, 0.05) }
                            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.08) }
                        }
                    }
                    Image {
                        visible: !!source.toString() && detail.book.audioCover !== detail.bookCover
                        source: detail.book.audioCover || ""
                        asynchronous: true
                        width: parent.width * 0.46; height: width
                        anchors.right: parent.right; anchors.rightMargin: -18
                        anchors.bottom: parent.bottom; anchors.bottomMargin: -6
                        fillMode: Image.PreserveAspectFit
                    }
                }
            }

            // ── text column ──
            Column {
                id: textCol
                visible: !detail.sourceMode
                anchors.left: body.stacked || !coverCol.visible ? body.left : coverCol.right
                anchors.leftMargin: body.stacked || !coverCol.visible ? 0 : body.shortLandscape ? 24 : 48
                anchors.right: parent.right
                y: coverCol.y + (body.stacked ? coverCol.height + 24 : 0)
                spacing: 12
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: [detail.book.volumeNumber ? qsTr("Book %1").arg(detail.book.volumeNumber) : "",
                        detail.bookGenreLine.split(/\s*·\s*/).filter(part => part !== detail.bookDetails.author).join("   /   ")]
                        .filter(Boolean).join("   /   ").toUpperCase()
                    visible: !!text
                    color: theme.gold; font.family: theme.ui; font.pixelSize: 12
                    font.weight: Font.DemiBold; font.letterSpacing: 1.8
                }
                Text {
                    text: detail.bookTitle; textFormat: Text.PlainText
                    color: theme.ink; font.family: theme.display
                    font.pixelSize: body.shortLandscape ? 34 : body.stacked ? 48 : detail.seriesContext ? 54 : Math.min(90, body.width * 0.073)
                    width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.02
                }
                Column {
                    id: landscapeActions
                    width: parent.width
                    visible: body.shortLandscape
                }
                Text {
                    text: detail.bookDetails.author || ""; textFormat: Text.PlainText
                    visible: !!text && !detail.seriesContext
                    width: parent.width; wrapMode: Text.Wrap
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 21
                }
                KeyboardAction {
                    id: audiobookAction
                    objectName: "biblioAudiobookBridge"
                    width: Math.min(parent.width, audiobookActionText.implicitWidth + 16)
                    height: layout.targetSize(30)
                    visible: detail.hasAudiobookBridge
                    accessibleName: {
                        const bridge = detail.audiobookBridge
                        if (!bridge) return ""
                        if (bridge.recordingKey) return qsTr("Listen")
                        const narrators = AudiobookFlowData.names(bridge.narrators).join(", ")
                        return narrators ? qsTr("Also an audiobook · narrated by %1").arg(narrators)
                                         : qsTr("Also an audiobook")
                    }
                    focusRadius: 8
                    onActiveFocusChanged: if (activeFocus) detail.ensureBookItemVisible(audiobookAction)
                    onTriggered: detail.audiobookBridgeRequested(detail.audiobookBridge)
                    Text {
                        id: audiobookActionText
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: audiobookAction.accessibleName
                        textFormat: Text.PlainText
                        color: theme.gold
                        font.family: theme.ui
                        font.pixelSize: 14
                        font.underline: audiobookAction.interactionActive
                        elide: Text.ElideRight
                        Accessible.ignored: true
                    }
                }
                Text {
                    objectName: "biblioBookTagline"
                    width: Math.min(parent.width, 640)
                    text: detail.bookTagline
                    visible: !!text
                    textFormat: Text.PlainText
                    color: theme.ink
                    font.family: theme.display
                    font.italic: true
                    font.pixelSize: body.stacked ? 20 : 23
                    wrapMode: Text.Wrap
                    lineHeight: 1.15
                }
                Text {
                    objectName: "biblioBookSynopsis"
                    width: Math.min(parent.width, 640)
                    textFormat: Text.PlainText
                    text: detail.bookSynopsis
                    color: theme.inkDim; font.family: theme.display; font.pixelSize: 17
                    wrapMode: Text.WordWrap; lineHeight: 1.4
                    visible: !!text
                    property bool expanded: false
                    maximumLineCount: expanded ? 2147483647 : 4
                    elide: Text.ElideRight
                    id: synopsis
                }
                BookAction {
                    quiet: true
                    symbol: synopsis.expanded ? "up" : "down"
                    objectName: "biblioSynopsisToggle"
                    visible: synopsis.truncated || synopsis.expanded
                    text: synopsis.expanded ? qsTr("Show less") : qsTr("Read more")
                    onClicked: {
                        synopsis.expanded = !synopsis.expanded
                        if (!synopsis.expanded) Qt.callLater(() => detail.ensureBookItemVisible(synopsis))
                    }
                }
                Column {
                    id: normalActions
                    visible: !body.shortLandscape
                    width: parent.width
                }
                Row {
                    id: actions
                    parent: body.shortLandscape ? landscapeActions : normalActions
                    width: Math.min(parent.width, 660)
                    spacing: width < 400 ? 6 : 12
                    readonly property real side: Math.floor((width - 2 * spacing) * 0.263)
                    BookAction {
                        id: primaryReadKeyboard
                        objectName: "biblioPrimaryRead"
                        width: actions.side
                        symbol: "manga"
                        text: detail.primaryReadLabel()
                        enabled: detail.localPath.length > 0 || detail.pendingReadActive
                                 || detail.edLoading || detail.torLoading
                                 || detail.editions.length > 0 || detail.torrents.length > 0
                                 || (!!detail.booksRef && !detail.libgenEnabled && !!detail.book?.title)
                        onClicked: detail.readBook()
                    }
                    BookAction {
                        objectName: "biblioReadAndListen"
                        width: actions.width - 2 * (actions.side + actions.spacing)
                        featured: true
                        symbol: "narration"
                        text: qsTr("Read & Listen")
                        enabled: detail.canReadAndListen
                        onClicked: detail.readAndListen()
                    }
                    BookAction {
                        objectName: "biblioPrimaryListen"
                        width: actions.side
                        symbol: "headphones"
                        text: qsTr("Listen")
                        onClicked: detail.listen()
                    }
                }
                Column {
                    width: actions.width; spacing: 10
                    Rectangle {
                        property real fraction: detail.readingProgress()
                        visible: fraction >= 0
                        width: parent.width; height: 4; radius: 2; color: theme.edge
                        Rectangle { height: 4; radius: 2; color: theme.gold; width: parent.width * Math.min(1, Math.max(0, parent.fraction)) }
                    }
                    Text {
                        objectName: "biblioPrimaryReadStatus"
                        width: parent.width
                        text: detail.primaryReadStatus()
                        color: detail.readError.length ? "#e6a3a3" : theme.inkDim
                        font.family: theme.ui; font.pixelSize: 12
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                    }
                    Flow {
                        width: parent.width
                        spacing: 4
                        LibraryButton {
                            quiet: true
                            height: 44
                            radius: 12
                            world: "biblio"
                            entry: detail.collectionEntry()
                        }
                        CollectionsUi.AddToCollectionsButton {
                            objectName: "bookAddToCollections"
                            quiet: true
                            height: 44
                            labelText: parent.width < 355 ? qsTr("Collections") : qsTr("Add to Collections")
                            reference: CollectionsReferences.book(detail.book)
                        }
                    }
                    Grid {
                        width: parent.width
                        columns: width >= 420 ? 2 : 1
                        spacing: 12
                        BookAction {
                            id: downloadBook
                            objectName: "biblioDownloadBook"
                            width: (parent.width - (parent.columns - 1) * parent.spacing) / parent.columns
                            height: 60
                            symbol: "download"
                            text: qsTr("Download Book")
                            onClicked: detail.showSources("book")
                        }
                        BookAction {
                            id: downloadAudio
                            objectName: "biblioDownloadAudiobook"
                            width: downloadBook.width
                            height: downloadBook.height
                            symbol: "download"
                            text: qsTr("Download Audiobook")
                            onClicked: detail.showSources("audio")
                        }
                    }
                }
            }
            Column {
                id: owned
                width: Math.min(parent.width, 820)
                anchors.horizontalCenter: parent.horizontalCenter
                y: body.sourceY
                visible: !detail.sourceMode
                spacing: 10
                BiblioLocalCopies {
                    width: parent.width
                    copies: detail.vaultCopies
                    onCopyRequested: copy => detail.readVaultCopy(copy)
                }
                Text {
                    objectName: "biblioYourCopies"
                    visible: detail.localReadCopies.length > 0 || detail.localRecordings.length > 0
                    text: qsTr("Your copies")
                    color: theme.ink
                    font.family: theme.display
                    font.pixelSize: 30
                }
                Repeater {
                    model: [detail.localReadCopies, detail.localRecordings]
                    delegate: Column {
                        id: group
                        required property var modelData
                        required property int index
                        readonly property bool audio: index === 1
                        width: owned.width
                        visible: modelData.length > 0
                        spacing: 6
                        Text {
                            text: group.audio ? qsTr("Audiobooks") : qsTr("Books")
                            font.family: theme.ui
                            font.pixelSize: 14
                            color: theme.inkDim
                        }
                        Repeater {
                            model: group.visible ? group.modelData : []
                            delegate: ExtensionsActionButton {
                                id: choice
                                required property var modelData
                                required property int index
                                readonly property var copy: modelData
                                readonly property bool chosen: group.audio
                                    ? detail.selectedRecording === copy.recordingKey
                                    : detail.localReadCopy?.path === copy.path
                                readonly property string label: group.audio
                                    ? AudiobookFlowData.names(copy.narrators).join(", ") || qsTr("Recording %1").arg(index + 1)
                                    : qsTr("%1 edition").arg(copy.path.split(".").pop().toUpperCase())
                                property bool deleteArmed: false
                                readonly property string info: {
                                    if (deleteArmed) return qsTr("Tap again to delete")
                                    if (group.audio) {
                                        const number = AudiobookFlowData.names(copy.narrators).length
                                            ? qsTr("Recording %1").arg(index + 1) : ""
                                        return [copy.format, copy.language, copy.abridgement, number].filter(Boolean).join("  ·  ")
                                    }
                                    const entry = detail.progressRef?.get?.("book", copy.id)
                                    const progress = Number.isFinite(entry?.progress)
                                        ? qsTr("%1% read").arg(Math.round(entry.progress * 100)) : ""
                                    const size = copy.bytes ? (copy.bytes / 1048576).toFixed(1) + " MB" : ""
                                    return [qsTr("Copy %1").arg(index + 1), progress, size, copy.meta].filter(Boolean).join("  ·  ")
                                }
                                objectName: (group.audio ? "biblioRecording_" : "biblioEdition_") + index
                                width: group.width
                                height: 82
                                padding: 0
                                hoverEnabled: true
                                Accessible.name: label + ", " + info
                                Accessible.checkable: true
                                Accessible.checked: chosen
                                onKeyboardFocusReceived: detail.ensureBookItemVisible(choice)
                                onClicked: {
                                    if (group.audio) detail.chooseRecording(copy.recordingKey)
                                    else detail.selectDownloadedCopy(copy.transport, copy.id)
                                }
                                background: Rectangle {
                                    radius: 14
                                    color: choice.hovered ? "#20ffffff" : choice.chosen ? "#14edc462" : "#0fffffff"
                                    border.color: choice.visualFocus ? theme.gold : choice.chosen ? "#66edc462" : "#18ffffff"
                                }
                                contentItem: Item {
                                    Image {
                                        id: jacket
                                        x: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: group.audio ? 54 : 40
                                        height: group.audio ? 54 : 58
                                        source: choice.copy.art || (group.audio && detail.book.audioCover) || detail.bookCover || ""
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                    }
                                    Column {
                                        x: jacket.x + jacket.width + 14
                                        width: parent.width - x - 92
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 4
                                        Text {
                                            width: parent.width
                                            text: choice.label
                                            textFormat: Text.PlainText
                                            font.family: theme.display
                                            font.pixelSize: 19
                                            color: theme.ink
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width
                                            text: choice.info
                                            textFormat: Text.PlainText
                                            font.family: theme.ui
                                            font.pixelSize: 13
                                            color: theme.inkDim
                                            elide: Text.ElideRight
                                        }
                                    }
                                    // Same two-tap Delete as the source rows.
                                    AbstractButton {
                                        id: deleteCopy
                                        objectName: (group.audio ? "biblioDeleteRecording_" : "biblioDeleteEdition_") + choice.index
                                        anchors.right: parent.right
                                        anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 40; height: 40
                                        hoverEnabled: true
                                        focusPolicy: Qt.TabFocus
                                        Accessible.name: choice.deleteArmed ? qsTr("Tap again to delete")
                                            : qsTr("Delete %1").arg(choice.label)
                                        onClicked: {
                                            if (!choice.deleteArmed) { choice.deleteArmed = true; disarm.restart(); return }
                                            choice.deleteArmed = false
                                            if (group.audio) detail.deleteRecording(choice.copy.recordingKey)
                                            else detail.deleteSourceCopy(choice.copy.transport, choice.copy.id)
                                        }
                                        Timer { id: disarm; interval: 3000; onTriggered: choice.deleteArmed = false }
                                        background: Rectangle {
                                            radius: width / 2
                                            color: deleteCopy.hovered ? theme.glassTint : "transparent"
                                            border.color: deleteCopy.visualFocus ? theme.gold : theme.edge
                                        }
                                        contentItem: Item {
                                            MediaControlIcon {
                                                anchors.centerIn: parent
                                                width: 16; height: 16
                                                symbol: "trash"
                                                color: choice.deleteArmed ? theme.gold : deleteCopy.hovered ? theme.ink : theme.inkDim
                                            }
                                        }
                                    }
                                    CollectionsUi.CollectionIcon {
                                        anchors.right: deleteCopy.left
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: choice.chosen
                                        name: "check"
                                        strokeColor: theme.gold
                                        width: 22; height: 22
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Column {
                id: ebookSources
                objectName: "biblioEbookSources"
                visible: detail.sourceMode === "book"
                width: body.width
                anchors.horizontalCenter: parent.horizontalCenter
                y: filters.visible ? filters.height + 16 : 0
                Item {
                    width: parent.width
                    visible: !!detail.bookTorrentsRef && !detail.tankorentEnabled
                    height: 46
                    BookAction {
                        objectName: "biblioSetUpTankorent"
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        quiet: true; symbol: "search"
                        visible: !!detail.bookTorrentsRef && !detail.tankorentEnabled
                        text: qsTr("Find torrents")
                        onClicked: detail.requestSource("colosseum.well.indexers")
                    }
                }
                Item {
                    width: parent.width
                    height: bookChoices.implicitHeight
                    Column {
                        id: bookChoices
                        width: parent.width
                        EditionChoice {
                            visible: count > 1
                            width: parent.width
                            model: detail.book.searchEditions || []
                            textRole: "title"
                            currentIndex: model.findIndex(e => e.id === detail.book.id)
                            displayText: qsTr("Edition · %1").arg(currentText)
                            onActivated: index => detail.volumeRequested(Object.assign({}, detail.book, model[index]))
                        }
                    }
                }
                Text {
                    width: parent.width
                    visible: !!detail.readError
                    text: detail.readError
                    textFormat: Text.PlainText
                    color: "#e6a3a3"
                    wrapMode: Text.Wrap
                }
                Item { width: 1; height: 12; visible: bookChoices.implicitHeight > 0 || !!detail.readError }
                Glass {
                    width: parent.width
                    backdrop: detail.backdrop
                    radius: 18
                    height: ebookTable.implicitHeight
                    Column {
                        id: ebookTable
                        width: parent.width
                        SourceRow {
                            headings: true
                            bookSource: true
                            singleAction: true
                            visible: width >= 620 && detail.sourceCount > 0
                            width: parent.width
                        }
                        Item {
                            id: editionList
                            objectName: "biblioEbookResults"
                            visible: detail.includesProvider("LibGen") && (detail.editions.length > 0 || !detail.torrents.length
                                     || detail.unsupportedEditions || !detail.libgenEnabled)
                            width: parent.width
                            height: edCol.implicitHeight
                            property int currentIndex: detail.editions.length > 0 ? 0 : -1
                            focusPolicy: detail.editions.length > 0 ? Qt.TabFocus : Qt.NoFocus
                            Keys.onPressed: (event) => editionKeys.handle(event)
                            KeyboardCollectionController {
                                id: editionKeys; view: editionList; orientation: "vertical"; count: detail.editions.length
                                positionIndexFn: function(index) { var it=editionRepeater.itemAt(index); if(it) detail.ensureBookItemVisible(it) }
                                onActivated: (index) => detail.activateEditionRow(detail.editions[index])
                            }
                            Column {
                                id: edCol
                                width: parent.width
                                Item {                              // loading / empty state
                                    visible: detail.libgenEnabled && (detail.edLoading || detail.editions.length === 0)
                                    width: parent.width; height: 52
                                    Text {
                                        anchors.left: parent.left; anchors.leftMargin: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: detail.edLoading ? qsTr("Searching LibGen…")
                                            : detail.unsupportedEditions ? detail.unsupportedBookMessage() : qsTr("No editions found")
                                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                                    }
                                }
                                BookAction {
                                    quiet: true; symbol: "search"
                                    objectName: "biblioSetUpLibGen"
                                    visible: !!detail.booksRef && !detail.libgenEnabled
                                    text: qsTr("Find editions")
                                    onClicked: detail.enableLibgen()
                                }

                                Repeater {
                                    id: editionRepeater
                                    model: detail.editions
                                    delegate: Item {
                                        id: edRow
                                        objectName: "biblioEdition_" + String(modelData.md5 || index)
                                        required property var modelData
                                        required property int index
                                        width: parent.width; height: editionResult.implicitHeight
                                        // Explicit edition rows are acquisition controls; Read lives at the hero.
                                        readonly property var initialStatus: detail._status(detail.booksRef, String(modelData.md5 || ""))
                                        property string dlState: String(initialStatus.state || "none") === "none"
                                                                 ? "idle" : String(initialStatus.state || "idle")
                                        property real dlPct: Number(initialStatus.total || 0) > 0
                                                             ? Number(initialStatus.received || 0) / Number(initialStatus.total) : 0
                                        Connections {
                                            target: detail.booksRef
                                            ignoreUnknownSignals: true
                                            function onResolving(md5) { if (md5 === edRow.modelData.md5) edRow.dlState = detail.bookResolvingState(md5) }
                                            function onProgress(md5, rcv, tot) { if (md5 === edRow.modelData.md5) { edRow.dlState = "downloading"; edRow.dlPct = tot > 0 ? rcv / tot : 0 } }
                                            function onFinished(md5, path) { if (md5 === edRow.modelData.md5) { edRow.dlState = "done"; edRow.dlPct = 1 } }
                                            function onFailed(md5, why) { if (md5 === edRow.modelData.md5) edRow.dlState = "failed" }
                                            function onRemoved(md5) { if (md5 === edRow.modelData.md5) { edRow.dlState = "idle"; edRow.dlPct = 0 } }
                                        }
                                        BiblioSource {
                                            id: editionResult
                                            entry: edRow.modelData
                                            rowIndex: edRow.index
                                            list: editionList
                                            providerName: entry.source || "LibGen"
                                            formatLabel: detail.fmtLabel(entry)
                                            status: edRow.dlState
                                            progress: edRow.dlPct
                                            selectedCopy: detail.selectedEditionTransport === "books" && detail.selectedEditionId === entry.md5
                                            extra: [entry.year, entry.best ? qsTr("Best match") : ""]
                                            onChosen: detail.activateEditionRow(entry)
                                            onCancelled: { detail.booksRef?.cancelDownload(entry.md5); edRow.dlState = "idle"; edRow.dlPct = 0 }
                                            onDeleted: if (detail.deleteSourceCopy("books", entry.md5)) { edRow.dlState = "idle"; edRow.dlPct = 0 }
                                        }
                                    }
                                }
                            }
                        }
                        Item {
                            id: torrentList
                            objectName: "biblioTorrentResults"
                            visible: detail.tankorentEnabled && detail.includesProvider("Tankorent")
                                     && (detail.torrents.length > 0 || !detail.editions.length || detail.unsupportedTorrents)
                            width: parent.width
                            height: torCol.implicitHeight
                            property int currentIndex: detail.torrents.length > 0 ? 0 : -1
                            focusPolicy: detail.torrents.length > 0 ? Qt.TabFocus : Qt.NoFocus
                            Keys.onPressed: (event) => torrentKeys.handle(event)
                            KeyboardCollectionController {
                                id: torrentKeys; view: torrentList; orientation: "vertical"
                                count: detail.torExpanded ? detail.torrents.length : Math.min(detail.torCap, detail.torrents.length)
                                positionIndexFn: function(index) { var it=torrentRepeater.itemAt(index); if(it) detail.ensureBookItemVisible(it) }
                                onActivated: (index) => detail.activateTorrentRow(detail.torrents[index])
                            }
                            Column {
                                id: torCol
                                width: parent.width
                                Item {                                   // loading / empty state
                                    visible: detail.torLoading || detail.torrents.length === 0
                                    width: parent.width; height: 52
                                    Text {
                                        anchors.left: parent.left; anchors.leftMargin: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: detail.torLoading ? qsTr("Searching Tankorent…")
                                            : detail.unsupportedTorrents ? detail.unsupportedBookMessage() : qsTr("No Tankorent sources found")
                                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                                    }
                                }
                                Repeater {
                                    id: torrentRepeater
                                    // collapsed to the top torCap matches; "See more" reveals the rest
                                    model: detail.torExpanded ? detail.torrents : detail.torrents.slice(0, detail.torCap)
                                    delegate: Item {
                                        id: torRow
                                        required property var modelData
                                        required property int index
                                        width: parent.width; height: torrentResult.implicitHeight
                                        readonly property var initialStatus: detail._status(
                                            detail.bookTorrentsRef, String(modelData.infoHash || "").toLowerCase())
                                        property string dlState: String(initialStatus.state || "none") === "none"
                                                                 ? "idle" : String(initialStatus.state || "idle")
                                        property real dlPct: Number(initialStatus.total || 0) > 0
                                                             ? Number(initialStatus.received || 0) / Number(initialStatus.total) : 0
                                        Connections {
                                            target: detail.bookTorrentsRef
                                            ignoreUnknownSignals: true
                                            function onResolving(h) { if (h === torRow.modelData.infoHash) torRow.dlState = "resolving" }
                                            function onProgress(h, rcv, tot) { if (h === torRow.modelData.infoHash) { torRow.dlState = "downloading"; torRow.dlPct = tot > 0 ? rcv / tot : 0 } }
                                            function onFinished(h, path) { if (h === torRow.modelData.infoHash) { torRow.dlState = "done"; torRow.dlPct = 1 } }
                                            function onFailed(h, why) { if (h === torRow.modelData.infoHash) { torRow.dlState = why === "cancelled by user" ? "idle" : "failed"; if (torRow.dlState === "idle") torRow.dlPct = 0 } }
                                            function onRemoved(h) { if (h === torRow.modelData.infoHash) { torRow.dlState = "idle"; torRow.dlPct = 0 } }
                                        }
                                        BiblioSource {
                                            id: torrentResult
                                            entry: torRow.modelData
                                            rowIndex: torRow.index
                                            list: torrentList
                                            providerName: "Tankorent"
                                            status: torRow.dlState
                                            progress: torRow.dlPct
                                            selectedCopy: detail.selectedEditionTransport === "torrent" && detail.selectedEditionId === entry.infoHash
                                            extra: [entry.pack ? qsTr("Collection") : "", rowIndex === 0 ? qsTr("Best match") : ""]
                                            onChosen: detail.activateTorrentRow(entry)
                                            onCancelled: { detail.bookTorrentsRef?.cancelDownload(entry.infoHash); torRow.dlState = "idle"; torRow.dlPct = 0 }
                                            onDeleted: if (detail.deleteSourceCopy("torrent", entry.infoHash)) { torRow.dlState = "idle"; torRow.dlPct = 0 }
                                        }
                                    }
                                }
                                Item {                                   // See more / See less — only when capped
                                    visible: detail.torrents.length > detail.torCap
                                    width: parent.width; height: 46
                                    Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: Qt.rgba(1,1,1,0.06) }
                                    Text {
                                        anchors.centerIn: parent
                                        text: detail.torExpanded ? "See less"
                                              : ("See " + (detail.torrents.length - detail.torCap) + " more")
                                        color: seeMoreMa.containsMouse ? theme.gold : theme.inkDim
                                        font.family: theme.ui; font.pixelSize: 12; font.weight: Font.DemiBold; font.letterSpacing: 0.6
                                    }
                                    MouseArea { id: seeMoreMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: detail.torExpanded = !detail.torExpanded }
                                    KeyboardAction {
                                        anchors.fill: parent; pointerEnabled: false; accessibleName: detail.torExpanded ? "See less torrents" : "See more torrents"
                                        onTriggered: detail.torExpanded = !detail.torExpanded
                                    }
                                }
                            }
                        }
                    }
                }

            }
            Column {
                id: audioSources
                objectName: "biblioAudioSources"
                width: ebookSources.width
                visible: detail.sourceMode === "audio"
                anchors.horizontalCenter: parent.horizontalCenter
                y: filters.visible ? filters.height + 16 : 0
                Item {
                    width: parent.width
                    height: audioChoices.implicitHeight
                    Column {
                        id: audioChoices
                        width: parent.width
                        EditionChoice {
                            recording: true
                            visible: count > 1
                            width: parent.width
                            model: detail.book.searchRecordings || []
                            textRole: "title"
                            currentIndex: model.findIndex(r => r.workId === detail.book.audiobookWorkId)
                            displayText: qsTr("Edition · %1").arg(currentText)
                            onActivated: index => {
                                const row = model[index]
                                const selected = Object.assign({}, detail.book, {audiobookWorkId: row.workId, audioCover: row.cover})
                                if (String(selected.id).startsWith("audio:")) {
                                    selected.id = "audio:" + row.workId
                                    selected.cover = row.cover
                                }
                                detail.volumeRequested(selected)
                            }
                        }
                    }
                }
                Item { width: 1; height: 12; visible: audioChoices.implicitHeight > 0 }
                SourceExtensionPrompt {
                    width: parent.width
                    visible: !detail.tankorentEnabled && !detail.audiobookBayEnabled
                    namePrefix: "audiobookSource"
                    message: qsTr("Enable Tankorent to find audiobook downloads.")
                    androidHost: detail.androidHost
                    phoneLayout: detail.androidHost && detail.width < 840
                    actionLabel: qsTr("Find audiobook downloads")
                    onOpenExtensionsRequested: {
                        if (!detail.requestSource("colosseum.well.indexers", detail.startAudiobookLookup))
                            detail.openExtensionsRequested()
                    }
                }
                Glass {
                    id: audiobookList
                    objectName: "biblioAudioResults"
                    visible: detail.audioLocal || detail.tankorentEnabled || detail.audiobookBayEnabled
                    backdrop: detail.backdrop
                    width: parent.width; radius: 18
                    height: abCol.implicitHeight
                    property int currentIndex: detail.filteredAudio.length > 0 ? 0 : -1
                    focusPolicy: detail.filteredAudio.length > 0 ? Qt.TabFocus : Qt.NoFocus
                    Keys.onPressed: (event) => audiobookKeys.handle(event)
                    KeyboardCollectionController {
                        id: audiobookKeys; view: audiobookList; orientation: "vertical"; count: detail.filteredAudio.length
                        positionIndexFn: function(index) { var it=audiobookRepeater.itemAt(index); if(it) detail.ensureBookItemVisible(it) }
                        onActivated: (index) => detail.activateAudiobookRow(detail.filteredAudio[index])
                    }
                    Column {
                        id: abCol
                        width: parent.width
                        SourceRow {
                            headings: true
                            bookSource: true
                            singleAction: true
                            liveColumn: !!detail.audioStreamsRef
                            visible: width >= 620 && detail.filteredAudio.length > 0
                            width: parent.width
                        }
                        // The download is per-TITLE (one paired audiobook / pairKey), but the panel
                        // lists several release candidates. Track WHICH row the user picked so only
                        // that row shows progress/✓ — the others stay "↓" (they're alternatives).
                        property string abState: "idle"
                        property string failure: ""
                        property string abActiveSlug: ""     // the row being downloaded
                        property real abPct: 0
                        property bool abSeeking: false
                        function belongsHere(key) {
                            return !!key && (key === detail.pairKey || key === detail.selectedRecording
                                || (!!detail.pairKey && key.startsWith(detail.pairKey + "#src:")))
                        }
                        Connections {
                            target: detail.audiobooksRef
                            function onResolving(key) { if (abCol.belongsHere(key)) abCol.syncStatus(key) }
                            function onProgress(key, rcv, tot) { if (abCol.belongsHere(key)) { abCol.abState = "downloading"; abCol.abSeeking = false; abCol.abPct = tot > 0 ? rcv / tot : 0 } }
                            function onFinished(key, path) {
                                if (abCol.belongsHere(key)) detail.loadAudiobookSources()
                            }
                            function onFailed(key, why) {
                                if (!abCol.belongsHere(key)) return
                                abCol.failure = why || qsTr("Download failed")
                                abCol.abState = "failed"
                            }
                            function onRemoved(key) {
                                if (!abCol.belongsHere(key)) return
                                detail.loadAudiobookSources()
                            }
                        }
                        // REHYDRATE on page (re)entry: the download runs in C++ and survives leaving
                        // this page, but abState/abPct are page-local and reset — without this seed a
                        // running download read as "stopped" (the 2026-07-18 report). Which ROW was
                        // picked (abActiveSlug) is unrecoverable by design; the banner below carries
                        // slug-less background progress instead.
                        function syncStatus(key) {
                            var identity = key || detail.pairKey
                            var st = detail.audiobooksRef && identity
                                ? detail.audiobooksRef.statusOf(identity) : null
                            abCol.abState = st && st.state && st.state !== "none" ? st.state : "idle"
                            abCol.abPct = st && st.total > 0 ? st.received / st.total : 0
                            abCol.abSeeking = !!st?.seeking
                        }
                        Component.onCompleted: syncStatus()
                        Item {                              // background download banner (rehydrated state)
                            visible: abCol.abActiveSlug === ""
                                     && detail.audiobookBusy(abCol.abState)
                            width: parent.width; height: visible ? 40 : 0
                            Text {
                                anchors.left: parent.left; anchors.leftMargin: 18; anchors.verticalCenter: parent.verticalCenter
                                text: abCol.abState === "stopping" ? "Stopping audiobook download…"
                                    : abCol.abState === "finishing" ? "Finishing audiobook download…"
                                    : abCol.abState === "queued" ? "Audiobook download queued"
                                    : abCol.abSeeking ? qsTr("Downloading in the background — looking for seeders…")
                                    : abCol.abState === "resolving" ? "Downloading in the background — resolving…"
                                    : ("Downloading in the background — " + Math.round(abCol.abPct * 100) + "%")
                                color: theme.gold; font.family: theme.ui; font.pixelSize: 13
                            }
                        }
                        Item {
                            id: lookupStatus
                            readonly property bool localOnly: detail.audioLocal && !detail.audiobookBayEnabled
                            visible: detail.includesProvider("AudioBookBay") && (localOnly || (detail.audiobookBayEnabled &&
                                (detail.abLookupUnavailable || (!detail.audioResults.length && !detail.audioTorToken))))
                            width: parent.width; height: 52
                            Text {
                                objectName: "biblioAudiobookStatus"
                                anchors.left: parent.left; anchors.leftMargin: 18
                                anchors.right: legacyAudiobookAction.visible ? legacyAudiobookAction.left : parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: lookupStatus.localOnly ? qsTr("Downloaded")
                                    : detail.abLoading ? qsTr("Searching AudioBookBay…")
                                    : detail.abLookupUnavailable ? (detail.abRows.length ? qsTr("Some editions unavailable") : qsTr("AudioBookBay unavailable"))
                                    : qsTr("No matching AudioBookBay editions")
                                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                                wrapMode: Text.WordWrap
                            }
                            BookAction {
                                quiet: true; symbol: lookupStatus.localOnly ? "headphones" : "reset"
                                id: legacyAudiobookAction
                                objectName: "biblioAudiobookStatusAction"
                                anchors.right: parent.right; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                visible: lookupStatus.localOnly ? !!detail.audioSessionRef
                                    : detail.abLookupUnavailable
                                text: lookupStatus.localOnly ? qsTr("Listen")
                                    : qsTr("Retry")
                                onClicked: {
                                    if (lookupStatus.localOnly) detail.listen()
                                    else detail.startAudiobookLookup()
                                }
                            }
                        }
                        Item {
                            visible: detail.tankorentEnabled && detail.includesProvider("Tankorent")
                                     && (!!detail.audioTorError || (!detail.audioResults.length && !detail.abLoading))
                            width: parent.width; height: Math.max(52, audioStatus.implicitHeight + 16)
                            Text {
                                id: audioStatus
                                objectName: "biblioTankorentStatus"
                                anchors.left: parent.left; anchors.leftMargin: 18
                                anchors.right: audioRetry.left; anchors.verticalCenter: parent.verticalCenter
                                wrapMode: Text.Wrap
                                text: detail.audioTorToken ? qsTr("Searching Tankorent…")
                                    : detail.audioTorError ? detail.audioTorError
                                    : !detail.book?.author ? qsTr("An author is needed to match audiobooks")
                                    : qsTr("No matching Tankorent editions")
                                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13
                            }
                            BookAction {
                                id: audioRetry
                                anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                visible: !!detail.audioTorError
                                quiet: true; symbol: "reset"; text: qsTr("Retry")
                                onClicked: { detail.audioTorKey = ""; detail.loadAudiobookSources() }
                            }
                        }
                        Repeater {
                            id: audiobookRepeater
                            model: detail.filteredAudio
                            delegate: Item {
                                id: abRow
                                required property var modelData
                                required property int index
                                width: parent.width; height: audioResult.implicitHeight
                                // this row reflects the download state ONLY if it's the active pick
                                readonly property string rowState: detail.localRecordings.some(copy =>
                                    copy.recordingKey === detail.pairKey + "#src:" + modelData.infoHash) ? "done"
                                    : (modelData.slug === abCol.abActiveSlug) ? abCol.abState : "idle"
                                BiblioSource {
                                    id: audioResult
                                    entry: abRow.modelData
                                    list: audiobookList
                                    rowIndex: abRow.index
                                    providerName: entry.request ? "Tankorent" : "AudioBookBay"
                                    formatLabel: String(entry.format || "Audio").toUpperCase().slice(0, 6)
                                    status: abRow.rowState
                                    progress: abCol.abPct
                                    seeking: detail.audiobookBusy(status) && abCol.abSeeking
                                    compatibilityWarning: status === "failed" ? abCol.failure : ""
                                    extra: [entry.narrators?.length ? qsTr("Narrated by %1").arg(entry.narrators.join(", ")) : "",
                                            entry.abridgement, entry.request?.selectFromPack ? qsTr("Collection · check for this book") : ""]
                                    liveColumn: !!detail.audioStreamsRef
                                    liveAvailable: status !== "done" && detail.canListenLive(entry)
                                    liveFirst: Number(entry.seeders ?? 1) > 0
                                    liveLabel: qsTr("Listen without downloading")
                                    onLiveRequested: detail.audiobookListenRequested(detail.audiobookRequest(entry))
                                    onChosen: detail.activateAudiobookRow(entry)
                                    onCancelled: detail.cancelAudiobookSource()
                                    onDeleted: detail.deleteAudiobookSource(entry)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Read-originated source choice. This is dependency UI inside the SAME foreground
    // consumption intent, not a separate acquisition command. Only tracked sources appear here.
    Rectangle {
        id: readChoiceShade
        anchors.fill: parent; z: 80
        visible: detail.readChoiceOpen
        color: Qt.rgba(0, 0, 0, 0.72)
        MouseArea { anchors.fill: parent }   // swallow the book page while the choice is active

        Glass {
            id: readChoiceCard
            anchors.centerIn: parent
            width: Math.min(620, detail.width - theme.margin * 2)
            height: Math.min(detail.height - 120, readChoiceCol.implicitHeight + 48)
            radius: 18
            backdrop: detail.backdrop

            FocusScope {
                id: readChoiceFocus; anchors.fill: parent; z: 5
                Keys.onPressed: (event) => {
                    var n=detail.readChoiceRows.length
                    if (event.key === Qt.Key_Escape) { detail.cancelReadChoice(); event.accepted=true; return }
                    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { event.accepted=true; return }
                    if (!n) return
                    if (event.key === Qt.Key_Up) detail.readChoiceIndex=(detail.readChoiceIndex+n-1)%n
                    else if (event.key === Qt.Key_Down) detail.readChoiceIndex=(detail.readChoiceIndex+1)%n
                    else if (event.key === Qt.Key_Home) detail.readChoiceIndex=0
                    else if (event.key === Qt.Key_End) detail.readChoiceIndex=n-1
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        detail.chooseReadSource(detail.readChoiceRows[detail.readChoiceIndex]); event.accepted=true; return
                    } else return
                    event.accepted=true
                }
            }
            Column {
                id: readChoiceCol
                x: 24; y: 24
                width: parent.width - 48
                spacing: 14
                Text {
                    text: "Choose an edition"
                    color: theme.ink; font.family: theme.display; font.pixelSize: 28
                }
                Text {
                    width: parent.width
                    text: "Read will continue into Reader2 when this exact edition is ready."
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }
                Repeater {
                    id: readChoiceRepeater
                    model: detail.readChoiceRows
                    delegate: Rectangle {
                        id: readChoiceRow
                        required property var modelData
                        required property int index
                        width: readChoiceCol.width; height: 58; radius: 10
                        color: readChoiceFocus.activeFocus && detail.readChoiceIndex === index
                            ? Qt.rgba(0.94,0.77,0.29,0.11)
                            : (readChoiceMa.containsMouse ? Qt.rgba(1,1,1,0.08) : Qt.rgba(1,1,1,0.035))
                        border.width: readChoiceFocus.activeFocus && detail.readChoiceIndex === index ? 2 : 1
                        border.color: readChoiceFocus.activeFocus && detail.readChoiceIndex === index ? theme.gold : theme.edge
                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 16
                            anchors.right: readChoiceVerb.left; anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter; spacing: 3
                            Text { width: parent.width; text: modelData.label || "Edition"
                                color: theme.ink; font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                                elide: Text.ElideRight }
                            Text { width: parent.width; text: modelData.meta || ""
                                textFormat: Text.AutoText; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12
                                elide: Text.ElideRight }
                        }
                        Text { id: readChoiceVerb; anchors.right: parent.right; anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter; text: "Read"
                            color: theme.gold; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold }
                        MouseArea { id: readChoiceMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor; onClicked: detail.chooseReadSource(modelData) }
                    }
                }
                Rectangle {
                    width: readChoiceCol.width; height: 42; radius: 10; color: "transparent"
                    border.width: 1; border.color: theme.edge
                    Text { anchors.centerIn: parent; text: "Cancel"; color: theme.inkDim
                        font.family: theme.ui; font.pixelSize: 13 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: detail.cancelReadChoice() }
                }
            }
        }
    }

    ScrollGlide { id: biblioBookGlide; flick: page }
    KeyboardScrollController { id: biblioBookScrollKeys; flick: page; glide: biblioBookGlide }
}
