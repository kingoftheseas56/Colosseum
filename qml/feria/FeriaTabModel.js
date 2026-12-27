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

// The caller has already partitioned embedded spaces by service, workspace
// and privacy. A saved address represents at most one live space. Opening
// two copies must leave both individually selectable and closeable.
function serviceRows(spaces, pins, active, folded) {
    const matching = new Map()
    for (const space of spaces) {
        const url = space.target.url
        if (!matching.has(url) || space.id === active) matching.set(url, space)
    }
    const rows = [], represented = new Set()
    for (const pin of pins) {
        const live = matching.get(pin.url)
        if (live) represented.add(live.id)
        rows.push({kind: "pin", id: live ? live.id : "", url: pin.url,
                   title: pin.title || pin.url, group: live?.target.tabGroup || ""})
    }
    const folders = new Map(), loose = []
    for (const space of spaces) {
        if (represented.has(space.id)) continue
        const group = space.target.tabGroup || ""
        const row = {kind: "space", id: space.id, title: space.title || space.target.url,
                     url: space.target.url, pinned: !!space.target.pinned, group}
        if (!group) loose.push(row)
        else {
            if (!folders.has(group)) folders.set(group, [])
            folders.get(group).push(row)
        }
    }
    for (const [group, children] of folders) {
        const ids = children.map(row => row.id)
        const collapsed = folded.includes(group)
        rows.push({kind: "group", id: "", title: group, url: "", group, ids, collapsed})
        if (!collapsed) rows.push(...children)
    }
    return rows.concat(loose)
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
