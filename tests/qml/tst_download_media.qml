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
        property var retried: []
        function retry(w,id) { retried = retried.concat([id]) }
        property var dismissed: []
        function dismissFailure(w,id) { dismissed = dismissed.concat([id]) }
        property var removed: []
        property string refusal: ""
        property var promoted: []
        property var paused: []
        property var resumed: []
        property var cancelled: []
        function pause(w,id) { paused = paused.concat([id]) }
        function resume(w,id) { resumed = resumed.concat([id]) }
        function cancel(w,id) { cancelled = cancelled.concat([id]); return true }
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
    QtObject {
        id: audio
        property var live: []
        property var saved: []
        property var cancelled: []
        function musicJobs(scope) { return live }
        function downloadedMusic(scope) { return saved }
        function retryJob(id) { api.retried = api.retried.concat([id]) }
        function activeDownloads() { return live }
        function downloadedAudiobooks() { return saved }
        function downloadedAlbums() { return saved }
        function cancelDownload(id,scope) { cancelled = cancelled.concat([id]) }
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
            audio.live = []
            audio.saved = []
            audio.cancelled = []
            api.retried = []
            api.dismissed = []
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
            tryCompare(surface, "mode", "home")
        }
        function test_phone_touch_targets_data() {
            return [{ tag: "320", width: 320 }, { tag: "360", width: 360 }]
        }
        function test_phone_touch_targets(data) {
            api.paused = []
            api.resumed = []
            api.cancelled = []
            page.anchors.fill = null
            page.width = data.width
            page.height = host.height
            compare(surface.width, data.width)
            waitForRendering(surface)

            function target(name) {
                const item = findChild(surface, name)
                verify(item && item.visible, name)
                verify(item.width >= 44 && item.height >= 44, name)
                const origin = item.mapToItem(surface, 0, 0)
                verify(origin.x >= 0 && origin.x + item.width <= surface.width,
                       name + " at " + origin.x + " with width " + item.width)
                return item
            }
            function tap(item, x) {
                const y = item.height / 2
                touchEvent(surface).press(0, item, x, y).commit().release(0, item, x, y).commit()
            }

            const transfers = target("downloadsTransfers")
            const downloaded = target("downloadsWall")
            tap(downloaded, downloaded.width / 2)
            tryCompare(surface, "mode", "wall")
            waitForRendering(surface)
            for (const world of ["All", "Tankoban", "Biblio", "Theatre", "Vinyl"])
                target("downloadFilter_" + world)
            const vinyl = target("downloadFilter_Vinyl")
            tap(vinyl, vinyl.width / 2)
            tryCompare(surface, "filter", "vinyl")
            tap(transfers, transfers.width / 2)
            tryCompare(surface, "mode", "home")

            const id = "tt1234:1:1"
            page.jobs = api.activeJobs().map(r => Object.assign({}, r, {
                state: "downloading", canPause: true, received: 1, total: 10
            }))
            surface.navigate("transfer", surface.running[0])
            waitForRendering(surface)
            const bannerPause = target("bannerPauseResume")
            const bannerCancel = target("bannerCancel")
            const bannerCancelX = bannerCancel.mapToItem(bannerPause, 0, 0).x
            verify(bannerCancelX - bannerPause.width >= 10)
            const rowBody = findChild(surface, "transferItem_" + id)
            const pauseResume = target("pauseResume_" + id)
            const cancel = target("dismiss_" + id)
            const rowActionY = pauseResume.mapToItem(rowBody, 0, 0).y
            verify(rowActionY >= rowBody.height)
            const cancelX = cancel.mapToItem(pauseResume, 0, 0).x
            verify(cancelX - pauseResume.width >= 10)

            tap(pauseResume, pauseResume.width - 3)
            tryCompare(api, "paused", [id])
            verify(!page.confirmationOpen)
            page.jobs = page.jobs.map(r => Object.assign({}, r, {
                state: "paused", canPause: false, canResume: true
            }))
            tryCompare(pauseResume, "accessibleName", "Resume")
            tap(pauseResume, pauseResume.width / 2)
            tryCompare(api, "resumed", [id])
            verify(!page.confirmationOpen)

            tap(cancel, 3)
            tryCompare(page, "confirmationOpen", true)
            compare(api.cancelled, [])
            page.runConfirmedAction()
            compare(api.cancelled, [id])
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
        function test_transfer_progress_keeps_focus() {
            page.jobs = api.activeJobs().map(r=>Object.assign({},r,{state:"downloading",received:1,total:100}))
            surface.navigate("transfer",surface.running[0])
            const item = findChild(surface,"transferItem_tt1234:1:1")
            verify(item)
            item.forceActiveFocus()
            verify(item.activeFocus)
            page.jobs = page.jobs.map(r=>Object.assign({},r,{received:2}))
            wait(30)
            compare(findChild(surface,"transferItem_tt1234:1:1"),item)
            verify(item.activeFocus)
            compare(item.parent.row.received,2)
            page.jobs = page.jobs.slice(0,1)
            wait(10)
            verify(findChild(surface,"transferItem_tt1234:1:3"))
            page.jobs = []
            wait(10)
            verify(!surface.current)
        }
        function test_scroll_loads_distant_downloads() {
            const scroll = surface.children.find(c => c instanceof Flickable)
            verify(scroll)
            page.jobs = Array.from({length:24}, (_,i) => Object.assign({},api.activeJobs()[0],
                {id:"tt1234:1:"+(i+1),episode:i+1}))
            surface.navigate("transfer",surface.waiting[0])
            wait(50)
            const first = findChild(surface,"transferItem_tt1234:1:1")
            verify(first)
            first.forceActiveFocus()
            verify(!findChild(surface,"transferItem_tt1234:1:24"))
            scroll.contentY = scroll.contentHeight - scroll.height
            tryVerify(() => !!findChild(surface,"transferItem_tt1234:1:24"))
            verify(first.activeFocus)
            api.rows = Array.from({length:100}, (_,i) => Object.assign({},api.rows[0],
                {id:"i"+i,seriesId:"mal:"+String(100+i)}))
            page.refresh()
            surface.navigate("wall")
            compare(surface.shown.length,100)
            wait(50)
            const last = "continueTile_world_manga_mal:199"
            verify(!findChild(surface,last))
            scroll.contentY = scroll.contentHeight - scroll.height
            tryVerify(() => !!findChild(surface,last))
            scroll.contentY = 0
            tryVerify(() => !!findChild(surface,"continueTile_world_manga_mal:100"))
        }
        function test_auto_wall_back() {
            wait(10)
            page.jobs = []
            surface.initialize()
            compare(surface.mode,"wall")
            surface.navigate("remove",surface.library[0])
            verify(page.requestEscape())
            compare(surface.mode,"wall")
            verify(!page.requestEscape())
            surface.navigate("list")
            verify(page.requestEscape())
            compare(surface.mode,"wall")
        }
        function test_retry_all_failed_siblings() {
            page.jobs = api.activeJobs().map(r=>Object.assign({},r,
                r.episode===1 ? {state:"downloading"} : {state:"failed",canRetry:true}))
            surface.navigate("list")
            const button = findChild(surface,"retry_show:tt1234")
            verify(button && button.visible)
            mouseClick(button,button.width/2,button.height/2)
            compare(api.retried,["tt1234:1:2","tt1234:1:3"])
        }
        function test_dismiss_failed_from_the_list() {
            page.jobs = api.activeJobs().map(r=>Object.assign({},r,
                r.episode===1 ? {state:"downloading"} : {state:"failed",canRetry:true,canCancel:false,canDismiss:true}))
            surface.navigate("list")
            const button = findChild(surface,"dismiss_show:tt1234")
            verify(button && button.visible)
            mouseClick(button,button.width/2,button.height/2)
            compare(api.dismissed,["tt1234:1:2","tt1234:1:3"])
        }
        function test_dismiss_failed_from_the_banner() {
            page.jobs = [Object.assign({},api.activeJobs()[0],{state:"failed",canRetry:true,canCancel:false,canDismiss:true})]
            tryVerify(() => findChild(surface,"featuredDismiss")?.visible === true)
            const button = findChild(surface,"featuredDismiss")
            waitForRendering(surface)
            mouseClick(button,button.width/2,button.height/2)
            compare(api.dismissed,["tt1234:1:3"])
        }
        function test_album_owns_failed_queued_and_saved_tracks() {
            page.jobs = []
            page.musicProfileScope = "owner"
            page.vinylMusicApi = audio
            audio.live = [7,1,5].map(n=>({kind:"music",id:"song"+n,title:"Song "+n,
                albumId:"edition",albumTitle:"Album",trackIndex:n,state:n===1?"queued":"failed"}))
            page.vnRefresh()
            compare(surface.transfers.length,1)
            compare(surface.waiting.length,0)
            const album = surface.running[0]
            compare(album.title,"Album")
            compare(album.sub,"3 tracks · 2 failed · 1 queued")
            compare(album.rows.map(r=>r.trackIndex),[1,5,7])
            surface.navigate("transfer",album)
            wait(60)
            compare(findChild(surface,"vinylTrackRow_1").artistLine,"Queued")
            const retry = findChild(surface,"songAction_song5")
            verify(retry && retry.visible)
            retry.triggered()
            compare(api.retried,["song5"])
            audio.live = audio.live.map(r=>Object.assign({},r,{state:"queued"}))
            page.vnRefresh()
            compare(surface.waiting.length,1)
            compare(surface.running.length,0)
            audio.saved = [3,0].map(n=>({id:"done"+n,kind:"music",title:"Track "+n,
                music:{album:{id:"edition",title:"Album"},trackIndex:n}}))
            page.vnRefresh()
            surface.reload()
            compare(surface.completed.title,"Album")
            compare(surface.completed.rows.map(r=>r.trackIndex),[0,3])
            compare(surface.completed.sub,"2 tracks")
            compare(surface.albumRows.map(item=>item.row.trackIndex),[0,1,3,5,7])
            compare(surface.albumRows.map(item=>item.settled),[true,false,true,false,false])
            compare(Media.titleKey({world:"vinyl",albumEditionId:"edition",id:"torrent"}),album.key)
            verify(Media.titleKey({world:"vinyl",albumId:"different",albumTitle:"Album"})!==album.key)
        }
        function test_audio_matches_work_and_keeps_cover() {
            page.audiobooksApi = audio
            audio.live = [{id:"a1",workId:"work",title:"Shared",coverUrl:Qt.resolvedUrl("../../assets/icons/manga.svg").toString(),state:"queued"}]
            audio.saved = [{id:"a2",recordingKey:"a2",workId:"work",title:"Shared",local:true}]
            page.abRefresh()
            surface.reload()
            const g = surface.transfers.find(x=>x.world==="audio")
            compare(g.cover,Qt.resolvedUrl("../../assets/icons/manga.svg").toString())
            surface.navigate("transfer",g)
            compare(surface.completed?.rows[0].id,"a2")
            audio.live = [Object.assign({},audio.live[0],{workId:"other"})]
            page.abRefresh()
            surface.navigate("transfer",surface.transfers.find(x=>x.world==="audio"))
            verify(!surface.completed)
        }
        function test_featured_art_fallback() {
            const local = Qt.resolvedUrl("../../assets/icons/manga.svg").toString()
            page.jobs = [Object.assign({},api.activeJobs()[0],{state:"downloading",
                art:"file:///missing-download-art.jpg",localArt:local})]
            surface.navigate("home")
            const hero = findChild(surface,"downloadTitleArt")
            verify(hero)
            tryCompare(hero,"artSource",local)
            compare(String(findChild(surface,"downloadTitlePoster").source),"")
        }
        function test_exact_edition_only() {
            const r = {world:"biblio",id:"ABCD",editionTransport:"books",title:"Shared"}
            const saved = {key:"book:audioWork:w",world:"biblio",rows:[Object.assign({},r,{itemKind:"edition"})]}
            compare(Media.savedGroup([saved],{key:Media.titleKey(r),world:"biblio"}),saved)
            verify(!Media.savedGroup([saved],{key:"book:edition:torrent:abcd",world:"biblio"}))
            compare(Media.titleKey(r),"book:edition:books:abcd")
            verify(Media.titleKey(Object.assign({},r,{editionTransport:"torrent"}))!==Media.titleKey(r))
            verify(Media.titleKey({world:"biblio",id:"def",title:"Shared"})!==Media.titleKey(r))
            compare(Media.titleKey({world:"vinyl",id:"v",albumId:"album",groupKey:"other"}),"vinyl:album")
        }
        function test_cancel_rechecks_group_data() {
            return [{tag:"album",world:"vinyl"},{tag:"audiobook",world:"audio"}]
        }
        function test_cancel_rechecks_group(data) {
            const isAudio=data.world==="audio"
            page.musicProfileScope="owner"
            if (isAudio) page.audiobooksApi=audio
            else page.vinylApi=audio
            audio.live=["a","b","c","d"].map(id=>({id:id,jobToken:id,albumId:"album",workId:"work",
                profileScope:"owner",title:"Same",state:id==="d"?"failed":"queued"}))
            page.abRefresh()
            page.refreshVinylJobs()
            const g=surface.transfers.find(x=>x.world===data.world)
            compare(g.rows.length,4)
            surface.cancel(g.rows,g.title)
            compare(audio.cancelled,[])
            audio.live=audio.live.map(r=>r.id==="b"?Object.assign({},r,{jobToken:"replacement"}):r)
            audio.live.push({id:"new",workId:"work",albumId:"album",state:"queued"})
            page.runConfirmedAction()
            compare(audio.cancelled.slice().sort(),["a","c"])
            verify(page.mutationMessage.length>0)
            if (!isAudio) {
                surface.cancel(g.rows,g.title)
                page.musicProfileScope="other"
                page.runConfirmedAction()
                compare(audio.cancelled.slice().sort(),["a","c"])
            }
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
