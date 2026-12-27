.pragma library

// ApplicationWorld only. The renderer keeps the database names, cache
// keys and registrations. All the panel receives is a count per category,
// a storage estimate and the result of the requested operation.
var inspect = `((origin, token, selected) => {
    const current = globalThis.__feriaSiteStorage
    const removing = selected.length > 0
    if (self !== top || !/^https?:$/.test(location.protocol)
        || new URL(origin).origin !== location.origin || self.origin !== location.origin) return false
    // A clear requires the original read in this exact document. Even a
    // reload to the same URL must require another review.
    if (removing && (!current || current.token !== token ||
        current.owner !== document || !current.result)) return false
    const state = {owner:document, token:token}
    globalThis.__feriaSiteStorage = state
    const live = () => state === globalThis.__feriaSiteStorage && state.owner === document
    const values = {
        local: () => localStorage.length,
        session: () => sessionStorage.length,
        databases: async () => (await indexedDB.databases()).length,
        caches: async () => (await caches.keys()).length,
        workers: async () => (await navigator.serviceWorker.getRegistrations()).length
    }
    let blocked = false
    const eraseDatabase = db => new Promise((resolve, reject) => {
        if (!live()) return reject()
        const request = indexedDB.deleteDatabase(db.name)
        request.onsuccess = () => resolve(true)
        request.onerror = () => resolve(false)
        request.onblocked = () => { blocked = true; resolve(false) }
    })
    async function removeAll(items, removeOne) {
        if (items.length > 512) return false
        let ok = true
        for (let i = 0; i < items.length; i += 8) {
            if (!live()) return false
            const outcomes = await Promise.all(items.slice(i, i + 8).map(removeOne))
            if (outcomes.some(done => !done)) ok = false
        }
        return ok
    }
    const erase = {
        local: () => { localStorage.clear(); return true },
        session: () => { sessionStorage.clear(); return true },
        databases: async () => removeAll(await indexedDB.databases(), eraseDatabase),
        caches: async () => removeAll(await caches.keys(), name => caches.delete(name)),
        workers: async () => removeAll(await navigator.serviceWorker.getRegistrations(), worker => worker.unregister())
    }
    ;(async () => {
        const counts = {}
        let complete = true
        const fields = Object.keys(values)
        await Promise.all(fields.map(async kind => {
            if (!selected.includes(kind)) return
            try {
                if (!live() || !await erase[kind]()) complete = false
            } catch (_) { complete = false }
        }))
        if (!live()) return
        await Promise.all(fields.map(async kind => {
            try { counts[kind] = await values[kind]() }
            catch (_) { counts[kind] = -1 }
            if (selected.includes(kind) && counts[kind] !== 0) complete = false
        }))
        let usage = -1
        try { usage = (await navigator.storage.estimate()).usage ?? -1 } catch (_) {}
        if (live()) state.result = {counts, usage, blocked, complete}
    })()
    return true
})`

function request(origin, token, selected) {
    return inspect + "(" + [origin, token, selected].map(value => JSON.stringify(value)).join(",") + ")"
}

function poll(token) {
    return "(() => { const s = globalThis.__feriaSiteStorage; return s && s.token === " +
        JSON.stringify(token) + " && s.owner === document ? s.result || 'pending' : null })()"
}
