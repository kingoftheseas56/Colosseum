pragma ComponentBehavior: Bound
import QtQuick

// One user action can select several tabs. Each page must still authorize
// its own close through the deck's ordinary beforeunload and identity checks.
QtObject {
    id: queue
    required property var deck
    property var batch: null
    readonly property bool busy: batch !== null

    function choices(records, keep, kind) {
        const anchor = records.findIndex(row => row.id === keep)
        if (anchor < 0) return []
        const target = records[anchor].target
        return records.filter((row, index) => {
            if (row.id === keep || row.target.pinned
                    || !!row.target.privateBrowsing !== !!target.privateBrowsing) return false
            if (kind === "others") return true
            if (kind === "right") return index > anchor
            if (kind !== "duplicates" || target.providerId !== row.target.providerId) return false
            return /^https?:\/\//i.test(target.url) && target.url === row.target.url
        })
    }
    function available() {
        return deck.sessions.browsers().filter(row => {
            const entry = deck.entries[row.id]
            return entry && entry.browser && !entry.hostWindow && !entry.fullSizeHost && !entry.retiring
        })
    }
    function snapshot(row) {
        const entry = deck.entries[row.id]
        return {id: row.id, url: row.target.url, document: entry.browser.navigationGeneration,
                host: row.browserIdentity.hostGeneration}
    }
    function current(item) {
        const entry = deck.entries[item.id]
        if (!entry || !entry.browser || entry.retiring || entry.closePending || entry.hostWindow || entry.fullSizeHost
                || entry.browser.navigationGeneration !== item.document) return false
        const row = deck.sessions.get(item.id)
        return row.target && row.target.url === item.url && row.browserIdentity.hostGeneration === item.host
    }
    function start(keep, kind) {
        if (busy || !deck.ready || deck.embeddedConsent) return false
        const rows = available()
        const selected = choices(rows, keep, kind)
        if (!selected.length) return false
        const anchor = snapshot(rows.find(row => row.id === keep))
        const pending = selected.map(snapshot).reverse()
        if (selected.some(row => row.id === deck.sessions.activeId) && !deck.activate(keep)) return false
        batch = {anchor: anchor, pending: pending, kind: kind, activeId: deck.sessions.activeId, waiting: ""}
        advance()
        return true
    }
    function advance() {
        const job = batch
        if (!job) return
        if (!deck.ready || deck.sessions.activeId !== job.activeId || !current(job.anchor)) {
            batch = null
            return
        }
        if (job.waiting) {
            const last = deck.entries[job.waiting]
            if (last) {
                const close = last.closeController
                // A rejection can take time to reach the renderer. Once the
                // user chooses Stay there must be no next request.
                if (!close || !close.pending || close.awaitingRejection || close.cancellationRequested || close.failure)
                    batch = null
                return
            }
            job.waiting = ""
        }
        if (!job.pending.length) { batch = null; return }
        const target = job.pending.shift()
        // Never target new tabs or tabs that navigated, moved to a different
        // host, were pinned or moved outside this command while consent was up.
        if (!current(target) || !choices(available(), job.anchor.id, job.kind).some(row => row.id === target.id)) {
            batch = null
            return
        }
        job.waiting = target.id
        if (!deck.closeTab(target.id)) batch = null
    }
    function schedule(id) {
        if (batch && (!id || batch.waiting === id)) Qt.callLater(advance)
    }
    readonly property Connections observer: Connections {
        target: queue.deck
        function onReadyChanged() { if (!queue.deck.ready) queue.batch = null }
    }
}
