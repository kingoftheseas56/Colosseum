import QtQuick
import "__VINYL__" as Vinyl

Window {
    id: test
    width: 360
    height: 240
    // No provider or music request leaves the fixture.
    QtObject {
        id: catalogue
        signal completed(string lane, int requestId, var data, string error)
        signal profileLeaving()
        signal profileEntered()
        signal checkpointRequested()
        signal shuttingDown()
        property int issued: 0
        property int plays: 0
        property int prepared: 0
        function request(lane: string, op: string, key: string): int {
            const id = ++issued
            if (lane === "play" || lane === "prepare-next") {
                const warm = lane === "prepare-next"
                if (warm) prepared++
                else plays++
                Qt.callLater(() => completed(lane, id, {trackId:key, url:"__SILENCE__", provider:warm ? "torrent" : "youtube"}, ""))
            }
            return id
        }
        function cancel(lane: string): void {}
        function setAlbums(albums) {}
    }
    QtObject {
        id: store
        property var saved
        function recent(kind, count) { return [] }
        function recordSilent(entry) { saved = entry }
    }
    Vinyl.VinylLiveSession {
        id: session
        deferInitialRestore: true
        source: catalogue
        collectionStore: null
        progressStore: store
        activitySink: null
        // Hosted desktops may have no sound device. Keep mpv decoding the WAV
        // and driving its own clock, as in the installed audiobook check.
        onPlayerChanged: {
            if (Qt.platform.os !== "android" && session.player)
                session.player.setProperty("ao", "null")
        }
    }
    property var player
    function row(key) {
        const track = {id:key, videoId:"qa_track_00", title:key, available:true, seconds:35}
        return {trackId:key, track, discIndex:0, trackIndex:0, seconds:35,
                edition:{id:"test:" + key, origin:"youtube-music", discs:[[track]], sourceAlbum:{tracks:[track]}}}
    }
    function check(condition, name) {
        if (!condition) throw Error(name)
    }
    Timer {
        interval: 250
        running: true
        onTriggered: {
            try {
                check(VinylLiveEnabled, "Vinyl is disabled")
                if (Qt.platform.os !== "android")
                    check(FeriaLiveEnabled === false, "Feria must stay disabled")
                const album = {id:"large", title:"Queue", artists:["Fixture"], origin:"local",
                               manifestPath:"/colosseum-qa.vinyl.json", tracks:[]}
                for (let i = 0; i < 1000; ++i)
                    album.tracks.push({id:"track:" + i, title:"Track " + i, seconds:60})
                session.playSongs(album.tracks.map((t,i) => ({album, track:t, index:i})), false)
                session.snapshot()
                const saved = store.saved
                const resume = saved.resume
                check(session.queue.length === 1000 && session.queue[0].edition === session.queue[999].edition, "shared edition")
                check(session.queue[999].track.id === "track:999", "queue order")
                check(resume.rows.length === 1000 && resume.editionTable.length === 1, "edition table")
                check(resume.rows.every(r => r.edition === undefined && r.track === undefined), "row contents")
                check(JSON.stringify(resume).length < 1000000, "checkpoint size")
                session.clearQueue()
                session.restore(saved)
                check(session.queue.length === 1000 && session.queue[999].track.id === "track:999" && session.paused, "restored queue")
                console.log("INSTALLED_VINYL_OK", session.queue.length, resume.editionTable.length)
                test.player = Array.from(session.data).find(c => c.objectName === "vinylBackendSession")
                check(test.player && player.nextPreparationEnabled && player.nextFromTorrents, "preparation enabled")
                player.mute = true
                check(player.replaceRows([test.row("one"), test.row("two")], 0, false), "admission")
                next.start()
            } catch (e) {
                console.error("INSTALLED_VINYL_FAILED", e, e.stack)
                Qt.exit(3)
            }
        }
    }
    Timer {
        id: next
        interval: 100
        repeat: true
        property int elapsed: 0
        property bool switched: false
        onTriggered: {
            if (++elapsed > 300 || player.error) {
                console.error("INSTALLED_NEXT_FAILED", catalogue.plays, catalogue.prepared, player.error, player.loaded, player.position, JSON.stringify(player.preparationState))
                Qt.exit(4)
            } else if (!switched && player.preparationState.ready && player.loaded) {
                switched = true
                player.next(1)
            } else if (switched && player.activeIndex === 1 && player.loaded && player.sourceKind === "torrent" && player.position > 0.25) {
                if (Qt.platform.os !== "android")
                    console.log("INSTALLED_AUDIO_OUTPUT", session.player.getProperty("current-ao"))
                const ok = player.preparationState.hits === 1 && catalogue.plays === 1 && catalogue.prepared === 1
                console.log("INSTALLED_NEXT", ok, catalogue.plays, catalogue.prepared, player.preparationState.hits)
                player.shutdown()
                Qt.exit(ok ? 0 : 5)
            }
        }
    }
}
