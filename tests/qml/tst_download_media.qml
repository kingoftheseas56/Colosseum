import QtQuick
import QtTest
import "../../qml/ContinueVideoPresentation.js" as Video
import "../../qml" as App
import "../../qml/DownloadMedia.js" as Media

Item {
    id: host
    width: 1180; height: 790
    QtObject {
        id: api
        property var totals: ({})
        property var removed: []
        property string refusal: ""
        property var promoted: []
        property var rows: []
        property int queueRevision: 0
        property var available: []
        function downloadedVideos() { return available }
        function activeJobs() { return [3,1,2].map(n=>({
            world:"theatre",id:"tt1234:1:"+n,kind:"episode",itemKind:"episode",
            title:"Episode "+n,seriesTitle:"Example",episode:n,season:1,
            transferKey:"video:"+n,state:"queued",canCancel:true
        })) }
        function prioritizeTransfer(k) { promoted = [k].concat(promoted); return true }
        function series(w) {
            if (w === "theatre" && rows.some(r=>r.world==="theatre")) return [{key:"tv"}]
            return w === "tankoban" ? [{key:"manga:mal:1",title:"Example"}] : []
        }
        function items(w,k) { return rows.filter(r => r.world === w) }
        function remove(w,id) {
            if (refusal) return {success:false, message:refusal}
            removed = removed.concat([id])
            rows = rows.filter(r=>r.id!==id)
            return {success:true}
        }
    }
    QtObject {
        id: series
        property var animeOrder: ({episodes:[{id:"a",season:1},{id:"b",season:2}]})
        property int activeSeason: 1
        property string effectiveEpisodeOrder: "seasons"
        property int episodeKeyboardIndex: 0
        function episodeSeason(r) { return r.season }
        function episodeStreamId(r) { return r.id }
        function scrollToEpisodesTop() {}
    }
    App.TheatreDownloadedFilter { id: filter; host: series; store: api }
    Component {
        id: view
        App.DownloadsPage {
            anchors.fill: parent
            downloadsApi: api
            audiobooksApi: null
            vinylApi: null
            vinylMusicApi: null
        }
    }
    TestCase {
        name: "DownloadMedia"
        when: windowShown
        property var page
        property var surface
        function init() {
            api.refusal = ""
            api.removed = []
            api.promoted = []
            api.rows = ["volume","chapter","chapter"].map((kind,i)=>({
                id:"item"+i, seriesId:"mal:1", seriesTitle:"Example", label:"Unit "+i,
                world:"tankoban",kind:"manga",itemKind:kind,missing:i===2,bytes:1024,
                art:Qt.resolvedUrl("../../assets/icons/manga.svg").toString(),addedAt:1
            }))
            page = createTemporaryObject(view,host)
            verify(page)
            surface = findChild(page,"mediaSurface")
            verify(surface)
            surface.reload()
        }
        SignalSpy { id: opened; signalName: "openRequested" }
        function test_offline_episode_context() {
            api.rows = [3,1,2].map(n => ({
                world:"theatre", kind:"episode", itemKind:"episode", seriesTitle:"Example",
                id:"tmdb:123:1:"+n, season:1, episode:n, missing:n===2
            }))
            api.rows.push({world:"theatre", kind:"movie", itemKind:"film", id:"tmdb:movie:321"})
            page.refresh()
            surface.reload()
            const show = surface.library.find(g => g.type === "series")
            compare(Video.exactDetailId(show), "tmdb:123")
            compare(Video.exactDetailId(surface.library.find(g=>g.type==="movie")), "tmdb:movie:321")
            opened.target = page
            opened.clear()
            surface.launch(show.rows[1])
            compare(opened.count, 1)
            const context = opened.signalArguments[0][0].playbackContext
            compare(context.episodeIndex, 1)
            compare(context.episodeQueue.map(r=>r.id), ["tmdb:123:1:1","tmdb:123:1:3"])
            verify(!show.rows[1].playbackContext)
        }
        function test_wall_visibility_excludes_other_download_surfaces() {
            surface.navigate("home")
            verify(!page.downloadedWallVisible)
            surface.navigate("wall")
            verify(page.downloadedWallVisible)
            page.managing = true
            verify(!page.downloadedWallVisible)
            page.managing = false
            verify(page.downloadedWallVisible)
            surface.navigate("remove",surface.library[0])
            verify(!page.downloadedWallVisible)
            surface.back()
            verify(page.downloadedWallVisible)
            surface.navigate("list")
            verify(!page.downloadedWallVisible)
            surface.navigate("transfer",surface.waiting[0])
            verify(!page.downloadedWallVisible)
        }
        function test_click_downloaded_and_return() {
            const wall = findChild(page, "downloadsWall")
            const list = findChild(page, "downloadsTransfers")
            waitForRendering(page)
            mouseClick(wall, wall.width / 2, wall.height / 2)
            tryCompare(surface, "mode", "wall")
            mouseClick(list, list.width / 2, list.height / 2)
            tryCompare(surface, "mode", "list")
        }
        function test_mixed_and_removal() {
            compare(surface.library.length,1)
            const g=surface.library[0]
            compare(g.sub,"1 volume · 1 chapter")
            compare(Media.titleKey({id:"tankoban:mal%3A1:volume:8",itemKind:"volume",world:"tankoban"}),g.key)
            surface.navigate("wall")
            surface.navigate("remove",g)
            surface.changeSelection(g.rows[0])
            surface.removeCopies(false)
            compare(api.removed.length,0)
            page.runConfirmedAction()
            compare(api.removed,[g.rows[0].id])
            compare(surface.library[0].rows.length,1)
            surface.removeCopies(true)
            page.runConfirmedAction()
            compare(api.removed.length,2)
            compare(api.rows[0].id,"item2")
        }
        function test_refused_removal_explains_why() {
            api.refusal = "This album folder is outside the Vinyl download area."
            const group = surface.library[0]
            surface.navigate("remove",group)
            surface.changeSelection(group.rows[0])
            surface.removeCopies(false)
            page.runConfirmedAction()
            compare(page.mutationMessage,api.refusal)
            compare(surface.current.rows.length,2)
        }
        function test_changed_copy_is_not_removed() {
            surface.navigate("remove",surface.library[0])
            surface.removeCopies(true)
            api.rows = api.rows.map(r=>Object.assign({},r,{addedAt:99}))
            page.runConfirmedAction()
            compare(api.removed.length,0)
            verify(page.mutationMessage.length>0)
        }
        function test_queue_and_back() {
            compare(surface.waiting.length,1)
            const g=surface.waiting[0]
            surface.navigate("list")
            surface.navigate("transfer",g)
            surface.promote(g.rows)
            compare(api.promoted,["video:1","video:2","video:3"])
            api.promoted=[]
            surface.promote([g.rows[1]])
            compare(api.promoted,["video:2"])
            verify(page.requestEscape())
            compare(surface.mode,"list")
            verify(page.requestEscape())
            compare(surface.mode,"home")
        }
        function test_theatre_local_only() {
            api.available = [{kind:"episode",id:"a",missing:true},{kind:"episode",id:"b"}]
            api.queueRevision++
            filter.selected=true
            filter.reconcile()
            compare(filter.localRows.length,1)
            compare(series.activeSeason,2)
            api.available=[]
            api.queueRevision++
            tryCompare(filter,"selected",false)
            compare(filter.filtering,false)
        }
    }
}
