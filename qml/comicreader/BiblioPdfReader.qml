import QtQuick
import "../reader2/Reader2Logic.js" as L
import "../Reader2ActivityHelpers.js" as AH

// BiblioPdfReader — a Biblio PDF in the comic reader (Agent 1, 2026-12-16, Hemanth's call).
// PDFs are fixed pages, so they read far better here than in reader2's reflowing paper. Same
// shape as VaultComicReader: a bare ComicReaderShell plus an injected page store, here the C++
// PdfPageStore, whose page descriptors the decode pool renders lazily (Qt PDF on desktop,
// PdfRenderer on Android/TV).
//
// documentMode hides the manga/comic-only controls. Progress stays BIBLIO's: the injected
// `progress` adapter below writes the same two records reader2 writes (Reader2Bridge's per-book
// record and the home Continue row, kind "book"), and reading stats carry the Biblio identity.
// So Continue, the book's percent and stats see one Biblio book, whichever reader opened it.
Item {
    id: root
    anchors.fill: parent

    property string bookPath: ""        // the PDF on disk (or content:// on Android)
    property var bookMeta: ({})         // Biblio catalog identity, exactly what reader2 gets

    // Main's bookReaderLayer contract — the same verbs reader2's ReaderShell offers, so the one
    // Biblio reader slot (sessions, minimize, Escape, TV focus) hosts either reader unchanged.
    property var audioSession: null
    signal closed()
    signal minimized()
    signal fullscreenRequested()
    signal findAudiobookRequested(var bridge)
    signal openAudiobookPlayerRequested(string key, var bridge, var jump)
    function openAudioPanel() {}   // PDFs have no text layer, so no Read Along

    readonly property string bookKey: (typeof Reader2Bridge !== "undefined" && bookPath.length)
        ? L.durableBookKey(Reader2Bridge.bookKey(bookPath), bookMeta, Qt.platform.os) : bookPath
    readonly property string title: (bookMeta && bookMeta.title) ? String(bookMeta.title) : "Book"

    function requestEscape() { shell.closeTop() }

    // Same open verb as reader2's shell, so Main can hand either reader a book.
    function openBook(path) {
        if (!path || path === bookPath) return
        bookPath = path
    }

    QtObject {
        id: pdfStore
        signal progress(string cid, int done, int total)
        signal finished(string cid)
        signal failed(string cid, string reason)
        function localPages(entryId) {
            return (typeof PdfPageStore !== "undefined") ? PdfPageStore.localPages(entryId) : []
        }
        function downloadChapter(cid, seriesId, seriesTitle, label) {}
        function downloadIssue(cid, url, seriesId, seriesTitle, label, bytes) {}
        function startDownload(cid) {}
    }

    // The comic reader's progress contract (get/record/forget), stored the Biblio way.
    QtObject {
        id: biblioProgress

        function _bridge() { return (typeof Reader2Bridge !== "undefined") ? Reader2Bridge : null }
        function _generation() { var b = _bridge(); return b ? Number(b.personalStateGeneration) : 0 }

        function get(kind, id) {
            var b = _bridge()
            var rec = b ? b.progressGet(root.bookKey) : null
            if (!rec || !Object.keys(rec).length) return null
            if (rec.pdfResume && rec.pdfResume.page)
                return { resume: Object.assign({}, rec.pdfResume, { chapterId: root.bookPath }) }
            // Read before in reader2: land on the same share of the book.
            var fraction = rec.locator && Number.isFinite(Number(rec.locator.fraction))
                ? Number(rec.locator.fraction)
                : (Number.isFinite(Number(rec.percent)) ? Number(rec.percent) / 100 : 0)
            var pages = (typeof PdfPageStore !== "undefined") ? PdfPageStore.pageCount(root.bookPath) : 0
            if (fraction <= 0 || pages <= 0) return null
            return { resume: { chapterId: root.bookPath, page: Math.max(1, Math.min(pages, Math.round(fraction * pages) + 1)) } }
        }

        function record(payload) {
            var b = _bridge()
            var p = payload || {}
            var r = p.resume || {}
            var fraction = Math.min(1, Math.max(0, Number(p.progress) || 0))
            var percent = Math.round(fraction * 1000) / 10
            if (b && root.bookKey.length) {
                var prev = b.progressGet(root.bookKey) || ({})
                var rec = L.progressRecord(prev, { fraction: fraction, percent: r.finished ? 100 : percent,
                                                   updatedAt: Date.now() }, root.bookPath)
                rec.pdfResume = { page: r.page, scrollFrac: r.scrollFrac || 0,
                                  pageFraction: r.pageFraction || 0, maxSeen: r.maxSeen || r.page }
                b.progressSaveForGeneration(root.bookKey, rec, _generation())
            }
            if (typeof Progress !== "undefined" && root.bookPath.length) {
                var m = root.bookMeta || ({})
                Progress.record({
                    "id": String(m.editionId || m.id || root.bookPath),
                    "kind": "book",
                    "caption": m.title || "Book",
                    "title": m.title || "Book",
                    "sub": fraction > 0 ? Math.round(fraction * 100) + "%" : "Reading",
                    "cover": m.cover || "",
                    "c1": m.c1 !== undefined ? m.c1 : "#2a2440",
                    "c2": m.c2 !== undefined ? m.c2 : "#15111f",
                    "progress": fraction,
                    "resume": { path: root.bookPath, book: m }
                })
            }
        }

        function forget(kind, id) {
            var b = _bridge()
            if (!b || !root.bookKey.length) return
            var prev = b.progressGet(root.bookKey) || ({})
            var rec = L.progressRecord(prev, { fraction: 0, percent: 0, updatedAt: Date.now() }, root.bookPath)
            delete rec.pdfResume
            b.progressSaveForGeneration(root.bookKey, rec, _generation())
        }
    }

    ComicReaderShell {
        id: shell
        objectName: "comicReaderShell"
        anchors.fill: parent
        focus: true

        documentMode: true
        seriesTitle: root.title
        seriesCover: (root.bookMeta && root.bookMeta.cover) ? String(root.bookMeta.cover) : ""
        seriesId: root.bookKey
        chapters: root.bookPath.length ? [ { "id": root.bookPath, "number": 1, "name": root.title } ] : []
        chapterId: root.bookPath
        chapterLabel: root.title
        entryKind: "book"
        western: true                    // left to right
        pageStore: pdfStore
        progress: biblioProgress
        activityWorld: "biblio"
        activityIdentityOverride: AH.biblioIdentityFor(root.bookMeta, root.bookKey)

        onMinimizeRequested: root.minimized()
        onCloseRequested: root.closed()
        onBackRequested: root.closed()
        onFullscreenRequested: root.fullscreenRequested()
    }
}
