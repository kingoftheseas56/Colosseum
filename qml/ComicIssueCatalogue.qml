// A comic series on the manga series page: Issues first, then Collected Editions.
// This owns the League issue list and what a download is doing. The look is MangaChapterSeriesView's.
import QtQuick
import "LocgApi.js" as League

Item {
    id: catalogue
    objectName: "comicIssueCatalogue"
    required property string seriesKey
    required property string seriesTitle
    property string leagueId: ""
    property var lookupRun: null
    property bool chapterMode: true
    property bool editionsOnly: false          // a downloaded pack has no issue list
    property var editions: []                  // [{id, name, group, meta, opening, image}]
    property var otherIssues: []               // shown when League has no list for this series
    property var issueId: issue => String(issue.id)
    property string stateText: ""
    readonly property bool loading: chapterMode && !rows.length && stateText === qsTr("Loading issues…")
    property bool retryable: false
    property var issues: []
    readonly property bool hasIssues: issues.length > 0
    readonly property var issueRows: hasIssues && !seeDownloaded ? issues.map(issue => {
        const number = /#\s*(\d+(?:\.\d+)?)\s*$/.exec(issue.title)
        return { id: catalogue.issueId(issue), name: catalogue.caption(issue), number: number ? number[1] : undefined,
                 image: issue.cover || "", meta: issue.date || "", issue: issue }
    }) : otherIssues
    readonly property var rows: chapterMode ? issueRows : editions
    property int generation: 0

    property var library: null                 // finished comics, and downloads from Tankorent
    property var issueDownloader: null         // single issues, page by page
    property var libraryEntry: null
    property var collectionReference: null
    property string cover: ""
    property string creators: ""
    property string synopsis: ""
    property string publisher: ""
    property int startYear: 0
    property var resumeRecord: null
    property string pendingId: ""
    property string pendingError: ""
    property bool batchAvailable: false
    property string setupText: ""
    property bool downloadedAvailable: false
    property bool seeDownloaded: false
    property var titleNavigator: null
    property real contentBottomInset: 0
    readonly property var titlePrimary: view.keyboardContinue
    readonly property var titleSections: view.titleKeyboardSections
    signal readRequested(var row)
    signal downloadRequested(var row)
    property bool cinematicAvailable: false
    signal cinematicRequested(var row)
    signal resumeRequested()
    signal setupRequested()
    signal seeDownloadedToggled()
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()

    onSeriesKeyChanged: {
        ++generation
        chapterMode = !editionsOnly
        publisher = ""
        startYear = 0
        issues = []
        stateText = ""
        retryable = false
        Qt.callLater(begin)
    }
    Component.onCompleted: Qt.callLater(begin)
    function begin() {
        if (seriesKey && !editionsOnly && !stateText && !hasIssues && chapterMode) load()
    }
    function failed() {
        stateText = hasIssues ? qsTr("%1 issues loaded. The rest are unavailable.").arg(issues.length)
                              : qsTr("League of Comic Geeks is unavailable.")
        retryable = true
    }
    function loadSeries(id, request) {
        League.issueCatalogue(id, function(detail, meta) {
            if (request !== catalogue?.generation) return
            if (!meta.ok || !detail) { catalogue.failed(); return }
            catalogue.publisher = detail.publisher || ""
            catalogue.startYear = Number(detail.startYear || 0)
            catalogue.issues = detail.issues.slice().reverse()
            if (meta.partial) { catalogue.failed(); return }
            catalogue.stateText = catalogue.issues.length ? "" : qsTr("No issues listed.")
        })
    }
    function load() {
        const request = ++generation
        retryable = false
        stateText = qsTr("Loading issues…")
        if (/^(?:locg:)?\d+$/.test(leagueId)) { loadSeries(leagueId, request); return }
        const run = lookupRun ? lookupRun() : null
        const title = String(run?.title || seriesTitle).trim()
        if (!title) { stateText = qsTr("No matching League series."); return }
        const year = Number(run?.year || run?.startYear || 0)
        function publisherKey(value) { return String(value || "").trim().toLowerCase().replace(/ comics$/, "") }
        League.searchSeries(title, function(rows, meta) {
            if (request !== catalogue?.generation) return
            if (!meta.ok) { catalogue.failed(); return }
            const matches = rows.filter(function(row) {
                return row.title.trim().toLowerCase() === title.toLowerCase()
                    && (!year || row.startYear === year)
                    && (!run?.publisher || publisherKey(row.publisher) === publisherKey(run.publisher))
            })
            if (matches.length === 1) catalogue.loadSeries(matches[0].id, request)
            else catalogue.stateText = qsTr("No unambiguous League series match.")
        })
    }
    function selectMode(chapters) {
        chapterMode = chapters
        if (chapters && !issues.length && (!stateText.length || retryable)) load()
    }
    function caption(issue) {
        const number = String(issue.title).match(/#[^ ]+/)
        return number ? qsTr("Issue %1").arg(number[0]) : issue.title
    }
    function rowOf(id) { return rows.find(row => row.id === id) }
    function dismissRemoval() { return view.dismissRemoval() }

    // The page asks one downloader; a comic can come through either of two.
    QtObject {
        id: store
        signal progress(string id, real done, real total)
        signal finished(string id)
        signal failed(string id, string reason)
        signal removed(string id)
        function statusOf(id) {
            for (const service of [catalogue.library, catalogue.issueDownloader]) {
                const now = service?.statusOf?.(id)
                if (!now?.state || now.state === "none") continue
                const state = ({resolving: "queued", choosing: "queued", extracting: "downloading"})[now.state] || now.state
                return { state: state, done: Number(now.done || 0), total: Number(now.total || 0) }
            }
            return { state: "none", done: 0, total: 0 }
        }
        function downloadChapter(id) {
            catalogue.downloadRequested(catalogue.rowOf(id))
            const now = statusOf(id)
            if (now.state === "queued" || now.state === "downloading") progress(id, now.done, now.total)
        }
        function cancelDownload(id) {
            catalogue.library?.cancelDownload?.(id)
            catalogue.issueDownloader?.cancelDownload?.(id)
        }
        function deleteChapter(id) { return catalogue.library.deleteIssue(id) }
    }
    Connections {
        target: catalogue.library
        ignoreUnknownSignals: true
        function onResolving(id) { store.progress(id, 0, 0) }
        function onProgress(id, done, total) { store.progress(id, done, total) }
        function onFinished(id) { store.finished(id) }
        function onFailed(id, reason) { store.failed(id, reason) }
        function onRemoved(id) { store.removed(id) }
    }
    Connections {
        target: catalogue.issueDownloader
        ignoreUnknownSignals: true
        function onProgress(id, done, total) { store.progress(id, done, total) }
        function onFailed(id, reason) { store.failed(id, reason) }
        function onRemoved(id) { store.removed(id) }
    }

    MangaChapterSeriesView {
        id: view
        anchors.fill: parent
        comic: true
        editionsShown: !catalogue.chapterMode
        allowTankobanMode: !catalogue.editionsOnly
        chapterCount: catalogue.issueRows.length
        volumeCount: catalogue.editions.length
        onChapterRequested: catalogue.selectMode(true)
        onTankobanRequested: catalogue.selectMode(false)
        publicationLabel: catalogue.publisher || qsTr("Comics")
        year: catalogue.startYear
        seriesId: catalogue.seriesKey
        seriesTitle: catalogue.seriesTitle
        cover: catalogue.cover
        author: catalogue.creators
        synopsis: catalogue.synopsis
        collectionEntry: catalogue.libraryEntry
        collectionReference: catalogue.collectionReference
        chapters: catalogue.rows
        downloader: store
        batchAvailable: catalogue.batchAvailable
        readLiveAvailable: catalogue.batchAvailable
        pendingReadChapterId: catalogue.pendingId
        pendingReadChapterError: catalogue.pendingError
        continueChapterId: String(catalogue.resumeRecord?.resume?.chapterId || "")
        continueChapterReady: continueChapterId.length > 0
        continueChapterLabel: qsTr("Continue reading")
        savedProgress: Number(catalogue.resumeRecord?.progress || 0)
        savedPage: Number(catalogue.resumeRecord?.resume?.page || 0)
        loading: catalogue.loading
        errorText: catalogue.chapterMode && !loading ? catalogue.stateText : ""
        retryAvailable: catalogue.chapterMode && catalogue.retryable
        onRetryRequested: catalogue.load()
        setupText: catalogue.setupText
        onSetupRequested: catalogue.setupRequested()
        downloadedAvailable: catalogue.downloadedAvailable
        seeDownloaded: catalogue.seeDownloaded
        onSeeDownloadedToggled: catalogue.seeDownloadedToggled()
        titleNavigator: catalogue.titleNavigator
        contentBottomInset: catalogue.contentBottomInset
        cinematicAvailable: catalogue.cinematicAvailable && catalogue.chapterMode
        onCinematicRequested: id => catalogue.cinematicRequested(catalogue.rowOf(id))
        onReadChapterRequested: id => catalogue.readRequested(catalogue.rowOf(id))
        onContinueChapterRequested: catalogue.resumeRequested()
        onBackRequested: catalogue.backRequested()
        onMinimizeRequested: catalogue.minimizeRequested()
        onFullscreenRequested: catalogue.fullscreenRequested()
        onCloseRequested: catalogue.closeRequested()
    }
}
