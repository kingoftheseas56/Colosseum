.pragma library

// Offer the remainder of a hostname only. Paths, signed parameters,
// usernames and ports must never be inferred from a different document.
function hostCompletion(text, rows) {
    if (text.length < 2 || text.length > 260 || !/^(?:https?:\/\/)?[a-z0-9][a-z0-9.-]+$/i.test(text)) return ""
    const lower = text.toLowerCase()
    for (const row of rows) {
        if (row.generation === undefined) continue
        if (row.hint || row.command || row.answer || row.prefix) continue
        const match = /^(https?:\/\/)([a-z0-9.-]+)(?::([0-9]+))?(?:[/?#]|$)/i.exec(row.url)
        if (!match || !match[2].includes(".") || !/[a-z]/i.test(match[2])) continue
        let host = match[2].toLowerCase()
        if (lower.includes("://")) host = match[1].toLowerCase() + host
        // An exact hostname must not silently expand into a longer lookalike.
        if (host === lower) return ""
        if (!match[3] && host.startsWith(lower) && host.length > lower.length) return host.slice(lower.length)
    }
    return ""
}

function shortcuts(text, privateMode, engines, generation, custom) {
    const query = text.slice(1).toLowerCase()
    const sources = [{key:"tabs", label:"Search open tabs"}, {key:"bookmarks", label:"Search bookmarks"},
        {key:"reading", label:"Search the reading list"}]
    if (!privateMode) sources.push({key:"history", label:"Search browsing history"})
    const results = []
    for (const item of sources.concat(Array.from(engines))) {
        if (!item.key.startsWith(query)) continue
        const prefix = "@" + item.key + " "
        // The engine picker appends the keyword. Here the prefix already
        // displays it, so use just the name from the saved shortcut.
        const title = item.custom && custom?.[item.key]?.label || item.label
        results.push({prefix, generation, title, source:prefix.trim(),
                      url:sources.includes(item) ? "Search on this device" : "Search the web after pressing Enter"})
    }
    return results
}

// Evaluate a small, explicit arithmetic grammar locally. No page code or
// script evaluation. Even incomplete "=" input stays out of search.
function calculate(expression) {
    if (!expression || expression.length > 180) return ""
    const source = expression.replace(/×/g, "*").replace(/÷/g, "/").replace(/−/g, "-")
    let cursor = 0
    function accept(character) {
        while (/\s/.test(source.charAt(cursor))) ++cursor
        if (source.charAt(cursor) !== character) return false
        ++cursor
        return true
    }
    function number(depth) {
        if (depth > 24) return NaN
        if (accept("+")) return number(depth + 1)
        if (accept("-")) return -number(depth + 1)
        let value
        if (accept("(")) {
            value = sum(depth + 1)
            if (!accept(")")) return NaN
        } else {
            const literal = /^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?/.exec(source.slice(cursor))
            if (!literal) return NaN
            cursor += literal[0].length
            value = Number(literal[0])
        }
        return accept("%") ? value / 100 : value
    }
    function product(depth) {
        let value = number(depth)
        while (isFinite(value)) {
            if (accept("*")) value *= number(depth)
            else if (accept("/")) value /= number(depth)
            else return value
        }
        return NaN
    }
    function sum(depth) {
        let value = product(depth)
        while (isFinite(value)) {
            if (accept("+")) value += product(depth)
            else if (accept("-")) value -= product(depth)
            else return value
        }
        return NaN
    }
    const result = sum(0)
    if (!isFinite(result) || cursor !== source.length) return ""
    return String(Number(result.toPrecision(14)))
}

// Rows carry only a key. Re-evaluate which commands apply when a person
// chooses one, since the current page can change while the address bar is open.
function commands(provider, search, stamp, session) {
    const words = search.trim().toLowerCase().split(/\s+/)
    const entries = provider.entries()
    // "Mute tab" also matches "Mute other tabs" by keyword. Keep an
    // exact command unambiguous for Enter and keyboard selection.
    const phrase = words.join(" ")
    const exact = entries.find(row => row.title.toLowerCase() === phrase)
    return entries.filter(row => {
        if (exact) return row === exact
        const text = [row.title, row.shortcut, row.keywords].join(" ").toLowerCase()
        return words.every(word => text.includes(word))
    }).map(row => ({source:"Command", title:row.title, url:row.shortcut || "Enter to run",
                    command:row.key, generation:stamp, session:session}))
}
