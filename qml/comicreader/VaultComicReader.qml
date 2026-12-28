import QtQuick

// VaultComicReader — the standalone reader host for a single loose comic file opened
// from the Vault (execution plan Slice 8). A local CBZ has no series page behind it, so
// — exactly like ComicReaderPreview / BakeoffStripHost — we mount a bare ComicReaderShell
// and inject a page store. The store delegates page listing to the app's C++ VaultPageStore
// (which mirrors the Tankoban volume lane's descriptors), so the CBZ reads with ZERO reader
// edits. Window verbs surface as signals the window wires to the session-aware shell verbs.
Item {
    id: root
    anchors.fill: parent

    property string archivePath: ""     // the CBZ on disk == the shell's chapterId (store key)
    property string vaultId: ""         // "vault:<sha1>" — the session/progress identity
    property string title: "Comic"
    property var pages: typeof VaultPageStore !== "undefined" ? VaultPageStore : null
    property var progress: typeof Progress !== "undefined" ? Progress : null
    property var cinematicCore: typeof CinematicReader !== "undefined" ? CinematicReader : null
    property bool cinematic: false
    property bool leftToRight: true
    property var from: null
    readonly property bool playing: cinematic && !!cinematicCore?.available

    signal minimizeRequested()
    signal closeRequested()
    signal backRequested()
    signal fullscreenRequested()
    signal cinematicRequested(int page, bool leftToRight)

    // Standalone Vault comics preserve ComicReaderShell's Escape law too: Escape
    // dismisses reader-local chrome/overlays; the visible Back control closes the session.
    function requestEscape() {
        if (!player.item) { shell.closeTop(); return }
        if (player.item.choosing) player.item.choosing = false
        else player.item.leave()
    }

    // The injected store: delegate localPages to the real C++ VaultPageStore, and supply the
    // no-op acquisition seams + download-line signals the shell's Connections expect. A local
    // file is always "ready" (localPages returns the pages), so the download path never fires —
    // but the seams must exist so a stray call can never throw and wedge the reader.
    QtObject {
        id: vaultStore
        signal progress(string cid, int done, int total)
        signal finished(string cid)
        signal failed(string cid, string reason)
        function localPages(entryId) {
            return root.pages ? root.pages.localPages(entryId) : []
        }
        function downloadChapter(cid, seriesId, seriesTitle, label) {}
        function downloadIssue(cid, url, seriesId, seriesTitle, label, bytes) {}
        function startDownload(cid) {}
    }

    ComicReaderShell {
        id: shell
        objectName: "comicReaderShell"   // the reader-state vocabulary surface (test ledger slice 6)
        anchors.fill: parent
        visible: !root.playing
        focus: visible
        cinematicAvailable: !!root.cinematicCore?.available
        onCinematicRequested: (id, label, page) => root.cinematicRequested(page, !shell.rtl)

        // Open Media uses the filename as its display title. The series folder
        // identifies the curated passage without changing the Vault progress key.
        guidedArchiveMatch: /(?:^|\/)chainsaw man\/chapter 0*1\.cbz$/i.test(root.archivePath.replace(/\\/g, "/"))
        seriesTitle: root.title
        seriesId: root.vaultId          // progress namespaces to the content id (resume is Slice 9)
        chapters: [ { "id": root.archivePath, "number": 1, "name": root.title } ]
        chapterId: root.playing ? "" : root.archivePath
        chapterLabel: root.title
        // entryKind IS the Progress namespace for non-western callers (ComicReaderState.progressKind).
        // The Vault files a loose comic under kind "comic" (VaultKit classifier), so the reader must
        // persist Progress under the SAME kind — "comic", not "manga" — or the folder-view read tick,
        // hairline, last-read sort, and the Vault Continue rail (all keyed Progress.get("comic",
        // vaultId)) go blind. Reading direction is untouched: western=false alone decides RTL
        // (defaultDirection ignores entryKind), and the "tankoban" volume branches never fire here.
        // [Slice 14 source-label fix: supersedes Preflight's translate-at-the-boundary approach — the
        // gate trace proved only comics were mislabeled; books write "book", video writes "video".]
        entryKind: "comic"
        western: false
        pageStore: vaultStore
        // Real Progress (Slice 9): a Vault comic records + resumes at its saved page, keyed by
        // (progressKind "comic", seriesId == the content id), so reopening lands where it was left.
        progress: root.playing ? null : root.progress

        onMinimizeRequested: root.minimizeRequested()
        onCloseRequested: root.closeRequested()
        onBackRequested: root.backRequested()
        onFullscreenRequested: root.fullscreenRequested()
    }

    // Both modes read the same archive. Only the active one owns a progress
    // record. CinematicPlayer already keeps its place under cinematic:<id>.
    Loader {
        id: player
        anchors.fill: parent
        active: root.playing && root.archivePath.length > 0
        focus: active
        sourceComponent: CinematicPlayer {
            objectName: "vaultCinematicPlayer"
            focus: true
            core: root.cinematicCore
            store: vaultStore
            progress: root.progress
            entryKind: "comic"
            seriesId: root.vaultId
            seriesTitle: root.title
            chapterId: root.archivePath
            chapterLabel: root.title
            chapters: shell.chapters
            leftToRight: root.leftToRight
            from: root.from
            onBackRequested: root.backRequested()
            onMinimizeRequested: root.minimizeRequested()
            onFullscreenRequested: root.fullscreenRequested()
        }
    }
}
