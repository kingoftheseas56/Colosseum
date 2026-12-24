// Real series pages and reader shell with a deterministic transport boundary.
import QtQuick
import QtTest
TestCase {
    id: test
    name: "MangaLiveReading"
    when: windowShown
    visible: true
    property bool finished: false
    property string failure: ""
    property var win: ({width:1440,height:900,phoneNarrow:false})
    width: 1440; height: 900
    property var page: null
    property int variant: 0
    property var views: ["TankobanSeriesView.qml", "MangaSeries.qml"]
    QtObject {
        id: manga
        property bool liveReadingEnabled: false
        function setLiveReadingEnabled(value) { liveReadingEnabled=value; return true }
        property string chapterDefaultLanguage: "en"
        signal chapterConfigurationChanged()
        signal chapterCatalogueResults(string id, string sid, var rows)
        function chapterLanguages() {
            return [{code:"en",label:"English",providerCount:1},{code:"es",label:"Spanish",providerCount:1}]
        }
        function chapterCatalogueForProfile(id, profile, language) {}
    }
    QtObject {
        id: extensions
        property int revision: 0
        function installed() { return [{id:"colosseum.well.tankoyomi",enabled:true}] }
        signal changed()
    }
    QtObject {
        id: backend
        property int starts: 0
        property int permanent: 0
        property int stops: 0
        property double token: 0
        property string currentId: ""
        property int count: 0
        property var readyPages: ({})
        property var downloaded: ({})
        property var missing: ({})
        property var focuses: []
        signal progress(string id, int done, int total)
        signal finished(string id)
        signal failed(string id, string reason)
        signal removed(string id)
        signal thumbReady(string id, string url)
        signal liveManifestReady(string id, int count, double token)
        signal livePageReady(string id, int index, string url, double token)
        signal liveFailed(string id, int index, string reason, double token)
        function statusOf(id) { return {state: downloaded[id] ? "done" : missing[id] ? "missing" : "none"} }
        function localPages(id) { return downloaded[id] ? [{index:0,url:Qt.resolvedUrl("comicreader_fixtures/page-200x300.png")}] : [] }
        function downloadedChapters() { return [] }
        function fetchThumb(sid,id) { thumbReady(id, "") }
        function downloadChapter(id,sid,title,label) { permanent++ }
        function cancelDownload(id) {}
        function deleteChapter(id) { return {success:true} }
        function startLive(id,sid) { starts++; currentId=id; token++; count=0; readyPages=({}); return token }
        function stopLive(id,number) { if (id===currentId && number===token) { stops++;currentId="" } }
        function setLiveFocus(id,index,number) {
            if (id===currentId && number===token) { var a=focuses.slice();a.push(index);focuses=a }
        }
        function retryLivePage(id,index,number) { if(id===currentId && number===token) deliver(index) }
        function liveStatus(id) { return {state:"reading",total:count,token:token,done:Object.keys(readyPages).length} }
        function livePages(id) {
            if (id!==currentId) return []
            var a=[]
            for(var i=0;i<count;++i) a.push({index:i,url:Qt.resolvedUrl("comicreader_fixtures/page-200x300.png"),pending:!readyPages[i]})
            return a
        }
        function manifest() { count=18; liveManifestReady(currentId,count,token) }
        function deliver(index) { var a=Object.assign({},readyPages);a[index]=true;readyPages=a;livePageReady(currentId,index,String(Qt.resolvedUrl("comicreader_fixtures/page-200x300.png")),token) }
        function reset() { starts=0;permanent=0;stops=0;currentId="";count=0;readyPages=({});downloaded=({});missing=({});focuses=[] }
    }
    QtObject {
        id: volumeStore
        property string state: "none"
        function statusOf(id) { return {state: state} }
        function volumesForSeries(id) { return [] }
        function localPages(id) { return [] }
    }
    QtObject {
        id: progress
        property var records: []
        signal syncedEntryApplied(string kind, string id, var entry)
        function get(kind,id) { return ({}) }
        function record(value) { var a=records.slice();a.push(value);records=a }
        function mangaChapterResume(sid,number) { return ({}) }
    }
    function ck(ok,why) { if(!ok) throw new Error(views[variant]+": "+why) }
    function find(item,name) {
        if(!item) return null
        if(item.objectName===name) return item
        var a=item.children||[]
        for(var i=0;i<a.length;i++){var v=find(a[i],name);if(v)return v}
        return null
    }
    function abortFlow(error) { failure=String(error);finished=true }
    function begin() {
        try {
            backend.reset();manga.liveReadingEnabled=true
            var c=Qt.createComponent("../qml/"+views[variant])
            ck(c.status===Component.Ready,c.errorString())
            page=c.createObject(test,{width:1280,height:850,mangaEngineRef:manga,downloadsRef:backend,
                                      extensionsRef:extensions,progressRef:progress})
            ck(!!page,"series component constructs")
            page.seriesTitle="Fixture";page.seriesId="fixture-series"
            page.chapterMode=true;page.loading=false
            page.chaptersModel=[{id:"second",number:2,name:"Chapter 2"},{id:"first",number:1,name:"Chapter 1"}]
            Qt.callLater(run)
        } catch(e) { abortFlow(e) }
    }
    // The rebuilt chapters list: every row carries its own Read and Download.
    function runRowActions(chapters) {
        var download = find(chapters,"mangaChapterDownload_first"), read = find(chapters,"mangaChapterRead_first")
        ck(!!download && download.visible && !!read && read.visible,"each chapter has its own Read and Download")
        ck(!page.chapterReadLive,"nothing streams on entry even after a prior opt-in")
        mouseClick(download, download.width / 2, download.height / 2)
        ck(backend.permanent===1 && backend.starts===0,"Download keeps the chapter and opens nothing")
        mouseClick(read, read.width / 2, read.height / 2)
        ck(backend.starts===1 && backend.permanent===1,"Read streams without a permanent download")
        finishLive()
    }
    function run() {
        try {
            var chapters = find(page,"mangaChapterSeriesView")
            if (variant === 1) { runRowActions(chapters); return }
            var mode = find(chapters,"mangaChapterReadMode")
            ck(!!mode && mode.visible && !mode.readLive,"Download is selected on entry even after a prior opt-in")
            var rowDownload = find(chapters,"mangaChapterDownload_first")
            ck(!!rowDownload && rowDownload.visible,"Download mode shows the chapter's download action")
            chapters.readChapterRequested("first","Chapter 1")
            ck(backend.permanent===1 && backend.starts===0,"Download mode uses the existing permanent path")
            page._clearPendingChapterRead()
            var live = find(mode,"mangaChapterReadLiveMode")
            var download = find(mode,"mangaChapterDownloadMode")
            ck(!!live && !!download,"both segments expose real pointer controls")
            mouseClick(live, live.width / 2, live.height / 2)
            ck(mode.readLive && backend.starts===0,"selecting Read Live does not start a chapter by itself")
            ck(!rowDownload.visible,"Read Live hides the chapter's download action")
            mouseClick(download, download.width / 2, download.height / 2)
            ck(!mode.readLive && rowDownload.visible,"Download mode restores the chapter action")
            mouseClick(live, live.width / 2, live.height / 2)
            chapters.readChapterRequested("first","Chapter 1")
            ck(backend.starts===1 && backend.permanent===1,"opt-in Read starts live without a permanent download")
            finishLive()
        } catch(e) { abortFlow(e) }
    }
    function finishLive() {
        try {
            ck(page.openChapterId==="","reader stays closed before manifest/first page")
            var oldToken=backend.token
            backend.failed("first", "An earlier permanent job failed")
            backend.removed("first")
            ck(backend.currentId==="first","permanent job signals cannot cancel the independent live read")
            backend.manifest()
            ck(page.openChapterId==="","manifest alone is not readable")
            backend.deliver(2)
            ck(page.openChapterId==="","out-of-order page cannot open the reader")
            page._readChapter("second","Chapter 2")
            backend.livePageReady("first",0,"file:///stale.png",oldToken)
            ck(page.openChapterId==="","superseded chapter cannot open")
            backend.manifest();backend.deliver(0)
            Qt.callLater(afterOpen)
        } catch(e) { abortFlow(e) }
    }
    function afterOpen() {
        try {
            ck(page.openChapterId==="second","exact chapter opens on page one before completion")
            var reader=find(page,"comicReaderShell")
            ck(!!reader,"uses the existing comic reader")
            ck(reader.pageCount===18,"reader retains full manifest length")
            reader.progress=progress
            reader.setLayout("single_page")
            reader.currentPage=11
            ck(backend.focuses.indexOf(10)>=0,"page jump prioritizes current missing page")
            var n=progress.records.length
            reader._onPresented(11,0,false);reader.recordProgress()
            ck(progress.records.length===n,"pending page never advances progress")
            backend.deliver(10)
            reader._onPresented(11,0,true);reader.recordProgress()
            ck(progress.records.length>n,"delivered presented page records normal progress")
            ck(reader.maxSeen>=11,"arrival/presentation advances the high-water mark")
            reader.setLayout("paired_pages")
            reader.currentPage=17
            var pair=find(reader,"doubleSurface")
            ck(!!pair,"existing paired surface is mounted")
            pair.unitShown(18)
            ck(reader.maxSeen===11,"requesting a pending pair cannot advance the reading high-water mark")
            reader.setLayout("single_page")
            reader.goPrevChapter(false)
            ck(backend.currentId==="first","chapter crossing uses live acquisition")
            backend.manifest();backend.deliver(0)
            Qt.callLater(afterCross)
        } catch(e) { abortFlow(e) }
    }
    function afterCross() {
        try {
            ck(page.openChapterId==="first","crossing opens correct next live reader")
            page._selectChapterReadMode(false)
            var n=backend.permanent
            find(page,"comicReaderShell").openEntryById("second", true)
            ck(backend.currentId==="","turning live reading off then crossing releases its live session")
            ck(backend.permanent===n+1 && page.pendingReadChapterId==="second",
               "crossing after opt-out uses the normal permanent-read acquisition path")
            backend.downloaded=({second:true});backend.finished("second")
            Qt.callLater(afterDisabledCross)
        } catch(e) { abortFlow(e) }
    }
    function afterDisabledCross() {
        try {
            ck(page.openChapterId==="second","the opt-out crossing opens after permanent completion")
            ck(find(page,"comicReaderShell").openAtLast,"last-page intent survives permanent acquisition")
            page._selectChapterReadMode(true)
            page.openChapterId="";page._clearPendingChapterRead()
            ck(backend.currentId==="","closing stops live transport")
            backend.downloaded=({first:true})
            var n=backend.starts
            page._readChapter("first","Chapter 1")
            ck(backend.starts===n && page.openChapterId==="first","downloaded Read never becomes live")
            page.openChapterId="";backend.downloaded=({})
            page._readChapter("second","Chapter 2")
            var token=backend.token
            page._enterTankobanMode()
            backend.livePageReady("second",0,"file:///late.png",token)
            ck(page.openChapterId==="" && backend.currentId==="","leaving Chapter Mode cancels delayed open")
            page._enterChapterMode()
            ck(!page.chapterReadLive,"re-entering Chapter Mode selects Download")
            page._selectChapterReadMode(true)
            page._readChapter("second","Chapter 2")
            token=backend.token
            page._selectChapterLanguage("es")
            backend.livePageReady("second",0,"file:///late.png",token)
            ck(page.selectedChapterLanguage==="es" && page.openChapterId==="" && backend.currentId==="",
               "changing language cancels the pending chapter")
            page._readChapter("first","Chapter 1")
            token=backend.token
            page.seriesId="next-series"
            backend.livePageReady("first",0,"file:///late.png",token)
            ck(page.openChapterId==="" && backend.currentId==="","changing series cancels the pending chapter")
            page._enterChapterMode()
            ck(!page.chapterReadLive,"a different series starts in Download mode")
            page._selectChapterReadMode(true)
            page._readChapter("second","Chapter 2")
            token=backend.token
            var chapterView=find(page,"mangaChapterSeriesView")
            ck(!!chapterView,"Chapter Mode uses its real Back handler")
            if (typeof page.leave === "function") page.leave("back")
            else chapterView.backRequested()
            backend.livePageReady("second",0,"file:///late.png",token)
            ck(page.openChapterId==="" && backend.currentId==="","Back cancels a pending read")
            page.destroy();page=null;variant++
            if(variant<views.length) Qt.callLater(begin)
            else {console.log("MANGA_LIVE_QML_OK");finished=true}
        } catch(e) { abortFlow(e) }
    }
    function test_opt_in_lifecycle_and_progress() {
        begin()
        tryCompare(test, "finished", true, 30000)
        compare(failure, "")
        compare(variant, 2, "both production title pages were exercised")
    }
    function test_savedDownloadsRouting_data() {
        return [{tag: "default", file: "MangaSeries.qml"},
                {tag: "rebuilt", file: "TankobanSeriesView.qml"}]
    }
    function test_savedDownloadsRouting(row) {
        backend.reset()
        manga.liveReadingEnabled = true
        const component = Qt.createComponent("../qml/" + row.file)
        compare(component.status, Component.Ready, component.errorString())
        const view = createTemporaryObject(component, test, {
            width: 1280, height: 850, mangaEngineRef: manga, downloadsRef: backend,
            tankobanVolumesRef: volumeStore, extensionsRef: extensions, progressRef: progress
        })
        verify(view)
        view.seriesTitle = "Fixture"
        view.seriesId = "fixture-series"
        backend.downloaded = ({first:true})
        view.openSavedChapter("first")
        compare(view.openChapterId, "first")
        compare(view.openEntryKind, "manga")
        compare(backend.starts, 0)
        compare(backend.permanent, 0)

        manga.liveReadingEnabled = false
        backend.missing = ({second:true})
        view.openSavedChapter("second")
        compare(view.openChapterId, "")
        compare(view.chapterMode, true)
        compare(backend.permanent, 0)

        const volumeId = "tankoban:fixture-series:volume:2"
        volumeStore.state = "ready"
        view.resumeTankobanVolume(volumeId)
        compare(view.openChapterId, volumeId)
        compare(view.openEntryKind, "tankoban")
        compare(backend.starts, 0)

        volumeStore.state = "none"
        view.resumeTankobanVolume(volumeId)
        compare(view.openChapterId, "")
        const sources = find(view, "tankobanSourcesSheet")
        verify(sources && sources.visible)
        compare(sources.context.volumeId, volumeId)
    }
    function test_cinematicFromTheWeb() {
        backend.reset()
        manga.liveReadingEnabled = false
        const view = createTemporaryObject(Qt.createComponent("../qml/MangaSeries.qml"), test, {
            width: 1280, height: 850, mangaEngineRef: manga, downloadsRef: backend,
            tankobanVolumesRef: volumeStore, extensionsRef: extensions, progressRef: progress })
        view.seriesTitle = "Fixture"
        view.seriesId = "fixture-series"
        view._enterChapterMode()
        view.readCinematic("second", "Chapter 2")
        compare(backend.starts, 1)
        compare(backend.permanent, 0)
        compare(view.openChapterId, "second")               // its loading screen is up before any page
        verify(view.cinematic)
        verify(!find(view, "cinematicPlayer").loaded)
        verify(manga.liveReadingEnabled)                    // so Continue may start it again
        backend.manifest()
        backend.deliver(0)
        compare(view.openChapterId, "second")
        verify(view.cinematic)
        view._cinematicCross("first")
        compare(view.openChapterId, "first")
        verify(view.cinematic)
        compare(backend.currentId, "first")
        backend.liveFailed("first", -1, "No pages", backend.token)
        tryCompare(view, "openChapterId", "")
        compare(view.cinematic, false)
        compare(backend.currentId, "")
        compare(view.pendingReadChapterId, "first")
        compare(view.pendingReadChapterError, "No pages")
        manga.liveReadingEnabled = false
        view.cinematicNext = true                           // from Continue
        view.openSavedChapter("second")
        extensions.changed()                                // news about sources, none of it a switch
        manga.chapterConfigurationChanged()
        compare(view.openChapterId, "second")
        view.openChapterLabel = "Chapter"                   // opened before the list that names it
        view.chapterCatalogueOnly = false
        manga.chapterCatalogueResults(view._chapterRequestId, "s", [{id: "second", name: "Chapter 2"}])
        compare(view.openChapterLabel, "Chapter 2")
        verify(view.cinematic)
        view.openChapterId = ""
        compare(backend.currentId, "")
        backend.downloaded = ({second: true})
        const starts = backend.starts
        view.readCinematic("second", "Chapter 2")
        verify(view.cinematic)
        compare(backend.starts, starts)
        view.openChapterId = ""
        view._readFromList("first", "Chapter 1")            // plain reading still waits for page one
        compare(view.openChapterId, "")
        backend.manifest(); backend.deliver(0)
        compare(view.openChapterId, "first")
        verify(!view.cinematic)
    }
    function test_cinematicFromTheReader() {
        backend.reset()
        const view = createTemporaryObject(Qt.createComponent("../qml/MangaSeries.qml"), test, {
            width: 1280, height: 850, mangaEngineRef: manga, downloadsRef: backend,
            tankobanVolumesRef: volumeStore, extensionsRef: extensions, progressRef: progress })
        view.seriesTitle = "Fixture"
        view.seriesId = "fixture-series"
        view._enterChapterMode()
        view.chaptersModel = [{id: "second", number: 2, name: "Chapter 2"}, {id: "first", number: 1, name: "Chapter 1"}]
        view._readFromList("first", "Chapter 1")            // from the web
        backend.manifest(); backend.deliver(0); backend.deliver(1)
        const reader = view.lanistaReader
        verify(reader.visible)
        reader.cinematicRequested(reader.curChapterId, reader.curLabel, 2)
        verify(view.cinematic)
        verify(!reader.visible)
        compare(view.openChapterId, "first")
        compare(backend.currentId, "first")                 // the same pages keep coming
        const player = find(view, "cinematicPlayer")
        compare(player.startPage, 1)
        verify(player.stream)
        view.openChapterId = ""
        verify(!view._cinematicFrom)
    }
    function test_nextIsTheNewerChapterWhicheverWayTheSourceLists() {
        backend.reset()
        const view = createTemporaryObject(Qt.createComponent("../qml/MangaSeries.qml"), test, {
            width: 1280, height: 850, mangaEngineRef: manga, downloadsRef: backend,
            tankobanVolumesRef: volumeStore, extensionsRef: extensions, progressRef: progress })
        view.seriesTitle = "Fixture"
        view.seriesId = "fixture-series"
        view._enterChapterMode()
        const up = [{id: "a", number: 1}, {id: "b", number: 2}, {id: "c", number: 3}, {id: "s2a", number: 1}, {id: "s2b", number: 2}]
        for (const rows of [up, up.slice().reverse()]) {
            view.chaptersModel = rows
            view.readCinematic("b", "Chapter 2")
            compare(find(view, "cinematicPlayer").nextEntry.id, "c")
            view._cinematicCross("c")
            compare(find(view, "cinematicPlayer").nextEntry.id, "s2a")      // on into the next season
            view.openChapterId = ""
        }
    }
    function cleanup() {
        if (page) { page.destroy(); page=null }
    }
}
