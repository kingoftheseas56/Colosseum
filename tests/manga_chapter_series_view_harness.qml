import QtQuick

Item {
    id: harness
    width: 1280; height: 900

    QtObject {
        id: downloads
        property var requested: []
        property string firstPage: ""
        signal progress(string chapterId, int done, int total)
        signal finished(string chapterId)
        signal failed(string chapterId, string reason)
        signal removed(string chapterId)
        signal thumbReady(string chapterId, string url)
        function statusOf(id) { return { state: "none", done: 0, total: 0 } }
        function localPages(id) { return [] }
        function fetchThumb(seriesId, chapterId) {
            var rows = requested.slice(); rows.push(String(chapterId)); requested = rows
            thumbReady(String(chapterId), firstPage)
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

    // Read, Download and Cinematic sit on the chapter itself.
    function verifyRow(scroll) {
        scroll.positionViewAtBeginning(); scroll.forceLayout()
        const row = scroll.itemAtIndex(5)
        const read = findNamed(row, "mangaChapterRead_ch-6")
        const cinematic = findNamed(row, "mangaChapterCinematic_ch-6")
        check(read && read.visible && findNamed(row, "mangaChapterDownload_ch-6").visible, "row has Read and Download")
        check(!cinematic.visible, "no Cinematic button without its models")
        check(read.label === "Read", "Read without a live source")
        view.readLiveAvailable = true
        check(read.label === "Read Live", "Read says it will stream")
        view.cinematicAvailable = true
        let opened = "", played = "", continued = 0
        view.readChapterRequested.connect(id => opened = id)
        view.cinematicRequested.connect(id => played = id)
        view.continueChapterRequested.connect(() => continued++)
        read.triggered()
        check(opened === "ch-6" && !played, "Read opens the manga reader")
        opened = ""; cinematic.triggered()
        check(played === "ch-6" && !opened, "Cinematic opens its own player")
        view.continueChapterId = "ch-6"; view.continueChapterReady = true
        check(read.marked && read.label === "Continue", "the saved chapter's Read is Continue")
        read.triggered()
        check(continued === 1, "Continue resumes the saved chapter")
    }
    function verifyVolumes(scroll) {
        view.volumeMetadata = ({ "1": { title: "Romance Dawn", start: "1", end: "8" }, "2": { start: "9", end: "17" } })
        view.volumeCovers = ({ "1": "file:///cover-1.png" })
        check(scroll.count === 1203, "a heading per volume and one for the uncollected chapters")
        const rows = view.rows, of = row => view.groups[row.group]
        check(rows[0].heading && of(rows[0]).range.token === "1" && rows[8].chapter.number === 8
              && rows[9].heading && of(rows[9]).items.length === 9, "chapters sit under their volume")
        check(rows[19].heading && of(rows[19]).fresh, "later chapters are new")
        view.volumeCount = 3
        check(!of(view.rows[19]).fresh, "not called new while a later volume exists")
        view.volumeCount = 0
        view.selecting = true
        view.pickGroup(of(rows[0]))
        check(Object.keys(view.selected).length === 8 && view.groupPicked(of(rows[0])), "a volume's tick picks its chapters")
        view.pickGroup(of(rows[0]))
        check(Object.keys(view.selected).length === 0, "and lets them go again")
        view.clearSelection()
        view.newest = true
        check(of(view.rows[0]).fresh && of(view.rows[view.rows.length - 9]).range.token === "1", "volumes flip with the order")
        view.newest = false
        view.query = "Number One"
        check(view.rows.length === 2 && view.rows[0].heading, "a search keeps the volume of what it finds")
        view.query = ""
        check(of(view.rows[0]).range.cover.length > 0, "volume cover reaches its group")
    }

    function verifyCatalogue() {
        const scroll = findNamed(view, "mangaChapterScroll")
        check(scroll && scroll.count === 1200, "one continuous series")
        check(!findNamed(view, "mangaChapterPageSelector"), "no page selector")
        check(scroll.contentItem.children.length < 50, "bounded live delegates")
        check(downloads.requested.length === 0, "no first page is fetched before a row settles")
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
        view.query = ""
        view.newest = false
        verifyRow(scroll)
        verifyVolumes(scroll)
        view.volumeMetadata = ({})
        view.selectedChapterLanguage = "fr"
        check(view.title(view.chapters[5]) === "Chapter 6", "English enrichment does not replace other languages")
        view.selectedChapterLanguage = "en"
        downloads.firstPage = Qt.resolvedUrl("../assets/icons/lucide/play.svg")
        view.chapterFacts = ({"1": { image: "file:///refused.png" }})
        scroll.positionViewAtBeginning()
        refusedPicture.start()
    }
    // A wiki picture that will not load gives way to the chapter's own first page.
    Timer {
        id: refusedPicture
        interval: 1500
        onTriggered: {
            const row = findNamed(findNamed(view, "mangaChapterScroll"), "mangaChapterRow_ch-1")
            const picture = findNamed(row.parent, "mangaChapterPicture")
            check(String(picture.source) === downloads.firstPage && picture.status === Image.Ready, "a refused picture shows the first page")
            console.log("MANGA_CHAPTER_VIEW_OK")
            Qt.exit(0)
        }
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
            chapters: chapters(1200), chapterTitles: ({"6": "Number One"}),
            chapterFacts: ({"6": { opening: "Zolo waits.", image: "", sourceUrl: "https://onepiece.fandom.com/wiki/Chapter_6" }}), downloader: downloads
        })
        if (!view) fail("could not create chapter series view")
        view.openExtensionsRequested.connect(function() { harness.extensionRequests += 1 })
        Qt.callLater(verifyCatalogue)
    }
}
