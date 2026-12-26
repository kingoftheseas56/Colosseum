.pragma library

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
    return provider.entries().filter(row => {
        const text = [row.title, row.shortcut, row.keywords].join(" ").toLowerCase()
        return words.every(word => text.includes(word))
    }).map(row => ({source:"Command", title:row.title, url:row.shortcut || "Enter to run",
                    command:row.key, generation:stamp, session:session}))
}
