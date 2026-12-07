.pragma library

// Startup size only. AdaptiveLayout uses the live viewport after the window is shown.
function parse(args, platform) {
    let orientation = ""
    let startPage = ""
    let size = null
    for (let i = 1; i < args.length; ++i) {
        const arg = String(args[i])
        if (arg === "--phone-preview=portrait") orientation = "portrait"
        else if (arg === "--phone-preview=landscape") orientation = "landscape"
        else if (arg.startsWith("--start-page=")) startPage = arg.slice("--start-page=".length).trim().toLowerCase()
        else if (arg.startsWith("--phone-size=")) {
            const match = /^--phone-size=([1-9][0-9]{0,4})x([1-9][0-9]{0,4})$/i.exec(arg)
            if (match && match[0] === arg && Number(match[1]) <= 16384 && Number(match[2]) <= 16384)
                size = { width: Number(match[1]), height: Number(match[2]) }
        }
    }
    if (!orientation || platform === "android")
        return { enabled: false, orientation: "", width: 0, height: 0, startPage: "" }
    if (!size) size = orientation === "portrait" ? { width: 390, height: 844 } : { width: 844, height: 390 }
    return { enabled: true, orientation: orientation, width: size.width, height: size.height, startPage: startPage }
}

// Route only standalone surfaces; detail/reader routes need a media identity.
function openStartPage(window, route) {
    switch (route) {
    case "home": window.openWorld("Home"); break
    case "tankoban": window.openWorld("Tankoban"); break
    case "biblio": window.openWorld("Biblio"); break
    case "theatre": window.openWorld("Theatre"); break
    case "universes": window.openWorld("Universes"); break
    case "vinyl":
        if (!window.vinylEnabled) return false
        window.openWorld("Vinyl"); break
    case "vault": window.openVaultPage(); break
    case "downloads": window.openDownloadsPage(); break
    case "collections": window.openNamedCollectionsPage(); break
    case "extensions": window.openExtensionsPage(); break
    case "historystats": window.openHistoryStatsPage(); break
    case "synccenter": window.openSyncCenterPage(); break
    default: return false
    }
    return true
}
