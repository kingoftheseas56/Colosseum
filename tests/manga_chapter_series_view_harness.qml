import QtQuick

Item {
    id: harness
    width: 1280; height: 900

    QtObject {
        id: downloads
        property var requested: []
        signal progress(string chapterId, int done, int total)
        signal finished(string chapterId)
        signal failed(string chapterId, string reason)
        signal removed(string chapterId)
        signal thumbReady(string chapterId, string url)
        function statusOf(id) { return { state: "none", done: 0, total: 0 } }
        function localPages(id) { return [] }
        function fetchThumb(seriesId, chapterId) {
            var rows = requested.slice(); rows.push(String(chapterId)); requested = rows
            thumbReady(String(chapterId), "")
        }
        function downloadChapter(id, sid, title, label) {}
        function cancelDownload(id) {}
        function deleteChapter(id) { return ({ success: true }) }
    }

    property var view: null
    property int extensionRequests: 0
    function fail(msg) { console.error("MANGA_CHAPTER_VIEW_FAIL: " + msg); Qt.exit(1) }
    function check(ok, msg) { if (!ok) fail(msg) }
    function findNamed(root, wanted) {
        if (!root) return null
        if (String(root.objectName || "") === wanted) return root
        var kids = root.children || []
        for (var i = 0; i < kids.length; ++i) {
            var found = findNamed(kids[i], wanted)
            if (found) return found
        }
        var data = root.data || []
        for (var j = 0; j < data.length; ++j) {
            if (kids.indexOf(data[j]) >= 0) continue
            var foundData = findNamed(data[j], wanted)
            if (foundData) return foundData
        }
        return null
    }
    function chapters(n) {
        var out = []
        for (var i = 1; i <= n; ++i)
            out.push({ id: "ch-" + i, seriesId: "wc-series", number: i,
                       label: "Chapter " + i, name: "Chapter " + i, rawOrder: i })
        return out
    }

    function verifyCatalogue() {
        const scroll = findNamed(view, "mangaChapterScroll")
        check(scroll && scroll.count === 1200, "one continuous series")
        check(!findNamed(view, "mangaChapterPageSelector"), "no page selector")
        check(scroll.contentItem.children.length < 50, "bounded live delegates")
        check(downloads.requested.length === 0, "chapter list never fetches thumbnails")
        view.sourceEnabled = false
        check(view.sourcePrompt.indexOf("Download the Tankoyomi") === 0, "missing extension")
        view.tankoyomiEntry = { enabled: false }
        check(view.sourcePrompt.indexOf("Enable Tankoyomi") === 0, "disabled extension")
        view.tankoyomiEntry = { enabled: true }
        check(view.extensionGateVisible && view.sourcePrompt.indexOf("Enable a source") === 0, "provider gate")
        view.requestExtensions()
        check(extensionRequests === 1, "extension request")
        view.sourceEnabled = true
        check(!view.extensionGateVisible, "enabled provider")
        view.newest = true
        check(view.filtered[0].number === 1200, "numeric descending order")
        view.query = "Number One"
        check(view.filtered.length === 1 && view.filtered[0].id === "ch-6", "metadata title search")
        view.query = "1001"
        check(view.filtered.length === 1 && view.filtered[0].id === "ch-1001", "exact numeric search")
        let opened = ""
        view.readChapterRequested.connect(function(id) { opened = id })
        view.openRow(view.filtered[0])
        check(opened === "ch-1001", "filtered chapter retains provider identity")
        view.readModeAvailable = true
        check(!findNamed(view, "mangaChapterCinematicMode"), "no Cinematic choice without its models")
        view.cinematicAvailable = true
        const mode = findNamed(view, "mangaChapterReadMode")
        let played = "", continued = 0
        view.cinematicRequested.connect(function(id) { played = id })
        view.continueChapterRequested.connect(function() { continued++ })
        check(!findNamed(view, "mangaCinematicReading"), "one Cinematic control in this view")
        findNamed(mode, "mangaChapterCinematicMode").triggered()
        check(mode.cinematic && !mode.readLive, "Cinematic is the selected way to open")
        opened = ""
        view.openRow(view.filtered[0])
        check(played === "ch-1001" && opened === "", "a chapter plays in the cinematic player")
        view.continueChapterId = "ch-6"; view.continueChapterReady = true
        findNamed(view, "mangaChapterContinueKeyboardAction").triggered()
        check(played === "ch-6" && continued === 0, "Continue follows the Cinematic choice")
        findNamed(mode, "mangaChapterDownloadMode").triggered()
        view.openRow(view.filtered[0])
        findNamed(view, "mangaChapterContinueKeyboardAction").triggered()
        check(opened === "ch-1001" && continued === 1 && !mode.cinematic, "Download returns to the manga reader")
        view.selectedChapterLanguage = "fr"
        check(view.title(view.chapters[5]) === "Chapter 6", "English enrichment does not replace other languages")
        console.log("MANGA_CHAPTER_VIEW_OK")
        Qt.exit(0)
    }

    Component.onCompleted: {
        var comp = Qt.createComponent("../qml/MangaChapterSeriesView.qml")
        if (comp.status === Component.Error) fail("component: " + comp.errorString())
        view = comp.createObject(harness, {
            width: 1280, height: 900,
            seriesId: "mal:13", sourceSeriesId: "wc-series",
            seriesTitle: "One Piece", author: "Eiichiro Oda",
            status: "Publishing", year: 1997, score: 9.22,
            synopsis: "Pirates, promises, and the Grand Line.",
            chapters: chapters(1200), chapterTitles: ({"6": "Number One"}), downloader: downloads
        })
        if (!view) fail("could not create chapter series view")
        view.openExtensionsRequested.connect(function() { harness.extensionRequests += 1 })
        Qt.callLater(verifyCatalogue)
    }
}
