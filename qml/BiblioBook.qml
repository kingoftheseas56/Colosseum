// BiblioBook: the one page for a title, its ebook and its audiobook together. Owner: A2.
// Hosted by Main.qml (bookLayer) for books and by AudiobookFlow for audiobook routes. `book` is an
// Apple object from BiblioApi.fullBook, or a catalogue audiobook whose id starts with "audio:".
//
// Read, Read Along and Listen take your own copy first, then the last stream, then the best
// release found. Otherwise the Sources page opens on the missing half.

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
    readonly property var seriesContext: {
        if (book.seriesContext) return book.seriesContext
        // An ebook learns its series from the matching audiobook work.
        if (!audiobookBridge?.workId || !audiobookCatalog?.work) return null
        audiobookCatalog.revision
        const series = audiobookCatalog.work(audiobookBridge.workId)?.series?.[0]
        return series?.id ? {id: series.id, name: series.name, number: series.numberText || "", volumes: []} : null
    }
    readonly property string bookNumber: {
        const number = String(book.volumeNumber || seriesContext?.number || "")
        if (!number) return ""
        const last = Math.max(0, ...volumes.map(v => Number(v.volumeNumber)).filter(Number.isInteger))
        return last >= Number(number) && last > 1 ? qsTr("Book %1 of %2").arg(number).arg(last) : qsTr("Book %1").arg(number)
    }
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
        signal deleted()
        width: parent.width
        cancelAvailable: status === "downloading" || status === "queued" || status === "resolving"
        deleteAvailable: status === "done"
        onDeleteRequested: deleted()
        bookSource: true
        singleAction: true
        stackedMetadata: width < 620
        copyAvailable: false
        keyboardSelected: list.activeFocus && list.currentIndex === rowIndex
        activationEnabled: !detail.audiobookBusy(status)
        primaryObjectName: "biblioSourceDownload_" + providerName + "_" + rowIndex
        readonly property bool downloads: detail.sourceMode === "audio" || !!detail.bookStreamsRef
        primaryIcon: status === "failed" ? "reset" : status === "done" || !downloads
            ? (detail.sourceMode === "audio" ? "play" : "read") : "arrowDown"
        primaryLabel: status === "done" ? (detail.sourceMode === "audio" ? qsTr("Listen") : qsTr("Read"))
                                        : note || (downloads ? qsTr("Download") : qsTr("Read"))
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
    // An ebook: Read opens it, the arrow beside it downloads it to keep.
    component BookSource: BiblioSource {
        required property string editionId
        required property string transport
        required property bool supported
        required property string dlState
        required property real dlPct
        signal cancelled()
        readonly property bool opening: detail.pendingReadLive && detail.pendingReadAcquisitionId === editionId.toLowerCase()
        status: opening ? detail.pendingReadState : dlState
        progress: !opening ? dlPct : detail.pendingReadTotal > 0 ? detail.pendingReadReceived / detail.pendingReadTotal : 0
        onCancelRequested: if (opening) detail._invalidateReadIntent(); else cancelled()
        liveColumn: !!detail.bookStreamsRef
        liveAvailable: liveColumn && supported && !!editionId && !opening && status !== "done"
        liveFirst: Number(entry.seeders ?? 1) > 0
        liveIcon: "read"
        liveLabel: qsTr("Read without downloading")
        onLiveRequested: detail.readSource(transport, editionId, entry)
    }
    property real bookScroll: 0
    property var localRecordings: []
    Settings { id: preferredBooks; category: "biblioPreferredBooks" }
    property alias preferenceLocation: preferredBooks.location

    function showSources(mode) {
        if (readAlongPending) _invalidateReadIntent()
        if (!sourceMode) bookScroll = page.contentY
        switchSources(mode)
        sourceBanner.back.forceActiveFocus(Qt.TabFocusReason)
    }
    function switchSources(mode) {
        sourceMode = mode
        page.cancelFlick()
        page.contentY = 0
        if (mode === "audio") loadAudiobookSources()
    }
    function closeSources() {
        if (!sourceMode) return false
        sourceMode = ""
        page.cancelFlick()
        page.contentY = bookScroll
        sourcesButton.forceActiveFocus(Qt.BacktabFocusReason)
        return true
    }
    readonly property bool sourcesEmpty: !readError && sourceMode === "book"
        ? !sourceCount && !edLoading && !torLoading && libgenEnabled && !unsupportedEditions && !unsupportedTorrents
        : sourceMode === "audio" && !sourceCount && !audioSearching && !audioLocal && !abLookupUnavailable
          && !audioTorError && (tankorentEnabled || audiobookBayEnabled)
    function searchAgain() {
        if (sourceMode === "book") { loadLibgenEditions(); loadTorrents(); return }
        abLookupKey = ""
        audioTorKey = ""
        loadAudiobookSources()
    }

    // The two halves of the title. Nothing counts as missing while it is still being looked for.
    property var audioCopies: []          // audiobooks in the Vault
    signal audioCopyRequested(var copy)
    property var failedStreams: ({})
    readonly property var streamRecording: {
        if (!audioStreamsRef?.recordingsForWork) return null
        audioStreamsRef.revision
        const saved = audioStreamsRef.recordingsForWork(pairKey).find(row => !failedStreams[row.recordingKey])
        if (!saved?.infoHash) return saved || null
        // Keep the recording and its chapters, but use current tracker addresses on reconnect.
        const current = audioResults.find(row => row.infoHash === saved.infoHash && canListenLive(row))
        const trackers = current?.request?.trackers || current?.trackers
        if (!trackers?.length) return saved
        const all = Array.from(trackers).concat(Array.from(saved.trackers || []))
        return Object.assign({}, saved, { trackers: Array.from(new Set(all)).slice(0, 24) })
    }
    readonly property bool audioSearching: abLoading || !!audioTorToken
    readonly property bool bookMissing: !!book.title && !localPath && !localReadCopies.length && !pendingReadActive
        && !edLoading && !torLoading && !editions.length && !torrents.length && (libgenEnabled || !booksRef)
    readonly property bool audioMissing: !!book.title && !selectedRecording && !localRecordings.length && !audioCopies.length && !streamRecording
        && !audioSearching && !audioResults.length && (tankorentEnabled || audiobookBayEnabled)

    readonly property bool audioEntry: String(book.id || "").startsWith("audio:")
    readonly property string sleeveCover: book.audioCover || (audioEntry ? book.cover : "") || audiobookBridge?.coverUrl || ""
    readonly property string jacketCover: audioEntry ? appleDetails?.cover || "" : bookCover
    readonly property bool sleeveOnly: (audioEntry || !!sleeveCover) && (!jacketCover || jacketCover === sleeveCover)
    readonly property string narratorLine: {
        const own = localRecordings.find(row => row.recordingKey === selectedRecording)
        const names = AudiobookFlowData.names(own?.narrators?.length ? own.narrators
            : audioEntry && book.narrators?.length ? book.narrators
            : audiobookBridge?.narrators?.length ? audiobookBridge.narrators : book.narrators).join(" & ")
        if (!names) return ""
        const length = AudiobookFlowData.runtimeText(audiobookBridge?.runtimeMin)
        return length ? qsTr("Narrated by %1, %2").arg(names).arg(length) : qsTr("Narrated by %1").arg(names)
    }
    property var authorPeople: []         // catalogue authors whose other audiobooks can be opened
    signal authorRequested(string personId, string name)

    // A title can be saved as a book or as an audiobook; either one shows as saved.
    readonly property string audiobookSaveId: audiobookBridge?.workId || book.audiobookWorkId
        ? "audiobook:" + (audiobookBridge?.workId || book.audiobookWorkId) : ""
    readonly property bool savesAudiobook: audioEntry && !!audiobookSaveId
    function libraryEntry() {
        if (!savesAudiobook) return collectionEntry()
        return { id: audiobookSaveId, type: "audiobook", title: book.title || "", cover: sleeveCover,
                 payload: { kind: "audiobook", workId: audiobookSaveId.slice(10),
                            recordingId: audiobookBridge?.recordingId || "", author: book.author || "", cover: sleeveCover } }
    }

    property bool audioIntent: false      // Listen was pressed while the search still runs
    property string alongKey: ""          // the recording that the next Read opens with, or "race" to find one
    readonly property bool readAlongPending: !!pairer.book || (!!alongKey && pendingReadActive)
    function clearAudioIntent() {
        detail._invalidateReadIntent()
        detail.audioIntent = false
        detail.readError = ""
        if (detail.audioLocal && !detail.audiobooksRef?.isDownloaded(detail.audioRecordingKey)) detail.loadAudiobookSources()
    }
    function listen() {
        detail.clearAudioIntent()
        const own = detail.selectedRecording || detail.localRecordings[0]?.recordingKey
        if (own) {
            detail.openRecording(own)
        } else if (detail.audioCopies.some(copy => copy.available)) {
            detail.audioCopyRequested(detail.audioCopies.find(copy => copy.available))
        } else if (detail.streamRecording) {
            detail.audiobookListenRequested(detail.streamRecording)
        } else {
            detail.audioIntent = true
            detail.findAudio()
        }
    }
    // A narrator picked by hand is the one. Otherwise the book comes first, and the recordings race on it.
    function readAlong() {
        if (detail.readAlongPending) return
        detail.clearAudioIntent()
        if (detail.audioRecordingKey) detail.readBook(detail.audioRecordingKey)
        else if (detail.pairCandidates().length || detail.audioSearching) {
            pairer.copies = []
            pairer.silent = {}
            detail.readBook("race")
            Qt.callLater(detail.describeAudio)
        }
        else detail.pickAudio()
    }
    // No recording follows this copy of the book. Another may be another translation, or the whole text.
    // A copy of your own stays.
    function tryAnotherCopy() {
        if (localPath || selectedVaultFileId || !bookStreamsRef || pairer.copies.length >= 3) return false
        const copy = otherCopy(pairer.copies)
        if (!copy) return false
        const gen = _beginReadIntent()
        alongKey = "race"
        return _openByItself(copy, gen)
    }
    function otherCopy(tried) {
        const row = editions.find(row => row.exact && /^(en|$)/i.test(row.language || "") && /^epub$/i.test(row.format) && !tried.includes(row.md5.toLowerCase()))
        if (row) return withRivals(_candidate("books", row.md5, "", "", row), tried)
        const tor = rivalTorrent("epub", tried)
        return tor ? _candidate("torrent", tor.infoHash.toLowerCase(), "", "", tor) : null
    }
    // A LibGen copy is fetched together with two more of the same kind and the best shared torrent; the first
    // whole one opens. Small copies are usually whole first.
    function withRivals(copy, tried, includeTorrent = true) {
        const row = copy.payload, kind = String(row.format || "").toLowerCase()
        const others = editions.filter(ed => ed.exact && ed.md5 !== row.md5 && ed.sizeBytes > 100 * 1024 && ed.format === kind
                && ed.language === row.language && !tried.includes(ed.md5.toLowerCase()))
            .sort((a, b) => a.sizeBytes - b.sizeBytes).slice(0, 2).map(ed => ({ id: ed.md5.toLowerCase(), format: ed.format }))
        const tor = includeTorrent && rivalTorrent(kind, tried)
        copy.rivals = tor ? others.concat({ id: tor.infoHash.toLowerCase(), format: "", trackers: tor.trackers || [] }) : others
        return copy
    }
    function clearlyThis(name) {
        return BiblioApi.isThisBook(name, "", book.title, book.author) && !BiblioApi.isOtherText(name, book.title)
            && !BiblioApi.isTranslation(name, book.title, book.author)
    }
    function rivalTorrent(kind, tried) {
        // Multi-format listings can be labelled EBOOK even when the title names
        // an EPUB. The native picker still requires an actual EPUB in the manifest.
        const matches = row => String(row.format || "").toLowerCase() === kind
            || (alongKey && kind === "epub" && /^ebook$/i.test(row.format) && /\bepub\b/i.test(row.title))
        return tankorentEnabled && torrents.filter(row => !row.pack && row.seeders > 0 && /^[0-9a-f]{40}$/i.test(row.infoHash)
                && matches(row) && !tried.includes(row.infoHash.toLowerCase())
                && clearlyThis(row.title))
            .sort((a, b) => b.seeders - a.seeders)[0] || null
    }
    // A clearly identified EPUB can start as soon as either catalogue answers.
    // The slower catalogue can still contribute to the same transfer.
    function _earlyEpub(transport, tried) {
        if (transport === "books") {
            const edition = bestEdition()
            return booksRef && edition?.md5 && /^epub$/i.test(edition.format)
                ? withRivals(_candidate("books", edition.md5, "", "", edition), tried, false) : null
        }
        const row = rivalTorrent("epub", tried)
        return bookTorrentsRef && row ? _candidate("torrent", row.infoHash.toLowerCase(), "", "", row) : null
    }
    function _bookRequest(candidate) {
        return { id: candidate.id, format: candidate.payload?.format || "", trackers: candidate.payload?.trackers || [] }
    }
    // A copy that nobody picked by hand. If it calls itself a guide to the book, or a shortened version, the
    // other copies come first. It is kept: when there is no better one, it opens after all. A translation never does.
    property bool openingByItself: false
    property var doubted: []
    function _openByItself(candidate, gen) {
        openingByItself = true
        return _targetReadCandidate(candidate, gen)
    }
    function _setAside(transport, id, path, named, language) {
        const foreign = BiblioApi.isForeign(language) || BiblioApi.isTranslation(named, book.title, book.author)
        if (!openingByItself || (!foreign && !BiblioApi.isOtherText(named, book.title))) return false
        const kept = doubted.concat({ transport: transport, id: id, path: path, foreign: foreign })
        const next = kept.length < 3 ? otherCopy(kept.map(copy => copy.id).concat(pairer.copies)) : null
        if (!next || !_openByItself(next, _beginReadIntent())) { doubted = kept; _openDoubted("") }
        else doubted = kept
        return true
    }
    // No better copy came: the first that is at least in English.
    function _openDoubted(reason) {
        const copy = doubted.find(copy => !copy.foreign)
        if (copy) openStreamed(copy)
        else _pickSource(doubted.length ? qsTr("Only translations of this book were found. Pick the copy you want.") : reason)
    }
    function pickAudio() {
        detail.showSources("audio")
        detail.startAudiobookLookup()
    }
    function pairCandidates() {
        const own = localRecordings.map(row => ({ key: row.recordingKey, files: audiobooksRef.localFiles(row.recordingKey) }))
            .filter(row => row.files.length)
        const live = (streamRecording ? [streamRecording] : []).concat(namedAudio().map(audiobookRequest))
            .map(request => ({ key: request.recordingKey, request: request }))
        const seen = {}
        return own.concat(live).filter(row => !seen[row.key] && (seen[row.key] = true))
    }
    property var narrationRef: typeof ReadAlong !== "undefined" ? ReadAlong : null
    readonly property AutoPair autoPair: AutoPair {
        id: pairer
        narration: detail.narrationRef
        property var opening: ({})        // the book: { path, metadata }
        property var copies: []           // of the book, by edition, that were tried
        streams: detail.audioStreamsRef
        isOther: name => BiblioApi.isOtherText(name, detail.book.title)
        searching: detail.audioSearching
        recordings: book ? detail.pairCandidates() : []
        onPaired: recording => {
            if (recording.request && !detail.audioStreamsRef.remember(recording.request)) {
                stop()
                detail.pickAudio()
                detail.readError = qsTr("Couldn’t open this audiobook. Pick another source.")
                return
            }
            detail.requestReading(opening.path, opening.metadata, recording.key)
        }
        onFailed: (heard, other) => {
            const none = !detail.audioResults.length
            if (heard && detail.tryAnotherCopy()) return
            stop()
            detail.pickAudio()
            if (heard) detail.readError = qsTr("None of these audiobooks follows this book. Pick the one you want.")
            else if (other) detail.readError = qsTr("These audiobooks are shortened or dramatised. Pick the one you want.")
            else if (!none) detail.readError = qsTr("Nobody is sharing these audiobooks right now. Pick another one.")
        }
    }
    function openRecording(key) {
        // The selected local narrator can differ from the catalogue default.
        const bridge = Object.assign({}, audiobookBridge || {}, { recordingKey: key, pairKey: pairKey })
        if (audiobookBridge?.recordingKey !== key)
            bridge.recordingId = localRecordings.find(row => row.recordingKey === key)?.recordingId || ""
        audiobookBridgeRequested(bridge)
    }
    readonly property var shortened: row => /^(abridged|dramat)/i.test(row.abridgement || "")
        || BiblioApi.isOtherText(row.title + " | " + (audioNotes[row.infoHash] || ""), book.title)
    // What uploaders wrote about their torrents. Only a hint, so it is asked for when Read Along has more
    // recordings than it hears at once. "Summary" is the usual heading above the story there.
    property var sitesRef: typeof TankorentSites !== "undefined" ? TankorentSites : null
    property var audioNotes: ({})        // infoHash → text; "" once asked
    function describeAudio() {
        if (!sitesRef || (alongKey !== "race" && !pairer.book)) return
        const rows = namedAudio()
        if (rows.length <= pairer.atOnce) return
        for (const row of rows.slice(0, 6)) {
            const hash = row.infoHash
            if (!row.detailsUrl || !row.request?.sourceRef || audioNotes[hash] !== undefined) continue
            audioNotes[hash] = ""
            sitesRef.resolve(row.request.sourceRef.split(":")[0], row.detailsUrl, facts => {
                if (detail && facts?.description)
                    detail.audioNotes = Object.assign({}, detail.audioNotes, { [hash]: facts.description.replace(/summary/gi, "") })
            })
        }
    }
    // Only a release that clearly is this title starts by itself. Whole recordings come first.
    function namedAudio() {
        const rows = audioResults.filter(row => canListenLive(row) && row.seeders !== 0
            && (!row.language || /^en/i.test(row.language)) && !failedStreams[audiobookRequest(row).recordingKey]
            && (row.request || BiblioApi.isThisRecording(row, book.title, book.author))
            && !BiblioApi.isTranslation(row.title, book.title, book.author))
        return rows.filter(row => !shortened(row)).concat(rows.filter(shortened))
    }
    function bestAudio() {
        const row = namedAudio().find(row => !row.request?.unsure)      // only Read Along checks what is said
        return !row || (audioSearching && shortened(row)) ? null : row
    }
    function findAudio() {
        if (!audioIntent) return
        const row = bestAudio()
        if (!row && audioSearching) return
        audioIntent = false
        if (row) audiobookListenRequested(audiobookRequest(row))
        else pickAudio()
    }
    onAudioResultsChanged: {
        if (audioIntent) Qt.callLater(findAudio)
        Qt.callLater(describeAudio)
    }
    onAudioSearchingChanged: if (audioIntent) Qt.callLater(findAudio)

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
    property var bookStreamsRef: typeof BookStreams !== "undefined" ? BookStreams : null   // opens a book without keeping it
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
    property string pendingReadTransport: ""     // "lookup" | "books" | "torrent"
    property string pendingReadAcquisitionId: "" // md5 or infoHash
    property string pendingReadBookIdentity: ""  // pairKey at the instant Read was asserted
    property string pendingReadState: ""
    property bool pendingReadLive: false         // coming from bookStreamsRef, not a download
    property var pendingReadRivals: []           // other copies fetched beside it; one of them may be the one that opens
    property string pendingReadCatalogue: ""
    property real pendingReadReceived: 0
    property real pendingReadTotal: 0
    property string readError: ""
    property string explicitEditionMd5: ""
    property string explicitEditionBookIdentity: ""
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
        property bool missing: false      // shaded, but still pressable
        property color quietInk: theme.gold
        readonly property bool gold: featured && enabled
        readonly property color ink: gold ? "#201905" : missing ? hovered ? theme.inkDim : theme.inkDimmer
            : !enabled ? theme.inkDim : quiet ? quietInk : hovered ? theme.gold : theme.ink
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
                : action.quiet ? "transparent" : action.featured ? "#12edc462" : action.missing ? "#09ffffff" : "#15ffffff"
            border.width: action.visualFocus ? 2 : action.quiet || action.gold ? 0 : 1
            border.color: action.visualFocus ? (action.gold ? theme.ink : theme.gold)
                        : action.featured ? "#55f0c44a" : action.missing ? "#17ffffff" : "#30ffffff"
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
        titlePrimary: detail.sourceMode ? sourceBanner.back : readAction
        titleSections: detail.sourceMode ? [sourceBanner, tools, noSources, ebookSources, audioSources]
                                         : [bar, textCol, owned, seriesHeader]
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
        if (audioEntry && pin.title && pin.author) {
            // The catalogue only has the square audiobook cover; the book itself lends its jacket.
            const wanted = BiblioApi.pairKey(pin.title, pin.author)
            cancelAppleLookup = BiblioApi.search(pin.title + " " + pin.author, function(rows) {
                const match = (rows || []).find(row => BiblioApi.pairKey(row.title, row.author) === wanted)
                if (detail.book === pin && match)
                    detail.appleDetails = Object.assign({}, pin, { cover: match.cover || "",
                        synopsis: pin.synopsis || match.synopsis || "", genreLine: match.genreLine || "" })
            }) || null
            return
        }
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
        const retired = detail.book?.editionTransport === "html"
        detail.selectedEditionId = retired ? "" : String(detail.book?.editionId || "")
        detail.selectedEditionTransport = retired ? "" : String(detail.book?.editionTransport || "")
        detail.loadPinnedAppleDetails()
        detail.cancelVaultCatalogueRequest()
        detail.vaultCatalogueMetadata = null
        Qt.callLater(detail.refreshVaultCatalogueMetadata)
        detail.explicitEditionMd5 = ""
        detail.explicitEditionBookIdentity = ""
        detail._invalidateReadIntent()
        detail.audioIntent = false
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
        detail._stopLiveRead()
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
        const title = detail.book.title, author = detail.book.author
        detail.abRequest = Releases.bookCatalogue(title, author, row => BiblioApi.isThisRecording(row, title, author), function(rows, failed, complete) {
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
        }, typeof TankorentSites !== "undefined" ? TankorentSites : null)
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
        return BiblioApi.libgenFormatTier(row.format) > 0
    }
    function supportsTorrent(row) {
        // Unknown labels require the manifest; only the native picker can admit a file.
        const format = String(row.format || "").toLowerCase()
        return row.pack || BiblioApi.libgenFormatTier(format) > 0 || format === "ebook" || !format
    }
    // Read Along needs an EPUB. A torrent that names no format may still hold one.
    function fits(name) { return !detail.alongKey || !name || /(epub|ebook)$/i.test(name) }
    function unsupportedBookMessage() { return qsTr("Colosseum reads EPUB and PDF books.") }
    // Only an edition that clearly is this book opens by itself.
    function bestEdition() {
        const best = detail.editions.find(row => row.best && detail.supportsEdition(row) && detail.fits(row.format))
        if (detail.alongKey && !best?.md5)
            return detail.editions.find(row => row.exact && row.md5 && /^epub$/i.test(row.format)
                && !BiblioApi.isForeign(row.language)) || null
        return best || null
    }
    function bestTorrent() {
        const usable = detail.torrents.filter(row => detail.supportsTorrent(row) && detail.fits(row.format))
        // A collection's own files are matched by title when it opens.
        return usable.find(row => detail.clearlyThis(row.title))
            || usable.find(row => row.pack) || null
    }
    function collectionEntry() {
        return { "id": detail.pairKey, "type": "book",
                 "title": detail.book.title || "", "cover": detail.book.cover || "",
                 "payload": ({ "book": detail.book }) }
    }
    function collectBook() {
        if (!detail.collectionRef?.add) return
        const twin = detail.savesAudiobook ? detail.pairKey : detail.audiobookSaveId
        if (twin && detail.collectionRef.has && detail.collectionRef.has("biblio", twin)) return
        detail.collectionRef.add("biblio", detail.libraryEntry())
    }
    function _bookIdentity() { return String(detail.pairKey || "") }
    function readingProgress() {
        const streamed = detail.bookStreamsRef && !detail.localPath.length ? detail.selectedEditionId : ""
        if (!detail.progressRef || !detail.progressRef.get || !(detail.localPath || streamed)) return -1
        const copy = detail.localReadCopy
        const rec = detail.progressRef.get("book", copy ? copy.id : streamed || detail._progressIdentity()) || ({})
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
        if (!detail.alongKey && (detail.pendingReadTransport === "books" || detail.pendingReadTransport === "torrent"))
            return detail.pendingReadLive ? "Opening…" : "Read when ready"
        var p = detail.readingProgress()
        return p > 0 && p < 1 ? "Continue" : "Read"
    }
    function primaryReadStatus() {
        if (detail.readError.length) return detail.readError
        if (detail.audioIntent || (pairer.book && !pairer.count)) return qsTr("Finding an audiobook…")
        if (pairer.book) return pairer.count === 1 ? qsTr("Matching the narration to the book…")
            : qsTr("Trying %1 audiobooks…").arg(pairer.count)
        if (detail.alongKey && detail.pendingReadTransport === "lookup") return qsTr("Finding an EPUB…")
        if (detail.pendingReadTransport === "lookup") return qsTr("Finding a readable edition…")
        if (detail.pendingReadTransport === "books" || detail.pendingReadTransport === "torrent") {
            if (detail.pendingReadLive && detail.alongKey === "race" && pairer.copies.length)
                return qsTr("No audiobook fits this copy of the book. Trying another copy…")
            if (detail.alongKey && detail.pendingReadLive)
                return detail.pendingReadTotal > 0 ? qsTr("Downloading the EPUB… %1%")
                    .arg(Math.min(100, Math.round(detail.pendingReadReceived / detail.pendingReadTotal * 100)))
                    : qsTr("Getting the EPUB…")
            if (detail.pendingReadLive)
                return detail.pendingReadTotal > 0 ? qsTr("Opening your book… %1%")
                    .arg(Math.round(detail.pendingReadReceived / detail.pendingReadTotal * 100)) : qsTr("Opening your book…")
            if (detail.pendingReadState === "resolving") return qsTr("Preparing your book…")
            if (detail.pendingReadState === "queued") return qsTr("Queued. Your book opens when it is ready.")
            if (detail.pendingReadTotal > 0)
                return qsTr("Your book opens when it is ready. %1%")
                    .arg(Math.round(detail.pendingReadReceived / detail.pendingReadTotal * 100))
            return qsTr("Your book opens when it is ready.")
        }
        const parts = []
        const ownAudio = !!detail.selectedRecording || detail.localRecordings.length > 0 || detail.audioCopies.some(copy => copy.available)
        const progress = detail.readingProgress()
        if (progress > 0 && progress < 1) parts.push(qsTr("%1% read.").arg(Math.round(progress * 100)))
        if (detail.localPath && ownAudio) return parts.concat(qsTr("Book and audiobook on this device.")).join(" ")
        if (detail.localPath || detail.localReadCopies.length) parts.push(qsTr("Book on this device."))
        if (ownAudio) parts.push(qsTr("Audiobook on this device."))
        // Where a stream comes from is on the Sources page (Hemanth 2026-12-25).
        if (parts.length || detail.bestEdition() || detail.bestTorrent() || detail.audioResults.length) return parts.join(" ")
        return detail.edLoading || detail.torLoading || detail.audioSearching ? qsTr("Looking for sources…")
            : qsTr("No sources found yet.")
    }
    function _stopLiveRead() {
        if (detail.pendingReadLive) detail.bookStreamsRef?.cancel(detail.pendingReadAcquisitionId)
        detail.pendingReadLive = false
        detail.pendingReadCatalogue = ""
        if (pairer.book) pairer.stop()
    }
    function _clearReadIntent() {
        detail._stopLiveRead()
        detail.pendingReadTransport = ""
        detail.pendingReadAcquisitionId = ""
        detail.pendingReadBookIdentity = ""
        detail.pendingReadState = ""
        detail.pendingReadReceived = 0
        detail.pendingReadTotal = 0
        detail.alongKey = ""
    }
    function _invalidateReadIntent() {
        detail.pendingReadGeneration += 1
        detail._clearReadIntent()
    }
    function _beginReadIntent() {
        detail._stopLiveRead()
        detail.pendingReadGeneration += 1
        detail.pendingReadBookIdentity = detail._bookIdentity()
        detail.pendingReadTransport = "lookup"
        detail.pendingReadAcquisitionId = ""
        detail.pendingReadState = "finding"
        detail.pendingReadReceived = 0
        detail.pendingReadTotal = 0
        detail.readError = ""
        detail.openingByItself = false
        detail.doubted = []
        detail.pendingReadRivals = []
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
                if (!md5.length || !detail.supportsEdition(ed) || !detail.fits(ed.format)) continue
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
                if (!hash.length || !detail.supportsTorrent(tor) || !detail.fits(tor.format)) continue
                var ts = detail._status(torrents, hash)
                if (detail._inFlight(String(ts.state || "")))
                    out.push(detail._candidate("torrent", hash, tor.format || "EBOOK",
                                               tor.title || "Torrent", tor))
            }
        }
        return out
    }
    // Nothing can open by itself: the Sources page takes over.
    function _pickSource(message) {
        detail._invalidateReadIntent()
        detail.showSources("book")
        detail.readError = message
        return false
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
        const title = detail.book.title || ""
        const epubOnly = !!detail.alongKey
        const here = !!detail.bookStreamsRef?.localBook(id, title, epubOnly)      // opened before: no source is needed
        if (!here && transport === "books" && stateName !== "done" && !detail._inFlight(stateName)
                && !detail.libgenEnabled) {
            detail._invalidateReadIntent()
            detail.readError = qsTr("LibGen is off. Turn it on in Tankorent.")
            return false
        }
        if (!here && transport === "torrent" && stateName !== "done" && !detail._inFlight(stateName)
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
        if (stateName === "done") return detail._finishRead(transport, id, gen)
        if (!here && detail._inFlight(stateName)) return true
        if (detail.bookStreamsRef) {
            detail.pendingReadLive = true
            detail.pendingReadState = "resolving"
            const first = detail._bookRequest(candidate)
            first.id = id
            detail.pendingReadCatalogue = here ? "" : candidate.awaiting || ""
            detail.pendingReadRivals = (candidate.rivals || []).map(copy => copy.id)
            if (candidate.rivals?.length || detail.pendingReadCatalogue)
                detail.bookStreamsRef.race([first].concat(candidate.rivals || []), title, detail.book.author || "",
                                            epubOnly, !!detail.pendingReadCatalogue)
            else detail.bookStreamsRef.open(id, first.format, title, detail.book.author || "", first.trackers, epubOnly)
            return true
        }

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
    function _finishRead(transport, id, gen) {
        if (!detail._readIntentCurrent(gen)
                || detail.pendingReadTransport !== transport
                || detail.pendingReadAcquisitionId !== String(id)) return false
        var service = transport === "books" ? detail.booksRef : detail.bookTorrentsRef
        var state = detail._status(service, id)
        if (String(state.state || "") !== "done") return false
        var path = transport === "books" ? service.localBook(id) : service.localFile(id)
        if (!path) return false
        if (!BiblioApi.readableDownloadedPath(path)) {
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
        if (!detail._readIntentCurrent(gen)) return false
        if (detail.pendingReadLive && detail.pendingReadCatalogue) {
            if (detail.edLoading || detail.torLoading) return true
            const id = detail.pendingReadAcquisitionId
            const other = detail._earlyEpub(detail.pendingReadCatalogue, [id].concat(detail.pendingReadRivals))
            const copies = other ? [detail._bookRequest(other)].concat(other.rivals || []) : []
            detail.pendingReadCatalogue = ""
            detail.pendingReadRivals = detail.pendingReadRivals.concat(copies.map(copy => copy.id))
            detail.bookStreamsRef.finishLookup(id, copies)
            return true
        }
        if (detail.pendingReadTransport !== "lookup") return false
        const vault = detail.vaultCopyToRead()
        if (vault) {
            detail.readVaultCopy(vault)
            return true
        }
        detail.refreshLocal()
        if (detail.localReadCopy && detail.fits(detail.localPath)) {
            detail.openDownloadedCopy(detail.localReadCopy)
            return true
        }

        const other = detail.localReadCopies.find(copy => detail.fits(copy.path))
        if (other) {
            detail.openDownloadedCopy(other)
            return true
        }
        var active = detail._activeReadCandidates()
        if (active.length) return detail._targetReadCandidate(active[0], gen)

        // Ordinary Read waits for both inventories so it can adopt an existing
        // transfer. Read Along can accept a late rival in its EPUB race.
        if (detail.edLoading || detail.torLoading) {
            if (detail.alongKey && detail.bookStreamsRef?.finishLookup && detail.edLoading !== detail.torLoading) {
                const early = detail._earlyEpub(detail.edLoading ? "torrent" : "books", [])
                if (early) {
                    early.awaiting = detail.edLoading ? "books" : "torrent"
                    return detail._openByItself(early, gen)
                }
            }
            detail.pendingReadState = "finding"
            return true
        }
        var best = detail.bestEdition()
        if (best && best.md5 && detail.booksRef)
            return detail._openByItself(
                detail.withRivals(detail._candidate("books", best.md5, detail.fmtLabel(best), detail.edMeta(best), best), []), gen)

        // A page-only edition cannot be opened here, so the reader picks another.
        if (best) return detail._pickSource(qsTr("The best edition is only available outside Colosseum. Pick another one."))

        // LibGen has no clear edition. BookTorrentRanker already ranked the torrents.
        var tor = detail.bestTorrent()
        if (detail.bookTorrentsRef && tor) {
            return detail._openByItself(
                detail._candidate("torrent", String(tor.infoHash || "").toLowerCase(),
                                  tor.format || "EBOOK", tor.title || "Torrent", tor), gen)
        }
        const readable = detail.editions.some(row => detail.supportsEdition(row)) || detail.torrents.some(row => detail.supportsTorrent(row))
        if (!readable && (detail.editions.length || detail.torrents.length || detail.unsupportedEditions || detail.unsupportedTorrents))
            return detail._pickSource(detail.unsupportedBookMessage())
        const along = detail.alongKey
        if (along && (detail.editions.length || detail.torrents.length || detail.localReadCopies.length))
            return detail._pickSource(detail.editions.concat(detail.torrents).some(row => detail.fits(row.format))
                ? qsTr("None of these is clearly this book. Pick the one you want.")
                : qsTr("Read Along needs an EPUB, and none was found."))
        if (detail.editions.length || detail.torrents.length)
            return detail._pickSource(qsTr("None of these is clearly this book. Pick the one you want."))
        if (!detail.libgenEnabled && detail.booksRef) {
            detail._invalidateReadIntent()
            if (detail.enableLibgen(() => detail.readBook(along))) return true
        }
        return detail._pickSource("")
    }
    function requestReading(path, metadata, along) {
        if (along && !/\.epub$/i.test(path)) {
            detail._pickSource(qsTr("Read Along needs an EPUB. Pick another edition."))
            return
        }
        if (along === "race") {
            pairer.opening = { path: path, metadata: metadata }
            pairer.copies = pairer.copies.concat(String(metadata.editionId || "").toLowerCase())
            pairer.start(path)
            return
        }
        if (along) {
            detail.readAlongRequested(Object.assign({}, metadata, { path: path,
                audiobookWorkId: detail.audiobookBridge?.workId || detail.book.audiobookWorkId || "" }), along)
            return
        }
        // An explicit Read must override even a remembered Read Along session.
        const saved = progressRef?.get?.("book", metadata.editionId || metadata.id || path)?.resume
        const resume = { path: path, readOnly: true }
        if (saved?.readOnly && saved.path === path && saved.readingCfi)
            resume.readingCfi = saved.readingCfi
        detail.readRequested(path, Object.assign({}, metadata, { resume: resume }))
    }
    function readBook(along) {
        if (detail.pendingReadLive && detail.alongKey === (along || "")) return      // already opening
        detail.explicitEditionMd5 = ""
        detail.audioIntent = false
        detail.alongKey = along || ""
        const vault = detail.vaultCopyToRead()
        if (vault) {
            detail.readVaultCopy(vault)
            return
        }
        if (detail.selectedVaultFileId && !detail.preferredVaultCopy?.available) {
            detail._invalidateReadIntent()
            detail.readError = qsTr("This copy is unavailable. Choose another source or reconnect its drive.")
            return
        }
        const chosen = detail.selectedEditionId      // refreshing forgets an edition that is gone
        const transport = detail.selectedEditionTransport
        detail.refreshLocal()
        if (detail.localReadCopy && detail.fits(detail.localPath)) {
            detail.openDownloadedCopy(detail.localReadCopy)
            return
        }
        var gen = detail._beginReadIntent()
        const edition = chosen || (detail.bookStreamsRef ? detail.selectedEditionId : "")
        const format = detail.editionFormat(edition)
        if (edition && !detail.localReadCopy && detail.fits(format)) {
            const from = chosen ? transport : detail.selectedEditionTransport
            if (detail.bookStreamsRef && (format || from === "torrent"))      // the edition read last is still the one to read
                detail._targetReadCandidate(detail._candidate(from, edition, "", "", {
                    format: format, trackers: detail.torrents.find(row => row.infoHash === edition)?.trackers || []
                }), gen)
            else detail._pickSource(qsTr("This edition is unavailable. Reconnect its drive or choose another edition."))
            return
        }
        detail._resolvePendingLookup(gen)
    }

    function editionFormat(id) {
        if (!id) return ""
        const row = detail.editions.find(edition => edition.md5 === id)
        const read = detail.progressRef?.get?.("book", id)?.resume?.path
        return String(row?.format || String(read || "").split(".").pop() || "").toLowerCase()
    }
    function vaultCopyToRead() {
        if (detail.selectedEditionId) return null
        const usable = copy => copy && copy.available && detail.fits(copy.path)
        if (usable(detail.preferredVaultCopy)) return detail.preferredVaultCopy
        return detail.alongKey ? detail.vaultCopies.find(usable) || null : null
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
        const along = detail.alongKey
        detail._invalidateReadIntent()
        detail.readError = ""
        detail.requestReading(confirmed.path, Object.assign({}, detail.book, { id: confirmed.id }), along)
    }
    // These only download. A source row then follows its own download with followRead().
    // Each download keeps its own edition. Deleting a copy is a separate Downloads action.
    function downloadEdition(ed) {
        if (!ed) return
        if (!detail.supportsEdition(ed)) {
            detail.explicitEditionMd5 = ""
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
            detail.explicitEditionMd5 = ""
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
        if (!detail.bookStreamsRef) detail.followRead("torrent", String(row.infoHash || "").toLowerCase())
    }
    // Read on a source row, beside its download arrow.
    function readSource(transport, id, row) {
        detail.audioIntent = false
        detail.alongKey = detail.readError = ""
        detail._targetReadCandidate(detail._candidate(transport, id, "", "", row), detail._beginReadIntent())
    }
    // Read on a source row: the book opens as soon as its download is ready.
    function followRead(transport, id) {
        const service = transport === "books" ? detail.booksRef : detail.bookTorrentsRef
        if (detail._inFlight(String(detail._status(service, id).state || "")))
            detail._targetReadCandidate(detail._candidate(transport, id), detail._beginReadIntent())
    }
    function activateEditionRow(row) {
        if (!row) return
        var st=detail._status(detail.booksRef,String(row.md5||""))
        if (String(st.state || "") === "done") {
            detail.openSourceCopy("books", row.md5)
            return
        }
        if (!detail._inFlight(String(st.state || ""))) detail.downloadEdition(row)
        if (!detail.bookStreamsRef) detail.followRead("books", String(row.md5 || ""))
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
    // Selecting a release plays it. Only the download arrow may start a transfer to the library.
    function playAudiobookRow(row) {
        if (!row?.infoHash || !audioResults.some(item => item.infoHash === row.infoHash)) return
        clearAudioIntent()
        const key = pairKey + "#src:" + row.infoHash
        if (localRecordings.some(copy => copy.recordingKey === key)) {
            chooseRecording(key)
            openRecording(key)
        } else if (canListenLive(row)) {
            audiobookListenRequested(audiobookRequest(row))
        } else {
            readError = row.request?.selectFromPack || row.request?.bundle
                ? qsTr("This collection can’t be streamed. Choose a single audiobook.")
                : qsTr("This audiobook can’t be streamed. Choose another source.")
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
        detail.collectBook()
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
        detail.openEdition(copy.transport, copy.id, copy.path)
    }
    function openStreamed(copy) {
        detail.selectedEditionId = copy.id
        detail.selectedEditionTransport = copy.transport
        detail.openEdition(copy.transport, copy.id, copy.path)
    }
    function openEdition(transport, id, path) {
        const along = detail.alongKey
        detail.pendingReadLive = false        // it has arrived
        detail._invalidateReadIntent()
        detail.readError = ""
        detail.requestReading(path, Object.assign({}, detail.book, {
            editionId: id, editionTransport: transport
        }), along)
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
            if (!id || !BiblioApi.readableDownloadedPath(path)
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
            if (saved && saved.editionId && saved.editionTransport !== "html") {
                detail.selectedEditionId = String(saved.editionId)
                detail.selectedEditionTransport = String(saved.editionTransport || "")
            }
        }

        if (detail.selectedEditionId) {
            const selected = { editionId: detail.selectedEditionId, editionTransport: detail.selectedEditionTransport }
            const path = BiblioApi.downloadedEditionPath(selected, books, torrents)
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
        target: detail.pendingReadLive ? detail.bookStreamsRef : null
        ignoreUnknownSignals: true
        function onProgress(edition, received, total) {
            if (edition !== detail.pendingReadAcquisitionId) return
            detail.pendingReadState = "downloading"
            detail.pendingReadReceived = received
            detail.pendingReadTotal = total
        }
        function onFinished(edition, path, named, language) {
            const rival = detail.pendingReadRivals.includes(edition)
            if ((edition !== detail.pendingReadAcquisitionId && !rival) || !detail._readIntentCurrent(detail.pendingReadGeneration)) return
            const transport = rival ? (edition.length === 40 ? "torrent" : "books") : detail.pendingReadTransport
            if (!detail._setAside(transport, edition, path, named, language))
                detail.openStreamed({ transport: transport, id: edition, path: path })
        }
        function onFailed(edition, reason) {
            if (edition !== detail.pendingReadAcquisitionId) return
            detail.pendingReadLive = false
            detail._openDoubted(reason)
        }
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

    Rectangle { anchors.fill: parent; color: "#101116" }
    Image {                                             // the cover, scaled down to its one colour
        anchors.fill: parent
        visible: !detail.sourceMode && status === Image.Ready
        source: detail.jacketCover || detail.sleeveCover
        sourceSize: Qt.size(1, 1)
        fillMode: Image.Stretch
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#73101116" }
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
        caption: detail.bookDetails.author || ""
        backdropUrl: !visible ? "" : detail.sourceMode === "audio" && detail.sleeveCover || detail.bookCover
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
            readonly property real leadBottom: Math.max(coverCol.y + coverCol.height, textCol.y + textCol.height)
            implicitHeight: detail.sourceMode ? tools.height + 22
                              + (noSources.visible ? noSources.height + 54 : ebookSources.visible ? ebookSources.height : audioSources.height)
                            : below.height > 0 ? below.y + below.height : leadBottom + 24

            // ── sources page: which half, and which provider ──
            Item {
                id: tools
                readonly property bool wide: width >= 760
                visible: !!detail.sourceMode
                width: parent.width
                height: 50 + (!wide && filters.visible ? filters.height + 12 : 0)
                Rectangle {
                    width: Math.min(330, parent.width); height: 50; radius: 17
                    color: "#12ffffff"; border.color: theme.edge
                    Row {
                        anchors.fill: parent; anchors.margins: 4
                        Repeater {
                            model: [ { mode: "book", text: qsTr("Book"), icon: "manga" },
                                     { mode: "audio", text: qsTr("Audiobook"), icon: "headphones" } ]
                            delegate: BookAction {
                                required property var modelData
                                objectName: "biblioSources_" + modelData.mode
                                width: (Math.min(330, tools.width) - 8) / 2; height: 42
                                quiet: true
                                quietInk: theme.inkDim
                                featured: detail.sourceMode === modelData.mode
                                symbol: modelData.icon
                                text: modelData.text
                                Accessible.checkable: true
                                Accessible.checked: featured
                                onClicked: if (!featured) detail.switchSources(modelData.mode)
                            }
                        }
                    }
                }
                SourceFilters {
                    id: filters
                    x: tools.wide ? parent.width - childrenRect.width : 0
                    y: tools.wide ? 6 : 62
                    width: tools.wide ? parent.width - 350 : parent.width
                    visible: !!detail.sourceMode && detail.sourceCount > 0
                    outlined: true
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
            }
            Column {
                id: noSources
                objectName: "biblioNoSources"
                visible: detail.sourcesEmpty
                width: parent.width
                y: tools.height + 54
                spacing: 10
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: detail.sourceMode === "book" ? qsTr("No ebook found") : qsTr("No audiobook found")
                    color: theme.inkDim; font.family: theme.display; font.pixelSize: 20
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: detail.sourceMode === "book" ? qsTr("Searched LibGen and Tankorent.")
                                                       : qsTr("Searched AudioBookBay and Tankorent.")
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 14
                }
                BookAction {
                    objectName: "biblioSearchAgain"
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 180
                    symbol: "reset"
                    text: qsTr("Search again")
                    onClicked: detail.searchAgain()
                }
            }

            // ── the book, with its audiobook leaning on it ──
            Item {
                id: coverCol
                visible: !detail.sourceMode
                y: 16
                x: body.stacked ? (body.width - width) / 2 : 0
                width: body.shortLandscape ? body.width * 0.265 : body.stacked ? Math.min(225, body.width)
                     : Math.min(body.width * 0.34, Math.max(300, Math.min(560, page.height * 2 / 3)) * 372 / 408)
                height: detail.sleeveOnly ? width : width * 408 / 372
                readonly property string lift: listenAction.lifted ? "listen" : readAction.lifted ? "read"
                                             : alongAction.lifted ? "both" : ""
                Item {
                    id: jacket
                    visible: !detail.sleeveOnly
                    x: body.stacked && !detail.sleeveCover ? (parent.width - width) / 2 : 0
                    y: coverCol.lift === "read" ? -8 : coverCol.lift === "both" ? -6 : 0
                    height: parent.height; width: height * 2 / 3
                    Behavior on y { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }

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
                        source: detail.jacketCover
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
                    Rectangle {
                        anchors.fill: parent; color: "#000000"
                        opacity: coverCol.lift === "listen" ? 0.45 : 0
                        Behavior on opacity { NumberAnimation { duration: 300 } }
                    }
                }
                RoundedPosterImage {
                    objectName: "biblioAudiobookSleeve"
                    visible: !!detail.sleeveCover || detail.sleeveOnly
                    readonly property bool alone: detail.sleeveOnly
                    readonly property real step: alone ? 0 : coverCol.lift === "listen" ? -14 : coverCol.lift === "both" ? -8
                                               : coverCol.lift === "read" ? 8 : 0
                    width: alone ? parent.width : parent.height / 2; height: width
                    x: parent.width - width + step
                    y: alone ? 0 : parent.height - height + 6 + step
                    scale: coverCol.lift === "listen" && !alone ? 1.06 : 1
                    radius: 6
                    sources: detail.sleeveCover ? [detail.sleeveCover] : []
                    placeholderTitle: detail.bookTitle
                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                    layer.effect: MultiEffect {
                        shadowEnabled: true
                        shadowColor: Qt.rgba(0, 0, 0, 0.6)
                        shadowBlur: 1.0
                        shadowVerticalOffset: 18
                        autoPaddingEnabled: true
                    }
                    Behavior on x { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    Behavior on y { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                    Rectangle {
                        anchors.fill: parent; radius: 6; color: "#000000"
                        opacity: coverCol.lift === "read" && !parent.alone ? 0.45 : 0
                        Behavior on opacity { NumberAnimation { duration: 300 } }
                    }
                }
            }

            // ── text column ──
            Column {
                id: textCol
                visible: !detail.sourceMode
                anchors.left: body.stacked ? body.left : coverCol.right
                anchors.leftMargin: body.stacked ? 0 : body.shortLandscape ? 24 : 52
                anchors.right: parent.right
                y: coverCol.y + (body.stacked ? coverCol.height + 24 : 0)
                spacing: 12
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: detail.bookNumber || detail.bookGenreLine.split(/\s*·\s*/)
                        .filter(part => part && part !== detail.bookDetails.author).join(", ")
                    visible: !!text
                    color: theme.gold; font.family: theme.ui; font.pixelSize: 14
                    font.weight: Font.DemiBold
                }
                Text {
                    text: detail.bookTitle; textFormat: Text.PlainText
                    color: theme.ink; font.family: theme.display
                    font.pixelSize: body.shortLandscape ? 34 : body.stacked ? 42 : 50
                    width: Math.min(parent.width, 720); wrapMode: Text.Wrap; lineHeight: 1.04
                }
                Column {
                    id: landscapeActions
                    width: parent.width
                    visible: body.shortLandscape
                }
                Text {
                    id: authorLine
                    objectName: "biblioBookAuthor"
                    readonly property var linked: detail.authorPeople.filter(person => person.id)
                    textFormat: linked.length ? Text.RichText : Text.PlainText
                    text: linked.length ? AudiobookFlowData.authorMarkup(detail.authorPeople, String(theme.ink))
                                        : detail.bookDetails.author || ""
                    visible: !!text
                    width: parent.width; wrapMode: Text.Wrap
                    color: theme.ink; font.family: theme.ui; font.pixelSize: 21
                    onLinkActivated: link => {
                        const person = linked.find(entry => encodeURIComponent(entry.id) === link)
                        if (person) detail.authorRequested(person.id, person.name)
                    }
                    HoverHandler { cursorShape: authorLine.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                }
                Text {
                    objectName: "biblioNarrator"
                    text: detail.narratorLine; textFormat: Text.PlainText
                    visible: !!text
                    width: parent.width; wrapMode: Text.Wrap
                    color: theme.inkDim; font.family: theme.ui; font.pixelSize: 15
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
                    readonly property real side: Math.floor((width - 2 * spacing) / 3.8)
                    readonly property string best: detail.bookMissing === detail.audioMissing ? "both"
                                                 : detail.bookMissing ? "listen" : "read"
                    BookAction {
                        id: readAction
                        objectName: "biblioPrimaryRead"
                        readonly property bool lifted: !missing && (hovered || visualFocus)
                        width: actions.side
                        symbol: "manga"
                        text: detail.primaryReadLabel()
                        featured: actions.best === "read"
                        missing: detail.bookMissing
                        enabled: !!detail.book.title
                        onClicked: detail.readBook()
                    }
                    BookAction {
                        id: alongAction
                        objectName: "biblioReadAlong"
                        readonly property bool lifted: !missing && (hovered || visualFocus)
                        width: actions.width - 2 * (actions.side + actions.spacing)
                        featured: actions.best === "both" && !missing
                        missing: !detail.readAlongPending && (detail.bookMissing || detail.audioMissing)
                        symbol: "narration"
                        text: detail.readAlongPending ? qsTr("Cancel") : qsTr("Read Along")
                        enabled: !!detail.book.title
                        onClicked: {
                            if (detail.readAlongPending) detail._invalidateReadIntent()
                            else if (!missing) detail.readAlong()
                            else detail.showSources(detail.bookMissing ? "book" : "audio")
                        }
                    }
                    BookAction {
                        id: listenAction
                        objectName: "biblioPrimaryListen"
                        readonly property bool lifted: !missing && (hovered || visualFocus)
                        width: actions.side
                        symbol: "headphones"
                        text: qsTr("Listen")
                        featured: actions.best === "listen"
                        missing: detail.audioMissing
                        enabled: !!detail.book.title
                        onClicked: detail.listen()
                    }
                }
                Column {
                    width: actions.width; spacing: 10
                    Rectangle {
                        objectName: "biblioBookProgress"
                        property real fraction: detail.readAlongPending
                            ? (detail.pendingReadTotal > 0 ? detail.pendingReadReceived / detail.pendingReadTotal : -1)
                            : detail.readingProgress()
                        visible: fraction >= 0
                        width: parent.width; height: 4; radius: 2; color: theme.edge
                        Rectangle { height: 4; radius: 2; color: theme.gold; width: parent.width * Math.min(1, Math.max(0, parent.fraction)) }
                    }
                    Text {
                        objectName: "biblioPrimaryReadStatus"
                        width: parent.width
                        text: detail.primaryReadStatus()
                        color: detail.readError.length ? "#e6a3a3" : theme.inkDim
                        font.family: theme.ui; font.pixelSize: 13
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                    }
                    Flow {
                        id: quietActions
                        width: parent.width
                        spacing: 4
                        readonly property real cell: width >= 480 ? Math.floor((width - 8) / 3) : 0
                        LibraryButton {
                            quiet: true
                            width: quietActions.cell || implicitWidth
                            implicitWidth: 118
                            height: 44
                            radius: 12
                            world: "biblio"
                            entry: detail.libraryEntry()
                            twinId: detail.savesAudiobook ? detail.pairKey : detail.audiobookSaveId
                        }
                        CollectionsUi.AddToCollectionsButton {
                            objectName: "bookAddToCollections"
                            quiet: true
                            width: quietActions.cell || implicitWidth
                            height: 44
                            labelText: parent.width < 355 ? qsTr("Collections") : qsTr("Add to Collections")
                            reference: CollectionsReferences.book(detail.book)
                        }
                        BookAction {
                            id: sourcesButton
                            objectName: "biblioSources"
                            quiet: true
                            quietInk: hovered ? theme.gold : theme.ink
                            width: quietActions.cell || implicitWidth
                            height: 44
                            symbol: "list"
                            text: qsTr("Sources")
                            onClicked: detail.showSources(detail.bookMissing && !detail.audioMissing ? "audio" : "book")
                        }
                    }
                }
            }
            // Starts far enough down that the dock never covers it on arrival.
            Column {
                id: below
                visible: !detail.sourceMode
                width: parent.width
                y: body.leadBottom + (body.stacked ? 34 : 120)
                spacing: 58
                Column {
                    id: owned
                    width: Math.min(parent.width, 820)
                    visible: detail.vaultCopies.length > 0 || detail.audioCopies.length > 0
                             || detail.localReadCopies.length > 0 || detail.localRecordings.length > 0
                    spacing: 10
                    BiblioLocalCopies {
                        width: parent.width
                        copies: detail.vaultCopies.concat(detail.audioCopies)
                        onCopyRequested: copy => copy.recordingKey ? detail.audioCopyRequested(copy) : detail.readVaultCopy(copy)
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
                                        color: choice.hovered ? "#10ffffff" : "transparent"
                                        border.width: choice.visualFocus ? 2 : 0
                                        border.color: theme.gold
                                    }
                                    contentItem: Item {
                                        Image {
                                            id: copyArt
                                            x: 14
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: group.audio ? 54 : 40
                                            height: group.audio ? 54 : 58
                                            source: choice.copy.art || (group.audio && detail.sleeveCover) || detail.bookCover || ""
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                        }
                                        Column {
                                            x: copyArt.x + copyArt.width + 14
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
                BiblioSeriesHeader {
                    id: seriesHeader
                    width: parent.width
                    visible: detail.volumes.length > 1
                    heading: detail.seriesContext?.name || ""
                    volumes: detail.volumes
                    currentId: String(detail.book.id || "")
                    currentWorkId: String(detail.book.audiobookWorkId || detail.audiobookBridge?.workId || "")
                    onChosen: volume => detail.selectVolume(volume)
                }
            }
            Column {
                id: ebookSources
                objectName: "biblioEbookSources"
                visible: detail.sourceMode === "book"
                width: body.width
                anchors.horizontalCenter: parent.horizontalCenter
                y: tools.height + 22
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
                Item {
                    width: parent.width
                    visible: !detail.sourcesEmpty
                    height: ebookTable.implicitHeight
                    Column {
                        id: ebookTable
                        width: parent.width
                        SourceRow {
                            headings: true
                            bookSource: true
                            singleAction: true
                            liveColumn: !!detail.bookStreamsRef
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
                                        BookSource {
                                            id: editionResult
                                            entry: edRow.modelData
                                            rowIndex: edRow.index
                                            list: editionList
                                            providerName: entry.source || "LibGen"
                                            formatLabel: detail.fmtLabel(entry)
                                            editionId: entry.md5 || ""
                                            transport: "books"
                                            supported: detail.supportsEdition(entry)
                                            dlState: edRow.dlState
                                            dlPct: edRow.dlPct
                                            selectedCopy: detail.selectedEditionTransport === "books" && detail.selectedEditionId === entry.md5
                                            extra: [entry.year, entry.best ? qsTr("Best match") : entry.exact === false ? entry.title : ""]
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
                                        BookSource {
                                            id: torrentResult
                                            entry: torRow.modelData
                                            rowIndex: torRow.index
                                            list: torrentList
                                            providerName: "Tankorent"
                                            editionId: entry.infoHash || ""
                                            transport: "torrent"
                                            supported: detail.supportsTorrent(entry)
                                            dlState: torRow.dlState
                                            dlPct: torRow.dlPct
                                            selectedCopy: detail.selectedEditionTransport === "torrent" && detail.selectedEditionId === entry.infoHash
                                            extra: [entry.pack ? qsTr("Collection") : "", entry.infoHash === detail.bestTorrent()?.infoHash ? qsTr("Best match") : ""]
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
                y: tools.height + 22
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
                Item {
                    id: audiobookList
                    objectName: "biblioAudioResults"
                    visible: !detail.sourcesEmpty && (detail.audioLocal || detail.tankorentEnabled || detail.audiobookBayEnabled)
                    width: parent.width
                    height: abCol.implicitHeight
                    property int currentIndex: detail.filteredAudio.length > 0 ? 0 : -1
                    focusPolicy: detail.filteredAudio.length > 0 ? Qt.TabFocus : Qt.NoFocus
                    Keys.onPressed: (event) => audiobookKeys.handle(event)
                    KeyboardCollectionController {
                        id: audiobookKeys; view: audiobookList; orientation: "vertical"; count: detail.filteredAudio.length
                        positionIndexFn: function(index) { var it=audiobookRepeater.itemAt(index); if(it) detail.ensureBookItemVisible(it) }
                        onActivated: (index) => detail.playAudiobookRow(detail.filteredAudio[index])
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
                                || (!!detail.pairKey && key.startsWith(detail.pairKey + "#")))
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
                                    liveFirst: liveAvailable
                                    liveLabel: qsTr("Listen without downloading")
                                    rowAction: () => detail.playAudiobookRow(entry)
                                    onLiveRequested: detail.playAudiobookRow(entry)
                                    onChosen: detail.activateAudiobookRow(entry)
                                    onCancelRequested: detail.cancelAudiobookSource()
                                    onDeleted: detail.deleteAudiobookSource(entry)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    ScrollGlide { id: biblioBookGlide; flick: page }
    KeyboardScrollController { id: biblioBookScrollKeys; flick: page; glide: biblioBookGlide }
}
