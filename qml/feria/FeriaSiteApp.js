.pragma library

// The only network action here is an explicit lookup in the current
// WebEngine profile. Check the declared URL with the account URL policy
// before asking Chromium to fetch anything. Use ApplicationWorld throughout.
var declaration = `(() => {
    if (self !== top || self.origin !== location.origin) return ""
    const link = document.querySelector('link[rel~="manifest" i][href]')
    if (!link || !link.getAttribute("href").trim() || link.crossOrigin === "use-credentials") return ""
    try {
        const url = new URL(link.href)
        url.hash = ""
        return url.origin === location.origin && !url.username && !url.password && url.href.length <= 8192
            ? url.href : ""
    } catch (_) { return "" }
})()`

var review = `((address, token) => {
    const file = new URL(address)
    if (self !== top || self.origin !== location.origin || file.origin !== location.origin
        || !/^https?:$/.test(file.protocol) || file.username || file.password) return false
    const controller = new AbortController()
    const state = {owner:document, token, controller}
    globalThis.__feriaSiteApp?.controller.abort()
    globalThis.__feriaSiteApp = state
    const timeout = setTimeout(() => controller.abort(), 5000)
    const resolve = value => {
        if (typeof value !== "string" || !value.trim() || value.length > 8192) return null
        try {
            const url = new URL(value, file)
            return url.protocol === file.protocol && url.origin === file.origin
                && !url.username && !url.password && url.href.length <= 8192 ? url : null
        } catch (_) { return null }
    }
    const load = async () => {
        const response = await fetch(file, {
            mode:"same-origin", credentials:"omit", redirect:"error", referrerPolicy:"no-referrer",
            cache:"no-store", signal:controller.signal
        })
        const type = (response.headers.get("Content-Type") || "").split(";")[0].trim().toLowerCase()
        if (!response.ok || !["application/manifest+json", "application/json"].includes(type)) return []
        // Enforce the decoded size even with compression or no Content-Length.
        const reader = response.body.getReader()
        const decoder = new TextDecoder("utf-8", {fatal:true})
        let bytes = 0, text = ""
        for (;;) {
            const part = await reader.read()
            if (part.done) break
            bytes += part.value.length
            if (bytes > 65536) return []
            text += decoder.decode(part.value, {stream:true})
        }
        const manifest = JSON.parse(text + decoder.decode())
        const start = resolve(manifest.start_url)
        const rows = start ? [{name:"Suggested start", url:start.href}] : []
        const effectiveStart = start || new URL(location.href)
        const declared = resolve(manifest.scope)
        const scope = declared && effectiveStart.pathname.startsWith(declared.pathname)
            ? declared.pathname : new URL(".", effectiveStart).pathname
        if (Array.isArray(manifest.shortcuts)) for (const shortcut of manifest.shortcuts) {
            if (typeof shortcut?.name !== "string") continue
            const name = shortcut.name.replace(/[\\u0000-\\u001f\\u007f-\\u009f\\u061c\\u200b-\\u200f\\u202a-\\u202e\\u2060-\\u206f]/g, " ")
                .trim().replace(/\\s+/g, " ").slice(0, 64)
            const target = resolve(shortcut.url)
            if (!name || !target || !target.pathname.startsWith(scope)) continue
            rows.push({name, url:target.href})
            if (rows.length === 32) break
        }
        return rows
    }
    load().then(rows => state.rows = rows, () => state.rows = []).finally(() => {
        clearTimeout(timeout)
        controller.abort()
    })
    return true
})`

function request(address, token) {
    return review + "(" + JSON.stringify(address) + "," + JSON.stringify(token) + ")"
}

function read(token, cancel) {
    return `(() => {
        const state = globalThis.__feriaSiteApp
        if (!state || state.owner !== document || state.token !== ${JSON.stringify(token)}) return []
        if (!state.rows && !${!!cancel}) return "pending"
        state.controller.abort()
        delete globalThis.__feriaSiteApp
        return state.rows || []
    })()`
}
