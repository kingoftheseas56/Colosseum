pragma ComponentBehavior: Bound
import QtQuick

// One user action can select several tabs. Each page must still authorize
// its own close through the deck's ordinary beforeunload and identity checks.
QtObject {
    id: queue
    required property var deck
    property var windowHost: null
    readonly property var owner: windowHost ? windowHost.entry : deck?.activeEntry
    readonly property string selectedId: (windowHost ? windowHost.sessionId : deck?.sessions?.activeId) || ""
    readonly property string workspace: (windowHost ? owner?.workspace : deck?.activeWorkspace) || ""
    property var batch: null
    property int windowSequence: 0
    readonly property bool busy: batch !== null

    // Recompute at every release of the close queue. If the other copy
    // disappeared, moved or navigated while a prompt was up, stop.
    function reviewCopies(records) {
        if (!deck.ready || !deck.activeEntry || !deck.policy) return []
        const groups = new Map()
        const temporary = !!deck.activeEntry.descriptor.privateBrowsing
        for (const row of records) {
            const tab = row.target
            const entry = deck.entries[row.id]
            const page = entry?.browser
            if (!entry || entry.closePending || tab.providerId !== "browser"
                    || temporary !== !!tab.privateBrowsing
                    || !/^https?:\/\//i.test(tab.url) || !deck.policy.canReloadAutomatically(tab.url)
                    || (!entry.deferred && (!page || page.formSubmission || page.adoptingWindowRequest
                        || page.rendererLost || page.loading || page.replacementLoadPending
                        || String(page.url) !== String(tab.url)))) continue
            if (!groups.has(tab.url)) groups.set(tab.url, [])
            const active = row.id === deck.sessions.activeId
            const protectedPage = active || tab.pinned || (page && (page.visible || page.recentlyAudible
                || page.protectContents || page.siteOptions.keepAwake || page.lifecycleBlocked
                || page.fullScreenActive || page.closingSession || page.clearingSession))
            groups.get(tab.url).push({row, protectedPage, rank: active ? 3 : tab.pinned ? 2 : protectedPage ? 1 : 0})
        }
        const result = []
        for (const group of groups.values()) {
            if (group.length < 2) continue
            group.sort((a,b) => b.rank - a.rank || (b.row.browserUseOrder || 0) - (a.row.browserUseOrder || 0))
            const keeper = group[0].row.id
            for (const item of group) {
                const extra = item.row.id !== keeper && !item.protectedPage
                const review = extra ? Object.assign(snapshot(item.row), {keeper}) : null
                result.push(Object.assign({}, item.row, {review}))
            }
        }
        return result
    }
    function closeCopies(picks) {
        if (!picks.length || !deck.ready || !deck.activeEntry || busy) return false
        return start(deck.sessions.activeId, "copies", picks.slice())
    }
    function choices(records, keep, kind, group) {
        const anchor = records.findIndex(row => row.id === keep)
        if (anchor < 0) return []
        const target = records[anchor].target
        if (kind === "copies") {
            return reviewCopies(records).filter(row => row.review && group.some(pick =>
                pick.id === row.id && row.review.keeper === pick.keeper && current(pick)))
        }
        return records.filter((row, index) => {
            if (row.id === keep || row.target.pinned
                    || (row.target.workspace || "") !== (target.workspace || "")
                    || !!row.target.privateBrowsing !== !!target.privateBrowsing) return false
            if (kind === "others") return true
            if (kind === "selected") return group.includes(row.id)
            if (kind === "serviceGroup") return group.ids.includes(row.id)
                && row.target.providerId === group.provider && row.target.tabGroup === group.name
            if (kind === "group") return !!group && row.target.tabGroup === group
                && row.target.providerId === "browser"
            if (kind === "right") return index > anchor
            if (kind !== "duplicates" || target.providerId !== row.target.providerId) return false
            return /^https?:\/\//i.test(target.url) && target.url === row.target.url
        })
    }
    function available() {
        return deck.sessions.browsers().filter(row => {
            if ((row.target.workspace || "") !== workspace) return false
            const entry = deck.entries[row.id]
            return entry && (entry.browser || entry.deferred) && (entry.hostWindow || null) === windowHost
                && !entry.fullSizeHost && !entry.retiring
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
                || (entry.hostWindow || null) !== windowHost || entry.fullSizeHost
                || (entry.browser?.navigationGeneration ?? -1) !== item.document) return false
        const row = deck.sessions.get(item.id)
        return row.target && row.target.url === item.url && (row.target.workspace || "") === item.workspace
            && row.browserIdentity.hostGeneration === item.host
    }
    // A cancelled attempt leaves only its already closed tabs in the list.
    // Retrying starts a new set, even if this is still the same window.
    function windowPosition(id) {
        const job = batch
        if (job?.kind !== "window" || !job.order || job.waiting !== id) return {}
        return {windowSequence: job.sequence, windowAnchor: job.anchorPage,
                windowIndex: job.order.indexOf(id), windowSelected: job.selected === id}
    }
    function closeWindow() {
        if (!windowHost?.live() || busy || !deck.ready) return false
        const rows = available()
        if (!rows.length || rows.some(row => deck.entries[row.id].closePending)) return false
        // Stock Qt can require an opener's creation view until every adopted
        // child is destroyed. Close descendants first, independent of tab order.
        function depth(row) {
            let count = 0
            for (let parent = deck.entries[row.id].creationEntry; parent; parent = parent.creationEntry) ++count
            return count
        }
        for (const row of rows) {
            const source = deck.entries[row.id]
            if (source.liveAdoptedChildren > rows.filter(child => deck.entries[child.id].creationEntry === source).length) {
                windowHost.alert("Close this window’s child windows first.")
                return false
            }
        }
        const order = windowHost.privateMode ? null : rows.map(row => row.id)
        const ordered = rows.slice().reverse().sort((a, b) => depth(b) - depth(a))
        batch = {pending: ordered.map(snapshot), kind:"window", waiting:"",
                 order, selected: selectedId, sequence: ++windowSequence, anchorPage: rows[0].browserIdentity.pageGeneration}
        advance()
        return true
    }
    function closeSelected(ids, service) {
        if (busy || !deck.ready || (!windowHost && deck.embeddedConsent) || !owner || !ids.length) return false
        const privateMode = !!owner.descriptor.privateBrowsing
        const rows = available().filter(row => !!row.target.privateBrowsing === privateMode)
        const selected = rows.filter(row => ids.includes(row.id) && !row.target.pinned)
        if (!selected.length || rows.filter(row => ids.includes(row.id)).length !== ids.length) return false
        if (service && (!service.name || !service.provider || service.provider === "browser"
                || selected.some(row => row.target.providerId !== service.provider
                    || row.target.tabGroup !== service.name))) return false
        const remaining = rows.filter(row => !ids.includes(row.id) || row.target.pinned)
        const keep = remaining.find(row => row.id === selectedId) || remaining[0]
        const id = keep ? keep.id : deck.openWebTab(privateMode, true, "", workspace, windowHost)
        if (!id) return false
        if (service) return start(id, "serviceGroup",
            {ids: ids.slice(), provider: service.provider, name: service.name})
        return start(id, "selected", ids.slice())
    }
    function closeGroup(name) {
        if (!name || busy || !deck.ready || (!windowHost && deck.embeddedConsent) || !owner
                || owner.descriptor.privateBrowsing) return false
        const regular = available().filter(row => !row.target.privateBrowsing)
        const member = row => row.target.providerId === "browser" && row.target.tabGroup === name && !row.target.pinned
        if (!regular.some(member)) return false
        const keep = regular.find(row => row.id === selectedId && !member(row))
            || regular.find(row => !member(row))
        const id = keep ? keep.id : deck.openWebTab(false, false, "", workspace, windowHost)
        return !!id && start(id, "group", name)
    }
    function start(keep, kind, group) {
        if (busy || !deck.ready || (!windowHost && deck.embeddedConsent)) return false
        const rows = available()
        const selected = choices(rows, keep, kind, group)
        if (!selected.length || (kind === "copies" && selected.length !== group.length)) return false
        const pending = selected.map(snapshot).reverse()
        if (selected.some(row => row.id === selectedId)
                && !(windowHost ? windowHost.selectTab(keep) : deck.activate(keep))) return false
        const anchor = snapshot(rows.find(row => row.id === keep))
        batch = {anchor, pending, kind, group, activeId: selectedId, waiting: ""}
        advance()
        return true
    }
    function advance() {
        const job = batch
        if (!job) return
        // An explicitly selected set does not depend on the *document* in
        // the surviving tab. A new blank or deferred keeper can start loading
        // while we wait for the first close. Every target still must match.
        const explicit = job.kind === "selected" || job.kind === "serviceGroup"
        const wholeWindow = job.kind === "window"
        const anchor = explicit ? deck.entries[job.anchor.id] : null
        const validKeeper = wholeWindow ? !!windowHost?.live() : explicit
            ? !!(anchor && !anchor.retiring && !anchor.closePending && (anchor.hostWindow || null) === windowHost && !anchor.fullSizeHost
                && deck.sessions.browserIdentity(job.anchor.id).hostGeneration === job.anchor.host)
            : current(job.anchor)
        if (!deck.ready || !validKeeper || (!windowHost && selectedId !== job.activeId)
                || (!wholeWindow && workspace !== job.anchor.workspace)) {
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
        const target = job.pending[0]
        // Never target new tabs or tabs that navigated, moved to a different
        // host, were pinned or moved outside this command while consent was up.
        if (!current(target) || (!wholeWindow && !choices(available(), job.anchor.id, job.kind, job.group)
                .some(row => row.id === target.id))) {
            batch = null
            return
        }
        if (wholeWindow && deck.entries[target.id].liveAdoptedChildren) return
        job.pending.shift()
        job.waiting = target.id
        if (!deck.closeTab(target.id)) batch = null
    }
    function schedule(id) {
        if (batch && (!id || batch.waiting === id)) Qt.callLater(advance)
    }
    readonly property Connections observer: Connections {
        target: queue.deck
        function onReadyChanged() { if (!queue.deck.ready) queue.batch = null }
        function onPresentationRevisionChanged() { if (queue.windowHost) queue.schedule("") }
    }
}
