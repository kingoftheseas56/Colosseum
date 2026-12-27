pragma ComponentBehavior: Bound
import QtQuick

// One user action can select several tabs. Each page must still authorize
// its own close through the deck's ordinary beforeunload and identity checks.
QtObject {
    id: queue
    required property var deck
    property var batch: null
    readonly property bool busy: batch !== null

    function choices(records, keep, kind, group) {
        const anchor = records.findIndex(row => row.id === keep)
        if (anchor < 0) return []
        const target = records[anchor].target
        return records.filter((row, index) => {
            if (row.id === keep || row.target.pinned
                    || (row.target.workspace || "") !== (target.workspace || "")
                    || !!row.target.privateBrowsing !== !!target.privateBrowsing) return false
            if (kind === "others") return true
            if (kind === "selected") return group.includes(row.id)
            if (kind === "group") return !!group && row.target.tabGroup === group
                && row.target.providerId === "browser"
            if (kind === "right") return index > anchor
            if (kind !== "duplicates" || target.providerId !== row.target.providerId) return false
            return /^https?:\/\//i.test(target.url) && target.url === row.target.url
        })
    }
    function available() {
        return deck.sessions.browsers().filter(row => {
            if ((row.target.workspace || "") !== (deck.activeWorkspace || "")) return false
            const entry = deck.entries[row.id]
            return entry && (entry.browser || entry.deferred) && !entry.hostWindow && !entry.fullSizeHost && !entry.retiring
        })
    }
    function snapshot(row) {
        const entry = deck.entries[row.id]
        return {id: row.id, url: row.target.url, workspace: row.target.workspace || "",
                document: entry.browser?.navigationGeneration ?? -1,
                host: row.browserIdentity.hostGeneration}
    }
    function current(item) {
        const entry = deck.entries[item.id]
        if (!entry || (!entry.browser && !entry.deferred) || entry.retiring || entry.closePending
                || entry.hostWindow || entry.fullSizeHost
                || (entry.browser?.navigationGeneration ?? -1) !== item.document) return false
        const row = deck.sessions.get(item.id)
        return row.target && row.target.url === item.url && (row.target.workspace || "") === item.workspace
            && row.browserIdentity.hostGeneration === item.host
    }
    function closeSelected(ids) {
        if (busy || !deck.ready || deck.embeddedConsent || !deck.activeEntry || !ids.length) return false
        const privateMode = !!deck.activeEntry.descriptor.privateBrowsing
        const rows = available().filter(row => !!row.target.privateBrowsing === privateMode)
        const selected = rows.filter(row => ids.includes(row.id) && !row.target.pinned)
        if (!selected.length || rows.filter(row => ids.includes(row.id)).length !== ids.length) return false
        const remaining = rows.filter(row => !ids.includes(row.id) || row.target.pinned)
        const keep = remaining.find(row => row.id === deck.sessions.activeId) || remaining[0]
        const id = keep ? keep.id : deck.openWebTab(privateMode, true)
        return !!id && start(id, "selected", ids.slice())
    }
    function closeGroup(name) {
        if (!name || busy || !deck.ready || deck.embeddedConsent || !deck.activeEntry
                || deck.activeEntry.descriptor.privateBrowsing) return false
        const regular = available().filter(row => !row.target.privateBrowsing)
        const member = row => row.target.providerId === "browser" && row.target.tabGroup === name && !row.target.pinned
        if (!regular.some(member)) return false
        const keep = regular.find(row => row.id === deck.sessions.activeId && !member(row))
            || regular.find(row => !member(row))
        const id = keep ? keep.id : deck.openWebTab(false, false)
        return !!id && start(id, "group", name)
    }
    function start(keep, kind, group) {
        if (busy || !deck.ready || deck.embeddedConsent) return false
        const rows = available()
        const selected = choices(rows, keep, kind, group)
        if (!selected.length) return false
        const pending = selected.map(snapshot).reverse()
        if (selected.some(row => row.id === deck.sessions.activeId) && !deck.activate(keep)) return false
        const anchor = snapshot(rows.find(row => row.id === keep))
        batch = {anchor, pending, kind, group, activeId: deck.sessions.activeId, waiting: ""}
        advance()
        return true
    }
    function advance() {
        const job = batch
        if (!job) return
        // An explicitly selected set does not depend on the *document* in
        // the surviving tab. A new blank or deferred keeper can start loading
        // while we wait for the first close. Every target still must match.
        const anchor = job.kind === "selected" ? deck.entries[job.anchor.id] : null
        const validKeeper = job.kind === "selected"
            ? !!(anchor && !anchor.retiring && !anchor.closePending && !anchor.hostWindow && !anchor.fullSizeHost
                && deck.sessions.browserIdentity(job.anchor.id).hostGeneration === job.anchor.host)
            : current(job.anchor)
        if (!deck.ready || deck.sessions.activeId !== job.activeId || !validKeeper
                || (deck.activeWorkspace || "") !== job.anchor.workspace) {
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
        if (!current(target) || !choices(available(), job.anchor.id, job.kind, job.group).some(row => row.id === target.id)) {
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
