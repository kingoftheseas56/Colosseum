import QtQuick
import QtTest
import "../../qml/LiteraryUniverseData.js" as Literary
import "../../qml/UniverseAudio.js" as Audio

TestCase {
    name: "WizardingDexterSongs"

    function test_musicItems_data() {
        return [
            { tag: "main-title", id: "KWnhuDZMkuc", kind: "song" },
            { tag: "main-title-remix", id: "76RD456vU7I", kind: "song" },
            { tag: "blood-theme", id: "4yMX84KyfKM", kind: "song" },
            { tag: "blood-variations", id: "MvB89DjM7k8", kind: "song" },
            { tag: "blood-alaska-remix", id: "StMTBpPIgrg", kind: "song" },
            { tag: "ice-truckers", id: "5atZk-a5jBk", kind: "song" },
            { tag: "resurrection-blood", id: "lTPdLyhchZo", kind: "song" },
            { tag: "draw-the-circle-single", id: "MPREb_TEX2udedmaS", kind: "album" },
            { tag: "season-1-album", id: "MPREb_8QE5P1x2cav", kind: "album" },
            { tag: "season-6-album", id: "MPREb_gxETb363h67", kind: "album" },
            { tag: "new-blood-album", id: "MPREb_xYJF38JJs56", kind: "album" },
            { tag: "resurrection-album", id: "MPREb_KAEnb7dRu4O", kind: "album" }
        ]
    }

    function musicItems() {
        const profile = Literary.profiles.Dexter
        return profile.albums.concat(profile.shelves.reduce((items, shelf) =>
            items.concat(shelf.items.filter(item => item.medium === "music")), []))
    }

    function test_inventory() {
        const profile = Literary.profiles.Dexter
        compare(profile.shelves.find(s => s.key === "songs").items.length, 7)
        compare(profile.shelves.find(s => s.key === "score-releases").items.length, 1)
        const items = musicItems()
        compare(items.length, 12)
        compare(new Set(items.map(item => item.id)).size, 12)
        for (const item of items) {
            verify(/^[A-Za-z0-9_-]{11}$/.test(item.videoId || "")
                || /^MPREb_[A-Za-z0-9_-]+$/.test(item.browseId || ""), item.title)
            verify(Audio.vinylItem(item) !== null, item.title)
        }
    }

    function test_musicItems(row) {
        const item = musicItems().find(i => i.id === row.id)
        verify(item !== undefined, row.tag)
        verify(Array.isArray(item.artists) && item.artists.length > 0, row.tag)
        verify(/^saga\//.test(item.cover), row.tag)
        const target = Audio.vinylItem(item)
        verify(target !== null, row.tag)
        compare(target.destination.provider, "youtube-music")
        compare(target.destination.kind, row.kind)
        compare(target.destination.providerId, row.id)
        if (row.kind === "song") {
            compare(item.videoId, row.id)
            verify(!item.browseId, "a browseId would override the exact song route")
            compare(target.trackIndex, 0)
            compare(target.playOnOpen, true, "a Universe song opens playing")
            compare(target.record.type, "Song")
            compare(target.record.origin, "youtube-music")
            compare(target.record.title, item.title)
            compare(target.record.cover, item.cover)
            compare(target.record.tracks.length, 1)
            compare(target.record.tracks[0].videoId, row.id)
            compare(target.record.tracks[0].title, item.title)
            compare(target.record.tracks[0].artists, item.artists)
        } else {
            compare(item.browseId, row.id)
            compare(target.playOnOpen, undefined, "soundtrack albums stay browse-only")
        }
    }
}
