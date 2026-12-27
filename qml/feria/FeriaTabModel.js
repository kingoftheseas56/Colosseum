.pragma library

// A switch to the other browsing mode needs only its most recent session
// ID. Keep names and addresses out of this mode's strip and searches.
function partition(rows, privateMode, workspace) {
    const result = {tabs: [], switchTo: ""}
    let order = -1
    for (const row of rows) {
        if (!!row.target.privateBrowsing === privateMode) {
            if (privateMode || workspace === undefined || (row.target.workspace || "") === workspace)
                result.tabs.push(row)
        } else if (Number(row.browserUseOrder || 0) > order) {
            order = Number(row.browserUseOrder || 0)
            result.switchTo = row.id
        }
    }
    return result
}

// A workspace exists while it has tabs. Main is always reachable. Do not
// activate a window, load a page or persist another registry to build this list.
function workspaces(rows) {
    const byName = new Map()
    function ensure(label) {
        if (!byName.has(label))
            byName.set(label, {label, ids: [], outside: 0, latest: "", order: -1})
        return byName.get(label)
    }
    ensure("")
    for (const row of rows) {
        if (row.target.providerId !== "browser" || row.target.privateBrowsing) continue
        const group = ensure(row.target.workspace || "")
        if (row.browserIdentity?.hostId !== "embedded" || row.browserCloseAttempt) {
            ++group.outside
            continue
        }
        group.ids.push(row.id)
        const order = Number(row.browserUseOrder || 0)
        if (order > group.order) { group.latest = row.id; group.order = order }
    }
    return Array.from(byName.values()).sort((a, b) => a.label.localeCompare(b.label))
}

function groups(rows, active) {
    const result = {}
    for (const row of rows) {
        if (!row.target.tabGroup) continue
        const key = "$" + row.target.tabGroup
        if (!(key in result)) result[key] = {first:row.id, representative:row.id, count:0}
        const group = result[key]
        ++group.count
        if (row.id === active) group.representative = active
    }
    return result
}
