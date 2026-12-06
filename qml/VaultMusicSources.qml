import QtQuick

QtObject {
    id: root
    property var source: null
    property var pending: null
    property int requestId: -1
    readonly property string lane: "vault-music"
    readonly property bool busy: pending !== null
    signal matched(string groupKey, var album, var copies)
    onSourceChanged: cancel()

    function cancel() {
        if (pending && source) source.cancel(lane)
        pending = null
        requestId = -1
        deadline.stop()
    }

    function normalized(value) {
        return String(value || "").normalize("NFC").trim().replace(/\s+/g, " ").toLowerCase()
    }

    function findAlbum(groupKey, title, artist, tracks) {
        cancel()
        if (!source || !normalized(title) || !normalized(artist) || !tracks || tracks.length < 2
                || (title + " " + artist).length > 300) return
        const slots = new Map()
        for (const track of tracks) {
            const slot = track.disc + ":" + track.number
            slots.set(slot, slots.has(slot) ? null : track)
        }
        for (const [slot, track] of slots)
            if (!track) slots.delete(slot)
        if (slots.size < 2) return
        pending = {key: groupKey, title: normalized(title), artist: normalized(artist),
                   query: title + " " + artist, slots: slots, candidates: [], pageCount: 0, match: null}
        deadline.restart()
        request("cataloguePage", pending.query, {kind: "albums"})
    }

    function request(operation, value, options) {
        requestId = source.request(lane, operation, value, options)
        if (requestId < 0) cancel()
    }

    function exactCredit(record) {
        return record && ["Album", "EP", "Single"].includes(record.type) && record.origin === "youtube-music"
            && normalized(record.title) === pending.title
            && normalized((record.artists || []).join(" · ")) === pending.artist
    }

    function searchPage(page) {
        if (!page || page.query !== pending.query || page.kind !== "albums" || !Array.isArray(page.records)) {
            cancel()
            return
        }
        for (const record of page.records) {
            if (exactCredit(record) && /^[A-Za-z0-9_-]{1,160}$/.test(record.browseId || "")
                    && !pending.candidates.some(candidate => candidate.browseId === record.browseId))
                pending.candidates.push(record)
        }
        if (pending.candidates.length > 4) { cancel(); return }
        if (page.complete === true) {
            loadNextAlbum()
        } else if (page.nextCursor && ++pending.pageCount < 3) {
            request("cataloguePage", pending.query, {kind: "albums", cursor: page.nextCursor})
        } else {
            cancel()
        }
    }

    function loadNextAlbum() {
        if (pending.candidates.length) {
            pending.candidate = pending.candidates.shift()
            request("album", pending.candidate.browseId, {})
            return
        }
        const key = pending.key
        const match = pending.match
        cancel()
        if (match) matched(key, match.album, match.copies)
    }

    function albumCopies(album) {
        if (!album || album.id !== pending.candidate.id || album.browseId !== pending.candidate.browseId
                || !exactCredit(album) || !Array.isArray(album.tracks) || !album.tracks.length
                || album.complete === false || Number(album.totalTracks) > album.tracks.length
                || Number(album.omittedTracks) > 0 || (album.editions || []).length)
            return null
        const discCounts = new Map()
        const slots = new Set()
        const copies = []
        for (const track of album.tracks) {
            if (!track || !track.id) return null
            const disc = track.disc || 1
            if (!Number.isInteger(disc) || disc < 1
                    || (track.number && (!Number.isInteger(track.number) || track.number < 1))) return null
            const index = discCounts.get(disc) || 0
            discCounts.set(disc, index + 1)
            const slot = disc + ":" + (track.number || (index + 1))
            if (slots.has(slot)) return null
            slots.add(slot)
            const local = pending.slots.get(slot)
            if (!local) continue
            if (!normalized(track.title) || !Number.isFinite(track.seconds) || track.seconds <= 0) continue
            if (normalized(track.title) !== normalized(local.title)
                    || Math.abs(track.seconds - local.seconds) > 2) return []
            copies.push({disc: disc, index: index, trackId: track.id, fileId: local.id})
        }
        for (const slot of pending.slots.keys())
            if (!slots.has(slot)) return []
        // An edition with missing track facts can still be the same release.
        // Do not promote a different candidate while this one stays plausible.
        return copies.length >= 2 ? copies : null
    }

    property Timer deadline: Timer {
        interval: 25000
        onTriggered: root.cancel()
    }

    property Connections replies: Connections {
        target: root.source
        function onCompleted(lane, id, response, failure) {
            if (lane !== root.lane || id !== root.requestId || !root.pending) return
            if (failure) { root.cancel(); return }
            let data
            try {
                data = JSON.parse(JSON.stringify(response || {}))
            } catch (error) {
                root.cancel()
                return
            }
            if (!root.pending.candidate) {
                root.searchPage(data)
                return
            }
            const copies = root.albumCopies(data)
            if (copies === null || (root.pending.match && copies.length >= 2)) {
                root.cancel()
                return
            }
            if (copies.length >= 2) root.pending.match = {album: data, copies: copies}
            root.loadNextAlbum()
        }
        function onProfileLeaving() { root.cancel() }
    }
    Component.onDestruction: cancel()
}
