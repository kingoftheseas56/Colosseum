.pragma library

// A switch to the other browsing mode needs only its most recent session
// ID. Keep names and addresses out of this mode's strip and searches.
function partition(rows, privateMode) {
    const result = {tabs: [], switchTo: ""}
    let order = -1
    for (const row of rows) {
        if (!!row.target.privateBrowsing === privateMode) result.tabs.push(row)
        else if (Number(row.browserUseOrder || 0) > order) {
            order = Number(row.browserUseOrder || 0)
            result.switchTo = row.id
        }
    }
    return result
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
